// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! For choosing on which days something happens again, see Repeat.zig: every so many days, weeks, months or years, on which
//! days of the week, and until when. It shows the first dates of that.

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const layouts = flitz.layout;
const boxes = flitz.boxes;
const Button = flitz.Button;
const Calendar = flitz.Calendar;
const Date = flitz.Date;
const DateInput = flitz.DateInput;
const Group = flitz.Group;
const Menu = flitz.Menu;
const Repeat = @import("Repeat.zig");
const Style = flitz.Style;
const ValueInput = flitz.ValueInput;
const Widget = flitz.Widget;
const Rectangle = flitz.Rectangle;
const RepeatInput = @This();

const Error = Widget.Error;

/// Change these for another language, before the first one is created. The names of the months, and the short ones of the days,
/// are those of the Calendar.
pub const Texts = struct {
    repeat: []const u8 = "&Repeat every",
    /// If it is only one, and if there are more.
    one: [4][]const u8 = .{ "day", "week", "month", "year" },
    several: [4][]const u8 = .{ "days", "weeks", "months", "years" },
    until: []const u8 = "&Until",
    at_most: []const u8 = "At &most",
    times: []const u8 = "times",
    /// Such as "On day 23", "On the fourth Wednesday", "On the last day" and "On day 23 of December".
    on_day: []const u8 = "On day",
    on_the: []const u8 = "On the",
    of: []const u8 = "of",
    on_last_day: []const u8 = "On the last day",
    ordinals: [5][]const u8 = .{ "first", "second", "third", "fourth", "last" },
    weekdays: [7][]const u8 = .{ "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday" },
    /// In front of the dates, and if there are none.
    dates: []const u8 = "On",
    never: []const u8 = "Never",
};
pub var texts: Texts = .{};

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

/// Of the buttons for the days of the week. With a selection color it is easier to see which ones are chosen.
pub var day_style: Style = .{ .parent = &Button.default_style, .selection_color = .windows_blue };

/// How many dates it shows.
const shown_dates = 3;
/// For an end that was just turned on.
const usual_times = 10;

group: Group,
/// The day on which it happens first, see setFirst().
first: Date,
/// What the controls show, also while it does not repeat.
repeat: Repeat = usual,
/// What the program was told last.
told: ?Repeat = null,
told_complete: bool = true,

on: *Button,
interval: *ValueInput,
every: *Menu,
/// From Monday on, wherever they are.
days: [7]*Button,
/// On which day of a month.
by: *Menu,
has_until: *Button,
until: *DateInput,
has_times: *Button,
times: *ValueInput,
times_text: *Widget,
dates: *Widget,

const usual: Repeat = .{ .every = .week };

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = Group.handleWidget,
    .measure = Group.measureWidget,
    .layout = Group.layoutWidget,
    .destroy = destroy,
};

