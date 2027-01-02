// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lists and trees.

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
const currentLabel = shared.currentLabel;
const Lines = shared.Lines;
const rowWidget = shared.rowWidget;
const setRows = shared.setRows;
const expectText = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;

test "a tree in a browser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 124), "");
    b.row_height = 20;
    b.group.widget.setCallback(countCall, null);
    for ([_][]const u8{ "a/1", "a/2/x", "a/2/y", "b", "c", "d", "e", "f", "g" }) |path| _ = try b.add(path);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(7 * 20, b.extent.h);
    try expect(b.area.vertical_bar.slider.widget.visible());

    // The box of "a" is before it, in the first row.
    try s.headless.click(window, 2 + 6, 2 + 9);
    try app.check();
    try expectEqual(9 * 20, b.extent.h);
    try expectEqual(.opened, b.reason);
    try expectEqualSlices(u32, &.{0}, b.toggled.path());
    try expectEqual(null, b.current); // It did not select the row.
    try expectEqual(1, shared.calls);
    try single(&s, window, 100, 12, .{});
    try expectText("a", try currentLabel(b));
    try expectEqual(.selected, b.reason);
    try single(&s, window, 100, 52, .{});
    try expectText("2", try currentLabel(b));
    shared.calls = 0;
    try press(&s, window, .right, "");
    try expectEqual(1, shared.calls);
    try press(&s, window, .right, "");
    try press(&s, window, .down, "");
    try expectText("y", try currentLabel(b));
    try press(&s, window, .down, "");
    try expectText("b", try currentLabel(b));
    // It scrolled that far.
    try expectEqual(5 * 20 + 20 - 120, b.area.y);
    try press(&s, window, .down, "");
    try expectEqual(20, b.area.y);
    try press(&s, window, .end, "");
    try expectText("g", try currentLabel(b));
    try press(&s, window, .page_up, "");
    try expectText("b", try currentLabel(b));
    try press(&s, window, .home, "");
    try expectText("a", try currentLabel(b));
    try press(&s, window, .up, "");
    try expectText("a", try currentLabel(b));

    // A program can go to a hidden row.
    const y = b.items.children.items[0].asGroup().?.children.items[1].asGroup().?.children.items[1];
    const mark = b.find(y).?;
    try expect(try b.setOpen(.init(&.{0}), false));
    try expect(try b.selectOnly(mark));
    try b.reveal(mark);
    try app.check();
    try expectText("y", try currentLabel(b));
    try press(&s, window, .left, "");
    try expectText("2", try currentLabel(b));
    // Closing takes the focus out.
    try b.reveal(mark);
    _ = try b.selectOnly(mark);
    _ = try b.setOpen(.init(&.{0}), false);
    try app.check();
    try expectText("a", try currentLabel(b));

    // Rows may change at any time.
    b.items.children.items[0].destroy();
    b.items.children.items[1].hide();
    try app.check();
    try expectEqual(5 * 20, b.extent.h);
    try expect(!b.area.vertical_bar.slider.widget.visible());
    b.items.clear();
    try app.check();
    try expectEqual(null, try b.currentItem());
    try press(&s, window, .down, "");
    try single(&s, window, 50, 50, .{});
}

test "double clicks in a browser, and callbacks at the release" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 124), "");
    b.row_height = 20;
    for ([_][]const u8{ "a", "b", "c" }) |path| _ = try b.add(path);
    b.group.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    try single(&s, window, 100, 30, .{});
    try expectEqual(1, shared.calls);
    try s.headless.click(window, 100, 30);
    try app.check();
    try expectEqual(2, shared.calls);
    try expectEqual(.activated, b.reason);
    b.group.widget.when = .{ .release = true };
    try mouse(&s, window, 100, 50, true);
    try moveTo(&s, window, 100, 10);
    try expectText("a", try currentLabel(b));
    try expectEqual(2, shared.calls);
    try mouse(&s, window, 100, 10, false);
    try expectEqual(3, shared.calls);
    // Below the last one.
    try single(&s, window, 100, 100, .{});
    try expectEqual(4, shared.calls);
    try expectEqual(null, b.current);
    b.group.widget.setCallback(destroyIt, null);
    try single(&s, window, 100, 30, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "selecting several rows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 204, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 204), "");
    b.row_height = 20;
    b.multiple = true;
    for (0..9) |_| _ = try b.add("row");
    b.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const check = struct {
        fn check(browser: *flitz.Browser, wanted: []const u8) !void {
            var got: [9]u8 = undefined;
            for (browser.items.children.items, &got) |w, *c| c.* = if (w.flags.selected) 'x' else '.';
            try expectText(wanted, &got);
        }
    }.check;
    try single(&s, window, 100, 30, .{});
    try check(b, ".x.......");
    try single(&s, window, 100, 90, .{ .shift = true });
    try check(b, ".xxxx....");
    try single(&s, window, 100, 50, .{ .ctrl = true });
    try check(b, ".x.xx....");
    shared.calls = 0;
    try single(&s, window, 100, 10, .{});
    try check(b, "x........");
    try expectEqual(1, shared.calls); // Once, not for each row.
    try hold(&s, window, .down, .{ .shift = true });
    try hold(&s, window, .down, .{ .ctrl = true });
    try check(b, "xx.......");
    try press(&s, window, .space, " ");
    try check(b, "xxx......");
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try check(b, "xxxxxxxxx");
    try hold(&s, window, .char('a'), .{ .ctrl = true, .shift = true });
    try check(b, ".........");
    // Dragging, also back up.
    try mouse(&s, window, 100, 70, true);
    try moveTo(&s, window, 100, 110);
    try mouse(&s, window, 100, 110, false);
    try check(b, "...xxx...");
}

