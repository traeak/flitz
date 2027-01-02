// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows of bars that begin and end at some time.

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
const Timeline = flitz.Timeline;
const Id = Timeline.Id;

const Clip = struct { row: usize, start: f64, end: f64 };

/// All in one list. The index in a row is the order there.
const Film = struct {
    clips: std.ArrayList(Clip) = .empty,
    rows: usize = 4,
    asked: usize = 0,

    const all: Timeline.Source.VTable = .{ .rows = rowsOf, .rowName = rowName, .count = count, .bar = bar, .move = move, .remove = remove };
    const plain: Timeline.Source.VTable = .{ .rows = rowsOf, .rowName = rowName, .count = count, .bar = bar };

    fn of(context: *anyopaque) *Film {
        return @ptrCast(@alignCast(context));
    }
    fn rowsOf(context: *anyopaque) usize {
        return of(context).rows;
    }
    fn rowName(_: *anyopaque, i: usize) flitz.Widget.Error![]const u8 {
        return if (i == 1) "The longest" else "Row";
    }
    fn count(context: *anyopaque, row: usize) usize {
        std.debug.assert(row < of(context).rows);
        var n: usize = 0;
        for (of(context).clips.items) |c| n += @intFromBool(c.row == row);
        return n;
    }
    fn find(f: *Film, id: Id) usize {
        var n: usize = 0;
        for (f.clips.items, 0..) |c, i| if (c.row == id.row) {
            if (n == id.index) return i;
            n += 1;
        };
        unreachable;
    }
    fn bar(context: *anyopaque, id: Id) flitz.Widget.Error!Timeline.Bar {
        const f = of(context);
        f.asked += 1;
        const c = f.clips.items[f.find(id)];
        return .{ .start = c.start, .end = c.end, .name = "A name that is too long for it", .color = .rgb(0, 200, 0), .tooltip = if (id.row == 1) "Hint" else "" };
    }
    /// It becomes the last one of its row.
    fn move(context: *anyopaque, id: Id, to: Timeline.Place) flitz.Widget.Error!usize {
        const f = of(context);
        _ = f.clips.orderedRemove(f.find(id));
        f.clips.appendAssumeCapacity(.{ .row = to.row, .start = to.start, .end = to.end });
        return count(context, to.row) - 1;
    }
    fn remove(context: *anyopaque, id: Id) flitz.Widget.Error!void {
        const f = of(context);
        _ = f.clips.orderedRemove(f.find(id));
    }
    /// Not in the last row.
    fn notLast(_: *anyopaque, _: Id, to: Timeline.Place) bool {
        return to.row != 3;
    }
};

var reasons: std.EnumArray(Timeline.Reason, u32) = .initFill(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const t: *Timeline = @ptrCast(@alignCast(data.?));
    reasons.getPtr(t.reason).* += 1;
}

