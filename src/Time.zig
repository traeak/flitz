// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A time of the day, without a time zone.

const std = @import("std");
const app = @import("app.zig");
const files = @import("files.zig");
const Time = @This();

/// From 0 to 23.
hour: u32 = 0,
minute: u32 = 0,
second: u32 = 0,

pub const Format = enum {
    /// 18:30
    hours_24,
    /// 6:30 pm
    hours_12,
};

/// How fields show times. They read both.
pub var format: Format = .hours_24;

pub const day = 24 * 60 * 60;

/// Null if there is no such time.
pub fn init(hour: u32, minute: u32, second: u32) ?Time {
    return if (hour < 24 and minute < 60 and second < 60) .{ .hour = hour, .minute = minute, .second = second } else null;
}

/// Where the user is, see files.localTime().
pub fn now() Time {
    const at = std.Io.Clock.real.now(app.io).nanoseconds;
    const t = files.localTime(@intCast(@divFloor(at, std.time.ns_per_s))) orelse return .{};
    // There may be a leap second.
    return .{ .hour = t.hour, .minute = t.minute, .second = @min(t.second, 59) };
}

pub fn eql(a: Time, b: Time) bool {
    return std.meta.eql(a, b);
}

pub fn before(a: Time, b: Time) bool {
    return a.number() < b.number();
}

/// The seconds since midnight.
pub fn number(t: Time) i32 {
    return @intCast((t.hour * 60 + t.minute) * 60 + t.second);
}

/// Null if it is not within a day.
pub fn fromNumber(n: i32) ?Time {
    if (n < 0 or day <= n) return null;
    const s: u32 = @intCast(n);
    return .{ .hour = s / 3600, .minute = s / 60 % 60, .second = s % 60 };
}

/// See "format".
pub fn write(t: Time, buffer: *[11]u8, with_seconds: bool) []const u8 {
    const is_12 = format == .hours_12;
    const hour = if (!is_12) t.hour else if (t.hour % 12 == 0) 12 else t.hour % 12;
    var w: std.Io.Writer = .fixed(buffer);
    (if (is_12) w.print("{d}:{d:0>2}", .{ hour, t.minute }) else w.print("{d:0>2}:{d:0>2}", .{ hour, t.minute })) catch unreachable;
    if (with_seconds) w.print(":{d:0>2}", .{t.second}) catch unreachable;
    if (is_12) w.writeAll(if (t.hour < 12) " am" else " pm") catch unreachable;
    return w.buffered();
}

/// Hours, minutes and maybe seconds, with ":" or "." between them, or the hours and minutes as four digits. With "am" or
/// "pm" at the end the hours go from 1 to 12, and are enough. Null if there is no such time.
pub fn parse(text: []const u8) ?Time {
    var t = std.mem.trim(u8, text, " ");
    var half: ?u32 = null;
    for ([_][]const u8{ "am", "pm" }, 0..) |name, i| if (std.ascii.endsWithIgnoreCase(t, name)) {
        half = @intCast(i);
        t = std.mem.trimEnd(u8, t[0 .. t.len - name.len], " ");
        break;
    };
    var parts: [3]u32 = @splat(0);
    var n: usize = 0;
    if (t.len == 4 and std.mem.indexOfAny(u8, t, ":.") == null) {
        parts[0] = digits(t[0..2]) orelse return null;
        parts[1] = digits(t[2..]) orelse return null;
        n = 2;
    } else {
        var it = std.mem.splitAny(u8, t, ":.");
        while (it.next()) |part| : (n += 1) {
            if (n == parts.len or (0 < n and part.len != 2)) return null;
            parts[n] = digits(part) orelse return null;
        }
    }
    if (half) |h| {
        if (parts[0] < 1 or 12 < parts[0]) return null;
        parts[0] = parts[0] % 12 + 12 * h;
    } else if (n < 2) return null;
    return init(parts[0], parts[1], parts[2]);
}

fn digits(text: []const u8) ?u32 {
    if (text.len < 1 or 2 < text.len) return null;
    var n: u32 = 0;
    for (text) |c| n = 10 * n + (if (std.ascii.isDigit(c)) c - '0' else return null);
    return n;
}

test number {
    const expectEqual = std.testing.expectEqual;
    for (0..day) |n| try expectEqual(@as(i32, @intCast(n)), fromNumber(@intCast(n)).?.number());
    try expectEqual(null, fromNumber(-1));
    try expectEqual(null, fromNumber(day));
}

test parse {
    const expectEqual = std.testing.expectEqual;
    for ([_]struct { []const u8, u32, u32, u32 }{
        .{ "18:30", 18, 30, 0 },   .{ " 9.05 ", 9, 5, 0 }, .{ "0930", 9, 30, 0 },    .{ "23:59:58", 23, 59, 58 },
        .{ "6:30 pm", 18, 30, 0 }, .{ "12 am", 0, 0, 0 },  .{ "12:00PM", 12, 0, 0 }, .{ "1:02:03 AM", 1, 2, 3 },
        .{ "0630 pm", 18, 30, 0 }, .{ "7pm", 19, 0, 0 },
    }) |v| try expectEqual(init(v[1], v[2], v[3]), parse(v[0]));
    for ([_][]const u8{ "", "9", "9:", "9:3", ":30", "24:00", "9:60", "9:30:60", "0:30 am", "13 pm", "pm", "9:30:15:1", "093", "09300", "9:30 xm", "-9:30", "009:30" }) |text|
        try expectEqual(null, parse(text));
}

test write {
    defer format = .hours_24;
    var buffer: [11]u8 = undefined;
    for ([_]u32{ 0, 9, 12, 23 }, [_][2][]const u8{ .{ "00:05", "12:05:07 am" }, .{ "09:05", "9:05:07 am" }, .{ "12:05", "12:05:07 pm" }, .{ "23:05", "11:05:07 pm" } }) |hour, wanted| {
        const t = init(hour, 5, 7).?;
        format = .hours_24;
        try std.testing.expectEqualStrings(wanted[0], t.write(&buffer, false));
        format = .hours_12;
        try std.testing.expectEqualStrings(wanted[1], t.write(&buffer, true));
        try std.testing.expectEqual(t, parse(t.write(&buffer, true)).?);
    }
}