const Endless = struct {
    item: *flitz.Widget,
    asked: usize = 0,
    counted: usize = 0,
    selected: ?u32 = null,

    const count = 50_000_000;
    fn children(context: *anyopaque, path: []const u32) ?usize {
        const e: *Endless = @ptrCast(@alignCast(context));
        e.counted += 1;
        return if (path.len == 0) count else null;
    }
    fn get(context: *anyopaque, path: []const u32) error{OutOfMemory}!*flitz.Widget {
        const e: *Endless = @ptrCast(@alignCast(context));
        e.asked += 1;
        e.item.flags.selected = e.selected == path[0];
        return e.item;
    }
    fn flagsChanged(context: *anyopaque, path: []const u32, w: *flitz.Widget) void {
        const e: *Endless = @ptrCast(@alignCast(context));
        e.selected = if (w.flags.selected) path[0] else null;
    }
    fn deselectAll(context: *anyopaque) bool {
        const e: *Endless = @ptrCast(@alignCast(context));
        defer e.selected = null;
        return e.selected != null;
    }
};

test "a browser only asks for rows that can be seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 204, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var rows: Endless = .{ .item = &stamp.widget };
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 204), "");
    b.source = .{ .context = &rows, .flat = true, .vtable = &.{
        .children = Endless.children,
        .item = Endless.get,
        .flagsChanged = Endless.flagsChanged,
        .deselectAll = Endless.deselectAll,
    } };
    b.row_height = 20;
    b.multiple = true;
    _ = try b.group.widget.measure();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // A few times for each of the ten rows.
    try expect(0 < rows.asked and rows.asked < 80);
    try expect(rows.counted < 300);
    rows.counted = 0;
    b.rowsChanged();
    try app.check();
    try expect(rows.counted < 300);
    for ([_]flitz.event.Key{ .end, .page_up, .home, .down }) |key| {
        rows.asked = 0;
        try press(&s, window, key, "");
        try expect(rows.asked < 100);
        if (key == .end) try expectEqual(Endless.count - 1, rows.selected);
    }
    try expectEqual(1, rows.selected);
    // Nor with columns.
    try b.setColumns(&.{ .{ .label = "A", .width = 50 }, .{ .label = "B", .grow = 1 } });
    rows.asked = 0;
    rows.counted = 0;
    try app.check();
    try expect(0 < rows.asked and rows.asked < 80 and rows.counted < 300);
}

test "a key in a browser may destroy it" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 124, "test");
    defer window.destroy();
    for ([_]flitz.event.Key{ .down, .right, .enter }) |key| {
        const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 124), "");
        _ = try b.add("a/b");
        b.group.widget.setCallback(destroyIt, null);
        b.group.widget.when = .{ .changed = true, .release = true, .enter_key = true };
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        try expect(b.group.widget.takeFocus());
        if (key != .down) _ = try b.selectOnly(.init(&.{0}));
        try press(&s, window, key, "");
        try expectEqual(0, window.group.children.items.len);
    }
}

test "columns are at the same place on all levels" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 200), "");
    b.row_height = 20;
    for ([_][]const u8{ "a/b/c\tHH\t@r;HH", "d\tHH\t@r;HH", "WWWWWWWWWWWWWWWWWWWWWWWWWWWW\tHH" }) |path| _ = try b.add(path);
    _ = try b.setOpen(.init(&.{0}), true);
    _ = try b.setOpen(.init(&.{ 0, 0 }), true);
    // Without labels there is no header.
    try b.setColumns(&.{ .{ .width = 100 }, .{ .width = 60 }, .{ .width = 60 } });
    try window.show();
    try app.check();
    try expectEqual(0, b.heads.strip.h);
    try expectEqual(null, b.header(0));
    const deep = firstInk(window, 102, 160, 42, 61).?;
    try expectEqual(deep, firstInk(window, 102, 160, 62, 81).?);
    // The long text ends where its column does.
    try expectEqual(deep, firstInk(window, 102, 160, 82, 101).?);
    try expect(102 + 3 <= deep and deep < 102 + 8);
    // At the right of its column.
    const right = firstInk(window, 163, 230, 42, 61).?;
    try expect(190 < right and right < 222);
    try expectEqual(right, firstInk(window, 163, 230, 62, 81).?);
}

