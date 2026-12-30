// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Calendars, and fields for dates and times.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const day = helpers.day;
const hold = helpers.hold;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const timeOf = helpers.timeOf;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const layout = flitz.layout;
const fixed = layout.fixed;
const expectText = std.testing.expectEqualStrings;
const PeriodStep = union(enum) { down: [2]i32, move: [2]i32, up: [2]i32, click: [2]i32, key: flitz.event.Key, shift: flitz.event.Key, outside };

/// The middle of a cell. The rows begin with that of the title, and the columns at the left.
fn calendarCell(k: *const flitz.Calendar, column: i32, row: i32) [2]i32 {
    const w = &k.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const columns: i32 = if (k.shows_weeks) 8 else 7;
    return .{ w.rect.x + r.x + @divTrunc(r.w * (2 * column + 1), 2 * columns), w.rect.y + r.y + @divTrunc(r.h * (2 * row + 1), 16) };
}

test "dropping something on a day of a calendar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const field: *flitz.Input = try .create(&window.group, .{}, "");
    try field.setText("word");
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.widget.setCallback(countCall, null);
    k.setDate(day(2026, 12, 24));
    try window.group.setLayout(flitz.layout.column(&.{ fixed(field), fixed(k) }), .{});
    const delay = flitz.Calendar.turn_delay;
    defer flitz.Calendar.turn_delay = delay;
    flitz.Calendar.turn_delay = 0.15;
    const Place = struct {
        last: ?flitz.Date = null,
        destroys: bool = false,

        fn accepts(_: ?*anyopaque, _: *flitz.Calendar, d: ?flitz.Date) bool {
            // Not on a Sunday.
            const wanted = d orelse return true;
            return wanted.weekday() != .sunday;
        }
        fn acceptsDays(_: ?*anyopaque, _: *flitz.Calendar, d: ?flitz.Date) bool {
            return d != null;
        }
        fn receive(context: ?*anyopaque, c: *flitz.Calendar, d: flitz.Date) app.Error!void {
            const p: *@This() = @ptrCast(@alignCast(context.?));
            p.last = d;
            expectText("word", app.current.text) catch unreachable;
            if (p.destroys) c.widget.destroy();
        }
        fn wait(c: *const flitz.Calendar, seconds: f64) !bool {
            const old = c.page.month;
            const end = app.now() + @as(i96, @intFromFloat(seconds * std.time.ns_per_s));
            while (app.now() < end) {
                try app.wait(0.02);
                if (c.page.month != old) return true;
            }
            return false;
        }
    };
    var place: Place = .{};
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const from = [2]i32{ field.widget.rect.x + 8, field.widget.rect.centerY() };
    const again = struct {
        fn hold(f: *flitz.Input, x: *Setup, w: *flitz.Window, a: [2]i32, b: [2]i32) !void {
            _ = f.widget.takeFocus();
            f.select(0, 4);
            try holdTo(x, w, a, b);
            try app.check();
        }
    }.hold;
    // Without "receiving" nothing can be dropped.
    const friday = calendarCell(k, 4, 5);
    try again(field, &s, window, from, friday);
    try expectEqual(null, k.landing);
    try mouse(&s, window, friday[0], friday[1], false);
    k.receiving = .{ .context = &place, .accepts = Place.accepts, .receive = Place.receive };
    // The day is marked, but not chosen.
    const r = k.widget.rect;
    const inside = k.widget.style.get(.box).inset(k.widget.flags, .sized(r.w, r.h));
    const cell_width = @divFloor(inside.w, 7);
    const corner = [2]u32{ @intCast(r.x + inside.x + @divTrunc(inside.w - 7 * cell_width, 2) + 4 * cell_width), @intCast(friday[1]) };
    const plain = window.surface.at(corner[0], corner[1]);
    try again(field, &s, window, from, friday);
    try expectEqual(day(2026, 12, 25), k.landing.?);
    try expect(window.surface.at(corner[0], corner[1]) != plain);
    // Also on the day of today, and one of another month. A Sunday, the names of the days and the title take nothing.
    for ([_][2]i32{ .{ 3, 5 }, .{ 0, 2 }, .{ 6, 5 }, .{ 2, 1 }, .{ 3, 0 } }, [_]?flitz.Date{ day(2026, 12, 24), day(2026, 11, 30), null, null, null }) |cell, wanted| {
        const p = calendarCell(k, cell[0], cell[1]);
        try moveTo(&s, window, p[0], p[1]);
        try expectEqual(wanted, k.landing);
    }
    try app.check();
    try expectEqual(plain, window.surface.at(corner[0], corner[1]));
    // Held on an arrow the page turns, but not at once, and then again.
    const next = calendarCell(k, 5, 0);
    try moveTo(&s, window, next[0], next[1]);
    try expectEqual(null, k.landing);
    try expect(!try Place.wait(k, 0.05));
    try expect(try Place.wait(k, 2));
    try expect(!try Place.wait(k, 0.05));
    try expect(try Place.wait(k, 2));
    try expectEqual(2, k.page.month);
    // On another arrow it begins anew, and beside them it stops.
    const back = calendarCell(k, 1, 0);
    try moveTo(&s, window, back[0], back[1]);
    try expect(!try Place.wait(k, 0.05));
    try expect(try Place.wait(k, 2));
    try expectEqual(1, k.page.month);
    // The first of January is a Friday.
    const first = calendarCell(k, 4, 2);
    // It has to be held all the time.
    try moveTo(&s, window, first[0], first[1]);
    flitz.Calendar.turn_delay = 0.5;
    try moveTo(&s, window, back[0], back[1]);
    try expect(!try Place.wait(k, 0.3));
    try moveTo(&s, window, first[0], first[1]);
    try moveTo(&s, window, back[0], back[1]);
    try expect(!try Place.wait(k, 0.3));
    flitz.Calendar.turn_delay = 0.15;
    try moveTo(&s, window, first[0], first[1]);
    try expect(!try Place.wait(k, 0.3));
    try mouse(&s, window, first[0], first[1], false);
    try expectEqual(day(2027, 1, 1), place.last.?);
    try expectEqual(null, k.landing);
    // What is chosen stays that, and there is no callback.
    try expectEqual(day(2026, 12, 24), k.date.?);
    try expectEqual(0, shared.calls);
    // Nothing happens on an arrow, nor after the escape key.
    place.last = null;
    try again(field, &s, window, from, next);
    try mouse(&s, window, next[0], next[1], false);
    try expect(!try Place.wait(k, 0.3));
    try again(field, &s, window, from, next);
    try press(&s, window, .escape, "");
    try expect(!try Place.wait(k, 0.3));
    try mouse(&s, window, next[0], next[1], false);
    try expectEqual(null, place.last);
    // The arrows are only for what can be dropped.
    k.receiving.?.accepts = struct {
        fn never(_: ?*anyopaque, _: *flitz.Calendar, _: ?flitz.Date) bool {
            return false;
        }
    }.never;
    try again(field, &s, window, from, next);
    try expect(!try Place.wait(k, 0.3));
    try moveTo(&s, window, first[0], first[1]);
    try expectEqual(null, k.landing);
    try mouse(&s, window, first[0], first[1], false);
    try expectEqual(null, place.last);
    // Days beyond the limits are not asked for.
    k.receiving.?.accepts = Place.acceptsDays;
    k.limits.maximum = day(2026, 12, 31);
    try again(field, &s, window, from, first);
    try expectEqual(null, k.landing);
    try mouse(&s, window, first[0], first[1], false);
    k.limits = .{};
    // It may go away then.
    place.destroys = true;
    try again(field, &s, window, from, first);
    try mouse(&s, window, first[0], first[1], false);
    try expectEqual(day(2027, 1, 1), place.last.?);
}

