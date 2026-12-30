// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Dials, wheels, a clock, more kinds of buttons, and pages.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

var dials: [3]*flitz.Dial = undefined;
var wheel: *flitz.ThumbWheel = undefined;
var slider: *flitz.ValueSlider = undefined;
var shown: *flitz.ValueOutput = undefined;
var pages: *flitz.WizardGroup = undefined;
var steps: *flitz.StepBar = undefined;
var back: *flitz.Button = undefined;
var forward: *flitz.Button = undefined;

fn show(value: f64) void {
    for (dials) |d| d.setValue(value);
    wheel.setValue(value);
    slider.setValue(value) catch |err| flitz.app.fail(err);
    shown.setValue(value);
}
fn turned(w: *flitz.Widget, _: ?*anyopaque) void {
    show(@as(*flitz.Dial, @alignCast(@fieldParentPtr("widget", w))).value());
}
fn rolled(_: *flitz.Widget, _: ?*anyopaque) void {
    show(wheel.value());
}
fn slid(_: *flitz.Widget, _: ?*anyopaque) void {
    show(slider.value());
}
fn more(_: *flitz.Widget, _: ?*anyopaque) void {
    show(@min(100, shown.value() + 1));
}
fn light(w: *flitz.Widget, _: ?*anyopaque) void {
    for (dials) |d| if (w.flags.state) d.widget.activate() else d.widget.deactivate();
}
fn look(w: *flitz.Widget, _: ?*anyopaque) void {
    const m: *flitz.Menu = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    const color: flitz.Color = ([_]flitz.Color{ .gray60, .red, .windows_blue })[m.value() orelse 0];
    for (dials) |d| {
        d.widget.setStyle(.selection_color, color) catch |err| flitz.app.fail(err);
        d.widget.redraw();
    }
}

fn step(_: *flitz.Widget, data: ?*anyopaque) void {
    if (data == null) pages.next() else pages.previous();
    steps.setValue(pages.value().?);
    pageChanged();
}
fn goTo(_: *flitz.Widget, _: ?*anyopaque) void {
    pages.setCurrent(pages.group.children.items[steps.value]);
    pageChanged();
}
fn pageChanged() void {
    const i = pages.value().?;
    if (0 < i) back.widget.activate() else back.widget.deactivate();
    if (i + 1 < pages.group.children.items.len) forward.widget.activate() else forward.widget.deactivate();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "dials");
    defer window.destroy();
    const g = &window.group;

    for (&dials, [_]flitz.Dial.Look{ .knob, .line, .fill }) |*d, kind| {
        d.* = try .create(kind, g, .{}, @tagName(kind));
        d.*.setRange(0, 100, 1);
        d.*.widget.setCallback(turned, null);
    }
    const clock: *flitz.Clock = try .create(g, .{}, "");
    // Always the same picture.
    const args = try process.minimal.args.toSlice(process.arena.allocator());
    for (args) |arg| if (std.mem.eql(u8, arg, "--png")) clock.setTime(.{ .hour = 10, .minute = 8, .second = 42 });

    wheel = try .create(.horizontal, g, .{}, "");
    wheel.setRange(0, 100, 0.5);
    wheel.widget.setCallback(rolled, null);
    const upright: *flitz.ThumbWheel = try .create(.vertical, g, .{}, "");
    upright.setRange(-std.math.inf(f64), std.math.inf(f64), 1);
    slider = try .create(.horizontal, g, .{}, "&Value:");
    try slider.setRange(0, 100, 0.5);
    slider.group.widget.setCallback(slid, null);
    shown = try .create(g, .{}, "Shown:");
    shown.setRange(0, 100, 0.5);

    const on: *flitz.Button = try .createLight(g, .{}, "&Active");
    _ = on.widget.setState(true);
    on.widget.setCallback(light, null);
    const flat: *flitz.Button = try .createHighlight(g, .{}, "&Flat");
    const again: *flitz.Button = try .createRepeat(g, .{}, "&More");
    again.widget.setCallback(more, null);
    const colors: *flitz.Menu = try .create(.cycle, g, .{}, "&Color:");
    for ([_][]const u8{ "Gray", "Red", "Blue" }) |name| _ = try colors.add(name, null, null);
    colors.widget().setCallback(look, null);

    pages = try .create(g, .{});
    try pages.group.widget.setStyle(.box, &flitz.boxes.engraved.symbol);
    for ([_][]const u8{ "This is the first page.", "The second one\nhas two lines.", "And this is the last." }) |text| {
        const page: *flitz.Group = try .create(&pages.group, .{}, "");
        try page.setLayout(column(&.{grow(try flitz.Widget.createLabel(page, text))}), .{ .border = 8 });
    }
    steps = try .create(.horizontal, g, .{});
    try steps.setSteps(&.{ "First", "Second", "Last" });
    steps.widget.setCallback(goTo, null);
    back = try .create(g, .{}, "&Back");
    back.widget.setCallback(step, @constCast(&{}));
    back.widget.deactivate();
    forward = try .create(g, .{}, "&Next");
    forward.widget.setCallback(step, null);

    show(30);
    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(dials[0]), fixed(dials[1]), fixed(dials[2]), fixed(clock), fixed(upright), grow(space) })),
        fixed(wheel),
        fixed(slider),
        fixed(row(&.{ fixed(shown), fixed(on), fixed(again), fixed(flat), fixed(colors), grow(space) })),
        fixed(steps),
        grow(pages),
        fixed(row(&.{ grow(space), fixed(back), fixed(forward) })),
    }), .{});
    try common.run(window);
}
