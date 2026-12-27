// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Pictures with their names. Those of a directory: zig build run-icons -- ~/Pictures
//! They are read one after the other, so the window can be used meanwhile. A double click shows one of them.
//! Those that are drawn here can be renamed with F2 and put elsewhere with the mouse, but files cannot.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var view: *flitz.IconView = undefined;
var sizes: *flitz.ChoiceBar = undefined;
var status: *flitz.Input = undefined;
var pages: *flitz.WizardGroup = undefined;
var page: *flitz.Group = undefined;
var large: *flitz.PictureView = undefined;
var arena: std.mem.Allocator = undefined;

const Thing = struct {
    name: []const u8,
    /// Which one it was at first. This tells what is drawn.
    number: usize = 0,
};
/// Files, or else the pictures that are drawn here.
var things: []Thing = &.{};
var directory: ?[]const u8 = null;

/// Files that are still to be read, the most urgent one at the end.
var waiting: std.ArrayList(usize) = .empty;

const source: flitz.IconView.Source = .{ .context = @ptrCast(&things), .vtable = &.{ .count = count, .item = item, .picture = picture, .rename = rename } };

fn count(_: *anyopaque) usize {
    return things.len;
}
fn item(_: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
    return .{ .name = things[i].name, .read_only = directory != null };
}
fn rename(_: *anyopaque, i: usize, name: []const u8) error{OutOfMemory}!bool {
    const new = std.mem.trim(u8, name, " ");
    // All of them have different names, as files do.
    for (things, 0..) |other, k| if (k != i and std.mem.eql(u8, other.name, new)) return false;
    if (new.len == 0) return false;
    things[i].name = try arena.dupe(u8, new);
    return true;
}
fn move(_: *anyopaque, _: *flitz.IconView, to: usize) flitz.app.Error!void {
    try view.moveSelected(Thing, things, to);
}
fn picture(_: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
    if (directory == null) {
        const Last = struct {
            var rgba: [4 * side * side]u8 = undefined;
        };
        drawBall(&Last.rgba, things[i].number);
        return .{ .width = side, .height = side, .rgba = &Last.rgba };
    }
    if (waiting.items.len == 0) try flitz.app.addTimeout(0, .{ .function = readNext });
    try waiting.append(flitz.app.gpa, i);
    return null;
}

fn readNext(_: ?*anyopaque) void {
    const i = waiting.pop() orelse return;
    if (0 < waiting.items.len) flitz.app.addTimeout(0, .{ .function = readNext }) catch |err| return flitz.app.fail(err);
    // What cannot be read has no picture.
    const image = read(i) catch return;
    defer image.deinit(flitz.app.gpa);
    view.setPicture(i, image) catch |err| flitz.app.fail(err);
}

fn read(i: usize) !flitz.image.Image {
    const gpa = flitz.app.gpa;
    if (directory == null) {
        const rgba = try gpa.alloc(u8, 4 * side * side);
        drawBall(rgba, things[i].number);
        return .{ .width = side, .height = side, .rgba = rgba };
    }
    const bytes = try readFile(i);
    defer gpa.free(bytes);
    return flitz.image.decode(gpa, bytes);
}

fn readFile(i: usize) ![]u8 {
    const path = try std.fs.path.join(flitz.app.gpa, &.{ directory.?, things[i].name });
    defer flitz.app.gpa.free(path);
    return std.Io.Dir.cwd().readFileAlloc(flitz.app.io, path, flitz.app.gpa, .limited(256 << 20));
}

const side = 256;
const colors = [_]struct { []const u8, [3]f32 }{
    .{ "Red", .{ 210, 50, 45 } },   .{ "Orange", .{ 235, 130, 30 } }, .{ "Yellow", .{ 235, 200, 50 } },
    .{ "Green", .{ 70, 160, 70 } }, .{ "Blue", .{ 50, 100, 200 } },   .{ "Violet", .{ 130, 80, 180 } },
};
const kinds = [_][]const u8{ "ball", "striped ball", "dotted ball" };

