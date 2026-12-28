// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Buttons, labels, callbacks and what else all widgets have in common.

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
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const dragTo = shared.dragTo;
const pixelsOf = shared.pixelsOf;
const shift: flitz.event.Modifiers = .{ .shift = true };
const expectText = std.testing.expectEqualStrings;

test "a click calls back, and only the button is shown again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "&Push");
    button.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    try expect(s.headless.presented.eql(.init(0, 0, 200, 100)));
    try expectEqual(0xe0e0e0, window.surface.at(150, 50));
    const at_rest = window.surface.at(10, 10);

    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expect(button.widget.flags.pushed);
    try expect(s.headless.presented.eql(.init(10, 10, 80, 25)));
    try expect(window.surface.at(10, 10) != at_rest);
    try expectEqual(0, shared.calls);
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = false, .time_ms = 9 } });
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(at_rest, window.surface.at(10, 10));

    // Released elsewhere.
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 150, .y = 80 }, .button = .left, .down = false, .time_ms = 0 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 150, .y = 80 } });
    try app.check();
    try expectEqual(2, shared.calls); // Without a drag in between it still counts.
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 150, .y = 80 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 150, .y = 80 }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual(2, shared.calls);
}

test "keys: shortcut letters, tab, space and escape" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const a: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "&Apple");
    const b: *flitz.Button = try .create(&window.group, .init(10, 40, 80, 25), "&Bear");
    a.widget.setCallback(countCall, null);
    b.widget.type = .toggle;
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(a.widget.isFocused());
    try s.headless.post(window, .{ .key = .{ .key = .char('a'), .down = true, .text = "a" } });
    try app.check();
    try expectEqual(1, shared.calls);
    try s.headless.post(window, .{ .key = .{ .key = .tab, .down = true, .text = "\t" } });
    try app.check();
    try expect(b.widget.isFocused());
    try expect(window.widget().flags.focused);
    try s.headless.post(window, .{ .key = .{ .key = .space, .down = true, .text = " " } });
    try app.check();
    try expect(b.value());
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true, .text = "\x1b" } });
    try app.check();
    try expect(!window.isShown());
    try expectEqual(null, app.focus());
    try flitz.run(); // There is nothing left to wait for.
}

test "a callback may destroy its button" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    shared.calls = 0;
    for (0..3) |i| {
        const b: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "x");
        b.widget.type = @fromBackingInt(@intCast(i));
        b.widget.setCallback(destroyIt, null);
    }
    try window.show();
    for (0..3) |_| try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(3, shared.calls);
    try expectEqual(0, window.group.children.items.len);
}

test "radio buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    var b: [3]*flitz.Button = undefined;
    for (&b, 0..) |*v, i| {
        v.* = try .create(&window.group, .init(@intCast(i * 100), 0, 90, 25), "x");
        v.*.widget.type = .radio;
    }
    try window.show();
    try s.headless.click(window, 10, 10);
    try s.headless.click(window, 210, 10);
    try app.check();
    try expect(!b[0].value() and !b[1].value() and b[2].value());
}

test "resizing moves the children, and back again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const left: *flitz.Button = try .create(&window.group, .init(10, 10, 50, 25), "a");
    const middle: *flitz.Button = try .create(&window.group, .init(70, 10, 60, 80), "b");
    const right: *flitz.Button = try .create(&window.group, .init(140, 70, 50, 25), "c");
    window.group.resizable = .{ .child = &middle.widget };
    try window.show();
    try app.check();
    for ([_]i32{ 317, 80, 200 }) |w| {
        try s.headless.post(window, .{ .rect = .init(5, 5, w, 100) });
        try app.check();
        try expect(left.widget.rect.eql(.init(10, 10, 50, 25)));
        try expect(middle.widget.rect.eql(.init(70, 10, w - 140, 80)));
        try expect(right.widget.rect.eql(.init(w - 60, 70, 50, 25)));
        try expectEqual(@as(u32, @intCast(w)), window.surface.width);
    }
}

