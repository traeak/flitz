// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Two widgets that get their sizes from the font, in a layout. No place and no size in here is a number of pixels: with
//! another font or size everything moves, and the window gets the size that it needs then.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const Size = flitz.Widget.Size;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

fn up(v: f32) i32 {
    return @intFromFloat(@ceil(v));
}

/// The font of a widget, measured.
const Measured = struct {
    font: flitz.Font,
    size: f32,
    ascent: f32,
    descent: f32,

    fn init(w: *const flitz.Widget) !Measured {
        const font = w.style.get(.text_font);
        const size = w.style.get(.text_size);
        const m = try app.fonts.metrics(font, size);
        return .{ .font = font, .size = size, .ascent = m.ascent, .descent = m.descent };
    }
    fn width(m: Measured, text: []const u8) !f32 {
        return app.fonts.width(m.font, m.size, text);
    }
    fn height(m: Measured) f32 {
        return m.ascent + m.descent;
    }
};

fn createWidget(comptime T: type, parent: *flitz.Group, value: T) !*T {
    const t = try app.gpa.create(T);
    t.* = value;
    errdefer t.widget.destroy();
    try t.widget.setStyle(.box, &flitz.boxes.down.symbol);
    try t.widget.setStyle(.color, .white);
    try parent.add(&t.widget);
    return t;
}

/// Text with lines where the font says that things are.
const Specimen = struct {
    widget: flitz.Widget,
    text: []const u8,

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .destroy = destroy };

    fn from(w: *const flitz.Widget) *const Specimen {
        return @fieldParentPtr("widget", w);
    }
    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        app.gpa.destroy(@as(*Specimen, @fieldParentPtr("widget", w)));
    }

    /// The text, with an M on both sides and half a line above and below.
    fn measure(w: *const flitz.Widget) !Size {
        const m: Measured = try .init(w);
        const text = try m.width(from(w).text);
        return w.withPadding(.{ .w = up(text + 2 * try m.width("M")), .h = up(2 * m.height()) }, w.style.get(.box));
    }

    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        const s = from(w);
        const m: Measured = try .init(w);
        try w.drawBox(c);
        const wide = up(try m.width(s.text));
        const left = @divTrunc(w.rect.w - wide, 2);
        const line = @divTrunc(w.rect.h - up(m.height()), 2) + up(m.ascent);
        // The top, the line that the letters stand on, and the bottom.
        const ends = @divTrunc(up(try m.width("M")), 2);
        for ([_]i32{ line - up(m.ascent), line, line + up(m.descent) }, [_]flitz.Color{ .rgb(0x30, 0x80, 0x50), .rgb(0xc0, 0x30, 0x30), .rgb(0x2a, 0x5a, 0x9a) }) |y, color| {
            c.color = color;
            c.drawLine(left - ends, y, left + wide + ends, y);
        }
        // Where each character ends. The place of the next one follows from its neighbors, too.
        c.color = .gray75;
        var x: f32 = @floatFromInt(left);
        var at: usize = 0;
        while (true) {
            const place: i32 = @intFromFloat(@round(x));
            c.drawLine(place, line - up(m.ascent), place, line + up(m.descent));
            if (s.text.len <= at) break;
            x += try app.fonts.widthAt(m.font, m.size, s.text, &at);
        }
        c.color = w.style.get(.text_color);
        c.font = m.font;
        c.size = m.size;
        try c.drawTextLine(s.text, @floatFromInt(left), @floatFromInt(line));
    }
};

