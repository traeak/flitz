// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Windows, monitors, the mouse pointer, keys, pens, tooltips and what a program waits for.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const tipText = helpers.tipText;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const tick = shared.tick;
const Typist = shared.Typist;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;

test "timeouts and awake" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    shared.ticks = 0;
    try app.addTimeout(100, .{ .function = tick, .data = &s });
    try app.addTimeout(0.001, .{ .function = tick });
    while (shared.ticks < 3) try app.wait(null);
    try expect(app.hasTimeout(.{ .function = tick, .data = &s }));
    app.removeTimeout(.{ .function = tick, .data = &s });
    const thread = try std.Thread.spawn(.{}, app.awake, .{});
    thread.join();
    try app.wait(null);
    try testing.expectError(error.BackendFailed, app.wait(null));
}

test "a window inside of a window clips and gets events" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const inner: *flitz.Window = try .createInside(&window.group, .init(50, 20, 60, 50), "");
    try inner.widget().setStyle(.color, .red);
    // Sticks out on the right and at the bottom.
    const b: *flitz.Button = try .create(&inner.group, .init(30, 30, 100, 100), "");
    b.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try app.check();
    try expectEqual(0xff0000, window.surface.at(50, 20));
    try expect(window.surface.at(100, 60) != 0xff0000);
    try expectEqual(0xe0e0e0, window.surface.at(110, 60));
    try expectEqual(0xe0e0e0, window.surface.at(100, 70));
    try s.headless.click(window, 100, 60);
    try s.headless.click(window, 115, 60);
    try s.headless.click(window, 60, 30);
    try app.check();
    try expectEqual(1, shared.calls);
}

const Scene = struct {
    drawn: u32 = 0,
    closed: u32 = 0,
    pushed: u32 = 0,
    last: ?flitz.GpuView.Target = null,
    fails: bool = false,
    /// So often it has to try again.
    retries: u32 = 0,
    /// It must still be there when close() is called.
    headless: *flitz.Headless,

    fn draw(context: *anyopaque, view: *flitz.GpuView, target: flitz.GpuView.Target) app.Error!void {
        const s: *Scene = @ptrCast(@alignCast(context));
        if (0 < s.retries) {
            s.retries -= 1;
            try view.redrawAfter(0.001);
        }
        s.drawn += 1;
        s.last = target;
        if (s.fails) return error.BackendFailed;
    }
    fn close(context: *anyopaque, _: *flitz.GpuView) void {
        const s: *Scene = @ptrCast(@alignCast(context));
        s.closed += 1;
        std.debug.assert(0 < s.headless.gpu_open);
    }
    fn handle(context: *anyopaque, _: *flitz.GpuView, e: flitz.event.Event) bool {
        const s: *Scene = @ptrCast(@alignCast(context));
        if (e != .push) return false;
        s.pushed += 1;
        return true;
    }
    fn program(s: *Scene) flitz.GpuView.Program {
        return .{ .context = s, .draw = draw, .close = close, .handle = handle };
    }
};

test "a view whose picture comes from the graphics card" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.gpu = .textures;
    s.headless.gpu_color = 0x123456;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 100, 100), "");
    const v: *flitz.GpuView = try .create(scroll.content, .init(0, 0, 60, 150), "");
    var scene: Scene = .{ .headless = &s.headless };
    v.setProgram(scene.program());
    try window.show();
    try app.check();
    try expectEqual(1, scene.drawn);
    try expectEqual(60, scene.last.?.width);
    try expectEqual(150, scene.last.?.height);
    try expectEqual(0x123456, window.surface.at(30, 50));
    // What is beside it stays as it is, and scrolling does not draw the picture again.
    try expect(window.surface.at(30, 150) != 0x123456);
    scroll.area.scrollTo(0, 40);
    try app.check();
    try expectEqual(1, scene.drawn);
    try expectEqual(0x123456, window.surface.at(30, 95));
    s.headless.gpu_color = 0x654321;
    v.redraw();
    try app.check();
    try expectEqual(2, scene.drawn);
    try expectEqual(0x654321, window.surface.at(30, 50));
    try mouse(&s, window, 30, 50, true);
    try mouse(&s, window, 30, 50, false);
    try expectEqual(1, scene.pushed);
    // Only the size of the picture changes, so the program keeps what it has.
    v.widget.resize(.init(0, 0, 50, 150));
    try app.check();
    try expectEqual(3, scene.drawn);
    try expectEqual(50, scene.last.?.width);
    try expectEqual(0, scene.closed);
    try expectEqual(1, s.headless.gpu_open);
    // More pixels.
    s.headless.scale = 2;
    window.widget().redraw();
    try app.check();
    try expectEqual(100, scene.last.?.width);
    try expectEqual(0x654321, window.surface.at(60, 100));
    // One to one, not made larger.
    try expectEqual(2, v.opened.?.on.texture.pixels.scale);
    // By itself, while it is seen.
    v.every = 0.01;
    v.redraw();
    const before = scene.drawn;
    for (0..200) |_| {
        if (before + 3 <= scene.drawn) break;
        try app.wait(0.02);
    } else return error.TestUnexpectedResult;
    // Once more a bit later, without "every" or before that time is over.
    for ([_]?f64{ null, 1000 }) |every| {
        v.every = every;
        scene.retries = 2;
        const drawn = scene.drawn;
        v.redraw();
        for (0..200) |_| {
            if (drawn + 3 <= scene.drawn) break;
            try app.wait(0.02);
        } else return error.TestUnexpectedResult;
        try app.wait(0.02);
        try app.check();
        try expectEqual(drawn + 3, scene.drawn);
    }
    v.every = 0.01;
    v.redraw();
    try app.check();
    v.every = null;
    v.widget.hide();
    try app.check();
    const hidden = scene.drawn;
    try app.wait(0.03);
    try app.check();
    try expectEqual(hidden, scene.drawn);
    v.widget.show();
    // With the window the graphics card is given back, and comes again.
    window.hide();
    try expectEqual(1, scene.closed);
    try expectEqual(0, s.headless.gpu_open);
    try window.show();
    try app.check();
    try expectEqual(1, s.headless.gpu_open);
    try expect(hidden < scene.drawn);
    // The program's own mistakes come out of wait().
    scene.fails = true;
    v.redraw();
    try testing.expectError(error.BackendFailed, app.check());
    v.widget.destroy();
    try expectEqual(2, scene.closed);
    try expectEqual(0, s.headless.gpu_open);
}

