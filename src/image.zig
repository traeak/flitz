// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Reads pictures: PNG, GIF, JPEG, BMP, PNM, XPM and XBM. What it is follows from the content, as the
//! names of files are often wrong about it.

const std = @import("std");
const bmp = @import("bmp.zig");
const gif = @import("gif.zig");
const jpeg = @import("jpeg.zig");
const png = @import("png.zig");
const pnm = @import("pnm.zig");
const xpm = @import("xpm.zig");
const Rectangle = @import("geometry.zig").Rectangle;

pub const Error = png.Error || gif.Error || jpeg.Error || bmp.Error || pnm.Error || xpm.Error || error{UnknownFormat};

pub const Image = struct {
    width: u32,
    height: u32,
    /// Four bytes per pixel, alpha not premultiplied.
    rgba: []u8,

    pub fn deinit(i: Image, gpa: std.mem.Allocator) void {
        gpa.free(i.rgba);
    }

    /// A copy of a part of it. That must not be empty, and all of it has to be inside.
    pub fn cropped(i: Image, gpa: std.mem.Allocator, r: Rectangle) error{OutOfMemory}!Image {
        const x: usize = @intCast(r.x);
        const w: usize = @intCast(r.w);
        const h: usize = @intCast(r.h);
        const out = try gpa.alloc(u8, 4 * w * h);
        for (0..h) |y| @memcpy(out[4 * y * w ..][0 .. 4 * w], i.rgba[4 * ((@as(usize, @intCast(r.y)) + y) * i.width + x) ..][0 .. 4 * w]);
        return .{ .width = @intCast(w), .height = @intCast(h), .rgba = out };
    }

    /// A turned copy.
    pub fn turned(i: Image, gpa: std.mem.Allocator, turn: Turn) error{OutOfMemory}!Image {
        const size = turn.apply(.{ .width = i.width, .height = i.height });
        const out = try gpa.alloc(u8, i.rgba.len);
        const from = std.mem.bytesAsSlice([4]u8, i.rgba);
        const to = std.mem.bytesAsSlice([4]u8, out);
        for (0..i.height) |y| for (0..i.width) |x| {
            to[turn.place(x, y, i.width, i.height)] = from[y * i.width + x];
        };
        return .{ .width = size.width, .height = size.height, .rgba = out };
    }

    /// A new picture, each pixel of which is what this one has at a place that goes from the start by so much for each step across and
    /// down. So it can be of another size and turned by any angle. Places are in pixels that have edges: the first one is from 0 to 1.
    /// It mixes four pixels, so use reduced() first if the steps are longer than two. It is transparent outside of this one.
    pub fn sampled(i: Image, gpa: std.mem.Allocator, size: Size, start: [2]f64, across: [2]f64, down: [2]f64) error{OutOfMemory}!Image {
        const out = try gpa.alloc(u8, 4 * @as(usize, size.width) * size.height);
        const ends = [2]f64{ @floatFromInt(i.width), @floatFromInt(i.height) };
        // How much of each a pixel of the result covers.
        const covers = [2]f64{ @max(1e-9, @abs(across[0]) + @abs(down[0])), @max(1e-9, @abs(across[1]) + @abs(down[1])) };
        for (0..size.height) |y| for (0..size.width) |x| {
            const to = out[4 * (y * size.width + x) ..][0..4];
            const right = @as(f64, @floatFromInt(x)) + 0.5;
            const below = @as(f64, @floatFromInt(y)) + 0.5;
            var low: [2]usize = undefined;
            var high: [2]usize = undefined;
            var part: [2]f32 = undefined;
            // Its edges are smooth.
            var seen: f64 = 1;
            for (0..2) |k| {
                const at = start[k] + right * across[k] + below * down[k];
                seen = @min(seen, @min(at, ends[k] - at) / covers[k] + 0.5);
                const from = std.math.clamp(at - 0.5, 0, ends[k] - 1);
                low[k] = @intFromFloat(@floor(from));
                high[k] = @min(low[k] + 1, @as(usize, @intFromFloat(ends[k])) - 1);
                part[k] = @floatCast(from - @floor(from));
            }
            if (seen <= 0) {
                to.* = @splat(0);
                continue;
            }
            var color: [3]f32 = @splat(0);
            var alpha: f32 = 0;
            for ([_]usize{ low[1], low[1], high[1], high[1] }, [_]usize{ low[0], high[0], low[0], high[0] }, [_]f32{
                (1 - part[0]) * (1 - part[1]), part[0] * (1 - part[1]), (1 - part[0]) * part[1], part[0] * part[1],
            }) |j, n, weight| {
                const s = i.rgba[4 * (j * i.width + n) ..][0..4];
                // The color of what is transparent does not count.
                const own = weight * @as(f32, @floatFromInt(s[3]));
                for (&color, s[0..3]) |*sum, v| sum.* += own * @as(f32, @floatFromInt(v));
                alpha += own;
            }
            for (to[0..3], color) |*v, sum| v.* = if (alpha <= 0) 0 else @intFromFloat(@min(255, @round(sum / alpha)));
            to[3] = @intFromFloat(@min(255, @round(alpha * @as(f32, @floatCast(@min(1, seen))))));
        };
        return .{ .width = size.width, .height = size.height, .rgba = out };
    }

    /// A copy whose sides are half as long for each level, and at least 1. Each pixel is the average of all that were
    /// there. For drawing it smaller than it is.
    pub fn reduced(i: Image, gpa: std.mem.Allocator, level: u5) error{OutOfMemory}!Image {
        const w = @max(1, i.width >> level);
        const h = @max(1, i.height >> level);
        const out = try gpa.alloc(u8, 4 * @as(usize, w) * h);
        for (0..h) |y| {
            const y0 = y * i.height / h;
            const y1 = (y + 1) * i.height / h;
            for (0..w) |x| {
                const x0 = x * i.width / w;
                const x1 = (x + 1) * i.width / w;
                var alpha: u64 = 0;
                var color: [3]u64 = @splat(0);
                for (y0..y1) |j| {
                    const row = i.rgba[4 * (j * i.width + x0) ..][0 .. 4 * (x1 - x0)];
                    for (0..x1 - x0) |k| {
                        const s = row[4 * k ..][0..4];
                        // The color of what is transparent does not count.
                        for (&color, s[0..3]) |*sum, part| sum.* += @as(u64, part) * s[3];
                        alpha += s[3];
                    }
                }
                const to = out[4 * (y * w + x) ..][0..4];
                for (to[0..3], color) |*part, sum| part.* = if (alpha == 0) 0 else @intCast((sum + alpha / 2) / alpha);
                to[3] = @intCast(alpha / ((x1 - x0) * (y1 - y0)));
            }
        }
        return .{ .width = w, .height = h, .rgba = out };
    }
};

