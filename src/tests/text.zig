// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Fields and editors for text.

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
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const Typist = shared.Typist;
const countDark = shared.countDark;
const textWindow = shared.textWindow;
const composeText = shared.composeText;
const EditTable = shared.EditTable;
const layout = flitz.layout;
const grow = layout.grow;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const shift: flitz.event.Modifiers = .{ .shift = true };
const expectText = std.testing.expectEqualStrings;

test "typing, undo, copy and paste" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const other: *flitz.Button = try .create(&window.group, .init(200, 10, 80, 25), "&hello");
    other.widget.setCallback(countCall, null);
    const input: *flitz.Input = try .create(&window.group, .init(50, 10, 120, 25), "Text");
    input.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Fields are preferred, and letters go there instead of to the button.
    try expect(input.widget.isFocused());
    const t: Typist = .{ .s = &s, .window = window };
    const same = testing.expectEqualStrings;
    try t.text("hello world");
    try same("hello world", input.text());
    try expectEqual(0, shared.calls);

    try t.key(.left, .{ .ctrl = true, .shift = true });
    try same("world", input.selected());
    try t.key(.char('x'), ctrl);
    try same("hello ", input.text());
    try t.key(.char('v'), ctrl);
    try t.key(.char('v'), ctrl);
    try same("hello worldworld", input.text());
    // Changes that touch are undone together, as in the C++ version.
    try t.key(.char('z'), ctrl);
    try same("", input.text());
    try t.key(.char('y'), ctrl);
    try same("hello worldworld", input.text());
    try t.key(.home, .{});
    try t.text("X");
    try t.key(.char('z'), ctrl);
    try same("hello worldworld", input.text());
    try t.key(.char('z'), .{ .ctrl = true, .shift = true });
    try same("Xhello worldworld", input.text());

    try input.setText("a\u{e9}\u{20ac}b");
    try t.key(.left, .{});
    try t.key(.backspace, .{});
    try same("a\u{e9}b", input.text());
    try t.key(.backspace, .{});
    try t.key(.delete, .{});
    try t.key(.delete, .{});
    try same("a", input.text());
    try t.key(.home, .{});
    try t.key(.left, .{});
    try t.key(.backspace, .{});
    try t.key(.end, shift);
    try same("a", input.selected());

    // Also when the system sends text by itself.
    try s.headless.post(window, .{ .text = "\u{fc}" });
    try app.check();
    try same("\u{fc}", input.text());

    // Calls back when the focus leaves, once.
    try expectEqual(0, shared.calls);
    try t.key(.tab, .{});
    try expect(other.widget.isFocused());
    try expectEqual(1, shared.calls);
    try t.key(.tab, shift);
    try same("\u{fc}", input.selected());
    try expectEqual(1, shared.calls);

    input.kind = .secret;
    try t.key(.char('c'), ctrl);
    try same("world", s.headless.clipboards.get(.clipboard).items);
    input.kind = .normal;

    // The mouse: a double click takes the word, and copies it for the middle button.
    try input.setText("one two");
    try s.headless.click(window, 57, 20);
    try s.headless.click(window, 57, 20);
    try app.check();
    try same("one", input.selected());
    try same("one", s.headless.clipboards.get(.primary).items);
}

test "several lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(10, 10, 100, 60), "");
    input.kind = .multiline;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const t: Typist = .{ .s = &s, .window = window };
    try t.text("first");
    try t.key(.enter, .{});
    try t.text("ab");
    try t.key(.enter, .{});
    try t.text("third line");
    try testing.expectEqualStrings("first\nab\nthird line", input.text());
    try t.key(.home, .{});
    try expectEqual(9, input.cursor);
    try t.key(.end, .{});
    try t.key(.up, .{});
    try expectEqual(8, input.cursor);
    // Remembers where it was.
    try t.key(.up, .{});
    try expectEqual(5, input.cursor);
    try t.key(.home, ctrl);
    try t.key(.down, shift);
    try testing.expectEqualStrings("first\n", input.selected());
    for ([_]flitz.event.Key{ .page_down, .page_down, .page_up, .page_up, .up, .down }) |k| try t.key(k, .{});

    input.kind = .word_wrap;
    try input.setText("some words that do not fit into one line at all, nor into the few that can be seen at once");
    try app.check();
    try expect(10 < try countDark(window, .init(12, 40, 90, 14)));
    try t.key(.end, .{});
    try expect(5 < input.cursor and input.cursor < 25);
    try t.key(.down, .{});
    try expect(20 < input.cursor);
    try t.key(.end, ctrl);
    try app.check();
    try expect(0 < input.scroll_y);
}

test "output fields can be copied, but not changed" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const o: *flitz.Input = try .createOutput(&window.group, .init(10, 10, 100, 24), "");
    const b: *flitz.Button = try .create(&window.group, .init(10, 50, 100, 24), "&Go");
    b.widget.setCallback(countCall, null);
    shared.calls = 0;
    try o.setText("text");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(o.widget.takeFocus());
    o.select(0, 4);
    try press(&s, window, .char('g'), "g"); // It does not take the letter.
    try expectEqual(1, shared.calls);
    try press(&s, window, .delete, "");
    try hold(&s, window, .char('v'), .{ .ctrl = true });
    try hold(&s, window, .char('x'), .{ .ctrl = true });
    try app.check();
    try expectText("text", o.text());
    try expectText("text", s.headless.clipboards.get(.clipboard).items);
}

