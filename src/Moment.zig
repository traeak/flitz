// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A day and a time of it, without a time zone.

const std = @import("std");
const app = @import("app.zig");
const files = @import("files.zig");
const Date = @import("Date.zig");
const Time = @import("Time.zig");
const Moment = @This();

date: Date,
time: Time = .{},

/// Where the user is, see files.localTime().
pub fn now() Moment {
    const at = std.Io.Clock.real.now(app.io).nanoseconds;
    const t = files.localTime(@intCast(@divFloor(at, std.time.ns_per_s))) orelse return .{ .date = .{ .year = 1970, .month = 1, .day = 1 } };
    // There may be a leap second.
    const time: Time = .{ .hour = t.hour, .minute = t.minute, .second = @min(t.second, 59) };
    return .{ .date = Date.init(@intCast(@min(t.year, 9999)), @intCast(t.month), @intCast(t.day)) orelse .today(), .time = time };
}

/// The seconds since the year 1 began.
pub fn number(m: Moment) i64 {
    return @as(i64, m.date.number()) * Time.day + m.time.number();
}

/// Null outside of the years from 1 to 9999.
pub fn fromNumber(n: i64) ?Moment {
    const day = std.math.cast(i32, @divFloor(n, Time.day)) orelse return null;
    return .{ .date = Date.fromNumber(day) orelse return null, .time = Time.fromNumber(@intCast(@mod(n, Time.day))).? };
}

pub fn eql(a: Moment, b: Moment) bool {
    return std.meta.eql(a, b);
}

pub fn before(a: Moment, b: Moment) bool {
    return a.number() < b.number();
}

pub fn addMinutes(m: Moment, minutes: i64) ?Moment {
    return fromNumber(m.number() +| minutes *| 60);
}

test Moment {
    const expectEqual = std.testing.expectEqual;
    const a: Moment = .{ .date = Date.init(2026, 12, 31).?, .time = Time.init(23, 30, 0).? };
    const b = a.addMinutes(45).?;
    try expectEqual(Moment{ .date = Date.init(2027, 1, 1).?, .time = Time.init(0, 15, 0).? }, b);
    try std.testing.expect(a.before(b) and !b.before(a) and !a.before(a));
    try expectEqual(a, b.addMinutes(-45).?);
    try expectEqual(a, fromNumber(a.number()).?);
    try expectEqual(null, fromNumber(-1));
    try expectEqual(null, a.addMinutes(std.math.maxInt(i64)));
}
