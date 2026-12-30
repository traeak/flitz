// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Cards in columns.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const wheel = helpers.wheel;
const BoardView = flitz.BoardView;
const Id = BoardView.Id;

/// The cards are letters.
const Letters = struct {
    columns: [4]std.ArrayList(u8) = @splat(.empty),
    used: usize = 4,
    asked: usize = 0,
    name: [1]u8 = undefined,
    long: []const u8 = "",
    hint: []const u8 = "",

    const all: BoardView.Source.VTable = .{ .columns = columnCount, .columnName = columnName, .count = count, .card = card, .move = move, .remove = remove };
    const picky: BoardView.Source.VTable = .{ .columns = columnCount, .columnName = columnName, .count = count, .card = card, .move = move, .allows = notThird };
    const plain: BoardView.Source.VTable = .{ .columns = columnCount, .columnName = columnName, .count = count, .card = card };

    fn of(context: *anyopaque) *Letters {
        return @ptrCast(@alignCast(context));
    }
    fn columnCount(context: *anyopaque) usize {
        return of(context).used;
    }
    fn columnName(_: *anyopaque, _: usize) flitz.Widget.Error![]const u8 {
        return "A column";
    }
    fn count(context: *anyopaque, column: usize) usize {
        std.debug.assert(column < of(context).used);
        return of(context).columns[column].items.len;
    }
    fn card(context: *anyopaque, id: Id) flitz.Widget.Error!BoardView.Card {
        const l = of(context);
        l.asked += 1;
        l.name = .{l.columns[id.column].items[id.index]};
        return .{ .name = if (0 < l.long.len) l.long else &l.name, .color = if (l.name[0] == 'a') .rgb(0, 200, 0) else null, .tooltip = l.hint };
    }
    fn move(context: *anyopaque, id: Id, to: Id) flitz.Widget.Error!void {
        const l = of(context);
        const letter = l.columns[id.column].orderedRemove(id.index);
        try l.columns[to.column].insert(testing.allocator, to.index, letter);
    }
    fn notThird(_: *anyopaque, _: Id, column: usize) bool {
        return column != 2;
    }
    fn remove(context: *anyopaque, id: Id) flitz.Widget.Error!void {
        _ = of(context).columns[id.column].orderedRemove(id.index);
    }
};

var reasons: std.EnumArray(BoardView.Reason, u32) = .initFill(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const b: *BoardView = @ptrCast(@alignCast(data.?));
    reasons.getPtr(b.reason).* += 1;
}

const BoardTest = struct {
    s: Setup,
    window: *flitz.Window,
    b: *BoardView,
    l: Letters,

    /// Four columns, the third of which is empty. There is room for all cards.
    fn begin(x: *BoardTest) !void {
        try x.s.start();
        x.l = .{};
        for ([_][]const u8{ "abc", "de", "", "f" }, &x.l.columns) |text, *column| try column.appendSlice(testing.allocator, text);
        x.window = try .create(800, 600, "test");
        x.b = try .create(&x.window.group, .init(30, 40, 700, 400), "");
        x.b.setSource(.{ .context = &x.l, .vtable = &Letters.all });
        x.b.group.widget.setCallback(note, x.b);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.b.group.widget.takeFocus();
        try app.check();
        reasons = .initFill(0);
    }
    fn end(x: *BoardTest) void {
        for (&x.l.columns) |*c| c.deinit(testing.allocator);
        x.window.destroy();
        flitz.deinit();
    }
    /// The middle of a place for a card, in the window.
    fn at(x: *BoardTest, column: usize, index: usize) ![2]i32 {
        const r = try x.b.placeOf(.{ .column = column, .index = index });
        return .{ 30 + r.centerX(), 40 + r.centerY() };
    }
    fn push(x: *BoardTest, p: [2]i32, down: bool) !void {
        try mouse(&x.s, x.window, p[0], p[1], down);
    }
    fn move(x: *BoardTest, p: [2]i32) !void {
        try moveTo(&x.s, x.window, p[0], p[1]);
    }
    fn drag(x: *BoardTest, a: [2]i32, b: [2]i32) !void {
        try single(&x.s, x.window, a[0], a[1], .{});
        try x.push(a, true);
        try x.move(b);
        try x.push(b, false);
    }
    /// The letters of all columns.
    fn expectCards(x: *BoardTest, columns: [4][]const u8) !void {
        for (columns, x.l.columns) |text, c| try testing.expectEqualStrings(text, c.items);
    }
    fn expectReasons(x: *BoardTest, wanted: std.enums.EnumFieldStruct(BoardView.Reason, u32, 0)) !void {
        _ = x;
        try expectEqual(std.EnumArray(BoardView.Reason, u32).initDefault(0, wanted), reasons);
        reasons = .initFill(0);
    }
    fn pixel(x: *BoardTest, p: [2]i32) u32 {
        return x.window.surface.at(@intCast(p[0]), @intCast(p[1])) & 0xffffff;
    }
};