test "hidden and inactive widgets get no clicks" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const g: *flitz.Group = try .create(&window.group, .init(10, 10, 100, 50), "");
    const b: *flitz.Button = try .create(g, .init(5, 5, 50, 25), "x");
    b.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    g.widget.deactivate();
    try expect(!b.widget.reallyActive());
    try s.headless.click(window, 20, 20);
    try app.check();
    g.widget.activate();
    b.widget.hide();
    try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(0, shared.calls);
    try expectEqual(0xe0e0e0, window.surface.at(16, 16));
    b.widget.show();
    try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(1, shared.calls);
}

test "label layout" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 100, 100);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();

    const measure = flitz.label.measure;
    const one = try measure(&c, "word", 100, .{});
    try expectEqual(14, one.h);
    try expectEqual(28, (try measure(&c, "word\nword", 100, .{})).h);
    try expectEqual(one.w, (try measure(&c, "word\nword", 100, .{})).w);
    try expectEqual(one.w, (try measure(&c, "wo&rd", 100, .{})).w);
    try expectEqual(one.w, (try measure(&c, "@Cred;word", 100, .{})).w);
    try expect((try measure(&c, "@s24;word", 100, .{})).h == 26);
    try expect(one.w < (try measure(&c, "@@word", 100, .{})).w);
    try expect(one.w < (try measure(&c, "@Cred;word", 100, .{ .raw_label = true })).w);
    // Wraps between words, and does not hang on words that are too long.
    const wrap: flitz.Flags = .{ .align_wrap = true };
    try expectEqual(42, (try measure(&c, "word word word", one.w + 5, wrap)).h);
    try expectEqual(42, (try measure(&c, "word @b;word word", one.w + 6, wrap)).h);
    try expectEqual(28, (try measure(&c, "wordwordword word", 10, wrap)).h);
    try expectEqual(14, (try measure(&c, "word word", 200, wrap)).h);
    // Odd input.
    for ([_][]const u8{ "@", "&", "@;", "@@", "&&", "@ ", "@s", "@snan;x", "@99999>", "\t\n\t", "\xff&\xe2", "a@;b", "@b" }) |text| {
        _ = try measure(&c, text, 10, wrap);
        try flitz.label.drawText(&c, text, .init(0, 0, 100, 100), .{});
    }
}

var modal_setup: struct { headless: *flitz.Headless, main: *flitz.Window, dialog: *flitz.Window } = undefined;
fn useDialog(_: ?*anyopaque) void {
    const m = modal_setup;
    // Blocked, then the dialog closes.
    m.headless.click(m.main, 20, 20) catch unreachable;
    m.headless.post(m.main, .close) catch unreachable;
    m.headless.post(m.dialog, .close) catch unreachable;
}

test "exec blocks other windows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "x");
    b.widget.setCallback(countCall, null);
    const dialog: *flitz.Window = try .create(100, 50, "dialog");
    defer dialog.destroy();
    shared.calls = 0;
    try window.show();
    modal_setup = .{ .headless = &s.headless, .main = window, .dialog = dialog };
    try app.addTimeout(0, .{ .function = useDialog });
    try dialog.exec();
    try expect(!dialog.isShown() and window.isShown());
    try expectEqual(0, shared.calls);
    try expectEqual(null, app.modal());
    try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(1, shared.calls);
}

test "check, radio and return buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const g = &window.group;
    const check: *flitz.Button = try .createCheck(g, .init(10, 10, 100, 20), "Check");
    const a: *flitz.Button = try .createRadio(g, .init(10, 40, 100, 20), "A");
    const b: *flitz.Button = try .createRadio(g, .init(10, 60, 100, 20), "B");
    const ok: *flitz.Button = try .createReturn(g, .init(10, 100, 100, 25), "OK");
    ok.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(0xffffff, window.surface.at(20, 20));
    try s.headless.click(window, 90, 20);
    try s.headless.click(window, 20, 50);
    try s.headless.click(window, 20, 70);
    try app.check();
    try expect(check.value() and !a.value() and b.value());
    var black = false;
    for (14..26) |x| black = black or window.surface.at(@intCast(x), 20) == 0;
    try expect(black);
    // There is no default button if the focus wants the key, as for any button.
    try expect(ok.widget.isFocused());
    try press(&s, window, .enter, "\r");
    try expectEqual(1, shared.calls);
    ok.widget.setLabel("&OK");
    try expect(check.widget.takeFocus());
    try press(&s, window, .char('o'), "o");
    try expectEqual(2, shared.calls);
    ok.widget.setLabel("OK");
    // Room for the mark and the label.
    const plain: *flitz.Button = try .create(g, .{}, "OK");
    try expectEqual((try plain.widget.measure()).w + 27, (try ok.widget.measure()).w);
    try expect(14 + 30 < (try check.widget.measure()).w);
}

