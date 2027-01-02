// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Runs the widgets without a display.

const std = @import("std");
const flitz = @import("flitz");
const calendar = @import("root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const expectText = testing.expectEqualStrings;
const expectEqualSlices = testing.expectEqualSlices;
const helpers = flitz.testing;
const Answer = helpers.Answer;
const Setup = helpers.Setup;
const day = helpers.day;
const destroyOther = helpers.destroyOther;
const firstInk = helpers.firstInk;
const hold = helpers.hold;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const timeOf = helpers.timeOf;
const tipText = helpers.tipText;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
var calls: u32 = 0;
fn countCall(_: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
}

test "the place and the text of an entry are in the tooltip of a planner" {
    var x: PlannerTest = undefined;
    try x.begin(false);
    defer x.finish();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    try x.put(21, "09:00", 21, "10:00", "Meeting");
    try x.put(22, "09:00", 22, "10:00", "Call");
    x.list.items[0].place = "Room 2";
    x.list.items[0].about = "One\nTwo";
    x.list.items[1].about = "Three";
    const p = x.at(21, "09:30");
    try moveTo(&x.s, x.window, p[0], p[1]);
    try app.wait(1);
    try expectText("Meeting\n09:00 - 10:00\nRoom 2\nOne\nTwo", tipText().?);
    const q = x.at(22, "09:30");
    try moveTo(&x.s, x.window, q[0], q[1]);
    try expectText("Call\n09:00 - 10:00\nThree", tipText().?);
    // Only the beginning of a long one, and no half characters.
    x.list.items[0].place = "";
    x.list.items[0].about = "1\n2\n3\n4\n5\n6\n7\n8\n9\n10";
    try moveTo(&x.s, x.window, p[0], p[1]);
    try expectText("Meeting\n09:00 - 10:00\n1\n2\n3\n4\n5\n6\n7\n8…", tipText().?);
    x.list.items[1].about = "a" ++ @as([600]u8, @bitCast(@as([300][2]u8, @splat("é".*))));
    try moveTo(&x.s, x.window, q[0], q[1]);
    try expect(std.mem.endsWith(u8, tipText().?, "éé…"));
    try expectEqual("Call\n09:00 - 10:00\na…".len + 400, tipText().?.len);
    // Nothing in them is a command.
    x.list.items[0].about = "Q&A with kim@bbc;";
    try moveTo(&x.s, x.window, p[0], p[1]);
    try expectText("Meeting\n09:00 - 10:00\nQ&&A with kim@@bbc;", tipText().?);
}

fn momentOf(d: i32, text: []const u8) calendar.Moment {
    return .{ .date = day(2026, 12, d), .time = timeOf(text) };
}

const PlannerTest = struct {
    const Planner = calendar.Planner;
    const Kept = struct { start: calendar.Moment, end: calendar.Moment, name: []const u8 = "", read_only: bool = false, all_day: bool = false, repeat: ?calendar.Repeat = null, zone: ?*const calendar.Zone = null, place: []const u8 = "", about: []const u8 = "", color: ?flitz.Color = null, check: ?bool = null, hidden: bool = false };

    s: Setup,
    window: *flitz.Window,
    p: *Planner,
    list: std.ArrayList(Kept) = .empty,
    names: std.heap.ArenaAllocator,
    asked: usize = 0,
    refuses: bool = false,
    moves_all: bool = true,
    told_day: ?flitz.Date = null,
    /// During the callback.
    seen_day: ?flitz.Date = null,
    left_out: flitz.Date = undefined,
    reasons: std.ArrayList(Planner.Reason) = .empty,
    /// Which entry comes from elsewhere.
    carried: ?usize = null,

    fn from(context: *anyopaque) *PlannerTest {
        return @ptrCast(@alignCast(context));
    }
    fn count(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn entry(context: *anyopaque, i: usize) error{OutOfMemory}!Planner.Entry {
        const x = from(context);
        x.asked += 1;
        const k = x.list.items[i];
        return .{ .start = k.start, .end = k.end, .name = k.name, .read_only = k.read_only, .all_day = k.all_day, .repeat = k.repeat, .zone = k.zone, .place = k.place, .about = k.about, .color = k.color, .check = k.check, .hidden = k.hidden };
    }
    fn check(context: *anyopaque, i: usize, checked: bool) error{OutOfMemory}!?usize {
        const x = from(context);
        if (x.refuses) return null;
        const k = &x.list.items[i];
        if (k.repeat) |r| {
            // It goes on to the next one.
            const rest = r.rest(k.start.date, k.start.date.addDays(1).?).?;
            k.start.date = rest.first;
            k.end.date = rest.first;
            k.repeat = rest.repeat;
        } else k.check = checked;
        return i;
    }
    fn add(context: *anyopaque, when: Planner.When) error{OutOfMemory}!?usize {
        const x = from(context);
        if (x.refuses) return null;
        // At the front, so that all others get another number.
        try x.list.insert(testing.allocator, 0, .{ .start = when.start, .end = when.end, .all_day = when.all_day });
        return 0;
    }
    fn change(context: *anyopaque, i: usize, when: Planner.When) error{OutOfMemory}!?usize {
        const x = from(context);
        x.told_day = when.occurrence;
        if (x.list.items[i].zone != when.zone) return error.OutOfMemory;
        if (x.refuses) return null;
        if (x.list.items[i].repeat) |r| {
            // All of them, or only this one.
            const k = &x.list.items[i];
            if (x.moves_all) {
                const by = when.start.date.number() - when.occurrence.?.number();
                k.start = .{ .date = k.start.date.addDays(by).?, .time = when.start.time };
                k.end = k.start.addMinutes(@divTrunc(when.end.number() - when.start.number(), 60)).?;
                k.repeat = r.shifted(by);
                return i;
            }
            x.left_out = when.occurrence.?;
            k.repeat.?.except = (&x.left_out)[0..1];
            try x.list.append(testing.allocator, .{ .start = when.start, .end = when.end, .name = k.name, .all_day = when.all_day });
            return x.list.items.len - 1;
        }
        var k = x.list.orderedRemove(i);
        k.start = when.start;
        k.end = when.end;
        k.all_day = when.all_day;
        try x.list.append(testing.allocator, k);
        return x.list.items.len - 1;
    }
    fn remove(context: *anyopaque, i: usize, occurrence: ?flitz.Date) error{OutOfMemory}!bool {
        const x = from(context);
        x.told_day = occurrence;
        if (x.refuses) return false;
        _ = x.list.orderedRemove(i);
        return true;
    }
    fn rename(context: *anyopaque, i: usize, name: []const u8) error{OutOfMemory}!bool {
        const x = from(context);
        if (name.len == 0) return false;
        x.list.items[i].name = try x.names.allocator().dupe(u8, name);
        return true;
    }
    fn told(_: *flitz.Widget, data: ?*anyopaque) void {
        const x = from(data.?);
        x.reasons.append(testing.allocator, x.p.reason) catch unreachable;
        x.seen_day = x.p.occurrence;
    }
    fn dragged(context: *anyopaque) error{OutOfMemory}!?usize {
        return if (app.current.dragged_from == null) null else from(context).carried;
    }
    const all: Planner.Source.VTable = .{ .count = count, .entry = entry, .add = add, .change = change, .remove = remove, .rename = rename, .check = check, .dragged = dragged };
    const fixed_ones: Planner.Source.VTable = .{ .count = count, .entry = entry };

    /// The week from the 21st to the 27th of December 2026, with 40 pixels for an hour, from 8 o'clock on.
    fn begin(x: *PlannerTest, can_change: bool) !void {
        x.* = .{ .s = undefined, .window = undefined, .p = undefined, .names = .init(testing.allocator) };
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(800, 400, "test");
        errdefer x.window.destroy();
        x.p = try .create(&x.window.group, .init(0, 0, 800, 400), "");
        x.p.hour_height = 40;
        x.p.now = momentOf(23, "11:20");
        x.p.showDay(day(2026, 12, 23));
        x.p.group.widget.setCallback(told, x);
        x.p.setSource(.{ .context = x, .vtable = if (can_change) &all else &fixed_ones });
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
    }
    fn finish(x: *PlannerTest) void {
        x.window.destroy();
        flitz.deinit();
        x.list.deinit(testing.allocator);
        x.reasons.deinit(testing.allocator);
        x.names.deinit();
    }
    fn put(x: *PlannerTest, d: i32, start: []const u8, d2: i32, stop: []const u8, name: []const u8) !void {
        try x.list.append(testing.allocator, .{ .start = momentOf(d, start), .end = momentOf(d2, stop), .name = name });
        x.p.entriesChanged();
        try app.check();
    }
    /// The middle of a day, or near one of its sides, at a time.
    fn at(x: *PlannerTest, d: i32, text: []const u8) [2]i32 {
        const r = x.p.columnRect(d - x.p.first.day);
        return .{ r.centerX(), x.p.yOf(timeOf(text).number()) };
    }
    fn expectTimes(x: *PlannerTest, i: usize, a: calendar.Moment, b: calendar.Moment) !void {
        try expectEqual(a, x.list.items[i].start);
        try expectEqual(b, x.list.items[i].end);
    }
    fn expectReasons(x: *PlannerTest, wanted: []const Planner.Reason) !void {
        try testing.expectEqualSlices(Planner.Reason, wanted, x.reasons.items);
        x.reasons.clearRetainingCapacity();
    }
    fn drag(x: *PlannerTest, a: [2]i32, b: [2]i32) !void {
        try holdTo(&x.s, x.window, a, b);
        try mouse(&x.s, x.window, b[0], b[1], false);
    }
    fn key(x: *PlannerTest, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try hold(&x.s, x.window, k, modifiers);
    }
};

test "where the entries of a planner are" {
    var x: PlannerTest = undefined;
    try x.begin(false);
    defer x.finish();
    const p = x.p;
    try expectEqual(day(2026, 12, 21), p.first);
    try expectEqual(day(2026, 12, 27), p.shownDays().last);
    // It begins with the work.
    try expectEqual(8 * 40, p.area.y);
    try x.put(21, "09:00", 21, "10:00", "a");
    try x.put(21, "09:30", 21, "11:00", "b");
    try x.put(21, "10:00", 21, "10:30", "c");
    try x.put(21, "11:00", 21, "12:00", "d");
    try x.put(22, "15:00", 23, "02:00", "e");
    try x.put(24, "23:00", 25, "00:00", "f");
    try x.put(20, "22:00", 21, "01:00", "g");
    try x.put(28, "09:00", 28, "10:00", "h");
    try x.put(26, "09:00", 26, "09:00", "i");
    const day_rect = p.columnRect(0);
    const a = p.entryRect(0).?;
    const b = p.entryRect(1).?;
    const c = p.entryRect(2).?;
    const d = p.entryRect(3).?;
    try expectEqual(p.area.view.y + 40, a.y);
    try expectEqual(39, a.h);
    // The first and the third one share a place beside the second one, and what comes after all of them has all the room.
    try expect(a.right() < b.x and a.x == c.x and a.w == c.w and c.right() < b.x);
    try expect(a.w + b.w < d.w and d.x == a.x and d.right() < day_rect.right());
    try expect(day_rect.x < a.x and b.right() < day_rect.right());
    // Over midnight there are two, but not if it ends there. Those of other weeks are not there.
    var n: [9]usize = @splat(0);
    for (p.pieces.items) |piece| n[piece.entry] += 1;
    try testing.expectEqualSlices(usize, &.{ 1, 1, 1, 1, 2, 1, 1, 0, 1 }, &n);
    try expectEqual(null, p.entryRect(7));
    // Nor is one that ends when the first day begins.
    try x.put(20, "22:00", 21, "00:00", "j");
    try expectEqual(null, p.entryRect(9));
    // Something without a length has room for its name.
    try expect(p.sizes.line <= p.entryRect(8).?.h);
    try expectEqual(8, p.entryAtPlace(p.entryRect(8).?.centerX(), p.entryRect(8).?.centerY()).?);
    // What is drawn is what is clicked.
    for ([_]usize{ 0, 1, 2, 3, 4 }) |i| {
        // The last one goes on below what is seen.
        const r = p.entryRect(i).?.intersect(p.area.view);
        try expectEqual(i, p.entryAtPlace(r.x, r.y).?);
        try expectEqual(i, p.entryAtPlace(r.right() - 1, r.bottom() - 1).?);
        try expect(p.entryAtPlace(r.x - 1, r.y) != i and p.entryAtPlace(r.right(), r.y) != i);
        try expect(!std.meta.eql(x.window.surface.at(@intCast(r.x), @intCast(r.y + 5)), x.window.surface.at(@intCast(p.columnRect(6).centerX()), @intCast(r.y + 5))));
    }
    // The name of one that begins further up is still seen.
    p.hour_height = 80;
    p.showTime(timeOf("16:30"));
    try app.check();
    const ink = struct {
        fn ink(window: *flitz.Window, area: flitz.Rectangle) usize {
            var dark: usize = 0;
            for (0..@intCast(area.h)) |dy| for (0..@intCast(area.w)) |dx| {
                const v: u32 = @bitCast(window.surface.at(@as(u32, @intCast(area.x)) + @as(u32, @intCast(dx)), @as(u32, @intCast(area.y)) + @as(u32, @intCast(dy))));
                dark += @intFromBool(v & 0xff < 0x60);
            };
            return dark;
        }
    }.ink;
    const night = p.columnRect(1);
    try expect(p.entryRect(4).?.y < night.y);
    try expect(0 < ink(x.window, .init(night.x + 8, night.y, night.w - 20, p.sizes.line + 2)));
    try expectEqual(0, ink(x.window, .init(night.x + 8, night.y + 60, night.w - 20, 30)));
    p.hour_height = 40;
    p.showTime(timeOf("08:00"));
    try app.check();
    // Scrolling asks only for those that are seen, and it does not go through all of them.
    // Many are further up, in the same week.
    for (0..500) |_| try x.list.append(testing.allocator, .{ .start = momentOf(22, "04:00"), .end = momentOf(22, "05:00") });
    p.entriesChanged();
    try app.check();
    x.asked = 0;
    try wheel(&x.s, x.window, 400, 200, 1);
    try expect(8 * 40 < p.area.y);
    try expect(x.asked < 12);

    // The same from right to left. The hours are at the right.
    p.showTime(timeOf("08:00"));
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    const monday = p.columnRect(0);
    try expect(p.columnRect(1).right() <= monday.x and monday.right() + p.sizes.side == p.area.view.right());
    try expect(p.entryRect(1).?.right() < p.entryRect(0).?.x);
    const r = p.entryRect(3).?;
    try expectEqual(3, p.entryAtPlace(r.centerX(), r.centerY()).?);
    try expect(p.area.vertical_bar.slider.widget.rect.x < p.area.view.x);

    // Any size works, and any number of days.
    for ([_]u8{ 0, 1, 3, 31 }) |days| {
        p.days = days;
        p.group.widget.relayout();
        for ([_][2]i32{ .{ 0, 0 }, .{ 3, 3 }, .{ 40, 30 }, .{ 100, 60 }, .{ 800, 400 } }) |size| {
            p.group.widget.resize(.init(0, 0, size[0], size[1]));
            p.group.widget.redraw();
            try app.check();
        }
    }
    p.days = 7;
    p.showDay(day(9999, 12, 31));
    try app.check();
    p.turn(1);
    try expectEqual(day(9999, 12, 25), p.first);
    p.showDay(day(1, 1, 1));
    p.turn(-1);
    try expectEqual(day(1, 1, 1), p.first);
    // One day follows any other, and is only changed if it is not shown.
    p.days = 3;
    p.showDay(day(2026, 12, 23));
    p.showDay(day(2026, 12, 25));
    try expectEqual(day(2026, 12, 23), p.first);
}

test "dragging tasks in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.all_day_row = true;
    try x.put(22, "10:30", 22, "10:30", "Call");
    x.list.items[0].check = false;
    p.entriesChanged();
    try app.check();
    var r = p.entryRect(0).?;
    // Its lower edge moves it, too, as it has no length.
    try moveTo(&x.s, x.window, r.right() - 5, r.bottom() - 2);
    try expectEqual(null, p.group.widget.cursor);
    try x.drag(.{ r.right() - 5, r.y + 1 }, .{ p.columnRect(3).centerX(), r.y + 1 + 80 });
    try x.expectTimes(0, momentOf(24, "12:30"), momentOf(24, "12:30"));
    try x.expectReasons(&.{ .selected, .changed });
    try app.check();
    r = p.entryRect(0).?;
    try x.drag(.{ r.right() - 5, r.bottom() - 2 }, .{ r.right() - 5, r.bottom() - 2 + 40 });
    try x.expectTimes(0, momentOf(24, "13:30"), momentOf(24, "13:30"));
    // With the keys it is the same.
    try x.key(.down, .{ .alt = true });
    try x.expectTimes(0, momentOf(24, "13:45"), momentOf(24, "13:45"));
    x.reasons.clearRetainingCapacity();
    try x.key(.down, .{ .alt = true, .shift = true });
    try x.expectTimes(0, momentOf(24, "13:45"), momentOf(24, "13:45"));
    try x.expectReasons(&.{});
    // To the whole days, and back to a time.
    try app.check();
    r = p.entryRect(0).?;
    try x.drag(.{ r.right() - 5, r.centerY() }, .{ r.right() - 5, p.area.view.y - 5 });
    try expect(x.list.items[0].all_day);
    try app.check();
    r = p.entryRect(0).?;
    try moveTo(&x.s, x.window, r.right() - 1, r.centerY());
    try expectEqual(null, p.group.widget.cursor);
    const to = x.at(23, "11:00");
    try x.drag(.{ r.right() - 5, r.centerY() }, to);
    try expect(!x.list.items[0].all_day);
    try x.expectTimes(0, momentOf(23, "11:00"), momentOf(23, "11:00"));
    // An appointment gets a length there, as before.
    x.list.items[0].check = null;
    x.list.items[0].all_day = true;
    p.entriesChanged();
    try app.check();
    r = p.entryRect(0).?;
    try x.drag(.{ r.centerX(), r.centerY() }, to);
    try x.expectTimes(0, momentOf(23, "11:00"), momentOf(23, "12:00"));
}

/// A list beside the planner, whose row can be dragged.
const DragTest = struct {
    x: PlannerTest,
    list: *flitz.Browser,

    const row = [2]i32{ 820, 10 };

    fn begin(t: *DragTest) !void {
        try t.x.begin(true);
        errdefer t.x.finish();
        const window = t.x.window;
        window.widget().resize(.sized(900, 400));
        t.x.p.group.widget.resize(.init(0, 0, 800, 400));
        t.list = try .create(&window.group, .init(800, 0, 100, 400), "");
        t.list.row_height = 20;
        _ = try t.list.add("Thing");
        t.list.dragging = .{ .context = t, .start = start };
        t.x.carried = 0;
        try app.check();
    }
    fn start(_: *anyopaque, b: *flitz.Browser) app.Error!bool {
        try app.startDrag(&b.group.widget, "Thing");
        return true;
    }
    fn hold(t: *DragTest, to: [2]i32) !void {
        try holdTo(&t.x.s, t.x.window, row, to);
    }
    fn drop(t: *DragTest, to: [2]i32) !void {
        try t.x.drag(row, to);
        try expectEqual(null, t.x.p.arriving);
        try expectEqual(null, t.x.p.offered);
        try app.check();
    }
    /// A task without a date.
    fn putTask(t: *DragTest) !void {
        try t.x.list.append(testing.allocator, .{ .start = momentOf(1, "00:00"), .end = momentOf(1, "00:00"), .name = "Thing", .all_day = true, .check = false, .hidden = true });
        t.x.p.entriesChanged();
        try app.check();
    }
    fn showAll(t: *DragTest) void {
        for (t.x.list.items) |*k| k.hidden = false;
        t.x.p.entriesChanged();
    }
};

test "dragging from a list into a planner" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    const window = x.window;
    p.all_day_row = true;
    try t.putTask();
    const place = x.at(24, "11:05");
    const area: flitz.Rectangle = .init(place[0] - 20, p.yOf(11 * 60 * 60) + 2, 40, 10);
    const before = brightness(window, area);
    try t.hold(place);
    try expectText("Thing", p.arriving.?.name);
    try expectEqual(momentOf(24, "11:00").number(), p.offered.?.start);
    try expectEqual(p.offered.?.start, p.offered.?.end);
    try app.check();
    try expect(brightness(window, area) != before);
    // The program may have other entries meanwhile.
    p.entriesChanged();
    p.setCurrent(null);
    try app.check();
    try expect(p.offered != null);
    // Back to the list, and nothing is left of it.
    try moveTo(&x.s, window, DragTest.row[0], 300);
    try expectEqual(null, p.arriving);
    try expectEqual(null, p.offered);
    try app.check();
    try expectEqual(before, brightness(window, area));
    // The escape key ends it.
    try moveTo(&x.s, window, place[0], place[1]);
    try expect(p.offered != null);
    try press(&x.s, window, .escape, "");
    try expectEqual(null, p.arriving);
    try mouse(&x.s, window, place[0], place[1], false);
    try expect(x.list.items[0].all_day);
    try x.expectReasons(&.{});

    // At the hours it is a point in time.
    try t.drop(place);
    try x.expectTimes(0, momentOf(24, "11:00"), momentOf(24, "11:00"));
    try expect(!x.list.items[0].all_day);
    try expectEqual(0, p.current);
    try expect(p.group.widget.isFocused());
    try x.expectReasons(&.{.changed});
    t.showAll();
    try app.check();
    // It is there already.
    try t.drop(place);
    try x.expectReasons(&.{});
    // In the row above them, and also above the names of the days, it is for the whole day.
    for ([_]i32{ p.area.view.y - 5, 3 }) |y| {
        x.list.items[0].all_day = false;
        p.entriesChanged();
        try app.check();
        try t.drop(.{ x.at(22, "11:00")[0], y });
        try x.expectTimes(0, momentOf(22, "00:00"), momentOf(23, "00:00"));
        try expect(x.list.items[0].all_day);
    }
    // Something else than a task gets a length.
    x.list.items[0].check = null;
    try t.drop(x.at(24, "11:05"));
    try x.expectTimes(0, momentOf(24, "11:00"), momentOf(24, "12:00"));
    // And keeps the one that it has.
    x.list.items[0].end = momentOf(25, "01:30");
    p.entriesChanged();
    try t.drop(x.at(21, "09:00"));
    try x.expectTimes(0, momentOf(21, "09:00"), momentOf(21, "23:30"));
}

/// What the list beside a planner takes.
const Taken = struct {
    count: u32 = 0,
    asked: u32 = 0,
    accepts: bool = true,
    starts: bool = true,
    started: u32 = 0,

    fn start(context: *anyopaque, p: *calendar.Planner) app.Error!bool {
        const t: *Taken = @ptrCast(@alignCast(context));
        t.started += 1;
        if (!t.starts) return false;
        try app.startDrag(&p.group.widget, "Thing");
        return true;
    }
    fn accept(context: ?*anyopaque, _: *flitz.Widget) bool {
        const t: *Taken = @ptrCast(@alignCast(context.?));
        t.asked += 1;
        return t.accepts;
    }
    fn drop(context: ?*anyopaque, _: *flitz.Widget) app.Error!void {
        const t: *Taken = @ptrCast(@alignCast(context.?));
        t.count += 1;
    }
};

test "dragging out of a planner" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    const window = x.window;
    const delay = calendar.Planner.turn_delay;
    defer calendar.Planner.turn_delay = delay;
    calendar.Planner.turn_delay = 0.2;
    var taken: Taken = .{};
    p.dragging = .{ .context = &taken, .start = Taken.start };
    t.list.group.widget.dropping = .{ .context = &taken, .accepts = Taken.accept, .drop = Taken.drop };
    try x.put(22, "10:00", 22, "11:00", "Thing");
    const from = x.at(22, "10:30");
    const outside = [2]i32{ 850, 200 };
    // As long as it is inside it only moves.
    try holdTo(&x.s, window, from, x.at(23, "12:30"));
    try expectEqual(0, taken.started);
    try expect(p.offered != null);
    try moveTo(&x.s, window, outside[0], outside[1]);
    try expectEqual(1, taken.started);
    try expectEqual(null, p.offered);
    // There it does not turn the page.
    try expect(!try waitForPage(p, 0.5));
    try mouse(&x.s, window, outside[0], outside[1], false);
    try expectEqual(1, taken.count);
    try x.expectTimes(0, momentOf(22, "10:00"), momentOf(22, "11:00"));
    try x.expectReasons(&.{.selected});
    // Back in the planner it goes on as before, from the place where it was held.
    try holdTo(&x.s, window, from, outside);
    const to = x.at(24, "13:30");
    try moveTo(&x.s, window, to[0], to[1]);
    try expectEqual(momentOf(24, "13:00").number(), p.offered.?.start);
    try expectEqual(null, p.arriving);
    // Also when it goes to and fro.
    try moveTo(&x.s, window, outside[0], outside[1]);
    try expectEqual(null, p.offered);
    try moveTo(&x.s, window, to[0], to[1]);
    try mouse(&x.s, window, to[0], to[1], false);
    try x.expectTimes(0, momentOf(24, "13:00"), momentOf(24, "14:00"));
    try x.expectReasons(&.{.changed});
    try expectEqual(1, taken.count);
    try expectEqual(2, taken.started);
    try app.check();
    // Held inside at a side it turns the page, and the escape key leaves it where it was.
    try holdTo(&x.s, window, to, outside);
    try moveTo(&x.s, window, p.area.view.x + 5, to[1]);
    try expect(try waitForPage(p, 2));
    try press(&x.s, window, .escape, "");
    try expectEqual(null, p.offered);
    try mouse(&x.s, window, to[0], to[1], false);
    try x.expectTimes(0, momentOf(24, "13:00"), momentOf(24, "14:00"));
    try x.expectReasons(&.{.turned});
    p.showDay(day(2026, 12, 23));
    try app.check();
    // With other entries it is not known which one it is.
    try holdTo(&x.s, window, to, outside);
    p.entriesChanged();
    try moveTo(&x.s, window, from[0], from[1]);
    try expectEqual(null, p.offered);
    try mouse(&x.s, window, from[0], from[1], false);
    try x.expectTimes(0, momentOf(24, "13:00"), momentOf(24, "14:00"));
    // The next one is an ordinary one again.
    try x.drag(to, from);
    try x.expectTimes(0, momentOf(22, "10:00"), momentOf(22, "11:00"));
    try app.check();
    // The program can keep it there. Then the place beside the planner is for other days.
    taken.starts = false;
    try holdTo(&x.s, window, from, outside);
    try expect(p.offered != null);
    try expect(try waitForPage(p, 2));
    try mouse(&x.s, window, outside[0], outside[1], false);
    try expectEqual(1, taken.count);
}

test "dragging in an agenda" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    const window = x.window;
    var taken: Taken = .{};
    t.list.group.widget.dropping = .{ .context = &taken, .accepts = Taken.accept, .drop = Taken.drop };
    try x.put(22, "10:00", 22, "11:00", "each day");
    x.list.items[0].repeat = .{ .every = .day, .times = 3 };
    try x.put(23, "22:00", 24, "02:00", "night");
    try x.list.append(testing.allocator, .{ .start = momentOf(26, "00:00"), .end = momentOf(27, "00:00"), .name = "task", .all_day = true, .check = false });
    p.kind = .agenda;
    p.showDay(day(2026, 12, 22));
    p.entriesChanged();
    try app.check();
    const middle = struct {
        fn of(r: flitz.Rectangle) [2]i32 {
            return .{ r.centerX(), r.centerY() };
        }
        fn ofDay(planner: *const calendar.Planner, entry: usize, up: i32) [2]i32 {
            const r = planner.entryRect(entry).?;
            return .{ r.centerX(), r.centerY() - up * planner.sizes.row };
        }
    };
    const outside = [2]i32{ 850, 200 };
    const below = [2]i32{ 300, 390 };
    // The lines are: 22, each day, 23, each day, night, 24, night, each day, 26, task.
    try expectEqual(10, p.rows);
    // Onto an entry, where it keeps its time. The day has a frame, and it is faint where it was.
    const night = middle.ofDay(p, 1, 0);
    const task = middle.ofDay(p, 2, 0);
    const name = p.entryRect(1).?;
    const words: flitz.Rectangle = .init(p.sizes.side, name.y + 2, 60, name.h - 4);
    const edge = [2]u32{ @intCast(p.area.view.right() - 1), @intCast(task[1]) };
    const plain = window.surface.at(edge[0], edge[1]);
    // The upper edge of the name of the day.
    const upper = [2]u32{ @intCast(task[0]), @intCast(p.entryRect(2).?.y - p.sizes.row) };
    const plain_name = window.surface.at(upper[0], upper[1]);
    const before = brightness(window, words);
    try holdTo(&x.s, window, night, task);
    try app.check();
    try expectEqual(momentOf(26, "22:00").number(), p.offered.?.start);
    try expect(window.surface.at(edge[0], edge[1]) != plain);
    try expectEqual(window.surface.at(edge[0], edge[1]), window.surface.at(upper[0], upper[1]));
    try expect(before < brightness(window, words));
    // Below the last day there is no place.
    try moveTo(&x.s, window, below[0], below[1]);
    try expectEqual(null, p.offered);
    try app.check();
    try expectEqual(plain, window.surface.at(edge[0], edge[1]));
    try expectEqual(plain_name, window.surface.at(upper[0], upper[1]));
    try mouse(&x.s, window, below[0], below[1], false);
    try x.expectTimes(1, momentOf(23, "22:00"), momentOf(24, "02:00"));
    try x.expectReasons(&.{.selected});
    try x.drag(night, task);
    // The program put it behind the task.
    try x.expectTimes(2, momentOf(26, "22:00"), momentOf(27, "02:00"));
    try x.expectReasons(&.{.changed});
    try app.check();
    // Onto the name of a day. It is held at its second day, and that goes there.
    const second = p.pieces.items[p.pieces.items.len - 1];
    try expectEqual(2, second.entry);
    try x.drag(middle.ofDay(p, 2, -2), middle.ofDay(p, 1, 1));
    try x.expectTimes(2, momentOf(25, "22:00"), momentOf(26, "02:00"));
    try app.check();
    x.reasons.clearRetainingCapacity();
    // On its own day nothing changes.
    try x.drag(middle.ofDay(p, 1, 0), middle.ofDay(p, 1, 1));
    try x.expectReasons(&.{.selected});
    // Of one that repeats it is this one, and the program moves all of them as far.
    try x.drag(middle.of(p.occurrenceRect(0, day(2026, 12, 23)).?), middle.ofDay(p, 1, 0));
    try expectEqual(day(2026, 12, 23), x.told_day);
    try x.expectTimes(0, momentOf(25, "10:00"), momentOf(25, "11:00"));
    // Those that cannot be changed stay.
    try app.check();
    x.list.items[1].read_only = true;
    try x.drag(middle.ofDay(p, 1, 0), middle.ofDay(p, 0, 0));
    try x.expectTimes(1, momentOf(26, "00:00"), momentOf(27, "00:00"));

    // From a list. One without a date is for the whole day.
    x.list.clearRetainingCapacity();
    try x.put(23, "09:00", 23, "10:00", "a");
    try x.list.append(testing.allocator, .{ .start = momentOf(1, "00:00"), .end = momentOf(1, "00:00"), .name = "Thing", .all_day = true, .check = false, .hidden = true });
    p.entriesChanged();
    try app.check();
    x.carried = 1;
    try t.hold(below);
    try expectEqual(null, p.arriving);
    try mouse(&x.s, window, below[0], below[1], false);
    try expect(x.list.items[1].hidden);
    try t.drop(middle.ofDay(p, 0, 1));
    try expect(x.list.items[1].all_day);
    try x.expectTimes(1, momentOf(23, "00:00"), momentOf(24, "00:00"));
    x.carried = 0;
    x.list.items[1] = .{ .start = momentOf(28, "00:00"), .end = momentOf(29, "00:00"), .name = "b", .all_day = true };
    p.entriesChanged();
    try app.check();
    try t.drop(middle.ofDay(p, 1, 0));
    try x.expectTimes(1, momentOf(28, "09:00"), momentOf(28, "10:00"));

    // Out of the planner, and back.
    p.dragging = .{ .context = &taken, .start = Taken.start };
    const from = middle.ofDay(p, 1, 0);
    try holdTo(&x.s, window, from, outside);
    try expectEqual(1, taken.started);
    try expectEqual(null, p.offered);
    try moveTo(&x.s, window, from[0], from[1]);
    try expect(p.offered != null);
    try moveTo(&x.s, window, outside[0], outside[1]);
    try expectEqual(null, p.offered);
    try mouse(&x.s, window, outside[0], outside[1], false);
    try expectEqual(1, taken.count);
    try holdTo(&x.s, window, from, outside);
    try moveTo(&x.s, window, below[0], below[1]);
    try press(&x.s, window, .escape, "");
    try mouse(&x.s, window, below[0], below[1], false);
    try expectEqual(1, taken.count);
    try x.expectTimes(1, momentOf(28, "09:00"), momentOf(28, "10:00"));
}

