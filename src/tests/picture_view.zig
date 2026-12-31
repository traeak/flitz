// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Looking at a picture, and turning and marking it.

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
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const PixelTurn = flitz.image.Turn;

/// Each pixel says where it is.
fn placesPicture(width: u32, height: u32) !flitz.image.Image {
    const rgba = try app.gpa.alloc(u8, 4 * width * height);
    for (0..width * height) |i| rgba[4 * i ..][0..4].* = .{ @truncate(i % width), @truncate(i / width), 77, 255 };
    return .{ .width = width, .height = height, .rgba = rgba };
}

/// The place of the picture that is at a place of the widget.
fn placeIn(v: *const flitz.PictureView, x: i32, y: i32) [2]f64 {
    const a = &v.area;
    const i = v.image().?;
    const left = @max(0, @divFloor(a.view.w - @as(i32, @intFromFloat(@round(@as(f64, @floatFromInt(i.width)) * v.zoom))), 2));
    const top = @max(0, @divFloor(a.view.h - @as(i32, @intFromFloat(@round(@as(f64, @floatFromInt(i.height)) * v.zoom))), 2));
    return .{ @as(f64, @floatFromInt(x - a.view.x - left + a.x)) / v.zoom, @as(f64, @floatFromInt(y - a.view.y - top + a.y)) / v.zoom };
}

fn zoomWheel(s: *Setup, window: *flitz.Window, x: i32, y: i32, dy: f32) !void {
    try s.headless.post(window, .{ .wheel = .{ .at = .{ .x = x, .y = y, .modifiers = .{ .ctrl = true } }, .dx = 0, .dy = dy } });
    try app.check();
}

fn destroyView(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *flitz.PictureView = @ptrCast(@alignCast(data.?));
    v.group.widget.destroy();
}

