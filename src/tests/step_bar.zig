// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The steps of something that is done one after the other.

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

const StepTest = struct {
    s: Setup,
    window: *flitz.Window,
    b: *flitz.StepBar,

    fn begin(t: *StepTest, direction: flitz.Slider.Direction) !void {
        try t.s.start();
        t.window = try .create(600, 200, "test");
        t.b = try .create(direction, &t.window.group, .{});
        try t.b.setSteps(&.{ "Place", "Parts", "Ready" });
        try t.b.widget.fit();
        t.b.widget.setCallback(shared.countCall, null);
        shared.calls = 0;
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        try app.check();
    }
    fn end(t: *StepTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    /// Places of the first and the last one.
    fn ends(t: *StepTest) [2][2]i32 {
        const r = t.b.widget.rect;
        return .{ .{ 6, 6 }, if (t.b.direction == .vertical) .{ 6, r.h - 6 } else .{ r.w - 6, 6 } };
    }
    fn click(t: *StepTest, p: [2]i32) !void {
        try mouse(&t.s, t.window, p[0], p[1], true);
        try mouse(&t.s, t.window, p[0], p[1], false);
    }
};

test "going back to steps that are done" {
    for ([_]flitz.Slider.Direction{ .horizontal, .vertical }) |direction| {
        var t: StepTest = undefined;
        try t.begin(direction);
        defer t.end();
        const b = t.b;
        const first, const last = t.ends();
        // Nobody was there yet.
        try t.click(last);
        try expectEqual(0, b.value);
        try expect(!b.widget.takeFocus());
        b.setValue(2);
        try app.check();
        try expectEqual(0, shared.calls);
        try t.click(first);
        try expectEqual(0, b.value);
        try expectEqual(1, shared.calls);
        // The same again is nothing new, but the last one can be reached now.
        try t.click(first);
        try expectEqual(1, shared.calls);
        try t.click(last);
        try expectEqual(2, b.value);
        // Released somewhere else, or ended with the escape key.
        try mouse(&t.s, t.window, first[0], first[1], true);
        try moveTo(&t.s, t.window, last[0], last[1]);
        try mouse(&t.s, t.window, last[0], last[1], false);
        try expectEqual(2, b.value);
        try mouse(&t.s, t.window, first[0], first[1], true);
        try press(&t.s, t.window, .escape, "");
        try mouse(&t.s, t.window, first[0], first[1], false);
        try expectEqual(2, b.value);
        try expectEqual(2, shared.calls);

        const back: flitz.event.Key, const on: flitz.event.Key = if (direction == .vertical) .{ .up, .down } else .{ .left, .right };
        try expect(b.widget.takeFocus());
        for ([_]usize{ 1, 0, 0 }) |v| {
            try hold(&t.s, t.window, back, .{});
            try expectEqual(v, b.value);
        }
        for ([_]usize{ 1, 2, 2 }) |v| {
            try hold(&t.s, t.window, on, .{});
            try expectEqual(v, b.value);
        }
        try expectEqual(6, shared.calls);
        // What comes after it has to be done again.
        b.setValue(1);
        b.reach = 1;
        try t.click(last);
        try expectEqual(1, b.value);
        // All of them are done.
        b.setValue(7);
        try expectEqual(3, b.value);
        try t.click(first);
        try expectEqual(0, b.value);
        b.can_choose = false;
        try t.click(last);
        try expectEqual(0, b.value);
    }
}

test "steps from right to left" {
    var t: StepTest = undefined;
    try t.begin(.horizontal);
    defer t.end();
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    t.b.setValue(2);
    try app.check();
    const left, const right = t.ends();
    try t.click(right);
    try expectEqual(0, t.b.value);
    try t.click(left);
    try expectEqual(2, t.b.value);
    try expect(t.b.widget.takeFocus());
    try hold(&t.s, t.window, .right, .{});
    try expectEqual(1, t.b.value);
}

test "steps with less room than they need" {
    var t: StepTest = undefined;
    try t.begin(.horizontal);
    defer t.end();
    const w = &t.b.widget;
    const size = try w.measure();
    const sizes = try t.b.sizesNow();
    t.b.setValue(1);
    // The lines take what is too much, down to almost nothing.
    for ([_]i32{ size.w + 50, size.w, size.w - 2 * sizes.line + 2, size.w - 2 * sizes.line + 1, 3 * sizes.circle }) |wide| {
        w.resize(.init(0, 0, wide, size.h));
        var walk: flitz.StepBar.Walk = try .init(t.b);
        var names: usize = 0;
        var before: i32 = 0;
        while (try walk.next()) |step| {
            names += @intFromBool(step.has_name);
            try expect(before <= step.rect.x);
            before = step.rect.right();
        }
        const all = size.w - 2 * sizes.line + 2 <= wide;
        try expectEqual(@as(usize, if (all) 3 else 1), names);
        if (all) try expect(before <= wide and wide - 2 < before);
        try app.check();
    }
    // None at all.
    try t.b.setSteps(&.{});
    try app.check();
    try expect(0 < (try w.measure()).w);
}

test "another button during a click on a step" {
    var t: StepTest = undefined;
    try t.begin(.horizontal);
    defer t.end();
    t.b.setValue(2);
    const first, _ = t.ends();
    try mouse(&t.s, t.window, first[0], first[1], true);
    for ([_]bool{ true, false }) |down| {
        try t.s.headless.post(t.window, .{ .button = .{ .at = .{ .x = first[0], .y = first[1] }, .button = .right, .down = down, .time_ms = 0 } });
        try app.check();
        try expectEqual(0, shared.calls);
    }
    try mouse(&t.s, t.window, first[0], first[1], false);
    try expectEqual(0, t.b.value);
    try expectEqual(1, shared.calls);
}
