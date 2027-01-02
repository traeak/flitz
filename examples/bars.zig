// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Bars around a text: a PackedGroup with bars that can be closed, tools that
//! go to a menu if there is no room, a combo box, a bar that tells something
//! and a status bar.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

var status: *flitz.StatusBar = undefined;
var size: *flitz.ComboBox = undefined;
var text: *flitz.Input = undefined;
var telling: *flitz.MessageBar = undefined;
/// What "Clear" has removed.
var removed: []u8 = &.{};

fn clear(_: *flitz.Widget, _: ?*anyopaque) void {
    clearText() catch |err| flitz.app.fail(err);
}

fn clearText() !void {
    if (text.text().len == 0) return telling.tell(.warning, "There is nothing to clear.", .{});
    const new = try flitz.app.gpa.dupe(u8, text.text());
    flitz.app.gpa.free(removed);
    removed = new;
    try text.setText("");
    try telling.open("The text is gone.", .{ .buttons = &.{"&Bring it back"}, .seconds = 10 });
}

fn told(_: *flitz.Widget, _: ?*anyopaque) void {
    if (telling.chosen == null) return;
    text.setText(removed) catch |err| flitz.app.fail(err);
}

fn wrapped(w: *flitz.Widget, _: ?*anyopaque) void {
    text.kind = if (w.flags.state) .word_wrap else .multiline;
    text.widget.relayout();
    text.widget.redraw();
}

fn used(w: *flitz.Widget, _: ?*anyopaque) void {
    showLabel(w) catch |err| flitz.app.fail(err);
}

/// Without the mark for its key, as the status bar shows all characters as they are.
fn showLabel(w: *const flitz.Widget) !void {
    const label = try flitz.label.plain(flitz.app.gpa, w.label, w.flags);
    defer flitz.app.gpa.free(label);
    try status.set(.left, "{s}", .{label});
}

fn sizeChanged(_: *flitz.Widget, _: ?*anyopaque) void {
    const n = std.fmt.parseFloat(f32, size.text()) catch return;
    if (!(4 <= n and n <= 100)) return;
    text.widget.setStyle(.text_size, n) catch |err| return flitz.app.fail(err);
    status.set(.left, "Size {d}{s}", .{ n, if (size.value() == null) ", not in the list" else "" }) catch |err| flitz.app.fail(err);
}

fn toggled(w: *flitz.Widget, _: ?*anyopaque) void {
    const bar: *flitz.BarGroup = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    status.set(.left, "{s} is {s}", .{ w.label, if (bar.is_open) "open" else "closed" }) catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer flitz.app.gpa.free(removed);
    const window: *flitz.Window = try .create(0, 0, "bars");
    defer window.destroy();
    const work: *flitz.PackedGroup = try .create(&window.group, .{});

    const menu: *flitz.Menu = try .create(.bar, &work.group, .{}, "");
    menu.group.widget.tooltip = "Tapping alt opens it, too";
    (try menu.add("&File/&Quit", null, null)).tooltip = "Does nothing here";
    (try menu.add("&Edit/&Copy", null, null)).tooltip = "Copies nothing";
    (try menu.add("&Edit/&More/&Paste", null, null)).tooltip = "In a submenu";

    const files: *flitz.BarGroup = try .create(&work.group, .{}, "File bar");
    var cells: [3]flitz.layout.Cell = undefined;
    for ([_][]const u8{ "New", "Open", "Save" }, &cells) |label, *cell| cell.* = fixed(try flitz.Button.create(&files.group, .{}, label));
    try files.group.setLayout(row(&(cells ++ .{grow(flitz.layout.space)})), .{ .border = 2, .spacing = 2 });
    files.group.widget.setCallback(toggled, null);

    const more: *flitz.ToolBar = try .create(&work.group, .{});
    for ([_][]const u8{ "Cu&t", "&Copy", "&Paste", "", "Clea&r", "&Wrap", "", "Print", "Send", "Check spelling", "Count words" }) |label| {
        if (label.len == 0) {
            _ = try flitz.Divider.create(&more.group);
            continue;
        }
        const tool: *flitz.Button = try .createHighlight(&more.group, .{}, label);
        tool.widget.setCallback(used, null);
        if (std.mem.eql(u8, label, "Clea&r")) tool.widget.setCallback(clear, null);
        if (std.mem.eql(u8, label, "&Wrap")) {
            tool.widget.type = .toggle;
            _ = tool.widget.setState(true);
            tool.widget.setCallback(wrapped, null);
        }
    }
    telling = try .create(&work.group, .{});
    telling.group.widget.setCallback(told, null);

    const font: *flitz.BarGroup = try .create(&work.group, .{}, "Font bar");
    size = try .create(&font.group, .{}, "&Size:");
    size.input.columns = 5;
    for ([_][]const u8{ "8", "10", "12", "14", "18", "24", "36" }) |n| try size.add(n);
    try size.setText("12");
    size.group.widget.when = .{ .changed = true };
    size.group.widget.setCallback(sizeChanged, null);
    try font.group.setLayout(row(&.{ fixed(size), grow(flitz.layout.space) }), .{ .border = 2 });
    font.group.widget.setCallback(toggled, null);

    const tools: *flitz.BarGroup = try .create(&work.group, .{}, "Tools");
    for ([_][]const u8{ "@8>", "@2>", "@+" }, &cells) |label, *cell| cell.* = fixed(try flitz.Button.create(&tools.group, .{}, label));
    try work.pack(.left, tools);
    try tools.group.setLayout(column(&(cells ++ .{grow(flitz.layout.space)})), .{ .border = 2, .spacing = 2 });
    tools.group.widget.setCallback(toggled, null);

    status = try .create(&work.group, .{});
    status.setBox(.right, &flitz.boxes.thin_down.symbol);
    try status.set(.left, "Ready", .{});
    try status.set(.center, "50% & more", .{});
    try status.set(.right, "Line {d}", .{1});

    text = try .create(&work.group, .{}, "");
    text.kind = .word_wrap;
    text.rows = 12;
    text.columns = 50;
    try text.setText("The small strips at the beginning of the bars close them.");
    try work.fill(text);

    try window.group.setLayout(column(&.{grow(work)}), .{ .border = 0 });
    try common.run(window);
}