test "looking at a picture" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
    v.group.widget.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Nothing is there yet.
    try zoomWheel(&s, window, 50, 30, -1);
    try press(&s, window, .char('+'), "+");
    v.setImage(try placesPicture(200, 100));
    try app.check();
    try expectEqual(0, shared.calls);
    const a = &v.area;
    const across = &a.horizontal_bar.slider.widget;
    try expectEqual(flitz.Rectangle.init(2, 2, 100, 60), a.view);
    try expectEqual(0.5, v.zoom);
    try expect(!across.visible());
    // In the middle, with what is behind it above and below.
    const back = flitz.PictureView.default_style.get(.color).pixel();
    try expectEqual(back, window.surface.at(50, 6));
    try expect(window.surface.at(50, 7) != back and window.surface.at(50, 56) != back);
    try expectEqual(back, window.surface.at(50, 57));
    // Without a size of its own it is as large as the picture, or as default_view.
    try expectEqual(flitz.Widget.Size{ .w = 204, .h = 104 }, try v.group.widget.measure());
    v.group.widget.resize(.init(0, 0, 54, 64));
    try app.check();
    try expectEqual(0.25, v.zoom);
    v.group.widget.resize(.init(0, 0, 104, 64));
    try app.check();

    // The wheel, at a place that stays where it is. It stops at 1 on the way.
    var here = placeIn(v, 30, 25);
    for ([_]f64{ 0.625, 0.78125, 0.9765625, 1, 1.25 }, 1..) |zoom, n| {
        try zoomWheel(&s, window, 30, 25, -1);
        try expectEqual(n, shared.calls);
        try testing.expectApproxEqAbs(zoom, v.zoom, 1e-9);
        const now = placeIn(v, 30, 25);
        // What fits is in the middle instead.
        if (a.view.w < a.content.w) try testing.expectApproxEqAbs(here[0], now[0], 1.7);
    }
    try expect(!v.fits and across.visible());
    try v.setZoom(8);
    try app.check();
    try expectEqual(5, shared.calls);
    // Now the pixels are blocks.
    for ([_][2]i32{ .{ 10, 10 }, .{ 30, 25 }, .{ 77, 40 } }) |at| {
        here = placeIn(v, at[0], at[1]);
        const color: flitz.Color = .rgb(@intFromFloat(here[0]), @intFromFloat(here[1]), 77);
        try expectEqual(color.pixel(), window.surface.at(@intCast(at[0]), @intCast(at[1])));
    }
    here = placeIn(v, 77, 40);
    try zoomWheel(&s, window, 77, 40, -2);
    try expectEqual(12.5, v.zoom);
    const now = placeIn(v, 77, 40);
    for (here, now) |before, after| try testing.expectApproxEqAbs(before, after, 0.05);
    // Without ctrl it scrolls, and dragging moves it.
    const top = a.y;
    try wheel(&s, window, 50, 30, 1);
    try expect(top < a.y);
    here = placeIn(v, 60, 30);
    app.current.is_click = false;
    try mouse(&s, window, 60, 30, true);
    try expectEqual(.move, v.group.widget.cursor.?);
    try moveTo(&s, window, 41, 38);
    try expectEqual(here, placeIn(v, 41, 38));
    try mouse(&s, window, 41, 38, false);
    try expectEqual(null, v.group.widget.cursor);
    // No further than its edge.
    app.current.is_click = false;
    try mouse(&s, window, 10, 10, true);
    try moveTo(&s, window, 30000, 30000);
    try mouse(&s, window, 30000, 30000, false);
    try expectEqual(.{ 0, 0 }, .{ a.x, a.y });

    // A double click shows all of it, and another one its own size.
    shared.calls = 0;
    try single(&s, window, 40, 30, .{});
    try expectEqual(0, shared.calls);
    try s.headless.click(window, 40, 30);
    try app.check();
    try expect(v.fits and v.zoom == 0.5 and shared.calls == 1);
    here = placeIn(v, 40, 30);
    try single(&s, window, 40, 30, .{});
    try s.headless.click(window, 40, 30);
    try app.check();
    try expect(!v.fits and v.zoom == 1 and shared.calls == 2);
    try expectEqual(here, placeIn(v, 40, 30));
    // The keys.
    const other: *flitz.Button = try .create(&window.group, .init(120, 0, 60, 30), "Other");
    try app.check();
    try expect(v.group.widget.takeFocus());
    try press(&s, window, .end, "");
    try expectEqual(a.content.h - a.view.h, a.y);
    try press(&s, window, .home, "");
    try expectEqual(0, a.y);
    const x = a.x;
    try press(&s, window, .right, "");
    try expect(x < a.x);
    try press(&s, window, .char('-'), "-");
    try expectEqual(0.8, v.zoom);
    try press(&s, window, .keypad_add, "+");
    try press(&s, window, .char('+'), "+");
    try expectEqual(1.25, v.zoom);
    try press(&s, window, .char('1'), "1");
    try expectEqual(1, v.zoom);
    try press(&s, window, .char('0'), "0");
    try expect(v.fits and v.zoom == 0.5 and shared.calls == 7);
    try press(&s, window, .char('0'), "0");
    try expectEqual(7, shared.calls);
    // There is nothing to scroll, so it moves the focus.
    try press(&s, window, .right, "");
    try expect(other.widget.isFocused());

    // The limits.
    for ([_]f64{ 1e300, std.math.inf(f64) }) |zoom| {
        try v.setZoom(zoom);
        try app.check();
        try expectEqual(32, v.zoom);
    }
    for ([_]f64{ 0, -3, 1e-300 }) |zoom| {
        try v.setZoom(zoom);
        try app.check();
        try expectEqual(1.0 / 32.0, v.zoom);
    }
    v.setImage(try placesPicture(5000, 1));
    v.most_zoom = 1e9;
    try v.setZoom(1e9);
    try app.check();
    try v.setZoom(std.math.nan(f64));
    try app.check();
    try expectEqual(1, v.zoom);
    v.setImage(.{ .width = 0, .height = 0, .rgba = &.{} });
    try app.check();
    v.clear();
    try app.check();
    try testing.expectError(error.UnknownFormat, v.setBytes("nothing"));
    // This may destroy it.
    v.setImage(try placesPicture(20, 20));
    v.group.widget.setCallback(destroyView, v);
    try app.check();
    try zoomWheel(&s, window, 50, 30, -1);
    try expectEqual(1, window.group.children.items.len);
}

