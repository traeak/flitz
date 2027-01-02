// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a number that goes up and down, such as how loud something is or how full a disk is. Ranges of it can have colors
//! of their own, and a mark can stay for a while at the highest place.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Chart = @import("Chart.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Slider = @import("Slider.zig");
const Style = @import("Style.zig");
const Valuator = @import("Valuator.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Color = @import("color.zig").Color;
const Rectangle = @import("geometry.zig").Rectangle;
const Meter = @This();

const Error = Widget.Error;

/// The bar has the selection color where there is no zone, and the mark at the highest place the text color. The numbers are
/// like labels.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol, .selection_color = .rgb(0x00, 0x8a, 0x17) };

/// Where another color begins. It goes on to the next zone.
pub const Zone = struct { from: f64, color: Color };

widget: Widget,
direction: Slider.Direction,
/// Change these with setValue() and setRange().
value: f64 = 0,
minimum: f64 = 0,
maximum: f64 = 100,
/// Change them with setZones().
zones: []const Zone = &.{},
/// For how many seconds the mark stays at the highest place. There is none with null.
hold: ?f64 = null,
/// Divides the bar into blocks.
blocks: bool = false,
/// Numbers below the bar, or at the right of a vertical one. Call widget.relayout() after changing this.
shows_scale: bool = false,
/// Writes the numbers, such as "15 dB".
format: ?*const fn (f64, *Valuator.Buffer) []const u8 = null,
top: f64 = 0,
top_since: ?i96 = null,
/// There is a timeout for taking the mark away.
is_waiting: bool = false,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

pub fn create(direction: Slider.Direction, group: *Group, rect: Rectangle, label: []const u8) Error!*Meter {
    const m = try app.gpa.create(Meter);
    m.* = .{ .direction = direction, .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .flags = .{ .align_left = true },
    } };
    errdefer m.widget.destroy();
    try group.add(&m.widget);
    return m;
}

fn from(w: *Widget) *Meter {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const m = from(w);
    app.gpa.free(m.zones);
    w.deinit();
    app.gpa.destroy(m);
}

/// Shown when the event loop runs. Numbers outside of the range, which may be infinite, fill all or nothing of the bar.
pub fn setValue(m: *Meter, to: f64) void {
    if (std.math.isNan(to)) return;
    // It had the old value until now. But what was there before the first one is not a value.
    const most = if (m.top_since == null) to else @max(m.value, to);
    if (m.top_since == null or m.highest() <= most) {
        m.top = most;
        m.top_since = app.now();
    }
    if (to == m.value) return;
    m.value = to;
    m.widget.redrawFor(.{ .value = true });
}

pub fn setRange(m: *Meter, minimum: f64, maximum: f64) void {
    m.minimum = minimum;
    m.maximum = maximum;
    m.widget.relayout();
    m.widget.redraw();
}

/// Copies them. The order does not matter.
pub fn setZones(m: *Meter, zones: []const Zone) Error!void {
    const new = try app.gpa.dupe(Zone, zones);
    std.mem.sort(Zone, new, {}, isBefore);
    app.gpa.free(m.zones);
    m.zones = new;
    m.widget.redraw();
}

fn isBefore(_: void, a: Zone, b: Zone) bool {
    return a.from < b.from;
}

/// The highest value of the last seconds, as many as "hold" says. After that it is the value again.
pub fn highest(m: *const Meter) f64 {
    return if (0 < m.left() and !(m.top < m.value)) m.top else m.value;
}

/// How long the mark stays, in nanoseconds.
fn left(m: *const Meter) i96 {
    const since = m.top_since orelse return 0;
    const seconds = m.hold orelse return 0;
    const time: i96 = @intFromFloat(std.math.clamp(seconds, 0, 1e9) * std.time.ns_per_s);
    return since + time - app.now();
}

/// From 0 to 1.
fn part(m: *const Meter, v: f64) f64 {
    if (!(m.minimum < m.maximum)) return 0;
    return std.math.clamp((v - m.minimum) / (m.maximum - m.minimum), 0, 1);
}

