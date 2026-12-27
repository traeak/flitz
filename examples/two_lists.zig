// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows that can be dragged from one list to another: trees at the top, tables below them, and then pictures.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const Task = struct { name: []const u8, hours: []const u8 };

const Tasks = struct {
    list: std.ArrayList(Task) = .empty,

    const columns = [_]flitz.Table.Column{ .{ .label = "Task", .width = 170 }, .{ .label = "Hours", .width = 70 } };
    const vtable: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell };

    fn from(context: *anyopaque) *Tasks {
        return @ptrCast(@alignCast(context));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn cell(context: *anyopaque, index: usize, at: usize) error{OutOfMemory}!flitz.Table.Cell {
        const task = from(context).list.items[index];
        return .{ .text = if (at == 0) task.name else task.hours };
    }
    fn move(context: *anyopaque, table: *flitz.Table, to: usize) flitz.app.Error!void {
        try table.moveSelected(Task, from(context).list.items, to);
    }
    /// These rows only fit into a table that also has tasks.
    fn accepts(_: *anyopaque, _: *flitz.Table, other: flitz.RowList, _: usize) bool {
        return other == .table;
    }
    fn receive(context: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) flitz.app.Error!void {
        const theirs = from(other.table.source.?.context);
        try table.takeSelected(Task, flitz.app.gpa, &from(context).list, other.table, &theirs.list, to);
    }

    fn show(t: *Tasks, g: *flitz.Group, tasks: []const Task) !*flitz.Table {
        try t.list.appendSlice(flitz.app.gpa, tasks);
        const table: *flitz.Table = try .create(g, .{}, "");
        try table.setColumns(&columns);
        try table.setSource(.{ .context = t, .vtable = &vtable });
        table.multiple = true;
        table.moving = .{ .context = t, .move = move };
        table.receiving = .{ .context = t, .receive = receive, .accepts = accepts };
        return table;
    }
};

const Color = struct { name: []const u8, rgb: [3]u8 };

const Colors = struct {
    list: std.ArrayList(Color) = .empty,

    const side = 64;
    const vtable: flitz.IconView.Source.VTable = .{ .count = count, .item = item, .picture = picture };

    fn from(context: *anyopaque) *Colors {
        return @ptrCast(@alignCast(context));
    }
    fn count(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        return .{ .name = from(context).list.items[i].name };
    }
    /// A disc. The view keeps a copy.
    fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const Last = struct {
            var rgba: [side * side][4]u8 = undefined;
        };
        const rgb = from(context).list.items[i].rgb;
        for (&Last.rgba, 0..) |*p, n| {
            const x = @as(f32, @floatFromInt(n % side)) + 0.5 - side / 2;
            const y = @as(f32, @floatFromInt(n / side)) + 0.5 - side / 2;
            const cover = std.math.clamp(side / 2 - std.math.hypot(x, y), 0, 1);
            p.* = .{ rgb[0], rgb[1], rgb[2], @intFromFloat(255 * cover) };
        }
        return .{ .width = side, .height = side, .rgba = std.mem.sliceAsBytes(&Last.rgba) };
    }
    fn move(context: *anyopaque, view: *flitz.IconView, to: usize) flitz.app.Error!void {
        try view.moveSelected(Color, from(context).list.items, to);
    }
    fn accepts(_: *anyopaque, _: *flitz.IconView, other: flitz.RowList, _: usize) bool {
        return other == .icons;
    }
    fn receive(context: *anyopaque, view: *flitz.IconView, other: flitz.RowList, to: usize) flitz.app.Error!void {
        const theirs = from(other.icons.source.?.context);
        try view.takeSelected(Color, flitz.app.gpa, &from(context).list, other.icons, &theirs.list, to);
    }

    fn show(c: *Colors, g: *flitz.Group, colors: []const Color) !*flitz.IconView {
        try c.list.appendSlice(flitz.app.gpa, colors);
        const view: *flitz.IconView = try .create(g, .{}, "");
        view.picture_size = view.group.widget.scaled(32);
        view.name_length = 8;
        view.wanted_columns = 3;
        view.wanted_rows = 2;
        view.multiple = true;
        try view.setSource(.{ .context = c, .vtable = &vtable });
        view.moving = .{ .context = c, .move = move };
        view.receiving = .{ .context = c, .receive = receive, .accepts = accepts };
        return view;
    }
};

fn tree(g: *flitz.Group, paths: []const []const u8) !*flitz.Browser {
    const b: *flitz.Browser = try .create(g, .{}, "");
    for (paths) |path| _ = try b.add(path);
    _ = try b.setOpen(.init(&.{0}), true);
    b.multiple = true;
    b.moving = .own_rows;
    b.receiving = .own_rows;
    return b;
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    var open: Tasks = .{};
    defer open.list.deinit(process.gpa);
    var done: Tasks = .{};
    defer done.list.deinit(process.gpa);
    var all: Colors = .{};
    defer all.list.deinit(process.gpa);
    var liked: Colors = .{};
    defer liked.list.deinit(process.gpa);
    const window: *flitz.Window = try .create(0, 0, "two lists");
    defer window.destroy();
    const g = &window.group;
    const left = try tree(g, &.{ "Fruit/Apple", "Fruit/Pear", "Fruit/Plum", "Bread", "Cheese" });
    const right = try tree(g, &.{ "Basket/Milk", "Basket/Eggs", "Later/Candles" });
    const open_table = try open.show(g, &.{
        .{ .name = "Paint the fence", .hours = "6" },
        .{ .name = "Repair the lamp", .hours = "1" },
        .{ .name = "Sort the photos", .hours = "12" },
        .{ .name = "Call the plumber", .hours = "0.5" },
    });
    const done_table = try done.show(g, &.{
        .{ .name = "Clean the gutter", .hours = "2" },
        .{ .name = "Sharpen the knives", .hours = "1" },
    });
    const all_view = try all.show(g, &.{
        .{ .name = "Red", .rgb = .{ 200, 50, 45 } },
        .{ .name = "Orange", .rgb = .{ 230, 130, 40 } },
        .{ .name = "Yellow", .rgb = .{ 235, 205, 60 } },
        .{ .name = "Green", .rgb = .{ 70, 150, 75 } },
        .{ .name = "Violet", .rgb = .{ 130, 80, 175 } },
    });
    const liked_view = try liked.show(g, &.{.{ .name = "Blue", .rgb = .{ 50, 100, 195 } }});
    try g.setLayout(column(&.{
        grow(row(&.{ grow(left), grow(right) })),
        grow(row(&.{ grow(open_table), grow(done_table) })),
        grow(row(&.{ grow(all_view), grow(liked_view) })),
    }), .{});
    try common.run(window);
}
