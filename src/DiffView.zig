// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Two texts beside each other, such as a file before and after a change, with colors for the lines that differ. Lines that belong
//! together are at the same height, and both sides scroll together. The user can go from one difference to the next, and select
//! and copy lines, but not change them.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Clipboard = @import("event.zig").Clipboard;
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const bidi = @import("bidi.zig");
const diff = @import("diff.zig");
const plain_text = @import("plain_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const DiffView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .text_font = .courier };
/// Behind the parts of lines that are only in the old text, or only in the new one. The rest of such a line is lighter.
pub var old_color: Color = .rgb(0xff, 0xae, 0xa8);
pub var new_color: Color = .rgb(0x9a, 0xe0, 0x9a);

pub const Side = enum { old, new };

/// What is beside each other.
pub const Row = struct {
    kind: enum {
        same,
        /// One line was replaced with the other.
        changed,
        removed,
        added,
        /// Stands for `n` equal lines.
        folded,
    },
    /// The numbers of the lines, from 0. If there is none on a side it is the one that would come next.
    old: usize,
    new: usize,
    n: usize = 1,

    fn has(r: Row, side: Side) bool {
        return switch (r.kind) {
            .same, .changed => true,
            .removed => side == .old,
            .added => side == .new,
            .folded => false,
        };
    }
};

const Text = struct {
    bytes: []const u8 = "",
    lines: []const []const u8 = &.{},

    fn init(from_: []const u8) Error!Text {
        const bytes = try app.gpa.dupe(u8, from_);
        errdefer app.gpa.free(bytes);
        return .{ .bytes = bytes, .lines = try diff.split(app.gpa, bytes) };
    }
    fn deinit(t: Text) void {
        app.gpa.free(t.bytes);
        app.gpa.free(t.lines);
    }
};

const Selection = struct {
    cursor: ?usize = null,
    /// The other end.
    mark: usize = 0,
    side: Side = .new,
};

group: Group,
/// So many characters on each side, and so many lines, it should have room for. See Widget.measure.
wanted_columns: u16 = 40,
wanted_rows: u16 = 12,
/// Change it with setContext().
context: ?usize = null,
/// Change them with setTexts().
texts: std.EnumArray(Side, Text) = .initFill(.{}),
/// The parts that differ.
parts: []const diff.Part = &.{},
rows: std.ArrayList(Row) = .empty,
/// The first row of each part.
starts: std.ArrayList(usize) = .empty,
/// The first old lines of what the user has unfolded.
opened: std.ArrayList(usize) = .empty,
selection: Selection = .{},
/// While the mouse selects: what was selected before.
before: ?Selection = null,
area: ScrollArea,
/// The height of a line.
line: i32 = 1,
/// Of the lines that were seen until now.
widest: i32 = 0,
/// Scroll to these rows in the next layout.
wanted: ?[2]usize = null,
/// The texts of a row as they are drawn.
buffers: [2]std.ArrayList(u8) = @splat(.empty),

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back when the user goes to another place.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*DiffView {
    const v = try app.gpa.create(DiffView);
    v.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try v.area.init(&v.group);
    v.area.mirrors = true;
    try parent.add(w);
    return v;
}

fn from(w: *Widget) *DiffView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    for (v.texts.values) |t| t.deinit();
    app.gpa.free(v.parts);
    v.rows.deinit(app.gpa);
    v.starts.deinit(app.gpa);
    v.opened.deinit(app.gpa);
    for (&v.buffers) |*b| b.deinit(app.gpa);
    v.group.deinit();
    app.gpa.destroy(v);
}

// Texts

/// Copies and compares them. Then it shows the start, and nothing is selected.
pub fn setTexts(v: *DiffView, old: []const u8, new: []const u8) Error!void {
    const first: Text = try .init(old);
    errdefer first.deinit();
    const second: Text = try .init(new);
    errdefer second.deinit();
    const parts = try diff.compare(app.gpa, first.lines, second.lines);
    for (v.texts.values) |t| t.deinit();
    app.gpa.free(v.parts);
    v.texts = .init(.{ .old = first, .new = second });
    v.parts = parts;
    v.opened.clearRetainingCapacity();
    v.widest = 0;
    v.area.scrollToStart();
    try v.setRows();
}

