// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Numbers as bars or lines. All of them share one scale, with round numbers at the side, and there are names for the
//! groups below and for the series above. All sizes follow the font. The mouse and the arrow keys choose a
//! group, whose numbers are shown then.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Valuator = @import("Valuator.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Chart = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };

/// For series that have no color of their own, in this order. The order is what makes neighbors look different to people who
/// see fewer colors. There are no more: what comes after them is gray, as nobody could tell that many apart.
pub var colors: [8]Color = .{
    .rgb(0x25, 0x7d, 0xe0), .rgb(0xf4, 0x72, 0x30), .rgb(0x00, 0xb8, 0x94), .rgb(0xf2, 0xa6, 0x00),
    .rgb(0xee, 0x7f, 0xac), .rgb(0x00, 0x8a, 0x17), .rgb(0x6a, 0x4c, 0xe2), .rgb(0xec, 0x46, 0x47),
};
/// The same on a dark background.
pub var colors_on_dark: [8]Color = .{
    .rgb(0x33, 0x8c, 0xed), .rgb(0xe7, 0x66, 0x24), .rgb(0x00, 0xa8, 0x88), .rgb(0xd2, 0x8e, 0x05),
    .rgb(0xe2, 0x4d, 0x8b), .rgb(0x0a, 0xac, 0x23), .rgb(0x98, 0x87, 0xef), .rgb(0xeb, 0x62, 0x63),
};

pub const Kind = enum {
    /// Beside each other, from zero.
    bars,
    /// On top of each other. Those below zero go down.
    stacked,
    /// The scale need not begin at zero.
    lines,
};

pub const Series = struct {
    /// Shown above the chart if there is more than one series. Both are copies.
    name: []u8,
    /// One for each group. There is a gap for those that are no finite numbers.
    values: []f64,
    /// Null is for one of "colors".
    color: ?Color = null,
};

widget: Widget,
/// Change it with setKind().
kind: Kind = .bars,
/// Change them with addSeries(), setValues() and clear(). Call widget.redraw() after changing a color.
series: std.ArrayList(Series) = .empty,
/// Below the groups. Change them with setNames().
names: []const []const u8 = &.{},
/// The ends of the scale. Null is for round numbers with room for everything. Call widget.relayout() after changing them.
minimum: ?f64 = null,
maximum: ?f64 = null,
/// Writes the numbers, such as "15 km".
format: ?*const fn (f64, *Valuator.Buffer) []const u8 = null,
/// How many lines of text high measure() makes the part with the numbers.
rows: u16 = 10,
/// The group that was chosen, by the mouse as long as it is over it.
current: ?usize = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user clicks on a group, or presses the enter key. "current" is that group.
pub fn create(group: *Group, rect: Rectangle, label: []const u8) Error!*Chart {
    const k = try app.gpa.create(Chart);
    k.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer k.widget.destroy();
    try group.add(&k.widget);
    return k;
}

fn from(w: *Widget) *Chart {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const k = from(w);
    k.freeSeries();
    k.series.deinit(app.gpa);
    freeNames(k.names);
    w.deinit();
    app.gpa.destroy(k);
}

fn freeSeries(k: *Chart) void {
    for (k.series.items) |s| {
        app.gpa.free(s.name);
        app.gpa.free(s.values);
    }
    k.series.clearRetainingCapacity();
}

fn freeNames(names: []const []const u8) void {
    for (names) |name| app.gpa.free(name);
    app.gpa.free(names);
}

pub fn setKind(k: *Chart, kind: Kind) void {
    k.kind = kind;
    k.changed();
}

/// Of the groups, from the first one. They are copied. If there is no room for all of them some are left out.
pub fn setNames(k: *Chart, names: []const []const u8) Error!void {
    const new = try app.gpa.alloc([]const u8, names.len);
    var n: usize = 0;
    errdefer {
        for (new[0..n]) |name| app.gpa.free(name);
        app.gpa.free(new);
    }
    while (n < names.len) : (n += 1) new[n] = try app.gpa.dupe(u8, names[n]);
    freeNames(k.names);
    k.names = new;
    k.changed();
}

/// Tells its number, for setValues().
pub fn addSeries(k: *Chart, name: []const u8, values: []const f64) Error!usize {
    try k.series.ensureUnusedCapacity(app.gpa, 1);
    const own_name = try app.gpa.dupe(u8, name);
    errdefer app.gpa.free(own_name);
    k.series.appendAssumeCapacity(.{ .name = own_name, .values = try app.gpa.dupe(f64, values) });
    k.changed();
    return k.series.items.len - 1;
}

