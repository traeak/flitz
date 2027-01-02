// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Fields with something beside the text, and changing names in place.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Answer = helpers.Answer;
const Setup = helpers.Setup;
const day = helpers.day;
const destroyOther = helpers.destroyOther;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const timeOf = helpers.timeOf;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const Typist = shared.Typist;
const closeAll = shared.closeAll;
const dragTo = shared.dragTo;
const expectRect = shared.expectRect;
const composeText = shared.composeText;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const expectText = std.testing.expectEqualStrings;
const Held = flitz.event.Modifiers;

fn comboWindow(s: *Setup, y: i32) !struct { *flitz.Window, *flitz.ComboBox } {
    const window: *flitz.Window = try .create(300, 300, "test");
    errdefer window.destroy();
    const b: *flitz.ComboBox = try .create(&window.group, .init(100, y, 120, 24), "&Size:");
    for ([_][]const u8{ "One", "T&wo @x", "Three" }) |name| try b.add(name);
    b.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    return .{ window, b };
}

test "combo box" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const b = try comboWindow(&s, 100);
    defer window.destroy();
    const t: Typist = .{ .s = &s, .window = window };
    try expect(b.input.widget.isFocused());
    try expectEqual(null, b.value());
    // The first one is below the field, although nothing is over it.
    try s.headless.click(window, 210, 112);
    try s.headless.click(window, 110, 124 + 20 + 9);
    try app.check();
    try expectText("T&wo @x", b.text());
    try expectEqual(1, b.value().?);
    try expectEqual(1, shared.calls);
    try expect(b.group.widget.flags.changed);
    try expect(b.input.widget.isFocused());
    try expectText("T&wo @x", b.input.selected());
    // Typing replaces it, and is told about when the user is done.
    try typeText(&s, window, "One");
    try expectEqual(0, b.value().?);
    try typeText(&s, window, "x");
    try expectEqual(null, b.value());
    try expectEqual(1, shared.calls);
    app.setFocus(null);
    try expectEqual(2, shared.calls);
    _ = b.group.widget.takeFocus();
    // With the keys: down opens at the first, up at the last.
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try t.key(.enter, .{});
    try expectText("One", b.text());
    try expectEqual(3, shared.calls);
    try b.setText("other");
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try t.key(.enter, .{});
    try expectText("Three", b.text());
    // Starts where it is, and escape leaves it.
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try t.key(.enter, .{});
    try expectEqual(1, b.value().?);
    try expectEqual(5, shared.calls);
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try t.key(.escape, .{});
    try expectEqual(5, shared.calls);
    // The letter of the label.
    app.setFocus(null);
    try hold(&s, window, .char('s'), .{ .alt = true });
    try expect(b.input.widget.isFocused());
    try b.setValue(null);
    try expectText("", b.text());
    try b.setValue(7);
    try expectText("", b.text());
    // An item may go away with the whole window.
    b.clear();
    try t.key(.down, .{});
    try b.add("last");
    b.group.widget.callback = .{ .function = closeAll };
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try t.key(.enter, .{});
    try expectEqual(0, window.group.children.items.len);
}

var popup_y: i32 = 0;
fn lookAtPopup(_: ?*anyopaque) void {
    for (app.windows.items) |w| if (w.kind == .popup) {
        popup_y = w.widget().rect.bottom();
    };
    flitz.app.modal().?.topWindow().?.group.clear();
}

test "a combo box at the bottom of the screen opens above" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const b = try comboWindow(&s, 100);
    defer window.destroy();
    const screen = app.screen(0, 0);
    window.widget().resize(.init(0, screen.bottom() - 130, 300, 130));
    b.group.widget.resize(.init(100, 100, 120, 24));
    try app.check();
    try app.addTimeout(0, .{ .function = lookAtPopup, .data = null });
    const y = window.widget().rect.y + b.group.widget.rect.y;
    try s.headless.click(window, 210, b.group.widget.rect.y + 12);
    try app.check();
    try expectEqual(y, popup_y);
}

