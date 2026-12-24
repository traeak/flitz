// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Pictures that depend on the state of a widget, one that moves, a tiled background, labels that
//! belong to another widget, and the color map. The right mouse button opens a menu
//! with a title.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const stack = flitz.layout.stack;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const side = 32;

/// A lamp in this color.
fn lamp(gpa: std.mem.Allocator, color: [3]u8) !flitz.ImageSymbol {
    const rgba = try gpa.alloc(u8, side * side * 4);
    for (0..side * side) |i| {
        const x = @as(f32, @floatFromInt(i % side)) + 0.5 - side / 2;
        const y = @as(f32, @floatFromInt(i / side)) + 0.5 - side / 2;
        const edge = std.math.clamp(side / 2 - @sqrt(x * x + y * y), 0, 1);
        const shine = std.math.clamp(1 - @sqrt((x + 5) * (x + 5) + (y + 5) * (y + 5)) / 14, 0, 1);
        for (color, rgba[4 * i ..][0..3]) |c, *to| {
            const v: f32 = @floatFromInt(c);
            to.* = @intFromFloat(v + (255 - v) * shine);
        }
        rgba[4 * i + 3] = @intFromFloat(255 * edge);
    }
    return .{ .image = .{ .width = side, .height = side, .rgba = rgba } };
}

/// Light and dark stripes, of which every tile has one piece.
fn stripes(gpa: std.mem.Allocator) !flitz.ImageSymbol {
    const n = 12;
    const rgba = try gpa.alloc(u8, n * n * 4);
    for (0..n * n) |i| {
        const v: u8 = if ((i % n + i / n) % n < n / 2) 214 else 224;
        rgba[4 * i ..][0..4].* = .{ v, v, v, 255 };
    }
    return .{ .image = .{ .width = n, .height = n, .rgba = rgba } };
}

var sample: *flitz.Widget = undefined;
var map: *flitz.ColorMap = undefined;

fn show(color: flitz.Color) !void {
    try sample.setStyle(.color, color);
    sample.redraw();
    var buffer: [20]u8 = undefined;
    try sample.copyLabel(std.fmt.bufPrint(&buffer, "{d}", .{@backingInt(color)}) catch unreachable);
    try sample.setStyle(.label_color, flitz.Color.black.contrast(color));
}
fn picked(_: *flitz.Widget, _: ?*anyopaque) void {
    show(map.color() orelse return) catch |err| flitz.app.fail(err);
}
fn choose(w: *flitz.Widget, _: ?*anyopaque) void {
    const color = flitz.ColorMap.ask(w, map.color()) catch |err| return flitz.app.fail(err);
    map.setColor(color orelse return);
    picked(w, null);
}
fn enable(w: *flitz.Widget, data: ?*anyopaque) void {
    const target: *flitz.Widget = @ptrCast(@alignCast(data.?));
    if (w.flags.state) target.activate() else target.deactivate();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const gpa = process.arena.allocator();
    const off = try lamp(gpa, .{ 110, 110, 110 });
    const near = try lamp(gpa, .{ 150, 150, 120 });
    const on = try lamp(gpa, .{ 250, 180, 0 });
    const dim = try lamp(gpa, .{ 200, 200, 200 });
    const light: flitz.StateImage = .init(&off.symbol, &.{
        .{ .flags = .{ .highlight = true }, .symbol = &near.symbol },
        .{ .flags = .{ .state = true }, .symbol = &on.symbol },
        .{ .flags = .{ .inactive_r = true }, .symbol = &dim.symbol },
    });
    const tile = try stripes(gpa);
    const background: flitz.TiledImage = .init(&tile.symbol);

    const window: *flitz.Window = try .create(0, 0, "pictures");
    defer window.destroy();
    const g = &window.group;
    try g.widget.setStyle(.box, &background.symbol);

    // Every widget that asks for this name gets the same one, which is read once.
    const ball: *flitz.SharedImage = try .getBytes("moving.gif", @embedFile("moving.gif"));
    // Its 120 pixels are shown as 32.
    ball.symbol.density = 3.75;
    const moving: *flitz.Button = try .create(g, .{}, "");
    moving.widget.image = &ball.symbol.symbol;

    var lamps: [3]*flitz.Button = undefined;
    for (&lamps, 0..) |*l, i| {
        l.* = try .create(g, .{}, "");
        l.*.widget.type = .toggle;
        l.*.widget.image = &light.symbol;
        _ = l.*.widget.setState(i == 1);
    }
    lamps[2].widget.deactivate();

    const check: *flitz.Button = try .createCheck(g, .{}, "");
    check.widget.tooltip = "The label belongs to the check mark,\nand has the same tooltip";
    const agree: *flitz.Label = try .create(g, "&Use a name", &check.widget);
    const name: *flitz.Input = try .create(g, .{}, "");
    const name_label: *flitz.Label = try .createLeading(g, "&Name:", &name.widget);
    name.widget.deactivate();
    check.widget.setCallback(enable, &name.widget);

    sample = try .create(g, .{}, "");
    sample.wanted.h = 40;
    try sample.setStyle(.box, &flitz.boxes.rounded_shadow.symbol);
    // The mouse pointer over it is a small lamp that points with its middle.
    const pointer: flitz.CursorPicture = .{ .image = on.image, .x = side / 2, .y = side / 2, .density = 1.5 };
    sample.cursor = .{ .picture = &pointer };
    const button: *flitz.Button = try .create(g, .{}, "&Choose a color...");
    button.widget.setCallback(choose, null);
    map = try .create(g, .{}, "");
    map.setColor(.windows_blue);
    map.widget.setCallback(picked, null);
    try show(.windows_blue);

    const context: *flitz.Menu = try .create(.context, g, .{}, "A title");
    for ([_][]const u8{ "First", "Second", "Third" }) |text| _ = try context.add(text, null, null);

    try g.setLayout(stack(&.{ fixed(row(&.{
        grow(column(&.{
            fixed(row(&.{ fixed(lamps[0]), fixed(lamps[1]), fixed(lamps[2]), fixed(moving), grow(space) })),
            fixed(row(&.{ fixed(check), fixed(agree), grow(space) })),
            fixed(row(&.{ fixed(name_label), grow(name) })),
            grow(space),
            fixed(sample),
            fixed(button),
        })),
        fixed(map),
    })), fixed(context) }), .{ .border = 8 });
    try common.run(window);
}
