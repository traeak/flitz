// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Pictures with names.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const tipText = helpers.tipText;
const typeText = helpers.typeText;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const carry = shared.carry;
const Orders = shared.Orders;
const Things = shared.Things;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const key_x: flitz.event.Key = .char('x');
const key_v: flitz.event.Key = .char('v');
const expectText = std.testing.expectEqualStrings;

/// The middle of an item in the window. The view is at its top left.
fn middleOf(v: *const flitz.IconView, item: usize) [2]i32 {
    const r = v.onScreen(v.plateOf(item));
    return .{ v.group.widget.rect.x + r.centerX(), v.group.widget.rect.y + r.centerY() };
}

fn expectSelected(v: *const flitz.IconView, wanted: []const usize) !void {
    var n: usize = 0;
    var it = v.nextSelected(0);
    while (it) |i| : (it = v.nextSelected(i + 1)) {
        try expect(n < wanted.len);
        try expectEqual(wanted[n], i);
        n += 1;
    }
    try expectEqual(wanted.len, n);
}

test "pictures with names in as many columns as fit" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 200, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 200), "");
        const w = &v.group.widget;
        v.picture_size = 30;
        v.name_length = 6;
        var things: Things = .{ .count = 11 };
        try v.setSource(things.source());
        try window.show();
        try app.check();
        const cell = v.sizes.cell();
        const frame = w.rect.w - v.area.view.w;
        // Every width, also those where the scrollbar takes the room for a column.
        var both = [2]bool{ false, false };
        for (1..11) |count| {
            things.count = count;
            try v.itemsChanged();
            for (0..3 * @as(usize, @intCast(cell.w))) |more| {
                const width = cell.w + @as(i32, @intCast(more));
                const high = 2 * cell.h;
                w.resize(.init(0, 0, width + frame, high + frame));
                try app.check();
                const fits = struct {
                    fn columns(room: i32, one: i32) usize {
                        return @intCast(@max(1, @divTrunc(room, one)));
                    }
                }.columns;
                const wide = fits(width, cell.w);
                const has_bar = 2 * wide < count;
                both[@intFromBool(has_bar)] = true;
                try expectEqual(has_bar, v.area.vertical_bar.slider.widget.visible());
                try expectEqual(if (has_bar) fits(width - flitz.Scrollbar.thickness, cell.w) else wide, v.columns);
                try expect(!w.layout_damage.any());
                // No two in the same place, all inside, and found where they are.
                for (0..count) |i| {
                    const r = v.plateOf(i);
                    if (v.plateOf(0).w <= v.area.view.w) try expect(0 <= r.x and r.right() <= v.area.view.w);
                    if (i % v.columns != 0) {
                        const before = v.plateOf(i - 1);
                        try expect(before.y == r.y and if (rtl) r.right() < before.x else before.right() < r.x);
                    }
                    const seen = v.onScreen(r);
                    for ([_][2]i32{ .{ seen.x, seen.y }, .{ seen.right() - 1, seen.bottom() - 1 } }) |p| {
                        if (v.area.view.contains(p[0], p[1])) try expectEqual(i, v.itemAt(p[0], p[1]).?);
                    }
                    try expect(v.itemAt(seen.x - 1, seen.y) != i and v.itemAt(seen.x, seen.bottom()) != i);
                }
            }
        }
        try expect(both[0] and both[1]);
    }
}

test "choosing pictures with the mouse and the keys" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 260, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
        const w = &v.group.widget;
        v.picture_size = 30;
        v.name_length = 6;
        v.multiple = true;
        var things: Things = .{ .count = 1000 };
        try v.setSource(things.source());
        shared.calls = 0;
        w.setCallback(countCall, null);
        w.when.enter_key = true;
        try window.show();
        try s.headless.post(window, .focus_in);
        try expect(w.takeFocus());
        try app.check();
        const n = v.columns;
        try expect(4 <= n and n < 8);
        const onward: flitz.event.Key = if (rtl) .left else .right;
        const back: flitz.event.Key = if (rtl) .right else .left;
        // The first key goes to the first one.
        for ([_]struct { flitz.event.Key, usize }{ .{ .down, 0 }, .{ onward, 1 }, .{ .down, n + 1 }, .{ back, n }, .{ back, n - 1 }, .{ .up, n - 1 }, .{ .end, 999 }, .{ .down, 999 }, .{ onward, 999 }, .{ .home, 0 }, .{ back, 0 } }) |k| {
            try press(&s, window, k[0], "");
            try app.check();
            try expectEqual(k[1], v.current.?);
            try expectSelected(v, &.{k[1]});
            const r = v.onScreen(v.plateOf(k[1]));
            try expect(v.area.view.contains(r.x, r.y) and v.area.view.contains(r.right() - 1, r.bottom() - 1));
        }
        // Only when something changes.
        try expectEqual(7, shared.calls);
        try press(&s, window, .page_down, "");
        try expect(n <= v.current.? and v.current.? % n == 0);
        try press(&s, window, .page_up, "");
        try expectEqual(0, v.current.?);
        // A row that is not full.
        _ = v.selectOnly(999 / n * n - 1);
        try press(&s, window, .down, "");
        try expectEqual(999, v.current.?);
        _ = v.selectOnly(0);
        v.show(0);
        try app.check();
        // With shift all between them in reading order, with ctrl one more.
        try hold(&s, window, .down, .{ .shift = true });
        try expectEqual(n + 1, v.selection.count());
        try expect(v.isSelected(n) and !v.isSelected(n + 1));
        try single(&s, window, middleOf(v, 2)[0], middleOf(v, 2)[1], .{});
        try expectSelected(v, &.{2});
        try hold(&s, window, onward, .{ .ctrl = true });
        try expectSelected(v, &.{2});
        try hold(&s, window, .char(' '), .{ .ctrl = true });
        try expectSelected(v, &.{ 2, 3 });
        try press(&s, window, .char(' '), " ");
        try expectSelected(v, &.{2});
        try hold(&s, window, .char('a'), .{ .ctrl = true });
        try expectEqual(1000, v.selection.count());
        try hold(&s, window, .char('a'), .{ .ctrl = true, .shift = true });
        try expectSelected(v, &.{});
        // Between them.
        try single(&s, window, middleOf(v, 1)[0], middleOf(v, 1)[1], .{});
        const gap = v.onScreen(v.plateOf(0));
        try single(&s, window, gap.centerX(), gap.y - 1, .{});
        try expectSelected(v, &.{});
        try expectEqual(null, v.current);
        // Twice.
        shared.calls = 0;
        const p = middleOf(v, 3);
        app.current.is_click = false;
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expect(shared.calls == 1 and v.reason == .selected);
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expect(shared.calls == 2 and v.reason == .activated and v.current == 3);
        try press(&s, window, .enter, "\r");
        try expect(shared.calls == 3 and v.reason == .activated);
    }
}

