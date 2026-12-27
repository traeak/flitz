// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! One or more days beside each other with the hours down the side, and what is to happen in them. It asks the program for
//! the entries. The user drags over an empty place to add one, drags one to move it, and drags its upper or lower edge to
//! make it longer or shorter, if the source can do that. FLTK 2 has no such widget.
//!
//! An entry may go over midnight, and is then seen in both days. Those at the same time are beside each other.

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Calendar = @import("Calendar.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Date = @import("Date.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Moment = @import("Moment.zig");
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Time = @import("Time.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label.zig");
const platform = @import("platform.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Planner = @This();

const Error = Widget.Error;

/// The button color is behind the names of the days and the hours.
pub var default_style: Style = .{ .parent = &Style.default };
/// The field in which a name is edited.
pub var editor_style: Style = .{ .parent = &Input.default_style, .box = &boxes.border.symbol };

pub const Entry = struct {
    start: Moment,
    /// At midnight it is the start of the next day.
    end: Moment,
    /// Only has to be valid until the next entry is asked for. There are no @ codes in it.
    name: []const u8 = "",
    color: ?Color = null,
    /// If empty it is the name and the time.
    tooltip: []const u8 = "",
    /// The user cannot change, rename or remove it.
    read_only: bool = false,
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
        add: ?*const fn (*anyopaque, start: Moment, end: Moment) Error!?usize = null,
        /// The entry should be at another time. Returns its number, which may be another one than before, or null if it stays
        /// where it was.
        change: ?*const fn (*anyopaque, entry: usize, start: Moment, end: Moment) Error!?usize = null,
        /// False if it stays.
        remove: ?*const fn (*anyopaque, entry: usize) Error!bool = null,
        /// Keep the name, or return false if it cannot be used; then the field stays open. The text is gone afterwards.
        rename: ?*const fn (*anyopaque, entry: usize, name: []const u8) Error!bool = null,
    };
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
    removed,
    /// Other days are shown.
    turned,
};

const hour = 60 * 60;
/// In seconds since the year 1 began.
const Span = struct {
    start: i64,
    end: i64,

    fn of(e: Entry) Span {
        const start = e.start.number();
        return .{ .start = start, .end = @max(start, e.end.number()) };
    }
};

/// What is seen of an entry in one day.
const Piece = struct {
    entry: usize,
    /// Counted from where one begins to read.
    column: i32,
    /// In seconds of the day. It has room for one line, even if it is shorter than that.
    top: i32,
    bottom: i32,
    /// If these are the ends of the entry.
    starts: bool,
    ends: bool,
    /// Which one of those that are beside each other, and how many these are.
    lane: i32 = 0,
    lanes: i32 = 1,

    fn before(_: void, a: Piece, b: Piece) bool {
        if (a.column != b.column) return a.column < b.column;
        if (a.top != b.top) return a.top < b.top;
        // The longer ones are first.
        if (a.bottom != b.bottom) return b.bottom < a.bottom;
        return a.entry < b.entry;
    }
};

const Sizes = struct {
    line: i32 = 1,
    pad: i32 = 0,
    /// The one with the names of the days.
    header: i32 = 0,
    /// The width of the hours at the side.
    side: i32 = 0,
    hour: i32 = 1,
};

const Push = enum {
    nothing,
    /// On an entry, or its edge, that did not move yet.
    hold,
    hold_start,
    hold_end,
    /// Beside the entries.
    empty,
    move,
    start,
    end,
    new,
    /// After the escape key.
    stopped,

    fn isMoving(p: Push) bool {
        return switch (p) {
            .move, .start, .end, .new => true,
            else => false,
        };
    }
};

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// The first day that is shown. Change it with showDay() or turn().
first: Date,
/// How many days are shown. Call group.widget.relayout() after setting this and the next ones.
days: u8 = 7,
/// The height of an hour. If null it follows the size of the text.
hour_height: ?i32 = null,
/// At other times the background is darker. It begins with these.
work_start: Time = .{ .hour = 8 },
work_end: Time = .{ .hour = 18 },
/// In minutes. What the user moves goes to multiples of this.
step: u16 = 15,
/// How long one is that is added with the keyboard or a double click, in minutes.
usual_length: u16 = 60,
/// For the line that shows what time it is. Null for the time that it is.
now: ?Moment = null,
/// How many hours, and digits in the name of an entry, it should have room for, see Widget.measure.
wanted_hours: u8 = 8,
wanted_digits: u8 = 11,
area: ScrollArea,
/// Why it called back.
reason: Reason = .selected,
/// The entry with the focus, which may be in a day that is not shown.
current: ?usize = null,
sizes: Sizes = .{},
/// Those in the days that are shown, in the order of days and times.
pieces: std.ArrayList(Piece) = .empty,
/// What these were made for. Null if there are other entries.
placed: ?struct { first: Date, days: u8, shortest: i32 } = null,
/// Is scrolled into view with the next layout.
wanted: union(enum) { nothing, time: i32, entry: usize } = .nothing,
push: Push = .nothing,
/// Where the mouse button went down, and for an entry how far that was from its start.
pushed_at: i64 = 0,
/// Where the entry that is moved or added would be.
offered: ?Span = null,
/// If there is a timeout for scrolling.
scrolls: bool = false,
renaming: ?usize = null,
/// Made for the first one.
editor: ?*Input = null,
/// Long names get more room than their entries have.
editor_width: i32 = 0,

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
    p.group.deinit();
    p.pieces.deinit(app.gpa);
    app.gpa.destroy(p);
}