test "an agenda with the days that have no entries" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.kind = .agenda;
    p.agenda_days = 10;
    p.shows_empty_days = true;
    p.entriesChanged();
    p.showDay(day(2026, 12, 2));
    try app.check();
    // Also if there are no entries at all, and then nothing is said about that below them.
    try expectEqual(10, p.rows);
    const free = p.area.view;
    try expect(10 * p.sizes.row < @divTrunc(free.h, 2));
    const plain = x.window.surface.at(@intCast(free.right() - 1), @intCast(free.bottom() - 1));
    for (@intCast(free.y + 10 * p.sizes.row)..@intCast(free.bottom())) |down| {
        for (@intCast(free.x)..@intCast(free.right())) |across| try expectEqual(plain, x.window.surface.at(@intCast(across), @intCast(down)));
    }
    try x.put(4, "09:00", 4, "10:00", "a");
    try x.put(4, "11:00", 4, "12:00", "b");
    try x.put(7, "22:00", 8, "02:00", "night");
    p.entriesChanged();
    try app.check();
    // The lines are: 2, 3, 4, a, b, 5, 6, 7, night, 8, night, 9, 10, 11.
    try expectEqual(14, p.rows);
    for ([_]i32{ 3, 4, 8, 10 }, p.pieces.items) |line, piece| try expectEqual(line, piece.lane);
    const view = p.area.view;
    const row = p.sizes.row;
    const middle = struct {
        fn of(planner: *const calendar.Planner, line: i32) [2]i32 {
            const v = planner.area.view;
            return .{ v.centerX(), v.y - planner.area.y + line * planner.sizes.row + @divTrunc(planner.sizes.row, 2) };
        }
    }.of;
    // A click on the name of each one tells which it is, and on an entry it does not.
    for ([_]i32{ 0, 1, 2, 5, 6, 7, 9, 11, 13 }, [_]u8{ 2, 3, 4, 5, 6, 7, 8, 9, 11 }) |line, d| {
        const at = middle(p, line);
        try single(&x.s, x.window, view.x + 20, at[1], .{});
        try x.expectReasons(&.{.day});
        try expectEqual(day(2026, 12, d), p.chosen_day.?);
    }
    // Nor does one between two entries.
    try single(&x.s, x.window, view.x + 20, view.y + 4 * row - 1, .{});
    try x.expectReasons(&.{});
    // Those without entries are paler, with a line between them.
    const colorAt = struct {
        fn of(window: *flitz.Window, v: flitz.Rectangle, y: i32) @TypeOf(window.surface.at(0, 0)) {
            return window.surface.at(@intCast(v.right() - 5), @intCast(v.y + y));
        }
    }.of;
    const empty = colorAt(x.window, view, 2);
    try expectEqual(empty, colorAt(x.window, view, row + 2));
    try expect(!std.meta.eql(empty, colorAt(x.window, view, row - 1)));
    try expect(!std.meta.eql(empty, colorAt(x.window, view, 2 * row + 2)));

    // An entry can be dropped on one of them, which has a frame around its only line.
    try holdTo(&x.s, x.window, middle(p, 3), middle(p, 6));
    try app.check();
    try expectEqual(momentOf(6, "09:00").number(), p.offered.?.start);
    try expect(!std.meta.eql(empty, colorAt(x.window, view, 6 * row)));
    try expectEqual(empty, colorAt(x.window, view, 6 * row + @divTrunc(row, 2)));
    try expect(!std.meta.eql(empty, colorAt(x.window, view, 7 * row - 1)));
    try expectEqual(empty, colorAt(x.window, view, 5 * row + 2));
    const at = middle(p, 6);
    try mouse(&x.s, x.window, at[0], at[1], false);
    try x.expectTimes(2, momentOf(6, "09:00"), momentOf(6, "10:00"));
    try expectEqual(14, p.rows);
    // The last day, and nothing below it.
    try x.drag(middle(p, 6), middle(p, 13));
    try x.expectTimes(2, momentOf(11, "09:00"), momentOf(11, "10:00"));
    try x.drag(middle(p, 13), middle(p, 14));
    try x.expectTimes(2, momentOf(11, "09:00"), momentOf(11, "10:00"));

    // Going to an entry shows the name of its day, too, and the first day in the view may begin above it.
    p.agenda_days = 90;
    const far = day(2027, 2, 1);
    try x.list.append(testing.allocator, .{ .start = .{ .date = far, .time = timeOf("09:00") }, .end = .{ .date = far, .time = timeOf("10:00") }, .name = "far" });
    p.entriesChanged();
    p.show(3);
    try app.check();
    // The lines before it: 61 names, and four entries.
    try expectEqual(66, p.pieces.items[4].lane);
    const shown = p.entryRect(3).?;
    try expect(0 < p.area.y and view.y + row <= shown.y);
    try single(&x.s, x.window, view.x + 20, shown.centerY() - row, .{});
    try expectEqual(far, p.chosen_day.?);
    // It only asks for what it draws, and there is nothing to ask for here.
    p.area.scrollBy(0, 1e6);
    try app.check();
    x.asked = 0;
    p.group.widget.redraw();
    try app.check();
    try expectEqual(0, x.asked);
    // There is a scrollbar now.
    try expectEqual(empty, colorAt(x.window, p.area.view, view.h - @divTrunc(row, 2)));

    // Without them it is as before.
    p.shows_empty_days = false;
    p.entriesChanged();
    try app.check();
    try expectEqual(10, p.rows);
}

test "adding to a day of an agenda with a double click" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.kind = .agenda;
    p.agenda_days = 10;
    p.shows_empty_days = true;
    p.showDay(day(2026, 12, 2));
    try x.put(4, "10:00", 4, "11:00", "a");
    p.entriesChanged();
    try app.check();
    // The lines are: 2, 3, 4, a, 5, 6 and so on.
    const Click = struct {
        fn twice(y: *PlannerTest, across: i32, down: i32) !void {
            for (0..2) |_| {
                try mouse(&y.s, y.window, across, down, true);
                try mouse(&y.s, y.window, across, down, false);
            }
        }
        fn line(planner: *const calendar.Planner, i: i32) i32 {
            return planner.area.view.y + i * planner.sizes.row + @divTrunc(planner.sizes.row, 2);
        }
    };
    const view = p.area.view;
    const beside = view.centerX();
    // One click does nothing, nor does dragging.
    try single(&x.s, x.window, beside, Click.line(p, 1), .{});
    try x.drag(.{ beside, Click.line(p, 1) }, .{ beside, Click.line(p, 5) });
    try expectEqual(1, x.list.items.len);
    try x.expectReasons(&.{});
    // Two on a day without entries. It begins with the work, and the user can type its name.
    try app.wait(0.6);
    try Click.twice(&x, beside, Click.line(p, 1));
    try expectEqual(2, x.list.items.len);
    try x.expectTimes(0, momentOf(3, "08:00"), momentOf(3, "09:00"));
    try x.expectReasons(&.{.added});
    try expectEqual(0, p.renaming.?);
    try press(&x.s, x.window, .escape, "");
    try app.check();
    // Not between two entries.
    try app.wait(0.6);
    p.setCurrent(null);
    try Click.twice(&x, beside, view.y + 3 * p.sizes.row - 1);
    try expectEqual(2, x.list.items.len);
    x.reasons.clearRetainingCapacity();
    // On one that has some. The lines are: 2, 3, new, 4, a, 5.
    try app.wait(0.6);
    p.setCurrent(null);
    try Click.twice(&x, beside, Click.line(p, 3));
    try x.expectTimes(0, momentOf(4, "08:00"), momentOf(4, "09:00"));
    try press(&x.s, x.window, .escape, "");
    // For whole days if there can be such ones, as in a month.
    p.all_day_row = true;
    try app.wait(0.6);
    p.setCurrent(null);
    try Click.twice(&x, view.right() - 3, Click.line(p, 0));
    try x.expectTimes(0, momentOf(2, "00:00"), momentOf(3, "00:00"));
    try expect(x.list.items[0].all_day);
    try press(&x.s, x.window, .escape, "");
    x.reasons.clearRetainingCapacity();
    // On the name it is only for showing that day.
    try app.wait(0.6);
    p.setCurrent(null);
    try Click.twice(&x, view.x + 20, Click.line(p, 0));
    try expectEqual(4, x.list.items.len);
    try expectEqual(day(2026, 12, 2), p.chosen_day.?);
    // From right to left the name is at the right side.
    app.right_to_left = true;
    defer app.right_to_left = false;
    p.group.widget.relayout();
    try app.check();
    p.chosen_day = null;
    try single(&x.s, x.window, p.area.view.x + 20, Click.line(p, 0), .{});
    try expectEqual(null, p.chosen_day);
    try single(&x.s, x.window, p.area.view.right() - 20, Click.line(p, 0), .{});
    try expectEqual(day(2026, 12, 2), p.chosen_day.?);
}

test "the keys go to the days without entries in an agenda" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.kind = .agenda;
    p.agenda_days = 10;
    p.shows_empty_days = true;
    p.showDay(day(2026, 12, 2));
    try x.put(4, "10:00", 4, "11:00", "a");
    try x.put(7, "22:00", 8, "02:00", "night");
    p.entriesChanged();
    try app.check();
    _ = p.group.widget.takeFocus();
    // The entry, or the day if it is one without entries.
    const Stop = union(enum) { entry: usize, day: u8 };
    const expectAt = struct {
        fn at(planner: *const calendar.Planner, wanted: Stop) !void {
            switch (wanted) {
                .entry => |i| {
                    try expectEqual(i, planner.current.?);
                    try expectEqual(null, planner.current_day);
                },
                .day => |d| {
                    try expectEqual(null, planner.current);
                    try expectEqual(day(2026, 12, d), planner.current_day.?);
                },
            }
        }
    }.at;
    const all = [_]Stop{ .{ .day = 2 }, .{ .day = 3 }, .{ .entry = 0 }, .{ .day = 5 }, .{ .day = 6 }, .{ .entry = 1 }, .{ .day = 9 }, .{ .day = 10 }, .{ .day = 11 } };
    for (all) |stop| {
        try x.key(.down, .{});
        try expectAt(p, stop);
        try x.expectReasons(&.{.selected});
    }
    // At the end it stays, and nothing is told.
    try x.key(.down, .{});
    try expectAt(p, .{ .day = 11 });
    try x.expectReasons(&.{});
    for (1..all.len) |i| {
        try x.key(.up, .{});
        try expectAt(p, all[all.len - 1 - i]);
    }
    try x.key(.end, .{});
    try expectAt(p, .{ .day = 11 });
    try x.key(.home, .{});
    try expectAt(p, .{ .day = 2 });
    // Here each stop is another day, so it is the same to the sides.
    for (all[1..]) |stop| {
        try x.key(.right, .{});
        try expectAt(p, stop);
    }
    try x.key(.left, .{});
    try expectAt(p, .{ .day = 10 });

    // It has the color of what is chosen, and only while it is.
    const colorOf = struct {
        fn of(planner: *const calendar.Planner, window: *flitz.Window, line: i32) @TypeOf(window.surface.at(0, 0)) {
            const v = planner.area.view;
            return window.surface.at(@intCast(v.right() - 5), @intCast(v.y + line * planner.sizes.row + 4));
        }
    }.of;
    // The lines are: 2, 3, 4, a, 5, 6, 7, night, 8, night, 9, 10, 11.
    try app.check();
    const plain = colorOf(p, x.window, 12);
    try expect(!std.meta.eql(plain, colorOf(p, x.window, 11)));
    try expectEqual(plain, colorOf(p, x.window, 10));

    // What needs an entry does nothing.
    const before = x.list.items.len;
    for ([_]@TypeOf(app.current.key){ .delete, .f2, .space }) |key| try press(&x.s, x.window, key, "");
    try x.key(.right, .{ .alt = true });
    try expectEqual(before, x.list.items.len);
    try expectEqual(null, p.renaming);
    // The insert key adds one there. Then the day is not one of these any more.
    try expectAt(p, .{ .day = 10 });
    try x.key(.insert, .{});
    try x.expectTimes(0, momentOf(10, "08:00"), momentOf(10, "09:00"));
    try expect(p.renaming != null);
    try press(&x.s, x.window, .escape, "");
    try app.check();
    try expectAt(p, .{ .entry = 0 });
    try expectEqual(14, p.rows);

    // A click elsewhere, and setCurrent, leave the day. So does the program if it puts something there.
    try x.key(.down, .{});
    try expectAt(p, .{ .day = 11 });
    x.reasons.clearRetainingCapacity();
    try single(&x.s, x.window, p.area.view.centerX(), p.area.view.y + 4, .{});
    try expectEqual(null, p.current_day);
    try x.expectReasons(&.{.selected});
    try x.key(.home, .{});
    try expectAt(p, .{ .day = 2 });
    p.setCurrent(null);
    try expectEqual(null, p.current_day);
    try x.key(.home, .{});
    try x.put(2, "10:00", 2, "11:00", "b");
    p.entriesChanged();
    try app.check();
    try expectEqual(null, p.current_day);
    // Nor is it there in another kind.
    try x.key(.end, .{});
    try expectAt(p, .{ .day = 11 });
    p.kind = .days;
    p.entriesChanged();
    try app.check();
    try expectEqual(null, p.current_day);
}

test "removing an entry of a planner leads to the next one" {
    const names = struct {
        fn current(y: *const PlannerTest) []const u8 {
            return y.list.items[y.p.current orelse return "none"].name;
        }
    };
    for ([_]calendar.Planner.Kind{ .days, .month, .agenda }) |kind| {
        var x: PlannerTest = undefined;
        try x.begin(true);
        defer x.finish();
        const p = x.p;
        p.kind = kind;
        // Not in the order of their times.
        try x.put(24, "10:00", 24, "11:00", "d");
        try x.put(22, "12:00", 22, "13:00", "c");
        try x.put(22, "08:00", 22, "09:00", "a");
        try x.put(22, "10:00", 22, "11:00", "b");
        // At the same time as another one.
        try x.put(22, "10:00", 22, "11:00", "b2");
        p.entriesChanged();
        p.showDay(day(2026, 12, 21));
        try app.check();
        _ = p.group.widget.takeFocus();
        p.setCurrent(3);
        try app.check();
        for ([_][]const u8{ "b2", "c", "d", "a", "none" }) |wanted| {
            x.reasons.clearRetainingCapacity();
            try x.key(.delete, .{});
            try expectText(wanted, names.current(&x));
            // It is told only once.
            try x.expectReasons(&.{.removed});
        }
        try expectEqual(0, x.list.items.len);
        // One of those that repeat leads to the next of them. Here the program removes all, so there is only the other entry.
        try x.put(22, "08:00", 22, "09:00", "each day");
        x.list.items[0].repeat = .{ .every = .day };
        try x.put(25, "10:00", 25, "11:00", "e");
        x.list.items[1].repeat = .{ .every = .day, .times = 2 };
        p.setCurrent(0);
        p.entriesChanged();
        try app.check();
        try x.key(.delete, .{});
        try expectText("e", names.current(&x));
        try expectEqual(day(2026, 12, 25), p.occurrence.?);
        // It stays if the program refuses.
        x.refuses = true;
        x.reasons.clearRetainingCapacity();
        try x.key(.delete, .{});
        try expectText("e", names.current(&x));
        try x.expectReasons(&.{});
    }
}

test "removing the last entry of a day in an agenda leads to this day" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.kind = .agenda;
    p.shows_empty_days = true;
    p.showDay(day(2026, 12, 2));
    try x.put(4, "10:00", 4, "11:00", "a");
    try x.list.append(testing.allocator, .{ .start = momentOf(4, "00:00"), .end = momentOf(5, "00:00"), .name = "whole", .all_day = true });
    try x.put(5, "10:00", 5, "11:00", "b");
    try x.put(20, "10:00", 20, "11:00", "far");
    p.entriesChanged();
    try app.check();
    _ = p.group.widget.takeFocus();
    // First to the other one of this day.
    p.setCurrent(1);
    try app.check();
    try x.key(.delete, .{});
    try expectEqual(0, p.current.?);
    x.reasons.clearRetainingCapacity();
    try x.key(.delete, .{});
    try expectEqual(null, p.current);
    try expectEqual(day(2026, 12, 4), p.current_day.?);
    try x.expectReasons(&.{.removed});
    // The keys go on from there, and there is nothing more to remove.
    try x.key(.delete, .{});
    try expectEqual(2, x.list.items.len);
    try x.key(.down, .{});
    try expectEqual(0, p.current.?);
    // The last one of a day leads to the next day, if others are left there.
    try x.put(4, "10:00", 4, "11:00", "c");
    try x.put(4, "12:00", 4, "13:00", "d");
    x.list.items[0].start = momentOf(6, "10:00");
    x.list.items[0].end = momentOf(6, "11:00");
    p.setCurrent(3);
    p.entriesChanged();
    try app.check();
    try x.key(.delete, .{});
    try expectEqual(day(2026, 12, 5), p.current_day.?);
    // What was scrolled stays there.
    p.setCurrent(1);
    p.show(1);
    try app.check();
    p.area.scrollBy(0, 5 * p.sizes.row);
    try app.check();
    const y = p.area.y;
    try expect(0 < y);
    try x.key(.delete, .{});
    try app.check();
    try expectEqual(day(2026, 12, 20), p.current_day.?);
    try expectEqual(y, p.area.y);
    // If that was scrolled away it comes back. Of those at the same time also one with a lower number is the next one.
    x.list.clearRetainingCapacity();
    try x.put(3, "10:00", 3, "11:00", "first");
    try x.put(3, "10:00", 3, "11:00", "second");
    try x.put(9, "10:00", 9, "11:00", "later");
    p.entriesChanged();
    p.setCurrent(1);
    p.area.scrollBy(0, 1e6);
    try app.check();
    try expect(p.area.view.intersect(p.entryRect(0).?).isEmpty());
    try x.key(.delete, .{});
    try app.check();
    try expectEqual(0, p.current.?);
    try expect(p.area.view.intersect(p.entryRect(0).?).eql(p.entryRect(0).?));
}

test "the keys scroll an agenda to the days without entries" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.kind = .agenda;
    p.shows_empty_days = true;
    p.showDay(day(2026, 12, 2));
    try x.put(4, "10:00", 4, "11:00", "a");
    p.entriesChanged();
    try app.check();
    _ = p.group.widget.takeFocus();
    const lineOf = struct {
        fn of(planner: *const calendar.Planner) i32 {
            const d = planner.current_day orelse return 3;
            const n = d.number() - planner.first.number();
            return n + @intFromBool(2 < n);
        }
    }.of;
    // 90 names and an entry.
    const row = p.sizes.row;
    const high = p.area.view.h;
    try x.key(.end, .{});
    try app.check();
    try expectEqual(day(2027, 3, 1), p.current_day.?);
    try expectEqual(91 * row - high, p.area.y);
    // A page is no more than can be seen, and each time the line is there.
    var pages: usize = 0;
    while (lineOf(p) != 0) : (pages += 1) {
        const old = lineOf(p);
        try x.key(.page_up, .{});
        try app.check();
        const line = lineOf(p);
        try expect(line < old and (old - line) * row <= high and pages < 20);
        try expect(p.area.y <= line * row and (line + 1) * row <= p.area.y + high);
    }
    try expect(3 < pages);
    try expectEqual(0, p.area.y);
    try x.key(.page_down, .{});
    try expect(5 < lineOf(p));
}

test "an agenda scrolls while something is dragged in it" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const delay = calendar.Planner.turn_delay;
    defer calendar.Planner.turn_delay = delay;
    calendar.Planner.turn_delay = 0.1;
    // Also what is for whole days.
    try x.list.append(testing.allocator, .{ .start = momentOf(2, "00:00"), .end = momentOf(3, "00:00"), .name = "a", .all_day = true });
    try x.put(2, "11:00", 2, "12:00", "each day");
    x.list.items[1].repeat = .{ .every = .day };
    p.kind = .agenda;
    p.entriesChanged();
    p.showDay(day(2026, 12, 2));
    try app.check();
    const from = p.entryRect(0).?;
    const view = p.area.view;
    const first = p.first;
    const at = [2]i32{ view.centerX(), view.bottom() - 3 };
    try holdTo(&x.s, x.window, .{ from.centerX(), from.centerY() }, at);
    const old = p.offered.?.start;
    for (0..12) |_| try app.wait(0.06);
    try expect(0 < p.area.y);
    try expect(old < p.offered.?.start);
    // The days stay the same ones, also at the sides.
    try moveTo(&x.s, x.window, view.right() + 3, view.centerY());
    for (0..5) |_| try app.wait(0.06);
    try expectEqual(first, p.first);
    const y = p.area.y;
    try app.wait(0.06);
    try expectEqual(y, p.area.y);
    // Below the planner it is the last day that is seen, also if there are no more.
    p.area.scrollBy(0, 1e6);
    try moveTo(&x.s, x.window, view.centerX(), view.bottom() + 40);
    try expectEqual(day(2027, 3, 1).number(), @divFloor(p.offered.?.start, 86400));
    p.area.scrollBy(0, -1000);
    try moveTo(&x.s, x.window, view.centerX(), view.centerY());
    // The day whose lines begin above the view is the one at its top.
    const to = p.offered.?.start;
    try mouse(&x.s, x.window, view.centerX(), view.centerY(), false);
    try expectEqual(to, x.list.items[1].start.number());
}

test "moving an entry of a planner to a day" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    try x.put(22, "22:00", 23, "01:30", "Call");
    // It keeps its time, and is shown there.
    try p.moveToDay(0, null, day(2027, 2, 10));
    const february: calendar.Moment = .{ .date = day(2027, 2, 10), .time = timeOf("22:00") };
    try x.expectTimes(0, february, .{ .date = day(2027, 2, 11), .time = timeOf("01:30") });
    try x.expectReasons(&.{.changed});
    try expectEqual(0, p.current);
    try expect(p.shownDays().contains(day(2027, 2, 10)));
    // It is there already.
    try p.moveToDay(0, null, day(2027, 2, 10));
    try x.expectReasons(&.{});
    // The program may refuse it, and one that cannot be changed stays.
    for (0..3) |i| {
        x.refuses = i == 0;
        x.list.items[0].read_only = i == 1;
        if (i == 2) p.setSource(.{ .context = &x, .vtable = &PlannerTest.fixed_ones });
        try p.moveToDay(0, null, day(2026, 12, 24));
        try expectEqual(february, x.list.items[0].start);
        try x.expectReasons(&.{});
    }
    x.refuses = false;
    x.list.items[0].read_only = false;
    p.setSource(.{ .context = &x, .vtable = &PlannerTest.all });
    // A task without a date is due on that day, also if its hidden entry has the same one.
    x.list.clearRetainingCapacity();
    try x.list.append(testing.allocator, .{ .start = momentOf(1, "00:00"), .end = momentOf(1, "00:00"), .all_day = true, .check = false, .hidden = true });
    p.entriesChanged();
    x.list.items[0].name = "Thing";
    try p.moveToDay(0, null, day(2026, 12, 1));
    try x.expectReasons(&.{.changed});
    try expect(x.list.items[0].all_day);
    try x.expectTimes(0, momentOf(1, "00:00"), momentOf(2, "00:00"));
    // Of one that repeats it is this one, or the first one, whatever the current one is.
    x.list.clearRetainingCapacity();
    try x.put(21, "09:00", 21, "10:00", "each day");
    x.list.items[0].repeat = .{ .every = .day };
    try x.put(21, "12:00", 21, "13:00", "other");
    p.setCurrent(1);
    try p.moveToDay(0, day(2026, 12, 23), day(2026, 12, 25));
    try expectEqual(day(2026, 12, 23), x.told_day);
    try x.expectTimes(0, momentOf(23, "09:00"), momentOf(23, "10:00"));
    try expectEqual(day(2026, 12, 25), p.occurrence);
    try p.moveToDay(0, null, day(2026, 12, 22));
    try expectEqual(day(2026, 12, 23), x.told_day);
    try x.expectTimes(0, momentOf(22, "09:00"), momentOf(22, "10:00"));
    // The day is that in the planner, and the program hears that of the entry.
    const tokyo = calendar.Zone.fromRule("Asia/Tokyo", "JST-9").?;
    p.zone = &calendar.Zone.utc;
    x.list.clearRetainingCapacity();
    try x.put(24, "03:00", 24, "04:00", "there");
    x.list.items[0].zone = &tokyo;
    p.entriesChanged();
    try p.moveToDay(0, null, day(2026, 12, 25));
    try x.expectTimes(0, momentOf(26, "03:00"), momentOf(26, "04:00"));
}

test "what cannot be dragged from a list into a planner" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    try t.putTask();
    const place = x.at(24, "11:05");
    const old = x.list.items[0];
    // The program does not know it, or it cannot be changed, or an agenda without entries has no place for it.
    for (0..4) |i| {
        x.carried = if (i == 0) null else 0;
        x.list.items[0].read_only = i == 1;
        p.kind = if (i == 2) .agenda else .days;
        if (i == 3) p.setSource(.{ .context = x, .vtable = &PlannerTest.fixed_ones });
        p.entriesChanged();
        try app.check();
        try t.hold(place);
        try expectEqual(null, p.offered);
        try expectEqual(null, p.arriving);
        try mouse(&x.s, x.window, place[0], place[1], false);
        x.list.items[0].read_only = false;
        try testing.expectEqualDeep(old, x.list.items[0]);
        try x.expectReasons(&.{});
    }
    p.setSource(.{ .context = x, .vtable = &PlannerTest.all });
    // The program does not want it there.
    x.refuses = true;
    try t.drop(place);
    try testing.expectEqualDeep(old, x.list.items[0]);
    try expectEqual(null, p.current);
    try x.expectReasons(&.{});
    x.refuses = false;
    // Without the row there are no whole days, but what is for them stays that.
    try t.drop(place);
    try x.expectTimes(0, momentOf(24, "00:00"), momentOf(25, "00:00"));
    x.list.items[0].all_day = false;
    x.list.items[0].end = momentOf(24, "01:00");
    t.showAll();
    try app.check();
    const above = [2]i32{ place[0], 3 };
    try t.drop(above);
    try x.expectTimes(0, momentOf(24, "00:00"), momentOf(24, "01:00"));
    // From there it goes on over the hours.
    try t.hold(above);
    try expectEqual(null, p.offered);
    try moveTo(&x.s, x.window, place[0], place[1]);
    try expect(p.offered != null);
    // And it does not have to be here at the end.
    x.list.clearRetainingCapacity();
    p.entriesChanged();
    x.carried = 5;
    x.reasons.clearRetainingCapacity();
    try mouse(&x.s, x.window, place[0], place[1], false);
    try x.expectReasons(&.{});
}

