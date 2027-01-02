// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Windows from right to left.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const firstInk = helpers.firstInk;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const MenuTest = shared.MenuTest;
const closeAll = shared.closeAll;
const checkEveryWidget = shared.checkEveryWidget;
const currentLabel = shared.currentLabel;
const plainTile = shared.plainTile;
const dragTo = shared.dragTo;
const Fixture = shared.Fixture;
const chooserWindow = shared.chooserWindow;
const clickRow = shared.clickRow;
const Orders = shared.Orders;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const expectText = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;
const Seen = struct { widget: *flitz.Widget, rect: flitz.Rectangle };

test "labels and pages from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 300, "test");
    defer window.destroy();
    const v: *flitz.HelpView = try .create(&window.group, .init(0, 0, 400, 300), "");
    try v.setText("<p>\u{5d0}\u{5d1} \u{5d2} ab cd<ul><li>\u{5d3}</ul><p dir=ltr>\u{5d0} x<p align=left>\u{5d0}<p dir=rtl>ab");
    try window.show();
    try app.check();
    const all = v.pieces.items;
    const line = all[v.lines.items[0].first..v.lines.items[0].last];
    // The first word is at the right edge, and those in English go from left to right.
    const edge = line[0].x + line[0].w;
    try expect(line[2].x < line[0].x and line[6].x < line[2].x and line[4].x < line[6].x);
    try expect(380 - 2 * 3 - 20 < edge);
    // The bullet is right of its text.
    const item = all[v.lines.items[1].first..v.lines.items[1].last];
    try expect(item[1].x + item[1].w < item[0].x);
    try expect(all[v.lines.items[2].first].x == 0);
    try expect(all[v.lines.items[3].first].x == 0);
    try expect(300 < all[v.lines.items[4].first].x);

    // As wide as in any other order, and commands do not disturb it.
    const flags: flitz.Flags = .{ .align_wrap = true };
    const a = try flitz.label.measureWith(.helvetica, 14, "\u{5d0}\u{5d1} ab @b;\u{5d2}@n; &cd", 1000, flags);
    const b = try flitz.label.measureWith(.helvetica, 14, "cd @b;\u{5d2}@n; ab \u{5d0}\u{5d1}", 1000, flags);
    try expect(@abs(a.w - b.w) <= 1 and a.h == b.h);
}

/// All that can be seen in it, except where the children stay on their places.
fn seeAll(list: *std.ArrayList(Seen), g: *flitz.Group) !void {
    for (g.children.items) |w| {
        if (!w.visible()) continue;
        try list.append(testing.allocator, .{ .widget = w, .rect = w.rect });
        if (w.asGroup()) |inside| try seeAll(list, inside);
    }
}

/// The last column with something dark, as firstInk() finds the first one.
fn lastInk(window: *flitz.Window, from: u32, to: u32, top: u32, bottom: u32) ?u32 {
    var x = to;
    while (from < x) {
        x -= 1;
        if (firstInk(window, x, x + 1, top, bottom) != null) return x;
    }
    return null;
}

fn expectNear(wanted: i32, found: i32, reach: i32) !void {
    if (@abs(wanted - found) <= reach) return;
    std.debug.print("{d} is not near {d}\n", .{ found, wanted });
    return error.TestUnexpectedResult;
}

