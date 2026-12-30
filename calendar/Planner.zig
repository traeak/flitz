// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! One or more days beside each other with the hours down the side, and what is to happen in them. It asks the program for
//! the entries. The user drags over an empty place to add one, drags one to move it, and drags its upper or lower edge to
//! make it longer or shorter, if the source can do that. Held at a side it goes to other days. What is dragged from other widgets can
//! be dropped here, too, and an entry elsewhere. FLTK 2 has no such widget.
//!
//! An entry may go over midnight, and is then seen in both days. Those at the same time are beside each other. Entries for whole
//! days are in rows of their own above the hours. One that repeats is seen on all days on which it happens.
//!
//! One that is a task has a box in front of its name, which the user checks when it is done.
//!
//! An entry can have a time zone of its own, and is shown at the time that it is in the one of the planner then.
//!
//! It can also show a month, with the weeks below each other and each entry as one line, or a list of what is to happen from a
//! day on, without the days that have nothing.

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const Event = flitz.Event;
const Calendar = flitz.Calendar;
const Canvas = flitz.Canvas;
const Color = flitz.Color;
const Date = flitz.Date;
const Group = flitz.Group;
const Input = flitz.Input;
const Moment = @import("Moment.zig");
const Repeat = @import("Repeat.zig");
const ScrollArea = flitz.ScrollArea;
const Scrollbar = flitz.Scrollbar;
const Style = flitz.Style;
const Time = flitz.Time;
const Tooltip = flitz.Tooltip;
const Widget = flitz.Widget;
const in_place = flitz.in_place;
const Zone = @import("Zone.zig");
const boxes = flitz.boxes;
const label_text = flitz.label;
const platform = flitz.platform;
const Rectangle = flitz.Rectangle;
const Planner = @This();
const Editing = in_place.Of(Planner, "renaming", .{ .give = giveName });

const Error = Widget.Error;

/// The button color is behind the names of the days and the hours.
pub var default_style: Style = .{ .parent = &Style.default };
/// The field in which a name is edited.
pub var editor_style: Style = .{ .parent = &Input.default_style, .box = &boxes.border.symbol };

/// Where an entry is, or should be.
pub const When = struct {
    start: Moment,
    /// At midnight it is the start of the next day.
    end: Moment,
    /// For whole days, such as a holiday. What the user makes then goes from midnight to midnight.
    all_day: bool = false,
    /// For an entry that repeats: the user has moved the one that began on this day before. The program can move all of them,
    /// see Repeat.shifted(), or add this day to "except" and make a new entry for it, or ask.
    occurrence: ?Date = null,
    /// For an entry with a zone: it is the same one, and the start, end and occurrence are in it.
    zone: ?*const Zone = null,
};

pub const Entry = struct {
    start: Moment,
    /// At midnight it is the start of the next day.
    end: Moment,
    /// Above the hours. It is for all days that it touches, whatever the times are.
    all_day: bool = false,
    /// If it happens again. The start is that of the first time.
    repeat: ?Repeat = null,
    /// Where the start and end are meant, and the days on which it repeats. If null it is at these times wherever the user is.
    /// Not for whole days.
    zone: ?*const Zone = null,
    /// Only has to be valid until the next entry is asked for. There are no @ codes in it.
    name: []const u8 = "",
    color: ?Color = null,
    /// Only in the tooltip, below the name and the time.
    place: []const u8 = "",
    about: []const u8 = "",
    /// So many minutes before the start somebody wants to know about it, in any order. Below 0 it is after it, as for whole days, which
    /// begin at midnight: -9 * 60 is at 9 o'clock on the first day. The planner does not show them. They are for Reminders, and only
    /// have to be valid until the next entry is asked for.
    reminders: []const i32 = &.{},
    /// The user was told and wants to know it again, see Reminders.again().
    again: ?Again = null,
    /// If empty it is all of the above.
    tooltip: []const u8 = "",
    /// The user cannot change, rename or remove it, but still check it.
    read_only: bool = false,
    /// For a task: if it is done. Then there is a box in front of the name, see Source.VTable.check. If it repeats only that of the first
    /// one can be checked, as the program goes on to the next one then, see ics.Task.finish().
    /// It can be moved, but not made longer: without a length it stays like that, wherever it is dragged.
    check: ?bool = null,
    /// It is not shown, such as a task without a date, but still counts, so that the others keep their numbers. Reminders tell it.
    hidden: bool = false,
};

/// A reminder that was put off. It has to be told only once, so it may stay in the entry afterwards.
pub const Again = struct {
    /// In UTC.
    at: Moment,
    /// Which one, if it repeats, see Reminders.Due. It is not told if the entry does not begin on this day any more.
    occurrence: ?Date = null,
};

/// The program has the entries, in any order. What is null here the user cannot do. All of these may add and remove entries,
/// but not destroy the planner, and it asks for all of them again afterwards.
pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        count: *const fn (*anyopaque) usize,
        entry: *const fn (*anyopaque, usize) Error!Entry,
        /// Returns the number of the new one, or null if there is none. If there is a "rename" the user can type its name then.
        add: ?*const fn (*anyopaque, When) Error!?usize = null,
        /// The entry should be at another time. Returns its number, which may be another one than before, or null if it stays
        /// where it was.
        change: ?*const fn (*anyopaque, entry: usize, When) Error!?usize = null,
        /// If it repeats this is for the one that begins on this day, in its own zone if it has one; then the program can add that to "except". False if it
        /// stays.
        remove: ?*const fn (*anyopaque, entry: usize, occurrence: ?Date) Error!bool = null,
        /// Keep the name, or return false if it cannot be used; then the field stays open. The text is gone afterwards.
        rename: ?*const fn (*anyopaque, entry: usize, name: []const u8) Error!bool = null,
        /// The user has clicked on the box of an entry with a "check", or pressed the space key. Returns its number as "change" does.
        check: ?*const fn (*anyopaque, entry: usize, checked: bool) Error!?usize = null,
        /// Something of another widget is dragged over the planner, see app.current.dragged_from. Returns the number of the entry that it is,
        /// such as a hidden one without a date, or null if it is none. The user sees where it would be, and "change" is called when it
        /// is dropped. This is asked again for every movement, and at the end, so it must not change anything.
        dragged: ?*const fn (*anyopaque) Error!?usize = null,
    };
};

/// For entries that can be dragged to other widgets and programs.
pub const Dragging = struct {
    context: *anyopaque,
    /// The user has dragged the current entry out of the planner. Calls app.startDrag or app.startDragFiles with the widget of the planner.
    /// False if this one stays here. If the user comes back with it, it is moved as if it had not been outside. So it is only the sides inside of
    /// the planner that turn the page then.
    start: *const fn (*anyopaque, *Planner) app.Error!bool,
};

pub const Reason = enum {
    /// Another entry is the current one, or none.
    selected,
    /// A double click on the current one, or the enter key if when.enter_key is set.
    activated,
    /// The current one is new.
    added,
    /// The current one is at another time.
    changed,
    /// The current one is the next one now, if there is one.
    removed,
    /// The current one is done now, or not any more.
    checked,
    /// Other days are shown.
    turned,
    /// In an agenda a click on the name of a day, but not beside it in the same line. In a month one on its number, or on how many of its entries have no room there. The program could show only
    /// this day then, see "chosen_day".
    day,
};

pub const Kind = enum {
    /// So many beside each other, see "days".
    days,
    /// The weeks of a month below each other.
    month,
    /// A list with the days one after the other, but only those that have entries, unless "shows_empty_days" is set. It begins with
    /// the day of showDay().
    agenda,
};

/// How long the user has to hold an entry at a side before other days are shown, and then for each further page. In seconds.
pub var turn_delay: f64 = 0.8;
/// How often it looks where the mouse is meanwhile.
const tick = 0.05;
/// Turns the page by the mouse or the keys now, and tells the program. This does not end the dragging.
var turning: ?*const Planner = null;

/// What an agenda without entries says.
pub var nothing_text: []const u8 = "Nothing is planned";

const hour = 60 * 60;
/// In seconds since the year 1 began.
const Span = struct {
    start: i64,
    end: i64,
    all_day: bool = false,

    fn of(e: Entry) Span {
        const start = e.start.number();
        const end = @max(start, e.end.number());
        if (!e.all_day) return .{ .start = start, .end = end };
        const midnight = dayOf(start);
        return .{ .start = midnight, .end = @max(midnight + Time.day, -dayOf(-end)), .all_day = true };
    }

    fn when(s: Span, occurrence: ?Date) ?When {
        return .{
            .start = Moment.fromNumber(s.start) orelse return null,
            .end = Moment.fromNumber(s.end) orelse return null,
            .all_day = s.all_day,
            .occurrence = occurrence,
        };
    }
};

/// When the day of this time began.
fn dayOf(seconds: i64) i64 {
    return @divFloor(seconds, Time.day) * Time.day;
}

/// What is seen of an entry in one day, or in all of its days if it is for whole days.
const Piece = struct {
    entry: usize,
    /// If it repeats: the day on which this one begins, in the zone of the entry.
    occurrence: ?Date,
    all_day: bool = false,
    /// Counted from where one begins to read.
    column: i32,
    /// Only for whole days this may be another one.
    last: i32,
    /// In seconds of the day. It has room for one line, even if it is shorter than that. For whole days it is far above all others.
    top: i32,
    bottom: i32,
    /// If these are the ends of the entry.
    starts: bool,
    ends: bool,
    /// It repeats, and this is not the first one.
    is_later: bool = false,
    /// Which one of those that are beside each other, and how many these are. For whole days it is the row. In an agenda it is the
    /// line, where the names of the days are lines, too.
    lane: i32 = 0,
    lanes: i32 = 1,

    fn before(_: void, a: Piece, b: Piece) bool {
        if (a.column != b.column) return a.column < b.column;
        if (a.top != b.top) return a.top < b.top;
        // The longer ones are first.
        if (a.last != b.last) return b.last < a.last;
        if (a.bottom != b.bottom) return b.bottom < a.bottom;
        return a.entry < b.entry;
    }

    /// If it is the first part of an entry that is shown. The keys only go to these, or one that goes on behind others would
    /// lead back to its start.
    fn leads(piece: Piece) bool {
        return piece.starts or piece.column == 0;
    }

    /// For the keys, a day in an agenda that has no entries. The occurrence is this day.
    fn ofDay(date: Date, name: Name) Piece {
        return .{ .entry = none, .occurrence = date, .column = name.column, .last = name.column, .top = 0, .bottom = 0, .starts = true, .ends = true, .lane = name.line };
    }

    fn isDay(piece: Piece) bool {
        return piece.entry == none;
    }

    const none = std.math.maxInt(usize);

    /// If they are parts of the same one.
    fn isSame(a: Piece, b: Piece) bool {
        return a.entry == b.entry and std.meta.eql(a.occurrence, b.occurrence);
    }
};

/// Of a day in an agenda.
const Name = struct { column: i32, line: i32 };

const Sizes = struct {
    line: i32 = 1,
    pad: i32 = 0,
    /// The one with the names of the days.
    header: i32 = 0,
    /// The width of the hours at the side.
    side: i32 = 0,
    hour: i32 = 1,
    /// One for whole days, and every line in a month.
    row: i32 = 1,
    /// The width of the number of a day in a month.
    number: i32 = 0,
    /// Of the box of a task.
    check: i32 = 0,
};

const Push = enum {
    nothing,
    /// On an entry, or its edge, that did not move yet.
    hold,
    hold_start,
    hold_end,
    /// On the box of a task.
    check,
    /// Beside the entries.
    empty,
    move,
    start,
    end,
    new,
    /// Something from elsewhere, see "arriving".
    drop,
    /// The current one is outside, see "dragging".
    away,
    /// After the escape key.
    stopped,

    fn isMoving(p: Push) bool {
        return switch (p) {
            .move, .start, .end, .new, .drop => true,
            else => false,
        };
    }
};

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// Also needs a "change" in the source.
dragging: ?Dragging = null,
/// The first day that is shown. Change it with showDay() or turn().
first: Date,
/// How many days are shown. Call group.widget.relayout() after setting this and the next ones.
days: u8 = 7,
/// Call entriesChanged() and showDay() after changing it.
kind: Kind = .days,
/// How many days an agenda is for.
agenda_days: u16 = 90,
/// If an agenda also has the names of the days without entries, such as for dropping something there. Call entriesChanged() after
/// setting it.
shows_empty_days: bool = false,
/// If a month has the numbers of the weeks at the side, by the rules of ISO.
shows_weeks: bool = false,
/// The height of an hour. If null it follows the size of the text.
hour_height: ?i32 = null,
/// At other times the background is darker. It begins with these.
work_start: Time = .{ .hour = 8 },
work_end: Time = .{ .hour = 18 },
/// In minutes. What the user moves goes to multiples of this.
step: u16 = 15,
/// If the user can add entries for whole days, and drag others there. Else there are only rows for them if there are such entries.
all_day_row: bool = false,
/// If there are more rows of these the last one tells how many are not shown, and a click there shows them. In a month there are
/// as many as have room, and this is how many it should have room for, see Widget.measure.
most_rows: u8 = 3,
/// How long one is that is added with the keyboard or a double click, in minutes.
usual_length: u16 = 60,
/// The time zone in which entries are shown that have one. Null for that of the user. Call entriesChanged() after setting it.
zone: ?*const Zone = null,
/// For the line that shows what time it is. Null for the time that it is.
now: ?Moment = null,
/// How many hours, and digits in the name of an entry, it should have room for, see Widget.measure. An agenda has room for two
/// lines instead of each hour.
wanted_hours: u8 = 8,
wanted_digits: u8 = 11,
area: ScrollArea,
/// Why it called back.
reason: Reason = .selected,
/// See Reason.day.
chosen_day: ?Date = null,
/// The entry with the focus, which may be in a day that is not shown.
current: ?usize = null,
/// If the current one repeats: the day on which the one that was chosen begins, in the zone of the entry. After setCurrent() the next layout finds it.
occurrence: ?Date = null,
/// In an agenda with "shows_empty_days" the arrow keys also go to days without entries, and this is the one where they are, for adding an entry with the
/// insert key. Then "current" is null.
current_day: ?Date = null,
sizes: Sizes = .{},
/// Those in the days that are shown, in the order of days and times.
pieces: std.ArrayList(Piece) = .empty,
/// The days that an agenda has, and in which line their names are.
names: std.ArrayList(Name) = .empty,
/// If it shows the ones without entries: the pieces with these days between them, see Piece.ofDay().
stops: std.ArrayList(Piece) = .empty,
/// What these were made for. Null if there are other entries.
placed: ?struct { first: Date, days: i32, kind: Kind, shortest: i32 } = null,
/// In a month: how many lines there would be in each day.
lines: [6 * 7]i32 = @splat(0),
/// Where the hours were scrolled to before something else was shown.
hours_y: ?i32 = null,
/// Those for whole days that there are, or lines in an agenda, that have room, and if the user wants to see all of them.
rows: i32 = 0,
shown_rows: i32 = 0,
all_rows: bool = false,
/// Is scrolled into view with the next layout.
wanted: union(enum) { nothing, time: i32, entry: struct { usize, ?Date } } = .nothing,
push: Push = .nothing,
/// Where the mouse button went down, and for an entry how far that was from its start.
pushed_at: i64 = 0,
/// If that was in the rows for whole days.
pushed_row: bool = false,
/// Where the entry that is moved or added would be, and in which row if it is for whole days.
offered: ?Span = null,
offered_row: i32 = 0,
/// What is dragged here from elsewhere, with the times as they are shown. The name is a copy, and there is nothing else that is allocated.
arriving: ?Entry = null,
/// If there is a timeout for scrolling, or for turning the page.
scrolls: bool = false,
/// When it was where it is dragged from.
held: ?Span = null,
/// For how many ticks the mouse is at a side.
waited: u32 = 0,
/// If the mouse was elsewhere since the dragging began.
was_inside: bool = false,
renaming: ?usize = null,
/// Made for the first one.
editor: ?*Input = null,
/// Long names get more room than their entries have.
editor_width: i32 = 0,
/// Where it is seen.
editor_view: Rectangle = .{},

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Shows the week that it is. Calls back for every change by the user, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*Planner {
    const p = try app.gpa.create(Planner);
    p.* = .{ .group = .init(&vtable, rect, label), .area = undefined, .first = .today() };
    const w = &p.group.widget;
    errdefer w.destroy();
    p.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try p.area.init(&p.group);
    p.area.horizontal = .never;
    try parent.add(w);
    p.showDay(p.first);
    p.showTime(p.work_start);
    return p;
}

