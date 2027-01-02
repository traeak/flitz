// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A bar with colors that run into each other, and a pin below each of them. The user adds a color with a click on the bar, moves
//! its pin, chooses another color with a double click on it, and removes it by dragging it away.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const ColorChooser = @import("ColorChooser.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const GradientInput = @This();

const Error = Widget.Error;

/// The box is around the bar.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol, .color = .gray75 };

/// Of the window for a color. Change it for another language.
pub var title: []const u8 = "Color";

pub const Stop = struct {
    /// From 0 to 1.
    at: f32,
    color: Color,
};

widget: Widget,
/// In their order. There is always one, and the user leaves two. Change them with setStops().
stops: std.ArrayList(Stop) = .empty,
/// The one that the user chose last.
current: usize = 0,
/// While the mouse holds a pin: all of them before that, and which one was chosen.
before: ?struct { stops: []const Stop, current: usize } = null,
/// It is so far away from the bar that it is gone when the mouse button goes up.
lifted: ?Stop = null,
/// Where in the pin the mouse holds it.
held_at: i32 = 0,

/// The one with a window for its color. It is not this one any more when it is destroyed.
var opened: ?*GradientInput = null;

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// From black to white. Calls back when the user has changed something, or chosen another color.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*GradientInput {
    const g = try app.gpa.create(GradientInput);
    g.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_left = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer g.widget.destroy();
    try g.stops.appendSlice(app.gpa, &.{ .{ .at = 0, .color = .black }, .{ .at = 1, .color = .white } });
    try parent.add(&g.widget);
    return g;
}

fn from(w: *Widget) *GradientInput {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const g = from(w);
    if (opened == g) opened = null;
    g.endDrag();
    g.stops.deinit(app.gpa);
    w.deinit();
    app.gpa.destroy(g);
}

/// Copies them, at least one. They may be in any order; of two at the same place the second one goes on. Does not call back.
pub fn setStops(g: *GradientInput, new: []const Stop) Error!void {
    std.debug.assert(0 < new.len);
    try g.stops.ensureTotalCapacity(app.gpa, new.len);
    g.endDrag();
    g.stops.clearRetainingCapacity();
    g.stops.appendSliceAssumeCapacity(new);
    for (g.stops.items) |*s| s.at = if (std.math.isNan(s.at)) 0 else std.math.clamp(s.at, 0, 1);
    std.mem.sort(Stop, g.stops.items, {}, isBefore);
    g.current = @min(g.current, new.len - 1);
    g.widget.redraw();
}

fn isBefore(_: void, a: Stop, b: Stop) bool {
    return a.at < b.at;
}

/// Of the current one, such as from a ColorInput beside it. Does not call back.
pub fn setColor(g: *GradientInput, to: Color) void {
    g.stops.items[g.current].color = to;
    g.widget.redraw();
}

/// Moves the current one, also past others. Does not call back.
pub fn moveTo(g: *GradientInput, at: f32) void {
    var s = g.stops.orderedRemove(g.current);
    s.at = std.math.clamp(at, 0, 1);
    g.insert(s);
}

pub fn value(g: *const GradientInput, at: f32) Color {
    return colorAt(g.stops.items, at);
}

/// The color at a place from 0 to 1. The stops must be in their order.
pub fn colorAt(stops: []const Stop, at: f32) Color {
    for (stops, 0..) |s, i| if (at < s.at) {
        if (i == 0) return s.color;
        const last = stops[i - 1];
        return last.color.lerp(s.color, (at - last.at) / (s.at - last.at));
    };
    return stops[stops.len - 1].color;
}

/// There must be room for it. It becomes the current one.
fn insert(g: *GradientInput, s: Stop) void {
    var i: usize = 0;
    while (i < g.stops.items.len and g.stops.items[i].at <= s.at) i += 1;
    g.stops.insertAssumeCapacity(i, s);
    g.current = i;
    g.widget.redraw();
}

fn add(g: *GradientInput, at: f32) Error!void {
    try g.stops.ensureUnusedCapacity(app.gpa, 1);
    g.insert(.{ .at = at, .color = g.value(at) });
}

fn endDrag(g: *GradientInput) void {
    if (g.before) |b| app.gpa.free(b.stops);
    g.before = null;
    g.lifted = null;
}