/// The others need not have as many.
pub fn setValues(k: *Chart, series: usize, values: []const f64) Error!void {
    const s = &k.series.items[series];
    if (s.values.len == values.len) {
        @memmove(s.values, values);
    } else {
        const new = try app.gpa.dupe(f64, values);
        app.gpa.free(s.values);
        s.values = new;
    }
    k.changed();
}

/// Removes all series, but not the names of the groups.
pub fn clear(k: *Chart) void {
    k.freeSeries();
    k.changed();
}

fn changed(k: *Chart) void {
    if (k.current) |i| if (k.count() <= i) {
        k.current = null;
    };
    k.widget.relayout();
}

/// How many groups there are.
pub fn count(k: *const Chart) usize {
    var n = k.names.len;
    for (k.series.items) |s| n = @max(n, s.values.len);
    return n;
}

/// What it is drawn with.
pub fn colorOf(k: *const Chart, series: usize) Color {
    return k.series.items[series].color orelse usualColor(k.widget.style, series);
}

/// One of "colors", or gray after the last one, on the background of this style.
pub fn usualColor(style: *const Style, n: usize) Color {
    const back = style.get(.color);
    const s = back.split();
    const is_dark = @as(u32, s.r) * 3 + @as(u32, s.g) * 6 + s.b < 1280;
    if (n < colors.len) return if (is_dark) colors_on_dark[n] else colors[n];
    return back.lerp(style.get(.text_color), 0.45);
}

// The scale

/// Far from where sums become infinite.
const largest = 1e300;

/// Null is a gap.
fn valueAt(s: Series, i: usize) ?f64 {
    if (s.values.len <= i or !std.math.isFinite(s.values[i])) return null;
    return std.math.clamp(s.values[i], -largest, largest);
}

/// Also for Meter.zig.
pub const Scale = struct {
    min: f64,
    max: f64,
    step: f64,

    /// From 0 to 1.
    pub fn part(s: Scale, v: f64) f64 {
        return std.math.clamp((v - s.min) / (s.max - s.min), 0, 1);
    }
    /// Both ends, as multiples of the step. Rounding must not lose one that is at the end.
    pub fn ticks(s: Scale) [2]f64 {
        // Adding 0 makes 0 of -0.
        return .{ @ceil(s.min / s.step - 1e-6) + 0.0, @floor(s.max / s.step + 1e-6) + 0.0 };
    }
};

/// The smallest of 1, 2 and 5 with zeros that is not below this.
pub fn roundStep(least: f64) f64 {
    const size = std.math.pow(f64, 10, @floor(@log10(least)));
    for ([_]f64{ 1, 2, 5 }) |n| if (least <= n * size * (1 + 1e-9)) return n * size;
    return 10 * size;
}

/// With about that many numbers at the side.
fn scale(k: *const Chart, wanted: i32) Scale {
    var lo: f64 = std.math.inf(f64);
    var hi: f64 = -std.math.inf(f64);
    for (0..k.count()) |i| {
        var above: f64 = 0;
        var below: f64 = 0;
        for (k.series.items) |s| if (valueAt(s, i)) |v| {
            if (k.kind == .stacked) {
                if (v < 0) below += v else above += v;
            } else {
                lo = @min(lo, v);
                hi = @max(hi, v);
            }
        };
        if (k.kind == .stacked) {
            lo = @min(lo, below);
            hi = @max(hi, above);
        }
    }
    if (hi < lo) {
        lo = 0;
        hi = 1;
    }
    if (k.kind != .lines) {
        lo = @min(lo, 0);
        hi = @max(hi, 0);
    }
    const minimum = finite(k.minimum);
    const maximum = finite(k.maximum);
    if (minimum) |v| lo = v;
    if (maximum) |v| hi = v;
    // All the same, or so near that the numbers could not tell it.
    const least = @max(@abs(lo), @abs(hi)) * 1e-9;
    if (!(least < hi - lo)) {
        const room = if (lo == 0) 1 else @abs(lo) / 2;
        if (maximum == null or minimum != null) hi = lo + room;
        if (minimum == null) lo = hi - 2 * room;
        if (k.kind != .lines and minimum == null) lo = @min(0, lo + room);
    }
    const step = roundStep((hi - lo) / @as(f64, @floatFromInt(@max(1, wanted))));
    return .{
        .min = if (minimum != null) lo else @floor(lo / step + 1e-6) * step,
        .max = if (maximum != null) hi else @ceil(hi / step - 1e-6) * step,
        .step = step,
    };
}

