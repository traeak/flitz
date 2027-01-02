// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A point for two numbers, and a curve through points.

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
const shared = @import("shared.zig");
const Point = flitz.CurveInput.Point;

fn Of(comptime T: type) type {
    return struct {
        s: Setup,
        window: *flitz.Window,
        t: *T,

        /// The field is 201 pixels wide and 101 high.
        fn begin(x: *@This()) !void {
            try x.s.start();
            x.window = try .create(400, 300, "test");
            x.t = try .create(&x.window.group, .init(0, 0, 200, 200), "");
            const r = x.t.field();
            x.t.widget.resize(.init(50, 60, 200 - r.w + 201, 200 - r.h + 101));
            x.t.widget.setCallback(shared.countCall, null);
            shared.calls = 0;
            try x.window.show();
            try x.s.headless.post(x.window, .focus_in);
            _ = x.t.widget.takeFocus();
            try app.check();
            try expectEqual(201, x.t.field().w);
        }
        fn end(x: *@This()) void {
            x.window.destroy();
            flitz.deinit();
        }
        /// In the window, for parts from 0 to 1.
        fn at(x: *@This(), across: f32, up: f32) [2]i32 {
            const r = x.t.field();
            return .{ 50 + r.x + @as(i32, @intFromFloat(@round(across * 200))), 60 + r.y + 100 - @as(i32, @intFromFloat(@round(up * 100))) };
        }
        fn push(x: *@This(), p: [2]i32, down: bool) !void {
            try mouse(&x.s, x.window, p[0], p[1], down);
        }
        fn move(x: *@This(), p: [2]i32) !void {
            try moveTo(&x.s, x.window, p[0], p[1]);
        }
        fn pixel(x: *@This(), p: [2]i32) u32 {
            return x.window.surface.at(@intCast(p[0]), @intCast(p[1])) & 0xffffff;
        }
    };
}

fn expectValues(p: *flitz.PointInput, across: f64, up: f64) !void {
    try testing.expectApproxEqAbs(across, p.across.value, 0.00001);
    try testing.expectApproxEqAbs(up, p.up.value, 0.00001);
}

test "a point with the mouse" {
    var x: Of(flitz.PointInput) = undefined;
    try x.begin();
    defer x.end();
    const p = x.t;
    try expectValues(p, 0.5, 0.5);
    p.setRange(.across, -10, 10, 1);
    p.setRange(.up, 100, 0, 0);
    p.setValues(0, 100);
    try expectEqual(0, shared.calls);
    try app.check();
    // At its edge it does not jump.
    const start = x.at(0.5, 0);
    try x.push(.{ start[0] + 2, start[1] - 2 }, true);
    try expectValues(p, 0, 100);
    try x.move(.{ start[0] + 22, start[1] - 12 });
    try expectValues(p, 2, 90);
    try expectEqual(1, shared.calls);
    // Only whole numbers, and no further than the edge.
    try x.move(.{ start[0] + 25, start[1] - 12 });
    try expectValues(p, 2, 90);
    try expectEqual(1, shared.calls);
    try x.move(.{ 399, 0 });
    try expectValues(p, 10, 0);
    try press(&x.s, x.window, .escape, "");
    try expectValues(p, 0, 100);
    try expectEqual(3, shared.calls);
    try x.move(x.at(0.2, 0.2));
    try x.push(x.at(0.2, 0.2), false);
    try expectValues(p, 0, 100);
    try expect(!p.widget.handle(.cancel));
    // Elsewhere it goes there at once.
    try single(&x.s, x.window, x.at(0.2, 0.25)[0], x.at(0.2, 0.25)[1], .{});
    try expectValues(p, -6, 75);
    try expectEqual(4, shared.calls);
    try expect(!p.widget.handle(.cancel));
    // A click on the point changes nothing, also if it is between two pixels.
    p.setRange(.across, 0, 1, 0);
    p.setRange(.up, 0, 1, 0);
    p.setValues(0.5012, 0.2);
    try single(&x.s, x.window, x.at(0.5, 0.2)[0], x.at(0.5, 0.2)[1], .{});
    try expectValues(p, 0.5012, 0.2);
    try expectEqual(4, shared.calls);
    // One that the program has put outside comes back.
    p.setValues(3, 0.2);
    try x.push(x.at(1, 0.2), true);
    try x.move(.{ 399, x.at(1, 0.2)[1] });
    try expectValues(p, 1, 0.2);
    p.widget.hide();
    try expectEqual(null, p.held);
    // Nothing to choose from.
    p.setRange(.across, 5, 5, 0);
    p.setValues(5, 0.2);
    p.widget.show();
    try app.check();
    try expectEqual(p.field().x, p.place()[0]);
}

