// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows of bars that begin and end at some time, such as the clips of a film or the tasks of a project. The user moves bars, also to
//! other rows, and drags their ends. The program keeps all of it, and this asks for what it shows.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Font = @import("fonts.zig").Font;
const Group = @import("Group.zig");
const ScrollArea = @import("ScrollArea.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label.zig");
const platform = @import("platform.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Timeline = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

/// The texts only have to be valid until the next one is asked for. There are no @ codes in the names.
pub const Bar = struct {
    start: f64,
    end: f64,
    name: []const u8 = "",
    /// If null it is that of a button.
    color: ?Color = null,
    tooltip: []const u8 = "",
};

/// Known by the number of the row, and that in the row.
pub const Id = struct { row: usize, index: usize };

/// Where a bar goes.
pub const Place = struct { row: usize, start: f64, end: f64 };

/// The user cannot do what has no function here.
pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        rows: *const fn (*anyopaque) usize,
        rowName: *const fn (*anyopaque, usize) Error![]const u8,
        /// How many bars are in a row.
        count: *const fn (*anyopaque, row: usize) usize,
        /// In any order. Later ones are on top of the others.
        bar: *const fn (*anyopaque, Id) Error!Bar,

        /// The user has moved a bar, or one of its ends. The result is its index in the row where it is now.
        move: ?*const fn (*anyopaque, Id, Place) Error!usize = null,
        /// If a bar can be there. It is asked while the user drags.
        allows: ?*const fn (*anyopaque, Id, Place) bool = null,
        remove: ?*const fn (*anyopaque, Id) Error!void = null,
    };
};

pub const Reason = enum {
    /// Another bar is selected, or none.
    selected,
    /// A bar is elsewhere, or longer or shorter.
    moved,
    /// A bar is gone.
    removed,
    /// A double click on a bar, or the enter key if when.enter_key is set.
    activated,
    /// The marker is elsewhere.
    marked,
};

/// What the numbers are.
pub const Unit = enum {
    plain,
    /// Shown as 1:05 or 1:00:00.
    seconds,
};

const Part = enum { start, whole, end };

const Hit = struct { id: Id, bar: Bar, part: Part };

const Hold = union(enum) {
    /// "held" is how far the mouse is from the start of the bar, or from the end if it holds that.
    bar: struct { id: Id, part: Part, held: f64, old: Place, now: Place },
    /// Where it was.
    marker: ?f64,
    /// The content is moved. Where the mouse and the content were.
    pan: struct { mouse: [2]i32, area: [2]i32 },
};

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// Change them with setRange().
first: f64 = 0,
last: f64 = 100,
unit: Unit = .plain,
/// The user only gets multiples of this. Zero allows everything.
step: f64 = 0,
/// How many pixels one of the unit has. Change it with setZoom() and showAll().
zoom: f64 = 1,
/// The zoom follows the size of the view, so that all of it is seen. This ends when the user or the program zooms.
fits: bool = true,
/// Such as what is played now. The user moves it at the top, if there is one. Change it with setMarker().
marker: ?f64 = null,
/// Change it with select().
selected: ?Id = null,
/// Why it called back.
reason: Reason = .selected,
area: ScrollArea,
/// The width of the names, and what they were measured with. Null if that has to be done again.
names: ?struct { width: i32, font: Font, size: f32 } = null,
/// While the mouse button is down.
hold: ?Hold = null,
/// It is not only a click.
has_moved: bool = false,
sets_cursor: bool = false,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*Timeline {
    const t = try app.gpa.create(Timeline);
    t.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &t.group.widget;
    errdefer w.destroy();
    t.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try t.area.init(&t.group);
    try parent.add(w);
    return t;
}

fn from(w: *Widget) *Timeline {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const t = from(w);
    t.group.deinit();
    app.gpa.destroy(t);
}

// Items

/// The context has to live as long as the widget, or until there is another one.
pub fn setSource(t: *Timeline, source: ?Source) void {
    t.source = source;
    t.selected = null;
    t.itemsChanged();
}

