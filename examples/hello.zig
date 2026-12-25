// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The same as test/hello.cxx.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "hello");
    defer window.destroy();
    const box: *flitz.Widget = try .create(&window.group, .{}, "Hello, World!");
    try box.setStyle(.box, &flitz.boxes.up.symbol);
    try box.setStyle(.label_font, .helvetica_bold_italic);
    try box.setStyle(.label_size, 36);
    try box.setStyle(.label_type, .shadow);
    // As much room around the text as the letters are high. The window gets its size from that.
    const m = try flitz.app.fonts.metrics(.helvetica_bold_italic, 36);
    const text = try box.measure();
    const room: i32 = @intFromFloat(@ceil(m.ascent));
    box.wanted = .{ .w = text.w + 2 * room, .h = text.h + 2 * room };
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(box)}), .{ .border = 20 });
    try common.run(window);
}
