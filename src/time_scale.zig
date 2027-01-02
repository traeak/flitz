// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Times beside each other, as a Timeline and a WaveView have them at the top, and a marker that shows one of them.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Widget = @import("Widget.zig");

const Error = Widget.Error;

/// What the numbers are.
pub const Unit = enum {
    plain,
    /// Shown as 1:05 or 1:00:00.
    seconds,
};

/// Which part of the times is where.
pub const Scale = struct {
    unit: Unit,
    first: f64,
    last: f64,
    /// How many pixels one of the unit has.
    zoom: f64,
    view: Rectangle,
    /// How many pixels are hidden before the view.
    hidden: i32,

    /// From the start of the content.
    pub fn pixels(s: Scale, value: f64) i32 {
        return @intFromFloat(@round(std.math.clamp((value - s.first) * s.zoom, -(1 << 29), 1 << 29)));
    }
    pub fn xOf(s: Scale, value: f64) i32 {
        return s.view.x - s.hidden + s.pixels(value);
    }
    pub fn valueAt(s: Scale, x: i32) f64 {
        return s.first + @as(f64, @floatFromInt(x - s.view.x + s.hidden)) / s.zoom;
    }

    /// Room for the widest one, and a gap.
    fn step(s: Scale, w: *const Widget) Error!f64 {
        var wide: f32 = 0;
        // Large times have fewer digits after the point. With smaller steps some would be the same number.
        const least = @max(@abs(s.first), @abs(s.last)) / (1 << 50) * s.zoom;
        var out = tickStep(s.unit, s.zoom, @max(least, @as(f64, @floatFromInt(w.scaled(20)))));
        // More digits need more room, but then there are less.
        for (0..3) |_| {
            for ([_]f64{ s.first, s.last }) |v| {
                var buffer: [48]u8 = undefined;
                wide = @max(wide, @ceil(try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), write(&buffer, s.unit, v, out))));
            }
            out = tickStep(s.unit, s.zoom, @max(least, wide + @as(f32, @floatFromInt(w.scaled(16)))));
        }
        return out;
    }

    /// Writes the times into "head", and draws lines below them in the view. The canvas has the font for that.
    pub fn draw(s: Scale, w: *const Widget, c: *Canvas, head: Rectangle) Error!void {
        const r = s.view;
        const back = w.style.get(.color);
        const fades: f32 = if (w.reallyActive()) 0 else 0.5;
        const line = w.style.get(.text_color).lerp(back, fades).lerp(back, 0.85);
        const ink = w.style.get(.label_color).lerp(w.style.get(.button_color), fades);
        const ascent = @ceil((try app.fonts.metrics(c.font, c.size)).ascent);
        const by = try s.step(w);
        var n = @ceil(@max(s.first, s.valueAt(r.x) - by) / by - 1e-9);
        const until = @min(s.last, s.valueAt(r.right()) + by);
        while (n * by <= until + by * 1e-9) : (n += 1) {
            const x = s.xOf(n * by);
            {
                try c.pushClip(r);
                defer c.popClip();
                c.color = line;
                c.fillRect(.init(x, r.y, 1, r.h));
            }
            try c.pushClip(head);
            defer c.popClip();
            c.color = ink;
            c.fillRect(.init(x, head.bottom() - w.scaled(4), 1, w.scaled(4)));
            var buffer: [48]u8 = undefined;
            try c.drawText(write(&buffer, s.unit, n * by, by), @floatFromInt(x + w.scaled(3)), @as(f32, @floatFromInt(head.y + w.scaled(2))) + ascent);
        }
    }

    /// Over all of the view, with something to hold in "head".
    pub fn drawMarker(s: Scale, w: *const Widget, c: *Canvas, head: Rectangle, value: f64) Error!void {
        const r = s.view;
        const x = s.xOf(value);
        try c.pushClip(.init(r.x, head.y, r.w, r.bottom() - head.y));
        defer c.popClip();
        c.color = w.style.get(.selection_color).lerp(w.style.get(.color), if (w.reallyActive()) 0 else 0.5);
        c.fillRect(.init(x, head.y, 1, r.bottom() - head.y));
        const middle = @as(f32, @floatFromInt(x)) + 0.5;
        const low: f32 = @floatFromInt(head.bottom());
        const size: f32 = @floatFromInt(w.scaled(5));
        try c.addVertex(middle - size, low - 2 * size);
        try c.addVertex(middle + size, low - 2 * size);
        try c.addVertex(middle + size, low - size);
        try c.addVertex(middle, low);
        try c.addVertex(middle - size, low - size);
        try c.fillPath();
    }
};

