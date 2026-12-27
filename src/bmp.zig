// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Reads BMP pictures, of Windows and OS/2.

const std = @import("std");
const image = @import("image.zig");

pub const Error = error{ InvalidBmp, UnsupportedBmp, OutOfMemory };

const Header = struct {
    size: image.Size,
    /// The first row is the one at the top.
    is_down: bool,
    bits: u16,
    compression: u32,
    /// Where they begin.
    colors: usize,
    color_bytes: usize,
    pixels: usize,
    /// Red, green, blue and alpha.
    masks: [4]u32,

    fn read(data: []const u8) ?Header {
        if (data.len < 26 or !std.mem.startsWith(u8, data, "BM")) return null;
        const pixels = int(u32, data, 10);
        const length = int(u32, data, 14);
        // Any text can begin with these two letters.
        if ((length != 12 and length < 40) or 124 < length) return null;
        if (data.len < 14 + @as(u64, length) or int(u16, data, if (length == 12) 22 else 26) != 1) return null;
        if (length == 12) {
            const size: image.Size = .{ .width = int(u16, data, 18), .height = int(u16, data, 20) };
            if (size.width == 0 or size.height == 0) return null;
            return .{ .size = size, .is_down = false, .bits = int(u16, data, 24), .compression = 0, .colors = 26, .color_bytes = 3, .pixels = pixels, .masks = @splat(0) };
        }
        const width = int(i32, data, 18);
        const height = int(i32, data, 22);
        if (width <= 0 or height == 0) return null;
        var h: Header = .{
            .size = .{ .width = @intCast(width), .height = @abs(height) },
            .is_down = height < 0,
            .bits = int(u16, data, 28),
            .compression = int(u32, data, 30),
            .colors = 14 + @as(usize, length),
            .color_bytes = 4,
            .pixels = pixels,
            .masks = @splat(0),
        };
        if (h.compression == 3 or h.compression == 6) {
            // They are a part of the longer headers, and follow the short one.
            const n: usize = if (h.compression == 6 or 56 <= length) 4 else 3;
            if (data.len < 54 + 4 * n) return null;
            for (h.masks[0..n], 0..) |*mask, i| mask.* = int(u32, data, 54 + 4 * i);
        } else h.masks = if (h.bits == 16) .{ 0x7c00, 0x03e0, 0x1f, 0 } else .{ 0xff0000, 0xff00, 0xff, 0 };
        return h;
    }
};

fn int(comptime T: type, data: []const u8, at: usize) T {
    return std.mem.readInt(T, data[at..][0..@sizeOf(T)], .little);
}

pub fn sizeOf(data: []const u8) ?image.Size {
    return (Header.read(data) orelse return null).size;
}

/// If the file ends too early the rest of the picture is transparent.
pub fn decode(gpa: std.mem.Allocator, data: []const u8) Error!image.Image {
    const h = Header.read(data) orelse return error.InvalidBmp;
    if (h.size.isTooLarge()) return error.UnsupportedBmp;
    switch (h.compression) {
        0 => switch (h.bits) {
            1, 2, 4, 8, 16, 24, 32 => {},
            else => return error.UnsupportedBmp,
        },
        1 => if (h.bits != 8 or h.is_down) return error.InvalidBmp,
        2 => if (h.bits != 4 or h.is_down) return error.InvalidBmp,
        3, 6 => if (h.bits != 16 and h.bits != 32) return error.InvalidBmp,
        // A JPEG or PNG for printers.
        else => return error.UnsupportedBmp,
    }
    const pixels = try gpa.alloc([4]u8, @as(usize, h.size.width) * h.size.height);
    @memset(pixels, @splat(0));
    var picture: Picture = .{ .h = h, .pixels = pixels };
    if (h.bits <= 8) for (picture.colors[0 .. @as(usize, 1) << @intCast(h.bits)], 0..) |*color, i| {
        const at = h.colors + i * h.color_bytes;
        // There may be fewer of them than the bits allow.
        if (data.len < at + 3 or (h.colors < h.pixels and h.pixels < at + 3)) break;
        color.* = .{ data[at + 2], data[at + 1], data[at], 255 };
    };
    const rest = data[@min(h.pixels, data.len)..];
    if (h.compression == 1 or h.compression == 2) picture.unpack(rest) else picture.readRows(rest);
    return .{ .width = h.size.width, .height = h.size.height, .rgba = std.mem.sliceAsBytes(pixels) };
}