/// Names and values. The first column is as wide as the widest name.
const Facts = struct {
    widget: flitz.Widget,
    of: *const Specimen,

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .destroy = destroy };
    const names = [_][]const u8{ "Ascent", "Descent", "Height of a line", "Width of the text", "Width of a digit" };

    fn from(w: *const flitz.Widget) *const Facts {
        return @fieldParentPtr("widget", w);
    }
    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        app.gpa.destroy(@as(*Facts, @fieldParentPtr("widget", w)));
    }

    /// With the gap to the next one, which is as wide as two letters.
    fn firstColumn(m: Measured) !f32 {
        var widest: f32 = 0;
        for (names) |name| widest = @max(widest, try m.width(name));
        return widest + 2 * try m.width("n");
    }

    fn measure(w: *const flitz.Widget) !Size {
        const m: Measured = try .init(w);
        // The digits of most fonts are equally wide, so this has room for any number.
        const wide = try firstColumn(m) + try m.width("00000.00");
        return w.withPadding(.{ .w = up(wide), .h = @as(i32, names.len) * up(m.height()) }, w.style.get(.box));
    }

    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        const m: Measured = try .init(w);
        const about: Measured = try .init(&from(w).of.widget);
        try w.drawBox(c);
        const values = [names.len]f32{ about.ascent, about.descent, about.height(), try about.width(from(w).of.text), try about.width("0") };
        c.color = w.style.get(.text_color);
        c.font = m.font;
        c.size = m.size;
        const left: f32 = flitz.Widget.padding;
        const right = left + try firstColumn(m) + try m.width("00000.00");
        for (names, values, 0..) |name, value, i| {
            const y: f32 = @floatFromInt(flitz.Widget.padding + @as(i32, @intCast(i)) * up(m.height()) + up(m.ascent));
            try c.drawText(name, left, y);
            var buffer: [32]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "{d:.2}", .{value}) catch unreachable;
            // To the right, so that the points are below each other.
            try c.drawText(text, right - try m.width(text), y);
        }
    }
};

const Choice = struct {
    window: *flitz.Window,
    specimen: *Specimen,
    facts: *Facts,
    size: *flitz.Menu,
    bold: *flitz.Button,
    italic: *flitz.Button,

    const sizes = [_]f32{ 10, 12, 16, 24, 36, 60 };

    fn changed(_: *flitz.Widget, data: ?*anyopaque) void {
        const choice: *Choice = @ptrCast(@alignCast(data.?));
        choice.update() catch |err| app.fail(err);
    }

    fn update(choice: *Choice) !void {
        var font: flitz.Font = .times;
        if (choice.bold.widget.flags.state) font = font.bold();
        if (choice.italic.widget.flags.state) font = font.italic();
        const size = sizes[choice.size.value() orelse 0];
        try choice.specimen.widget.setStyle(.text_font, font);
        try choice.specimen.widget.setStyle(.text_size, size);
        // The table goes along, but stays easy to read.
        const smaller = std.math.clamp(size / 2, 12, 24);
        try choice.facts.widget.setStyle(.text_size, smaller);
        // The room between and around them follows the labels of the window.
        try choice.window.widget().setStyle(.label_size, smaller);
        // They want another size now, and with them the window.
        choice.specimen.widget.relayout();
        choice.facts.widget.relayout();
        try choice.window.widget().fit();
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "metrics");
    defer window.destroy();
    const g = &window.group;
    const specimen = try createWidget(Specimen, g, .{ .widget = .{ .vtable = &Specimen.vtable, .rect = .{}, .label = "" }, .text = "Typography" });
    const facts = try createWidget(Facts, g, .{ .widget = .{ .vtable = &Facts.vtable, .rect = .{}, .label = "" }, .of = specimen });
    var choice: Choice = .{
        .window = window,
        .specimen = specimen,
        .facts = facts,
        .size = try .create(.choice, g, .{}, "&Size:"),
        .bold = try .createCheck(g, .{}, "&Bold"),
        .italic = try .createCheck(g, .{}, "&Italic"),
    };
    for (Choice.sizes) |size| {
        var text: [8]u8 = undefined;
        _ = try choice.size.add(std.fmt.bufPrint(&text, "{d}", .{size}) catch unreachable, null, null);
    }
    choice.size.setValue(4);
    choice.size.widget().setCallback(Choice.changed, &choice);
    for ([_]*flitz.Button{ choice.bold, choice.italic }) |b| b.widget.setCallback(Choice.changed, &choice);

    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(choice.size), fixed(choice.bold), fixed(choice.italic), grow(space) })),
        grow(specimen),
        fixed(facts),
    }), .{});
    try choice.update();
    try common.run(window);
}
