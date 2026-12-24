// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A calendar, and fields for dates and a time. The first field cannot be after the second one, and the calendar shows the
//! first.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const Date = flitz.Date;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const Trip = struct {
    calendar: *flitz.Calendar,
    from: *flitz.DateInput,
    to: *flitz.DateInput,
    nights: *flitz.Input,

    fn changed(w: *flitz.Widget, data: ?*anyopaque) void {
        const t: *Trip = @ptrCast(@alignCast(data.?));
        t.update(w) catch |err| app.fail(err);
    }

    fn update(t: *Trip, w: *flitz.Widget) !void {
        if (w == &t.calendar.widget) try t.from.setValue(t.calendar.date) else t.calendar.setDate(t.from.value());
        t.from.limits.maximum = t.to.value();
        t.calendar.limits.maximum = t.to.value();
        t.to.limits.minimum = t.from.value();
        t.calendar.widget.redraw();
        const start = t.from.value() orelse return t.nights.setText("");
        const end = t.to.value() orelse return t.nights.setText("");
        var buffer: [30]u8 = undefined;
        try t.nights.setText(std.fmt.bufPrint(&buffer, "{d}", .{end.number() - start.number()}) catch unreachable);
    }

    fn weeks(w: *flitz.Widget, data: ?*anyopaque) void {
        const t: *Trip = @ptrCast(@alignCast(data.?));
        t.calendar.shows_weeks = w.flags.state;
        w.parent.?.widget.relayout();
        t.calendar.widget.redraw();
    }
};

fn formatChanged(w: *flitz.Widget, data: ?*anyopaque) void {
    const t: *Trip = @ptrCast(@alignCast(data.?));
    const m: *flitz.Menu = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    // They have to be read with the old one.
    const dates = [_]?Date{ t.from.value(), t.to.value() };
    Date.format = std.enums.values(Date.Format)[m.value() orelse 0];
    for ([_]*flitz.DateInput{ t.from, t.to }, dates) |input, date| input.setValue(date) catch |err| app.fail(err);
}

fn hoursChanged(w: *flitz.Widget, data: ?*anyopaque) void {
    const t: *flitz.TimeInput = @ptrCast(@alignCast(data.?));
    // It reads both.
    const time = t.value();
    flitz.Time.format = if (w.flags.state) .hours_12 else .hours_24;
    t.setValue(time) catch |err| app.fail(err);
    w.parent.?.widget.relayout();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "dates");
    defer window.destroy();
    const g = &window.group;
    var trip: Trip = .{
        .calendar = try .create(g, .{}, ""),
        .from = try .create(g, .{}, "&From:"),
        .to = try .create(g, .{}, "&To:"),
        .nights = try .createOutput(g, .{}, "Nights:"),
    };
    // Always the same picture.
    const today = if (common.isPicture()) Date.init(2026, 12, 24).? else Date.today();
    trip.calendar.today = today;
    trip.nights.columns = 6;
    const weeks: *flitz.Button = try .createCheck(g, .{}, "&Weeks");
    weeks.widget.setCallback(Trip.weeks, &trip);
    const format: *flitz.Menu = try .create(.choice, g, .{}, "F&ormat:");
    for ([_][]const u8{ "2026-12-24", "24.12.2026", "12/24/2026" }) |name| _ = try format.add(name, null, null);
    format.setValue(0);
    format.widget().setCallback(formatChanged, &trip);

    const leave: *flitz.TimeInput = try .create(g, .{}, "&Leave at:");
    leave.minutes = 15;
    try leave.setValue(.init(9, 30, 0));
    const halves: *flitz.Button = try .createCheck(g, .{}, "&am and pm");
    halves.widget.setCallback(hoursChanged, leave);

    try trip.from.setValue(today);
    try trip.to.setValue(today.addDays(7));
    for ([_]*flitz.Widget{ &trip.calendar.widget, &trip.from.group.widget, &trip.to.group.widget }) |w| w.setCallback(Trip.changed, &trip);
    try trip.update(&trip.from.group.widget);
    try g.setLayout(row(&.{
        grow(trip.calendar),
        fixed(column(&.{ fixed(trip.from), fixed(trip.to), fixed(trip.nights), fixed(leave), fixed(format), fixed(weeks), fixed(halves), grow(space) })),
    }), .{});
    try common.run(window);
}
