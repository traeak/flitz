// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! All about one appointment, to look at and to change: its name and place, when it is and in which time zone, how it repeats,
//! how long before somebody wants to know, its color, and a text. It has an event of a calendar file, see ics.zig, and what it does not show stays as it is.

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const boxes = flitz.boxes;
const dialog = flitz.dialog;
const ics = @import("ics.zig");
const layouts = flitz.layout;
const Button = flitz.Button;
const ColorInput = flitz.ColorInput;
const Date = flitz.Date;
const DateInput = flitz.DateInput;
const Group = flitz.Group;
const Input = flitz.Input;
const Menu = flitz.Menu;
const Moment = @import("Moment.zig");
const Reminders = @import("Reminders.zig");
const RepeatInput = @import("RepeatInput.zig");
const Style = flitz.Style;
const Time = flitz.Time;
const TimeInput = flitz.TimeInput;
const Widget = flitz.Widget;
const Window = flitz.Window;
const Zone = @import("Zone.zig");
const ZoneInput = @import("ZoneInput.zig");
const ZoneList = @import("ZoneList.zig");
const Rectangle = flitz.Rectangle;
const AppointmentForm = @This();

const Error = Widget.Error;

/// Change these for another language, before the first one is created. Those for the repeat are in RepeatInput.texts, and those for the
/// reminder in Reminders.texts.
pub const Texts = struct {
    name: []const u8 = "&Name",
    place: []const u8 = "&Place",
    start: []const u8 = "&From",
    end: []const u8 = "&To",
    all_day: []const u8 = "&All day",
    zone: []const u8 = "Time &zone",
    reminder: []const u8 = "R&emind me",
    color: []const u8 = "Co&lor",
    about: []const u8 = "Te&xt",
    /// For the button of ask().
    remove: []const u8 = "&Delete",
    /// What is wrong, in the order of Problem.
    problems: [6][]const u8 = .{
        "It is not clear when it begins",
        "It is not clear when it ends",
        "It ends before it begins",
        "This time zone is not known",
        "It is not clear until when it repeats",
        "This color is not known",
    },
    /// See ics.Event.repeats_more.
    repeats_more: []const u8 = "It also repeats in a way that cannot be shown here",
};
pub var texts: Texts = .{};

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

pub const Problem = enum { start, end, ends_first, zone, repeat, color };

group: Group,
/// What the user has not changed is as it was given. The texts are in the fields instead.
given: ics.Event = .{ .start = usual, .end = usual },

name: *Input,
place: *Input,
start_day: *DateInput,
start_time: *TimeInput,
all_day: *Button,
/// For whole days this is the last one.
end_day: *DateInput,
end_time: *TimeInput,
zone: *ZoneInput,
repeat: *RepeatInput,
/// The first one is for none, then come those of offered(), and at last the given ones if they are not among them.
reminder: *Menu,
/// Empty if it has none of its own.
color: *ColorInput,
about: *Input,
/// What is wrong, or else nothing.
note: *Widget,

/// What the last item of "reminder" stands for.
given_reminders: []const i32 = &.{},
/// Those that it had before the user turned whole days on or off.
other_reminders: ?[]const i32 = null,

const usual: Moment = .{ .date = .{ .year = 1970, .month = 1, .day = 1 } };
/// If whole days become an appointment with a time.
const usual_start: Time = .{ .hour = 9 };
const usual_end: Time = .{ .hour = 10 };

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = Group.handleWidget,
    .measure = Group.measureWidget,
    .layout = Group.layoutWidget,
    .destroy = destroy,
    .prefers_focus = true,
};

