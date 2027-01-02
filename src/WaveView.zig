// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a sound recording as a wave, in which the user selects a part. It asks the program only for what is in view, so the recording may
//! be long. There is no sound here: playing it is up to the program, which sets the marker to where it is.
//!
//! For parts that are moved in time see Timeline.zig, and for a few numbers Chart.zig.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Chart = @import("Chart.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const fields = @import("fields.zig");
const time_scale = @import("time_scale.zig");
const WaveView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

/// Writes seconds such as 1:05.2, with as many digits as the step needs.
pub fn write(buffer: *[48]u8, seconds: f64, step: f64) []const u8 {
    return time_scale.write(buffer, .seconds, seconds, step);
}

/// The lowest and the highest one of some samples, which go from -1 to 1.
pub const Peaks = struct {
    low: f32,
    high: f32,

    const none: Peaks = .{ .low = std.math.inf(f32), .high = -std.math.inf(f32) };
    fn with(a: Peaks, b: Peaks) Peaks {
        return .{ .low = @min(a.low, b.low), .high = @max(a.high, b.high) };
    }
};

/// Samples are known by their number. The first one is 0.
pub const Range = struct {
    start: usize,
    /// After the last one.
    end: usize,

    pub fn len(r: Range) usize {
        return r.end - r.start;
    }
};

/// See Samples for one that has all of them in memory.
pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,
    /// In each channel.
    count: usize,
    channels: u8 = 1,
    /// How many there are in a second.
    rate: f64,

    pub const VTable = struct {
        /// Of at least one sample, or of all that a pixel stands for, which may be very many.
        peaks: *const fn (*anyopaque, channel: u8, Range) Error!Peaks,
    };
};

pub const Reason = enum {
    /// Something else is selected, see selected().
    selected,
    /// The user has moved the marker.
    marked,
};

group: Group,
/// Change it with setSource() and setCount().
source: ?Source = null,
/// The selected part is between these. If they are the same this is a place between two samples. Change them with select().
anchor: usize = 0,
/// The end that the user moves with the keyboard.
caret: usize = 0,
/// Such as what is played now. The user moves it at the top, if there is one. Change it with setMarker().
marker: ?usize = null,
/// Why it called back.
reason: Reason = .selected,
/// How many pixels a sample has. Change it with setZoom(), show() and showAll().
zoom: f64 = 1,
/// The zoom follows the size of the view, so that all of it is seen. This ends when the user or the program zooms in.
fits: bool = true,
/// If null it is the first one of a Chart. Call redraw() of the widget after a change, also of the next one.
color: ?Color = null,
/// Quiet ones are easier to see if this is more than 1.
gain: f32 = 1,
area: ScrollArea,
/// Where it has scrolled to by zooming, as area.x is rounded. Else what is at the mouse would move away with many steps.
exact_x: f64 = 0,
/// While the mouse button is down.
hold: ?union(enum) {
    /// What was selected before.
    selection: [2]usize,
    marker: ?usize,
    /// Where the mouse and the content were.
    pan: [2]i32,
} = null,
sets_cursor: bool = false,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*WaveView {
    const v = try app.gpa.create(WaveView);
    v.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try v.area.init(&v.group);
    v.area.vertical = .never;
    try parent.add(w);
    return v;
}

fn from(w: *Widget) *WaveView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.group.deinit();
    app.gpa.destroy(v);
}

// The recording

/// Shows all of it. The context has to live as long as the widget, or until there is another one.
pub fn setSource(v: *WaveView, source: ?Source) void {
    if (source) |s| std.debug.assert(0 < s.rate and 0 < s.channels);
    v.endHold();
    v.source = source;
    v.anchor = 0;
    v.caret = 0;
    v.marker = null;
    v.showAll();
}

/// If it is longer or shorter now, such as while it is recorded. If only other samples are there redraw() of the widget is enough.
pub fn setCount(v: *WaveView, count: usize) void {
    if (v.source == null) return;
    v.source.?.count = count;
    v.anchor = @min(v.anchor, count);
    v.caret = @min(v.caret, count);
    if (v.marker) |m| v.marker = @min(m, count);
    v.group.widget.relayout();
    v.group.widget.redraw();
}

