// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Bars for what a program spends its time with.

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
const FlameGraph = flitz.FlameGraph;

/// Number 0 has all the others.
const Tree = struct {
    names: []const []const u8,
    sizes: []const f64,
    /// The first one inside, and how many there are.
    inside: []const [2]usize,
    asked: usize = 0,

    fn source(k: *Tree) FlameGraph.Source {
        return .{ .context = k, .vtable = &.{ .item = item, .count = count, .child = child } };
    }
    fn item(context: *anyopaque, i: usize) flitz.Widget.Error!FlameGraph.Item {
        const k: *Tree = @ptrCast(@alignCast(context));
        k.asked += 1;
        return .{ .name = k.names[i], .size = k.sizes[i] };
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

const usual: Tree = .{
    .names = &.{ "main", "read", "draw", "tiny", "parse", "text", "lines", "text", "glyph" },
    .sizes = &.{ 100, 30, 60, 0.1, 20, 40, 10, 20, 15 },
    //          main      read      draw      tiny      parse     text      lines     text
    .inside = &.{ .{ 1, 3 }, .{ 4, 1 }, .{ 5, 2 }, .{ 0, 0 }, .{ 0, 0 }, .{ 7, 1 }, .{ 0, 0 }, .{ 8, 1 } },
};

/// One that never ends: each has another one inside with the same size.
const Endless = struct {
    fn item(_: *anyopaque, _: usize) flitz.Widget.Error!FlameGraph.Item {
        return .{ .name = "again", .size = 1 };
    }
    fn count(_: *anyopaque, _: usize) usize {
        return 1;
    }
    fn child(_: *anyopaque, i: usize, _: usize) usize {
        return i + 1;
    }
};

var reasons: [3]u32 = @splat(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const f: *FlameGraph = @ptrCast(@alignCast(data.?));
    reasons[@backingInt(f.reason)] += 1;
}

const Example = struct {
    s: Setup,
    window: *flitz.Window,
    f: *FlameGraph,
    tree: Tree,

    /// 400 pixels wide inside, and so many rows high.
    fn start(e: *Example, rows: i32) !void {
        try e.s.start();
        e.tree = usual;
        e.window = try .create(500, 400, "test");
        e.f = try .create(&e.window.group, .{}, "");
        const w = &e.f.group.widget;
        e.f.wanted_rows = @intCast(rows);
        const free = w.style.get(.box).inset(.{}, .sized(1000, 1000));
        w.resize(.init(10, 10, 1400 - free.w, (try w.measure()).h));
        try e.f.setSource(e.tree.source(), 0);
        w.setCallback(note, e.f);
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        _ = w.takeFocus();
        try app.check();
        reasons = @splat(0);
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        flitz.deinit();
    }
    fn rectOf(e: *Example, item: usize) flitz.Rectangle {
        return e.f.placeOf(e.f.cellOf(item).?);
    }
    fn key(e: *Example, k: flitz.event.Key) !void {
        try press(&e.s, e.window, k, "");
        try app.check();
    }
    /// In the window.
    fn middle(e: *Example, item: usize) [2]i32 {
        const r = e.rectOf(item);
        return .{ 10 + r.centerX(), 10 + r.centerY() };
    }
    fn double(e: *Example, item: usize) !void {
        const p = e.middle(item);
        try single(&e.s, e.window, p[0], p[1], .{});
        for ([_]bool{ true, false }) |down| try mouse(&e.s, e.window, p[0], p[1], down);
        try app.check();
    }
    /// From where one begins to read, and its row.
    fn expectPlace(e: *Example, item: usize, x: i32, wide: i32, row: i32) !void {
        const v = e.f.area.view;
        const r = e.rectOf(item);
        try expectEqual(x, if (app.right_to_left) v.right() - r.right() else r.x - v.x);
        try expectEqual(wide, r.w);
        try expectEqual(row, @divExact(if (e.f.grows_up) v.bottom() - r.bottom() else r.y - v.y, e.f.row_height));
    }
};

test "bars of a flame graph are as wide as their items" {
    for ([_][2]bool{ .{ false, false }, .{ true, false }, .{ false, true }, .{ true, true } }) |how| {
        var e: Example = undefined;
        try e.start(8);
        defer e.stop();
        app.setRightToLeft(how[0]);
        e.f.grows_up = how[1];
        e.f.group.widget.relayout();
        try app.check();
        try e.expectPlace(0, 0, 400, 0);
        try e.expectPlace(1, 0, 120, 1);
        try e.expectPlace(2, 120, 240, 1);
        try e.expectPlace(4, 0, 80, 2);
        try e.expectPlace(5, 120, 160, 2);
        try e.expectPlace(6, 280, 40, 2);
        try e.expectPlace(8, 120, 60, 4);
        try expect(e.f.cellOf(3) == null);
        const r = e.rectOf(5);
        try expectEqual(e.f.cellOf(5), e.f.cellAt(r.x, r.y));
        try expectEqual(e.f.cellOf(5), e.f.cellAt(r.right() - 1, r.bottom() - 1));
        // Main has done something itself.
        const own = if (how[0]) e.f.area.view.x + 5 else e.f.area.view.right() - 5;
        try expect(e.f.cellAt(own, e.rectOf(1).y) == null);
        // One color for one name.
        const cells = e.f.cells.items;
        try expectEqual(cells[e.f.cellOf(5).?].color, cells[e.f.cellOf(7).?].color);
        try expect(!std.meta.eql(cells[e.f.cellOf(5).?].color, cells[e.f.cellOf(6).?].color));
    }
}

test "going into a flame graph and back" {
    for ([_]bool{ false, true }) |by_mouse| {
        var e: Example = undefined;
        try e.start(8);
        defer e.stop();
        const f = e.f;
        if (by_mouse) try e.double(2) else {
            f.select(2);
            try e.key(.enter);
        }
        try expectEqual(1, reasons[1]);
        try expectEqual(2, f.top().?);
        // What it is in stays.
        try e.expectPlace(0, 0, 400, 0);
        try e.expectPlace(2, 0, 400, 1);
        try e.expectPlace(5, 0, 267, 2);
        try expect(f.cellOf(1) == null);
        if (by_mouse) try e.double(7) else {
            f.select(7);
            try e.key(.enter);
        }
        try testing.expectEqualSlices(usize, &.{ 0, 2, 5, 7 }, f.path.items);
        try e.expectPlace(8, 0, 300, 4);
        // Again there is nothing to do, and one without others is only told.
        try e.double(7);
        try expectEqual(2, reasons[1]);
        try expectEqual(0, reasons[2]);
        try e.double(8);
        try expectEqual(1, reasons[2]);
        try e.key(.backspace);
        try expectEqual(2, f.top().?);
        try expectEqual(7, f.current.?);
        // Directly to one of those above, which then is not a place to come back to.
        try e.double(7);
        try e.double(5);
        try testing.expectEqualSlices(usize, &.{ 0, 2, 5 }, f.path.items);
        try e.key(.backspace);
        try expectEqual(2, f.top().?);
        try e.double(0);
        try expectEqual(0, f.top().?);
        try expect(!f.leave());
        // From the program.
        try expect(!try f.enter(3));
        try f.enterPath(&.{ 0, 2, 5, 7, 8 });
        try app.check();
        try e.expectPlace(8, 0, 400, 4);
        try e.key(.home);
        try expectEqual(0, f.top().?);
        try expect(try f.enter(5));
        try expect(f.leave());
        try expectEqual(0, f.top().?);
    }
}

test "two clicks on different bars of a flame graph" {
    var e: Example = undefined;
    try e.start(8);
    defer e.stop();
    // Near each other: at the end of one row, and where the next one begins.
    const p = e.middle(2);
    const border = 10 + e.rectOf(5).y;
    for ([_]i32{ border - 1, border + 1 }) |y| {
        for ([_]bool{ true, false }) |down| try mouse(&e.s, e.window, p[0], y, down);
    }
    try testing.expectEqualSlices(u32, &.{ 2, 0, 0 }, &reasons);
    try expectEqual(5, e.f.current.?);
}

test "keys in a flame graph" {
    for ([_][2]bool{ .{ false, false }, .{ true, true } }) |how| {
        var e: Example = undefined;
        try e.start(8);
        defer e.stop();
        const f = e.f;
        app.setRightToLeft(how[0]);
        f.grows_up = how[1];
        f.group.widget.relayout();
        try app.check();
        const next: flitz.event.Key = if (how[0]) .left else .right;
        const before: flitz.event.Key = if (how[0]) .right else .left;
        const deeper: flitz.event.Key = if (how[1]) .up else .down;
        const back: flitz.event.Key = if (how[1]) .down else .up;
        // To the largest one each time, and at the ends it stays.
        const steps = [_]struct { flitz.event.Key, usize }{
            .{ deeper, 0 }, .{ deeper, 2 }, .{ deeper, 5 }, .{ next, 6 },   .{ next, 6 },
            .{ deeper, 6 }, .{ before, 5 }, .{ before, 4 }, .{ before, 4 }, .{ back, 1 },
            .{ back, 0 },   .{ back, 0 },   .{ before, 0 },
        };
        for (steps) |step| {
            try e.key(step[0]);
            try expectEqual(step[1], f.current.?);
            try expect(f.group.widget.isFocused());
        }
        try expectEqual(8, reasons[0]);
    }
}

test "a flame graph scrolls without asking again" {
    for ([_]bool{ false, true }) |grows_up| {
        var e: Example = undefined;
        try e.start(3);
        defer e.stop();
        const f = e.f;
        f.grows_up = grows_up;
        try f.setSource(e.tree.source(), 0);
        try app.check();
        try expect(f.area.vertical_bar.slider.widget.visible());
        const v = f.area.view;
        // It begins at the root.
        const root = e.rectOf(0);
        try expect(if (grows_up) root.bottom() == v.bottom() else root.y == v.y);
        try expect(!v.contains(e.rectOf(8).x, e.rectOf(8).centerY()));
        f.select(7);
        try app.check();
        e.tree.asked = 0;
        try e.key(if (grows_up) .up else .down);
        try expectEqual(8, f.current.?);
        try expect(v.contains(e.rectOf(8).x, e.rectOf(8).centerY()));
        try expect(!v.contains(root.x, e.rectOf(0).centerY()));
        // Only for drawing what is in view.
        try expect(e.tree.asked < 8);
        // The rows stay where they are when it gets another width.
        const y = e.rectOf(8).y;
        f.group.widget.resize(.init(10, 10, 300, f.group.widget.rect.h));
        try app.check();
        try expectEqual(y, e.rectOf(8).y);
        try e.key(if (grows_up) .page_down else .page_up);
        try expect(v.contains(root.x, e.rectOf(0).centerY()));
    }
}

test "searching in a flame graph" {
    var e: Example = undefined;
    try e.start(8);
    defer e.stop();
    const Pixel = struct {
        fn of(x: *Example, item: usize) u32 {
            const r = x.rectOf(item);
            const surface = x.window.surface;
            return surface.pixels[@as(usize, @intCast(11 + r.y)) * surface.width + @as(usize, @intCast(11 + r.x))];
        }
    };
    const text = Pixel.of(&e, 5);
    const lines = Pixel.of(&e, 6);
    try e.f.setSearch("TEX");
    try app.check();
    try expectEqual(text, Pixel.of(&e, 5));
    try expect(lines != Pixel.of(&e, 6));
    try e.f.setSearch("");
    try app.check();
    try expectEqual(lines, Pixel.of(&e, 6));
}

fn destroyIt(w: *flitz.Widget, _: ?*anyopaque) void {
    w.destroy();
}

test "unusual flame graphs" {
    var e: Example = undefined;
    try e.start(4);
    defer e.stop();
    const f = e.f;
    // Sizes that do not fit together, and some that are none.
    e.tree.sizes = &.{ 50, 30, 60, 10, 20, std.math.nan(f64), std.math.inf(f64), 20, 15 };
    f.itemsChanged();
    try app.check();
    try e.expectPlace(1, 0, 120, 1);
    for (f.cells.items) |cell| try expect(0 <= cell.start and cell.start <= cell.end and cell.end <= 1.000001);
    try expect(f.cellOf(5) == null and f.cellOf(6) == null);
    // One that would be wide enough if these did.
    e.tree.sizes = &.{ 1, 300, 1, 1, 1, 1, 1, 1, 1 };
    f.itemsChanged();
    try app.check();
    try expect(f.cellOf(1) != null and f.cellOf(2) == null);
    e.tree.sizes = &.{ 0, 0, -1, 0, 0, 0, 0, 0, 0 };
    f.itemsChanged();
    try app.check();
    try expectEqual(1, f.cells.items.len);
    // One that never ends.
    try f.setSource(.{ .context = f, .vtable = &.{ .item = Endless.item, .count = Endless.count, .child = Endless.child } }, 0);
    try app.check();
    try expectEqual(4096, f.cells.items.len);
    f.group.widget.resize(.init(0, 0, 3, 2));
    try app.check();
    try f.setSource(null, 0);
    try app.check();
    try expect(f.top() == null and !try f.enter(0) and !f.leave());
    try e.key(.down);
    // The callback destroys it.
    for (0..3) |n| {
        const other: *FlameGraph = try .create(&e.window.group, .init(10, 200, 400, 150), "");
        try other.setSource(e.tree.source(), 0);
        e.tree.sizes = usual.sizes;
        other.itemsChanged();
        other.group.widget.setCallback(destroyIt, null);
        try app.check();
        _ = other.group.widget.takeFocus();
        const count = e.window.group.children.items.len;
        other.select(2);
        const r = other.placeOf(other.cellOf(2).?);
        switch (n) {
            0 => try e.key(.up),
            1 => try e.key(.enter),
            else => for ([_]bool{ true, false, true, false }) |down| {
                if (count == e.window.group.children.items.len) try mouse(&e.s, e.window, 10 + r.centerX(), 200 + r.centerY(), down);
            },
        }
        try app.check();
        try expectEqual(count - 1, e.window.group.children.items.len);
    }
}
