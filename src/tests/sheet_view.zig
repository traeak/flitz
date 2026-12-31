// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A sheet of cells.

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
const shared = @import("shared.zig");
const countCall = shared.countCall;
const holdTo = helpers.holdTo;
const typeText = helpers.typeText;
const SheetView = flitz.SheetView;
const Place = SheetView.Place;

fn at(column: usize, row: usize) Place {
    return .{ .column = column, .row = row };
}

/// Cells with short texts, of which most are empty.
const Data = struct {
    cells: std.AutoHashMapUnmanaged(Place, []const u8) = .empty,
    /// Notes what the sheet has asked for.
    asked: usize = 0,
    begun: usize = 0,
    ended: usize = 0,
    range: SheetView.Range = .{},
    filled: SheetView.Source.Filled = .{ .columns = 4, .rows = 5 },

    fn from(context: *anyopaque) *Data {
        return @ptrCast(@alignCast(context));
    }
    fn cell(context: *anyopaque, p: Place) flitz.Widget.Error!SheetView.Cell {
        const d = from(context);
        d.asked += 1;
        if (std.meta.eql(p, at(3, 0))) return .{ .text = "fixed", .read_only = true };
        const text = d.cells.get(p) orelse return .{};
        if (std.mem.startsWith(u8, text, "=")) return .{ .text = "77", .edit_text = text };
        return .{ .text = text };
    }
    /// Does not take "no".
    fn edit(context: *anyopaque, p: Place, text: []const u8) flitz.Widget.Error!bool {
        const d = from(context);
        if (std.mem.eql(u8, text, "no")) return false;
        std.debug.assert(d.ended < d.begun and d.range.contains(p));
        try d.set(p, text);
        return true;
    }
    fn begin(context: *anyopaque, r: SheetView.Range) flitz.Widget.Error!void {
        const d = from(context);
        d.begun += 1;
        d.range = r;
    }
    fn end(context: *anyopaque, r: SheetView.Range) void {
        const d = from(context);
        std.debug.assert(std.meta.eql(r, d.range));
        d.ended += 1;
    }
    fn filledOf(context: *anyopaque) SheetView.Source.Filled {
        return from(context).filled;
    }
    fn set(d: *Data, p: Place, text: []const u8) !void {
        const copy = try testing.allocator.dupe(u8, text);
        const e = try d.cells.getOrPut(testing.allocator, p);
        if (e.found_existing) testing.allocator.free(e.value_ptr.*);
        e.value_ptr.* = copy;
    }
    fn deinit(d: *Data) void {
        var it = d.cells.valueIterator();
        while (it.next()) |text| testing.allocator.free(text.*);
        d.cells.deinit(testing.allocator);
    }
};