test "moving cards" {
    for ([_]bool{ false, true }) |rtl| {
        var x: BoardTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        try app.check();
        const b = x.b;
        try expect(((try x.at(0, 0))[0] < (try x.at(3, 0))[0]) != rtl);
        // Down, up, and to the end.
        try x.drag(try x.at(0, 0), try x.at(0, 1));
        try x.expectCards(.{ "bac", "de", "", "f" });
        try expectEqual(Id{ .column = 0, .index = 1 }, b.selected);
        try x.expectReasons(.{ .selected = 1, .moved = 1 });
        try x.drag(try x.at(0, 2), try x.at(0, 0));
        try x.expectCards(.{ "cba", "de", "", "f" });
        try x.drag(try x.at(0, 0), try x.at(0, 4));
        try x.expectCards(.{ "bac", "de", "", "f" });
        // To others, between two and after the last one.
        try x.drag(try x.at(0, 2), try x.at(1, 1));
        try x.expectCards(.{ "ba", "dce", "", "f" });
        try expectEqual(Id{ .column = 1, .index = 1 }, b.selected);
        try x.drag(try x.at(1, 0), try x.at(2, 3));
        try x.expectCards(.{ "ba", "ce", "d", "f" });
        try expectEqual(Id{ .column = 2, .index = 0 }, b.selected);
        // Farther than the last column, and above the first card.
        try x.drag(try x.at(1, 1), .{ if (rtl) 5 else 780, -300 });
        try x.expectCards(.{ "ba", "c", "d", "ef" });
        reasons = .initFill(0);
        // Back to where it was is no move, and neither is the escape key.
        try x.push(try x.at(0, 0), true);
        try x.move(try x.at(3, 0));
        try app.check();
        try expectEqual(Id{ .column = 3, .index = 0 }, b.hold.?.to);
        try x.move(try x.at(0, 0));
        try x.push(try x.at(0, 0), false);
        try x.expectReasons(.{ .selected = 1 });
        try x.push(try x.at(0, 0), true);
        try x.move(try x.at(3, 0));
        try press(&x.s, x.window, .escape, "");
        try expectEqual(null, b.hold);
        try x.push(try x.at(3, 0), false);
        try x.expectReasons(.{});
        try x.expectCards(.{ "ba", "c", "d", "ef" });
        try expect(!b.group.widget.vtable.handle(&b.group.widget, .cancel));
        // Not where the program does not want it. Then it stays where it was.
        b.setSource(.{ .context = &x.l, .vtable = &Letters.picky });
        try app.check();
        try x.push(try x.at(0, 0), true);
        try x.move(try x.at(1, 0));
        try expectEqual(1, b.hold.?.to.column);
        try x.move(try x.at(2, 0));
        try expectEqual(b.hold.?.id, b.hold.?.to);
        try x.push(try x.at(2, 0), false);
        try x.expectCards(.{ "ba", "c", "d", "ef" });
        // Its own column needs no permission.
        try x.drag(try x.at(3, 0), try x.at(3, 1));
        try x.expectCards(.{ "ba", "c", "d", "fe" });
        try x.l.columns[2].append(testing.allocator, 'x');
        b.itemsChanged();
        try app.check();
        try x.drag(try x.at(2, 0), try x.at(2, 1));
        try x.expectCards(.{ "ba", "c", "xd", "fe" });
        _ = x.l.columns[2].orderedRemove(0);
        std.mem.reverse(u8, x.l.columns[3].items);
        // Not at all.
        b.setSource(.{ .context = &x.l, .vtable = &Letters.plain });
        try app.check();
        try x.drag(try x.at(0, 0), try x.at(1, 0));
        try x.expectCards(.{ "ba", "c", "d", "ef" });
        // The program changes something while one is held.
        b.setSource(.{ .context = &x.l, .vtable = &Letters.all });
        try app.check();
        try x.push(try x.at(0, 0), true);
        try x.move(try x.at(1, 0));
        x.l.columns[0].clearRetainingCapacity();
        b.itemsChanged();
        try app.check();
        try expectEqual(null, b.selected);
        try x.push(try x.at(1, 0), false);
        try x.expectCards(.{ "", "c", "d", "ef" });
        // It is hidden while one is held.
        try x.push(try x.at(1, 0), true);
        try x.move(try x.at(0, 0));
        b.group.widget.hide();
        try expectEqual(null, b.hold);
        b.group.widget.show();
        try app.check();
    }
}

