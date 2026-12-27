// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The names of all installed fonts, from the files themselves.

const std = @import("std");
const TrueType = @import("TrueType.zig");
const Variation = @import("Variation.zig");

/// In a file, which may have several, and each of these may have several looks.
pub const Place = struct { path: []const u8, index: u32, look: TrueType.Look = .{} };

pub const Family = struct {
    name: []const u8,
    /// If all characters are equally wide.
    is_fixed: bool,
    /// Regular, bold, italic, and both. Null for those that are not installed, but there is at least one.
    styles: [4]?Place = @splat(null),

    /// Which one stands for this style.
    pub fn nearest(f: *const Family, style: u2) u2 {
        const order: [4]u2 = switch (style) {
            0 => .{ 0, 1, 2, 3 },
            1 => .{ 1, 0, 3, 2 },
            2 => .{ 2, 0, 3, 1 },
            3 => .{ 3, 1, 2, 0 },
        };
        for (order) |s| if (f.styles[s] != null) return s;
        unreachable;
    }

    pub fn hasBold(f: *const Family) bool {
        return f.styles[1] != null or f.styles[3] != null;
    }
    pub fn hasItalic(f: *const Family) bool {
        return f.styles[2] != null or f.styles[3] != null;
    }
};

pub const Found = struct { name: []const u8, style: u2 };

/// What one font in a file says about itself.
const One = struct {
    /// Without the weight, if that can vary.
    name: []const u8,
    style: u2,
    is_fixed: bool,
    axes: ?Variation.Axes,
    /// The table with the names.
    names: []const u8,

    /// Null if it has only one.
    fn weights(o: *const One) ?Variation.Axis {
        const axes = o.axes orelse return null;
        const a = axes.find("wght") orelse return null;
        return if (a.least < a.most) a else null;
    }
    /// Upright and italic.
    fn hasBoth(o: *const One) bool {
        return if (o.axes) |axes| axes.hasItalic() else false;
    }
};

/// Sorted by name. Files that cannot be read are left out. Everything is in the arena, but the paths are not copied.
pub fn read(arena: std.mem.Allocator, io: std.Io, paths: []const []const u8) error{OutOfMemory}![]Family {
    var list: std.ArrayList(Family) = .empty;
    var by_name: std.StringHashMapUnmanaged(usize) = .empty;
    for (paths) |path| {
        const file = std.Io.Dir.cwd().openFile(io, path, .{}) catch continue;
        defer file.close(io);
        var head: [12 + 4 * 64]u8 = undefined;
        const start = head[0 .. file.readPositionalAll(io, &head, 0) catch continue];
        const count = if (std.mem.startsWith(u8, start, "ttcf")) @min(64, TrueType.int(u32, start, 8) catch continue) else 1;
        for (0..count) |index| {
            const at = TrueType.startOf(start, @intCast(index)) catch break;
            const one = readOne(arena, io, file, at) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => continue,
            };
            const into: Into = .{ .arena = arena, .list = &list, .by_name = &by_name, .one = &one, .path = path, .index = @intCast(index) };
            const weights = one.weights() orelse {
                try into.add(one.name, one.style & 1, Variation.regular);
                continue;
            };
            try into.add(one.name, 0, Variation.regular);
            if (semibold <= weights.most and weights.least < semibold) try into.add(one.name, 1, Variation.bold);
            // The others are families of their own, as they are if each has its file.
            for (0..one.axes.?.instanceCount()) |i| {
                const instance = one.axes.?.instance(i) catch break orelse continue;
                if (instance.weight == Variation.regular or instance.weight == Variation.bold) continue;
                const weight = nameWith(arena, one.names, instance.name) catch |err| if (err == error.OutOfMemory) return error.OutOfMemory else continue;
                const word = withoutItalic(weight);
                if (word.len == 0) continue;
                try into.add(try std.fmt.allocPrint(arena, "{s} {s}", .{ one.name, word }), 0, instance.weight);
            }
        }
    }
    std.mem.sort(Family, list.items, {}, struct {
        fn less(_: void, a: Family, b: Family) bool {
            return switch (std.ascii.orderIgnoreCase(a.name, b.name)) {
                .lt => true,
                .gt => false,
                .eq => std.mem.lessThan(u8, a.name, b.name),
            };
        }
    }.less);
    return list.items;
}