/// Only so many equal lines are shown around each difference, and a click on the row for the others shows these, too. Null
/// shows all lines.
pub fn setContext(v: *DiffView, lines: ?usize) Error!void {
    v.context = lines;
    v.opened.clearRetainingCapacity();
    try v.setRows();
}

fn setRows(v: *DiffView) Error!void {
    v.selection.cursor = null;
    v.before = null;
    v.wanted = null;
    v.rows.clearRetainingCapacity();
    v.starts.clearRetainingCapacity();
    v.group.widget.relayout();
    var old: usize = 0;
    var new: usize = 0;
    for (v.parts, 0..) |p, i| {
        try v.addSame(old, new, p.old - old, 0 < i, true);
        try v.starts.append(app.gpa, v.rows.items.len);
        const gone = p.old_end - p.old;
        const come = p.new_end - p.new;
        for (0..@max(gone, come)) |n| try v.rows.append(app.gpa, .{
            .kind = if (gone <= n) .added else if (come <= n) .removed else .changed,
            .old = @min(p.old + n, p.old_end),
            .new = @min(p.new + n, p.new_end),
        });
        old = p.old_end;
        new = p.new_end;
    }
    try v.addSame(old, new, v.texts.get(.old).lines.len - old, 0 < v.parts.len, false);
}

fn addSame(v: *DiffView, old: usize, new: usize, n: usize, is_after: bool, is_before: bool) Error!void {
    var first = n;
    var last: usize = 0;
    if (v.context) |lines| if (std.mem.indexOfScalar(usize, v.opened.items, old) == null) {
        const above = if (is_after) lines else 0;
        const below = if (is_before) lines else 0;
        // A row for a single line would be no smaller.
        if (above +| below +| 1 < n) {
            first = above;
            last = below;
        }
    };
    for (0..first) |i| try v.rows.append(app.gpa, .{ .kind = .same, .old = old + i, .new = new + i });
    if (first == n) return;
    try v.rows.append(app.gpa, .{ .kind = .folded, .old = old + first, .new = new + first, .n = n - first - last });
    for (n - last..n) |i| try v.rows.append(app.gpa, .{ .kind = .same, .old = old + i, .new = new + i });
}

/// Shows what this row stands for.
fn unfold(v: *DiffView, i: usize) Error!void {
    const row = v.rows.items[i];
    // The first of all the equal ones there.
    var old: usize = 0;
    for (v.parts) |p| if (p.old_end <= row.old) {
        old = p.old_end;
    };
    try v.opened.append(app.gpa, old);
    const y = v.area.y;
    try v.setRows();
    v.selection.cursor = i;
    v.selection.mark = i;
    v.area.y = y;
}

// Differences

/// The one where the user is. Null if that is between them, or nowhere.
pub fn current(v: *const DiffView) ?usize {
    const at = v.firstSelected() orelse return null;
    for (v.starts.items, v.parts, 0..) |start, p, i| {
        if (start <= at and at < start + @max(p.old_end - p.old, p.new_end - p.new)) return i;
    }
    return null;
}

/// Selects the lines of this difference and shows them. Does not call back.
pub fn goTo(v: *DiffView, i: usize) void {
    const p = v.parts[i];
    const start = v.starts.items[i];
    const end = start + @max(p.old_end - p.old, p.new_end - p.new);
    v.selection = .{ .cursor = start, .mark = end - 1, .side = if (p.new == p.new_end) .old else .new };
    v.wanted = .{ start, end };
    v.group.widget.redraw();
    v.group.widget.relayout();
}

/// Goes to the next one after the place where the user is, or to the first. False if there is none. Does not call back.
pub fn next(v: *DiffView) bool {
    const at = v.firstSelected();
    for (v.starts.items, 0..) |start, i| if (at == null or at.? < start) {
        v.goTo(i);
        return true;
    };
    return false;
}

/// The same backward, to begin with to the last one.
pub fn previous(v: *DiffView) bool {
    const at = v.firstSelected() orelse v.rows.items.len;
    var i = v.starts.items.len;
    while (0 < i) {
        i -= 1;
        if (v.starts.items[i] < at) {
            v.goTo(i);
            return true;
        }
    }
    return false;
}

fn firstSelected(v: *const DiffView) ?usize {
    return if (v.selection.cursor) |at| @min(at, v.selection.mark) else null;
}

fn isSelected(v: *const DiffView, i: usize) bool {
    const at = v.selection.cursor orelse return false;
    return @min(at, v.selection.mark) <= i and i <= @max(at, v.selection.mark);
}