/// Call this when the program has changed anything. What the user holds with the mouse is let go.
pub fn itemsChanged(t: *Timeline) void {
    t.endHold();
    t.names = null;
    if (t.selected) |id| {
        if (!t.exists(id)) t.selected = null;
    }
    t.group.widget.relayout();
    t.group.widget.redraw();
}

fn exists(t: *const Timeline, id: Id) bool {
    const s = t.source orelse return false;
    return id.row < s.vtable.rows(s.context) and id.index < s.vtable.count(s.context, id.row);
}

/// What can be seen and used, with the first before the last.
pub fn setRange(t: *Timeline, first: f64, last: f64) void {
    std.debug.assert(first < last);
    t.endHold();
    t.first = first;
    t.last = last;
    t.group.widget.relayout();
    t.group.widget.redraw();
}

/// Does not call back.
pub fn select(t: *Timeline, to: ?Id) void {
    if (std.meta.eql(to, t.selected)) return;
    t.selected = to;
    t.group.widget.redraw();
}

/// Null for none. Does not call back.
pub fn setMarker(t: *Timeline, to: ?f64) void {
    if (to == t.marker) return;
    t.marker = to;
    t.group.widget.redraw();
}

/// What is in the middle stays there.
pub fn setZoom(t: *Timeline, to: f64) void {
    t.zoomAt(to, @divTrunc(t.area.view.w, 2));
}

/// Also when the size changes later, until there is another zoom.
pub fn showAll(t: *Timeline) void {
    t.fits = true;
    t.group.widget.relayout();
    t.group.widget.redraw();
}

/// What is so many pixels from the start of the view stays there.
fn zoomAt(t: *Timeline, to: f64, at: i32) void {
    // Pixels are counted with 31 bits, and there has to be some room for sums.
    const new = std.math.clamp(to, 1 / (t.last - t.first), (1 << 29) / (t.last - t.first));
    if (std.math.isNan(to)) return;
    t.fits = false;
    if (new == t.zoom) return;
    const value = @as(f64, @floatFromInt(t.area.x + at)) / t.zoom;
    t.zoom = new;
    t.area.x = @intFromFloat(std.math.clamp(@round(value * new) - @as(f64, @floatFromInt(at)), 0, 1 << 29));
    t.group.widget.relayout();
    t.group.widget.redraw();
}

/// Scrolls until this is seen.
pub fn reveal(t: *Timeline, place: Place) Error!void {
    const w = &t.group.widget;
    if (w.layout_damage.any()) try w.layout();
    const h = try rowHeight(w);
    const x = t.pixels(place.start);
    t.area.reveal(.init(x, @as(i32, @intCast(place.row)) * h, @max(1, t.pixels(place.end) - x), h));
}

/// This may call back, so do nothing after it.
fn tell(t: *Timeline, reason: Reason) void {
    t.reason = reason;
    if (reason == .selected or reason == .marked) t.group.widget.tellChange() else t.group.widget.doCallback();
}

// Places

fn lineHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @intFromFloat(@ceil(m.ascent + m.descent));
}

pub fn rowHeight(w: *const Widget) Error!i32 {
    return try lineHeight(w) + w.scaled(10);
}

fn textWidth(w: *const Widget, text: []const u8) Error!i32 {
    return @intFromFloat(@ceil(try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), text)));
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = w.scaled(360) + 1000 - inside.w, .h = try rowHeight(w) * 5 + 1000 - inside.h };
}

fn layout(w: *Widget) Error!void {
    const t = from(w);
    try Widget.layoutDefault(w);
    const h = try rowHeight(w);
    t.area.setLine(h);
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const rows = if (t.source) |s| s.vtable.rows(s.context) else 0;
    if (t.names == null or t.names.?.font != font or t.names.?.size != size) {
        var most: i32 = 0;
        if (t.source) |s| for (0..rows) |i| {
            most = @max(most, try textWidth(w, try s.vtable.rowName(s.context, i)));
        };
        t.names = .{ .width = if (most == 0) 0 else most + 2 * w.scaled(6), .font = font, .size = size };
    }
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    // The names have no more than half of it.
    const names = @min(t.names.?.width, @divTrunc(all.w, 2));
    const total: usize = rows * @as(usize, @intCast(h));
    const r = Widget.placedIn(.init(all.x + names, all.y + h, @max(0, all.w - names), @max(0, all.h - h)), all);
    const high: i32 = @intCast(@min(1 << 29, total));
    if (t.fits) {
        // To know if there is a scrollbar beside it.
        t.area.arrange(r, .{ .w = 0, .h = high });
        t.zoom = @as(f64, @floatFromInt(@max(1, t.area.view.w))) / (t.last - t.first);
    }
    t.area.arrange(r, .{ .w = t.pixels(t.last), .h = high });
    try t.group.layoutChildren();
}