test "the header of a browser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .{}, "");
    const plain = try b.group.widget.measure();
    for (0..4) |_| _ = try b.add("a\tb\tc");
    b.group.widget.setCallback(countCall, null);
    try b.setColumns(&.{ .{ .label = "One", .width = 100 }, .{ .label = "Two", .width = 60 }, .{ .label = "Three", .width = 80 } });
    const size = try b.group.widget.measure();
    try expect(plain.h + 10 < size.h and 240 <= size.w);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(b)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(b.area.view.y, b.heads.strip.bottom());
    try expect(!b.area.horizontal_bar.slider.widget.visible());
    const y = b.heads.strip.y + 5;
    const left = b.area.view.x;

    // Clicks, also when double, are only for the column.
    _ = try b.selectOnly(.init(&.{2}));
    shared.calls = 0;
    try single(&s, window, left + 130, y, .{});
    try expectEqual(1, shared.calls);
    try expectEqual(.column, b.reason);
    try expectEqual(1, b.chosen_column);
    try s.headless.click(window, left + 130, y);
    try app.check();
    try expectEqual(2, shared.calls);
    try expectEqual(.column, b.reason);
    // Dragging an edge does not select anything or call back.
    try mouse(&s, window, left + 101, y, true);
    try moveTo(&s, window, left + 121, y + 60);
    try expectEqual(120, b.columnWidth(0));
    try expectEqual(60, b.columnWidth(1));
    try moveTo(&s, window, left - 50, y + 60);
    try expectEqual(4, b.columnWidth(0));
    try moveTo(&s, window, left + 301, y);
    try mouse(&s, window, left + 301, y, false);
    try expectEqual(300, b.columnWidth(0));
    try expectEqual(2, shared.calls);
    try expectEqualSlices(u32, &.{2}, b.current.?.path());
    try expectEqual(size, try b.group.widget.measure());
    try expectEqual(size.w, window.widget().rect.w);
    // Now they do not fit, and the header scrolls along.
    try expect(b.area.horizontal_bar.slider.widget.visible());
    b.area.scrollTo(50, 0);
    try app.check();
    try expectEqual(left - 50, b.header(0).?.widget.rect.x);
    try expectEqual(left + 250, b.header(1).?.widget.rect.x);

    // Above the vertical bar there is nothing to click or drag.
    for (0..40) |_| _ = try b.add("a");
    try app.check();
    try expect(b.area.vertical_bar.slider.widget.visible());
    b.area.scrollTo(300 - b.area.view.w - 5, 0);
    try app.check();
    const corner = b.area.view.right() + 5;
    try expectEqual(corner, b.header(0).?.widget.rect.right());
    shared.calls = 0;
    try mouse(&s, window, corner, y, true);
    try moveTo(&s, window, corner + 9, y);
    try mouse(&s, window, corner, y, false);
    try expectEqual(300, b.columnWidth(0));
    try expectEqual(0, shared.calls);
    b.items.clear();

    // One that grows takes what is left.
    try b.setColumns(&.{ .{ .label = "One", .width = 20, .grow = 1 }, .{ .label = "Two", .width = 60 }, .{ .label = "Three", .width = 80 } });
    try app.check();
    try expect(!b.area.horizontal_bar.slider.widget.visible());
    const all = b.area.view.w;
    try expectEqual(all - 140, b.columnWidth(0));
    try mouse(&s, window, left + all - 140, y, true);
    try moveTo(&s, window, left + all - 120, y);
    try expectEqual(all - 120, b.columnWidth(0));
    try expectEqual(40, b.columnWidth(1));
    try moveTo(&s, window, left + all + 500, y);
    try expectEqual(4, b.columnWidth(1));
    try mouse(&s, window, left + all - 120, y, false);
    try expectEqual(80, b.columnWidth(2));
    try expectEqual(all, b.columnWidth(0) + b.columnWidth(1) + b.columnWidth(2));
    // It still grows and shrinks after that.
    const wide = window.widget().rect;
    window.widget().resize(.init(wide.x, wide.y, wide.w + 70, wide.h));
    try app.check();
    try expectEqual(all + 70, b.columnWidth(0) + b.columnWidth(1) + b.columnWidth(2));
    try expectEqual(80, b.columnWidth(2));

    try b.setColumns(&.{});
    try app.check();
    try expectEqual(0, b.heads.strip.h);
    // The callback may destroy the browser.
    try b.setColumns(&.{.{ .label = "One", .width = 100 }});
    b.group.widget.setCallback(destroyIt, null);
    try app.check();
    try single(&s, window, left + 40, y, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "browser rows with widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(420, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(10, 10, 400, 104), "");
    const plain = try b.add("text");
    const check: *flitz.Button = try .createCheck(b.items, .{}, "check");
    check.widget.setCallback(countCall, null);
    const line: *flitz.Group = try .create(b.items, .{}, "");
    const input: *flitz.Input = try .create(line, .{}, "Name:");
    const push: *flitz.Button = try .create(line, .{}, "Push");
    push.widget.setCallback(countCall, null);
    try line.setLayout(flitz.layout.row(&.{ flitz.layout.grow(input), flitz.layout.fixed(push) }), .{});
    const inner: *flitz.Submenu = try .create(b.items, "more");
    const deep: *flitz.Button = try .createCheck(&inner.group, .{}, "deep");
    for (0..20) |_| _ = try b.add("more text");
    shared.calls = 0;
    try window.show();
    try app.check();
    // As high as they measure, and as wide as there is room.
    try expectEqual((try check.widget.measure()).h, check.widget.rect.h);
    try expectEqual((try line.widget.measure()).h, line.widget.rect.h);
    try expectEqual(b.area.view.w, b.area.content.w);
    try expectEqual(b.area.view.right(), check.widget.rect.right());
    try expect(push.widget.rect.right() <= line.widget.rect.w);
    // A group with a layout is no tree.
    try expect(!try b.setOpen(.init(&.{2}), true));

    const Place = struct {
        fn x(w: *const flitz.Widget) i32 {
            return w.rect.x + @divTrunc(w.rect.w, 2) + if (w.parent) |p| corner(&p.widget)[0] else 0;
        }
        fn y(w: *const flitz.Widget) i32 {
            return w.rect.y + @divTrunc(w.rect.h, 2) + if (w.parent) |p| corner(&p.widget)[1] else 0;
        }
        fn corner(start: *const flitz.Widget) [2]i32 {
            var at: [2]i32 = .{ 0, 0 };
            var w = start;
            while (w.parent) |p| : (w = &p.widget) {
                at[0] += w.rect.x;
                at[1] += w.rect.y;
            }
            return at;
        }
    };
    try s.headless.click(window, Place.x(&check.widget), Place.y(&check.widget));
    try app.check();
    try expectEqual(1, shared.calls);
    try expect(check.widget.flags.state);
    try expect((try b.currentItem()).? == &check.widget);
    try s.headless.click(window, Place.x(&push.widget), Place.y(&push.widget));
    try app.check();
    try expectEqual(2, shared.calls);
    try expect((try b.currentItem()).? == &line.widget);
    try expectEqual(2, b.find(&push.widget).?.indexes[0]);
    // Text goes where it was clicked.
    try s.headless.click(window, Place.x(&input.widget), Place.y(&input.widget));
    try s.headless.post(window, .{ .key = .{ .key = @fromBackingInt('a'), .down = true, .text = "a" } });
    try app.check();
    try expectText("a", input.text());
    // The arrow keys go to the next row and take the focus along.
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try app.check();
    try expect((try b.currentItem()).? == &check.widget);
    try expect(app.focus() == &check.widget);
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try app.check();
    try expect((try b.currentItem()).? == plain);
    try expect(app.focus() == &b.group.widget);
    // Text can be dropped there.
    try expect(app.dragOver(window, Place.x(&input.widget), Place.y(&input.widget), .text));
    app.dragLeave();

    // In a tree, and gone when that closes.
    _ = try b.setOpen(.init(&.{3}), true);
    try b.reveal(.init(&.{ 3, 0 }));
    try app.check();
    try s.headless.click(window, Place.x(&deep.widget), Place.y(&deep.widget));
    try app.check();
    try expect(deep.widget.flags.state);
    try expect(deep.widget.takeFocus());
    _ = try b.setOpen(.init(&.{3}), false);
    try expect(app.focus() == &b.group.widget);
    try app.check();

    // What was scrolled away gets no clicks.
    const old_x = Place.x(&check.widget);
    const old_y = Place.y(&check.widget);
    try wheel(&s, window, 50, 50, 5);
    try app.check();
    const before = shared.calls;
    try s.headless.click(window, old_x, old_y);
    try app.check();
    try expectEqual(before, shared.calls);
    try wheel(&s, window, 50, 50, -50);
    try app.check();

    // More room for all when one needs more.
    const y = inner.group.widget.parent.?.find(&inner.group.widget).?;
    try expectEqual(3, y);
    const height = line.widget.rect.h;
    try push.widget.setStyle(.label_size, 30);
    push.widget.relayout();
    try app.check();
    try expect(height < line.widget.rect.h);
    try expectEqual(line.widget.rect.h, (try line.widget.measure()).h);
    // Drawing one changes nothing else.
    push.widget.redraw();
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    // Up and down stay in the column, and begin at the first widget.
    const second: *flitz.Group = try .create(b.items, .{}, "");
    const second_input: *flitz.Input = try .create(second, .{}, "");
    const second_push: *flitz.Button = try .create(second, .{}, "Push");
    try second.setLayout(flitz.layout.row(&.{ flitz.layout.grow(second_input), flitz.layout.fixed(second_push) }), .{});
    b.items.remove(&second.widget);
    try b.items.insert(&second.widget, 3);
    try app.check();
    const up: flitz.platform.Incoming = .{ .key = .{ .key = .up, .down = true } };
    const down: flitz.platform.Incoming = .{ .key = .{ .key = .down, .down = true } };
    b.setCurrent(.init(&.{2}));
    try expect(push.widget.takeFocus());
    try s.headless.post(window, down);
    try app.check();
    try expect(app.focus() == &second_push.widget);
    try s.headless.post(window, up);
    try app.check();
    try expect(app.focus() == &push.widget);
    b.setCurrent(.init(&.{4}));
    try expect(b.group.widget.takeFocus());
    app.setFocus(&b.group.widget);
    try s.headless.post(window, up);
    try app.check();
    try expect(app.focus() == &second_input.widget);
    second.widget.destroy();
    try app.check();
    // Rows may go away while they have the focus.
    try expect(input.widget.takeFocus());
    line.widget.destroy();
    try app.check();
    try expect((try b.item(.init(&.{2}))) == &inner.group.widget);
}

