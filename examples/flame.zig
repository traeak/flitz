// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows where a program spends its time:
//!   zig build run-flame -- FILE
//! The file has a line for each way through the program, with how often it was there, such as "main;draw;text 120". Tools that
//! "fold" or "collapse" what perf and others have measured write that. Without a file it has a made up one.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const made =
    \\main;load;open 6
    \\main;load;parse;skipSpaces 21
    \\main;load;parse;number 34
    \\main;load;parse;string;allocate 17
    \\main;load;parse;string 12
    \\main;load;parse 9
    \\main;load;sort;compare 38
    \\main;load;sort 14
    \\main;run;wait 11
    \\main;run;handle;layout;measure;textWidth;findGlyph 26
    \\main;run;handle;layout;measure;textWidth 31
    \\main;run;handle;layout;measure 8
    \\main;run;handle;layout 7
    \\main;run;handle;allocate 5
    \\main;run;draw;drawBox;fillRect 47
    \\main;run;draw;drawBox 6
    \\main;run;draw;drawText;textWidth;findGlyph 19
    \\main;run;draw;drawText;textWidth 12
    \\main;run;draw;drawText;drawGlyph;rasterize;fillRect 23
    \\main;run;draw;drawText;drawGlyph;rasterize 58
    \\main;run;draw;drawText;drawGlyph;blend 41
    \\main;run;draw;drawText;drawGlyph 9
    \\main;run;draw;drawText 5
    \\main;run;draw;show 28
    \\main;save;write 13
    \\main;save 3
;

const Node = struct { name: []const u8, size: f64 = 0, own: f64 = 0, parent: usize = 0, inside: std.ArrayList(usize) = .empty };

var gpa: std.mem.Allocator = undefined;
/// The first one is for all.
var nodes: std.ArrayList(Node) = .empty;
var flames: *flitz.FlameGraph = undefined;
var search: *flitz.Input = undefined;
var status: *flitz.Input = undefined;
/// The hint of the last item that was asked for.
var hint: std.ArrayList(u8) = .empty;

fn read(text: []const u8) !void {
    try nodes.append(gpa, .{ .name = "all" });
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const end = std.mem.lastIndexOfScalar(u8, line, ' ') orelse continue;
        const size = std.fmt.parseFloat(f64, line[end + 1 ..]) catch continue;
        var at: usize = 0;
        nodes.items[0].size += size;
        var names = std.mem.tokenizeScalar(u8, line[0..end], ';');
        while (names.next()) |name| {
            at = for (nodes.items[at].inside.items) |i| {
                if (std.mem.eql(u8, nodes.items[i].name, name)) break i;
            } else new: {
                try nodes.append(gpa, .{ .name = name, .parent = at });
                try nodes.items[at].inside.append(gpa, nodes.items.len - 1);
                break :new nodes.items.len - 1;
            };
            nodes.items[at].size += size;
        }
        nodes.items[at].own += size;
    }
}

fn percent(part: f64, all: f64) f64 {
    return if (0 < all) 100 * part / all else 0;
}

fn item(_: *anyopaque, i: usize) error{OutOfMemory}!flitz.FlameGraph.Item {
    const n = nodes.items[i];
    const name = try flitz.Tooltip.quoted(gpa, n.name);
    defer gpa.free(name);
    const all = nodes.items[0].size;
    hint.clearRetainingCapacity();
    try hint.print(gpa, "{s}\n{d:.1} % of all, {d:.1} % by itself", .{ name, percent(n.size, all), percent(n.own, all) });
    return .{ .name = n.name, .size = n.size, .tooltip = hint.items };
}
fn count(_: *anyopaque, i: usize) usize {
    return nodes.items[i].inside.items.len;
}
fn child(_: *anyopaque, i: usize, n: usize) usize {
    return nodes.items[i].inside.items[n];
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
/// All of the way to the selected one, or how much was found.
fn show() !void {
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    const all = nodes.items[0].size;
    if (flames.current) |chosen| {
        const n = nodes.items[chosen];
        try text.print(gpa, "{s}: {d:.1} % of all, {d:.1} % by itself", .{ n.name, percent(n.size, all), percent(n.own, all) });
        if (0 < n.parent) try text.print(gpa, ", {d:.1} % of {s}", .{ percent(n.size, nodes.items[n.parent].size), nodes.items[n.parent].name });
    } else if (0 < search.text().len) {
        try text.print(gpa, "Found: {d:.1} % of all", .{percent(foundIn(0), all)});
    }
    try status.setText(text.items);
}
/// Those inside of a found one are not counted twice.
fn foundIn(i: usize) f64 {
    if (std.ascii.findIgnoreCase(nodes.items[i].name, search.text()) != null) return nodes.items[i].size;
    var sum: f64 = 0;
    for (nodes.items[i].inside.items) |k| sum += foundIn(k);
    return sum;
}
fn searched(w: *flitz.Widget, data: ?*anyopaque) void {
    flames.setSearch(search.text()) catch |err| flitz.app.fail(err);
    flames.select(null);
    changed(w, data);
}
fn turned(w: *flitz.Widget, _: ?*anyopaque) void {
    flames.grows_up = w.flags.state;
    flames.group.widget.relayout();
    flames.group.widget.redraw();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    // All of it is needed until the end.
    gpa = process.arena.allocator();
    const args = try process.minimal.args.toSlice(gpa);
    const has_file = 1 < args.len and !std.mem.startsWith(u8, args[1], "--");
    try read(if (has_file) try std.Io.Dir.cwd().readFileAlloc(process.io, args[1], gpa, .limited(1 << 30)) else made);

    const window: *flitz.Window = try .create(0, 0, "flame");
    defer window.destroy();
    const g = &window.group;
    search = try .create(g, .{}, "");
    const find: *flitz.Label = try .createLeading(g, "&Search:", &search.widget);
    search.widget.when.changed = true;
    search.widget.setCallback(searched, null);
    const up: *flitz.Button = try .createCheck(g, .{}, "&Root at the bottom");
    up.widget.setCallback(turned, null);
    flames = try .create(g, .{}, "");
    try flames.setSource(.{ .context = @ptrCast(&nodes), .vtable = &.{ .item = item, .count = count, .child = child } }, 0);
    const w = &flames.group.widget;
    // The longest way through the example, with room for its names beside each other.
    w.wanted.w = (try common.textRoom(w, "main run draw drawText drawGlyph rasterize fillRect layout measure textWidth findGlyph parse number string allocate compare", 1)).w;
    w.setCallback(changed, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(find), grow(search), fixed(up) })),
        grow(flames),
        fixed(status),
    }), .{ .border = 8 });
    flames.select(flames.source.?.vtable.child(&nodes, 0, 0));
    try show();
    _ = w.takeFocus();
    try common.run(window);
}
