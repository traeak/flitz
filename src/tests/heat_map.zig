// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Numbers that are shown as colors.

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
const HeatMap = flitz.HeatMap;
const Cell = HeatMap.Cell;

const Numbers = struct {
    asked: usize = 0,
    name: [20]u8 = undefined,

    const named: HeatMap.Source.VTable = .{ .value = value, .columnName = columnName, .rowName = rowName };
    const plain: HeatMap.Source.VTable = .{ .value = value };

    /// None in the second cell of the first row.
    fn value(context: *anyopaque, column: usize, row: usize) ?f64 {
        const n: *Numbers = @ptrCast(@alignCast(context));
        n.asked += 1;
        if (column == 1 and row == 0) return null;
        if (column == 2 and row == 0) return 1e300;
        return @floatFromInt(column + 10 * row);
    }
    fn columnName(context: *anyopaque, i: usize) flitz.Widget.Error![]const u8 {
        const n: *Numbers = @ptrCast(@alignCast(context));
        return std.fmt.bufPrint(&n.name, "C{d}", .{i}) catch unreachable;
    }
    fn rowName(context: *anyopaque, i: usize) flitz.Widget.Error![]const u8 {
        const n: *Numbers = @ptrCast(@alignCast(context));
        return std.fmt.bufPrint(&n.name, "Row @{d}", .{i}) catch unreachable;
    }
};

var reasons: [2]u32 = @splat(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const h: *HeatMap = @ptrCast(@alignCast(data.?));
    reasons[@backingInt(h.reason)] += 1;
}