/// From the start of the content.
fn pixels(t: *const Timeline, value: f64) i32 {
    return @intFromFloat(@round(std.math.clamp((value - t.first) * t.zoom, -(1 << 29), 1 << 29)));
}

/// Where a time is in the widget.
pub fn xOf(t: *const Timeline, value: f64) i32 {
    return t.area.view.x - t.area.x + t.pixels(value);
}

/// The time at a place in the widget.
pub fn valueAt(t: *const Timeline, x: i32) f64 {
    return t.first + @as(f64, @floatFromInt(x - t.area.view.x + t.area.x)) / t.zoom;
}

/// The nearest that the user may choose.
fn rounded(t: *const Timeline, value: f64) f64 {
    if (t.step <= 0) return value;
    // Dividing by the whole number gives the exact 0.3 instead of 3 * 0.1.
    const parts = @round(1 / t.step);
    if (t.step < 1 and @abs(parts * t.step - 1) < 0.001) return @round(value * parts) / parts;
    return @round(value / t.step) * t.step;
}

/// Where a bar is in the widget.
pub fn placeOf(t: *const Timeline, p: Place) Error!Rectangle {
    const h = try rowHeight(&t.group.widget);
    const x = t.xOf(p.start);
    const gap = t.group.widget.scaled(2);
    return .init(x, t.area.view.y - t.area.y + @as(i32, @intCast(p.row)) * h + gap, @max(1, t.xOf(p.end) - x), h - 2 * gap);
}

/// Where the times are written.
fn header(t: *const Timeline) Rectangle {
    const w = &t.group.widget;
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    return .init(t.area.view.x, all.y, t.area.view.w, @max(0, t.area.view.y - all.y));
}