fn from(w: *Widget) *Planner {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const p = from(w);
    p.depart();
    p.group.deinit();
    p.pieces.deinit(app.gpa);
    p.names.deinit(app.gpa);
    p.stops.deinit(app.gpa);
    app.gpa.destroy(p);
}

// Entries

/// The source has to stay valid as long as it is used.
pub fn setSource(p: *Planner, source: ?Source) void {
    Editing.close(p);
    p.source = source;
    p.current = null;
    p.current_day = null;
    p.occurrence = null;
    p.entriesChanged();
}

/// Call this when there are other entries than before, or if they are at other times. If the current one has another number
/// now set "current", too. This ends the dragging, unless it is for Reason.turned.
pub fn entriesChanged(p: *Planner) void {
    // What comes from elsewhere is not one of these.
    if ((p.push == .away or p.push.isMoving() and p.push != .drop) and turning != p) p.stopMoving();
    p.placed = null;
    p.group.widget.relayout();
    p.group.widget.redraw();
}

fn count(p: *const Planner) usize {
    const s = p.source orelse return 0;
    return s.vtable.count(s.context);
}

fn entryAt(p: *const Planner, i: usize) Error!?Entry {
    const s = p.source orelse return null;
    return if (i < s.vtable.count(s.context)) try s.vtable.entry(s.context, i) else null;
}

/// The same as it is shown, and if it repeats with the times of the one that begins on this day.
fn entryOn(p: *const Planner, i: usize, occurrence: ?Date) Error!?Entry {
    return p.converted(try p.ownEntryOn(i, occurrence) orelse return null);
}

/// The same in its own zone.
fn ownEntryOn(p: *const Planner, i: usize, occurrence: ?Date) Error!?Entry {
    const e = try p.entryAt(i) orelse return null;
    return if (occurrence) |day| onDay(e, day) else e;
}

fn onDay(entry: Entry, day: Date) Entry {
    var e = entry;
    if (e.repeat == null) return e;
    const by = day.number() - e.start.date.number();
    e.end.date = e.end.date.addDays(by) orelse e.end.date;
    e.start.date = day;
    return e;
}

/// From its zone to the one in which it is shown.
fn converted(p: *const Planner, entry: Entry) Entry {
    var e = entry;
    if (e.all_day) return e;
    const zone = e.zone orelse return e;
    // At the ends of time it stays as it is.
    const start = zone.convert(e.start, p.shownZone()) orelse return e;
    e.end = zone.convert(e.end, p.shownZone()) orelse return e;
    e.start = start;
    return e;
}

/// See "zone".
pub fn shownZone(p: *const Planner) *const Zone {
    return p.zone orelse &Zone.user;
}

fn momentNow(p: *const Planner) Moment {
    return p.now orelse p.shownZone().now();
}

/// The current one.
fn currentEntry(p: *const Planner) Error!?Entry {
    return p.entryOn(p.current orelse return null, p.occurrence);
}

/// Of one that repeats it is the first one that is shown. Does not call back.
pub fn setCurrent(p: *Planner, entry: ?usize) void {
    if (p.current == entry and p.current_day == null) return;
    // Else another one than before would move.
    if (p.push == .away or p.push.isMoving() and p.push != .drop) p.stopMoving();
    p.current = entry;
    p.current_day = null;
    p.occurrence = null;
    // This finds the day.
    p.group.widget.relayout();
    p.group.widget.redraw();
}

fn isCurrent(p: *const Planner, piece: Piece) bool {
    if (piece.isDay()) return p.current == null and std.meta.eql(p.current_day, piece.occurrence);
    return p.current == piece.entry and std.meta.eql(p.occurrence, piece.occurrence);
}

/// This may call back, so do nothing after it.
fn select(p: *Planner, to: ?Piece) void {
    if (if (to) |piece| p.isCurrent(piece) else p.current == null and p.current_day == null) return;
    p.makeCurrent(to);
    p.tell(.selected);
}

fn makeCurrent(p: *Planner, to: ?Piece) void {
    const is_day = if (to) |piece| piece.isDay() else false;
    const occurrence = if (to) |piece| piece.occurrence else null;
    p.current = if (is_day) null else if (to) |piece| piece.entry else null;
    p.occurrence = if (is_day) null else occurrence;
    p.current_day = if (is_day) occurrence else null;
    p.group.widget.redraw();
}

/// The program may have changed what the current one is.
fn checkOccurrence(p: *Planner) Error!void {
    // The day may have entries now, or not be shown any more.
    if (p.current_day) |day| if (p.current != null or p.pieceOn(Piece.none, day) == null) {
        p.current_day = null;
    };
    const old = p.occurrence;
    p.occurrence = null;
    const i = p.current orelse return;
    const e = try p.entryAt(i) orelse {
        p.current = null;
        return;
    };
    const r = e.repeat orelse return;
    const first = e.start.date;
    p.occurrence = if (old != null and r.includes(first, old.?)) old else if (p.pieceOf(i)) |piece| piece.occurrence else r.next(first, p.first) orelse r.next(first, first);
    // It never happens.
    if (p.occurrence == null) p.current = null;
}

/// The same.
fn tell(p: *Planner, reason: Reason) void {
    const w = &p.group.widget;
    p.reason = reason;
    if (w.when.changed or w.when.release or reason == .activated) w.doCallback();
}

/// The same.
/// As if the user had dragged this entry to another day, such as after it was dropped on a Calendar. It keeps its time, and one without a date is for
/// the whole day. Calls "change" and shows the entry. With a repeat the occurrence is the one that is moved, and null is the first one. This calls back,
/// so do nothing after it if that may destroy the planner.
pub fn moveToDay(p: *Planner, entry: usize, occurrence: ?Date, day: Date) Error!void {
    if (!try p.canChange(entry)) return;
    const own = (try p.entryAt(entry)).?;
    const which = if (own.repeat != null) occurrence orelse own.start.date else null;
    const old: Span = .of((try p.entryOn(entry, which)).?);
    const by = @as(i64, day.number()) * Time.day - dayOf(old.start);
    if (by == 0 and !own.hidden) return;
    try p.changeTo(entry, which, .{ .start = old.start + by, .end = old.end + by, .all_day = old.all_day });
}

fn add(p: *Planner, span: Span) Error!void {
    const s = p.source orelse return;
    const call = s.vtable.add orelse return;
    const i = try call(s.context, span.when(null) orelse return);
    p.entriesChanged();
    p.current = i orelse return;
    p.occurrence = null;
    p.show(i.?);
    _ = try p.startRename(i.?);
    p.tell(.added);
}

/// The same.
fn changeTo(p: *Planner, entry: usize, occurrence: ?Date, span: Span) Error!void {
    const s = p.source orelse return;
    const call = s.vtable.change orelse return;
    var when = span.when(occurrence) orelse return;
    const own = try p.ownEntryOn(entry, occurrence) orelse return;
    when.zone = own.zone;
    if (own.zone) |zone| if (!span.all_day) {
        const shown: Span = .of(p.converted(own));
        // If the clocks are put back a time may be there twice, so what was not moved stays what it was.
        const same = !own.all_day;
        when.start = if (same and shown.start == span.start) own.start else p.shownZone().convert(when.start, zone) orelse return;
        when.end = if (same and shown.end == span.end) own.end else p.shownZone().convert(when.end, zone) orelse return;
        // What does not exist when they are put forward may turn this around.
        if (when.end.before(when.start)) when.end = when.start;
    };
    const i = try call(s.context, entry, when);
    p.entriesChanged();
    p.current = i orelse return;
    const e = try p.entryAt(i.?) orelse return;
    p.occurrence = if (e.repeat != null) when.start.date else null;
    p.show(i.?);
    p.tell(.changed);
}

/// The same.
fn remove(p: *Planner, entry: usize) Error!void {
    const s = p.source orelse return;
    const call = s.vtable.remove orelse return;
    const e = try p.entryAt(entry) orelse return;
    const old = p.pieceOn(entry, p.occurrence);
    if (e.read_only or !try call(s.context, entry, p.occurrence)) return;
    p.makeCurrent(null);
    p.entriesChanged();
    // The keys go on from where it was.
    if (old) |piece| {
        try p.layoutNow();
        if (p.nextAfter(piece)) |to| {
            try p.scrollTo(to);
            p.makeCurrent(to);
        }
    }
    p.tell(.removed);
}

/// The one that takes the place of this one, which is not there any more: the next one, or its day if that is shown without
/// any now. At the end it is the last one.
fn nextAfter(p: *const Planner, old: Piece) ?Piece {
    // One at the same time is not before it, whatever its number is.
    var from_here = old;
    from_here.entry = 0;
    for (p.keyStops()) |piece| {
        if (!piece.leads()) continue;
        const is_before = if (piece.isDay()) piece.column < old.column else Piece.before({}, piece, from_here);
        if (!is_before) return piece;
    }
    return p.lastOne();
}

/// The same. False if there is no box, or none that can be checked.
fn checkCurrent(p: *Planner) Error!bool {
    const s = p.source orelse return false;
    const call = s.vtable.check orelse return false;
    const i = p.current orelse return false;
    const e = try p.entryAt(i) orelse return false;
    const is_checked = e.check orelse return false;
    if (isLater(e, p.occurrence)) return false;
    const now = try call(s.context, i, !is_checked);
    p.entriesChanged();
    p.current = now orelse return true;
    // It may be on another day now.
    p.occurrence = null;
    p.tell(.checked);
    return true;
}

/// For an entry as the source has it.
fn isLater(e: Entry, occurrence: ?Date) bool {
    const r = e.repeat orelse return false;
    const first = r.next(e.start.date, e.start.date) orelse return false;
    return !first.eql(occurrence orelse return false);
}

// Days

/// Shows this day, if it is not shown yet. With seven days it is the week that it is in, see Calendar.first_day, and with "month"
/// it is its month. An agenda begins with it.
pub fn showDay(p: *Planner, day: Date) void {
    if (p.kind == .agenda) {
        // Unless that is still from the hours.
        if (p.hours_y != null) p.area.y = 0;
        p.group.widget.relayout();
        return p.setFirst(day);
    }
    if (p.kind == .month) {
        const start: Date = .{ .year = day.year, .month = day.month, .day = 1 };
        const before = @mod(@as(i32, @backingInt(start.weekday())) - @backingInt(Calendar.first_day), 7);
        return p.setFirst(start.addDays(-before) orelse start);
    }
    const n = day.number() - p.first.number();
    if (0 <= n and n < p.days and p.days != 7) return;
    const back = if (p.days == 7) @mod(@as(i32, @backingInt(day.weekday())) - @backingInt(Calendar.first_day), 7) else 0;
    p.setFirst(day.addDays(-back) orelse day);
}

/// The first day of the month that is shown. Around it there are days of others.
pub fn shownMonth(p: *const Planner) Date {
    // It is in the first week.
    const d = p.first.addDays(6) orelse p.first;
    return .{ .year = d.year, .month = d.month, .day = 1 };
}

/// So many times as many days as are shown, or so many months. Backwards if it is less than 0.
pub fn turn(p: *Planner, pages: i32) void {
    if (p.kind == .month) return p.showDay(p.shownMonth().addMonths(pages) orelse return);
    p.setFirst(p.first.addDays(pages *| p.columnCount()) orelse return);
}

fn setFirst(p: *Planner, day: Date) void {
    var d = day;
    // At the end of time.
    while (p.kind != .month and d.addDays(p.columnCount() - 1) == null) d = d.addDays(-1) orelse break;
    if (d.eql(p.first)) return;
    p.first = d;
    p.entriesChanged();
}

pub fn shownDays(p: *const Planner) Date.Period {
    return .init(p.first, p.first.addDays(p.columnCount() - 1) orelse if (p.kind == .month) Date.init(9999, 12, 31).? else p.first);
}

/// Scrolls such that this is the first time, as far as possible.
pub fn showTime(p: *Planner, time: Time) void {
    p.wanted = .{ .time = time.number() };
    p.group.widget.relayout();
}

/// Turns to the day where an entry begins, if nothing of it is in the days that are shown, and scrolls no more than needed to
/// show it. If it repeats this is for the current one, or the next one.
pub fn show(p: *Planner, entry: usize) void {
    p.showOne(entry, if (p.current == entry) p.occurrence else null) catch |err| app.fail(err);
}

fn showOne(p: *Planner, entry: usize, occurrence: ?Date) Error!void {
    const first = try p.entryAt(entry) orelse return;
    if (first.hidden) return;
    const day = occurrence orelse if (first.repeat) |r| r.next(first.start.date, p.first) else null;
    const e = (try p.entryOn(entry, day)).?;
    const span: Span = .of(e);
    const begin = @as(i64, p.first.number()) * Time.day;
    if (begin + @as(i64, p.columnCount()) * Time.day <= span.start or @max(span.end, span.start + 1) <= begin) p.showDay(e.start.date);
    p.wanted = .{ .entry = .{ entry, if (e.repeat != null) day else null } };
    p.group.widget.relayout();
}

