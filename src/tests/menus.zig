// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Menus, panels at a button, and finding commands.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const day = helpers.day;
const hold = helpers.hold;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const tipText = helpers.tipText;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const Typist = shared.Typist;
const MenuTest = shared.MenuTest;
const closeAll = shared.closeAll;
const composeText = shared.composeText;
const layout = flitz.layout;
const fixed = layout.fixed;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;

test "menu bar" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try expectEqual(2, m.menu.group.children.items.len);
    const file = m.menu.barItem(0);
    const edit = m.menu.barItem(1);
    try expect(edit.x == file.right());
    const inside_edit = edit.x + 10;

    // Hold the button down all the way.
    try m.mouse(file.x + 5, 10, true);
    try m.mouse(inside_edit, 10, null);
    try m.mouse(inside_edit, 24 + 24, false);
    try app.check();
    try expectEqual(1, shared.calls);
    try expect(m.wrap.flags.state);
    try expectEqual(m.wrap, m.menu.current().?);
    // Everything is as before.
    try expectEqual(1, app.windows.items.len);
    try expectEqual(null, app.modal());
    try expect(!m.s.headless.grabbed);

    // One click opens, another chooses.
    try m.s.headless.click(m.window, file.x + 5, 10);
    try m.s.headless.click(m.window, file.x + 10, 24 + 8);
    try app.check();
    try expectEqual(2, shared.calls);
    // Clicking the title twice, or elsewhere, chooses nothing.
    for ([_][2]i32{ .{ file.x + 5, 10 }, .{ 200, 150 } }) |at| {
        try m.s.headless.click(m.window, file.x + 5, 10);
        try m.s.headless.click(m.window, at[0], at[1]);
        try app.check();
        try expectEqual(1, app.windows.items.len);
    }
    try expectEqual(2, shared.calls);

    // Keys: ctrl+O, and alt+E down down down right enter.
    try m.key(.char('o'), ctrl);
    try app.check();
    try expectEqual(3, shared.calls);
    try m.key(.char('e'), .{ .alt = true });
    for ([_]flitz.event.Key{ .down, .down, .down, .right, .enter }) |k| try m.key(k, .{});
    try app.check();
    try expectEqual(4, shared.calls);
    try expectEqual(m.deep, m.menu.current().?);
    // Letters.
    try m.key(.char('e'), .{ .alt = true });
    try m.post(.{ .key = .{ .key = .char('w'), .down = true, .text = "w" } });
    try app.check();
    try expectEqual(5, shared.calls);
    try expect(!m.wrap.flags.state);
    try m.key(.char('f'), .{ .alt = true });
    try m.key(.escape, .{});
    try app.check();
    try expect(m.window.isShown());
}

test "a menu closes when the grab is lost" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try m.key(.char('e'), .{ .alt = true });
    try m.key(.down, .{});
    try m.post(.focus_out);
    try m.post(.grab_lost);
    try app.check();
    try expectEqual(1, app.windows.items.len);
    try expect(!m.s.headless.grabbed);
    try expectEqual(0, shared.calls);
    // Means nothing without a menu.
    try m.post(.grab_lost);
    try app.check();
    try expect(m.window.isShown());
}

test "choice" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const choice: *flitz.Menu = try .create(.choice, &window.group, .init(100, 100, 100, 24), "Pick");
    choice.widget().setCallback(countCall, null);
    for ([_][]const u8{ "One", "Two", "Three" }) |name| _ = try choice.add(name, null, null);
    try expectEqual(0, choice.value().?);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.down, .{});
    try expectEqual(1, choice.value().?);
    try expectEqual(1, shared.calls);
    // The current item is over the choice, so the next is below it.
    try s.headless.click(window, 110, 112);
    try s.headless.click(window, 110, 112 + 18);
    try app.check();
    try expectEqual(2, choice.value().?);
    try expectEqual(2, shared.calls);
    try s.headless.click(window, 110, 112);
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true } });
    try app.check();
    try expectEqual(2, choice.value().?);
    try expectEqual(2, shared.calls);

    // Opened with a key: the system then tells that the mouse is elsewhere, which is no reason to go away from the item.
    // If the user really moves it, that counts, also when it comes into the menu.
    for ([_]enum { stays, moves, comes_in }{ .stays, .moves, .comes_in }, [_]usize{ 1, 0, 2 }, 0..) |what, wanted, i| {
        choice.setValue(0);
        try expect(choice.widget().takeFocus());
        // It was elsewhere before.
        try s.headless.post(window, .pointer_leave);
        try s.headless.post(window, .{ .key = .{ .key = .space, .down = true, .text = " " } });
        try s.headless.post(window, .{ .pointer_enter = .{ .x = -50, .y = -50 - 10 * @as(i32, @intCast(i)) } });
        switch (what) {
            .stays => {},
            .moves => try s.headless.post(window, .{ .pointer_move = .{ .x = -50, .y = -90 } }),
            .comes_in => {
                try s.headless.post(window, .pointer_leave);
                try s.headless.post(window, .{ .pointer_enter = .{ .x = 110, .y = 112 + 2 * 18 } });
            },
        }
        if (what != .comes_in) try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
        try s.headless.post(window, .{ .key = .{ .key = .enter, .down = true } });
        try app.check();
        try expectEqual(wanted, choice.value().?);
        try expect(!s.headless.grabbed);
    }
}

test "context menu, and a callback that destroys the menu" {
    var m: MenuTest = undefined;
    try m.start(.context);
    defer m.end();
    m.open.callback.function = closeAll;
    // The left button is for others.
    try m.s.headless.click(m.window, 100, 100);
    try app.check();
    try expectEqual(1, app.windows.items.len);
    const at: flitz.platform.Incoming.Pointer = .{ .x = 100, .y = 100 };
    for ([_]bool{ true, false }) |down| try m.post(.{ .button = .{ .at = at, .button = .right, .down = down, .time_ms = 0 } });
    for ([_]flitz.event.Key{ .down, .right, .enter }) |k| try m.key(k, .{});
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(0, m.window.group.children.items.len);
}

fn destroyData(data: ?*anyopaque) void {
    const w: *flitz.Widget = @ptrCast(@alignCast(data.?));
    w.destroy();
}

