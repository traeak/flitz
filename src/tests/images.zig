// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Pictures in labels and boxes, also those that move.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const press = helpers.press;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const tick = shared.tick;
const helpWindow = shared.helpWindow;
const layout = flitz.layout;

fn testPatch(edge: [4]u8, middle: [4]u8) [7 * 7 * 4]u8 {
    var out: [7 * 7 * 4]u8 = undefined;
    for (0..7) |y| {
        for (0..7) |x| {
            const on_border = x == 0 or y == 0 or x == 6 or y == 6;
            const at = if (y == 0) x else y;
            out[(y * 7 + x) * 4 ..][0..4].* = if (x == 6)
                .{ 0, 0, 0, 255 }
            else if (on_border)
                (if (at <= 2 or 5 <= at) .{ 255, 0, 0, 255 } else .{ 0, 255, 0, 255 })
            else if (x == 1 or y == 1 or x == 5 or y == 5) edge else middle;
        }
    }
    return out;
}

test "nine patch box" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var normal: flitz.NinePatch = try .init(gpa, &testPatch(.{ 1, 2, 3, 255 }, .{ 100, 110, 120, 255 }), 7, 7);
    defer normal.deinit();
    var pushed: flitz.NinePatch = try .init(gpa, &testPatch(.{ 4, 5, 6, 255 }, .{ 0, 0, 0, 0 }), 7, 7);
    defer pushed.deinit();
    try expectEqual(flitz.Insets{ .left = 2, .top = 2, .right = 1, .bottom = 1 }, normal.insets);
    try expect(normal.is_opaque and !pushed.is_opaque);
    const box: flitz.NinePatchBox = .init(.{ .normal = &normal, .pushed = &pushed });
    try expect(!box.symbol.fills_rectangle);

    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "");
    try b.widget.setStyle(.button_box, &box.symbol);
    try window.show();
    try app.check();
    const px = &window.surface;
    // The edges stay one pixel wide.
    try expectEqual(0x010203, px.at(10, 20));
    try expectEqual(0x646e78, px.at(11, 20));
    try expectEqual(0x646e78, px.at(88, 33));
    try expectEqual(0x010203, px.at(89, 34));
    try expectEqual(0xe0e0e0, px.at(90, 20));
    // Transparent parts show the window, not the previous state.
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expectEqual(0x040506, px.at(10, 20));
    try expectEqual(0xe0e0e0, px.at(50, 20));

    // Smaller than the image, down to nothing.
    for ([_]i32{ 40, 5, 4, 1, 0 }) |size| {
        b.widget.resize(.init(10, 10, size, size));
        try app.check();
    }
    try testing.expectError(error.InvalidNinePatch, flitz.NinePatch.init(gpa, &@as([16]u8, @splat(0)), 2, 2));
}

test "an image next to a label" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var source: flitz.Surface = .{};
    defer source.deinit(gpa);
    try source.resize(gpa, 16, 12);
    @memset(source.pixels, 0x00ff00);
    const bytes = try flitz.png.encode(gpa, &source);
    defer gpa.free(bytes);
    var image: flitz.ImageSymbol = try .initPng(gpa, bytes);
    defer image.deinit(gpa);

    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const alone: *flitz.Button = try .create(&window.group, .init(0, 0, 60, 40), "");
    alone.widget.image = &image.symbol;
    const above: *flitz.Button = try .create(&window.group, .init(100, 0, 80, 60), "Text");
    above.widget.image = &image.symbol;
    try window.show();
    try app.check();
    var counts: [2]u32 = .{ 0, 0 };
    var lowest: u32 = 0;
    for (0..100) |y| for (0..200) |x| if (window.surface.at(@intCast(x), @intCast(y)) == 0x00ff00) {
        counts[x / 100] += 1;
        if (100 <= x) lowest = @intCast(y);
    };
    try expectEqual([2]u32{ 16 * 12, 16 * 12 }, counts);
    // The label is below the image.
    var dark = false;
    for (lowest + 1..55) |y| for (110..170) |x| {
        if (window.surface.at(@intCast(x), @intCast(y)) & 0xff < 0x60) dark = true;
    };
    try expect(dark);
}

