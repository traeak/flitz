// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows that can be dragged from one list to another: trees at the top, and tables below them.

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
    try g.setLayout(column(&.{
        grow(row(&.{ grow(left), grow(right) })),
        grow(row(&.{ grow(open_table), grow(done_table) })),
    }), .{});
    try common.run(window);
}