test "a view with a window of its own" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.gpu = .windows;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const tabs: *flitz.TabGroup = try .create(&window.group, .init(10, 0, 180, 190));
    const page: *flitz.Group = try .create(&tabs.group, .init(0, 30, 180, 160), "One");
    const other: *flitz.Group = try .create(&tabs.group, .init(0, 30, 180, 160), "Two");
    const scroll: *flitz.ScrollGroup = try .create(page, .init(20, 10, 100, 100), "");
    const v: *flitz.GpuView = try .create(scroll.content, .init(5, 0, 60, 150), "");
    var scene: Scene = .{ .headless = &s.headless };
    v.setProgram(scene.program());
    try window.show();
    try app.check();
    const h = &s.headless;
    const top = page.widget.rect.y + 10 + scroll.area.view.y;
    const left = 10 + page.widget.rect.x + 20 + scroll.area.view.x + 5;
    try expectEqual(flitz.Rectangle.init(left, top, 60, 150), h.gpu_whole);
    try expectEqual(flitz.Rectangle.init(left, top, 60, scroll.area.view.h), h.gpu_seen);
    try expectEqual(1, scene.drawn);
    // It is cut off at the top. The system still has what was drawn, or asks for it.
    scroll.area.scrollTo(0, 40);
    try app.check();
    try expectEqual(top - 40, h.gpu_whole.y);
    try expectEqual(top, h.gpu_seen.y);
    try expectEqual(1, scene.drawn);
    v.widget.resize(.init(5, 0, 50, 150));
    try app.check();
    try expectEqual(2, scene.drawn);
    try expectEqual(50, scene.last.?.width);
    // Not over the scrollbar.
    v.widget.resize(.init(5, 0, 300, 150));
    try app.check();
    try expect(scroll.area.view.w < 100);
    try expectEqual(scroll.area.view.w - 5, h.gpu_seen.w);
    try expectEqual(300, h.gpu_whole.w);
    try expectEqual(3, scene.drawn);
    // Hidden with its page, but the program keeps it.
    tabs.setCurrent(&other.widget);
    try app.check();
    try expect(!page.widget.visible() and other.widget.visible());
    try expect(h.gpu_seen.isEmpty());
    v.redraw();
    try app.check();
    try expectEqual(3, scene.drawn);
    try expectEqual(0, scene.closed);
    // Also closed with the window if it cannot be seen.
    window.hide();
    try expectEqual(1, scene.closed);
    try expectEqual(0, h.gpu_open);
    try window.show();
    try app.check();
    try expectEqual(0, h.gpu_open);
    tabs.setCurrent(&page.widget);
    try app.check();
    try expectEqual(1, h.gpu_open);
    try expectEqual(4, scene.drawn);
    // Taken out without being destroyed.
    scroll.content.remove(&v.widget);
    window.widget().redraw();
    try app.check();
    try expectEqual(2, scene.closed);
    try expectEqual(0, h.gpu_open);
    v.widget.destroy();
}

test "a view without a graphics card shows its label" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const v: *flitz.GpuView = try .create(&window.group, .init(0, 0, 200, 100), "Nothing");
    var scene: Scene = .{ .headless = &s.headless };
    v.setProgram(scene.program());
    try window.show();
    try app.check();
    try expect(v.is_unavailable);
    try expectEqual(0, scene.drawn + scene.closed);
    // White on black, with smooth edges.
    var lightest: u32 = 0;
    for (window.surface.pixels) |p| lightest = @max(lightest, p & 0xff);
    try expect(150 < lightest);
    // As large as it says, with the box.
    v.natural = .{ .w = 90, .h = 70 };
    const size = try v.widget.measure();
    try expectEqual(90, size.w);
    try expectEqual(70, size.h);
    // Tried again for another program.
    s.headless.gpu = .textures;
    v.setProgram(scene.program());
    try app.check();
    try expectEqual(1, scene.drawn);
}

test "the mouse pointer" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const field: *flitz.Input = try .create(&window.group, .init(0, 0, 100, 20), "");
    const b: *flitz.Browser = try .create(&window.group, .init(0, 100, 300, 200), "");
    _ = try b.add("row");
    try b.setColumns(&.{ .{ .label = "A", .width = 100 }, .{ .label = "B", .width = 100 } });
    try window.show();
    try app.check();
    const cursor = &s.headless.cursor;
    try moveTo(&s, window, 200, 50);
    try expectEqual(.default, cursor.*);
    try moveTo(&s, window, 50, 10);
    try expectEqual(.insert, cursor.*);
    // It stays while the button is held.
    try mouse(&s, window, 50, 10, true);
    try moveTo(&s, window, 200, 50);
    try expectEqual(.insert, cursor.*);
    try mouse(&s, window, 200, 50, false);
    try moveTo(&s, window, 201, 50);
    try expectEqual(.default, cursor.*);
    field.widget.deactivate();
    try moveTo(&s, window, 50, 10);
    try expectEqual(.default, cursor.*);

    const y = b.group.widget.rect.y + b.heads.strip.y + 5;
    const edge = b.area.view.x + 100;
    try moveTo(&s, window, edge, y);
    try expectEqual(.we, cursor.*);
    try moveTo(&s, window, edge + 30, y);
    try expectEqual(.default, cursor.*);
    try moveTo(&s, window, edge, y);
    try mouse(&s, window, edge, y, true);
    try moveTo(&s, window, edge + 20, y + 80);
    try expectEqual(.we, cursor.*);
    try mouse(&s, window, edge + 20, y + 80, false);
    try expectEqual(.default, cursor.*);

    // Inherited, and set while nothing moves.
    window.widget().setCursor(.cross);
    try expectEqual(.cross, cursor.*);
    app.setCursor(.wait);
    try expectEqual(.wait, cursor.*);
    app.setCursor(null);
    try expectEqual(.cross, cursor.*);
    // The system may have shown another one outside.
    try s.headless.post(window, .pointer_leave);
    try app.check();
    cursor.* = .default;
    try moveTo(&s, window, 200, 50);
    try expectEqual(.cross, cursor.*);

    // One of the program's own, and then another one.
    var rgba: [16]u8 = @splat(255);
    const pictures: [2]flitz.CursorPicture = @splat(.{ .image = .{ .width = 2, .height = 2, .rgba = &rgba }, .x = 0, .y = 1 });
    for (&pictures) |*p| {
        window.widget().setCursor(.{ .picture = p });
        try expect(cursor.* == .picture and cursor.picture == p);
    }
    // Only told when it is another one.
    cursor.* = .wait;
    try moveTo(&s, window, 202, 50);
    try expectEqual(.wait, cursor.*);
    const empty: flitz.CursorPicture = .{ .image = .{ .width = 0, .height = 0, .rgba = &.{} }, .x = 0, .y = 0 };
    window.widget().setCursor(.{ .picture = &empty });
    try expectEqual(.default, cursor.*);
    window.widget().setCursor(.{ .picture = &pictures[0] });
    try expect(cursor.* == .picture);
    window.widget().setCursor(null);
    try expectEqual(.default, cursor.*);
}

