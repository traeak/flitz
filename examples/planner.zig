// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A week with appointments. Drag over an empty place to add one, drag one to move it, and drag its edges to make it longer
//! or shorter. The row above the hours is for whole days, and things can be dragged there and back. F2 or a double click
//! changes the name, and Delete removes it. In a month or an agenda a click on a day shows only that one.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const Date = flitz.Date;
const Moment = flitz.Moment;
const Planner = flitz.Planner;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const Appointment = struct { start: Moment, end: Moment, name: []const u8, color: flitz.Color, all_day: bool = false, repeat: ?flitz.Repeat = null, zone: ?*const flitz.Zone = null };
const colors = [_]flitz.Color{ .rgb(0x3b, 0x74, 0xc4), .rgb(0x4a, 0x9a, 0x55), .rgb(0xc4, 0x8a, 0x2a), .rgb(0xa8, 0x4a, 0x8c) };

/// All that is planned, and the widgets that show it.
const Plan = struct {
    arena: std.mem.Allocator,
    list: std.ArrayList(Appointment) = .empty,
    planner: *Planner,
    calendar: *flitz.Calendar,
    title: *flitz.Widget,
    about: *flitz.Input,
    repeats: *flitz.Menu,
    days: *flitz.Menu,
    zone: *flitz.ZoneInput,

    fn from(context: *anyopaque) *Plan {
        return @ptrCast(@alignCast(context));
    }
    fn count(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn entry(context: *anyopaque, i: usize) error{OutOfMemory}!Planner.Entry {
        const a = from(context).list.items[i];
        return .{ .start = a.start, .end = a.end, .name = a.name, .color = a.color, .all_day = a.all_day, .repeat = a.repeat, .zone = a.zone };
    }
    fn add(context: *anyopaque, when: Planner.When) error{OutOfMemory}!?usize {
        const p = from(context);
        try p.list.append(p.arena, .{
            .start = when.start,
            .end = when.end,
            .all_day = when.all_day,
            .name = "New",
            .color = colors[p.list.items.len % colors.len],
            .zone = p.planner.zone,
        });
        return p.list.items.len - 1;
    }
    fn change(context: *anyopaque, i: usize, when: Planner.When) error{OutOfMemory}!?usize {
        const p = from(context);
        const a = &p.list.items[i];
        if (a.repeat != null) switch (which("Change", a.name)) {
            .none => return null,
            .one => {
                try p.leaveOut(a, when.occurrence.?);
                var new = a.*;
                new.start = when.start;
                new.end = when.end;
                new.all_day = when.all_day;
                new.repeat = null;
                try p.list.append(p.arena, new);
                return p.list.items.len - 1;
            },
            .all => {
                // As much later as this one, from the first time on.
                const by = when.start.date.number() - when.occurrence.?.number();
                const start: Moment = .{ .date = a.start.date.addDays(by) orelse return null, .time = when.start.time };
                a.end = start.addMinutes(@divTrunc(when.end.number() - when.start.number(), 60)) orelse return null;
                a.start = start;
                a.all_day = when.all_day;
                const except = try p.arena.dupe(Date, a.repeat.?.except);
                for (except) |*d| d.* = d.addDays(by) orelse d.*;
                a.repeat = a.repeat.?.shifted(by);
                a.repeat.?.except = except;
                return i;
            },
        };
        a.start = when.start;
        a.end = when.end;
        a.all_day = when.all_day;
        return i;
    }
    fn remove(context: *anyopaque, i: usize, occurrence: ?Date) error{OutOfMemory}!bool {
        const p = from(context);
        const a = &p.list.items[i];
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

    fn leaveOut(p: *Plan, a: *Appointment, day: Date) !void {
        a.repeat.?.except = try std.mem.concat(p.arena, Date, &.{ a.repeat.?.except, &.{day} });
    }

    /// Asks if this is for one of those that repeat, or for all.
    fn which(comptime what: []const u8, name: []const u8) enum { none, one, all } {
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
        p.list.items[i].name = try p.arena.dupe(u8, text);
        return true;
    }
    const vtable: Planner.Source.VTable = .{ .count = count, .entry = entry, .add = add, .change = change, .remove = remove, .rename = rename };

    /// So many days after the first one that is shown.
    fn put(p: *Plan, day: i32, from_hour: u32, from_minute: u32, minutes: i64, name: []const u8, color: usize) !void {
        const start: Moment = .{ .date = p.planner.first.addDays(day) orelse return, .time = .{ .hour = from_hour, .minute = from_minute } };
        try p.list.append(p.arena, .{ .start = start, .end = start.addMinutes(minutes) orelse return, .name = name, .color = colors[color] });
    }

    /// For whole days.
    fn putDays(p: *Plan, day: i32, days: i32, name: []const u8, color: usize) !void {
        const start = p.planner.first.addDays(day) orelse return;
        const end = start.addDays(days) orelse return;
        try p.list.append(p.arena, .{ .start = .{ .date = start }, .end = .{ .date = end }, .name = name, .color = colors[color], .all_day = true });
    }

    fn planned(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        if (p.planner.reason == .activated) if (p.planner.current) |i| {
            _ = p.planner.startRename(i) catch |err| app.fail(err);
        };
        if (p.planner.reason == .day) {
            p.days.setValue(0);
            p.showDays(p.planner.chosen_day.?);
        }
        p.update() catch |err| app.fail(err);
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

    /// As many as the menu says, with this one.
    fn showDays(p: *Plan, day: Date) void {
        const i = p.days.value() orelse 2;
        p.planner.kind = if (i == 3) .month else if (i == 4) .agenda else .days;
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

    const Choice = struct { []const u8, ?flitz.Repeat };
    const choices = [_]Choice{
        .{ "Once", null },
        .{ "Every day", .{ .every = .day } },
        .{ "From Monday to Friday", .{ .every = .week, .weekdays = flitz.Repeat.workdays } },
        .{ "Every week", .{ .every = .week } },
        .{ "Every other week", .{ .every = .week, .interval = 2 } },
        .{ "Every month", .{ .every = .month } },
        .{ "Same weekday each month", .{ .every = .month, .by_weekday = true } },
        .{ "Every year", .{ .every = .year } },
    };

    fn repeatChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        const p = from(data.?);
        const i = p.planner.current orelse return;
        p.list.items[i].repeat = choices[p.repeats.value() orelse return][1];
        p.planner.entriesChanged();
        p.update() catch |err| app.fail(err);
    }

    /// Without what was left out, which no choice has.
    fn choiceOf(repeat: ?flitz.Repeat) ?usize {
        const r = repeat orelse return 0;
        for (choices[1..], 1..) |c, i| {
            const o = c[1].?;
            if (o.every == r.every and o.interval == r.interval and o.by_weekday == r.by_weekday and o.weekdays.eql(r.weekdays)) return i;
        }
        // Such as from Tuesday to Saturday, after moving it.
        return null;
    }

    /// The other widgets show the same as the planner.
    fn update(p: *Plan) !void {
        var shown = p.planner.shownDays();
        // Without the days of other months around it.
        if (p.planner.kind == .month) {
            const start = p.planner.shownMonth();
            shown = .init(start, start.addDays(Date.daysIn(start.year, start.month) - 1).?);
        }
        const date = p.calendar.date orelse shown.first;
        if (!shown.contains(date)) p.calendar.setDate(shown.first);
        var buffer: [100]u8 = undefined;
        const month = shown.first.month;
        const name = flitz.Calendar.month_names[month - 1];
        const title = if (p.planner.kind == .month)
            std.fmt.bufPrint(&buffer, "{s} {d}", .{ name, shown.first.year })
        else
            std.fmt.bufPrint(&buffer, "{s} {d}, week {d}", .{ name, shown.first.year, shown.first.week() });
        try p.title.copyLabel(title catch unreachable);
        const i = p.planner.current orelse {
            p.repeats.widget().deactivate();
            return p.about.setText("");
        };
        var a = p.list.items[i];
        if (p.planner.occurrence) |day| {
            a.end.date = a.end.date.addDays(day.number() - a.start.date.number()) orelse return;
            a.start.date = day;
        }
        if (a.zone) |zone| if (!a.all_day) {
            a.start = zone.convert(a.start, p.planner.shownZone()) orelse a.start;
            a.end = zone.convert(a.end, p.planner.shownZone()) orelse a.end;
        };
        p.repeats.widget().activate();
        p.repeats.setValue(choiceOf(a.repeat));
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
    var zones: flitz.ZoneList = .init(process.gpa, process.io);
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
        .repeats = try .create(.choice, g, .{}, ""),
        .days = try .create(.choice, g, .{}, ""),
        .zone = try .create(g, .{}, "&Time zone", &zones),
    };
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
    for ([_][]const u8{ "One day", "Three days", "A week", "A month", "An agenda" }) |name| _ = try plan.days.add(name, null, null);
    plan.days.setValue(2);
    plan.days.widget().setCallback(Plan.daysChosen, &plan);

    for (Plan.choices) |c| _ = try plan.repeats.add(c[0], null, null);
    plan.repeats.widget().setCallback(Plan.repeatChosen, &plan);

    try plan.put(0, 9, 0, 60, "Planning", 0);
    try plan.put(0, 9, 30, 90, "Call with the printer", 1);
    try plan.put(0, 13, 0, 45, "Lunch with Kim", 2);
    try plan.put(1, 10, 0, 150, "Workshop on layouts and the metrics of fonts", 0);
    try plan.put(0, 8, 30, 15, "Stand-up", 3);
    plan.list.items[plan.list.items.len - 1].repeat = .{ .every = .week, .weekdays = flitz.Repeat.workdays };
    try plan.put(2, 11, 0, 120, "Dentist", 2);
    try plan.put(3, 14, 0, 90, "Review", 1);
    try plan.put(3, 14, 0, 30, "Backup", 3);
    try plan.put(3, 14, 45, 60, "Questions", 0);
    // At this time in Tokyo, wherever the user is.
    try plan.put(4, 18, 0, 45, "Call with Tokyo", 1);
    plan.list.items[plan.list.items.len - 1].zone = zones.get(zones.indexOf("Asia/Tokyo").?);
    // It goes on in the next day.
    try plan.put(4, 15, 0, 11 * 60, "Night shift", 3);
    try plan.putDays(-2, 4, "Kim is away", 2);
    try plan.putDays(3, 3, "Holidays", 1);
    try plan.putDays(1, 1, "Birthday", 3);
    plan.planner.all_day_row = true;
    plan.planner.setSource(.{ .context = &plan, .vtable = &Plan.vtable });
    plan.planner.group.widget.setCallback(Plan.planned, &plan);
    plan.calendar.widget.setCallback(Plan.dayChosen, &plan);
    if (common.isPicture()) plan.planner.setCurrent(5);
    try plan.update();

    // Room for the longest text, whatever the font is.
    plan.about.columns = 24;
    try g.setLayout(row(&.{
        fixed(column(&.{ fixed(plan.title), fixed(plan.calendar), fixed(plan.days), fixed(plan.zone), fixed(plan.about), fixed(plan.repeats), grow(flitz.layout.space) })),
        grow(plan.planner),
    }), .{});
    try common.run(window);
}
