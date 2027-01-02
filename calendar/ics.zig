// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Appointments and tasks from other programs and for them, in files that end in ".ics", see RFC 5545.
//!
//!     var file = try calendar.ics.parse(gpa, bytes, &zones);
//!     defer file.deinit();
//!     for (file.events) |event| ...;
//!     try calendar.ics.write(gpa, io, writer, events, .{});
//!
//! What is not understood here is kept as it is, so that a file can be written again without losing it.

const std = @import("std");
const flitz = @import("flitz");
const Date = flitz.Date;
const Moment = @import("Moment.zig");
const Planner = @import("Planner.zig");
const Repeat = @import("Repeat.zig");
const Time = flitz.Time;
const Zone = @import("Zone.zig");
const ZoneList = @import("ZoneList.zig");
const Allocator = std.mem.Allocator;
const eqlName = std.ascii.eqlIgnoreCase;

/// The first ones are as in Planner.Entry.
pub const Event = struct {
    start: Moment,
    end: Moment,
    all_day: bool = false,
    repeat: ?Repeat = null,
    /// Null for times that are the same wherever the user is, and for whole days.
    zone: ?*const Zone = null,
    /// In one line.
    name: []const u8 = "",
    /// This one may have several lines.
    about: []const u8 = "",
    place: []const u8 = "",
    /// Null if the file does not say it. Then it may be that of the whole calendar, see File.color.
    color: ?flitz.Color = null,
    /// Stays the same as long as it is the same appointment, also in other programs. If empty, write() makes one, but then it
    /// is another one each time.
    uid: []const u8 = "",
    /// It is instead of the one that began then, by the clocks of its own zone, among those of the event with the same uid. That
    /// one has the day in "except".
    occurrence: ?Moment = null,
    /// It is also instead of all those after "occurrence". Nothing else here does that, but write() says it again.
    and_later: bool = false,
    /// If it has a zone that nobody knows. Its times are by the clocks there, but "zone" is null.
    zone_name: []const u8 = "",
    /// It happens on more days than those that are known here, as a Repeat cannot say all that a file can. The rule is in
    /// "other", and is written again unless "repeat" is set.
    repeats_more: bool = false,
    /// How many minutes before the start, see Planner.Entry.reminders. These are from the alarms that show or play something at such a
    /// time. The alarms are in "other", too, with all that is not known here, and write() leaves out those that are not in this list
    /// any more.
    reminders: []const i32 = &.{},
    /// All that has no field here, such as alarms and guests, with a "\n" between the lines.
    other: []const u8 = "",
};

/// Something to do. Fields that are as in an Event say nothing here.
pub const Task = struct {
    /// Null if it can begin at any time.
    start: ?Moment = null,
    /// Null if it can wait. For whole days it is this day itself, until its end.
    due: ?Moment = null,
    /// These two are days, without a time.
    all_day: bool = false,
    zone: ?*const Zone = null,
    zone_name: []const u8 = "",
    state: State = .open,
    /// In UTC. Only written if it is done. Null if nobody knows.
    done_at: ?Moment = null,
    /// How much of it is done, up to 100. For those that are done it is always written as 100.
    percent: u8 = 0,
    /// From 1, which is the most important, to 9. With 0 it has none.
    priority: u8 = 0,
    name: []const u8 = "",
    about: []const u8 = "",
    place: []const u8 = "",
    color: ?flitz.Color = null,
    /// Several can have the same one, for single days of a task that repeats.
    uid: []const u8 = "",
    /// When it has to be done again. The first day is that of the start, or when it is due if it has none. See finish().
    repeat: ?Repeat = null,
    /// As in an event, also if it has no date from which a rule could count.
    repeats_more: bool = false,
    /// How many minutes before it is due, or before the start if it has only that.
    reminders: []const i32 = &.{},
    other: []const u8 = "",

    pub const State = enum { open, started, done, canceled };

    /// This one is done now. If it repeats it goes on to the next one, see next(), and returns true. Else it is done.
    pub fn finish(t: *Task, io: std.Io, from: ?Date) bool {
        t.* = t.next(from) orelse {
            t.setDone(io, true);
            return false;
        };
        return true;
    }

    /// The same task when it has to be done the next time: with later dates, and open. Those that are due before "from" are left out,
    /// so with the day of today nobody has to catch up. Null if it does not repeat, or not any more, or in a way that is not known here.
    pub fn next(t: Task, from: ?Date) ?Task {
        const r = t.repeat orelse return null;
        const first = t.firstDate() orelse return null;
        const span = if (t.due) |m| m.date.number() - first.number() else 0;
        var earliest = first.addDays(1) orelse return null;
        if (from) |day| if (day.addDays(-span)) |d| {
            if (earliest.before(d)) earliest = d;
        };
        const rest = r.rest(first, earliest) orelse return null;
        var to = t.later(rest.first.number() - first.number()) orelse return null;
        to.repeat = rest.repeat;
        to.state = .open;
        to.done_at = null;
        to.percent = 0;
        return to;
    }

    /// The user has moved it in a planner, see Planner.Source.VTable.change: this is when it is due then, or when it can begin if it has only
    /// that. The start keeps its distance. If it repeats all of them move, and the days that are left out are allocated. If it has no date
    /// it is due then, and does not repeat. False if it stays, at the end of time.
    pub fn moveTo(t: *Task, arena: Allocator, when: Planner.When) error{OutOfMemory}!bool {
        const at = t.due orelse t.start orelse {
            t.due = if (when.all_day) .{ .date = when.start.date } else when.start;
            t.all_day = when.all_day;
            t.zone = if (when.all_day) null else when.zone;
            t.repeat = null;
            return true;
        };
        const from: Moment = .{ .date = when.occurrence orelse at.date, .time = at.time };
        const by = if (t.all_day or when.all_day)
            @as(i64, when.start.date.number() - from.date.number()) * Time.day
        else
            when.start.number() - from.number();
        var to = t.*;
        to.all_day = when.all_day;
        for ([_]*?Moment{ &to.start, &to.due }) |one| if (one.*) |*m| {
            m.* = Moment.fromNumber(m.number() + by) orelse return false;
            if (t.all_day or when.all_day) m.time = .{};
        };
        if (!when.all_day) (if (to.due) |*m| m else &to.start.?).time = when.start.time;
        if (t.repeat) |r| {
            const first = t.firstDate().?;
            const rest = try r.moved(arena, first, to.firstDate().?.number() - first.number()) orelse return false;
            to.repeat = rest.repeat;
        }
        t.* = to;
        return true;
    }

    /// It only has to be done some time, and is not in a planner any more, such as after the user has dragged it to a list. So it does not
    /// repeat, and has no reminders.
    pub fn removeDate(t: *Task) void {
        t.start = null;
        t.due = null;
        t.all_day = false;
        t.zone = null;
        t.zone_name = "";
        t.repeat = null;
        t.reminders = &.{};
    }

    /// Without the one of this day, which is over or a task of its own now. If that is the first one it goes on to the next. Null if no
    /// other is left. The days that are left out are allocated.
    pub fn without(t: Task, arena: Allocator, day: Date) error{OutOfMemory}!?Task {
        const r = t.repeat orelse return null;
        const first = t.firstDate() orelse return null;
        const start = r.next(first, first) orelse return null;
        if (start.eql(day)) return t.next(null);
        var to = t;
        to.repeat.?.except = try std.mem.concat(arena, Date, &.{ r.except, &.{day} });
        return to;
    }

    /// On which its rule depends.
    fn firstDate(t: Task) ?Date {
        const m = t.start orelse t.due orelse return null;
        return m.date;
    }

    fn later(t: Task, days: i32) ?Task {
        var to = t;
        for ([_]*?Moment{ &to.start, &to.due }) |one| if (one.*) |*m| {
            m.date = m.date.addDays(days) orelse return null;
        };
        return to;
    }

    /// It is for a single day of another one that repeats, with the same uid.
    pub fn isInstead(t: Task) bool {
        return Writer.hasOutermost(t.other, "RECURRENCE-ID");
    }

    /// It and all others are done now, or not any more. For only this one see finish().
    pub fn setDone(t: *Task, io: std.Io, done: bool) void {
        if (done == (t.state == .done)) return;
        t.state = if (done) .done else .open;
        t.done_at = if (done) now(io) else null;
        t.percent = if (done) 100 else 0;
    }

    /// For the source of a Planner, of Reminders, or of both. The entry begins and ends when the task is due, or when it can begin if it
    /// has only that. In a planner it has a box for finish() or setDone(), and when it is dragged there is moveTo(). It is hidden if it has no date
    /// or is canceled. If the task is done or canceled, or has no date, there is nothing to tell,
    /// also not what the user has put off; "again" is for that. If it repeats the later ones are shown and told, too, also while this one is not done. But if it
    /// begins on another day than it is due it is only this one until finish().
    pub fn entry(t: Task, again: ?Planner.Again) Planner.Entry {
        const at = t.due orelse t.start;
        const is_told = at != null and (t.state == .open or t.state == .started);
        const when: Moment = at orelse .{ .date = .{ .year = 1970, .month = 1, .day = 1 } };
        return .{
            .start = when,
            .end = when,
            // Without a date there is no time either, so if it is dragged from elsewhere it is for a whole day first.
            .all_day = t.all_day or at == null,
            .repeat = if (at == null) null else if (when.date.eql(t.firstDate() orelse when.date)) t.repeat else null,
            .zone = t.zone,
            .name = t.name,
            .about = t.about,
            .place = t.place,
            .color = t.color,
            .reminders = if (is_told) t.reminders else &.{},
            .again = if (is_told) again else null,
            .check = t.state == .done,
            .hidden = at == null or t.state == .canceled,
        };
    }

    /// What the reminders are relative to.
    fn anchor(t: Task) Alarms.Anchor {
        if (t.due != null) return if (t.start != null) .due else .only_due;
        return if (t.start != null) .start else .nothing;
    }
};

pub const File = struct {
    arena: std.heap.ArenaAllocator,
    /// Of the whole calendar.
    name: []const u8 = "",
    /// Of the whole calendar, too, for the events without one of their own.
    color: ?flitz.Color = null,
    events: []Event = &.{},
    /// Also those that are done or canceled.
    tasks: []Task = &.{},
    /// How many events and tasks could not be read, as a time in them is none, or as they have no start or no end of their text. A
    /// task needs no start.
    skipped: usize = 0,
    /// How many of the events and tasks have an end or a length that could not be read. They are here without it.
    without_end: usize = 0,
    /// How many events were canceled. These are not in "events".
    canceled: usize = 0,

    pub fn deinit(f: *File) void {
        f.arena.deinit();
        f.* = undefined;
    }
};

// Reading

/// The events do not need the bytes afterwards. Their zones are in the list and stay as long as it does: those of the system if it
/// knows the name, and else what the file says about them.
pub fn parse(gpa: Allocator, bytes: []const u8, zones: *ZoneList) error{ OutOfMemory, NotACalendar }!File {
    var file: File = .{ .arena = .init(gpa) };
    errdefer file.arena.deinit();
    var scratch: std.heap.ArenaAllocator = .init(gpa);
    defer scratch.deinit();
    var p: Parser = .{ .arena = file.arena.allocator(), .scratch = scratch.allocator(), .zones = zones };
    try p.readLines(bytes);
    try p.read(&file);
    return file;
}

/// One without the line breaks in it: NAME;PARAMETER=VALUE:VALUE
const Line = struct {
    name: []const u8,
    parameters: []const u8,
    value: []const u8,
    whole: []const u8,

    fn init(whole: []const u8) ?Line {
        const colon = findOutside(whole, 0, ':') orelse return null;
        const end = @min(colon, findOutside(whole, 0, ';') orelse colon);
        return .{ .name = whole[0..end], .parameters = whole[@min(end + 1, colon)..colon], .value = whole[colon + 1 ..], .whole = whole };
    }

    fn is(l: Line, name: []const u8) bool {
        return eqlName(l.name, name);
    }

    fn begins(l: Line, name: []const u8) bool {
        return l.is("BEGIN") and eqlName(std.mem.trim(u8, l.value, " "), name);
    }

    fn ends(l: Line, name: []const u8) bool {
        return l.is("END") and eqlName(std.mem.trim(u8, l.value, " "), name);
    }

    fn parameter(l: Line, name: []const u8) ?[]const u8 {
        var from: usize = 0;
        while (from < l.parameters.len) {
            const end = findOutside(l.parameters, from, ';') orelse l.parameters.len;
            const one = l.parameters[from..end];
            from = end + 1;
            const equals = std.mem.indexOfScalar(u8, one, '=') orelse continue;
            if (eqlName(one[0..equals], name)) return std.mem.trim(u8, one[equals + 1 ..], "\"");
        }
        return null;
    }
};

/// Not between quotation marks.
fn findOutside(text: []const u8, from: usize, wanted: u8) ?usize {
    var quoted = false;
    for (text[from..], from..) |c, i| {
        if (c == '"') quoted = !quoted;
        if (c == wanted and !quoted) return i;
    }
    return null;
}

/// A time as it is written, before anybody knows where that is.
const Stamp = struct {
    moment: Moment,
    kind: enum { date, local, utc },

    fn parse(text: []const u8) ?Stamp {
        const t = std.mem.trim(u8, text, " ");
        if (t.len < 8) return null;
        const date = Date.init(digits(t[0..4]) orelse return null, digits(t[4..6]) orelse return null, digits(t[6..8]) orelse return null) orelse return null;
        if (t.len == 8) return .{ .moment = .{ .date = date }, .kind = .date };
        const is_utc = t.len == 16 and (t[15] == 'Z' or t[15] == 'z');
        if (t.len != 15 and !is_utc or t[8] != 'T' and t[8] != 't') return null;
        const seconds = digits(t[13..15]) orelse return null;
        // There may be a leap second.
        const time = Time.init(digits(t[9..11]) orelse return null, digits(t[11..13]) orelse return null, if (seconds == 60) 59 else seconds) orelse return null;
        return .{ .moment = .{ .date = date, .time = time }, .kind = if (is_utc) .utc else .local };
    }
};

fn digits(text: []const u8) ?u16 {
    for (text) |c| if (!std.ascii.isDigit(c)) return null;
    return std.fmt.parseInt(u16, text, 10) catch null;
}

/// Where a time is meant.
const Place = struct {
    zone: ?*const Zone = null,
    zone_name: []const u8 = "",
};

/// The same time by the clocks of another place. If one of them is nowhere they are the same.
fn moved(m: Moment, from: ?*const Zone, to: ?*const Zone) Moment {
    return (from orelse return m).convert(m, to orelse return m) orelse m;
}