fn finite(v: ?f64) ?f64 {
    const x = v orelse return null;
    return if (std.math.isFinite(x)) std.math.clamp(x, -largest, largest) else null;
}

fn write(k: *const Chart, v: f64, step: ?f64, buffer: *Valuator.Buffer) []const u8 {
    if (k.format) |f| return f(v, buffer);
    if (step) |s| if (1e-7 <= s and @abs(v) < 1e15) return (Valuator{ .value = v, .step = s }).format(buffer);
    return Valuator.formatShort(v, buffer);
}

// Places. They are worked out as if it began at the left.

/// The font of the widget, measured.
const Text = struct {
    font: @import("fonts.zig").Font,
    size: f32,
    ascent: f32,
    height: i32,
    /// The width of an "n".
    n: f32,

    fn init(w: *const Widget) Error!Text {
        const font = w.style.get(.text_font);
        const size = w.style.get(.text_size);
        const m = try app.fonts.metrics(font, size);
        return .{ .font = font, .size = size, .ascent = m.ascent, .height = up(m.ascent + m.descent), .n = try app.fonts.width(font, size, "n") };
    }
    fn width(t: Text, text: []const u8) Error!f32 {
        return app.fonts.width(t.font, t.size, text);
    }
    fn draw(t: Text, w: *const Widget, c: *Canvas, text: []const u8, x: f32, y: i32) Error!void {
        const left = if (app.right_to_left) float(w.rect.w) - x - try t.width(text) else x;
        c.font = t.font;
        c.size = t.size;
        try c.drawTextLine(text, left, @round(float(y) + t.ascent));
    }
};

fn up(v: f32) i32 {
    return @intFromFloat(@ceil(v));
}
fn float(v: anytype) f32 {
    return @floatFromInt(v);
}

const Plan = struct {
    text: Text,
    inside: Rectangle,
    plot: Rectangle,
    scale: Scale,
    groups: usize,

    /// Of the middle of a group.
    fn center(p: Plan, i: usize) f32 {
        return float(p.plot.x) + (float(i) + 0.5) * p.band();
    }
    fn band(p: Plan) f32 {
        return float(p.plot.w) / float(@max(1, p.groups));
    }
    fn y(p: Plan, v: f64) f32 {
        return float(p.plot.bottom()) - @as(f32, @floatCast(p.scale.part(v))) * float(p.plot.h);
    }
};

fn wantedTicks(height: i32, line: i32) i32 {
    return std.math.clamp(@divTrunc(height, 2 * line), 1, 10);
}

/// Of the numbers at the side.
fn scaleWidth(k: *const Chart, t: Text, s: Scale) Error!i32 {
    var widest: f32 = 0;
    const first, const last = s.ticks();
    var i = first;
    while (i <= last) : (i += 1) {
        var buffer: Valuator.Buffer = undefined;
        widest = @max(widest, try t.width(k.write(i * s.step, s.step, &buffer)));
    }
    return up(widest);
}

fn plan(k: *const Chart, size: Rectangle) Error!Plan {
    const w = &k.widget;
    const t: Text = try .init(w);
    const inside = w.placed(w.style.get(.box).inset(w.flags, size)).inset(w.scaled(Widget.padding));
    const half = @divTrunc(t.height, 2);
    var plot = inside;
    // The numbers at the ends are half above and below it.
    plot.setTop(inside.y + try k.legend(t, inside, null) * t.height + half);
    plot.setBottom(inside.bottom() - if (0 < k.names.len) t.height + w.scaled(3) else half);
    const s = k.scale(wantedTicks(plot.h, t.height));
    plot.setLeft(inside.x + try k.scaleWidth(t, s) + w.scaled(6));
    return .{ .text = t, .inside = inside, .plot = plot, .scale = s, .groups = k.count() };
}

