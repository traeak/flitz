// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Glyphs in colors, for emoji: layers of outlines with one color each or with gradients (the tables COLR and CPAL), or
//! pictures in PNG format (CBDT and CBLC, or sbix). Every access is bounds checked. Glyphs that are SVG files are not read,
//! and fonts that can vary are drawn as they are without that.

const std = @import("std");
const png = @import("png.zig");
const Raster = @import("Raster.zig");
const TrueType = @import("TrueType.zig");
const ColorFont = @This();

const Allocator = std.mem.Allocator;
const Transform = TrueType.Transform;
const int = TrueType.int;
const slice = TrueType.slice;
pub const Error = TrueType.Error || error{OutOfMemory};

colr: []const u8 = &.{},
cpal: []const u8 = &.{},
cblc: []const u8 = &.{},
cbdt: []const u8 = &.{},
sbix: []const u8 = &.{},
glyph_count: u32 = 0,

pub const Picture = struct {
    /// From the pen position to the top left.
    left: i32,
    top: i32,
    width: u32,
    height: u32,
    /// Alpha, red, green and blue, from the highest bits down. Premultiplied.
    pixels: []u32,
    /// If the color of the text is in it.
    takes_ink: bool = false,
};

/// Null if the font has no colors. The function finds a table by its name.
pub fn init(context: anytype, table: fn (@TypeOf(context), *const [4]u8) TrueType.Error![]const u8) ?ColorFont {
    var f: ColorFont = .{};
    if (table(context, "COLR")) |colr| if (table(context, "CPAL")) |cpal| {
        f.colr = colr;
        f.cpal = cpal;
    } else |_| {} else |_| {}
    if (table(context, "CBLC")) |cblc| if (table(context, "CBDT")) |cbdt| {
        f.cblc = cblc;
        f.cbdt = cbdt;
    } else |_| {} else |_| {}
    if (table(context, "sbix")) |sbix| if (table(context, "maxp")) |maxp| {
        f.sbix = sbix;
        f.glyph_count = int(u16, maxp, 4) catch 0;
    } else |_| {} else |_| {}
    return if (0 < f.colr.len + f.cblc.len + f.sbix.len) f else null;
}

/// Null if this glyph has no colors. The size is that of the em square in pixels. The ink is the color of the text, which
/// some glyphs have parts in.
pub fn draw(f: *const ColorFont, gpa: Allocator, font: *const TrueType, glyph: u32, size: f32, ink: u24) Error!?Picture {
    if (!(0 < size and size <= most_size)) return null;
    if (0 < f.colr.len) if (try f.drawLayers(gpa, font, glyph, size, ink)) |p| return p;
    if (try f.findStrike(glyph, size)) |s| return try drawPng(gpa, s, size);
    return null;
}

/// If there is something to draw in colors.
pub fn has(f: *const ColorFont, glyph: u32) bool {
    if (0 < f.colr.len) {
        if ((f.oldLayers(glyph) catch null) != null or (f.paintOf(glyph) catch null) != null) return true;
    }
    return (f.findStrike(glyph, 16) catch null) != null;
}

const most_size = 4096;
/// Of a side of the result, in pixels.
const most_pixels = 4096;

// Pictures

const Strike = struct {
    ppem: u16,
    png: []const u8,
    /// To the left edge, and up from the line to the top, or to the bottom for sbix.
    x: i32,
    y: i32,
    is_bottom: bool = false,
};

/// The smallest that is large enough, or else the largest.
fn isBetter(new: u16, old: ?Strike, size: f32) bool {
    const o = old orelse return true;
    const n: f32 = @floatFromInt(new);
    if (size <= @as(f32, @floatFromInt(o.ppem))) return size <= n and new < o.ppem;
    return o.ppem < new;
}

fn findStrike(f: *const ColorFont, glyph: u32, size: f32) TrueType.Error!?Strike {
    const id = std.math.cast(u16, glyph) orelse return null;
    var best: ?Strike = null;
    if (0 < f.cblc.len) for (0..@min(256, try int(u32, f.cblc, 4))) |i| {
        const record = try slice(f.cblc, 8 + 48 * i, 48);
        const ppem = record[45];
        if (id < try int(u16, record, 40) or try int(u16, record, 42) < id or ppem == 0 or !isBetter(ppem, best, size)) continue;
        if (try f.bitmapIn(record, id)) |s| best = s;
    };
    if (0 < f.sbix.len) for (0..@min(256, try int(u32, f.sbix, 4))) |i| {
        const start = try int(u32, f.sbix, 8 + 4 * i);
        const ppem = try int(u16, f.sbix, start);
        if (ppem == 0 or !isBetter(ppem, best, size)) continue;
        if (try f.sbixIn(start, id)) |s| best = s;
    };
    return best;
}

fn bitmapIn(f: *const ColorFont, record: []const u8, glyph: u16) TrueType.Error!?Strike {
    const list: usize = try int(u32, record, 0);
    for (0..try int(u32, record, 8)) |i| {
        const range = try slice(f.cblc, list + 8 * i, 8);
        const first = try int(u16, range, 0);
        if (glyph < first or try int(u16, range, 2) < glyph) continue;
        const at = list + try int(u32, range, 4);
        const index: usize = glyph - first;
        const format = try int(u16, f.cblc, at);
        const image_format = try int(u16, f.cblc, at + 2);
        var offset: usize = try int(u32, f.cblc, at + 4);
        var metrics: ?[]const u8 = null;
        switch (format) {
            1 => {
                const from = try int(u32, f.cblc, at + 8 + 4 * index);
                if (from == try int(u32, f.cblc, at + 12 + 4 * index)) return null;
                offset += from;
            },
            2 => {
                offset += index * try int(u32, f.cblc, at + 8);
                metrics = try slice(f.cblc, at + 12, 8);
            },
            3 => {
                const from = try int(u16, f.cblc, at + 8 + 2 * index);
                if (from == try int(u16, f.cblc, at + 10 + 2 * index)) return null;
                offset += from;
            },
            4 => {
                const count = try int(u32, f.cblc, at + 8);
                const k = try search(f.cblc, at + 12, 4, count, glyph) orelse continue;
                offset += try int(u16, f.cblc, at + 12 + 4 * k + 2);
            },
            5 => {
                metrics = try slice(f.cblc, at + 12, 8);
                const k = try search(f.cblc, at + 24, 2, try int(u32, f.cblc, at + 20), glyph) orelse continue;
                offset += k * try int(u32, f.cblc, at + 8);
            },
            else => return null,
        }
        const head: usize = switch (image_format) {
            17 => 5,
            18 => 8,
            19 => 0,
            else => return null,
        };
        const m = if (0 < head) try slice(f.cbdt, offset, head) else metrics orelse return null;
        return .{
            .ppem = record[45],
            .png = try slice(f.cbdt, offset + head + 4, try int(u32, f.cbdt, offset + head)),
            .x = try int(i8, m, 2),
            .y = try int(i8, m, 3),
        };
    }
    return null;
}