/// Many rows with a check button, a field and a button that removes the row.
const Tasks = struct {
    browser: *flitz.Browser = undefined,
    names: std.ArrayList(u32) = .empty,
    done: std.ArrayList(bool) = .empty,
    typed: std.AutoHashMapUnmanaged(u32, u8) = .empty,
    stamp: *flitz.Widget,
    made: u32 = 0,
    filled: u32 = 0,
    reports: u32 = 0,

    fn from(context: ?*anyopaque) *Tasks {
        return @ptrCast(@alignCast(context.?));
    }
    fn deinit(t: *Tasks) void {
        t.names.deinit(testing.allocator);
        t.done.deinit(testing.allocator);
        t.typed.deinit(testing.allocator);
    }
    fn children(context: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) from(context).names.items.len else null;
    }
    fn get(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).stamp;
    }
    fn create(context: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        const t = from(context);
        t.made += 1;
        const line: *flitz.Group = try .create(g, .{}, "");
        const check: *flitz.Button = try .createCheck(line, .{}, "");
        check.widget.setCallback(checked, t);
        const input: *flitz.Input = try .create(line, .{}, "");
        input.widget.when = .{ .release = true };
        input.widget.setCallback(edited, t);
        const remove: *flitz.Button = try .create(line, .{}, "Remove");
        remove.widget.setCallback(removed, t);
        try line.setLayout(flitz.layout.row(&.{ flitz.layout.fixed(check), flitz.layout.grow(input), flitz.layout.fixed(remove) }), .{ .border = 0 });
        return &line.widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        const t = from(context);
        t.filled += 1;
        const parts = w.asGroup().?.children.items;
        _ = parts[0].setState(t.done.items[path[0]]);
        var buffer: [20]u8 = undefined;
        const name = t.names.items[path[0]];
        try parts[2].copyLabel(std.fmt.bufPrint(&buffer, "Remove {d}", .{name}) catch unreachable);
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", parts[1]));
        const text: []const u8 = if (t.typed.getPtr(name)) |c| c[0..1] else "";
        if (!std.mem.eql(u8, text, input.text())) try input.setText(text);
    }
    fn row(t: *Tasks, w: *const flitz.Widget) u32 {
        return t.browser.find(w).?.path()[0];
    }
    fn checked(w: *flitz.Widget, data: ?*anyopaque) void {
        const t = from(data);
        t.done.items[t.row(w)] = w.flags.state;
    }
    fn edited(w: *flitz.Widget, data: ?*anyopaque) void {
        const t = from(data);
        t.reports += 1;
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        t.typed.put(testing.allocator, t.names.items[t.row(w)], input.text()[0]) catch unreachable;
    }
    fn removed(w: *flitz.Widget, data: ?*anyopaque) void {
        const t = from(data);
        const i = t.row(w);
        _ = t.names.orderedRemove(i);
        _ = t.done.orderedRemove(i);
        t.browser.rowsChanged();
    }
    const vtable: flitz.Browser.Source.VTable = .{ .children = children, .item = get, .widgets = &.{ .create = create, .fill = fill } };

    /// The part of a row that is in sight.
    fn part(t: *Tasks, name: u32, i: usize) ?*flitz.Widget {
        for (t.browser.items.children.items) |line| {
            if (!line.visible()) continue;
            const mark = t.browser.find(line) orelse continue;
            if (t.names.items[mark.path()[0]] == name) return line.asGroup().?.children.items[i];
        }
        return null;
    }
    fn click(t: *Tasks, s: *Setup, name: u32, i: usize) !void {
        const w = t.part(name, i).?;
        const line = &w.parent.?.widget;
        try s.headless.click(t.browser.group.widget.topWindow().?, t.browser.group.widget.rect.x + line.rect.x + w.rect.x + @divTrunc(w.rect.w, 2), t.browser.group.widget.rect.y + line.rect.y + w.rect.y + @divTrunc(w.rect.h, 2));
        try app.check();
    }
};

