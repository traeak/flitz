// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! On which days something happens again: every other week, on the last Friday of a month, and so on. The first day is not in
//! here, as it is that of whatever happens.

const std = @import("std");
const flitz = @import("flitz");
const Date = flitz.Date;
const Repeat = @This();

pub const Every = enum { day, week, month, year };
pub const Weekdays = std.EnumSet(Date.Weekday);

every: Every,
/// 2 is for every other week, and so on.
interval: u16 = 1,
/// For weeks. If there are none it is that of the first day. Else the first day only counts if it is one of these.
weekdays: Weekdays = .empty,
/// For weeks. This only matters if the interval is not 1 and there are several days.
week_start: Date.Weekday = .monday,
/// For months and years: on the same day of the week, such as the second Tuesday. The fifth one is the last one, which there is
/// in every month. Else it is on the same day of the month, and months that have no such day are left out.
by_weekday: bool = false,
/// For months and years: on the last day of the month, or with "by_weekday" on the last such day of the week. This only matters
/// if the first one is both the fourth and the last, or for months of different lengths.
last: bool = false,
/// The last day on which it can happen.
until: ?Date = null,
/// How often it happens, with the first time.
times: ?u32 = null,
/// Days on which it does not happen, in any order. These still count for "times".
except: []const Date = &.{},

pub const workdays: Weekdays = .initMany(&.{ .monday, .tuesday, .wednesday, .thursday, .friday });

/// The first time that is not before "from". Null if there is none.
pub fn next(r: *const Repeat, first: Date, from: Date) ?Date {
    const interval: i32 = @max(1, r.interval);
    const offset: i32 = @backingInt(r.week_start);
    // Counting has to begin with the first one.
    const near = if (r.times != null or from.before(first)) first else from;
    var n = @divFloor(switch (r.every) {
        .day => near.number() - first.number(),
        .week => @divFloor(near.number() - offset, 7) - @divFloor(first.number() - offset, 7),
        .month => monthOf(near) - monthOf(first),
        .year => @as(i32, near.year) - first.year,
    }, interval);
    var done: u32 = 0;
    while (true) : (n += 1) {
        const by = std.math.mul(i32, n, interval) catch return null;
        var in_period: [7]?Date = @splat(null);
        switch (r.every) {
            .day => in_period[0] = first.addDays(by) orelse return null,
            .week => {
                const start = (std.math.mul(i32, @divFloor(first.number() - offset, 7) + by, 7) catch return null) + offset;
                // The first week of all may begin before there are dates.
                if (first.number() < start and Date.fromNumber(start) == null) return null;
                for (&in_period, 0..) |*d, i| {
                    const weekday = later(r.week_start, @intCast(i));
                    const is_one = if (r.weekdays.count() == 0) weekday == first.weekday() else r.weekdays.contains(weekday);
                    if (is_one) d.* = Date.fromNumber(start + @as(i32, @intCast(i)));
                }
            },
            .month, .year => {
                const month = monthOf(first) + if (r.every == .year) (std.math.mul(i32, by, 12) catch return null) else by;
                if (12 * 10000 <= month) return null;
                in_period[0] = r.inMonth(first, @divFloor(month, 12), @mod(month, 12) + 1);
            },
        }
        for (in_period) |one| {
            const d = one orelse continue;
            if (d.before(first)) continue;
            if (r.until) |last| if (last.before(d)) return null;
            if (r.times) |most| if (most <= done) return null;
            done += 1;
            if (d.before(from)) continue;
            for (r.except) |other| {
                if (other.eql(d)) break;
            } else return d;
        }
    }
}

/// What is left of it.
pub const Rest = struct { first: Date, repeat: Repeat };

/// As if it had begun with the first time that is not before "from". Null if there is none.
pub fn rest(r: Repeat, first: Date, from: Date) ?Rest {
    const start = r.next(first, from) orelse return null;
    var to = r;
    // The fifth one is the last one, but the new first day may be the fourth.
    if (r.by_weekday and 28 < first.day) to.last = true;
    if (r.times) |times| {
        var all = r;
        all.except = &.{};
        // Only counted here, up to the new first one.
        all.times = null;
        var day = first;
        var gone: u32 = 0;
        while (all.next(first, day)) |d| {
            if (!d.before(start)) break;
            gone += 1;
            day = d.addDays(1) orelse break;
        }
        to.times = times - gone;
    }
    return .{ .first = start, .repeat = to };
}

