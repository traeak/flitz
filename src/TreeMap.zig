// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Boxes inside of boxes that are as large as what they stand for, such as what a disk is full of. It asks the program only for
//! what is in boxes that can be seen, so there may be any number of others. A double click goes into a box, which then has all
//! the room.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Chart = @import("Chart.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const label_text = @import("label_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const TreeMap = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };

/// Boxes that are deeper than this are not shown.
const max_depth = 32;

pub const Item = struct {
    /// Only has to be valid until the next item is asked for. There are no @ codes in it.
    name: []const u8 = "",
    /// Anything, as long as it is the same for all. A box is as large as this says in comparison with the ones beside it, also
    /// if what is in it has another sum. Those with 0 or less are not shown.
    size: f64,
    /// Also for what is in it, a little lighter each time. If null it is that of the box around it. The outermost ones that have
    /// something in them then get the colors of a Chart, and the others are gray, or have these colors if all are like that.
    color: ?Color = null,
    /// If empty it is the name.
    tooltip: []const u8 = "",
};

/// Items are known by numbers, which the program chooses.
pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        item: *const fn (*anyopaque, usize) Error!Item,
        /// How many are inside of this one.
        count: *const fn (*anyopaque, usize) usize,
        /// The number of one of these, in any order.
        child: *const fn (*anyopaque, parent: usize, index: usize) usize,
    };
};

pub const Reason = enum {
    /// Another one is selected.
    selected,
    /// The user went into an item or out of it. See top().
    entered,
    /// A double click on an item without anything in it, or the enter key if when.enter_key is set.
    activated,
};

/// What is seen of an item.
pub const Cell = struct {
    item: usize,
    /// As if things begin at the left, see Widget.placed().
    rect: Rectangle,
    depth: u8,
    /// Its index in "cells". Null for the outermost ones.
    parent: ?usize,
    color: Color,
    /// The height of the name above what is inside.
    header: i32 = 0,
    /// There are others in it, which may be too small to be seen.
    has_more: bool,
    /// Some of them are seen.
    is_open: bool = false,
};

widget: Widget,
/// Change it with setSource().
source: ?Source = null,
/// Change it with select().
current: ?usize = null,
/// Why it called back.
reason: Reason = .selected,
/// The items that the user went into, beginning with the outermost.
path: std.ArrayList(usize) = .empty,
/// All that is seen. What is in a box comes after it.
cells: std.ArrayList(Cell) = .empty,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*TreeMap {
    const t = try app.gpa.create(TreeMap);
    t.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer t.widget.destroy();
    try parent.add(&t.widget);
    return t;
}

fn from(w: *Widget) *TreeMap {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const t = from(w);
    t.path.deinit(app.gpa);
    t.cells.deinit(app.gpa);
    w.deinit();
    app.gpa.destroy(t);
}

// Items

/// Shows what is in the item `root`. The context has to live as long as the widget, or until there is another one.
pub fn setSource(t: *TreeMap, source: ?Source, root: usize) Error!void {
    try t.path.ensureTotalCapacity(app.gpa, 1);
    t.path.clearRetainingCapacity();
    if (source != null) t.path.appendAssumeCapacity(root);
    t.source = source;
    t.current = null;
    t.itemsChanged();
}

/// Call this when there are other items than before, or their sizes are different. Those in "path" must still exist, else use
/// setSource().
pub fn itemsChanged(t: *TreeMap) void {
    // They may not exist any more.
    t.cells.clearRetainingCapacity();
    t.widget.relayout();
    t.widget.redraw();
}

/// The one that has all the room.
pub fn top(t: *const TreeMap) ?usize {
    return t.path.getLastOrNull();
}

/// Gives all the room to an item. It does not have to be in the one that has it now. Does not call back.
pub fn enter(t: *TreeMap, item: usize) Error!void {
    if (t.top() == item) return;
    try t.path.append(app.gpa, item);
    t.current = null;
    t.itemsChanged();
}