fn countOf(v: *const WaveView) usize {
    return if (v.source) |s| s.count else 0;
}

/// Without any samples in it, it is where the user has clicked.
pub fn selected(v: *const WaveView) Range {
    return .{ .start = @min(v.anchor, v.caret), .end = @max(v.anchor, v.caret) };
}

/// Does not call back.
pub fn select(v: *WaveView, range: Range) void {
    _ = v.setEnds(@min(range.start, v.countOf()), @min(range.end, v.countOf()));
}

fn setEnds(v: *WaveView, anchor: usize, caret: usize) bool {
    if (anchor == v.anchor and caret == v.caret) return false;
    v.anchor = anchor;
    v.caret = caret;
    v.group.widget.redraw();
    return true;
}

/// Null for none. Does not call back.
pub fn setMarker(v: *WaveView, to: ?usize) void {
    const new = if (to) |m| @min(m, v.countOf()) else null;
    if (new == v.marker) return;
    v.marker = new;
    v.group.widget.redraw();
}

/// This may call back, so do nothing after it.
fn tell(v: *WaveView, reason: Reason) void {
    v.reason = reason;
    v.group.widget.tellChange();
}

// Places

/// Also when the size changes later, until there is another zoom.
pub fn showAll(v: *WaveView) void {
    v.fits = true;
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Zooms to this part.
pub fn show(v: *WaveView, range: Range) Error!void {
    try v.ready();
    const wide: f64 = @floatFromInt(@max(1, v.area.view.w));
    v.zoomTo(wide / @as(f64, @floatFromInt(@max(1, range.len()))), @floatFromInt(range.start), 0);
}

/// In pixels for each sample. What is in the middle stays there.
pub fn setZoom(v: *WaveView, to: f64) void {
    v.zoomAt(to, @divTrunc(v.area.view.w, 2));
}

/// What is so many pixels from the start of the view stays there.
fn zoomAt(v: *WaveView, to: f64, at: i32) void {
    const x: f64 = @floatFromInt(v.area.x);
    const start = if (@abs(v.exact_x - x) <= 0.5) v.exact_x else x;
    v.zoomTo(to, (start + @as(f64, @floatFromInt(at))) / v.zoom, at);
}

/// Puts a sample there.
fn zoomTo(v: *WaveView, to: f64, sample: f64, at: i32) void {
    if (std.math.isNan(to) or v.countOf() == 0) return;
    const count: f64 = @floatFromInt(v.countOf());
    // It is not smaller than the view, and pixels are counted with 31 bits.
    const least = @as(f64, @floatFromInt(@max(1, v.area.view.w))) / count;
    const most = @max(least, @min(@as(f64, @floatFromInt(v.group.widget.scaled(24))), (1 << 29) / count));
    v.zoom = std.math.clamp(to, least, most);
    v.fits = v.zoom == least;
    v.exact_x = std.math.clamp(sample * v.zoom - @as(f64, @floatFromInt(at)), 0, 1 << 29);
    v.area.x = @intFromFloat(@round(v.exact_x));
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Scrolls if this one is not seen, such that what comes after it is seen, too.
pub fn reveal(v: *WaveView, sample: usize) Error!void {
    try v.ready();
    const a = &v.area;
    const x = v.xOf(sample) - a.view.x;
    if (0 <= x and x <= a.view.w) return;
    a.scrollTo(std.math.clamp(a.x + x - @divTrunc(a.view.w, 10), 0, a.content.w - a.view.w), 0);
}

fn ready(v: *WaveView) Error!void {
    const w = &v.group.widget;
    if (w.layout_damage.any()) try w.layout();
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const line = try time_scale.height(w);
    const channels: i32 = if (v.source) |s| s.channels else 1;
    return .{ .w = w.scaled(360) + 1000 - inside.w, .h = line + 3 * line * channels + Scrollbar.thickness + 1000 - inside.h };
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    const all = fields.inside(w);
    const head = @min(all.h, try time_scale.height(w));
    a.setLine(w.scaled(20));
    const r: Rectangle = .init(all.x, all.y + head, all.w, all.h - head);
    const count: f64 = @floatFromInt(@max(1, v.countOf()));
    const least = @as(f64, @floatFromInt(@max(1, all.w))) / count;
    if (v.zoom <= least) v.fits = true;
    if (v.fits) v.zoom = least;
    a.arrange(r, .{ .w = if (v.fits) 0 else @intFromFloat(@min(1 << 29, @ceil(count * v.zoom))), .h = 0 });
    try v.group.layoutChildren();
}

fn header(v: *const WaveView) Rectangle {
    const all = fields.inside(&v.group.widget);
    return .init(v.area.view.x, all.y, v.area.view.w, v.area.view.y - all.y);
}

/// Where a sample is in the widget.
pub fn xOf(v: *const WaveView, sample: usize) i32 {
    const x = @min(1 << 30, @round(@as(f64, @floatFromInt(sample)) * v.zoom));
    return v.area.view.x - v.area.x + @as(i32, @intFromFloat(x));
}

/// The nearest place between two samples.
pub fn sampleAt(v: *const WaveView, x: i32) usize {
    const from_start = @as(f64, @floatFromInt(@max(0, x - v.area.view.x + v.area.x)));
    return @min(v.countOf(), @as(usize, @intFromFloat(@round(from_start / v.zoom))));
}

fn scale(v: *const WaveView, s: Source) time_scale.Scale {
    return .{
        .unit = .seconds,
        .first = 0,
        .last = @as(f64, @floatFromInt(s.count)) / s.rate,
        .zoom = v.zoom * s.rate,
        .view = v.area.view,
        .hidden = v.area.x,
    };
}

/// The end of the selected part that is at the mouse. It is the other one that stays.
fn edgeAtMouse(v: *const WaveView) ?Range {
    const r = v.selected();
    if (r.len() == 0 or !Widget.eventInside(v.area.view)) return null;
    const x = app.current.x;
    const start = v.xOf(r.start);
    const end = v.xOf(r.end);
    // Something between them is left for a click.
    const near = @min(v.group.widget.scaled(4), @divTrunc(end - start, 3));
    if (@abs(x - end) <= near) return .{ .start = r.start, .end = r.end };
    if (@abs(x - start) <= near) return .{ .start = r.end, .end = r.start };
    return null;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(v: *WaveView, e: Event) Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .enter, .move => {
            v.setEdgeCursor();
            return a.send(e) or Widget.handleDefault(w, e);
        },
        .mouse_wheel => {
            if (a.send(e)) return true;
            // There is only one direction to go.
            if (!app.current.modifiers.ctrl) return a.turn(app.current.dx + app.current.dy, 0);
            if (v.hold == null) {
                try v.ready();
                v.zoomAt(v.zoom * std.math.pow(f64, 1.25, -app.current.dy), std.math.clamp(app.current.x - a.view.x, 0, a.view.w));
            }
            return true;
        },
        .push => {
            if (w.isPushed()) return true;
            if (a.send(e)) return true;
            if (app.current.button != .left and app.current.button != .middle) return false;
            try v.ready();
            try v.pushed();
            return true;
        },
        .drag => {
            // A click on an end does not move it.
            if (!app.current.is_click) try v.follow();
            return true;
        },
        // Goes on at the edge.
        .timeout => {
            a.scrollStep(.{ a.pastMouse()[0], 0 });
            try v.follow();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            v.endHold();
            v.setEdgeCursor();
            return true;
        },
        .cancel => {
            const h = v.hold orelse return false;
            v.endHold();
            switch (h) {
                .selection => |old| if (v.setEnds(@min(old[0], v.countOf()), @min(old[1], v.countOf()))) v.tell(.selected),
                .marker => |old| if (old != v.marker) {
                    v.setMarker(old);
                    v.tell(.marked);
                },
                .pan => |p| a.scrollTo(p[1], 0),
            }
            return true;
        },
        .key => return v.handleKey(),
        .show, .hide, .activate, .deactivate => {
            if (e == .hide or e == .deactivate) v.endHold();
            return Group.handleWidget(w, e);
        },
        else => return Widget.handleDefault(w, e),
    }
}

fn endHold(v: *WaveView) void {
    if (v.hold == null) return;
    v.hold = null;
    v.group.widget.removeTimeout();
}

fn setEdgeCursor(v: *WaveView) void {
    const w = &v.group.widget;
    if (v.edgeAtMouse() != null) {
        v.sets_cursor = true;
        w.cursor = .we;
    } else if (v.sets_cursor) {
        v.sets_cursor = false;
        w.cursor = null;
    }
}

/// This may call back, so do nothing after it.
fn pushed(v: *WaveView) Error!void {
    v.endHold();
    if (v.source == null) return;
    if (app.current.button == .middle) {
        v.hold = .{ .pan = .{ app.current.x, v.area.x } };
        return;
    }
    if (Widget.eventInside(v.header())) {
        if (v.marker == null) return;
        v.hold = .{ .marker = v.marker };
        return v.follow();
    }
    v.hold = .{ .selection = .{ v.anchor, v.caret } };
    const at = v.sampleAt(app.current.x);
    const has_changed = if (app.current.modifiers.shift)
        v.setEnds(v.anchor, at)
    else if (v.edgeAtMouse()) |ends|
        // Which one stays is no change for the program.
        v.setEnds(ends.start, ends.end) and false
    else
        v.setEnds(at, at);
    if (has_changed) v.tell(.selected);
}

/// The mouse is elsewhere, or the content has been scrolled below it. This may call back, so do nothing after it.
fn follow(v: *WaveView) Error!void {
    const w = &v.group.widget;
    const a = &v.area;
    const h = v.hold orelse return;
    try v.ready();
    if (h == .pan) return a.scrollTo(std.math.clamp(h.pan[1] + h.pan[0] - app.current.x, 0, a.content.w - a.view.w), 0);
    if (a.pastMouse()[0] != 0) try w.scrollSoon();
    const at = v.sampleAt(std.math.clamp(app.current.x, a.view.x, a.view.right()));
    if (h == .selection) {
        if (v.setEnds(v.anchor, at)) v.tell(.selected);
    } else if (v.marker != at) {
        v.setMarker(at);
        v.tell(.marked);
    }
}

/// This may call back, so do nothing after it.
fn handleKey(v: *WaveView) Error!bool {
    const a = &v.area;
    const m = app.current.modifiers;
    const count = v.countOf();
    const command = app.current.commandLetter();
    if (m.alt or (m.meta and command == null) or count == 0) return false;
    if (v.hold != null) return true;
    try v.ready();
    // One pixel, or a sample if that is more.
    const one: usize = @intFromFloat(@max(1, @round(@as(f64, if (m.ctrl) @floatFromInt(@max(10, @divTrunc(a.view.w, 10))) else 1) / v.zoom)));
    var to = v.caret;
    // Time is not mirrored, so these are the directions on the screen.
    switch (app.current.key) {
        .left => to -|= one,
        .right => to = @min(count, to +| one),
        .home => to = 0,
        .end => to = count,
        .page_up, .page_down => |key| {
            const page: f64 = @floatFromInt(@divTrunc(a.view.w * 9, 10));
            a.scrollBy(if (key == .page_up) -page else page, 0);
            return true;
        },
        .escape => {
            if (v.anchor == v.caret) return false;
            const start = v.selected().start;
            _ = v.setEnds(start, start);
            v.tell(.selected);
            return true;
        },
        else => {
            if (command) |c| {
                if (c != 'a') return false;
                if (v.setEnds(0, count)) v.tell(.selected);
                return true;
            }
            if (m.ctrl) return false;
            const larger = std.mem.eql(u8, app.current.text, "+");
            if (!larger and !std.mem.eql(u8, app.current.text, "-")) return false;
            const by: f64 = if (larger) 1.25 else 0.8;
            // At what is selected, if that is seen.
            const x = v.xOf(v.caret) - a.view.x;
            v.zoomAt(v.zoom * by, if (0 <= x and x <= a.view.w) x else @divTrunc(a.view.w, 2));
            return true;
        },
    }
    try v.reveal(to);
    if (v.setEnds(if (m.shift) v.anchor else to, to)) v.tell(.selected);
    // At the ends it stays here, instead of moving the focus to other widgets.
    return true;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        c.setStyle(w.style, w.flags);
        c.font = w.style.get(.text_font);
        c.size = w.style.get(.text_size);
        try v.drawAll(c);
    }
    try v.area.draw(c, own);
}

