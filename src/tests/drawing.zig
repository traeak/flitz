// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lines, curves and boxes.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const expectText = std.testing.expectEqualStrings;

test "every box in every state and size stays inside its rectangle" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 60, 60);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    inline for (.{ "none", "flat", "border_frame", "down", "up", "thin_down", "thin_up", "engraved", "embossed", "border", "highlight_up", "highlight_down", "round_down", "round_up", "plastic_down", "plastic_up" }) |name| {
        const symbol = &@field(flitz.boxes, name).symbol;
        for ([_]flitz.Flags{ .{}, .{ .pushed = true }, .{ .inactive_r = true }, .{ .invisible = true }, .{ .highlight = true } }) |flags| {
            for ([_]i32{ 0, 1, 2, 3, 7, 40 }) |w| for ([_]i32{ 0, 1, 2, 3, 16, 40 }) |h| {
                @memset(surface.pixels, 0x123456);
                c.setStyle(&flitz.Style.default, flags);
                const r: flitz.Rectangle = .init(10, 10, w, h);
                try symbol.draw(&c, r);
                for (0..60) |y| for (0..60) |x| {
                    const inside = r.contains(@intCast(x), @intCast(y));
                    const pixel = surface.at(@intCast(x), @intCast(y));
                    if (!inside and pixel != 0x123456) {
                        std.debug.print("{s} {d}x{d} painted {d},{d}\n", .{ name, w, h, x, y });
                        return error.PaintedOutside;
                    }
                    if (inside and symbol.fills_rectangle and !flags.invisible) try expect(pixel != 0x123456);
                };
            };
        }
    }
}

test "shadow, round and diamond boxes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 60, "test");
    defer window.destroy();
    const w: *flitz.Widget = try .create(&window.group, .init(10, 10, 41, 41), "");
    try w.setStyle(.color, .yellow);
    try window.show();
    const Case = struct { box: *const flitz.Symbol, corner: bool, edge: bool };
    const boxes = flitz.boxes;
    for ([_]Case{
        .{ .box = &boxes.shadow.symbol, .corner = true, .edge = true },
        .{ .box = &boxes.rounded.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.rounded_shadow.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.rounded_flat.symbol, .corner = false, .edge = false },
        .{ .box = &boxes.diamond_up.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.diamond_down.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.oval.symbol, .corner = false, .edge = true },
    }, 0..) |case, number| {
        try w.setStyle(.box, case.box);
        w.redraw();
        for ([_]u32{ 41, 40, 9, 5, 2, 1 }) |size| {
            w.resize(.init(10, 10, @intCast(size), @intCast(size)));
            window.widget().redraw();
            try app.check();
            // Nothing outside.
            for (0..60) |y| for (0..60) |x| {
                if (10 <= x and 10 <= y and x < 10 + size and y < 10 + size) continue;
                if (window.surface.at(@intCast(x), @intCast(y)) == 0xe0e0e0) continue;
                std.debug.print("box {d} with size {d} draws at {d}, {d}\n", .{ number, size, x, y });
                return error.TestUnexpectedResult;
            };
        }
        w.resize(.init(10, 10, 41, 41));
        window.widget().redraw();
        try app.check();
        try expectEqual(flitz.Color.yellow.pixel(), window.surface.at(30, 30));
        try expectEqual(case.corner, window.surface.at(10, 10) != 0xe0e0e0);
        try expectEqual(case.edge, window.surface.at(30, 10) != flitz.Color.yellow.pixel());
    }
}

