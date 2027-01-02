// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The steps of something that is done one after the other, such as the pages of a WizardGroup: numbers with names, a check mark
//! on those that are done, and lines between them. The user can go back to those where they were already.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Slider = @import("Slider.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const StepBar = @This();

const Error = Widget.Error;

/// The circles of what is done and of the current step have the selection color. The rest is like labels.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

widget: Widget,
direction: Slider.Direction,
/// If the user can go to other steps with the mouse and the keyboard.
can_choose: bool = true,
/// Change them with setSteps().
names: []const []const u8 = &.{},
/// Change it with setValue().
value: usize = 0,
/// The last one that the user may choose. It follows the value upwards. Set it to a lower one if the steps after that have to be
/// done again, or to a higher one if they do not depend on each other.
reach: usize = 0,
/// Below the mouse, if it can be chosen.
hovered: ?usize = null,
/// Where the mouse button went down.
pushed: ?usize = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user goes to another step, which is `value` then.
pub fn create(direction: Slider.Direction, parent: *Group, rect: Rectangle) Error!*StepBar {
    const b = try app.gpa.create(StepBar);
    b.* = .{ .direction = direction, .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer b.widget.destroy();
    try parent.add(&b.widget);
    return b;
}

fn from(w: *Widget) *StepBar {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    freeNames(b.names);
    w.deinit();
    app.gpa.destroy(b);
}

fn freeNames(names: []const []const u8) void {
    for (names) |name| app.gpa.free(name);
    app.gpa.free(names);
}

/// Copies them, and begins at the first one.
pub fn setSteps(b: *StepBar, names: []const []const u8) Error!void {
    const new = try app.gpa.alloc([]const u8, names.len);
    var n: usize = 0;
    errdefer {
        for (new[0..n]) |name| app.gpa.free(name);
        app.gpa.free(new);
    }
    for (names) |name| {
        new[n] = try app.gpa.dupe(u8, name);
        n += 1;
    }
    freeNames(b.names);
    b.names = new;
    b.value = 0;
    b.reach = 0;
    b.hovered = null;
    b.pushed = null;
    b.widget.relayout();
    b.widget.redraw();
}

/// All before this one are done. With the number of steps everything is. Does not call back.
pub fn setValue(b: *StepBar, to: usize) void {
    const new = @min(to, b.names.len);
    b.reach = @max(b.reach, new);
    if (new == b.value) return;
    b.value = new;
    b.widget.redraw();
}

fn canGo(b: *const StepBar, i: usize) bool {
    return b.can_choose and i < b.names.len and i <= b.reach and i != b.value;
}

/// This may call back, so do nothing after it.
fn choose(b: *StepBar, i: usize) void {
    b.setValue(i);
    b.widget.tellChange();
}

// Places

const Sizes = struct { circle: i32, gap: i32, line: i32, ascent: f32, height: i32 };

pub fn sizesNow(b: *const StepBar) Error!Sizes {
    const w = &b.widget;
    const m = try app.fonts.metrics(w.style.get(.label_font), w.style.get(.label_size));
    const height: i32 = @intFromFloat(@ceil(m.ascent + m.descent));
    return .{ .circle = height + w.scaled(6), .gap = w.scaled(5), .line = w.scaled(if (b.direction == .vertical) 8 else 20), .ascent = m.ascent, .height = height };
}

fn widthOf(b: *const StepBar, i: usize) Error!i32 {
    const s = b.widget.style;
    return @intFromFloat(@ceil(try app.fonts.width(s.get(.label_font), s.get(.label_size), b.names[i])));
}

fn measure(w: *const Widget) Error!Widget.Size {
    const b = from(@constCast(w));
    const s = try b.sizesNow();
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const lines: i32 = @intCast(b.names.len -| 1);
    var most: i32 = 0;
    var total: i32 = 0;
    for (0..b.names.len) |i| {
        const each = s.circle + s.gap + try b.widthOf(i);
        most = @max(most, each);
        total += each;
    }
    const size: Widget.Size = if (b.direction == .vertical)
        .{ .w = @max(s.circle, most), .h = s.circle * @max(1, lines + 1) + lines * (s.line + 2 * s.gap) }
    else
        .{ .w = @max(s.circle, total + lines * (s.line + 2 * s.gap)), .h = s.circle };
    return .{ .w = size.w + 1000 - inside.w, .h = size.h + 1000 - inside.h };
}

/// Goes through the steps, and says where they are.
pub const Walk = struct {
    b: *const StepBar,
    sizes: Sizes,
    area: Rectangle,
    /// If there is not enough room only the current one has its name.
    all_names: bool = true,
    /// Between two of them.
    between: i32 = 0,
    i: usize = 0,
    at: i32 = 0,

    const Step = struct { index: usize, has_name: bool, rect: Rectangle, line: Rectangle };

    pub fn init(b: *const StepBar) Error!Walk {
        const w = &b.widget;
        const s = try b.sizesNow();
        const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
        var k: Walk = .{ .b = b, .sizes = s, .area = r, .between = s.line + 2 * s.gap };
        const lines: i32 = @intCast(b.names.len -| 1);
        if (b.direction == .vertical) {
            // They stay together at the top, but become closer if they have to.
            if (0 < lines) k.between = std.math.clamp(@divTrunc(r.h - (lines + 1) * s.circle, lines), 0, k.between);
            return k;
        }
        var total: i32 = 0;
        for (0..b.names.len) |i| total += s.circle + s.gap + try b.widthOf(i);
        k.all_names = total + lines * (2 * s.gap + 1) <= r.w;
        if (!k.all_names) {
            total = (lines + 1) * s.circle;
            if (b.value < b.names.len) total += s.gap + try b.widthOf(b.value);
        }
        if (0 < lines) k.between = @max(0, @divTrunc(r.w - total, lines));
        return k;
    }

    pub fn next(k: *Walk) Error!?Step {
        const i = k.i;
        if (i == k.b.names.len) return null;
        k.i += 1;
        const s = k.sizes;
        const r = k.area;
        const has_name = k.all_names or i == k.b.value;
        const wide = s.circle + if (has_name) s.gap + try k.b.widthOf(i) else 0;
        const is_last = k.i == k.b.names.len;
        const thick = @max(1, @divTrunc(s.circle, 12));
        const middle = @divTrunc(s.circle - thick, 2);
        const start = k.at;
        if (k.b.direction == .vertical) {
            k.at += s.circle + k.between;
            return .{
                .index = i,
                .has_name = true,
                .rect = .init(r.x, r.y + start, @min(wide, r.w), s.circle),
                .line = if (is_last) .{} else .init(r.x + middle, r.y + start + s.circle + s.gap, thick, @max(0, k.between - 2 * s.gap)),
            };
        }
        k.at += wide + k.between;
        const top = r.y + @divTrunc(r.h - s.circle, 2);
        return .{
            .index = i,
            .has_name = has_name,
            .rect = .init(r.x + start, top, wide, s.circle),
            .line = if (is_last) .{} else .init(r.x + start + wide + s.gap, top + middle, @max(0, k.between - 2 * s.gap), thick),
        };
    }
};

/// The one at the mouse, if it can be chosen.
fn stepAtMouse(b: *const StepBar) Error!?usize {
    var walk: Walk = try .init(b);
    while (try walk.next()) |step| {
        if (Widget.eventInside(b.widget.placed(step.rect))) return if (b.canGo(step.index)) step.index else null;
    }
    return null;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(b: *StepBar, e: Event) Error!bool {
    const w = &b.widget;
    switch (e) {
        .focus => {
            // Only if there is something to do.
            if (!b.can_choose or b.reach == 0) return false;
            w.redraw();
            return true;
        },
        .unfocus => w.redraw(),
        .enter, .move => {
            b.setHovered(try b.stepAtMouse());
            return Widget.handleDefault(w, e);
        },
        .leave, .hide => {
            b.setHovered(null);
            if (e == .hide) b.pushed = null;
            return Widget.handleDefault(w, e);
        },
        .push => {
            // Another button while one is down.
            if (w.isPushed()) return true;
            b.pushed = if (app.current.button == .left) try b.stepAtMouse() else null;
            return b.can_choose;
        },
        .drag => b.setHovered(if (try b.stepAtMouse() == b.pushed) b.pushed else null),
        .release => {
            if (w.isPushed()) return true;
            const i = b.pushed orelse return true;
            b.pushed = null;
            // The program may have changed it meanwhile.
            if (try b.stepAtMouse() == i) b.choose(i);
        },
        .cancel => {
            if (b.pushed == null) return false;
            b.pushed = null;
        },
        .key => {
            const m = app.current.modifiers;
            if (m.alt or m.ctrl or m.meta or m.shift) return false;
            const vertical = b.direction == .vertical;
            const to = switch (app.readingKey()) {
                .left => if (vertical) return false else b.value -% 1,
                .right => if (vertical) return false else b.value + 1,
                .up => if (vertical) b.value -% 1 else return false,
                .down => if (vertical) b.value + 1 else return false,
                else => return false,
            };
            // At the end nothing happens, as the focus would leave it otherwise.
            if (b.canGo(to)) b.choose(to);
        },
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

fn setHovered(b: *StepBar, to: ?usize) void {
    if (to == b.hovered) return;
    b.hovered = to;
    b.widget.redraw();
}

// Drawing

fn float(v: i32) f32 {
    return @floatFromInt(v);
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const b = from(w);
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.label_font);
    c.size = w.style.get(.label_size);
    // It may be on top of whatever the parent has.
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.label_color).lerp(back, fades);
    const strong = w.style.get(.selection_color).lerp(back, fades);
    const pale = ink.lerp(back, 0.5);
    var walk: Walk = try .init(b);
    try c.pushClip(walk.area);
    defer c.popClip();
    const s = walk.sizes;
    const d = float(s.circle);
    while (try walk.next()) |step| {
        const i = step.index;
        const is_done = i < b.value;
        const r = w.placed(step.rect);
        const x = float(if (app.right_to_left) r.right() - s.circle else r.x);
        const y = float(r.y);
        c.color = if (is_done) strong else pale;
        c.fillRect(w.placed(step.line));

        c.color = if (is_done or i == b.value) strong else pale;
        try c.addArc(x, y, d, d, 0, 360);
        try c.fillPath();
        if (is_done or i == b.value) {
            c.color = w.style.get(.selection_text_color);
        } else {
            // Only a ring.
            const thick = float(@max(1, @divTrunc(s.circle, 14)));
            c.color = back;
            try c.addArc(x + thick, y + thick, d - 2 * thick, d - 2 * thick, 0, 360);
            try c.fillPath();
            c.color = pale;
        }
        if (is_done) {
            for ([_][2]f32{ .{ 0.25, 0.5 }, .{ 0.33, 0.42 }, .{ 0.44, 0.53 }, .{ 0.67, 0.3 }, .{ 0.75, 0.38 }, .{ 0.44, 0.69 } }) |p| try c.addVertex(x + p[0] * d, y + p[1] * d);
            try c.fillPath();
        } else {
            var buffer: [20]u8 = undefined;
            const number = std.fmt.bufPrint(&buffer, "{d}", .{i + 1}) catch unreachable;
            try c.drawText(number, @round(x + (d - try c.textWidth(number)) / 2), @round(y + (d - float(s.height)) / 2 + s.ascent));
        }

        if (step.has_name) {
            const area = w.placed(.init(step.rect.x + s.circle + s.gap, step.rect.y, step.rect.w - s.circle - s.gap, s.circle));
            c.color = if (i == b.value or i == b.hovered) ink else pale;
            const base = @round(y + (d - float(s.height)) / 2 + s.ascent);
            try c.drawTextLine(b.names[i], float(area.x), base);
            if (i == b.hovered) c.fillRect(.init(area.x, @as(i32, @intFromFloat(base)) + 2, area.w, 1));
        }
        if (i == b.value and w.isFocused()) c.focusRect(r);
    }
}
