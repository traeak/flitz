// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Fonts that have all their weights in one file. Their outlines are for one of them, and tables say how far each point moves
//! towards the others. Only for TrueType outlines.

const std = @import("std");
const Raster = @import("Raster.zig");
const TrueType = @import("TrueType.zig");
const Variation = @This();

const Error = TrueType.Error;
const Point = Raster.Point;
const int = TrueType.int;
const slice = TrueType.slice;

/// What a font can be asked for. One that does not vary has nothing to choose from.
pub const Look = struct {
    weight: f32 = regular,
    is_italic: bool = false,
};
pub const regular = 400;
pub const bold = 700;

const most_axes = 16;
/// Of one glyph, with four that stand for its sides.
pub const most_points = 4096;

/// From -1 to 1 for each axis. 0 is what the outlines are for.
place: [most_axes]f32,
axis_count: usize,
/// These may be missing.
gvar: []const u8,
hvar: []const u8,

pub const Axis = struct {
    tag: [4]u8,
    least: f32,
    normal: f32,
    most: f32,

    pub fn is(a: Axis, tag: *const [4]u8) bool {
        return std.mem.eql(u8, &a.tag, tag);
    }
};

/// What the table "fvar" says.
pub const Axes = struct {
    fvar: []const u8,
    count: usize,

    pub fn init(fvar: []const u8) Error!Axes {
        const count = try int(u16, fvar, 8);
        if (most_axes < count or try int(u16, fvar, 10) < 20) return error.InvalidFont;
        const axes: Axes = .{ .fvar = fvar, .count = count };
        for (0..count) |i| {
            const a = try axes.at(i);
            if (a.normal < a.least or a.most < a.normal) return error.InvalidFont;
        }
        return axes;
    }

    pub fn at(axes: Axes, i: usize) Error!Axis {
        const from = try int(u16, axes.fvar, 4) + i * try int(u16, axes.fvar, 10);
        const record = try slice(axes.fvar, from, 16);
        return .{ .tag = record[0..4].*, .least = try long(record, 4), .normal = try long(record, 8), .most = try long(record, 12) };
    }

    pub fn find(axes: Axes, tag: *const [4]u8) ?Axis {
        for (0..axes.count) |i| {
            const a = axes.at(i) catch return null;
            if (a.is(tag)) return a;
        }
        return null;
    }

    /// The value on an axis for this look.
    pub fn valueFor(a: Axis, look: Look) f32 {
        if (a.is("wght")) return std.math.clamp(look.weight, a.least, a.most);
        if (look.is_italic) {
            if (a.is("ital")) return a.most;
            if (a.is("slnt") and a.least < 0) return a.least;
        } else {
            if (a.is("ital")) return a.least;
            if (a.is("slnt")) return std.math.clamp(0, a.least, a.most);
        }
        return a.normal;
    }

    pub fn hasItalic(axes: Axes) bool {
        if (axes.find("ital")) |a| if (a.least < a.most) return true;
        const slant = axes.find("slnt") orelse return false;
        return slant.least < 0;
    }

    pub const Instance = struct { name: u16, weight: f32 };

    /// One of those that have a name, if it is upright and differs from the usual look in nothing but its weight.
    pub fn instance(axes: Axes, i: usize) Error!?Instance {
        if (try int(u16, axes.fvar, 12) <= i) return null;
        const from = try int(u16, axes.fvar, 4) + axes.count * try int(u16, axes.fvar, 10) + i * try int(u16, axes.fvar, 14);
        var weight: ?f32 = null;
        for (0..axes.count) |k| {
            const a = try axes.at(k);
            const v = try long(axes.fvar, from + 4 + 4 * k);
            if (a.is("wght")) weight = std.math.clamp(v, a.least, a.most) else if (v != valueFor(a, .{})) return null;
        }
        return .{ .name = try int(u16, axes.fvar, from), .weight = weight orelse return null };
    }
    pub fn instanceCount(axes: Axes) usize {
        return int(u16, axes.fvar, 12) catch 0;
    }
};

