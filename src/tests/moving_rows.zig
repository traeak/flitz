// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows that are moved within a list or to another one.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const destroyOther = helpers.destroyOther;
const hold = helpers.hold;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const currentLabel = shared.currentLabel;
const carry = shared.carry;
const Orders = shared.Orders;
const windowBeside = shared.windowBeside;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const key_x: flitz.event.Key = .char('x');
const key_v: flitz.event.Key = .char('v');
const expectText = std.testing.expectEqualStrings;

test "dragging the rows of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 260, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 440, 200), 5);
    const t = orders.table;
    for (orders.list.items, "abcde") |*order, name| order.name = name;
    t.row_height = 24;
    const field: *flitz.Input = try .create(&window.group, .init(0, 210, 440, 40), "");
    field.kind = .multiline;
    t.group.widget.setCallback(countCall, null);
    const Own = struct {
        has: bool = true,
        count: usize = 0,
        fn start(context: *anyopaque, from: *flitz.Table) !bool {
            const own: *@This() = @ptrCast(@alignCast(context));
            own.count += 1;
            if (!own.has) return false;
            var text: [10]u8 = undefined;
            var len: usize = 0;
            var it = from.nextSelected(0);
            while (it) |i| : (it = from.nextSelected(i + 1)) {
                text[len] = Orders.from(from.source.?.context).list.items[i].name;
                len += 1;
            }
            try app.startDrag(&from.group.widget, text[0..len]);
            return true;
        }
    };
    var own: Own = .{};
    t.dragging = .{ .context = &own, .start = Own.start };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.area.view.x + 8;
    const y = t.area.view.y + 12;
    const to = [2]i32{ 100, 230 };

    // One: it is selected, and goes along.
    shared.calls = 0;
    try carry(&s, window, .{ x, y + 24 }, to, .{});
    try expectText("b", field.text());
    try expectEqual(1, t.current.?);
    try expectEqual(1, shared.calls);
    // The program has nothing to drag, so it goes on selecting.
    own.has = false;
    try carry(&s, window, .{ x, y + 24 }, .{ x + 9, y + 72 }, .{});
    try expectEqual(3, t.current.?);
    try expectEqual(2, own.count);
    own.has = true;

    // Several: at first the mouse selects them.
    t.multiple = true;
    try t.rowsChanged();
    try app.check();
    _ = t.selectOnly(null);
    try field.setText("");
    try carry(&s, window, .{ x, y }, .{ x + 9, y + 48 }, .{});
    try expectEqual(2, own.count);
    try expect(t.isSelected(0) and t.isSelected(1) and t.isSelected(2) and !t.isSelected(3));
    try carry(&s, window, .{ x, y + 24 }, to, .{});
    try expectText("abc", field.text());
    try expect(t.isSelected(0) and t.isSelected(2));
    // A click alone leaves only this one, with one callback.
    shared.calls = 0;
    try single(&s, window, x, y + 24, .{});
    try expect(!t.isSelected(0) and t.isSelected(1) and !t.isSelected(2));
    try expectEqual(1, shared.calls);
    // The same at the release, also when a drag has changed the row.
    t.group.widget.when = .{ .release = true };
    t.multiple = false;
    shared.calls = 0;
    try field.setText("");
    try carry(&s, window, .{ x, y + 72 }, to, .{});
    try expectText("d", field.text());
    try expectEqual(1, shared.calls);
    // The edges in the header still move, and a double click still edits.
    const dragged = own.count;
    try carry(&s, window, .{ t.area.view.x + t.columnWidth(0), t.heads.strip.y + 5 }, .{ t.area.view.x + 70, t.heads.strip.y + 5 }, .{});
    try expectEqual(dragged, own.count);
    try expectEqual(70, t.columnWidth(0));
    for (0..2) |_| try s.headless.click(window, x, y + 72);
    try app.check();
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 0 }, t.editing.?);
}

fn labelsOf(b: *flitz.Browser, buffer: []u8) ![]const u8 {
    var n: usize = 0;
    var it = try b.first();
    while (it) |m| : (it = try b.next(m)) {
        const text = std.fmt.bufPrint(buffer[n..], "{d}{s} ", .{ m.level, (try b.item(m)).label }) catch unreachable;
        n += text.len;
    }
    return buffer[0..n];
}

