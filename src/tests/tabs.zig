// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Tabs and pages.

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
const tipText = helpers.tipText;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const TabCloser = shared.TabCloser;
const manyTabs = shared.manyTabs;
const windowBeside = shared.windowBeside;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const expectText = std.testing.expectEqualStrings;

test "tabs" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const t: *flitz.TabGroup = try .create(&window.group, .{});
    var cards: [3]*flitz.Group = undefined;
    var buttons: [3]*flitz.Button = undefined;
    for (&cards, &buttons, [_][]const u8{ "&One", "&Two", "T&hree" }) |*card, *b, label| {
        card.* = try .create(&t.group, .{}, label);
        b.* = try .create(card.*, .{}, "&Go");
        b.*.widget.setCallback(countCall, null);
        try card.*.setLayout(flitz.layout.column(&.{fixed(b.*)}), .{});
    }
    cards[1].widget.wanted = .{ .w = 250, .h = 90 };
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(t)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Big enough for each of them, and only one is shown.
    try expect(250 <= window.widget().rect.w and 90 + 20 < window.widget().rect.h);
    try expectEqual(0, t.value());
    try expect(cards[0].widget.visible() and !cards[1].widget.visible() and !cards[2].widget.visible());
    try expect(cards[2].widget.rect.eql(cards[0].widget.rect));

    shared.calls = 0;
    t.group.widget.setCallback(countCall, null);
    var x: i32 = 0;
    while (t.value() != 1 and x < 200) : (x += 10) {
        try s.headless.click(window, x, 12);
        try app.check();
    }
    try expectEqual(1, t.value());
    try expectEqual(1, shared.calls);
    // Hidden cards still count.
    const size = try t.group.widget.measure();
    try expect(250 <= size.w and 90 + 20 < size.h);
    t.setCurrent(&cards[0].widget);
    try std.testing.expectEqual(size, try t.group.widget.measure());
    t.setCurrent(&cards[1].widget);
    // The focus went along.
    try expect(buttons[1].widget.isFocused());
    // Letters are only for the card in front, and for tabs.
    try press(&s, window, .char('g'), "g");
    try expectEqual(2, shared.calls);
    try press(&s, window, .char('h'), "h");
    try expectEqual(2, t.value());
    try hold(&s, window, .tab, .{ .ctrl = true });
    try expectEqual(0, t.value());
    try hold(&s, window, .tab, .{ .ctrl = true, .shift = true });
    try expectEqual(2, t.value());
    // From the button to the tabs and back.
    try hold(&s, window, .tab, .{ .shift = true });
    try expect(t.group.widget.isFocused());
    try press(&s, window, .left, "");
    try expectEqual(1, t.value());
    try expect(t.group.widget.isFocused());
    try press(&s, window, .tab, "\t");
    try expect(buttons[1].widget.isFocused());
    // Released elsewhere.
    shared.calls = 0;
    try mouse(&s, window, 15, 12, true);
    try moveTo(&s, window, 100, 100);
    try mouse(&s, window, 100, 100, false);
    try expectEqual(0, shared.calls);
    // One that is taken away is not in front any more.
    cards[1].widget.destroy();
    try app.check();
    try expectEqual(1, t.value());
    try expect(cards[2].widget.visible());
    t.at_bottom = true;
    t.group.widget.relayout();
    try app.check();
    try expect(cards[2].widget.rect.y < 5);
    t.group.clear();
    try app.check();
    try expectEqual(null, t.value());
}

fn tabPlace(t: *const flitz.TabGroup, card: *const flitz.Widget) !flitz.Rectangle {
    var it = try t.tabs();
    while (try it.next()) |tab| if (tab[0] == card) return tab[1];
    return error.TestUnexpectedResult;
}

fn pushMiddle(s: *Setup, window: *flitz.Window, r: flitz.Rectangle, button: flitz.event.Button) !void {
    app.current.is_click = false;
    try moveTo(s, window, r.centerX(), r.centerY());
    for ([_]bool{ true, false }) |down| {
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = r.centerX(), .y = r.centerY() }, .button = button, .down = down, .time_ms = 0 } });
        try app.check();
    }
}

