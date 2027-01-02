// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A curve that goes from left to right through some points, such as how bright the parts of a picture shall be. The user drags the
//! points, adds one with a click, and removes one by dragging it out of the field.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const PointInput = @import("PointInput.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const CurveInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

/// Both are from 0 to 1.
pub const Point = struct {
    /// From the left.
    x: f32,
    /// From the bottom.
    y: f32,
};

/// The user cannot bring points closer together than this, and not past each other.
const least_gap = 0.002;

widget: Widget,
/// From left to right. There is always one, and the user leaves two. Change them with setPoints().
points: std.ArrayList(Point) = .empty,
/// The one that the user chose last.
current: usize = 0,
/// Without corners. It never goes above or below both of the points around it.
smooth: bool = true,
/// How many fields the lines behind it make in each direction. None if it is 0.
divisions: u8 = 4,
/// While the mouse holds a point: all of them before that, and which one was chosen.
before: ?struct { points: []const Point, current: usize } = null,
/// Where the point goes back to that is outside of the field now.
lifted: ?usize = null,
/// How far the mouse is from the middle of the point.
held_at: [2]i32 = .{ 0, 0 },

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// A straight line from the lower left to the upper right. Calls back when the user has changed it, or chosen another point.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*CurveInput {
    const k = try app.gpa.create(CurveInput);
    k.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer k.widget.destroy();
    try k.points.appendSlice(app.gpa, &.{ .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 1 } });
    try parent.add(&k.widget);
    return k;
}

fn from(w: *Widget) *CurveInput {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const k = from(w);
    k.endDrag();
    k.points.deinit(app.gpa);
    w.deinit();
    app.gpa.destroy(k);
}

/// Copies them, at least one, in any order. Does not call back.
pub fn setPoints(k: *CurveInput, new: []const Point) Error!void {
    std.debug.assert(0 < new.len);
    try k.points.ensureTotalCapacity(app.gpa, new.len);
    k.endDrag();
    k.points.clearRetainingCapacity();
    for (new) |p| k.points.appendAssumeCapacity(.{ .x = unit(p.x), .y = unit(p.y) });
    std.mem.sort(Point, k.points.items, {}, isBefore);
    k.current = @min(k.current, new.len - 1);
    k.widget.redraw();
}

fn unit(v: f32) f32 {
    return if (std.math.isNan(v)) 0 else std.math.clamp(v, 0, 1);
}

fn isBefore(_: void, a: Point, b: Point) bool {
    return a.x < b.x;
}

/// The current one, such as from fields beside it. It does not go past others. Does not call back.
pub fn moveTo(k: *CurveInput, to: Point) void {
    const room = k.roomFor(k.current, k.current + 1);
    const here = &k.points.items[k.current];
    // Two of them can be at the same place, and then there is no room.
    here.* = .{ .x = if (room[1] < room[0]) here.x else std.math.clamp(unit(to.x), room[0], room[1]), .y = unit(to.y) };
    k.widget.redraw();
}

/// Where a point can be that is before "next" and after the one before "i".
fn roomFor(k: *const CurveInput, i: usize, next: usize) [2]f32 {
    const all = k.points.items;
    return .{ if (0 < i) all[i - 1].x + least_gap else 0, if (next < all.len) all[next].x - least_gap else 1 };
}

/// How high the curve is at this place, both from 0 to 1.
pub fn value(k: *const CurveInput, x: f32) f32 {
    return valueAt(k.points.items, k.smooth, x);
}

/// The same for points that are in their order. Before the first one and after the last one it is as high as they are.
pub fn valueAt(points: []const Point, smooth: bool, x: f32) f32 {
    const i = for (points, 0..) |p, i| {
        if (x < p.x) break i;
    } else return points[points.len - 1].y;
    if (i == 0) return points[0].y;
    const a = points[i - 1];
    const b = points[i];
    const wide = b.x - a.x;
    const t = (x - a.x) / wide;
    if (!smooth) return a.y + t * (b.y - a.y);
    // Hermite's curve.
    const rise = wide * slope(points, i - 1);
    const fall = wide * slope(points, i);
    const y = a.y + t * (rise + t * (3 * (b.y - a.y) - 2 * rise - fall + t * (rise + fall - 2 * (b.y - a.y))));
    return std.math.clamp(y, @min(a.y, b.y), @max(a.y, b.y));
}

