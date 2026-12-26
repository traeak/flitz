// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Texts in tabs that can be closed and moved, also from one side to the other. The arrow at the end of the tabs shows all
//! of them.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var sides: [2]*flitz.TabGroup = undefined;
var status: *flitz.StatusBar = undefined;
var made: usize = 0;

/// The text in a card, which has nothing else.
fn editorOf(card: *flitz.Widget) *flitz.TextDisplay {
    return @alignCast(@fieldParentPtr("group", card.asGroup().?.children.items[0].asGroup().?));
}

fn open(tabs: *flitz.TabGroup, text: []const u8) !*flitz.Widget {
    made += 1;
    var name: [40]u8 = undefined;
    const card: *flitz.Group = try .create(&tabs.group, .{}, "");
    errdefer card.widget.destroy();
    try card.widget.copyLabel(std.fmt.bufPrint(&name, "Text {d}", .{made}) catch unreachable);
    const editor: *flitz.TextDisplay = try .createEditor(card, .{}, "");
    // Their size follows from the font.
    editor.columns = 40;
    editor.rows = 15;
    try editor.buffer.setText(text);
    editor.cursor_callback = .{ .function = showChanged, .data = card };
    try card.setLayout(column(&.{grow(editor)}), .{ .border = 0 });
    tabs.setCurrent(&card.widget);
    return &card.widget;
}

/// A star in front of the names of those that are not saved.
fn showChanged(_: *flitz.Widget, data: ?*anyopaque) void {
    const card: *flitz.Group = @ptrCast(@alignCast(data.?));
    const has_star = std.mem.startsWith(u8, card.widget.label, "*");
    if (has_star or !editorOf(&card.widget).buffer.isModified()) return;
    var name: [41]u8 = undefined;
    card.widget.copyLabel(std.fmt.bufPrint(&name, "*{s}", .{card.widget.label}) catch return) catch |err| flitz.app.fail(err);
}

fn new(_: *flitz.Widget, _: ?*anyopaque) void {
    // Where the user is, or else at the left.
    const tabs = sides[@intFromBool(sides[1].group.widget.containsOptional(flitz.app.focus()))];
    const card = open(tabs, "") catch |err| return flitz.app.fail(err);
    _ = card.takeFocus();
    show("A new one") catch |err| flitz.app.fail(err);
}

fn close(_: *anyopaque, _: *flitz.TabGroup, card: *flitz.Widget) flitz.app.Error!void {
    if (editorOf(card).buffer.isModified()) {
        if (!try flitz.dialog.ask("Close {s} and lose what was typed?", .{card.label})) return;
    }
    card.destroy();
    try show("Closed one");
}

fn changed(w: *flitz.Widget, _: ?*anyopaque) void {
    show(switch (flitz.TabGroup.fromWidget(w).?.reason) {
        .chosen => "Another one",
        .moved => "Moved one",
        // The other side calls back, too.
        .gave => return,
        .received => "Moved one to the other side",
    }) catch |err| flitz.app.fail(err);
}

fn show(what: []const u8) !void {
    try status.set(.left, "{s}", .{what});
    try status.set(.right, "{d} and {d} texts", .{ sides[0].group.children.items.len, sides[1].group.children.items.len });
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "documents");
    defer window.destroy();
    const g = &window.group;
    const button: *flitz.Button = try .create(g, .{}, "&New text");
    button.widget.setCallback(new, null);
    var nothing: u8 = 0;
    for (&sides) |*side| {
        const tabs: *flitz.TabGroup = try .create(g, .{});
        tabs.keeps_width = true;
        tabs.moving = true;
        tabs.receiving = .{};
        tabs.closing = .{ .context = &nothing, .close = close };
        tabs.group.widget.setCallback(changed, null);
        side.* = tabs;
    }
    status = try .create(g, .{});
    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(button), grow(space) })),
        grow(row(&.{ grow(sides[0]), grow(sides[1]) })),
        fixed(status),
    }), .{});
    for (0..9) |i| _ = try open(sides[i / 6], if (i % 2 == 0) "Drag a tab to move it,\nalso to the other side.\n" else "The wheel scrolls the tabs.\n");
    for (sides) |tabs| tabs.setCurrent(tabs.group.children.items[1]);
    try show("Drag the tabs, or close them");
    try common.run(window);
}
