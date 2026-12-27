// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Reads the pictures of Netpbm: PBM, PGM and PPM, as text or as bytes.

const std = @import("std");
const image = @import("image.zig");

pub const Error = error{ InvalidPnm, UnsupportedPnm, OutOfMemory };

const Reader = struct {
    data: []const u8,
    at: usize,

    /// Goes past spaces and comments.
    fn skip(r: *Reader) void {
        while (r.at < r.data.len) : (r.at += 1) {
            if (r.data[r.at] == '#') {
                r.at = std.mem.findScalarPos(u8, r.data, r.at, '\n') orelse return r.toEnd();
            } else if (!std.ascii.isWhitespace(r.data[r.at])) return;
        }
    }
    fn toEnd(r: *Reader) void {
        r.at = r.data.len;
    }

    fn number(r: *Reader) ?u32 {
        r.skip();
        const start = r.at;
        while (r.at < r.data.len and std.ascii.isDigit(r.data[r.at])) r.at += 1;
        return std.fmt.parseInt(u32, r.data[start..r.at], 10) catch null;
    }
};

const Header = struct {
    /// The digit after the P.
    kind: u8,
    size: image.Size,
    most: u32,
    /// After it, and the one space that ends it.
    rest: Reader,

    fn read(data: []const u8) ?Header {
        if (data.len < 3 or data[0] != 'P' or data[1] < '1' or '6' < data[1]) return null;
        var r: Reader = .{ .data = data, .at = 2 };
        const kind = data[1] - '0';
        const width = r.number() orelse return null;
        const height = r.number() orelse return null;
        if (width == 0 or height == 0) return null;
        const most = if (kind == 1 or kind == 4) 1 else r.number() orelse return null;
        if (most == 0 or 65535 < most) return null;
        r.at = @min(r.at + 1, data.len);
        return .{ .kind = kind, .size = .{ .width = width, .height = height }, .most = most, .rest = r };
    }
};

pub fn sizeOf(data: []const u8) ?image.Size {
    return (Header.read(data) orelse return null).size;
}

/// If the file ends too early the rest of the picture is transparent.
pub fn decode(gpa: std.mem.Allocator, data: []const u8) Error!image.Image {
    const h = Header.read(data) orelse return error.InvalidPnm;
    if (h.size.isTooLarge()) return error.UnsupportedPnm;
    const w: usize = h.size.width;
    const pixels = try gpa.alloc([4]u8, w * h.size.height);
    @memset(pixels, @splat(0));
    var r = h.rest;
    const parts: usize = if (h.kind % 3 == 0) 3 else 1;
    all: for (0..h.size.height) |y| {
        const row = pixels[y * w ..][0..w];
        if (h.kind == 4) {
            // One bit for each, and 1 is black.
            for (row, 0..) |*p, x| {
                if (data.len <= r.at + x / 8) break :all;
                p.* = grayOf(if (data[r.at + x / 8] >> @intCast(7 - x % 8) & 1 == 0) 255 else 0);
            }
            r.at += (w + 7) / 8;
            continue;
        }
        for (row) |*p| {
            var color: [3]u8 = undefined;
            for (color[0..parts]) |*part| part.* = switch (h.kind) {
                1 => bit: {
                    // There need be no spaces between them.
                    r.skip();
                    if (data.len <= r.at) break :all;
                    r.at += 1;
                    break :bit if (data[r.at - 1] == '0') 255 else 0;
                },
                2, 3 => scaled(r.number() orelse break :all, h.most),
                else => bytes: {
                    const n: usize = if (h.most < 256) 1 else 2;
                    if (data.len < r.at + n) break :all;
                    const v: u32 = if (n == 1) data[r.at] else std.mem.readInt(u16, data[r.at..][0..2], .big);
                    r.at += n;
                    break :bytes scaled(v, h.most);
                },
            };
            p.* = if (parts == 1) grayOf(color[0]) else color ++ [_]u8{255};
        }
    }
    return .{ .width = h.size.width, .height = h.size.height, .rgba = std.mem.sliceAsBytes(pixels) };
}

fn grayOf(v: u8) [4]u8 {
    return .{ v, v, v, 255 };
}

fn scaled(v: u32, most: u32) u8 {
    return @intCast((@min(v, most) * 255 + most / 2) / most);
}

test "PNM pictures as text" {
    const testing = std.testing;
    const gpa = testing.allocator;
    const bits = try decode(gpa, "P1 # a comment\n# and one more\n3 2\n101\n0 1 0");
    defer bits.deinit(gpa);
    for ([_]u8{ 0, 255, 0, 255, 0, 255 }, 0..) |gray, i| try testing.expectEqualSlices(u8, &.{ gray, gray, gray, 255 }, bits.rgba[4 * i ..][0..4]);
    // It ends too early.
    const gray = try decode(gpa, "P2 2 2 4 0 1\n4");
    defer gray.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 255, 64, 64, 64, 255, 255, 255, 255, 255, 0, 0, 0, 0 }, gray.rgba);
    const deep = try decode(gpa, "P6 1 1 65535\n\xff\xff\x80\x00\x00\x10");
    defer deep.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 255, 128, 0, 255 }, deep.rgba);
    for ([_][]const u8{ "P2", "P2 0 3 1 ", "P2 3 3 0 ", "P5 3 3 70000 ", "P7 1 1 1 ", "P2 99999999999 1 1 " }) |bad| try testing.expectError(error.InvalidPnm, decode(gpa, bad));
    try testing.expectError(error.UnsupportedPnm, decode(gpa, "P2 99999 99999 1 "));
}
