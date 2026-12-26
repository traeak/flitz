// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Meters with colored ranges: how loud something is, with a mark at the loudest place, how full a disk is, and how warm it is.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const green: flitz.Color = .rgb(0x00, 0x8a, 0x17);
const yellow: flitz.Color = .rgb(0xe0, 0xa0, 0x00);
const red: flitz.Color = .rgb(0xd0, 0x20, 0x20);

var channels: [2]*flitz.Meter = undefined;
var disk: *flitz.Meter = undefined;
var warmth: *flitz.Meter = undefined;
var loudness: *flitz.Slider = undefined;
var seconds: f64 = 0;

/// Nothing is heard, but it looks like music.
fn play(_: ?*anyopaque) void {
    seconds += 0.05;
    for (channels, 0..) |m, i| {
        const t = seconds + @as(f64, @floatFromInt(i)) * 0.07;
        const beat = std.math.pow(f64, @abs(@cos(t * 4)), 6);
        m.setValue(loudness.value() - 30 + 22 * beat + 6 * @sin(t * 1.3) + 4 * @sin(t * 17));
    }
    flitz.app.repeatTimeout(0.05, .{ .function = play }) catch |err| flitz.app.fail(err);
}

fn decibels(v: f64, buffer: *flitz.Valuator.Buffer) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.0} dB", .{v}) catch "";
}
fn percent(v: f64, buffer: *flitz.Valuator.Buffer) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.0}%", .{v}) catch "";
}
fn degrees(v: f64, buffer: *flitz.Valuator.Buffer) []const u8 {
    return std.fmt.bufPrint(buffer, "{d:.0}\u{b0}", .{v}) catch "";
}

fn fill(w: *flitz.Widget, _: ?*anyopaque) void {
    const s: *flitz.Slider = @alignCast(@fieldParentPtr("widget", w));
    disk.setValue(s.value());
}
fn heat(w: *flitz.Widget, _: ?*anyopaque) void {
    const s: *flitz.Slider = @alignCast(@fieldParentPtr("widget", w));
    warmth.setValue(s.value());
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "meters");
    defer window.destroy();
    const g = &window.group;

    for (&channels, [_][]const u8{ "Left:", "Right:" }) |*m, name| {
        m.* = try .create(.horizontal, g, .{}, name);
        m.*.setRange(-60, 6);
        try m.*.setZones(&.{ .{ .from = -12, .color = yellow }, .{ .from = 0, .color = red } });
        m.*.hold = 1.5;
        m.*.blocks = true;
        m.*.shows_scale = true;
        m.*.format = decibels;
        m.*.setValue(-3);
        m.*.setValue(-14);
    }
    loudness = try .create(.horizontal, g, .{}, "");
    loudness.setRange(-30, 12, 1);
    loudness.widget.tooltip = "How loud it is";

    disk = try .create(.horizontal, g, .{}, "Disk:");
    try disk.setZones(&.{ .{ .from = 80, .color = yellow }, .{ .from = 95, .color = red } });
    disk.shows_scale = true;
    disk.format = percent;
    const filled: *flitz.Slider = try .create(.horizontal, g, .{}, "");
    filled.setRange(0, 100, 1);
    filled.widget.setCallback(fill, null);
    filled.setValue(86);
    disk.setValue(86);

    warmth = try .create(.vertical, g, .{}, "");
    warmth.setRange(-10, 40);
    try warmth.setZones(&.{ .{ .from = -10, .color = .rgb(0x25, 0x7d, 0xe0) }, .{ .from = 5, .color = green }, .{ .from = 28, .color = red } });
    warmth.shows_scale = true;
    warmth.format = degrees;
    const warmer: *flitz.Slider = try .create(.vertical, g, .{}, "");
    warmer.setRange(-10, 40, 1);
    warmer.widget.setCallback(heat, null);
    warmer.setValue(21);
    warmth.setValue(21);

    // As wide as this many numbers, whatever the font is.
    disk.widget.wanted.w = (try common.textRoom(&disk.widget, "0%  10%  20%  30%  40%  50%  60%  70%  80%  90%  100%", 1)).w;
    try g.setLayout(row(&.{
        grow(column(&.{ fixed(channels[0]), fixed(channels[1]), fixed(loudness), grow(flitz.layout.space), fixed(disk), fixed(filled) })),
        fixed(warmth),
        fixed(warmer),
    }), .{ .border = 12 });
    if (!common.isPicture()) try flitz.app.addTimeout(0.05, .{ .function = play });
    try common.run(window);
}