test "sizes of a picture for the mouse pointer" {
    const gpa = testing.allocator;
    // Red, half of a green that cannot be seen, blue and white.
    var four = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 0, 0, 0, 255, 255, 255, 255, 255, 255 };
    const p: flitz.CursorPicture = .{ .image = .{ .width = 2, .height = 2, .rgba = &four }, .x = 1, .y = 0 };
    const same = try p.scaled(gpa, 1);
    defer same.image.deinit(gpa);
    try testing.expectEqualSlices(u8, &four, same.image.rgba);
    try expect(same.x == 1 and same.y == 0);

    const twice = try p.scaled(gpa, 2);
    defer twice.image.deinit(gpa);
    try expect(twice.image.width == 4 and twice.image.height == 4);
    // The middle of the old pixel.
    try expect(twice.x == 3 and twice.y == 1);
    for (0..4) |y| for (0..4) |x| {
        const old = four[4 * (y / 2 * 2 + x / 2) ..][0..4];
        const new = twice.image.rgba[4 * (y * 4 + x) ..][0..4];
        try expectEqual(old[3], new[3]);
        if (old[3] != 0) try testing.expectEqualSlices(u8, old, new);
    };

    // The green does not shine through.
    const sharp: flitz.CursorPicture = .{ .image = p.image, .x = 1, .y = 1, .density = 2 };
    const half = try sharp.scaled(gpa, 1);
    defer half.image.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 170, 85, 170, 191 }, half.image.rgba);
    try expect(half.x == 0 and half.y == 0);
    const middle = try sharp.scaled(gpa, 3);
    defer middle.image.deinit(gpa);
    try expectEqual(3, middle.image.width);
    try testing.expectEqualSlices(u8, four[0..4], middle.image.rgba[0..4]);
    try testing.expectEqualSlices(u8, four[12..16], middle.image.rgba[32..36]);
    try testing.expectEqualSlices(u8, &.{ 255, 0, 0 }, middle.image.rgba[4..7]);
    try expect(126 < middle.image.rgba[7] and middle.image.rgba[7] < 129);

    // Half of the pixel in the middle for each.
    var grays = [_]u8{ 0, 0, 0, 255, 90, 90, 90, 255, 255, 255, 255, 255 };
    const three: flitz.CursorPicture = .{ .image = .{ .width = 3, .height = 1, .rgba = &grays }, .x = 0, .y = 0, .density = 1.5 };
    const two = try three.scaled(gpa, 1);
    defer two.image.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 30, 30, 30, 255, 200, 200, 200, 255 }, two.image.rgba);

    // Never too large, and the shape stays.
    const wide = try gpa.alloc(u8, 1000 * 100 * 4);
    defer gpa.free(wide);
    @memset(wide, 255);
    const large: flitz.CursorPicture = .{ .image = .{ .width = 1000, .height = 100, .rgba = wide }, .x = 999, .y = 5000 };
    const smaller = try large.scaled(gpa, 3);
    defer smaller.image.deinit(gpa);
    try expect(smaller.image.width == 256 and smaller.image.height == 26);
    try expect(smaller.x == 255 and smaller.y == 25);
    for (smaller.image.rgba) |v| try expectEqual(255, v);
}

test "tooltips" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0.15;
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const g: *flitz.Group = try .create(&window.group, .init(0, 0, 200, 100), "");
    g.widget.tooltip = "group";
    const one: *flitz.Button = try .create(g, .init(0, 0, 100, 20), "one");
    one.widget.tooltip = "a@b;b";
    _ = try flitz.Button.create(g, .init(0, 40, 100, 20), "two");
    try window.show();
    try app.check();
    // Only after a while.
    try moveTo(&s, window, 10, 10);
    try expectEqual(null, flitz.Tooltip.shown());
    try app.wait(1);
    try expectText("a@b;b", tipText().?);
    const tip = flitz.Tooltip.shown().?;
    const r = tip.widget().rect;
    try expect(window.widget().rect.y + 20 <= r.y and 10 < r.w and r.w < 60);
    try expectEqual(0xffffe1, tip.surface.at(2, 2));
    // The next one at once. This has none, so that of the group is used.
    try moveTo(&s, window, 10, 50);
    try expectText("group", tipText().?);
    // A click hides it until the mouse is elsewhere.
    try mouse(&s, window, 10, 50, true);
    try expectEqual(null, flitz.Tooltip.shown());
    try mouse(&s, window, 10, 50, false);
    try moveTo(&s, window, 12, 50);
    try app.wait(0.25);
    try expectEqual(null, flitz.Tooltip.shown());
    try moveTo(&s, window, 250, 200);
    flitz.Tooltip.delay = 0;
    try moveTo(&s, window, 10, 10);
    try expect(flitz.Tooltip.shown() != null);
    // Long ones become several lines, and it stays on the screen.
    s.headless.screen_rect = .sized(320, 60);
    try moveTo(&s, window, 250, 200);
    try expectEqual(null, flitz.Tooltip.shown());
    one.widget.tooltip = "many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words";
    s.headless.screen_rect = .sized(500, 400);
    try moveTo(&s, window, 99, 19);
    const long = flitz.Tooltip.shown().?.widget().rect;
    try expect(long.w <= 407 and 30 < long.h and long.right() <= 500);
    // Taking away the widget, or the window.
    one.widget.destroy();
    try expectEqual(null, flitz.Tooltip.shown());
    try moveTo(&s, window, 10, 50);
    try expect(flitz.Tooltip.shown() != null);
    window.hide();
    try expectEqual(null, flitz.Tooltip.shown());
    try expectEqual(0, app.windows.items.len);
}

test "tooltips of parts of widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const bar: *flitz.Menu = try .create(.bar, &window.group, .init(0, 0, 300, 24), "");
    _ = try bar.add("File/Open", null, null);
    _ = try bar.add("Edit/Copy", null, null);
    bar.group.children.items[1].tooltip = "edit";
    const t: *flitz.TabGroup = try .create(&window.group, .init(0, 30, 300, 120));
    const card: *flitz.Group = try .create(&t.group, .{}, "Card");
    card.widget.tooltip = "card";
    const b: *flitz.Browser = try .create(&window.group, .init(0, 160, 300, 140), "");
    b.row_height = 20;
    b.group.widget.tooltip = "browser";
    (try b.add("a")).tooltip = "first";
    _ = try b.add("b");
    try b.setColumns(&.{.{ .label = "A", .width = 100 }});
    b.header(0).?.widget.tooltip = "header";
    try window.show();
    try app.check();
    const title = bar.barItem(1);
    try moveTo(&s, window, title.x + 5, 10);
    try expectText("edit", tipText().?);
    try moveTo(&s, window, bar.barItem(0).x + 5, 10);
    try expectEqual(null, flitz.Tooltip.shown());
    try moveTo(&s, window, 12, 42);
    try expectText("card", tipText().?);
    try moveTo(&s, window, 50, 160 + b.heads.strip.y + 5);
    try expectText("header", tipText().?);
    const top = 160 + b.area.view.y;
    try moveTo(&s, window, 50, top + 5);
    try expectText("first", tipText().?);
    try expect(window.widget().rect.y + top + 20 <= flitz.Tooltip.shown().?.widget().rect.y);
    try moveTo(&s, window, 50, top + 25);
    try expectText("browser", tipText().?);
    try press(&s, window, .escape, "");
    try expectEqual(null, flitz.Tooltip.shown());
}