test "a menu that disappears while it is open" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try app.addTimeout(0, .{ .function = destroyData, .data = m.menu.widget() });
    try m.key(.char('f'), .{ .alt = true });
    try app.check();
    try expectEqual(1, app.windows.items.len);
    try expectEqual(null, app.modal());
    try expect(!m.s.headless.grabbed);
}

var tall: struct { s: *Setup, window: *flitz.Window, top: i32, last: i32 } = undefined;
fn lookAtTall(_: ?*anyopaque) void {
    tall.top = app.windows.items[0].widget().rect.y;
    tall.s.headless.post(tall.window, .{ .key = .{ .key = .char('z'), .down = true, .text = "z" } }) catch unreachable;
    app.addTimeout(0, .{ .function = lookAgain }) catch unreachable;
}

fn lookAgain(_: ?*anyopaque) void {
    tall.last = app.windows.items[0].widget().rect.bottom();
    // At the top edge of the screen it scrolls back.
    for (0..3) |i| tall.s.headless.post(tall.window, .{ .pointer_move = .{ .x = 20 + @as(i32, @intCast(i)), .y = 0 } }) catch unreachable;
    tall.s.headless.post(tall.window, .{ .key = .{ .key = .enter, .down = true } }) catch unreachable;
}

test "a menu that is taller than the screen scrolls" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.screen_rect = .sized(300, 200);
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const m: *flitz.Menu = try .create(.button, &window.group, .init(10, 10, 100, 24), "&Menu");
    m.widget().setCallback(countCall, null);
    for (0..30) |_| _ = try m.add("item", null, null);
    // Two of them, so that the letter only selects.
    _ = try m.add("z1", null, null);
    _ = try m.add("z2", null, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    tall = .{ .s = &s, .window = window, .top = -1, .last = -1 };
    try app.addTimeout(0, .{ .function = lookAtTall });
    try s.headless.post(window, .{ .key = .{ .key = .char('m'), .down = true, .text = "m" } });
    try app.check();
    try expectEqual(0, tall.top);
    try expect(200 <= tall.last and tall.last < 240);
    try expectEqual(1, shared.calls);
    try expect(m.value().? < 30);
}

test "the title of a context menu" {
    var m: MenuTest = undefined;
    try m.start(.context);
    defer m.end();
    m.menu.widget().setLabel("Choose:");
    title_test = .{ .m = &m };
    try app.addTimeout(0, .{ .function = lookAtTitle });
    const at: flitz.platform.Incoming.Pointer = .{ .x = 100, .y = 100 };
    try m.post(.{ .button = .{ .at = at, .button = .right, .down = true, .time_ms = 0 } });
    try app.check();
    m.menu.widget().setLabel("");
    title_test.with = title_test.height;
    try app.addTimeout(0, .{ .function = lookAtTitle });
    try m.post(.{ .button = .{ .at = at, .button = .right, .down = true, .time_ms = 0 } });
    try app.check();
    try expect(title_test.height + 14 < title_test.with);
}

var title_test: struct { m: *MenuTest, height: i32 = 0, with: i32 = 0 } = undefined;
fn lookAtTitle(_: ?*anyopaque) void {
    title_test.height = app.windows.items[0].widget().rect.h;
    title_test.m.key(.escape, .{}) catch unreachable;
}

test "tapping alt opens and closes the menu bar" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    const input: *flitz.Input = try .create(&m.window.group, .init(0, 50, 100, 24), "");
    try app.check();
    try expect(input.widget.takeFocus());
    const alt: flitz.event.Modifiers = .{ .alt = true };
    const up: flitz.platform.Incoming = .{ .key = .{ .key = .left_alt, .down = false, .modifiers = alt } };
    // Something in between, so it is not a tap.
    const between = [_]flitz.platform.Incoming{
        .{ .key = .{ .key = .char('x'), .down = true, .modifiers = alt } },
        .{ .button = .{ .at = .{ .x = 200, .y = 150 }, .button = .left, .down = true, .time_ms = 0 } },
        .{ .wheel = .{ .at = .{ .x = 200, .y = 150 }, .dx = 0, .dy = 1 } },
        .pointer_leave,
        .focus_out,
    };
    for (between) |incoming| {
        try m.key(.left_alt, .{});
        try m.post(incoming);
        if (incoming == .button) try m.post(.{ .button = .{ .at = .{ .x = 200, .y = 150 }, .button = .left, .down = false, .time_ms = 0 } });
        try m.post(up);
        try app.check();
        try expectEqual(1, app.windows.items.len);
        try expect(!m.s.headless.grabbed);
    }
    try m.post(.focus_in);
    // With another modifier, and only released here.
    try m.key(.left_alt, ctrl);
    try m.post(up);
    try m.post(up);
    // Alt+E opens it, and that is all.
    try m.key(.left_alt, .{});
    try m.key(.char('e'), alt);
    try m.post(up);
    try m.key(.down, .{});
    try m.key(.down, .{});
    try m.key(.enter, .{});
    try app.check();
    try expectEqual(1, shared.calls);
    try expect(m.wrap.flags.state);
    // A tap, then with the arrow keys.
    try m.key(.left_alt, .{});
    try m.post(up);
    try m.key(.down, .{});
    try m.key(.enter, .{});
    try app.check();
    try expectEqual(2, shared.calls);
    try expectEqual(m.open, m.menu.current().?);
    try expectEqual(&input.widget, app.focus().?);
    // The second tap closes it, or nothing would end the menu here.
    for (0..2) |_| {
        try m.key(.left_alt, .{});
        try m.post(up);
    }
    try app.check();
    try expectEqual(2, shared.calls);
    try expectEqual(1, app.windows.items.len);
}

