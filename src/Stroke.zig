// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Turns lines with a width into shapes that can be filled: a piece for each part, corner and end. They all go around
//! in the same direction, so that a Raster can take them together, and nothing is drawn twice where they overlap.

const std = @import("std");
const Point = @import("Raster.zig").Point;
const Stroke = @This();

pub const Error = error{OutOfMemory};

/// How paths are stroked.
pub const Line = struct {
    /// In units, whatever the matrix is. Zero gives lines that are one unit wide, and not antialiased at a scale of 1.
    width: f32 = 0,
    cap: Cap = .flat,
    join: Join = .miter,
    dashes: Dashes = .solid,

    /// The ends of lines, and of every dash. All but the flat ones add half the width there.
    pub const Cap = enum { flat, round, square };
    /// The corners. Very sharp ones are never mitered.
    pub const Join = enum { miter, round, bevel };
    pub const Dashes = union(enum) {
        solid,
        dash,
        dot,
        dash_dot,
        dash_dot_dot,
        /// In units, by turns of what is drawn and what is not. They begin again after the last one.
        lengths: []const f32,
    };

    /// In units.
    fn pattern(l: Line, buffer: *[6]f32) []const f32 {
        const w = if (0 < l.width) l.width else 1;
        // The caps make them longer.
        const dash, const dot, const gap = if (l.cap == .flat) .{ 3 * w, w, w } else .{ 2 * w, 0, 2 * w };
        buffer.* = .{ dash, gap, dot, gap, dot, gap };
        return switch (l.dashes) {
            .solid => &.{},
            .dash => buffer[0..2],
            .dot => buffer[2..4],
            .dash_dot => buffer[0..4],
            .dash_dot_dot => buffer[0..6],
            .lengths => |lengths| lengths,
        };
    }
};

/// One dash, or all of a line without them.
pub const Run = struct {
    /// In `points`.
    start: usize,
    end: usize,
    /// Its end is joined to its start.
    is_closed: bool = false,
    /// If a gap follows, and not the end of the line.
    is_cut: bool = false,
    /// Of the caps if there is only one point.
    direction: Point = .{ .x = 1, .y = 0 },
};

pub const Piece = struct {
    /// In `pieces`.
    start: usize,
    end: usize,
    /// The corners of what is around it.
    low: Point,
    high: Point,
};

/// The path without points that are at the same place.
path: std.ArrayList(Point) = .empty,
points: std.ArrayList(Point) = .empty,
runs: std.ArrayList(Run) = .empty,
/// The result of outline().
pieces: std.ArrayList(Point) = .empty,
list: std.ArrayList(Piece) = .empty,

pub fn deinit(s: *Stroke, gpa: std.mem.Allocator) void {
    s.path.deinit(gpa);
    s.points.deinit(gpa);
    s.runs.deinit(gpa);
    s.pieces.deinit(gpa);
    s.list.deinit(gpa);
}

pub fn clear(s: *Stroke) void {
    s.pieces.clearRetainingCapacity();
    s.list.clearRetainingCapacity();
}

