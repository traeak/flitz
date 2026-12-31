// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Maps that are made of tiles.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const expectApprox = testing.expectApproxEqAbs;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const wheel = helpers.wheel;
const MapView = flitz.MapView;
const Place = MapView.Place;
const Tile = MapView.Tile;

/// Tiles in one color that says which level they are of. They come at once, or when finish() is called.
const Atlas = struct {
    asked: std.ArrayList(Tile) = .empty,
    comes_later: bool = false,
    fails: bool = false,

    fn load(context: *anyopaque, v: *MapView, tile: Tile) flitz.Widget.Error!void {
        const a: *Atlas = @ptrCast(@alignCast(context));
        if (a.fails) return error.OutOfMemory;
        std.debug.assert(tile.x < @as(u32, 1) << tile.level and tile.y < @as(u32, 1) << tile.level);
        try a.asked.append(testing.allocator, tile);
        if (!a.comes_later) try v.setTile(tile, try make(tile));
    }
    fn make(tile: Tile) !flitz.image.Image {
        const side = 4;
        const rgba = try app.gpa.alloc(u8, 4 * side * side);
        for (0..side * side) |i| rgba[4 * i ..][0..4].* = .{ 100 + @as(u8, tile.level) * 5, 50, 0, 255 };
        return .{ .width = side, .height = side, .rgba = rgba };
    }
    fn color(level: u32) u32 {
        return (100 + level * 5) << 16 | 50 << 8;
    }
};

var reasons: [4]u32 = @splat(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *MapView = @ptrCast(@alignCast(data.?));
    reasons[@backingInt(v.reason)] += 1;
}

const paris: Place = .{ .latitude = 48.8584, .longitude = 2.2945 };

/// As a part of the whole map.
fn topOf(v: *MapView, y: i32) f64 {
    const size = 256 * std.math.pow(f64, 2, v.zoom);
    return v.middle[1] + @as(f64, @floatFromInt(y - 128)) / size;
}

const Example = struct {
    s: Setup,
    window: *flitz.Window,
    v: *MapView,
    atlas: Atlas,

    /// 512 by 256 units inside, that begin at 20, 10 of the window.
    fn start(e: *Example) !void {
        try e.s.start();
        e.atlas = .{};
        e.window = try .create(600, 300, "test");
        e.v = try .create(&e.window.group, .{}, "");
        const w = &e.v.widget;
        try w.setStyle(.box, &flitz.boxes.flat.symbol);
        w.resize(.init(20, 10, 512, 256));
        e.v.setSource(.{ .context = &e.atlas, .vtable = &.{ .load = Atlas.load } });
        e.v.has_scale = false;
        w.setCallback(note, e.v);
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        try app.check();
        reasons = @splat(0);
        e.atlas.asked.clearRetainingCapacity();
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        e.atlas.asked.deinit(testing.allocator);
        flitz.deinit();
    }
    fn pixel(e: *Example, x: i32, y: i32) u32 {
        return e.window.surface.at(@intCast(20 + x), @intCast(10 + y)) & 0xffffff;
    }
    fn go(e: *Example, place: Place, zoom: f64) !void {
        e.v.setView(place, zoom);
        try app.check();
        e.atlas.asked.clearRetainingCapacity();
        reasons = @splat(0);
    }
};

test "places on a map" {
    var buffer: [64]u8 = undefined;
    try testing.expectEqualStrings("48.8584\u{b0} N, 2.2945\u{b0} E", paris.write(&buffer));
    try testing.expectEqualStrings("33.8568\u{b0} S, 151.2153\u{b0} E", (Place{ .latitude = -33.8568, .longitude = 151.2153 }).write(&buffer));
    // To the Brandenburg Gate.
    try expectApprox(878_000, paris.metersTo(.{ .latitude = 52.5163, .longitude = 13.3777 }), 5_000);
    try expectApprox(20_015_000, paris.metersTo(.{ .latitude = -48.8584, .longitude = -177.7055 }), 1_000);

    var e: Example = undefined;
    try e.start();
    defer e.stop();
    // The numbers that others use for the tile with the Eiffel Tower.
    try e.go(paris, 16);
    const at = e.v.onScreen(paris);
    try expectEqual([2]i32{ 256, 128 }, at);
    try expect(e.v.tiles.contains(.{ .level = 16, .x = 33185, .y = 22545 }));
    const back = e.v.placeAt(256, 128);
    try expectApprox(paris.latitude, back.latitude, 1e-9);
    try expectApprox(paris.longitude, back.longitude, 1e-9);
    // On the other side of the date line it is near, too.
    try e.go(.{ .latitude = 0, .longitude = 179.9 }, 8);
    const east = e.v.onScreen(.{ .latitude = 0, .longitude = -179.9 });
    try expect(256 < east[0] and east[0] < 512);
    try expectApprox(-179.9, e.v.placeAt(east[0], 128).longitude, 0.01);
}