test "GIF and JPEG pictures in the widgets" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    // The names are wrong on purpose.
    try tmp.dir.writeFile(io, .{ .sub_path = "a.jpg", .data = @embedFile("../testdata/plain.gif") });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.gif", .data = @embedFile("../testdata/progressive.jpg") });
    try tmp.dir.writeFile(io, .{ .sub_path = "page.html", .data = "<img src=a.jpg><img src=b.gif>" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    for ([_][]const u8{ "page.html", "a.jpg", "b.gif" }, 0..) |name, i| {
        const path = try std.fs.path.join(testing.allocator, &.{ root, name });
        defer testing.allocator.free(path);
        if (i == 0) {
            try v.load(path);
            for (v.pictures) |p| try expectEqual(61, p.image().?.width);
            continue;
        }
        const p: *flitz.FilePreview = try .create(&window.group, .init(0, 0, 100, 100));
        try p.setFile(path);
        try expect(std.mem.startsWith(u8, p.info, "61 x 43"));
        try expectEqual(43, p.picture.image().?.height);
    }
    var symbol: flitz.ImageSymbol = try .init(testing.allocator, @embedFile("../testdata/420.jpg"));
    defer symbol.deinit(testing.allocator);
    try expectEqual(61, symbol.symbol.vtable.measure(&symbol.symbol, .{ .w = 0, .h = 0 }).w);
    try expectEqual(error.UnknownFormat, flitz.ImageSymbol.init(testing.allocator, "BM"));
}

test "pictures that depend on the state, and tiles" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 60, "test");
    defer window.destroy();
    var pixels: [3][4 * 4 * 4]u8 = undefined;
    for (&pixels, [_][3]u8{ .{ 255, 0, 0 }, .{ 0, 255, 0 }, .{ 0, 0, 255 } }) |*p, color|
        for (0..16) |i| {
            p[4 * i ..][0..4].* = color ++ [1]u8{255};
        };
    var images: [3]flitz.ImageSymbol = undefined;
    for (&images, &pixels) |*i, *p| i.* = .{ .image = .{ .width = 4, .height = 4, .rgba = p } };
    const picture: flitz.StateImage = .init(&images[0].symbol, &.{
        .{ .flags = .{ .state = true }, .symbol = &images[1].symbol },
        .{ .flags = .{ .inactive_r = true }, .symbol = &images[2].symbol },
    });
    try expect(picture.current(.{}) == &images[0].symbol);
    try expect(picture.current(.{ .state = true, .focused = true }) == &images[1].symbol);
    try expect(picture.current(.{ .state = true, .inactive_r = true }) == &images[2].symbol);
    try expectEqual(4, picture.symbol.measure(.{ .w = 0, .h = 0 }).w);

    const b: *flitz.Button = try .create(&window.group, .init(0, 0, 40, 40), "");
    b.widget.type = .toggle;
    b.widget.image = &picture.symbol;
    const tiles: flitz.TiledImage = .init(&images[0].symbol);
    const area: *flitz.Widget = try .create(&window.group, .init(50, 10, 30, 30), "");
    try area.setStyle(.box, &tiles.symbol);
    try window.show();
    try app.check();
    try expectEqual(0xff0000, window.surface.at(20, 20));
    _ = b.widget.setState(true);
    try app.check();
    try expectEqual(0x00ff00, window.surface.at(20, 20));
    b.widget.deactivate();
    try app.check();
    try expectEqual(0x0000ff, window.surface.at(20, 20));
    // Up to the edges, and not over them.
    for ([_][2]u32{ .{ 50, 10 }, .{ 79, 39 }, .{ 65, 25 } }) |p| try expectEqual(0xff0000, window.surface.at(p[0], p[1]));
    for ([_][2]u32{ .{ 49, 10 }, .{ 80, 39 }, .{ 65, 40 } }) |p| try expectEqual(0xe0e0e0, window.surface.at(p[0], p[1]));
}