test "tabs that keep their width" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |at_bottom| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 12);
        const w = &t.group.widget;
        t.at_bottom = at_bottom;
        const all = t.group.children.items;
        const wide = try w.measure();
        t.keeps_width = true;
        const less = try w.measure();
        try expect(less.w < wide.w and less.h == wide.h);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        // Each of them can be brought to where it is seen, with all of its width.
        for ([_]usize{ 5, 11, 0, 7, 6, 1, 10 }) |i| {
            t.setCurrent(all[i]);
            try app.check();
            const seen = (try t.tabs()).view();
            const r = try tabPlace(t, all[i]);
            try expectEqual(r, r.intersect(seen));
            try expectEqual(try t.tabWidth(all[i]), r.w);
            try expect((try t.tabs()).arrow().intersect(seen).isEmpty());
        }
        // Also one that is new, and gets the focus from the old one.
        t.setCurrent(all[0]);
        try app.check();
        try expect(all[0].takeFocus());
        const added: *flitz.Group = try .create(&t.group, .{}, "Added");
        const its_field: *flitz.Input = try .create(added, .{}, "");
        t.setCurrent(&added.widget);
        try app.check();
        const new_place = try tabPlace(t, &added.widget);
        try expectEqual(new_place, new_place.intersect((try t.tabs()).view()));
        try expect(t.current() == &added.widget and its_field.widget.isFocused());
        // But not if it stays behind.
        const kept_offset = t.offset;
        t.setCurrent(all[11]);
        try app.check();
        added.widget.destroy();
        const behind: *flitz.Group = try .create(&t.group, .{}, "Behind");
        try wheel(&s, window, 100, (try t.tabs()).y + 8, -1000);
        try expect(0 < kept_offset and t.offset == 0 and t.value() == 11);
        behind.widget.destroy();
        try app.check();
        try expect(t.offset == 0 and t.value() == 11);
        // The hints.
        const saved = flitz.Tooltip.delay;
        defer flitz.Tooltip.delay = saved;
        flitz.Tooltip.delay = 0;
        var closer: TabCloser = .{};
        t.closing = closer.closing();
        t.group.children.items[1].tooltip = "hint";
        t.setCurrent(t.group.children.items[1]);
        try app.check();
        const hinted = try tabPlace(t, t.group.children.items[1]);
        const its_cross = t.crossOf(t.group.children.items[1], hinted);
        const its_arrow = (try t.tabs()).arrow();
        const text_x = if (rtl) hinted.right() - 12 else hinted.x + 12;
        for ([_][2]i32{ .{ text_x, hinted.centerY() }, .{ its_cross.centerX(), its_cross.centerY() }, .{ its_arrow.centerX(), its_arrow.centerY() } }, [_][]const u8{ "hint", flitz.TabGroup.close_text, flitz.TabGroup.more_text }, 0..) |p, wanted, i| {
            try moveTo(&s, window, p[0], p[1]);
            try testing.expectEqualStrings(wanted, tipText().?);
            try expectEqual(i == 1, t.hovered != null);
        }
        t.closing = null;
        // The wheel scrolls them, but not further than they go, and not away from the user when the card changes.
        t.setCurrent(all[0]);
        try app.check();
        try expectEqual(0, t.offset);
        const y = (try t.tabs()).y + 8;
        try wheel(&s, window, 100, y, 1);
        try expect(0 < t.offset and t.value() == 0);
        const offset = t.offset;
        all[0].relayout();
        try app.check();
        try expectEqual(offset, t.offset);
        try wheel(&s, window, 100, y, 1000);
        const last = try tabPlace(t, all[11]);
        const seen = (try t.tabs()).view();
        try expectEqual(last, last.intersect(seen));
        try wheel(&s, window, 100, y, -1000);
        try expectEqual(0, t.offset);
        // The menu has all of them.
        shared.calls = 0;
        w.setCallback(countCall, null);
        const arrow = (try t.tabs()).arrow();
        const Chooser = struct {
            var setup: *Setup = undefined;
            var win: *flitz.Window = undefined;
            var marked: usize = 0;
            var rows: usize = 0;
            var key: enum { down, escape, destroy } = .down;
            fn act(data: ?*anyopaque) void {
                const g: *flitz.TabGroup = @ptrCast(@alignCast(data.?));
                const m = &flitz.Popup.active.?.menu.group;
                rows = m.children.items.len;
                for (m.children.items, 0..) |item, i| if (item.flags.state) {
                    marked = i;
                };
                // It is no card.
                std.debug.assert(rows == g.group.children.items.len);
                switch (key) {
                    .down => for ([_]flitz.event.Key{ .down, .enter }) |k| post(k),
                    .escape => post(.escape),
                    .destroy => g.group.widget.destroy(),
                }
            }
            fn post(k: flitz.event.Key) void {
                setup.headless.post(win, .{ .key = .{ .key = k, .down = true, .text = "" } }) catch unreachable;
            }
        };
        Chooser.setup = &s;
        Chooser.win = window;
        t.setCurrent(all[3]);
        for ([_]@TypeOf(Chooser.key){ .down, .escape, .destroy }) |key| {
            Chooser.key = key;
            try app.check();
            try app.addTimeout(0.01, .{ .function = Chooser.act, .data = t });
            try mouse(&s, window, arrow.centerX(), arrow.centerY(), true);
            try mouse(&s, window, arrow.centerX(), arrow.centerY(), false);
            try expectEqual(null, flitz.Popup.active);
            try expectEqual(12, Chooser.rows);
            if (key == .destroy) break;
            try expectEqual(@as(usize, if (key == .down) 3 else 4), Chooser.marked);
            try expectEqual(4, t.value().?);
            try expectEqual(1, shared.calls);
        }
        try expectEqual(0, window.group.children.items.len);
    };
}

test "the looks of tabs" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |at_bottom| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 3);
        t.at_bottom = at_bottom;
        const w = &t.group.widget;
        try w.setStyle(.color, .rgb(200, 210, 220));
        try w.setStyle(.selection_color, .rgb(250, 0, 0));
        // The color of a card is not that of its tab.
        try t.group.children.items[0].setStyle(.color, .white);
        t.setCurrent(t.group.children.items[1]);
        try window.show();
        try app.check();
        const strip = try t.tabs();
        for (t.group.children.items, 0..) |card, i| {
            const r = try tabPlace(t, card);
            const front = i == 1;
            const x: u32 = @intCast(w.rect.x + r.x + 6);
            const y = w.rect.y + r.y;
            // Beside the text, from the outer edge to the card.
            const middle = window.surface.at(x, @intCast(y + @divTrunc(r.h, 2))) & 0xffffff;
            const line = window.surface.at(x, @intCast(if (at_bottom) y + r.h - 3 else y + 2)) & 0xffffff;
            const foot = window.surface.at(x, @intCast(if (at_bottom) y - 1 else y + strip.h)) & 0xffffff;
            try expectEqual(front, middle == 0xc8d2dc);
            try expect(front or middle != 0xffffff);
            try expectEqual(front, line == 0xfa0000);
            // Only the others have an edge of the card below them.
            try expectEqual(front, foot == 0xc8d2dc);
        }
    };
}

test "closing tabs" {
    for ([_]bool{ false, true }) |rtl| for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 8);
        const w = &t.group.widget;
        t.keeps_width = true;
        t.at_bottom = scale == 1 or scale == 1.5;
        var closer: TabCloser = .{ .does = .nothing };
        t.closing = closer.closing();
        shared.calls = 0;
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        const all = t.group.children.items;
        closer.fixed_card = all[1];
        // Those that cannot be closed have none.
        try expect(t.crossOf(all[1], try tabPlace(t, all[1])).isEmpty());
        try pushMiddle(&s, window, try tabPlace(t, all[1]), .middle);
        try expect(closer.asked == 0 and t.value() == 1);
        t.setCurrent(all[2]);
        try app.check();
        shared.calls = 0;
        const place = try tabPlace(t, all[2]);
        const cross = t.crossOf(all[2], place);
        try expect(!cross.isEmpty() and cross.eql(cross.intersect(place)));
        // Near the end, but not in the round corner.
        try expectEqual(w.scaled(3), if (rtl) cross.x - place.x else place.right() - cross.right());
        // Something is drawn in its middle, on every screen.
        const x: u32 = @intFromFloat((@as(f32, @floatFromInt(cross.x)) + @as(f32, @floatFromInt(cross.w)) / 2) * scale);
        const y: u32 = @intFromFloat((@as(f32, @floatFromInt(cross.y)) + @as(f32, @floatFromInt(cross.h)) / 2) * scale);
        try expect(window.surface.at(x, y) != window.surface.at(@intFromFloat(@as(f32, @floatFromInt(cross.x + 1)) * scale), y));
        // The program may refuse. The tab stays as it is, and a release elsewhere does nothing.
        try pushMiddle(&s, window, cross, .left);
        try expect(closer.asked == 1 and closer.last == all[2] and shared.calls == 0 and t.value() == 2);
        app.current.is_click = false;
        try mouse(&s, window, cross.centerX(), cross.centerY(), true);
        try moveTo(&s, window, 150, 90);
        try mouse(&s, window, 150, 90, false);
        try expectEqual(1, closer.asked);
        // The next one comes to the front, and gets the focus that was in the old one.
        closer.does = if (rtl) .card else .card_and_focus;
        const field = all[2].asGroup().?.children.items[0];
        try expect(field.takeFocus());
        const following = all[3];
        try pushMiddle(&s, window, cross, .left);
        try expect(t.current() == following and following.visible() and following.containsOptional(app.focus()));
        try expectEqual(7, t.group.children.items.len);
        // One behind does not change what is in front.
        closer.does = .card;
        const other = t.group.children.items[0];
        t.offset = 0;
        w.redraw();
        try app.check();
        try pushMiddle(&s, window, try tabPlace(t, other), .middle);
        try expect(t.current() == following and closer.last == other and t.group.children.items.len == 6);
        // The last one: then it is the one before.
        const end = t.group.children.items[5];
        const before = t.group.children.items[4];
        t.setCurrent(end);
        try app.check();
        try expect(w.takeFocus());
        app.setFocus(w);
        try press(&s, window, .delete, "");
        try expect(closer.last == end and t.current() == before and w.isFocused());
        // Several at once, and then all with the group.
        closer.does = .before;
        try press(&s, window, .delete, "");
        try app.check();
        try expectEqual(0, t.group.children.items.len);
        try expectEqual(null, t.value());
        const again = try manyTabs(window, 3);
        closer.does = .group;
        again.closing = closer.closing();
        try app.check();
        const first = again.group.children.items[0];
        try pushMiddle(&s, window, try tabPlace(again, first), .middle);
        try expectEqual(1, window.group.children.items.len);
        // No room for a cross in narrow ones.
        closer.does = .card;
        const narrow = try manyTabs(window, 30);
        narrow.closing = closer.closing();
        try app.check();
        for (narrow.group.children.items) |card| try expect(narrow.crossOf(card, try tabPlace(narrow, card)).isEmpty());
        const chosen = narrow.group.children.items[9];
        try pushMiddle(&s, window, try tabPlace(narrow, chosen), .left);
        try expect(narrow.current() == chosen);
    };
}

