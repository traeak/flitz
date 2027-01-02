// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Bars with tools, messages or a search, and bars that close.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const destroyOther = helpers.destroyOther;
const firstInk = helpers.firstInk;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const tipText = helpers.tipText;
const typeText = helpers.typeText;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const expectRect = shared.expectRect;
const sizedWidget = shared.sizedWidget;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const expectText = std.testing.expectEqualStrings;
const Held = flitz.event.Modifiers;

test "bars that close" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const top: *flitz.BarGroup = try .create(&p.group, .{}, "Top");
    const field: *flitz.Input = try .create(&top.group, .{}, "&Name:");
    try top.group.setLayout(layout.row(&.{grow(field)}), .{ .border = 1 });
    const side: *flitz.BarGroup = try .create(&p.group, .{}, "Side");
    const button: *flitz.Button = try .create(&side.group, .{}, "&Go");
    button.widget.setCallback(countCall, null);
    try p.pack(.left, side);
    try side.group.setLayout(layout.column(&.{grow(button)}), .{ .border = 1 });
    const center = try sizedWidget(&p.group, 100, 60);
    try p.fill(center);
    // One beside it in a layout.
    const other: *flitz.BarGroup = try .create(&window.group, .{}, "Other");
    _ = try sizedWidget(&other.group, 20, 20);
    try other.group.setLayout(layout.row(&.{grow(other.group.children.items[0])}), .{ .border = 0 });
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(other) }), .{ .border = 0, .spacing = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    const open_size = (try top.group.widget.measure()).h;
    try expectEqual(open_size, top.group.widget.rect.h);
    try expect(20 < open_size);
    try expectEqual(1 + top.strip + 1 + (try field.widget.labelMargins()).left, field.widget.rect.x);
    const center_h = center.rect.h;
    _ = field.widget.takeFocus();

    // A click on the strip closes it, and nothing in it has the focus then.
    try single(&s, window, 5, 10, .{});
    try expect(!top.is_open);
    try expect(!top.group.widget.containsOptional(app.focus()));
    try expectEqual(top.strip, top.group.widget.rect.h);
    try expectEqual(center_h + open_size - top.strip, center.rect.h);
    // The tab key does not go there.
    for (0..4) |_| {
        try press(&s, window, .tab, "");
        try expect(!top.group.widget.containsOptional(app.focus()));
    }
    // A shortcut for a button works while its bar is closed.
    try expect(side.setOpen(false));
    try expect(!side.setOpen(false));
    try app.check();
    try expectEqual(side.strip, side.group.widget.rect.w);
    try hold(&s, window, .char('g'), .{ .alt = true });
    try expectEqual(1, shared.calls);
    try expect(!side.is_open);
    // One for a field has to show it.
    try hold(&s, window, .char('n'), .{ .alt = true });
    try expect(top.is_open and field.widget.isFocused());
    try expectEqual(open_size, top.group.widget.rect.h);
    // Leaving the strip before the release does nothing.
    try mouse(&s, window, 5, 10, true);
    try moveTo(&s, window, 60, 60);
    try mouse(&s, window, 60, 60, false);
    try expect(top.is_open);
    // Anywhere on the closed bar opens it.
    try expect(top.setOpen(false));
    try app.check();
    try single(&s, window, 60, 5, .{});
    try expect(top.is_open);

    const other_y = other.group.widget.rect.y;
    try expect(other.setOpen(false));
    try app.check();
    try expectEqual(other.strip, other.group.widget.rect.h);
    try expect(other_y < other.group.widget.rect.y);
    try expect(other.setOpen(true));
    try app.check();
    try expectEqual(other_y, other.group.widget.rect.y);
    top.group.widget.callback = .{ .function = destroyIt };
    try single(&s, window, 5, 10, .{});
    try expectEqual(1, p.group.children.items.len - 1);
}

