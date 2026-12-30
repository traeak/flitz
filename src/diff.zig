// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Finds out how two texts differ, line by line. This is the algorithm of Eugene W. Myers, "An O(ND) Difference Algorithm and
//! Its Variations", in the variation that needs little memory. If texts are very different it stops looking for the shortest
//! answer, so that it does not take forever.

const std = @import("std");
const Error = error{OutOfMemory};

/// These old lines were replaced with these new ones. One of both may be empty. What is between two parts is the same.
pub const Part = struct { old: usize, old_end: usize, new: usize, new_end: usize };

/// After so many differences in one piece it takes the best that it has found.
const patience = 1000;

/// The lines are without their line feeds. One at the end of the text does not begin another line. The list is for the caller to
/// free, but the text is not copied.
pub fn split(gpa: std.mem.Allocator, text: []const u8) Error![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    errdefer out.deinit(gpa);
    var at: usize = 0;
    while (at < text.len) {
        const end = std.mem.indexOfScalarPos(u8, text, at, '\n') orelse text.len;
        try out.append(gpa, std.mem.trimEnd(u8, text[at..end], "\r"));
        at = end + 1;
    }
    return out.toOwnedSlice(gpa);
}

/// The parts that differ, from the first to the last. They are for the caller to free.
pub fn compare(gpa: std.mem.Allocator, old: []const []const u8, new: []const []const u8) Error![]Part {
    // Equal lines get the same number.
    var numbers: std.StringHashMapUnmanaged(u32) = .empty;
    defer numbers.deinit(gpa);
    const a = try gpa.alloc(u32, old.len);
    defer gpa.free(a);
    const b = try gpa.alloc(u32, new.len);
    defer gpa.free(b);
    for ([_][]const []const u8{ old, new }, [_][]u32{ a, b }) |lines, out| for (lines, out) |line, *n| {
        const next = numbers.count();
        const found = try numbers.getOrPut(gpa, line);
        if (!found.found_existing) found.value_ptr.* = next;
        n.* = found.value_ptr.*;
    };
    return compareNumbers(gpa, a, b);
}

fn compareNumbers(gpa: std.mem.Allocator, a: []const u32, b: []const u32) Error![]Part {
    const limit: usize = @min(patience, (a.len + b.len) / 2 + 1);
    var k: Comparing = .{ .a = a, .b = b, .limit = @intCast(limit), .forward = &.{}, .backward = &.{}, .gone = .{}, .come = .{} };
    k.forward = try gpa.alloc(i64, 2 * limit + 3);
    defer gpa.free(k.forward);
    k.backward = try gpa.alloc(i64, 2 * limit + 3);
    defer gpa.free(k.backward);
    k.gone = try .initEmpty(gpa, a.len);
    defer k.gone.deinit(gpa);
    k.come = try .initEmpty(gpa, b.len);
    defer k.come.deinit(gpa);
    k.run(0, a.len, 0, b.len);

    var out: std.ArrayList(Part) = .empty;
    errdefer out.deinit(gpa);
    var i: usize = 0;
    var j: usize = 0;
    while (i < a.len or j < b.len) {
        const part: Part = .{ .old = i, .new = j, .old_end = end: {
            while (i < a.len and k.gone.isSet(i)) i += 1;
            break :end i;
        }, .new_end = end: {
            while (j < b.len and k.come.isSet(j)) j += 1;
            break :end j;
        } };
        if (part.old < i or part.new < j) {
            try out.append(gpa, part);
        } else {
            i += 1;
            j += 1;
        }
    }
    return out.toOwnedSlice(gpa);
}

