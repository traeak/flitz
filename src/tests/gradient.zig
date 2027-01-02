// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Colors that run into each other.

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
const Stop = flitz.GradientInput.Stop;

const GradientTest = struct {
    s: Setup,
    window: *flitz.Window,
    g: *flitz.GradientInput,

    /// The bar is 201 pixels long, and has three colors.
    fn begin(t: *GradientTest) !void {
        try t.s.start();
        t.window = try .create(400, 200, "test");
        t.g = try .create(&t.window.group, .init(50, 60, 211, 40), "");
        try t.g.setStops(&.{ .{ .at = 1, .color = .rgb(0, 0, 200) }, .{ .at = 0, .color = .rgb(200, 0, 0) }, .{ .at = 0.5, .color = .rgb(0, 200, 0) } });
        t.g.widget.setCallback(shared.countCall, null);
        shared.calls = 0;
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        _ = t.g.widget.takeFocus();
        try app.check();
        try expectEqual(201, t.g.bar().w);
    }
    fn end(t: *GradientTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    fn pin(_: *GradientTest, at: f32) [2]i32 {
        return .{ 55 + @as(i32, @intFromFloat(@round(at * 200))), 95 };
    }
    fn push(t: *GradientTest, p: [2]i32, down: bool) !void {
        if (down) app.current.is_click = false;
        try mouse(&t.s, t.window, p[0], p[1], down);
    }
    fn expectStops(t: *GradientTest, places: []const f32, current: usize) !void {
        try expectEqual(places.len, t.g.stops.items.len);
        for (places, t.g.stops.items) |p, s| try testing.expectApproxEqAbs(p, s.at, 0.0001);
        try expectEqual(current, t.g.current);
    }
};

test "moving colors" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    const g = t.g;
    try t.expectStops(&.{ 0, 0.5, 1 }, 0);
    // One pixel beside the middle of the pin, which does not jump.
    const p = t.pin(0.5);
    try t.push(.{ p[0] + 1, p[1] }, true);
    try t.expectStops(&.{ 0, 0.5, 1 }, 1);
    try expectEqual(1, shared.calls);
    try moveTo(&t.s, t.window, p[0] + 21, p[1]);
    try t.expectStops(&.{ 0, 0.6, 1 }, 1);
    // Past another one, and no further than the end.
    try moveTo(&t.s, t.window, 20, p[1]);
    try t.expectStops(&.{ 0, 0, 1 }, 1);
    try moveTo(&t.s, t.window, 390, p[1]);
    try t.expectStops(&.{ 0, 1, 1 }, 2);
    try expectEqual(Stop{ .at = 1, .color = .rgb(0, 200, 0) }, g.stops.items[2]);
    // The escape key brings everything back.
    try press(&t.s, t.window, .escape, "");
    try t.expectStops(&.{ 0, 0.5, 1 }, 0);
    try t.push(p, false);
    try t.expectStops(&.{ 0, 0.5, 1 }, 0);
    try expect(g.before == null);
    // Now the key is for others.
    try expect(!g.widget.handle(.cancel));
    // Of two pins at the same place it is the one that was chosen before.
    try g.setStops(&.{ .{ .at = 0.5, .color = .red }, .{ .at = 0.5, .color = .blue }, .{ .at = 0.5, .color = .green } });
    g.current = 1;
    try single(&t.s, t.window, p[0], p[1], .{});
    try t.expectStops(&.{ 0.5, 0.5, 0.5 }, 1);
    // Above a pin a color is added.
    try single(&t.s, t.window, p[0] + 1, 70, .{});
    try expectEqual(4, g.stops.items.len);
}