test "several cards that go away at once" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 120, "test");
    defer window.destroy();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const n = 5;
    for (0..n) |front| for (0..n) |a| for (0..n) |b| {
        if (a == b) continue;
        const t = try manyTabs(window, n);
        defer t.group.widget.destroy();
        var cards: [n]*flitz.Widget = undefined;
        @memcpy(&cards, t.group.children.items);
        t.setCurrent(cards[front]);
        try app.check();
        // The next one that is left, or else the last one before it.
        var wanted: ?usize = null;
        for (0..n) |i| {
            if (i == a or i == b) continue;
            if (wanted == null or wanted.? < front) wanted = i;
        }
        cards[a].destroy();
        cards[b].destroy();
        try expect(t.current() == cards[wanted.?]);
        try app.check();
        try expect(t.current() == cards[wanted.?] and cards[wanted.?].visible());
        try expectEqual(t.indexOf(cards[wanted.?]), t.front);
    };

    // One takes the place of the last one, and is scrolled to.
    const t = try manyTabs(window, 12);
    t.keeps_width = true;
    const last = t.group.children.items[11];
    t.setCurrent(last);
    try app.check();
    t.offset = 0;
    t.group.widget.redraw();
    try app.check();
    const new: *flitz.Group = try .create(&t.group, .{}, "In its place");
    last.destroy();
    t.setCurrent(&new.widget);
    try app.check();
    const place = try tabPlace(t, &new.widget);
    try expectEqual(place, place.intersect((try t.tabs()).view()));

    // While a tab is dragged. Escape puts it where it was among those that are left.
    t.group.widget.destroy();
    // The user closes one, and the program all before it, too. The focus goes along.
    {
        const c = try manyTabs(window, 6);
        defer c.group.widget.destroy();
        var closer: TabCloser = .{ .does = .before };
        c.closing = closer.closing();
        c.keeps_width = true;
        const third = c.group.children.items[2];
        const fourth = c.group.children.items[3];
        c.setCurrent(third);
        try app.check();
        try expect(third.takeFocus() and third.containsOptional(app.focus()));
        try pushMiddle(&s, window, try tabPlace(c, third), .middle);
        try expectEqual(3, c.group.children.items.len);
        try expect(c.current() == fourth and fourth.visible() and fourth.containsOptional(app.focus()));
    }
    for (0..n) |gone| for (0..n) |from| for (0..n) |front| {
        if (gone == from) continue;
        const d = try manyTabs(window, n);
        defer d.group.widget.destroy();
        d.moving = true;
        var cards: [n]*flitz.Widget = undefined;
        @memcpy(&cards, d.group.children.items);
        d.setCurrent(cards[front]);
        try app.check();
        const r = try tabPlace(d, cards[from]);
        const y = r.y + 8;
        app.current.is_click = false;
        try mouse(&s, window, r.centerX(), y, true);
        try moveTo(&s, window, r.centerX() + if (from == n - 1) @as(i32, -20) else 20, y);
        try moveTo(&s, window, if (from == n - 1) 1 else 298, y);
        try expect(d.push == .move and d.indexOf(cards[from]) == @as(usize, if (from == n - 1) 0 else n - 1));
        cards[gone].destroy();
        try app.check();
        try expect(d.current() == cards[from]);
        try press(&s, window, .escape, "");
        try expect(window.isShown() and d.push == .nothing);
        var i: usize = 0;
        for (cards, 0..) |card, k| {
            if (k == gone) continue;
            try expect(d.group.children.items[i] == card);
            i += 1;
        }
        const then = if (front != gone) front else if (gone == n - 1) gone - 1 else gone + 1;
        try expect(d.current() == cards[then]);
        try mouse(&s, window, 150, 90, false);
    };
}