fn drawHalf(c: *flitz.Canvas, r: flitz.Rectangle, _: ?*anyopaque) !void {
    shared.calls += 1;
    c.fillRect(.init(0, 0, @divTrunc(r.w, 2), r.h));
}

test "a window with a shape" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(40, 20, "test");
    defer window.destroy();
    window.setShape(.{ .draw = drawHalf });
    shared.calls = 0;
    try window.show();
    try app.check();
    const m = &s.headless.mask;
    try expectEqual(1, shared.calls);
    try expectEqual(40 * 20 / 2, std.mem.count(bool, m.pixels, &.{true}));
    try expect(m.pixels[19] and !m.pixels[20]);
    // Only drawn again when it has to be.
    window.widget().redraw();
    try app.check();
    try expectEqual(1, shared.calls);
    window.widget().resize(.init(0, 0, 60, 30));
    try app.check();
    try expectEqual(2, shared.calls);
    try expectEqual(60, m.width);
    try expect(m.pixels[29] and !m.pixels[30]);
    var rgba: [2 * 1 * 4]u8 = .{ 9, 9, 9, 0, 9, 9, 9, 255 };
    const image: flitz.png.Image = .{ .width = 2, .height = 1, .rgba = &rgba };
    window.setShape(.fromImage(&image));
    try app.check();
    try expectEqual(1, std.mem.count(bool, m.pixels, &.{true}));
    try expect(m.pixels[1]);
}

test "the state and the icon of a window" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var rgba: [3 * 2 * 4]u8 = @splat(255);
    const picture: flitz.png.Image = .{ .width = 3, .height = 2, .rgba = &rgba };
    var big: [4 * 4 * 4]u8 = @splat(255);
    const other: flitz.png.Image = .{ .width = 4, .height = 4, .rgba = &big };
    flitz.Window.default_icon = &picture;
    defer flitz.Window.default_icon = null;
    const window: *flitz.Window = try .create(100, 50, "test");
    defer window.destroy();
    window.setState(.maximized);
    try window.show();
    try expectEqual(.maximized, s.headless.state);
    try expect(s.headless.icon_size.eql(.sized(3, 2)));
    try window.setIcon(&other);
    try expect(s.headless.icon_size.eql(.sized(4, 4)));
    // It is only true when the system says so.
    window.setState(.fullscreen);
    try expectEqual(.fullscreen, s.headless.state);
    try expectEqual(.maximized, window.state);
    try s.headless.post(window, .{ .state = .fullscreen });
    try s.headless.post(window, .{ .rect = .init(0, 0, 640, 480) });
    try app.check();
    try expectEqual(.fullscreen, window.state);
    try expectEqual(640, window.surface.width);
    // One inside of another has none.
    const inside: *flitz.Window = try .createInside(&window.group, .init(0, 0, 20, 20), "");
    inside.setState(.minimized);
    try expectEqual(.normal, inside.state);
}

test "idle callbacks take turns" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const Counter = struct {
        var order: [8]u8 = undefined;
        var n: usize = 0;
        fn call(data: ?*anyopaque) void {
            const which: *const u8 = @ptrCast(data.?);
            order[n] = which.*;
            n += 1;
            // Does not call them again from here.
            app.check() catch unreachable;
            if (n == 5) app.removeIdle(.{ .function = call, .data = data });
        }
    };
    Counter.n = 0;
    const a: u8 = 'a';
    const b: u8 = 'b';
    try app.addIdle(.{ .function = Counter.call, .data = @constCast(&a) });
    try app.addIdle(.{ .function = Counter.call, .data = @constCast(&b) });
    // Would fail if it waited, as nothing ends that.
    for (0..7) |_| try app.wait(null);
    try expectText("ababa" ++ "bb", Counter.order[0..Counter.n]);
    try expect(!app.hasIdle(.{ .function = Counter.call, .data = @constCast(&a) }));
    app.removeIdle(.{ .function = Counter.call, .data = @constCast(&b) });
}

test "a part of a window is drawn again later" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var surface: flitz.Surface = .{ .scale = scale };
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, flitz.Surface.count(100, scale), flitz.Surface.count(100, scale));
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        var later: std.ArrayList(flitz.Canvas.Later) = .empty;
        defer later.deinit(testing.allocator);
        try c.drawAgain(.init(0, 0, 9, 9), 5);
        c.later = &later;
        try c.pushClip(.init(0, 0, 50, 50));
        c.translate(10, 20);
        try c.drawAgain(.init(2, 4, 100, 6), 5);
        try expectEqual(1, later.items.len);
        try expectEqual(flitz.Rectangle.init(12, 24, 38, 6), later.items[0].area);
        try c.drawAgain(.init(60, 0, 9, 9), 5);
        try c.drawAgain(.init(1, 10, 2, 2), 5);
        try c.drawAgain(.init(1, 10, 2, 2), 6);
        try expectEqual(2, later.items.len);
        try expectEqual(flitz.Rectangle.init(11, 24, 39, 8), later.items[0].area);
        try expectEqual(6, later.items[1].at);
    }
}