fn measure(w: *const Widget) Error!Widget.Size {
    const k = from(@constCast(w));
    const t: Text = try .init(w);
    const plot_h = k.rows * t.height;
    var name: f32 = 0;
    for (k.names) |v| name = @max(name, try t.width(v));
    const bars: i32 = switch (k.kind) {
        .bars => w.scaled(10) * @as(i32, @intCast(@min(100, k.series.items.len))),
        .stacked => w.scaled(14),
        .lines => 0,
    };
    const band = @max(name + 2 * t.n, float(bars + w.scaled(8)));
    // Not without end, as names can be left out.
    const plot_w = up(std.math.clamp(band * float(k.count()), 24 * t.n, 70 * t.n));
    var inside: Rectangle = .sized(plot_w + w.scaled(6) + try k.scaleWidth(t, k.scale(wantedTicks(plot_h, t.height))), 0);
    if (1 < k.series.items.len) for (k.series.items) |s| {
        inside.w = @max(inside.w, up(try t.width(s.name)) + k.swatch(t) + w.scaled(4));
    };
    const below = if (0 < k.names.len) t.height + w.scaled(3) else @divTrunc(t.height, 2);
    inside.h = try k.legend(t, inside, null) * t.height + @divTrunc(t.height, 2) + plot_h + below;
    const box = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const padding = 2 * w.scaled(Widget.padding);
    return .{ .w = inside.w + padding + 1000 - box.w, .h = inside.h + padding + 1000 - box.h };
}

fn swatch(_: *const Chart, t: Text) i32 {
    return up(0.7 * t.ascent);
}

fn drawSwatch(k: *const Chart, c: *Canvas, t: Text, series: usize, x: f32, y: i32) void {
    const side = k.swatch(t);
    c.color = k.colorOf(series);
    c.fillRect(k.widget.placed(.init(@intFromFloat(@round(x)), y + @divTrunc(t.height - side, 2), side, side)));
}

/// The names of the series, in as many lines as they take, which it returns. Draws them if there is a canvas.
fn legend(k: *const Chart, t: Text, area: Rectangle, canvas: ?*Canvas) Error!i32 {
    if (k.series.items.len < 2) return 0;
    const w = &k.widget;
    const before = float(k.swatch(t) + w.scaled(4));
    var lines: i32 = 1;
    var x: f32 = 0;
    for (k.series.items, 0..) |s, i| {
        const width = before + try t.width(s.name);
        if (0 < x and float(area.w) < x + width) {
            lines += 1;
            x = 0;
        }
        if (canvas) |c| {
            const y = area.y + (lines - 1) * t.height;
            const left = float(area.x) + x;
            k.drawSwatch(c, t, i, left, y);
            c.color = w.style.get(.text_color);
            try t.draw(w, c, s.name, left + before, y);
        }
        x += width + 2 * t.n;
    }
    return lines;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const k = from(w);
    w.flags.highlight = false;
    try w.drawBox(c);
    const size: Rectangle = .sized(w.rect.w, w.rect.h);
    const p = try k.plan(size);
    try c.pushClip(w.style.get(.box).inset(w.flags, size));
    defer c.popClip();
    const back = w.style.get(.color);
    const ink = if (w.flags.inactive_r) w.style.get(.text_color).lerp(back, 0.5) else w.style.get(.text_color);
    _ = try k.legend(p.text, p.inside, c);
    if (p.plot.w <= 0 or p.plot.h <= 0) return;

    const first, const last = p.scale.ticks();
    const base = std.math.clamp(0, p.scale.min, p.scale.max);
    var i = first;
    while (i <= last) : (i += 1) {
        const v = i * p.scale.step;
        const y: i32 = @intFromFloat(@round(p.y(v)));
        c.color = back.lerp(ink, 0.12);
        c.fillRect(w.placed(.init(p.plot.x, y, p.plot.w, 1)));
        var buffer: Valuator.Buffer = undefined;
        const number = k.write(v, p.scale.step, &buffer);
        c.color = ink;
        try p.text.draw(w, c, number, float(p.plot.x - w.scaled(6)) - try p.text.width(number), y - @divTrunc(p.text.height, 2));
    }
    if (k.current) |at| if (at < p.groups) {
        c.color = back.lerp(ink, 0.08);
        const left: i32 = @intFromFloat(@round(p.center(at) - p.band() / 2));
        c.fillRect(w.placed(.init(left, p.plot.y, @max(1, @as(i32, @intFromFloat(@round(p.center(at) + p.band() / 2))) - left), p.plot.h)));
    };
    {
        try c.pushClip(w.placed(.init(p.plot.x, p.plot.y - 1, p.plot.w, p.plot.h + 3)));
        defer c.popClip();
        if (k.kind == .lines) try k.drawLines(c, p) else k.drawBars(c, p, base);
    }
    c.color = back.lerp(ink, 0.45);
    c.fillRect(w.placed(.init(p.plot.x, @intFromFloat(@round(p.y(base))), p.plot.w, 1)));

    c.color = ink;
    try k.drawNames(c, p);
    if (w.isFocused()) {
        c.color = ink;
        c.focusRect(w.placed(p.plot));
    }
    if (k.current) |at| if (at < p.groups) try k.drawValues(c, p, at);
}