test "dragging what repeats, or is in another zone, into a planner" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    p.all_day_row = true;
    try x.put(21, "09:00", 21, "10:00", "each day");
    x.list.items[0].repeat = .{ .every = .day };
    p.entriesChanged();
    try app.check();
    // Another one than the current one, which is a later one of those that repeat.
    p.current = 0;
    p.occurrence = day(2026, 12, 23);
    try t.putTask();
    x.carried = 1;
    p.group.widget.redraw();
    try app.check();
    const current = x.at(23, "09:30");
    const area: flitz.Rectangle = .init(current[0], current[1], 20, 10);
    const before = brightness(x.window, area);
    try t.hold(x.at(25, "14:00"));
    // The current one is not what is moved.
    try app.check();
    try expectEqual(before, brightness(x.window, area));
    try mouse(&x.s, x.window, x.at(25, "14:00")[0], x.at(25, "14:00")[1], false);
    try app.check();
    try expectEqual(null, x.told_day);
    try x.expectTimes(1, momentOf(25, "14:00"), momentOf(25, "14:00"));
    try expectEqual(1, p.current);
    try expectEqual(null, p.occurrence);
    // For one that repeats it is the first of them.
    x.carried = 0;
    try t.drop(x.at(23, "11:00"));
    try expectEqual(day(2026, 12, 21), x.told_day);
    try x.expectTimes(0, momentOf(23, "11:00"), momentOf(23, "12:00"));
    try expectEqual(day(2026, 12, 23), p.occurrence);
    // The program hears the times of the zone of the entry.
    const tokyo = calendar.Zone.fromRule("Asia/Tokyo", "JST-9").?;
    p.zone = &calendar.Zone.utc;
    x.list.items[1].zone = &tokyo;
    x.carried = 1;
    p.entriesChanged();
    try app.check();
    try t.drop(x.at(22, "16:00"));
    try x.expectTimes(1, momentOf(23, "01:00"), momentOf(23, "01:00"));
}

test "dragging from a list into a month of a planner, and to other days" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    const window = x.window;
    const delay = calendar.Planner.turn_delay;
    defer calendar.Planner.turn_delay = delay;
    calendar.Planner.turn_delay = 0.2;
    try t.putTask();
    p.kind = .month;
    p.showDay(day(2026, 12, 23));
    p.entriesChanged();
    try app.check();
    const middle = struct {
        fn of(planner: *const calendar.Planner, d: flitz.Date) [2]i32 {
            const r = planner.columnRect(d.number() - planner.first.number());
            return .{ r.centerX(), r.centerY() };
        }
    }.of;
    try t.drop(middle(p, day(2026, 12, 16)));
    try x.expectTimes(0, momentOf(16, "00:00"), momentOf(17, "00:00"));
    try expect(x.list.items[0].all_day);
    x.list.items[0].all_day = false;
    x.list.items[0].start = momentOf(16, "22:00");
    x.list.items[0].end = momentOf(17, "02:00");
    t.showAll();
    try app.check();
    try t.drop(middle(p, day(2026, 12, 10)));
    try x.expectTimes(0, momentOf(10, "22:00"), momentOf(11, "02:00"));

    // Held at a side it goes to other days, where the mouse need not move for that.
    p.kind = .days;
    p.showDay(day(2026, 12, 23));
    p.entriesChanged();
    // Its places are not those of the window.
    const beside = 60;
    p.group.widget.resize(.init(beside, 0, 740, 400));
    try app.check();
    x.reasons.clearRetainingCapacity();
    const place = [2]i32{ beside + x.at(23, "11:00")[0], x.at(23, "11:00")[1] };
    try t.hold(place);
    try expect(!try waitForPage(p, 0.4));
    try moveTo(&x.s, window, beside + p.area.view.x + 5, place[1]);
    try expect(!try waitForPage(p, 0.1));
    try expect(try waitForPage(p, 2));
    try expectEqual(day(2026, 12, 14), p.first);
    try expectEqual(momentOf(14, "11:00").number(), p.offered.?.start);
    // Outside of the planner it stops.
    try moveTo(&x.s, window, DragTest.row[0], 300);
    try expect(!try waitForPage(p, 0.5));
    try moveTo(&x.s, window, place[0], place[1]);
    try mouse(&x.s, window, place[0], place[1], false);
    try x.expectTimes(0, momentOf(16, "11:00"), momentOf(16, "15:00"));
    try x.expectReasons(&.{ .turned, .changed });
    // Near the lower edge it scrolls.
    try app.check();
    const y = p.area.y;
    try t.hold(.{ place[0], p.area.view.bottom() - 3 });
    try app.wait(0.1);
    try app.wait(0.1);
    try expect(y < p.area.y);
    // It may go away meanwhile.
    p.group.widget.destroy();
    try mouse(&x.s, window, place[0], place[1], false);
}

test "dragging into a planner while a name is edited" {
    var t: DragTest = undefined;
    try t.begin();
    const x = &t.x;
    defer x.finish();
    const p = x.p;
    try x.put(22, "10:00", 22, "12:00", "Call");
    try t.putTask();
    x.carried = 1;
    // Else a click in the list would end the editing.
    t.list.group.widget.flags.click_to_focus = false;
    p.setCurrent(0);
    try app.check();
    try expect(p.group.widget.takeFocus());
    try x.key(.f2, .{});
    try app.check();
    try typeText(&x.s, x.window, "Talk");
    // The field takes the text itself.
    try expect(p.renaming != null);
    const r = p.editor.?.widget.rect;
    try t.hold(.{ r.centerX(), r.centerY() });
    try expect(p.renaming != null);
    try expectEqual(null, p.arriving);
    const place = x.at(24, "11:00");
    try moveTo(&x.s, x.window, place[0], place[1]);
    try expect(p.arriving != null);
    try mouse(&x.s, x.window, place[0], place[1], false);
    try expectEqual(null, p.renaming);
    try expectText("Talk", x.list.items[0].name);
    try x.expectTimes(1, momentOf(24, "00:00"), momentOf(25, "00:00"));
}

fn brightness(window: *flitz.Window, r: flitz.Rectangle) usize {
    var sum: usize = 0;
    for (0..@intCast(r.h)) |y| for (0..@intCast(r.w)) |x| {
        const v: u32 = @bitCast(window.surface.at(@intCast(@as(usize, @intCast(r.x)) + x), @intCast(@as(usize, @intCast(r.y)) + y)));
        sum += v & 0xff;
    };
    return sum;
}

test "tasks in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const click = struct {
        fn click(t: *PlannerTest, r: flitz.Rectangle) !void {
            try mouse(&t.s, t.window, r.centerX(), r.centerY(), true);
            try mouse(&t.s, t.window, r.centerX(), r.centerY(), false);
        }
    }.click;
    try x.put(22, "10:30", 22, "10:30", "Call");
    try x.put(21, "09:00", 21, "10:00", "Meeting");
    try x.put(24, "00:00", 24, "00:00", "Water");
    try x.put(23, "09:00", 23, "09:00", "Not now");
    x.list.items[0].check = false;
    x.list.items[0].read_only = true;
    x.list.items[2].check = false;
    x.list.items[2].all_day = true;
    x.list.items[2].repeat = .{ .every = .day, .interval = 2 };
    x.list.items[3].hidden = true;
    for ([_]calendar.Planner.Kind{ .days, .month, .agenda }) |kind| {
        p.kind = kind;
        p.entriesChanged();
        p.showDay(day(2026, 12, 21));
        p.setCurrent(null);
        x.list.items[0].check = false;
        x.list.items[2].start.date = day(2026, 12, 24);
        x.list.items[2].end.date = day(2026, 12, 24);
        try app.check();
        // Only tasks have a box, inside of what is drawn for them.
        try expectEqual(null, try p.checkRect(1));
        try expectEqual(null, try p.checkRect(3));
        try expectEqual(null, p.entryRect(3));
        const r = (try p.checkRect(0)).?;
        try expectEqual(r, r.intersect(p.entryRect(0).?));
        const before = brightness(x.window, r);
        try click(&x, r);
        try expectEqual(true, x.list.items[0].check.?);
        try expectEqual(0, p.current.?);
        try x.expectReasons(&.{ .selected, .checked });
        try app.check();
        try expect(brightness(x.window, r) < before);
        // Clicking twice is not a double click, but turns it off and on again.
        try click(&x, r);
        try click(&x, r);
        try expectEqual(true, x.list.items[0].check.?);
        try x.expectReasons(&.{ .checked, .checked });
        try x.key(.space, .{});
        try expectEqual(false, x.list.items[0].check.?);
        try x.expectReasons(&.{.checked});
        // Not if the button goes up elsewhere, and this does not move it.
        try x.drag(.{ r.centerX(), r.centerY() }, .{ r.centerX(), r.centerY() + 60 });
        try expectEqual(false, x.list.items[0].check.?);
        try expectEqual(momentOf(22, "10:30"), x.list.items[0].start);
        // Nor if the program does not want it.
        x.refuses = true;
        try click(&x, r);
        try expectEqual(false, x.list.items[0].check.?);
        try x.expectReasons(&.{});
        x.refuses = false;

        // Of those that repeat only the first one can be checked. Here it is on another day then.
        const later = p.occurrenceRect(2, day(2026, 12, 26)).?;
        const first = p.occurrenceRect(2, day(2026, 12, 24)).?;
        const box = (try p.checkRect(2)).?;
        const beside = flitz.Rectangle.init(later.x + box.x - first.x, later.y + box.y - first.y, box.w, box.h);
        try click(&x, beside);
        try expectEqual(day(2026, 12, 26), p.occurrence.?);
        try expectEqual(day(2026, 12, 24), x.list.items[2].start.date);
        try x.expectReasons(&.{.selected});
        // As anywhere else on it, a double click is for the program.
        try click(&x, beside);
        try x.expectReasons(&.{.activated});
        try x.key(.space, .{});
        try x.expectReasons(&.{});
        try click(&x, box);
        try app.check();
        try expectEqual(day(2026, 12, 26), x.list.items[2].start.date);
        try expectEqual(day(2026, 12, 26), p.occurrence.?);
        try x.expectReasons(&.{ .selected, .checked });
        // An appointment has none.
        p.setCurrent(1);
        try app.check();
        try x.key(.space, .{});
        try x.expectReasons(&.{});
    }
    // One that is hidden is on no day.
    p.kind = .days;
    p.entriesChanged();
    p.showDay(day(2027, 3, 1));
    p.show(3);
    try expectEqual(day(2027, 3, 1), p.first);
    // From right to left the box is at the right.
    p.showDay(day(2026, 12, 21));
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    try expect(p.entryRect(0).?.centerX() < (try p.checkRect(0)).?.x);
    try click(&x, (try p.checkRect(0)).?);
    try expectEqual(true, x.list.items[0].check.?);
    // There is only one time in the tooltip.
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const r = p.entryRect(0).?;
    try moveTo(&x.s, x.window, r.centerX(), r.centerY());
    try app.wait(1);
    try expectText("Call\n10:30", tipText().?);
    // Without a function for it the box only shows what it is.
    p.setSource(.{ .context = &x, .vtable = &PlannerTest.fixed_ones });
    try app.check();
    x.reasons.clearRetainingCapacity();
    try click(&x, (try p.checkRect(0)).?);
    try x.expectReasons(&.{.selected});
    try expectEqual(true, x.list.items[0].check.?);
}

test "moving and adding with the mouse in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    try x.put(22, "10:10", 22, "11:10", "a");
    // To the next day, where it begins at a multiple of 15 minutes. The program hears of it once.
    try holdTo(&x.s, x.window, x.at(22, "10:40"), x.at(23, "12:42"));
    try expectEqual(.move, x.s.headless.cursor);
    try x.expectTimes(0, momentOf(22, "10:10"), momentOf(22, "11:10"));
    try x.expectReasons(&.{.selected});
    const to = x.at(23, "12:42");
    // It is seen there already.
    const plain = x.window.surface.at(@intCast(x.at(24, "12:42")[0]), @intCast(to[1]));
    try expect(!std.meta.eql(plain, x.window.surface.at(@intCast(p.columnRect(2).x + 3), @intCast(to[1]))));
    try mouse(&x.s, x.window, to[0], to[1], false);
    try x.expectTimes(0, momentOf(23, "12:15"), momentOf(23, "13:15"));
    try x.expectReasons(&.{.changed});
    try expectEqual(0, p.current.?);
    try expect(x.s.headless.cursor != .move);

    // The edges.
    const top = x.at(23, "12:15");
    try moveTo(&x.s, x.window, top[0], top[1] + 1);
    try expectEqual(.ns, x.s.headless.cursor);
    try moveTo(&x.s, x.window, top[0], x.at(23, "12:45")[1]);
    try expect(x.s.headless.cursor != .ns);
    try x.drag(.{ top[0], top[1] + 1 }, x.at(23, "11:31"));
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "13:15"));
    const bottom = x.at(23, "13:15");
    try x.drag(.{ bottom[0], bottom[1] - 3 }, x.at(23, "14:29"));
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "14:30"));
    // It does not get shorter than a step, from either end.
    const upper = x.at(23, "11:30");
    try x.drag(.{ upper[0], upper[1] + 1 }, x.at(23, "16:00"));
    try x.expectTimes(0, momentOf(23, "14:15"), momentOf(23, "14:30"));
    try x.drag(.{ upper[0], x.at(23, "14:15")[1] + 1 }, x.at(23, "11:31"));
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "14:30"));
    try x.drag(.{ bottom[0], x.at(23, "14:30")[1] - 3 }, x.at(23, "09:00"));
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "11:45"));
    try x.expectReasons(&.{ .changed, .changed, .changed, .changed, .changed });
    // A click changes nothing, nor does going back to where it was.
    try single(&x.s, x.window, x.at(23, "11:37")[0], x.at(23, "11:37")[1], .{});
    try app.check();
    const middle = x.at(23, "11:37");
    try holdTo(&x.s, x.window, middle, x.at(24, "13:00"));
    try moveTo(&x.s, x.window, middle[0], middle[1]);
    try mouse(&x.s, x.window, middle[0], middle[1], false);
    try x.expectReasons(&.{});
    // The escape key, after which the mouse does nothing more.
    try holdTo(&x.s, x.window, middle, x.at(24, "13:00"));
    try x.key(.escape, .{});
    try expectEqual(null, p.offered);
    try moveTo(&x.s, x.window, middle[0], middle[1] + 50);
    try mouse(&x.s, x.window, middle[0], middle[1] + 50, false);
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "11:45"));
    try x.expectReasons(&.{});
    // The program may refuse it.
    x.refuses = true;
    try x.drag(middle, x.at(24, "13:00"));
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "11:45"));
    x.refuses = false;
    x.list.items[0].read_only = true;
    try x.drag(middle, x.at(24, "13:00"));
    try x.expectTimes(0, momentOf(23, "11:30"), momentOf(23, "11:45"));
    x.list.items[0].read_only = false;
    try x.expectReasons(&.{});

    // Dragging where there is nothing adds one, whose name can be typed at once.
    try x.drag(x.at(25, "09:05"), x.at(25, "10:20"));
    try x.expectTimes(0, momentOf(25, "09:00"), momentOf(25, "10:30"));
    try x.expectReasons(&.{ .selected, .added });
    try expectEqual(0, p.current.?);
    try typeText(&x.s, x.window, "New one");
    try press(&x.s, x.window, .enter, "");
    try expectText("New one", x.list.items[0].name);
    try expect(p.group.widget.isFocused());
    // Upwards, with a name that is not kept.
    try x.drag(x.at(26, "12:05"), x.at(26, "10:20"));
    try x.expectTimes(0, momentOf(26, "10:15"), momentOf(26, "12:15"));
    try typeText(&x.s, x.window, "x");
    try press(&x.s, x.window, .escape, "");
    try expectText("", x.list.items[0].name);
    // A click elsewhere keeps it.
    try expect(try p.startRename(0));
    try typeText(&x.s, x.window, "Kept");
    const free = x.at(27, "09:05");
    try single(&x.s, x.window, free[0], free[1], .{});
    try app.check();
    try expectText("Kept", x.list.items[0].name);
    try expectEqual(null, p.renaming);
    // A double click adds one of the usual length, one click does not.
    try expectEqual(3, x.list.items.len);
    try mouse(&x.s, x.window, free[0], free[1], true);
    try mouse(&x.s, x.window, free[0], free[1], false);
    try expectEqual(4, x.list.items.len);
    try x.expectTimes(0, momentOf(27, "09:00"), momentOf(27, "10:00"));
    try press(&x.s, x.window, .escape, "");
    // On an entry it tells the program.
    x.reasons.clearRetainingCapacity();
    const old = x.at(25, "10:00");
    try single(&x.s, x.window, old[0], old[1], .{});
    try mouse(&x.s, x.window, old[0], old[1], true);
    try mouse(&x.s, x.window, old[0], old[1], false);
    try x.expectReasons(&.{ .selected, .activated });
    // Two clicks are no double click if the first one was for something else.
    try single(&x.s, x.window, old[0], old[1], .{});
    x.p.setCurrent(1);
    try mouse(&x.s, x.window, old[0], old[1], true);
    try mouse(&x.s, x.window, old[0], old[1], false);
    try x.expectReasons(&.{.selected});
    try expectEqual(4, x.list.items.len);
    // Not over the hours at the side.
    try x.drag(.{ p.area.view.x + 5, free[1] }, .{ p.area.view.x + 5, free[1] + 50 });
    try expectEqual(4, x.list.items.len);

    // Near the lower edge it scrolls, to the end of the day.
    const low = [2]i32{ old[0], p.area.view.bottom() - 2 };
    try holdTo(&x.s, x.window, old, low);
    const deadline = app.now() + 5 * std.time.ns_per_s;
    while (p.area.y + p.area.view.h < p.area.content.h and app.now() < deadline) try app.wait(0.05);
    try expectEqual(p.area.content.h, p.area.y + p.area.view.h);
    const last = p.offered.?;
    try mouse(&x.s, x.window, low[0], low[1], false);
    try expect(momentOf(25, "21:00").number() < last.start and last.start < momentOf(26, "00:00").number());
    try expectEqual(last.start, x.list.items[3].start.number());
    // An end can go to midnight, which is the start of the next day.
    try x.put(27, "22:00", 27, "22:30", "late");
    const late = x.at(27, "22:30");
    try x.drag(.{ late[0], late[1] - 3 }, .{ late[0], 399 });
    try x.expectTimes(x.list.items.len - 1, momentOf(27, "22:00"), momentOf(28, "00:00"));
    try expectEqual(x.list.items.len - 1, p.current.?);
}

test "whole days in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const wholeDays = struct {
        fn put(t: *PlannerTest, d: i32, d2: i32, name: []const u8) !void {
            try t.list.append(testing.allocator, .{ .start = momentOf(d, "00:00"), .end = momentOf(d2, "00:00"), .name = name, .all_day = true });
            t.p.entriesChanged();
            try app.check();
        }
    }.put;
    // Without any there is no room for them, unless the user can add some.
    const top = p.area.view.y;
    try expectEqual(0, p.shown_rows);
    try wholeDays(&x, 19, 23, "a");
    try expectEqual(1, p.shown_rows);
    try expectEqual(top + p.sizes.row, p.area.view.y);
    p.all_day_row = true;
    p.group.widget.relayout();
    try app.check();
    try expectEqual(2, p.shown_rows);
    try wholeDays(&x, 22, 23, "b");
    try wholeDays(&x, 23, 26, "c");
    try wholeDays(&x, 27, 31, "d");
    // Whatever the times are.
    x.list.items[1].start = momentOf(22, "09:00");
    x.list.items[1].end = momentOf(22, "09:00");
    p.entriesChanged();
    try app.check();
    // Also the day in which it ends.
    x.list.items[2].end = momentOf(25, "14:00");
    p.entriesChanged();
    try app.check();
    const a = p.entryRect(0).?;
    const b = p.entryRect(1).?;
    const c = p.entryRect(2).?;
    try expectEqual(p.columnRect(0).x + 1, a.x);
    try expect(p.columnRect(1).x < a.right() and a.right() < p.columnRect(1).right());
    try expectEqual(p.columnRect(1).x + 1, b.x);
    try expect(a.bottom() <= b.y and c.y == a.y);
    try expect(p.columnRect(4).x < c.right() and c.right() < p.columnRect(5).x);
    try expectEqual(2, p.entryAtPlace(c.centerX(), c.centerY()).?);
    try expectEqual(null, p.entryAtPlace(c.centerX(), c.bottom() + 5));

    // Moving one to other days. Its start may be out of sight.
    const step = p.columnRect(1).x - p.columnRect(0).x;
    try x.drag(.{ a.x + 20, a.centerY() }, .{ a.x + 20 + step, a.centerY() });
    try x.expectTimes(3, momentOf(20, "00:00"), momentOf(24, "00:00"));
    try expect(x.list.items[3].all_day);
    try x.expectReasons(&.{ .selected, .changed });
    // The ends. Now the order is b, c, d, a.
    const old_c = p.entryRect(1).?;
    try moveTo(&x.s, x.window, old_c.right() - 2, old_c.centerY());
    try expectEqual(.we, x.s.headless.cursor);
    try x.drag(.{ old_c.right() - 2, old_c.centerY() }, .{ p.columnRect(6).centerX(), 300 });
    try x.expectTimes(3, momentOf(23, "00:00"), momentOf(28, "00:00"));
    const long_c = p.entryRect(3).?;
    try x.drag(.{ long_c.x + 1, long_c.centerY() }, .{ p.columnRect(6).centerX(), long_c.centerY() });
    try x.expectTimes(3, momentOf(27, "00:00"), momentOf(28, "00:00"));
    // At least one day.
    const last_c = p.entryRect(3).?;
    try x.drag(.{ last_c.right() - 2, last_c.centerY() }, .{ p.columnRect(0).centerX(), last_c.centerY() });
    try x.expectTimes(3, momentOf(27, "00:00"), momentOf(28, "00:00"));
    x.reasons.clearRetainingCapacity();

    // Down to the hours, where it gets a time, and back.
    try x.put(24, "09:00", 24, "12:00", "e");
    x.list.shrinkRetainingCapacity(5);
    std.mem.swap(PlannerTest.Kept, &x.list.items[0], &x.list.items[4]);
    x.list.shrinkRetainingCapacity(1);
    p.entriesChanged();
    try app.check();
    try expectEqual(1, p.shown_rows);
    const row_y = p.area.view.y - @divTrunc(p.sizes.row, 2);
    const ninth = x.at(24, "09:30");
    // On the way it can be let go anywhere, and it does not scroll there.
    try holdTo(&x.s, x.window, ninth, .{ p.columnRect(4).centerX(), row_y });
    const scrolled = p.area.y;
    try app.wait(0.12);
    try expectEqual(scrolled, p.area.y);
    try expect(p.offered.?.all_day);
    try mouse(&x.s, x.window, p.columnRect(4).centerX(), row_y, false);
    try x.expectTimes(0, momentOf(25, "00:00"), momentOf(26, "00:00"));
    try expect(x.list.items[0].all_day);
    const whole = p.entryRect(0).?;
    try holdTo(&x.s, x.window, .{ whole.centerX(), whole.centerY() }, x.at(23, "10:03"));
    try x.key(.escape, .{});
    try mouse(&x.s, x.window, ninth[0], ninth[1], false);
    try expect(x.list.items[0].all_day);
    try x.drag(.{ whole.centerX(), whole.centerY() }, x.at(23, "10:03"));
    try x.expectTimes(0, momentOf(23, "10:00"), momentOf(23, "11:00"));
    try expect(!x.list.items[0].all_day);
    try x.expectReasons(&.{ .selected, .changed, .changed });

    // Adding some, in both directions, and with a double click.
    try x.drag(.{ p.columnRect(4).centerX(), row_y }, .{ p.columnRect(2).centerX(), row_y });
    try x.expectTimes(0, momentOf(23, "00:00"), momentOf(26, "00:00"));
    try expect(x.list.items[0].all_day);
    try typeText(&x.s, x.window, "Trip");
    try press(&x.s, x.window, .enter, "");
    try expectText("Trip", x.list.items[0].name);
    const free = [2]i32{ p.columnRect(6).centerX(), row_y };
    try single(&x.s, x.window, free[0], free[1], .{});
    try mouse(&x.s, x.window, free[0], free[1], true);
    try mouse(&x.s, x.window, free[0], free[1], false);
    try x.expectTimes(0, momentOf(27, "00:00"), momentOf(28, "00:00"));
    try expect(x.list.items[0].all_day);
    try press(&x.s, x.window, .escape, "");

    // The keys: by days, and in the order of the days with these first.
    _ = p.group.widget.takeFocus();
    p.setCurrent(0);
    try x.key(.left, .{ .alt = true });
    try x.key(.right, .{ .alt = true, .shift = true });
    try x.key(.up, .{ .alt = true });
    try x.expectTimes(2, momentOf(26, "00:00"), momentOf(28, "00:00"));
    try x.key(.home, .{});
    try expectText("Trip", x.list.items[p.current.?].name);
    try x.key(.down, .{});
    try expect(!x.list.items[p.current.?].all_day);
    p.setCurrent(2);
    try x.key(.insert, .{});
    try x.expectTimes(0, momentOf(28, "00:00"), momentOf(29, "00:00"));
    try expect(x.list.items[0].all_day);
    try press(&x.s, x.window, .escape, "");

    // If there are many the last row counts them, and a click there shows them.
    p.showDay(day(2026, 12, 21));
    x.list.clearRetainingCapacity();
    for (0..5) |_| try wholeDays(&x, 22, 24, "many");
    try expectEqual(3, p.shown_rows);
    try expect(p.entryRect(1) != null);
    try expectEqual(null, p.entryRect(2));
    const count_place = [2]i32{ p.columnRect(1).centerX(), p.area.view.y - 5 };
    try expectEqual(null, p.entryAtPlace(count_place[0], count_place[1]));
    try single(&x.s, x.window, count_place[0], count_place[1], .{});
    try app.check();
    try expectEqual(6, p.shown_rows);
    try expect(p.entryRect(4) != null);
    // The arrow at the side goes back.
    const arrow = [2]i32{ p.area.view.x + 5, p.area.view.y - 5 };
    try single(&x.s, x.window, arrow[0], arrow[1], .{});
    try app.check();
    try expectEqual(3, p.shown_rows);
    // One that is hidden is shown if it is needed.
    p.show(4);
    try app.check();
    try expect(p.entryRect(4) != null);
    // The hours keep half of the room.
    for (0..40) |_| try x.list.append(testing.allocator, .{ .start = momentOf(22, "00:00"), .end = momentOf(23, "00:00"), .all_day = true });
    p.entriesChanged();
    try app.check();
    try expect(180 < p.area.view.h);
    try expect(p.shown_rows < p.rows);

    // From right to left the ends are the other way around.
    x.list.shrinkRetainingCapacity(1);
    p.entriesChanged();
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    const r = p.entryRect(0).?;
    try expect(p.columnRect(2).x < r.right() and p.columnRect(1).right() - 1 == r.right());
    try x.drag(.{ r.x + 1, r.centerY() }, .{ p.columnRect(4).centerX(), r.centerY() });
    try x.expectTimes(0, momentOf(22, "00:00"), momentOf(26, "00:00"));
    // Its start stays before its end.
    try x.drag(.{ r.right() - 2, r.centerY() }, .{ p.columnRect(6).centerX(), r.centerY() });
    try x.expectTimes(0, momentOf(25, "00:00"), momentOf(26, "00:00"));
}