test "a new text is shown from its beginning" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 40, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(0, 0, 100, 24), "&Name:");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = i.widget.takeFocus();
    try i.setText("a text that is a lot wider than the field");
    try app.check();
    try expect(0 < i.scroll_x);
    try i.setText("short");
    try app.check();
    try expectEqual(0, i.scroll_x);
}

test "editing in a text editor" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 200);
    defer window.destroy();
    try expect(d.group.widget.isFocused());
    try typeText(&s, window, "one two");
    try press(&s, window, .enter, "");
    try press(&s, window, .tab, "");
    try typeText(&s, window, "three");
    try expectText("one two\n\tthree", d.text());
    try expectEqual(14, shared.calls);
    try hold(&s, window, .left, ctrl);
    try expectEqual(9, d.cursor);
    try hold(&s, window, .left, .{ .ctrl = true, .shift = true });
    try expectText("two\n\t", d.selected());
    try hold(&s, window, .char('x'), ctrl);
    try expectText("one three", d.text());
    try hold(&s, window, .char('v'), ctrl);
    try hold(&s, window, .char('v'), ctrl);
    try expectText("one two\n\ttwo\n\tthree", d.text());
    for (0..2) |_| try hold(&s, window, .char('z'), ctrl);
    try expectText("one three", d.text());
    try hold(&s, window, .char('y'), ctrl);
    try expectText("one two\n\tthree", d.text());
    while (0 < d.buffer.done) try hold(&s, window, .char('z'), ctrl);
    try expectText("", d.text());
    try hold(&s, window, .char('z'), ctrl);

    try d.setText("a\u{e9}c\nxy");
    try hold(&s, window, .home, ctrl);
    try press(&s, window, .right, "");
    try press(&s, window, .delete, "");
    try expectText("ac\nxy", d.text());
    // Replacing what is there, but not the end of the line.
    try press(&s, window, .insert, "");
    try typeText(&s, window, "123");
    try expectText("a123\nxy", d.text());
    try press(&s, window, .insert, "");
    try press(&s, window, .down, "");
    try expectEqual(d.buffer.len(), d.cursor);
    // Going back up it stays in the same column.
    try press(&s, window, .up, "");
    try expectEqual(4, d.cursor);
    try hold(&s, window, .char('a'), ctrl);
    try expectText(d.text(), d.selected());
    try press(&s, window, .backspace, "");
    try expectText("", d.text());
    // Only to be read.
    const count = shared.calls;
    d.editable = false;
    try d.setText("fixed");
    try typeText(&s, window, "x");
    try press(&s, window, .enter, "");
    try press(&s, window, .delete, "");
    try hold(&s, window, .char('v'), ctrl);
    try expectText("fixed", d.text());
    try expectEqual(count, shared.calls);
    // The callback may destroy it.
    d.editable = true;
    d.cursor_callback = null;
    d.group.widget.callback = .{ .function = destroyIt };
    try typeText(&s, window, "x");
    try expectEqual(0, window.group.children.items.len);
}

test "the mouse in a text" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    try d.setText("some words here\nand (more) here\nlast\n" ++ "a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\nm\nn\no\n");
    try app.check();
    const letter = d.looks[0].ascii['a'];
    const x0 = d.area.view.x + 3;
    const y0 = d.area.view.y + 5;
    const at = struct {
        fn f(x: i32, w: f32, column: f32) i32 {
            return x + @as(i32, @intFromFloat(w * column));
        }
    }.f;
    try single(&s, window, at(x0, letter, 5.2), y0, .{});
    try expectEqual(5, d.cursor);
    // The second and third click select words and lines.
    for ([_][]const u8{ "words", "some words here\n" }) |wanted| {
        for ([_]bool{ true, false }) |down| try mouse(&s, window, at(x0, letter, 5.2), y0, down);
        try expectText(wanted, d.selected());
    }
    try single(&s, window, at(x0, letter, 2.1), y0, .{});
    try single(&s, window, at(x0, letter, 3.1), y0 + d.line_height, shift);
    try expectText("me words here\nand", d.selected());
    try expectText("me words here\nand", s.headless.clipboards.get(.primary).items);
    // The middle button puts it somewhere else.
    try moveTo(&s, window, x0, y0 + 2 * d.line_height);
    for ([_]bool{ true, false }) |down| try s.headless.post(window, .{ .button = .{ .at = .{ .x = x0, .y = y0 + 2 * d.line_height }, .button = .middle, .down = down, .time_ms = 9000 } });
    try app.check();
    try expectText("me words here", d.buffer.lineText(2));
    try expectText("andlast", d.buffer.lineText(3));
    // Below the edge it goes on scrolling.
    try expectEqual(0, d.area.y);
    try hold(&s, window, .home, ctrl);
    try single(&s, window, x0, y0, .{});
    try mouse(&s, window, x0, y0, true);
    try moveTo(&s, window, x0, 130);
    const first = d.area.y;
    for (0..5) |_| try app.wait(0.06);
    try expect(first < d.area.y);
    try expect(d.mark < d.cursor);
    try mouse(&s, window, x0, 130, false);
    const stopped = d.area.y;
    try app.wait(0.06);
    try expectEqual(stopped, d.area.y);
    // The wheel, and a key brings the cursor back.
    try wheel(&s, window, 50, 50, -100);
    try expectEqual(0, d.area.y);
    try hold(&s, window, .end, ctrl);
    try expect(0 < d.area.y);
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
}

