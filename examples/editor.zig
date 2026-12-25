// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A text editor with colors for Zig, shown twice, with a bar for finding and replacing.
//!   editor FILE

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const sample =
    \\//! Type here. Both sides show the same text.
    \\const std = @import("std");
    \\
    \\/// A comment that is long enough to be broken into several rows if the lines are wrapped, and not if they are not.
    \\pub fn main() !void {
    \\    const text =
    \\        \\A string with several lines
    \\        \\ends here.
    \\    ;
    \\    for (0..10) |i| std.debug.print("{d}: {s}\n", .{ i, text });
    \\}
    \\
;

const styles = [_]flitz.TextDisplay.TextStyle{
    .{ .color = .rgb(0, 110, 0), .font = .courier_italic },
    .{ .color = .rgb(160, 30, 30) },
    .{ .color = .rgb(0, 0, 160), .font = .courier_bold },
    .{ .color = .rgb(130, 0, 130) },
};

/// Zig has nothing that goes on in the next line.
fn color(_: ?*anyopaque, _: u32, line: []const u8, out: []u8) u32 {
    var i: usize = 0;
    while (i < line.len) {
        const start = i;
        const c = line[i];
        var style: u8 = 0;
        if (std.mem.startsWith(u8, line[i..], "//")) {
            i = line.len;
            style = 1;
        } else if (std.mem.startsWith(u8, line[i..], "\\\\")) {
            i = line.len;
            style = 2;
        } else if (c == '"' or c == '\'') {
            i += 1;
            while (i < line.len and line[i] != c) i += if (line[i] == '\\') 2 else 1;
            i = @min(line.len, i + 1);
            style = 2;
        } else if (c == '@' or c == '_' or std.ascii.isAlphanumeric(c)) {
            i += 1;
            while (i < line.len and (line[i] == '_' or std.ascii.isAlphanumeric(line[i]))) i += 1;
            const word = line[start..i];
            if (std.zig.Token.keywords.has(word)) style = 3 else if (c == '@' or std.ascii.isDigit(c)) style = 4;
        } else i += 1;
        @memset(out[start..i], style);
    }
    return 0;
}

var buffer: flitz.TextBuffer = undefined;
var sides: [2]*flitz.TextDisplay = undefined;
var status: *flitz.StatusBar = undefined;
var finding: *flitz.FindBar = undefined;

fn showPlace(w: *flitz.Widget, _: ?*anyopaque) void {
    const d: *flitz.TextDisplay = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    const line = buffer.lineAt(d.cursor);
    status.set(.left, "Line {d}, column {d}", .{ line + 1, d.cursor - buffer.lineStart(line) + 1 }) catch |err| flitz.app.fail(err);
    status.set(.right, "{s}{s}", .{ if (d.overstrike) "OVR " else "", if (buffer.isModified()) "modified" else "" }) catch |err| flitz.app.fail(err);
}

fn wrap(w: *flitz.Widget, _: ?*anyopaque) void {
    for (sides) |d| d.setWrap(w.flags.state, 0);
}

/// In the side that has the cursor, or had it last.
fn open(replaces: bool) void {
    for (sides) |d| if (d.group.widget.isFocused()) finding.setDisplay(d) catch |err| flitz.app.fail(err);
    finding.open(replaces) catch |err| flitz.app.fail(err);
}

fn findText(_: *flitz.Widget, _: ?*anyopaque) void {
    open(false);
}

fn replaceText(_: *flitz.Widget, _: ?*anyopaque) void {
    open(true);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    buffer = .init(flitz.app.gpa);
    defer buffer.deinit();
    const window: *flitz.Window = try .create(0, 0, "editor");
    defer window.destroy();
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) try buffer.load(args[1]) else try buffer.setText(sample);
    buffer.tab_width = 4;

    const tiles: *flitz.TiledGroup = try .create(&window.group, .{});
    for (&sides) |*side| {
        side.* = try .createEditor(&tiles.group, .{}, "");
        try side.*.setBuffer(&buffer);
        side.*.setHighlighter(.{ .function = color }, &styles);
        side.*.cursor_callback = .{ .function = showPlace };
    }
    sides[0].showLineNumbers(true);
    sides[1].columns = 30;
    try tiles.setTiles(row(&.{ grow(sides[0]), fixed(sides[1]) }));

    finding = try .create(&window.group, .{}, sides[0]);
    const find: *flitz.Button = try .create(&window.group, .{}, "Find...");
    try find.widget.addShortcut(.{ .key = .char('f'), .ctrl = true });
    const replace: *flitz.Button = try .create(&window.group, .{}, "Replace...");
    try replace.widget.addShortcut(.{ .key = .char('h'), .ctrl = true });
    find.widget.setCallback(findText, null);
    replace.widget.setCallback(replaceText, null);
    const wraps: *flitz.Button = try .createCheck(&window.group, .{}, "Wra&p lines");
    wraps.widget.setCallback(wrap, null);
    status = try .create(&window.group, .{});
    try window.group.setLayout(column(&.{
        fixed(row(&.{ fixed(find), fixed(replace), fixed(wraps), grow(flitz.layout.space) })),
        grow(tiles),
        fixed(finding),
        fixed(status),
    }), .{ .border = 3, .spacing = 3 });
    if (common.isPicture()) {
        try finding.open(true);
        try finding.field.setText("std");
        _ = try finding.find(.next);
    }
    try common.run(window);
}