/// If it happens on this day.
pub fn includes(r: *const Repeat, first: Date, day: Date) bool {
    const d = r.next(first, day) orelse return false;
    return d.eql(day);
}

/// For moving the first day by so many days: then the other ones move, too. The days in "except" are the program's, and stay.
pub fn shifted(r: Repeat, days: i32) Repeat {
    var to = r;
    to.weekdays = .empty;
    var it = r.weekdays.iterator();
    while (it.next()) |d| to.weekdays.insert(later(d, days));
    // So that the same days stay in one week.
    if (r.every == .week and 1 < r.interval and 0 < r.weekdays.count()) to.week_start = later(r.week_start, days);
    // At the end of time it is as if there was none.
    if (r.until) |d| to.until = d.addDays(days);
    return to;
}

/// The same for the days in "except", too, and for the first day. If that is not the last one of its month any more, the others are not
/// either. Null at the end of time.
pub fn moved(r: Repeat, arena: std.mem.Allocator, first: Date, days: i32) error{OutOfMemory}!?Rest {
    const to = first.addDays(days) orelse return null;
    var all = r;
    all.except = &.{};
    const was_one = all.includes(first, first);
    all = all.shifted(days);
    if (all.last and was_one and !all.includes(to, to)) all.last = false;
    const except = try arena.dupe(Date, r.except);
    for (except) |*d| d.* = all.insteadOf(r, to, first, d.*) orelse d.addDays(days) orelse d.*;
    if (r.lastUntil(first, r.until)) |d| if (all.insteadOf(r, to, first, d)) |last| {
        // Unless it is the last one then anyway.
        const other = all.lastUntil(to, all.until);
        if (other == null or !other.?.eql(last)) all.until = last;
    };
    all.except = except;
    return .{ .first = to, .repeat = all };
}

/// The day of this one that is in the same month as one of the old rule, or as many months later as the first day is. In another
/// month it can be more or less than so many days away. Null for other rules, and for days that are not in the old one.
fn insteadOf(r: Repeat, old: Repeat, first: Date, old_first: Date, d: Date) ?Date {
    if (r.every != .month and r.every != .year) return null;
    if (!old.endless().includes(old_first, d)) return null;
    const month = monthOf(first) + monthOf(d) - monthOf(old_first);
    return r.inMonth(first, @divFloor(month, 12), @mod(month, 12) + 1);
}

/// Without what ends it or is left out.
fn endless(r: Repeat) Repeat {
    var all = r;
    all.until = null;
    all.times = null;
    all.except = &.{};
    return all;
}

/// The last time that is not after this day, for months and years.
fn lastUntil(r: Repeat, first: Date, until: ?Date) ?Date {
    if (r.every != .month and r.every != .year) return null;
    const end = until orelse return null;
    const all = r.endless();
    var last: ?Date = null;
    var from = first;
    while (all.next(first, from)) |d| {
        if (end.before(d)) break;
        last = d;
        from = d.addDays(1) orelse break;
    }
    return last;
}

fn later(d: Date.Weekday, days: i32) Date.Weekday {
    return @fromBackingInt(@as(u3, @intCast(@mod(@as(i32, @backingInt(d)) + @mod(days, 7), 7))));
}

fn monthOf(d: Date) i32 {
    return @as(i32, d.year) * 12 + d.month - 1;
}

fn inMonth(r: *const Repeat, first: Date, year: i32, month: i32) ?Date {
    if (!r.by_weekday and !r.last) return .init(year, month, first.day);
    const start = Date.init(year, month, 1) orelse return null;
    const length = Date.daysIn(start.year, start.month);
    if (!r.by_weekday) return .init(year, month, length);
    const ahead = @mod(@as(i32, @backingInt(first.weekday())) - @backingInt(start.weekday()), 7);
    const day = 1 + ahead + 7 * if (r.last) 4 else @divFloor(@as(i32, first.day) - 1, 7);
    return .init(year, month, if (length < day) day - 7 else day);
}

fn testDays(r: Repeat, first: Date, wanted: []const [3]i32) !void {
    var from = first;
    for (wanted) |w| {
        const d = r.next(first, from) orelse return error.TestUnexpectedResult;
        try std.testing.expectEqual(Date.init(w[0], w[1], w[2]).?, d);
        from = d.addDays(1).?;
    }
}

