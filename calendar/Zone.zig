// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A time zone: how far its clocks are from those of UTC, and when this changes. Times before 1970 are only as good as the data
//! of the system.
//!
//!     var berlin: calendar.Zone = try .load(gpa, io, "Europe/Berlin");
//!     defer berlin.deinit(gpa);
//!     const there = calendar.Zone.user.convert(.now(), &berlin);

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const files = flitz.files;
const Date = flitz.Date;
const Moment = @import("Moment.zig");
const Time = flitz.Time;
const Zone = @This();

/// For showing it. It has to stay valid as long as the zone.
name: []const u8 = "",
source: union(enum) {
    /// What the system says for the user.
    user,
    table: Table,
},

pub const Table = struct {
    /// In seconds to the east of UTC, before all of the changes.
    first: i32 = 0,
    /// In the order of time.
    changes: []const Change = &.{},
    /// For the time after the last one.
    rule: ?Rule = null,
};
pub const Change = struct {
    /// In UTC, as with Moment.number().
    at: i64,
    offset: i32,
};
/// Every year the same.
pub const Rule = struct {
    offset: i32,
    summer: ?struct { offset: i32, start: Day, end: Day } = null,

    pub const Day = struct {
        kind: union(enum) {
            /// From 1 to 365, without the 29th of February.
            plain: u16,
            /// From 0 to 365, with it.
            counted: u16,
            /// Week 5 is the last one. Day 0 is Sunday.
            weekday: struct { month: u8, week: u8, day: u8 },
        },
        /// In seconds after midnight, which may be on other days.
        time: i32 = 2 * 60 * 60,

        /// By the clocks before it, as with Moment.number().
        pub fn in(d: Day, year: u16) i64 {
            const n: i32 = switch (d.kind) {
                .plain => |v| n: {
                    const leaps = Date.daysIn(year, 2) == 29 and 60 <= v;
                    break :n Date.init(year, 1, 1).?.number() + v - 1 + @intFromBool(leaps);
                },
                .counted => |v| Date.init(year, 1, 1).?.number() + v,
                .weekday => |v| n: {
                    const start = Date.init(year, v.month, 1).?;
                    // Days of the week begin with Monday there.
                    const ahead = @mod(@as(i32, v.day) + 6 - @backingInt(start.weekday()), 7);
                    var day = ahead + 7 * (@as(i32, v.week) - 1);
                    if (Date.daysIn(year, v.month) <= day) day -= 7;
                    break :n start.number() + day;
                },
            };
            return @as(i64, n) * Time.day + d.time;
        }
    };

    pub fn offsetAt(r: Rule, at: i64) i32 {
        const summer = r.summer orelse return r.offset;
        const here = Moment.fromNumber(at +| r.offset) orelse return r.offset;
        const start = summer.start.in(here.date.year) - r.offset;
        const end = summer.end.in(here.date.year) - summer.offset;
        const is_summer = if (start < end) start <= at and at < end else at < end or start <= at;
        return if (is_summer) summer.offset else r.offset;
    }
};

/// Where the user is. This works on all systems.
pub const user: Zone = .{ .source = .user };
pub const utc: Zone = .{ .name = "UTC", .source = .{ .table = .{} } };

/// The start of the year 1970, for Moment.number().
pub const epoch = 719162 * @as(i64, Time.day);

/// Always as many minutes to the east of UTC.
pub fn fixed(name: []const u8, minutes: i32) Zone {
    return .{ .name = name, .source = .{ .table = .{ .first = minutes * 60 } } };
}

/// Where systems have their files.
pub const directories = [_][]const u8{ "/usr/share/zoneinfo", "/usr/lib/zoneinfo", "/usr/share/lib/zoneinfo", "/etc/zoneinfo", "/var/db/timezone/zoneinfo" };

pub const LoadError = std.Io.Dir.ReadFileAllocError || error{ BadZone, NoSuchZone };

/// One such as "Europe/Berlin", from the files of the system. Windows has none: there, use parse() with a file that is a part of
/// the program, or fromRule().
pub fn load(gpa: std.mem.Allocator, io: std.Io, name: []const u8) LoadError!Zone {
    if (!isName(name)) return error.NoSuchZone;
    for (directories) |directory| {
        const path = try std.fs.path.join(gpa, &.{ directory, name });
        defer gpa.free(path);
        const bytes = std.Io.Dir.cwd().readFileAlloc(io, path, gpa, .limited(1 << 20)) catch |err| switch (err) {
            error.FileNotFound, error.NotDir, error.IsDir => continue,
            else => return err,
        };
        defer gpa.free(bytes);
        return parse(gpa, name, bytes);
    }
    return error.NoSuchZone;
}