test "from right to left every widget fits, and is the mirror of what it was" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    try helpers.checkMirrored(checkEveryWidget);

    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const button: *flitz.Button = try .create(g, .{}, "One");
    const check: *flitz.Button = try .createCheck(g, .{}, "Two");
    const name: *flitz.Input = try .create(g, .{}, "A name:");
    const number: *flitz.ValueInput = try .create(g, .{}, "No:");
    const combo: *flitz.ComboBox = try .create(g, .{}, "");
    const both: *flitz.ValueSlider = try .create(.horizontal, g, .{}, "Both:");
    const packed_group: *flitz.PackedGroup = try .create(g, .{});
    try packed_group.pack(.left, try flitz.Button.create(&packed_group.group, .{}, "Left"));
    try packed_group.pack(.right, try flitz.Button.create(&packed_group.group, .{}, "To the right"));
    try packed_group.fill(try flitz.Button.create(&packed_group.group, .{}, ""));
    const tabs: *flitz.TabGroup = try .create(g, .{});
    const card: *flitz.Group = try .create(&tabs.group, .{}, "Card");
    try card.setLayout(flitz.layout.row(&.{ fixed(try flitz.Button.create(card, .{}, "In")), grow(flitz.layout.space), fixed(try flitz.Button.create(card, .{}, "it")) }), .{});
    const bar: *flitz.BarGroup = try .create(g, .{}, "Bar");
    try bar.group.setLayout(flitz.layout.row(&.{ fixed(try flitz.Button.create(&bar.group, .{}, "Here")), grow(flitz.layout.space) }), .{});
    try g.setLayout(flitz.layout.column(&.{
        fixed(flitz.layout.row(&.{ fixed(button), grow(check), fixed(flitz.layout.gap(30, 0)) })),
        fixed(name),
        fixed(number),
        fixed(combo),
        fixed(both),
        fixed(packed_group),
        fixed(tabs),
        fixed(bar),
    }), .{});
    try window.show();
    try app.check();
    var seen: std.ArrayList(Seen) = .empty;
    defer seen.deinit(gpa);
    try seeAll(&seen, g);
    try expect(15 < seen.items.len);
    const size = window.widget().rect;
    app.setRightToLeft(true);
    try app.check();
    try expect(size.eql(window.widget().rect));
    var moved: usize = 0;
    for (seen.items) |v| {
        const inside: flitz.Rectangle = .sized(v.widget.parent.?.widget.rect.w, 0);
        try expect(v.rect.mirroredIn(inside).eql(v.widget.rect));
        moved += @intFromBool(!v.rect.eql(v.widget.rect));
    }
    try expect(10 < moved);
    // The label is in front of the field, and both labels end at the same place.
    const at = name.widget.rect;
    const label = firstInk(window, @intCast(at.right() + 1), @intCast(size.w), @intCast(at.y), @intCast(at.bottom())).?;
    try expectNear(at.right() + 4, @intCast(label), 3);
    try expectEqual(at.right(), number.group.widget.rect.right());
    // The box of a check button, too.
    const c = check.widget.rect;
    const lit = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(lit);
    _ = check.widget.setState(true);
    try app.check();
    var first: ?i32 = null;
    for (lit, window.surface.pixels, 0..) |a, b, i| if (a != b) {
        const x: i32 = @intCast(i % @as(usize, @intCast(window.surface.width)));
        first = @min(first orelse x, x);
    };
    try expect(c.right() - 25 < first.? and first.? < c.right());
}

test "keys from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    var all: [3]*flitz.Button = undefined;
    for (&all) |*b| b.* = try .create(g, .{}, "Button");
    const tabs: *flitz.TabGroup = try .create(g, .{});
    for ([_][]const u8{ "One", "Two", "Three" }) |label| _ = try flitz.Group.create(&tabs.group, .{}, label);
    try g.setLayout(flitz.layout.column(&.{ fixed(flitz.layout.row(&.{ fixed(all[0]), fixed(all[1]), fixed(all[2]) })), fixed(tabs) }), .{});
    app.setRightToLeft(true);
    try window.show();
    try s.headless.post(window, .focus_in);
    _ = all[0].widget.takeFocus();
    try app.check();
    try expect(all[1].widget.rect.x < all[0].widget.rect.x);
    try press(&s, window, .left, "");
    try expect(all[1].widget.isFocused());
    try press(&s, window, .right, "");
    try expect(all[0].widget.isFocused());
    // This one is not a direction on the screen.
    try press(&s, window, .tab, "");
    try expect(all[1].widget.isFocused());
    try expect(tabs.group.widget.takeFocus());
    try app.check();
    try press(&s, window, .left, "");
    try expectEqual(1, tabs.value());
    try press(&s, window, .right, "");
    try expectEqual(0, tabs.value());
    // The first tab is at the right.
    const r = tabs.group.widget.rect;
    try s.headless.click(window, r.right() - 25, r.y + 10);
    try app.check();
    try expectEqual(0, tabs.value());
    try s.headless.click(window, r.right() - 75, r.y + 10);
    try app.check();
    try expectEqual(1, tabs.value());
}