/// The label goes above it. It calls back when value() is another one, also when it becomes null, and when isComplete() is; with
/// when.release only when the user is done with it. It is as high as what it shows, so it should be in a layout.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*RepeatInput {
    const r = try app.gpa.create(RepeatInput);
    r.* = .{
        .group = .init(&vtable, rect, label),
        .first = .today(),
        .on = undefined,
        .interval = undefined,
        .every = undefined,
        .days = undefined,
        .by = undefined,
        .has_until = undefined,
        .until = undefined,
        .has_times = undefined,
        .times = undefined,
        .times_text = undefined,
        .dates = undefined,
    };
    const g = &r.group;
    const w = &g.widget;
    w.style = &default_style;
    w.flags.align_top = true;
    w.flags.align_left = true;
    w.when = .{ .changed = true };
    errdefer w.destroy();
    r.on = try .createCheck(g, .{}, texts.repeat);
    r.interval = try .create(g, .{}, "");
    r.interval.input.columns = 3;
    try r.interval.setRange(1, std.math.maxInt(u16), 1);
    r.every = try .create(.choice, g, .{}, "");
    for (texts.several) |name| _ = try r.every.add(name, null, null);
    var cells: [7]layouts.Cell = undefined;
    for (&cells, 0..) |*cell, i| {
        const at = (i + @backingInt(Calendar.first_day)) % 7;
        const b: *Button = try .create(g, .{}, Calendar.day_names[at]);
        b.widget.type = .toggle;
        b.widget.style = &day_style;
        b.widget.flags.raw_label = true;
        b.widget.tooltip = texts.weekdays[at];
        r.days[at] = b;
        cell.* = layouts.grow(b);
    }
    r.by = try .create(.choice, g, .{}, "");
    for ([_][]const u8{ "1", "2", "3", "4" }) |name| _ = try r.by.add(name, null, null);
    r.has_until = try .createCheck(g, .{}, texts.until);
    r.until = try .create(g, .{}, "");
    r.has_times = try .createCheck(g, .{}, texts.at_most);
    r.times = try .create(g, .{}, "");
    r.times.input.columns = 4;
    try r.times.setRange(1, std.math.maxInt(u32), 1);
    r.times_text = try .createLabel(g, texts.times);
    r.dates = try .createLabel(g, "");
    r.dates.flags.raw_label = true;
    for ([_]*Widget{
        &r.on.widget,        &r.interval.group.widget, &r.every.group.widget, &r.by.group.widget, &r.has_until.widget, &r.until.group.widget,
        &r.has_times.widget, &r.times.group.widget,
    }) |c| c.setCallback(changed, r);
    for (r.days) |d| d.widget.setCallback(changed, r);
    try g.setLayout(layouts.column(&.{
        layouts.fixed(layouts.row(&.{ layouts.fixed(r.on), layouts.fixed(r.interval), layouts.grow(r.every) })),
        layouts.fixed(layouts.row(&cells)),
        layouts.fixed(r.by),
        layouts.fixed(layouts.row(&.{ layouts.fixed(r.has_until), layouts.grow(r.until) })),
        layouts.fixed(layouts.row(&.{ layouts.fixed(r.has_times), layouts.fixed(r.times), layouts.grow(r.times_text) })),
        layouts.fixed(r.dates),
    }), .{ .border = 0 });
    try r.setValue(null);
    try parent.add(w);
    return r;
}

fn from(w: *Widget) *RepeatInput {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const r = from(w);
    r.group.deinit();
    app.gpa.destroy(r);
}

/// Null if it happens only once. All that the user has not changed is as setValue() got it, also the days in "except", which
/// have to stay valid as long as they are in here.
pub fn value(r: *const RepeatInput) ?Repeat {
    return if (r.on.value()) r.repeat else null;
}

/// False while the last day is turned on but is no date, or one before the first day. Then value() has the one before.
pub fn isComplete(r: *const RepeatInput) bool {
    return !r.on.value() or !r.has_until.value() or r.until.value() != null;
}

/// Does not call back. If it repeats like this already nothing changes, so the callback may set what it got while the user
/// is still typing a date.
pub fn setValue(r: *RepeatInput, to: ?Repeat) Error!void {
    _ = app.cancelPendingCallback(&r.group.widget);
    if (to != null and std.meta.eql(to, r.value())) {
        r.told = to;
        r.told_complete = r.isComplete();
        return;
    }
    // Nothing of the one that was here before.
    r.repeat = to orelse usual;
    _ = r.on.widget.setState(to != null);
    try r.interval.setValue(@floatFromInt(@max(1, r.repeat.interval)));
    _ = r.has_until.widget.setState(r.repeat.until != null);
    _ = r.has_times.widget.setState(r.repeat.times != null);
    r.until.limits.minimum = r.first;
    try r.until.setValue(r.repeat.until);
    try r.times.setValue(@floatFromInt(@max(1, r.repeat.times orelse usual_times)));
    r.told = r.value();
    r.told_complete = r.isComplete();
    try r.refresh();
}

/// The day on which it happens first, as the days of the week and of the month depend on it. It is today until this is
/// called. Does not call back, and does not change value().
pub fn setFirst(r: *RepeatInput, first: Date) Error!void {
    if (first.eql(r.first)) return;
    r.first = first;
    r.until.limits.minimum = first;
    try r.refresh();
}