fn drawAll(v: *WaveView, c: *Canvas) Error!void {
    const w = &v.group.widget;
    const r = v.area.view;
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color).lerp(back, fades);
    c.color = w.style.get(.button_color);
    c.fillRect(fields.inside(w));
    c.color = back;
    c.fillRect(r);
    const s = v.source orelse return;
    const range = v.selected();
    const start = v.xOf(range.start);
    const end = v.xOf(range.end);
    const strong = w.style.get(.selection_color).lerp(back, if (w.isFocused()) fades else 0.4);
    {
        try c.pushClip(r);
        defer c.popClip();
        c.color = strong.lerp(back, 0.7);
        c.fillRect(.init(start, r.y, end - start, r.h));
    }
    const head = v.header();
    try v.scale(s).draw(w, c, head);
    {
        try c.pushClip(r);
        defer c.popClip();
        const color = (v.color orelse Chart.usualColor(w.style, 0)).lerp(back, fades);
        for (0..s.channels) |i| {
            const top = r.y + @divTrunc(r.h * @as(i32, @intCast(i)), s.channels);
            const bottom = r.y + @divTrunc(r.h * @as(i32, @intCast(i + 1)), s.channels);
            c.color = ink.lerp(back, 0.6);
            if (0 < i) c.fillRect(.init(r.x, top, r.w, 1));
            const room: Rectangle = .init(r.x, top + 1, r.w, bottom - top - 1);
            if (room.isEmpty()) continue;
            c.fillRect(.init(room.x, room.centerY(), room.w, 1));
            c.color = color;
            try c.pushClip(room);
            defer c.popClip();
            if (v.zoom < 1) try v.drawPeaks(c, s, @intCast(i), room) else try v.drawSamples(c, s, @intCast(i), room);
        }
        c.color = strong;
        c.fillRect(.init(start, r.y, 1, r.h));
        if (start < end) c.fillRect(.init(end - 1, r.y, 1, r.h));
    }
    if (v.marker) |m| try v.scale(s).drawMarker(w, c, head, @as(f64, @floatFromInt(m)) / s.rate);
}

