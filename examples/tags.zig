// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for tags that suggests some, two switches for it, and a button that has a menu for the other things it could do.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const words = [_][]const u8{ "animal", "beach", "building", "city", "family", "flower", "forest", "friends", "mountain", "music", "night", "river", "snow", "summer", "travel", "winter" };

var tags: *flitz.TagInput = undefined;
var status: *flitz.Input = undefined;

fn show(comptime format: []const u8, arguments: anytype) void {
    var buffer: [200]u8 = undefined;
    status.setText(std.fmt.bufPrint(&buffer, format, arguments) catch "Many") catch |err| flitz.app.fail(err);
}
fn count(_: *flitz.Widget, _: ?*anyopaque) void {
    show("{d} tags", .{tags.tags.items.len});
}

/// In lower case.
fn isKnown(text: []const u8, _: ?*anyopaque) bool {
    return for (words) |word| {
        if (std.mem.eql(u8, word, text)) break true;
    } else false;
}
fn onlyKnown(w: *flitz.Widget, _: ?*anyopaque) void {
    tags.accepts = if (w.flags.state) .{ .function = isKnown } else null;
}
fn enable(w: *flitz.Widget, _: ?*anyopaque) void {
    if (w.flags.state) tags.group.widget.activate() else tags.group.widget.deactivate();
}

fn save(_: *flitz.Widget, _: ?*anyopaque) void {
    // A button does not take the focus, so something may still be in the field.
    if (!(tags.finish() catch |err| return flitz.app.fail(err))) return show("Unknown: {s}", .{tags.input.text()});
    show("Saved {d} tags", .{tags.tags.items.len});
}
fn saveCopy(_: *flitz.Widget, _: ?*anyopaque) void {
    show("Saved a copy", .{});
}
fn clear(w: *flitz.Widget, data: ?*anyopaque) void {
    tags.clear();
    count(w, data);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "tags");
    defer window.destroy();
    const g = &window.group;

    tags = try .create(g, .{}, "&Tags:");
    _ = try flitz.Suggestions.create(tags.input, &words);
    for ([_][]const u8{ "summer", "beach", "my holidays", "family", "2026" }) |tag| _ = try tags.add(tag);
    tags.group.widget.setCallback(count, null);

    const usable: *flitz.Button = try .createSwitch(g, .{}, "Can be &changed");
    _ = usable.widget.setState(true);
    usable.widget.setCallback(enable, null);
    const known: *flitz.Button = try .createSwitch(g, .{}, "&Only those that are suggested");
    known.widget.setCallback(onlyKnown, null);

    const saving: *flitz.SplitButton = try .create(g, .{}, "&Save");
    saving.group.widget.setCallback(save, null);
    _ = try saving.menu.add("Save a &copy", null, .{ .function = saveCopy });
    _ = try saving.menu.add("&Remove all tags", null, .{ .function = clear });
    status = try .createOutput(g, .{}, "");
    // As wide as the longest text that it is likely to show.
    const shown = &status.widget;
    shown.wanted.w = shown.withPadding(try common.textRoom(shown, "Unknown: a tag of some length", 1), shown.style.get(.box)).w;

    try g.setLayout(column(&.{
        fixed(tags),
        fixed(usable),
        fixed(known),
        grow(space),
        fixed(row(&.{ grow(status), fixed(saving) })),
    }), .{ .border = 10 });
    count(&tags.group.widget, null);
    try common.run(window);
}