fn handle(w: *Widget, e: Event) bool {
    if (e == .timeout) {
        from(w).is_waiting = false;
        w.redrawFor(.{ .value = true });
        return true;
    }
    return Widget.handleDefault(w, e);
}

// Places

fn up(v: f32) i32 {
    return @intFromFloat(@ceil(v));
}
fn float(v: anytype) f32 {
    return @floatFromInt(v);
}

const Text = struct {
    ascent: f32,
    height: i32,
    /// Of the wider one of the numbers at both ends.
    widest: f32,
};

fn textOf(m: *const Meter) Error!Text {
    const s = m.widget.style;
    const font = s.get(.label_font);
    const size = s.get(.label_size);
    const metrics = try app.fonts.metrics(font, size);
    var t: Text = .{ .ascent = metrics.ascent, .height = up(metrics.ascent + metrics.descent), .widest = 0 };
    if (m.hasScale()) for ([_]f64{ m.minimum, m.maximum }) |v| {
        var buffer: Valuator.Buffer = undefined;
        t.widest = @max(t.widest, try app.fonts.width(font, size, m.write(v, null, &buffer)));
    };
    return t;
}

fn hasScale(m: *const Meter) bool {
    return m.shows_scale and m.minimum < m.maximum and std.math.isFinite(m.minimum) and std.math.isFinite(m.maximum);
}

fn write(m: *const Meter, v: f64, step: ?f64, buffer: *Valuator.Buffer) []const u8 {
    if (m.format) |f| return f(v, buffer);
    if (step) |s| if (1e-7 <= s and @abs(v) < 1e15) return (Valuator{ .value = v, .step = s }).format(buffer);
    return Valuator.formatShort(v, buffer);
}

/// Between the bar and the numbers, where the lines are.
fn tickRoom(m: *const Meter) i32 {
    return m.widget.scaled(5);
}

/// The room for the bar with its box. Half of the numbers at both ends are beside it.
fn barIn(m: *const Meter, t: Text) Rectangle {
    var r: Rectangle = .sized(m.widget.rect.w, m.widget.rect.h);
    if (!m.hasScale()) return r;
    if (m.direction == .vertical) {
        const half = @divTrunc(t.height, 2);
        return .init(0, half, r.w - m.tickRoom() - up(t.widest), r.h - 2 * half);
    }
    const half = up(t.widest / 2);
    r = .init(half, 0, r.w - 2 * half, r.h - m.tickRoom() - t.height);
    return r;
}

fn measure(w: *const Widget) Error!Widget.Size {
    const m = from(@constCast(w));
    const t = try m.textOf();
    const box = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    var along = w.scaled(120);
    var across = t.height + 1000 - box.h;
    if (m.direction == .vertical) {
        across = t.height + 1000 - box.w;
        if (m.hasScale()) {
            across += m.tickRoom() + up(t.widest);
            along += t.height;
        }
        return .{ .w = across, .h = along };
    }
    if (m.hasScale()) {
        across += m.tickRoom() + t.height;
        // For three numbers at least.
        along = @max(along, up(4 * t.widest)) + up(t.widest);
    }
    return .{ .w = along, .h = across };
}

/// A part of the bar, counted from where it begins, which is the bottom of a vertical one.
fn slice(m: *const Meter, bar: Rectangle, a: i32, b: i32) Rectangle {
    return if (m.direction == .vertical) .init(bar.x, bar.bottom() - b, bar.w, b - a) else .init(bar.x + a, bar.y, b - a, bar.h);
}

fn length(m: *const Meter, bar: Rectangle) i32 {
    return @max(0, if (m.direction == .vertical) bar.h else bar.w);
}

