// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Lines of text that keep coming, such as what a program or a server tells about its work. The newest ones are in view until
//! the user scrolls away from the end, and again after going back there. Then the lines that are being read stay where they
//! are, also if older ones are removed.
//!
//! It keeps the lines that addLine() gets, but not more than `max_lines`. Or it asks a source for those that can be seen, so it
//! does not matter how many there are.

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
const Rectangle = @import("geometry.zig").Rectangle;
const LogView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .text_font = .courier };

/// More bytes than this are not copied.
pub var max_copied: usize = 16 << 20;

/// So many bytes of a line are shown. All of it is copied.
const longest = 4096;
/// Pixels are counted with 31 bits, and there has to be some room for sums.
const highest = 1 << 30;

pub const Line = struct {
    /// Without a line feed.
    text: []const u8,
    /// Of the text. If null it is that of the style.
    color: ?Color = null,
    /// Behind the whole line.
    background: ?Color = null,
};

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        count: *const fn (*anyopaque) usize,
        /// The text only has to be valid until the next line is asked for.
        line: *const fn (*anyopaque, usize) Error!Line,
    };
};

pub const Reason = enum {
    /// Other lines are selected.
    selected,
    /// A double click on the line `cursor`, or the enter key if when.enter_key is set.
    activated,
};

group: Group,
/// Change it with setSource(). If null it is the lines of addLine().
source: ?Source = null,
/// If there are more lines of addLine() the oldest ones are removed.
max_lines: usize = 10_000,
/// If the end stays in view when new lines come.
follow: bool = true,
/// So many characters and lines it should have room for. See Widget.measure.
wanted_columns: u16 = 60,
wanted_rows: u16 = 10,
/// Why it called back.
reason: Reason = .selected,
/// The line where the user is, or null if none is selected. See selected() and select().
cursor: ?usize = null,
/// The other end of what is selected.
mark: usize = 0,
area: ScrollArea,
/// As the source told it the last time.
count: usize = 0,
/// The height of a line.
line: i32 = 1,
/// Of the lines that were seen until now.
widest: i32 = 0,
/// The end was in view after the last layout or scrolling.
at_end: bool = true,
/// Where area.y was then.
last_y: i32 = 0,
/// Scroll to this line in the next layout.
wanted: ?usize = null,
/// While the mouse selects: the cursor and the mark before. The lines do not move until it ends.
before: ?struct { ?usize, usize } = null,
/// Those of addLine(). The ones in front of `first` are gone.
kept: std.ArrayList(Line) = .empty,
first: usize = 0,
/// The text of a line as it is drawn.
buffer: std.ArrayList(u8) = .empty,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*LogView {
    const v = try app.gpa.create(LogView);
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

fn from(w: *Widget) *LogView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.forgetLines();
    v.kept.deinit(app.gpa);
    v.buffer.deinit(app.gpa);
    v.group.deinit();
    app.gpa.destroy(v);
}

// Lines

/// Adds a line at the end and copies its text, which becomes several lines if there are line feeds in it. One at the end of the
/// text makes no difference. Only without a source, and only in the thread of the event loop.
pub fn addLine(v: *LogView, new: Line) Error!void {
    std.debug.assert(v.source == null);
    // Also if there is no memory for all of them.
    defer v.trim();
    const text = if (std.mem.endsWith(u8, new.text, "\n")) new.text[0 .. new.text.len - 1] else new.text;
    var parts = std.mem.splitScalar(u8, text, '\n');
    while (parts.next()) |part| {
        try v.kept.ensureUnusedCapacity(app.gpa, 1);
        const copied = try app.gpa.dupe(u8, std.mem.trimEnd(u8, part, "\r"));
        v.kept.appendAssumeCapacity(.{ .text = copied, .color = new.color, .background = new.background });
    }
}