test "moving tabs" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |keeps_width| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 5);
        const w = &t.group.widget;
        t.keeps_width = keeps_width;
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        const total = (try t.tabs()).total + 40;
        window.widget().resize(.sized(total, 120));
        w.resize(.sized(total, 120));
        try app.check();
        var first: [5]*flitz.Widget = undefined;
        @memcpy(&first, t.group.children.items);
        // Not if it is not allowed.
        const from_place = try tabPlace(t, first[1]);
        const end_place = try tabPlace(t, first[4]);
        app.current.is_click = false;
        try mouse(&s, window, from_place.centerX(), from_place.centerY(), true);
        try moveTo(&s, window, end_place.centerX(), end_place.centerY());
        try mouse(&s, window, end_place.centerX(), end_place.centerY(), false);
        try testing.expectEqualSlices(*flitz.Widget, &first, t.group.children.items);
        try expectEqual(4, t.value().?);
        t.moving = true;
        // Type into it, then move it: the field keeps the focus.
        t.setCurrent(first[1]);
        try app.check();
        const field = first[1].asGroup().?.children.items[0];
        try expect(field.takeFocus());
        shared.calls = 0;
        app.current.is_click = false;
        const y = from_place.centerY();
        try mouse(&s, window, from_place.centerX(), y, true);
        // Pixel by pixel to the end and back. It only goes one way, though the tabs have different widths.
        var changes: usize = 0;
        var place: usize = 1;
        const onward: i32 = if (rtl) -1 else 1;
        for ([_]i32{ onward, -onward }) |step| {
            for (0..@as(usize, @intCast(total)) * @as(usize, if (step == onward) 1 else 2)) |_| {
                try moveTo(&s, window, app.current.x + step, y);
                // Also when the mouse does not move.
                for (0..2) |_| {
                    const now = t.indexOf(first[1]).?;
                    if (now != place) {
                        try expect(if (step == onward) now == place + 1 else now + 1 == place);
                        changes += 1;
                        place = now;
                    }
                    try moveTo(&s, window, app.current.x, y);
                }
            }
            try expectEqual(@as(usize, if (step == onward) 4 else 0), place);
        }
        try expectEqual(3 + 4, changes);
        try expect(shared.calls == 0 and field.isFocused());
        try mouse(&s, window, app.current.x, y, false);
        try expect(shared.calls == 1 and t.reason == .moved and t.current() == first[1] and field.isFocused());
        try testing.expectEqualSlices(*flitz.Widget, &.{ first[1], first[0], first[2], first[3], first[4] }, t.group.children.items);
        // The group remembers whose card had it last.
        try expectEqual(0, t.group.focus_index.?);
        t.move(first[1], 2);
        try expectEqual(2, t.group.focus_index.?);
        t.move(first[4], 0);
        try expect(t.group.focus_index.? == 3 and t.current() == first[1] and field.isFocused());
        t.move(first[4], 4);
        t.move(first[1], 0);
        try testing.expectEqualSlices(*flitz.Widget, &.{ first[1], first[0], first[2], first[3], first[4] }, t.group.children.items);
        try app.check();
        // Escape puts it back, and what was in front.
        const other = try tabPlace(t, first[3]);
        app.current.is_click = false;
        try mouse(&s, window, other.centerX(), y, true);
        try moveTo(&s, window, if (rtl) total - 1 else 0, y);
        try expect(t.current() == first[3] and t.indexOf(first[3]).? == 0);
        // The focus is in the card, as usual.
        try expect(first[3].containsOptional(app.focus()));
        try press(&s, window, .escape, "");
        try expect(t.current() == first[1] and t.indexOf(first[3]).? == 3);
        try mouse(&s, window, 5, y, false);
        try expectEqual(1, shared.calls);
        // Only a little: then it is a click. The callback comes once.
        app.current.is_click = false;
        try mouse(&s, window, other.centerX(), y, true);
        try moveTo(&s, window, other.centerX() + 5, y);
        try mouse(&s, window, other.centerX() + 5, y, false);
        try expect(shared.calls == 2 and t.reason == .chosen and t.current() == first[3]);
        // With the keys, as they are seen.
        app.setFocus(w);
        try hold(&s, window, if (rtl) .left else .right, .{ .alt = true });
        try expect(shared.calls == 3 and t.reason == .moved and t.indexOf(first[3]).? == 4);
        try hold(&s, window, if (rtl) .left else .right, .{ .alt = true });
        try expectEqual(3, shared.calls);
        try hold(&s, window, if (rtl) .right else .left, .{ .alt = true });
        try expect(shared.calls == 4 and t.indexOf(first[3]).? == 3 and t.current() == first[3]);
        if (!keeps_width) continue;
        // At the edge they scroll.
        w.resize(.sized(150, 120));
        t.setCurrent(first[1]);
        try app.check();
        const start = try tabPlace(t, first[1]);
        app.current.is_click = false;
        try mouse(&s, window, start.centerX(), y, true);
        const edge = (try t.tabs()).view();
        try moveTo(&s, window, if (rtl) edge.x + 1 else edge.right() - 2, y);
        var left: usize = 200;
        while (t.indexOf(first[1]).? < 4) : (left -= 1) {
            try expect(0 < left);
            _ = try app.wait(0.02);
        }
        // It goes away while it is moved.
        first[1].destroy();
        try app.check();
        try moveTo(&s, window, 20, y);
        try mouse(&s, window, 20, y, false);
        try expectEqual(4, t.group.children.items.len);
    };
}

test "one page at a time" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const z: *flitz.WizardGroup = try .create(&window.group, .{});
    try window.group.setLayout(layout.column(&.{grow(z)}), .{ .border = 0 });
    try expectEqual(null, z.value());
    z.next();
    var buttons: [3]*flitz.Button = undefined;
    var pages: [3]*flitz.Group = undefined;
    for (&pages, &buttons, [_][]const u8{ "A", "B is wider\nand higher", "C" }) |*page, *b, name| {
        page.* = try .create(&z.group, .{}, "");
        b.* = try .createReturn(page.*, .{}, name);
        b.*.widget.setCallback(countCall, null);
        try page.*.setLayout(layout.column(&.{fixed(b.*)}), .{});
    }
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    try expectEqual(0, z.value());
    const size = window.widget().rect;
    const largest = try pages[1].widget.measure();
    try expect(largest.w <= size.w and largest.h <= size.h);
    try expect(buttons[0].widget.takeFocus());
    z.previous();
    try expectEqual(0, z.value());
    z.next();
    try app.check();
    try expectEqual(1, z.value());
    // The focus went along.
    try expect(buttons[1].widget.isFocused());
    try expect(size.eql(window.widget().rect));
    // Only the button that can be seen gets the enter key.
    app.setFocus(null);
    buttons[1].widget.setCallback(destroyNothing, null);
    try press(&s, window, .enter, "");
    try expectEqual(0, shared.calls);
    z.next();
    z.next();
    try expectEqual(2, z.value());
    try app.check();
    try press(&s, window, .enter, "");
    try expectEqual(1, shared.calls);
}

fn destroyNothing(_: *flitz.Widget, _: ?*anyopaque) void {}

