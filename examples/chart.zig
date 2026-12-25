// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A chart, and a list of its properties. The edge between their names and values can be dragged. Put the mouse on the chart, or use
//! the arrow keys there, for the numbers. With another size of the text everything in it changes its size.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const months = [_][]const u8{ "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" };
/// Made up, in millimeters.
const rain = [_]struct { []const u8, [12]f64 }{
    .{ "North", .{ 82, 61, 58, 44, 51, 66, 79, 85, 73, 90, 95, 88 } },
    .{ "Coast", .{ 120, 98, 90, 71, 60, 48, 35, 41, 77, 118, 133, 129 } },
    .{ "Hills", .{ 45, 40, 52, 63, 88, 104, 112, 96, 70, 55, 49, 47 } },
};

const Settings = struct {
    chart: *flitz.Chart,
    kind: *flitz.Menu,
    size: *flitz.ValueInput,
    from_zero: *flitz.Button,
    units: *flitz.Button,
    colors: [rain.len]*flitz.ColorInput = undefined,

    fn changed(_: *flitz.Widget, data: ?*anyopaque) void {
        const s: *Settings = @ptrCast(@alignCast(data.?));
        s.apply() catch |err| flitz.app.fail(err);
    }

    fn apply(s: *Settings) !void {
        const c = s.chart;
        try c.widget.setStyle(.text_size, @floatCast(std.math.clamp(s.size.value(), 6, 40)));
        c.minimum = if (s.from_zero.widget.flags.state) 0 else null;
        c.format = if (s.units.widget.flags.state) millimeters else null;
        for (s.colors, c.series.items) |field, *series| if (field.value()) |color| {
            series.color = color;
        };
        c.setKind(@fromBackingInt(@intCast(s.kind.value() orelse 0)));
        // It wants another size now.
        const window = c.widget.topWindow().?;
        const least = try window.widget().measure();
        const r = window.widget().rect;
        window.widget().resize(.init(r.x, r.y, @max(r.w, least.w), @max(r.h, least.h)));
    }

    fn millimeters(v: f64, buffer: *flitz.Valuator.Buffer) []const u8 {
        return std.fmt.bufPrint(buffer, "{d} mm", .{v}) catch unreachable;
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "chart");
    defer window.destroy();
    const g = &window.group;
    const chart: *flitz.Chart = try .create(g, .{}, "Rain in a year");
    try chart.setNames(&months);
    for (rain) |r| _ = try chart.addSeries(r[0], &r[1]);

    const list: *flitz.PropertyList = try .create(g, .{});
    const inside = &list.group;
    _ = try list.addHeading("Chart");
    var settings: Settings = .{
        .chart = chart,
        .kind = try .create(.choice, inside, .{}, ""),
        .size = undefined,
        .from_zero = undefined,
        .units = undefined,
    };
    _ = try list.add("&Kind", settings.kind);
    for ([_][]const u8{ "Bars", "Stacked bars", "Lines" }) |name| _ = try settings.kind.add(name, null, null);
    settings.kind.setValue(0);
    settings.from_zero = try .createCheck(inside, .{}, "");
    _ = try list.add("From &zero", settings.from_zero);

    _ = try list.addHeading("Text");
    settings.size = try .create(inside, .{}, "");
    try settings.size.setRange(6, 40, 1);
    try settings.size.setValue(12);
    _ = try list.add("&Size", settings.size);
    settings.units = try .createCheck(inside, .{}, "");
    _ = try list.add("With &units", settings.units);

    _ = try list.addHeading("Colors");
    for (rain, &settings.colors, 0..) |r, *field, i| {
        field.* = try .create(inside, .{}, "");
        try field.*.setValue(chart.colorOf(i));
        _ = try list.add(r[0], field.*);
        field.*.group.widget.setCallback(Settings.changed, &settings);
    }
    settings.kind.widget().setCallback(Settings.changed, &settings);
    settings.size.group.widget.setCallback(Settings.changed, &settings);
    for ([_]*flitz.Button{ settings.from_zero, settings.units }) |b| b.widget.setCallback(Settings.changed, &settings);

    try g.setLayout(row(&.{ grow(chart), fixed(list) }), .{});
    if (common.isPicture()) chart.current = 4;
    try common.run(window);
}
