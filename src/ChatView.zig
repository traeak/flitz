// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What people write to each other: a bubble for each message, the own ones at the other side. The newest ones are in view until the
//! user scrolls away from the end, and again after going back there. Meanwhile a button tells how many have come.
//!
//! The program keeps the messages, and is asked only for those that can be seen. They have different heights, so the ones that were
//! not seen yet are counted as high as the others on average. What the user reads stays where it is when that turns out to be wrong,
//! and when older messages come in front.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Clipboard = @import("event.zig").Clipboard;
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Flags = @import("flags.zig").Flags;
const Font = @import("fonts.zig").Font;
const Group = @import("Group.zig");
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ChatView = @This();

const Error = Widget.Error;

/// The own bubbles have some of the selection color.
pub var default_style: Style = .{ .parent = &Style.default };

/// On the button that goes to the end. Change it for another language.
pub var new_text: []const u8 = "New messages:";

/// More bytes than this are not copied.
pub var max_copied: usize = 16 << 20;

/// Pixels are counted with 31 bits, and there has to be some room for sums.
const highest = 1 << 30;

pub const Message = struct {
    text: []const u8,
    /// Above the first of several messages in a row. Not for the own ones.
    author: []const u8 = "",
    /// Of the name of the author.
    color: ?Color = null,
    /// Small below the text, such as the time, or if it was sent already.
    note: []const u8 = "",
    kind: enum {
        other,
        /// From the user.
        own,
        /// In the middle and without a bubble, such as another day, or that somebody has left.
        notice,
    } = .other,
};

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        count: *const fn (*anyopaque) usize,
        /// The texts only have to be valid until the next one is asked for.
        message: *const fn (*anyopaque, usize) Error!Message,
    };
};

pub const Reason = enum {
    /// Other messages are selected.
    selected,
    /// A double click on the message `cursor`, or the enter key if when.enter_key is set.
    activated,
    /// The user has scrolled to the first message. If there are older ones the program can load them now, see addedBefore().
    at_start,
};

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// So many characters and lines it should have room for. See Widget.measure.
wanted_columns: u16 = 50,
wanted_rows: u16 = 16,
/// Why it called back.
reason: Reason = .selected,
/// The message where the user is, or null if none is selected. See selected() and select().
cursor: ?usize = null,
/// The other end of what is selected.
mark: usize = 0,
/// How many messages of others have come while the end was not in view.
unseen: usize = 0,
area: ScrollArea,
/// Of each message, with the room above it. 0 is for one that was not seen yet.
heights: std.ArrayList(i32) = .empty,
/// What the heights were made for.
made_for: struct { w: i32 = 0, size: f32 = 0, font: ?Font = null, pad: i32 = 0 } = .{},
/// The messages in view, and where the first one begins there, which is 0 or less.
first: usize = 0,
end: usize = 0,
top: i32 = 0,
at_end: bool = true,
/// Where area.y was after the last layout.
last_y: i32 = 0,
/// Scroll to this message in the next layout.
wanted: ?usize = null,
/// While the mouse selects: the cursor and the mark before.
before: ?struct { ?usize, usize } = null,
/// The button at the end is pushed.
is_going: bool = false,
/// The start was in view after the last layout.
was_at_start: bool = true,
buffer: std.ArrayList(u8) = .empty,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*ChatView {
    const v = try app.gpa.create(ChatView);
    v.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try v.area.init(&v.group);
    // The width of the bubbles does not depend on it then.
    v.area.vertical = .always;
    v.area.horizontal = .never;
    try parent.add(w);
    return v;
}

fn from(w: *Widget) *ChatView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    app.removeTimeout(v.startCallback());
    v.heights.deinit(app.gpa);
    v.buffer.deinit(app.gpa);
    v.group.deinit();
    app.gpa.destroy(v);
}

// Messages

/// Shows the end of it, and selects nothing. The context has to live as long as the view, or until there is another one.
pub fn setSource(v: *ChatView, source: ?Source) Error!void {
    v.source = source;
    v.cursor = null;
    v.before = null;
    v.wanted = null;
    v.unseen = 0;
    v.at_end = true;
    v.was_at_start = true;
    v.heights.clearRetainingCapacity();
    try v.changed();
}