const TimeTest = struct {
    s: Setup,
    window: *flitz.Window,
    t: *Timeline,
    f: Film,

    /// The view is 400 pixels wide, with 4 for each second, and has room for all rows.
    fn begin(x: *TimeTest) !void {
        try x.s.start();
        x.f = .{};
        try x.f.clips.appendSlice(testing.allocator, &.{
            .{ .row = 0, .start = 10, .end = 30 },
            .{ .row = 0, .start = 50, .end = 70 },
            .{ .row = 1, .start = 20, .end = 60 },
            .{ .row = 3, .start = 0, .end = 10 },
        });
        x.window = try .create(700, 500, "test");
        x.t = try .create(&x.window.group, .init(30, 40, 500, 300), "");
        const t = x.t;
        t.setSource(.{ .context = &x.f, .vtable = &Film.all });
        t.group.widget.setCallback(note, t);
        t.setZoom(4);
        t.step = 1;
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = t.group.widget.takeFocus();
        try app.check();
        t.group.widget.resize(.init(30, 40, 900 - t.area.view.w, 300));
        try app.check();
        try expectEqual(400, t.area.view.w);
        reasons = .initFill(0);
    }
    fn end(x: *TimeTest) void {
        x.f.clips.deinit(testing.allocator);
        x.window.destroy();
        flitz.deinit();
    }
    /// In the middle of a row, in the window.
    fn at(x: *TimeTest, row: usize, time: f64) ![2]i32 {
        const r = try x.t.placeOf(.{ .row = row, .start = time, .end = time });
        return .{ 30 + r.x, 40 + r.centerY() };
    }
    fn push(x: *TimeTest, p: [2]i32, down: bool) !void {
        try mouse(&x.s, x.window, p[0], p[1], down);
    }
    fn move(x: *TimeTest, p: [2]i32) !void {
        try moveTo(&x.s, x.window, p[0], p[1]);
    }
    /// Drags without a release.
    fn pull(x: *TimeTest, a: [2]i32, b: [2]i32) !void {
        try x.move(.{ 0, 0 });
        try x.push(a, true);
        try x.move(.{ @divTrunc(a[0] + b[0], 2), @divTrunc(a[1] + b[1], 2) });
        try x.move(b);
    }
    fn drag(x: *TimeTest, a: [2]i32, b: [2]i32) !void {
        try x.pull(a, b);
        try x.push(b, false);
    }
    fn click(x: *TimeTest, p: [2]i32) !void {
        try single(&x.s, x.window, p[0], p[1], .{});
    }
    fn expectLast(x: *TimeTest, row: usize, start: f64, stop: f64) !void {
        try expectEqual(Clip{ .row = row, .start = start, .end = stop }, x.f.clips.items[x.f.clips.items.len - 1]);
    }
    fn expectReasons(x: *TimeTest, wanted: std.enums.EnumFieldStruct(Timeline.Reason, u32, 0)) !void {
        _ = x;
        try expectEqual(std.EnumArray(Timeline.Reason, u32).initDefault(0, wanted), reasons);
        reasons = .initFill(0);
    }
    fn pixel(x: *TimeTest, p: [2]i32) u32 {
        return x.window.surface.at(@intCast(p[0]), @intCast(p[1])) & 0xffffff;
    }
};

test "moving bars" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    // Nothing changes until the button is up.
    try x.pull(try x.at(0, 20), try x.at(2, 35));
    try expectEqual(Clip{ .row = 0, .start = 10, .end = 30 }, x.f.clips.items[0]);
    try expectEqual(Id{ .row = 0, .index = 0 }, t.selected);
    try x.push(try x.at(2, 35), false);
    try x.expectLast(2, 25, 45);
    try expectEqual(Id{ .row = 2, .index = 0 }, t.selected);
    try x.expectReasons(.{ .selected = 1, .moved = 1 });
    // Only whole numbers, inside of the range, and in rows that there are.
    try app.check();
    var p = try x.at(2, 40);
    try x.drag(p, .{ p[0] + 5, p[1] });
    try x.expectLast(2, 26, 46);
    try x.drag(try x.at(2, 40), .{ 30 + 399 + t.area.view.x, 335 });
    try x.expectLast(3, 80, 100);
    try x.drag(try x.at(3, 90), .{ 32, 42 });
    try x.expectLast(0, 0, 20);
    // The escape key.
    reasons = .initFill(0);
    p = try x.at(1, 55);
    try x.pull(try x.at(1, 40), p);
    try expect(t.hold.?.bar.now.start == 35);
    try press(&x.s, x.window, .escape, "");
    try x.push(p, false);
    try expectEqual(Clip{ .row = 1, .start = 20, .end = 60 }, x.f.clips.items[1]);
    try x.expectReasons(.{ .selected = 1 });
    try expect(!t.group.widget.handle(.cancel));
    // Back to where it was.
    try x.pull(try x.at(1, 40), p);
    try x.move(try x.at(1, 40));
    try x.push(try x.at(1, 40), false);
    try x.expectReasons(.{});
    // The hand is not quite still during a click.
    p = try x.at(1, 40);
    t.step = 0;
    try x.push(p, true);
    try x.move(.{ p[0] + 1, p[1] });
    try x.push(.{ p[0] + 1, p[1] }, false);
    try x.expectReasons(.{});
    // The program can say no, and then it stays at the last place that was right.
    var picky = Film.all;
    picky.allows = Film.notLast;
    t.setSource(.{ .context = &x.f, .vtable = &picky });
    t.step = 1;
    try app.check();
    try x.pull(try x.at(1, 40), try x.at(2, 40));
    try x.move(try x.at(3, 40));
    try x.push(try x.at(3, 40), false);
    try x.expectLast(2, 20, 60);
    // It cannot be moved at all.
    t.setSource(.{ .context = &x.f, .vtable = &Film.plain });
    try app.check();
    try x.drag(try x.at(2, 40), try x.at(1, 40));
    try x.expectLast(2, 20, 60);
}

