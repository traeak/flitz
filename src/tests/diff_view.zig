// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Two texts beside each other.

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
const single = helpers.single;
const wheel = helpers.wheel;
const shared = @import("shared.zig");

/// Lines "1" to "40", but in the new text 10 is another one, 20 is gone, and there are two after 30.
fn texts(old: *std.ArrayList(u8), new: *std.ArrayList(u8)) !void {
    for (1..41) |i| {
        try old.print(testing.allocator, "{d}\n", .{i});
        if (i == 10) try new.appendSlice(testing.allocator, "ten\n") else if (i != 20) try new.print(testing.allocator, "{d}\n", .{i});
        if (i == 30) try new.appendSlice(testing.allocator, "a\nb\n");
    }
}

const DiffTest = struct {
    s: Setup,
    window: *flitz.Window,
    v: *flitz.DiffView,

    /// With room for six lines.
    fn begin(t: *DiffTest) !void {
        try t.s.start();
        t.window = try .create(900, 400, "test");
        t.v = try .create(&t.window.group, .{}, "");
        t.v.wanted_rows = 6;
        var old: std.ArrayList(u8) = .empty;
        defer old.deinit(testing.allocator);
        var new: std.ArrayList(u8) = .empty;
        defer new.deinit(testing.allocator);
        try texts(&old, &new);
        try t.v.setTexts(old.items, new.items);
        const w = &t.v.group.widget;
        w.setCallback(shared.countCall, null);
        try w.fit();
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        _ = w.takeFocus();
        try app.check();
        shared.calls = 0;
    }
    fn end(t: *DiffTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    fn place(t: *DiffTest, i: i32, side: flitz.DiffView.Side) [2]i32 {
        const r = t.v.area.view;
        const at_left = (side == .old) != app.right_to_left;
        return .{ if (at_left) r.x + 60 else r.right() - 60, r.y + i * t.v.line + @divTrunc(t.v.line, 2) };
    }
    fn click(t: *DiffTest, i: i32, side: flitz.DiffView.Side, modifiers: flitz.event.Modifiers) !void {
        const p = t.place(i, side);
        try single(&t.s, t.window, p[0], p[1], modifiers);
    }
    fn expectCopy(t: *DiffTest, expected: []const u8) !void {
        try hold(&t.s, t.window, @fromBackingInt('c'), .{ .ctrl = true });
        try testing.expectEqualStrings(expected, t.s.headless.clipboards.get(.clipboard).items);
    }
    fn expectSelected(t: *DiffTest, cursor: usize, mark: usize, side: flitz.DiffView.Side) !void {
        const s = t.v.selection;
        try expectEqual(cursor, s.cursor);
        try expectEqual(mark, s.mark);
        try expectEqual(side, s.side);
    }
};

test "rows of two texts" {
    var t: DiffTest = undefined;
    try t.begin();
    defer t.end();
    const v = t.v;
    try expectEqual(3, v.parts.len);
    try expectEqual(42, v.rows.items.len);
    const Expected = struct { usize, flitz.DiffView.Row };
    for ([_]Expected{
        .{ 0, .{ .kind = .same, .old = 0, .new = 0 } },
        .{ 9, .{ .kind = .changed, .old = 9, .new = 9 } },
        .{ 19, .{ .kind = .removed, .old = 19, .new = 19 } },
        .{ 20, .{ .kind = .same, .old = 20, .new = 19 } },
        .{ 30, .{ .kind = .added, .old = 30, .new = 29 } },
        .{ 31, .{ .kind = .added, .old = 30, .new = 30 } },
        .{ 41, .{ .kind = .same, .old = 39, .new = 40 } },
    }) |e| try expectEqual(e[1], v.rows.items[e[0]]);
    // With two lines around them.
    try v.setContext(2);
    try app.check();
    try expectEqual([3]usize{ 3, 9, 15 }, v.starts.items[0..3].*);
    try expectEqual(flitz.DiffView.Row{ .kind = .folded, .old = 0, .new = 0, .n = 7 }, v.rows.items[0]);
    try expectEqual(flitz.DiffView.Row{ .kind = .folded, .old = 12, .new = 12, .n = 5 }, v.rows.items[6]);
    try expectEqual(flitz.DiffView.Row{ .kind = .folded, .old = 32, .new = 33, .n = 8 }, v.rows.items[19]);
    try expectEqual(20, v.rows.items.len);
    // One line is not worth it, and with this many nothing is left.
    try v.setContext(4);
    try expectEqual(flitz.DiffView.Row{ .kind = .same, .old = 14, .new = 14 }, v.rows.items[1 + 4 + 1 + 4]);
    try v.setContext(std.math.maxInt(usize));
    try expectEqual(42, v.rows.items.len);
    // Nothing differs, or everything.
    try v.setTexts("a\nb\n", "a\nb");
    try expectEqual(0, v.parts.len);
    try expectEqual(1, v.rows.items.len);
    try v.setContext(null);
    try expectEqual(2, v.rows.items.len);
    try expect(!v.next() and !v.previous());
    try v.setTexts("", "a\nb");
    try app.check();
    try expectEqual(1, v.parts.len);
    try v.setTexts("", "");
    try app.check();
    try hold(&t.s, t.window, .down, .{});
    try expectEqual(null, v.selection.cursor);
}

test "going from one difference to the next" {
    var t: DiffTest = undefined;
    try t.begin();
    defer t.end();
    const v = t.v;
    try expectEqual(null, v.current());
    try expect(v.next());
    try t.expectSelected(9, 9, .new);
    try expectEqual(0, v.current());
    try app.check();
    // There are two lines below it.
    try expectEqual([2]usize{ 6, 12 }, v.inView());
    // It does not scroll if it is in view already, also if there is only one.
    v.area.scrollTo(0, 5 * v.line);
    v.goTo(0);
    try app.check();
    try expectEqual([2]usize{ 5, 11 }, v.inView());
    try expect(v.next());
    try t.expectSelected(19, 19, .old);
    try expect(v.next());
    try t.expectSelected(30, 31, .new);
    try app.check();
    try expectEqual([2]usize{ 28, 34 }, v.inView());
    try expect(!v.next());
    try expectEqual(2, v.current());
    try expectEqual(0, shared.calls);
    // With the keys it calls back.
    try press(&t.s, t.window, @fromBackingInt('p'), "p");
    try expectEqual(1, v.current());
    // What is seen already does not move.
    try expectEqual([2]usize{ 17, 23 }, v.inView());
    try hold(&t.s, t.window, .up, .{ .ctrl = true });
    try expectEqual(0, v.current());
    try expectEqual(2, shared.calls);
    try hold(&t.s, t.window, .up, .{ .ctrl = true });
    try expectEqual(2, shared.calls);
    try hold(&t.s, t.window, .down, .{ .ctrl = true });
    try press(&t.s, t.window, @fromBackingInt('n'), "n");
    try expectEqual(2, v.current());
    // The keys keep the cursor in view.
    try hold(&t.s, t.window, .end, .{});
    try expectEqual([2]usize{ 36, 42 }, v.inView());
    // From something between them.
    try hold(&t.s, t.window, .home, .{});
    try expectEqual([2]usize{ 0, 6 }, v.inView());
    try expectEqual(null, v.current());
    try press(&t.s, t.window, @fromBackingInt('n'), "n");
    try expectEqual(0, v.current());
    v.selection.cursor = null;
    try expect(v.previous());
    try expectEqual(2, v.current());
}

test "selecting and copying one side" {
    for ([_]bool{ false, true }) |rtl| {
        var t: DiffTest = undefined;
        try t.begin();
        defer t.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const v = t.v;
        v.area.scrollTo(v.area.x, 8 * v.line);
        try app.check();
        try t.click(0, .old, .{});
        try t.expectSelected(8, 8, .old);
        try t.click(2, .new, .{ .shift = true });
        try t.expectSelected(10, 8, .old);
        try t.expectCopy("9\n10\n11\n");
        try testing.expectEqualStrings("9\n10\n11\n", t.s.headless.clipboards.get(.primary).items);
        try hold(&t.s, t.window, .f6, .{});
        try t.expectCopy("9\nten\n11\n");
        // Dragging stays on its side, and the escape key ends it.
        const from = t.place(1, .new);
        const to = t.place(3, .old);
        app.current.is_click = false;
        try mouse(&t.s, t.window, from[0], from[1], true);
        try moveTo(&t.s, t.window, to[0], to[1]);
        try t.expectSelected(11, 9, .new);
        try press(&t.s, t.window, .escape, "");
        try t.expectSelected(10, 8, .new);
        try mouse(&t.s, t.window, to[0], to[1], false);
        try t.expectSelected(10, 8, .new);
        // It goes on below the view.
        try mouse(&t.s, t.window, from[0], from[1], true);
        try moveTo(&t.s, t.window, from[0], 390);
        for (0..3) |_| _ = v.group.widget.handle(.timeout);
        try mouse(&t.s, t.window, from[0], 390, false);
        try t.expectSelected(16, 9, .new);
        try expect(!v.group.widget.hasTimeout());
        // A line that is not on this side is left out.
        v.goTo(1);
        try hold(&t.s, t.window, .down, .{ .shift = true });
        try t.expectCopy("20\n21\n");
        try hold(&t.s, t.window, .f6, .{});
        try t.expectCopy("21\n");
    }
}

test "unfolding equal lines" {
    var t: DiffTest = undefined;
    try t.begin();
    defer t.end();
    const v = t.v;
    try v.setContext(2);
    try app.check();
    // Copying has all of them.
    try hold(&t.s, t.window, .home, .{});
    try hold(&t.s, t.window, .down, .{ .shift = true });
    try t.expectCopy("1\n2\n3\n4\n5\n6\n7\n8\n");
    try t.click(0, .old, .{ .shift = true });
    try expectEqual(20, v.rows.items.len);
    try t.click(0, .old, .{});
    try expectEqual(26, v.rows.items.len);
    try t.expectSelected(0, 0, .old);
    // The next one, with the keyboard.
    for (0..12) |_| try hold(&t.s, t.window, .down, .{});
    try expectEqual(.folded, v.rows.items[12].kind);
    const top = v.area.y;
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(30, v.rows.items.len);
    try expectEqual(top, v.area.y);
    try t.expectSelected(12, 12, .old);
    // Nothing is folded there now.
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(2, v.opened.items.len);
    // Others are as they were, and all are folded again if there are other texts.
    try expectEqual(.folded, v.rows.items[29].kind);
    try v.setContext(2);
    try expectEqual(20, v.rows.items.len);
}

test "both sides scroll together" {
    for ([_]bool{ false, true }) |rtl| {
        var t: DiffTest = undefined;
        try t.begin();
        defer t.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const v = t.v;
        const a = &v.area;
        try app.check();
        try expectEqual(a.view.w, a.content.w);
        const p = t.place(1, .new);
        try wheel(&t.s, t.window, p[0], p[1], 1);
        try expectEqual([2]usize{ 3, 9 }, v.inView());
        const long: [120]u8 = @splat('m');
        try v.setTexts("1\n2\n3\n4\n5\n6\n7\n8\n9\n10\n", "");
        try app.check();
        try expectEqual([2]usize{ 0, 6 }, v.inView());
        try v.setTexts(&long, "m");
        try app.check();
        try expect(a.horizontal_bar.slider.widget.visible());
        const begins = if (rtl) a.content.w - a.view.w else 0;
        try expectEqual(begins, a.x);
        // A new scrollbar at the side takes room at once, and not only in the next layout.
        const more = long ++ "\n1\n2\n3\n4\n5\n6\n7\n8";
        const own = &v.group.widget;
        const lower = own.rect.h;
        own.resize(.init(0, 0, own.rect.w, 2 * lower));
        try v.setTexts(more, "m");
        try app.check();
        try expect(!a.vertical_bar.slider.widget.visible());
        own.resize(.init(0, 0, own.rect.w, lower));
        try app.check();
        try expect(a.vertical_bar.slider.widget.visible());
        const hidden = a.content.w - a.view.w;
        v.group.widget.relayout();
        try app.check();
        try expectEqual(hidden, a.content.w - a.view.w);
        try v.setTexts(&long, "m");
        try app.check();
        // At the other end of the bar the end of the longest line is in view.
        const s = try app.fonts.width(.courier, 12, &long);
        const over = a.content.w - a.view.w;
        const half = @divTrunc(a.view.w, 2);
        const seen = @as(i32, @intFromFloat(s)) - over;
        try expect(0 < seen and seen < half);
        // It stays there with another size.
        const on: flitz.event.Key = if (rtl) .left else .right;
        for (0..3) |_| try hold(&t.s, t.window, on, .{});
        const moved: i32 = @intCast(@abs(a.x - begins));
        try expectEqual(3 * v.line, moved);
        const w = &v.group.widget;
        w.resize(.init(0, 0, w.rect.w - 40, w.rect.h));
        try app.check();
        try expectEqual(moved, if (rtl) a.content.w - a.view.w - a.x else a.x);
        try expectEqual(over + 20, a.content.w - a.view.w);
    }
}

test "the row for folded lines goes over both sides" {
    var t: DiffTest = undefined;
    try t.begin();
    defer t.end();
    try t.v.setContext(2);
    try app.check();
    const r = t.v.area.view;
    // Along its lower edge, where no text is.
    const y: u32 = @intCast(r.y + t.v.line - 1);
    const first = t.window.surface.at(@intCast(r.x), y);
    var others: usize = 0;
    for (@intCast(r.x)..@intCast(r.right())) |x| {
        try expectEqual(first, t.window.surface.at(@intCast(x), y));
        others += @intFromBool(t.window.surface.at(@intCast(x), y + 1) != t.window.surface.at(@intCast(r.x + 1), y + 1));
    }
    try expect(0 < others);
}

test "colors of differences" {
    var t: DiffTest = undefined;
    try t.begin();
    defer t.end();
    const v = t.v;
    try v.setTexts("same\nsome old words\nabc\ngone\n", "same\nsome new words\nxyz\n");
    try app.check();
    const r = v.area.view;
    const Count = struct {
        fn of(window: *flitz.Window, x0: i32, x1: i32, y: i32, color: flitz.Color) usize {
            var n: usize = 0;
            const wanted: u32 = @backingInt(color) >> 8;
            for (@intCast(x0)..@intCast(x1)) |x| n += @intFromBool(window.surface.at(@intCast(x), @intCast(y)) & 0xffffff == wanted);
            return n;
        }
    };
    const middle = r.x + @divTrunc(r.w, 2);
    const each = try app.fonts.advance(.courier, 12, '0');
    // Only the words that differ are strong, but for the "e" and the "w" that are also at the edges.
    for ([_]flitz.Color{ flitz.DiffView.old_color, flitz.DiffView.new_color }, [_][2]i32{ .{ r.x, middle }, .{ middle, r.right() } }) |color, x| {
        const n = Count.of(t.window, x[0], x[1], r.y + v.line, color);
        try expect(@as(usize, @intFromFloat(3 * each)) <= n and n <= @as(usize, @intFromFloat(3 * each)) + 2);
        // Lines without anything in common have no such part.
        for ([_]i32{ 0, 2, 3 }) |i| try expectEqual(0, Count.of(t.window, x[0], x[1], r.y + i * v.line, color));
    }
}