/// A canvas of its own, white with black ink.
const Paper = struct {
    surface: flitz.Surface,
    c: flitz.Canvas,

    fn start(p: *Paper, w: i32, h: i32, scale: f32) !void {
        p.surface = .{ .scale = scale };
        try p.surface.resize(testing.allocator, flitz.Surface.count(w, scale), flitz.Surface.count(h, scale));
        p.c = .init(testing.allocator, &p.surface, &app.fonts);
        p.clear();
    }
    fn stop(p: *Paper) void {
        p.c.deinit();
        p.surface.deinit(testing.allocator);
    }
    fn clear(p: *Paper) void {
        p.c.color = .white;
        p.c.fillRect(.init(0, 0, 10000, 10000));
        p.c.color = .black;
        p.c.line = .{};
    }
    /// From 0 to 255.
    fn ink(p: *const Paper, x: usize, y: usize) u32 {
        return 255 - (p.surface.at(@intCast(x), @intCast(y)) & 0xff);
    }
    fn total(p: *const Paper) f64 {
        var sum: f64 = 0;
        const all = p.surface.bounds();
        for (0..@intCast(all.h)) |y| for (0..@intCast(all.w)) |x| {
            sum += @floatFromInt(p.ink(x, y));
        };
        return sum / 255;
    }
    /// '#' is black, '.' is white, and '+' is between.
    fn expectRow(p: *const Paper, y: usize, wanted: []const u8) !void {
        var found: [100]u8 = undefined;
        for (found[0..wanted.len], 0..) |*to, x| to.* = switch (p.ink(x, y)) {
            0 => '.',
            255 => '#',
            else => '+',
        };
        try expectText(wanted, found[0..wanted.len]);
    }
    fn trace(p: *Paper, points: []const [2]f32) !void {
        for (points) |v| try p.c.addVertex(v[0], v[1]);
    }
};

test "lines of any width, and shapes with corners far away" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    const inf = std.math.inf(f32);
    for ([_]f32{ -inf, -5, 0, 1e10, 1e19, 1e20, 1e30, std.math.floatMax(f32), inf }) |width| {
        for (std.enums.values(flitz.Line.Cap)) |cap| for (std.enums.values(flitz.Line.Join)) |join| {
            for ([_]flitz.Line.Dashes{ .solid, .dash_dot }) |dashes| {
                c.line = .{ .width = width, .cap = cap, .join = join, .dashes = dashes };
                try p.trace(&.{ .{ 5, 5 }, .{ 30, 12 }, .{ 8, 35 } });
                try c.strokePath();
            }
        };
    }
    p.clear();
    try p.trace(&.{ .{ 10, 10 }, .{ 20, 1e30 }, .{ 30, 10 } });
    try c.fillPath();
    try testing.expectEqual(255, p.ink(20, 39));
    try testing.expectEqual(0, p.ink(35, 39));
}