test "a repeating button" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .createRepeat(&window.group, .init(0, 0, 50, 20), "&More");
    b.repeats = .{ .first = 0.03, .next = 0.01 };
    b.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    try mouse(&s, window, 10, 10, true);
    try expectEqual(1, shared.calls);
    for (0..10) |_| try app.wait(0.02);
    try expect(3 < shared.calls);
    // Not while the mouse is somewhere else.
    try moveTo(&s, window, 100, 50);
    var before = shared.calls;
    for (0..3) |_| try app.wait(0.02);
    try expectEqual(before, shared.calls);
    try moveTo(&s, window, 10, 10);
    try expect(before < shared.calls);
    try mouse(&s, window, 10, 10, false);
    before = shared.calls;
    for (0..3) |_| try app.wait(0.02);
    try expectEqual(before, shared.calls);
    try hold(&s, window, .char('m'), .{ .alt = true });
    try expectEqual(before + 1, shared.calls);
    // Hiding it stops it.
    try mouse(&s, window, 10, 10, true);
    b.widget.hide();
    before = shared.calls;
    for (0..3) |_| try app.wait(0.02);
    try expectEqual(before, shared.calls);
    try mouse(&s, window, 10, 10, false);
    b.widget.show();
    // The callback may destroy it when it repeats.
    try mouse(&s, window, 10, 10, true);
    b.widget.setCallback(destroyIt, null);
    for (0..5) |_| try app.wait(0.02);
    try expectEqual(0, window.group.children.items.len);
    try mouse(&s, window, 10, 10, false);
}

test "a button that goes through its items" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const m: *flitz.Menu = try .create(.cycle, &window.group, .init(50, 0, 80, 24), "C&ycle:");
    var all: [4]*flitz.Widget = undefined;
    for (&all, [_][]const u8{ "One", "Two", "Three", "Four" }) |*item, name| item.* = try m.add(name, null, null);
    all[1].deactivate();
    all[2].hide();
    m.widget().setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    try expectEqual(0, m.value());
    try single(&s, window, 60, 10, .{});
    try expectEqual(3, m.value());
    try expectEqual(1, shared.calls);
    try single(&s, window, 60, 10, .{});
    try expectEqual(0, m.value());
    try single(&s, window, 60, 10, shift);
    try expectEqual(3, m.value());
    for ([_]bool{ true, false }) |down| try s.headless.post(window, .{ .button = .{ .at = .{ .x = 60, .y = 10 }, .button = .right, .down = down, .time_ms = 9000 } });
    try app.check();
    try expectEqual(0, m.value());
    try single(&s, window, 60, 10, shift);
    // Not if it is let go somewhere else.
    try dragTo(&s, window, 60, 10, 150, 50);
    try expectEqual(3, m.value());
    all[1].activate();
    try expect(m.widget().takeFocus());
    try press(&s, window, .up, "");
    try expectEqual(1, m.value());
    try hold(&s, window, .char('y'), .{ .alt = true });
    try expectEqual(3, m.value());
    try expectEqual(7, shared.calls);
    // With nothing else to choose.
    for (all[0..3]) |item| item.hide();
    try single(&s, window, 60, 10, .{});
    try expectEqual(7, shared.calls);
    all[0].show();
    m.widget().setCallback(destroyIt, null);
    try single(&s, window, 60, 10, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "buttons with a light, and flat ones" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const light: *flitz.Button = try .createLight(&window.group, .init(0, 0, 80, 24), "Light");
    const flat: *flitz.Button = try .createHighlight(&window.group, .init(0, 50, 80, 24), "Flat");
    try window.show();
    try app.check();
    const yellow = flitz.Color.yellow.pixel();
    try expect(window.surface.at(11, 12) != yellow);
    try single(&s, window, 40, 12, .{});
    try expect(light.value());
    try expectEqual(yellow, window.surface.at(11, 12));
    try single(&s, window, 40, 12, .{});
    try expect(!light.value());
    // As radio buttons.
    var pair: [2]*flitz.Button = undefined;
    for (&pair, 0..) |*b, i| {
        b.* = try .createLight(&window.group, .init(100, @intCast(25 * i), 80, 24), "One");
        b.*.widget.type = .radio;
    }
    try single(&s, window, 140, 12, .{});
    try expect(pair[0].value());
    try single(&s, window, 140, 37, .{});
    try expect(pair[1].value() and !pair[0].value());
    for (pair) |b| b.widget.destroy();
    // The edge only appears below the mouse.
    try moveTo(&s, window, 190, 90);
    const behind = window.surface.at(100, 60);
    try expectEqual(behind, window.surface.at(0, 60));
    try moveTo(&s, window, 40, 60);
    try expect(flat.widget.flags.highlight);
    try expect(window.surface.at(0, 60) != behind);
}