test "a picture that moves" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const p: *flitz.Picture = try .create(&window.group, .init(10, 10, 60, 40));
    const w = &p.widget;
    w.setCallback(countCall, null);
    const Do = struct {
        /// As when the time is over.
        fn tick(picture: *flitz.Picture) !void {
            picture.widget.removeTimeout();
            _ = picture.widget.handle(.timeout);
            try app.check();
        }
        fn index(picture: *flitz.Picture) usize {
            return picture.moving.content.moving.frames.index;
        }
    };
    try expectEqual(flitz.Widget.Size{ .w = 0, .h = 0 }, try w.measure());
    try p.setBytes(@embedFile("../testdata/moving.gif"));
    try expectEqual(flitz.Widget.Size{ .w = 24, .h = 16 }, try w.measure());
    try expect(!p.is_waiting);
    shared.calls = 0;
    try window.show();
    try app.check();
    // In the middle, in its own size.
    const row = window.surface.width;
    try expectEqual(0xdc1e1e, window.surface.pixels[22 * row + 28] & 0xffffff);
    try expectEqual(window.surface.pixels[21 * row + 28], window.surface.pixels[22 * row + 27]);
    try expect(p.is_waiting);
    // By itself, after about 50 ms.
    const start = app.now();
    while (Do.index(p) == 0) try app.wait(null);
    try expect(40 * std.time.ns_per_ms < app.now() - start);
    try expectEqual(1, Do.index(p));
    // Drawing it again does not make it wait longer.
    const due = p.moving.due.?;
    w.redraw();
    try app.check();
    if (Do.index(p) == 1 and p.is_waiting) try expectEqual(due, p.moving.due.?);

    // Nothing happens while it is hidden, or if it is outside of what is seen.
    try app.check();
    w.hide();
    try Do.tick(p);
    try expect(!p.is_waiting);
    const hidden_at = Do.index(p);
    w.show();
    try app.check();
    try expect(p.is_waiting and Do.index(p) == hidden_at);
    w.resize(.init(10, 500, 60, 40));
    w.redraw();
    try app.check();
    try Do.tick(p);
    try expect(!p.is_waiting);
    w.resize(.init(10, 10, 60, 40));
    w.redraw();
    try app.check();
    try expect(p.is_waiting);

    // It stays while it is paused, but can go by hand.
    p.pause();
    try app.check();
    const paused_at = Do.index(p);
    try Do.tick(p);
    try expect(Do.index(p) == paused_at and !p.is_waiting);
    try expect(try p.step());
    try app.check();
    try expect(Do.index(p) == paused_at + 1 and !p.is_waiting);
    try p.restart();
    try p.play();
    try app.check();
    // Three times, as the file says. The last frame stays.
    for (0..2) |_| {
        for (0..6) |i| {
            try expectEqual(i, Do.index(p));
            try Do.tick(p);
        }
    }
    for (0..6) |_| try Do.tick(p);
    try expectEqual(1, shared.calls);
    try expect(p.moving.isAtEnd() and Do.index(p) == 5 and !p.is_waiting);
    w.redraw();
    try app.check();
    try expect(!p.is_waiting);
    // Again from the start.
    try p.play();
    try app.check();
    try expect(Do.index(p) == 0 and p.is_waiting);
    p.moving.repeats = .{ .times = 0 };
    for (0..6) |_| try Do.tick(p);
    try expect(p.moving.isAtEnd() and shared.calls == 2);
    p.moving.repeats = .forever;
    try p.play();
    try app.check();
    for (0..6) |_| try Do.tick(p);
    try expect(!p.moving.isAtEnd() and p.is_waiting);

    // What is behind it is seen where a frame leaves it free, and no old frame.
    const moved = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(moved);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, moved, window.surface.pixels);

    // A bad file changes nothing. One with a single frame does not move, and other files work, too.
    try testing.expectError(error.UnknownFormat, p.setBytes("nothing"));
    try testing.expectError(error.InvalidGif, p.setBytes("GIF89a"));
    try expectEqual(24, p.image().?.width);
    for ([_][]const u8{ @embedFile("../testdata/plain.gif"), @embedFile("../testdata/plain.png") }) |bytes| {
        try p.setBytes(bytes);
        try app.check();
        try expect(p.moving.content == .still and !p.is_waiting);
        try expect(!try p.step());
    }
    try p.setBytes(@embedFile("../testdata/moving.gif"));
    try app.check();
    p.clear();
    try app.check();
    try expect(p.image() == null and !p.is_waiting);
    // It may be destroyed while it waits.
    try p.setBytes(@embedFile("../testdata/moving.gif"));
    try app.check();
    try expect(p.is_waiting);
    w.destroy();
    try app.check();
}