// Entries

/// The source has to stay valid as long as it is used.
pub fn setSource(p: *Planner, source: ?Source) void {
    p.closeEditor();
    p.source = source;
    p.current = null;
    p.entriesChanged();
}

/// Call this when there are other entries than before, or if they are at other times. If the current one has another number
/// now set "current", too.
pub fn entriesChanged(p: *Planner) void {
    if (p.push.isMoving()) p.stopMoving();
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

/// Does not call back.
pub fn setCurrent(p: *Planner, entry: ?usize) void {
    if (p.current == entry) return;
    p.current = entry;
    p.group.widget.redraw();
}

/// This may call back, so do nothing after it.
fn select(p: *Planner, entry: ?usize) void {
    if (p.current == entry) return;
    p.setCurrent(entry);
    p.tell(.selected);
}

/// The same.
fn tell(p: *Planner, reason: Reason) void {
    const w = &p.group.widget;
    p.reason = reason;
    if (w.when.changed or w.when.release or reason == .activated) w.doCallback();
}

/// The same.
fn add(p: *Planner, span: Span) Error!void {
    const s = p.source orelse return;
    const call = s.vtable.add orelse return;
    const start = Moment.fromNumber(span.start) orelse return;
    const end = Moment.fromNumber(span.end) orelse return;
    const i = try call(s.context, start, end);
    p.entriesChanged();
    p.current = i orelse return;
    p.show(i.?);
    _ = try p.startRename(i.?);
    p.tell(.added);
}

/// The same.
fn changeTo(p: *Planner, entry: usize, span: Span) Error!void {
    const s = p.source orelse return;
    const call = s.vtable.change orelse return;
    const start = Moment.fromNumber(span.start) orelse return;
    const end = Moment.fromNumber(span.end) orelse return;
    const i = try call(s.context, entry, start, end);
    p.entriesChanged();
    p.current = i orelse return;
    p.show(i.?);
    p.tell(.changed);
}

/// The same.
fn remove(p: *Planner, entry: usize) Error!void {
    const s = p.source orelse return;
    const call = s.vtable.remove orelse return;
    const e = try p.entryAt(entry) orelse return;
    if (e.read_only or !try call(s.context, entry)) return;
    p.current = null;
    p.entriesChanged();
    p.tell(.removed);
}

// Days

/// Shows this day, if it is not shown yet. With seven days it is the week that it is in, see Calendar.first_day.
pub fn showDay(p: *Planner, day: Date) void {
    const n = day.number() - p.first.number();
    if (0 <= n and n < p.days and p.days != 7) return;
    const back = if (p.days == 7) @mod(@as(i32, @backingInt(day.weekday())) - @backingInt(Calendar.first_day), 7) else 0;
    p.setFirst(day.addDays(-back) orelse day);
}

/// So many times as many days as are shown. Backwards if it is less than 0.
pub fn turn(p: *Planner, pages: i32) void {
    p.setFirst(p.first.addDays(pages *| p.days) orelse return);
}

fn setFirst(p: *Planner, day: Date) void {
    var d = day;
    // At the end of time.
    while (d.addDays(@as(i32, p.days) - 1) == null) d = d.addDays(-1) orelse break;
    if (d.eql(p.first)) return;
    p.first = d;
    p.entriesChanged();
}

pub fn shownDays(p: *const Planner) Date.Period {
    return .init(p.first, p.first.addDays(@as(i32, @max(1, p.days)) - 1) orelse p.first);
}

/// Scrolls such that this is the first time, as far as possible.
pub fn showTime(p: *Planner, time: Time) void {
    p.wanted = .{ .time = time.number() };
    p.group.widget.relayout();
}

/// Turns to the day where an entry begins, and scrolls no more than needed to show it.
pub fn show(p: *Planner, entry: usize) void {
    const found = p.entryAt(entry) catch |err| return app.fail(err);
    const e = found orelse return;
    p.showDay(e.start.date);
    p.wanted = .{ .entry = entry };
    p.group.widget.relayout();
}

// Places

fn columnCount(p: *const Planner) i32 {
    return @max(1, p.days);
}

/// Puts what is in the days that are shown beside each other.
fn place(p: *Planner) Error!void {
    // Else there would be no room for its name.
    const shortest = @min(Time.day, @divTrunc((p.sizes.line + 2) * hour + p.sizes.hour - 1, p.sizes.hour));
    if (p.placed) |v| if (v.first.eql(p.first) and v.days == p.days and v.shortest == shortest) return;
    p.pieces.clearRetainingCapacity();
    const n = p.count();
    if (p.current) |i| if (n <= i) {
        p.current = null;
    };
    for (0..n) |i| {
        const e = try p.entryAt(i) orelse break;
        try p.addPieces(&p.pieces, i, .of(e), shortest);
    }
    std.mem.sort(Piece, p.pieces.items, {}, Piece.before);
    try findLanes(p.pieces.items);
    p.placed = .{ .first = p.first, .days = p.days, .shortest = shortest };
}

fn addPieces(p: *const Planner, list: *std.ArrayList(Piece), i: usize, span: Span, shortest: i32) Error!void {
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
            .column = column,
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

/// All of a day that can be seen.
pub fn columnRect(p: *const Planner, column: i32) Rectangle {
    const view = p.area.view;
    const side = @min(p.sizes.side, view.w);
    const room = view.w - side;
    const n = p.columnCount();
    const left = @divTrunc(column * room, n);
    return Widget.placedIn(.init(view.x + side + left, view.y, @divTrunc((column + 1) * room, n) - left, view.h), view);
}

/// Where a part of an entry is in the widget now.
fn rectOf(p: *const Planner, piece: Piece) Rectangle {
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
    for (p.pieces.items) |piece| if (piece.entry == entry) return p.rectOf(piece);
    return null;
}

fn pieceAt(p: *const Planner, x: i32, y: i32) ?Piece {
    if (!p.area.view.contains(x, y)) return null;
    for (p.pieces.items) |piece| if (p.rectOf(piece).contains(x, y)) return piece;
    return null;
}

/// The entry at a place of the widget.
pub fn entryAtPlace(p: *const Planner, x: i32, y: i32) ?usize {
    return if (p.pieceAt(x, y)) |piece| piece.entry else null;
}

/// The nearest one that is shown. In seconds.
fn timeAtMouse(p: *const Planner) i64 {
    const view = p.area.view;
    const n = p.columnCount();
    const room = @max(1, view.w - p.sizes.side);
    const x = if (app.right_to_left) view.right() - 1 - app.current.x else app.current.x - view.x;
    const across = std.math.clamp(x - p.sizes.side, 0, room - 1);
    const column = @divTrunc((across + 1) * n - 1, room);
    const y = std.math.clamp(app.current.y, view.y, @max(view.y, view.bottom())) - view.y + p.area.y;
    const time = @min(Time.day, @divTrunc(@as(i64, y) * hour, p.sizes.hour));
    return (@as(i64, p.first.number()) + column) * Time.day + time;
}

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
    return .{
        .line = line,
        .pad = pad,
        .header = line + 2 * pad,
        .side = @as(i32, @intFromFloat(@ceil(widest))) + 2 * pad,
        .hour = @max(1, p.hour_height orelse 3 * line),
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
    return .{
        .w = s.side + p.columnCount() * column + Scrollbar.thickness + 1000 - inside.w,
        .h = s.header + @as(i32, p.wanted_hours) * s.hour + 1000 - inside.h,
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
    var inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    inside.setTop(inside.y + @min(p.sizes.header, @max(0, inside.h)));
    const size: Widget.Size = .{ .w = 0, .h = p.pixelsOf(Time.day) + 1 };
    a.setLine(@max(8, @divTrunc(p.sizes.hour, 2)));
    a.arrange(inside, size);
    if (!a.view.isEmpty()) {
        const old = a.y;
        switch (p.wanted) {
            .nothing => {},
            .time => |t| a.y = p.pixelsOf(t),
            .entry => |i| for (p.pieces.items) |piece| if (piece.entry == i) {
                const top = p.pixelsOf(piece.top);
                a.y = @min(@max(a.y, p.pixelsOf(piece.bottom) - a.view.h), top);
                break;
            },
        }
        p.wanted = .nothing;
        if (a.y != old) a.arrange(inside, size);
    }
    w.redraw();
    p.placeEditor();
    try p.group.layoutChildren();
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
    const i = try p.makeEditor();
    try i.setText(e.name);
    // With some room for typing.
    p.editor_width = (try i.widget.measure()).h + @as(i32, @intFromFloat(@ceil(try app.fonts.width(i.widget.style.get(.text_font), i.widget.style.get(.text_size), i.text()))));
    p.show(entry);
    p.setCurrent(entry);
    try p.layoutNow();
    p.renaming = entry;
    p.placeEditor();
    if (p.renaming == null) return false;
    i.widget.show();
    if (i.widget.takeFocus()) app.setPendingCallback(&i.widget);
    // After that, as a key has moved the focus there, which selects all of it.
    i.select(i.text().len, 0);
    return true;
}

/// Closes the field, after giving a changed name to the source if it is to be kept. False if the source did not take it; then
/// the field stays open. True if nothing was being renamed.
pub fn stopRename(p: *Planner, keep: bool) Error!bool {
    const entry = p.renaming orelse return true;
    const i = p.editor.?;
    if (keep and i.widget.flags.changed) if (p.source) |s| if (s.vtable.rename) |rename| {
        _ = app.cancelPendingCallback(&i.widget);
        const text = try app.gpa.dupe(u8, i.text());
        defer app.gpa.free(text);
        if (!try rename(s.context, entry, text)) {
            if (p.renaming == null) return true;
            i.select(i.text().len, 0);
            if (i.widget.isFocused()) app.setPendingCallback(&i.widget);
            return false;
        }
        p.entriesChanged();
    };
    p.closeEditor();
    return true;
}

/// The user does something else. What the source does not take is lost.
fn leaveEditor(p: *Planner) Error!void {
    if (!try p.stopRename(true)) p.closeEditor();
}

fn closeEditor(p: *Planner) void {
    if (p.renaming == null) return;
    p.renaming = null;
    const w = &p.editor.?.widget;
    _ = app.cancelPendingCallback(w);
    if (app.focus() == w) app.setFocus(&p.group.widget);
    w.hide();
    p.group.widget.redraw();
}

fn makeEditor(p: *Planner) Error!*Input {
    if (p.editor) |i| return i;
    const i: *Input = try .create(&p.group, .{}, "");
    i.widget.vtable = &editor_vtable;
    i.widget.style = &editor_style;
    i.widget.flags.tab_to_focus = false;
    i.widget.when = .{ .release = true };
    i.widget.setCallback(editorLeft, p);
    i.widget.flags.invisible = true;
    p.editor = i;
    return i;
}

/// The focus has gone somewhere else.
fn editorLeft(_: *Widget, data: ?*anyopaque) void {
    const p: *Planner = @ptrCast(@alignCast(data.?));
    // The user has gone to another program, and may come back.
    if (app.focus() == null) return;
    p.leaveEditor() catch |err| app.fail(err);
}

const editor_vtable: Widget.VTable = v: {
    var v = Input.vtable;
    v.handle = handleEditor;
    break :v v;
};

fn handleEditor(w: *Widget, e: Event) bool {
    if (e == .key) if (from(&w.parent.?.widget).handleEditorKey() catch |err| {
        app.fail(err);
        return true;
    }) return true;
    const used = Input.vtable.handle(w, e);
    // Or else the arrows would go on to the next widget.
    return used or (e == .key and switch (app.current.key) {
        .up, .down, .left, .right, .home, .end, .page_up, .page_down => true,
        else => false,
    });
}

/// The keys that end it.
fn handleEditorKey(p: *Planner) Error!bool {
    const m = app.current.modifiers;
    if (p.renaming == null or m.ctrl or m.alt or m.meta) return false;
    switch (app.current.key) {
        .escape => p.closeEditor(),
        .enter, .keypad_enter => _ = try p.stopRename(true),
        else => return false,
    }
    return true;
}

/// Over the first line of the entry, and in the view if there is room for it.
fn placeEditor(p: *Planner) void {
    const entry = p.renaming orelse return;
    const plate = p.entryRect(entry) orelse return p.closeEditor();
    const w = &p.editor.?.widget;
    const view = p.area.view;
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const wide = @min(@max(plate.w, p.editor_width), @max(1, view.w - p.sizes.side));
    const x = if (app.right_to_left) @max(view.x, plate.right() - wide) else @min(plate.x, view.right() - wide);
    const r: Rectangle = .init(x, plate.y, wide, p.sizes.line + 1000 - inside.h);
    if (r.eql(w.rect)) return;
    w.rect = r;
    w.layout_damage.contents = true;
}

fn editorAtMouse(p: *const Planner) ?*Widget {
    if (p.renaming == null or !Widget.eventInside(p.area.view)) return null;
    const w = &p.editor.?.widget;
    return if (Widget.eventInside(w.rect)) w else null;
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
            if (e == .focus and p.renaming != null) if (p.editor.?.widget.takeFocus()) app.setPendingCallback(&p.editor.?.widget);
            return true;
        },
        .dnd_drag => return if (p.editorAtMouse()) |i| i.send(e) else Widget.handleDefault(w, e),
        .focus_change => return true,
        .enter, .move => {
            if (p.editorAtMouse()) |i| if (i.send(e)) return true;
            if (a.send(e)) return true;
            _ = Widget.handleDefault(w, e);
            try p.layoutNow();
            p.pointAt(if (try p.edgeAtMouse() != null) .ns else null);
            try p.showTooltip();
            return true;
        },
        .leave => {
            p.pointAt(null);
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (p.editorAtMouse()) |i| return i.send(e);
            if (!Widget.eventInside(a.view)) return a.send(e);
            // This may change the entries.
            try p.leaveEditor();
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
            a.scrollBy(0, @floatFromInt(a.edgeAtMouse() * @divTrunc(p.sizes.hour, 4)));
            try p.layoutNow();
            try p.moveOn();
            return true;
        },
        .key => return p.handleKey(),
        .show, .hide, .activate, .deactivate => {
            if (e == .hide or e == .deactivate) {
                if (p.push.isMoving()) p.stopMoving();
                try p.leaveEditor();
            }
            return Group.handleWidget(w, e);
        },
        else => return Widget.handleDefault(w, e),
    }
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

/// If the mouse is at an end of an entry that can be moved.
fn edgeAtMouse(p: *const Planner) Error!?enum { start, end } {
    const piece = p.pieceAt(app.current.x, app.current.y) orelse return null;
    const r = p.rectOf(piece);
    // The larger part of it stays for moving it.
    const near = @min(p.group.widget.scaled(5), @divTrunc(r.h, 4));
    const y = app.current.y;
    const at_start = piece.starts and y < r.y + near;
    const at_end = piece.ends and r.bottom() - near <= y;
    if (!(at_start or at_end) or !try p.canChange(piece.entry)) return null;
    return if (at_end) .end else .start;
}

/// This may call back, so do nothing after it.
fn pushed(p: *Planner) Error!void {
    p.push = .nothing;
    p.pushed_at = p.timeAtMouse();
    const piece = p.pieceAt(app.current.x, app.current.y) orelse {
        if (p.isOverHours()) return;
        p.push = .empty;
        // Only the second click where there is nothing is a double click.
        if (p.current != null) app.current.clicks = 0;
        return p.select(null);
    };
    if (p.current != piece.entry) app.current.clicks = 0;
    p.push = .hold;
    if (try p.edgeAtMouse()) |edge| p.push = if (edge == .start) .hold_start else .hold_end;
    const e = try p.entryAt(piece.entry) orelse return;
    p.pushed_at -= e.start.number();
    p.select(piece.entry);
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
            if (s.vtable.add == null) return;
        } else if (!try p.canChange(p.current orelse return)) return;
        p.push = to;
        Tooltip.exit();
        p.pointAt(if (to == .move) .move else .ns);
    }
    try p.moveOn();
}