/// Keeps the last copy that Image.reduced has made of a picture, so that it can be drawn often.
pub const Reduced = struct {
    image: ?Image = null,
    level: u5 = 0,

    /// Only valid until the next call. At level 0 it is the picture itself.
    pub fn get(r: *Reduced, gpa: std.mem.Allocator, from: Image, level: u5) error{OutOfMemory}!Image {
        if (level == 0) return from;
        if (r.image) |i| if (r.level == level) return i;
        const new = try from.reduced(gpa, level);
        r.forget(gpa);
        r.* = .{ .image = new, .level = level };
        return new;
    }

    /// Call this if the picture is another one, and at the end.
    pub fn forget(r: *Reduced, gpa: std.mem.Allocator) void {
        if (r.image) |i| i.deinit(gpa);
        r.image = null;
    }
};

/// By quarters, with or without a mirror. These are the numbers that Exif has for them.
pub const Turn = enum(u8) {
    none = 1,
    /// Left and right change places.
    mirror = 2,
    half = 3,
    /// Top and bottom do.
    flip = 4,
    /// At the diagonal from the top left.
    transpose = 5,
    /// Clockwise.
    right = 6,
    /// At the other diagonal.
    transverse = 7,
    left = 8,

    pub fn apply(t: Turn, s: Size) Size {
        return switch (t) {
            .none, .mirror, .half, .flip => s,
            .transpose, .right, .transverse, .left => .{ .width = s.height, .height = s.width },
        };
    }

    /// If it is seen as in a mirror.
    pub fn isMirrored(t: Turn) bool {
        return switch (t) {
            .none, .half, .right, .left => false,
            .mirror, .flip, .transpose, .transverse => true,
        };
    }

    /// Which pixel of the result this one is. The size is that before turning.
    pub fn place(t: Turn, x: usize, y: usize, w: usize, h: usize) usize {
        return switch (t) {
            .none => y * w + x,
            .mirror => y * w + (w - 1 - x),
            .half => (h - 1 - y) * w + (w - 1 - x),
            .flip => (h - 1 - y) * w + x,
            .transpose => x * h + y,
            .right => x * h + (h - 1 - y),
            .transverse => (w - 1 - x) * h + (h - 1 - y),
            .left => (w - 1 - x) * h + y,
        };
    }

    /// The same for a point, where pixels have edges.
    pub fn point(t: Turn, x: f64, y: f64, w: f64, h: f64) [2]f64 {
        return switch (t) {
            .none => .{ x, y },
            .mirror => .{ w - x, y },
            .half => .{ w - x, h - y },
            .flip => .{ x, h - y },
            .transpose => .{ y, x },
            .right => .{ h - y, x },
            .transverse => .{ h - y, w - x },
            .left => .{ y, w - x },
        };
    }

    /// Both, one after the other.
    pub fn then(first: Turn, second: Turn) Turn {
        const p = first.point(1, 0, 2, 3);
        const s = first.apply(.{ .width = 2, .height = 3 });
        const wanted = second.point(p[0], p[1], @floatFromInt(s.width), @floatFromInt(s.height));
        const size = second.apply(s);
        // Where the top edge goes tells which one it is.
        const q = first.point(0, 0, 2, 3);
        const corner = second.point(q[0], q[1], @floatFromInt(s.width), @floatFromInt(s.height));
        for (std.enums.values(Turn)) |t| {
            if (std.meta.eql(t.apply(.{ .width = 2, .height = 3 }), size) and std.meta.eql(t.point(1, 0, 2, 3), wanted) and std.meta.eql(t.point(0, 0, 2, 3), corner)) return t;
        }
        unreachable;
    }
};