test "a rectangle around pictures" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
    const w = &v.group.widget;
    v.picture_size = 30;
    v.name_length = 6;
    v.multiple = true;
    var things: Things = .{ .count = 200 };
    try v.setSource(things.source());
    shared.calls = 0;
    w.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(w.takeFocus());
    try app.check();
    const n = v.columns;
    const first = v.onScreen(v.plateOf(0));
    const last = middleOf(v, n + 1);
    _ = v.setSelected(1, true);
    _ = v.setSelected(n + 3, true);
    app.current.is_click = false;
    try mouse(&s, window, first.x, first.y - 1, true);
    try expectSelected(v, &.{});
    try moveTo(&s, window, last[0], last[1]);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try expectEqual(n + 1, v.current.?);
    // Smaller again.
    try moveTo(&s, window, first.right() - 1, first.bottom() - 1);
    try expectSelected(v, &.{0});
    try expectEqual(3, shared.calls);
    try mouse(&s, window, first.right() - 1, first.bottom() - 1, false);
    try expect(v.push == .nothing);
    // Escape brings back what was there, and ctrl changes each that is in it.
    _ = v.setSelected(n + 3, true);
    const button: flitz.event.Modifiers = .{ .ctrl = true };
    for ([_]bool{ true, false }) |escape| {
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = first.x, .y = first.y - 1, .modifiers = button }, .button = .left, .down = true, .time_ms = 0 } });
        try app.check();
        try moveTo(&s, window, last[0], last[1]);
        try expectSelected(v, &.{ 1, n, n + 1, n + 3 });
        if (escape) {
            try press(&s, window, .escape, "");
            try expectSelected(v, &.{ 0, n + 3 });
            try moveTo(&s, window, last[0], last[1] + 1);
        }
        try mouse(&s, window, last[0], last[1], false);
        if (escape) try expectSelected(v, &.{ 0, n + 3 });
    }
    try expectSelected(v, &.{ 1, n, n + 1, n + 3 });
    // At the edge it scrolls, and what was passed stays selected.
    try mouse(&s, window, first.x, first.y - 1, true);
    try moveTo(&s, window, last[0], 258);
    var left: usize = 200;
    while (v.area.y < 2 * v.sizes.cell().h) : (left -= 1) {
        try expect(0 < left);
        _ = try app.wait(0.02);
    }
    try expect(v.isSelected(0) and v.isSelected(5 * n + 1) and !v.isSelected(2));
    // Other items end it.
    try v.itemsInserted(0, 1);
    try expect(v.push == .nothing and v.isSelected(1) and !v.isSelected(0));
    try mouse(&s, window, last[0], 258, false);
    // From an item, if there is nothing to drag.
    v.area.scrollTo(0, 0);
    try app.check();
    const one = middleOf(v, 0);
    try mouse(&s, window, one[0], one[1], true);
    try moveTo(&s, window, last[0], last[1]);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try mouse(&s, window, last[0], last[1], false);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    // The same again changes nothing.
    shared.calls = 0;
    try mouse(&s, window, one[0], one[1], true);
    try moveTo(&s, window, last[0], last[1]);
    try mouse(&s, window, last[0], last[1], false);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try expectEqual(0, shared.calls);
    // Else the selected ones are dragged together.
    v.dragging = .{ .context = &things, .start = Things.startDrag };
    try mouse(&s, window, one[0], one[1], true);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try moveTo(&s, window, last[0], last[1]);
    try expectEqual(1, things.drags);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try mouse(&s, window, last[0], last[1], false);
    // A click only leaves one.
    try single(&s, window, one[0], one[1], .{});
    try expectSelected(v, &.{0});
}

test "pictures are asked for when they are seen" {
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(300, 260, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
        v.picture_size = 30;
        v.name_length = 6;
        v.multiple = true;
        var things: Things = .{ .count = 1_000_000, .side = 60 };
        try v.setSource(things.source());
        try window.show();
        try app.check();
        const Shown = struct {
            fn check(view: *flitz.IconView, win: *flitz.Window, by: f32, first: usize) !void {
                try app.check();
                const start = @as(usize, @intCast(@divTrunc(view.area.y, view.sizes.cell().h))) * view.columns;
                for (start..start + 2 * view.columns) |i| {
                    const r = view.onScreen(view.plateOf(i));
                    const y = r.y + view.sizes.pad + 15;
                    if (y < view.area.view.y or view.area.view.bottom() <= y) continue;
                    try expectEqual(Things.pixelOf(i + first), win.surface.at(@intFromFloat(@as(f32, @floatFromInt(r.centerX())) * by), @intFromFloat(@as(f32, @floatFromInt(y)) * by)));
                }
            }
        };
        try Shown.check(v, window, scale, 0);
        const in_view = things.asked;
        try expect(v.columns * 3 <= in_view and in_view <= v.columns * 6);
        try expect(things.named <= 2 * in_view);
        // Kept, though something else changes.
        _ = v.setSelected(2, true);
        try Shown.check(v, window, scale, 0);
        try expectEqual(in_view, things.asked);
        // With new numbers.
        things.first = 0;
        try v.itemsRemoved(1, 2);
        things.count -= 2;
        try app.check();
        try expectSelected(v, &.{});
        try expectEqual(in_view + 2, things.asked);
        for (1..v.columns) |i| {
            const r = v.onScreen(v.plateOf(i));
            try expectEqual(Things.pixelOf(i + 2), window.surface.at(@intFromFloat(@as(f32, @floatFromInt(r.centerX())) * scale), @intFromFloat(@as(f32, @floatFromInt(r.y + v.sizes.pad + 15)) * scale)));
        }
        try v.itemsChanged();
        try Shown.check(v, window, scale, 0);
        // Far away and back. It does not keep them all.
        for (0..40) |i| {
            v.show(i * 24_000);
            try Shown.check(v, window, scale, 0);
        }
        try expect(v.pictures.count() < 8 * in_view);
        v.show(0);
        const before = things.asked;
        try Shown.check(v, window, scale, 0);
        try expectEqual(before + in_view, things.asked);
        v.show(999_997);
        try app.check();
        try expectEqual(999_998, v.count);
        try expect(v.itemAt(v.onScreen(v.plateOf(999_997)).x, v.onScreen(v.plateOf(999_997)).y) == 999_997);
        // Later.
        things.is_slow = true;
        v.show(0);
        try v.itemsChanged();
        try app.check();
        try v.setPicture(3, things.imageOf(77));
        // Nobody sees it.
        try v.setPicture(500_000, things.imageOf(78));
        try app.check();
        try expect(!v.pictures.contains(500_000));
        const r = v.onScreen(v.plateOf(3));
        try expectEqual(Things.pixelOf(77), window.surface.at(@intFromFloat(@as(f32, @floatFromInt(r.centerX())) * scale), @intFromFloat(@as(f32, @floatFromInt(r.y + v.sizes.pad + 15)) * scale)));
    }
}

test "names that are cut where they end" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for ([_][]const u8{ "Something that is long", "\u{5d0}\u{5d1}\u{5d2} \u{5d3}\u{5d4}\u{5d5} \u{5d6}\u{5d7}\u{5d8} \u{5d9}\u{5da}\u{5db}" }, [_]bool{ false, true }) |text, rtl| {
        for ([_]flitz.Flags{ .{ .align_left = true }, .{ .align_right = true }, .{} }) |sides| for (30..70) |room_width| {
            var drawn: [2]flitz.Surface = .{ .{}, .{} };
            defer for (&drawn) |*d| d.deinit(testing.allocator);
            var x: i32 = 0;
            var width: i32 = 0;
            var dots: i32 = 0;
            for (&drawn, 0..) |*d, i| {
                try d.resize(testing.allocator, 600, 30);
                @memset(d.pixels, 0xffffff);
                var c: flitz.Canvas = .init(testing.allocator, d, &app.fonts);
                defer c.deinit();
                c.color = .black;
                if (i == 0) {
                    const room: i32 = @intCast(room_width);
                    dots = @intFromFloat(@ceil(try c.textWidth("\u{2026}")));
                    // One letter after the other.
                    var end: usize = 1;
                    while (end < text.len) : (end += 1) {
                        if (text[end] & 0xc0 == 0x80) continue;
                        const w: i32 = @intFromFloat(@ceil(try c.textWidth(text[0..end])));
                        if (room - dots < w) break;
                        width = w;
                    }
                    try expect(0 < width);
                    const free = room - width - dots;
                    x = 300 + if (sides.align_left) 0 else if (sides.align_right) free else @divFloor(free, 2);
                    try flitz.label.drawCut(&c, text, .init(300, 0, room, 30), sides);
                } else {
                    // All of it, with its start at the same place.
                    try flitz.label.drawText(&c, text, if (rtl) .init(0, 0, x + dots + width, 30) else .init(x, 0, 600, 30), .{ .align_left = !rtl, .align_right = rtl });
                }
            }
            var used: usize = 0;
            const start = if (rtl) x + dots else x;
            const dots_x = if (rtl) x else x + width;
            for (0..30) |y| for (0..600) |at| {
                const px: i32 = @intCast(at);
                const got = drawn[0].at(@intCast(at), @intCast(y)) & 0xffffff;
                // The pixel beside the dots can have a part of the next letter in the other one.
                if (px == if (rtl) start else start + width - 1) {
                    try expect(got == 0xffffff or got == drawn[1].at(@intCast(at), @intCast(y)) & 0xffffff);
                } else if (start <= px and px < start + width) {
                    try expectEqual(drawn[1].at(@intCast(at), @intCast(y)) & 0xffffff, got);
                } else if (got != 0xffffff) {
                    try expect(dots_x <= px and px < dots_x + dots);
                    used += 1;
                }
            };
            try expect(0 < used);
        };
    }
    // No room, not even for the dots.
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 20, 20);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    for ([_][]const u8{ "a", "\u{5d0}", "\xff\x80\x80", "\x80" }) |text| for (0..3) |room| try flitz.label.drawCut(&c, text, .init(0, 0, @intCast(room), 20), .{});
}