/// If there may be a file for it. Nothing outside of the directories has such a name.
pub fn isName(name: []const u8) bool {
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (part.len == 0 or part[0] == '.') return false;
        for (part) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "_-+", c) == null) return false;
    }
    return true;
}

/// The content of such a file, see RFC 8536.
pub fn parse(gpa: std.mem.Allocator, name: []const u8, bytes: []const u8) error{ OutOfMemory, BadZone }!Zone {
    var rest = bytes;
    var header = try takeHeader(&rest);
    var wide: usize = 4;
    if (header.version != 0) {
        // The same again with more digits.
        _ = try take(&rest, header.size(4));
        header = try takeHeader(&rest);
        wide = 8;
    }
    const times = try take(&rest, @as(u64, header.times) * wide);
    const kinds = try take(&rest, header.times);
    const offsets = try take(&rest, @as(u64, header.kinds) * 6);
    if (header.kinds == 0) return error.BadZone;
    _ = try take(&rest, header.size(wide) - times.len - kinds.len - offsets.len);

    var table: Table = .{ .first = try offsetOf(offsets, 0) };
    if (header.version != 0) {
        if (rest.len == 0 or rest[0] != '\n') return error.BadZone;
        const end = std.mem.indexOfScalarPos(u8, rest, 1, '\n') orelse return error.BadZone;
        if (1 < end) table.rule = parseRule(rest[1..end]) orelse return error.BadZone;
    }
    const changes = try gpa.alloc(Change, header.times);
    errdefer gpa.free(changes);
    for (changes, kinds, 0..) |*c, kind, i| {
        const at: i64 = if (wide == 8) std.mem.readInt(i64, times[8 * i ..][0..8], .big) else std.mem.readInt(i32, times[4 * i ..][0..4], .big);
        c.* = .{ .at = at +| epoch, .offset = try offsetOf(offsets, kind) };
        if (0 < i and c.at <= changes[i - 1].at) return error.BadZone;
    }
    table.changes = changes;
    return .{ .name = name, .source = .{ .table = table } };
}

/// For one from load() or parse().
pub fn deinit(z: *Zone, gpa: std.mem.Allocator) void {
    if (z.source == .table) gpa.free(z.source.table.changes);
    z.* = undefined;
}

/// If their clocks always show the same, whatever the names are.
pub fn eql(a: *const Zone, b: *const Zone) bool {
    if (a == b) return true;
    if (a.source == .user or b.source == .user) return a.source == .user and b.source == .user;
    const s = a.source.table;
    const t = b.source.table;
    if (s.first != t.first or !std.meta.eql(s.rule, t.rule) or s.changes.len != t.changes.len) return false;
    return for (s.changes, t.changes) |c, d| {
        if (!std.meta.eql(c, d)) break false;
    } else true;
}

/// With a rule as in the variable TZ of POSIX, such as "CET-1CEST,M3.5.0,M10.5.0/3". It is for all years. Null if it is none.
pub fn fromRule(name: []const u8, text: []const u8) ?Zone {
    const rule = parseRule(text) orelse return null;
    return .{ .name = name, .source = .{ .table = .{ .first = rule.offset, .rule = rule } } };
}

const Header = struct {
    version: u8,
    utc_marks: u32,
    standard_marks: u32,
    leaps: u32,
    times: u32,
    kinds: u32,
    letters: u32,

    /// Of all that follows it.
    fn size(h: Header, wide: u64) u64 {
        return h.times * (wide + 1) + @as(u64, h.kinds) * 6 + h.letters + h.leaps * (wide + 4) + h.standard_marks + h.utc_marks;
    }
};

fn takeHeader(rest: *[]const u8) error{BadZone}!Header {
    const b = try take(rest, 44);
    if (!std.mem.eql(u8, b[0..4], "TZif")) return error.BadZone;
    var n: [6]u32 = undefined;
    for (&n, 0..) |*v, i| v.* = std.mem.readInt(u32, b[20 + 4 * i ..][0..4], .big);
    return .{ .version = b[4], .utc_marks = n[0], .standard_marks = n[1], .leaps = n[2], .times = n[3], .kinds = n[4], .letters = n[5] };
}