/// The index of the record that begins with this number. They are sorted.
fn search(data: []const u8, at: usize, stride: usize, count: u32, wanted: u16) TrueType.Error!?usize {
    var low: usize = 0;
    var high: usize = count;
    while (low < high) {
        const middle = low + (high - low) / 2;
        const v = try int(u16, data, at + stride * middle);
        if (v == wanted) return middle;
        if (v < wanted) low = middle + 1 else high = middle;
    }
    return null;
}

fn sbixIn(f: *const ColorFont, start: usize, glyph: u16) TrueType.Error!?Strike {
    var id = glyph;
    // One may be the same as another.
    for (0..4) |_| {
        if (f.glyph_count <= id) return null;
        const from = try int(u32, f.sbix, start + 4 + 4 * @as(usize, id));
        const to = try int(u32, f.sbix, start + 8 + 4 * @as(usize, id));
        if (to <= from) return null;
        const data = try slice(f.sbix, start + from, to - from);
        const kind = try slice(data, 4, 4);
        if (std.mem.eql(u8, kind, "dupe")) {
            id = try int(u16, data, 8);
            continue;
        }
        if (!std.mem.eql(u8, kind, "png ")) return null;
        return .{ .ppem = try int(u16, f.sbix, start), .png = data[8..], .x = try int(i16, data, 0), .y = try int(i16, data, 2), .is_bottom = true };
    }
    return null;
}

fn drawPng(gpa: Allocator, s: Strike, size: f32) Error!Picture {
    const image = png.decode(gpa, s.png) catch |err| return if (err == error.OutOfMemory) error.OutOfMemory else error.InvalidFont;
    defer image.deinit(gpa);
    const factor = size / @as(f32, @floatFromInt(s.ppem));
    const from_top = if (s.is_bottom) s.y + @as(i32, @intCast(image.height)) else s.y;
    const width = try sideOf(image.width, factor);
    const height = try sideOf(image.height, factor);
    const pixels = try gpa.alloc(u32, @as(usize, width) * height);
    errdefer gpa.free(pixels);
    try scaleTo(gpa, image, pixels, width, height);
    return .{ .left = scaled(s.x, factor), .top = -scaled(from_top, factor), .width = width, .height = height, .pixels = pixels };
}

fn sideOf(pixels: u32, factor: f32) Error!u32 {
    const v = @round(@as(f32, @floatFromInt(pixels)) * factor);
    return if (v <= most_pixels) @intFromFloat(@max(1, v)) else error.InvalidFont;
}

fn scaled(v: i32, factor: f32) i32 {
    return @intFromFloat(std.math.clamp(@round(@as(f32, @floatFromInt(v)) * factor), -1e6, 1e6));
}

/// How much of the old pixels goes into a new one.
const Weights = struct {
    first: u32,
    count: u32,
    start: usize,
};

/// The average of the area when it becomes smaller, and between the nearest pixels when it becomes larger.
fn weigh(gpa: Allocator, from: u32, to: u32, list: *std.ArrayList(f32)) error{OutOfMemory}![]Weights {
    const all = try gpa.alloc(Weights, to);
    errdefer gpa.free(all);
    const step = @as(f32, @floatFromInt(from)) / @as(f32, @floatFromInt(to));
    // Like a tent that is as wide as a pixel of the coarser side.
    const reach = @max(1, step);
    for (all, 0..) |*w, i| {
        const middle = (@as(f32, @floatFromInt(i)) + 0.5) * step;
        const low: u32 = @intFromFloat(@max(0, @floor(middle - reach)));
        const high: u32 = @intFromFloat(@min(@as(f32, @floatFromInt(from)), @ceil(middle + reach)));
        w.* = .{ .first = low, .count = high - low, .start = list.items.len };
        var sum: f32 = 0;
        for (low..high) |k| {
            const v = @max(0, 1 - @abs(@as(f32, @floatFromInt(k)) + 0.5 - middle) / reach);
            sum += v;
            try list.append(gpa, v);
        }
        for (list.items[w.start..]) |*v| v.* /= sum;
    }
    return all;
}

fn scaleTo(gpa: Allocator, image: png.Image, to: []u32, width: u32, height: u32) error{OutOfMemory}!void {
    var factors: std.ArrayList(f32) = .empty;
    defer factors.deinit(gpa);
    const across = try weigh(gpa, image.width, width, &factors);
    defer gpa.free(across);
    const down = try weigh(gpa, image.height, height, &factors);
    defer gpa.free(down);
    const rows = try gpa.alloc(Color, @as(usize, width) * image.height);
    defer gpa.free(rows);
    for (0..image.height) |y| for (across, rows[y * width ..][0..width]) |w, *out| {
        out.* = clear;
        for (factors.items[w.start..][0..w.count], w.first..) |factor, x| {
            const p = image.rgba[4 * (y * image.width + x) ..][0..4];
            // What cannot be seen has no color.
            const alpha = factor * @as(f32, @floatFromInt(p[3])) / 255;
            out.* += Color{ @floatFromInt(p[0]), @floatFromInt(p[1]), @floatFromInt(p[2]), 255 } * splat(alpha / 255);
        }
    };
    for (down, 0..) |w, y| for (to[y * width ..][0..width], 0..) |*out, x| {
        var sum = clear;
        for (factors.items[w.start..][0..w.count], w.first..) |factor, k| sum += rows[k * width + x] * splat(factor);
        out.* = pack(sum);
    };
}

// Layers

/// Red, green, blue and alpha up to 1. Premultiplied.
const Color = @Vector(4, f32);
const clear: Color = @splat(0);

fn splat(v: f32) Color {
    return @splat(v);
}

