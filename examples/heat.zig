// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! How many visitors a library has at each hour of the week (made up), as colors. The colors can be changed below.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const days = [_][]const u8{ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" };
const first_hour = 8;
const visitors = [days.len][13]u8{
    .{ 0, 0, 12, 18, 25, 22, 31, 48, 56, 44, 27, 11, 4 },
    .{ 6, 14, 21, 26, 30, 24, 35, 52, 61, 49, 30, 14, 5 },
    .{ 5, 15, 24, 29, 33, 41, 63, 78, 82, 58, 34, 17, 6 },
    .{ 7, 13, 19, 27, 31, 25, 33, 50, 59, 51, 38, 26, 12 },
    .{ 4, 12, 20, 24, 29, 20, 26, 37, 41, 30, 16, 7, 2 },
    .{ 0, 18, 45, 67, 74, 60, 52, 46, 28, 9, 0, 0, 0 },
    @splat(0),
};

var map: *flitz.HeatMap = undefined;
var colors: *flitz.GradientInput = undefined;
var status: *flitz.Input = undefined;
var name: [8]u8 = undefined;

/// None while it is closed.
fn value(_: *anyopaque, hour: usize, day: usize) ?f64 {
    const n = visitors[day][hour];
    return if (n == 0) null else @floatFromInt(n);
}
fn hourName(_: *anyopaque, i: usize) error{OutOfMemory}![]const u8 {
    return std.fmt.bufPrint(&name, "{d}:00", .{first_hour + i}) catch unreachable;
}
fn dayName(_: *anyopaque, i: usize) error{OutOfMemory}![]const u8 {
    return days[i];
}

fn selected(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    const text = try map.describe(flitz.app.gpa, map.selected orelse return);
    defer flitz.app.gpa.free(text);
    try status.setText(text);
}
fn setColors(_: *flitz.Widget, _: ?*anyopaque) void {
    map.setStops(colors.stops.items) catch |err| flitz.app.fail(err);
}
fn setNumbers(w: *flitz.Widget, _: ?*anyopaque) void {
    map.shows_numbers = w.flags.state;
    map.group.widget.redraw();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "heat");
    defer window.destroy();
    const g = &window.group;
    map = try .create(g, .{}, "");
    map.setSource(.{ .context = @ptrCast(&name), .vtable = &.{ .value = value, .columnName = hourName, .rowName = dayName } }, visitors[0].len, days.len);
    map.setRange(0, 82);
    map.shows_numbers = true;
    map.select(.{ .column = 8, .row = 2 });
    map.group.widget.setCallback(selected, null);
    // Each cell has room for some letters, and there are lines above and below them.
    const room = try common.textRoom(&map.group.widget, "00000", 2);
    map.group.widget.wanted = .{ .w = room.w * @as(i32, visitors[0].len + 2), .h = room.h * @as(i32, days.len + 1) };
    colors = try .create(g, .{}, "");
    try colors.setStops(map.stops.items);
    colors.widget.setCallback(setColors, null);
    const numbers: *flitz.Button = try .createCheck(g, .{}, "&Numbers");
    numbers.widget.flags.state = true;
    numbers.widget.setCallback(setNumbers, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        grow(map),
        fixed(row(&.{ fixed(numbers), grow(status) })),
        fixed(colors),
    }), .{ .border = 10 });
    try show();
    _ = map.group.widget.takeFocus();
    try common.run(window);
}