test "pictures that move in a page and in a preview" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "moving.gif", .data = @embedFile("../testdata/moving.gif") });
    try tmp.dir.writeFile(io, .{ .sub_path = "plain.png", .data = @embedFile("../testdata/plain.png") });
    // The last one is far below.
    try tmp.dir.writeFile(io, .{
        .sub_path = "page.html",
        .data = "<body bgcolor=#ffeecc>Some text <img src=moving.gif> and <i>jfjf</i> <img src=plain.png><br>jgjg <img src=moving.gif> more<br>" ++
            "x<br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><img src=moving.gif>",
    });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    const page = try std.fs.path.join(testing.allocator, &.{ root, "page.html" });
    defer testing.allocator.free(page);
    try v.load(page);
    try app.check();
    try expectEqual(4, v.pictures.len);
    const Do = struct {
        fn index(view: *flitz.HelpView, i: usize) usize {
            return view.pictures[i].moving.content.moving.frames.index;
        }
        /// As when the time is over for these.
        fn tick(view: *flitz.HelpView, which: []const usize) !void {
            const now = app.now();
            for (view.pictures) |*p| if (p.moving.due) |*due| {
                due.* = now + std.time.ns_per_s;
            };
            for (which) |i| view.pictures[i].moving.due = now;
            _ = view.group.widget.handle(.timeout);
            try app.check();
        }
    };
    try expect(v.pictures[0].place != null and v.pictures[2].place != null and v.pictures[3].place == null);
    try expect(v.pictures[1].moving.content == .still);
    // By themselves.
    while (Do.index(v, 0) == 0) try app.wait(null);
    // Each has its own time.
    try v.pictures[0].moving.restart();
    try v.pictures[2].moving.restart();
    v.group.widget.redraw();
    try app.check();
    try Do.tick(v, &.{0});
    try expect(Do.index(v, 0) == 1 and Do.index(v, 2) == 0);
    for (0..4) |i| {
        try Do.tick(v, if (i % 2 == 0) &.{ 0, 2 } else &.{2});
        // Drawing only these looks like drawing all.
        const alone = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(alone);
        window.widget().redraw();
        try app.check();
        try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    }
    try expect(Do.index(v, 0) == 3 and Do.index(v, 2) == 4);
    // The one that cannot be seen waits until then, and then the others do.
    try expect(Do.index(v, 3) == 0 and v.pictures[3].moving.due == null);
    try press(&s, window, .end, "");
    try app.check();
    try expect(v.pictures[3].moving.due != null and v.pictures[0].place == null);
    try Do.tick(v, &.{ 0, 3 });
    try expect(Do.index(v, 0) == 3 and Do.index(v, 3) == 1);
    // Another page forgets about it.
    try v.setText("text");
    try app.check();
    try expectEqual(0, v.pictures.len);
    _ = v.group.widget.handle(.timeout);

    const p: *flitz.FilePreview = try .create(&window.group, .init(0, 0, 150, 150));
    const picture = try std.fs.path.join(testing.allocator, &.{ root, "moving.gif" });
    defer testing.allocator.free(picture);
    try p.setFile(picture);
    try app.check();
    try expect(p.is_waiting);
    while (p.picture.content.moving.frames.index == 0) try app.wait(null);
    try p.setFile(page);
    try expect(!p.is_waiting and p.picture.image() == null);
    try app.check();
    try p.setFile(picture);
    try app.check();
    p.widget.destroy();
    try app.check();
}

const moving_gif = @embedFile("../testdata/moving.gif");

/// Those in which something will be drawn again by itself.
fn windowsWaiting() usize {
    var n: usize = 0;
    for (app.windows.items) |w| n += @intFromBool(w.wakes_at != null);
    return n;
}