/// Looks at the tooltip while a menu is open, and closes the menu.
const HintCheck = struct {
    m: *MenuTest,
    step: usize = 0,
    seen: [4]?[]const u8 = @splat(null),
    below: bool = false,
    failed: bool = false,

    fn run(data: ?*anyopaque) void {
        const h: *HintCheck = @ptrCast(@alignCast(data.?));
        h.next() catch {
            h.failed = true;
            flitz.Popup.active.?.cancel();
        };
    }
    fn next(h: *HintCheck) !void {
        if (0 < h.step) h.seen[h.step - 1] = tipText();
        if (h.step == 1) if (flitz.Tooltip.shown()) |tip| {
            h.below = h.m.window.widget().rect.y + 24 + 20 <= tip.widget().rect.y;
        };
        const x = h.m.menu.barItem(0).x + 10;
        switch (h.step) {
            0 => try h.m.mouse(x, 24 + 8, null),
            1 => try h.m.mouse(x, 24 + 30, null),
            2 => try h.m.mouse(x + 1, 24 + 8, null),
            3 => try h.m.mouse(250, 190, null),
            else => return h.m.key(.escape, .{}),
        }
        h.step += 1;
        try app.addTimeout(0.02, .{ .function = run, .data = h });
    }
};

test "tooltips in an open menu" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    m.open.tooltip = "opens a file";
    var h: HintCheck = .{ .m = &m };
    try app.addTimeout(0.01, .{ .function = HintCheck.run, .data = &h });
    try m.s.headless.click(m.window, m.menu.barItem(0).x + 5, 10);
    try app.check();
    while (app.modal() != null) try app.wait(0.05);
    try expect(!h.failed);
    try expectText("opens a file", h.seen[0].?);
    try expect(h.below);
    try expectEqual(null, h.seen[1]);
    try expect(h.seen[2] != null);
    try expectEqual(null, h.seen[3]);
    try expectEqual(null, flitz.Tooltip.shown());
    try expectEqual(1, app.windows.items.len);
}

var other_calls: u32 = 0;
fn countOther(_: *flitz.Widget, _: ?*anyopaque) void {
    other_calls += 1;
}

fn destroySplit(_: *flitz.Widget, data: ?*anyopaque) void {
    const b: *flitz.SplitButton = @ptrCast(@alignCast(data.?));
    b.group.widget.destroy();
}

test "button with a menu" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.SplitButton = try .create(&window.group, .init(50, 10, 120, 24), "&Save");
    b.group.widget.setCallback(countCall, null);
    shared.calls = 0;
    other_calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const arrow = &b.menu.group.widget;
    try expectEqual(b.button.widget.rect.right(), arrow.rect.x);
    try expectEqual(120, arrow.rect.right());
    // Nothing is in the menu.
    try s.headless.click(window, 160, 20);
    try app.check();
    try expectEqual(0, shared.calls);
    _ = try b.menu.add("Save a &copy", null, .{ .function = countOther });
    _ = try b.menu.add("&Remove", null, .{ .function = destroySplit, .data = b });
    try s.headless.click(window, 60, 20);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(0, other_calls);
    // The menu is below all of it.
    try s.headless.click(window, 160, 20);
    try s.headless.click(window, 60, 34 + 9);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(1, other_calls);
    // The keys: one stop for both of them.
    try expect(b.group.widget.takeFocus() and b.button.widget.isFocused());
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try press(&s, window, .enter, "");
    try expectEqual(2, other_calls);
    try press(&s, window, .space, " ");
    try expectEqual(2, shared.calls);
    try hold(&s, window, .char('s'), .{ .alt = true });
    try expectEqual(3, shared.calls);
    // Higher than it has to be, and from right to left.
    const width = arrow.rect.w;
    b.group.widget.resize(.init(50, 10, 120, 60));
    app.right_to_left = true;
    defer app.right_to_left = false;
    try app.check();
    try expectEqual(width, arrow.rect.w);
    try expectEqual(0, arrow.rect.x);
    // What is in the menu may destroy it.
    try s.headless.click(window, 60, 40);
    try s.headless.click(window, 150, 70 + 27);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
    try expectEqual(3, shared.calls);
    const second: *flitz.SplitButton = try .create(&window.group, .init(50, 10, 120, 24), "Save");
    second.group.widget.setCallback(destroySplit, second);
    try app.check();
    try s.headless.click(window, 160, 20);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
}

const PopoverTest = struct {
    s: Setup,
    window: *flitz.Window,
    before: *flitz.Input,
    p: *flitz.Popover,
    other: *flitz.Button,
    name: *flitz.Input,
    all: *flitz.Suggestions,
    choice: *flitz.ComboBox,
    done: *flitz.Button,

    var others: u32 = 0;
    fn countElsewhere(_: *flitz.Widget, _: ?*anyopaque) void {
        others += 1;
    }

    fn start(x: *PopoverTest, scale: f32, rtl: bool) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.s.headless.scale = scale;
        app.right_to_left = rtl;
        x.window = try .create(300, 200, "test");
        errdefer x.window.destroy();
        x.window.widget().rect = .init(100, 50, 300, 200);
        x.window.placed = true;
        const g = &x.window.group;
        x.before = try .create(g, .init(10, 10, 80, 24), "");
        x.p = try .create(g, .init(100, 50, 90, 24), "&Filter");
        x.p.group.widget.setCallback(countCall, null);
        x.other = try .create(g, .init(200, 150, 80, 24), "&Other");
        x.other.widget.setCallback(countElsewhere, null);
        const inside = x.p.inside;
        x.name = try .create(inside, .{}, "");
        x.all = try .create(x.name, &.{ "Berlin", "Bern" });
        x.choice = try .create(inside, .{}, "");
        try x.choice.add("One");
        try x.choice.add("Two");
        x.done = try .create(inside, .{}, "&Done");
        try inside.setLayout(layout.column(&.{ fixed(x.name), fixed(x.choice), fixed(x.done) }), .{ .border = 6 });
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.before.widget.takeFocus());
        shared.calls = 0;
        others = 0;
    }
    fn end(x: *PopoverTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn click(x: *PopoverTest, w: *flitz.Widget) !void {
        var at = [2]i32{ @divTrunc(w.rect.w, 2), @divTrunc(w.rect.h, 2) };
        var v = w;
        while (v.parentWidget()) |parent| : (v = parent) at = .{ at[0] + v.rect.x, at[1] + v.rect.y };
        try single(&x.s, v.asWindow().?, at[0], at[1], .{});
    }
    fn open(x: *PopoverTest) !void {
        try x.click(&x.p.button.widget);
        try x.expectOpen(true);
    }
    fn expectOpen(x: *PopoverTest, on: bool) !void {
        const window = &x.p.panel.window;
        try expect(x.p.isOpen() == on and window.isShown() == on and x.p.button.value() == on);
        try expect((app.modal() == window.widget()) == on);
        if (on) try expect(window.widget().containsOptional(app.focus()));
    }
};