/// How steep a smooth curve is in a point. This is from "A simple method for monotonic interpolation in one dimension" by Steffen.
fn slope(points: []const Point, i: usize) f32 {
    const last = points.len - 1;
    if (last == 1) return steep(points, 0);
    if (i == 0 or i == last) {
        // It goes on like the part beside it, but bends a little.
        const beside, const after = if (i == 0) .{ 0, 1 } else .{ last - 1, last - 2 };
        const near = steep(points, beside);
        const part = width(points, beside) / (width(points, beside) + width(points, after));
        const p = near * (1 + part) - steep(points, after) * part;
        if (p * near <= 0) return 0;
        return if (2 * @abs(near) < @abs(p)) 2 * near else p;
    }
    const s0 = steep(points, i - 1);
    const s1 = steep(points, i);
    if (s0 * s1 <= 0) return 0;
    const h0 = width(points, i - 1);
    const h1 = width(points, i);
    const p = 2 * @min(@abs(s0), @abs(s1), @abs(s0 * h1 + s1 * h0) / (h0 + h1) / 2);
    return if (s0 < 0) -p else p;
}

/// From this point to the next.
fn width(points: []const Point, i: usize) f32 {
    return points[i + 1].x - points[i].x;
}

fn steep(points: []const Point, i: usize) f32 {
    const wide = width(points, i);
    return if (wide == 0) 0 else (points[i + 1].y - points[i].y) / wide;
}

fn endDrag(k: *CurveInput) void {
    if (k.before) |b| app.gpa.free(b.points);
    k.before = null;
    k.lifted = null;
}

// Places

/// Half as wide as a point is.
fn radius(w: *const Widget) i32 {
    return w.scaled(4);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const side = w.scaled(160);
    return .{ .w = side + 1000 - inside.w, .h = side + 1000 - inside.h };
}

/// Where the middle of a point can be.
pub fn field(k: *const CurveInput) Rectangle {
    const w = &k.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const d = radius(w) + 1;
    return .init(r.x + d, r.y + d, @max(1, r.w - 2 * d), @max(1, r.h - 2 * d));
}

/// Where this is seen.
pub fn place(k: *const CurveInput, p: Point) [2]i32 {
    const r = k.field();
    return .{
        r.x + @as(i32, @intFromFloat(@round(p.x * @as(f32, @floatFromInt(r.w - 1))))),
        r.bottom() - 1 - @as(i32, @intFromFloat(@round(p.y * @as(f32, @floatFromInt(r.h - 1))))),
    };
}

fn atMouse(k: *const CurveInput) Point {
    const r = k.field();
    const x: f32 = @floatFromInt(app.current.x - k.held_at[0] - r.x);
    const y: f32 = @floatFromInt(r.bottom() - 1 - (app.current.y - k.held_at[1]));
    return .{
        .x = unit(x / @as(f32, @floatFromInt(@max(1, r.w - 1)))),
        .y = unit(y / @as(f32, @floatFromInt(@max(1, r.h - 1)))),
    };
}