test "a point with keys" {
    for ([_]bool{ false, true }) |rtl| {
        var x: Of(flitz.PointInput) = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const p = x.t;
        p.setRange(.across, 0, 200, 5);
        p.setRange(.up, 1, 0, 0);
        p.setValues(100, 0.5);
        const Step = struct { flitz.event.Key, bool, f64, f64 };
        for ([_]Step{
            .{ .right, false, 105, 0.5 },
            .{ .left, true, 55, 0.5 },
            .{ .up, false, 55, 0.49 },
            .{ .down, true, 55, 0.59 },
            .{ .left, true, 5, 0.59 },
            .{ .left, true, 0, 0.59 },
            .{ .left, false, 0, 0.59 },
        }) |step| {
            try hold(&x.s, x.window, step[0], .{ .shift = step[1] });
            try expectValues(p, step[2], step[3]);
        }
        try expectEqual(6, shared.calls);
        // Not below the minimum.
        p.setRange(.across, 10, 20, 0);
        p.setValues(10, 0.59);
        try hold(&x.s, x.window, .left, .{});
        try expectValues(p, 10, 0.59);
        // Both lines cross in it.
        try app.check();
        const at = x.at(0, 0.41);
        try expectEqual(flitz.Color.windows_blue.pixel(), x.pixel(at));
        try expect(x.pixel(.{ at[0] + 100, at[1] }) != 0xffffff);
        try expectEqual(0xffffff, x.pixel(.{ at[0] + 100, at[1] + 1 }));
    }
}

const CurveTest = Of(flitz.CurveInput);

fn expectPoints(k: *flitz.CurveInput, points: []const [2]f32, current: usize) !void {
    try expectEqual(points.len, k.points.items.len);
    for (points, k.points.items) |a, b| {
        try testing.expectApproxEqAbs(a[0], b.x, 0.0001);
        try testing.expectApproxEqAbs(a[1], b.y, 0.0001);
    }
    try expectEqual(current, k.current);
}

const middle = [_]Point{ .{ .x = 1, .y = 1 }, .{ .x = 0.5, .y = 0.4 }, .{ .x = -3, .y = std.math.nan(f32) } };

test "moving points of a curve" {
    var x: CurveTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.t;
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 1, 1 } }, 0);
    try k.setPoints(&middle);
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 0);
    const p = x.at(0.5, 0.4);
    try x.push(.{ p[0] + 3, p[1] }, true);
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 1);
    try expectEqual(1, shared.calls);
    try x.move(.{ p[0] + 23, p[1] - 10 });
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.6, 0.5 }, .{ 1, 1 } }, 1);
    // Not past the others.
    try x.move(.{ x.at(1, 0)[0] + 10, p[1] });
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.998, 0.4 }, .{ 1, 1 } }, 1);
    try x.move(.{ x.at(0, 0)[0] - 10, p[1] });
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.002, 0.4 }, .{ 1, 1 } }, 1);
    try press(&x.s, x.window, .escape, "");
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 0);
    try x.push(p, false);
    try expect(!k.widget.handle(.cancel));
    // The first one may leave the edge.
    try x.push(x.at(0, 0), true);
    try x.move(x.at(0.1, 0.2));
    try x.push(x.at(0.1, 0.2), false);
    try expectPoints(k, &.{ .{ 0.1, 0.2 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 0);
    try expectEqual(null, k.before);
    // The nearer one of two.
    try k.setPoints(&.{ .{ .x = 0.5, .y = 0.4 }, .{ .x = 0.53, .y = 0.4 }, .{ .x = 1, .y = 1 } });
    const q = x.at(0.53, 0.4);
    try x.push(.{ q[0] - 2, q[1] }, true);
    try expectEqual(1, k.current);
    k.widget.hide();
    try expect(k.before == null);
}

test "adding and removing points of a curve" {
    var x: CurveTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.t;
    try k.setPoints(&middle);
    try x.push(x.at(0.25, 0.8), true);
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.25, 0.8 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 1);
    // Outside it is gone, once, and comes back to where it was.
    try x.move(.{ 20, 100 });
    try x.move(.{ 19, 100 });
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 1);
    try x.move(x.at(0.8, 0.7));
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.498, 0.7 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 1);
    for ([_][2]i32{ .{ 300, 100 }, .{ 200, 30 }, .{ 200, 220 } }) |outside| {
        try x.move(x.at(0.3, 0.7));
        try expectEqual(4, k.points.items.len);
        try x.move(outside);
        try expectEqual(3, k.points.items.len);
    }
    try x.push(.{ 200, 220 }, false);
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.5, 0.4 }, .{ 1, 1 } }, 1);
    // The last one is the current one again when it comes back.
    try x.push(x.at(1, 1), true);
    try x.move(.{ 200, 280 });
    try expectEqual(1, k.current);
    // While it is away none is the current one, so none is filled.
    try app.check();
    try expectEqual(0xffffff, x.pixel(x.at(0.5, 0.4)));
    try x.move(x.at(0.9, 0.9));
    try expectPoints(k, &.{ .{ 0, 0 }, .{ 0.5, 0.4 }, .{ 0.9, 0.9 } }, 2);
    try x.push(x.at(0.9, 0.9), false);
    // There is no room between these. It is far enough from both to be no click on them.
    try k.setPoints(&.{ .{ .x = 0.5, .y = 0 }, .{ .x = 0.503, .y = 1 } });
    const calls = shared.calls;
    try x.push(x.at(0.5, 0.5), true);
    try expectEqual(2, k.points.items.len);
    try expectEqual(calls, shared.calls);
    try expect(k.before == null);
    try x.push(x.at(0.5, 0.5), false);
    // Two always stay.
    try x.push(x.at(0.5, 0), true);
    try x.move(.{ 200, 280 });
    try expectEqual(2, k.points.items.len);
    try press(&x.s, x.window, .escape, "");
    try x.push(.{ 200, 280 }, false);
}