/// How high the part with the times is.
pub fn height(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))) + w.scaled(10);
}

/// How far the times that are written are from each other. There is room for "least" pixels.
fn tickStep(unit: Unit, zoom: f64, room: f64) f64 {
    const wanted = room / zoom;
    if (unit == .seconds and 1 < wanted) {
        for ([_]f64{ 2, 5, 10, 15, 30, 60, 120, 300, 600, 900, 1800, 3600, 7200, 10800, 21600, 43200, 86400 }) |s| if (wanted <= s) return s;
    }
    const power = std.math.pow(f64, 10, @floor(@log10(wanted)));
    for ([_]f64{ 1, 2, 5 }) |k| if (wanted <= k * power * (1 + 1e-9)) return k * power;
    return 10 * power;
}

/// With as many digits as the step needs, but fewer if the number is so large that it does not have them.
pub fn write(buffer: *[48]u8, unit: Unit, value: f64, step: f64) []const u8 {
    var digits: usize = @intFromFloat(std.math.clamp(@ceil(-@log10(step) - 1e-9), 0, 12));
    // Not more than fit there.
    const v = std.math.clamp(value, -1e15, 1e15);
    if (unit == .plain) return std.fmt.bufPrint(buffer, "{d:.[1]}", .{ if (@abs(v) < step / 1000) 0 else v, digits }) catch unreachable;
    while (0 < digits and 1e18 < @abs(v) * std.math.pow(f64, 10, @floatFromInt(digits))) digits -= 1;
    const power = std.math.pow(f64, 10, @floatFromInt(digits));
    const all: u64 = @intFromFloat(@round(@abs(v) * power));
    const whole: u64 = @intFromFloat(power);
    const seconds = all / whole;
    const sign = if (v < 0 and all != 0) "-" else "";
    var out: std.Io.Writer = .fixed(buffer);
    (if (seconds < 3600)
        out.print("{s}{d}:{d:0>2}", .{ sign, seconds / 60, seconds % 60 })
    else
        out.print("{s}{d}:{d:0>2}:{d:0>2}", .{ sign, seconds / 3600, seconds / 60 % 60, seconds % 60 })) catch unreachable;
    if (0 < digits) out.print(".{d:0>[1]}", .{ all % whole, digits }) catch unreachable;
    return out.buffered();
}

test tickStep {
    const same = std.testing.expectApproxEqRel;
    for ([_]struct { Unit, f64, f64 }{
        // Zoom, for 50 pixels.
        .{ .plain, 50, 1 },
        .{ .plain, 49, 2 },
        .{ .plain, 10, 5 },
        .{ .plain, 9, 10 },
        .{ .plain, 5000, 0.01 },
        .{ .plain, 0.01, 5000 },
        .{ .seconds, 60, 1 },
        .{ .seconds, 40, 2 },
        .{ .seconds, 4, 15 },
        .{ .seconds, 1, 60 },
        .{ .seconds, 0.01, 7200 },
        .{ .seconds, 300, 0.2 },
        .{ .seconds, 0.0001, 500000 },
    }) |case| try same(case[2], tickStep(case[0], case[1], 50), 1e-9);
}

test write {
    var buffer: [48]u8 = undefined;
    for ([_]struct { Unit, f64, f64, []const u8 }{
        .{ .plain, 3, 1, "3" },
        .{ .plain, 0.30000000000000004, 0.1, "0.3" },
        .{ .plain, -0.25, 0.05, "-0.25" },
        .{ .plain, -1e-17, 0.1, "0.0" },
        .{ .plain, 2000, 1000, "2000" },
        .{ .seconds, 5, 1, "0:05" },
        .{ .seconds, 65, 5, "1:05" },
        .{ .seconds, 3725, 5, "1:02:05" },
        .{ .seconds, 59.96, 0.1, "1:00.0" },
        .{ .seconds, -61.5, 0.5, "-1:01.5" },
        .{ .seconds, -1e-9, 0.5, "0:00.0" },
        .{ .seconds, 1e300, 1, "277777777777:46:40" },
        .{ .seconds, 1e300, 1e-12, "277777777777:46:40.000" },
        .{ .seconds, -1.7e9, 2e-11, "-472222:13:20.00000000" },
    }) |case| try std.testing.expectEqualStrings(case[3], write(&buffer, case[0], case[1], case[2]));
}