/// The nearest one, with some room around it as they are small.
fn pointAtMouse(k: *const CurveInput) ?usize {
    const far = radius(&k.widget) + k.widget.scaled(3);
    var least = far * far + 1;
    var best: ?usize = null;
    for (k.points.items, 0..) |p, i| {
        const at = k.place(p);
        const dx = app.current.x - at[0];
        const dy = app.current.y - at[1];
        const away = dx * dx + dy * dy;
        if (away < least) {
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

/// False if there is no room between the others.
fn add(k: *CurveInput, p: Point) Error!bool {
    var i: usize = 0;
    while (i < k.points.items.len and k.points.items[i].x <= p.x) i += 1;
    const room = k.roomFor(i, i);
    if (room[1] < room[0]) return false;
    try k.points.insert(app.gpa, i, p);
    k.current = i;
    k.moveTo(p);
    return true;
}

fn handleEvent(k: *CurveInput, e: Event) Error!bool {
    const w = &k.widget;
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            const old: @TypeOf(k.before) = .{ .points = try app.gpa.dupe(Point, k.points.items), .current = k.current };
            k.endDrag();
            k.before = old;
            k.held_at = .{ 0, 0 };
            if (k.pointAtMouse()) |i| {
                const at = k.place(k.points.items[i]);
                k.held_at = .{ app.current.x - at[0], app.current.y - at[1] };
                if (i == k.current) return true;
                k.current = i;
                w.redraw();
            } else if (!try k.add(k.atMouse())) {
                k.endDrag();
                return true;
            }
            w.tellChange();
        },
        .drag => {
            if (k.before == null or app.current.is_click) return true;
            const far = w.scaled(24);
            const x = app.current.x;
            const y = app.current.y;
            if (x < -far or y < -far or w.rect.w + far <= x or w.rect.h + far <= y) {
                if (k.lifted != null or k.points.items.len <= 2) return true;
                k.lifted = k.current;
                _ = k.points.orderedRemove(k.current);
                k.current = @min(k.current, k.points.items.len - 1);
                w.redraw();
            } else {
                const to = k.atMouse();
                if (k.lifted) |i| {
                    k.lifted = null;
                    // It was there before, so there is room.
                    k.points.insertAssumeCapacity(i, to);
                    k.current = i;
                }
                k.moveTo(to);
            }
            w.tellChange();
        },
        .release => if (!w.isPushed()) k.endDrag(),
        .cancel => {
            const old = k.before orelse return false;
            // There was room for them.
            k.points.clearRetainingCapacity();
            k.points.appendSliceAssumeCapacity(old.points);
            k.current = old.current;
            k.endDrag();
            w.redraw();
            w.tellChange();
        },
        .hide => {
            k.endDrag();
            return Widget.handleDefault(w, e);
        },
        .key => return k.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(k: *CurveInput) Error!bool {
    const w = &k.widget;
    const m = app.current.modifiers;
    if (m.alt or m.ctrl or m.meta) return false;
    // The one that is dragged may not be in the list now.
    if (k.before != null) return true;
    const here = k.points.items[k.current];
    const last = k.points.items.len - 1;
    const step: f32 = if (m.shift) 0.1 else 0.01;
    switch (app.current.key) {
        .left, .right, .up, .down => |key| {
            var to = here;
            switch (key) {
                .left => to.x = moved(here.x, -step),
                .right => to.x = moved(here.x, step),
                .up => to.y = moved(here.y, step),
                else => to.y = moved(here.y, -step),
            }
            k.moveTo(to);
            const now = k.points.items[k.current];
            if (now.x == here.x and now.y == here.y) return true;
        },
        .page_up, .page_down, .home, .end => |key| {
            const to = switch (key) {
                .page_up => k.current -| 1,
                .page_down => @min(last, k.current + 1),
                .home => 0,
                else => last,
            };
            if (to == k.current) return true;
            k.current = to;
            w.redraw();
        },
        .insert => {
            // On the curve, between this one and the next, or the one before if it is the last.
            const other = k.points.items[if (k.current < last) k.current + 1 else k.current -| 1];
            const x = (here.x + other.x) / 2;
            if (!try k.add(.{ .x = x, .y = k.value(x) })) return true;
        },
        .delete, .backspace => {
            if (k.points.items.len <= 2) return true;
            _ = k.points.orderedRemove(k.current);
            k.current = @min(k.current, k.points.items.len - 1);
            w.redraw();
        },
        else => return false,
    }
    w.tellChange();
    return true;
}

/// Without the small errors of many steps.
fn moved(v: f32, by: f32) f32 {
    return unit(@round((v + by) * 1000) / 1000);
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const k = from(w);
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color).lerp(back, fades);
    try c.pushClip(w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h)));
    defer c.popClip();
    const r = k.field();
    c.color = ink.lerp(back, 0.8);
    if (0 < k.divisions) for (0..@as(usize, k.divisions) + 1) |i| {
        const part = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(k.divisions));
        const at = k.place(.{ .x = part, .y = part });
        c.fillRect(.init(at[0], r.y, 1, r.h));
        c.fillRect(.init(r.x, at[1], r.w, 1));
    };
    const old = c.line;
    defer c.line = old;
    c.line = .{ .width = @floatFromInt(w.scaled(2)), .join = .round };
    c.color = ink;
    const high: f32 = @floatFromInt(r.h - 1);
    const low = @as(f32, @floatFromInt(r.bottom())) - 0.5;
    for (0..@intCast(r.w)) |i| {
        const x: f32 = @floatFromInt(i);
        const part = x / @as(f32, @floatFromInt(@max(1, r.w - 1)));
        try c.addVertex(@as(f32, @floatFromInt(r.x)) + x + 0.5, low - high * k.value(part));
    }
    try c.strokePath();
    const strong = if (w.isFocused()) w.style.get(.selection_color).lerp(back, fades) else ink;
    for (k.points.items, 0..) |p, i| {
        // While the point is away none is the current one.
        const is_current = i == k.current and k.lifted == null;
        try PointInput.drawDot(w, c, k.place(p), radius(w), is_current, if (is_current) strong else ink);
    }
}

