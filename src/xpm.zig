// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Reads the pictures of X11 that are pieces of C programs: XPM, and XBM, which only knows black and nothing.

const std = @import("std");
const image = @import("image.zig");
const x11_colors = @import("x11_colors.zig");

pub const Error = error{ InvalidXpm, UnsupportedXpm, OutOfMemory };

/// Null if it is neither. The comment at the beginning of an XPM says so.
pub fn kindOf(data: []const u8) ?enum { xpm, xbm } {
    var rest = data;
    while (true) {
        rest = std.mem.trimStart(u8, rest, &std.ascii.whitespace);
        if (std.mem.startsWith(u8, rest, "#define")) return .xbm;
        if (!std.mem.startsWith(u8, rest, "/*")) return null;
        const end = std.mem.find(u8, rest, "*/") orelse return null;
        if (std.mem.eql(u8, std.mem.trim(u8, rest[2..end], &std.ascii.whitespace), "XPM")) return .xpm;
        rest = rest[end + 2 ..];
    }
}

// XPM

/// What is between quote marks, without what is in comments.
const Strings = struct {
    data: []const u8,
    at: usize = 0,

    fn next(s: *Strings) ?[]const u8 {
        while (s.at < s.data.len) {
            const rest = s.data[s.at..];
            if (std.mem.startsWith(u8, rest, "/*")) {
                s.at += (std.mem.find(u8, rest, "*/") orelse return null) + 2;
            } else if (rest[0] == '"') {
                var end: usize = 1;
                while (true) : (end += 1) {
                    if (rest.len <= end) return null;
                    if (rest[end] == '"') break;
                    if (rest[end] == '\\') end += 1;
                }
                s.at += end + 1;
                return rest[1..end];
            } else s.at += 1;
        }
        return null;
    }
};

/// As a C compiler reads it. The result is in the buffer, unless there is nothing to change.
fn plain(gpa: std.mem.Allocator, buffer: *std.ArrayList(u8), text: []const u8) error{OutOfMemory}![]const u8 {
    if (std.mem.findScalar(u8, text, '\\') == null) return text;
    buffer.clearRetainingCapacity();
    var i: usize = 0;
    while (i < text.len) {
        const c = text[i];
        i += 1;
        if (c != '\\' or i == text.len) {
            try buffer.append(gpa, c);
            continue;
        }
        const kind = text[i];
        i += 1;
        switch (kind) {
            // The line goes on.
            '\n' => {},
            '\r' => if (i < text.len and text[i] == '\n') {
                i += 1;
            },
            'x', '0'...'7' => {
                const base: u8 = if (kind == 'x') 16 else 8;
                var v: u8 = if (kind == 'x') 0 else kind - '0';
                const end = if (kind == 'x') text.len else @min(text.len, i + 2);
                while (i < end) : (i += 1) v = v *% base +% (std.fmt.charToDigit(text[i], base) catch break);
                try buffer.append(gpa, v);
            },
            'n' => try buffer.append(gpa, '\n'),
            't' => try buffer.append(gpa, '\t'),
            else => try buffer.append(gpa, kind),
        }
    }
    return buffer.items;
}

const Header = struct {
    size: image.Size,
    colors: u32,
    /// All colors are in one string, with four bytes for each. Only FLTK writes such files.
    is_compressed: bool,
    /// Characters for each pixel.
    length: u32,

    fn read(s: *Strings) ?Header {
        var it = std.mem.tokenizeAny(u8, s.next() orelse return null, &std.ascii.whitespace);
        var v: [4]i32 = undefined;
        for (&v, 0..) |*n, i| {
            n.* = std.fmt.parseInt(i32, it.next() orelse return null, 10) catch return null;
            if (n.* == 0 or (n.* < 0 and i != 2)) return null;
        }
        const is_compressed = v[2] < 0;
        return .{
            .size = .{ .width = @intCast(v[0]), .height = @intCast(v[1]) },
            .colors = @abs(v[2]),
            .is_compressed = is_compressed,
            .length = if (is_compressed) 1 else @intCast(v[3]),
        };
    }
};

pub fn sizeOf(data: []const u8) ?image.Size {
    var s: Strings = .{ .data = data };
    return (Header.read(&s) orelse return null).size;
}