test "adding and removing colors" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    const g = t.g;
    // On the bar, or between the pins. It has the color that was there.
    const p = t.pin(0.25);
    try t.push(.{ p[0], 70 }, true);
    try t.expectStops(&.{ 0, 0.25, 0.5, 1 }, 1);
    try expectEqual(flitz.Color.rgb(100, 100, 0), g.stops.items[1].color);
    try moveTo(&t.s, t.window, p[0] + 20, 70);
    try t.push(.{ p[0] + 20, 70 }, false);
    try t.expectStops(&.{ 0, 0.35, 0.5, 1 }, 1);
    // Far away it is gone, and comes back with the mouse.
    const q = t.pin(0.35);
    try t.push(q, true);
    try moveTo(&t.s, t.window, q[0], 150);
    try moveTo(&t.s, t.window, q[0], 151);
    try t.expectStops(&.{ 0, 0.5, 1 }, 1);
    try moveTo(&t.s, t.window, q[0] + 10, q[1]);
    try t.expectStops(&.{ 0, 0.4, 0.5, 1 }, 1);
    try expectEqual(flitz.Color.rgb(100, 100, 0), g.stops.items[1].color);
    try moveTo(&t.s, t.window, q[0], 10);
    try t.push(.{ q[0], 10 }, false);
    try t.expectStops(&.{ 0, 0.5, 1 }, 1);
    // Undone with the escape key.
    try t.push(t.pin(1), true);
    try moveTo(&t.s, t.window, 200, 150);
    try t.expectStops(&.{ 0, 0.5 }, 1);
    try press(&t.s, t.window, .escape, "");
    try t.push(.{ 200, 150 }, false);
    try t.expectStops(&.{ 0, 0.5, 1 }, 1);
    // Two are left.
    try press(&t.s, t.window, .delete, "");
    try t.expectStops(&.{ 0, 1 }, 1);
    try press(&t.s, t.window, .delete, "");
    try t.expectStops(&.{ 0, 1 }, 1);
    try t.push(t.pin(1), true);
    try moveTo(&t.s, t.window, 200, 150);
    try t.push(.{ 200, 150 }, false);
    try expectEqual(2, g.stops.items.len);
}

test "keys for a gradient" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    const Step = struct { flitz.event.Key, bool, []const f32, usize };
    for ([_]Step{
        .{ .up, false, &.{ 0, 0.5, 1 }, 0 },
        .{ .left, false, &.{ 0, 0.5, 1 }, 0 },
        .{ .right, false, &.{ 0.01, 0.5, 1 }, 0 },
        .{ .down, false, &.{ 0.01, 0.5, 1 }, 1 },
        .{ .right, true, &.{ 0.01, 0.6, 1 }, 1 },
        .{ .left, false, &.{ 0.01, 0.59, 1 }, 1 },
        .{ .insert, false, &.{ 0.01, 0.59, 0.795, 1 }, 2 },
        .{ .end, false, &.{ 0.01, 0.59, 0.795, 1 }, 3 },
        .{ .down, false, &.{ 0.01, 0.59, 0.795, 1 }, 3 },
        .{ .insert, false, &.{ 0.01, 0.59, 0.795, 0.8975, 1 }, 3 },
        .{ .backspace, false, &.{ 0.01, 0.59, 0.795, 1 }, 3 },
        .{ .home, false, &.{ 0.01, 0.59, 0.795, 1 }, 0 },
    }) |step| {
        try hold(&t.s, t.window, step[0], .{ .shift = step[1] });
        try t.expectStops(step[2], step[3]);
    }
    try expectEqual(9, shared.calls);
}

fn pickBlue(data: ?*anyopaque) void {
    const t: *GradientTest = @ptrCast(@alignCast(data.?));
    const picker = app.windows.items[0];
    t.s.headless.post(picker, .focus_in) catch unreachable;
    // It is the first one in there.
    const chooser: *flitz.ColorChooser = @alignCast(@fieldParentPtr("group", picker.group.children.items[0].asGroup().?));
    _ = chooser.setColor(.blue);
    chooser.group.widget.doCallback();
    press(&t.s, picker, .enter, "\r") catch unreachable;
}

