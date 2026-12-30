// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Looks at the bytes of a file and changes a copy of them in memory:
//!   zig build run-hex -- FILE
//! Without one it shows a small moving picture, with a color behind each part of it.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

var bytes: []u8 = &.{};
/// Where the parts of the picture begin.
var parts: []const Part = &.{};
var view: *flitz.HexView = undefined;
var place: *flitz.Input = undefined;
var number: *flitz.Input = undefined;
var needle: *flitz.Input = undefined;

const Part = struct { from: u64, color: flitz.Color };

fn size(_: *anyopaque) u64 {
    return bytes.len;
}
fn read(_: *anyopaque, at: u64, to: []u8) error{OutOfMemory}!usize {
    @memcpy(to, bytes[@intCast(at)..][0..to.len]);
    return to.len;
}
fn write(_: *anyopaque, at: u64, new: []const u8) error{OutOfMemory}!bool {
    @memcpy(bytes[@intCast(at)..][0..new.len], new);
    return true;
}
fn color(_: *anyopaque, at: u64) ?flitz.Color {
    var i = parts.len;
    while (0 < i) {
        i -= 1;
        if (parts[i].from <= at) return parts[i].color;
    }
    return null;
}

/// The size of a GIF picture, its colors, and all the rest.
fn findParts(arena: std.mem.Allocator) ![]const Part {
    var list: std.ArrayList(Part) = .empty;
    try list.append(arena, .{ .from = 0, .color = .rgb(0xff, 0xe0, 0xa8) });
    try list.append(arena, .{ .from = 6, .color = .rgb(0xc4, 0xe4, 0xff) });
    const colors: u64 = if (bytes[10] & 0x80 == 0) 0 else @as(u64, 3) << @intCast((bytes[10] & 7) + 1);
    if (0 < colors) try list.append(arena, .{ .from = 13, .color = .rgb(0xce, 0xf0, 0xc4) });
    try list.append(arena, .{ .from = 13 + colors, .color = .white });
    return list.items;
}

fn show(_: *flitz.Widget, _: ?*anyopaque) void {
    showNumbers() catch |err| flitz.app.fail(err);
}

/// What the bytes at the cursor stand for, if they are a number.
fn showNumbers() !void {
    const start, const end = view.selected();
    var buffer: [120]u8 = undefined;
    try place.setText(std.fmt.bufPrint(&buffer, "{x}, {d} of {d} bytes", .{ start, end - start, bytes.len }) catch unreachable);
    var last: [4]u8 = @splat(0);
    const rest = bytes[@intCast(start)..];
    const n = @min(rest.len, last.len);
    @memcpy(last[0..n], rest[0..n]);
    const text = std.fmt.bufPrint(&buffer, "{d}, {d}, {d}", .{ last[0], std.mem.readInt(u16, last[0..2], .little), std.mem.readInt(u32, &last, .little) }) catch unreachable;
    try number.setText(text);
}

fn find(_: *flitz.Widget, _: ?*anyopaque) void {
    const text = needle.text();
    const from = view.selected()[0];
    const found = (view.find(text, from + 1) catch |err| return flitz.app.fail(err)) orelse
        (view.find(text, 0) catch |err| return flitz.app.fail(err)) orelse return;
    view.select(found, found + text.len);
    showNumbers() catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const arena = process.arena.allocator();
    const args = try process.minimal.args.toSlice(arena);
    if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) {
        bytes = try std.Io.Dir.cwd().readFileAlloc(process.io, args[1], arena, .limited(1 << 30));
    } else {
        bytes = try arena.dupe(u8, @embedFile("moving.gif"));
        parts = try findParts(arena);
    }

    const window: *flitz.Window = try .create(0, 0, "hex");
    defer window.destroy();
    const g = &window.group;
    view = try .create(g, .{}, "");
    view.setSource(.{ .context = @ptrCast(&bytes), .vtable = &.{ .size = size, .read = read, .write = write, .color = color } });
    view.group.widget.setCallback(show, null);
    place = try .createOutput(g, .{}, "At:");
    number = try .createOutput(g, .{}, "As a number:");
    number.widget.tooltip = "One, two and four bytes, the lowest first";
    // As wide as the longest text that they are likely to show.
    for ([_]*flitz.Input{ place, number }, [_][]const u8{ "88888888, 88888 of 88888888 bytes", "255, 65535, 4294967295" }) |field, widest| {
        const w = &field.widget;
        w.wanted.w = w.withPadding(try common.textRoom(w, widest, 1), w.style.get(.box)).w;
    }
    needle = try .create(g, .{}, "&Text:");
    needle.widget.when = .{ .enter_key = true, .not_changed = true };
    needle.widget.setCallback(find, null);
    const next: *flitz.Button = try .create(g, .{}, "&Find");
    next.widget.setCallback(find, null);

    try g.setLayout(column(&.{
        grow(view),
        fixed(row(&.{ fixed(place), fixed(number), grow(flitz.layout.space) })),
        fixed(row(&.{ grow(needle), fixed(next) })),
    }), .{ .border = 8 });
    if (common.isPicture()) view.select(6, 10);
    try showNumbers();
    _ = view.group.widget.takeFocus();
    try common.run(window);
}