/// Colors that are not known are transparent, and so is what is missing at the end.
pub fn decode(gpa: std.mem.Allocator, data: []const u8) Error!image.Image {
    var s: Strings = .{ .data = data };
    const h = Header.read(&s) orelse return error.InvalidXpm;
    const Key = u64;
    if (h.size.isTooLarge() or @sizeOf(Key) < h.length) return error.UnsupportedXpm;
    var colors: std.AutoHashMapUnmanaged(Key, [4]u8) = .empty;
    defer colors.deinit(gpa);
    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(gpa);
    if (h.is_compressed) {
        const all = try plain(gpa, &buffer, s.next() orelse return error.InvalidXpm);
        if (all.len / 4 < h.colors) return error.InvalidXpm;
        // A space at the beginning is transparent, whatever its color.
        for (0..h.colors) |i| try colors.put(gpa, all[4 * i], if (i == 0 and all[0] == ' ') @splat(0) else all[4 * i + 1 ..][0..3].* ++ [_]u8{255});
    } else for (0..h.colors) |_| {
        const line = try plain(gpa, &buffer, s.next() orelse return error.InvalidXpm);
        if (line.len < h.length) return error.InvalidXpm;
        try colors.put(gpa, keyOf(line[0..h.length]), colorOf(line[h.length..]) orelse @splat(0));
    }
    const w: usize = h.size.width;
    const pixels = try gpa.alloc([4]u8, w * h.size.height);
    errdefer gpa.free(pixels);
    @memset(pixels, @splat(0));
    for (0..h.size.height) |y| {
        const line = try plain(gpa, &buffer, s.next() orelse break);
        for (pixels[y * w ..][0..@min(w, line.len / h.length)], 0..) |*p, x| {
            p.* = colors.get(keyOf(line[x * h.length ..][0..h.length])) orelse continue;
        }
    }
    return .{ .width = h.size.width, .height = h.size.height, .rgba = std.mem.sliceAsBytes(pixels) };
}

fn keyOf(text: []const u8) u64 {
    var key: u64 = 0;
    for (text) |c| key = key << 8 | c;
    return key;
}

/// There may be one for each kind of screen. The best of them. Null if it is transparent.
fn colorOf(line: []const u8) ?[4]u8 {
    const kinds = [_][]const u8{ "c", "g", "g4", "m", "s" };
    var found: [kinds.len]?[]const u8 = @splat(null);
    var it = std.mem.tokenizeAny(u8, line, &std.ascii.whitespace);
    var kind: ?usize = null;
    while (it.next()) |word| {
        const here = it.index - word.len;
        const is_kind = for (kinds, 0..) |name, i| {
            if (std.mem.eql(u8, name, word)) break i;
        } else null;
        // One without a value before it is no kind, but there is no color with such a name.
        if (is_kind) |i| {
            kind = i;
        } else if (kind) |i| {
            // Names can have spaces.
            const start = if (found[i]) |old| old.ptr - line.ptr else here;
            found[i] = line[start..it.index];
        }
    }
    // The last one is only a name for programs.
    for (found[0..4]) |text| if (text) |name| {
        const rgb = parse(name) orelse return null;
        return rgb ++ [_]u8{255};
    };
    return null;
}

fn parse(name: []const u8) ?[3]u8 {
    if (name[0] != '#') return x11_colors.find(name);
    const digits = name[1..];
    if (digits.len % 3 != 0 or digits.len == 0 or 12 < digits.len) return null;
    var rgb: [3]u8 = undefined;
    const n = digits.len / 3;
    for (&rgb, 0..) |*part, i| {
        const text = digits[i * n ..][0..n];
        for (text) |c| if (!std.ascii.isHex(c)) return null;
        const v = std.fmt.parseInt(u8, text[0..@min(2, n)], 16) catch unreachable;
        part.* = if (n == 1) v * 17 else v;
    }
    return rgb;
}

// XBM

const Bitmap = struct {
    size: image.Size,
    /// Between the braces.
    numbers: []const u8,
    /// Old files have 16 bits in each number.
    is_wide: bool,

    fn read(data: []const u8) ?Bitmap {
        const start = std.mem.findScalar(u8, data, '{') orelse data.len;
        var width: ?u32 = null;
        var height: ?u32 = null;
        var lines = std.mem.tokenizeAny(u8, data[0..start], "\r\n");
        while (lines.next()) |line| {
            var words = std.mem.tokenizeAny(u8, line, " \t");
            if (!std.mem.eql(u8, words.next() orelse continue, "#define")) continue;
            const name = words.next() orelse continue;
            const v = std.fmt.parseInt(u32, words.next() orelse continue, 0) catch continue;
            if (std.mem.endsWith(u8, name, "width")) width = v;
            if (std.mem.endsWith(u8, name, "height")) height = v;
        }
        const size: image.Size = .{ .width = width orelse return null, .height = height orelse return null };
        if (size.width == 0 or size.height == 0) return null;
        return .{ .size = size, .numbers = data[@min(start + 1, data.len)..], .is_wide = std.mem.find(u8, data[0..start], " short ") != null };
    }
};

