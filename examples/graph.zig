// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Calculates with boxes: drag from the right side of one to the left side of another. A double click on a number changes it.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;
const GraphView = flitz.GraphView;
const Link = GraphView.Link;

const Kind = enum { number, sum, product, result };

const Node = struct { kind: Kind, x: i32, y: i32, value: f64 = 0 };

var gpa: std.mem.Allocator = undefined;
var nodes: std.ArrayList(Node) = .empty;
var links: std.ArrayList(Link) = .empty;
var view: *GraphView = undefined;
var number: *flitz.ValueInput = undefined;
var name: [60]u8 = undefined;

const vtable: GraphView.Source.VTable = .{
    .count = count,
    .node = node,
    .linkCount = linkCount,
    .link = linkAt,
    .move = move,
    .allows = allows,
    .connect = connect,
    .disconnect = disconnect,
    .remove = remove,
};

fn count(_: *anyopaque) usize {
    return nodes.items.len;
}
fn node(_: *anyopaque, i: usize) error{OutOfMemory}!GraphView.Node {
    const n = nodes.items[i];
    const value = valueOf(i);
    const text = switch (n.kind) {
        .number => std.fmt.bufPrint(&name, "Number {d}", .{value}),
        .sum => std.fmt.bufPrint(&name, "Sum {d}", .{value}),
        .product => std.fmt.bufPrint(&name, "Product {d}", .{value}),
        .result => std.fmt.bufPrint(&name, "Result {d}", .{value}),
    } catch "Too long";
    return .{
        .name = text,
        .x = n.x,
        .y = n.y,
        .inputs = switch (n.kind) {
            .number => &.{},
            .sum, .product => &.{ "a", "b" },
            .result => &.{"value"},
        },
        .outputs = if (n.kind == .result) &.{} else &.{"out"},
        .color = switch (n.kind) {
            .number => .rgb(0x9c, 0xc4, 0xf0),
            .sum, .product => .rgb(0xf6, 0xc8, 0x8a),
            .result => .rgb(0x9a, 0xd8, 0xa8),
        },
        .tooltip = if (n.kind == .number) "Double click to change it" else "",
    };
}
fn linkCount(_: *anyopaque) usize {
    return links.items.len;
}
fn linkAt(_: *anyopaque, i: usize) Link {
    return links.items[i];
}
fn move(_: *anyopaque, i: usize, x: i32, y: i32) void {
    nodes.items[i].x = x;
    nodes.items[i].y = y;
}

/// Nothing can depend on itself.
fn allows(_: *anyopaque, link: Link) bool {
    return !needs(link.from, link.to);
}
fn needs(i: usize, other: usize) bool {
    if (i == other) return true;
    for (links.items) |l| if (l.to == i and needs(l.from, other)) return true;
    return false;
}

/// An input has only one link, so another one goes away.
fn connect(_: *anyopaque, link: Link) error{OutOfMemory}!void {
    try links.ensureUnusedCapacity(gpa, 1);
    for (links.items, 0..) |l, i| if (l.to == link.to and l.input == link.input) {
        _ = links.orderedRemove(i);
        break;
    };
    links.appendAssumeCapacity(link);
}
fn disconnect(_: *anyopaque, i: usize) error{OutOfMemory}!void {
    _ = links.orderedRemove(i);
}
fn remove(_: *anyopaque, i: usize) error{OutOfMemory}!void {
    _ = nodes.orderedRemove(i);
    var k = links.items.len;
    while (0 < k) {
        k -= 1;
        const l = &links.items[k];
        if (l.from == i or l.to == i) {
            _ = links.orderedRemove(k);
            continue;
        }
        // The ones after it have other numbers now.
        if (i < l.from) l.from -= 1;
        if (i < l.to) l.to -= 1;
    }
}

