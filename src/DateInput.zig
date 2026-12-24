// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for a date, with a calendar to choose one from. The arrow, or the up and down keys, open it.

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Calendar = @import("Calendar.zig");
const Canvas = @import("Canvas.zig");
const Date = @import("Date.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const items = @import("items.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const DateInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };
pub var input_style: Style = .{ .parent = &Style.default, .box = &boxes.flat.symbol };

group: Group,
input: *Input,
/// What can be chosen in the calendar. A date that is typed but not in there is no value().
limits: Calendar.Limits = .{},
/// What the program was told last.
told: ?Date = null,

/// Whose calendar is open. Cleared if that one is destroyed meanwhile.
var open_one: ?*DateInput = null;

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
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*DateInput {
    const d = try app.gpa.create(DateInput);
    d.* = .{ .group = .init(&vtable, rect, label), .input = undefined };
    const w = &d.group.widget;
    w.style = &default_style;
    w.flags = .{ .align_left = true, .tab_to_focus = true };
    w.when = .{ .changed = true };
    errdefer w.destroy();
    d.input = try .create(&d.group, .{}, "");
    d.input.columns = 10;
    d.input.accepts = .date;
    d.input.widget.style = &input_style;
    d.input.widget.when = .{ .changed = true };
    d.input.widget.setCallback(typed, d);
    try parent.add(w);
    return d;
}

fn from(w: *Widget) *DateInput {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const d = from(w);
    if (open_one == d) open_one = null;
    d.group.deinit();
    app.gpa.destroy(d);
}

/// Null if the text is no date, or none that the limits allow.
pub fn value(d: *const DateInput) ?Date {
    const date = Date.parse(d.input.text()) orelse return null;
    return if (d.limits.allows(date)) date else null;
}

/// Null makes the field empty. Does not call back.
pub fn setValue(d: *DateInput, to: ?Date) Error!void {
    _ = app.cancelPendingCallback(&d.group.widget);
    var buffer: [10]u8 = undefined;
    try d.input.setText(if (to) |date| date.write(&buffer) else "");
    d.told = d.value();
}

fn typed(_: *Widget, data: ?*anyopaque) void {
    const d: *DateInput = @ptrCast(@alignCast(data.?));
    d.notify();
}

/// This may call back, so do nothing after it.
fn notify(d: *DateInput) void {
    const now = d.value();
    if (std.meta.eql(now, d.told)) return;
    d.told = now;
    const w = &d.group.widget;
    if (w.when.changed) return w.doCallback();
    w.flags.changed = true;
    if (w.when.release or w.when.enter_key) app.setPendingCallback(w);
}

/// Waits until a day is chosen. This may call back, so do nothing after it.
fn open(d: *DateInput) void {
    const w = &d.group.widget;
    if (d.input.read_only or open_one != null) return;
    _ = d.input.widget.takeFocus();
    // Leaving another field may have called back.
    if (!d.input.widget.isFocused()) return;
    open_one = d;
    w.redraw();
    const chosen = Calendar.ask(w, .sized(w.rect.w, w.rect.h), Date.parse(d.input.text()), d.limits) catch |err| failed: {
        app.fail(err);
        break :failed null;
    };
    if (open_one != d) return;
    open_one = null;
    w.redraw();
    const date = chosen orelse return;
    var buffer: [10]u8 = undefined;
    d.input.setText(date.write(&buffer)) catch |err| return app.fail(err);
    d.input.select(d.input.text().len, 0);
    d.notify();
}

fn button(d: *const DateInput) Rectangle {
    const w = &d.group.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const side = @max(0, @min(r.h, r.w));
    return Widget.placedIn(.init(r.right() - side, r.y, side, side), r);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const d = from(@constCast(w));
    // Its padding is enough for the box around it, too.
    const size = try d.input.widget.measure();
    return .{ .w = size.w + size.h, .h = size.h };
}

fn layout(w: *Widget) Error!void {
    const d = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    d.input.widget.resize(Widget.placedIn(.init(r.x, r.y, r.w - d.button().w, r.h), r));
    try d.group.layoutChildren();
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const d = from(w);
    const flags = w.flags;
    w.flags.highlight = false;
    const all = w.damage.own();
    if (all) {
        try w.drawBox(c);
        const r = d.button();
        const own = flags.without(.{ .focused = true, .highlight = true }).with(.{ .output = true, .pushed = open_one == d });
        c.setStyle(w.style, own);
        const box = w.style.get(.button_box);
        try box.draw(c, r);
        try items.drawArrow(c, box.inset(own, r), .down);
    }
    const field = &d.input.widget;
    if (all) field.damage = .{ .all = true, .expose = true };
    if (field.damage.any()) try Group.drawChild(field, c);
}

fn handle(w: *Widget, e: Event) bool {
    const d = from(w);
    switch (e) {
        .push => if (Widget.eventInside(d.button())) {
            d.open();
            return true;
        },
        .shortcut => if (w.reallyVisible() and w.testShortcut() and d.input.widget.takeFocus()) {
            d.input.select(d.input.text().len, 0);
            return true;
        },
        .key => switch (app.current.key) {
            .up, .down => {
                d.open();
                return true;
            },
            .enter, .keypad_enter => if (w.when.enter_key) {
                d.input.select(d.input.text().len, 0);
                if (app.cancelPendingCallback(w) or w.when.not_changed) w.doCallback();
                return true;
            },
            else => {},
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}