test "corners and ends of lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    const square = [_][2]f32{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } };

    // The middle of the line is on the path.
    c.line.width = 4;
    try p.trace(&square);
    try c.closePath();
    try c.strokePath();
    try p.expectRow(7, "........................................");
    for ([_]usize{ 8, 11, 28, 31 }) |y| try p.expectRow(y, "........########################........");
    for ([_]usize{ 12, 20, 27 }) |y| try p.expectRow(y, "........####................####........");
    try expectEqual(24 * 24 - 16 * 16, p.total());
    // In the other direction it is the same, and with an outline of its own.
    for (0..2) |i| {
        p.clear();
        c.line.width = 4;
        for (0..4) |n| try c.addVertex(square[3 - n][0], square[3 - n][1]);
        if (i == 0) {
            try c.closePath();
            try c.strokePath();
        } else {
            c.color = .white;
            try c.fillStrokePath(.black);
            try expect(c.color == flitz.Color.white);
        }
        try expectEqual(24 * 24 - 16 * 16, p.total());
    }
    // Not closed: without the last side, and without the corners at its ends.
    p.clear();
    c.line.width = 4;
    try p.trace(&square);
    try c.strokePath();
    try expectEqual(24 * 24 - 16 * 16 - 4 * 20, p.total());

    // How much of the 2 x 2 pixels at each corner is there: half, and a quarter of a circle.
    for ([_]flitz.Line.Join{ .bevel, .round }, [_]f64{ 2, std.math.pi }) |join, part| {
        p.clear();
        c.line = .{ .width = 4, .join = join };
        try p.trace(&square);
        try c.closePath();
        try c.strokePath();
        try std.testing.expectApproxEqAbs(24 * 24 - 16 * 16 - 4 * (4 - part), p.total(), 0.3);
        try expect(p.ink(8, 8) < 130 and p.ink(31, 31) < 130);
    }

    // The ends.
    for ([_]flitz.Line.Cap{ .flat, .square, .round }, [_]f64{ 0, 16, 4 * std.math.pi }) |cap, more| {
        p.clear();
        c.line = .{ .width = 4, .cap = cap };
        try p.trace(&.{ .{ 10, 20 }, .{ 30, 20 } });
        try c.strokePath();
        try std.testing.expectApproxEqAbs(80 + more, p.total(), 0.3);
        if (cap == .square) try p.expectRow(18, "........########################........");
        if (cap == .round) try expect(p.ink(8, 18) < 100 and 200 < p.ink(8, 19) and p.ink(7, 19) == 0);
        // A place without a length only has ends.
        p.clear();
        c.line = .{ .width = 4, .cap = cap };
        try p.trace(&.{ .{ 10, 20 }, .{ 10, 20 } });
        try c.strokePath();
        try std.testing.expectApproxEqAbs(more, p.total(), 0.3);
    }

    // Many short parts look like one long one, as no pixel gets the color twice.
    var pictures: [2][1600]u32 = undefined;
    for (&pictures, [_]usize{ 1, 37 }) |*picture, n| {
        p.clear();
        c.line.width = 3;
        for (0..n + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
            try c.addVertex(5 + 28 * t, 6 + 17 * t);
        }
        try c.strokePath();
        for (picture, 0..) |*v, i| v.* = p.ink(i % 40, i / 40);
    }
    for (pictures[0], pictures[1]) |a, b| try expect(@max(a, b) - @min(a, b) <= 3);

    // A tip that would be very long is cut off, but not one that is just long.
    for ([_]f32{ 0.2, 3, 4 }, [_]bool{ false, false, true }) |apart, has_tip| {
        p.clear();
        c.line.width = 2;
        try p.trace(&.{ .{ 2, 20 }, .{ 20, 20 }, .{ 2, 20 + apart } });
        try c.strokePath();
        try expectEqual(has_tip, 0 < p.ink(24, 20));
    }

    // Large ones are drawn in several tiles, which nobody can see.
    var large: Paper = undefined;
    try large.start(400, 300, 1);
    defer large.stop();
    large.c.line = .{ .width = 8, .join = .round };
    try large.trace(&.{ .{ 20, 20 }, .{ 380, 20 }, .{ 380, 280 }, .{ 20, 280 } });
    try large.c.closePath();
    try large.c.strokePath();
    try std.testing.expectApproxEqAbs(368 * 268 - 352 * 252 - (4 - std.math.pi) * 4 * 4, large.total(), 0.5);
    large.clear();
    large.c.line.width = 9;
    try large.trace(&.{ .{ 20, 20 }, .{ 380, 260 } });
    try large.c.strokePath();
    try std.testing.expectApproxEqAbs(9 * @sqrt(360.0 * 360 + 240 * 240), large.total(), 3);

    // The width does not grow with the matrix, but with the scale of the screen.
    p.clear();
    c.line.width = 2;
    try c.pushMatrix();
    c.scale(10, 10);
    try p.trace(&.{ .{ 1, 2 }, .{ 3, 2 } });
    try c.strokePath();
    c.popMatrix();
    try expectEqual(40, p.total());
}