const Example = struct {
    s: Setup,
    d: Data,
    window: *flitz.Window,
    v: *SheetView,

    fn start(e: *Example) !void {
        try e.s.start();
        shared.calls = 0;
        e.d = .{};
        e.window = try .create(440, 260, "test");
        _ = try flitz.Button.create(&e.window.group, .init(0, 230, 60, 25), "First");
        e.v = try .create(&e.window.group, .init(0, 0, 440, 220), "");
        _ = try flitz.Button.create(&e.window.group, .init(100, 230, 60, 25), "Last");
        for ([_][3][]const u8{ .{ "name", "price", "count" }, .{ "pen", "1.5", "3" }, .{ "ink", "4", "=x" } }, 0..) |row, y| {
            for (row, 0..) |text, x| try e.d.set(at(x, y), text);
        }
        e.v.setSource(.{ .context = &e.d, .vtable = &.{ .cell = Data.cell, .edit = Data.edit, .begin = Data.begin, .end = Data.end, .filled = Data.filledOf } }, 16_384, 1_000_000);
        e.v.group.widget.setCallback(countCall, null);
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        try app.check();
        _ = e.v.group.widget.takeFocus();
        try app.check();
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        flitz.deinit();
        e.d.deinit();
    }
    fn middle(e: *Example, p: Place) [2]i32 {
        const r = e.v.placeOf(p);
        return .{ r.centerX(), r.centerY() };
    }
    fn click(e: *Example, x: i32, y: i32, modifiers: flitz.event.Modifiers) !void {
        for ([_]bool{ true, false }) |down| {
            try e.s.headless.post(e.window, .{ .button = .{ .at = .{ .x = x, .y = y, .modifiers = modifiers }, .button = .left, .down = down, .time_ms = 0 } });
            try app.check();
        }
        app.current.clicks = 0;
        app.current.is_click = false;
    }
    fn key(e: *Example, k: flitz.event.Key) !void {
        try press(&e.s, e.window, k, "");
    }
    fn with(e: *Example, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try hold(&e.s, e.window, k, modifiers);
    }
    fn expectText(e: *Example, p: Place, text: []const u8) !void {
        try testing.expectEqualStrings(text, e.d.cells.get(p) orelse "");
    }
    fn expectSelected(e: *Example, first: Place, last: Place) !void {
        try expectEqual(SheetView.Range{ .first = first, .last = last }, e.v.selected().?);
    }
    fn clipboard(e: *Example) []const u8 {
        return e.s.headless.clipboards.get(.clipboard).items;
    }
};

test "selecting cells in a sheet" {
    for ([_]bool{ false, true }) |rtl| {
        var e: Example = undefined;
        try e.start();
        defer e.stop();
        app.setRightToLeft(rtl);
        try app.check();
        const v = e.v;
        // Only what is in view is asked for, of a sheet with 16 billion cells.
        e.d.asked = 0;
        v.group.widget.redraw();
        try app.check();
        try expect(e.d.asked < 150);
        const b2 = e.middle(at(1, 1));
        try expect(if (rtl) b2[0] < e.middle(at(0, 1))[0] else e.middle(at(0, 1))[0] < b2[0]);
        try e.click(b2[0], b2[1], .{});
        try e.expectSelected(at(1, 1), at(1, 1));
        try expectEqual(at(1, 1), v.cellAt(b2[0], b2[1]).?);
        const d4 = e.middle(at(3, 3));
        try e.click(d4[0], d4[1], .{ .shift = true });
        try e.expectSelected(at(1, 1), at(3, 3));
        try expectEqual(at(1, 1), v.selection.current);
        try expectEqual(2, shared.calls);
        // Dragging, also back over where it began. The escape key ends it.
        try holdTo(&e.s, e.window, d4, b2);
        try e.expectSelected(at(1, 1), at(3, 3));
        try expectEqual(at(3, 3), v.selection.current);
        const a1 = e.middle(at(0, 0));
        try moveTo(&e.s, e.window, a1[0], a1[1]);
        try e.expectSelected(at(0, 0), at(3, 3));
        try e.key(.escape);
        try expectEqual(at(1, 1), v.selection.current);
        try mouse(&e.s, e.window, a1[0], a1[1], false);
        try e.expectSelected(at(1, 1), at(3, 3));
        // Whole columns and rows, and all.
        try e.click(b2[0], 5, .{});
        try e.expectSelected(at(1, 0), at(1, 999_999));
        try e.click(d4[0], 5, .{ .shift = true });
        try e.expectSelected(at(1, 0), at(3, 999_999));
        const beside = if (rtl) v.group.widget.rect.w - 8 else 8;
        try holdTo(&e.s, e.window, .{ beside, b2[1] }, .{ beside, d4[1] });
        try mouse(&e.s, e.window, beside, d4[1], false);
        try e.expectSelected(at(0, 1), at(16_383, 3));
        try e.click(beside, 5, .{});
        try e.expectSelected(at(0, 0), at(16_383, 999_999));
        try app.check();
        // Past the edge it scrolls on.
        const c3 = e.middle(at(2, 2));
        try holdTo(&e.s, e.window, c3, .{ c3[0], 240 });
        const until = app.now() + 5 * std.time.ns_per_s;
        while (v.selection.corner.row <= 20 and app.now() < until) try app.wait(0.02);
        try expect(20 < v.selection.corner.row and 0 < v.area.y);
        // Also while the mouse is never still.
        const row = v.selection.corner.row;
        const end = app.now() + 5 * std.time.ns_per_s;
        var step: i32 = 0;
        while (v.selection.corner.row <= row + 5 and app.now() < end) : (step += 1) {
            try moveTo(&e.s, e.window, c3[0] + @mod(step, 2), 240);
            try app.wait(0.01);
        }
        try expect(row + 5 < v.selection.corner.row);
        try mouse(&e.s, e.window, c3[0], 240, false);
        const reached = v.selection.corner.row;
        try app.wait(0.12);
        try expectEqual(reached, v.selection.corner.row);
    }
}