fn drawBall(rgba: []u8, i: usize) void {
    const color = colors[i % colors.len][1];
    const kind = i / colors.len % kinds.len;
    for (0..side * side) |n| {
        const x = (@as(f32, @floatFromInt(n % side)) + 0.5) / side * 2 - 1;
        const y = (@as(f32, @floatFromInt(n / side)) + 0.5) / side * 2 - 1;
        const z = @sqrt(@max(0, 0.9 - x * x - y * y));
        const is_light = switch (kind) {
            0 => false,
            1 => @mod(y * 3 + x, 1) < 0.4,
            else => std.math.hypot(@mod(x * 3, 1) - 0.5, @mod(y * 3, 1) - 0.5) < 0.3,
        };
        const light = 0.45 + 0.6 * @max(0, z * 0.6 - x * 0.5 - y * 0.6);
        const to = rgba[4 * n ..][0..4];
        for (to[0..3], color) |*part, v| part.* = @intFromFloat(@min(255, light * if (is_light) 245 else v));
        to[3] = @intFromFloat(std.math.clamp((0.9 - x * x - y * y) * 90, 0, 1) * 255);
    }
}

fn showStatus() void {
    var selected: usize = 0;
    var it = view.nextSelected(0);
    while (it) |i| : (it = view.nextSelected(i + 1)) selected += 1;
    var buffer: [80]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "{d} of {d} selected", .{ selected, things.len }) catch unreachable;
    status.setText(text) catch |err| flitz.app.fail(err);
}

fn chosen(_: *flitz.Widget, _: ?*anyopaque) void {
    showStatus();
    if (view.reason != .activated) return;
    showLarge(view.current.?) catch return;
    large.fit();
    pages.setCurrent(&page.widget);
    _ = large.group.widget.takeFocus();
}

fn showLarge(i: usize) !void {
    if (directory == null) return large.setImage(try read(i));
    // The bytes, as some pictures move.
    const bytes = try readFile(i);
    defer flitz.app.gpa.free(bytes);
    try large.setBytes(bytes);
}

fn goBack(_: *flitz.Widget, _: ?*anyopaque) void {
    pages.setCurrent(&view.group.widget);
    _ = view.group.widget.takeFocus();
}

fn setSize(_: *flitz.Widget, _: ?*anyopaque) void {
    const w = &view.group.widget;
    view.picture_size = w.scaled(([_]i32{ 32, 64, 128 })[sizes.value() orelse return]);
    w.relayout();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer waiting.deinit(flitz.app.gpa);
    arena = process.arena.allocator();
    const args = try process.minimal.args.toSlice(arena);
    if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) {
        directory = args[1];
        const entries = try flitz.files.list(arena, flitz.app.io, args[1], .{ .pattern = "*.{png,gif,jpg,jpeg,bmp,pbm,pgm,ppm,xpm,xbm,PNG,GIF,JPG,JPEG,BMP}" });
        var found: std.ArrayList(Thing) = .empty;
        for (entries) |e| if (!e.is_directory) try found.append(arena, .{ .name = e.name });
        things = found.items;
    } else {
        things = try arena.alloc(Thing, 200);
        for (things, 0..) |*thing, i| thing.* = .{
            .name = try std.fmt.allocPrint(arena, "{s} {s} {d}", .{ colors[i % colors.len][0], kinds[i / colors.len % kinds.len], i + 1 }),
            .number = i,
        };
    }

    const window: *flitz.Window = try .create(0, 0, "icons");
    defer window.destroy();
    const g = &window.group;
    sizes = try .create(g, .{}, "");
    for ([_][]const u8{ "&Small", "&Medium", "&Large" }) |label| _ = try sizes.add(label);
    sizes.choose(1);
    sizes.group.widget.setCallback(setSize, null);
    status = try .createOutput(g, .{}, "");
    // As wide as the longest text that it is likely to show.
    const field = &status.widget;
    field.wanted.w = field.withPadding(try common.textRoom(field, "8888 of 8888 selected", 1), field.style.get(.box)).w;

    pages = try .create(g, .{});
    view = try .create(&pages.group, .{}, "");
    view.multiple = true;
    // Files are read later, by their numbers.
    if (directory == null) view.moving = .{ .context = @ptrCast(&things), .move = move };
    view.group.widget.when.enter_key = true;
    view.group.widget.setCallback(chosen, null);
    try view.setSource(source);
    page = try .create(&pages.group, .{}, "");
    const back: *flitz.Button = try .create(page, .{}, "&Back");
    back.widget.setCallback(goBack, null);
    try back.widget.addShortcut(.{ .key = .escape });
    large = try .create(page, .{}, "");
    try page.setLayout(column(&.{ fixed(row(&.{ fixed(back), grow(space) })), grow(large) }), .{});

    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(sizes), grow(space), fixed(status) })),
        grow(pages),
    }), .{ .border = 8 });
    showStatus();
    _ = view.group.widget.takeFocus();
    if (common.isPicture()) {
        _ = view.selectOnly(5);
        _ = view.setSelected(6, true);
        showStatus();
    }
    try common.run(window);
}