test "choosing a day in a calendar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.widget.setCallback(countCall, null);
    k.setDate(day(2026, 12, 24));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // The first of December is a Tuesday, so the 24th is in the fourth week.
    const ink = flitz.Calendar.default_style.get(.selection_color).pixel();
    const at = calendarCell(k, 3, 5);
    try expectEqual(ink, window.surface.at(@intCast(at[0] - 9), @intCast(at[1] - 5)));
    const next = calendarCell(k, 4, 5);
    try expect(ink != window.surface.at(@intCast(next[0] - 9), @intCast(next[1] - 5)));
    try s.headless.click(window, next[0], next[1]);
    try app.check();
    try expectEqual(day(2026, 12, 25), k.date.?);
    try expectEqual(1, shared.calls);
    // Dragging tells at the end. The page only changes then, too.
    const january = calendarCell(k, 5, 6);
    try holdTo(&s, window, next, january);
    try expectEqual(day(2027, 1, 2), k.date.?);
    try expectEqual(12, k.page.month);
    try expectEqual(1, shared.calls);
    try mouse(&s, window, january[0], january[1], false);
    try expectEqual(2, shared.calls);
    try expectEqual(1, k.page.month);
    try expectEqual(2027, k.page.year);

    // The arrows, the title and the wheel turn the pages, and choose nothing.
    for ([_]i32{ 0, 1, 5, 6, 6, 3 }, [_]flitz.Date{ day(2026, 1, 1), day(2025, 12, 1), day(2026, 1, 1), day(2027, 1, 1), day(2028, 1, 1), day(2026, 12, 1) }) |column, page| {
        const p = calendarCell(k, column, 0);
        try holdTo(&s, window, p, at);
        try mouse(&s, window, at[0], at[1], false);
        try expectEqual(page.year, k.page.year);
        try expectEqual(page.month, k.page.month);
    }
    try wheel(&s, window, at[0], at[1], 1);
    try expectEqual(1, k.page.month);
    try wheel(&s, window, at[0], at[1], -1);
    try expectEqual(12, k.page.month);
    try expectEqual(day(2027, 1, 2), k.date.?);
    try expectEqual(2, shared.calls);

    // The keys.
    k.setDate(null);
    for ([_]flitz.event.Key{ .right, .right, .down, .up, .left, .home, .left, .end, .page_down, .page_down, .page_up }, [_][3]i32{
        .{ 2026, 12, 24 }, .{ 2026, 12, 25 }, .{ 2027, 1, 1 },   .{ 2026, 12, 25 }, .{ 2026, 12, 24 }, .{ 2026, 12, 1 },
        .{ 2026, 11, 30 }, .{ 2026, 11, 30 }, .{ 2026, 12, 30 }, .{ 2027, 1, 30 },  .{ 2026, 12, 30 },
    }) |key, wanted| {
        try hold(&s, window, key, .{});
        try expectEqual(day(wanted[0], wanted[1], wanted[2]), k.date.?);
        try expectEqual(k.date.?.month, k.page.month);
    }
    // Not for that which stayed where it was.
    try expectEqual(2 + 10, shared.calls);
    try hold(&s, window, .page_down, .{ .shift = true });
    try expectEqual(day(2027, 12, 30), k.date.?);

    // The ends of time.
    k.setDate(day(9999, 12, 31));
    try app.check();
    for ([_]flitz.event.Key{ .right, .down, .page_down }) |key| try hold(&s, window, key, .{});
    const end = calendarCell(k, 6, 0);
    try s.headless.click(window, end[0], end[1]);
    try app.check();
    try expectEqual(day(9999, 12, 31), k.date.?);
    k.setDate(day(1, 1, 1));
    try app.check();
    for ([_]flitz.event.Key{ .left, .up, .page_up }) |key| try hold(&s, window, key, .{});
    try expectEqual(day(1, 1, 1), k.date.?);
    // Any size works.
    for ([_][2]i32{ .{ 1, 1 }, .{ 9, 40 }, .{ 500, 300 } }) |size| {
        k.widget.resize(.init(0, 0, size[0], size[1]));
        try s.headless.click(window, 5, 5);
        try app.check();
    }
}

fn expectPeriod(k: *const flitz.Calendar, first: flitz.Date, last: flitz.Date) !void {
    const p = k.period() orelse return error.TestUnexpectedResult;
    try expectEqual(first, p.first);
    try expectEqual(last, p.last);
}

