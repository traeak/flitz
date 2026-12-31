// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Cards in columns, such as what is to be done, what somebody works on, and what is done. The user moves them to other columns and
//! places. It asks the program only for the cards that are in view.

const std = @import("std");
const app = @import("app.zig");
const line_break = @import("line_break.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const ScrollArea = @import("ScrollArea.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const BoardView = @This();

const Error = Widget.Error;

/// The color is that of the cards, and the button color is around them.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol };

/// The texts only have to be valid until the next one is asked for. There are no @ codes in the name and the note.
pub const Card = struct {
    /// On as many lines as the board has for it. The rest is left out, and is in the hint at the mouse.
    name: []const u8,
    /// One line below it, such as for whom it is.
    note: []const u8 = "",
    /// Of a stripe where the card begins.
    color: ?Color = null,
    tooltip: []const u8 = "",
};

/// A card, or a place for one. The first one is at the top.
pub const Id = struct { column: usize, index: usize };

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        columns: *const fn (*anyopaque) usize,
        /// It only has to be valid until the next one is asked for. There are no @ codes in it.
        columnName: *const fn (*anyopaque, usize) Error![]const u8,
        /// How many cards there are in a column.
        count: *const fn (*anyopaque, column: usize) usize,
        card: *const fn (*anyopaque, Id) Error!Card,
        /// Called when the mouse button goes up. "to" is where the card is afterwards, so its index is the one without the card at
        /// its old place. Null if the user may move none.
        move: ?*const fn (*anyopaque, Id, to: Id) Error!void = null,
        /// If a card may go to another column. Null if all may.
        allows: ?*const fn (*anyopaque, Id, column: usize) bool = null,
        /// For the delete key.
        remove: ?*const fn (*anyopaque, Id) Error!void = null,
    };
};

pub const Reason = enum {
    /// Another card is selected, or none.
    selected,
    /// The selected one is at another place now.
    moved,
    /// One was removed with the delete key.
    removed,
    /// A double click on a card, or the enter key if when.enter_key is set.
    activated,
};

const Hold = struct {
    id: Id,
    /// Where it would go now.
    to: Id,
    /// Where the mouse holds the card.
    grip: [2]i32,
    /// The top left of the card in the widget. The mouse is not known while drawing.
    at: [2]i32,
    /// It is not only a click.
    has_moved: bool = false,
};

const most_lines = 8;

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// For the name of a card, up to 8. Call itemsChanged() after a change of this and has_notes.
name_lines: u8 = 2,
/// Cards have a line for the note.
has_notes: bool = true,
/// Change it with select().
selected: ?Id = null,
/// Why it called back.
reason: Reason = .selected,
area: ScrollArea,
/// While the mouse button is down.
hold: ?Hold = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*BoardView {
    const b = try app.gpa.create(BoardView);
    b.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &b.group.widget;
    errdefer w.destroy();
    b.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try b.area.init(&b.group);
    b.area.mirrors = true;
    try parent.add(w);
    return b;
}

fn from(w: *Widget) *BoardView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    b.group.deinit();
    app.gpa.destroy(b);
}

/// The context has to live as long as the widget, or until there is another one.
pub fn setSource(b: *BoardView, source: ?Source) void {
    b.source = source;
    b.selected = null;
    b.itemsChanged();
}

/// Call this when the program has changed anything. What the user holds with the mouse is let go.
pub fn itemsChanged(b: *BoardView) void {
    b.endHold();
    if (b.selected) |id| {
        if (!b.exists(id)) b.selected = null;
    }
    b.group.widget.relayout();
    b.group.widget.redraw();
}

fn exists(b: *const BoardView, id: Id) bool {
    const s = b.source orelse return false;
    return id.column < s.vtable.columns(s.context) and id.index < s.vtable.count(s.context, id.column);
}

/// Does not call back.
pub fn select(b: *BoardView, to: ?Id) void {
    if (std.meta.eql(to, b.selected)) return;
    b.selected = to;
    b.group.widget.redraw();
}

/// Scrolls until this card is seen.
pub fn reveal(b: *BoardView, id: Id) Error!void {
    const w = &b.group.widget;
    if (w.layout_damage.any()) try w.layout();
    const gap = gapOf(w);
    const r = try b.inContent(id);
    b.area.reveal(.init(r.x - gap, r.y - gap, r.w + 2 * gap, r.h + 2 * gap));
}

