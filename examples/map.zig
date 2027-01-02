// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a map. Drag it, zoom with the wheel, and click on the markers or beside them. Without anything else the world is made up, and
//! its tiles come one after the other, as they would from a server. With tiles that you have, in folders named FOLDER/LEVEL/X/Y.png or .jpg:
//!   zig build run-map -- FOLDER

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const MapView = flitz.MapView;
const Place = MapView.Place;

// A made up world

/// From 0 to 1, always the same for the same corner.
fn corner(x: u32, y: u32, n: u32) f32 {
    var h = x *% 0x9e3779b1 ^ y *% 0x85ebca77 ^ (n +% 1) *% 0xc2b2ae3d;
    h = (h ^ h >> 15) *% 0x2c1b3c6d;
    h = (h ^ h >> 12) *% 0x297a2d39;
    return @as(f32, @floatFromInt((h ^ h >> 15) >> 8)) / (1 << 24);
}

/// Hills of all sizes: from those that are parts of the world to those that are as large as a pixel. x and y go from 0 to 1.
fn height(x: f64, y: f64, sizes: u5) f32 {
    var sum: f32 = 0;
    var share: f32 = 0.5;
    for (0..sizes) |n| {
        const across = @as(u32, 5) << @intCast(n);
        const count: f64 = @floatFromInt(across);
        const cx = @floor(x * count);
        const cy = @floor(y * count);
        const px: f32 = @floatCast(x * count - cx);
        const py: f32 = @floatCast(y * count - cy);
        const sx = px * px * (3 - 2 * px);
        const sy = py * py * (3 - 2 * py);
        // The east and the west end belong together.
        const x0: u32 = @intCast(@mod(@as(i64, @intFromFloat(cx)), across));
        const x1 = (x0 + 1) % across;
        const y0: u32 = @intCast(@as(i64, @intFromFloat(cy)) + 1);
        const id: u32 = @intCast(n);
        const top = std.math.lerp(corner(x0, y0, id), corner(x1, y0, id), sx);
        const bottom = std.math.lerp(corner(x0, y0 + 1, id), corner(x1, y0 + 1, id), sx);
        sum += share * std.math.lerp(top, bottom, sy);
        share *= 0.52;
    }
    // Ice and no land at the poles, where the map would be stretched.
    const pole: f32 = @floatCast(@abs(y - 0.5) * 2);
    return sum - 0.53 - 0.3 * pole * pole * pole * pole;
}

const Stop = struct { at: f32, color: [3]f32 };
const stops = [_]Stop{
    .{ .at = -0.3, .color = .{ 120, 170, 210 } },
    .{ .at = 0, .color = .{ 178, 214, 233 } },
    .{ .at = 0.0005, .color = .{ 236, 226, 190 } },
    .{ .at = 0.012, .color = .{ 206, 222, 170 } },
    .{ .at = 0.08, .color = .{ 168, 200, 140 } },
    .{ .at = 0.17, .color = .{ 206, 190, 150 } },
    .{ .at = 0.25, .color = .{ 180, 160, 140 } },
    .{ .at = 0.31, .color = .{ 250, 250, 250 } },
};

fn paint(gpa: std.mem.Allocator, tile: MapView.Tile) !flitz.image.Image {
    const side = 256;
    const rgba = try gpa.alloc(u8, 4 * side * side);
    errdefer gpa.free(rgba);
    const all = @as(f64, @floatFromInt(@as(u32, side) << tile.level));
    const sizes: u5 = @min(20, tile.level + 6);
    // One more at the left and at the top, for the shadows.
    const heights = try gpa.alloc(f32, (side + 1) * (side + 1));
    defer gpa.free(heights);
    for (heights, 0..) |*h, i| {
        const x = (@as(f64, @floatFromInt(tile.x)) * side + @as(f64, @floatFromInt(i % (side + 1))) - 0.5) / all;
        const y = (@as(f64, @floatFromInt(tile.y)) * side + @as(f64, @floatFromInt(i / (side + 1))) - 0.5) / all;
        h.* = height(x, y, sizes);
    }
    // The same hill looks the same at each level.
    const steep = 1.2 * std.math.pow(f32, 1.88, @floatFromInt(tile.level));
    for (0..side * side) |i| {
        const at = (i / side + 1) * (side + 1) + i % side + 1;
        const h = heights[at];
        var color = stops[stops.len - 1].color;
        for (stops[1..], 0..) |s, n| if (h < s.at) {
            const part = std.math.clamp((h - stops[n].at) / (s.at - stops[n].at), 0, 1);
            for (&color, stops[n].color, s.color) |*to, a, b| to.* = a + (b - a) * part;
            break;
        };
        const light = if (h < 0) 1 else 1 + std.math.clamp((2 * h - heights[at - 1] - heights[at - side - 1]) * steep * 4, -0.25, 0.12);
        for (rgba[4 * i ..][0..3], color) |*to, v| to.* = @intFromFloat(std.math.clamp(v * light, 0, 255));
        rgba[4 * i + 3] = 255;
    }
    return .{ .width = side, .height = side, .rgba = rgba };
}

/// The tiles that are still to be made.
var waiting: std.ArrayList(MapView.Tile) = .empty;
const work: flitz.app.Callback = .{ .function = makeOne };

fn load(_: *anyopaque, v: *MapView, tile: MapView.Tile) flitz.Widget.Error!void {
    if (common.isPicture()) return v.setTile(tile, try paint(flitz.app.gpa, tile));
    try waiting.append(flitz.app.gpa, tile);
    if (!flitz.app.hasIdle(work)) try flitz.app.addIdle(work);
}
fn makeOne(_: ?*anyopaque) void {
    while (0 < waiting.items.len) {
        const tile = waiting.orderedRemove(0);
        // The user has gone elsewhere meanwhile.
        if (!map.isWanted(tile)) continue;
        const image = paint(flitz.app.gpa, tile) catch |err| return flitz.app.fail(err);
        return map.setTile(tile, image) catch |err| flitz.app.fail(err);
    }
    flitz.app.removeIdle(work);
}

