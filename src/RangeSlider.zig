// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A slider with two knobs, for the lowest and the highest number of a range. What is between them can be dragged, too.

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Slider = @import("Slider.zig");
const Style = @import("Style.zig");
const Valuator = @import("Valuator.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const RangeSlider = @This();

pub var default_style: Style = .{ .parent = &Style.default, .color = .gray75, .text_size = 8, .box = &boxes.flat.symbol };

pub const End = enum { low, high };

/// Has the widget, the direction, `ticks`, `logarithmic` and the size of the knobs, which cannot be 0. Its number is the end
/// that is moved.
slider: Slider,
/// The one that the keys and the wheel move.
active: End = .low,
/// The number of the end that is not active.
other: f64 = 1,
/// How near the ends can come to each other.
least: f64 = 0,
/// If the mouse holds what is between the knobs.
both: ?Both = null,

/// Where they were when the button went down, and where the mouse was.
const Both = struct { at: i32, low: f64, high: f64 };

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = Slider.measure, .destroy = destroy };

/// The label goes below it. This calls back for every change; with when.release only when the button goes up.
pub fn create(direction: Slider.Direction, group: *Group, rect: Rectangle, label: []const u8) Widget.Error!*RangeSlider {
    const r = try app.gpa.create(RangeSlider);
    r.* = .{ .slider = .init(&vtable, direction, rect, label) };
    r.slider.knob = 10;
    const w = &r.slider.widget;
    w.style = &default_style;
    errdefer w.destroy();
    try group.add(w);
    return r;
}

pub fn widget(r: *RangeSlider) *Widget {
    return &r.slider.widget;
}

/// The one that this widget belongs to, such as in a callback.
pub fn from(w: *Widget) *RangeSlider {
    return @alignCast(@fieldParentPtr("slider", Slider.from(w)));
}

fn destroy(w: *Widget) void {
    const r = from(w);
    w.deinit();
    app.gpa.destroy(r);
}

pub fn low(r: *const RangeSlider) f64 {
    return if (r.active == .low) r.slider.number.value else r.other;
}

pub fn high(r: *const RangeSlider) f64 {
    return if (r.active == .high) r.slider.number.value else r.other;
}

/// In any order. Does not call back, and they may be outside of the range.
pub fn setValues(r: *RangeSlider, a: f64, b: f64) void {
    r.slider.widget.flags.changed = false;
    _ = r.put(@min(a, b), @max(a, b));
}

/// The minimum may be more than the maximum, to turn the direction around.
pub fn setRange(r: *RangeSlider, minimum: f64, maximum: f64, step: f64) void {
    r.slider.setRange(minimum, maximum, step);
}

/// True if one of them is another number than before.
fn put(r: *RangeSlider, new_low: f64, new_high: f64) bool {
    if (new_low == r.low() and new_high == r.high()) return false;
    r.slider.number.value = if (r.active == .low) new_low else new_high;
    r.other = if (r.active == .low) new_high else new_low;
    r.slider.widget.redrawFor(.{ .value = true });
    return true;
}

fn activate(r: *RangeSlider, end: End) void {
    const n = &r.slider.number;
    if (end != r.active) {
        r.active = end;
        std.mem.swap(f64, &n.value, &r.other);
        n.turned = 0;
        r.slider.widget.redraw();
    }
    // Where the other one is may have changed, too.
    n.lowest = -std.math.inf(f64);
    n.highest = std.math.inf(f64);
    if (end == .low)
        n.highest = @max(@min(n.minimum, n.maximum), r.other - r.least)
    else
        n.lowest = @min(@max(n.minimum, n.maximum), r.other + r.least);
}

// Places. The knobs are beside each other and never on top of each other: each of them slides in all of the area but the size
// of the other one, so that the edges between them meet if the numbers are the same.

/// The one that is more to the left, or to the top.
fn first(r: *const RangeSlider) End {
    const n = &r.slider.number;
    return if ((n.maximum < n.minimum) != (r.slider.direction == .vertical)) .high else .low;
}