/// Everything after a "<" is in a comment, until a ">" on any line.
fn comments(_: ?*anyopaque, state: u32, line: []const u8, styles: []u8) u32 {
    var inside = state;
    for (line, styles) |c, *style| {
        styled += 1;
        if (c == '<') inside = 1;
        style.* = @intCast(inside);
        if (c == '>') inside = 0;
    }
    return inside;
}

var styled: usize = 0;

test "two displays of a text that changes at random" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var buffer: flitz.TextBuffer = .init(testing.allocator);
    defer buffer.deinit();
    const window: *flitz.Window = try .create(400, 150, "test");
    defer window.destroy();
    const styles = [_]flitz.TextDisplay.TextStyle{.{ .color = .red, .font = .courier_bold }};
    const wide = [_]flitz.TextDisplay.TextStyle{.{ .size = 17, .font = .helvetica_bold, .underline = true }};
    var all: [3]*flitz.TextDisplay = undefined;
    for (&all, 0..) |*d, i| {
        d.* = try .createEditor(&window.group, .init(@intCast(130 * i), 0, 130, 150), "");
        try d.*.setBuffer(&buffer);
    }
    all[1].setWrap(true, 0);
    all[1].setHighlighter(.{ .function = comments }, &styles);
    all[2].setWrap(true, 9);
    all[2].setHighlighter(.{ .function = comments }, &wide);
    try window.show();
    var prng: std.Random.DefaultPrng = .init(3);
    const random = prng.random();
    for (0..700) |round| {
        const d = all[random.uintLessThan(usize, 3)];
        const start = random.uintAtMost(usize, buffer.len());
        const end = @min(buffer.len(), start + random.uintLessThan(usize, if (2000 < buffer.len()) 300 else 20));
        var new: [30]u8 = undefined;
        const n = random.uintLessThan(usize, new.len);
        for (new[0..n]) |*c| c.* = "abcdef  \n\t<>\x01"[random.uintLessThan(usize, 13)];
        // Also pieces of characters.
        if (8 < n and round % 4 == 0) new[1..8].* = "\u{e9}\u{20ac}\xff\xe2".*;
        switch (random.uintLessThan(u8, 10)) {
            0 => _ = try buffer.undo(),
            1 => _ = try buffer.redo(),
            2 => try d.append(new[0..n]),
            3, 4 => try buffer.replace(start, end, new[0..n]),
            else => try d.replace(start, end, new[0..n]),
        }
        // Several changes at once, too.
        if (round % 3 == 0) continue;
        if (round % 40 == 1) window.widget().resize(.init(0, 0, random.intRangeLessThan(i32, 300, 500), 150));
        try app.check();
        for (all) |v| {
            try expect(v.cursor <= buffer.len() and v.mark <= buffer.len());
            try v.expectConsistent(random);
        }
    }
}

test "a text of many lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 400, 200);
    defer window.destroy();
    const styles = [_]flitz.TextDisplay.TextStyle{.{ .color = .red }};
    d.setHighlighter(.{ .function = comments }, &styles);
    var long: std.ArrayList(u8) = .empty;
    defer long.deinit(testing.allocator);
    const lines = 100_000;
    for (0..lines) |i| try long.print(testing.allocator, "This is line {d}.\n", .{i});
    styled = 0;
    try d.setText(long.items);
    try app.check();
    // Only a few of the lines were looked at.
    try expect(styled < 10_000);
    try expectEqual(lines + 1, d.rowCount());
    try hold(&s, window, .end, ctrl);
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    try expect(long.items.len / 2 < styled);
    // Now it is known for all of them, and stays so.
    styled = 0;
    try typeText(&s, window, "x");
    try d.buffer.insert(0, "first\n");
    try app.check();
    try expect(styled < 10_000);
    // The part that is seen stays the same.
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    // A comment that changes all of them.
    try d.buffer.insert(0, "<");
    try app.check();
    try expect(long.items.len / 2 < styled);
    // Without wrapping every line it is still known how many rows there are.
    d.setHighlighter(null, &.{});
    d.setWrap(true, 12);
    try app.check();
    try expectEqual(2 * lines + 2, d.rowCount());
    try d.insert("y");
    try app.check();
    try expectEqual(2 * lines + 2, d.rowCount());
}