test "putting the rows of a tree elsewhere" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 300), "");
    b.row_height = 20;
    for ([_][]const u8{ "p/a", "p/b", "q/c", "d", "e" }) |path| _ = try b.add(path);
    b.moving = .own_rows;
    b.group.widget.when = .{ .release = true };
    b.group.widget.setCallback(countCall, null);
    _ = try b.setOpen(.init(&.{0}), true);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    try expectText("0p 1a 1b 0q 0d 0e ", try labelsOf(b, &buffer));
    const x = 100;
    const top = b.area.view.y;

    // "e" in front of "p".
    shared.calls = 0;
    try holdTo(&s, window, .{ x, top + 110 }, .{ x, top + 2 });
    try expect(b.landing != null and b.landing.?.h == 0 and b.landing.?.y == 0);
    // There is a line.
    const ink = flitz.Browser.default_style.get(.selection_color).pixel();
    try expectEqual(ink, window.surface.at(150, @intCast(top)));
    try mouse(&s, window, x, top + 2, false);
    try expect(b.landing == null);
    try expectText("0e 0p 1a 1b 0q 0d ", try labelsOf(b, &buffer));
    try expectText("e", try currentLabel(b));
    try expectEqual(1, shared.calls);
    // Now "d" into "q", which was closed, and "a" after it in there.
    try holdTo(&s, window, .{ x, top + 110 }, .{ x, top + 90 });
    try expectEqual(20, b.landing.?.h);
    try expectEqual(ink, window.surface.at(150, @intCast(top + 80)));
    try mouse(&s, window, x, top + 90, false);
    try expectText("0e 0p 1a 1b 0q 1c 1d ", try labelsOf(b, &buffer));
    try expectText("d", try currentLabel(b));
    try carry(&s, window, .{ x, top + 50 }, .{ x, top + 138 }, .{});
    try expectText("0e 0p 1b 0q 1c 1d 1a ", try labelsOf(b, &buffer));
    // Farther out it is after the parent.
    try carry(&s, window, .{ x, top + 130 }, .{ b.area.view.x + 5, top + 138 }, .{});
    try expectText("0e 0p 1b 0q 1c 1d 0a ", try labelsOf(b, &buffer));
    // Below all rows, and with all that is in it.
    try carry(&s, window, .{ x, top + 30 }, .{ x, top + 220 }, .{});
    try expectText("0e 0q 1c 1d 0a 0p 1b ", try labelsOf(b, &buffer));

    // Not into itself, not where it is, and not beside the browser.
    const before = try testing.allocator.dupe(u8, try labelsOf(b, &buffer));
    defer testing.allocator.free(before);
    for ([_][2]i32{ .{ x, top + 30 }, .{ x, top + 45 }, .{ x, top + 22 }, .{ x, top + 2 + 60 }, .{ 250, top + 2 } }) |to| {
        try holdTo(&s, window, .{ x, top + 30 }, to);
        if (b.landing) |l| std.debug.print("{any} {any}\n", .{ to, l.to.path() });
        try expect(b.landing == null);
        try mouse(&s, window, to[0], to[1], false);
    }
    try expectText(before, try labelsOf(b, &buffer));
    // The escape key ends it, and then moving on does nothing.
    try holdTo(&s, window, .{ x, top + 10 }, .{ x, top + 220 });
    try expect(b.landing != null);
    try press(&s, window, .escape, "");
    try expect(b.landing == null);
    try moveTo(&s, window, x, top + 200);
    try expect(b.landing == null);
    try mouse(&s, window, x, top + 200, false);
    try expectText(before, try labelsOf(b, &buffer));
    try expectText("e", try currentLabel(b));

    // Several, some of them inside of others. They go in the order in which they are.
    b.multiple = true;
    _ = try b.selectOnly(null);
    for ([_]flitz.Browser.Mark{ .init(&.{0}), .init(&.{1}), .init(&.{ 1, 1 }), .init(&.{ 3, 0 }) }) |m| _ = try b.setSelected(m, true);
    try carry(&s, window, .{ x, top + 10 }, .{ x, top + 98 }, .{});
    try expectText("0a 0e 0q 1c 1d 0b 0p ", try labelsOf(b, &buffer));
    try expectText("e", try currentLabel(b));
    try expect(try b.isSelected(.init(&.{3})) and !try b.isSelected(.init(&.{0})));
    // What the program does not accept.
    const Own = struct {
        fn move(_: ?*anyopaque, browser: *flitz.Browser, to: flitz.Browser.Mark) !void {
            try browser.moveSelected(to);
        }
        fn accepts(_: ?*anyopaque, _: *flitz.Browser, to: flitz.Browser.Mark) bool {
            return to.level == 0;
        }
    };
    b.multiple = false;
    b.moving = .{ .move = Own.move, .accepts = Own.accepts };
    b.setCurrent(null);
    try holdTo(&s, window, .{ x, top + 10 }, .{ x, top + 50 });
    try expect(b.landing == null);
    try moveTo(&s, window, x, top + 42);
    try expect(b.landing != null);
    try mouse(&s, window, x, top + 42, false);
    try expectText("0e 0a 0q 1c 1d 0b 0p ", try labelsOf(b, &buffer));
}

test "moving rows with the keyboard" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 300, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 90), "");
    b.row_height = 20;
    for ([_][]const u8{ "p/a", "p/b", "c", "d", "e" }) |path| _ = try b.add(path);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(b.group.widget.takeFocus());
    const alt: flitz.event.Modifiers = .{ .alt = true };
    var buffer: [200]u8 = undefined;
    _ = try b.selectOnly(.init(&.{3}));
    // Only if the program wants it.
    try hold(&s, window, .up, alt);
    try expectText("0p 0c 0d 0e ", try labelsOf(b, &buffer));
    b.moving = .own_rows;
    const Step = struct { flitz.event.Key, []const u8 };
    for ([_]Step{
        .{ .up, "0p 0c 0e 0d " },
        .{ .up, "0p 0e 0c 0d " },
        // Into the one before it, which opens.
        .{ .right, "0p 1a 1b 1e 0c 0d " },
        .{ .right, "0p 1a 1b 1e 0c 0d " },
        .{ .up, "0p 1a 1e 1b 0c 0d " },
        .{ .up, "0p 1e 1a 1b 0c 0d " },
        .{ .up, "0p 1e 1a 1b 0c 0d " },
        .{ .down, "0p 1a 1e 1b 0c 0d " },
        .{ .left, "0p 1a 1b 0e 0c 0d " },
        .{ .left, "0p 1a 1b 0e 0c 0d " },
        .{ .down, "0p 1a 1b 0c 0e 0d " },
        .{ .down, "0p 1a 1b 0c 0d 0e " },
        .{ .down, "0p 1a 1b 0c 0d 0e " },
    }, 0..) |step, i| {
        errdefer std.debug.print("step {d}\n", .{i});
        if (i == 0) _ = b.setCurrent(.init(&.{3}));
        try hold(&s, window, step[0], alt);
        try expectText(step[1], try labelsOf(b, &buffer));
        try expectText("e", try currentLabel(b));
        try expect(b.group.widget.isFocused());
    }
    // It can be seen.
    try expect(100 + 20 - b.area.view.h <= b.area.y);
    // From right to left the other key goes in.
    app.setRightToLeft(true);
    for (0..2) |_| try hold(&s, window, .up, alt);
    try hold(&s, window, .left, alt);
    try expectText("0p 1a 1b 1e 0c 0d ", try labelsOf(b, &buffer));
    app.setRightToLeft(false);
    // Several are brought together.
    b.multiple = true;
    _ = try b.selectOnly(.init(&.{ 0, 1 }));
    _ = try b.setSelected(.init(&.{2}), true);
    try hold(&s, window, .up, alt);
    try expectText("0p 1b 1d 1a 1e 0c ", try labelsOf(b, &buffer));

    // Also what a program moves by itself comes into view.
    const Far = struct {
        fn move(_: ?*anyopaque, browser: *flitz.Browser, _: flitz.Browser.Mark) !void {
            browser.setCurrent(.init(&.{1}));
        }
    };
    b.multiple = false;
    _ = try b.selectOnly(.init(&.{ 0, 1 }));
    b.moving = .{ .move = Far.move };
    b.area.scrollTo(0, 0);
    try app.check();
    try expectEqual(0, b.area.y);
    try hold(&s, window, .up, alt);
    try expectEqual(120 - b.area.view.h, b.area.y);

    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 100, 440, 100), 20);
    const t = orders.table;
    t.row_height = 24;
    const Own = struct {
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
    };
    try app.check();
    try expect(t.group.widget.takeFocus());
    _ = t.selectOnly(1);
    try hold(&s, window, .down, alt);
    try expectEqual(1, orders.list.items[1].number);
    t.moving = .{ .context = &orders, .move = Own.move };
    try hold(&s, window, .down, alt);
    try expectEqual(1, orders.list.items[2].number);
    for (0..3) |_| try hold(&s, window, .up, alt);
    try expectEqual(1, orders.list.items[0].number);
    try expectEqual(0, orders.list.items[1].number);
    for (0..25) |_| try hold(&s, window, .down, alt);
    // The table keeps the key at the end, so that nothing else gets it.
    app.current.key = .down;
    app.current.modifiers = alt;
    try expect(t.group.widget.handle(.key));
    try expectEqual(1, orders.list.items[19].number);
    try expectEqual(19, t.current.?);
    try expectEqual(t.area.content.h - t.area.view.h, t.area.y);
    // Alone these keys still only go from row to row.
    try hold(&s, window, .up, .{});
    try expectEqual(18, t.current.?);
    try expectEqual(1, orders.list.items[19].number);
    t.setSorted(.{ .column = 0 });
    try app.check();
    const number = orders.list.items[5].number;
    _ = t.selectOnly(5);
    try hold(&s, window, .down, alt);
    try expectEqual(number, orders.list.items[5].number);
    t.setSorted(null);
    t.multiple = true;
    try t.rowsChanged();
    try app.check();
    _ = t.selectOnly(3);
    _ = t.setSelected(5, true);
    const numbers = [_]u32{ orders.list.items[3].number, orders.list.items[5].number };
    try hold(&s, window, .down, alt);
    try expect(t.isSelected(5) and t.isSelected(6) and !t.isSelected(3));
    for (numbers, orders.list.items[5..7]) |wanted, order| try expectEqual(wanted, order.number);
}