fn pack(c: Color) u32 {
    const alpha = std.math.clamp(c[3], 0, 1);
    var out: u32 = @as(u32, @intFromFloat(@round(alpha * 255))) << 24;
    inline for (.{ 16, 8, 0 }, 0..) |shift, i| out |= @as(u32, @intFromFloat(@round(std.math.clamp(c[i], 0, alpha) * 255))) << shift;
    return out;
}

/// The oldest kind: glyphs above each other, with one color each. The number of the first and how many.
fn oldLayers(f: *const ColorFont, glyph: u32) TrueType.Error!?[2]u32 {
    const id = std.math.cast(u16, glyph) orelse return null;
    const list = try int(u32, f.colr, 4);
    const k = try search(f.colr, list, 6, try int(u16, f.colr, 2), id) orelse return null;
    return .{ try int(u16, f.colr, list + 6 * k + 2), try int(u16, f.colr, list + 6 * k + 4) };
}

/// Where the paint of a glyph is in the table.
fn paintOf(f: *const ColorFont, glyph: u32) TrueType.Error!?usize {
    if (try int(u16, f.colr, 0) < 1) return null;
    const id = std.math.cast(u16, glyph) orelse return null;
    const list: usize = try int(u32, f.colr, 14);
    if (list == 0) return null;
    const k = try search(f.colr, list + 4, 6, try int(u32, f.colr, list), id) orelse return null;
    return list + try int(u32, f.colr, list + 4 + 6 * k + 2);
}

/// In font units, if the font tells.
fn clipOf(f: *const ColorFont, glyph: u32) TrueType.Error!?TrueType.Box {
    const at: usize = try int(u32, f.colr, 22);
    if (at == 0) return null;
    var low: usize = 0;
    var high: usize = try int(u32, f.colr, at + 1);
    while (low < high) {
        const middle = low + (high - low) / 2;
        const record = try slice(f.colr, at + 5 + 7 * middle, 7);
        if (glyph < try int(u16, record, 0)) high = middle else if (try int(u16, record, 2) < glyph) low = middle + 1 else {
            const box = try slice(f.colr, at + try int(u24, record, 4), 9);
            return .{ .x0 = try number(box, 1), .y0 = try number(box, 3), .x1 = try number(box, 5), .y1 = try number(box, 7) };
        }
    }
    return null;
}

fn number(data: []const u8, at: usize) TrueType.Error!f32 {
    return @floatFromInt(try int(i16, data, at));
}

/// 1 is 16384.
fn fraction(data: []const u8, at: usize) TrueType.Error!f32 {
    return try number(data, at) / 16384;
}

/// Not of 0xffff, which stands for the color of the text.
fn paletteColor(f: *const ColorFont, index: u16, alpha: f32) TrueType.Error!Color {
    if (try int(u16, f.cpal, 2) <= index) return error.InvalidFont;
    const first: usize = try int(u16, f.cpal, 12);
    const p = try slice(f.cpal, try int(u32, f.cpal, 8) + 4 * (first + index), 4);
    const a = std.math.clamp(alpha, 0, 1) * @as(f32, @floatFromInt(p[3])) / 255;
    return Color{ @floatFromInt(p[2]), @floatFromInt(p[1]), @floatFromInt(p[0]), 255 } * splat(a / 255);
}

fn drawLayers(f: *const ColorFont, gpa: Allocator, font: *const TrueType, glyph: u32, size: f32, ink: u24) Error!?Picture {
    const paint = try f.paintOf(glyph);
    const layers = if (paint == null) try f.oldLayers(glyph) orelse return null else null;
    var p: Painter = .{ .f = f, .gpa = gpa, .font = font, .ink = ink };
    defer p.raster.deinit(gpa);
    const box = found: {
        if (paint) |at| {
            if (try f.clipOf(glyph)) |clip| break :found clip;
            try p.measure(at, .{ .xx = 1, .yy = 1 }, 0);
        } else for (0..layers.?[1]) |i| {
            const layer = try f.oldLayer(layers.?[0] + i);
            if (try font.bounds(layer.glyph)) |b| p.include(b, .{ .xx = 1, .yy = 1 });
        }
        break :found p.box orelse return null;
    };
    const scale = size / font.units_per_em;
    const left = @floor(box.x0 * scale);
    const top = @floor(-box.y1 * scale);
    const width = @ceil(box.x1 * scale) - left;
    const height = @ceil(-box.y0 * scale) - top;
    if (!(@abs(left) < 1e6 and @abs(top) < 1e6 and width <= most_pixels and height <= most_pixels)) return error.InvalidFont;
    if (width < 1 or height < 1) return null;
    const area: Area = .{ .x = 0, .y = 0, .right = @intFromFloat(width), .bottom = @intFromFloat(height) };
    const out: Layer = try .init(gpa, area);
    defer out.deinit(gpa);
    const whole: Transform = .{ .xx = scale, .yy = -scale, .dx = -left, .dy = -top };
    if (paint) |at| try p.paint(at, whole, .{ .area = area }, out, 0) else for (0..layers.?[1]) |i| {
        const layer = try f.oldLayer(layers.?[0] + i);
        const mask = try p.maskOf(layer.glyph, whole, .{ .area = area }) orelse continue;
        defer mask.deinit(gpa);
        const color = try p.colorOf(layer.color, 1);
        try p.fill(mask, out, Solid{ .color = color });
    }
    const pixels = try gpa.alloc(u32, out.pixels.len);
    for (pixels, out.pixels) |*to, c| to.* = pack(c);
    return .{ .left = @intFromFloat(left), .top = @intFromFloat(top), .width = area.width(), .height = area.height(), .pixels = pixels, .takes_ink = p.takes_ink };
}

fn oldLayer(f: *const ColorFont, index: usize) TrueType.Error!struct { glyph: u16, color: u16 } {
    const at = try int(u32, f.colr, 8) + 4 * index;
    return .{ .glyph = try int(u16, f.colr, at), .color = try int(u16, f.colr, at + 2) };
}

/// Pixels of the result.
const Area = struct {
    x: u32,
    y: u32,
    right: u32,
    bottom: u32,

    fn width(a: Area) u32 {
        return a.right - a.x;
    }
    fn height(a: Area) u32 {
        return a.bottom - a.y;
    }
    fn count(a: Area) usize {
        return @as(usize, a.width()) * a.height();
    }
    /// Of a pixel that is inside.
    fn indexOf(a: Area, x: usize, y: usize) usize {
        return (y - a.y) * a.width() + (x - a.x);
    }
};