/// The mouse is elsewhere while something is moved, or the planner has scrolled.
fn moveOn(p: *Planner) Error!void {
    const w = &p.group.widget;
    try p.layoutNow();
    // That may have found out that there are other entries.
    if (!p.push.isMoving()) return;
    const at = p.timeAtMouse();
    const step = p.stepSeconds();
    const to: Span = if (p.push == .new) new: {
        const start = @divFloor(p.pushed_at, step) * step;
        break :new if (at < start)
            .{ .start = @divFloor(at, step) * step, .end = start + step }
        else
            .{ .start = start, .end = @max(start + step, -@divFloor(-at, step) * step) };
    } else moved: {
        const old: Span = .of(try p.entryAt(p.current orelse return p.stopMoving()) orelse return p.stopMoving());
        const near = @divFloor(at + @divTrunc(step, 2), step) * step;
        break :moved switch (p.push) {
            .start => .{ .start = @min(near, old.end - step), .end = old.end },
            .end => .{ .start = old.start, .end = @max(near, old.start + step) },
            else => {
                const start = @divFloor(at - p.pushed_at + @divTrunc(step, 2), step) * step;
                break :moved .{ .start = start, .end = start + old.end - old.start };
            },
        };
    };
    if (!std.meta.eql(p.offered, @as(?Span, to))) {
        p.offered = to;
        w.redraw();
    }
    if (p.scrolls or p.area.edgeAtMouse() == 0) return;
    try w.addTimeout(0.05);
    p.scrolls = true;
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
        const old: Span = .of(try p.entryAt(i) orelse return);
        if (std.meta.eql(old, to)) return;
        return p.changeTo(i, to);
    }
    if (was == .nothing or !app.current.is_click or app.current.clicks == 0) return;
    // Else a third click would be another double click.
    app.current.is_click = false;
    if (was != .empty) return if (p.current != null) p.tell(.activated);
    const step = p.stepSeconds();
    const start = @divFloor(p.pushed_at, step) * step;
    return p.add(.{ .start = start, .end = start + p.usualSeconds() });
}

