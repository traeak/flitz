// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Numbers in columns and rows that are shown as colors, such as how much happens at each hour of each day. It asks the program only
//! for the numbers that are in view.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Font = @import("fonts.zig").Font;
const GradientInput = @import("GradientInput.zig");
const Group = @import("Group.zig");
const ScrollArea = @import("ScrollArea.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const HeatMap = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

pub const Stop = GradientInput.Stop;

/// From few to many. One color that gets darker is easy to read for everybody.
const usual_stops = [_]Stop{
    .{ .at = 0, .color = .rgb(0xe8, 0xf1, 0xfc) },
    .{ .at = 0.55, .color = .rgb(0x3f, 0x8f, 0xe6) },
    .{ .at = 1, .color = .rgb(0x0c, 0x2f, 0x66) },
};

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// Null if there is none.
        value: *const fn (*anyopaque, column: usize, row: usize) ?f64,
        /// These only have to be valid until the next one is asked for. There are no @ codes in them.
        columnName: ?*const fn (*anyopaque, usize) Error![]const u8 = null,
        rowName: ?*const fn (*anyopaque, usize) Error![]const u8 = null,
    };
};

pub const Cell = struct { column: usize, row: usize };

pub const Reason = enum {
    /// Another cell is selected.
    selected,
    /// A double click on a cell, or the enter key if when.enter_key is set.
    activated,
};

group: Group,
/// Change them with setSource().
source: ?Source = null,
columns: usize = 0,
rows: usize = 0,
/// Numbers outside of this have the first or the last color. Change it with setRange().
minimum: f64 = 0,
maximum: f64 = 1,
/// Change them with setStops().
stops: std.ArrayList(Stop) = .empty,
/// After the point, for numbers that are written.
digits: u8 = 0,
/// Writes the numbers into the cells that have room for them.
shows_numbers: bool = false,
/// What the colors mean, below the cells.
has_legend: bool = true,
/// All cells are as wide as they are high. Else they fill the widget.
square: bool = false,
/// Change it with select().
selected: ?Cell = null,
/// Why it called back.
reason: Reason = .selected,
area: ScrollArea,
/// Of all cells.
grid: Widget.Size = .{ .w = 0, .h = 0 },
/// The widest ones, and what they were measured with. Null if that has to be done again.
names: ?struct { row: i32, column: i32, font: Font, size: f32 } = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back when the user selects a cell.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*HeatMap {
    const h = try app.gpa.create(HeatMap);
    h.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &h.group.widget;
    errdefer w.destroy();
    h.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try h.stops.appendSlice(app.gpa, &usual_stops);
    try h.area.init(&h.group);
    h.area.mirrors = true;
    try parent.add(w);
    return h;
}

fn from(w: *Widget) *HeatMap {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const h = from(w);
    h.group.deinit();
    h.stops.deinit(app.gpa);
    app.gpa.destroy(h);
}

/// The context has to live as long as the widget, or until there is another one.
pub fn setSource(h: *HeatMap, source: ?Source, columns: usize, rows: usize) void {
    h.source = source;
    h.columns = if (source == null or rows == 0) 0 else columns;
    h.rows = if (h.columns == 0) 0 else rows;
    if (h.selected) |s| {
        if (h.columns <= s.column or h.rows <= s.row) h.selected = null;
    }
    h.names = null;
    h.group.widget.relayout();
    h.group.widget.redraw();
}

/// For the first and the last color. Call redraw() of the widget if only the numbers have changed.
pub fn setRange(h: *HeatMap, minimum: f64, maximum: f64) void {
    if (minimum == h.minimum and maximum == h.maximum) return;
    h.minimum = minimum;
    h.maximum = maximum;
    h.group.widget.redraw();
}

/// Copies them, at least one, such as those of a GradientInput. They must be in their order.
pub fn setStops(h: *HeatMap, new: []const Stop) Error!void {
    std.debug.assert(0 < new.len);
    try h.stops.ensureTotalCapacity(app.gpa, new.len);
    h.stops.clearRetainingCapacity();
    h.stops.appendSliceAssumeCapacity(new);
    h.group.widget.redraw();
}

pub fn colorOf(h: *const HeatMap, value: f64) Color {
    const range = h.maximum - h.minimum;
    const at = if (range == 0) 0 else (value - h.minimum) / range;
    return GradientInput.colorAt(h.stops.items, @floatCast(at));
}

/// Does not call back.
pub fn select(h: *HeatMap, to: ?Cell) void {
    if (std.meta.eql(to, h.selected)) return;
    h.selected = to;
    h.group.widget.redraw();
}