test "one picture with a name at a time" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .{}, "");
    const w = &v.group.widget;
    v.picture_size = 30;
    v.name_length = 6;
    var things: Things = .{ .count = 100 };
    try v.setSource(things.source());
    shared.calls = 0;
    w.setCallback(countCall, null);
    // Before it has a size.
    try expect(v.selectOnly(90));
    v.show(90);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(v)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(w.takeFocus());
    try app.check();
    const there = middleOf(v, 90);
    try expect(v.itemAt(there[0] - w.rect.x, there[1] - w.rect.y) == 90 and shared.calls == 0);
    const n = v.columns;
    for ([_]struct { flitz.event.Key, usize }{ .{ .home, 0 }, .{ .down, n }, .{ .right, n + 1 }, .{ .left, n }, .{ .up, 0 } }) |k| {
        for ([_]bool{ false, true }) |with_ctrl| {
            _ = v.selectOnly(if (k[0] == .home) 50 else if (k[0] == .down) 0 else if (k[0] == .right) n else if (k[0] == .left) n + 1 else n);
            try hold(&s, window, k[0], .{ .ctrl = with_ctrl });
            try expectEqual(k[1], v.current.?);
            try expectSelected(v, &.{k[1]});
        }
    }
    // There is nothing to change with space or ctrl+A.
    try press(&s, window, .char(' '), " ");
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectSelected(v, &.{0});
    shared.calls = 0;
    const p = middleOf(v, 2);
    try single(&s, window, p[0], p[1], .{ .ctrl = true });
    try expect(v.current == 2 and shared.calls == 1);
    // Along with the mouse, over gaps too.
    const q = middleOf(v, n + 1);
    app.current.is_click = false;
    try mouse(&s, window, middleOf(v, 0)[0], middleOf(v, 0)[1], true);
    try moveTo(&s, window, q[0], q[1]);
    try expectSelected(v, &.{n + 1});
    const gap = v.onScreen(v.plateOf(0));
    try moveTo(&s, window, w.rect.x + gap.centerX(), w.rect.y + gap.y - 1);
    try expectSelected(v, &.{n + 1});
    try expect(v.push == .select);
    try mouse(&s, window, w.rect.x + gap.centerX(), w.rect.y + gap.y - 1, false);
    try expectEqual(3, shared.calls);
    try single(&s, window, w.rect.x + gap.centerX(), w.rect.y + gap.y - 1, .{});
    try expect(v.current == null and v.push == .nothing and shared.calls == 4);
    app.current.is_click = false;
    for ([_]flitz.IconView.Reason{ .selected, .activated }) |reason| {
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expectEqual(reason, v.reason);
    }
    const text = try v.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try testing.expectEqualStrings("Thing\n", text);
    // With the item the selection is gone.
    things.count = 99;
    try v.itemsRemoved(0, 1);
    try expectEqual(1, v.current.?);
    things.count = 98;
    try v.itemsRemoved(1, 1);
    try expectEqual(null, v.current);
    // Only when the mouse button goes up.
    w.when = .{ .release = true };
    shared.calls = 0;
    app.current.is_click = false;
    try mouse(&s, window, p[0], p[1], true);
    try expectEqual(0, shared.calls);
    try mouse(&s, window, p[0], p[1], false);
    try expectEqual(1, shared.calls);
}

test "what an item with a name can look like" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
    v.picture_size = 30;
    v.name_length = 6;
    const Fancy = struct {
        fn fillSquare(_: *const flitz.Symbol, c: *flitz.Canvas, r: flitz.Rectangle) flitz.Canvas.Error!void {
            c.fillRect(r);
        }
        fn count(_: *anyopaque) usize {
            return 40;
        }
        fn item(_: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
            return switch (i) {
                0 => .{ .name = "A long name with a hint", .symbol = &.{ .vtable = &.{ .draw = fillSquare } }, .color = .rgb(1, 2, 3), .text_color = .rgb(250, 9, 9), .tooltip = "hint" },
                1 => .{ .name = "A long name @b; with R&D" },
                else => .{},
            };
        }
    };
    var nothing: u8 = 0;
    try v.setSource(.{ .context = &nothing, .vtable = &.{ .count = Fancy.count, .item = Fancy.item } });
    try window.show();
    try app.check();
    const r = v.onScreen(v.plateOf(0));
    try expectEqual(flitz.Color.rgb(1, 2, 3).pixel(), window.surface.at(@intCast(r.x), @intCast(r.y)));
    var red: usize = 0;
    for (@intCast(r.bottom() - v.sizes.line - v.sizes.pad)..@intCast(r.bottom())) |y| for (@intCast(r.x)..@intCast(r.right())) |x| {
        if (150 < (window.surface.at(@intCast(x), @intCast(y)) >> 16) & 0xff) red += 1;
    };
    try expect(5 < red);
    // The symbol fills its square.
    const middle = window.surface.at(@intCast(r.centerX()), @intCast(r.y + v.sizes.pad + 15));
    try expectEqual(flitz.Color.rgb(250, 9, 9).pixel(), middle);
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const high = v.sizes.plate.h;
    for ([_]bool{ true, false }) |names| {
        v.names = names;
        v.group.widget.relayout();
        try app.check();
        for ([_][]const u8{ "hint", if (names) "A long name @@b; with R&&D" else "", "" }, 0..) |wanted, i| {
            const p = middleOf(v, i);
            try expectEqual(i, v.itemAt(p[0], p[1]).?);
            try moveTo(&s, window, p[0], p[1]);
            try testing.expectEqualStrings(wanted, tipText() orelse "");
        }
    }
    try expect(v.sizes.plate.h < high and v.sizes.plate.w == v.sizes.plate.h);
}

test "pictures with names that come and go" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 400, 260), "");
    const w = &v.group.widget;
    v.picture_size = 30;
    v.name_length = 6;
    v.multiple = true;
    const names = [_][]const u8{ "Apple", "Apricot", "Banana", "blueberry", "Blackberry pie with cream", "Cherry", "a b" };
    var things: Things = .{ .count = names.len, .names = &names };
    try v.setSource(things.source());
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(w.takeFocus());
    // Typing. The same letter again goes on.
    for ([_]struct { flitz.event.Key, []const u8, usize }{ .{ .char('b'), "b", 2 }, .{ .char('b'), "b", 3 }, .{ .char('b'), "b", 4 }, .{ .char('b'), "b", 2 } }) |k| {
        try press(&s, window, k[0], k[1]);
        try expectEqual(k[2], v.current.?);
    }
    v.typed_at -= 2 * std.time.ns_per_s;
    for ([_]struct { flitz.event.Key, []const u8, usize }{ .{ .char('b'), "b", 3 }, .{ .char('l'), "l", 3 }, .{ .char('a'), "a", 4 }, .{ .char('x'), "x", 4 } }) |k| {
        try press(&s, window, k[0], k[1]);
        try expectEqual(k[2], v.current.?);
    }
    v.typed_at -= 2 * std.time.ns_per_s;
    for ([_][]const u8{ "a", " ", "b" }) |text| try press(&s, window, .char(text[0]), text);
    try expectSelected(v, &.{6});
    const text = try v.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try testing.expectEqualStrings("a b\n", text);
    // Numbers after inserting and removing, as with a list.
    things.names = &.{};
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    var model: std.ArrayList(bool) = .empty;
    defer model.deinit(testing.allocator);
    try model.appendNTimes(testing.allocator, false, names.len);
    _ = v.selectOnly(null);
    for (0..500) |_| {
        const at = random.uintAtMost(usize, model.items.len);
        const n = random.uintLessThan(usize, 9);
        if (random.boolean()) {
            for (0..n) |_| try model.insert(testing.allocator, at, false);
            things.count = model.items.len;
            try v.itemsInserted(at, n);
        } else {
            const gone = @min(n, model.items.len - at);
            try model.replaceRange(testing.allocator, at, gone, &.{});
            things.count = model.items.len;
            try v.itemsRemoved(at, n);
        }
        if (0 < model.items.len) {
            const i = random.uintLessThan(usize, model.items.len);
            model.items[i] = !model.items[i];
            try expect(v.setSelected(i, model.items[i]));
            v.setCurrent(i);
        }
        try app.check();
        for (model.items, 0..) |on, i| try expectEqual(on, v.isSelected(i));
        try expectEqual(model.items.len, v.count);
    }
    // The same one stays in view while the size changes, and comes back to its place.
    things.count = 500;
    try v.itemsChanged();
    _ = v.selectOnly(null);
    try app.check();
    v.area.scrollTo(0, 20 * v.sizes.cell().h);
    try app.check();
    const top = 20 * v.columns;
    const y = v.area.y;
    var width: i32 = 400;
    while (100 < width) : (width -= 7) {
        w.resize(.init(0, 0, width, 260));
        try app.check();
        try expectEqual(v.plateOf(top).y, v.area.y + @divTrunc(v.sizes.gap, 2));
    }
    w.resize(.init(0, 0, 400, 260));
    try app.check();
    try expectEqual(y, v.area.y);
    // A name that is too long is there as a tooltip.
    things.names = &names;
    try v.itemsChanged();
    v.area.scrollTo(0, 0);
    try app.check();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    for ([_]usize{ 4, 0 }) |i| {
        const p = middleOf(v, i);
        try moveTo(&s, window, p[0], p[1]);
        try testing.expectEqualStrings(if (i == 4) names[4] else "", tipText() orelse "");
    }
}