/// This may call back, so do nothing after it.
fn tell(b: *BoardView, reason: Reason) void {
    b.reason = reason;
    if (reason == .selected) b.group.widget.tellChange() else b.group.widget.doCallback();
}

// Places

fn lineHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @intFromFloat(@ceil(m.ascent + m.descent));
}

fn headerHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.label_font).bold(), w.style.get(.label_size));
    return @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))) + 2 * padOf(w);
}

/// Between columns and between cards.
fn gapOf(w: *const Widget) i32 {
    return w.scaled(6);
}

/// Between the edge of a card and its text.
fn padOf(w: *const Widget) i32 {
    return w.scaled(5);
}

fn stripeOf(w: *const Widget) i32 {
    return w.scaled(4);
}

fn cardHeight(b: *const BoardView) Error!i32 {
    const w = &b.group.widget;
    const lines = std.math.clamp(b.name_lines, 1, most_lines) + @as(i32, @intFromBool(b.has_notes));
    return lines * try lineHeight(w) + 2 * padOf(w);
}

/// Of a column. The board scrolls if there is no room for that.
fn leastWidth(w: *const Widget) Error!i32 {
    return 9 * try lineHeight(w);
}

/// Three columns with room for some cards.
fn measure(w: *const Widget) Error!Widget.Size {
    const b: *const BoardView = from(@constCast(w));
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const gap = gapOf(w);
    return .{
        .w = 3 * (try leastWidth(w) + gap) - gap + 1000 - inside.w,
        .h = try headerHeight(w) + 4 * (try b.cardHeight() + gap) + gap + 1000 - inside.h,
    };
}

fn layout(w: *Widget) Error!void {
    const b = from(w);
    try Widget.layoutDefault(w);
    const gap = gapOf(w);
    const pitch = try b.cardHeight() + gap;
    b.area.setLine(@divTrunc(pitch, 3));
    var most: usize = 0;
    var columns: usize = 0;
    if (b.source) |s| {
        columns = s.vtable.columns(s.context);
        for (0..columns) |i| {
            // The one that is moved needs room where it goes.
            const more = if (b.hold) |h| h.to.column == i and h.id.column != i else false;
            most = @max(most, s.vtable.count(s.context, i) + @intFromBool(more));
        }
    }
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const top = try headerHeight(w);
    // Pixels are counted with 31 bits, and there has to be some room for sums.
    b.area.arrange(Widget.placedIn(.init(all.x, all.y + top, all.w, @max(0, all.h - top)), all), .{
        .w = @intCast(@min(1 << 29, columns * @as(usize, @intCast(try leastWidth(w) + gap)) -| @as(usize, @intCast(gap)))),
        .h = @intCast(@min(1 << 29, most * @as(usize, @intCast(pitch)) + @as(usize, @intCast(gap)))),
    });
    try b.group.layoutChildren();
}

/// The first pixel of a column, so that all of them fill the size.
fn edgeOf(i: usize, count: usize, size: i32) i32 {
    return @intCast(@divTrunc(@as(i128, size) * @as(i128, i), @as(i128, count)));
}

/// Without the gap after it. From the start of the content, and as high as that.
fn columnRect(b: *const BoardView, column: usize) Rectangle {
    const s = b.source.?;
    const n = s.vtable.columns(s.context);
    const gap = gapOf(&b.group.widget);
    const size = b.area.content;
    const x = edgeOf(column, n, size.w + gap);
    const wide = @max(0, edgeOf(column + 1, n, size.w + gap) - gap - x);
    return .init(if (b.area.from_right) size.w - x - wide else x, 0, wide, size.h);
}

/// Of a card, or of a place for one.
fn inContent(b: *const BoardView, id: Id) Error!Rectangle {
    const gap = gapOf(&b.group.widget);
    const h = try b.cardHeight();
    const r = b.columnRect(id.column);
    return .init(r.x + gap, gap + @as(i32, @intCast(@min(1 << 29, id.index * @as(usize, @intCast(h + gap))))), @max(0, r.w - 2 * gap), h);
}