const Layer = struct {
    area: Area,
    pixels: []Color,

    fn init(gpa: Allocator, area: Area) error{OutOfMemory}!Layer {
        const l: Layer = .{ .area = area, .pixels = try gpa.alloc(Color, area.count()) };
        @memset(l.pixels, clear);
        return l;
    }
    fn deinit(l: Layer, gpa: Allocator) void {
        gpa.free(l.pixels);
    }
};

/// Where something is painted. Inside another one.
const Mask = struct {
    area: Area,
    /// Null for all of it.
    coverage: ?[]f32 = null,

    fn deinit(m: Mask, gpa: Allocator) void {
        if (m.coverage) |c| gpa.free(c);
    }
    fn at(m: Mask, x: usize, y: usize) f32 {
        return if (m.coverage) |c| c[m.area.indexOf(x, y)] else 1;
    }
};

const Solid = struct {
    color: Color,
    fn at(s: Solid, _: f32, _: f32) Color {
        return s.color;
    }
};

const Painter = struct {
    f: *const ColorFont,
    gpa: Allocator,
    font: *const TrueType,
    raster: Raster = .{},
    /// Of what was measured, in font units.
    box: ?TrueType.Box = null,
    /// Paints can use others, also themselves. This many pixels, or paints when measuring, are enough for all fonts.
    left: u64 = 1 << 30,
    ink: u24,
    takes_ink: bool = false,

    const deepest = 64;

    fn colorOf(p: *Painter, index: u16, alpha: f32) TrueType.Error!Color {
        if (index != 0xffff) return p.f.paletteColor(index, alpha);
        p.takes_ink = true;
        const a = std.math.clamp(alpha, 0, 1);
        return Color{ @floatFromInt(p.ink >> 16), @floatFromInt(p.ink >> 8 & 0xff), @floatFromInt(p.ink & 0xff), 255 } * splat(a / 255);
    }

    fn use(p: *Painter, amount: u64) TrueType.Error!void {
        if (p.left < amount) return error.InvalidFont;
        p.left -= amount;
    }

    fn include(p: *Painter, b: TrueType.Box, t: Transform) void {
        const c = corners(b, t);
        const old = p.box orelse {
            p.box = c;
            return;
        };
        p.box = .{ .x0 = @min(old.x0, c.x0), .y0 = @min(old.y0, c.y0), .x1 = @max(old.x1, c.x1), .y1 = @max(old.y1, c.y1) };
    }

    fn corners(b: TrueType.Box, t: Transform) TrueType.Box {
        const first = t.apply(.{ .x = b.x0, .y = b.y0 });
        var out: TrueType.Box = .{ .x0 = first.x, .y0 = first.y, .x1 = first.x, .y1 = first.y };
        for ([_]Raster.Point{ .{ .x = b.x1, .y = b.y0 }, .{ .x = b.x0, .y = b.y1 }, .{ .x = b.x1, .y = b.y1 } }) |corner| {
            const q = t.apply(corner);
            out = .{ .x0 = @min(out.x0, q.x), .y0 = @min(out.y0, q.y), .x1 = @max(out.x1, q.x), .y1 = @max(out.y1, q.y) };
        }
        return out;
    }

    /// All glyphs that are used for this.
    fn measure(p: *Painter, at: usize, t: Transform, depth: u32) TrueType.Error!void {
        if (deepest < depth) return error.InvalidFont;
        try p.use(1 << 12);
        const colr = p.f.colr;
        switch (try int(u8, colr, at)) {
            1 => for (0..try int(u8, colr, at + 1)) |i| try p.measure(try p.layerAt(at, i), t, depth + 1),
            10 => if (try p.font.bounds(try int(u16, colr, at + 4))) |b| p.include(b, t),
            11 => {
                const glyph = try int(u16, colr, at + 1);
                const other = try p.f.paintOf(glyph) orelse return;
                if (try p.f.clipOf(glyph)) |clip| p.include(clip, t) else try p.measure(other, t, depth + 1);
            },
            12...31 => try p.measure(at + try int(u24, colr, at + 1), t.compose(try p.change(at)), depth + 1),
            32 => {
                try p.measure(at + try int(u24, colr, at + 1), t, depth + 1);
                try p.measure(at + try int(u24, colr, at + 5), t, depth + 1);
            },
            else => {},
        }
    }

    fn layerAt(p: *Painter, at: usize, index: usize) TrueType.Error!usize {
        const colr = p.f.colr;
        const list: usize = try int(u32, colr, 18);
        const k = try int(u32, colr, at + 2) + index;
        if (list == 0 or try int(u32, colr, list) <= k) return error.InvalidFont;
        return list + try int(u32, colr, list + 4 + 4 * k);
    }

    /// What the paints from 12 to 31 do. The odd ones are those that can vary, and have the same at the start.
    fn change(p: *Painter, at: usize) TrueType.Error!Transform {
        const colr = p.f.colr;
        const kind = try int(u8, colr, at) & ~@as(u8, 1);
        if (kind == 12) {
            const m = at + try int(u24, colr, at + 4);
            var v: [6]f32 = undefined;
            for (&v, 0..) |*to, i| to.* = @as(f32, @floatFromInt(try int(i32, colr, m + 4 * i))) / 65536;
            return .{ .xx = v[0], .yx = v[1], .xy = v[2], .yy = v[3], .dx = v[4], .dy = v[5] };
        }
        const first = at + 4;
        if (kind == 14) return .{ .xx = 1, .yy = 1, .dx = try number(colr, first), .dy = try number(colr, first + 2) };
        const one: Transform = switch (kind) {
            16, 18 => .{ .xx = try fraction(colr, first), .yy = try fraction(colr, first + 2) },
            20, 22 => .{ .xx = try fraction(colr, first), .yy = try fraction(colr, first) },
            24, 26 => turn: {
                const angle = try fraction(colr, first) * std.math.pi;
                break :turn .{ .xx = @cos(angle), .yx = @sin(angle), .xy = -@sin(angle), .yy = @cos(angle) };
            },
            else => .{ .xx = 1, .yy = 1, .xy = -@tan(try fraction(colr, first) * std.math.pi), .yx = @tan(try fraction(colr, first + 2) * std.math.pi) },
        };
        // Those around a place that is not the origin have it at the end.
        const place = switch (kind) {
            18, 30 => first + 4,
            22, 26 => first + 2,
            else => return one,
        };
        const x = try number(colr, place);
        const y = try number(colr, place + 2);
        const there: Transform = .{ .xx = 1, .yy = 1, .dx = x, .dy = y };
        return there.compose(one).compose(.{ .xx = 1, .yy = 1, .dx = -x, .dy = -y });
    }

    /// The outline of a glyph within another mask. Null if there is nothing.
    fn maskOf(p: *Painter, glyph: u16, t: Transform, outer: Mask) Error!?Mask {
        return p.maskIn(try p.font.bounds(glyph) orelse return null, t, outer, glyph);
    }

    /// Of a box, if there is no glyph.
    fn maskIn(p: *Painter, box: TrueType.Box, t: Transform, outer: Mask, glyph: ?u16) Error!?Mask {
        const b = corners(box, t);
        const o = outer.area;
        const area: Area = .{
            .x = inside(@floor(b.x0), o.x, o.right),
            .y = inside(@floor(b.y0), o.y, o.bottom),
            .right = inside(@ceil(b.x1), o.x, o.right),
            .bottom = inside(@ceil(b.y1), o.y, o.bottom),
        };
        if (area.right <= area.x or area.bottom <= area.y) return null;
        try p.use(area.count());
        try p.raster.reset(p.gpa, area.width(), area.height());
        var moved = t;
        moved.dx -= @floatFromInt(area.x);
        moved.dy -= @floatFromInt(area.y);
        if (glyph) |g| try p.font.draw(g, moved, &p.raster) else {
            const around = [_]Raster.Point{ .{ .x = box.x0, .y = box.y0 }, .{ .x = box.x1, .y = box.y0 }, .{ .x = box.x1, .y = box.y1 }, .{ .x = box.x0, .y = box.y1 } };
            for (around, 0..) |from, i| p.raster.line(moved.apply(from), moved.apply(around[(i + 1) & 3]));
        }
        const row = try p.gpa.alloc(u8, area.width());
        defer p.gpa.free(row);
        const coverage = try p.gpa.alloc(f32, area.count());
        for (area.y..area.bottom) |y| {
            p.raster.coverage(@intCast(y - area.y), row);
            for (row, area.x..) |v, x| coverage[area.indexOf(x, y)] = @as(f32, @floatFromInt(v)) / 255 * outer.at(x, y);
        }
        return .{ .area = area, .coverage = coverage };
    }

    fn inside(v: f32, low: u32, high: u32) u32 {
        if (!(@as(f32, @floatFromInt(low)) < v)) return low;
        return if (v < @as(f32, @floatFromInt(high))) @intFromFloat(v) else high;
    }

    /// The brush tells the color of a place in the result.
    fn fill(p: *Painter, mask: Mask, out: Layer, brush: anytype) TrueType.Error!void {
        const a = mask.area;
        try p.use(a.count());
        for (a.y..a.bottom) |y| for (a.x..a.right) |x| {
            const cover = mask.at(x, y);
            if (cover == 0) continue;
            const c = brush.at(@as(f32, @floatFromInt(x)) + 0.5, @as(f32, @floatFromInt(y)) + 0.5) * splat(cover);
            const to = &out.pixels[out.area.indexOf(x, y)];
            to.* = c + to.* * splat(1 - c[3]);
        };
    }

    fn paint(p: *Painter, at: usize, t: Transform, mask: Mask, out: Layer, depth: u32) Error!void {
        if (deepest < depth) return error.InvalidFont;
        try p.use(1 << 12);
        const colr = p.f.colr;
        const kind = try int(u8, colr, at);
        switch (kind) {
            1 => for (0..try int(u8, colr, at + 1)) |i| try p.paint(try p.layerAt(at, i), t, mask, out, depth + 1),
            2, 3 => try p.fill(mask, out, Solid{ .color = try p.colorOf(try int(u16, colr, at + 1), try fraction(colr, at + 3)) }),
            4...9 => {
                const g = try Gradient.init(p, at, t) orelse return;
                defer p.gpa.free(g.stops);
                try p.fill(mask, out, g);
            },
            10 => {
                const m = try p.maskOf(try int(u16, colr, at + 4), t, mask) orelse return;
                defer m.deinit(p.gpa);
                try p.paint(at + try int(u24, colr, at + 1), t, m, out, depth + 1);
            },
            11 => {
                const glyph = try int(u16, colr, at + 1);
                const other = try p.f.paintOf(glyph) orelse return;
                const clip = try p.f.clipOf(glyph) orelse return p.paint(other, t, mask, out, depth + 1);
                const m = try p.maskIn(clip, t, mask, null) orelse return;
                defer m.deinit(p.gpa);
                try p.paint(other, t, m, out, depth + 1);
            },
            12...31 => try p.paint(at + try int(u24, colr, at + 1), t.compose(try p.change(at)), mask, out, depth + 1),
            32 => {
                const all: Mask = .{ .area = mask.area };
                try p.use(2 * mask.area.count());
                const below: Layer = try .init(p.gpa, mask.area);
                defer below.deinit(p.gpa);
                const above: Layer = try .init(p.gpa, mask.area);
                defer above.deinit(p.gpa);
                try p.paint(at + try int(u24, colr, at + 5), t, all, below, depth + 1);
                try p.paint(at + try int(u24, colr, at + 1), t, all, above, depth + 1);
                const mode = try int(u8, colr, at + 4);
                for (below.pixels, above.pixels) |*b, a| b.* = mix(mode, a, b.*);
                try p.fill(mask, out, Copy{ .layer = below });
            },
            else => return error.InvalidFont,
        }
    }
};