/// The label goes above it, and the list has to stay longer than the form. Until setEvent() it is about the next hour. It calls back
/// whenever the user has changed something, also if it is not complete; with when.release only when they are done with a
/// part of it. It is as high as what it shows, so it should be in a layout.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8, zones: *ZoneList) Error!*AppointmentForm {
    const f = try app.gpa.create(AppointmentForm);
    f.* = .{
        .group = .init(&vtable, rect, label),
        .name = undefined,
        .place = undefined,
        .start_day = undefined,
        .start_time = undefined,
        .all_day = undefined,
        .end_day = undefined,
        .end_time = undefined,
        .zone = undefined,
        .repeat = undefined,
        .reminder = undefined,
        .color = undefined,
        .about = undefined,
        .note = undefined,
    };
    const g = &f.group;
    const w = &g.widget;
    w.style = &default_style;
    w.flags.align_top = true;
    w.flags.align_left = true;
    w.when = .{ .changed = true };
    errdefer w.destroy();
    // The tab key goes through them in this order.
    f.name = try .create(g, .{}, texts.name);
    f.name.columns = 36;
    f.place = try .create(g, .{}, texts.place);
    f.start_day = try .create(g, .{}, texts.start);
    f.start_time = try .create(g, .{}, "");
    f.all_day = try .createCheck(g, .{}, texts.all_day);
    f.end_day = try .create(g, .{}, texts.end);
    f.end_time = try .create(g, .{}, "");
    f.zone = try .create(g, .{}, texts.zone, zones);
    f.repeat = try .create(g, .{}, "");
    f.reminder = try .create(.choice, g, .{}, texts.reminder);
    f.color = try .create(g, .{}, texts.color);
    f.color.allows_none = true;
    f.about = try .create(g, .{}, texts.about);
    f.about.kind = .word_wrap;
    f.about.rows = 4;
    f.note = try .createLabel(g, " ");
    f.note.flags.raw_label = true;
    for ([_]*Input{ f.name, f.place, f.about }) |i| i.widget.when = .{ .changed = true };
    for ([_]*Widget{
        &f.name.widget,          &f.place.widget,          &f.start_day.group.widget, &f.start_time.group.widget, &f.all_day.widget,
        &f.end_day.group.widget, &f.end_time.group.widget, &f.zone.group.widget,      &f.repeat.group.widget,     f.reminder.widget(),
        &f.color.group.widget,   &f.about.widget,
    }) |c| c.setCallback(changed, f);
    try g.setLayout(layouts.column(&.{
        layouts.fixed(f.name),
        layouts.fixed(f.place),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.start_day), layouts.fixed(f.start_time), layouts.grow(f.all_day) })),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.end_day), layouts.fixed(f.end_time), layouts.grow(layouts.space) })),
        layouts.fixed(f.zone),
        layouts.fixed(f.repeat),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.reminder), layouts.fixed(f.color), layouts.grow(layouts.space) })),
        layouts.grow(f.about),
        layouts.fixed(f.note),
    }), .{ .border = 0 });
    const now: Moment = .now();
    const start = (Moment{ .date = now.date, .time = .{ .hour = now.time.hour } }).addMinutes(60) orelse now;
    try f.setEvent(.{ .start = start, .end = start.addMinutes(60) orelse start });
    try parent.add(w);
    return f;
}

fn from(w: *Widget) *AppointmentForm {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const f = from(w);
    f.group.deinit();
    app.gpa.destroy(f);
}

/// Shows another one. The name, the place and the text are copied, and all else that it points to has to stay valid while it is
/// in here. Does not call back.
pub fn setEvent(f: *AppointmentForm, to: ics.Event) Error!void {
    _ = app.cancelPendingCallback(&f.group.widget);
    try f.name.setText(to.name);
    try f.place.setText(to.place);
    try f.about.setText(to.about);
    f.given = to;
    _ = f.all_day.widget.setState(to.all_day);
    try f.showStart();
    try f.showEnd();
    if (to.all_day) {
        try f.start_time.setValue(usual_start);
        try f.end_time.setValue(usual_end);
    }
    try f.zone.setValue(if (to.zone) |z| z.name else to.zone_name);
    try f.repeat.setFirst(to.start.date);
    try f.repeat.setValue(to.repeat);
    f.other_reminders = null;
    try f.color.setValue(to.color);
    try f.showReminders();
    try f.refresh();
}

/// With all that the user has changed. While there is a problem that part is as it was before. The name, the place and the text are
/// valid until the next change.
pub fn event(f: *const AppointmentForm) ics.Event {
    var e = f.given;
    e.name = f.name.text();
    e.place = f.place.text();
    e.about = f.about.text();
    if (e.all_day) {
        e.zone = null;
        e.zone_name = "";
    }
    return e;
}

pub fn isComplete(f: *const AppointmentForm) bool {
    return f.problem() == null;
}

/// The first thing that is wrong. The form shows it, too.
pub fn problem(f: *const AppointmentForm) ?Problem {
    const all_day = f.all_day.value();
    const start_day = f.start_day.value() orelse return .start;
    const end_day = f.end_day.value() orelse return .end;
    if (!all_day and f.start_time.value() == null) return .start;
    if (!all_day and f.end_time.value() == null) return .end;
    if (end_day.before(start_day)) return .ends_first;
    // The fields leave out the seconds.
    if (!all_day and f.given.end.before(f.given.start)) return .ends_first;
    if (!all_day and !f.isZoneKnown()) return .zone;
    if (f.repeat.group.widget.visible() and !f.repeat.isComplete()) return .repeat;
    if (f.color.value() == null and !f.color.isEmpty()) return .color;
    return null;
}

/// Also true for one that only the program knows, or not even that, as long as the user leaves it alone.
fn isZoneKnown(f: *const AppointmentForm) bool {
    if (f.zone.isEmpty() or f.zone.value() != null) return true;
    return std.mem.eql(u8, f.zone.input.text(), if (f.given.zone) |z| z.name else f.given.zone_name);
}