// Tiles from files

var folder: []const u8 = "";
fn read(_: *anyopaque, v: *MapView, tile: MapView.Tile) flitz.Widget.Error!void {
    const gpa = flitz.app.gpa;
    for ([_][]const u8{ "png", "jpg", "jpeg" }) |kind| {
        const path = try std.fmt.allocPrint(gpa, "{s}/{d}/{d}/{d}.{s}", .{ folder, tile.level, tile.x, tile.y, kind });
        defer gpa.free(path);
        const bytes = std.Io.Dir.cwd().readFileAlloc(flitz.app.io, path, gpa, .limited(8 << 20)) catch |err| {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            continue;
        };
        defer gpa.free(bytes);
        const image = flitz.image.decode(gpa, bytes) catch |err| {
            if (err == error.OutOfMemory) return error.OutOfMemory;
            continue;
        };
        return v.setTile(tile, image);
    }
    try v.setTile(tile, null);
}

// The window

var map: *MapView = undefined;
var status: *flitz.Input = undefined;

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    tell() catch |err| flitz.app.fail(err);
}
fn tell() !void {
    var a: [64]u8 = undefined;
    var buffer: [300]u8 = undefined;
    if (map.reason == .clicked) return status.setText(std.fmt.bufPrint(&buffer, "You clicked at {s}", .{map.clicked.write(&a)}) catch unreachable);
    if (map.selected) |i| {
        const m = map.markers.items[i];
        const far = m.place.metersTo(map.markers.items[0].place) / 1000;
        if (i == 0) return status.setText(std.fmt.bufPrint(&buffer, "{s}, {s}", .{ m.name, m.place.write(&a) }) catch unreachable);
        return status.setText(std.fmt.bufPrint(&buffer, "{s}, {s}, {d:.0} km from {s}", .{ m.name, m.place.write(&a), far, map.markers.items[0].name }) catch unreachable);
    }
    try status.setText(std.fmt.bufPrint(&buffer, "{s}, zoom {d:.1}", .{ map.center().write(&a), map.zoom }) catch unreachable);
}
/// For the buttons, as the map only tells what the user does in it.
fn moved() void {
    map.reason = .moved;
    tell() catch |err| flitz.app.fail(err);
}
fn zoomIn(_: *flitz.Widget, _: ?*anyopaque) void {
    map.setZoom(map.zoom + 1);
    moved();
}
fn zoomOut(_: *flitz.Widget, _: ?*anyopaque) void {
    map.setZoom(map.zoom - 1);
    moved();
}
fn showAll(_: *flitz.Widget, _: ?*anyopaque) void {
    map.showAll() catch |err| return flitz.app.fail(err);
    moved();
}

const towns = [_]MapView.Marker{
    .{ .name = "Westhaven", .place = .{ .latitude = -5, .longitude = -25 } },
    .{ .name = "Midway", .place = .{ .latitude = 10, .longitude = 0 }, .color = .rgb(200, 60, 50) },
    .{ .name = "Port Farther", .place = .{ .latitude = -19, .longitude = 58 }, .color = .rgb(40, 130, 70) },
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer waiting.deinit(process.gpa);
    defer flitz.app.removeIdle(work);
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) folder = args[1];

    const window: *flitz.Window = try .create(0, 0, "map");
    defer window.destroy();
    const g = &window.group;
    map = try .create(g, .{}, "");
    map.widget.setCallback(changed, null);
    // So many letters across, and so many lines.
    const room = try common.textRoom(&map.widget, "0000000000000000000000000000000000000000000000000000000000000000000000000000000000", 26);
    map.widget.wanted = .{ .w = room.w, .h = room.h };
    if (folder.len == 0) {
        map.setSource(.{ .context = map, .vtable = &.{ .load = load }, .last_level = 14, .credit = "A made up world" });
        for (towns) |t| try map.addMarker(t);
        var way: [40]Place = undefined;
        for (&way, 0..) |*p, i| {
            const part = @as(f64, @floatFromInt(i)) / (way.len - 1);
            const leg = part * (towns.len - 1);
            const n: usize = @min(towns.len - 2, @as(usize, @intFromFloat(leg)));
            const t = leg - @as(f64, @floatFromInt(n));
            const a = towns[n].place;
            const b = towns[n + 1].place;
            p.* = .{
                .latitude = a.latitude + (b.latitude - a.latitude) * t + 1.5 * @sin(t * std.math.tau),
                .longitude = a.longitude + (b.longitude - a.longitude) * t,
            };
        }
        try map.addLine(&way, .{ .color = .rgb(60, 90, 200) });
        map.select(1);
        map.reason = .selected;
        try map.showAll();
    } else map.setSource(.{ .context = map, .vtable = &.{ .load = read } });

    const all: *flitz.Button = try .create(g, .{}, "Show &all");
    all.widget.setCallback(showAll, null);
    const nearer: *flitz.Button = try .create(g, .{}, "&Nearer");
    nearer.widget.setCallback(zoomIn, null);
    const farther: *flitz.Button = try .create(g, .{}, "&Farther");
    farther.widget.setCallback(zoomOut, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        grow(map),
        fixed(row(&.{ fixed(nearer), fixed(farther), fixed(all), grow(status) })),
    }), .{ .border = 8 });
    _ = map.widget.takeFocus();
    // How far it is zoomed depends on the size that it has in the window.
    if (0 < folder.len) {
        try window.show();
        try flitz.app.check();
    }
    try tell();
    try common.run(window);
}