test "a button with a panel" {
    for ([_]f32{ 1, 1.5, 2 }, [_]bool{ false, true, false }) |scale, rtl| {
        var x: PopoverTest = undefined;
        try x.start(scale, rtl);
        defer x.end();
        const panel = x.p.panel.window.widget();
        try x.open();
        const size = try panel.measure();
        const button = x.p.group.widget.rect.moved(100, 50);
        try expectEqual(flitz.Rectangle.init(if (rtl) button.right() - size.w else button.x, button.bottom(), size.w, size.h), panel.rect);
        try expect(x.name.widget.isFocused());

        // The keys come to the other window, as the system gives none to this one.
        try typeText(&x.s, x.window, "xy");
        try expectText("xy", x.name.text());
        try expectText("", x.before.text());
        try x.click(&x.name.widget);
        try x.expectOpen(true);
        // So do the shortcuts, but not those outside, and the tab key stays inside.
        x.done.widget.setCallback(PopoverTest.countElsewhere, null);
        try hold(&x.s, x.window, @fromBackingInt('o'), .{ .alt = true });
        try expectEqual(0, PopoverTest.others);
        try hold(&x.s, x.window, @fromBackingInt('d'), .{ .alt = true });
        try expectEqual(1, PopoverTest.others);
        for (0..5) |_| {
            try press(&x.s, x.window, .tab, "\t");
            try x.expectOpen(true);
        }
        try expectEqual(0, shared.calls);

        // Escape closes it, and only it. The focus comes back.
        _ = x.done.widget.takeFocus();
        try press(&x.s, x.window, .escape, "");
        try x.expectOpen(false);
        try expect(x.window.isShown() and x.before.widget.isFocused());
        try expectEqual(1, shared.calls);

        // From a field that takes back first what was typed, and only the panel's own if nothing was.
        try x.name.setText("");
        try x.open();
        // The last one that had the focus in there has it again.
        try expect(x.done.widget.isFocused() and x.name.widget.takeFocus());
        try typeText(&x.s, x.window, "xy");
        try press(&x.s, x.window, .escape, "");
        try expectText("", x.name.text());
        try x.expectOpen(true);
        try press(&x.s, x.window, .escape, "");
        try x.expectOpen(false);
        try expectEqual(2, shared.calls);
        try x.name.setText("");
        try x.open();
        try press(&x.s, x.window, .escape, "");
        try x.expectOpen(false);
        try expectEqual(3, shared.calls);
        shared.calls = 1;

        // The lists of its widgets take all events, and give them back.
        const date: *flitz.DateInput = try .create(x.p.inside, .init(0, 0, 120, 24), "");
        try date.setValue(day(2026, 12, 24));
        try x.open();
        try expect(x.choice.input.widget.takeFocus());
        for ([_]flitz.event.Key{ .down, .down, .enter }) |key| try x.s.headless.post(x.window, .{ .key = .{ .key = key, .down = true } });
        try app.check();
        try expectText("Two", x.choice.text());
        try x.expectOpen(true);
        try expect(x.choice.input.widget.isFocused());
        try expect(date.input.widget.takeFocus());
        for ([_]flitz.event.Key{ .down, .right, .enter }) |key| try x.s.headless.post(x.window, .{ .key = .{ .key = key, .down = true } });
        try app.check();
        try expectEqual(day(2026, 12, if (rtl) 23 else 25), date.value().?);
        try x.expectOpen(true);
        x.p.close();
        date.group.widget.destroy();

        // A click elsewhere only closes it, also one on the button.
        for ([_]*flitz.Widget{ &x.other.widget, &x.p.button.widget }, 2..) |w, n| {
            try x.open();
            try x.click(w);
            try x.expectOpen(false);
            try expectEqual(n, shared.calls);
            try expectEqual(1, PopoverTest.others);
        }
        try x.click(&x.other.widget);
        try expectEqual(2, PopoverTest.others);

        // The program does it, which is no news to it.
        try x.p.open();
        try x.expectOpen(true);
        try x.p.open();
        x.p.close();
        x.p.close();
        try x.expectOpen(false);
        try expectEqual(3, shared.calls);
        try expect(x.before.widget.isFocused());
        // With the keyboard.
        try expect(x.p.button.widget.takeFocus());
        try press(&x.s, x.window, .space, " ");
        try x.expectOpen(true);
        x.p.close();
        try expect(x.p.button.widget.isFocused());
        try app.check();
    }
}

test "what a panel is not closed by" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    try x.open();
    const panel = &x.p.panel.window;
    // A list that belongs to a field in it, and one that takes all events.
    try typeText(&x.s, x.window, "be");
    try expect(x.all.isOpen());
    const list = &x.all.list.?.window;
    try single(&x.s, list, 20, 8, .{});
    try expectText("Berlin", x.name.text());
    try x.expectOpen(true);
    try x.name.setText("");
    try typeText(&x.s, x.window, "be");
    try expect(x.all.isOpen());
    // The first escape is for the list.
    try press(&x.s, x.window, .escape, "");
    try expect(!x.all.isOpen());
    try x.expectOpen(true);

    // The mouse outside means nothing, also where it would be over something inside.
    const r = x.name.widget.rect.moved(x.p.inside.widget.rect.x, x.p.inside.widget.rect.y);
    try moveTo(&x.s, panel, r.centerX(), r.centerY());
    try expect(x.p.inside.widget.contains(app.belowMouse().?));
    try moveTo(&x.s, x.window, r.centerX(), r.centerY());
    try expectEqual(null, app.belowMouse());
    try wheel(&x.s, x.window, 150, 180, 1);
    // The window did not move.
    try x.s.headless.post(x.window, .{ .rect = x.window.widget().rect });
    // A drag out of the panel, and its end.
    try mouse(&x.s, panel, r.centerX(), r.centerY(), true);
    try moveTo(&x.s, panel, -300, -300);
    try mouse(&x.s, panel, -300, -300, false);
    try x.expectOpen(true);

    // Its contents need more room, and then the button moves.
    const old = panel.widget().rect;
    x.done.widget.setLabel("A label that is a lot longer than the one before it was");
    try app.check();
    try app.check();
    try expect(old.w < panel.widget().rect.w and old.x == panel.widget().rect.x);
    x.p.group.widget.resize(x.p.group.widget.rect.moved(7, 9));
    try app.check();
    try app.check();
    try expect(old.x + 7 == panel.widget().rect.x and old.y + 9 == panel.widget().rect.y);

    // The system puts it elsewhere, and that is respected.
    const moved = panel.widget().rect.moved(-30, 0);
    try x.s.headless.post(panel, .{ .rect = moved });
    try app.check();
    try app.check();
    try expectEqual(moved, panel.widget().rect);
    try expectEqual(0, shared.calls);
}

