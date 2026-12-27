// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A day of the calendar that is in use today, also for the time before there was one.

const std = @import("std");
const app = @import("app.zig");
const files = @import("files.zig");
const Date = @This();

/// From 1 to 9999.
year: u16,
/// From 1 to 12.
month: u8,
/// From 1.
day: u8,

pub const Weekday = enum(u3) { monday, tuesday, wednesday, thursday, friday, saturday, sunday };

/// From one day to another, which both belong to it.
pub const Period = struct {
    first: Date,
    last: Date,

    /// In any order.
    pub fn init(a: Date, b: Date) Period {
        return if (b.before(a)) .{ .first = b, .last = a } else .{ .first = a, .last = b };
    }

    pub fn contains(p: Period, d: Date) bool {
        return !d.before(p.first) and !p.last.before(d);
    }

    /// How many there are. A period of one day has 1.
    pub fn days(p: Period) i32 {
        return p.last.number() - p.first.number() + 1;
    }

    /// As in "2026-12-24 - 2026-12-31", or only one date for one day.
    pub fn write(p: Period, buffer: *[23]u8) []const u8 {
        const n = p.first.write(buffer[0..10]).len;
        if (p.first.eql(p.last)) return buffer[0..n];
        buffer[n..][0..3].* = " - ".*;
        return buffer[0 .. n + 3 + p.last.write(buffer[n + 3 ..][0..10]).len];
    }

    /// One date or two, in any order. Anything that can be in a date can also be between them.
    pub fn parse(text: []const u8) ?Period {
        var it = std.mem.tokenizeAny(u8, text, separators);
        for (0..3) |_| _ = it.next() orelse return null;
        const a = Date.parse(text[0..it.index]) orelse return null;
        const rest = text[it.index..];
        return .init(a, if (it.next() == null) a else Date.parse(rest) orelse return null);
    }
};

const separators = "-./ ";

pub const Format = enum {
    /// 2026-12-24
    iso,
    /// 24.12.2026
    day_first,
    /// 12/24/2026
    month_first,
};

/// How fields show dates, and read them. They also take the one of ISO.
pub var format: Format = .iso;

const first: Date = .{ .year = 1, .month = 1, .day = 1 };
const last: Date = .{ .year = 9999, .month = 12, .day = 31 };

/// Null if there is no such day.
pub fn init(year: i32, month: i32, day: i32) ?Date {
    if (year < first.year or last.year < year or month < 1 or 12 < month or day < 1) return null;
    const d: Date = .{ .year = @intCast(year), .month = @intCast(month), .day = 1 };
    return if (day <= daysIn(d.year, d.month)) .{ .year = d.year, .month = d.month, .day = @intCast(day) } else null;
}

/// Where the user is, see files.localTime().
pub fn today() Date {
    const now = std.Io.Clock.real.now(app.io).nanoseconds;
    const t = files.localTime(@intCast(@divFloor(now, std.time.ns_per_s))) orelse return .{ .year = 1970, .month = 1, .day = 1 };
    return init(@intCast(@min(t.year, 10000)), @intCast(t.month), @intCast(t.day)) orelse last;
}

pub fn eql(a: Date, b: Date) bool {
    return std.meta.eql(a, b);
}

pub fn before(a: Date, b: Date) bool {
    return a.number() < b.number();
}

pub fn isLeap(year: u16) bool {
    return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0);
}

pub fn daysIn(year: u16, month: u8) u8 {
    return switch (month) {
        2 => if (isLeap(year)) 29 else 28,
        4, 6, 9, 11 => 30,
        else => 31,
    };
}

/// Counts the days. The first day of the year 1 is 0, and that was a Monday.
pub fn number(d: Date) i32 {
    const y = @as(i32, d.year) - 1;
    var n = 365 * y + @divFloor(y, 4) - @divFloor(y, 100) + @divFloor(y, 400);
    for (1..d.month) |m| n += daysIn(d.year, @intCast(m));
    return n + d.day - 1;
}

