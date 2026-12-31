// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows where a program spends its time, or anything else that consists of parts: every item is a bar, as wide as it is large, and what is
//! in it are the bars of the next row. So one sees who has called whom, and the names stay readable. A double click gives a bar
//! all the width; those that it is in stay above it, and lead back.
//!
//! It has the same source as a TreeMap, which is better for seeing the largest ones if it does not matter much what they are in.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ScrollArea = @import("ScrollArea.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const TreeMap = @import("TreeMap.zig");
const Widget = @import("Widget.zig");
const fields = @import("fields.zig");
const label_text = @import("label_text.zig");
const FlameGraph = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };

/// Bars that are deeper than this are not shown.
const max_depth = 4096;

/// Items are in the order of the program, from where one begins to read. What is left over at the end is what the item itself has taken. If
/// it has no color it gets one by its name, so that the same names have the same one.
pub const Item = TreeMap.Item;
pub const Source = TreeMap.Source;
pub const Reason = TreeMap.Reason;

/// What is seen of an item.
pub const Cell = struct {
    item: usize,
    depth: u16,
    /// Its index in "cells". Null for the root.
    parent: ?usize,
    /// Where it begins and ends, from 0 to 1.
    start: f64,
    end: f64,
    size: f64,
    color: Color,
    /// There are others in it, which may be too small to be seen.
    has_more: bool,
};

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// Change it with select().
current: ?usize = null,
/// Why it called back.
reason: Reason = .selected,
/// If the root is at the bottom, as flames are. Call relayout() of the widget after a change.
grows_up: bool = false,
/// How many it should have room for, see Widget.measure.
wanted_rows: u16 = 10,
/// From the root to the item that has all the width.
path: std.ArrayList(usize) = .empty,
/// How long the path was each time before the user went into another one.
before: std.ArrayList(usize) = .empty,
/// All that is seen or can be scrolled to: row by row, and from the start to the end of each.
cells: std.ArrayList(Cell) = .empty,
/// Change it with setSearch().
searched: []const u8 = "",
area: ScrollArea,
row_height: i32 = 1,
/// What "cells" were made for: the width, and that of the smallest one. Null if they have to be made again.
made_for: ?[2]i32 = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*FlameGraph {
    const f = try app.gpa.create(FlameGraph);
    f.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &f.group.widget;
    errdefer w.destroy();
    f.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try f.area.init(&f.group);
    f.area.horizontal = .never;
    try parent.add(w);
    return f;
}

fn from(w: *Widget) *FlameGraph {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const f = from(w);
    f.path.deinit(app.gpa);
    f.before.deinit(app.gpa);
    f.cells.deinit(app.gpa);
    app.gpa.free(f.searched);
    f.group.deinit();
    app.gpa.destroy(f);
}

// Items

/// The context has to live as long as the widget, or until there is another one.
pub fn setSource(f: *FlameGraph, source: ?Source, root: usize) Error!void {
    try f.path.ensureTotalCapacity(app.gpa, 1);
    f.path.clearRetainingCapacity();
    f.before.clearRetainingCapacity();
    if (source != null) f.path.appendAssumeCapacity(root);
    f.source = source;
    f.current = null;
    // To where the root is.
    f.area.y = 0;
    f.area.content.h = f.area.view.h;
    f.itemsChanged();
}

/// Call this when there are other items than before, or something about them is different. Those in "path" must still exist, else use
/// setSource().
pub fn itemsChanged(f: *FlameGraph) void {
    // They may not exist any more.
    f.cells.clearRetainingCapacity();
    f.made_for = null;
    f.group.widget.relayout();
    f.group.widget.redraw();
}

/// The one that has all the width.
pub fn top(f: *const FlameGraph) ?usize {
    return f.path.getLastOrNull();
}

/// Gives all the width to an item, which may be one that the current one is in. False if it is not seen, see enterPath(). Does not call back.
pub fn enter(f: *FlameGraph, item: usize) Error!bool {
    try f.ready();
    var i = f.cellOf(item) orelse return false;
    const n = @as(usize, f.cells.items[i].depth) + 1;
    const old = f.path.items.len;
    if (n <= old) {
        f.cutPath(n);
        return true;
    }
    try f.path.ensureTotalCapacity(app.gpa, n);
    try f.before.append(app.gpa, old);
    f.path.items.len = n;
    var k = n;
    while (old < k) {
        k -= 1;
        f.path.items[k] = f.cells.items[i].item;
        i = f.cells.items[i].parent.?;
    }
    f.itemsChanged();
    return true;
}