const Copy = struct {
    layer: Layer,
    fn at(c: Copy, x: f32, y: f32) Color {
        return c.layer.pixels[c.layer.area.indexOf(@intFromFloat(x), @intFromFloat(y))];
    }
};

const Stop = struct { at: f32, color: Color };

const Gradient = struct {
    /// Sorted, at least one.
    stops: []Stop,
    extend: u8,
    /// From the result to font units.
    back: Transform,
    shape: union(enum) {
        /// From where, and what to multiply with to get how far it is.
        linear: struct { x: f32, y: f32, dx: f32, dy: f32 },
        /// Between two circles.
        radial: struct { x: f32, y: f32, r: f32, dx: f32, dy: f32, dr: f32 },
        /// In turns, counterclockwise from three o'clock.
        sweep: struct { x: f32, y: f32, start: f32, end: f32 },
    },

    /// Null if nothing is painted.
    fn init(p: *Painter, start: usize, t: Transform) Error!?Gradient {
        const colr = p.f.colr;
        const kind = try int(u8, colr, start);
        const line = start + try int(u24, colr, start + 1);
        var v: [6]f32 = @splat(0);
        const count: usize = if (kind < 8) 6 else 4;
        for (v[0..count], 0..) |*to, i| to.* = try number(colr, start + 4 + 2 * i);
        const det = t.xx * t.yy - t.xy * t.yx;
        if (det == 0 or !std.math.isFinite(det)) return null;
        const back: Transform = .{
            .xx = t.yy / det,
            .xy = -t.xy / det,
            .yx = -t.yx / det,
            .yy = t.xx / det,
            .dx = (t.xy * t.dy - t.yy * t.dx) / det,
            .dy = (t.yx * t.dx - t.xx * t.dy) / det,
        };
        const shape: @FieldType(Gradient, "shape") = switch (kind) {
            4, 5 => shape: {
                // The colors go along the line to the second point, but only as far as that is at a right angle
                // to the line to the third.
                const px = v[5] - v[1];
                const py = -(v[4] - v[0]);
                const size = px * px + py * py;
                if (size == 0) return null;
                const k = ((v[2] - v[0]) * px + (v[3] - v[1]) * py) / size;
                const far = k * k * size;
                if (far == 0) return null;
                break :shape .{ .linear = .{ .x = v[0], .y = v[1], .dx = k * px / far, .dy = k * py / far } };
            },
            6, 7 => shape: {
                // No radius is negative.
                const r0: f32 = @floatFromInt(try int(u16, colr, start + 8));
                const r1: f32 = @floatFromInt(try int(u16, colr, start + 14));
                break :shape .{ .radial = .{ .x = v[0], .y = v[1], .r = r0, .dx = v[3] - v[0], .dy = v[4] - v[1], .dr = r1 - r0 } };
            },
            else => .{ .sweep = .{ .x = v[0], .y = v[1], .start = (v[2] / 16384 + 1) / 2, .end = (v[3] / 16384 + 1) / 2 } },
        };
        const stride: usize = if (kind & 1 == 0) 6 else 10;
        const n = try int(u16, colr, line + 1);
        if (n == 0) return null;
        const stops = try p.gpa.alloc(Stop, n);
        errdefer p.gpa.free(stops);
        for (stops, 0..) |*s, i| {
            const record = line + 3 + stride * i;
            s.* = .{ .at = try fraction(colr, record), .color = try p.colorOf(try int(u16, colr, record + 2), try fraction(colr, record + 4)) };
        }
        std.mem.sort(Stop, stops, {}, struct {
            fn less(_: void, a: Stop, b: Stop) bool {
                return a.at < b.at;
            }
        }.less);
        const extend = try int(u8, colr, line);
        if (extend != 0 and stops[0].at == stops[n - 1].at) {
            p.gpa.free(stops);
            return null;
        }
        return .{ .stops = stops, .extend = extend, .back = back, .shape = shape };
    }

    fn at(g: Gradient, x: f32, y: f32) Color {
        const p = g.back.apply(.{ .x = x, .y = y });
        switch (g.shape) {
            .linear => |l| return g.color((p.x - l.x) * l.dx + (p.y - l.y) * l.dy),
            .radial => |r| {
                // The largest circle between the two, or beyond them, that goes through this place.
                const px = p.x - r.x;
                const py = p.y - r.y;
                const a = r.dx * r.dx + r.dy * r.dy - r.dr * r.dr;
                const b = px * r.dx + py * r.dy + r.r * r.dr;
                const c = px * px + py * py - r.r * r.r;
                if (@abs(a) < 1e-3) {
                    if (b == 0) return clear;
                    const v = c / (2 * b);
                    return if (0 <= r.r + v * r.dr) g.color(v) else clear;
                }
                const root = b * b - a * c;
                if (root < 0) return clear;
                const one = (b + @sqrt(root)) / a;
                const two = (b - @sqrt(root)) / a;
                for ([_]f32{ @max(one, two), @min(one, two) }) |v| if (0 <= r.r + v * r.dr) return g.color(v);
                return clear;
            },
            .sweep => |s| {
                var turn = std.math.atan2(p.y - s.y, p.x - s.x) / (2 * std.math.pi);
                if (turn < 0) turn += 1;
                if (s.start == s.end) {
                    if (g.extend != 0) return clear;
                    return if (turn < s.start) g.stops[0].color else g.stops[g.stops.len - 1].color;
                }
                return g.color((turn - s.start) / (s.end - s.start));
            },
        }
    }

    fn color(g: Gradient, wanted: f32) Color {
        const first = g.stops[0];
        const last = g.stops[g.stops.len - 1];
        const length = last.at - first.at;
        var v = wanted;
        if (g.extend != 0 and 0 < length and std.math.isFinite(v)) {
            const n = (v - first.at) / length;
            const part = n - @floor(n);
            const is_back = g.extend == 2 and @mod(@floor(n), 2) == 1;
            v = first.at + length * if (is_back) 1 - part else part;
        }
        // Of several at the same place the first is for what is before it, and the last for the rest.
        // The colors between are mixed as they are stored, as browsers do.
        if (v < first.at) return first.color;
        for (g.stops[1..], g.stops[0 .. g.stops.len - 1]) |b, a| if (v < b.at) {
            const part = (v - a.at) / (b.at - a.at);
            return a.color * splat(1 - part) + b.color * splat(part);
        };
        return last.color;
    }
};

