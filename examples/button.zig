// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Every kind of button and box. Like test/button.cxx, but without images.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");

var clicks: u32 = 0;

fn count(w: *flitz.Widget, _: ?*anyopaque) void {
    clicks += 1;
    var buffer: [40]u8 = undefined;
    const text = std.fmt.bufPrint(&buffer, "&Clicked {d}", .{clicks}) catch unreachable;
    w.copyLabel(text) catch {};
}

fn exit(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.hide();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 380, "button");
    defer window.destroy();
    window.group.resizable = .all;
    const g = &window.group;

    const click: *flitz.Button = try .create(g, .init(20, 20, 120, 25), "&Click me");
    click.widget.setCallback(count, null);
    const toggle: *flitz.Button = try .create(g, .init(160, 20, 120, 25), "&Toggle");
    toggle.widget.type = .toggle;
    try toggle.widget.setStyle(.selection_color, .yellow);
    _ = toggle.widget.setState(true);
    const quit: *flitz.Button = try .create(g, .init(300, 20, 120, 25), "E&xit @->");
    quit.widget.setCallback(exit, null);

    const radios: *flitz.Group = try .create(g, .init(20, 60, 400, 25), "");
    for ([_][]const u8{ "One", "Two", "Three (off)" }, 0..) |label, i| {
        const b: *flitz.Button = try .create(radios, .init(@intCast(i * 140), 0, 120, 25), label);
        b.widget.type = .radio;
        if (i == 0) _ = b.widget.setState(true);
        if (i == 2) b.widget.deactivate();
    }

    const boxes = [_]struct { []const u8, *const flitz.Symbol }{
        .{ "up", &flitz.boxes.up.symbol },                           .{ "down", &flitz.boxes.down.symbol },
        .{ "thin_up", &flitz.boxes.thin_up.symbol },                 .{ "engraved", &flitz.boxes.engraved.symbol },
        .{ "embossed", &flitz.boxes.embossed.symbol },               .{ "border", &flitz.boxes.border.symbol },
        .{ "round_up", &flitz.boxes.round_up.symbol },               .{ "plastic_up", &flitz.boxes.plastic_up.symbol },
        .{ "shadow", &flitz.boxes.shadow.symbol },                   .{ "rounded", &flitz.boxes.rounded.symbol },
        .{ "rounded_\nshadow", &flitz.boxes.rounded_shadow.symbol }, .{ "rounded_flat", &flitz.boxes.rounded_flat.symbol },
        .{ "diamond_up", &flitz.boxes.diamond_up.symbol },           .{ "diamond_down", &flitz.boxes.diamond_down.symbol },
    };
    for (boxes, 0..) |box, i| {
        const x: i32 = @intCast(20 + i % 4 * 102);
        const y: i32 = @intCast(110 + i / 4 * 65);
        const b: *flitz.Button = try .create(g, .init(x, y, 94, 50), box[0]);
        try b.widget.setStyle(.button_box, box[1]);
        if (box[1] == &flitz.boxes.rounded_flat.symbol) try b.widget.setStyle(.color, .gray90);
    }
    try common.run(window);
}