// Places

/// How many days are shown.
fn columnCount(p: *const Planner) i32 {
    return switch (p.kind) {
        .days => @max(1, p.days),
        .month => 7 * p.weekCount(),
        .agenda => @max(1, p.agenda_days),
    };
}

/// In a month.
fn weekCount(p: *const Planner) i32 {
    const start = p.shownMonth();
    return @divFloor(start.number() - p.first.number() + Date.daysIn(start.year, start.month) + 6, 7);
}

/// Puts what is in the days that are shown beside each other.
fn place(p: *Planner) Error!void {
    // Else there would be no room for its name.
    const shortest = @min(Time.day, @divTrunc((p.sizes.line + 2) * hour + p.sizes.hour - 1, p.sizes.hour));
    if (p.placed) |v| if (v.first.eql(p.first) and v.days == p.columnCount() and v.kind == p.kind and v.shortest == shortest) return;
    p.pieces.clearRetainingCapacity();
    const n = p.count();
    var whole: std.ArrayList(Piece) = .empty;
    defer whole.deinit(app.gpa);
    for (0..n) |i| {
        const e = try p.entryAt(i) orelse break;
        if (e.hidden) continue;
        const r = e.repeat orelse {
            try p.placeOne(&whole, i, null, .of(p.converted(e)), shortest);
            continue;
        };
        const span: Span = .of(e);
        // One that began before the days that are shown may still go on. In another zone it may be on another day.
        const length = @divFloor(span.end - span.start, Time.day) + 3;
        const start = @max(e.start.date.number(), p.first.number() - length);
        var from_day = Date.fromNumber(@intCast(start)) orelse continue;
        while (r.next(e.start.date, from_day)) |day| {
            if (p.first.number() + p.columnCount() + 2 <= day.number()) break;
            const before = [_]usize{ p.pieces.items.len, whole.items.len };
            try p.placeOne(&whole, i, day, .of(p.converted(onDay(e, day))), shortest);
            if (isLater(e, day)) for ([_][]Piece{ p.pieces.items[before[0]..], whole.items[before[1]..] }) |new| for (new) |*piece| {
                piece.is_later = true;
            };
            from_day = day.addDays(1) orelse break;
        }
    }
    std.mem.sort(Piece, p.pieces.items, {}, Piece.before);
    p.placed = .{ .first = p.first, .days = p.columnCount(), .kind = p.kind, .shortest = shortest };
    if (p.kind == .month) {
        // These are in the order of the days, so the ones of the weeks before are never in the way.
        p.rows = try findRows(p.pieces.items);
        p.lines = @splat(0);
        for (p.pieces.items) |piece| for (p.lines[@intCast(piece.column)..@intCast(piece.last + 1)]) |*n_| {
            n_.* = @max(n_.*, piece.lane + 1);
        };
        return;
    }
    if (p.kind == .agenda) {
        p.rows = 0;
        p.names.clearRetainingCapacity();
        p.stops.clearRetainingCapacity();
        var next: i32 = 0;
        for (p.pieces.items) |*piece| {
            // The name of the day is above the first one.
            if (next <= piece.column) {
                if (p.shows_empty_days) try p.addEmptyDays(next, piece.column);
                try p.addNames(piece.column, piece.column + 1);
                next = piece.column + 1;
            }
            piece.lane = p.rows;
            p.rows += 1;
            if (p.shows_empty_days) try p.stops.append(app.gpa, piece.*);
        }
        if (p.shows_empty_days) try p.addEmptyDays(next, p.columnCount());
        return;
    }
    try findLanes(p.pieces.items);
    std.mem.sort(Piece, whole.items, {}, Piece.before);
    p.rows = try findRows(whole.items);
    try p.pieces.appendSlice(app.gpa, whole.items);
    std.mem.sort(Piece, p.pieces.items, {}, Piece.before);
}

/// One line of an agenda for each of these days, without the last one.
fn addNames(p: *Planner, from_column: i32, until: i32) Error!void {
    var column = from_column;
    while (column < until) : (column += 1) {
        try p.names.append(app.gpa, .{ .column = column, .line = p.rows });
        p.rows += 1;
    }
}

fn addEmptyDays(p: *Planner, from_column: i32, until: i32) Error!void {
    const start = p.names.items.len;
    try p.addNames(from_column, until);
    for (p.names.items[start..]) |name| try p.stops.append(app.gpa, .ofDay(p.first.addDays(name.column) orelse break, name));
}

/// Where the keys go.
fn keyStops(p: *const Planner) []const Piece {
    return if (p.kind == .agenda and p.shows_empty_days) p.stops.items else p.pieces.items;
}

fn placeOne(p: *Planner, whole: *std.ArrayList(Piece), i: usize, occurrence: ?Date, span: Span, shortest: i32) Error!void {
    if (p.kind != .days) return p.addLines(&p.pieces, i, occurrence, span);
    if (!span.all_day) return p.addPieces(&p.pieces, i, occurrence, span, shortest);
    if (p.wholeDays(i, occurrence, span)) |piece| try whole.append(app.gpa, piece);
}

/// For a month: one in each week. Those that are in several days are like the ones for whole days, and above the others.
/// For an agenda: one in each day. Those that go on from the day before are above the others.
fn addLines(p: *const Planner, list: *std.ArrayList(Piece), i: usize, occurrence: ?Date, span: Span) Error!void {
    const begin = @as(i64, p.first.number()) * Time.day;
    const end = begin + @as(i64, p.columnCount()) * Time.day;
    // One without a length is where it is, too.
    const stop = @max(span.end, span.start + 1);
    if (stop <= begin or end <= span.start) return;
    const is_line = !span.all_day and stop <= dayOf(span.start) + Time.day;
    const top: i32 = if (is_line) @intCast(span.start - dayOf(span.start)) else -Time.day;
    const last: i32 = @intCast(@divFloor(@min(end, stop) - 1 - begin, Time.day));
    var column: i32 = @intCast(@divFloor(@max(begin, span.start) - begin, Time.day));
    var starts = begin <= span.start;
    while (column <= last) {
        const until = if (p.kind == .agenda) column else @min(last, column - @mod(column, 7) + 6);
        const at: i32 = if (p.kind == .agenda and !span.all_day and starts) @intCast(span.start - dayOf(span.start)) else top;
        try list.append(app.gpa, .{
            .entry = i,
            .occurrence = occurrence,
            .all_day = !is_line,
            .column = column,
            .last = until,
            .top = at,
            .bottom = at,
            .starts = starts,
            .ends = until == last and stop <= end,
        });
        starts = false;
        column = until + 1;
    }
}

/// Null if it is not in the days that are shown.
fn wholeDays(p: *const Planner, i: usize, occurrence: ?Date, span: Span) ?Piece {
    const begin = @as(i64, p.first.number()) * Time.day;
    const end = begin + @as(i64, p.columnCount()) * Time.day;
    if (span.end <= begin or end <= span.start) return null;
    return .{
        .entry = i,
        .occurrence = occurrence,
        .all_day = true,
        .column = @intCast(@divFloor(@max(begin, span.start) - begin, Time.day)),
        .last = @intCast(@divFloor(@min(end, span.end) - 1 - begin, Time.day)),
        .top = -Time.day,
        .bottom = -Time.day,
        .starts = begin <= span.start,
        .ends = span.end <= end,
    };
}

/// Each one gets the first row that is free. Returns how many there are.
fn findRows(all: []Piece) Error!i32 {
    // The last day in each row.
    var ends: std.ArrayList(i32) = .empty;
    defer ends.deinit(app.gpa);
    for (all) |*piece| {
        const row = for (ends.items, 0..) |end, k| {
            if (end < piece.column) break k;
        } else ends.items.len;
        if (row == ends.items.len) try ends.append(app.gpa, 0);
        ends.items[row] = piece.last;
        piece.lane = @intCast(row);
    }
    return @intCast(ends.items.len);
}

fn addPieces(p: *const Planner, list: *std.ArrayList(Piece), i: usize, occurrence: ?Date, span: Span, shortest: i32) Error!void {
    const begin = @as(i64, p.first.number()) * Time.day;
    const all = p.columnCount();
    // Not through all the days of something that takes years.
    var column: i32 = @intCast(std.math.clamp(@divFloor(span.start - begin, Time.day), 0, all));
    while (column < all) : (column += 1) {
        const midnight = begin + @as(i64, column) * Time.day;
        // One that ends at midnight is not in the next day, but one without a length is where it is.
        if (span.end <= midnight and span.start < midnight) return;
        const bottom: i32 = @intCast(@min(span.end - midnight, Time.day));
        const top: i32 = @intCast(@max(0, span.start - midnight));
        const start = @min(top, Time.day - shortest);
        try list.append(app.gpa, .{
            .entry = i,
            .occurrence = occurrence,
            .column = column,
            .last = column,
            .top = start,
            .bottom = @max(bottom, start + shortest),
            .starts = midnight <= span.start,
            .ends = span.end <= midnight + Time.day,
        });
        if (span.end <= midnight + Time.day) return;
    }
}

/// Each one gets the first lane that is free. All that touch each other, also through others, have the same width.
fn findLanes(all: []Piece) Error!void {
    // Where the last one in each lane ends.
    var ends: std.ArrayList(i32) = .empty;
    defer ends.deinit(app.gpa);
    var begin: usize = 0;
    var bottom: i32 = 0;
    for (all, 0..) |*piece, i| {
        if (piece.column != all[begin].column or bottom <= piece.top) {
            for (all[begin..i]) |*v| v.lanes = @intCast(ends.items.len);
            begin = i;
            bottom = 0;
            ends.clearRetainingCapacity();
        }
        const lane = for (ends.items, 0..) |end, k| {
            if (end <= piece.top) break k;
        } else ends.items.len;
        if (lane == ends.items.len) try ends.append(app.gpa, 0);
        ends.items[lane] = piece.bottom;
        piece.lane = @intCast(lane);
        bottom = @max(bottom, piece.bottom);
    }
    if (begin < all.len) for (all[begin..]) |*v| {
        v.lanes = @intCast(ends.items.len);
    };
}

/// Down from midnight.
fn pixelsOf(p: *const Planner, seconds: i32) i32 {
    return @intCast(@divTrunc(@as(i64, seconds) * p.sizes.hour, hour));
}

/// Of a time of the day in the widget now.
pub fn yOf(p: *const Planner, seconds: i32) i32 {
    return p.area.view.y - p.area.y + p.pixelsOf(seconds);
}

/// All of a day that can be seen, counted from the first one.
pub fn columnRect(p: *const Planner, column: i32) Rectangle {
    const view = p.area.view;
    const side = @min(p.sizes.side, view.w);
    const room = view.w - side;
    if (p.kind == .month) {
        const across = @mod(column, 7);
        const down = @divFloor(column, 7);
        const weeks = p.weekCount();
        const x = @divTrunc(across * room, 7);
        const y = @divTrunc(down * view.h, weeks);
        return Widget.placedIn(.init(view.x + side + x, view.y + y, @divTrunc((across + 1) * room, 7) - x, @divTrunc((down + 1) * view.h, weeks) - y), view);
    }
    const n = p.columnCount();
    const left = @divTrunc(column * room, n);
    return Widget.placedIn(.init(view.x + side + left, view.y, @divTrunc((column + 1) * room, n) - left, view.h), view);
}

/// The rows for whole days, with what is beside them. Its height may be 0.
fn rowsRect(p: *const Planner) Rectangle {
    const view = p.area.view;
    const h = if (p.kind != .days) 0 else p.shown_rows * p.sizes.row;
    return .init(view.x, view.y - h, view.w, h);
}

/// If there are more than have room the last row only counts them.
fn isHidden(p: *const Planner, piece: Piece) bool {
    if (p.kind == .agenda) return false;
    if (p.kind == .month) {
        if (piece.lane != p.shown_rows - 1) return p.shown_rows <= piece.lane;
        // The last line is for counting if one of its days has more.
        for (p.lines[@intCast(piece.column)..@intCast(piece.last + 1)]) |n| if (p.shown_rows < n) return true;
        return false;
    }
    return piece.all_day and p.shown_rows < p.rows and p.shown_rows - 1 <= piece.lane;
}

fn hiddenIn(p: *const Planner, column: i32) usize {
    var n: usize = 0;
    for (p.pieces.items) |piece| n += @intFromBool(piece.column <= column and column <= piece.last and p.isHidden(piece));
    return n;
}

/// In a month: one line of a day, below its number.
fn lineRect(p: *const Planner, column: i32, line: i32) Rectangle {
    const r = p.columnRect(column);
    return .init(r.x, r.y + 1 + (line + 1) * p.sizes.row, r.w, p.sizes.row);
}

fn numberRect(p: *const Planner, column: i32) Rectangle {
    const r = p.columnRect(column);
    return Widget.placedIn(.init(r.x + 1, r.y + 1, @min(p.sizes.number, r.w - 1), @min(p.sizes.row, r.h - 1)), r);
}

/// The day whose number, or whose count, is at the mouse.
fn openedAtMouse(p: *const Planner) Error!?i32 {
    if (p.kind == .agenda) {
        const name = p.nameAtMouse() orelse return null;
        const day = p.first.addDays(name.column) orelse return null;
        const line = p.agendaLine(name.line);
        const w = &p.group.widget;
        const today = p.momentNow().date;
        const font = w.style.get(.text_font);
        var buffer: [200]u8 = undefined;
        const wide = try app.fonts.width(if (day.eql(today)) font.bold() else font, w.style.get(.text_size), nameText(&buffer, day, today.year));
        const r = Widget.placedIn(.init(line.x, line.y, @as(i32, @intFromFloat(@ceil(wide))) + 2 * p.sizes.pad, line.h), line);
        return if (Widget.eventInside(r)) name.column else null;
    }
    if (p.kind != .month or !Widget.eventInside(p.area.view)) return null;
    const column = p.columnAtMouse();
    if (Widget.eventInside(p.numberRect(column))) return column;
    return if (0 < p.shown_rows and Widget.eventInside(p.lineRect(column, p.shown_rows - 1)) and 0 < p.hiddenIn(column)) column else null;
}

/// The one of an agenda in whose line the mouse is, also beside the name.
fn nameAtMouse(p: *const Planner) ?Name {
    if (!Widget.eventInside(p.area.view)) return null;
    const line = @divFloor(app.current.y - p.agendaLine(0).y, p.sizes.row);
    const name = p.names.items[p.nameAt(line) orelse return null];
    return if (name.line == line) name else null;
}