/// The ways to put one on the other, by their numbers in the table.
fn mix(mode: u8, s: Color, d: Color) Color {
    const not_s = splat(1 - s[3]);
    const not_d = splat(1 - d[3]);
    switch (mode) {
        0 => return clear,
        1 => return s,
        2 => return d,
        4 => return d + s * not_d,
        5 => return s * splat(d[3]),
        6 => return d * splat(s[3]),
        7 => return s * not_d,
        8 => return d * not_s,
        9 => return s * splat(d[3]) + d * not_s,
        10 => return d * splat(s[3]) + s * not_d,
        11 => return s * not_d + d * not_s,
        12 => return @min(splat(1), s + d),
        13...27 => {},
        else => return s + d * not_s,
    }
    if (s[3] <= 0 or d[3] <= 0) return s + d;
    const a = s / splat(s[3]);
    const b = d / splat(d[3]);
    var both: Color = undefined;
    if (24 <= mode) {
        both = switch (mode) {
            // Hue, saturation, color and lightness.
            24 => withLight(withRange(a, rangeOf(b)), lightOf(b)),
            25 => withLight(withRange(b, rangeOf(a)), lightOf(b)),
            26 => withLight(a, lightOf(b)),
            else => withLight(b, lightOf(a)),
        };
    } else inline for (0..3) |i| both[i] = mixPart(mode, a[i], b[i]);
    var out = s * not_d + d * not_s + both * splat(s[3] * d[3]);
    out[3] = s[3] + d[3] - s[3] * d[3];
    return out;
}