test "moving rows from one browser to another" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(420, 300, "test");
    defer window.destroy();
    const a: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    // Within another group.
    const inner: *flitz.Group = try .create(&window.group, .init(210, 10, 210, 200), "");
    const b: *flitz.Browser = try .create(inner, .init(10, 0, 200, 200), "");
    const field: *flitz.Input = try .create(&window.group, .init(0, 270, 420, 24), "");
    for ([_]*flitz.Browser{ a, b }) |list| {
        list.row_height = 20;
        list.multiple = true;
        list.moving = .own_rows;
        list.group.widget.when = .{ .release = true };
        list.group.widget.setCallback(countCall, null);
    }
    for ([_][]const u8{ "p/x", "p/y", "c", "d", "e" }) |path| _ = try a.add(path);
    for ([_][]const u8{ "1", "2", "q/3" }) |path| _ = try b.add(path);
    _ = try a.setOpen(.init(&.{0}), true);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    const top = a.area.view.y;
    const x = 100;
    const bx = 320;
    const by = 10 + b.area.view.y;

    // Not unless it receives them.
    _ = try a.selectOnly(.init(&.{1}));
    try holdTo(&s, window, .{ x, top + 70 }, .{ bx, by + 18 });
    try expect(a.landing == null and b.landing == null);
    try mouse(&s, window, bx, by + 18, false);
    try expectText("01 02 0q ", try labelsOf(b, &buffer));

    // Two that are not together. The line is only in the other one.
    b.receiving = .own_rows;
    _ = try a.selectOnly(.init(&.{ 0, 1 }));
    _ = try a.setSelected(.init(&.{2}), true);
    _ = try b.selectOnly(.init(&.{0}));
    shared.calls = 0;
    try holdTo(&s, window, .{ x, top + 90 }, .{ x, top + 2 });
    try expect(a.landing != null);
    try moveTo(&s, window, bx, by + 18);
    try expect(a.landing == null);
    try expectEqual(20, b.landing.?.y);
    const ink = flitz.Browser.default_style.get(.selection_color).pixel();
    try expectEqual(ink, window.surface.at(bx + 50, @intCast(by + 20)));
    // Back, and there again.
    try moveTo(&s, window, x, top + 2);
    try expect(a.landing != null and b.landing == null);
    try expect(ink != window.surface.at(bx + 50, @intCast(by + 20)));
    try moveTo(&s, window, bx, by + 18);
    try expectEqual(0, shared.calls);
    try mouse(&s, window, bx, by + 18, false);
    try expectText("0p 1x 0c 0e ", try labelsOf(a, &buffer));
    try expectText("01 0y 0d 02 0q ", try labelsOf(b, &buffer));
    try expectText("y", try currentLabel(b));
    try expect(a.current == null and b.landing == null);
    try expect(try b.isSelected(.init(&.{1})) and try b.isSelected(.init(&.{2})) and !try b.isSelected(.init(&.{0})));
    try expect(b.group.widget.containsOptional(app.focus()));
    try expectEqual(2, shared.calls);

    // Into a parent that was closed, with all that is in it.
    _ = try a.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ x, top + 10 }, .{ bx, by + 90 }, .{});
    try expectText("0c 0e ", try labelsOf(a, &buffer));
    try expectText("01 0y 0d 02 0q 13 1p 2x ", try labelsOf(b, &buffer));
    // There is no way back, as the first one receives nothing.
    _ = try b.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ bx, by + 10 }, .{ x, top + 10 }, .{});
    try expectText("0c 0e ", try labelsOf(a, &buffer));

    // Only one can be selected.
    a.receiving = .own_rows;
    a.multiple = false;
    _ = try b.selectOnly(.init(&.{0}));
    _ = try b.setSelected(.init(&.{1}), true);
    try carry(&s, window, .{ bx, by + 10 }, .{ x, top + 150 }, .{});
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));
    try expectText("1", try currentLabel(a));
    a.multiple = true;

    // The escape key, and beside both.
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 2 });
    try expect(b.landing != null);
    try press(&s, window, .escape, "");
    try expect(b.landing == null);
    try moveTo(&s, window, bx, by + 18);
    try expect(b.landing == null);
    try mouse(&s, window, bx, by + 18, false);
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 2 });
    try moveTo(&s, window, bx, 240);
    try expect(b.landing == null);
    try mouse(&s, window, bx, 240, false);
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));

    // Dragging out only begins outside of the window, unless nothing else receives rows.
    const Own = struct {
        var refused: u32 = 0;
        var drags: u32 = 0;
        fn drag(_: *anyopaque, browser: *flitz.Browser) !bool {
            drags += 1;
            try app.startDrag(&browser.group.widget, "dragged");
            return true;
        }
        fn accepts(_: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) bool {
            if (other.browser == browser or to.level == 0) return true;
            refused += 1;
            return false;
        }
        fn receive(_: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) !void {
            try browser.takeSelected(other.browser, to);
        }
        fn destroyOther(_: *flitz.Widget, data: ?*anyopaque) void {
            const other: *flitz.Browser = @ptrCast(@alignCast(data.?));
            other.group.widget.destroy();
        }
    };
    a.dragging = .{ .context = a, .start = Own.drag };
    try holdTo(&s, window, .{ x, top + 10 }, .{ x, 280 });
    try expectText("", field.text());
    try expectEqual(0, Own.drags);
    try moveTo(&s, window, bx, by + 2);
    try expect(b.landing != null);
    try moveTo(&s, window, bx, -20);
    try expectEqual(1, Own.drags);
    try expect(b.landing == null);
    try mouse(&s, window, bx, -20, false);
    b.receiving = null;
    try carry(&s, window, .{ x, top + 10 }, .{ x, 280 }, .{});
    try expectText("dragged", field.text());
    a.dragging = null;

    // Not where the program does not want them.
    b.receiving = .{ .receive = Own.receive, .accepts = Own.accepts };
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 70 });
    try expect(b.landing == null and 0 < Own.refused);
    try mouse(&s, window, bx, by + 70, false);
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));

    // Hidden, or gone, while the rows are over it.
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 2 });
    inner.widget.hide();
    try moveTo(&s, window, bx, by + 3);
    try expect(b.landing == null);
    inner.widget.show();
    try moveTo(&s, window, bx, by + 2);
    try expect(b.landing != null);
    a.group.widget.hide();
    try expect(b.landing == null);
    try mouse(&s, window, bx, by + 2, false);
    a.group.widget.show();
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));

    // The callback of either may destroy the other one.
    a.group.widget.when = .{ .changed = true };
    b.group.widget.when = .{ .changed = true };
    b.receiving = .own_rows;
    try app.check();
    const c: *flitz.Browser = try .create(&window.group, .init(0, 205, 200, 60), "");
    c.row_height = 20;
    c.receiving = .own_rows;
    window.group.widget.redraw();
    try app.check();
    shared.calls = 0;
    a.group.widget.setCallback(Own.destroyOther, c);
    _ = try a.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ x, top + 10 }, .{ x, 220 }, .{});
    try expectText("0e 01 0y ", try labelsOf(a, &buffer));
    a.group.widget.setCallback(countCall, null);
    b.group.widget.setCallback(Own.destroyOther, a);
    _ = try a.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ x, top + 10 }, .{ bx, by + 2 }, .{});
    try expectEqual(1, shared.calls);
    try expectText("e", try currentLabel(b));
}

