// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Moving a picture behind a frame.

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
const shared = @import("shared.zig");
const countCall = shared.countCall;
const holdTo = helpers.holdTo;
const CropView = flitz.CropView;
const Image = flitz.image.Image;

/// Each pixel says where it is.
fn placesPicture(gpa: std.mem.Allocator, width: u32, height: u32) !Image {
    const rgba = try gpa.alloc(u8, 4 * width * height);
    for (0..width * height) |i| rgba[4 * i ..][0..4].* = .{ @intCast(i % width), @intCast(i / width), 77, 255 };
    return .{ .width = width, .height = height, .rgba = rgba };
}

fn pixel(i: Image, x: usize, y: usize) [4]u8 {
    return i.rgba[4 * (y * i.width + x) ..][0..4].*;
}

/// Not more than this many steps of a color away.
fn expectNear(wanted: [2]f64, found: [4]u8, most: f64) !void {
    for (wanted, found[0..2]) |a, b| try testing.expectApproxEqAbs(a, @as(f64, @floatFromInt(b)), most);
    try expect(found[2] == 77 and found[3] == 255);
}

/// A view of 240 units with a picture of 200 by 100 pixels, and a button below it.
const Example = struct {
    s: Setup,
    window: *flitz.Window,
    v: *CropView,

    fn start(e: *Example) !void {
        try e.s.start();
        shared.calls = 0;
        e.window = try .create(240, 280, "test");
        e.v = try .create(&e.window.group, .init(0, 0, 240, 240), "");
        try e.v.widget.setStyle(.box, &flitz.boxes.flat.symbol);
        _ = try flitz.Button.create(&e.window.group, .init(0, 250, 100, 25), "Below");
        e.v.setImage(try placesPicture(app.gpa, 200, 100));
        e.v.widget.setCallback(countCall, null);
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        try app.check();
        _ = e.v.widget.takeFocus();
        try app.check();
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        flitz.deinit();
    }
    fn wheelAt(e: *Example, x: i32, y: i32, dy: f32) !void {
        try helpers.wheel(&e.s, e.window, x, y, dy);
    }
    /// The place of the picture that is seen there.
    fn seen(e: *Example, x: i32, y: i32) ![2]f64 {
        try app.check();
        const p = e.window.surface.pixels[@intCast(y * @as(i32, @intCast(e.window.surface.width)) + x)];
        return .{ @floatFromInt(p >> 16 & 0xff), @floatFromInt(p >> 8 & 0xff) };
    }
};

test "a picture behind a frame" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    const gpa = testing.allocator;
    // As much as fits, in the middle.
    try expectEqual(flitz.Rectangle.init(20, 20, 200, 200), v.frame());
    try expectEqual(flitz.image.Size{ .width = 100, .height = 100 }, v.pixelSize().?);
    const all = (try v.cropped(gpa, null)).?;
    defer all.deinit(gpa);
    const same = try v.image().?.cropped(gpa, .init(50, 0, 100, 100));
    defer same.deinit(gpa);
    try testing.expectEqualSlices(u8, same.rgba, all.rgba);
    // Two units for each pixel, and darker beside the frame.
    const inner = try e.seen(121, 121);
    try testing.expectApproxEqAbs(100, inner[0], 1);
    try testing.expectApproxEqAbs(50, inner[1], 1);
    const outer = try e.seen(231, 121);
    try testing.expectApproxEqAbs(0.45 * 155, outer[0], 2);

    // Dragging moves the picture with the mouse, until its edge is at the frame.
    try holdTo(&e.s, e.window, .{ 120, 120 }, .{ 160, 150 });
    try expectEqual(80.0 / 200.0, v.place.x);
    try expectEqual(0.5, v.place.y);
    try expect(1 <= shared.calls);
    try moveTo(&e.s, e.window, 1000, 150);
    try expectEqual(0.25, v.place.x);
    // The way back counts from where it began.
    try moveTo(&e.s, e.window, 160, 150);
    try expectEqual(0.4, v.place.x);
    try press(&e.s, e.window, .escape, "");
    try expectEqual(CropView.Place{}, v.place);
    try moveTo(&e.s, e.window, 170, 150);
    try expectEqual(CropView.Place{}, v.place);
    try mouse(&e.s, e.window, 170, 150, false);
    // A click changes nothing.
    shared.calls = 0;
    try mouse(&e.s, e.window, 60, 60, true);
    try mouse(&e.s, e.window, 60, 60, false);
    try expectEqual(0, shared.calls);

    // The wheel makes it larger around the mouse.
    const before = try e.seen(70, 90);
    for (0..5) |_| try e.wheelAt(70, 90, -1);
    try expectEqual(5, shared.calls);
    try testing.expectApproxEqAbs(1.61051, v.place.zoom, 1e-9);
    const after = try e.seen(70, 90);
    for (before, after) |a, b| try testing.expectApproxEqAbs(a, b, 1);
    for (0..50) |_| try e.wheelAt(70, 90, -1);
    try expectEqual(10, v.place.zoom);
    shared.calls = 0;
    try e.wheelAt(70, 90, -1);
    try expectEqual(0, shared.calls);
    for (0..50) |_| try e.wheelAt(70, 90, 1);
    try expectEqual(1, v.place.zoom);
    // Nor does it change what the program wanted, if nothing else can be seen.
    v.setPlace(.{ .x = 0 });
    shared.calls = 0;
    try e.wheelAt(70, 90, 1);
    try expect(shared.calls == 0 and v.place.x == 0);
    try hold(&e.s, e.window, .right, .{});
    try expect(shared.calls == 0 and v.place.x == 0);
}

