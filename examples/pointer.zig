// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The window becomes larger and smaller, and the mouse stays on the button. Another button sends it to the middle.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var window: *flitz.Window = undefined;
var place: *flitz.Input = undefined;

fn resize(button: *flitz.Widget, by: i32) !void {
    if (window.state != .normal) return;
    const w = window.widget();
    const old = w.rect;
    const was = button.rect.moved(old.x, old.y);
    const mouse = app.mousePlace();
    const least = try w.measure();
    w.resize(.init(old.x, old.y, @max(least.w, old.w + by), @max(least.h, old.h + by)));
    // It may have been pressed with a key while the mouse is elsewhere.
    const p = mouse orelse return;
    if (!was.contains(p.x, p.y)) return;
    // Or else it would be arranged later, before the window is drawn.
    try w.layout();
    const is = button.rect.moved(w.rect.x, w.rect.y);
    _ = app.moveMouse(p.x + is.x - was.x, p.y + is.y - was.y);
}
fn larger(w: *flitz.Widget, _: ?*anyopaque) void {
    resize(w, 40) catch |err| app.fail(err);
}
fn smaller(w: *flitz.Widget, _: ?*anyopaque) void {
    resize(w, -40) catch |err| app.fail(err);
}
fn center(_: *flitz.Widget, _: ?*anyopaque) void {
    const r = window.widget().rect;
    _ = app.moveMouse(r.centerX(), r.centerY());
}

/// Also while it is elsewhere, when there are no events.
fn look(_: ?*anyopaque) void {
    show() catch |err| app.fail(err);
    app.repeatTimeout(0.1, .{ .function = look }) catch |err| app.fail(err);
}
fn show() !void {
    var buffer: [40]u8 = undefined;
    const p = app.mousePlace() orelse return place.setText("not known");
    const text = std.fmt.bufPrint(&buffer, "{d}, {d}", .{ p.x, p.y }) catch unreachable;
    if (!std.mem.eql(u8, text, place.text())) try place.setText(text);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    window = try .create(0, 0, "pointer");
    defer window.destroy();
    const g = &window.group;
    place = try .createOutput(g, .{}, "The mouse is at:");
    const buttons = [_]*flitz.Button{ try .create(g, .{}, "To the &middle"), try .create(g, .{}, "&Smaller"), try .create(g, .{}, "&Larger") };
    for (buttons, [_]*const fn (*flitz.Widget, ?*anyopaque) void{ center, smaller, larger }) |b, f| b.widget.setCallback(f, null);
    try g.setLayout(column(&.{
        fixed(place),
        grow(space),
        fixed(row(&.{ grow(space), fixed(buttons[0]), fixed(buttons[1]), fixed(buttons[2]) })),
    }), .{});
    if (common.isPicture()) try show() else try app.addTimeout(0, .{ .function = look });
    defer app.removeTimeout(.{ .function = look });
    try common.run(window);
}