test "property list" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PropertyList = try .create(&window.group, .{});
    const g = &p.group;
    // All of them are there before their rows.
    const a: *flitz.Input = try .create(g, .{}, "");
    const check: *flitz.Button = try .createCheck(g, .{}, "");
    const b: *flitz.Input = try .create(&window.group, .{}, "");
    const first = try p.add("&Name", a);
    const heading = try p.addHeading("&More");
    const second = try p.add("A much longer name", b);
    const third = try p.add("&Check", check);
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(try flitz.Button.create(&window.group, .{}, "OK")) }), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(b.widget.parent == g);
    const wide = (try second.widget.measure()).w;
    const start = a.widget.rect.x;
    try expect(wide < start);
    for ([_]*flitz.Label{ first, second, third }) |l| try expectRect(0, l.widget.rect.y, wide, l.widget.rect.h, &l.widget);
    for ([_]*flitz.Widget{ &a.widget, &b.widget, &check.widget }) |w| try expectEqual(.{ start, g.widget.rect.w - start }, .{ w.rect.x, w.rect.w });
    try expect(a.widget.rect.bottom() < heading.widget.rect.y and heading.widget.rect.bottom() < b.widget.rect.y);
    const open_height = (try g.widget.measure()).h;

    // The tab key follows the rows.
    _ = a.widget.takeFocus();
    for ([_]*flitz.Widget{ &heading.widget, &b.widget, &check.widget }) |w| {
        try press(&s, window, .tab, "");
        try expect(w.isFocused());
    }
    // Closing it takes the focus out, and what is in there does nothing then.
    shared.calls = 0;
    g.widget.setCallback(countCall, null);
    try single(&s, window, 20, heading.widget.rect.centerY(), .{});
    try expectEqual(1, shared.calls);
    try expect(heading.widget.isFocused() and check.widget.rect.isEmpty() and second.widget.rect.isEmpty());
    try expectEqual(b.widget.rect.y, 0);
    try expect((try g.widget.measure()).h < open_height);
    try expectEqual(g.widget.rect.w, (try g.widget.measure()).w);
    try s.headless.post(window, .{ .key = .{ .key = .char('c'), .down = true, .text = "", .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(!check.widget.flags.state);
    try press(&s, window, .tab, "");
    try expect(!b.widget.isFocused() and !check.widget.isFocused());
    _ = heading.widget.takeFocus();
    try press(&s, window, .right, "");
    try expect(heading.widget.flags.state and shared.calls == 2);
    try expectEqual(open_height, (try g.widget.measure()).h);
    try s.headless.post(window, .{ .key = .{ .key = .char('c'), .down = true, .text = "", .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(check.widget.flags.state);

    // The edge, which stops where one side would have no room.
    const y = first.widget.rect.centerY();
    try moveTo(&s, window, wide + 3, y);
    try expectEqual(.we, g.widget.cursor.?);
    try dragTo(&s, window, wide + 3, y, wide + 3 - 30, y);
    try expectEqual(.{ wide - 30, start - 30 }, .{ first.widget.rect.w, b.widget.rect.x });
    try dragTo(&s, window, wide - 30 + 3, y, -500, y);
    try expectEqual(24, first.widget.rect.w);
    try dragTo(&s, window, 24 + 3, y, 5000, y);
    try expectEqual(24, a.widget.rect.w);
    p.names_width = null;
    g.widget.relayout();
    try app.check();
    try expectEqual(start, a.widget.rect.x);

    // A row goes with its widget, and is hidden with it.
    check.widget.hide();
    try app.check();
    try expect(third.widget.rect.isEmpty());
    check.widget.show();
    try app.check();
    try expect(!third.widget.rect.isEmpty());
    b.widget.destroy();
    try app.check();
    try expect(second.widget.rect.isEmpty());
    try expect(start != a.widget.rect.x and a.widget.rect.y == 0);

    // From right to left it is the mirror image.
    const old = .{ first.widget.rect, a.widget.rect };
    app.setRightToLeft(true);
    try app.check();
    try expect(first.widget.rect.eql(old[0].mirroredIn(.sized(g.widget.rect.w, 0))));
    try expect(a.widget.rect.eql(old[1].mirroredIn(.sized(g.widget.rect.w, 0))));
    const edge = first.widget.rect.x - 3;
    try dragTo(&s, window, edge, y, edge + 10, y);
    try expectEqual(old[0].w - 10, first.widget.rect.w);
}

test "a field for a file" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(testing.io, "deep", .default_dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const window: *flitz.Window = try .create(900, 100, "test");
    defer window.destroy();
    const f: *flitz.FileInput = try .create(&window.group, .init(0, 0, 900, 50), "");
    f.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    try expect(f.input.widget.isFocused());
    try expectEqual(0, f.bar.parts.len);
    const name = try std.fs.path.join(testing.allocator, &.{ root, "deep", "x.txt" });
    defer testing.allocator.free(name);
    try f.setText(name);
    try app.check();
    try expectEqual(0, shared.calls);
    const parts = f.bar.parts;
    try expectText("deep", parts[parts.len - 1].name);
    const parent = parts[parts.len - 2];
    try single(&s, window, parent.x + 5, 5, .{});
    const short = try std.fs.path.join(testing.allocator, &.{ root, "x.txt" });
    defer testing.allocator.free(short);
    try expectText(short, f.text());
    try expectEqual(1, shared.calls);
    // The one that is there already.
    try app.check();
    try single(&s, window, f.bar.parts[f.bar.parts.len - 1].x + 5, 5, .{});
    try expectEqual(1, shared.calls);
    // A directory is not kept.
    const deep = try std.fs.path.join(testing.allocator, &.{ root, "deep" });
    defer testing.allocator.free(deep);
    try f.setText(deep);
    try app.check();
    try single(&s, window, f.bar.parts[0].x + 5, 5, .{});
    try expectText(std.fs.path.parsePath(root).root, f.text());
    try expectEqual(2, shared.calls);
    try typeText(&s, window, "ab/c");
    try expectEqual(6, shared.calls);
    try expectText("ab", f.bar.parts[1].name);
    f.group.widget.when = .{ .enter_key = true };
    try typeText(&s, window, "d");
    try expectEqual(6, shared.calls);
    try press(&s, window, .enter, "");
    try expectEqual(7, shared.calls);
    f.group.widget.when = .{ .changed = true };
    f.group.widget.setCallback(destroyIt, null);
    try app.check();
    try single(&s, window, 5, 5, .{});
    try expectEqual(8, shared.calls);
}

var asked: struct { s: *Setup, window: *flitz.Window, how: enum { click, escape, keys, close, outside }, seen: bool } = undefined;
fn answerColors(_: ?*anyopaque) void {
    const popup = app.windows.items[0];
    asked.seen = popup.kind == .popup and asked.s.headless.grabbed;
    const at: flitz.platform.Incoming.Pointer = .{ .x = 4 + 14 + 7, .y = 4 + 7 };
    const post = struct {
        fn post(w: *flitz.Window, incoming: flitz.platform.Incoming) void {
            asked.s.headless.post(w, incoming) catch unreachable;
        }
    }.post;
    switch (asked.how) {
        .click => {
            post(popup, .{ .pointer_move = at });
            for ([_]bool{ true, false }) |down| post(popup, .{ .button = .{ .at = at, .button = .left, .down = down, .time_ms = 0 } });
        },
        .outside => for ([_]bool{ true, false }) |down|
            post(asked.window, .{ .button = .{ .at = .{ .x = -500, .y = -500 }, .button = .left, .down = down, .time_ms = 0 } }),
        .escape, .keys => {
            post(asked.window, .{ .key = .{ .key = .right, .down = true } });
            post(asked.window, .{ .key = .{ .key = if (asked.how == .keys) .enter else .escape, .down = true } });
        },
        .close => asked.window.hide(),
    }
}

test "asking for a color of the color map" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(0, 0, 80, 25), "");
    asked = .{ .s = &s, .window = window, .how = .click, .seen = false };
    inline for (.{ .click, .escape, .keys, .outside, .close }) |how| {
        try window.show();
        try app.check();
        asked.how = how;
        asked.seen = false;
        try app.addTimeout(0, .{ .function = answerColors });
        const got = try flitz.ColorMap.ask(&b.widget, .red);
        try expect(asked.seen);
        const wanted: ?u32 = switch (@as(@TypeOf(asked.how), how)) {
            .click => 1,
            .keys => @backingInt(flitz.Color.red) + 1,
            else => null,
        };
        try expectEqual(wanted, if (got) |c| @backingInt(c) else null);
        try expect(!s.headless.grabbed);
        try expectEqual(null, app.modal());
        try expectEqual(@as(usize, if (how == .close) 0 else 1), app.windows.items.len);
    }
}

const KeysTest = struct {
    s: Setup,
    window: *flitz.Window,
    field: *flitz.ShortcutInput,
    other: *flitz.Input,

    fn start(x: *KeysTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 100, "test");
        errdefer x.window.destroy();
        x.field = try .create(&x.window.group, .init(50, 10, 150, 24), "");
        x.field.widget.setCallback(countCall, null);
        x.other = try .create(&x.window.group, .init(50, 50, 150, 24), "");
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        _ = x.field.widget.takeFocus();
        shared.calls = 0;
    }

    fn end(x: *KeysTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn key(x: *KeysTest, k: flitz.event.Key, held: Held, down: bool) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = k, .down = down, .modifiers = held } });
        try app.check();
    }

    fn shown(x: *KeysTest, buffer: *[64]u8) []const u8 {
        return if (x.field.shown.key == .none) x.field.shown.writeHeld(buffer) else x.field.shown.write(buffer);
    }
};

test "a field for a shortcut" {
    var x: KeysTest = undefined;
    try x.start();
    defer x.end();
    const f = x.field;
    var buffer: [64]u8 = undefined;
    // Before it waits, keys do what they usually do.
    try x.key(.char('s'), .{ .ctrl = true }, true);
    try expectEqual(null, f.value);
    try x.key(.tab, .{}, true);
    try expect(x.other.widget.isFocused());
    _ = f.widget.takeFocus();
    try x.key(.enter, .{}, true);
    try expect(f.is_waiting);
    try x.s.headless.post(x.window, .{ .key = .{ .key = .enter, .down = true, .repeated = true } });
    try app.check();
    try expectText("", x.shown(&buffer));
    // Whether the system counts a key that has just gone down or up, or not.
    try x.key(.left_ctrl, .{}, true);
    try expectText("Ctrl+", x.shown(&buffer));
    try x.key(.left_shift, .{ .ctrl = true, .shift = true }, true);
    try expectText("Ctrl+Shift+", x.shown(&buffer));
    try x.key(.left_ctrl, .{ .ctrl = true, .shift = true }, false);
    try expectText("Shift+", x.shown(&buffer));
    // This would keep the user from typing.
    try x.key(.char('s'), .{ .shift = true }, true);
    try expectText("Shift+S", x.shown(&buffer));
    try expect(f.is_waiting);
    try expectEqual(0, shared.calls);
    // Also what would undo something, or go to another widget.
    try x.key(.tab, .{ .ctrl = true }, true);
    try expect(!f.is_waiting);
    try expectText("Ctrl+Tab", f.value.?.write(&buffer));
    try expectEqual(1, shared.calls);
    // While it is still held it does nothing else.
    try x.s.headless.post(x.window, .{ .key = .{ .key = .tab, .down = true, .repeated = true } });
    try app.check();
    try expect(f.widget.isFocused());
    try x.key(.tab, .{}, false);
    try x.s.headless.post(x.window, .{ .key = .{ .key = .tab, .down = true, .repeated = true } });
    try app.check();
    try expect(!f.widget.isFocused());
    _ = f.widget.takeFocus();
    // The same one again is no change.
    try x.key(.space, .{}, true);
    try x.key(.tab, .{ .ctrl = true }, true);
    try expectEqual(1, shared.calls);
    // Leaving it alone.
    try x.key(.space, .{}, true);
    try x.key(.escape, .{}, true);
    try expect(!f.is_waiting);
    try x.key(.space, .{}, true);
    try x.key(.tab, .{}, true);
    try expect(!f.is_waiting and x.other.widget.isFocused());
    try expectText("Ctrl+Tab", f.value.?.write(&buffer));
    _ = f.widget.takeFocus();
    try x.key(.backspace, .{}, true);
    try expectEqual(null, f.value);
    try expectEqual(2, shared.calls);

    const isUsual = flitz.ShortcutInput.isUsual;
    for ([_][]const u8{ "F5", "Shift+F3", "Alt+Left", "Ctrl+Delete", "Pause", "0x1008ff13" }) |t| try expect(isUsual(f, flitz.event.Shortcut.parse(t).?));
    for ([_][]const u8{ "S", "Shift+S", "Left", "Delete", "Enter", "Keypad 7", "Space", "Home" }) |t| try expect(!isUsual(f, flitz.event.Shortcut.parse(t).?));
}