/// Of a day in an agenda. In other years than this one it has the year, too.
fn nameText(buffer: *[200]u8, day: Date, year: @FieldType(Date, "year")) []const u8 {
    const name = Calendar.day_names[@backingInt(day.weekday())];
    const month = Calendar.month_names[day.month - 1];
    const text = if (day.year == year)
        std.fmt.bufPrint(buffer, "{s} {d} {s}", .{ name, day.day, month })
    else
        std.fmt.bufPrint(buffer, "{s} {d} {s} {d}", .{ name, day.day, month, day.year });
    return text catch name;
}

/// One line of an agenda in the widget now.
fn agendaLine(p: *const Planner, line: i32) Rectangle {
    const view = p.area.view;
    return .init(view.x, view.y - p.area.y + line * p.sizes.row, view.w, p.sizes.row);
}

/// The first entry of an agenda that is in this line, or below it.
fn firstFrom(p: *const Planner, line: i32) usize {
    var low: usize = 0;
    var high = p.pieces.items.len;
    while (low < high) {
        const i = low + (high - low) / 2;
        if (p.pieces.items[i].lane < line) low = i + 1 else high = i;
    }
    return low;
}

/// Which day of an agenda this line belongs to. Null below the last one.
fn nameAt(p: *const Planner, line: i32) ?usize {
    if (p.rows <= line) return null;
    var low: usize = 0;
    var high = p.names.items.len;
    while (low < high) {
        const i = low + (high - low) / 2;
        if (p.names.items[i].line <= line) low = i + 1 else high = i;
    }
    return if (low == 0) null else low - 1;
}

/// Where a part of an entry is in the widget now.
fn rectOf(p: *const Planner, piece: Piece) Rectangle {
    if (p.kind == .agenda) {
        const r = p.agendaLine(piece.lane);
        return .init(r.x, r.y, r.w, r.h - 1);
    }
    if (p.kind == .month) {
        const all = p.columnRect(piece.column).merge(p.columnRect(piece.last));
        const y = p.lineRect(piece.column, piece.lane).y;
        return Widget.placedIn(.init(all.x + 1, y, @max(1, all.w - 1 - p.sizes.pad), p.sizes.row - 1), all);
    }
    if (piece.all_day) {
        const all = p.columnRect(piece.column).merge(p.columnRect(piece.last));
        const y = p.rowsRect().y + piece.lane * p.sizes.row;
        return Widget.placedIn(.init(all.x + 1, y + 1, @max(1, all.w - 1 - p.sizes.pad), p.sizes.row - 1), all);
    }
    const day = p.columnRect(piece.column);
    // Some room at the end stays free for adding others.
    const room = @max(1, day.w - 1 - p.sizes.pad);
    const left = @divTrunc(room * piece.lane, piece.lanes);
    const top = p.yOf(piece.top);
    return Widget.placedIn(.init(
        day.x + 1 + left,
        top,
        @max(1, @divTrunc(room * (piece.lane + 1), piece.lanes) - left - 1),
        @max(1, p.yOf(piece.bottom) - top - 1),
    ), day);
}

/// The first part of an entry that is shown, in the widget now. Null if there is none.
pub fn entryRect(p: *const Planner, entry: usize) ?Rectangle {
    const piece = p.pieceOf(entry) orelse return null;
    return if (p.isHidden(piece)) null else p.rectOf(piece);
}

/// The same for one that repeats, if it begins on this day.
pub fn occurrenceRect(p: *const Planner, entry: usize, day: Date) ?Rectangle {
    const piece = p.pieceOn(entry, day) orelse return null;
    return if (p.isHidden(piece)) null else p.rectOf(piece);
}

/// The box of a task in the first part of it that is shown, in the widget now. Null if there is none, or no room for it.
pub fn checkRect(p: *const Planner, entry: usize) Error!?Rectangle {
    const piece = p.pieceOf(entry) orelse return null;
    if (p.isHidden(piece)) return null;
    return p.checkOf(piece, try p.entryAt(entry) orelse return null);
}

fn checkOf(p: *const Planner, piece: Piece, e: Entry) ?Rectangle {
    if (e.check == null or !piece.starts) return null;
    const r = p.rectOf(piece);
    const side = @min(p.sizes.check, r.h - 2);
    const x = if (p.kind == .agenda) p.sizes.side else 2 * p.sizes.pad;
    if (side <= 0 or r.w < x + side) return null;
    const top = if (p.kind == .agenda) r.y + @divTrunc(r.h - side, 2) else p.textTop(piece, r) + 1 + @divTrunc(p.sizes.line - side, 2);
    return Widget.placedIn(.init(r.x + x, top, side, side), r);
}

/// If it begins above what is seen the text is where the rest of it begins.
fn textTop(p: *const Planner, piece: Piece, r: Rectangle) i32 {
    return if (piece.all_day) r.y else @max(r.y, @min(p.area.view.y, r.bottom() - 2 - p.sizes.line));
}

/// The one whose box is at the mouse, if the user can check it.
fn checkAtMouse(p: *const Planner) Error!?Piece {
    const s = p.source orelse return null;
    if (s.vtable.check == null) return null;
    const piece = p.pieceAt(app.current.x, app.current.y) orelse return null;
    if (piece.is_later) return null;
    const r = p.checkOf(piece, try p.entryAt(piece.entry) orelse return null) orelse return null;
    // It is small, so beside it is near enough.
    return if (Widget.eventInside(r.inset(-2))) piece else null;
}

fn drawCheck(p: *const Planner, c: *Canvas, r: Rectangle, piece: Piece, e: Entry) Error!void {
    const saved = c.flags;
    defer c.flags = saved;
    const can = if (p.source) |s| s.vtable.check != null and !piece.is_later else false;
    c.flags.inactive_r = !can or !p.group.widget.reallyActive();
    try flitz.drawCheckMark(c, r, e.check.?);
}

fn pieceOn(p: *const Planner, entry: usize, occurrence: ?Date) ?Piece {
    for (if (entry == Piece.none) p.keyStops() else p.pieces.items) |piece| if (piece.entry == entry and std.meta.eql(piece.occurrence, occurrence)) return piece;
    return null;
}

fn pieceOf(p: *const Planner, entry: usize) ?Piece {
    for (p.pieces.items) |piece| if (piece.entry == entry) return piece;
    return null;
}

fn pieceAt(p: *const Planner, x: i32, y: i32) ?Piece {
    const in_rows = p.rowsRect().contains(x, y);
    if (!in_rows and !p.area.view.contains(x, y)) return null;
    for (p.pieces.items) |piece| if ((p.kind != .days or piece.all_day == in_rows) and !p.isHidden(piece) and p.rectOf(piece).contains(x, y)) return piece;
    return null;
}

/// The entry at a place of the widget.
pub fn entryAtPlace(p: *const Planner, x: i32, y: i32) ?usize {
    return if (p.pieceAt(x, y)) |piece| piece.entry else null;
}

/// The day in an agenda whose name or entries are at the height of the mouse. Null below the last one.
fn agendaDayAtMouse(p: *const Planner) ?i32 {
    const view = p.area.view;
    const y = std.math.clamp(app.current.y, view.y, @max(view.y, view.bottom() - 1));
    return p.names.items[p.nameAt(@divFloor(y - p.agendaLine(0).y, p.sizes.row)) orelse return null].column;
}

/// The nearest one that is shown.
fn columnAtMouse(p: *const Planner) i32 {
    if (p.kind == .agenda) return p.agendaDayAtMouse() orelse 0;
    const view = p.area.view;
    const n = if (p.kind == .month) 7 else p.columnCount();
    const room = @max(1, view.w - p.sizes.side);
    const x = if (app.right_to_left) view.right() - 1 - app.current.x else app.current.x - view.x;
    const across = std.math.clamp(x - p.sizes.side, 0, room - 1);
    const column = @divTrunc((across + 1) * n - 1, room);
    if (p.kind != .month) return column;
    const high = @max(1, view.h);
    const down = std.math.clamp(app.current.y - view.y, 0, high - 1);
    return column + 7 * @divTrunc((down + 1) * p.weekCount() - 1, high);
}

/// The same in seconds. In a month or an agenda it is when the day begins.
fn timeAtMouse(p: *const Planner) i64 {
    const view = p.area.view;
    const column = p.columnAtMouse();
    if (p.kind != .days) return (@as(i64, p.first.number()) + column) * Time.day;
    const y = std.math.clamp(app.current.y, view.y, @max(view.y, view.bottom())) - view.y + p.area.y;
    const time = @min(Time.day, @divTrunc(@as(i64, y) * hour, p.sizes.hour));
    return (@as(i64, p.first.number()) + column) * Time.day + time;
}

/// Or over the numbers of the weeks.
fn isOverHours(p: *const Planner) bool {
    const view = p.area.view;
    const x = if (app.right_to_left) view.right() - 1 - app.current.x else app.current.x - view.x;
    return x < p.sizes.side;
}

fn stepSeconds(p: *const Planner) i64 {
    return @as(i64, @max(1, p.step)) * 60;
}

fn sizesNow(p: *const Planner) Error!Sizes {
    const w = &p.group.widget;
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const m = try app.fonts.metrics(font, size);
    const line: i32 = @intFromFloat(@ceil(m.ascent + m.descent));
    const pad = w.scaled(4);
    var widest: f32 = 0;
    var buffer: [11]u8 = undefined;
    for (0..24) |h| widest = @max(widest, try app.fonts.width(font, size, hourText(&buffer, @intCast(h))));
    // Both times, and the color before these.
    if (p.kind == .agenda) widest = 2 * widest + try app.fonts.width(font, size, " - ") + @as(f32, @floatFromInt(2 * pad));
    if (p.kind == .month) {
        widest = 0;
        for (1..54) |week| widest = @max(widest, try app.fonts.width(font, size, std.fmt.bufPrint(&buffer, "{d}", .{week}) catch unreachable));
    }
    return .{
        .line = line,
        .pad = pad,
        .header = if (p.kind == .agenda) 0 else line + 2 * pad,
        .side = if (p.kind == .month and !p.shows_weeks) 0 else @as(i32, @intFromFloat(@ceil(widest))) + 2 * pad,
        .hour = @max(1, p.hour_height orelse 3 * line),
        .row = line + 3,
        .check = @min(line, @as(i32, @intFromFloat(size)) + 2),
        .number = @as(i32, @intFromFloat(@ceil(try app.fonts.width(font.bold(), size, "30")))) + 2 * pad,
    };
}

fn hourText(buffer: *[11]u8, h: u32) []const u8 {
    const t: Time = .{ .hour = h };
    return t.write(buffer, false);
}

fn headerText(buffer: []u8, day: Date) []const u8 {
    return std.fmt.bufPrint(buffer, "{s} {d}", .{ Calendar.day_names[@backingInt(day.weekday())], day.day }) catch Calendar.day_names[0];
}

fn measure(w: *const Widget) Error!Widget.Size {
    const p = from(@constCast(w));
    const s = try p.sizesNow();
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const digits: i32 = @intFromFloat(@ceil(try app.fonts.width(font, size, "0") * @as(f32, @floatFromInt(p.wanted_digits))));
    var column = digits + 4 * s.pad;
    for (Calendar.day_names) |name| {
        var buffer: [100]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "{s} 30", .{name}) catch name;
        column = @max(column, @as(i32, @intFromFloat(@ceil(try app.fonts.width(font.bold(), size, text)))) + 2 * s.pad);
    }
    if (p.kind == .agenda) return .{
        .w = s.side + 2 * column + Scrollbar.thickness + 1000 - inside.w,
        .h = 2 * @as(i32, p.wanted_hours) * s.row + 1000 - inside.h,
    };
    if (p.kind == .month) return .{
        .w = s.side + 7 * column + 1000 - inside.w,
        // For the longest one, or it would change with every month.
        .h = s.header + 6 * (1 + (1 + @as(i32, @max(1, p.most_rows))) * s.row) + 1000 - inside.h,
    };
    return .{
        .w = s.side + p.columnCount() * column + Scrollbar.thickness + 1000 - inside.w,
        .h = s.header + (if (p.all_day_row) s.row else 0) + @as(i32, p.wanted_hours) * s.hour + 1000 - inside.h,
    };
}

fn layout(w: *Widget) Error!void {
    const p = from(w);
    const a = &p.area;
    try Widget.layoutDefault(w);
    const old_hour = p.sizes.hour;
    p.sizes = try p.sizesNow();
    // The same time stays at the top.
    if (old_hour != p.sizes.hour and !a.view.isEmpty()) a.y = @intCast(@divTrunc(@as(i64, a.y) * p.sizes.hour, old_hour));
    try p.place();
    try p.checkOccurrence();
    var inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    inside.setTop(inside.y + @min(p.sizes.header, @max(0, inside.h)));
    if (p.kind != .days and p.hours_y == null) {
        p.hours_y = if (a.view.isEmpty()) p.pixelsOf(p.work_start.number()) else a.y;
        a.y = 0;
    }
    if (p.kind == .agenda) {
        p.shown_rows = 0;
        const size: Widget.Size = .{ .w = 0, .h = p.rows * p.sizes.row };
        a.setLine(p.sizes.row);
        a.arrange(inside, size);
        if (p.wanted == .entry and !a.view.isEmpty()) if (p.pieceOn(p.wanted.entry[0], p.wanted.entry[1])) |piece| {
            const old = a.y;
            // With the name of the day, if it is the first one there.
            const is_first = if (p.nameAt(piece.lane)) |i| p.names.items[i].line == piece.lane - 1 else false;
            const top = (piece.lane - @intFromBool(is_first)) * p.sizes.row;
            a.y = @min(@max(a.y, (piece.lane + 1) * p.sizes.row - a.view.h), top);
            if (a.y != old) a.arrange(inside, size);
        };
        if (p.wanted != .time) p.wanted = .nothing;
        w.redraw();
        p.placeEditor();
        return p.group.layoutChildren();
    }
    if (p.kind == .month) {
        a.arrange(inside, .{ .w = 0, .h = 0 });
        const lowest = @divTrunc(a.view.h, p.weekCount());
        p.shown_rows = @max(0, @divTrunc(lowest - 1, p.sizes.row) - 1);
        // A time is for when there are hours again.
        if (p.wanted != .time) p.wanted = .nothing;
        w.redraw();
        p.placeEditor();
        return p.group.layoutChildren();
    }
    if (p.hours_y) |y| a.y = y;
    p.hours_y = null;
    // One that is wanted has to be seen.
    p.shown_rows = p.rowsFor(inside.h);
    if (p.wanted == .entry) if (p.pieceOn(p.wanted.entry[0], p.wanted.entry[1])) |piece| if (p.isHidden(piece)) {
        p.all_rows = true;
        p.shown_rows = p.rowsFor(inside.h);
    };
    inside.setTop(inside.y + p.shown_rows * p.sizes.row);
    const size: Widget.Size = .{ .w = 0, .h = p.pixelsOf(Time.day) + 1 };
    a.setLine(@max(8, @divTrunc(p.sizes.hour, 2)));
    a.arrange(inside, size);
    if (!a.view.isEmpty()) {
        const old = a.y;
        switch (p.wanted) {
            .nothing => {},
            .time => |t| a.y = p.pixelsOf(t),
            .entry => |one| if (p.pieceOn(one[0], one[1])) |piece| if (!piece.all_day) {
                a.y = @min(@max(a.y, p.pixelsOf(piece.bottom) - a.view.h), p.pixelsOf(piece.top));
            },
        }
        p.wanted = .nothing;
        if (a.y != old) a.arrange(inside, size);
    }
    w.redraw();
    p.placeEditor();
    try p.group.layoutChildren();
}