const Renamed = struct {
    things: Things,
    names: [30][]const u8 = undefined,
    kept: std.heap.ArenaAllocator,
    asked: usize = 0,
    view: *flitz.IconView = undefined,
    does: enum { keep, sort, remove_all } = .keep,

    fn source(r: *Renamed) flitz.IconView.Source {
        r.things.names = &r.names;
        return .{ .context = r, .vtable = &.{ .count = number, .item = item, .rename = rename } };
    }
    fn number(context: *anyopaque) usize {
        const r: *Renamed = @ptrCast(@alignCast(context));
        return r.things.count;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const r: *Renamed = @ptrCast(@alignCast(context));
        const name = r.names[i];
        return .{ .name = name, .read_only = i == 3, .stem = std.mem.findScalar(u8, name, '.') };
    }
    fn rename(context: *anyopaque, i: usize, name: []const u8) error{OutOfMemory}!bool {
        const r: *Renamed = @ptrCast(@alignCast(context));
        r.asked += 1;
        if (std.mem.findScalar(u8, name, '/') != null) return false;
        const new = try r.kept.allocator().dupe(u8, name);
        r.names[i] = new;
        switch (r.does) {
            .keep => {},
            // To the end.
            .sort => {
                const all = r.names[0..r.things.count];
                std.mem.copyForwards([]const u8, all[i .. all.len - 1], all[i + 1 ..]);
                all[all.len - 1] = new;
                try r.view.itemsChanged();
                _ = r.view.selectOnly(all.len - 1);
            },
            .remove_all => {
                r.things.count = 0;
                try r.view.itemsChanged();
            },
        }
        return true;
    }
};

test "renaming pictures" {
    for ([_]f32{ 1, 1.5 }, [_]bool{ false, true }, [_]bool{ false, true }) |scale, rtl, multiple| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        app.right_to_left = rtl;
        const window: *flitz.Window = try .create(400, 300, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 400, 250), "");
        const w = &v.group.widget;
        const other: *flitz.Input = try .create(&window.group, .init(10, 260, 100, 25), "");
        v.picture_size = 30;
        v.name_length = 6;
        v.multiple = multiple;
        var r: Renamed = .{ .things = .{ .count = 30 }, .kept = .init(testing.allocator), .view = v };
        defer r.kept.deinit();
        for (&r.names, 0..) |*name, i| name.* = try std.fmt.allocPrint(r.kept.allocator(), "p{d}.jpg", .{i});
        try v.setSource(r.source());
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        shared.calls = 0;
        const click = struct {
            fn on(setup: *Setup, view: *flitz.IconView, i: usize) !void {
                const at = middleOf(view, i);
                try single(setup, view.group.widget.topWindow().?, at[0], at[1], .{});
            }
        }.on;

        // Nothing to rename.
        try expect(w.takeFocus());
        try press(&s, window, .f2, "");
        try expect(v.renaming == null and v.editor == null);
        try click(&s, v, 1);
        try expectEqual(1, shared.calls);
        try press(&s, window, .f2, "");
        try expectEqual(1, v.renaming.?);
        const field = v.editor.?;
        try expect(field.widget.isFocused());
        // Without the ending, so that typing keeps that.
        try expectText("p1", field.selected());
        // Over the name, below the picture.
        const plate = v.onScreen(v.plateOf(1));
        try expect(plate.y + v.sizes.pad + v.sizes.picture <= field.widget.rect.y + 1);
        try expect(field.widget.rect.bottom() <= plate.bottom() + v.sizes.gap);
        try expect(v.area.view.eql(v.area.view.merge(field.widget.rect)));
        try typeText(&s, window, "new");
        // Drawing only the field looks like drawing all.
        const alone = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(alone);
        window.widget().redraw();
        try app.check();
        try testing.expectEqualSlices(u32, alone, window.surface.pixels);
        try press(&s, window, .enter, "\r");
        try expectText("new.jpg", r.names[1]);
        try expect(v.renaming == null and !field.widget.visible() and w.isFocused());

        // Escape keeps the old one, and does nothing else.
        try press(&s, window, .f2, "");
        try typeText(&s, window, "zzz");
        try press(&s, window, .escape, "");
        try expect(v.renaming == null and window.isShown());
        try expectText("new.jpg", r.names[1]);
        // Nothing is told if nothing has changed.
        try press(&s, window, .f2, "");
        try press(&s, window, .enter, "\r");
        try expectEqual(1, r.asked);
        try expectEqual(1, shared.calls);

        // The next ones, without the one that is read only.
        try press(&s, window, .f2, "");
        try press(&s, window, .tab, "\t");
        try expectEqual(2, v.renaming.?);
        try expectSelected(v, &.{2});
        try expectEqual(2, shared.calls);
        try typeText(&s, window, "two");
        try press(&s, window, .tab, "\t");
        try expectEqual(4, v.renaming.?);
        try expectText("two.jpg", r.names[2]);
        try hold(&s, window, .tab, .{ .shift = true });
        try expectEqual(2, v.renaming.?);
        try expect(try v.stopRename(false));
        try expect(!try v.startRename(3) and !try v.startRename(30));
        // At the end there is no other.
        try expect(try v.startRename(29));
        try app.check();
        try expect(v.area.view.eql(v.area.view.merge(field.widget.rect)));
        try press(&s, window, .tab, "\t");
        try expect(v.renaming == null and w.isFocused());

        // One that cannot be used. The field stays, until the user goes elsewhere.
        try expect(try v.startRename(5));
        try typeText(&s, window, "a/b");
        for ([_]flitz.event.Key{ .enter, .tab }) |key| {
            try press(&s, window, key, "");
            try expectEqual(5, v.renaming.?);
            try expect(field.widget.isFocused());
        }
        try single(&s, window, 60, 270, .{});
        try expect(v.renaming == null and other.widget.isFocused());
        try expectText("p5.jpg", r.names[5]);
        // A good one is kept then, also with a click on another item.
        try expect(try v.startRename(5));
        try typeText(&s, window, "five");
        try single(&s, window, 60, 270, .{});
        try expectText("five.jpg", r.names[5]);
        try expect(try v.startRename(5));
        try typeText(&s, window, "V");
        try click(&s, v, 6);
        try expectText("V.jpg", r.names[5]);
        try expectEqual(6, v.current.?);
        // A click in the field only puts the cursor there.
        try expect(try v.startRename(5));
        try app.check();
        const inside = field.widget.rect;
        try single(&s, window, inside.centerX(), inside.centerY(), .{});
        try expectEqual(5, v.renaming.?);
        try expectText("", field.selected());

        // It waits while the window does not have the keyboard.
        try typeText(&s, window, "x");
        const typed = try testing.allocator.dupe(u8, field.text());
        defer testing.allocator.free(typed);
        try s.headless.post(window, .focus_out);
        try app.check();
        try expectEqual(5, v.renaming.?);
        try s.headless.post(window, .focus_in);
        try app.check();
        try expect(field.widget.isFocused());
        try expectText(typed, field.text());

        // It stays with its item.
        try v.itemsRemoved(0, 2);
        try expectEqual(3, v.renaming.?);
        try v.itemsInserted(1, 2);
        try expectEqual(5, v.renaming.?);
        try app.check();
        try v.itemsRemoved(5, 1);
        try expect(v.renaming == null and w.isFocused());
        try v.itemsInserted(5, 1);

        // Another order, and none at all.
        r.does = .sort;
        try expect(try v.startRename(7));
        try typeText(&s, window, "last");
        try press(&s, window, .enter, "\r");
        try expect(v.renaming == null);
        try expectEqual(29, v.current.?);
        try expectText("last.jpg", r.names[29]);
        r.does = .remove_all;
        try expect(try v.startRename(7));
        try typeText(&s, window, "none");
        try press(&s, window, .tab, "\t");
        try expect(v.renaming == null and v.count == 0);
        try app.check();
    }
}