test "a map only asks for tiles that are in view" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    // It is as wide as the view, at least.
    try expectEqual(1, v.zoom);
    // Also with another size, as long as nobody has moved it.
    v.widget.resize(.init(20, 10, 256, 256));
    try app.check();
    try expectEqual(0, v.zoom);
    v.widget.resize(.init(20, 10, 512, 256));
    try app.check();
    try expectEqual(1, v.zoom);
    e.atlas.asked.clearRetainingCapacity();
    v.setView(paris, 10);
    try app.check();
    // It has a zoom of its own now.
    const zoom = v.zoom;
    v.widget.resize(.init(20, 10, 400, 200));
    try expectEqual(zoom, v.zoom);
    v.widget.resize(.init(20, 10, 512, 256));
    // Three across at most, and two down.
    try expect(4 <= e.atlas.asked.items.len and e.atlas.asked.items.len <= 6);
    // The one in the middle comes first.
    try expectEqual(Tile{ .level = 10, .x = 518, .y = 352 }, e.atlas.asked.items[0]);
    try expectEqual(Atlas.color(10), e.pixel(250, 120));
    // Not again.
    e.atlas.asked.clearRetainingCapacity();
    v.widget.redraw();
    try app.check();
    try expectEqual(0, e.atlas.asked.items.len);
    v.reload();
    try app.check();
    try expect(4 <= e.atlas.asked.items.len);

    // Only so many are kept, but always those in view.
    v.most_tiles = 2;
    v.widget.redraw();
    try app.check();
    try expect(4 <= v.tiles.count() and v.tiles.count() <= 6);
    v.most_tiles = 20;
    for (0..40) |i| {
        v.setView(.{ .latitude = 0, .longitude = @as(f64, @floatFromInt(i)) * 4 }, 9);
        try app.check();
        try expect(v.tiles.count() <= 20);
    }

    // Past the last level the tiles are larger.
    v.source.?.last_level = 5;
    try e.go(paris, 7);
    try expectEqual(Atlas.color(5), e.pixel(250, 120));
    v.setZoom(100);
    try expectEqual(8, v.zoom);
}

test "tiles of a map that come later" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    try e.go(paris, 10);
    e.atlas.comes_later = true;
    // What is there already is made larger.
    v.setZoom(11);
    try app.check();
    const first = e.atlas.asked.items[0];
    try expectEqual(11, first.level);
    try expectEqual(Atlas.color(10), e.pixel(256, 128));
    try expect(v.isWanted(first));
    try v.setTile(first, try Atlas.make(first));
    try expect(!v.isWanted(first));
    try app.check();
    try expectEqual(Atlas.color(11), e.pixel(256, 128));
    // There is none.
    const second = e.atlas.asked.items[1];
    try v.setTile(second, null);
    try expect(!v.isWanted(second));
    // One did not come before it went out of view, so it is asked for again.
    const third = e.atlas.asked.items[2];
    v.setView(.{ .latitude = -40, .longitude = 100 }, 11);
    try app.check();
    try expect(!v.isWanted(third));
    e.atlas.asked.clearRetainingCapacity();
    v.setView(paris, 11);
    try app.check();
    var again: [3]bool = @splat(false);
    for (e.atlas.asked.items) |t| for (&again, [_]Tile{ first, second, third }) |*to, old| {
        if (std.meta.eql(t, old)) to.* = true;
    };
    try expectEqual([3]bool{ false, false, true }, again);

    // Zooming out shows the smaller ones until the others are there.
    e.atlas.comes_later = false;
    try e.go(.{ .latitude = 10, .longitude = 10 }, 14);
    e.atlas.comes_later = true;
    v.setZoom(13);
    try app.check();
    try expectEqual(Atlas.color(14), e.pixel(256, 128));

    // After an error it is asked for them again.
    e.atlas.fails = true;
    v.setView(.{ .latitude = 60, .longitude = 60 }, 9);
    try testing.expectError(error.OutOfMemory, app.check());
    e.atlas.fails = false;
    e.atlas.asked.clearRetainingCapacity();
    v.widget.redraw();
    try app.check();
    try expect(4 <= e.atlas.asked.items.len);
}

