// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Stars for how good something is.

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
const shared = @import("shared.zig");

const RatingTest = struct {
    s: Setup,
    window: *flitz.Window,
    k: *flitz.Rating,

    fn begin(t: *RatingTest) !void {
        try t.s.start();
        t.window = try .create(400, 200, "test");
        t.k = try .create(&t.window.group, .init(100, 50, 0, 0), "Stars:");
        try t.k.widget.fit();
        t.k.widget.setCallback(shared.countCall, null);
        shared.calls = 0;
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        try app.check();
    }
    fn end(t: *RatingTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    /// A place that stands for this value, if half stars count.
    fn place(t: *RatingTest, v: f64) ![2]i32 {
        const s = try t.k.sizesNow();
        const r = t.k.widget.rect;
        const whole = @ceil(v) - 1;
        const x = @as(i32, @intFromFloat(whole)) * (s.star + s.gap) + @divTrunc(if (v == whole + 1) 3 * s.star else s.star, 4);
        return .{ if (app.right_to_left) r.right() - 1 - x else r.x + x, r.y + @divTrunc(r.h, 2) };
    }
    fn click(t: *RatingTest, v: f64) !void {
        const p = try t.place(v);
        app.current.is_click = false;
        for ([_]bool{ true, false }) |down| try mouse(&t.s, t.window, p[0], p[1], down);
    }
};

test "clicking on stars" {
    for ([_]bool{ false, true }) |rtl| {
        var t: RatingTest = undefined;
        try t.begin();
        defer t.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try app.check();
        const k = t.k;
        try t.click(4);
        try expectEqual(4, k.value);
        // Whole ones only, unless the program says something else.
        try t.click(1.5);
        try expectEqual(2, k.value);
        k.step = 0.5;
        try t.click(1.5);
        try expectEqual(1.5, k.value);
        try expectEqual(3, shared.calls);
        // The same again takes it away.
        try t.click(1.5);
        try expectEqual(0, k.value);
        k.can_clear = false;
        try t.click(5);
        try t.click(5);
        try expectEqual(5, k.value);
        try expectEqual(5, shared.calls);
    }
}

test "dragging over stars" {
    var t: RatingTest = undefined;
    try t.begin();
    defer t.end();
    const k = t.k;
    k.setValue(3);
    const r = k.widget.rect;
    const one = try t.place(1);
    const four = try t.place(4);
    const y = one[1];
    // They show what it would be, but that is not the value yet.
    try moveTo(&t.s, t.window, one[0], y);
    try expectEqual(1, k.hovered);
    try mouse(&t.s, t.window, one[0], y, true);
    try moveTo(&t.s, t.window, four[0], y);
    try expectEqual(4, k.hovered);
    try expectEqual(3, k.value);
    try mouse(&t.s, t.window, four[0], y, false);
    try expectEqual(4, k.value);
    const End = struct { i32, i32, f64 };
    for ([_]End{
        // In front of the first one, behind the last one, and below.
        .{ r.x - 9, y, 0 },
        .{ r.right() + 20, y, 5 },
        .{ one[0], r.bottom() + 5, 5 },
    }) |to| {
        try mouse(&t.s, t.window, four[0], y, true);
        try moveTo(&t.s, t.window, to[0], to[1]);
        try mouse(&t.s, t.window, to[0], to[1], false);
        try expectEqual(to[2], k.value);
        try expectEqual(null, k.hovered);
    }
    try expectEqual(3, shared.calls);
    try mouse(&t.s, t.window, one[0], y, true);
    try press(&t.s, t.window, .escape, "");
    try mouse(&t.s, t.window, one[0], y, false);
    try expectEqual(5, k.value);
    // Back at the value it had before is no click on it.
    try mouse(&t.s, t.window, one[0], y, true);
    const five = try t.place(5);
    try moveTo(&t.s, t.window, five[0], y);
    try mouse(&t.s, t.window, five[0], y, false);
    try expectEqual(5, k.value);
    try expectEqual(3, shared.calls);
}

test "keys for stars" {
    var t: RatingTest = undefined;
    try t.begin();
    defer t.end();
    const k = t.k;
    try expect(k.widget.takeFocus());
    // From something between two steps to the next one.
    for ([_]struct { flitz.event.Key, f64 }{ .{ .right, 4 }, .{ .right, 5 }, .{ .right, 5 }, .{ .left, 4 }, .{ .home, 0 }, .{ .left, 0 }, .{ .end, 5 }, .{ .backspace, 0 } }, 0..) |step, i| {
        if (i == 0) k.setValue(3.7);
        try hold(&t.s, t.window, step[0], .{});
        try expectEqual(step[1], k.value);
    }
    try expectEqual(6, shared.calls);
    k.setValue(3.7);
    try hold(&t.s, t.window, .left, .{});
    try expectEqual(3, k.value);
    try press(&t.s, t.window, .none, "2");
    try expectEqual(2, k.value);
    // There are only five.
    try press(&t.s, t.window, .none, "6");
    try expectEqual(2, k.value);
    k.can_clear = false;
    try press(&t.s, t.window, .none, "0");
    try expectEqual(1, k.value);
    k.step = 0.1;
    for ([_]f64{ 1.1, 1.2, 1.3, 1.4, 1.5, 1.6, 1.7 }) |v| {
        try hold(&t.s, t.window, .right, .{});
        try expectEqual(v, k.value);
    }
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try hold(&t.s, t.window, .right, .{});
    try expectEqual(1.6, k.value);
}

test "stars that only show something" {
    var t: RatingTest = undefined;
    try t.begin();
    defer t.end();
    const k = t.k;
    k.setValue(2.5);
    k.setValue(std.math.nan(f64));
    try expectEqual(2.5, k.value);
    try app.check();
    // Two stars and a half are filled.
    const gold: u32 = 0xe89a00;
    const s = try k.sizesNow();
    const y: u32 = @intCast(k.widget.rect.y + @divTrunc(s.star, 2));
    for ([_]bool{ false, true }) |rtl| {
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try app.check();
        for (0..5) |i| {
            const middle = k.widget.rect.x + @as(i32, @intCast(i)) * (s.star + s.gap) + @divTrunc(s.star, 2);
            for ([_]i32{ -2, 2 }, 0..) |by, half| {
                const is_gold = t.window.surface.at(@intCast(middle + by), y) & 0xffffff == gold;
                try expectEqual(if (rtl) 4 < 2 * i + half else 2 * i + half < 5, is_gold);
            }
        }
    }
    k.setValue(9);
    try expectEqual(5, k.value);
    k.setValue(-1);
    try expectEqual(0, k.value);
    k.widget.throwFocus();
    k.read_only = true;
    try t.click(3);
    try expectEqual(0, k.value);
    try expectEqual(null, k.hovered);
    try expect(!k.widget.takeFocus());
    try expectEqual(0, shared.calls);
}