fn mixPart(mode: u8, s: f32, d: f32) f32 {
    return switch (mode) {
        13 => s + d - s * d,
        14 => mixPart(19, d, s),
        15 => @min(s, d),
        16 => @max(s, d),
        17 => if (d == 0) 0 else if (1 <= s) 1 else @min(1, d / (1 - s)),
        18 => if (1 <= d) 1 else if (s <= 0) 0 else 1 - @min(1, (1 - d) / s),
        19 => if (s <= 0.5) 2 * s * d else 1 - 2 * (1 - s) * (1 - d),
        20 => soft: {
            if (s <= 0.5) break :soft d - (1 - 2 * s) * d * (1 - d);
            const g = if (d <= 0.25) ((16 * d - 12) * d + 4) * d else @sqrt(d);
            break :soft d + (2 * s - 1) * (g - d);
        },
        21 => @abs(s - d),
        22 => s + d - 2 * s * d,
        else => s * d,
    };
}

fn lightOf(c: Color) f32 {
    return 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2];
}

fn rangeOf(c: Color) f32 {
    return @max(c[0], c[1], c[2]) - @min(c[0], c[1], c[2]);
}

fn withRange(c: Color, range: f32) Color {
    const low = @min(c[0], c[1], c[2]);
    const old = rangeOf(c);
    return if (old == 0) clear else (c - splat(low)) * splat(range / old);
}

fn withLight(c: Color, light: f32) Color {
    const out = c + splat(light - lightOf(c));
    const low = @min(out[0], out[1], out[2]);
    const high = @max(out[0], out[1], out[2]);
    const gray = splat(light);
    if (low < 0) return gray + (out - gray) * splat(light / (light - low));
    if (1 < high) return gray + (out - gray) * splat((1 - light) / (high - light));
    return out;
}

const testing = std.testing;

const TestFont = struct {
    font: TrueType,

    fn open(comptime name: []const u8) !TestFont {
        return .{ .font = try .init(@embedFile("testdata/" ++ name), 0) };
    }
    fn picture(t: *const TestFont, code: u21, size: f32, ink: u24) !Picture {
        return (try t.font.colors.?.draw(testing.allocator, &t.font, t.font.glyphIndex(code), size, ink)).?;
    }
};

fn pixelAt(p: Picture, x: i32, y: i32) u32 {
    const column = x - p.left;
    const line = y - p.top;
    if (column < 0 or line < 0 or p.width <= column or p.height <= line) return 0;
    return p.pixels[@as(usize, @intCast(line)) * p.width + @as(usize, @intCast(column))];
}

fn expectNear(wanted: u32, got: u32) !void {
    inline for (.{ 0, 8, 16, 24 }) |shift| {
        const a: i32 = @intCast(wanted >> shift & 0xff);
        const b: i32 = @intCast(got >> shift & 0xff);
        if (3 < @abs(a - b)) {
            std.debug.print("{x} is not {x}\n", .{ got, wanted });
            return error.TestUnexpectedResult;
        }
    }
}

// Every value here was also compared with what Chromium shows for this font.
test "layers and gradients" {
    const t: TestFont = try .open("emoji_colr.ttf");
    const red = 0xffff0000;
    const green = 0xff00ff00;
    const blue = 0xff0000ff;
    // Up from the baseline, in a glyph that is 100 pixels large.
    const Case = struct { u21, i32, i32, u32 };
    for ([_]Case{
        // The third layer is half white.
        .{ 0x1f600, 10, 10, 0xffff8080 },
        .{ 0x1f600, 40, 50, 0xff8080ff },
        .{ 0x1f600, 60, 50, blue },
        .{ 0x1f600, 90, 50, red },
        .{ 0x1f601, 2, 20, 0xfff90006 },
        .{ 0x1f601, 50, 20, 0xff7f0080 },
        .{ 0x1f601, 97, 20, 0xff0600f9 },
        // Above what the font says that it is cut off at.
        .{ 0x1f601, 50, 60, 0 },
        .{ 0x1f602, 50, 50, 0xfffc0003 },
        .{ 0x1f602, 75, 50, 0xff7e0081 },
        .{ 0x1f602, 2, 2, blue },
        // Half a turn counterclockwise from the right.
        .{ 0x1f603, 50, 90, red },
        .{ 0x1f603, 50, 10, blue },
        .{ 0x1f604, 25, 50, 0 },
        .{ 0x1f604, 75, 50, green },
        // The left half is at the bottom then.
        .{ 0x1f605, 80, 20, red },
        .{ 0x1f605, 80, 80, 0 },
        // Another glyph, half as large, with what cuts it off.
        .{ 0x1f606, 25, 10, 0xff7d0082 },
        .{ 0x1f606, 25, 40, blue },
        .{ 0x1f606, 80, 10, blue },
        // There and back.
        .{ 0x1f609, 12, 50, 0xff7f0080 },
        .{ 0x1f609, 25, 50, 0xff0500fa },
        .{ 0x1f609, 50, 50, 0xfffa0005 },
    }) |case| {
        const p = try t.picture(case[0], 100, 0x808080);
        defer testing.allocator.free(p.pixels);
        try testing.expect(!p.takes_ink);
        expectNear(case[3], pixelAt(p, case[1], -case[2] - 1)) catch |err| {
            std.debug.print("in {x} at {d}, {d}\n", .{ case[0], case[1], case[2] });
            return err;
        };
    }
}