test "a bar that is placed by coordinates" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const b: *flitz.BarGroup = try .create(&window.group, .init(0, 0, 200, 30), "Bar");
    const inside: *flitz.Widget = try .create(&b.group, .init(20, 5, 50, 20), "");
    try window.show();
    try app.check();
    try expectEqual(30, (try b.group.widget.measure()).h);
    try expect(b.setOpen(false));
    try app.check();
    try expectEqual(b.strip, b.group.widget.rect.h);
    // It must not grow back with the window.
    window.widget().resize(.init(0, 0, 300, 100));
    try app.check();
    try expectRect(0, 0, 300, b.strip, &b.group.widget);
    try expectRect(20, 5, 50, 20, inside);
    try expect(b.setOpen(true));
    try app.check();
    try expectRect(0, 0, 300, 30, &b.group.widget);
    try expectRect(20, 5, 50, 20, inside);
    try expectEqual(30, (try b.group.widget.measure()).h);
}

test "a bar with coordinates keeps the size it was made for" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const packed_bar: *flitz.BarGroup = try .create(&p.group, .init(0, 0, 200, 30), "One");
    const upright: *flitz.BarGroup = try .create(&p.group, .init(0, 0, 40, 50), "Two");
    try p.pack(.left, upright);
    const below: *flitz.BarGroup = try .create(&window.group, .init(0, 0, 150, 26), "Three");
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(below) }), .{ .border = 0, .spacing = 0 });
    try window.show();
    try app.check();
    const before = try window.widget().measure();
    try expectEqual(200, before.w);
    window.widget().resize(.init(0, 0, 500, 300));
    try app.check();
    for ([_]*flitz.BarGroup{ packed_bar, upright, below }) |b| {
        const size = try b.group.widget.measure();
        try expect(b.setOpen(false));
        try app.check();
        try expect(b.setOpen(true));
        try app.check();
        const after = try b.group.widget.measure();
        try expectEqual(size.w, after.w);
        try expectEqual(size.h, after.h);
    }
    const after = try window.widget().measure();
    try expectEqual(before.w, after.w);
    try expectEqual(before.h, after.h);
    window.widget().resize(.init(0, 0, 210, 120));
    try app.check();
    try expectRect(0, 0, 210, 30, &packed_bar.group.widget);
    try expectRect(0, 30, 40, 64, &upright.group.widget);
    // The label is a tooltip while there is no room for it.
    _ = upright.setOpen(false);
    try expectText("Two", upright.group.widget.tooltip);
    _ = upright.setOpen(true);
    try expectText("", upright.group.widget.tooltip);
}

test "status bar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const bar: *flitz.StatusBar = try .create(&window.group, .{});
    try window.group.setLayout(layout.column(&.{fixed(bar)}), .{ .border = 0 });
    try window.show();
    try app.check();
    const size = window.widget().rect;
    const h: u32 = @intCast(size.h);
    const w: u32 = @intCast(size.w);
    try expectEqual(null, firstInk(window, 2, w - 2, 3, h - 3));
    try bar.set(.right, "{d}%", .{50});
    try app.check();
    try expectText("50%", bar.text(.right));
    try expect(w / 2 < firstInk(window, 2, w - 2, 3, h - 3).?);
    // It keeps its size with a text that is too long, and shows the right one.
    try bar.set(.left, "a text that is a lot longer than there is room for it", .{});
    try app.check();
    try expect(size.eql(window.widget().rect));
    try expect(firstInk(window, 2, w - 2, 3, h - 3).? < 12);
    try bar.set(.left, "", .{});
    try bar.set(.right, "", .{});
    try bar.set(.center, "x", .{});
    try app.check();
    try expect(@abs(@as(i32, @intCast(firstInk(window, 2, w - 2, 3, h - 3).?)) - @divTrunc(size.w, 2)) < 6);
}

const FindTest = struct {
    s: Setup,
    window: *flitz.Window,
    d: *flitz.TextDisplay,
    b: *flitz.FindBar,

    fn start(x: *FindTest, text: []const u8) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(600, 300, "test");
        errdefer x.window.destroy();
        x.d = try .createEditor(&x.window.group, .{}, "");
        try x.d.setText(text);
        x.b = try .create(&x.window.group, .{}, x.d);
        try x.window.group.setLayout(flitz.layout.column(&.{ grow(x.d), fixed(x.b) }), .{});
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.d.group.widget.takeFocus();
        try app.check();
    }

    fn end(x: *FindTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn key(x: *FindTest, k: flitz.event.Key, held: Held) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = k, .down = true, .modifiers = held } });
        try app.check();
    }

    fn expectAt(x: *FindTest, at: usize, end_: usize, count: []const u8) !void {
        try expectEqual(@as([2]usize, .{ at, end_ }), .{ x.d.mark, x.d.cursor });
        try expectText(count, x.b.count.label);
    }
};