/// Back to where it was before, and selects what it comes from. False if there is nothing. Does not call back.
pub fn leave(t: *TreeMap) bool {
    if (t.path.items.len < 2) return false;
    t.current = t.path.pop();
    t.itemsChanged();
    return true;
}

/// Null for none. Does not call back.
pub fn select(t: *TreeMap, item: ?usize) void {
    if (item == t.current) return;
    t.current = item;
    t.widget.redraw();
}

/// Where an item is now. Null if it is not seen.
pub fn cellOf(t: *const TreeMap, item: usize) ?usize {
    for (t.cells.items, 0..) |cell, i| if (cell.item == item) return i;
    return null;
}

/// This may call back, so do nothing after it.
fn tell(t: *TreeMap, reason: Reason) void {
    t.reason = reason;
    if (reason == .selected) t.widget.tellChange() else t.widget.doCallback();
}

// Places

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = w.scaled(280) + 1000 - inside.w, .h = w.scaled(180) + 1000 - inside.h };
}

fn lineHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @intFromFloat(@ceil(m.ascent + m.descent));
}

fn layout(w: *Widget) Error!void {
    const t = from(w);
    try Widget.layoutDefault(w);
    t.cells.clearRetainingCapacity();
    const s = t.source orelse return;
    const item = t.top() orelse return;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    try t.place(s, item, r, null, try lineHeight(w));
}

const Sized = struct {
    item: usize,
    size: f64,
    color: Color,
    has_more: bool,

    fn isLarger(_: void, a: Sized, b: Sized) bool {
        return b.size < a.size;
    }
};

/// Divides the room of an item into squares, as far as possible. This is from "Squarified Treemaps" by Bruls, Huizing and van Wijk.
fn place(t: *TreeMap, s: Source, parent: usize, room: Rectangle, inside: ?usize, line: i32) Error!void {
    const w = &t.widget;
    const n = s.vtable.count(s.context, parent);
    if (n == 0 or room.isEmpty()) return;
    const depth: u8 = if (inside) |i| t.cells.items[i].depth + 1 else 0;
    var all: std.ArrayList(Sized) = .empty;
    defer all.deinit(app.gpa);
    var total: f64 = 0;
    const style = w.style;
    const around: ?Color = if (inside) |i| t.cells.items[i].color.lerp(style.get(.color), 0.15) else null;
    const only_plain = for (0..n) |i| {
        if (0 < s.vtable.count(s.context, s.vtable.child(s.context, parent, i))) break false;
    } else true;
    // In the order of the program, so that they keep their colors when the sizes change.
    var colored: usize = 0;
    for (0..n) |i| {
        const item = s.vtable.child(s.context, parent, i);
        const one = try s.vtable.item(s.context, item);
        const has_more = 0 < s.vtable.count(s.context, item);
        const color = one.color orelse around orelse if (has_more or only_plain) Chart.usualColor(style, colored) else style.get(.color).lerp(style.get(.text_color), 0.25);
        if (has_more or only_plain) colored += 1;
        if (!(0 < one.size) or !std.math.isFinite(one.size)) continue;
        total += one.size;
        try all.append(app.gpa, .{ .item = item, .size = one.size, .color = color, .has_more = has_more });
    }
    std.mem.sort(Sized, all.items, {}, Sized.isLarger);

    var x: f64 = @floatFromInt(room.x);
    var y: f64 = @floatFromInt(room.y);
    var wide: f64 = @floatFromInt(room.w);
    var high: f64 = @floatFromInt(room.h);
    // Pixels for one of what the sizes are.
    const pixels = wide * high / total;
    const least: f64 = @floatFromInt(w.scaled(4));
    const first_cell = t.cells.items.len;
    var start: usize = 0;
    while (start < all.items.len and least * least <= all.items[start].size * pixels) {
        // As many beside each other as make them more like squares.
        const short = @min(wide, high);
        var sum: f64 = 0;
        var worst = std.math.inf(f64);
        var end = start;
        while (end < all.items.len) : (end += 1) {
            const new_sum = sum + all.items[end].size * pixels;
            const thick = new_sum / short;
            const ratio = @max(all.items[start].size * pixels / (thick * thick), thick * thick / (all.items[end].size * pixels));
            if (worst < ratio) break;
            worst = ratio;
            sum = new_sum;
        }
        const thick = sum / short;
        const is_column = high <= wide;
        var along: f64 = 0;
        for (all.items[start..end]) |one| {
            const long = one.size * pixels / thick;
            const r = if (is_column) edges(x, y + along, x + thick, y + along + long) else edges(x + along, y, x + along + long, y + thick);
            along += long;
            // The last ones of a row may be too small.
            if (r.isEmpty()) continue;
            try t.cells.append(app.gpa, .{
                .item = one.item,
                .rect = r,
                .depth = depth,
                .parent = inside,
                .color = one.color,
                .has_more = one.has_more,
            });
        }
        if (is_column) {
            x += thick;
            wide -= thick;
        } else {
            y += thick;
            high -= thick;
        }
        start = end;
    }
    if (depth + 1 == max_depth) return;
    for (first_cell..t.cells.items.len) |i| {
        const cell = &t.cells.items[i];
        if (!cell.has_more) continue;
        const edge = w.scaled(2);
        var r = cell.rect;
        r = .init(r.x + edge, r.y + edge, r.w - 2 * edge - 1, r.h - 2 * edge - 1);
        // With its name if there is enough room for that and more.
        if (3 * line <= r.h and 3 * line <= r.w) {
            cell.header = line + edge;
            r = .init(r.x, r.y + line, r.w, r.h - line);
        }
        const before = t.cells.items.len;
        try t.place(s, cell.item, r, i, line);
        // The list may be elsewhere now.
        t.cells.items[i].is_open = before < t.cells.items.len;
    }
}