const Comparing = struct {
    a: []const u32,
    b: []const u32,
    limit: i64,
    /// How far one gets on each diagonal, from the start and from the end.
    forward: []i64,
    backward: []i64,
    gone: std.DynamicBitSetUnmanaged,
    come: std.DynamicBitSetUnmanaged,

    fn run(k: *Comparing, a_start: usize, a_stop: usize, b_start: usize, b_stop: usize) void {
        var a0 = a_start;
        var a1 = a_stop;
        var b0 = b_start;
        var b1 = b_stop;
        while (true) {
            while (a0 < a1 and b0 < b1 and k.a[a0] == k.b[b0]) {
                a0 += 1;
                b0 += 1;
            }
            while (a0 < a1 and b0 < b1 and k.a[a1 - 1] == k.b[b1 - 1]) {
                a1 -= 1;
                b1 -= 1;
            }
            if (a0 == a1 or b0 == b1) {
                k.gone.setRangeValue(.{ .start = a0, .end = a1 }, true);
                k.come.setRangeValue(.{ .start = b0, .end = b1 }, true);
                return;
            }
            const x, const y = k.middle(k.a[a0..a1], k.b[b0..b1]);
            // The smaller one by itself, so that there are never many of them inside of each other.
            if (x + y < (a1 - a0 + b1 - b0) / 2) {
                k.run(a0, a0 + x, b0, b0 + y);
                a0 += x;
                b0 += y;
            } else {
                k.run(a0 + x, a1, b0 + y, b1);
                a1 = a0 + x;
                b1 = b0 + y;
            }
        }
    }

    /// A place that the best way goes through, which is neither the start nor the end. Their first lines differ, and their last
    /// ones.
    fn middle(k: *Comparing, a: []const u32, b: []const u32) [2]usize {
        const n: i64 = @intCast(a.len);
        const m: i64 = @intCast(b.len);
        const delta = n - m;
        const is_odd = @mod(delta, 2) == 1;
        k.at(k.forward, 1).* = 0;
        k.at(k.backward, 1).* = 0;
        var best: [2]i64 = .{ 1, 0 };
        var d: i64 = 0;
        while (d <= k.limit) : (d += 1) {
            for ([_]bool{ true, false }) |is_forward| {
                const v = if (is_forward) k.forward else k.backward;
                const other = if (is_forward) k.backward else k.forward;
                // The other one has gone so many steps.
                const steps = if (is_forward) d - 1 else d;
                var diagonal = -d;
                while (diagonal <= d) : (diagonal += 2) {
                    const down = diagonal == -d or (diagonal != d and k.at(v, diagonal - 1).* < k.at(v, diagonal + 1).*);
                    var x = if (down) k.at(v, diagonal + 1).* else k.at(v, diagonal - 1).* + 1;
                    var y = x - diagonal;
                    while (x < n and y < m) {
                        const same = if (is_forward)
                            a[@intCast(x)] == b[@intCast(y)]
                        else
                            a[@intCast(n - 1 - x)] == b[@intCast(m - 1 - y)];
                        if (!same) break;
                        x += 1;
                        y += 1;
                    }
                    k.at(v, diagonal).* = x;
                    if (n < x or m < y) continue;
                    if (is_forward and best[0] + best[1] < x + y) best = .{ x, y };
                    const facing = delta - diagonal;
                    if (is_forward == is_odd and -steps <= facing and facing <= steps and n <= x + k.at(other, facing).*) {
                        return if (is_forward) .{ @intCast(x), @intCast(y) } else .{ @intCast(n - x), @intCast(m - y) };
                    }
                }
            }
        }
        return .{ @intCast(best[0]), @intCast(best[1]) };
    }

    fn at(k: *const Comparing, v: []i64, diagonal: i64) *i64 {
        return &v[@intCast(diagonal + k.limit + 1)];
    }
};

/// Fails if the parts do not make one text of the other. Returns how many lines they have.
fn check(a: []const u32, b: []const u32, parts: []const Part) !usize {
    var i: usize = 0;
    var j: usize = 0;
    var n: usize = 0;
    for (parts) |p| {
        try std.testing.expectEqualSlices(u32, a[i..p.old], b[j..p.new]);
        try std.testing.expect(p.old < p.old_end or p.new < p.new_end);
        n += p.old_end - p.old + p.new_end - p.new;
        i = p.old_end;
        j = p.new_end;
    }
    try std.testing.expectEqualSlices(u32, a[i..], b[j..]);
    return n;
}

test "the shortest way from one text to the other" {
    const gpa = std.testing.allocator;
    var random: std.Random.DefaultPrng = .init(7);
    const r = random.random();
    for (0..3000) |_| {
        var a: [12]u32 = undefined;
        var b: [12]u32 = undefined;
        const kinds = 1 + r.uintLessThan(u32, 6);
        for (&a) |*x| x.* = r.uintLessThan(u32, kinds);
        for (&b) |*x| x.* = r.uintLessThan(u32, kinds);
        const n = r.uintLessThan(usize, 13);
        const m = r.uintLessThan(usize, 13);
        // The longest that both have, by trying everything.
        var longest: [13][13]usize = @splat(@splat(0));
        for (0..n) |i| for (0..m) |j| {
            longest[i + 1][j + 1] = if (a[i] == b[j]) longest[i][j] + 1 else @max(longest[i][j + 1], longest[i + 1][j]);
        };
        const parts = try compareNumbers(gpa, a[0..n], b[0..m]);
        defer gpa.free(parts);
        try std.testing.expectEqual(n + m - 2 * longest[n][m], try check(a[0..n], b[0..m], parts));
    }
}

test "texts that are very different" {
    const gpa = std.testing.allocator;
    var random: std.Random.DefaultPrng = .init(7);
    const r = random.random();
    const a = try gpa.alloc(u32, 20_000);
    defer gpa.free(a);
    const b = try gpa.alloc(u32, 15_000);
    defer gpa.free(b);
    for ([_]u32{ 50, 1 << 31 }) |kinds| {
        for (a) |*x| x.* = r.uintLessThan(u32, kinds);
        for (b) |*x| x.* = r.uintLessThan(u32, kinds);
        const parts = try compareNumbers(gpa, a, b);
        defer gpa.free(parts);
        _ = try check(a, b, parts);
    }
}

test compare {
    const gpa = std.testing.allocator;
    const old = try split(gpa, "one\r\ntwo\nthree\n");
    defer gpa.free(old);
    const new = try split(gpa, "one\nthree\n\nfour");
    defer gpa.free(new);
    try std.testing.expectEqual(3, old.len);
    try std.testing.expectEqual(4, new.len);
    const parts = try compare(gpa, old, new);
    defer gpa.free(parts);
    try std.testing.expectEqualSlices(Part, &.{
        .{ .old = 1, .old_end = 2, .new = 1, .new_end = 1 },
        .{ .old = 3, .old_end = 3, .new = 2, .new_end = 4 },
    }, parts);
    const none = try split(gpa, "");
    defer gpa.free(none);
    try std.testing.expectEqual(0, none.len);
}