fn onScreen(b: *const BoardView, r: Rectangle) Rectangle {
    const a = &b.area;
    return r.moved(a.view.x - a.x, a.view.y - a.y);
}

/// Where a card is in the widget, if it is not held with the mouse.
pub fn placeOf(b: *const BoardView, id: Id) Error!Rectangle {
    return b.onScreen(try b.inContent(id));
}

/// The gap after a column belongs to it. Null if there are none.
fn columnAt(b: *const BoardView, x: i32) ?usize {
    const s = b.source orelse return null;
    const n = s.vtable.columns(s.context);
    if (n == 0) return null;
    const a = &b.area;
    const across = std.math.clamp(x - a.view.x + a.x, 0, @max(0, a.content.w - 1));
    const at = if (a.from_right) a.content.w - 1 - across else across;
    const size = a.content.w + gapOf(&b.group.widget);
    var i: usize = @intCast(@divTrunc(@as(i128, at) * @as(i128, n), @as(i128, size)));
    // The edges are rounded down.
    while (i + 1 < n and edgeOf(i + 1, n, size) <= at) i += 1;
    return i;
}

pub fn cardAt(b: *const BoardView, x: i32, y: i32) Error!?Id {
    const a = &b.area;
    if (!a.view.contains(x, y)) return null;
    const column = b.columnAt(x) orelse return null;
    const pitch = try b.cardHeight() + gapOf(&b.group.widget);
    const id: Id = .{ .column = column, .index = @intCast(@divTrunc(y - a.view.y + a.y, pitch)) };
    return if (b.exists(id) and (try b.placeOf(id)).contains(x, y)) id else null;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(b: *BoardView, e: Event) Error!bool {
    const w = &b.group.widget;
    const a = &b.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .focus_change => return true,
        .enter, .move => {
            if (a.send(e)) return true;
            try b.showTooltip();
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => {
            const used = a.send(e) or a.turn(app.current.dx, app.current.dy);
            if (b.hold != null) try b.follow();
            return used;
        },
        .push => {
            if (w.isPushed()) return true;
            if (a.send(e)) return true;
            if (app.current.button != .left) return false;
            try b.pushed();
            return true;
        },
        .drag => {
            const h = if (b.hold) |*h| h else return true;
            if (app.current.is_click and !h.has_moved) return true;
            h.has_moved = true;
            try b.follow();
            return true;
        },
        // Goes on at the edge.
        .timeout => {
            if (b.hold == null or !w.isPushed()) return true;
            const by = b.pastEdge();
            a.scrollBy(@floatFromInt(by[0]), @floatFromInt(by[1]));
            try b.follow();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            const h = b.hold;
            b.endHold();
            if (h != null and h.?.has_moved) {
                if (!std.meta.eql(h.?.id, h.?.to)) try b.move(h.?.id, h.?.to);
            } else if (b.selected != null and app.current.is_click and app.current.clicks == 1) b.tell(.activated);
            return true;
        },
        .cancel => {
            if (b.hold == null) return false;
            b.endHold();
            return true;
        },
        .hide => {
            b.endHold();
            return Group.handleWidget(w, e);
        },
        .key => return b.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

fn endHold(b: *BoardView) void {
    if (b.hold == null) return;
    b.hold = null;
    const w = &b.group.widget;
    w.removeTimeout();
    // There may have been room for one more card.
    w.relayout();
    w.redraw();
}

/// This may call back, so do nothing after it.
fn pushed(b: *BoardView) Error!void {
    const w = &b.group.widget;
    if (w.layout_damage.any()) try w.layout();
    const x = app.current.x;
    const y = app.current.y;
    const to = try b.cardAt(x, y);
    if (to) |id| if (b.source.?.vtable.move != null) {
        const r = try b.placeOf(id);
        b.hold = .{ .id = id, .to = id, .grip = .{ x - r.x, y - r.y }, .at = .{ r.x, r.y } };
    };
    if (std.meta.eql(to, b.selected)) return;
    // Two clicks on different ones are no double click.
    app.current.clicks = 0;
    b.select(to);
    b.tell(.selected);
}

/// How far to scroll while a card is held near an edge of the view, or outside of it.
fn pastEdge(b: *const BoardView) [2]i32 {
    const r = b.area.view;
    const near = b.group.widget.scaled(12);
    var by: [2]i32 = undefined;
    for (&by, [_]i32{ app.current.x - r.x, app.current.y - r.y }, [_]i32{ r.w, r.h }) |*to, at, size| {
        const edge = @min(near, @divTrunc(size, 4));
        // Faster if it is farther away.
        to.* = std.math.clamp(at - std.math.clamp(at, edge, @max(edge, size - 1 - edge)), -40, 40);
    }
    return by;
}

/// The mouse is elsewhere, or the content has been scrolled below it.
fn follow(b: *BoardView) Error!void {
    const w = &b.group.widget;
    const a = &b.area;
    if (w.layout_damage.any()) try w.layout();
    const h = if (b.hold) |*h| h else return;
    if (!h.has_moved) return;
    if (!std.meta.eql(b.pastEdge(), [2]i32{ 0, 0 }) and !w.hasTimeout()) try w.addTimeout(0.05);
    h.at = .{ app.current.x - h.grip[0], app.current.y - h.grip[1] };
    w.redraw();
    const s = b.source orelse return;
    const old = h.to;
    h.to = h.id;
    const column = b.columnAt(app.current.x) orelse return;
    // Back to its old place if it may not go there.
    if (b.allowed(s, h.id, column)) {
        const high = try b.cardHeight();
        const middle = h.at[1] + @divTrunc(high, 2) - a.view.y + a.y;
        h.to = .{ .column = column, .index = @min(
            @as(usize, @intCast(@divTrunc(@max(0, middle), high + gapOf(w)))),
            b.lastPlace(s, h.id, column),
        ) };
    }
    if (h.to.column != old.column) w.relayout();
}

fn allowed(_: *const BoardView, s: Source, id: Id, column: usize) bool {
    if (id.column == column) return true;
    return if (s.vtable.allows) |allows| allows(s.context, id, column) else true;
}

/// The highest index that the card can have in a column.
fn lastPlace(_: *const BoardView, s: Source, id: Id, column: usize) usize {
    return s.vtable.count(s.context, column) - @intFromBool(id.column == column);
}

/// This may call back, so do nothing after it.
fn move(b: *BoardView, id: Id, to: Id) Error!void {
    const s = b.source.?;
    try s.vtable.move.?(s.context, id, to);
    b.selected = to;
    b.itemsChanged();
    try b.reveal(to);
    b.tell(.moved);
}

/// This may call back, so do nothing after it.
fn handleKey(b: *BoardView) Error!bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta or m.shift) return false;
    const s = b.source orelse return false;
    if (b.hold != null) return true;
    const here = if (b.selected) |id| if (b.exists(id)) id else null else null;
    switch (app.readingKey()) {
        .left, .right, .up, .down, .home, .end => |key| {
            const n = s.vtable.columns(s.context);
            const id = here orelse {
                if (m.ctrl) return true;
                for (0..n) |i| if (0 < s.vtable.count(s.context, i)) return b.choose(.{ .column = i, .index = 0 });
                return true;
            };
            var to = id;
            switch (key) {
                .up => to.index -|= 1,
                .down => to.index = @min(id.index + 1, b.lastPlace(s, id, id.column)),
                .home => to.index = 0,
                .end => to.index = b.lastPlace(s, id, id.column),
                // The next column with a card, or the next one that it may go to.
                else => while (if (key == .left) 0 < to.column else to.column + 1 < n) {
                    to.column = if (key == .left) to.column - 1 else to.column + 1;
                    const count = s.vtable.count(s.context, to.column);
                    if (if (m.ctrl) !b.allowed(s, id, to.column) else count == 0) continue;
                    to.index = @min(id.index, if (m.ctrl) count else count - 1);
                    break;
                } else return true,
            }
            if (std.meta.eql(id, to)) return true;
            if (!m.ctrl) return b.choose(to);
            if (s.vtable.move != null) try b.move(id, to);
            return true;
        },
        .enter, .keypad_enter => {
            if (here == null or m.ctrl or !b.group.widget.when.enter_key) return false;
            b.tell(.activated);
            return true;
        },
        .delete, .backspace => {
            if (m.ctrl) return false;
            try (s.vtable.remove orelse return false)(s.context, here orelse return false);
            b.selected = null;
            b.itemsChanged();
            b.tell(.removed);
            return true;
        },
        else => return false,
    }
}

/// This may call back, so do nothing after it.
fn choose(b: *BoardView, id: Id) Error!bool {
    b.select(id);
    try b.reveal(id);
    b.tell(.selected);
    return true;
}

fn showTooltip(b: *BoardView) Error!void {
    const w = &b.group.widget;
    const id = try b.cardAt(app.current.x, app.current.y) orelse return Tooltip.enter(w, .{}, "");
    const s = b.source.?;
    const card = try s.vtable.card(s.context, id);
    const r = try b.placeOf(id);
    const seen = r.intersect(b.area.view);
    if (0 < card.tooltip.len) return Tooltip.enter(w, seen, card.tooltip);
    // What is left out of it.
    var lines: Lines = .{ .w = w, .text = card.name, .width = b.textRoom(r).w };
    for (1..std.math.clamp(b.name_lines, 1, most_lines)) |_| _ = try lines.next();
    if (!lines.is_cut and try lines.widthOf(lines.text) <= lines.width) return Tooltip.enter(w, .{}, "");
    const name = try Tooltip.quoted(app.gpa, card.name);
    defer app.gpa.free(name);
    Tooltip.enter(w, seen, name);
}

/// Divides a name at its spaces.
const Lines = struct {
    w: *const Widget,
    /// What is not on a line yet.
    text: []const u8,
    width: i32,
    /// There was a word that is wider than the line.
    is_cut: bool = false,

    fn widthOf(l: *const Lines, text: []const u8) Error!i32 {
        return @intFromFloat(@ceil(try app.fonts.width(l.w.style.get(.text_font), l.w.style.get(.text_size), text)));
    }

    /// Without the space at its end. At least one word, also if that is too wide.
    fn next(l: *Lines) Error![]const u8 {
        var fits: usize = 0;
        for (1..l.text.len + 1) |i| {
            if (i < l.text.len and l.text[i] != ' ' and !line_break.allowed(l.text, i)) continue;
            if (l.width < try l.widthOf(l.text[0..i])) {
                if (fits == 0) {
                    fits = i;
                    l.is_cut = true;
                }
                break;
            }
            fits = i;
        }
        const line = l.text[0..fits];
        l.text = std.mem.trimStart(u8, l.text[fits..], " ");
        return line;
    }
};

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const b = from(w);
    const own = w.damage.own();
    if (own) {
        try w.drawBox(c);
        c.setStyle(w.style, w.flags);
        try b.drawAll(c);
    }
    try b.area.draw(c, own);
}