/// From here on it is bold.
const semibold = 600;

const Into = struct {
    arena: std.mem.Allocator,
    list: *std.ArrayList(Family),
    by_name: *std.StringHashMapUnmanaged(usize),
    one: *const One,
    path: []const u8,
    index: u32,

    /// Also the italic one, if it is in the same font.
    fn add(t: Into, name: []const u8, thick: u2, weight: f32) error{OutOfMemory}!void {
        const entry = try t.by_name.getOrPut(t.arena, name);
        if (!entry.found_existing) {
            entry.value_ptr.* = t.list.items.len;
            try t.list.append(t.arena, .{ .name = name, .is_fixed = t.one.is_fixed });
        }
        for ([_]bool{ false, true }) |is_italic| {
            if (is_italic and !t.one.hasBoth()) break;
            const slant: u2 = if (t.one.hasBoth()) @as(u2, @intFromBool(is_italic)) << 1 else t.one.style & 2;
            const place = &t.list.items[entry.value_ptr.*].styles[slant | thick];
            // The directories have no order, but it should be the same one each time.
            if (place.*) |old| if (!std.mem.lessThan(u8, t.path, old.path)) continue;
            place.* = .{ .path = t.path, .index = t.index, .look = .{ .weight = weight, .is_italic = is_italic } };
        }
    }
};

fn withoutItalic(name: []const u8) []const u8 {
    for ([_][]const u8{ "italic", "oblique" }) |word| if (std.ascii.endsWithIgnoreCase(name, word))
        return std.mem.trimEnd(u8, name[0 .. name.len - word.len], " ");
    return name;
}

/// The family and style of one font. Null if it cannot be read.
pub fn describe(arena: std.mem.Allocator, io: std.Io, place: Place) error{OutOfMemory}!?Found {
    const file = std.Io.Dir.cwd().openFile(io, place.path, .{}) catch return null;
    defer file.close(io);
    var head: [12 + 4 * 64]u8 = undefined;
    const start = head[0 .. file.readPositionalAll(io, &head, 0) catch return null];
    const at = TrueType.startOf(start, place.index) catch return null;
    const one = readOne(arena, io, file, at) catch |err| return if (err == error.OutOfMemory) error.OutOfMemory else null;
    const thick = if (one.weights() == null) one.style & 1 else @intFromBool(semibold <= place.look.weight);
    const slant = if (one.hasBoth()) @as(u2, @intFromBool(place.look.is_italic)) << 1 else one.style & 2;
    return .{ .name = one.name, .style = slant | thick };
}