test "what closes a panel" {
    const Closes = enum { window_hidden, window_closed, moved, left, hidden, inactive_parent, panel_hidden };
    for (std.enums.values(Closes)) |how| {
        var x: PopoverTest = undefined;
        try x.start(1, false);
        defer x.end();
        try x.open();
        const r = x.window.widget().rect;
        switch (how) {
            .window_hidden => x.window.hide(),
            .window_closed => try x.s.headless.post(x.window, .close),
            .moved => try x.s.headless.post(x.window, .{ .rect = r.moved(5, 0) }),
            .left => try x.s.headless.post(x.window, .focus_out),
            .hidden => x.p.group.widget.hide(),
            .inactive_parent => x.p.group.widget.deactivate(),
            .panel_hidden => x.p.panel.window.hide(),
        }
        try app.check();
        try x.expectOpen(false);
        try expectEqual(null, app.modal());
        // Only when the user did it.
        try expectEqual(@as(u32, if (how == .moved or how == .left or how == .window_closed) 1 else 0), shared.calls);
        // The close button of the window works at once.
        try expectEqual(how != .window_hidden and how != .window_closed, x.window.isShown());
        if (how == .left) try expectEqual(null, app.focus());
        x.p.group.widget.show();
        x.p.group.widget.activate();
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try x.open();
    }
}

test "where a panel opens" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    const w = x.p.panel.window.widget();
    const size = try w.measure();
    const button = x.p.group.widget.rect.moved(100, 50);
    // Above, at the edge, and with too little room for all of it.
    x.s.headless.screen_rect = .init(0, button.y - size.h, button.x + size.w - 10, size.h + 60);
    try x.open();
    try expectEqual(flitz.Rectangle.init(button.x - 10, button.y - size.h, size.w, size.h), w.rect);
    x.p.close();
    x.s.headless.screen_rect = .init(button.x - 20, button.y, size.w - 5, size.h - 10);
    try x.open();
    try expectEqual(x.s.headless.screen_rect, w.rect);
}

test "composing in a panel" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    try app.check();
    try x.open();
    try app.check();
    // The place is told for the window that has the keys.
    const spot = x.s.headless.text_spot;
    const panel = x.p.panel.window.widget().rect;
    try expect(panel.x - 100 < spot.x and panel.y - 50 < spot.y and spot.y < panel.y - 50 + x.name.widget.rect.bottom() + 10);
    try composeText(&x.s, x.window, "ka", 2, .{ 0, 0 });
    try expect(app.composedIn(&x.name.widget) != null);
    try x.s.headless.post(x.window, .{ .composing = .{} });
    try typeText(&x.s, x.window, "k");
    try expectText("k", x.name.text());
    // What the input method keeps goes to the field while the panel closes.
    try composeText(&x.s, x.window, "e", 1, .{ 0, 0 });
    x.s.headless.composed_kept = "e";
    const ended = x.s.headless.composing_ended;
    x.p.close();
    try expectEqual(ended + 1, x.s.headless.composing_ended);
    try expectEqual(x.window.handle, x.s.headless.composing_window);
    try app.check();
    try expectText("ke", x.name.text());
    try expectText("", x.before.text());
}

const PopoverRun = struct {
    var x: *PopoverTest = undefined;
    var step: enum { choice, close, destroy, ask, below } = .choice;
    var seen: bool = false;

    /// While something waits for the user.
    fn later(_: ?*anyopaque) void {
        run() catch |err| std.debug.panic("{t}", .{err});
    }
    fn run() !void {
        seen = true;
        switch (step) {
            .choice => {
                // A click outside of both closes only the list.
                try expect(app.isGrabbed());
                try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = 250, .y = 190 }, .button = .left, .down = true, .time_ms = 0 } });
                try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = 250, .y = 190 }, .button = .left, .down = false, .time_ms = 0 } });
            },
            .close => x.p.close(),
            .destroy => x.p.group.widget.destroy(),
            .ask => {
                const dialog = app.windows.items[0];
                try expect(app.modal() == dialog.widget());
                // It is not outside, although it is another window.
                try x.s.headless.post(x.window, .focus_out);
                try x.s.headless.post(dialog, .focus_in);
                try x.s.headless.post(dialog, .{ .key = .{ .key = .escape, .down = true } });
            },
            .below => x.p.close(),
        }
    }
    fn destroyAll(_: *flitz.Widget, _: ?*anyopaque) void {
        x.p.group.widget.destroy();
    }
};

test "lists and dialogs from a panel" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    PopoverRun.x = &x;
    // A list that waits.
    const menu: *flitz.Menu = try .create(.choice, x.p.inside, .init(0, 0, 60, 24), "");
    _ = try menu.add("One", null, null);
    for ([_]@TypeOf(PopoverRun.step){ .choice, .close, .destroy }) |step| {
        if (!x.p.isOpen()) try x.open();
        PopoverRun.step = step;
        PopoverRun.seen = false;
        try app.addTimeout(0, .{ .function = PopoverRun.later });
        menu.open(.sized(60, 24));
        try expect(PopoverRun.seen and !app.isGrabbed());
        try app.check();
        if (step == .choice) try x.expectOpen(true) else try expectEqual(null, app.modal());
    }
    try expect(x.window.isShown());
    try x.click(&x.other.widget);
    try expectEqual(1, PopoverTest.others);
}