test Repeat {
    const expectEqual = std.testing.expectEqual;
    const day = struct {
        fn day(y: i32, m: i32, d: i32) Date {
            return Date.init(y, m, d).?;
        }
    }.day;
    // A Wednesday.
    const first = day(2026, 12, 23);
    try testDays(.{ .every = .day, .interval = 5 }, first, &.{ .{ 2026, 12, 23 }, .{ 2026, 12, 28 }, .{ 2027, 1, 2 } });
    try testDays(.{ .every = .week }, first, &.{ .{ 2026, 12, 23 }, .{ 2026, 12, 30 }, .{ 2027, 1, 6 } });
    try testDays(.{ .every = .week, .weekdays = workdays }, first, &.{ .{ 2026, 12, 23 }, .{ 2026, 12, 24 }, .{ 2026, 12, 25 }, .{ 2026, 12, 28 } });
    // The Monday before it does not count, and in every other week there is no week in between.
    try testDays(.{ .every = .week, .interval = 2, .weekdays = .initMany(&.{ .monday, .thursday }) }, first, &.{ .{ 2026, 12, 24 }, .{ 2027, 1, 4 }, .{ 2027, 1, 7 }, .{ 2027, 1, 18 } });
    // Months without such a day are left out, and years, too.
    try testDays(.{ .every = .month }, day(2026, 12, 31), &.{ .{ 2026, 12, 31 }, .{ 2027, 1, 31 }, .{ 2027, 3, 31 }, .{ 2027, 5, 31 } });
    try testDays(.{ .every = .year }, day(2024, 2, 29), &.{ .{ 2024, 2, 29 }, .{ 2028, 2, 29 } });
    // The second Tuesday, and the last Thursday.
    try testDays(.{ .every = .month, .by_weekday = true }, day(2026, 12, 8), &.{ .{ 2026, 12, 8 }, .{ 2027, 1, 12 }, .{ 2027, 2, 9 } });
    try testDays(.{ .every = .month, .by_weekday = true }, day(2026, 12, 31), &.{ .{ 2026, 12, 31 }, .{ 2027, 1, 28 }, .{ 2027, 2, 25 } });
    try testDays(.{ .every = .year, .by_weekday = true }, day(2026, 11, 26), &.{ .{ 2026, 11, 26 }, .{ 2027, 11, 25 } });

    // The first one is the fourth and the last Friday, and the others are the last ones, or the fourth ones.
    try testDays(.{ .every = .month, .by_weekday = true, .last = true }, day(2027, 9, 24), &.{ .{ 2027, 9, 24 }, .{ 2027, 10, 29 }, .{ 2027, 11, 26 }, .{ 2027, 12, 31 } });
    try testDays(.{ .every = .month, .by_weekday = true }, day(2027, 9, 24), &.{ .{ 2027, 9, 24 }, .{ 2027, 10, 22 } });
    try testDays(.{ .every = .month, .last = true }, day(2027, 2, 28), &.{ .{ 2027, 2, 28 }, .{ 2027, 3, 31 }, .{ 2027, 4, 30 } });
    try testDays(.{ .every = .year, .last = true }, day(2027, 2, 28), &.{ .{ 2027, 2, 28 }, .{ 2028, 2, 29 }, .{ 2029, 2, 28 } });

    // How it ends. What is left out still counts.
    const some: Repeat = .{ .every = .week, .times = 3, .except = &.{day(2026, 12, 30)} };
    try testDays(some, first, &.{ .{ 2026, 12, 23 }, .{ 2027, 1, 6 } });
    try expectEqual(null, some.next(first, day(2027, 1, 7)));
    try expectEqual(null, (Repeat{ .every = .day, .until = day(2026, 12, 24) }).next(first, day(2026, 12, 25)));
    try expectEqual(null, (Repeat{ .every = .day, .times = 0 }).next(first, first));
    try std.testing.expect(some.includes(first, first) and !some.includes(first, day(2026, 12, 30)) and !some.includes(first, day(2026, 12, 16)));
    for (std.enums.values(Every)) |every| try expectEqual(null, (Repeat{ .every = every, .interval = 65535 }).next(day(9999, 12, 30), day(9999, 12, 31)));

    // Wherever one begins to look, it finds the same.
    for (std.enums.values(Every)) |every| for ([_]u16{ 0, 1, 3 }) |interval| for ([_]bool{ false, true }) |by_weekday| for ([_]bool{ false, true }) |last_one| {
        const r: Repeat = .{ .every = every, .interval = interval, .by_weekday = by_weekday, .last = last_one, .weekdays = .initMany(&.{ .monday, .wednesday }) };
        var counted = r;
        counted.times = 2000;
        const start = day(2024, 1, 31);
        var from = day(2024, 1, 1);
        var last = start.addDays(-1).?;
        for (0..1200) |_| {
            const d = r.next(start, from).?;
            try std.testing.expect(!d.before(from) and !d.before(last));
            try expectEqual(d, counted.next(start, from).?);
            // None was skipped.
            try expectEqual(d, r.next(start, last.addDays(1).?).?);
            if (d.eql(from)) last = d;
            from = from.addDays(1).?;
        }
    };

    // What is left goes on in the same way, wherever it is taken.
    for ([_]Repeat{
        .{ .every = .day, .interval = 3, .times = 9 },
        .{ .every = .week, .interval = 2, .weekdays = .initMany(&.{ .monday, .thursday, .sunday }), .times = 9 },
        .{ .every = .week, .until = day(2027, 3, 1), .except = &.{ day(2026, 12, 31), day(2027, 1, 14) }, .times = 9 },
        .{ .every = .month },
        .{ .every = .month, .last = true, .times = 9 },
        .{ .every = .month, .by_weekday = true },
        .{ .every = .year, .by_weekday = true, .times = 9 },
    }) |r| {
        const start = day(2026, 12, 31);
        var from = start;
        var left: Rest = .{ .first = start, .repeat = r };
        for (0..9) |_| {
            const one = r.rest(start, from);
            // Step by step it is the same.
            const other = left.repeat.rest(left.first, from);
            try expectEqual(one == null, other == null);
            left = one orelse break;
            try std.testing.expectEqualDeep(left, other.?);
            var d = left.first;
            for (0..9) |_| {
                const wanted = r.next(start, d);
                try expectEqual(wanted, left.repeat.next(left.first, d));
                d = (wanted orelse break).addDays(1).?;
            }
            from = left.first.addDays(1).?;
        }
        try std.testing.expect(from.number() - start.number() < 4000 and !from.eql(start));
    }

    const earlier = (Repeat{ .every = .week, .weekdays = .initMany(&.{ .monday, .sunday }), .until = first }).shifted(-1);
    try std.testing.expect(earlier.weekdays.eql(.initMany(&.{ .sunday, .saturday })));
    try expectEqual(day(2026, 12, 22), earlier.until.?);

    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const weekly = (try (Repeat{ .every = .week, .weekdays = .initOne(.thursday), .except = &.{day(2027, 1, 7)} }).moved(arena.allocator(), day(2026, 12, 31), 2)).?;
    try std.testing.expectEqualDeep(Rest{ .first = day(2027, 1, 2), .repeat = .{ .every = .week, .weekdays = .initOne(.saturday), .except = &.{day(2027, 1, 9)} } }, weekly);
    // From the last day of a month, or the last Thursday, to another one.
    for ([_]bool{ false, true }) |by_weekday| {
        const r: Repeat = .{ .every = .month, .last = true, .by_weekday = by_weekday };
        const one = (try r.moved(arena.allocator(), day(2026, 12, 31), -14)).?;
        try std.testing.expect(!one.repeat.last);
        try testDays(one.repeat, one.first, if (by_weekday) &.{ .{ 2026, 12, 17 }, .{ 2027, 1, 21 } } else &.{ .{ 2026, 12, 17 }, .{ 2027, 1, 17 } });
        // It stays the last one if it still is that.
        const other = (try r.moved(arena.allocator(), day(2026, 12, 31), 31)).?;
        try std.testing.expect(other.repeat.last);
        // One that began before it is not one of them.
        try std.testing.expect((try r.moved(arena.allocator(), day(2026, 12, 3), 1)).?.repeat.last);
    }
    try expectEqual(null, try (Repeat{ .every = .day }).moved(arena.allocator(), day(9999, 12, 31), 1));
}
