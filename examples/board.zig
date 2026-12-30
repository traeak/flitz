// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What has to be done in a garden. The cards can be moved to other columns, and new ones can be added.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const BoardView = flitz.BoardView;

const Card = struct { name: []const u8, note: []const u8 = "", color: ?flitz.Color = null };

const plants: flitz.Color = .rgb(0x4c, 0xa8, 0x50);
const tools: flitz.Color = .rgb(0xe0, 0x8a, 0x2c);
const names = [_][]const u8{ "To do", "Today", "Waiting", "Done" };
const made = [names.len][]const Card{
    &.{
        .{ .name = "Plant the tomatoes", .note = "after the last frost", .color = plants },
        .{ .name = "Repair the handle of the old spade", .note = "Kim", .color = tools },
        .{ .name = "Find out what eats the salad at night", .note = "Robin" },
    },
    &.{
        .{ .name = "Water the beans & peas", .note = "in the evening", .color = plants },
        .{ .name = "Cut the hedge", .note = "Kim, Robin", .color = plants },
    },
    &.{.{ .name = "New hose", .note = "ordered on Monday", .color = tools }},
    &.{.{ .name = "Clean the pond", .note = "Robin" }},
};

var gpa: std.mem.Allocator = undefined;
/// For the names of new cards.
var texts: std.heap.ArenaAllocator = undefined;
var cards: [names.len]std.ArrayList(Card) = @splat(.empty);
var board: *BoardView = undefined;
var input: *flitz.Input = undefined;
var status: *flitz.Input = undefined;

const vtable: BoardView.Source.VTable = .{ .columns = columnCount, .columnName = columnName, .count = count, .card = card, .move = move, .remove = remove };

fn columnCount(_: *anyopaque) usize {
    return names.len;
}
fn columnName(_: *anyopaque, i: usize) error{OutOfMemory}![]const u8 {
    return names[i];
}
fn count(_: *anyopaque, i: usize) usize {
    return cards[i].items.len;
}
fn card(_: *anyopaque, id: BoardView.Id) error{OutOfMemory}!BoardView.Card {
    const c = cards[id.column].items[id.index];
    return .{ .name = c.name, .note = c.note, .color = c.color };
}
fn move(_: *anyopaque, id: BoardView.Id, to: BoardView.Id) error{OutOfMemory}!void {
    try cards[to.column].ensureUnusedCapacity(gpa, 1);
    const c = cards[id.column].orderedRemove(id.index);
    cards[to.column].insertAssumeCapacity(to.index, c);
}
fn remove(_: *anyopaque, id: BoardView.Id) error{OutOfMemory}!void {
    _ = cards[id.column].orderedRemove(id.index);
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    const id = board.selected orelse return status.setText(if (board.reason == .removed) "Removed" else "");
    const c = cards[id.column].items[id.index];
    var buffer: [300]u8 = undefined;
    try status.setText(std.fmt.bufPrint(&buffer, "{s}: {s}", .{ names[id.column], c.name }) catch c.name);
}
fn add(_: *flitz.Widget, _: ?*anyopaque) void {
    addCard() catch |err| flitz.app.fail(err);
}
fn addCard() !void {
    const name = std.mem.trim(u8, input.text(), " ");
    if (name.len == 0) return;
    try cards[0].append(gpa, .{ .name = try texts.allocator().dupe(u8, name) });
    const id: BoardView.Id = .{ .column = 0, .index = cards[0].items.len - 1 };
    board.itemsChanged();
    board.select(id);
    try board.reveal(id);
    try input.setText("");
    try show();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    gpa = process.gpa;
    texts = .init(gpa);
    defer texts.deinit();
    defer for (&cards) |*c| c.deinit(gpa);
    for (&cards, made) |*c, some| try c.appendSlice(gpa, some);

    const window: *flitz.Window = try .create(0, 0, "board");
    defer window.destroy();
    const g = &window.group;
    board = try .create(g, .{}, "");
    board.setSource(.{ .context = @ptrCast(&cards), .vtable = &vtable });
    board.group.widget.setCallback(changed, null);
    // Each column has room for a name like this one in two lines, and there are some cards below each other.
    const room = try common.textRoom(&board.group.widget, "Find out what eats the", 3 * 5);
    board.group.widget.wanted = .{ .w = @as(i32, names.len) * (room.w + board.group.widget.scaled(32)), .h = room.h + board.group.widget.scaled(16) * 6 };
    input = try .create(g, .{}, "&New:");
    input.widget.when = .{ .enter_key = true };
    input.widget.setCallback(add, null);
    const button: *flitz.Button = try .create(g, .{}, "&Add");
    button.widget.setCallback(add, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        grow(board),
        fixed(row(&.{ grow(input), fixed(button) })),
        fixed(status),
    }), .{ .border = 8 });
    board.select(.{ .column = 1, .index = 0 });
    try show();
    _ = board.group.widget.takeFocus();
    try common.run(window);
}
