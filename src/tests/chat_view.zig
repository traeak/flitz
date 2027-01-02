// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What people write to each other.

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
const ChatView = flitz.ChatView;

/// Messages with one to four lines, that are made when they are asked for.
const Talk = struct {
    /// The number of the first one, and how many there are.
    first: usize = 1000,
    n: usize,
    own: ?usize = null,
    asked: usize = 0,
    buffer: [200]u8 = undefined,

    fn count(context: *anyopaque) usize {
        return @as(*Talk, @ptrCast(@alignCast(context))).n;
    }
    fn message(context: *anyopaque, i: usize) flitz.Widget.Error!ChatView.Message {
        const k: *Talk = @ptrCast(@alignCast(context));
        std.debug.assert(i < k.n);
        k.asked += 1;
        const number = k.first + i;
        const text = std.fmt.bufPrint(&k.buffer, "Number {d}{s}", .{ number, ([_][]const u8{ "", "\na", "\na\nb", "\na\nb\nc" })[number * 7 % 4] }) catch unreachable;
        return .{ .text = text, .author = if ((number + 1) % 5 < 3) "Kim" else "Robin", .note = "9:10", .kind = if (k.own == number) .own else .other };
    }
};

var reasons: [3]usize = @splat(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *ChatView = @ptrCast(@alignCast(data.?));
    reasons[@backingInt(v.reason)] += 1;
}

