// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Paper to draw on. With the pen of a tablet lines are wider the harder it is pressed, and its other end erases. It works
//! with the mouse, too, whose right button erases.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const Paper = struct {
    widget: flitz.Widget,
    dots: std.ArrayList(Dot) = .empty,
    /// Tells how the pen is held.
    info: *flitz.Input = undefined,

    const Dot = struct { x: f32, y: f32, width: f32, is_first: bool, erases: bool };
    const widest = 16;

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .handle = handle, .destroy = destroy };

    fn from(w: *flitz.Widget) *Paper {
        return @fieldParentPtr("widget", w);
    }

    fn create(parent: *flitz.Group) !*Paper {
        const p = try app.gpa.create(Paper);
        p.* = .{ .widget = .{ .vtable = &vtable, .rect = .{}, .label = "" } };
        errdefer p.widget.destroy();
        try p.widget.setStyle(.box, &flitz.boxes.down.symbol);
        try parent.add(&p.widget);
        return p;
    }

    fn destroy(w: *flitz.Widget) void {
        from(w).dots.deinit(app.gpa);
        w.deinit();
        app.gpa.destroy(from(w));
    }

    fn measure(_: *const flitz.Widget) !flitz.Widget.Size {
        return .{ .w = 420, .h = 260 };
    }

    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const p = from(w);
        switch (e) {
            .enter, .move, .release => {},
            .push, .drag => p.add(e == .push) catch |err| app.fail(err),
            else => return false,
        }
        p.tell() catch |err| app.fail(err);
        return true;
    }

    fn add(p: *Paper, is_first: bool) !void {
        const now = &app.current;
        const erases = if (now.pen) |pen| pen.is_eraser else now.button == .right;
        // The mouse is always pressed as hard as it can be.
        const pressure = if (now.pen != null) now.pressure() else 0.25;
        try p.dots.append(app.gpa, .{
            .x = @floatFromInt(now.x),
            .y = @floatFromInt(now.y),
            .width = if (erases) widest else 1 + pressure * (widest - 1),
            .is_first = is_first,
            .erases = erases,
        });
        p.widget.redraw();
    }

    fn tell(p: *Paper) !void {
        var buffer: [100]u8 = undefined;
        const pen = app.current.pen orelse return p.info.setText("The mouse");
        try p.info.setText(std.fmt.bufPrint(&buffer, "{s}, pressure {d:.2}, tilt {d:.0} and {d:.0}", .{
            if (pen.is_eraser) "The eraser" else "The pen", pen.pressure, pen.tilt_x, pen.tilt_y,
        }) catch unreachable);
    }

    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        const p = from(w);
        try w.drawBox(c);
        try c.pushClip(w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h)));
        defer c.popClip();
        const saved = c.line;
        defer c.line = saved;
        for (p.dots.items, 0..) |d, i| {
            const last = if (d.is_first) d else p.dots.items[i - 1];
            c.color = if (d.erases) w.style.get(.color) else .rgb(0x20, 0x30, 0x60);
            c.line = .{ .width = (d.width + last.width) / 2, .cap = .round };
            try c.addVertex(last.x, last.y);
            try c.addVertex(d.x, d.y);
            try c.strokePath();
        }
    }

    fn clear(_: *flitz.Widget, data: ?*anyopaque) void {
        const p: *Paper = @ptrCast(@alignCast(data.?));
        p.dots.clearRetainingCapacity();
        p.widget.redraw();
    }

    /// For the picture: a line that is pressed harder and harder, and then less.
    fn fill(p: *Paper) !void {
        for (0..61) |i| {
            const t = @as(f32, @floatFromInt(i)) / 60;
            const pressure = @sin(t * std.math.pi);
            try p.dots.append(app.gpa, .{
                .x = 30 + 360 * t,
                .y = 130 + 70 * @sin(t * 3 * std.math.pi),
                .width = 1 + pressure * (widest - 1),
                .is_first = i == 0,
                .erases = false,
            });
        }
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "pen");
    defer window.destroy();
    const g = &window.group;
    const paper: *Paper = try .create(g);
    paper.info = try .createOutput(g, .{}, "");
    const clear: *flitz.Button = try .create(g, .{}, "&Clear");
    clear.widget.setCallback(Paper.clear, paper);
    try g.setLayout(column(&.{ grow(paper), fixed(row(&.{ grow(paper.info), fixed(clear) })) }), .{});
    if (common.isPicture()) try paper.fill();
    try common.run(window);
}