test "moving the ends of bars" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    var p = try x.at(0, 10);
    try x.move(.{ p[0] + 2, p[1] });
    try expectEqual(flitz.platform.Cursor.we, t.group.widget.cursor.?);
    try x.move(.{ p[0] + 20, p[1] });
    try expectEqual(null, t.group.widget.cursor);
    try x.drag(.{ p[0] + 2, p[1] }, .{ p[0] + 22, p[1] + 90 });
    try x.expectLast(0, 15, 30);
    // Not past the other end.
    p = try x.at(0, 15);
    try x.drag(p, .{ p[0] + 300, p[1] });
    try x.expectLast(0, 29, 30);
    p = try x.at(1, 60);
    try x.drag(.{ p[0] - 2, p[1] }, .{ 33, p[1] });
    try x.expectLast(1, 20, 21);
    // Nor out of the range.
    p = try x.at(0, 70);
    try x.drag(.{ p[0] - 1, p[1] }, .{ 695, p[1] });
    try x.expectLast(0, 50, 100);
    p = try x.at(0, 50);
    try x.drag(p, .{ 2, p[1] });
    try x.expectLast(0, 0, 100);
    // Without steps it has at least a pixel.
    t.step = 0;
    p = try x.at(3, 10);
    try x.drag(.{ p[0] - 1, p[1] }, .{ 33, p[1] });
    try x.expectLast(3, 0, 0.25);
    // Where the bar is held does not matter.
    x.f.clips.items[0] = .{ .row = 2, .start = 10, .end = 42 };
    t.itemsChanged();
    try app.check();
    p = try x.at(2, 10);
    try x.drag(.{ p[0] + 3, p[1] }, .{ 2, p[1] });
    try x.expectLast(2, 0, 42);
    // Parts that are no numbers of the computer are still exact.
    t.step = 0.1;
    p = try x.at(2, 42);
    try x.drag(.{ p[0] - 1, p[1] }, .{ p[0] - 6, p[1] });
    try expectEqual(40.8, x.f.clips.items[x.f.clips.items.len - 1].end);
    // Not further than the end, if there is more room.
    t.setZoom(2);
    try app.check();
    p = try x.at(2, 40.8);
    try x.drag(.{ p[0] - 1, p[1] }, .{ p[0] + 200, p[1] });
    try x.expectLast(2, 0, 100);
    t.setZoom(4);
    try app.check();
    // A short one can be moved, too.
    x.f.clips.items[0] = .{ .row = 2, .start = 40, .end = 42 };
    t.itemsChanged();
    t.step = 1;
    try app.check();
    p = try x.at(2, 41);
    const first = x.f.clips.items[0];
    try x.drag(p, .{ p[0] + 40, p[1] });
    try x.expectLast(first.row, first.start + 10, first.end + 10);
}