test "a change above does not move what is seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    for (0..50) |i| try d.buffer.insert(d.buffer.len(), if (i % 2 == 0) "even\n" else "a line that is a bit longer than the others, and wraps\n");
    for ([_]bool{ false, true }) |wraps| {
        d.setWrap(wraps, 0);
        try app.check();
        d.area.scrollTo(0, 20 * d.line_height + 5);
        try app.check();
        const at = d.lineOfRow(20);
        const start = d.buffer.lineStart(at.line);
        try d.buffer.insert(0, "one\ntwo\n");
        try app.check();
        const now = d.lineOfRow(@intCast(@divTrunc(d.area.y, d.line_height)));
        try expectEqual(start + 8, d.buffer.lineStart(now.line));
        try expectEqual(@as(i32, 5), @mod(d.area.y, d.line_height));
        // Another width.
        window.widget().resize(.init(0, 0, 300, 100));
        d.group.widget.resize(.init(0, 0, 200, 100));
        try app.check();
        try expectEqual(now.line, d.lineOfRow(@intCast(@divTrunc(d.area.y, d.line_height))).line);
        d.group.widget.resize(.init(0, 0, 300, 100));
    }
}

test "a log stays at its end" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const d: *flitz.TextDisplay = try .create(&window.group, .{}, "");
    d.rows = 5;
    d.columns = 20;
    d.showLineNumbers(true);
    try window.group.setLayout(layout.column(&.{grow(d)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const size = window.widget().rect;
    try expectEqual((try d.group.widget.measure()).h, size.h);
    for (0..1200) |_| try d.append("message\n");
    try app.check();
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    // It does not grow with the text.
    try expect(size.eql(window.widget().rect));
    try expectEqual(size.w, (try window.widget().measure()).w);
    try d.append("message\n");
    try app.check();
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    // Not if the user looks at something else. The keys scroll.
    try expect(d.group.widget.takeFocus());
    try press(&s, window, .home, "");
    try expectEqual(0, d.area.y);
    try press(&s, window, .down, "");
    try expectEqual(d.line_height, d.area.y);
    try d.append("message\n");
    try app.check();
    try expectEqual(d.line_height, d.area.y);
    // Finding, which selects.
    try expect(d.findNext("SAGE", .{}));
    try expectEqual(3, d.mark);
    try expect(d.findNext("SAGE", .{ .backwards = true }) == false);
    try d.append("a line that is wider than the display is\n");
    try expect(d.findNext("display", .{}));
    try app.check();
    try expect(0 < d.area.x);
    try expect(d.area.horizontal_bar.slider.widget.visible());
}

test "the keys and the mouse in wrapped lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    try d.setText("aaaa bbbb cccc\nd");
    d.setWrap(true, 6);
    try app.check();
    try expectEqual(4, d.rowCount());
    // Right of the first row, which is not the start of the second one.
    try single(&s, window, 200, d.area.view.y + 5, .{});
    try expectEqual(4, d.cursor);
    try expectEqual(0, (try d.placeOf(d.cursor)).row);
    try press(&s, window, .down, "");
    try expectEqual(9, d.cursor);
    try press(&s, window, .down, "");
    try expectEqual(14, d.cursor);
    try press(&s, window, .down, "");
    try expectEqual(16, d.cursor);
    try press(&s, window, .up, "");
    try expectEqual(14, d.cursor);
    try press(&s, window, .home, "");
    try expectEqual(0, d.cursor);
    // A word that is too long is broken anywhere.
    try d.setText("abcdefghijklmnop");
    try app.check();
    try expectEqual(3, d.rowCount());
}

test "a text before it is laid out" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    // Nothing was measured for this one.
    const other: *flitz.TextDisplay = try .create(&window.group, .{}, "");
    try other.setText("one two three\nfour");
    other.setWrap(true, 5);
    try expectEqual(3, (try other.placeOf(16)).row);
    try expectEqual(16, try other.placeIn(3, (try other.placeOf(16)).x));
    other.group.widget.destroy();

    try d.setText("one two three\n\nx\ny\nz");
    d.setWrap(true, 5);
    try app.check();
    const styles = [_]flitz.TextDisplay.TextStyle{.{ .color = .red }};
    d.setHighlighter(.{ .function = comments }, &styles);
    try press(&s, window, .down, "");
    try expectEqual(4, d.cursor);
    d.setHighlighter(null, &.{});
    d.setWrap(true, 0);
    try single(&s, window, 200, d.area.view.y + 5, .{});
    try expectEqual(13, d.cursor);
    // Several events before the next layout.
    try hold(&s, window, .end, ctrl);
    try d.replace(1, d.buffer.len(), "");
    for (0..2) |_| try s.headless.post(window, .{ .key = .{ .key = .up, .text = "", .down = true } });
    try app.check();
    try expectEqual(0, d.cursor);
    // A piece of a character at the end of a line.
    try d.setText("ab\xe2\x82\nc\xff");
    try app.check();
    try hold(&s, window, .end, ctrl);
    try expectEqual(d.buffer.len(), d.cursor);
    // One step for each broken byte.
    for (0..5) |_| try press(&s, window, .left, "");
    try expectEqual(2, d.cursor);
}

fn swallowUp(_: *flitz.TextDisplay, data: ?*anyopaque) bool {
    const count: *u32 = @ptrCast(@alignCast(data));
    count.* += 1;
    return app.current.key == .up;
}