/// Removes what is too much, and shows the others.
fn trim(v: *LogView) void {
    const all = v.kept.items.len - v.first;
    const n = all -| @max(1, v.max_lines);
    for (v.kept.items[v.first..][0..n]) |old| app.gpa.free(old.text);
    v.first += n;
    // Not each time, as all others have to be moved.
    if (v.kept.items.len < 2 * v.first) {
        v.kept.replaceRangeAssumeCapacity(0, v.first, &.{});
        v.first = 0;
    }
    v.linesRemoved(n);
    v.changed();
}

/// Removes all lines of addLine().
pub fn clear(v: *LogView) void {
    std.debug.assert(v.source == null);
    v.forgetLines();
    v.widest = 0;
    v.changed();
}

fn forgetLines(v: *LogView) void {
    for (v.kept.items[v.first..]) |old| app.gpa.free(old.text);
    v.kept.clearRetainingCapacity();
    v.first = 0;
}

/// Shows the end of it, and selects nothing. The context has to live as long as the view, or until there is another one.
/// Removes the lines of addLine().
pub fn setSource(v: *LogView, source: ?Source) void {
    v.forgetLines();
    v.source = source;
    v.widest = 0;
    v.cursor = null;
    v.wanted = null;
    v.before = null;
    v.area.scrollToStart();
    v.last_y = v.area.y;
    v.at_end = true;
    v.changed();
}

/// Call this when the source has more lines at the end, or others than before.
pub fn changed(v: *LogView) void {
    v.count = if (v.source) |s| s.vtable.count(s.context) else v.kept.items.len - v.first;
    if (v.count == 0) {
        v.cursor = null;
        v.wanted = null;
        if (v.before) |*b| b[0] = null;
    } else {
        const last = v.count - 1;
        for ([_]*?usize{ &v.cursor, &v.wanted }) |of| if (of.*) |*i| {
            i.* = @min(i.*, last);
        };
        v.mark = @min(v.mark, last);
        if (v.before) |*b| {
            if (b[0]) |*i| i.* = @min(i.*, last);
            b[1] = @min(b[1], last);
        }
    }
    v.group.widget.relayout();
}

/// Call this after the source has removed its oldest lines. The others stay selected and where they are. If there are new
/// ones, too, call changed() after this.
pub fn linesRemoved(v: *LogView, wanted_n: usize) void {
    const n = @min(wanted_n, v.count);
    if (n == 0) return;
    v.noteScrolling();
    v.count -= n;
    v.cursor, v.mark = less(v.cursor, v.mark, n);
    if (v.before) |*b| b[0], b[1] = less(b[0], b[1], n);
    if (v.wanted) |i| v.wanted = i -| n;
    const pixels: i32 = @intCast(@min(highest, @as(u64, n) * @as(u64, @intCast(v.line))));
    v.area.y = @max(0, v.area.y - pixels);
    v.area.content.h -= pixels;
    v.last_y = v.area.y;
    v.group.widget.relayout();
}

/// Both ends of a selection after lines in front of them, or some of its own, are gone.
fn less(cursor: ?usize, mark: usize, n: usize) struct { ?usize, usize } {
    const at = cursor orelse return .{ null, 0 };
    if (at < n and mark < n) return .{ null, 0 };
    return .{ at -| n, mark -| n };
}

/// The text is valid until the next line is asked for, or added.
pub fn lineAt(v: *const LogView, i: usize) Error!Line {
    if (v.source) |s| return s.vtable.line(s.context, i);
    return v.kept.items[v.first + i];
}

/// The first line that is selected and the one after the last, which are the same if there is none.
pub fn selected(v: *const LogView) [2]usize {
    const at = v.cursor orelse return .{ 0, 0 };
    return .{ @min(at, v.mark), @max(at, v.mark) + 1 };
}

/// Selects the lines from `start` up to the one before `end` and shows them, or selects nothing if there are none. Does not call
/// back.
pub fn select(v: *LogView, start: usize, end: usize) void {
    const last = @min(end, v.count);
    if (last <= start) {
        v.cursor = null;
        v.group.widget.redraw();
        return;
    }
    v.mark = last - 1;
    v.cursor = start;
    v.show(start);
}