test "a symbol that moves, wherever it is shown" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var symbol: flitz.ImageSymbol = try .initMoving(moving_gif);
    defer symbol.deinit(testing.allocator);
    const m = symbol.moving.?;
    m.repeats = .forever;
    const other: *flitz.Window = try .create(60, 40, "other");
    defer other.destroy();
    const far: *flitz.Button = try .create(&other.group, .init(4, 4, 40, 30), "");
    far.widget.image = &symbol.symbol;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(0, 0, 40, 30), "");
    button.widget.image = &symbol.symbol;
    const tiled: flitz.TiledImage = .init(&symbol.symbol);
    const box: *flitz.Widget = try .create(&window.group, .init(50, 50, 72, 48), "");
    try box.setStyle(.box, &tiled.symbol);
    const states: flitz.StateImage = .init(&symbol.symbol, &.{});
    const browser: *flitz.Browser = try .create(&window.group, .init(0, 110, 200, 80), "");
    (try browser.add("row")).image = &states.symbol;
    try expectEqual(0, windowsWaiting());
    try window.show();
    try other.show();
    try app.check();
    const Do = struct {
        fn next(moving: *flitz.MovingImage) !void {
            const old = moving.content.moving.frames.index;
            while (moving.content.moving.frames.index == old) try app.wait(null);
            // The other window may be drawn a moment later.
            try app.check();
        }
        /// Everything looks as if it was all drawn just now.
        fn compare(w: *flitz.Window, picture: *flitz.MovingImage) !void {
            var at = picture.content.moving.frames.index;
            // It may have gone on when another window was drawn. Then this one follows now.
            for (0..100) |_| {
                for (0..2) |_| try app.check();
                if (picture.content.moving.frames.index == at) break;
                at = picture.content.moving.frames.index;
            } else return;
            const pixels = try testing.allocator.dupe(u32, w.surface.pixels);
            defer testing.allocator.free(pixels);
            w.widget().redraw();
            try w.flush();
            // Or else it was too slow for this.
            if (picture.content.moving.frames.index != at) return;
            try testing.expectEqualSlices(u32, pixels, w.surface.pixels);
        }
    };
    const start = app.now();
    try Do.next(m);
    try expect(40 * std.time.ns_per_ms < app.now() - start);
    for (0..7) |_| {
        try Do.next(m);
        try Do.compare(window, m);
        try Do.compare(other, m);
    }
    // One timeout for each window, though there are several places.
    try app.check();
    try expectEqual(2, windowsWaiting());
    // If one is drawn for another reason just when the time is over, all others still follow.
    while (!m.isDue()) {}
    const due_at = m.content.moving.frames.index;
    button.widget.redraw();
    try window.flush();
    try expect(m.content.moving.frames.index != due_at);
    try app.check();
    try Do.compare(window, m);
    try Do.compare(other, m);
    // Only what moves is drawn again.
    window.surface.pixels[199 * window.surface.width + 45] = 0x123456;
    try Do.next(m);
    try expectEqual(0x123456, window.surface.pixels[199 * window.surface.width + 45]);

    // Nothing happens where it cannot be seen.
    other.hide();
    box.hide();
    browser.group.widget.hide();
    button.widget.resize(.init(0, 500, 40, 30));
    try app.check();
    while (0 < windowsWaiting()) try app.wait(null);
    const stays = m.content.moving.frames.index;
    window.widget().redraw();
    try app.check();
    try expectEqual(0, windowsWaiting());
    try expectEqual(stays, m.content.moving.frames.index);
    button.widget.resize(.init(0, 0, 40, 30));
    window.widget().redraw();
    try app.check();
    try expectEqual(1, windowsWaiting());
    try Do.next(m);

    // One that is destroyed while it waits.
    const short: *flitz.Window = try .create(60, 40, "short");
    const third = flitz.Button.create(&short.group, .init(4, 4, 40, 30), "") catch |err| {
        short.destroy();
        return err;
    };
    third.widget.image = &symbol.symbol;
    short.show() catch |err| {
        short.destroy();
        return err;
    };
    try app.check();
    try expectEqual(2, windowsWaiting());
    short.destroy();
    for (0..3) |_| try Do.next(m);

    // At the end it stays there.
    m.repeats = .{ .times = 0 };
    try m.restart();
    while (!m.isAtEnd()) try app.wait(null);
    try app.check();
    while (0 < windowsWaiting()) try app.wait(null);
    try expectEqual(5, m.content.moving.frames.index);

    // On something that is no window it only shows the frame.
    m.repeats = .forever;
    try m.restart();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 30, 30);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    try symbol.symbol.draw(&c, .init(0, 0, 30, 30));
    try expect(m.due == null);
    // The windows may be destroyed while they wait.
    window.widget().redraw();
    try app.check();
    try expectEqual(1, windowsWaiting());
}

