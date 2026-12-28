// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Tables.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const firstInk = helpers.firstInk;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const EditTable = shared.EditTable;
const Orders = shared.Orders;
const Lines = shared.Lines;
const rowWidget = shared.rowWidget;
const setRows = shared.setRows;
const layout = flitz.layout;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;

/// Cells are "row,column". Remembers which were asked for.
const TestTable = struct {
    count: usize,
    heights: ?[]const i32 = null,
    asked: usize = 0,
    last_row: usize = 0,
    last_column: usize = 0,
    text: [40]u8 = undefined,
    special: ?[2]usize = null,

    fn from(context: *anyopaque) *TestTable {
        return @ptrCast(@alignCast(context));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).count;
    }
    fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const m = from(context);
        m.asked += 1;
        m.last_row = @max(m.last_row, row);
        m.last_column = @max(m.last_column, column);
        const text = std.fmt.bufPrint(&m.text, "{d},{d}", .{ row, column }) catch unreachable;
        if (m.special) |s| if (s[0] == row and s[1] == column) return .{ .text = "a\tb\n@c", .color = .rgb(1, 2, 3) };
        return .{ .text = text };
    }
    fn height(context: *anyopaque, row: usize) i32 {
        return from(context).heights.?[row];
    }
    fn source(m: *TestTable) flitz.Table.Source {
        const even: *const flitz.Table.Source.VTable = &.{ .rows = rows, .cell = cell };
        const uneven: *const flitz.Table.Source.VTable = &.{ .rows = rows, .cell = cell, .height = height };
        return .{ .context = m, .vtable = if (m.heights == null) even else uneven };
    }
};

fn rowsSelected(t: *const flitz.Table, buffer: []usize) []usize {
    var n: usize = 0;
    var it = t.nextSelected(0);
    while (it) |row| : (it = t.nextSelected(row + 1)) {
        buffer[n] = row;
        n += 1;
    }
    return buffer[0..n];
}

test "a table only asks for the cells that are seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 1_000_000 };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    t.row_height = 20;
    var columns: [100]flitz.Table.Column = @splat(.{ .width = 100 });
    try t.setColumns(&columns);
    try t.setSource(model.source());
    _ = try t.group.widget.measure();
    try expectEqual(0, model.asked);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Once for each cell.
    const most = 10 * 3;
    model.asked = 0;
    t.group.widget.redraw();
    try app.check();
    try expectEqual(most, model.asked);
    try expect(model.last_row < 10 and model.last_column < 3);
    // Anywhere in it.
    model.asked = 0;
    t.reveal(500_000);
    try app.check();
    try expect(model.asked <= most and 500_000 <= model.last_row and model.last_row < 500_010);
    t.area.scrollBy(1000, 0);
    try app.check();
    try expect(10 <= model.last_column and model.last_column < 14);
    // The keys, too.
    model.asked = 0;
    try hold(&s, window, .end, .{});
    try expectEqual(999_999, t.current.?);
    try hold(&s, window, .up, .{});
    try expectEqual(999_998, t.current.?);
    try expect(model.asked <= 2 * most);
    // More than there are pixels for does no harm.
    model.count = 60_000_000;
    try t.rowsChanged();
    try app.check();
    try expectEqual(999_998, t.current.?);
    try expect(1 << 29 < t.full_height and t.full_height <= 1 << 30);
    try hold(&s, window, .end, .{});
    try expectEqual(t.shown - 1, t.current.?);
    try expect(t.shown < 60_000_000);
    t.reveal(59_999_999);
    try app.check();
}

test "colors in a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 5, .special = .{ 1, 1 } };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    t.row_height = 20;
    t.stripe_color = .rgb(9, 9, 9);
    try t.setColumns(&.{ .{ .width = 100 }, .{ .width = 100, .color = .rgb(7, 7, 7) } });
    try t.setSource(model.source());
    _ = t.selectOnly(3);
    try window.show();
    try app.check();
    const v = t.area.view;
    // At the upper left corner of a cell there is no text.
    const Look = struct { row: i32, x: i32, color: flitz.Color };
    for ([_]Look{
        .{ .row = 0, .x = 1, .color = .white },
        .{ .row = 1, .x = 1, .color = .rgb(9, 9, 9) },
        .{ .row = 0, .x = 101, .color = .rgb(7, 7, 7) },
        // The cell goes before the column, and the selection before all.
        .{ .row = 1, .x = 101, .color = .rgb(1, 2, 3) },
        .{ .row = 3, .x = 1, .color = .windows_blue },
        .{ .row = 3, .x = 101, .color = .windows_blue },
        // Right of the columns and below the rows.
        .{ .row = 1, .x = 201, .color = .rgb(9, 9, 9) },
        .{ .row = 5, .x = 101, .color = .white },
    }) |look| {
        const pixel = window.surface.at(@intCast(v.x + look.x), @intCast(v.y + 20 * look.row + 1));
        try expectEqual(look.color.pixel(), pixel & 0xffffff);
    }
    t.setColumnColors(1, .rgb(5, 5, 5), null);
    try app.check();
    try expectEqual(0x050505, window.surface.at(@intCast(v.x + 101), @intCast(v.y + 1)) & 0xffffff);
}