/// If not all of it has the same color.
fn hasMark(window: *flitz.Window, left: u32, right: u32, top: u32, bottom: u32) bool {
    const plain = window.surface.at(@intCast(left), @intCast(top));
    for (left..right) |x| for (top..bottom) |y| if (window.surface.at(@intCast(x), @intCast(y)) != plain) return true;
    return false;
}

var turned_menu: struct { m: *MenuTest, tries: u32 = 0, panels: [3]flitz.Rectangle = @splat(.{}), arrows: [2]bool = @splat(false), points_left: bool = false } = undefined;
fn lookAtPanels(_: ?*anyopaque) void {
    const all = app.windows.items;
    // Until all of them have been drawn.
    if (all.len < 3 or all[0].surface.pixels.len == 0 or all[1].surface.pixels.len == 0) {
        turned_menu.tries += 1;
        if (turned_menu.tries < 100) return app.addTimeout(0.001, .{ .function = lookAtPanels }) catch unreachable;
        return turned_menu.m.key(.escape, .{}) catch unreachable;
    }
    for (all[0..3], &turned_menu.panels) |w, *to| to.* = w.widget().rect;
    // In "Edit" only the last of three rows has an arrow, at the left.
    const panel = all[1];
    const third: u32 = @intCast(@divTrunc(panel.widget().rect.h, 3));
    turned_menu.arrows = .{ hasMark(panel, 4, 16, 4, third - 2), hasMark(panel, 4, 16, 2 * third + 4, 3 * third - 4) };
    // It is higher at the end than at the point.
    const plain = panel.surface.at(4, @intCast(2 * third + 4));
    var heights: [2]usize = @splat(0);
    for (4..18) |x| {
        var n: usize = 0;
        for (2 * third + 4..3 * third - 4) |y| n += @intFromBool(panel.surface.at(@intCast(x), @intCast(y)) != plain);
        if (n == 0) continue;
        if (heights[0] == 0) heights[0] = n;
        heights[1] = n;
    }
    turned_menu.points_left = heights[0] < heights[1];
    turned_menu.m.key(.enter, .{}) catch unreachable;
}

test "menus from right to left" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try m.post(.{ .rect = .init(1000, 500, 300, 200) });
    try app.check();
    const file = m.menu.barItem(0);
    const edit = m.menu.barItem(1);
    app.setRightToLeft(true);
    try app.check();
    const all: flitz.Rectangle = .sized(150, 24);
    try expect(m.menu.barItem(0).eql(file.mirroredIn(all)));
    try expect(m.menu.barItem(1).eql(edit.mirroredIn(all)));
    try expectEqual(1, m.menu.barItemAt(149 - edit.x - 5, 10));

    // To "Edit", down to "More", and to the left into it.
    turned_menu = .{ .m = &m };
    try app.addTimeout(0, .{ .function = lookAtPanels });
    try m.s.headless.click(m.window, 150 - file.x - 5, 10);
    try m.key(.left, .{});
    for (0..3) |_| try m.key(.down, .{});
    try m.key(.left, .{});
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(m.deep, m.menu.current().?);
    const deep, const panel, _ = turned_menu.panels;
    try expectEqual(1000 + 150 - edit.x, panel.right());
    try expectEqual(panel.x, deep.right());
    try expectEqual([2]bool{ false, true }, turned_menu.arrows);
    try expect(turned_menu.points_left);

    // Back out of it with the other arrow, and then to the bar.
    try m.s.headless.click(m.window, 150 - edit.x - 5, 10);
    for (0..3) |_| try m.key(.down, .{});
    try m.key(.left, .{});
    try m.key(.right, .{});
    try m.key(.up, .{});
    try m.key(.enter, .{});
    try app.check();
    try expect(m.wrap.flags.state);

    // There is no room at the left.
    try m.post(.{ .rect = .init(0, 500, 300, 200) });
    turned_menu = .{ .m = &m };
    try app.addTimeout(0, .{ .function = lookAtPanels });
    try m.s.headless.click(m.window, 150 - edit.x - 5, 10);
    for (0..3) |_| try m.key(.down, .{});
    try m.key(.left, .{});
    try app.check();
    try expectEqual(turned_menu.panels[1].right(), turned_menu.panels[0].x);
}