/// Waits until a color is chosen. This may call back, so do nothing after it.
fn ask(g: *GradientInput) void {
    if (opened != null) return;
    opened = g;
    const chosen = ColorChooser.ask(title, .{ .color = g.stops.items[g.current].color }, .{}) catch |err| failed: {
        app.fail(err);
        break :failed null;
    };
    if (opened != g) return;
    opened = null;
    const color = (chosen orelse return).color orelse return;
    if (color == g.stops.items[g.current].color) return;
    g.setColor(color);
    g.widget.tellChange();
}

// Places

/// Half as wide as a pin is.
fn half(w: *const Widget) i32 {
    return w.scaled(5);
}

fn pinHeight(w: *const Widget) i32 {
    return w.scaled(14);
}

fn measure(w: *const Widget) Error!Widget.Size {
    return .{ .w = w.scaled(200) + 2 * half(w), .h = w.scaled(22) + pinHeight(w) };
}

/// With its box. The pins need some room at both ends.
pub fn bar(g: *const GradientInput) Rectangle {
    const w = &g.widget;
    return .init(half(w), 0, @max(1, w.rect.w - 2 * half(w)), @max(1, w.rect.h - pinHeight(w)));
}

fn placeOf(g: *const GradientInput, at: f32) i32 {
    const r = g.bar();
    return r.x + @as(i32, @intFromFloat(@round(at * @as(f32, @floatFromInt(r.w - 1)))));
}

fn atPlace(g: *const GradientInput, x: i32) f32 {
    const r = g.bar();
    return std.math.clamp(@as(f32, @floatFromInt(x - r.x)) / @as(f32, @floatFromInt(@max(1, r.w - 1))), 0, 1);
}

