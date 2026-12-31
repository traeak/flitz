// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The window of an editor. Drag the tabs to other places, also to the sides of a panel or out of the window, and the edges between
//! them. The menu opens those that were closed.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const recipe =
    \\# Bread
    \\
    \\Mix the flour with the salt, and put the
    \\yeast into warm water. Knead it for ten
    \\minutes, and let it rest until it is twice
    \\as large.
    \\
    \\Bake it for 45 minutes at 220 degrees.
    \\
;
const notes =
    \\Less salt the next time.
    \\
;

var dock: *flitz.DockGroup = undefined;
var status: *flitz.StatusBar = undefined;
/// The menu items of the panels.
var items: [5]struct { *flitz.Widget, *flitz.Widget } = undefined;
/// Another program would keep it in its Preferences.
var kept: []u8 = &.{};
var at_first: []u8 = &.{};

fn show(what: []const u8, card: ?*flitz.Widget) !void {
    for (items) |item| _ = item[0].setState(dock.isOpen(item[1]));
    try status.set(.left, "{s}{s}", .{ if (card) |w| w.label else "", what });
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show(switch (dock.reason) {
        .chosen => " is in front",
        .moved => " has another place",
        .closed => " is closed, see the menu",
        .resized => "Another size",
    }, dock.current) catch |err| flitz.app.fail(err);
}

fn toggle(w: *flitz.Widget, data: ?*anyopaque) void {
    const card: *flitz.Widget = @ptrCast(@alignCast(data.?));
    (if (w.flags.state) dock.open(card) else dock.close(card)) catch |err| flitz.app.fail(err);
    show(if (w.flags.state) " is open" else " is closed", card) catch |err| flitz.app.fail(err);
}

fn takeOut(_: *flitz.Widget, _: ?*anyopaque) void {
    const card = dock.current orelse return;
    if (card == dock.main) return show(" stays here", card) catch |err| flitz.app.fail(err);
    dock.takeOut(card, null) catch |err| flitz.app.fail(err);
    show(" has a window", card) catch |err| flitz.app.fail(err);
}

fn keep(_: *flitz.Widget, _: ?*anyopaque) void {
    const text = dock.save(flitz.app.gpa) catch |err| return flitz.app.fail(err);
    flitz.app.gpa.free(kept);
    kept = text;
    show("Kept until the end of the program", null) catch |err| flitz.app.fail(err);
}

fn goBack(_: *flitz.Widget, data: ?*anyopaque) void {
    const text: *[]u8 = @ptrCast(@alignCast(data.?));
    const is_one = dock.restore(text.*) catch |err| return flitz.app.fail(err);
    show(if (is_one) "As it was" else "Nothing is kept yet", null) catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer for ([_][]u8{ kept, at_first }) |text| flitz.app.gpa.free(text);
    const window: *flitz.Window = try .create(0, 0, "dock");
    defer window.destroy();
    const menu: *flitz.Menu = try .create(.bar, &window.group, .{}, "");
    dock = try .create(&window.group, .{});
    dock.group.widget.setCallback(changed, null);
    status = try .create(&window.group, .{});

    // All of them are measured in characters and lines, and the panels begin with these sizes.
    var texts: [2]*flitz.TextDisplay = undefined;
    for (&texts, [_][]const u8{ "Bread", "Notes" }, [_][]const u8{ recipe, notes }) |*t, name, text| {
        t.* = try .createEditor(&dock.group, .{}, name);
        t.*.columns = 44;
        t.*.rows = 14;
        try t.*.setText(text);
    }
    const files: *flitz.Browser = try .create(&dock.group, .{}, "Files");
    for ([_][]const u8{ "Recipes/Bread", "Recipes/Pancakes", "Recipes/Soup", "Notes", "Shopping" }) |path| _ = try files.add(path);
    const room = try common.textRoom(&files.group.widget, "Recipes for the winter", 12);
    files.group.widget.wanted = .{ .w = room.w, .h = room.h };
    const about: *flitz.PropertyList = try .create(&dock.group, .{});
    about.group.widget.label = "Properties";
    const minutes: *flitz.ValueInput = try .create(&about.group, .{}, "");
    try minutes.setValue(45);
    _ = try about.add("Minutes", minutes);
    const heat: *flitz.ValueInput = try .create(&about.group, .{}, "");
    try heat.setValue(220);
    _ = try about.add("Degrees", heat);
    const log: *flitz.LogView = try .create(&dock.group, .{}, "Messages");
    log.wanted_columns = 40;
    log.wanted_rows = 5;
    for ([_][]const u8{ "Opened Bread", "Opened Notes", "Two words are not in the dictionary" }) |text| try log.addLine(.{ .text = text });

    const text = &texts[0].group.widget;
    const all = [_]*flitz.Widget{ text, &texts[1].group.widget, &files.group.widget, &about.group.widget, &log.group.widget };
    try dock.add(text, .{ .can_close = false });
    try dock.add(all[1], .{ .near = text, .side = .inside });
    try dock.add(all[2], .{ .side = .before });
    try dock.add(all[3], .{ .side = .after });
    try dock.add(all[4], .{ .near = text, .side = .below });
    dock.main = text;
    at_first = try dock.save(flitz.app.gpa);

    for (&items, all) |*item, card| {
        var path: [40]u8 = undefined;
        const w = try menu.add(try std.fmt.bufPrint(&path, "&View/{s}", .{card.label}), null, .{ .function = toggle });
        w.callback.data = card;
        w.type = .toggle;
        if (card == text) w.deactivate();
        item.* = .{ w, card };
    }
    dock.current = all[4];
    _ = try menu.add("&Arrangement/The last one in a &window", null, .{ .function = takeOut });
    _ = try menu.add("&Arrangement/&Keep this one", null, .{ .function = keep });
    (try menu.add("&Arrangement/&Go back to it", null, .{ .function = goBack })).callback.data = @ptrCast(&kept);
    (try menu.add("&Arrangement/As at the &beginning", null, .{ .function = goBack })).callback.data = @ptrCast(&at_first);
    try window.group.setLayout(column(&.{ fixed(menu), grow(dock), fixed(status) }), .{ .border = 0, .spacing = 0 });
    try show("Drag the tabs", null);
    try common.run(window);
}