test "moving rows to another list with the keyboard" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(420, 300, "test");
    defer window.destroy();
    const a: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    const b: *flitz.Browser = try .create(&window.group, .init(210, 0, 200, 200), "");
    const Own = struct {
        var refused: enum { nothing, inside, all } = .nothing;
        fn accepts(_: ?*anyopaque, _: *flitz.Browser, _: flitz.RowList, to: flitz.Browser.Mark) bool {
            return switch (refused) {
                .nothing => true,
                .inside => to.level == 0,
                .all => false,
            };
        }
        fn receive(_: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) !void {
            try browser.takeSelected(other.browser, to);
        }
    };
    const put: flitz.Browser.Receiving = .{ .receive = Own.receive, .accepts = Own.accepts };
    for ([_]*flitz.Browser{ a, b }) |list| {
        list.row_height = 20;
        list.multiple = true;
        list.moving = .own_rows;
        list.group.widget.when = .{ .release = true };
        list.group.widget.setCallback(countCall, null);
    }
    for ([_][]const u8{ "1", "2", "3", "4", "5" }) |path| _ = try a.add(path);
    for ([_][]const u8{ "p/x", "q" }) |path| _ = try b.add(path);
    const empty = try b.add("e/z");
    empty.destroy();
    b.rowsChanged();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    const top = b.area.view.y;
    const x = key_x;
    const lineAt = struct {
        fn f(w: *flitz.Window, y: i32) bool {
            return w.surface.at(390, @intCast(y)) == flitz.Browser.default_style.get(.selection_color).pixel();
        }
    }.f;

    // Nothing receives them, or nothing is selected.
    _ = try a.selectOnly(.init(&.{0}));
    _ = try a.setSelected(.init(&.{2}), true);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    b.receiving = put;
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 0e ", try labelsOf(b, &buffer));
    _ = try b.selectOnly(null);
    try hold(&s, window, x, ctrl);
    try hold(&s, window, key_v, ctrl);
    try expectText("01 02 03 04 05 ", try labelsOf(a, &buffer));

    // The line shows only while the other one has the focus. The rows have frames.
    shared.calls = 0;
    b.setCurrent(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try app.check();
    var before: [200]u32 = undefined;
    for (&before, 0..) |*p, i| p.* = window.surface.at(@intCast(i), @intCast(a.area.view.y + 40));
    try hold(&s, window, x, ctrl);
    var differs = false;
    for (before, 0..) |p, i| differs = differs or p != window.surface.at(@intCast(i), @intCast(a.area.view.y + 40));
    try expect(differs);
    try expect(!lineAt(window, top + 20));
    try expect(b.group.widget.takeFocus());
    try app.check();
    try expect(lineAt(window, top + 20) and !lineAt(window, top + 40));
    try press(&s, window, .down, "");
    try expect(lineAt(window, top + 40));
    // Its light edge, as the row above it is selected.
    try expect(lineAt(window, top + 37) and !lineAt(window, top + 38) and lineAt(window, top + 39) and !lineAt(window, top + 41));
    try expect(a.group.widget.takeFocus());
    try app.check();
    try expect(b.landing == null and !lineAt(window, top + 40));
    try expect(b.group.widget.takeFocus());

    // The escape key, once for this and then for others.
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true, .text = "" } });
    try app.check();
    try expect(!lineAt(window, top + 40));
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 0e ", try labelsOf(b, &buffer));

    // Behind the current one, which is "q" now. In a list that has them they stay.
    shared.calls = 0;
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try hold(&s, window, key_v, ctrl);
    try expectText("01 02 03 04 05 ", try labelsOf(a, &buffer));
    try expect(b.group.widget.takeFocus());
    Own.refused = .all;
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 0e ", try labelsOf(b, &buffer));
    Own.refused = .nothing;
    try expectEqual(0, shared.calls);
    try hold(&s, window, key_v, ctrl);
    try expectText("02 04 05 ", try labelsOf(a, &buffer));
    try expectText("0p 0q 01 03 0e ", try labelsOf(b, &buffer));
    try expectText("1", try currentLabel(b));
    try expect(b.landing == null);
    try expectEqual(2, shared.calls);
    // Nothing is selected any more, so nobody is told anything.
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    _ = try a.selectOnly(null);
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try expectEqual(2, shared.calls);

    // Not in a list of another window that takes none.
    const second: *flitz.Window = try .create(200, 200, "second");
    defer second.destroy();
    const c: *flitz.Browser = try .create(&second.group, .init(0, 0, 200, 200), "");
    try second.show();
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try s.headless.post(second, .focus_in);
    try app.check();
    try expect(c.group.widget.takeFocus());
    try hold(&s, second, key_v, ctrl);
    try expectText("", try labelsOf(c, &buffer));
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(a.group.widget.takeFocus());
    try press(&s, window, .escape, "");
    try expect(b.group.widget.takeFocus());

    // They are there only once.
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 01 03 0e ", try labelsOf(b, &buffer));

    // Into an open one, in front of what is there, or beside it if that is refused.
    _ = try b.setOpen(.init(&.{0}), true);
    _ = try b.selectOnly(.init(&.{0}));
    for ([_][]const u8{ "0p 12 1x 0q 01 03 0e ", "04 0p 12 1x 0q 01 03 0e " }) |wanted| {
        _ = try a.selectOnly(.init(&.{0}));
        try expect(a.group.widget.takeFocus());
        try hold(&s, window, x, ctrl);
        try expect(b.group.widget.takeFocus());
        b.setCurrent(b.find(b.items.children.items[0]));
        try hold(&s, window, key_v, ctrl);
        try expectText(wanted, try labelsOf(b, &buffer));
        Own.refused = .inside;
    }
    Own.refused = .nothing;

    // An open one with nothing in it has a frame.
    const e: flitz.Browser.Mark = .init(&.{5});
    try expectText("e", (try b.item(e)).label);
    _ = try b.setOpen(e, true);
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(b.group.widget.takeFocus());
    _ = try b.selectOnly(null);
    b.setCurrent(e);
    try app.check();
    try expect(lineAt(window, top + 7 * 20) and lineAt(window, top + 8 * 20 - 1) and !lineAt(window, top + 7 * 20 + 10));
    try hold(&s, window, key_v, ctrl);
    try expectText("04 0p 12 1x 0q 01 03 0e 15 ", try labelsOf(b, &buffer));
    try expectEqual(0, a.items.children.items.len);

    // Back to one that is empty. Dragging others ends it.
    a.receiving = .own_rows;
    _ = try b.selectOnly(.init(&.{0}));
    try hold(&s, window, x, ctrl);
    try holdTo(&s, window, .{ 310, top + 10 }, .{ 310, top + 50 });
    try press(&s, window, .escape, "");
    try mouse(&s, window, 310, top + 50, false);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try expectText("", try labelsOf(a, &buffer));
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try expectText("04 ", try labelsOf(a, &buffer));

    // In front of the first one.
    const shifted: flitz.event.Modifiers = .{ .ctrl = true, .shift = true };
    _ = try b.selectOnly(.init(&.{1}));
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, x, shifted);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, shifted);
    try expectText("04 ", try labelsOf(a, &buffer));
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(a.group.widget.takeFocus());
    a.setCurrent(.init(&.{0}));
    try hold(&s, window, key_v, shifted);
    try expectText("0q 04 ", try labelsOf(a, &buffer));

    // Hidden, or not to be used, in between.
    for ([_]bool{ false, true }) |hides| {
        _ = try a.selectOnly(.init(&.{0}));
        try expect(a.group.widget.takeFocus());
        try hold(&s, window, x, ctrl);
        try expect(b.group.widget.takeFocus());
        _ = try b.selectOnly(null);
        for ([_]bool{ true, false }) |has_line| {
            try app.check();
            var found = false;
            for (0..180) |i| found = found or lineAt(window, top + @as(i32, @intCast(i)));
            try expectEqual(has_line, found);
            if (!has_line) break;
            if (hides) a.group.widget.hide() else a.group.widget.deactivate();
        }
        try hold(&s, window, key_v, ctrl);
        if (hides) a.group.widget.show() else a.group.widget.activate();
        try hold(&s, window, key_v, ctrl);
        try expectText("0q 04 ", try labelsOf(a, &buffer));
    }
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    const now = try testing.allocator.dupe(u8, try labelsOf(b, &buffer));
    defer testing.allocator.free(now);

    // The list with the rows goes away.
    try hold(&s, window, x, ctrl);
    a.group.widget.destroy();
    try expect(b.group.widget.takeFocus());
    try app.check();
    try hold(&s, window, key_v, ctrl);
    try expectText(now, try labelsOf(b, &buffer));
}