pub const Size = struct {
    width: u32,
    height: u32,

    /// A small file can claim to be huge.
    pub fn isTooLarge(s: Size) bool {
        return most_pixels < @as(u64, s.width) * s.height;
    }
};

/// For Image.reduced, if a picture is drawn with this part of its width and height. Drawing mixes four pixels, which is
/// enough for half the size. Below that some would be left out.
pub fn levelFor(part: f64) u5 {
    var level: u5 = 0;
    while (level < 24 and part * @as(f64, @floatFromInt(@as(u32, 2) << level)) <= 1) level += 1;
    return level;
}

/// Pictures with more are refused.
pub const most_pixels = 40_000_000;

pub const Format = enum { png, gif, jpeg, bmp, pnm, xpm, xbm };

/// The first few bytes are enough, unless there is a long comment.
pub fn formatOf(bytes: []const u8) ?Format {
    if (std.mem.startsWith(u8, bytes, "\x89PNG")) return .png;
    if (std.mem.startsWith(u8, bytes, "GIF8")) return .gif;
    if (std.mem.startsWith(u8, bytes, "\xff\xd8\xff")) return .jpeg;
    if (std.mem.startsWith(u8, bytes, "BM") and bmp.sizeOf(bytes) != null) return .bmp;
    if (pnm.sizeOf(bytes) != null) return .pnm;
    return switch (xpm.kindOf(bytes) orelse return null) {
        .xpm => .xpm,
        .xbm => .xbm,
    };
}

/// Only looks at the header. Null if there is none.
pub fn sizeOf(bytes: []const u8) ?Size {
    switch (formatOf(bytes) orelse return null) {
        .png => {
            if (bytes.len < 24) return null;
            return .{ .width = std.mem.readInt(u32, bytes[16..20], .big), .height = std.mem.readInt(u32, bytes[20..24], .big) };
        },
        .gif => return gif.sizeOf(bytes),
        .jpeg => return jpeg.sizeOf(bytes),
        .bmp => return bmp.sizeOf(bytes),
        .pnm => return pnm.sizeOf(bytes),
        .xpm => return xpm.sizeOf(bytes),
        .xbm => return xpm.bitmapSizeOf(bytes),
    }
}

