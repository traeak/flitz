// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows how two texts differ:
//!   zig build run-compare -- OLD NEW
//! Without the names of files it has two short ones.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const before =
    \\Pancakes for four
    \\
    \\250 g flour
    \\2 eggs
    \\half a liter of milk
    \\a little salt
    \\butter for the pan
    \\
    \\Mix the flour, the salt and half of the milk.
    \\Add the eggs.
    \\Stir until there are no lumps.
    \\Add the rest of the milk.
    \\Wait for ten minutes.
    \\Melt some butter in a hot pan.
    \\Pour in enough to cover the pan.
    \\Turn it when the top is dry.
    \\Eat them while they are warm.
    \\
;
const after =
    \\Pancakes for four
    \\
    \\250 g flour
    \\3 eggs
    \\half a liter of milk
    \\a little salt
    \\a spoon of sugar
    \\butter for the pan
    \\
    \\Mix the flour, the salt and half of the milk.
    \\Add the eggs.
    \\Stir until there are no lumps.
    \\Add the rest of the milk.
    \\Wait for half an hour.
    \\Melt some butter in a hot pan.
    \\Pour in enough to cover the pan.
    \\Turn it when the top is dry.
    \\
;

var view: *flitz.DiffView = undefined;
var numbers: *flitz.PageBar = undefined;

/// The bar shows at which difference the user is.
fn moved(_: *flitz.Widget, _: ?*anyopaque) void {
    if (view.current()) |i| numbers.setValue(i);
}
fn goTo(_: *flitz.Widget, _: ?*anyopaque) void {
    if (numbers.value < view.parts.len) view.goTo(numbers.value);
}
fn fold(w: *flitz.Widget, _: ?*anyopaque) void {
    view.setContext(if (w.flags.state) 2 else null) catch |err| return flitz.app.fail(err);
    goTo(w, null);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const arena = process.arena.allocator();
    const args = try process.minimal.args.toSlice(arena);
    var texts = [2][]const u8{ before, after };
    if (2 < args.len and !std.mem.startsWith(u8, args[1], "--")) {
        for (&texts, args[1..3]) |*text, name| text.* = try std.Io.Dir.cwd().readFileAlloc(process.io, name, arena, .limited(1 << 28));
    }

    const window: *flitz.Window = try .create(0, 0, "compare");
    defer window.destroy();
    const g = &window.group;
    view = try .create(g, .{}, "");
    // It is measured in characters of its font.
    view.wanted_columns = 46;
    view.wanted_rows = 18;
    view.group.widget.setCallback(moved, null);
    try view.setTexts(texts[0], texts[1]);
    numbers = try .create(g, .{}, "&Difference:");
    numbers.setPages(view.parts.len);
    numbers.widget.setCallback(goTo, null);
    const folds: *flitz.Button = try .createCheck(g, .{}, "&Only what differs");
    folds.widget.setCallback(fold, null);

    try g.setLayout(column(&.{
        grow(view),
        fixed(row(&.{ grow(numbers), fixed(folds) })),
    }), .{ .border = 8 });
    if (0 < view.parts.len) view.goTo(0);
    _ = view.group.widget.takeFocus();
    try common.run(window);
}