test "the pixels of a picture on a screen with more of them" {
    for ([_]f32{ 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(104, 64, "test");
        defer window.destroy();
        const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
        v.setImage(try placesPicture(200, 100));
        try window.show();
        try v.setZoom(4);
        v.area.scrollTo(37, 21);
        try app.check();
        // The middle of each block. Its edges may be rounded to either side.
        for (0..14) |j| for (0..24) |i| {
            const x = 4 * @as(i32, @intCast(i + 10)) + 2 - v.area.x + 2;
            const y = 4 * @as(i32, @intCast(j + 6)) + 2 - v.area.y + 2;
            if (v.area.view.right() - 2 <= x or v.area.view.bottom() - 2 <= y) continue;
            const color: flitz.Color = .rgb(@intCast(i + 10), @intCast(j + 6), 77);
            try expectEqual(color.pixel(), window.surface.at(@intFromFloat(@as(f32, @floatFromInt(x)) * scale), @intFromFloat(@as(f32, @floatFromInt(y)) * scale)));
        };
    }
}

test "a picture much smaller than it is, and one that moves" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(104, 104, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 104), "");
    // Every eighth line is white, and all lines count.
    const side = 800;
    const rgba = try app.gpa.alloc(u8, 4 * side * side);
    for (0..side * side) |i| rgba[4 * i ..][0..4].* = if (i / side % 8 == 3) .{ 255, 255, 255, 255 } else .{ 0, 0, 0, 255 };
    v.setImage(.{ .width = side, .height = side, .rgba = rgba });
    try window.show();
    try app.check();
    try expectEqual(0.125, v.zoom);
    for ([_]u32{ 2, 50, 101 }) |y| for ([_]u32{ 2, 50, 101 }) |x| try expectEqual(0x202020, window.surface.at(x, y) & 0xffffff);
    try expectEqual(3, v.reduced.level);
    // Scrolling does not do that again.
    try v.setZoom(0.25);
    try app.check();
    const kept = v.reduced.image.?.rgba.ptr;
    v.area.scrollBy(20, 20);
    try app.check();
    try expectEqual(kept, v.reduced.image.?.rgba.ptr);
    // What is transparent has no color.
    const glass = try app.gpa.alloc(u8, 4 * side * side);
    for (0..side * side) |i| glass[4 * i ..][0..4].* = if (i % 2 == 0) .{ 255, 255, 255, 255 } else .{ 0, 0, 0, 0 };
    v.setImage(.{ .width = side, .height = side, .rgba = glass });
    v.fit();
    try app.check();
    const behind: u32 = flitz.PictureView.default_style.get(.color).pixel() & 0xff;
    try testing.expectApproxEqAbs(@as(f32, @floatFromInt(255 + behind)) / 2, @as(f32, @floatFromInt(window.surface.at(50, 50) & 0xff)), 1.5);

    try v.setBytes(@embedFile("../testdata/moving.gif"));
    try app.check();
    // Also from a copy with less pixels.
    for ([_]f64{ 1, 0.5 }) |zoom| {
        try v.setZoom(zoom);
        try app.check();
        try expectEqual(zoom != 1, v.reduced.image != null);
        const first = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(first);
        var left: usize = 200;
        while (std.mem.eql(u32, first, window.surface.pixels)) : (left -= 1) {
            try expect(0 < left);
            _ = try app.wait(0.02);
        }
    }
    // Not while it is hidden.
    v.group.widget.hide();
    _ = try app.wait(0.3);
    const shown = try testing.allocator.dupe(u8, v.image().?.rgba);
    defer testing.allocator.free(shown);
    for (0..20) |_| {
        _ = try app.wait(0.05);
        try testing.expectEqualSlices(u8, shown, v.image().?.rgba);
    }
}