fn usualSeconds(p: *const Planner) i64 {
    return @as(i64, @max(1, p.usual_length)) * 60;
}

fn showTooltip(p: *Planner) Error!void {
    const w = &p.group.widget;
    if (p.pieceAt(app.current.x, app.current.y)) |piece| if (try p.entryAt(piece.entry)) |e| {
        const area = p.rectOf(piece).intersect(p.area.view);
        if (0 < e.tooltip.len) return Tooltip.enter(w, area, e.tooltip);
        var buffer: [30]u8 = undefined;
        const text = try std.fmt.allocPrint(app.gpa, "{s}\n{s}", .{ e.name, timesText(&buffer, .of(e)) });
        defer app.gpa.free(text);
        return Tooltip.enter(w, area, std.mem.trimStart(u8, text, "\n"));
    };
    Tooltip.enter(w, .{}, "");
}

/// As in "09:30 - 10:30".
fn timesText(buffer: *[30]u8, span: Span) []const u8 {
    var one: [11]u8 = undefined;
    var other: [11]u8 = undefined;
    const start = Moment.fromNumber(span.start) orelse return "";
    const end = Moment.fromNumber(span.end) orelse return "";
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
        const step = p.stepSeconds();
        const by: i64 = switch (reading) {
            .up => -step,
            .down => step,
            .left => -Time.day,
            .right => Time.day,
            else => return false,
        };
        const i = p.current orelse return false;
        if (!try p.canChange(i)) return false;
        var to: Span = .of((try p.entryAt(i)).?);
        if (m.shift) to.end = @max(to.end + by, to.start + step) else {
            to.start += by;
            to.end += by;
        }
        try p.changeTo(i, to);
        return true;
    }
    switch (key) {
        .enter, .keypad_enter => {
            if (!w.when.enter_key or p.current == null) return false;
            p.tell(.activated);
            return true;
        },
        .f2 => return if (p.current) |i| p.startRename(i) else false,
        .delete => {
            try p.remove(p.current orelse return false);
            return true;
        },
        .insert => {
            const s = p.source orelse return false;
            if (s.vtable.add == null) return false;
            const current = if (p.current) |i| try p.entryAt(i) else null;
            // Behind the current one, or where the work begins.
            const start = if (current) |e| Span.of(e).end else (Moment{ .date = p.first, .time = p.work_start }).number();
            try p.add(.{ .start = start, .end = start + p.usualSeconds() });
            return true;
        },
        .page_up, .page_down => {
            const old = p.first;
            p.turn(if (key == .page_up) -1 else 1);
            if (!old.eql(p.first)) p.tell(.turned);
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
    p.show(to);
    p.select(to);
    return true;
}

/// Of those that are shown. Null if there is none in this direction.
fn nextOne(p: *const Planner, key: @TypeOf(app.current.key)) ?usize {
    const all = p.pieces.items;
    if (all.len == 0) return null;
    const last = all.len - 1;
    const here = for (all, 0..) |piece, i| {
        if (p.current == piece.entry) break i;
    } else null;
    const at = here orelse return switch (key) {
        .left, .right, .up, .down, .home => all[0].entry,
        .end => all[last].entry,
        else => null,
    };
    switch (key) {
        .home => return all[0].entry,
        .end => return all[last].entry,
        .up => {
            var i = at;
            while (0 < i) {
                i -= 1;
                if (all[i].entry != all[at].entry) return all[i].entry;
            }
            return null;
        },
        .down => {
            for (all[at..]) |piece| if (piece.entry != all[at].entry) return piece.entry;
            return null;
        },
        .left, .right => {
            // In the next day that has some, the one that begins at the nearest time.
            const back = key == .left;
            var best: ?Piece = null;
            for (all) |piece| {
                if (piece.entry == all[at].entry or (if (back) all[at].column <= piece.column else piece.column <= all[at].column)) continue;
                const b = best orelse {
                    best = piece;
                    continue;
                };
                const nearer = if (back) b.column < piece.column else piece.column < b.column;
                if (nearer or (piece.column == b.column and @abs(piece.top - all[at].top) < @abs(b.top - all[at].top))) best = piece;
            }
            return if (best) |b| b.entry else null;
        },
        else => return null,
    }
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Error!void {
    const p = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        const moment = p.now orelse Moment.now();
        try p.drawHeader(c, moment);
        try c.pushClip(p.area.view);
        defer c.popClip();
        try p.drawDays(c, moment);
    }
    if (p.editor) |i| {
        try c.pushClip(p.area.view);
        defer c.popClip();
        if (own) i.widget.damage = .{ .all = true, .expose = true };
        if (i.widget.damage.any()) try Group.drawChild(&i.widget, c);
    }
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
    while (column < p.columnCount()) : (column += 1) {
        const day = p.first.addDays(column) orelse break;
        const r = p.columnRect(column);
        var buffer: [100]u8 = undefined;
        const is_today = day.eql(moment.date);
        c.color = if (is_today or !w.reallyActive()) ink else ink.lerp(button, 0.35);
        c.font = if (is_today) font.bold() else font;
        const place_: Rectangle = .init(r.x + 1, inside.y, r.w - 1, h);
        try c.pushClip(place_);
        defer c.popClip();
        try label_text.drawText(c, headerText(&buffer, day), place_, .{ .raw_label = true });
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

    const moving: ?usize = if (p.offered != null and p.push != .new) p.current else null;
    for (p.pieces.items) |piece| {
        const r = p.rectOf(piece);
        if (r.intersect(view).isEmpty() or !c.isVisible(r)) continue;
        const e = try p.entryAt(piece.entry) orelse continue;
        try p.drawPiece(c, piece, e, null, moving == piece.entry);
    }
    try p.drawNow(c, moment);
    const span = p.offered orelse return;
    var some: std.ArrayList(Piece) = .empty;
    defer some.deinit(app.gpa);
    try p.addPieces(&some, 0, span, (p.placed orelse return).shortest);
    const e: Entry = (if (moving) |i| try p.entryAt(i) else null) orelse .{ .start = moment, .end = moment };
    for (some.items) |piece| try p.drawPiece(c, piece, e, span, false);
}

/// With other times while it is moved. It is faint where it was before that.
fn drawPiece(p: *Planner, c: *Canvas, piece: Piece, e: Entry, span: ?Span, is_faint: bool) Error!void {
    const w = &p.group.widget;
    const r = p.rectOf(piece);
    const pad = p.sizes.pad;
    const back = w.style.get(.color);
    const selection = w.style.get(.selection_color);
    const chosen = !is_faint and (span != null or p.current == piece.entry);
    const own = e.color orelse selection.lerp(back, 0.4);
    var face = if (chosen) selection else own.lerp(back, 0.6);
    if (is_faint or !w.reallyActive()) face = face.lerp(back, 0.6);
    c.color = face;
    c.fillRect(r);
    // Its own color is still seen while it is chosen.
    c.color = if (is_faint) own.lerp(back, 0.6) else own;
    const stripe = Widget.placedIn(.init(r.x, r.y, @min(r.w, pad), r.h), r);
    c.fillRect(stripe);
    c.background = face;
    const ink = if (chosen) w.style.get(.selection_text_color).contrast(face) else w.style.get(.text_color).contrast(face);
    c.color = if (is_faint or !w.reallyActive()) ink.lerp(face, 0.5) else ink;
    // As much as there is room for, without halves of lines.
    // If it begins above what is seen the text is where the rest of it begins.
    const top = @max(r.y, @min(p.area.view.y, r.bottom() - 2 - p.sizes.line));
    const lines = @max(1, @divTrunc(r.bottom() - top - 2, p.sizes.line));
    var text = Widget.placedIn(.init(r.x + 2 * pad, top + 1, r.w - 2 * pad - 1, lines * p.sizes.line), r);
    if (0 < text.w) {
        try c.pushClip(text);
        defer c.popClip();
        const sides: @TypeOf(w.flags) = .{ .raw_label = true, .align_top = true, .align_left = !app.right_to_left, .align_right = app.right_to_left };
        if (span) |s| {
            var buffer: [30]u8 = undefined;
            try label_text.drawText(c, timesText(&buffer, s), text, sides.with(.{ .align_wrap = true }));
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
fn drawWords(p: *const Planner, c: *Canvas, name: []const u8, r: Rectangle, sides: @import("flags.zig").Flags) Error!i32 {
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
