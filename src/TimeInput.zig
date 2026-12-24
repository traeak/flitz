// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for a time of the day. The buttons, the up and down keys and the wheel change the part that the cursor is in.

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const Time = @import("Time.zig");
const Valuator = @import("Valuator.zig");
const ValueInput = @import("ValueInput.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const TimeInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .color = .gray75, .box = &boxes.flat.symbol };

group: Group,
input: *Input,
/// A time that is typed but not between these is no value().
minimum: ?Time = null,
maximum: ?Time = null,
/// How far one step goes in the minutes. With more than one it stops at the multiples of it.
minutes: u32 = 1,
/// Call setValue() after changing this.
shows_seconds: bool = false,
/// What the program was told last.
told: ?Time = null,
/// Before a button was pushed.
previous: ?Time = null,
pushed: ValueInput.Part = .nothing,
below_mouse: ValueInput.Part = .nothing,

const vtable: Widget.VTable = .{
    .draw = draw,
    .handle = handle,
    .measure = measure,
    .layout = layout,
    .destroy = destroy,
    .prefers_focus = true,
};

/// The label goes to the left of it. This calls back when value() is another one, also when it becomes null; with
/// when.release only when the user is done with it.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*TimeInput {
    const t = try app.gpa.create(TimeInput);
    t.* = .{ .group = .init(&vtable, rect, label), .input = undefined };
    const w = &t.group.widget;
    w.style = &default_style;
    w.flags = .{ .align_left = true, .tab_to_focus = true };
    w.when = .{ .changed = true };
    errdefer w.destroy();
    t.input = try .create(&t.group, .{}, "");
    t.input.accepts = .time;
    t.input.widget.when = .{ .changed = true };
    t.input.widget.setCallback(typed, t);
    try parent.add(w);
    return t;
}

fn from(w: *Widget) *TimeInput {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const t = from(w);
    t.group.deinit();
    app.gpa.destroy(t);
}

/// Null if the text is no time, or none that is allowed.
pub fn value(t: *const TimeInput) ?Time {
    const time = Time.parse(t.input.text()) orelse return null;
    if (t.minimum) |m| if (time.before(m)) return null;
    if (t.maximum) |m| if (m.before(time)) return null;
    return time;
}

/// Null makes the field empty. Does not call back.
pub fn setValue(t: *TimeInput, to: ?Time) Error!void {
    _ = app.cancelPendingCallback(&t.group.widget);
    try t.show(to);
    t.told = t.value();
}

fn show(t: *TimeInput, time: ?Time) Error!void {
    var buffer: [11]u8 = undefined;
    try t.input.setText(if (time) |v| v.write(&buffer, t.shows_seconds) else "");
}

fn typed(_: *Widget, data: ?*anyopaque) void {
    const t: *TimeInput = @ptrCast(@alignCast(data.?));
    t.notify(false);
}

/// This may call back, so do nothing after it.
fn notify(t: *TimeInput, by_step: bool) void {
    const now = t.value();
    if (std.meta.eql(now, t.told)) return;
    t.told = now;
    const w = &t.group.widget;
    if (w.when.changed) return w.doCallback();
    if (by_step and w.when.release and !Valuator.isHeld(w)) {
        _ = app.cancelPendingCallback(w);
        w.flags.changed = false;
        return w.doCallback();
    }
    w.flags.changed = true;
    // The release of a button tells about that.
    if (t.pushed == .nothing and (w.when.release or w.when.enter_key)) app.setPendingCallback(w);
}

const Part = enum { hour, minute, second, half };

/// Where the parts of a text are, if it has them.
fn placeOf(text: []const u8, part: Part) ?[2]usize {
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        const start = i;
        if (std.ascii.isDigit(text[i])) {
            while (i < text.len and std.ascii.isDigit(text[i])) i += 1;
            if (n == @backingInt(part)) return .{ start, i };
            n += 1;
        } else if (std.ascii.isAlphabetic(text[i])) {
            return if (part == .half) .{ start, text.len } else null;
        } else i += 1;
    }
    return null;
}

/// What a step changes: the minutes, unless the user has put the cursor into another part.
fn partAtCursor(t: *const TimeInput) Part {
    const i = t.input;
    const text = i.text();
    if (!i.widget.isFocused() or (0 < text.len and i.selected().len == text.len)) return .minute;
    const at = @min(i.cursor, i.mark);
    // Without a colon, see Time.parse().
    if (placeOf(text, .minute) == null) if (placeOf(text, .hour)) |p| if (p[1] - p[0] == 4 and at <= p[1]) return if (at <= p[0] + 2) .hour else .minute;
    // It is there after typing and setValue(), so this says nothing.
    if (at == text.len) return .minute;
    for ([_]Part{ .hour, .minute, .second, .half }) |part| if (placeOf(text, part)) |p| if (at <= p[1]) return switch (part) {
        .hour, .minute => part,
        // Typed, but show() leaves them out.
        .second => if (t.shows_seconds) part else .minute,
        .half => if (Time.format == .hours_12) part else .minute,
    };
    return .minute;
}