test "rows between three lists that all receive them" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(600, 200, "test");
    defer window.destroy();
    var lists: [3]*flitz.Browser = undefined;
    for (&lists, 0..) |*list, i| {
        list.* = try .create(&window.group, .init(@intCast(200 * i), 0, 200, 200), "");
        list.*.row_height = 20;
        list.*.moving = .own_rows;
        list.*.receiving = .own_rows;
        list.*.group.widget.when = .{ .release = true };
    }
    const a, const b, const c = lists;
    for ([_][]const u8{ "1", "2", "3" }) |label| _ = try a.add(label);
    for (0..40) |_| _ = try b.add("b");
    _ = try c.add("c");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    const top = a.area.view.y;

    // Within one that also receives.
    try holdTo(&s, window, .{ 100, top + 10 }, .{ 100, top + 38 });
    try expect(a.landing != null);
    try mouse(&s, window, 100, top + 38, false);
    try expectText("02 01 03 ", try labelsOf(a, &buffer));

    // From one straight to the next.
    try holdTo(&s, window, .{ 100, top + 10 }, .{ 300, top + 2 });
    try expect(b.landing != null and c.landing == null);
    try moveTo(&s, window, 500, top + 2);
    try expect(b.landing == null and c.landing != null);

    // Near the edge the other one scrolls.
    const near_end = b.area.view.bottom() - 3;
    try moveTo(&s, window, 300, near_end);
    for (0..400) |_| {
        if (b.area.y == b.area.content.h - b.area.view.h) break;
        try app.wait(0.06);
    } else return error.TestUnexpectedResult;
    try expectEqual(0, a.area.y);
    try mouse(&s, window, 300, near_end, false);
    try expectText("01 03 ", try labelsOf(a, &buffer));
    try expectText("2", b.items.children.items[40].label);

    // Hidden while its rows are over itself.
    try holdTo(&s, window, .{ 100, top + 10 }, .{ 100, top + 38 });
    try expect(a.landing != null);
    a.group.widget.hide();
    try expect(a.landing == null);
    try mouse(&s, window, 100, top + 38, false);
    a.group.widget.show();
    try app.check();
    try expectText("01 03 ", try labelsOf(a, &buffer));

    // It destroys itself in its callback. The other one still calls back, and destroys something as well.
    const Own = struct {
        var told: u32 = 0;
        fn destroySelf(w: *flitz.Widget, _: ?*anyopaque) void {
            told += 1;
            w.destroy();
        }
        fn destroyOther(_: *flitz.Widget, data: ?*anyopaque) void {
            told += 10;
            const other: *flitz.Browser = @ptrCast(@alignCast(data.?));
            other.group.widget.destroy();
        }
    };
    a.group.widget.setCallback(Own.destroySelf, null);
    c.group.widget.setCallback(Own.destroyOther, b);
    try carry(&s, window, .{ 100, top + 10 }, .{ 500, top + 2 }, .{});
    try expectEqual(11, Own.told);
    try expectText("01 0c ", try labelsOf(c, &buffer));
}