test "choosing from one day to another in a calendar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.picks_period = true;
    k.widget.setCallback(countCall, null);
    k.setDate(day(2026, 12, 24));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectPeriod(k, day(2026, 12, 24), day(2026, 12, 24));
    try expectEqual(1, k.period().?.days());
    // The 8th to the 11th, which is a Friday, and the 15th.
    const eighth = calendarCell(k, 1, 3);
    const tenth = calendarCell(k, 3, 3);
    const eleventh = calendarCell(k, 4, 3);
    const fifteenth = calendarCell(k, 1, 4);
    const inkAt = struct {
        fn inkAt(w: *flitz.Window, p: [2]i32) u32 {
            return @bitCast(w.surface.at(@intCast(p[0] - 9), @intCast(p[1] - 5)));
        }
    }.inkAt;
    const plain = inkAt(window, tenth);

    // Dragging, in both directions. It tells at the end.
    try holdTo(&s, window, eighth, eleventh);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try expectEqual(0, shared.calls);
    try mouse(&s, window, eleventh[0], eleventh[1], false);
    try expectEqual(1, shared.calls);
    try expectEqual(4, k.period().?.days());
    try expect(!k.awaits_end);
    const between = inkAt(window, tenth);
    const strong = inkAt(window, eighth);
    try expect(between != plain and between != strong);
    try expectEqual(strong, inkAt(window, eleventh));
    try expectEqual(plain, inkAt(window, fifteenth));
    try holdTo(&s, window, eleventh, eighth);
    try mouse(&s, window, eighth[0], eighth[1], false);
    // The same days, but the other end is the one that moves.
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try expectEqual(day(2026, 12, 8), k.date.?);

    // Two clicks. In between it shows what the second one would do, and the pages can be turned.
    shared.calls = 0;
    try single(&s, window, fifteenth[0], fifteenth[1], .{});
    try app.check();
    try expectPeriod(k, day(2026, 12, 15), day(2026, 12, 15));
    try expect(k.awaits_end);
    try expectEqual(1, shared.calls);
    try moveTo(&s, window, eighth[0], eighth[1]);
    const offered = inkAt(window, tenth);
    try expect(offered != plain and offered != between);
    try expectPeriod(k, day(2026, 12, 15), day(2026, 12, 15));
    try s.headless.post(window, .pointer_leave);
    try app.check();
    try expectEqual(plain, inkAt(window, tenth));
    try wheel(&s, window, tenth[0], tenth[1], 1);
    // The 5th of January.
    const fifth = calendarCell(k, 1, 3);
    try single(&s, window, fifth[0], fifth[1], .{});
    try app.check();
    try expectPeriod(k, day(2026, 12, 15), day(2027, 1, 5));
    try expect(!k.awaits_end);
    try expectEqual(2, shared.calls);
    // The next one begins again, and twice the same day is a period, too.
    for (0..2) |i| {
        try single(&s, window, fifth[0], fifth[1], .{});
        try app.check();
        try expectPeriod(k, day(2027, 1, 5), day(2027, 1, 5));
        try expectEqual(i == 0, k.awaits_end);
        try expectEqual(3, shared.calls);
    }

    // With shift the end moves, also over the one that stays. A click on the end that moved begins anew.
    k.setPeriod(day(2026, 12, 11), day(2026, 12, 15));
    try app.check();
    try single(&s, window, eighth[0], eighth[1], .{ .shift = true });
    try app.check();
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try expect(!k.awaits_end);
    try expectEqual(4, shared.calls);
    try single(&s, window, eighth[0], eighth[1], .{});
    try app.check();
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 8));
    try expectEqual(5, shared.calls);

    // The keys.
    k.setDate(null);
    try expectEqual(null, k.period());
    for ([_]flitz.event.Key{ .right, .down, .left, .page_down, .page_up, .page_down, .right }, [_]flitz.event.Modifiers{
        .{ .shift = true }, .{ .shift = true }, .{ .shift = true }, .{ .shift = true }, .{ .shift = true, .ctrl = true }, .{ .ctrl = true }, .{},
    }, [_][2]flitz.Date{
        .{ day(2026, 12, 24), day(2026, 12, 24) }, .{ day(2026, 12, 24), day(2026, 12, 31) }, .{ day(2026, 12, 24), day(2026, 12, 30) },
        .{ day(2026, 12, 24), day(2027, 1, 30) },  .{ day(2026, 1, 30), day(2026, 12, 24) },  .{ day(2027, 1, 30), day(2027, 1, 30) },
        .{ day(2027, 1, 31), day(2027, 1, 31) },
    }, 0..) |key, modifiers, wanted, i| {
        errdefer std.debug.print("key {d}\n", .{i});
        try hold(&s, window, key, modifiers);
        try expectPeriod(k, wanted[0], wanted[1]);
        try expectEqual(k.date.?.month, k.page.month);
    }

    // The escape key brings back what was there, and the button is then no longer of use.
    for ([_]bool{ false, true }) |at_once| {
        // Not even those that want to know of every click hear of it.
        k.widget.when = .{ .release = true, .changed = at_once, .not_changed = true };
        k.setPeriod(day(2026, 12, 15), day(2026, 12, 11));
        shared.calls = 0;
        try app.check();
        try holdTo(&s, window, eighth, tenth);
        try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 10));
        const told = shared.calls;
        try expectEqual(@as(@TypeOf(shared.calls), if (at_once) 2 else 0), told);
        try hold(&s, window, .escape, .{});
        try expectPeriod(k, day(2026, 12, 11), day(2026, 12, 15));
        try expectEqual(day(2026, 12, 11), k.date.?);
        try expectEqual(@as(@TypeOf(shared.calls), if (at_once) 3 else 0), shared.calls);
        try moveTo(&s, window, eighth[0], eighth[1]);
        try mouse(&s, window, eighth[0], eighth[1], false);
        try expectPeriod(k, day(2026, 12, 11), day(2026, 12, 15));
        try expectEqual(@as(@TypeOf(shared.calls), if (at_once) 3 else 0), shared.calls);
        try expect(!k.awaits_end);
    }
    k.widget.when = .{ .release = true };
    // Also if it had one end only.
    try single(&s, window, eighth[0], eighth[1], .{});
    try app.check();
    try holdTo(&s, window, tenth, eleventh);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try hold(&s, window, .escape, .{});
    try mouse(&s, window, eleventh[0], eleventh[1], false);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 8));
    try expect(k.awaits_end);

    // From right to left. The 8th is the second one from the right.
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    k.setDate(null);
    try app.check();
    try holdTo(&s, window, calendarCell(k, 5, 3), calendarCell(k, 2, 3));
    const at = calendarCell(k, 2, 3);
    try mouse(&s, window, at[0], at[1], false);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try hold(&s, window, .left, .{ .shift = true });
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 12));

    // Without periods it is as ever, whatever was there before. The escape key works there, too.
    k.picks_period = false;
    try expectPeriod(k, day(2026, 12, 12), day(2026, 12, 12));
    try holdTo(&s, window, calendarCell(k, 5, 3), at);
    try expectEqual(day(2026, 12, 11), k.date.?);
    try hold(&s, window, .escape, .{});
    try expectEqual(day(2026, 12, 12), k.date.?);
    try mouse(&s, window, at[0], at[1], false);
    try expectEqual(day(2026, 12, 12), k.date.?);
    try expect(!k.awaits_end);
}

