// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Text fields and menus, placed without any coordinates.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const stack = flitz.layout.stack;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var status: *flitz.Widget = undefined;

/// Shows what was chosen or typed.
fn report(w: *flitz.Widget, _: ?*anyopaque) void {
    var buffer: [200]u8 = undefined;
    const is_typed = w == &name.widget;
    const text = if (is_typed) name.text() else w.label;
    const line = std.fmt.bufPrint(&buffer, "{s}{s}", .{ text, if (w.flags.state) " (on)" else "" }) catch text;
    // An & or @ that was typed is only that.
    status.flags.raw_label = is_typed;
    status.copyLabel(line) catch {};
}

var name: *flitz.Input = undefined;

fn quit(_: *flitz.Widget, data: ?*anyopaque) void {
    const window: *flitz.Window = @ptrCast(@alignCast(data.?));
    window.hide();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "widgets");
    defer window.destroy();
    const g = &window.group;

    const bar: *flitz.Menu = try .create(.bar, g, .{}, "");
    _ = try bar.add("&File/&Open...", .{ .key = .char('o'), .ctrl = true }, .{ .function = report });
    _ = try bar.add("&File/&Save", .{ .key = .char('s'), .ctrl = true }, .{ .function = report });
    _ = try bar.add("&File/&Recent/one.txt", null, .{ .function = report });
    _ = try bar.add("&File/&Recent/two.txt", null, .{ .function = report });
    _ = try flitz.Divider.create(bar.group.children.items[0].asGroup().?);
    _ = try bar.add("&File/&Quit", .{ .key = .char('q'), .ctrl = true }, .{ .function = quit, .data = window });
    const grid = try bar.add("&View/Show &grid", .{ .key = .char('g'), .ctrl = true }, .{ .function = report });
    grid.type = .toggle;
    _ = grid.setState(true);
    for ([_][]const u8{ "View/S&mall", "View/&Large" }, 0..) |path, i| {
        const size = try bar.add(path, null, .{ .function = report });
        size.type = .radio;
        if (i == 0) _ = size.setState(true);
    }

    name = try .create(g, .{}, "Name");
    try name.setText("FLTK");
    name.widget.setCallback(report, null);
    name.widget.when = .{ .changed = true };
    const password: *flitz.Input = try .create(g, .{}, "Password");
    password.kind = .secret;
    try password.setText("secret");
    const color: *flitz.Menu = try .create(.choice, g, .{}, "Favorite color");
    for ([_][]const u8{ "@Cred;@square; Red", "@Cgreen;@square; Green", "@Cblue;@square; Blue" }) |label|
        _ = try color.add(label, null, .{ .function = report });
    const notes: *flitz.Input = try .create(g, .{}, "Notes");
    notes.kind = .word_wrap;
    notes.rows = 5;
    notes.columns = 40;
    try notes.setText("This field wraps its text between words. It gets all of the room that is left over when the window grows.\n\nTabs\tand\nlines work, too.");

    status = try .createLabel(g, "Try the menus, or the right mouse button");
    const tools: *flitz.Menu = try .create(.button, g, .{}, "&Tools");
    _ = try tools.add("Hammer", null, .{ .function = report });
    _ = try tools.add("Saw", null, .{ .function = report });
    const close: *flitz.Button = try .create(g, .{}, "&Close");
    close.widget.setCallback(quit, window);

    // Covers everything, but only reacts to the right button.
    const context: *flitz.Menu = try .create(.context, g, .{}, "");
    _ = try context.add("Cut", null, .{ .function = report });
    _ = try context.add("Copy", null, .{ .function = report });

    // The menu bar goes from edge to edge, so the rest has a layout inside.
    try g.setLayout(stack(&.{ fixed(column(&.{
        fixed(bar),
        grow(row(&.{
            fixed(flitz.layout.gap(1, 0)),
            grow(column(&.{
                fixed(name),
                fixed(password),
                fixed(color),
                grow(notes),
                fixed(row(&.{ grow(status), fixed(tools), fixed(close) })),
                fixed(flitz.layout.gap(0, 1)),
            })),
            fixed(flitz.layout.gap(1, 0)),
        })),
    })), fixed(context) }), .{ .border = 0 });

    try common.run(window);
}
