// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field that suggests what to type, another one that asks a function, and a
//! bar for work of which nobody knows how long it takes.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const cities = [_][]const u8{
    "Amsterdam", "Athens",   "Barcelona", "Bergen",  "Berlin",    "Bern",      "Brussels", "Budapest", "Copenhagen", "Dublin",
    "Hamburg",   "Helsinki", "Istanbul",  "Lisbon",  "Ljubljana", "London",    "Lyon",     "Madrid",   "Milan",      "Munich",
    "Naples",    "Oslo",     "Paris",     "Porto",   "Prague",    "Reykjavik", "Riga",     "Rome",     "Sofia",      "Stockholm",
    "Tallinn",   "Valencia", "Vienna",    "Vilnius", "Warsaw",    "Zagreb",    "Zurich",
};

/// Completes the part after the @.
fn findMail(s: *flitz.Suggestions, typed: []const u8, _: ?*anyopaque) flitz.Widget.Error!void {
    const at = std.mem.findScalar(u8, typed, '@') orelse return;
    var buffer: [200]u8 = undefined;
    for ([_][]const u8{ "example.com", "example.net", "example.org" }) |host| {
        if (!std.mem.startsWith(u8, host, typed[at + 1 ..])) continue;
        try s.add(std.fmt.bufPrint(&buffer, "{s}@{s}", .{ typed[0..at], host }) catch return);
    }
}

fn work(w: *flitz.Widget, data: ?*anyopaque) void {
    const bar: *flitz.ProgressBar = @ptrCast(@alignCast(data.?));
    bar.setBusy(w.flags.state);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "suggest");
    defer window.destroy();
    const g = &window.group;

    const city: *flitz.Input = try .create(g, .{}, "&City:");
    _ = try flitz.Suggestions.create(city, &cities);
    const mail: *flitz.Input = try .create(g, .{}, "&Mail:");
    _ = try flitz.Suggestions.createFrom(mail, findMail, null);
    const bar: *flitz.ProgressBar = try .create(.horizontal, g, .{}, "");
    const busy: *flitz.Button = try .createCheck(g, .{}, "&Working");
    busy.widget.setCallback(work, bar);
    // A picture should always be the same.
    if (!common.isPicture()) busy.click();

    try g.setLayout(column(&.{ fixed(city), fixed(mail), fixed(row(&.{ grow(bar), fixed(busy) })), grow(flitz.layout.space) }), .{ .border = 10 });
    try common.run(window);
}
