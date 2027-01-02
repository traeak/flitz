// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Colors that run into each other, and numbers for the one that is chosen.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var gpa: std.mem.Allocator = undefined;
var gradient: *flitz.GradientInput = undefined;
var color: *flitz.ColorInput = undefined;
var place: *flitz.ValueInput = undefined;
var sample: *flitz.Widget = undefined;

const sample_vtable: flitz.Widget.VTable = .{ .draw = drawSample, .measure = measureSample, .destroy = destroySample };
fn createSample(g: *flitz.Group) !*flitz.Widget {
    const w = try gpa.create(flitz.Widget);
    w.* = .{ .vtable = &sample_vtable, .rect = .{}, .label = "" };
    errdefer w.destroy();
    try g.add(w);
    return w;
}
fn destroySample(w: *flitz.Widget) void {
    w.deinit();
    gpa.destroy(w);
}
/// As high as some lines of text.
fn measureSample(w: *const flitz.Widget) error{OutOfMemory}!flitz.Widget.Size {
    const room = try common.textRoom(w, "", 10);
    return .{ .w = room.h, .h = room.h };
}

/// Rings with these colors.
fn drawSample(w: *flitz.Widget, c: *flitz.Canvas) error{OutOfMemory}!void {
    try w.drawBackground(c);
    const side: f32 = @floatFromInt(@min(w.rect.w, w.rect.h));
    const x: f32 = @floatFromInt(@divTrunc(w.rect.w, 2));
    const y: f32 = @floatFromInt(@divTrunc(w.rect.h, 2));
    var d = side;
    while (1 < d) : (d -= 2) {
        c.color = gradient.value(1 - d / side);
        try c.addArc(x - d / 2, y - d / 2, d, d, 0, 360);
        try c.fillPath();
    }
}

fn show(_: *flitz.Widget, _: ?*anyopaque) void {
    showStop() catch |err| flitz.app.fail(err);
}
fn showStop() !void {
    const s = gradient.stops.items[gradient.current];
    try color.setValue(s.color);
    try place.setValue(@round(s.at * 1000) / 10);
    sample.redraw();
}
fn setColor(_: *flitz.Widget, _: ?*anyopaque) void {
    gradient.setColor(color.value() orelse return);
    sample.redraw();
}
fn setPlace(_: *flitz.Widget, _: ?*anyopaque) void {
    setStop() catch |err| flitz.app.fail(err);
}
fn setStop() !void {
    // What is typed may be out of the range.
    const at = std.math.clamp(place.value(), 0, 100);
    if (at != place.value()) try place.setValue(at);
    gradient.moveTo(@floatCast(at / 100));
    sample.redraw();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "gradient");
    defer window.destroy();
    const g = &window.group;
    gpa = process.gpa;
    sample = try createSample(g);
    gradient = try .create(g, .{}, "");
    try gradient.setStops(&.{
        .{ .at = 0, .color = .rgb(0xff, 0xf6, 0xc8) },
        .{ .at = 0.2, .color = .rgb(0xff, 0xc8, 0x40) },
        .{ .at = 0.55, .color = .rgb(0xd8, 0x3a, 0x34) },
        .{ .at = 1, .color = .rgb(0x20, 0x18, 0x58) },
    });
    gradient.current = 1;
    gradient.widget.setCallback(show, null);
    color = try .create(g, .{}, "&Color:");
    color.group.widget.setCallback(setColor, null);
    place = try .create(g, .{}, "&Place:");
    try place.setRange(0, 100, 0.1);
    place.group.widget.setCallback(setPlace, null);
    try g.setLayout(column(&.{
        grow(sample),
        fixed(gradient),
        fixed(row(&.{ fixed(color), fixed(place), grow(space) })),
    }), .{ .border = 10 });
    try showStop();
    try common.run(window);
}