fn drawNames(k: *const Chart, c: *Canvas, p: Plan) Error!void {
    var widest: f32 = 0;
    for (k.names) |name| widest = @max(widest, try p.text.width(name));
    const every: usize = @intFromFloat(std.math.clamp(@ceil((widest + p.text.n) / p.band()), 1, 1e9));
    var i: usize = 0;
    while (i < k.names.len) : (i += every) {
        const width = try p.text.width(k.names[i]);
        // One that is wider than its group may be at an end.
        const x = @max(float(p.inside.x), @min(p.center(i) - width / 2, float(p.inside.right()) - width));
        try p.text.draw(&k.widget, c, k.names[i], x, p.plot.bottom() + k.widget.scaled(3));
    }
}

fn drawBars(k: *const Chart, c: *Canvas, p: Plan, base: f64) void {
    const w = &k.widget;
    const n: i32 = if (k.kind == .stacked) 1 else @intCast(k.series.items.len);
    if (n == 0) return;
    const between: i32 = if (float(4 * n) < p.band()) @max(1, w.scaled(2)) else 0;
    const room: i32 = @intFromFloat(0.8 * p.band());
    const thick = std.math.clamp(@divTrunc(room - between * (n - 1), n), 1, w.scaled(24));
    for (0..p.groups) |i| {
        var x = @as(i32, @intFromFloat(@round(p.center(i)))) - @divTrunc(n * thick + (n - 1) * between, 2);
        var top: f64 = 0;
        var bottom: f64 = 0;
        for (k.series.items, 0..) |s, number| {
            defer if (k.kind == .bars) {
                x += thick + between;
            };
            const v = valueAt(s, i) orelse continue;
            var a = base;
            var b = v;
            if (k.kind == .stacked) {
                const sum = if (v < 0) &bottom else &top;
                a = sum.*;
                sum.* += v;
                b = sum.*;
            }
            const y0: i32 = @intFromFloat(@round(p.y(@max(a, b))));
            const y1: i32 = @intFromFloat(@round(p.y(@min(a, b))));
            // Those on top of each other are apart, too, if they are high enough for that.
            const cut: i32 = if (k.kind == .stacked and a != 0 and 2 < y1 - y0) 1 else 0;
            c.color = k.colorOf(number);
            c.fillRect(w.placed(.init(x, if (v < 0) y0 + cut else y0, thick, y1 - y0 - cut)));
        }
    }
}

fn drawLines(k: *const Chart, c: *Canvas, p: Plan) Error!void {
    const w = &k.widget;
    const saved = c.line;
    defer c.line = saved;
    const width = float(@max(1, w.scaled(2)));
    c.line = .{ .width = width, .cap = .round, .join = .round };
    // If there are many more than pixels, the lowest and the highest one in each pixel show the same.
    const each = @max(1, p.groups / @as(usize, @intCast(2 * p.plot.w)));
    for (k.series.items, 0..) |s, number| {
        c.color = k.colorOf(number);
        var length: usize = 0;
        var i: usize = 0;
        while (i < s.values.len) : (i += each) {
            var lo: ?f64 = null;
            var hi: f64 = 0;
            for (i..@min(i + each, s.values.len)) |j| if (valueAt(s, j)) |v| {
                hi = if (lo == null) v else @max(hi, v);
                lo = @min(lo orelse v, v);
            };
            const x = k.across(p.center(i));
            if (lo) |v| {
                try c.addVertex(x, p.y(v));
                if (v != hi) try c.addVertex(x, p.y(hi));
                length += 1;
            }
            const is_end = s.values.len <= i + each;
            if (lo != null and !is_end) continue;
            if (length == 1) {
                // One alone has no line.
                const last_x = if (lo != null) x else k.across(p.center(i - each));
                const y = p.y(lo orelse valueAt(s, i - each) orelse 0);
                try c.strokePath();
                try dot(c, last_x, y, 1.5 * width);
            } else if (0 < length) try c.strokePath();
            length = 0;
        }
    }
    const at = k.current orelse return;
    for (k.series.items, 0..) |s, number| if (valueAt(s, at)) |v| {
        // With a ring, so that they can be told apart where lines cross.
        c.color = w.style.get(.color);
        try dot(c, k.across(p.center(at)), p.y(v), 3 * width);
        c.color = k.colorOf(number);
        try dot(c, k.across(p.center(at)), p.y(v), 2 * width);
    };
}