test "selecting cards" {
    var x: BoardTest = undefined;
    try x.begin();
    defer x.end();
    const b = x.b;
    const p = try x.at(1, 1);
    try single(&x.s, x.window, p[0], p[1], .{});
    try expectEqual(Id{ .column = 1, .index = 1 }, b.selected);
    try x.expectReasons(.{ .selected = 1 });
    for (0..2) |_| for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{ .activated = 1 });
    // The third click is no second double click.
    for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{});
    // One click each on two of them.
    const q = try x.at(1, 0);
    try single(&x.s, x.window, p[0], p[1], .{});
    b.select(.{ .column = 1, .index = 0 });
    for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{ .selected = 1 });
    // The hand of the user is not that calm.
    try single(&x.s, x.window, q[0], q[1], .{});
    try x.push(q, true);
    try x.move(.{ q[0] + 1, q[1] + 1 });
    try expect(!b.hold.?.has_moved);
    try x.push(.{ q[0] + 1, q[1] + 1 }, false);
    try x.expectReasons(.{ .selected = 1, .activated = 1 });
    // Between two cards, and where there are none.
    try single(&x.s, x.window, q[0], @divTrunc(q[1] + p[1], 2), .{});
    try expectEqual(null, b.selected);
    b.select(.{ .column = 0, .index = 0 });
    const none = try x.at(2, 1);
    try single(&x.s, x.window, none[0], none[1], .{});
    try expectEqual(null, b.selected);
    try x.expectReasons(.{ .selected = 2 });
    try expectEqual(null, try b.cardAt(p[0] - 30, b.area.view.y - 1));
    // Moving away with the second click is no double click, also if the cards cannot be moved.
    b.setSource(.{ .context = &x.l, .vtable = &Letters.plain });
    b.select(.{ .column = 1, .index = 1 });
    try app.check();
    try single(&x.s, x.window, p[0], p[1], .{});
    try x.push(p, true);
    try x.move(none);
    try x.push(none, false);
    try x.expectReasons(.{});
    // Another button does nothing while the first one is down.
    try x.push(p, true);
    app.current.button = .right;
    try expect(b.group.widget.vtable.handle(&b.group.widget, .push));
    try x.push(p, false);
    // Other buttons are for what is around it.
    app.current.button = .right;
    try expect(!b.group.widget.vtable.handle(&b.group.widget, .push));
}

