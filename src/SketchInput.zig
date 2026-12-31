// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field to draw in with the mouse or a pen, such as for a signature. It keeps the lines and not a picture, so they are sharp at
//! any size.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const SketchInput = @This();

const Error = Widget.Error;

/// Lines without a color of their own have the text color.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

/// From the top left of the field, in pixels for labels of the normal size. With larger ones the sketch is larger, too.
pub const Point = struct {
    x: f32,
    y: f32,
    /// How hard the pen was pressed, from 0 to 1. For the mouse it is 1.
    pressure: f32 = 1,
};

/// The points are only valid until the sketch changes.
pub const Line = struct {
    points: []const Point,
    /// Where the pen was pressed as hard as possible.
    width: f32 = 2,
    color: ?Color = null,
};

pub const Tool = enum { draw, erase };

const Stroke = struct {
    /// Its points.
    first: usize,
    len: usize = 0,
    width: f32,
    color: ?Color,
    /// The steps that have made and removed it.
    made: u32,
    gone: ?u32 = null,
};

const Hold = struct {
    /// Where the eraser was. Null if it draws.
    eraser: ?Point = null,
    /// The number of steps before it.
    before: u32,
    /// The mouse has left the field.
    is_out: bool = false,
};

widget: Widget,
/// Of new lines.
width: f32 = 2,
color: ?Color = null,
/// The other end of a pen erases in any case.
tool: Tool = .draw,
/// A thin line to sign on.
has_line: bool = false,
points: std.ArrayList(Point) = .empty,
/// Also those that can only come back with undo() and redo().
strokes: std.ArrayList(Stroke) = .empty,
/// How many steps are seen, and how many there are.
step: u32 = 0,
steps: u32 = 0,
/// While the mouse button is down.
hold: ?Hold = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user has drawn or erased something, and for the keys that undo and clear.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*SketchInput {
    const s = try app.gpa.create(SketchInput);
    s.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .cursor = .cross,
        .when = .{ .changed = true },
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer s.widget.destroy();
    try parent.add(&s.widget);
    return s;
}

fn from(w: *Widget) *SketchInput {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const s = from(w);
    w.deinit();
    s.points.deinit(app.gpa);
    s.strokes.deinit(app.gpa);
    app.gpa.destroy(s);
}

// The lines

pub const Iterator = struct {
    sketch: *const SketchInput,
    i: usize = 0,

    pub fn next(it: *Iterator) ?Line {
        while (it.i < it.sketch.strokes.items.len) {
            const k = it.sketch.strokes.items[it.i];
            it.i += 1;
            if (it.sketch.isSeen(k)) return it.sketch.lineOf(k);
        }
        return null;
    }
};

/// Those that are seen, the oldest first. For saving them; add() takes them back.
pub fn lines(s: *const SketchInput) Iterator {
    return .{ .sketch = s };
}

fn lineOf(s: *const SketchInput, k: Stroke) Line {
    return .{ .points = s.points.items[k.first..][0..k.len], .width = k.width, .color = k.color };
}

fn isSeen(s: *const SketchInput, k: Stroke) bool {
    return k.made <= s.step and (k.gone == null or s.step < k.gone.?);
}

pub fn isEmpty(s: *const SketchInput) bool {
    var it = s.lines();
    return it.next() == null;
}

/// Copies a line, as if the user had drawn it. Does not call back.
pub fn add(s: *SketchInput, line: Line) Error!void {
    if (line.points.len == 0) return;
    s.hold = null;
    try s.points.ensureUnusedCapacity(app.gpa, line.points.len);
    try s.strokes.ensureUnusedCapacity(app.gpa, 1);
    s.beginStep();
    s.strokes.appendAssumeCapacity(.{ .first = s.points.items.len, .len = line.points.len, .width = line.width, .color = line.color, .made = s.step });
    s.points.appendSliceAssumeCapacity(line.points);
    s.widget.redraw();
}

/// Removes all lines. They come back with undo(). Does not call back.
pub fn clear(s: *SketchInput) void {
    s.hold = null;
    if (s.isEmpty()) return;
    s.beginStep();
    for (s.strokes.items) |*k| {
        if (k.gone == null) k.gone = s.step;
    }
    s.widget.redraw();
}