const Parser = struct {
    arena: Allocator,
    /// For what is only needed here.
    scratch: Allocator,
    zones: *ZoneList,
    lines: []const Line = &.{},
    /// For each line that begins something the one that ends it, and 0 if there is none.
    ends: []usize = &.{},
    /// Where the lines about a zone begin.
    definitions: std.StringHashMapUnmanaged(usize) = .empty,
    known: std.StringHashMapUnmanaged(?*const Zone) = .empty,

    /// A line break before a space or a tab does not count, wherever it is, also within a character.
    fn readLines(p: *Parser, bytes: []const u8) error{ OutOfMemory, NotACalendar }!void {
        const text = std.mem.cutPrefix(u8, bytes, "\u{feff}") orelse bytes;
        const all = try p.arena.alloc(u8, text.len);
        var lines: std.ArrayList(Line) = .empty;
        var i: usize = 0;
        var n: usize = 0;
        var start: usize = 0;
        while (i <= text.len) : (i += 1) {
            if (i < text.len and text[i] != '\n' and text[i] != '\r') {
                all[n] = text[i];
                n += 1;
                continue;
            }
            // Some have two "\r" before the "\n".
            while (i + 1 < text.len and text[i] == '\r' and (text[i + 1] == '\n' or text[i + 1] == '\r')) i += 1;
            if (i + 1 < text.len and (text[i + 1] == ' ' or text[i + 1] == '\t')) {
                i += 1;
                continue;
            }
            if (Line.init(all[start..n])) |line| try lines.append(p.scratch, line);
            start = n;
        }
        p.lines = lines.items;
        p.ends = try p.scratch.alloc(usize, p.lines.len);
        @memset(p.ends, 0);
        var begun: std.ArrayList(usize) = .empty;
        for (p.lines, 0..) |line, end| {
            if (line.is("BEGIN")) try begun.append(p.scratch, end);
            if (!line.is("END")) continue;
            const begin = begun.pop() orelse continue;
            if (line.ends(std.mem.trim(u8, p.lines[begin].value, " "))) p.ends[begin] = end;
        }
        for (p.lines) |line| {
            if (line.begins("VCALENDAR")) return;
        }
        return error.NotACalendar;
    }

    /// The index of the line that ends what begins there, or null if there is none.
    fn endOf(p: *const Parser, begin: usize) ?usize {
        return if (p.ends[begin] == 0) null else p.ends[begin];
    }

    fn read(p: *Parser, file: *File) error{OutOfMemory}!void {
        // They may be after the events.
        for (p.lines, 0..) |line, i| if (line.begins("VTIMEZONE")) {
            for (p.lines[i + 1 ..]) |other| {
                if (other.is("BEGIN") or other.is("END")) break;
                if (other.is("TZID")) try p.definitions.put(p.scratch, try unescaped(p.scratch, other.value, false), i);
            }
        };
        var found: std.ArrayList(Found) = .empty;
        var tasks: std.ArrayList(Task) = .empty;
        var i: usize = 0;
        while (i < p.lines.len) : (i += 1) {
            const line = p.lines[i];
            if (line.is("X-WR-CALNAME") or line.is("NAME") and file.name.len == 0) file.name = try unescaped(p.arena, line.value, false);
            if (line.is("X-APPLE-CALENDAR-COLOR") or line.is("COLOR") and file.color == null) file.color = colorOf(line) orelse file.color;
            if (!line.is("BEGIN") or line.begins("VCALENDAR")) continue;
            const is_event = line.begins("VEVENT");
            const is_task = line.begins("VTODO");
            const end = p.endOf(i) orelse {
                if (is_event or is_task) file.skipped += 1;
                continue;
            };
            if (is_event) if (try p.readEvent(p.lines[i + 1 .. end])) |one| {
                if (one.canceled) file.canceled += 1 else if (one.without_end) file.without_end += 1;
                try found.append(p.scratch, one);
            } else {
                file.skipped += 1;
            };
            if (is_task) if (try p.readTask(p.lines[i + 1 .. end])) |one| {
                if (one.due == null and hasBadDuration(p.lines[i + 1 .. end])) file.without_end += 1;
                try tasks.append(p.arena, one);
            } else {
                file.skipped += 1;
            };
            i = end;
        }
        file.tasks = tasks.items;
        file.events = try p.link(found.items);
    }

    fn hasBadDuration(lines: []const Line) bool {
        var it: Outermost = .{ .lines = lines };
        return while (it.next()) |line| {
            if (line.is("DURATION") and parseDuration(line.value) == null) break true;
        } else false;
    }

    const Found = struct {
        event: Event,
        canceled: bool,
        /// Its end is none.
        without_end: bool = false,
        /// The one that it is instead of is only written as a day.
        only_day: bool = false,
        /// Its "occurrence" is by the clocks there, also if the event has no zone.
        occurrence_zone: ?*const Zone = null,
    };

    fn readEvent(p: *Parser, lines: []const Line) error{OutOfMemory}!?Found {
        // The rest depends on these.
        var start: ?Stamp = null;
        var where: Place = .{};
        var it: Outermost = .{ .lines = lines };
        while (it.next()) |line| if (line.is("DTSTART")) {
            start = Stamp.parse(line.value) orelse return null;
            where = try p.placeOf(line, start.?);
        };
        const first = start orelse return null;
        const all_day = first.kind == .date;
        var found: Found = .{ .event = .{ .start = first.moment, .end = first.moment, .all_day = all_day, .zone = where.zone, .zone_name = where.zone_name }, .canceled = false };
        const e = &found.event;
        if (all_day) e.end.date = e.end.date.addDays(1) orelse return null;

        var rule: ?[]const u8 = null;
        var is_plain = true;
        it = .{ .lines = lines };
        while (it.next()) |line| {
            if (line.is("DTEND")) {
                const end = Stamp.parse(line.value) orelse {
                    found.without_end = true;
                    continue;
                };
                var m = end.moment;
                if (all_day) {
                    // The end is not in it, but some write the same day.
                    if (m.time.number() != 0) m = .{ .date = m.date.addDays(1) orelse m.date };
                } else if (end.kind != .date) m = moved(m, (try p.placeOf(line, end)).zone, e.zone);
                if (e.start.before(m)) e.end = m;
            } else if (line.is("DURATION")) {
                const d = parseDuration(line.value) orelse {
                    found.without_end = true;
                    continue;
                };
                if (after(e.*, d)) |m| if (e.start.before(m)) {
                    e.end = m;
                };
            } else if (line.is("STATUS")) {
                found.canceled = eqlName(line.value, "CANCELLED");
            } else if (line.is("RECURRENCE-ID")) {
                const stamp = Stamp.parse(line.value) orelse continue;
                const zone = (try p.placeOf(line, stamp)).zone;
                e.occurrence = if (stamp.kind == .date) stamp.moment else moved(stamp.moment, zone, e.zone);
                found.only_day = stamp.kind == .date;
                found.occurrence_zone = e.zone orelse zone;
                // It is for all of the later ones, too.
                if (line.parameter("RANGE")) |range| {
                    e.repeats_more = true;
                    e.and_later = eqlName(range, "THISANDFUTURE");
                }
            } else if (line.is("RRULE")) {
                // There should be only one.
                if (rule != null) is_plain = false;
                rule = line.value;
            } else if (line.is("RDATE") or line.is("EXRULE")) {
                e.repeats_more = true;
            } else try p.readText(line, e);
        }

        if (rule) |text| {
            const r = if (is_plain) p.repeatOf(text, e.*) else null;
            if (r) |one| {
                const days = one.first.number() - e.start.date.number();
                e.start.date = one.first;
                e.end.date = e.end.date.addDays(days) orelse return null;
                e.repeat = one.repeat;
                const except = try p.readExcept(lines, e.*);
                if (e.repeat) |*to| to.except = except;
            } else {
                e.repeats_more = true;
                is_plain = false;
            }
        }
        e.other = try p.readOther(lines, &event_fields, !is_plain or rule == null);
        if (e.repeat != null and e.repeats_more) try p.keepOtherExcept(lines, e);
        e.reminders = try p.remindersOf(e.other, .start);
        return found;
    }

    /// What events and tasks have in the same way.
    fn readText(p: *Parser, line: Line, to: anytype) error{OutOfMemory}!void {
        if (line.is("SUMMARY")) {
            to.name = try unescaped(p.arena, line.value, false);
        } else if (line.is("DESCRIPTION")) {
            to.about = try unescaped(p.arena, line.value, true);
        } else if (line.is("LOCATION")) {
            to.place = try unescaped(p.arena, line.value, true);
        } else if (line.is("UID")) {
            to.uid = try unescaped(p.arena, line.value, false);
        } else if (line.is("COLOR")) to.color = colorOf(line) orelse to.color;
    }

    fn remindersOf(p: *Parser, other: []const u8, anchor: Alarms.Anchor) error{OutOfMemory}![]const i32 {
        var reminders: std.ArrayList(i32) = .empty;
        var alarms: Alarms = .{ .text = other, .anchor = anchor };
        while (alarms.next()) |alarm| if (alarm.minutes) |m| {
            if (std.mem.indexOfScalar(i32, reminders.items, m) == null) try reminders.append(p.arena, m);
        };
        return reminders.items;
    }

    fn readTask(p: *Parser, lines: []const Line) error{OutOfMemory}!?Task {
        var t: Task = .{};
        var start: ?Stamp = null;
        var due: ?Stamp = null;
        var start_place: Place = .{};
        var due_place: Place = .{};
        var duration: ?Duration = null;
        var has_state = false;
        var rule: ?[]const u8 = null;
        var is_plain = true;
        var it: Outermost = .{ .lines = lines };
        while (it.next()) |line| {
            if (line.is("DTSTART")) {
                start = Stamp.parse(line.value) orelse return null;
                start_place = try p.placeOf(line, start.?);
            } else if (line.is("DUE")) {
                due = Stamp.parse(line.value) orelse return null;
                due_place = try p.placeOf(line, due.?);
            } else if (line.is("DURATION")) {
                duration = parseDuration(line.value);
            } else if (line.is("STATUS")) {
                const names = [_][]const u8{ "NEEDS-ACTION", "IN-PROCESS", "COMPLETED", "CANCELLED" };
                for (names, std.enums.values(Task.State)) |name, state| if (eqlName(std.mem.trim(u8, line.value, " "), name)) {
                    t.state = state;
                    has_state = true;
                };
            } else if (line.is("COMPLETED")) {
                const stamp = Stamp.parse(line.value) orelse continue;
                t.done_at = moved(stamp.moment, (try p.placeOf(line, stamp)).zone, &Zone.utc);
            } else if (line.is("PERCENT-COMPLETE")) {
                t.percent = @intCast(@max(0, Rule.number(line.value, 100) orelse 0));
            } else if (line.is("PRIORITY")) {
                t.priority = @intCast(@max(0, Rule.number(line.value, 9) orelse 0));
            } else if (line.is("RRULE")) {
                if (rule != null) is_plain = false;
                rule = line.value;
            } else if (line.is("RDATE") or line.is("EXRULE")) {
                t.repeats_more = true;
            } else try p.readText(line, &t);
        }
        // Not all programs write a state.
        if (!has_state and (t.done_at != null or t.percent == 100)) t.state = .done;
        if (t.state == .done) t.percent = 100 else t.done_at = null;

        // Both should be days, or none. When it is due counts more.
        t.all_day = if (due orelse start) |stamp| stamp.kind == .date else false;
        if (!t.all_day) {
            // A rule is for the clocks where it begins.
            const place = if (start != null and start.?.kind != .date) start_place else due_place;
            t.zone = place.zone;
            t.zone_name = place.zone_name;
        }
        if (start) |s| t.start = if (t.all_day) .{ .date = s.moment.date } else if (s.kind == .date) s.moment else moved(s.moment, start_place.zone, t.zone);
        if (due) |d| {
            t.due = if (t.all_day) d.moment else moved(d.moment, due_place.zone, t.zone);
        } else if (duration) |d| if (t.start) |s| {
            t.due = after(.{ .start = s, .end = s, .zone = t.zone }, d);
            if (t.all_day) if (t.due) |*m| {
                m.time = .{};
            };
        };
        if (rule) |text| {
            const at = t.start orelse t.due;
            const r = if (at != null and is_plain) p.repeatOf(text, Writer.eventOf(t, at.?)) else null;
            if (r) |one| {
                t = t.later(one.first.number() - at.?.date.number()) orelse return null;
                t.repeat = one.repeat;
                const except = try p.readExcept(lines, Writer.eventOf(t, t.start orelse t.due.?));
                if (t.repeat) |*to| to.except = except;
            } else {
                t.repeats_more = true;
                is_plain = false;
            }
        }
        t.other = try p.readOther(lines, &task_fields, !is_plain or rule == null);
        t.reminders = try p.remindersOf(t.other, t.anchor());
        return t;
    }

    const RepeatFrom = struct { repeat: ?Repeat, first: Date };

    /// Null if a Repeat cannot say it.
    fn repeatOf(_: *Parser, text: []const u8, e: Event) ?RepeatFrom {
        var r = Rule.parse(text, e.start.date) orelse return null;
        if (r.until) |until| {
            if (until.kind == .utc and e.zone == null and 0 < e.zone_name.len) return null;
            const last = if (until.kind == .utc) moved(until.moment, &Zone.utc, e.zone) else until.moment;
            const too_late = !e.all_day and until.kind != .date and last.time.before(e.start.time);
            const day = if (too_late) last.date.addDays(-1) orelse return null else last.date;
            // It happens once then.
            if (day.before(r.first)) return .{ .repeat = null, .first = e.start.date };
            r.repeat.until = day;
        }
        return .{ .repeat = r.repeat, .first = r.first };
    }

    fn readExcept(p: *Parser, lines: []const Line, e: Event) error{OutOfMemory}![]const Date {
        var days: std.ArrayList(Date) = .empty;
        var it: Outermost = .{ .lines = lines };
        while (it.next()) |line| if (line.is("EXDATE")) {
            var values = std.mem.splitScalar(u8, line.value, ',');
            while (values.next()) |value| {
                const stamp = Stamp.parse(value) orelse continue;
                if (stamp.kind == .date or e.all_day) {
                    try days.append(p.arena, stamp.moment.date);
                    continue;
                }
                // There is none at another time.
                if (dayAt(e, moved(stamp.moment, (try p.placeOf(line, stamp)).zone, e.zone))) |day| try days.append(p.arena, day);
            }
        };
        return days.items;
    }

    /// Of the single days besides a rule. The line for the rule does not have them when it is written again.
    fn keepOtherExcept(p: *Parser, lines: []const Line, e: *Event) error{OutOfMemory}!void {
        var it: Outermost = .{ .lines = lines };
        while (it.next()) |line| if (line.is("EXDATE")) {
            var values = std.mem.splitScalar(u8, line.value, ',');
            while (values.next()) |value| {
                const stamp = Stamp.parse(value) orelse continue;
                if (stamp.kind == .date or e.all_day) continue;
                const m = moved(stamp.moment, (try p.placeOf(line, stamp)).zone, e.zone);
                if (dayAt(e.*, m) == null) try p.leaveOut(e, m);
            }
        };
    }

    /// For one that is not in "repeat", by the clocks of the event.
    fn leaveOut(p: *Parser, e: *Event, m: Moment) error{OutOfMemory}!void {
        var buffer: [16]u8 = undefined;
        const stamp = if (e.all_day) writeStamp(&buffer, m, .date) else if (e.zone) |z| writeStamp(&buffer, z.toUtc(m) orelse m, .utc) else writeStamp(&buffer, m, .local);
        // There cannot be any in a quoted one.
        const has_name = e.zone == null and 0 < e.zone_name.len and std.mem.indexOfScalar(u8, e.zone_name, '"') == null;
        const where = if (e.all_day) ";VALUE=DATE" else if (has_name) try std.fmt.allocPrint(p.arena, ";TZID=\"{s}\"", .{e.zone_name}) else "";
        e.other = try std.fmt.allocPrint(p.arena, "{s}{s}EXDATE{s}:{s}", .{ e.other, if (e.other.len == 0) "" else "\n", where, stamp });
    }

    const both_fields = [_][]const u8{ "DTSTART", "DURATION", "SUMMARY", "DESCRIPTION", "LOCATION", "UID", "DTSTAMP" };
    const event_fields = both_fields ++ [_][]const u8{ "DTEND", "RECURRENCE-ID" };
    const task_fields = both_fields ++ [_][]const u8{ "DUE", "STATUS", "COMPLETED", "PERCENT-COMPLETE", "PRIORITY" };

    /// All that has no field.
    fn readOther(p: *Parser, lines: []const Line, fields: []const []const u8, with_rule: bool) error{OutOfMemory}![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var depth: usize = 0;
        for (lines) |line| {
            if (line.is("END")) depth -|= 1;
            const is_inner = 0 < depth;
            if (line.is("BEGIN")) depth += 1;
            if (!is_inner) {
                const has_field = for (fields) |name| {
                    if (line.is(name)) break true;
                } else false;
                if (has_field or line.is("COLOR") and colorOf(line) != null) continue;
                if (!with_rule and (line.is("RRULE") or line.is("EXDATE"))) continue;
            }
            if (0 < out.items.len) try out.append(p.arena, '\n');
            const has_times = line.is("RDATE") or line.is("EXDATE") or line.is("RECURRENCE-ID");
            if (!is_inner and has_times and try p.writeInUtc(&out, line)) continue;
            try out.appendSlice(p.arena, line.whole);
        }
        return out.items;
    }

    /// The zone may have another name when it is written again. False if it stays as it is.
    fn writeInUtc(p: *Parser, out: *std.ArrayList(u8), line: Line) error{OutOfMemory}!bool {
        const name = line.parameter("TZID") orelse return false;
        const zone = try p.zoneOf(name) orelse return false;
        var values = std.mem.splitScalar(u8, line.value, ',');
        while (values.next()) |value| {
            const stamp = Stamp.parse(value) orelse return false;
            if (stamp.kind == .date) return false;
        }
        try out.appendSlice(p.arena, line.name);
        values.reset();
        var separator: u8 = ':';
        while (values.next()) |value| : (separator = ',') {
            const stamp = Stamp.parse(value).?;
            const m = if (stamp.kind == .utc) stamp.moment else zone.toUtc(stamp.moment) orelse stamp.moment;
            var buffer: [16]u8 = undefined;
            try out.append(p.arena, separator);
            try out.appendSlice(p.arena, writeStamp(&buffer, m, .utc));
        }
        return true;
    }

    /// Those that are instead of another one are left out there.
    fn link(p: *Parser, found: []Found) error{OutOfMemory}![]Event {
        var whole: std.StringHashMapUnmanaged(usize) = .empty;
        for (found, 0..) |f, i| if (f.event.occurrence == null and 0 < f.event.uid.len) try whole.put(p.scratch, f.event.uid, i);
        const except = try p.scratch.alloc(std.ArrayList(Date), found.len);
        @memset(except, .empty);
        for (found) |*f| {
            const e = &f.event;
            const i = whole.get(e.uid) orelse continue;
            const of = &found[i].event;
            var m = e.occurrence orelse continue;
            if (f.only_day) m.time = of.start.time else if (!of.all_day) m = moved(m, f.occurrence_zone, of.zone);
            const in_rule = if (of.repeat) |r| isIn(r, of.*, m) else false;
            if (if (of.repeat == null) of.repeats_more else !in_rule and hasDate(of.*, m)) {
                if (f.canceled) try p.leaveOut(of, m);
                // Without a zone it is by the clocks of the other one.
                if (e.zone == null and !f.only_day) e.occurrence = m;
                continue;
            }
            const r = of.repeat orelse continue;
            if (dayAt(of.*, m)) |day| m.date = day;
            if (except[i].items.len == 0) try except[i].appendSlice(p.arena, r.except);
            try except[i].append(p.arena, m.date);
            e.occurrence = if (of.all_day) .{ .date = m.date } else moved(.{ .date = m.date, .time = of.start.time }, of.zone, e.zone);
        }
        var events: std.ArrayList(Event) = .empty;
        for (found, except) |*f, days| {
            if (f.canceled) continue;
            if (0 < days.items.len) f.event.repeat.?.except = days.items;
            try events.append(p.arena, f.event);
        }
        return events.items;
    }

    fn placeOf(p: *Parser, line: Line, stamp: Stamp) error{OutOfMemory}!Place {
        if (stamp.kind == .date) return .{};
        if (stamp.kind == .utc) return .{ .zone = &Zone.utc };
        const name = line.parameter("TZID") orelse return .{};
        if (try p.zoneOf(name)) |zone| return .{ .zone = zone };
        return .{ .zone_name = try unescaped(p.arena, name, false) };
    }

    fn zoneOf(p: *Parser, name: []const u8) error{OutOfMemory}!?*const Zone {
        const known = try p.known.getOrPut(p.scratch, name);
        if (!known.found_existing) known.value_ptr.* = null;
        if (!known.found_existing) known.value_ptr.* = try p.findZone(name);
        return known.value_ptr.*;
    }

    fn findZone(p: *Parser, name: []const u8) error{OutOfMemory}!?*const Zone {
        for ([_][]const u8{ "UTC", "Etc/UTC" }) |utc| if (eqlName(name, utc)) return &Zone.utc;
        if (try p.zones.named(name)) |zone| return zone;
        // Some have more in front of it, as in "/example.com/2026a/Europe/Berlin".
        var rest = name;
        while (std.mem.indexOfScalar(u8, rest, '/')) |i| {
            rest = rest[i + 1 ..];
            if (std.mem.indexOfScalar(u8, rest, '/') == null) break;
            if (try p.zones.named(rest)) |zone| return zone;
        }
        // The name may mean something else in every file.
        const own = try unescaped(p.scratch, name, false);
        if (p.definitions.get(own)) |begin| if (p.endOf(begin)) |end| if (try readZone(p.scratch, p.zones.gpa, p.lines[begin + 1 .. end])) |zone|
            return try p.zones.addZone(own, zone);
        // It may be only the city, or in another file that was read before.
        return p.zones.get(try p.zones.request(own) orelse return null);
    }
};

/// The day of a rule on which it is at this time, by the clocks of the event. Null if it is at another time then. One that the
/// clocks skip is later on that day, or even on the next one.
fn dayAt(e: Event, m: Moment) ?Date {
    if (e.all_day or m.time.eql(e.start.time)) return m.date;
    const zone = e.zone orelse return null;
    const at = zone.toUtc(m) orelse return null;
    for ([_]?Date{ m.date, m.date.addDays(-1) }) |day| {
        const other = zone.toUtc(.{ .date = day orelse continue, .time = e.start.time }) orelse continue;
        if (other.eql(at)) return day;
    }
    return null;
}

/// If the rule of the event has one at this time, also if it is left out.
fn isIn(r: Repeat, e: Event, m: Moment) bool {
    var all = r;
    all.except = &.{};
    return all.includes(e.start.date, dayAt(e, m) orelse return false);
}

/// If this is one of the single days besides the rule, by the clocks of the event.
fn hasDate(e: Event, m: Moment) bool {
    if (!e.repeats_more) return false;
    var lines = std.mem.splitScalar(u8, e.other, '\n');
    while (lines.next()) |one| {
        const line = Line.init(one) orelse continue;
        if (!line.is("RDATE")) continue;
        var values = std.mem.splitScalar(u8, line.value, ',');
        while (values.next()) |value| {
            // Some also have an end.
            const stamp = Stamp.parse(value[0 .. std.mem.indexOfScalar(u8, value, '/') orelse value.len]) orelse continue;
            const there = if (stamp.kind == .utc) moved(stamp.moment, &Zone.utc, e.zone) else stamp.moment;
            if (if (stamp.kind == .date or e.all_day) there.date.eql(m.date) else there.eql(m)) return true;
        }
    }
    return false;
}