test "moving rows between a browser and a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(640, 300, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 430, 300), 4);
    for (orders.list.items, "dacb") |*order, name| order.name = name;
    const t = orders.table;
    const b: *flitz.Browser = try .create(&window.group, .init(440, 0, 200, 300), "");
    const Own = struct {
        var refuses: bool = false;
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
        fn accepts(_: *anyopaque, _: *flitz.Table, to: usize) bool {
            return !refuses or to != 2;
        }
        fn toTable(context: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) !void {
            const list = &Orders.from(context).list;
            const from = other.browser;
            const item = (try from.currentItem()).?;
            list.insert(testing.allocator, to, .{ .number = 9, .name = item.label[0] }) catch return error.OutOfMemory;
            try table.rowsInserted(to, 1);
            _ = table.selectOnly(to);
            _ = try from.selectOnly(null);
            item.destroy();
            from.rowsChanged();
        }
        fn toBrowser(context: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) !void {
            const list = &Orders.from(context).list;
            const row = other.table.nextSelected(0).?;
            const order = list.orderedRemove(row);
            try other.table.rowsRemoved(row, 1);
            const item = try browser.add(&.{order.name});
            try browser.items.insert(item, to.indexes[0]);
            browser.rowsChanged();
            _ = try browser.selectOnly(browser.find(item));
        }
        fn names(o: *const Orders, buffer: []u8) []const u8 {
            for (o.list.items, buffer[0..o.list.items.len]) |order, *c| c.* = order.name;
            return buffer[0..o.list.items.len];
        }
    };
    t.row_height = 24;
    t.moving = .{ .context = &orders, .move = Own.move, .accepts = Own.accepts };
    t.receiving = .{ .context = &orders, .receive = Own.toTable };
    b.row_height = 24;
    b.moving = .own_rows;
    b.receiving = .{ .context = &orders, .receive = Own.toBrowser };
    for ([_][]const u8{ "x", "y" }) |label| _ = try b.add(label);
    for ([_]*flitz.Widget{ &t.group.widget, &b.group.widget }) |w| {
        w.when = .{ .release = true };
        w.setCallback(countCall, null);
    }
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [100]u8 = undefined;
    const x = t.area.view.x + 8;
    const y = t.area.view.y + 12;
    const bx = 540;
    const by = b.area.view.y + 12;

    // A browser with its own rows only takes those of browsers.
    const receiving = b.receiving;
    b.receiving = .own_rows;
    try holdTo(&s, window, .{ x, y }, .{ bx, by + 5 });
    try expect(b.landing == null);
    try mouse(&s, window, bx, by + 5, false);
    try expectEqual(4, t.count);
    b.receiving = receiving;

    shared.calls = 0;
    try carry(&s, window, .{ x, y + 24 }, .{ bx, by + 5 }, .{});
    try expectText("dcb", Own.names(&orders, &buffer));
    try expectText("0x 0a 0y ", try labelsOf(b, &buffer));
    try expectText("a", try currentLabel(b));
    try expectEqual(2, shared.calls);
    try app.check();
    shared.calls = 0;
    try carry(&s, window, .{ bx, by }, .{ x, y + 5 }, .{});
    try expectText("dxcb", Own.names(&orders, &buffer));
    try expectText("0a 0y ", try labelsOf(b, &buffer));
    try expectEqual(1, t.current.?);
    try expectEqual(2, shared.calls);
    try app.check();

    // Within the table the program can refuse places, too, for the mouse and the keys.
    Own.refuses = true;
    try holdTo(&s, window, .{ x, y + 72 }, .{ x, y + 24 + 5 });
    try expect(t.landing == null);
    try moveTo(&s, window, x, y - 5);
    try expect(t.landing != null);
    try mouse(&s, window, x, y - 5, false);
    try expectText("bdxc", Own.names(&orders, &buffer));
    _ = t.selectOnly(3);
    try expect(t.group.widget.takeFocus());
    try hold(&s, window, .up, .{ .alt = true });
    try expectText("bdxc", Own.names(&orders, &buffer));
    Own.refuses = false;
    try hold(&s, window, .up, .{ .alt = true });
    try expectText("bdcx", Own.names(&orders, &buffer));
}

test "rows of a sorted table go to another one as they are shown" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(880, 300, "test");
    defer window.destroy();
    var one: Orders = .{};
    defer one.list.deinit(testing.allocator);
    try one.start(&window.group, .init(0, 0, 430, 300), 4);
    var two: Orders = .{};
    defer two.list.deinit(testing.allocator);
    try two.start(&window.group, .init(440, 0, 430, 300), 1);
    for (one.list.items, "dacb") |*order, name| order.name = name;
    const a = one.table;
    a.multiple = true;
    try a.setColumns(&.{.{ .label = "Name", .width = 90, .sort = .text }});
    a.setSorted(.{ .column = 0 });
    try window.show();
    try app.check();
    try expectEqual(1, a.rowAt(0));
    // "d", "c" and "b" in the list.
    for ([_]usize{ 0, 2, 3 }) |row| _ = a.setSelected(row, true);
    try two.table.takeSelected(Orders.Order, testing.allocator, &two.list, a, &one.list, 0);
    for ("bcdn", two.list.items) |name, order| try expectEqual(name, order.name);
    try expectEqual(1, one.list.items.len);
    try expectEqual('a', one.list.items[0].name);
}

test "a list goes away while rows are over it" {
    for ([_]bool{ false, true }) |first| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(420, 200, "test");
        defer window.destroy();
        const a: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
        const b: *flitz.Browser = try .create(&window.group, .init(210, 0, 200, 200), "");
        for ([_]*flitz.Browser{ a, b }) |list| {
            list.row_height = 20;
            list.moving = .own_rows;
            list.receiving = .own_rows;
            for ([_][]const u8{ "1", "2" }) |label| _ = try list.add(label);
        }
        try window.show();
        try app.check();
        try holdTo(&s, window, .{ 100, 10 }, .{ 310, 10 });
        try expect(b.landing != null);
        const gone, const other = if (first) .{ a, b } else .{ b, a };
        gone.group.widget.destroy();
        try expect(other.landing == null);
        try moveTo(&s, window, 310, 12);
        try mouse(&s, window, 310, 12, false);
        var buffer: [50]u8 = undefined;
        try expectText("01 02 ", try labelsOf(other, &buffer));
    }
}