fn across(k: *const Chart, x: f32) f32 {
    return if (app.right_to_left) float(k.widget.rect.w) - x else x;
}

fn dot(c: *Canvas, x: f32, y: f32, radius: f32) Error!void {
    try c.addArc(x - radius, y - radius, 2 * radius, 2 * radius, 0, 360);
    try c.fillPath();
}

/// All numbers of a group, beside it.
fn drawValues(k: *const Chart, c: *Canvas, p: Plan, at: usize) Error!void {
    const w = &k.widget;
    const t = p.text;
    var buffer: Valuator.Buffer = undefined;
    const title = if (at < k.names.len) k.names[at] else "";
    var lines: i32 = @intFromBool(0 < title.len);
    var names: f32 = 0;
    var numbers: f32 = 0;
    for (k.series.items) |s| if (valueAt(s, at) != null) {
        names = @max(names, try t.width(s.name));
        numbers = @max(numbers, try t.width(k.write(s.values[at], null, &buffer)));
        lines += 1;
    };
    if (lines == 0) return;
    const before = float(k.swatch(t) + w.scaled(4));
    const width = if (names + numbers == 0) 0 else before + names + 2 * t.n + numbers;
    const pad = w.scaled(4);
    const size: Widget.Size = .{ .w = up(@max(width, try t.width(title))) + 2 * pad, .h = lines * t.height + 2 * pad };
    // Where there is room.
    const middle: i32 = @intFromFloat(@round(p.center(at)));
    const away: i32 = @as(i32, @intFromFloat(@min(p.band() / 2, float(p.plot.w)))) + pad;
    var x = middle + away;
    if (p.inside.right() < x + size.w) x = middle - away - size.w;
    x = @max(p.inside.x, @min(x, p.inside.right() - size.w));
    const y = @max(p.inside.y, @min(p.plot.y, p.inside.bottom() - size.h));

    const style = &Tooltip.default_style;
    c.color = style.get(.color);
    const box = w.placed(.init(x, y, size.w, size.h));
    c.fillRect(box);
    c.color = style.get(.text_color);
    c.strokeRect(box);
    const left = float(x + pad);
    var line = y + pad;
    if (0 < title.len) {
        try t.draw(w, c, title, left, line);
        line += t.height;
    }
    for (k.series.items, 0..) |s, i| if (valueAt(s, at) != null) {
        k.drawSwatch(c, t, i, left, line);
        c.color = style.get(.text_color);
        try t.draw(w, c, s.name, left + before, line);
        const number = k.write(s.values[at], null, &buffer);
        try t.draw(w, c, number, left + float(size.w - 2 * pad) - try t.width(number), line);
        line += t.height;
    };
}

// Events

/// Null if the mouse is beside them.
fn groupAtMouse(k: *const Chart) ?usize {
    const w = &k.widget;
    const p = k.plan(.sized(w.rect.w, w.rect.h)) catch return null;
    const at = w.placed(.init(app.current.x, app.current.y, 1, 1));
    if (p.groups == 0 or !p.plot.contains(at.x, at.y)) return null;
    return @min(p.groups - 1, @as(usize, @intFromFloat(float(at.x - p.plot.x) / p.band())));
}

fn setCurrent(k: *Chart, to: ?usize) void {
    if (to == k.current) return;
    k.current = to;
    k.widget.redraw();
}