test "the color of the text in a picture" {
    const t: TestFont = try .open("emoji_colr.ttf");
    const p = try t.picture(0x1f608, 100, 0x102030);
    defer testing.allocator.free(p.pixels);
    try testing.expect(p.takes_ink);
    try expectNear(0xff102030, pixelAt(p, 10, -10));
    try expectNear(0xff871018, pixelAt(p, 50, -50));
}

test "a glyph that contains itself" {
    const t: TestFont = try .open("emoji_colr.ttf");
    const f = t.font.colors.?;
    try testing.expectError(error.InvalidFont, f.draw(testing.allocator, &t.font, t.font.glyphIndex(0x1f607), 20, 0));
}

test "pictures of several sizes" {
    inline for (.{ "emoji_cbdt.ttf", "emoji_sbix.ttf" }) |name| {
        const t: TestFont = try .open(name);
        const f = t.font.colors.?;
        try testing.expectEqual(f.cbdt.len != 0, t.font.outlines == .none);
        // Two of the glyphs have one, and one that several characters are exchanged for.
        for ([_]u21{ 0x1f600, 0x1f601 }) |code| {
            const Case = struct { f32, u32, u32, i32, i32 };
            for ([_]Case{
                // The next larger one, or the largest. To the left edge and to the top.
                .{ 8, 8, 0xffff0000, 1, -6 },
                .{ 10, 10, 0xff00ff00, 1, -9 },
                .{ 16, 16, 0xff00ff00, 1, -14 },
                .{ 32, 32, 0xff0000ff, 1, -30 },
                .{ 64, 64, 0xff0000ff, 2, -60 },
            }) |case| {
                const p = try t.picture(code, case[0], 0);
                defer testing.allocator.free(p.pixels);
                try testing.expectEqual([_]i32{ case[3], case[4] }, .{ p.left, p.top });
                try testing.expectEqual([_]u32{ case[1], case[1] }, .{ p.width, p.height });
                const row = p.pixels[case[1] * (case[1] / 2) ..][0..case[1]];
                try testing.expectEqual(0, row[0]);
                try testing.expectEqual(case[2], row[case[1] - 1]);
                // Where it ends the color only becomes thinner.
                for (row) |v| try testing.expectEqual(v >> 24, @max(v >> 16 & 0xff, v >> 8 & 0xff, v & 0xff));
            }
        }
        const other = t.font.glyphIndex(0x1f602);
        // In one of them it is the same as another.
        try testing.expectEqual(f.sbix.len != 0, f.has(other));
        try testing.expect(!f.has(t.font.glyphIndex(0x1f603)));
        try testing.expectEqual(null, try f.draw(testing.allocator, &t.font, t.font.glyphIndex(0x1f603), 16, 0));
        for ([_]f32{ 0, -1, 1e9, std.math.inf(f32), std.math.nan(f32) }) |size|
            try testing.expectEqual(null, try f.draw(testing.allocator, &t.font, t.font.glyphIndex(0x1f600), size, 0));
    }
}

fn drawAll(font: *const TrueType) !void {
    const f = font.colors orelse return;
    for (0..40) |glyph| {
        _ = f.has(@intCast(glyph));
        const p = f.draw(testing.allocator, font, @intCast(glyph), 12, 0) catch |err| switch (err) {
            error.OutOfMemory => return err,
            error.InvalidFont => continue,
        } orelse continue;
        testing.allocator.free(p.pixels);
    }
}

test "broken pictures" {
    var random: std.Random.DefaultPrng = .init(1);
    const r = random.random();
    inline for (.{ "emoji_colr.ttf", "emoji_cbdt.ttf", "emoji_sbix.ttf" }) |name| {
        const good = @embedFile("testdata/" ++ name);
        const whole: TrueType = try .init(good, 0);
        // Each table cut off everywhere.
        inline for (.{ "colr", "cpal", "cblc", "cbdt", "sbix" }) |field| {
            const table = @field(whole.colors.?, field);
            for (0..table.len) |len| {
                var font = whole;
                @field(font.colors.?, field) = table[0..len];
                try drawAll(&font);
            }
        }
        var bytes = good.*;
        for (0..1500) |_| {
            bytes = good.*;
            const font: TrueType = try .init(&bytes, 0);
            inline for (.{ "colr", "cpal", "cblc", "cbdt", "sbix" }) |field| {
                const table = @field(font.colors.?, field);
                if (table.len != 0) {
                    const start = @intFromPtr(table.ptr) - @intFromPtr(&bytes);
                    for (0..2) |_| bytes[start + r.uintLessThan(usize, table.len)] = r.int(u8);
                }
            }
            try drawAll(&font);
        }
    }
}

test mix {
    const s: Color = .{ 0.5, 0, 0, 0.5 };
    const d: Color = .{ 0, 0.25, 0.75, 1 };
    const Case = struct { u8, Color };
    for ([_]Case{
        .{ 0, clear },
        .{ 1, s },
        .{ 2, d },
        .{ 3, .{ 0.5, 0.125, 0.375, 1 } },
        .{ 4, d },
        .{ 5, s },
        .{ 6, d * splat(0.5) },
        .{ 7, clear },
        .{ 8, d * splat(0.5) },
        .{ 9, .{ 0.5, 0.125, 0.375, 1 } },
        .{ 10, d * splat(0.5) },
        .{ 11, d * splat(0.5) },
        .{ 12, .{ 0.5, 0.25, 0.75, 1 } },
        // The rest first with red as it is, and then half of it.
        .{ 13, .{ 0.5, 0.25, 0.75, 1 } },
        .{ 14, .{ 0, 0.125, 0.625, 1 } },
        .{ 15, .{ 0, 0.125, 0.375, 1 } },
        .{ 16, .{ 0.5, 0.25, 0.75, 1 } },
        .{ 21, .{ 0.5, 0.25, 0.75, 1 } },
        .{ 23, .{ 0, 0.125, 0.375, 1 } },
    }) |case| {
        const got = mix(case[0], s, d);
        for (0..4) |i| testing.expectApproxEqAbs(@as([4]f32, case[1])[i], @as([4]f32, got)[i], 0.001) catch |err| {
            std.debug.print("mode {d}: {any}\n", .{ case[0], got });
            return err;
        };
    }
}