test "hooks of a text editor" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    try d.setText("a\nb");
    try app.check();
    var count: u32 = 0;
    d.key_hook = swallowUp;
    d.key_hook_data = &count;
    try hold(&s, window, .end, ctrl);
    try press(&s, window, .up, "");
    try expectEqual(3, d.cursor);
    try expectEqual(2, count);
    d.key_hook = null;
    // Told when it moves, but not if it stays.
    shared.calls = 0;
    d.cursor_callback = .{ .function = countCall };
    try press(&s, window, .up, "");
    try expectEqual(1, shared.calls);
    try hold(&s, window, .home, ctrl);
    try hold(&s, window, .home, ctrl);
    try expect(shared.calls <= 2);
    d.cursor_callback = null;
    // What is marked moves with the text.
    d.highlight(2, 3);
    try d.buffer.insert(0, "xx");
    try expectEqual([2]usize{ 4, 5 }, d.highlighted);
    // Its callback may destroy it when something is pasted.
    d.select(0, 2);
    try hold(&s, window, .char('c'), ctrl);
    d.group.widget.callback = .{ .function = destroyIt };
    try hold(&s, window, .char('v'), ctrl);
    try expectEqual(0, window.group.children.items.len);
}

test "where the text cursor is" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const inner: *flitz.Group = try .create(&window.group, .init(20, 30, 260, 160), "");
    const input: *flitz.Input = try .create(inner, .init(10, 5, 200, 24), "");
    const editor: *flitz.TextDisplay = try .createEditor(inner, .init(0, 40, 260, 120), "");
    try input.setText("abc");
    try editor.setText("one\ntwo\nthree");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = input.widget.takeFocus();
    input.select(0, 0);
    try app.check();
    const first = s.headless.text_spot;
    try expect(30 <= first.x and first.x < 36 and 35 <= first.y and first.bottom() <= 59);
    // Also with a selection, as it will be replaced.
    input.select(3, 0);
    try app.check();
    try expect(first.x + 10 < s.headless.text_spot.x);
    _ = editor.group.widget.takeFocus();
    try app.check();
    const top = s.headless.text_spot;
    try expect(20 <= top.x and top.x < 40 and 70 <= top.y and top.y < 80);
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try app.check();
    try expectEqual(top.y + editor.line_height, s.headless.text_spot.y);
    // It moves with the widgets around it.
    inner.widget.resize(.init(25, 30, 260, 160));
    try app.check();
    try expectEqual(top.x + 5, s.headless.text_spot.x);
    // Nobody else can say where it is.
    app.setTextSpot(&input.widget, .init(1, 2, 3, 4));
    window.widget().redraw();
    try app.check();
    try expectEqual(top.x + 5, s.headless.text_spot.x);
}

/// What comes next is typed where it was composed, and the difference is only the line below it.
fn expectLikeTyped(s: *Setup, window: *flitz.Window, y: i32, text: []const u8) !void {
    try composeText(s, window, text, text.len, .{ 0, 0 });
    const shown = try fieldPixels(window, y);
    defer testing.allocator.free(shown);
    try s.headless.post(window, .{ .composing = .{} });
    try s.headless.post(window, .{ .text = text });
    try app.check();
    try expectEqual(1, try differentRows(window, y, shown));
}

/// Of a field that is 200 by 24.
fn fieldPixels(window: *flitz.Window, y: i32) ![]u32 {
    var all: std.ArrayList(u32) = .empty;
    errdefer all.deinit(testing.allocator);
    for (0..24) |row| try all.appendSlice(testing.allocator, window.surface.row(10, y + @as(i32, @intCast(row)), 200));
    return all.toOwnedSlice(testing.allocator);
}

fn differentRows(window: *flitz.Window, y: i32, other: []const u32) !usize {
    const now = try fieldPixels(window, y);
    defer testing.allocator.free(now);
    var count: usize = 0;
    for (0..24) |row| count += @intFromBool(!std.mem.eql(u32, now[row * 200 ..][0..200], other[row * 200 ..][0..200]));
    return count;
}