test "monitors, and windows that go to one of them" {
    const Monitor = flitz.Monitor;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var buffer: Monitor.Buffer = undefined;
    // One if the backend knows nothing else.
    try expectEqual(1, Monitor.list(&buffer).len);
    try expectEqual(flitz.Rectangle.sized(1920, 1080), Monitor.main().rect);
    try expectEqual(flitz.Rectangle.sized(1920, 1080), Monitor.main().work);

    // One to the left of the main one, and a higher one to the right.
    s.headless.monitors = &.{
        .{ .rect = .sized(1000, 800), .work = .init(0, 30, 1000, 770) },
        .{ .rect = .init(-600, 100, 600, 400), .work = .init(-600, 30, 5000, 5000), .scale = 2 },
        .{ .rect = .init(1100, -100, 900, 1200), .work = .init(0, 30, 1000, 770) },
    };
    const list = Monitor.list(&buffer);
    try expectEqual(3, list.len);
    // Only what is on it, and all of it if nothing is.
    try expectEqual(flitz.Rectangle.init(-600, 100, 600, 400), list[1].work);
    try expectEqual(list[2].rect, list[2].work);
    try expectEqual(2, list[1].scale);
    try expectEqual(flitz.Rectangle.init(-600, -100, 2600, 1200), Monitor.all());
    // The last one is beside all of them, and nearer to the second.
    for ([_][2]i32{ .{ 0, 0 }, .{ 999, 799 }, .{ -1, 300 }, .{ 1100, 0 }, .{ 1040, 300 }, .{ 1060, 300 }, .{ -5000, 9000 } }, [_]usize{ 0, 0, 1, 2, 0, 2, 1 }) |p, i|
        try expectEqual(list[i].rect, Monitor.at(p[0], p[1]).rect);
    try expectEqual(list[1].rect, Monitor.at(std.math.minInt(i32), 0).rect);

    // Before it is shown.
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    try window.centerOn(list[0]);
    try expect(window.placed);
    try expectEqual(flitz.Rectangle.init(400, 365, 200, 100), window.widget().rect);
    try window.setFullscreenOn(list[1]);
    try expectEqual(flitz.Rectangle.init(-400, 250, 200, 100), window.widget().rect);
    try expectEqual(.fullscreen, window.state);
    try window.show();
    try expectEqual(.fullscreen, s.headless.state);
    try s.headless.post(window, .{ .state = .fullscreen });
    try s.headless.post(window, .{ .rect = list[1].rect });
    try app.check();
    try expectEqual(list[1].rect, Monitor.of(window).rect);

    // Already there, so nothing happens. Then on another one, with the size it had when it was normal.
    s.headless.state = .normal;
    try window.setFullscreenOn(list[1]);
    try expectEqual(.normal, s.headless.state);
    // The system has to make it normal before it can be moved.
    s.headless.state = .minimized;
    try window.setFullscreenOn(list[2]);
    try expectEqual(.normal, s.headless.state);
    try expectEqual(list[1].rect, window.widget().rect);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(flitz.Rectangle.init(1450, 450, 200, 100), window.widget().rect);
    // And then to move it. First it may come back to its old place.
    for ([_]flitz.Rectangle{ .init(-400, 250, 200, 100), .init(1454, 474, 200, 100) }, [_]flitz.platform.State{ .normal, .fullscreen }) |r, state| {
        try expectEqual(.normal, s.headless.state);
        // Told twice, which means nothing.
        try s.headless.post(window, .{ .state = .normal });
        try app.check();
        try expectEqual(.normal, s.headless.state);
        try s.headless.post(window, .{ .rect = r });
        try app.check();
        try expectEqual(state, s.headless.state);
    }
    try expect(window.next_place == null);
    try s.headless.post(window, .{ .state = .fullscreen });
    try s.headless.post(window, .{ .rect = list[2].rect });
    try app.check();
    try window.centerOn(list[0]);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(.normal, s.headless.state);
    try expectEqual(flitz.Rectangle.init(400, 365, 200, 100), window.widget().rect);
    // Something else was wanted before that.
    try s.headless.post(window, .{ .state = .maximized });
    try app.check();
    try window.centerOn(list[2]);
    window.setState(.normal);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(flitz.Rectangle.init(400, 365, 200, 100), window.widget().rect);

    // Not all desktops tell that it has moved.
    try window.setFullscreenOn(list[1]);
    try expectEqual(.normal, s.headless.state);
    for (0..100) |_| {
        if (s.headless.state == .fullscreen) break;
        try app.wait(0.1);
    } else return error.TestUnexpectedResult;
    // Something else is wanted before that.
    s.headless.state = .normal;
    try window.setFullscreenOn(list[2]);
    try expect(window.next_place != null);
    try window.centerOn(list[0]);
    try expect(window.next_place == null);
    try app.wait(0.4);
    try expectEqual(.normal, s.headless.state);
    // Or it is destroyed.
    const brief: *flitz.Window = try .create(100, 100, "brief");
    try brief.show();
    try app.check();
    try brief.setFullscreenOn(list[1]);
    try expect(brief.next_place != null);
    brief.widget().destroy();
    try app.wait(0.4);
    // It may be closed meanwhile.
    s.headless.state = .normal;
    try window.setFullscreenOn(list[2]);
    try expect(window.next_place != null);
    window.hide();
    try expect(window.next_place == null);
    try app.wait(0.4);
    try expectEqual(.normal, window.state);
    try window.show();
    try app.check();

    // The user has made it larger before. One that is too large keeps its title on the monitor.
    try s.headless.post(window, .{ .rect = .init(0, 0, 700, 300) });
    try app.check();
    try window.centerOn(list[1]);
    try expectEqual(flitz.Rectangle.init(-600, 150, 700, 300), window.widget().rect);
    // If it never was normal it gets a part of the monitor, but not less than it needs.
    try s.headless.post(window, .{ .state = .maximized });
    try app.check();
    window.normal_size = null;
    window.known_limits.min_w = 500;
    try window.centerOn(list[1]);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(flitz.Rectangle.init(-550, 167, 500, 266), window.widget().rect);
    // As large as its contents if it has no size yet.
    const other: *flitz.Window = try .create(0, 0, "other");
    defer other.destroy();
    const field: *flitz.Input = try .create(&other.group, .{}, "");
    try other.group.setLayout(flitz.layout.column(&.{flitz.layout.fixed(field)}), .{});
    try other.setFullscreenOn(list[0]);
    const r = other.widget().rect;
    try expect(!r.isEmpty());
    try expect(@abs(r.centerX() - 500) <= 1 and @abs(r.centerY() - 415) <= 1);
    // Not for those inside of others.
    const inside: *flitz.Window = try .createInside(&window.group, .init(1, 2, 20, 20), "");
    try inside.setFullscreenOn(list[0]);
    try expectEqual(flitz.Rectangle.init(1, 2, 20, 20), inside.widget().rect);
}

var pressed_shortcut: ?flitz.event.Shortcut = null;
fn notePressed(_: *flitz.Widget, _: ?*anyopaque) void {
    pressed_shortcut = app.current.shortcut();
    shared.calls += 1;
}