test "selecting bars" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    const p = try x.at(1, 40);
    try x.click(p);
    try x.expectReasons(.{ .selected = 1 });
    for (0..2) |_| for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{ .activated = 1 });
    // One click each on two of them.
    try x.click(p);
    t.select(null);
    for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{ .selected = 1 });
    // Nothing there, also in rows that do not exist.
    try x.click(try x.at(1, 80));
    try expectEqual(null, t.selected);
    try x.click(.{ p[0], 335 });
    try x.expectReasons(.{ .selected = 1 });
    // The selected one is on top.
    try x.f.clips.append(testing.allocator, .{ .row = 1, .start = 30, .end = 50 });
    t.itemsChanged();
    try app.check();
    try x.click(p);
    try expectEqual(Id{ .row = 1, .index = 1 }, t.selected);
    t.select(.{ .row = 1, .index = 0 });
    try x.click(p);
    try expectEqual(Id{ .row = 1, .index = 0 }, t.selected);
    // What does not exist any more is not selected.
    t.select(.{ .row = 1, .index = 1 });
    _ = x.f.clips.pop();
    t.itemsChanged();
    try expectEqual(null, t.selected);
    // Neither the middle button nor moving away make a double click.
    t.select(.{ .row = 1, .index = 0 });
    try app.check();
    reasons = .initFill(0);
    try x.move(p);
    for (0..2) |_| for ([_]bool{ true, false }) |down| {
        try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = p[0], .y = p[1] }, .button = .middle, .down = down, .time_ms = 0 } });
        try app.check();
    };
    t.setSource(.{ .context = &x.f, .vtable = &Film.plain });
    try app.check();
    try x.click(p);
    try x.push(p, true);
    try x.move(.{ p[0] + 60, p[1] + 60 });
    try x.push(.{ p[0] + 60, p[1] + 60 }, false);
    try x.expectReasons(.{ .selected = 1 });
    // The hint is its own, or the name if that is cut.
    flitz.Tooltip.delay = 0;
    defer flitz.Tooltip.delay = 1;
    try app.check();
    try x.move(p);
    try testing.expectEqualStrings("Hint", helpers.tipText().?);
    try x.move(try x.at(0, 20));
    try testing.expectEqualStrings("A name that is too long for it", helpers.tipText().?);
    t.setSource(null);
    try app.check();
    try x.click(p);
}

test "keys for bars" {
    for ([_]bool{ false, true }) |rtl| {
        var x: TimeTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const t = x.t;
        // Not in the order of time. The last one begins at the same time as another.
        try x.f.clips.append(testing.allocator, .{ .row = 0, .start = 40, .end = 45 });
        try x.f.clips.append(testing.allocator, .{ .row = 0, .start = 50, .end = 55 });
        t.itemsChanged();
        const Step = struct { flitz.event.Key, usize, usize };
        for ([_]Step{
            .{ .right, 0, 0 },
            .{ .right, 0, 2 },
            .{ .right, 0, 1 },
            .{ .right, 0, 3 },
            .{ .right, 0, 3 },
            .{ .left, 0, 1 },
            .{ .left, 0, 2 },
            .{ .down, 1, 0 },
            // There is nothing in the row between them.
            .{ .down, 3, 0 },
            .{ .down, 3, 0 },
            .{ .up, 1, 0 },
            // The one that is nearest to the middle of it.
            .{ .up, 0, 2 },
            .{ .up, 0, 2 },
        }) |step| {
            try hold(&x.s, x.window, step[0], .{});
            try expectEqual(Id{ .row = step[1], .index = step[2] }, t.selected);
        }
        try x.expectReasons(.{ .selected = 10 });
        t.select(.{ .row = 1, .index = 0 });
        try hold(&x.s, x.window, .right, .{ .ctrl = true });
        try x.expectLast(1, 21, 61);
        try hold(&x.s, x.window, .left, .{ .ctrl = true, .shift = true });
        try x.expectLast(1, 21, 60);
        try hold(&x.s, x.window, .down, .{ .ctrl = true });
        try x.expectLast(2, 21, 60);
        for (0..5) |_| try hold(&x.s, x.window, .up, .{ .ctrl = true });
        try x.expectLast(0, 21, 60);
        try x.expectReasons(.{ .moved = 5 });
        t.step = 0;
        try hold(&x.s, x.window, .left, .{ .ctrl = true });
        try x.expectLast(0, 19, 58);
        try x.expectReasons(.{ .moved = 1 });
        try press(&x.s, x.window, .enter, "\r");
        try x.expectReasons(.{});
        t.group.widget.when.enter_key = true;
        try press(&x.s, x.window, .enter, "\r");
        const n = x.f.clips.items.len;
        try press(&x.s, x.window, .delete, "");
        try expectEqual(n - 1, x.f.clips.items.len);
        try press(&x.s, x.window, .delete, "");
        try expectEqual(n - 1, x.f.clips.items.len);
        try x.expectReasons(.{ .activated = 1, .removed = 1 });
        // Keys wait until the button is up.
        const p = try x.at(3, 5);
        t.select(.{ .row = 0, .index = 0 });
        try app.check();
        try x.push(p, true);
        try hold(&x.s, x.window, .up, .{});
        try expect(t.hold != null);
        try expectEqual(Id{ .row = 3, .index = 0 }, t.selected);
        try x.push(p, false);
        // The program can say no. What has moved is seen.
        var picky = Film.all;
        picky.allows = Film.notLast;
        t.setSource(.{ .context = &x.f, .vtable = &picky });
        x.f.clips.items[0] = .{ .row = 2, .start = 1, .end = 2 };
        t.itemsChanged();
        t.select(.{ .row = 2, .index = 0 });
        const old = x.f.clips.items[x.f.clips.items.len - 1];
        try hold(&x.s, x.window, .down, .{ .ctrl = true });
        try expectEqual(old, x.f.clips.items[x.f.clips.items.len - 1]);
        t.setZoom(100);
        t.step = 1;
        try app.check();
        t.area.scrollTo(0, 0);
        try app.check();
        for (0..6) |_| try hold(&x.s, x.window, .right, .{ .ctrl = true });
        try x.expectLast(2, 7, 8);
        try app.check();
        const seen = try t.placeOf(.{ .row = 2, .start = 7, .end = 8 });
        try expectEqual(seen, seen.intersect(t.area.view));
        // Nothing to change with.
        t.setSource(.{ .context = &x.f, .vtable = &Film.plain });
        t.select(.{ .row = 0, .index = 0 });
        reasons = .initFill(0);
        try hold(&x.s, x.window, .right, .{ .ctrl = true });
        try press(&x.s, x.window, .delete, "");
        try x.expectReasons(.{});
    }
}

