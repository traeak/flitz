// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The wave of a sound recording.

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
const holdTo = helpers.holdTo;
const WaveView = flitz.WaveView;

/// A step up in the middle, and notes what is asked for.
const Sound = struct {
    asked: usize = 0,
    widest: usize = 0,

    fn peaks(context: *anyopaque, channel: u8, r: WaveView.Range) flitz.Widget.Error!WaveView.Peaks {
        const s: *Sound = @ptrCast(@alignCast(context));
        s.asked += 1;
        s.widest = @max(s.widest, r.len());
        std.debug.assert(r.start < r.end and r.end <= 1 << 40);
        if (channel == 1) return .{ .low = std.math.nan(f32), .high = 1e30 };
        return if (r.start < 2000) .{ .low = -0.1, .high = 0.1 } else .{ .low = -0.8, .high = 0.8 };
    }
};

var reasons: [2]u32 = @splat(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *WaveView = @ptrCast(@alignCast(data.?));
    reasons[@backingInt(v.reason)] += 1;
}

const Example = struct {
    s: Setup,
    window: *flitz.Window,
    v: *WaveView,
    sound: Sound = .{},

    /// 400 pixels wide inside, for 4000 samples.
    fn start(e: *Example) !void {
        try e.s.start();
        e.sound = .{};
        e.window = try .create(500, 300, "test");
        e.v = try .create(&e.window.group, .{}, "");
        const w = &e.v.group.widget;
        const free = w.style.get(.box).inset(.{}, .sized(1000, 1000));
        w.resize(.init(20, 10, 1400 - free.w, 200));
        e.v.setSource(e.source(4000));
        w.setCallback(note, e.v);
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        _ = w.takeFocus();
        try app.check();
        reasons = @splat(0);
    }
    fn source(e: *Example, count: usize) WaveView.Source {
        return .{ .context = &e.sound, .vtable = &.{ .peaks = Sound.peaks }, .count = count, .rate = 1000 };
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        flitz.deinit();
    }
    /// In the window.
    fn at(e: *Example, sample: usize) [2]i32 {
        return .{ 20 + e.v.xOf(sample), 10 + e.v.area.view.centerY() };
    }
    fn onHead(e: *Example, sample: usize) [2]i32 {
        return .{ e.at(sample)[0], 10 + e.v.area.view.y - 4 };
    }
    fn letGo(e: *Example, p: [2]i32) !void {
        try mouse(&e.s, e.window, p[0], p[1], false);
    }
    fn expectSelected(e: *Example, first: usize, end: usize) !void {
        try expectEqual(WaveView.Range{ .start = first, .end = end }, e.v.selected());
    }
    fn turn(e: *Example, p: [2]i32, dy: f32, ctrl: bool) !void {
        try e.s.headless.post(e.window, .{ .wheel = .{ .at = .{ .x = p[0], .y = p[1], .modifiers = .{ .ctrl = ctrl } }, .dx = 0, .dy = dy } });
        try app.check();
    }
};