test "names for keys" {
    const Key = flitz.event.Key;
    const Shortcut = flitz.event.Shortcut;
    var buffer: [64]u8 = undefined;
    const names = [_]struct { Key, []const u8 }{
        .{ .char('s'), "S" },               .{ .char('+'), "+" },
        .{ .char('ф'), "Ф" },
        .{ .space, "Space" },               .{ .page_up, "Page up" },
        .{ .left_shift, "Left shift" },     .{ .f1, "F1" },
        .{ .f35, "F35" },                   .{ .keypad_7, "Keypad 7" },
        .{ .keypad_add, "Keypad +" },       .{ .keypad_equal, "Keypad =" },
        .{ .keypad_enter, "Keypad enter" }, .{ .none, "" },
        .{ .char(0xa0), "0xa0" },           .{ .char(0x1f600), "\u{1f600}" },
        .{ .char(0xff21), "\u{ff21}" },     .{ @fromBackingInt(0x1008ff13), "0x1008ff13" },
    };
    for (names) |n| try std.testing.expectEqualStrings(n[1], n[0].write(&buffer));
    // What is written can be read, with and without modifiers.
    for (names) |n| if (n[0] != .none) try expectEqual(n[0], Key.parse(n[1]).?);
    for (std.meta.fieldNames(Key)) |tag| {
        const key = std.meta.stringToEnum(Key, tag).?;
        try expectEqual(if (key == .none) null else key, Key.parse(tag));
        try expectEqual(if (key == .none) null else key, Key.parse(key.write(&buffer)));
    }
    for (' '..127) |c| for (0..16) |held| {
        if (std.ascii.isUpper(@intCast(c))) continue;
        const s: Shortcut = .{ .key = .char(@intCast(c)), .shift = held & 1 != 0, .ctrl = held & 2 != 0, .alt = held & 4 != 0, .meta = held & 8 != 0 };
        try expectEqual(s, Shortcut.parse(s.write(&buffer)).?);
    };

    // Letters are small in keys and large in names.
    var small = (try std.unicode.Utf8View.init("säþąłźžŋωάήόύώςфёґß€")).iterator();
    var large = (try std.unicode.Utf8View.init("SÄÞĄŁŹŽŊΩΆΉΌΎΏςФЁҐß€")).iterator();
    while (small.nextCodepoint()) |c| {
        const start = large.i;
        _ = large.nextCodepoint().?;
        const name = large.bytes[start..large.i];
        try std.testing.expectEqualStrings(name, Key.char(c).write(&buffer));
        try expectEqual(Key.char(c), Key.parse(name).?);
    }
    try expectEqual(null, large.nextCodepoint());

    // What people write.
    const ctrl_s: Shortcut = .{ .key = .char('s'), .ctrl = true };
    for ([_][]const u8{ "Ctrl+S", "ctrl+s", "CTRL-S", " Control + s " }) |text| try expectEqual(ctrl_s, Shortcut.parse(text).?);
    const others = [_]struct { []const u8, Shortcut }{
        .{ "shift+PageUp", .{ .key = .page_up, .shift = true } },
        .{ "Alt+page_up", .{ .key = .page_up, .alt = true } },
        .{ "PgUp", .{ .key = .page_up } },
        .{ "Return", .{ .key = .enter } },
        .{ "esc", .{ .key = .escape } },
        .{ "f11", .{ .key = .f11 } },
        .{ "F", .{ .key = .char('f') } },
        .{ "Ctrl++", .{ .key = .char('+'), .ctrl = true } },
        .{ "Ctrl--", .{ .key = .char('-'), .ctrl = true } },
        .{ "Ctrl + +", .{ .key = .char('+'), .ctrl = true } },
        .{ "-", .{ .key = .char('-') } },
        .{ "Ctrl+ ", .{ .key = .space, .ctrl = true } },
        .{ "ctrl+keypad -", .{ .key = .keypad_subtract, .ctrl = true } },
        .{ "KeypadEnter", .{ .key = .keypad_enter } },
        .{ "keypad*", .{ .key = .keypad_multiply } },
        .{ "Meta+0XFF1B", .{ .key = .escape, .meta = true } },
    };
    for (others) |o| try expectEqual(o[1], Shortcut.parse(o[0]).?);
    for ([_][]const u8{ "", "  ", "Ctrl", "Ctrl+", "Ctrl+Foo", "Foo+S", "None", "F0", "F36", "ab", "Page", "Page upp", "0x", "0x0", "0xg", "0x123456789", "Keypad x", "Keypad", "\n", "\xff", "+S", "Ctrl+S+", "a\xcc" }) |text|
        try expectEqual(null, Shortcut.parse(text));

    // The one of a menu item comes from text, and works.
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 100, 24), "Save");
    button.widget.setCallback(notePressed, null);
    try button.widget.addShortcut(Shortcut.parse("Ctrl+Shift+ф").?);
    try window.show();
    try s.headless.post(window, .focus_in);
    shared.calls = 0;
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.char('ф'), ctrl);
    try expectEqual(0, shared.calls);
    try t.key(.char('ф'), .{ .ctrl = true, .shift = true, .num_lock = true });
    try expectEqual(1, shared.calls);
    try expectEqual(button.widget.shortcuts.items[0], pressed_shortcut.?);
    // Not while there is only a modifier.
    for ([_]Key{ .none, .left_ctrl, .right_meta, .caps_lock }) |key|
        try expectEqual(null, (flitz.event.State{ .key = key, .modifiers = ctrl }).shortcut());
}

fn stayBelowMouse(w: *flitz.Widget, _: ?*anyopaque) void {
    const window = w.topWindow().?.widget();
    window.resize(.init(window.rect.x, window.rect.y, window.rect.w, window.rect.h + 40));
    shared.calls += @intFromBool(app.moveMouse(app.current.x_root, app.current.y_root + 40));
}

test "moving the mouse" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 100, 24), "Down");
    button.widget.setCallback(stayBelowMouse, null);
    try window.show();
    try s.headless.post(window, .{ .rect = .init(300, 200, 200, 100) });
    shared.calls = 0;
    try s.headless.click(window, 20, 15);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(flitz.platform.Place{ .x = 320, .y = 255 }, app.mousePlace().?);
    // Where the system does not allow it.
    s.headless.mouse_place = null;
    try s.headless.click(window, 20, 15);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(null, app.mousePlace());

    // It comes to the unit that was wanted, and to its first pixel.
    for ([_]f32{ 1, 1.1, 1.25, 1.5, 1.75, 2, 2.4, 3 }) |scale| {
        const u: flitz.platform.Units = .{ .scale = scale };
        var v: i32 = -3000;
        while (v < 3000) : (v += 1) {
            const pixel = u.point(v);
            try expectEqual(v, u.pointBack(@floatFromInt(pixel)));
            try expectEqual(v - 1, u.pointBack(@floatFromInt(pixel - 1)));
        }
    }
}

var pens_seen: [8]struct { e: flitz.Event, pen: ?flitz.event.Pen, pressure: f32 } = undefined;
var pens_count: usize = 0;
fn notePen(_: *flitz.Widget, e: flitz.Event) bool {
    if (e == .push or e == .drag or e == .release or e == .move) {
        pens_seen[pens_count] = .{ .e = e, .pen = app.current.pen, .pressure = app.current.pressure() };
        pens_count += 1;
    }
    return e != .shortcut;
}

