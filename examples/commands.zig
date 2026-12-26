// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A menu bar with many commands, and a button that finds them by their names. Ctrl+Shift+P opens it, too.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const plain = [_]struct { []const u8, []const u8 }{
    .{ "&File/&New", "Ctrl+N" },                .{ "File/&Open...", "Ctrl+O" },
    .{ "File/&Save", "Ctrl+S" },                .{ "File/Save &as...", "Ctrl+Shift+S" },
    .{ "File/&Export/As a &picture...", "" },   .{ "File/Export/As a &web page...", "" },
    .{ "&Edit/Copy the &line", "Ctrl+L" },      .{ "Edit/&Sort the lines", "" },
    .{ "Edit/&Change/To &upper case", "" },     .{ "Edit/Change/To &lower case", "" },
    .{ "&Go to/&Start of the text", "Ctrl+G" }, .{ "Go to/&End of the text", "Ctrl+E" },
};

var text: *flitz.Input = undefined;
var finder: *flitz.CommandFinder = undefined;
var status: *flitz.StatusBar = undefined;

fn tell(w: *flitz.Widget, _: ?*anyopaque) void {
    show(w) catch |err| flitz.app.fail(err);
}

fn show(w: *flitz.Widget) !void {
    const name = try flitz.label.plain(flitz.app.gpa, w.label, w.flags);
    defer flitz.app.gpa.free(name);
    try status.set(.left, "{s}{s}", .{ name, if (w.type != .toggle) "" else if (w.flags.state) ": on" else ": off" });
}

fn wrap(w: *flitz.Widget, data: ?*anyopaque) void {
    text.kind = if (w.flags.state) .word_wrap else .multiline;
    text.widget.relayout();
    text.widget.redraw();
    tell(w, data);
}

fn find(_: *flitz.Widget, _: ?*anyopaque) void {
    finder.open() catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "commands");
    defer window.destroy();
    const g = &window.group;

    const menu: *flitz.Menu = try .create(.bar, g, .{}, "");
    for (plain) |p| _ = try menu.add(p[0], flitz.event.Shortcut.parse(p[1]), .{ .function = tell });
    const wraps = try menu.add("&View/&Wrap lines", null, .{ .function = wrap });
    wraps.type = .toggle;
    _ = wraps.setState(true);
    const numbers = try menu.add("View/Line &numbers", null, .{ .function = tell });
    numbers.type = .toggle;
    _ = try menu.add("&Help/&Find a command...", .parse("Ctrl+Shift+P"), .{ .function = find });

    finder = try .create(g, .{}, "Find a &command", menu);
    text = try .create(g, .{}, "");
    text.kind = .word_wrap;
    try text.setText("Push the button, or press Ctrl+Shift+P. Then type a part of a command, such as \"case\" or \"save as\".");
    const w = &text.widget;
    const room = w.withPadding(try common.textRoom(w, "A line of text that is not too long, with room for the button above it", 10), w.style.get(.box));
    w.wanted = .{ .w = room.w, .h = room.h };
    status = try .create(g, .{});

    try g.setLayout(column(&.{ fixed(row(&.{ grow(menu), fixed(finder) })), grow(text), fixed(status) }), .{ .border = 4 });
    try common.run(window);
}