/// The lines without those of what is inside of it, such as alarms.
const Outermost = struct {
    lines: []const Line,
    index: usize = 0,

    fn next(it: *Outermost) ?Line {
        var depth: usize = 0;
        while (it.index < it.lines.len) {
            const line = it.lines[it.index];
            it.index += 1;
            if (line.is("BEGIN")) {
                depth += 1;
            } else if (line.is("END")) {
                depth -|= 1;
            } else if (depth == 0) return line;
        }
        return null;
    }
};

/// A copy, without other control characters.
fn unescaped(arena: Allocator, text: []const u8, several_lines: bool) error{OutOfMemory}![]const u8 {
    const to = try arena.alloc(u8, text.len);
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (i += 1) {
        var c = text[i];
        if (c == '\\' and i + 1 < text.len) {
            i += 1;
            c = if (text[i] == 'n' or text[i] == 'N') '\n' else text[i];
        }
        if (c == '\n' and !several_lines or c == '\t') c = ' ';
        if (c < ' ' and c != '\n' or c == 0x7f) continue;
        to[n] = c;
        n += 1;
    }
    return to[0..n];
}

/// In a COLOR there is only room for a name, so this has the exact color.
const exact_color = "X-FLITZ-RGB";

/// By a name of the web, as RFC 7986 wants it, or as #rrggbb. Apple has the opacity behind that, too, which is left out.
fn colorOf(line: Line) ?flitz.Color {
    const v = std.mem.trim(u8, line.value, " ");
    if (std.mem.startsWith(u8, v, "#")) {
        const digits_ = v[1..];
        if (digits_.len != 6 and digits_.len != 8 or !isHex(digits_)) return null;
        return .parse(digits_[0..6]);
    }
    const color = flitz.Color.named(v) orelse return null;
    const text = line.parameter(exact_color) orelse return color;
    if (text.len != 6 or !isHex(text)) return color;
    const exact = flitz.Color.parse(text) orelse return color;
    // Another program may have changed only the name.
    const same = flitz.Color.named(exact.nearestName()).?;
    return if (same.pixel() == color.pixel()) exact else color;
}

fn isHex(text: []const u8) bool {
    return for (text) |c| {
        if (!std.ascii.isHex(c)) break false;
    } else true;
}

/// Those that are in Event.other or Task.other.
const Alarms = struct {
    text: []const u8,
    anchor: Anchor = .start,
    index: usize = 0,

    /// What the minutes are relative to. For a task that is only due all alarms are for that, as many programs do not say so.
    const Anchor = enum { start, due, only_due, nothing };

    const Alarm = struct {
        /// Where its first line begins, and the one behind it.
        start: usize,
        end: usize,
        /// Null if it is relative to another time, or sends a mail, or runs something.
        minutes: ?i32,
    };

    fn next(it: *Alarms) ?Alarm {
        var depth: usize = 0;
        var alarm: ?Alarm = null;
        var is_shown = true;
        while (it.index < it.text.len) {
            const start = it.index;
            const end = std.mem.indexOfScalarPos(u8, it.text, start, '\n') orelse it.text.len;
            it.index = @min(end + 1, it.text.len);
            const line = Line.init(it.text[start..end]) orelse continue;
            if (line.is("BEGIN")) {
                if (depth == 0 and line.begins("VALARM")) {
                    alarm = .{ .start = start, .end = start, .minutes = null };
                    is_shown = true;
                }
                depth += 1;
            } else if (line.is("END")) {
                depth -|= 1;
                if (depth != 0) continue;
                var a = alarm orelse continue;
                a.end = it.index;
                if (!is_shown) a.minutes = null;
                return a;
            } else if (depth == 1) if (alarm) |*a| {
                if (line.is("ACTION")) is_shown = eqlName(line.value, "DISPLAY") or eqlName(line.value, "AUDIO");
                if (line.is("TRIGGER")) a.minutes = it.minutesBefore(line);
            };
        }
        return null;
    }

    fn minutesBefore(it: *const Alarms, line: Line) ?i32 {
        const is_start = eqlName(line.parameter("RELATED") orelse "START", "START");
        switch (it.anchor) {
            .start => if (!is_start) return null,
            .due => if (is_start) return null,
            .only_due => {},
            .nothing => return null,
        }
        const v = std.mem.trim(u8, line.value, " ");
        const is_before = std.mem.startsWith(u8, v, "-");
        const d = parseDuration(if (is_before) v[1..] else v) orelse return null;
        if (@mod(d.seconds, 60) != 0) return null;
        const minutes = @as(i64, d.days) * 24 * 60 + @divExact(d.seconds, 60);
        return std.math.cast(i32, if (is_before) minutes else -minutes);
    }
};

const Duration = struct { days: i32, seconds: i64 };

/// Such as "P1DT12H" or "PT45M". Null if it goes back.
fn parseDuration(text: []const u8) ?Duration {
    var rest = std.mem.trim(u8, text, " ");
    if (std.mem.startsWith(u8, rest, "+")) rest = rest[1..];
    if (rest.len < 2 or rest[0] != 'P' and rest[0] != 'p') return null;
    rest = rest[1..];
    var d: Duration = .{ .days = 0, .seconds = 0 };
    while (0 < rest.len) {
        if (rest[0] == 'T' or rest[0] == 't') {
            rest = rest[1..];
            continue;
        }
        var n: usize = 0;
        while (n < rest.len and std.ascii.isDigit(rest[n])) n += 1;
        if (n == rest.len) return null;
        // More days than there are.
        const v = std.fmt.parseInt(u22, rest[0..n], 10) catch return null;
        switch (std.ascii.toUpper(rest[n])) {
            'W' => d.days += @as(i32, v) * 7,
            'D' => d.days += v,
            'H' => d.seconds += @as(i64, v) * 60 * 60,
            'M' => d.seconds += @as(i64, v) * 60,
            'S' => d.seconds += v,
            else => return null,
        }
        if (4_000_000 < d.days) return null;
        rest = rest[n + 1 ..];
    }
    return d;
}

/// A day may have 23 or 25 hours, but an hour is always as long.
fn after(e: Event, d: Duration) ?Moment {
    const m: Moment = .{ .date = e.start.date.addDays(d.days) orelse return null, .time = e.start.time };
    if (d.seconds == 0) return m;
    const zone = e.zone orelse return .fromNumber(m.number() + d.seconds);
    const at = zone.toUtc(m) orelse return null;
    return zone.fromUtc(Moment.fromNumber(at.number() + d.seconds) orelse return null);
}

/// An RRULE.
const Rule = struct {
    repeat: Repeat,
    /// Not before the start.
    first: Date,
    until: ?Stamp,

    /// From Monday on.
    const day_names = [7]*const [2]u8{ "MO", "TU", "WE", "TH", "FR", "SA", "SU" };

    /// Null if a Repeat cannot say exactly the same. The first time is the first day that fits to it, as the start should be.
    fn parse(text: []const u8, start: Date) ?Rule {
        var every: ?Repeat.Every = null;
        var r: Repeat = .{ .every = .day };
        var until: ?Stamp = null;
        var week_start: Date.Weekday = .monday;
        var weekdays: Repeat.Weekdays = .empty;
        // If there is one it is for the only day of the week.
        var nth: ?i32 = null;
        var month_day: ?i32 = null;
        var month: ?i32 = null;
        var parts = std.mem.tokenizeAny(u8, text, "; ");
        while (parts.next()) |part| {
            const equals = std.mem.indexOfScalar(u8, part, '=') orelse return null;
            const name = part[0..equals];
            const v = part[equals + 1 ..];
            if (eqlName(name, "FREQ")) {
                const names = [_][]const u8{ "DAILY", "WEEKLY", "MONTHLY", "YEARLY" };
                every = for (names, std.enums.values(Repeat.Every)) |n, one| {
                    if (eqlName(v, n)) break one;
                } else return null;
            } else if (eqlName(name, "INTERVAL")) {
                r.interval = std.fmt.parseInt(u16, v, 10) catch return null;
                if (r.interval == 0) return null;
            } else if (eqlName(name, "COUNT")) {
                r.times = std.fmt.parseInt(u32, v, 10) catch return null;
                if (r.times == 0) return null;
            } else if (eqlName(name, "UNTIL")) {
                until = Stamp.parse(v) orelse return null;
            } else if (eqlName(name, "WKST")) {
                week_start = weekdayOf(v) orelse return null;
            } else if (eqlName(name, "BYMONTH")) {
                month = number(v, 12) orelse return null;
                if (month.? < 1) return null;
            } else if (eqlName(name, "BYSETPOS")) {
                // The second Tuesday may also be the second one of all Tuesdays.
                if (nth != null) return null;
                nth = number(v, 5) orelse return null;
            } else if (eqlName(name, "BYDAY")) {
                var days = std.mem.splitScalar(u8, v, ',');
                while (days.next()) |day| {
                    if (day.len < 2) return null;
                    weekdays.insert(weekdayOf(day[day.len - 2 ..]) orelse return null);
                    if (day.len == 2) continue;
                    if (nth != null or std.mem.indexOfScalar(u8, v, ',') != null) return null;
                    nth = number(day[0 .. day.len - 2], 5) orelse return null;
                }
            } else if (eqlName(name, "BYMONTHDAY")) {
                if (std.mem.indexOfScalar(u8, v, ',') == null) {
                    month_day = number(v, 31) orelse return null;
                    if (month_day.? < -1) return null;
                } else {
                    // From the 8th to the 14th there is the second one of each day of the week.
                    if (nth != null) return null;
                    nth = weekOf(v) orelse return null;
                }
            } else return null;
        }
        r.every = every orelse return null;
        // The last one is the last, also if there are only four.
        if (nth) |n| if (n < -1 or 4 < n or weekdays.count() != 1 or month_day != null) return null;
        if (r.every == .day or r.every == .week) {
            if (nth != null or month_day != null or month != null) return null;
            if (r.every == .day and 0 < weekdays.count()) {
                if (r.interval != 1) return null;
                r.every = .week;
            }
            r.weekdays = weekdays;
        } else if (nth == null and 0 < weekdays.count()) {
            // On all Tuesdays of the month, so it is every week.
            if (r.every == .year or r.interval != 1 or month != null or month_day != null) return null;
            r.every = .week;
            r.weekdays = weekdays;
        }
        var first: ?Date = start;
        switch (r.every) {
            .day => {},
            .week => {
                if (r.interval != 1 and !sameWeeks(week_start, r.weekdays, start.weekday())) r.week_start = week_start;
                first = r.next(start, start);
                if (first) |d| if (r.weekdays.eql(.initMany(&.{d.weekday()}))) {
                    r.weekdays = .empty;
                    r.week_start = .monday;
                };
            },
            .month, .year => {
                // Without the month it is the 15th day of all months of the year, or its first Monday.
                if (r.every == .month and month != null) return null;
                if (r.every == .year and month == null and (nth != null or month_day != null)) return null;
                r.by_weekday = nth != null;
                r.last = nth == -1 or month_day == -1;
                first = firstOf(r, start, month orelse start.month, nth orelse month_day orelse start.day, weekdays);
            },
        }
        return .{ .repeat = r, .first = first orelse return null, .until = until };
    }

    /// The first one that is not before the start. "n" is the day, or which one of those with this weekday.
    fn firstOf(r: Repeat, start: Date, month: i32, n: i32, weekdays: Repeat.Weekdays) ?Date {
        const step = @as(i32, r.interval) * if (r.every == .year) @as(i32, 12) else 1;
        var at = @as(i32, start.year) * 12 + month - 1;
        while (at < 10000 * 12) : (at += step) {
            const one = Date.init(@divFloor(at, 12), @mod(at, 12) + 1, 1) orelse return null;
            const length = Date.daysIn(one.year, one.month);
            var day = n;
            if (r.by_weekday) {
                var it = weekdays.iterator();
                const ahead = @mod(@as(i32, @backingInt(it.next().?)) - @backingInt(one.weekday()), 7);
                day = 1 + ahead + 7 * if (r.last) 4 else n - 1;
                if (length < day) day -= 7;
            } else if (r.last) day = length;
            const d = Date.init(one.year, one.month, day) orelse continue;
            if (!d.before(start)) return d;
        }
        return null;
    }

    /// If the days are in the same weeks as when these begin on Monday.
    fn sameWeeks(week_start: Date.Weekday, weekdays: Repeat.Weekdays, first: Date.Weekday) bool {
        var all = weekdays;
        all.insert(first);
        var before = false;
        var behind = false;
        var it = all.iterator();
        while (it.next()) |d| {
            if (@backingInt(d) < @backingInt(week_start)) before = true else behind = true;
        }
        return !(before and behind);
    }

    /// From -most to most, but not 0.
    fn number(text: []const u8, most: i32) ?i32 {
        const n = std.fmt.parseInt(i32, text, 10) catch return null;
        return if (n == 0 or n < -most or most < n) null else n;
    }

    fn weekdayOf(text: []const u8) ?Date.Weekday {
        return for (day_names, std.enums.values(Date.Weekday)) |name, day| {
            if (eqlName(text, name)) break day;
        } else null;
    }

    /// Seven days that begin with the 1st, 8th, 15th or 22nd.
    fn weekOf(text: []const u8) ?i32 {
        var days = std.mem.splitScalar(u8, text, ',');
        const first = number(days.first(), 22) orelse return null;
        if (first < 1 or @mod(first, 7) != 1) return null;
        for (1..7) |i| if (number(days.next() orelse return null, 31) != first + @as(i32, @intCast(i))) return null;
        return if (days.next() == null) @divFloor(first, 7) + 1 else null;
    }
};

// Zones in a file

/// When the clocks were put forward or back, or will be.
const Observance = struct {
    is_summer: bool,
    start: ?Moment = null,
    from: ?i32 = null,
    to: ?i32 = null,
    rule: ?[]const u8 = null,
    dates: std.ArrayList(Moment) = .empty,
};

/// Rules that cannot be kept as such end there.
const last_year = 2100;

/// The lines of a VTIMEZONE. The table is from the second allocator, and all else from the scratch. Null if it says nothing, or
/// something that is not understood, as a wrong time is worse than none.
fn readZone(scratch: Allocator, gpa: Allocator, lines: []const Line) error{OutOfMemory}!?Zone {
    var all: std.ArrayList(Observance) = .empty;
    var current: ?Observance = null;
    for (lines) |line| {
        if (line.begins("STANDARD") or line.begins("DAYLIGHT")) current = .{ .is_summer = line.begins("DAYLIGHT") };
        const o = if (current) |*o| o else continue;
        if (line.is("DTSTART")) {
            if (Stamp.parse(line.value)) |s| o.start = s.moment;
        } else if (line.is("TZOFFSETFROM")) {
            o.from = parseOffset(line.value);
        } else if (line.is("TZOFFSETTO")) {
            o.to = parseOffset(line.value);
        } else if (line.is("RRULE")) {
            o.rule = line.value;
        } else if (line.is("RDATE")) {
            var values = std.mem.splitScalar(u8, line.value, ',');
            while (values.next()) |v| if (Stamp.parse(v)) |s| if (s.kind == .local) try o.dates.append(scratch, s.moment);
        } else if (line.is("END")) {
            if (o.start != null and o.from != null and o.to != null) try all.append(scratch, o.*);
            current = null;
        }
    }

    // The two that go on forever, if it is as simple as it mostly is.
    var forever: [2]?struct { rule: Rule, o: Observance } = @splat(null);
    var is_simple = true;
    var last: u16 = 1;
    for (all.items) |o| {
        last = @max(last, o.start.?.date.year);
        for (o.dates.items) |m| last = @max(last, m.date.year);
        const r = Rule.parse(o.rule orelse continue, o.start.?.date) orelse return null;
        // No clocks are changed that often, and it would take very long.
        if (r.repeat.every == .day or r.repeat.every == .week) return null;
        if (r.until) |until| last = @max(last, @min(last_year, until.moment.date.year));
        if (r.until != null or r.repeat.times != null) continue;
        const one = &forever[@intFromBool(o.is_summer)];
        if (one.* != null or dayOf(r, o.start.?.time) == null) is_simple = false;
        one.* = .{ .rule = r, .o = o };
    }
    var rule: ?Zone.Rule = null;
    if (is_simple) if (forever[0]) |winter| if (forever[1]) |summer| if (winter.o.to == summer.o.from and winter.o.from == summer.o.to) {
        rule = .{ .offset = winter.o.to.?, .summer = .{
            .offset = summer.o.to.?,
            .start = dayOf(summer.rule, summer.o.start.?.time).?,
            .end = dayOf(winter.rule, winter.o.start.?.time).?,
        } };
    };

    var changes: std.ArrayList(Zone.Change) = .empty;
    var first: ?Observance = null;
    for (all.items) |o| {
        const begin = o.start.?;
        if (first == null or begin.number() - o.from.? < first.?.start.?.number() - first.?.from.?) first = o;
        for (o.dates.items) |m| try addChange(scratch, &changes, m, o);
        const r = Rule.parse(o.rule orelse {
            try addChange(scratch, &changes, begin, o);
            continue;
        }, begin.date).?;
        const is_endless = r.until == null and r.repeat.times == null;
        // The rule goes on after the last change, so both have to be there until then.
        const until_year = if (is_endless and rule != null) last else last_year;
        var day = r.first;
        // Counted here, as next() would begin with the first one each time.
        var all_times = r.repeat;
        all_times.times = null;
        var n: u32 = 1;
        while (day.year <= until_year or day.eql(r.first)) {
            const m: Moment = .{ .date = day, .time = begin.time };
            if (r.until) |until| {
                const there = until.moment.number() + if (until.kind == .utc) o.from.? else 0;
                if ((if (until.kind == .date) until.moment.date.number() * @as(i64, Time.day) + Time.day - 1 else there) < m.number()) break;
            }
            try addChange(scratch, &changes, m, o);
            if (n == r.repeat.times) break;
            n += 1;
            day = all_times.next(r.first, day.addDays(1) orelse break) orelse break;
        }
    }
    const from = first orelse return null;
    std.mem.sort(Zone.Change, changes.items, {}, struct {
        fn before(_: void, a: Zone.Change, b: Zone.Change) bool {
            return a.at < b.at;
        }
    }.before);
    var n: usize = 0;
    for (changes.items) |c| {
        if (0 < n and changes.items[n - 1].at == c.at) n -= 1;
        changes.items[n] = c;
        n += 1;
    }
    return .{ .source = .{ .table = .{ .first = from.from.?, .changes = try gpa.dupe(Zone.Change, changes.items[0..n]), .rule = rule } } };
}

fn addChange(scratch: Allocator, changes: *std.ArrayList(Zone.Change), m: Moment, o: Observance) error{OutOfMemory}!void {
    try changes.append(scratch, .{ .at = m.number() - o.from.?, .offset = o.to.? });
}

/// Null if a rule of a zone cannot say it.
fn dayOf(r: Rule, time: Time) ?Zone.Rule.Day {
    if (r.repeat.every != .year or r.repeat.interval != 1 or !r.repeat.by_weekday) return null;
    const week: u8 = if (r.repeat.last) 5 else (r.first.day - 1) / 7 + 1;
    const day = (@as(u8, @backingInt(r.first.weekday())) + 1) % 7;
    return .{ .kind = .{ .weekday = .{ .month = r.first.month, .week = week, .day = day } }, .time = time.number() };
}

