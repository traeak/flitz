// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Tells a program some time before something begins. It has the same source as a Planner, and looks at the "reminders" of all entries,
//! but it needs no window. What is told, and how, is up to the program.
//!
//!     var reminders: calendar.Reminders = .init(tell, &plan);
//!     defer reminders.deinit();
//!     try reminders.setSource(source);
//!
//! Tasks can be in the source, too, see ics.Task.reminderEntry().
//!
//! It only works while the program runs, but it can catch up, see toldUntil().

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const Date = flitz.Date;
const Moment = @import("Moment.zig");
const Planner = @import("Planner.zig");
const Time = flitz.Time;
const Zone = @import("Zone.zig");
const Reminders = @This();

const Error = flitz.Widget.Error;

/// Change these for another language.
pub const Texts = struct {
    none: []const u8 = "Never",
    at_start: []const u8 = "When it begins",
    /// For a task.
    at_due: []const u8 = "When it is due",
    /// Behind "10 minutes".
    before: []const u8 = "before",
    after: []const u8 = "after it begins",
    after_due: []const u8 = "after it is due",
    /// If it is only one, and if there are more.
    one: [4][]const u8 = .{ "week", "day", "hour", "minute" },
    several: [4][]const u8 = .{ "weeks", "days", "hours", "minutes" },
    /// For whole days, with a time behind each of them. The last two are behind "3 days".
    on_day: []const u8 = "On the day at",
    day_before: []const u8 = "The day before at",
    before_at: []const u8 = "before at",
    after_at: []const u8 = "later at",
};
pub var texts: Texts = .{};

/// Something begins soon.
pub const Due = struct {
    /// Its number in the source.
    entry: usize,
    /// If it repeats: which one, by the day on which it begins in its own zone.
    occurrence: ?Date,
    /// By the clocks of the user.
    start: Moment,
    end: Moment,
    all_day: bool,
    /// Which one of the reminders it is. Null if it was put off, see again().
    minutes: ?i32,
    /// When it had to be told, in UTC. This is some time ago if the computer was asleep or the program did not run.
    at: Moment,
};

/// Gets all that is due now, the earliest first. The list is gone afterwards. It may change the entries, open a dialog, and also
/// end the reminders.
pub const Function = *const fn (context: ?*anyopaque, due: []const Due) void;

/// The computer may sleep, or somebody may set its clock, so it looks at that at least so often, in seconds.
const patience = 60;
/// What had to be told longer ago than this is not told any more.
const longest = 31 * Time.day;

function: Function,
context: ?*anyopaque,
source: ?Planner.Source = null,
/// The time in UTC, for a program that does not want to wait for it. Call look() after setting it. Null for the time that it is.
now: ?Moment = null,
/// All up to then was told, in UTC. If it is null that is when it gets its first source.
told: ?Moment = null,
/// When it has to tell something again, as with Moment.number().
next: ?i64 = null,
/// "next" is for the entries as they are.
is_known: bool = false,

/// It must not move after setSource().
pub fn init(function: Function, context: ?*anyopaque) Reminders {
    return .{ .function = function, .context = context };
}

pub fn deinit(r: *Reminders) void {
    app.removeTimeout(r.timeout());
    r.* = undefined;
}

/// Asks for all entries as soon as the program waits, and then only after entriesChanged() and when something was due.
pub fn setSource(r: *Reminders, to: ?Planner.Source) Error!void {
    _ = r.toldUntil();
    r.source = to;
    r.is_known = false;
    try r.wakeIn(0);
}

/// Call this after changing them. If it is too late for the reminder of a new one it is not told.
pub fn entriesChanged(r: *Reminders) Error!void {
    try r.setSource(r.source);
}

/// For "again" of the entry, if the user wants to be told once more after so many minutes from now, but at least one. Then call
/// entriesChanged(). The number of the entry may be another one by then, so look for it in a different way.
pub fn again(r: *const Reminders, due: Due, minutes: u31) Planner.Again {
    const now = r.present();
    return .{ .at = now.addMinutes(@max(1, minutes)) orelse now, .occurrence = due.occurrence };
}