/// Boxes beside each other have the same edge.
fn edges(left: f64, upper: f64, right: f64, lower: f64) Rectangle {
    const x: i32 = @intFromFloat(@round(left));
    const y: i32 = @intFromFloat(@round(upper));
    return .init(x, y, @as(i32, @intFromFloat(@round(right))) - x, @as(i32, @intFromFloat(@round(lower))) - y);
}

/// The innermost one there.
pub fn cellAt(t: *const TreeMap, x: i32, y: i32) ?usize {
    var i = t.cells.items.len;
    while (0 < i) {
        i -= 1;
        if (t.widget.placed(t.cells.items[i].rect).contains(x, y)) return i;
    }
    return null;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(t: *TreeMap, e: Event) Error!bool {
    const w = &t.widget;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .enter, .move => {
            try t.showTooltip();
            return Widget.handleDefault(w, e);
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            const i = t.cellAt(app.current.x, app.current.y);
            const item = if (i) |k| t.cells.items[k].item else null;
            // Two clicks on different ones are no double click.
            if (item == null or item != t.current) app.current.clicks = 0;
            if (item != t.current) {
                t.select(item);
                t.tell(.selected);
            }
            return true;
        },
        .drag => return true,
        .release => {
            if (w.isPushed() or app.current.clicks != 1) return true;
            const i = t.cellOf(t.current orelse return true) orelse return true;
            if (t.cells.items[i].has_more) {
                try t.enter(t.cells.items[i].item);
                t.tell(.entered);
            } else t.tell(.activated);
            return true;
        },
        .key => return t.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

/// This may call back, so do nothing after it.
fn handleKey(t: *TreeMap) Error!bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta or m.shift) return false;
    const here = if (t.current) |item| t.cellOf(item) else null;
    const key = app.readingKey();
    switch (key) {
        .enter, .keypad_enter => {
            const cell = t.cells.items[here orelse return false];
            if (cell.has_more) {
                try t.enter(cell.item);
                t.tell(.entered);
                return true;
            }
            if (!t.widget.when.enter_key) return false;
            t.tell(.activated);
            return true;
        },
        .backspace => {
            if (!t.leave()) return false;
            t.tell(.entered);
            return true;
        },
        .left, .right, .up, .down => {},
        else => return false,
    }
    if (t.cells.items.len == 0) return true;
    const to = to: {
        const i = here orelse break :to t.nextTo(null, key);
        if (!m.ctrl) break :to t.nextTo(i, key);
        // To the box around it, and to the first one in it.
        break :to switch (key) {
            .up => t.cells.items[i].parent,
            .down => for (t.cells.items, 0..) |cell, k| {
                if (cell.parent == i) break k;
            } else null,
            else => return false,
        };
    };
    // At the edge nothing happens, as the focus would leave it otherwise.
    const item = t.cells.items[to orelse return true].item;
    t.select(item);
    t.tell(.selected);
    return true;
}