test "a context menu from right to left" {
    var m: MenuTest = undefined;
    try m.start(.context);
    defer m.end();
    app.setRightToLeft(true);
    m.open.callback.function = closeAll;
    const at: flitz.platform.Incoming.Pointer = .{ .x = 100, .y = 100 };
    for ([_]bool{ true, false }) |down| try m.post(.{ .button = .{ .at = at, .button = .right, .down = down, .time_ms = 0 } });
    for ([_]flitz.event.Key{ .down, .left, .enter }) |k| try m.key(k, .{});
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(0, m.window.group.children.items.len);
}

test "tiles from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const t: *flitz.TiledGroup = try .create(&window.group, .{});
    var tiles: [3]*flitz.Widget = undefined;
    for (&tiles, [_]i32{ 100, 60, 40 }) |*w, wide| {
        w.* = try plainTile(t, .{});
        w.*.wanted = .{ .w = wide, .h = 60 };
    }
    try t.setTiles(flitz.layout.row(&.{ fixed(tiles[0]), fixed(tiles[1]), grow(tiles[2]) }));
    try window.group.setLayout(flitz.layout.column(&.{grow(t)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // 100 | 60 | 40 becomes 80 | 90 | 30.
    try dragTo(&s, window, 100, 30, 80, 30);
    try dragTo(&s, window, 160, 30, 170, 30);
    try expect(tiles[1].rect.eql(.init(80, 0, 90, 60)));
    app.setRightToLeft(true);
    try app.check();
    try expect(tiles[0].rect.eql(.init(120, 0, 80, 60)));
    try expect(tiles[1].rect.eql(.init(30, 0, 90, 60)));
    try expect(tiles[2].rect.eql(.init(0, 0, 30, 60)));
    // The edge goes with the mouse.
    try dragTo(&s, window, 120, 30, 140, 30);
    try expect(tiles[0].rect.eql(.init(140, 0, 60, 60)));
    try expect(tiles[1].rect.eql(.init(30, 0, 110, 60)));
    app.setRightToLeft(false);
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 60)));
    try expect(tiles[1].rect.eql(.init(60, 0, 110, 60)));
    try expect(tiles[2].rect.eql(.init(170, 0, 30, 60)));
}

test "the buttons of a number from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(200, 40, "test");
    defer window.destroy();
    const n: *flitz.ValueInput = try .create(&window.group, .init(0, 0, 100, 30), "");
    try window.show();
    try app.check();
    const start = n.value();
    try s.headless.click(window, 5, 5);
    try app.check();
    try expect(start < n.value());
    try s.headless.click(window, 5, 25);
    try app.check();
    try expectEqual(start, n.value());
    try expect(window.surface.at(5, 5) != window.surface.at(50, 5));
}

/// How many pixels are not the mirror image, where only it matters if there is something.
fn unlikeMirror(before: []const u32, window: *flitz.Window, r: flitz.Rectangle, background: u32) usize {
    const wide: i32 = @intCast(window.surface.width);
    var n: usize = 0;
    var y = r.y;
    while (y < r.bottom()) : (y += 1) {
        var x = r.x;
        while (x < r.right()) : (x += 1) {
            const old = before[@intCast(y * wide + r.x + r.right() - 1 - x)];
            n += @intFromBool((old == background) != (window.surface.at(@intCast(x), @intCast(y)) == background));
        }
    }
    return n;
}