test "selecting in a wave with the mouse" {
    for ([_]bool{ false, true }) |rtl| {
        var e: Example = undefined;
        try e.start();
        defer e.stop();
        // Time always goes to the right.
        app.setRightToLeft(rtl);
        try app.check();
        const v = e.v;
        try expect(e.at(0)[0] < e.at(4000)[0]);
        try holdTo(&e.s, e.window, e.at(1000), e.at(2000));
        try e.expectSelected(1000, 2000);
        try moveTo(&e.s, e.window, e.at(500)[0], e.at(500)[1]);
        try e.expectSelected(500, 1000);
        // It may leave the widget.
        try moveTo(&e.s, e.window, 499, 5);
        try e.expectSelected(1000, 4000);
        try press(&e.s, e.window, .escape, "");
        try e.expectSelected(0, 0);
        try e.letGo(.{ 499, 5 });
        try e.expectSelected(0, 0);

        try holdTo(&e.s, e.window, e.at(1000), e.at(2000));
        try e.letGo(e.at(2000));
        // Its ends.
        reasons = @splat(0);
        try moveTo(&e.s, e.window, e.at(1000)[0] + 1, e.at(0)[1]);
        try expect(e.s.headless.cursor.eql(.we));
        try holdTo(&e.s, e.window, e.at(1000), e.at(1500));
        try e.expectSelected(1500, 2000);
        try e.letGo(e.at(1500));
        try mouse(&e.s, e.window, e.at(2000)[0] - 2, e.at(0)[1], true);
        try moveTo(&e.s, e.window, e.at(2000)[0] - 1, e.at(0)[1]);
        try e.expectSelected(1500, 2000);
        try e.letGo(e.at(2000));
        try e.expectSelected(1500, 2000);
        try moveTo(&e.s, e.window, e.at(3000)[0], e.at(0)[1]);
        try expect(!e.s.headless.cursor.eql(.we));
        // Shift takes the nearest one of none, but the end that was moved last.
        try helpers.single(&e.s, e.window, e.at(3000)[0], e.at(0)[1], .{ .shift = true });
        try e.expectSelected(1500, 3000);
        // A click is a place.
        try mouse(&e.s, e.window, e.at(2500)[0], e.at(0)[1], true);
        try e.letGo(e.at(2500));
        try e.expectSelected(2500, 2500);
        try expectEqual(0, reasons[1]);
        // The program may say more than there is.
        reasons = @splat(0);
        v.select(.{ .start = 3000, .end = 9000 });
        try e.expectSelected(3000, 4000);
        v.setCount(3500);
        try e.expectSelected(3000, 3500);
        try expectEqual(0, reasons[0]);
    }
}

test "the marker of a wave" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    try holdTo(&e.s, e.window, e.onHead(1000), e.onHead(2000));
    try e.letGo(e.onHead(2000));
    try expect(v.marker == null and reasons[1] == 0);
    v.setMarker(500);
    try holdTo(&e.s, e.window, e.onHead(1000), e.onHead(2000));
    try expectEqual(2000, v.marker.?);
    try press(&e.s, e.window, .escape, "");
    try expectEqual(500, v.marker.?);
    try e.letGo(e.onHead(2000));
    try mouse(&e.s, e.window, e.onHead(3000)[0], e.onHead(3000)[1], true);
    try e.letGo(e.onHead(3000));
    try expectEqual(3000, v.marker.?);
    try e.expectSelected(0, 0);
    try expectEqual(0, reasons[0]);
    v.setMarker(9000);
    try expectEqual(4000, v.marker.?);
}