/// Call this when any of the messages may be different or gone.
pub fn changed(v: *ChatView) Error!void {
    const n = v.askCount();
    try v.heights.resize(app.gpa, n);
    @memset(v.heights.items, 0);
    if (n == 0) {
        v.cursor = null;
        if (v.before) |*b| b[0] = null;
    } else {
        if (v.cursor) |*i| i.* = @min(i.*, n - 1);
        v.mark = @min(v.mark, n - 1);
        if (v.before) |*b| {
            if (b[0]) |*i| i.* = @min(i.*, n - 1);
            b[1] = @min(b[1], n - 1);
        }
    }
    v.unseen = @min(v.unseen, n);
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Call this when there are more messages at the end. If the end was in view, or the last one is an own one, it is in view
/// afterwards.
pub fn added(v: *ChatView) Error!void {
    const old = v.heights.items.len;
    const n = v.askCount();
    if (n < old) return v.changed();
    try v.heights.appendNTimes(app.gpa, 0, n - old);
    v.noteScrolling();
    for (old..n) |i| {
        const kind = (try v.messageAt(i)).kind;
        if (kind == .own) v.showEnd() else if (!v.at_end and kind == .other) v.unseen += 1;
    }
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Call this when there are so many more in front of the first one. Those that are in view stay where they are.
pub fn addedBefore(v: *ChatView, n: usize) Error!void {
    v.noteScrolling();
    @memset(try v.heights.addManyAt(app.gpa, 0, n), 0);
    // The first one may have shown the author.
    if (n < v.heights.items.len) v.heights.items[n] = 0;
    v.first += n;
    v.end += n;
    if (v.cursor) |*i| i.* += n;
    v.mark += n;
    if (v.wanted) |*i| i.* += n;
    if (v.before) |*b| {
        if (b[0]) |*i| i.* += n;
        b[1] += n;
    }
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Call this when one of them is different, such as its note.
pub fn messageChanged(v: *ChatView, i: usize) void {
    // The next one may be from the same author.
    for (i..@min(i + 2, v.heights.items.len)) |k| v.heights.items[k] = 0;
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Valid until the next one is asked for.
pub fn messageAt(v: *const ChatView, i: usize) Error!Message {
    const s = v.source.?;
    return s.vtable.message(s.context, i);
}

fn askCount(v: *const ChatView) usize {
    return if (v.source) |s| s.vtable.count(s.context) else 0;
}

/// The first message that is selected and the one after the last, which are the same if there is none.
pub fn selected(v: *const ChatView) [2]usize {
    const at = v.cursor orelse return .{ 0, 0 };
    return .{ @min(at, v.mark), @max(at, v.mark) + 1 };
}

/// Selects the messages from `start` up to the one before `end` and shows them, or selects nothing if there are none. Does not
/// call back.
pub fn select(v: *ChatView, start: usize, end: usize) void {
    v.group.widget.redraw();
    const last = @min(end, v.heights.items.len);
    if (last <= start) {
        v.cursor = null;
        return;
    }
    v.mark = last - 1;
    v.cursor = start;
    v.show(start);
}

/// Scrolls no more than needed to show this message.
pub fn show(v: *ChatView, i: usize) void {
    v.wanted = i;
    v.group.widget.relayout();
}

/// Scrolls to the newest one.
pub fn showEnd(v: *ChatView) void {
    v.wanted = null;
    v.at_end = true;
    v.unseen = 0;
    v.last_y = v.area.y;
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// The messages in view, and the one after the last. Both ends may be seen in part.
pub fn inView(v: *const ChatView) [2]usize {
    return .{ v.first, v.end };
}

/// The texts that are selected, with an empty line between them. Does nothing if there are none, or if that is more than
/// max_copied.
pub fn copy(v: *const ChatView, to: Clipboard) app.Error!void {
    const start, const end = v.selected();
    if (start == end) return;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(app.gpa);
    for (start..end) |i| {
        if (start < i) try out.appendSlice(app.gpa, "\n\n");
        const text = (try v.messageAt(i)).text;
        if (max_copied < out.items.len + text.len) return;
        try out.appendSlice(app.gpa, text);
    }
    try app.copy(out.items, to);
}

/// This may call back, so do nothing after it.
fn tell(v: *ChatView, reason: Reason) void {
    v.reason = reason;
    const w = &v.group.widget;
    if (reason == .selected) w.tellChange() else w.doCallback();
}

fn startCallback(v: *ChatView) app.Callback {
    return .{ .function = reachedStart, .data = v };
}

/// Not from the layout itself, as the program may add messages then.
pub fn reachedStart(data: ?*anyopaque) void {
    const v: *ChatView = @ptrCast(@alignCast(data.?));
    if (v.was_at_start) v.tell(.at_start);
}

// Sizes

/// Inside of a bubble.
fn pad(v: *const ChatView) i32 {
    return v.group.widget.scaled(8);
}
/// Between messages, and beside them.
pub fn gap(v: *const ChatView) i32 {
    return v.group.widget.scaled(6);
}

fn noteSize(w: *const Widget) f32 {
    return @max(6, @round(w.style.get(.text_size) * 0.8));
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const each = try app.fonts.advance(font, size, '0');
    const m = try app.fonts.metrics(font, size);
    const box = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{
        .w = @as(i32, @intFromFloat(@ceil(each * @as(f32, @floatFromInt(@max(1, v.wanted_columns)))))) + 2 * (v.pad() + v.gap()) + Scrollbar.thickness + 1000 - box.w,
        .h = @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))) * @max(1, v.wanted_rows) + 1000 - box.h,
    };
}

const wrapped: Flags = .{ .align_wrap = true, .raw_label = true, .align_left = true, .align_top = true, .align_inside = true };

/// The places of the parts of a message, as if everything went from left to right and it began at the top left of the view.
const Parts = struct {
    message: Message,
    shows_author: bool,
    /// Without one for a notice, where it is the place of the text.
    bubble: Rectangle,
    author: Rectangle,
    text: Rectangle,
    note: Rectangle,
};

/// The message is valid until the next one is asked for.
pub fn partsOf(v: *ChatView, i: usize) Error!Parts {
    const w = &v.group.widget;
    var has_same = false;
    if (0 < i) {
        const old = try v.messageAt(i - 1);
        v.buffer.clearRetainingCapacity();
        try v.buffer.appendSlice(app.gpa, old.author);
        has_same = old.kind == .other;
    }
    const m = try v.messageAt(i);
    has_same = has_same and std.mem.eql(u8, v.buffer.items, m.author);
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const small = noteSize(w);
    const side = v.gap();
    const room = @max(1, v.area.view.w - 2 * side);
    if (m.kind == .notice) {
        const text = try label_text.measureWith(font, small, m.text, room, wrapped);
        const r: Rectangle = .init(side, side, room, text.h);
        return .{ .message = m, .shows_author = false, .bubble = r, .author = .{}, .text = r, .note = .{} };
    }
    const inside = v.pad();
    // So that one sees whose it is.
    const most = @max(1, @divTrunc(room * 4, 5) - 2 * inside);
    const text = try label_text.measureWith(font, size, m.text, most, wrapped);
    const shows_author = m.kind == .other and m.author.len != 0 and !has_same;
    const none: Widget.Size = .{ .w = 0, .h = 0 };
    const author: Widget.Size = if (shows_author) try lineSize(font.bold(), size, m.author) else none;
    const note: Widget.Size = if (m.note.len == 0) none else try lineSize(font, small, m.note);
    // Its width is rounded, and with less than it has it would need another line.
    const wide = @min(most, @max(text.w + 1, author.w, note.w));
    const above = @divTrunc(inside, 2);
    const bubble: Rectangle = .init(if (m.kind == .own) side + room - wide - 2 * inside else side, side, wide + 2 * inside, 2 * above + author.h + text.h + note.h);
    const x = bubble.x + inside;
    return .{
        .message = m,
        .shows_author = shows_author,
        .bubble = bubble,
        .author = .init(x, side + above, wide, author.h),
        .text = .init(x, side + above + author.h, wide, text.h),
        .note = .init(x, side + above + author.h + text.h, wide, note.h),
    };
}

fn lineSize(font: Font, size: f32, text: []const u8) Error!Widget.Size {
    const m = try app.fonts.metrics(font, size);
    return .{ .w = @intFromFloat(@ceil(try app.fonts.width(font, size, text))), .h = @intFromFloat(@ceil(m.ascent + m.descent)) };
}

/// Asks the program for the message if it was not seen yet.
fn heightOf(v: *ChatView, i: usize) Error!i32 {
    const h = &v.heights.items[i];
    if (h.* == 0) {
        h.* = @max(1, (try v.partsOf(i)).bubble.bottom());
    }
    return h.*;
}

/// Finds out if somebody has scrolled since the last layout. If it was not far, what was in view tells what is now.
fn noteScrolling(v: *ChatView) void {
    const a = &v.area;
    const by = a.y - v.last_y;
    if (by == 0) return;
    v.last_y = a.y;
    v.at_end = a.content.h - a.view.h <= a.y;
    v.top -= by;
    if (@abs(by) <= a.view.h or v.heights.items.len == 0) return;
    const each = v.average();
    var y: i64 = -@as(i64, a.y);
    for (v.heights.items, 0..) |h, i| {
        const high = if (h == 0) each else h;
        if (0 < y + high or i + 1 == v.heights.items.len) {
            v.first = i;
            // One that was not seen yet begins at the top, so that it is not left again at once.
            v.top = if (h == 0) 0 else @intCast(y);
            return;
        }
        y += high;
    }
}

/// How high those are taken to be that were not seen yet.
fn average(v: *const ChatView) i32 {
    var sum: i64 = 0;
    var n: i64 = 0;
    for (v.heights.items) |h| if (h != 0) {
        sum += h;
        n += 1;
    };
    return if (n == 0) @max(1, 3 * v.group.widget.scaled(14)) else @intCast(@max(1, @divTrunc(sum, n)));
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    v.noteScrolling();
    const all = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    a.arrange(all, .{ .w = 0, .h = a.content.h });
    const size = w.style.get(.text_size);
    const made_for: @TypeOf(v.made_for) = .{ .w = a.view.w, .size = size, .font = w.style.get(.text_font), .pad = v.pad() };
    if (!std.meta.eql(made_for, v.made_for)) {
        v.made_for = made_for;
        @memset(v.heights.items, 0);
    }
    a.setLine(w.scaled(16));
    const n = v.heights.items.len;
    if (n == 0 or a.view.isEmpty()) {
        v.first = 0;
        v.end = 0;
        v.top = 0;
    } else try v.fill();
    var total: i64 = 0;
    var above: i64 = 0;
    const each = v.average();
    for (v.heights.items, 0..) |h, i| {
        if (i == v.first) above = total;
        total += if (h == 0) each else h;
    }
    a.y = @intCast(@min(highest, above - v.top));
    a.arrange(all, .{ .w = 0, .h = @intCast(@min(highest, total + v.gap())) });
    v.last_y = a.y;
    if (!a.view.isEmpty()) {
        v.wanted = null;
        v.at_end = a.content.h - a.view.h <= a.y;
        if (v.at_end) v.unseen = 0;
        const at_start = a.y == 0;
        if (at_start and !v.was_at_start) try app.addTimeout(0, v.startCallback());
        v.was_at_start = at_start;
    }
    try v.group.layoutChildren();
}

/// Decides which messages are in view.
fn fill(v: *ChatView) Error!void {
    const n = v.heights.items.len;
    const room = v.area.view.h;
    // There is some below the last one, too.
    const most = room - v.gap();
    v.first = @min(v.first, n - 1);
    if (v.wanted) |wanted| {
        const i = @min(wanted, n - 1);
        const h = try v.heightOf(i);
        // If it is in view already it stays there.
        const y: ?i32 = if (v.first <= i and i < v.end) at: {
            var y = v.top;
            for (v.first..i) |k| y += try v.heightOf(k);
            break :at y;
        } else null;
        v.top = if (y) |at| @min(@max(at, 0), @max(0, most - h)) else if (i < v.first) 0 else @max(0, most - h);
        v.first = i;
    } else if (v.at_end and v.before == null) {
        v.first = n - 1;
        v.top = most - try v.heightOf(n - 1);
    }
    // Up to the top of the view, and then the space that is left at the end or the start.
    try v.goUp();
    var bottom = try v.goDown();
    if (bottom < most) {
        v.top += most - bottom;
        try v.goUp();
    }
    if (v.first == 0 and 0 < v.top) v.top = 0;
    bottom = try v.goDown();
    // Those that are above the view.
    while (v.first + 1 < v.end) {
        const h = try v.heightOf(v.first);
        if (0 < v.top + h) break;
        v.top += h;
        v.first += 1;
    }
}

fn goUp(v: *ChatView) Error!void {
    while (0 < v.top and 0 < v.first) {
        v.first -= 1;
        v.top -= try v.heightOf(v.first);
    }
}

/// Sets the end, and returns where that is.
fn goDown(v: *ChatView) Error!i32 {
    var y = v.top;
    v.end = v.first;
    while (y < v.area.view.h and v.end < v.heights.items.len) : (v.end += 1) y += try v.heightOf(v.end);
    return y;
}

/// Where the button for the end is, on the screen. Empty if there is none.
pub fn endButton(v: *const ChatView) Error!Rectangle {
    if (v.unseen == 0) return .{};
    const w = &v.group.widget;
    var buffer: [200]u8 = undefined;
    const size = try lineSize(w.style.get(.text_font), w.style.get(.text_size), v.endText(&buffer));
    const r = v.area.view;
    const wide = @min(r.w, size.w + 2 * v.pad());
    const high = size.h + v.pad();
    return .init(r.x + @divTrunc(r.w - wide, 2), r.bottom() - high - v.gap(), wide, high);
}

fn endText(v: *const ChatView, buffer: []u8) []const u8 {
    return std.fmt.bufPrint(buffer, "{s} {d}", .{ new_text, v.unseen }) catch new_text;
}

/// The message there, or the nearest one that is in view.
fn messageAtMouse(v: *ChatView) Error!?usize {
    if (v.first == v.end) return null;
    var y = v.area.view.y + v.top;
    for (v.first..v.end) |i| {
        y += try v.heightOf(i);
        if (app.current.y < y) return i;
    }
    return v.end - 1;
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(v: *ChatView, e: Event) app.Error!bool {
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
            if (Widget.eventInside(try v.endButton())) {
                app.current.clicks = 0;
                v.is_going = true;
                w.redraw();
                return true;
            }
            const here = try v.messageAtMouse() orelse return true;
            v.before = .{ v.cursor, v.mark };
            const extends = app.current.modifiers.shift;
            // Two clicks on different messages are no double click.
            if (extends or v.cursor != here) app.current.clicks = 0;
            if (v.moveTo(here, extends)) v.tell(.selected);
            return true;
        },
        .drag => {
            if (v.before == null or app.current.is_click) return true;
            if (a.edgeAtMouse() != 0 and !w.hasTimeout()) try w.addTimeout(0.05);
            const here = try v.messageAtMouse() orelse return true;
            if (v.moveTo(here, v.cursor != null)) v.tell(.selected);
            return true;
        },
        // Goes on at the top or bottom.
        .timeout => {
            if (v.before == null or !w.isPushed()) return true;
            a.scrollBy(0, @floatFromInt(a.edgeAtMouse() * w.scaled(16)));
            return v.handleEvent(.drag);
        },
        .release => {
            if (w.isPushed()) return true;
            if (v.is_going) {
                v.is_going = false;
                w.redraw();
                if (Widget.eventInside(try v.endButton())) v.showEnd();
                return true;
            }
            if (v.before == null) return true;
            v.stopSelecting();
            if (app.current.clicks == 0 or v.cursor == null) return true;
            // The next one begins again.
            app.current.clicks = 0;
            v.tell(.activated);
            return true;
        },
        .cancel => {
            if (v.is_going) {
                v.is_going = false;
                w.redraw();
                return true;
            }
            const old = v.before orelse return false;
            v.stopSelecting();
            v.cursor, v.mark = old;
            w.redraw();
            v.tell(.selected);
            return true;
        },
        .hide => {
            v.is_going = false;
            v.stopSelecting();
            return Group.handleWidget(w, e);
        },
        .key => return v.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

fn stopSelecting(v: *ChatView) void {
    v.before = null;
    v.group.widget.removeTimeout();
}

/// True if something else is selected now.
fn moveTo(v: *ChatView, to: usize, extends: bool) bool {
    const mark = if (extends and v.cursor != null) v.mark else to;
    if (v.cursor == to and v.mark == mark) return false;
    v.cursor = to;
    v.mark = mark;
    v.group.widget.redraw();
    return true;
}

/// This may call back, so do nothing after it.
fn handleKey(v: *ChatView) app.Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    const n = v.heights.items.len;
    if (m.ctrl) if (app.current.letter()) |c| switch (std.ascii.toLower(c)) {
        'a' => {
            if (n == 0) return true;
            const old = .{ v.cursor, v.mark };
            v.cursor = 0;
            v.mark = n - 1;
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
    const page: f64 = @floatFromInt(@max(1, a.view.h - w.scaled(32)));
    const to = switch (key) {
        // Without a cursor it begins at what can be seen.
        .up => if (v.cursor) |at| at -| 1 else v.end -| 1,
        .down => if (v.cursor) |at| at + 1 else v.first,
        .home => 0,
        .end => {
            v.showEnd();
            if (n != 0 and v.moveTo(n - 1, m.shift)) v.tell(.selected);
            return true;
        },
        .page_up, .page_down => {
            a.scrollBy(0, if (key == .page_up) -page else page);
            return true;
        },
        .enter, .keypad_enter => {
            if (!w.when.enter_key or v.cursor == null) return false;
            v.tell(.activated);
            return true;
        },
        else => return false,
    };
    if (n == 0) return true;
    const here = @min(to, n - 1);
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
        try v.drawMessages(c);
    }
    try v.area.draw(c, own);
}

fn drawMessages(v: *ChatView, c: *Canvas) Error!void {
    const w = &v.group.widget;
    const r = v.area.view;
    c.setStyle(w.style, w.flags);
    const back = w.style.get(.color);
    const ink = w.style.get(.text_color);
    const strong = w.style.get(.selection_color);
    c.color = back;
    c.fillRect(r);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const first_chosen, const end_chosen = v.selected();
    var y = r.y + v.top;
    for (v.first..v.end) |i| {
        const p = try v.partsOf(i);
        const m = p.message;
        const is_chosen = first_chosen <= i and i < end_chosen;
        const plain = if (m.kind == .notice) back else back.lerp(if (m.kind == .own) strong else ink, if (m.kind == .own) 0.18 else 0.08);
        const behind = if (is_chosen) plain.lerp(strong, if (w.isFocused()) 0.4 else 0.2) else plain;
        const bubble = v.onScreen(p.bubble, y);
        const corner: f32 = @floatFromInt(@min(v.pad(), bubble.h >> 1));
        // Not with a line, which would be rounded to the wrong pixels in the corners.
        const has_frame = is_chosen and v.cursor == i and w.isFocused();
        if (has_frame) try drawBubble(c, bubble, strong, corner);
        if (m.kind != .notice or is_chosen) try drawBubble(c, bubble.inset(@intFromBool(has_frame)), behind, corner);
        const text_ink = ink.contrast(behind).lerp(behind, fades);
        c.font = w.style.get(.text_font);
        if (m.kind == .notice) {
            c.size = noteSize(w);
            c.color = text_ink.lerp(behind, 0.25);
            var middle = wrapped;
            middle.align_left = false;
            try label_text.drawText(c, m.text, v.onScreen(p.text, y), middle);
            y += v.heights.items[i];
            continue;
        }
        c.size = w.style.get(.text_size);
        if (p.shows_author) {
            c.font = c.font.bold();
            c.color = (m.color orelse ink).contrast(behind).lerp(behind, fades);
            try label_text.drawCut(c, m.author, v.onScreen(p.author, y), Widget.onScreen(.{ .align_left = true }));
            c.font = w.style.get(.text_font);
        }
        c.color = text_ink;
        try label_text.drawText(c, m.text, v.onScreen(p.text, y), Widget.onScreen(wrapped));
        if (m.note.len != 0) {
            c.size = noteSize(w);
            c.color = text_ink.lerp(behind, 0.35);
            try label_text.drawCut(c, m.note, v.onScreen(p.note, y), Widget.onScreen(.{ .align_right = true }));
        }
        y += v.heights.items[i];
    }
    const button = try v.endButton();
    if (button.isEmpty()) return;
    var buffer: [200]u8 = undefined;
    const fill_color = if (v.is_going) strong.lerp(.black, 0.3) else strong;
    try drawBubble(c, button, fill_color, @floatFromInt(button.h >> 1));
    c.color = w.style.get(.selection_text_color);
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    try label_text.drawCut(c, v.endText(&buffer), button, .{});
}

/// The place of a part of a message that begins at y.
fn onScreen(v: *const ChatView, r: Rectangle, y: i32) Rectangle {
    return Widget.placedIn(r.moved(v.area.view.x, y), v.area.view);
}

fn drawBubble(c: *Canvas, r: Rectangle, color: Color, corner: f32) Error!void {
    c.color = color;
    const x: f32 = @floatFromInt(r.x);
    const y: f32 = @floatFromInt(r.y);
    const right: f32 = @floatFromInt(r.right());
    const bottom: f32 = @floatFromInt(r.bottom());
    const d = 2 * corner;
    try c.addArc(right - d, y, d, d, 0, 90);
    try c.addArc(x, y, d, d, 90, 180);
    try c.addArc(x, bottom - d, d, d, 180, 270);
    try c.addArc(right - d, bottom - d, d, d, 270, 360);
    try c.fillPath();
}