test "a dialog from a panel, and a panel in a dialog" {
    for ([_]@TypeOf(PopoverRun.step){ .ask, .below }) |step| {
        var x: PopoverTest = undefined;
        try x.start(1, false);
        defer x.end();
        PopoverRun.x = &x;
        // As if the window was a dialog itself.
        app.setModal(x.window.widget());
        try x.open();
        PopoverRun.step = step;
        const dialog: *flitz.Window = try .create(100, 100, "dialog");
        defer dialog.destroy();
        try app.addTimeout(0, .{ .function = PopoverRun.later });
        if (step == .below) try app.addTimeout(0.01, .{ .function = struct {
            fn call(_: ?*anyopaque) void {
                app.exitModal();
            }
        }.call });
        try dialog.exec();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        if (step == .ask) {
            try x.expectOpen(true);
            x.p.close();
        }
        // What was below it is modal again, also if the panel closed first.
        try expect(!x.p.isOpen() and app.modal() == x.window.widget());
        app.setModal(null);
    }
}

test "a panel in a panel" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    const more: *flitz.Popover = try .create(x.p.inside, .{}, "&More");
    more.group.widget.setCallback(PopoverTest.countElsewhere, null);
    _ = try flitz.Button.create(more.inside, .init(5, 5, 60, 24), "Deep");
    try x.p.inside.setLayout(layout.column(&.{ fixed(x.name), fixed(x.choice), fixed(x.done), fixed(more) }), .{});
    for (0..4) |how| {
        shared.calls = 0;
        PopoverTest.others = 0;
        try x.open();
        try x.click(&more.button.widget);
        try expect(more.isOpen() and x.p.isOpen() and app.modal() == more.panel.window.widget());
        switch (how) {
            // Elsewhere, both. On the outer one, or with escape, only the inner one.
            0 => {
                try x.click(&x.other.widget);
                try expect(!x.p.isOpen());
                try expect(shared.calls == 1 and PopoverTest.others == 1);
            },
            1 => {
                try x.click(&x.name.widget);
                try expect(PopoverTest.others == 1 and shared.calls == 0);
                try x.expectOpen(true);
            },
            2 => {
                try press(&x.s, x.window, .escape, "");
                try x.expectOpen(true);
                try expect(more.button.widget.takeFocus());
            },
            else => {},
        }
        x.p.close();
        try expect(!more.isOpen() and app.modal() == null and x.before.widget.isFocused());
        try x.expectOpen(false);
    }
}

test "a panel that goes away while it is used" {
    for (0..3) |how| {
        var x: PopoverTest = undefined;
        try x.start(1, false);
        defer x.end();
        PopoverRun.x = &x;
        // From inside, when it closes, and when what was typed is told.
        const destroys: flitz.Widget.Callback = .{ .function = PopoverRun.destroyAll };
        switch (how) {
            0 => x.done.widget.callback = destroys,
            1 => x.p.group.widget.callback = destroys,
            else => {
                x.name.widget.when = .{ .release = true };
                x.name.widget.callback = destroys;
            },
        }
        try x.open();
        if (how == 2) try typeText(&x.s, x.window, "a");
        if (how == 0) try x.click(&x.done.widget) else try x.click(&x.other.widget);
        try expect(app.modal() == null and x.window.group.children.items.len == 2);
        try x.click(&x.other.widget);
        try expectEqual(1, PopoverTest.others);
    }
    // The window goes, and what had the focus.
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer flitz.deinit();
    try x.open();
    x.before.widget.destroy();
    x.p.close();
    try expect(x.p.button.widget.isFocused());
    try x.open();
    x.window.destroy();
    try expect(app.modal() == null and app.windows.items.len == 0);
    try app.check();
}

test "a panel that is filled each time, and dropping into it" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    x.p.fills = .{ .function = struct {
        fn call(w: *flitz.Widget, data: ?*anyopaque) void {
            const t: *PopoverTest = @ptrCast(@alignCast(data.?));
            std.debug.assert(w == &t.p.group.widget and !t.p.isOpen());
            t.name.setText("filled") catch unreachable;
        }
    }.call, .data = &x };
    try x.open();
    try expectText("filled", x.name.text());
    try x.name.setText("");
    // It is open already.
    try x.p.open();
    try expectText("", x.name.text());
    const r = x.name.widget.rect;
    try expect(app.dropped(&x.p.panel.window, r.centerX(), r.centerY(), .{ .text = "dropped" }));
    try expectText("dropped", x.name.text());
    try expect(!app.dropped(x.window, 20, 20, .{ .text = "outside" }));
    // Not behind a dialog, and not where nobody can see it.
    x.p.close();
    const dialog: *flitz.Window = try .create(50, 50, "dialog");
    defer dialog.destroy();
    app.setModal(dialog.widget());
    try x.p.open();
    try expect(!x.p.isOpen());
    try expectText("dropped", x.name.text());
    app.setModal(null);
    x.p.group.widget.hide();
    try x.p.open();
    try expect(!x.p.isOpen());
}

const FinderTest = struct {
    s: Setup,
    window: *flitz.Window,
    menu: *flitz.Menu,
    f: *flitz.CommandFinder,
    before: *flitz.Input,
    wrap: *flitz.Widget,

    var ran: [40]u8 = undefined;
    var ran_len: usize = 0;
    var runs: u32 = 0;
    fn count(w: *flitz.Widget, _: ?*anyopaque) void {
        ran_len = w.label.len;
        @memcpy(ran[0..ran_len], w.label);
        runs += 1;
    }

    fn start(x: *FinderTest, scale: f32, rtl: bool) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.s.headless.scale = scale;
        app.right_to_left = rtl;
        x.window = try .create(400, 200, "test");
        errdefer x.window.destroy();
        x.window.widget().rect = .init(100, 50, 400, 200);
        x.window.placed = true;
        const g = &x.window.group;
        x.menu = try .create(.bar, g, .init(0, 0, 250, 24), "");
        const call: flitz.Widget.Callback = .{ .function = count };
        for ([_][]const u8{ "&File/&Open", "File/&Save", "File/Save &as", "&Edit/&Case/&Upper", "Edit/Case/&Lower", "Edit/Unsaved" }) |path| _ = try x.menu.add(path, null, call);
        try (try x.menu.add("Edit/&Paste", null, call)).addShortcut(.{ .key = .char('v'), .ctrl = true });
        x.wrap = try x.menu.add("&View/&Wrap", null, call);
        x.wrap.type = .toggle;
        _ = try flitz.Divider.create(x.menu.group.children.items[2].asGroup().?);
        x.f = try .create(g, .init(260, 0, 100, 24), "Find", x.menu);
        x.before = try .create(g, .init(10, 60, 80, 24), "");
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.before.widget.takeFocus());
        ran_len = 0;
        runs = 0;
    }
    fn end(x: *FinderTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn open(x: *FinderTest) !void {
        try x.f.open();
        try app.check();
        try expect(x.f.popover.isOpen() and x.f.field.widget.isFocused());
    }
    fn find(x: *FinderTest, text: []const u8) !void {
        try x.f.field.setText("");
        try typeText(&x.s, x.window, text);
        try app.check();
    }
    fn expectShown(x: *FinderTest, names: []const []const u8) !void {
        try expectEqual(names.len, x.f.shown.items.len);
        for (names, x.f.shown.items) |name, i| try expectText(name, x.f.commands[i].name);
        if (0 < names.len) try expectEqual(0, x.f.list.current.?.path()[0]) else try expect(x.f.list.current == null);
    }
    /// In the middle of a row of the list.
    fn atRow(x: *FinderTest, n: i32) [2]i32 {
        const list = x.f.list;
        const r = list.area.view.moved(list.group.widget.rect.x, list.group.widget.rect.y).moved(x.f.popover.inside.widget.rect.x, x.f.popover.inside.widget.rect.y);
        return .{ r.centerX(), r.y + n * list.row_height.? + 3 };
    }
};