test "composed text is shown in a field, but not a part of it" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(10, 5, 200, 24), "");
    const other: *flitz.Input = try .create(&window.group, .init(10, 40, 200, 24), "");
    const output: *flitz.Input = try .createOutput(&window.group, .init(10, 75, 200, 24), "");
    for ([_]*flitz.Input{ input, other }) |i| {
        i.widget.when = .{ .changed = true };
        i.widget.callback = .{ .function = countCall };
    }
    try input.setText("abcd");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = input.widget.takeFocus();
    input.select(2, 2);
    try app.check();
    shared.calls = 0;
    const spot = s.headless.text_spot;
    const before = try fieldPixels(window, 5);
    defer testing.allocator.free(before);
    // The text after it moves, and the input method hears where it begins.
    try composeText(&s, window, "xyz", 3, .{ 0, 0 });
    try expectText("abcd", input.text());
    try expectEqual(spot, s.headless.text_spot);
    try expect(2 < try differentRows(window, 5, before));
    // As if it was typed, except for the line below it.
    {
        const same: *flitz.Input = try .create(&window.group, .init(10, 110, 200, 24), "");
        defer same.widget.destroy();
        try same.setText("abxyzcd");
        try composeText(&s, window, "", 0, .{ 0, 0 });
        _ = same.widget.takeFocus();
        same.select(5, 5);
        try app.check();
        const typed = try fieldPixels(window, 110);
        defer testing.allocator.free(typed);
        _ = input.widget.takeFocus();
        input.select(2, 2);
        try composeText(&s, window, "xyz", 3, .{ 0, 0 });
        try expectEqual(1, try differentRows(window, 5, typed));
        // A thicker one below the chosen part.
        try composeText(&s, window, "xyz", 3, .{ 1, 3 });
        try expectEqual(2, try differentRows(window, 5, typed));
        try expect(spot.x < s.headless.text_spot.x);
    }
    try expectEqual(0, shared.calls);
    // It takes the place of the selection, which is back if nothing comes of it.
    input.select(1, 3);
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expectText("bc", input.selected());
    try composeText(&s, window, "", 0, .{ 0, 0 });
    try expectText("bc", input.selected());
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.post(window, .{ .composing = .{} });
    try s.headless.post(window, .{ .text = "XYZ" });
    try app.check();
    try expectText("aXYZd", input.text());
    try expectEqual(1, shared.calls);
    try expect(app.composedIn(&input.widget) == null);
    try input.undo();
    try expectText("abcd", input.text());

    // Where the direction changes the cursor is beside it.
    input.select(2, 2);
    try expectLikeTyped(&s, window, 5, "\u{5d0}\u{5d1}");
    try input.setText("abcd");

    // Another widget with the focus ends it. What the input method keeps goes where it was.
    shared.calls = 0;
    input.select(4, 4);
    s.headless.composed_kept = "kept";
    s.headless.composing_ended = 0;
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    _ = other.widget.takeFocus();
    try expectEqual(1, s.headless.composing_ended);
    try expectText("abcdkept", input.text());
    try expectText("", other.text());
    try expectEqual(1, shared.calls);
    try expect(app.composedIn(&other.widget) == null);
    // So does a click, and that the window loses the keyboard.
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.click(window, 200, 50);
    try app.check();
    try expectEqual(2, s.headless.composing_ended);
    try expectText("kept", other.text());
    try expectEqual(4, other.cursor);
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.post(window, .focus_out);
    try app.check();
    try expectEqual(3, s.headless.composing_ended);
    try expectText("keptkept", other.text());
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expectEqual(3, s.headless.composing_ended);
    try s.headless.post(window, .focus_in);
    // Not if it comes to another window, or while a menu has the keys.
    const second: *flitz.Window = try .create(100, 100, "second");
    try second.show();
    try composeText(&s, second, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&other.widget) == null);
    second.destroy();
    const saved = app.beginGrab(window.widget(), window.handle.?);
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&other.widget) == null);
    app.endGrab(saved);
    _ = other.widget.takeFocus();
    // Not in what only shows text.
    _ = output.widget.takeFocus();
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&output.widget) == null);
    // Nobody gets it if the widget goes away.
    const last: *flitz.Input = try .create(&window.group, .init(10, 110, 200, 24), "");
    try app.check();
    _ = last.widget.takeFocus();
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&last.widget) != null);
    last.widget.destroy();
    try expectEqual(4, s.headless.composing_ended);
    try app.check();
}

test "what is composed gets into cells and numbers before they lose the focus" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var m: EditTable = .{};
    defer m.list.deinit(gpa);
    for (0..3) |i| try m.list.append(gpa, .{ .number = @intCast(2 * i) });
    const window: *flitz.Window = try .create(320, 240, "test");
    defer window.destroy();
    const t: *flitz.Table = try .create(&window.group, .init(10, 10, 300, 120), "");
    const other: *flitz.Input = try .create(&window.group, .init(100, 200, 100, 25), "");
    const number: *flitz.ValueInput = try .create(&window.group, .init(100, 160, 100, 25), "");
    m.table = t;
    try t.setColumns(&.{.{ .label = "Name", .width = 90, .editable = true }});
    try t.setSource(.{ .context = &m, .vtable = &.{ .rows = EditTable.rows, .cell = EditTable.cell, .edit = EditTable.edit } });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    s.headless.composed_kept = "42";
    try expect(try t.startEdit(1, 0));
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&t.editor.?.widget) != null);
    _ = other.widget.takeFocus();
    try expect(t.editing == null);
    try expectText("42", m.name(1));
    try expectEqual(1, m.edits);

    number.input.select(number.input.text().len, 0);
    _ = number.input.widget.takeFocus();
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    _ = other.widget.takeFocus();
    try expectEqual(42, number.value());

    // The callback destroys what was going to get the focus.
    const last: *flitz.Input = try .create(&window.group, .init(210, 200, 100, 25), "");
    other.widget.when = .{ .changed = true };
    other.widget.callback = .{ .function = destroyOther, .data = &last.widget };
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    app.setFocus(&last.widget);
    try expect(app.focus() == &other.widget);
    try expectText("42", other.text());
    try app.check();
}

