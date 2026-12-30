// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Looking at bytes and changing them.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const wheel = helpers.wheel;
const typeText = helpers.typeText;

/// Bytes that can be changed, and what was asked for.
const Bytes = struct {
    data: []u8,
    lowest: u64 = std.math.maxInt(u64),
    highest: u64 = 0,
    /// Those from here on cannot be read, but for the ones after them from the other one on.
    broken: [2]u64 = .{ std.math.maxInt(u64), std.math.maxInt(u64) },
    refuses: bool = false,

    fn source(b: *Bytes) flitz.HexView.Source {
        return .{ .context = b, .vtable = &.{ .size = size, .read = read, .write = write, .color = color } };
    }
    fn size(context: *anyopaque) u64 {
        return @as(*Bytes, @ptrCast(@alignCast(context))).data.len;
    }
    fn read(context: *anyopaque, at: u64, to: []u8) flitz.Widget.Error!usize {
        const b: *Bytes = @ptrCast(@alignCast(context));
        b.lowest = @min(b.lowest, at);
        b.highest = @max(b.highest, at + to.len);
        // This also fails if there are not so many.
        @memcpy(to, b.data[@intCast(at)..][0..to.len]);
        if (b.broken[1] <= at) return to.len;
        return @intCast(@min(to.len, b.broken[0] -| at));
    }
    fn write(context: *anyopaque, at: u64, bytes: []const u8) flitz.Widget.Error!bool {
        const b: *Bytes = @ptrCast(@alignCast(context));
        if (b.refuses) return false;
        @memcpy(b.data[@intCast(at)..][0..bytes.len], bytes);
        return true;
    }
    fn color(_: *anyopaque, at: u64) ?flitz.Color {
        return if (at == 2 or at == 3) .red else null;
    }
};

var moved: u32 = 0;
var changed: u32 = 0;
fn count(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *flitz.HexView = @ptrCast(@alignCast(data.?));
    if (v.reason == .moved) moved += 1 else changed += 1;
}

