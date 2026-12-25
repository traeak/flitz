// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Every kind of button and box. Like test/button.cxx, but without images.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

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
    const window: *flitz.Window = try .create(0, 0, "button");
    defer window.destroy();
    const g = &window.group;

    const click: *flitz.Button = try .create(g, .{}, "&Click me");
    click.widget.setCallback(count, null);
    const toggle: *flitz.Button = try .create(g, .{}, "&Toggle");
    toggle.widget.type = .toggle;
    try toggle.widget.setStyle(.selection_color, .yellow);
    _ = toggle.widget.setState(true);
    const quit: *flitz.Button = try .create(g, .{}, "E&xit @->");
    quit.widget.setCallback(exit, null);

    const radios: *flitz.Group = try .create(g, .{}, "");
    var radio: [3]*flitz.Button = undefined;
    for ([_][]const u8{ "One", "Two", "Three (off)" }, &radio, 0..) |label, *b, i| {
        b.* = try .create(radios, .{}, label);
        b.*.widget.type = .radio;
        if (i == 0) _ = b.*.widget.setState(true);
        if (i == 2) b.*.widget.deactivate();
    }
    // The first one gets a longer text later, and the others are as wide.
    click.widget.wanted.w = (try flitz.label.measureWith(click.widget.style.get(.label_font), click.widget.style.get(.label_size), "Clicked 1000", 0, .{})).w + 4 * flitz.Widget.padding;
    try flitz.layout.sameWidth(&.{ &click.widget, &toggle.widget, &quit.widget, &radio[0].widget, &radio[1].widget, &radio[2].widget });
    try radios.setLayout(row(&.{ grow(radio[0]), grow(radio[1]), grow(radio[2]) }), .{ .border = 0, .spacing = 20 });

    const boxes = [_]struct { []const u8, *const flitz.Symbol }{
        .{ "up", &flitz.boxes.up.symbol },                           .{ "down", &flitz.boxes.down.symbol },
        .{ "thin_up", &flitz.boxes.thin_up.symbol },                 .{ "engraved", &flitz.boxes.engraved.symbol },
        .{ "embossed", &flitz.boxes.embossed.symbol },               .{ "border", &flitz.boxes.border.symbol },
        .{ "round_up", &flitz.boxes.round_up.symbol },               .{ "plastic_up", &flitz.boxes.plastic_up.symbol },
        .{ "shadow", &flitz.boxes.shadow.symbol },                   .{ "rounded", &flitz.boxes.rounded.symbol },
        .{ "rounded_\nshadow", &flitz.boxes.rounded_shadow.symbol }, .{ "rounded_flat", &flitz.boxes.rounded_flat.symbol },
        .{ "diamond_up", &flitz.boxes.diamond_up.symbol },           .{ "diamond_down", &flitz.boxes.diamond_down.symbol },
    };
    var samples: [boxes.len]*flitz.Button = undefined;
    var widest: i32 = 0;
    for (boxes, &samples) |box, *b| {
        b.* = try .create(g, .{}, box[0]);
        try b.*.widget.setStyle(.button_box, box[1]);
        if (box[1] == &flitz.boxes.rounded_flat.symbol) try b.*.widget.setStyle(.color, .gray90);
        widest = @max(widest, (try b.*.widget.measureLabel()).w);
    }
    // All the same, with room for the corners: half as much again as the widest text, and four lines.
    const style = click.widget.style;
    const m = try flitz.app.fonts.metrics(style.get(.label_font), style.get(.label_size));
    for (samples) |b| b.widget.wanted = .{ .w = @divTrunc(3 * widest, 2), .h = @intFromFloat(@ceil(4 * (m.ascent + m.descent))) };

    var rows: [4]flitz.layout.Cell = undefined;
    var cells: [4][4]flitz.layout.Cell = @splat(@splat(grow(flitz.layout.space)));
    for (samples, 0..) |b, i| cells[i / 4][i % 4] = grow(b);
    // What has no box yet is as wide as one.
    for (cells[3][2..]) |*cell| cell.* = grow(flitz.layout.gap(@divTrunc(3 * widest, 2), 0));
    for (&rows, &cells) |*r, *c| r.* = grow(row(c));
    try g.setLayout(column(&.{
        fixed(row(&.{ grow(click), grow(toggle), grow(quit) })),
        fixed(radios),
        grow(column(&rows)),
    }), .{ .border = 20, .spacing = 20 });
    try common.run(window);
}
