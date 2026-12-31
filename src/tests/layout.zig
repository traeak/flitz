// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Layouts, and groups that place or scroll what is in them.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const checkEveryWidget = shared.checkEveryWidget;
const plainTile = shared.plainTile;
const dragTo = shared.dragTo;
const expectRect = shared.expectRect;
const sizedWidget = shared.sizedWidget;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const expectText = std.testing.expectEqualStrings;

test "layout: rows, columns, stacks and what grows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const a: *flitz.Button = try .create(g, .{}, "A");
    const b: *flitz.Button = try .create(g, .{}, "Longer");
    const c: *flitz.Button = try .create(g, .{}, "C");
    const page1: *flitz.Button = try .create(g, .{}, "1");
    const page2: *flitz.Button = try .create(g, .{}, "Page 2");
    page2.widget.hide();
    try g.setLayout(layout.column(&.{
        fixed(layout.row(&.{ fixed(c), grow(layout.space), fixed(a), fixed(b) })),
        grow(layout.stack(&.{ fixed(page1), fixed(page2) })),
    }), .{});
    // The tab key follows the layout.
    try expectEqual(&c.widget, g.children.items[0]);
    try expectEqual(&page2.widget, g.children.items[4]);

    try window.show();
    try app.check();
    const small = window.widget().rect;
    const size_a = try a.widget.measure();
    const size_b = try b.widget.measure();
    try expect(size_a.w < size_b.w);
    // Spacing 5 four times in the row, around the gap, and the border.
    const size_c = try c.widget.measure();
    try expectEqual(size_c.w + size_a.w + size_b.w + 15 + 10, small.w);
    try expectEqual(2 * size_a.h + 5 + 10, small.h);
    try expectEqual(small.w, window.known_limits.min_w);
    try expect(c.widget.rect.eql(.init(5, 5, size_c.w, size_a.h)));
    try expectEqual(small.w - 5, b.widget.rect.right());
    try expect(page1.widget.rect.eql(page2.widget.rect));

    try s.headless.post(window, .{ .rect = .init(0, 0, small.w + 50, small.h + 30) });
    try app.check();
    try expectEqual(5, c.widget.rect.x);
    try expectEqual(small.w + 45, b.widget.rect.right());
    try expectEqual(size_b.w, b.widget.rect.w);
    try expectEqual(size_a.h + 30, page1.widget.rect.h);

    // Hidden ones leave no gap, and longer labels get room at once.
    a.widget.hide();
    try app.check();
    c.widget.setLabel("CCCC");
    try app.check();
    try expectEqual((try c.widget.measure()).w, c.widget.rect.w);
    try expect(size_a.w < c.widget.rect.w);
    try expectEqual(small.w + 45, b.widget.rect.right());
    // The window grows if it has to.
    c.widget.setLabel("Much much much much much longer than all of the window before");
    try app.check();
    try expect(small.w + 50 < window.widget().rect.w);
    try expect(c.widget.rect.right() + 5 <= b.widget.rect.x);

    a.widget.destroy();
    window.widget().relayout();
    try app.check();
    g.showOnly(&page2.widget);
    try expect(page2.widget.visible() and !page1.widget.visible());
}

test "layout: odd pixels, and nothing that grows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 20, "test");
    defer window.destroy();
    var b: [3]*flitz.Button = undefined;
    for (&b) |*v| {
        v.* = try .create(&window.group, .{}, "");
        v.*.widget.wanted = .{ .w = 10, .h = 20 };
    }
    const none: layout.Options = .{ .spacing = 0, .border = 0 };
    try window.group.setLayout(layout.row(&.{ grow(b[0]), grow(b[1]), grow(b[2]) }), none);
    try window.show();
    try app.check();
    try expect(b[0].widget.rect.eql(.init(0, 0, 34, 20)));
    try expect(b[1].widget.rect.eql(.init(34, 0, 33, 20)));
    try expect(b[2].widget.rect.eql(.init(67, 0, 33, 20)));
    try window.group.setLayout(layout.row(&.{ fixed(b[0]), fixed(b[1]), fixed(b[2]) }), none);
    try app.check();
    try expectEqual([3]i32{ 0, 45, 90 }, [3]i32{ b[0].widget.rect.x, b[1].widget.rect.x, b[2].widget.rect.x });
    try layout.sameWidth(&.{ &b[0].widget, &b[1].widget });
}

test "layout: the border of a window is that of the system if none is given" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const old = app.backend.vtable;
    defer app.backend.vtable = old;
    var other = old.*;
    other.window_border = 12;
    app.backend.vtable = &other;
    const window: *flitz.Window = try .create(100, 100, "test");
    defer window.destroy();
    const inner: *flitz.Group = try .create(&window.group, .{}, "");
    const b: *flitz.Button = try .create(inner, .{}, "");
    try inner.setLayout(layout.column(&.{grow(b)}), .{});
    try window.group.setLayout(layout.column(&.{grow(inner)}), .{});
    try window.show();
    try app.check();
    try expect(inner.widget.rect.eql(.init(12, 12, 76, 76)));
    // Only the window has the corners.
    try expect(b.widget.rect.eql(.init(5, 5, 66, 66)));
    try window.group.setLayout(layout.column(&.{grow(inner)}), .{ .border = 3 });
    try app.check();
    try expect(inner.widget.rect.eql(.init(3, 3, 94, 94)));
}

test "layout: labels to the left line up, nested groups are measured" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const frame: *flitz.Group = try .create(&window.group, .{}, "");
    try frame.widget.setStyle(.box, &flitz.boxes.engraved.symbol);
    const x: *flitz.Input = try .create(frame, .{}, "X");
    const name: *flitz.Input = try .create(frame, .{}, "A longer name");
    const plain: *flitz.Button = try .create(frame, .{}, "Button");
    try frame.setLayout(layout.column(&.{ fixed(x), fixed(name), fixed(plain) }), .{});
    try window.group.setLayout(layout.column(&.{grow(frame)}), .{ .border = 10 });
    try window.show();
    try app.check();
    const margin = (try name.widget.labelMargins()).left;
    try expect(40 < margin);
    try expectEqual(2 + 5 + margin, x.widget.rect.x);
    try expectEqual(x.widget.rect.x, name.widget.rect.x);
    try expectEqual(7, plain.widget.rect.x);
    const size = try frame.widget.measure();
    try expect(frame.widget.rect.eql(.init(10, 10, size.w, size.h)));
    try expectEqual(size.w + 20, window.widget().rect.w);
}