test "a picture that gets its size before the window is seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .{}, "");
    v.setImage(try placesPicture(200, 100));
    try v.setZoom(2);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(v)}), .{});
    try window.show();
    try app.check();
    try expect(v.zoom == 2 and !v.fits);
    try expectEqual(flitz.Widget.Size{ .w = 400, .h = 200 }, v.area.content);
    try expect(100 < v.area.view.w and 0 <= v.area.x and v.area.x <= 400 - v.area.view.w and 0 <= v.area.y and v.area.y <= 200 - v.area.view.h);
    // Known at once.
    v.fit();
    try expect(v.fits and v.zoom <= 1);
    const zoom = v.zoom;
    try app.check();
    try expectEqual(zoom, v.zoom);
    // Dragging gives back the cursor that the program has set.
    try v.setZoom(8);
    v.group.widget.setCursor(.cross);
    try app.check();
    app.current.is_click = false;
    try mouse(&s, window, 60, 30, true);
    try expectEqual(.move, v.group.widget.cursor.?);
    try mouse(&s, window, 60, 30, false);
    try expectEqual(.cross, v.group.widget.cursor.?);
}

test "turning the pixels of a picture" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 2, 3 }, .{ 5, 4 }, .{ 1, 7 }, .{ 1, 1 } }) |size| {
        const w: f64 = @floatFromInt(size[0]);
        const h: f64 = @floatFromInt(size[1]);
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const one = try placesPicture(size[0], size[1]);
        defer one.deinit(gpa);
        for (std.enums.values(PixelTurn)) |first| {
            const a = try one.turned(gpa, first);
            defer a.deinit(gpa);
            // Points go where the pixels go.
            for (0..size[1]) |y| for (0..size[0]) |x| {
                const p = first.point(@as(f64, @floatFromInt(x)) + 0.5, @as(f64, @floatFromInt(y)) + 0.5, w, h);
                const at = @as(usize, @intFromFloat(p[1])) * a.width + @as(usize, @intFromFloat(p[0]));
                try expectEqual([2]u8{ @intCast(x), @intCast(y) }, a.rgba[4 * at ..][0..2].*);
            };
            for (std.enums.values(PixelTurn)) |second| {
                const b = try a.turned(gpa, second);
                defer b.deinit(gpa);
                const both = try one.turned(gpa, first.then(second));
                defer both.deinit(gpa);
                try expectEqual(b.width, both.width);
                try testing.expectEqualSlices(u8, b.rgba, both.rgba);
            }
        }
        try expectEqual(PixelTurn.half, PixelTurn.right.then(.right));
        try expectEqual(PixelTurn.none, PixelTurn.right.then(.left));
        const part = try one.cropped(gpa, .init(@intCast(size[0] - 1), @intCast(size[1] - 1), 1, 1));
        defer part.deinit(gpa);
        try expectEqual([2]u8{ @intCast(size[0] - 1), @intCast(size[1] - 1) }, part.rgba[0..2].*);
    }
}