test "renaming what has a long name, or none, or is hidden" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 200), "");
    v.picture_size = 30;
    v.name_length = 6;
    const names = [_][]const u8{ "A name that has no room below its picture", "\u{e4}\u{f6}", "" };
    var things: Renamed = .{ .things = .{ .count = 3 }, .kept = .init(testing.allocator), .view = v };
    defer things.kept.deinit();
    @memcpy(things.names[0..3], &names);
    try v.setSource(things.source());
    try window.show();
    try s.headless.post(window, .focus_in);
    for (0..3) |i| {
        try expect(try v.startRename(i));
        try app.check();
        const r = v.editor.?.widget.rect;
        try expect(v.area.view.eql(v.area.view.merge(r)));
        try expect(if (i == 0) v.sizes.plate.w + 50 < r.w else r.w == v.sizes.plate.w);
        try expectText(names[i], v.editor.?.selected());
    }
    // What was typed is not lost when it is hidden.
    try typeText(&s, window, "typed");
    v.group.widget.hide();
    try app.check();
    try expectText("typed", things.names[2]);
    v.group.widget.show();
    // Without names there is nothing to edit.
    v.names = false;
    v.group.widget.relayout();
    try expect(!try v.startRename(1));
    v.names = true;
    v.group.widget.deactivate();
    try expect(!try v.startRename(1));
    v.group.widget.activate();
    try expect(try v.startRename(1));
    v.names = false;
    v.group.widget.relayout();
    try app.check();
    try expect(v.renaming == null);
    v.names = true;
    // There are fewer now. The program is not asked for one that is gone.
    try expect(try v.startRename(2));
    try typeText(&s, window, "more");
    const times = things.asked;
    things.things.count = 1;
    try v.itemsChanged();
    try expect(v.renaming == null and try v.stopRename(true));
    try expectEqual(times, things.asked);
}

/// An IconView with a list that can become shorter and longer.
const Shelf = struct {
    view: *flitz.IconView = undefined,
    list: std.ArrayList(u8) = .empty,
    asked: usize = 0,
    /// The least place where others may go.
    first: usize = 0,
    things: Things = .{ .count = 0 },
    name: [4]u8 = undefined,

    fn from(context: *anyopaque) *Shelf {
        return @ptrCast(@alignCast(context));
    }
    fn start(a: *Shelf, window: *flitz.Window, x: i32, numbers: []const u8) !void {
        try a.list.appendSlice(testing.allocator, numbers);
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 10, 10), "");
        a.view = v;
        v.picture_size = 30;
        v.name_length = 4;
        v.multiple = true;
        v.moving = .{ .context = a, .move = move };
        v.receiving = .{ .context = a, .receive = receive, .accepts = accepts };
        v.group.widget.when = .{ .release = true };
        v.group.widget.setCallback(countCall, null);
        try v.setSource(.{ .context = a, .vtable = &.{ .count = number, .item = item, .picture = picture } });
        v.wanted_columns = 3;
        v.wanted_rows = 3;
        const size = try v.group.widget.measure();
        v.group.widget.resize(.init(x, 0, size.w, size.h));
    }
    fn number(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const a = from(context);
        return .{ .name = std.fmt.bufPrint(&a.name, "{d}", .{a.list.items[i]}) catch unreachable };
    }
    fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const a = from(context);
        a.asked += 1;
        a.things.side = 30;
        return a.things.imageOf(a.list.items[i]);
    }
    fn move(context: *anyopaque, v: *flitz.IconView, to: usize) app.Error!void {
        try v.moveSelected(u8, from(context).list.items, to);
    }
    fn accepts(context: *anyopaque, _: *flitz.IconView, other: flitz.RowList, to: usize) bool {
        return other == .icons and from(context).first <= to;
    }
    fn receive(context: *anyopaque, v: *flitz.IconView, other: flitz.RowList, to: usize) app.Error!void {
        const theirs = from(other.icons.source.?.context);
        try v.takeSelected(u8, testing.allocator, &from(context).list, other.icons, &theirs.list, to);
    }
    /// Also that each picture belongs to its item.
    fn expectItems(a: *Shelf, wanted: []const u8) !void {
        try testing.expectEqualSlices(u8, wanted, a.list.items);
        try app.check();
        const v = a.view;
        try expectEqual(wanted.len, v.count);
        for (0..v.count) |i| {
            const r = v.onScreen(v.plateOf(i));
            if (!v.area.view.eql(v.area.view.merge(r))) continue;
            const o = v.group.widget.rect;
            try expectEqual(Things.pixelOf(a.list.items[i]), v.group.widget.topWindow().?.surface.at(@intCast(o.x + r.centerX()), @intCast(o.y + r.y + v.sizes.pad + 15)));
        }
    }
    /// In the window, left or right of the middle of an item, in the order of reading.
    fn beside(a: *const Shelf, i: usize, after: bool) [2]i32 {
        const r = a.view.onScreen(a.view.plateOf(i));
        const o = a.view.group.widget.rect;
        return .{ o.x + r.centerX() + @as(i32, if (after != app.right_to_left) 12 else -12), o.y + r.centerY() };
    }
};

const Shelves = struct {
    s: Setup = undefined,
    window: *flitz.Window = undefined,
    a: Shelf = .{},
    b: Shelf = .{},

    fn start(p: *Shelves, a: []const u8, b: []const u8) !void {
        try p.s.start();
        errdefer flitz.deinit();
        p.window = try .create(500, 400, "test");
        try p.a.start(p.window, 0, a);
        try p.b.start(p.window, 250, b);
        try p.window.show();
        try p.s.headless.post(p.window, .focus_in);
        try app.check();
        shared.calls = 0;
    }
    fn end(p: *Shelves) void {
        p.window.destroy();
        p.a.list.deinit(testing.allocator);
        p.b.list.deinit(testing.allocator);
        flitz.deinit();
    }
};