test "layout: rows that begin with a label line up" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const name: *flitz.Input = try .create(g, .{}, "A longer name");
    const hidden: *flitz.Input = try .create(g, .{}, "The longest one of all of them");
    const first: *flitz.Input = try .create(g, .{}, "X");
    const second: *flitz.Input = try .create(g, .{}, "Y");
    const plain: *flitz.Button = try .create(g, .{}, "Button");
    const beside: *flitz.Input = try .create(g, .{}, "Beside the button");
    try g.setLayout(layout.column(&.{
        fixed(name),
        fixed(layout.row(&.{ fixed(hidden), fixed(first), fixed(second) })),
        fixed(layout.row(&.{ fixed(plain), fixed(beside) })),
    }), .{});
    hidden.widget.hide();
    try window.show();
    for ([_]bool{ false, true }) |right_to_left| {
        app.setRightToLeft(right_to_left);
        try app.check();
        const margins = try name.widget.labelMargins();
        const short = try second.widget.labelMargins();
        const width = window.widget().rect.w;
        if (right_to_left) {
            try expectEqual(width - 5 - margins.right, name.widget.rect.right());
            try expectEqual(name.widget.rect.right(), first.widget.rect.right());
            try expectEqual(first.widget.rect.x - 5 - short.right, second.widget.rect.right());
            try expectEqual(width - 5, plain.widget.rect.right());
        } else {
            try expectEqual(5 + margins.left, name.widget.rect.x);
            try expectEqual(name.widget.rect.x, first.widget.rect.x);
            // Only the first one of a row.
            try expectEqual(first.widget.rect.right() + 5 + short.left, second.widget.rect.x);
            try expectEqual(5, plain.widget.rect.x);
        }
        // There is room for all of it.
        for ([_]*flitz.Input{ name, first, second, beside }) |i| try expect((try i.widget.measure()).w <= i.widget.rect.w);
        try expect(0 <= second.widget.rect.x and second.widget.rect.right() <= width);
    }
    app.setRightToLeft(false);
}

test "layout: the room between things follows the font" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const outside = window.widget();
    const a = try sizedWidget(&window.group, 30, 20);
    const inner: *flitz.Group = try .create(&window.group, .{}, "");
    const b = try sizedWidget(inner, 30, 20);
    const c = try sizedWidget(inner, 30, 20);
    try inner.setLayout(layout.row(&.{ fixed(b), fixed(c) }), .{ .border = 0, .spacing = 2 });
    try window.group.setLayout(layout.column(&.{ fixed(a), fixed(inner) }), .{});
    try window.show();
    try app.check();
    try expectRect(0, 0, 10 + 62, 10 + 45, outside);

    // Of the window only. The group inside has a style of its own.
    try outside.setStyle(.label_size, 24);
    try app.check();
    try expectRect(10, 10, 62, 20, a);
    try expectRect(10, 40, 62, 20, &inner.widget);
    try expectRect(0, 0, 20 + 62, 20 + 50, outside);
    try expectRect(32, 0, 30, 20, c);
    try inner.widget.setStyle(.label_size, 24);
    try app.check();
    try expectRect(34, 0, 30, 20, c);
    try expectEqual(20 + 64, outside.rect.w);
    // Never nothing, unless that was asked for.
    try inner.widget.setStyle(.label_size, 1);
    try app.check();
    try expectEqual(61, (try inner.widget.measure()).w);
    try expectEqual(3, outside.scaled(1) + outside.scaled(0) + inner.widget.scaled(1));

    // From a theme it goes to all of them.
    const second: *flitz.Window = try .create(0, 0, "test");
    defer second.destroy();
    const d = try sizedWidget(&second.group, 30, 20);
    const e = try sizedWidget(&second.group, 30, 20);
    try second.group.setLayout(layout.row(&.{ fixed(d), fixed(e) }), .{});
    try second.show();
    try app.check();
    const old_size = flitz.Style.default.label_size;
    flitz.Style.default.label_size = 18;
    defer flitz.Style.default.label_size = old_size;
    app.restyle();
    try app.check();
    try expectRect(8, 8, 30, 20, d);
    try expectEqual(46, e.rect.x);
    try expectEqual(16 + 60 + 8, second.widget().rect.w);
}

test "bars and packed groups: the room between things follows the font" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const g = &p.group;
    const top = try sizedWidget(g, 50, 20);
    const left = try sizedWidget(g, 30, 10);
    const center = try sizedWidget(g, 100, 60);
    try p.pack(.left, left);
    try p.fill(center);
    p.spacing = 2;
    p.border = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 };
    try g.widget.setStyle(.label_size, 24);
    const bar: *flitz.ToolBar = try .create(&window.group, .{});
    const x = try sizedWidget(&bar.group, 30, 40);
    const y = try sizedWidget(&bar.group, 30, 40);
    try bar.group.widget.setStyle(.label_size, 24);
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(bar) }), .{ .border = 0, .spacing = 0 });
    try window.show();
    try app.check();
    try expectRect(2, 4, 134, 20, top);
    try expectRect(2, 28, 30, 60, left);
    try expectRect(36, 28, 100, 60, center);
    try expectRect(0, 0, 142, 96, &g.widget);
    try expectRect(4, 4, 30, 40, x);
    try expectRect(38, 4, 30, 40, y);
    try expectEqual(48, bar.group.widget.rect.h);
}

test "scroll group" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 200, 100), "");
    const top: *flitz.Button = try .create(scroll.content, .init(0, 0, 50, 20), "top");
    const low: *flitz.Button = try .create(scroll.content, .init(0, 280, 50, 20), "low");
    top.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    const down = &scroll.area.vertical_bar.slider.widget;
    const across = &scroll.area.horizontal_bar.slider.widget;
    try expect(down.visible() and !across.visible());
    try expect(down.rect.eql(.init(185, 0, 15, 100)));
    try s.headless.click(window, 10, 10);
    try app.check();
    try expectEqual(1, shared.calls);

    try wheel(&s, window, 100, 50, 1);
    try expectEqual(48, scroll.area.y);
    try expectEqual(-48, scroll.content.widget.rect.y);
    // It is out of sight.
    try s.headless.click(window, 10, 10);
    try app.check();
    try expectEqual(1, shared.calls);
    try scroll.reveal(&low.widget);
    try app.check();
    try expectEqual(200, scroll.area.y);
    try expectEqual(200, scroll.area.vertical_bar.value());
    const corner = window.surface.at(0, 80);
    try expect(corner != window.surface.at(100, 90));
    try wheel(&s, window, 100, 50, 1);
    try expectEqual(200, scroll.area.y);

    // The other bar is needed when it takes away room.
    low.widget.resize(.init(0, 280, 190, 20));
    scroll.content.forgetSizes();
    try app.check();
    try expect(across.visible());
    try expect(scroll.area.view.eql(.init(0, 0, 185, 85)));
    // Then neither.
    low.widget.hide();
    try app.check();
    try expect(!down.visible() and !across.visible());
    try expectEqual(0, scroll.area.y);
    try expect(scroll.area.view.eql(.init(0, 0, 200, 100)));
}

