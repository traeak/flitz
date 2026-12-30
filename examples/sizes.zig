// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows what a directory is full of:
//!   zig build run-sizes -- DIRECTORY
//! A double click goes into a directory in it, and "Up" back. Without a name it has one that does not exist.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const Node = struct {
    name: []const u8,
    size: u64 = 0,
    parent: usize = 0,
    /// Those that are inside are together.
    first: usize = 0,
    count: usize = 0,
};

const Made = struct { name: []const u8, size: u64 = 0, inside: []const Made = &.{} };
const made: Made = .{ .name = "home", .inside = &.{
    .{ .name = "Pictures", .inside = &.{
        .{ .name = "2024", .inside = &.{ .{ .name = "beach.jpg", .size = 5_200_000 }, .{ .name = "dog.jpg", .size = 3_900_000 }, .{ .name = "garden.jpg", .size = 4_400_000 } } },
        .{ .name = "2025", .inside = &.{ .{ .name = "bridge.jpg", .size = 6_100_000 }, .{ .name = "snow.jpg", .size = 7_800_000 }, .{ .name = "birthday.jpg", .size = 4_700_000 }, .{ .name = "cake.jpg", .size = 2_300_000 } } },
        .{ .name = "wallpaper.png", .size = 8_900_000 },
    } },
    .{ .name = "Music", .inside = &.{ .{ .name = "piano.flac", .size = 21_000_000 }, .{ .name = "songs.ogg", .size = 6_500_000 }, .{ .name = "radio.ogg", .size = 3_100_000 } } },
    .{ .name = "Documents", .inside = &.{ .{ .name = "book.pdf", .size = 9_400_000 }, .{ .name = "letters", .inside = &.{ .{ .name = "aunt.odt", .size = 90_000 }, .{ .name = "bank.odt", .size = 60_000 } } }, .{ .name = "taxes.ods", .size = 1_800_000 } } },
    .{ .name = "backup.zip", .size = 14_000_000 },
    .{ .name = "notes.txt", .size = 12_000 },
} };

var gpa: std.mem.Allocator = undefined;
var nodes: std.ArrayList(Node) = .empty;
var map: *flitz.TreeMap = undefined;
var status: *flitz.Input = undefined;
var up: *flitz.Button = undefined;

fn addMade(at: usize, inside: []const Made) !void {
    const first = nodes.items.len;
    nodes.items[at].first = first;
    nodes.items[at].count = inside.len;
    for (inside) |m| try nodes.append(gpa, .{ .name = m.name, .size = m.size, .parent = at });
    for (inside, first..) |m, i| {
        try addMade(i, m.inside);
        nodes.items[at].size += nodes.items[i].size;
    }
}

/// Links are left out, as they would count something twice or never end, and so is what cannot be read.
fn addDirectory(arena: std.mem.Allocator, io: std.Io, at: usize, dir: std.Io.Dir) !void {
    const first = nodes.items.len;
    var kinds: std.ArrayList(std.Io.File.Kind) = .empty;
    defer kinds.deinit(gpa);
    var it = dir.iterate();
    while (it.next(io) catch null) |e| {
        const size = switch (e.kind) {
            .file => (dir.statFile(io, e.name, .{}) catch continue).size,
            .directory => 0,
            else => continue,
        };
        try nodes.append(gpa, .{ .name = try arena.dupe(u8, e.name), .size = size, .parent = at });
        try kinds.append(gpa, e.kind);
    }
    nodes.items[at].first = first;
    nodes.items[at].count = kinds.items.len;
    for (kinds.items, first..) |kind, i| {
        if (kind == .directory) if (dir.openDir(io, nodes.items[i].name, .{ .iterate = true, .follow_symlinks = false })) |inner| {
            defer inner.close(io);
            try addDirectory(arena, io, i, inner);
        } else |_| {};
        nodes.items[at].size += nodes.items[i].size;
    }
}

/// The hint of the last item that was asked for.
var hint: std.ArrayList(u8) = .empty;

fn item(_: *anyopaque, i: usize) error{OutOfMemory}!flitz.TreeMap.Item {
    const n = nodes.items[i];
    const name = try flitz.Tooltip.quoted(gpa, n.name);
    defer gpa.free(name);
    var buffer: [16]u8 = undefined;
    hint.clearRetainingCapacity();
    try hint.print(gpa, "{s}\n{s}", .{ name, flitz.files.writeSize(&buffer, n.size) });
    return .{ .name = n.name, .size = @floatFromInt(n.size), .tooltip = hint.items };
}
fn count(_: *anyopaque, i: usize) usize {
    return nodes.items[i].count;
}
fn child(_: *anyopaque, i: usize, n: usize) usize {
    return nodes.items[i].first + n;
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    var names: std.ArrayList([]const u8) = .empty;
    defer names.deinit(gpa);
    const chosen = map.current orelse map.top().?;
    var i = chosen;
    while (true) {
        try names.insert(gpa, 0, nodes.items[i].name);
        if (i == 0) break;
        i = nodes.items[i].parent;
    }
    const path = try std.mem.join(gpa, "/", names.items);
    defer gpa.free(path);
    var buffer: [16]u8 = undefined;
    const text = try std.fmt.allocPrint(gpa, "{s}, {s}", .{ path, flitz.files.writeSize(&buffer, nodes.items[chosen].size) });
    defer gpa.free(text);
    try status.setText(text);
    if (map.path.items.len < 2) up.widget.deactivate() else up.widget.activate();
}
fn goUp(w: *flitz.Widget, data: ?*anyopaque) void {
    if (map.leave()) changed(w, data);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    gpa = process.gpa;
    const arena = process.arena.allocator();
    const args = try process.minimal.args.toSlice(arena);
    defer nodes.deinit(gpa);
    defer hint.deinit(gpa);
    if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) {
        try nodes.append(gpa, .{ .name = args[1] });
        const dir = try std.Io.Dir.cwd().openDir(process.io, args[1], .{ .iterate = true });
        defer dir.close(process.io);
        try addDirectory(arena, process.io, 0, dir);
    } else {
        try nodes.append(gpa, .{ .name = made.name });
        try addMade(0, made.inside);
    }

    const window: *flitz.Window = try .create(0, 0, "sizes");
    defer window.destroy();
    const g = &window.group;
    map = try .create(g, .{}, "");
    // So many letters in each direction.
    const letters = try common.textRoom(&map.widget, "00000000000000000000000000000000000000000000000000000000000000000000000000000000", 24);
    map.widget.wanted = .{ .w = letters.w, .h = letters.h };
    try map.setSource(.{ .context = @ptrCast(&nodes), .vtable = &.{ .item = item, .count = count, .child = child } }, 0);
    map.widget.setCallback(changed, null);
    status = try .createOutput(g, .{}, "");
    up = try .create(g, .{}, "&Up");
    up.widget.setCallback(goUp, null);
    try g.setLayout(column(&.{
        grow(map),
        fixed(row(&.{ grow(status), fixed(up) })),
    }), .{ .border = 8 });
    try show();
    _ = map.widget.takeFocus();
    try common.run(window);
}
