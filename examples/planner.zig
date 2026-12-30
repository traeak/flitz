// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A week with appointments. Drag over an empty place to add one, drag one to move it, and drag its edges to make it longer
//! or shorter. The row above the hours is for whole days, and things can be dragged there and back. A double click
//! opens a form for all of it, F2 changes only the name, and Delete removes it. In a month or an agenda a click on the number or name of a day shows only that one, and a double click beside it adds one there. Below the calendar are tasks: type a new one,
//! check those that are done, and change all else with the button behind them. Those with a date are in the planner, too, with a box to check
//! and the same form after a double click, and can be dragged like the appointments. A task can also be dragged from
//! the list into the planner, such as to give it a date, and back, which takes the date away.
//! Appointments and tasks can be dropped on a day of the small calendar, too, where the arrows lead to other months. It reads and writes the calendar files (.ics) of other programs. Shortly before something begins a bar at the top says so, for the first time after less than
//! a minute, and says it again five minutes later if the user wants that.

const std = @import("std");
const flitz = @import("flitz");
const calendar = @import("flitz_calendar");
const common = @import("common.zig");
const app = flitz.app;
const Date = flitz.Date;
const Moment = calendar.Moment;
const Planner = calendar.Planner;
const Task = calendar.ics.Task;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const reminder_buttons = [_][]const u8{ "Sho&w", "&Again in 5 minutes" };

/// As it is in a calendar file, so that nothing is lost there.
const Appointment = struct {
    event: calendar.ics.Event,
    /// If the file does not have one for it. It is not written there.
    color: flitz.Color,
    /// The user wants to be told again. This is not in the file.
    again: ?Planner.Again = null,

    /// For the one of this day, if it does not repeat with the others any more.
    fn againOn(a: Appointment, day: Date) ?Planner.Again {
        const again = a.again orelse return null;
        return if (std.meta.eql(again.occurrence, day)) again else null;
    }
};
const Todo = struct {
    task: Task,
    /// As in an appointment.
    again: ?Planner.Again = null,
};
/// What the bar at the top says.
const Told = struct {
    /// These are only the same for the same appointment or task, whatever its place in the list is.
    of: Key,
    due: calendar.Reminders.Due,

    const Key = struct {
        uid: []const u8,
        is_task: bool,
        occurrence: ?Moment = null,
        /// Single days of a task that repeats differ only in this.
        other: []const u8 = "",

        fn eql(a: Key, b: Key) bool {
            return a.is_task == b.is_task and std.mem.eql(u8, a.uid, b.uid) and std.meta.eql(a.occurrence, b.occurrence) and std.mem.eql(u8, a.other, b.other);
        }
    };
};
const colors = [_]flitz.Color{ .rgb(0x3b, 0x74, 0xc4), .rgb(0x4a, 0x9a, 0x55), .rgb(0xc4, 0x8a, 0x2a), .rgb(0xa8, 0x4a, 0x8c) };