test "a bar that finds" {
    var x: FindTest = undefined;
    try x.start("one two One three\none tone");
    defer x.end();
    const b = x.b;
    try expect(!b.group.widget.visible());
    // From the cursor on, while the user types.
    x.d.select(5, 5);
    try b.open(false);
    try expect(b.field.widget.isFocused() and !b.replacement.widget.visible());
    try expect(b.next.widget.flags.inactive);
    try typeText(&x.s, x.window, "o");
    try x.expectAt(6, 7, "2 of 5");
    try typeText(&x.s, x.window, "n");
    try x.expectAt(8, 10, "2 of 4");
    try x.key(.backspace, .{});
    try x.expectAt(6, 7, "2 of 5");
    try typeText(&x.s, x.window, "ne");
    try x.expectAt(8, 11, "2 of 4");
    // Around the end, and back.
    for ([_]usize{ 18, 23, 0 }, [_][]const u8{ "3 of 4", "4 of 4", "1 of 4" }) |at, count| {
        try x.key(.enter, .{});
        try x.expectAt(at, at + 3, count);
    }
    try x.key(.enter, .{ .shift = true });
    try x.expectAt(23, 26, "4 of 4");
    try x.key(.f3, .{ .shift = true });
    try x.expectAt(18, 21, "3 of 4");
    // Large letters are others then, and it stays at the one that it has.
    b.match_case.widget.flags.state = true;
    b.match_case.widget.doCallback();
    try x.expectAt(18, 21, "2 of 3");
    // Nothing.
    try typeText(&x.s, x.window, "x");
    try x.expectAt(18, 18, "Not found");
    try expectEqual(.red, b.field.widget.style.get(.text_color));
    try x.key(.backspace, .{});
    try x.expectAt(18, 21, "2 of 3");
    try expect(b.field.widget.style.get(.text_color) != .red);
    // The keys also work in the text, where the number could be wrong soon.
    _ = x.d.group.widget.takeFocus();
    try expectText("", b.count.label);
    try x.key(.f3, .{});
    try x.expectAt(23, 26, "3 of 3");
    // This closes it, and does not undo what was typed.
    _ = b.field.widget.takeFocus();
    try x.key(.escape, .{});
    try expect(!b.group.widget.visible() and x.d.group.widget.isFocused());
    try expectText("one", b.field.text());
    try x.key(.f3, .{});
    try expectEqual(26, x.d.cursor);
    // What is selected, but not several lines.
    x.d.select(7, 4);
    try b.open(false);
    try x.expectAt(4, 7, "1 of 1");
    try expectText("two", b.field.text());
    x.d.select(20, 12);
    try b.open(false);
    try expectText("two", b.field.text());
    // Without a text.
    try b.setDisplay(null);
    try expect(b.next.widget.flags.inactive);
    try expect(!try b.find(.next));
    try b.open(true);
    b.close();
}

test "a bar that replaces" {
    var x: FindTest = undefined;
    try x.start("a b a b aa");
    defer x.end();
    const b = x.b;
    try b.open(true);
    try expect(b.replacement.widget.visible());
    try typeText(&x.s, x.window, "a");
    try x.expectAt(0, 1, "1 of 4");
    try x.key(.tab, .{});
    try expect(b.replacement.widget.isFocused());
    // What it is replaced with is not found again.
    try typeText(&x.s, x.window, "aa");
    try x.key(.enter, .{});
    try expectText("aa b a b aa", x.d.text());
    try x.expectAt(5, 6, "3 of 5");
    // The first time only finds one, if the user has gone somewhere else.
    x.d.select(3, 3);
    try b.replace();
    try expectText("aa b a b aa", x.d.text());
    try x.expectAt(5, 6, "3 of 5");
    // All of them at once, and undone at once.
    try expectEqual(5, try b.replaceAll());
    try expectText("aaaa b aa b aaaa", x.d.text());
    try expectText("5 replaced", b.count.label);
    _ = try x.d.buffer.undo();
    try expectText("aa b a b aa", x.d.text());
    _ = try x.d.buffer.undo();
    try expectText("a b a b aa", x.d.text());
    try b.replacement.setText("");
    try expectEqual(4, try b.replaceAll());
    try expectText(" b  b ", x.d.text());
    try expectEqual(0, try b.replaceAll());
    try expectText("Not found", b.count.label);
    // Only in an editor.
    x.d.editable = false;
    try b.open(true);
    try expect(!b.replacement.widget.visible());
    try b.field.setText("b");
    try b.replace();
    try expectEqual(0, try b.replaceAll());
    try expectText(" b  b ", x.d.text());
}

