// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lets every example save a picture of its window instead of opening it:
//!   zig build run-hello -- --png hello.png
//! With --rtl before that its widgets go from right to left.
//! In all of them ctrl with plus, minus and 0 makes everything larger and smaller.

const std = @import("std");
const flitz = @import("flitz");

var headless: flitz.Headless = undefined;
var picture: ?[]const u8 = null;

pub fn init(process: std.process.Init) !void {
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    const right_to_left = for (args) |arg| {
        if (std.mem.eql(u8, arg, "--rtl")) break true;
    } else false;
    if (3 <= args.len and std.mem.eql(u8, args[args.len - 2], "--png")) {
        picture = args[args.len - 1];
        headless = .init(process.gpa, process.io);
        return flitz.init(process.gpa, process.io, .{ .backend = headless.backend(), .right_to_left = right_to_left });
    }
    return flitz.init(process.gpa, process.io, .{ .right_to_left = right_to_left, .scale_keys = .everything });
}

/// The room for some lines in the text font of a widget, the widest of which is like this one. For widgets that draw
/// their text themselves; the others know it already.
pub fn textRoom(w: *const flitz.Widget, widest: []const u8, lines: i32) !flitz.Widget.Size {
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const m = try flitz.app.fonts.metrics(font, size);
    return .{
        .w = @intFromFloat(@ceil(try flitz.app.fonts.width(font, size, widest))),
        .h = lines * @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))),
    };
}

pub fn isPicture() bool {
    return picture != null;
}

pub fn run(window: *flitz.Window) !void {
    try window.show();
    const path = picture orelse return flitz.run();
    try flitz.app.check();
    const bytes = try flitz.png.encode(flitz.app.gpa, &window.surface);
    defer flitz.app.gpa.free(bytes);
    try std.Io.Dir.cwd().writeFile(flitz.app.io, .{ .sub_path = path, .data = bytes });
}