test "finding a command" {
    for ([_]f32{ 1, 1.5 }, [_]bool{ false, true }) |scale, rtl| {
        var x: FinderTest = undefined;
        try x.start(scale, rtl);
        defer x.end();
        try x.open();
        const size = x.f.popover.panel.window.widget().rect;
        // All of them first, in the order of the menu.
        try x.expectShown(&.{ "Open", "Save", "Save as", "Upper", "Lower", "Unsaved", "Paste", "Wrap" });
        try expectText("Edit / Case", x.f.commands[3].path);
        try expectText("Ctrl+V", x.f.commands[6].keys);
        // The start of the name, then the start of a word in it, then the rest.
        try x.find("SA");
        try x.expectShown(&.{ "Save", "Save as", "Unsaved" });
        try x.find("as");
        try x.expectShown(&.{ "Save as", "Paste", "Upper", "Lower" });
        // The words may be in the path, in any order.
        try x.find("low edit");
        try x.expectShown(&.{"Lower"});
        try x.find("case/upp");
        try x.expectShown(&.{"Upper"});
        try x.find("xyz");
        try x.expectShown(&.{});
        // The panel stays as large as it was.
        try expect(size.eql(x.f.popover.panel.window.widget().rect));
        // Then the enter key does nothing, nor does a click on the row that says so.
        try press(&x.s, x.window, .enter, "\r");
        const at = x.atRow(0);
        try single(&x.s, &x.f.popover.panel.window, at[0], at[1], .{});
        try expect(x.f.popover.isOpen());
        try expectEqual(0, FinderTest.runs);

        try x.find("low");
        try press(&x.s, x.window, .enter, "\r");
        try expect(!x.f.popover.isOpen() and x.before.widget.isFocused());
        try expectEqual(1, FinderTest.runs);
        try expectText("&Lower", FinderTest.ran[0..FinderTest.ran_len]);
        try expectText("&Lower", x.menu.current().?.label);

        // What was typed is gone when it opens again. The keys go to other rows.
        try x.open();
        try expectText("", x.f.field.text());
        for ([_]flitz.event.Key{ .down, .down, .up, .down }) |key| try press(&x.s, x.window, key, "");
        try expectEqual(2, x.f.list.current.?.path()[0]);
        try expect(x.f.field.widget.isFocused());
        try expectEqual(1, FinderTest.runs);
        try press(&x.s, x.window, .keypad_enter, "\r");
        try expectText("Save &as", FinderTest.ran[0..FinderTest.ran_len]);

        // Escape closes it at once, without anything else.
        try x.open();
        try x.find("sa");
        try press(&x.s, x.window, .escape, "");
        // The cursor in the field elsewhere is where it was, as the command may be for what is selected there.
        try x.before.setText("abcdef");
        x.before.select(2, 4);
        for ([_]flitz.event.Key{ .escape, .enter }) |key| {
            try x.open();
            try press(&x.s, x.window, key, "");
            try expect(x.before.widget.isFocused());
            try expectText("cd", x.before.selected());
        }
        FinderTest.runs -= 1;
        try expect(!x.f.popover.isOpen() and x.window.isShown());
        try expectEqual(2, FinderTest.runs);
    }
}

test "a command without a label is found by its hint" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    x.wrap.setLabel("");
    x.wrap.tooltip = "@b;Wrap@n; Q&&A of kim@@bbc";
    try x.open();
    try x.find("wrap q&a");
    try x.expectShown(&.{"Wrap Q&A of kim@bbc"});
}

test "choosing an item of a menu without opening it" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    const edit = x.menu.group.children.items[1];
    const case = edit.asGroup().?.children.items[0];
    const upper = case.asGroup().?.children.items[0];
    x.menu.choose(upper);
    try expectEqual(1, FinderTest.runs);
    try expect(x.menu.current() == upper);
    x.menu.choose(x.wrap);
    try expect(x.wrap.flags.state);
    try expectEqual(2, FinderTest.runs);
    // Not one that the user could not choose, a submenu, or something else.
    for ([_]*flitz.Widget{ edit, case, upper }) |w| {
        w.deactivate();
        x.menu.choose(upper);
        w.activate();
    }
    x.menu.choose(case);
    x.menu.choose(&x.before.widget);
    try expectEqual(2, FinderTest.runs);
}