test "what is only drawn is mirrored, too" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const window: *flitz.Window = try .create(300, 330, "test");
    defer window.destroy();
    // Lines and boxes of a tree, without any text.
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 124), "");
    b.row_height = 20;
    for ([_][]const u8{ "a/b/c", "a/d", "e/f" }) |path| _ = try b.add(path);
    _ = try b.setOpen(.init(&.{0}), true);
    _ = try b.setOpen(.init(&.{ 0, 0 }), true);
    try unlabel(b.items);
    const tabs: *flitz.TabGroup = try .create(&window.group, .init(0, 130, 300, 60));
    for (0..3) |_| _ = try flitz.Group.create(&tabs.group, .{}, "");
    const bar: *flitz.BarGroup = try .create(&window.group, .init(0, 200, 300, 40), "");
    const t: *flitz.Table = try .create(&window.group, .init(0, 250, 300, 80), "");
    try t.setColumns(&.{ .{ .label = " ", .width = 100, .sort = .text }, .{ .label = " ", .width = 60 } });
    t.setSorted(.{ .column = 0 });
    try window.show();
    try app.check();
    const before = try gpa.dupe(u32, window.surface.pixels);
    defer gpa.free(before);
    const view = b.area.view;
    const heads = t.heads.strip.moved(0, 250);
    app.setRightToLeft(true);
    try app.check();
    try expect(view.eql(b.area.view));
    try expectEqual(0, unlikeMirror(before, window, view, 0xffffff));
    const gray = flitz.Color.gray75.pixel();
    // The edges of a box are light at one side and dark at the other, and only one of the lines
    // that cross is on top.
    try expect(unlikeMirror(before, window, .init(0, 130, 300, 60), gray) < 10);
    try expect(unlikeMirror(before, window, bar.group.widget.rect, gray) < 25);
    try expect(0 < heads.h);
    try expect(unlikeMirror(before, window, heads, gray) <= @as(usize, @intCast(4 * heads.h)));
}

test "the arrows of a help window from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const d: *flitz.HelpDialog = try .create();
    defer d.destroy();
    try d.setText("text");
    try d.show();
    try app.check();
    const looks = struct {
        /// Without the box, whose edges differ in color.
        fn of(dialog: *flitz.HelpDialog, b: *flitz.Button) ![]u32 {
            const r = b.widget.rect;
            var list: std.ArrayList(u32) = .empty;
            errdefer list.deinit(testing.allocator);
            var y = r.y + 4;
            while (y < r.bottom() - 4) : (y += 1) {
                var x = r.x + 4;
                while (x < r.right() - 4) : (x += 1) try list.append(testing.allocator, dialog.window.surface.at(@intCast(x), @intCast(y)));
            }
            return list.toOwnedSlice(testing.allocator);
        }
    };
    const gpa = testing.allocator;
    const back = try looks.of(d, d.back);
    defer gpa.free(back);
    const forward = try looks.of(d, d.forward);
    defer gpa.free(forward);
    try expect(!std.mem.eql(u32, back, forward));
    // Also while it is open, and back again.
    for ([_]bool{ true, false }) |on| {
        app.setRightToLeft(on);
        try app.check();
        try expectEqual(on, d.forward.widget.rect.x < d.back.widget.rect.x);
        const now = try looks.of(d, d.back);
        defer gpa.free(now);
        try testing.expectEqualSlices(u32, if (on) forward else back, now);
        const other = try looks.of(d, d.forward);
        defer gpa.free(other);
        try testing.expectEqualSlices(u32, if (on) back else forward, other);
    }
}

