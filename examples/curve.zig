// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A ball with light on it: a point says where the light comes from, and a curve how bright each part of the ball is.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

var light: *flitz.PointInput = undefined;
var curve: *flitz.CurveInput = undefined;
var numbers: *flitz.Input = undefined;

const Ball = struct {
    widget: flitz.Widget,
    gpa: std.mem.Allocator,

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .destroy = destroy };

    fn create(g: *flitz.Group, gpa: std.mem.Allocator) !*Ball {
        const b = try gpa.create(Ball);
        b.* = .{ .widget = .{ .vtable = &vtable, .rect = .{}, .label = "" }, .gpa = gpa };
        errdefer b.widget.destroy();
        try g.add(&b.widget);
        return b;
    }
    fn destroy(w: *flitz.Widget) void {
        const b: *Ball = @alignCast(@fieldParentPtr("widget", w));
        w.deinit();
        b.gpa.destroy(b);
    }
    /// As high as some lines of text.
    fn measure(w: *const flitz.Widget) error{OutOfMemory}!flitz.Widget.Size {
        const side = (try common.textRoom(w, "", 14)).h;
        return .{ .w = side, .h = side };
    }
    fn draw(w: *flitz.Widget, c: *flitz.Canvas) error{OutOfMemory}!void {
        const b: *Ball = @alignCast(@fieldParentPtr("widget", w));
        try w.drawBackground(c);
        const side = @min(w.rect.w, w.rect.h);
        if (side < 2) return;
        // As many pixels as the screen has there.
        const r: flitz.Rectangle = .init(@divTrunc(w.rect.w - side, 2), @divTrunc(w.rect.h - side, 2), side, side);
        const n: usize = @intCast(c.transform(r).w);
        const rgba = try b.gpa.alloc(u8, 4 * n * n);
        defer b.gpa.free(rgba);
        // Looking up a table is faster than asking the curve for each pixel.
        var shades: [256]u8 = undefined;
        for (&shades, 0..) |*s, i| s.* = @intFromFloat(@round(255 * curve.value(@as(f32, @floatFromInt(i)) / 255)));
        const lx: f32 = @floatCast(light.across.value / 100);
        const ly: f32 = @floatCast(light.up.value / 100);
        const length = @sqrt(lx * lx + ly * ly + 0.5);
        const half = @as(f32, @floatFromInt(n)) / 2;
        for (0..n) |j| for (0..n) |i| {
            const x = (@as(f32, @floatFromInt(i)) + 0.5) / half - 1;
            const y = 1 - (@as(f32, @floatFromInt(j)) + 0.5) / half;
            const from_middle = @sqrt(x * x + y * y);
            const z = @sqrt(@max(0, 1 - x * x - y * y));
            const falls = @max(0, (x * lx + y * ly + z * @sqrt(0.5)) / length);
            const shade = shades[@intFromFloat(@round(255 * @min(1, falls)))];
            // Its edge covers only a part of the pixels there.
            const covers = std.math.clamp((1 - from_middle) * half + 0.5, 0, 1);
            rgba[4 * (j * n + i) ..][0..4].* = .{ shade, shade, shade, @intFromFloat(@round(255 * covers)) };
        };
        c.drawImageIn(rgba, @intCast(n), r);
    }
};

fn show(_: *flitz.Widget, data: ?*anyopaque) void {
    const ball: *Ball = @ptrCast(@alignCast(data.?));
    showNumbers(ball) catch |err| flitz.app.fail(err);
}
fn showNumbers(ball: *Ball) !void {
    const p = curve.points.items[curve.current];
    var buffer: [100]u8 = undefined;
    try numbers.setText(std.fmt.bufPrint(&buffer, "Light {d:.0}, {d:.0}. Point {d} of {d}: {d:.2}, {d:.2}", .{
        light.across.value, light.up.value, curve.current + 1, curve.points.items.len, p.x, p.y,
    }) catch unreachable);
    ball.widget.redraw();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "curve");
    defer window.destroy();
    const g = &window.group;
    light = try .create(g, .{}, "Light");
    light.setRange(.across, -100, 100, 1);
    light.setRange(.up, -100, 100, 1);
    light.setValues(-40, 60);
    curve = try .create(g, .{}, "Brightness");
    try curve.setPoints(&.{ .{ .x = 0, .y = 0.08 }, .{ .x = 0.4, .y = 0.3 }, .{ .x = 0.75, .y = 0.8 }, .{ .x = 1, .y = 1 } });
    const ball: *Ball = try .create(g, process.gpa);
    numbers = try .createOutput(g, .{}, "");
    light.widget.setCallback(show, ball);
    curve.widget.setCallback(show, ball);
    try g.setLayout(column(&.{
        grow(row(&.{ grow(light), grow(curve), grow(&ball.widget) })),
        fixed(numbers),
    }), .{ .border = 10 });
    try showNumbers(ball);
    _ = curve.widget.takeFocus();
    try common.run(window);
}