test "selecting and copying rows of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 100, .special = .{ 4, 0 } };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    t.row_height = 20;
    t.multiple = true;
    try t.setColumns(&.{ .{ .width = 100 }, .{ .width = 100 } });
    try t.setSource(model.source());
    t.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.area.view.x + 110;
    const y = t.area.view.y + 10;
    var buffer: [100]usize = undefined;

    shared.calls = 0;
    try single(&s, window, x, y + 40, .{});
    try expectEqual(1, shared.calls);
    try expectEqual(.selected, t.reason);
    try expectEqual(1, t.chosen_column);
    try single(&s, window, x, y + 80, .{ .shift = true });
    try expectEqualSlices(usize, &.{ 2, 3, 4 }, rowsSelected(t, &buffer));
    try single(&s, window, x, y + 60, ctrl);
    try expectEqualSlices(usize, &.{ 2, 4 }, rowsSelected(t, &buffer));
    // Tabs and lines within a cell would make more cells of it.
    const text = try t.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try testing.expectEqualStrings("2,0\t2,1\na b @c\t4,1\n", text);
    try hold(&s, window, .char('c'), ctrl);
    try testing.expectEqualStrings(text, s.headless.clipboards.get(.clipboard).items);

    // Rows come and go, and the same ones stay selected.
    model.count = 103;
    try t.rowsInserted(3, 3);
    try expectEqualSlices(usize, &.{ 2, 7 }, rowsSelected(t, &buffer));
    try expectEqual(6, t.current.?);
    model.count = 101;
    try t.rowsRemoved(0, 2);
    try expectEqualSlices(usize, &.{ 0, 5 }, rowsSelected(t, &buffer));
    model.count = 98;
    try t.rowsRemoved(3, 3);
    try expectEqualSlices(usize, &.{0}, rowsSelected(t, &buffer));
    try expectEqual(3, t.current.?);
    model.count = 1;
    try t.rowsChanged();
    try expectEqual(null, t.current);

    model.count = 100;
    try t.rowsChanged();
    _ = t.selectOnly(null);
    shared.calls = 0;
    try hold(&s, window, .char('a'), ctrl);
    try expectEqual(100, rowsSelected(t, &buffer).len);
    try expectEqual(1, shared.calls);
    try hold(&s, window, .char('a'), .{ .ctrl = true, .shift = true });
    try expectEqual(0, rowsSelected(t, &buffer).len);
    try hold(&s, window, .home, .{});
    try hold(&s, window, .down, .{ .shift = true });
    try hold(&s, window, .down, ctrl);
    try expectEqualSlices(usize, &.{ 0, 1 }, rowsSelected(t, &buffer));
    try hold(&s, window, .char(' '), .{});
    try expectEqualSlices(usize, &.{ 0, 1, 2 }, rowsSelected(t, &buffer));
    try hold(&s, window, .page_down, .{});
    try expect(8 < t.current.? and 0 < t.area.y);

    // A double click, after which the table may be gone.
    try app.check();
    t.multiple = false;
    _ = t.selectOnly(null);
    t.area.scrollTo(0, 0);
    try app.check();
    t.group.widget.when = .{ .not_changed = true };
    t.group.widget.setCallback(destroyIt, null);
    try s.headless.click(window, x, y);
    try app.check();
    try s.headless.click(window, x, y);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
}

test "rows of a table with different heights" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 120, "test");
    defer window.destroy();
    var heights: [50]i32 = undefined;
    for (&heights, 0..) |*h, i| h.* = if (i % 5 == 1 or i == 0) 0 else 10 + @as(i32, @intCast(i));
    var model: TestTable = .{ .count = heights.len, .heights = &heights };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 120), "");
    t.multiple = true;
    try t.setColumns(&.{.{ .width = 100 }});
    try t.setSource(model.source());
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var sum: i32 = 0;
    for (heights) |h| sum += h;
    try expectEqual(sum, t.full_height);
    // Hidden ones are skipped by the keys and the mouse, and cannot be selected with others.
    try single(&s, window, t.area.view.x + 5, t.area.view.y + 2, .{});
    try expectEqual(2, t.current.?);
    for (0..3) |_| try hold(&s, window, .down, .{});
    try expectEqual(5, t.current.?);
    try hold(&s, window, .down, .{ .shift = true });
    var buffer: [50]usize = undefined;
    try expectEqualSlices(usize, &.{ 5, 7 }, rowsSelected(t, &buffer));
    // A row far away is completely seen after this, and nothing below it.
    t.reveal(40);
    try app.check();
    var y: i32 = 0;
    for (heights[0..41]) |h| y += h;
    try expectEqual(y, t.area.y + t.area.view.h);
    try hold(&s, window, .end, .{});
    try expectEqual(49, t.current.?);
    try hold(&s, window, .page_up, .{});
    try expect(t.current.? < 49 and 0 < heights[t.current.?]);
}

test "sorting and resizing the columns of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 100 };
    const t: *flitz.Table = try .create(&window.group, .{}, "");
    try t.setColumns(&.{ .{ .label = "One", .width = 100 }, .{ .label = "Two", .width = 60 } });
    try t.setSource(model.source());
    t.sorts = true;
    t.group.widget.setCallback(countCall, null);
    const size = try t.group.widget.measure();
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(t)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // It has exactly the room that it wants.
    try expect(!t.area.horizontal_bar.slider.widget.visible());
    try expectEqual(16 * 10, t.area.view.h);
    const x = t.area.view.x;
    const y = t.heads.strip.y + 5;
    shared.calls = 0;
    try single(&s, window, x + 120, y, .{});
    try expectEqual(.column, t.reason);
    try expectEqual(flitz.Table.Sorted{ .column = 1 }, t.sorted.?);
    try single(&s, window, x + 120, y, .{});
    try expectEqual(flitz.Table.Sorted{ .column = 1, .descending = true }, t.sorted.?);
    try single(&s, window, x + 20, y, .{});
    try expectEqual(flitz.Table.Sorted{ .column = 0 }, t.sorted.?);
    try expectEqual(3, shared.calls);
    try expectEqual(null, t.current);
    // Dragging the edge.
    try mouse(&s, window, x + 100, y, true);
    try moveTo(&s, window, x + 80, y);
    try mouse(&s, window, x + 80, y, false);
    try expectEqual(80, t.columnWidth(0));
    try expectEqual(3, shared.calls);
    try expectEqual(size, try t.group.widget.measure());
}

test "rows of a table come and go at random" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const gpa = testing.allocator;
    // What is selected, by row.
    var wanted: std.ArrayList(bool) = .empty;
    defer wanted.deinit(gpa);
    var model: TestTable = .{ .count = 0 };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 200, 100), "");
    t.multiple = true;
    try t.setColumns(&.{.{ .width = 50 }});
    try t.setSource(model.source());
    try window.show();
    var prng: std.Random.DefaultPrng = .init(4);
    const random = prng.random();
    for (0..2000) |_| {
        const at = random.uintAtMost(usize, wanted.items.len);
        switch (random.uintLessThan(u8, 4)) {
            0 => {
                const n = random.uintLessThan(usize, 90);
                for (0..n) |_| try wanted.insert(gpa, at, false);
                model.count = wanted.items.len;
                try t.rowsInserted(at, n);
            },
            1 => {
                const n = random.uintAtMost(usize, @min(80, wanted.items.len - at));
                for (0..n) |_| _ = wanted.orderedRemove(at);
                model.count = wanted.items.len;
                try t.rowsRemoved(at, n);
            },
            2 => if (at < wanted.items.len) {
                wanted.items[at] = !wanted.items[at];
                try expect(t.setSelected(at, wanted.items[at]));
                t.setCurrent(at);
            },
            else => try app.check(),
        }
        try expectEqual(wanted.items.len, t.count);
        for (wanted.items, 0..) |on, row| try expectEqual(on, t.isSelected(row));
        var it = t.nextSelected(0);
        for (wanted.items, 0..) |on, row| if (on) {
            try expectEqual(row, it.?);
            it = t.nextSelected(row + 1);
        };
        try expectEqual(null, it);
        if (t.current) |row| try expect(row < t.count);
    }
}