test "a period over days that cannot be chosen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.picks_period = true;
    const Own = struct {
        fn isWorkday(_: ?*anyopaque, d: flitz.Date) bool {
            return d.weekday() != .saturday and d.weekday() != .sunday;
        }
    };
    k.limits = .{ .minimum = day(2026, 12, 3), .accepts = Own.isWorkday };
    k.showMonth(day(2026, 12, 1));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // It does not begin on a Saturday, nor before the first day.
    const eighth = calendarCell(k, 1, 3);
    for ([_][2]i32{ calendarCell(k, 5, 3), calendarCell(k, 1, 2) }) |p| {
        try holdTo(&s, window, p, eighth);
        try mouse(&s, window, eighth[0], eighth[1], false);
        try expectEqual(null, k.period());
    }
    const saturday = calendarCell(k, 5, 3);
    const friday = calendarCell(k, 4, 3);
    const tuesday = calendarCell(k, 1, 4);
    for ([_]bool{ true, false }) |crosses| {
        k.crosses = crosses;
        k.setDate(null);
        // It cannot end there either, but it goes on behind that.
        try holdTo(&s, window, eighth, friday);
        try moveTo(&s, window, saturday[0], saturday[1]);
        try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
        try moveTo(&s, window, tuesday[0], tuesday[1]);
        try mouse(&s, window, tuesday[0], tuesday[1], false);
        try expectPeriod(k, day(2026, 12, 8), day(2026, 12, @as(i32, if (crosses) 15 else 11)));
        // Backwards with two clicks.
        for ([_][2]i32{ tuesday, eighth }) |p| {
            try single(&s, window, p[0], p[1], .{});
            try app.check();
        }
        try expectPeriod(k, day(2026, 12, @as(i32, if (crosses) 8 else 14)), day(2026, 12, 15));
        k.setDate(day(2026, 12, 11));
        try hold(&s, window, .right, .{ .shift = true });
        try expectPeriod(k, day(2026, 12, 11), day(2026, 12, @as(i32, if (crosses) 14 else 11)));
        // Without shift it is one day again, which can be anywhere.
        try hold(&s, window, .right, .{});
        try expectPeriod(k, day(2026, 12, @as(i32, if (crosses) 15 else 14)), day(2026, 12, @as(i32, if (crosses) 15 else 14)));
    }
}

test "days that cannot be chosen, and other weeks" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    const Own = struct {
        fn isWorkday(_: ?*anyopaque, d: flitz.Date) bool {
            return d.weekday() != .saturday and d.weekday() != .sunday;
        }
        fn none(_: ?*anyopaque, _: flitz.Date) bool {
            return false;
        }
    };
    k.limits = .{ .minimum = day(2026, 12, 3), .maximum = day(2027, 1, 20), .accepts = Own.isWorkday };
    k.setDate(day(2026, 12, 18));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = k.widget.takeFocus();
    // Over the weekend, and to the ends.
    for ([_]flitz.event.Key{ .right, .left, .end, .home, .left, .up, .page_up, .page_down, .page_down, .page_down, .right, .down }, [_][3]i32{
        .{ 2026, 12, 21 }, .{ 2026, 12, 18 }, .{ 2026, 12, 31 }, .{ 2026, 12, 3 }, .{ 2026, 12, 3 }, .{ 2026, 12, 3 },
        .{ 2026, 12, 3 },  .{ 2027, 1, 4 },   .{ 2027, 1, 20 },  .{ 2027, 1, 20 }, .{ 2027, 1, 20 }, .{ 2027, 1, 20 },
    }, 0..) |key, wanted, i| {
        errdefer std.debug.print("key {d}\n", .{i});
        try hold(&s, window, key, .{});
        try expectEqual(day(wanted[0], wanted[1], wanted[2]), k.date.?);
    }
    // A Saturday, and a day after the last one.
    for ([_][2]i32{ .{ 5, 3 }, .{ 3, 5 } }) |cell| {
        const p = calendarCell(k, cell[0], cell[1]);
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expectEqual(day(2027, 1, 20), k.date.?);
    }
    // From outside of the limits any key goes to where they end.
    for ([_]flitz.event.Key{ .right, .left, .page_down }) |key| {
        k.setDate(day(2027, 3, 1));
        try hold(&s, window, key, .{});
        try expectEqual(day(2027, 1, 20), k.date.?);
    }
    k.limits = .{ .accepts = Own.none };
    k.setDate(null);
    for ([_]flitz.event.Key{ .right, .page_up }) |key| try hold(&s, window, key, .{});
    try expectEqual(null, k.date);

    // Weeks from Sunday, with their numbers at the side, and from right to left.
    k.limits = .{};
    flitz.Calendar.first_day = .sunday;
    defer flitz.Calendar.first_day = .monday;
    k.shows_weeks = true;
    k.setDate(day(2026, 12, 24));
    window.group.widget.relayout();
    k.widget.redraw();
    try app.check();
    var p = calendarCell(k, 1, 2);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(day(2026, 11, 29), k.date.?);
    p = calendarCell(k, 0, 2);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(day(2026, 11, 29), k.date.?);
    k.setDate(day(2026, 12, 24));
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    p = calendarCell(k, 6, 2);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(day(2026, 11, 29), k.date.?);
    try hold(&s, window, .left, .{});
    try expectEqual(day(2026, 11, 30), k.date.?);
    p = calendarCell(k, 7, 0);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(2025, k.page.year);
}

var asked_below: struct { s: *Setup, window: *flitz.Window, moves: bool } = undefined;
fn answerBelowMouse(_: ?*anyopaque) void {
    const a = asked_below;
    const popup = app.windows.items[0].widget().rect;
    const own = a.window.widget().rect;
    var at: flitz.platform.Incoming.Pointer = .{ .x = app.current.x_root - popup.x, .y = app.current.y_root - popup.y };
    std.debug.assert(popup.contains(own.x + 100, own.y + 120));
    if (a.moves) at.x += 1;
    a.s.headless.post(app.windows.items[0], .{ .pointer_move = at }) catch unreachable;
    a.s.headless.post(a.window, .{ .key = .{ .key = .enter, .down = true } }) catch unreachable;
}