/// The nearest pin at the mouse, and of two at the same place the current one.
fn pinAtMouse(g: *const GradientInput) ?usize {
    const w = &g.widget;
    if (app.current.y < g.bar().bottom()) return null;
    var best: ?usize = null;
    var least = half(w) + 1;
    for (g.stops.items, 0..) |s, i| {
        const away: i32 = @intCast(@abs(g.placeOf(s.at) - app.current.x));
        if (away < least or (away == least and i == g.current)) {
            least = away;
            best = i;
        }
    }
    return best;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(g: *GradientInput, e: Event) Error!bool {
    const w = &g.widget;
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            const old: @TypeOf(g.before) = .{ .stops = try app.gpa.dupe(Stop, g.stops.items), .current = g.current };
            g.endDrag();
            g.before = old;
            // The second click on the bar is for the pin that the first one has added.
            if (g.pinAtMouse() orelse if (0 < app.current.clicks) g.current else null) |i| {
                g.held_at = app.current.x - g.placeOf(g.stops.items[i].at);
                if (i == g.current) return true;
                g.current = i;
                w.redraw();
            } else {
                g.held_at = 0;
                try g.add(g.atPlace(app.current.x));
            }
            w.tellChange();
        },
        .drag => {
            if (g.before == null or app.current.is_click) return true;
            const far = w.scaled(24);
            const is_away = app.current.y < -far or w.rect.h + far <= app.current.y;
            if (is_away) {
                if (g.lifted != null or g.stops.items.len <= 2) return true;
                g.lifted = g.stops.orderedRemove(g.current);
                g.current = @min(g.current, g.stops.items.len - 1);
                w.redraw();
            } else {
                const at = g.atPlace(app.current.x - g.held_at);
                if (g.lifted) |s| {
                    g.lifted = null;
                    // It was there before, so there is room.
                    g.insert(.{ .at = at, .color = s.color });
                } else {
                    if (g.stops.items[g.current].at == at) return true;
                    g.moveTo(at);
                }
            }
            w.tellChange();
        },
        .release => {
            if (w.isPushed()) return true;
            if (g.before == null) return true;
            g.endDrag();
            if (app.current.clicks != 1) return true;
            g.ask();
        },
        .cancel => {
            const old = g.before orelse return false;
            // There was room for them.
            g.stops.clearRetainingCapacity();
            g.stops.appendSliceAssumeCapacity(old.stops);
            g.current = old.current;
            g.endDrag();
            w.redraw();
            w.tellChange();
        },
        .hide => {
            g.endDrag();
            return Widget.handleDefault(w, e);
        },
        .key => return g.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(g: *GradientInput) Error!bool {
    const w = &g.widget;
    const m = app.current.modifiers;
    if (m.alt or m.ctrl or m.meta) return false;
    // The one that is dragged may not be in the list now.
    if (g.before != null) return true;
    const here = g.stops.items[g.current];
    const last = g.stops.items.len - 1;
    const step: f32 = if (m.shift) 0.1 else 0.01;
    switch (app.current.key) {
        .left, .right => |key| {
            // Without the small errors of many steps.
            const to = std.math.clamp(@round((if (key == .left) here.at - step else here.at + step) * 1000) / 1000, 0, 1);
            if (to == here.at) return true;
            g.moveTo(to);
        },
        .up, .down, .home, .end => |key| {
            const to = switch (key) {
                .up => g.current -| 1,
                .down => @min(last, g.current + 1),
                .home => 0,
                else => last,
            };
            if (to == g.current) return true;
            g.current = to;
            w.redraw();
        },
        .insert => {
            // Between this one and the next, or the one before if it is the last.
            const other = g.stops.items[if (g.current < last) g.current + 1 else g.current -| 1];
            try g.add((here.at + other.at) / 2);
        },
        .delete, .backspace => {
            if (g.stops.items.len <= 2) return true;
            _ = g.stops.orderedRemove(g.current);
            g.current = @min(g.current, g.stops.items.len - 1);
            w.redraw();
        },
        .enter, .keypad_enter => {
            g.ask();
            return true;
        },
        else => {
            if (!std.mem.eql(u8, app.current.text, " ")) return false;
            g.ask();
            return true;
        },
    }
    w.tellChange();
    return true;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const g = from(w);
    try w.drawBackground(c);
    c.setStyle(w.style, w.flags);
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const all = g.bar();
    const box = w.style.get(.box);
    try box.draw(c, all);
    const r = box.inset(w.flags, all);
    var x = r.x;
    while (x < r.right()) : (x += 1) {
        c.color = g.value(g.atPlace(x)).lerp(back, fades);
        c.fillRect(.init(x, r.y, 1, r.h));
    }
    for (g.stops.items, 0..) |s, i| if (i != g.current) try g.drawPin(c, s, false, fades);
    // On top of the others, unless it is away.
    try g.drawPin(c, g.stops.items[g.current], g.lifted == null, fades);
}

fn drawPin(g: *GradientInput, c: *Canvas, s: Stop, is_current: bool, fades: f32) Error!void {
    const w = &g.widget;
    const back = w.style.get(.button_color);
    const x: f32 = @as(f32, @floatFromInt(g.placeOf(s.at))) + 0.5;
    const y: f32 = @floatFromInt(g.bar().bottom());
    const high: f32 = @floatFromInt(pinHeight(w));
    const wide: f32 = @floatFromInt(half(w));
    const thick: f32 = @floatFromInt(if (is_current) w.scaled(2) else 1);
    const edge = if (is_current and w.isFocused()) w.style.get(.selection_color) else w.style.get(.label_color);
    for ([_]Color{ edge, s.color }, [_]f32{ 0, thick }) |color, less| {
        c.color = color.lerp(back, fades);
        const side = wide - less;
        const shoulder = y + wide;
        try c.addVertex(x, y + 1.4 * less);
        try c.addVertex(x + side, shoulder + 0.4 * less);
        try c.addVertex(x + side, y + high - less);
        try c.addVertex(x - side, y + high - less);
        try c.addVertex(x - side, shoulder + 0.4 * less);
        try c.fillPath();
    }
}

test colorAt {
    const expectEqual = std.testing.expectEqual;
    const stops = [_]Stop{
        .{ .at = 0.25, .color = .rgb(0, 0, 0) },
        .{ .at = 0.75, .color = .rgb(200, 100, 0) },
        .{ .at = 0.75, .color = .rgb(9, 9, 9) },
    };
    try expectEqual(0, colorAt(&stops, 0).pixel());
    try expectEqual(Color.rgb(100, 50, 0), colorAt(&stops, 0.5));
    // A sharp edge.
    try expectEqual(Color.rgb(9, 9, 9), colorAt(&stops, 0.75));
    try expectEqual(Color.rgb(9, 9, 9), colorAt(&stops, 1));
}
