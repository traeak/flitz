// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field to draw in with the mouse or a pen, and one for a signature.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;
const SketchInput = flitz.SketchInput;

var sketch: *SketchInput = undefined;
var signature: *SketchInput = undefined;
var color: *flitz.ColorInput = undefined;
var width: *flitz.ValueInput = undefined;
var undo: *flitz.Button = undefined;
var redo: *flitz.Button = undefined;

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show();
}
fn show() void {
    if (0 < sketch.step) undo.widget.activate() else undo.widget.deactivate();
    if (sketch.step < sketch.steps) redo.widget.activate() else redo.widget.deactivate();
}
fn setColor(_: *flitz.Widget, _: ?*anyopaque) void {
    sketch.color = color.value() orelse return;
}
fn setWidth(_: *flitz.Widget, _: ?*anyopaque) void {
    sketch.width = @floatCast(width.value());
}
fn setTool(w: *flitz.Widget, _: ?*anyopaque) void {
    sketch.tool = if (w.flags.state) .erase else .draw;
}
fn undoOne(_: *flitz.Widget, _: ?*anyopaque) void {
    _ = sketch.undo();
    show();
}
fn redoOne(_: *flitz.Widget, _: ?*anyopaque) void {
    _ = sketch.redo();
    show();
}
fn clear(_: *flitz.Widget, data: ?*anyopaque) void {
    const s: *SketchInput = @ptrCast(@alignCast(data.?));
    s.clear();
    show();
}

/// Something to begin with: a boat on the sea.
fn fill() !void {
    const brown: flitz.Color = .rgb(0x7a, 0x4a, 0x20);
    const blue: flitz.Color = .rgb(0x2a, 0x6a, 0xc8);
    const red: flitz.Color = .rgb(0xd0, 0x38, 0x30);
    try sketch.add(.{ .width = 5, .color = brown, .points = &.{ .{ .x = 90, .y = 120 }, .{ .x = 105, .y = 145 }, .{ .x = 125, .y = 152 }, .{ .x = 190, .y = 152 }, .{ .x = 210, .y = 144 }, .{ .x = 226, .y = 120 }, .{ .x = 226, .y = 120 }, .{ .x = 90, .y = 120 } } });
    try sketch.add(.{ .width = 4, .color = brown, .points = &.{ .{ .x = 150, .y = 118 }, .{ .x = 150, .y = 22 } } });
    try sketch.add(.{ .width = 3, .color = red, .points = &.{ .{ .x = 156, .y = 26 }, .{ .x = 186, .y = 62 }, .{ .x = 204, .y = 106 }, .{ .x = 204, .y = 106 }, .{ .x = 156, .y = 106 } } });
    for ([_]f32{ 165, 185 }, [_]f32{ 0, 14 }) |y, start| {
        var points: [90]SketchInput.Point = undefined;
        for (&points, 0..) |*p, i| {
            const t: f32 = @floatFromInt(i);
            // Harder and less hard by turns, as with a pen.
            p.* = .{ .x = 20 + start + 3 * t, .y = y + 5 * @sin(t / 3), .pressure = 0.5 + 0.5 * @cos(t / 3) };
        }
        try sketch.add(.{ .width = 5, .color = blue, .points = &points });
    }
    sketch.widget.redraw();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "sketch");
    defer window.destroy();
    const g = &window.group;
    sketch = try .create(g, .{}, "");
    sketch.width = 3;
    sketch.widget.setCallback(changed, null);
    // As high as some lines of text, and with room for some letters in each.
    const room = try common.textRoom(&sketch.widget, "nnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnnn", 15);
    sketch.widget.wanted = .{ .w = room.w, .h = room.h };
    color = try .create(g, .{}, "&Color:");
    try color.setValue(.rgb(0x20, 0x30, 0x60));
    sketch.color = color.value();
    color.group.widget.setCallback(setColor, null);
    width = try .create(g, .{}, "&Width:");
    try width.setRange(1, 40, 1);
    try width.setValue(sketch.width);
    width.group.widget.setCallback(setWidth, null);
    const eraser: *flitz.Button = try .createCheck(g, .{}, "&Eraser");
    eraser.widget.setCallback(setTool, null);
    undo = try .create(g, .{}, "&Undo");
    undo.widget.setCallback(undoOne, null);
    redo = try .create(g, .{}, "&Redo");
    redo.widget.setCallback(redoOne, null);
    const all: *flitz.Button = try .create(g, .{}, "C&lear");
    all.widget.setCallback(clear, sketch);
    signature = try .create(g, .{}, "&Signature:");
    signature.has_line = true;
    signature.widget.wanted = .{ .w = @divTrunc(room.w, 2), .h = @divTrunc(room.h, 3) };
    const again: *flitz.Button = try .create(g, .{}, "&Again");
    again.widget.setCallback(clear, signature);
    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(color), fixed(width), fixed(eraser), fixed(undo), fixed(redo), fixed(all), grow(space) })),
        grow(sketch),
        fixed(row(&.{ grow(signature), fixed(again) })),
    }), .{ .border = 10 });
    if (common.isPicture()) try fill();
    show();
    try common.run(window);
}