test "signs in buttons and closed bars from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 330, "test");
    defer window.destroy();
    const g = &window.group;
    const ok: *flitz.Button = try .createReturn(g, .init(0, 0, 300, 30), "");
    const choice: *flitz.Menu = try .create(.choice, g, .init(0, 40, 300, 30), "");
    const button: *flitz.Menu = try .create(.button, g, .init(0, 80, 300, 30), "");
    const bar: *flitz.BarGroup = try .create(g, .init(0, 120, 300, 40), "");
    const d: *flitz.TextDisplay = try .createEditor(g, .init(0, 200, 300, 100), "");
    try d.setText("one two\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "end");
    try window.show();
    _ = bar.setOpen(false);
    try app.check();
    const at = [_]flitz.Rectangle{ ok.widget.rect, choice.group.widget.rect, button.group.widget.rect, bar.group.widget.rect };
    try expectEqual(at[3].h, bar.group.widget.rect.h);
    // Where each has its sign.
    var places: [4]flitz.Rectangle = undefined;
    for (at, &places) |r, *place| {
        var first: i32 = r.w;
        var last: i32 = 0;
        for (4..@intCast(r.w - 4)) |x| if (hasMark(window, @intCast(x), @intCast(x + 1), @intCast(r.y + 5), @intCast(r.bottom() - 5)) or
            window.surface.at(@intCast(x), @intCast(r.y + 5)) != window.surface.at(150, @intCast(r.y + 5)))
        {
            first = @min(first, @as(i32, @intCast(x)));
            last = @max(last, @as(i32, @intCast(x)));
        };
        try expect(first < last);
        place.* = .init(first, r.y + 5, last + 1 - first, r.h - 10);
    }
    const before = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(before);
    app.setRightToLeft(true);
    try app.check();
    for (places, 0..) |old, i| {
        const now = old.mirroredIn(.sized(300, 0));
        try expect(hasMark(window, @intCast(now.x), @intCast(now.right()), @intCast(old.y), @intCast(old.bottom())));
        try expect(!hasMark(window, @intCast(old.x), @intCast(old.right()), @intCast(old.y), @intCast(old.bottom())));
        // The arrow of a closed bar points to the other side now.
        if (i == 3) try expect(unlikeMirror(before, window, .init(4, old.y, 292, old.h), before[@intCast(old.y * 300 + 150)]) <= 6);
    }
    // The scrollbar of a text is at the left, and clicks find the right letter.
    const down = &d.area.vertical_bar.slider.widget;
    try expect(down.visible() and down.rect.right() == d.area.view.x);
    try s.headless.click(window, d.area.view.x + 4, 200 + d.area.view.y + 6);
    try app.check();
    try expectEqual(0, d.cursor);
    try s.headless.click(window, d.area.view.right() - 5, 200 + d.area.view.y + 6);
    try app.check();
    try expectEqual(7, d.cursor);
}

fn unlabel(g: *flitz.Group) !void {
    for (g.children.items) |w| {
        try w.copyLabel("");
        if (w.asGroup()) |inside| try unlabel(inside);
    }
}

test "a tree and columns from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(300, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 124), "");
    b.row_height = 20;
    b.group.widget.setCallback(countCall, null);
    for ([_][]const u8{ "a/1", "a/2", "b\tHH\tHH", "WWWWWWWWWWWWWWWWWWWWWWWWWWWW\tHH", "d", "e", "f" }) |path| _ = try b.add(path);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const view = b.area.view;
    // The scrollbar is at the left, the box of "a" at the right.
    const down = &b.area.vertical_bar.slider.widget;
    try expect(down.visible());
    try expectEqual(view.x, down.rect.right());
    try expectEqual(298, view.right());
    try s.headless.click(window, 298 - 6, 2 + 9);
    try app.check();
    try expectEqualSlices(u32, &.{0}, b.toggled.path());
    try expect(b.items.children.items[0].flags.state);
    // One that is closed opens to the left.
    _ = try b.selectOnly(.init(&.{0}));
    try press(&s, window, .right, "");
    try expect(!b.items.children.items[0].flags.state);
    try press(&s, window, .left, "");
    try expect(b.items.children.items[0].flags.state);
    try press(&s, window, .left, "");
    try expectText("1", try currentLabel(b));
    try press(&s, window, .right, "");
    try expectText("a", try currentLabel(b));
    _ = try b.setOpen(.init(&.{0}), false);
    _ = try b.selectOnly(null);

    try b.setColumns(&.{ .{ .label = "One", .width = 100 }, .{ .label = "Two", .width = 60 }, .{ .label = "Three", .width = 60 } });
    try app.check();
    const top: u32 = @intCast(b.area.view.y);
    for ([_]i32{ 298, 198, 138 }, 0..) |right, i| try expectEqual(right, b.header(i).?.widget.rect.right());
    // The text of each column begins at its right, also that of the long one behind it.
    const text = lastInk(window, 140, 197, top + 20, top + 39).?;
    try expectNear(198 - 4, @intCast(text), 2);
    try expectEqual(text, lastInk(window, 140, 197, top + 40, top + 59).?);
    try expectNear(138 - 4, @intCast(lastInk(window, 80, 138, top + 20, top + 39).?), 2);
    // Dragging the edge where it ends.
    const y = b.heads.strip.y + 5;
    try mouse(&s, window, 198, y, true);
    try moveTo(&s, window, 178, y);
    try mouse(&s, window, 178, y, false);
    try expectEqual(120, b.columnWidth(0));
    try expectEqual(298, b.header(0).?.widget.rect.right());
    shared.calls = 0;
    try single(&s, window, 150, y, .{});
    try expectEqual(1, b.chosen_column);

    // Too wide: it begins at the right, and stays there when the size changes.
    try b.setColumns(&.{ .{ .label = "One", .width = 200 }, .{ .label = "Two", .width = 300 } });
    try app.check();
    try expect(b.area.horizontal_bar.slider.widget.visible());
    try expectEqual(500 - b.area.view.w, b.area.x);
    try expectEqual(298, b.header(0).?.widget.rect.right());
    b.group.widget.resize(.init(0, 0, 250, 124));
    try app.check();
    try expectEqual(248, b.header(0).?.widget.rect.right());
    b.area.scrollBy(-30, 0);
    try app.check();
    try expectEqual(278, b.header(0).?.widget.rect.right());
    b.group.widget.resize(.init(0, 0, 300, 124));
    try app.check();
    try expectEqual(328, b.header(0).?.widget.rect.right());
    // And the other way round.
    app.setRightToLeft(false);
    try app.check();
    try expectEqual(2 - 30, b.header(0).?.widget.rect.x);
}