pub fn decode(gpa: std.mem.Allocator, bytes: []const u8) Error!Image {
    return switch (formatOf(bytes) orelse return error.UnknownFormat) {
        .png => png.decode(gpa, bytes),
        .gif => gif.decode(gpa, bytes),
        .jpeg => jpeg.decode(gpa, bytes),
        .bmp => bmp.decode(gpa, bytes),
        .pnm => pnm.decode(gpa, bytes),
        .xpm => xpm.decode(gpa, bytes),
        .xbm => xpm.decodeBitmap(gpa, bytes),
    };
}

const testing = std.testing;

fn expectLike(comptime name: []const u8, comptime reference: []const u8, tolerance: u8) !void {
    const gpa = testing.allocator;
    const bytes = @embedFile("testdata/" ++ name);
    const got = try decode(gpa, bytes);
    defer got.deinit(gpa);
    const wanted = try png.decode(gpa, @embedFile("testdata/" ++ reference));
    defer wanted.deinit(gpa);
    try testing.expectEqual(Size{ .width = wanted.width, .height = wanted.height }, sizeOf(bytes).?);
    try testing.expectEqual(wanted.width, got.width);
    try testing.expectEqual(wanted.height, got.height);
    for (got.rgba, wanted.rgba, 0..) |a, b, i| {
        // The color of what is transparent does not matter.
        if (wanted.rgba[i | 3] == 0 and i % 4 != 3) continue;
        const difference = @abs(@as(i32, a) - b);
        if (tolerance < difference) {
            std.debug.print("{s}: {d} instead of {d} at {d}, {d}\n", .{ name, a, b, i / 4 % got.width, i / 4 / got.width });
            return error.TestUnexpectedResult;
        }
    }
}

test "PNG pictures" {
    try expectLike("interlaced.png", "plain.png", 0);
    try expectLike("rgb16.png", "plain.png", 0);
    // With alpha.
    try expectLike("alpha16_interlaced.png", "frames.png", 0);
    try expectLike("gray16.png", "gray.png", 0);
    // Few bits, and one of the grays is transparent.
    inline for (.{ "gray1", "gray2", "gray4", "gray4_interlaced", "gray16_clear" }) |name| {
        const got = try decode(testing.allocator, @embedFile("testdata/" ++ name ++ ".png"));
        defer got.deinit(testing.allocator);
        const most: usize = if (name[4] == '1' and name.len == 5) 1 else if (name[4] == '2') 3 else 15;
        try testing.expectEqual(19, got.width);
        try testing.expectEqual(11, got.height);
        for (0..11) |y| for (0..19) |x| {
            const v = (x + 3 * y) % (most + 1);
            const gray: u8 = @intCast(v * 255 / most);
            const alpha: u8 = if (v == 1) 0 else 255;
            try testing.expectEqualSlices(u8, &.{ gray, gray, gray, alpha }, got.rgba[(y * 19 + x) * 4 ..][0..4]);
        };
    }
}

test "GIF pictures" {
    try expectLike("plain.gif", "plain.png", 0);
    try expectLike("interlaced.gif", "plain.png", 0);
    // Smaller than the screen, transparent, and with a second frame.
    try expectLike("frames.gif", "frames.png", 0);
}