test "turning what a view shows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
    const w = &v.group.widget;
    w.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try v.turn(.right);
    try expect(w.takeFocus());
    try press(&s, window, .char('r'), "r");
    try expectEqual(0, shared.calls);
    v.setImage(try placesPicture(200, 100));
    try app.check();
    // All of it is seen, so it gets another size.
    try expectEqual(0.5, v.zoom);
    v.mark(.init(10, 20, 30, 5));
    try press(&s, window, .char('r'), "r");
    try expect(v.reason == .turned and shared.calls == 1);
    try expectEqual(0.3, v.zoom);
    try expectEqual(100, v.image().?.width);
    try expectEqual(flitz.Rectangle.init(75, 10, 5, 30), v.marked.?);
    try hold(&s, window, .char('r'), .{ .shift = true });
    try expectEqual(0.5, v.zoom);
    try expectEqual(flitz.Rectangle.init(10, 20, 30, 5), v.marked.?);
    v.mark(null);

    // The same place is in the middle, in all sizes. The two ways of drawing show the same as for a picture that was made so.
    for ([_]f64{ 0.3, 0.7, 1, 2, 8 }) |zoom| for (std.enums.values(PixelTurn)) |t| {
        v.setImage(try placesPicture(200, 100));
        try v.setZoom(zoom);
        v.area.scrollBy(23, 9);
        try app.check();
        const at = [2]i32{ v.area.view.centerX(), v.area.view.centerY() };
        const before = placeIn(v, at[0], at[1]);
        // It keeps one with less pixels then.
        try expectEqual(zoom < 0.5, v.reduced.image != null);
        try v.turn(t);
        try app.check();
        try expectEqual(zoom, v.zoom);
        const wanted = t.point(before[0], before[1], 200, 100);
        const now = placeIn(v, at[0], at[1]);
        for (wanted, now, [_]i32{ v.area.content.w, v.area.content.h }, [_]i32{ v.area.view.w, v.area.view.h }) |a, b, all, room| {
            // Unless it is near an edge.
            if (room < all and @as(f64, @floatFromInt(room)) / 2 < a * zoom and a * zoom < @as(f64, @floatFromInt(all)) - @as(f64, @floatFromInt(room)) / 2) try testing.expectApproxEqAbs(a, b, 1.01 / zoom);
        }
        const shown = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(shown);
        const place = [2]i32{ v.area.x, v.area.y };
        const plain = try placesPicture(200, 100);
        defer plain.deinit(testing.allocator);
        v.setImage(try plain.turned(app.gpa, t));
        v.area.scrollTo(place[0], place[1]);
        try app.check();
        try testing.expectEqualSlices(u32, shown, window.surface.pixels);
    };

    // One that moves goes on as it is turned.
    try v.setBytes(@embedFile("../testdata/moving.gif"));
    v.fit();
    try app.check();
    try v.turn(.right);
    try v.turn(.mirror);
    try expectEqual(PixelTurn.transpose, v.frame_turn);
    for (0..3) |_| {
        const frame = v.moving.content.moving.frames.index;
        const raw = try v.moving.image().?.turned(testing.allocator, .transpose);
        defer raw.deinit(testing.allocator);
        try testing.expectEqualSlices(u8, raw.rgba, v.image().?.rgba);
        try expectEqual(16, v.image().?.width);
        v.moving.due = app.now();
        _ = w.handle(.timeout);
        try app.check();
        try expect(frame != v.moving.content.moving.frames.index);
    }
    try v.turn(.transpose);
    try expect(v.frame == null and v.image().?.width == 24);
    try v.turn(.left);
    // The next one is not turned.
    v.setImage(try placesPicture(20, 10));
    try expect(v.frame == null and v.frame_turn == .none and v.image().?.width == 20);
}