fn drawAll(b: *BoardView, c: *Canvas) Error!void {
    const s = b.source orelse return;
    const w = &b.group.widget;
    const a = &b.area;
    const n = s.vtable.columns(s.context);
    if (n == 0) return;
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.label_color).lerp(back, fades);
    const panel = back.lerp(w.style.get(.label_color), 0.08);
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const top = a.view.y - all.y;
    const pad = padOf(w);
    try c.pushClip(.init(a.view.x, all.y, a.view.w, top + a.view.h));
    defer c.popClip();

    const pitch = try b.cardHeight() + gapOf(w);
    const ends = [2]usize{ b.columnAt(a.view.x).?, b.columnAt(a.view.right() - 1).? };
    for (@min(ends[0], ends[1])..@max(ends[0], ends[1]) + 1) |column| {
        const r = b.onScreen(b.columnRect(column));
        c.color = panel;
        c.fillRect(.init(r.x, all.y, r.w, top + a.view.h));
        const count = s.vtable.count(s.context, column);
        try b.drawHeader(c, .init(r.x + pad, all.y + pad, r.w - 2 * pad, top - 2 * pad), try s.vtable.columnName(s.context, column), count, ink, panel);

        try c.pushClip(a.view);
        defer c.popClip();
        const held = if (b.hold) |h| if (h.has_moved) h else null else null;
        const first: usize = @intCast(@divTrunc(a.y, pitch));
        const last: usize = @intCast(@divTrunc(a.y + a.view.h - 1, pitch));
        for (first..last + 1) |place| {
            var i = place;
            const at = try b.placeOf(.{ .column = column, .index = place });
            if (held) |h| {
                if (h.to.column == column) {
                    if (i == h.to.index) {
                        // Where it goes.
                        c.color = panel.lerp(w.style.get(.selection_color), 0.25);
                        c.fillRect(at);
                        continue;
                    }
                    if (h.to.index < i) i -= 1;
                }
                if (h.id.column == column and h.id.index <= i) i += 1;
            }
            if (count <= i) break;
            const id: Id = .{ .column = column, .index = i };
            try b.drawCard(c, at, try s.vtable.card(s.context, id), std.meta.eql(b.selected, @as(?Id, id)), fades);
        }
    }
    const h = b.hold orelse return;
    if (!h.has_moved) return;
    const r = try b.placeOf(h.id);
    const at: Rectangle = .init(h.at[0], h.at[1], r.w, r.h);
    c.color = panel.lerp(.black, 0.3);
    c.fillRect(at.moved(w.scaled(3), w.scaled(3)));
    try b.drawCard(c, at, try s.vtable.card(s.context, h.id), true, fades);
}