/// Scrolls until this cell is seen.
pub fn reveal(h: *HeatMap, cell: Cell) Error!void {
    const w = &h.group.widget;
    if (w.layout_damage.any()) try w.layout();
    h.area.reveal(h.inContent(cell));
}

/// This may call back, so do nothing after it.
fn tell(h: *HeatMap, reason: Reason) void {
    h.reason = reason;
    if (reason == .selected) h.group.widget.tellChange() else h.group.widget.doCallback();
}

// Places

fn lineHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.label_font), w.style.get(.label_size));
    return @intFromFloat(@ceil(m.ascent + m.descent));
}

fn textWidth(w: *const Widget, text: []const u8) Error!i32 {
    return @intFromFloat(@ceil(try app.fonts.width(w.style.get(.label_font), w.style.get(.label_size), text)));
}

fn leastCell(w: *const Widget) i32 {
    return w.scaled(10);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = w.scaled(300) + 1000 - inside.w, .h = w.scaled(160) + 1000 - inside.h };
}

fn legendHeight(h: *const HeatMap) Error!i32 {
    const w = &h.group.widget;
    return if (h.has_legend) try lineHeight(w) + w.scaled(8) else 0;
}

fn headerHeight(h: *const HeatMap) Error!i32 {
    const w = &h.group.widget;
    return if (h.names != null and 0 < h.names.?.column) try lineHeight(w) + w.scaled(2) else 0;
}

fn layout(w: *Widget) Error!void {
    const h = from(w);
    try Widget.layoutDefault(w);
    const font = w.style.get(.label_font);
    const size = w.style.get(.label_size);
    if (h.names == null or h.names.?.font != font or h.names.?.size != size) {
        var most: [2]i32 = .{ 0, 0 };
        if (h.source) |s| {
            if (s.vtable.rowName) |name| for (0..h.rows) |i| {
                most[0] = @max(most[0], try textWidth(w, try name(s.context, i)));
            };
            if (s.vtable.columnName) |name| for (0..h.columns) |i| {
                most[1] = @max(most[1], try textWidth(w, try name(s.context, i)));
            };
        }
        h.names = .{ .row = most[0], .column = most[1], .font = font, .size = size };
    }
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    // The names have no more than half of it.
    const names = if (h.names.?.row == 0) 0 else @min(h.names.?.row + w.scaled(6), @divTrunc(all.w, 2));
    const top = try h.headerHeight();
    const r = Widget.placedIn(.init(all.x + names, all.y + top, @max(0, all.w - names), @max(0, all.h - top - try h.legendHeight())), all);
    const least = leastCell(w);
    // Pixels are counted with 31 bits, and there has to be some room for sums.
    const across: i32 = @intCast(@min((1 << 29) / @as(usize, @intCast(least)), h.columns));
    const down: i32 = @intCast(@min((1 << 29) / @as(usize, @intCast(least)), h.rows));
    h.area.setLine(least);
    h.area.arrange(r, .{ .w = least * across, .h = least * down });
    h.grid = h.area.content;
    if (h.square and 0 < across) {
        const side = @min(@divTrunc(h.grid.w, across), @divTrunc(h.grid.h, down));
        h.grid = .{ .w = side * across, .h = side * down };
        h.area.arrange(r, h.grid);
    }
    try h.group.layoutChildren();
}

/// The first pixel of a column or row, so that all of them fill the size.
fn edgeOf(i: usize, count: usize, size: i32) i32 {
    return @intCast(@divTrunc(@as(i128, size) * @as(i128, i), @as(i128, count)));
}

/// From the start of the content.
fn inContent(h: *const HeatMap, cell: Cell) Rectangle {
    const x = edgeOf(cell.column, h.columns, h.grid.w);
    const y = edgeOf(cell.row, h.rows, h.grid.h);
    const wide = edgeOf(cell.column + 1, h.columns, h.grid.w) - x;
    return .init(if (h.area.from_right) h.area.content.w - x - wide else x, y, wide, edgeOf(cell.row + 1, h.rows, h.grid.h) - y);
}

/// Where a cell is in the widget.
pub fn placeOf(h: *const HeatMap, cell: Cell) Rectangle {
    const a = &h.area;
    return h.inContent(cell).moved(a.view.x - a.x, a.view.y - a.y);
}