test "dashes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    const Case = struct { flitz.Line, []const u8 };
    // From 4 to 24, with a line of width 2 and with a thin one, which also has the pixel at its end.
    for ([_]Case{
        .{ .{ .width = 2, .dashes = .dash }, "....######..######..####................" },
        .{ .{ .width = 2, .dashes = .dot }, "....##..##..##..##..##.................." },
        .{ .{ .width = 2, .dashes = .dash_dot }, "....######..##..######.................." },
        .{ .{ .width = 2, .dashes = .dash_dot_dot }, "....######..##..##..####................" },
        .{ .{ .width = 2, .cap = .square, .dashes = .dash }, "...######..######..######..............." },
        .{ .{ .width = 2, .cap = .square, .dashes = .dot }, "...##..##..##..##..##..................." },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 5, 1 } } }, "....#####.#####.#####.##................" },
        // An odd number of them: what was drawn is not drawn the next time.
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{3} } }, "....###...###...###...##................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 1, 2, 3 } } }, "....#..###.##...#..###.#................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 4, -7, 2, 3 } } }, "....######...######...##................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{} } }, "....####################................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 0, 0 } } }, "....####################................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ std.math.nan(f32), 2 } } }, "........................................" },
        .{ .{ .dashes = .dash }, "....###.###.###.###.###.#..............." },
        .{ .{ .dashes = .dot }, "....#.#.#.#.#.#.#.#.#.#.#..............." },
        .{ .{ .cap = .round, .dashes = .dot }, "....#.#.#.#.#.#.#.#.#.#.#..............." },
        .{ .{ .dashes = .{ .lengths = &.{ 4, 4 } } }, "....####....####....####................" },
    }) |case| {
        const line, const wanted = case;
        p.clear();
        c.line = line;
        try p.trace(&.{ .{ 4, 20 }, .{ 24, 20 } });
        try c.strokePath();
        errdefer std.debug.print("{any}\n", .{line});
        try p.expectRow(20, wanted);
        // The same downwards, and in the other direction.
        for (wanted, 0..) |v, i| if (v != '.' and line.cap == .flat) try expect(0 < p.ink(i, 20));
        p.clear();
        c.line = line;
        try p.trace(&.{ .{ 20, 4 }, .{ 20, 11 }, .{ 20, 24 } });
        try c.strokePath();
        for (wanted, 0..) |v, i| try expectEqual(v == '#', p.ink(20, i) == 255);
    }

    // Around a corner, where a dash has the same corner as a whole line.
    p.clear();
    c.line = .{ .width = 2, .dashes = .{ .lengths = &.{ 6, 4 } } };
    try p.trace(&.{ .{ 7, 10 }, .{ 20, 10 }, .{ 20, 30 } });
    try c.strokePath();
    try p.expectRow(9, ".......######....####...................");
    try p.expectRow(12, "...................##...................");
    try p.expectRow(13, "........................................");

    // All around: the last dash goes on in the first one, with a corner there, and not if there is a gap.
    for ([_]f32{ 12, 10, 15 }, [_]bool{ true, true, false }) |length, has_corner| {
        p.clear();
        c.line = .{ .width = 2, .dashes = .{ .lengths = &.{ length, 5 } } };
        try p.trace(&.{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } });
        try c.closePath();
        try c.strokePath();
        try expectEqual(has_corner, p.ink(9, 9) == 255);
        try expectEqual(255, p.ink(10, 9));
    }
    p.clear();
    c.line = .{ .width = 2, .dashes = .{ .lengths = &.{ 1000, 5 } } };
    try p.trace(&.{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } });
    try c.closePath();
    try c.strokePath();
    try expectEqual(22 * 22 - 18 * 18, p.total());

    // Round dots are circles.
    p.clear();
    c.line = .{ .width = 6, .cap = .round, .dashes = .dot };
    try p.trace(&.{ .{ 6, 20 }, .{ 32, 20 } });
    try c.strokePath();
    try std.testing.expectApproxEqAbs(3 * 9 * std.math.pi, p.total(), 1.5);

    // Square ones are turned as the line is.
    p.clear();
    c.line = .{ .width = 8, .cap = .square, .dashes = .{ .lengths = &.{ 0, 100 } } };
    try p.trace(&.{ .{ 20, 20 }, .{ 30, 30 } });
    try c.strokePath();
    try expect(0 < p.ink(14, 20) and p.ink(16, 16) < 255);
    try std.testing.expectApproxEqAbs(64, p.total(), 0.5);

    // Two parts each begin with a dash.
    p.clear();
    c.line = .{ .dashes = .{ .lengths = &.{ 4, 3 } } };
    try p.trace(&.{ .{ 2, 5 }, .{ 7, 5 } });
    try c.endPart();
    try c.endPart();
    try p.trace(&.{ .{ 2, 8 }, .{ 7, 8 } });
    try c.strokePath();
    for ([_]usize{ 5, 8 }) |y| try p.expectRow(y, "..####..........");

    // Lines that nobody could see all of do not take forever.
    for ([_]f32{ 0, 1 }) |width| {
        p.clear();
        c.line = .{ .width = width, .dashes = .{ .lengths = &.{ 0.0001, 0.0001 } } };
        try p.trace(&.{ .{ 0, 5 }, .{ 40, 5 } });
        try c.strokePath();
        c.line.dashes = .dash;
        try p.trace(&.{ .{ 0, 15 }, .{ 1e12, 15 } });
        try c.strokePath();
        try expect(0 < p.ink(20, 5) and 0 < p.ink(20, 15));
    }

    // With two pixels for each unit.
    var large: Paper = undefined;
    try large.start(20, 20, 2);
    defer large.stop();
    for ([_]f32{ 0, 1 }) |width| {
        large.clear();
        large.c.line = .{ .width = width, .dashes = .dash };
        // The middle of a thin line is that of the pixel.
        const y: f32 = if (width == 0) 5 else 5.5;
        try large.trace(&.{ .{ 2, y }, .{ 10, y } });
        try large.c.strokePath();
        try large.expectRow(10, if (width == 0) "....######..######..##......" else "....######..######..........");
        try large.expectRow(11, if (width == 0) "....######..######..##......" else "....######..######..........");
        try large.expectRow(12, "............................");
    }
}

