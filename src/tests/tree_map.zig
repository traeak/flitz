// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Boxes as large as what they stand for.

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

/// What is in each item. Number 0 has all the others.
const Tree = struct {
    sizes: []const f64,
    /// The first one inside, and how many there are.
    inside: []const [2]usize,
    asked: u64 = 0,

    fn source(k: *Tree) flitz.TreeMap.Source {
        return .{ .context = k, .vtable = &.{ .item = item, .count = count, .child = child } };
    }
    fn item(context: *anyopaque, i: usize) flitz.Widget.Error!flitz.TreeMap.Item {
        const k: *Tree = @ptrCast(@alignCast(context));
        k.asked |= @as(u64, 1) << @intCast(i);
        return .{ .name = "Name", .size = k.sizes[i] };
    }
    fn count(context: *anyopaque, i: usize) usize {
        const k: *Tree = @ptrCast(@alignCast(context));
        return if (i < k.inside.len) k.inside[i][1] else 0;
    }
    fn child(context: *anyopaque, i: usize, n: usize) usize {
        const k: *Tree = @ptrCast(@alignCast(context));
        return k.inside[i][0] + n;
    }
};

var reasons: [3]u32 = @splat(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const t: *flitz.TreeMap = @ptrCast(@alignCast(data.?));
    reasons[@backingInt(t.reason)] += 1;
}

