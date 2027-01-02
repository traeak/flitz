// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lines that keep coming.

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

/// Lines that are made when they are asked for.
const Numbers = struct {
    /// The number of the first one, and how many there are.
    first: usize = 0,
    n: usize,
    lowest: usize = std.math.maxInt(usize),
    highest: usize = 0,
    buffer: [40]u8 = undefined,

    fn source(k: *Numbers) flitz.LogView.Source {
        return .{ .context = k, .vtable = &.{ .count = count, .line = line } };
    }
    fn count(context: *anyopaque) usize {
        return @as(*Numbers, @ptrCast(@alignCast(context))).n;
    }
    fn line(context: *anyopaque, i: usize) flitz.Widget.Error!flitz.LogView.Line {
        const k: *Numbers = @ptrCast(@alignCast(context));
        std.debug.assert(i < k.n);
        k.lowest = @min(k.lowest, i);
        k.highest = @max(k.highest, i);
        return .{ .text = std.fmt.bufPrint(&k.buffer, "Line {d}", .{k.first + i}) catch unreachable };
    }
};

var selections: u32 = 0;
var activations: u32 = 0;
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *flitz.LogView = @ptrCast(@alignCast(data.?));
    if (v.reason == .selected) selections += 1 else activations += 1;
}

const LogTest = struct {
    s: Setup,
    window: *flitz.Window,
    v: *flitz.LogView,
    numbers: Numbers,

    /// With room for five lines.
    fn begin(t: *LogTest, n: usize) !void {
        try t.s.start();
        t.numbers = .{ .n = n };
        t.window = try .create(700, 400, "test");
        t.v = try .create(&t.window.group, .{}, "");
        t.v.wanted_rows = 5;
        t.v.setSource(t.numbers.source());
        const w = &t.v.group.widget;
        w.setCallback(note, t.v);
        try w.fit();
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        _ = w.takeFocus();
        try app.check();
        selections = 0;
        activations = 0;
    }
    fn end(t: *LogTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    fn expectView(t: *LogTest, start: usize, last: usize) !void {
        try app.check();
        try expectEqual([2]usize{ start, last }, t.v.inView());
    }
    fn expectSelected(t: *LogTest, start: usize, last: usize) !void {
        try expectEqual([2]usize{ start, last }, t.v.selected());
    }
    /// The middle of a row in the view.
    fn row(t: *LogTest, i: i32) [2]i32 {
        const r = t.v.area.view;
        return .{ r.x + 20, r.y + i * t.v.line + @divTrunc(t.v.line, 2) };
    }
    fn click(t: *LogTest, i: i32, modifiers: flitz.event.Modifiers) !void {
        const p = t.row(i);
        try single(&t.s, t.window, p[0], p[1], modifiers);
    }
    fn at(t: *LogTest, i: i32, down: bool) !void {
        const p = t.row(i);
        if (down) app.current.is_click = false;
        try mouse(&t.s, t.window, p[0], p[1], down);
    }
    /// More of them at the end, and less at the start.
    fn change(t: *LogTest, gone: usize, new: usize) !void {
        t.numbers.first += gone;
        t.numbers.n -= gone;
        if (0 < gone) t.v.linesRemoved(gone);
        t.numbers.n += new;
        t.v.changed();
        try app.check();
    }
    fn clipboard(t: *LogTest, which: flitz.event.Clipboard, expected: []const u8) !void {
        try testing.expectEqualStrings(expected, t.s.headless.clipboards.get(which).items);
    }
};

test "a log only asks for lines that can be seen" {
    var t: LogTest = undefined;
    try t.begin(1_000_000);
    defer t.end();
    // It begins at the end.
    try t.expectView(999_995, 1_000_000);
    try expectEqual([2]usize{ 999_995, 999_999 }, .{ t.numbers.lowest, t.numbers.highest });
    t.numbers.lowest = 1_000_000;
    t.numbers.highest = 0;
    try hold(&t.s, t.window, .home, .{});
    try t.expectView(0, 5);
    try expectEqual([2]usize{ 0, 4 }, .{ t.numbers.lowest, t.numbers.highest });
}

test "the end of a log stays in view until the user goes away from it" {
    var t: LogTest = undefined;
    try t.begin(3);
    defer t.end();
    try t.expectView(0, 3);
    try t.change(0, 7);
    try t.expectView(5, 10);
    // Up by three lines, and they stay.
    const p = t.row(2);
    try wheel(&t.s, t.window, p[0], p[1], -1);
    try t.expectView(2, 7);
    try t.change(0, 10);
    try t.expectView(2, 7);
    // Also if older ones are gone, until these are the oldest.
    try t.change(2, 0);
    try t.expectView(0, 5);
    try wheel(&t.s, t.window, p[0], p[1], 1);
    try t.expectView(3, 8);
    try t.change(1, 5);
    try t.expectView(2, 7);
    try t.change(9, 0);
    try t.expectView(0, 5);
    // Back at the end it goes on.
    try wheel(&t.s, t.window, p[0], p[1], 100);
    try t.expectView(t.numbers.n - 5, t.numbers.n);
    try t.change(0, 1);
    try t.expectView(t.numbers.n - 5, t.numbers.n);
    try t.change(4, 6);
    try t.expectView(t.numbers.n - 5, t.numbers.n);
    // Another size makes no difference.
    const w = &t.v.group.widget;
    w.resize(.init(0, 0, w.rect.w, w.rect.h - 2 * t.v.line));
    try t.expectView(t.numbers.n - 3, t.numbers.n);
    w.resize(.init(0, 0, w.rect.w, w.rect.h + 2 * t.v.line));
    try t.expectView(t.numbers.n - 5, t.numbers.n);
    // Scrolling before the next layout.
    t.numbers.first += 3;
    t.numbers.n -= 3;
    t.v.linesRemoved(3);
    t.v.area.scrollBy(0, 1);
    try t.change(0, 4);
    try t.expectView(t.numbers.n - 5, t.numbers.n);
    // There is no other place than the end if all of them have room.
    try wheel(&t.s, t.window, p[0], p[1], -1);
    try t.change(t.numbers.n - 2, 0);
    try t.change(0, 20);
    try t.expectView(17, 22);
    t.v.follow = false;
    try t.change(0, 3);
    try t.expectView(17, 22);
}

test "selecting lines of a log" {
    var t: LogTest = undefined;
    try t.begin(20);
    defer t.end();
    const v = t.v;
    try t.expectSelected(0, 0);
    try t.click(1, .{});
    try t.expectSelected(16, 17);
    try t.click(3, .{ .shift = true });
    try t.expectSelected(16, 19);
    try expectEqual(2, selections);
    try t.clipboard(.primary, "Line 16\nLine 17\nLine 18");
    try hold(&t.s, t.window, @fromBackingInt('c'), .{ .ctrl = true });
    try t.clipboard(.clipboard, "Line 16\nLine 17\nLine 18");
    // While the mouse is held the lines stay below it.
    try t.at(0, true);
    try t.change(0, 5);
    try t.expectView(15, 20);
    const p = t.row(2);
    try moveTo(&t.s, t.window, p[0], p[1]);
    try t.expectSelected(15, 18);
    try t.change(1, 0);
    try t.expectSelected(14, 17);
    try t.at(2, false);
    try t.expectView(19, 24);
    try t.expectSelected(14, 17);
    // The escape key brings back what was there before.
    try t.at(1, true);
    try t.expectSelected(20, 21);
    try press(&t.s, t.window, .escape, "");
    try t.at(1, false);
    try t.expectSelected(14, 17);
    try t.at(1, true);
    try t.change(1, 1);
    try press(&t.s, t.window, .escape, "");
    try t.at(1, false);
    try t.expectSelected(13, 16);
    try t.change(0, 1);
    v.select(14, 17);
    try t.change(0, 1);
    // Those that are gone are not selected any more.
    try t.change(15, 0);
    try t.expectSelected(0, 2);
    try t.change(2, 0);
    try t.expectSelected(0, 0);
    try expectEqual(null, v.cursor);
    // The program does not call itself.
    selections = 0;
    v.select(1, 3);
    try t.expectSelected(1, 3);
    v.select(3, 3);
    try t.expectSelected(0, 0);
    try expectEqual(0, selections);
    // Below the last one.
    v.select(1, 3);
    try t.change(t.numbers.n - 3, 0);
    try t.click(4, .{});
    try t.expectSelected(0, 0);
}

test "dragging over the edge of a log" {
    var t: LogTest = undefined;
    try t.begin(20);
    defer t.end();
    try t.at(2, true);
    const p = t.row(0);
    try moveTo(&t.s, t.window, p[0], -40);
    try t.expectSelected(15, 18);
    for (0..3) |_| _ = t.v.group.widget.handle(.timeout);
    try t.expectSelected(12, 18);
    try t.expectView(12, 17);
    // The other way, to the end and no further.
    try moveTo(&t.s, t.window, p[0], 390);
    for (0..30) |_| _ = t.v.group.widget.handle(.timeout);
    try t.expectSelected(17, 20);
    try mouse(&t.s, t.window, p[0], 390, false);
    try expect(!t.v.group.widget.hasTimeout());
}

test "keys and double clicks in a log" {
    var t: LogTest = undefined;
    try t.begin(20);
    defer t.end();
    const v = t.v;
    const Step = struct { flitz.event.Key, bool, usize, usize };
    for ([_]Step{
        // The last one that is seen.
        .{ .up, false, 19, 20 },
        .{ .up, false, 18, 19 },
        .{ .up, true, 17, 19 },
        .{ .page_up, false, 13, 14 },
        .{ .down, true, 13, 15 },
        .{ .page_down, false, 18, 19 },
        .{ .page_down, false, 19, 20 },
        .{ .down, false, 19, 20 },
        .{ .home, true, 0, 20 },
        .{ .page_up, false, 0, 1 },
        .{ .end, false, 19, 20 },
    }) |step| {
        try hold(&t.s, t.window, step[0], .{ .shift = step[1] });
        try t.expectSelected(step[2], step[3]);
        const seen = v.inView();
        try expect(seen[0] <= v.cursor.? and v.cursor.? < seen[1]);
    }
    try hold(&t.s, t.window, @fromBackingInt('a'), .{ .ctrl = true });
    try t.expectSelected(0, 20);
    // Going to the end with the keys is as good as with the wheel.
    try hold(&t.s, t.window, .end, .{});
    try t.change(0, 5);
    try t.expectView(20, 25);
    // Without a cursor the first one that is seen.
    v.select(0, 0);
    try hold(&t.s, t.window, .down, .{});
    try t.expectSelected(20, 21);

    try expectEqual(0, activations);
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(0, activations);
    v.group.widget.when.enter_key = true;
    try press(&t.s, t.window, .enter, "\r");
    try expectEqual(1, activations);
    try t.click(1, .{});
    try expectEqual(1, activations);
    for ([_]bool{ true, false }) |down| {
        const p = t.row(1);
        try mouse(&t.s, t.window, p[0], p[1], down);
    }
    try expectEqual(2, activations);
    // One click each on two lines, as new ones came meanwhile.
    try hold(&t.s, t.window, .end, .{});
    for (0..2) |_| {
        const p = t.row(1);
        for ([_]bool{ true, false }) |down| try mouse(&t.s, t.window, p[0], p[1], down);
        try t.change(0, 1);
    }
    try expectEqual(2, activations);
    try t.click(2, .{});
    app.current.is_click = true;
    for ([_]bool{ true, false }) |down| {
        const p = t.row(3);
        try mouse(&t.s, t.window, p[0], p[1], down);
    }
    try expectEqual(2, activations);
}

test "a log that keeps its lines" {
    var t: LogTest = undefined;
    try t.begin(0);
    defer t.end();
    const v = t.v;
    try hold(&t.s, t.window, .down, .{});
    try expectEqual(null, v.cursor);
    v.setSource(null);
    v.max_lines = 4;
    try v.addLine(.{ .text = "One" });
    try v.addLine(.{ .text = "Two\r\nThree\n", .color = .red });
    try v.addLine(.{ .text = "" });
    try app.check();
    try expectEqual(4, v.count);
    for ([_][]const u8{ "One", "Two", "Three", "" }, 0..) |text, i| {
        const line = try v.lineAt(i);
        try testing.expectEqualStrings(text, line.text);
        try expectEqual(@as(?flitz.Color, if (i == 1 or i == 2) .red else null), line.color);
    }
    // The oldest ones go.
    v.select(1, 2);
    try v.addLine(.{ .text = "Four" });
    try expectEqual(4, v.count);
    try t.expectSelected(0, 1);
    try testing.expectEqualStrings("Two", (try v.lineAt(0)).text);
    for (0..100) |i| {
        var buffer: [20]u8 = undefined;
        try v.addLine(.{ .text = try std.fmt.bufPrint(&buffer, "{d}", .{i}) });
        try expect(v.kept.items.len < 10);
    }
    try testing.expectEqualStrings("96", (try v.lineAt(0)).text);
    try t.expectSelected(0, 0);
    // More at once than there may be.
    try v.addLine(.{ .text = "a\nb\nc\nd\ne\nf\ng\nh\ni\nj" });
    try t.expectView(0, 4);
    try testing.expectEqualStrings("g", (try v.lineAt(0)).text);
    v.clear();
    try app.check();
    try expectEqual(0, v.count);
}

test "a log with larger text" {
    var t: LogTest = undefined;
    try t.begin(100);
    defer t.end();
    try hold(&t.s, t.window, .home, .{});
    t.v.area.scrollTo(0, 40 * t.v.line);
    try app.check();
    try expectEqual(40, t.v.inView()[0]);
    app.setTextScale(2);
    defer app.setTextScale(1);
    try app.check();
    try expectEqual(40, t.v.inView()[0]);
    try hold(&t.s, t.window, .end, .{});
    app.setTextScale(1);
    try app.check();
    try expectEqual(100, t.v.inView()[1]);
}

test "finding lines in a log" {
    var t: LogTest = undefined;
    try t.begin(30);
    defer t.end();
    const v = t.v;
    try expectEqual(1, try v.find("line 1", 0, .forward));
    try expectEqual(10, try v.find("line 1", 2, .forward));
    try expectEqual(20, try v.find("Line 20", 20, .forward));
    try expectEqual(null, try v.find("Line 20", 21, .forward));
    try expectEqual(20, try v.find("Line 20", 1000, .backward));
    try expectEqual(20, try v.find("Line 20", 20, .backward));
    try expectEqual(null, try v.find("Line 20", 19, .backward));
    try expectEqual(null, try v.find("Line 20", 30, .forward));
    // It can be shown without being selected.
    v.show(3);
    try t.expectView(3, 8);
    try t.expectSelected(0, 0);
}

test "lines of a log that are too long" {
    for ([_]bool{ false, true }) |rtl| {
        var t: LogTest = undefined;
        try t.begin(0);
        defer t.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const v = t.v;
        const a = &v.area;
        v.setSource(null);
        for (0..9) |_| try v.addLine(.{ .text = "short" });
        try app.check();
        try expectEqual(a.view.w, a.content.w);
        // There is nothing to scroll.
        try expect(!v.group.widget.handle(.key) or app.current.key != .left);
        const all: [200]u8 = @splat('m');
        try v.addLine(.{ .text = &all });
        try app.check();
        try expect(a.horizontal_bar.slider.widget.visible());
        // The new scrollbar does not cover the last line.
        try expectEqual(a.content.h, a.y + a.view.h);
        const begins = if (rtl) a.content.w - a.view.w else 0;
        try expectEqual(begins, a.x);
        const on: flitz.event.Key, const back: flitz.event.Key = if (rtl) .{ .left, .right } else .{ .right, .left };
        try hold(&t.s, t.window, on, .{});
        try expectEqual(v.line, @as(i32, @intCast(@abs(a.x - begins))));
        try hold(&t.s, t.window, back, .{});
        try expectEqual(begins, a.x);
        // The end of a very long one is not shown.
        const wide = a.content.w;
        const long = try testing.allocator.alloc(u8, 1 << 20);
        defer testing.allocator.free(long);
        @memset(long, 'm');
        try v.addLine(.{ .text = long });
        try app.check();
        try expect(wide < a.content.w and a.content.w < 25 * wide);
    }
}

test "what a line of a log looks like" {
    var t: LogTest = undefined;
    try t.begin(0);
    defer t.end();
    const v = t.v;
    v.setSource(null);
    // A tab goes to the next multiple of eight, and nothing is left of the others.
    try v.addLine(.{ .text = "ab\tc", .background = .yellow });
    try v.addLine(.{ .text = "ab      c", .background = .yellow });
    try v.addLine(.{ .text = "ab\x07      \x7fc\r", .background = .yellow });
    try v.addLine(.{ .text = "ab      d", .background = .yellow });
    try app.check();
    const r = v.area.view;
    const wide: usize = @intCast(t.window.surface.width);
    const high: usize = @intCast(v.line);
    const first = @as(usize, @intCast(r.y)) * wide + @as(usize, @intCast(r.x));
    var same: [4]bool = @splat(true);
    for (&same, 0..) |*is_same, i| for (0..high) |y| {
        const start = first + y * wide;
        const n: usize = @intCast(r.w);
        if (!std.mem.eql(u32, t.window.surface.pixels[start..][0..n], t.window.surface.pixels[start + i * high * wide ..][0..n])) is_same.* = false;
    };
    try expectEqual([4]bool{ true, true, true, false }, same);
    // The color goes over the whole width.
    try expectEqual(0xffff00, t.window.surface.at(@intCast(r.right() - 1), @intCast(r.y)) & 0xffffff);
    // Parts of characters and other bytes are no reason to fail.
    try v.addLine(.{ .text = "\xff\xc3\t\xe2\x82" });
    try app.check();
}

test "a push with shift in an empty log" {
    var t: LogTest = undefined;
    try t.begin(0);
    defer t.end();
    const r = t.v.group.widget.rect;
    try single(&t.s, t.window, r.x + 20, r.y + 20, .{ .shift = true });
    try expectEqual(null, t.v.cursor);
    try hold(&t.s, t.window, .char('c'), .{ .ctrl = true });
}

test "a push with shift in a log without a source" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.LogView = try .create(&window.group, .init(0, 0, 300, 200), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    _ = v.group.widget.takeFocus();
    try app.check();
    try single(&s, window, 50, 50, .{ .shift = true });
    try hold(&s, window, .char('c'), .{ .ctrl = true });
}