/// How many rows for whole days are shown if there is so much room for them and the hours.
fn rowsFor(p: *const Planner, room: i32) i32 {
    // One stays free for adding others.
    const wanted = p.rows + @intFromBool(p.all_day_row);
    // The hours have at least half of it.
    const fit = @divTrunc(@max(0, @divTrunc(room, 2)), p.sizes.row);
    return @min(wanted, if (p.all_rows) fit else @min(fit, @max(1, p.most_rows)));
}

/// If a click on them shows more or less.
fn canFold(p: *const Planner) bool {
    const wanted = p.rows + @intFromBool(p.all_day_row);
    return p.shown_rows < wanted or (p.all_rows and @max(1, p.most_rows) < wanted);
}

/// So that the places are those of the entries that there are now.
fn layoutNow(p: *Planner) Error!void {
    const w = &p.group.widget;
    if (!w.layout_damage.any()) return;
    try w.layout();
    w.layout_damage = .{};
}

// Renaming

/// Opens a field for the name of an entry and scrolls to it. False if it cannot be renamed, or if a name that is being edited
/// now cannot be used. The entry becomes the current one, but this does not call back.
pub fn startRename(p: *Planner, entry: usize) Error!bool {
    if (!try p.stopRename(true)) return false;
    const s = p.source orelse return false;
    const w = &p.group.widget;
    if (s.vtable.rename == null or !w.reallyActive()) return false;
    const e = try p.entryAt(entry) orelse return false;
    if (e.read_only) return false;
    const i = try Editing.make(p, &editor_style);
    try i.setText(e.name);
    // With some room for typing.
    p.editor_width = try in_place.widthFor(i);
    p.setCurrent(entry);
    try p.layoutNow();
    p.show(entry);
    try p.layoutNow();
    p.renaming = entry;
    p.placeEditor();
    if (p.renaming == null) return false;
    i.widget.show();
    Editing.focus(p);
    // After that, as a key has moved the focus there, which selects all of it.
    i.select(i.text().len, 0);
    return true;
}

/// Closes the field, after giving a changed name to the source if it is to be kept. False if the source did not take it; then
/// the field stays open. True if nothing was being renamed.
pub fn stopRename(p: *Planner, keep: bool) Error!bool {
    return Editing.stop(p, keep);
}

fn giveName(p: *Planner, text: []const u8) Error!bool {
    const s = p.source orelse return true;
    const rename = s.vtable.rename orelse return true;
    if (!try rename(s.context, p.renaming.?, text)) return false;
    p.entriesChanged();
    return true;
}

/// Over the first line of the entry, and in the view if there is room for it.
fn placeEditor(p: *Planner) void {
    const entry = p.renaming orelse return;
    const piece = p.pieceOn(entry, p.occurrence) orelse return Editing.close(p);
    if (p.isHidden(piece)) return Editing.close(p);
    var plate = p.rectOf(piece);
    // Beside the times.
    if (p.kind == .agenda) plate = Widget.placedIn(.init(plate.x + p.sizes.side, plate.y, plate.w - p.sizes.side, plate.h), plate);
    const w = &p.editor.?.widget;
    const view = p.area.view;
    // It may be a little higher than a row.
    p.editor_view = if (piece.all_day) p.rowsRect().merge(view) else view;
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const wide = @min(@max(plate.w, p.editor_width), @max(1, view.w - p.sizes.side));
    const x = if (app.right_to_left) @max(view.x, plate.right() - wide) else @min(plate.x, view.right() - wide);
    const r: Rectangle = .init(x, plate.y, wide, p.sizes.line + 1000 - inside.h);
    in_place.place(p.editor.?, r);
}

fn editorAtMouse(p: *const Planner) ?*Widget {
    return Editing.atMouse(p, p.editor_view);
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(p: *Planner, e: Event) Error!bool {
    const w = &p.group.widget;
    const a = &p.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            // The window has got the keyboard back.
            if (e == .focus) Editing.focus(p);
            return true;
        },
        .dnd_drag => return if (p.editorAtMouse()) |i| i.send(e) else p.arrive(),
        .dnd_leave => {
            p.depart();
            // The one that was outside already.
            if (p.push == .move) p.goAway();
            return true;
        },
        .dnd_drop => return p.receive(),
        .focus_change => return true,
        .enter, .move => {
            if (p.editorAtMouse()) |i| if (i.send(e)) return true;
            if (a.send(e)) return true;
            _ = Widget.handleDefault(w, e);
            try p.layoutNow();
            const piece = p.pieceAt(app.current.x, app.current.y);
            p.pointAt(if (try p.edgeAtMouse() != null) (if (piece.?.all_day) .we else .ns) else null);
            try p.showTooltip();
            return true;
        },
        .leave => {
            p.pointAt(null);
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => if (p.kind == .month) {
            const by = if (app.current.dy != 0) app.current.dy else app.current.dx;
            if (by == 0) return false;
            try p.turnPage(if (by < 0) -1 else 1);
            return true;
        } else return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (p.editorAtMouse()) |i| return i.send(e);
            if (!Widget.eventInside(a.view) and !Widget.eventInside(p.rowsRect())) return a.send(e);
            // This may change the entries.
            try Editing.leave(p);
            try p.layoutNow();
            try p.pushed();
            return true;
        },
        .drag => {
            try p.dragged();
            return true;
        },
        .cancel => {
            if (!p.push.isMoving()) return false;
            p.stopMoving();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            try p.released();
            return true;
        },
        .timeout => {
            p.scrolls = false;
            if (!p.push.isMoving()) return true;
            a.scrollBy(0, @floatFromInt(p.scrollAtMouse() * @divTrunc(p.sizes.hour, 4)));
            try p.moveOn();
            const page = p.pageAtMouse();
            if (page == 0) return true;
            p.waited += 1;
            if (@as(f64, @floatFromInt(p.waited)) * tick < turn_delay) return true;
            p.waited = 0;
            try p.turnPage(page);
            return true;
        },
        .key => return p.handleKey(),
        .show, .hide, .activate, .deactivate => {
            if (e == .hide or e == .deactivate) {
                if (p.push.isMoving()) p.stopMoving();
                try Editing.leave(p);
            }
            return Group.handleWidget(w, e);
        },
        else => return Widget.handleDefault(w, e),
    }
}

/// By the user, who may be dragging something. This may call back, so do nothing after it.
fn turnPage(p: *Planner, by: i32) Error!void {
    const other = turning;
    turning = p;
    // The callback may destroy the planner, but not this.
    defer turning = other;
    const old = p.first;
    p.turn(by);
    if (old.eql(p.first)) return;
    if (p.push.isMoving()) try p.moveOn();
    p.tell(.turned);
}

fn pointAt(p: *Planner, cursor: ?platform.Cursor) void {
    if (!std.meta.eql(p.group.widget.cursor, cursor)) p.group.widget.setCursor(cursor);
}

fn canChange(p: *const Planner, entry: usize) Error!bool {
    const s = p.source orelse return false;
    if (s.vtable.change == null) return false;
    const e = try p.entryAt(entry) orelse return false;
    return !e.read_only;
}

fn isTask(p: *const Planner, entry: usize) Error!bool {
    const e = try p.entryAt(entry) orelse return false;
    return e.check != null;
}

/// If the mouse is at an end of an entry that can be moved.
fn edgeAtMouse(p: *const Planner) Error!?enum { start, end } {
    if (p.kind == .agenda or try p.checkAtMouse() != null) return null;
    const piece = p.pieceAt(app.current.x, app.current.y) orelse return null;
    const r = p.rectOf(piece);
    // The larger part of it stays for moving it.
    const long = if (piece.all_day) r.w else r.h;
    const near = @min(p.group.widget.scaled(5), @divTrunc(long, 4));
    const at = if (!piece.all_day) app.current.y - r.y else if (app.right_to_left) r.right() - 1 - app.current.x else app.current.x - r.x;
    const at_start = piece.starts and at < near;
    const at_end = piece.ends and long - near <= at;
    if (!(at_start or at_end) or !try p.canChange(piece.entry)) return null;
    if (try p.isTask(piece.entry)) return null;
    // There are no hours in a month that these could be moved to.
    if (p.kind == .month and !(try p.entryAt(piece.entry)).?.all_day) return null;
    return if (at_end) .end else .start;
}

/// This may call back, so do nothing after it.
fn pushed(p: *Planner) Error!void {
    p.push = .nothing;
    p.pushed_at = p.timeAtMouse();
    p.pushed_row = p.kind == .month or Widget.eventInside(p.rowsRect());
    if (p.pushed_row) p.pushed_at = dayOf(p.pushed_at);
    const piece = p.pieceAt(app.current.x, app.current.y) orelse {
        if (try p.openedAtMouse()) |column| {
            // The next click may be on something else that the program shows then.
            app.current.is_click = false;
            p.chosen_day = p.first.addDays(column) orelse return;
            return p.tell(.day);
        }
        if (p.kind == .month and p.isOverHours()) return;
        const counts = p.kind != .month and p.pushed_row and p.shown_rows < p.rows and p.rowAtMouse() == p.shown_rows - 1;
        if (counts or (p.pushed_row and p.isOverHours() and p.canFold())) {
            p.all_rows = !p.all_rows;
            app.current.clicks = 0;
            return p.group.widget.relayout();
        }
        if (p.kind == .days and p.isOverHours()) return;
        // In an agenda the place for others is beside the names of the days.
        if (p.kind != .agenda or p.nameAtMouse() != null) p.push = .empty;
        // Only the second click where there is nothing is a double click.
        if (p.current != null) app.current.clicks = 0;
        return p.select(null);
    };
    if (!p.isCurrent(piece)) app.current.clicks = 0;
    p.push = .hold;
    if (try p.edgeAtMouse()) |edge| p.push = if (edge == .start) .hold_start else .hold_end;
    if (try p.checkAtMouse() != null) {
        p.push = .check;
        app.current.clicks = 0;
    }
    p.pushed_at -= Span.of(try p.entryOn(piece.entry, piece.occurrence) orelse return).start;
    p.select(piece);
}

fn dragged(p: *Planner) Error!void {
    if (!p.push.isMoving()) {
        if (app.current.is_click) return;
        const s = p.source orelse return;
        const to: Push = switch (p.push) {
            .hold => .move,
            .hold_start => .start,
            .hold_end => .end,
            .empty => .new,
            else => return,
        };
        if (to == .new) {
            if (s.vtable.add == null or p.kind == .agenda or (p.pushed_row and !p.all_day_row)) return;
        } else if (!try p.canChange(p.current orelse return)) return;
        p.push = to;
        p.held = if (to == .new) null else .of(try p.currentEntry() orelse return);
        p.waited = 0;
        p.was_inside = false;
        Tooltip.exit();
        p.pointAt(if (to == .move) .move else if (p.pushed_row) .we else .ns);
    }
    if (p.push == .move and !Widget.eventInside(.sized(p.group.widget.rect.w, p.group.widget.rect.h)) and p.dragOut()) return;
    try p.moveOn();
}

/// If the program began to drag it elsewhere. Then do nothing after it.
fn dragOut(p: *Planner) bool {
    const d = p.dragging orelse return false;
    const offered = p.offered;
    // This may already offer it to other widgets.
    p.goAway();
    p.pointAt(null);
    const began = d.start(d.context, p) catch |err| failed: {
        app.fail(err);
        break :failed false;
    };
    if (began) return true;
    // The program may have changed something.
    if (p.push != .away) return true;
    p.push = .move;
    p.offered = offered;
    p.pointAt(.move);
    return false;
}

fn goAway(p: *Planner) void {
    p.push = .away;
    p.offered = null;
    p.waited = 0;
    p.group.widget.redraw();
}

/// If it is the one that was dragged out. There is no release then, but a drop.
fn isBack(p: *const Planner) bool {
    return app.current.dragged_from == &p.group.widget;
}

/// Something from elsewhere is over the planner. False if it cannot be dropped here.
fn arrive(p: *Planner) Error!bool {
    if (p.isBack()) {
        if (p.push == .away) p.push = .move;
        try p.moveOn();
        return p.offered != null;
    }
    const i = try p.entryFromElsewhere() orelse {
        p.depart();
        return false;
    };
    const e = (try p.entryOn(i, null)).?;
    const name = try app.gpa.dupe(u8, e.name);
    if (p.arriving) |old| app.gpa.free(old.name);
    p.arriving = .{ .start = e.start, .end = e.end, .all_day = e.all_day, .name = name, .color = e.color, .check = e.check };
    if (p.push != .drop) {
        p.push = .drop;
        p.waited = 0;
        p.was_inside = false;
    }
    try p.moveOn();
    if (p.offered != null) return true;
    p.depart();
    return false;
}

fn entryFromElsewhere(p: *const Planner) Error!?usize {
    const s = p.source orelse return null;
    const call = s.vtable.dragged orelse return null;
    const i = try call(s.context) orelse return null;
    return if (try p.canChange(i)) i else null;
}

/// It is not here any more.
fn depart(p: *Planner) void {
    const e = p.arriving orelse return;
    app.gpa.free(e.name);
    p.arriving = null;
    p.push = .nothing;
    p.offered = null;
    p.group.widget.redraw();
}

/// Where it would be. Null where it cannot be.
fn placeFor(p: *const Planner, e: Entry) ?Span {
    const own: Span = .of(e);
    const length = own.end - own.start;
    const at = p.timeAtMouse();
    const today = dayOf(at);
    const whole: Span = .{ .start = today, .end = today + if (e.all_day) length else Time.day, .all_day = true };
    if (p.kind != .days) {
        if (e.all_day) return whole;
        const start = today + own.start - dayOf(own.start);
        return .{ .start = start, .end = start + length };
    }
    if (app.current.y < p.area.view.y or (e.all_day and !p.all_day_row)) return if (e.all_day or p.all_day_row) whole else null;
    const step = p.stepSeconds();
    const start = @divFloor(at + @divTrunc(step, 2), step) * step;
    return .{ .start = start, .end = start + if (!e.all_day) length else if (e.check != null) 0 else p.usualSeconds() };
}