test "entries of a planner that repeat" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const setRepeat = struct {
        fn set(t: *PlannerTest, i: usize, r: ?calendar.Repeat) !void {
            t.list.items[i].repeat = r;
            t.p.entriesChanged();
            try app.check();
        }
    }.set;
    const days = struct {
        /// The columns in which an entry begins, as bits.
        fn of(planner: *const calendar.Planner, i: usize) u32 {
            var all: u32 = 0;
            for (planner.pieces.items) |piece| if (piece.entry == i and piece.starts) {
                all |= @as(u32, 1) << @intCast(piece.column);
            };
            return all;
        }
    }.of;
    // Since the 1st, which was a Tuesday.
    try x.put(1, "09:00", 1, "10:00", "a");
    try expectEqual(0, days(p, 0));
    try setRepeat(&x, 0, .{ .every = .week, .weekdays = calendar.Repeat.workdays });
    try expectEqual(0b0011111, days(p, 0));
    try setRepeat(&x, 0, .{ .every = .day, .interval = 2 });
    try expectEqual(0b1010101, days(p, 0));
    try setRepeat(&x, 0, .{ .every = .day, .until = day(2026, 12, 23) });
    try expectEqual(0b0000111, days(p, 0));
    // One that goes over midnight is seen on the day after the last one, too, and on the first day from the one before.
    x.list.items[0].start = momentOf(1, "22:00");
    x.list.items[0].end = momentOf(2, "02:00");
    try setRepeat(&x, 0, .{ .every = .week, .weekdays = .initMany(&.{ .sunday, .wednesday }) });
    try expectEqual(0b1000100, days(p, 0));
    try expectEqual(4, p.pieces.items.len);
    try expectEqual(day(2026, 12, 20), p.pieces.items[0].occurrence.?);
    // For whole days, over the week that is shown and longer.
    x.list.items[0].all_day = true;
    try setRepeat(&x, 0, .{ .every = .week, .interval = 1 });
    try expectEqual(0b0000010, days(p, 0));
    x.list.items[0].end = momentOf(16, "00:00");
    try setRepeat(&x, 0, .{ .every = .week });
    try expectEqual(3, p.rows);
    try expectEqual(3, p.pieces.items.len);

    // Only one of them is the current one, and the program is told which one that was.
    x.list.items[0] = .{ .start = momentOf(1, "09:00"), .end = momentOf(1, "10:00"), .name = "a" };
    try setRepeat(&x, 0, .{ .every = .week, .weekdays = calendar.Repeat.workdays });
    const middle = x.at(23, "09:30");
    try single(&x.s, x.window, middle[0], middle[1], .{});
    try app.check();
    try expectEqual(day(2026, 12, 23), p.occurrence.?);
    const other = x.at(24, "09:30");
    try expect(!std.meta.eql(x.window.surface.at(@intCast(middle[0]), @intCast(middle[1])), x.window.surface.at(@intCast(other[0]), @intCast(other[1]))));
    // Two clicks on different ones are no double click.
    try single(&x.s, x.window, other[0], other[1], .{});
    try app.check();
    try x.expectReasons(&.{ .selected, .selected });
    try expectEqual(day(2026, 12, 24), p.occurrence.?);

    // All of them move. It only begins at another time.
    try x.drag(other, x.at(24, "11:30"));
    try expectEqual(day(2026, 12, 24), x.told_day.?);
    try x.expectTimes(0, momentOf(1, "11:00"), momentOf(1, "12:00"));
    try expectEqual(0b0011111, days(p, 0));
    try expectEqual(day(2026, 12, 24), p.occurrence.?);
    try expectEqual(day(2026, 12, 24), x.seen_day.?);
    // A day later, so they are from Tuesday to Saturday.
    try x.drag(x.at(24, "11:30"), x.at(25, "11:30"));
    try x.expectTimes(0, momentOf(2, "11:00"), momentOf(2, "12:00"));
    try expectEqual(0b0111110, days(p, 0));
    try expectEqual(day(2026, 12, 25), p.occurrence.?);
    // The end, of one that is not the first.
    const low = x.at(25, "12:00");
    try x.drag(.{ low[0], low[1] - 3 }, x.at(25, "13:00"));
    try x.expectTimes(0, momentOf(2, "11:00"), momentOf(2, "13:00"));

    // Only this one: the program makes another entry of it.
    x.moves_all = false;
    try x.drag(x.at(23, "11:30"), x.at(23, "15:30"));
    try expectEqual(2, x.list.items.len);
    try x.expectTimes(1, momentOf(23, "15:00"), momentOf(23, "17:00"));
    try expectEqual(1, p.current.?);
    try expectEqual(null, p.occurrence);
    try expectEqual(null, x.seen_day);
    try expectEqual(0b0111010, days(p, 0));
    try expect(p.occurrenceRect(0, day(2026, 12, 23)) == null and p.occurrenceRect(0, day(2026, 12, 24)) != null);

    // The keys go from one to the next, and through those of the other one.
    _ = p.group.widget.takeFocus();
    try x.key(.home, .{});
    try expectEqual(day(2026, 12, 22), p.occurrence.?);
    try x.key(.down, .{});
    try expectEqual(1, p.current.?);
    try x.key(.down, .{});
    try expectEqual(day(2026, 12, 24), p.occurrence.?);
    try x.key(.right, .{});
    try expectEqual(day(2026, 12, 25), p.occurrence.?);
    try x.key(.up, .{});
    try expectEqual(day(2026, 12, 24), p.occurrence.?);
    try x.key(.down, .{});
    try expectEqual(day(2026, 12, 25), p.occurrence.?);
    x.moves_all = true;
    try x.key(.up, .{ .alt = true });
    try expectEqual(day(2026, 12, 25), x.told_day.?);
    try x.expectTimes(0, momentOf(2, "10:45"), momentOf(2, "12:45"));
    // Renaming is at the one that was chosen.
    try x.key(.f2, .{});
    try expect(p.columnRect(4).contains(p.editor.?.widget.rect.centerX(), p.editor.?.widget.rect.centerY()));
    try press(&x.s, x.window, .escape, "");
    // Another one becomes the current one while one is dragged: neither moves.
    const before = x.list.items[0].start;
    try holdTo(&x.s, x.window, x.at(24, "11:30"), x.at(24, "14:30"));
    p.setCurrent(1);
    try mouse(&x.s, x.window, x.at(24, "14:30")[0], x.at(24, "14:30")[1], false);
    try app.check();
    try expectEqual(before, x.list.items[0].start);
    try x.expectTimes(1, momentOf(23, "15:00"), momentOf(23, "17:00"));
    // In another week the first one that is shown is meant.
    p.setCurrent(null);
    p.showDay(day(2027, 1, 13));
    p.setCurrent(0);
    try app.check();
    try expectEqual(day(2027, 1, 12), p.occurrence.?);
    // If it does not happen there anymore, too.
    try setRepeat(&x, 0, .{ .every = .week, .weekdays = .initMany(&.{.friday}) });
    try expectEqual(day(2027, 1, 15), p.occurrence.?);
    // Those that are longer than a day are beside each other, where two quick clicks are no double click, too.
    x.list.items[1] = .{ .start = momentOf(1, "09:00"), .end = momentOf(2, "15:00"), .name = "b" };
    try setRepeat(&x, 1, .{ .every = .day });
    const beside = [_]flitz.Rectangle{ p.occurrenceRect(1, day(2027, 1, 10)).?, p.occurrenceRect(1, day(2027, 1, 11)).? };
    const both = x.at(11, "12:00")[1];
    x.reasons.clearRetainingCapacity();
    for ([_]i32{ beside[0].right() - 1, beside[1].x }) |place| {
        try mouse(&x.s, x.window, place, both, true);
        try mouse(&x.s, x.window, place, both, false);
    }
    try x.expectReasons(&.{ .selected, .selected });
    p.setCurrent(0);
    try app.check();
    x.refuses = true;
    try x.key(.delete, .{});
    try expectEqual(day(2027, 1, 15), x.told_day.?);
    try expectEqual(day(2027, 1, 15), p.occurrence.?);
    try setRepeat(&x, 0, .{ .every = .day, .times = 0 });
    try expectEqual(null, p.current);
    try expectEqual(null, p.occurrence);
}

test "the numbers of the weeks in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    p.kind = .month;
    p.entriesChanged();
    p.showDay(day(2026, 12, 15));
    try app.check();
    const before = (try p.group.widget.measure()).w;
    const view = p.area.view;
    try expectEqual(view.x, p.columnRect(0).x);
    p.shows_weeks = true;
    p.group.widget.relayout();
    try app.check();
    const side = p.sizes.side;
    try expect(0 < side);
    try expectEqual(before + side, (try p.group.widget.measure()).w);
    // Every day is at the mouse where it is seen, and all of the room is used.
    for ([_]bool{ false, true }) |right_to_left| {
        app.setRightToLeft(right_to_left);
        try app.check();
        try expectEqual(if (right_to_left) view.right() - side else view.x + side, if (right_to_left) p.columnRect(0).right() else p.columnRect(0).x);
        try expectEqual(if (right_to_left) view.x else view.right(), if (right_to_left) p.columnRect(6).x else p.columnRect(6).right());
        for ([_]i32{ 1, 7, 10, 13, 20, 29 }) |column| {
            const r = p.columnRect(column);
            for ([_]i32{ r.x, r.right() - 1 }) |at| {
                for (0..2) |_| {
                    try mouse(&x.s, x.window, at, r.bottom() - 4, true);
                    try mouse(&x.s, x.window, at, r.bottom() - 4, false);
                }
                try expectEqual(1, x.list.items.len);
                try expectEqual(p.first.addDays(column).?, x.list.items[0].start.date);
                try press(&x.s, x.window, .escape, "");
                x.list.clearRetainingCapacity();
                p.entriesChanged();
                p.setCurrent(null);
                try app.check();
            }
        }
        // Beside them nothing happens.
        x.reasons.clearRetainingCapacity();
        const at = if (right_to_left) view.right() - 3 else view.x + 3;
        for (0..2) |_| {
            try mouse(&x.s, x.window, at, p.columnRect(7).centerY(), true);
            try mouse(&x.s, x.window, at, p.columnRect(7).centerY(), false);
        }
        try expectEqual(0, x.list.items.len);
        try expectEqual(0, x.reasons.items.len);
        try expect(!p.all_rows);
    }
    app.setRightToLeft(false);
    try app.check();
    // They change with the weeks: 2026 has a week 53, and January 2027 begins in it.
    const number: flitz.Rectangle = .init(view.x, p.columnRect(28).y + 1, side - 1, p.sizes.row - 1);
    const last = try pixelsIn(x.window, number);
    defer testing.allocator.free(last);
    p.showDay(day(2027, 1, 15));
    try app.check();
    const first = try pixelsIn(x.window, .init(view.x, p.columnRect(0).y + 1, side - 1, p.sizes.row - 1));
    defer testing.allocator.free(first);
    try testing.expectEqualSlices(u32, last, first);
    const second = try pixelsIn(x.window, .init(view.x, p.columnRect(7).y + 1, side - 1, p.sizes.row - 1));
    defer testing.allocator.free(second);
    try expect(!std.mem.eql(u32, first, second));
    // With other first days it is still that of the Thursday.
    const saved = flitz.Calendar.first_day;
    defer flitz.Calendar.first_day = saved;
    for ([_]flitz.Date.Weekday{ .sunday, .wednesday }, [_]u8{ 27, 30 }) |weekday, first_shown| {
        flitz.Calendar.first_day = weekday;
        p.showDay(day(2026, 12, 15));
        p.showDay(day(2027, 1, 15));
        try app.check();
        try expectEqual(day(2026, 12, first_shown), p.first);
        const other = try pixelsIn(x.window, .init(view.x, p.columnRect(0).y + 1, side - 1, p.sizes.row - 1));
        defer testing.allocator.free(other);
        try testing.expectEqualSlices(u32, last, other);
    }
    // Other kinds have the hours there.
    p.kind = .days;
    p.entriesChanged();
    try app.check();
    try expect(side < p.sizes.side);
}

test "the color of an entry can be seen in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(false);
    defer x.finish();
    try x.put(21, "09:00", 21, "10:00", "");
    for ([_]calendar.Planner.Kind{ .days, .agenda }) |kind| {
        x.p.kind = kind;
        // Two that are nearly the background, and one that stays as it is.
        for ([_]flitz.Color{ .rgb(0xff, 0xff, 0xf0), .rgb(0xf5, 0xf5, 0xdc), .rgb(0, 0, 0x80) }, 0..) |color, i| {
            x.list.items[0].color = color;
            x.p.entriesChanged();
            try app.check();
            const pixels = try pixelsIn(x.window, .sized(x.p.group.widget.rect.w, x.p.group.widget.rect.h));
            defer testing.allocator.free(pixels);
            const wanted = if (i == 2) color else color.lerp(x.p.group.widget.style.get(.text_color), 0.3);
            try expect(std.mem.indexOfScalar(u32, pixels, wanted.pixel()) != null);
        }
    }
}

/// The caller frees them.
fn pixelsIn(window: *flitz.Window, r: flitz.Rectangle) ![]u32 {
    const all = try testing.allocator.alloc(u32, @intCast(r.w * r.h));
    for (all, 0..) |*to, i| {
        const n: i32 = @intCast(i);
        to.* = window.surface.at(@intCast(r.x + @mod(n, r.w)), @intCast(r.y + @divTrunc(n, r.w)));
    }
    return all;
}

/// Until other days are shown, or for a while if there should be none.
fn waitForPage(p: *const calendar.Planner, seconds: f64) !bool {
    const old = p.first;
    const deadline = app.now() + @as(i96, @intFromFloat(seconds * std.time.ns_per_s));
    while (app.now() < deadline) {
        try app.wait(0.02);
        if (!old.eql(p.first)) return true;
    }
    return false;
}

/// The program has only the entries that are shown, and the one that is dragged gets another number.
fn loadMore(w: *flitz.Widget, data: ?*anyopaque) void {
    const x = PlannerTest.from(data.?);
    PlannerTest.told(w, data);
    if (x.p.reason != .turned) return;
    const k = x.list.items[x.p.current.?];
    x.list.clearRetainingCapacity();
    x.list.append(testing.allocator, .{ .start = k.start, .end = k.start, .name = "other" }) catch unreachable;
    x.list.append(testing.allocator, k) catch unreachable;
    if (!x.refuses) x.p.current = 1;
    x.p.entriesChanged();
}

test "dragging to days that a planner does not show" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const delay = calendar.Planner.turn_delay;
    defer calendar.Planner.turn_delay = delay;
    calendar.Planner.turn_delay = 0.2;
    const window = x.window;
    window.widget().resize(.sized(900, 500));
    try app.check();
    try x.put(22, "10:00", 22, "11:00", "a");

    // Over the hours it is for the week before, but not at once.
    const from = x.at(22, "10:30");
    const left = [2]i32{ p.area.view.x + 5, from[1] };
    try holdTo(&x.s, window, from, left);
    try expect(!try waitForPage(p, 0.1));
    // Nor if the mouse was elsewhere in between.
    try moveTo(&x.s, window, from[0], from[1]);
    try expect(!try waitForPage(p, 0.3));
    try moveTo(&x.s, window, left[0], left[1]);
    try expect(!try waitForPage(p, 0.1));
    try expect(try waitForPage(p, 2));
    try expectEqual(day(2026, 12, 14), p.first);
    try x.expectReasons(&.{ .selected, .turned });
    // It is there already, and goes on to the next one, after the same time.
    try expectEqual(momentOf(14, "10:00").number(), p.offered.?.start);
    try expect(!try waitForPage(p, 0.1));
    try expect(try waitForPage(p, 2));
    try expectEqual(momentOf(7, "10:00").number(), p.offered.?.start);
    try x.expectTimes(0, momentOf(22, "10:00"), momentOf(22, "11:00"));
    const on_wednesday = p.columnRect(2).centerX();
    try moveTo(&x.s, window, on_wednesday, from[1]);
    try expect(!try waitForPage(p, 0.4));
    try mouse(&x.s, window, on_wednesday, from[1], false);
    try x.expectTimes(0, momentOf(9, "10:00"), momentOf(9, "11:00"));
    try x.expectReasons(&.{ .turned, .changed });
    try expectEqual(day(2026, 12, 7), p.first);

    // To the right, with a program that has other entries then.
    p.group.widget.setCallback(loadMore, &x);
    const right = [2]i32{ 850, from[1] };
    try holdTo(&x.s, window, .{ on_wednesday, from[1] }, right);
    try expect(try waitForPage(p, 2));
    try expect(try waitForPage(p, 2));
    try mouse(&x.s, window, right[0], right[1], false);
    try x.expectTimes(0, momentOf(9, "10:00"), momentOf(9, "10:00"));
    try x.expectTimes(1, momentOf(27, "10:00"), momentOf(27, "11:00"));
    try x.expectReasons(&.{ .turned, .turned, .changed });
    // If it does not say which one it is, none is changed.
    x.refuses = true;
    p.setCurrent(null);
    x.list.items[1].start = momentOf(23, "10:00");
    std.mem.swap(PlannerTest.Kept, &x.list.items[0], &x.list.items[1]);
    p.entriesChanged();
    try app.check();
    try holdTo(&x.s, window, .{ on_wednesday, from[1] }, right);
    try expect(try waitForPage(p, 2));
    x.refuses = false;
    try moveTo(&x.s, window, right[0] - 1, right[1]);
    try expect(p.offered == null and p.push == .stopped);
    try mouse(&x.s, window, right[0], right[1], false);
    try expectEqual(momentOf(23, "10:00"), x.list.items[0].start);
    try expectEqual(momentOf(23, "10:00"), x.list.items[1].start);
    try expect(p.offered == null);
    p.group.widget.setCallback(PlannerTest.told, &x);

    // The escape key ends it, and the keys turn the page, too.
    x.list.clearRetainingCapacity();
    p.setCurrent(null);
    p.showDay(day(2026, 12, 23));
    try x.put(27, "10:00", 27, "11:00", "b");
    x.reasons.clearRetainingCapacity();
    const sunday = x.at(27, "10:30");
    try holdTo(&x.s, window, sunday, right);
    try x.key(.escape, .{});
    try expect(!try waitForPage(p, 0.4));
    try mouse(&x.s, window, right[0], right[1], false);
    _ = p.group.widget.takeFocus();
    try holdTo(&x.s, window, sunday, .{ sunday[0], sunday[1] + 40 });
    try x.key(.page_up, .{});
    try mouse(&x.s, window, sunday[0], sunday[1] + 40, false);
    try x.expectTimes(0, momentOf(20, "11:00"), momentOf(20, "12:00"));
    try x.expectReasons(&.{ .selected, .turned, .changed });
    // If the program shows other days it ends.
    try holdTo(&x.s, window, .{ sunday[0], sunday[1] + 40 }, from);
    p.turn(1);
    try expect(p.offered == null);
    try mouse(&x.s, window, from[0], from[1], false);
    try x.expectTimes(0, momentOf(20, "11:00"), momentOf(20, "12:00"));

    // A new one from Sunday to the Monday behind it.
    try holdTo(&x.s, window, x.at(27, "15:00"), right);
    try expect(try waitForPage(p, 2));
    try moveTo(&x.s, window, p.columnRect(0).centerX(), p.yOf(timeOf("09:00").number()));
    try mouse(&x.s, window, p.columnRect(0).centerX(), p.yOf(timeOf("09:00").number()), false);
    try press(&x.s, window, .escape, "");
    try x.expectTimes(0, momentOf(27, "15:00"), momentOf(28, "09:00"));

    // The end of a holiday is at the side already, so it only turns when the mouse leaves the days.
    p.setCurrent(null);
    x.list.clearRetainingCapacity();
    try x.list.append(testing.allocator, .{ .start = momentOf(26, "00:00"), .end = momentOf(28, "00:00"), .name = "c", .all_day = true });
    p.showDay(day(2026, 12, 23));
    p.entriesChanged();
    try app.check();
    const r = p.entryRect(0).?;
    const end = [2]i32{ r.right() - 2, r.centerY() };
    try holdTo(&x.s, window, .{ end[0] - 1, end[1] }, .{ end[0], end[1] + 6 });
    try expect(p.push == .end);
    try expect(!try waitForPage(p, 0.4));
    try moveTo(&x.s, window, p.columnRect(3).centerX(), end[1]);
    try moveTo(&x.s, window, end[0], end[1]);
    try expect(try waitForPage(p, 2));
    try moveTo(&x.s, window, p.columnRect(1).centerX(), end[1]);
    try mouse(&x.s, window, p.columnRect(1).centerX(), end[1], false);
    try x.expectTimes(0, momentOf(26, "00:00"), momentOf(30, "00:00"));

    // From right to left the sides are the other way round.
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    p.showDay(day(2026, 12, 23));
    try app.check();
    const other = p.entryRect(0).?;
    try holdTo(&x.s, window, .{ other.centerX(), other.centerY() }, .{ p.area.view.right() - 3, other.centerY() });
    try expect(try waitForPage(p, 2));
    try expectEqual(day(2026, 12, 14), p.first);
    try x.key(.escape, .{});
    try mouse(&x.s, window, 5, 5, false);
}

test "dragging to another month of a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const delay = calendar.Planner.turn_delay;
    defer calendar.Planner.turn_delay = delay;
    calendar.Planner.turn_delay = 0.1;
    p.kind = .month;
    p.entriesChanged();
    p.showDay(day(2026, 12, 23));
    try x.put(9, "09:00", 9, "10:00", "a");
    const view = p.area.view;
    const from = p.entryRect(0).?;
    const start = [2]i32{ from.centerX(), from.centerY() };
    // Below, above and at both sides, with the wheel, and in the strip inside of it.
    const Case = struct { [2]i32, i32 };
    for ([_]Case{
        .{ .{ start[0], view.bottom() + 30 }, 1 }, .{ .{ start[0], view.y - 3 }, 11 },       .{ .{ -20, start[1] }, 11 },
        .{ .{ view.right() + 20, start[1] }, 1 },  .{ .{ start[0], view.bottom() - 2 }, 1 }, .{ .{ start[0], view.y + 2 }, 11 },
        .{ .{ view.x + 2, start[1] }, 11 },        .{ .{ view.right() - 2, start[1] }, 1 },  .{ .{ -20, view.bottom() + 30 }, 1 },
    }) |case| {
        const to = case[0];
        try mouse(&x.s, x.window, start[0], start[1], true);
        try moveTo(&x.s, x.window, start[0] + 30, start[1] + 10);
        try moveTo(&x.s, x.window, to[0], to[1]);
        try expect(try waitForPage(p, 2));
        try expectEqual(case[1], p.shownMonth().month);
        try x.key(.escape, .{});
        try mouse(&x.s, x.window, to[0], to[1], false);
        p.showDay(day(2026, 12, 23));
        try app.check();
    }
    try x.expectTimes(0, momentOf(9, "09:00"), momentOf(9, "10:00"));
    x.reasons.clearRetainingCapacity();
    try holdTo(&x.s, x.window, start, .{ start[0], start[1] + 100 });
    try wheel(&x.s, x.window, start[0], start[1] + 100, 1);
    try expectEqual(1, p.shownMonth().month);
    const third = p.columnRect(10);
    try moveTo(&x.s, x.window, third.centerX(), third.centerY());
    try mouse(&x.s, x.window, third.centerX(), third.centerY(), false);
    const to: calendar.Moment = .{ .date = day(2027, 1, 7), .time = timeOf("09:00") };
    try x.expectTimes(0, to, to.addMinutes(60).?);
    try x.expectReasons(&.{ .turned, .changed });
    // Without a button nothing happens there, nor at the end of time.
    try moveTo(&x.s, x.window, start[0], view.bottom() - 2);
    try expect(!try waitForPage(p, 0.3));
    x.list.clearRetainingCapacity();
    p.setCurrent(null);
    try x.list.append(testing.allocator, .{ .start = .{ .date = day(9999, 12, 9) }, .end = .{ .date = day(9999, 12, 9) } });
    p.entriesChanged();
    p.showDay(day(9999, 12, 9));
    try app.check();
    const last = p.entryRect(0).?;
    try holdTo(&x.s, x.window, .{ last.centerX(), last.centerY() }, .{ start[0], view.bottom() + 5 });
    try expect(!try waitForPage(p, 0.4));
    try x.key(.escape, .{});
    try mouse(&x.s, x.window, start[0], view.bottom() + 5, false);
}

test "a month in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const top = p.area.y;
    p.kind = .month;
    p.entriesChanged();
    p.showDay(day(2026, 12, 23));
    try app.check();
    const middle = struct {
        /// The lower end of a day in December, where nothing is.
        fn low(planner: *const calendar.Planner, d: i32) [2]i32 {
            const r = planner.columnRect(d);
            return .{ r.centerX(), r.bottom() - 2 };
        }
        fn of(r: flitz.Rectangle) [2]i32 {
            return .{ r.centerX(), r.centerY() };
        }
    };
    // From Monday, the 30th of November, to Sunday, the 3rd of January.
    try expectEqual(day(2026, 12, 1), p.shownMonth());
    try expectEqual(day(2026, 11, 30), p.first);
    try expectEqual(day(2027, 1, 3), p.shownDays().last);
    const view = p.area.view;
    var area: i32 = 0;
    for (0..35) |i| {
        const r = p.columnRect(@intCast(i));
        try expect(view.intersect(r).eql(r));
        area += r.w * r.h;
    }
    try expectEqual(view.w * view.h, area);
    try expect(2 < p.shown_rows);

    try x.put(8, "09:00", 8, "10:00", "a");
    try x.put(8, "08:00", 8, "08:30", "b");
    // From Thursday to Tuesday, so it is in two weeks.
    try x.put(10, "22:00", 15, "02:00", "c");
    // Not in the day that begins when it ends.
    try x.put(16, "20:00", 17, "00:00", "d");
    try expectEqual(5, p.pieces.items.len);
    try expect(p.pieces.items[4].entry == 3 and !p.pieces.items[4].all_day);
    const a = p.entryRect(0).?;
    const b = p.entryRect(1).?;
    try expect(b.y < a.y and p.columnRect(8).intersect(a).eql(a) and p.columnRect(8).intersect(b).eql(b));
    const c = p.pieces.items[2..4];
    try expect(c[0].entry == 2 and c[0].starts and !c[0].ends and c[1].entry == 2 and !c[1].starts and c[1].ends);
    try expectEqual([4]i32{ 10, 13, 14, 15 }, [4]i32{ c[0].column, c[0].last, c[1].column, c[1].last });
    const long = p.entryRect(2).?;
    try expect(p.columnRect(10).x < long.x and p.columnRect(13).x < long.right() and long.right() < p.columnRect(13).right());

    // To another day at the same time.
    try x.drag(middle.of(a), middle.low(p, 22));
    try x.expectReasons(&.{ .selected, .changed });
    try x.expectTimes(3, momentOf(22, "09:00"), momentOf(22, "10:00"));
    // From its second week, and as there are no hours also at its end. Now this is number 1.
    try x.drag(middle.low(p, 14), middle.low(p, 15));
    try x.expectTimes(1, momentOf(10, "22:00"), momentOf(15, "02:00"));
    const line = long.centerY() - p.columnRect(10).y;
    const end = p.columnRect(15);
    try x.drag(.{ end.right() - p.sizes.pad - 2, end.y + line }, .{ end.right() + 20, end.y + line });
    try x.expectTimes(3, momentOf(11, "22:00"), momentOf(16, "02:00"));
    // Those for whole days have ends that can be dragged, into another week, too.
    try x.list.append(testing.allocator, .{ .start = momentOf(26, "00:00"), .end = momentOf(27, "00:00"), .name = "e", .all_day = true });
    p.entriesChanged();
    try app.check();
    const e = p.entryRect(4).?;
    try x.drag(.{ e.right() - 1, e.centerY() }, middle.low(p, 30));
    try x.expectTimes(4, momentOf(26, "00:00"), momentOf(31, "00:00"));
    // The escape key ends it.
    try holdTo(&x.s, x.window, middle.of(p.entryRect(4).?), middle.low(p, 2));
    try press(&x.s, x.window, .escape, "");
    try mouse(&x.s, x.window, middle.low(p, 2)[0], middle.low(p, 2)[1], false);
    try x.expectTimes(4, momentOf(26, "00:00"), momentOf(31, "00:00"));

    // Up and down are the other weeks.
    _ = p.group.widget.takeFocus();
    try x.key(.up, .{ .alt = true });
    try x.expectTimes(4, momentOf(19, "00:00"), momentOf(24, "00:00"));
    try x.key(.right, .{ .alt = true });
    try x.expectTimes(4, momentOf(20, "00:00"), momentOf(25, "00:00"));
    p.setCurrent(0);
    try x.key(.down, .{ .alt = true });
    try x.expectTimes(4, momentOf(15, "08:00"), momentOf(15, "08:30"));
    try x.key(.home, .{});
    try expectEqual(2, p.current.?);

    // A new one begins with the work, or is for whole days.
    x.list.clearRetainingCapacity();
    p.entriesChanged();
    p.setCurrent(null);
    try app.check();
    const free = middle.low(p, 2);
    try x.drag(free, middle.low(p, 4));
    try expectEqual(0, x.list.items.len);
    for (0..2) |_| {
        try mouse(&x.s, x.window, free[0], free[1], true);
        try mouse(&x.s, x.window, free[0], free[1], false);
    }
    try expectEqual(1, x.list.items.len);
    try x.expectTimes(0, momentOf(2, "08:00"), momentOf(2, "09:00"));
    try expect(p.renaming != null and !p.columnRect(2).intersect(p.editor.?.widget.rect).isEmpty());
    try press(&x.s, x.window, .escape, "");
    p.all_day_row = true;
    try x.drag(middle.low(p, 9), middle.low(p, 5));
    try press(&x.s, x.window, .escape, "");
    try x.expectTimes(0, momentOf(5, "00:00"), momentOf(10, "00:00"));
    try expect(x.list.items[0].all_day);
    // With the keyboard it is today.
    p.setCurrent(null);
    try x.key(.insert, .{});
    try press(&x.s, x.window, .escape, "");
    try x.expectTimes(0, momentOf(23, "08:00"), momentOf(23, "09:00"));

    // The number of a day, once for each click.
    x.reasons.clearRetainingCapacity();
    const corner = p.columnRect(17);
    try single(&x.s, x.window, corner.x + 5, corner.y + 5, .{});
    try mouse(&x.s, x.window, corner.x + 5, corner.y + 5, true);
    // Else it would be a double click on what the program shows now.
    try expectEqual(0, app.current.clicks);
    try mouse(&x.s, x.window, corner.x + 5, corner.y + 5, false);
    try x.expectReasons(&.{ .day, .day });
    try expectEqual(day(2026, 12, 17), p.chosen_day.?);

    // What has no room is only counted, in all of its days.
    x.list.clearRetainingCapacity();
    p.entriesChanged();
    const room: usize = @intCast(p.shown_rows);
    for (0..room) |_| try x.put(28, "10:00", 29, "10:00", "f");
    try expect(p.entryRect(room - 1) != null);
    try x.put(29, "09:00", 29, "10:00", "g");
    try expect(p.entryRect(room - 2) != null and p.entryRect(room - 1) == null and p.entryRect(room) == null);
    const last = p.entryRect(room - 2).?;
    const counts = [2]i32{ p.columnRect(28).centerX(), last.centerY() + p.sizes.row };
    try expectEqual(null, p.entryAtPlace(counts[0], counts[1]));
    x.reasons.clearRetainingCapacity();
    try single(&x.s, x.window, counts[0], counts[1], .{});
    try x.expectReasons(&.{.day});
    try expectEqual(day(2026, 12, 28), p.chosen_day.?);
    // The keys go there, and then it is marked.
    const before = x.window.surface.at(@intCast(p.columnRect(29).right() - 20), @intCast(counts[1]));
    try x.key(.end, .{});
    try expectEqual(room, p.current.?);
    try expect(!std.meta.eql(before, x.window.surface.at(@intCast(p.columnRect(29).right() - 20), @intCast(counts[1]))));

    // One that repeats, and other months.
    x.list.clearRetainingCapacity();
    try x.put(1, "09:00", 1, "10:00", "h");
    x.list.items[0].repeat = .{ .every = .day };
    p.entriesChanged();
    try app.check();
    try expectEqual(34, p.pieces.items.len);
    x.reasons.clearRetainingCapacity();
    try x.key(.page_down, .{});
    try x.expectReasons(&.{.turned});
    try expectEqual(day(2027, 1, 1), p.shownMonth());
    try expectEqual(day(2026, 12, 28), p.first);
    // This one has just four weeks.
    try wheel(&x.s, x.window, 100, 100, 1);
    try expectEqual(day(2027, 2, 1), p.first);
    try expectEqual(28, p.pieces.items.len);
    try wheel(&x.s, x.window, 100, 100, -1);
    try expectEqual(day(2027, 1, 1), p.shownMonth());
    p.turn(4);
    try expectEqual(day(2027, 5, 1), p.shownMonth());
    try app.check();
    try expectEqual(day(2027, 6, 6), p.shownDays().last);
    for ([_]flitz.Date{ day(9999, 12, 31), day(1, 1, 1) }) |d| {
        p.showDay(d);
        p.turn(if (d.year == 1) -1 else 1);
        try app.check();
        try expectEqual(d.month, p.shownMonth().month);
        try expect(p.shownDays().contains(d));
    }

    // From right to left.
    app.right_to_left = true;
    defer app.right_to_left = false;
    x.list.items[0].repeat = null;
    p.entriesChanged();
    p.showDay(day(2026, 12, 1));
    try app.check();
    try expect(p.columnRect(2).x < p.columnRect(1).x);
    try x.drag(middle.of(p.entryRect(0).?), middle.low(p, 10));
    try x.expectTimes(0, momentOf(10, "09:00"), momentOf(10, "10:00"));

    // The hours are where they were before.
    p.kind = .days;
    p.entriesChanged();
    p.showDay(day(2026, 12, 23));
    try app.check();
    try expectEqual(day(2026, 12, 21), p.first);
    try expectEqual(top, p.area.y);
}