fn long(data: []const u8, at: usize) Error!f32 {
    return @as(f32, @floatFromInt(try int(i32, data, at))) / 65536;
}
fn short(data: []const u8, at: usize) Error!f32 {
    return @as(f32, @floatFromInt(try int(i16, data, at))) / 16384;
}

/// Null if the font does not vary, or if its outlines are those for this look. The tables may be empty.
pub fn init(tables: struct { fvar: []const u8, avar: []const u8, gvar: []const u8, hvar: []const u8 }, look: Look) ?Variation {
    if (tables.fvar.len == 0 or tables.gvar.len == 0) return null;
    const axes = Axes.init(tables.fvar) catch return null;
    if ((int(u16, tables.gvar, 4) catch return null) != axes.count) return null;
    var v: Variation = .{ .place = @splat(0), .axis_count = axes.count, .gvar = tables.gvar, .hvar = tables.hvar };
    var is_default = true;
    var at: usize = 8;
    for (0..axes.count) |i| {
        const a = axes.at(i) catch return null;
        const value = Axes.valueFor(a, look);
        const part = if (value < a.normal)
            (value - a.normal) / (a.normal - a.least)
        else if (a.normal < value)
            (value - a.normal) / (a.most - a.normal)
        else
            0;
        v.place[i] = if (tables.avar.len == 0) part else bend(tables.avar, &at, part) catch part;
        if (v.place[i] != 0) is_default = false;
    }
    return if (is_default) null else v;
}

/// The table "avar" can put the weights at other distances. Goes on to the next axis.
fn bend(avar: []const u8, at: *usize, part: f32) Error!f32 {
    const count = try int(u16, avar, at.*);
    const pairs = try slice(avar, at.* + 2, 4 * @as(usize, count));
    at.* += 2 + pairs.len;
    var before: ?[2]f32 = null;
    for (0..count) |i| {
        const from = try short(pairs, 4 * i);
        const to = try short(pairs, 4 * i + 2);
        if (part == from) return to;
        if (part < from) {
            const b = before orelse return part;
            return b[1] + (to - b[1]) * (part - b[0]) / (from - b[0]);
        }
        before = .{ from, to };
    }
    return part;
}

/// How much counts of what is stored for one axis.
fn partOf(at: f32, start: f32, peak: f32, end: f32) f32 {
    if (peak == 0 or at == peak) return 1;
    // These are wrong, and to be ignored.
    if (peak < start or end < peak or (start < 0 and 0 < end)) return 1;
    if (at <= start or end <= at) return 0;
    return if (at < peak) (at - start) / (peak - start) else (end - at) / (end - peak);
}

// Outlines

pub const Work = struct {
    /// How far each point moves.
    moves: [most_points]Point,
    /// The same, of what is read now.
    now: [most_points]Point,
    is_known: [most_points]bool,
    shared: [most_points]u16,
    own: [most_points]u16,
};

/// Null stands for all points.
const Numbers = ?[]const u16;

fn readNumbers(data: []const u8, at: *usize, buffer: *[most_points]u16) Error!Numbers {
    var count: usize = try int(u8, data, at.*);
    at.* += 1;
    if (count == 0) return null;
    if (128 <= count) {
        count = (count & 127) << 8 | try int(u8, data, at.*);
        at.* += 1;
    }
    if (most_points < count) return error.InvalidFont;
    var i: usize = 0;
    var number: u16 = 0;
    while (i < count) {
        const head = try int(u8, data, at.*);
        at.* += 1;
        for (0..@min(count - i, @as(usize, head & 127) + 1)) |_| {
            if (128 <= head) {
                number +%= try int(u16, data, at.*);
                at.* += 2;
            } else {
                number +%= try int(u8, data, at.*);
                at.* += 1;
            }
            buffer[i] = number;
            i += 1;
        }
    }
    return buffer[0..count];
}

const Moves = struct {
    data: []const u8,
    at: usize,
    head: u8 = 0,
    left: usize = 0,

    fn next(m: *Moves) Error!f32 {
        if (m.left == 0) {
            m.head = try int(u8, m.data, m.at);
            m.at += 1;
            m.left = @as(usize, m.head & 63) + 1;
        }
        m.left -= 1;
        switch (m.head >> 6) {
            0 => {
                defer m.at += 1;
                return @floatFromInt(try int(i8, m.data, m.at));
            },
            1 => {
                defer m.at += 2;
                return @floatFromInt(try int(i16, m.data, m.at));
            },
            2 => return 0,
            else => {
                defer m.at += 4;
                return @floatFromInt(try int(i32, m.data, m.at));
            },
        }
    }
};