test "going through a sheet with the keyboard" {
    for ([_]bool{ false, true }) |rtl| {
        var e: Example = undefined;
        try e.start();
        defer e.stop();
        app.setRightToLeft(rtl);
        const v = e.v;
        const next: flitz.event.Key = if (rtl) .left else .right;
        const before: flitz.event.Key = if (rtl) .right else .left;
        try e.key(next);
        try e.key(.down);
        try e.expectSelected(at(1, 1), at(1, 1));
        try e.with(next, .{ .shift = true });
        try e.with(.down, .{ .shift = true });
        try e.expectSelected(at(1, 1), at(2, 2));
        // Tab and enter go around in it.
        for ([_]Place{ at(2, 1), at(1, 2), at(2, 2), at(1, 1) }) |p| {
            try e.key(.tab);
            try expectEqual(p, v.selection.current);
        }
        for ([_]Place{ at(1, 2), at(2, 1) }) |p| {
            try e.key(.enter);
            try expectEqual(p, v.selection.current);
        }
        try e.with(.enter, .{ .shift = true });
        try expectEqual(at(1, 2), v.selection.current);
        try e.expectSelected(at(1, 1), at(2, 2));
        try e.key(.escape);
        try e.expectSelected(at(1, 2), at(1, 2));
        // To the end of what is there, and then to that of the sheet.
        try e.with(next, .{ .ctrl = true });
        try expectEqual(at(3, 2), v.selection.current);
        try e.with(next, .{ .ctrl = true });
        try expectEqual(at(16_383, 2), v.selection.current);
        try expect(v.paneOf(at(16_383, 2)).contains(e.middle(at(16_383, 2))[0], e.middle(at(16_383, 2))[1]));
        // The last column has no next one, so tab leaves it.
        try e.key(.tab);
        try expect(!v.group.widget.isFocused());
        _ = v.group.widget.takeFocus();
        try e.with(before, .{ .ctrl = true });
        try expectEqual(at(3, 2), v.selection.current);
        try e.with(before, .{ .ctrl = true });
        try expectEqual(at(0, 2), v.selection.current);
        try e.with(.down, .{ .ctrl = true });
        try e.with(.down, .{ .ctrl = true });
        try expectEqual(at(0, 999_999), v.selection.current);
        try e.with(.up, .{ .ctrl = true });
        try expectEqual(at(0, 4), v.selection.current);
        try e.with(.home, .{ .ctrl = true });
        try expectEqual(at(0, 0), v.selection.current);
        try expect(v.area.y == 0 and v.paneOf(at(0, 0)).contains(e.middle(at(0, 0))[0], e.middle(at(0, 0))[1]));
        try e.with(.end, .{ .ctrl = true, .shift = true });
        try e.expectSelected(at(0, 0), at(3, 4));
        try e.key(.page_down);
        try expect(5 < v.selection.current.row);
        try e.key(.page_up);
        try expectEqual(at(0, 0), v.selection.current);
        try e.with(.char(' '), .{ .ctrl = true });
        try e.expectSelected(at(0, 0), at(0, 999_999));
        try e.with(.char('a'), .{ .ctrl = true });
        try e.expectSelected(at(0, 0), at(16_383, 999_999));
        // With shift it leaves at the first column.
        try e.key(.escape);
        try e.with(.tab, .{ .shift = true });
        try expect(!v.group.widget.isFocused());
        _ = v.group.widget.takeFocus();
        v.tab_moves = false;
        try e.key(.tab);
        try expect(!v.group.widget.isFocused());
    }
}