test "keys in a planner do not go in circles" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    // The first one goes on behind the second one, and before the third.
    try x.put(22, "22:00", 23, "06:00", "a");
    try x.put(22, "23:00", 22, "23:30", "b");
    try x.put(23, "08:00", 23, "09:00", "c");
    _ = p.group.widget.takeFocus();
    for ([_]calendar.Planner.Kind{ .days, .month, .agenda }) |kind| {
        p.kind = kind;
        p.entriesChanged();
        p.showDay(day(2026, 12, 21));
        p.setCurrent(null);
        try app.check();
        for ([_]usize{ 0, 1, 2, 2 }) |i| {
            try x.key(.down, .{});
            try expectEqual(i, p.current.?);
        }
        for ([_]usize{ 1, 0, 0 }) |i| {
            try x.key(.up, .{});
            try expectEqual(i, p.current.?);
        }
        try x.key(.end, .{});
        try expectEqual(2, p.current.?);
    }
}

test "an agenda in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const top = p.area.y;
    p.kind = .agenda;
    p.entriesChanged();
    p.showDay(day(2026, 12, 2));
    try app.check();
    try expectEqual(0, p.pieces.items.len);
    try expectEqual(day(2027, 3, 1), p.shownDays().last);
    try x.put(5, "09:00", 5, "10:00", "a");
    try x.put(5, "08:00", 5, "08:30", "b");
    // Before the first day, and one that has begun there.
    try x.put(1, "08:00", 1, "09:00", "c");
    try x.put(1, "22:00", 3, "02:00", "d");
    // The names of the days are lines, too: 2, d, 3, d, 5, b, a.
    try expectEqual(4, p.pieces.items.len);
    try expectEqual(7, p.rows);
    for ([_]usize{ 3, 3, 1, 0 }, [_]i32{ 1, 3, 5, 6 }, p.pieces.items) |i, line, piece| {
        try expectEqual(i, piece.entry);
        try expectEqual(line, piece.lane);
    }
    try expect(!p.pieces.items[0].starts and !p.pieces.items[0].ends and p.pieces.items[1].ends);
    try expectEqual(null, p.entryRect(2));
    // One that goes on into the next day is where it begins.
    try x.put(5, "20:00", 6, "01:00", "g");
    try expectEqual([2]usize{ 4, 4 }, [2]usize{ p.pieces.items[4].entry, p.pieces.items[5].entry });
    _ = x.list.pop();
    p.entriesChanged();
    try app.check();
    const b = p.entryRect(1).?;
    const row = p.sizes.row;
    try expectEqual(b.y + row, p.entryRect(0).?.y);
    try expectEqual(0, p.area.y);

    // A click, a double click, and one on the name of a day.
    try single(&x.s, x.window, b.centerX(), b.centerY(), .{});
    try mouse(&x.s, x.window, b.centerX(), b.centerY(), true);
    try mouse(&x.s, x.window, b.centerX(), b.centerY(), false);
    try x.expectReasons(&.{ .selected, .activated });
    try expectEqual(1, p.current.?);
    try single(&x.s, x.window, b.x + 20, b.centerY() - row, .{});
    try x.expectReasons(&.{.day});
    try expectEqual(day(2026, 12, 5), p.chosen_day.?);
    // It cannot be moved below the last one, and nothing is added there.
    try x.drag(.{ b.centerX(), b.centerY() }, .{ b.centerX(), b.centerY() + 3 * row });
    try x.expectTimes(1, momentOf(5, "08:00"), momentOf(5, "08:30"));
    for (0..2) |_| {
        try mouse(&x.s, x.window, 300, 390, true);
        try mouse(&x.s, x.window, 300, 390, false);
    }
    try expectEqual(4, x.list.items.len);
    try expectEqual(null, p.current);

    // The keys change it as elsewhere. Renaming is beside the times.
    _ = p.group.widget.takeFocus();
    p.setCurrent(1);
    try x.key(.f2, .{});
    try expect(p.renaming != null and p.sizes.side <= p.editor.?.widget.rect.x);
    try press(&x.s, x.window, .escape, "");
    try x.key(.right, .{ .alt = true });
    try x.expectTimes(3, momentOf(6, "08:00"), momentOf(6, "08:30"));
    try x.key(.insert, .{});
    try press(&x.s, x.window, .escape, "");
    try x.expectTimes(0, momentOf(6, "08:30"), momentOf(6, "09:30"));

    // It asks once for all, and after that for those that are seen.
    x.list.clearRetainingCapacity();
    try x.put(2, "09:00", 2, "10:00", "e");
    x.list.items[0].repeat = .{ .every = .day };
    try x.put(2, "11:00", 2, "12:00", "f");
    x.list.items[1].repeat = .{ .every = .day };
    p.entriesChanged();
    p.setCurrent(null);
    try app.check();
    try expectEqual(3 * 90, p.rows);
    const seen: usize = @intCast(@divTrunc(p.area.view.h, row) + 2);
    x.asked = 0;
    try wheel(&x.s, x.window, 100, 100, 3);
    try expect(0 < p.area.y and 0 < x.asked and x.asked <= seen);
    // The first line is drawn, too, here of the same color as the second one.
    p.area.y = row;
    p.group.widget.relayout();
    try app.check();
    const view = p.area.view;
    const side: u32 = @intCast(view.x + 1);
    try expectEqual(x.window.surface.at(side, @intCast(view.y + row + 2)), x.window.surface.at(side, @intCast(view.y + 2)));
    try expect(!std.meta.eql(x.window.surface.at(side, @intCast(view.y + 2)), x.window.surface.at(@intCast(view.right() - 5), @intCast(view.y + 2))));
    // The name of its day is seen, too, if one goes up to it.
    try x.key(.home, .{});
    try expectEqual(0, p.area.y);
    try x.key(.end, .{});
    try expectEqual(day(2027, 3, 1), p.occurrence.?);
    try expectEqual(3 * 90 * row - p.area.view.h, p.area.y);
    var pages: usize = 0;
    const lineOf = struct {
        fn of(planner: *const calendar.Planner) i32 {
            return 3 * (planner.occurrence.?.number() - planner.first.number()) + 1 + @as(i32, @intCast(planner.current.?));
        }
    }.of;
    while (!p.occurrence.?.eql(day(2026, 12, 2)) or p.current != 0) : (pages += 1) {
        const from = p.occurrence.?;
        const old = lineOf(p);
        try x.key(.page_up, .{});
        try expect((old - lineOf(p)) * row <= view.h);
        try expect(lineOf(p) == 1 or view.h < (old - lineOf(p) + 4) * row);
        try expect(p.occurrence.?.before(from) and pages < 50);
        const r = p.occurrenceRect(p.current.?, p.occurrence.?).?;
        try expect(p.area.view.intersect(r).eql(r));
    }
    try expect(5 < pages);
    try x.key(.page_down, .{});
    try expect(day(2026, 12, 5).before(p.occurrence.?));
    try x.key(.page_up, .{});
    try expectEqual(day(2026, 12, 2), p.occurrence.?);
    // Another day begins at the top.
    try wheel(&x.s, x.window, 100, 100, 3);
    p.showDay(day(2026, 12, 20));
    try app.check();
    try expectEqual(0, p.area.y);
    try expectEqual(day(2026, 12, 20), p.pieces.items[0].occurrence.?);
    p.showDay(day(9999, 12, 31));
    try app.check();
    try expectEqual(3 * 90, p.rows);

    // From right to left the color is on the right.
    app.right_to_left = true;
    defer app.right_to_left = false;
    p.showDay(day(2026, 12, 2));
    p.entriesChanged();
    p.setCurrent(null);
    try app.check();
    const r = p.entryRect(0).?;
    try expect(!std.meta.eql(x.window.surface.at(@intCast(r.x + 1), @intCast(r.y + 2)), x.window.surface.at(@intCast(r.right() - 2), @intCast(r.y + 2))));

    // The hours are where they were before.
    p.kind = .days;
    p.entriesChanged();
    p.showDay(day(2026, 12, 23));
    try app.check();
    try expectEqual(top, p.area.y);
}

test "time zones in a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    const berlin = calendar.Zone.fromRule("Berlin", "CET-1CEST,M3.5.0,M10.5.0/3").?;
    const tokyo = calendar.Zone.fromRule("Tokyo", "JST-9").?;
    const new_york = calendar.Zone.fromRule("New York", "EST5EDT,M3.2.0,M11.1.0").?;
    p.zone = &berlin;
    // On Thursday there, and on Wednesday here.
    try x.list.append(testing.allocator, .{ .start = momentOf(24, "02:00"), .end = momentOf(24, "03:00"), .name = "a", .zone = &tokyo });
    p.entriesChanged();
    p.showTime(timeOf("14:00"));
    try app.check();
    const a = p.entryRect(0).?;
    try expect(p.columnRect(2).x < a.x and a.right() < p.columnRect(2).right());
    try expectEqual(p.yOf(timeOf("18:00").number()), a.y);
    // The program gets it as it is there.
    try x.drag(x.at(23, "18:30"), x.at(23, "20:30"));
    try x.expectTimes(0, momentOf(24, "04:00"), momentOf(24, "05:00"));
    const low = x.at(23, "21:00");
    try x.drag(.{ low[0], low[1] - 3 }, x.at(23, "21:30"));
    try x.expectTimes(0, momentOf(24, "04:00"), momentOf(24, "05:30"));
    // It is shown elsewhere.
    p.zone = &tokyo;
    p.entriesChanged();
    p.showTime(.{});
    try app.check();
    try expectEqual(x.at(24, "04:00")[1], p.entryRect(0).?.y);
    try expect(p.columnRect(3).x < p.entryRect(0).?.x);
    p.zone = &berlin;

    // The days on which it repeats are those there, and so is the one that the program is told.
    x.list.items[0].repeat = .{ .every = .week, .weekdays = .initMany(&.{ .thursday, .monday }) };
    p.entriesChanged();
    p.showTime(timeOf("14:00"));
    try app.check();
    // Monday there is Sunday here, which for the last day of this week is in the next one.
    try expectEqual(2, p.pieces.items.len);
    try expectEqual([2]i32{ 2, 6 }, [2]i32{ p.pieces.items[0].column, p.pieces.items[1].column });
    try expectEqual(day(2026, 12, 28), p.pieces.items[1].occurrence.?);
    try x.drag(x.at(23, "20:30"), x.at(24, "20:30"));
    try expectEqual(day(2026, 12, 24), x.told_day.?);
    try x.expectTimes(0, momentOf(25, "04:00"), momentOf(25, "05:30"));
    try expectEqual(day(2026, 12, 25), p.occurrence.?);
    try expectEqual(3, p.pieces.items[p.pieces.items.len - 1].column);

    // For three weeks in March it is an hour earlier, as the clocks are not put forward on the same day.
    x.list.items[0] = .{ .start = .{ .date = day(2027, 3, 8), .time = timeOf("09:00") }, .end = .{ .date = day(2027, 3, 8), .time = timeOf("10:00") }, .repeat = .{ .every = .week }, .zone = &new_york };
    for ([_]i32{ 8, 15, 22, 29 }, [_][]const u8{ "15:00", "14:00", "14:00", "15:00" }) |d, text| {
        p.showDay(day(2027, 3, d));
        p.entriesChanged();
        try app.check();
        try expectEqual(1, p.pieces.items.len);
        try expectEqual(timeOf(text).number(), p.pieces.items[0].top);
    }

    // In this night there are two times a quarter past two in Berlin. The start stays the second one if only the end is moved.
    x.list.items[0] = .{ .start = .{ .date = day(2026, 10, 25), .time = timeOf("01:15") }, .end = .{ .date = day(2026, 10, 25), .time = timeOf("01:45") }, .zone = &calendar.Zone.utc };
    p.showDay(day(2026, 10, 25));
    p.entriesChanged();
    p.setCurrent(0);
    _ = p.group.widget.takeFocus();
    try x.key(.down, .{ .alt = true, .shift = true });
    try x.expectTimes(0, .{ .date = day(2026, 10, 25), .time = timeOf("01:15") }, .{ .date = day(2026, 10, 25), .time = timeOf("02:00") });

    // Whole days are the same everywhere.
    x.list.items[0] = .{ .start = momentOf(24, "00:00"), .end = momentOf(25, "00:00"), .all_day = true, .zone = &tokyo };
    p.showDay(day(2026, 12, 23));
    p.entriesChanged();
    try app.check();
    try expectEqual([2]i32{ 3, 3 }, [2]i32{ p.pieces.items[0].column, p.pieces.items[0].last });
    try x.key(.right, .{ .alt = true });
    try x.expectTimes(0, momentOf(25, "00:00"), momentOf(26, "00:00"));
    // Down at the hours it has a time, which is that there.
    p.all_day_row = true;
    p.entriesChanged();
    p.showTime(timeOf("08:00"));
    try app.check();
    const whole = p.entryRect(0).?;
    try x.drag(.{ whole.centerX(), whole.centerY() }, x.at(24, "10:00"));
    try x.expectTimes(0, momentOf(24, "18:00"), momentOf(24, "19:00"));

    // Today is what it is there. No place is that far away, but like this it is another day at any time.
    const far = calendar.Zone.fixed("", 3 * 24 * 60);
    p.zone = &far;
    p.now = null;
    p.kind = .agenda;
    p.all_day_row = false;
    p.setCurrent(null);
    const now = struct {
        fn now(z: *const calendar.Zone) flitz.Date {
            return calendar.Zone.user.convert(.now(), z).?.date;
        }
    }.now;
    const one = now(&far);
    p.showDay(one.addDays(-5).?);
    p.entriesChanged();
    try x.key(.insert, .{});
    // Midnight may be just now.
    const got = x.list.items[0].start.date;
    try expect(got.eql(one) or got.eql(now(&far)));
    try expect(!got.eql(.today()));
}

test "a planner whose source cannot do much" {
    var x: PlannerTest = undefined;
    try x.begin(false);
    defer x.finish();
    try x.put(22, "10:00", 22, "11:00", "a");
    try x.drag(x.at(22, "10:30"), x.at(23, "12:30"));
    try x.drag(x.at(24, "10:30"), x.at(24, "12:30"));
    try expectEqual(1, x.list.items.len);
    try x.expectTimes(0, momentOf(22, "10:00"), momentOf(22, "11:00"));
    try x.expectReasons(&.{ .selected, .selected });
    const top = x.at(22, "10:00");
    try moveTo(&x.s, x.window, top[0], top[1] + 1);
    try expect(x.s.headless.cursor != .ns);
    x.p.setCurrent(0);
    for ([_]flitz.event.Key{ .delete, .insert, .f2, .down }, [_]bool{ false, false, false, true }) |key, alt| try x.key(key, .{ .alt = alt });
    try expectEqual(1, x.list.items.len);
    try expectEqual(null, x.p.renaming);
    try x.expectReasons(&.{});
    x.p.setSource(null);
    try app.check();
    try x.key(.down, .{});
}

test "the keys of a planner" {
    var x: PlannerTest = undefined;
    try x.begin(true);
    defer x.finish();
    const p = x.p;
    try x.put(21, "09:00", 21, "10:00", "a");
    try x.put(21, "14:00", 21, "15:00", "b");
    try x.put(23, "15:00", 23, "16:00", "c");
    try x.put(23, "08:00", 23, "09:00", "d");
    try x.put(25, "20:00", 26, "03:00", "e");
    _ = p.group.widget.takeFocus();
    // Up and down go by the time, and the others to the nearest one of another day.
    for ([_]flitz.event.Key{ .down, .down, .right, .up, .left, .right, .right, .right, .down, .up, .home, .end }, [_]usize{ 0, 1, 2, 3, 0, 3, 4, 4, 4, 2, 0, 4 }, 0..) |key, wanted, i| {
        errdefer std.debug.print("key {d}\n", .{i});
        try x.key(key, .{});
        try expectEqual(wanted, p.current.?);
        const r = p.entryRect(wanted).?;
        try expect(p.area.view.y <= r.y and r.y < p.area.view.bottom());
    }
    x.reasons.clearRetainingCapacity();
    // Moving it. It gets the last number, see change().
    p.setCurrent(0);
    try x.key(.down, .{ .alt = true });
    try expectEqual(4, p.current.?);
    try x.expectTimes(4, momentOf(21, "09:15"), momentOf(21, "10:15"));
    try x.key(.down, .{ .alt = true, .shift = true });
    try x.key(.right, .{ .alt = true });
    try x.expectTimes(4, momentOf(22, "09:15"), momentOf(22, "10:30"));
    for (0..9) |_| try x.key(.up, .{ .alt = true, .shift = true });
    try x.expectTimes(4, momentOf(22, "09:15"), momentOf(22, "09:30"));
    // Into the week before, which is then shown.
    try x.key(.left, .{ .alt = true });
    try x.key(.left, .{ .alt = true });
    try expectEqual(day(2026, 12, 14), p.first);
    try x.expectTimes(4, momentOf(20, "09:15"), momentOf(20, "09:30"));
    x.reasons.clearRetainingCapacity();
    try x.key(.page_down, .{});
    try expectEqual(day(2026, 12, 21), p.first);
    try x.expectReasons(&.{.turned});
    // Adding behind the current one, or where the work begins.
    p.setCurrent(0);
    try x.key(.insert, .{});
    try x.expectTimes(0, momentOf(21, "15:00"), momentOf(21, "16:00"));
    try expect(p.renaming != null);
    try press(&x.s, x.window, .escape, "");
    p.setCurrent(null);
    try x.key(.insert, .{});
    try x.expectTimes(0, momentOf(21, "08:00"), momentOf(21, "09:00"));
    try press(&x.s, x.window, .escape, "");
    x.reasons.clearRetainingCapacity();
    try x.key(.delete, .{});
    // The next one takes its place.
    try expectEqual(1, p.current.?);
    try expectEqual(6, x.list.items.len);
    try x.expectReasons(&.{.removed});
    p.setCurrent(null);
    try x.key(.delete, .{});
    try expectEqual(6, x.list.items.len);
    // Renaming.
    p.setCurrent(1);
    try x.key(.f2, .{});
    try typeText(&x.s, x.window, "other");
    try press(&x.s, x.window, .enter, "");
    try expectText("other", x.list.items[1].name);
    // One that the source does not take.
    try x.key(.f2, .{});
    try press(&x.s, x.window, .backspace, "");
    try press(&x.s, x.window, .enter, "");
    try expect(p.renaming != null);
    p.group.widget.hide();
    try expectEqual(null, p.renaming);
    try expectText("other", x.list.items[1].name);
    p.group.widget.show();
    // The enter key only if it is wanted.
    _ = p.group.widget.takeFocus();
    x.reasons.clearRetainingCapacity();
    try x.key(.enter, .{});
    try x.expectReasons(&.{});
    p.group.widget.when.enter_key = true;
    try x.key(.enter, .{});
    try x.expectReasons(&.{.activated});
    // From right to left the days go the other way.
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    try x.put(27, "10:00", 27, "11:00", "z");
    p.setCurrent(6);
    try x.key(.right, .{});
    try expectEqual(day(2026, 12, 26), x.list.items[p.current.?].end.date);
    // If there are other entries while one is moved that ends.
    p.setCurrent(6);
    const r = p.entryRect(6).?;
    p.show(6);
    try app.check();
    try holdTo(&x.s, x.window, .{ r.centerX(), p.entryRect(6).?.centerY() }, .{ r.centerX(), 200 });
    try expect(p.offered != null);
    // The number is that of another one then.
    try x.list.insert(testing.allocator, 6, .{ .start = momentOf(24, "10:00"), .end = momentOf(24, "11:00") });
    p.entriesChanged();
    try expectEqual(null, p.offered);
    try mouse(&x.s, x.window, r.centerX(), 200, false);
    try x.expectTimes(6, momentOf(24, "10:00"), momentOf(24, "11:00"));
    try x.expectTimes(7, momentOf(27, "10:00"), momentOf(27, "11:00"));
    p.setCurrent(7);
    try app.check();
    try holdTo(&x.s, x.window, .{ r.centerX(), p.entryRect(7).?.centerY() }, .{ r.centerX(), 200 });
    try expect(p.offered != null);
    x.list.shrinkRetainingCapacity(1);
    p.entriesChanged();
    try app.check();
    try mouse(&x.s, x.window, r.centerX(), 200, false);
    try expectEqual(1, x.list.items.len);
    try expectEqual(null, p.current);
}

const RepeatTest = struct {
    s: Setup,
    window: *flitz.Window,
    r: *calendar.RepeatInput,

    fn start(x: *RepeatTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(0, 0, "test");
        x.r = try .create(&x.window.group, .{}, "");
        // A Wednesday.
        try x.r.setFirst(day(2026, 12, 23));
        const other: *flitz.Button = try .create(&x.window.group, .{}, "Other");
        try x.window.group.setLayout(flitz.layout.column(&.{ fixed(x.r), fixed(other) }), .{});
        calls = 0;
        x.r.group.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
    }
    fn end(x: *RepeatTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn click(x: *RepeatTest, w: *flitz.Widget) !void {
        try expect(w.reallyVisible());
        const r = flitz.Rectangle.sized(w.rect.w, w.rect.h).moved(x.r.group.widget.rect.x + w.rect.x, x.r.group.widget.rect.y + w.rect.y);
        try x.s.headless.click(x.window, r.x + 8, r.y + @divTrunc(r.h, 2));
        try app.check();
    }
    fn expectValue(x: *RepeatTest, wanted: ?calendar.Repeat, told: u32) !void {
        try testing.expectEqualDeep(wanted, x.r.value());
        try expectEqual(told, calls);
    }
    fn expectDays(x: *RepeatTest, wanted: []const u8) !void {
        for (x.r.days, wanted) |b, c| try expectEqual(c == 'x', b.value());
    }
};

test "a repeat editor changes only what the user does" {
    var x: RepeatTest = undefined;
    try x.start();
    defer x.end();
    const r = x.r;
    try x.expectValue(null, 0);
    // What it gets is what it has, also if it cannot show some of it.
    const left_out = [_]flitz.Date{day(2026, 12, 30)};
    for (std.enums.values(calendar.Repeat.Every)) |every| for ([_]u16{ 0, 1, 7 }) |interval| for ([_]bool{ false, true }) |both| {
        const all = [_]calendar.Repeat{
            .{ .every = every, .interval = interval, .by_weekday = both, .weekdays = if (both) .initMany(&.{ .monday, .friday }) else .empty },
            .{ .every = every, .interval = interval, .until = day(2027, 3, 1), .times = if (both) 4 else null, .except = &left_out },
            // The end is before the first day.
            .{ .every = every, .interval = interval, .until = day(2026, 3, 1), .times = 0 },
        };
        for (all) |one| {
            try r.setValue(one);
            try app.check();
            try x.expectValue(one, 0);
            try r.setFirst(day(2026, 12, 24));
            try r.setFirst(day(2026, 12, 23));
            try x.expectValue(one, 0);
            // Another control leaves the rest as it is.
            var wanted = one;
            wanted.by_weekday = !one.by_weekday;
            if (every == .month or every == .year) {
                r.by.setValue(@intFromBool(wanted.by_weekday));
                r.by.widget().doCallback();
                try x.expectValue(wanted, 1);
            }
            calls = 0;
        }
    };

    // Nothing of the one before is in the next one.
    try r.setValue(null);
    try x.expectValue(null, 0);
    try x.click(&r.on.widget);
    try x.expectValue(.{ .every = .week }, 1);
    try x.expectDays("..x....");
    // But turning it off and on again does not lose what the user did.
    try x.click(&r.days[0].widget);
    try x.expectValue(.{ .every = .week, .weekdays = .initMany(&.{ .monday, .wednesday }) }, 2);
    try x.click(&r.on.widget);
    try x.expectValue(null, 3);
    try expect(!r.days[0].widget.reallyVisible() and !r.dates.reallyVisible());
    try expect(!r.interval.group.widget.reallyActive());
    try x.click(&r.on.widget);
    try x.expectValue(.{ .every = .week, .weekdays = .initMany(&.{ .monday, .wednesday }) }, 4);
}

test "the days of a repeat editor" {
    var x: RepeatTest = undefined;
    try x.start();
    defer x.end();
    const r = x.r;
    try r.setValue(.{ .every = .week });
    try app.check();
    try expectText("On 2026-12-23, 2026-12-30, 2027-01-06, \u{2026}", r.dates.label);
    // The last one stays.
    try x.click(&r.days[2].widget);
    try x.expectValue(.{ .every = .week }, 0);
    try x.expectDays("..x....");
    // Another one, and without that of the first day.
    try x.click(&r.days[4].widget);
    try x.click(&r.days[2].widget);
    try x.expectValue(.{ .every = .week, .weekdays = .initMany(&.{.friday}) }, 2);
    try expectText("On 2026-12-25, 2027-01-01, 2027-01-08, \u{2026}", r.dates.label);
    // It stays too, instead of going back to that of the first day.
    try x.click(&r.days[4].widget);
    try x.expectValue(.{ .every = .week, .weekdays = .initMany(&.{.friday}) }, 2);
    try x.expectDays("....x..");
    // Only that of the first day, which then goes with it.
    try x.click(&r.days[2].widget);
    try x.click(&r.days[4].widget);
    try x.expectValue(.{ .every = .week }, 4);
    try r.setFirst(day(2026, 12, 26));
    try x.expectDays(".....x.");
    try x.expectValue(.{ .every = .week }, 4);
    // The buttons begin with the first day of the week, whatever it is.
    try expect(r.days[0].widget.rect.x < r.days[6].widget.rect.x);
    flitz.Calendar.first_day = .sunday;
    defer flitz.Calendar.first_day = .monday;
    const other: *calendar.RepeatInput = try .create(&x.window.group, .init(0, 0, 300, 200), "");
    try other.setValue(.{ .every = .week });
    try app.check();
    try expect(other.days[6].widget.rect.x < other.days[0].widget.rect.x);
    try expectText("Su", other.days[6].widget.label);
    app.setRightToLeft(true);
    try app.check();
    try expect(other.days[0].widget.rect.x < other.days[6].widget.rect.x);
    app.setRightToLeft(false);
}

test "the words of a repeat editor are what it does" {
    var x: RepeatTest = undefined;
    try x.start();
    defer x.end();
    const r = x.r;
    // For each day of some months.
    for (0..70) |i| {
        const first = day(2026, 1, 1).addDays(@intCast(i)).?;
        try r.setFirst(first);
        for ([_]calendar.Repeat{ .{ .every = .month }, .{ .every = .month, .by_weekday = true } }) |one| {
            try r.setValue(one);
            const next = one.next(first, first.addDays(1).?).?;
            const text = r.by.current().?.label;
            if (!one.by_weekday) {
                var buffer: [20]u8 = undefined;
                try expectText(try std.fmt.bufPrint(&buffer, "On day {d}", .{next.day}), text);
                continue;
            }
            try expect(std.mem.endsWith(u8, text, calendar.RepeatInput.texts.weekdays[@backingInt(next.weekday())]));
            const nth = if (std.mem.find(u8, text, "last") != null) last: {
                // There is no other one after it.
                try expect(next.addDays(7).?.month != next.month);
                break :last (next.day - 1) / 7;
            } else (next.day - 1) / 7;
            if (std.mem.find(u8, text, "last") == null) try expect(std.mem.find(u8, text, ([_][]const u8{ "first", "second", "third", "fourth" })[nth]) != null);
        }
    }
    // What there is to choose from: the fourth Friday may be the last one, and a day may be the last one of its month.
    const Shown = struct { flitz.Date, []const u8 };
    for ([_]Shown{
        .{ day(2027, 9, 23), "On day 23|On the fourth Thursday" },
        .{ day(2027, 9, 24), "On day 24|On the fourth Friday|On the last Friday" },
        .{ day(2027, 9, 29), "On day 29|On the last Wednesday" },
        .{ day(2027, 9, 30), "On day 30|On the last Thursday|On the last day" },
        .{ day(2027, 2, 28), "On day 28|On the fourth Sunday|On the last Sunday|On the last day" },
    }) |shown| {
        try r.setFirst(shown[0]);
        try r.setValue(.{ .every = .month });
        var wanted = std.mem.splitScalar(u8, shown[1], '|');
        for (r.by.group.children.items, 0..) |item, i| if (item.visible()) {
            try expectText(wanted.next().?, item.label);
            // It does what it says.
            r.by.setValue(i);
            r.by.widget().doCallback();
            const repeat = r.value().?;
            try expectEqual(std.mem.startsWith(u8, item.label, "On the last"), repeat.last or 28 < shown[0].day and repeat.by_weekday);
            try expectEqual(std.mem.endsWith(u8, item.label, "day") and !std.mem.endsWith(u8, item.label, "last day"), repeat.by_weekday);
            try expectText(item.label, r.by.current().?.label);
        };
        try expectEqual(null, wanted.next());
    }
    // One of the program is always shown, whatever the first day is.
    try r.setFirst(day(2026, 12, 2));
    try r.setValue(.{ .every = .month, .last = true });
    try expectText("On the last day", r.by.current().?.label);
    try expect(r.by.current().?.visible());
    try r.setValue(.{ .every = .month, .by_weekday = true, .last = true });
    try expectText("On the last Wednesday", r.by.current().?.label);
    try expectText("On 2026-12-30, 2027-01-27, 2027-02-24, \u{2026}", r.dates.label);

    try r.setFirst(day(2026, 12, 23));
    try r.setValue(.{ .every = .year, .by_weekday = true });
    try expectText("On the fourth Wednesday of December", r.by.current().?.label);
    try expectText("On day 23 of December", r.by.group.children.items[0].label);
    try expectText("year", r.every.current().?.label);
    try r.setValue(.{ .every = .year, .interval = 2 });
    try expectText("years", r.every.current().?.label);
    // It becomes as high as it has to be, and shows only what belongs to it.
    try app.check();
    try expect(r.by.widget().reallyVisible() and !r.days[0].widget.reallyVisible());
    const high = r.group.widget.rect.h;
    try expectEqual((try r.group.widget.measure()).h, high);
    try r.setValue(.{ .every = .day, .times = 2 });
    try app.check();
    try expect(!r.by.widget().reallyVisible() and !r.days[0].widget.reallyVisible());
    try expect((try r.group.widget.measure()).h < high);
    try expectText("On 2026-12-23, 2026-12-24", r.dates.label);
    try r.setValue(.{ .every = .day, .times = 0 });
    try expectText("Never", r.dates.label);
    try r.setFirst(day(9999, 12, 31));
    try r.setValue(.{ .every = .day });
    try expectText("On 9999-12-31", r.dates.label);
}

test "how a repeat editor ends" {
    var x: RepeatTest = undefined;
    try x.start();
    defer x.end();
    const r = x.r;
    try r.setValue(.{ .every = .week, .interval = 2 });
    try app.check();
    try expect(!r.until.group.widget.reallyActive() and !r.times.group.widget.reallyActive());
    // Turned on, it begins with something useful: the tenth time.
    try x.click(&r.has_until.widget);
    try x.expectValue(.{ .every = .week, .interval = 2, .until = day(2027, 4, 28) }, 1);
    try expect(r.isComplete());
    // While it is no date it stays as it was.
    try expect(r.until.input.widget.takeFocus());
    r.until.input.select(0, r.until.input.text().len);
    try typeText(&x.s, x.window, "2027-0");
    // The program hears once that it is not complete.
    try x.expectValue(.{ .every = .week, .interval = 2, .until = day(2027, 4, 28) }, 2);
    try expect(!r.isComplete());
    // The callback may set what it got, and the text stays.
    r.group.widget.setCallback(setAgain, r);
    try typeText(&x.s, x.window, "2-1");
    try expectText("2027-02-1", r.until.input.text());
    try expectEqual(day(2027, 2, 1), r.value().?.until.?);
    try typeText(&x.s, x.window, "5");
    try expectEqual(day(2027, 2, 15), r.value().?.until.?);
    try expect(r.isComplete());
    r.group.widget.setCallback(countCall, null);
    // Not before the first day.
    r.until.input.select(0, r.until.input.text().len);
    try typeText(&x.s, x.window, "2026-12-22");
    try expect(!r.isComplete());
    try expectEqual(day(2027, 2, 15), r.value().?.until.?);
    try r.until.setValue(day(2027, 2, 15));

    // Both can be.
    calls = 0;
    try x.click(&r.has_times.widget);
    try x.expectValue(.{ .every = .week, .interval = 2, .until = day(2027, 2, 15), .times = 10 }, 1);
    try expect(r.times.input.widget.takeFocus());
    r.times.input.select(0, r.times.input.text().len);
    try typeText(&x.s, x.window, "0");
    try expectEqual(1, r.value().?.times.?);
    try typeText(&x.s, x.window, "3");
    try expectEqual(3, r.value().?.times.?);
    try expectText("On 2026-12-23, 2027-01-06, 2027-01-20", r.dates.label);
    calls = 0;
    try x.click(&r.has_until.widget);
    try x.click(&r.has_times.widget);
    try x.expectValue(.{ .every = .week, .interval = 2 }, 2);
    // The number of weeks.
    try expect(r.interval.input.widget.takeFocus());
    r.interval.input.select(0, r.interval.input.text().len);
    try typeText(&x.s, x.window, "99999");
    try expectEqual(65535, r.value().?.interval);

    // Only when the user is done.
    r.group.widget.when = .{ .release = true };
    calls = 0;
    try x.click(&r.days[4].widget);
    try expectEqual(0, calls);
    try expect(x.window.group.children.items[1].takeFocus());
    try expectEqual(1, calls);
    // The callback destroys all of it.
    r.group.widget.when = .{ .changed = true };
    r.group.widget.setCallback(destroyOther, &r.group.widget);
    try x.click(&r.days[5].widget);
    try expectEqual(1, x.window.group.children.items.len);
}

fn setAgain(_: *flitz.Widget, data: ?*anyopaque) void {
    const r: *calendar.RepeatInput = @ptrCast(@alignCast(data.?));
    r.setValue(r.value()) catch unreachable;
}

const ZoneTest = struct {
    s: Setup,
    zones: calendar.ZoneList,
    berlin: *const calendar.Zone,
    window: *flitz.Window,
    z: *calendar.ZoneInput,

    fn start(x: *ZoneTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.zones = .init(testing.allocator, testing.io);
        errdefer x.zones.deinit();
        for ([_][3][]const u8{
            .{ "Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3" },
            .{ "Africa/Algiers", "Algeria", "CET-1" },
            .{ "Europe/Vienna", "Austria", "CET-1CEST,M3.5.0,M10.5.0/3" },
            .{ "America/New_York", "United States", "EST5EDT,M3.2.0,M11.1.0" },
            .{ "Asia/Tokyo", "Japan", "JST-9" },
        }) |p| try x.zones.add(p[0], p[1], p[2]);
        x.berlin = x.zones.get(0).?;
        x.window = try .create(400, 200, "test");
        x.z = try .create(&x.window.group, .init(50, 10, 200, 24), "Zone", &x.zones);
        x.z.now = .{ .date = day(2026, 12, 24), .time = .{ .hour = 15, .minute = 20 } };
        x.z.here = x.berlin;
        calls = 0;
        x.z.group.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.z.input.widget.takeFocus());
    }
    fn end(x: *ZoneTest) void {
        x.window.destroy();
        x.zones.deinit();
        flitz.deinit();
    }
    /// The texts, and what is beside them.
    fn expectList(x: *ZoneTest, wanted: []const [2][]const u8) !void {
        const all = x.z.input.suggestions.?;
        try expect(all.isOpen());
        try expectEqual(wanted.len, all.texts.items.len);
        try expectEqual(wanted.len, all.details.items.len);
        for (wanted, all.texts.items, all.details.items) |w, text, detail| {
            try expectText(w[0], text);
            try expectText(w[1], detail);
        }
    }
};