const Picture = struct {
    h: Header,
    pixels: [][4]u8,
    colors: [256][4]u8 = @splat(.{ 0, 0, 0, 255 }),

    fn put(p: *Picture, x: usize, y: usize, color: [4]u8) void {
        const w = p.h.size.width;
        const height = p.h.size.height;
        if (w <= x or height <= y) return;
        p.pixels[(if (p.h.is_down) y else height - 1 - y) * w + x] = color;
    }

    fn readRows(p: *Picture, data: []const u8) void {
        const bits: usize = p.h.bits;
        const w: usize = p.h.size.width;
        const stride = (w * bits + 31) / 32 * 4;
        // Some programs write no alpha although they say so.
        var most_alpha: u8 = 0;
        for (0..p.h.size.height) |y| {
            const start = y * stride;
            if (data.len <= start) break;
            const row = data[start..@min(data.len, start + stride)];
            for (0..w) |x| {
                if (row.len * 8 < (x + 1) * bits) break;
                const at = x * bits / 8;
                p.put(x, y, switch (p.h.bits) {
                    1, 2, 4, 8 => p.colors[row[at] >> @intCast(8 - bits - x * bits % 8) & @as(u8, @intCast((@as(u16, 1) << @intCast(bits)) - 1))],
                    24 => .{ row[at + 2], row[at + 1], row[at], 255 },
                    else => color: {
                        const v: u32 = if (bits == 16) int(u16, row, at) else int(u32, row, at);
                        var color: [4]u8 = undefined;
                        for (&color, p.h.masks) |*part, mask| part.* = partOf(v, mask);
                        if (p.h.masks[3] == 0) color[3] = 255;
                        most_alpha = @max(most_alpha, color[3]);
                        break :color color;
                    },
                });
            }
        }
        if (p.h.masks[3] != 0 and most_alpha == 0 and 16 <= bits) for (p.pixels) |*color| {
            color[3] = 255;
        };
    }

    /// Repeated pixels are stored once. What is left out is transparent.
    fn unpack(p: *Picture, data: []const u8) void {
        const is_half = p.h.bits == 4;
        var x: usize = 0;
        var y: usize = 0;
        var i: usize = 0;
        while (i + 2 <= data.len and y < p.h.size.height) {
            const n: usize = data[i];
            const v = data[i + 1];
            i += 2;
            if (0 < n) {
                for (0..n) |k| p.put(x + k, y, p.colors[if (!is_half) v else if (k % 2 == 0) v >> 4 else v & 15]);
                x += n;
            } else switch (v) {
                0 => {
                    x = 0;
                    y += 1;
                },
                1 => return,
                2 => {
                    if (data.len < i + 2) return;
                    x += data[i];
                    y += data[i + 1];
                    i += 2;
                },
                else => {
                    // So many that differ.
                    for (0..v) |k| {
                        const at = i + if (is_half) k / 2 else k;
                        if (data.len <= at) return;
                        p.put(x + k, y, p.colors[if (!is_half) data[at] else if (k % 2 == 0) data[at] >> 4 else data[at] & 15]);
                    }
                    x += v;
                    const bytes = if (is_half) (@as(usize, v) + 1) / 2 else v;
                    i += bytes + bytes % 2;
                },
            }
        }
    }
};

/// Of the bits that the mask has, as if there were eight.
fn partOf(v: u32, mask: u32) u8 {
    if (mask == 0) return 0;
    const shift: u5 = @intCast(@ctz(mask));
    const most: u64 = mask >> shift;
    return @intCast(@min(255, (@as(u64, (v & mask) >> shift) * 255 + most / 2) / most));
}

test "a packed BMP that leaves out some" {
    const testing = std.testing;
    const gpa = testing.allocator;
    // 4 x 3 with four colors: two of the third one, then a step to the right and up, then two that differ.
    const head = "BM" ++ [_]u8{ 0, 0, 0, 0, 0, 0, 0, 0, 70, 0, 0, 0, 40, 0, 0, 0, 4, 0, 0, 0, 3, 0, 0, 0, 1, 0, 8, 0, 1, 0, 0, 0 };
    var file: std.ArrayList(u8) = .empty;
    defer file.deinit(gpa);
    try file.appendSlice(gpa, head);
    try file.appendNTimes(gpa, 0, 54 - head.len);
    try file.appendSlice(gpa, &.{ 0, 0, 0, 0, 1, 2, 3, 0, 10, 20, 30, 0, 100, 110, 120, 0 });
    try file.appendSlice(gpa, &.{ 2, 2, 0, 2, 0, 1, 0, 3, 3, 1, 3, 0, 0, 0, 1, 3, 0, 1 });
    const got = try decode(gpa, file.items);
    defer got.deinit(gpa);
    const none: [4]u8 = @splat(0);
    const a: [4]u8 = .{ 3, 2, 1, 255 };
    const b: [4]u8 = .{ 30, 20, 10, 255 };
    const c: [4]u8 = .{ 120, 110, 100, 255 };
    for ([_][4]u8{ c, none, none, none, none, none, c, a, b, b, none, none }, 0..) |wanted, i|
        try testing.expectEqualSlices(u8, &wanted, got.rgba[4 * i ..][0..4]);
}