/// Which one is there, such as from edgeOf().
fn indexAt(at: i32, count: usize, size: i32) usize {
    var i: usize = @intCast(@divTrunc(@as(i128, at) * @as(i128, count), @as(i128, size)));
    // The edges are rounded down.
    while (i + 1 < count and edgeOf(i + 1, count, size) <= at) i += 1;
    return i;
}

pub fn cellAt(h: *const HeatMap, x: i32, y: i32) ?Cell {
    const a = &h.area;
    if (h.columns == 0 or !a.view.contains(x, y)) return null;
    const across = x - a.view.x + a.x;
    const from_start = if (a.from_right) a.content.w - 1 - across else across;
    const down = y - a.view.y + a.y;
    if (h.grid.w <= from_start or h.grid.h <= down) return null;
    return .{ .column = indexAt(from_start, h.columns, h.grid.w), .row = indexAt(down, h.rows, h.grid.h) };
}

/// The first column and row in view, and the ones after the last.
fn inView(h: *const HeatMap) [2]Cell {
    const a = &h.area;
    if (h.columns == 0 or a.view.isEmpty()) return @splat(.{ .column = 0, .row = 0 });
    const start = if (a.from_right) a.content.w - a.view.w - a.x else a.x;
    return .{
        .{ .column = indexAt(@min(start, h.grid.w - 1), h.columns, h.grid.w), .row = indexAt(@min(a.y, h.grid.h - 1), h.rows, h.grid.h) },
        .{
            .column = indexAt(@min(start + a.view.w, h.grid.w) - 1, h.columns, h.grid.w) + 1,
            .row = indexAt(@min(a.y + a.view.h, h.grid.h) - 1, h.rows, h.grid.h) + 1,
        },
    };
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(h: *HeatMap, e: Event) Error!bool {
    const w = &h.group.widget;
    const a = &h.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .focus_change => return true,
        .enter, .move => {
            if (a.send(e)) return true;
            try h.showTooltip();
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (a.send(e)) return true;
            if (app.current.button != .left) return false;
            const to = h.cellAt(app.current.x, app.current.y) orelse {
                app.current.clicks = 0;
                return true;
            };
            if (std.meta.eql(h.selected, @as(?Cell, to))) return true;
            // Two clicks on different ones are no double click.
            app.current.clicks = 0;
            h.select(to);
            h.tell(.selected);
            return true;
        },
        .drag => return true,
        .release => {
            if (!w.isPushed() and app.current.clicks == 1 and app.current.is_click and h.selected != null) h.tell(.activated);
            return true;
        },
        .key => return h.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

/// This may call back, so do nothing after it.
fn handleKey(h: *HeatMap) Error!bool {
    const w = &h.group.widget;
    const m = app.current.modifiers;
    if (m.alt or m.ctrl or m.meta or m.shift or h.columns == 0) return false;
    const key = app.readingKey();
    var to = h.selected orelse Cell{ .column = 0, .row = 0 };
    switch (key) {
        .left => to.column -|= @intFromBool(h.selected != null),
        .up => to.row -|= 1,
        .right => to.column = @min(to.column + @intFromBool(h.selected != null), h.columns - 1),
        .down => to.row = @min(to.row + @intFromBool(h.selected != null), h.rows - 1),
        .home => to.column = 0,
        .end => to.column = h.columns - 1,
        .enter, .keypad_enter => {
            if (h.selected == null or !w.when.enter_key) return false;
            h.tell(.activated);
            return true;
        },
        else => return false,
    }
    if (std.meta.eql(h.selected, @as(?Cell, to))) return true;
    h.select(to);
    try h.reveal(to);
    h.tell(.selected);
    return true;
}

/// The names and the number.
fn showTooltip(h: *HeatMap) Error!void {
    const w = &h.group.widget;
    const cell = h.cellAt(app.current.x, app.current.y) orelse return Tooltip.enter(w, .{}, "");
    const text = try h.describe(app.gpa, cell);
    defer app.gpa.free(text);
    const hint = try Tooltip.quoted(app.gpa, text);
    defer app.gpa.free(hint);
    Tooltip.enter(w, h.placeOf(cell).intersect(h.area.view), hint);
}

/// Such as "Monday, 10:00: 25". Free it.
pub fn describe(h: *const HeatMap, gpa: std.mem.Allocator, cell: Cell) Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const s = h.source orelse return out.toOwnedSlice(gpa);
    if (s.vtable.rowName) |name| try out.appendSlice(gpa, try name(s.context, cell.row));
    if (s.vtable.columnName) |name| {
        if (0 < out.items.len) try out.appendSlice(gpa, ", ");
        try out.appendSlice(gpa, try name(s.context, cell.column));
    }
    if (0 < out.items.len) try out.appendSlice(gpa, ": ");
    var buffer: [48]u8 = undefined;
    try out.appendSlice(gpa, if (s.vtable.value(s.context, cell.column, cell.row)) |v| h.write(&buffer, v) else "\u{2013}");
    return out.toOwnedSlice(gpa);
}

fn write(h: *const HeatMap, buffer: *[48]u8, value: f64) []const u8 {
    // Not more than fit there.
    return std.fmt.bufPrint(buffer, "{d:.[1]}", .{ std.math.clamp(value, -1e15, 1e15), @min(h.digits, 12) }) catch unreachable;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const h = from(w);
    const own = w.damage.own();
    if (own) {
        try w.drawBox(c);
        c.setStyle(w.style, w.flags);
        c.font = w.style.get(.label_font);
        c.size = w.style.get(.label_size);
        try h.drawAll(c);
    }
    try h.area.draw(c, own);
}

fn drawAll(h: *HeatMap, c: *Canvas) Error!void {
    const w = &h.group.widget;
    const view = h.area.view;
    // It may be on top of whatever the parent has.
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.label_color).lerp(back, fades);
    const line = try lineHeight(w);
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    if (h.has_legend) try h.drawLegend(c, all, line, ink, back, fades);
    const s = h.source orelse return;
    const start, const end = h.inView();
    const pad = w.scaled(6);

    if (s.vtable.rowName) |name| {
        const wide = @min(h.names.?.row + pad, @divTrunc(all.w, 2));
        const column = Widget.placedIn(.init(all.x, view.y, wide, view.h), all);
        try c.pushClip(column);
        defer c.popClip();
        // Not all of them if they are too close to each other.
        const each = every(line, h.rows, h.grid.h);
        for (start.row..end.row) |i| if (i % each == 0) {
            const r = h.placeOf(.{ .column = 0, .row = i });
            c.color = ink;
            const room = Widget.placedIn(.init(column.x, r.y + @divTrunc(r.h - line, 2), column.w - pad, line), column);
            try label_text.drawCut(c, try name(s.context, i), room, Widget.onScreen(.{ .align_right = true }));
        };
    }
    if (s.vtable.columnName) |name| {
        const head: Rectangle = .init(view.x, all.y, view.w, view.y - all.y);
        // The first and the last one may be wider than their columns.
        try c.pushClip(.init(all.x, head.y, all.w, head.h));
        defer c.popClip();
        const each = every(h.names.?.column + pad, h.columns, h.grid.w);
        for (start.column..end.column) |i| if (i % each == 0) {
            const text = try name(s.context, i);
            const wide = try textWidth(w, text);
            const middle = h.placeOf(.{ .column = i, .row = 0 }).centerX();
            // Not of a column that is mostly out of view.
            if (middle < view.x or view.right() <= middle) continue;
            const x = std.math.clamp(middle - @divTrunc(wide, 2), all.x, @max(all.x, all.right() - wide));
            c.color = ink;
            try label_text.drawCut(c, text, .init(x, head.y, wide, line), .{ .align_left = true });
        };
    }

    try c.pushClip(view);
    defer c.popClip();
    // A line between them if there is room for it.
    const gap: i32 = if (6 * h.columns <= h.grid.w and 6 * h.rows <= h.grid.h) 1 else 0;
    for (start.row..end.row) |row| for (start.column..end.column) |column| {
        const r = h.placeOf(.{ .column = column, .row = row });
        const value = s.vtable.value(s.context, column, row);
        const color = (if (value) |v| h.colorOf(v) else back.lerp(w.style.get(.label_color), 0.07)).lerp(back, fades);
        c.color = color;
        c.fillRect(.init(r.x, r.y, r.w - gap, r.h - gap));
        if (!h.shows_numbers or value == null) continue;
        var buffer: [48]u8 = undefined;
        const text = h.write(&buffer, value.?);
        // All or nothing, as a part of a number is another number.
        if (r.h - gap < line or r.w - gap < try textWidth(w, text) + 2) continue;
        c.color = readableOn(color).lerp(color, fades);
        try label_text.drawText(c, text, r, .{});
    };
    const chosen = h.selected orelse return;
    const strong = w.style.get(.selection_color).lerp(back, if (w.isFocused()) fades else 0.4);
    var frame = h.placeOf(chosen);
    frame = .init(frame.x - 1, frame.y - 1, frame.w + 2 - gap, frame.h + 2 - gap);
    const thick = w.scaled(2);
    for (0..@intCast(thick + 1)) |n| {
        // The innermost line is there for cells that have nearly the same color.
        c.color = if (n < thick) strong else w.style.get(.selection_text_color);
        if (frame.isEmpty()) return;
        c.strokeRect(frame);
        frame = frame.inset(1);
    }
}