test "text that is too wide for its column in a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const Model = struct {
        fn rows(_: *anyopaque) usize {
            return 5;
        }
        fn cell(_: *anyopaque, row: usize, _: usize) error{OutOfMemory}!flitz.Table.Cell {
            return .{
                .text = switch (row) {
                    0 => "1000000",
                    1 => "1000000000000",
                    2 => "\u{5d0}\u{5d1}\u{5d2}\u{5d3}\u{5d4}\u{5d5}\u{5d6}\u{5d7}\u{5d8}\u{5d9}\u{5da}\u{5db}\u{5dc}",
                    // These are only text here.
                    3 => "@B1;&",
                    else => "",
                },
            };
        }
    };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 100), "");
    t.row_height = 20;
    try t.setColumns(&.{.{ .width = 60, .alignment = .right }});
    try t.setSource(.{ .context = t, .vtable = &.{ .rows = Model.rows, .cell = Model.cell } });
    try window.show();
    try app.check();
    const x: u32 = @intCast(t.area.view.x);
    const y: u32 = @intCast(t.area.view.y);
    // The one that fits is at the right. The other one starts at the left, with the 1.
    try expect(x + 8 < firstInk(window, x, x + 60, y, y + 19).?);
    const start = firstInk(window, x, x + 60, y + 20, y + 39).?;
    try expect(x + 3 <= start and start < x + 8);
    // Only dots at the end, which are low.
    try expectEqual(null, firstInk(window, x + 48, x + 60, y + 20, y + 30));
    try expect(firstInk(window, x + 48, x + 60, y + 30, y + 39) != null);
    // Hebrew has the dots at the left.
    try expectEqual(null, firstInk(window, x, x + 12, y + 40, y + 50));
    try expect(firstInk(window, x, x + 12, y + 50, y + 59) != null);
    // As wide as in the text field, which has no codes either.
    const literal: i32 = @intFromFloat(try app.fonts.width(.helvetica, 12, "@B1;&"));
    const at: i32 = @intCast(firstInk(window, x, x + 60, y + 60, y + 79).?);
    try expect(@abs(@as(i32, @intCast(x)) + 57 - literal - at) <= 2);
    try expectEqual(null, firstInk(window, x, x + 60, y + 81, y + 90));
    // Without room for anything.
    try t.setColumns(&.{.{ .width = 0, .alignment = .right }});
    try app.check();
}