test "rows of a source with widgets that work" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(320, 220, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var t: Tasks = .{ .stamp = &stamp.widget };
    defer t.deinit();
    const count = 100_000;
    for (0..count) |i| {
        try t.names.append(testing.allocator, @intCast(i));
        try t.done.append(testing.allocator, false);
    }
    const b: *flitz.Browser = try .create(&window.group, .init(10, 10, 300, 200), "");
    t.browser = b;
    b.source = .{ .context = &t, .vtable = &Tasks.vtable, .flat = true };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // As high as they measure, and no more than can be seen.
    const line = &t.part(0, 0).?.parent.?.widget;
    const high = (try line.measure()).h;
    try expectEqual(high, line.rect.h);
    try expectEqual(high * count, b.area.content.h);
    try expectEqual(b.area.view.right(), line.rect.right());
    const shown: u32 = @intCast(@divTrunc(b.area.view.h, high) + 2);
    try expect(t.made <= shown);

    // Each row has its own state.
    try t.click(&s, 1, 0);
    try expect(t.done.items[1] and !t.done.items[0] and !t.done.items[2]);
    try expectEqual(1, b.current.?.path()[0]);
    try expect(t.part(1, 0).?.takeFocus());
    for ([_]flitz.event.Key{ .end, .page_up, .page_up, .home }) |key| try press(&s, window, key, "");
    try expect(t.part(1, 0).?.flags.state and !t.part(0, 0).?.flags.state);
    // One for a row that is busy, one that has just lost it.
    try expect(t.made <= shown + 2);
    const all_made = t.made;

    // A row may go away in its own callback.
    try t.click(&s, 1, 2);
    try expectEqual(count - 1, t.names.items.len);
    try expect(t.part(1, 0) == null);
    try expect(!t.part(2, 0).?.flags.state);
    try expectText("Remove 2", t.part(2, 2).?.label);

    // What is being typed stays in its row when that is scrolled away.
    try t.click(&s, 2, 1);
    const field = t.part(2, 1).?;
    try expect(app.focus() == field);
    try press(&s, window, @fromBackingInt('x'), "x");
    try expectEqual(0, t.reports);
    // Not even now is it lost.
    b.rowsChanged();
    try app.check();
    try wheel(&s, window, 50, 50, 100);
    try app.check();
    try expect(t.part(5, 1) == null);
    try expect(app.focus() == field);
    try expectEqual(2, t.names.items[b.find(field).?.path()[0]]);
    for (0..8) |i| if (t.part(@intCast(100 + i), 1)) |w| try expect(w != field);
    // Reported for the right row.
    app.setFocus(&b.group.widget);
    try expectEqual(1, t.reports);
    try expectEqual('x', t.typed.get(2).?);
    try app.check();
    for (0..count) |i| if (t.part(@intCast(i), 1)) |w| {
        if (400 < i) break;
        // Still in its row, out of sight.
        if (i == 2) continue;
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        try expectText("", input.text());
    };
    try wheel(&s, window, 50, 50, -200);
    try app.check();
    const again: *flitz.Input = @alignCast(@fieldParentPtr("widget", t.part(2, 1).?));
    try expectText("x", again.text());

    // A button that is held stays with its row, and works on that one.
    const held = t.part(3, 2).?;
    const y = b.group.widget.rect.y + held.parent.?.widget.rect.y + held.rect.y + 5;
    const x = b.group.widget.rect.x + held.rect.x + 15;
    const before = t.names.items.len;
    try s.headless.post(window, .{ .pointer_move = .{ .x = x, .y = y } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expect(app.pushed() == held);
    b.area.scrollBy(0, 50 * high);
    try app.check();
    try expectEqual(3, t.names.items[b.find(held).?.path()[0]]);
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual(before - 1, t.names.items.len);
    try expect(std.mem.indexOfScalar(u32, t.names.items, 3) == null);
    try press(&s, window, .home, "");

    // The focus alone keeps a row, too.
    const only_focused = t.part(4, 0).?;
    try expect(only_focused.takeFocus());
    try wheel(&s, window, 50, 50, 100);
    try expect(app.focus() == only_focused and t.part(4, 0) == only_focused);
    try expect(only_focused.parent.?.widget.rect.bottom() <= 0);
    // But not when a button is clicked in another one.
    const far = t.names.items[b.first_visible.?.path()[0] + 1];
    const far_check = t.part(far, 0).?;
    try t.click(&s, far, 0);
    try expect(far_check.flags.state and app.focus() == &b.group.widget);
    try wheel(&s, window, 50, 50, -200);
    try expect(0 < t.part(4, 0).?.parent.?.widget.rect.y);

    // The arrow keys stay in the column, also where nothing was before.
    b.setCurrent(.init(&.{0}));
    try expect(t.part(0, 0).?.takeFocus());
    for (0..20) |_| try press(&s, window, .down, "");
    const now = b.current.?.path()[0];
    try expectEqual(20, now);
    try expect(app.focus() == t.part(t.names.items[now], 0).?);
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(t.done.items[now]);
    // Text can be dropped there.
    const target = t.part(t.names.items[now], 1).?;
    const row = &target.parent.?.widget;
    try expect(app.dragOver(window, 10 + row.rect.x + target.rect.x + 5, 10 + row.rect.y + target.rect.y + 5, .text));
    app.dragLeave();

    // Drawing one of them looks like drawing all.
    target.redraw();
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);

    // Other styles, as from a theme, give all rows another height.
    const old_size = flitz.Style.default.label_size;
    flitz.Style.default.label_size = 24;
    app.restyle();
    defer flitz.Style.default.label_size = old_size;
    try app.check();
    flitz.Style.default.label_size = old_size;
    const higher = @divExact(b.area.content.h, @as(i32, @intCast(t.names.items.len)));
    try expect(high < higher);
    app.restyle();
    try app.check();
    try expectEqual(high * @as(i32, @intCast(t.names.items.len)), b.area.content.h);

    // No rows, while one has the focus.
    try expect(app.focus() != &b.group.widget);
    t.names.clearRetainingCapacity();
    t.done.clearRetainingCapacity();
    b.rowsChanged();
    try app.check();
    try expect(app.focus() == &b.group.widget);
    try expect(t.made <= all_made + 2);
    // And without the source nothing is left of it.
    b.source = null;
    b.rowsChanged();
    try app.check();
    try expectEqual(0, b.items.children.items.len);
    _ = try b.add("text");
    try app.check();
    try expect((try b.first()) != null);
}

/// A tree whose leaves have a check button.
const Leaves = struct {
    folder: *flitz.Widget,
    open: [3]bool = @splat(false),
    on: [3][4]bool = @splat(@splat(false)),

    fn from(context: *anyopaque) *Leaves {
        return @ptrCast(@alignCast(context));
    }
    fn children(_: *anyopaque, path: []const u32) ?usize {
        return switch (path.len) {
            0 => 3,
            1 => 4,
            else => null,
        };
    }
    fn get(context: *anyopaque, path: []const u32) error{OutOfMemory}!*flitz.Widget {
        const l = from(context);
        l.folder.flags.state = path.len == 1 and l.open[path[0]];
        return l.folder;
    }
    fn flagsChanged(context: *anyopaque, path: []const u32, w: *flitz.Widget) void {
        if (path.len == 1) from(context).open[path[0]] = w.flags.state;
    }
    fn has(_: *anyopaque, path: []const u32) bool {
        return path.len == 2;
    }
    fn create(_: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Button.createCheck(g, .{}, "Leaf")).widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        _ = w.setState(from(context).on[path[0]][path[1]]);
    }
};