fn take(rest: *[]const u8, n: u64) error{BadZone}![]const u8 {
    if (rest.len < n) return error.BadZone;
    const i: usize = @intCast(n);
    defer rest.* = rest.*[i..];
    return rest.*[0..i];
}

fn offsetOf(offsets: []const u8, kind: usize) error{BadZone}!i32 {
    if (offsets.len <= 6 * kind) return error.BadZone;
    const offset = std.mem.readInt(i32, offsets[6 * kind ..][0..4], .big);
    if (offset < -2 * Time.day or 2 * Time.day < offset) return error.BadZone;
    return offset;
}

fn parseRule(text: []const u8) ?Rule {
    var r: Reader = .{ .rest = text };
    r.name() orelse return null;
    // There it is to the west.
    var rule: Rule = .{ .offset = -(r.time(24) orelse return null) };
    if (r.rest.len == 0) return rule;
    r.name() orelse return null;
    const offset = if (r.is(',')) rule.offset + 60 * 60 else o: {
        const o = -(r.time(24) orelse return null);
        if (!r.is(',')) return null;
        break :o o;
    };
    const start = r.day() orelse return null;
    if (!r.is(',')) return null;
    const end = r.day() orelse return null;
    if (r.rest.len != 0) return null;
    rule.summer = .{ .offset = offset, .start = start, .end = end };
    return rule;
}

const Reader = struct {
    rest: []const u8,

    fn is(r: *Reader, c: u8) bool {
        if (r.rest.len == 0 or r.rest[0] != c) return false;
        r.rest = r.rest[1..];
        return true;
    }

    fn name(r: *Reader) ?void {
        var n: usize = 0;
        if (r.is('<')) {
            n = std.mem.indexOfScalar(u8, r.rest, '>') orelse return null;
            r.rest = r.rest[n + 1 ..];
        } else {
            while (n < r.rest.len and std.ascii.isAlphabetic(r.rest[n])) n += 1;
            r.rest = r.rest[n..];
        }
        return if (n < 3) null else {};
    }

    fn number(r: *Reader, most: u16) ?u16 {
        var n: usize = 0;
        while (n < r.rest.len and std.ascii.isDigit(r.rest[n])) n += 1;
        const v = std.fmt.parseInt(u16, r.rest[0..n], 10) catch return null;
        r.rest = r.rest[n..];
        return if (v <= most) v else null;
    }

    /// Hours, and maybe minutes and seconds.
    fn time(r: *Reader, most: u16) ?i32 {
        const back = r.is('-');
        if (!back) _ = r.is('+');
        var seconds = @as(i32, r.number(most) orelse return null) * 60 * 60;
        if (r.is(':')) {
            seconds += @as(i32, r.number(59) orelse return null) * 60;
            if (r.is(':')) seconds += r.number(59) orelse return null;
        }
        return if (back) -seconds else seconds;
    }

    fn day(r: *Reader) ?Rule.Day {
        var d: Rule.Day = undefined;
        if (r.is('M')) {
            const month = r.number(12) orelse return null;
            if (!r.is('.')) return null;
            const week = r.number(5) orelse return null;
            if (!r.is('.')) return null;
            const weekday = r.number(6) orelse return null;
            if (month == 0 or week == 0) return null;
            d = .{ .kind = .{ .weekday = .{ .month = @intCast(month), .week = @intCast(week), .day = @intCast(weekday) } } };
        } else if (r.is('J')) {
            d = .{ .kind = .{ .plain = r.number(365) orelse return null } };
            if (d.kind.plain == 0) return null;
        } else d = .{ .kind = .{ .counted = r.number(365) orelse return null } };
        if (r.is('/')) d.time = r.time(167) orelse return null;
        return d;
    }
};

/// How many seconds its clocks are ahead of those of UTC. The time is in UTC, as with Moment.number().
pub fn offsetAt(z: *const Zone, at: i64) i32 {
    const t = switch (z.source) {
        .user => return userOffset(at),
        .table => |*t| t,
    };
    var low: usize = 0;
    var high = t.changes.len;
    while (low < high) {
        const i = low + (high - low) / 2;
        if (t.changes[i].at <= at) low = i + 1 else high = i;
    }
    if (low == t.changes.len) if (t.rule) |r| return r.offsetAt(at);
    return if (low == 0) t.first else t.changes[low - 1].offset;
}

