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

/// Whose window is open. Cleared if that one is destroyed meanwhile.
var open_one: ?*ColorInput = null;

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
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*ColorInput {
    const i = try app.gpa.create(ColorInput);
    i.* = .{ .group = .init(&vtable, rect, label), .input = undefined };
    const w = &i.group.widget;
    w.style = &default_style;
    w.flags = .{ .align_left = true, .tab_to_focus = true };
    w.when = .{ .changed = true };
    errdefer w.destroy();
    i.input = try .create(&i.group, .{}, "");
    i.input.columns = 9;
    i.input.widget.style = &input_style;
    i.input.widget.when = .{ .changed = true };
    i.input.widget.setCallback(typed, i);
    try parent.add(w);
    return i;
}

fn from(w: *Widget) *ColorInput {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const i = from(w);
    if (open_one == i) open_one = null;
    i.group.deinit();
    app.gpa.destroy(i);
}

/// Null if the field is empty, or the text is no color.
pub fn value(i: *const ColorInput) ?Color {
    return parse(i.input.text());
}

/// Null makes the field empty. Does not call back.
pub fn setValue(i: *ColorInput, to: ?Color) Error!void {
    _ = app.cancelPendingCallback(&i.group.widget);
    try i.show(to);
    i.told = i.value();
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
    var small: [16]u8 = undefined;
    if (small.len < t.len) return null;
    return Color.parse(std.ascii.lowerString(&small, t));
}

fn show(i: *ColorInput, color: ?Color) Error!void {
    // The sample, too.
    i.group.widget.redraw();
    var buffer: [7]u8 = undefined;
    try i.input.setText(if (color) |c| std.fmt.bufPrint(&buffer, "#{x:0>6}", .{c.pixel()}) catch unreachable else "");
}

fn typed(_: *Widget, data: ?*anyopaque) void {
    const i: *ColorInput = @ptrCast(@alignCast(data.?));
    i.notify();
}

/// This may call back, so do nothing after it.
fn notify(i: *ColorInput) void {
    const now = i.value();
    i.group.widget.redraw();
    if (now == i.told) return;
    i.told = now;
    const w = &i.group.widget;
    if (w.when.changed) return w.doCallback();
    w.flags.changed = true;
    if (w.when.release or w.when.enter_key) app.setPendingCallback(w);
}

/// Waits until a color is chosen. This may call back, so do nothing after it.
fn open(i: *ColorInput) void {
    if (i.input.read_only or open_one != null) return;
    _ = i.input.widget.takeFocus();
    // Leaving another field may have called back.
    if (!i.input.widget.isFocused()) return;
    open_one = i;
    i.group.widget.redraw();
    const chosen = ColorChooser.ask(title, .{ .color = i.value() }, .{ .none = i.allows_none }) catch |err| failed: {
        app.fail(err);
        break :failed null;
    };
    if (open_one != i) return;
    open_one = null;
    i.group.widget.redraw();
    const choice = chosen orelse return;
    i.show(choice.color) catch |err| return app.fail(err);
    i.input.select(i.input.text().len, 0);
    i.notify();
}

/// The sample.
fn button(i: *const ColorInput) Rectangle {
    const w = &i.group.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const side = @max(0, @min(@divTrunc(r.h * 3, 2), r.w));
    return Widget.placedIn(.init(r.right() - side, r.y, side, r.h), r);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const i = from(@constCast(w));
    // Its padding is enough for the box around it, too.
    const size = try i.input.widget.measure();
    return .{ .w = size.w + @divTrunc(size.h * 3, 2), .h = size.h };
}

fn layout(w: *Widget) Error!void {
    const i = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    i.input.widget.resize(Widget.placedIn(.init(r.x, r.y, r.w - i.button().w, r.h), r));
    try i.group.layoutChildren();
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const i = from(w);
    const flags = w.flags;
    w.flags.highlight = false;
    const all = w.damage.own();
    if (all) {
        try w.drawBox(c);
        const r = i.button();
        const own = flags.without(.{ .focused = true, .highlight = true }).with(.{ .output = true, .pushed = open_one == i });
        c.setStyle(w.style, own);
        const box = w.style.get(.button_box);
        try box.draw(c, r);
        try ColorChooser.drawSample(w, c, box.inset(own, r).inset(1), &boxes.thin_down.symbol, i.value());
    }
    const field = &i.input.widget;
    if (all) field.damage = .{ .all = true, .expose = true };
    if (field.damage.any()) try Group.drawChild(field, c);
}

fn handle(w: *Widget, e: Event) bool {
    const i = from(w);
    switch (e) {
        .push => if (Widget.eventInside(i.button())) {
            i.open();
            return true;
        },
        .shortcut => if (w.reallyVisible() and w.testShortcut() and i.input.widget.takeFocus()) {
            i.input.select(i.input.text().len, 0);
            return true;
        },
        .key => switch (app.current.key) {
            // Without alt they go to the next field, where it would be a surprise.
            .down => if (app.current.modifiers.alt) {
                i.open();
                return true;
            },
            .enter, .keypad_enter => if (w.when.enter_key) {
                i.input.select(i.input.text().len, 0);
                if (app.cancelPendingCallback(w) or w.when.not_changed) w.doCallback();
                return true;
            },
            else => {},
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}

test parse {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(Color.rgb(255, 128, 0), parse(" #FF8000 ").?);
    try expectEqual(Color.rgb(255, 128, 0), parse("ff8000").?);
    try expectEqual(Color.rgb(0, 0, 0x80), parse("Navy").?);
    try expectEqual(0, parse("#000000").?.pixel());
    for ([_][]const u8{ "", "#", "7", "88", "#ff8", "#ff800", "#ff80000", "nothing", "+7", "+ff800", "ff_800", "#navy", "a name that is much too long" }) |t| try expectEqual(null, parse(t));
}