/// Two groups of tabs, one above the other, and what they told.
const TabPair = struct {
    s: Setup = undefined,
    window: *flitz.Window = undefined,
    a: *flitz.TabGroup = undefined,
    b: *flitz.TabGroup = undefined,
    told: [8]struct { *flitz.TabGroup, flitz.TabGroup.Reason } = undefined,
    n: usize = 0,
    destroys: ?*flitz.TabGroup = null,
    refused: ?*flitz.Widget = null,

    fn start(p: *TabPair, first: usize, second: usize) !void {
        try p.s.start();
        p.window = try .create(300, 260, "test");
        p.a = try manyTabs(p.window, first);
        p.b = try manyTabs(p.window, second);
        p.b.group.widget.resize(.init(0, 130, 300, 120));
        p.a.moving = true;
        p.b.receiving = .{ .context = p, .accepts = accepts };
        for ([_]*flitz.TabGroup{ p.a, p.b }) |t| t.group.widget.setCallback(callback, p);
        try p.window.show();
        try p.s.headless.post(p.window, .focus_in);
        try app.check();
    }
    fn end(p: *TabPair) void {
        p.window.destroy();
        flitz.deinit();
    }
    fn accepts(context: *anyopaque, to: *flitz.TabGroup, t: *flitz.TabGroup, card: *flitz.Widget) bool {
        const p: *TabPair = @ptrCast(@alignCast(context));
        std.debug.assert(to != t and t.indexOf(card) != null);
        return card != p.refused;
    }
    fn callback(w: *flitz.Widget, data: ?*anyopaque) void {
        const p: *TabPair = @ptrCast(@alignCast(data.?));
        const t = flitz.TabGroup.fromWidget(w).?;
        p.told[p.n] = .{ t, t.reason };
        p.n += 1;
        if (p.destroys) |other| {
            p.destroys = null;
            other.group.widget.destroy();
        }
    }
    /// In the window.
    fn middle(t: *flitz.TabGroup, card: *flitz.Widget) ![2]i32 {
        const r = try tabPlace(t, card);
        return .{ r.centerX(), t.group.widget.rect.y + r.centerY() };
    }
    fn expectShown(t: *flitz.TabGroup, card: ?*flitz.Widget) !void {
        try app.check();
        try expect(t.current() == card);
        for (t.group.children.items) |other| {
            try expectEqual(other == card, other.visible());
            try expect(other.parent == &t.group);
        }
    }
};

test "dragging tabs to another group" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |keeps_width| {
        var p: TabPair = .{};
        try p.start(4, 3);
        defer p.end();
        app.setRightToLeft(rtl);
        for ([_]*flitz.TabGroup{ p.a, p.b }) |t| {
            t.keeps_width = keeps_width;
            t.group.widget.relayout();
        }
        try app.check();
        var one: [4]*flitz.Widget = undefined;
        @memcpy(&one, p.a.group.children.items);
        var two: [3]*flitz.Widget = undefined;
        @memcpy(&two, p.b.group.children.items);
        // What is typed in it stays, and so does the focus.
        p.a.setCurrent(one[1]);
        try app.check();
        const field = one[1].asGroup().?.children.items[0];
        try expect(field.takeFocus());
        try typeText(&p.s, p.window, "ab");
        const start = try TabPair.middle(p.a, one[1]);
        // In front of the second tab, and behind it.
        for ([_]usize{ 1, 2 }, [_]i32{ -4, 4 }) |place, side| {
            const at = try TabPair.middle(p.b, two[1]);
            try holdTo(&p.s, p.window, start, .{ at[0] + if (rtl) -side else side, at[1] });
            try expectEqual(place, p.b.landing.?);
            // Meanwhile it is where it was.
            try testing.expectEqualSlices(*flitz.Widget, &one, p.a.group.children.items);
            try press(&p.s, p.window, .escape, "");
            try expect(p.b.landing == null and p.window.isShown());
            try mouse(&p.s, p.window, at[0], at[1], false);
            try testing.expectEqualSlices(*flitz.Widget, &one, p.a.group.children.items);
            try expectEqual(0, p.n);
        }
        // It may have been elsewhere in its own group before.
        const last = try TabPair.middle(p.a, one[3]);
        try holdTo(&p.s, p.window, start, last);
        try expect(1 < p.a.indexOf(one[1]).?);
        try moveTo(&p.s, p.window, 150, 200);
        try expectEqual(3, p.b.landing.?);
        try testing.expectEqualSlices(*flitz.Widget, &one, p.a.group.children.items);
        try press(&p.s, p.window, .escape, "");
        try mouse(&p.s, p.window, 150, 200, false);
        try expect(p.n == 0 and p.a.current() == one[1]);
        try app.check();
        // Back to its own group, or beside both, there is no line.
        const at = try TabPair.middle(p.b, two[1]);
        const front = [2]i32{ at[0] + if (rtl) @as(i32, 4) else -4, at[1] };
        try holdTo(&p.s, p.window, start, front);
        const with_line = try testing.allocator.dupe(u32, p.window.surface.pixels);
        defer testing.allocator.free(with_line);
        try moveTo(&p.s, p.window, front[0], 125);
        try expect(p.b.landing == null);
        try app.check();
        try expect(!std.mem.eql(u32, with_line, p.window.surface.pixels));
        try moveTo(&p.s, p.window, front[0], front[1]);
        try expectEqual(1, p.b.landing.?);
        try mouse(&p.s, p.window, front[0], front[1], false);
        try testing.expectEqualSlices(*flitz.Widget, &.{ one[0], one[2], one[3] }, p.a.group.children.items);
        try testing.expectEqualSlices(*flitz.Widget, &.{ two[0], one[1], two[1], two[2] }, p.b.group.children.items);
        try expect(field.isFocused() and p.b.landing == null and p.a.push == .nothing);
        try expectText("ab", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", field))).text());
        // First the one that gave it.
        try expectEqual(2, p.n);
        try expect(p.told[0][0] == p.a and p.told[0][1] == .gave and p.told[1][0] == p.b and p.told[1][1] == .received);
        try TabPair.expectShown(p.a, one[2]);
        try TabPair.expectShown(p.b, one[1]);
        // It has the size that a card has there.
        try expectEqual(two[0].rect, one[1].rect);
        // This one does not give any, nor does the other one take any.
        const back = try TabPair.middle(p.b, two[0]);
        try holdTo(&p.s, p.window, back, try TabPair.middle(p.a, one[0]));
        try expect(p.a.landing == null);
        try mouse(&p.s, p.window, 10, 60, false);
        try expectEqual(4, p.b.group.children.items.len);
        try app.check();
        p.n = 0;
        // Dropped on the card it goes to the end. What was in front before comes back, as only dragging has put this one in front.
        p.a.setCurrent(one[3]);
        try app.check();
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, one[0]), .{ 150, 200 });
        try expect(p.a.current() == one[0]);
        try expectEqual(4, p.b.landing.?);
        try mouse(&p.s, p.window, 150, 200, false);
        try expect(p.b.group.children.items[4] == one[0]);
        try TabPair.expectShown(p.a, one[3]);
        try TabPair.expectShown(p.b, one[0]);
        // One that is refused moves in its own group.
        p.refused = one[2];
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, one[2]), .{ if (rtl) 1 else 298, 200 });
        try expect(p.b.landing == null);
        try testing.expectEqualSlices(*flitz.Widget, &.{ one[3], one[2] }, p.a.group.children.items);
        try mouse(&p.s, p.window, if (rtl) 1 else 298, 200, false);
        try expectEqual(.moved, p.told[p.n - 1][1]);
        p.refused = null;
        p.n = 0;
        // All of them, and back into the empty one.
        for ([_]*flitz.Widget{ one[2], one[3] }) |card| {
            try holdTo(&p.s, p.window, try TabPair.middle(p.a, card), .{ 150, 200 });
            try mouse(&p.s, p.window, 150, 200, false);
            try app.check();
        }
        try expectEqual(0, p.a.group.children.items.len);
        try TabPair.expectShown(p.a, null);
        p.b.moving = true;
        p.a.receiving = .{};
        const shown = p.b.current().?;
        try expect(shown == one[3]);
        try holdTo(&p.s, p.window, try TabPair.middle(p.b, shown), .{ 150, 60 });
        try expectEqual(0, p.a.landing.?);
        try mouse(&p.s, p.window, 150, 60, false);
        try TabPair.expectShown(p.a, one[3]);
        try expectEqual(6, p.b.group.children.items.len);
    };
}