/// It is dropped. This may call back, so do nothing after it.
fn receive(p: *Planner) Error!bool {
    if (p.isBack()) {
        const has_place = p.offered != null;
        try p.released();
        return has_place;
    }
    const to = p.offered;
    p.depart();
    const span = to orelse return false;
    // These may change the entries.
    try Editing.leave(p);
    _ = p.group.widget.takeFocus();
    const i = try p.entryFromElsewhere() orelse return false;
    const own = (try p.entryAt(i)).?;
    // It may be there already.
    if (!own.hidden and std.meta.eql(Span.of(p.converted(own)), span)) return true;
    // Of one that repeats it is the first one.
    try p.changeTo(i, if (own.repeat != null) own.start.date else null, span);
    return true;
}

/// The mouse is elsewhere while something is moved, or the planner has scrolled.
fn moveOn(p: *Planner) Error!void {
    const w = &p.group.widget;
    try p.layoutNow();
    // That may have found out that there are other entries.
    if (!p.push.isMoving()) return;
    if (p.kind == .agenda and p.agendaDayAtMouse() == null) {
        p.offered = null;
        return w.redraw();
    }
    const at = p.timeAtMouse();
    const step = p.stepSeconds();
    const to: Span = if (p.arriving) |e| p.placeFor(e) orelse {
        p.offered = null;
        return w.redraw();
    } else if (p.push == .new and p.pushed_row) .{
        .start = @min(p.pushed_at, dayOf(at)),
        .end = @max(p.pushed_at, dayOf(at)) + Time.day,
        .all_day = true,
    } else if (p.push == .new) new: {
        const start = @divFloor(p.pushed_at, step) * step;
        break :new if (at < start)
            .{ .start = @divFloor(at, step) * step, .end = start + step }
        else
            .{ .start = start, .end = @max(start + step, -@divFloor(-at, step) * step) };
    } else moved: {
        const old: Span = .of(try p.currentEntry() orelse return p.stopMoving());
        // The program has other entries now, and did not say which one this is.
        if (!std.meta.eql(p.held, @as(?Span, old))) return p.stopMoving();
        const near = @divFloor(at + @divTrunc(step, 2), step) * step;
        const today = dayOf(at);
        const in_rows = app.current.y < p.area.view.y;
        // To another day at the same time.
        if (p.kind != .days and p.push == .move) break :moved .{ .start = at - p.pushed_at, .end = at - p.pushed_at + old.end - old.start, .all_day = old.all_day };
        if (old.all_day) break :moved switch (p.push) {
            .start => .{ .start = @min(today, old.end - Time.day), .end = old.end, .all_day = true },
            .end => .{ .start = old.start, .end = @max(today, old.start) + Time.day, .all_day = true },
            // Down at the hours it gets a time.
            else => if (p.all_day_row and !in_rows)
                .{ .start = near, .end = near + if (try p.isTask(p.current.?)) 0 else p.usualSeconds() }
            else
                .{ .start = today - p.pushed_at, .end = today - p.pushed_at + old.end - old.start, .all_day = true },
        };
        // And above them it loses that.
        if (p.push == .move and p.all_day_row and in_rows) break :moved .{ .start = today, .end = today + Time.day, .all_day = true };
        break :moved switch (p.push) {
            .start => .{ .start = @min(near, old.end - step), .end = old.end },
            .end => .{ .start = old.start, .end = @max(near, old.start + step) },
            else => {
                const start = @divFloor(at - p.pushed_at + @divTrunc(step, 2), step) * step;
                break :moved .{ .start = start, .end = start + old.end - old.start };
            },
        };
    };
    const row = p.rowAtMouse();
    if (!std.meta.eql(p.offered, @as(?Span, to)) or ((to.all_day or p.kind != .days) and p.offered_row != row)) {
        p.offered = to;
        p.offered_row = row;
        w.redraw();
    }
    const page = p.pageAtMouse();
    if (page == 0) p.waited = 0;
    if (p.scrolls or (page == 0 and p.scrollAtMouse() == 0)) return;
    try w.addTimeout(tick);
    p.scrolls = true;
}

/// While something is dragged: -1 for the days before, if the mouse is where these would be, and 1 for those after. These are the
/// sides, also over the hours, and in a month above and below, too.
fn pageAtMouse(p: *Planner) i32 {
    const view = p.area.view;
    if (!p.push.isMoving() or p.offered == null or view.isEmpty() or p.kind == .agenda) return 0;
    const side = @min(p.sizes.side, view.w);
    const x = (if (app.right_to_left) view.right() - 1 - app.current.x else app.current.x - view.x) - side;
    const y = app.current.y - view.y;
    const is_month = p.kind == .month;
    const outside = sideAt(y, view.h, 0);
    if (is_month and outside != 0) return outside;
    const beside = sideAt(x, view.w - side, 0);
    if (beside != 0) return beside;
    // There is nothing outside of the window if that is as large as the screen, so a narrow strip inside is for it, too.
    const near = p.group.widget.scaled(8);
    const day = p.columnRect(0);
    const low = if (is_month) sideAt(y, view.h, @min(near, @divTrunc(day.h, 4))) else 0;
    const at = if (low != 0) low else sideAt(x, view.w - side, @min(near, @divTrunc(day.w, 4)));
    // But not for what was there when the dragging began.
    if (at == 0) p.was_inside = true;
    return if (p.was_inside) at else 0;
}

fn sideAt(at: i32, room: i32, near: i32) i32 {
    if (at < near) return -1;
    return if (room - near <= at) 1 else 0;
}

/// The nearest one for whole days. In an agenda it is the day.
fn rowAtMouse(p: *const Planner) i32 {
    if (p.kind == .agenda) return p.columnAtMouse();
    if (p.kind == .month) {
        const y = app.current.y - p.lineRect(p.columnAtMouse(), 0).y;
        return std.math.clamp(@divFloor(y, p.sizes.row), 0, @max(0, p.shown_rows - 1));
    }
    return std.math.clamp(@divFloor(app.current.y - p.rowsRect().y, p.sizes.row), 0, @max(0, p.shown_rows - 1));
}

/// See ScrollArea.edgeAtMouse(). Not for whole days, nor above the hours if one can be let go there.
fn scrollAtMouse(p: *const Planner) i32 {
    const span = p.offered orelse return 0;
    if (p.kind == .agenda) return p.area.edgeAtMouse();
    if (p.kind == .month or span.all_day or (p.all_day_row and app.current.y < p.area.view.y)) return 0;
    return p.area.edgeAtMouse();
}

fn stopMoving(p: *Planner) void {
    p.push = .stopped;
    p.offered = null;
    p.pointAt(null);
    p.group.widget.redraw();
}

/// This may call back, so do nothing after it.
fn released(p: *Planner) Error!void {
    const was = p.push;
    p.push = .nothing;
    const offered = p.offered;
    p.offered = null;
    if (was.isMoving() or was == .stopped) {
        p.pointAt(null);
        p.group.widget.redraw();
        app.current.is_click = false;
        app.current.clicks = 0;
        const to = offered orelse return;
        if (was == .new) return p.add(to);
        const i = p.current orelse return;
        const old: Span = .of(try p.currentEntry() orelse return);
        if (std.meta.eql(old, to) or !std.meta.eql(p.held, @as(?Span, old))) return;
        return p.changeTo(i, p.occurrence, to);
    }
    if (was == .check) {
        app.current.is_click = false;
        try p.layoutNow();
        // As with a button, elsewhere it does nothing.
        const piece = try p.checkAtMouse() orelse return;
        if (p.isCurrent(piece)) _ = try p.checkCurrent();
        return;
    }
    if (was == .nothing or !app.current.is_click or app.current.clicks == 0) return;
    // Else a third click would be another double click.
    app.current.is_click = false;
    if (was != .empty) return if (p.current != null) p.tell(.activated);
    if ((p.pushed_row or p.kind == .agenda) and p.all_day_row) return p.add(.{ .start = p.pushed_at, .end = p.pushed_at + Time.day, .all_day = true });
    if (p.kind != .days) {
        const at = p.pushed_at + p.work_start.number();
        return p.add(.{ .start = at, .end = at + p.usualSeconds() });
    }
    if (p.pushed_row) return;
    const step = p.stepSeconds();
    const start = @divFloor(p.pushed_at, step) * step;
    return p.add(.{ .start = start, .end = start + p.usualSeconds() });
}

fn usualSeconds(p: *const Planner) i64 {
    return @as(i64, @max(1, p.usual_length)) * 60;
}

fn showTooltip(p: *Planner) Error!void {
    const w = &p.group.widget;
    if (p.pieceAt(app.current.x, app.current.y)) |piece| if (try p.entryOn(piece.entry, piece.occurrence)) |e| {
        const area = p.rectOf(piece).intersect(if (piece.all_day and p.kind == .days) p.rowsRect() else p.area.view);
        if (0 < e.tooltip.len) return Tooltip.enter(w, area, e.tooltip);
        var buffer: [30]u8 = undefined;
        var other: [30]u8 = undefined;
        // Also as it is where it was meant.
        const own = try p.ownEntryOn(piece.entry, piece.occurrence) orelse e;
        const there = if (own.zone) |z| z.name else "";
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(app.gpa);
        try text.print(app.gpa, "{s}\n{s}", .{ own.name, timesText(&buffer, .of(e)) });
        if (0 < there.len and !own.all_day and !own.start.eql(e.start)) try text.print(app.gpa, "\n{s} {s}", .{ timesText(&other, .of(own)), there });
        for ([_][]const u8{ own.place, own.about }) |more| if (0 < more.len) {
            const start = beginningOf(more);
            try text.print(app.gpa, "\n{s}{s}", .{ start, if (start.len < more.len) "…" else "" });
        };
        const hint = try Tooltip.quoted(app.gpa, std.mem.trimStart(u8, text.items, "\n"));
        defer app.gpa.free(hint);
        return Tooltip.enter(w, area, hint);
    };
    // What has no room.
    if (try p.openedAtMouse()) |column| if (0 < p.hiddenIn(column)) {
        var text: std.ArrayList(u8) = .empty;
        defer text.deinit(app.gpa);
        for (p.pieces.items) |piece| {
            if (column < piece.column or piece.last < column or !p.isHidden(piece)) continue;
            const e = try p.entryOn(piece.entry, piece.occurrence) orelse continue;
            if (0 < text.items.len) try text.append(app.gpa, '\n');
            const line = try lineText(piece, e);
            defer app.gpa.free(line);
            try text.appendSlice(app.gpa, line);
        }
        const hint = try Tooltip.quoted(app.gpa, text.items);
        defer app.gpa.free(hint);
        const r = p.columnRect(column);
        return Tooltip.enter(w, r.intersect(p.numberRect(column).merge(p.lineRect(column, p.shown_rows - 1))), hint);
    };
    Tooltip.enter(w, .{}, "");
}

/// Texts from calendar files can be very long. A tooltip has room for some lines.
fn beginningOf(text: []const u8) []const u8 {
    const most_lines = 8;
    const most_bytes = 400;
    var lines: usize = 1;
    var end: usize = 0;
    while (end < text.len) : (end += 1) {
        if (text[end] == '\n') lines += 1;
        if (most_lines < lines) break;
        // Not inside of a character.
        if (most_bytes <= end and text[end] & 0xc0 != 0x80) break;
    }
    return text[0..end];
}

/// As it is in a month: "09:30 Name". The caller frees it with app.gpa.
fn lineText(piece: Piece, e: Entry) Error![]u8 {
    if (piece.all_day) return app.gpa.dupe(u8, e.name);
    var buffer: [11]u8 = undefined;
    return std.fmt.allocPrint(app.gpa, "{s} {s}", .{ e.start.time.write(&buffer, false), e.name });
}