test "zooming into a wave" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    const w = &v.group.widget;
    try expect(v.fits and !v.area.horizontal_bar.slider.widget.visible());
    // What is at the mouse stays there.
    const p = e.at(1000);
    for (0..5) |_| try e.turn(p, -1, true);
    try expect(!v.fits and v.area.horizontal_bar.slider.widget.visible());
    try testing.expectApproxEqAbs(0.1 * std.math.pow(f64, 1.25, 5), v.zoom, 1e-9);
    try expect(@abs(p[0] - e.at(1000)[0]) <= 1);
    for (0..100) |_| try e.turn(p, -0.17, true);
    try expect(4 < v.zoom);
    try expect(@abs(@as(f64, @floatFromInt(p[0] - e.at(1000)[0]))) <= v.zoom / 2 + 1);
    for (0..100) |_| try e.turn(p, 0.17, true);
    try expect(@abs(p[0] - e.at(1000)[0]) <= 1);
    // Without ctrl it scrolls.
    const x = v.area.x;
    try e.turn(p, 1, false);
    try expect(x < v.area.x);
    const here = v.sampleAt(p[0] - 20);
    try e.turn(p, -1, true);
    try expect(@abs(p[0] - e.at(here)[0]) <= 1);
    try e.turn(p, 1, true);
    // All of it is the smallest, and then it follows the size again.
    for (0..9) |_| try e.turn(p, 1, true);
    try expect(v.fits and v.area.x == 0);
    w.resize(.init(20, 10, w.rect.w - 200, 200));
    try app.check();
    try testing.expectApproxEqAbs(0.05, v.zoom, 1e-9);
    w.resize(.init(20, 10, w.rect.w + 200, 200));
    try app.check();
    // Also if it only gets wider than what was zoomed to.
    v.setZoom(0.11);
    try app.check();
    try expect(!v.fits);
    w.resize(.init(20, 10, w.rect.w + 80, 200));
    try app.check();
    try expect(v.fits);
    try testing.expectApproxEqAbs(0.12, v.zoom, 1e-9);
    w.resize(.init(20, 10, w.rect.w - 80, 200));
    try app.check();
    // Only what is in view is asked for.
    try v.show(.{ .start = 1000, .end = 1100 });
    e.sound = .{};
    try app.check();
    try expectEqual(e.v.area.view.x, v.xOf(1000));
    try expectEqual(e.v.area.view.right(), v.xOf(1100));
    try expect(0 < e.sound.asked and e.sound.asked < 110 and e.sound.widest == 1);
    // Single ones are as far from each other as this.
    v.setZoom(1e9);
    try app.check();
    try expectEqual(24, v.zoom);
    try v.reveal(3000);
    try app.check();
    try expect(v.area.view.x < v.xOf(3000) and v.xOf(3010) < v.area.view.right());
    const seen = v.area.x;
    try v.reveal(3005);
    try expectEqual(seen, v.area.x);
    // The middle button moves it.
    const from = e.at(3000);
    for ([_]bool{ true, false }) |down| {
        if (!down) try moveTo(&e.s, e.window, from[0] + 50, from[1]);
        try e.s.headless.post(e.window, .{ .button = .{ .at = .{ .x = from[0] + if (down) @as(i32, 0) else 50, .y = from[1] }, .button = .middle, .down = down, .time_ms = 0 } });
        try app.check();
    }
    try expectEqual(seen - 50, v.area.x);
    // Dragging past the edge goes on.
    try holdTo(&e.s, e.window, e.at(v.sampleAt(200)), .{ 495, 100 });
    const until = app.now() + 5 * std.time.ns_per_s;
    while (v.area.x < seen + 200 and app.now() < until) try app.wait(0.02);
    try expect(seen + 200 <= v.area.x);
    try expectEqual(v.sampleAt(v.area.view.right()), v.selected().end);
    // Also while the mouse is never still.
    const reached = v.area.x;
    const end = app.now() + 5 * std.time.ns_per_s;
    var step: i32 = 0;
    while (v.area.x < reached + 60 and app.now() < end) : (step += 1) {
        try moveTo(&e.s, e.window, 495, 100 + @mod(step, 2));
        try app.wait(0.01);
    }
    try expect(reached + 60 <= v.area.x);
    try e.letGo(.{ 495, 100 });
    // A recording of a day.
    v.setSource(e.source(48000 * 86400));
    e.sound = .{};
    try app.check();
    try expect(e.sound.asked <= 401);
    v.setZoom(1);
    try app.check();
    try press(&e.s, e.window, .end, "");
    try app.check();
    try expectEqual(48000 * 86400, v.caret);
    try expect(v.xOf(v.caret) <= v.area.view.right() and v.area.view.x < v.xOf(v.caret));
}

test "keys in a wave" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    // Ten samples are a pixel.
    try press(&e.s, e.window, .right, "");
    try e.expectSelected(10, 10);
    try hold(&e.s, e.window, .right, .{ .ctrl = true });
    try e.expectSelected(410, 410);
    try hold(&e.s, e.window, .right, .{ .shift = true });
    try e.expectSelected(410, 420);
    try hold(&e.s, e.window, .home, .{ .shift = true });
    try e.expectSelected(0, 410);
    try press(&e.s, e.window, .left, "");
    try e.expectSelected(0, 0);
    try press(&e.s, e.window, .end, "");
    try press(&e.s, e.window, .right, "");
    try e.expectSelected(4000, 4000);
    try expect(v.group.widget.isFocused());
    try hold(&e.s, e.window, .char('a'), .{ .ctrl = true });
    try e.expectSelected(0, 4000);
    try press(&e.s, e.window, .escape, "");
    try e.expectSelected(0, 0);
    try expectEqual(8, reasons[0]);
    v.select(.{ .start = 2000, .end = 2000 });
    const x = v.xOf(2000);
    for (0..12) |_| try press(&e.s, e.window, .char('+'), "+");
    try app.check();
    try expect(1 < v.zoom and @abs(v.xOf(2000) - x) <= 2);
    try press(&e.s, e.window, .right, "");
    try e.expectSelected(2001, 2001);
    const before = v.area.x;
    try press(&e.s, e.window, .page_down, "");
    try app.check();
    try expect(before + 300 < v.area.x);
    // It goes back to where the place is.
    try press(&e.s, e.window, .left, "");
    try app.check();
    try expect(v.area.view.contains(v.xOf(2000), v.area.view.y));
    for (0..12) |_| try press(&e.s, e.window, .char('-'), "-");
    try expect(v.fits);
}