/// Removes all lines, and what undo() and redo() know. For another sketch.
pub fn reset(s: *SketchInput) void {
    s.hold = null;
    s.points.clearRetainingCapacity();
    s.strokes.clearRetainingCapacity();
    s.step = 0;
    s.steps = 0;
    s.widget.redraw();
}

/// Takes the last step back. False if there is none. Does not call back.
pub fn undo(s: *SketchInput) bool {
    if (s.step == 0 or s.hold != null) return false;
    s.step -= 1;
    s.widget.redraw();
    return true;
}

/// Does again what undo() took back.
pub fn redo(s: *SketchInput) bool {
    if (s.step == s.steps or s.hold != null) return false;
    s.step += 1;
    s.widget.redraw();
    return true;
}

/// What was taken back can't be done again after this.
fn beginStep(s: *SketchInput) void {
    s.forgetLater();
    s.step += 1;
    s.steps = s.step;
}

fn forgetLater(s: *SketchInput) void {
    s.steps = s.step;
    while (s.strokes.getLastOrNull()) |k| {
        if (k.made <= s.step) break;
        s.points.shrinkRetainingCapacity(k.first);
        _ = s.strokes.pop();
    }
    for (s.strokes.items) |*k| {
        if (k.gone != null and s.step < k.gone.?) k.gone = null;
    }
}

// Places

fn factor(w: *const Widget) f32 {
    return w.style.get(.label_size) / Style.normal_size;
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = w.scaled(300) + 1000 - inside.w, .h = w.scaled(120) + 1000 - inside.h };
}

