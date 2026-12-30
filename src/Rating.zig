// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A row of stars, for how good something is. The user sets it with the mouse or the keyboard, or it only shows a number, such as
//! what many people think on average.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Rating = @This();

const Error = Widget.Error;

/// The stars have the selection color, and follow the size of the label.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75, .selection_color = .rgb(0xe8, 0x9a, 0x00) };

widget: Widget,
/// How many there are. Call widget.relayout() after changing this.
stars: u8 = 5,
/// Change it with setValue(). 0 is for none.
value: f64 = 0,
/// The user gets multiples of this, which is 1 or a part of it such as 0.5.
step: f64 = 1,
/// If the user can go back to 0, by clicking on the value that there is already or with the keyboard.
can_clear: bool = true,
/// It only shows the value.
read_only: bool = false,
/// The value below the mouse. This is shown instead.
hovered: ?f64 = null,
/// The mouse button is down.
is_held: bool = false,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user has chosen another value, with the mouse when the button goes up.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*Rating {
    const k = try app.gpa.create(Rating);
    k.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_left = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer k.widget.destroy();
    try parent.add(&k.widget);
    return k;
}

fn from(w: *Widget) *Rating {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const k = from(w);
    w.deinit();
    app.gpa.destroy(k);
}

/// Between the steps, too, such as 3.7. Does not call back.
pub fn setValue(k: *Rating, to: f64) void {
    if (std.math.isNan(to)) return;
    const new = std.math.clamp(to, 0, k.most());
    if (new == k.value) return;
    k.value = new;
    k.widget.redraw();
}

fn most(k: *const Rating) f64 {
    return @floatFromInt(k.stars);
}

/// This may call back, so do nothing after it.
fn choose(k: *Rating, to: f64) void {
    const old = k.value;
    k.setValue(if (k.can_clear) to else @max(to, k.step));
    if (k.value != old) k.widget.tellChange();
}

/// So many steps. Dividing by a whole number gives the exact 0.3 instead of 3 * 0.1.
fn steps(k: *const Rating, n: f64) f64 {
    const parts = @round(1 / k.step);
    return if (@abs(parts * k.step - 1) < 1e-6) n / parts else n * k.step;
}

/// How many steps this is, which may be between two of them.
fn stepsIn(k: *const Rating, v: f64) f64 {
    const n = v / k.step;
    return if (@abs(n - @round(n)) < 1e-6) @round(n) else n;
}

// Places

const Sizes = struct { star: i32, gap: i32 };

pub fn sizesNow(k: *const Rating) Error!Sizes {
    const w = &k.widget;
    const m = try app.fonts.metrics(w.style.get(.label_font), w.style.get(.label_size));
    return .{ .star = @intFromFloat(@ceil(1.2 * (m.ascent + m.descent))), .gap = w.scaled(3) };
}

fn measure(w: *const Widget) Error!Widget.Size {
    const k = from(@constCast(w));
    const s = try k.sizesNow();
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const n: i32 = @max(1, k.stars);
    return .{ .w = n * s.star + (n - 1) * s.gap + 1000 - inside.w, .h = s.star + 1000 - inside.h };
}

/// Where a star is before it is mirrored.
fn place(k: *const Rating, s: Sizes, i: i32) Rectangle {
    const w = &k.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    return .init(r.x + i * (s.star + s.gap), r.y + @divTrunc(r.h - s.star, 2), s.star, s.star);
}