test "editing the cells of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var m: EditTable = .{};
    defer m.list.deinit(gpa);
    for (0..100) |i| {
        var r: EditTable.Row = .{ .number = @intCast(2 * i), .is_fixed = i == 3 };
        _ = std.fmt.bufPrint(&r.name, "row{d}", .{i}) catch unreachable;
        try m.list.append(gpa, r);
    }
    const window: *flitz.Window = try .create(320, 240, "test");
    defer window.destroy();
    const t: *flitz.Table = try .create(&window.group, .init(10, 10, 300, 180), "");
    const other: *flitz.Input = try .create(&window.group, .init(100, 200, 100, 25), "");
    m.table = t;
    t.row_height = 20;
    try t.setColumns(&.{
        .{ .label = "Name", .width = 90, .editable = true },
        .{ .label = "Fixed", .width = 60 },
        .{ .label = "Number", .width = 90, .editable = true, .accepts = .integer },
    });
    try t.setSource(.{ .context = &m, .vtable = &.{ .rows = EditTable.rows, .cell = EditTable.cell, .edit = EditTable.edit } });
    t.group.widget.setCallback(EditTable.callback, &m);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.group.widget.rect.x + t.area.view.x + 20;
    const y = t.group.widget.rect.y + t.area.view.y + 10;
    const Do = struct {
        fn twice(setup: *Setup, w: *flitz.Window, at_x: i32, at_y: i32) !void {
            for (0..2) |_| {
                try setup.headless.click(w, at_x, at_y);
                try app.check();
            }
        }
        /// Over all that is there, as it is selected at first.
        fn typed(setup: *Setup, w: *flitz.Window, text: []const u8) !void {
            for (0..text.len) |i| try setup.headless.post(w, .{ .key = .{ .key = .char(text[i]), .down = true, .text = text[i .. i + 1] } });
            try app.check();
        }
    };

    // A double click opens the field where the cell is, and enter keeps the text.
    try Do.twice(&s, window, x, y + 20);
    try expectEqual(flitz.Table.Place{ .row = 1, .column = 0 }, t.editing.?);
    const field = &t.editor.?.widget;
    try expect(app.focus() == field);
    try expect(field.rect.eql(.init(t.area.view.x, t.area.view.y + 20, 90, 20)));
    try expectText("row1", t.editor.?.text());
    try Do.typed(&s, window, "new");
    // Drawing only the field looks like drawing all.
    const alone = try gpa.dupe(u32, window.surface.pixels);
    defer gpa.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    try expectEqual(0, m.edits);
    try press(&s, window, .enter, "");
    try expectEqual(1, m.edits);
    try expectText("new", m.name(1));
    try expect(t.editing == null and !field.visible() and app.focus() == &t.group.widget);

    // Escape does not, nor does it close the window. Nothing is told if nothing has changed.
    try press(&s, window, .f2, "");
    try expectEqual(1, t.editing.?.row);
    try Do.typed(&s, window, "zzz");
    try press(&s, window, .escape, "");
    try expect(t.editing == null and window.handle != null);
    try expect(try t.startEdit(1, 0));
    try press(&s, window, .enter, "");
    try expectEqual(1, m.edits);
    try expectText("new", m.name(1));

    // Those that cannot be edited are activated instead.
    shared.calls = 0;
    try Do.twice(&s, window, x + 90, y + 40);
    try expect(t.editing == null and t.reason == .activated);
    try Do.twice(&s, window, x, y + 60);
    try expect(t.editing == null);
    try expect(!try t.startEdit(3, 0) and !try t.startEdit(0, 1) and !try t.startEdit(0, 7) and !try t.startEdit(1000, 0));

    // Tab goes on to the next cell that can be edited, and shift with it back.
    try expect(try t.startEdit(2, 0));
    try Do.typed(&s, window, "two");
    try press(&s, window, .tab, "");
    try expectText("two", m.name(2));
    try expectEqual(flitz.Table.Place{ .row = 2, .column = 2 }, t.editing.?);
    // Without what is only there to be read.
    try expectText("4", t.editor.?.text());
    try press(&s, window, .tab, "");
    // Row 3 has a fixed name.
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 2 }, t.editing.?);
    try expectEqual(3, t.current.?);
    try hold(&s, window, .tab, .{ .shift = true });
    try expectEqual(flitz.Table.Place{ .row = 2, .column = 2 }, t.editing.?);
    try press(&s, window, .down, "");
    try press(&s, window, .down, "");
    try expectEqual(flitz.Table.Place{ .row = 4, .column = 2 }, t.editing.?);

    // Only numbers can be typed, and the program may refuse one.
    const before = m.edits;
    try Do.typed(&s, window, "7x");
    try expectText("7", t.editor.?.text());
    for ([_]flitz.event.Key{ .enter, .tab, .down }) |key| {
        try press(&s, window, key, "");
        try expectEqual(4, t.editing.?.row);
        try expect(app.focus() == field);
    }
    try expectEqual(before + 3, m.edits);
    try Do.typed(&s, window, "70");
    // Another widget gets the focus, so this is done.
    try s.headless.click(window, other.widget.rect.x + 20, other.widget.rect.y + 10);
    try app.check();
    try expect(t.editing == null and app.focus() == &other.widget);
    try expectEqual(70, m.list.items[4].number);

    // While the window does not have the keyboard it waits.
    try expect(try t.startEdit(5, 0));
    try app.check();
    try Do.typed(&s, window, "wait");
    try s.headless.post(window, .focus_out);
    try app.check();
    try expect(t.editing != null and app.focus() == null);
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(app.focus() == field);
    try expectText("wait", t.editor.?.text());

    // It stays with its row, and scrolls with it.
    var added: EditTable.Row = .{ .number = 0 };
    added.name[0] = '+';
    try m.list.insertSlice(gpa, 2, &.{ added, added });
    try t.rowsInserted(2, 2);
    try app.check();
    try expectEqual(7, t.editing.?.row);
    try expectEqual(t.area.view.y + 7 * 20 - t.area.y, field.rect.y);
    _ = m.list.orderedRemove(0);
    try t.rowsRemoved(0, 1);
    try expectEqual(6, t.editing.?.row);
    try app.check();
    const old = field.rect;
    try wheel(&s, window, x, y, 10);
    try app.check();
    try expect(field.rect.bottom() < 0);
    // A click where it was selects what is there now, and keeps the text in its own row.
    try s.headless.click(window, 10 + old.x + 5, 10 + old.y + 5);
    try app.check();
    try expect(t.editing == null and 6 < t.current.?);
    try expectText("wait", m.name(6));
    // Typing scrolls back to it.
    try expect(try t.startEdit(6, 0));
    try app.check();
    try wheel(&s, window, x, y, 10);
    try Do.typed(&s, window, "back");
    try expect(t.area.view.y <= field.rect.y and field.rect.bottom() <= t.area.view.bottom());

    // A header sorts the rows. The text was for the row as it was before.
    try s.headless.click(window, x, 10 + 8);
    try app.check();
    try expect(t.editing == null);
    try expectText("back", m.name(m.list.items.len - 1 - 6));
    // The program may do it, too, or remove the row.
    t.area.scrollTo(0, 0);
    try expect(try t.startEdit(0, 0));
    m.then = .sort;
    try Do.typed(&s, window, "last");
    try press(&s, window, .enter, "");
    try expectText("last", m.name(m.list.items.len - 1));
    try expect(t.editing == null);
    m.then = .remove;
    const count = m.list.items.len;
    try expect(try t.startEdit(count - 1, 0));
    try Do.typed(&s, window, "gone");
    try press(&s, window, .tab, "");
    try expectEqual(count - 1, m.list.items.len);
    m.then = .nothing;
    _ = try t.stopEdit(false);

    // The row goes away while it is edited.
    try expect(try t.startEdit(1, 0));
    const now = m.edits;
    try Do.typed(&s, window, "x");
    _ = m.list.orderedRemove(1);
    try t.rowsRemoved(1, 1);
    try expect(t.editing == null and app.focus() == &t.group.widget);
    try expectEqual(now, m.edits);

    // Text can be dropped into it, and it is kept when the table is hidden.
    try expect(try t.startEdit(1, 0));
    try app.check();
    try expect(app.dragOver(window, 10 + field.rect.x + 5, 10 + field.rect.y + 5, .text));
    app.dragLeave();
    try Do.typed(&s, window, "kept");
    t.group.widget.hide();
    try expect(t.editing == null);
    try expectText("kept", m.name(1));
    t.group.widget.show();
    try app.check();
    // With several rows selected, those stay so.
    t.multiple = true;
    try t.rowsChanged();
    _ = t.setSelected(5, true);
    try expect(try t.startEdit(1, 0));
    try expect(t.isSelected(5) and !t.isSelected(1));
    try press(&s, window, .escape, "");
    // Enter ends it also if there are several lines.
    m.list.items[1].name = "a\nb".* ++ @as([9]u8, @splat(0));
    try expect(try t.startEdit(1, 0));
    t.editor.?.select(3, 3);
    try hold(&s, window, .enter, .{ .ctrl = true });
    try Do.typed(&s, window, "c");
    try press(&s, window, .enter, "");
    try expect(t.editing == null);
    try expectText("a\nb\nc", m.name(1));
    // It is fine to end with an open field.
    try expect(try t.startEdit(1, 0));
}