/// Such as "+0130". Seconds may follow.
fn parseOffset(text: []const u8) ?i32 {
    const t = std.mem.trim(u8, text, " ");
    if (t.len != 5 and t.len != 7 or t[0] != '+' and t[0] != '-') return null;
    const hours = digits(t[1..3]) orelse return null;
    const minutes = digits(t[3..5]) orelse return null;
    const seconds = if (t.len == 7) digits(t[5..7]) orelse return null else 0;
    if (23 < hours or 59 < minutes or 59 < seconds) return null;
    const all = @as(i32, hours) * 3600 + @as(i32, minutes) * 60 + seconds;
    return if (t[0] == '-') -all else all;
}

// Writing

pub const Options = struct {
    /// Of the calendar.
    name: []const u8 = "",
    /// Of the calendar, too.
    color: ?flitz.Color = null,
    /// Who has made the file.
    program: []const u8 = "-//flitz//flitz//EN",
    /// When it was made, in UTC. If null it is now.
    stamp: ?Moment = null,
    /// These are in the file, too, after the events.
    tasks: []const Task = &.{},
};

pub const WriteError = error{ OutOfMemory, WriteFailed };

/// A whole file, with all that is needed to know the times in the zones of the events. Those without a zone, or with Zone.user, are at
/// their time wherever somebody is. An event that never happens is left out.
pub fn write(gpa: Allocator, io: std.Io, to: *std.Io.Writer, events: []const Event, options: Options) WriteError!void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var w: Writer = .{ .arena = arena.allocator(), .to = to, .io = io, .events = events, .stamp = options.stamp orelse now(io) };
    try w.prepare();
    for (options.tasks) |t| try w.useTask(t);
    try w.line("BEGIN:VCALENDAR", .{});
    try w.line("VERSION:2.0", .{});
    try w.text("PRODID", options.program);
    if (0 < options.name.len) try w.text("X-WR-CALNAME", options.name);
    if (options.color) |c| {
        try w.writeColor(c);
        try w.line("X-APPLE-CALENDAR-COLOR:#{X:0>6}", .{c.pixel()});
    }
    for (w.used.items) |u| try w.writeZone(u);
    for (events, 0..) |e, i| try w.writeEvent(e, i);
    for (options.tasks, 0..) |t, i| try w.writeTask(t, i);
    try w.line("END:VCALENDAR", .{});
}

/// In UTC.
fn now(io: std.Io) Moment {
    const seconds: i64 = @intCast(@divFloor(std.Io.Clock.real.now(io).nanoseconds, std.time.ns_per_s));
    return Moment.fromNumber(Zone.epoch + seconds) orelse .{ .date = .{ .year = 1970, .month = 1, .day = 1 } };
}

fn writeStamp(buffer: *[16]u8, m: Moment, kind: @FieldType(Stamp, "kind")) []const u8 {
    const d = m.date;
    const t = m.time;
    return switch (kind) {
        .date => std.fmt.bufPrint(buffer, "{d:0>4}{d:0>2}{d:0>2}", .{ d.year, d.month, d.day }),
        else => std.fmt.bufPrint(buffer, "{d:0>4}{d:0>2}{d:0>2}T{d:0>2}{d:0>2}{d:0>2}{s}", .{ d.year, d.month, d.day, t.hour, t.minute, t.second, if (kind == .utc) "Z" else "" }),
    } catch unreachable;
}

fn isUtc(z: *const Zone) bool {
    return z.eql(&Zone.utc);
}

/// Without a "repeat" it is the start.
fn firstDay(e: Event) ?Date {
    var r = e.repeat orelse return e.start.date;
    r.except = &.{};
    return r.next(e.start.date, e.start.date);
}

const Writer = struct {
    arena: Allocator,
    to: *std.Io.Writer,
    io: std.Io,
    events: []const Event,
    stamp: Moment,
    buffer: std.ArrayList(u8) = .empty,
    used: std.ArrayList(Used) = .empty,
    /// The events that are not instead of another one.
    whole: std.StringHashMapUnmanaged(usize) = .empty,
    /// The days for which there is such a one.
    replaced: std.AutoHashMapUnmanaged(struct { usize, i32 }, void) = .empty,
    /// The uids of the tasks that were written.
    tasks: std.StringHashMapUnmanaged(void) = .empty,

    const Used = struct {
        zone: *const Zone,
        name: []const u8,
        /// The times of all events there, in UTC.
        from: i64,
        to: i64,
    };

    fn prepare(w: *Writer) WriteError!void {
        for (w.events, 0..) |e, i| {
            try w.use(e);
            if (e.occurrence != null or e.uid.len == 0) continue;
            const one = try w.whole.getOrPut(w.arena, e.uid);
            if (!one.found_existing) one.value_ptr.* = i;
        }
        for (w.events) |e| if (w.replacedBy(e)) |r| if (r.in_rule) try w.replaced.put(w.arena, .{ r.index.?, r.start.date.number() }, {});
    }

    fn use(w: *Writer, e: Event) WriteError!void {
        const zone = if (e.all_day) return else e.zone orelse return;
        if (zone.source == .user or isUtc(zone)) return;
        const at = e.start.number();
        const found = for (w.used.items) |*u| {
            if (u.zone == zone) break u;
        } else null;
        if (found) |u| {
            u.from = @min(u.from, at);
            u.to = @max(u.to, at);
            return;
        }
        const plain = try w.arena.dupe(u8, if (0 < zone.name.len) zone.name else "Zone");
        // These cannot be in it.
        for (plain) |*c| if (c.* < ' ' or c.* == '"' or c.* == 0x7f) {
            c.* = '_';
        };
        var name: []const u8 = plain;
        var n: u32 = 1;
        while (for (w.used.items) |u| {
            if (std.mem.eql(u8, u.name, name) and !u.zone.eql(zone)) break true;
        } else false) {
            n += 1;
            name = try std.fmt.allocPrint(w.arena, "{s} {d}", .{ plain, n });
        }
        try w.used.append(w.arena, .{ .zone = zone, .name = name, .from = at, .to = at });
    }

    const Replaced = struct {
        /// Null if that event is not here.
        index: ?usize,
        /// By the clocks of that one.
        start: Moment,
        /// If it is on a day of its rule.
        in_rule: bool = false,
    };

    /// Null if it is one of its own.
    fn replacedBy(w: *const Writer, e: Event) ?Replaced {
        const m = e.occurrence orelse return null;
        const i = w.whole.get(e.uid) orelse return if (0 < e.uid.len) .{ .index = null, .start = m } else null;
        const of = w.events[i];
        const there = if (of.all_day) m else moved(m, e.zone, of.zone);
        if (of.repeat) |r| {
            if (isIn(r, of, there)) return .{ .index = i, .start = .{ .date = dayAt(of, there).?, .time = of.start.time }, .in_rule = true };
            // The others may have been moved since then.
            if (!hasDate(of, there)) return null;
        } else if (!of.repeats_more) return null;
        return .{ .index = i, .start = there };
    }

    fn line(w: *Writer, comptime format: []const u8, args: anytype) WriteError!void {
        w.buffer.clearRetainingCapacity();
        try w.buffer.print(w.arena, format, args);
        try w.finish();
    }

    fn text(w: *Writer, name: []const u8, value: []const u8) WriteError!void {
        w.buffer.clearRetainingCapacity();
        try w.buffer.print(w.arena, "{s}:", .{name});
        try w.escape(value);
        try w.finish();
    }

    fn escape(w: *Writer, value: []const u8) WriteError!void {
        for (value) |c| switch (c) {
            '\n' => try w.buffer.appendSlice(w.arena, "\\n"),
            '\\', ';', ',' => try w.buffer.appendSlice(w.arena, &.{ '\\', c }),
            '\t' => try w.buffer.append(w.arena, c),
            0...8, 11...31, 0x7f => {},
            else => try w.buffer.append(w.arena, c),
        };
    }

    /// No line may have more than 75 bytes. The next ones begin with a space.
    fn finish(w: *Writer) WriteError!void {
        var rest: []const u8 = w.buffer.items;
        var most: usize = 75;
        while (most < rest.len) : (most = 74) {
            var n = most;
            // Not within a character, but there may be bytes that are none.
            while (most - 3 < n and rest[n] & 0xc0 == 0x80) n -= 1;
            try w.to.writeAll(rest[0..n]);
            try w.to.writeAll("\r\n ");
            rest = rest[n..];
        }
        try w.to.writeAll(rest);
        try w.to.writeAll("\r\n");
    }

    fn beginTime(w: *Writer, name: []const u8, e: Event) WriteError!void {
        w.buffer.clearRetainingCapacity();
        try w.buffer.appendSlice(w.arena, name);
        if (e.all_day) return w.buffer.appendSlice(w.arena, ";VALUE=DATE");
        const zone_name = for (w.used.items) |u| {
            if (u.zone == e.zone) break u.name;
        } else if (e.zone == null) e.zone_name else "";
        if (zone_name.len == 0) return;
        const quoted = std.mem.indexOfAny(u8, zone_name, ":;,") != null;
        const quote = if (quoted) "\"" else "";
        try w.buffer.print(w.arena, ";TZID={s}{s}{s}", .{ quote, zone_name, quote });
    }

    fn addStamp(w: *Writer, m: Moment, e: Event) WriteError!void {
        var buffer: [16]u8 = undefined;
        const is_utc = if (e.zone) |z| isUtc(z) else false;
        try w.buffer.appendSlice(w.arena, writeStamp(&buffer, m, if (e.all_day) .date else if (is_utc) .utc else .local));
    }

    fn time(w: *Writer, name: []const u8, m: Moment, e: Event) WriteError!void {
        try w.beginTime(name, e);
        try w.buffer.append(w.arena, ':');
        try w.addStamp(m, e);
        try w.finish();
    }

    fn writeEvent(w: *Writer, given: Event, index: usize) WriteError!void {
        // In a file the start always is the first one.
        var e = given;
        const first = firstDay(e) orelse return;
        const days = first.number() - e.start.date.number();
        e.start.date = first;
        e.end.date = e.end.date.addDays(days) orelse return;

        const instead = w.replacedBy(given);
        try w.line("BEGIN:VEVENT", .{});
        w.buffer.clearRetainingCapacity();
        try w.buffer.appendSlice(w.arena, "UID:");
        if (e.uid.len == 0) {
            const uid = newUid(w.io);
            try w.buffer.appendSlice(w.arena, &uid);
        } else {
            try w.escape(e.uid);
            // Two events cannot have the same one.
            const is_first = e.occurrence == null and w.whole.get(e.uid) == index;
            if (instead == null and !is_first) try w.buffer.print(w.arena, "-{d}", .{index + 1});
        }
        try w.finish();
        var buffer: [16]u8 = undefined;
        try w.line("DTSTAMP:{s}", .{writeStamp(&buffer, w.stamp, .utc)});
        if (instead) |r| try w.time(if (e.and_later) "RECURRENCE-ID;RANGE=THISANDFUTURE" else "RECURRENCE-ID", r.start, if (r.index) |i| w.events[i] else e);
        try w.time("DTSTART", e.start, e);
        if (e.all_day) {
            var end = e.end;
            if (end.time.number() != 0) end.date = end.date.addDays(1) orelse end.date;
            if (!e.start.date.before(end.date)) end.date = e.start.date.addDays(1) orelse end.date;
            if (e.start.date.before(end.date)) try w.time("DTEND", end, e);
        } else if (e.start.before(e.end)) try w.time("DTEND", e.end, e);
        if (e.repeat) |r| {
            try w.writeRepeat(r, e);
            var some = false;
            for (r.except) |day| {
                if (w.whole.get(e.uid) == index and w.replaced.contains(.{ index, day.number() })) continue;
                try w.addExcept(day, e, !some);
                some = true;
            }
            if (some) try w.finish();
        }
        try w.writeRest(e, .start);
        try w.line("END:VEVENT", .{});
    }

    /// The line is not finished then.
    fn addExcept(w: *Writer, day: Date, e: Event, is_first: bool) WriteError!void {
        if (is_first) try w.beginTime("EXDATE", e);
        try w.buffer.append(w.arena, if (is_first) ':' else ',');
        try w.addStamp(.{ .date = day, .time = e.start.time }, e);
    }

    /// The end of an event or a task, but not the last line.
    fn writeRest(w: *Writer, e: Event, anchor: Alarms.Anchor) WriteError!void {
        if (0 < e.name.len) try w.text("SUMMARY", e.name);
        if (0 < e.about.len) try w.text("DESCRIPTION", e.about);
        if (0 < e.place.len) try w.text("LOCATION", e.place);
        if (e.color) |c| try w.writeColor(c);
        try w.writeOther(e, anchor);
    }

    /// With what both have, at this time.
    fn eventOf(t: Task, at: Moment) Event {
        return .{ .start = at, .end = at, .all_day = t.all_day, .repeat = if (t.firstDate() == null) null else t.repeat, .zone = t.zone, .zone_name = t.zone_name, .name = t.name, .about = t.about, .place = t.place, .color = t.color, .reminders = t.reminders, .other = t.other };
    }

    fn useTask(w: *Writer, t: Task) WriteError!void {
        for ([_]?Moment{ t.start, t.due }) |m| if (m) |at| try w.use(eventOf(t, at));
    }

    fn writeTask(w: *Writer, given: Task, index: usize) WriteError!void {
        var t = given;
        if (t.firstDate()) |day| {
            // In a file it always is the first one.
            const first = firstDay(eventOf(t, t.start orelse t.due.?)) orelse day;
            t = t.later(first.number() - day.number()) orelse t;
        }
        // The time is only needed if there is one.
        const e = eventOf(t, t.start orelse t.due orelse w.stamp);
        try w.line("BEGIN:VTODO", .{});
        w.buffer.clearRetainingCapacity();
        try w.buffer.appendSlice(w.arena, "UID:");
        if (t.uid.len == 0) {
            const uid = newUid(w.io);
            try w.buffer.appendSlice(w.arena, &uid);
        } else {
            try w.escape(t.uid);
            // Two cannot have the same one, except for single days of the other.
            if (!t.isInstead() and (try w.tasks.getOrPut(w.arena, t.uid)).found_existing) try w.buffer.print(w.arena, "-{d}", .{index + 1});
        }
        try w.finish();
        var buffer: [16]u8 = undefined;
        try w.line("DTSTAMP:{s}", .{writeStamp(&buffer, w.stamp, .utc)});
        if (t.start) |m| try w.time("DTSTART", m, e);
        if (t.due) |m| try w.time("DUE", m, e);
        if (e.repeat) |r| {
            try w.writeRepeat(r, e);
            for (r.except, 0..) |day, i| try w.addExcept(day, e, i == 0);
            if (0 < r.except.len) try w.finish();
        }
        try w.line("STATUS:{s}", .{switch (t.state) {
            .open => "NEEDS-ACTION",
            .started => "IN-PROCESS",
            .done => "COMPLETED",
            .canceled => "CANCELLED",
        }});
        if (t.state == .done) if (t.done_at) |m| try w.line("COMPLETED:{s}", .{writeStamp(&buffer, m, .utc)});
        const percent = if (t.state == .done) 100 else @min(t.percent, 99);
        if (0 < percent) try w.line("PERCENT-COMPLETE:{d}", .{percent});
        if (0 < t.priority) try w.line("PRIORITY:{d}", .{@min(t.priority, 9)});
        try w.writeRest(e, t.anchor());
        try w.line("END:VTODO", .{});
    }

    fn writeColor(w: *Writer, c: flitz.Color) WriteError!void {
        const name = c.nearestName();
        if (flitz.Color.named(name).?.pixel() == c.pixel()) return w.line("COLOR:{s}", .{name});
        try w.line("COLOR;" ++ exact_color ++ "={x:0>6}:{s}", .{ c.pixel(), name });
    }

    fn writeRepeat(w: *Writer, r: Repeat, e: Event) WriteError!void {
        const names = [_][]const u8{ "DAILY", "WEEKLY", "MONTHLY", "YEARLY" };
        const first = e.start.date;
        w.buffer.clearRetainingCapacity();
        try w.buffer.print(w.arena, "RRULE:FREQ={s}", .{names[@backingInt(r.every)]});
        if (1 < r.interval) try w.buffer.print(w.arena, ";INTERVAL={d}", .{r.interval});
        if (r.every == .week and 0 < r.weekdays.count()) {
            var it = r.weekdays.iterator();
            var separator: []const u8 = ";BYDAY=";
            while (it.next()) |d| : (separator = ",") try w.buffer.print(w.arena, "{s}{s}", .{ separator, Rule.day_names[@backingInt(d)] });
            if (1 < r.interval and r.week_start != .monday) try w.buffer.print(w.arena, ";WKST={s}", .{Rule.day_names[@backingInt(r.week_start)]});
        }
        if ((r.every == .month or r.every == .year) and (r.by_weekday or r.last)) {
            if (r.every == .year) try w.buffer.print(w.arena, ";BYMONTH={d}", .{first.month});
            if (r.by_weekday) {
                const nth: i8 = if (r.last or 28 < first.day) -1 else @intCast((first.day - 1) / 7 + 1);
                try w.buffer.print(w.arena, ";BYDAY={d}{s}", .{ nth, Rule.day_names[@backingInt(first.weekday())] });
            } else try w.buffer.appendSlice(w.arena, ";BYMONTHDAY=-1");
        }
        // Only one of these can be in it.
        if (r.until) |until| if (!endsBefore(r, first, until)) {
            var last: Moment = .{ .date = until, .time = e.start.time };
            var kind: @FieldType(Stamp, "kind") = if (e.all_day) .date else .local;
            if (!e.all_day) if (e.zone) |z| if (z.source != .user) {
                last = z.toUtc(last) orelse last;
                kind = .utc;
            };
            var buffer: [16]u8 = undefined;
            try w.buffer.print(w.arena, ";UNTIL={s}", .{writeStamp(&buffer, last, kind)});
            return w.finish();
        };
        if (r.times) |n| try w.buffer.print(w.arena, ";COUNT={d}", .{n});
        try w.finish();
    }

    /// If it has happened often enough by then.
    fn endsBefore(r: Repeat, first: Date, until: Date) bool {
        const times = r.times orelse return false;
        var all = r;
        all.times = null;
        all.except = &.{};
        var n: u32 = 0;
        var day = first;
        while (all.next(first, day)) |d| {
            n += 1;
            if (n == times) return true;
            day = d.addDays(1) orelse return false;
            if (until.before(day)) return false;
        }
        return false;
    }

    fn writeOther(w: *Writer, e: Event, anchor: Alarms.Anchor) WriteError!void {
        const own_rule = e.repeat != null and hasOutermost(e.other, "RRULE");
        var alarms: Alarms = .{ .text = e.other, .anchor = anchor };
        var alarm = alarms.next();
        var depth: usize = 0;
        var index: usize = 0;
        while (index < e.other.len) {
            if (alarm) |a| if (a.start == index) {
                alarm = alarms.next();
                if (a.minutes) |m| if (std.mem.indexOfScalar(i32, e.reminders, m) == null) {
                    index = a.end;
                    continue;
                };
            };
            const end = std.mem.indexOfScalarPos(u8, e.other, index, '\n') orelse e.other.len;
            const one = e.other[index..end];
            index = end + 1;
            const l = Line.init(one) orelse continue;
            if (l.is("END")) depth -|= 1;
            const is_rule = l.is("RRULE") or l.is("EXRULE") or l.is("EXDATE");
            // A color that was not understood is only in it as long as there is no other one.
            const is_old = depth == 0 and (own_rule and is_rule or e.color != null and l.is("COLOR"));
            if (l.is("BEGIN")) depth += 1;
            if (!is_old) try w.line("{s}", .{one});
        }
        // Before nothing there is no time.
        if (anchor == .nothing) return;
        for (e.reminders, 0..) |minutes, i| {
            if (std.mem.indexOfScalar(i32, e.reminders[0..i], minutes) != null) continue;
            alarms = .{ .text = e.other, .anchor = anchor };
            const is_there = while (alarms.next()) |a| {
                if (a.minutes == minutes) break true;
            } else false;
            if (!is_there) try w.writeAlarm(minutes, anchor);
        }
    }

    fn writeAlarm(w: *Writer, minutes: i32, anchor: Alarms.Anchor) WriteError!void {
        try w.line("BEGIN:VALARM", .{});
        try w.line("ACTION:DISPLAY", .{});
        // There has to be one.
        try w.line("DESCRIPTION:Reminder", .{});
        const n = @abs(minutes);
        const sign = if (0 < minutes) "-" else "";
        const related = if (anchor == .start) "" else ";RELATED=END";
        if (n != 0 and n % (24 * 60) == 0) {
            try w.line("TRIGGER{s}:{s}P{d}D", .{ related, sign, n / (24 * 60) });
        } else if (n != 0 and n % 60 == 0) {
            try w.line("TRIGGER{s}:{s}PT{d}H", .{ related, sign, n / 60 });
        } else try w.line("TRIGGER{s}:{s}PT{d}M", .{ related, sign, n });
        try w.line("END:VALARM", .{});
    }

    fn hasOutermost(other: []const u8, name: []const u8) bool {
        var depth: usize = 0;
        var lines = std.mem.splitScalar(u8, other, '\n');
        while (lines.next()) |one| {
            const l = Line.init(one) orelse continue;
            if (l.is("BEGIN")) depth += 1;
            if (l.is("END")) depth -|= 1;
            if (depth == 0 and l.is(name)) return true;
        }
        return false;
    }

    /// From before the first event on. If there is no rule for later, as many years as anybody needs.
    fn writeZone(w: *Writer, u: Used) WriteError!void {
        const z = u.zone;
        // The same zone may be here twice.
        for (w.used.items) |other| {
            if (std.mem.eql(u8, other.name, u.name)) {
                if (other.zone != z) return;
                break;
            }
        }
        var from = u.from;
        var latest = u.to;
        for (w.used.items) |other| if (std.mem.eql(u8, other.name, u.name)) {
            from = @min(from, other.from);
            latest = @max(latest, other.to);
        };
        const years = @as(i64, Time.day) * 366;
        // All before that is as it was then.
        const start = @max(3 * Time.day, from - years);
        try w.line("BEGIN:VTIMEZONE", .{});
        try w.text("TZID", u.name);
        try w.observance(z, start, null);

        const table = z.source.table;
        var changes: std.ArrayList(Zone.Change) = .empty;
        for (table.changes) |c| if (start < c.at) try changes.append(w.arena, c);
        const last = if (table.changes.len == 0) start else @max(start, table.changes[table.changes.len - 1].at);
        const rule: ?Zone.Rule = if (table.rule) |r| (if (r.summer != null) r else null) else null;
        const summer = if (rule) |r| r.summer.? else {
            for (changes.items) |c| try w.observance(z, c.at, null);
            return w.line("END:VTIMEZONE", .{});
        };
        const days = [_]struct { Zone.Rule.Day, i32 }{ .{ summer.start, rule.?.offset }, .{ summer.end, summer.offset } };
        if (yearly(days[0][0]) and yearly(days[1][0])) {
            // Many files have each year of the rule.
            var n = changes.items.len;
            while (0 < n and rule.?.offsetAt(changes.items[n - 1].at) == changes.items[n - 1].offset and
                rule.?.offsetAt(changes.items[n - 1].at - 1) == z.offsetAt(changes.items[n - 1].at - 1) and
                (n == changes.items.len or changes.items[n].at - changes.items[n - 1].at < 360 * Time.day)) n -= 1;
            for (changes.items[0..n]) |c| try w.observance(z, c.at, null);
            const begin = if (n < changes.items.len) changes.items[n].at else last + 1;
            for (days) |d| {
                var year = (Moment.fromNumber(begin) orelse continue).date.year -| 1;
                while (year < 9999) {
                    year += 1;
                    const at = d[0].in(year) - d[1];
                    if (at < begin) continue;
                    try w.observance(z, at, d[0]);
                    break;
                }
            }
        } else {
            for (changes.items) |c| try w.observance(z, c.at, null);
            const end = (Moment.fromNumber(latest) orelse return).date.year +| 50;
            var year = (Moment.fromNumber(last) orelse return).date.year;
            while (year <= @min(end, 9998)) : (year += 1) for (days) |d| {
                const at = d[0].in(year) - d[1];
                if (last < at) try w.observance(z, at, null);
            };
        }
        try w.line("END:VTIMEZONE", .{});
    }

    /// If there is a rule in a file for that.
    fn yearly(d: Zone.Rule.Day) bool {
        return d.kind == .weekday and 0 <= d.time and d.time < Time.day;
    }

    /// One change of the clocks, and those of the later years if there is a day for them.
    fn observance(w: *Writer, z: *const Zone, at: i64, day: ?Zone.Rule.Day) WriteError!void {
        const from = z.offsetAt(at - 1);
        const to = z.offsetAt(at);
        const here = Moment.fromNumber(at + from) orelse return;
        const kind = if (from < to) "DAYLIGHT" else "STANDARD";
        try w.line("BEGIN:{s}", .{kind});
        var buffer: [16]u8 = undefined;
        try w.line("DTSTART:{s}", .{writeStamp(&buffer, here, .local)});
        var one: [7]u8 = undefined;
        var other: [7]u8 = undefined;
        try w.line("TZOFFSETFROM:{s}", .{writeOffset(&one, from)});
        try w.line("TZOFFSETTO:{s}", .{writeOffset(&other, to)});
        if (day) |d| {
            const v = d.kind.weekday;
            const nth: i8 = if (v.week == 5) -1 else @intCast(v.week);
            try w.line("RRULE:FREQ=YEARLY;BYMONTH={d};BYDAY={d}{s}", .{ v.month, nth, Rule.day_names[(v.day + 6) % 7] });
        }
        try w.line("END:{s}", .{kind});
    }
};