/// How large a widget around this one has to be such as its window, for all that the user can choose here, also if nothing repeats now
/// or this is hidden. A window that has this size before it opens does not grow later. Changes nothing.
pub fn measureIn(r: *RepeatInput, around: *const Widget) Error!Widget.Size {
    const w = &r.group.widget;
    const old = .{ .first = r.first, .every = r.repeat.every, .on = r.on.value(), .visible = w.visible() };
    var most: Widget.Size = .{ .w = 0, .h = 0 };
    {
        defer {
            r.first = old.first;
            r.repeat.every = old.every;
            _ = r.on.widget.setState(old.on);
            setVisible(w, old.visible);
        }
        // The text for a day in a year is one of the longest then.
        r.first = .{ .year = 2026, .month = 9, .day = 23 };
        _ = r.on.widget.setState(true);
        setVisible(w, true);
        for (std.enums.values(@TypeOf(r.repeat.every))) |every| {
            r.repeat.every = every;
            try r.refresh();
            const size = try around.measure();
            most = .{ .w = @max(most.w, size.w), .h = @max(most.h, size.h) };
        }
    }
    try r.refresh();
    return most;
}

fn weekdays(r: *const RepeatInput) Repeat.Weekdays {
    return if (r.repeat.weekdays.count() == 0) .initMany(&.{r.first.weekday()}) else r.repeat.weekdays;
}

/// All that follows from the others. Leaves the fields alone, as the user may be typing there.
fn refresh(r: *RepeatInput) Error!void {
    const on = r.on.value();
    const every = r.repeat.every;
    const is_monthly = every == .month or every == .year;
    for ([_]*Widget{ &r.interval.group.widget, &r.every.group.widget }) |w| if (on) w.activate() else w.deactivate();
    for ([_]*Widget{ &r.has_until.widget, &r.until.group.widget, &r.has_times.widget, &r.times.group.widget, r.times_text, r.dates }) |w| setVisible(w, on);
    setVisible(&r.by.group.widget, on and is_monthly);
    for (r.days, 0..) |b, i| {
        setVisible(&b.widget, on and every == .week);
        _ = b.widget.setState(r.weekdays().contains(@fromBackingInt(@as(u3, @intCast(i)))));
    }
    if (r.has_until.value()) r.until.group.widget.activate() else r.until.group.widget.deactivate();
    if (r.has_times.value()) r.times.group.widget.activate() else r.times.group.widget.deactivate();

    const names = if (r.repeat.interval <= 1) &texts.one else &texts.several;
    for (r.every.group.children.items, names) |item, name| if (!std.mem.eql(u8, item.label, name)) {
        item.setLabel(name);
        r.every.widget().relayout();
    };
    r.every.setValue(@backingInt(every));
    const by: By = if (r.repeat.by_weekday) (if (r.repeat.last) .last_weekday else .weekday) else if (r.repeat.last) .last_day else .day;
    r.by.setValue(@backingInt(by));

    var out: std.Io.Writer.Allocating = .init(app.gpa);
    defer out.deinit();
    for (r.by.group.children.items, std.enums.values(By)) |item, one| {
        setVisible(item, one == by or r.offers(one, by));
        out.clearRetainingCapacity();
        r.writeDay(&out.writer, one) catch return error.OutOfMemory;
        if (std.mem.eql(u8, item.label, out.written())) continue;
        try item.copyLabel(out.written());
        r.by.widget().relayout();
    }
    out.clearRetainingCapacity();
    r.writeDates(&out.writer) catch return error.OutOfMemory;
    if (!std.mem.eql(u8, r.dates.label, out.written())) try r.dates.copyLabel(out.written());
}

fn setVisible(w: *Widget, on: bool) void {
    if (on) w.show() else w.hide();
}

/// On which day of a month, in the order of the menu.
const By = enum { day, weekday, last_weekday, last_day };

/// Only what fits to the first day. From the 29th on the day of the week is always the last one, so these two are the same.
fn offers(r: *const RepeatInput, one: By, chosen: By) bool {
    const d = r.first;
    const length = Date.daysIn(d.year, d.month);
    return switch (one) {
        .day => true,
        .weekday => d.day <= 28 or chosen != .last_weekday,
        .last_weekday => d.day <= 28 and length < d.day + 7,
        .last_day => d.day == length,
    };
}