/// Scrolls no more than needed to show this line.
pub fn show(v: *LogView, i: usize) void {
    v.wanted = i;
    v.group.widget.relayout();
}

/// The nearest line with this text, which is this one or comes after it, or before it with .backward. Capital ASCII letters are
/// the same as small ones. This asks the source for all lines up to there.
pub fn find(v: *const LogView, text: []const u8, start: usize, direction: enum { forward, backward }) Error!?usize {
    if (v.count == 0) return null;
    var i = start;
    if (direction == .backward) i = @min(i, v.count - 1);
    while (i < v.count) {
        if (std.ascii.findIgnoreCase((try v.lineAt(i)).text, text) != null) return i;
        // In front of the first one is a very high number.
        i = if (direction == .forward) i + 1 else i -% 1;
    }
    return null;
}

/// The selected lines. Does nothing if there are none, or if that is more than max_copied.
pub fn copy(v: *const LogView, to: Clipboard) app.Error!void {
    const start, const end = v.selected();
    if (start == end) return;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(app.gpa);
    for (start..end) |i| {
        if (start < i) try out.append(app.gpa, '\n');
        const text = (try v.lineAt(i)).text;
        if (max_copied < out.items.len + text.len) return;
        try out.appendSlice(app.gpa, text);
    }
    try app.copy(out.items, to);
}

/// This may call back, so do nothing after it.
fn tell(v: *LogView, reason: Reason) void {
    v.reason = reason;
    const w = &v.group.widget;
    if (reason == .activated) w.doCallback() else w.tellChange();
}

// Places

fn lineHeight(w: *const Widget) Error!i32 {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return @max(1, @as(i32, @intFromFloat(@ceil(m.ascent) + @ceil(m.descent) + @round(w.style.get(.leading)))));
}

/// At both ends of a line.
fn pad(w: *const Widget) i32 {
    return w.scaled(3);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const each = try app.fonts.advance(w.style.get(.text_font), w.style.get(.text_size), '0');
    const box = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{
        .w = @as(i32, @intFromFloat(@ceil(each * @as(f32, @floatFromInt(@max(1, v.wanted_columns)))))) + 2 * pad(w) + Scrollbar.thickness + 1000 - box.w,
        .h = try lineHeight(w) * @max(1, v.wanted_rows) + 1000 - box.h,
    };
}

/// So many lines can be reached. That is less than all of them only after several ten million.
fn reachable(v: *const LogView) usize {
    return @min(v.count, @as(usize, @intCast(@divTrunc(highest, v.line))));
}

/// The first line that is seen, and the one after the last. Both may be seen in part.
pub fn inView(v: *const LogView) [2]usize {
    const a = &v.area;
    const all = v.reachable();
    if (a.view.isEmpty()) return .{ 0, 0 };
    const start: usize = @intCast(@divTrunc(@max(0, a.y), v.line));
    const end: usize = @intCast(@divTrunc(@max(0, a.y) + a.view.h + v.line - 1, v.line));
    return .{ @min(start, all), @min(end, all) };
}