test "a calendar that opens below the mouse" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(20, 10, 80, 25), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try moveTo(&s, window, 100, 120);
    // Only a mouse that moves chooses another day.
    for ([_]bool{ false, true }) |moves| {
        asked_below = .{ .s = &s, .window = window, .moves = moves };
        try app.addTimeout(0, .{ .function = answerBelowMouse });
        const got = try flitz.Calendar.ask(&b.widget, .sized(80, 25), day(2026, 12, 31), .{});
        try expectEqual(!moves, got.?.eql(day(2026, 12, 31)));
    }
    // The enter key does not take one that cannot be chosen.
    asked_below = .{ .s = &s, .window = window, .moves = false };
    try app.addTimeout(0, .{ .function = answerBelowMouse });
    try expectEqual(null, try flitz.Calendar.ask(&b.widget, .sized(80, 25), day(2026, 12, 31), .{ .maximum = day(2026, 12, 30) }));
}

var date_asked: struct {
    s: *Setup,
    window: *flitz.Window,
    input: *flitz.DateInput,
    how: enum { click, hold, turn, escape, keys, outside, close, gone, refused },
    seen: bool,
} = undefined;

fn answerDate(_: ?*anyopaque) void {
    const a = &date_asked;
    const popup = app.windows.items[0];
    a.seen = popup.kind == .popup and a.s.headless.grabbed;
    const k: *flitz.Calendar = @alignCast(@fieldParentPtr("widget", popup.group.children.items[0]));
    const post = struct {
        fn post(w: *flitz.Window, incoming: flitz.platform.Incoming) void {
            date_asked.s.headless.post(w, incoming) catch unreachable;
        }
        fn click(w: *flitz.Window, p: [2]i32) void {
            const at: flitz.platform.Incoming.Pointer = .{ .x = p[0], .y = p[1] };
            post(w, .{ .pointer_move = at });
            for ([_]bool{ true, false }) |down| post(w, .{ .button = .{ .at = at, .button = .left, .down = down, .time_ms = 0 } });
        }
        fn key(which: flitz.event.Key) void {
            post(date_asked.window, .{ .key = .{ .key = which, .down = true } });
        }
    };
    switch (a.how) {
        // After the end of the click that opened it.
        .click => {
            post.post(a.window, .{ .button = .{ .at = .{ .x = 160, .y = 22 }, .button = .left, .down = false, .time_ms = 0 } });
            // Else that would come at the same time.
            app.addTimeout(0.01, .{ .function = struct {
                fn later(_: ?*anyopaque) void {
                    const now = app.windows.items[0];
                    if (now.kind == .popup) post.click(now, calendarCell(@alignCast(@fieldParentPtr("widget", now.group.children.items[0])), 0, 5));
                }
            }.later }) catch unreachable;
        },
        // Over a day while the button that opened it is still down, and released there.
        .hold => {
            const p = calendarCell(k, 0, 5);
            const at: flitz.platform.Incoming.Pointer = .{ .x = p[0], .y = p[1] };
            post.post(popup, .{ .pointer_move = at });
            post.post(popup, .{ .button = .{ .at = at, .button = .left, .down = false, .time_ms = 0 } });
        },
        .turn => {
            post.click(popup, calendarCell(k, 5, 0));
            post.click(popup, calendarCell(k, 3, 1));
            post.click(popup, calendarCell(k, 0, 5));
        },
        .outside => post.click(a.window, .{ -500, -500 }),
        .keys => {
            post.key(.right);
            post.key(.enter);
        },
        .escape => {
            post.key(.right);
            post.key(.escape);
        },
        .refused => {
            post.click(popup, calendarCell(k, 0, 5));
            post.key(.escape);
        },
        .close => a.window.hide(),
        .gone => a.input.group.widget.destroy(),
    }
}

const TimeTest = struct {
    s: Setup,
    window: *flitz.Window,
    t: *flitz.TimeInput,
    other: *flitz.Input,

    fn start(x: *TimeTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 100, "test");
        errdefer x.window.destroy();
        x.t = try .create(&x.window.group, .init(50, 10, 120, 24), "");
        x.t.group.widget.setCallback(countCall, null);
        x.other = try .create(&x.window.group, .init(50, 50, 120, 24), "");
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        shared.calls = 0;
    }

    fn end(x: *TimeTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    /// The middle of a button.
    fn button(x: *TimeTest, up: bool) [2]i32 {
        const w = &x.t.group.widget;
        const p = flitz.ValueInput.places(w);
        const r = if (up) p.up else p.down;
        return .{ w.rect.x + r.x + @divTrunc(r.w, 2), w.rect.y + r.y + @divTrunc(r.h, 2) };
    }

    fn key(x: *TimeTest, k: flitz.event.Key) !void {
        try press(&x.s, x.window, k, "");
    }
};

test "a field for a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    _ = t.input.widget.takeFocus();
    // Each time that there is another one. Letters that are in no time are not taken.
    try typeText(&x.s, x.window, "18:3x0");
    try expectText("18:30", t.input.text());
    try expectEqual(timeOf("18:30"), t.value().?);
    try expectEqual(1, shared.calls);
    try x.key(.backspace);
    try expectEqual(null, t.value());
    try expectEqual(2, shared.calls);
    // Only when the user is done.
    t.group.widget.when = .{ .release = true };
    try typeText(&x.s, x.window, "5");
    try expectEqual(2, shared.calls);
    try expect(x.other.widget.takeFocus());
    try expectEqual(3, shared.calls);
    t.group.widget.when = .{ .changed = true };
    // Out of the limits it is none.
    t.maximum = timeOf("18:34");
    try expectEqual(null, t.value());
    t.maximum = timeOf("18:35");
    try expectEqual(timeOf("18:35"), t.value().?);
    t.minimum = timeOf("18:36");
    try expectEqual(null, t.value());
    t.minimum = null;
    t.maximum = null;

    flitz.Time.format = .hours_12;
    defer flitz.Time.format = .hours_24;
    t.shows_seconds = true;
    try t.setValue(timeOf("18:30:05"));
    try expectText("6:30:05 pm", t.input.text());
    try t.setValue(null);
    try expectText("", t.input.text());
    try expectEqual(3, shared.calls);
}