const TreeTest = struct {
    s: Setup,
    window: *flitz.Window,
    t: *flitz.TreeMap,
    tree: Tree,

    /// The room inside of the box has this size.
    fn begin(x: *TreeTest, sizes: []const f64, inside: []const [2]usize, w: i32, h: i32) !void {
        try x.s.start();
        x.tree = .{ .sizes = sizes, .inside = inside };
        x.window = try .create(700, 500, "test");
        x.t = try .create(&x.window.group, .{}, "");
        const free = x.t.widget.style.get(.box).inset(.{}, .sized(1000, 1000));
        x.t.widget.resize(.init(0, 0, w + 1000 - free.w, h + 1000 - free.h));
        try x.t.setSource(x.tree.source(), 0);
        x.t.widget.setCallback(note, x.t);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.t.widget.takeFocus();
        try app.check();
        reasons = @splat(0);
    }
    fn end(x: *TreeTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn rectOf(x: *TreeTest, item: usize) flitz.Rectangle {
        return x.t.cells.items[x.t.cellOf(item).?].rect;
    }
    /// At its upper left corner, where the name is.
    fn click(x: *TreeTest, item: usize, times: u32) !void {
        const r = x.t.widget.placed(x.rectOf(item));
        const at: [2]i32 = .{ if (app.right_to_left) r.right() - 5 else r.x + 5, r.y + 5 };
        try single(&x.s, x.window, at[0], at[1], .{});
        for (1..times) |_| for ([_]bool{ true, false }) |down| try mouse(&x.s, x.window, at[0], at[1], down);
    }
};

test "boxes have the right sizes" {
    var x: TreeTest = undefined;
    // The example of the article. The order of the program does not matter.
    try x.begin(&.{ 0, 3, 6, 2, 6, 1, 4, 2, 0, -1, std.math.nan(f64) }, &.{.{ 1, 10 }}, 600, 400);
    defer x.end();
    const o = x.t.widget.style.get(.box).inset(.{}, .sized(1000, 1000));
    const Expected = struct { usize, flitz.Rectangle };
    for ([_]Expected{
        .{ 2, .init(0, 0, 300, 200) },
        .{ 4, .init(0, 200, 300, 200) },
        .{ 6, .init(300, 0, 171, 233) },
        .{ 1, .init(471, 0, 129, 233) },
        .{ 3, .init(300, 233, 120, 167) },
        .{ 7, .init(420, 233, 120, 167) },
        .{ 5, .init(540, 233, 60, 167) },
    }) |e| try expectEqual(e[1].moved(o.x, o.y), x.rectOf(e[0]));
    // Those without a size are not there.
    try expectEqual(7, x.t.cells.items.len);
    // All are alike, so each has another color, and there are eight.
    for (x.t.cells.items) |cell| {
        const nth = cell.item - 1;
        try expectEqual(flitz.Chart.usualColor(x.t.widget.style, nth), cell.color);
    }
    // Nothing at all.
    x.tree.inside = &.{.{ 8, 3 }};
    x.t.itemsChanged();
    try app.check();
    try expectEqual(0, x.t.cells.items.len);
    try hold(&x.s, x.window, .right, .{});
    try expectEqual(null, x.t.current);
    try x.t.setSource(null, 0);
    try app.check();
    try expectEqual(null, x.t.top());
}

test "only what can be seen is asked for" {
    var x: TreeTest = undefined;
    // 1 has 3 and 4, and 2 is far too small for a box, so nobody asks for 5, which is in it.
    try x.begin(&.{ 0, 1e9, 1, 5, 5, 1 }, &.{ .{ 1, 2 }, .{ 3, 2 }, .{ 5, 1 } }, 300, 200);
    defer x.end();
    try expectEqual(0b011110, x.tree.asked);
    try expectEqual(null, x.t.cellOf(2));
    // What is inside is inside, below the name.
    const outer = x.rectOf(1);
    for ([_]usize{ 3, 4 }) |i| {
        const cell = x.t.cells.items[x.t.cellOf(i).?];
        try expectEqual(1, cell.depth);
        try expectEqual(x.t.cellOf(1), cell.parent);
        try expect(outer.y + x.t.cells.items[0].header <= cell.rect.y);
        try expectEqual(cell.rect, cell.rect.intersect(outer));
    }
    try expect(x.t.cells.items[0].is_open and 0 < x.t.cells.items[0].header);
    // The second one is only a part of a pixel wide.
    x.tree.inside = &.{.{ 1, 2 }};
    x.tree.sizes = &.{ 0, 59920, 80 };
    x.t.itemsChanged();
    try app.check();
    try expectEqual(1, x.t.cells.items.len);
    // These would be 10 pixels wide and one high, which is of no use.
    x.tree.inside = &.{.{ 1, 12 }};
    x.tree.sizes = &.{ 0, 40000, 19900, 10, 10, 10, 10, 10, 10, 10, 10, 10, 10 };
    x.t.itemsChanged();
    try app.check();
    try expectEqual(2, x.t.cells.items.len);
    // It ends with something that is in itself, too.
    x.tree.inside = &.{ .{ 1, 1 }, .{ 1, 1 } };
    x.t.itemsChanged();
    try app.check();
    try expect(1 < x.t.cells.items.len and x.t.cells.items.len < 32);
    x.t.widget.resize(.sized(3000, 3000));
    try app.check();
    try expectEqual(32, x.t.cells.items.len);
}

const three = [_][2]usize{ .{ 1, 3 }, .{ 4, 2 }, .{ 0, 0 }, .{ 6, 1 } };

test "going into boxes" {
    for ([_]bool{ false, true }) |rtl| {
        var x: TreeTest = undefined;
        try x.begin(&.{ 0, 5, 3, 2, 1, 1, 1 }, &three, 400, 300);
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const t = x.t;
        try x.click(1, 1);
        try expectEqual(1, t.current);
        try expectEqual([3]u32{ 1, 0, 0 }, reasons);
        try x.click(4, 1);
        try expectEqual(4, t.current);
        // There is nothing in this one. The third click is not a double click, too.
        try x.click(4, 3);
        try expectEqual([3]u32{ 2, 0, 1 }, reasons);
        try x.click(1, 2);
        try expectEqual(1, t.top());
        try expectEqual(null, t.current);
        try app.check();
        try expectEqual(2, t.cells.items.len);
        try expectEqual([3]u32{ 3, 1, 1 }, reasons);
        // Back, and it is the one that was left.
        try press(&x.s, x.window, .backspace, "");
        try expectEqual(0, t.top());
        try expectEqual(1, t.current);
        try expectEqual([3]u32{ 3, 2, 1 }, reasons);
        try expect(!t.leave());
        // The same with the enter key.
        try app.check();
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(1, t.top());
        try expect(t.leave());
        t.select(2);
        try app.check();
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(1, reasons[2]);
        t.widget.when.enter_key = true;
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(2, reasons[2]);
        // Another one is selected between two clicks.
        t.select(null);
        reasons = @splat(0);
        try x.click(1, 1);
        const inner = t.widget.placed(x.rectOf(4));
        const at: [2]i32 = .{ inner.centerX(), inner.centerY() };
        try single(&x.s, x.window, at[0], at[1], .{});
        t.select(1);
        for ([_]bool{ true, false }) |down| try mouse(&x.s, x.window, at[0], at[1], down);
        try expectEqual(4, t.current);
        try expectEqual([3]u32{ 3, 0, 0 }, reasons);
        reasons = .{ 0, 0, 2 };
        // One click each on two of them.
        try x.click(2, 1);
        app.current.clicks = 1;
        const r = t.widget.placed(x.rectOf(4));
        try mouse(&x.s, x.window, r.centerX(), r.centerY(), true);
        try mouse(&x.s, x.window, r.centerX(), r.centerY(), false);
        try expectEqual(4, t.current);
        try expectEqual(2, reasons[2]);
    }
}

test "keys in boxes" {
    for ([_]bool{ false, true }) |rtl| {
        var x: TreeTest = undefined;
        // 1 is at the left, and has 4 above 5. 2 is above 3, which has 6.
        try x.begin(&.{ 0, 5, 3, 2, 1, 1, 1 }, &three, 400, 300);
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const on: flitz.event.Key, const back: flitz.event.Key = if (rtl) .{ .left, .right } else .{ .right, .left };
        const Step = struct { flitz.event.Key, bool, usize };
        for ([_]Step{
            .{ on, false, 2 },
            .{ on, false, 2 },
            .{ .down, false, 6 },
            .{ .down, false, 6 },
            .{ .up, true, 3 },
            .{ .up, true, 3 },
            .{ .down, true, 6 },
            .{ .down, true, 6 },
            .{ back, false, 5 },
            .{ .up, false, 4 },
            .{ on, false, 2 },
            .{ back, false, 4 },
            .{ .up, true, 1 },
            .{ .down, true, 4 },
        }) |step| {
            try hold(&x.s, x.window, step[0], .{ .ctrl = step[1] });
            try expectEqual(step[2], x.t.current);
        }
        try expectEqual([3]u32{ 10, 0, 0 }, reasons);
    }
}

test "names and frames of boxes" {
    var x: TreeTest = undefined;
    try x.begin(&.{ 0, 5, 3, 2, 1, 1, 1 }, &three, 400, 300);
    defer x.end();
    const Look = struct {
        fn at(window: *flitz.Window, r: flitz.Rectangle, dx: i32, dy: i32) u32 {
            return window.surface.at(@intCast(r.x + dx), @intCast(r.y + dy)) & 0xffffff;
        }
    };
    // The outermost ones have the colors of a chart, and what is inside is lighter.
    const one = x.rectOf(1);
    try expectEqual(flitz.Chart.colors[0].pixel(), Look.at(x.window, one, 1, 1));
    try expectEqual(flitz.Chart.colors[0].lerp(.white, 0.15).pixel(), Look.at(x.window, x.rectOf(4), 1, 1));
    // The second one has nothing in it, so the third one has the second color.
    try expectEqual(0xbfbfbf, Look.at(x.window, x.rectOf(2), 1, 1) & 0xfefefe | 0x010101);
    try expectEqual(flitz.Chart.colors[1].pixel(), Look.at(x.window, x.rectOf(3), 1, 1));
    // With a gap between them.
    try expectEqual(0xffffff, Look.at(x.window, one, one.w - 1, 50));
    x.t.select(1);
    try app.check();
    try expectEqual(flitz.Color.windows_blue.pixel(), Look.at(x.window, one, one.w - 1, 50));
    // The hint is the name.
    flitz.Tooltip.delay = 0;
    defer flitz.Tooltip.delay = 1;
    const r = x.rectOf(2);
    try moveTo(&x.s, x.window, r.centerX(), r.centerY());
    try testing.expectEqualStrings("Name", helpers.tipText().?);
}