test "curves, pies and chords" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(100, 100, 1);
    defer p.stop();
    const c = &p.c;
    // Nearly a quarter of a circle.
    const k = 80 * 0.5522848;
    try c.addVertex(10, 10);
    try c.addCurve(.{ .{ 90, 10 }, .{ 90, 10 + k }, .{ 10 + k, 90 }, .{ 10, 90 } });
    try expect(c.points.items.len < 40);
    try expectEqual(flitz.Canvas.Point{ .x = 10, .y = 90 }, c.points.getLast());
    for (c.points.items[1..]) |v| try std.testing.expectApproxEqAbs(80, std.math.hypot(v.x - 10, v.y - 10), 0.05);
    try c.fillPath();
    const quarter = 80 * 80 * std.math.pi / 4.0;
    try std.testing.expectApproxEqAbs(quarter, p.total(), 8);
    // More pixels need more points, and a straight one needs none.
    try c.pushMatrix();
    c.scale(100, 100);
    try c.addCurve(.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 } });
    c.popMatrix();
    try expect(20 < c.points.items.len);
    try c.strokePath();
    try c.addCurve(.{ .{ 0, 0 }, .{ 10, 10 }, .{ 20, 20 }, .{ 30, 30 } });
    try expectEqual(2, c.points.items.len);
    try c.strokePath();
    try c.addCurve(.{ .{ 0, 0 }, .{ 1e30, 0 }, .{ std.math.nan(f32), 0 }, .{ 1, 1 } });
    try expect(c.points.items.len < 1002);
    c.points.clearRetainingCapacity();

    p.clear();
    try c.addPie(-70, -70, 160, 160, 0, -90);
    try c.fillPath();
    try std.testing.expectApproxEqAbs(quarter, p.total(), 8);
    p.clear();
    try c.addChord(-70, -70, 160, 160, 0, -90);
    try c.fillPath();
    try std.testing.expectApproxEqAbs(quarter - 80 * 80 / 2, p.total(), 8);
    // Each is a part of its own.
    p.clear();
    try p.trace(&.{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 0, 10 } });
    try c.addPie(20, 0, 20, 20, 0, 360);
    try c.addChord(50, 0, 20, 20, 0, 360);
    try c.fillPath();
    try std.testing.expectApproxEqAbs(100 + 2 * 100 * std.math.pi, p.total(), 5);
}

test "boxes and lines that are set" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    for ([_]*const flitz.Symbol{ &flitz.boxes.rounded.symbol, &flitz.boxes.oval.symbol, &flitz.boxes.round_up.symbol }) |box| {
        p.clear();
        try box.draw(c, .init(0, 0, 40, 40));
        const before = p.total();
        p.clear();
        c.line = .{ .width = 5, .cap = .round, .dashes = .dot };
        try box.draw(c, .init(0, 0, 40, 40));
        try expectEqual(before, p.total());
        try expectEqual(5, c.line.width);
        try expect(c.line.dashes == .dot);
    }
}

test "a side through the corner of the surface" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 300, 300);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    // The first side goes through 0,0.
    try c.addVertex(-1, 15);
    try c.addVertex(60, -900);
    try c.addVertex(200, 200);
    try c.fillPath();
}