/// All up to this time was told, in UTC. A program can store it, and set "told" to it before setSource() the next time. Then it is
/// told at once what was due meanwhile, but only the last one for each entry, and nothing that is older than a month.
pub fn toldUntil(r: *Reminders) Moment {
    const now = r.present();
    const told = r.told orelse now;
    // Unless something is due right now, or it did not look yet.
    const is_all = r.is_known and if (r.next) |n| now.number() < n else true;
    r.told = if (wasSetBack(told, now) or is_all and told.before(now)) now else told;
    return r.told.?;
}

/// Somebody has set the clock to an earlier time. A second or so does not count, or else it would tell the same again.
fn wasSetBack(told: Moment, now: Moment) bool {
    return now.number() + patience < told.number();
}

fn present(r: *const Reminders) Moment {
    return r.now orelse Zone.utc.now();
}

/// Tells what is due. It does this by itself.
pub fn look(r: *Reminders) Error!void {
    const s = r.source orelse return;
    const now = r.present().number();
    const told = if (r.told) |t| (if (wasSetBack(t, r.present())) now else t.number()) else now;
    const from = @max(told, now - longest);
    // Also if this goes wrong.
    try r.wakeIn(patience);
    var all: std.ArrayList(Due) = .empty;
    defer all.deinit(app.gpa);
    var next: ?i64 = null;
    for (0..s.vtable.count(s.context)) |i| {
        const e = try s.vtable.entry(s.context, i);
        var last: ?Found = null;
        for (e.reminders) |minutes| {
            var after = from;
            while (firstAfter(e, minutes, after)) |f| {
                if (now < f.at) {
                    next = @min(next orelse f.at, f.at);
                    break;
                }
                if (last == null or last.?.at < f.at) last = f;
                after = f.at;
            }
        }
        if (putOff(e)) |f| {
            if (now < f.at) {
                next = @min(next orelse f.at, f.at);
            } else if (from < f.at and (last == null or last.?.at < f.at)) last = f;
        }
        if (last) |f| if (dueOf(e, i, f)) |d| try all.append(app.gpa, d);
    }
    r.told = Moment.fromNumber(@max(told, now));
    r.next = next;
    r.is_known = true;
    if (next == null) app.removeTimeout(r.timeout()) else try r.wait();
    if (all.items.len == 0) return;
    std.mem.sort(Due, all.items, {}, isEarlier);
    // Nothing may come after this.
    r.function(r.context, all.items);
}

fn isEarlier(_: void, a: Due, b: Due) bool {
    return a.at.before(b.at);
}

const Found = struct { day: Date, minutes: ?i32, at: i64 };

/// What the user wants to be told again, if it is still there.
fn putOff(e: Planner.Entry) ?Found {
    const a = e.again orelse return null;
    var day = e.start.date;
    if (e.repeat) |*r| {
        day = a.occurrence orelse day;
        if (!r.includes(e.start.date, day)) return null;
    }
    return .{ .day = day, .minutes = null, .at = a.at.number() };
}

fn zoneOf(e: Planner.Entry) *const Zone {
    return if (e.all_day) &Zone.user else e.zone orelse &Zone.user;
}

/// The first time after this one, in UTC, at which it has to be told.
fn firstAfter(e: Planner.Entry, minutes: i32, after: i64) ?Found {
    var from = e.start.date;
    if (e.repeat != null) {
        // One day earlier, as the clocks may be put forward or back meanwhile.
        const near = after + @as(i64, minutes) * 60 - Time.day;
        if (0 <= near) {
            const m = Moment.fromNumber(near) orelse return null;
            const here = zoneOf(e).fromUtc(m) orelse return null;
            if (from.before(here.date)) from = here.date;
        }
    }
    while (true) {
        const day = if (e.repeat) |*r| r.next(e.start.date, from) orelse return null else e.start.date;
        const at = timeFor(e, day, minutes) orelse return null;
        if (after < at) return .{ .day = day, .minutes = minutes, .at = at };
        if (e.repeat == null) return null;
        from = day.addDays(1) orelse return null;
    }
}

