// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! All about one task, to look at and to change: its name and place, when it can begin and when it is due, how it repeats, how far and how important it is,
//! how long before somebody wants to know, its color, and a text. It has a task of a calendar file, see ics.zig, and what it does not show stays
//! as it is.

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const boxes = flitz.boxes;
const forms = @import("forms.zig");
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
const Style = flitz.Style;
const Time = flitz.Time;
const TimeInput = flitz.TimeInput;
const ValueInput = flitz.ValueInput;
const Widget = flitz.Widget;
const ZoneInput = @import("ZoneInput.zig");
const ZoneList = @import("ZoneList.zig");
const RepeatInput = @import("RepeatInput.zig");
const Rectangle = flitz.Rectangle;
const TaskForm = @This();

const Error = Widget.Error;

/// Change these for another language, before the first one is created. Those for the reminder are in Reminders.texts, and those for the
/// repeat in RepeatInput.texts.
pub const Texts = struct {
    name: []const u8 = "&Name",
    place: []const u8 = "&Place",
    start: []const u8 = "&From",
    due: []const u8 = "D&ue",
    all_day: []const u8 = "&All day",
    zone: []const u8 = "Time &zone",
    state: []const u8 = "&State",
    /// In the order of ics.Task.State.
    states: [4][]const u8 = .{ "Open", "Started", "Done", "Canceled" },
    percent: []const u8 = "Percen&t done",
    priority: []const u8 = "Priorit&y",
    priorities: [4][]const u8 = .{ "None", "High", "Medium", "Low" },
    reminder: []const u8 = "R&emind me",
    color: []const u8 = "Co&lor",
    about: []const u8 = "Te&xt",
    /// For the button of ask().
    remove: []const u8 = "&Delete",
    /// What is wrong, in the order of Problem.
    problems: [7][]const u8 = .{
        "It is not clear when it can begin",
        "It is not clear when it is due",
        "It is due before it can begin",
        "This time zone is not known",
        "It is not clear until when it repeats",
        "How much is done goes from 0 to 100",
        "This color is not known",
    },
    /// See ics.Task.repeats_more.
    repeats_more: []const u8 = "It also repeats in a way that cannot be shown here",
    /// If it repeats, but is done or canceled.
    all_days: []const u8 = "This state is for all of its days",
};
pub var texts: Texts = .{};

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

pub const Problem = enum { start, due, due_first, zone, repeat, percent, color };

group: Group,
/// What the user has not changed is as it was given. The texts are in the fields instead. Without any date all_day is for the
/// first one that comes.
given: ics.Task = .{},
/// If the user sets it to done again.
was_done: ?ics.Task = null,
/// How much was done before all of it was.
percent_before: u8 = 0,

name: *Input,
place: *Input,
/// These two can be empty.
start_day: *DateInput,
start_time: *TimeInput,
all_day: *Button,
due_day: *DateInput,
due_time: *TimeInput,
zone: *ZoneInput,
/// Only if there is a date.
repeat: *RepeatInput,
/// The items are those of ics.Task.State.
state: *Menu,
percent: *ValueInput,
/// See classOf().
priority: *Menu,
/// The first one is for none, then come those that are offered, and at last the given ones if they are not among them.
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

/// If a day gets a time.
const usual_start: Time = .{ .hour = 9 };
const usual_due: Time = .{ .hour = 17 };

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = Group.handleWidget,
    .measure = Group.measureWidget,
    .layout = Group.layoutWidget,
    .destroy = destroy,
    .prefers_focus = true,
};