/// Of whole days.
fn lastDay(e: ics.Event) Date {
    const day = if (e.end.time.number() == 0) e.end.date.addDays(-1) orelse e.end.date else e.end.date;
    return if (day.before(e.start.date)) e.start.date else day;
}

fn showStart(f: *AppointmentForm) Error!void {
    try f.start_day.setValue(f.given.start.date);
    if (!f.given.all_day) try f.start_time.setValue(f.given.start.time);
}

fn showEnd(f: *AppointmentForm) Error!void {
    try f.end_day.setValue(if (f.given.all_day) lastDay(f.given) else f.given.end.date);
    if (!f.given.all_day) try f.end_time.setValue(f.given.end.time);
}

/// Minutes before the start, see Planner.Entry.reminders.
fn offered(all_day: bool) []const i32 {
    const day = 24 * 60;
    // On the day at 9 o'clock, and some days before at the same time.
    const nine = -9 * 60;
    return if (all_day) &.{ nine, nine + day, nine + 2 * day, nine + 7 * day } else &.{ 0, 5, 10, 15, 30, 60, 2 * 60, day, 2 * day, 7 * day };
}

fn showReminders(f: *AppointmentForm) Error!void {
    const m = f.reminder;
    const all_day = f.given.all_day;
    const now = f.given.reminders;
    m.item = null;
    m.group.clear();
    _ = try m.add(Reminders.texts.none, null, null);
    var index: ?usize = if (now.len == 0) 0 else null;
    var text: std.Io.Writer.Allocating = .init(app.gpa);
    defer text.deinit();
    for (offered(all_day), 1..) |minutes, i| {
        if (now.len == 1 and now[0] == minutes) index = i;
        text.clearRetainingCapacity();
        Reminders.describe(&text.writer, minutes, all_day) catch return error.OutOfMemory;
        _ = try m.add(text.written(), null, null);
    }
    f.given_reminders = &.{};
    if (index == null) {
        f.given_reminders = now;
        text.clearRetainingCapacity();
        for (now, 0..) |minutes, i| {
            if (0 < i) text.writer.writeAll(", ") catch return error.OutOfMemory;
            Reminders.describe(&text.writer, minutes, all_day) catch return error.OutOfMemory;
        }
        _ = try m.add(text.written(), null, null);
        index = m.group.children.items.len - 1;
    }
    m.setValue(index);
    m.widget().relayout();
}

fn chosenReminders(f: *const AppointmentForm) []const i32 {
    const i = f.reminder.value() orelse 0;
    const all = offered(f.given.all_day);
    if (i == 0) return &.{};
    return if (i <= all.len) all[i - 1 ..][0..1] else f.given_reminders;
}

/// All that follows from the others.
fn refresh(f: *AppointmentForm) Error!void {
    const all_day = f.given.all_day;
    for ([_]*Widget{ &f.start_time.group.widget, &f.end_time.group.widget }) |w| if (all_day) w.hide() else w.show();
    if (all_day) f.zone.group.widget.deactivate() else f.zone.group.widget.activate();
    // One that is instead of another one of them does not repeat itself.
    if (f.given.occurrence == null) f.repeat.group.widget.show() else f.repeat.group.widget.hide();
    const text = if (f.problem()) |p| texts.problems[@backingInt(p)] else if (f.given.repeats_more and f.given.repeat == null) texts.repeats_more else " ";
    if (!std.mem.eql(u8, f.note.label, text)) f.note.setLabel(text);
}

fn changed(w: *Widget, data: ?*anyopaque) void {
    const f: *AppointmentForm = @ptrCast(@alignCast(data.?));
    f.take(w) catch |err| return app.fail(err);
    f.notify();
}

/// Each field changes only its own part, but the end goes with the start.
fn take(f: *AppointmentForm, w: *Widget) Error!void {
    const e = &f.given;
    const old = e.start;
    if (w == &f.start_day.group.widget) {
        if (f.start_day.value()) |d| e.start.date = d;
    } else if (w == &f.start_time.group.widget) {
        if (f.start_time.value()) |t| e.start.time = t;
    } else if (w == &f.end_day.group.widget) {
        if (f.end_day.value()) |d| e.end = if (e.all_day) .{ .date = d.addDays(1) orelse d } else .{ .date = d, .time = e.end.time };
    } else if (w == &f.end_time.group.widget) {
        if (f.end_time.value()) |t| e.end.time = t;
    } else if (w == &f.all_day.widget) {
        try f.takeAllDay(f.all_day.value());
    } else if (w == &f.zone.group.widget) {
        const zone = f.zone.value();
        if (zone != null or f.zone.isEmpty()) {
            e.zone = zone;
            e.zone_name = "";
        }
    } else if (w == &f.repeat.group.widget) {
        e.repeat = f.repeat.value();
    } else if (w == f.reminder.widget()) {
        e.reminders = f.chosenReminders();
    } else if (w == &f.color.group.widget) {
        const color = f.color.value();
        if (color != null or f.color.isEmpty()) e.color = color;
    }
    const is_start = w == &f.start_day.group.widget or w == &f.start_time.group.widget;
    if (is_start and !e.start.eql(old)) {
        // As long as before, unless the user is about to change that, too.
        if (!e.end.before(old)) {
            e.end = Moment.fromNumber(e.end.number() - old.number() + e.start.number()) orelse e.start;
            try f.showEnd();
        }
        try f.repeat.setFirst(e.start.date);
    }
    try f.refresh();
}