fn writeOffset(buffer: *[7]u8, offset: i32) []const u8 {
    const all = @abs(offset);
    const sign: u8 = if (offset < 0) '-' else '+';
    const text = std.fmt.bufPrint(buffer, "{c}{d:0>2}{d:0>2}{d:0>2}", .{ sign, all / 3600, all / 60 % 60, all % 60 }) catch unreachable;
    return if (all % 60 == 0) text[0..5] else text;
}

/// For a new event. No other program makes the same one.
pub fn newUid(io: std.Io) [32]u8 {
    var bytes: [16]u8 = undefined;
    io.random(&bytes);
    return std.fmt.bytesToHex(bytes, .lower);
}

// Tests

const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const expectText = testing.expectEqualStrings;

fn testDate(text: *const [10]u8) Date {
    return Date.parse(text).?;
}

fn testMoment(text: *const [16]u8) Moment {
    return .{ .date = testDate(text[0..10]), .time = Time.parse(text[11..]).? };
}

const TestList = struct {
    zones: ZoneList,

    fn init(t: *TestList) !void {
        t.zones = .init(testing.allocator, testing.io);
        errdefer t.zones.deinit();
        try t.zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
        try t.zones.add("Asia/Tokyo", "Japan", "JST-9");
    }

    fn parse(t: *TestList, comptime events: []const u8) !File {
        return ics.parse(testing.allocator, "BEGIN:VCALENDAR\nVERSION:2.0\n" ++ events ++ "\nEND:VCALENDAR\n", &t.zones);
    }

    fn event(t: *TestList, comptime lines: []const u8) !File {
        const f = try t.parse("BEGIN:VEVENT\n" ++ lines ++ "\nEND:VEVENT");
        try expectEqual(1, f.events.len);
        return f;
    }
};
const ics = @This();

const test_options: Options = .{ .stamp = .{ .date = .{ .year = 2026, .month = 12, .day = 28 }, .time = .{ .hour = 9 } } };

fn expectWritten(events: []const Event, options: Options, wanted: []const u8) !void {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(testing.allocator, testing.io, &out.writer, events, options);
    const text = try std.mem.replaceOwned(u8, testing.allocator, out.written(), "\r\n", "\n");
    defer testing.allocator.free(text);
    try expectText(wanted, text);
}

test "reading a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    // As others write it: folded, with things that nobody here knows, and with an alarm inside.
    var f = try ics.parse(testing.allocator, "\u{feff}BEGIN:VCALENDAR\r\nVERSION:2.0\r\nX-WR-CALNAME:Work\\, and more\r\n" ++
        "BEGIN:VEVENT\r\nUID:a@example.com\r\nDTSTAMP:20261201T000000Z\r\n" ++
        "DTSTART;TZID=\"Europe/Berlin\":20261224T090000\r\nDTEND;TZID=Europe/Berlin:20261224T103000\r\n" ++
        "SUMMARY;LANGUAGE=en:Coffee \\; cake\\nand t\r\n ea \xc3\r\n \xa4\r\ndescription:One\\nTwo\\\\\r\n\t three\r\n" ++
        "LOCATION:Room 1\r\nATTENDEE;CN=\"Kim; or: Sam\":mailto:kim@example.com\r\n" ++
        "BEGIN:VALARM\r\nTRIGGER:-PT10M\r\nDESCRIPTION:Soon\r\nDURATION:PT5M\r\nEND:VALARM\r\nEND:VEVENT\r\n" ++
        "BEGIN:VTODO\r\nSUMMARY:No appointment\r\nEND:VTODO\r\n" ++
        "BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20261224\r\nDTEND;VALUE=DATE:20261227\r\nSUMMARY:Holidays\r\nEND:VEVENT\r\n" ++
        "BEGIN:VEVENT\r\nSUMMARY:Never begins\r\nEND:VEVENT\r\n" ++
        "BEGIN:VEVENT\r\nDTSTART:20261224T090000Z\r\nSTATUS:CANCELLED\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n", &t.zones);
    defer f.deinit();
    try expectText("Work, and more", f.name);
    try expectEqual(1, f.skipped);
    try expectEqual(1, f.canceled);
    try expectEqual(2, f.events.len);
    try expectEqual(1, f.tasks.len);
    const a = f.events[0];
    try expectText("Coffee ; cake and tea \u{e4}", a.name);
    try expectText("One\nTwo\\ three", a.about);
    try expectText("Room 1", a.place);
    try expectText("a@example.com", a.uid);
    try expectText("ATTENDEE;CN=\"Kim; or: Sam\":mailto:kim@example.com\nBEGIN:VALARM\nTRIGGER:-PT10M\nDESCRIPTION:Soon\nDURATION:PT5M\nEND:VALARM", a.other);
    try expectEqual(testMoment("2026-12-24 09:00"), a.start);
    try expectEqual(testMoment("2026-12-24 10:30"), a.end);
    try expectEqual(t.zones.get(0).?, a.zone.?);
    try expect(!a.all_day and !a.repeats_more and a.repeat == null and a.occurrence == null);
    const b = f.events[1];
    try expect(b.all_day and b.zone == null);
    try expectEqual(testDate("2026-12-24"), b.start.date);
    try expectEqual(testDate("2026-12-27"), b.end.date);

    try testing.expectError(error.NotACalendar, ics.parse(testing.allocator, "", &t.zones));
    try testing.expectError(error.NotACalendar, ics.parse(testing.allocator, "BEGIN:VCARD\nEND:VCARD\n", &t.zones));
}

test "when an event of a calendar file ends" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    inline for (.{
        // The night in which the clocks are put forward. A day is a day, but 24 hours are longer.
        .{ "DTSTART;TZID=Europe/Berlin:20260328T120000\nDURATION:P1D", "2026-03-28 12:00", "2026-03-29 12:00" },
        .{ "DTSTART;TZID=Europe/Berlin:20260328T120000\nDURATION:PT24H", "2026-03-28 12:00", "2026-03-29 13:00" },
        .{ "DTSTART:20260328T120000\nDURATION:P1WT1H30M", "2026-03-28 12:00", "2026-04-04 13:30" },
        .{ "DURATION:PT45M\nDTSTART:20260328T120000", "2026-03-28 12:00", "2026-03-28 12:45" },
        .{ "DTSTART:20260328T120000\nDURATION:-PT45M", "2026-03-28 12:00", "2026-03-28 12:00" },
        .{ "DTSTART:20260328T120000", "2026-03-28 12:00", "2026-03-28 12:00" },
        .{ "DTSTART:20260328T120000\nDTEND:20260327T120000", "2026-03-28 12:00", "2026-03-28 12:00" },
        // By the clocks of where it begins, such as for a flight.
        .{ "DTSTART;TZID=Asia/Tokyo:20260701T120000\nDTEND;TZID=Europe/Berlin:20260701T190000", "2026-07-01 12:00", "2026-07-02 02:00" },
        .{ "DTSTART:20260328\nDTEND:20260328", "2026-03-28 00:00", "2026-03-29 00:00" },
        .{ "DTSTART:20260328", "2026-03-28 00:00", "2026-03-29 00:00" },
        .{ "DTSTART:20260328\nDURATION:P3D", "2026-03-28 00:00", "2026-03-31 00:00" },
        .{ "DTSTART:20260328T235960", "2026-03-28 23:59", "2026-03-28 23:59" },
    }) |one| {
        var f = try t.event(one[0]);
        defer f.deinit();
        var e = f.events[0];
        e.start.time.second = 0;
        e.end.time.second = 0;
        try expectEqual(testMoment(one[1]), e.start);
        try expectEqual(testMoment(one[2]), e.end);
    }
    inline for (.{ "DTSTART:2026032", "DTSTART:20260229", "DTSTART:20260228T2500", "DTSTART:20260228X120000", "DTSTART:00000101", "DTSTART:99991231" }) |line| {
        var f = try t.parse("BEGIN:VEVENT\n" ++ line ++ "\nEND:VEVENT");
        defer f.deinit();
        try expectEqual(0, f.events.len);
        try expectEqual(1, f.skipped);
    }
}

fn expectRule(text: []const u8, start: *const [10]u8, first: *const [10]u8, wanted: Repeat) !void {
    const r = Rule.parse(text, testDate(start)) orelse return error.NoRule;
    try expectEqual(wanted, r.repeat);
    try expectEqual(testDate(first), r.first);
}

test "the rules of a calendar file" {
    // A Thursday.
    const start = "2026-12-24";
    try expectRule("FREQ=DAILY", start, start, .{ .every = .day });
    try expectRule("freq=daily;interval=3;count=5;", start, start, .{ .every = .day, .interval = 3, .times = 5 });
    try expectRule("FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR", start, start, .{ .every = .week, .weekdays = Repeat.workdays });
    try expectRule("FREQ=WEEKLY", start, start, .{ .every = .week });
    try expectRule("FREQ=WEEKLY;BYDAY=TH", start, start, .{ .every = .week });
    // The start should be the first one, but if not, it is moved there.
    try expectRule("FREQ=WEEKLY;BYDAY=MO,WE", start, "2026-12-28", .{ .every = .week, .weekdays = .initMany(&.{ .monday, .wednesday }) });
    try expectRule("FREQ=MONTHLY", start, start, .{ .every = .month });
    try expectRule("FREQ=MONTHLY;BYMONTHDAY=15", start, "2027-01-15", .{ .every = .month });
    try expectRule("FREQ=MONTHLY;BYMONTHDAY=-1", start, "2026-12-31", .{ .every = .month, .last = true });
    try expectRule("FREQ=MONTHLY;BYDAY=4TH", start, start, .{ .every = .month, .by_weekday = true });
    try expectRule("FREQ=MONTHLY;BYDAY=TH;BYSETPOS=+4", start, start, .{ .every = .month, .by_weekday = true });
    try expectRule("FREQ=MONTHLY;BYDAY=-1TH", start, "2026-12-31", .{ .every = .month, .by_weekday = true, .last = true });
    try expectRule("FREQ=MONTHLY;BYMONTHDAY=8,9,10,11,12,13,14;BYDAY=TU", start, "2027-01-12", .{ .every = .month, .by_weekday = true });
    try expectRule("FREQ=MONTHLY;BYDAY=TU,TH", start, start, .{ .every = .week, .weekdays = .initMany(&.{ .tuesday, .thursday }) });
    try expectRule("FREQ=YEARLY", start, start, .{ .every = .year });
    try expectRule("FREQ=YEARLY;INTERVAL=2;BYMONTH=3;BYDAY=-1SU", start, "2028-03-26", .{ .every = .year, .interval = 2, .by_weekday = true, .last = true });
    try expectRule("FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29", start, "2028-02-29", .{ .every = .year });
    // Weeks that begin on Sunday only matter if it is not every week and there are days on both sides of it.
    try expectRule("FREQ=WEEKLY;INTERVAL=2;WKST=SU;BYDAY=TU,TH", start, start, .{ .every = .week, .interval = 2, .weekdays = .initMany(&.{ .tuesday, .thursday }) });
    try expectRule("FREQ=WEEKLY;WKST=SU;BYDAY=SU,TH", start, start, .{ .every = .week, .weekdays = .initMany(&.{ .sunday, .thursday }) });
    // The Sunday before the start is in the same week, so the next one is two weeks later.
    try expectRule("FREQ=WEEKLY;INTERVAL=2;WKST=SU;BYDAY=SU,TH", start, start, .{ .every = .week, .interval = 2, .weekdays = .initMany(&.{ .sunday, .thursday }), .week_start = .sunday });
    // What a Repeat cannot say is not made into something similar.
    for ([_][]const u8{
        "",                                    "FREQ=HOURLY",                    "FREQ=DAILY;BYHOUR=9,12",              "FREQ=DAILY;INTERVAL=2;BYDAY=MO,TU",
        "FREQ=MONTHLY;BYDAY=5TH",              "FREQ=MONTHLY;BYDAY=-2TH",        "FREQ=MONTHLY;BYDAY=1MO,3MO",          "FREQ=MONTHLY;BYDAY=MO,TU;BYSETPOS=1",
        "FREQ=MONTHLY;BYMONTHDAY=1,15",        "FREQ=MONTHLY;BYMONTHDAY=-2",     "FREQ=MONTHLY;BYMONTHDAY=13;BYDAY=FR", "FREQ=MONTHLY;BYMONTH=6",
        "FREQ=YEARLY;BYDAY=1MO",               "FREQ=YEARLY;BYMONTHDAY=15",      "FREQ=YEARLY;BYMONTH=1,7",             "FREQ=YEARLY;BYWEEKNO=20",
        "FREQ=YEARLY;BYYEARDAY=100",           "FREQ=YEARLY;BYMONTH=6;BYDAY=TU", "FREQ=DAILY;COUNT=0",                  "FREQ=DAILY;INTERVAL=0",
        "FREQ=DAILY;INTERVAL=70000",           "FREQ=DAILY;UNTIL=soon",          "FREQ=DAILY;X-MORE=1",                 "FREQ=DAILY;BYDAY",
        "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30", "FREQ=WEEKLY;BYDAY=1MO",          "FREQ=WEEKLY;BYDAY=M",                 "FREQ=MONTHLY;INTERVAL=2;BYDAY=TU",
        "RSCALE=HEBREW;FREQ=YEARLY",
    }) |text| try expectEqual(null, Rule.parse(text, testDate(start)));
}