test "scroll group with a layout" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .{}, "");
    scroll.area.horizontal = .never;
    var cells: [40]flitz.layout.Cell = undefined;
    for (&cells) |*c| c.* = .{ .layout = .{ .widget = &(try flitz.Button.create(scroll.content, .{}, "Button")).widget }, .grows = false };
    try scroll.content.setLayout(flitz.layout.column(&cells), .{});
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(scroll)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // Not as high as everything in it.
    try expectEqual(150, window.widget().rect.h);
    const first = scroll.content.children.items[0];
    const wide = first.rect.w;
    try expectEqual(scroll.area.view.w - 10, wide);
    try s.headless.post(window, .{ .rect = .init(0, 0, window.widget().rect.w + 60, 150) });
    try app.check();
    try expectEqual(wide + 60, first.rect.w);
}

test "layout: every kind of widget gets the size it measures" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    testing.allocator.free(try checkEveryWidget(null));
}

test "a smooth wheel gets as far as one with steps" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 100, 100), "");
    _ = try flitz.Button.create(scroll.content, .init(0, 0, 50, 1000), "");
    const bar: *flitz.Scrollbar = try .create(.vertical, &window.group, .init(100, 0, 15, 100));
    bar.set(0, 100, 1000);
    const slider: *flitz.Slider = try .create(.horizontal, &window.group, .init(150, 0, 100, 20), "");
    slider.setRange(0, 100, 1);
    slider.setValue(50);
    try window.show();
    try app.check();
    // Exact in binary, so that the sums are, too.
    for ([_]f32{ 0.03125, -0.03125 }, [_]i32{ 96, 0 }, [_]f64{ 6, 0 }, [_]f64{ 48, 50 }) |by, y, first, value| {
        for (0..64) |_| {
            try wheel(&s, window, 50, 50, by);
            try wheel(&s, window, 107, 50, by);
            try wheel(&s, window, 200, 10, by);
        }
        try expectEqual(y, scroll.area.y);
        try expectEqual(first, bar.value());
        try expectEqual(value, slider.value());
    }
}

test "tiles with places" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const t: *flitz.TiledGroup = try .create(&window.group, .sized(300, 300));
    t.group.widget.setCallback(countCall, null);
    const a = try plainTile(t, .init(0, 0, 150, 150));
    const b = try plainTile(t, .init(150, 0, 150, 150));
    const c = try plainTile(t, .init(0, 150, 70, 150));
    const d = try plainTile(t, .init(70, 150, 80, 150));
    const e = try plainTile(t, .init(150, 150, 150, 150));
    try window.show();
    try app.check();
    shared.calls = 0;
    const cursor = &s.headless.cursor;
    try moveTo(&s, window, 148, 50);
    try expectEqual(.we, cursor.*);
    try moveTo(&s, window, 30, 152);
    try expectEqual(.ns, cursor.*);
    try moveTo(&s, window, 151, 149);
    try expectEqual(.move, cursor.*);
    // Not at the outside, and not where the edge does not go.
    try moveTo(&s, window, 299, 50);
    try expectEqual(.default, cursor.*);
    try moveTo(&s, window, 70, 50);
    try expectEqual(.default, cursor.*);

    // In a corner in both directions, for all that are in line.
    try dragTo(&s, window, 151, 149, 171, 99);
    try expect(a.rect.eql(.init(0, 0, 170, 100)));
    try expect(b.rect.eql(.init(170, 0, 130, 100)));
    try expect(d.rect.eql(.init(70, 100, 100, 200)));
    try expect(e.rect.eql(.init(170, 100, 130, 200)));
    try expectEqual(1, shared.calls);
    // Only a click.
    try single(&s, window, 170, 50, .{});
    try expectEqual(1, shared.calls);
    // It takes others along, but not out of the group.
    t.group.widget.when.changed = true;
    try dragTo(&s, window, 170, 50, -80, 50);
    try expectEqual(3, shared.calls);
    try expectEqual(0, a.rect.w);
    try expectEqual(0, c.rect.w);
    try expectEqual(0, d.rect.w);
    try expect(b.rect.eql(.init(0, 0, 300, 100)));
    // They come out again, one after the other.
    try dragTo(&s, window, 2, 200, 42, 200);
    try expectEqual(40, c.rect.w);
    try expectEqual(0, d.rect.w);
    try expectEqual(40, a.rect.w);
    try dragTo(&s, window, 40, 50, 100, 50);
    try expectEqual(100, a.rect.w);

    t.reset();
    try app.check();
    try expect(d.rect.eql(.init(70, 150, 80, 150)));
    // The last ones take the change. The place that was dragged to is kept
    // when there is no room for it.
    try t.moveRight(a, 200);
    try t.moveBottom(b, 50);
    try t.moveRight(b, 10); // Cannot move.
    window.widget().resize(.init(0, 0, 400, 300));
    try app.check();
    try expect(b.rect.eql(.init(200, 0, 200, 50)));
    window.widget().resize(.init(0, 0, 100, 300));
    try app.check();
    try expectEqual(100, a.rect.w);
    try expectEqual(0, b.rect.w);
    window.widget().resize(.init(0, 0, 300, 300));
    try app.check();
    try expect(a.rect.eql(.init(0, 0, 200, 50)));

    // Less of them, and none.
    t.reset();
    try app.check();
    t.group.widget.setCallback(destroyIt, null);
    t.group.widget.when = .{ .release = true };
    c.destroy();
    try app.check();
    try dragTo(&s, window, 150, 50, 160, 50);
    try expectEqual(0, window.group.children.items.len);
    const empty: *flitz.TiledGroup = try .create(&window.group, .sized(300, 300));
    try app.check();
    try single(&s, window, 100, 100, .{});
    try expect(empty.group.widget.visible());
}