/// The selected lines of the side where the user is, also those that are folded.
pub fn copy(v: *const DiffView, to: Clipboard) app.Error!void {
    const at = v.selection.cursor orelse return;
    const side = v.selection.side;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(app.gpa);
    for (v.rows.items[@min(at, v.selection.mark) .. @max(at, v.selection.mark) + 1]) |row| {
        if (!row.has(side) and row.kind != .folded) continue;
        const first = if (side == .old) row.old else row.new;
        for (v.texts.get(side).lines[first..][0..row.n]) |text| {
            try out.appendSlice(app.gpa, text);
            try out.append(app.gpa, '\n');
        }
    }
    if (0 < out.items.len) try app.copy(out.items, to);
}

// Places

fn lineHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @max(1, @as(i32, @intFromFloat(@ceil(m.ascent) + @ceil(m.descent) + @round(w.style.get(.leading)))));
}

/// In a side: where its number ends, where the sign is and where the text begins.
const Sizes = struct { number: i32, sign: i32, text: i32, pad: i32, between: i32 };

fn sizesNow(v: *const DiffView) Error!Sizes {
    const w = &v.group.widget;
    const each = try app.fonts.advance(w.style.get(.text_font), w.style.get(.text_size), '0');
    const most = @max(v.texts.get(.old).lines.len, v.texts.get(.new).lines.len, 1);
    const digits: f32 = @floatFromInt(@max(3, std.math.log10_int(most) + 1));
    const pad = w.scaled(3);
    const number = pad + @as(i32, @intFromFloat(@ceil(digits * each)));
    const sign = number + pad;
    return .{ .number = number, .sign = sign, .text = sign + @as(i32, @intFromFloat(@ceil(each))) + pad, .pad = pad, .between = w.scaled(2) };
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const each = try app.fonts.advance(w.style.get(.text_font), w.style.get(.text_size), '0');
    const s = try v.sizesNow();
    const box = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const side = s.text + s.pad + @as(i32, @intFromFloat(@ceil(each * @as(f32, @floatFromInt(@max(1, v.wanted_columns))))));
    return .{
        .w = 2 * side + s.between + Scrollbar.thickness + 1000 - box.w,
        .h = try lineHeight(w) * @max(1, v.wanted_rows) + 1000 - box.h,
    };
}

/// How wide each side is.
fn sideWidth(s: Sizes, width: i32) i32 {
    return @max(0, @divTrunc(width - s.between, 2));
}

/// So much of the widest line has no room.
fn hidden(v: *const DiffView, s: Sizes, width: i32) i32 {
    return @max(0, v.widest + s.text + s.pad - sideWidth(s, width));
}

/// The first row that is seen, and the one after the last. Both may be seen in part.
pub fn inView(v: *const DiffView) [2]usize {
    const a = &v.area;
    const all = v.rows.items.len;
    if (a.view.isEmpty()) return .{ 0, 0 };
    return .{
        @min(@as(usize, @intCast(@divTrunc(a.y, v.line))), all),
        @min(@as(usize, @intCast(@divTrunc(a.y + a.view.h + v.line - 1, v.line))), all),
    };
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    const h = try lineHeight(w);
    if (h != v.line) {
        // The same line stays at the top.
        a.y = @intCast(@divTrunc(@as(i64, a.y) * h, v.line));
        v.line = h;
        v.widest = 0;
        a.setLine(h);
    }
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const s = try v.sizesNow();
    // Pixels are counted with 31 bits, and there has to be some room for sums.
    const total: i32 = @intCast(@min(1 << 30, v.rows.items.len * @as(usize, @intCast(h))));
    // Only the texts move to the side, so what is hidden comes on top of the width of the view.
    var width = all.w - if (a.vertical_bar.slider.widget.visible()) Scrollbar.thickness else 0;
    for (0..4) |_| {
        const over = v.hidden(s, width);
        a.arrange(all, .{ .w = if (over == 0) 0 else width + over, .h = total });
        if (v.wanted) |rows| {
            const top = @as(i32, @intCast(rows[0])) * h;
            const bottom = @as(i32, @intCast(rows[1])) * h;
            // With some lines around it if it is out of sight, and from its start if it is too long.
            const near = @min(2 * h, @divTrunc(a.view.h, 3));
            if (top < a.y or a.y + a.view.h < bottom) a.y = @min(@max(a.y, bottom + near - a.view.h), top - near);
            a.y = std.math.clamp(a.y, 0, a.content.h - a.view.h);
        }
        const is_wider = try v.measureSeen();
        if (!is_wider and a.view.w == width) break;
        width = a.view.w;
    }
    if (!a.view.isEmpty()) v.wanted = null;
    // For the scrollbars.
    a.arrange(all, a.content);
    try v.group.layoutChildren();
}