test "a field for a time zone" {
    var x: ZoneTest = undefined;
    try x.start();
    defer x.end();
    const z = x.z;
    try expect(z.isEmpty() and z.value() == null);
    try typeText(&x.s, x.window, "n");
    try x.expectList(&.{ .{ "New York", "United States  10:20" }, .{ "Berlin", "Germany  16:20" }, .{ "Vienna", "Austria  16:20" }, .{ "Tokyo", "Japan  Fr 00:20" } });
    try typeText(&x.s, x.window, "ew");
    try x.expectList(&.{.{ "New York", "United States  10:20" }});
    try expectEqual(null, z.value());
    // It is not empty any more.
    try expectEqual(1, calls);
    calls = 0;
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("New York", z.input.text());
    try expectText("America/New_York", z.value().?.name);
    try expectEqual(1, calls);
    // Typing all of it is as good, in small letters too.
    try press(&x.s, x.window, .backspace, "");
    try expectEqual(null, z.value());
    try expectEqual(2, calls);
    z.input.select(0, z.input.text().len);
    try typeText(&x.s, x.window, "tokyo");
    try expectEqual(x.zones.get(4).?, z.value().?);
    try expectEqual(3, calls);
    try press(&x.s, x.window, .escape, "");

    // The down key shows those with the same clocks, also in summer, if there is nothing to look for.
    try press(&x.s, x.window, .down, "");
    try x.expectList(&.{ .{ "Berlin", "Germany  16:20" }, .{ "Vienna", "Austria  16:20" } });
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("Europe/Vienna", z.value().?.name);
    try expectEqual(4, calls);
    try z.input.setText("");
    try press(&x.s, x.window, .down, "");
    try x.expectList(&.{ .{ "Berlin", "Germany  16:20" }, .{ "Vienna", "Austria  16:20" } });
    try press(&x.s, x.window, .escape, "");
    // And else what fits.
    try z.input.setText("alg");
    try press(&x.s, x.window, .down, "");
    try x.expectList(&.{.{ "Algiers", "Algeria  16:20" }});
    try press(&x.s, x.window, .escape, "");
    z.here = x.zones.get(4).?;
    try z.input.setText("alg");
    try press(&x.s, x.window, .down, "");
    try x.expectList(&.{.{ "Algiers", "Algeria  Th 16:20" }});
    try press(&x.s, x.window, .escape, "");

    // By the program, which is not told about it.
    calls = 0;
    try z.setValue("Asia/Tokyo");
    try expectText("Tokyo", z.input.text());
    try expectEqual(x.zones.get(4).?, z.value().?);
    try z.setValue("");
    try expect(z.isEmpty() and z.value() == null);
    try z.setValue("Nowhere/Nothing");
    try expectText("Nowhere/Nothing", z.input.text());
    try expect(!z.isEmpty() and z.value() == null);
    try expectEqual(5, x.zones.places.items.len);
    try expectEqual(0, calls);

    // Only when the user is done.
    const other: *flitz.Input = try .create(&x.window.group, .init(50, 50, 120, 24), "");
    z.group.widget.when = .{ .release = true };
    try z.input.setText("");
    try typeText(&x.s, x.window, "Berlin");
    try expectEqual(0, calls);
    try expect(other.widget.takeFocus());
    try expectEqual(1, calls);
    z.group.widget.when = .{ .enter_key = true };
    try expect(z.input.widget.takeFocus());
    try typeText(&x.s, x.window, "x");
    try z.input.setText("");
    try typeText(&x.s, x.window, "Vienna");
    try expectEqual(1, calls);
    try press(&x.s, x.window, .enter, "");
    try expectEqual(2, calls);
    try expectText("Vienna", z.input.selected());
}

test "the time in a field for a zone" {
    var x: ZoneTest = undefined;
    try x.start();
    defer x.end();
    const z = x.z;
    const w = &z.group.widget;
    try z.setValue("Asia/Tokyo");
    app.setFocus(null);
    try app.check();
    const r = w.rect;
    const field = z.input.widget.rect;
    const from_x: u32 = @intCast(r.x + field.right());
    const top: u32 = @intCast(r.y + 3);
    const bottom: u32 = @intCast(r.bottom() - 3);
    // It is there for a zone, and only then.
    try expect(firstInk(x.window, from_x, @intCast(r.right() - 3), top, bottom) != null);
    try z.setValue("");
    try app.check();
    try expectEqual(null, firstInk(x.window, from_x, @intCast(r.right() - 3), top, bottom));
    // A click there is for the field.
    try x.s.headless.click(x.window, r.right() - 6, r.y + 10);
    try app.check();
    try expect(z.input.widget.isFocused());
    // The other way round.
    app.setRightToLeft(true);
    try z.setValue("Asia/Tokyo");
    app.setFocus(null);
    try app.check();
    try expectEqual(field.w, z.input.widget.rect.w);
    try expect(field.x < z.input.widget.rect.x);
    try expect(firstInk(x.window, @intCast(r.x + 3), @intCast(r.x + z.input.widget.rect.x), top, bottom) != null);
    app.setRightToLeft(false);
    // It goes on each minute, unless the time is given.
    try app.check();
    try expect(!w.hasTimeout());
    z.now = null;
    w.redraw();
    try app.check();
    try expect(w.hasTimeout());
    try expect(w.handle(.timeout));
    try expect(w.damage.any());
    // Without it the text has all of the room.
    const wide = try w.measure();
    z.shows_time = false;
    try expect((try w.measure()).w < wide.w);
    w.relayout();
    try app.check();
    try expect(field.w < z.input.widget.rect.w);
    try expect(!w.hasTimeout());
}

fn hasDimInk(window: *flitz.Window, from: u32, to: u32, top: u32, bottom: u32) bool {
    for (from..to) |x| for (top..bottom) |y| {
        if (window.surface.at(@intCast(x), @intCast(y)) & 0xff < 0xa0) return true;
    };
    return false;
}

test "the list of a field for a zone" {
    var x: ZoneTest = undefined;
    try x.start();
    defer x.end();
    const z = x.z;
    try typeText(&x.s, x.window, "n");
    const list = &z.input.suggestions.?.list.?.window;
    const r = list.widget().rect;
    const height = @divTrunc(r.h, 4);
    // The time is at the other side, whichever that is.
    const row: u32 = @intCast(height + 4);
    const end: u32 = @intCast(2 * height - 1);
    try expect(hasDimInk(list, @intCast(r.w - 30), @intCast(r.w - 3), row, end));
    try expect(hasDimInk(list, 3, 20, row, end));
    // It is below all of the field, not only below the text.
    const whole = z.group.widget.rect.moved(x.window.widget().rect.x, x.window.widget().rect.y);
    try expectEqual(whole.x, r.x);
    try expectEqual(whole.bottom(), r.y);
    try expect(whole.w <= r.w);
    const lit = try testing.allocator.dupe(u32, list.surface.pixels);
    defer testing.allocator.free(lit);
    app.setRightToLeft(true);
    try app.check();
    try typeText(&x.s, x.window, " ");
    try expect(!std.mem.eql(u32, lit, list.surface.pixels));
    try expect(hasDimInk(list, @intCast(r.w - 20), @intCast(r.w - 3), row, end));
    app.setRightToLeft(false);
    // The callback destroys the field while its list has the mouse.
    z.group.widget.setCallback(destroyOther, &z.group.widget);
    try x.s.headless.click(list, 22, height + 5);
    try app.check();
    try expectEqual(0, x.window.group.children.items.len);
    try expectEqual(1, app.windows.items.len);
}

const FormTest = struct {
    s: Setup,
    zones: calendar.ZoneList,
    window: *flitz.Window,
    f: *calendar.AppointmentForm,

    fn start(x: *FormTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.zones = .init(testing.allocator, testing.io);
        errdefer x.zones.deinit();
        try x.zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
        try x.zones.add("Asia/Tokyo", "Japan", "JST-9");
        x.window = try .create(0, 0, "test");
        x.f = try .create(&x.window.group, .{}, "", &x.zones);
        try x.window.group.setLayout(flitz.layout.column(&.{grow(x.f)}), .{});
        try x.f.setEvent(x.meeting());
        calls = 0;
        x.f.group.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
    }
    fn end(x: *FormTest) void {
        x.window.destroy();
        x.zones.deinit();
        flitz.deinit();
    }
    fn meeting(x: *FormTest) calendar.ics.Event {
        return .{ .start = momentOf(23, "09:00"), .end = momentOf(23, "10:30"), .name = "Meeting", .place = "Room 2", .about = "One\nTwo", .uid = "a", .zone = x.zones.get(0) };
    }
    /// As if the user had typed all of it.
    fn typeIn(_: *FormTest, i: *flitz.Input, text: []const u8) !void {
        i.select(0, i.text().len);
        try i.insert(text);
        try app.check();
    }
    fn toggle(_: *FormTest, b: *flitz.Button) !void {
        _ = b.widget.setState(!b.value());
        b.widget.doCallback();
        try app.check();
    }
    fn expectTimes(x: *FormTest, a: calendar.Moment, b: calendar.Moment) !void {
        const e = x.f.event();
        try expectEqual(a, e.start);
        try expectEqual(b, e.end);
    }
    fn expectProblem(x: *FormTest, wanted: ?calendar.AppointmentForm.Problem) !void {
        try expectEqual(wanted, x.f.problem());
        try expectEqual(wanted == null, x.f.isComplete());
        const text = if (wanted) |p| calendar.AppointmentForm.texts.problems[@backingInt(p)] else " ";
        try expectText(text, x.f.note.label);
    }
};

test "an appointment form changes only what the user does" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    var exact = x.meeting();
    // The fields show no seconds.
    exact.start.time.second = 30;
    exact.end.time.second = 20;
    var short = exact;
    short.end = short.start;
    short.end.time.second = 45;
    var whole = x.meeting();
    whole.all_day = true;
    whole.zone = null;
    whole.end = momentOf(25, "00:00");
    var odd = whole;
    odd.end = momentOf(25, "12:00");
    var strange = x.meeting();
    strange.zone = null;
    strange.zone_name = "Nowhere/Nothing";
    strange.repeats_more = true;
    strange.other = "RRULE:FREQ=HOURLY";
    const own: calendar.Zone = .fixed("Mars", 37);
    var other = x.meeting();
    other.zone = &own;
    other.repeat = .{ .every = .month, .last = true, .until = day(2027, 5, 1), .except = &.{day(2027, 1, 31)} };
    var instead = x.meeting();
    instead.zone = &calendar.Zone.utc;
    instead.occurrence = momentOf(22, "09:00");
    // The field shows what this color is now.
    var colored = x.meeting();
    colored.color = .gray75;
    for ([_]calendar.ics.Event{ x.meeting(), colored, exact, short, whole, odd, strange, other, instead }) |e| {
        try f.setEvent(e);
        try app.check();
        try testing.expectEqualDeep(e, f.event());
        try expect(f.isComplete());
        try expectEqual(0, calls);
        // Another field leaves all of that as it is.
        try x.typeIn(f.place, "Elsewhere");
        var wanted = e;
        wanted.place = "Elsewhere";
        try testing.expectEqualDeep(wanted, f.event());
        try x.typeIn(f.start_day.input, "2026-12-24");
        wanted.start.date = day(2026, 12, 24);
        wanted.end.date = e.end.date.addDays(1).?;
        try testing.expectEqualDeep(wanted, f.event());
        try expectEqual(2, calls);
        calls = 0;
    }
    try f.setEvent(strange);
    try expectText(calendar.AppointmentForm.texts.repeats_more, f.note.label);
    // One that is instead of another one does not repeat, but others can.
    try expect(f.repeat.group.widget.visible());
    try f.setEvent(instead);
    try expect(!f.repeat.group.widget.visible());
}

test "the times of an appointment form" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    // The end goes with the start, also over midnight.
    try x.typeIn(f.start_time.input, "23:00");
    try x.expectTimes(momentOf(23, "23:00"), momentOf(24, "00:30"));
    try expectEqual(day(2026, 12, 24), f.end_day.value().?);
    try expectEqual(timeOf("00:30"), f.end_time.value().?);
    try x.expectProblem(null);
    // But the start does not go with the end, and too early is not possible.
    try x.typeIn(f.end_day.input, "2026-12-23");
    try x.expectProblem(.ends_first);
    try x.typeIn(f.end_time.input, "23:15");
    try x.expectProblem(null);
    try x.expectTimes(momentOf(23, "23:00"), momentOf(23, "23:15"));
    try expectEqual(day(2026, 12, 23), f.start_day.value().?);
    // From an end that is too early it is no time that could stay the same.
    try x.typeIn(f.end_time.input, "10:00");
    try x.expectProblem(.ends_first);
    try x.typeIn(f.start_time.input, "09:00");
    try x.expectProblem(null);
    try x.expectTimes(momentOf(23, "09:00"), momentOf(23, "10:00"));

    // What is not finished changes nothing.
    try x.typeIn(f.start_day.input, "2026-12-");
    try x.expectProblem(.start);
    try x.typeIn(f.start_day.input, "2026-12-25");
    try x.expectTimes(momentOf(25, "09:00"), momentOf(25, "10:00"));
    try x.typeIn(f.start_time.input, "");
    try x.expectProblem(.start);
    try x.typeIn(f.start_time.input, "9:00");
    try x.typeIn(f.end_time.input, "x");
    try x.typeIn(f.end_time.input, "1");
    try x.typeIn(f.end_time.input, "");
    try x.expectProblem(.end);
    // For whole days that does not matter.
    try x.toggle(f.all_day);
    try x.expectProblem(null);
    try x.typeIn(f.end_day.input, "");
    try x.expectProblem(.end);

    // The zone, and until when it repeats.
    try f.setEvent(x.meeting());
    try x.typeIn(f.zone.input, "Tok");
    try x.expectProblem(.zone);
    try expectEqual(x.zones.get(0), f.event().zone);
    try x.typeIn(f.zone.input, "Tokyo");
    try x.expectProblem(null);
    try expectEqual(x.zones.get(1), f.event().zone);
    try x.expectTimes(momentOf(23, "09:00"), momentOf(23, "10:30"));
    try x.typeIn(f.zone.input, "");
    try x.expectProblem(null);
    try expectEqual(null, f.event().zone);
    try x.toggle(f.repeat.on);
    try testing.expectEqualDeep(calendar.Repeat{ .every = .week }, f.event().repeat.?);
    try x.toggle(f.repeat.has_until);
    try x.typeIn(f.repeat.until.input, "2027-");
    try x.expectProblem(.repeat);
    try x.typeIn(f.repeat.until.input, "2027-02-01");
    try x.expectProblem(null);
    try expectEqual(day(2027, 2, 1), f.event().repeat.?.until.?);
    // The days follow the first one.
    try x.typeIn(f.start_day.input, "2026-12-25");
    try expect(f.repeat.days[4].value() and !f.repeat.days[2].value());
}

test "emptying a field of an appointment form letter by letter" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    // Between these there is a text that is no zone.
    try x.typeIn(f.zone.input, "Tok");
    try x.expectProblem(.zone);
    try x.typeIn(f.zone.input, "");
    try x.expectProblem(null);
    try expectEqual(null, f.event().zone);
    try x.typeIn(f.zone.input, "T");
    try x.expectProblem(.zone);
    // It is told once.
    calls = 0;
    try x.typeIn(f.zone.input, "To");
    try expectEqual(0, calls);
    // The other one that may be empty.
    const before = f.event().color;
    try x.typeIn(f.zone.input, "");
    try x.typeIn(f.color.input, "re");
    try x.expectProblem(.color);
    try expectEqual(before, f.event().color);
    try x.typeIn(f.color.input, "");
    try x.expectProblem(null);
    calls = 0;
    try x.typeIn(f.color.input, "x");
    try x.typeIn(f.color.input, "xy");
    try expectEqual(1, calls);
}

test "the color in an appointment form" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    try expect(f.color.isEmpty());
    try x.typeIn(f.color.input, "steelblue");
    try expectEqual(flitz.Color.named("steelblue"), f.event().color);
    try expectEqual(1, calls);
    try x.typeIn(f.color.input, "#3b74c4");
    try expectEqual(flitz.Color.rgb(0x3b, 0x74, 0xc4), f.event().color.?);
    // What is not finished changes nothing, and without one it is that of its calendar.
    try x.typeIn(f.color.input, "#3b74");
    try x.expectProblem(.color);
    try expectEqual(flitz.Color.rgb(0x3b, 0x74, 0xc4), f.event().color.?);
    try x.typeIn(f.color.input, "");
    try x.expectProblem(null);
    try expectEqual(null, f.event().color);
    // It is that of the one that is shown, also after another one.
    var e = x.meeting();
    e.color = .rgb(0xff, 0x63, 0x47);
    try f.setEvent(e);
    try expectText("#ff6347", f.color.input.text());
    try f.setEvent(x.meeting());
    try expect(f.color.isEmpty());
}

test "whole days in an appointment form" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    const high = (try f.group.widget.measure()).h;
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(23, "00:00"), momentOf(24, "00:00"));
    try expect(f.event().all_day and f.event().zone == null);
    try expectEqual(day(2026, 12, 23), f.end_day.value().?);
    try expect(!f.start_time.group.widget.visible() and !f.zone.group.widget.reallyActive());
    try expectEqual(high, (try f.group.widget.measure()).h);
    // The last day belongs to it.
    try x.typeIn(f.end_day.input, "2026-12-26");
    try x.expectTimes(momentOf(23, "00:00"), momentOf(27, "00:00"));
    try x.typeIn(f.start_day.input, "2026-12-21");
    try x.expectTimes(momentOf(21, "00:00"), momentOf(25, "00:00"));
    try expectEqual(day(2026, 12, 24), f.end_day.value().?);
    try x.typeIn(f.end_day.input, "2026-12-20");
    try x.expectProblem(.ends_first);
    try x.typeIn(f.end_day.input, "2026-12-21");
    // The times and the zone of before come back.
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(21, "09:00"), momentOf(21, "10:30"));
    try expectEqual(x.zones.get(0), f.event().zone);
    try expect(f.start_time.group.widget.visible() and f.zone.group.widget.reallyActive());

    // One that ends at midnight is not in the next day.
    var e = x.meeting();
    e.end = momentOf(24, "00:00");
    try f.setEvent(e);
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(23, "00:00"), momentOf(24, "00:00"));
    // Without other times it gets some.
    try f.setEvent(.{ .start = momentOf(23, "00:00"), .end = momentOf(25, "00:00"), .all_day = true });
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(23, "09:00"), momentOf(24, "10:00"));
    // An end before the start is not from the user, and then it is one day.
    try f.setEvent(.{ .start = momentOf(23, "12:00"), .end = momentOf(21, "12:00") });
    try x.expectProblem(.ends_first);
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(23, "00:00"), momentOf(24, "00:00"));
    // They are not from the one that was shown before, and it does not end before it begins.
    e.start = momentOf(23, "20:00");
    e.end = momentOf(24, "08:00");
    try f.setEvent(e);
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(23, "00:00"), momentOf(25, "00:00"));
    try x.typeIn(f.end_day.input, "2026-12-23");
    try x.toggle(f.all_day);
    try x.expectTimes(momentOf(23, "20:00"), momentOf(23, "21:00"));
    try x.expectProblem(null);
}

test "the callback of an appointment form may destroy it" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f: *calendar.AppointmentForm = try .create(&x.window.group, .{}, "", &x.zones);
    f.group.widget.setCallback(destroyOther, &f.group.widget);
    f.all_day.widget.doCallback();
    try expectEqual(1, x.window.group.children.items.len);
    // Only when the user is done with a part of it.
    x.f.group.widget.when = .{ .release = true };
    try expect(x.f.place.widget.takeFocus());
    try typeText(&x.s, x.window, "ab");
    try expectEqual(0, calls);
    try expect(x.f.name.widget.takeFocus());
    try app.check();
    try expectEqual(1, calls);
}

test "measuring forms for all that can be chosen in them" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    const window = x.window;
    const w = window.widget();
    try x.typeIn(f.repeat.until.input, "2027-");
    const small = try w.measure();
    const wanted = x.f.event();
    const room = try f.measureIn(w);
    try expect(small.h < room.h and small.w <= room.w);
    // Nothing has changed, and nobody is told.
    try testing.expectEqualDeep(wanted, f.event());
    try expectEqual(small, try w.measure());
    try expectText("2027-", f.repeat.until.input.text());
    try expectEqual(day(2026, 12, 23), f.repeat.first);
    try expect(!f.repeat.on.value() and f.repeat.group.widget.visible() and !f.repeat.until.group.widget.visible());
    calls = 0;
    w.resize(.sized(room.w, room.h));
    try app.check();
    try expectEqual(0, calls);
    const expectFits = struct {
        fn fits(of: *flitz.Window, size: flitz.Widget.Size) !void {
            try app.check();
            try expectEqual(size, flitz.Widget.Size{ .w = of.widget().rect.w, .h = of.widget().rect.h });
        }
    }.fits;
    // The window has the same size with all of these, in the longest month, too.
    for ([_]bool{ false, true }) |all_day| {
        var e = x.meeting();
        e.start.date = day(2026, 9, 23);
        e.end.date = day(2026, 9, 23);
        if (all_day) e = .{ .start = momentOf(23, "00:00"), .end = momentOf(24, "00:00"), .all_day = true };
        try f.setEvent(e);
        try expectFits(window, room);
        try x.toggle(f.repeat.on);
        for (0..4) |i| {
            f.repeat.every.choose(f.repeat.every.group.children.items[i]);
            try expectFits(window, room);
            if (i == 2) f.repeat.by.choose(f.repeat.by.group.children.items[1]);
            try expectFits(window, room);
        }
        try x.toggle(f.all_day);
        try expectFits(window, room);
        try x.toggle(f.repeat.on);
        try expectFits(window, room);
    }
    // Those that it was given stay in the list, also if another one is chosen now.
    var other = x.meeting();
    other.reminders = &.{ 7, 90 };
    try f.setEvent(other);
    f.reminder.choose(f.reminder.group.children.items[2]);
    try app.check();
    const count = f.reminder.group.children.items.len;
    try expectEqualSlices(i32, &.{5}, f.event().reminders);
    _ = try f.measureIn(w);
    try expectEqual(2, f.reminder.value().?);
    try expectEqual(count, f.reminder.group.children.items.len);
    f.reminder.choose(f.reminder.group.children.items[count - 1]);
    try expectEqualSlices(i32, &.{ 7, 90 }, f.event().reminders);
    // Nor does a problem make it wider, and it is not shown any more after measuring.
    other.reminders = &.{};
    try f.setEvent(other);
    _ = try f.measureIn(w);
    try expectText(" ", f.note.label);
    // The list of several reminders has made the window wider.
    try app.check();
    w.resize(.sized(room.w, room.h));
    try x.typeIn(f.start_day.input, "2026-1");
    try expect(f.problem() != null);
    try expectFits(window, room);
    // In another language that text may be the widest thing there is.
    const old_text = calendar.AppointmentForm.texts.repeats_more;
    calendar.AppointmentForm.texts.repeats_more = "It also repeats in a way that cannot be shown here, which takes a lot of words to say in this language";
    defer calendar.AppointmentForm.texts.repeats_more = old_text;
    try expect(room.w < (try f.measureIn(w)).w);
    // What repeats stays as it is, and is hidden again if it was.
    const weekly: calendar.Repeat = .{ .every = .week, .interval = 2 };
    try f.repeat.setValue(weekly);
    f.repeat.group.widget.hide();
    const lower = (try w.measure()).h;
    try expect(lower < (try f.repeat.measureIn(w)).h);
    try expect(!f.repeat.group.widget.visible());
    try expectEqual(lower, (try w.measure()).h);
    try testing.expectEqualDeep(weekly, f.repeat.value().?);
    // One that is instead of a day of another one can't repeat, so there is no room for that.
    var single_day = x.meeting();
    single_day.occurrence = .{ .date = day(2026, 12, 23) };
    try f.setEvent(single_day);
    try expect((try f.measureIn(w)).h < small.h);
    try expect(!f.repeat.group.widget.visible());
}