fn allowsNoS(_: *flitz.ShortcutInput, s: flitz.event.Shortcut) bool {
    return s.key != flitz.event.Key.char('s');
}

test "a field for a shortcut and the mouse" {
    var x: KeysTest = undefined;
    try x.start();
    defer x.end();
    const f = x.field;
    f.allows = allowsNoS;
    _ = x.other.widget.takeFocus();
    // The first click makes it wait, and the next one stops that.
    try x.s.headless.click(x.window, 80, 20);
    try app.check();
    try expect(f.is_waiting and f.widget.isFocused());
    try x.s.headless.click(x.window, 80, 20);
    try app.check();
    try expect(!f.is_waiting);
    try x.s.headless.click(x.window, 80, 20);
    try app.check();
    try x.key(.char('s'), .{ .ctrl = true }, true);
    try expect(f.is_waiting);
    try x.key(.char('d'), .{}, true);
    try expectEqual(flitz.event.Shortcut{ .key = .char('d') }, f.value.?);
    try expectEqual(1, shared.calls);
    // The cross, but not if the button goes up somewhere else.
    for ([_]i32{ 80, 188 }) |up| {
        for ([_]i32{ 188, up }, [_]bool{ true, false }) |at, down| {
            try x.s.headless.post(x.window, .{ .pointer_move = .{ .x = at, .y = 20 } });
            try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = at, .y = 20 }, .button = .left, .down = down, .time_ms = 0 } });
        }
        try app.check();
        try expectEqual(up == 188, f.value == null);
        try expect(!f.is_waiting);
    }
    try expectEqual(2, shared.calls);
    // There is nothing to remove now.
    try x.s.headless.click(x.window, 188, 20);
    try app.check();
    try expect(f.is_waiting);
}

test "a field for a color" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const i: *flitz.ColorInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    i.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    try i.setValue(.red);
    try expectText("#ff0000", i.input.text());
    try i.setValue(null);
    try expectText("", i.input.text());
    try expectEqual(0, shared.calls);
    _ = i.input.widget.takeFocus();
    // When it is not empty any more, and when it is complete.
    try typeText(&s, window, "#ff80");
    try expectEqual(1, shared.calls);
    try expect(!i.isEmpty());
    shared.calls = 0;
    try typeText(&s, window, "00");
    try expectEqual(1, shared.calls);
    try expectEqual(0xff8000, i.value().?.pixel());
    try press(&s, window, .backspace, "");
    try expectEqual(null, i.value());
    try expectEqual(2, shared.calls);
    // What it looks like in the field and in the sample.
    try i.setValue(.rgb(0, 128, 0));
    try app.check();
    const r = i.group.widget.rect;
    try expectEqual(0x008000, window.surface.pixels[@intCast((r.y + 12) * 300 + r.right() - 14)] & 0xffffff);

    // The window, canceled and accepted.
    var a: Answer = .{ .s = &s, .key = .escape };
    try a.later();
    try s.headless.click(window, r.right() - 14, r.y + 12);
    try app.check();
    try expectEqual(0x008000, i.value().?.pixel());
    try expectEqual(2, shared.calls);
    a.key = .enter;
    try a.later();
    const alt_down: flitz.platform.Incoming = .{ .key = .{ .key = .down, .down = true, .modifiers = .{ .alt = true } } };
    a.seen.w = 0;
    try s.headless.post(window, .focus_in);
    try s.headless.post(window, alt_down);
    try app.check();
    // Accepted as it was, so there is nothing to tell.
    try expect(300 != a.seen.w and a.seen.w != 0);
    try expectEqual(0x008000, i.value().?.pixel());
    try expectEqual(2, shared.calls);
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(i.input.widget.isFocused());
    // Another one, and none, which is in the first cell.
    i.allows_none = true;
    for ([_][2]i32{ .{ 60, 30 }, .{ 9, 113 } }, 3..) |at, count| {
        color_spot = at;
        try app.addTimeout(0, .{ .function = chooseColor, .data = &s });
        try s.headless.post(window, .focus_in);
        try s.headless.post(window, alt_down);
        try app.check();
        try expectEqual(count, shared.calls);
        if (count == 3) try expect(i.value().?.pixel() != 0x008000) else try expectEqual(null, i.value());
        try expectText(if (count == 3) i.input.text() else "", i.input.selected());
        try expectEqual(count == 3, std.mem.startsWith(u8, i.input.text(), "#"));
    }
    // Without alt, and in one that the user cannot change, no window opens that this would wait for.
    try s.headless.post(window, .focus_in);
    try press(&s, window, .down, "");
    try expect(i.input.widget.isFocused());
    i.input.read_only = true;
    try s.headless.post(window, alt_down);
    try app.check();
    try expectEqual(1, app.windows.items.len);
}

var color_spot: [2]i32 = undefined;
fn chooseColor(data: ?*anyopaque) void {
    const s: *Setup = @ptrCast(@alignCast(data.?));
    const window = app.windows.items[0];
    s.headless.post(window, .focus_in) catch unreachable;
    s.headless.click(window, color_spot[0], color_spot[1]) catch unreachable;
    app.check() catch unreachable;
    press(s, window, .enter, "") catch unreachable;
}

fn destroyColor(data: ?*anyopaque) void {
    const i: *flitz.ColorInput = @ptrCast(@alignCast(data.?));
    i.group.widget.destroy();
    app.windows.items[0].hide();
}

test "a field for a color is gone while its window is open" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const i: *flitz.ColorInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try app.addTimeout(0, .{ .function = destroyColor, .data = i });
    try s.headless.click(window, 156, 22);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
}

const SuggestTest = struct {
    s: Setup,
    window: *flitz.Window,
    i: *flitz.Input,
    all: *flitz.Suggestions,

    const words = [_][]const u8{ "Berlin", "Bern", "Lisbon", "Oslo & @x", "Paris", "Bergen" };

    fn start(x: *SuggestTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 200, "test");
        x.i = try .create(&x.window.group, .init(10, 10, 150, 24), "");
        _ = try flitz.Button.create(&x.window.group, .init(200, 100, 80, 24), "Other");
        x.all = try .create(x.i, &words);
        shared.calls = 0;
        x.i.widget.when = .{ .changed = true };
        x.i.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.i.widget.takeFocus());
    }
    fn end(x: *SuggestTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn expectList(x: *SuggestTest, wanted: []const []const u8) !void {
        try expect(x.all.isOpen() and x.all.list.?.window.isShown());
        try expectEqual(wanted.len, x.all.texts.items.len);
        for (wanted, x.all.texts.items) |w, t| try expectText(w, t);
    }
    fn alt_down(x: *SuggestTest) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = .down, .down = true, .modifiers = .{ .alt = true } } });
        try app.check();
    }
};