/// True if one of the lines in view is wider than all before.
fn measureSeen(v: *DiffView) Error!bool {
    const w = &v.group.widget;
    const old = v.widest;
    const start, const end = v.inView();
    for (v.rows.items[start..end]) |row| for ([_]Side{ .old, .new }) |side| {
        const text = try v.shownText(row, side) orelse continue;
        const wide = try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), text);
        v.widest = @max(v.widest, @as(i32, @intFromFloat(@ceil(wide))));
    };
    return old < v.widest;
}

/// Null if there is no line. Valid until the next one on this side.
fn shownText(v: *DiffView, row: Row, side: Side) Error!?[]const u8 {
    if (!row.has(side)) return null;
    const text = v.texts.get(side).lines[if (side == .old) row.old else row.new];
    return try plain_text.shown(app.gpa, &v.buffers[@backingInt(side)], text);
}

/// The one there, or the nearest one that is in view.
fn rowAtMouse(v: *const DiffView) usize {
    const a = &v.area;
    const y = std.math.clamp(app.current.y - a.view.y, 0, @max(0, a.view.h - 1)) + a.y;
    return @min(@as(usize, @intCast(@divTrunc(y, v.line))), v.rows.items.len -| 1);
}

fn sideAtMouse(v: *const DiffView) Side {
    const r = v.area.view;
    return if ((app.current.x < r.x + @divTrunc(r.w, 2)) == app.right_to_left) .new else .old;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(v: *DiffView, e: Event) app.Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .focus_change => return true,
        .enter, .move => return a.send(e) or Widget.handleDefault(w, e),
        .mouse_wheel => return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (!Widget.eventInside(a.view)) return a.send(e);
            if (app.current.button != .left) return false;
            if (v.rows.items.len == 0) return true;
            v.before = v.selection;
            const extends = app.current.modifiers.shift and v.selection.cursor != null;
            if (v.moveTo(v.rowAtMouse(), extends, if (extends) v.selection.side else v.sideAtMouse())) w.tellChange();
            return true;
        },
        .drag => {
            if (v.before == null or app.current.is_click) return true;
            if (a.edgeAtMouse() != 0 and !w.hasTimeout()) try w.addTimeout(0.05);
            if (v.moveTo(v.rowAtMouse(), true, v.selection.side)) w.tellChange();
            return true;
        },
        // Goes on at the top or bottom.
        .timeout => {
            if (v.before == null or !w.isPushed()) return true;
            a.scrollBy(0, @floatFromInt(a.edgeAtMouse() * v.line));
            return v.handleEvent(.drag);
        },
        .release => {
            if (w.isPushed()) return true;
            if (v.before == null) return true;
            v.stopSelecting();
            const at = v.selection.cursor orelse return true;
            if (at != v.selection.mark) {
                try v.copy(.primary);
            } else if (app.current.is_click and !app.current.modifiers.shift and v.rows.items[at].kind == .folded) {
                try v.unfold(at);
            }
            return true;
        },
        .cancel => {
            const old = v.before orelse return false;
            v.stopSelecting();
            v.selection = old;
            w.redraw();
            w.tellChange();
            return true;
        },
        .hide => {
            v.stopSelecting();
            return Group.handleWidget(w, e);
        },
        .key => return v.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

fn stopSelecting(v: *DiffView) void {
    v.before = null;
    v.group.widget.removeTimeout();
}