const HeatTest = struct {
    s: Setup,
    window: *flitz.Window,
    h: *HeatMap,
    n: Numbers,

    /// Ten columns and five rows, without anything around them.
    fn begin(x: *HeatTest) !void {
        try x.s.start();
        x.n = .{};
        x.window = try .create(700, 400, "test");
        x.h = try .create(&x.window.group, .init(20, 30, 400, 200), "");
        x.h.has_legend = false;
        x.h.setSource(.{ .context = &x.n, .vtable = &Numbers.plain }, 10, 5);
        x.h.setRange(0, 49);
        x.h.group.widget.setCallback(note, x.h);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.h.group.widget.takeFocus();
        try app.check();
        reasons = @splat(0);
    }
    fn end(x: *HeatTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn at(x: *HeatTest, column: usize, row: usize) [2]i32 {
        const r = x.h.placeOf(.{ .column = column, .row = row });
        return .{ 20 + r.centerX(), 30 + r.centerY() };
    }
    fn pixel(x: *HeatTest, p: [2]i32) u32 {
        return x.window.surface.at(@intCast(p[0]), @intCast(p[1])) & 0xffffff;
    }
};

test "colors for numbers" {
    var x: HeatTest = undefined;
    try x.begin();
    defer x.end();
    const h = x.h;
    try h.setStops(&.{ .{ .at = 0, .color = .rgb(0, 0, 0) }, .{ .at = 1, .color = .rgb(245, 0, 0) } });
    try app.check();
    for ([_]bool{ false, true }) |rtl| {
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try app.check();
        try expectEqual(flitz.Rectangle.init(if (rtl) 360 else 0, 0, 40, 40), h.placeOf(.{ .column = 0, .row = 0 }));
        try expectEqual(0x000000, x.pixel(x.at(0, 0)));
        try expectEqual(@as(u32, 5 * 49) << 16, x.pixel(x.at(9, 4)));
        try expectEqual(@as(u32, 5 * 23) << 16, x.pixel(x.at(3, 2)));
        // There is no number. It is nearly as the background.
        const none = x.pixel(x.at(1, 0));
        try expect(none != x.pixel(.{ 600, 300 }) and 0xa0a0a0 < none);
        // A line between them.
        try expectEqual(x.pixel(.{ 600, 300 }), x.pixel(.{ 20 + h.placeOf(.{ .column = 3, .row = 2 }).right() - 1, 130 }));
        for (0..10) |column| for (0..5) |row| {
            const p = x.at(column, row);
            try expectEqual(Cell{ .column = column, .row = row }, h.cellAt(p[0] - 20, p[1] - 30));
        };
    }
    // Outside of the range, and none.
    try expectEqual(flitz.Color.rgb(245, 0, 0), h.colorOf(1000));
    try expectEqual(0, h.colorOf(-1000).pixel());
    h.setRange(5, 5);
    try expectEqual(0, h.colorOf(5).pixel());
    // The larger one may come first.
    h.setRange(49, 0);
    try expectEqual(flitz.Color.rgb(245, 0, 0), h.colorOf(0));
}

test "what is around the cells" {
    var x: HeatTest = undefined;
    try x.begin();
    defer x.end();
    const h = x.h;
    try expectEqual(flitz.Rectangle.init(0, 0, 400, 200), h.area.view);
    h.setSource(.{ .context = &x.n, .vtable = &Numbers.named }, 10, 5);
    h.has_legend = true;
    try app.check();
    const view = h.area.view;
    try expect(30 < view.x and view.x < 80 and view.right() == 400);
    try expect(10 < view.y and view.y < 25 and view.bottom() < 185);
    // The colors are below the cells, from the first to the last.
    var y: u32 = @intCast(30 + 200 - 8);
    const middle: u32 = @intCast(20 + view.centerX());
    const Ends = struct {
        fn find(window: *flitz.Window, color: flitz.Color, at_y: u32) ?u32 {
            for (20..420) |i| if (window.surface.at(@intCast(i), at_y) & 0xffffff == color.pixel()) return @intCast(i);
            return null;
        }
    };
    try expect(Ends.find(x.window, h.colorOf(0), y).? < middle - 50);
    try expect(middle + 50 < Ends.find(x.window, h.colorOf(49), y).?);
    app.setRightToLeft(true);
    try app.check();
    try expect(Ends.find(x.window, h.colorOf(49), y).? < Ends.find(x.window, h.colorOf(0), y).?);
    try expectEqual(0, h.area.view.x);
    try expect(helpers.firstInk(x.window, @intCast(20 + h.area.view.right() + 4), 420, 60, 80) != null);
    app.setRightToLeft(false);
    // The names have no more than half, and very small ones are no problem.
    for ([_]i32{ 60, 10, 1, 0 }) |size| {
        h.group.widget.resize(.init(20, 30, size, 200));
        try app.check();
        try expect(@divTrunc(size, 2) <= h.area.view.w);
        h.group.widget.resize(.init(20, 30, 200, size));
        try app.check();
    }
    h.group.widget.resize(.init(20, 30, 400, 200));
    // Squares.
    h.has_legend = false;
    h.square = true;
    h.setSource(.{ .context = &x.n, .vtable = &Numbers.plain }, 5, 5);
    try app.check();
    try expectEqual(flitz.Rectangle.init(160, 160, 40, 40), h.placeOf(.{ .column = 4, .row = 4 }));
    try expectEqual(null, h.cellAt(200, 50));
    try expectEqual(4, h.cellAt(199, 50).?.column);
    h.square = false;
    // The number is there if there is room for all of it.
    h.shows_numbers = true;
    h.select(null);
    for ([_]usize{ 5, 40 }) |columns| {
        h.setSource(.{ .context = &x.n, .vtable = &Numbers.plain }, columns, 5);
        h.digits = 2;
        try app.check();
        const r = h.placeOf(.{ .column = 0, .row = 0 });
        y = @intCast(30 + r.y);
        try expectEqual(columns == 5, helpers.firstInk(x.window, @intCast(20 + r.x), @intCast(20 + r.right() - 1), y, y + 38) != null);
    }
    // Nothing.
    h.setSource(null, 10, 5);
    try app.check();
    try expectEqual(null, h.cellAt(10, 10));
    h.setSource(.{ .context = &x.n, .vtable = &Numbers.named }, 10, 0);
    try app.check();
    try hold(&x.s, x.window, .right, .{});
    try expectEqual(null, h.selected);
}

test "selecting cells" {
    for ([_]bool{ false, true }) |rtl| {
        var x: HeatTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try app.check();
        const h = x.h;
        var p = x.at(3, 2);
        try single(&x.s, x.window, p[0], p[1], .{});
        try expectEqual(Cell{ .column = 3, .row = 2 }, h.selected);
        try expectEqual([2]u32{ 1, 0 }, reasons);
        for (0..2) |_| for ([_]bool{ true, false }) |down| try mouse(&x.s, x.window, p[0], p[1], down);
        try expectEqual([2]u32{ 1, 1 }, reasons);
        // One click each on two of them.
        try single(&x.s, x.window, p[0], p[1], .{});
        h.select(null);
        for ([_]bool{ true, false }) |down| try mouse(&x.s, x.window, p[0], p[1], down);
        try expectEqual([2]u32{ 2, 1 }, reasons);
        // Moving away is no click.
        try single(&x.s, x.window, p[0], p[1], .{});
        try mouse(&x.s, x.window, p[0], p[1], true);
        try moveTo(&x.s, x.window, 500, 300);
        try mouse(&x.s, x.window, 500, 300, false);
        try expectEqual([2]u32{ 2, 1 }, reasons);
        const on: flitz.event.Key, const back: flitz.event.Key = if (rtl) .{ .left, .right } else .{ .right, .left };
        const Step = struct { flitz.event.Key, usize, usize };
        for ([_]Step{ .{ on, 4, 2 }, .{ .down, 4, 3 }, .{ .down, 4, 4 }, .{ .down, 4, 4 }, .{ .end, 9, 4 }, .{ on, 9, 4 }, .{ .home, 0, 4 }, .{ back, 0, 4 }, .{ .up, 0, 3 } }) |step| {
            try hold(&x.s, x.window, step[0], .{});
            try expectEqual(Cell{ .column = step[1], .row = step[2] }, h.selected);
        }
        try expectEqual([2]u32{ 8, 1 }, reasons);
        for ([_]flitz.event.Key{ .right, .down, .left, .up }) |key| {
            h.select(null);
            try hold(&x.s, x.window, key, .{});
            try expectEqual(Cell{ .column = 0, .row = 0 }, h.selected);
        }
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(1, reasons[1]);
        h.group.widget.when.enter_key = true;
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(2, reasons[1]);
        // The frame is around it.
        try app.check();
        const r = h.placeOf(.{ .column = 0, .row = 0 });
        try expectEqual(flitz.Color.windows_blue.pixel(), x.pixel(.{ 20 + r.x, 30 + r.centerY() }));
        // The hint has everything, and nothing in it is a command.
        flitz.Tooltip.delay = 0;
        defer flitz.Tooltip.delay = 1;
        h.setSource(.{ .context = &x.n, .vtable = &Numbers.named }, 10, 5);
        h.digits = 1;
        try app.check();
        p = x.at(3, 2);
        try moveTo(&x.s, x.window, p[0], p[1]);
        try testing.expectEqualStrings("Row @@2, C3: 23.0", helpers.tipText().?);
        const text = try h.describe(testing.allocator, .{ .column = 1, .row = 0 });
        defer testing.allocator.free(text);
        try testing.expectEqualStrings("Row @0, C1: \u{2013}", text);
        const huge = try h.describe(testing.allocator, .{ .column = 2, .row = 0 });
        defer testing.allocator.free(huge);
        try testing.expectEqualStrings("Row @0, C2: 1000000000000000.0", huge);
        // What does not exist any more is not selected.
        h.select(.{ .column = 9, .row = 1 });
        h.setSource(h.source, 10, 2);
        try expect(h.selected != null);
        h.setSource(h.source, 9, 2);
        try expectEqual(null, h.selected);
        h.select(.{ .column = 1, .row = 1 });
        h.setSource(h.source, 9, 1);
        try expectEqual(null, h.selected);
        // Two clicks beside the cells are for none of them.
        h.setSource(h.source, 2, 2);
        h.square = true;
        h.select(.{ .column = 1, .row = 1 });
        try app.check();
        const beside: i32 = if (rtl) 40 else 400;
        reasons = @splat(0);
        try single(&x.s, x.window, beside, 60, .{});
        for ([_]bool{ true, false }) |down| try mouse(&x.s, x.window, beside, 60, down);
        try expectEqual([2]u32{ 0, 0 }, reasons);
        // Another button does nothing while the first one is down, also not for what is around it.
        p = x.at(0, 0);
        try mouse(&x.s, x.window, p[0], p[1], true);
        app.current.button = .right;
        try expect(h.group.widget.vtable.handle(&h.group.widget, .push));
        try mouse(&x.s, x.window, p[0], p[1], false);
    }
}

test "more cells than there is room for" {
    for ([_]bool{ false, true }) |rtl| {
        var x: HeatTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const h = x.h;
        h.setSource(.{ .context = &x.n, .vtable = &Numbers.plain }, 1000, 1_000_000);
        x.n.asked = 0;
        try app.check();
        try expect(0 < x.n.asked and x.n.asked <= 42 * 22);
        try expectEqual(10_000, h.area.content.w);
        // It begins where one reads first.
        try expectEqual(0, h.cellAt(if (rtl) h.area.view.right() - 1 else 0, 0).?.column);
        // And that is drawn.
        const seen = x.at(8, 3);
        try expectEqual(h.colorOf(38).pixel(), x.pixel(seen));
        const far: Cell = .{ .column = 700, .row = 900_000 };
        h.select(.{ .column = 699, .row = 900_000 });
        try hold(&x.s, x.window, if (rtl) .left else .right, .{});
        try app.check();
        try expectEqual(far, h.selected);
        try expectEqual(h.placeOf(far), h.placeOf(far).intersect(h.area.view));
        const p = x.at(700, 900_000);
        try single(&x.s, x.window, p[0], p[1], .{});
        try expectEqual(far, h.selected);
        const y = h.area.y;
        try wheel(&x.s, x.window, 200, 100, 1);
        try expect(y < h.area.y);
        // Far more than can be counted in pixels.
        h.setSource(h.source, 1000, std.math.maxInt(u32));
        try hold(&x.s, x.window, .end, .{});
        try app.check();
    }
}