/// The nearest box that way with nothing in it. The first one if there is none to begin at.
fn nextTo(t: *const TreeMap, start: ?usize, key: @TypeOf(app.current.key)) ?usize {
    var best: ?usize = null;
    var least: i32 = std.math.maxInt(i32);
    for (t.cells.items, 0..) |cell, i| {
        if (cell.is_open) continue;
        const a = t.cells.items[start orelse return i].rect;
        const b = cell.rect;
        const away = switch (key) {
            .left => a.x - b.right(),
            .right => b.x - a.right(),
            .up => a.y - b.bottom(),
            else => b.y - a.bottom(),
        };
        if (away < 0) continue;
        // How far it is to the side of the middle.
        const aside = if (key == .left or key == .right)
            @max(0, b.y - a.centerY(), a.centerY() - (b.bottom() - 1))
        else
            @max(0, b.x - a.centerX(), a.centerX() - (b.right() - 1));
        const distance = away + aside;
        if (distance < least) {
            least = distance;
            best = i;
        }
    }
    return best;
}

fn showTooltip(t: *TreeMap) Error!void {
    const w = &t.widget;
    const s = t.source orelse return Tooltip.enter(w, .{}, "");
    const i = t.cellAt(app.current.x, app.current.y) orelse return Tooltip.enter(w, .{}, "");
    const cell = t.cells.items[i];
    const item = try s.vtable.item(s.context, cell.item);
    const area = w.placed(cell.rect);
    if (0 < item.tooltip.len) return Tooltip.enter(w, area, item.tooltip);
    const name = try Tooltip.quoted(app.gpa, item.name);
    defer app.gpa.free(name);
    Tooltip.enter(w, area, name);
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const t = from(w);
    try w.drawBox(c);
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    try c.pushClip(r);
    defer c.popClip();
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const back = w.style.get(.color);
    c.color = back;
    c.fillRect(r);
    const s = t.source orelse return;
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const line = try lineHeight(w);
    const edge = w.scaled(2);
    for (t.cells.items) |cell| {
        // A gap to the ones beside it.
        const all = w.placed(.init(cell.rect.x, cell.rect.y, cell.rect.w - 1, cell.rect.h - 1));
        const color = cell.color.lerp(back, fades);
        c.color = color;
        c.fillRect(all);
        if (cell.is_open and cell.header == 0) continue;
        const room = Widget.placedIn(.init(all.x + 2 * edge, all.y + edge, all.w - 4 * edge, line), all);
        // Not for a few letters, or a part of their height.
        if (room.w < 2 * line or all.h < line + edge) continue;
        c.color = Color.black.contrast(color).lerp(color, fades);
        try label_text.drawCut(c, (try s.vtable.item(s.context, cell.item)).name, room, Widget.onScreen(.{ .align_left = true }));
    }
    const i = t.cellOf(t.current orelse return) orelse return;
    // On top of all, as it goes over the edges.
    var frame = w.placed(t.cells.items[i].rect);
    const strong = if (w.isFocused()) w.style.get(.selection_color) else w.style.get(.selection_color).lerp(back, 0.4);
    for (0..@intCast(edge + 1)) |n| {
        // The innermost line is there for boxes that have nearly the same color.
        c.color = if (n < edge) strong else w.style.get(.selection_text_color);
        c.strokeRect(frame);
        frame = .init(frame.x + 1, frame.y + 1, frame.w - 2, frame.h - 2);
        if (frame.isEmpty()) return;
    }
}