/// True if something else is selected now.
fn moveTo(v: *DiffView, to: usize, extends: bool, side: Side) bool {
    const old = v.selection;
    v.selection = .{ .cursor = to, .mark = if (extends and old.cursor != null) old.mark else to, .side = side };
    if (std.meta.eql(old, v.selection)) return false;
    v.group.widget.redraw();
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(v: *DiffView) app.Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    const all = v.rows.items.len;
    const side = v.selection.side;
    const key = app.current.key;
    if (!m.shift and (m.ctrl and (key == .down or key == .up) or !m.ctrl and (key.character() == 'n' or key.character() == 'p'))) {
        const found = if (key == .down or key.character() == 'n') v.next() else v.previous();
        if (found) w.tellChange();
        return true;
    }
    if (m.ctrl) if (app.current.letter()) |c| switch (std.ascii.toLower(c)) {
        'a' => {
            if (all == 0) return true;
            const old = v.selection;
            v.selection = .{ .cursor = 0, .mark = all - 1, .side = side };
            w.redraw();
            if (!std.meta.eql(old, v.selection)) w.tellChange();
            return true;
        },
        'c' => {
            try v.copy(.clipboard);
            return true;
        },
        else => return false,
    };
    switch (key) {
        .left, .right => {
            if (a.content.w <= a.view.w) return false;
            a.scrollBy(@floatFromInt(if (key == .left) -v.line else v.line), 0);
            return true;
        },
        .f6 => {
            v.selection.side = if (side == .old) .new else .old;
            w.redraw();
            return true;
        },
        .enter, .keypad_enter => {
            const at = v.selection.cursor orelse return false;
            if (v.rows.items[at].kind != .folded) return false;
            try v.unfold(at);
            return true;
        },
        else => {},
    }
    const last = all -| 1;
    const page: usize = @intCast(@max(1, @divTrunc(a.view.h, v.line) - 1));
    const start, const end = v.inView();
    const to = switch (key) {
        // Without a cursor it begins at what can be seen.
        .up => if (v.selection.cursor) |at| at -| 1 else end -| 1,
        .down => if (v.selection.cursor) |at| at + 1 else start,
        .page_up => (v.selection.cursor orelse end) -| page,
        .page_down => (v.selection.cursor orelse start) + page,
        .home => 0,
        .end => last,
        else => return false,
    };
    if (all == 0) return true;
    const here = @min(to, last);
    a.reveal(.init(a.x, @as(i32, @intCast(here)) * v.line, 0, v.line));
    if (v.moveTo(here, m.shift, side)) w.tellChange();
    return true;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    const own = w.damage.own();
    if (own) {
        try w.drawBox(c);
        try c.pushClip(v.area.view);
        defer c.popClip();
        try v.drawRows(c);
    }
    try v.area.draw(c, own);
}

/// How many bytes at the start of both texts are the same, and at their ends.
fn sameEnds(a: []const u8, b: []const u8) [2]usize {
    const least = @min(a.len, b.len);
    var start = std.mem.indexOfDiff(u8, a, b) orelse least;
    // Not inside of a character.
    while (0 < start and isInside(a, start)) start -= 1;
    var end: usize = 0;
    while (end < least - start and a[a.len - 1 - end] == b[b.len - 1 - end]) end += 1;
    while (0 < end and isInside(a, a.len - end)) end -= 1;
    return .{ start, end };
}

fn isInside(text: []const u8, at: usize) bool {
    return at < text.len and text[at] & 0xc0 == 0x80;
}

fn drawRows(v: *DiffView, c: *Canvas) Error!void {
    const w = &v.group.widget;
    const a = &v.area;
    const r = a.view;
    const s = try v.sizesNow();
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const back = w.style.get(.color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color).lerp(back, fades);
    c.color = back;
    c.fillRect(r);
    const wide = sideWidth(s, r.w);
    const ascent = @ceil((try app.fonts.metrics(c.font, c.size)).ascent);
    // Between the sides, but not over the rows that go from one side to the other.
    c.color = back.lerp(ink, 0.4);
    c.fillRect(Widget.placedIn(.init(r.x + wide, r.y, r.w - 2 * wide, r.h), r));
    const start, const end = v.inView();
    for (v.rows.items[start..end], start..) |row, i| {
        const y = r.y - a.y + @as(i32, @intCast(i)) * v.line;
        const base = @as(f32, @floatFromInt(y)) + ascent;
        if (row.kind == .folded) {
            const place: Rectangle = .init(r.x, y, r.w, v.line);
            c.color = if (v.isSelected(i)) w.style.get(.selection_color).lerp(back, 0.7) else back.lerp(ink, 0.12);
            c.fillRect(place);
            var buffer: [40]u8 = undefined;
            const text = std.fmt.bufPrint(&buffer, "\u{2026} {d} \u{2026}", .{row.n}) catch unreachable;
            c.color = ink;
            try c.drawText(text, @floatFromInt(r.x + @divTrunc(r.w - @as(i32, @intFromFloat(try c.textWidth(text))), 2)), base);
            if (v.selection.cursor == i and w.isFocused()) c.focusRect(place);
            continue;
        }
        const texts = [2]?[]const u8{ try v.shownText(row, .old), try v.shownText(row, .new) };
        const ends = if (row.kind == .changed) sameEnds(texts[0].?, texts[1].?) else [2]usize{ 0, 0 };
        for ([_]Side{ .old, .new }, texts) |side, text| {
            const left: i32 = if (side == .old) 0 else r.w - wide;
            // As if it begins at the left.
            const place: Rectangle = Widget.placedIn(.init(r.x + left, y, wide, v.line), r);
            try v.drawSide(c, s, place, row, side, text, ends, v.isSelected(i), base, ink);
            if (v.selection.cursor == i and v.selection.side == side and w.isFocused()) c.focusRect(place);
        }
    }
}