fn takeAllDay(f: *AppointmentForm, on: bool) Error!void {
    const e = &f.given;
    if (on == e.all_day) return;
    if (on) {
        const last = lastDay(e.*);
        e.start.time = .{};
        e.end = .{ .date = last.addDays(1) orelse last };
    } else {
        // The fields still have the times of before.
        e.end = .{ .date = lastDay(e.*), .time = f.end_time.value() orelse usual_end };
        e.start.time = f.start_time.value() orelse usual_start;
        if (!e.start.before(e.end)) e.end = e.start.addMinutes(60) orelse e.start;
    }
    e.all_day = on;
    // Ten minutes before a whole day would be in the night.
    const old = e.reminders;
    const usual_one = offered(on)[if (on) 0 else 2..][0..1];
    e.reminders = f.other_reminders orelse if (old.len == 0) old else usual_one;
    f.other_reminders = old;
    try f.showStart();
    try f.showEnd();
    try f.showReminders();
}

/// This may call back, so do nothing after it.
fn notify(f: *AppointmentForm) void {
    const w = &f.group.widget;
    w.tellChange();
}

// The window

pub const Options = struct {
    /// With a button for that.
    can_remove: bool = false,
};

pub const Answer = union(enum) {
    canceled,
    /// The program should remove it.
    remove,
    /// The user is done with it. The name, the place and the text are new, and all else that it points to is what was given.
    done: ics.Event,
};

const Question = struct {
    form: *AppointmentForm,
    ok: *Button,
    remove: ?*Button = null,
    chosen: enum { canceled, remove, done } = .canceled,

    fn update(_: *Widget, data: ?*anyopaque) void {
        const q: *Question = @ptrCast(@alignCast(data.?));
        if (q.form.isComplete()) q.ok.widget.activate() else q.ok.widget.deactivate();
    }

    fn push(w: *Widget, data: ?*anyopaque) void {
        const q: *Question = @ptrCast(@alignCast(data.?));
        if (w == &q.ok.widget) q.chosen = .done;
        if (q.remove) |b| if (w == &b.widget) {
            q.chosen = .remove;
        };
        w.topWindow().?.hide();
    }
};

/// Waits until the user is done with it, in a window with this title. The allocator is for the texts of the answer, see
/// ics.Event.
pub fn ask(gpa: std.mem.Allocator, title: []const u8, about: ics.Event, zones: *ZoneList, options: Options) app.Error!Answer {
    const window: *Window = try .create(0, 0, title);
    defer window.destroy();
    const g = &window.group;
    var q: Question = .{ .form = try .create(g, .{}, "", zones), .ok = undefined };
    try q.form.setEvent(about);
    q.form.group.widget.setCallback(Question.update, &q);
    if (options.can_remove) q.remove = try .create(g, .{}, texts.remove);
    q.ok = try .createReturn(g, .{}, dialog.ok);
    const cancel: *Button = try .create(g, .{}, dialog.cancel);
    var all = [_]*Widget{ &q.ok.widget, &cancel.widget, undefined };
    if (q.remove) |b| all[2] = &b.widget;
    const buttons = all[0..if (q.remove == null) 2 else 3];
    for (buttons) |b| b.setCallback(Question.push, &q);
    try layouts.sameWidth(buttons);
    const end = [_]layouts.Cell{ layouts.grow(layouts.space), layouts.fixed(q.ok), layouts.fixed(cancel) };
    const row = if (q.remove) |b| layouts.row(&(.{layouts.fixed(b)} ++ end)) else layouts.row(&end);
    try g.setLayout(layouts.column(&.{ layouts.grow(q.form), layouts.fixed(row) }), .{ .spacing = 10, .border = 10 });
    Question.update(&q.form.group.widget, &q);
    q.form.name.select(q.form.name.text().len, 0);
    try window.exec();
    switch (q.chosen) {
        .canceled => return .canceled,
        .remove => return .remove,
        .done => {},
    }
    var e = q.form.event();
    e.name = try gpa.dupe(u8, e.name);
    errdefer gpa.free(e.name);
    e.place = try gpa.dupe(u8, e.place);
    errdefer gpa.free(e.place);
    e.about = try gpa.dupe(u8, e.about);
    return .{ .done = e };
}