fn drawHeader(b: *const BoardView, c: *Canvas, r: Rectangle, name: []const u8, count: usize, ink: Color, back: Color) Error!void {
    const w = &b.group.widget;
    var buffer: [24]u8 = undefined;
    const number = std.fmt.bufPrint(&buffer, "{d}", .{count}) catch unreachable;
    c.size = w.style.get(.label_size);
    c.font = w.style.get(.label_font);
    const wide: i32 = @intFromFloat(@ceil(try c.textWidth(number)));
    c.color = ink.lerp(back, 0.4);
    try label_text.drawText(c, number, Widget.placedIn(.init(r.right() - wide, r.y, wide, r.h), r), .{});
    c.font = c.font.bold();
    c.color = ink;
    const room = r.w - wide - padOf(w);
    if (room <= 0) return;
    try label_text.drawCut(c, name, Widget.placedIn(.init(r.x, r.y, room, r.h), r), Widget.onScreen(.{ .align_left = true }));
}

/// Where the text of a card is.
fn textRoom(b: *const BoardView, card: Rectangle) Rectangle {
    const w = &b.group.widget;
    const pad = padOf(w);
    const stripe = stripeOf(w);
    return Widget.placedIn(.init(card.x + stripe + pad, card.y + pad, @max(0, card.w - stripe - 2 * pad), card.h - 2 * pad), card);
}