test "marking a part of a picture" {
    for ([_]f32{ 1, 1.25, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(300, 200, "test");
        defer window.destroy();
        const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 204, 104), "");
        const w = &v.group.widget;
        w.setCallback(countCall, null);
        v.setImage(try placesPicture(20, 10));
        try v.setZoom(10);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        try expectEqual(flitz.Rectangle.init(2, 2, 200, 100), v.area.view);
        shared.calls = 0;
        const Do = struct {
            fn drag(setup: *Setup, win: *flitz.Window, from: [2]i32, to: [2]i32) !void {
                try holdTo(setup, win, from, to);
                try mouse(setup, win, to[0], to[1], false);
            }
        };
        const R = flitz.Rectangle;
        // Not before the program wants it.
        try Do.drag(&s, window, .{ 30, 30 }, .{ 80, 60 });
        try expect(v.marked == null and shared.calls == 0);
        v.marking = true;
        // Each pixel that was touched, in any direction. It calls back at the end.
        try holdTo(&s, window, .{ 2 + 35, 2 + 25 }, .{ 2 + 81, 2 + 60 });
        try expectEqual(R.init(3, 2, 6, 5), v.marked.?);
        try expectEqual(0, shared.calls);
        try mouse(&s, window, 83, 62, false);
        try expect(shared.calls == 1 and v.reason == .marked);
        // The frame is at the edges of the blocks, and all else is darker.
        const px = struct {
            fn at(win: *flitz.Window, density: f32, x: i32, y: i32) u32 {
                return win.surface.at(@intFromFloat((@as(f32, @floatFromInt(x)) + 0.5) * density), @intFromFloat((@as(f32, @floatFromInt(y)) + 0.5) * density)) & 0xffffff;
            }
        }.at;
        try expectEqual(0xffffff, px(window, scale, 2 + 30, 2 + 45));
        try expectEqual(0xffffff, px(window, scale, 2 + 89, 2 + 45 + 10));
        try expectEqual(flitz.Color.rgb(5, 4, 77).pixel() & 0xffffff, px(window, scale, 2 + 55, 2 + 45));
        try expect(px(window, scale, 2 + 155, 2 + 45) & 0xff < 50);

        // Its right edge, a corner past the other one, and all of it as far as there is room.
        try Do.drag(&s, window, .{ 2 + 89, 2 + 45 }, .{ 2 + 119, 2 + 90 });
        try expectEqual(R.init(3, 2, 9, 5), v.marked.?);
        try Do.drag(&s, window, .{ 2 + 31, 2 + 21 }, .{ 2 + 151, 2 + 81 });
        try expectEqual(R.init(12, 7, 3, 1), v.marked.?);
        v.mark(.init(3, 2, 9, 5));
        try Do.drag(&s, window, .{ 2 + 60, 2 + 45 }, .{ 2 + 80, 2 + 55 });
        try expectEqual(R.init(5, 3, 9, 5), v.marked.?);
        try Do.drag(&s, window, .{ 2 + 80, 2 + 55 }, .{ 290, 190 });
        try expectEqual(R.init(11, 5, 9, 5), v.marked.?);
        // The size stays while it is moved.
        try Do.drag(&s, window, .{ 2 + 150, 2 + 75 }, .{ 2, -90 });
        try expectEqual(R.init(0, 0, 9, 5), v.marked.?);

        // What the pointer looks like, and the old one comes back.
        for ([_]struct { i32, i32, flitz.platform.Cursor }{ .{ 45, 25, .move }, .{ 89, 25, .we }, .{ 45, 49, .ns }, .{ 89, 49, .nwse }, .{ 89, 1, .nesw }, .{ 150, 80, .cross } }) |c| {
            try moveTo(&s, window, 2 + c[0], 2 + c[1]);
            try expectEqual(c[2], s.headless.cursor);
        }
        v.marking = false;
        try moveTo(&s, window, 2 + 151, 2 + 80);
        try expect(w.cursor == null);
        v.marking = true;

        // Escape puts the old one back, and the window stays.
        shared.calls = 0;
        const old = v.marked.?;
        for ([_][2]i32{ .{ 2 + 45, 2 + 25 }, .{ 2 + 150, 2 + 80 }, .{ 2 + 89, 2 + 49 } }) |at| {
            try holdTo(&s, window, at, .{ 2 + 120, 2 + 62 });
            try expect(!std.meta.eql(old, v.marked.?));
            try press(&s, window, .escape, "");
            try expect(std.meta.eql(old, v.marked.?) and window.isShown());
            try moveTo(&s, window, 2 + 20, 2 + 20);
            try mouse(&s, window, 2 + 20, 2 + 20, false);
            try expectEqual(old, v.marked.?);
        }
        try expectEqual(0, shared.calls);
        // A click in it does nothing, and one beside it unmarks.
        try single(&s, window, 2 + 45, 2 + 25, .{});
        try expect(shared.calls == 0 and v.marked != null);
        try single(&s, window, 2 + 150, 2 + 80, .{});
        try expect(shared.calls == 1 and v.marked == null);
        try single(&s, window, 2 + 150, 2 + 80, .{});
        try s.headless.click(window, 2 + 150, 2 + 80);
        try app.check();
        try expect(shared.calls == 1 and !v.fits and v.zoom == 10);

        // The program, also with something that is not all inside.
        v.mark(.init(15, -3, 100, 5));
        try expectEqual(R.init(15, 0, 5, 2), v.marked.?);
        const part = (try v.cropped(testing.allocator)).?;
        defer part.deinit(testing.allocator);
        try expect(part.width == 5 and part.height == 2);
        try expectEqual([2]u8{ 19, 1 }, part.rgba[part.rgba.len - 4 ..][0..2].*);
        v.mark(.init(30, 30, 5, 5));
        try expect(v.marked == null);
        // Another picture has nothing marked, also while the mouse does that.
        v.mark(.init(1, 1, 2, 2));
        try holdTo(&s, window, .{ 60, 60 }, .{ 90, 90 });
        v.setImage(try placesPicture(3, 2));
        try expect(v.marked == null);
        try moveTo(&s, window, 100, 50);
        try mouse(&s, window, 100, 50, false);
        try expect(v.marked == null);
        v.clear();
        try single(&s, window, 100, 50, .{});
        try expect(try v.cropped(testing.allocator) == null);
        try app.check();
    }
}

