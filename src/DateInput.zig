// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for a date, or for all from one date to another, with a calendar to choose from. The arrow, or the up and down
//! keys, open it.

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
const fields = @import("fields.zig");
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
/// It is for a period.
is_period: bool = false,
/// If a period can go over days that the limits do not allow, such as weekends. Its ends are never such days.
crosses: bool = true,
/// If the program takes an empty field as an answer, see isEmpty(). Then it also calls back when that is another one while there is no
/// date.
allows_none: bool = false,
/// What the program was told last.
told: ?Date.Period = null,
told_empty: bool = true,

const Base = fields.Of(DateInput);
const from = Base.from;
const destroy = Base.destroy;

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
    const d = try Base.create(parent, rect, label, &vtable, &default_style, notify, .{ .group = undefined, .input = undefined });
    d.input.columns = 10;
    d.input.accepts = .date;
    d.input.widget.style = &input_style;
    return d;
}

/// For all from one date to another, see period(). Only one date is a period of one day.
pub fn createPeriod(parent: *Group, rect: Rectangle, label: []const u8) Error!*DateInput {
    const d = try create(parent, rect, label);
    d.is_period = true;
    d.input.columns = 23;
    return d;
}

/// Null if the text is no date, or none that the limits allow. Of a period it is the first day.
pub fn value(d: *const DateInput) ?Date {
    const p = d.period() orelse return null;
    return p.first;
}

/// Null if the text is no period, or none that the limits allow. For one date that is a period of one day.
pub fn period(d: *const DateInput) ?Date.Period {
    const p = d.written() orelse return null;
    return if (d.limits.allowsPeriod(p, d.crosses)) p else null;
}

/// Tells an empty field from a text that is no date.
pub fn isEmpty(d: *const DateInput) bool {
    return std.mem.trim(u8, d.input.text(), " ").len == 0;
}

/// Whatever the limits are.
fn written(d: *const DateInput) ?Date.Period {
    if (d.is_period) return .parse(d.input.text());
    const date = Date.parse(d.input.text()) orelse return null;
    return .init(date, date);
}

/// Null makes the field empty. Does not call back.
pub fn setValue(d: *DateInput, to: ?Date) Error!void {
    try d.setPeriod(if (to) |date| .init(date, date) else null);
}

/// Null makes the field empty. A field for one date takes the first one. Does not call back.
pub fn setPeriod(d: *DateInput, to: ?Date.Period) Error!void {
    _ = app.cancelPendingCallback(&d.group.widget);
    try d.write(to);
    d.told = d.period();
    d.told_empty = d.isEmpty();
}

fn write(d: *DateInput, to: ?Date.Period) Error!void {
    var buffer: [23]u8 = undefined;
    const p = to orelse return d.input.setText("");
    try d.input.setText(if (d.is_period) p.write(&buffer) else p.first.write(buffer[0..10]));
}

/// This may call back, so do nothing after it.
fn notify(d: *DateInput) void {
    const now = d.period();
    const empty = d.isEmpty();
    if (std.meta.eql(now, d.told) and (!d.allows_none or empty == d.told_empty)) return;
    d.told = now;
    d.told_empty = empty;
    const w = &d.group.widget;
    w.tellChange();
}

/// Waits until it is chosen. This may call back, so do nothing after it.
fn open(d: *DateInput) void {
    if (Base.open(d, Date.Period, ask, write)) d.notify();
}

fn ask(d: *DateInput) app.Error!?Date.Period {
    const w = &d.group.widget;
    const start = d.written();
    const part: Rectangle = .sized(w.rect.w, w.rect.h);
    if (d.is_period) return Calendar.askPeriod(w, part, start, d.limits, d.crosses);
    const date = try Calendar.ask(w, part, if (start) |p| p.first else null, d.limits) orelse return null;
    return .init(date, date);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const d = from(@constCast(w));
    // Its padding is enough for the box around it, too.
    const size = try d.input.widget.measure();
    return .{ .w = size.w + size.h, .h = size.h };
}

fn layout(w: *Widget) Error!void {
    try fields.layout(w, from(w).input, fields.inside(w).h);
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const d = from(w);
    w.flags.highlight = false;
    const all = w.damage.own();
    if (all) {
        try w.drawBox(c);
        try items.drawArrow(c, try fields.drawButton(w, c, fields.behind(w, fields.inside(w).h), Base.opened == d), .down);
    }
    try fields.drawChild(&d.input.widget, c, all);
}

fn handle(w: *Widget, e: Event) bool {
    const d = from(w);
    switch (e) {
        .push => if (Widget.eventInside(fields.behind(w, fields.inside(w).h))) {
            d.open();
            return true;
        },
        .key => switch (app.current.key) {
            .up, .down => {
                d.open();
                return true;
            },
            else => {},
        },
        else => {},
    }
    return fields.handle(w, d.input, e);
}
