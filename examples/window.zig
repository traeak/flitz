// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What a program can do with its window: an icon, no frame, and the whole screen.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const State = flitz.platform.State;

var window: *flitz.Window = undefined;
var shown: *flitz.Input = undefined;
var last: ?State = null;

const side = 64;
var pixels: [side * side * 4]u8 = undefined;
const icon: flitz.png.Image = .{ .width = side, .height = side, .rgba = &pixels };

/// A blue ring on yellow, clear outside.
fn paintIcon() void {
    for (0..side) |y| for (0..side) |x| {
        const dx = @as(f32, @floatFromInt(x)) - 31.5;
        const dy = @as(f32, @floatFromInt(y)) - 31.5;
        const r = @sqrt(dx * dx + dy * dy);
        const color: [3]u8 = if (14 < r and r < 25) .{ 30, 70, 190 } else .{ 250, 200, 40 };
        const alpha = std.math.clamp(32 - r, 0, 1) * 255;
        pixels[4 * (y * side + x) ..][0..4].* = color ++ .{@as(u8, @intFromFloat(alpha))};
    };
}

fn change(_: *flitz.Widget, data: ?*anyopaque) void {
    const state: *const State = @ptrCast(@alignCast(data.?));
    window.setState(state.*);
}

/// The user can change it, too.
fn showState(_: ?*anyopaque) void {
    if (last == window.state) return;
    last = window.state;
    shown.setText(@tagName(window.state)) catch {};
}

/// Closes the window that the button is in.
fn hideIt(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.hide();
}

var plain: *flitz.Window = undefined;

fn openPlain(_: *flitz.Widget, _: ?*anyopaque) void {
    plain.show() catch |err| flitz.app.fail(err);
}

const states = [_]State{ .normal, .minimized, .maximized, .fullscreen };

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    paintIcon();
    flitz.Window.default_icon = &icon;
    window = try .create(0, 0, "window");
    defer window.destroy();
    const g = &window.group;
    shown = try .createOutput(g, .{}, "This window is:");
    var buttons: [states.len]*flitz.Button = undefined;
    for (&buttons, &states, [_][]const u8{ "&Normal", "M&inimize", "M&aximize", "&Full screen" }) |*b, *state, name| {
        b.* = try .create(g, .{}, name);
        b.*.widget.setCallback(change, @constCast(state));
    }
    const frameless: *flitz.Button = try .create(g, .{}, "One without a f&rame");
    frameless.widget.setCallback(openPlain, null);
    const close: *flitz.Button = try .create(g, .{}, "&Close");
    close.widget.setCallback(hideIt, null);
    try g.setLayout(column(&.{
        fixed(shown),
        grow(row(&.{ grow(buttons[0]), grow(buttons[1]), grow(buttons[2]), grow(buttons[3]) })),
        fixed(row(&.{ grow(frameless), fixed(close) })),
    }), .{});

    plain = try .create(0, 0, "plain");
    defer plain.destroy();
    plain.has_frame = false;
    plain.child_of = window;
    const away: *flitz.Button = try .create(&plain.group, .{}, "Go away");
    away.widget.setCallback(hideIt, null);
    // Without a frame there is nothing else to take hold of, so there is plenty of room around it.
    try plain.group.setLayout(column(&.{fixed(away)}), .{ .border = 20 });

    try flitz.app.addCheck(.{ .function = showState });
    showState(null);
    try common.run(window);
}