/// The same with all that it is in, beginning with the root, such as an earlier "path". Leaving goes to the root then.
pub fn enterPath(f: *FlameGraph, path: []const usize) Error!void {
    std.debug.assert(0 < path.len and f.source != null);
    const new = try app.gpa.dupe(usize, path);
    f.path.deinit(app.gpa);
    f.path = .fromOwnedSlice(new);
    f.before.clearRetainingCapacity();
    if (1 < path.len) try f.before.append(app.gpa, 1);
    f.itemsChanged();
}

fn cutPath(f: *FlameGraph, n: usize) void {
    if (n == f.path.items.len) return;
    f.path.items.len = n;
    while (f.before.getLastOrNull()) |last| {
        if (last < n) break;
        _ = f.before.pop();
    }
    f.itemsChanged();
}

/// Back to where it was before, and selects what it comes from. False if there is nothing. Does not call back.
pub fn leave(f: *FlameGraph) bool {
    const n = f.before.getLastOrNull() orelse return false;
    f.current = f.top();
    f.cutPath(n);
    return true;
}

/// Null for none. Does not call back.
pub fn select(f: *FlameGraph, item: ?usize) void {
    if (item == f.current) return;
    f.current = item;
    f.group.widget.redraw();
}

/// Those with this in their names keep their colors, and the others fade. Capital letters are the same as others. Nothing fades if it is empty.
pub fn setSearch(f: *FlameGraph, text: []const u8) Error!void {
    const new = try app.gpa.dupe(u8, text);
    app.gpa.free(f.searched);
    f.searched = new;
    f.group.widget.redraw();
}

/// Which of "cells" it is. Null if it is not among them.
pub fn cellOf(f: *const FlameGraph, item: usize) ?usize {
    for (f.cells.items, 0..) |cell, i| if (cell.item == item) return i;
    return null;
}

/// Scrolls until this one of "cells" is seen.
pub fn reveal(f: *FlameGraph, cell: usize) void {
    f.area.reveal(.init(0, f.rowY(f.cells.items[cell].depth), f.area.view.w, f.row_height));
}

/// This may call back, so do nothing after it.
fn tell(f: *FlameGraph, reason: Reason) void {
    f.reason = reason;
    if (reason == .selected) f.group.widget.tellChange() else f.group.widget.doCallback();
}

// Places

fn ready(f: *FlameGraph) Error!void {
    const w = &f.group.widget;
    if (w.layout_damage.any()) try w.layout();
}

fn findRowHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))) + w.scaled(4);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{
        .w = w.scaled(400) + 1000 - inside.w,
        .h = try findRowHeight(w) * from(@constCast(w)).wanted_rows + 1000 - inside.h,
    };
}

fn layout(w: *Widget) Error!void {
    const f = from(w);
    const a = &f.area;
    try Widget.layoutDefault(w);
    const all = fields.inside(w);
    f.row_height = try findRowHeight(w);
    const made_for = [2]i32{ all.w, w.scaled(2) };
    if (!std.meta.eql(f.made_for, made_for)) {
        f.cells.clearRetainingCapacity();
        f.made_for = null;
        if (f.source) |s| try f.makeCells(s, @floatFromInt(@max(1, all.w)), @floatFromInt(@max(1, w.scaled(2))));
        f.made_for = made_for;
    }
    const rows: i32 = if (f.cells.getLastOrNull()) |last| @as(i32, last.depth) + 1 else 0;
    const high = rows * f.row_height;
    a.setLine(f.row_height);
    if (f.grows_up) {
        // What is seen stays, counted from the root.
        const below = a.content.h - a.view.h - a.y;
        a.y = @max(high, all.h) - all.h - below;
    }
    a.arrange(all, .{ .w = 0, .h = high });
    try f.group.layoutChildren();
}