test "a bar does not count without an end" {
    var x: FindTest = undefined;
    try x.start(&@as([1500]u8, @splat('x')));
    defer x.end();
    try x.b.open(false);
    try typeText(&x.s, x.window, "x");
    try x.expectAt(0, 1, "1 of 1000+");
    x.d.select(1300, 1300);
    _ = try x.b.find(.next);
    try x.expectAt(1300, 1301, "1000+ found");
}

const Tools = struct {
    s: Setup,
    window: *flitz.Window,
    bar: *flitz.ToolBar,
    buttons: [5]*flitz.Button,
    keys: []const flitz.event.Key = &.{},
    rows: usize = 0,

    /// Two buttons, a line, a check button, and two radio buttons.
    fn start(t: *Tools) !void {
        try t.s.start();
        t.keys = &.{};
        t.window = try .create(0, 0, "test");
        t.bar = try .create(&t.window.group, .{});
        const g = &t.bar.group;
        t.buttons[0] = try .createHighlight(g, .{}, "&New");
        t.buttons[1] = try .createHighlight(g, .{}, "&Open");
        _ = try flitz.Divider.create(g);
        t.buttons[2] = try .createCheck(g, .{}, "&Grid");
        t.buttons[3] = try .createRadio(g, .{}, "&Left");
        t.buttons[4] = try .createRadio(g, .{}, "&Right");
        for (t.buttons) |b| b.widget.setCallback(countCall, null);
        shared.calls = 0;
        try t.window.group.setLayout(flitz.layout.column(&.{ flitz.layout.fixed(t.bar), flitz.layout.grow(flitz.layout.space) }), .{ .border = 0 });
    }
    fn width(t: *Tools, w: i32) !void {
        const r = t.window.widget().rect;
        t.window.widget().resize(.init(r.x, r.y, w, r.h));
        try app.check();
    }
    fn expectRoom(t: *Tools, wanted: [5]bool) !void {
        for (t.buttons, wanted) |b, on| try expectEqual(on, flitz.ToolBar.hasRoom(&b.widget));
    }
    /// Opens the menu and presses the keys in it.
    fn choose(t: *Tools, keys: []const flitz.event.Key) !void {
        t.keys = keys;
        try app.addTimeout(0, .{ .function = answer, .data = t });
        const r = t.bar.more.widget().rect;
        try t.s.headless.click(t.window, r.x + 5, r.y + 5);
        try app.check();
    }
    fn answer(data: ?*anyopaque) void {
        const t: *Tools = @ptrCast(@alignCast(data.?));
        t.rows = t.bar.more.group.children.items.len;
        for (t.keys) |key| press(&t.s, t.window, key, "") catch unreachable;
    }
};