test "tiles from a layout" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const layout_ = flitz.layout;
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const t: *flitz.TiledGroup = try .create(&window.group, .{});
    var tiles: [3]*flitz.Widget = undefined;
    for (&tiles) |*w| {
        w.* = try plainTile(t, .{});
        w.*.wanted = .{ .w = 100, .h = 60 };
    }
    try t.setTiles(layout_.row(&.{ layout_.fixed(tiles[0]), layout_.grow(layout_.column(&.{ layout_.grow(tiles[1]), layout_.fixed(tiles[2]) })) }));
    try window.group.setLayout(layout_.column(&.{layout_.grow(t)}), .{ .border = 0 });
    const size = try t.group.widget.measure();
    try expectEqual(200, size.w);
    try expectEqual(120, size.h);
    try window.show();
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 100, 120)));
    try expect(tiles[2].rect.eql(.init(100, 60, 100, 60)));
    try dragTo(&s, window, 100, 30, 60, 30);
    try dragTo(&s, window, 150, 60, 150, 90);
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 120)));
    try expect(tiles[1].rect.eql(.init(60, 0, 140, 90)));
    // The window stays as it is, and what grows is as the layout says.
    try expectEqual(size, try t.group.widget.measure());
    try expectEqual(200, window.widget().rect.w);
    window.widget().resize(.init(0, 0, 300, 220));
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 220)));
    try expect(tiles[2].rect.eql(.init(60, 190, 240, 30)));
    // The others take the place of a hidden one.
    tiles[2].hide();
    try app.check();
    try expect(tiles[1].rect.eql(.init(60, 0, 240, 220)));
    try expectEqual(60, tiles[0].rect.w);
    tiles[2].show();
    try app.check();
    try expect(tiles[2].rect.eql(.init(60, 190, 240, 30)));
    tiles[0].hide();
    try app.check();
    try expect(tiles[1].rect.eql(.init(0, 0, 300, 190)));
    tiles[0].show();
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 220)));
    t.reset();
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 100, 220)));
    try expectEqual(160, tiles[1].rect.h);
}

test "one tile grows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const t: *flitz.TiledGroup = try .create(&window.group, .sized(300, 100));
    var tiles: [3]*flitz.Widget = undefined;
    for (&tiles, 0..) |*w, i| w.* = try plainTile(t, .init(@intCast(100 * i), 0, 100, 100));
    t.group.resizable = .{ .child = tiles[1] };
    try window.show();
    try app.check();
    try dragTo(&s, window, 100, 50, 80, 50);
    window.widget().resize(.init(0, 0, 400, 100));
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 80, 100)));
    try expect(tiles[1].rect.eql(.init(80, 0, 220, 100)));
    try expect(tiles[2].rect.eql(.init(300, 0, 100, 100)));
}

test "a tile does not draw over others" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 50, "test");
    defer window.destroy();
    const t: *flitz.TiledGroup = try .create(&window.group, .sized(200, 50));
    const g: *flitz.Group = try .create(&t.group, .init(0, 0, 100, 50), "");
    g.resizable = .none;
    const wide: *flitz.Widget = try .create(g, .init(0, 0, 100, 50), "");
    try wide.setStyle(.box, &flitz.boxes.flat.symbol);
    try wide.setStyle(.color, .red);
    _ = try plainTile(t, .init(100, 0, 100, 50));
    try window.show();
    try app.check();
    const other = window.surface.at(150, 25);
    try t.moveRight(&g.widget, 40);
    try app.check();
    try expectEqual(0xff0000, window.surface.at(39, 25));
    try expectEqual(other, window.surface.at(45, 25));
    // Also when only that one is drawn again.
    wide.redraw();
    try app.check();
    try expectEqual(other, window.surface.at(45, 25));
}

test "packed group" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const g = &p.group;
    const top = try sizedWidget(g, 50, 20);
    const center = try sizedWidget(g, 100, 60);
    const left = try sizedWidget(g, 30, 10);
    const bottom = try sizedWidget(g, 200, 10);
    const right = try sizedWidget(g, 5, 70);
    try p.pack(.left, left);
    try p.pack(.bottom, bottom);
    try p.pack(.right, right);
    try p.fill(center);
    p.spacing = 2;
    p.border = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 };
    try window.group.setLayout(layout.column(&.{grow(p)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // 30 + 200 wide, and the right one decides the height.
    try expectRect(0, 0, 4 + 30 + 2 + 200, 6 + 20 + 2 + 10 + 2 + 70, window.widget());
    try expectRect(1, 2, 232, 20, top);
    try expectRect(1, 24, 30, 82, left);
    try expectRect(33, 96, 200, 10, bottom);
    try expectRect(228, 24, 5, 70, right);
    try expectRect(33, 24, 193, 70, center);
    // The middle takes what a hidden one leaves, and all of the change.
    top.hide();
    try app.check();
    try expectRect(33, 2, 193, 92, center);
    window.widget().resize(.init(0, 0, 336, 210));
    try app.check();
    try expectRect(33, 2, 293, 192, center);
    // Too small for all of them.
    window.widget().resize(.init(0, 0, 20, 5));
    try app.check();
    for (g.children.items) |w| try expect(0 <= w.rect.w and 0 <= w.rect.h);
    center.destroy();
    try app.check();
    try expectEqual(6 + 70 + 2 + 10, (try g.widget.measure()).h);
}

/// Enough for heights that follow from widths, and to see that this ends.
fn settle() !void {
    for (0..4) |_| try app.check();
}

test "a group that goes on in the next line" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .{});
    const w = &f.group.widget;
    const a = try sizedWidget(&f.group, 40, 10);
    const b = try sizedWidget(&f.group, 60, 20);
    const c = try sizedWidget(&f.group, 30, 15);
    const d = try sizedWidget(&f.group, 50, 10);
    f.spacing = 4;
    f.line_spacing = 2;
    f.border = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 };
    const below = try sizedWidget(&window.group, 142, 10);
    try window.group.setLayout(layout.column(&.{ fixed(f), fixed(below), grow(layout.space) }), .{ .border = 0, .spacing = 0 });
    // It asks for the widest, and the other one makes the window wider. The height is right at once.
    try expectEqual(4 + 60, (try w.measure()).w);
    try window.show();
    try expectRect(0, 0, 142, 6 + 20 + 2 + 10 + 10, window.widget());
    try settle();
    try expectRect(0, 0, 142, 48, window.widget());
    // All in a line are as high as the highest of them. There is just enough room for 40 + 4 + 60 + 4 + 30.
    try expectRect(1, 2, 40, 20, a);
    try expectRect(45, 2, 60, 20, b);
    try expectRect(109, 2, 30, 20, c);
    try expectRect(1, 24, 50, 10, d);
    try expectRect(0, 38, 142, 10, below);

    // One pixel less. The window gets as high as it needs then, and what is below moves.
    below.wanted.w = 20;
    below.relayout();
    try settle();
    window.widget().resize(.sized(141, 48));
    try settle();
    try expectRect(45, 2, 60, 20, b);
    try expectRect(1, 24, 30, 15, c);
    try expectRect(35, 24, 50, 15, d);
    try expectRect(0, 43, 141, 10, below);
    try expectRect(0, 0, 141, 53, window.widget());
    try expectEqual(@as(i32, 53), window.known_limits.min_h);
    // Not narrower than the widest one, all below each other.
    window.widget().resize(.sized(10, 53));
    try settle();
    try expectRect(0, 0, 64, 6 + 10 + 20 + 15 + 10 + 3 * 2 + 10, window.widget());
    // Wide enough for one line. The window stays high, but may become lower again.
    window.widget().resize(.sized(300, 200));
    try settle();
    try expectEqual(26, w.rect.h);
    try expectEqual(@as(i32, 36), window.known_limits.min_h);
    try expectRect(143, 2, 50, 20, d);

    // Hidden ones take no room, and those that are new or gone count at once.
    b.hide();
    try settle();
    try expectRect(45, 2, 30, 15, c);
    try expectEqual(21, w.rect.h);
    a.destroy();
    try settle();
    try expectRect(1, 2, 30, 15, c);
    _ = try sizedWidget(&f.group, 5, 40);
    try settle();
    try expectEqual(46, w.rect.h);
    f.group.clear();
    try settle();
    try expectEqual(6, w.rect.h);
    try expectEqual(4, (try w.measure()).w);
    // Destroyed while it is about to ask for another height.
    _ = try sizedWidget(&f.group, 5, 40);
    try window.widget().layout();
    w.destroy();
    try settle();
}