/// Finds out if the end is in view, if somebody has scrolled since the last time.
fn noteScrolling(v: *LogView) void {
    const a = &v.area;
    if (a.y == v.last_y) return;
    v.at_end = a.content.h - a.view.h <= a.y;
    v.last_y = a.y;
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    v.noteScrolling();
    const h = try lineHeight(w);
    if (h != v.line) {
        // The same line stays at the top.
        a.y = @intCast(@min(highest, @divTrunc(@as(i64, a.y) * h, v.line)));
        v.line = h;
        v.widest = 0;
        a.setLine(h);
    }
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const total = @as(i32, @intCast(v.reachable())) * h;
    // Lines that come into view may be wider, and then there is a scrollbar that takes room from the others.
    for (0..3) |_| {
        a.arrange(all, .{ .w = v.widest, .h = total });
        if (v.wanted) |i| {
            const top = @as(i32, @intCast(@min(i, v.reachable() -| 1))) * h;
            a.y = @min(@max(a.y, top + h - a.view.h), top);
            v.at_end = false;
        } else if (v.follow and v.at_end and v.before == null) {
            a.y = a.content.h - a.view.h;
        }
        if (!try v.measureSeen()) break;
    }
    a.arrange(all, .{ .w = v.widest, .h = total });
    if (!a.view.isEmpty()) v.wanted = null;
    if (a.content.h - a.view.h <= a.y) v.at_end = true;
    v.last_y = a.y;
    try v.group.layoutChildren();
}

/// True if one of the lines in view is wider than all before.
fn measureSeen(v: *LogView) Error!bool {
    const w = &v.group.widget;
    const old = v.widest;
    const start, const end = v.inView();
    for (start..end) |i| {
        const text = try v.shownText((try v.lineAt(i)).text);
        const wide = try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), text);
        v.widest = @max(v.widest, @as(i32, @intFromFloat(@ceil(wide))) + 2 * pad(w));
    }
    return old < v.widest;
}

/// With spaces for tabs, and without other control characters. Valid until the next one.
fn shownText(v: *LogView, text: []const u8) Error![]const u8 {
    const out = &v.buffer;
    out.clearRetainingCapacity();
    var column: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        if (longest <= out.items.len) {
            try out.appendSlice(app.gpa, "\u{2026}");
            break;
        }
        const c = text[i];
        var n: usize = std.unicode.utf8ByteSequenceLength(c) catch 1;
        if (text.len - i < n or !std.unicode.utf8ValidateSlice(text[i..][0..n])) n = 1;
        if (c == '\t') {
            const spaces = 8 - column % 8;
            try out.appendNTimes(app.gpa, ' ', spaces);
            column += spaces;
        } else if (!std.ascii.isControl(c)) {
            try out.appendSlice(app.gpa, text[i..][0..n]);
            column += 1;
        }
        i += n;
    }
    return out.items;
}