test "suggestions while typing" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    // Those that begin with it are first.
    try typeText(&x.s, x.window, "b");
    try x.expectList(&.{ "Berlin", "Bern", "Bergen", "Lisbon" });
    try expect(x.i.widget.isFocused());
    const list = &x.all.list.?.window;
    const r = list.widget().rect;
    try expectEqual(x.window.widget().rect.x + 10, r.x);
    try expectEqual(x.window.widget().rect.y + 34, r.y);
    try expect(150 <= r.w);
    try typeText(&x.s, x.window, "er");
    try x.expectList(&.{ "Berlin", "Bern", "Bergen" });
    try expect(list.widget().rect.h < r.h);
    try expectEqual(3, shared.calls);

    // Enter belongs to the field until one is selected. The keys go around, with none between the ends.
    try press(&x.s, x.window, .enter, "");
    try expect(!x.all.isOpen());
    try expectText("ber", x.i.text());
    try x.alt_down();
    for ([_]?usize{ 0, 1, 2, null, 0 }) |wanted| {
        try press(&x.s, x.window, .down, "");
        try expectEqual(wanted, x.all.index);
    }
    for ([_]?usize{ null, 2, 1 }) |wanted| {
        try press(&x.s, x.window, .up, "");
        try expectEqual(wanted, x.all.index);
    }
    try press(&x.s, x.window, .enter, "");
    try expectText("Bern", x.i.text());
    try expect(!x.all.isOpen() and !list.isShown());
    try expectEqual(4, shared.calls);
    // As if it was typed.
    try x.i.undo();
    try expect(!std.mem.eql(u8, "Bern", x.i.text()));

    // Only what is there already, and nothing at all.
    try x.i.setText("");
    try typeText(&x.s, x.window, "Paris");
    try expect(!x.all.isOpen());
    try typeText(&x.s, x.window, "x");
    try expect(!x.all.isOpen());
    try x.i.setText("o");
    try typeText(&x.s, x.window, "s");
    try x.expectList(&.{"Oslo & @x"});
    // Escape closes the list and leaves the text.
    try press(&x.s, x.window, .escape, "");
    try expect(!x.all.isOpen());
    try expectText("os", x.i.text());
    // All of the words are only for alt with the down key.
    try press(&x.s, x.window, .backspace, "");
    try press(&x.s, x.window, .backspace, "");
    try expect(!x.all.isOpen());
    try x.alt_down();
    try expectEqual(6, x.all.texts.items.len);
    x.all.most = 2;
    try x.alt_down();
    x.all.close();
    try x.alt_down();
    try x.expectList(&.{ "Berlin", "Bern" });
    // The tab key goes on.
    try press(&x.s, x.window, .tab, "");
    try expect(!x.all.isOpen() and !x.i.widget.isFocused());
}

test "many suggestions scroll" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    const s = x.all;
    var texts: [25][3]u8 = undefined;
    var many: [25][]const u8 = undefined;
    for (&texts, &many, 0..) |*t, *word, i| word.* = try std.fmt.bufPrint(t, "a{d:0>2}", .{i});
    s.from = .{ .words = &many };
    try typeText(&x.s, x.window, "a");
    try x.expectList(&many);
    const l = s.list.?;
    const list = &l.window;
    const bar = l.area.vertical_bar;
    const view = l.area.view;
    const height = @divTrunc(view.h, 10);
    try expectEqual(10 * height, view.h);
    try expect(bar.slider.widget.visible() and !l.area.horizontal_bar.slider.widget.visible());
    try expect(view.right() <= bar.slider.widget.rect.x);

    // The one that the keys go to is seen, and no more than needed moves.
    for (0..10) |_| try press(&x.s, x.window, .down, "");
    try expectEqual(9, s.index);
    try expectEqual(0, l.area.y);
    try press(&x.s, x.window, .down, "");
    try expectEqual(height, l.area.y);
    try expectEqual(@as(f64, @floatFromInt(height)), bar.value());
    for (0..9) |_| try press(&x.s, x.window, .up, "");
    try expectEqual(1, s.index);
    try expectEqual(height, l.area.y);
    const Step = struct { flitz.event.Key, ?usize, i32 };
    for ([_]Step{
        .{ .page_down, 10, 1 }, .{ .page_down, 19, 10 }, .{ .page_down, 24, 15 }, .{ .page_down, 24, 15 }, .{ .down, null, 15 },
        .{ .down, 0, 0 },       .{ .page_up, 0, 0 },     .{ .up, null, 0 },       .{ .page_down, 9, 0 },   .{ .page_up, 0, 0 },
        .{ .up, null, 0 },      .{ .up, 24, 15 },        .{ .down, null, 15 },    .{ .page_up, 15, 15 },
    }) |step| {
        try press(&x.s, x.window, step[0], "");
        try expectEqual(step[1], s.index);
        try expectEqual(step[2] * height, l.area.y);
    }
    // Several keys before it is laid out again.
    for ([_]flitz.event.Key{ .page_up, .down }) |key| try x.s.headless.post(x.window, .{ .key = .{ .key = key, .down = true } });
    try app.check();
    try expectEqual(7, s.index);
    try expectEqual(7 * height, l.area.y);
    try press(&x.s, x.window, .enter, "");
    try expectText("a07", x.i.text());

    // It begins at the top again, and the wheel moves it. The one below the mouse is selected.
    try press(&x.s, x.window, .backspace, "");
    try expect(!bar.slider.widget.visible());
    try press(&x.s, x.window, .backspace, "");
    try expectEqual(0, l.area.y);
    try expect(bar.slider.widget.visible());
    const at = [2]i32{ view.x + 20, view.y + 2 * height + 3 };
    try wheel(&x.s, list, at[0], at[1], 1);
    try expectEqual(3 * height, l.area.y);
    try expectEqual(5, s.index);
    try expect(s.isOpen() and x.i.widget.isFocused());
    // Not beyond the ends.
    try wheel(&x.s, list, at[0], at[1], -9);
    try expectEqual(0, l.area.y);
    try wheel(&x.s, list, at[0], at[1], 0.5);
    try expect(@mod(l.area.y, height) != 0);
    const before = l.area.y;
    // Pushing the scrollbar takes none, and the field keeps the keyboard.
    const b = bar.slider.widget.rect;
    const calls = shared.calls;
    const old = s.index;
    try moveTo(&x.s, list, b.x + 5, b.bottom() - 5);
    try wheel(&x.s, list, b.x + 5, b.bottom() - 5, 1);
    try expectEqual(before + 3 * height, l.area.y);
    try expectEqual(old, s.index);
    try wheel(&x.s, list, b.x + 5, b.bottom() - 5, -1);
    try x.s.headless.click(list, b.x + 5, b.bottom() - 5);
    try app.check();
    try expectEqual(before + height, l.area.y);
    try expect(s.isOpen() and x.i.widget.isFocused());
    try expectEqual(calls, shared.calls);
    // Its knob, also if the mouse is let go over the texts.
    try mouse(&x.s, list, b.x + 5, b.y + b.w + @divTrunc(bar.slider.knob, 2), true);
    try moveTo(&x.s, list, view.x + 20, b.bottom());
    try expectEqual(15 * height, l.area.y);
    try mouse(&x.s, list, view.x + 20, b.bottom() - 5, false);
    try expect(s.isOpen());
    try expectText("a", x.i.text());
    // The next letter begins at the top.
    try typeText(&x.s, x.window, "1");
    try expectEqual(10, s.texts.items.len);
    try expectEqual(0, l.area.y);
    try expect(!bar.slider.widget.visible());
    try expectEqual(view.h, l.area.view.h);
    try press(&x.s, x.window, .backspace, "");
    try wheel(&x.s, list, at[0], at[1], 1);
    // A click takes the one that is there now.
    try x.s.headless.click(list, at[0], at[1]);
    try app.check();
    try expectText("a05", x.i.text());

    // From right to left it is at the other side. On a small screen fewer are seen, but whole ones.
    app.right_to_left = true;
    defer app.right_to_left = false;
    const field = x.i.widget.rect.moved(x.window.widget().rect.x, x.window.widget().rect.y);
    x.s.headless.screen_rect = .init(0, field.y - 2 * height, 1000, field.h + 2 * height + 5 * height + 10);
    try x.i.setText("");
    try typeText(&x.s, x.window, "a");
    try expect(b.w <= l.area.view.x and bar.slider.widget.rect.x < l.area.view.x);
    try expectEqual(5 * height, l.area.view.h);
    try expectEqual(field.bottom(), list.widget().rect.y);
    try press(&x.s, x.window, .up, "");
    try expectEqual(20 * height, l.area.y);
    // The program wants to see only a few, or to have only a few.
    s.rows = 3;
    try s.open();
    try app.check();
    try expectEqual(3 * height, l.area.view.h);
    try expectEqual(0, l.area.y);
    s.most = 3;
    try s.open();
    try app.check();
    try expectEqual(3, s.texts.items.len);
    try expect(!bar.slider.widget.visible());

    // It is as wide as the widest one needs, and the scrollbar takes nothing from that.
    const words = [_][]const u8{ "a", "ab", "a longer one that is a lot wider than the field below which it is" };
    s.from = .{ .words = &words };
    try s.open();
    const wide = list.widget().rect.w;
    try expect(field.w + b.w < wide);
    s.rows = 2;
    try s.open();
    try expectEqual(wide + b.w, list.widget().rect.w);
    try typeText(&x.s, x.window, "b");
    try expect(!s.isOpen());
    try x.i.setText("");
    s.most = 2;
    try typeText(&x.s, x.window, "a");
    try expectEqual(field.w, list.widget().rect.w);

    // The wheel moves by whole texts with another font size, too.
    const style = &flitz.Suggestions.default_style;
    const size = style.text_size;
    defer style.text_size = size;
    style.text_size = 30;
    s.from = .{ .words = &many };
    s.most = 25;
    x.s.headless.screen_rect = .sized(1000, 1000);
    try s.open();
    try app.check();
    const larger = @divExact(l.area.view.h, 2);
    try expect(height < larger);
    try wheel(&x.s, list, l.area.view.x + 20, 10, 0.5);
    try expectEqual(larger + @divTrunc(larger, 2), l.area.y);
}

