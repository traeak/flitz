// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A map of all monitors with this window on it. The buttons put the window on one of them.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;
const Monitor = flitz.Monitor;

const Map = struct {
    widget: flitz.Widget,
    /// What was drawn.
    seen: [Monitor.most + 1]flitz.Rectangle = @splat(.{}),

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .destroy = destroy };

    fn from(w: *flitz.Widget) *Map {
        return @fieldParentPtr("widget", w);
    }

    fn create(parent: *flitz.Group) !*Map {
        const m = try flitz.app.gpa.create(Map);
        m.* = .{ .widget = .{ .vtable = &vtable, .rect = .{}, .label = "" } };
        errdefer m.widget.destroy();
        try m.widget.setStyle(.box, &flitz.boxes.down.symbol);
        try parent.add(&m.widget);
        return m;
    }

    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        flitz.app.gpa.destroy(from(w));
    }

    fn measure(w: *const flitz.Widget) !flitz.Widget.Size {
        // So large that the text fits in the smallest one, unless that is tiny next to the others.
        const text = try common.textRoom(w, "0000 x 0000 at -0000, 0000", 5);
        const all = Monitor.all();
        var size = text;
        var buffer: Monitor.Buffer = undefined;
        for (Monitor.list(&buffer)) |v| {
            size.w = @max(size.w, @divTrunc(text.w * all.w, @max(1, v.rect.w)));
            size.h = @max(size.h, @divTrunc(text.h * all.h, @max(1, v.rect.h)));
        }
        return .{ .w = @min(size.w, 4 * text.w) + 30, .h = @min(size.h, 4 * text.h) + 30 };
    }

    /// Nobody tells when the monitors change, so this looks for it.
    fn look(data: ?*anyopaque) void {
        const m: *Map = @ptrCast(@alignCast(data.?));
        if (!std.meta.eql(m.places(), m.seen)) m.widget.redraw();
        flitz.app.repeatTimeout(0.5, .{ .function = look, .data = data }) catch {};
    }

    fn places(m: *Map) [Monitor.most + 1]flitz.Rectangle {
        var all: [Monitor.most + 1]flitz.Rectangle = @splat(.{});
        var buffer: Monitor.Buffer = undefined;
        const list = Monitor.list(&buffer);
        for (list, all[1..][0..list.len]) |v, *r| r.* = v.rect;
        all[0] = m.widget.topWindow().?.widget().rect;
        return all;
    }

    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        const m = from(w);
        m.seen = m.places();
        try w.drawBox(c);
        const inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
        try c.pushClip(inside);
        defer c.popClip();
        const all = Monitor.all();
        const factor = @min(toFloat(inside.w - 20) / toFloat(all.w), toFloat(inside.h - 20) / toFloat(all.h));
        const left = toFloat(inside.centerX()) - toFloat(all.centerX()) * factor;
        const top = toFloat(inside.centerY()) - toFloat(all.centerY()) * factor;

        var buffer: Monitor.Buffer = undefined;
        const list = Monitor.list(&buffer);
        for (list) |v| {
            const r = small(v.rect, factor, left, top);
            c.color = .gray50;
            c.fillRect(r);
            c.color = .gray85;
            c.fillRect(small(v.work, factor, left, top));
            c.color = .black;
            c.strokeRect(r);
        }
        const own = small(m.seen[0], factor, left, top);
        c.color = .rgb(0xa8, 0xc4, 0xe8);
        c.fillRect(own);
        c.color = .rgb(0x2a, 0x5a, 0x9a);
        c.strokeRect(own);
        c.color = .black;
        for (list, 1..) |v, i| {
            const r = small(v.rect, factor, left, top);
            var text: [120]u8 = undefined;
            const label = std.fmt.bufPrint(&text, "{d}\n{d} x {d} at {d}, {d}\nscale {d}", .{ i, v.rect.w, v.rect.h, v.rect.x, v.rect.y, v.scale }) catch unreachable;
            try c.pushClip(r);
            defer c.popClip();
            try flitz.label.drawText(c, label, r, .{});
        }
    }

    fn small(r: flitz.Rectangle, factor: f32, left: f32, top: f32) flitz.Rectangle {
        const x: i32 = @intFromFloat(@round(left + toFloat(r.x) * factor));
        const y: i32 = @intFromFloat(@round(top + toFloat(r.y) * factor));
        return .init(x, y, @as(i32, @intFromFloat(@round(left + toFloat(r.right()) * factor))) - x, @as(i32, @intFromFloat(@round(top + toFloat(r.bottom()) * factor))) - y);
    }

    fn toFloat(v: i32) f32 {
        return @floatFromInt(v);
    }
};

var window: *flitz.Window = undefined;
var numbers: *flitz.Menu = undefined;

/// The one that was chosen, if it is still there.
fn chosen() Monitor {
    var buffer: Monitor.Buffer = undefined;
    const list = Monitor.list(&buffer);
    return list[@min(numbers.value() orelse 0, list.len - 1)];
}
fn fill(_: *flitz.Widget, _: ?*anyopaque) void {
    window.setFullscreenOn(chosen()) catch |err| flitz.app.fail(err);
}
fn center(_: *flitz.Widget, _: ?*anyopaque) void {
    window.centerOn(chosen()) catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    window = try .create(0, 0, "monitors");
    defer window.destroy();
    const g = &window.group;
    const map: *Map = try .create(g);
    numbers = try .create(.choice, g, .{}, "&Monitor:");
    var buffer: Monitor.Buffer = undefined;
    for (Monitor.list(&buffer), 1..) |_, i| {
        var text: [8]u8 = undefined;
        _ = try numbers.add(std.fmt.bufPrint(&text, "{d}", .{i}) catch unreachable, null, null);
    }
    const buttons = [_]*flitz.Button{ try .create(g, .{}, "&Fill it"), try .create(g, .{}, "In the m&iddle") };
    buttons[0].widget.setCallback(fill, null);
    buttons[1].widget.setCallback(center, null);
    try g.setLayout(column(&.{
        grow(map),
        fixed(row(&.{ fixed(numbers), fixed(buttons[0]), fixed(buttons[1]), grow(space) })),
    }), .{});
    if (!common.isPicture()) try flitz.app.addTimeout(0.5, .{ .function = Map.look, .data = map });
    defer flitz.app.removeTimeout(.{ .function = Map.look, .data = map });
    try common.run(window);
}
