// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Texts in tabs that can be closed and moved, also from one side to the other, and to another window. One that is
//! dropped outside of all windows gets its own. The arrow at the end of the tabs shows all of them.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

/// A window with one or two groups of tabs.
const Desk = struct {
    window: *flitz.Window,
    sides: [2]?*flitz.TabGroup = .{ null, null },
    status: *flitz.StatusBar,

    /// Windows that were closed are used again. It is not shown yet.
    fn open(sides: usize) !*Desk {
        const all = desks.items;
        for (all[@min(1, all.len)..]) |d| if (!d.window.isShown()) return d;
        const d = try flitz.app.gpa.create(Desk);
        errdefer flitz.app.gpa.destroy(d);
        const window: *flitz.Window = try .create(0, 0, "documents");
        errdefer window.destroy();
        const g = &window.group;
        const text: *flitz.Button = try .create(g, .{}, "&New text");
        text.widget.setCallback(newText, d);
        const other: *flitz.Button = try .create(g, .{}, "New &window");
        other.widget.setCallback(newWindow, null);
        d.* = .{ .window = window, .status = undefined };
        for (d.sides[0..sides]) |*side| {
            const tabs: *flitz.TabGroup = try .create(g, .{});
            tabs.keeps_width = true;
            tabs.moving = true;
            tabs.receiving = .{};
            tabs.leaving = .{ .context = d, .open = openOwn, .accepts = canLeave };
            tabs.closing = .{ .context = d, .close = close };
            tabs.group.widget.setCallback(changed, d);
            side.* = tabs;
        }
        d.status = try .create(g, .{});
        const buttons = fixed(row(&.{ fixed(text), fixed(other), grow(space) }));
        try g.setLayout(if (d.sides[1]) |second|
            column(&.{ buttons, grow(row(&.{ grow(d.sides[0].?), grow(second) })), fixed(d.status) })
        else
            column(&.{ buttons, grow(d.sides[0].?), fixed(d.status) }), .{});
        window.widget().setCallback(closeWindow, d);
        try desks.append(flitz.app.gpa, d);
        return d;
    }

    fn count(d: *const Desk) usize {
        var n: usize = 0;
        for (d.sides) |side| if (side) |tabs| {
            n += tabs.group.children.items.len;
        };
        return n;
    }

    fn show(d: *Desk, what: []const u8) !void {
        try d.status.set(.left, "{s}", .{what});
        try d.status.set(.right, "Texts: {d}", .{d.count()});
    }

    fn from(data: ?*anyopaque) *Desk {
        return @ptrCast(@alignCast(data.?));
    }
};

var desks: std.ArrayList(*Desk) = .empty;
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

fn newText(_: *flitz.Widget, data: ?*anyopaque) void {
    const d = Desk.from(data);
    // Where the user is, or else at the left.
    var tabs = d.sides[0].?;
    if (d.sides[1]) |second| if (second.group.widget.containsOptional(flitz.app.focus())) {
        tabs = second;
    };
    const card = open(tabs, "") catch |err| return flitz.app.fail(err);
    _ = card.takeFocus();
    d.show("A new one") catch |err| flitz.app.fail(err);
}

fn newWindow(_: *flitz.Widget, _: ?*anyopaque) void {
    const d = Desk.open(1) catch |err| return flitz.app.fail(err);
    if (d.count() == 0) _ = open(d.sides[0].?, "Drag tabs from one window to the other.\n") catch |err| return flitz.app.fail(err);
    d.window.show() catch |err| return flitz.app.fail(err);
    d.show("Another window") catch |err| flitz.app.fail(err);
}

/// For a text that was dropped outside.
fn openOwn(_: *anyopaque, _: *flitz.TabGroup, _: *flitz.Widget) flitz.app.Error!?*flitz.TabGroup {
    return (try Desk.open(1)).sides[0];
}

/// The only one in a window already has its own.
fn canLeave(data: *anyopaque, _: *flitz.TabGroup, _: *flitz.Widget) bool {
    return 1 < Desk.from(data).count();
}

fn close(data: *anyopaque, _: *flitz.TabGroup, card: *flitz.Widget) flitz.app.Error!void {
    if (editorOf(card).buffer.isModified()) {
        if (!try flitz.dialog.ask("Close {s} and lose what was typed?", .{card.label})) return;
    }
    card.destroy();
    try Desk.from(data).show("Closed one");
}

fn closeWindow(_: *flitz.Widget, data: ?*anyopaque) void {
    const d = Desk.from(data);
    var unsaved: usize = 0;
    for (d.sides) |side| if (side) |tabs| for (tabs.group.children.items) |card| {
        unsaved += @intFromBool(editorOf(card).buffer.isModified());
    };
    if (0 < unsaved) {
        const yes = flitz.dialog.ask("Close the window and lose what was typed in {d} of the texts?", .{unsaved}) catch |err| return flitz.app.fail(err);
        if (!yes) return;
    }
    d.window.hide();
    for (d.sides) |side| if (side) |tabs| tabs.group.clear();
}

fn changed(w: *flitz.Widget, data: ?*anyopaque) void {
    const d = Desk.from(data);
    d.show(switch (flitz.TabGroup.fromWidget(w).?.reason) {
        .chosen => "Another one",
        .moved => "Moved one",
        .gave => "Gave one away",
        .received => "Got one",
    }) catch |err| flitz.app.fail(err);
    // A window that has given away all of its texts is not needed, unless it is the first one.
    if (d != desks.items[0] and d.count() == 0) d.window.hide();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer {
        for (desks.items) |d| {
            d.window.destroy();
            flitz.app.gpa.destroy(d);
        }
        desks.deinit(flitz.app.gpa);
    }
    const first = try Desk.open(2);
    for (0..9) |i| _ = try open(first.sides[i / 6].?, if (i % 2 == 0) "Drag a tab to move it,\nalso to the other side.\n" else "The wheel scrolls the tabs.\n");
    for (first.sides) |side| side.?.setCurrent(side.?.group.children.items[1]);
    try first.show("Drag the tabs, or close them");
    try common.run(first.window);
}