/// Fills in `w.moves` for these points and the four after them. `ends` is the last point of each contour, two bytes for
/// each. Points for which there is nothing go along with their neighbors in the same contour. The parts of a compound glyph
/// have none, and each is one point.
pub fn findMoves(v: *const Variation, glyph: u32, points: []const Point, ends: []const u8, w: *Work) Error!void {
    const total = points.len + 4;
    if (most_points < total) return error.InvalidFont;
    @memset(w.moves[0..total], .{ .x = 0, .y = 0 });
    const data = try v.dataOf(glyph);
    if (data.len == 0) return;
    const count = try int(u16, data, 0);
    var at: usize = try int(u16, data, 2);
    const shared: Numbers = if (count & 0x8000 != 0) try readNumbers(data, &at, &w.shared) else null;
    var head: usize = 4;
    for (0..count & 0xfff) |_| {
        const size = try int(u16, data, head);
        const index = try int(u16, data, head + 2);
        head += 4;
        const each = 2 * v.axis_count;
        const peaks = if (index & 0x8000 != 0) own: {
            defer head += each;
            break :own try slice(data, head, each);
        } else try slice(v.gvar, try int(u32, v.gvar, 8) + (index & 0xfff) * each, each);
        const reach: ?[]const u8 = if (index & 0x4000 != 0) own: {
            defer head += 2 * each;
            break :own try slice(data, head, 2 * each);
        } else null;
        var pos = at;
        at += size;
        var part: f32 = 1;
        for (v.place[0..v.axis_count], 0..) |here, i| {
            const peak = try short(peaks, 2 * i);
            part *= if (reach) |r|
                partOf(here, try short(r, 2 * i), peak, try short(r, each + 2 * i))
            else
                partOf(here, @min(0, peak), peak, @max(0, peak));
        }
        if (part == 0) continue;

        const numbers = if (index & 0x2000 != 0) try readNumbers(data, &pos, &w.own) else shared;
        const now = w.now[0..total];
        const known = w.is_known[0..total];
        @memset(now, .{ .x = 0, .y = 0 });
        @memset(known, numbers == null);
        for ([_]bool{ true, false }) |is_x| {
            var moves: Moves = .{ .data = data, .at = pos };
            for (0..if (numbers) |n| n.len else total) |i| {
                const move = try moves.next();
                const number = if (numbers) |n| n[i] else i;
                if (total <= number) continue;
                known[number] = true;
                if (is_x) now[number].x = move else now[number].y = move;
            }
            pos = moves.at;
        }
        if (numbers != null) {
            var start: usize = 0;
            for (0..ends.len / 2) |c| {
                const end = @as(usize, try int(u16, ends, 2 * c)) + 1;
                if (end < start or points.len < end) return error.InvalidFont;
                fillIn(points[start..end], now[start..end], known[start..end]);
                start = end;
            }
        }
        for (w.moves[0..total], now) |*to, move| {
            to.x += part * move.x;
            to.y += part * move.y;
        }
    }
}

fn dataOf(v: *const Variation, glyph: u32) Error![]const u8 {
    if (try int(u16, v.gvar, 12) <= glyph) return &.{};
    const is_long = try int(u16, v.gvar, 14) & 1 != 0;
    const g: usize = glyph;
    const start: usize, const end: usize = if (is_long)
        .{ try int(u32, v.gvar, 20 + 4 * g), try int(u32, v.gvar, 24 + 4 * g) }
    else
        .{ 2 * @as(usize, try int(u16, v.gvar, 20 + 2 * g)), 2 * @as(usize, try int(u16, v.gvar, 22 + 2 * g)) };
    if (end < start) return error.InvalidFont;
    return slice(v.gvar, try int(u32, v.gvar, 16) + start, end - start);
}