test "dragging pictures to another view" {
    for ([_]bool{ false, true }) |rtl| {
        var p: Shelves = .{};
        try p.start(&.{ 0, 1, 2, 3, 4, 5 }, &.{ 10, 11, 12, 13 });
        defer p.end();
        app.setRightToLeft(rtl);
        try app.check();
        const a = p.a.view;
        const b = p.b.view;
        const w = p.window;
        try p.a.expectItems(&.{ 0, 1, 2, 3, 4, 5 });
        try p.b.expectItems(&.{ 10, 11, 12, 13 });

        // Three, two of them together. The line is only in the other view.
        _ = a.selectOnly(1);
        for ([_]usize{ 2, 4 }) |i| _ = a.setSelected(i, true);
        a.setCurrent(4);
        const asked_before = .{ p.a.asked, p.b.asked };
        const to = p.b.beside(1, true);
        try holdTo(&p.s, w, p.a.beside(1, true), to);
        try expect(a.landing == null);
        try expectEqual(2, b.landing.?.to);
        const line = b.onScreen(b.landingLine(b.landing.?));
        try expectEqual(b.group.widget.style.get(.selection_color).pixel(), w.surface.at(@intCast(b.group.widget.rect.x + line.x), @intCast(line.centerY())));
        try expectEqual(0, shared.calls);
        try mouse(&p.s, w, to[0], to[1], false);
        try p.a.expectItems(&.{ 0, 3, 5 });
        try p.b.expectItems(&.{ 10, 11, 1, 2, 4, 12, 13 });
        try expectSelected(b, &.{ 2, 3, 4 });
        try expectSelected(a, &.{});
        try expectEqual(2, b.current.?);
        try expect(b.group.widget.isFocused());
        try expect(a.landing == null and b.landing == null and a.push == .nothing);
        // Each has told it once, and the pictures have come along.
        try expectEqual(2, shared.calls);
        try expectEqual(asked_before[0], p.a.asked);
        try expectEqual(asked_before[1], p.b.asked);

        // It still works within one view, also after the mouse was over the other.
        const back = p.a.beside(2, true);
        try holdTo(&p.s, w, p.a.beside(0, true), to);
        try expect(b.landing != null and a.landing == null);
        try moveTo(&p.s, w, back[0], back[1]);
        try expect(b.landing == null);
        try expectEqual(3, a.landing.?.to);
        try mouse(&p.s, w, back[0], back[1], false);
        try p.a.expectItems(&.{ 3, 5, 0 });

        // The escape key, and a place that is refused.
        try holdTo(&p.s, w, p.a.beside(0, true), to);
        try press(&p.s, w, .escape, "");
        try expect(b.landing == null and w.isShown());
        try moveTo(&p.s, w, to[0], to[1]);
        try mouse(&p.s, w, to[0], to[1], false);
        p.b.first = 3;
        try holdTo(&p.s, w, p.a.beside(0, true), to);
        try expect(b.landing == null);
        try mouse(&p.s, w, to[0], to[1], false);
        try p.a.expectItems(&.{ 3, 5, 0 });
        p.b.first = 0;

        // All that are there, and into the empty view again.
        for (0..3) |i| _ = a.setSelected(i, true);
        const start = p.b.beside(0, false);
        try carry(&p.s, w, p.a.beside(0, true), start, .{});
        try p.b.expectItems(&.{ 3, 5, 0, 10, 11, 1, 2, 4, 12, 13 });
        try p.a.expectItems(&.{});
        _ = b.selectOnly(3);
        const empty = [2]i32{ a.area.view.centerX(), a.area.view.centerY() };
        try holdTo(&p.s, w, p.b.beside(3, true), empty);
        try expectEqual(0, a.landing.?.to);
        try mouse(&p.s, w, empty[0], empty[1], false);
        try p.a.expectItems(&.{10});
        try expectEqual(0, a.current.?);

        // Pictures of another size are asked for again.
        b.picture_size = 40;
        b.group.widget.relayout();
        try app.check();
        const before = p.b.asked;
        try carry(&p.s, w, p.a.beside(0, true), p.b.beside(0, false), .{});
        try expect(before < p.b.asked);
        try p.b.expectItems(&.{ 10, 3, 5, 0, 11, 1, 2, 4, 12, 13 });
        app.setRightToLeft(false);
    }
}

test "pictures for another view with the keyboard" {
    var p: Shelves = .{};
    try p.start(&.{ 0, 1, 2, 3 }, &.{ 10, 11 });
    defer p.end();
    const a = p.a.view;
    const b = p.b.view;
    const w = p.window;
    // Nothing is selected.
    try expect(a.group.widget.takeFocus());
    try hold(&p.s, w, key_x, ctrl);
    try hold(&p.s, w, key_v, ctrl);
    _ = a.selectOnly(1);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(0);
    // The line shows where, before the keys are pressed.
    try app.check();
    const line = b.onScreen(b.landingLine(.{ .to = 1, .at_end = true }));
    const at = [2]u32{ @intCast(b.group.widget.rect.x + line.x), @intCast(line.y + 1) };
    const blue = b.group.widget.style.get(.selection_color).pixel();
    try expectEqual(blue, w.surface.at(at[0], at[1]));
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{ 0, 2, 3 });
    try p.b.expectItems(&.{ 10, 1, 11 });
    try expect(blue != w.surface.at(at[0], at[1]));
    // In front of the current one. Then nothing waits any longer.
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(2);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(0);
    try hold(&p.s, w, key_v, .{ .ctrl = true, .shift = true });
    try p.b.expectItems(&.{ 3, 10, 1, 11 });
    try hold(&p.s, w, key_v, ctrl);
    try p.b.expectItems(&.{ 3, 10, 1, 11 });
    // The escape key, from the other view.
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(0);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    try press(&p.s, w, .escape, "");
    try expect(w.isShown());
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{ 0, 2 });
    // Behind the last one if none is current, and into an empty one.
    try expect(a.group.widget.takeFocus());
    for (0..2) |i| _ = a.setSelected(i, true);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(null);
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{});
    try p.b.expectItems(&.{ 3, 10, 1, 11, 0, 2 });
    _ = b.selectOnly(5);
    try hold(&p.s, w, key_x, ctrl);
    try expect(a.group.widget.takeFocus());
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{2});
}

test "another view for pictures scrolls, and may go away" {
    var p: Shelves = .{};
    var many: [60]u8 = undefined;
    for (&many, 0..) |*one, i| one.* = @intCast(i + 10);
    try p.start(&.{ 0, 1, 2 }, &many);
    defer p.end();
    const a = p.a.view;
    const b = p.b.view;
    const w = p.window;
    const o = b.group.widget.rect;
    const near = [2]i32{ o.x + b.area.view.centerX(), o.y + b.area.view.bottom() - 3 };
    try holdTo(&p.s, w, p.a.beside(0, true), near);
    const until = app.now() + 20 * std.time.ns_per_s;
    while (b.area.y < b.area.content.h - b.area.view.h and app.now() < until) try app.wait(0.02);
    try expectEqual(b.area.content.h - b.area.view.h, b.area.y);
    try expectEqual(0, a.area.y);
    try mouse(&p.s, w, near[0], near[1], false);
    try expect(57 < b.current.?);
    try expectEqual(0, p.b.list.items[b.current.?]);
    try expectEqual(61, b.count);
    try app.check();

    // Something else happens to the other view while the mouse is over it.
    const to = [2]i32{ near[0], o.y + 40 };
    try holdTo(&p.s, w, p.a.beside(0, true), to);
    try expect(b.landing != null);
    b.group.widget.hide();
    try app.check();
    try expect(b.landing == null);
    try mouse(&p.s, w, to[0], to[1], false);
    try expectEqual(2, a.count);
    b.group.widget.show();
    try app.check();
    // The one with the items is hidden.
    try holdTo(&p.s, w, p.a.beside(0, true), to);
    try expect(b.landing != null);
    a.group.widget.hide();
    try app.check();
    try expect(b.landing == null);
    try mouse(&p.s, w, to[0], to[1], false);
    a.group.widget.show();
    try app.check();
    // Without "moving" nothing goes, and without "receiving" nothing comes.
    const receiving = b.receiving;
    b.receiving = null;
    try carry(&p.s, w, p.a.beside(0, true), to, .{});
    b.receiving = receiving;
    try expectEqual(2, a.count);
    try holdTo(&p.s, w, p.a.beside(0, true), to);
    try expect(b.landing != null);
    b.group.widget.destroy();
    try app.check();
    try mouse(&p.s, w, to[0], to[1], false);
    try expectEqual(2, a.count);
    // Taken with the keyboard, and then its view is gone.
    var c: Shelf = .{};
    defer c.list.deinit(testing.allocator);
    try c.start(w, 250, &.{20});
    try app.check();
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(0);
    try hold(&p.s, w, key_x, ctrl);
    a.group.widget.destroy();
    try expect(c.view.group.widget.takeFocus());
    try hold(&p.s, w, key_v, ctrl);
    try c.expectItems(&.{20});
}