test "a tree from a source with widgets in some rows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 300, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "Folder", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var leaves: Leaves = .{ .folder = &stamp.widget };
    leaves.on[1][2] = true;
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 300), "");
    b.source = .{ .context = &leaves, .vtable = &.{
        .children = Leaves.children,
        .item = Leaves.get,
        .flagsChanged = Leaves.flagsChanged,
        .widgets = &.{ .create = Leaves.create, .fill = Leaves.fill, .has = Leaves.has },
    } };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(0, b.items.children.items.len);
    const closed = b.extent.h;
    try expect(try b.setOpen(.init(&.{1}), true));
    try app.check();
    try expectEqual(4, b.items.children.items.len);
    const high = b.items.children.items[0].rect.h;
    try expectEqual(closed + 4 * high, b.extent.h);
    for (b.items.children.items) |w| {
        const m = b.find(w).?;
        try expectEqual(m.path()[1] == 2, w.flags.state);
        // Next to the lines.
        try expect(b.area.view.x < w.rect.x);
    }
    // Closing takes the focus out.
    b.setCurrent(.init(&.{1}));
    try expect(b.group.widget.takeFocus());
    try press(&s, window, .down, "");
    try expect(b.items.widget.containsOptional(app.focus()));
    try expect(try b.setOpen(.init(&.{1}), false));
    try expect(app.focus() == &b.group.widget);
    try app.check();
    for (b.items.children.items) |w| try expect(!w.visible());
    try expectEqual(closed, b.extent.h);
}

test "the arrow keys keep what was chosen in a browser row" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    const check: *flitz.Button = try .createCheck(b.items, .{}, "Check");
    const choice: *flitz.Menu = try .create(.choice, b.items, .{}, "");
    for ([_][]const u8{ "One", "Two", "Three" }) |name| _ = try choice.add(name, null, null);
    choice.setValue(2);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    b.setCurrent(.init(&.{0}));
    try expect(check.widget.takeFocus());
    try press(&s, window, .down, "");
    try expect(app.focus() == choice.widget());
    try expectEqual(2, choice.value());
}

/// Rows with a field whose size the program knows.
const Notes = struct {
    stamp: *flitz.Widget,
    heights: [40]i32,

    fn from(context: *anyopaque) *Notes {
        return @ptrCast(@alignCast(context));
    }
    fn children(context: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) from(context).heights.len else null;
    }
    fn get(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).stamp;
    }
    fn create(_: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Input.create(g, .{}, "")).widget;
    }
    fn fill(_: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        var buffer: [10]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "{d}", .{path[0]}) catch unreachable;
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        if (!std.mem.eql(u8, text, input.text())) try input.setText(text);
    }
    fn height(context: *anyopaque, path: []const u32) i32 {
        return from(context).heights[path[0]];
    }
};