test "keys for cards" {
    for ([_]bool{ false, true }) |rtl| {
        var x: BoardTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const b = x.b;
        const on: flitz.event.Key, const back: flitz.event.Key = if (rtl) .{ .left, .right } else .{ .right, .left };
        // Nothing to move yet.
        try hold(&x.s, x.window, .down, .{ .ctrl = true });
        try expectEqual(null, b.selected);
        const Step = struct { flitz.event.Key, usize, usize };
        // The empty column is left out.
        for ([_]Step{ .{ .down, 0, 0 }, .{ .down, 0, 1 }, .{ .down, 0, 2 }, .{ .down, 0, 2 }, .{ on, 1, 1 }, .{ on, 3, 0 }, .{ on, 3, 0 }, .{ back, 1, 0 }, .{ .end, 1, 1 }, .{ back, 0, 1 }, .{ .home, 0, 0 }, .{ .up, 0, 0 }, .{ back, 0, 0 } }) |step| {
            try hold(&x.s, x.window, step[0], .{});
            try expectEqual(Id{ .column = step[1], .index = step[2] }, b.selected);
        }
        try x.expectReasons(.{ .selected = 9 });
        const Move = struct { flitz.event.Key, [4][]const u8 };
        for ([_]Move{
            .{ .up, .{ "abc", "de", "", "f" } },
            .{ .down, .{ "bac", "de", "", "f" } },
            .{ .end, .{ "bca", "de", "", "f" } },
            .{ .down, .{ "bca", "de", "", "f" } },
            .{ on, .{ "bc", "dea", "", "f" } },
            .{ .up, .{ "bc", "dae", "", "f" } },
            .{ on, .{ "bc", "de", "a", "f" } },
            .{ on, .{ "bc", "de", "", "af" } },
            .{ on, .{ "bc", "de", "", "af" } },
            .{ .end, .{ "bc", "de", "", "fa" } },
            .{ .home, .{ "bc", "de", "", "af" } },
            .{ back, .{ "bc", "de", "a", "f" } },
        }) |step| {
            try hold(&x.s, x.window, step[0], .{ .ctrl = true });
            try x.expectCards(step[1]);
            const id = b.selected.?;
            try expectEqual('a', x.l.columns[id.column].items[id.index]);
        }
        try x.expectReasons(.{ .moved = 9 });
        // Columns that it may not go to are left out.
        b.setSource(.{ .context = &x.l, .vtable = &Letters.picky });
        b.select(.{ .column = 1, .index = 0 });
        try hold(&x.s, x.window, on, .{ .ctrl = true });
        try x.expectCards(.{ "bc", "e", "a", "df" });
        // There is nothing for removing.
        try press(&x.s, x.window, .delete, "");
        try x.expectCards(.{ "bc", "e", "a", "df" });
        b.setSource(.{ .context = &x.l, .vtable = &Letters.plain });
        b.select(.{ .column = 0, .index = 0 });
        try hold(&x.s, x.window, on, .{ .ctrl = true });
        try x.expectCards(.{ "bc", "e", "a", "df" });
        reasons = .initFill(0);
        b.setSource(.{ .context = &x.l, .vtable = &Letters.all });
        try press(&x.s, x.window, .delete, "");
        try x.expectReasons(.{});
        b.select(.{ .column = 3, .index = 0 });
        try press(&x.s, x.window, .enter, "\r");
        try x.expectReasons(.{});
        b.group.widget.when.enter_key = true;
        try press(&x.s, x.window, .enter, "\r");
        try x.expectReasons(.{ .activated = 1 });
        // Not while the mouse holds one.
        try app.check();
        const p = try x.at(0, 0);
        b.select(.{ .column = 0, .index = 0 });
        try x.push(p, true);
        try press(&x.s, x.window, .delete, "");
        try hold(&x.s, x.window, .down, .{});
        try expectEqual(Id{ .column = 0, .index = 0 }, b.selected);
        try x.push(p, false);
        b.select(.{ .column = 3, .index = 0 });
        try press(&x.s, x.window, .delete, "");
        try x.expectCards(.{ "bc", "e", "a", "f" });
        try expectEqual(null, b.selected);
        try x.expectReasons(.{ .removed = 1 });
        // No columns at all.
        x.l.used = 0;
        b.itemsChanged();
        try app.check();
        try hold(&x.s, x.window, .down, .{});
        try single(&x.s, x.window, 200, 200, .{});
        try expectEqual(null, b.selected);
        b.setSource(null);
        try app.check();
        try single(&x.s, x.window, 200, 200, .{});
    }
}