fn destroyWindowOf(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.destroy();
}

test "a window that goes away when composing ends" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    const input: *flitz.Input = try .create(&window.group, .init(10, 5, 200, 24), "");
    input.widget.when = .{ .changed = true };
    input.widget.callback = .{ .function = destroyWindowOf };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = input.widget.takeFocus();
    s.headless.composed_kept = "kept";
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 100, .y = 100 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expectEqual(0, app.windows.items.len);
}

test "composed text in an editor" {
    var prng: std.Random.DefaultPrng = .init(5);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 400, "test");
    defer window.destroy();
    const editor: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, 200, 150), "");
    const other: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 200, 200, 150), "");
    editor.setWrap(true, 0);
    other.setWrap(true, 0);
    try editor.setText("one\ntwo words\nthree");
    try other.setBuffer(editor.buffer);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = editor.group.widget.takeFocus();
    editor.select(7, 7);
    try app.check();
    shared.calls = 0;
    editor.group.widget.when = .{ .changed = true };
    editor.group.widget.callback = .{ .function = countCall };
    const spot = s.headless.text_spot;
    const word = try editor.placeOf(8);
    try expectEqual(3, editor.rowCount());
    try composeText(&s, window, "xyz", 3, .{ 0, 0 });
    try expectText("one\ntwo words\nthree", editor.text());
    try expectEqual(spot, s.headless.text_spot);
    const moved = try editor.placeOf(8);
    try expect(word.x + 10 < moved.x and moved.row == word.row);
    try expectEqual(word.x, (try other.placeOf(8)).x);
    // The mouse finds what is around it.
    try expectEqual(8, try editor.placeIn(1, moved.x + 0.1));
    try expectEqual(6, try editor.placeIn(1, (try editor.placeOf(6)).x + 0.1));
    try expectEqual(7, try editor.placeIn(1, word.x + 0.1));
    // It takes more rows, and that is over afterwards.
    try composeText(&s, window, "long words that need much more than a line", 0, .{ 5, 10 });
    try expect(3 < editor.rowCount());
    try expectEqual(3, other.rowCount());
    try expect(spot.x < s.headless.text_spot.x);
    try editor.expectConsistent(prng.random());
    // Also when the lines before it change meanwhile.
    try editor.buffer.insert(0, "new\nlines\n");
    try app.check();
    try expect(5 < editor.rowCount());
    try editor.buffer.insert(0, "new\nlines\n");
    // Before the next layout.
    app.dispatch(window, .{ .composing = .{} });
    try app.check();
    try expectEqual(7, editor.rowCount());
    try expectEqual(0, shared.calls);
    try editor.setText("one\ntwo words\nthree");
    // The selection goes at once.
    editor.select(1, 6);
    try composeText(&s, window, "x", 1, .{ 0, 0 });
    try expectText("oo words\nthree", editor.text());
    try expectEqual(1, shared.calls);
    try s.headless.post(window, .{ .composing = .{} });
    try s.headless.post(window, .{ .text = "X" });
    try app.check();
    try expectText("oXo words\nthree", editor.text());
    // With a highlighter, and in Hebrew.
    try editor.setText("abcccd");
    editor.group.widget.resize(.init(10, 0, 200, 150));
    editor.setHighlighter(.{ .function = markC }, &.{.{ .background = .rgb(0, 255, 0) }});
    editor.select(1, 1);
    try expectLikeTyped(&s, window, 0, "xyz");
    try expectLikeTyped(&s, window, 0, "\u{5d0}\u{5d1}");
    try editor.setText("\u{5d0}\u{5d1} abc\nthree");
    editor.select(2, 2);
    try composeText(&s, window, "\u{5d2}\u{5d3}", 2, .{ 0, 2 });
    try app.check();
    try editor.expectConsistent(prng.random());
    editor.editable = false;
    try composeText(&s, window, "x", 1, .{ 0, 0 });
    try expect(app.composedIn(&editor.group.widget) == null);
}

fn markC(_: ?*anyopaque, _: u32, line: []const u8, styles: []u8) u32 {
    for (line, styles) |c, *style| style.* = @intFromBool(c == 'c');
    return 0;
}

test "a field scrolls back when all of its text fits again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 40, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(0, 0, 80, 24), "");
    try i.setText("some words that are too long");
    try window.show();
    try app.check();
    const far = i.scroll_x;
    try expect(0 < far);
    i.widget.resize(.init(0, 0, 100, 24));
    try app.check();
    // The end stays where it was seen.
    try expectEqual(far - 20, i.scroll_x);
    i.widget.resize(.init(0, 0, 300, 24));
    try app.check();
    try expectEqual(0, i.scroll_x);
}

fn fieldFor(s: *Setup, kind: flitz.Input.Kind) !struct { *flitz.Window, *flitz.Input } {
    try s.start();
    const window: *flitz.Window = try .create(300, 100, "test");
    const input: *flitz.Input = try .create(&window.group, .init(50, 10, 120, 60), "");
    input.kind = kind;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    return .{ window, input };
}