test "rows of a browser with widgets of different heights" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var notes: Notes = .{ .stamp = &stamp.widget, .heights = undefined };
    var sum: i32 = 0;
    for (&notes.heights, 0..) |*h, i| {
        // The third one is hidden.
        h.* = if (i == 2) 0 else 20 + 10 * @as(i32, @intCast(i % 4));
        sum += h.*;
    }
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    b.source = .{ .context = &notes, .flat = true, .vtable = &.{
        .children = Notes.children,
        .item = Notes.get,
        .widgets = &.{ .create = Notes.create, .fill = Notes.fill, .height = Notes.height },
    } };
    // This is for rows without widgets.
    b.row_height = 16;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(sum, b.extent.h);
    const Check = struct {
        fn places(browser: *flitz.Browser, model: *const Notes) !void {
            var seen: usize = 0;
            for (browser.items.children.items) |w| {
                if (!w.visible() or w.rect.bottom() <= 0) continue;
                const row = browser.find(w).?.path()[0];
                var y: i32 = browser.area.view.y - browser.area.y;
                for (model.heights[0..row]) |h| y += h;
                try expectEqual(y, w.rect.y);
                try expectEqual(model.heights[row], w.rect.h);
                seen += 1;
            }
            try expect(4 <= seen);
        }
    };
    try Check.places(b, &notes);
    try single(&s, window, 50, b.area.view.y + 25, .{});
    try expectEqual(1, b.current.?.path()[0]);
    // Over the hidden one.
    try press(&s, window, .down, "");
    try expectEqual(3, b.current.?.path()[0]);
    try wheel(&s, window, 50, 50, 7);
    try app.check();
    try Check.places(b, &notes);
    // A field that has the focus uses these keys itself.
    app.setFocus(&b.group.widget);
    try press(&s, window, .end, "");
    try app.check();
    try expectEqual(39, b.current.?.path()[0]);
    try expectEqual(sum - b.area.view.h, b.area.y);
    try Check.places(b, &notes);
    // One becomes higher.
    app.setFocus(&b.group.widget);
    try press(&s, window, .home, "");
    notes.heights[0] = 77;
    b.rowsChanged();
    try app.check();
    try expectEqual(sum + 57, b.extent.h);
    try Check.places(b, &notes);
}

test "rows of a browser that are as high as their widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var l: Lines = .start();
    l.stamp = &stamp.widget;
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    b.source = .{ .context = &l, .vtable = &.{
        .children = Lines.children,
        .item = Lines.item,
        .flagsChanged = Lines.flagsChanged,
        .widgets = &.{ .create = Lines.create, .fill = Lines.fill, .has = Lines.has, .measures_each = true },
    } };
    b.row_height = 30;
    try window.show();
    try app.check();
    var sum: i32 = 30;
    for (0..60) |i| sum += try l.heightOf(i, 30);
    try expectEqual(sum, b.extent.h);
    // One for each row, and those in sight for a second time at most.
    try expect(60 <= l.filled and l.filled < 75);
    try expect(b.pool.items.len < 10);
    var seen: usize = 0;
    var y = b.area.view.y + 30;
    for (0..10) |i| {
        const h = try l.heightOf(i, 30);
        const p = rowWidget(b, &.{ 0, @intCast(i) }) orelse break;
        try expectEqual(y, p.rect.y);
        try expectEqual(h, p.rect.h);
        y += h;
        seen += 1;
    }
    try expect(3 <= seen);

    // Scrolling fills only what comes into sight.
    l.filled = 0;
    try wheel(&s, window, 50, 50, 3);
    try app.check();
    try expect(l.filled < 10);
    try expectEqual(sum, b.extent.h);
    try wheel(&s, window, 50, 50, -50);
    try app.check();

    // A widget changes while it is there.
    const before = try l.heightOf(1, 30);
    setRows(rowWidget(b, &.{ 0, 1 }).?, 9);
    l.filled = 0;
    try app.check();
    l.lines[1] = 9;
    sum += try l.heightOf(1, 30) - before;
    try expectEqual(sum, b.extent.h);
    try expectEqual(try l.heightOf(1, 30), rowWidget(b, &.{ 0, 1 }).?.rect.h);
    try expect(l.filled < 10);

    // It goes on to other rows, and comes back as the source says.
    setRows(rowWidget(b, &.{ 0, 1 }).?, 4);
    try app.check();
    try expectEqual(sum - try l.heightOf(1, 30) + try l.heightOf(3, 30), b.extent.h);
    b.area.scrollTo(0, 900);
    b.group.widget.relayout();
    try app.check();
    try expectEqual(null, rowWidget(b, &.{ 0, 1 }));
    b.area.scrollTo(0, 0);
    b.group.widget.relayout();
    try app.check();
    try expectEqual(sum, b.extent.h);
    try expectEqual(try l.heightOf(1, 30), rowWidget(b, &.{ 0, 1 }).?.rect.h);

    // Closing asks nothing again, and opening does not either.
    var inside: i32 = 0;
    for (0..10) |i| inside += try l.heightOf(i, 30);
    l.filled = 0;
    try expect(try b.setOpen(.init(&.{0}), false));
    try app.check();
    try expectEqual(sum - inside, b.extent.h);
    try expect(try b.setOpen(.init(&.{0}), true));
    try app.check();
    try expectEqual(sum, b.extent.h);
    try expect(l.filled < 25);

    // Another number of lines, and another size of the letters.
    l.lines[50] = 7;
    b.rowsChanged();
    try app.check();
    sum = 30;
    for (0..60) |i| sum += try l.heightOf(i, 30);
    try expectEqual(sum, b.extent.h);
    const old = flitz.Input.default_style;
    defer flitz.Input.default_style = old;
    flitz.Input.default_style.text_size = 24;
    app.restyle();
    try app.check();
    var larger: i32 = 30;
    for (0..60) |i| larger += try l.heightOf(i, 30);
    try expect(sum < larger);
    try expectEqual(larger, b.extent.h);
}