test "how a group with lines uses the room that is left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 200, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .sized(120, 200));
    var all: [5]*flitz.Widget = undefined;
    for (&all, [_]i32{ 40, 50, 30, 20, 45 }) |*w, wide| w.* = try sizedWidget(&f.group, wide, 10);
    f.spacing = 5;
    try window.show();
    const Case = struct { alignment: flitz.FlowGroup.Alignment, equal: bool, x: [5]i32, w: [5]i32 };
    const cases = [_]Case{
        // 95, 105 and nothing more: 40 50 | 30 20 45.
        .{ .alignment = .start, .equal = false, .x = .{ 0, 45, 0, 35, 60 }, .w = .{ 40, 50, 30, 20, 45 } },
        .{ .alignment = .center, .equal = false, .x = .{ 12, 57, 7, 42, 67 }, .w = .{ 40, 50, 30, 20, 45 } },
        .{ .alignment = .end, .equal = false, .x = .{ 25, 70, 15, 50, 75 }, .w = .{ 40, 50, 30, 20, 45 } },
        // Not the last line.
        .{ .alignment = .fill, .equal = false, .x = .{ 0, 58, 0, 35, 60 }, .w = .{ 53, 62, 30, 20, 45 } },
        // Two of 50 beside each other, also the lonely one at the end.
        .{ .alignment = .start, .equal = true, .x = .{ 0, 55, 0, 55, 0 }, .w = @splat(50) },
        .{ .alignment = .center, .equal = true, .x = .{ 7, 62, 7, 62, 7 }, .w = @splat(50) },
        .{ .alignment = .end, .equal = true, .x = .{ 15, 70, 15, 70, 15 }, .w = @splat(50) },
        .{ .alignment = .fill, .equal = true, .x = .{ 0, 63, 0, 63, 0 }, .w = .{ 58, 57, 58, 57, 58 } },
    };
    for ([_]bool{ false, true }) |right_to_left| {
        app.setRightToLeft(right_to_left);
        for (cases) |case| {
            f.alignment = case.alignment;
            f.equal = case.equal;
            f.group.widget.relayout();
            try settle();
            for (all, case.x, case.w, 0..) |w, x, wide, i| {
                const line: i32 = @intCast(i / 2);
                const y = 15 * if (case.equal) line else @min(1, line);
                try expectRect(if (right_to_left) 120 - x - wide else x, y, wide, 10, w);
            }
        }
    }
    app.setRightToLeft(false);
    // The room for so many that follow each other, or for all if there are fewer.
    f.equal = false;
    f.least_per_line = 2;
    try expectEqual(95, (try f.group.widget.measure()).w);
    f.least_per_line = 3;
    try expectEqual(130, (try f.group.widget.measure()).w);
    f.least_per_line = 99;
    try expectEqual(205, (try f.group.widget.measure()).w);
    f.least_per_line = 0;
    try expectEqual(50, (try f.group.widget.measure()).w);
    // Before it has a place, it is as high as it needs to be for the width that it was given.
    const other: *flitz.FlowGroup = try .create(&window.group, .{});
    for (0..4) |_| _ = try sizedWidget(&other.group, 40, 10);
    try expectEqual(55, (try other.group.widget.measure()).h);
    other.group.widget.wanted.w = 85;
    try expectEqual(25, (try other.group.widget.measure()).h);
    // One that is wider than all of the room, and then no room at all.
    all[3].wanted.w = 500;
    all[3].relayout();
    try settle();
    try expectRect(0, 30, 120, 10, all[3]);
    f.group.widget.resize(.sized(0, 0));
    try settle();
    for (all) |w| try expect(0 <= w.rect.w and 0 <= w.rect.h);
}

test "the labels and the font of a group with lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 300, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .sized(400, 300));
    const plain = try sizedWidget(&f.group, 40, 10);
    const name: *flitz.Input = try .create(&f.group, .{}, "A name:");
    const last = try sizedWidget(&f.group, 40, 10);
    f.border = .all(3);
    try window.show();
    try s.headless.post(window, .focus_in);
    try settle();
    const m = try name.widget.labelMargins();
    try expect(20 < m.left);
    try expectEqual(3 + 40 + 5 + m.left, name.widget.rect.x);
    try expectEqual(name.widget.rect.right() + m.right + 5, last.rect.x);
    // Twice as much room between and around them for letters that are twice as large.
    try f.group.widget.setStyle(.label_size, 24);
    f.group.widget.relayout();
    try settle();
    try expectRect(6, 6, 40, name.widget.rect.h, plain);
    try expectEqual(6 + 40 + 10 + m.left, name.widget.rect.x);

    // The keys go through it as they do through a row, and up and down to what is above and below.
    f.group.clear();
    var buttons: [4]*flitz.Button = undefined;
    for (&buttons) |*b| b.* = try .createCheck(&f.group, .{}, "Check");
    f.border = .{};
    f.group.widget.resize(.sized(2 * (try buttons[0].widget.measure()).w + 10, 300));
    try settle();
    try expectEqual(buttons[0].widget.rect.x, buttons[2].widget.rect.x);
    try expect(buttons[0].widget.rect.y < buttons[2].widget.rect.y);
    _ = buttons[0].widget.takeFocus();
    try press(&s, window, .right, "");
    try expect(buttons[1].widget.isFocused());
    try press(&s, window, .down, "");
    try expect(buttons[3].widget.isFocused());
    try press(&s, window, .left, "");
    try expect(buttons[2].widget.isFocused());
    try press(&s, window, .up, "");
    try expect(buttons[0].widget.isFocused());
    app.setRightToLeft(true);
    try settle();
    try press(&s, window, .left, "");
    try expect(buttons[1].widget.isFocused());
    app.setRightToLeft(false);
}