/// The label goes above it, and the list has to stay longer than the form. Until setTask() it is about a new one without any
/// date. It calls back whenever the user has changed something, also if it is not complete; with when.release only when they are
/// done with a part of it. It is as high as what it shows, so it should be in a layout.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8, zones: *ZoneList) Error!*TaskForm {
    const f = try app.gpa.create(TaskForm);
    f.* = .{
        .group = .init(&vtable, rect, label),
        .name = undefined,
        .place = undefined,
        .start_day = undefined,
        .start_time = undefined,
        .all_day = undefined,
        .due_day = undefined,
        .due_time = undefined,
        .zone = undefined,
        .repeat = undefined,
        .state = undefined,
        .percent = undefined,
        .priority = undefined,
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
    f.due_day = try .create(g, .{}, texts.due);
    f.due_time = try .create(g, .{}, "");
    f.start_day.allows_none = true;
    f.due_day.allows_none = true;
    f.zone = try .create(g, .{}, texts.zone, zones);
    f.repeat = try .create(g, .{}, "");
    f.state = try .create(.choice, g, .{}, texts.state);
    for (texts.states) |text| _ = try f.state.add(text, null, null);
    f.percent = try .create(g, .{}, texts.percent);
    try f.percent.setRange(0, 100, 1);
    f.percent.number.line_size = 10;
    f.percent.input.columns = 4;
    f.priority = try .create(.choice, g, .{}, texts.priority);
    for (texts.priorities) |text| _ = try f.priority.add(text, null, null);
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
        &f.due_day.group.widget, &f.due_time.group.widget, &f.zone.group.widget,      f.state.widget(),           &f.percent.group.widget,
        f.priority.widget(),     f.reminder.widget(),      &f.color.group.widget,     &f.about.widget,            &f.repeat.group.widget,
    }) |c| c.setCallback(changed, f);
    try g.setLayout(layouts.column(&.{
        layouts.fixed(f.name),
        layouts.fixed(f.place),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.start_day), layouts.fixed(f.start_time), layouts.grow(f.all_day) })),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.due_day), layouts.fixed(f.due_time), layouts.grow(layouts.space) })),
        layouts.fixed(f.zone),
        layouts.fixed(f.repeat),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.state), layouts.fixed(f.percent), layouts.grow(layouts.space) })),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.priority), layouts.fixed(f.color), layouts.grow(layouts.space) })),
        layouts.fixed(layouts.row(&.{ layouts.fixed(f.reminder), layouts.grow(layouts.space) })),
        layouts.grow(f.about),
        layouts.fixed(f.note),
    }), .{ .border = 0 });
    try f.setTask(.{});
    try parent.add(w);
    return f;
}

fn from(w: *Widget) *TaskForm {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const f = from(w);
    f.group.deinit();
    app.gpa.destroy(f);
}

/// Shows another one. The name, the place and the text are copied, and all else that it points to has to stay valid while it is
/// in here. Does not call back.
pub fn setTask(f: *TaskForm, to: ics.Task) Error!void {
    _ = app.cancelPendingCallback(&f.group.widget);
    try f.name.setText(to.name);
    try f.place.setText(to.place);
    try f.about.setText(to.about);
    f.given = to;
    // Most tasks have no time.
    if (!f.hasDate()) f.given.all_day = true;
    f.was_done = if (to.state == .done) to else null;
    f.percent_before = if (to.state == .done) 0 else to.percent;
    _ = f.all_day.widget.setState(f.given.all_day);
    try f.start_day.setValue(if (to.start) |m| m.date else null);
    try f.due_day.setValue(if (to.due) |m| m.date else null);
    try f.start_time.setValue(timeOf(f.given, to.start) orelse usual_start);
    try f.due_time.setValue(timeOf(f.given, to.due) orelse usual_due);
    try f.zone.setValue(if (to.zone) |z| z.name else to.zone_name);
    if (f.firstDate()) |day| try f.repeat.setFirst(day);
    try f.repeat.setValue(to.repeat);
    try f.showState();
    f.priority.setValue(classOf(to.priority));
    f.other_reminders = null;
    try f.color.setValue(to.color);
    try f.showReminders();
    f.refresh();
}

fn timeOf(t: ics.Task, at: ?Moment) ?Time {
    const m = at orelse return null;
    return if (t.all_day) null else m.time;
}

/// With all that the user has changed. While there is a problem that part is as it was before. The name, the place and the text are
/// valid until the next change.
pub fn task(f: *const TaskForm) ics.Task {
    var t = f.given;
    t.name = f.name.text();
    t.place = f.place.text();
    t.about = f.about.text();
    if (!f.hasDate()) {
        t.all_day = false;
        t.reminders = &.{};
        t.repeat = null;
    }
    if (!f.hasTime()) {
        t.zone = null;
        t.zone_name = "";
    }
    return t;
}

pub fn isComplete(f: *const TaskForm) bool {
    return f.problem() == null;
}