/// Of one contour, which is closed.
fn fillIn(points: []const Point, moves: []Point, known: []const bool) void {
    const first = std.mem.indexOfScalar(bool, known, true) orelse return;
    var before = first;
    while (true) {
        var after = before;
        while (true) {
            after = if (after + 1 == points.len) 0 else after + 1;
            if (known[after]) break;
        }
        var i = if (before + 1 == points.len) 0 else before + 1;
        while (i != after) : (i = if (i + 1 == points.len) 0 else i + 1) {
            moves[i] = .{
                .x = between(points[i].x, points[before].x, points[after].x, moves[before].x, moves[after].x),
                .y = between(points[i].y, points[before].y, points[after].y, moves[before].y, moves[after].y),
            };
        }
        before = after;
        if (before == first) return;
    }
}

/// How far something at `v` moves if what is at `a` and `b` does.
fn between(v: f32, a: f32, b: f32, move_a: f32, move_b: f32) f32 {
    if (a == b) return if (move_a == move_b) move_a else 0;
    if (b < a) return between(v, b, a, move_b, move_a);
    if (v <= a) return move_a;
    if (b <= v) return move_b;
    return move_a + (move_b - move_a) * (v - a) / (b - a);
}

// Widths

/// What is added to the width of a glyph. Null if only the outlines tell.
pub fn widthMove(v: *const Variation, glyph: u32) ?f32 {
    if (v.hvar.len == 0) return null;
    return v.findWidthMove(glyph) catch null;
}

fn findWidthMove(v: *const Variation, glyph: u32) Error!f32 {
    const store = try restOf(v.hvar, try int(u32, v.hvar, 4));
    const map_at = try int(u32, v.hvar, 8);
    var outer: usize = 0;
    var inner: usize = glyph;
    if (map_at != 0) {
        const map = try restOf(v.hvar, map_at);
        const is_long = try int(u8, map, 0) == 1;
        const kind = try int(u8, map, 1);
        const count: usize = if (is_long) try int(u32, map, 2) else try int(u16, map, 2);
        if (count == 0) return 0;
        const size: usize = (kind >> 4 & 3) + 1;
        var entry: usize = 0;
        for (try slice(map, (if (is_long) @as(usize, 6) else 4) + size * @min(glyph, count - 1), size)) |b| entry = entry << 8 | b;
        const bits: u5 = @intCast((kind & 15) + 1);
        outer = entry >> bits;
        inner = entry & (@as(usize, 1) << bits) - 1;
    }
    return v.stored(store, outer, inner);
}

fn restOf(data: []const u8, at: usize) Error![]const u8 {
    if (data.len < at) return error.InvalidFont;
    return data[at..];
}

/// A number from what is called an item variation store.
fn stored(v: *const Variation, store: []const u8, outer: usize, inner: usize) Error!f32 {
    if (try int(u16, store, 6) <= outer) return 0;
    const regions = try restOf(store, try int(u32, store, 2));
    if (try int(u16, regions, 0) != v.axis_count) return error.InvalidFont;
    const items = try restOf(store, try int(u32, store, 8 + 4 * outer));
    if (try int(u16, items, 0) <= inner) return 0;
    const word = try int(u16, items, 2);
    const count: usize = try int(u16, items, 4);
    const large: usize = @min(count, word & 0x7fff);
    // The first ones take twice as many bytes as the others.
    const size: usize = if (word & 0x8000 != 0) 2 else 1;
    var at = 6 + 2 * count + inner * size * (count + large);
    var total: f32 = 0;
    for (0..count) |i| {
        const bytes = if (i < large) 2 * size else size;
        const move: i32 = switch (bytes) {
            1 => try int(i8, items, at),
            2 => try int(i16, items, at),
            else => try int(i32, items, at),
        };
        at += bytes;
        const region = try slice(regions, 4 + 6 * v.axis_count * @as(usize, try int(u16, items, 6 + 2 * i)), 6 * v.axis_count);
        var part: f32 = 1;
        for (v.place[0..v.axis_count], 0..) |here, k|
            part *= partOf(here, try short(region, 6 * k), try short(region, 6 * k + 2), try short(region, 6 * k + 4));
        total += part * @as(f32, @floatFromInt(move));
    }
    return total;
}