/// As Repeat.next() counts them.
fn writeDay(r: *const RepeatInput, w: *std.Io.Writer, by: By) std.Io.Writer.Error!void {
    const d = r.first;
    switch (by) {
        .day => try w.print("{s} {d}", .{ texts.on_day, d.day }),
        .weekday, .last_weekday => {
            const nth = if (by == .last_weekday) 4 else (d.day - 1) / 7;
            try w.print("{s} {s} {s}", .{ texts.on_the, texts.ordinals[nth], texts.weekdays[@backingInt(d.weekday())] });
        },
        .last_day => try w.writeAll(texts.on_last_day),
    }
    if (r.repeat.every == .year) try w.print(" {s} {s}", .{ texts.of, Calendar.month_names[d.month - 1] });
}

fn writeDates(r: *const RepeatInput, w: *std.Io.Writer) std.Io.Writer.Error!void {
    var day = r.repeat.next(r.first, r.first) orelse return w.writeAll(texts.never);
    try w.print("{s} ", .{texts.dates});
    for (0..shown_dates) |i| {
        if (0 < i) try w.writeAll(", ");
        var buffer: [10]u8 = undefined;
        try w.writeAll(day.write(&buffer));
        const from_day = day.addDays(1) orelse return;
        day = r.repeat.next(r.first, from_day) orelse return;
    }
    try w.writeAll(", \u{2026}");
}

/// When it would end after some times.
fn usualEnd(r: *const RepeatInput) Date {
    var all = r.repeat;
    all.until = null;
    all.times = null;
    var day = r.first;
    for (0..usual_times) |i| {
        day = all.next(r.first, if (i == 0) day else day.addDays(1) orelse return day) orelse return day;
    }
    return day;
}

fn changed(w: *Widget, data: ?*anyopaque) void {
    const r: *RepeatInput = @ptrCast(@alignCast(data.?));
    r.take(w) catch |err| return app.fail(err);
    r.notify();
}

fn wholeOf(v: *const ValueInput, most: u32) u32 {
    return @min(most, @max(1, std.math.lossyCast(u32, v.number.value)));
}

/// Each control changes only its own part.
fn take(r: *RepeatInput, w: *Widget) Error!void {
    const to = &r.repeat;
    if (w == &r.interval.group.widget) {
        to.interval = @intCast(wholeOf(r.interval, std.math.maxInt(u16)));
    } else if (w == &r.every.group.widget) {
        to.every = @fromBackingInt(@as(u2, @intCast(r.every.value() orelse return)));
    } else if (w == &r.by.group.widget) {
        const by: By = @fromBackingInt(@as(u2, @intCast(r.by.value() orelse return)));
        to.by_weekday = by == .weekday or by == .last_weekday;
        to.last = by == .last_weekday or by == .last_day;
    } else if (w == &r.has_until.widget) {
        if (r.has_until.value() and r.until.value() == null) try r.until.setValue(r.usualEnd());
        to.until = if (r.has_until.value()) r.until.value() else null;
    } else if (w == &r.until.group.widget) {
        // Not while it is no date.
        if (r.until.value()) |d| to.until = d;
    } else if (w == &r.has_times.widget or w == &r.times.group.widget) {
        to.times = if (r.has_times.value()) wholeOf(r.times, std.math.maxInt(u32)) else null;
    } else for (r.days, 0..) |b, i| if (w == &b.widget) {
        var days = r.weekdays();
        days.toggle(@fromBackingInt(@as(u3, @intCast(i))));
        // One has to stay. Only that of the first day goes with it if that is moved.
        if (0 < days.count()) to.weekdays = if (days.eql(.initMany(&.{r.first.weekday()}))) .empty else days;
    };
    try r.refresh();
}

/// This may call back, so do nothing after it.
fn notify(r: *RepeatInput) void {
    const now = r.value();
    if (std.meta.eql(now, r.told) and r.isComplete() == r.told_complete) return;
    r.told = now;
    r.told_complete = r.isComplete();
    const w = &r.group.widget;
    w.tellChange();
}