/// As in "09:30 - 10:30". For whole days these are dates.
fn timesText(buffer: *[30]u8, span: Span) []const u8 {
    if (span.all_day) {
        const last = Moment.fromNumber(span.end - 1) orelse return "";
        const days_: Date.Period = .init((Moment.fromNumber(span.start) orelse return "").date, last.date);
        return days_.write(buffer[0..23]);
    }
    var one: [11]u8 = undefined;
    var other: [11]u8 = undefined;
    const start = Moment.fromNumber(span.start) orelse return "";
    const end = Moment.fromNumber(span.end) orelse return "";
    // Only when something is due.
    if (span.start == span.end) return std.fmt.bufPrint(buffer, "{s}", .{start.time.write(&one, false)}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{s} - {s}", .{ start.time.write(&one, false), end.time.write(&other, false) }) catch unreachable;
}

/// This may call back, so do nothing after it.
fn handleKey(p: *Planner) Error!bool {
    // The field did not want the key.
    if (p.renaming != null) return false;
    const w = &p.group.widget;
    const m = app.current.modifiers;
    const key = app.current.key;
    if (m.ctrl or m.meta) return false;
    try p.layoutNow();
    const reading = app.readingKey();
    if (m.alt) {
        const old = try p.currentEntry();
        const is_whole = if (old) |e| e.all_day else false;
        const step: i64 = if (is_whole) Time.day else p.stepSeconds();
        // There is no time that these could change.
        if (is_whole and p.kind != .month and (reading == .up or reading == .down)) return true;
        const by: i64 = switch (reading) {
            // In a month that is where the other weeks are.
            .up => if (p.kind == .month) -7 * Time.day else -step,
            .down => if (p.kind == .month) 7 * Time.day else step,
            .left => -Time.day,
            .right => Time.day,
            else => return false,
        };
        const i = p.current orelse return false;
        if (!try p.canChange(i)) return false;
        if (m.shift and try p.isTask(i)) return true;
        var to: Span = .of((try p.currentEntry()).?);
        if (m.shift) to.end = @max(to.end + by, to.start + step) else {
            to.start += by;
            to.end += by;
        }
        try p.changeTo(i, p.occurrence, to);
        return true;
    }
    switch (key) {
        .enter, .keypad_enter => {
            if (!w.when.enter_key or p.current == null) return false;
            p.tell(.activated);
            return true;
        },
        .f2 => return if (p.current) |i| p.startRename(i) else false,
        .space => return p.checkCurrent(),
        .delete => {
            try p.remove(p.current orelse return false);
            return true;
        },
        .insert => {
            const s = p.source orelse return false;
            if (s.vtable.add == null) return false;
            const current = try p.currentEntry();
            // Behind the current one, or where the work begins.
            const start = if (current) |e| Span.of(e).end else (Moment{ .date = p.usualDay(), .time = p.work_start }).number();
            if (current) |e| if (e.all_day and p.all_day_row) {
                try p.add(.{ .start = start, .end = start + Time.day, .all_day = true });
                return true;
            };
            try p.add(.{ .start = start, .end = start + p.usualSeconds() });
            return true;
        },
        .page_up, .page_down => if (p.kind == .agenda) {
            const to = p.pageAway(key == .page_up) orelse return true;
            try p.goTo(to);
            return true;
        } else {
            try p.turnPage(if (key == .page_up) -1 else 1);
            return true;
        },
        else => {},
    }
    if (m.shift) return false;
    const to = p.nextOne(reading) orelse return switch (reading) {
        // At the end it stays here, instead of moving the focus to other widgets.
        .left, .right, .up, .down, .home, .end => true,
        else => false,
    };
    try p.goTo(to);
    return true;
}

/// This may call back, so do nothing after it.
fn goTo(p: *Planner, to: Piece) Error!void {
    try p.scrollTo(to);
    p.select(to);
}

fn scrollTo(p: *Planner, to: Piece) Error!void {
    if (!to.isDay()) return p.showOne(to.entry, to.occurrence);
    p.wanted = .{ .entry = .{ to.entry, to.occurrence } };
    p.group.widget.relayout();
}

/// For adding one with the keyboard.
fn usualDay(p: *const Planner) Date {
    if (p.kind == .days) return p.first;
    const today = p.momentNow().date;
    if (p.current_day) |day| return day;
    if (p.kind == .agenda) return if (p.shownDays().contains(today)) today else p.first;
    const start = p.shownMonth();
    return if (today.year == start.year and today.month == start.month) today else start;
}

/// The one in an agenda that is as far from the current one as can be seen at once, or the last one there.
fn pageAway(p: *const Planner, back: bool) ?Piece {
    const page = @max(1, @divTrunc(p.area.view.h, p.sizes.row) - 1);
    var best: ?Piece = null;
    const here = for (p.keyStops()) |piece| {
        if (p.isCurrent(piece)) break piece.lane;
    } else return p.nextOne(.home);
    for (p.keyStops()) |piece| {
        if (!piece.leads()) continue;
        if (back) {
            if (here <= piece.lane) break;
            best = piece;
            if (here - page <= piece.lane) break;
        } else if (here < piece.lane) {
            if (best != null and here + page < piece.lane) break;
            best = piece;
        }
    }
    return best;
}

/// Of those that are shown. Null if there is none in this direction.
fn nextOne(p: *const Planner, key: @TypeOf(app.current.key)) ?Piece {
    const all = p.keyStops();
    if (all.len == 0) return null;
    const here = for (all, 0..) |piece, i| {
        if (p.isCurrent(piece)) break i;
    } else null;
    const at = here orelse return switch (key) {
        .left, .right, .up, .down, .home => all[0],
        .end => p.lastOne(),
        else => null,
    };
    switch (key) {
        .home => return all[0],
        .end => return p.lastOne(),
        .up => {
            var i = at;
            while (0 < i) {
                i -= 1;
                if (all[i].leads() and !all[i].isSame(all[at])) return all[i];
            }
            return null;
        },
        .down => {
            for (all[at..]) |piece| if (piece.leads() and !piece.isSame(all[at])) return piece;
            return null;
        },
        .left, .right => {
            // In the next day that has some, or is shown without any, the one that begins at the nearest time.
            const back = key == .left;
            var best: ?Piece = null;
            for (all) |piece| {
                if (!piece.leads() or piece.isSame(all[at]) or (if (back) all[at].column <= piece.column else piece.column <= all[at].column)) continue;
                const b = best orelse {
                    best = piece;
                    continue;
                };
                const nearer = if (back) b.column < piece.column else piece.column < b.column;
                if (nearer or (piece.column == b.column and @abs(piece.top - all[at].top) < @abs(b.top - all[at].top))) best = piece;
            }
            return best;
        },
        else => return null,
    }
}

fn lastOne(p: *const Planner) ?Piece {
    const all = p.keyStops();
    var i = all.len;
    while (0 < i) {
        i -= 1;
        if (all[i].leads()) return all[i];
    }
    return null;
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Error!void {
    const p = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        const moment = p.momentNow();
        try p.drawHeader(c, moment);
        {
            try c.pushClip(p.area.view);
            defer c.popClip();
            switch (p.kind) {
                .days => try p.drawDays(c, moment),
                .month => try p.drawMonth(c, moment),
                .agenda => try p.drawAgenda(c, moment),
            }
        }
        if (0 < p.shown_rows and p.kind == .days) try p.drawRows(c);
    }
    try in_place.draw(p.editor, c, p.editor_view, own);
    try p.area.draw(c, own);
}

fn drawHeader(p: *Planner, c: *Canvas, moment: Moment) Error!void {
    const w = &p.group.widget;
    const inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const h = @min(p.sizes.header, inside.h);
    if (h <= 0) return;
    const button = w.style.get(.button_color);
    c.setStyle(w.style, .{ .output = true, .inactive_r = !w.reallyActive() });
    const ink = c.color;
    c.color = button;
    c.fillRect(.init(inside.x, inside.y, inside.w, h));
    const font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    var column: i32 = 0;
    while (column < if (p.kind == .month) 7 else p.columnCount()) : (column += 1) {
        const day = p.first.addDays(column) orelse break;
        const r = p.columnRect(column);
        var buffer: [100]u8 = undefined;
        const is_today = p.kind != .month and day.eql(moment.date);
        c.color = if (is_today or !w.reallyActive()) ink else ink.lerp(button, 0.35);
        c.font = if (is_today) font.bold() else font;
        const place_: Rectangle = .init(r.x + 1, inside.y, r.w - 1, h);
        try c.pushClip(place_);
        defer c.popClip();
        const text = if (p.kind == .month) Calendar.day_names[@backingInt(day.weekday())] else headerText(&buffer, day);
        try label_text.drawText(c, text, place_, .{ .raw_label = true });
    }
    c.color = ink.lerp(button, 0.6);
    c.fillRect(.init(inside.x, inside.y + h - 1, inside.w, 1));
}

fn drawDays(p: *Planner, c: *Canvas, moment: Moment) Error!void {
    const w = &p.group.widget;
    const view = p.area.view;
    if (view.isEmpty()) return;
    const inactive = !w.reallyActive();
    c.setStyle(w.style, .{ .inactive_r = inactive });
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const back = w.style.get(.color);
    const ink = c.color;
    const button = w.style.get(.button_color);
    const rest = back.lerp(button, 0.45);
    c.color = rest;
    c.fillRect(view);
    const work_top = p.yOf(p.work_start.number());
    const work_bottom = p.yOf(if (p.work_end.before(p.work_start)) Time.day else p.work_end.number());
    c.color = back;
    c.fillRect(.init(view.x, work_top, view.w, work_bottom - work_top));

    // The hours, and lines for them and for the halves.
    const side = Widget.placedIn(.init(view.x, view.y, @min(p.sizes.side, view.w), view.h), view);
    const days = Widget.placedIn(.init(view.x + side.w, view.y, view.w - side.w, view.h), view);
    c.color = button;
    c.fillRect(side);
    for (0..25) |i| {
        const h: i32 = @intCast(i);
        const y = p.yOf(h * hour);
        if (view.bottom() <= y) break;
        if (y + p.sizes.hour <= view.y) continue;
        c.color = ink.lerp(back, 0.75);
        c.fillRect(.init(view.x, y, view.w, 1));
        if (i == 24) break;
        c.color = ink.lerp(back, 0.9);
        if (3 * p.sizes.pad < p.sizes.hour) c.fillRect(.init(days.x, y + @divTrunc(p.sizes.hour, 2), days.w, 1));
        var buffer: [11]u8 = undefined;
        c.color = w.style.get(.label_color).contrast(button);
        if (inactive) c.color = c.color.lerp(button, 0.5);
        const text = hourText(&buffer, @intCast(h));
        try label_text.drawText(c, text, .init(side.x + p.sizes.pad, y + 2, side.w - 2 * p.sizes.pad, p.sizes.line), .{
            .raw_label = true,
            .align_top = true,
            .align_right = !app.right_to_left,
            .align_left = app.right_to_left,
        });
    }
    var column: i32 = 0;
    c.color = ink.lerp(back, 0.7);
    while (column < p.columnCount()) : (column += 1) {
        const r = p.columnRect(column);
        c.fillRect(.init(if (app.right_to_left) r.right() - 1 else r.x, view.y, 1, view.h));
    }

    const moving = p.isMoved();
    for (p.pieces.items) |piece| {
        if (piece.all_day) continue;
        const r = p.rectOf(piece);
        if (r.intersect(view).isEmpty() or !c.isVisible(r)) continue;
        const e = try p.entryOn(piece.entry, piece.occurrence) orelse continue;
        try p.drawPiece(c, piece, e, null, moving and p.isCurrent(piece));
    }
    try p.drawNow(c, moment);
    const span = p.offered orelse return;
    if (span.all_day) return;
    var some: std.ArrayList(Piece) = .empty;
    defer some.deinit(app.gpa);
    try p.addPieces(&some, 0, null, span, (p.placed orelse return).shortest);
    const e = try p.offeredEntry();
    for (some.items) |piece| try p.drawPiece(c, piece, e, span, false);
}

/// Only asks for the entries that can be seen.
fn drawAgenda(p: *Planner, c: *Canvas, moment: Moment) Error!void {
    const w = &p.group.widget;
    const view = p.area.view;
    if (view.isEmpty()) return;
    const inactive = !w.reallyActive();
    c.setStyle(w.style, .{ .inactive_r = inactive });
    c.size = w.style.get(.text_size);
    const font = w.style.get(.text_font);
    const back = w.style.get(.color);
    const ink = c.color;
    const button = w.style.get(.button_color);
    const selection = w.style.get(.selection_color);
    const pad = p.sizes.pad;
    const sides: @TypeOf(w.flags) = .{ .raw_label = true, .align_left = !app.right_to_left, .align_right = app.right_to_left };
    c.font = font;
    c.color = back;
    c.fillRect(view);
    if (p.rows == 0) {
        c.color = ink.lerp(back, 0.4);
        try label_text.drawText(c, nothing_text, view, .{ .raw_label = true, .align_wrap = true });
    }
    const top = @divFloor(p.area.y, p.sizes.row);
    const moving = p.isMoved();
    // All lines of the day where something would be dropped.
    var landing: ?Rectangle = null;
    const first_name = p.nameAt(top) orelse p.names.items.len;
    for (p.names.items[first_name..], first_name..) |entry, i| {
        const line = p.agendaLine(entry.line);
        if (view.bottom() <= line.y) break;
        const below = if (i + 1 < p.names.items.len) p.names.items[i + 1].line else p.rows;
        if (p.offered != null and p.offered_row == entry.column) landing = line.merge(p.agendaLine(below - 1));
        const day = p.first.addDays(entry.column) orelse break;
        if (!c.isVisible(line)) continue;
        // Those without entries are paler, with a line between them.
        const is_empty = below == entry.line + 1;
        const chosen = p.current == null and std.meta.eql(p.current_day, @as(?Date, day));
        const face = if (chosen) (if (inactive) selection.lerp(back, 0.5) else selection) else if (is_empty) back.lerp(button, 0.45) else button;
        const r: Rectangle = .init(line.x, line.y, line.w, line.h - @intFromBool(is_empty));
        c.color = face;
        c.fillRect(r);
        c.font = if (day.eql(moment.date)) font.bold() else font;
        c.color = (if (chosen) w.style.get(.selection_text_color) else w.style.get(.label_color)).contrast(face);
        if (inactive) c.color = c.color.lerp(face, 0.5);
        c.background = face;
        var buffer: [200]u8 = undefined;
        try label_text.drawCut(c, nameText(&buffer, day, moment.date.year), .init(line.x + pad, line.y, line.w - 2 * pad, line.h), sides);
        if (chosen and w.isFocused()) c.focusRect(r);
    }
    c.font = font;
    for (p.pieces.items[p.firstFrom(top)..]) |piece| {
        const line = p.agendaLine(piece.lane);
        if (view.bottom() <= line.y) break;
        if (!c.isVisible(line)) continue;
        const e = try p.entryOn(piece.entry, piece.occurrence) orelse continue;
        const r = p.rectOf(piece);
        // It is faint where it was before, as in the other kinds.
        const is_faint = moving and p.isCurrent(piece);
        const chosen = !is_faint and p.isCurrent(piece);
        const face = if (!chosen) back else if (inactive) selection.lerp(back, 0.5) else selection;
        c.color = face;
        c.fillRect(r);
        const own = p.colorOf(e);
        c.color = if (inactive or is_faint) own.lerp(back, 0.6) else own;
        c.fillRect(Widget.placedIn(.init(r.x, r.y, pad, r.h), r));
        c.background = face;
        const text_color = if (chosen) w.style.get(.selection_text_color).contrast(face) else if (is_faint) ink.lerp(back, 0.5) else ink;
        var buffer: [30]u8 = undefined;
        c.color = text_color.lerp(face, 0.3);
        try label_text.drawText(c, partText(&buffer, piece, e), Widget.placedIn(.init(r.x + 2 * pad, r.y, p.sizes.side - 2 * pad, r.h), r), sides);
        c.color = if (e.check orelse false) text_color.lerp(face, 0.4) else text_color;
        const box = p.checkOf(piece, e);
        if (box) |b| try p.drawCheck(c, b, piece, e);
        const before = p.sizes.side + if (box) |b| b.w + pad else 0;
        const place_ = Widget.placedIn(.init(r.x + before, r.y, r.w - before - pad, r.h), r);
        if (0 < place_.w) {
            try c.pushClip(place_);
            defer c.popClip();
            try label_text.drawCut(c, e.name, place_, sides);
        }
        if (chosen and w.isFocused()) c.focusRect(r);
    }
    if (landing) |r| {
        c.color = selection;
        const wide = @max(1, w.scaled(2));
        c.fillRect(.init(r.x, r.y, r.w, wide));
        c.fillRect(.init(r.x, r.bottom() - wide, r.w, wide));
        c.fillRect(.init(r.x, r.y, wide, r.h));
        c.fillRect(.init(r.right() - wide, r.y, wide, r.h));
    }
    try p.drawTomorrow(c, moment);
}

/// The times that are in one day of an agenda, such as "22:00 -" if it goes on. Empty for whole days.
fn partText(buffer: *[30]u8, piece: Piece, e: Entry) []const u8 {
    if (e.all_day) return "";
    var one: [11]u8 = undefined;
    if (piece.starts and piece.ends) return timesText(buffer, .of(e));
    if (piece.starts) return std.fmt.bufPrint(buffer, "{s} -", .{e.start.time.write(&one, false)}) catch unreachable;
    if (piece.ends) return std.fmt.bufPrint(buffer, "- {s}", .{e.end.time.write(&one, false)}) catch unreachable;
    return "";
}

/// Draws it again when it is another day.
fn drawTomorrow(p: *const Planner, c: *Canvas, moment: Moment) Error!void {
    if (p.now != null) return;
    const w = &p.group.widget;
    try c.drawAgain(.sized(w.rect.w, w.rect.h), app.now() + @as(i96, @max(1, Time.day - moment.time.number())) * std.time.ns_per_s);
}

fn drawMonth(p: *Planner, c: *Canvas, moment: Moment) Error!void {
    const w = &p.group.widget;
    const view = p.area.view;
    if (view.isEmpty()) return;
    c.setStyle(w.style, .{ .inactive_r = !w.reallyActive() });
    c.size = w.style.get(.text_size);
    const font = w.style.get(.text_font);
    const back = w.style.get(.color);
    const ink = c.color;
    const selection = w.style.get(.selection_color);
    const rest = back.lerp(w.style.get(.button_color), 0.45);
    const month = p.shownMonth().month;
    const sides: @TypeOf(w.flags) = .{ .raw_label = true, .align_left = !app.right_to_left, .align_right = app.right_to_left };
    if (0 < p.sizes.side) {
        const side = Widget.placedIn(.init(view.x, view.y, @min(p.sizes.side, view.w), view.h), view);
        const button = w.style.get(.button_color);
        c.color = button;
        c.fillRect(side);
        try c.pushClip(side);
        defer c.popClip();
        c.font = font;
        // That of the Thursday, which there is in every row.
        const to_thursday = @mod(@as(i32, @backingInt(Date.Weekday.thursday)) - @backingInt(p.first.weekday()), 7);
        var week: i32 = 0;
        while (week < p.weekCount()) : (week += 1) {
            const r = p.columnRect(7 * week);
            c.color = ink.lerp(back, 0.7);
            c.fillRect(.init(side.x, r.y, side.w, 1));
            const thursday = p.first.addDays(7 * week + to_thursday) orelse continue;
            var buffer: [3]u8 = undefined;
            c.color = ink.lerp(button, 0.35);
            // At the height of the numbers of the days.
            try label_text.drawText(c, std.fmt.bufPrint(&buffer, "{d}", .{thursday.week()}) catch unreachable, .init(side.x, r.y + 1, side.w, @min(p.sizes.row, r.h - 1)), .{ .raw_label = true });
        }
    }
    var column: i32 = 0;
    while (column < p.columnCount()) : (column += 1) {
        const r = p.columnRect(column);
        const day = p.first.addDays(column);
        const is_other = if (day) |d| d.month != month else true;
        c.color = if (is_other) rest else back;
        c.fillRect(r);
        c.color = ink.lerp(back, 0.7);
        c.fillRect(.init(r.x, r.y, r.w, 1));
        c.fillRect(.init(if (app.right_to_left) r.right() - 1 else r.x, r.y, 1, r.h));
        const d = day orelse continue;
        const number = p.numberRect(column);
        const is_today = d.eql(moment.date);
        c.font = if (is_today) font.bold() else font;
        c.color = if (is_other) ink.lerp(rest, 0.5) else ink;
        if (is_today) {
            const face = if (w.reallyActive()) selection else selection.lerp(back, 0.5);
            c.color = face;
            c.fillRect(number);
            c.color = w.style.get(.selection_text_color).contrast(face);
        }
        var buffer: [30]u8 = undefined;
        {
            try c.pushClip(number);
            defer c.popClip();
            try label_text.drawText(c, std.fmt.bufPrint(&buffer, "{d}", .{d.day}) catch unreachable, number, .{ .raw_label = true });
        }
        const hidden = p.hiddenIn(column);
        if (hidden == 0 or p.shown_rows == 0) continue;
        const line = p.lineRect(column, p.shown_rows - 1);
        c.font = font;
        c.color = ink.lerp(back, 0.3);
        // The keys also go to those that have no room.
        for (p.pieces.items) |piece| if (p.isCurrent(piece) and piece.column <= column and column <= piece.last and p.isHidden(piece)) {
            c.color = selection;
            c.fillRect(Widget.placedIn(.init(line.x + 1, line.y, line.w - 1 - p.sizes.pad, line.h - 1), line));
            c.color = w.style.get(.selection_text_color).contrast(selection);
        };
        try label_text.drawText(c, std.fmt.bufPrint(&buffer, "+{d}", .{hidden}) catch unreachable, .init(line.x + 2 * p.sizes.pad, line.y, line.w - 4 * p.sizes.pad, line.h - 1), sides);
    }
    c.font = font;
    const moving = p.isMoved();
    for (p.pieces.items) |piece| {
        if (p.isHidden(piece) or !c.isVisible(p.rectOf(piece))) continue;
        const e = try p.entryOn(piece.entry, piece.occurrence) orelse continue;
        try p.drawPiece(c, piece, e, null, moving and p.isCurrent(piece));
    }
    if (p.offered) |span| {
        var some: std.ArrayList(Piece) = .empty;
        defer some.deinit(app.gpa);
        try p.addLines(&some, 0, null, span);
        const e = try p.offeredEntry();
        for (some.items) |*piece| {
            piece.lane = p.offered_row;
            try p.drawPiece(c, piece.*, e, span, false);
        }
    }
    try p.drawTomorrow(c, moment);
}

/// If the current one is somewhere else already.
fn isMoved(p: *const Planner) bool {
    return p.offered != null and p.push != .new and p.push != .drop;
}

/// The one that is seen where it would be. It has no name yet if it is a new one.
fn offeredEntry(p: *const Planner) Error!Entry {
    if (p.arriving) |e| return e;
    if (p.isMoved()) if (try p.currentEntry()) |e| return e;
    return .{ .start = .{ .date = p.first }, .end = .{ .date = p.first } };
}

/// Those for whole days.
fn drawRows(p: *Planner, c: *Canvas) Error!void {
    const w = &p.group.widget;
    const all = p.rowsRect();
    const inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    c.setStyle(w.style, .{ .inactive_r = !w.reallyActive() });
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const back = w.style.get(.color);
    const ink = c.color;
    const button = w.style.get(.button_color);
    // Also above the scrollbar.
    c.color = button;
    c.fillRect(.init(inside.x, all.y, inside.w, all.h));
    const side = Widget.placedIn(.init(all.x, all.y, @min(p.sizes.side, all.w), all.h), all);
    const days_ = Widget.placedIn(.init(all.x + side.w, all.y, all.w - side.w, all.h), all);
    try c.pushClip(all);
    defer c.popClip();
    c.color = back;
    c.fillRect(days_);
    c.color = ink.lerp(back, 0.7);
    var column: i32 = 0;
    while (column < p.columnCount()) : (column += 1) {
        const r = p.columnRect(column);
        c.fillRect(.init(if (app.right_to_left) r.right() - 1 else r.x, all.y, 1, all.h));
    }
    const moving = p.isMoved();
    for (p.pieces.items) |piece| {
        if (!piece.all_day or p.isHidden(piece)) continue;
        const e = try p.entryOn(piece.entry, piece.occurrence) orelse continue;
        try p.drawPiece(c, piece, e, null, moving and p.isCurrent(piece));
    }
    if (p.canFold()) {
        c.color = w.style.get(.label_color).contrast(button);
        const h = p.sizes.row;
        try flitz.drawArrow(c, .init(side.x, side.bottom() - h, side.w, h), if (p.all_rows) .up else .down);
    }
    if (p.shown_rows < p.rows) {
        column = 0;
        while (column < p.columnCount()) : (column += 1) {
            var hidden: usize = 0;
            for (p.pieces.items) |piece| hidden += @intFromBool(p.isHidden(piece) and piece.column <= column and column <= piece.last);
            if (hidden == 0) continue;
            const r = p.columnRect(column);
            var buffer: [30]u8 = undefined;
            c.color = ink.lerp(back, 0.3);
            const place_: Rectangle = .init(r.x + p.sizes.pad, all.bottom() - p.sizes.row, r.w - 2 * p.sizes.pad, p.sizes.row);
            try label_text.drawText(c, std.fmt.bufPrint(&buffer, "+{d}", .{hidden}) catch unreachable, place_, .{ .raw_label = true, .align_left = !app.right_to_left, .align_right = app.right_to_left });
        }
    }
    if (p.offered) |span| if (span.all_day) if (p.wholeDays(0, null, span)) |found| {
        var piece = found;
        piece.lane = p.offered_row;
        const e = try p.offeredEntry();
        try p.drawPiece(c, piece, e, span, false);
    };
    c.color = ink.lerp(back, 0.5);
    c.fillRect(.init(inside.x, all.bottom() - 1, inside.w, 1));
}

/// A color that can hardly be seen on the background, such as a very pale one from a file, becomes somewhat more like that of the text.
fn colorOf(p: *const Planner, e: Entry) Color {
    const style = p.group.widget.style;
    const back = style.get(.color);
    const own = e.color orelse return style.get(.selection_color).lerp(back, 0.4);
    const a = own.split();
    const b = back.split();
    const apart = @abs(@as(i32, a.r) - b.r) + @abs(@as(i32, a.g) - b.g) + @abs(@as(i32, a.b) - b.b);
    return if (apart < 64) own.lerp(style.get(.text_color), 0.3) else own;
}

/// With other times while it is moved. It is faint where it was before that.
fn drawPiece(p: *Planner, c: *Canvas, piece: Piece, e: Entry, span: ?Span, is_faint: bool) Error!void {
    const w = &p.group.widget;
    const r = p.rectOf(piece);
    const pad = p.sizes.pad;
    const back = w.style.get(.color);
    const selection = w.style.get(.selection_color);
    const chosen = !is_faint and (span != null or p.isCurrent(piece));
    const own = p.colorOf(e);
    var face = if (chosen) selection else own.lerp(back, 0.6);
    if (is_faint or !w.reallyActive()) face = face.lerp(back, 0.6);
    c.color = face;
    // In a month the lines are only filled if there is more than one day, or if it is chosen.
    if (p.kind != .month or piece.all_day or chosen) c.fillRect(r) else face = back;
    // Its own color is still seen while it is chosen.
    c.color = if (is_faint) own.lerp(back, 0.6) else own;
    const stripe = Widget.placedIn(.init(r.x, r.y, @min(r.w, pad), r.h), r);
    // It marks where one for whole days begins.
    if (piece.starts or !piece.all_day) c.fillRect(stripe);
    c.background = face;
    const ink = if (chosen) w.style.get(.selection_text_color).contrast(face) else w.style.get(.text_color).contrast(face);
    const is_done = e.check orelse false;
    c.color = if (is_faint or !w.reallyActive()) ink.lerp(face, 0.5) else if (is_done) ink.lerp(face, 0.4) else ink;
    const box = if (span == null) p.checkOf(piece, e) else null;
    if (box) |b| try p.drawCheck(c, b, piece, e);
    const before = 2 * pad + if (box) |b| b.w + pad else 0;
    // As much as there is room for, without halves of lines.
    const top = p.textTop(piece, r);
    const lines = @max(1, @divTrunc(r.bottom() - top - 2, p.sizes.line));
    var text = Widget.placedIn(.init(r.x + before, top + 1, r.w - before - 1, lines * p.sizes.line), r);
    if (0 < text.w) {
        try c.pushClip(text);
        defer c.popClip();
        const sides: @TypeOf(w.flags) = .{ .raw_label = true, .align_top = true, .align_left = !app.right_to_left, .align_right = app.right_to_left };
        // The times stay the same in a month.
        if (span != null and !(p.kind == .month and p.push != .new)) {
            const s = span.?;
            var buffer: [30]u8 = undefined;
            try label_text.drawText(c, timesText(&buffer, s), text, sides.with(.{ .align_wrap = true }));
        } else if (p.kind == .month) {
            const line = try lineText(piece, e);
            defer app.gpa.free(line);
            try label_text.drawCut(c, line, text, sides);
        } else if (lines == 1) {
            try label_text.drawCut(c, e.name, text, sides);
        } else {
            const size = try label_text.measure(c, e.name, text.w, sides.with(.{ .align_wrap = true }));
            const used = if (size.w <= text.w) size.h else try p.drawWords(c, e.name, text, sides);
            if (size.w <= text.w) try label_text.drawText(c, e.name, text, sides.with(.{ .align_wrap = true }));
            // The time, if there is still room for it.
            var buffer: [30]u8 = undefined;
            const times = timesText(&buffer, .of(e));
            text.setTop(text.y + used);
            if (p.sizes.line <= text.h and try c.textWidth(times) <= @as(f32, @floatFromInt(text.w))) {
                c.color = c.color.lerp(face, 0.3);
                try label_text.drawText(c, times, text, sides);
            }
        }
    }
    if (chosen and span == null and w.isFocused()) c.focusRect(r);
}

/// For names with words that are too long for a line. Those end with three dots, instead of being cut off. Returns the height
/// of the lines.
fn drawWords(p: *const Planner, c: *Canvas, name: []const u8, r: Rectangle, sides: flitz.Flags) Error!i32 {
    var y = r.y;
    var rest = std.mem.trim(u8, name, " \n");
    while (0 < rest.len and y + p.sizes.line <= r.bottom()) : (y += p.sizes.line) {
        // At least one word, and then as many as fit.
        var n = std.mem.indexOfAny(u8, rest, " \n") orelse rest.len;
        while (n < rest.len and rest[n] == ' ') {
            const next = std.mem.indexOfAnyPos(u8, rest, n + 1, " \n") orelse rest.len;
            if (@as(f32, @floatFromInt(r.w)) < try c.textWidth(rest[0..next])) break;
            n = next;
        }
        try label_text.drawCut(c, rest[0..n], .init(r.x, y, r.w, p.sizes.line), sides);
        rest = std.mem.trimStart(u8, rest[n..], " \n");
    }
    return y - r.y;
}

/// A line where it is now, which moves on with every minute.
fn drawNow(p: *Planner, c: *Canvas, moment: Moment) Error!void {
    const n = moment.date.number() - p.first.number();
    if (n < 0 or p.columnCount() <= n) return;
    const r = p.columnRect(n);
    const y = p.yOf(moment.time.number());
    c.color = .rgb(0xd0, 0x30, 0x30);
    c.fillRect(.init(r.x, y - 1, r.w, 2));
    if (p.now == null) try c.drawAgain(.sized(p.group.widget.rect.w, p.group.widget.rect.h), app.now() + std.time.ns_per_min);
}