test "a table with widgets in its cells" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 220, "test");
    defer window.destroy();
    var o: Orders = .{};
    defer o.list.deinit(testing.allocator);
    const count = 100_000;
    try o.start(&window.group, .init(10, 10, 420, 200), count);
    const t = o.table;
    // It measures them even before it is shown.
    const size = try t.group.widget.measure();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(size, try t.group.widget.measure());

    // Rows are as high as the highest one, and columns without a width as wide as theirs.
    var high: i32 = 0;
    for (1..6) |column| high = @max(high, (try o.part(0, column).?.measure()).h);
    try expectEqual(high * count, t.area.content.h);
    try expectEqual((try o.part(0, 5).?.measure()).w, t.columnWidth(5));
    try expect((try o.part(0, 3).?.measure()).w <= t.columnWidth(3));
    // Only one that is not at the left keeps its own width.
    const check = o.part(0, 2).?;
    try expectEqual((try check.measure()).w, check.rect.w);
    try expect(@abs(check.rect.x + @divTrunc(check.rect.w, 2) - (t.area.view.x + 100 + @divTrunc(t.columnWidth(2), 2))) <= 1);
    try expectEqual(60, o.part(0, 1).?.rect.w);
    const shown: u32 = @intCast(@divTrunc(t.area.view.h, high) + 2);
    try expect(o.made <= 5 * shown);
    // One row has text there.
    try expect(o.part(3, 5) == null and o.part(3, 4) != null);

    // Each row has its own state, and the click selects the row.
    try o.click(&s, o.part(1, 2).?);
    try expect(o.list.items[1].is_paid and !o.list.items[0].is_paid and !o.list.items[2].is_paid);
    try expectEqual(1, t.current.?);
    try expect(o.part(1, 2).?.takeFocus());
    for ([_]flitz.event.Key{ .end, .page_up, .home }) |key| try press(&s, window, key, "");
    try expect(app.focus() == o.part(0, 2).?);
    try expect(o.part(1, 2).?.flags.state and !o.part(0, 2).?.flags.state);
    try expect(o.made <= 5 * (shown + 2));
    // What takes no clicks leaves them to the table. It is not edited.
    try o.click(&s, o.part(2, 4).?);
    try expectEqual(2, t.current.?);
    try o.click(&s, o.part(2, 4).?);
    try expect(t.editing == null and t.reason == .activated);
    try expect(!try t.startEdit(2, 4) and try t.startEdit(2, 0));
    // Tab goes over it to the next name.
    try press(&s, window, .tab, "");
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 0 }, t.editing.?);
    try press(&s, window, .escape, "");
    try expectEqual(3, t.current.?);

    // The keys go from cell to cell, but not to a bar, and at the end to other widgets.
    t.chosen_column = 0;
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(app.focus() == o.part(3, 1).?);
    try expectText(" ", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", o.part(3, 1).?))).text());
    try press(&s, window, .backspace, "");
    try press(&s, window, .tab, "");
    try expect(app.focus() == o.part(3, 2).?);
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(o.list.items[3].is_paid);
    try press(&s, window, .down, "");
    try expect(app.focus() == o.part(4, 2).? and t.current.? == 4);
    try press(&s, window, .right, "");
    try expect(app.focus() == o.part(4, 3).?);
    try press(&s, window, .right, "");
    try expect(app.focus() == o.part(4, 5).?);
    try hold(&s, window, .tab, .{ .shift = true });
    try expect(app.focus() == o.part(4, 3).?);
    try press(&s, window, .escape, "");
    try expect(app.focus() == &t.group.widget and window.handle != null);
    // Where there is none in the next row the table gets the focus.
    try expect(o.part(4, 5).?.takeFocus());
    try press(&s, window, .up, "");
    try expect(app.focus() == &t.group.widget and t.current.? == 3);

    // What is typed stays in its row when that moves or is scrolled away.
    const field = o.part(2, 1).?;
    try o.click(&s, field);
    try expect(app.focus() == field);
    try press(&s, window, @fromBackingInt('x'), "x");
    const reports = o.reports;
    try o.list.insertSlice(testing.allocator, 0, &.{ .{ .number = 900_000 }, .{ .number = 900_001 } });
    try t.rowsInserted(0, 2);
    try expectEqual(flitz.Table.Place{ .row = 4, .column = 1 }, t.placeOf(field).?);
    try app.check();
    try expect(o.part(2, 1).? == field and field.rect.y == t.area.view.y + 4 * high - t.area.y);
    try wheel(&s, window, 50, 50, 100);
    try app.check();
    try expect(app.focus() == field and field.rect.bottom() <= 0);
    try expectEqual(4, t.placeOf(field).?.row);
    app.setFocus(&t.group.widget);
    try expectEqual(reports + 1, o.reports);
    try expectEqual('x', o.list.items[4].text);
    try wheel(&s, window, 50, 50, -200);
    try app.check();
    const others = @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", o.part(1, 1).?)));
    try expectText("", others.text());
    try expectText("x", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", o.part(2, 1).?))).text());

    // A row may go away in its own callback.
    try o.click(&s, o.part(1, 5).?);
    try expectEqual(count + 1, o.list.items.len);
    try expect(o.part(1, 2) == null and o.part(2, 2) != null);
    try expect(!o.part(2, 2).?.flags.state and o.part(3, 2).?.flags.state);
    // With the focus in it, and by the program.
    try expect(o.part(0, 2).?.takeFocus());
    const row = t.placeOf(app.focus().?).?.row;
    _ = o.list.orderedRemove(row);
    try t.rowsRemoved(row, 1);
    try app.check();
    try expect(app.focus() == &t.group.widget);

    // The click ends editing, which sorts the rows. It is for the row that is there after that.
    o.replaces = true;
    try expect(try t.startEdit(0, 0));
    try app.check();
    try press(&s, window, @fromBackingInt('z'), "z");
    const place = o.part(2, 2).?.rect;
    const place_row = t.placeOf(o.part(2, 2).?).?.row;
    // It is not the same as the row that is there before.
    o.list.items[count - 1 - place_row].is_paid = !o.list.items[place_row].is_paid;
    const paid = o.list.items[count - 1 - place_row].is_paid;
    try s.headless.click(window, 10 + place.x + 6, 10 + place.y + 10);
    try app.check();
    o.replaces = false;
    try expectEqual('z', o.list.items[count - 1].name);
    try expectEqual(!paid, o.list.items[place_row].is_paid);

    // The focus does not stay in a row out of sight when a button is clicked elsewhere, and what
    // was typed there is kept.
    const left = t.widgetAt(1, 1).?;
    const left_number = o.list.items[1].number;
    try expect(left.takeFocus());
    try press(&s, window, @fromBackingInt('q'), "q");
    try wheel(&s, window, 50, 50, 30);
    try app.check();
    try expect(app.focus() == left);
    const seen = for (t.pool.items) |p| {
        if (p.column == 2 and p.widget.visible() and t.area.view.y + 2 < p.widget.rect.y) break p.widget;
    } else unreachable;
    const seen_row = t.placeOf(seen).?.row;
    const was_paid = o.list.items[seen_row].is_paid;
    try o.click(&s, seen);
    try expect(app.focus() == &t.group.widget);
    for (o.list.items) |order| if (order.number == left_number) try expectEqual('q', order.text);
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(app.focus() == seen);
    try expectEqual(was_paid, o.list.items[seen_row].is_paid);
    try press(&s, window, .home, "");
    app.setFocus(&t.group.widget);
    try app.check();
    // Text can be dropped there.
    const target = t.widgetAt(1, 1).?;
    try expect(app.dragOver(window, 10 + target.rect.x + 5, 10 + target.rect.y + 5, .text));
    app.dragLeave();
    // Drawing one of them looks like drawing all, also in a selected row.
    _ = t.selectOnly(1);
    try app.check();
    for (1..6) |column| {
        const w = t.widgetAt(1, column) orelse continue;
        w.redraw();
        try app.check();
    }
    const before = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(before);
    const changing = t.widgetAt(1, 2).?;
    try expect(changing.setState(!changing.flags.state));
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    try expect(!std.mem.eql(u32, before, alone));
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    // The program changes a row that is in sight.
    o.list.items[1].is_paid = !changing.flags.state;
    try t.rowsChanged();
    try app.check();
    try expectEqual(o.list.items[1].is_paid, t.widgetAt(1, 2).?.flags.state);
    // The text for copying comes from the source.
    const copied = try t.selectedText(testing.allocator);
    defer testing.allocator.free(copied);
    try expectText(if (o.list.items[1].is_paid) "n\t-\tpaid\t-\t-\t-\n" else "n\t-\topen\t-\t-\t-\n", copied);

    // Many selected rows stay so when a widget is used.
    t.multiple = true;
    try t.rowsChanged();
    _ = t.setSelected(4, true);
    try app.check();
    try o.click(&s, t.widgetAt(2, 2).?);
    try expect(t.isSelected(4) and !t.isSelected(2) and t.current.? == 2);

    // A theme with larger text makes the rows higher, and back.
    const old_size = flitz.Style.default.label_size;
    flitz.Style.default.label_size = 30;
    app.restyle();
    defer flitz.Style.default.label_size = old_size;
    try app.check();
    try expect(high * count < t.area.content.h);
    flitz.Style.default.label_size = old_size;
    app.restyle();
    try app.check();
    try expectEqual(high * count, t.area.content.h);

    // Other columns, from the callback of a widget in the old ones, and no rows, and no source.
    const Change = struct {
        fn columns(_: *flitz.Widget, data: ?*anyopaque) void {
            const table: *flitz.Table = @ptrCast(@alignCast(data.?));
            table.setColumns(Orders.columns[0..3]) catch unreachable;
        }
    };
    const last = t.widgetAt(0, 3).?;
    last.setCallback(Change.columns, t);
    try expect(last.takeFocus());
    last.doCallback();
    try expect(t.placeOf(last) == null and app.focus() == &t.group.widget);
    // It still calls back, so it is only destroyed after that.
    try expect(std.mem.indexOfScalar(*flitz.Widget, t.retired.items, last) != null);
    try app.check();
    try expect(t.widgetAt(0, 2) != null and t.pool.items.len <= 2 * (shown + 1));
    try expect(t.widgetAt(0, 2).?.takeFocus());
    o.list.clearRetainingCapacity();
    try t.rowsChanged();
    try app.check();
    try expect(app.focus() == &t.group.widget);
    try t.setSource(null);
    try app.check();
    try expectEqual(0, t.pool.items.len + t.retired.items.len);
}

/// Rows with a name and a number, and a third column that only the source can compare.
const SortTable = struct {
    const Row = struct { name: []const u8, amount: []const u8, rank: u8 };

    list: std.ArrayList(Row) = .empty,
    has_heights: bool = false,
    edited: ?usize = null,

    fn from(context: *anyopaque) *SortTable {
        return @ptrCast(@alignCast(context));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const r = from(context).list.items[row];
        return switch (column) {
            0 => .{ .text = r.name },
            1 => .{ .text = r.amount },
            else => .{ .text = "?" },
        };
    }
    fn height(_: *anyopaque, row: usize) i32 {
        // The third one is hidden.
        return if (row == 2) 0 else 10 + 5 * @as(i32, @intCast(row));
    }
    fn compare(context: *anyopaque, a: usize, b: usize, _: usize) std.math.Order {
        const list = from(context).list.items;
        return std.math.order(list[a].rank, list[b].rank);
    }
    fn edit(context: *anyopaque, row: usize, _: usize, _: []const u8) error{OutOfMemory}!bool {
        from(context).edited = row;
        return true;
    }
    fn shown(t: *const flitz.Table, wanted: []const usize) !void {
        try expectEqual(wanted.len, t.count);
        for (wanted, 0..) |row, place| {
            errdefer std.debug.print("place {d}\n", .{place});
            try expectEqual(row, t.rowAt(place));
            try expectEqual(place, t.placeOfRow(row));
        }
    }
    const even: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell, .compare = compare, .edit = edit };
    const uneven: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell, .compare = compare, .edit = edit, .height = height };
};