fn yOf(v: *const WaveView, room: Rectangle, value: f32) i32 {
    const loud = value * v.gain;
    const half = @as(f32, @floatFromInt(room.h - 1)) / 2;
    const seen = if (std.math.isNan(loud)) 0 else std.math.clamp(loud, -1, 1);
    return room.y + @as(i32, @intFromFloat(@round(half - seen * half)));
}

/// A line for each pixel, from the lowest to the highest one.
fn drawPeaks(v: *const WaveView, c: *Canvas, s: Source, channel: u8, room: Rectangle) Error!void {
    var x = room.x;
    while (x < room.right()) : (x += 1) {
        if (!c.isVisible(.init(x, room.y, 1, room.h))) continue;
        const at: f64 = @floatFromInt(x - v.area.view.x + v.area.x);
        const start: usize = @intFromFloat(@floor(at / v.zoom));
        // With the first one of the next pixel, so that there are no gaps.
        const end = @min(s.count, @as(usize, @intFromFloat(@floor((at + 1) / v.zoom))) + 1);
        if (end <= start) return;
        const p = try s.vtable.peaks(s.context, channel, .{ .start = start, .end = end });
        const y = v.yOf(room, p.high);
        c.fillRect(.init(x, y, 1, @max(1, v.yOf(room, p.low) - y + 1)));
    }
}