const ChatTest = struct {
    s: Setup,
    window: *flitz.Window,
    v: *ChatView,
    talk: Talk,

    fn begin(t: *ChatTest, n: usize) !void {
        try t.s.start();
        t.talk = .{ .n = n };
        t.window = try .create(500, 300, "test");
        t.v = try .create(&t.window.group, .init(0, 0, 500, 300), "");
        try t.v.setSource(.{ .context = &t.talk, .vtable = &.{ .count = Talk.count, .message = Talk.message } });
        t.v.group.widget.setCallback(note, t.v);
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        _ = t.v.group.widget.takeFocus();
        try app.check();
        reasons = @splat(0);
    }
    fn end(t: *ChatTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    /// Where a message begins in the window.
    fn placeOf(t: *ChatTest, number: usize) i32 {
        const i = number - t.talk.first;
        var y = t.v.area.view.y + t.v.top;
        for (t.v.heights.items[t.v.first..i]) |h| y += h;
        return y;
    }
    fn isWhole(t: *ChatTest, number: usize) bool {
        const i = number - t.talk.first;
        if (i < t.v.first or t.v.end <= i) return false;
        const y = t.placeOf(number);
        return t.v.area.view.y <= y and y + t.v.heights.items[i] <= t.v.area.view.bottom();
    }
    /// What the scrollbar says and what is seen have to agree.
    fn check(t: *ChatTest) !void {
        try app.check();
        const v = t.v;
        const a = &v.area;
        try expect(v.top <= 0 and 0 <= a.y and a.y <= a.content.h - a.view.h);
        if (v.first == 0) try expectEqual(-v.top, a.y);
        if (v.end == v.heights.items.len and a.view.h < a.content.h) {
            var y = v.top;
            for (v.heights.items[v.first..v.end]) |h| y += h;
            try expectEqual(a.content.h - a.y, y + v.gap());
        }
        // Nothing is empty at the bottom.
        if (a.view.h < a.content.h) {
            var y = v.top;
            for (v.heights.items[v.first..v.end]) |h| y += h;
            try expect(a.view.h - v.gap() <= y);
        }
    }
};

test "chat: only what is in view is asked for" {
    var t: ChatTest = undefined;
    try t.begin(100_000);
    defer t.end();
    try t.check();
    // The newest ones first.
    try expectEqual(100_000, t.v.inView()[1]);
    try expect(t.isWhole(t.talk.first + t.talk.n - 1));
    try expect(t.talk.asked < 100);
    // Wherever the user goes.
    t.v.area.scrollTo(0, @divTrunc(t.v.area.content.h, 3));
    try t.check();
    try expect(10_000 < t.v.first and t.v.first < 60_000);
    try expect(t.talk.asked < 200);
    t.v.show(5);
    try t.check();
    try expect(t.isWhole(1005));
    try expect(t.talk.asked < 300);
}

test "chat: scrolling with heights that are not known" {
    var t: ChatTest = undefined;
    try t.begin(300);
    defer t.end();
    // Each turn moves what is seen by the same amount, up to the start and back.
    for ([_]f32{ -1, 1 }) |by| {
        for (0..2000) |_| {
            const old_first = t.v.first;
            const y = t.placeOf(1000 + old_first);
            const old_y = t.v.area.y;
            try wheel(&t.s, t.window, 100, 100, by);
            try t.check();
            if (t.v.area.y == 0 or t.v.at_end) break;
            if (t.v.first <= old_first and old_first < t.v.end) {
                const lines: i32 = @round(flitz.Scrollbar.wheel_lines * t.v.area.vertical_bar.slider.number.line());
                try expectEqual(y - lines * @as(i32, @round(by)), t.placeOf(1000 + old_first));
            }
            try expect(old_y != t.v.area.y or by == -1);
        } else return error.TestNeverEnds;
        try expectEqual(by == 1, t.v.at_end);
    }
    try expectEqual(1, reasons[@backingInt(ChatView.Reason.at_start)]);
    // Any place at all.
    var prng: std.Random.DefaultPrng = .init(5);
    const random = prng.random();
    for (0..300) |i| {
        switch (random.uintLessThan(u8, 5)) {
            0 => t.v.area.scrollTo(0, random.intRangeAtMost(i32, 0, t.v.area.content.h)),
            1 => t.v.show(random.uintLessThan(usize, t.talk.n)),
            2 => try t.v.changed(),
            3 => t.window.widget().resize(.init(0, 0, random.intRangeAtMost(i32, 90, 600), random.intRangeAtMost(i32, 40, 500))),
            else => t.v.messageChanged(i),
        }
        try t.check();
    }
}

test "chat: new messages" {
    var t: ChatTest = undefined;
    try t.begin(50);
    defer t.end();
    t.talk.n += 1;
    try t.v.added();
    try t.check();
    try expect(t.isWhole(1050) and t.v.unseen == 0);
    // Not while older ones are read.
    t.v.area.scrollBy(0, -200);
    try t.check();
    const old = t.v.first;
    const y = t.placeOf(1000 + old);
    t.talk.n += 3;
    try t.v.added();
    try t.check();
    try expectEqual(old, t.v.first);
    try expectEqual(y, t.placeOf(1000 + old));
    try expectEqual(3, t.v.unseen);
    // The button goes there, but not if the mouse leaves it.
    const button = try t.v.endButton();
    try expect(!button.isEmpty());
    try mouse(&t.s, t.window, button.centerX(), button.centerY(), true);
    try mouse(&t.s, t.window, 3, 3, false);
    try expectEqual(3, t.v.unseen);
    try mouse(&t.s, t.window, button.centerX(), button.centerY(), true);
    try press(&t.s, t.window, .escape, "");
    try mouse(&t.s, t.window, button.centerX(), button.centerY(), false);
    try expectEqual(3, t.v.unseen);
    try expectEqual(null, t.v.cursor);
    try single(&t.s, t.window, button.centerX(), button.centerY(), .{});
    try t.check();
    try expect(t.v.at_end and t.v.unseen == 0 and t.isWhole(1053));
    try expect((try t.v.endButton()).isEmpty());
    // An own one is always shown.
    t.v.area.scrollBy(0, -200);
    try t.check();
    t.talk.n += 1;
    t.talk.own = 1054;
    try t.v.added();
    try t.check();
    try expect(t.isWhole(1054));
}

test "chat: older messages" {
    var t: ChatTest = undefined;
    try t.begin(40);
    defer t.end();
    t.v.select(3, 5);
    t.v.area.scrollTo(0, 0);
    try t.check();
    try app.check();
    try expectEqual(1, reasons[@backingInt(ChatView.Reason.at_start)]);
    // Not again if something else changes there.
    t.v.messageChanged(1);
    try t.check();
    try app.check();
    try expectEqual(1, reasons[@backingInt(ChatView.Reason.at_start)]);
    const y = t.placeOf(1002);
    t.talk.first -= 20;
    t.talk.n += 20;
    try t.v.addedBefore(20);
    try t.check();
    // All that was in view is where it was, and still selected. The first one has no name above it any more.
    try expect(@abs(y - t.placeOf(1002)) <= 20);
    // Who has written it is above the first one of several. 999 is from Kim, 1002 from Robin.
    for ([_]usize{ 999, 1000, 1001, 1002, 1003, 1004 }, [_]bool{ true, false, false, true, false, true }) |number, shows| {
        const p = try t.v.partsOf(number - t.talk.first);
        try expectEqual(shows, p.shows_author);
        const h = t.v.heights.items[number - t.talk.first];
        try expect(h == 0 or h == p.bubble.bottom());
    }
    try expectEqual([2]usize{ 23, 25 }, t.v.selected());
    try expectEqual(1, reasons[@backingInt(ChatView.Reason.at_start)]);
    const again = t.placeOf(1002);
    t.talk.first -= 20;
    t.talk.n += 20;
    try t.v.addedBefore(20);
    try t.check();
    try expectEqual(again, t.placeOf(1002));
}

test "chat: few, long and removed messages" {
    var t: ChatTest = undefined;
    try t.begin(2);
    defer t.end();
    // They begin at the top.
    try t.check();
    try expectEqual([2]usize{ 0, 2 }, t.v.inView());
    try expectEqual(0, t.v.top);
    t.talk.n = 50;
    try t.v.added();
    t.v.area.scrollBy(0, -200);
    try t.check();
    // Many go away at the end while it is not in view.
    t.v.area.scrollBy(0, -200);
    try t.check();
    try expect(!t.v.at_end);
    t.talk.n = 20;
    try t.v.changed();
    try t.check();
    // One that has more lines than there is room for is seen from its start.
    t.window.widget().resize(.init(0, 0, 500, 40));
    t.v.group.widget.resize(.init(0, 0, 500, 40));
    try t.check();
    for ([_]usize{ 1, 5, 9 }) |i| {
        t.v.show(i);
        try t.check();
        try expectEqual(i, t.v.first);
        try expectEqual(0, t.v.top);
    }
}

test "chat: gone before it could tell" {
    var t: ChatTest = undefined;
    try t.begin(50);
    defer t.end();
    t.v.area.scrollTo(0, 0);
    try t.v.group.widget.layout();
    try expect(app.hasTimeout(.{ .function = ChatView.reachedStart, .data = t.v }));
    const old = t.v;
    old.group.widget.destroy();
    try expect(!app.hasTimeout(.{ .function = ChatView.reachedStart, .data = old }));
}

test "chat: selecting" {
    var t: ChatTest = undefined;
    try t.begin(30);
    defer t.end();
    try single(&t.s, t.window, 40, t.placeOf(1028) + 12, .{});
    try expectEqual([2]usize{ 28, 29 }, t.v.selected());
    try expectEqual(1, reasons[0]);
    try hold(&t.s, t.window, .down, .{ .shift = true });
    try expectEqual([2]usize{ 28, 30 }, t.v.selected());
    try t.v.copy(.clipboard);
    try testing.expectEqualStrings("Number 1028\n\nNumber 1029\na\nb\nc", t.s.headless.clipboards.get(.clipboard).items);
    // Dragging selects more, and escape takes that back.
    app.current.is_click = false;
    try mouse(&t.s, t.window, 40, t.placeOf(1027) + 12, true);
    try moveTo(&t.s, t.window, 60, t.placeOf(1029) + 12);
    try expectEqual([2]usize{ 27, 30 }, t.v.selected());
    try press(&t.s, t.window, .escape, "");
    try mouse(&t.s, t.window, 60, 200, false);
    try expectEqual([2]usize{ 28, 30 }, t.v.selected());
    // With the keys, which show what they select.
    try hold(&t.s, t.window, .home, .{});
    try t.check();
    try expect(t.isWhole(1000));
    try expectEqual([2]usize{ 0, 1 }, t.v.selected());
    try hold(&t.s, t.window, .up, .{});
    try expectEqual(0, t.v.cursor);
    for (0..20) |i| {
        try hold(&t.s, t.window, .down, .{});
        try t.check();
        try expect(t.isWhole(1001 + i));
    }
    try hold(&t.s, t.window, .page_up, .{});
    try expectEqual(20, t.v.cursor);
    try hold(&t.s, t.window, .end, .{});
    try t.check();
    try expect(t.v.at_end and t.v.cursor == 29);
    try hold(&t.s, t.window, .char('a'), .{ .ctrl = true });
    try expectEqual([2]usize{ 0, 30 }, t.v.selected());
    // A double click.
    try t.s.headless.click(t.window, 40, t.placeOf(1028) + 12);
    try t.s.headless.click(t.window, 40, t.placeOf(1028) + 12);
    try app.check();
    try expectEqual(1, reasons[1]);
    // All of them are gone.
    t.talk.n = 0;
    try t.v.changed();
    try app.check();
    try expectEqual([2]usize{ 0, 0 }, t.v.selected());
    try expectEqual([2]usize{ 0, 0 }, t.v.inView());
    for ([_]flitz.event.Key{ .up, .down, .home, .end, .page_down }) |key| try hold(&t.s, t.window, key, .{});
    try single(&t.s, t.window, 40, 40, .{});
}

/// The first letters of a long text, one more in each message.
fn growing(_: *anyopaque, i: usize) flitz.Widget.Error!ChatView.Message {
    const text = "There was one on the roof of the garage this morning, and it will be there again if it does not rain";
    return .{ .text = text[0..@min(i + 1, text.len)], .kind = if (i % 2 == 0) .own else .other };
}
fn hundred(_: *anyopaque) usize {
    return 100;
}

test "chat: a text has as many lines as there is room for" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(330, 200, "test");
    defer window.destroy();
    const v: *ChatView = try .create(&window.group, .init(0, 0, 330, 200), "");
    try v.setSource(.{ .context = window, .vtable = &.{ .count = hundred, .message = growing } });
    try window.show();
    try app.check();
    const style = v.group.widget.style;
    for (0..100) |i| {
        const p = try v.partsOf(i);
        const drawn = try flitz.label.measureWith(style.get(.text_font), style.get(.text_size), p.message.text, p.text.w, .{ .align_wrap = true, .raw_label = true, .align_left = true });
        try expectEqual(p.text.h, drawn.h);
        try expect(p.bubble.right() <= v.area.view.w and 0 <= p.bubble.x);
    }
}