test "a group with lines that scrolls, and one in a section" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 90, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .sized(200, 90), "");
    try scroll.group.widget.setStyle(.box, &flitz.boxes.none.symbol);
    scroll.area.horizontal = .never;
    const f: *flitz.FlowGroup = try .create(scroll.content, .{});
    const w = &f.group.widget;
    for (0..10) |_| _ = try sizedWidget(&f.group, 60, 20);
    try scroll.content.setLayout(layout.column(&.{fixed(f)}), .{ .border = 0 });
    try window.show();
    try settle();
    // Three beside each other would need 190, which there is not beside the scrollbar.
    const thick = flitz.Scrollbar.thickness;
    try expectEqual(200 - thick, w.rect.w);
    try expectEqual(5 * 20 + 4 * 5, w.rect.h);
    try expectEqual(w.rect.h, scroll.area.content.h);
    window.widget().resize(.sized(190, 200));
    scroll.group.widget.resize(.sized(190, 200));
    try settle();
    try expect(!scroll.area.vertical_bar.slider.widget.visible());
    try expectRect(0, 0, 190, 4 * 20 + 3 * 5, w);

    // With the scrollbar it is lower than without. It does not go on forever.
    f.group.clear();
    for ([_][2]i32{ .{ 100, 20 }, .{ 60, 50 }, .{ 60, 50 } }) |size| _ = try sizedWidget(&f.group, size[0], size[1]);
    scroll.group.widget.resize(.sized(170, 90));
    try settle();
    try settle();
    var layouts: usize = 0;
    for (0..20) |_| {
        const before = w.rect;
        try app.check();
        layouts += @intFromBool(!before.eql(w.rect) or app.damaged);
    }
    try expectEqual(0, layouts);

    // In a section in a window that has no spare room.
    const second: *flitz.Window = try .create(0, 0, "test");
    defer second.destroy();
    const section: *flitz.SectionGroup = try .create(&second.group, .{}, "Section");
    const inner: *flitz.FlowGroup = try .create(section.inside, .{});
    for (0..6) |_| _ = try sizedWidget(&inner.group, 60, 20);
    inner.least_per_line = 2;
    try section.inside.setLayout(layout.column(&.{fixed(inner)}), .{});
    try second.group.setLayout(layout.column(&.{ fixed(section), grow(layout.space) }), .{});
    try second.show();
    try settle();
    try expectEqual(3 * 20 + 2 * 5, inner.group.widget.rect.h);
    const low = second.widget().rect;
    second.widget().resize(.sized(low.w + 65, low.h));
    try settle();
    try expectEqual(2 * 20 + 5, inner.group.widget.rect.h);
    second.widget().resize(.sized(low.w + 65, second.known_limits.min_h));
    try settle();
    try expect(second.widget().rect.h < low.h);
    second.widget().resize(.sized(low.w, second.widget().rect.h));
    try settle();
    try expect(low.eql(second.widget().rect));
    try expectEqual(3 * 20 + 2 * 5, inner.group.widget.rect.h);
}

/// The next picture has all in its place, and nothing changes after it.
fn expectSettled(window: *flitz.Window) !void {
    try app.flush();
    const r = window.widget().rect;
    const pixels = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(pixels);
    try settle();
    try expectEqual(r, window.widget().rect);
    try testing.expectEqualSlices(u32, pixels, window.surface.pixels);
    try expect(!app.damaged);
}

test "a height that follows from the width is right before anything is drawn" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .{});
    for (0..6) |_| _ = try sizedWidget(&f.group, 60, 20);
    const tags: *flitz.TagInput = try .create(&window.group, .{}, "");
    tags.input.columns = 5;
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .{}, "");
    scroll.area.horizontal = .never;
    const inner: *flitz.FlowGroup = try .create(scroll.content, .{});
    for (0..9) |_| _ = try sizedWidget(&inner.group, 60, 20);
    const inner_tags: *flitz.TagInput = try .create(scroll.content, .{}, "");
    inner_tags.input.columns = 5;
    const last = try sizedWidget(scroll.content, 10, 10);
    try scroll.content.setLayout(layout.column(&.{ fixed(inner), fixed(inner_tags), fixed(last) }), .{});
    try window.group.setLayout(layout.column(&.{ fixed(f), fixed(tags), grow(scroll) }), .{});
    try window.show();
    try expectSettled(window);
    const h = window.widget().rect.h;
    for ([_]i32{ 500, 200, 290, 150, 1000, 180 }) |w| {
        window.widget().resize(.sized(w, h));
        try expectSettled(window);
        for ([_]*flitz.Widget{ &f.group.widget, &tags.group.widget, &inner.group.widget, &inner_tags.group.widget }) |v|
            try expectEqual((try v.measure()).h, v.rect.h);
    }
    var buffer: [10]u8 = undefined;
    for (0..12) |i| {
        const tag = try std.fmt.bufPrint(&buffer, "number {d}", .{i});
        try expect(try tags.add(tag));
        try expect(try inner_tags.add(tag));
        try expectSettled(window);
        try expectEqual((try tags.group.widget.measure()).h, tags.group.widget.rect.h);
        try expectEqual((try inner_tags.group.widget.measure()).h, inner_tags.group.widget.rect.h);
    }
    // One in a window that is not open yet waits for that.
    const other: *flitz.Window = try .create(130, 200, "test");
    defer other.destroy();
    const early: *flitz.FlowGroup = try .create(&other.group, .{});
    for (0..4) |_| _ = try sizedWidget(&early.group, 60, 20);
    try other.group.setLayout(layout.column(&.{ fixed(early), grow(layout.space) }), .{ .border = 0 });
    try other.widget().layout();
    try settle();
    try other.show();
    try expectSettled(other);
    try expectEqual(2 * 20 + 5, early.group.widget.rect.h);
}