test "moving rows from one table to another" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(880, 300, "test");
    defer window.destroy();
    var one: Orders = .{};
    defer one.list.deinit(testing.allocator);
    try one.start(&window.group, .init(0, 0, 430, 300), 6);
    var two: Orders = .{};
    defer two.list.deinit(testing.allocator);
    try two.start(&window.group, .init(440, 0, 430, 300), 40);
    for (two.list.items) |*order| order.number += 100;
    const Own = struct {
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
        fn receive(context: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) !void {
            const list = Orders.from(other.table.source.?.context);
            try table.takeSelected(Orders.Order, testing.allocator, &Orders.from(context).list, other.table, &list.list, to);
        }
        fn onlyFirst(_: *anyopaque, _: *flitz.Table, _: flitz.RowList, to: usize) bool {
            return to == 0;
        }
        fn notFirst(_: *anyopaque, _: *flitz.Table, _: flitz.RowList, to: usize) bool {
            return 0 < to;
        }
        fn expectOrder(o: *const Orders, wanted: []const u32) !void {
            for (wanted, o.list.items[0..wanted.len]) |number, order| try expectEqual(number, order.number);
        }
    };
    const a = one.table;
    const b = two.table;
    for ([_]*Orders{ &one, &two }) |o| {
        o.table.row_height = 24;
        o.table.multiple = true;
        o.table.moving = .{ .context = o, .move = Own.move };
        o.table.receiving = .{ .context = o, .receive = Own.receive };
        o.table.group.widget.when = .{ .release = true };
        o.table.group.widget.setCallback(countCall, null);
        try o.table.rowsChanged();
    }
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = a.area.view.x + 8;
    const y = a.area.view.y + 12;
    const bx = 440 + x;

    // Three, two of them together.
    shared.calls = 0;
    _ = a.selectOnly(1);
    for ([_]usize{ 2, 4 }) |row| _ = a.setSelected(row, true);
    a.setCurrent(4);
    try holdTo(&s, window, .{ x, y + 24 }, .{ bx, y + 24 + 5 });
    try expectEqual(2, b.landing.?.to);
    try expect(a.landing == null);
    try mouse(&s, window, bx, y + 24 + 5, false);
    try Own.expectOrder(&one, &.{ 0, 3, 5 });
    try Own.expectOrder(&two, &.{ 100, 101, 1, 2, 4, 102 });
    try expectEqual(3, a.count);
    try expectEqual(43, b.count);
    try expect(b.isSelected(2) and b.isSelected(3) and b.isSelected(4) and !b.isSelected(1) and !b.isSelected(5));
    try expectEqual(2, b.current.?);
    try expect(a.nextSelected(0) == null);
    try expectEqual(2, shared.calls);
    try app.check();

    // It scrolls the other one, to the end.
    _ = a.selectOnly(0);
    const near_end = b.area.view.bottom() - 3;
    try holdTo(&s, window, .{ x, y }, .{ bx, near_end });
    for (0..400) |_| {
        if (b.area.y == b.area.content.h - b.area.view.h) break;
        try app.wait(0.06);
    } else return error.TestUnexpectedResult;
    try expectEqual(0, a.area.y);
    try expectEqual(43, b.landing.?.to);
    try mouse(&s, window, bx, near_end, false);
    try expectEqual(0, two.list.items[43].number);

    // All that are left, and from a table that has none to one that has.
    _ = a.selectOnly(0);
    _ = a.setSelected(1, true);
    b.area.scrollTo(0, 0);
    try app.check();
    try carry(&s, window, .{ x, y }, .{ bx, y - 5 }, .{});
    try expectEqual(0, a.count);
    try Own.expectOrder(&two, &.{ 3, 5, 100 });
    _ = b.selectOnly(1);
    try carry(&s, window, .{ bx, y + 24 }, .{ x, y + 100 }, .{});
    try Own.expectOrder(&one, &.{5});
    try Own.expectOrder(&two, &.{ 3, 100 });

    // Out of a sorted one, but not into it, nor where the program does not want them.
    b.setSorted(.{ .column = 0 });
    try app.check();
    _ = b.selectOnly(0);
    const place = b.placeOfRow(0);
    try expectEqual(0, place);
    try holdTo(&s, window, .{ bx, y }, .{ bx, y + 53 });
    try expect(b.landing == null);
    try moveTo(&s, window, x, y + 5);
    try mouse(&s, window, x, y + 5, false);
    try Own.expectOrder(&one, &.{ 5, 3 });
    try app.check();
    _ = a.selectOnly(0);
    try holdTo(&s, window, .{ x, y }, .{ bx, y + 5 });
    try expect(b.landing == null);
    try mouse(&s, window, bx, y + 5, false);
    try Own.expectOrder(&one, &.{ 5, 3 });
    // The same with the keys.
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{ 5, 3 });
    b.setSorted(null);
    b.setCurrent(1);
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{3});
    try Own.expectOrder(&two, &.{ 100, 101, 5, 1 });
    try expectEqual(2, b.current.?);
    try expect(b.isSelected(2));
    // In front of the current one, or of the first one, as others are refused.
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(0);
    try hold(&s, window, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(1);
    try hold(&s, window, key_v, .{ .ctrl = true, .shift = true });
    try Own.expectOrder(&two, &.{ 100, 3, 101, 5 });
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_x, ctrl);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{3});
    try expect(b.group.widget.takeFocus());
    _ = b.selectOnly(2);
    try hold(&s, window, key_x, ctrl);
    a.receiving.?.accepts = Own.onlyFirst;
    a.setCurrent(0);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{ 5, 3 });
    a.receiving.?.accepts = null;
    try app.check();
    _ = a.selectOnly(0);
    b.receiving.?.accepts = Own.notFirst;
    try app.check();
    try holdTo(&s, window, .{ x, y }, .{ bx, y - 5 });
    try expect(b.landing == null);
    try moveTo(&s, window, bx, y + 5);
    try expectEqual(1, b.landing.?.to);
    try mouse(&s, window, bx, y + 5, false);
    try Own.expectOrder(&one, &.{3});
    try Own.expectOrder(&two, &.{ 100, 5, 101 });
}