test "GIF pictures that move" {
    const gpa = testing.allocator;
    // Each frame as ImageMagick shows it, one below the other. They leave what was there before in every
    // way that there is.
    const wanted = try png.decode(gpa, @embedFile("testdata/moving.png"));
    defer wanted.deinit(gpa);
    var frames: gif.Frames = try .init(gpa, @embedFile("testdata/moving.gif"));
    defer frames.deinit();
    const size = frames.image.rgba.len;
    for (0..2) |_| {
        for ([_]u16{ 5, 0, 7, 3, 300, 2 }, 0..) |delay, i| {
            errdefer std.debug.print("frame {d}\n", .{i});
            if (0 < i) try testing.expect(try frames.next());
            try testing.expectEqual(i, frames.index);
            try testing.expectEqual(delay, frames.delay);
            for (0..size / 4) |n| {
                const a = frames.image.rgba[4 * n ..][0..4];
                const b = wanted.rgba[i * size + 4 * n ..][0..4];
                if (a[3] != 0 or b[3] != 0) try testing.expectEqualSlices(u8, b, a);
            }
        }
        try testing.expect(!try frames.next());
        try testing.expectEqual(2, frames.repeats.?);
        try frames.restart();
    }
}

test "a GIF begins again without what the last frame left" {
    const gpa = testing.allocator;
    // Its first frame does not cover all of it.
    var frames: gif.Frames = try .init(gpa, @embedFile("testdata/frames.gif"));
    defer frames.deinit();
    const first = try gpa.dupe(u8, frames.image.rgba);
    defer gpa.free(first);
    try testing.expect(try frames.next());
    try testing.expect(!std.mem.eql(u8, first, frames.image.rgba));
    try frames.restart();
    try testing.expectEqualSlices(u8, first, frames.image.rgba);
}

test "JPEG pictures" {
    // The same picture stored in another way has the same pixels.
    inline for (.{
        .{ "444", "444" },     .{ "420", "420" },         .{ "422", "422" },               .{ "gray", "gray" },
        .{ "restart", "420" }, .{ "progressive", "420" }, .{ "progressive_gray", "gray" }, .{ "progressive_restart", "444" },
    }) |names| try expectLike(names[0] ++ ".jpg", names[1] ++ ".png", 2);
    try expectLike("cmyk.jpg", "cmyk.png", 3);
}

test "BMP, PNM, XPM and XBM pictures" {
    try expectLike("bmp24.bmp", "plain.png", 0);
    try expectLike("bmp16.bmp", "bmp16.png", 1);
    try expectLike("bmp32.bmp", "frames.png", 0);
    try expectLike("bmp8_packed.bmp", "bmp8.png", 0);
    try expectLike("bmp8_os2.bmp", "bmp8.png", 0);
    try expectLike("ppm.ppm", "plain.png", 0);
    try expectLike("pgm16.pgm", "gray.png", 0);
    try expectLike("pgm_text.pgm", "gray.png", 0);
    try expectLike("pbm.pbm", "bits.png", 0);
    try expectLike("xpm.xpm", "frames.png", 0);
    const gpa = testing.allocator;
    const got = try decode(gpa, @embedFile("testdata/xbm.xbm"));
    defer got.deinit(gpa);
    const wanted = try decode(gpa, @embedFile("testdata/bits.png"));
    defer wanted.deinit(gpa);
    try testing.expectEqual(wanted.rgba.len, got.rgba.len);
    for (0..got.rgba.len / 4) |i| try testing.expectEqual(255 - wanted.rgba[4 * i], got.rgba[4 * i + 3]);
}

test "a BMP from the top down" {
    const gpa = testing.allocator;
    const file = try gpa.dupe(u8, @embedFile("testdata/bmp24.bmp"));
    defer gpa.free(file);
    const up = try decode(gpa, file);
    defer up.deinit(gpa);
    const height = std.mem.readInt(i32, file[22..26], .little);
    std.mem.writeInt(i32, file[22..26], -height, .little);
    const down = try decode(gpa, file);
    defer down.deinit(gpa);
    const row = 4 * up.width;
    for (0..up.height) |y| try testing.expectEqualSlices(u8, up.rgba[y * row ..][0..row], down.rgba[(up.height - 1 - y) * row ..][0..row]);
}

test "text is no picture" {
    for ([_][]const u8{ "", "B", "BM", "BMW is a car, and this is a long enough text about it to be a header.", "P", "P5", "P1 is a name", "/* a program */ int x;", "/* never ends", "#include <a.h>" }) |text| {
        try testing.expectEqual(null, sizeOf(text));
        try testing.expectError(error.UnknownFormat, decode(testing.allocator, text));
    }
}