test "measuring the form of a task for all that can be chosen in it" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    const w = x.window.widget();
    // Without a date there is neither a time nor a repeat.
    const small = try w.measure();
    const room = try f.measureIn(w);
    try expect(small.h < room.h);
    try expectEqual(small, try w.measure());
    try expect(!f.repeat.group.widget.visible() and !f.due_time.group.widget.visible());
    w.resize(.sized(room.w, room.h));
    try app.check();
    var t = x.timed();
    t.repeat = .{ .every = .year };
    for ([_]bool{ true, false }) |all_day| {
        t.all_day = all_day;
        try f.setTask(t);
        try app.check();
        try expectEqual(room, flitz.Widget.Size{ .w = w.rect.w, .h = w.rect.h });
    }
    // The words for the reminders are other ones if there is only a start.
    t.due = null;
    for ([_]bool{ true, false }) |all_day| {
        t.all_day = all_day;
        try f.setTask(t);
        try app.check();
        try expectEqual(room, flitz.Widget.Size{ .w = w.rect.w, .h = w.rect.h });
    }
    const chosen = f.reminder.group.children.items[2].label;
    const same = try testing.allocator.dupe(u8, chosen);
    defer testing.allocator.free(same);
    _ = try f.measureIn(w);
    try expectText(same, f.reminder.group.children.items[2].label);
    t.repeat = null;
    t.other = "RECURRENCE-ID:20261223T090000\r\n";
    try f.setTask(t);
    try expect((try f.measureIn(w)).h < room.h);
}

test "asking for an appointment" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const Appointment = calendar.AppointmentForm;
    const gpa = testing.allocator;
    var a: Answer = .{ .s = &x.s, .text = "N", .key = .enter };
    try a.later();
    // The old name is selected.
    const done = (try Appointment.ask(gpa, "Appointment", x.meeting(), &x.zones, .{})).done;
    defer for ([_][]const u8{ done.name, done.place, done.about }) |text| gpa.free(text);
    var wanted = x.meeting();
    wanted.name = "N";
    try testing.expectEqualDeep(wanted, done);
    try expectEqual(1, app.windows.items.len);
    a = .{ .s = &x.s, .key = .escape };
    try a.later();
    try expectEqual(.canceled, try Appointment.ask(gpa, "Appointment", x.meeting(), &x.zones, .{}));
    // At the right are OK and Cancel, and at the left the other one, if it is wanted.
    a = .{ .s = &x.s, .x = -20 };
    try a.later();
    try expectEqual(.canceled, try Appointment.ask(gpa, "Appointment", x.meeting(), &x.zones, .{ .can_remove = true }));
    a = .{ .s = &x.s, .x = 30 };
    try a.later();
    try expectEqual(.remove, try Appointment.ask(gpa, "Appointment", x.meeting(), &x.zones, .{ .can_remove = true }));
    // While something is wrong the enter key does nothing.
    var bad = x.meeting();
    bad.end = momentOf(22, "09:00");
    // The window has the same size if it repeats, or is for a whole day.
    const plain = a.seen;
    var again = x.meeting();
    again.repeat = .{ .every = .year };
    const whole: calendar.ics.Event = .{ .start = momentOf(23, "00:00"), .end = momentOf(24, "00:00"), .all_day = true };
    for ([_]calendar.ics.Event{ again, whole }) |e| {
        a = .{ .s = &x.s, .key = .escape };
        try a.later();
        try expectEqual(.canceled, try Appointment.ask(gpa, "Appointment", e, &x.zones, .{ .can_remove = true }));
        try expectEqual(plain, a.seen);
    }
    a = .{ .s = &x.s, .key = .enter };
    try a.later();
    var b: Answer = .{ .s = &x.s, .key = .escape };
    try app.addTimeout(0.01, .{ .function = Answer.give, .data = &b });
    try expectEqual(.canceled, try Appointment.ask(gpa, "Appointment", bad, &x.zones, .{}));
}

/// All widgets below each other. Returns the pixels.
fn checkEveryWidget(change: ?helpers.Change) anyerror![]u32 {
    var zones: calendar.ZoneList = .init(testing.allocator, testing.io);
    defer zones.deinit();
    try zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const ok: *flitz.Button = try .createReturn(g, .{}, "OK");
    const planner: *calendar.Planner = try .create(g, .{}, "");
    // Else the line for it may move meanwhile.
    planner.now = .{ .date = planner.first, .time = .{ .hour = 10 } };
    const months: *calendar.Planner = try .create(g, .{}, "");
    months.now = planner.now;
    months.kind = .month;
    months.shows_weeks = true;
    months.showDay(day(2026, 12, 23));
    const agenda: *calendar.Planner = try .create(g, .{}, "");
    agenda.now = planner.now;
    agenda.kind = .agenda;
    const zone: *calendar.ZoneInput = try .create(g, .{}, "Zone:", &zones);
    zone.now = .{ .date = day(2026, 12, 24), .time = .{ .hour = 12 } };
    try zone.setValue("Europe/Berlin");
    const again_each: *calendar.RepeatInput = try .create(g, .{}, "");
    try again_each.setFirst(day(2026, 12, 23));
    try again_each.setValue(.{ .every = .week, .times = 5 });
    const appointment: *calendar.AppointmentForm = try .create(g, .{}, "", &zones);
    try appointment.setEvent(.{ .start = momentOf(23, "09:00"), .end = momentOf(23, "10:00"), .name = "Meeting", .repeat = .{ .every = .week } });
    const task_form: *calendar.TaskForm = try .create(g, .{}, "", &zones);
    try task_form.setTask(.{ .start = momentOf(23, "09:00"), .due = momentOf(24, "10:00"), .name = "Book a room", .state = .started, .percent = 40, .priority = 5, .repeat = .{ .every = .week } });
    const again_monthly: *calendar.RepeatInput = try .create(g, .{}, "");
    try again_monthly.setFirst(day(2026, 12, 23));
    try again_monthly.setValue(.{ .every = .month, .interval = 2, .until = day(2027, 12, 1) });
    const cells = [_]flitz.layout.Cell{
        fixed(planner),
        fixed(months),
        fixed(agenda),
        fixed(zone),
        fixed(again_each),
        fixed(again_monthly),
        fixed(appointment),
        fixed(task_form),
        fixed(ok),
    };
    try helpers.checkCells(window, &cells, &ok.widget, change);
    const pixels = try testing.allocator.dupe(u32, window.surface.pixels);
    errdefer testing.allocator.free(pixels);
    try helpers.expectNoneCancels(window.widget());
    return pixels;
}

test "every widget gets the size it measures, also in a theme, from right to left and with other sizes of the text" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try helpers.checkMirrored(checkEveryWidget);
    try helpers.checkScaled(checkEveryWidget);
    // Themes know them only if the program says so.
    try testing.expectError(error.InvalidTheme, flitz.Theme.parse("[Planner]", &.{}, null));
    flitz.Theme.more_styles = calendar.styles;
    defer flitz.Theme.more_styles = &.{};
    try helpers.checkThemed(checkEveryWidget, flitz.Theme.styles ++ calendar.styles);
}

test "every style is in the list for themes" {
    comptime var count: usize = 0;
    comptime {
        @setEvalBranchQuota(100_000);
        for (@typeInfo(calendar).@"struct".decl_names) |name| {
            const T = @field(calendar, name);
            if (@TypeOf(T) != type or @typeInfo(T) != .@"struct") continue;
            for (@typeInfo(T).@"struct".decl_names) |decl| count += @intFromBool(@TypeOf(@field(T, decl)) == flitz.Style);
        }
    }
    try expectEqual(count, calendar.styles.len);
}

const RemindersTest = struct {
    const Told = struct { entry: usize, minutes: ?i32, start: calendar.Moment };

    list: std.ArrayList(calendar.Planner.Entry) = .empty,
    r: calendar.Reminders,
    told: std.ArrayList(Told) = .empty,
    asked: usize = 0,
    then: enum { nothing, add, again, end } = .nothing,

    fn start(x: *RemindersTest, now: calendar.Moment) !void {
        x.* = .{ .r = .init(tell, x) };
        x.r.now = calendar.Zone.user.toUtc(now);
        try x.r.setSource(.{ .context = x, .vtable = &.{ .count = count, .entry = entry } });
    }
    fn end(x: *RemindersTest) void {
        if (x.then != .end) x.r.deinit();
        x.list.deinit(testing.allocator);
        x.told.deinit(testing.allocator);
    }
    fn count(c: *anyopaque) usize {
        const x: *RemindersTest = @ptrCast(@alignCast(c));
        x.asked += 1;
        return x.list.items.len;
    }
    fn entry(c: *anyopaque, i: usize) error{OutOfMemory}!calendar.Planner.Entry {
        const x: *RemindersTest = @ptrCast(@alignCast(c));
        return x.list.items[i];
    }
    fn tell(c: ?*anyopaque, due: []const calendar.Reminders.Due) void {
        const x: *RemindersTest = @ptrCast(@alignCast(c.?));
        for (due) |d| x.told.append(testing.allocator, .{ .entry = d.entry, .minutes = d.minutes, .start = d.start }) catch unreachable;
        switch (x.then) {
            .nothing => {},
            .add => {
                x.list.append(testing.allocator, x.list.items[0]) catch unreachable;
                x.r.entriesChanged() catch unreachable;
            },
            .again => {
                x.list.items[due[0].entry].again = x.r.again(due[0], 5);
                x.r.entriesChanged() catch unreachable;
            },
            .end => x.r.deinit(),
        }
    }
    fn put(x: *RemindersTest, e: calendar.Planner.Entry) !void {
        try x.list.append(testing.allocator, e);
    }
    /// What it tells at this time.
    fn at(x: *RemindersTest, now: calendar.Moment, wanted: []const Told) !void {
        x.r.now = calendar.Zone.user.toUtc(now);
        try x.r.look();
        try testing.expectEqualSlices(Told, wanted, x.told.items);
        x.told.clearRetainingCapacity();
    }
};

test "reminders are told once, and in their order" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: RemindersTest = undefined;
    try x.start(momentOf(22, "12:00"));
    defer x.end();
    const nine = momentOf(23, "09:00");
    try x.put(.{ .start = nine, .end = momentOf(23, "10:00"), .reminders = &.{ 10, 24 * 60, 0, -5 } });
    try x.put(.{ .start = .{ .date = day(2026, 12, 23) }, .end = .{ .date = day(2026, 12, 24) }, .all_day = true, .reminders = &.{ 15 * 60, -525 } });
    try x.put(.{ .start = nine, .end = nine });
    // The day before at 9 it is too late for the first ones.
    try x.at(momentOf(22, "12:00"), &.{});
    try x.at(momentOf(23, "08:44"), &.{});
    const whole: RemindersTest.Told = .{ .entry = 1, .minutes = -525, .start = .{ .date = day(2026, 12, 23) } };
    try x.at(momentOf(23, "08:45"), &.{whole});
    try x.at(momentOf(23, "08:45"), &.{});
    try x.at(momentOf(23, "08:50"), &.{.{ .entry = 0, .minutes = 10, .start = nine }});
    try x.at(momentOf(23, "09:00"), &.{.{ .entry = 0, .minutes = 0, .start = nine }});
    try x.at(momentOf(23, "09:05"), &.{.{ .entry = 0, .minutes = -5, .start = nine }});
    // Nothing is left to wait for.
    try expectEqual(null, x.r.next);

    // After a while without looking it is only the last one of each, the earliest first.
    x.r.told = calendar.Zone.user.toUtc(momentOf(20, "12:00"));
    try x.at(momentOf(23, "08:55"), &.{ whole, .{ .entry = 0, .minutes = 10, .start = nine } });
    // Somebody sets the clock back by a day. A second does not matter.
    const before = x.r.now.?;
    x.r.now = calendar.Moment.fromNumber(before.number() - 59);
    try x.r.look();
    x.list.items[0].reminders = &.{5};
    try x.at(momentOf(23, "08:55"), &.{});
    x.list.items[0].reminders = &.{ 10, 24 * 60, 0, -5 };
    try x.at(momentOf(22, "08:00"), &.{});
    try x.at(momentOf(22, "09:00"), &.{ .{ .entry = 0, .minutes = 1440, .start = nine }, .{ .entry = 1, .minutes = 900, .start = whole.start } });
    // For a new one it may be too late, also if it had nothing to wait for since then.
    x.list.items.len = 0;
    try x.r.entriesChanged();
    try x.at(momentOf(22, "09:00"), &.{});
    x.r.now = calendar.Zone.user.toUtc(momentOf(23, "09:00"));
    try x.put(.{ .start = nine, .end = nine, .reminders = &.{10} });
    try x.r.entriesChanged();
    try x.at(momentOf(23, "09:00"), &.{});
}

test "reminders of what repeats, and in other zones" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: RemindersTest = undefined;
    try x.start(momentOf(1, "00:00"));
    defer x.end();
    const Told = RemindersTest.Told;
    const except = [_]flitz.Date{day(2026, 12, 9)};
    try x.put(.{ .start = momentOf(2, "09:00"), .end = momentOf(2, "10:00"), .repeat = .{ .every = .week, .times = 4, .except = &except }, .reminders = &.{ 30, 2 * 24 * 60 } });
    try x.at(momentOf(1, "00:00"), &.{});
    try x.at(momentOf(2, "08:30"), &.{.{ .entry = 0, .minutes = 30, .start = momentOf(2, "09:00") }});
    try x.at(momentOf(14, "08:59"), &.{});
    try x.at(momentOf(14, "09:00"), &.{.{ .entry = 0, .minutes = 2880, .start = momentOf(16, "09:00") }});
    // Those that it slept through.
    try x.at(momentOf(24, "00:00"), &.{.{ .entry = 0, .minutes = 30, .start = momentOf(23, "09:00") }});
    try expectEqual(null, x.r.next);
    // After more than a month it is not told any more.
    x.r.told = x.r.now;
    try x.at(.{ .date = day(2027, 2, 1) }, &.{});
    x.r.told = calendar.Zone.user.toUtc(momentOf(20, "00:00"));
    try x.at(.{ .date = day(2027, 2, 1) }, &.{});

    // In its own zone it is a day later already, and by the clocks of the user it is told a day earlier.
    const berlin = calendar.Zone.fromRule("Berlin", "CET-1CEST,M3.5.0,M10.5.0/3").?;
    x.list.items.len = 0;
    const first: calendar.Moment = .{ .date = day(2027, 3, 27), .time = timeOf("12:00") };
    try x.put(.{ .start = first, .end = first.addMinutes(30).?, .zone = &berlin, .repeat = .{ .every = .day }, .reminders = &.{ 24 * 60, 90 } });
    x.r.now = berlin.toUtc(.{ .date = day(2027, 3, 26) });
    try x.r.entriesChanged();
    // The clocks are put forward on the 28th: it is at noon each day, and a day before is at noon, too.
    for ([_]struct { i32, *const [5]u8, i32, i32 }{ .{ 26, "12:00", 1440, 27 }, .{ 27, "10:30", 90, 27 }, .{ 27, "12:00", 1440, 28 }, .{ 28, "10:30", 90, 28 }, .{ 28, "12:00", 1440, 29 } }) |c| {
        const now = berlin.toUtc(.{ .date = day(2027, 3, c[0]), .time = timeOf(c[1]) }).?;
        const start: calendar.Moment = .{ .date = day(2027, 3, c[3]), .time = first.time };
        x.r.now = now.addMinutes(-1);
        try x.r.look();
        try expectEqual(0, x.told.items.len);
        x.r.now = now;
        try x.r.look();
        try testing.expectEqualSlices(Told, &.{.{ .entry = 0, .minutes = c[2], .start = berlin.convert(start, &calendar.Zone.user).? }}, x.told.items);
        x.told.clearRetainingCapacity();
    }
    // Late in the evening before the clocks are put forward 24 hours later is not the next day, but the one after it.
    x.list.items.len = 0;
    const late: calendar.Moment = .{ .date = day(2027, 3, 20), .time = timeOf("23:30") };
    try x.put(.{ .start = late, .end = late, .zone = &berlin, .repeat = .{ .every = .day }, .reminders = &.{24 * 60} });
    x.r.now = berlin.toUtc(.{ .date = day(2027, 3, 27), .time = timeOf("23:29") });
    x.r.told = x.r.now;
    try x.r.look();
    try expectEqual(x.r.now.?.addMinutes(1).?.number(), x.r.next.?);
    // At the ends of time nothing goes wrong.
    x.list.items.len = 0;
    const last: calendar.Moment = .{ .date = day(9999, 12, 31) };
    const lowest: calendar.Moment = .{ .date = day(1, 1, 1) };
    for ([_]calendar.Moment{ last, lowest }) |m| for ([_]?calendar.Repeat{ null, .{ .every = .day } }) |repeat| {
        try x.put(.{ .start = m, .end = m, .repeat = repeat, .reminders = &.{ std.math.maxInt(i32), std.math.minInt(i32) } });
    };
    x.r.now = last;
    try x.r.look();
    x.told.clearRetainingCapacity();
    x.r.now = lowest;
    try x.r.look();
}

test "reminders that are put off" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: RemindersTest = undefined;
    try x.start(momentOf(1, "08:00"));
    defer x.end();
    const nine = momentOf(1, "09:00");
    const daily: calendar.Planner.Entry = .{ .start = nine, .end = nine, .repeat = .{ .every = .day }, .reminders = &.{10} };
    try x.put(.{ .start = nine, .end = nine });
    try x.put(daily);
    try x.at(momentOf(1, "08:00"), &.{});
    x.then = .again;
    try x.at(momentOf(2, "08:52"), &.{.{ .entry = 1, .minutes = 10, .start = momentOf(2, "09:00") }});
    x.then = .nothing;
    // It waits for it, from when the user put it off.
    try x.r.look();
    try expectEqual(calendar.Zone.user.toUtc(momentOf(2, "08:57")).?.number(), x.r.next.?);
    // In another place by now, and once only.
    _ = x.list.orderedRemove(0);
    try x.r.entriesChanged();
    try x.at(momentOf(2, "08:56"), &.{});
    const second: RemindersTest.Told = .{ .entry = 0, .minutes = null, .start = momentOf(2, "09:00") };
    try x.at(momentOf(2, "08:57"), &.{second});
    try x.r.entriesChanged();
    try x.at(momentOf(2, "08:58"), &.{});

    // With another one that is due later or at the same time it is only the one.
    const e = &x.list.items[0];
    const due: calendar.Reminders.Due = .{ .entry = 0, .occurrence = day(2026, 12, 2), .start = nine, .end = nine, .all_day = false, .minutes = 10, .at = nine };
    for ([_]*const [5]u8{ "08:49", "08:50", "08:51" }, [_]bool{ false, false, true }) |time, is_again| {
        x.r.now = calendar.Zone.user.toUtc(momentOf(3, time));
        e.again = x.r.again(due, 0);
        e.again.?.at = x.r.now.?;
        x.r.told = calendar.Zone.user.toUtc(momentOf(2, "12:00"));
        try x.at(momentOf(3, "08:55"), &.{if (is_again) second else .{ .entry = 0, .minutes = 10, .start = momentOf(3, "09:00") }});
    }
    // At least a minute from now, or else it would never be told.
    try expectEqual(x.r.now.?.addMinutes(1).?, x.r.again(due, 0).at);
    // The user has removed this one, or it is on other days.
    e.again = x.r.again(due, 5);
    const except = [_]flitz.Date{day(2026, 12, 2)};
    e.repeat.?.except = &except;
    try x.at(momentOf(3, "09:30"), &.{});
    // It does not repeat any more.
    e.again = x.r.again(due, 5);
    e.repeat = null;
    try x.at(momentOf(3, "09:35"), &.{.{ .entry = 0, .minutes = null, .start = nine }});
    // And the other way round.
    e.again = .{ .at = x.r.now.?.addMinutes(5).? };
    e.repeat = daily.repeat;
    try x.at(momentOf(3, "09:40"), &.{.{ .entry = 0, .minutes = null, .start = nine }});
    // A program that did not run for more than a month does not tell it.
    e.repeat = null;
    e.again = x.r.again(due, 5);
    try x.at(.{ .date = day(2027, 1, 20) }, &.{});
    x.r.told = calendar.Zone.user.toUtc(momentOf(3, "09:40"));
    try x.at(.{ .date = day(2027, 1, 2) }, &.{.{ .entry = 0, .minutes = null, .start = nine }});
}

test "reminders by themselves" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: RemindersTest = undefined;
    try x.start(momentOf(1, "00:00"));
    defer x.end();
    x.r.now = null;
    x.r.told = null;
    try x.r.setSource(x.r.source);
    try x.r.entriesChanged();
    try app.wait(0);
    try expectEqual(1, x.asked);
    x.asked = 0;
    // One minute and at most two seconds from now.
    const now = calendar.Zone.utc.now();
    const start = calendar.Moment.fromNumber(now.number() + 61).?;
    const e: calendar.Planner.Entry = .{ .start = start, .end = start, .zone = &calendar.Zone.utc, .reminders = &.{1} };
    try x.put(e);
    try x.r.entriesChanged();
    try x.r.entriesChanged();
    try app.wait(0);
    // All changes at once, and then not before it is due.
    try expectEqual(1, x.asked);
    try expect(x.r.next.? == now.number() + 1);
    x.then = .add;
    for (0..100) |_| {
        if (0 < x.told.items.len) break;
        try app.wait(0.05);
    }
    try expectEqual(1, x.told.items.len);
    try expectEqual(calendar.Zone.utc.convert(start, &calendar.Zone.user).?, x.told.items[0].start);
    // The new one came too late, so nothing is told for it.
    try app.wait(0);
    try expectEqual(1, x.told.items.len);
    try expectEqual(2, x.list.items.len);
    try expectEqual(null, x.r.next);

    // If it is put off when nothing else is left, it wakes up for that.
    x.told.clearRetainingCapacity();
    x.list.items[0].again = .{ .at = calendar.Moment.fromNumber(calendar.Zone.utc.now().number() + 1).? };
    x.then = .nothing;
    try x.r.entriesChanged();
    for (0..100) |_| {
        if (0 < x.told.items.len) break;
        try app.wait(0.05);
    }
    try expectEqual(1, x.told.items.len);
    try expectEqual(null, x.told.items[0].minutes);

    // What a program stores, and gets back the next time. It is told in between, and may end all of it.
    const until = x.r.toldUntil();
    try expect(!until.before(now));
    x.told.clearRetainingCapacity();
    x.list.items.len = 1;
    x.r.deinit();
    x.r = .init(RemindersTest.tell, &x);
    x.r.told = now.addMinutes(-60);
    x.then = .end;
    try x.r.setSource(.{ .context = &x, .vtable = &.{ .count = RemindersTest.count, .entry = RemindersTest.entry } });
    // Also if there is a change before it has looked.
    try x.r.entriesChanged();
    try app.wait(0);
    try expectEqual(1, x.told.items.len);
}

test "reminders of tasks" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: RemindersTest = undefined;
    try x.start(momentOf(22, "12:00"));
    defer x.end();
    const Told = RemindersTest.Told;
    const nine = momentOf(23, "09:00");
    const due = momentOf(24, "10:00");
    var both: calendar.ics.Task = .{ .start = nine, .due = due, .reminders = &.{30} };
    const tokyo: calendar.Zone = .fixed("Tokyo", 9 * 60);
    try x.put(both.entry(null));
    try x.put((calendar.ics.Task{ .start = nine, .reminders = &.{30} }).entry(null));
    try x.put((calendar.ics.Task{ .due = momentOf(24, "00:00"), .all_day = true, .zone = &tokyo, .reminders = &.{-540} }).entry(null));
    // Without any date there is nothing to count from.
    try x.put((calendar.ics.Task{ .reminders = &.{30} }).entry(.{ .at = nine }));
    try x.put((calendar.ics.Task{ .due = calendar.Zone.user.convert(nine, &tokyo), .zone = &tokyo, .state = .started, .reminders = &.{10} }).entry(null));
    // An appointment in the same source.
    try x.put(.{ .start = nine, .end = due, .reminders = &.{5} });
    try x.at(momentOf(23, "08:29"), &.{});
    try x.at(momentOf(23, "08:30"), &.{.{ .entry = 1, .minutes = 30, .start = nine }});
    try x.at(momentOf(23, "08:50"), &.{.{ .entry = 4, .minutes = 10, .start = nine }});
    try x.at(momentOf(23, "09:30"), &.{.{ .entry = 5, .minutes = 5, .start = nine }});
    try x.at(momentOf(24, "09:00"), &.{.{ .entry = 2, .minutes = -540, .start = momentOf(24, "00:00") }});
    try x.at(momentOf(24, "09:30"), &.{.{ .entry = 0, .minutes = 30, .start = due }});
    try expectEqual(null, x.r.next);

    // If it repeats the next one is told although this one is not done.
    x.list.items[0] = (calendar.ics.Task{ .due = nine, .reminders = &.{30}, .repeat = .{ .every = .day } }).entry(null);
    try x.at(momentOf(25, "08:30"), &.{.{ .entry = 0, .minutes = 30, .start = momentOf(25, "09:00") }});
    // But not if its rule is for the start on another day.
    try expectEqual(null, (calendar.ics.Task{ .start = nine, .due = due, .repeat = .{ .every = .day } }).entry(null).repeat);
    x.r.told = calendar.Zone.user.toUtc(momentOf(24, "09:30"));

    // In a planner it has a box, unless it is not there at all.
    const Entry = calendar.Planner.Entry;
    for ([_]Entry{
        both.entry(null),
        (calendar.ics.Task{ .due = due, .state = .done }).entry(null),
        (calendar.ics.Task{ .start = nine, .state = .canceled }).entry(null),
        (calendar.ics.Task{}).entry(null),
    }, [_]bool{ false, true, false, false }, [_]bool{ false, false, true, true }) |e, check, hidden| {
        try expect(e.check.? == check and e.hidden == hidden and !e.read_only);
    }

    // What was put off is not told either when it is done meanwhile.
    const again: calendar.Planner.Again = .{ .at = calendar.Zone.user.toUtc(momentOf(24, "09:40")).? };
    for ([_]calendar.ics.Task.State{ .done, .canceled, .started, .open }) |state| {
        both.state = state;
        x.list.items[0] = both.entry(again);
        x.r.told = calendar.Zone.user.toUtc(momentOf(24, "09:20"));
        const is_told = state == .started or state == .open;
        try x.at(momentOf(24, "09:35"), if (is_told) &.{.{ .entry = 0, .minutes = 30, .start = due }} else &.{});
        try x.at(momentOf(24, "09:45"), if (is_told) &[_]Told{.{ .entry = 0, .minutes = null, .start = due }} else &.{});
    }
}

test "the words for a reminder" {
    for ([_]struct { i32, bool, []const u8 }{
        .{ 0, false, "When it begins" },
        .{ 1, false, "1 minute before" },
        .{ 90, false, "90 minutes before" },
        .{ 60, false, "1 hour before" },
        .{ -120, false, "2 hours after it begins" },
        .{ 1440, false, "1 day before" },
        .{ 20160, false, "2 weeks before" },
        .{ -540, true, "On the day at 09:00" },
        .{ 0, true, "On the day at 00:00" },
        .{ 1, true, "The day before at 23:59" },
        .{ 2340, true, "2 days before at 09:00" },
        .{ -1980, true, "1 day later at 09:00" },
    }) |c| {
        var buffer: [60]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buffer);
        try calendar.Reminders.describe(&w, c[0], c[1]);
        try expectText(c[2], w.buffered());
    }
}

test "the reminder in an appointment form" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    const Do = struct {
        fn choose(m: *flitz.Menu, i: usize) !void {
            m.choose(m.group.children.items[i]);
            try app.check();
        }
        fn expectChosen(form: *calendar.AppointmentForm, wanted: []const i32, text: []const u8) !void {
            try testing.expectEqualSlices(i32, wanted, form.event().reminders);
            try expectText(text, form.reminder.current().?.label);
        }
    };
    try Do.expectChosen(f, &.{}, "Never");
    try Do.choose(f.reminder, 3);
    try Do.expectChosen(f, &.{10}, "10 minutes before");
    try expectEqual(1, calls);
    // For whole days there are others, and the old one comes back.
    try x.toggle(f.all_day);
    try Do.expectChosen(f, &.{-540}, "On the day at 09:00");
    try Do.choose(f.reminder, 2);
    try Do.expectChosen(f, &.{900}, "The day before at 09:00");
    try x.toggle(f.all_day);
    try Do.expectChosen(f, &.{10}, "10 minutes before");
    try x.toggle(f.all_day);
    try Do.expectChosen(f, &.{900}, "The day before at 09:00");

    // Those that are not in the list stay, and the user can go back to them.
    var e = x.meeting();
    e.reminders = &.{ 1440, 7 };
    try f.setEvent(e);
    try Do.expectChosen(f, &.{ 1440, 7 }, "1 day before, 7 minutes before");
    try testing.expectEqualDeep(e, f.event());
    const last = f.reminder.group.children.items.len - 1;
    try Do.choose(f.reminder, 0);
    try Do.expectChosen(f, &.{}, "Never");
    try Do.choose(f.reminder, last);
    try Do.expectChosen(f, &.{ 1440, 7 }, "1 day before, 7 minutes before");
    // Without one there is none for whole days either.
    try f.setEvent(x.meeting());
    try expectEqual(last, f.reminder.group.children.items.len);
    try x.toggle(f.all_day);
    try Do.expectChosen(f, &.{}, "Never");
}

test "the words for a reminder of a task" {
    for ([_]struct { i32, bool, []const u8 }{
        .{ 0, false, "When it is due" },
        .{ 60, false, "1 hour before" },
        .{ -120, false, "2 hours after it is due" },
        .{ -540, true, "On the day at 09:00" },
    }) |c| {
        var buffer: [60]u8 = undefined;
        var w: std.Io.Writer = .fixed(&buffer);
        try calendar.Reminders.describeDue(&w, c[0], c[1]);
        try expectText(c[2], w.buffered());
    }
}

