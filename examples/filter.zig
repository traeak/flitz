// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A list, and a button that opens a panel for what is shown in it. The panel stays open while the list changes.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const Plant = struct { name: []const u8, kind: Kind, height: f32 };
const Kind = enum { tree, bush, herb };
const plants = [_]Plant{
    .{ .name = "Apple tree", .kind = .tree, .height = 8 },   .{ .name = "Basil", .kind = .herb, .height = 0.5 },
    .{ .name = "Beech", .kind = .tree, .height = 35 },       .{ .name = "Blackberry", .kind = .bush, .height = 2 },
    .{ .name = "Elder", .kind = .bush, .height = 6 },        .{ .name = "Gooseberry", .kind = .bush, .height = 1.2 },
    .{ .name = "Hazel", .kind = .bush, .height = 5 },        .{ .name = "Lavender", .kind = .herb, .height = 0.8 },
    .{ .name = "Mint", .kind = .herb, .height = 0.6 },       .{ .name = "Oak", .kind = .tree, .height = 30 },
    .{ .name = "Pear tree", .kind = .tree, .height = 12 },   .{ .name = "Rosemary", .kind = .herb, .height = 1.5 },
    .{ .name = "Strawberry", .kind = .herb, .height = 0.2 }, .{ .name = "Thyme", .kind = .herb, .height = 0.3 },
};
const tallest = 40;

var list: *flitz.Browser = undefined;
var rows: [plants.len]*flitz.Widget = undefined;
var filter: *flitz.Popover = undefined;
var name: *flitz.Input = undefined;
var kinds: [std.enums.values(Kind).len]*flitz.Button = undefined;
var height: *flitz.RangeSlider = undefined;
var status: *flitz.Label = undefined;

fn change(_: *flitz.Widget, _: ?*anyopaque) void {
    update() catch |err| flitz.app.fail(err);
}

fn update() !void {
    var n: usize = 0;
    for (plants, rows) |p, w| {
        const fits = kinds[@backingInt(p.kind)].value() and height.low() <= p.height and p.height <= height.high() and
            std.ascii.findIgnoreCase(p.name, name.text()) != null;
        if (fits) w.show() else w.hide();
        n += @intFromBool(fits);
    }
    var buffer: [40]u8 = undefined;
    try status.widget.copyLabel(std.fmt.bufPrint(&buffer, "{d} of {d}", .{ n, plants.len }) catch unreachable);
}

fn showAll(_: *flitz.Widget, _: ?*anyopaque) void {
    name.setText("") catch |err| return flitz.app.fail(err);
    for (kinds) |b| _ = b.widget.setState(true);
    height.setValues(0, tallest);
    filter.close();
    update() catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "filter");
    defer window.destroy();
    const g = &window.group;

    filter = try .create(g, .{}, "&Filter");
    list = try .create(g, .{}, "");
    status = try .create(g, "", &list.group.widget);
    for (plants, &rows) |p, *w| w.* = try list.add(p.name);
    const w = &list.group.widget;
    const room = w.withPadding(try common.textRoom(w, "The name of a plant, and enough room for the panel beside it", 14), w.style.get(.box));
    w.wanted = .{ .w = room.w, .h = room.h };

    const inside = filter.inside;
    name = try .create(inside, .{}, "&Name:");
    name.widget.when = .{ .changed = true };
    name.widget.setCallback(change, null);
    for (&kinds, [_][]const u8{ "&Trees", "&Bushes", "&Herbs" }) |*b, text| {
        b.* = try .createCheck(inside, .{}, text);
        _ = b.*.widget.setState(true);
        b.*.widget.setCallback(change, null);
    }
    height = try .create(.horizontal, inside, .{}, "Height in meters");
    height.setRange(0, tallest, 0.5);
    height.setValues(0, tallest);
    height.widget().setCallback(change, null);
    const all: *flitz.Button = try .create(inside, .{}, "Show &all");
    all.widget.setCallback(showAll, null);
    try inside.setLayout(column(&.{
        fixed(name),
        fixed(row(&.{ fixed(kinds[0]), fixed(kinds[1]), fixed(kinds[2]) })),
        fixed(height),
        fixed(row(&.{ grow(space), fixed(all) })),
    }), .{ .border = 8 });

    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(filter), grow(space), fixed(status) })),
        grow(list),
    }), .{ .border = 10 });
    try update();
    try common.run(window);
}