fn valueOf(i: usize) f64 {
    const n = nodes.items[i];
    return switch (n.kind) {
        .number => n.value,
        .sum => inputOf(i, 0, 0) + inputOf(i, 1, 0),
        .product => inputOf(i, 0, 1) * inputOf(i, 1, 1),
        .result => inputOf(i, 0, 0),
    };
}
fn inputOf(i: usize, input: usize, otherwise: f64) f64 {
    for (links.items) |l| if (l.to == i and l.input == input) return valueOf(l.from);
    return otherwise;
}

/// The number that is selected.
fn current() ?*Node {
    const n = switch (view.selected orelse return null) {
        .node => |i| &nodes.items[i],
        .link => return null,
    };
    return if (n.kind == .number) n else null;
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    if (current()) |n| {
        number.setValue(n.value) catch |err| return flitz.app.fail(err);
        number.group.widget.activate();
        if (view.reason == .activated and number.input.widget.takeFocus()) number.input.select(number.input.text().len, 0);
    } else number.group.widget.deactivate();
}
fn setNumber(_: *flitz.Widget, _: ?*anyopaque) void {
    const n = current() orelse return;
    n.value = number.value();
    // The names have other lengths now.
    view.itemsChanged();
}

fn add(comptime kind: Kind) *const fn (*flitz.Widget, ?*anyopaque) void {
    return struct {
        fn callback(_: *flitz.Widget, _: ?*anyopaque) void {
            // Beside the ones that were added before.
            const n: i32 = @intCast(nodes.items.len % 8);
            nodes.append(gpa, .{ .kind = kind, .x = 20 + 24 * n, .y = 170 + 12 * n }) catch |err| return flitz.app.fail(err);
            view.itemsChanged();
            view.select(.{ .node = nodes.items.len - 1 });
            view.reveal(nodes.items.len - 1) catch |err| return flitz.app.fail(err);
            view.reason = .selected;
            changed(&view.group.widget, null);
        }
    }.callback;
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    gpa = process.gpa;
    defer nodes.deinit(gpa);
    defer links.deinit(gpa);
    try nodes.appendSlice(gpa, &.{
        .{ .kind = .number, .x = 20, .y = 20, .value = 3 },
        .{ .kind = .number, .x = 20, .y = 100, .value = 4 },
        .{ .kind = .sum, .x = 170, .y = 40 },
        .{ .kind = .product, .x = 310, .y = 90 },
        .{ .kind = .result, .x = 440, .y = 60 },
    });
    try links.appendSlice(gpa, &.{
        .{ .from = 0, .to = 2 },
        .{ .from = 1, .to = 2, .input = 1 },
        .{ .from = 2, .to = 3 },
        .{ .from = 1, .to = 3, .input = 1 },
        .{ .from = 3, .to = 4 },
    });

    const window: *flitz.Window = try .create(0, 0, "graph");
    defer window.destroy();
    const g = &window.group;
    view = try .create(g, .{}, "");
    view.setSource(.{ .context = @ptrCast(&nodes), .vtable = &vtable });
    view.group.widget.setCallback(changed, null);
    // So many letters in each direction.
    const letters = try common.textRoom(&view.group.widget, "00000000000000000000000000000000000000000000000000000000000000000000000000000000", 18);
    view.group.widget.wanted = .{ .w = letters.w, .h = letters.h };
    var buttons: [3]*flitz.Button = undefined;
    inline for (&buttons, .{ "&Number", "&Sum", "&Product" }, .{ Kind.number, Kind.sum, Kind.product }) |*b, text, kind| {
        b.* = try .create(g, .{}, text);
        b.*.widget.setCallback(add(kind), null);
    }
    number = try .create(g, .{}, "&Value:");
    number.group.widget.setCallback(setNumber, null);
    try g.setLayout(column(&.{
        grow(view),
        fixed(row(&.{ fixed(buttons[0]), fixed(buttons[1]), fixed(buttons[2]), grow(space), fixed(number) })),
    }), .{ .border = 8 });
    view.select(.{ .node = 0 });
    changed(&view.group.widget, null);
    _ = view.group.widget.takeFocus();
    try common.run(window);
}