fn inside(r: *const RangeSlider) Rectangle {
    const w = &r.slider.widget;
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// Where this knob slides.
fn wayOf(r: *const RangeSlider, end: End, all: Rectangle) Rectangle {
    const k = r.slider.knob;
    const skipped = if (end == r.first()) 0 else k;
    return if (r.slider.direction == .vertical)
        .init(all.x, all.y + skipped, all.w, all.h - k)
    else
        .init(all.x + skipped, all.y, all.w - k, all.h);
}

fn lengthOf(r: *const RangeSlider, way: Rectangle) i32 {
    return if (r.slider.direction == .vertical) way.h else way.w;
}

fn knobOf(r: *const RangeSlider, end: End, all: Rectangle) Rectangle {
    const way = r.wayOf(end, all);
    const at = r.slider.position(if (end == .low) r.low() else r.high(), r.lengthOf(way));
    return if (r.slider.direction == .vertical)
        .init(way.x, way.y + at, way.w, r.slider.knob)
    else
        .init(way.x + at, way.y, r.slider.knob, way.h);
}

/// The one to take for the mouse, and if it is between them.
fn endAt(r: *const RangeSlider, all: Rectangle) struct { End, bool } {
    const a = r.first();
    const b: End = if (a == .low) .high else .low;
    const p = r.knobOf(a, all);
    const q = r.knobOf(b, all);
    const at, const start, const end = if (r.slider.direction == .vertical)
        .{ app.current.y, p.bottom(), q.y }
    else
        .{ app.current.x, p.right(), q.x };
    if (at < start) return .{ a, false };
    if (end <= at) return .{ b, false };
    return .{ if (at - start < end - at) a else b, true };
}

// Events

/// This may call back, so do nothing after it.
fn moveBoth(r: *RangeSlider, start: Both, all: Rectangle) void {
    const s = &r.slider;
    const length = r.lengthOf(r.wayOf(.low, all));
    const at = if (s.direction == .vertical) app.current.y else app.current.x;
    const p = s.position(start.low, length);
    const q = s.position(start.high, length);
    const by = @max(-@min(p, q), @min(@max(0, length - s.knob) - @max(p, q), at - start.at));
    var a = start.low;
    var b = start.high;
    if (by != 0) {
        // Without the limits of one end.
        var n = s.number;
        n.lowest = -std.math.inf(f64);
        n.highest = std.math.inf(f64);
        a = n.rounded(s.valueAt(p + by, length));
        if (s.logarithmic) {
            b = n.rounded(s.valueAt(q + by, length));
        } else {
            // The size of the range stays exactly the same.
            const size = start.high - start.low;
            a = @max(@min(n.minimum, n.maximum), @min(@max(n.minimum, n.maximum) - size, a));
            b = a + size;
            // Not 0.7999 instead of 0.8.
            if (@abs(n.rounded(b) - b) < 1e-6 * n.step) b = n.rounded(b);
        }
    }
    if (r.put(a, b)) Valuator.notify(&s.widget);
}

fn handle(w: *Widget, e: Event) bool {
    const r = from(w);
    const s = &r.slider;
    const all = r.inside();
    switch (e) {
        .push => {
            // With another button.
            if (w.isPushed()) return true;
            const end, const is_between = r.endAt(all);
            r.activate(end);
            r.both = null;
            if (!is_between) return s.handleIn(e, r.wayOf(end, all));
            s.number.begin();
            r.both = .{ .at = if (s.direction == .vertical) app.current.y else app.current.x, .low = r.low(), .high = r.high() };
            w.redrawFor(.{ .highlight = true });
            return true;
        },
        .drag => if (r.both) |start| {
            r.moveBoth(start, all);
            return true;
        },
        .release => if (r.both) |start| {
            if (w.isPushed()) return true;
            r.both = null;
            w.redrawFor(.{ .highlight = true });
            if (!w.when.release) return true;
            w.flags.changed = false;
            if (start.low != r.low() or start.high != r.high() or w.when.not_changed) w.doCallback();
            return true;
        },
        // The tab key goes to one knob after the other.
        .focus => if (app.current.key == .tab) r.activate(if (app.current.modifiers.shift) .high else .low),
        .key => {
            const m = app.current.modifiers;
            if (app.current.key == .tab and !m.ctrl and !m.alt and !m.meta) {
                const to: End = if (m.shift) .low else .high;
                if (to == r.active) return false;
                r.activate(to);
                return true;
            }
            r.activate(r.active);
        },
        // While it is dragged the wheel would move something else.
        .mouse_wheel => {
            if (w.isPushed()) return true;
            r.activate(r.endAt(all)[0]);
        },
        else => {},
    }
    return s.handleIn(e, r.wayOf(r.active, all));
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Widget.Error!void {
    const r = from(w);
    const s = &r.slider;
    const vertical = s.direction == .vertical;
    const box = w.style.get(.box);
    const whole: Rectangle = .sized(w.rect.w, w.rect.h);
    const flags = w.flags.without(.{ .highlight = true, .pushed = true });
    if (!box.fills_rectangle) try w.drawBackground(c);
    c.setStyle(w.style, flags);
    try box.draw(c, whole);
    const all = r.inside();
    if (all.isEmpty()) return;
    // The numbers are at the edges between the knobs.
    const k = s.knob;
    const moved = k - @divTrunc(@max(0, k - 1), 2);
    const room = try s.drawScale(c, all, if (vertical)
        .init(all.x, all.y + moved, all.w, all.h - k)
    else
        .init(all.x + moved, all.y, all.w - k, all.h));
    try s.drawSlot(c, room);

    const p = r.knobOf(r.first(), room);
    const q = r.knobOf(if (r.first() == .low) .high else .low, room);
    const thick = 5;
    const color = w.style.get(.selection_color);
    c.color = if (w.reallyActive()) color else color.lerp(w.style.get(.color), 0.5);
    c.fillRect(if (vertical)
        .init(room.x + ((room.w - thick + 1) >> 1), p.bottom(), thick, q.y - p.bottom())
    else
        .init(p.right(), room.y + ((room.h - thick + 1) >> 1), q.x - p.right(), thick));

    for ([_]End{ .low, .high }) |end| {
        const place = r.knobOf(end, room);
        // Only the one that the mouse holds.
        var own = w.flags.without(.{ .focused = true });
        if (w.isPushed() and r.both == null and end != r.active) own.highlight = false;
        try s.drawKnob(c, place, own, null, true);
        if (w.isFocused() and end == r.active) c.focusRect(place.inset(2));
    }
    c.setStyle(w.style, flags);
    try box.overlay(c, whole);
}
