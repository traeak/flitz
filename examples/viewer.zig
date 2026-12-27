// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a picture, which can be a file: zig build run-viewer -- photo.jpg
//! The mouse wheel with ctrl makes it larger, a double click shows all of it, and dragging moves it. It can be turned, and
//! cropped to what is marked. Saving writes what is marked, or else all of it, to a new PNG file.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var view: *flitz.PictureView = undefined;
var sizes: *flitz.ChoiceBar = undefined;
var status: *flitz.Input = undefined;
var marks: *flitz.Button = undefined;
var crops: *flitz.Button = undefined;

/// Hills in the evening, far more of it than a window has room for.
fn landscape(gpa: std.mem.Allocator) !flitz.image.Image {
    const w = 1600;
    const h = 1000;
    const rgba = try gpa.alloc(u8, 4 * w * h);
    for (0..w * h) |i| {
        const x = @as(f32, @floatFromInt(i % w)) / 100;
        const y = @as(f32, @floatFromInt(i / w)) / 100;
        var color = mix(.{ 40, 60, 120 }, .{ 255, 170, 110 }, y / 7);
        const sun = std.math.hypot(x - 11, y - 4.6);
        color = mix(color, .{ 255, 240, 190 }, std.math.clamp((0.8 - sun) * 40, 0, 1) + 0.5 / (1 + sun * sun));
        for (0..5) |n| {
            const k: f32 = @floatFromInt(n);
            const top = 5 + k * 0.9 + (0.9 - 0.1 * k) * @sin(x * (0.5 + 0.23 * k) + 2.1 * k) + 0.12 * @sin(x * 3.1 + 5 * k) + 0.02 * @sin(x * 41 + k);
            color = mix(color, mix(.{ 170, 110, 120 }, .{ 14, 26, 34 }, k / 4), std.math.clamp((y - top) * 60, 0, 1));
        }
        for (rgba[4 * i ..][0..3], color) |*to, v| to.* = @intFromFloat(v);
        rgba[4 * i + 3] = 255;
    }
    return .{ .width = w, .height = h, .rgba = rgba };
}
fn mix(a: [3]f32, b: [3]f32, part: f32) [3]f32 {
    var out: [3]f32 = undefined;
    for (&out, a, b) |*to, from, other| to.* = from + (other - from) * std.math.clamp(part, 0, 1);
    return out;
}

/// After the user has changed it, and at the start.
fn showSize(_: *flitz.Widget, _: ?*anyopaque) void {
    sizes.choose(if (view.fits) 0 else if (view.zoom == 1) 1 else if (view.zoom == 4) 2 else null);
    var buffer: [80]u8 = undefined;
    const i = view.image() orelse return;
    if (view.marked != null) crops.widget.activate() else crops.widget.deactivate();
    const text = if (view.marked) |m|
        std.fmt.bufPrint(&buffer, "{d} x {d} marked", .{ m.w, m.h })
    else if (view.fits)
        std.fmt.bufPrint(&buffer, "{d} x {d}, all of it", .{ i.width, i.height })
    else
        std.fmt.bufPrint(&buffer, "{d} x {d}, {d:.0}%", .{ i.width, i.height, 100 * view.zoom });
    status.setText(text catch unreachable) catch |err| flitz.app.fail(err);
}

fn setSize(w: *flitz.Widget, data: ?*anyopaque) void {
    switch (sizes.value() orelse return) {
        0 => view.fit(),
        else => |n| view.setZoom(if (n == 1) 1 else 4) catch |err| return flitz.app.fail(err),
    }
    showSize(w, data);
}

fn turn(w: *flitz.Widget, data: ?*anyopaque) void {
    view.turn(.right) catch |err| return flitz.app.fail(err);
    showSize(w, data);
}

fn setMarking(w: *flitz.Widget, data: ?*anyopaque) void {
    view.marking = marks.value();
    if (!view.marking) view.mark(null);
    view.group.widget.redraw();
    showSize(w, data);
}

fn crop(w: *flitz.Widget, data: ?*anyopaque) void {
    const part = view.cropped(flitz.app.gpa) catch |err| return flitz.app.fail(err);
    view.setImage(part orelse return);
    showSize(w, data);
}

fn save(_: *flitz.Widget, _: ?*anyopaque) void {
    ask() catch |err| flitz.app.fail(err);
}
fn ask() flitz.app.Error!void {
    const gpa = flitz.app.gpa;
    const picture = try view.cropped(gpa) orelse return;
    defer picture.deinit(gpa);
    const result = try flitz.FileChooser.ask(if (view.marked == null) "Save the picture" else "Save what is marked", .{
        .kind = .save,
        .name = "picture.png",
        .filters = &.{.{ .label = "PNG pictures", .pattern = "*.png" }},
    }) orelse return;
    defer result.deinit();
    const bytes = try flitz.png.encodeImage(gpa, picture);
    defer gpa.free(bytes);
    std.Io.Dir.cwd().writeFile(flitz.app.io, .{ .sub_path = result.path(), .data = bytes }) catch |err|
        return flitz.dialog.alert("{s} cannot be written: {s}", .{ result.path(), @errorName(err) });
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "viewer");
    defer window.destroy();
    const g = &window.group;

    sizes = try .create(g, .{}, "");
    for ([_][]const u8{ "&All of it", "&Its own size", "&Four times" }) |label| _ = try sizes.add(label);
    sizes.group.widget.setCallback(setSize, null);
    const turns: *flitz.Button = try .create(g, .{}, "&Turn");
    turns.widget.setCallback(turn, null);
    marks = try .createCheck(g, .{}, "&Mark a part");
    marks.widget.setCallback(setMarking, null);
    crops = try .create(g, .{}, "&Crop");
    crops.widget.setCallback(crop, null);
    const saves: *flitz.Button = try .create(g, .{}, "&Save…");
    saves.widget.setCallback(save, null);
    view = try .create(g, .{}, "");
    // For the size of what is marked.
    view.group.widget.when.changed = true;
    view.group.widget.setCallback(showSize, null);
    status = try .createOutput(g, .{}, "");
    // As wide as the longest text that it is likely to show.
    const shown = &status.widget;
    shown.wanted.w = shown.withPadding(try common.textRoom(shown, "88888 x 88888, all of it", 1), shown.style.get(.box)).w;

    const gpa = flitz.app.gpa;
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    const name: ?[]const u8 = if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) args[1] else null;
    if (name) |path| {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(flitz.app.io, path, gpa, .limited(256 << 20));
        defer gpa.free(bytes);
        try view.setBytes(bytes);
    } else view.setImage(try landscape(gpa));

    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(sizes), fixed(turns), fixed(marks), fixed(crops), fixed(saves), grow(space), fixed(status) })),
        grow(view),
    }), .{ .border = 8 });
    showSize(shown, null);
    try common.run(window);
}