test "typing into a sheet" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    // It begins at once, and replaces what is there.
    try e.key(.down);
    try typeText(&e.s, e.window, "pencil");
    try expectEqual(at(0, 1), v.editing.?);
    try e.expectText(at(0, 1), "pen");
    try e.key(.tab);
    try e.expectText(at(0, 1), "pencil");
    try expectEqual(at(1, 1), v.selection.current);
    try expect(v.editing == null and v.group.widget.isFocused());
    try typeText(&e.s, e.window, "2");
    // Then all arrows go on, but not after F2.
    try e.key(.right);
    try e.expectText(at(1, 1), "2");
    try expectEqual(at(2, 1), v.selection.current);
    try typeText(&e.s, e.window, "12");
    try e.key(.f2);
    try e.key(.left);
    try typeText(&e.s, e.window, "0");
    try e.key(.enter);
    try e.expectText(at(2, 1), "102");
    try expectEqual(at(2, 2), v.selection.current);
    // The formula, and not what it is shown as. Nothing changed, so the source is not asked.
    const begun = e.d.begun;
    try e.key(.f2);
    try testing.expectEqualStrings("=x", v.editor.?.text());
    try e.key(.left);
    try expect(v.editing != null);
    try e.key(.down);
    try expectEqual(begun, e.d.begun);
    try expectEqual(at(2, 3), v.selection.current);
    // Escape forgets it.
    try typeText(&e.s, e.window, "lost");
    try e.key(.escape);
    try expect(v.editing == null);
    try e.expectText(at(2, 3), "");
    // What the source does not take stays open, but is lost after a click elsewhere.
    try typeText(&e.s, e.window, "no");
    try e.key(.enter);
    try expectEqual(at(2, 3), v.editing.?);
    const a1 = e.middle(at(0, 0));
    try e.click(a1[0], a1[1], .{});
    try expect(v.editing == null);
    try e.expectText(at(2, 3), "");
    try expectEqual(e.d.begun, e.d.ended);
    // The click keeps what can be used.
    try typeText(&e.s, e.window, "N");
    const b3 = e.middle(at(1, 2));
    try e.click(b3[0], b3[1], .{});
    try e.expectText(at(0, 0), "N");
    try expectEqual(at(1, 2), v.selection.current);
    // One that is read only.
    v.select(at(3, 0), at(3, 0));
    try typeText(&e.s, e.window, "x");
    try expect(v.editing == null);
    try expect(!try v.startEdit(at(3, 0)));
    // A double click, and not one on two cells.
    for ([_][2]i32{ a1, b3, b3 }) |p| {
        try expect(v.editing == null);
        try mouse(&e.s, e.window, p[0], p[1], true);
        try mouse(&e.s, e.window, p[0], p[1], false);
    }
    try expectEqual(at(1, 2), v.editing.?);
    try testing.expectEqualStrings("4", v.editor.?.text());
    try e.key(.escape);
    // Not one on two cells either if they are near each other.
    const border = v.placeOf(at(1, 2)).y;
    for ([_]i32{ border + 1, border - 1 }) |y| {
        try mouse(&e.s, e.window, b3[0], y, true);
        try mouse(&e.s, e.window, b3[0], y, false);
    }
    try expect(v.editing == null and v.selection.current.row == 1);
    try expect(try v.startEdit(at(1, 2)));
    // The cell may go away.
    v.setSize(1, 1);
    try app.check();
    try expect(v.editing == null);
    try expectEqual(at(0, 0), v.selection.current);
}