/// The first thing that is wrong. The form shows it, too.
pub fn problem(f: *const TaskForm) ?Problem {
    const t = f.given;
    if (!f.isClear(f.start_day, f.start_time)) return .start;
    if (!f.isClear(f.due_day, f.due_time)) return .due;
    if (t.start) |start| if (t.due) |due| {
        // For whole days it is due at the end of the day.
        if (if (t.all_day) due.date.before(start.date) else due.before(start)) return .due_first;
    };
    if (f.hasTime() and !forms.isZoneKnown(f.zone, t.zone, t.zone_name)) return .zone;
    if (f.canRepeat() and !f.repeat.isComplete()) return .repeat;
    if (f.typedPercent() == null) return .percent;
    if (f.color.value() == null and !f.color.isEmpty()) return .color;
    return null;
}

/// How large a widget around the form has to be, such as its window, for all that the user can choose in it. Changes nothing.
pub fn measureIn(f: *TaskForm, around: *const Widget) Error!Widget.Size {
    for ([_]*Widget{ &f.start_time.group.widget, &f.due_time.group.widget }) |w| w.show();
    const notes = texts.problems ++ [_][]const u8{ texts.repeats_more, texts.all_days };
    const now = f.anchor();
    const size = try forms.measureIn(f, around, !f.given.isInstead(), &.{ now, if (now == .start) .due else .start }, &notes);
    f.refresh();
    return size;
}

fn isClear(f: *const TaskForm, day: *const DateInput, time: *const TimeInput) bool {
    if (day.isEmpty()) return true;
    return day.value() != null and (f.given.all_day or time.value() != null);
}

/// On which the repeat depends.
fn firstDate(f: *const TaskForm) ?Date {
    const m = f.given.start orelse f.given.due orelse return null;
    return m.date;
}

/// One that is for a single day of another one does not repeat itself.
fn canRepeat(f: *const TaskForm) bool {
    return f.hasDate() and !f.given.isInstead();
}

fn hasDate(f: *const TaskForm) bool {
    return f.given.start != null or f.given.due != null;
}

fn hasTime(f: *const TaskForm) bool {
    return !f.given.all_day and f.hasDate();
}

fn typedPercent(f: *const TaskForm) ?u8 {
    const n = @round(f.percent.value());
    return if (0 <= n and n <= 100) @intFromFloat(n) else null;
}

/// Which item of the menu it is. Most programs only know these.
fn classOf(priority: u8) usize {
    return switch (priority) {
        0 => 0,
        1...4 => 1,
        5 => 2,
        else => 3,
    };
}

fn showState(f: *TaskForm) Error!void {
    f.state.setValue(@backingInt(f.given.state));
    try f.percent.setValue(@floatFromInt(if (f.given.state == .done) 100 else f.given.percent));
}

fn anchor(f: *const TaskForm) forms.Anchor {
    return if (f.given.due == null and f.given.start != null) .start else .due;
}

fn showReminders(f: *TaskForm) Error!void {
    f.given_reminders = try forms.showReminders(f.reminder, f.given.reminders, f.given.all_day, f.anchor());
}

/// All that follows from the others.
fn refresh(f: *TaskForm) void {
    const t = f.given;
    for ([_]*Widget{ &f.start_time.group.widget, &f.due_time.group.widget }, [_]?Moment{ t.start, t.due }) |w, m| {
        if (t.all_day or m == null) w.hide() else w.show();
    }
    for ([_]*Widget{ &f.zone.group.widget, f.reminder.widget(), &f.percent.group.widget }, [_]bool{ f.hasTime(), f.hasDate(), t.state != .canceled }) |w, on| {
        if (on) w.activate() else w.deactivate();
    }
    if (f.canRepeat()) f.repeat.group.widget.show() else f.repeat.group.widget.hide();
    const is_over = t.state == .done or t.state == .canceled;
    const text = if (f.problem()) |p| texts.problems[@backingInt(p)] else if (t.repeat == null) (if (t.repeats_more) texts.repeats_more else " ") else if (is_over and f.hasDate()) texts.all_days else " ";
    if (!std.mem.eql(u8, f.note.label, text)) f.note.setLabel(text);
}

fn changed(w: *Widget, data: ?*anyopaque) void {
    const f: *TaskForm = @ptrCast(@alignCast(data.?));
    f.take(w) catch |err| return app.fail(err);
    // This may call back, so do nothing after it.
    f.group.widget.tellChange();
}