test "the marker" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    const top: i32 = 40 + t.area.view.y - 5;
    const start = 30 + t.area.view.x;
    try x.click(.{ start + 100, top });
    try expectEqual(null, t.marker);
    t.setMarker(10);
    try app.check();
    try expectEqual(flitz.Color.windows_blue.pixel(), x.pixel(.{ start + 40, 40 + t.area.view.bottom() - 20 }));
    try x.push(.{ start + 101, top }, true);
    try expectEqual(25, t.marker);
    try x.move(.{ start + 200, 300 });
    try expectEqual(50, t.marker);
    try x.expectReasons(.{ .marked = 2 });
    // It is only at the top that the vertical direction means nothing.
    try expect(!t.group.widget.hasTimeout());
    try press(&x.s, x.window, .escape, "");
    try expectEqual(10, t.marker);
    try x.push(.{ start + 200, 300 }, false);
    try x.expectReasons(.{ .marked = 1 });
    // Only a call if it is another time.
    try x.push(.{ start + 40, top }, true);
    try x.move(.{ start + 41, top });
    try press(&x.s, x.window, .escape, "");
    try x.push(.{ start + 41, top }, false);
    try x.expectReasons(.{});
    // It follows at once, as there is no other use for a click.
    t.step = 0;
    try x.push(.{ start + 40, top }, true);
    try x.move(.{ start + 41, top });
    try expectEqual(10.25, t.marker);
    try press(&x.s, x.window, .escape, "");
    try x.push(.{ start + 41, top }, false);
    try x.expectReasons(.{ .marked = 2 });
    // Two clicks there are for no bar.
    t.select(.{ .row = 1, .index = 0 });
    try x.click(.{ start + 40, top });
    for ([_]bool{ true, false }) |down| try x.push(.{ start + 40, top }, down);
    try x.expectReasons(.{});
    t.select(null);
    // No further than the range. The view does not count as clicked then.
    try x.push(.{ start + 398, top }, true);
    try x.move(.{ start + 450, top });
    try expectEqual(100, t.marker);
    try x.push(.{ start + 450, top }, false);
    try expectEqual(null, t.selected);
    t.setZoom(2);
    t.setMarker(0);
    try app.check();
    try x.click(.{ start + 300, top });
    try expectEqual(100, t.marker);
}