test "the pen of a tablet" {
    const Pen = flitz.event.Pen;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const w: *flitz.Widget = try .create(&window.group, .init(0, 0, 200, 100), "");
    const usual = w.vtable;
    defer w.vtable = usual;
    var noting = usual.*;
    noting.handle = notePen;
    w.vtable = &noting;
    try window.show();
    pens_count = 0;
    const soft: Pen = .{ .pressure = 0.25, .tilt_x = 10 };
    const hard: Pen = .{ .pressure = 0.75, .is_eraser = true };
    try s.headless.post(window, .{ .pointer_enter = .{ .x = 5, .y = 5 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 5, .pen = soft }, .button = .left, .down = true, .time_ms = 0 } });
    // It does not have to move.
    try s.headless.post(window, .{ .pointer_move = .{ .x = 5, .y = 5, .pen = hard } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 5, .pen = .{} }, .button = .left, .down = false, .time_ms = 9 } });
    // And now the mouse.
    try s.headless.click(window, 8, 8);
    try app.check();
    try expectEqual(6, pens_count);
    for ([_]struct { flitz.Event, ?Pen, f32 }{ .{ .push, soft, 0.25 }, .{ .drag, hard, 0.75 }, .{ .release, .{}, 0 }, .{ .move, null, 0 }, .{ .push, null, 1 }, .{ .release, null, 0 } }, pens_seen[0..6]) |wanted, seen| {
        try expectEqual(wanted[0], seen.e);
        try expectEqual(wanted[1], seen.pen);
        try expectEqual(wanted[2], seen.pressure);
    }
}

const Handles = struct {
    var got: [10]u8 = undefined;
    var length: usize = 0;
    var ended = false;
    var writes: usize = 0;

    fn start() void {
        length = 0;
        ended = false;
        writes = 0;
    }
    fn read(handle: std.posix.fd_t, data: ?*anyopaque) void {
        const f: std.Io.File = .{ .handle = handle, .flags = .{ .nonblocking = data != null } };
        const n = f.readStreaming(testing.io, &.{got[length..]}) catch 0;
        length += n;
        if (n != 0) return;
        ended = true;
        app.removeFile(handle, .{ .read = true });
    }
    fn write(handle: std.posix.fd_t, _: ?*anyopaque) void {
        writes += 1;
        app.removeFile(handle, .{ .write = true });
    }
};

test "watching sockets" {
    // Wine cannot do this with sockets of Zig, see the next one.
    if (@import("builtin").os.tag == .windows and kernel32.isWine()) return error.SkipZigTest;
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var address: std.Io.net.IpAddress = try .parse("127.0.0.1", 0);
    var server = address.listen(io, .{}) catch return error.SkipZigTest;
    defer server.deinit(io);
    shared.calls = 0;
    const Coming = struct {
        fn come(_: std.posix.fd_t, _: ?*anyopaque) void {
            shared.calls += 1;
        }
    };
    try app.addFile(server.socket.handle, .{ .read = true }, .{ .function = Coming.come });
    try app.wait(0.001);
    try expectEqual(0, shared.calls);
    const near = try server.socket.address.connect(io, .{ .mode = .stream });
    defer near.close(io);
    try app.wait(1);
    try expect(0 < shared.calls);
    app.removeFile(server.socket.handle, .{ .read = true });
    const far = try server.accept(io);

    Handles.start();
    try app.addFile(near.socket.handle, .{ .read = true }, .{ .function = Coming.come });
    shared.calls = 0;
    try app.addFile(near.socket.handle, .{ .write = true }, .{ .function = Handles.write });
    try app.wait(1);
    try app.wait(0.001);
    try expectEqual(1, Handles.writes);
    try expectEqual(0, shared.calls);
    var writer = far.writer(io, &.{});
    try writer.interface.writeAll("abc");
    try app.wait(1);
    try expect(0 < shared.calls);
    var buffer: [10]u8 = undefined;
    var reader = near.reader(io, &buffer);
    try expectText("abc", try reader.interface.take(3));
    shared.calls = 0;
    try app.wait(0.001);
    try expectEqual(0, shared.calls);
    // The other end is gone.
    far.close(io);
    try app.wait(1);
    try expect(0 < shared.calls);
    app.removeFile(near.socket.handle, .{ .read = true });
}

const kernel32 = struct {
    extern "kernel32" fn CreatePipe(read: *std.posix.fd_t, write: *std.posix.fd_t, security: ?*anyopaque, size: u32) callconv(.winapi) i32;
    extern "kernel32" fn AllocConsole() callconv(.winapi) i32;
    extern "kernel32" fn FreeConsole() callconv(.winapi) i32;
    extern "kernel32" fn GetModuleHandleW(name: [*:0]const u16) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetProcAddress(module: ?*anyopaque, name: [*:0]const u8) callconv(.winapi) ?*anyopaque;

    /// It says that all of a pipe is free, whatever is in it.
    fn isWine() bool {
        return GetProcAddress(GetModuleHandleW(std.unicode.utf8ToUtf16LeStringLiteral("ntdll.dll")), "wine_get_version") != null;
    }
    fn openConsole() std.posix.fd_t {
        return CreateFileW(std.unicode.utf8ToUtf16LeStringLiteral("CONIN$"), 0xc0000000, 3, null, 3, 0, null);
    }
    extern "kernel32" fn CreateFileW(name: [*:0]const u16, access: u32, share: u32, security: ?*anyopaque, how: u32, flags: u32, template: ?*anyopaque) callconv(.winapi) std.posix.fd_t;
    extern "kernel32" fn WriteConsoleInputW(console: std.posix.fd_t, records: [*]const [5]u32, count: u32, written: *u32) callconv(.winapi) i32;
    extern "kernel32" fn GetConsoleMode(console: std.posix.fd_t, mode: *u32) callconv(.winapi) i32;
    extern "kernel32" fn FlushConsoleInputBuffer(console: std.posix.fd_t) callconv(.winapi) i32;
    extern "kernel32" fn SetConsoleMode(console: std.posix.fd_t, mode: u32) callconv(.winapi) i32;
};

test "watching handles on Windows" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var from: std.posix.fd_t = undefined;
    var to: std.posix.fd_t = undefined;
    try expect(kernel32.CreatePipe(&from, &to, null, 100) != 0);
    const far: std.Io.File = .{ .handle = to, .flags = .{ .nonblocking = false } };
    Handles.start();
    try app.addFile(from, .{ .read = true }, .{ .function = Handles.read });
    try app.addFile(to, .{ .write = true }, .{ .function = Handles.write });
    for (0..2) |_| try app.wait(0.001);
    try expectEqual(1, Handles.writes);
    try expectEqual(0, Handles.length);
    try far.writeStreamingAll(io, "abc");
    try app.wait(1);
    try expectText("abc", Handles.got[0..Handles.length]);
    // A full one has no room until something is read.
    app.removeFile(from, .{ .read = true });
    try far.writeStreamingAll(io, &@as([100]u8, @splat('x')));
    try app.addFile(to, .{ .write = true }, .{ .function = Handles.write });
    for (0..2) |_| try app.wait(0.001);
    if (!kernel32.isWine()) try expectEqual(1, Handles.writes);
    const near: std.Io.File = .{ .handle = from, .flags = .{ .nonblocking = false } };
    var buffer: [100]u8 = undefined;
    try expectEqual(100, try near.readStreaming(io, &.{&buffer}));
    try app.wait(1);
    try expectEqual(2, Handles.writes);
    // The end, and then a handle that is closed.
    try app.addFile(from, .{ .read = true }, .{ .function = Handles.read });
    far.close(io);
    try app.wait(1);
    try expect(Handles.ended);
    try app.addFile(from, .{ .read = true }, .{ .function = Handles.read });
    near.close(io);
    Handles.ended = false;
    for (0..2) |_| try app.wait(0.001);
    try expect(!Handles.ended);

    // Files are always ready.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "a", .data = "file" });
    const on_disk = try tmp.dir.openFile(io, "a", .{});
    defer on_disk.close(io);
    Handles.start();
    try app.addFile(on_disk.handle, .{ .read = true }, .{ .function = Handles.read });
    for (0..3) |_| try app.wait(0.01);
    try expectText("file", Handles.got[0..Handles.length]);
    try expect(Handles.ended);
}