fn drawCard(b: *const BoardView, c: *Canvas, r: Rectangle, card: Card, is_selected: bool, fades: f32) Error!void {
    if (r.w <= 0) return;
    const w = &b.group.widget;
    const around = w.style.get(.button_color);
    const back = w.style.get(.color).lerp(around, fades);
    const ink = w.style.get(.text_color).lerp(back, fades);
    c.color = back;
    c.fillRect(r);
    if (card.color) |color| {
        c.color = color.lerp(back, fades);
        c.fillRect(Widget.placedIn(.init(r.x, r.y, stripeOf(w), r.h), r));
    }
    c.color = if (is_selected) w.style.get(.selection_color).lerp(back, if (w.isFocused()) fades else 0.4) else around.lerp(.black, 0.25);
    for (0..if (is_selected) @intCast(w.scaled(2)) else 1) |k| c.strokeRect(r.inset(@intCast(k)));

    const room = b.textRoom(r);
    if (room.w <= 0) return;
    try c.pushClip(r);
    defer c.popClip();
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    c.color = ink;
    const line = try lineHeight(w);
    const count = std.math.clamp(b.name_lines, 1, most_lines);
    var lines: Lines = .{ .w = w, .text = card.name, .width = room.w };
    for (0..count) |i| {
        // The last one has all of the rest, so that the dots at its end show if there is more.
        const text = if (i + 1 < count) try lines.next() else lines.text;
        const y = room.y + @as(i32, @intCast(i)) * line;
        try label_text.drawCut(c, text, .init(room.x, y, room.w, line), Widget.onScreen(.{ .align_left = true }));
    }
    if (!b.has_notes) return;
    c.color = ink.lerp(back, 0.4);
    try label_text.drawCut(c, card.note, .init(room.x, room.bottom() - line, room.w, line), Widget.onScreen(.{ .align_left = true }));
}