test "zooming and scrolling" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    const a = &t.area;
    try expectEqual(400, a.content.w);
    try expect(!a.horizontal_bar.slider.widget.visible());
    // What is at the mouse stays there.
    const p = try x.at(2, 25);
    try x.s.headless.post(x.window, .{ .wheel = .{ .at = .{ .x = p[0], .y = p[1], .modifiers = .{ .ctrl = true } }, .dx = 0, .dy = -1 } });
    try app.check();
    try expectEqual(5, t.zoom);
    try expectEqual(p[0], (try x.at(2, 25))[0]);
    try expectEqual(500, a.content.w);
    // Also with many small steps, there and back.
    for ([_]f32{ -0.17, 0.17 }) |by| {
        for (0..100) |_| {
            try x.s.headless.post(x.window, .{ .wheel = .{ .at = .{ .x = p[0], .y = p[1], .modifiers = .{ .ctrl = true } }, .dx = 0, .dy = by } });
            try app.check();
        }
        try expect(if (by < 0) 200 < t.zoom else t.zoom < 5.01);
        try expect(@abs(p[0] - (try x.at(2, 25))[0]) <= 1);
    }
    // After scrolling it is another one that stays.
    t.setZoom(40);
    try app.check();
    a.scrollTo(a.x + 100, a.y);
    try app.check();
    const there = t.valueAt(p[0] - 30);
    try x.s.headless.post(x.window, .{ .wheel = .{ .at = .{ .x = p[0], .y = p[1], .modifiers = .{ .ctrl = true } }, .dx = 0, .dy = -1 } });
    try app.check();
    try testing.expectApproxEqAbs(there, t.valueAt(p[0] - 30), 0.02);
    // In the middle for the program.
    t.setZoom(40);
    try app.check();
    const middle = t.valueAt(a.view.x + 200);
    t.setZoom(80);
    try app.check();
    try testing.expectApproxEqAbs(middle, t.valueAt(a.view.x + 200), 0.02);
    // Not so far that the pixels cannot be counted.
    t.setZoom(1e30);
    try app.check();
    try expectEqual(1 << 29, a.content.w);
    t.setZoom(0);
    try app.check();
    try expectEqual(0.01, t.zoom);
    t.showAll();
    try app.check();
    try expectEqual(4, t.zoom);
    t.group.widget.resize(.init(30, 40, t.group.widget.rect.w + 100, 300));
    try app.check();
    try expectEqual(5, t.zoom);
    t.setZoom(5);
    t.group.widget.resize(.init(30, 40, t.group.widget.rect.w - 100, 300));
    try app.check();
    try expectEqual(5, t.zoom);
    t.setZoom(4);
    try app.check();
    try press(&x.s, x.window, @fromBackingInt('+'), "+");
    try expectEqual(5, t.zoom);
    try press(&x.s, x.window, @fromBackingInt('-'), "-");
    try expectEqual(4, t.zoom);
    // Only the rows in view are asked for. One is selected, and seen again when it is chosen.
    t.setZoom(40);
    x.f.rows = 500;
    x.f.clips.items[3].row = 400;
    t.itemsChanged();
    t.select(.{ .row = 1, .index = 0 });
    a.scrollTo(0, 0);
    try app.check();
    x.f.asked = 0;
    t.group.widget.redraw();
    try app.check();
    try expectEqual(3, x.f.asked);
    try hold(&x.s, x.window, .down, .{});
    try app.check();
    const r = try t.placeOf(.{ .row = 400, .start = 0, .end = 1 });
    try expectEqual(r, r.intersect(a.view));
    try hold(&x.s, x.window, .end, .{});
    try app.check();
    try expectEqual(a.content.w - a.view.w, a.x);
    try hold(&x.s, x.window, .home, .{});
    try app.check();
    try expectEqual(0, a.x);
    // Not while the mouse holds something.
    const zoom = t.zoom;
    t.group.widget.redraw();
    a.scrollTo(700, 0);
    try app.check();
    const bar = try x.at(1, 25);
    try x.push(bar, true);
    try x.s.headless.post(x.window, .{ .wheel = .{ .at = .{ .x = bar[0], .y = bar[1], .modifiers = .{ .ctrl = true } }, .dx = 0, .dy = -1 } });
    try app.check();
    try expectEqual(zoom, t.zoom);
    try x.push(bar, false);
    // Neither the times nor the scrollbar are above bars.
    a.scrollTo(700, try Timeline.rowHeight(&t.group.widget));
    try app.check();
    const edge = try x.at(1, 20);
    try x.move(edge);
    try expect(t.group.widget.cursor != null);
    try x.move(.{ edge[0], 40 + a.view.bottom() + 5 });
    try expectEqual(null, t.group.widget.cursor);
    a.scrollTo(900, try Timeline.rowHeight(&t.group.widget));
    try app.check();
    const hidden = try x.at(0, 30);
    try expect(hidden[1] < 40 + a.view.y);
    try x.move(.{ hidden[0] - 1, hidden[1] });
    try expectEqual(null, t.group.widget.cursor);
    // The background moves all.
    a.scrollTo(100, 100);
    try app.check();
    const q: [2]i32 = .{ 30 + a.view.x + 300, 40 + a.view.y + 90 };
    try x.pull(q, .{ q[0] - 50, q[1] - 30 });
    try expectEqual([2]i32{ 150, 130 }, [2]i32{ a.x, a.y });
    try press(&x.s, x.window, .escape, "");
    try app.check();
    try expectEqual([2]i32{ 100, 100 }, [2]i32{ a.x, a.y });
    try x.push(.{ q[0] - 50, q[1] - 30 }, false);
    // A bar goes on at the edge, and stays in view.
    a.scrollTo(0, 0);
    t.setZoom(20);
    try app.check();
    a.scrollTo(0, 0);
    try app.check();
    const from = try x.at(0, 15);
    try x.pull(from, .{ 690, from[1] });
    try expect(t.group.widget.hasTimeout());
    var last = t.hold.?.bar.now.start;
    for (0..20) |_| {
        t.group.widget.removeTimeout();
        try t.group.widget.addTimeout(0);
        try app.check();
        const now = t.hold.?.bar.now;
        try expect(last < now.start);
        last = now.start;
        try expect((try t.placeOf(now)).x < a.view.right());
    }
    try x.push(.{ 690, from[1] }, false);
    try expect(!t.group.widget.hasTimeout());
    try x.expectLast(0, last, last + 20);
}