test "the keys and the wheel in a field for a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const i = t.input;
    // Without the focus the wheel does nothing.
    try expect(x.other.widget.takeFocus());
    try t.setValue(timeOf("09:59"));
    try wheel(&x.s, x.window, 70, 22, -1);
    try expectEqual(timeOf("09:59"), t.value().?);
    _ = i.widget.takeFocus();
    // All of it is selected.
    i.select(5, 0);
    try x.key(.up);
    try expectText("10:00", i.text());
    try expectText("00", i.selected());
    try expectEqual(1, shared.calls);
    try wheel(&x.s, x.window, 70, 22, 1);
    try expectText("09:59", i.text());
    try wheel(&x.s, x.window, 70, 22, -1);
    try expectText("10:00", i.text());
    // The part with the cursor, and it stays that one.
    i.select(1, 1);
    for (0..2) |_| try x.key(.down);
    try expectText("08:00", i.text());
    try expectText("08", i.selected());
    // Typing replaces it.
    try typeText(&x.s, x.window, "23");
    try expectText("23:00", i.text());
    // Around midnight.
    try x.key(.up);
    try expectText("00:00", i.text());
    try x.key(.down);
    try expectText("23:00", i.text());
    t.shows_seconds = true;
    try t.setValue(timeOf("23:59:59"));
    i.select(6, 6);
    try x.key(.up);
    try expectText("00:00:00", i.text());
    try expectText("00", i.selected());
    try expectEqual(8, i.cursor);
    t.shows_seconds = false;
    // Four digits have the same parts.
    for ([_]usize{ 1, 4 }, [_][]const u8{ "10:30", "09:31" }) |at, wanted| {
        try i.setText("0930");
        i.select(at, at);
        try x.key(.up);
        try expectText(wanted, i.text());
    }

    // Parts that are typed but not shown.
    for ([_][]const u8{ "09:30:15", "9:30 am" }, [_]usize{ 6, 5 }) |typed, at| for ([_]usize{ at, typed.len }) |cursor| {
        try i.setText(typed);
        i.select(cursor, cursor);
        try x.key(.up);
        try expectText("09:31", i.text());
    };

    flitz.Time.format = .hours_12;
    defer flitz.Time.format = .hours_24;
    // At the end the cursor says nothing.
    try t.setValue(timeOf("11:29"));
    try x.key(.up);
    try expectText("11:30 am", i.text());
    try expectText("30", i.selected());
    i.select(6, 6);
    try x.key(.up);
    try expectText("11:30 pm", i.text());
    try expectText("pm", i.selected());
    // The other half is not allowed.
    t.maximum = timeOf("23:45");
    t.minimum = timeOf("12:00");
    try x.key(.down);
    try expectText("11:30 pm", i.text());

    i.read_only = true;
    shared.calls = 0;
    i.select(0, 0);
    try x.key(.down);
    try expectText("11:30 pm", i.text());
    try expectEqual(0, shared.calls);
}

test "when a field for a time calls back" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const w = &t.group.widget;
    _ = t.input.widget.takeFocus();
    // The keys and the wheel are done at once, and also tell about what was typed.
    w.when = .{ .release = true };
    try typeText(&x.s, x.window, "09:30");
    try expectEqual(0, shared.calls);
    try x.key(.up);
    try expectEqual(1, shared.calls);
    try wheel(&x.s, x.window, 70, 22, -1);
    try expectEqual(2, shared.calls);
    try expect(x.other.widget.takeFocus());
    try expectEqual(2, shared.calls);
    // Only with the enter key, and once.
    w.when = .{ .enter_key = true };
    _ = t.input.widget.takeFocus();
    try x.key(.up);
    try expectEqual(2, shared.calls);
    for (0..2) |_| {
        try x.key(.enter);
        try expectEqual(3, shared.calls);
        try expectText("09:33", t.input.selected());
    }
    // The shortcut of the label selects it.
    w.label = "&At:";
    try expect(x.other.widget.takeFocus());
    t.input.select(0, 0);
    try hold(&x.s, x.window, .char('a'), .{ .alt = true });
    try expect(t.input.widget.isFocused());
    try expectText("09:33", t.input.selected());
}

test "steps of some minutes, and limits of a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const i = t.input;
    _ = i.widget.takeFocus();
    t.minutes = 15;
    // To the next multiple, and from the last one to midnight.
    for ([_][3][]const u8{
        .{ "09:07", "09:15", "09:00" }, .{ "09:15", "09:30", "09:00" },
        .{ "23:50", "00:00", "23:45" }, .{ "00:00", "00:15", "23:45" },
        .{ "00:05", "00:15", "00:00" },
    }) |v| for ([_]flitz.event.Key{ .up, .down }, v[1..]) |k, wanted| {
        errdefer std.debug.print("{s} {any}\n", .{ v[0], k });
        try t.setValue(timeOf(v[0]));
        try x.key(k);
        try expectText(wanted, i.text());
    };
    // These begin again at midnight.
    t.minutes = 50;
    try t.setValue(timeOf("23:20"));
    try x.key(.up);
    try expectText("00:00", i.text());
    try x.key(.down);
    try expectText("23:20", i.text());
    t.minutes = 15;
    // It stops at the limits, and does not call back there.
    t.minimum = timeOf("08:10");
    t.maximum = timeOf("17:50");
    for ([_][3][]const u8{
        .{ "17:40", "17:45", "17:30" }, .{ "17:45", "17:50", "17:30" }, .{ "08:15", "08:30", "08:10" },
        .{ "23:55", "17:50", "17:50" }, .{ "00:00", "08:10", "08:10" },
    }) |v| for ([_]flitz.event.Key{ .up, .down }, v[1..]) |k, wanted| {
        errdefer std.debug.print("{s} {any}\n", .{ v[0], k });
        try t.setValue(timeOf(v[0]));
        try x.key(k);
        try expectText(wanted, i.text());
        shared.calls = 0;
        if (std.mem.eql(u8, wanted, "17:50") and k == .up) {
            try x.key(k);
            try expectEqual(0, shared.calls);
        }
    };
    // With one limit it does not go around midnight either.
    t.minimum = null;
    t.maximum = timeOf("23:50");
    try t.setValue(timeOf("00:00"));
    try x.key(.down);
    try expectText("00:00", i.text());
    t.maximum = null;
    // An empty one begins with now.
    try t.setValue(null);
    try x.key(.down);
    try expectEqual(0, t.value().?.minute % 15);
}