test "keys for a curve" {
    for ([_]bool{ false, true }) |rtl| {
        var x: CurveTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const k = x.t;
        k.smooth = false;
        const Step = struct { flitz.event.Key, bool, []const [2]f32, usize };
        for ([_]Step{
            .{ .page_up, false, &.{ .{ 0, 0 }, .{ 1, 1 } }, 0 },
            .{ .left, false, &.{ .{ 0, 0 }, .{ 1, 1 } }, 0 },
            .{ .insert, false, &.{ .{ 0, 0 }, .{ 0.5, 0.5 }, .{ 1, 1 } }, 1 },
            .{ .up, true, &.{ .{ 0, 0 }, .{ 0.5, 0.6 }, .{ 1, 1 } }, 1 },
            .{ .down, false, &.{ .{ 0, 0 }, .{ 0.5, 0.59 }, .{ 1, 1 } }, 1 },
            .{ .right, false, &.{ .{ 0, 0 }, .{ 0.51, 0.59 }, .{ 1, 1 } }, 1 },
            .{ .left, true, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 1, 1 } }, 1 },
            .{ .page_down, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 1, 1 } }, 2 },
            .{ .page_down, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 1, 1 } }, 2 },
            .{ .insert, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 0.705, 0.795 }, .{ 1, 1 } }, 2 },
            .{ .home, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 0.705, 0.795 }, .{ 1, 1 } }, 0 },
            .{ .end, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 0.705, 0.795 }, .{ 1, 1 } }, 3 },
            .{ .delete, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 }, .{ 0.705, 0.795 } }, 2 },
            .{ .backspace, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 } }, 1 },
            .{ .delete, false, &.{ .{ 0, 0 }, .{ 0.41, 0.59 } }, 1 },
        }) |step| {
            try hold(&x.s, x.window, step[0], .{ .shift = step[1] });
            try expectPoints(k, step[2], step[3]);
        }
        try expectEqual(11, shared.calls);
        // Many steps do not add up to something else.
        for (0..30) |_| try hold(&x.s, x.window, .down, .{});
        try expectEqual(0.29, k.points.items[1].y);
    }
}

test "a curve on the screen" {
    var x: CurveTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.t;
    try k.setPoints(&middle);
    k.divisions = 0;
    try app.check();
    for ([_]f32{ 0.2, 0.35, 0.7, 0.9 }) |at| {
        const p = x.at(at, k.value(at));
        try expect(x.pixel(p) & 0xff < 0x60);
        try expectEqual(0xffffff, x.pixel(.{ p[0], p[1] + 6 }));
        try expectEqual(0xffffff, x.pixel(.{ p[0], p[1] - 6 }));
    }
    // The current one is filled, and has the color of the focus.
    try expectEqual(flitz.Color.windows_blue.pixel(), x.pixel(x.at(0, 0)));
    try expectEqual(0xffffff, x.pixel(x.at(0.5, 0.4)));
    // The lines behind it, at the right place.
    k.divisions = 4;
    k.widget.redraw();
    try app.check();
    try expect(x.pixel(x.at(0.25, 0.9)) != 0xffffff);
    try expect(x.pixel(x.at(0.1, 0.75)) != 0xffffff);
    try expectEqual(0xffffff, x.pixel(x.at(0.2, 0.9)));
}

test "a key while a point of a curve is dragged away" {
    var x: Of(flitz.CurveInput) = undefined;
    try x.begin();
    defer x.end();
    const k = x.t;
    try k.setPoints(&.{ .{ .x = 0, .y = 0 }, .{ .x = 0.25, .y = 0.5 }, .{ .x = 0.5, .y = 0.5 }, .{ .x = 1, .y = 1 } });
    try x.push(x.at(1, 1), true);
    try x.move(.{ 390, 20 });
    try expectEqual(3, k.points.items.len);
    try press(&x.s, x.window, .delete, "");
    try x.move(x.at(0.9, 0.9));
    try x.push(x.at(0.9, 0.9), false);
}

test "two points at the end of a curve" {
    var x: Of(flitz.CurveInput) = undefined;
    try x.begin();
    defer x.end();
    try x.t.setPoints(&.{ .{ .x = 0, .y = 0 }, .{ .x = 1, .y = 0 }, .{ .x = 1, .y = 1 } });
    try press(&x.s, x.window, .end, "");
    try press(&x.s, x.window, .down, "");
    try expectEqual(1, x.t.points.items[2].x);
}