test "a browser only measures the items that changed" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 200), "");
    const other: *flitz.Browser = try .create(&window.group, .init(0, 0, 10, 10), "");
    try other.group.widget.setStyle(.text_size, 30);
    for ([_][]const u8{ "One", "Fruit/Apple", "Fruit/Pear", "Two" }) |path| _ = try b.add(path);
    try window.show();
    try app.check();
    const two = b.items.children.items[2];
    two.setLabel("Two");
    try app.check();
    const line = two.rect.h;
    const width = b.extent.w;
    try expect(0 < line);
    try expectEqual(3 * line, b.extent.h);
    // It would be found out if this was measured again.
    two.label = "A label that is much longer than before";
    const more = try b.add("3");
    try app.check();
    try expectEqual(4 * line, b.extent.h);
    try expectEqual(width, b.extent.w);
    // This one tells it.
    more.setLabel("Two\nlines that are wide");
    try app.check();
    try expect(4 * line < b.extent.h and width < b.extent.w);
    const wider = b.extent.w;
    more.setLabel("3");
    try app.check();
    try expectEqual([2]i32{ width, 4 * line }, [2]i32{ b.extent.w, b.extent.h });
    b.rowsChanged();
    try app.check();
    try expect(wider < b.extent.w);
    two.setLabel("Two");
    try app.check();
    try expectEqual(width, b.extent.w);

    // Styles do not tell it, but they are used when something else does.
    try b.items.children.items[0].setStyle(.text_size, 24);
    try b.group.widget.setStyle(.text_size, 15);
    b.items.widget.relayout();
    try app.check();
    const large = b.items.children.items[2].rect.h;
    try expect(line < large and large < b.items.children.items[0].rect.h);

    // With what is inside, from a browser with larger text and back.
    const fruit = b.items.children.items[1];
    try expect(try b.setOpen(.init(&.{1}), true));
    try app.check();
    const pear = fruit.asGroup().?.children.items[1];
    try expectEqual(large, pear.rect.h);
    try other.items.add(fruit);
    try app.check();
    try expect(large < fruit.rect.h and large < pear.rect.h);
    try b.items.insert(fruit, 0);
    try app.check();
    try expectEqual([2]i32{ large, large }, [2]i32{ fruit.rect.h, pear.rect.h });
}

test "items that come, go and change have the sizes that all would have" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 200), "");
    try window.show();
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    const labels = [_][]const u8{ "a", "Some words", "Two\nlines", "Much longer than all of the others here", "" };
    for (0..400) |step| {
        // Outermost rows are parents, some with items inside.
        const outer = b.items.children.items;
        const parent = if (outer.len == 0 or random.boolean()) b.items else outer[random.uintLessThan(usize, outer.len)].asGroup() orelse b.items;
        const all = parent.children.items;
        const one = if (all.len == 0) null else all[random.uintLessThan(usize, all.len)];
        const label = labels[random.uintLessThan(usize, labels.len)];
        switch (random.uintLessThan(u8, 9)) {
            0, 1, 2 => _ = try flitz.Item.create(parent, label, null),
            3 => _ = try flitz.Submenu.create(b.items, label),
            4 => if (one) |w| w.destroy(),
            5 => if (one) |w| w.setLabel(label),
            6 => if (one) |w| if (w.visible()) w.hide() else w.show(),
            7 => if (one) |w| {
                const m = b.find(w).?;
                _ = try b.setOpen(m, !w.flags.state);
            },
            else => if (one) |w| if (w.asGroup() == null) try b.items.insert(w, 0),
        }
        // Several changes before it looks.
        if (step % 3 == 0) continue;
        try app.check();
        const found = b.extent;
        b.rowsChanged();
        try app.check();
        try expectEqual(b.extent, found);
    }
}

var short_browser: *flitz.Browser = undefined;
fn removeRowsNow(_: ?*anyopaque) void {
    const g = short_browser.items;
    while (5 < g.children.items.len) g.children.items[g.children.items.len - 1].destroy();
}
fn removeRows(_: *flitz.Widget, _: ?*anyopaque) void {
    removeRowsNow(null);
}
fn testFewerRows(what: enum { move, push, drag }) !void {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 200), "");
    b.multiple = true;
    short_browser = b;
    const refresh: *flitz.Button = try .create(&window.group, .init(0, 0, 0, 0), "");
    refresh.widget.setCallback(removeRows, null);
    try refresh.widget.addShortcut(.{ .key = .f5 });
    for (0..100) |_| _ = try b.add("row");
    try window.show();
    try app.check();
    b.area.scrollTo(0, 100000);
    try app.check();
    if (what == .drag) {
        try mouse(&s, window, 50, 50, true);
        try app.check();
    }
    // Both events come in the same turn of the event loop.
    try s.headless.post(window, .{ .key = .{ .key = .f5, .down = true, .text = "" } });
    switch (what) {
        .push => try s.headless.post(window, .{ .button = .{ .at = .{ .x = 50, .y = 50 }, .button = .left, .down = true, .time_ms = 0 } }),
        else => try s.headless.post(window, .{ .pointer_move = .{ .x = 60, .y = 90 } }),
    }
    try app.check();
    try app.check();
}
test "rows go away before the mouse moves" {
    try testFewerRows(.move);
}
test "rows go away before a push" {
    try testFewerRows(.push);
}
test "rows go away while the mouse is down" {
    try testFewerRows(.drag);
}

const ManyRows = struct {
    var one: *flitz.Widget = undefined;
    fn children(_: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) 150_000_000 else null;
    }
    fn item(_: *anyopaque, _: []const u32) flitz.Widget.Error!*flitz.Widget {
        return one;
    }
};
test "more rows than can be scrolled" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 200), "");
    ManyRows.one = try b.add("row");
    b.row_height = 16;
    b.source = .{ .context = b, .vtable = &.{ .children = ManyRows.children, .item = ManyRows.item }, .flat = true };
    try window.show();
    try app.check();
    _ = b.group.widget.takeFocus();
    try s.headless.post(window, .focus_in);
    try s.headless.post(window, .{ .key = .{ .key = .end, .down = true, .text = "" } });
    try app.check();
    try app.check();
}