/// Reads no more than needed, as there may be hundreds of files.
fn readOne(arena: std.mem.Allocator, io: std.Io, file: std.Io.File, start: u32) !One {
    var directory: [12 + 16 * 64]u8 = undefined;
    const list = directory[0..try file.readPositionalAll(io, &directory, start)];
    var has_outlines = false;
    var names: ?[2]u32 = null;
    var varies: ?[2]u32 = null;
    var can_vary = false;
    var style: u2 = 0;
    var is_fixed = false;
    for (0..@min(64, try TrueType.int(u16, list, 4))) |i| {
        const record = try TrueType.slice(list, 12 + 16 * i, 16);
        const at = try TrueType.int(u32, record, 8);
        var buffer: [64]u8 = undefined;
        switch (std.mem.readInt(u32, record[0..4], .big)) {
            tag("glyf"), tag("CFF ") => has_outlines = true,
            tag("fvar") => varies = .{ at, try TrueType.int(u32, record, 12) },
            // Without it, only the usual look can be drawn.
            tag("gvar") => can_vary = true,
            tag("name") => names = .{ at, try TrueType.int(u32, record, 12) },
            tag("head") => {
                const bits = try TrueType.int(u16, buffer[0..try file.readPositionalAll(io, &buffer, at)], 44);
                style |= @truncate(bits);
            },
            tag("OS/2") => {
                const bits = try TrueType.int(u16, buffer[0..try file.readPositionalAll(io, &buffer, at)], 62);
                // Also what is called oblique.
                if (bits & 1 << 5 != 0) style |= 1;
                if (bits & (1 | 1 << 9) != 0) style |= 2;
            },
            tag("post") => is_fixed = try TrueType.int(u32, buffer[0..try file.readPositionalAll(io, &buffer, at)], 12) != 0,
            else => {},
        }
    }
    if (!has_outlines) return error.InvalidFont;
    const bytes = try readPart(arena, io, file, names orelse return error.InvalidFont);
    const axes: ?Variation.Axes = if (can_vary and varies != null) Variation.Axes.init(try readPart(arena, io, file, varies.?)) catch null else null;
    var one: One = .{ .name = "", .style = style, .is_fixed = is_fixed, .axes = axes, .names = bytes };
    // The other name may have the weight in it that is the usual one.
    if (one.weights() != null) one.name = nameWith(arena, bytes, 16) catch |err| if (err == error.OutOfMemory) return err else "";
    if (one.name.len == 0) one.name = try nameWith(arena, bytes, 1);
    // Those of macOS that begin with a dot are not for programs.
    if (one.name.len == 0 or one.name[0] == '.') return error.InvalidFont;
    return one;
}

fn readPart(arena: std.mem.Allocator, io: std.Io, file: std.Io.File, part: [2]u32) ![]const u8 {
    const at, const len = part;
    if (1 << 20 < len) return error.InvalidFont;
    const bytes = try arena.alloc(u8, len);
    if (try file.readPositionalAll(io, bytes, at) != len) return error.InvalidFont;
    return bytes;
}

fn tag(comptime name: *const [4]u8) u32 {
    return std.mem.readInt(u32, name, .big);
}

/// In English if there is that, and empty if there is none. 1 is the name of the family with at most four styles, so
/// "Some Light" is not in "Some", and 16 that of the one with all.
fn nameWith(arena: std.mem.Allocator, table: []const u8, id: u16) ![]const u8 {
    const texts = try TrueType.int(u16, table, 4);
    var best: u8 = 0;
    var found: []const u8 = "";
    var is_wide = false;
    for (0..try TrueType.int(u16, table, 2)) |i| {
        const record = try TrueType.slice(table, 6 + 12 * i, 12);
        if (try TrueType.int(u16, record, 6) != id) continue;
        const platform = try TrueType.int(u16, record, 0);
        const language = try TrueType.int(u16, record, 4);
        const rank: u8 = switch (platform) {
            3 => if (language == 0x409) 5 else if (language & 0x3ff == 9) 4 else 1,
            0 => 3,
            1 => if (language == 0) 2 else 0,
            else => 0,
        };
        if (rank <= best) continue;
        found = TrueType.slice(table, @as(usize, texts) + try TrueType.int(u16, record, 10), try TrueType.int(u16, record, 8)) catch continue;
        best = rank;
        is_wide = platform != 1;
    }
    var name: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < found.len) {
        var c: u21 = found[i];
        i += 1;
        if (is_wide) {
            if (i == found.len) return error.InvalidFont;
            c = c << 8 | found[i];
            i += 1;
            if (std.unicode.utf16IsHighSurrogate(@intCast(c))) {
                const low = try TrueType.int(u16, found, i);
                i += 2;
                c = std.unicode.utf16DecodeSurrogatePair(&.{ @intCast(c), low }) catch return error.InvalidFont;
            }
        } else if (127 < c) return error.InvalidFont;
        if (c < ' ') return error.InvalidFont;
        var utf8: [4]u8 = undefined;
        try name.appendSlice(arena, utf8[0 .. std.unicode.utf8Encode(c, &utf8) catch return error.InvalidFont]);
    }
    return std.mem.trim(u8, name.items, " ");
}