test "a table that sorts its rows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(320, 240, "test");
    defer window.destroy();
    var m: SortTable = .{};
    defer m.list.deinit(testing.allocator);
    try m.list.appendSlice(testing.allocator, &.{
        .{ .name = "b", .amount = "12 km", .rank = 2 },
        .{ .name = "a10", .amount = "none", .rank = 1 },
        .{ .name = "", .amount = "\u{2212}3.5 km", .rank = 2 },
        .{ .name = "A2", .amount = "12", .rank = 0 },
        .{ .name = "c", .amount = "$ 1.25", .rank = 9 },
    });
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    try t.setColumns(&.{
        .{ .label = "Name", .width = 90, .sort = .text, .editable = true },
        .{ .label = "Amount", .width = 90, .sort = .number },
        .{ .label = "Rank", .width = 50, .sort = .compare },
        .{ .label = "Not", .width = 40 },
    });
    t.row_height = 20;
    t.multiple = true;
    try t.setSource(.{ .context = &m, .vtable = &SortTable.even });
    t.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 3, 4 });
    const x = t.area.view.x;
    const top = t.area.view.y;
    const head = t.heads.strip.y + 5;

    // Empty ones and those without a number are always at the end.
    shared.calls = 0;
    try single(&s, window, x + 20, head, .{});
    try app.check();
    try expectEqual(1, shared.calls);
    try expect(t.reason == .column);
    try SortTable.shown(t, &.{ 3, 1, 0, 4, 2 });
    try single(&s, window, x + 20, head, .{});
    try app.check();
    try SortTable.shown(t, &.{ 4, 0, 1, 3, 2 });
    try single(&s, window, x + 100, head, .{});
    try app.check();
    // Equal ones stay as they were, also the other way round.
    try SortTable.shown(t, &.{ 2, 4, 0, 3, 1 });
    try single(&s, window, x + 100, head, .{});
    try app.check();
    try SortTable.shown(t, &.{ 0, 3, 4, 2, 1 });
    // One that does not sort changes nothing.
    try single(&s, window, x + 250, head, .{});
    try app.check();
    try expectEqual(flitz.Table.Sorted{ .column = 1, .descending = true }, t.sorted.?);
    t.setSorted(.{ .column = 2 });
    try app.check();
    try SortTable.shown(t, &.{ 3, 1, 0, 2, 4 });

    // Clicks and keys go by what is seen, and tell the numbers of the source.
    try single(&s, window, x + 5, top + 30, .{});
    try expectEqual(1, t.current.?);
    try single(&s, window, x + 5, top + 70, .{ .shift = true });
    var buffer: [8]usize = undefined;
    try testing.expectEqualSlices(usize, &.{ 0, 1, 2 }, rowsSelected(t, &buffer));
    // Copied as they are shown.
    const text = try t.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try expectText("a10\tnone\t?\t?\nb\t12 km\t?\t?\n\t\u{2212}3.5 km\t?\t?\n", text);
    try press(&s, window, .down, "");
    try expectEqual(4, t.current.?);
    try press(&s, window, .home, "");
    try expectEqual(3, t.current.?);
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectEqual(5, rowsSelected(t, &buffer).len);

    // The selected ones stay so in another order.
    _ = t.selectOnly(4);
    t.setSorted(.{ .column = 0, .descending = true });
    try app.check();
    try SortTable.shown(t, &.{ 4, 0, 1, 3, 2 });
    try expect(t.isSelected(4) and t.current.? == 4);
    try expectEqual(1, rowsSelected(t, &buffer).len);

    // Editing, and going on to the row that is seen below.
    try expect(try t.startEdit(0, 0));
    try app.check();
    try expectEqual(top + 20, t.editor.?.widget.rect.y);
    try press(&s, window, @fromBackingInt('z'), "z");
    try press(&s, window, .down, "");
    try expectEqual(0, m.edited.?);
    try expectEqual(flitz.Table.Place{ .row = 1, .column = 0 }, t.editing.?);
    try press(&s, window, .tab, "");
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 0 }, t.editing.?);
    try press(&s, window, .escape, "");

    // Changes are only sorted in when the program says so.
    m.list.items[0].name = "zebra";
    try app.check();
    try SortTable.shown(t, &.{ 4, 0, 1, 3, 2 });
    try t.rowsChanged();
    try app.check();
    try SortTable.shown(t, &.{ 0, 4, 1, 3, 2 });
    try m.list.insert(testing.allocator, 1, .{ .name = "k", .amount = "", .rank = 5 });
    try t.rowsInserted(1, 1);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 5, 2, 4, 3 });
    // The focus stays near to where the removed row was seen.
    _ = t.selectOnly(5);
    _ = m.list.orderedRemove(5);
    try t.rowsRemoved(5, 1);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 4, 3 });
    try expectEqual(2, t.current.?);
    _ = t.selectOnly(3);
    _ = m.list.orderedRemove(3);
    try t.rowsRemoved(3, 1);
    try app.check();
    try expectEqual(3, t.current.?);

    // Rows of different heights, one of them hidden.
    try t.setSource(.{ .context = &m, .vtable = &SortTable.uneven });
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 3 });
    t.setSorted(.{ .column = 0 });
    try app.check();
    try SortTable.shown(t, &.{ 3, 2, 1, 0 });
    try single(&s, window, x + 5, top + 26, .{});
    try expectEqual(1, t.current.?);
    try single(&s, window, x + 5, top + 24, .{});
    try expectEqual(3, t.current.?);
    try press(&s, window, .end, "");
    try expectEqual(0, t.current.?);
    // And back to the order of the source, or no rows at all.
    t.setSorted(null);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 3 });
    t.setSorted(.{ .column = 1 });
    m.list.clearRetainingCapacity();
    try t.rowsChanged();
    try app.check();
    try expectEqual(0, t.count);
}