test "tabs for another group when something goes away" {
    // The first callback destroys one of the groups.
    for (0..2) |which| {
        var p: TabPair = .{};
        try p.start(3, 2);
        defer p.end();
        p.destroys = if (which == 0) p.a else p.b;
        const at = try TabPair.middle(p.b, p.b.group.children.items[0]);
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[1]), at);
        try mouse(&p.s, p.window, at[0], at[1], false);
        try expectEqual(@as(usize, if (which == 0) 2 else 1), p.n);
        try app.check();
        try expectEqual(1, p.window.group.children.items.len);
    }
    // While it is dragged: the other group, this one, the card, and others of either group.
    for (0..5) |what| {
        var p: TabPair = .{};
        try p.start(3, 2);
        defer p.end();
        const card = p.a.group.children.items[1];
        const at = [2]i32{ 150, 200 };
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, card), at);
        try expectEqual(2, p.b.landing.?);
        switch (what) {
            0 => p.b.group.widget.destroy(),
            1 => p.a.group.widget.destroy(),
            2 => card.destroy(),
            3 => while (0 < p.b.group.children.items.len) p.b.group.children.items[0].destroy(),
            else => p.a.group.children.items[0].destroy(),
        }
        try app.check();
        if (what == 1) try expect(p.b.landing == null);
        try mouse(&p.s, p.window, at[0], at[1], false);
        try app.check();
        try expectEqual(([_]usize{ 1, 0, 0, 2, 2 })[what], p.n);
        // It has stayed, but is in front now.
        if (what == 0) try expect(p.told[0][1] == .chosen and p.a.current() == card and p.a.indexOf(card) == 1);
        if (what != 0) try expect(p.b.landing == null);
        if (what == 3) try testing.expectEqualSlices(*flitz.Widget, &.{card}, p.b.group.children.items);
        if (what == 4) try expect(p.b.group.children.items[2] == card);
    }
    // Hiding the other one ends it.
    var p: TabPair = .{};
    try p.start(3, 2);
    defer p.end();
    try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[1]), .{ 150, 200 });
    p.b.group.widget.hide();
    try expect(p.b.landing == null);
    try mouse(&p.s, p.window, 150, 200, false);
    try expectEqual(3, p.a.group.children.items.len);
}

test "tabs for another group near its end, and with the keyboard" {
    var p: TabPair = .{};
    try p.start(3, 14);
    defer p.end();
    p.b.keeps_width = true;
    p.b.group.widget.relayout();
    p.b.setCurrent(p.b.group.children.items[0]);
    try app.check();
    var it = try p.b.tabs();
    try expect(it.scrolls and p.b.offset == 0);
    const x = it.view().right() - 6;
    try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[0]), .{ x, 140 });
    const until = app.now() + 20 * std.time.ns_per_s;
    while (p.a.group.widget.hasTimeout() and app.now() < until) try app.wait(0.02);
    it = try p.b.tabs();
    try expectEqual(it.total - it.room, it.offset);
    const card = p.a.group.children.items[0];
    try mouse(&p.s, p.window, x, 140, false);
    try app.check();
    try expect(p.b.current() == card and 13 <= p.b.indexOf(card).?);

    // To the next one and round, with the tabs having the focus.
    p.n = 0;
    p.b.moving = true;
    p.a.receiving = .{};
    const c: *flitz.TabGroup = try .create(&p.window.group, .init(0, 250, 300, 10));
    c.receiving = .{};
    c.moving = true;
    try app.check();
    const one = p.a.current().?;
    app.setFocus(&p.a.group.widget);
    for ([_]*flitz.TabGroup{ p.b, c, p.a }) |to| {
        try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
        try expect(to.current() == one and to.group.widget.isFocused());
        try app.check();
    }
    try hold(&p.s, p.window, .left, .{ .alt = true, .shift = true });
    try expect(c.current() == one and c.group.children.items.len == 1);
    // Nowhere to go.
    p.a.receiving = null;
    p.b.receiving = null;
    try hold(&p.s, p.window, .left, .{ .alt = true, .shift = true });
    try expect(c.current() == one);
}