fn userOffset(at: i64) i32 {
    const t = files.localTime(at -| epoch) orelse return 0;
    const date = Date.init(@intCast(@min(t.year, 9999)), @intCast(t.month), @intCast(t.day)) orelse return 0;
    const here = @as(i64, date.number()) * Time.day + @as(i64, t.hour) * 3600 + @as(i64, t.minute) * 60 + @min(t.second, 59);
    return std.math.cast(i32, here - at) orelse 0;
}

/// What its clocks show now.
pub fn now(z: *const Zone) Moment {
    const seconds: i64 = @intCast(@divFloor(std.Io.Clock.real.now(app.io).nanoseconds, std.time.ns_per_s));
    const m = Moment.fromNumber(epoch + seconds) orelse return .now();
    return z.fromUtc(m) orelse m;
}

/// From UTC to this zone. Null outside of the years from 1 to 9999.
pub fn fromUtc(z: *const Zone, m: Moment) ?Moment {
    const at = m.number();
    return .fromNumber(at + z.offsetAt(at));
}

/// If the clocks are put back there are two such times, and this is the first one. If they are put forward some do not exist,
/// and these are as much later.
pub fn toUtc(z: *const Zone, m: Moment) ?Moment {
    const here = m.number();
    const before = z.offsetAt(here - Time.day);
    if (z.offsetAt(here - before) == before) return .fromNumber(here - before);
    const after = z.offsetAt(here + Time.day);
    if (z.offsetAt(here - after) == after) return .fromNumber(here - after);
    return .fromNumber(here - before);
}

/// The same time in another zone. Null outside of the years from 1 to 9999.
pub fn convert(z: *const Zone, m: Moment, to: *const Zone) ?Moment {
    if (z == to) return m;
    return to.fromUtc(z.toUtc(m) orelse return null);
}

fn testMoment(text: *const [16]u8) Moment {
    return .{ .date = Date.parse(text[0..10]).?, .time = Time.parse(text[11..]).? };
}

fn expectUtc(z: *const Zone, here: *const [16]u8, there: *const [16]u8) !void {
    try std.testing.expectEqual(testMoment(there), z.toUtc(testMoment(here)).?);
}

test Zone {
    const expectEqual = std.testing.expectEqual;
    const berlin = fromRule("Berlin", "CET-1CEST,M3.5.0,M10.5.0/3").?;
    const sydney = fromRule("Sydney", "AEST-10AEDT,M10.1.0,M4.1.0/3").?;
    const tokyo = fromRule("Tokyo", "JST-9").?;
    try expectUtc(&berlin, "2026-12-24 12:00", "2026-12-24 11:00");
    try expectUtc(&berlin, "2026-07-01 12:00", "2026-07-01 10:00");
    // The night in March when the clocks are put forward, where half past two does not exist.
    try expectUtc(&berlin, "2026-03-29 01:59", "2026-03-29 00:59");
    try expectUtc(&berlin, "2026-03-29 02:30", "2026-03-29 01:30");
    try expectUtc(&berlin, "2026-03-29 03:00", "2026-03-29 01:00");
    // And the one in October, where it is there twice.
    try expectUtc(&berlin, "2026-10-25 02:30", "2026-10-25 00:30");
    try expectUtc(&berlin, "2026-10-25 03:00", "2026-10-25 02:00");
    try expectEqual(testMoment("2026-10-25 02:30"), berlin.fromUtc(testMoment("2026-10-25 01:30")).?);
    // The summer goes over the new year there.
    try expectUtc(&sydney, "2027-01-01 00:00", "2026-12-31 13:00");
    try expectUtc(&sydney, "2026-06-01 12:00", "2026-06-01 02:00");
    try expectEqual(testMoment("2026-12-24 18:00"), tokyo.convert(testMoment("2026-12-25 02:00"), &berlin).?);
    try expectEqual(testMoment("2026-12-25 02:00"), berlin.convert(testMoment("2026-12-24 18:00"), &tokyo).?);
    try expectEqual(testMoment("2026-12-24 06:30"), utc.convert(testMoment("2026-12-24 12:00"), &fixed("", -330)).?);
    try expectEqual(null, tokyo.toUtc(testMoment("0001-01-01 08:00")));
    try expectEqual(null, tokyo.fromUtc(testMoment("9999-12-31 20:00")));

    // Days that are counted, with and without the 29th of February, and times on other days.
    const plain = fromRule("", "<+01>-1:30<X+2>-2,J60/0,J300/0").?;
    const counted = fromRule("", "AAA-1:30BBB-2,59/0,300/-1").?;
    try expectEqual(5400, plain.offsetAt(testMoment("2028-02-29 22:29").number()));
    try expectEqual(7200, plain.offsetAt(testMoment("2028-02-29 22:30").number()));
    try expectEqual(5400, counted.offsetAt(testMoment("2028-02-28 22:29").number()));
    try expectEqual(7200, counted.offsetAt(testMoment("2028-02-28 22:30").number()));
    // Day 300 is the 27th of October in 2028, so it ends at 23 o'clock on the 26th there.
    try expectEqual(7200, counted.offsetAt(testMoment("2028-10-26 20:59").number()));
    try expectEqual(5400, counted.offsetAt(testMoment("2028-10-26 21:00").number()));
    for ([_][]const u8{ "", "CE-1", "CET", "CET-25", "CET-1CEST", "CET-1CEST,M3.5.0", "CET-1CEST,M13.5.0,M10.5.0", "CET-1CEST,M3.6.0,M10.5.0", "CET-1CEST,M3.5.0,M10.5.0/3x", "CET-1CEST,J0,J5", "<CET-1", "CET-1CEST,366,5" }) |text| try expectEqual(null, fromRule("", text));

    // The system knows it on every day, and there and back it is the same.
    const start = testMoment("2026-01-01 12:00").number();
    for (0..365) |i| {
        const m = Moment.fromNumber(start + @as(i64, @intCast(i)) * Time.day).?;
        try expectEqual(m, user.toUtc(user.fromUtc(m).?).?);
    }
}