test "choosing a color of a gradient" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    const g = t.g;
    var a: helpers.Answer = .{ .s = &t.s, .key = .escape };
    // The first click only chooses the pin.
    const p = t.pin(0.5);
    try single(&t.s, t.window, p[0], p[1], .{});
    try expectEqual(1, shared.calls);
    try expectEqual(0, a.seen.w);
    try a.later();
    try t.s.headless.post(t.window, .{ .button = .{ .at = .{ .x = p[0], .y = p[1] }, .button = .left, .down = true, .time_ms = 0 } });
    try t.s.headless.post(t.window, .{ .button = .{ .at = .{ .x = p[0], .y = p[1] }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expect(0 < a.seen.w);
    try expectEqual(1, shared.calls);
    // With the enter key, and another color.
    try t.s.headless.post(t.window, .focus_in);
    try app.addTimeout(0, .{ .function = pickBlue, .data = &t });
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(flitz.Color.blue.pixel(), g.stops.items[1].color.pixel());
    try expectEqual(2, shared.calls);
    // The same one again is no change.
    try t.s.headless.post(t.window, .focus_in);
    try app.addTimeout(0, .{ .function = pickBlue, .data = &t });
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(1, app.windows.items.len);
    try expectEqual(2, shared.calls);
    // A double click on the bar adds one color, not two, and asks for it.
    const q = t.pin(0.8);
    try t.s.headless.post(t.window, .focus_in);
    try single(&t.s, t.window, q[0], 70, .{});
    try t.expectStops(&.{ 0, 0.5, 0.8, 1 }, 2);
    try app.addTimeout(0, .{ .function = pickBlue, .data = &t });
    try t.s.headless.click(t.window, q[0], 70);
    try app.check();
    try t.expectStops(&.{ 0, 0.5, 0.8, 1 }, 2);
    try expectEqual(flitz.Color.blue.pixel(), g.stops.items[2].color.pixel());
    try expectEqual(4, shared.calls);
    // Not after the escape key.
    try t.s.headless.post(t.window, .focus_in);
    try single(&t.s, t.window, p[0], p[1], .{});
    try mouse(&t.s, t.window, p[0], p[1], true);
    try press(&t.s, t.window, .escape, "");
    app.current.clicks = 1;
    try mouse(&t.s, t.window, p[0], p[1], false);
    try expectEqual(1, app.windows.items.len);
}

test "a gradient that goes away while its color is chosen" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    const Gone = struct {
        fn now(data: ?*anyopaque) void {
            const k: *GradientTest = @ptrCast(@alignCast(data.?));
            k.g.widget.destroy();
            pickBlue(data);
        }
    };
    try app.addTimeout(0, .{ .function = Gone.now, .data = &t });
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(0, shared.calls);
}

test "a gradient on the screen" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    // It is not mirrored, like the numbers of a slider.
    for ([_]bool{ false, true }) |rtl| {
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try app.check();
        for ([_]f32{ 0.1, 0.25, 0.5, 0.8 }) |at| {
            const x: u32 = @intCast(t.pin(at)[0]);
            try expectEqual(t.g.value(at).pixel(), t.window.surface.at(x, 70) & 0xffffff);
        }
        // The pin has its color.
        try expectEqual(0x00c800, t.window.surface.at(@intCast(t.pin(0.5)[0]), 94) & 0xffffff);
    }
}

test "keys while a color is dragged away" {
    var t: GradientTest = undefined;
    try t.begin();
    defer t.end();
    const g = t.g;
    const p = t.pin(0.5);
    try t.push(p, true);
    try moveTo(&t.s, t.window, p[0], 190);
    try expectEqual(2, g.stops.items.len);
    var n: usize = 0;
    while (n < 40 and g.stops.items.len < g.stops.capacity) : (n += 1) try press(&t.s, t.window, .insert, "");
    try moveTo(&t.s, t.window, p[0], p[1]);
    try t.push(p, false);
}