test "marking with a proportion, and with the keyboard" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 204, 104), "");
    const w = &v.group.widget;
    const R = flitz.Rectangle;
    v.setImage(try placesPicture(200, 100));
    v.marking = true;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(1, v.zoom);
    var prng: std.Random.DefaultPrng = .init(11);
    const random = prng.random();
    for ([_]?f64{ null, 1, 1.5, 0.4, 20, 0.01 }) |proportion| {
        v.proportion = proportion;
        v.mark(null);
        for (0..150) |_| {
            var from = [2]i32{ random.intRangeAtMost(i32, 2, 201), random.intRangeAtMost(i32, 2, 101) };
            // Often at an edge of what is there.
            if (v.marked) |m| if (random.boolean()) {
                from = .{ 2 + @min(199, m.x + @divTrunc(m.w * random.intRangeAtMost(i32, 0, 2), 2)), 2 + @min(99, m.y + @divTrunc(m.h * random.intRangeAtMost(i32, 0, 2), 2)) };
            };
            const to = [2]i32{ random.intRangeAtMost(i32, -30, 240), random.intRangeAtMost(i32, -30, 130) };
            const before = v.marked;
            try holdTo(&s, window, from, to);
            const grip = v.hold.?.grip;
            try mouse(&s, window, to[0], to[1], false);
            const m = v.marked.?;
            try expect(!m.isEmpty() and 0 <= m.x and 0 <= m.y and m.right() <= 200 and m.bottom() <= 100);
            if (grip) |g| if (g.x == .none and g.y == .none) try expect(m.w == before.?.w and m.h == before.?.h);
            if (proportion) |p| {
                // Within half a pixel of what it should be for one side or the other.
                const wide: f64 = @floatFromInt(m.w);
                const high: f64 = @floatFromInt(m.h);
                try expect(@abs(wide - high * p) <= 0.51 + 0.51 * p or m.w == 1 or m.h == 1);
            }
        }
    }
    v.proportion = null;
    // The keys.
    v.mark(.init(10, 10, 20, 10));
    w.setCallback(countCall, null);
    shared.calls = 0;
    try expect(w.takeFocus());
    const keys = [_]struct { flitz.event.Key, bool, R }{
        .{ .right, false, .init(11, 10, 20, 10) }, .{ .down, false, .init(11, 11, 20, 10) },
        .{ .left, false, .init(10, 11, 20, 10) },  .{ .up, false, .init(10, 10, 20, 10) },
        .{ .right, true, .init(10, 10, 21, 10) },  .{ .down, true, .init(10, 10, 21, 11) },
        .{ .left, true, .init(10, 10, 20, 11) },   .{ .up, true, .init(10, 10, 20, 10) },
    };
    for (keys, 1..) |k, n| {
        try hold(&s, window, k[0], .{ .ctrl = true, .shift = k[1] });
        try expectEqual(k[2], v.marked.?);
        try expectEqual(n, shared.calls);
    }
    // Not to nothing, nor out of the picture.
    v.mark(.init(0, 0, 1, 1));
    for ([_]bool{ false, true }) |with_shift| for ([_]flitz.event.Key{ .left, .up }) |key| {
        try hold(&s, window, key, .{ .ctrl = true, .shift = with_shift });
        try expectEqual(R.init(0, 0, 1, 1), v.marked.?);
    };
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectEqual(R.init(0, 0, 200, 100), v.marked.?);
    v.proportion = 1;
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectEqual(R.init(0, 0, 100, 100), v.marked.?);
    try press(&s, window, .delete, "");
    try expect(v.marked == null);
    // For others when there is no marking.
    v.marking = false;
    const n = shared.calls;
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expect(shared.calls == n and v.marked == null);
}