/// Black or white, whatever is easier to read there. Color.contrast() keeps black for longer, which is hard to read in the middle of
/// a gradient.
fn readableOn(back: Color) Color {
    const c = back.split();
    var light: f32 = 0;
    // How bright it is to the eye, as in the guidelines for web pages.
    for ([_]u8{ c.r, c.g, c.b }, [_]f32{ 0.2126, 0.7152, 0.0722 }) |part, share| {
        light += share * std.math.pow(f32, @as(f32, @floatFromInt(part)) / 255, 2.2);
    }
    return if (light < 0.18) .white else .black;
}

/// Every how manieth has room for its name.
fn every(room: i32, count: usize, size: i32) usize {
    const all: usize = @intCast(@max(1, room));
    return @max(1, std.math.divCeil(usize, all * count, @intCast(@max(1, size))) catch unreachable);
}

/// The colors, with the first and the last number beside them.
fn drawLegend(h: *HeatMap, c: *Canvas, all: Rectangle, line: i32, ink: Color, back: Color, fades: f32) Error!void {
    const w = &h.group.widget;
    var first: [48]u8 = undefined;
    var last: [48]u8 = undefined;
    const least = h.write(&first, h.minimum);
    const most = h.write(&last, h.maximum);
    const pad = w.scaled(5);
    const wide = [2]i32{ try textWidth(w, least), try textWidth(w, most) };
    // In the middle below the cells, but not wider than it has to be.
    const view = h.area.view;
    const bar_width = @min(w.scaled(120), view.w - wide[0] - wide[1] - 2 * pad);
    if (bar_width < pad) return;
    const y = all.bottom() - line;
    const r: Rectangle = .init(view.x + @divTrunc(view.w - bar_width - wide[0] - wide[1] - 2 * pad, 2), y, bar_width + wide[0] + wide[1] + 2 * pad, line);
    c.color = ink;
    try label_text.drawText(c, least, Widget.placedIn(.init(r.x, y, wide[0], line), r), .{});
    try label_text.drawText(c, most, Widget.placedIn(.init(r.right() - wide[1], y, wide[1], line), r), .{});
    const bar = Widget.placedIn(.init(r.x + wide[0] + pad, y + w.scaled(2), bar_width, line - 2 * w.scaled(2)), r);
    for (0..@intCast(bar.w)) |i| {
        const at = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(@max(1, bar.w - 1)));
        c.color = GradientInput.colorAt(h.stops.items, at).lerp(back, fades);
        const x: i32 = @intCast(i);
        c.fillRect(.init(if (app.right_to_left) bar.right() - 1 - x else bar.x + x, bar.y, 1, bar.h));
    }
}

