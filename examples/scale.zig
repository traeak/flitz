// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Makes everything larger, or only the text, while the program runs. The widgets follow the text as they are measured with its
//! font. Below them is what that gives.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const scales = [_]?f32{ null, 1, 1.25, 1.5, 2, 3 };
const text_scales = [_]f32{ 0.8, 1, 1.25, 1.5, 2 };

const Page = struct {
    window: *flitz.Window,
    everything: *flitz.Menu,
    text: *flitz.Menu,
    keys: *flitz.Menu,
    field: *flitz.Input,
    facts: *Facts,

    fn from(data: ?*anyopaque) *Page {
        return @ptrCast(@alignCast(data.?));
    }
    fn everythingChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        app.setScale(scales[from(data).everything.value() orelse return]);
    }
    fn textChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        app.setTextScale(text_scales[from(data).text.value() orelse return]);
    }
    fn keysChosen(_: *flitz.Widget, data: ?*anyopaque) void {
        app.scale_keys = if (from(data).keys.value() == 0) .everything else .text;
    }

    /// It may have been one of the keys.
    fn changed(data: ?*anyopaque) void {
        const p = from(data);
        p.everything.setValue(for (scales, 0..) |v, i| {
            if (std.meta.eql(v, app.forced_scale)) break i;
        } else null);
        p.text.setValue(for (text_scales, 0..) |v, i| {
            if (v == flitz.Style.text_scale) break i;
        } else null);
        p.facts.widget.redraw();
    }
};

/// Draws its text itself, so it has to be measured here.
const Facts = struct {
    widget: flitz.Widget,
    page: *const Page,

    const lines = 4;
    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .destroy = destroy };

    fn create(group: *flitz.Group, page: *const Page) !*Facts {
        const f = try app.gpa.create(Facts);
        f.* = .{ .page = page, .widget = .{ .vtable = &vtable, .rect = .{} } };
        errdefer f.widget.destroy();
        try group.add(&f.widget);
        return f;
    }
    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        app.gpa.destroy(@as(*Facts, @alignCast(@fieldParentPtr("widget", w))));
    }
    fn measure(w: *const flitz.Widget) flitz.Widget.Error!flitz.Widget.Size {
        const pad = w.scaled(5);
        const room = try common.textRoom(w, "The window: 9999 x 9999 units, 9999 x 9999 pixels", lines);
        return .{ .w = room.w + 2 * pad, .h = room.h + 2 * pad };
    }
    fn draw(w: *flitz.Widget, c: *flitz.Canvas) flitz.Widget.Error!void {
        const f: *const Facts = @alignCast(@fieldParentPtr("widget", w));
        try w.drawBackground(c);
        c.setStyle(w.style, w.flags);
        const m = try app.fonts.metrics(c.font, c.size);
        const pad: f32 = @floatFromInt(w.scaled(5));
        const u: flitz.platform.Units = .{ .scale = app.scaleOf(f.page.window) };
        const field = f.page.field.widget.rect;
        const all = f.page.window.widget().rect;
        var y = pad + m.ascent;
        for (0..lines) |i| {
            var buffer: [100]u8 = undefined;
            const text = switch (i) {
                0 => std.fmt.bufPrint(&buffer, "One unit: {d} pixels", .{u.scale}),
                1 => std.fmt.bufPrint(&buffer, "The text: {d} units, a line of it {d:.1}", .{ c.size, m.ascent + m.descent }),
                2 => std.fmt.bufPrint(&buffer, "The field: {d} x {d} units, {d} x {d} pixels", .{ field.w, field.h, u.length(field.w), u.length(field.h) }),
                else => std.fmt.bufPrint(&buffer, "The window: {d} x {d} units, {d} x {d} pixels", .{ all.w, all.h, u.length(all.w), u.length(all.h) }),
            } catch unreachable;
            try c.drawText(text, pad, y);
            y += m.ascent + m.descent;
        }
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "scale");
    defer window.destroy();
    const g = &window.group;
    var page: Page = undefined;
    page.window = window;
    page.everything = try .create(.choice, g, .{}, "&Everything:");
    page.text = try .create(.choice, g, .{}, "Only the &text:");
    page.keys = try .create(.choice, g, .{}, "&Ctrl with + and -:");
    var buffer: [20]u8 = undefined;
    for (scales) |v| _ = try page.everything.add(if (v) |n| try std.fmt.bufPrint(&buffer, "{d} %", .{100 * n}) else "As at the start", null, null);
    for (text_scales) |v| _ = try page.text.add(try std.fmt.bufPrint(&buffer, "{d} %", .{@round(100 * v)}), null, null);
    for ([_][]const u8{ "Everything", "Only the text" }) |name| _ = try page.keys.add(name, null, null);
    page.keys.setValue(0);
    page.everything.widget().setCallback(Page.everythingChosen, &page);
    page.text.widget().setCallback(Page.textChosen, &page);
    page.keys.widget().setCallback(Page.keysChosen, &page);

    page.field = try .create(g, .{}, "&Name:");
    try page.field.setText("Some text");
    const check: *flitz.Button = try .createCheck(g, .{}, "A &mark");
    check.widget.flags.state = true;
    const button: *flitz.Button = try .create(g, .{}, "&Push");
    const slider: *flitz.Slider = try .create(.horizontal, g, .{}, "");
    slider.ticks = .{ .below = true };
    page.facts = try .create(g, &page);
    app.scale_callback = .{ .function = Page.changed, .data = &page };
    Page.changed(&page);
    try g.setLayout(column(&.{
        fixed(page.everything),
        fixed(page.text),
        fixed(page.keys),
        fixed(page.field),
        fixed(row(&.{ fixed(check), fixed(button), grow(slider) })),
        fixed(page.facts),
        grow(space),
    }), .{});
    try common.run(window);
}