test "the buttons of a field for a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const w = &t.group.widget;
    try t.setValue(timeOf("09:30"));
    const up = x.button(true);
    const down = x.button(false);
    try mouse(&x.s, x.window, up[0], up[1], true);
    try expectText("09:31", t.input.text());
    // It goes on while it is held.
    for (0..3) |_| _ = w.handle(.timeout);
    try expectText("09:34", t.input.text());
    try expectEqual(4, shared.calls);
    // To the other one, and to none.
    try moveTo(&x.s, x.window, down[0], down[1]);
    try expectText("09:33", t.input.text());
    try moveTo(&x.s, x.window, 5, 90);
    _ = w.handle(.timeout);
    try expectText("09:33", t.input.text());
    try mouse(&x.s, x.window, 5, 90, false);
    try expectEqual(5, shared.calls);

    // Once at the end, and not if it is the same again.
    w.when = .{ .release = true };
    shared.calls = 0;
    try mouse(&x.s, x.window, up[0], up[1], true);
    _ = w.handle(.timeout);
    try expectEqual(0, shared.calls);
    try mouse(&x.s, x.window, up[0], up[1], false);
    try expectText("09:35", t.input.text());
    try expectEqual(1, shared.calls);
    try mouse(&x.s, x.window, up[0], up[1], true);
    try moveTo(&x.s, x.window, down[0], down[1]);
    try mouse(&x.s, x.window, down[0], down[1], false);
    try expectText("09:35", t.input.text());
    try expectEqual(1, shared.calls);
}

test "a field for a date" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const d: *flitz.DateInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    d.group.widget.setCallback(countCall, null);
    const other: *flitz.Input = try .create(&window.group, .init(50, 50, 120, 24), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = d.input.widget.takeFocus();
    shared.calls = 0;
    // Each time that there is another one.
    for ("2026-12-x24") |c| try press(&s, window, @fromBackingInt(@as(u32, c)), &.{c});
    try expectText("2026-12-24", d.input.text());
    try expectEqual(day(2026, 12, 24), d.value().?);
    try expectEqual(2, shared.calls);
    try press(&s, window, .backspace, "");
    try press(&s, window, .backspace, "");
    try expectEqual(null, d.value());
    try expectEqual(4, shared.calls);
    // Only when the user is done.
    d.group.widget.when = .{ .release = true };
    for ("24") |c| try press(&s, window, @fromBackingInt(@as(u32, c)), &.{c});
    try expectEqual(4, shared.calls);
    try expect(other.widget.takeFocus());
    try expectEqual(5, shared.calls);
    d.group.widget.when = .{ .changed = true };
    // Out of the limits it is none.
    d.limits.maximum = day(2026, 12, 23);
    try expectEqual(null, d.value());
    d.limits = .{};
    flitz.Date.format = .day_first;
    defer flitz.Date.format = .iso;
    try d.setValue(day(2026, 12, 24));
    try expectText("24.12.2026", d.input.text());
    try expectEqual(5, shared.calls);
    try d.setValue(null);
    try expectText("", d.input.text());

    inline for (.{ .click, .hold, .turn, .keys, .escape, .outside, .refused, .close, .gone }) |how| {
        errdefer std.debug.print("{s}\n", .{@tagName(how)});
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        // The first day of its week is the 21st, and with the next month the 18th of January.
        try d.setValue(day(2026, 12, 24));
        d.limits = if (how == .refused) .{ .minimum = day(2026, 12, 22) } else .{};
        date_asked = .{ .s = &s, .window = window, .input = d, .how = how, .seen = false };
        shared.calls = 0;
        try app.addTimeout(0, .{ .function = answerDate });
        if (how == .keys) {
            _ = d.input.widget.takeFocus();
            try press(&s, window, .down, "");
        } else {
            app.current.is_click = false;
            try mouse(&s, window, 160, 22, true);
            if (how != .hold and how != .gone and how != .click) try mouse(&s, window, 160, 22, false);
        }
        try expect(date_asked.seen);
        try expect(!s.headless.grabbed);
        try expectEqual(null, app.modal());
        if (how == .gone) break;
        const wanted = switch (@as(@TypeOf(date_asked.how), how)) {
            .click, .hold => day(2026, 12, 21),
            .turn => day(2027, 1, 18),
            .keys => day(2026, 12, 25),
            else => day(2026, 12, 24),
        };
        try expectEqual(wanted, d.value().?);
        try expectEqual(@as(u32, if (wanted.eql(day(2026, 12, 24))) 0 else 1), shared.calls);
        try expectEqual(@as(usize, if (how == .close) 0 else 1), app.windows.items.len);
    }
    try app.check();
}

var period_asked: struct { s: *Setup, window: *flitz.Window, steps: []const PeriodStep, late: bool } = undefined;

/// All cells are those of the calendar that opened.
fn answerPeriod(_: ?*anyopaque) void {
    const a = &period_asked;
    const popup = app.windows.items[0];
    std.debug.assert(popup.kind == .popup);
    const k: *flitz.Calendar = @alignCast(@fieldParentPtr("widget", popup.group.children.items[0]));
    for (a.steps) |step| {
        const cell = switch (step) {
            .down, .move, .up, .click => |c| calendarCell(k, c[0], c[1]),
            .outside => [2]i32{ -500, -500 },
            .key, .shift => |key| {
                a.s.headless.post(a.window, .{ .key = .{ .key = key, .down = true, .modifiers = .{ .shift = step == .shift } } }) catch unreachable;
                continue;
            },
        };
        const at: flitz.platform.Incoming.Pointer = .{ .x = cell[0], .y = cell[1] };
        a.s.headless.post(popup, .{ .pointer_move = at }) catch unreachable;
        for ([_]bool{ true, false }) |down| {
            if (step == .move or (step == .down and !down) or (step == .up and down)) continue;
            a.s.headless.post(popup, .{ .button = .{ .at = at, .button = .left, .down = down, .time_ms = 0 } }) catch unreachable;
        }
    }
    // It should be closed by then.
    app.addTimeout(0.2, .{ .function = giveUp }) catch unreachable;
}

fn giveUp(_: ?*anyopaque) void {
    period_asked.late = true;
    app.exitModal();
}

