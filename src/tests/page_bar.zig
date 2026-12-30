// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The numbers of pages.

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
const PageBar = flitz.PageBar;

/// Such as "1 .. 4 [5] 6 .. 9".
fn written(buffer: []u8, pages: usize, value: usize, places: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .initBuffer(buffer);
    var before: ?usize = null;
    for (0..@min(pages, places)) |i| {
        if (0 < i) try out.appendSliceBounded(" ");
        switch (PageBar.placeOf(pages, value, places, i)) {
            .page => |p| {
                if (before) |b| try expectEqual(b + 1, p);
                before = p;
                try out.printBounded("{s}{d}", .{ if (p == value) "*" else "", p + 1 });
            },
            .gap => |g| {
                // Nothing is missing, and there is always something in it.
                try expectEqual(before.? + 1, g[0]);
                try expect(g[0] < g[1]);
                before = g[1] - 1;
                try out.appendSliceBounded("..");
            },
            else => return error.Unexpected,
        }
    }
    return out.items;
}

test "which numbers there are" {
    const Case = struct { usize, usize, usize, []const u8 };
    var buffer: [200]u8 = undefined;
    for ([_]Case{
        .{ 7, 3, 7, "1 2 3 *4 5 6 7" },
        .{ 3, 0, 7, "*1 2 3" },
        .{ 20, 0, 7, "*1 2 3 4 5 .. 20" },
        .{ 20, 3, 7, "1 2 3 *4 5 .. 20" },
        .{ 20, 4, 7, "1 .. 4 *5 6 .. 20" },
        .{ 20, 15, 7, "1 .. 15 *16 17 .. 20" },
        .{ 20, 16, 7, "1 .. 16 *17 18 19 20" },
        .{ 20, 19, 7, "1 .. 16 17 18 19 *20" },
        .{ 20, 9, 5, "1 .. *10 .. 20" },
        .{ 20, 9, 3, "9 *10 11" },
        .{ 20, 19, 3, "18 19 *20" },
        .{ 20, 9, 1, "*10" },
    }) |c| try testing.expectEqualStrings(c[3], try written(&buffer, c[0], c[1], c[2]));
    // The current one is always there, and the ones beside it if there is room.
    for (1..24) |pages| for (1..12) |places| for (0..pages) |value| {
        const text = try written(&buffer, pages, value, places);
        try expect(std.mem.indexOfScalar(u8, text, '*') != null);
        if (places < 7) continue;
        var found: usize = 0;
        for (0..@min(pages, places)) |i| switch (PageBar.placeOf(pages, value, places, i)) {
            .page => |p| found += @intFromBool(p + 1 == value or p == value + 1),
            else => {},
        };
        try expectEqual(@as(usize, @intFromBool(0 < value)) + @intFromBool(value + 1 < pages), found);
    };
}

test "going to other pages" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(500, 100, "test");
        defer window.destroy();
        const b: *PageBar = try .create(&window.group, .{}, "");
        b.setPages(20);
        try b.widget.fit();
        b.widget.setCallback(shared.countCall, null);
        shared.calls = 0;
        try window.show();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try s.headless.post(window, .focus_in);
        try app.check();
        const each = @divExact(b.widget.rect.w, 9);
        // The place that is clicked, and the page after that.
        for ([_][2]usize{ .{ 0, 0 }, .{ 1, 0 }, .{ 8, 1 }, .{ 5, 4 }, .{ 5, 5 }, .{ 0, 4 }, .{ 6, 12 }, .{ 2, 5 }, .{ 7, 19 }, .{ 8, 19 } }) |step| {
            const x = @as(i32, @intCast(step[0])) * each + @divTrunc(each, 2);
            const at = if (rtl) b.widget.rect.w - 1 - x else x;
            for ([_]bool{ true, false }) |down| try mouse(&s, window, at, 10, down);
            try expectEqual(step[1], b.value);
        }
        try expectEqual(7, shared.calls);
        // Released elsewhere, or ended with the escape key.
        const first = if (rtl) b.widget.rect.w - 1 - each - 5 else each + 5;
        try mouse(&s, window, first, 10, true);
        try moveTo(&s, window, 250, 90);
        try mouse(&s, window, 250, 90, false);
        try mouse(&s, window, first, 10, true);
        try press(&s, window, .escape, "");
        try mouse(&s, window, first, 10, false);
        try expectEqual(19, b.value);

        try expect(b.widget.takeFocus());
        const on: flitz.event.Key, const back: flitz.event.Key = if (rtl) .{ .left, .right } else .{ .right, .left };
        for ([_]struct { flitz.event.Key, usize }{ .{ on, 19 }, .{ back, 18 }, .{ .page_up, 8 }, .{ .page_up, 0 }, .{ back, 0 }, .{ .page_down, 10 }, .{ .end, 19 }, .{ .home, 0 }, .{ on, 1 } }) |step| {
            try hold(&s, window, step[0], .{});
            try expectEqual(step[1], b.value);
        }
        try expectEqual(14, shared.calls);
        // Fewer of them.
        b.setValue(15);
        b.setPages(4);
        try expectEqual(3, b.value);
        b.setPages(0);
        try app.check();
        try hold(&s, window, on, .{});
        try expectEqual(0, b.value);
        try expectEqual(14, shared.calls);
    }
}