test "pictures by name" {
    const Shared = flitz.SharedImage;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const plain = @embedFile("../testdata/plain.png");
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = plain });
    try tmp.dir.writeFile(io, .{ .sub_path = "bad.png", .data = "nothing" });
    const root = try std.fs.path.join(testing.allocator, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    defer testing.allocator.free(root);
    Shared.directory = root;

    const a: *Shared = try .get("a.png");
    const width = a.symbol.image.width;
    // The same file, also with another name for it and after it is gone.
    try tmp.dir.deleteFile(io, "a.png");
    try expectEqual(a, try Shared.get("./a.png"));
    try expectEqual(2, a.users);
    try testing.expectError(error.FileNotFound, a.reload());
    try expectEqual(width, a.symbol.image.width);
    try testing.expectError(error.FileNotFound, Shared.get("none.png"));
    // Is tried again.
    try testing.expectError(error.UnknownFormat, Shared.get("bad.png"));
    try tmp.dir.writeFile(io, .{ .sub_path = "bad.png", .data = plain });
    (try Shared.get("bad.png")).release();

    // From the program. The bytes only matter the first time.
    const b: *Shared = try .getBytes("b", plain);
    try expectEqual(b, try Shared.getBytes("b", "nothing"));
    try expectEqual(b, try Shared.get("b"));
    try testing.expectError(error.UnknownFormat, Shared.getBytes("c", "nothing"));
    try b.reload();
    b.release();
    b.release();
    b.release();
    var buffer: [10]u8 = undefined;
    for (0..100) |i| _ = try Shared.getBytes(try std.fmt.bufPrint(&buffer, "n{d}", .{i}), plain);
    try expectEqual(a, try Shared.get("a.png"));

    // All who show it see another content.
    const window: *flitz.Window = try .create(100, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .{}, "");
    button.widget.image = &a.symbol.symbol;
    try window.group.setLayout(layout.column(&.{layout.fixed(button)}), .{ .border = 0 });
    try window.show();
    try app.check();
    const before = button.widget.rect.h;
    a.symbol.moving.?.repeats = .forever;
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = moving_gif });
    try a.reload();
    try app.check();
    try expectEqual(24, a.symbol.image.width);
    try expect(a.symbol.moving.?.repeats == .forever);
    try expect(button.widget.rect.h != before);
    try expectEqual(1, windowsWaiting());

    // With the same size only the picture is another one.
    const measured = app.restyled;
    try a.reload();
    try expectEqual(measured, app.restyled);
    try app.check();
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = plain });
    try a.reload();
    try expect(measured != app.restyled);
    try app.check();
    try expectEqual(before, button.widget.rect.h);

    // Unused ones stay while there is room, and the one that was used last the longest.
    for ([_][]const u8{ "n0", "n1", "n2" }) |name| {
        const n: *Shared = try .getBytes(name, "nothing");
        n.release();
        n.release();
    }
    (try Shared.getBytes("n0", "nothing")).release();
    const n0: *Shared = try .getBytes("n0", "nothing");
    n0.release();
    Shared.freeUnused(n0.symbol.image.rgba.len + 200);
    try expectEqual(n0, try Shared.getBytes("n0", "nothing"));
    n0.release();
    try testing.expectError(error.UnknownFormat, Shared.getBytes("n1", "nothing"));
    try testing.expectError(error.UnknownFormat, Shared.getBytes("n2", "nothing"));
    try testing.expectError(error.UnknownFormat, Shared.getBytes("b", "nothing"));
    // Those in use stay in any case.
    Shared.freeUnused(0);
    try testing.expectError(error.UnknownFormat, Shared.getBytes("n0", "nothing"));
    try expectEqual(width, a.symbol.image.width);
    _ = try Shared.getBytes("n3", "nothing");
    // With no room at all they are gone at once.
    Shared.most_unused = 0;
    (try Shared.getBytes("last", plain)).release();
    try testing.expectError(error.UnknownFormat, Shared.getBytes("last", "nothing"));
}