test "more cards than there is room for" {
    for ([_]bool{ false, true }) |rtl| {
        var x: BoardTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const b = x.b;
        const a = &b.area;
        try x.l.columns[1].appendNTimes(testing.allocator, 'x', 10_000);
        b.itemsChanged();
        b.group.widget.resize(.init(30, 40, 300, 400));
        x.l.asked = 0;
        try app.check();
        try expect(0 < x.l.asked and x.l.asked < 30);
        try expect(a.view.w < a.content.w and a.view.h < a.content.h);
        // It begins where one reads first.
        const first = try b.placeOf(.{ .column = 0, .index = 0 });
        try expectEqual(first, first.intersect(a.view));
        b.select(.{ .column = 1, .index = 0 });
        try hold(&x.s, x.window, .end, .{});
        try app.check();
        try expectEqual(Id{ .column = 1, .index = 10_001 }, b.selected);
        var seen = try b.placeOf(b.selected.?);
        try expectEqual(seen, seen.intersect(a.view));
        const y = a.y;
        try wheel(&x.s, x.window, 100, 200, -1);
        try expect(a.y < y);
        // Held at the edges it goes on by itself.
        a.scrollToStart();
        try app.check();
        const start = a.x;
        const p = try x.at(0, 0);
        try x.push(p, true);
        try x.move(.{ if (rtl) 40 else 320, 40 + a.view.bottom() - 4 });
        try expect(b.group.widget.hasTimeout());
        for (0..60) |_| {
            b.group.widget.removeTimeout();
            try b.group.widget.addTimeout(0);
            try app.check();
        }
        try expect(0 < a.y and a.x != start);
        try expectEqual(if (rtl) 0 else a.content.w - a.view.w, a.x);
        // The wheel works, too, and the card stays at the mouse.
        const at = b.hold.?.at;
        const index = b.hold.?.to.index;
        try wheel(&x.s, x.window, if (rtl) 40 else 320, 200, 5);
        try expectEqual(at[0], b.hold.?.at[0]);
        try expect(index <= b.hold.?.to.index);
        try x.push(.{ if (rtl) 40 else 320, 200 }, false);
        try expect(!b.group.widget.hasTimeout());
        try expectEqual(2, x.l.columns[0].items.len);
        try app.check();
        seen = try b.placeOf(b.selected.?);
        try expectEqual(seen, seen.intersect(a.view));
        // The place changes when the wheel is turned.
        a.scrollToStart();
        try app.check();
        const one = try x.at(0, 0);
        const other = try x.at(0, 1);
        try x.l.columns[0].appendNTimes(testing.allocator, 'y', 100);
        b.itemsChanged();
        try app.check();
        try x.push(one, true);
        try x.move(other);
        try expectEqual(Id{ .column = 0, .index = 1 }, b.hold.?.to);
        try wheel(&x.s, x.window, other[0], other[1], 5);
        try expect(1 < b.hold.?.to.index);
        try press(&x.s, x.window, .escape, "");
        try x.push(other, false);
        // What is hidden behind the names of the columns is not at the mouse.
        a.scrollTo(a.x, @divTrunc(a.view.h, 2));
        try app.check();
        for (0..@intCast(a.view.y)) |up| try expectEqual(null, try b.cardAt(one[0] - 30, @intCast(up)));
        // Room for one more where it goes.
        for (x.l.columns[1..]) |*c| c.clearRetainingCapacity();
        x.l.columns[0].clearRetainingCapacity();
        try x.l.columns[0].appendSlice(testing.allocator, "abcdefghij");
        try x.l.columns[1].appendSlice(testing.allocator, "abcdefghij");
        b.itemsChanged();
        try app.check();
        a.scrollToStart();
        try app.check();
        const high = a.content.h;
        const from = try x.at(0, 0);
        try x.push(from, true);
        try x.move(try x.at(1, 0));
        try app.check();
        try expect(high < a.content.h);
        try press(&x.s, x.window, .escape, "");
        try app.check();
        try expectEqual(high, a.content.h);
        try x.push(try x.at(1, 0), false);
    }
}