test "text that is composed in a sheet" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    try e.s.headless.post(e.window, .{ .composing = .{ .text = "ni", .caret = 2, .chosen = .{ 0, 0 } } });
    try app.check();
    try expect(app.composedIn(&e.v.group.widget) != null);
    try e.s.headless.post(e.window, .{ .composing = .{ .text = "", .caret = 0, .chosen = .{ 0, 0 } } });
    try e.s.headless.post(e.window, .{ .text = "你" });
    try app.check();
    try testing.expectEqualStrings("你", e.v.editor.?.text());
    try e.key(.enter);
    try e.expectText(at(0, 0), "你");
    // Not where nothing can be typed.
    e.v.select(at(3, 0), at(3, 0));
    try e.s.headless.post(e.window, .{ .composing = .{ .text = "ni", .caret = 2, .chosen = .{ 0, 0 } } });
    try app.check();
    try expect(app.composedIn(&e.v.group.widget) == null);
}

test "copying and pasting blocks of a sheet" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    v.select(at(0, 0), at(2, 1));
    try e.with(.char('c'), .{ .ctrl = true });
    try testing.expectEqualStrings("name\tprice\tcount\npen\t1.5\t3\n", e.clipboard());
    // Whole columns end where nothing is any more.
    v.select(at(1, 0), at(1, 999_999));
    e.d.asked = 0;
    try e.with(.char('c'), .{ .ctrl = true });
    try testing.expectEqualStrings("price\n1.5\n4\n\n\n", e.clipboard());
    try expect(e.d.asked < 200);
    // One is only its text, and what is shown of a formula.
    v.select(at(2, 2), at(2, 2));
    try e.with(.char('c'), .{ .ctrl = true });
    try testing.expectEqualStrings("77", e.clipboard());
    // It fills a larger block, as one change.
    v.select(at(0, 3), at(1, 4));
    shared.calls = 0;
    const begun = e.d.begun;
    try e.with(.char('v'), .{ .ctrl = true });
    for ([_]Place{ at(0, 3), at(1, 3), at(0, 4), at(1, 4) }) |p| try e.expectText(p, "77");
    try expect(e.d.begun == begun + 1 and e.d.ended == begun + 1);
    try expectEqual(0, shared.calls);
    // What is hard to copy comes back as it was.
    try e.d.set(at(0, 3), "two\nlines");
    try e.d.set(at(1, 3), "\"a\"\tb");
    v.select(at(0, 3), at(1, 4));
    try e.with(.char('x'), .{ .ctrl = true });
    try e.expectText(at(0, 3), "");
    try e.expectText(at(1, 4), "");
    v.select(at(5, 7), at(5, 7));
    shared.calls = 0;
    try e.with(.char('v'), .{ .ctrl = true });
    try expectEqual(1, shared.calls);
    try e.expectSelected(at(5, 7), at(6, 8));
    try e.expectText(at(5, 7), "two\nlines");
    try e.expectText(at(6, 7), "\"a\"\tb");
    try e.expectText(at(6, 8), "77");
    // Not over the edge, not into what is read only, and not where a line is shorter.
    v.select(at(2, 0), at(2, 0));
    try expectEqual(1, try v.insertText("x\ty\r\nz\r\n"));
    try e.expectText(at(2, 0), "x");
    try e.expectText(at(2, 1), "z");
    try e.expectText(at(3, 1), "");
    v.select(at(16_383, 999_999), at(16_383, 999_999));
    try expectEqual(0, try v.insertText("1\t2\n3\t4\n"));
    try e.expectSelected(at(16_383, 999_999), at(16_383, 999_999));
    try expectEqual(1, try v.insertText("no"));
    // Only what is not empty is deleted, and not what is read only.
    v.select(at(0, 0), at(3, 999_999));
    e.d.asked = 0;
    try e.key(.delete);
    try expect(e.d.asked < 200);
    try expectEqual(SheetView.Range{ .first = at(0, 0), .last = at(3, 4) }, e.d.range);
    for (0..3) |x| for (0..5) |y| try e.expectText(at(x, y), "");
    try e.expectText(at(5, 7), "two\nlines");
    // Several lines are edited with all of them.
    try expect(try v.startEdit(at(5, 7)));
    try e.key(.down);
    try expect(v.editing != null);
    try e.key(.escape);
    // Without "edit" there is only copying.
    v.setSource(.{ .context = &e.d, .vtable = &.{ .cell = Data.cell } }, 10, 10);
    v.select(at(5, 7), at(5, 7));
    try e.with(.char('x'), .{ .ctrl = true });
    try e.with(.char('v'), .{ .ctrl = true });
    try e.key(.delete);
    try typeText(&e.s, e.window, "q");
    try e.expectText(at(5, 7), "two\nlines");
}