test "suggestions without room do not cover the field" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    const field = x.i.widget.rect.moved(x.window.widget().rect.x, x.window.widget().rect.y);
    x.s.headless.screen_rect = .init(0, field.y - 5, 1000, field.h + 15);
    try typeText(&x.s, x.window, "ber");
    try expectEqual(field.bottom(), x.all.list.?.window.widget().rect.y);
}

test "suggestions and the mouse" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    try typeText(&x.s, x.window, "ber");
    const list = &x.all.list.?.window;
    const height = @divTrunc(list.widget().rect.h, 3);
    // It appeared below the mouse, which does not select anything.
    const at: flitz.platform.Incoming.Pointer = .{ .x = 20, .y = height + 5 };
    try x.s.headless.post(list, .{ .pointer_enter = at });
    try x.s.headless.post(list, .{ .pointer_move = at });
    try app.check();
    try expectEqual(null, x.all.index);
    try moveTo(&x.s, list, 22, height + 5);
    try expectEqual(1, x.all.index);
    try expect(x.i.widget.isFocused());
    try x.s.headless.click(list, 22, height + 5);
    try app.check();
    try expectText("Bern", x.i.text());
    try expect(!x.all.isOpen() and x.i.widget.isFocused());
    try expectEqual(4, shared.calls);

    // What closes it. Not a move of the window to where it is.
    const Closes = enum { window_hidden, click, wheel, moved, menu, hidden, inactive, focus, text, left };
    for (std.enums.values(Closes)) |how| {
        try x.i.setText("");
        _ = x.i.widget.takeFocus();
        try typeText(&x.s, x.window, "ber");
        try x.expectList(&.{ "Berlin", "Bern", "Bergen" });
        const r = x.window.widget().rect;
        try x.s.headless.post(x.window, .{ .rect = r });
        try app.check();
        try expect(x.all.isOpen());
        switch (how) {
            .window_hidden => x.window.hide(),
            .click => try x.s.headless.click(x.window, 150, 180),
            .wheel => try x.s.headless.post(x.window, .{ .wheel = .{ .at = .{ .x = 150, .y = 180 }, .dx = 0, .dy = 1 } }),
            .moved => try x.s.headless.post(x.window, .{ .rect = r.moved(5, 0) }),
            .menu => app.endGrab(app.beginGrab(&x.i.widget, x.window.handle.?)),
            .hidden => x.i.widget.hide(),
            .inactive => x.i.widget.deactivate(),
            .focus => app.setFocus(null),
            .text => try x.i.setText("Be"),
            .left => try x.s.headless.post(x.window, .focus_out),
        }
        try app.check();
        try expect(!x.all.isOpen() and !list.isShown());
        x.i.widget.show();
        x.i.widget.activate();
        if (how == .window_hidden) try x.window.show();
        if (how == .left or how == .window_hidden) try x.s.headless.post(x.window, .focus_in);
        try app.check();
    }

    // In a dialog, and it follows the field.
    app.setModal(x.window.widget());
    _ = x.i.widget.takeFocus();
    try x.i.setText("");
    try typeText(&x.s, x.window, "ber");
    const before = list.widget().rect;
    x.i.widget.resize(x.i.widget.rect.moved(3, 30));
    try app.check();
    try expectEqual(before.moved(3, 30), list.widget().rect);
    try expectEqual(before.moved(3, 30), list.system_rect);
    try moveTo(&x.s, list, 22, 2 * height + 3);
    try moveTo(&x.s, list, 22, 2 * height + 5);
    try expectEqual(2, x.all.index);
    try x.s.headless.click(list, 22, 2 * height + 5);
    try app.check();
    try expectText("Bergen", x.i.text());
    app.setModal(null);

    // The callback destroys the field while its list has the mouse.
    _ = x.i.widget.takeFocus();
    try x.i.setText("");
    try typeText(&x.s, x.window, "ber");
    x.i.widget.setCallback(destroyOther, &x.i.widget);
    try x.s.headless.click(list, 22, 5);
    try app.check();
    try expectEqual(1, x.window.group.children.items.len);
    try expectEqual(1, app.windows.items.len);
}

fn suggestTwice(s: *flitz.Suggestions, typed: []const u8, _: ?*anyopaque) flitz.Widget.Error!void {
    var buffer: [20]u8 = undefined;
    try s.add(std.fmt.bufPrint(&buffer, "{s}{s}", .{ typed, typed }) catch return);
    try s.add(typed);
    try s.add(typed);
}

test "suggestions from a function, and where they are" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    // It takes the place of the other one.
    x.all = try .createFrom(x.i, suggestTwice, null);
    try typeText(&x.s, x.window, "ab");
    try x.expectList(&.{ "abab", "ab" });
    // What was chosen is not a reason for others, but the next letter is.
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("abab", x.i.text());
    try expect(!x.all.isOpen());
    try press(&x.s, x.window, .backspace, "");
    try expect(x.all.isOpen());
    try x.i.setText("a");
    try typeText(&x.s, x.window, "b");

    // Not for numbers only, and not for more than one line.
    x.i.accepts = .integer;
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("ab", x.i.text());
    x.i.accepts = .anything;
    x.i.kind = .multiline;
    try typeText(&x.s, x.window, "c");
    try expect(!x.all.isOpen());
    x.i.kind = .normal;

    // Without room below it is above the field.
    const screen = app.screen(0, 0);
    try x.s.headless.post(x.window, .{ .rect = .init(50, screen.bottom() - 50, 300, 200) });
    try app.check();
    try typeText(&x.s, x.window, "d");
    try expectEqual(screen.bottom() - 40, x.all.list.?.window.widget().rect.bottom());
    // From right to left it is at the right side of the field, and stays on the screen.
    app.right_to_left = true;
    defer app.right_to_left = false;
    try typeText(&x.s, x.window, "eeeeee");
    try expectEqual(50 + 160, x.all.list.?.window.widget().rect.right());
    x.all.destroy();
    try expectEqual(null, x.i.suggestions);
    try typeText(&x.s, x.window, "x");

    // In the field of a combo box.
    app.right_to_left = false;
    const box: *flitz.ComboBox = try .create(&x.window.group, .init(10, 40, 150, 24), "");
    try box.add("one");
    const more: *flitz.Suggestions = try .create(box.input, &SuggestTest.words);
    try expect(box.input.widget.takeFocus());
    try typeText(&x.s, x.window, "par");
    try expect(more.isOpen());
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("Paris", box.text());
}

const TagTest = struct {
    s: Setup,
    window: *flitz.Window,
    t: *flitz.TagInput,
    other: *flitz.Button,

    fn start(x: *TagTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 200, "test");
        x.t = try .create(&x.window.group, .init(50, 10, 200, 100), "&Tags:");
        x.other = try .create(&x.window.group, .init(200, 150, 80, 24), "Other");
        x.other.widget.flags.click_to_focus = true;
        x.t.group.widget.setCallback(countCall, null);
        shared.calls = 0;
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.t.group.widget.takeFocus());
        try expect(x.t.input.widget.isFocused());
    }
    fn end(x: *TagTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn typing(x: *TagTest, text: []const u8) !void {
        try typeText(&x.s, x.window, text);
    }
    fn key(x: *TagTest, k: flitz.event.Key) !void {
        try press(&x.s, x.window, k, "");
    }
    fn paste(x: *TagTest, text: []const u8) !void {
        try x.t.input.insert(text);
        try app.check();
    }
    fn expectTags(x: *TagTest, wanted: []const []const u8, rest: []const u8) !void {
        try expectEqual(wanted.len, x.t.tags.items.len);
        for (wanted, x.t.tags.items) |w, tag| try expectText(w, tag);
        try expectText(rest, x.t.input.text());
    }
    /// In the window.
    fn cross(x: *TagTest, index: usize) [2]i32 {
        const p = x.t.places.items[index].moved(50, 10);
        return .{ if (app.right_to_left) p.x + 6 else p.right() - 6, p.centerY() };
    }
};

