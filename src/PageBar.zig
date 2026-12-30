// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The numbers of pages, for results and the like that are too many for one: 1 … 4 5 6 … 20. It shows as many as there is room
//! for, always with the first and the last one.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const PageBar = @This();

const Error = Widget.Error;

/// The current page has the selection colors, and the rest is like labels.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

widget: Widget,
/// Change these with setPages() and setValue().
pages: usize = 1,
/// The current one, from 0. The first one is shown as 1.
value: usize = 0,
/// How many numbers it should have room for if there are so many pages. See Widget.measure.
wanted_numbers: u8 = 7,
/// What is below the mouse, and where the mouse button went down.
hovered: ?usize = null,
pushed: ?usize = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user goes to another page, which is `value` then.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*PageBar {
    const b = try app.gpa.create(PageBar);
    b.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_left = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer b.widget.destroy();
    try parent.add(&b.widget);
    return b;
}

fn from(w: *Widget) *PageBar {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    w.deinit();
    app.gpa.destroy(b);
}

/// How many there are. The current one stays, or becomes the last one if it is gone. Does not call back.
pub fn setPages(b: *PageBar, n: usize) void {
    if (n == b.pages) return;
    b.pages = n;
    b.value = @min(b.value, n -| 1);
    b.hovered = null;
    b.pushed = null;
    b.widget.relayout();
    b.widget.redraw();
}

/// Does not call back.
pub fn setValue(b: *PageBar, to: usize) void {
    const new = @min(to, b.pages -| 1);
    if (new == b.value) return;
    b.value = new;
    b.widget.redraw();
}

/// This may call back, so do nothing after it.
fn choose(b: *PageBar, to: usize) void {
    const old = b.value;
    b.setValue(to);
    if (b.value != old) b.widget.tellChange();
}

// Places

pub const Place = union(enum) {
    /// The arrows at both ends.
    back,
    on,
    page: usize,
    /// Stands for these pages, up to the one before the second number.
    gap: [2]usize,
};

/// What is at one of so many places for numbers. Only with five or more there is room for the first one, the last one and gaps.
pub fn placeOf(pages: usize, value: usize, places: usize, i: usize) Place {
    if (pages <= places) return .{ .page = i };
    if (places < 5) return .{ .page = std.math.clamp(value -| places / 2, 0, pages - places) + i };
    const last = places - 1;
    if (i == 0) return .{ .page = 0 };
    if (i == last) return .{ .page = pages - 1 };
    if (value <= places - 4) return if (i == last - 1) .{ .gap = .{ i, pages - 1 } } else .{ .page = i };
    if (pages + 3 <= value + places) return if (i == 1) .{ .gap = .{ 1, pages - places + 2 } } else .{ .page = pages - places + i };
    const start = value - (places - 4) / 2;
    if (i == 1) return .{ .gap = .{ 1, start } };
    if (i == last - 1) return .{ .gap = .{ start + places - 4, pages - 1 } };
    return .{ .page = start + i - 2 };
}

/// As wide as the highest number, so that they stay where they are.
fn cellSize(w: *const Widget) Error!Widget.Size {
    const b = from(@constCast(w));
    const font = w.style.get(.label_font);
    const size = w.style.get(.label_size);
    const m = try app.fonts.metrics(font, size);
    const digits = std.math.log10_int(@max(1, b.pages)) + 1;
    const each = try app.fonts.advance(font, size, '0');
    const high = @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))) + w.scaled(6);
    return .{ .w = @max(high, @as(i32, @intFromFloat(@ceil(each * @as(f32, @floatFromInt(digits))))) + w.scaled(8)), .h = high };
}

fn measure(w: *const Widget) Error!Widget.Size {
    const b = from(@constCast(w));
    const cell = try cellSize(w);
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const n: i32 = @intCast(@min(@max(1, b.pages), @max(1, b.wanted_numbers)));
    return .{ .w = (n + 2) * cell.w + 1000 - inside.w, .h = cell.h + 1000 - inside.h };
}

/// How many places there are, with those for the arrows.
fn placesNow(b: *const PageBar, cell: Widget.Size) usize {
    const w = &b.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const room: usize = @intCast(@max(0, @divTrunc(r.w, cell.w) - 2));
    return @min(@max(1, room), b.pages) + 2;
}

fn placeAt(b: *const PageBar, places: usize, i: usize) Place {
    if (i == 0) return .back;
    if (i == places - 1) return .on;
    return placeOf(b.pages, b.value, places - 2, i - 1);
}

/// Before it is mirrored.
fn rectOf(b: *const PageBar, cell: Widget.Size, i: usize) Rectangle {
    const w = &b.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    return .init(r.x + @as(i32, @intCast(i)) * cell.w, r.y + @divTrunc(r.h - cell.h, 2), cell.w, cell.h);
}