test "widgets in the cells of a sorted table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 220, "test");
    defer window.destroy();
    var o: Orders = .{};
    defer o.list.deinit(testing.allocator);
    try o.start(&window.group, .init(10, 10, 420, 200), 50);
    const t = o.table;
    for (0..50) |i| o.list.items[i].name = @intCast('A' + i);
    var columns = Orders.columns;
    columns[0].sort = .text;
    try t.setColumns(&columns);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const field = o.part(1, 1).?;
    try expect(field.takeFocus());
    try press(&s, window, @fromBackingInt('x'), "x");
    t.setSorted(.{ .column = 0, .descending = true });
    try app.check();
    // It went along with its row, which is out of sight now.
    try expectEqual(1, t.placeOf(field).?.row);
    try expect(app.focus() == field and field.rect.bottom() <= 0);
    app.setFocus(&t.group.widget);
    try expectEqual('x', o.list.items[1].text);
    const first = t.rowAt(0);
    try expect(first != 0);
    try o.click(&s, t.widgetAt(first, 2).?);
    try expect(o.list.items[first].is_paid);
    try expectEqual(first, t.current.?);
}

test "rows of a table that are as high as their widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var l: Lines = .start();
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    try t.setColumns(&.{ .{ .label = "Name", .width = 60, .sort = .text }, .{ .label = "Lines", .width = 100, .widgets = true }, .{ .label = "Some", .width = 100, .widgets = true } });
    try t.setSource(.{ .context = &l, .vtable = &.{
        .rows = Lines.rows,
        .cell = Lines.cell,
        .widgets = &.{ .create = Lines.createCell, .fill = Lines.fillCell, .has = Lines.hasCell, .measures_each = true },
    } });
    try window.show();
    try app.check();
    const Check = struct {
        fn all(table: *flitz.Table, lines: *Lines) !void {
            var three: Lines = .start();
            three.lines[0] = 3;
            const any = table.row_height orelse 0;
            const least = try three.heightOf(0, any);
            var y: i32 = 0;
            var seen: usize = 0;
            for (0..lines.count) |place| {
                const row = table.rowAt(place);
                const h = try lines.heightOf(row, if (lines.lines[row] == 2) least else any);
                if (table.widgetAt(row, 1)) |w| if (w.visible() and 0 < w.rect.bottom()) {
                    try expectEqual(table.area.view.y + y - table.area.y, w.rect.y);
                    try expectEqual(h, w.rect.h);
                    seen += 1;
                };
                y += h;
            }
            try expectEqual(y, table.full_height);
            try expect(3 <= seen);
        }
    };
    try Check.all(t, &l);
    try expect(60 <= l.filled and l.filled < 75);
    l.filled = 0;
    try wheel(&s, window, 50, 100, 4);
    try app.check();
    try Check.all(t, &l);
    try expect(l.filled < 10);
    // Sorting asks nothing again but what comes into sight.
    l.filled = 0;
    t.setSorted(.{ .column = 0, .descending = true });
    try app.check();
    try Check.all(t, &l);
    // A widget changes while it is there.
    const row = t.rowAt(t.first_visible.?.indexes[0]);
    setRows(t.widgetAt(row, 1).?, 8);
    try app.check();
    l.lines[row] = 8;
    try Check.all(t, &l);
    // The rows after the one that is gone keep theirs.
    t.setSorted(null);
    std.mem.copyForwards(u16, l.lines[4..59], l.lines[5..60]);
    // Only what is in sight and what is new gets filled.
    t.area.scrollTo(0, 0);
    try app.check();
    l.filled = 0;
    l.count = 59;
    try t.rowsRemoved(4, 1);
    try app.check();
    try Check.all(t, &l);
    try expect(l.filled < 20);
    std.mem.copyBackwards(u16, l.lines[31..60], l.lines[30..59]);
    l.lines[30] = 6;
    l.count = 60;
    l.filled = 0;
    try t.rowsInserted(30, 1);
    try app.check();
    try Check.all(t, &l);
    try expect(l.filled < 20);
    // Out of sight.
    std.mem.copyForwards(u16, l.lines[41..59], l.lines[42..60]);
    l.count = 59;
    try t.rowsRemoved(41, 1);
    try app.check();
    try Check.all(t, &l);
    // This is the least that a row has.
    t.row_height = 40;
    try t.rowsChanged();
    try app.check();
    try Check.all(t, &l);
    t.row_height = null;
    try t.rowsChanged();
    try app.check();
    // It goes on to other rows, and comes back as the source says.
    setRows(t.widgetAt(1, 1).?, 12);
    try app.check();
    t.area.scrollTo(0, 900);
    t.group.widget.relayout();
    try app.check();
    try expectEqual(null, t.widgetAt(1, 1));
    t.area.scrollTo(0, 0);
    t.group.widget.relayout();
    try app.check();
    try Check.all(t, &l);
    // One with the focus is kept when it is out of sight, but the rest of its row is not filled each time.
    try expectEqual(2, l.lines[1]);
    try expect(t.widgetAt(1, 1).?.takeFocus());
    t.area.scrollTo(0, 900);
    t.group.widget.relayout();
    try app.check();
    try expect(t.widgetAt(1, 1) != null);
    try expectEqual(null, t.widgetAt(1, 2));
    l.others_filled = 0;
    for (0..5) |_| {
        t.group.widget.relayout();
        try app.check();
    }
    try expectEqual(0, l.others_filled);
    const old = flitz.Input.default_style;
    defer flitz.Input.default_style = old;
    flitz.Input.default_style.text_size = 24;
    app.restyle();
    try app.check();
    try Check.all(t, &l);
}