test "a bar with tools that have no room" {
    var t: Tools = undefined;
    try t.start();
    defer flitz.deinit();
    defer t.window.destroy();
    const least = try t.bar.group.widget.measure();
    try t.window.show();
    try app.check();
    // The window may be small, and nothing has room.
    try expectEqual(least.w, t.window.known_limits.min_w);
    try t.expectRoom(@splat(false));
    try expect(flitz.ToolBar.hasRoom(t.bar.more.widget()));

    try t.width(600);
    try t.expectRoom(@splat(true));
    try expect(!flitz.ToolBar.hasRoom(t.bar.more.widget()));
    try expectEqual(least, try t.bar.group.widget.measure());
    // Exactly enough, and one less.
    const last = t.buttons[4].widget.rect;
    try t.width(last.right() + t.bar.border);
    try t.expectRoom(@splat(true));
    try t.width(last.right() + t.bar.border - 1);
    try expect(!flitz.ToolBar.hasRoom(&t.buttons[4].widget));
    const more = t.bar.more.widget().rect;
    try expectEqual(last.right() - 1, more.right());
    for (t.buttons) |b| if (flitz.ToolBar.hasRoom(&b.widget)) try expect(b.widget.rect.right() <= more.x);

    // The tab key leaves out those in the menu, and one that goes there loses the focus.
    const narrow = t.buttons[1].widget.rect.right() + 40;
    try expect(t.buttons[3].widget.takeFocus());
    try t.width(narrow);
    try t.expectRoom(.{ true, true, false, false, false });
    try expect(app.focus() == null or !t.buttons[3].widget.isFocused());
    try t.s.headless.post(t.window, .focus_in);
    try app.check();
    // The arrow comes after the buttons. The window has nothing else.
    try expectEqual(t.bar.more.widget(), t.bar.group.children.getLast());
    try expect(t.buttons[0].widget.takeFocus());
    for ([_]*flitz.Widget{ &t.buttons[1].widget, t.bar.more.widget(), &t.buttons[0].widget }) |next| {
        try press(&t.s, t.window, .tab, "");
        try expect(next.isFocused());
    }

    // The line before the first of them is not in the menu.
    try t.choose(&.{ .down, .enter });
    try expectEqual(3, t.rows);
    try expect(t.buttons[2].value());
    try expectEqual(1, shared.calls);
    try t.choose(&.{ .down, .down, .down, .enter });
    try expect(t.buttons[4].value() and !t.buttons[3].value());
    try t.choose(&.{ .down, .down, .enter });
    try expect(!t.buttons[4].value() and t.buttons[3].value());
    try expectEqual(3, shared.calls);
    try t.choose(&.{.escape});
    try expectEqual(3, shared.calls);

    // Their shortcuts work.
    try t.s.headless.post(t.window, .{ .key = .{ .key = .char('g'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(!t.buttons[2].value());

    // One that the program hides is nowhere, also not after there is room again.
    t.buttons[3].widget.hide();
    t.buttons[4].widget.deactivate();
    try app.check();
    try t.choose(&.{ .down, .down, .enter });
    try expectEqual(2, t.rows);
    try expect(!t.buttons[4].value());
    try t.width(600);
    try expect(!t.buttons[3].widget.visible());
    t.buttons[3].widget.show();
    try app.check();
    try t.expectRoom(@splat(true));
}

test "a bar with tools and what else can be in it" {
    var t: Tools = undefined;
    try t.start();
    defer flitz.deinit();
    defer t.window.destroy();
    try t.window.show();
    // A field cannot be in the menu, and gets no focus while it has no room.
    const field: *flitz.Input = try .create(&t.bar.group, .{}, "&Size:");
    try t.width(120);
    const alt_s: flitz.platform.Incoming = .{ .key = .{ .key = .char('s'), .down = true, .modifiers = .{ .alt = true } } };
    try t.s.headless.post(t.window, alt_s);
    try app.check();
    try expect(!field.widget.isFocused());
    try t.choose(&.{.escape});
    const rows = t.rows;
    // One is destroyed while it has no room.
    t.buttons[4].widget.destroy();
    try app.check();
    try t.choose(&.{.escape});
    try expectEqual(rows - 1, t.rows);
    try t.width(700);
    // The label is beside it.
    try expect(t.buttons[3].widget.rect.right() + 20 < field.widget.rect.x);
    try t.s.headless.post(t.window, alt_s);
    try app.check();
    try expect(field.widget.isFocused());

    // From outside the tab key goes to the first button, and back from there to the arrow.
    const outside: *flitz.Button = try .create(&t.window.group, .{}, "Outside");
    try t.width(150);
    try t.s.headless.post(t.window, .focus_in);
    try app.check();
    try expect(outside.widget.takeFocus());
    try press(&t.s, t.window, .tab, "");
    try expect(t.buttons[0].widget.isFocused());
    try expect(outside.widget.takeFocus());
    try t.s.headless.post(t.window, .{ .key = .{ .key = .tab, .down = true, .modifiers = .{ .shift = true } } });
    try app.check();
    try expect(t.bar.more.widget().isFocused());

    // From right to left the arrow is at the left.
    app.right_to_left = true;
    defer app.right_to_left = false;
    t.bar.group.widget.relayout();
    try t.width(150);
    try expectEqual(t.bar.border, t.bar.more.widget().rect.x);
    try expectEqual(150 - t.bar.border, t.buttons[0].widget.rect.right());

    // An upright one.
    app.right_to_left = false;
    const upright: *flitz.ToolBar = try .create(&t.window.group, .{});
    upright.group.widget.side = .left;
    for (0..4) |_| _ = try flitz.Button.create(&upright.group, .{}, "Tool");
    upright.group.widget.resize(.init(0, 40, 60, 70));
    try upright.group.widget.layout();
    const all = upright.group.children.items;
    try expect(flitz.ToolBar.hasRoom(all[0]) and !flitz.ToolBar.hasRoom(all[3]));
    try expectEqual(70 - upright.border, all[4].rect.bottom());
    try expect(all[0].rect.bottom() <= all[4].rect.y);
}

test "a tool in the menu destroys the bar" {
    var t: Tools = undefined;
    try t.start();
    defer flitz.deinit();
    defer t.window.destroy();
    try t.window.show();
    try t.width(100);
    for (t.buttons) |b| b.widget.setCallback(destroyOther, &t.bar.group.widget);
    try t.choose(&.{ .down, .enter });
    try expectEqual(0, t.window.group.children.items.len);
}

test "a bar that tells something" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const bar: *flitz.MessageBar = try .create(&window.group, .{});
    const field: *flitz.Input = try .create(&window.group, .{}, "");
    field.columns = 60;
    try window.group.setLayout(flitz.layout.column(&.{ flitz.layout.fixed(bar), flitz.layout.fixed(field), flitz.layout.grow(flitz.layout.space) }), .{});
    const w = &bar.group.widget;
    shared.calls = 0;
    w.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(!bar.isOpen());
    window.widget().resize(.init(0, 0, window.widget().rect.w, 200));
    try app.check();
    const before = window.widget().rect;
    try expect(field.widget.isFocused());

    // A long one does not change the window, and nothing takes the focus. All of it is in the tooltip.
    try bar.tell(.failure, "{s} & @more", .{@as([]const u8, "A long text that has no room in the window. A long text that has no room in the window. A long text that has no room in the window. A long text that has no room.")});
    try app.check();
    try expect(bar.isOpen());
    try expectEqual(before, window.widget().rect);
    try expect(field.widget.isFocused());
    // The text as it is, of which a tooltip would take these for codes.
    try expect(std.mem.endsWith(u8, bar.text, "room. & @more"));
    try expect(std.mem.endsWith(u8, w.tooltip, "room. && @@more"));
    try expect(w.rect.bottom() < field.widget.rect.y);
    try bar.tell(.message, "Short", .{});
    try app.check();
    try testing.expectEqualStrings("", w.tooltip);
    try expectEqual(0, shared.calls);

    // The buttons.
    try bar.open("Deleted", .{ .buttons = &.{ "&Undo", "&More" } });
    try app.check();
    const more = bar.buttons[1].widget.rect;
    try expect(bar.buttons[0].widget.rect.right() < more.x and more.right() < bar.close_button.widget.rect.x);
    try expect(!bar.buttons[2].widget.visible());
    try s.headless.click(window, w.rect.x + more.x + 5, w.rect.y + more.y + 5);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(1, bar.chosen);
    try expect(!bar.isOpen());
    try expectEqual(before, window.widget().rect);

    // The letter of a button that is not there any more does nothing.
    try bar.open("Deleted", .{ .buttons = &.{"Undo"} });
    try s.headless.post(window, .{ .key = .{ .key = .char('m'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(bar.isOpen());
    try expectEqual(1, shared.calls);

    // The tooltip of the old text goes away with it.
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    try bar.tell(.warning, "{s}", .{"One that is too long for this window. " ++ "One that is too long for this window. " ++ "One that is too long for this window. "});
    try app.check();
    try moveTo(&s, window, w.rect.x + 40, w.rect.y + 8);
    try testing.expectEqualStrings(bar.text, flitz.Tooltip.shown().?.widget().label);
    try bar.tell(.message, "Short", .{});
    try app.check();
    try expectEqual(null, flitz.Tooltip.shown());
    flitz.Tooltip.delay = saved;

    // The escape key, and then the focus goes back.
    try bar.open("Deleted", .{ .buttons = &.{"Undo"} });
    try app.check();
    try expect(bar.buttons[0].widget.takeFocus());
    // Another one while the focus is in it.
    try bar.open("Saved", .{});
    try expect(bar.close_button.widget.isFocused());
    try press(&s, window, .escape, "");
    try app.check();
    try expectEqual(2, shared.calls);
    try expectEqual(null, bar.chosen);
    try expect(!bar.isOpen() and field.widget.isFocused());

    // It closes by itself, but not while the mouse is on it.
    try moveTo(&s, window, 5, 190);
    try bar.open("Saved", .{ .seconds = 0 });
    try app.check();
    try app.check();
    try expect(!bar.isOpen());
    try expectEqual(3, shared.calls);
    try bar.open("Saved", .{});
    try app.check();
    try moveTo(&s, window, w.rect.x + 30, w.rect.y + 8);
    try expect(w.containsOptional(app.belowMouse()));
    try bar.open("Saved", .{ .seconds = 0 });
    try app.check();
    try app.check();
    try expect(bar.isOpen());
    bar.close();
    try expectEqual(3, shared.calls);
    // Another one without a time stays.
    try moveTo(&s, window, 5, 190);
    try bar.open("Saved", .{ .seconds = 0 });
    try bar.open("Saved", .{});
    try app.check();
    try expect(bar.isOpen());

    // The callback may destroy it.
    w.setCallback(destroyOther, w);
    const close = bar.close_button.widget.rect;
    try s.headless.click(window, w.rect.x + close.x + 5, w.rect.y + close.y + 5);
    try app.check();
    try expectEqual(1, window.group.children.items.len);
}

test "the letters of a find bar that is not there" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(500, 200, "test");
    defer window.destroy();
    const editor: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 60, 500, 140), "");
    const bar: *flitz.FindBar = try .create(&window.group, .init(0, 0, 500, 60), editor);
    try editor.buffer.setText("one two one");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const alt = struct {
        fn press(setup: *Setup, to: *flitz.Window, letter: u8) !void {
            try setup.headless.post(to, .{ .key = .{ .key = .char(letter), .down = true, .modifiers = .{ .alt = true } } });
            try app.check();
        }
    };
    try bar.field.setText("one");
    // Open for finding only, and closed.
    for (0..2) |i| {
        if (i == 0) try bar.open(false) else bar.close();
        try app.check();
        try alt.press(&s, window, 'a');
        try alt.press(&s, window, 'r');
        try expectEqual(11, editor.buffer.len());
    }
    try alt.press(&s, window, 'm');
    try expect(!bar.match_case.value());
    // They work when it is there.
    try bar.open(true);
    try app.check();
    try alt.press(&s, window, 'm');
    try expect(bar.match_case.value());
    try alt.press(&s, window, 'a');
    try expectEqual(5, editor.buffer.len());
}

test "a message that is too long keeps its beginning" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    defer app.right_to_left = false;
    const window: *flitz.Window = try .create(260, 40, "test");
    defer window.destroy();
    const bar: *flitz.MessageBar = try .create(&window.group, .init(0, 0, 260, 40));
    try window.show();
    const latin = "The beginning of a text that is too long for this " ++ "small window, and has ";
    const hebrew = "\u{5d0}\u{5d1}\u{5d2}\u{5d3} \u{5d4}\u{5d5}\u{5d6}\u{5d7} " ++ "\u{5d8}\u{5d9}\u{5db}\u{5dc} \u{5de}\u{5e0}\u{5e1}\u{5e2} " ++
        "\u{5d0}\u{5d1}\u{5d2}\u{5d3} \u{5d4}\u{5d5}\u{5d6}\u{5d7} " ++ "\u{5d8}\u{5d9}\u{5db}\u{5dc} \u{5de}\u{5e0}\u{5e1}\u{5e2} ";
    for ([_]bool{ false, true }) |right_to_left| {
        app.right_to_left = right_to_left;
        for ([_][]const u8{ latin, hebrew }) |start| {
            var seen: [3][]u32 = undefined;
            var n: usize = 0;
            defer for (seen[0..n]) |p| testing.allocator.free(p);
            // The last one has another beginning.
            for ([_][3][]const u8{ .{ "", start, "one end" }, .{ "", start, "quite another end here" }, .{ if (start.ptr == latin.ptr) "Not " else "\u{5ea}\u{5ea}\u{5ea} ", start, "one end" } }) |parts| {
                try bar.tell(.message, "{s}{s}{s}", .{ parts[0], parts[1], parts[2] });
                try app.check();
                try expect(0 < bar.group.widget.tooltip.len);
                seen[n] = try testing.allocator.dupe(u32, window.surface.pixels);
                n += 1;
            }
            try testing.expectEqualSlices(u32, seen[0], seen[1]);
            try expect(!std.mem.eql(u32, seen[0], seen[2]));
        }
    }
}

test "what is not from the program has no codes in a tooltip" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const told: *flitz.MessageBar = try .create(&window.group, .init(0, 0, 200, 40));
    const side: *flitz.BarGroup = try .create(&window.group, .init(0, 50, 100, 150), "R&D @b; x");
    side.group.widget.side = .left;
    try window.show();
    for ([_][2][]const u8{
        .{ "kim@bbc could not be asked about R&D, and nobody else is there now", "kim@@bbc could not be asked about R&&D, and nobody else is there now" },
        .{ "Another @i; text that is much too long for a window of this width", "Another @@i; text that is much too long for a window of this width" },
    }) |texts| {
        try told.open(texts[0], .{});
        try app.check();
        try moveTo(&s, window, 60, 20);
        try expectText(texts[1], tipText().?);
        try moveTo(&s, window, 190, 190);
    }
    // One that has room needs none.
    try told.open("a@b", .{});
    try app.check();
    try moveTo(&s, window, 60, 20);
    try expectEqual(null, tipText());

    // A closed bar shows its label, with codes only if the label has them, too.
    const at = side.group.widget.rect;
    for ([_]bool{ false, true }) |raw| {
        side.group.widget.flags.raw_label = raw;
        _ = side.setOpen(false);
        try app.check();
        try moveTo(&s, window, at.x + 3, at.y + 40);
        try expectText(if (raw) "R&&D @@b; x" else "R&D @b; x", tipText().?);
        try moveTo(&s, window, 190, 190);
        _ = side.setOpen(true);
        try app.check();
    }
    // Its own hint is from the program.
    side.group.widget.tooltip = "@b;own";
    _ = side.setOpen(false);
    try app.check();
    try moveTo(&s, window, at.x + 3, at.y + 40);
    try expectText("@b;own", tipText().?);
}

test "a tool without a label is in the menu with the text of its hint" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(12, 40, "test");
    defer window.destroy();
    const bar: *flitz.ToolBar = try .create(&window.group, .init(0, 0, 12, 30));
    for ([_][]const u8{ "", "" }, [_][]const u8{ "Save @b;all@n; && close\nCtrl+W", "kim@@bbc" }) |label, hint| {
        const b: *flitz.Button = try .create(&bar.group, .init(0, 0, 100, 24), label);
        b.widget.tooltip = hint;
    }
    try window.show();
    try app.check();
    const fills = bar.more.fills.?;
    fills.function(bar.more.widget(), fills.data);
    const rows = bar.more.group.children.items;
    try expectEqual(2, rows.len);
    for (rows, [_][]const u8{ "Save all & close Ctrl+W", "kim@bbc" }) |row, wanted| {
        try expect(row.flags.raw_label);
        try expectText(wanted, row.label);
    }
}

test "a closed upright bar gets another label" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const side: *flitz.BarGroup = try .create(&window.group, .init(0, 50, 100, 150), "");
    side.group.widget.side = .left;
    try side.group.widget.copyLabel("Old label");
    try window.show();
    _ = side.setOpen(false);
    try side.group.widget.copyLabel("New");
    try app.check();
    try moveTo(&s, window, 3, 100);
    try expectText("New", tipText().?);
}