test "photos are turned as the camera says" {
    const gpa = testing.allocator;
    const plain = @embedFile("testdata/444.jpg");
    const upright = try decode(gpa, plain);
    defer upright.deinit(gpa);
    const w = upright.width;
    const h = upright.height;
    // Where the pixels 3, 0 and 0, 5 of the stored picture go.
    const places = [8][2][2]u32{
        .{ .{ 3, 0 }, .{ 0, 5 } },                 .{ .{ w - 4, 0 }, .{ w - 1, 5 } },
        .{ .{ w - 4, h - 1 }, .{ w - 1, h - 6 } }, .{ .{ 3, h - 1 }, .{ 0, h - 6 } },
        .{ .{ 0, 3 }, .{ 5, 0 } },                 .{ .{ h - 1, 3 }, .{ h - 6, 0 } },
        .{ .{ h - 1, w - 4 }, .{ h - 6, w - 1 } }, .{ .{ 0, w - 4 }, .{ 5, w - 1 } },
    };
    for ([_]bool{ false, true }) |is_big| for (0..10) |value| {
        const v: u8 = @intCast(value);
        const exif = if (is_big)
            "Exif\x00\x00MM\x00\x2a\x00\x00\x00\x08\x00\x01\x01\x12\x00\x03\x00\x00\x00\x01".* ++ [_]u8{ 0, v, 0, 0 }
        else
            "Exif\x00\x00II\x2a\x00\x08\x00\x00\x00\x01\x00\x12\x01\x03\x00\x01\x00\x00\x00".* ++ [_]u8{ v, 0, 0, 0 };
        const file = try std.mem.concat(gpa, u8, &.{ plain[0..2], &.{ 0xff, 0xe1, 0, exif.len + 2 }, &exif, plain[2..] });
        defer gpa.free(file);
        const got = try decode(gpa, file);
        defer got.deinit(gpa);
        try testing.expectEqual(Size{ .width = got.width, .height = got.height }, sizeOf(file).?);
        const is_known = 1 <= v and v <= 8;
        try testing.expectEqual(if (is_known and 5 <= v) h else w, got.width);
        for (places[if (is_known) v - 1 else 0], [_]u32{ 3, 5 * w }) |to, from|
            try testing.expectEqualSlices(u8, upright.rgba[4 * from ..][0..4], got.rgba[4 * (to[1] * got.width + to[0]) ..][0..4]);
    };
}

test "damaged pictures" {
    const gpa = testing.allocator;
    var prng: std.Random.DefaultPrng = .init(6);
    const random = prng.random();
    inline for (.{ "interlaced.png", "gray4_interlaced.png", "alpha16_interlaced.png", "plain.gif", "frames.gif", "moving.gif", "420.jpg", "restart.jpg", "progressive.jpg", "cmyk.jpg", "plain.png", "bmp16.bmp", "bmp24.bmp", "bmp32.bmp", "bmp8_packed.bmp", "bmp8_os2.bmp", "ppm.ppm", "pgm16.pgm", "pgm_text.pgm", "pbm.pbm", "xpm.xpm", "xbm.xbm" }) |name| {
        const good = @embedFile("testdata/" ++ name);
        for (0..150) |round| {
            const copy = try gpa.dupe(u8, good);
            defer gpa.free(copy);
            for (0..random.uintAtMost(usize, 6)) |_| copy[random.uintLessThan(usize, copy.len)] = random.int(u8);
            const part = if (round % 2 == 0) copy else copy[0..random.uintAtMost(usize, copy.len)];
            // Not one that has become huge, as that takes long.
            const size = sizeOf(part) orelse continue;
            if (1 << 20 < @as(u64, size.width) * size.height) continue;
            const image = decode(gpa, part) catch continue;
            try testing.expectEqual(@as(usize, image.width) * image.height * 4, image.rgba.len);
            image.deinit(gpa);
            if (formatOf(part) != .gif) continue;
            var frames: gif.Frames = try .init(gpa, part);
            defer frames.deinit();
            while (try frames.next()) {}
            try frames.restart();
        }
    }
}
