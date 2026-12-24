// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lines with dashes, ends and corners of all kinds, and a curve whose points can be dragged. The paper is a widget of its own.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const Paper = struct {
    widget: flitz.Widget,
    line: flitz.Line = .{ .width = 7 },
    curve: [4][2]f32 = .{ .{ 30, 250 }, .{ 90, 130 }, .{ 190, 275 }, .{ 260, 180 } },
    /// The point that is dragged.
    held: ?usize = null,

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

    fn from(w: *flitz.Widget) *Paper {
        return @fieldParentPtr("widget", w);
    }

    fn create(parent: *flitz.Group) !*Paper {
        const p = try flitz.app.gpa.create(Paper);
        p.* = .{ .widget = .{ .vtable = &vtable, .rect = .{}, .label = "" } };
        errdefer p.widget.destroy();
        try p.widget.setStyle(.box, &flitz.boxes.down.symbol);
        try p.widget.setStyle(.color, .white);
        try parent.add(&p.widget);
        return p;
    }

    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        flitz.app.gpa.destroy(from(w));
    }

    fn measure(_: *const flitz.Widget) !flitz.Widget.Size {
        return .{ .w = 290, .h = 290 };
    }

    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        const p = from(w);
        try w.drawBox(c);
        try c.pushClip(w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h)));
        defer c.popClip();
        // Other widgets are drawn with the same canvas.
        const saved = c.line;
        defer c.line = saved;

        c.color = .rgb(0xf4, 0xd9, 0xa0);
        try c.addPie(180, 20, 90, 90, 30, 330);
        try c.fillPath();
        c.line = p.line;
        c.color = .rgb(0x2a, 0x5a, 0x9a);
        for ([_][2]f32{ .{ 25, 100 }, .{ 60, 25 }, .{ 95, 100 }, .{ 130, 25 }, .{ 130, 100 } }) |v| try c.addVertex(v[0], v[1]);
        try c.strokePath();
        c.color = .rgb(0xb0, 0x50, 0x20);
        try c.addPie(180, 20, 90, 90, 30, 330);
        try c.strokePath();
        c.color = .rgb(0x30, 0x80, 0x50);
        try c.addCurve(p.curve);
        try c.strokePath();

        c.line = .{ .dashes = .dot };
        c.color = .gray50;
        for (p.curve) |v| try c.addVertex(v[0], v[1]);
        try c.strokePath();
        c.color = .black;
        for (p.curve) |v| {
            try c.addArc(v[0] - 4, v[1] - 4, 8, 8, 0, 360);
            try c.fillPath();
        }
    }

    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const p = from(w);
        const x: f32 = @floatFromInt(std.math.clamp(flitz.app.current.x, 0, w.rect.w));
        const y: f32 = @floatFromInt(std.math.clamp(flitz.app.current.y, 0, w.rect.h));
        switch (e) {
            .push => {
                var nearest: f32 = 12;
                p.held = null;
                for (p.curve, 0..) |v, i| {
                    const d = std.math.hypot(v[0] - x, v[1] - y);
                    if (d < nearest) {
                        nearest = d;
                        p.held = i;
                    }
                }
            },
            .drag => if (p.held) |i| {
                p.curve[i] = .{ x, y };
                w.redraw();
            },
            else => return flitz.Widget.handleDefault(w, e),
        }
        return true;
    }
};

var paper: *Paper = undefined;
var dashes: *flitz.Menu = undefined;
var caps: *flitz.Menu = undefined;
var joins: *flitz.Menu = undefined;
var width: *flitz.ValueSlider = undefined;

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    const kinds = [_]flitz.Line.Dashes{ .solid, .dash, .dot, .dash_dot, .dash_dot_dot, .{ .lengths = &.{ 20, 5, 5, 5 } } };
    paper.line = .{
        .width = @floatCast(width.value()),
        .dashes = kinds[dashes.value() orelse 0],
        .cap = @fromBackingInt(@intCast(caps.value() orelse 0)),
        .join = @fromBackingInt(@intCast(joins.value() orelse 0)),
    };
    paper.widget.redraw();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "lines");
    defer window.destroy();
    const g = &window.group;
    paper = try .create(g);
    const names = [_][]const []const u8{
        &.{ "Solid", "Dashes", "Dots", "Dash and dot", "Dash and two dots", "Lengths of its own" },
        &.{ "Flat", "Round", "Square" },
        &.{ "Miter", "Round", "Bevel" },
    };
    for ([_]**flitz.Menu{ &dashes, &caps, &joins }, [_][]const u8{ "&Dashes:", "&Ends:", "&Corners:" }, names) |menu, label, list| {
        menu.* = try .create(.choice, g, .{}, label);
        for (list) |name| _ = try menu.*.add(name, null, null);
        menu.*.widget().setCallback(changed, null);
    }
    width = try .create(.horizontal, g, .{}, "&Width:");
    try width.setRange(0, 24, 1);
    try width.setValue(7);
    width.group.widget.setCallback(changed, null);
    try g.setLayout(row(&.{
        grow(paper),
        fixed(column(&.{ fixed(dashes), fixed(caps), fixed(joins), fixed(width), grow(space) })),
    }), .{ .border = 6, .spacing = 6 });
    try common.run(window);
}