test "events that repeat in a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    // The last day is in UTC, and the evening there is the next day here.
    inline for (.{
        .{ "DTSTART;TZID=Asia/Tokyo:20260701T080000", "20260702T230000Z", "2026-07-03" },
        .{ "DTSTART;TZID=Asia/Tokyo:20260701T080000", "20260702T225959Z", "2026-07-02" },
        .{ "DTSTART;TZID=Asia/Tokyo:20260701T080000", "20260703", "2026-07-03" },
        .{ "DTSTART:20260701T080000", "20260703T080000", "2026-07-03" },
        .{ "DTSTART:20260701T080000", "20260703T000000", "2026-07-02" },
        .{ "DTSTART;VALUE=DATE:20260701", "20260703", "2026-07-03" },
    }) |one| {
        var f = try t.event(one[0] ++ "\nRRULE:FREQ=DAILY;UNTIL=" ++ one[1]);
        defer f.deinit();
        try expectEqual(testDate(one[2]), f.events[0].repeat.?.until.?);
    }
    {
        // It ended before it began, so there is only the first one.
        var f = try t.event("DTSTART:20260701T080000\nRRULE:FREQ=DAILY;UNTIL=20260601T000000");
        defer f.deinit();
        try expect(f.events[0].repeat == null and !f.events[0].repeats_more);
    }
    {
        // One is moved, one is canceled, and one is left out, each written in another way.
        var f = try t.parse("BEGIN:VEVENT\nUID:x\nRECURRENCE-ID:20260708T220000Z\nDTSTART;TZID=Asia/Tokyo:20260709T100000\nSUMMARY:Later\nEND:VEVENT\n" ++
            "BEGIN:VEVENT\nUID:x\nDTSTART;TZID=Asia/Tokyo:20260702T070000\nDTEND;TZID=Asia/Tokyo:20260702T080000\nRRULE:FREQ=WEEKLY\n" ++
            "EXDATE;TZID=Asia/Tokyo:20260716T070000,20260723T080000\nEXDATE:20260729T220000Z\nSUMMARY:Usual\nEND:VEVENT\n" ++
            "BEGIN:VEVENT\nUID:x\nRECURRENCE-ID;TZID=Asia/Tokyo:20260806T070000\nDTSTART;TZID=Asia/Tokyo:20260806T070000\nSTATUS:CANCELLED\nEND:VEVENT");
        defer f.deinit();
        try expectEqual(2, f.events.len);
        try expectEqual(1, f.canceled);
        try expectText("Later", f.events[0].name);
        try expectEqual(testMoment("2026-07-09 07:00"), f.events[0].occurrence.?);
        // The 23rd is not, as there is none at eight o'clock.
        try testing.expectEqualSlices(Date, &.{ testDate("2026-07-16"), testDate("2026-07-30"), testDate("2026-07-09"), testDate("2026-08-06") }, f.events[1].repeat.?.except);
    }
    {
        // All of it stays if the rule is not known, but the zone of the days may get another name.
        var f = try t.event("DTSTART;TZID=/example.com/1/Asia/Tokyo:20260702T070000\nRRULE:FREQ=MONTHLY;BYMONTHDAY=1,15\nEXDATE;TZID=/example.com/1/Asia/Tokyo:20260715T070000\nRDATE;VALUE=DATE:20260720");
        defer f.deinit();
        const e = f.events[0];
        try expectText("Asia/Tokyo", e.zone.?.name);
        try expect(e.repeat == null and e.repeats_more);
        try expectText("RRULE:FREQ=MONTHLY;BYMONTHDAY=1,15\nEXDATE:20260714T220000Z\nRDATE;VALUE=DATE:20260720", e.other);
    }
    {
        // This has a rule, and some more days.
        var f = try t.event("DTSTART:20260702T070000\nRRULE:FREQ=WEEKLY\nEXDATE:20260709T070000\nRDATE:20260720T100000");
        defer f.deinit();
        const e = f.events[0];
        try expect(e.repeat != null and e.repeats_more);
        try expectEqual(1, e.repeat.?.except.len);
        try expectText("RDATE:20260720T100000", e.other);
    }
    {
        var f = try t.event("DTSTART;TZID=Nowhere:20260702T070000\nRRULE:FREQ=WEEKLY;UNTIL=20260801T000000Z");
        defer f.deinit();
        const e = f.events[0];
        try expectText("Nowhere", e.zone_name);
        try expect(e.zone == null and e.repeat == null and e.repeats_more);
    }
}

test "zones that only a calendar file knows" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const summer = Zone.fromRule("", "CET-1CEST,M3.5.0,M10.5.0/3").?;
    const berlin = t.zones.get(0).?;
    // As Outlook does it, from the year 1601 on.
    const outlook = "BEGIN:VTIMEZONE\nTZID:W. Europe Standard Time\nBEGIN:STANDARD\nDTSTART:16010101T030000\nTZOFFSETFROM:+0200\nTZOFFSETTO:+0100\n" ++
        "RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10\nEND:STANDARD\nBEGIN:DAYLIGHT\nDTSTART:16010101T020000\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0200\n" ++
        "RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3\nEND:DAYLIGHT\nEND:VTIMEZONE\n";
    const event = "BEGIN:VEVENT\nDTSTART;TZID=W. Europe Standard Time:20260702T070000\nEND:VEVENT";
    var f = try t.parse(event ++ "\n" ++ outlook);
    defer f.deinit();
    const zone = f.events[0].zone.?;
    try expectText("W. Europe Standard Time", zone.name);
    const start = testMoment("1970-01-01 00:30").number();
    for (0..24 * 366 * 90) |i| {
        const at = start + @as(i64, @intCast(i)) * 3600;
        try expectEqual(summer.offsetAt(at), zone.offsetAt(at));
    }
    try expectEqual(summer.offsetAt(testMoment("9000-07-01 00:00").number()), zone.offsetAt(testMoment("9000-07-01 00:00").number()));
    // The same again is the same, and another one with that name is not.
    var again = try t.parse(outlook ++ event);
    defer again.deinit();
    try expectEqual(zone, again.events[0].zone.?);
    var other = try t.parse("BEGIN:VTIMEZONE\nTZID:W. Europe Standard Time\nBEGIN:STANDARD\nDTSTART:20000101T000000\nTZOFFSETFROM:+0300\nTZOFFSETTO:-013015\nEND:STANDARD\nEND:VTIMEZONE\n" ++ event);
    defer other.deinit();
    try expectText("W. Europe Standard Time 2", other.events[0].zone.?.name);
    try expectEqual(-5415, other.events[0].zone.?.offsetAt(testMoment("2026-07-02 00:00").number()));
    try expectEqual(3 * 3600, other.events[0].zone.?.offsetAt(testMoment("1999-07-02 00:00").number()));

    // As others do it, with the history: a rule that has ended, single dates, and one that goes on.
    var long = try t.parse("BEGIN:VTIMEZONE\nTZID:Own\n" ++
        "BEGIN:DAYLIGHT\nTZOFFSETFROM:-0500\nTZOFFSETTO:-0400\nDTSTART:20000402T020000\nRRULE:FREQ=YEARLY;UNTIL=20060402T070000Z;BYMONTH=4;BYDAY=1SU\nEND:DAYLIGHT\n" ++
        "BEGIN:STANDARD\nTZOFFSETFROM:-0400\nTZOFFSETTO:-0500\nDTSTART:20001029T020000\nRDATE:20011028T020000,20021027T020000,20031026T020000\nRDATE:20041031T020000\nRDATE:20051030T020000\nRDATE:20061029T020000\nEND:STANDARD\n" ++
        "BEGIN:STANDARD\nTZOFFSETFROM:-0400\nTZOFFSETTO:-0500\nDTSTART:20071104T020000\nRRULE:FREQ=YEARLY;BYMONTH=11;BYDAY=1SU\nEND:STANDARD\n" ++
        "BEGIN:DAYLIGHT\nTZOFFSETFROM:-0500\nTZOFFSETTO:-0400\nDTSTART:20070311T020000\nRRULE:FREQ=YEARLY;BYMONTHDAY=8,9,10,11,12,13,14;BYDAY=SU;BYMONTH=3\nEND:DAYLIGHT\n" ++
        "END:VTIMEZONE\nBEGIN:VEVENT\nDTSTART;TZID=Own:20260702T070000\nEND:VEVENT");
    defer long.deinit();
    const own = long.events[0].zone.?;
    const old = Zone.fromRule("", "EST5EDT,M4.1.0,M10.5.0").?;
    const new = Zone.fromRule("", "EST5EDT,M3.2.0,M11.1.0").?;
    const turn = testMoment("2007-01-01 00:00").number();
    for (0..366 * 40) |i| {
        const at = testMoment("2000-01-01 12:00").number() + @as(i64, @intCast(i)) * Time.day;
        try expectEqual(if (at < turn) old.offsetAt(at) else new.offsetAt(at), own.offsetAt(at));
    }

    // Both rules go on forever, but one of them began much later, when the end of the summer was moved.
    var apart = try t.parse("BEGIN:VTIMEZONE\nTZID:Apart\n" ++
        "BEGIN:DAYLIGHT\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0200\nDTSTART:19810329T020000\nRRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU\nEND:DAYLIGHT\n" ++
        "BEGIN:STANDARD\nTZOFFSETFROM:+0200\nTZOFFSETTO:+0100\nDTSTART:19810927T030000\nRRULE:FREQ=YEARLY;UNTIL=19950924T010000Z;BYMONTH=9;BYDAY=-1SU\nEND:STANDARD\n" ++
        "BEGIN:STANDARD\nTZOFFSETFROM:+0200\nTZOFFSETTO:+0100\nDTSTART:19961027T030000\nRRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU\nEND:STANDARD\n" ++
        "END:VTIMEZONE\nBEGIN:VEVENT\nDTSTART;TZID=Apart:20260702T070000\nEND:VEVENT");
    defer apart.deinit();
    const before = Zone.fromRule("", "CET-1CEST,M3.5.0,M9.5.0/3").?;
    const change = testMoment("1996-01-01 00:00").number();
    for (0..366 * 40) |i| {
        const at = testMoment("1982-01-01 12:00").number() + @as(i64, @intCast(i)) * Time.day;
        try expectEqual(if (at < change) before.offsetAt(at) else summer.offsetAt(at), apart.events[0].zone.?.offsetAt(at));
    }

    // Not knowing the time is better than a wrong one.
    var strange = try t.parse("BEGIN:VTIMEZONE\nTZID:Strange\nBEGIN:STANDARD\nDTSTART:20000101T000000\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0200\nRRULE:FREQ=YEARLY;BYYEARDAY=5\nEND:STANDARD\nEND:VTIMEZONE\nBEGIN:VEVENT\nDTSTART;TZID=Strange:20260702T070000\nEND:VEVENT");
    defer strange.deinit();
    try expect(strange.events[0].zone == null);
    try expectText("Strange", strange.events[0].zone_name);

    // One of the system is better, if there is one.
    var known = try t.parse("BEGIN:VTIMEZONE\nTZID:Europe/Berlin\nBEGIN:STANDARD\nDTSTART:20000101T000000\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0100\nEND:STANDARD\nEND:VTIMEZONE\nBEGIN:VEVENT\nDTSTART;TZID=Europe/Berlin:20260702T070000\nEND:VEVENT");
    defer known.deinit();
    try expectEqual(berlin, known.events[0].zone.?);
}

test "writing a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const except = [_]Date{ testDate("2027-01-06"), testDate("2027-01-13") };
    const start: Moment = testMoment("2026-12-30 09:00");
    const events = [_]Event{
        .{ .uid = "a", .start = start, .end = testMoment("2026-12-30 10:00"), .zone = t.zones.get(0), .name = "Call; with, all \\ of them", .about = "One\nTwo\r", .place = "Here", .repeat = .{ .every = .week, .until = testDate("2027-07-07"), .except = &except }, .reminders = &.{ -540, 10, -540 }, .other = "BEGIN:VALARM\nTRIGGER:-PT10M\nEND:VALARM\nBEGIN:VALARM\nTRIGGER:-PT5M\nEND:VALARM\nCLASS:PUBLIC" },
        // Instead of the one on the 13th.
        .{ .uid = "a", .start = testMoment("2027-01-14 09:00"), .end = testMoment("2027-01-14 10:00"), .zone = &Zone.utc, .occurrence = testMoment("2027-01-13 08:00") },
        .{ .uid = "b", .start = .{ .date = testDate("2026-12-24") }, .end = .{ .date = testDate("2026-12-27") }, .all_day = true, .zone = t.zones.get(1), .repeat = .{ .every = .year, .times = 3, .until = testDate("2040-01-01") } },
        .{ .uid = "c", .start = start, .end = start },
        // It never happens.
        .{ .uid = "d", .start = start, .end = start, .repeat = .{ .every = .day, .times = 0 } },
    };
    var options = test_options;
    options.name = "Work";
    try expectWritten(&events, options,
        \\BEGIN:VCALENDAR
        \\VERSION:2.0
        \\PRODID:-//flitz//flitz//EN
        \\X-WR-CALNAME:Work
        \\BEGIN:VTIMEZONE
        \\TZID:Europe/Berlin
        \\BEGIN:STANDARD
        \\DTSTART:20251229T100000
        \\TZOFFSETFROM:+0100
        \\TZOFFSETTO:+0100
        \\END:STANDARD
        \\BEGIN:DAYLIGHT
        \\DTSTART:20260329T020000
        \\TZOFFSETFROM:+0100
        \\TZOFFSETTO:+0200
        \\RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
        \\END:DAYLIGHT
        \\BEGIN:STANDARD
        \\DTSTART:20261025T030000
        \\TZOFFSETFROM:+0200
        \\TZOFFSETTO:+0100
        \\RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
        \\END:STANDARD
        \\END:VTIMEZONE
        \\BEGIN:VEVENT
        \\UID:a
        \\DTSTAMP:20261228T090000Z
        \\DTSTART;TZID=Europe/Berlin:20261230T090000
        \\DTEND;TZID=Europe/Berlin:20261230T100000
        \\RRULE:FREQ=WEEKLY;UNTIL=20270707T070000Z
        \\EXDATE;TZID=Europe/Berlin:20270106T090000
        \\SUMMARY:Call\; with\, all \\ of them
        \\DESCRIPTION:One\nTwo
        \\LOCATION:Here
        \\BEGIN:VALARM
        \\TRIGGER:-PT10M
        \\END:VALARM
        \\CLASS:PUBLIC
        \\BEGIN:VALARM
        \\ACTION:DISPLAY
        \\DESCRIPTION:Reminder
        \\TRIGGER:PT9H
        \\END:VALARM
        \\END:VEVENT
        \\BEGIN:VEVENT
        \\UID:a
        \\DTSTAMP:20261228T090000Z
        \\RECURRENCE-ID;TZID=Europe/Berlin:20270113T090000
        \\DTSTART:20270114T090000Z
        \\DTEND:20270114T100000Z
        \\END:VEVENT
        \\BEGIN:VEVENT
        \\UID:b
        \\DTSTAMP:20261228T090000Z
        \\DTSTART;VALUE=DATE:20261224
        \\DTEND;VALUE=DATE:20261227
        \\RRULE:FREQ=YEARLY;COUNT=3
        \\END:VEVENT
        \\BEGIN:VEVENT
        \\UID:c
        \\DTSTAMP:20261228T090000Z
        \\DTSTART:20261230T090000
        \\END:VEVENT
        \\END:VCALENDAR
        \\
    );
}

test "long lines in a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    // Characters with two, three and four bytes at every place where a line may end, and bytes that are none.
    for (0..80) |n| for ([_][]const u8{ "\u{e4}", "\u{4e2d}", "\u{1f600}", "\xbf" }) |c| {
        var name: std.ArrayList(u8) = .empty;
        defer name.deinit(testing.allocator);
        try name.appendNTimes(testing.allocator, 'x', n);
        for (0..60) |_| try name.appendSlice(testing.allocator, c);
        const e: Event = .{ .uid = "a", .start = testMoment("2026-12-30 09:00"), .end = testMoment("2026-12-30 09:00"), .name = name.items };
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try write(testing.allocator, testing.io, &out.writer, &.{e}, test_options);
        var lines = std.mem.splitSequence(u8, out.written(), "\r\n");
        while (lines.next()) |line| {
            try expect(line.len <= 75);
            try expect(std.mem.indexOfAny(u8, line, "\r\n") == null);
            if (c[0] != 0xbf) try expect(std.unicode.utf8ValidateSlice(line));
        }
        var f = try ics.parse(testing.allocator, out.written(), &t.zones);
        defer f.deinit();
        try expectText(name.items, f.events[0].name);
    };
}

test "events with the same uid in a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const start = testMoment("2026-12-30 09:00");
    const daily: Event = .{ .uid = "a", .start = start, .end = start, .repeat = .{ .every = .day, .except = &.{testDate("2027-01-02")} } };
    var moved_one: Event = .{ .uid = "a", .start = testMoment("2027-01-02 12:00"), .end = testMoment("2027-01-02 12:00"), .occurrence = testMoment("2027-01-02 09:00") };
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const has = struct {
        fn has(o: *std.Io.Writer.Allocating, events: []const Event, text: []const u8) !bool {
            o.clearRetainingCapacity();
            try write(testing.allocator, testing.io, &o.writer, events, test_options);
            return std.mem.indexOf(u8, o.written(), text) != null;
        }
    }.has;
    try expect(try has(&out, &.{ moved_one, daily }, "RECURRENCE-ID:20270102T090000\r\n"));
    try expect(!try has(&out, &.{ moved_one, daily }, "EXDATE"));
    try expect(try has(&out, &.{daily}, "EXDATE:20270102T090000\r\n"));
    // Without the other one here.
    try expect(try has(&out, &.{moved_one}, "UID:a\r\nDTSTAMP:20261228T090000Z\r\nRECURRENCE-ID:20270102T090000\r\n"));
    // The others are at another time since then, so it is one of its own.
    moved_one.occurrence = testMoment("2027-01-02 08:00");
    try expect(try has(&out, &.{ moved_one, daily }, "UID:a-1\r\nDTSTAMP:20261228T090000Z\r\nDTSTART:20270102T120000"));
    try expect(try has(&out, &.{ moved_one, daily }, "EXDATE:20270102T090000\r\n"));
    // A program may have copied one.
    try expect(try has(&out, &.{ daily, daily }, "UID:a\r\n") and try has(&out, &.{ daily, daily }, "UID:a-2\r\n"));
    // A rule of the program is instead of one that was not known.
    var own = daily;
    own.repeat.?.except = &.{};
    own.other = "RRULE:FREQ=HOURLY\nEXDATE:20270102T090000\nCATEGORIES:RRULE";
    try expect(!try has(&out, &.{own}, "HOURLY") and !try has(&out, &.{own}, "EXDATE") and try has(&out, &.{own}, "CATEGORIES:RRULE"));
    own.repeat = null;
    try expect(try has(&out, &.{own}, "RRULE:FREQ=HOURLY\r\nEXDATE:20270102T090000\r\n"));
    // Nothing in a text can begin a line.
    own = .{ .uid = "a\nEND:VEVENT", .start = start, .end = start, .name = "x\r\nEND:VEVENT", .zone_name = "Nowhere" };
    try expect(!try has(&out, &.{own}, "\nEND:VEVENT\r\nDTSTAMP") and try has(&out, &.{own}, "SUMMARY:x\\nEND:VEVENT") and try has(&out, &.{own}, "DTSTART;TZID=Nowhere:2026"));
}