test "moving and zooming a map" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    try e.go(paris, 10);
    const start = v.middle;
    const under = v.placeAt(100, 100);
    try holdTo(&e.s, e.window, .{ 120, 110 }, .{ 170, 90 });
    // It stays at the mouse.
    var now = v.onScreen(under);
    try expectEqual([2]i32{ 150, 80 }, now);
    try expect(e.s.headless.cursor.eql(.move));
    try press(&e.s, e.window, .escape, "");
    try expectEqual(start, v.middle);
    try mouse(&e.s, e.window, 170, 90, false);
    try expectEqual(start, v.middle);
    try expectEqual(0, reasons[@backingInt(MapView.Reason.clicked)]);
    try expect(1 < reasons[@backingInt(MapView.Reason.moved)]);

    // Also with many small steps.
    const place = v.placeAt(400, 60);
    for (0..60) |i| try wheel(&e.s, e.window, 420, 70, if (i < 40) -0.21 else 0.13);
    now = v.onScreen(place);
    try expect(@abs(now[0] - 400) <= 1 and @abs(now[1] - 60) <= 1);
    try expect(10 < v.zoom);

    // It has ends in the north and south, but goes on to the east.
    v.setView(.{ .latitude = 89, .longitude = 170 }, 3);
    try expectApprox(0, topOf(v, 0), 1e-9);
    _ = v.widget.takeFocus();
    for (0..12) |_| try press(&e.s, e.window, .right, "");
    try expect(v.center().longitude < 0);
    for (0..60) |_| try press(&e.s, e.window, .down, "");
    try expectApprox(1, topOf(v, 256), 1e-9);
    try press(&e.s, e.window, .none, "-");
    try expectEqual(2, v.zoom);
    for (0..3) |_| try press(&e.s, e.window, .none, "-");
    try expectEqual(1, v.zoom);
    for (0..30) |_| try press(&e.s, e.window, .none, "+");
    try expectEqual(19, v.zoom);

    // A larger widget has no room beside the map.
    v.setView(paris, 0);
    v.widget.resize(.init(20, 10, 570, 256));
    try app.check();
    try expectApprox(570, 256 * std.math.pow(f64, 2, v.zoom), 0.01);
    try expect(e.pixel(569, 100) == Atlas.color(1));
}

test "a map that shows some places" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    const berlin: Place = .{ .latitude = 52.5163, .longitude = 13.3777 };
    v.show(&.{ paris, berlin });
    for ([_]i32{ 512, 300 }) |wide| {
        v.widget.resize(.init(20, 10, wide, 256));
        try app.check();
        for ([_]Place{ paris, berlin }) |p| {
            const at = v.onScreen(p);
            try expect(20 < at[0] and at[0] < wide - 20 and 20 < at[1] and at[1] < 236);
        }
        // As large as possible.
        const a = v.onScreen(paris);
        const b = v.onScreen(berlin);
        try expect(wide - 100 < b[0] - a[0] or 256 - 100 < a[1] - b[1]);
    }
    // Not all around the world.
    v.show(&.{ .{ .latitude = -17, .longitude = 178 }, .{ .latitude = -14, .longitude = -171 } });
    try expect(4 < v.zoom);
    v.show(&.{paris});
    try expectEqual(14, v.zoom);
    try expectEqual([2]i32{ 150, 128 }, v.onScreen(paris));
    // Before it has a size.
    const other: *MapView = try .create(&e.window.group, .{}, "");
    other.show(&.{ paris, berlin });
    other.widget.resize(.init(0, 0, 400, 300));
    try app.check();
    try expect(5 < other.zoom);
}