fn field(w: *const Widget) Rectangle {
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// Where all of the lines are, with their widths. Null if there are none.
pub fn bounds(s: *const SketchInput) ?Box {
    var all: ?Box = null;
    var it = s.lines();
    while (it.next()) |line| {
        const b = boxOf(line.points, line.width / 2);
        all = if (all) |a| .{ .left = @min(a.left, b.left), .top = @min(a.top, b.top), .right = @max(a.right, b.right), .bottom = @max(a.bottom, b.bottom) } else b;
    }
    return all;
}

pub const Box = struct { left: f32, top: f32, right: f32, bottom: f32 };

fn boxOf(points: []const Point, around: f32) Box {
    var b: Box = .{ .left = points[0].x, .top = points[0].y, .right = points[0].x, .bottom = points[0].y };
    for (points[1..]) |p| b = .{ .left = @min(b.left, p.x), .top = @min(b.top, p.y), .right = @max(b.right, p.x), .bottom = @max(b.bottom, p.y) };
    return .{ .left = b.left - around, .top = b.top - around, .right = b.right + around, .bottom = b.bottom + around };
}

/// From the points to where they are drawn.
const Map = struct {
    scale: f32,
    x: f32,
    y: f32,

    /// With room for the soft edges.
    fn pixels(m: Map, b: Box) Rectangle {
        const x = whole(m.x + b.left * m.scale) - 1;
        const y = whole(m.y + b.top * m.scale) - 1;
        return .init(x, y, whole(m.x + b.right * m.scale) + 3 - x, whole(m.y + b.bottom * m.scale) + 3 - y);
    }
    fn whole(v: f32) i32 {
        return @intFromFloat(std.math.clamp(@floor(v), -(1 << 24), 1 << 24));
    }
    fn at(m: Map, p: Point) [2]f32 {
        return .{ m.x + p.x * m.scale, m.y + p.y * m.scale };
    }
};

fn ownMap(w: *const Widget) Map {
    const r = field(w);
    // The middle of a pixel, where the mouse is.
    return .{ .scale = factor(w), .x = @as(f32, @floatFromInt(r.x)) + 0.5, .y = @as(f32, @floatFromInt(r.y)) + 0.5 };
}

fn pointAtMouse(w: *const Widget) Point {
    const r = field(w);
    const f = factor(w);
    const x = std.math.clamp(app.current.x, r.x, @max(r.x, r.right() - 1)) - r.x;
    const y = std.math.clamp(app.current.y, r.y, @max(r.y, r.bottom() - 1)) - r.y;
    return .{ .x = @as(f32, @floatFromInt(x)) / f, .y = @as(f32, @floatFromInt(y)) / f, .pressure = std.math.clamp(app.current.pressure(), 0, 1) };
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(s: *SketchInput, e: Event) Error!bool {
    const w = &s.widget;
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            s.hold = .{ .before = s.step };
            const erases = s.tool == .erase or (app.current.pen != null and app.current.pen.?.is_eraser);
            if (erases) {
                s.hold.?.eraser = pointAtMouse(w);
                s.erase();
            } else {
                try s.beginLine(true);
                try s.extend();
            }
        },
        .drag => {
            const h = if (s.hold) |*h| h else return true;
            if (h.eraser != null) {
                s.erase();
                return true;
            }
            const is_out = !field(w).contains(app.current.x, app.current.y);
            // Not along the edge, but a new line where it comes back.
            if (is_out and h.is_out) return true;
            if (h.is_out) try s.beginLine(false);
            h.is_out = is_out;
            try s.extend();
        },
        .release => {
            if (w.isPushed()) return true;
            const h = s.hold orelse return true;
            s.hold = null;
            if (h.before != s.step) w.tellChange();
        },
        .cancel => {
            const h = s.hold orelse return false;
            s.hold = null;
            if (h.before != s.step) {
                s.step = h.before;
                s.forgetLater();
                w.redraw();
            }
        },
        .hide => {
            s.hold = null;
            return Widget.handleDefault(w, e);
        },
        .key => return s.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(s: *SketchInput) bool {
    const m = app.current.modifiers;
    if (m.alt or (m.meta and !m.command())) return false;
    if (s.hold != null) return true;
    if (m.command()) {
        const has_changed = switch (app.current.commandLetter() orelse return false) {
            'z' => if (m.shift) s.redo() else s.undo(),
            'y' => s.redo(),
            else => return false,
        };
        if (has_changed) s.widget.tellChange();
        return true;
    }
    if (m.shift or m.ctrl or (app.current.key != .delete and app.current.key != .backspace)) return false;
    if (s.isEmpty()) return true;
    s.clear();
    s.widget.tellChange();
    return true;
}

fn beginLine(s: *SketchInput, is_step: bool) Error!void {
    try s.strokes.ensureUnusedCapacity(app.gpa, 1);
    if (is_step) s.beginStep();
    s.strokes.appendAssumeCapacity(.{ .first = s.points.items.len, .width = s.width, .color = s.color, .made = s.step });
}

/// The last line goes on to the mouse.
fn extend(s: *SketchInput) Error!void {
    const w = &s.widget;
    const k = &s.strokes.items[s.strokes.items.len - 1];
    const p = pointAtMouse(w);
    if (0 < k.len and std.meta.eql(p, s.points.items[s.points.items.len - 1])) return;
    try s.points.append(app.gpa, p);
    k.len += 1;
    // Only its end is another now.
    const points = s.lineOf(k.*).points;
    w.redrawPart(ownMap(w).pixels(boxOf(points[points.len -| 3..], k.width / 2)));
}

/// How far away it still erases.
const eraser_size = 8;

/// All lines between the last place of the eraser and the mouse.
fn erase(s: *SketchInput) void {
    const h = &s.hold.?;
    const a = h.eraser.?;
    const b = pointAtMouse(&s.widget);
    h.eraser = b;
    var i: usize = 0;
    // The first step here removes those at the end that were undone.
    while (i < s.strokes.items.len) : (i += 1) {
        const k = s.strokes.items[i];
        if (!s.isSeen(k) or !touches(s.lineOf(k), a, b)) continue;
        if (h.before == s.step) s.beginStep();
        s.strokes.items[i].gone = s.step;
        s.widget.redraw();
    }
}

fn touches(line: Line, a: Point, b: Point) bool {
    const reach = eraser_size + line.width / 2;
    // In small steps, as the mouse can be fast.
    const n: usize = @intFromFloat(@min(10_000, @ceil(std.math.hypot(b.x - a.x, b.y - a.y) / 4)));
    for (0..n + 1) |i| {
        const t = if (n == 0) 0 else @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
        const p: Point = .{ .x = a.x + t * (b.x - a.x), .y = a.y + t * (b.y - a.y) };
        for (line.points, 0..) |to, k| {
            if (distance(p, line.points[k -| 1], to) <= reach) return true;
        }
    }
    return false;
}

/// From p to the straight line between a and b.
fn distance(p: Point, a: Point, b: Point) f32 {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const long = dx * dx + dy * dy;
    const t = if (long == 0) 0 else std.math.clamp(((p.x - a.x) * dx + (p.y - a.y) * dy) / long, 0, 1);
    return std.math.hypot(p.x - a.x - t * dx, p.y - a.y - t * dy);
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const s = from(w);
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color);
    const r = field(w);
    try c.pushClip(r);
    defer c.popClip();
    if (s.has_line) {
        const edge = w.scaled(12);
        c.color = ink.lerp(back, 0.6 + 0.4 * fades);
        c.fillRect(.init(r.x + edge, r.y + @divTrunc(3 * r.h, 4), r.w - 2 * edge, 1));
    }
    try s.paint(c, ownMap(w), ink, back, fades);
    if (w.isFocused()) c.focusRect(r.inset(1));
}

/// Draws the sketch in the middle of any place, such as in another widget or on paper. It is made smaller if there is not enough
/// room, but never larger. "ink" is for lines without a color.
pub fn drawIn(s: *const SketchInput, c: *Canvas, r: Rectangle, ink: Color) Error!void {
    const b = s.bounds() orelse return;
    if (r.isEmpty()) return;
    const wide: f32 = @floatFromInt(r.w);
    const high: f32 = @floatFromInt(r.h);
    const scale = @min(1, wide / (b.right - b.left), high / (b.bottom - b.top));
    try s.paint(c, .{
        .scale = scale,
        .x = @as(f32, @floatFromInt(r.x)) + (wide - (b.left + b.right) * scale) / 2,
        .y = @as(f32, @floatFromInt(r.y)) + (high - (b.top + b.bottom) * scale) / 2,
    }, ink, ink, 0);
}

fn paint(s: *const SketchInput, c: *Canvas, m: Map, ink: Color, back: Color, fades: f32) Error!void {
    const saved = c.line;
    defer c.line = saved;
    var it = s.lines();
    while (it.next()) |line| {
        // While the user draws only a small part is drawn again.
        if (!c.isVisible(m.pixels(boxOf(line.points, line.width / 2)))) continue;
        c.color = (line.color orelse ink).lerp(back, fades);
        try paintLine(c, m, line);
    }
}

/// Round, and as wide as the pen was pressed.
fn paintLine(c: *Canvas, m: Map, line: Line) Error!void {
    const p = line.points;
    const is_even = for (p) |one| {
        if (one.pressure != p[0].pressure) break false;
    } else true;
    var start = m.at(p[0]);
    for (p, 0..) |here, i| {
        c.line = .{ .width = widthAt(line.width, here.pressure) * m.scale, .cap = .round, .join = .round };
        const at = m.at(here);
        // Each point is the corner of a curve from the middle between it and the last one to the middle between it and the next one.
        const end = if (i + 1 < p.len) next: {
            const n = m.at(p[i + 1]);
            break :next [2]f32{ (at[0] + n[0]) / 2, (at[1] + n[1]) / 2 };
        } else at;
        if (i == 0 or i + 1 == p.len) {
            try c.addVertex(start[0], start[1]);
            try c.addVertex(end[0], end[1]);
        } else try c.addCurve(.{ start, between(start, at), between(end, at), end });
        start = end;
        if (!is_even) try c.strokePath();
    }
    if (is_even) try c.strokePath();
}

/// Two thirds of the way.
fn between(a: [2]f32, b: [2]f32) [2]f32 {
    return .{ a[0] + (b[0] - a[0]) * 2 / 3, a[1] + (b[1] - a[1]) * 2 / 3 };
}

/// Also a pen that is hardly pressed is seen.
fn widthAt(width: f32, pressure: f32) f32 {
    return width * (0.2 + 0.8 * pressure);
}

test distance {
    const same = std.testing.expectApproxEqAbs;
    const a: Point = .{ .x = 10, .y = 10 };
    const b: Point = .{ .x = 30, .y = 10 };
    try same(5, distance(.{ .x = 20, .y = 15 }, a, b), 1e-4);
    try same(5, distance(.{ .x = 6, .y = 13 }, a, b), 1e-4);
    try same(5, distance(.{ .x = 33, .y = 6 }, a, b), 1e-4);
    try same(5, distance(.{ .x = 13, .y = 14 }, a, a), 1e-4);
}