test "a label that belongs to another widget" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const g = &window.group;
    const check: *flitz.Button = try .createCheck(g, .init(0, 0, 20, 20), "");
    check.widget.setCallback(countCall, null);
    check.widget.tooltip = "Says more";
    const input: *flitz.Input = try .create(g, .init(0, 30, 60, 20), "");
    const a: *flitz.Label = try .create(g, "&Agree", &check.widget);
    a.widget.rect = .init(100, 0, 100, 20);
    const b: *flitz.Label = try .createLeading(g, "&Name", &input.widget);
    b.widget.rect = .init(100, 30, 100, 20);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try s.headless.click(window, 150, 10);
    try app.check();
    try expectEqual(1, shared.calls);
    try expect(check.value());
    try s.headless.click(window, 150, 40);
    try app.check();
    try expect(input.widget.isFocused());
    try expect(check.widget.takeFocus());
    try s.headless.post(window, .{ .key = .{ .key = .char('n'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(input.widget.isFocused());
    try s.headless.post(window, .{ .key = .{ .key = .char('a'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expectEqual(2, shared.calls);
    try expect(!check.value());

    // Letting go somewhere else is no click.
    const inside: flitz.platform.Incoming.Pointer = .{ .x = 150, .y = 10 };
    const outside: flitz.platform.Incoming.Pointer = .{ .x = 250, .y = 90 };
    try s.headless.post(window, .{ .button = .{ .at = inside, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .button = .{ .at = outside, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual(2, shared.calls);

    // It gets gray together with the widget.
    const saved = flitz.Tooltip.delay;
    flitz.Tooltip.delay = 0;
    defer flitz.Tooltip.delay = saved;
    const dark = darkIn(window, a.widget.rect);
    check.widget.deactivate();
    try app.check();
    try expect(0 < dark and darkIn(window, a.widget.rect) == 0);
    try s.headless.click(window, 150, 10);
    try app.check();
    try expectEqual(2, shared.calls);
    check.widget.activate();
    try app.check();
    try expectEqual(dark, darkIn(window, a.widget.rect));
    // The tooltip is that of the widget.
    const windows = app.windows.items.len;
    try s.headless.post(window, .{ .pointer_move = .{ .x = 150, .y = 90 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 151, .y = 10 } });
    try app.check();
    try expectEqual(windows + 1, app.windows.items.len);

    check.widget.destroy();
    try expectEqual(null, a.target);
    try s.headless.click(window, 150, 10);
    try app.check();
    a.widget.destroy();
    try s.headless.click(window, 150, 40);
    try app.check();
    try expect(input.widget.isFocused());
}

fn darkIn(window: *const flitz.Window, r: flitz.Rectangle) usize {
    var n: usize = 0;
    var y = r.y;
    while (y < r.bottom()) : (y += 1) {
        var x = r.x;
        while (x < r.right()) : (x += 1) {
            if (window.surface.at(@intCast(x), @intCast(y)) & 0xff < 0x40) n += 1;
        }
    }
    return n;
}

test "a widget that is destroyed when it is pushed" {
    for ([_]bool{ false, true }) |whole_group| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(300, 300, "test");
        defer window.destroy();
        const inner: *flitz.Group = try .create(&window.group, .init(0, 0, 300, 300), "");
        const m: *flitz.ColorMap = try .create(inner, .init(0, 0, 120, 300), "");
        const Own = struct {
            fn destroyIt(_: *flitz.Widget, data: ?*anyopaque) void {
                @as(*flitz.Widget, @ptrCast(@alignCast(data.?))).destroy();
            }
        };
        m.widget.setCallback(Own.destroyIt, if (whole_group) &inner.widget else &m.widget);
        try window.show();
        try app.check();
        try mouse(&s, window, 50, 50, true);
        try expectEqual(@as(usize, if (whole_group) 0 else 1), window.group.children.items.len);
        if (!whole_group) try expectEqual(0, inner.children.items.len);
        try mouse(&s, window, 50, 50, false);
    }
}

test "arrow keys among widgets that were placed by coordinates" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(200, 40, "test");
    defer window.destroy();
    const a: *flitz.Button = try .create(&window.group, .init(0, 0, 60, 30), "A");
    const b: *flitz.Button = try .create(&window.group, .init(70, 0, 60, 30), "B");
    // With two of them each is next to the other in both directions.
    _ = try flitz.Button.create(&window.group, .init(140, 0, 60, 30), "C");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = a.widget.takeFocus();
    try press(&s, window, .right, "");
    try expect(b.widget.isFocused());
    try press(&s, window, .left, "");
    try expect(a.widget.isFocused());
}

test "switch" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .createSwitch(&window.group, .init(10, 10, 150, 24), "&Light");
    b.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    const check: *flitz.Button = try .createCheck(&window.group, .init(10, 50, 150, 24), "&Light");
    try expect((try check.widget.measure()).w < (try b.widget.measure()).w);
    try expectEqual((try check.widget.measure()).h, (try b.widget.measure()).h);
    check.widget.destroy();

    // Where the knob is, not only the color, says if it is on.
    const selection = b.widget.style.get(.selection_color);
    const left: flitz.Rectangle = .init(14, 12, 10, 20);
    const right: flitz.Rectangle = .init(28, 12, 10, 20);
    try expectEqual(0, pixelsOf(window, left.merge(right), selection));
    const paper = b.widget.style.get(.color);
    try expect(pixelsOf(window, left, paper) < pixelsOf(window, right, paper));
    try s.headless.click(window, 20, 20);
    try app.check();
    try expect(b.value());
    try expectEqual(1, shared.calls);
    try expect(pixelsOf(window, right, selection) < pixelsOf(window, left, selection));
    app.right_to_left = true;
    defer app.right_to_left = false;
    window.widget().redraw();
    try app.check();
    // At the other end of it, with the knob at the left.
    try expectEqual(0, pixelsOf(window, left, selection));
    const far: flitz.Rectangle = .init(133, 12, 10, 20);
    try expect(pixelsOf(window, far, selection) < pixelsOf(window, far.moved(13, 0), selection));
    try hold(&s, window, .char('l'), .{ .alt = true });
    try expect(!b.value());
    try expectEqual(2, shared.calls);
    _ = b.widget.takeFocus();
    try press(&s, window, .space, " ");
    try expect(b.value());
}

fn destroyBar(_: *flitz.Widget, data: ?*anyopaque) void {
    const b: *flitz.ChoiceBar = @ptrCast(@alignCast(data.?));
    b.group.widget.destroy();
}

test "one of several buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 100, "test");
    defer window.destroy();
    const before: *flitz.Button = try .create(&window.group, .init(0, 60, 50, 24), "Before");
    const b: *flitz.ChoiceBar = try .create(&window.group, .init(50, 10, 200, 24), "Show:");
    const after: *flitz.Button = try .create(&window.group, .init(300, 60, 50, 24), "After");
    b.group.widget.setCallback(countCall, null);
    shared.calls = 0;
    // It may be empty.
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(null, b.value());
    const first = try b.add("&Day");
    const week = try b.add("&Week");
    const month = try b.add("A &month");
    try app.check();
    try expectEqual(null, b.value());
    // All are as wide as the widest needs, and leave nothing over.
    const widest = (try month.widget.measure()).w;
    try expectEqual(3 * widest, (try b.group.widget.measure()).w);
    try expectEqual(.{ 0, 66, 133, 200 }, .{ first.widget.rect.x, week.widget.rect.x, month.widget.rect.x, month.widget.rect.right() });
    try s.headless.click(window, 50 + 80, 20);
    try app.check();
    try expect(b.value() == 1 and shared.calls == 1);
    // The same again.
    try s.headless.click(window, 50 + 80, 20);
    try app.check();
    try expect(b.value() == 1 and shared.calls == 1);
    b.choose(0);
    try expect(b.value() == 0 and shared.calls == 1 and !week.widget.flags.state);
    try hold(&s, window, .char('m'), .{ .alt = true });
    try expect(b.value() == 2 and shared.calls == 2);
    // One stop for the tab key, at the one that is chosen.
    try expect(before.widget.takeFocus());
    try press(&s, window, .tab, "");
    try expect(month.widget.isFocused());
    try press(&s, window, .tab, "");
    try expect(after.widget.isFocused());
    try hold(&s, window, .tab, .{ .shift = true });
    try expect(month.widget.isFocused());
    // The arrow keys choose, and stay in there.
    try press(&s, window, .right, "");
    try expect(month.widget.isFocused() and shared.calls == 2);
    week.widget.deactivate();
    try press(&s, window, .left, "");
    try expect(first.widget.isFocused() and b.value() == 0 and shared.calls == 3);
    try press(&s, window, .left, "");
    try expect(first.widget.isFocused() and shared.calls == 3);
    week.widget.activate();
    // From right to left.
    app.right_to_left = true;
    b.group.widget.relayout();
    try app.check();
    try expectEqual(200, first.widget.rect.right());
    try press(&s, window, .left, "");
    app.right_to_left = false;
    try expect(week.widget.isFocused() and b.value() == 1 and shared.calls == 4);
    b.group.widget.relayout();
    // The focus goes along with a click, and with what the program chooses.
    try app.check();
    try s.headless.click(window, 50 + 180, 20);
    try app.check();
    try expect(month.widget.isFocused() and b.value() == 2 and shared.calls == 5);
    b.choose(1);
    try expect(week.widget.isFocused());
    // But not if it was elsewhere.
    try expect(before.widget.takeFocus());
    b.choose(2);
    try s.headless.click(window, 50 + 80, 20);
    try app.check();
    try expect(before.widget.isFocused() and shared.calls == 6);
    // Hidden ones leave their room to the others. The first is the stop if none is chosen.
    first.widget.hide();
    b.choose(null);
    try app.check();
    try expectEqual(null, b.value());
    try expectEqual(.{ 0, 100, 200 }, .{ week.widget.rect.x, month.widget.rect.x, month.widget.rect.right() });
    try expect(before.widget.takeFocus());
    try press(&s, window, .tab, "");
    try expect(week.widget.isFocused());
    // The program may remove one.
    b.choose(1);
    week.widget.destroy();
    try app.check();
    try expectEqual(null, b.value());
    try s.headless.click(window, 60, 20);
    try app.check();
    try expect(b.value() == 1 and shared.calls == 7);
    // This may destroy it.
    b.choose(null);
    b.group.widget.setCallback(destroyBar, b);
    try s.headless.click(window, 60, 20);
    try app.check();
    try expectEqual(2, window.group.children.items.len);
}

test "the text of a label without its codes" {
    const raw: flitz.Flags = .{ .raw_label = true };
    for ([_]struct { []const u8, []const u8, flitz.Flags }{
        .{ "&Save && close", "Save & close", .{} },
        .{ "Q&&A &", "Q&A &", .{} },
        .{ "@b;Bold@n; and @Cred;red", "Bold and red", .{} },
        .{ "@-> Next", "Next", .{} },
        .{ "me@@home", "me@home", .{} },
        .{ "@.;a@b;c && d", "a@b;c && d", .{} },
        .{ "&Save @b;", "&Save @b;", raw },
        .{ "Two\nlines\tand", "Two lines and", .{} },
        .{ "@->", "", .{} },
        .{ "", "", .{} },
    }) |c| {
        const got = try flitz.label.plain(testing.allocator, c[0], c[2]);
        defer testing.allocator.free(got);
        try expectText(c[1], got);
    }
}