test "pictures and the rows of a table" {
    var p: Shelves = .{};
    try p.start(&.{ 1, 2, 3 }, &.{});
    defer p.end();
    const v = p.a.view;
    const w = p.window;
    p.b.view.group.widget.hide();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&w.group, .init(250, 0, 240, 300), 3);
    const t = orders.table;
    const Own = struct {
        var shelf: *Shelf = undefined;
        var all: *Orders = undefined;
        fn move(_: *anyopaque, table: *flitz.Table, to: usize) app.Error!void {
            try table.moveSelected(Orders.Order, all.list.items, to);
        }
        fn toTable(_: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) app.Error!void {
            const i = other.icons.nextSelected(0).?;
            try all.list.insert(testing.allocator, to, .{ .number = shelf.list.orderedRemove(i) });
            try other.icons.itemsRemoved(i, 1);
            try table.rowsInserted(to, 1);
            _ = table.selectOnly(to);
        }
        fn toView(_: *anyopaque, view: *flitz.IconView, other: flitz.RowList, to: usize) app.Error!void {
            const i = other.table.nextSelected(0).?;
            try shelf.list.insert(testing.allocator, to, @intCast(all.list.orderedRemove(i).number));
            try other.table.rowsRemoved(i, 1);
            try view.itemsInserted(to, 1);
            _ = view.selectOnly(to);
        }
    };
    Own.shelf = &p.a;
    Own.all = &orders;
    for (orders.list.items, 50..) |*order, i| order.number = @intCast(i);
    t.row_height = 24;
    t.moving = .{ .context = &orders, .move = Own.move };
    t.receiving = .{ .context = &orders, .receive = Own.toTable };
    try app.check();
    const x = 250 + t.area.view.x + 8;
    const y = t.area.view.y + 12;
    // The view only takes items of views at first.
    _ = t.selectOnly(0);
    try holdTo(&p.s, w, .{ x, y }, p.a.beside(0, true));
    try expect(v.landing == null);
    try mouse(&p.s, w, p.a.beside(0, true)[0], p.a.beside(0, true)[1], false);
    try expectEqual(3, t.count);
    v.receiving = .{ .context = &p.a, .receive = Own.toView };
    try carry(&p.s, w, .{ x, y }, p.a.beside(0, true), .{});
    try p.a.expectItems(&.{ 1, 50, 2, 3 });
    try expectEqual(2, t.count);
    _ = v.selectOnly(3);
    try holdTo(&p.s, w, p.a.beside(3, true), .{ x, y + 5 });
    try expectEqual(1, t.landing.?.to);
    try mouse(&p.s, w, x, y + 5, false);
    try p.a.expectItems(&.{ 1, 50, 2 });
    for ([_]u32{ 51, 3, 52 }, orders.list.items) |number, order| try expectEqual(number, order.number);
}

/// An IconView whose items have a number each, as their name and as the color of the picture.
const Album = struct {
    view: *flitz.IconView = undefined,
    list: [40]u8 = undefined,
    count: usize = 0,
    asked: usize = 0,
    moves: usize = 0,
    /// Nothing may go in front of the first ones.
    fixed: usize = 0,
    does: enum { list, itself } = .list,
    things: Things = .{ .count = 0 },
    name: [4]u8 = undefined,

    fn start(a: *Album, window: *flitz.Window, columns: i32, rows: i32, n: usize) !void {
        a.count = n;
        for (&a.list, 0..) |*one, i| one.* = @intCast(i);
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 10, 10), "");
        a.view = v;
        v.picture_size = 30;
        v.name_length = 4;
        v.moving = .{ .context = a, .move = move, .accepts = accepts };
        try v.setSource(.{ .context = a, .vtable = &.{ .count = number, .item = item, .picture = picture } });
        v.wanted_columns = @intCast(columns);
        v.wanted_rows = @intCast(rows);
        const size = try v.group.widget.measure();
        v.group.widget.resize(.init(0, 0, size.w, size.h));
    }
    fn number(context: *anyopaque) usize {
        const a: *Album = @ptrCast(@alignCast(context));
        return a.count;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const a: *Album = @ptrCast(@alignCast(context));
        return .{ .name = std.fmt.bufPrint(&a.name, "{d}", .{a.list[i]}) catch unreachable };
    }
    fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const a: *Album = @ptrCast(@alignCast(context));
        a.asked += 1;
        a.things.side = 30;
        return a.things.imageOf(a.list[i]);
    }
    fn accepts(context: *anyopaque, _: *flitz.IconView, to: usize) bool {
        const a: *Album = @ptrCast(@alignCast(context));
        return a.fixed <= to;
    }
    fn move(context: *anyopaque, v: *flitz.IconView, to: usize) app.Error!void {
        const a: *Album = @ptrCast(@alignCast(context));
        a.moves += 1;
        if (a.does == .list) return v.moveSelected(u8, a.list[0..a.count], to);
        // Only for one item.
        const at = v.nextSelected(0).?;
        const one = a.list[at];
        std.mem.copyForwards(u8, a.list[at .. a.count - 1], a.list[at + 1 .. a.count]);
        const then = if (at < to) to - 1 else to;
        std.mem.copyBackwards(u8, a.list[then + 1 .. a.count], a.list[then .. a.count - 1]);
        a.list[then] = one;
        try v.itemsMoved(to);
    }
    fn expectOrder(a: *Album, wanted: []const u8) !void {
        try testing.expectEqualSlices(u8, wanted, a.list[0..wanted.len]);
        // The pictures have gone with them.
        const v = a.view;
        for (0..a.count) |i| {
            const p = middleOf(v, i);
            const r = v.onScreen(v.plateOf(i));
            if (!v.area.view.eql(v.area.view.merge(r))) continue;
            const y = r.y + v.sizes.pad + 15;
            try expectEqual(Things.pixelOf(a.list[i]), v.group.widget.topWindow().?.surface.at(@intCast(p[0]), @intCast(y)));
        }
    }
    /// Left or right of the middle of an item, in the order of reading.
    fn beside(a: *const Album, i: usize, after: bool) [2]i32 {
        const p = middleOf(a.view, i);
        return .{ if (after != app.right_to_left) p[0] + 12 else p[0] - 12, p[1] };
    }
};

test "putting pictures in another order" {
    for ([_]bool{ false, true, false, true }, [_]bool{ false, false, true, true }) |rtl, multiple| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(400, 400, "test");
        defer window.destroy();
        var a: Album = .{};
        try a.start(window, 3, 3, 8);
        const v = a.view;
        v.multiple = multiple;
        try v.itemsChanged();
        const w = &v.group.widget;
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        try expectEqual(3, v.columns);
        try a.expectOrder(&.{ 0, 1, 2, 3, 4, 5, 6, 7 });
        const asked_before = a.asked;

        // To the right, and the line is at the end of the first row.
        try holdTo(&s, window, middleOf(v, 0), a.beside(2, true));
        try expect(v.push == .move);
        try expectEqual(3, v.landing.?.to);
        try expect(v.landing.?.at_end);
        const line = v.onScreen(v.landingLine(v.landing.?));
        try expectEqual(v.onScreen(v.plateOf(2)).y, line.y + @divTrunc(v.sizes.gap, 2));
        try expect(if (rtl) line.x < v.onScreen(v.plateOf(2)).x else v.onScreen(v.plateOf(2)).right() < line.right());
        try expectEqual(w.style.get(.selection_color).pixel(), window.surface.at(@intCast(line.x), @intCast(line.centerY())));
        // The same place in the list, but at the start of the next row.
        const next = a.beside(3, false);
        try moveTo(&s, window, next[0], next[1]);
        try expectEqual(3, v.landing.?.to);
        try expect(!v.landing.?.at_end);
        try expect(line.y < v.onScreen(v.landingLine(v.landing.?)).y);
        try mouse(&s, window, next[0], next[1], false);
        try expect(v.push == .nothing and v.landing == null);
        try a.expectOrder(&.{ 1, 2, 0, 3, 4, 5, 6, 7 });
        try expectSelected(v, &.{2});
        try expectEqual(2, v.current.?);

        // Beside itself it stays, and there is no line.
        for ([_][2]i32{ a.beside(2, false), a.beside(2, true), a.beside(1, true), a.beside(3, false) }) |to| {
            const before = a.moves;
            try holdTo(&s, window, middleOf(v, 2), to);
            try expect(v.push == .move and v.landing == null);
            try mouse(&s, window, to[0], to[1], false);
            try expectEqual(before, a.moves);
        }
        // To the end, below the last one and also far below the view.
        for ([_]i32{ v.onScreen(v.plateOf(7)).bottom() - 2, 390 }) |y| {
            const at = middleOf(v, 0);
            const x = a.beside(7, true)[0];
            try holdTo(&s, window, at, .{ x, y });
            try expectEqual(8, v.landing.?.to);
            try mouse(&s, window, x, y, false);
        }
        try a.expectOrder(&.{ 0, 3, 4, 5, 6, 7, 1, 2 });

        // The escape key ends it, and nothing more comes from the mouse.
        const moves = a.moves;
        try holdTo(&s, window, middleOf(v, 0), a.beside(4, true));
        try expect(v.landing != null);
        try press(&s, window, .escape, "");
        try expect(window.isShown() and v.landing == null);
        try moveTo(&s, window, 50, 60);
        try expect(v.landing == null);
        try mouse(&s, window, 50, 60, false);
        // So does hiding.
        try holdTo(&s, window, middleOf(v, 0), a.beside(4, true));
        w.hide();
        try app.check();
        try expect(v.landing == null and v.push != .move);
        w.show();
        try mouse(&s, window, 50, 60, false);
        try app.check();
        // Beside the view there is no place.
        try holdTo(&s, window, middleOf(v, 0), .{ w.rect.right() + 20, 60 });
        try expect(v.push == .move and v.landing == null);
        try mouse(&s, window, w.rect.right() + 20, 60, false);
        try expectEqual(moves, a.moves);

        // The program refuses some.
        a.fixed = 2;
        try holdTo(&s, window, middleOf(v, 5), a.beside(0, true));
        try expect(v.landing == null);
        const at = a.beside(1, true);
        try moveTo(&s, window, at[0], at[1]);
        try expectEqual(2, v.landing.?.to);
        try mouse(&s, window, at[0], at[1], false);
        try a.expectOrder(&.{ 0, 3, 7, 4, 5, 6, 1, 2 });
        a.fixed = 0;

        // Several, from places that are apart.
        if (multiple) {
            _ = v.selectOnly(1);
            _ = v.setSelected(4, true);
            _ = v.setSelected(6, true);
            try app.check();
            try holdTo(&s, window, middleOf(v, 4), a.beside(3, false));
            try expectSelected(v, &.{ 1, 4, 6 });
            const to = a.beside(3, false);
            try mouse(&s, window, to[0], to[1], false);
            try a.expectOrder(&.{ 0, 7, 3, 5, 1, 4, 6, 2 });
            try expectSelected(v, &.{ 2, 3, 4 });
            try expectEqual(3, v.current.?);
        }
        // The program does it without a list for the view.
        a.does = .itself;
        _ = v.selectOnly(1);
        const was = a.list[1];
        try holdTo(&s, window, middleOf(v, 1), a.beside(5, false));
        const to = a.beside(5, false);
        try mouse(&s, window, to[0], to[1], false);
        try expectEqual(was, a.list[4]);
        try expectSelected(v, &.{4});
        try a.expectOrder(a.list[0..8]);
        // Every picture was asked for only once.
        try expectEqual(asked_before, a.asked);
    }
}