test "clicking on a command, and what cannot be chosen" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    const panel = &x.f.popover.panel.window;
    try x.open();
    const second = x.atRow(1);
    try single(&x.s, panel, second[0], second[1], .{});
    try expect(!x.f.popover.isOpen());
    try expectText("&Save", FinderTest.ran[0..FinderTest.ran_len]);
    // Not if the button goes up somewhere else.
    try x.open();
    const field = x.f.field.widget.rect;
    try holdTo(&x.s, panel, second, .{ field.centerX(), field.centerY() });
    try mouse(&x.s, panel, field.centerX(), field.centerY(), false);
    try expect(x.f.popover.isOpen());
    try expectEqual(1, FinderTest.runs);
    x.f.popover.close();

    // Checked items change as in the menu, and tell what they are.
    for ([_]bool{ true, false }) |on| {
        try x.open();
        try x.find("wrap");
        try expectEqual(!on, x.f.commands[x.f.shown.items[0]].is_on);
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(on, x.wrap.flags.state);
    }

    // Those that the user could not choose in the menu are missing.
    x.menu.group.children.items[1].deactivate();
    x.menu.group.children.items[0].asGroup().?.children.items[0].hide();
    try x.open();
    try x.expectShown(&.{ "Save", "Save as", "Wrap" });
    x.f.popover.close();
    x.menu.widget().deactivate();
    try x.open();
    try x.expectShown(&.{});
    x.f.popover.close();
}

fn addLater(w: *flitz.Widget, data: ?*anyopaque) void {
    const menu: *flitz.Menu = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    const n: *u32 = @ptrCast(@alignCast(data.?));
    n.* += 1;
    _ = menu.add("Late", null, .{ .function = FinderTest.count }) catch |err| app.fail(err);
}

test "a menu that changes while its commands are shown" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    // What is selected is gone, or is another one now.
    const file = x.menu.group.children.items[0].asGroup().?;
    try x.open();
    file.children.items[0].destroy();
    try x.window.widget().layout();
    try app.check();
    try press(&x.s, x.window, .enter, "\r");
    try expect(!x.f.popover.isOpen());
    try x.open();
    try x.expectShown(&.{ "Save", "Save as", "Upper", "Lower", "Unsaved", "Paste", "Wrap" });
    try file.children.items[0].copyLabel("Delete everything");
    try press(&x.s, x.window, .enter, "\r");
    try x.open();
    file.children.items[0].deactivate();
    try press(&x.s, x.window, .enter, "\r");
    try expectEqual(0, FinderTest.runs);
    file.children.items[0].activate();

    // Items that are made only when the menu opens.
    var filled: u32 = 0;
    x.menu.fills = .{ .function = addLater, .data = &filled };
    try x.open();
    try expectEqual(1, filled);
    try x.find("late");
    try press(&x.s, x.window, .enter, "\r");
    try expectEqual(1, filled);
    try expectText("Late", FinderTest.ran[0..FinderTest.ran_len]);
}

fn destroyParent(w: *flitz.Widget, data: ?*anyopaque) void {
    FinderTest.count(w, null);
    const f: *flitz.CommandFinder = @ptrCast(@alignCast(data.?));
    f.group.widget.destroy();
}

test "commands that destroy what found them, and a key that is held" {
    for ([_]bool{ false, true }) |clicks| {
        var x: FinderTest = undefined;
        try x.start(1, false);
        defer x.end();
        const first = x.menu.group.children.items[0].asGroup().?.children.items[0];
        first.callback = .{ .function = destroyParent, .data = x.f };
        // The key that opens it is still down.
        try expect(x.f.popover.button.widget.takeFocus());
        try press(&x.s, x.window, .enter, "\r");
        try expect(x.f.popover.isOpen());
        try x.s.headless.post(x.window, .{ .key = .{ .key = .enter, .down = true, .repeated = true } });
        try app.check();
        try expect(x.f.popover.isOpen());
        try expectEqual(0, FinderTest.runs);
        const at = x.atRow(0);
        if (clicks) try single(&x.s, &x.f.popover.panel.window, at[0], at[1], .{}) else try press(&x.s, x.window, .enter, "\r");
        try expectEqual(1, FinderTest.runs);
        try app.check();
    }
}

var open_menu: *flitz.Menu = undefined;
var menu_setup: *Setup = undefined;
fn removeTwo(_: ?*anyopaque) void {
    const g = &open_menu.group;
    g.children.items[3].destroy();
    g.children.items[2].destroy();
    menu_setup.headless.post(open_menu.widget().topWindow().?, .{ .pointer_move = .{ .x = 20, .y = 66 } }) catch unreachable;
}
fn removeSub(_: ?*anyopaque) void {
    open_menu.group.children.items[1].destroy();
    for (app.windows.items) |w| w.widget().redraw();
}
fn fourItems(s: *Setup, look: flitz.Menu.Look, names: []const []const u8) !*flitz.Window {
    try s.start();
    const window: *flitz.Window = try .create(200, 200, "test");
    open_menu = try .create(look, &window.group, .init(0, 0, 100, 24), "Menu");
    for (names) |name| _ = try open_menu.add(name, null, null);
    menu_setup = s;
    try window.show();
    try app.check();
    return window;
}
test "the mouse moves right after the choice" {
    var s: Setup = undefined;
    const window = try fourItems(&s, .choice, &.{ "One", "Two", "Three", "Four" });
    defer flitz.deinit();
    defer window.destroy();
    open_menu.setValue(0);
    try s.headless.post(window, .{ .pointer_move = .{ .x = 20, .y = 12 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 12 }, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 20, .y = 32 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 32 }, .button = .left, .down = false, .time_ms = 0 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 20, .y = 52 } });
    try app.check();
    try expectEqual(1, open_menu.value());
}
// In these two BackendFailed only says that the menu is still open and nothing more comes.
test "items go away while the menu is open" {
    var s: Setup = undefined;
    const window = try fourItems(&s, .button, &.{ "One", "Two", "Three", "Four" });
    defer flitz.deinit();
    defer window.destroy();
    try app.addTimeout(0.01, .{ .function = removeTwo });
    try s.headless.click(window, 20, 12);
    try testing.expectError(error.BackendFailed, app.check());
}
test "a submenu goes away while it is open" {
    var s: Setup = undefined;
    const window = try fourItems(&s, .button, &.{ "One", "Sub/A", "Sub/B" });
    defer flitz.deinit();
    defer window.destroy();
    try app.addTimeout(0.01, .{ .function = removeSub });
    try s.headless.click(window, 20, 12);
    for ([_]flitz.event.Key{ .down, .down, .right }) |k| try s.headless.post(window, .{ .key = .{ .key = k, .down = true } });
    try testing.expectError(error.BackendFailed, app.check());
}