fn place(m: *const Meter, bar: Rectangle, v: f64) i32 {
    return @intFromFloat(@round(m.part(v) * @as(f64, @floatFromInt(m.length(bar)))));
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const m = from(w);
    w.flags.highlight = false;
    const t = try m.textOf();
    const outer = m.barIn(t);
    const box = w.style.get(.box);
    if (m.hasScale() or !box.fills_rectangle) try w.drawBackground(c);
    c.setStyle(w.style, w.flags);
    try box.draw(c, outer);
    const bar = box.inset(w.flags, outer);
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const n = m.length(bar);
    const block = @max(3, w.scaled(7));
    var lit = m.place(bar, m.value);
    if (m.blocks) lit = @min(n, @divTrunc(lit + block - 1, block) * block);
    // The rest shows where the colors are, too.
    var start: i32 = 0;
    for (0..m.zones.len + 1) |i| {
        var end = if (i < m.zones.len) m.place(bar, m.zones[i].from) else n;
        // A block has only one color.
        if (m.blocks and i < m.zones.len) end = @divTrunc(end + block - 1, block) * block;
        end = std.math.clamp(end, start, n);
        const color = (if (i == 0) w.style.get(.selection_color) else m.zones[i - 1].color).lerp(back, fades);
        const middle = std.math.clamp(lit, start, end);
        c.color = color;
        c.fillRect(m.slice(bar, start, middle));
        if (0 < m.zones.len) {
            c.color = color.lerp(back, 0.75);
            c.fillRect(m.slice(bar, middle, end));
        }
        start = end;
    }
    if (m.blocks) {
        const gap = @max(1, @divTrunc(block, 5));
        c.color = back;
        var at = block;
        while (at <= n) : (at += block) c.fillRect(m.slice(bar, at - gap, at));
    }
    const top = m.highest();
    if (m.value < top) {
        const thick = @max(2, w.scaled(2));
        const at = std.math.clamp(m.place(bar, top), @min(n, thick), n);
        c.color = w.style.get(.text_color).lerp(back, fades);
        c.fillRect(m.slice(bar, @max(0, at - thick), at));
        // Only while it can be seen, as nothing draws it otherwise.
        if (!m.is_waiting) try w.addTimeout(@as(f64, @floatFromInt(@max(0, m.left()))) / std.time.ns_per_s);
        m.is_waiting = true;
    }
    if (m.hasScale()) try m.drawScale(c, bar, outer, t);
    c.setStyle(w.style, w.flags);
    try box.overlay(c, outer);
}

fn drawScale(m: *Meter, c: *Canvas, bar: Rectangle, outer: Rectangle, t: Text) Error!void {
    const w = &m.widget;
    const s = w.style;
    const vertical = m.direction == .vertical;
    const color = s.get(.label_color);
    c.setStyle(s, w.flags);
    c.color = if (w.reallyActive()) color else color.lerp(s.get(.button_color), 0.5);
    c.font = s.get(.label_font);
    c.size = s.get(.label_size);
    const each = if (vertical) 2 * float(t.height) else t.widest + 0.75 * float(t.height);
    const wanted = std.math.clamp(float(m.length(bar)) / each, 1, 20);
    const step = Chart.roundStep((m.maximum - m.minimum) / wanted);
    const first, const last = (Chart.Scale{ .min = m.minimum, .max = m.maximum, .step = step }).ticks();
    // Almost no range, and 1 more is the same number.
    if (!(first < first + 1 and last < last + 1)) return;
    const line = @max(1, w.scaled(1));
    // Where there is room for the next one, as those between the ends can be wider.
    var free: f32 = -std.math.inf(f32);
    var i = first;
    while (i <= last) : (i += 1) {
        const at = std.math.clamp(m.place(bar, i * step), 0, @max(0, m.length(bar) - line));
        const tick = m.slice(bar, at, at + line);
        const reach = @max(1, m.tickRoom() - w.scaled(2));
        c.fillRect(if (vertical) .init(outer.right(), tick.y, reach, tick.h) else .init(tick.x, outer.bottom(), tick.w, reach));
        var buffer: Valuator.Buffer = undefined;
        const text = m.write(i * step, step, &buffer);
        if (vertical) {
            const y = @round(float(tick.y) + (float(line) - float(t.height)) / 2 + t.ascent);
            try c.drawTextLine(text, float(outer.right() + m.tickRoom()), y);
            continue;
        }
        const width = try c.textWidth(text);
        const x = @round(float(tick.x) + (float(line) - width) / 2);
        if (x < free) continue;
        free = x + width + float(t.height) / 4;
        try c.drawTextLine(text, x, @round(float(outer.bottom() + m.tickRoom()) + t.ascent));
    }
}