test indexAt {
    for ([_][2]i32{ .{ 7, 100 }, .{ 100, 100 }, .{ 24, 301 }, .{ 1, 5 }, .{ 3, 1 << 29 } }) |case| {
        const count: usize = @intCast(case[0]);
        try std.testing.expectEqual(case[1], edgeOf(count, count, case[1]));
        for (0..count) |i| {
            const start = edgeOf(i, count, case[1]);
            try std.testing.expectEqual(i, indexAt(start, count, case[1]));
            try std.testing.expectEqual(i, indexAt(edgeOf(i + 1, count, case[1]) - 1, count, case[1]));
        }
    }
}

test readableOn {
    for ([_]Color{ .white, .rgb(0x3f, 0x8f, 0xe6), .rgb(0xff, 0, 0), .rgb(0, 0xa0, 0) }) |c| try std.testing.expectEqual(Color.black, readableOn(c));
    for ([_]Color{ .black, .rgb(0x20, 0x55, 0x98), .rgb(0, 0, 0xff), .rgb(0x90, 0, 0) }) |c| try std.testing.expectEqual(Color.white, readableOn(c));
}

test every {
    // 24 names of 30 pixels in 300, so there is room for 10.
    try std.testing.expectEqual(3, every(30, 24, 300));
    try std.testing.expectEqual(1, every(30, 10, 300));
    try std.testing.expectEqual(2, every(30, 11, 300));
    // No room at all.
    try std.testing.expectEqual(5, every(0, 5, 0));
}