/// Null if it is outside of the years from 1 to 9999.
pub fn fromNumber(n: i32) ?Date {
    if (n < 0 or last.number() < n) return null;
    // At most one too early, as no year is longer.
    var d: Date = .{ .year = @intCast(@divFloor(n, 366) + 1), .month = 1, .day = 1 };
    d.year = @intCast(@max(d.year, @divFloor(@as(i64, n) * 400, 146097)));
    while (d.year < last.year and (Date{ .year = d.year + 1, .month = 1, .day = 1 }).number() <= n) d.year += 1;
    var left = n - d.number();
    while (daysIn(d.year, d.month) <= left) : (d.month += 1) left -= daysIn(d.year, d.month);
    d.day = @intCast(left + 1);
    return d;
}

pub fn addDays(d: Date, days: i32) ?Date {
    return fromNumber(std.math.add(i32, d.number(), days) catch return null);
}

/// The same day of another month, or the last one if that is shorter.
pub fn addMonths(d: Date, months: i32) ?Date {
    const n = std.math.add(i32, @as(i32, d.year) * 12 + d.month - 1, months) catch return null;
    const month = @mod(n, 12) + 1;
    const start = init(@divFloor(n, 12), month, 1) orelse return null;
    return .{ .year = start.year, .month = start.month, .day = @min(d.day, daysIn(start.year, start.month)) };
}

pub fn weekday(d: Date) Weekday {
    return @fromBackingInt(@as(u3, @intCast(@mod(d.number(), 7))));
}

/// By the rules of ISO: weeks begin on Monday, and the first one has the first Thursday.
pub fn week(d: Date) u8 {
    const n = d.number();
    const thursday = fromNumber(n - @mod(n, 7) + 3) orelse return 1;
    const start: Date = .{ .year = thursday.year, .month = 1, .day = 1 };
    return @intCast(@divFloor(thursday.number() - start.number(), 7) + 1);
}

/// See "format".
pub fn write(d: Date, buffer: *[10]u8) []const u8 {
    return switch (format) {
        .iso => std.fmt.bufPrint(buffer, "{d:0>4}-{d:0>2}-{d:0>2}", .{ d.year, d.month, d.day }),
        .day_first => std.fmt.bufPrint(buffer, "{d:0>2}.{d:0>2}.{d:0>4}", .{ d.day, d.month, d.year }),
        .month_first => std.fmt.bufPrint(buffer, "{d:0>2}/{d:0>2}/{d:0>4}", .{ d.month, d.day, d.year }),
    } catch unreachable;
}

/// Three numbers with anything of "-./ " between them. The year needs four digits, and if it is the first one then the
/// month follows. Else the order is that of "format", where .iso means that the day is first. Null if there is no such day.
pub fn parse(text: []const u8) ?Date {
    var parts: [3][]const u8 = undefined;
    var n: usize = 0;
    var it = std.mem.tokenizeAny(u8, text, separators);
    while (it.next()) |part| : (n += 1) {
        if (n == parts.len) return null;
        parts[n] = part;
    }
    if (n != parts.len) return null;
    const order: [3]usize = if (parts[0].len == 4) .{ 0, 1, 2 } else if (format == .month_first) .{ 2, 0, 1 } else .{ 2, 1, 0 };
    var numbers: [3]i32 = undefined;
    for (order, &numbers, [_]usize{ 4, 2, 2 }) |from, *to, digits| {
        const part = parts[from];
        if (digits < part.len or (digits == 4 and part.len != 4)) return null;
        for (part) |c| if (!std.ascii.isDigit(c)) return null;
        to.* = std.fmt.parseInt(i32, part, 10) catch return null;
    }
    return init(numbers[0], numbers[1], numbers[2]);
}

test number {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(0, first.number());
    try expectEqual(719162, init(1970, 1, 1).?.number());
    try expectEqual(3652058, last.number());
    // Every day, one after the other.
    var d = first;
    var n: i32 = 0;
    while (true) : (n += 1) {
        if (n != d.number() or !d.eql(fromNumber(n).?)) return error.TestUnexpectedResult;
        if (d.day < daysIn(d.year, d.month)) d.day += 1 else if (d.month < 12) {
            d.day = 1;
            d.month += 1;
        } else if (d.year < last.year) d = .{ .year = d.year + 1, .month = 1, .day = 1 } else break;
    }
    try expectEqual(last.number(), n);
    try expectEqual(null, fromNumber(-1));
    try expectEqual(null, fromNumber(n + 1));
    try expectEqual(null, last.addDays(std.math.maxInt(i32)));
}