const HexTest = struct {
    s: Setup,
    window: *flitz.Window,
    v: *flitz.HexView,
    bytes: Bytes,
    memory: [4096]u8,

    /// With room for so many columns and rows.
    fn begin(t: *HexTest, n: usize, columns: u16, rows: u16) !void {
        try t.s.start();
        for (&t.memory, 0..) |*b, i| b.* = @truncate(i);
        t.bytes = .{ .data = t.memory[0..n] };
        t.window = try .create(900, 400, "test");
        t.v = try .create(&t.window.group, .{}, "");
        t.v.wanted_columns = columns;
        t.v.wanted_rows = rows;
        t.v.setSource(t.bytes.source());
        const w = &t.v.group.widget;
        w.setCallback(count, t.v);
        try w.fit();
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        _ = w.takeFocus();
        try app.check();
        moved = 0;
        changed = 0;
    }
    fn end(t: *HexTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    fn key(t: *HexTest, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try hold(&t.s, t.window, k, modifiers);
    }
    fn expectAt(t: *HexTest, cursor: u64, mark: u64) !void {
        try expectEqual([2]u64{ cursor, mark }, .{ t.v.cursor, t.v.mark });
    }
    /// The middle of a byte in the window.
    fn place(t: *HexTest, column: u64, row: i32, in_text: bool) [2]i32 {
        const z = t.v.sizes;
        const cell = if (in_text) z.text(t.v.columns, column) else z.number(column);
        const wide: i32 = if (in_text) 1 else 2;
        return .{ 2 + @divTrunc(z.place(cell) + z.place(cell + wide), 2), 2 + row * z.line + @divTrunc(z.line, 2) };
    }
    fn at(t: *HexTest, p: [2]i32, down: bool) !void {
        app.current.is_click = false;
        try mouse(&t.s, t.window, p[0], p[1], down);
    }
    fn clipboard(t: *HexTest, which: flitz.event.Clipboard, expected: []const u8) !void {
        try testing.expectEqualStrings(expected, t.s.headless.clipboards.get(which).items);
    }
};

test "bytes are only asked for when they can be seen" {
    var t: HexTest = undefined;
    try t.begin(4096, 16, 8);
    defer t.end();
    try expectEqual(16, t.v.columns);
    try expectEqual(8, t.v.full_rows);
    try expectEqual([2]u64{ 0, 128 }, .{ t.bytes.lowest, t.bytes.highest });
    t.bytes.lowest = 4096;
    try t.key(.end, .{ .ctrl = true });
    try t.expectAt(4095, 4095);
    try expectEqual([2]u64{ 4096 - 128, 4096 }, .{ t.bytes.lowest, t.bytes.highest });
    // The wheel goes three rows, and ends at the top.
    try wheel(&t.s, t.window, 50, 50, -1);
    try expectEqual(256 - 8 - 3, t.v.topRow());
    try wheel(&t.s, t.window, 50, 50, -0.5);
    try expectEqual(256 - 8 - 4, t.v.topRow());
    try wheel(&t.s, t.window, 50, 50, -0.5);
    try expectEqual(256 - 8 - 6, t.v.topRow());
    try wheel(&t.s, t.window, 50, 50, -1000);
    try expectEqual(0, t.v.topRow());
    // The cursor stays where it was.
    try t.expectAt(4095, 4095);
    try t.key(.left, .{});
    try expectEqual(256 - 8, t.v.topRow());
    // The scrollbar.
    t.v.bar.slider.change(100);
    try app.check();
    try expectEqual(100, t.v.topRow());
}

test "as many columns as there is room for" {
    var t: HexTest = undefined;
    try t.begin(4096, 16, 8);
    defer t.end();
    const w = &t.v.group.widget;
    const size = w.rect;
    t.v.scrollTo(101);
    w.resize(.init(0, 0, size.w - 1, size.h));
    try app.check();
    try expectEqual(8, t.v.columns);
    // What was at the top is still there.
    try expectEqual(202, t.v.topRow());
    w.resize(.init(0, 0, 10, size.h));
    try app.check();
    try expectEqual(1, t.v.columns);
    w.resize(size);
    try app.check();
    try expectEqual(101, t.v.topRow());
    // Without the characters there is room for more.
    t.v.shows_text = false;
    w.resize(.init(0, 0, 2 * size.w, size.h));
    try app.check();
    try expectEqual(32, t.v.columns);
    t.v.bytes_per_row = 10;
    w.relayout();
    try app.check();
    try expectEqual(10, t.v.columns);
    try expect((try w.measure()).w < size.w);
    // Nothing is hidden, so there is no scrollbar.
    t.bytes.data = t.memory[0..80];
    t.v.changed();
    try app.check();
    try expect(!t.v.bar.slider.widget.visible());
    try expectEqual(0, t.v.topRow());
    t.bytes.data = t.memory[0..81];
    t.v.changed();
    try app.check();
    try expect(t.v.bar.slider.widget.visible());
}

test "the keys go from byte to byte" {
    var t: HexTest = undefined;
    try t.begin(1000, 16, 8);
    defer t.end();
    const Case = struct { flitz.event.Key, flitz.event.Modifiers, u64, u64 };
    for ([_]Case{
        .{ .left, .{}, 0, 0 },
        .{ .up, .{}, 0, 0 },
        .{ .right, .{}, 1, 1 },
        .{ .down, .{}, 17, 17 },
        .{ .right, .{ .shift = true }, 18, 17 },
        .{ .down, .{ .shift = true }, 34, 17 },
        .{ .left, .{}, 33, 33 },
        .{ .home, .{ .shift = true }, 32, 33 },
        .{ .end, .{}, 47, 47 },
        .{ .page_down, .{}, 47 + 7 * 16, 47 + 7 * 16 },
        .{ .page_up, .{}, 47, 47 },
        .{ .page_up, .{}, 15, 15 },
        .{ .end, .{ .ctrl = true }, 999, 999 },
        .{ .right, .{}, 999, 999 },
        .{ .down, .{}, 999, 999 },
        .{ .up, .{}, 983, 983 },
        .{ .right, .{}, 984, 984 },
        // There is nothing below it.
        .{ .down, .{}, 984, 984 },
        .{ .page_down, .{}, 999, 999 },
        .{ .end, .{}, 999, 999 },
        .{ .home, .{ .ctrl = true }, 0, 0 },
        .{ .char('a'), .{ .ctrl = true }, 0, 999 },
    }, 0..) |case, i| {
        try t.key(case[0], case[1]);
        errdefer std.debug.print("case {d}\n", .{i});
        try t.expectAt(case[2], case[3]);
    }
    // Only for those that changed something.
    try expectEqual(16, moved);
    try expectEqual(0, changed);
    // A program does not get called for what it does itself.
    t.v.setCursor(5000);
    try t.expectAt(999, 999);
    t.v.select(10, 20);
    try expectEqual([2]u64{ 10, 20 }, t.v.selected());
    try expectEqual(16, moved);
    // Without any bytes.
    t.bytes.data = &.{};
    t.v.changed();
    try app.check();
    try expectEqual([2]u64{ 0, 0 }, t.v.selected());
    for ([_]flitz.event.Key{ .right, .down, .end, .page_down }) |k| try t.key(k, .{});
    try typeText(&t.s, t.window, "12");
    try t.at(.{ 50, 50 }, true);
    try t.at(.{ 50, 50 }, false);
    try t.key(.char('c'), .{ .ctrl = true });
    try expectEqual(16, moved);
}

test "selecting bytes with the mouse" {
    var t: HexTest = undefined;
    try t.begin(1000, 16, 8);
    defer t.end();
    try t.at(t.place(3, 1, false), true);
    try t.expectAt(19, 19);
    try expect(!t.v.in_text);
    const to = t.place(8, 2, false);
    try moveTo(&t.s, t.window, to[0], to[1]);
    try t.at(to, false);
    try t.expectAt(40, 19);
    // Ten numbers are enough to see what it is.
    t.v.select(19, 23);
    try t.key(.char('c'), .{ .ctrl = true });
    try t.clipboard(.clipboard, "13 14 15 16");
    // In the characters, from behind.
    try t.at(t.place(2, 4, true), true);
    try expect(t.v.in_text);
    const first = t.place(15, 3, true);
    try moveTo(&t.s, t.window, first[0], first[1]);
    try t.at(first, false);
    try t.expectAt(63, 66);
    try t.clipboard(.primary, "?@AB");
    // What has no character is a point.
    t.v.select(126, 130);
    try t.key(.char('c'), .{ .ctrl = true });
    try t.clipboard(.clipboard, "~...");
    flitz.HexView.max_copied = 3;
    defer flitz.HexView.max_copied = 16 << 20;
    t.v.select(65, 69);
    try t.key(.char('c'), .{ .ctrl = true });
    try t.clipboard(.clipboard, "~...");
    // Shift goes on from where it was, and the edges take the nearest byte.
    t.v.setCursor(3);
    try app.check();
    const p = t.place(0, 1, false);
    try t.s.headless.post(t.window, .{ .button = .{ .at = .{ .x = 4, .y = p[1], .modifiers = .{ .shift = true } }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try t.expectAt(16, 3);
    // The escape key ends it with what was selected before.
    try press(&t.s, t.window, .escape, "");
    try t.expectAt(3, 3);
    try moveTo(&t.s, t.window, to[0], to[1]);
    try t.at(to, false);
    try t.expectAt(3, 3);
    // Also if that was more than one byte.
    t.v.select(5, 9);
    try app.check();
    try t.at(to, true);
    try t.expectAt(40, 40);
    try press(&t.s, t.window, .escape, "");
    try t.expectAt(5, 8);
    try t.at(to, false);
}

test "composing characters over bytes" {
    var t: HexTest = undefined;
    try t.begin(100, 16, 8);
    defer t.end();
    const w = &t.v.group.widget;
    const new: flitz.platform.Incoming = .{ .composing = .{ .text = "ni", .caret = 2, .chosen = .{ 0, 2 } } };
    // Not where the numbers are.
    try t.s.headless.post(t.window, new);
    try app.check();
    try expect(app.composedIn(w) == null);
    try t.key(.f6, .{});
    t.v.setCursor(20);
    try app.check();
    const before = try testing.allocator.dupe(u32, t.window.surface.pixels);
    defer testing.allocator.free(before);
    try t.s.headless.post(t.window, new);
    try app.check();
    try testing.expectEqualStrings("ni", app.composedIn(w).?.text);
    // The letters, without the line below them.
    const z = t.v.sizes;
    const x: u32 = @intCast(2 + z.place(z.text(16, 4)));
    const y: u32 = @intCast(2 + z.line);
    try expect(helpers.firstInk(t.window, x, x + @as(u32, @intFromFloat(2 * z.character)), y, y + @as(u32, @intCast(z.line)) - 2) != null);
    try expectEqual(20, t.memory[20]);
    try t.s.headless.post(t.window, .{ .composing = .{ .text = "", .caret = 0, .chosen = .{ 0, 0 } } });
    try app.check();
    try testing.expectEqualSlices(u32, before, t.window.surface.pixels);
    t.v.read_only = true;
    try t.s.headless.post(t.window, new);
    try app.check();
    try expect(app.composedIn(w) == null);
}

test "selecting more bytes than can be seen" {
    var t: HexTest = undefined;
    try t.begin(1000, 16, 8);
    defer t.end();
    const p = t.place(1, 0, false);
    try t.at(p, true);
    const below = t.v.group.widget.rect.bottom() + 5;
    try moveTo(&t.s, t.window, p[0], below);
    try expect(t.v.group.widget.hasTimeout());
    const old = t.v.cursor;
    // As if the time had come.
    for (0..3) |_| {
        _ = t.v.group.widget.handle(.timeout);
        try app.check();
    }
    try expect(old + 3 * 16 <= t.v.cursor);
    try expect(3 <= t.v.topRow());
    try expectEqual(1, t.v.mark);
    try t.at(.{ p[0], below }, false);
    try expect(!t.v.group.widget.hasTimeout());
}

test "typing over bytes" {
    var t: HexTest = undefined;
    try t.begin(100, 16, 8);
    defer t.end();
    const m = &t.memory;
    try typeText(&t.s, t.window, "a");
    try expectEqual(0xa0, m[0]);
    try expect(t.v.second_digit);
    try t.expectAt(0, 0);
    try typeText(&t.s, t.window, "Bcg");
    try expectEqual([3]u8{ 0xab, 0xc1, 2 }, m[0..3].*);
    try t.expectAt(1, 1);
    // Back to the first digit.
    try t.key(.backspace, .{});
    try t.expectAt(1, 1);
    try expect(!t.v.second_digit);
    try typeText(&t.s, t.window, "3");
    try expectEqual(0x31, m[1]);
    try expectEqual(4, changed);
    // The first one of those that are selected is replaced.
    t.v.select(10, 13);
    try typeText(&t.s, t.window, "ff");
    try expectEqual([3]u8{ 0xff, 11, 12 }, m[10..13].*);
    try t.expectAt(11, 11);
    // In the characters.
    try t.key(.f6, .{});
    try typeText(&t.s, t.window, "Hi ");
    try expectEqual([4]u8{ 'H', 'i', ' ', 14 }, m[11..15].*);
    try press(&t.s, t.window, .none, "\u{e9}");
    try expectEqual([2]u8{ 0xc3, 0xa9 }, m[14..16].*);
    // At the end nothing is added.
    t.v.setCursor(99);
    try typeText(&t.s, t.window, "xy");
    try expectEqual('y', m[99]);
    try expectEqual(100, m[100]);
    try t.key(.f6, .{});
    changed = 0;
    t.bytes.refuses = true;
    try typeText(&t.s, t.window, "00");
    t.bytes.refuses = false;
    t.v.read_only = true;
    try typeText(&t.s, t.window, "00");
    t.v.read_only = false;
    // This one is not known, so half of it cannot be replaced.
    t.bytes.broken[0] = 99;
    try typeText(&t.s, t.window, "00");
    try expectEqual('y', m[99]);
    try expectEqual(0, changed);
}

test "pasting bytes" {
    var t: HexTest = undefined;
    try t.begin(100, 16, 8);
    defer t.end();
    const m = &t.memory;
    const w = &t.v.group.widget;
    const Paste = struct {
        fn of(v: *flitz.Widget, text: []const u8) bool {
            app.current.text = text;
            defer app.current.text = "";
            return v.handle(.paste);
        }
    };
    t.v.setCursor(4);
    try expect(Paste.of(w, "DE ad\nbeef "));
    try expectEqual([5]u8{ 0xde, 0xad, 0xbe, 0xef, 8 }, m[4..9].*);
    try expectEqual([2]u64{ 4, 8 }, t.v.selected());
    try expectEqual(1, changed);
    // Not a number, or only half of one.
    for ([_][]const u8{ "12 3x", "123", "1 2", "", "  " }) |text| try expect(Paste.of(w, text));
    try expectEqual([5]u8{ 0xde, 0xad, 0xbe, 0xef, 8 }, m[4..9].*);
    try expectEqual(1, changed);
    t.v.setCursor(98);
    try expect(Paste.of(w, "010203"));
    try expectEqual([3]u8{ 1, 2, 100 }, m[98..101].*);
    t.v.in_text = true;
    t.v.setCursor(0);
    try expect(Paste.of(w, "12 3x"));
    try testing.expectEqualStrings("12 3x", m[0..5]);
    t.v.read_only = true;
    try expect(!Paste.of(w, "abc"));
    // What was copied comes back the same.
    t.v.read_only = false;
    t.v.in_text = false;
    t.v.select(0, 5);
    try t.key(.char('c'), .{ .ctrl = true });
    t.v.setCursor(20);
    try t.key(.char('v'), .{ .ctrl = true });
    try app.check();
    try testing.expectEqualStrings("12 3x", m[20..25]);
}

test "finding bytes" {
    var t: HexTest = undefined;
    try t.begin(64, 16, 8);
    defer t.end();
    const all = try testing.allocator.alloc(u8, 200_000);
    defer testing.allocator.free(all);
    @memset(all, 0);
    t.bytes.data = all;
    t.v.changed();
    // Across the end of what is read at once, too.
    for ([_]usize{ 0, 1000, (64 << 10) - 1, (64 << 10) + 2, 199_997 }) |i| {
        @memcpy(all[i..][0..3], "abc");
        defer @memset(all[i..][0..3], 0);
        try expectEqual(i, try t.v.find("abc", 0));
        try expectEqual(i, try t.v.find("abc", i));
        try expectEqual(null, try t.v.find("abc", i + 1));
    }
    try expectEqual(null, try t.v.find("", 0));
    try expectEqual(null, try t.v.find("abc", 1 << 60));
    @memcpy(all[1000..][0..3], "abc");
    t.bytes.broken[0] = 1001;
    try expectEqual(null, try t.v.find("abc", 0));
}

test "bytes that cannot be read, and colors behind them" {
    var t: HexTest = undefined;
    try t.begin(128, 16, 8);
    defer t.end();
    const red = flitz.Color.red.pixel();
    const z = t.v.sizes;
    const left = 2 + z.place(z.number(2));
    // Without a gap between two of the same color.
    for ([_]i32{ left, 2 + z.place(z.number(3)) - 2, 2 + z.place(z.number(3) + 2) - 1 }) |x| try expectEqual(red, t.window.surface.at(@intCast(x), 3));
    try expect(t.window.surface.at(@intCast(2 + z.place(z.number(3) + 2) + 1), 3) != red);
    t.v.setCursor(127);
    try app.check();
    const before = try testing.allocator.dupe(u32, t.window.surface.pixels);
    defer testing.allocator.free(before);
    // Two rows are gone, and what is behind them is not.
    t.bytes.broken = .{ 40, 64 };
    t.v.changed();
    try app.check();
    const wide: usize = @intCast(t.window.surface.width);
    for (0..8) |row| {
        const from = (2 + row * @as(usize, @intCast(z.line))) * wide;
        const to = from + wide * @as(usize, @intCast(z.line));
        const same = std.mem.eql(u32, before[from..to], t.window.surface.pixels[from..to]);
        try expectEqual(row != 2 and row != 3, same);
    }
}