/// Rows with a button that shows and hides a text below it.
const Folds = struct {
    browser: *flitz.Browser = undefined,
    stamp: *flitz.Widget = undefined,
    is_open: [30]bool = @splat(false),

    fn from(context: ?*anyopaque) *Folds {
        return @ptrCast(@alignCast(context.?));
    }
    fn children(context: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) from(context).is_open.len else null;
    }
    fn item(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).stamp;
    }
    fn create(context: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        const card: *flitz.Group = try .create(g, .{}, "");
        const fold: *flitz.Button = try .createCheck(card, .{}, "More");
        fold.widget.setCallback(turned, context);
        const text: *flitz.Input = try .create(card, .{}, "");
        text.rows = 4;
        try card.setLayout(layout.column(&.{ layout.fixed(fold), layout.fixed(text) }), .{});
        return &card.widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        const parts = w.asGroup().?.children.items;
        const on = from(context).is_open[path[0]];
        _ = parts[0].setState(on);
        if (on) parts[1].show() else parts[1].hide();
    }
    fn turned(w: *flitz.Widget, data: ?*anyopaque) void {
        const f = from(data);
        f.is_open[f.browser.find(w).?.path()[0]] = w.flags.state;
        const text = w.parent.?.children.items[1];
        // Nothing else is needed for the row to become higher.
        if (w.flags.state) text.show() else text.hide();
    }
};

test "a row becomes higher when a part of it is shown" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var f: Folds = .{ .stamp = &stamp.widget };
    f.is_open[20] = true;
    f.browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    const b = f.browser;
    b.source = .{ .context = &f, .flat = true, .vtable = &.{
        .children = Folds.children,
        .item = Folds.item,
        .widgets = &.{ .create = Folds.create, .fill = Folds.fill, .measures_each = true },
    } };
    try window.show();
    try app.check();
    const low = rowWidget(b, &.{0}).?.rect.h;
    const high = b.extent.h - 29 * low;
    try expect(low + 30 < high);
    const fold = rowWidget(b, &.{1}).?.asGroup().?.children.items[0];
    try single(&s, window, 12, low + 10, .{});
    try app.check();
    try expect(f.is_open[1]);
    try expect(fold.flags.state);
    try expectEqual(28 * low + 2 * high, b.extent.h);
    try expectEqual(high, rowWidget(b, &.{1}).?.rect.h);
    const third = rowWidget(b, &.{2}).?;
    try expectEqual(b.area.view.y + low + high, third.rect.y);
    try expectEqual(low, third.rect.h);
    try single(&s, window, 12, low + 10, .{});
    try app.check();
    try expectEqual(29 * low + high, b.extent.h);
    // The one far down is found where it is, and is as high as its widget.
    try b.reveal(.init(&.{20}));
    try app.check();
    const far = rowWidget(b, &.{20}).?;
    try expectEqual(high, far.rect.h);
    try expect(far.rect.bottom() <= b.area.view.bottom());
}