/// How each of the three looks.
fn everyKind(_: *anyopaque, i: usize) flitz.Widget.Error!ChatView.Message {
    return switch (i) {
        0 => .{ .text = "R&D @bhere\u{1f600} ", .author = "Kim" },
        1 => .{ .text = "o", .kind = .own },
        else => .{ .text = "Monday", .kind = .notice },
    };
}
fn three(_: *anyopaque) usize {
    return 3;
}

test "chat: sides" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for ([_]bool{ false, true }) |right_to_left| {
        app.right_to_left = right_to_left;
        const window: *flitz.Window = try .create(400, 200, "test");
        defer window.destroy();
        const v: *ChatView = try .create(&window.group, .init(0, 0, 400, 200), "");
        try v.setSource(.{ .context = window, .vtable = &.{ .count = three, .message = everyKind } });
        try window.show();
        try app.check();
        const view = v.area.view;
        const y = view.y + v.top + v.heights.items[0] + v.gap() + 6;
        // The own one is at the end of the line, and short.
        const back = window.surface.at(@intCast(view.centerX()), @intCast(y));
        const left = window.surface.at(@intCast(view.x + v.gap() + 6), @intCast(y));
        const right = window.surface.at(@intCast(view.right() - v.gap() - 6), @intCast(y));
        try expect((left != back) == right_to_left);
        try expect((right != back) == !right_to_left);
        // Too narrow for anything.
        window.widget().resize(.init(0, 0, 20, 100));
        try app.check();
    }
}

var chat_test: *ChatTest = undefined;
fn fewerMessages(_: *flitz.Widget, _: ?*anyopaque) void {
    chat_test.talk.n = 3;
    chat_test.v.changed() catch unreachable;
}
test "a push after messages went away" {
    var t: ChatTest = undefined;
    try t.begin(100);
    defer t.end();
    chat_test = &t;
    const b: *flitz.Button = try .create(&t.window.group, .init(0, 0, 0, 0), "");
    b.widget.setCallback(fewerMessages, null);
    try b.widget.addShortcut(.{ .key = .f5 });
    try app.check();
    try expect(3 < t.v.first);
    // Both events come in the same turn of the event loop.
    try t.s.headless.post(t.window, .{ .key = .{ .key = .f5, .down = true, .text = "" } });
    try t.s.headless.post(t.window, .{ .button = .{ .at = .{ .x = 50, .y = 150 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
}
