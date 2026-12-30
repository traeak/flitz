// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field to draw in by hand.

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
const countCall = shared.countCall;
const SketchInput = flitz.SketchInput;
const Point = SketchInput.Point;

const SketchTest = struct {
    s: Setup,
    window: *flitz.Window,
    k: *SketchInput,

    /// The field begins at 20, 30.
    fn begin(x: *SketchTest) !void {
        try x.s.start();
        x.window = try .create(400, 300, "test");
        x.k = try .create(&x.window.group, .init(20, 30, 300, 200), "");
        try x.k.widget.setStyle(.box, &flitz.boxes.flat.symbol);
        x.k.width = 6;
        x.k.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.k.widget.takeFocus();
        try app.check();
        shared.calls = 0;
    }
    fn end(x: *SketchTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn draw(x: *SketchTest, places: []const [2]i32) !void {
        try mouse(&x.s, x.window, places[0][0], places[0][1], true);
        for (places[1..]) |p| try moveTo(&x.s, x.window, p[0], p[1]);
        const last = places[places.len - 1];
        try mouse(&x.s, x.window, last[0], last[1], false);
        try app.check();
    }
    fn isInk(x: *SketchTest, px: u32, py: u32) bool {
        return x.window.surface.at(px, py) & 0xffffff == 0;
    }
    fn count(x: *SketchTest) usize {
        var it = x.k.lines();
        var n: usize = 0;
        while (it.next()) |_| n += 1;
        return n;
    }
};

test "drawing by hand" {
    var x: SketchTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.k;
    try expect(k.isEmpty() and k.bounds() == null);
    try x.draw(&.{ .{ 50, 60 }, .{ 80, 60 }, .{ 80, 60 }, .{ 120, 60 } });
    try expectEqual(1, shared.calls);
    var it = k.lines();
    const line = it.next().?;
    try testing.expectEqualSlices(Point, &.{ .{ .x = 30, .y = 30 }, .{ .x = 60, .y = 30 }, .{ .x = 100, .y = 30 } }, line.points);
    try expectEqual(null, it.next());
    // As wide as it should be, with round ends.
    for ([_]u32{ 58, 60, 62 }) |y| try expect(x.isInk(85, y));
    try expect(x.isInk(121, 60));
    for ([_]u32{ 55, 65 }) |y| try expect(!x.isInk(85, y));
    try expect(!x.isInk(126, 60));
    // One click is a dot.
    try x.draw(&.{.{ 200, 100 }});
    try expect(x.isInk(200, 100) and x.isInk(202, 100) and !x.isInk(206, 100));
    try expectEqual(2, x.count());
    // The color of new lines.
    k.color = .rgb(200, 0, 0);
    try x.draw(&.{ .{ 50, 150 }, .{ 150, 150 } });
    try expectEqual(0xc80000, x.window.surface.at(100, 150) & 0xffffff);
    k.color = null;
    // What is drawn part by part is the same as all at once.
    try mouse(&x.s, x.window, 60, 200, true);
    for ([_][2]i32{ .{ 90, 190 }, .{ 95, 120 }, .{ 200, 60 }, .{ 201, 90 }, .{ 150, 200 }, .{ 60, 90 } }) |p| {
        try moveTo(&x.s, x.window, p[0], p[1]);
        try app.check();
        const seen = try testing.allocator.dupe(u32, x.window.surface.pixels);
        defer testing.allocator.free(seen);
        k.widget.redraw();
        try app.check();
        // Apart from how the soft edges are rounded.
        for (x.window.surface.pixels, seen) |a, b| for (0..3) |part| {
            const shift: u5 = @intCast(8 * part);
            const one: i32 = @intCast(a >> shift & 0xff);
            const other: i32 = @intCast(b >> shift & 0xff);
            try expect(@abs(one - other) <= 2);
        };
    }
    try mouse(&x.s, x.window, 60, 90, false);
    // Other buttons are for what is around it.
    app.current.button = .right;
    try expect(!k.widget.vtable.handle(&k.widget, .push));
    try expect(!k.widget.vtable.handle(&k.widget, .cancel));
}

test "a sketch that leaves its field" {
    var x: SketchTest = undefined;
    try x.begin();
    defer x.end();
    // It ends at the edge, and goes on where it comes back.
    try x.draw(&.{ .{ 300, 100 }, .{ 350, 100 }, .{ 380, 200 }, .{ 300, 200 }, .{ 250, 200 } });
    try expectEqual(2, x.count());
    var it = x.k.lines();
    try testing.expectEqualSlices(Point, &.{ .{ .x = 280, .y = 70 }, .{ .x = 299, .y = 70 } }, it.next().?.points);
    try testing.expectEqualSlices(Point, &.{ .{ .x = 280, .y = 170 }, .{ .x = 230, .y = 170 } }, it.next().?.points);
    try expect(!x.isInk(319, 150));
    // Both are one step.
    try expectEqual(1, shared.calls);
    try expect(x.k.undo());
    try expect(x.k.isEmpty());
}

test "steps of a sketch" {
    var x: SketchTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.k;
    try expect(!k.undo() and !k.redo());
    for (0..3) |i| {
        const y: i32 = @intCast(60 + 50 * i);
        try x.draw(&.{ .{ 50, y }, .{ 200, y } });
    }
    shared.calls = 0;
    try hold(&x.s, x.window, @fromBackingInt('z'), .{ .ctrl = true });
    try expectEqual(2, x.count());
    try app.check();
    try expect(!x.isInk(100, 160));
    try hold(&x.s, x.window, @fromBackingInt('z'), .{ .ctrl = true, .shift = true });
    try expectEqual(3, x.count());
    try hold(&x.s, x.window, @fromBackingInt('y'), .{ .ctrl = true });
    try expectEqual(2, shared.calls);
    try hold(&x.s, x.window, @fromBackingInt('z'), .{ .ctrl = true });
    try hold(&x.s, x.window, @fromBackingInt('y'), .{ .ctrl = true });
    try expectEqual(3, x.count());
    try expectEqual(4, shared.calls);
    // Erased with one stroke across two of them, also if it is fast.
    k.tool = .erase;
    try x.draw(&.{ .{ 100, 85 }, .{ 100, 195 } });
    try expectEqual(5, shared.calls);
    try expectEqual(1, x.count());
    // Nothing is there, or not any more.
    try x.draw(&.{.{ 100, 110 }});
    try expectEqual(5, shared.calls);
    try x.draw(&.{.{ 100, 195 }});
    try expectEqual(5, shared.calls);
    // Not quite at it.
    try x.draw(&.{.{ 100, 60 + 3 + 9 }});
    try expectEqual(1, x.count());
    try x.draw(&.{.{ 100, 60 + 3 + 7 }});
    try expectEqual(0, x.count());
    try expect(k.undo());
    try expectEqual(1, x.count());
    try expect(k.undo());
    try expectEqual(3, x.count());
    // The escape key brings back what was erased, and removes what was drawn.
    for ([_]SketchInput.Tool{ .erase, .draw }) |tool| {
        k.tool = tool;
        const held: usize = if (tool == .erase) 2 else 4;
        try mouse(&x.s, x.window, 100, 60, true);
        try moveTo(&x.s, x.window, 100, 80);
        try expectEqual(held, x.count());
        // The other keys do nothing then.
        try hold(&x.s, x.window, @fromBackingInt('z'), .{ .ctrl = true });
        try press(&x.s, x.window, .delete, "");
        try expectEqual(held, x.count());
        try press(&x.s, x.window, .escape, "");
        try expectEqual(3, x.count());
        try mouse(&x.s, x.window, 100, 80, false);
        try expectEqual(5 + 1, shared.calls);
        try expect(!k.redo());
    }
    // A new step takes the place of those that were undone.
    try expect(k.undo() and k.undo());
    try x.draw(&.{ .{ 50, 200 }, .{ 90, 200 } });
    try expect(!k.redo());
    try expectEqual(2, x.count());
    try expectEqual(4, k.points.items.len);
    // All of it, and back.
    shared.calls = 0;
    try press(&x.s, x.window, .delete, "");
    try expect(k.isEmpty());
    try press(&x.s, x.window, .delete, "");
    try expectEqual(1, shared.calls);
    try expect(k.undo());
    try expectEqual(2, x.count());
    // After that something else, so they are not removed any more.
    try x.draw(&.{ .{ 50, 100 }, .{ 90, 100 } });
    try expectEqual(3, x.count());
    // The program does it while the user draws.
    try mouse(&x.s, x.window, 100, 60, true);
    try expect(!k.undo());
    k.clear();
    try expectEqual(null, k.hold);
    try moveTo(&x.s, x.window, 100, 100);
    try mouse(&x.s, x.window, 100, 100, false);
    try expect(k.isEmpty());
    try expect(k.undo());
    k.reset();
    try expect(k.isEmpty() and !k.undo() and !k.redo());
    // What was erased before does not come back with the others.
    for ([_]f32{ 20, 80 }) |y| try k.add(.{ .points = &.{ .{ .x = 10, .y = y }, .{ .x = 90, .y = y } } });
    k.tool = .erase;
    try x.draw(&.{.{ 70, 50 }});
    try expectEqual(1, x.count());
    k.clear();
    try expect(k.undo());
    try expectEqual(1, x.count());
    // Lines that were undone are gone when something is erased.
    k.reset();
    for ([_]f32{ 20, 80, 120 }) |y| try k.add(.{ .points = &.{ .{ .x = 10, .y = y }, .{ .x = 90, .y = y } } });
    try expect(k.undo() and k.undo());
    try x.draw(&.{.{ 70, 50 }});
    try expect(k.isEmpty() and !k.redo());
    try expectEqual(1, k.strokes.items.len);
    try expect(k.undo());
    try expectEqual(1, x.count());
    // Another button does nothing while the first one is down.
    k.tool = .draw;
    try mouse(&x.s, x.window, 100, 60, true);
    app.current.button = .right;
    try expect(k.widget.vtable.handle(&k.widget, .push));
    try mouse(&x.s, x.window, 100, 60, false);
}

test "a pen that is pressed" {
    var x: SketchTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.k;
    k.width = 20;
    const Pen = flitz.event.Pen;
    const Step = struct { i32, Pen };
    const steps = [_]Step{ .{ 50, .{ .pressure = 0 } }, .{ 100, .{ .pressure = 0 } }, .{ 150, .{ .pressure = 1 } }, .{ 250, .{ .pressure = 1 } } };
    for (steps, 0..) |step, i| {
        const at: flitz.platform.Incoming.Pointer = .{ .x = step[0], .y = 100, .pen = step[1] };
        if (i == 0) {
            try x.s.headless.post(x.window, .{ .button = .{ .at = at, .button = .left, .down = true, .time_ms = 0 } });
        } else try x.s.headless.post(x.window, .{ .pointer_move = at });
        try app.check();
    }
    const last: flitz.platform.Incoming.Pointer = .{ .x = 250, .y = 100, .pen = .{} };
    try x.s.headless.post(x.window, .{ .button = .{ .at = last, .button = .left, .down = false, .time_ms = 9 } });
    try app.check();
    // Thin at first, but there, and wide at the end.
    try expect(x.isInk(60, 100) and !x.isInk(60, 104));
    try expect(x.isInk(220, 107) and !x.isInk(220, 112));
    // Its other end.
    const other: flitz.platform.Incoming.Pointer = .{ .x = 220, .y = 100, .pen = .{ .pressure = 0.5, .is_eraser = true } };
    for ([_]bool{ true, false }) |down| try x.s.headless.post(x.window, .{ .button = .{ .at = other, .button = .left, .down = down, .time_ms = 20 } });
    try app.check();
    try expect(k.isEmpty());
}

test "a sketch at another place" {
    var x: SketchTest = undefined;
    try x.begin();
    defer x.end();
    const k = x.k;
    try k.add(.{ .points = &.{} });
    try expect(!k.undo());
    try k.add(.{ .width = 10, .points = &.{ .{ .x = 10, .y = 50 }, .{ .x = 100, .y = 50 }, .{ .x = 200, .y = 50 } } });
    try k.add(.{ .width = 10, .points = &.{ .{ .x = 50, .y = 10 }, .{ .x = 50, .y = 60 } } });
    try expectEqual(0, shared.calls);
    try expectEqual(SketchInput.Box{ .left = 5, .top = 5, .right = 205, .bottom = 65 }, k.bounds().?);
    try app.check();
    try expect(x.isInk(20 + 150, 30 + 50));
    // With labels twice as large everything is, and new lines are where the mouse is.
    try k.widget.setStyle(.label_size, 24);
    try app.check();
    try expect(x.isInk(20 + 240, 30 + 100) and x.isInk(20 + 240, 30 + 108) and !x.isInk(20 + 240, 30 + 50));
    try x.draw(&.{ .{ 50, 200 }, .{ 100, 200 } });
    try expect(x.isInk(75, 200));
    try expect(k.undo());
    // Drawn small in another widget.
    const Small = struct {
        var sketch: *SketchInput = undefined;
        fn draw(w: *flitz.Widget, c: *flitz.Canvas) flitz.Widget.Error!void {
            c.color = .white;
            c.fillRect(.sized(w.rect.w, w.rect.h));
            try sketch.drawIn(c, .sized(w.rect.w, w.rect.h), .rgb(0, 0, 200));
            // No room at all.
            try sketch.drawIn(c, .init(10, 10, 0, 20), .rgb(0, 0, 200));
        }
    };
    Small.sketch = k;
    k.widget.hide();
    const w: *flitz.Widget = try .create(&x.window.group, .init(0, 0, 100, 100), "");
    const usual = w.vtable;
    defer w.vtable = usual;
    var small = usual.*;
    small.draw = Small.draw;
    w.vtable = &small;
    w.redraw();
    try app.check();
    // Half as large, from 35 to 65.
    try expectEqual(0x0000c8, x.window.surface.at(75, 57) & 0xffffff);
    try expectEqual(0x0000c8, x.window.surface.at(22, 40) & 0xffffff);
    try expectEqual(0xffffff, x.window.surface.at(75, 40) & 0xffffff);
    try expectEqual(0xffffff, x.window.surface.at(10, 20) & 0xffffff);
    try expectEqual(0xffffff, x.window.surface.at(75, 66) & 0xffffff);
    // Not larger than it is.
    w.resize(.init(0, 0, 400, 300));
    try app.check();
    try expectEqual(0xffffff, x.window.surface.at(90, 160) & 0xffffff);
    try expectEqual(0x0000c8, x.window.surface.at(110, 165) & 0xffffff);
    k.clear();
    w.redraw();
    try app.check();
    try expectEqual(0xffffff, x.window.surface.at(110, 165) & 0xffffff);
}