test "undo after nothing was pasted" {
    var s: Setup = undefined;
    const window, const input = try fieldFor(&s, .normal);
    defer flitz.deinit();
    defer window.destroy();
    const t: Typist = .{ .s = &s, .window = window };
    try app.copy("\n", .clipboard);
    try t.text("abc");
    try t.key(.home, .{});
    try t.key(.char('v'), ctrl);
    try expectText("abc", input.text());
    try t.key(.char('z'), ctrl);
    // That of the typing.
    try expectText("", input.text());
}

test "a new line in a field that is only for reading" {
    var s: Setup = undefined;
    const window, const input = try fieldFor(&s, .multiline);
    defer flitz.deinit();
    defer window.destroy();
    input.read_only = true;
    try input.setText("abc");
    _ = input.widget.takeFocus();
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.char('o'), ctrl);
    try expectText("abc", input.text());
}

test "a shorter text while something is dragged over a field" {
    var s: Setup = undefined;
    const window, const input = try fieldFor(&s, .normal);
    defer flitz.deinit();
    defer window.destroy();
    try input.setText("a long text in here");
    try app.check();
    try expect(app.dragOver(window, 165, 20, .text));
    try app.check();
    try input.setText("a");
    try app.check();
}

test "lines above the view are removed" {
    for ([_]bool{ false, true }) |wraps| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(300, 200, "test");
        defer window.destroy();
        const d: *flitz.TextDisplay = try .create(&window.group, .init(0, 0, 300, 200), "");
        d.setWrap(wraps, 0);
        var all: std.ArrayList(u8) = .empty;
        defer all.deinit(testing.allocator);
        for (0..1000) |i| try all.print(testing.allocator, "line {d}\n", .{i});
        try d.setText(all.items);
        try window.show();
        try app.check();
        d.area.scrollTo(0, 800 * d.line_height);
        try app.check();
        const top = d.lineOfRow(@intCast(@divTrunc(d.area.y, d.line_height))).line;
        try expectText("line 800", d.buffer.lineText(top));
        // The first 600 lines go away, as when a log is trimmed.
        try d.buffer.replace(0, d.buffer.lineStart(600), "");
        try app.check();
        const now = d.lineOfRow(@intCast(@divTrunc(d.area.y, d.line_height))).line;
        try expectText("line 800", d.buffer.lineText(now));
    }
}

test "another text size while it is scrolled" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    defer app.setTextScale(1);
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const d: *flitz.TextDisplay = try .create(&window.group, .init(0, 0, 300, 200), "");
    for (0..1000) |i| {
        var b: [20]u8 = undefined;
        try d.append(try std.fmt.bufPrint(&b, "line {d}\n", .{i}));
    }
    try window.show();
    try app.check();
    d.area.scrollTo(0, 500 * d.line_height);
    try app.check();
    const height = d.line_height;
    app.setTextScale(2);
    try app.check();
    try expect(height < d.line_height);
    try expectEqual(500, @divTrunc(d.area.y, d.line_height));
    app.setTextScale(1);
    try app.check();
    // Only the space between the lines.
    try d.group.widget.setStyle(.leading, 30);
    d.group.widget.relayout();
    try app.check();
    try expectEqual(500, @divTrunc(d.area.y, d.line_height));
    const e: *flitz.TextDisplay = try .create(&window.group, .init(0, 0, 300, 200), "");
    try e.group.widget.setStyle(.leading, 30);
    try app.check();
    try expectEqual(e.line_height, d.line_height);
    try expectEqual(e.baseline, d.baseline);
}

fn closePage(d: *flitz.TextDisplay, _: ?*anyopaque) bool {
    // As when a tab is closed.
    d.group.widget.parent.?.widget.destroy();
    return true;
}
test "a hook for keys closes the text" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const page: *flitz.Group = try .create(&window.group, .init(0, 0, 300, 200), "");
    const d: *flitz.TextDisplay = try .create(page, .init(0, 0, 300, 200), "");
    d.key_hook = closePage;
    try window.show();
    try s.headless.post(window, .focus_in);
    _ = d.group.widget.takeFocus();
    try app.check();
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.char('w'), ctrl);
    try expectEqual(0, window.group.children.items.len);
}

test "a new line behind the cursor" {
    var s: Setup = undefined;
    const window, const input = try fieldFor(&s, .multiline);
    defer flitz.deinit();
    defer window.destroy();
    try input.setText("abcd");
    _ = input.widget.takeFocus();
    input.select(2, 2);
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.char('o'), ctrl);
    try expectText("ab\ncd", input.text());
    try expect(input.cursor == 2 and input.mark == 2);
    try t.key(.char('z'), ctrl);
    try expectText("abcd", input.text());
}

test "another text while something is dragged over it" {
    for ([_][]const u8{ "a", "", "\u{5d0}" }) |new| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(300, 200, "test");
        defer window.destroy();
        const d: *flitz.TextDisplay = try .create(&window.group, .init(0, 0, 300, 200), "");
        d.editable = true;
        try d.setText("a long text in here\nand more \u{5d0}\u{5d1}\u{5d2}");
        try window.show();
        try app.check();
        try expect(app.dragOver(window, 250, 20, .text));
        try app.check();
        try d.setText(new);
        try app.check();
    }
}