const winsock = struct {
    const Socket = std.posix.fd_t;
    extern "ws2_32" fn WSAStartup(version: u16, data: *[512]u8) callconv(.winapi) i32;
    extern "ws2_32" fn socket(family: i32, kind: i32, protocol: i32) callconv(.winapi) Socket;
    extern "ws2_32" fn bind(s: Socket, address: *const [16]u8, length: i32) callconv(.winapi) i32;
    extern "ws2_32" fn getsockname(s: Socket, address: *[16]u8, length: *i32) callconv(.winapi) i32;
    extern "ws2_32" fn listen(s: Socket, count: i32) callconv(.winapi) i32;
    extern "ws2_32" fn connect(s: Socket, address: *const [16]u8, length: i32) callconv(.winapi) i32;
    extern "ws2_32" fn accept(s: Socket, address: ?*[16]u8, length: ?*i32) callconv(.winapi) Socket;
    extern "ws2_32" fn send(s: Socket, data: [*]const u8, length: i32, flags: i32) callconv(.winapi) i32;
    extern "ws2_32" fn recv(s: Socket, data: [*]u8, length: i32, flags: i32) callconv(.winapi) i32;
    extern "ws2_32" fn closesocket(s: Socket) callconv(.winapi) i32;
};

test "watching sockets of Winsock" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const look = @import("../windows_files.zig").look;
    const both: app.FileEvents = .{ .read = true, .write = true };
    var data: [512]u8 = undefined;
    try expectEqual(0, winsock.WSAStartup(0x202, &data));
    // 127.0.0.1, and any port.
    var address: [16]u8 = @splat(0);
    address[0] = 2;
    address[4..8].* = .{ 127, 0, 0, 1 };
    var length: i32 = address.len;
    const server = winsock.socket(2, 1, 6);
    try expectEqual(0, winsock.bind(server, &address, length));
    try expectEqual(0, winsock.listen(server, 5));
    try expectEqual(0, winsock.getsockname(server, &address, &length));
    try expectEqual(app.FileEvents{}, look(server, both).?);
    const near = winsock.socket(2, 1, 6);
    try expectEqual(0, winsock.connect(near, &address, length));
    try expect(look(server, both).?.read);
    const far = winsock.accept(server, null, null);
    try expectEqual(app.FileEvents{ .write = true }, look(near, both).?);
    try expectEqual(app.FileEvents{}, look(near, .{ .read = true }).?);

    const Coming = struct {
        fn come(_: std.posix.fd_t, _: ?*anyopaque) void {
            shared.calls += 1;
        }
    };
    shared.calls = 0;
    try app.addFile(near, .{ .read = true }, .{ .function = Coming.come });
    try app.wait(0.001);
    try expectEqual(0, shared.calls);
    try expectEqual(3, winsock.send(far, "abc", 3, 0));
    try app.wait(1);
    try expect(0 < shared.calls);
    try expectEqual(both, look(near, both).?);
    try expectEqual(3, winsock.recv(near, &data, data.len, 0));
    shared.calls = 0;
    try app.wait(0.001);
    try expectEqual(0, shared.calls);
    try expectEqual(0, winsock.closesocket(far));
    try app.wait(1);
    try expect(0 < shared.calls);
    try expectEqual(0, winsock.recv(near, &data, data.len, 0));
    try expectEqual(0, winsock.closesocket(near));
    try expectEqual(null, look(near, both));
    // It is not asked again.
    shared.calls = 0;
    for (0..2) |_| try app.wait(0.001);
    try expectEqual(0, shared.calls);
    try expectEqual(0, winsock.closesocket(server));
}

test "watching a console" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var console = kernel32.openConsole();
    if (console == std.os.windows.INVALID_HANDLE_VALUE) {
        _ = kernel32.FreeConsole();
        _ = kernel32.AllocConsole();
        console = kernel32.openConsole();
    }
    if (console == std.os.windows.INVALID_HANDLE_VALUE) return error.SkipZigTest;
    defer std.os.windows.CloseHandle(console);
    // It may be the one that the tests were started in.
    var old: u32 = 0;
    try expect(kernel32.GetConsoleMode(console, &old) != 0);
    defer _ = kernel32.SetConsoleMode(console, old);
    defer _ = kernel32.FlushConsoleInputBuffer(console);
    // Lines, without showing them.
    try expect(kernel32.SetConsoleMode(console, 3) != 0);
    const Typed = struct {
        fn send(to: std.posix.fd_t, char: u16) !void {
            // Down and up: the kind, down, how often and the key, scan code and character, state.
            const key = 1 | @as(u32, std.ascii.toUpper(@intCast(char))) << 16;
            const records = [2][5]u32{ .{ 1, 1, key, @as(u32, char) << 16, 0 }, .{ 1, 0, key, @as(u32, char) << 16, 0 } };
            var written: u32 = 0;
            try expect(kernel32.WriteConsoleInputW(to, &records, 2, &written) != 0);
        }
    };
    Handles.start();
    try app.addFile(console, .{ .read = true }, .{ .function = Handles.read });
    for ("ab") |char| try Typed.send(console, char);
    for (0..2) |_| try app.wait(0.001);
    try expectEqual(0, Handles.length);
    try Typed.send(console, '\r');
    try app.wait(1);
    try expectText("ab\r\n", Handles.got[0..Handles.length]);
    // A long one still waits for the enter key.
    app.removeFile(console, .{ .read = true });
    for (0..400) |_| try Typed.send(console, 'x');
    try expectEqual(app.FileEvents{}, @import("../windows_files.zig").look(console, .{ .read = true }).?);
    try Typed.send(console, '\r');
    try expect(@import("../windows_files.zig").look(console, .{ .read = true }).?.read);
    try expect(kernel32.FlushConsoleInputBuffer(console) != 0);
    try app.addFile(console, .{ .read = true }, .{ .function = Handles.read });
    // Without lines each letter counts.
    try expect(kernel32.SetConsoleMode(console, 0) != 0);
    try Typed.send(console, 'c');
    try app.wait(1);
    try expectText("ab\r\nc", Handles.got[0..Handles.length]);
}
