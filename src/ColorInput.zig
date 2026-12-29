// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for a color, as #ff8000 or by its name, with a sample beside it. A click on that opens a ColorChooser.

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const ColorChooser = @import("ColorChooser.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const fields = @import("fields.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ColorInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };
pub var input_style: Style = .{ .parent = &Style.default, .box = &boxes.flat.symbol };

/// Of the window with the chooser. Change it for another language.
pub var title: []const u8 = "Color";

group: Group,
input: *Input,
/// If no color can be chosen in the window, too. The field can always be empty.
allows_none: bool = false,
/// What the program was told last.
told: ?Color = null,
told_empty: bool = true,

const Base = fields.Of(ColorInput);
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

/// The label goes to the left of it. This calls back when value() is another one, also when it becomes null, and when isEmpty() is
/// another one while there is none; with when.release only when the user is done with it.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*ColorInput {
    const i = try Base.create(parent, rect, label, &vtable, &default_style, notify, .{ .group = undefined, .input = undefined });
    i.input.columns = 9;
    i.input.widget.style = &input_style;
    return i;
}

/// Null if the field is empty, or the text is no color.
pub fn value(i: *const ColorInput) ?Color {
    return parse(i.input.text());
}

/// Tells an empty field from a text that is no color.
pub fn isEmpty(i: *const ColorInput) bool {
    return std.mem.trim(u8, i.input.text(), " ").len == 0;
}

/// Null makes the field empty. Does not call back.
pub fn setValue(i: *ColorInput, to: ?Color) Error!void {
    _ = app.cancelPendingCallback(&i.group.widget);
    try i.show(to);
    i.told = i.value();
    i.told_empty = i.isEmpty();
}

/// Only what is complete, so that typing #ff8000 does not go through #ff8.
fn parse(text: []const u8) ?Color {
    const t = std.mem.trim(u8, text, " ");
    const digits = if (std.mem.startsWith(u8, t, "#")) t[1..] else t;
    var is_hex = true;
    var is_name = digits.len == t.len;
    for (digits) |c| {
        if (!std.ascii.isHex(c)) is_hex = false;
        if (!std.ascii.isAlphabetic(c)) is_name = false;
    }
    if (if (is_hex) digits.len != 6 else !is_name) return null;
    return Color.parse(t);
}

fn show(i: *ColorInput, color: ?Color) Error!void {
    // The sample, too.
    i.group.widget.redraw();
    var buffer: [7]u8 = undefined;
    try i.input.setText(if (color) |c| std.fmt.bufPrint(&buffer, "#{x:0>6}", .{c.pixel()}) catch unreachable else "");
}

/// This may call back, so do nothing after it.
fn notify(i: *ColorInput) void {
    const now = i.value();
    i.group.widget.redraw();
    const empty = i.isEmpty();
    if (now == i.told and empty == i.told_empty) return;
    i.told = now;
    i.told_empty = empty;
    const w = &i.group.widget;
    w.tellChange();
}

/// Waits until a color is chosen. This may call back, so do nothing after it.
fn open(i: *ColorInput) void {
    if (Base.open(i, ?Color, ask, show)) i.notify();
}

/// Null in it is for no color.
fn ask(i: *ColorInput) app.Error!??Color {
    const choice = try ColorChooser.ask(title, .{ .color = i.value() }, .{ .none = i.allows_none }) orelse return null;
    return choice.color;
}

/// The sample is wider than it is high.
fn sampleWidth(w: *const Widget) i32 {
    return @divTrunc(fields.inside(w).h * 3, 2);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const i = from(@constCast(w));
    // Its padding is enough for the box around it, too.
    const size = try i.input.widget.measure();
    return .{ .w = size.w + @divTrunc(size.h * 3, 2), .h = size.h };
}

fn layout(w: *Widget) Error!void {
    try fields.layout(w, from(w).input, sampleWidth(w));
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const i = from(w);
    w.flags.highlight = false;
    const all = w.damage.own();
    if (all) {
        try w.drawBox(c);
        const r = try fields.drawButton(w, c, fields.behind(w, sampleWidth(w)), Base.opened == i);
        try ColorChooser.drawSample(w, c, r.inset(1), &boxes.thin_down.symbol, i.value());
    }
    try fields.drawChild(&i.input.widget, c, all);
}

fn handle(w: *Widget, e: Event) bool {
    const i = from(w);
    switch (e) {
        .push => if (Widget.eventInside(fields.behind(w, sampleWidth(w)))) {
            i.open();
            return true;
        },
        .key => switch (app.current.key) {
            // Without alt they go to the next field, where it would be a surprise.
            .down => if (app.current.modifiers.alt) {
                i.open();
                return true;
            },
            else => {},
        },
        else => {},
    }
    return fields.handle(w, i.input, e);
}

test parse {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(Color.rgb(255, 128, 0), parse(" #FF8000 ").?);
    try expectEqual(Color.rgb(255, 128, 0), parse("ff8000").?);
    try expectEqual(Color.rgb(0, 0, 0x80), parse("Navy").?);
    try expectEqual(Color.rgb(0xfa, 0xfa, 0xd2), parse("LightGoldenrodYellow").?);
    try expectEqual(0, parse("#000000").?.pixel());
    for ([_][]const u8{ "", "#", "7", "88", "#ff8", "#ff800", "#ff80000", "nothing", "+7", "+ff800", "ff_800", "#navy", "a name that is much too long" }) |t| try expectEqual(null, parse(t));
}