/// The one at the mouse. The selected one is on top of the others.
fn barAtMouse(t: *const Timeline) Error!?Hit {
    const s = t.source orelse return null;
    const w = &t.group.widget;
    const x = app.current.x;
    const y = app.current.y;
    if (!t.area.view.contains(x, y)) return null;
    const row: usize = @intCast(@divTrunc(y - t.area.view.y + t.area.y, try rowHeight(w)));
    if (s.vtable.rows(s.context) <= row) return null;
    var best: ?Hit = null;
    for (0..s.vtable.count(s.context, row)) |i| {
        const id: Id = .{ .row = row, .index = i };
        const bar = try s.vtable.bar(s.context, id);
        const r = try t.placeOf(.{ .row = row, .start = bar.start, .end = bar.end });
        if (!r.contains(x, y)) continue;
        // Something is left to move all of it, also if it is short.
        const reach = @min(w.scaled(5), @divTrunc(r.w, 4));
        best = .{ .id = id, .bar = bar, .part = if (x - r.x < reach) .start else if (r.w - reach <= x - r.x) .end else .whole };
        if (std.meta.eql(t.selected, id)) break;
    }
    return best;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(t: *Timeline, e: Event) Error!bool {
    const w = &t.group.widget;
    const a = &t.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .focus_change => return true,
        .enter, .move => {
            if (a.send(e)) {
                t.setCursor(null);
                return true;
            }
            try t.pointed();
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => {
            if (!app.current.modifiers.ctrl) return a.send(e) or a.turn(app.current.dx, app.current.dy);
            if (app.current.dy == 0 or t.hold != null) return true;
            t.zoomAt(t.zoom * std.math.pow(f64, 1.25, -app.current.dy), std.math.clamp(app.current.x - a.view.x, 0, @max(0, a.view.w)));
            return true;
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left and app.current.button != .middle) return false;
            if (t.header().contains(app.current.x, app.current.y)) {
                if (app.current.button != .left or t.marker == null) return true;
                t.endHold();
                t.hold = .{ .marker = t.marker };
                try t.follow();
                return true;
            }
            if (!Widget.eventInside(a.view)) return a.send(e);
            try t.pushed();
            return true;
        },
        .drag => {
            const h = t.hold orelse return true;
            if (h != .marker and app.current.is_click and !t.has_moved) return true;
            t.has_moved = true;
            try t.follow();
            return true;
        },
        // Goes on at the edge.
        .timeout => {
            if (t.hold == null or !w.isPushed()) return true;
            const by = t.pastEdge();
            // Faster if it is farther away.
            a.scrollBy(@floatFromInt(std.math.clamp(by[0], -40, 40)), @floatFromInt(std.math.clamp(by[1], -40, 40)));
            try t.follow();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            try t.released();
            return true;
        },
        .cancel => {
            const h = t.hold orelse return false;
            t.endHold();
            switch (h) {
                .bar => {},
                .pan => |p| a.scrollTo(p.area[0], p.area[1]),
                .marker => |old| if (old != t.marker) {
                    t.setMarker(old);
                    t.tell(.marked);
                },
            }
            return true;
        },
        .hide => {
            t.endHold();
            return Group.handleWidget(w, e);
        },
        .key => return t.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

fn endHold(t: *Timeline) void {
    if (t.hold == null) return;
    t.hold = null;
    t.has_moved = false;
    t.group.widget.removeTimeout();
    t.group.widget.redraw();
}

/// This may call back, so do nothing after it.
fn pushed(t: *Timeline) Error!void {
    const w = &t.group.widget;
    const a = &t.area;
    t.endHold();
    if (w.layout_damage.any()) try w.layout();
    const pan: Hold = .{ .pan = .{ .mouse = .{ app.current.x, app.current.y }, .area = .{ a.x, a.y } } };
    if (app.current.button == .middle) {
        t.hold = pan;
        return;
    }
    var to: ?Id = null;
    if (try t.barAtMouse()) |hit| {
        to = hit.id;
        const at: Place = .{ .row = hit.id.row, .start = hit.bar.start, .end = hit.bar.end };
        const held = t.valueAt(app.current.x) - if (hit.part == .end) at.end else at.start;
        if (t.source.?.vtable.move != null) t.hold = .{ .bar = .{ .id = hit.id, .part = hit.part, .held = held, .old = at, .now = at } };
    } else t.hold = pan;
    if (std.meta.eql(to, t.selected)) return;
    // Two clicks on different ones are no double click.
    app.current.clicks = 0;
    t.select(to);
    t.tell(.selected);
}

/// How far the mouse is out of the view.
fn pastEdge(t: *const Timeline) [2]i32 {
    const r = t.area.view;
    const x = app.current.x - r.x;
    const y = app.current.y - r.y;
    return .{
        x - std.math.clamp(x, 0, @max(0, r.w - 1)),
        // At the top is where the marker is moved.
        if (t.hold != null and t.hold.? == .marker) 0 else y - std.math.clamp(y, 0, @max(0, r.h - 1)),
    };
}

/// The mouse is elsewhere, or the content has been scrolled below it. This may call back, so do nothing after it.
fn follow(t: *Timeline) Error!void {
    const w = &t.group.widget;
    const a = &t.area;
    if (w.layout_damage.any()) try w.layout();
    const past = t.pastEdge();
    const h = if (t.hold) |*h| h else return;
    if (h.* != .pan and (past[0] != 0 or past[1] != 0) and !w.hasTimeout()) try w.addTimeout(0.05);
    // What is moved stays in view. The end is after the last pixel.
    const value = t.valueAt(app.current.x - past[0] + @intFromBool(0 < past[0]));
    switch (h.*) {
        .pan => |p| a.scrollTo(
            std.math.clamp(p.area[0] + p.mouse[0] - app.current.x, 0, a.content.w - a.view.w),
            std.math.clamp(p.area[1] + p.mouse[1] - app.current.y, 0, a.content.h - a.view.h),
        ),
        .marker => {
            const to = std.math.clamp(t.rounded(value), t.first, t.last);
            if (to == t.marker) return;
            t.setMarker(to);
            t.tell(.marked);
        },
        .bar => |*b| {
            const s = t.source orelse return;
            var to = b.old;
            const wanted = value - b.held;
            switch (b.part) {
                .whole => {
                    const row = @divTrunc(app.current.y - past[1] - a.view.y + a.y, try rowHeight(w));
                    to.row = @min(@as(usize, @intCast(row)), s.vtable.rows(s.context) -| 1);
                    to = t.movedTo(to, wanted);
                },
                .start => to.start = @min(@max(t.rounded(wanted), t.first), b.old.end - t.least()),
                .end => to.end = @max(@min(t.rounded(wanted), t.last), b.old.start + t.least()),
            }
            if (std.meta.eql(to, b.now) or !t.allowed(s, b.id, to)) return;
            b.now = to;
            w.redraw();
        },
    }
}

/// As long as it was, and inside of the range.
fn movedTo(t: *const Timeline, p: Place, start: f64) Place {
    const length = p.end - p.start;
    const at = @max(t.first, @min(t.last - length, t.rounded(start)));
    return .{ .row = p.row, .start = at, .end = at + length };
}

/// A bar that the user makes shorter still has this length.
fn least(t: *const Timeline) f64 {
    return @max(t.step, 1 / t.zoom);
}

fn allowed(_: *const Timeline, s: Source, id: Id, to: Place) bool {
    return if (s.vtable.allows) |allows| allows(s.context, id, to) else true;
}

/// This may call back, so do nothing after it.
fn released(t: *Timeline) Error!void {
    const h = t.hold;
    const has_moved = t.has_moved;
    t.endHold();
    if (!has_moved) {
        if (h != null and h.? == .marker) return;
        if (t.selected != null and app.current.button == .left and app.current.is_click and app.current.clicks == 1) t.tell(.activated);
        return;
    }
    const b = if (h.? == .bar) h.?.bar else return;
    if (!std.meta.eql(b.old, b.now)) try t.move(b.id, b.now);
}

/// This may call back, so do nothing after it.
fn move(t: *Timeline, id: Id, to: Place) Error!void {
    const s = t.source.?;
    t.selected = .{ .row = to.row, .index = try s.vtable.move.?(s.context, id, to) };
    t.itemsChanged();
    t.tell(.moved);
}

/// This may call back, so do nothing after it.
fn handleKey(t: *Timeline) Error!bool {
    const w = &t.group.widget;
    const a = &t.area;
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    const s = t.source orelse return false;
    if (t.hold != null) return true;
    if (w.layout_damage.any()) try w.layout();
    const here = if (t.selected) |id| if (t.exists(id)) id else null else null;
    switch (app.current.key) {
        // Time is not mirrored, so these are the directions on the screen.
        .left, .right, .up, .down => |key| {
            if (m.shift and !m.ctrl) return false;
            const id = here orelse {
                if (m.ctrl) return true;
                for (0..s.vtable.rows(s.context)) |row| {
                    if (try t.nearest(s, row, -std.math.inf(f64))) |i| return t.choose(s, .{ .row = row, .index = i });
                }
                return true;
            };
            if (m.ctrl) return t.moveByKey(s, id, key, m.shift);
            const bar = try s.vtable.bar(s.context, id);
            switch (key) {
                .left, .right => return t.choose(s, .{ .row = id.row, .index = try t.beside(s, id, bar.start, key == .right) orelse return true }),
                else => {
                    // The nearest one in the next row that has some.
                    var row = id.row;
                    while (if (key == .up) 0 < row else row + 1 < s.vtable.rows(s.context)) {
                        row = if (key == .up) row - 1 else row + 1;
                        if (try t.nearest(s, row, (bar.start + bar.end) / 2)) |i| return t.choose(s, .{ .row = row, .index = i });
                    }
                    return true;
                },
            }
        },
        .home, .end => |key| {
            if (m.ctrl or m.shift) return false;
            a.scrollTo(if (key == .home) 0 else a.content.w - a.view.w, a.y);
            return true;
        },
        .enter, .keypad_enter => {
            if (here == null or m.ctrl or m.shift or !w.when.enter_key) return false;
            t.tell(.activated);
            return true;
        },
        .delete, .backspace => {
            if (m.ctrl or m.shift) return false;
            try (s.vtable.remove orelse return false)(s.context, here orelse return false);
            t.selected = null;
            t.itemsChanged();
            t.tell(.removed);
            return true;
        },
        else => {
            if (m.ctrl) return false;
            const larger = std.mem.eql(u8, app.current.text, "+");
            if (!larger and !std.mem.eql(u8, app.current.text, "-")) return false;
            t.setZoom(if (larger) t.zoom * 1.25 else t.zoom / 1.25);
            return true;
        },
    }
}

/// With shift the end of the bar is moved. This may call back, so do nothing after it.
fn moveByKey(t: *Timeline, s: Source, id: Id, key: @TypeOf(app.current.key), only_end: bool) Error!bool {
    if (s.vtable.move == null) return true;
    const bar = try s.vtable.bar(s.context, id);
    const old: Place = .{ .row = id.row, .start = bar.start, .end = bar.end };
    var to = old;
    // Something that can be seen, if there are no steps.
    const step = if (0 < t.step) t.step else 8 / t.zoom;
    const by = if (key == .left) -step else step;
    switch (key) {
        .left, .right => if (only_end) {
            to.end = @max(@min(t.rounded(old.end + by), t.last), old.start + t.least());
        } else {
            to = t.movedTo(old, old.start + by);
        },
        else => {
            if (only_end) return false;
            to.row = if (key == .up) id.row -| 1 else @min(id.row + 1, s.vtable.rows(s.context) - 1);
        },
    }
    if (std.meta.eql(old, to) or !t.allowed(s, id, to)) return true;
    try t.reveal(to);
    try t.move(id, to);
    return true;
}

/// This may call back, so do nothing after it.
fn choose(t: *Timeline, s: Source, id: Id) Error!bool {
    const bar = try s.vtable.bar(s.context, id);
    t.select(id);
    try t.reveal(.{ .row = id.row, .start = bar.start, .end = bar.end });
    t.tell(.selected);
    return true;
}

/// The bar in this row whose middle is nearest to this time.
fn nearest(_: *const Timeline, s: Source, row: usize, to: f64) Error!?usize {
    var best: ?usize = null;
    var away: f64 = undefined;
    for (0..s.vtable.count(s.context, row)) |i| {
        const bar = try s.vtable.bar(s.context, .{ .row = row, .index = i });
        const middle = (bar.start + bar.end) / 2;
        const this = if (std.math.isInf(to)) middle else @abs(middle - to);
        if (best != null and away <= this) continue;
        best = i;
        away = this;
    }
    return best;
}

/// The next one in the row that begins later, or the one before. Those that begin at the same time are in the order of their numbers.
fn beside(_: *const Timeline, s: Source, id: Id, start: f64, later: bool) Error!?usize {
    var best: ?usize = null;
    var at: f64 = undefined;
    for (0..s.vtable.count(s.context, id.row)) |i| {
        const this = (try s.vtable.bar(s.context, .{ .row = id.row, .index = i })).start;
        if (i == id.index or isBefore(this, i, start, id.index) == later) continue;
        if (best) |k| if (isBefore(at, k, this, i) == later) continue;
        best = i;
        at = this;
    }
    return best;
}

fn isBefore(a: f64, i: usize, b: f64, k: usize) bool {
    return a < b or (a == b and i < k);
}

fn setCursor(t: *Timeline, to: ?platform.Cursor) void {
    if (to == null and !t.sets_cursor) return;
    t.sets_cursor = to != null;
    t.group.widget.cursor = to;
}

fn pointed(t: *Timeline) Error!void {
    const w = &t.group.widget;
    const hit = try t.barAtMouse() orelse {
        t.setCursor(null);
        return Tooltip.enter(w, .{}, "");
    };
    t.setCursor(if (hit.part != .whole and t.source.?.vtable.move != null) .we else null);
    const area = (try t.placeOf(.{ .row = hit.id.row, .start = hit.bar.start, .end = hit.bar.end })).intersect(t.area.view);
    if (0 < hit.bar.tooltip.len) return Tooltip.enter(w, area, hit.bar.tooltip);
    // The name if not all of it is seen.
    if (try textWidth(w, hit.bar.name) <= area.w - 2 * w.scaled(6)) return Tooltip.enter(w, .{}, "");
    const name = try Tooltip.quoted(app.gpa, hit.bar.name);
    defer app.gpa.free(name);
    Tooltip.enter(w, area, name);
}

// The times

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

/// With as many digits as the step needs.
pub fn write(buffer: *[48]u8, unit: Unit, value: f64, step: f64) []const u8 {
    const digits: usize = @intFromFloat(std.math.clamp(@ceil(-@log10(step) - 1e-9), 0, 12));
    // Not more than fit there.
    const v = std.math.clamp(value, -1e15, 1e15);
    if (unit == .plain) return std.fmt.bufPrint(buffer, "{d:.[1]}", .{ if (@abs(v) < step / 1000) 0 else v, digits }) catch unreachable;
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

/// Room for the widest one, and a gap.
fn stepNow(t: *const Timeline) Error!f64 {
    const w = &t.group.widget;
    var wide: i32 = 0;
    var step = tickStep(t.unit, t.zoom, @floatFromInt(w.scaled(20)));
    // More digits need more room, but then there are less.
    for (0..3) |_| {
        for ([_]f64{ t.first, t.last }) |v| {
            var buffer: [48]u8 = undefined;
            wide = @max(wide, try textWidth(w, write(&buffer, t.unit, v, step)));
        }
        step = tickStep(t.unit, t.zoom, @floatFromInt(wide + w.scaled(16)));
    }
    return step;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const t = from(w);
    const own = w.damage.own();
    if (own) {
        try w.drawBox(c);
        c.setStyle(w.style, w.flags);
        c.font = w.style.get(.text_font);
        c.size = w.style.get(.text_size);
        try t.drawAll(c);
    }
    try t.area.draw(c, own);
}

fn drawAll(t: *Timeline, c: *Canvas) Error!void {
    const w = &t.group.widget;
    const r = t.area.view;
    const back = w.style.get(.color);
    const button = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color).lerp(back, fades);
    const strong = w.style.get(.selection_color).lerp(back, if (w.isFocused()) fades else 0.4);
    const line = try lineHeight(w);
    const h = try rowHeight(w);
    const pad = w.scaled(6);
    const ascent = @ceil((try app.fonts.metrics(c.font, c.size)).ascent);

    // Around the bars: the times, the names and the corner.
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    c.color = button;
    c.fillRect(all);
    c.color = back;
    c.fillRect(r);

    const s = t.source;
    const rows = if (s) |k| k.vtable.rows(k.context) else 0;
    const top: usize = @intCast(@divTrunc(t.area.y, h));
    const end = @min(rows, top + @as(usize, @intCast(@divTrunc(r.h, h))) + 2);
    if (s) |k| if (0 < t.names.?.width) {
        // Beside the scrollbar if that is there, too.
        const wide = @min(t.names.?.width, @divTrunc(all.w, 2));
        const column = Widget.placedIn(.init(all.x, r.y, wide, r.h), all);
        try c.pushClip(column);
        defer c.popClip();
        c.color = w.style.get(.label_color).lerp(button, fades);
        for (top..end) |i| {
            const y = r.y - t.area.y + @as(i32, @intCast(i)) * h;
            const room: Rectangle = .init(column.x + pad, y + @divTrunc(h - line, 2), column.w - 2 * pad, line);
            try label_text.drawCut(c, try k.vtable.rowName(k.context, i), room, Widget.onScreen(.{ .align_left = true }));
        }
    };

    // The times, and lines below them.
    const step = try t.stepNow();
    const head = t.header();
    var n = @ceil(@max(t.first, t.valueAt(r.x) - step) / step - 1e-9);
    const until = @min(t.last, t.valueAt(r.right()) + step);
    while (n * step <= until + step * 1e-9) : (n += 1) {
        const x = t.xOf(n * step);
        {
            try c.pushClip(r);
            defer c.popClip();
            c.color = ink.lerp(back, 0.85);
            c.fillRect(.init(x, r.y, 1, r.h));
        }
        try c.pushClip(head);
        defer c.popClip();
        c.color = w.style.get(.label_color).lerp(button, fades);
        c.fillRect(.init(x, head.bottom() - w.scaled(4), 1, w.scaled(4)));
        var buffer: [48]u8 = undefined;
        try c.drawText(write(&buffer, t.unit, n * step, step), @floatFromInt(x + w.scaled(3)), @as(f32, @floatFromInt(head.y + w.scaled(2))) + ascent);
    }

    if (s) |k| {
        try c.pushClip(r);
        defer c.popClip();
        c.color = ink.lerp(back, 0.85);
        for (top..end) |i| c.fillRect(.init(r.x, r.y - t.area.y + @as(i32, @intCast(i + 1)) * h - 1, r.w, 1));
        const held = if (t.hold != null and t.hold.? == .bar and t.has_moved) t.hold.?.bar else null;
        for (top..end) |row| for (0..k.vtable.count(k.context, row)) |i| {
            const id: Id = .{ .row = row, .index = i };
            // This one is on top of the others.
            if (std.meta.eql(t.selected, id)) continue;
            const bar = try k.vtable.bar(k.context, id);
            try t.drawBar(c, bar, try t.placeOf(.{ .row = row, .start = bar.start, .end = bar.end }), null, fades);
        };
        if (t.selected) |id| if (t.exists(id)) {
            const bar = try k.vtable.bar(k.context, id);
            const at: Place = if (held) |b| b.now else .{ .row = id.row, .start = bar.start, .end = bar.end };
            try t.drawBar(c, bar, try t.placeOf(at), strong, fades);
        };
    }

    if (t.marker) |v| {
        const x = t.xOf(v);
        const half = w.scaled(5);
        try c.pushClip(.init(r.x, head.y, r.w, r.bottom() - head.y));
        defer c.popClip();
        c.color = w.style.get(.selection_color).lerp(back, fades);
        c.fillRect(.init(x, head.y, 1, r.bottom() - head.y));
        const middle = @as(f32, @floatFromInt(x)) + 0.5;
        const low: f32 = @floatFromInt(head.bottom());
        const size: f32 = @floatFromInt(half);
        try c.addVertex(middle - size, low - 2 * size);
        try c.addVertex(middle + size, low - 2 * size);
        try c.addVertex(middle + size, low - size);
        try c.addVertex(middle, low);
        try c.addVertex(middle - size, low - size);
        try c.fillPath();
    }
}

fn drawBar(t: *const Timeline, c: *Canvas, bar: Bar, r: Rectangle, frame: ?Color, fades: f32) Error!void {
    const w = &t.group.widget;
    const view = t.area.view;
    const seen = r.intersect(view);
    if (seen.isEmpty()) return;
    const back = w.style.get(.color);
    const color = (bar.color orelse w.style.get(.button_color)).lerp(back, fades);
    c.color = color;
    c.fillRect(seen);
    c.color = frame orelse Color.black.lerp(color, 0.6);
    // Its ends are only drawn if they are in view.
    const outer: Rectangle = .init(@max(r.x, view.x - 10), r.y, 0, r.h);
    const right = @min(r.right(), view.right() + 10);
    for (0..if (frame == null) 1 else @intCast(w.scaled(2))) |k| {
        const d: i32 = @intCast(k);
        c.strokeRect(.init(outer.x + d, outer.y + d, right - outer.x - 2 * d, outer.h - 2 * d));
    }
    // The name stays in view while a part of the bar is.
    const pad = w.scaled(6);
    const line = try lineHeight(w);
    const room: Rectangle = .init(seen.x + pad, r.y + @divTrunc(r.h - line, 2), seen.w - 2 * pad, line);
    if (room.w < line) return;
    c.color = Color.black.contrast(color).lerp(color, fades);
    try label_text.drawCut(c, bar.name, room, .{ .align_left = true });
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
    }) |case| try std.testing.expectEqualStrings(case[3], write(&buffer, case[0], case[1], case[2]));
}