fn drawSide(v: *DiffView, c: *Canvas, s: Sizes, place: Rectangle, row: Row, side: Side, given: ?[]const u8, ends: [2]usize, is_chosen: bool, base: f32, ink: Color) Error!void {
    const w = &v.group.widget;
    const a = &v.area;
    const back = w.style.get(.color);
    const text = given orelse {
        // There is nothing on this side.
        c.color = back.lerp(ink, 0.1);
        c.fillRect(place);
        return;
    };
    const full = (if (side == .old) old_color else new_color).lerp(back, if (w.reallyActive()) 0 else 0.5);
    const differs = row.kind != .same;
    const is_here = is_chosen and side == v.selection.side;
    const has_focus = w.isFocused();
    const strong = w.style.get(.selection_color);
    const behind = if (is_here) (if (has_focus) strong else strong.lerp(back, 0.7)) else if (differs) full.lerp(back, 0.6) else back;
    c.color = behind;
    c.fillRect(place);
    const front = if (is_here and has_focus) w.style.get(.selection_text_color) else ink;

    var buffer: [20]u8 = undefined;
    const number = std.fmt.bufPrint(&buffer, "{d}", .{(if (side == .old) row.old else row.new) + 1}) catch unreachable;
    c.color = front.lerp(behind, 0.4);
    const number_width = try c.textWidth(number);
    const rtl = app.right_to_left;
    try c.drawText(number, if (rtl) @floatFromInt(place.right() - s.number) else @as(f32, @floatFromInt(place.x + s.number)) - number_width, base);
    if (differs) {
        // Not only the colors tell it.
        const sign = if (side == .old) "-" else "+";
        c.color = front;
        try c.drawText(sign, if (rtl) @as(f32, @floatFromInt(place.right() - s.sign)) - try c.textWidth(sign) else @floatFromInt(place.x + s.sign), base);
    }

    const room = Widget.placedIn(.init(place.x + s.text, place.y, place.w - s.text, place.h), place);
    if (room.isEmpty()) return;
    try c.pushClip(room);
    defer c.popClip();
    const x: f32 = if (a.from_right)
        @as(f32, @floatFromInt(room.right() + a.content.w - a.view.w - a.x)) - try c.textWidth(text)
    else
        @floatFromInt(room.x - a.x);
    // Without anything in common the color of the line is enough. In Hebrew and Arabic the part may be at several places.
    if (row.kind == .changed and !is_here and 0 < ends[0] + ends[1] and !bidi.isNeeded(text)) {
        const from_x: i32 = @intFromFloat(@floor(x + try c.textWidth(text[0..ends[0]])));
        const to_x: i32 = @intFromFloat(@ceil(x + try c.textWidth(text[0 .. text.len - ends[1]])));
        c.color = full;
        c.fillRect(.init(from_x, place.y, to_x - from_x, place.h));
    }
    c.color = front;
    try c.drawTextLine(text, x, base);
}

test sameEnds {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(.{ 3, 1 }, sameEnds("one two", "one: o"));
    try expectEqual(.{ 3, 0 }, sameEnds("abc", "abcabc"));
    try expectEqual(.{ 0, 0 }, sameEnds("", "abc"));
    // They share a byte each, but no character.
    try expectEqual(.{ 0, 0 }, sameEnds("\u{e9}", "\u{ea}"));
    try expectEqual(.{ 0, 0 }, sameEnds("\u{e9}", "\u{169}"));
}