test "drawing a wave" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    v.color = .rgb(200, 0, 0);
    v.group.widget.redraw();
    try app.check();
    const High = struct {
        /// How many pixels of the wave are at this sample.
        fn of(x: *Example, sample: usize) f64 {
            const surface = x.window.surface;
            var n: usize = 0;
            for (0..surface.height) |y| n += @intFromBool(surface.pixels[y * surface.width + @as(usize, @intCast(x.at(sample)[0]))] == 0xc80000);
            return @floatFromInt(n);
        }
    };
    const room: f64 = @floatFromInt(v.area.view.h - 1);
    const near = testing.expectApproxEqAbs;
    try near(room * 0.1, High.of(&e, 1000), 2);
    try near(room * 0.8, High.of(&e, 3000), 2);
    // Louder ones end at the edge.
    v.gain = 3;
    v.group.widget.redraw();
    try app.check();
    try near(room * 0.3, High.of(&e, 1000), 2);
    try expectEqual(room, High.of(&e, 3000));
    // Samples that are no numbers are silent, and hardly any room.
    var source = e.source(4000);
    source.channels = 2;
    v.setSource(source);
    try app.check();
    try near(room / 4, High.of(&e, 1000) - room / 2 * 0.3, 3);
    for ([_]usize{ 0, 1, 3, 4000 }) |count| {
        source.count = count;
        v.setSource(source);
        for ([_]i32{ 200, 12, 1 }) |size| {
            v.group.widget.resize(.init(20, 10, size, size));
            for ([_]f64{ 0, 1, 1000 }) |zoom| {
                v.setZoom(zoom);
                try app.check();
                try press(&e.s, e.window, .right, "");
            }
        }
    }
    v.setSource(null);
    v.group.widget.resize(.init(20, 10, 300, 100));
    try app.check();
    try press(&e.s, e.window, .right, "");
    try mouse(&e.s, e.window, 100, 60, true);
    try mouse(&e.s, e.window, 100, 60, false);
    try expect(v.selected().len() == 0);
}

fn destroyIt(w: *flitz.Widget, _: ?*anyopaque) void {
    w.destroy();
}

test "a wave that its callback destroys" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    for (0..3) |n| {
        const other: *WaveView = try .create(&e.window.group, .init(0, 215, 400, 80), "");
        other.setSource(e.source(4000));
        other.setMarker(5);
        other.group.widget.setCallback(destroyIt, null);
        try app.check();
        _ = other.group.widget.takeFocus();
        const count = e.window.group.children.items.len;
        switch (n) {
            0 => try press(&e.s, e.window, .right, ""),
            1 => try mouse(&e.s, e.window, 200, 215 + other.area.view.centerY(), true),
            else => try mouse(&e.s, e.window, 200, 220, true),
        }
        try app.check();
        try expectEqual(count - 1, e.window.group.children.items.len);
        try mouse(&e.s, e.window, 200, 250, false);
    }
}

test "escape after a wave has become shorter" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    try holdTo(&e.s, e.window, e.at(1000), e.at(3900));
    try e.letGo(e.at(3900));
    try mouse(&e.s, e.window, e.at(200)[0], e.at(200)[1], true);
    try moveTo(&e.s, e.window, e.at(400)[0], e.at(400)[1]);
    e.v.setCount(2000);
    try app.check();
    try press(&e.s, e.window, .escape, "");
    try e.expectSelected(1000, 2000);
}