/// The day before is at the same time by the clocks, but an hour is always as long.
fn timeFor(e: Planner.Entry, day: Date, minutes: i32) ?i64 {
    const start: Moment = .{ .date = day, .time = if (e.all_day) .{} else e.start.time };
    const zone = zoneOf(e);
    if (e.all_day or @mod(minutes, 24 * 60) == 0) {
        const m = zone.toUtc(start.addMinutes(-@as(i64, minutes)) orelse return null) orelse return null;
        return m.number();
    }
    const m = zone.toUtc(start) orelse return null;
    return m.number() - @as(i64, minutes) * 60;
}

fn dueOf(e: Planner.Entry, index: usize, f: Found) ?Due {
    const zone = zoneOf(e);
    const days = f.day.number() - e.start.date.number();
    const start: Moment = .{ .date = f.day, .time = e.start.time };
    const end: Moment = .{ .date = e.end.date.addDays(days) orelse e.end.date, .time = e.end.time };
    return .{
        .entry = index,
        .occurrence = if (e.repeat == null) null else f.day,
        .start = zone.convert(start, &Zone.user) orelse start,
        .end = zone.convert(end, &Zone.user) orelse end,
        .all_day = e.all_day,
        .minutes = f.minutes,
        .at = Moment.fromNumber(f.at) orelse return null,
    };
}

fn timeout(r: *Reminders) app.Callback {
    return .{ .function = timePassed, .data = r };
}

fn wakeIn(r: *Reminders, seconds: f64) Error!void {
    app.removeTimeout(r.timeout());
    try app.addTimeout(seconds, r.timeout());
}

/// Until the next one is due, but not longer than its patience.
fn wait(r: *Reminders) Error!void {
    var seconds: f64 = patience;
    if (r.now == null) {
        const ns = std.Io.Clock.real.now(app.io).nanoseconds;
        const left = @as(i96, r.next.? - Zone.epoch) * std.time.ns_per_s - ns;
        seconds = @min(seconds, @max(0, @as(f64, @floatFromInt(left)) / std.time.ns_per_s));
    }
    try r.wakeIn(seconds);
}

fn timePassed(data: ?*anyopaque) void {
    const r: *Reminders = @ptrCast(@alignCast(data.?));
    r.pass() catch |err| app.fail(err);
}

fn pass(r: *Reminders) Error!void {
    const now = r.present();
    const is_early = r.is_known and if (r.next) |n| now.number() < n else false;
    if (!is_early or wasSetBack(r.told.?, now)) return r.look();
    _ = r.toldUntil();
    try r.wait();
}

/// Such as "10 minutes before", or for whole days "The day before at 09:00". See Planner.Entry.reminders.
pub fn describe(to: *std.Io.Writer, minutes: i32, all_day: bool) std.Io.Writer.Error!void {
    return describeWith(to, minutes, all_day, texts.at_start, texts.after);
}

/// The same before a task is due.
pub fn describeDue(to: *std.Io.Writer, minutes: i32, all_day: bool) std.Io.Writer.Error!void {
    return describeWith(to, minutes, all_day, texts.at_due, texts.after_due);
}

fn describeWith(to: *std.Io.Writer, minutes: i32, all_day: bool, at: []const u8, after: []const u8) std.Io.Writer.Error!void {
    const later = -@as(i64, minutes);
    if (all_day) {
        const days = @divFloor(later, 24 * 60);
        const many = @abs(days);
        switch (days) {
            0 => try to.writeAll(texts.on_day),
            -1 => try to.writeAll(texts.day_before),
            else => try to.print("{d} {s} {s}", .{ many, if (many == 1) texts.one[1] else texts.several[1], if (days < 0) texts.before_at else texts.after_at }),
        }
        var buffer: [11]u8 = undefined;
        const time = Time.fromNumber(@intCast(@mod(later, 24 * 60) * 60)).?;
        return to.print(" {s}", .{time.write(&buffer, false)});
    }
    if (minutes == 0) return to.writeAll(at);
    const n = @abs(later);
    // The largest one that fits.
    const units = [4]u32{ 7 * 24 * 60, 24 * 60, 60, 1 };
    const i = for (units, 0..) |u, i| {
        if (n % u == 0) break i;
    } else unreachable;
    const many = n / units[i];
    try to.print("{d} {s} {s}", .{ many, if (many == 1) texts.one[i] else texts.several[i], if (later < 0) texts.before else after });
}