/// So many steps later, or earlier. Around midnight only if there are no limits. The same one if it cannot go on.
fn stepped(t: *const TimeInput, old: Time, part: Part, by: i32) Time {
    const grid = part == .minute and 1 < t.minutes;
    const unit: i32 = switch (part) {
        .hour => 3600,
        .minute => @intCast(60 * std.math.clamp(t.minutes, 1, 24 * 60)),
        .second => 1,
        .half => Time.day / 2,
    };
    const n = old.number();
    const start = if (!grid) n else unit * if (0 < by) @divFloor(n, unit) else -@divFloor(-n, unit);
    const to = start + std.math.clamp(by, -Time.day, Time.day) * @as(i64, unit);
    if (t.minimum == null and t.maximum == null) {
        // The multiples begin again at midnight.
        if (grid and to < 0) return Time.fromNumber(@divFloor(Time.day - 1, unit) * unit).?;
        if (grid and Time.day <= to) return .{};
        return Time.fromNumber(@intCast(@mod(to, Time.day))).?;
    }
    // Half a day does not stop between.
    if (part == .half) {
        const other = Time.fromNumber(@mod(n + unit, Time.day)).?;
        return if (std.meta.eql(t.limited(other), other)) other else old;
    }
    return t.limited(Time.fromNumber(std.math.lossyCast(i32, to)) orelse return if (to < 0) t.minimum orelse old else t.maximum orelse old);
}

fn limited(t: *const TimeInput, time: Time) Time {
    if (t.minimum) |m| if (time.before(m)) return m;
    if (t.maximum) |m| if (m.before(time)) return m;
    return time;
}

/// This may call back, so do nothing after it.
fn step(t: *TimeInput, by: i32) void {
    if (t.input.read_only or by == 0) return;
    const part = t.partAtCursor();
    // The first step in an empty field only fills it.
    const to = if (Time.parse(t.input.text())) |old| t.stepped(old, part, by) else first: {
        var now: Time = .now();
        now.second = 0;
        now.minute -= now.minute % std.math.clamp(t.minutes, 1, 60);
        break :first t.limited(now);
    };
    t.show(to) catch |err| return app.fail(err);
    // Typing then replaces this part, and the next step is for the same one.
    if (placeOf(t.input.text(), part)) |p| t.input.select(p[1], p[0]);
    t.notify(true);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const t = from(@constCast(w));
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    t.input.columns = 6;
    if (t.shows_seconds) t.input.columns += 3;
    if (Time.format == .hours_12) t.input.columns += 3;
    const size = try t.input.widget.measure();
    return .{ .w = size.w + ValueInput.buttonWidth(size.h) + 1000 - inside.w, .h = size.h + 1000 - inside.h };
}

fn layout(w: *Widget) Error!void {
    const t = from(w);
    try Widget.layoutDefault(w);
    t.input.widget.resize(ValueInput.places(w).input);
    try t.group.layoutChildren();
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const t = from(w);
    try ValueInput.drawWith(w, c, t.input, t.pushed, t.below_mouse);
}

fn press(t: *TimeInput, part: ValueInput.Part) void {
    if (part == t.pushed) return;
    const w = &t.group.widget;
    w.removeTimeout();
    t.pushed = part;
    t.below_mouse = part;
    w.redrawFor(.{ .highlight = true });
    if (part == .nothing) return;
    w.addTimeout(0.5) catch |err| app.fail(err);
    t.step(if (part == .up) 1 else -1);
}

fn handle(w: *Widget, e: Event) bool {
    const t = from(w);
    const part = ValueInput.places(w).atMouse();
    switch (e) {
        .enter, .move => {
            if (e == .enter or part != t.below_mouse) w.redrawHighlight();
            t.below_mouse = part;
            if (part != .nothing) return Widget.handleDefault(w, e);
        },
        .shortcut => if (w.reallyVisible() and w.testShortcut() and t.input.widget.takeFocus()) {
            t.input.select(t.input.text().len, 0);
            return true;
        },
        .push => if (part != .nothing) {
            if (!w.isPushed()) t.previous = t.told;
            t.press(part);
            return true;
        },
        .drag => {
            t.press(part);
            return true;
        },
        .timeout => {
            if (!w.isPushed() or t.pushed == .nothing) {
                t.pushed = .nothing;
                return true;
            }
            w.repeatTimeout(0.1) catch |err| app.fail(err);
            t.step(if (t.pushed == .up) 1 else -1);
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            t.pushed = .nothing;
            w.removeTimeout();
            w.redrawFor(.{ .highlight = true });
            if (!w.when.release) return true;
            // This also tells about what was typed before.
            const was_waiting = app.cancelPendingCallback(w);
            w.flags.changed = false;
            if (was_waiting or !std.meta.eql(t.told, t.previous) or w.when.not_changed) w.doCallback();
            return true;
        },
        .hide => {
            t.pushed = .nothing;
            w.removeTimeout();
        },
        .key => switch (app.current.key) {
            .up, .down => |key| {
                t.step(if (key == .up) 1 else -1);
                return true;
            },
            .enter, .keypad_enter => if (w.when.enter_key) {
                t.input.select(t.input.text().len, 0);
                if (app.cancelPendingCallback(w) or w.when.not_changed) w.doCallback();
                return true;
            },
            else => {},
        },
        // Scrolling past it should not change it.
        .mouse_wheel => if (t.input.widget.isFocused() and app.current.dy != 0) {
            t.step(if (app.current.dy < 0) 1 else -1);
            return true;
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}