test "columns of a sheet get wider, and stay in view" {
    for ([_]bool{ false, true }) |rtl| {
        var e: Example = undefined;
        try e.start();
        defer e.stop();
        app.setRightToLeft(rtl);
        try app.check();
        const v = e.v;
        const usual = v.columnWidth(1);
        const sign: i32 = if (rtl) -1 else 1;
        const r = v.placeOf(at(1, 0));
        const edge = if (rtl) r.x else r.right() - 1;
        try moveTo(&e.s, e.window, edge, 5);
        try expect(e.s.headless.cursor.eql(.we));
        try holdTo(&e.s, e.window, .{ edge, 5 }, .{ edge + 30 * sign, 5 });
        try expectEqual(usual + 30, v.columnWidth(1));
        try e.key(.escape);
        try expectEqual(usual, v.columnWidth(1));
        try mouse(&e.s, e.window, edge, 5, false);
        // Only the program changes how large the sheet wants to be.
        const size = try v.group.widget.measure();
        try holdTo(&e.s, e.window, .{ edge, 5 }, .{ edge - 200 * sign, 5 });
        try expectEqual(size, try v.group.widget.measure());
        try mouse(&e.s, e.window, edge, 5, false);
        try expect(v.columnWidth(1) < 10);
        try expectEqual(0, shared.calls);
        try v.setColumnWidth(1, usual + 50);
        try expectEqual(size.w + 50, (try v.group.widget.measure()).w);
        try v.setColumnWidth(1, 90);
        try v.setColumnWidth(4, 20);
        try v.setColumnWidth(0, 40);
        try app.check();
        for ([_]i32{ 0, 40, 130, 130 + usual, 130 + 2 * usual, 150 + 2 * usual }, 0..) |x, i| {
            const start = v.placeOf(at(0, 0));
            const cell = v.placeOf(at(i, 0));
            try expectEqual(x, if (rtl) start.right() - cell.right() else cell.x - start.x);
            for ([_]i32{ cell.x, cell.right() - 1 }) |there| {
                // The last one is only seen in part.
                if (i < 5) try expectEqual(at(i, 0), v.cellAt(there, cell.y).?);
            }
        }
        // With larger text they are, too.
        try v.group.widget.setStyle(.label_size, 24);
        v.group.widget.relayout();
        try app.check();
        try expectEqual(180, v.columnWidth(1));
        try v.group.widget.setStyle(.label_size, 12);
        // A double click makes it as wide as what is in it.
        try e.d.set(at(0, 1), "a text that is longer than the others");
        v.group.widget.relayout();
        try app.check();
        const first = v.placeOf(at(0, 0));
        const end = if (rtl) first.x else first.right() - 1;
        for ([_]bool{ true, false, true, false }) |down| try mouse(&e.s, e.window, end, 5, down);
        try expect(150 < v.columnWidth(0) and v.columnWidth(0) < 300);
        try v.setColumnWidth(0, null);
        try expectEqual(usual, v.columnWidth(0));

        // Some stay.
        v.frozen = at(1, 2);
        v.group.widget.relayout();
        try app.check();
        const a1 = v.placeOf(at(0, 0));
        const a9 = v.placeOf(at(0, 9));
        try e.with(.down, .{ .ctrl = true });
        try e.with(.down, .{ .ctrl = true });
        try app.check();
        try expectEqual(at(0, 999_999), v.selection.current);
        try expectEqual(a1, v.placeOf(at(0, 0)));
        try expect(v.placeOf(at(0, 9)).y < a9.y);
        try expectEqual(at(0, 1), v.cellAt(e.middle(at(0, 1))[0], e.middle(at(0, 1))[1]).?);
        const last = e.middle(at(0, 999_999));
        try expectEqual(at(0, 999_999), v.cellAt(last[0], last[1]).?);
        // It need not scroll for these.
        const y = v.area.y;
        try v.reveal(at(0, 1));
        try expectEqual(y, v.area.y);
        // The keys that go to the start scroll, too.
        try e.with(.home, .{ .ctrl = true });
        try app.check();
        try expect(v.area.y == 0 and v.placeOf(at(0, 9)).y == a9.y);
        try e.with(if (rtl) .left else .right, .{ .ctrl = true });
        try e.with(if (rtl) .left else .right, .{ .ctrl = true });
        try app.check();
        const far = v.area.x;
        try e.key(.home);
        try app.check();
        try expect(1000 < @abs(far - v.area.x));
        try expect(v.paneOf(at(1, 0)).contains(e.middle(at(1, 0))[0], v.paneOf(at(1, 0)).y));
        // More than there is room for.
        v.frozen = at(50, 50);
        v.group.widget.relayout();
        try app.check();
        try expect(v.fixed.column < 5 and v.fixed.row < 12 and 0 < v.area.view.w and 0 < v.area.view.h);
    }
}