/// What a click there stands for. Null if that is above or below the stars, or behind them.
fn valueAtMouse(k: *const Rating) Error!?f64 {
    const w = &k.widget;
    const s = try k.sizesNow();
    const first = k.place(s, 0);
    if (app.current.y < first.y or first.bottom() <= app.current.y) return null;
    const x = (if (app.right_to_left) w.rect.w - 1 - app.current.x else app.current.x) - first.x;
    // In front of the first one is the lowest value while the mouse is held, so that this is easy to get.
    if (x < 0) return if (!k.is_held) null else if (k.can_clear) 0 else k.step;
    const i = @divTrunc(x, s.star + s.gap);
    if (k.stars <= i) return if (k.is_held) k.most() else null;
    const part = @min(1, @as(f64, @floatFromInt(x - i * (s.star + s.gap) + 1)) / @as(f64, @floatFromInt(s.star)));
    return k.steps(@ceil(k.stepsIn(@as(f64, @floatFromInt(i)) + part)));
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(k: *Rating, e: Event) Error!bool {
    const w = &k.widget;
    if (k.read_only) return Widget.handleDefault(w, e);
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .enter, .move => {
            k.setHovered(try k.valueAtMouse());
            return Widget.handleDefault(w, e);
        },
        .leave => {
            k.setHovered(null);
            return Widget.handleDefault(w, e);
        },
        .hide => {
            k.is_held = false;
            k.setHovered(null);
            return Widget.handleDefault(w, e);
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            k.setHovered(try k.valueAtMouse());
            k.is_held = k.hovered != null;
        },
        .drag => if (k.is_held) k.setHovered(try k.valueAtMouse()),
        .release => {
            if (w.isPushed() or !k.is_held) return true;
            const new = try k.valueAtMouse();
            k.is_held = false;
            k.setHovered(null);
            const to = new orelse return true;
            k.choose(if (to == k.value and app.current.is_click and k.can_clear) 0 else to);
        },
        .cancel => {
            if (!k.is_held) return false;
            k.is_held = false;
            k.setHovered(null);
        },
        .key => {
            const m = app.current.modifiers;
            if (m.alt or m.ctrl or m.meta) return false;
            const n = k.stepsIn(k.value);
            const to = switch (app.readingKey()) {
                .left => k.steps(@ceil(n) - 1),
                .right => k.steps(@floor(n) + 1),
                .home, .backspace, .delete => 0,
                .end => k.most(),
                else => digit: {
                    const text = app.current.text;
                    if (text.len != 1 or !std.ascii.isDigit(text[0]) or k.stars < text[0] - '0') return false;
                    break :digit @as(f64, @floatFromInt(text[0] - '0'));
                },
            };
            k.setHovered(null);
            k.choose(to);
        },
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

fn setHovered(k: *Rating, to: ?f64) void {
    if (to == k.hovered) return;
    k.hovered = to;
    k.widget.redraw();
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const k = from(w);
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const strong = w.style.get(.selection_color).lerp(back, fades);
    const pale = w.style.get(.label_color).lerp(back, 0.7 + 0.3 * fades);
    const s = try k.sizesNow();
    const shown = if (k.read_only) k.value else k.hovered orelse k.value;
    for (0..k.stars) |i| {
        const at = k.place(s, @intCast(i));
        const part = std.math.clamp(shown - @as(f64, @floatFromInt(i)), 0, 1);
        const wide: i32 = @intFromFloat(@round(part * @as(f64, @floatFromInt(at.w))));
        for ([_]Rectangle{ .init(at.x + wide, at.y, at.w - wide, at.h), .init(at.x, at.y, wide, at.h) }, [_]@TypeOf(pale){ pale, strong }) |half, color| {
            if (half.isEmpty()) continue;
            try c.pushClip(w.placed(half));
            defer c.popClip();
            c.color = color;
            try drawStar(c, w.placed(at));
        }
    }
    if (w.isFocused() and !k.read_only) {
        const last = k.place(s, @as(i32, k.stars) - 1);
        const first = k.place(s, 0);
        c.focusRect(w.placed(.init(first.x, first.y, last.right() - first.x, first.h)));
    }
}

fn drawStar(c: *Canvas, r: Rectangle) Error!void {
    const radius = @as(f32, @floatFromInt(r.w)) / 2;
    const x = @as(f32, @floatFromInt(r.x)) + radius;
    // Its lower points are not as far down as the upper one is up.
    const y = @as(f32, @floatFromInt(r.y)) + radius * 1.05;
    for (0..10) |i| {
        const angle = std.math.pi * @as(f32, @floatFromInt(i)) / 5;
        const far = if (i % 2 == 0) radius else radius * 0.45;
        try c.addVertex(x + far * @sin(angle), y - far * @cos(angle));
    }
    try c.fillPath();
}