test "the file chooser from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    app.setRightToLeft(true);
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    // The icon is at the right of the row, and the name does not run into it.
    var left: i32 = 0;
    var top: i32 = 0;
    var w: ?*flitz.Widget = &f.list.group.widget;
    while (w) |v| : (w = v.parentWidget()) if (v.parent != null) {
        left += v.rect.x;
        top += v.rect.y;
    };
    const view = f.list.area.view.moved(left, top);
    const y: u32 = @intCast(view.y + 1);
    const end: u32 = @intCast(view.right());
    const high: u32 = @intCast(f.list.row_height.?);
    const text_end = end - 3 - 16 - 3;
    const column: u32 = @intCast(f.list.columnWidth(0));
    try expectNear(@intCast(text_end - 3), @intCast(lastInk(window, end - column, text_end, y, y + high - 2).?), 6);
    try clickRow(&s, window, f, 0, .{});
    try expectEqual(0, f.list.current.?.path()[0]);
    // Neither do Hebrew names and long ones.
    for ([_][]const u8{ "\u{5e9}\u{5dc}\u{5d5}\u{5dd}", &@as([60]u8, @splat('W')), "\u{5e9}\u{5dc}\u{5d5}\u{5dd}" ++ "\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}" }) |name| {
        const kept = f.rows[1].entry.name;
        defer f.rows[1].entry.name = kept;
        f.rows[1].entry.name = name;
        f.list.group.widget.redraw();
        try app.check();
        const at = y + high;
        try expectNear(@intCast(text_end - 3), @intCast(lastInk(window, end - column, end - 21, at, at + high - 2).?), 6);
        try expectEqual(null, firstInk(window, end - 22, end - 19, at, at + high - 2));
    }
    // The parts of the path begin at the right.
    const parts = f.path_bar.parts;
    try expect(1 < parts.len);
    for (parts[0 .. parts.len - 1], parts[1..]) |before, after| if (0 < before.w) try expectEqual(before.x, after.x + after.w);
    const seen = for (parts) |p| {
        if (0 < p.w) break p;
    } else unreachable;
    try expectEqual(f.path_bar.widget.rect.w, seen.x + seen.w);
}

test "status bar and tooltips from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(100, 0, 100, 30), "");
    button.widget.tooltip = "a tip";
    const bar: *flitz.StatusBar = try .create(&window.group, .{});
    bar.widget.resize(.init(0, 60, 300, 30));
    try bar.set(.left, "ab", .{});
    app.setRightToLeft(true);
    try window.show();
    try s.headless.post(window, .{ .rect = .init(500, 500, 300, 100) });
    try app.check();
    try expect(270 < firstInk(window, 3, 297, 64, 86).?);
    try bar.set(.left, "", .{});
    try bar.set(.right, "ab", .{});
    try app.check();
    try expect(lastInk(window, 3, 297, 64, 86).? < 30);
    // It goes to the left from the mouse.
    try moveTo(&s, window, 150, 10);
    try expectEqual(650, flitz.Tooltip.shown().?.widget().rect.right());
}

