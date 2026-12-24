// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A window whose widgets go from right to left, with a button to change that.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

fn turned(w: *flitz.Widget, _: ?*anyopaque) void {
    flitz.app.setRightToLeft(w.flags.state);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    flitz.app.setRightToLeft(true);
    const window: *flitz.Window = try .create(0, 0, "right to left");
    defer window.destroy();
    const g = &window.group;

    const menu: *flitz.Menu = try .create(.bar, g, .{}, "");
    _ = try menu.add("קובץ/פתח", .{ .key = .char('o'), .ctrl = true }, null);
    _ = try menu.add("קובץ/שמור", .{ .key = .char('s'), .ctrl = true }, null);
    _ = try menu.add("עריכה/העתק", null, null);
    _ = try menu.add("עריכה/עוד/הדבק", null, null);
    _ = try menu.add("Help/About", null, null);

    const direction: *flitz.Button = try .createCheck(g, .{}, "From &right to left");
    _ = direction.widget.setState(true);
    direction.widget.setCallback(turned, null);
    const name: *flitz.Input = try .create(g, .{}, "שם:");
    try name.setText("שלום");
    const number: *flitz.ValueInput = try .create(g, .{}, "العدد:");

    const tabs: *flitz.TabGroup = try .create(g, .{});
    const files: *flitz.Group = try .create(&tabs.group, .{}, "קבצים");
    const list: *flitz.Browser = try .create(files, .{}, "");
    try list.setColumns(&.{ .{ .label = "שם", .width = 160 }, .{ .label = "גודל", .width = 70 }, .{ .label = "Kind", .width = 90 } });
    for ([_][]const u8{ "מסמכים/מכתב\t12\ttext", "מסמכים/תמונה\t340\tpicture", "صورة\t7\tpicture", "readme\t3\ttext" }) |path| _ = try list.add(path);
    _ = try list.setOpen(.init(&.{0}), true);
    try files.setLayout(column(&.{grow(list)}), .{});
    const second: *flitz.Group = try .create(&tabs.group, .{}, "More");
    const slider: *flitz.ValueSlider = try .create(.horizontal, second, .{}, "Size:");
    try second.setLayout(column(&.{ fixed(slider), grow(flitz.layout.space) }), .{});

    const cancel: *flitz.Button = try .create(g, .{}, "ביטול");
    const ok: *flitz.Button = try .createReturn(g, .{}, "אישור");
    try g.setLayout(column(&.{
        fixed(menu),
        fixed(direction),
        fixed(name),
        fixed(number),
        grow(tabs),
        fixed(row(&.{ grow(flitz.layout.space), fixed(cancel), fixed(ok) })),
    }), .{});
    try common.run(window);
}