test "putting the rows of a table elsewhere" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 300, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 440, 200), 40);
    const t = orders.table;
    t.row_height = 24;
    try t.rowsChanged();
    const field: *flitz.Input = try .create(&window.group, .init(0, 210, 440, 24), "");
    const Own = struct {
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
        fn drag(_: *anyopaque, table: *flitz.Table) !bool {
            try app.startDrag(&table.group.widget, "dragged");
            return true;
        }
        fn expectOrder(o: *const Orders, wanted: []const u32) !void {
            for (wanted, o.list.items[0..wanted.len]) |number, order| try expectEqual(number, order.number);
        }
    };
    t.moving = .{ .context = &orders, .move = Own.move };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.area.view.x + 8;
    const y = t.area.view.y + 12;

    // Down, up, and to where it was.
    try holdTo(&s, window, .{ x, y }, .{ x, y + 48 + 5 });
    try expectEqual(3, t.landing.?.to);
    const ink = flitz.Table.default_style.get(.selection_color).pixel();
    try expectEqual(ink, window.surface.at(300, @intCast(t.area.view.y + 72)));
    try mouse(&s, window, x, y + 53, false);
    try Own.expectOrder(&orders, &.{ 1, 2, 0, 3 });
    try expectEqual(2, t.current.?);
    try carry(&s, window, .{ x, y + 72 }, .{ x, y - 5 }, .{});
    try Own.expectOrder(&orders, &.{ 3, 1, 2, 0, 4 });
    for ([_]i32{ 19, 5, -5, 24 - 5 }) |by| {
        try holdTo(&s, window, .{ x, y }, .{ x, y + by });
        try expect(t.landing == null);
        try mouse(&s, window, x, y + by, false);
    }
    try Own.expectOrder(&orders, &.{ 3, 1, 2, 0, 4 });

    // Several that are not together, with their widgets.
    t.multiple = true;
    try t.rowsChanged();
    _ = t.selectOnly(1);
    _ = t.setSelected(3, true);
    t.setCurrent(3);
    try app.check();
    const part = orders.part(1, 1).?;
    try expect(part.takeFocus());
    try carry(&s, window, .{ x, y + 24 }, .{ x, y + 96 + 5 }, .{});
    try Own.expectOrder(&orders, &.{ 3, 2, 4, 1, 0, 5 });
    try expect(t.isSelected(3) and t.isSelected(4) and !t.isSelected(1));
    try expectEqual(3, t.current.?);
    try app.check();
    try expectEqual(3, t.placeOf(orders.part(1, 1).?).?.row);

    // The one that has the focus goes along with its row.
    const busy = orders.part(1, 1).?;
    try expect(busy.takeFocus());
    try t.moveSelected(Orders.Order, orders.list.items, 2);
    try expectEqual(2, t.placeOf(busy).?.row);
    try app.check();
    try expectEqual(busy, orders.part(1, 1).?);
    try expect(busy.containsOptional(app.focus()));
    try Own.expectOrder(&orders, &.{ 3, 2, 1, 0, 4, 5 });
    try t.moveSelected(Orders.Order, orders.list.items, 5);
    try app.check();
    try Own.expectOrder(&orders, &.{ 3, 2, 4, 1, 0, 5 });

    // It scrolls near the edge, down to the end, also without moving.
    try holdTo(&s, window, .{ x, y + 72 }, .{ x, t.area.view.bottom() - 3 });
    for (0..400) |_| {
        if (t.area.y == t.area.content.h - t.area.view.h) break;
        try app.wait(0.06);
    } else return error.TestUnexpectedResult;
    try app.check();
    try expectEqual(40, t.landing.?.to);
    try mouse(&s, window, x, t.area.view.bottom() - 3, false);
    try expectEqual(1, orders.list.items[38].number);
    try expectEqual(0, orders.list.items[39].number);
    try expect(t.isSelected(38) and t.isSelected(39));

    // Leaving the table drags, and the escape key ends both.
    t.dragging = .{ .context = &orders, .start = Own.drag };
    t.area.scrollTo(0, 0);
    try app.check();
    _ = t.selectOnly(0);
    try carry(&s, window, .{ x, y }, .{ 100, 220 }, .{});
    try expectText("dragged", field.text());
    try expect(t.landing == null);
    try Own.expectOrder(&orders, &.{ 3, 2, 4 });
    try expect(t.group.widget.takeFocus());
    try holdTo(&s, window, .{ x, y }, .{ x, y + 53 });
    try expect(t.landing != null);
    try press(&s, window, .escape, "");
    try mouse(&s, window, x, y + 53, false);
    try Own.expectOrder(&orders, &.{ 3, 2, 4 });
    // Not while it is sorted.
    t.dragging = null;
    t.multiple = false;
    t.setSorted(.{ .column = 0 });
    try app.check();
    try holdTo(&s, window, .{ x, y }, .{ x, y + 53 });
    try expect(t.landing == null);
    try mouse(&s, window, x, y + 53, false);
    try Own.expectOrder(&orders, &.{ 3, 2, 4 });
}

test "dragging rows to another window" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const one: *flitz.Window = try .create(200, 150, "one");
    defer one.destroy();
    const a: *flitz.Browser = try .create(&one.group, .init(0, 0, 200, 150), "");
    a.row_height = 20;
    for ([_][]const u8{ "a", "b", "c" }) |name| _ = try a.add(name);
    a.moving = .own_rows;
    a.receiving = .own_rows;
    try one.show();
    try app.check();
    const two, const left = try windowBeside(&s, one, 200, 150);
    defer two.destroy();
    const b: *flitz.Browser = try .create(&two.group, .init(0, 0, 200, 150), "");
    b.row_height = 20;
    for ([_][]const u8{ "x", "y" }) |name| _ = try b.add(name);
    b.moving = .own_rows;
    b.receiving = .own_rows;
    try app.check();
    var buffer: [100]u8 = undefined;
    const top = a.area.view.y;

    _ = try a.selectOnly(.init(&.{1}));
    try expect(a.group.widget.takeFocus());
    try holdTo(&s, one, .{ 50, top + 25 }, .{ left + 50, top + 2 });
    try expect(a.landing == null and b.landing != null);
    try moveTo(&s, one, left - 10, top + 2);
    try expect(b.landing == null);
    try moveTo(&s, one, left + 50, top + 2);
    try mouse(&s, one, left + 50, top + 2, false);
    try expectText("0a 0c ", try labelsOf(a, &buffer));
    try expectText("0b 0x 0y ", try labelsOf(b, &buffer));
    try expectEqual(two.handle.?, s.headless.raised.?);
    try expect(one.widget().containsOptional(app.focus()));

    // With the keyboard.
    _ = try a.selectOnly(.init(&.{0}));
    try hold(&s, one, key_x, ctrl);
    try s.headless.post(one, .focus_out);
    try s.headless.post(two, .focus_in);
    try app.check();
    try expect(b.group.widget.isFocused());
    // Not while a dialog keeps the user from the first one.
    app.setModal(two.widget());
    try hold(&s, two, key_v, ctrl);
    try expectText("0a 0c ", try labelsOf(a, &buffer));
    app.setModal(null);
    try hold(&s, two, key_v, ctrl);
    try expectText("0c ", try labelsOf(a, &buffer));
    try expectEqual(4, b.items.children.items.len);
}