test "markers of a map" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    try e.go(paris, 12);
    try v.addMarker(.{ .place = paris, .name = "Tower & @more" });
    try v.addMarker(.{ .place = .{ .latitude = 48.8606, .longitude = 2.3376 }, .name = "Museum" });
    try v.addMarker(.{ .place = .{ .latitude = -33.8568, .longitude = 151.2153 }, .name = "Opera", .color = .red });
    try app.check();
    // Its point is at the place, so one clicks above it.
    try single(&e.s, e.window, 20 + 256, 10 + 128 - 12, .{});
    try expectEqual(0, v.selected);
    try expectEqual([4]u32{ 0, 1, 0, 0 }, reasons);
    // The second click is a double click.
    for ([_]bool{ true, false }) |down| try mouse(&e.s, e.window, 20 + 256, 10 + 128 - 12, down);
    try expectEqual([4]u32{ 0, 1, 1, 0 }, reasons);
    // Beside them.
    try single(&e.s, e.window, 20 + 100, 10 + 50, .{});
    try expectEqual(null, v.selected);
    try expectEqual([4]u32{ 0, 1, 1, 1 }, reasons);
    const there = v.placeAt(100, 50);
    try expectApprox(there.latitude, v.clicked.latitude, 1e-9);
    try expectApprox(there.longitude, v.clicked.longitude, 1e-9);
    // Again, and it is larger there.
    for ([_]bool{ true, false }) |down| try mouse(&e.s, e.window, 20 + 100, 10 + 50, down);
    try expectEqual(13, v.zoom);
    try expectEqual([2]i32{ 100, 50 }, v.onScreen(there));

    // With the keyboard, which also goes there.
    _ = v.widget.takeFocus();
    try press(&e.s, e.window, .page_up, "");
    try expectEqual(2, v.selected);
    try expectEqual([2]i32{ 256, 128 }, v.onScreen(v.markers.items[2].place));
    try press(&e.s, e.window, .page_down, "");
    try expectEqual(0, v.selected);
    try expectEqual([2]i32{ 256, 128 }, v.onScreen(paris));
    try expect(!v.widget.handle(.key));
    v.widget.when.enter_key = true;
    try press(&e.s, e.window, .enter, "");
    try expectEqual(2, reasons[@backingInt(MapView.Reason.activated)]);
    v.removeMarker(1);
    try expectEqual(0, v.selected);
    v.select(1);
    v.removeMarker(0);
    try expectEqual(0, v.selected);
    try testing.expectEqualStrings("Opera", v.markers.items[0].name);
    try v.showAll();
    try expectEqual([2]i32{ 256, 128 }, v.onScreen(v.markers.items[0].place));
    v.clearMarkers();
    try expectEqual(null, v.selected);
}

test "lines on a map" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const v = e.v;
    // Much longer than what is seen. From the west to the east it is level on such a map.
    try v.addLine(&.{ .{ .latitude = 20, .longitude = -100 }, .{ .latitude = 20, .longitude = 20 }, .{ .latitude = 20, .longitude = 140 } }, .{ .color = .rgb(0, 0, 255) });
    for ([_]f64{ 2, 9, 19 }) |zoom| {
        try e.go(.{ .latitude = 20, .longitude = 10 }, zoom);
        for ([_]i32{ 5, 100, 256, 500 }) |x| try expectEqual(0x0000ff, e.pixel(x, 128));
        try expect(e.pixel(256, 120) != 0x0000ff);
    }
    v.clearLines();
    // A steep one is exact, too, although its ends are millions of pixels away.
    const far: Place = .{ .latitude = 71.3, .longitude = 90 };
    try v.addLine(&.{ far, .{ .latitude = -71.3, .longitude = -70 } }, .{ .color = .rgb(0, 0, 255), .width = 2 });
    try e.go(.{ .latitude = 0, .longitude = 10.0000313 }, 19);
    for ([_]i32{ 4, 128, 250 }) |y| {
        var sum: f64 = 0;
        var blue: f64 = 0;
        // Without the dots around it that show the focus.
        for (2..510) |x| {
            const part: f64 = @floatFromInt(e.pixel(@intCast(x), y) & 0xff);
            sum += part * (@as(f64, @floatFromInt(x)) + 0.5);
            blue += part;
        }
        const across = 80.0 / 103.356902;
        try expectApprox(2 * 255 * @sqrt(1 + across * across), blue, 20);
        try expectApprox(256 - 11.669 + (127.5 - @as(f64, @floatFromInt(y))) * across, sum / blue, 0.05);
    }
    v.clearLines();
    // The shorter way, over the date line. It is seen from both sides.
    try v.addLine(&.{ .{ .latitude = 0, .longitude = 170 }, .{ .latitude = 0, .longitude = -170 } }, .{ .color = .rgb(0, 0, 255) });
    for ([_]f64{ 179, -179 }) |longitude| {
        try e.go(.{ .latitude = 0, .longitude = longitude }, 6);
        for ([_]i32{ 5, 256, 500 }) |x| try expectEqual(0x0000ff, e.pixel(x, 128));
    }
    try e.go(.{ .latitude = 0, .longitude = 0 }, 3);
    for ([_]i32{ 5, 256, 500 }) |x| try expect(e.pixel(x, 128) != 0x0000ff);
}
