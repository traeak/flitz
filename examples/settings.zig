// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Remembers what is in it, how large it is and how often it was opened. With FLTK 2 this is
//! in ~/.fltk/example.org/settings.prefs, and here too.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

fn quit(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.hide();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    var prefs: flitz.Preferences = try .openUser(process.gpa, process.io, "example.org", "settings");
    defer prefs.deinit();
    // A picture should not depend on them.
    if (common.isPicture()) {
        for ([_][]const u8{ "starts", "name", "notes", "loud" }) |name| _ = prefs.root.remove(name);
        _ = prefs.root.removeGroup("window");
    }
    const starts = (prefs.root.get(u32, "starts") orelse 0) +| 1;
    const last = try prefs.root.group("window");

    const window: *flitz.Window = try .create(0, 0, "settings");
    defer window.destroy();
    const g = &window.group;
    const name: *flitz.Input = try .create(g, .{}, "Name:");
    try name.setText(prefs.root.text("name") orelse "");
    const notes: *flitz.TextDisplay = try .createEditor(g, .{}, "");
    notes.columns = 40;
    notes.rows = 5;
    try notes.setText(prefs.root.text("notes") orelse "What is written here comes back.");
    const loud: *flitz.Button = try .createCheck(g, .{}, "&Loud");
    _ = loud.widget.setState(prefs.root.get(bool, "loud") orelse false);
    var buffer: [40]u8 = undefined;
    const count = try flitz.Widget.createLabel(g, try std.fmt.bufPrint(&buffer, "Opened {d} times", .{starts}));
    const close: *flitz.Button = try .create(g, .{}, "&Close");
    close.widget.setCallback(quit, null);
    try g.setLayout(column(&.{
        fixed(name),
        grow(notes),
        fixed(row(&.{ fixed(loud), grow(space), fixed(count), fixed(close) })),
    }), .{});
    if (last.get(i32, "width")) |w| if (last.get(i32, "height")) |h| {
        const least = try window.widget().measure();
        window.widget().resize(.sized(std.math.clamp(w, least.w, 4000), std.math.clamp(h, least.h, 4000)));
    };
    try common.run(window);
    // A picture is no use of it.
    if (common.isPicture()) return;

    try prefs.root.set("starts", starts);
    try prefs.root.setText("name", name.text());
    try prefs.root.setText("notes", notes.text());
    try prefs.root.set("loud", loud.widget.flags.state);
    if (window.state == .normal) {
        try last.set("width", window.widget().rect.w);
        try last.set("height", window.widget().rect.h);
    }
    try prefs.save();
}