test "a calendar file is the same after reading it" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const first = testMoment("2026-02-22 09:30");
    var events: std.ArrayList(Event) = .empty;
    defer events.deinit(testing.allocator);
    var names: std.heap.ArenaAllocator = .init(testing.allocator);
    defer names.deinit();
    const zones = [_]?*const Zone{ null, &Zone.utc, t.zones.get(0), t.zones.get(1) };
    // The fourth and last Sunday, a day that not every month has, and the last day of one.
    for ([_]i32{ 0, 6, 37, 67 }) |days| for (std.enums.values(Repeat.Every)) |every| for ([_]u16{ 1, 2 }) |interval| for (0..4) |by| for (zones) |zone| for ([_]bool{ false, true }) |all_day| {
        var start = first;
        start.date = start.date.addDays(days).?;
        const monthly = every == .month or every == .year;
        if (all_day) start.time = .{};
        const uid = try std.fmt.allocPrint(names.allocator(), "{d}", .{events.items.len});
        var r: Repeat = .{ .every = every, .interval = interval };
        if (monthly) r.by_weekday = by & 1 != 0;
        if (monthly) r.last = by & 2 != 0;
        if (every == .week and by == 1) r.weekdays = .initMany(&.{ start.date.weekday(), .friday });
        if (by == 2) r.times = 5;
        if (by == 3) r.until = start.date.addDays(400).?;
        // It begins with one that there is.
        start.date = r.next(start.date, start.date).?;
        if (r.weekdays.count() == 1) r.weekdays = .empty;
        // From the 29th on the last one is the only way to say it.
        if (r.by_weekday and 28 < start.date.day) r.last = true;
        r.except = if (by == 0) &.{} else try names.allocator().dupe(Date, &.{r.next(start.date, start.date.addDays(1).?) orelse start.date});
        const end = if (all_day) Moment{ .date = start.date.addDays(2).? } else start.addMinutes(45).?;
        try events.append(testing.allocator, .{ .uid = uid, .start = start, .end = end, .all_day = all_day, .zone = if (all_day) null else zone, .repeat = r, .name = uid });
    };
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    try write(testing.allocator, testing.io, &out.writer, events.items, test_options);
    var f = try ics.parse(testing.allocator, out.written(), &t.zones);
    defer f.deinit();
    try expectEqual(events.items.len, f.events.len);
    for (events.items, f.events) |wanted, e| try testing.expectEqualDeep(wanted, e);
}

test "calendar files without memory" {
    const all = struct {
        fn all(gpa: Allocator) !void {
            var zones: ZoneList = .init(gpa, testing.io);
            defer zones.deinit();
            var f = try ics.parse(gpa, "BEGIN:VCALENDAR\nBEGIN:VTIMEZONE\nTZID:Own time\nBEGIN:STANDARD\nDTSTART:20001029T030000\nTZOFFSETFROM:+0200\nTZOFFSETTO:+0100\nEND:STANDARD\nEND:VTIMEZONE\n" ++
                "BEGIN:VEVENT\nUID:1\nDTSTART;TZID=Own time:20261224T090000\nRRULE:FREQ=WEEKLY\nEXDATE;TZID=Own time:20261231T090000\nSUMMARY:One\nCLASS:PUBLIC\nEND:VEVENT\n" ++
                "BEGIN:VEVENT\nUID:1\nRECURRENCE-ID:20270107T080000Z\nDTSTART:20270108T080000Z\nEND:VEVENT\nBEGIN:VTODO\nUID:1\nSUMMARY:x\nDUE;TZID=Own time:20270101T090000\nRRULE:FREQ=DAILY\nBEGIN:VALARM\nTRIGGER:-PT5M\nEND:VALARM\nEND:VTODO\nEND:VCALENDAR\n", &zones);
            defer f.deinit();
            var buffer: [4000]u8 = undefined;
            var w: std.Io.Writer = .fixed(&buffer);
            var options = test_options;
            options.tasks = f.tasks;
            try write(gpa, testing.io, &w, f.events, options);
        }
    }.all;
    try testing.checkAllAllocationFailures(testing.allocator, all, .{});
}

test "bad calendar files" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const good = "BEGIN:VCALENDAR\r\nBEGIN:VTIMEZONE\r\nTZID:A/B\r\nBEGIN:STANDARD\r\nDTSTART:20001029T030000\r\nTZOFFSETFROM:+0200\r\nTZOFFSETTO:+0100\r\nRRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU\r\nEND:STANDARD\r\n" ++
        "BEGIN:DAYLIGHT\r\nDTSTART:20000326T020000\r\nTZOFFSETFROM:+0100\r\nTZOFFSETTO:+0200\r\nRRULE:FREQ=YEARLY;UNTIL=20100326T010000Z;BYMONTH=3;BYDAY=-1SU\r\nEND:DAYLIGHT\r\nEND:VTIMEZONE\r\n" ++
        "BEGIN:VEVENT\r\nUID:1\r\nDTSTART;TZID=\"A/B\":20261224T090000\r\nDURATION:P1DT2H\r\nRRULE:FREQ=WEEKLY;INTERVAL=2;COUNT=9;BYDAY=TH,FR\r\nEXDATE;TZID=A/B:20261225T090000\r\nSUMMARY:a\\nb\r\n  c\r\nBEGIN:VALARM\r\nEND:VALARM\r\nEND:VEVENT\r\n" ++
        "BEGIN:VEVENT\r\nUID:1\r\nRECURRENCE-ID:20270107T080000Z\r\nDTSTART:20270108T080000Z\r\nEND:VEVENT\r\n" ++
        "BEGIN:VTODO\r\nUID:2\r\nDTSTART;TZID=A/B:20261224T090000\r\nDUE:20261225T090000Z\r\nSTATUS:COMPLETED\r\nCOMPLETED:20261224T090000Z\r\nPERCENT-COMPLETE:100\r\nPRIORITY:3\r\nBEGIN:VALARM\r\nTRIGGER;RELATED=END:-PT5M\r\nEND:VALARM\r\nEND:VTODO\r\nEND:VCALENDAR\r\n";
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    const again = struct {
        // Whatever it is, it can be written and read again.
        fn again(list: *TestList, o: *std.Io.Writer.Allocating, bytes: []const u8) !void {
            var f = ics.parse(testing.allocator, bytes, &list.zones) catch |err| return if (err == error.NotACalendar) {} else err;
            defer f.deinit();
            o.clearRetainingCapacity();
            var options = test_options;
            options.tasks = f.tasks;
            try write(testing.allocator, testing.io, &o.writer, f.events, options);
            var g = try ics.parse(testing.allocator, o.written(), &list.zones);
            defer g.deinit();
            try expectEqual(0, g.skipped);
            try expectEqual(f.events.len, g.events.len);
            try expectEqual(f.tasks.len, g.tasks.len);
        }
    }.again;
    for (0..good.len) |n| try again(&t, &out, good[0..n]);
    for (0..good.len) |i| for ([_]u8{ 0, '\n', '9', ';', 0xff }) |c| {
        var bytes = good.*;
        bytes[i] = c;
        try again(&t, &out, &bytes);
    };
    // As large as the numbers get.
    for ([_][]const u8{ "FREQ=YEARLY;INTERVAL=65535", "FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=29;INTERVAL=65535", "FREQ=DAILY;COUNT=4294967295;UNTIL=99991231T235959Z", "FREQ=WEEKLY;INTERVAL=65535;BYDAY=MO" }) |rule| for ([_][]const u8{ "00010101T000000Z", "99991230T235959Z" }) |start| {
        const text = try std.fmt.allocPrint(testing.allocator, "BEGIN:VCALENDAR\nBEGIN:VEVENT\nDTSTART:{s}\nDURATION:P4000000D\nRRULE:{s}\nEND:VEVENT\nEND:VCALENDAR\n", .{ start, rule });
        defer testing.allocator.free(text);
        try again(&t, &out, text);
    };
    // Many things that never end take no longer than others.
    const many = "BEGIN:VCALENDAR\n" ++ "BEGIN:VEVENT\n";
    const long = try testing.allocator.alloc(u8, 16 + 13 * 50000);
    defer testing.allocator.free(long);
    for (long, 0..) |*c, i| c.* = if (i < 16) many[i] else many[16 + (i - 16) % 13];
    var f = try ics.parse(testing.allocator, long, &t.zones);
    defer f.deinit();
    try expectEqual(50000, f.skipped);
}

test "colors in a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const steel = comptime flitz.Color.rgb(0x3b, 0x74, 0xc4);
    const Case = struct { []const u8, ?flitz.Color, []const u8 };
    inline for (comptime [_]Case{
        .{ "COLOR:turquoise", .rgb(0x40, 0xe0, 0xd0), "COLOR:turquoise" },
        .{ "color:SteelBlue ", .rgb(0x46, 0x82, 0xb4), "COLOR:steelblue" },
        .{ "COLOR:#3B74C4", steel, "COLOR;X-FLITZ-RGB=3b74c4:steelblue" },
        .{ "COLOR:#3B74C480", steel, "COLOR;X-FLITZ-RGB=3b74c4:steelblue" },
        .{ "COLOR:#000000", .black, "COLOR:black" },
        .{ "COLOR;X-FLITZ-RGB=3b74c4:steelblue", steel, "COLOR;X-FLITZ-RGB=3b74c4:steelblue" },
        // Another program has changed it, or does something else with this.
        .{ "COLOR;X-FLITZ-RGB=3b74c4:tomato", .rgb(0xff, 0x63, 0x47), "COLOR:tomato" },
        .{ "COLOR;X-FLITZ-RGB=+b74c4:tomato", .rgb(0xff, 0x63, 0x47), "COLOR:tomato" },
        .{ "COLOR;X-FLITZ-RGB=f63:tomato", .rgb(0xff, 0x63, 0x47), "COLOR:tomato" },
        // This stays as it is.
        .{ "COLOR:12", null, "COLOR:12" },
        .{ "COLOR:3b74c4", null, "COLOR:3b74c4" },
        .{ "COLOR:#3b74c", null, "COLOR:#3b74c" },
        .{ "COLOR:#+b74c4", null, "COLOR:#+b74c4" },
        .{ "COLOR:", null, "COLOR:" },
        .{ "COLOR:1:0:0", null, "COLOR:1:0:0" },
        .{ "BEGIN:X\nCOLOR:red\nEND:X", null, "BEGIN:X\r\nCOLOR:red\r\nEND:X" },
        .{ "COLOR:tomato\nCOLOR:12", .rgb(0xff, 0x63, 0x47), "COLOR:tomato" },
    }) |case| {
        var f = try t.event("DTSTART:20260702T070000\n" ++ case[0]);
        defer f.deinit();
        const e = f.events[0];
        try expectEqual(case[1], e.color);
        try expectEqual(null, f.color);
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try write(testing.allocator, testing.io, &out.writer, &.{e}, test_options);
        try expect(std.mem.indexOf(u8, out.written(), "DTSTART:20260702T070000\r\n" ++ case[2] ++ "\r\nEND:VEVENT\r\n") != null);
        // Another one instead of it.
        var changed = e;
        changed.color = .rgb(0, 0, 0x80);
        out.clearRetainingCapacity();
        try write(testing.allocator, testing.io, &out.writer, &.{changed}, test_options);
        var again = try ics.parse(testing.allocator, out.written(), &t.zones);
        defer again.deinit();
        try expectEqual(changed.color, again.events[0].color);
        const is_inner = comptime std.mem.startsWith(u8, case[0], "BEGIN");
        try expectText(if (is_inner) case[0] else "", again.events[0].other);
    }
    // Of the whole calendar. That of Apple is exact, wherever it is, and not all of them are colors.
    for ([_]struct { []const u8, ?flitz.Color }{
        .{ "COLOR:red", .rgb(0xff, 0, 0) },
        .{ "X-APPLE-CALENDAR-COLOR:#3B74C4FF", steel },
        .{ "COLOR:steelblue\nX-APPLE-CALENDAR-COLOR:#3B74C4", steel },
        .{ "X-APPLE-CALENDAR-COLOR:#3B74C4\nCOLOR:steelblue", steel },
        .{ "COLOR:red\nX-APPLE-CALENDAR-COLOR:", .rgb(0xff, 0, 0) },
        .{ "COLOR:12", null },
    }) |case| {
        const text = try std.fmt.allocPrint(testing.allocator, "BEGIN:VCALENDAR\n{s}\nBEGIN:VEVENT\nDTSTART:20260702T070000\nEND:VEVENT\nEND:VCALENDAR\n", .{case[0]});
        defer testing.allocator.free(text);
        var f = try ics.parse(testing.allocator, text, &t.zones);
        defer f.deinit();
        try expectEqual(case[1], f.color);
        try expectEqual(null, f.events[0].color);
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        var options = test_options;
        options.color = f.color;
        try write(testing.allocator, testing.io, &out.writer, f.events, options);
        var again = try ics.parse(testing.allocator, out.written(), &t.zones);
        defer again.deinit();
        try expectEqual(case[1], again.color);
        const is_exact = std.meta.eql(case[1], steel);
        try expectEqual(is_exact, std.mem.indexOf(u8, out.written(), "COLOR;X-FLITZ-RGB=3b74c4:steelblue\r\nX-APPLE-CALENDAR-COLOR:#3B74C4\r\nBEGIN:VEVENT") != null);
    }
}

test "reminders in a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const Case = struct { []const u8, ?i32 };
    inline for ([_]Case{
        .{ "TRIGGER:-PT10M", 10 },
        .{ "TRIGGER;RELATED=START:-P1DT2H", 26 * 60 },
        .{ "TRIGGER;RELATED=END:-PT10M", null },
        .{ "TRIGGER:PT9H\nACTION:AUDIO", -540 },
        .{ "TRIGGER:-P1W\nACTION:display", 7 * 24 * 60 },
        .{ "TRIGGER:PT0S", 0 },
        .{ "ACTION:EMAIL\nTRIGGER:-PT10M", null },
        .{ "TRIGGER:-PT90S", null },
        .{ "TRIGGER:-P4000000D", null },
        .{ "TRIGGER;VALUE=DATE-TIME:20260701T100000Z", null },
        .{ "TRIGGER:", null },
        .{ "ACTION:DISPLAY", null },
        .{ "BEGIN:X\nTRIGGER:-PT10M\nEND:X", null },
    }) |case| {
        const lines = "BEGIN:VALARM\n" ++ case[0] ++ "\nEND:VALARM";
        var f = try t.event("DTSTART:20260702T070000\n" ++ lines);
        defer f.deinit();
        const e = f.events[0];
        try testing.expectEqualSlices(i32, if (case[1]) |m| &.{m} else &.{}, e.reminders);
        try expectText(lines, e.other);
        // Another one instead of it, unless it is one that is not known here, and back.
        var changed = e;
        changed.reminders = &.{45};
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        defer out.deinit();
        try write(testing.allocator, testing.io, &out.writer, &.{changed}, test_options);
        var again = try ics.parse(testing.allocator, out.written(), &t.zones);
        defer again.deinit();
        try testing.expectEqualSlices(i32, &.{45}, again.events[0].reminders);
        try expectEqual(case[1] == null, std.mem.startsWith(u8, again.events[0].other, lines));
    }
    // Several, one of them twice, and one without an end.
    var f = try t.event("DTSTART:20260702T070000\nBEGIN:VALARM\nTRIGGER:-P1D\nEND:VALARM\nBEGIN:VALARM\nTRIGGER:-PT5M\nEND:VALARM\nBEGIN:VALARM\nTRIGGER:-PT24H\nEND:VALARM");
    defer f.deinit();
    try testing.expectEqualSlices(i32, &.{ 1440, 5 }, f.events[0].reminders);
    var open: Alarms = .{ .text = "END:X\nBEGIN:VALARM\nTRIGGER:-PT5M" };
    try expectEqual(null, open.next());
}

fn expectTask(t: *TestList, lines: []const u8, wanted: Task) !void {
    const text = try std.fmt.allocPrint(testing.allocator, "BEGIN:VCALENDAR\nBEGIN:VTODO\n{s}\nEND:VTODO\nEND:VCALENDAR\n", .{lines});
    defer testing.allocator.free(text);
    var f = try ics.parse(testing.allocator, text, &t.zones);
    defer f.deinit();
    try expect(f.events.len == 0 and f.skipped == 0 and f.tasks.len == 1);
    try testing.expectEqualDeep(wanted, f.tasks[0]);
}