test init {
    const expect = std.testing.expect;
    try expect(init(2024, 2, 29) != null and init(2000, 2, 29) != null);
    for ([_][3]i32{ .{ 2026, 2, 29 }, .{ 1900, 2, 29 }, .{ 2026, 4, 31 }, .{ 2026, 13, 1 }, .{ 2026, 0, 1 }, .{ 2026, 1, 0 }, .{ 0, 1, 1 }, .{ 10000, 1, 1 } }) |v|
        try expect(init(v[0], v[1], v[2]) == null);
}

test addMonths {
    const expectEqual = std.testing.expectEqual;
    const d = init(2024, 1, 31).?;
    try expectEqual(init(2024, 2, 29), d.addMonths(1));
    try expectEqual(init(2025, 2, 28), d.addMonths(13));
    try expectEqual(init(2023, 12, 31), d.addMonths(-1));
    try expectEqual(null, last.addMonths(1));
    try expectEqual(null, first.addMonths(-1));
}

test week {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(.thursday, init(2026, 12, 24).?.weekday());
    for ([_][4]i32{ .{ 2026, 12, 24, 52 }, .{ 2026, 12, 31, 53 }, .{ 2027, 1, 3, 53 }, .{ 2027, 1, 4, 1 }, .{ 2024, 12, 30, 1 }, .{ 2021, 1, 1, 53 }, .{ 1, 1, 1, 1 } }) |v|
        try expectEqual(v[3], init(v[0], v[1], v[2]).?.week());
}

test parse {
    const expectEqual = std.testing.expectEqual;
    defer format = .iso;
    const d = init(2026, 3, 4);
    var buffer: [10]u8 = undefined;
    for ([_]Format{ .iso, .day_first, .month_first }, [_][]const u8{ "2026-03-04", "04.03.2026", "03/04/2026" }) |f, text| {
        format = f;
        try std.testing.expectEqualStrings(text, d.?.write(&buffer));
        try expectEqual(d, parse(text));
        try expectEqual(d, parse(" 2026/3/4 "));
    }
    try expectEqual(d, parse("3 4 2026"));
    for ([_][]const u8{ "", "2026", "2026-3", "2026-3-4-5", "4.3.26", "2026-3-004", "2026-x-4", "2026-2-30", "+2026-3-4" }) |text| try expectEqual(null, parse(text));
}

test Period {
    const expectEqual = std.testing.expectEqual;
    defer format = .iso;
    const a = init(2026, 12, 24).?;
    const b = init(2027, 1, 3).?;
    const p: Period = .init(b, a);
    try expectEqual(a, p.first);
    try expectEqual(11, p.days());
    var buffer: [23]u8 = undefined;
    for ([_]Format{ .iso, .day_first, .month_first }, [_][]const u8{ "2026-12-24 - 2027-01-03", "24.12.2026 - 03.01.2027", "12/24/2026 - 01/03/2027" }) |f, text| {
        format = f;
        try std.testing.expectEqualStrings(text, p.write(&buffer));
        try expectEqual(p, Period.parse(text).?);
        try std.testing.expectEqualStrings(text[0..10], Period.init(a, a).write(&buffer));
        try expectEqual(Period.init(a, a), Period.parse(text[0..10]).?);
        try expectEqual(p, Period.parse(" 2027-1-3  2026/12/24 ").?);
    }
    for ([_][]const u8{ "", "2026-12", "2026-12-24 - ", "2026-12-24 - 2027", "2026-12-24 - 2027-1-3-4", "2026-13-1 - 2027-1-3" }, 0..) |text, i|
        try expectEqual(i == 2, Period.parse(text) != null);
}