test "dragging tabs to another window" {
    var p: TabPair = .{};
    try p.start(3, 1);
    defer p.end();
    const window, const left = try windowBeside(&p.s, p.window, 300, 120);
    defer window.destroy();
    const c = try manyTabs(window, 2);
    c.receiving = .{ .context = &p, .accepts = TabPair.accepts };
    c.group.widget.setCallback(TabPair.callback, &p);
    // The first one that could have the focus is another one.
    const before: *flitz.Input = try .create(&window.group, .init(290, 110, 10, 10), "");
    try window.group.insert(&before.widget, 0);
    try app.check();
    const card = p.a.group.children.items[1];
    const other = p.a.group.children.items[2];
    p.a.setCurrent(card);
    try app.check();
    const field = card.asGroup().?.children.items[0];
    try expect(field.takeFocus());
    try typeText(&p.s, p.window, "ab");
    const start = try TabPair.middle(p.a, card);
    const first = try TabPair.middle(c, c.group.children.items[0]);
    const at = [2]i32{ left + first[0] + 4, first[1] };

    // Between the windows there is nothing, and where another one is over it neither.
    try holdTo(&p.s, p.window, start, at);
    try expectEqual(1, c.landing.?);
    try moveTo(&p.s, p.window, left - 10, at[1]);
    try expect(c.landing == null);
    const cover: *flitz.Window = try .create(50, 50, "cover");
    defer cover.destroy();
    try cover.show();
    try p.s.headless.post(cover, .{ .rect = .init(left, 0, 300, 120) });
    try moveTo(&p.s, p.window, at[0], at[1]);
    try expect(c.landing == null);
    cover.hide();
    try moveTo(&p.s, p.window, at[0], at[1]);
    try expectEqual(1, c.landing.?);
    // Nor if the system does not tell where windows are. In its own window it goes on.
    p.s.headless.hides_places = true;
    try moveTo(&p.s, p.window, at[0], at[1] + 1);
    try expect(c.landing == null);
    try moveTo(&p.s, p.window, 150, 200);
    try expectEqual(1, p.b.landing.?);
    p.s.headless.hides_places = false;
    // A dialog keeps the user from the other window.
    app.setModal(p.window.widget());
    try moveTo(&p.s, p.window, at[0], at[1]);
    try expect(c.landing == null and p.b.landing == null);
    app.setModal(null);
    try expectEqual(0, p.n);

    try moveTo(&p.s, p.window, at[0], at[1]);
    p.s.headless.raised = null;
    try mouse(&p.s, p.window, at[0], at[1], false);
    try expect(c.indexOf(card) == 1 and c.landing == null);
    try TabPair.expectShown(c, card);
    try TabPair.expectShown(p.a, other);
    try expect(p.a.indexOf(other) == 1);
    try expect(p.n == 2 and p.told[0][0] == p.a and p.told[0][1] == .gave and p.told[1][0] == c and p.told[1][1] == .received);
    // The keys go to where they went before until the system changes that.
    try expectEqual(window.handle.?, p.s.headless.raised.?);
    try expect(p.window.widget().containsOptional(app.focus()));
    try p.s.headless.post(p.window, .focus_out);
    try p.s.headless.post(window, .focus_in);
    try app.check();
    try expect(field.isFocused());
    try expectText("ab", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", field))).text());

    // With the keyboard those in the same window come first.
    p.n = 0;
    p.b.moving = true;
    try p.s.headless.post(window, .focus_out);
    try p.s.headless.post(p.window, .focus_in);
    try app.check();
    p.a.setCurrent(other);
    app.setFocus(&p.a.group.widget);
    try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
    try expect(p.b.current() == other and p.b.group.widget.isFocused());
    try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
    try expect(c.current() == other);

    // The callback closes the window from which it came.
    c.moving = true;
    p.a.receiving = .{};
    try app.check();
    const last = try TabPair.middle(c, other);
    try holdTo(&p.s, window, last, .{ 150 - left, 60 });
    try expect(p.a.landing != null);
    window.hide();
    try expect(p.a.landing == null);
}

/// Opens windows for tabs that leave.
const Opener = struct {
    p: *TabPair,
    window: ?*flitz.Window = null,
    tabs: ?*flitz.TabGroup = null,
    refuses: bool = false,
    calls: usize = 0,
    does: enum { opens, nothing, shows, destroys_group, destroys_card, fails } = .opens,

    fn accepts(context: *anyopaque, _: *flitz.TabGroup, _: *flitz.Widget) bool {
        return !@as(*Opener, @ptrCast(@alignCast(context))).refuses;
    }
    fn open(context: *anyopaque, t: *flitz.TabGroup, card: *flitz.Widget) app.Error!?*flitz.TabGroup {
        const o: *Opener = @ptrCast(@alignCast(context));
        o.calls += 1;
        std.debug.assert(t.indexOf(card) != null);
        if (o.does == .nothing) return null;
        if (o.does == .fails) return error.OutOfMemory;
        const window: *flitz.Window = try .create(0, 0, "own");
        o.window = window;
        const above: *flitz.Button = try .create(&window.group, .{}, "Above");
        const tabs: *flitz.TabGroup = try .create(&window.group, .{});
        tabs.group.widget.setCallback(TabPair.callback, o.p);
        try window.group.setLayout(layout.column(&.{ fixed(above), grow(tabs) }), .{});
        o.tabs = tabs;
        if (o.does == .shows) try window.show();
        if (o.does == .destroys_group) t.group.widget.destroy();
        if (o.does == .destroys_card) card.destroy();
        return tabs;
    }
    fn end(o: *Opener) void {
        if (o.window) |w| w.destroy();
        o.window = null;
        o.tabs = null;
    }
    /// Where the mouse is in the tab, and how far it is below the top of it, if it is at this place of the screen.
    fn grabbed(o: *Opener, x: i32, y: i32) ![2]i32 {
        const t = o.tabs.?;
        const r = (try tabPlace(t, t.group.children.items[0])).moved(o.window.?.widget().rect.x + t.group.widget.rect.x, o.window.?.widget().rect.y + t.group.widget.rect.y);
        return .{ if (app.right_to_left) r.right() - 1 - x else x - r.x, y - r.y };
    }
};

test "a tab that is dropped outside gets a window of its own" {
    for ([_]bool{ false, true }) |rtl| {
        var p: TabPair = .{};
        try p.start(3, 2);
        defer p.end();
        app.setRightToLeft(rtl);
        try p.s.headless.post(p.window, .{ .rect = .init(200, 300, 300, 260) });
        var o: Opener = .{ .p = &p };
        defer o.end();
        p.a.leaving = .{ .context = &o, .open = Opener.open, .accepts = Opener.accepts };
        p.a.group.widget.cursor = .hand;
        const all = p.a.group.children.items;
        const card = all[1];
        const other = all[2];
        p.a.setCurrent(card);
        try app.check();
        const field = card.asGroup().?.children.items[0];
        try expect(field.takeFocus());
        try typeText(&p.s, p.window, "ab");
        const start = try TabPair.middle(p.a, card);
        // Where in the tab it was taken, from the side where one begins to read.
        const place = try tabPlace(p.a, card);
        const along = if (rtl) place.right() - 1 - start[0] else start[0] - place.x;

        // Not in the window, nor right beside it.
        for ([_][2]i32{ .{ 150, 125 }, .{ 150, -20 }, .{ 320, 100 } }) |at| {
            try holdTo(&p.s, p.window, start, at);
            try expect(!p.a.is_out and p.s.headless.cursor.eql(.hand));
            try press(&p.s, p.window, .escape, "");
            try mouse(&p.s, p.window, at[0], at[1], false);
        }
        // Farther away the pointer tells it, and the tab is where it was.
        const far = [2]i32{ 500, 40 };
        try holdTo(&p.s, p.window, start, .{ if (rtl) 1 else 290, start[1] });
        try expect(p.a.indexOf(card) != 1);
        try moveTo(&p.s, p.window, far[0], far[1]);
        try expect(p.a.is_out and p.s.headless.cursor.eql(.move) and p.a.indexOf(card) == 1);
        try moveTo(&p.s, p.window, 150, 200);
        try expect(!p.a.is_out and p.b.landing != null and p.s.headless.cursor.eql(.hand));
        try moveTo(&p.s, p.window, far[0], far[1]);
        try press(&p.s, p.window, .escape, "");
        try expect(!p.a.is_out and p.s.headless.cursor.eql(.hand));
        try mouse(&p.s, p.window, far[0], far[1], false);
        try expectEqual(0, o.calls);
        // The program can refuse it before and afterwards, and nothing leaves while there is a dialog.
        o.refuses = true;
        try holdTo(&p.s, p.window, start, far);
        try expect(!p.a.is_out);
        try press(&p.s, p.window, .escape, "");
        try mouse(&p.s, p.window, far[0], far[1], false);
        o.refuses = false;
        o.does = .nothing;
        p.n = 0;
        try holdTo(&p.s, p.window, start, far);
        try mouse(&p.s, p.window, far[0], far[1], false);
        try expect(o.calls == 1 and p.n == 0 and p.a.indexOf(card) == 1);
        o.does = .opens;
        try holdTo(&p.s, p.window, start, far);
        app.setModal(p.window.widget());
        try moveTo(&p.s, p.window, far[0] + 1, far[1]);
        try expect(!p.a.is_out);
        app.setModal(null);

        try moveTo(&p.s, p.window, far[0], far[1]);
        try mouse(&p.s, p.window, far[0], far[1], false);
        const window = o.window.?;
        try expect(window.isShown() and o.calls == 2);
        try TabPair.expectShown(o.tabs.?, card);
        try TabPair.expectShown(p.a, other);
        try expect(p.n == 2 and p.told[0][0] == p.a and p.told[0][1] == .gave and p.told[1][0] == o.tabs.? and p.told[1][1] == .received);
        // The mouse is where it was in the tab.
        const got = try o.grabbed(200 + far[0], 300 + far[1]);
        try expectEqual(along, got[0]);
        try expect(0 < got[1] and got[1] < place.h);
        try expect(p.a.group.widget.cursor.?.eql(.hand));
        try p.s.headless.post(p.window, .focus_out);
        try p.s.headless.post(window, .focus_in);
        try app.check();
        try expect(field.isFocused());
        try expectText("ab", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", field))).text());
    }
}

test "a new window for a tab stays on the monitor" {
    var p: TabPair = .{};
    try p.start(3, 2);
    defer p.end();
    try p.s.headless.post(p.window, .{ .rect = .init(200, 300, 300, 260) });
    var o: Opener = .{ .p = &p };
    p.a.leaving = .{ .context = &o, .open = Opener.open };
    for ([_][2]i32{ .{ 1915, 1075 }, .{ 2, 2 } }, 0..) |at, i| {
        p.n = 0;
        const card = p.a.group.children.items[0];
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, card), .{ at[0] - 200, at[1] - 300 });
        try mouse(&p.s, p.window, at[0] - 200, at[1] - 300, false);
        const r = o.window.?.widget().rect;
        if (i == 0) try expect(r.right() == 1920 and r.bottom() == 1080) else try expect(r.x == 0 and 0 < r.y);
        o.end();
    }
}