test "tags beside a scrollbar that comes and goes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .sized(200, 90), "");
    try scroll.group.widget.setStyle(.box, &flitz.boxes.none.symbol);
    scroll.area.horizontal = .never;
    const tags: *flitz.TagInput = try .create(scroll.content, .{}, "");
    tags.input.columns = 5;
    for ([_][]const u8{ "one", "two", "three", "four", "five", "six", "seven" }) |tag| try expect(try tags.add(tag));
    try scroll.content.setLayout(layout.column(&.{fixed(tags)}), .{ .border = 0 });
    try window.show();
    // It ends with each size, also where the bar takes the room that makes it unnecessary.
    for (60..200) |w| for ([_]i32{ 30, 55, 80 }) |h| {
        scroll.group.widget.resize(.sized(@intCast(w), h));
        try settle();
        try expect(!app.damaged);
    };
}

test "a window is as high as its lines need from the start" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const tags: *flitz.TagInput = try .create(&window.group, .{}, "");
    tags.input.columns = 10;
    for ([_][]const u8{ "one", "two", "three", "four", "five", "six" }) |tag| try expect(try tags.add(tag));
    const wide = try sizedWidget(&window.group, 500, 10);
    try window.group.setLayout(layout.column(&.{ fixed(tags), fixed(wide) }), .{});
    try window.show();
    const h = window.widget().rect.h;
    try settle();
    try expectEqual(1, tags.height.needed);
    try expectEqual(h, window.widget().rect.h);
    try expectEqual((try window.widget().measure()).h, h);
}

const SectionTest = struct {
    s: Setup,
    window: *flitz.Window,
    section: *flitz.SectionGroup,
    field: *flitz.Input,
    loud: *flitz.Button,
    below: *flitz.Button,

    fn start(x: *SectionTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 300, "test");
        errdefer x.window.destroy();
        const g = &x.window.group;
        x.section = try .create(g, .{}, "&Section");
        x.section.group.widget.setCallback(countCall, null);
        x.field = try .create(x.section.inside, .{}, "");
        x.loud = try .createCheck(x.section.inside, .{}, "&Loud");
        try x.section.inside.setLayout(layout.column(&.{ fixed(x.field), fixed(x.loud) }), .{});
        x.below = try .create(g, .{}, "Below");
        try g.setLayout(layout.column(&.{ fixed(x.section), fixed(x.below), grow(layout.space) }), .{ .border = 0, .spacing = 0 });
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        shared.calls = 0;
    }

    fn end(x: *SectionTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn clickHeading(x: *SectionTest) !void {
        const r = x.section.heading.widget.rect;
        try single(&x.s, x.window, 40, @divTrunc(r.h, 2), .{});
    }
};

test "a section that opens and closes" {
    var x: SectionTest = undefined;
    try x.start();
    defer x.end();
    const s = x.section;
    const w = &s.group.widget;
    const h = s.heading.widget.rect.h;
    const open = try w.measure();
    try expect(s.isOpen() and s.heading.value());
    try expectRect(0, 0, 300, open.h, w);
    try expectRect(s.indent, h, 300 - s.indent, open.h - h, &s.inside.widget);
    try expectEqual(open.h, x.below.widget.rect.y);

    // What is below moves, and it does not become narrower.
    try x.clickHeading();
    try expect(!s.isOpen() and !s.heading.value());
    try expectEqual(1, shared.calls);
    try expectEqual(h, w.rect.h);
    try expectEqual(h, x.below.widget.rect.y);
    try expectEqual(open.w, (try w.measure()).w);
    try expect(!x.field.widget.reallyVisible());
    try x.clickHeading();
    try expect(s.isOpen());
    try expectEqual(2, shared.calls);
    try expectRect(0, 0, 300, open.h, w);
    try expectEqual(open.h, x.below.widget.rect.y);

    // The program does not hear about itself.
    try expect(!s.setOpen(true));
    try expect(s.setOpen(false));
    try expect(!s.setOpen(false));
    try expect(!s.heading.value());
    try expectEqual(2, shared.calls);
    try app.check();
    try expectEqual(h, x.below.widget.rect.y);
}

test "the keys for a section" {
    var x: SectionTest = undefined;
    try x.start();
    defer x.end();
    const s = x.section;
    // The arrow keys open and close it, as in a tree.
    for ([_]bool{ false, true }) |mirrored| {
        app.right_to_left = mirrored;
        defer app.right_to_left = false;
        shared.calls = 0;
        try expect(s.heading.widget.takeFocus());
        const close: flitz.event.Key = if (mirrored) .right else .left;
        const open: flitz.event.Key = if (mirrored) .left else .right;
        try press(&x.s, x.window, close, "");
        try expect(!s.isOpen());
        try press(&x.s, x.window, open, "");
        try expect(s.isOpen() and s.heading.widget.isFocused());
        try expectEqual(2, shared.calls);
        // Those are for something else.
        try hold(&x.s, x.window, close, .{ .shift = true });
        try expect(s.isOpen());
    }
    try expect(s.heading.widget.takeFocus());
    try press(&x.s, x.window, .space, " ");
    try expect(!s.isOpen());
    // The tab key goes past what is closed, and into what is open.
    try press(&x.s, x.window, .tab, "");
    try expect(x.below.widget.isFocused());
    try hold(&x.s, x.window, .tab, .{ .shift = true });
    try expect(s.heading.widget.isFocused());
    try press(&x.s, x.window, .space, " ");
    try press(&x.s, x.window, .tab, "");
    try expect(x.field.widget.isFocused());

    // Nothing in there reacts while it is closed.
    try hold(&x.s, x.window, .char('l'), .{ .alt = true });
    try expect(x.loud.value());
    _ = s.setOpen(false);
    try hold(&x.s, x.window, .char('l'), .{ .alt = true });
    try expect(x.loud.value());
    try hold(&x.s, x.window, .char('s'), .{ .alt = true });
    try expect(s.isOpen());
}

test "a section that opens in a window without spare room" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const a: *flitz.SectionGroup = try .create(&window.group, .{}, "Section");
    _ = try flitz.Widget.create(a.inside, .init(0, 0, 50, 100), "");
    const below: *flitz.Button = try .create(&window.group, .{}, "Below");
    try window.group.setLayout(layout.column(&.{ fixed(a), fixed(below) }), .{});
    _ = a.setOpen(false);
    try window.show();
    try app.check();
    const old = window.widget().rect.h;
    _ = a.setOpen(true);
    try app.check();
    try expectEqual(old + 100, window.widget().rect.h);
    try expect(below.widget.rect.bottom() < window.widget().rect.h);
    // It does not become smaller by itself.
    _ = a.setOpen(false);
    try app.check();
    try expectEqual(old + 100, window.widget().rect.h);
}