fn isShort(text: []const u8, data: ?*anyopaque) bool {
    const most: *const usize = @ptrCast(@alignCast(data.?));
    return text.len <= most.*;
}

test "tags from the keyboard" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    try x.typing("one");
    try expectEqual(0, shared.calls);
    try x.key(.enter);
    try x.expectTags(&.{"one"}, "");
    try expectEqual(1, shared.calls);
    try expect(t.group.widget.flags.changed);
    // Spaces around it do not count, those in it do.
    try x.typing(" two words ,");
    try x.expectTags(&.{ "one", "two words" }, "");
    try expectEqual(2, shared.calls);
    // Not twice, and nothing empty.
    try x.typing("one;,  ,");
    try x.expectTags(&.{ "one", "two words" }, "");
    try expectEqual(2, shared.calls);
    // All that is complete in what was pasted, with one callback.
    try x.paste("a, b\n; c,d");
    try x.expectTags(&.{ "one", "two words", "a", "b", "c" }, "d");
    try expectEqual(3, shared.calls);
    // The rest when the focus goes away.
    try expect(x.other.widget.takeFocus());
    try x.expectTags(&.{ "one", "two words", "a", "b", "c", "d" }, "");
    try expectEqual(4, shared.calls);

    // The backspace key first shows what it would remove.
    _ = t.group.widget.takeFocus();
    try x.key(.backspace);
    try expectEqual(5, t.current);
    try expectEqual(6, t.tags.items.len);
    try x.key(.backspace);
    try expectEqual(4, t.current);
    try x.expectTags(&.{ "one", "two words", "a", "b", "c" }, "");
    try expectEqual(5, shared.calls);
    try x.key(.left);
    try x.key(.left);
    try expectEqual(2, t.current);
    try x.key(.right);
    try expectEqual(3, t.current);
    try x.key(.home);
    try x.key(.left);
    try expectEqual(0, t.current);
    try x.key(.delete);
    try expectEqual(null, t.current);
    try x.expectTags(&.{ "two words", "a", "b", "c" }, "");
    try x.key(.left);
    try expectEqual(3, t.current);
    try x.key(.right);
    try expectEqual(null, t.current);
    // Typing goes on in the field.
    try x.key(.left);
    try x.typing("e");
    try expectEqual(null, t.current);
    try expectText("e", t.input.text());
    // Only from its beginning.
    try x.key(.backspace);
    try expectEqual(null, t.current);
    try expectText("", t.input.text());
    app.right_to_left = true;
    defer app.right_to_left = false;
    try x.key(.right);
    try expectEqual(3, t.current);
    try x.key(.left);
    try expectEqual(null, t.current);
    try hold(&x.s, x.window, .char('t'), .{ .alt = true });
    try expect(t.input.widget.isFocused());
}

test "tags that are not accepted, and those of the program" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    var most: usize = 3;
    t.accepts = .{ .function = isShort, .data = &most };
    // It stays there, to be changed.
    try x.typing("long");
    try x.key(.enter);
    try x.expectTags(&.{}, "long");
    try expectEqual(0, shared.calls);
    try expect(!try t.finish());
    try x.key(.backspace);
    try expect(try t.finish());
    try x.expectTags(&.{"lon"}, "");
    try expectEqual(1, shared.calls);
    try x.paste("wrong, a, false, b, c");
    try x.expectTags(&.{ "lon", "a", "b" }, "wrong, false, c");
    // This is still told about, although the text was changed.
    try t.input.setText("");
    try x.paste("x, yy");
    try expect(x.other.widget.takeFocus());
    try x.expectTags(&.{ "lon", "a", "b", "x", "yy" }, "");

    shared.calls = 0;
    t.accepts = null;
    try expect(!try t.add("a") and !try t.add(""));
    t.most = 6;
    try expect(try t.add("a, b"));
    try expect(!try t.add("more"));
    try expectEqual(5, t.find("a, b"));
    t.remove(0);
    try expectEqual(null, t.find("lon"));
    try expectEqual(0, shared.calls);

    // The program sets another text while something is to be added.
    t.clear();
    _ = t.group.widget.takeFocus();
    try x.typing("ab");
    try t.input.setText("c");
    try x.typing("d");
    try x.expectTags(&.{}, "cd");
    // Another program gets the keyboard, and then the window is closed.
    try x.s.headless.post(x.window, .focus_out);
    try app.check();
    try x.expectTags(&.{}, "cd");
    try x.s.headless.post(x.window, .focus_in);
    try app.check();
    try x.expectTags(&.{}, "cd");
    try expectEqual(0, shared.calls);
    try x.s.headless.post(x.window, .close);
    try app.check();
    try x.expectTags(&.{"cd"}, "");
    try expectEqual(1, shared.calls);
}

test "tags and the mouse" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    for ([_][]const u8{ "one", "two", "three" }) |tag| try expect(try t.add(tag));
    try app.check();
    // A click on the text chooses it.
    const p = t.places.items[1].moved(50, 10);
    try clickOn(&x, p.x + 8, p.centerY());
    try expectEqual(1, t.current);
    try expect(t.input.widget.isFocused());
    try x.key(.delete);
    try x.expectTags(&.{ "one", "three" }, "");
    try expectEqual(1, shared.calls);
    // Released elsewhere.
    const at = x.cross(1);
    try dragTo(&x.s, x.window, at[0], at[1], 60, 90);
    try expectEqual(2, t.tags.items.len);
    try moveTo(&x.s, x.window, at[0], at[1]);
    try expectEqual(1, t.hovered);
    try moveTo(&x.s, x.window, 280, 5);
    try expectEqual(null, t.hovered);
    // Two clicks before anything is placed again remove only one.
    for (0..2) |_| try x.s.headless.click(x.window, at[0], at[1]);
    try app.check();
    try x.expectTags(&.{"one"}, "");
    try expectEqual(2, shared.calls);
    try expect(try t.add("four"));
    try app.check();
    const last = x.cross(1);
    t.clear();
    try x.s.headless.click(x.window, last[0], last[1]);
    try app.check();
    try expectEqual(2, shared.calls);

    // The field still gets the mouse for itself.
    try x.typing("some text");
    const f = t.input.widget.rect.moved(50, 10);
    try dragTo(&x.s, x.window, f.x + 1, f.centerY(), f.right() - 3, f.centerY());
    try expectText("some text", t.input.selected());
    // Which copies it, and the middle button pastes that.
    for ([_]bool{ true, false }) |down| try x.s.headless.post(x.window, .{ .button = .{
        .at = .{ .x = f.right() - 3, .y = f.centerY() },
        .button = .middle,
        .down = down,
        .time_ms = 0,
    } });
    try app.check();
    try app.check();
    try expectText("some textsome text", t.input.text());

    // From right to left the cross is at the left.
    try t.input.setText("");
    try expect(try t.add("five"));
    app.right_to_left = true;
    defer app.right_to_left = false;
    t.group.widget.relayout();
    try app.check();
    const mirrored = x.cross(0);
    try expect(150 < mirrored[0]);
    try clickOn(&x, mirrored[0], mirrored[1]);
    try x.expectTags(&.{}, "");
    // Not while it cannot be changed.
    try expect(try t.add("six"));
    try app.check();
    const off = x.cross(0);
    t.group.widget.deactivate();
    try clickOn(&x, off[0], off[1]);
    try expectEqual(1, t.tags.items.len);
}

fn clickOn(x: *TagTest, at_x: i32, at_y: i32) !void {
    try x.s.headless.click(x.window, at_x, at_y);
    try app.check();
}