fn destroyIt(w: *flitz.Widget, _: ?*anyopaque) void {
    w.destroy();
}

test "a sheet without cells, and one that goes away" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    try typeText(&e.s, e.window, "abc");
    v.setSource(null, 5, 5);
    try app.check();
    try expect(v.editing == null and v.selected() == null);
    for ([_]flitz.event.Key{ .down, .f2, .delete, .page_down, .tab }) |k| {
        _ = v.group.widget.takeFocus();
        try e.key(k);
    }
    try e.click(100, 100, .{});
    try e.click(100, 5, .{});
    try e.click(5, 5, .{});
    try expectEqual(0, try v.insertText("x"));
    v.setSource(.{ .context = &e.d, .vtable = &.{ .cell = Data.cell, .edit = Data.edit, .begin = Data.begin, .end = Data.end } }, 2, 2);
    v.group.widget.resize(.init(0, 0, 9, 7));
    try app.check();
    v.group.widget.resize(.init(0, 0, 440, 220));
    try app.check();
    // Beside the last cell there is nothing.
    shared.calls = 0;
    try e.click(400, 150, .{});
    try expectEqual(0, shared.calls);
    try expect(v.cellAt(400, 150) == null);
    v.has_heads = false;
    v.group.widget.relayout();
    try app.check();
    try expectEqual(at(0, 0), v.cellAt(3, 3).?);
    // The callback destroys it.
    for (0..5) |n| {
        const other: *SheetView = try .create(&e.window.group, .init(0, 0, 440, 220), "");
        other.setSource(v.source, 5, 5);
        other.group.widget.setCallback(destroyIt, null);
        try app.check();
        const count = e.window.group.children.items.len;
        _ = other.group.widget.takeFocus();
        const b2 = other.placeOf(at(1, 1));
        switch (n) {
            0 => try e.key(.down),
            1 => try e.click(b2.centerX(), b2.centerY(), .{}),
            2 => {
                try typeText(&e.s, e.window, "x");
                try e.key(.tab);
            },
            3 => {
                try app.copy("1\t2", .clipboard);
                try e.with(.char('v'), .{ .ctrl = true });
            },
            else => try e.with(.char('a'), .{ .ctrl = true }),
        }
        try app.check();
        try expectEqual(count - 1, e.window.group.children.items.len);
    }
}