pub fn bitmapSizeOf(data: []const u8) ?image.Size {
    return (Bitmap.read(data) orelse return null).size;
}

/// Black where the bits are set, and transparent elsewhere.
pub fn decodeBitmap(gpa: std.mem.Allocator, data: []const u8) Error!image.Image {
    const b = Bitmap.read(data) orelse return error.InvalidXpm;
    if (b.size.isTooLarge()) return error.UnsupportedXpm;
    const w: usize = b.size.width;
    const pixels = try gpa.alloc([4]u8, w * b.size.height);
    @memset(pixels, @splat(0));
    var it = std.mem.tokenizeAny(u8, b.numbers[0 .. std.mem.findScalar(u8, b.numbers, '}') orelse b.numbers.len], ", \t\r\n");
    const bits: usize = if (b.is_wide) 16 else 8;
    all: for (0..b.size.height) |y| {
        var x: usize = 0;
        while (x < w) : (x += bits) {
            const v = std.fmt.parseInt(u16, it.next() orelse break :all, 0) catch break :all;
            for (0..@min(bits, w - x)) |i| if (v >> @intCast(i) & 1 != 0) {
                pixels[y * w + x + i][3] = 255;
            };
        }
    }
    return .{ .width = b.size.width, .height = b.size.height, .rgba = std.mem.sliceAsBytes(pixels) };
}

test "XPM pictures" {
    const testing = std.testing;
    const gpa = testing.allocator;
    const got = try decode(gpa,
        \\/* XPM */
        \\static const char *a[] = {
        \\/* width "and" height */
        \\"3 3 5 2 0 0", "aac None s back", "ab  g4 gray  c Light Steel Blue m white",
        \\"b  m black", "bbc #f80", "cc c #123456789abc", /* " */
        \\"aaabb ", "bbccxx", "ab"};
    );
    defer got.deinit(gpa);
    const none: [4]u8 = @splat(0);
    for ([_][4]u8{
        none,                    .{ 176, 196, 222, 255 }, .{ 0, 0, 0, 255 },
        .{ 255, 136, 0, 255 },   .{ 18, 86, 154, 255 },   none,
        .{ 176, 196, 222, 255 }, none,                    none,
    }, 0..) |wanted, i| try testing.expectEqualSlices(u8, &wanted, got.rgba[4 * i ..][0..4]);
    for ([_][]const u8{ "", "\"1 1\"", "\"1 1 1 1\"", "\"1 1 -1 1\", \"a\"", "\"1 1 -4294967296 1\"", "\"1 1 1 1\", \"a c red\\\"", "\"2 2 1 1\", \"\"" }) |bad| try testing.expectError(error.InvalidXpm, decode(gpa, bad));
    try testing.expectError(error.UnsupportedXpm, decode(gpa, "\"99999 99999 1 1\""));
    try testing.expect(kindOf("  /* made by hand */ /* XPM */ static") == .xpm);
    try testing.expect(kindOf("/* XPM is not used here */ int main") == null);
}

test "the short table of colors that FLTK writes" {
    const testing = std.testing;
    const gpa = testing.allocator;
    const got = try decode(gpa,
        \\/* XPM */
        \\static char *a[] = {"3 1 -3 1", "\
        \\ \x50\x50\x80\
        \\\\\377\0\x10\
        \\\"\1\2\3", " \\\""};
    );
    defer got.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 0, 0, 0, 0, 255, 0, 16, 255, 1, 2, 3, 255 }, got.rgba);
}

test "XBM pictures" {
    const testing = std.testing;
    const gpa = testing.allocator;
    // The first with bytes, the second with 16 bits.
    for ([_][]const u8{
        "/* a */\n#define a_width 10\n#define a_height 2\n#define a_x_hot 1\nstatic char a_bits[] = { 0x05, 0x02,\n 0x80, 0x01 };",
        "#define width 10\n#define height 2\nstatic short bits[] = {0x0205, 0x0180};",
    }) |text| {
        try testing.expect(kindOf(text) == .xbm);
        const got = try decodeBitmap(gpa, text);
        defer got.deinit(gpa);
        try testing.expectEqual(10, got.width);
        for (0..20) |i| {
            const is_set = i == 0 or i == 2 or i == 9 or i == 17 or i == 18;
            try testing.expectEqualSlices(u8, &.{ 0, 0, 0, if (is_set) 255 else 0 }, got.rgba[4 * i ..][0..4]);
        }
    }
    try testing.expectError(error.InvalidXpm, decodeBitmap(gpa, "#define a_width 10\n{1}"));
}