/// Divides a line into its dashes. The points are in pixels, and `density` is how many of them a unit has.
pub fn divide(s: *Stroke, gpa: std.mem.Allocator, points: []const Point, is_closed: bool, line: Line, density: f32) Error!void {
    s.path.clearRetainingCapacity();
    s.points.clearRetainingCapacity();
    s.runs.clearRetainingCapacity();
    if (points.len < 2) return;
    var total: f64 = 0;
    for (points) |p| {
        if (0 < s.path.items.len) {
            const step = distance(s.path.getLast(), p);
            if (step < too_short) continue;
            total += step;
        }
        try s.path.append(gpa, p);
    }
    if (is_closed) {
        const first = s.path.items[0];
        while (1 < s.path.items.len and distance(s.path.getLast(), first) < too_short) _ = s.path.pop();
        if (1 < s.path.items.len) {
            total += distance(s.path.getLast(), first);
            try s.path.append(gpa, first);
        }
    }
    const path = s.path.items;

    var buffer: [6]f32 = undefined;
    const lengths = line.pattern(&buffer);
    var sum: f64 = 0;
    for (lengths) |v| sum += @max(0, v) * density;
    // Also not if there would be far more dashes than anyone can see.
    if (path.len < 2 or !(0.1 <= sum and total < 1e6)) {
        const closed = is_closed and 1 < path.len;
        try s.points.appendSlice(gpa, if (closed) path[0 .. path.len - 1] else path);
        return s.runs.append(gpa, .{ .start = 0, .end = s.points.items.len, .is_closed = closed });
    }

    var turn: usize = 0;
    var left: f64 = @max(0, lengths[0]) * density;
    var start: usize = 0;
    try s.points.append(gpa, path[0]);
    for (path[0 .. path.len - 1], path[1..]) |p, q| {
        const length = distance(p, q);
        var at: f64 = 0;
        while (left < length - at) {
            at += left;
            const here = between(p, q, at / length);
            if (turn % 2 == 0) {
                // Not twice if it is a dot, or if it ends where this part of the path begins.
                if (too_short <= distance(s.points.getLast(), here)) try s.points.append(gpa, here);
                try s.runs.append(gpa, .{ .start = start, .end = s.points.items.len, .is_cut = true, .direction = direction(p, q) });
            } else {
                start = s.points.items.len;
                try s.points.append(gpa, here);
            }
            turn += 1;
            left = @max(0, lengths[turn % lengths.len]) * density;
        }
        left -= length - at;
        if (turn % 2 == 0) try s.points.append(gpa, q);
    }
    if (turn % 2 == 1) {
        // Thin lines also have the pixel at their end, where another dash begins.
        if (0 < line.width or is_closed or 0 < left) return;
        try s.points.append(gpa, path[path.len - 1]);
        return s.runs.append(gpa, .{ .start = s.points.items.len - 1, .end = s.points.items.len });
    }
    if (is_closed and turn == 0) {
        _ = s.points.pop();
        return s.runs.append(gpa, .{ .start = 0, .end = s.points.items.len, .is_closed = true });
    }
    if (is_closed) {
        // It goes on in the first one, or touches it.
        const first = s.runs.orderedRemove(0);
        try s.points.ensureUnusedCapacity(gpa, first.end);
        s.points.appendSliceAssumeCapacity(s.points.items[1..first.end]);
        return s.runs.append(gpa, .{ .start = start, .end = s.points.items.len, .is_cut = true });
    }
    try s.runs.append(gpa, .{ .start = start, .end = s.points.items.len, .is_cut = left <= 0 });
}

/// Adds the pieces of a line to those that are there. The width must not be 0.
pub fn outline(s: *Stroke, gpa: std.mem.Allocator, points: []const Point, is_closed: bool, line: Line, density: f32) Error!void {
    try s.divide(gpa, points, is_closed, line, density);
    const half = line.width * density / 2;
    for (s.runs.items) |run| try s.outlineRun(gpa, s.points.items[run.start..run.end], run, line, half);
}

fn outlineRun(s: *Stroke, gpa: std.mem.Allocator, points: []const Point, run: Run, line: Line, half: f32) Error!void {
    const is_closed = run.is_closed;
    if (points.len == 1) {
        const d = run.direction;
        try s.addCap(gpa, points[0], d, line.cap, half);
        return s.addCap(gpa, points[0], .{ .x = -d.x, .y = -d.y }, line.cap, half);
    }
    const count = if (is_closed) points.len else points.len - 1;
    var before: ?Point = if (is_closed) direction(points[points.len - 1], points[0]) else null;
    for (0..count) |i| {
        const p = points[i];
        const q = points[(i + 1) % points.len];
        const d = direction(p, q);
        const n = across(d, half);
        try s.addPiece(gpa, &.{ plus(p, n), plus(q, n), minus(q, n), minus(p, n) });
        if (before) |b| try s.addJoin(gpa, p, b, d, line.join, half);
        before = d;
    }
    if (is_closed) return;
    const first = direction(points[0], points[1]);
    try s.addCap(gpa, points[0], .{ .x = -first.x, .y = -first.y }, line.cap, half);
    try s.addCap(gpa, points[points.len - 1], before.?, line.cap, half);
}

