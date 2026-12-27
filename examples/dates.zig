// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A calendar for choosing from one day to another, and a field for the same. There are also fields for one date, which
//! cannot be after the first day of the others, and for a time.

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
    stay: *flitz.DateInput,
    booked: *flitz.DateInput,
    nights: *flitz.Input,

    fn changed(w: *flitz.Widget, data: ?*anyopaque) void {
        const t: *Trip = @ptrCast(@alignCast(data.?));
        t.update(w) catch |err| app.fail(err);
    }

    fn update(t: *Trip, w: *flitz.Widget) !void {
        if (w == &t.calendar.widget) try t.stay.setPeriod(t.calendar.period());
        const period = t.stay.period();
        if (w != &t.calendar.widget) if (period) |p| {
            t.calendar.setPeriod(p.first, p.last);
            t.calendar.showMonth(p.first);
        } else t.calendar.setDate(null);
        t.booked.limits.maximum = if (period) |p| p.first else null;
        var buffer: [30]u8 = undefined;
        try t.nights.setText(if (period) |p| std.fmt.bufPrint(&buffer, "{d}", .{p.days() - 1}) catch unreachable else "");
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
    const stay = t.stay.period();
    const booked = t.booked.value();
    Date.format = std.enums.values(Date.Format)[m.value() orelse 0];
    t.stay.setPeriod(stay) catch |err| app.fail(err);
    t.booked.setValue(booked) catch |err| app.fail(err);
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
        .stay = try .createPeriod(g, .{}, "&Stay:"),
        .booked = try .create(g, .{}, "&Booked on:"),
        .nights = try .createOutput(g, .{}, "Nights:"),
    };
    // Always the same picture.
    const today = if (common.isPicture()) Date.init(2026, 12, 24).? else Date.today();
    trip.calendar.today = today;
    trip.calendar.picks_period = true;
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

    try trip.stay.setPeriod(.init(today, today.addDays(7) orelse today));
    try trip.booked.setValue(today.addDays(-20));
    for ([_]*flitz.Widget{ &trip.calendar.widget, &trip.stay.group.widget }) |w| w.setCallback(Trip.changed, &trip);
    try trip.update(&trip.stay.group.widget);
    try g.setLayout(row(&.{
        grow(trip.calendar),
        fixed(column(&.{ fixed(trip.stay), fixed(trip.nights), fixed(trip.booked), fixed(leave), fixed(format), fixed(weeks), fixed(halves), grow(space) })),
    }), .{});
    try common.run(window);
}
