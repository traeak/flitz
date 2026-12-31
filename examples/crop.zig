// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Puts the right part of a picture into a frame, which can be a file: zig build run-crop -- photo.jpg
//! Drag the picture, make it larger with the mouse wheel, and drag beside the frame to turn it. At the right is the result.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var view: *flitz.CropView = undefined;
var shapes: *flitz.ChoiceBar = undefined;
var larger: *flitz.Slider = undefined;
var tilt: *flitz.Slider = undefined;
var result: *flitz.Picture = undefined;
var numbers: *flitz.Input = undefined;

/// How many pixels the longer side of the result has.
const result_side = 128;

const Shape = struct { name: []const u8, proportion: f64, is_round: bool = false };
const all_shapes = [_]Shape{
    .{ .name = "&Round", .proportion = 1, .is_round = true },
    .{ .name = "&Square", .proportion = 1 },
    .{ .name = "&Wide", .proportion = 16.0 / 9.0 },
    .{ .name = "&Upright", .proportion = 3.0 / 4.0 },
};

fn resultSize() flitz.image.Size {
    const p = view.proportion;
    return .{
        .width = @intFromFloat(@round(result_side * @min(1, p))),
        .height = @intFromFloat(@round(result_side * @min(1, 1 / p))),
    };
}

/// After the user has changed something in the view.
fn show(_: *flitz.Widget, _: ?*anyopaque) void {
    larger.setValue(view.place.zoom);
    tilt.setValue(view.place.tilt);
    showResult() catch |err| flitz.app.fail(err);
}
fn showResult() !void {
    result.setImage(try view.cropped(flitz.app.gpa, resultSize()) orelse return);
    const size = view.pixelSize() orelse return;
    var buffer: [80]u8 = undefined;
    try numbers.setText(std.fmt.bufPrint(&buffer, "{d} x {d}, {d:.1}°", .{ size.width, size.height, view.place.tilt }) catch unreachable);
}

fn setShape(w: *flitz.Widget, data: ?*anyopaque) void {
    const s = all_shapes[shapes.value() orelse return];
    view.is_round = s.is_round;
    view.setProportion(s.proportion);
    view.widget.redraw();
    show(w, data);
}
fn setLarger(w: *flitz.Widget, data: ?*anyopaque) void {
    view.setZoom(larger.value());
    show(w, data);
}
fn setTilt(w: *flitz.Widget, data: ?*anyopaque) void {
    view.setTilt(tilt.value());
    show(w, data);
}
fn turn(w: *flitz.Widget, data: ?*anyopaque) void {
    view.turn(.right) catch |err| return flitz.app.fail(err);
    show(w, data);
}
fn reset(w: *flitz.Widget, data: ?*anyopaque) void {
    view.setPlace(.{});
    show(w, data);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "crop");
    defer window.destroy();
    const g = &window.group;

    shapes = try .create(g, .{}, "");
    for (all_shapes) |s| _ = try shapes.add(s.name);
    shapes.choose(0);
    shapes.group.widget.setCallback(setShape, null);
    const turns: *flitz.Button = try .create(g, .{}, "&Turn");
    turns.widget.setCallback(turn, null);
    const resets: *flitz.Button = try .create(g, .{}, "All of &it");
    resets.widget.setCallback(reset, null);
    view = try .create(g, .{}, "");
    view.is_round = true;
    view.widget.setCallback(show, null);
    larger = try .create(.horizontal, g, .{}, "");
    larger.setRange(1, view.most_zoom, 0);
    larger.widget.when.changed = true;
    larger.widget.setCallback(setLarger, null);
    tilt = try .create(.horizontal, g, .{}, "");
    tilt.setRange(-45, 45, 0.5);
    tilt.widget.when.changed = true;
    tilt.widget.setCallback(setTilt, null);
    const enlarges: *flitz.Label = try .createLeading(g, "Si&ze:", &larger.widget);
    const tilts: *flitz.Label = try .createLeading(g, "Ti&lt:", &tilt.widget);
    result = try .create(g, .{});
    // So that nothing moves with another shape.
    try result.widget.setStyle(.color, .gray75);
    result.widget.wanted = .{ .w = result_side, .h = result_side };
    numbers = try .createOutput(g, .{}, "");
    const shown = &numbers.widget;
    shown.wanted.w = shown.withPadding(try common.textRoom(shown, "8888 x 8888, -88.8°", 1), shown.style.get(.box)).w;

    const gpa = flitz.app.gpa;
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    const name: ?[]const u8 = if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) args[1] else null;
    if (name) |path| {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(flitz.app.io, path, gpa, .limited(256 << 20));
        defer gpa.free(bytes);
        try view.setBytes(bytes);
    } else {
        view.setImage(try common.landscape(gpa));
        view.setPlace(.{ .x = 0.66, .y = 0.52, .zoom = 1.6, .tilt = -6 });
    }

    try g.setLayout(row(&.{
        grow(column(&.{
            fixed(row(&.{ fixed(shapes), grow(space), fixed(turns), fixed(resets) })),
            grow(view),
            fixed(row(&.{ fixed(enlarges), grow(larger) })),
            fixed(row(&.{ fixed(tilts), grow(tilt) })),
        })),
        fixed(column(&.{ fixed(result), fixed(numbers), grow(space) })),
    }), .{ .border = 8 });
    show(shown, null);
    _ = view.widget.takeFocus();
    try common.run(window);
}
