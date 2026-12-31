// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a month, for choosing a day, or all from one day to another. FLTK 2 has no such widget.

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Date = @import("Date.zig");
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const Window = @import("Window.zig");
const items = @import("items.zig");
const label_text = @import("label_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Calendar = @This();

const Error = Widget.Error;

/// The button color is behind the name of the month.
pub var default_style: Style = .{ .parent = &Style.default };

/// Change these for another language.
pub var month_names: [12][]const u8 = .{ "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December" };
/// From Monday on.
pub var day_names: [7][]const u8 = .{ "Mo", "Tu", "We", "Th", "Fr", "Sa", "Su" };
/// Where a week begins.
pub var first_day: Date.Weekday = .monday;

/// Which days can be chosen.
pub const Limits = struct {
    minimum: ?Date = null,
    maximum: ?Date = null,
    context: ?*anyopaque = null,
    /// If this day can be. Null is for all between the others.
    accepts: ?*const fn (?*anyopaque, Date) bool = null,

    pub fn allows(l: *const Limits, d: Date) bool {
        if (l.minimum) |m| if (d.before(m)) return false;
        if (l.maximum) |m| if (m.before(d)) return false;
        return if (l.accepts) |f| f(l.context, d) else true;
    }

    /// If its ends can be chosen, and unless it "crosses" also all between them.
    pub fn allowsPeriod(l: *const Limits, p: Date.Period, crosses_: bool) bool {
        if (!l.allows(p.first) or !l.allows(p.last)) return false;
        if (crosses_ or l.accepts == null) return true;
        var d = p.first;
        while (d.before(p.last)) {
            d = d.addDays(1) orelse return true;
            if (!l.allows(d)) return false;
        }
        return true;
    }
};

/// For what the user drags here from other widgets and programs, onto one of the days. That day is marked meanwhile, and holding it on an
/// arrow turns the page.
pub const Receiving = struct {
    context: ?*anyopaque = null,
    /// It was dropped on this day, see app.current.dragged_from and app.current.text. May destroy the calendar.
    receive: *const fn (?*anyopaque, *Calendar, Date) app.Error!void,
    /// If it can be, for a day within the limits. Null is for an arrow: if there can be such a day in other months. Must not change anything.
    accepts: *const fn (?*anyopaque, *Calendar, ?Date) bool,
};

/// How long the user has to hold something on an arrow before the page turns, and then for each further one. In seconds.
pub var turn_delay: f64 = 0.8;

const Page = struct {
    year: u16,
    month: u8,

    fn of(d: Date) Page {
        return .{ .year = d.year, .month = d.month };
    }
    fn first(p: Page) Date {
        return .{ .year = p.year, .month = p.month, .day = 1 };
    }
};

widget: Widget,
/// What is chosen, if anything. Call setDate() to change it. Of a period it is the end that was moved last.
date: ?Date = null,
/// Chooses all from one day to another. The user drags over them, or clicks on both ends. See period().
picks_period: bool = false,
/// If a period can go over days that cannot be chosen, such as weekends. Its ends are never such days.
crosses: bool = true,
/// The end of the period that stays when the other one is moved. Call setPeriod() to change it.
other: ?Date = null,
/// The user has clicked on one end of the period, and the next click is for the other one. Until then that is a period of
/// one day.
awaits_end: bool = false,
/// The month that is shown. Call showMonth() to change it.
page: Page,
limits: Limits = .{},
/// Has the numbers of the weeks at the side, by the rules of ISO.
shows_weeks: bool = false,
/// The day with a frame around it. Null for the one that it is now.
today: ?Date = null,
/// Before the user began to change it.
previous: State = .{},
held: Held = .nothing,
/// Where the period would end with a click here.
hover: ?Date = null,
popup: ?*Popup = null,
receiving: ?Receiving = null,
/// Where something would be dropped.
landing: ?Date = null,
/// What the arrow below that does. While it is not 0 there is a timeout.
turns: i32 = 0,

const State = struct { date: ?Date = null, other: ?Date = null, awaits_end: bool = false };

/// What the mouse button went down on. It is an end if it moves the one of a period that is there already.
const Held = enum { nothing, day, end, canceled };

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user chooses a day. With picks_period also when only the first one is chosen.
pub fn create(group: *Group, rect: Rectangle, label: []const u8) Error!*Calendar {
    const k = try app.gpa.create(Calendar);
    k.* = .{ .page = .of(.today()), .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .release = true },
        .flags = .{ .align_bottom = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer k.widget.destroy();
    try group.add(&k.widget);
    return k;
}

fn from(w: *Widget) *Calendar {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const k = from(w);
    w.deinit();
    app.gpa.destroy(k);
}

/// Also shows its month. It need not be within the limits. Does not call back.
pub fn setDate(k: *Calendar, to: ?Date) void {
    k.set(to);
    if (to) |d| k.showMonth(d);
}

/// In any order, and also shows the month of the second one. They need not be within the limits. Does not call back.
pub fn setPeriod(k: *Calendar, start: Date, end: Date) void {
    k.put(end, start);
    k.showMonth(end);
}

/// Null if nothing is chosen. Without picks_period it has one day.
pub fn period(k: *const Calendar) ?Date.Period {
    const d = k.date orelse return null;
    return .init(if (k.picks_period) k.other orelse d else d, d);
}

/// Shows the month that this day is in.
pub fn showMonth(k: *Calendar, d: Date) void {
    if (std.meta.eql(k.page, Page.of(d))) return;
    k.page = .of(d);
    k.widget.redraw();
}

fn set(k: *Calendar, to: ?Date) void {
    k.put(to, to);
}

fn put(k: *Calendar, to: ?Date, other: ?Date) void {
    k.widget.flags.changed = false;
    k.setAwaits(false);
    if (std.meta.eql(k.date, to) and std.meta.eql(k.other, other)) return;
    k.date = to;
    k.other = other;
    k.widget.redraw();
}

fn setAwaits(k: *Calendar, on: bool) void {
    k.awaits_end = on;
    k.setHover(null);
}

fn setHover(k: *Calendar, to: ?Date) void {
    if (std.meta.eql(k.hover, to)) return;
    k.hover = to;
    k.widget.redraw();
}

fn state(k: *const Calendar) State {
    return .{ .date = k.date, .other = k.other, .awaits_end = k.awaits_end };
}

/// How far a period from "start" can go in the direction of this day.
fn reach(k: *const Calendar, start: Date, to: Date) Date {
    if (!k.picks_period or k.crosses) return to;
    var d = start;
    while (!d.eql(to)) {
        const next = d.addDays(if (to.before(start)) -1 else 1) orelse break;
        if (!k.limits.allows(next)) break;
        d = next;
    }
    return d;
}

fn turnPage(k: *Calendar, months: i32) void {
    k.showMonth(k.page.first().addMonths(months) orelse return);
}

const weeks = 6;

/// All cells have the same size. The first row has the month, the second one the days of the week.
const Grid = struct {
    k: *const Calendar,
    all: Rectangle,
    w: i32,
    h: i32,
    columns: i32,
    /// In the first cell of the first week.
    start: i32,

    fn init(k: *const Calendar) ?Grid {
        const w = &k.widget;
        const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
        const columns: i32 = if (k.shows_weeks) 8 else 7;
        const cw = @divFloor(r.w, columns);
        const ch = @divFloor(r.h, weeks + 2);
        if (cw < 1 or ch < 1) return null;
        const first = k.page.first();
        const before = @mod(@as(i32, @backingInt(first.weekday())) - @backingInt(first_day), 7);
        return .{
            .k = k,
            .all = .init(r.x + @divTrunc(r.w - cw * columns, 2), r.y + @divTrunc(r.h - ch * (weeks + 2), 2), cw * columns, ch * (weeks + 2)),
            .w = cw,
            .h = ch,
            .columns = columns,
            .start = first.number() - before,
        };
    }

    /// Columns are counted from where one begins to read.
    fn cell(g: *const Grid, column: i32, row: i32) Rectangle {
        return Widget.placedIn(.init(g.all.x + column * g.w, g.all.y + row * g.h, g.w, g.h), g.all);
    }

    fn title(g: *const Grid) Rectangle {
        return .init(g.all.x + 2 * g.w, g.all.y, g.all.w - 4 * g.w, g.h);
    }

    /// The column of the first day.
    fn side(g: *const Grid) i32 {
        return g.columns - 7;
    }

    fn day(g: *const Grid, column: i32, week: i32) ?Date {
        return .fromNumber(g.start + 7 * week + column);
    }

    const Part = union(enum) { nothing, title, months: i32, day: Date };

    fn atMouse(g: *const Grid) Part {
        if (!g.all.contains(app.current.x, app.current.y)) return .nothing;
        const shown = @divFloor(app.current.x - g.all.x, g.w);
        const column = if (app.right_to_left) g.columns - 1 - shown else shown;
        const row = @divFloor(app.current.y - g.all.y, g.h);
        if (row == 0) {
            if (column == 0) return .{ .months = -12 };
            if (column == 1) return .{ .months = -1 };
            if (column == g.columns - 2) return .{ .months = 1 };
            return if (column == g.columns - 1) .{ .months = 12 } else .title;
        }
        if (row == 1 or column < g.side()) return .nothing;
        return .{ .day = g.day(column - g.side(), row - 2) orelse return .nothing };
    }
};

fn partAtMouse(k: *const Calendar) Grid.Part {
    const g = Grid.init(k) orelse return .nothing;
    return g.atMouse();
}

/// Null if there is none, or if it cannot be chosen.
fn dayAtMouse(k: *const Calendar) ?Date {
    return switch (k.partAtMouse()) {
        .day => |d| if (k.limits.allows(d)) d else null,
        else => null,
    };
}

/// This one, or the next one in this direction that can be chosen. Not more than some years away.
fn allowed(k: *const Calendar, start: Date, backwards: bool) ?Date {
    var d = start;
    if (k.limits.minimum) |m| if (d.before(m)) {
        if (backwards) return null;
        d = m;
    };
    if (k.limits.maximum) |m| if (m.before(d)) {
        if (!backwards) return null;
        d = m;
    };
    for (0..3 * 366) |_| {
        if (k.limits.allows(d)) return d;
        d = d.addDays(if (backwards) -1 else 1) orelse return null;
    }
    return null;
}

/// Null if the key does something else. It may be the same day as before.
fn keyTarget(k: *const Calendar) ?Date {
    const now = k.today orelse Date.today();
    const old = k.date orelse {
        switch (app.current.key) {
            .left, .right, .up, .down, .home, .end, .page_up, .page_down => {},
            else => return null,
        }
        // Begins where the user looks.
        const start = if (std.meta.eql(k.page, Page.of(now))) now else k.page.first();
        return k.allowed(start, false) orelse k.allowed(start, true);
    };
    // Shift moves the end of a period.
    const m = app.current.modifiers;
    const months: i32 = if (m.ctrl or (m.shift and !k.picks_period)) 12 else 1;
    const to: ?Date, const backwards = switch (app.readingKey()) {
        .left => .{ old.addDays(-1), true },
        .right => .{ old.addDays(1), false },
        .up => .{ old.addDays(-7), true },
        .down => .{ old.addDays(7), false },
        .home => .{ Page.of(old).first(), false },
        .end => .{ .init(old.year, old.month, Date.daysIn(old.year, old.month)), true },
        .page_up => .{ old.addMonths(-months), true },
        .page_down => .{ old.addMonths(months), false },
        else => return null,
    };
    const near = to orelse return old;
    if (k.allowed(near, backwards)) |d| return d;
    // A whole month may go too far, where some days would still do.
    return k.allowed(near, !backwards) orelse old;
}

/// "other" is the end that stays, or the same day. This may call back, so do nothing after it.
fn change(k: *Calendar, wanted: Date, other: Date, held: bool) void {
    const to = k.reach(other, wanted);
    const same = std.meta.eql(k.date, @as(?Date, to)) and std.meta.eql(k.other, @as(?Date, other));
    if (!held) k.showMonth(to);
    if (same) return k.setAwaits(false);
    k.put(to, other);
    const w = &k.widget;
    if (w.when.changed or (w.when.release and !held)) return w.doCallback();
    w.flags.changed = true;
}

/// Something is dragged over it. False if it cannot be dropped, except on an arrow.
fn offer(k: *Calendar) Error!bool {
    const r = k.receiving orelse return false;
    var day: ?Date = null;
    var turns: i32 = 0;
    switch (k.partAtMouse()) {
        .day => |d| if (k.limits.allows(d) and r.accepts(r.context, k, d)) {
            day = d;
        },
        .months => |n| if (r.accepts(r.context, k, null)) {
            turns = n;
        },
        .title, .nothing => {},
    }
    try k.setLanding(day, turns);
    return day != null or turns != 0;
}

fn setLanding(k: *Calendar, day: ?Date, turns: i32) Error!void {
    const w = &k.widget;
    if (!std.meta.eql(k.landing, day)) w.redraw();
    k.landing = day;
    if (k.turns == turns) return;
    if (k.turns != 0) w.removeTimeout();
    k.turns = 0;
    if (turns == 0) return;
    try w.addTimeout(turn_delay);
    k.turns = turns;
}

fn wheel(k: *Calendar) bool {
    const by = if (app.current.dy != 0) app.current.dy else app.current.dx;
    if (by == 0) return false;
    k.turnPage(if (by < 0) -1 else 1);
    if (k.awaits_end) k.setHover(k.dayAtMouse());
    return true;
}

fn handle(w: *Widget, e: Event) bool {
    const k = from(w);
    const p = k.popup orelse return k.handleOwn(e);
    return if (k.picks_period) p.handlePeriod(k, e) else p.handle(k, e);
}

fn handleOwn(k: *Calendar, e: Event) bool {
    const w = &k.widget;
    switch (e) {
        .push => {
            if (w.isPushed()) return true;
            k.previous = k.state();
            k.held = .nothing;
            switch (k.partAtMouse()) {
                .months => |n| k.turnPage(n),
                .title => k.showMonth(k.today orelse .today()),
                .day => |d| {
                    const can = k.limits.allows(d);
                    // A period needs a first day.
                    if (!can and k.picks_period) return true;
                    const moves_end = k.picks_period and k.other != null and (k.awaits_end or app.current.modifiers.shift);
                    k.held = if (moves_end) .end else .day;
                    if (can) k.change(d, if (moves_end) k.other.? else d, true);
                },
                .nothing => {},
            }
        },
        // The page stays until the release, else other days would be below the mouse.
        .drag => if (k.held == .day or k.held == .end) if (k.dayAtMouse()) |d|
            k.change(d, if (k.picks_period) k.other orelse d else d, true),
        .cancel => {
            if (k.held != .day and k.held != .end) return false;
            k.held = .canceled;
            const old = k.previous;
            const is_other = !std.meta.eql(k.date, old.date) or !std.meta.eql(k.other, old.other);
            k.put(old.date, old.other);
            k.setAwaits(old.awaits_end);
            if (is_other and w.when.changed) w.doCallback();
        },
        .release => {
            if (w.isPushed()) return true;
            const held = k.held;
            k.held = .nothing;
            if (held == .canceled) return true;
            const is_other = !std.meta.eql(k.date, k.previous.date) or !std.meta.eql(k.other, k.previous.other);
            if (is_other) if (k.date) |d| k.showMonth(d);
            if (k.picks_period and held == .day) k.setAwaits(k.date != null and std.meta.eql(k.date, k.other));
            if (w.when.release and (is_other or w.when.not_changed)) {
                w.flags.changed = false;
                w.doCallback();
            }
        },
        .mouse_wheel => return k.wheel(),
        .key => switch (app.current.key) {
            .enter, .keypad_enter => {
                if (!w.when.enter_key or (!w.flags.changed and !w.when.not_changed)) return false;
                w.flags.changed = false;
                w.doCallback();
            },
            else => {
                const to = k.keyTarget() orelse return false;
                k.change(to, if (k.picks_period and app.current.modifiers.shift) k.other orelse to else to, false);
            },
        },
        .move => if (k.picks_period and k.awaits_end) k.setHover(k.dayAtMouse()) else return Widget.handleDefault(w, e),
        .leave => {
            k.setHover(null);
            return Widget.handleDefault(w, e);
        },
        .dnd_drag => return k.offer() catch |err| {
            app.fail(err);
            return false;
        },
        .dnd_leave => k.setLanding(null, 0) catch unreachable,
        .dnd_drop => {
            const d = k.landing orelse {
                k.setLanding(null, 0) catch unreachable;
                return false;
            };
            k.setLanding(null, 0) catch unreachable;
            const r = k.receiving orelse return false;
            r.receive(r.context, k, d) catch |err| app.fail(err);
        },
        .timeout => {
            if (k.turns == 0) return true;
            k.turnPage(k.turns);
            w.repeatTimeout(turn_delay) catch |err| {
                k.turns = 0;
                app.fail(err);
            };
        },
        .focus, .unfocus => w.redraw(),
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

fn measure(w: *const Widget) Error!Widget.Size {
    const k: *const Calendar = @alignCast(@fieldParentPtr("widget", w));
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    var cw: i32 = 0;
    var ch: i32 = 0;
    for (day_names ++ [_][]const u8{"30"}) |name| {
        const s = try label_text.measureWith(font, size, name, 0, .{ .raw_label = true });
        cw = @max(cw, s.w + 10);
        ch = @max(ch, s.h + 6);
    }
    const columns: i32 = if (k.shows_weeks) 8 else 7;
    for (month_names) |name| {
        var buffer: [100]u8 = undefined;
        const s = try label_text.measureWith(font.bold(), size, titleText(&buffer, name, 9999), 0, .{ .raw_label = true });
        // The arrows have two cells at each side.
        cw = @max(cw, @divFloor(s.w + 4 + columns - 5, columns - 4));
    }
    return .{ .w = columns * cw + 1000 - inside.w, .h = (weeks + 2) * ch + 1000 - inside.h };
}

fn titleText(buffer: []u8, name: []const u8, year: u16) []const u8 {
    return std.fmt.bufPrint(buffer, "{s} {d}", .{ name, year }) catch name;
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const k = from(w);
    w.flags.highlight = false;
    try w.drawBox(c);
    if (Grid.init(k)) |g| try k.drawGrid(c, &g);
    c.setStyle(w.style, w.flags);
    try w.style.get(.box).overlay(c, .sized(w.rect.w, w.rect.h));
}

fn drawGrid(k: *const Calendar, c: *Canvas, g: *const Grid) Error!void {
    const w = &k.widget;
    // The focus is only for the box.
    const flags = w.flags.without(.{ .focused = true });
    c.setStyle(w.style, flags);
    const line = c.color;
    const face = c.background;
    const pale = line.lerp(face, 0.6);
    const kind = w.style.get(.label_type);
    const raw: @TypeOf(w.flags) = .{ .raw_label = true };
    var buffer: [100]u8 = undefined;

    const button = w.style.get(.button_color);
    c.color = button;
    c.fillRect(.init(g.all.x, g.all.y, g.all.w, g.h));
    c.color = if (flags.inactive_r) pale else line.contrast(button);
    for ([_]i32{ 0, 1, g.columns - 2, g.columns - 1 }, [_]bool{ true, true, false, false }, [_]bool{ true, false, false, true }) |column, back, is_year| {
        const r = g.cell(column, 0);
        const arrow: items.Arrow = if (back != app.right_to_left) .left else .right;
        // Smaller than usual, so that two of them fit.
        const n = @min(@divTrunc(2 * g.h, 3), g.w);
        const a: Rectangle = .init(r.x + @divTrunc(r.w - n, 2), r.y + @divTrunc(r.h - n, 2), n, n);
        const apart = @divTrunc(n + 5, 6);
        if (is_year) {
            try items.drawArrow(c, a.moved(-apart, 0), arrow);
            try items.drawArrow(c, a.moved(apart, 0), arrow);
        } else try items.drawArrow(c, a, arrow);
    }
    const font = c.font;
    c.font = font.bold();
    try kind.draw(c, titleText(&buffer, month_names[k.page.month - 1], k.page.year), g.title(), raw);
    c.font = font;

    const side = g.side();
    for (0..7) |i| {
        c.color = pale;
        try kind.draw(c, day_names[(i + @backingInt(first_day)) % 7], g.cell(side + @as(i32, @intCast(i)), 1), raw);
    }
    const now = k.today orelse Date.today();
    const chosen = k.period();
    // What a click here would make of it.
    const offered: ?Date.Period = if (k.hover) |d| if (k.other) |start| .init(start, k.reach(start, d)) else null else null;
    for (0..weeks) |i| {
        const week: i32 = @intCast(i);
        if (0 < side) {
            // That of the Thursday, which there is in every row.
            const to_thursday = @mod(@as(i32, @backingInt(Date.Weekday.thursday)) - @backingInt(first_day), 7);
            c.color = pale;
            if (g.day(to_thursday, week)) |d| try kind.draw(c, std.fmt.bufPrint(&buffer, "{d}", .{d.week()}) catch unreachable, g.cell(0, week + 2), raw);
        }
        for (0..7) |j| {
            const column: i32 = @intCast(j);
            const d = g.day(column, week) orelse continue;
            const r = g.cell(side + column, week + 2);
            const is_chosen = if (chosen) |p| p.contains(d) else false;
            const is_end = is_chosen and (d.eql(chosen.?.first) or d.eql(chosen.?.last));
            const is_offered = if (offered) |p| p.contains(d) else false;
            const is_pale = !std.meta.eql(k.page, Page.of(d)) or !k.limits.allows(d) or flags.inactive_r;
            const lands = if (k.landing) |l| l.eql(d) else false;
            c.color = if (is_pale) pale else line;
            if (is_chosen or is_offered) {
                const color = w.style.get(.selection_color);
                const strong = if (flags.inactive_r) color.lerp(face, 0.5) else color;
                const below = if (is_end) strong else strong.lerp(face, if (is_chosen) 0.65 else 0.8);
                c.color = below;
                c.fillRect(r);
                const ink = if (is_end) w.style.get(.selection_text_color).contrast(below) else line.contrast(below);
                c.color = if (is_pale and !is_end) ink.lerp(below, 0.5) else ink;
            }
            try kind.draw(c, std.fmt.bufPrint(&buffer, "{d}", .{d.day}) catch unreachable, r, raw);
            if (lands) {
                // The day that is chosen can be seen below it.
                const wide = @max(1, w.scaled(2));
                c.color = if (is_end) line else w.style.get(.selection_color);
                c.fillRect(.init(r.x, r.y, r.w, wide));
                c.fillRect(.init(r.x, r.bottom() - wide, r.w, wide));
                c.fillRect(.init(r.x, r.y, wide, r.h));
                c.fillRect(.init(r.right() - wide, r.y, wide, r.h));
            } else if (d.eql(now)) c.strokeRect(r);
        }
    }
}

const Popup = struct {
    start: ?Date,
    chosen: bool = false,
    /// The button that opened it is still down.
    opening: bool,
    last_x: i32,
    last_y: i32,

    fn handle(p: *Popup, k: *Calendar, e: Event) bool {
        const w = &k.widget;
        switch (e) {
            .enter, .move, .drag => {
                const x = app.current.x_root;
                const y = app.current.y_root;
                // It did not move if the window opened below it.
                if (x == p.last_x and y == p.last_y) return true;
                p.last_x = x;
                p.last_y = y;
                k.set(k.dayAtMouse() orelse p.start);
            },
            .push => {
                p.opening = false;
                if (!Widget.eventInside(.sized(w.rect.w, w.rect.h))) app.exitModal() else switch (k.partAtMouse()) {
                    .months => |n| k.turnPage(n),
                    .title => k.showMonth(k.today orelse .today()),
                    .day => k.set(k.dayAtMouse() orelse p.start),
                    .nothing => {},
                }
            },
            .release => {
                const was_opening = p.opening;
                p.opening = false;
                if (app.current.buttons != 0 or (was_opening and app.current.is_click)) return true;
                if (k.dayAtMouse()) |d| {
                    k.set(d);
                    p.chosen = true;
                    app.exitModal();
                } else if (!Widget.eventInside(.sized(w.rect.w, w.rect.h))) app.exitModal();
            },
            .mouse_wheel => _ = k.wheel(),
            .key => switch (app.current.key) {
                .escape => app.exitModal(),
                .enter, .keypad_enter, .space => {
                    p.chosen = if (k.date) |d| k.limits.allows(d) else false;
                    app.exitModal();
                },
                else => if (k.keyTarget()) |d| {
                    k.setDate(d);
                    p.start = d;
                },
            },
            else => {},
        }
        return true;
    }

    /// Open until it has both ends. Until the first one is chosen it shows what was there before.
    fn handlePeriod(p: *Popup, k: *Calendar, e: Event) bool {
        const w = &k.widget;
        const is_held = k.held == .day or k.held == .end;
        switch (e) {
            .enter, .move => if (k.awaits_end) k.setHover(k.dayAtMouse()),
            .push => {
                p.opening = false;
                if (!is_held and !Widget.eventInside(.sized(w.rect.w, w.rect.h))) app.exitModal() else _ = k.handleOwn(e);
            },
            .release => {
                const was_opening = p.opening;
                p.opening = false;
                if (app.current.buttons != 0) return true;
                if (was_opening) {
                    if (app.current.is_click) return true;
                    if (k.dayAtMouse() == null) {
                        if (!Widget.eventInside(.sized(w.rect.w, w.rect.h))) app.exitModal();
                        return true;
                    }
                    // This is the first end.
                    _ = k.handleOwn(.push);
                    _ = k.handleOwn(.release);
                    return true;
                }
                _ = k.handleOwn(.release);
                if (is_held and !k.awaits_end) p.finish(k);
            },
            .key => switch (app.current.key) {
                .escape => if (!k.handleOwn(.cancel)) app.exitModal(),
                .enter, .keypad_enter, .space => p.finish(k),
                else => _ = k.handleOwn(e),
            },
            .drag, .mouse_wheel => _ = k.handleOwn(e),
            else => {},
        }
        return true;
    }

    fn finish(p: *Popup, k: *Calendar) void {
        p.chosen = if (k.period()) |v| k.limits.allowsPeriod(v, k.crosses) else false;
        app.exitModal();
    }
};

fn holds(w: *Widget, other: *const Widget) bool {
    if (w == other) return true;
    if (w.asGroup()) |g| for (g.children.items) |child| if (holds(child, other)) return true;
    return false;
}

/// Opens a calendar below this part of the widget, and waits. Null if the user did not choose a day, or if the
/// widget is gone.
pub fn ask(opener: *Widget, part: Rectangle, start: ?Date, limits: Limits) app.Error!?Date {
    const p = try open(opener, part, if (start) |d| .init(d, d) else null, limits, null) orelse return null;
    return p.first;
}

/// The same for all from one day to another. It stays open until both ends are chosen. See "crosses".
pub fn askPeriod(opener: *Widget, part: Rectangle, start: ?Date.Period, limits: Limits, crosses_: bool) app.Error!?Date.Period {
    return open(opener, part, start, limits, crosses_);
}

/// For one day if the last one is null.
fn open(opener: *Widget, part: Rectangle, start: ?Date.Period, limits: Limits, crosses_: ?bool) app.Error!?Date.Period {
    const parent = opener.topWindow() orelse return null;
    const handle_ = parent.handle orelse return null;
    var anchor = part;
    var up: ?*Widget = opener;
    while (up) |v| : (up = v.parentWidget()) anchor = anchor.moved(v.rect.x, v.rect.y);
    const window: *Window = try .create(1, 1, "");
    defer window.destroy();
    const k: *Calendar = try .create(&window.group, .{}, "");
    k.limits = limits;
    if (crosses_) |v| {
        k.picks_period = true;
        k.crosses = v;
    }
    // Nobody else hears of it.
    k.widget.when = .{};
    if (start) |s| {
        k.setPeriod(s.first, s.last);
        k.showMonth(s.first);
    }
    if (start == null) if (limits.maximum) |m| if (m.before(k.page.first())) k.showMonth(m);
    if (start == null) if (limits.minimum) |m| if (k.page.first().before(m)) k.showMonth(m);
    var p: Popup = .{
        .start = k.date,
        .opening = app.current.buttons != 0,
        .last_x = app.current.x_root,
        .last_y = app.current.y_root,
    };
    k.popup = &p;
    const size = try k.widget.measure();
    k.widget.rect = .sized(size.w, size.h);
    window.widget().rect = @import("Popup.zig").placeBeside(anchor, size);
    window.group.original_size = .sized(size.w, size.h);
    window.kind = .popup;
    window.placed = true;
    window.child_of = parent;
    window.limits = .{};
    try window.show();
    const saved = app.beginGrab(&k.widget, handle_);
    // It is closed together with its parent, if that goes away meanwhile.
    defer app.endGrab(if (window.isShown()) saved else null);
    while (!app.exitingModal() and window.isShown()) {
        try app.wait(null);
        if (window.isShown() and !holds(parent.widget(), opener)) return null;
    }
    return if (p.chosen and window.isShown()) k.period() else null;
}