test "a field for a period" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const d: *flitz.DateInput = try .createPeriod(&window.group, .init(50, 10, 200, 24), "");
    d.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = d.input.widget.takeFocus();
    shared.calls = 0;
    // One date is a period, too. Then there is none until the second one is complete.
    try typeText(&s, window, "2026-12-24");
    try expectEqual(1, d.period().?.days());
    // Also with the first digit of the day.
    try expectEqual(2, shared.calls);
    try typeText(&s, window, " - 2027-01-");
    try expectEqual(null, d.period());
    try expectEqual(3, shared.calls);
    try typeText(&s, window, "03");
    try expectEqual(flitz.Date.Period.init(day(2026, 12, 24), day(2027, 1, 3)), d.period().?);
    try expectEqual(day(2026, 12, 24), d.value().?);
    shared.calls = 0;
    // The ends are Thursday and Sunday.
    const Own = struct {
        fn isWorkday(_: ?*anyopaque, date: flitz.Date) bool {
            return date.weekday() != .saturday and date.weekday() != .sunday;
        }
    };
    d.limits.accepts = Own.isWorkday;
    try expectEqual(null, d.period());
    try d.setPeriod(.init(day(2027, 1, 4), day(2026, 12, 24)));
    try expectText("2026-12-24 - 2027-01-04", d.input.text());
    try expectEqual(12, d.period().?.days());
    d.crosses = false;
    try expectEqual(null, d.period());
    d.crosses = true;
    d.limits = .{ .maximum = day(2027, 1, 3) };
    try expectEqual(null, d.period());
    d.limits = .{ .minimum = day(2026, 12, 25) };
    try expectEqual(null, d.period());
    d.limits = .{};
    try d.setValue(day(2026, 12, 24));
    try expectText("2026-12-24", d.input.text());
    try d.setPeriod(null);
    try expectText("", d.input.text());
    try expectEqual(0, shared.calls);
    // Room for the longest one.
    try d.setPeriod(.init(day(2026, 12, 24), day(2027, 1, 4)));
    const size = try d.group.widget.measure();
    d.group.widget.resize(.init(10, 10, size.w, size.h));
    try app.check();
    const text = try flitz.label.measureWith(d.input.widget.style.get(.text_font), d.input.widget.style.get(.text_size), d.input.text(), 0, .{ .raw_label = true });
    try expect(text.w < d.input.widget.rect.w);
    d.group.widget.resize(.init(50, 10, 200, 24));

    // In December 2026 the row 3 begins with the 7th, and in January the row 2 with the 28th.
    const old: flitz.Date.Period = .init(day(2026, 12, 15), day(2026, 12, 17));
    const Case = struct { []const PeriodStep, ?flitz.Date.Period };
    const cases = [_]Case{
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 4, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        .{ &.{ .{ .click = .{ 4, 3 } }, .{ .click = .{ 1, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 1, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 8)) },
        .{ &.{ .{ .down = .{ 1, 3 } }, .{ .move = .{ 2, 3 } }, .{ .up = .{ 4, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        // The month, a day of the week and the edge choose nothing.
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 5, 0 } }, .{ .click = .{ 2, 1 } }, .{ .click = .{ 1, 3 } } }, .init(day(2026, 12, 8), day(2027, 1, 5)) },
        .{ &.{ .{ .shift = .right }, .{ .shift = .down }, .{ .key = .enter } }, .init(day(2026, 12, 15), day(2026, 12, 25)) },
        .{ &.{ .{ .key = .right }, .{ .key = .enter } }, .init(day(2026, 12, 18), day(2026, 12, 18)) },
        // The escape key only ends the dragging, and what was clicked before that still counts.
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .down = .{ 2, 3 } }, .{ .move = .{ 3, 3 } }, .{ .key = .escape }, .{ .up = .{ 3, 3 } }, .{ .click = .{ 4, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        .{ &.{.{ .key = .escape }}, null },
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .key = .escape } }, null },
        .{ &.{ .{ .click = .{ 1, 3 } }, .outside }, null },
    };
    for (cases, 0..) |case, i| {
        errdefer std.debug.print("case {d}\n", .{i});
        try d.setPeriod(old);
        shared.calls = 0;
        period_asked = .{ .s = &s, .window = window, .steps = case[0], .late = false };
        try app.addTimeout(0, .{ .function = answerPeriod });
        try press(&s, window, .down, "");
        app.removeTimeout(.{ .function = giveUp });
        try expect(!period_asked.late and !s.headless.grabbed);
        try expectEqual(case[1] orelse old, d.period().?);
        try expectEqual(@as(@TypeOf(shared.calls), if (case[1] == null) 0 else 1), shared.calls);
        try app.check();
    }
    // The enter key does not take one that is not allowed.
    d.crosses = false;
    d.limits.accepts = Own.isWorkday;
    // It would be written in another way.
    try d.input.setText("2026-12-11 2026-12-14");
    try expectEqual(null, d.period());
    period_asked = .{ .s = &s, .window = window, .steps = &.{.{ .key = .enter }}, .late = false };
    try app.addTimeout(0, .{ .function = answerPeriod });
    try press(&s, window, .down, "");
    app.removeTimeout(.{ .function = giveUp });
    try expectText("2026-12-11 2026-12-14", d.input.text());
    try expect(!period_asked.late);
    // It stops before the weekend.
    period_asked.steps = &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 1, 4 } } };
    try app.addTimeout(0, .{ .function = answerPeriod });
    try press(&s, window, .down, "");
    app.removeTimeout(.{ .function = giveUp });
    try expectText("2026-12-08 - 2026-12-11", d.input.text());
    d.limits = .{};

    // With the button that opened it still down, letting it go over a day makes that the first one.
    try d.setPeriod(old);
    period_asked = .{ .s = &s, .window = window, .steps = &.{ .{ .move = .{ 0, 3 } }, .{ .up = .{ 1, 3 } }, .{ .click = .{ 4, 3 } } }, .late = false };
    try app.addTimeout(0, .{ .function = answerPeriod });
    app.current.is_click = false;
    try mouse(&s, window, 240, 22, true);
    app.removeTimeout(.{ .function = giveUp });
    try expect(!period_asked.late);
    try expectText("2026-12-08 - 2026-12-11", d.input.text());
}

test "a date field that can be empty tells that, too" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 60, "test");
    defer window.destroy();
    const d: *flitz.DateInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    var calls: usize = 0;
    d.group.widget.when = .{ .changed = true };
    d.group.widget.setCallback(struct {
        fn count(_: *flitz.Widget, data: ?*anyopaque) void {
            @as(*usize, @ptrCast(@alignCast(data.?))).* += 1;
        }
    }.count, &calls);
    // An empty one and half of a date are both no value.
    for ([_]bool{ false, true }) |allows_none| {
        d.allows_none = allows_none;
        try d.setValue(null);
        calls = 0;
        for ([_][]const u8{ "2026-", "2026-12-", " ", "2026-12-24", "" }, [_]usize{ 1, 1, 2, 3, 4 }, [_]usize{ 0, 0, 0, 1, 2 }) |text, with, without| {
            d.input.select(0, d.input.text().len);
            try d.input.insert(text);
            try expectEqual(if (allows_none) with else without, calls);
            try expectEqual(std.mem.trim(u8, text, " ").len == 0, d.isEmpty());
        }
    }
}