test "marking past the edge of the view" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 120, 100), "");
    const w = &v.group.widget;
    v.setImage(try placesPicture(200, 150));
    try v.setZoom(1);
    v.marking = true;
    w.when.changed = true;
    w.setCallback(countCall, null);
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    v.area.scrollTo(0, 0);
    try app.check();
    const pending: app.Callback = .{ .function = flitz.PictureView.scrollOn, .data = v };
    try holdTo(&s, window, .{ 30, 40 }, .{ 160, 140 });
    try expect(app.hasTimeout(pending));
    const until = app.now() + 20 * std.time.ns_per_s;
    while (app.hasTimeout(pending) and app.now() < until) try app.wait(0.02);
    // All the way to the corner, and the start has stayed where it was.
    try expectEqual(flitz.Rectangle.init(28, 38, 172, 112), v.marked.?);
    try expect(2 < shared.calls);
    const n = shared.calls;
    try mouse(&s, window, 160, 140, false);
    // The program knows it already.
    try expectEqual(n, shared.calls);
    // Hiding puts the old one back.
    try holdTo(&s, window, .{ 60, 60 }, .{ -30, -20 });
    try expect(app.hasTimeout(pending));
    w.hide();
    try expect(!app.hasTimeout(pending) and v.hold == null);
    try expectEqual(flitz.Rectangle.init(28, 38, 172, 112), v.marked.?);
    w.show();
    try mouse(&s, window, 5, 5, false);
    try app.check();
    // It may be destroyed by its callback, and while it scrolls.
    v.mark(null);
    v.area.scrollTo(0, 0);
    try app.check();
    try holdTo(&s, window, .{ 30, 40 }, .{ 160, 140 });
    w.setCallback(destroyView, v);
    const end = app.now() + 20 * std.time.ns_per_s;
    while (0 < window.group.children.items.len and app.now() < end) try app.wait(0.02);
    try expectEqual(0, window.group.children.items.len);
    try expect(!app.hasTimeout(pending));
    try mouse(&s, window, 160, 140, false);
}

test "zooming a picture with many small steps" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
    v.setImage(try placesPicture(1000, 800));
    try window.show();
    try app.check();
    // Large enough to be scrolled both ways.
    try v.setZoom(0.3);
    v.area.scrollTo(71, 43);
    try app.check();
    const here = placeIn(v, 77, 41);
    for ([_]f32{ -0.17, 0.17 }) |by| {
        while (if (by < 0) v.zoom < 12 else 0.32 < v.zoom) {
            try zoomWheel(&s, window, 77, 41, by);
            // No more than what is rounded once.
            for (here, placeIn(v, 77, 41)) |before, now| try expect(@abs(before - now) * v.zoom < 0.501);
        }
    }
    // After scrolling it is another one that stays.
    v.area.scrollBy(9, 5);
    try app.check();
    const other = placeIn(v, 77, 41);
    try zoomWheel(&s, window, 77, 41, -1);
    for (other, placeIn(v, 77, 41)) |before, now| try expect(@abs(before - now) * v.zoom < 0.501);
}