test "a field with tags is as high as its lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const t: *flitz.TagInput = try .create(g, .{}, "");
    const plain: *flitz.Input = try .create(g, .{}, "");
    plain.columns = 5;
    t.input.columns = 40;
    try g.setLayout(flitz.layout.column(&.{ fixed(t), fixed(plain), grow(flitz.layout.space) }), .{});
    try window.show();
    try app.check();
    // Like another field at first.
    const w = &t.group.widget;
    const line = plain.widget.rect.h;
    try expectEqual(line, w.rect.h);
    var buffer: [10]u8 = undefined;
    for (0..12) |i| try expect(try t.add(try std.fmt.bufPrint(&buffer, "number {d}", .{i})));
    for (0..3) |_| try app.check();
    try expect(line < w.rect.h);
    try expectEqual((try w.measure()).h, w.rect.h);
    try expectEqual(w.rect.bottom() + window.widget().scaled(5), plain.widget.rect.y);
    for (t.places.items) |p| try expect(p.right() <= w.rect.w and p.bottom() <= w.rect.h);
    try expect(t.input.widget.rect.bottom() <= w.rect.h);

    // Another width makes other lines, and then it stays as it is.
    const before = w.rect.h;
    const wide = window.widget().rect.w;
    window.widget().resize(.sized(wide * 2, 400));
    for (0..3) |_| try app.check();
    try expect(w.rect.h < before);
    try expectEqual((try w.measure()).h, w.rect.h);
    const settled = w.rect;
    window.widget().resize(.sized(wide, 400));
    for (0..3) |_| try app.check();
    try expectEqual(before, w.rect.h);
    window.widget().resize(.sized(wide * 2, 400));
    for (0..3) |_| try app.check();
    try expect(settled.eql(w.rect));
    // The window becomes higher if there is no room for them.
    window.widget().resize(.sized(wide * 2, 1));
    for (0..3) |_| try app.check();
    const low = window.widget().rect.h;
    window.widget().resize(.sized(wide, low));
    for (0..3) |_| try app.check();
    try expect(low < window.widget().rect.h);
    try expectEqual(before, w.rect.h);
    try expect(plain.widget.rect.bottom() <= window.widget().rect.h);
    window.widget().resize(.sized(wide * 2, 400));
    // One that is wider than all of the field, and no room at all.
    try expect(try t.add("another one"));
    try expect(try t.add(&@as([300]u8, @splat('m'))));
    for (0..3) |_| try app.check();
    try expect(t.places.items[t.places.items.len - 1].right() <= w.rect.w);
    w.resize(.sized(3, 3));
    try app.check();
    // Destroyed while it is about to ask for another height.
    window.widget().resize(.sized(wide, 400));
    try window.widget().layout();
    w.destroy();
    try app.check();
}

test "tags with suggestions" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const all: *flitz.Suggestions = try .create(t.input, &.{ "beach", "bear", "bee" });
    try x.typing("be");
    try expect(all.isOpen());
    try x.key(.down);
    try x.key(.down);
    try x.key(.enter);
    try x.expectTags(&.{"bear"}, "");
    try expect(!all.isOpen());
    try expectEqual(1, shared.calls);
    // Enter without one takes what was typed.
    try x.typing("be");
    try x.key(.enter);
    try x.expectTags(&.{ "bear", "be" }, "");
    try expect(!all.isOpen());
    try x.typing("b");
    const list = &all.list.?.window;
    try x.s.headless.click(list, 20, 8);
    try app.check();
    try x.expectTags(&.{ "bear", "be", "beach" }, "");
    try expect(t.input.widget.isFocused());
    // The space after a comma does not matter.
    try x.typing("new one, bee");
    try x.expectTags(&.{ "bear", "be", "beach", "new one" }, "bee");
    try x.key(.backspace);
    try expect(all.isOpen());
    try expectEqual(3, all.texts.items.len);
}

test "tags that are composed, and other separators" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    try expect(try t.add("one"));
    try x.key(.backspace);
    try expectEqual(0, t.current);
    try composeText(&x.s, x.window, "ka", 2, .{ 0, 0 });
    // Nothing of it is in the text yet.
    try expectEqual(null, t.current);
    try x.expectTags(&.{"one"}, "");
    try x.s.headless.post(x.window, .{ .composing = .{} });
    try x.s.headless.post(x.window, .{ .text = "\u{304b}, \u{304d}" });
    try app.check();
    try x.expectTags(&.{ "one", "\u{304b}" }, "\u{304d}");
    try x.key(.enter);
    try x.expectTags(&.{ "one", "\u{304b}", "\u{304d}" }, "");

    // The Arabic comma, whose first byte is that of many letters.
    t.clear();
    t.separators = "\u{60c}";
    try x.paste("\u{633}\u{644}\u{60c}a,b\u{60c}\u{627}");
    try x.expectTags(&.{ "\u{633}\u{644}", "a,b" }, "\u{627}");
}

test "the callback of a field with tags may destroy it" {
    for (0..5) |way| {
        var x: TagTest = undefined;
        try x.start();
        defer x.end();
        _ = try flitz.Suggestions.create(x.t.input, &.{"beach"});
        try expect(try x.t.add("one"));
        try app.check();
        const w = &x.t.group.widget;
        w.setCallback(destroyIt, null);
        const at = x.cross(0);
        if (way != 1) try x.typing("be");
        try expectEqual(0, shared.calls);
        switch (way) {
            0 => try x.key(.enter),
            1 => try clickOn(&x, at[0], at[1]),
            2 => _ = x.other.widget.takeFocus(),
            3 => {
                try x.key(.down);
                try x.key(.enter);
            },
            else => try x.typing(","),
        }
        try app.check();
        try expectEqual(1, shared.calls);
        try expectEqual(1, x.window.group.children.items.len);
    }
}

test "what widgets with a field have in common" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 400, "test");
    defer window.destroy();
    const g = &window.group;
    const color: *flitz.ColorInput = try .create(g, .init(100, 0, 150, 24), "&Color:");
    try color.setValue(.red);
    const date: *flitz.DateInput = try .create(g, .init(100, 30, 150, 24), "&Date:");
    try date.setValue(day(2026, 12, 24));
    const time: *flitz.TimeInput = try .create(g, .init(100, 60, 150, 24), "&Time:");
    try time.setValue(timeOf("12:00"));
    const combo: *flitz.ComboBox = try .create(g, .init(100, 90, 150, 24), "C&ombo:");
    try combo.setText("text");
    const name: *flitz.FileInput = try .create(g, .init(100, 120, 150, 50), "&File:");
    try name.setText("/some/file");
    const number: *flitz.ValueInput = try .create(g, .init(100, 180, 150, 24), "&Number:");
    const both: *flitz.ValueSlider = try .create(.horizontal, g, .init(100, 210, 150, 24), "&Slider:");
    const upright: *flitz.ValueSlider = try .create(.vertical, g, .init(100, 240, 50, 100), "&Upright:");
    const inputs = [_]*flitz.Input{ color.input, date.input, time.input, combo.input, name.input, number.input, both.input, upright.input };
    try window.show();
    try app.check();
    for (inputs, "cdtofnsu", 0..) |i, key, n| {
        const w = i.widget.parentWidget().?;
        // Above an upright slider there is no room for it.
        try expectEqual(i != upright.input, w.flags.align_left);
        // Only a combo box tells what is typed when the user is done, as an Input.
        try expectEqual(i != combo.input, w.when.changed);
        try expectEqual(i == combo.input, w.when.release);
        // The shortcut goes there and selects all of it.
        try s.headless.post(window, .{ .key = .{ .key = .char(key), .down = true, .modifiers = .{ .alt = true } } });
        try app.check();
        try expect(i.widget.isFocused());
        try expectText(i.text(), i.selected());
        // The enter key only calls back if it should, and then also for what was typed.
        shared.calls = 0;
        w.setCallback(countCall, null);
        w.when = .{ .enter_key = true };
        try press(&s, window, .enter, "");
        try expectEqual(0, shared.calls);
        i.select(0, 0);
        try typeText(&s, window, "1");
        try expectEqual(0, shared.calls);
        try press(&s, window, .enter, "");
        try expectEqual(1, shared.calls);
        try expectText(i.text(), i.selected());
        // What was typed is told when the user goes elsewhere, too.
        i.select(0, 0);
        try typeText(&s, window, "2");
        try expect(inputs[(n + 1) % inputs.len].widget.takeFocus());
        try app.check();
        // For these it is still no value, so there is nothing new.
        const is_same = i == color.input or i == date.input or i == time.input;
        try expectEqual(@as(u32, if (is_same) 1 else 2), shared.calls);
    }
    // The bar with the directories is in front of the name.
    try expect(name.group.children.items[0] == &name.bar.widget);

    // The button stays down while something is chosen.
    const w = &date.group.widget;
    const Look = struct {
        s: *Setup,
        window: *flitz.Window,
        edge: [2]u32,
        seen: u32 = 0,
        fn look(data: ?*anyopaque) void {
            const l: *@This() = @ptrCast(@alignCast(data.?));
            app.check() catch unreachable;
            l.seen = l.window.surface.at(l.edge[0], l.edge[1]);
            l.s.headless.post(app.windows.items[0], .{ .key = .{ .key = .escape, .down = true } }) catch unreachable;
        }
    };
    const at = w.rect;
    var look: Look = .{ .s = &s, .window = window, .edge = .{ @intCast(at.right() - 12), @intCast(at.y + 2) } };
    const up = window.surface.at(look.edge[0], look.edge[1]);
    try app.addTimeout(0, .{ .function = Look.look, .data = &look });
    try mouse(&s, window, at.right() - 10, at.centerY(), true);
    try mouse(&s, window, at.right() - 10, at.centerY(), false);
    // The upper edge of what is up is in the light.
    try expect(look.seen != 0 and look.seen < up);
    try app.check();
    try expectEqual(up, window.surface.at(look.edge[0], look.edge[1]));
    // It does not open if the callback of the field that is left goes elsewhere.
    const Elsewhere = struct {
        fn go(_: *flitz.Widget, data: ?*anyopaque) void {
            const i: *flitz.Input = @ptrCast(@alignCast(data.?));
            _ = i.widget.takeFocus();
        }
    };
    const first: *flitz.Input = try .create(g, .init(100, 350, 100, 24), "");
    first.widget.setCallback(Elsewhere.go, number.input);
    try expect(first.widget.takeFocus());
    try typeText(&s, window, "a");
    try mouse(&s, window, at.right() - 10, at.centerY(), true);
    try mouse(&s, window, at.right() - 10, at.centerY(), false);
    try expect(number.input.widget.isFocused());
    try expectEqual(1, app.windows.items.len);
}