fn handle(w: *Widget, e: Event) bool {
    const k = from(w);
    switch (e) {
        .enter, .move => {
            // One that was chosen with the keys stays until there is another.
            const at = k.groupAtMouse();
            if (at != null or !w.isFocused()) k.setCurrent(at);
            return Widget.handleDefault(w, e);
        },
        .leave => {
            if (!w.isFocused()) k.setCurrent(null);
            return Widget.handleDefault(w, e);
        },
        .focus => {
            if (k.current == null and 0 < k.count()) k.current = 0;
            w.redraw();
            return true;
        },
        .unfocus => {
            k.current = null;
            w.redraw();
            return true;
        },
        .push, .drag => {
            if (k.groupAtMouse()) |at| k.setCurrent(at);
            return true;
        },
        .release => {
            if (k.groupAtMouse() != null) w.doCallback();
            return true;
        },
        .key => {
            const m = app.current.modifiers;
            const n = k.count();
            if (m.ctrl or m.alt or m.meta or m.shift or n == 0) return false;
            const at = k.current orelse 0;
            switch (app.readingKey()) {
                .left => k.setCurrent(if (0 < at) at - 1 else 0),
                .right => k.setCurrent(@min(at + 1, n - 1)),
                .home => k.setCurrent(0),
                .end => k.setCurrent(n - 1),
                .enter => {
                    if (k.current == null) return false;
                    w.doCallback();
                },
                else => return false,
            }
            return true;
        },
        else => return Widget.handleDefault(w, e),
    }
}

test scale {
    const nan = std.math.nan(f64);
    const inf = std.math.inf(f64);
    const Case = struct { Kind, []const f64, ?f64, ?f64, [2]f64 };
    for ([_]Case{
        .{ .bars, &.{ 3, 88 }, null, null, .{ 0, 100 } },
        .{ .lines, &.{ 62, 88 }, null, null, .{ 60, 90 } },
        .{ .bars, &.{ -7, 4 }, null, null, .{ -10, 5 } },
        .{ .bars, &.{}, null, null, .{ 0, 1 } },
        .{ .bars, &.{ 0, 0 }, null, null, .{ 0, 1 } },
        .{ .lines, &.{ nan, inf, -inf }, null, null, .{ 0, 1 } },
        .{ .lines, &.{ 5, 5 }, null, null, .{ 2, 8 } },
        .{ .lines, &.{ 62, 88 }, 0, 100, .{ 0, 100 } },
        // The program wants something impossible.
        .{ .lines, &.{ 62, 88 }, 100, 50, .{ 100, 150 } },
        .{ .lines, &.{ 62, 88 }, nan, inf, .{ 60, 90 } },
        .{ .lines, &.{ 5, 5 }, nan, nan, .{ 2, 8 } },
    }) |case| {
        var k: Chart = .{ .widget = .{ .vtable = &vtable, .rect = .{} }, .kind = case[0], .minimum = case[2], .maximum = case[3] };
        var series = [_]Series{.{ .name = "", .values = @constCast(case[1]) }};
        k.series = .fromOwnedSlice(&series);
        const s = k.scale(5);
        try std.testing.expectApproxEqAbs(case[4][0], s.min, 1e-9);
        try std.testing.expectApproxEqAbs(case[4][1], s.max, 1e-9);
    }
    // Whatever comes, there are some numbers at the side, but not many.
    for ([_]f64{ 1e-300, 1e-12, 1, 12345.678, 1e15, 1e300, std.math.floatMax(f64) }) |x| for ([_][2]f64{
        .{ x, x }, .{ -x, x }, .{ x, x * (1 + 1e-15) }, .{ 0, x }, .{ -x, -x / 3 },
    }) |values| for (std.enums.values(Kind)) |kind| for ([_]i32{ 1, 5, 10 }) |wanted| {
        var k: Chart = .{ .widget = .{ .vtable = &vtable, .rect = .{} }, .kind = kind };
        var own = values;
        var series = [_]Series{ .{ .name = "", .values = &own }, .{ .name = "", .values = &own } };
        k.series = .fromOwnedSlice(&series);
        const s = k.scale(wanted);
        try std.testing.expect(s.min < s.max and 0 < s.step);
        const first, const last = s.ticks();
        try std.testing.expect(first <= last and last - first <= 14);
        try std.testing.expect(first != 0 or !std.math.signbit(first));
    };
}

test roundStep {
    const near = std.testing.expectApproxEqRel;
    try near(1, roundStep(1), 1e-9);
    try near(2, roundStep(1.1), 1e-9);
    try near(5, roundStep(3), 1e-9);
    try near(100, roundStep(51), 1e-9);
    try near(0.02, roundStep(0.02), 1e-9);
}