test slope {
    const near = std.testing.expectApproxEqAbs;
    const Case = struct { [4]f32, [4]f32 };
    // Heights at 0, 0.1, 0.2 and 0.3, and how steep it is there.
    for ([_]Case{
        // The same in the other direction is the same curve upside down.
        .{ .{ 0, 0.1, 0.3, 0.6 }, .{ 0.5, 1.5, 2.5, 3.5 } },
        .{ .{ 0.6, 0.5, 0.3, 0 }, .{ -0.5, -1.5, -2.5, -3.5 } },
        // Flat where it turns around, and at the ends not steeper than twice what is beside them.
        .{ .{ 0, 0.1, 0, 0.5 }, .{ 2, 0, 0, 8 } },
        .{ .{ 0, 0.1, -0.4, -0.5 }, .{ 2, 0, -2, 0 } },
        // At the ends it does not turn around, too.
        .{ .{ 0, 0.01, 0.5, 0.51 }, .{ 0, 0.2, 0.2, 0 } },
    }) |case| {
        var points: [4]Point = undefined;
        for (&points, case[0], 0..) |*p, y, i| p.* = .{ .x = @as(f32, @floatFromInt(i)) / 10, .y = y };
        for (case[1], 0..) |wanted, i| try near(wanted, slope(&points, i), 0.0001);
    }
    // Nothing goes on through a step.
    const step = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 0.5, .y = 0.5 }, .{ .x = 0.5, .y = 0.5 }, .{ .x = 1, .y = 1 } };
    try near(0, slope(&step, 1), 0);
    try near(0, slope(&step, 2), 0);
}

test valueAt {
    const near = std.testing.expectApproxEqAbs;
    const points = [_]Point{ .{ .x = 0.1, .y = 0.2 }, .{ .x = 0.3, .y = 0.8 }, .{ .x = 0.5, .y = 0.8 }, .{ .x = 0.9, .y = 0 } };
    for ([_]bool{ false, true }) |smooth| {
        // Through the points, and straight before and after them.
        for (points) |p| try near(p.y, valueAt(&points, smooth, p.x), 0.0001);
        try near(0.2, valueAt(&points, smooth, 0), 0.0001);
        try near(0, valueAt(&points, smooth, 1), 0.0001);
        // Not above two points of the same height.
        try near(0.8, valueAt(&points, smooth, 0.4), 0.0001);
        // Two points are a straight line.
        try near(0.35, valueAt(points[0..2], smooth, 0.15), 0.0001);
        try near(0.2, valueAt(points[0..1], smooth, 0.7), 0.0001);
        // One above the other is a step.
        const steps = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 0.5, .y = 0.2 }, .{ .x = 0.5, .y = 0.7 }, .{ .x = 1, .y = 1 } };
        try near(0.7, valueAt(&steps, smooth, 0.5), 0.0001);
        try std.testing.expect(valueAt(&steps, smooth, 0.499) <= 0.2);
    }
    try near(0.35, valueAt(&points, false, 0.15), 0.0001);
    // It never turns around between two points, and has no corners.
    const more = [_]Point{ .{ .x = 0, .y = 0 }, .{ .x = 0.1, .y = 0.05 }, .{ .x = 0.2, .y = 0.9 }, .{ .x = 1, .y = 1 } };
    var last: f32 = 0;
    var last_step: f32 = 0;
    for (1..2001) |i| {
        const y = valueAt(&more, true, @as(f32, @floatFromInt(i)) / 2000);
        try std.testing.expect(last <= y);
        if (1 < i) try near(last_step, y - last, 0.0006);
        last_step = y - last;
        last = y;
    }
}