fn makeCells(f: *FlameGraph, s: Source, wide: f64, least: f64) Error!void {
    const path = f.path.items;
    for (path, 0..) |number, i| {
        const item = try s.vtable.item(s.context, number);
        try f.cells.append(app.gpa, .{
            .item = number,
            .depth = @intCast(@min(i, max_depth)),
            .parent = if (i == 0) null else i - 1,
            .start = 0,
            .end = 1,
            .size = usable(item.size),
            .color = item.color orelse colorOf(item.name),
            .has_more = 0 < s.vtable.count(s.context, number),
        });
    }
    // This adds new ones at the end, which then have their turn, too.
    var i = path.len - 1;
    while (i < f.cells.items.len) : (i += 1) {
        const cell = f.cells.items[i];
        if (!cell.has_more or max_depth <= cell.depth + 1) continue;
        const n = s.vtable.count(s.context, cell.item);
        const first = f.cells.items.len;
        var sum: f64 = 0;
        for (0..n) |k| {
            const number = s.vtable.child(s.context, cell.item, k);
            const item = try s.vtable.item(s.context, number);
            const size = usable(item.size);
            if (size == 0) continue;
            // Too small ones cannot be left out before all are known, except for those that are in any case.
            const start = sum;
            sum += size;
            if ((cell.end - cell.start) * wide * size < least * cell.size) continue;
            try f.cells.append(app.gpa, .{
                .item = number,
                .depth = cell.depth + 1,
                .parent = i,
                .start = start,
                .end = sum,
                .size = size,
                .color = item.color orelse colorOf(item.name),
                .has_more = 0 < s.vtable.count(s.context, number),
            });
        }
        // They never go past the end of what they are in, even if the sizes do not fit together.
        const whole = @max(cell.size, sum);
        const scale = (cell.end - cell.start) / whole;
        var kept = first;
        for (first..f.cells.items.len) |k| {
            var new = f.cells.items[k];
            new.start = cell.start + new.start * scale;
            new.end = cell.start + new.end * scale;
            if ((new.end - new.start) * wide < least) continue;
            f.cells.items[kept] = new;
            kept += 1;
        }
        f.cells.items.len = kept;
    }
}

fn usable(size: f64) f64 {
    return if (0 < size and std.math.isFinite(size)) size else 0;
}

/// Colors as in a fire, but always the same one for a name.
fn colorOf(name: []const u8) Color {
    const hash = std.hash.Wyhash.hash(0, name);
    const across = @as(f32, @floatFromInt(hash % 16)) / 15;
    const lighter = @as(f32, @floatFromInt(hash / 16 % 4)) / 12;
    return Color.rgb(236, 112, 72).lerp(.rgb(248, 204, 88), across).lerp(.rgb(255, 255, 255), lighter);
}

/// In the content.
fn rowY(f: *const FlameGraph, depth: u16) i32 {
    return if (f.grows_up) f.area.content.h - (@as(i32, depth) + 1) * f.row_height else depth * f.row_height;
}

/// Where one of "cells" is in the widget.
pub fn placeOf(f: *const FlameGraph, i: usize) Rectangle {
    const v = f.area.view;
    const cell = f.cells.items[i];
    const wide: f64 = @floatFromInt(v.w);
    // Those beside each other have the same edge.
    const start: i32 = @intFromFloat(@round(cell.start * wide));
    const end: i32 = @intFromFloat(@round(cell.end * wide));
    return Widget.placedIn(.init(v.x + start, v.y + f.rowY(cell.depth) - f.area.y, end - start, f.row_height), v);
}