test "bars on the screen" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    const a = &t.area;
    const p = try x.at(0, 10);
    const low = 40 + (try t.placeOf(.{ .row = 0, .start = 0, .end = 1 })).bottom() - 3;
    try expectEqual(0x00c800, x.pixel(.{ p[0] + 3, low }));
    try expectEqual(0xffffff, x.pixel(.{ p[0] - 3, low }));
    // While it is moved it is drawn elsewhere.
    try x.pull(try x.at(0, 20), try x.at(2, 20));
    try app.check();
    try expectEqual(0xffffff, x.pixel(.{ p[0] + 3, low }));
    try expectEqual(0x00c800, x.pixel(.{ p[0] + 3, low + 2 * try Timeline.rowHeight(&t.group.widget) }));
    try press(&x.s, x.window, .escape, "");
    try x.push(p, false);
    // The names have the room that the longest needs, but no more than half.
    const names = a.view.x;
    try expect(50 < names and names < 150);
    t.group.widget.resize(.init(30, 40, 100, 300));
    try app.check();
    try expect(40 < a.view.w and a.view.w < 60);
    // At the other side if it is read from there. Time goes on from left to right.
    t.group.widget.resize(.init(30, 40, 500, 300));
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    try expect(a.view.x < 5);
    try expect(t.xOf(10) < t.xOf(20));
}

test "short times that are a long way from zero" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    const t = x.t;
    // Seconds since 1970. Closer than this the numbers are all the same.
    for ([_][2]f64{ .{ 1.7e9, 0.1 }, .{ 1.7e9, 1e-4 }, .{ -1.7e9, 0.1 }, .{ 1.7e12, 1 } }) |v| {
        t.setRange(v[0], v[0] + v[1]);
        t.showAll();
        try app.check();
        t.setZoom(1e30);
        try app.check();
    }
}

test "a double click on the times opens no bar" {
    var x: TimeTest = undefined;
    try x.begin();
    defer x.end();
    try x.click(try x.at(0, 20));
    try expectEqual(Id{ .row = 0, .index = 0 }, x.t.selected);
    const view = x.t.area.view;
    const p = [2]i32{ 30 + view.x + 200, 40 + view.y - 5 };
    try x.move(.{ 0, 0 });
    for ([_]u64{ 5000, 5100 }) |ms| for ([_]bool{ true, false }) |down| {
        try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = p[0], .y = p[1] }, .button = .left, .down = down, .time_ms = @intCast(ms) } });
        try app.check();
    };
    try expectEqual(0, reasons.get(.activated));
}