test "a picture behind a frame that is not straight" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    const gpa = testing.allocator;
    // Clockwise, so what was at the right goes down.
    v.setTilt(30);
    v.setZoom(2);
    const s: f64 = 100.0 / (@cos(std.math.pi / 6.0) + 0.5) / 400.0;
    const c = @cos(std.math.pi / 6.0);
    const at = try e.seen(120 + 69, 120 + 40);
    try testing.expectApproxEqAbs(100 + (69.5 * c + 40.5 * 0.5) * s - 0.5, at[0], 1);
    try testing.expectApproxEqAbs(50 + (40.5 * c - 69.5 * 0.5) * s - 0.5, at[1], 1);
    // The result is what is seen.
    const result = (try v.cropped(gpa, .{ .width = 200, .height = 200 })).?;
    defer result.deinit(gpa);
    try expectNear(at, pixel(result, 100 + 69, 100 + 40), 1);

    // The frame is always full, for any place.
    for ([_]f64{ 1, 0.4, 2.5 }) |proportion| {
        v.setProportion(proportion);
        for ([_]f64{ -45, -20.3, 0, 7, 45, 90 }) |tilt| for ([_]f64{ 1, 1.7 }) |zoom| for ([_][2]f64{ .{ 0, 0 }, .{ 1, 0.3 }, .{ 0.5, 1 } }) |p| {
            v.setPlace(.{ .x = p[0], .y = p[1], .zoom = zoom, .tilt = tilt });
            for ([_]?flitz.image.Size{ null, .{ .width = 50, .height = @intFromFloat(@round(50 / proportion)) } }) |size| {
                const i = (try v.cropped(gpa, size)).?;
                defer i.deinit(gpa);
                if (size) |wanted| try expectEqual(wanted, flitz.image.Size{ .width = i.width, .height = i.height });
                for (0..i.width * i.height) |n| try expectEqual(255, i.rgba[4 * n + 3]);
            }
        };
    }
    // It may not be larger than that, which shows that all of the picture is used.
    v.setProportion(1);
    v.setPlace(.{ .tilt = 45 });
    try expectEqual(71, v.pixelSize().?.width);
    // Coming back to a place that did not fit meanwhile.
    v.setPlace(.{ .x = 0.25 });
    v.setTilt(20);
    v.setTilt(0);
    try expectEqual(0.25, v.place.x);

    // With the mouse beside the frame, a quarter of the way around is 45 at most.
    v.setPlace(.{});
    try holdTo(&e.s, e.window, .{ 230, 120 }, .{ 230, 140 });
    try testing.expectApproxEqAbs(std.math.radiansToDegrees(std.math.atan2(@as(f64, 20), 110)), v.place.tilt, 0.05);
    try expectEqual(0.5, v.place.x);
    try moveTo(&e.s, e.window, 120, 230);
    try expectEqual(45, v.place.tilt);
    try press(&e.s, e.window, .escape, "");
    try expectEqual(0, v.place.tilt);
    try mouse(&e.s, e.window, 120, 230, false);
    // Where the angle jumps from 180 to -180.
    try holdTo(&e.s, e.window, .{ 5, 115 }, .{ 5, 125 });
    try testing.expectApproxEqAbs(-5, v.place.tilt, 0.3);
    try mouse(&e.s, e.window, 5, 125, false);
    // The corner of a round frame is beside it.
    v.setPlace(.{});
    v.is_round = true;
    try holdTo(&e.s, e.window, .{ 25, 25 }, .{ 45, 25 });
    try expect(0 < v.place.tilt);
    try mouse(&e.s, e.window, 45, 25, false);
    // Not if the program does not want it.
    v.setPlace(.{});
    v.can_tilt = false;
    try holdTo(&e.s, e.window, .{ 25, 25 }, .{ 45, 25 });
    try expect(v.place.tilt == 0 and v.place.x < 0.5);
    try mouse(&e.s, e.window, 45, 25, false);
    try hold(&e.s, e.window, .right, .{ .ctrl = true });
    try expectEqual(0, v.place.tilt);
}

