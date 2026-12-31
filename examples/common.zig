// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lets every example save a picture of its window instead of opening it:
//!   zig build run-hello -- --png hello.png
//! With --rtl before that its widgets go from right to left.
//! In all of them ctrl with plus, minus and 0 makes everything larger and smaller.

const std = @import("std");
const flitz = @import("flitz");

var headless: flitz.Headless = undefined;
var picture: ?[]const u8 = null;

pub fn init(process: std.process.Init) !void {
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    const right_to_left = for (args) |arg| {
        if (std.mem.eql(u8, arg, "--rtl")) break true;
    } else false;
    if (3 <= args.len and std.mem.eql(u8, args[args.len - 2], "--png")) {
        picture = args[args.len - 1];
        headless = .init(process.gpa, process.io);
        return flitz.init(process.gpa, process.io, .{ .backend = headless.backend(), .right_to_left = right_to_left });
    }
    return flitz.init(process.gpa, process.io, .{ .right_to_left = right_to_left, .scale_keys = .everything });
}

/// The room for some lines in the text font of a widget, the widest of which is like this one. For widgets that draw
/// their text themselves; the others know it already.
pub fn textRoom(w: *const flitz.Widget, widest: []const u8, lines: i32) !flitz.Widget.Size {
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const m = try flitz.app.fonts.metrics(font, size);
    return .{
        .w = @intFromFloat(@ceil(try flitz.app.fonts.width(font, size, widest))),
        .h = lines * @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))),
    };
}

/// A picture to look at: hills in the evening, far more of it than a window has room for.
pub fn landscape(gpa: std.mem.Allocator) !flitz.image.Image {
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

pub fn isPicture() bool {
    return picture != null;
}

pub fn run(window: *flitz.Window) !void {
    try window.show();
    const path = picture orelse return flitz.run();
    try flitz.app.check();
    const bytes = try flitz.png.encode(flitz.app.gpa, &window.surface);
    defer flitz.app.gpa.free(bytes);
    try std.Io.Dir.cwd().writeFile(flitz.app.io, .{ .sub_path = path, .data = bytes });
}