/// Each field changes only its own part, except for the state and how much is done.
fn take(f: *TaskForm, w: *Widget) Error!void {
    const t = &f.given;
    const old_anchor = f.anchor();
    if (w == &f.start_day.group.widget) {
        try f.takeDay(&t.start, f.start_day, f.start_time, usual_start);
    } else if (w == &f.due_day.group.widget) {
        try f.takeDay(&t.due, f.due_day, f.due_time, usual_due);
    } else if (w == &f.start_time.group.widget) {
        if (t.start) |*m| m.time = f.start_time.value() orelse m.time;
    } else if (w == &f.due_time.group.widget) {
        if (t.due) |*m| m.time = f.due_time.value() orelse m.time;
    } else if (w == &f.all_day.widget) {
        try f.takeAllDay(f.all_day.value());
    } else if (w == &f.zone.group.widget) {
        const zone = f.zone.value();
        if (zone != null or f.zone.isEmpty()) {
            t.zone = zone;
            t.zone_name = "";
        }
    } else if (w == &f.repeat.group.widget) {
        t.repeat = f.repeat.value();
    } else if (w == f.state.widget()) {
        if (f.state.value()) |i| f.setState(@fromBackingInt(@intCast(i)));
        try f.showState();
    } else if (w == &f.percent.group.widget) {
        if (f.typedPercent()) |n| f.setPercent(n);
        f.state.setValue(@backingInt(t.state));
    } else if (w == f.priority.widget()) {
        const i = f.priority.value() orelse 0;
        if (i != classOf(t.priority)) t.priority = ([_]u8{ 0, 1, 5, 9 })[i];
    } else if (w == f.reminder.widget()) {
        t.reminders = forms.chosenReminders(f.reminder, t.all_day, f.given_reminders);
    } else if (w == &f.color.group.widget) {
        const color = f.color.value();
        if (color != null or f.color.isEmpty()) t.color = color;
    }
    if (f.firstDate()) |day| try f.repeat.setFirst(day);
    // The words are other ones.
    if (f.anchor() != old_anchor) try f.showReminders();
    f.refresh();
}

fn takeDay(f: *TaskForm, to: *?Moment, day: *DateInput, time: *TimeInput, usual: Time) Error!void {
    const date = day.value() orelse {
        if (day.isEmpty()) to.* = null;
        return;
    };
    if (to.*) |*m| {
        m.date = date;
        return;
    }
    // The field still has the time of before.
    if (time.value() == null) try time.setValue(usual);
    to.* = .{ .date = date, .time = if (f.given.all_day) .{} else time.value().? };
}

fn takeAllDay(f: *TaskForm, on: bool) Error!void {
    const t = &f.given;
    if (on == t.all_day) return;
    t.all_day = on;
    for ([_]*?Moment{ &t.start, &t.due }, [_]*TimeInput{ f.start_time, f.due_time }, [_]Time{ usual_start, usual_due }) |to, field, usual| {
        if (field.value() == null) try field.setValue(usual);
        if (to.*) |*m| m.time = if (on) .{} else field.value().?;
    }
    t.reminders = forms.otherReminders(t.reminders, &f.other_reminders, on);
    try f.showReminders();
}

fn setState(f: *TaskForm, to: ics.Task.State) void {
    const t = &f.given;
    if (to == t.state) return;
    if (to == .done) {
        f.percent_before = t.percent;
        t.setDone(app.io, true);
        // It was done then, and not now.
        if (f.was_done) |old| {
            t.done_at = old.done_at;
            t.percent = old.percent;
        }
        return;
    }
    if (t.state == .done) {
        t.setDone(app.io, false);
        t.percent = f.percent_before;
    }
    t.state = to;
}

/// All of it is done, and a part of it is started.
fn setPercent(f: *TaskForm, to: u8) void {
    const t = &f.given;
    if (to == 100) {
        f.setState(.done);
        // This was on the way to 100.
        f.percent_before = 0;
        return;
    }
    if (t.state == .done or (t.state == .open and 0 < to)) f.setState(.started);
    t.percent = to;
}

// The window

pub const Options = struct {
    /// With a button for that.
    can_remove: bool = false,
};

pub const Answer = forms.Answer(ics.Task);

/// Waits until the user is done with it, in a window with this title. The allocator is for the texts of the answer, see
/// ics.Task.
pub fn ask(gpa: std.mem.Allocator, title: []const u8, about: ics.Task, zones: *ZoneList, options: Options) app.Error!Answer {
    return forms.ask(TaskForm, ics.Task, setTask, task, gpa, title, about, zones, if (options.can_remove) texts.remove else null);
}
