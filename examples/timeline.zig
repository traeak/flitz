// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The clips of a film. They can be moved to other times and rows, and made longer and shorter. "Play" moves the marker.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const Timeline = flitz.Timeline;

const Clip = struct { name: []const u8, start: f64, end: f64, color: flitz.Color };

const film: flitz.Color = .rgb(0x9c, 0xc4, 0xf0);
const sound: flitz.Color = .rgb(0x9a, 0xd8, 0xa8);
const text: flitz.Color = .rgb(0xf6, 0xc8, 0x8a);
const names = [_][]const u8{ "Titles", "Film 2", "Film 1", "Voice", "Music" };
const made = [names.len][]const Clip{
    &.{ .{ .name = "A day at the sea", .start = 2, .end = 9, .color = text }, .{ .name = "The end", .start = 82, .end = 90, .color = text } },
    &.{.{ .name = "Seagulls", .start = 24, .end = 36, .color = film }},
    &.{
        .{ .name = "Train", .start = 0, .end = 18, .color = film },
        .{ .name = "Beach", .start = 18, .end = 52, .color = film },
        .{ .name = "Ice cream", .start = 52, .end = 64, .color = film },
        .{ .name = "Sunset", .start = 64, .end = 90, .color = film },
    },
    &.{ .{ .name = "Welcome", .start = 5, .end = 16, .color = sound }, .{ .name = "About the birds", .start = 25, .end = 41, .color = sound } },
    &.{.{ .name = "Accordion", .start = 0, .end = 90, .color = sound }},
};

var gpa: std.mem.Allocator = undefined;
var rows: [names.len]std.ArrayList(Clip) = @splat(.empty);
var line: *Timeline = undefined;
var play: *flitz.Button = undefined;
var status: *flitz.Input = undefined;

const vtable: Timeline.Source.VTable = .{ .rows = rowCount, .rowName = rowName, .count = count, .bar = bar, .move = move, .allows = allows, .remove = remove };

fn rowCount(_: *anyopaque) usize {
    return rows.len;
}
fn rowName(_: *anyopaque, i: usize) error{OutOfMemory}![]const u8 {
    return names[i];
}
fn count(_: *anyopaque, i: usize) usize {
    return rows[i].items.len;
}
fn bar(_: *anyopaque, id: Timeline.Id) error{OutOfMemory}!Timeline.Bar {
    const c = rows[id.row].items[id.index];
    return .{ .name = c.name, .start = c.start, .end = c.end, .color = c.color };
}
/// Not on top of others.
fn allows(_: *anyopaque, id: Timeline.Id, to: Timeline.Place) bool {
    for (rows[to.row].items, 0..) |c, i| {
        if (to.row == id.row and i == id.index) continue;
        if (c.start < to.end and to.start < c.end) return false;
    }
    return true;
}
fn move(_: *anyopaque, id: Timeline.Id, to: Timeline.Place) error{OutOfMemory}!usize {
    try rows[to.row].ensureUnusedCapacity(gpa, 1);
    var c = rows[id.row].orderedRemove(id.index);
    c.start = to.start;
    c.end = to.end;
    rows[to.row].appendAssumeCapacity(c);
    return rows[to.row].items.len - 1;
}
fn remove(_: *anyopaque, id: Timeline.Id) error{OutOfMemory}!void {
    _ = rows[id.row].orderedRemove(id.index);
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    var a: [48]u8 = undefined;
    var b: [48]u8 = undefined;
    var c: [48]u8 = undefined;
    var buffer: [200]u8 = undefined;
    const now = Timeline.write(&a, .seconds, line.marker.?, 0.1);
    const id = line.selected orelse return status.setText(now);
    const clip = rows[id.row].items[id.index];
    try status.setText(std.fmt.bufPrint(&buffer, "{s}    {s}: {s} to {s}", .{
        now, clip.name, Timeline.write(&b, .seconds, clip.start, 0.1), Timeline.write(&c, .seconds, clip.end, 0.1),
    }) catch unreachable);
}

const tick: flitz.app.Callback = .{ .function = goOn };
fn goOn(_: ?*anyopaque) void {
    const next = line.marker.? + 0.05;
    line.setMarker(@min(next, line.last));
    show() catch |err| return flitz.app.fail(err);
    if (line.last <= next) return stop();
    flitz.app.repeatTimeout(0.05, tick) catch |err| flitz.app.fail(err);
}
fn stop() void {
    flitz.app.removeTimeout(tick);
    play.widget.setLabel("&Play");
}
fn playOrStop(_: *flitz.Widget, _: ?*anyopaque) void {
    if (flitz.app.hasTimeout(tick)) return stop();
    if (line.last <= line.marker.?) line.setMarker(line.first);
    flitz.app.addTimeout(0.05, tick) catch |err| return flitz.app.fail(err);
    play.widget.setLabel("Sto&p");
}
fn showAll(_: *flitz.Widget, _: ?*anyopaque) void {
    line.showAll();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer flitz.app.removeTimeout(tick);
    gpa = process.gpa;
    defer for (&rows) |*r| r.deinit(gpa);
    for (&rows, made) |*r, clips| try r.appendSlice(gpa, clips);

    const window: *flitz.Window = try .create(0, 0, "timeline");
    defer window.destroy();
    const g = &window.group;
    line = try .create(g, .{}, "");
    line.setSource(.{ .context = @ptrCast(&rows), .vtable = &vtable });
    line.setRange(0, 100);
    line.unit = .seconds;
    line.step = 0.5;
    line.setMarker(30);
    line.group.widget.setCallback(changed, null);
    // So many letters across, and as many rows as there are.
    const letters = try common.textRoom(&line.group.widget, "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000", 1);
    line.group.widget.wanted = .{ .w = letters.w, .h = @as(i32, names.len + 2) * try Timeline.rowHeight(&line.group.widget) };
    play = try .create(g, .{}, "&Play");
    play.widget.setCallback(playOrStop, null);
    const all: *flitz.Button = try .create(g, .{}, "Show &all");
    all.widget.setCallback(showAll, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        grow(line),
        fixed(row(&.{ fixed(play), fixed(all), grow(status) })),
    }), .{ .border = 8 });
    line.select(.{ .row = 1, .index = 0 });
    try show();
    _ = line.group.widget.takeFocus();
    try common.run(window);
}