/// The page that this leads to. Null if the user is there already, or there is none.
fn target(b: *const PageBar, place: Place) ?usize {
    const to = switch (place) {
        .back => b.value -| 1,
        .on => b.value + 1,
        .page => |i| i,
        // The middle of what is left out.
        .gap => |g| g[0] + (g[1] - 1 - g[0]) / 2,
    };
    return if (to == b.value or b.pages <= to) null else to;
}

/// The place at the mouse, if it leads to another page.
fn atMouse(b: *const PageBar) Error!?usize {
    const cell = try cellSize(&b.widget);
    const places = b.placesNow(cell);
    for (0..places) |i| {
        if (Widget.eventInside(b.widget.placed(b.rectOf(cell, i)))) return if (b.target(b.placeAt(places, i)) == null) null else i;
    }
    return null;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(b: *PageBar, e: Event) Error!bool {
    const w = &b.widget;
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .enter, .move => {
            b.setHovered(try b.atMouse());
            return Widget.handleDefault(w, e);
        },
        .leave, .hide => {
            b.setHovered(null);
            if (e == .hide) b.pushed = null;
            return Widget.handleDefault(w, e);
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            b.pushed = try b.atMouse();
            b.setHovered(b.pushed);
        },
        .drag => b.setHovered(if (try b.atMouse() == b.pushed) b.pushed else null),
        .release => {
            if (w.isPushed()) return true;
            const i = b.pushed orelse return true;
            b.pushed = null;
            if (try b.atMouse() != i) return true;
            const places = b.placesNow(try cellSize(w));
            const to = b.target(b.placeAt(places, i)) orelse return true;
            // Something else is at this place now.
            b.setHovered(null);
            b.choose(to);
        },
        .cancel => {
            if (b.pushed == null) return false;
            b.pushed = null;
            b.setHovered(null);
        },
        .key => {
            const m = app.current.modifiers;
            if (m.alt or m.ctrl or m.meta or m.shift) return false;
            const to = switch (app.readingKey()) {
                .left => b.value -| 1,
                .right => b.value + 1,
                .page_up => b.value -| 10,
                .page_down => b.value + 10,
                .home => 0,
                .end => b.pages -| 1,
                else => return false,
            };
            b.setHovered(null);
            // At the end nothing happens, as the focus would leave it otherwise.
            b.choose(to);
        },
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

fn setHovered(b: *PageBar, to: ?usize) void {
    if (to == b.hovered) return;
    b.hovered = to;
    b.widget.redraw();
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const b = from(w);
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.label_font);
    c.size = w.style.get(.label_size);
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.label_color).lerp(back, fades);
    const m = try app.fonts.metrics(c.font, c.size);
    const cell = try cellSize(w);
    const places = b.placesNow(cell);
    for (0..places) |i| {
        const place = b.placeAt(places, i);
        const r = w.placed(b.rectOf(cell, i));
        const is_current = switch (place) {
            .page => |p| p == b.value,
            else => false,
        };
        if (is_current) {
            c.color = w.style.get(.selection_color).lerp(back, fades);
            c.fillRect(r);
        } else if (i == b.hovered) {
            c.color = back.lerp(ink, 0.15);
            c.fillRect(r);
        }
        c.color = if (is_current) w.style.get(.selection_text_color) else if (b.target(place) == null) ink.lerp(back, 0.6) else ink;
        var buffer: [20]u8 = undefined;
        const text = switch (place) {
            .back, .on => {
                try drawArrow(c, r, (place == .on) != app.right_to_left);
                continue;
            },
            .page => |p| std.fmt.bufPrint(&buffer, "{d}", .{p + 1}) catch unreachable,
            .gap => "\u{2026}",
        };
        const x = @as(f32, @floatFromInt(r.x)) + (@as(f32, @floatFromInt(r.w)) - try c.textWidth(text)) / 2;
        const y = @as(f32, @floatFromInt(r.y)) + (@as(f32, @floatFromInt(r.h)) - m.ascent - m.descent) / 2 + m.ascent;
        try c.drawText(text, @round(x), @round(y));
        if (is_current and w.isFocused()) c.focusRect(r);
    }
}

fn drawArrow(c: *Canvas, r: Rectangle, to_right: bool) Error!void {
    const half = @as(f32, @floatFromInt(r.h)) / 5;
    const x = @as(f32, @floatFromInt(r.x)) + @as(f32, @floatFromInt(r.w)) / 2;
    const y = @as(f32, @floatFromInt(r.y)) + @as(f32, @floatFromInt(r.h)) / 2;
    const side: f32 = if (to_right) half else -half;
    try c.addVertex(x - side / 2, y - half);
    try c.addVertex(x + side / 2, y);
    try c.addVertex(x - side / 2, y + half);
    try c.fillPath();
}