test "putting pictures in another order with the keyboard" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(400, 400, "test");
        defer window.destroy();
        var a: Album = .{};
        try a.start(window, 3, 3, 8);
        const v = a.view;
        v.multiple = true;
        try v.itemsChanged();
        const other: *flitz.Button = try .create(&window.group, .init(300, 370, 90, 20), "Other");
        _ = other;
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        const w = &v.group.widget;
        try expect(w.takeFocus());
        const next: flitz.event.Key = if (rtl) .left else .right;
        const back: flitz.event.Key = if (rtl) .right else .left;
        // Nothing is selected.
        try hold(&s, window, next, .{ .alt = true });
        try expectEqual(0, a.moves);
        _ = v.selectOnly(1);
        const steps = [_]struct { flitz.event.Key, []const u8, usize }{
            .{ next, &.{ 0, 2, 1, 3, 4, 5, 6, 7 }, 2 },
            .{ next, &.{ 0, 2, 3, 1, 4, 5, 6, 7 }, 3 },
            .{ .up, &.{ 1, 0, 2, 3, 4, 5, 6, 7 }, 0 },
            .{ .up, &.{ 1, 0, 2, 3, 4, 5, 6, 7 }, 0 },
            .{ back, &.{ 1, 0, 2, 3, 4, 5, 6, 7 }, 0 },
            .{ .down, &.{ 0, 2, 3, 1, 4, 5, 6, 7 }, 3 },
            .{ next, &.{ 0, 2, 3, 4, 1, 5, 6, 7 }, 4 },
            .{ next, &.{ 0, 2, 3, 4, 5, 1, 6, 7 }, 5 },
            // The last row is shorter.
            .{ .down, &.{ 0, 2, 3, 4, 5, 6, 7, 1 }, 7 },
            .{ .down, &.{ 0, 2, 3, 4, 5, 6, 7, 1 }, 7 },
            .{ next, &.{ 0, 2, 3, 4, 5, 6, 7, 1 }, 7 },
            .{ back, &.{ 0, 2, 3, 4, 5, 6, 1, 7 }, 6 },
        };
        for (steps) |step| {
            try hold(&s, window, step[0], .{ .alt = true });
            try a.expectOrder(step[1]);
            try expectSelected(v, &.{step[2]});
            try expectEqual(step[2], v.current.?);
            try expect(w.isFocused());
        }
        // Several come together first.
        _ = v.selectOnly(0);
        _ = v.setSelected(3, true);
        try hold(&s, window, .up, .{ .alt = true });
        try a.expectOrder(&.{ 0, 4, 2, 3, 5, 6, 1, 7 });
        // Without "moving" the keys are for others.
        v.moving = null;
        const n = a.moves;
        try hold(&s, window, .down, .{ .alt = true });
        try expectEqual(n, a.moves);
    }
}

test "moving pictures past the edge, out of the view, and while others come and go" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 400, "test");
    defer window.destroy();
    var a: Album = .{};
    try a.start(window, 3, 2, 12);
    const v = a.view;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Near the lower edge it scrolls to the end.
    const x = a.beside(2, true)[0];
    const low = v.area.view.bottom() - 3;
    try holdTo(&s, window, middleOf(v, 0), .{ x, low });
    const until = app.now() + 20 * std.time.ns_per_s;
    while (v.group.widget.hasTimeout() and app.now() < until) _ = try app.wait(0.02);
    try expectEqual(0, v.area.edgeAtMouse());
    try expect(!v.group.widget.hasTimeout());
    try expectEqual(12, v.landing.?.to);
    try mouse(&s, window, x, low, false);
    try expectEqual(0, a.list[11]);
    try expectEqual(11, v.current.?);

    // The program removes some meanwhile.
    v.area.y = 0;
    v.group.widget.relayout();
    _ = v.selectOnly(1);
    v.area.y = 0;
    try app.check();
    try holdTo(&s, window, middleOf(v, 1), a.beside(5, true));
    try expectEqual(6, v.landing.?.to);
    a.count = 4;
    try v.itemsRemoved(4, 8);
    try expect(v.landing == null);
    try app.check();
    const end = a.beside(3, true);
    try moveTo(&s, window, end[0], end[1]);
    try expectEqual(4, v.landing.?.to);
    a.count = 0;
    try v.itemsRemoved(0, 4);
    try moveTo(&s, window, end[0], end[1] + 1);
    try expect(v.landing == null);
    const moves = a.moves;
    try mouse(&s, window, end[0], end[1], false);
    try expectEqual(moves, a.moves);

    // A name that is being edited goes with its item.
    a.count = 8;
    try v.itemsInserted(0, 8);
    var renamed: Renamed = .{ .things = .{ .count = 8 }, .kept = .init(testing.allocator), .view = v };
    defer renamed.kept.deinit();
    for (&renamed.names) |*name| name.* = "name";
    try v.setSource(renamed.source());
    try app.check();
    try expect(try v.startRename(1));
    try v.itemsMoved(5);
    try app.check();
    try expectEqual(4, v.renaming.?);
    try expectEqual(v.onScreen(v.plateOf(4)).centerX(), v.editor.?.widget.rect.centerX());
    try expect(v.onScreen(v.plateOf(4)).contains(v.editor.?.widget.rect.centerX(), v.editor.?.widget.rect.centerY()));
    try expect(try v.stopRename(false));

    // With both, it is dragged to others outside of the view.
    var things: Things = .{ .count = 8 };
    v.dragging = .{ .context = &things, .start = Things.startDrag };
    try holdTo(&s, window, middleOf(v, 0), a.beside(1, true));
    try expect(v.push == .move and v.landing != null and things.drags == 0);
    try moveTo(&s, window, v.group.widget.rect.right() + 20, 60);
    try expectEqual(1, things.drags);
    try expect(v.push == .nothing and v.landing == null);
    try mouse(&s, window, v.group.widget.rect.right() + 20, 60, false);
    try app.check();
}