/// A name that can be changed in place, of which only the left half is seen.
const NameTag = struct {
    group: flitz.Group,
    editor: ?*flitz.Input = null,
    changing: ?u32 = null,
    given: u32 = 0,
    keys: u32 = 0,
    then: enum { take, refuse, close } = .take,

    const Editing = flitz.in_place.Of(NameTag, "changing", .{ .give = give });
    const vtable: flitz.Widget.VTable = .{ .draw = draw, .handle = handle, .layout = arrange, .destroy = destroy };
    const view: flitz.Rectangle = .sized(50, 24);

    fn create(parent: *flitz.Group, rect: flitz.Rectangle) !*NameTag {
        const t = try app.gpa.create(NameTag);
        t.* = .{ .group = .init(&vtable, rect, "") };
        t.group.widget.flags.click_to_focus = true;
        errdefer t.group.widget.destroy();
        try parent.add(&t.group.widget);
        return t;
    }
    fn from(w: *flitz.Widget) *NameTag {
        return @alignCast(@fieldParentPtr("group", w.asGroup().?));
    }
    fn destroy(w: *flitz.Widget) void {
        const t = from(w);
        t.group.deinit();
        app.gpa.destroy(t);
    }
    fn start(t: *NameTag) !void {
        const i = try Editing.make(t, &flitz.Input.default_style);
        try i.setText("name");
        t.changing = 1;
        i.widget.show();
        t.group.widget.relayout();
        Editing.focus(t);
        try app.check();
    }
    fn give(t: *NameTag, _: []const u8) flitz.Widget.Error!bool {
        t.given += 1;
        if (t.then == .close) Editing.close(t);
        return t.then == .take;
    }
    fn arrange(w: *flitz.Widget) !void {
        try flitz.Widget.layoutDefault(w);
        const t = from(w);
        if (t.editor) |i| flitz.in_place.place(i, .sized(w.rect.w, w.rect.h));
        try t.group.layoutChildren();
    }
    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        if (w.damage.own()) try w.drawBox(c);
        try flitz.in_place.draw(from(w).editor, c, view, w.damage.own());
    }
    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const t = from(w);
        switch (e) {
            .focus => Editing.focus(t),
            .push => if (Editing.atMouse(t, view)) |i| return i.send(e),
            .key => t.keys += 1,
            else => return flitz.Widget.handleDefault(w, e),
        }
        return e != .key;
    }
};

test "changing a name in place" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const t: *NameTag = try .create(&window.group, .init(10, 10, 100, 24));
    const other: *flitz.Input = try .create(&window.group, .init(10, 50, 100, 24), "");
    try window.show();
    try app.check();
    const plain = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(plain);
    // Nothing happens before the first use.
    try expect(try NameTag.Editing.stop(t, true));
    NameTag.Editing.focus(t);
    try expect(t.editor == null and NameTag.Editing.atMouse(t, NameTag.view) == null);

    // It ends when the focus goes elsewhere, also if nothing was typed.
    try t.start();
    const i = t.editor.?;
    try expect(i.widget.isFocused() and !i.widget.flags.tab_to_focus);
    try expect(try flitz.in_place.widthFor(i) < 100 and 24 < try flitz.in_place.widthFor(i));
    // It is only drawn in the part that is seen.
    for (plain, window.surface.pixels, 0..) |old, new, n| {
        const x = n % 200;
        if (60 <= x) try expectEqual(old, new);
    }
    try expect(!std.mem.eql(u32, plain, window.surface.pixels));
    try s.headless.click(window, 30, 60);
    try app.check();
    try expect(t.changing == null and other.widget.isFocused() and !i.widget.visible());
    try expectEqual(0, t.given);

    // A click goes to the field only where that is seen.
    try t.start();
    i.select(0, 0);
    try s.headless.click(window, 50, 20);
    try app.check();
    try expect(0 < i.cursor);
    i.select(0, 0);
    try s.headless.click(window, 90, 20);
    try app.check();
    try expectEqual(0, i.cursor);

    // With a modifier the keys do not end it, and those that move the cursor stay in the field.
    try t.start();
    t.keys = 0;
    try hold(&s, window, .enter, .{ .ctrl = true });
    try hold(&s, window, .escape, .{ .alt = true });
    try expect(t.changing != null);
    t.keys = 0;
    try press(&s, window, .page_down, "");
    try expectEqual(0, t.keys);
    try press(&s, window, .f5, "");
    try expectEqual(1, t.keys);

    // A text that is refused stays, and all of it is selected. Elsewhere it is offered again, and then lost.
    t.then = .refuse;
    i.select(4, 4);
    try typeText(&s, window, "s");
    try press(&s, window, .enter, "");
    try expect(t.changing != null and i.widget.isFocused());
    try expectText("names", i.selected());
    try s.headless.click(window, 30, 60);
    try app.check();
    try expect(t.changing == null and other.widget.isFocused());
    try expectEqual(2, t.given);
    // It may be closed meanwhile.
    t.then = .close;
    try t.start();
    try typeText(&s, window, "s");
    try expect(try NameTag.Editing.stop(t, true));
    try expect(t.changing == null and t.group.widget.isFocused());
    try expectEqual(3, t.given);

    // Its text is arranged again if it is moved.
    try app.check();
    flitz.in_place.place(i, i.widget.rect);
    try expect(!i.widget.layout_damage.any());
    flitz.in_place.place(i, .sized(40, 24));
    try expect(i.widget.layout_damage.any());
}

test "pasting what is not UTF-8" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(10, 10, 150, 25), "");
    try window.show();
    for ([_][2][]const u8{ .{ "caf\xe9", "caf\u{e9}" }, .{ "caf\u{e9} \u{20ac}", "caf\u{e9} \u{20ac}" } }) |v| {
        try app.copy(v[0], .clipboard);
        try i.setText("");
        i.paste(.clipboard);
        try app.check();
        try expectText(v[1], i.text());
    }
}

test "dropping what is not UTF-8" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(10, 10, 150, 25), "");
    try window.show();
    try app.check();
    try expect(app.dropped(window, 50, 20, .{ .text = "caf\xe9" }));
    try app.check();
    try expectText("caf\u{e9}", i.text());
}