var section_order: [4]u8 = undefined;
var section_calls: usize = 0;
fn noteSection(_: *flitz.Widget, data: ?*anyopaque) void {
    const letter: *const u8 = @ptrCast(data.?);
    section_order[section_calls] = letter.*;
    section_calls += 1;
}

fn destroySection(_: *flitz.Widget, data: ?*anyopaque) void {
    const s: *flitz.SectionGroup = @ptrCast(@alignCast(data.?));
    section_calls += 1;
    s.group.widget.destroy();
}

test "the focus in a section that is closed" {
    for ([_]bool{ false, true }) |destroys| {
        var x: SectionTest = undefined;
        try x.start();
        defer x.end();
        const s = x.section;
        x.field.widget.when = .{ .release = true };
        section_calls = 0;
        if (destroys) {
            x.field.widget.setCallback(destroySection, s);
        } else {
            x.field.widget.setCallback(noteSection, @constCast(&"fs"[0]));
            s.group.widget.setCallback(noteSection, @constCast(&"fs"[1]));
        }
        try expect(x.field.widget.takeFocus());
        try typeText(&x.s, x.window, "ab");
        try expectEqual(0, section_calls);
        // The heading gets it, and the field tells first what was typed.
        try x.clickHeading();
        if (destroys) {
            // The section did not call back after that.
            try expectEqual(1, section_calls);
            try expectEqual(0, shared.calls);
            try expectEqual(2, x.window.group.children.items.len + 1);
            continue;
        }
        try expectText("fs", section_order[0..section_calls]);
        try expect(s.heading.widget.isFocused());
        // Elsewhere it stays.
        _ = s.setOpen(true);
        try expect(x.below.widget.takeFocus());
        _ = s.setOpen(false);
        try expect(x.below.widget.isFocused());
    }
}

test "sections that are placed by coordinates, and in others" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const a: *flitz.SectionGroup = try .create(&window.group, .init(0, 0, 200, 100), "One");
    _ = try flitz.Widget.create(a.inside, .init(0, 0, 50, 20), "");
    try window.show();
    try app.check();
    const h = a.heading.widget.rect.h;
    try expect(a.setOpen(false));
    try app.check();
    try expectRect(0, 0, 200, h, &a.group.widget);
    // It must not grow back with the window.
    window.widget().resize(.init(0, 0, 300, 200));
    try app.check();
    try expectRect(0, 0, 300, h, &a.group.widget);
    try expect(a.setOpen(true));
    try app.check();
    try expectRect(0, 0, 300, 100, &a.group.widget);

    // Closed from the start, inside of another one, and with something to scroll.
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 100, 200, 100), "");
    const outer: *flitz.SectionGroup = try .create(scroll.content, .{}, "Outer");
    try scroll.content.setLayout(layout.column(&.{fixed(outer)}), .{ .border = 0 });
    const inner: *flitz.SectionGroup = try .create(outer.inside, .{}, "Inner");
    try outer.inside.setLayout(layout.column(&.{fixed(inner)}), .{ .border = 0 });
    _ = try flitz.Widget.create(inner.inside, .init(0, 0, 50, 300), "");
    _ = inner.setOpen(false);
    try app.check();
    try expectEqual(2 * h, (try scroll.content.widget.measure()).h);
    _ = inner.setOpen(true);
    try app.check();
    try expectEqual(2 * h + 300, scroll.content.widget.rect.h);
    _ = outer.setOpen(false);
    try app.check();
    try expectEqual(h, (try outer.group.widget.measure()).h);
    // The inner one is as it was.
    _ = outer.setOpen(true);
    try app.check();
    try expect(inner.isOpen());
    try expectEqual(2 * h + 300, scroll.content.widget.rect.h);
}

test "dragging a scroll group with alt" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const outer: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 200, 100), "");
    // This has nothing to scroll itself.
    const inner: *flitz.ScrollGroup = try .create(outer.content, .init(0, 0, 150, 300), "");
    const button: *flitz.Button = try .create(inner.content, .init(0, 0, 50, 20), "a");
    button.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    const Drag = struct {
        fn go(setup: *Setup, win: *flitz.Window, m: flitz.event.Modifiers, x: i32, y: i32, to_y: i32) !void {
            try setup.headless.post(win, .{ .button = .{ .at = .{ .x = x, .y = y, .modifiers = m }, .button = .left, .down = true, .time_ms = 0 } });
            try setup.headless.post(win, .{ .pointer_move = .{ .x = x, .y = to_y, .modifiers = m } });
            try app.check();
        }
        fn end(setup: *Setup, win: *flitz.Window, x: i32, y: i32) !void {
            try setup.headless.post(win, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = false, .time_ms = 0 } });
            try app.check();
        }
    };
    const alt: flitz.event.Modifiers = .{ .alt = true };
    try Drag.go(&s, window, .{}, 100, 80, 50);
    try Drag.end(&s, window, 100, 50);
    try expectEqual(0, outer.area.y);
    try Drag.go(&s, window, alt, 100, 80, 50);
    try expectEqual(30, outer.area.y);
    try expectEqual(.move, outer.group.widget.cursor.?);
    // No further than there is something, and back to where it was held.
    try moveTo(&s, window, 100, -900);
    try expectEqual(200, outer.area.y);
    try moveTo(&s, window, 100, 70);
    try expectEqual(10, outer.area.y);
    try Drag.end(&s, window, 100, 70);
    try expectEqual(null, outer.group.widget.cursor);
    try moveTo(&s, window, 100, 20);
    try expectEqual(10, outer.area.y);
    // The button wants the click itself.
    try Drag.go(&s, window, alt, 10, 5, 6);
    try Drag.end(&s, window, 10, 6);
    try expectEqual(10, outer.area.y);
    try expectEqual(1, shared.calls);
    // Hidden in the middle of it.
    try Drag.go(&s, window, alt, 100, 80, 60);
    try expectEqual(30, outer.area.y);
    outer.group.widget.hide();
    try expectEqual(null, outer.group.widget.cursor);
    outer.group.widget.show();
    try Drag.end(&s, window, 100, 60);
    outer.drag_scrolls = false;
    try Drag.go(&s, window, alt, 100, 80, 60);
    try expectEqual(30, outer.area.y);
}