/// Lines from one sample to the next. These are where they begin.
fn drawSamples(v: *const WaveView, c: *Canvas, s: Source, channel: u8, room: Rectangle) Error!void {
    if (s.count == 0) return;
    const first: usize = @intFromFloat(@floor(@as(f64, @floatFromInt(v.area.x)) / v.zoom));
    const last = @min(s.count, @as(usize, @intFromFloat(@as(f64, @floatFromInt(v.area.x + room.w)) / v.zoom)) + 2);
    const dot = v.group.widget.scaled(3);
    var old: ?[2]i32 = null;
    for (@min(first, last)..last) |i| {
        const p = try s.vtable.peaks(s.context, channel, .{ .start = i, .end = i + 1 });
        const now = [2]i32{ v.xOf(i), v.yOf(room, p.high) };
        if (old) |o| c.drawLine(o[0], o[1], now[0], now[1]);
        if (@as(f64, @floatFromInt(3 * dot)) <= v.zoom) c.fillRect(.init(now[0] - @divTrunc(dot, 2), now[1] - @divTrunc(dot, 2), dot, dot));
        old = now;
    }
}

// All in memory

/// Samples from -1 to 1, those of all channels for one moment after each other. It keeps the peaks of parts of them, which is an eighth more, so that
/// a long recording is seen at once.
pub const Samples = struct {
    data: []const f32,
    channels: u8,
    /// Each has the peaks of 16 of the one before, and the first one those of 16 samples. Only whole ones.
    levels: std.ArrayList([]Peaks) = .empty,

    const step = 16;

    /// The data has to stay where it is, and must not change.
    pub fn init(gpa: std.mem.Allocator, data: []const f32, channels: u8) Error!Samples {
        var s: Samples = .{ .data = data, .channels = channels };
        errdefer s.deinit(gpa);
        while (true) {
            const n = s.countIn(s.levels.items.len) / step;
            if (n == 0) return s;
            const new = try gpa.alloc(Peaks, n * channels);
            errdefer gpa.free(new);
            for (new, 0..) |*to, i| {
                to.* = .none;
                for (0..step) |k| to.* = to.with(s.at(s.levels.items.len, i % channels, i / channels * step + k));
            }
            try s.levels.append(gpa, new);
        }
    }
    pub fn deinit(s: *Samples, gpa: std.mem.Allocator) void {
        for (s.levels.items) |level| gpa.free(level);
        s.levels.deinit(gpa);
    }

    /// They have to stay where they are while it is used.
    pub fn source(s: *Samples, rate: f64) Source {
        return .{ .context = s, .vtable = &.{ .peaks = peaksOf }, .count = s.countIn(0), .channels = s.channels, .rate = rate };
    }

    /// Level 0 are the samples.
    fn countIn(s: *const Samples, level: usize) usize {
        return (if (level == 0) s.data.len else s.levels.items[level - 1].len) / s.channels;
    }
    fn at(s: *const Samples, level: usize, channel: usize, i: usize) Peaks {
        if (level != 0) return s.levels.items[level - 1][i * s.channels + channel];
        const value = s.data[i * s.channels + channel];
        return .{ .low = value, .high = value };
    }

    pub fn peaks(s: *const Samples, channel: u8, range: Range) Peaks {
        var out: Peaks = .none;
        var start = range.start;
        var end = range.end;
        var level: usize = 0;
        while (start < end) : (level += 1) {
            // What does not fill a part of the next level. The last one has less than that.
            while (start < end and start % step != 0) : (start += 1) out = out.with(s.at(level, channel, start));
            while (start < end and end % step != 0) {
                end -= 1;
                out = out.with(s.at(level, channel, end));
            }
            start /= step;
            end /= step;
        }
        return out;
    }
    fn peaksOf(context: *anyopaque, channel: u8, range: Range) Error!Peaks {
        const s: *const Samples = @ptrCast(@alignCast(context));
        return s.peaks(channel, range);
    }
};

test Samples {
    const gpa = std.testing.allocator;
    var random: std.Random.DefaultPrng = .init(5);
    const data = try gpa.alloc(f32, 2 * 5003);
    defer gpa.free(data);
    for (data) |*d| d.* = random.random().float(f32) * 2 - 1;
    var s: Samples = try .init(gpa, data, 2);
    defer s.deinit(gpa);
    try std.testing.expectEqual(3, s.levels.items.len);
    for (0..500) |i| {
        const a = random.random().uintLessThan(usize, 5003);
        const b = random.random().uintLessThan(usize, 5003);
        const r: Range = .{ .start = @min(a, b), .end = @max(a, b) + 1 };
        const channel: u8 = @intCast(i % 2);
        var wanted: Peaks = .none;
        for (r.start..r.end) |k| wanted = wanted.with(.{ .low = data[2 * k + channel], .high = data[2 * k + channel] });
        try std.testing.expectEqual(wanted, s.peaks(channel, r));
    }
    var empty: Samples = try .init(gpa, &.{}, 1);
    defer empty.deinit(gpa);
    try std.testing.expectEqual(0, empty.source(8000).count);
}