test parse {
    const gpa = std.testing.allocator;
    // The old part with nothing in it, and then two changes.
    const zero = "\x00\x00\x00\x00";
    const good = "TZif2" ++ zero ++ zero ++ zero ++ "\x00\x00\x00" ++ zero ++ zero ++ zero ++ zero ++ zero ++ zero ++
        "TZif2" ++ zero ++ zero ++ zero ++ "\x00\x00\x00" ++ zero ++ zero ++ zero ++ "\x00\x00\x00\x02" ++ "\x00\x00\x00\x02" ++ "\x00\x00\x00\x04" ++
        "\x00\x00\x00\x00\x00\x00\x00\x00" ++ "\x00\x00\x00\x00\x00\x00\x0e\x10" ++ "\x01\x00" ++
        "\x00\x00\x0e\x10\x00\x00" ++ "\x00\x00\x1c\x20\x01\x00" ++ "ABC\x00" ++ "\nABC-3\n";
    var z = try parse(gpa, "ABC", good);
    defer z.deinit(gpa);
    // In 1970: one hour before it, then two, then one again, and at last what the rule says.
    try std.testing.expectEqual(3600, z.offsetAt(epoch - 1));
    try std.testing.expectEqual(7200, z.offsetAt(epoch));
    try std.testing.expectEqual(7200, z.offsetAt(epoch + 3599));
    try std.testing.expectEqual(10800, z.offsetAt(epoch + 3600));
    // Cut off anywhere, or with any byte changed, it may be bad, but nothing worse.
    for (0..good.len) |n| try std.testing.expectError(error.BadZone, parse(gpa, "", good[0..n]));
    for (0..good.len) |i| for ([_]u8{ 0, 1, 0x7f, 0xff }) |c| {
        var bytes = good.*;
        bytes[i] = c;
        var other = parse(gpa, "", &bytes) catch continue;
        defer other.deinit(gpa);
        _ = other.offsetAt(epoch);
    };
}

test load {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    for ([_][]const u8{ "", "/etc/passwd", "../zoneinfo/UTC", "Europe/../UTC", "Europe//Berlin", "Nowhere/Nothing", "Europe" }) |name|
        try std.testing.expectError(error.NoSuchZone, load(gpa, io, name));
    // Not all systems have them.
    var z = load(gpa, io, "Europe/Berlin") catch return error.SkipZigTest;
    defer z.deinit(gpa);
    const rule = fromRule("", "CET-1CEST,M3.5.0,M10.5.0/3").?;
    const start = testMoment("2020-01-01 00:00").number();
    for (0..40 * 366) |i| {
        const at = start + @as(i64, @intCast(i)) * Time.day;
        try std.testing.expectEqual(rule.offsetAt(at), z.offsetAt(at));
    }
}