test "cards on the screen" {
    var x: BoardTest = undefined;
    try x.begin();
    defer x.end();
    const b = x.b;
    const r = try b.placeOf(.{ .column = 0, .index = 0 });
    try expectEqual(0x00c800, x.pixel(.{ 30 + r.x + 2, 40 + r.centerY() }));
    app.setRightToLeft(true);
    try app.check();
    const mirrored = try b.placeOf(.{ .column = 0, .index = 0 });
    try expectEqual(0x00c800, x.pixel(.{ 30 + mirrored.right() - 3, 40 + mirrored.centerY() }));
    app.setRightToLeft(false);
    try app.check();
    // The others make room for the one that is held.
    const second = try x.at(0, 1);
    const empty = try x.at(2, 0);
    const panel = x.pixel(empty);
    try expectEqual(0xffffff, x.pixel(.{ second[0] + 40, second[1] }));
    const p = try x.at(0, 0);
    try x.push(p, true);
    try x.move(.{ empty[0] + 20, empty[1] + 10 });
    try app.check();
    // It is drawn at the mouse, and its place below it is another color than the column.
    try expectEqual(0x00c800, x.pixel(.{ 30 + b.hold.?.at[0] + 2, 40 + b.hold.?.at[1] + 10 }));
    const place = try b.placeOf(.{ .column = 2, .index = 0 });
    try expect(x.pixel(.{ 30 + place.x + 1, 40 + place.y + 1 }) != panel);
    // The two that are left have moved up.
    const third = try x.at(0, 2);
    try expectEqual(panel, x.pixel(third));
    try expectEqual(0xffffff, x.pixel(.{ p[0] + 40, p[1] }));
    // Below in the same column.
    try x.move(second);
    try app.check();
    try expectEqual(0xffffff, x.pixel(.{ third[0] + 40, third[1] }));
    try expectEqual(0xffffff, x.pixel(.{ p[0] + 40, p[1] }));
    try press(&x.s, x.window, .escape, "");
    try x.push(second, false);

    // More lines make the cards higher, and it needs no more room for its text than that.
    b.name_lines = 1;
    b.has_notes = false;
    b.itemsChanged();
    try app.check();
    const low = (try b.placeOf(.{ .column = 0, .index = 0 })).h;
    b.name_lines = 3;
    b.has_notes = true;
    b.itemsChanged();
    try app.check();
    // Two more for the name, and the note.
    try expectEqual(low + 3 * (low - 2 * 5), (try b.placeOf(.{ .column = 0, .index = 0 })).h);

    // The hint has the name if some of it is not seen.
    flitz.Tooltip.delay = 0;
    defer flitz.Tooltip.delay = 1;
    const Hint = struct { lines: u8, name: []const u8, hint: []const u8 = "", seen: ?[]const u8 };
    for ([_]Hint{
        .{ .lines = 1, .name = "R&D @ home", .seen = null },
        .{ .lines = 2, .name = "Two lines are enough for this", .seen = null },
        .{ .lines = 1, .name = "Two lines are enough for this", .seen = "Two lines are enough for this" },
        .{ .lines = 3, .name = "Donaudampfschifffahrtsgesellschaft", .seen = "Donaudampfschifffahrtsgesellschaft" },
        .{ .lines = 1, .name = "Something for you to do @ home", .seen = "Something for you to do @@ home" },
        .{ .lines = 2, .name = "Short", .hint = "Its own", .seen = "Its own" },
        .{ .lines = 2, .name = "", .seen = null },
    }) |case| {
        b.name_lines = case.lines;
        x.l.long = case.name;
        x.l.hint = case.hint;
        b.itemsChanged();
        try app.check();
        try x.move(.{ 780, 590 });
        try x.move(try x.at(0, 0));
        if (case.seen) |text| try testing.expectEqualStrings(text, helpers.tipText().?) else try expectEqual(null, helpers.tipText());
    }
    // Very small ones.
    for ([_][2]i32{ .{ 5, 300 }, .{ 0, 0 }, .{ 300, 20 }, .{ 30, 30 } }) |size| {
        b.group.widget.resize(.init(30, 40, size[0], size[1]));
        try app.check();
    }
}

test "codes in names that are cut" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 200, "test");
    defer window.destroy();
    // What the code would make red, and the letter that it would underline.
    const Names = struct {
        fn value(_: *anyopaque, _: usize, _: usize) ?f64 {
            return null;
        }
        fn name(context: *anyopaque, _: usize) flitz.Widget.Error![]const u8 {
            return @as(*const []const u8, @ptrCast(@alignCast(context))).*;
        }
    };
    var name: []const u8 = "";
    const h: *flitz.HeatMap = try .create(&window.group, .init(0, 0, 400, 200), "");
    h.has_legend = false;
    try window.show();
    var widths: [2]i32 = undefined;
    for ([_][]const u8{ "R&D", "RD" }, &widths) |text, *width| {
        name = text;
        h.setSource(.{ .context = @ptrCast(&name), .vtable = &.{ .value = Names.value, .rowName = Names.name } }, 1, 1);
        try app.check();
        width.* = @intCast(helpers.firstInk(window, 0, 100, 80, 120).?);
        // All of it is there, so it begins at the left.
        try expect(width.* < 4);
    }
}