/// The one there, or the nearest one that is in view.
fn lineAtMouse(v: *const LogView) usize {
    const a = &v.area;
    const y = std.math.clamp(app.current.y - a.view.y, 0, @max(0, a.view.h - 1)) + a.y;
    return @min(@as(usize, @intCast(@divTrunc(@max(0, y), v.line))), v.reachable() -| 1);
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(v: *LogView, e: Event) app.Error!bool {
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
            v.before = .{ v.cursor, v.mark };
            const extends = app.current.modifiers.shift;
            const is_below = @as(i64, @intCast(v.reachable())) * v.line <= app.current.y - a.view.y + a.y;
            if (is_below and !extends) {
                app.current.clicks = 0;
                if (v.cursor == null) return true;
                v.cursor = null;
                w.redraw();
                v.tell(.selected);
                return true;
            }
            const here = v.lineAtMouse();
            // Two clicks on different lines are no double click.
            if (extends or v.cursor != here) app.current.clicks = 0;
            if (v.moveTo(here, extends)) v.tell(.selected);
            return true;
        },
        .drag => {
            if (v.before == null or app.current.is_click or v.count == 0) return true;
            if (a.edgeAtMouse() != 0 and !w.hasTimeout()) try w.addTimeout(0.05);
            if (v.moveTo(v.lineAtMouse(), v.cursor != null)) v.tell(.selected);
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
            if (v.cursor != null and v.cursor != v.mark) try v.copy(.primary);
            if (app.current.clicks == 0 or v.cursor == null) return true;
            // The next one begins again.
            app.current.clicks = 0;
            v.tell(.activated);
            return true;
        },
        .cancel => {
            const old = v.before orelse return false;
            v.stopSelecting();
            v.cursor, v.mark = old;
            w.redraw();
            v.tell(.selected);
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

fn stopSelecting(v: *LogView) void {
    v.before = null;
    v.group.widget.removeTimeout();
    // The end may come into view again.
    v.group.widget.relayout();
}

/// True if something else is selected now.
fn moveTo(v: *LogView, to: usize, extends: bool) bool {
    const mark = if (extends and v.cursor != null) v.mark else to;
    if (v.cursor == to and v.mark == mark) return false;
    v.cursor = to;
    v.mark = mark;
    v.group.widget.redraw();
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(v: *LogView) app.Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    const all = v.reachable();
    if (m.ctrl) if (app.current.letter()) |c| switch (std.ascii.toLower(c)) {
        'a' => {
            if (all == 0) return true;
            const old = .{ v.cursor, v.mark };
            v.cursor = 0;
            v.mark = v.count - 1;
            w.redraw();
            if (old[0] != v.cursor or old[1] != v.mark) v.tell(.selected);
            return true;
        },
        'c' => {
            try v.copy(.clipboard);
            return true;
        },
        else => return false,
    };
    const key = app.current.key;
    switch (key) {
        .left, .right => {
            if (a.content.w <= a.view.w) return false;
            a.scrollBy(@floatFromInt(if (key == .left) -v.line else v.line), 0);
            return true;
        },
        .enter, .keypad_enter => {
            if (!w.when.enter_key or v.cursor == null) return false;
            v.tell(.activated);
            return true;
        },
        else => {},
    }
    const last = all -| 1;
    const page: usize = @intCast(@max(1, @divTrunc(a.view.h, v.line) - 1));
    const start, const end = v.inView();
    const to = switch (key) {
        // Without a cursor it begins at what can be seen.
        .up => if (v.cursor) |at| at -| 1 else end -| 1,
        .down => if (v.cursor) |at| at + 1 else start,
        .page_up => (v.cursor orelse end) -| page,
        .page_down => (v.cursor orelse start) + page,
        .home => 0,
        .end => last,
        else => return false,
    };
    if (all == 0) return true;
    const here = @min(to, last);
    v.show(here);
    if (v.moveTo(here, m.shift)) v.tell(.selected);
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
        try v.drawLines(c);
    }
    try v.area.draw(c, own);
}

fn drawLines(v: *LogView, c: *Canvas) Error!void {
    const w = &v.group.widget;
    const a = &v.area;
    const r = a.view;
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const back = w.style.get(.color);
    c.color = back;
    c.fillRect(r);
    const m = try app.fonts.metrics(c.font, c.size);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const has_focus = w.isFocused();
    const strong = w.style.get(.selection_color);
    const first_chosen, const end_chosen = v.selected();
    const start, const end = v.inView();
    for (start..end) |i| {
        const one = try v.lineAt(i);
        const text = try v.shownText(one.text);
        const row: Rectangle = .init(r.x, r.y - a.y + @as(i32, @intCast(i)) * v.line, r.w, v.line);
        const is_chosen = first_chosen <= i and i < end_chosen;
        const behind = if (is_chosen) (if (has_focus) strong else strong.lerp(back, 0.7)) else one.background orelse back;
        c.color = behind;
        c.fillRect(row);
        const ink = if (is_chosen and has_focus) w.style.get(.selection_text_color) else one.color orelse w.style.get(.text_color);
        c.color = ink.lerp(behind, fades);
        // Lines begin at the right if widgets do.
        const x: f32 = if (a.from_right)
            @as(f32, @floatFromInt(r.x - a.x + a.content.w - pad(w))) - try c.textWidth(text)
        else
            @floatFromInt(r.x - a.x + pad(w));
        try c.drawTextLine(text, x, @as(f32, @floatFromInt(row.y)) + @ceil(m.ascent));
        if (has_focus and v.cursor == i and v.cursor != v.mark) c.focusRect(row);
    }
}