/// Which of "cells" is at a place of the widget.
pub fn cellAt(f: *const FlameGraph, x: i32, y: i32) ?usize {
    if (!f.area.view.contains(x, y)) return null;
    for (f.cells.items, 0..) |_, i| if (f.placeOf(i).contains(x, y)) return i;
    return null;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(f: *FlameGraph, e: Event) Error!bool {
    const w = &f.group.widget;
    const a = &f.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .enter, .move => {
            if (a.send(e)) {
                Tooltip.enter(w, .{}, "");
                return true;
            }
            try f.showTooltip();
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => return a.send(e) or a.turn(0, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (a.send(e)) return true;
            if (app.current.button != .left) return false;
            try f.ready();
            const i = f.cellAt(app.current.x, app.current.y);
            const item = if (i) |k| f.cells.items[k].item else null;
            // Two clicks on different ones are no double click.
            if (item == null or item != f.current) app.current.clicks = 0;
            if (item != f.current) {
                f.select(item);
                f.tell(.selected);
            }
            return true;
        },
        .drag => return true,
        .release => {
            if (w.isPushed() or app.current.clicks != 1) return true;
            const i = f.cellOf(f.current orelse return true) orelse return true;
            _ = try f.open(i);
            return true;
        },
        .key => return f.handleKey(),
        .show, .hide, .activate, .deactivate => return Group.handleWidget(w, e),
        else => return Widget.handleDefault(w, e),
    }
}

/// False if it has all the width already. This may call back, so do nothing after it.
fn open(f: *FlameGraph, i: usize) Error!bool {
    const cell = f.cells.items[i];
    if (!cell.has_more) {
        f.tell(.activated);
        return true;
    }
    if (cell.item == f.top()) return false;
    _ = try f.enter(cell.item);
    f.tell(.entered);
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(f: *FlameGraph) Error!bool {
    const m = app.current.modifiers;
    if (m.ctrl or m.alt or m.meta or m.shift or f.source == null) return false;
    try f.ready();
    const here = if (f.current) |item| f.cellOf(item) else null;
    const key = app.readingKey();
    switch (key) {
        .enter, .keypad_enter => {
            const i = here orelse return false;
            if (!f.cells.items[i].has_more and !f.group.widget.when.enter_key) return false;
            return f.open(i);
        },
        .backspace => {
            if (!f.leave()) return false;
            try f.ready();
            if (f.cellOf(f.current.?)) |i| f.reveal(i);
            f.tell(.entered);
            return true;
        },
        .home => {
            if (f.path.items.len < 2) return true;
            f.cutPath(1);
            f.area.scrollTo(0, if (f.grows_up) f.area.content.h - f.area.view.h else 0);
            f.tell(.entered);
            return true;
        },
        .page_up, .page_down => {
            const page: f64 = @floatFromInt(@max(f.row_height, f.area.view.h - f.row_height));
            f.area.scrollBy(0, if (key == .page_up) -page else page);
            return true;
        },
        .left, .right, .up, .down => {},
        else => return false,
    }
    // At the edge nothing happens, as the focus would leave it otherwise.
    const to = f.nextTo(here, key) orelse return true;
    f.select(f.cells.items[to].item);
    f.reveal(to);
    f.tell(.selected);
    return true;
}

fn nextTo(f: *const FlameGraph, here: ?usize, key: @TypeOf(app.current.key)) ?usize {
    const cells = f.cells.items;
    const i = here orelse return f.cellOf(f.top().?);
    switch (key) {
        .left => return if (0 < i and cells[i - 1].depth == cells[i].depth) i - 1 else null,
        .right => return if (i + 1 < cells.len and cells[i + 1].depth == cells[i].depth) i + 1 else null,
        else => {},
    }
    if ((key == .up) != f.grows_up) return cells[i].parent;
    // The largest one, as that is where the time goes.
    var best: ?usize = null;
    for (cells[i + 1 ..], i + 1..) |cell, k| {
        if (cell.parent != i) continue;
        if (best == null or cells[best.?].size < cell.size) best = k;
    }
    return best;
}

fn showTooltip(f: *FlameGraph) Error!void {
    const w = &f.group.widget;
    const s = f.source orelse return Tooltip.enter(w, .{}, "");
    const i = f.cellAt(app.current.x, app.current.y) orelse return Tooltip.enter(w, .{}, "");
    const item = try s.vtable.item(s.context, f.cells.items[i].item);
    const place = f.placeOf(i);
    if (0 < item.tooltip.len) return Tooltip.enter(w, place, item.tooltip);
    const name = try Tooltip.quoted(app.gpa, item.name);
    defer app.gpa.free(name);
    Tooltip.enter(w, place, name);
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const f = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        try c.pushClip(f.area.view);
        defer c.popClip();
        c.setStyle(w.style, w.flags);
        c.font = w.style.get(.text_font);
        c.size = w.style.get(.text_size);
        c.color = w.style.get(.color);
        c.fillRect(f.area.view);
        if (f.source) |s| try f.drawCells(c, s);
    }
    try f.area.draw(c, own);
}

fn drawCells(f: *FlameGraph, c: *Canvas, s: Source) Error!void {
    const w = &f.group.widget;
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const pad = w.scaled(3);
    for (f.cells.items, 0..) |cell, i| {
        const r = f.placeOf(i);
        if (!c.isVisible(r)) continue;
        const name = (try s.vtable.item(s.context, cell.item)).name;
        var color = cell.color;
        // Those that lead back.
        if (i + 1 < f.path.items.len) color = color.lerp(back, 0.5);
        if (0 < f.searched.len and std.ascii.findIgnoreCase(name, f.searched) == null) color = color.lerp(back, 0.8);
        color = color.lerp(back, fades);
        // A gap to the ones beside it.
        const bar = Widget.placedIn(.init(r.x, r.y, r.w - 1, r.h - 1), r);
        c.color = color;
        c.fillRect(bar);
        // Not for a few letters.
        if (bar.w < 2 * f.row_height) continue;
        c.color = Color.black.contrast(color).lerp(color, fades);
        c.background = color;
        try label_text.drawCut(c, name, .init(bar.x + pad, bar.y, bar.w - 2 * pad, bar.h), Widget.onScreen(.{ .raw_label = true, .align_left = true }));
    }
    const i = f.cellOf(f.current orelse return) orelse return;
    var frame = f.placeOf(i);
    const strong = if (w.isFocused()) w.style.get(.selection_color) else w.style.get(.selection_color).lerp(back, 0.4);
    for (0..@intCast(w.scaled(2))) |_| {
        if (frame.isEmpty()) return;
        c.color = strong;
        c.strokeRect(frame);
        frame = frame.inset(1);
    }
}
