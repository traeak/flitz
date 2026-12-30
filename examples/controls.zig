// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Buttons with marks, sliders, numbers and scrolling.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var slider: *flitz.Slider = undefined;
var number: *flitz.ValueInput = undefined;
var bar: *flitz.ProgressBar = undefined;
var level: *flitz.ProgressBar = undefined;
var range: *flitz.RangeSlider = undefined;
var range_text: *flitz.Input = undefined;

/// Keeps all that show the value the same.
fn show(value: f64) void {
    slider.setValue(value);
    number.setValue(value) catch {};
    bar.setValue(value);
    level.setValue(value);
}
fn slid(_: *flitz.Widget, _: ?*anyopaque) void {
    show(slider.value());
}
fn typed(_: *flitz.Widget, _: ?*anyopaque) void {
    show(number.value());
}
fn ranged(_: *flitz.Widget, _: ?*anyopaque) void {
    var text: [40]u8 = undefined;
    range_text.setText(std.fmt.bufPrint(&text, "{d} to {d}", .{ range.low(), range.high() }) catch unreachable) catch |err| flitz.app.fail(err);
}
fn colored(_: *flitz.Widget, data: ?*anyopaque) void {
    const field: *flitz.ColorInput = @ptrCast(@alignCast(data.?));
    const color = field.value() orelse return;
    for ([_]*flitz.ProgressBar{ bar, level }) |b| b.widget.setStyle(.selection_color, color) catch |err| flitz.app.fail(err);
}
fn percent(w: *flitz.Widget, _: ?*anyopaque) void {
    bar.shows_percent = w.flags.state;
    bar.widget.redraw();
}
fn quit(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.hide();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "controls");
    defer window.destroy();
    const g = &window.group;

    const check: *flitz.Button = try .createCheck(g, .{}, "Show the &percentage");
    _ = check.widget.setState(true);
    check.widget.setCallback(percent, null);
    const off: *flitz.Button = try .createCheck(g, .{}, "Not available");
    off.widget.deactivate();
    const small: *flitz.Button = try .createRadio(g, .{}, "&Small");
    const medium: *flitz.Button = try .createRadio(g, .{}, "&Medium");
    const large: *flitz.Button = try .createRadio(g, .{}, "&Large");
    medium.widget.setOnly();

    slider = try .create(.horizontal, g, .{}, "");
    slider.setRange(0, 100, 1);
    slider.ticks = .{ .below = true };
    slider.widget.setCallback(slid, null);
    const logarithmic: *flitz.Slider = try .create(.horizontal, g, .{}, "");
    logarithmic.setRange(1, 1000, 0.1);
    logarithmic.logarithmic = true;
    logarithmic.ticks = .{ .above = true, .below = true };
    logarithmic.setValue(30);
    const fill: *flitz.Slider = try .create(.vertical, g, .{}, "");
    fill.knob = 0;
    try fill.widget.setStyle(.box, &flitz.boxes.down.symbol);
    try fill.widget.setStyle(.selection_color, .windows_blue);
    fill.setValue(0.6);
    const upright: *flitz.Slider = try .create(.vertical, g, .{}, "");
    upright.setRange(-5, 5, 0.5);
    upright.ticks = .{ .below = true };
    upright.widget.wanted.w = 32;

    number = try .create(g, .{}, "Value:");
    try number.setRange(0, 100, 1);
    number.group.widget.setCallback(typed, null);
    const scale: *flitz.ValueInput = try .create(g, .{}, "Scale:");
    try scale.setRange(0, 10, 0.25);
    try scale.setValue(1.5);
    bar = try .create(.horizontal, g, .{}, "Done:");
    level = try .create(.vertical, g, .{}, "");
    level.shows_percent = false;
    level.widget.wanted.w = 20;

    range = try .create(.horizontal, g, .{}, "");
    range.setRange(0, 200, 5);
    range.setValues(40, 120);
    range.slider.ticks = .{ .below = true };
    range.widget().setCallback(ranged, null);
    range_text = try .createOutput(g, .{}, "Price:");
    range_text.columns = 10;
    ranged(range.widget(), null);
    const color: *flitz.ColorInput = try .create(g, .{}, "&Color:");
    try color.setValue(bar.widget.style.get(.selection_color));
    color.group.widget.setCallback(colored, color);

    const stars: *flitz.Rating = try .create(g, .{}, "&Rating:");
    stars.step = 0.5;
    stars.setValue(3.5);
    stars.widget.tooltip = "Half stars count, too";
    const average: *flitz.Rating = try .create(g, .{}, "On average:");
    average.read_only = true;
    average.setValue(4.3);

    const scroll: *flitz.ScrollGroup = try .create(g, .{}, "");
    scroll.area.horizontal = .never;
    try scroll.group.widget.setStyle(.box, &flitz.boxes.down.symbol);
    try scroll.group.widget.setStyle(.color, .gray75);
    var cells: [30]flitz.layout.Cell = undefined;
    for (&cells, 0..) |*cell, i| {
        var text: [40]u8 = undefined;
        const b: *flitz.Button = try .createCheck(scroll.content, .{}, "");
        try b.widget.copyLabel(try std.fmt.bufPrint(&text, "Choice number {d}", .{i + 1}));
        cell.* = fixed(b);
    }
    try scroll.content.setLayout(column(&cells), .{ .spacing = 0 });

    const ok: *flitz.Button = try .createReturn(g, .{}, "OK");
    ok.widget.setCallback(quit, null);
    const cancel: *flitz.Button = try .create(g, .{}, "Cancel");
    cancel.widget.setCallback(quit, null);

    show(40);
    try g.setLayout(column(&.{
        grow(row(&.{
            fixed(column(&.{ fixed(check), fixed(off), fixed(small), fixed(medium), fixed(large), grow(space) })),
            fixed(level),
            fixed(fill),
            fixed(upright),
            grow(scroll),
        })),
        fixed(slider),
        fixed(logarithmic),
        fixed(row(&.{ grow(number), grow(scale) })),
        fixed(row(&.{ fixed(range_text), grow(range) })),
        fixed(row(&.{ grow(bar), fixed(color) })),
        fixed(row(&.{ fixed(stars), fixed(average), grow(space), fixed(ok), fixed(cancel) })),
    }), .{});
    try common.run(window);
}