test "a picture behind a frame with the keyboard" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    const k = &e.s;
    try hold(k, e.window, .right, .{});
    try expectEqual(99.5 / 200.0, v.place.x);
    try hold(k, e.window, .left, .{ .shift = true });
    try expectEqual(104.5 / 200.0, v.place.x);
    try expectEqual(2, shared.calls);
    // It cannot go up, so the key does something else.
    try hold(k, e.window, .up, .{});
    try expectEqual(2, shared.calls);
    _ = v.widget.takeFocus();
    try press(k, e.window, .char('+'), "+");
    try testing.expectApproxEqAbs(1.1, v.place.zoom, 1e-9);
    try testing.expectApproxEqAbs(104.5 / 200.0, v.place.x, 1e-9);
    try hold(k, e.window, .up, .{});
    try expect(0.5 < v.place.y);
    try press(k, e.window, .char('-'), "-");
    try testing.expectApproxEqAbs(1, v.place.zoom, 1e-9);
    try hold(k, e.window, .right, .{ .ctrl = true });
    try expectEqual(0.5, v.place.tilt);
    // Turned, with the same in the middle.
    v.setPlace(.{ .x = 0.3, .y = 0.5, .zoom = 2, .tilt = 10 });
    shared.calls = 0;
    try hold(k, e.window, .char('r'), .{});
    try expectEqual(1, shared.calls);
    try expectEqual(.right, v.turned);
    try expectEqual(100, v.image().?.width);
    try testing.expectApproxEqAbs(0.5, v.place.x, 1e-9);
    try testing.expectApproxEqAbs(0.3, v.place.y, 1e-9);
    try expectEqual(10, v.place.tilt);
    try hold(k, e.window, .char('r'), .{ .shift = true });
    try expectEqual(.none, v.turned);
    try testing.expectApproxEqAbs(0.3, v.place.x, 1e-9);
    // In a mirror it leans to the other side.
    try v.turn(.mirror);
    try expectEqual(-10, v.place.tilt);
    try testing.expectApproxEqAbs(0.7, v.place.x, 1e-9);
    try expectEqual(2, shared.calls);
    try press(k, e.window, .char('0'), "0");
    try expectEqual(CropView.Place{}, v.place);
}

fn destroyIt(w: *flitz.Widget, _: ?*anyopaque) void {
    w.destroy();
}