/// All that is planned, and the widgets that show it.
const Plan = struct {
    arena: std.mem.Allocator,
    list: std.ArrayList(Appointment) = .empty,
    planner: *Planner,
    calendar: *flitz.Calendar,
    title: *flitz.Widget,
    about: *flitz.Input,
    repeats: *calendar.RepeatInput,
    days: *flitz.Menu,
    zone: *calendar.ZoneInput,
    zones: *calendar.ZoneList,
    tasks: std.ArrayList(Todo) = .empty,
    task_list: *flitz.Browser,
    new_task: *flitz.Input,
    /// The task that was dragged last from the list or the planner, and from which day if it repeats.
    carried: ?Told.Key = null,
    carried_day: ?Date = null,
    /// The rows are widgets of their own, so this only says that they are not hidden.
    task_item: *flitz.Widget,
    message: *flitz.MessageBar,
    reminders: calendar.Reminders,
    /// The appointments and tasks in the message.
    told: std.ArrayList(Told) = .empty,
    /// The days in the planner when the calendar was last told of them.
    shown: ?Date.Period = null,

    fn from(context: *anyopaque) *Plan {
        return @ptrCast(@alignCast(context));
    }
    /// The appointments, and then the tasks. The planner and the reminders have the same numbers.
    fn count(context: *anyopaque) usize {
        const p = from(context);
        return p.list.items.len + p.tasks.items.len;
    }
    /// Null for an appointment.
    fn todoAt(p: *const Plan, i: usize) ?*Todo {
        const n = p.list.items.len;
        return if (i < n) null else &p.tasks.items[i - n];
    }
    fn entry(context: *anyopaque, i: usize) error{OutOfMemory}!Planner.Entry {
        const p = from(context);
        if (p.todoAt(i)) |todo| return todo.task.entry(todo.again);
        const a = p.list.items[i];
        const e = a.event;
        return .{ .start = e.start, .end = e.end, .name = e.name, .color = e.color orelse a.color, .all_day = e.all_day, .repeat = e.repeat, .zone = e.zone, .place = e.place, .about = e.about, .reminders = e.reminders, .again = a.again };
    }
    fn add(context: *anyopaque, when: Planner.When) error{OutOfMemory}!?usize {
        const p = from(context);
        try p.append(.{ .start = when.start, .end = when.end, .all_day = when.all_day, .name = "New", .color = colors[p.list.items.len % colors.len], .zone = p.planner.zone, .reminders = if (when.all_day) &.{} else &.{10} }, p.list.items.len);
        return p.list.items.len - 1;
    }

    fn append(p: *Plan, event: calendar.ics.Event, color: usize) error{OutOfMemory}!void {
        var e = event;
        // By this other programs know it again.
        if (e.uid.len == 0) e.uid = try p.arena.dupe(u8, &calendar.ics.newUid(app.io));
        try p.list.append(p.arena, .{ .event = e, .color = colors[color % colors.len] });
    }
    fn change(context: *anyopaque, i: usize, when: Planner.When) error{OutOfMemory}!?usize {
        const p = from(context);
        if (p.todoAt(i) != null) return p.changeTask(i - p.list.items.len, when);
        const a = &p.list.items[i].event;
        if (a.repeat != null) switch (which("Change", a.name)) {
            .none => return null,
            .one => {
                try p.leaveOut(a, when.occurrence.?);
                var new = p.list.items[i];
                new.event = single(new.event, when.occurrence.?);
                new.again = new.againOn(when.occurrence.?);
                new.event.start = when.start;
                new.event.end = when.end;
                new.event.all_day = when.all_day;
                try p.list.append(p.arena, new);
                return p.list.items.len - 1;
            },
            .all => {
                // As much later as this one, from the first time on.
                const by = when.start.date.number() - when.occurrence.?.number();
                const moved = try a.repeat.?.moved(p.arena, a.start.date, by) orelse return null;
                const start: Moment = .{ .date = moved.first, .time = when.start.time };
                a.end = start.addMinutes(@divTrunc(when.end.number() - when.start.number(), 60)) orelse return null;
                a.start = start;
                a.all_day = when.all_day;
                a.repeat = moved.repeat;
                return i;
            },
        };
        a.start = when.start;
        a.end = when.end;
        a.all_day = when.all_day;
        return i;
    }
    fn changeTask(p: *Plan, i: usize, when: Planner.When) error{OutOfMemory}!?usize {
        const t = &p.tasks.items[i].task;
        var key = p.keyOf(p.list.items.len + i);
        const had_date = t.due != null or t.start != null;
        if (when.occurrence) |day| switch (which("Change", t.name)) {
            .none => return null,
            .one => {
                var new = try p.splitOff(p.tasks.items[i]);
                var here = when;
                here.occurrence = null;
                if (!try new.task.moveTo(p.arena, here)) return null;
                try p.leaveOutTask(i, day);
                try p.tasks.append(p.arena, new);
                key = .{ .uid = new.task.uid, .is_task = true, .other = new.task.other };
            },
            .all => if (!try t.moveTo(p.arena, when)) return null,
        } else if (!try t.moveTo(p.arena, when)) return null;
        // As with a new appointment.
        if (!had_date and !when.all_day) t.zone = p.planner.zone;
        // The planner hears the new number.
        p.planner.setCurrent(null);
        p.sortTasks();
        const now = p.find(key);
        if (now) |k| p.chooseTask(k - p.list.items.len);
        return now;
    }
    /// One of those that repeat is a task of its own from now on.
    fn splitOff(p: *Plan, todo: Todo) error{OutOfMemory}!Todo {
        var new = todo;
        new.task.repeat = null;
        if (new.task.repeats_more) new.task.other = "";
        new.task.repeats_more = false;
        new.task.uid = try p.arena.dupe(u8, &calendar.ics.newUid(app.io));
        new.again = null;
        return new;
    }
    /// In the list.
    fn chooseTask(p: *Plan, i: usize) void {
        const row_of: flitz.Browser.Mark = .init(&.{@intCast(i)});
        _ = p.task_list.selectOnly(row_of) catch |err| return app.fail(err);
        p.task_list.reveal(row_of) catch |err| return app.fail(err);
    }
    fn startDrag(context: *anyopaque, list: *flitz.Browser) app.Error!bool {
        const p = from(context);
        const i = (list.current orelse return false).path()[0];
        const task = p.tasks.items[i].task;
        // It would still not be shown in the planner.
        if (task.state == .canceled) return false;
        p.carried = p.keyOf(p.list.items.len + i);
        p.carried_day = null;
        // Other widgets and programs get the name.
        try app.startDrag(&list.group.widget, if (task.name.len == 0) "Task" else task.name);
        return true;
    }
    fn dragged(context: *anyopaque) error{OutOfMemory}!?usize {
        const p = from(context);
        if (app.current.dragged_from != &p.task_list.group.widget) return null;
        return p.find(p.carried orelse return null);
    }
    /// Out of the planner, such as back to the list or to a day in the calendar.
    fn startDragOut(context: *anyopaque, planner: *Planner) app.Error!bool {
        const p = from(context);
        const i = planner.current orelse return false;
        p.carried = p.keyOf(i);
        p.carried_day = planner.occurrence;
        const name = (try entry(p, i)).name;
        try app.startDrag(&planner.group.widget, if (name.len == 0) "Appointment" else name);
        return true;
    }
    /// Any day will do.
    fn acceptsOnDay(context: ?*anyopaque, _: *flitz.Calendar, _: ?Date) bool {
        const p = from(context.?);
        const source = app.current.dragged_from orelse return false;
        return p.carried != null and (source == &p.planner.group.widget or source == &p.task_list.group.widget);
    }
    fn dropOnDay(context: ?*anyopaque, _: *flitz.Calendar, day: Date) app.Error!void {
        const p = from(context.?);
        const i = p.find(p.carried orelse return) orelse return;
        try p.planner.moveToDay(i, p.carried_day, day);
    }
    /// Appointments always have a date.
    fn acceptsTask(context: ?*anyopaque, _: *flitz.Widget) bool {
        const p = from(context.?);
        const carried = p.carried orelse return false;
        return app.current.dragged_from == &p.planner.group.widget and carried.is_task;
    }
    /// It has no date any more.
    fn dropTask(context: ?*anyopaque, _: *flitz.Widget) app.Error!void {
        const p = from(context.?);
        const at = p.find(p.carried orelse return) orelse return;
        const i = at - p.list.items.len;
        var key = p.carried.?;
        if (p.carried_day) |day| switch (which("Take the date from", p.tasks.items[i].task.name)) {
            .none => return,
            .one => {
                var new = try p.splitOff(p.tasks.items[i]);
                new.task.removeDate();
                try p.leaveOutTask(i, day);
                try p.tasks.append(p.arena, new);
                key = .{ .uid = new.task.uid, .is_task = true, .other = new.task.other };
            },
            .all => p.tasks.items[i].task.removeDate(),
        } else p.tasks.items[i].task.removeDate();
        p.planner.setCurrent(null);
        p.sortTasks();
        if (p.find(key)) |k| p.chooseTask(k - p.list.items.len);
        try p.update();
    }
    /// All of it if no other day is left.
    fn leaveOutTask(p: *Plan, i: usize, day: Date) error{OutOfMemory}!void {
        const t = &p.tasks.items[i].task;
        if (try t.without(p.arena, day)) |rest| t.* = rest else _ = p.tasks.orderedRemove(i);
    }
    fn remove(context: *anyopaque, i: usize, occurrence: ?Date) error{OutOfMemory}!bool {
        const p = from(context);
        if (p.todoAt(i)) |todo| {
            const k = i - p.list.items.len;
            const what = if (occurrence == null) Which.all else which("Remove", todo.task.name);
            switch (what) {
                .none => return false,
                .one => try p.leaveOutTask(k, occurrence.?),
                .all => _ = p.tasks.orderedRemove(k),
            }
            p.planner.setCurrent(null);
            p.sortTasks();
            return true;
        }
        const a = &p.list.items[i].event;
        if (occurrence) |day| switch (which("Remove", a.name)) {
            .none => return false,
            .one => {
                try p.leaveOut(a, day);
                return true;
            },
            .all => {},
        };
        _ = p.list.orderedRemove(i);
        return true;
    }

    fn leaveOut(p: *Plan, a: *calendar.ics.Event, day: Date) !void {
        a.repeat.?.except = try std.mem.concat(p.arena, Date, &.{ a.repeat.?.except, &.{day} });
    }

    const Which = enum { none, one, all };
    /// Asks if this is for one of those that repeat, or for all.
    fn which(comptime what: []const u8, name: []const u8) Which {
        var buffer: [300]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, what ++ " only this one, or all of \"{s}\"?", .{name}) catch what ++ " only this one, or all?";
        const answer = flitz.dialog.choice(text, .{ .buttons = &.{ "&Only this one", "&All", "Cancel" } }) catch |err| {
            app.fail(err);
            return .none;
        };
        return switch (answer orelse 2) {
            0 => .one,
            1 => .all,
            else => .none,
        };
    }
    fn rename(context: *anyopaque, i: usize, name: []const u8) error{OutOfMemory}!bool {
        const p = from(context);
        const text = std.mem.trim(u8, name, " ");
        if (text.len == 0) return false;
        if (p.todoAt(i)) |todo| {
            todo.task.name = try p.arena.dupe(u8, text);
            p.task_list.rowsChanged();
            return true;
        }
        p.list.items[i].event.name = try p.arena.dupe(u8, text);
        return true;
    }
    fn check(context: *anyopaque, i: usize, checked: bool) error{OutOfMemory}!?usize {
        const p = from(context);
        p.setDone(p.todoAt(i) orelse return null, checked);
        p.task_list.rowsChanged();
        return i;
    }
    const vtable: Planner.Source.VTable = .{ .count = count, .entry = entry, .add = add, .change = change, .remove = remove, .rename = rename, .check = check, .dragged = dragged };

    /// So many days after the first one that is shown.
    fn put(p: *Plan, day: i32, from_hour: u32, from_minute: u32, minutes: i64, name: []const u8, color: usize) !void {
        const start: Moment = .{ .date = p.planner.first.addDays(day) orelse return, .time = .{ .hour = from_hour, .minute = from_minute } };
        try p.append(.{ .start = start, .end = start.addMinutes(minutes) orelse return, .name = name, .color = colors[color] }, color);
    }

    /// For whole days.
    fn putDays(p: *Plan, day: i32, days: i32, name: []const u8, color: usize) !void {
        const start = p.planner.first.addDays(day) orelse return;
        const end = start.addDays(days) orelse return;
        try p.append(.{ .start = .{ .date = start }, .end = .{ .date = end }, .name = name, .all_day = true, .color = colors[color] }, color);
    }

    fn taskRows(context: *anyopaque, path: []const u32) ?usize {
        if (0 < path.len) return null;
        return from(context).tasks.items.len;
    }
    fn taskItem(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).task_item;
    }
    fn createTask(context: *anyopaque, group: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        const line: *flitz.Group = try .create(group, .{}, "");
        const done: *flitz.Button = try .createCheck(line, .{}, "");
        done.widget.setCallback(taskDone, context);
        // A click there selects the row, and from there it can be dragged.
        const name: *flitz.Widget = try .createLabel(line, "");
        name.flags.raw_label = true;
        const all: *flitz.Button = try .createHighlight(line, .{}, "\u{2026}");
        all.widget.tooltip = "All about this task";
        all.widget.setCallback(taskChosen, context);
        try line.setLayout(row(&.{ fixed(done), grow(name), fixed(all) }), .{ .border = 0, .spacing = 0 });
        return &line.widget;
    }
    fn fillTask(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        const p = from(context);
        const t = p.tasks.items[path[0]].task;
        var date: [10]u8 = undefined;
        const due = if (t.due) |due| due.date.write(&date) else "";
        const text = try std.mem.concat(app.gpa, u8, &.{ t.name, if (due.len == 0) "" else ", ", due, if (t.state == .canceled) ", canceled" else "" });
        defer app.gpa.free(text);
        const done = w.asGroup().?.children.items[0];
        try w.asGroup().?.children.items[1].copyLabel(text);
        _ = done.setState(t.state == .done);
        done.tooltip = if (t.repeat != null and t.state != .done) "It repeats, and goes on to the next day when this one is done" else "";
    }
    const task_vtable: flitz.Browser.Source.VTable = .{ .children = taskRows, .item = taskItem, .widgets = &.{ .create = createTask, .fill = fillTask } };

    fn taskDone(w: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        const todo = &p.tasks.items[p.task_list.find(w).?.path()[0]];
        p.setDone(todo, w.flags.state);
        if (todo.task.state != .done) p.task_list.rowsChanged();
        p.planner.entriesChanged();
        p.update() catch |err| app.fail(err);
    }
    fn setDone(_: *Plan, todo: *Todo, done: bool) void {
        if (!done) return todo.task.setDone(app.io, false);
        // One that repeats goes on to its next day, and stays open. Days that were missed are left out.
        _ = todo.task.finish(app.io, Moment.now().date);
        todo.again = null;
    }
    fn taskChosen(w: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        p.editTask(p.task_list.find(w).?.path()[0]) catch |err| app.fail(err);
    }
    /// A double click on the name.
    fn listChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        if (p.task_list.reason != .activated) return;
        const chosen = p.task_list.current orelse return;
        p.editTask(chosen.path()[0]) catch |err| app.fail(err);
    }
    fn editTask(p: *Plan, i: usize) !void {
        switch (try calendar.TaskForm.ask(p.arena, "Task", p.tasks.items[i].task, p.zones, .{ .can_remove = true })) {
            .canceled => return,
            .remove => {
                // The others get other numbers.
                if (p.planner.current) |now| if (p.todoAt(now) != null) p.planner.setCurrent(null);
                _ = p.tasks.orderedRemove(i);
            },
            .done => |new| p.tasks.items[i].task = new,
        }
        p.sortTasks();
        try p.update();
    }
    fn taskTyped(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        const name = std.mem.trim(u8, p.new_task.text(), " ");
        if (name.len == 0) return;
        p.addTask(name, null) catch |err| return app.fail(err);
        p.new_task.setText("") catch |err| app.fail(err);
    }
    fn addTask(p: *Plan, name: []const u8, due: ?Date) !void {
        const uid = try p.arena.dupe(u8, &calendar.ics.newUid(app.io));
        try p.tasks.append(p.arena, .{ .task = .{ .uid = uid, .name = try p.arena.dupe(u8, name), .due = if (due) |date| .{ .date = date } else null, .all_day = due != null } });
        p.sortTasks();
    }
    /// Those that are due first are at the top, and those that are done at the end. Not after each click, as they would jump away then.
    fn sortTasks(p: *Plan) void {
        // The one that is chosen in the planner stays that.
        const current: ?Told.Key = if (p.planner.current) |i| (if (p.todoAt(i) != null) p.keyOf(i) else null) else null;
        defer {
            if (current) |key| p.planner.setCurrent(p.find(key));
            p.planner.entriesChanged();
        }
        std.mem.sort(Todo, p.tasks.items, {}, struct {
            fn isBefore(_: void, x: Todo, y: Todo) bool {
                const a = x.task;
                const b = y.task;
                const places = [_]u8{ place(a), place(b) };
                if (places[0] != places[1]) return places[0] < places[1];
                return if (a.due) |due| due.before(b.due orelse return true) else false;
            }
            fn place(t: Task) u8 {
                return switch (t.state) {
                    .open, .started => 0,
                    .done => 1,
                    .canceled => 2,
                };
            }
        }.isBefore);
        p.task_list.rowsChanged();
    }

    fn newest(p: *Plan) *calendar.ics.Event {
        return &p.list.items[p.list.items.len - 1].event;
    }

    const filters = &.{flitz.FileChooser.Filter{ .label = "Calendars", .pattern = "*.ics" }};

    fn openChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        from(data.?).open() catch |err| app.fail(err);
    }
    fn open(p: *Plan) !void {
        const result = try flitz.FileChooser.ask("Open a calendar", .{ .filters = filters }) orelse return;
        defer result.deinit();
        const bytes = std.Io.Dir.cwd().readFileAlloc(app.io, result.path(), app.gpa, .limited(100 << 20)) catch |err|
            return flitz.dialog.alert("{s} cannot be read: {s}", .{ result.path(), @errorName(err) });
        defer app.gpa.free(bytes);
        // It stays in the arena.
        const file = calendar.ics.parse(p.arena, bytes, p.zones) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.NotACalendar => return flitz.dialog.alert("{s} is no calendar.", .{result.path()}),
        };
        p.planner.setCurrent(null);
        // Those that are here already are replaced.
        var new: std.StringHashMapUnmanaged(void) = .empty;
        for (file.events) |e| if (0 < e.uid.len) try new.put(p.arena, e.uid, {});
        for (file.tasks) |t| if (0 < t.uid.len) try new.put(p.arena, t.uid, {});
        var kept: usize = 0;
        for (p.tasks.items) |t| if (!new.contains(t.task.uid)) {
            p.tasks.items[kept] = t;
            kept += 1;
        };
        p.tasks.items.len = kept;
        for (file.tasks) |*t| {
            if (t.uid.len == 0) t.uid = try p.arena.dupe(u8, &calendar.ics.newUid(app.io));
            try p.tasks.append(p.arena, .{ .task = t.* });
        }
        p.sortTasks();
        var n: usize = 0;
        for (p.list.items) |a| if (!new.contains(a.event.uid)) {
            p.list.items[n] = a;
            n += 1;
        };
        p.list.items.len = n;
        var unclear: usize = 0;
        for (file.events) |*e| {
            // Other calendars may come beside it, so it is for each of them.
            e.color = e.color orelse file.color;
            try p.append(e.*, p.list.items.len);
            if (e.repeats_more or 0 < e.zone_name.len) unclear += 1;
        }
        p.planner.entriesChanged();
        p.planner.setCurrent(if (0 < file.events.len) n else null);
        if (0 < file.events.len) {
            p.planner.show(n);
            p.calendar.setDate(p.planner.shownDays().first);
        }
        try p.update();
        if (0 < unclear + file.skipped) try flitz.dialog.message(
            "{d} of {d} appointments and tasks cannot be shown, or not on all of their days or at the right time.",
            .{ unclear + file.skipped, file.events.len + file.tasks.len + file.skipped },
        );
    }

    fn saveChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        from(data.?).save() catch |err| app.fail(err);
    }
    fn save(p: *Plan) !void {
        const result = try flitz.FileChooser.ask("Save the calendar", .{ .kind = .save, .name = "planner.ics", .filters = filters }) orelse return;
        defer result.deinit();
        const events = try app.gpa.alloc(calendar.ics.Event, p.list.items.len);
        defer app.gpa.free(events);
        for (events, p.list.items) |*e, a| e.* = a.event;
        const tasks = try app.gpa.alloc(Task, p.tasks.items.len);
        defer app.gpa.free(tasks);
        for (tasks, p.tasks.items) |*t, todo| t.* = todo.task;
        var out: std.Io.Writer.Allocating = .init(app.gpa);
        defer out.deinit();
        calendar.ics.write(app.gpa, app.io, &out.writer, events, .{ .name = "Planner", .tasks = tasks }) catch return error.OutOfMemory;
        std.Io.Dir.cwd().writeFile(app.io, .{ .sub_path = result.path(), .data = out.written() }) catch |err|
            return flitz.dialog.alert("{s} cannot be written: {s}", .{ result.path(), @errorName(err) });
    }

    fn planned(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        if (p.planner.reason == .activated) if (p.planner.current) |i| {
            (if (p.todoAt(i) != null) p.editTask(i - p.list.items.len) else p.edit(i)) catch |err| app.fail(err);
        };
        if (p.planner.reason == .day) {
            p.days.setValue(0);
            p.showDays(p.planner.chosen_day.?);
        }
        p.update() catch |err| app.fail(err);
    }
    /// All about it in a window of its own.
    fn edit(p: *Plan, i: usize) !void {
        const all = p.list.items[i];
        var e = all.event;
        const only: ?Date = if (e.repeat == null) null else switch (which("Change", e.name)) {
            .none => return,
            .one => p.planner.occurrence,
            .all => null,
        };
        if (only) |day| {
            e = single(e, day);
            e.end.date = e.end.date.addDays(day.number() - e.start.date.number()) orelse return;
            e.start.date = day;
        }
        var now: ?usize = i;
        switch (try calendar.AppointmentForm.ask(p.arena, "Appointment", e, p.zones, .{ .can_remove = true })) {
            .canceled => return,
            .remove => {
                if (only) |day| try p.leaveOut(&p.list.items[i].event, day) else _ = p.list.orderedRemove(i);
                now = null;
            },
            .done => |new| if (only) |day| {
                try p.leaveOut(&p.list.items[i].event, day);
                now = p.list.items.len;
                try p.list.append(p.arena, .{ .event = new, .color = all.color, .again = all.againOn(day) });
            } else {
                p.list.items[i].event = new;
            },
        }
        p.planner.entriesChanged();
        p.planner.setCurrent(now);
    }
    /// Instead of the one of this day. It has the same uid, and says which one it was.
    fn single(e: calendar.ics.Event, day: Date) calendar.ics.Event {
        var one = e;
        one.occurrence = .{ .date = day, .time = e.start.time };
        one.repeat = null;
        if (e.repeats_more) one.other = "";
        one.repeats_more = false;
        return one;
    }

    fn dayChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        p.planner.showDay(p.calendar.date orelse return);
        p.update() catch |err| app.fail(err);
    }
    fn daysChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        p.showDays(p.calendar.date orelse p.planner.first);
        p.update() catch |err| app.fail(err);
    }

    fn keyOf(p: *const Plan, i: usize) Told.Key {
        if (p.todoAt(i)) |todo| return .{ .uid = todo.task.uid, .is_task = true, .other = todo.task.other };
        const e = p.list.items[i].event;
        return .{ .uid = e.uid, .is_task = false, .occurrence = e.occurrence };
    }
    /// Something begins soon. Usually this is only one.
    fn remind(context: ?*anyopaque, due: []const calendar.Reminders.Due) void {
        from(context.?).tell(due) catch |err| app.fail(err);
    }
    fn tell(p: *Plan, due: []const calendar.Reminders.Due) !void {
        // Together with those that the user has not answered yet.
        if (!p.message.isOpen()) p.told.clearRetainingCapacity();
        for (due) |d| {
            const key = p.keyOf(d.entry);
            for (p.told.items, 0..) |t, i| if (t.of.eql(key)) {
                _ = p.told.orderedRemove(i);
                break;
            };
            try p.told.append(p.arena, .{ .of = key, .due = d });
        }
        var text: std.Io.Writer.Allocating = .init(app.gpa);
        defer text.deinit();
        for (p.told.items) |t| {
            const i = p.find(t.of) orelse continue;
            const e = try entry(p, i);
            const start = t.due.start;
            var date: [10]u8 = undefined;
            var time: [11]u8 = undefined;
            const separator = if (text.written().len == 0) "" else "; ";
            const what = if (t.of.is_task and p.todoAt(i).?.task.due != null) ", due" else ":";
            text.writer.print("{s}{s}{s} {s}", .{ separator, e.name, what, start.date.write(&date) }) catch return error.OutOfMemory;
            if (!t.due.all_day) text.writer.print(" {s}", .{start.time.write(&time, false)}) catch return error.OutOfMemory;
            if (0 < e.place.len) text.writer.print(", {s}", .{e.place}) catch return error.OutOfMemory;
        }
        try p.message.open(text.written(), .{ .buttons = &reminder_buttons });
    }
    /// It may be gone, or in another place in the list.
    fn find(p: *const Plan, key: Told.Key) ?usize {
        return for (0..p.list.items.len + p.tasks.items.len) |i| {
            if (key.eql(p.keyOf(i))) break i;
        } else null;
    }
    fn messageClosed(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        const chosen = p.message.chosen orelse return;
        if (chosen == 0) {
            // The last one, as only one can be selected.
            const last = p.told.items[p.told.items.len - 1];
            if (p.find(last.of)) |i| {
                if (last.of.is_task) p.chooseTask(i - p.list.items.len);
                p.showDays(last.due.start.date);
                p.planner.setCurrent(i);
                p.planner.show(i);
            }
        } else for (p.told.items) |t| {
            const again = p.reminders.again(t.due, 5);
            if (p.find(t.of)) |i| if (p.todoAt(i)) |todo| {
                todo.again = again;
            } else {
                p.list.items[i].again = again;
            };
        }
        // The reminders get to know it here, too.
        p.update() catch |err| app.fail(err);
    }

    /// As many as the menu says, with this one.
    fn showDays(p: *Plan, day: Date) void {
        const i = p.days.value() orelse 2;
        p.planner.kind = if (i == 3) .month else if (3 < i) .agenda else .days;
        p.planner.shows_empty_days = i == 5;
        if (i < 3) p.planner.days = ([_]u8{ 1, 3, 7 })[i];
        p.planner.entriesChanged();
        p.planner.showDay(day);
        p.calendar.setDate(day);
    }

    fn zoneChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        // Not while the user is still typing.
        const zone = p.zone.value();
        if (zone == null and !p.zone.isEmpty()) return;
        p.planner.zone = zone;
        p.planner.entriesChanged();
        p.update() catch |err| app.fail(err);
    }

    fn repeatChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        const i = p.planner.current orelse return;
        // That of a task is in its form.
        if (p.todoAt(i) != null) return;
        p.list.items[i].event.repeat = p.repeats.value();
        p.planner.entriesChanged();
        p.update() catch |err| app.fail(err);
    }

    /// The other widgets show the same as the planner.
    fn update(p: *Plan) !void {
        // Also if only the days have changed, but it does not take long.
        if (p.reminders.source != null) try p.reminders.entriesChanged();
        var shown = p.planner.shownDays();
        // Without the days of other months around it.
        if (p.planner.kind == .month) {
            const start = p.planner.shownMonth();
            shown = .init(start, start.addDays(Date.daysIn(start.year, start.month) - 1).?);
        }
        if (p.calendar.date) |date| if (!shown.contains(date)) p.calendar.setDate(shown.first);
        // Only when the planner has turned, as the user may be looking at another month there.
        if (!std.meta.eql(p.shown, @as(?Date.Period, shown))) {
            p.shown = shown;
            const page = p.calendar.page;
            const start = Date.init(page.year, page.month, 1).?;
            const end = Date.init(page.year, page.month, Date.daysIn(page.year, page.month)).?;
            // It may already show some of these days.
            if (end.before(shown.first) or shown.last.before(start)) p.calendar.showMonth(shown.first);
        }
        var buffer: [100]u8 = undefined;
        const month = shown.first.month;
        const name = flitz.Calendar.month_names[month - 1];
        const title = if (p.planner.kind == .month)
            std.fmt.bufPrint(&buffer, "{s} {d}", .{ name, shown.first.year })
        else
            std.fmt.bufPrint(&buffer, "{s} {d}, week {d}", .{ name, shown.first.year, shown.first.week() });
        try p.title.copyLabel(title catch unreachable);
        const i = p.planner.current orelse {
            try p.repeats.setValue(null);
            p.repeats.group.widget.deactivate();
            return p.about.setText("");
        };
        if (p.todoAt(i)) |todo| {
            try p.repeats.setValue(null);
            p.repeats.group.widget.deactivate();
            const e = todo.task.entry(null);
            var at = e.start;
            if (p.planner.occurrence) |day| at.date = day;
            if (e.zone) |zone| if (!e.all_day) {
                at = zone.convert(at, p.planner.shownZone()) orelse at;
            };
            var date: [10]u8 = undefined;
            var time: [11]u8 = undefined;
            return p.about.setText(std.fmt.bufPrint(&buffer, "{s} {s} {s}", .{
                if (todo.task.due == null) "From" else "Due", at.date.write(&date), if (e.all_day) "" else at.time.write(&time, false),
            }) catch "");
        }
        var a = p.list.items[i].event;
        if (p.planner.occurrence) |day| {
            a.end.date = a.end.date.addDays(day.number() - a.start.date.number()) orelse return;
            a.start.date = day;
        }
        if (a.zone) |zone| if (!a.all_day) {
            a.start = zone.convert(a.start, p.planner.shownZone()) orelse a.start;
            a.end = zone.convert(a.end, p.planner.shownZone()) orelse a.end;
        };
        p.repeats.group.widget.activate();
        // The days are those of the entry itself, wherever it is shown.
        try p.repeats.setFirst(p.list.items[i].event.start.date);
        try p.repeats.setValue(a.repeat);
        var one: [23]u8 = undefined;
        if (a.all_day) {
            const last = a.end.date.addDays(-1) orelse return;
            return p.about.setText(Date.Period.init(a.start.date, last).write(&one));
        }
        var other: [11]u8 = undefined;
        const minutes = @divTrunc(a.end.number() - a.start.number(), 60);
        try p.about.setText(std.fmt.bufPrint(&buffer, "{s} {s}, {d}:{d:0>2} h", .{
            a.start.date.write(one[0..10]), a.start.time.write(&other, false), @as(u64, @intCast(@divTrunc(minutes, 60))), @as(u64, @intCast(@mod(minutes, 60))),
        }) catch "");
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    var zones: calendar.ZoneList = .init(process.gpa, process.io);
    defer zones.deinit();
    if (!common.isPicture()) _ = try zones.addSystem();
    // For systems without a list. Those that are there already stay as they are.
    try zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
    try zones.add("America/New_York", "United States", "EST5EDT,M3.2.0,M11.1.0");
    try zones.add("Asia/Tokyo", "Japan", "JST-9");
    const window: *flitz.Window = try .create(0, 0, "planner");
    defer window.destroy();
    const g = &window.group;
    var plan: Plan = .{
        .arena = process.arena.allocator(),
        .planner = try .create(g, .{}, ""),
        .calendar = try .create(g, .{}, ""),
        .title = try .createLabel(g, ""),
        .about = try .createOutput(g, .{}, ""),
        .repeats = try .create(g, .{}, ""),
        .days = try .create(.choice, g, .{}, ""),
        .zone = try .create(g, .{}, "&Time zone", &zones),
        .zones = &zones,
        .task_list = try .create(g, .{}, "Tas&ks"),
        .new_task = try .create(g, .{}, ""),
        .task_item = undefined,
        .message = try .create(g, .{}),
        .reminders = .init(Plan.remind, null),
    };
    plan.reminders.context = &plan;
    defer plan.reminders.deinit();
    plan.message.group.widget.setCallback(Plan.messageClosed, &plan);
    const pattern: *flitz.Item = try .create(g, "", null);
    defer pattern.widget.destroy();
    g.remove(&pattern.widget);
    plan.task_item = &pattern.widget;
    plan.task_list.source = .{ .context = &plan, .vtable = &Plan.task_vtable, .flat = true };
    plan.task_list.group.widget.flags.align_top = true;
    plan.task_list.group.widget.flags.align_left = true;
    plan.task_list.rows = 6;
    plan.task_list.dragging = .{ .context = &plan, .start = Plan.startDrag };
    plan.task_list.group.widget.dropping = .{ .context = &plan, .accepts = Plan.acceptsTask, .drop = Plan.dropTask };
    plan.calendar.receiving = .{ .context = &plan, .accepts = Plan.acceptsOnDay, .receive = Plan.dropOnDay };
    plan.planner.dragging = .{ .context = &plan, .start = Plan.startDragOut };
    plan.task_list.group.widget.setCallback(Plan.listChosen, &plan);
    plan.new_task.widget.tooltip = "Type a new task, and press enter.";
    plan.new_task.widget.when = .{ .enter_key = true };
    plan.new_task.widget.setCallback(Plan.taskTyped, &plan);
    const open: *flitz.Button = try .create(g, .{}, "&Open\u{2026}");
    open.widget.setCallback(Plan.openChosen, &plan);
    const save: *flitz.Button = try .create(g, .{}, "&Save\u{2026}");
    save.widget.setCallback(Plan.saveChosen, &plan);
    plan.zone.group.widget.flags = .{ .align_top = true, .align_left = true, .tab_to_focus = true };
    plan.zone.group.widget.tooltip = "Type a city or a country. If this is empty it is your own time zone.";
    plan.zone.group.widget.setCallback(Plan.zoneChosen, &plan);
    // Always the same picture.
    if (common.isPicture()) {
        try plan.zone.setValue("Europe/Berlin");
        plan.planner.zone = plan.zone.value();
        plan.zone.here = plan.planner.zone.?;
        plan.zone.now = .{ .date = Date.init(2026, 12, 23).?, .time = .{ .hour = 10, .minute = 20 } };
        const time: Moment = .{ .date = Date.init(2026, 12, 23).?, .time = .{ .hour = 11, .minute = 20 } };
        plan.planner.now = time;
        plan.calendar.today = time.date;
        plan.planner.showDay(time.date);
    }
    for ([_][]const u8{ "One day", "Three days", "A week", "A month", "An agenda", "Agenda, all days" }) |name| _ = try plan.days.add(name, null, null);
    plan.days.setValue(2);
    plan.planner.shows_weeks = true;
    plan.days.widget().setCallback(Plan.daysChosen, &plan);

    plan.repeats.group.widget.setCallback(Plan.repeatChosen, &plan);

    try plan.put(0, 9, 0, 60, "Planning", 0);
    try plan.put(0, 9, 30, 90, "Call with the printer", 1);
    try plan.put(0, 13, 0, 45, "Lunch with Kim", 2);
    try plan.put(1, 10, 0, 150, "Workshop on layouts and the metrics of fonts", 0);
    try plan.put(0, 8, 30, 15, "Stand-up", 3);
    plan.newest().repeat = .{ .every = .week, .weekdays = calendar.Repeat.workdays };
    try plan.put(2, 11, 0, 120, "Dentist", 2);
    try plan.put(3, 14, 0, 90, "Review", 1);
    try plan.put(3, 14, 0, 30, "Backup", 3);
    try plan.put(3, 14, 45, 60, "Questions", 0);
    plan.newest().place = "Room 2";
    plan.newest().about = "What is still open from last week.";
    // At this time in Tokyo, wherever the user is.
    try plan.put(4, 18, 0, 45, "Call with Tokyo", 1);
    plan.newest().zone = zones.get(zones.indexOf("Asia/Tokyo").?);
    // It goes on in the next day.
    try plan.put(4, 15, 0, 11 * 60, "Night shift", 3);
    try plan.putDays(-2, 4, "Kim is away", 2);
    try plan.putDays(3, 3, "Holidays", 1);
    try plan.putDays(1, 1, "Birthday", 3);
    try plan.addTask("Water the plants", null);
    try plan.addTask("Book a room", plan.planner.first.addDays(3));
    try plan.addTask("Send the invitations", plan.planner.first.addDays(1));
    plan.tasks.items[0].task.setDone(app.io, true);
    for (plan.tasks.items) |*t| if (std.mem.startsWith(u8, t.task.name, "Water")) {
        t.task.due = .{ .date = plan.planner.first.addDays(2).? };
        t.task.all_day = true;
        t.task.repeat = .{ .every = .day, .interval = 3 };
    };
    plan.sortTasks();
    if (!common.isPicture()) {
        // The program tells it when the next minute begins.
        const now: Moment = .now();
        const soon = Moment.fromNumber(@divFloor(now.number(), 60) * 60 + 6 * 60).?;
        try plan.append(.{ .start = soon, .end = soon.addMinutes(15).?, .name = "A short break", .color = colors[1], .reminders = &.{5} }, 1);
        try plan.addTask("Call the caf\u{e9}", null);
        for (plan.tasks.items) |*t| if (std.mem.startsWith(u8, t.task.name, "Call")) {
            t.task.due = soon.addMinutes(10);
            t.task.reminders = &.{15};
        };
        plan.sortTasks();
        try plan.reminders.setSource(.{ .context = &plan, .vtable = &Plan.vtable });
    }
    plan.planner.all_day_row = true;
    plan.planner.setSource(.{ .context = &plan, .vtable = &Plan.vtable });
    plan.planner.group.widget.setCallback(Plan.planned, &plan);
    plan.calendar.widget.setCallback(Plan.dayChosen, &plan);
    if (common.isPicture()) plan.planner.setCurrent(4);
    try plan.update();

    // Room for the longest text, whatever the font is.
    plan.about.columns = 24;
    try g.setLayout(column(&.{ fixed(plan.message), grow(row(&.{
        fixed(column(&.{ fixed(plan.title), fixed(plan.calendar), fixed(plan.days), fixed(plan.zone), fixed(plan.about), fixed(plan.repeats), grow(plan.task_list), fixed(plan.new_task), fixed(row(&.{ grow(open), grow(save) })) })),
        grow(plan.planner),
    })) }), .{});
    // The window has room for the bar with a reminder and for all about what repeats from the start, or it would grow when these
    // appear. Until then the list of the tasks has it.
    try plan.message.open("", .{ .buttons = &reminder_buttons });
    // One of the longest texts for a day in a year.
    try plan.repeats.setFirst(Date.init(2026, 9, 23).?);
    var room: flitz.Widget.Size = .{ .w = 0, .h = 0 };
    for ([_]calendar.Repeat{ .{ .every = .week }, .{ .every = .month }, .{ .every = .year } }) |repeat| {
        try plan.repeats.setValue(repeat);
        const size = try window.widget().measure();
        room = .{ .w = @max(room.w, size.w), .h = @max(room.h, size.h) };
    }
    window.widget().resize(.sized(room.w, room.h));
    plan.message.close();
    try plan.update();
    try common.run(window);
}
