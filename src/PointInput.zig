// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A point in a field that sets two numbers at once, such as where the light in a picture comes from.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Valuator = @import("Valuator.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const PointInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

pub const Axis = enum { across, up };

widget: Widget,
/// From left to right. Change it with setValues() and setRange().
across: Valuator = .{},
/// From the bottom to the top.
up: Valuator = .{},
/// How far the mouse is from the middle of the point while it holds it. Null if it does not.
held: ?[2]i32 = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Both numbers are from 0 to 1, and the point is in the middle. Calls back when the user has moved it.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*PointInput {
    const p = try app.gpa.create(PointInput);
    p.* = .{ .across = .{ .value = 0.5 }, .up = .{ .value = 0.5 }, .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer p.widget.destroy();
    try parent.add(&p.widget);
    return p;
}

fn from(w: *Widget) *PointInput {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const p = from(w);
    w.deinit();
    app.gpa.destroy(p);
}

/// The minimum is at the left or at the bottom, and may be more than the maximum. The user only gets multiples of the step, or
/// everything if it is 0. The value stays as it is.
pub fn setRange(p: *PointInput, axis: Axis, minimum: f64, maximum: f64, step: f64) void {
    const v = if (axis == .across) &p.across else &p.up;
    v.minimum = minimum;
    v.maximum = maximum;
    v.step = step;
    p.widget.redraw();
}

/// Does not call back.
pub fn setValues(p: *PointInput, across: f64, up: f64) void {
    if (across == p.across.value and up == p.up.value) return;
    p.across.value = across;
    p.up.value = up;
    p.widget.redraw();
}

/// This may call back, so do nothing after it.
fn change(p: *PointInput, across: f64, up: f64) void {
    if (across == p.across.value and up == p.up.value) return;
    p.setValues(across, up);
    p.widget.tellChange();
}

fn begin(p: *PointInput) void {
    p.across.begin();
    p.up.begin();
}

// Places

fn radius(w: *const Widget) i32 {
    return w.scaled(5);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const side = w.scaled(120);
    return .{ .w = side + 1000 - inside.w, .h = side + 1000 - inside.h };
}

/// Where the middle of the point can be.
pub fn field(p: *const PointInput) Rectangle {
    const w = &p.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const d = radius(w);
    return .init(r.x + d, r.y + d, @max(1, r.w - 2 * d), @max(1, r.h - 2 * d));
}

fn share(v: *const Valuator) f64 {
    if (v.minimum == v.maximum) return 0;
    return std.math.clamp((v.value - v.minimum) / (v.maximum - v.minimum), 0, 1);
}

/// Where the point is seen.
pub fn place(p: *const PointInput) [2]i32 {
    const r = p.field();
    return .{
        r.x + @as(i32, @intFromFloat(@round(share(&p.across) * @as(f64, @floatFromInt(r.w - 1))))),
        r.bottom() - 1 - @as(i32, @intFromFloat(@round(share(&p.up) * @as(f64, @floatFromInt(r.h - 1))))),
    };
}

fn valueAt(v: *const Valuator, pixels: i32, length: i32) f64 {
    const part = @as(f64, @floatFromInt(pixels)) / @as(f64, @floatFromInt(@max(1, length - 1)));
    return v.rounded(v.minimum + std.math.clamp(part, 0, 1) * (v.maximum - v.minimum));
}

// Events

fn handle(w: *Widget, e: Event) bool {
    const p = from(w);
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            p.begin();
            const at = p.place();
            const d = radius(w);
            const dx = app.current.x - at[0];
            const dy = app.current.y - at[1];
            // It does not jump if it is only held at its edge.
            const is_on = dx * dx + dy * dy <= d * d;
            p.held = if (is_on) .{ dx, dy } else .{ 0, 0 };
            if (!is_on) p.follow();
        },
        .drag => if (p.held != null and !app.current.is_click) p.follow(),
        .release => {
            if (!w.isPushed()) p.held = null;
        },
        .cancel => {
            if (p.held == null) return false;
            p.held = null;
            p.change(p.across.previous, p.up.previous);
        },
        .hide => {
            p.held = null;
            return Widget.handleDefault(w, e);
        },
        .key => {
            const m = app.current.modifiers;
            if (m.alt or m.ctrl or m.meta) return false;
            const v = switch (app.current.key) {
                .left, .right => &p.across,
                .up, .down => &p.up,
                else => return false,
            };
            p.begin();
            // A smaller step than that would need too many keys, and other ranges are not from 0 to 1.
            const range = v.maximum - v.minimum;
            var by = @max(v.step, @abs(range) / 100) * @as(f64, if (m.shift) 10 else 1);
            if ((app.current.key == .left or app.current.key == .down) != (range < 0)) by = -by;
            const to = v.rounded(v.value + by);
            if (v == &p.across) p.change(to, p.up.value) else p.change(p.across.value, to);
        },
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

/// This may call back, so do nothing after it.
fn follow(p: *PointInput) void {
    const r = p.field();
    const held = p.held.?;
    p.change(
        valueAt(&p.across, app.current.x - held[0] - r.x, r.w),
        valueAt(&p.up, r.bottom() - 1 - (app.current.y - held[1]), r.h),
    );
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const p = from(w);
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color).lerp(back, fades);
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    try c.pushClip(r);
    defer c.popClip();
    const at = p.place();
    // They help to see if it is at the same height as something beside the field.
    c.color = ink.lerp(back, 0.7);
    c.fillRect(.init(r.x, at[1], r.w, 1));
    c.fillRect(.init(at[0], r.y, 1, r.h));
    try drawDot(w, c, at, radius(w), true, if (w.isFocused()) w.style.get(.selection_color).lerp(back, fades) else ink);
}

/// A point of this widget, or of others like it.
pub fn drawDot(w: *const Widget, c: *Canvas, at: [2]i32, half: i32, is_filled: bool, ink: @import("color.zig").Color) Error!void {
    const x = @as(f32, @floatFromInt(at[0])) + 0.5;
    const y = @as(f32, @floatFromInt(at[1])) + 0.5;
    // With a line of the background around it, so that it is seen on top of lines.
    for ([_]i32{ half + 1, half, half - w.scaled(2) }, 0..) |size, i| {
        if (i == 2 and is_filled) break;
        const d: f32 = @floatFromInt(@max(1, 2 * size));
        c.color = if (i == 1) ink else w.style.get(.color);
        try c.addArc(x - d / 2, y - d / 2, d, d, 0, 360);
        try c.fillPath();
    }
}