test "a table from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(440, 220, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 440, 220), 5);
    const t = orders.table;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // The columns follow each other to the left, with their widgets and headers.
    var right = t.area.view.right();
    for (t.heads.list, 0..) |c, i| {
        try expectEqual(right, c.button.?.widget.rect.right());
        if (t.widgetAt(1, i)) |w| {
            try expect(right - c.width <= w.rect.x and w.rect.right() <= right);
        }
        right -= c.width;
    }
    // The name of each is at the right of the first one.
    const top: u32 = @intCast(t.area.view.y);
    const end: u32 = @intCast(t.area.view.right());
    try expect(end - 8 < lastInk(window, end - 38, end, top + 2, top + 12).?);
    try orders.click(&s, t.widgetAt(2, 2).?);
    try expect(orders.list.items[2].is_paid);
    // Too narrow for all of them: it begins with the first ones, and shows a cell that is asked for.
    t.group.widget.resize(.init(0, 0, 120, 220));
    try app.check();
    try expectEqual(t.area.content.w - t.area.view.w, t.area.x);
    const seen = t.area.view;
    try expect(seen.x <= t.widgetAt(1, 1).?.rect.x and t.widgetAt(1, 1).?.rect.right() <= seen.right());
    try expect(t.widgetAt(1, 5).?.rect.right() <= seen.x);
    t.area.scrollTo(0, 0);
    try app.check();
    try expect(seen.right() <= t.widgetAt(1, 1).?.rect.x and seen.x <= t.widgetAt(1, 5).?.rect.x);
    // It shows a cell from where it begins, also if there is not enough room.
    t.group.widget.resize(.init(0, 0, 80, 220));
    try app.check();
    try expect(t.area.view.w < t.columnWidth(3));
    try expect(t.widgetAt(1, 2).?.takeFocus());
    try press(&s, window, .left, "");
    try app.check();
    const wide = t.widgetAt(1, 3).?;
    try expect(wide.containsOptional(app.focus()));
    try expectNear(t.area.view.right(), wide.rect.right(), 4);
    try expect(wide.rect.right() <= t.area.view.right());
    t.group.widget.resize(.init(0, 0, 440, 220));
    try app.check();
    // The keys go from one to the next.
    const paid = t.widgetAt(1, 2).?;
    try expect(paid.takeFocus());
    try press(&s, window, .left, "");
    try expect(t.widgetAt(1, 3).?.containsOptional(app.focus()));
    try expect(t.widgetAt(1, 3).?.rect.right() <= paid.rect.x);
    try expect(paid.takeFocus());
    try press(&s, window, .right, "");
    try expect(t.widgetAt(1, 1).?.containsOptional(app.focus()));
}

test "a picture between Hebrew words" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 300, "test");
    defer window.destroy();
    const v: *flitz.HelpView = try .create(&window.group, .init(0, 0, 400, 300), "");
    for ([_][]const u8{ "", "<img src=x alt=\"\u{5d9}\">", "<img src=x alt=\"\">", "<img src=x alt=pic>" }) |image| {
        // The second one ends with the picture.
        for ([_][]const u8{ "\u{5d4}\u{5d5} \u{5d6}\u{5d7}", "" }) |end| {
            var b: [200]u8 = undefined;
            try v.setText(try std.fmt.bufPrint(&b, "<p dir=rtl>\u{5d0}\u{5d1} \u{5d2}\u{5d3} {s} {s}", .{ image, end }));
            try window.show();
            try app.check();
            const l = v.lines.items[0];
            var x: f32 = 400;
            for (v.pieces.items[l.first..l.last]) |p| if (v.document.runs[p.run].image != null or v.document.text[p.start] != ' ') {
                try expect(p.x < x);
                x = p.x;
            };
        }
    }
}