test "a frame without a picture, and other things that go away" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    const gpa = testing.allocator;
    // Wrong numbers, such as from a file.
    v.setPlace(.{ .x = -3, .y = std.math.nan(f64), .zoom = std.math.inf(f64), .tilt = -std.math.inf(f64) });
    try app.check();
    try expect(v.place.x == 0 and 0 <= v.place.y and v.place.y <= 1 and v.place.zoom == 10 and v.place.tilt == -45);
    for ([_]f64{ 0, -1, std.math.nan(f64), std.math.inf(f64) }) |wrong| v.setProportion(wrong);
    try expectEqual(1, v.proportion);
    try testing.expectError(error.UnknownFormat, v.setBytes("no picture"));
    try expect(v.image() != null);
    // Another picture while the old one is dragged.
    try holdTo(&e.s, e.window, .{ 120, 120 }, .{ 130, 120 });
    v.setImage(try placesPicture(app.gpa, 1, 1));
    try expectEqual(CropView.Place{}, v.place);
    try moveTo(&e.s, e.window, 150, 120);
    try expectEqual(CropView.Place{}, v.place);
    try mouse(&e.s, e.window, 150, 120, false);
    const one = (try v.cropped(gpa, .{ .width = 7, .height = 7 })).?;
    defer one.deinit(gpa);
    try expectEqual([4]u8{ 0, 0, 77, 255 }, pixel(one, 6, 3));
    // Shapes that are hardly there, and hardly any room.
    for ([_]f64{ 0.001, 1000 }) |proportion| {
        v.setProportion(proportion);
        try app.check();
    }
    v.widget.resize(.init(0, 0, 3, 2));
    try app.check();
    v.widget.resize(.init(0, 0, 240, 240));
    v.setProportion(1);
    v.clear();
    try app.check();
    try expect(try v.cropped(gpa, null) == null and v.pixelSize() == null);
    shared.calls = 0;
    try holdTo(&e.s, e.window, .{ 120, 120 }, .{ 130, 120 });
    try mouse(&e.s, e.window, 130, 120, false);
    try e.wheelAt(120, 120, -1);
    try press(&e.s, e.window, .char('+'), "+");
    try expectEqual(0, shared.calls);
    // The callback destroys it, for each way to change something.
    for (0..4) |n| {
        const other: *CropView = try .create(&e.window.group, .init(0, 0, 240, 240), "");
        other.setImage(try placesPicture(app.gpa, 200, 100));
        other.widget.setCallback(destroyIt, null);
        try app.check();
        const count = e.window.group.children.items.len;
        _ = other.widget.takeFocus();
        switch (n) {
            0 => try holdTo(&e.s, e.window, .{ 120, 120 }, .{ 140, 120 }),
            1 => try e.wheelAt(120, 120, -1),
            2 => try hold(&e.s, e.window, .char('r'), .{}),
            else => try holdTo(&e.s, e.window, .{ 230, 120 }, .{ 230, 150 }),
        }
        try mouse(&e.s, e.window, 140, 120, false);
        try expectEqual(count - 1, e.window.group.children.items.len);
    }
}

test "a picture sampled at any places" {
    const gpa = testing.allocator;
    const i = try placesPicture(gpa, 5, 3);
    defer i.deinit(gpa);
    const same = try i.sampled(gpa, .{ .width = 5, .height = 3 }, .{ 0, 0 }, .{ 1, 0 }, .{ 0, 1 });
    defer same.deinit(gpa);
    try testing.expectEqualSlices(u8, i.rgba, same.rgba);
    const quarter = try i.sampled(gpa, .{ .width = 3, .height = 5 }, .{ 0, 3 }, .{ 0, -1 }, .{ 1, 0 });
    defer quarter.deinit(gpa);
    const turned = try i.turned(gpa, .right);
    defer turned.deinit(gpa);
    try testing.expectEqualSlices(u8, turned.rgba, quarter.rgba);
    // Nothing outside of it, and half of a pixel at an edge.
    const beside = try i.sampled(gpa, .{ .width = 3, .height = 1 }, .{ -1.5, 1 }, .{ 1, 0 }, .{ 0, 1 });
    defer beside.deinit(gpa);
    try expectEqual([4]u8{ 0, 0, 0, 0 }, pixel(beside, 0, 0));
    try expectEqual(128, pixel(beside, 1, 0)[3]);
    try expectEqual(255, pixel(beside, 2, 0)[3]);
    // What cannot be seen has no color.
    var both = [_]u8{ 200, 0, 0, 255, 0, 200, 0, 0 };
    const mixed = try (Image{ .width = 2, .height = 1, .rgba = &both }).sampled(gpa, .{ .width = 1, .height = 1 }, .{ 0.5, 0 }, .{ 1, 0 }, .{ 0, 1 });
    defer mixed.deinit(gpa);
    try expectEqual([4]u8{ 200, 0, 0, 128 }, pixel(mixed, 0, 0));
}