const TaskTest = struct {
    s: Setup,
    zones: calendar.ZoneList,
    window: *flitz.Window,
    f: *calendar.TaskForm,

    fn start(x: *TaskTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.zones = .init(testing.allocator, testing.io);
        errdefer x.zones.deinit();
        try x.zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
        try x.zones.add("Asia/Tokyo", "Japan", "JST-9");
        x.window = try .create(0, 0, "test");
        x.f = try .create(&x.window.group, .{}, "", &x.zones);
        try x.window.group.setLayout(flitz.layout.column(&.{grow(x.f)}), .{});
        calls = 0;
        x.f.group.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
    }
    fn end(x: *TaskTest) void {
        x.window.destroy();
        x.zones.deinit();
        flitz.deinit();
    }
    fn timed(x: *TaskTest) calendar.ics.Task {
        return .{ .start = momentOf(23, "09:00"), .due = momentOf(24, "10:30"), .name = "Book", .place = "Room 2", .about = "One\nTwo", .uid = "a", .zone = x.zones.get(0), .reminders = &.{10} };
    }
    /// As if the user had typed all of it.
    fn typeIn(_: *TaskTest, i: *flitz.Input, text: []const u8) !void {
        i.select(0, i.text().len);
        try i.insert(text);
        try app.check();
    }
    fn toggle(_: *TaskTest, b: *flitz.Button) !void {
        _ = b.widget.setState(!b.value());
        b.widget.doCallback();
        try app.check();
    }
    fn choose(_: *TaskTest, m: *flitz.Menu, i: usize) !void {
        m.choose(m.group.children.items[i]);
        try app.check();
    }
    fn expectDates(x: *TaskTest, a: ?calendar.Moment, b: ?calendar.Moment) !void {
        const t = x.f.task();
        try expectEqual(a, t.start);
        try expectEqual(b, t.due);
    }
    fn expectState(x: *TaskTest, state: calendar.ics.Task.State, percent: u8) !void {
        const t = x.f.task();
        try expectEqual(state, t.state);
        try expectEqual(percent, t.percent);
        try expectEqual(state == .done, t.done_at != null);
        // The fields say the same.
        try expectEqual(@as(usize, @backingInt(state)), x.f.state.value().?);
        try expectEqual(@as(f64, @floatFromInt(percent)), x.f.percent.value());
    }
    fn expectProblem(x: *TaskTest, wanted: ?calendar.TaskForm.Problem) !void {
        try expectEqual(wanted, x.f.problem());
        try expectEqual(wanted == null, x.f.isComplete());
        try expectText(if (wanted) |p| calendar.TaskForm.texts.problems[@backingInt(p)] else " ", x.f.note.label);
    }
};

test "a task form changes only what the user does" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    const own: calendar.Zone = .fixed("Mars", 37);
    const timed = x.timed();
    var exact = timed;
    // The fields show no seconds.
    exact.start.?.time.second = 30;
    exact.due = exact.start;
    exact.due.?.time.second = 45;
    exact.zone = &own;
    var only_start = timed;
    only_start.due = null;
    only_start.zone = null;
    only_start.zone_name = "Nowhere/Nothing";
    var only_due = timed;
    only_due.start = null;
    only_due.reminders = &.{ 1440, 7 };
    const all_day: calendar.ics.Task = .{ .start = momentOf(23, "00:00"), .due = momentOf(23, "00:00"), .all_day = true, .reminders = &.{-540}, .color = .gray75 };
    for ([_]calendar.ics.Task{
        .{},
        .{ .name = "Water", .priority = 200, .repeats_more = true, .other = "RRULE:FREQ=DAILY" },
        .{ .due = momentOf(24, "10:30"), .state = .canceled, .repeat = .{ .every = .month, .last = true, .until = day(2027, 5, 1), .except = &.{day(2027, 1, 31)} } },
        .{ .due = momentOf(24, "10:30"), .other = "RECURRENCE-ID:20261224T103000" },
        timed,
        exact,
        only_start,
        only_due,
        all_day,
        .{ .state = .done, .percent = 20, .done_at = momentOf(20, "12:34") },
        .{ .state = .done, .percent = 100 },
        .{ .state = .started, .percent = 43, .priority = 3 },
        .{ .state = .canceled, .percent = 43, .priority = 7 },
        .{ .state = .open, .percent = 5, .priority = 5 },
    }) |t| {
        try f.setTask(t);
        try app.check();
        try testing.expectEqualDeep(t, f.task());
        try expect(f.isComplete());
        try expectEqual(0, calls);
        try x.typeIn(f.place, "Elsewhere");
        var wanted = t;
        wanted.place = "Elsewhere";
        try testing.expectEqualDeep(wanted, f.task());
        // The same item again changes nothing either.
        try x.choose(f.priority, f.priority.value().?);
        try x.choose(f.state, f.state.value().?);
        try testing.expectEqualDeep(wanted, f.task());
        if (t.due) |due| {
            try x.typeIn(f.due_day.input, "2026-12-29");
            wanted.due = .{ .date = day(2026, 12, 29), .time = due.time };
            try testing.expectEqualDeep(wanted, f.task());
        }
        calls = 0;
    }
    try f.setTask(.{ .repeats_more = true });
    try expectText(calendar.TaskForm.texts.repeats_more, f.note.label);
}

test "how a task repeats, in its form" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    // Only with a date.
    try expect(!f.repeat.group.widget.visible());
    try x.typeIn(f.due_day.input, "2026-12-24");
    try expect(f.repeat.group.widget.visible());
    try x.toggle(f.repeat.on);
    try testing.expectEqualDeep(calendar.Repeat{ .every = .week }, f.task().repeat.?);
    try expect(f.repeat.days[3].value());
    // The days are those of the start, if there is one.
    try x.typeIn(f.start_day.input, "2026-12-22");
    try expect(f.repeat.days[1].value() and !f.repeat.days[3].value());
    try x.typeIn(f.start_day.input, "");
    try expect(f.repeat.days[3].value());
    try x.toggle(f.repeat.has_until);
    try x.typeIn(f.repeat.until.input, "2027-");
    try x.expectProblem(.repeat);
    try x.typeIn(f.repeat.until.input, "2027-02-01");
    try x.expectProblem(null);
    try expectEqual(day(2027, 2, 1), f.task().repeat.?.until.?);
    for ([_]usize{ 2, 3 }) |state| {
        try x.choose(f.state, state);
        try expectText(calendar.TaskForm.texts.all_days, f.note.label);
    }
    try x.choose(f.state, 0);
    try expectText(" ", f.note.label);
    // Without a date it cannot, but it does again with one.
    try x.typeIn(f.due_day.input, "");
    try expect(f.task().repeat == null and !f.repeat.group.widget.visible());
    try x.typeIn(f.due_day.input, "2026-12-25");
    try expect(f.task().repeat != null and f.repeat.days[4].value());
    try f.setTask(.{ .due = momentOf(24, "10:30"), .other = "RECURRENCE-ID:20261224T103000" });
    try expect(!f.repeat.group.widget.visible());
}

test "the dates of a task form can be empty" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    try expect(f.all_day.value() and !f.reminder.widget().reallyActive());
    // The first one that comes is a day.
    try x.typeIn(f.due_day.input, "2026-12-");
    try x.expectProblem(.due);
    try x.expectDates(null, null);
    try expectEqual(1, calls);
    try x.typeIn(f.due_day.input, "");
    try x.expectProblem(null);
    try expectEqual(2, calls);
    try x.typeIn(f.due_day.input, "2026-12-29");
    try x.expectProblem(null);
    try x.expectDates(null, momentOf(29, "00:00"));
    try expect(f.task().all_day and f.reminder.widget().reallyActive() and !f.zone.group.widget.reallyActive());
    try expect(!f.due_time.group.widget.visible());
    // With a time, and only that date has one.
    try x.toggle(f.all_day);
    try x.expectDates(null, momentOf(29, "17:00"));
    try expect(f.due_time.group.widget.visible() and !f.start_time.group.widget.visible() and f.zone.group.widget.reallyActive());
    try x.typeIn(f.due_time.input, "12:15");
    try x.typeIn(f.start_day.input, "2026-12-29");
    try x.expectDates(momentOf(29, "09:00"), momentOf(29, "12:15"));
    try x.typeIn(f.start_time.input, "13:00");
    try x.expectProblem(.due_first);
    // For whole days this is no problem, and the times come back.
    try x.toggle(f.all_day);
    try x.expectProblem(null);
    try x.expectDates(momentOf(29, "00:00"), momentOf(29, "00:00"));
    try x.typeIn(f.start_day.input, "2026-12-30");
    try x.expectProblem(.due_first);
    try x.typeIn(f.start_day.input, "2026-12-28");
    try x.toggle(f.all_day);
    try x.expectDates(momentOf(28, "13:00"), momentOf(29, "12:15"));
    // Letter by letter, until it has none.
    try x.typeIn(f.due_day.input, "2026-1");
    try x.expectProblem(.due);
    try x.expectDates(momentOf(28, "13:00"), momentOf(29, "12:15"));
    try x.typeIn(f.due_day.input, "");
    try x.expectProblem(null);
    try x.expectDates(momentOf(28, "13:00"), null);
    // A time that is missing matters only as long as there is a day for it.
    try x.typeIn(f.start_time.input, "");
    try x.expectProblem(.start);
    try x.typeIn(f.start_day.input, "");
    try x.expectProblem(null);
    try x.typeIn(f.start_day.input, "2026-12-28");
    try x.expectDates(momentOf(28, "09:00"), null);
    try x.expectProblem(null);
    // The zone is for a time.
    try x.typeIn(f.zone.input, "Tok");
    try x.expectProblem(.zone);
    try x.typeIn(f.zone.input, "Tokyo");
    try expectEqual(x.zones.get(1), f.task().zone);
    try x.toggle(f.all_day);
    try expectEqual(null, f.task().zone);
    try x.toggle(f.all_day);
    try expectEqual(x.zones.get(1), f.task().zone);
    try x.typeIn(f.start_day.input, "");
    try expectEqual(null, f.task().zone);
    try expect(!f.zone.group.widget.reallyActive());
    try x.typeIn(f.color.input, "re");
    try x.expectProblem(.color);
}

test "how far a task is, in its form" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    // A part of it is started, and all of it is done.
    try x.typeIn(f.percent.input, "40");
    try x.expectState(.started, 40);
    try x.choose(f.state, 2);
    try x.expectState(.done, 100);
    // Back to where it was.
    try x.choose(f.state, 1);
    try x.expectState(.started, 40);
    try x.typeIn(f.percent.input, "100");
    try x.expectState(.done, 100);
    try x.typeIn(f.percent.input, "60");
    try x.expectState(.started, 60);
    try x.typeIn(f.percent.input, "100");
    try x.choose(f.state, 0);
    try x.expectState(.open, 0);
    try x.typeIn(f.percent.input, "101");
    try x.expectProblem(.percent);
    try expectEqual(0, f.task().percent);
    try x.typeIn(f.percent.input, "70");
    try x.expectProblem(null);
    try x.choose(f.state, 3);
    try x.expectState(.canceled, 70);
    try expect(!f.percent.group.widget.reallyActive());
    try x.choose(f.state, 2);
    try x.expectState(.done, 100);
    try expect(f.percent.group.widget.reallyActive());
    // One that was done before is done since then.
    const old: calendar.ics.Task = .{ .state = .done, .percent = 100, .done_at = momentOf(20, "12:34") };
    try f.setTask(old);
    try x.choose(f.state, 3);
    try x.expectState(.canceled, 0);
    try x.choose(f.state, 2);
    try testing.expectEqualDeep(old, f.task());
    // But not the next one.
    try f.setTask(.{});
    try x.choose(f.state, 2);
    try expect(!f.task().done_at.?.eql(old.done_at.?));

    // Every other class has a number of its own.
    for ([_]u8{ 1, 5, 9, 0 }, [_]usize{ 1, 2, 3, 0 }) |number, i| {
        try x.choose(f.priority, i);
        try expectEqual(number, f.task().priority);
    }
}

test "the reminder in a task form" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const f = x.f;
    var t = x.timed();
    t.reminders = &.{0};
    try f.setTask(t);
    try expectText("When it is due", f.reminder.current().?.label);
    try x.choose(f.reminder, 3);
    try expectEqualSlices(i32, &.{10}, f.task().reminders);
    try x.choose(f.reminder, 1);
    // With only a start it is before that.
    try x.typeIn(f.due_day.input, "");
    try expectText("When it begins", f.reminder.current().?.label);
    try expectEqualSlices(i32, &.{0}, f.task().reminders);
    // Without any date there can be none, but it comes back.
    try x.typeIn(f.start_day.input, "");
    try expectEqualSlices(i32, &.{}, f.task().reminders);
    try expect(!f.reminder.widget().reallyActive());
    try x.typeIn(f.due_day.input, "2026-12-29");
    try expectText("When it is due", f.reminder.current().?.label);
    try expectEqualSlices(i32, &.{0}, f.task().reminders);
    try x.toggle(f.all_day);
    try expectText("On the day at 09:00", f.reminder.current().?.label);
    try expectEqualSlices(i32, &.{-540}, f.task().reminders);
    try x.toggle(f.all_day);
    try expectEqualSlices(i32, &.{0}, f.task().reminders);
}

test "asking for a task" {
    var x: TaskTest = undefined;
    try x.start();
    defer x.end();
    const TaskForm = calendar.TaskForm;
    const gpa = testing.allocator;
    var a: Answer = .{ .s = &x.s, .text = "N", .key = .enter };
    try a.later();
    // The old name is selected.
    const done = (try TaskForm.ask(gpa, "Task", x.timed(), &x.zones, .{})).done;
    defer for ([_][]const u8{ done.name, done.place, done.about }) |text| gpa.free(text);
    var wanted = x.timed();
    wanted.name = "N";
    try testing.expectEqualDeep(wanted, done);
    a = .{ .s = &x.s, .key = .escape };
    try a.later();
    try expectEqual(.canceled, try TaskForm.ask(gpa, "Task", .{}, &x.zones, .{}));
    a = .{ .s = &x.s, .x = 30 };
    try a.later();
    try expectEqual(.remove, try TaskForm.ask(gpa, "Task", .{}, &x.zones, .{ .can_remove = true }));
    // The window has the same size if it repeats.
    const plain = a.seen;
    var again = x.timed();
    again.repeat = .{ .every = .week };
    a = .{ .s = &x.s, .key = .escape };
    try a.later();
    try expectEqual(.canceled, try TaskForm.ask(gpa, "Task", again, &x.zones, .{ .can_remove = true }));
    try expectEqual(plain, a.seen);
    // The callback may destroy it.
    const f: *TaskForm = try .create(&x.window.group, .{}, "", &x.zones);
    f.group.widget.setCallback(destroyOther, &f.group.widget);
    f.all_day.widget.doCallback();
    try expectEqual(1, x.window.group.children.items.len);
}

/// Reads events and writes them again, with a few zones that do not depend on the system.
const Again = struct {
    zones: calendar.ZoneList,
    file: calendar.ics.File,
    text: []u8,

    fn init(a: *Again, comptime lines: []const u8) !void {
        a.zones = .init(testing.allocator, testing.io);
        errdefer a.zones.deinit();
        try a.zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
        try a.zones.add("America/New_York", "United States", "EST5EDT,M3.2.0,M11.1.0");
        a.file = try calendar.ics.parse(testing.allocator, "BEGIN:VCALENDAR\nVERSION:2.0\n" ++ lines ++ "\nEND:VCALENDAR\n", &a.zones);
        errdefer a.file.deinit();
        a.text = try written(a.file.events);
    }
    fn deinit(a: *Again) void {
        testing.allocator.free(a.text);
        a.file.deinit();
        a.zones.deinit();
    }
    fn written(events: []const calendar.ics.Event) ![]u8 {
        var out: std.Io.Writer.Allocating = .init(testing.allocator);
        errdefer out.deinit();
        try calendar.ics.write(testing.allocator, testing.io, &out.writer, events, .{ .stamp = .{ .date = .{ .year = 2026, .month = 1, .day = 1 } } });
        return out.toOwnedSlice();
    }
    fn has(a: *const Again, line: []const u8) !void {
        try expectLine(a.text, line, true);
    }
    fn hasNot(a: *const Again, line: []const u8) !void {
        try expectLine(a.text, line, false);
    }
    /// A whole line, or the beginning of one that ends with "*".
    fn expectLine(text: []const u8, wanted: []const u8, there: bool) !void {
        errdefer std.debug.print("{s}\nshould {s}have {s}\n", .{ text, if (there) "" else "not ", wanted });
        var lines = std.mem.splitSequence(u8, text, "\r\n");
        const found = while (lines.next()) |line| {
            if (std.mem.endsWith(u8, wanted, "*")) {
                if (std.mem.startsWith(u8, line, wanted[0 .. wanted.len - 1])) break true;
            } else if (std.mem.eql(u8, line, wanted)) break true;
        } else false;
        try expectEqual(there, found);
    }
};

fn dayOf(month: i32, n: i32) flitz.Date {
    return flitz.Date.init(2026, month, n).?;
}

test "moving what is on a day of the week in each month" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    // The second Tuesday in July is the 14th, but the second Wednesday is the 8th.
    var r: calendar.Repeat = .{ .every = .month, .by_weekday = true, .except = &.{dayOf(7, 14)} };
    const later = (try r.moved(arena.allocator(), dayOf(6, 9), 1)).?;
    try expectEqual(dayOf(7, 8), later.repeat.except[0]);
    try expectEqual(dayOf(8, 12), later.repeat.next(later.first, dayOf(6, 11)).?);
    // And back again.
    const back = (try later.repeat.moved(arena.allocator(), later.first, -1)).?;
    try testing.expectEqualDeep(calendar.Repeat.Rest{ .first = dayOf(6, 9), .repeat = r }, back);

    // The last one stays.
    r = .{ .every = .month, .by_weekday = true, .until = dayOf(7, 8) };
    const earlier = (try r.moved(arena.allocator(), dayOf(6, 10), -1)).?;
    try expectEqual(dayOf(7, 14), earlier.repeat.next(earlier.first, dayOf(6, 10)).?);
    try expectEqual(null, earlier.repeat.next(earlier.first, dayOf(7, 15)));
    // And no more come.
    r.until = dayOf(7, 14);
    const longer = (try r.moved(arena.allocator(), dayOf(5, 12), 1)).?;
    try expectEqual(dayOf(7, 8), longer.repeat.next(longer.first, dayOf(6, 11)).?);
    try expectEqual(null, longer.repeat.next(longer.first, dayOf(7, 9)));
    // A day on which there is none anyway only moves along.
    r.until = dayOf(7, 31);
    try expectEqual(dayOf(8, 1), (try r.moved(arena.allocator(), dayOf(6, 9), 1)).?.repeat.until.?);
}

test "moving every other week over the start of a week" {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const r: calendar.Repeat = .{ .every = .week, .interval = 2, .weekdays = .initMany(&.{ .monday, .thursday }) };
    const first = dayOf(6, 8);
    var days: i32 = -9;
    while (days < 10) : (days += 1) {
        const m = (try r.moved(arena.allocator(), first, days)).?;
        var a = first;
        for (0..8) |_| {
            a = r.next(first, a).?;
            try expectEqual(a.addDays(days).?, m.repeat.next(m.first, a.addDays(days).?).?);
            const next = r.next(first, a.addDays(1).?).?;
            try expectEqual(next.addDays(days).?, m.repeat.next(m.first, a.addDays(days + 1).?).?);
            a = next;
        }
    }
    // The first week of all begins before there are dates.
    const start = flitz.Date.init(1, 1, 1).?;
    const sundays: calendar.Repeat = .{ .every = .week, .interval = 2, .weekdays = .initMany(&.{ .monday, .sunday }), .week_start = .sunday };
    try expectEqual(start, sundays.next(start, start).?);
}

test "weeks of a calendar file that begin on Sunday" {
    var a: Again = undefined;
    // The 4th is a Sunday.
    try a.init("BEGIN:VEVENT\nUID:a\nDTSTART;VALUE=DATE:20260104\nRRULE:FREQ=WEEKLY;INTERVAL=2;WKST=SU;BYDAY=SU,TH\nEND:VEVENT");
    defer a.deinit();
    const e = a.file.events[0];
    try expect(!e.repeats_more);
    try expectEqual(dayOf(1, 8), e.repeat.?.next(e.start.date, dayOf(1, 5)).?);
    try expectEqual(dayOf(1, 18), e.repeat.?.next(e.start.date, dayOf(1, 9)).?);
    try a.has("RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TH,SU;WKST=SU");
}

test "one is canceled of a rule that is not understood" {
    const rule = "BEGIN:VEVENT\nUID:a\nDTSTART;TZID=Europe/Berlin:20260101T090000\nRRULE:FREQ=MONTHLY;BYMONTHDAY=1,15\nEND:VEVENT\n";
    for ([_][]const u8{ "20260115T080000Z", "20260715T070000Z" }, 0..) |wanted, i| {
        var a: Again = undefined;
        const end = "\nDTSTART;TZID=Europe/Berlin:20260115T090000\nSTATUS:CANCELLED\nEND:VEVENT";
        if (i == 0)
            try a.init(rule ++ "BEGIN:VEVENT\nUID:a\nRECURRENCE-ID;TZID=Europe/Berlin:20260115T090000" ++ end)
        else
            try a.init(rule ++ "BEGIN:VEVENT\nUID:a\nRECURRENCE-ID;VALUE=DATE:20260715" ++ end);
        defer a.deinit();
        try expectEqual(1, a.file.events.len);
        try a.has("RRULE:FREQ=MONTHLY;BYMONTHDAY=1,15");
        var line: [40]u8 = undefined;
        try a.has(try std.fmt.bufPrint(&line, "EXDATE:{s}", .{wanted}));
    }
    // In a zone that nobody knows, and whose name has two lines.
    inline for (.{ "Nowhere", "No\\nwhere" }, .{ "EXDATE;TZID=\"Nowhere\":20260115T090000", "EXDATE;TZID=\"No where\":20260115T090000" }) |zone, wanted| {
        var a: Again = undefined;
        try a.init("BEGIN:VEVENT\nUID:a\nDTSTART;TZID=" ++ zone ++ ":20260101T090000\nRRULE:FREQ=MONTHLY;BYMONTHDAY=1,15\nEND:VEVENT\n" ++
            "BEGIN:VEVENT\nUID:a\nRECURRENCE-ID;TZID=" ++ zone ++ ":20260115T090000\nDTSTART;TZID=" ++ zone ++ ":20260115T090000\nSTATUS:CANCELLED\nEND:VEVENT");
        defer a.deinit();
        try a.has(wanted);
    }
}

test "a whole day instead of an evening in another zone" {
    var a: Again = undefined;
    try a.init("BEGIN:VEVENT\nUID:a\nDTSTART;TZID=America/New_York:20260105T200000\nDTEND;TZID=America/New_York:20260105T210000\nRRULE:FREQ=DAILY;COUNT=5\nEND:VEVENT\n" ++
        "BEGIN:VEVENT\nUID:a\nRECURRENCE-ID:20260108T010000Z\nDTSTART;VALUE=DATE:20260107\nEND:VEVENT");
    defer a.deinit();
    try testing.expectEqualSlices(flitz.Date, &.{dayOf(1, 7)}, a.file.events[0].repeat.?.except);
    try a.has("RECURRENCE-ID;TZID=America/New_York:20260107T200000");
    try a.hasNot("EXDATE*");
}

test "one that is also instead of the later ones" {
    var a: Again = undefined;
    try a.init("BEGIN:VEVENT\nUID:a\nDTSTART:20260105T090000Z\nRRULE:FREQ=DAILY;COUNT=5\nEND:VEVENT\n" ++
        "BEGIN:VEVENT\nUID:a\nRECURRENCE-ID;RANGE=THISANDFUTURE:20260107T090000Z\nDTSTART:20260107T110000Z\nEND:VEVENT");
    defer a.deinit();
    try expect(a.file.events[1].and_later);
    try a.has("RECURRENCE-ID;RANGE=THISANDFUTURE:20260107T090000Z");
}

test "a single day besides a rule is moved or canceled" {
    const rule = "BEGIN:VEVENT\nUID:a\nDTSTART:20260105T090000Z\nRRULE:FREQ=WEEKLY;COUNT=5\nRDATE:20260107T150000Z\nEND:VEVENT\n" ++
        "BEGIN:VEVENT\nUID:a\nRECURRENCE-ID:20260107T150000Z\nDTSTART:20260108T110000Z\n";
    {
        var a: Again = undefined;
        try a.init(rule ++ "END:VEVENT");
        defer a.deinit();
        try expectEqual(0, a.file.events[0].repeat.?.except.len);
        try a.has("RDATE:20260107T150000Z");
        try a.has("RECURRENCE-ID:20260107T150000Z");
        try a.hasNot("EXDATE*");
        try a.hasNot("UID:a-*");
    }
    var a: Again = undefined;
    try a.init(rule ++ "STATUS:CANCELLED\nEND:VEVENT");
    defer a.deinit();
    try a.has("EXDATE:20260107T150000Z");
    // Also if it is read once more.
    var file = try calendar.ics.parse(testing.allocator, a.text, &a.zones);
    defer file.deinit();
    const text = try Again.written(file.events);
    defer testing.allocator.free(text);
    try expectText(a.text, text);
}

test "a time that the clocks skip is left out" {
    var a: Again = undefined;
    // At half past two there is none on the 29th, and the other program means half past three.
    try a.init("BEGIN:VEVENT\nUID:a\nDTSTART;TZID=Europe/Berlin:20260327T023000\nRRULE:FREQ=DAILY;COUNT=5\nEXDATE:20260329T013000Z,20260330T013000Z\nEND:VEVENT");
    defer a.deinit();
    // The second one is at another time.
    try testing.expectEqualSlices(flitz.Date, &.{dayOf(3, 29)}, a.file.events[0].repeat.?.except);
    try a.has("EXDATE;TZID=Europe/Berlin:20260329T023000");
}

test "zones of a calendar file whose rules end" {
    const zone = "BEGIN:VTIMEZONE\nTZID:X1\nBEGIN:STANDARD\nDTSTART:19991031T030000\nTZOFFSETFROM:+0200\nTZOFFSETTO:+0100\nRRULE:FREQ=YEARLY;COUNT=2\nEND:STANDARD\n" ++
        "BEGIN:DAYLIGHT\nDTSTART:20000326T020000\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0200\nRRULE:FREQ=YEARLY;COUNT=3\nEND:DAYLIGHT\nEND:VTIMEZONE\n";
    var a: Again = undefined;
    try a.init(zone ++ "BEGIN:VEVENT\nDTSTART;TZID=X1:20001224T120000\nEND:VEVENT\nBEGIN:VEVENT\nDTSTART;TZID=X1:20011224T120000\nEND:VEVENT");
    defer a.deinit();
    for (a.file.events, [_]i32{ 11, 10 }) |e, hour| try expectEqual(hour * 3600, e.zone.?.toUtc(e.start).?.time.number());
}

test "zones of a calendar file with very many changes" {
    // These take very long if each step counts from the first one. Nobody changes the clocks each day, so such zones are not known.
    inline for (.{ "MONTHLY", "DAILY", "WEEKLY" }) |every| {
        var a: Again = undefined;
        try a.init("BEGIN:VTIMEZONE\nTZID:X1\nBEGIN:STANDARD\nDTSTART:00010101T000000\nTZOFFSETFROM:+0100\nTZOFFSETTO:+0100\nRRULE:FREQ=" ++ every ++ ";COUNT=99999999\nEND:STANDARD\nEND:VTIMEZONE\n" ++
            "BEGIN:VEVENT\nDTSTART;TZID=X1:20260105T090000\nEND:VEVENT");
        defer a.deinit();
        try expectEqual(std.mem.eql(u8, every, "MONTHLY"), a.file.events[0].zone != null);
    }
}

test "another zone for one of a series" {
    var x: FormTest = undefined;
    try x.start();
    defer x.end();
    const berlin = x.zones.get(x.zones.indexOf("Europe/Berlin").?).?;
    var all = x.meeting();
    all.uid = "a";
    all.zone = berlin;
    all.repeat = .{ .every = .week, .except = &.{all.start.date} };
    var one = all;
    one.repeat = null;
    one.occurrence = one.start;
    try x.f.setEvent(one);
    // Nothing in between counts, such as no zone at all.
    for ([_][]const u8{ "", "Asia/Tokyo" }) |zone| {
        try x.typeIn(x.f.zone.input, zone);
        try app.check();
    }
    const new = x.f.event();
    try expect(new.zone != null and new.zone != berlin);
    const both = try Again.written(&.{ all, new });
    defer testing.allocator.free(both);
    try Again.expectLine(both, "RECURRENCE-ID;TZID=Europe/Berlin:20261223T090000", true);
    try Again.expectLine(both, "UID:a-*", false);
    const alone = try Again.written(&.{new});
    defer testing.allocator.free(alone);
    try Again.expectLine(alone, "RECURRENCE-ID;TZID=Asia/Tokyo:20261223T170000", true);
}

test "ends in a calendar file that are no times" {
    const begin = "BEGIN:VEVENT\nDTSTART:20260105T090000Z\n";
    inline for (.{
        .{ begin ++ "DTEND:20260105T1000Z\nEND:VEVENT", 1 },
        .{ begin ++ "DURATION:PT1X\nEND:VEVENT", 1 },
        .{ begin ++ "DTEND:20260105T100000Z\nEND:VEVENT", 0 },
        // Without one, or before the start, it only has no length.
        .{ begin ++ "END:VEVENT", 0 },
        .{ begin ++ "DTEND:20260105T080000Z\nEND:VEVENT", 0 },
        // Nobody sees this one.
        .{ begin ++ "DTEND:soon\nSTATUS:CANCELLED\nEND:VEVENT", 0 },
        .{ "BEGIN:VTODO\nDTSTART:20260105T090000Z\nDURATION:soon\nEND:VTODO", 1 },
        .{ "BEGIN:VTODO\nDTSTART:20260105T090000Z\nDURATION:PT1H\nEND:VTODO", 0 },
    }) |v| {
        var a: Again = undefined;
        try a.init(v[0]);
        defer a.deinit();
        try expectEqual(v[1], a.file.without_end);
        try expectEqual(0, a.file.skipped);
        try expectEqual(1, a.file.events.len + a.file.tasks.len + a.file.canceled);
    }
}