test "a window for a tab by other ways" {
    var p: TabPair = .{};
    try p.start(4, 2);
    defer p.end();
    try p.s.headless.post(p.window, .{ .rect = .init(200, 300, 300, 260) });
    var o: Opener = .{ .p = &p };
    defer o.end();
    p.a.leaving = .{ .context = &o, .open = Opener.open, .accepts = Opener.accepts };
    const far = [2]i32{ 500, 40 };
    // With the keyboard, near the old window.
    var card = p.a.group.children.items[1];
    p.a.setCurrent(card);
    app.setFocus(&p.a.group.widget);
    o.refuses = true;
    try hold(&p.s, p.window, .up, .{ .alt = true, .shift = true });
    o.refuses = false;
    try hold(&p.s, p.window, .up, .{ .alt = true });
    try expectEqual(0, o.calls);
    try hold(&p.s, p.window, .up, .{ .alt = true, .shift = true });
    try TabPair.expectShown(o.tabs.?, card);
    const r = o.window.?.widget().rect;
    try expect(200 < r.x and r.x < 300 and 300 < r.y and r.y < 400);
    try expect(p.a.group.children.items.len == 3);

    // If the system does not tell where windows are, it is only known while there is no other one.
    p.s.headless.hides_places = true;
    card = p.a.group.children.items[0];
    const start = try TabPair.middle(p.a, card);
    try holdTo(&p.s, p.window, start, far);
    try expect(!p.a.is_out);
    o.end();
    try moveTo(&p.s, p.window, far[0] + 1, far[1]);
    try expect(p.a.is_out);
    p.s.headless.hides_places = false;
    // One that is open already stays where the program has put it.
    o.does = .shows;
    try mouse(&p.s, p.window, far[0], far[1], false);
    try TabPair.expectShown(o.tabs.?, card);
    try expect(!o.window.?.placed);
    o.end();
    // If it fails nothing has changed.
    card = p.a.group.children.items[0];
    o.does = .fails;
    p.n = 0;
    try holdTo(&p.s, p.window, start, far);
    try p.s.headless.post(p.window, .{ .button = .{ .at = .{ .x = far[0], .y = far[1] }, .button = .left, .down = false, .time_ms = 0 } });
    try testing.expectError(error.OutOfMemory, app.check());
    try expect(p.n == 0 and p.a.indexOf(card) == 0 and !p.a.is_out);
    // The card or its group goes away meanwhile.
    for ([_]@FieldType(Opener, "does"){ .destroys_card, .destroys_group }) |does| {
        o.does = does;
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[0]), far);
        try mouse(&p.s, p.window, far[0], far[1], false);
        try app.check();
        try expectEqual(0, o.tabs.?.group.children.items.len);
        o.end();
    }
    try expectEqual(1, p.window.group.children.items.len);
}

test "a key gives a tab away while it is dragged" {
    for ([_]bool{ true, false }) |moves| {
        var p: TabPair = .{};
        try p.start(4, 3);
        defer p.end();
        const card = p.a.group.children.items[1];
        p.a.setCurrent(card);
        app.setFocus(&p.a.group.widget);
        try app.check();
        const at = try TabPair.middle(p.a, card);
        try holdTo(&p.s, p.window, at, .{ at[0] + 12, at[1] });
        try expect(p.a.push == .move and p.a.group.widget.isFocused());
        try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
        if (moves) try moveTo(&p.s, p.window, at[0] + 30, at[1]);
        try mouse(&p.s, p.window, at[0] + 12, at[1], false);
        try expect(p.b.indexOf(card) != null);
    }
}