test "tasks in a calendar file" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const berlin = t.zones.get(0);
    try expectTask(&t, "", .{});
    try expectTask(&t, "UID:a\nDTSTAMP:20261201T000000Z\nSUMMARY:Water\\, and\nDESCRIPTION:One\\nTwo\nLOCATION:Home\nCOLOR:steelblue\nPRIORITY:1\nCLASS:PRIVATE", .{ .uid = "a", .name = "Water, and", .about = "One\nTwo", .place = "Home", .color = flitz.Color.named("steelblue"), .priority = 1, .other = "CLASS:PRIVATE" });
    // When it is due counts more than when it begins.
    const day: Moment = .{ .date = testDate("2026-12-30") };
    try expectTask(&t, "DUE;VALUE=DATE:20261230", .{ .due = day, .all_day = true });
    try expectTask(&t, "DTSTART;TZID=Europe/Berlin:20261229T090000\nDUE;VALUE=DATE:20261230", .{ .start = .{ .date = testDate("2026-12-29") }, .due = day, .all_day = true });
    try expectTask(&t, "DTSTART;VALUE=DATE:20261230\nDUE;TZID=Europe/Berlin:20261230T170000", .{ .start = day, .due = testMoment("2026-12-30 17:00"), .zone = berlin });
    // By the clocks where it begins.
    try expectTask(&t, "DUE:20261230T160000Z\nDTSTART;TZID=Europe/Berlin:20261230T090000", .{ .start = testMoment("2026-12-30 09:00"), .due = testMoment("2026-12-30 17:00"), .zone = berlin });
    try expectTask(&t, "DUE;TZID=Nowhere:20261230T160000", .{ .due = testMoment("2026-12-30 16:00"), .zone_name = "Nowhere" });
    try expectTask(&t, "DTSTART:20261230T090000\nDURATION:PT90M", .{ .start = testMoment("2026-12-30 09:00"), .due = testMoment("2026-12-30 10:30") });
    try expectTask(&t, "DTSTART;VALUE=DATE:20261230\nDURATION:P1DT1H", .{ .start = day, .due = .{ .date = testDate("2026-12-31") }, .all_day = true });
    try expectTask(&t, "DURATION:PT90M", .{});
    // How far it is.
    try expectTask(&t, "STATUS:IN-PROCESS\nPERCENT-COMPLETE:40", .{ .state = .started, .percent = 40 });
    try expectTask(&t, "STATUS:CANCELLED", .{ .state = .canceled });
    try expectTask(&t, "PERCENT-COMPLETE:100", .{ .state = .done, .percent = 100 });
    try expectTask(&t, "COMPLETED;TZID=Europe/Berlin:20261230T100000", .{ .state = .done, .percent = 100, .done_at = testMoment("2026-12-30 09:00") });
    try expectTask(&t, "STATUS:NEEDS-ACTION\nCOMPLETED:20261230T100000Z", .{});
    for ([_][]const u8{ "-5", "101", "x", "" }) |v| {
        var buffer: [100]u8 = undefined;
        try expectTask(&t, try std.fmt.bufPrint(&buffer, "PERCENT-COMPLETE:{s}\nPRIORITY:{s}", .{ v, v }), .{});
    }
    // Before which time.
    const alarms = "BEGIN:VALARM\nTRIGGER:-PT10M\nEND:VALARM\nBEGIN:VALARM\nTRIGGER;RELATED=END:-PT1H\nEND:VALARM";
    const nine = testMoment("2026-12-30 09:00");
    try expectTask(&t, alarms, .{ .other = alarms });
    try expectTask(&t, "DUE:20261230T090000\n" ++ alarms, .{ .due = nine, .reminders = &.{ 10, 60 }, .other = alarms });
    try expectTask(&t, "DTSTART:20261230T090000\n" ++ alarms, .{ .start = nine, .reminders = &.{10}, .other = alarms });
    try expectTask(&t, "DTSTART:20261230T090000\nDUE:20261230T090000\n" ++ alarms, .{ .start = nine, .due = nine, .reminders = &.{60}, .other = alarms });
    // It repeats from when it begins, or else from when it is due.
    const except = [_]Date{testDate("2026-12-31")};
    try expectTask(&t, "DTSTART:20261230T090000\nRRULE:FREQ=DAILY\nEXDATE:20261231T090000", .{ .start = nine, .repeat = .{ .every = .day, .except = &except } });
    try expectTask(&t, "RRULE:FREQ=WEEKLY;COUNT=3\nDUE;VALUE=DATE:20261230", .{ .due = day, .all_day = true, .repeat = .{ .every = .week, .times = 3 } });
    // Both dates move to the first day that fits, here a Friday.
    try expectTask(&t, "DTSTART;VALUE=DATE:20261230\nDUE;VALUE=DATE:20261231\nRRULE:FREQ=WEEKLY;BYDAY=FR", .{ .start = .{ .date = testDate("2027-01-01") }, .due = .{ .date = testDate("2027-01-02") }, .all_day = true, .repeat = .{ .every = .week } });
    try expectTask(&t, "DUE:20261230T090000\nRRULE:FREQ=DAILY;UNTIL=20261201T000000", .{ .due = nine });
    // What cannot be said here stays as it is, and its days get another zone if they need one.
    const odd = "RRULE:FREQ=MONTHLY;BYMONTHDAY=1,15\n";
    try expectTask(&t, "DTSTART:20261230T090000\n" ++ odd ++ "EXDATE;TZID=Europe/Berlin:20261231T090000", .{ .start = nine, .repeats_more = true, .other = odd ++ "EXDATE:20261231T080000Z" });
    try expectTask(&t, "RRULE:FREQ=DAILY", .{ .repeats_more = true, .other = "RRULE:FREQ=DAILY" });
    try expectTask(&t, "DUE:20261230T090000\nRRULE:FREQ=DAILY\nRRULE:FREQ=WEEKLY", .{ .due = nine, .repeats_more = true, .other = "RRULE:FREQ=DAILY\nRRULE:FREQ=WEEKLY" });
    try expectTask(&t, "DUE:20261230T090000\nRRULE:FREQ=DAILY\nRDATE:20261230T120000", .{ .due = nine, .repeat = .{ .every = .day }, .repeats_more = true, .other = "RDATE:20261230T120000" });
    try expectTask(&t, "RECURRENCE-ID;TZID=Europe/Berlin:20261231T090000", .{ .other = "RECURRENCE-ID:20261231T080000Z" });

    // A time that is none, and no end.
    var f = try t.parse("BEGIN:VTODO\nDUE:tomorrow\nEND:VTODO\nBEGIN:VTODO\nDTSTART:x\nEND:VTODO\nBEGIN:VTODO\nSUMMARY:x");
    defer f.deinit();
    try expect(f.skipped == 3 and f.tasks.len == 0);
}

test "writing tasks" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    const tokyo = t.zones.get(1);
    const nine = testMoment("2026-12-30 09:00");
    const day: Moment = .{ .date = testDate("2026-12-30") };
    var options = test_options;
    options.tasks = &.{
        .{ .uid = "a", .due = day, .all_day = true, .zone = tokyo, .name = "One; two", .about = "x\ny", .place = "Here", .color = flitz.Color.named("steelblue"), .priority = 200, .reminders = &.{ 1440, -540 }, .percent = 100 },
        .{ .uid = "a", .state = .done, .done_at = nine, .percent = 20, .reminders = &.{5} },
        .{ .uid = "a", .state = .started, .percent = 20, .start = nine, .reminders = &.{5}, .other = "RECURRENCE-ID:20261230T000000Z\nBEGIN:VALARM\nTRIGGER:-PT9M\nEND:VALARM\nCLASS:PUBLIC" },
        .{ .uid = "b", .state = .canceled, .done_at = nine },
        .{ .uid = "c", .start = nine, .due = nine.addMinutes(24 * 60), .repeat = .{ .every = .week, .weekdays = .initOne(.friday), .except = &.{ testDate("2027-01-08"), testDate("2027-01-15") } }, .other = "RRULE:FREQ=HOURLY" },
        .{ .uid = "d", .repeat = .{ .every = .day }, .other = "RRULE:FREQ=HOURLY" },
    };
    try expectWritten(&.{}, options,
        \\BEGIN:VCALENDAR
        \\VERSION:2.0
        \\PRODID:-//flitz//flitz//EN
        \\BEGIN:VTODO
        \\UID:a
        \\DTSTAMP:20261228T090000Z
        \\DUE;VALUE=DATE:20261230
        \\STATUS:NEEDS-ACTION
        \\PERCENT-COMPLETE:99
        \\PRIORITY:9
        \\SUMMARY:One\; two
        \\DESCRIPTION:x\ny
        \\LOCATION:Here
        \\COLOR:steelblue
        \\BEGIN:VALARM
        \\ACTION:DISPLAY
        \\DESCRIPTION:Reminder
        \\TRIGGER;RELATED=END:-P1D
        \\END:VALARM
        \\BEGIN:VALARM
        \\ACTION:DISPLAY
        \\DESCRIPTION:Reminder
        \\TRIGGER;RELATED=END:PT9H
        \\END:VALARM
        \\END:VTODO
        \\BEGIN:VTODO
        \\UID:a-2
        \\DTSTAMP:20261228T090000Z
        \\STATUS:COMPLETED
        \\COMPLETED:20261230T090000Z
        \\PERCENT-COMPLETE:100
        \\END:VTODO
        \\BEGIN:VTODO
        \\UID:a
        \\DTSTAMP:20261228T090000Z
        \\DTSTART:20261230T090000
        \\STATUS:IN-PROCESS
        \\PERCENT-COMPLETE:20
        \\RECURRENCE-ID:20261230T000000Z
        \\CLASS:PUBLIC
        \\BEGIN:VALARM
        \\ACTION:DISPLAY
        \\DESCRIPTION:Reminder
        \\TRIGGER:-PT5M
        \\END:VALARM
        \\END:VTODO
        \\BEGIN:VTODO
        \\UID:b
        \\DTSTAMP:20261228T090000Z
        \\STATUS:CANCELLED
        \\END:VTODO
        \\BEGIN:VTODO
        \\UID:c
        \\DTSTAMP:20261228T090000Z
        \\DTSTART:20270101T090000
        \\DUE:20270102T090000
        \\RRULE:FREQ=WEEKLY;BYDAY=FR
        \\EXDATE:20270108T090000,20270115T090000
        \\STATUS:NEEDS-ACTION
        \\END:VTODO
        \\BEGIN:VTODO
        \\UID:d
        \\DTSTAMP:20261228T090000Z
        \\STATUS:NEEDS-ACTION
        \\RRULE:FREQ=HOURLY
        \\END:VTODO
        \\END:VCALENDAR
        \\
    );
}

test "tasks are the same after reading them" {
    var t: TestList = undefined;
    try t.init();
    defer t.zones.deinit();
    var tasks: std.ArrayList(Task) = .empty;
    defer tasks.deinit(testing.allocator);
    var names: std.heap.ArenaAllocator = .init(testing.allocator);
    defer names.deinit();
    const start = testMoment("2026-06-30 09:30");
    for ([_]?*const Zone{ null, &Zone.utc, t.zones.get(0), t.zones.get(1) }) |zone| for (std.enums.values(Task.State)) |state| for ([_]bool{ false, true }) |all_day| for (0..4) |times| {
        const at: Moment = if (all_day) .{ .date = start.date } else start;
        const has_time = times != 0;
        try tasks.append(testing.allocator, .{
            .uid = try std.fmt.allocPrint(names.allocator(), "{d}", .{tasks.items.len}),
            .start = if (times & 1 != 0) at else null,
            // In winter, when the clocks are different.
            .due = if (times & 2 != 0) .{ .date = testDate("2026-12-31"), .time = at.time } else null,
            .all_day = all_day and has_time,
            .zone = if (all_day or !has_time) null else zone,
            .state = state,
            .done_at = if (state == .done) start else null,
            .percent = if (state == .done) 100 else 30,
            .priority = 5,
            .name = "Name",
            .repeat = if (has_time) .{ .every = .month, .last = true, .until = testDate("2027-08-31"), .except = &.{testDate("2027-02-28")} } else null,
        });
    };
    // The zones are described for tasks, too, also if nobody else knows them.
    const own = Zone.fromRule("Own time", "OWN-3:30").?;
    try tasks.append(testing.allocator, .{ .uid = "own", .due = start, .zone = &own });
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var options = test_options;
    options.tasks = tasks.items;
    try write(testing.allocator, testing.io, &out.writer, &.{}, options);
    var f = try ics.parse(testing.allocator, out.written(), &t.zones);
    defer f.deinit();
    try expect(f.skipped == 0 and f.tasks.len == tasks.items.len);
    const last = tasks.items.len - 1;
    for (tasks.items[0..last], f.tasks[0..last]) |wanted, task| try testing.expectEqualDeep(wanted, task);
    try expectEqual(12_600, f.tasks[last].zone.?.offsetAt(start.number()));

    var task = f.tasks[0];
    task.setDone(testing.io, true);
    try expect(task.state == .done and task.done_at != null and task.percent == 100);
    const when = task.done_at;
    task.setDone(testing.io, true);
    try expectEqual(when, task.done_at);
    task.setDone(testing.io, false);
    try expect(task.state == .open and task.done_at == null and task.percent == 0);
}

test "finishing a task that repeats" {
    const io = testing.io;
    const nine = testMoment("2026-12-30 09:00");
    // It begins a day before it is due.
    var t: Task = .{ .start = nine, .due = testMoment("2026-12-31 17:00"), .state = .started, .percent = 40, .name = "Water", .uid = "a", .reminders = &.{10}, .repeat = .{ .every = .week, .times = 4, .except = &.{testDate("2027-01-06")} } };
    var wanted = t;
    wanted.start = testMoment("2027-01-13 09:00");
    wanted.due = testMoment("2027-01-14 17:00");
    wanted.state = .open;
    wanted.percent = 0;
    // What is left out counts, too.
    wanted.repeat.?.times = 2;
    try expect(t.finish(io, null));
    try testing.expectEqualDeep(wanted, t);
    // The last one.
    try expect(t.finish(io, testDate("2026-12-01")));
    try expectEqual(testMoment("2027-01-21 17:00"), t.due.?);
    try expect(!t.finish(io, null));
    try expect(t.state == .done and t.done_at != null and t.due.?.eql(testMoment("2027-01-21 17:00")));

    // Those that are due before a day are left out, but not that day itself, and it is at least the next one.
    const daily: Task = .{ .due = nine, .repeat = .{ .every = .day } };
    for ([_]*const [10]u8{ "2026-12-01", "2026-12-30", "2026-12-31", "2027-01-05" }, [_]*const [10]u8{ "2026-12-31", "2026-12-31", "2026-12-31", "2027-01-05" }) |from, due| {
        try expectEqual(testDate(due), daily.next(testDate(from)).?.due.?.date);
    }
    var longer = daily;
    longer.start = testMoment("2026-12-28 09:00");
    try expectEqual(testDate("2027-01-05"), longer.next(testDate("2027-01-05")).?.due.?.date);
    try expectEqual(testDate("2027-01-03"), longer.next(testDate("2027-01-05")).?.start.?.date);
    // The others are done.
    for ([_]Task{ .{}, .{ .due = nine }, .{ .repeat = .{ .every = .day } }, .{ .due = nine, .repeats_more = true, .other = "RRULE:FREQ=HOURLY" }, .{ .due = .{ .date = testDate("9999-12-31") }, .repeat = .{ .every = .day } } }) |one| {
        var other = one;
        try expect(!other.finish(io, null) and other.state == .done);
        try expectEqual(one.due, other.due);
    }
}

test "moving a task" {
    var arena_: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_.deinit();
    const arena = arena_.allocator();
    const nine = testMoment("2026-12-30 09:00");
    const When = Planner.When;
    const at = struct {
        fn at(text: *const [16]u8, all_day: bool, occurrence: ?Date) When {
            return .{ .start = testMoment(text), .end = testMoment(text), .all_day = all_day, .occurrence = occurrence };
        }
    }.at;
    // The start keeps its distance, also over midnight.
    var t: Task = .{ .start = nine, .due = testMoment("2026-12-31 17:00") };
    try expect(try t.moveTo(arena, at("2027-01-02 02:30", false, null)));
    try expectEqual(testMoment("2027-01-02 02:30"), t.due.?);
    try expectEqual(testMoment("2026-12-31 18:30"), t.start.?);
    // To whole days and back it only keeps the days.
    try expect(try t.moveTo(arena, at("2027-01-05 00:00", true, null)));
    try testing.expectEqualDeep(Task{ .start = testMoment("2027-01-03 00:00"), .due = testMoment("2027-01-05 00:00"), .all_day = true }, t);
    try expect(try t.moveTo(arena, at("2027-01-04 10:15", false, null)));
    try testing.expectEqualDeep(Task{ .start = testMoment("2027-01-02 00:00"), .due = testMoment("2027-01-04 10:15") }, t);
    // With only a start it is that.
    t = .{ .start = nine };
    try expect(try t.moveTo(arena, at("2026-12-29 08:00", false, null)));
    try testing.expectEqualDeep(Task{ .start = testMoment("2026-12-29 08:00") }, t);
    // Without a date it gets one.
    t = .{ .repeat = .{ .every = .day } };
    try expect(t.entry(null).hidden and t.entry(null).all_day and t.entry(null).repeat == null);
    try expect(try t.moveTo(arena, at("2026-12-29 08:00", false, null)));
    try testing.expectEqualDeep(Task{ .due = testMoment("2026-12-29 08:00") }, t);
    t = .{ .state = .started };
    try expect(try t.moveTo(arena, at("2026-12-29 00:00", true, null)));
    try testing.expectEqualDeep(Task{ .due = testMoment("2026-12-29 00:00"), .all_day = true, .state = .started }, t);
    t = .{};
    var there = at("2026-12-29 08:00", false, null);
    there.zone = &Zone.utc;
    try expect(try t.moveTo(arena, there));
    try expectEqual(&Zone.utc, t.zone.?);
    // At the end of time it stays as it is.
    t = .{ .start = nine, .due = testMoment("2026-12-30 10:00"), .repeat = .{ .every = .day } };
    const old = t;
    try expect(!try t.moveTo(arena, at("9999-12-31 10:00", false, testDate("2026-12-29"))));
    try testing.expectEqualDeep(old, t);

    // A later one is moved, and all of them with it.
    t = .{ .due = nine, .repeat = .{ .every = .week, .weekdays = .initOne(.wednesday), .except = &.{testDate("2027-01-06")} } };
    try expect(try t.moveTo(arena, at("2027-01-14 11:00", false, testDate("2027-01-13"))));
    try testing.expectEqualDeep(Task{ .due = testMoment("2026-12-31 11:00"), .repeat = .{ .every = .week, .weekdays = .initOne(.thursday), .except = &.{testDate("2027-01-07")} } }, t);
    // If it begins on another day the rule is for that one.
    t = .{ .start = nine, .due = testMoment("2026-12-31 01:00"), .repeat = .{ .every = .week, .weekdays = .initOne(.wednesday) } };
    try expect(try t.moveTo(arena, at("2026-12-31 20:00", false, null)));
    try testing.expectEqualDeep(Task{ .start = testMoment("2026-12-31 04:00"), .due = testMoment("2026-12-31 20:00"), .repeat = .{ .every = .week, .weekdays = .initOne(.thursday) } }, t);
}

test "taking the date from a task" {
    var t: Task = .{ .uid = "a", .name = "Water", .place = "Here", .state = .started, .percent = 40, .start = testMoment("2026-12-30 09:00"), .due = testMoment("2026-12-31 09:00"), .zone = &Zone.utc, .zone_name = "UTC", .reminders = &.{10}, .repeat = .{ .every = .day } };
    t.removeDate();
    try testing.expectEqualDeep(Task{ .uid = "a", .name = "Water", .place = "Here", .state = .started, .percent = 40 }, t);
    try expect(t.entry(null).hidden);
    t = .{ .due = testMoment("2026-12-31 00:00"), .all_day = true };
    t.removeDate();
    try testing.expectEqualDeep(Task{}, t);
}

test "leaving out one day of a task" {
    var arena_: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_.deinit();
    const arena = arena_.allocator();
    const t: Task = .{ .due = testMoment("2026-12-30 09:00"), .repeat = .{ .every = .day, .times = 2 } };
    // The first one is over, and of the others the day is known.
    var one = (try t.without(arena, testDate("2026-12-30"))).?;
    try testing.expectEqualDeep(Task{ .due = testMoment("2026-12-31 09:00"), .repeat = .{ .every = .day, .times = 1 } }, one);
    try expect(try one.without(arena, testDate("2026-12-31")) == null);
    one = (try t.without(arena, testDate("2026-12-31"))).?;
    try testing.expectEqualDeep(Task{ .due = testMoment("2026-12-30 09:00"), .repeat = .{ .every = .day, .times = 2, .except = &.{testDate("2026-12-31")} } }, one);
    try expect(one.next(null) == null);
    try expect(try (Task{ .due = testMoment("2026-12-30 09:00") }).without(arena, testDate("2026-12-30")) == null);
}