/// The directions have a length of 1.
fn addJoin(s: *Stroke, gpa: std.mem.Allocator, p: Point, before: Point, after: Point, join: Line.Join, half: f32) Error!void {
    const cross = before.x * after.y - before.y * after.x;
    const dot = before.x * after.x + before.y * after.y;
    if (0 < dot and @abs(cross) < 1e-4) return;
    // What is missing is on the outer side.
    const side = if (0 < cross) -half else half;
    const a = across(before, side);
    const b = across(after, side);
    if (join == .round) {
        const angle = std.math.acos(std.math.clamp(dot, -1, 1));
        return s.addSector(gpa, p, a, if (0 < cross) angle else -angle, half);
    }
    // As far as about ten times the width, like X11.
    const longest = 10;
    if (join == .miter and 2 < longest * longest * (1 + dot)) {
        const k = 1 / (1 + dot);
        const tip: Point = .{ .x = p.x + (a.x + b.x) * k, .y = p.y + (a.y + b.y) * k };
        return s.addPiece(gpa, &.{ p, plus(p, a), tip, plus(p, b) });
    }
    try s.addPiece(gpa, &.{ p, plus(p, a), plus(p, b) });
}

/// The direction is that away from the line.
fn addCap(s: *Stroke, gpa: std.mem.Allocator, p: Point, d: Point, cap: Line.Cap, half: f32) Error!void {
    const n = across(d, half);
    switch (cap) {
        .flat => {},
        .round => try s.addSector(gpa, p, n, -std.math.pi, half),
        .square => {
            const far: Point = .{ .x = p.x + d.x * half, .y = p.y + d.y * half };
            try s.addPiece(gpa, &.{ plus(p, n), plus(far, n), minus(far, n), minus(p, n) });
        },
    }
}

fn addSector(s: *Stroke, gpa: std.mem.Allocator, p: Point, from: Point, sweep: f32, radius: f32) Error!void {
    const step = stepFor(radius);
    const n: usize = @intFromFloat(@max(1, @ceil(@abs(sweep) / step)));
    var points: [2 + max_steps]Point = undefined;
    points[0] = p;
    for (points[1 .. n + 2], 0..) |*q, i| {
        const angle = sweep * @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
        const sin = @sin(angle);
        const cos = @cos(angle);
        q.* = .{ .x = p.x + from.x * cos - from.y * sin, .y = p.y + from.x * sin + from.y * cos };
    }
    try s.addPiece(gpa, points[0 .. n + 2]);
}

const max_steps = 1000;

/// The angle of the straight parts that a circle can be made of so that nobody sees them. In pixels.
pub fn stepFor(radius: f32) f32 {
    return @max(2 * std.math.pi / @as(f32, max_steps), std.math.acos(@max(0.5, 1 - 0.125 / @max(radius, 0.125))));
}

fn addPiece(s: *Stroke, gpa: std.mem.Allocator, points: []const Point) Error!void {
    var area: f32 = 0;
    var piece: Piece = .{ .start = s.pieces.items.len, .end = s.pieces.items.len + points.len, .low = points[0], .high = points[0] };
    for (points[1..]) |p| {
        piece.low = .{ .x = @min(piece.low.x, p.x), .y = @min(piece.low.y, p.y) };
        piece.high = .{ .x = @max(piece.high.x, p.x), .y = @max(piece.high.y, p.y) };
    }
    for (points[1 .. points.len - 1], points[2..]) |p, q| {
        area += (p.x - points[0].x) * (q.y - points[0].y) - (p.y - points[0].y) * (q.x - points[0].x);
    }
    try s.pieces.appendSlice(gpa, points);
    if (area < 0) std.mem.reverse(Point, s.pieces.items[piece.start..]);
    try s.list.append(gpa, piece);
}

/// In pixels.
const too_short = 1.0 / 256.0;

fn distance(p: Point, q: Point) f64 {
    return std.math.hypot(@as(f64, q.x) - p.x, @as(f64, q.y) - p.y);
}
fn between(p: Point, q: Point, t: f64) Point {
    return .{ .x = @floatCast(p.x + (@as(f64, q.x) - p.x) * t), .y = @floatCast(p.y + (@as(f64, q.y) - p.y) * t) };
}
fn direction(p: Point, q: Point) Point {
    const length = @max(1e-6, std.math.hypot(q.x - p.x, q.y - p.y));
    return .{ .x = (q.x - p.x) / length, .y = (q.y - p.y) / length };
}
fn across(d: Point, length: f32) Point {
    return .{ .x = -d.y * length, .y = d.x * length };
}
fn plus(p: Point, d: Point) Point {
    return .{ .x = p.x + d.x, .y = p.y + d.y };
}
fn minus(p: Point, d: Point) Point {
    return .{ .x = p.x - d.x, .y = p.y - d.y };
}
