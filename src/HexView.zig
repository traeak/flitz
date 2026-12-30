// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows bytes as hexadecimal numbers and as characters beside them, and lets the user change them. It asks the program only
//! for those that can be seen, so a disk is no more work than a small file. Bytes are replaced, never inserted or removed.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Clipboard = @import("event.zig").Clipboard;
const Group = @import("Group.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const HexView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .text_font = .courier };

/// More bytes than this are not copied, as they would have to be in memory several times.
pub var max_copied: u64 = 16 << 20;

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// How many bytes there are. Call changed() when this is another number.
        size: *const fn (*anyopaque) u64,
        /// Fills `to` with what begins at `at`, and returns how many bytes that were. If there are less the next one cannot be
        /// read, and is shown as "??". Never asks for more than there are.
        read: *const fn (*anyopaque, at: u64, to: []u8) Error!usize,
        /// Keep what the user has typed or pasted, or return false if that is not possible. Without this nothing can be changed.
        write: ?*const fn (*anyopaque, at: u64, bytes: []const u8) Error!bool = null,
        /// Behind a byte, such as to show the parts of a file. Asked for each one that is drawn.
        color: ?*const fn (*anyopaque, at: u64) ?Color = null,
    };
};

pub const Reason = enum {
    /// The user went to another byte or selected some.
    moved,
    /// The user has changed some, which "write" got before.
    changed,
};

group: Group,
/// Change it with setSource() or setBytes().
source: ?Source = null,
/// So many bytes are in a row. If null as many as there is room for, which are 1, 2, 4, 8 and so on. Call
/// group.widget.relayout() after changing this or the next one.
bytes_per_row: ?u16 = null,
/// If the characters are beside the numbers.
shows_text: bool = true,
/// Nothing can be changed, also if the source has a "write".
read_only: bool = false,
/// How many bytes in a row, and how many rows, it should have room for. See Widget.measure.
wanted_columns: u16 = 16,
wanted_rows: u16 = 16,
/// Why it called back.
reason: Reason = .moved,
/// The byte where the user is. See setCursor() and select().
cursor: u64 = 0,
/// The other end of what is selected. The bytes at both ends are part of it.
mark: u64 = 0,
/// The user is in the characters, and not in the numbers.
in_text: bool = false,
/// The first digit of the byte is typed already.
second_digit: bool = false,
bar: *Scrollbar,
/// How many are in a row now.
columns: u64 = 16,
/// A byte of the first row that is seen. It stays there if the number of columns changes.
anchor: u64 = 0,
/// Whole rows that can be seen.
full_rows: u64 = 1,
/// Scroll to the cursor in the next layout.
wants_cursor: bool = false,
/// Set in it.
sizes: Sizes = .{},
bytes: []const u8 = &.{},
/// What is drawn.
buffer: std.ArrayList(u8) = .empty,
/// Parts of a row that a smooth wheel has turned.
turned: f64 = 0,
/// While the mouse selects: what was selected before.
before: ?[2]u64 = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*HexView {
    const v = try app.gpa.create(HexView);
    v.* = .{ .group = .init(&vtable, rect, label), .bar = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    v.bar = try .create(.vertical, &v.group, .{});
    v.bar.slider.widget.flags.invisible = true;
    v.bar.slider.widget.setCallback(barMoved, v);
    try parent.add(w);
    return v;
}

fn from(w: *Widget) *HexView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.buffer.deinit(app.gpa);
    v.group.deinit();
    app.gpa.destroy(v);
}

/// The context has to live as long as the view, or until there is another one. Begins at the first byte.
pub fn setSource(v: *HexView, source: ?Source) void {
    v.source = source;
    v.cursor = 0;
    v.mark = 0;
    v.anchor = 0;
    v.changed();
}

/// Shows bytes in memory, which are not copied. The user cannot change them; that needs a source.
pub fn setBytes(v: *HexView, bytes: []const u8) void {
    v.bytes = bytes;
    v.setSource(.{ .context = v, .vtable = &.{ .size = ownSize, .read = ownRead } });
}

fn ownSize(context: *anyopaque) u64 {
    return @as(*HexView, @ptrCast(@alignCast(context))).bytes.len;
}
fn ownRead(context: *anyopaque, at: u64, to: []u8) Error!usize {
    const v: *HexView = @ptrCast(@alignCast(context));
    @memcpy(to, v.bytes[@intCast(at)..][0..to.len]);
    return to.len;
}

/// Tell it when the program has changed bytes, or there are more or less of them.
pub fn changed(v: *HexView) void {
    v.second_digit = false;
    const last = v.size() -| 1;
    v.cursor = @min(v.cursor, last);
    v.mark = @min(v.mark, last);
    v.group.widget.relayout();
    v.group.widget.redraw();
}

fn size(v: *const HexView) u64 {
    const s = v.source orelse return 0;
    return s.vtable.size(s.context);
}

/// Fills `to` as far as possible. There must be that many bytes.
fn read(v: *const HexView, at: u64, to: []u8) Error!usize {
    const s = v.source orelse return 0;
    if (to.len == 0) return 0;
    return @min(to.len, try s.vtable.read(s.context, at, to));
}

/// If the user can change something.
pub fn canChange(v: *const HexView) bool {
    const s = v.source orelse return false;
    return !v.read_only and s.vtable.write != null;
}

/// The first byte that is selected and the one after the last. At least the one at the cursor is, unless there are none at all.
pub fn selected(v: *const HexView) [2]u64 {
    if (v.size() == 0) return .{ 0, 0 };
    return .{ @min(v.cursor, v.mark), @max(v.cursor, v.mark) + 1 };
}

/// Goes there and shows it. Does not call back.
pub fn setCursor(v: *HexView, at: u64) void {
    _ = v.moveTo(at, false);
}

/// Selects the bytes from `start` up to the one before `end`, and shows them. Does not call back.
pub fn select(v: *HexView, start: u64, end: u64) void {
    _ = v.moveTo(end -| 1, false);
    _ = v.moveTo(start, true);
}

/// True if something is different.
fn moveTo(v: *HexView, at: u64, extends: bool) bool {
    const to = @min(at, v.size() -| 1);
    const mark = if (extends) v.mark else to;
    v.wants_cursor = true;
    v.group.widget.relayout();
    if (to == v.cursor and mark == v.mark and !v.second_digit) return false;
    v.cursor = to;
    v.mark = mark;
    v.second_digit = false;
    v.group.widget.redraw();
    return true;
}

/// Where these bytes are the next time, at or after `from`. This reads everything up to there, and ends without having found
/// them at a byte that cannot be read.
pub fn find(v: *const HexView, needle: []const u8, start: u64) Error!?u64 {
    const all = v.size();
    if (needle.len == 0) return null;
    const room = try app.gpa.alloc(u8, (64 << 10) + needle.len);
    defer app.gpa.free(room);
    var at = start;
    while (at < all and needle.len <= all - at) {
        const wanted: usize = @intCast(@min(room.len, all - at));
        const n = try v.read(at, room[0..wanted]);
        if (std.mem.indexOf(u8, room[0..n], needle)) |i| return at + i;
        if (n < wanted) return null;
        // One may begin in here and end behind it.
        at += n - needle.len + 1;
    }
    return null;
}

// Copy and paste

/// What is selected, as numbers or as characters, whichever the user is in. Does nothing if that is more than max_copied.
pub fn copy(v: *const HexView, to: Clipboard) app.Error!void {
    const start, const end = v.selected();
    if (start == end or max_copied < end - start) return;
    const bytes = try app.gpa.alloc(u8, @intCast(end - start));
    defer app.gpa.free(bytes);
    if (try v.read(start, bytes) < bytes.len) return;
    if (v.in_text) {
        for (bytes) |*b| b.* = character(b.*);
        return app.copy(bytes, to);
    }
    const text = try app.gpa.alloc(u8, 3 * bytes.len);
    defer app.gpa.free(text);
    for (bytes, 0..) |b, i| text[3 * i ..][0..3].* = digitsOf(b) ++ [1]u8{' '};
    try app.copy(text[0 .. text.len - 1], to);
}

fn character(b: u8) u8 {
    return if (std.ascii.isPrint(b)) b else '.';
}

fn digitsOf(b: u8) [2]u8 {
    return std.fmt.bytesToHex([1]u8{b}, .lower);
}

/// Replaces bytes beginning with the first one that is selected, and selects the new ones. Numbers must have two digits, with or
/// without spaces between them. This may call back, so do nothing after it.
fn paste(v: *HexView, text: []const u8) Error!void {
    if (v.in_text) return v.replace(text);
    const bytes = try app.gpa.alloc(u8, text.len / 2 + 1);
    defer app.gpa.free(bytes);
    var n: usize = 0;
    var high: ?u8 = null;
    for (text) |c| {
        if (std.ascii.isWhitespace(c)) {
            if (high != null) return;
            continue;
        }
        const digit = std.fmt.charToDigit(c, 16) catch return;
        if (high) |h| {
            bytes[n] = h << 4 | digit;
            n += 1;
            high = null;
        } else high = digit;
    }
    if (high == null) try v.replace(bytes[0..n]);
}

fn replace(v: *HexView, bytes: []const u8) Error!void {
    const start = v.selected()[0];
    const n: usize = @intCast(@min(bytes.len, v.size() - start));
    if (n == 0 or !try v.write(start, bytes[0..n])) return;
    v.select(start, start + n);
    v.tell(.changed);
}

fn write(v: *HexView, at: u64, bytes: []const u8) Error!bool {
    if (!v.canChange()) return false;
    const s = v.source.?;
    if (!try s.vtable.write.?(s.context, at, bytes)) return false;
    v.group.widget.redraw();
    return true;
}

/// This may call back, so do nothing after it.
fn tell(v: *HexView, reason: Reason) void {
    v.reason = reason;
    v.group.widget.tellChange();
}

// Places. They are counted in characters from the left.

const Sizes = struct {
    character: f32 = 1,
    ascent: f32 = 0,
    line: i32 = 1,
    pad: i32 = 0,
    address: i32 = 8,

    /// Of the number of a byte.
    pub fn number(s: Sizes, i: u64) i32 {
        const n: i32 = @intCast(i);
        return s.address + 2 + 3 * n + @divTrunc(n, 8);
    }
    /// Of the character.
    pub fn text(s: Sizes, columns: u64, i: u64) i32 {
        return s.number(columns - 1) + 4 + @as(i32, @intCast(i));
    }
    pub fn place(s: Sizes, characters: i32) i32 {
        return s.pad + @as(i32, @intFromFloat(@round(s.character * @as(f32, @floatFromInt(characters)))));
    }
    /// Of a whole row.
    fn width(s: Sizes, columns: u64, shows_text: bool) i32 {
        return s.place(if (shows_text) s.text(columns, columns) else s.number(columns - 1) + 2) + s.pad;
    }
};

fn sizesNow(v: *const HexView) Error!Sizes {
    const style = v.group.widget.style;
    const font = style.get(.text_font);
    const height = style.get(.text_size);
    const m = try app.fonts.metrics(font, height);
    const each = try app.fonts.advance(font, height, '0');
    const last = v.size() -| 1;
    return .{
        .character = each,
        .ascent = @ceil(m.ascent),
        .line = @max(1, @as(i32, @intFromFloat(@ceil(m.ascent) + @ceil(m.descent) + @round(style.get(.leading))))),
        .pad = @intFromFloat(@ceil(each / 2)),
        .address = @max(8, @divTrunc(64 - @as(i32, @clz(last)) + 3, 4)),
    };
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const s = try v.sizesNow();
    const box = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const columns: u64 = v.bytes_per_row orelse v.wanted_columns;
    return .{
        .w = s.width(@max(1, columns), v.shows_text) + Scrollbar.thickness + 1000 - box.w,
        .h = s.line * @max(1, v.wanted_rows) + 1000 - box.h,
    };
}

fn columnsIn(v: *const HexView, s: Sizes, width: i32) u64 {
    if (v.bytes_per_row) |n| return @max(1, n);
    var n: u64 = 1;
    while (n < 4096 and s.width(2 * n, v.shows_text) <= width) n *= 2;
    return n;
}

fn rowsOf(v: *const HexView, columns: u64) u64 {
    return std.math.divCeil(u64, v.size(), columns) catch unreachable;
}

/// Where the rows are, without the scrollbar.
fn view(v: *const HexView) Rectangle {
    const w = &v.group.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    if (!v.bar.slider.widget.visible()) return r;
    return Widget.placedIn(.init(r.x, r.y, @max(0, r.w - Scrollbar.thickness), r.h), r);
}

/// The first row that is seen.
pub fn topRow(v: *const HexView) u64 {
    return @min(v.anchor / v.columns, v.rowsOf(v.columns) -| v.full_rows);
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    try Widget.layoutDefault(w);
    const s = try v.sizesNow();
    v.sizes = s;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const old = .{ v.columns, v.topRow() };
    v.full_rows = @intCast(@max(1, @divTrunc(r.h, s.line)));
    v.columns = v.columnsIn(s, r.w);
    const scrolls = v.full_rows < v.rowsOf(v.columns);
    // With less columns there are not less rows, so it is needed then, too.
    if (scrolls) v.columns = v.columnsIn(s, r.w - Scrollbar.thickness);
    const bar = &v.bar.slider.widget;
    if (bar.visible() != scrolls) {
        bar.flags.invisible = !scrolls;
        if (!scrolls) app.forget(bar);
        w.redraw();
    }
    if (v.wants_cursor) {
        v.wants_cursor = false;
        const at = v.cursor / v.columns;
        const top = v.topRow();
        const new = @min(@max(top, (at + 1) -| v.full_rows), at);
        if (new != top) v.anchor = new * v.columns;
    }
    bar.resize(Widget.placedIn(.init(r.right() - Scrollbar.thickness, r.y, Scrollbar.thickness, r.h), r));
    v.bar.set(@floatFromInt(v.topRow()), @floatFromInt(v.full_rows), @floatFromInt(v.rowsOf(v.columns)));
    if (old[0] != v.columns or old[1] != v.topRow()) w.redraw();
    try v.group.layoutChildren();
}

fn barMoved(_: *Widget, data: ?*anyopaque) void {
    const v: *HexView = @ptrCast(@alignCast(data.?));
    v.scrollTo(@intFromFloat(@max(0, v.bar.value())));
}

/// Puts this row at the top, as far as possible.
pub fn scrollTo(v: *HexView, row: u64) void {
    const to = @min(row, v.rowsOf(v.columns) -| v.full_rows);
    if (to == v.topRow()) return;
    v.anchor = to * v.columns;
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// False at the end.
fn scrollBy(v: *HexView, rows: i64) bool {
    const old = v.topRow();
    v.scrollTo(if (rows < 0) old -| @abs(rows) else old +| @abs(rows));
    return v.topRow() != old;
}

/// The mouse is at the characters.
fn isMouseInText(v: *const HexView) bool {
    const s = v.sizes;
    return v.shows_text and v.view().x + s.place(s.text(v.columns, 0) - 1) <= app.current.x;
}

/// The byte there, or the nearest one.
fn byteAtMouse(v: *const HexView) u64 {
    const r = v.view();
    const s = v.sizes;
    const y = @divFloor(app.current.y - r.y, s.line);
    const top = v.topRow();
    const row = if (y < 0) top -| @abs(y) else top + @abs(y);
    const x = app.current.x - r.x;
    var i: u64 = 0;
    while (i + 1 < v.columns) : (i += 1) {
        // The middle between this one and the next.
        const end = if (v.in_text) s.place(s.text(v.columns, i + 1)) else @divTrunc(s.place(s.number(i) + 2) + s.place(s.number(i + 1)), 2);
        if (x < end) break;
    }
    return @min(row * v.columns + i, v.size() -| 1);
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(v: *HexView, e: Event) app.Error!bool {
    const w = &v.group.widget;
    const bar = &v.bar.slider.widget;
    const at_bar = bar.visible() and Widget.eventInside(bar.rect);
    switch (e) {
        .focus, .unfocus => {
            v.second_digit = false;
            w.redraw();
            return true;
        },
        .focus_change => return true,
        .enter, .move => {
            if (at_bar and bar.send(e)) return true;
            return Widget.handleDefault(w, e);
        },
        .push => {
            if (w.isPushed()) return true;
            if (at_bar) return bar.send(e);
            if (app.current.button != .left) return false;
            if (v.size() == 0) return true;
            v.before = .{ v.cursor, v.mark };
            v.in_text = v.isMouseInText();
            w.redraw();
            if (v.moveTo(v.byteAtMouse(), app.current.modifiers.shift)) v.tell(.moved);
            return true;
        },
        .drag => {
            if (v.before == null) return true;
            const r = v.view();
            const outside = app.current.y < r.y or r.bottom() <= app.current.y;
            if (outside and !w.hasTimeout()) try w.addTimeout(0.05);
            if (app.current.is_click) return true;
            if (v.moveTo(v.byteAtMouse(), true)) v.tell(.moved);
            return true;
        },
        // Goes on at the top or bottom, as the byte at the mouse is another one now.
        .timeout => {
            if (v.before == null or !w.isPushed()) return true;
            return v.handleEvent(.drag);
        },
        .release => {
            if (w.isPushed()) return true;
            w.removeTimeout();
            if (v.before == null) return true;
            v.before = null;
            if (v.cursor != v.mark) try v.copy(.primary);
            return true;
        },
        .cancel => {
            const old = v.before orelse return false;
            v.before = null;
            w.removeTimeout();
            _ = v.moveTo(old[1], false);
            _ = v.moveTo(old[0], true);
            v.tell(.moved);
            return true;
        },
        .hide => {
            v.before = null;
            w.removeTimeout();
            return Group.handleWidget(w, e);
        },
        .mouse_wheel => {
            const all = v.turned + app.current.dy * Scrollbar.wheel_lines;
            const whole = @trunc(all);
            v.turned = all - whole;
            return whole == 0 and app.current.dy != 0 or v.scrollBy(@intFromFloat(std.math.clamp(whole, -1e9, 1e9)));
        },
        .key => return v.handleKey(),
        .paste => {
            if (!v.canChange()) return false;
            // The callback may ask for other text.
            const text = try app.gpa.dupe(u8, app.current.text);
            defer app.gpa.free(text);
            try v.paste(text);
            return true;
        },
        .composing => {
            w.redraw();
            return v.in_text and v.canChange();
        },
        else => return Widget.handleDefault(w, e),
    }
}

/// This may call back, so do nothing after it.
fn handleKey(v: *HexView) app.Error!bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    if (m.ctrl) if (app.current.letter()) |c| switch (std.ascii.toLower(c)) {
        'a' => {
            const old = .{ v.cursor, v.mark };
            v.mark = v.size() -| 1;
            v.cursor = 0;
            v.second_digit = false;
            v.group.widget.redraw();
            if (old[0] != v.cursor or old[1] != v.mark) v.tell(.moved);
            return true;
        },
        'c' => {
            try v.copy(.clipboard);
            return true;
        },
        'v' => {
            if (!v.canChange()) return false;
            app.paste(&v.group.widget, .clipboard);
            return true;
        },
        else => return false,
    };
    const at = v.cursor;
    const last = v.size() -| 1;
    const row = at - at % v.columns;
    const page = v.columns * @max(1, v.full_rows - 1);
    const to = switch (app.current.key) {
        // The numbers go from left to right in every language.
        .left => at -| 1,
        .right => at + 1,
        .up => if (at < v.columns) at else at - v.columns,
        .down => if (last - at < v.columns) at else at + v.columns,
        .page_up => if (at < page) at % v.columns else at - page,
        .page_down => if (last - at < page) last else at + page,
        .home => if (m.ctrl) 0 else row,
        .end => if (m.ctrl) last else row + v.columns - 1,
        .backspace => back: {
            if (!v.canChange()) return false;
            break :back if (v.second_digit) at else at -| 1;
        },
        .f6 => {
            if (!v.shows_text) return false;
            v.in_text = !v.in_text;
            v.second_digit = false;
            v.group.widget.redraw();
            return true;
        },
        else => return if (m.ctrl) false else v.typed(app.current.text),
    };
    const extends = m.shift and app.current.key != .backspace;
    if (v.moveTo(to, extends)) v.tell(.moved);
    return true;
}

fn typed(v: *HexView, text: []const u8) Error!bool {
    if (!v.canChange() or v.size() == 0 or text.len == 0 or std.ascii.isControl(text[0])) return false;
    const at = v.selected()[0];
    if (v.in_text) {
        const n: usize = @intCast(@min(text.len, v.size() - at));
        // The text of the event may be gone after it.
        if (!try v.write(at, text[0..n])) return true;
        _ = v.moveTo(at + n, false);
        v.tell(.changed);
        return true;
    }
    if (text.len != 1) return false;
    const digit = std.fmt.charToDigit(text[0], 16) catch return false;
    var byte: [1]u8 = undefined;
    if (try v.read(at, &byte) == 0) return true;
    const second = v.second_digit;
    byte[0] = if (second) (byte[0] & 0xf0) | digit else digit << 4 | (byte[0] & 0x0f);
    if (!try v.write(at, &byte)) return true;
    _ = v.moveTo(if (second) at + 1 else at, false);
    v.second_digit = !second;
    v.tell(.changed);
    return true;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    const bar = &v.bar.slider.widget;
    if (w.damage.own()) {
        try w.drawBox(c);
        const r = v.view();
        try c.pushClip(r);
        defer c.popClip();
        c.color = w.style.get(.color);
        c.fillRect(r);
        try v.drawRows(c, r);
        bar.damage = .{ .all = true, .expose = true };
    }
    if (bar.visible() and bar.damage.any()) try Group.drawChild(bar, c);
}

fn drawRows(v: *HexView, c: *Canvas, r: Rectangle) Error!void {
    const w = &v.group.widget;
    const s = v.sizes;
    const all = v.size();
    const columns: usize = @intCast(v.columns);
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const start = v.topRow() * v.columns;
    // Also the one that is only seen in part.
    const rows: u64 = @intCast(@divTrunc(@max(0, r.h) + s.line - 1, s.line));
    const n: usize = @intCast(@min(rows * v.columns, all - @min(start, all)));
    try v.buffer.resize(app.gpa, n);
    var done = try v.read(start, v.buffer.items);
    const back = w.style.get(.color);
    const ink = if (w.reallyActive()) w.style.get(.text_color) else w.style.get(.text_color).lerp(back, 0.5);
    var at: usize = 0;
    var y = r.y;
    while (at < n) : ({
        at += columns;
        y += s.line;
    }) {
        const bytes = v.buffer.items[at..@min(n, at + columns)];
        // Something that cannot be read ends in this row or in an earlier one, so ask again.
        if (done <= at) done = at + try v.read(start + at, bytes);
        const known = @min(bytes.len, done -| at);
        try v.drawRow(c, r.x, y, start + at, bytes, known, ink, back);
    }
    if (v.in_text and v.canChange() and start <= v.cursor and v.cursor < start + n) try v.drawComposed(c, r, start, ink, back);
}

fn drawRow(v: *HexView, c: *Canvas, left: i32, y: i32, first: u64, bytes: []const u8, known: usize, ink: Color, back: Color) Error!void {
    const w = &v.group.widget;
    const s = v.sizes;
    const base = @as(f32, @floatFromInt(y)) + s.ascent;
    const chosen = v.selected();
    const strong = w.style.get(.selection_color);
    const has_focus = w.isFocused();

    var address: [16]u8 = undefined;
    c.color = ink.lerp(back, 0.45);
    const name = std.fmt.bufPrint(&address, "{x:0>[1]}", .{ first, @as(usize, @intCast(s.address)) }) catch unreachable;
    try c.drawText(name, @floatFromInt(left + s.place(0)), base);

    for ([_]bool{ false, true }) |is_text| {
        if (is_text and !v.shows_text) continue;
        const is_here = is_text == v.in_text and has_focus;
        for (bytes, 0..) |b, i| {
            const at = first + i;
            const is_chosen = v.isBehind(at, chosen);
            const cell = if (is_text) s.text(v.columns, i) else s.number(i);
            const x = left + s.place(cell);
            const wide = left + s.place(cell + @as(i32, if (is_text) 1 else 2)) - x;
            const color: ?Color = if (is_chosen) (if (is_here) strong else strong.lerp(back, 0.7)) else v.colorOf(at);
            if (color) |behind| {
                // Without gaps between bytes that belong together.
                const joins = i + 1 < bytes.len and if (is_chosen) v.isBehind(at + 1, chosen) else !v.isBehind(at + 1, chosen) and v.colorOf(at + 1) == behind;
                const end = if (!joins or is_text) x + wide else left + s.place(s.number(i + 1));
                c.color = behind;
                c.fillRect(.init(x, y, end - x, s.line));
            }
            const text = if (known <= i) "??".* else if (is_text) [2]u8{ character(b), ' ' } else digitsOf(b);
            // Zeros and what is no character are paler, so that the rest is easier to see.
            const is_pale = known <= i or if (is_text) !std.ascii.isPrint(b) else b == 0;
            const front = if (is_chosen and is_here) w.style.get(.selection_text_color) else ink;
            c.color = if (is_pale) front.lerp(color orelse back, 0.5) else front;
            try c.drawText(if (is_text) text[0..1] else &text, @floatFromInt(x), base);
            if (at != v.cursor or !is_here) continue;
            const cursor: Rectangle = .init(x, y, wide, s.line);
            if (v.cursor != v.mark) c.focusRect(cursor);
            if (v.second_digit) {
                const thick = @max(1, @divTrunc(s.line, 8));
                const half = @divTrunc(wide, 2);
                c.color = front;
                c.fillRect(.init(x + half, y + s.line - thick, wide - half, thick));
            }
        }
    }
}

fn isBehind(_: *const HexView, at: u64, range: [2]u64) bool {
    return range[0] <= at and at < range[1];
}

fn colorOf(v: *const HexView, at: u64) ?Color {
    const s = v.source orelse return null;
    return (s.vtable.color orelse return null)(s.context, at);
}

/// Over the characters that it will replace.
fn drawComposed(v: *HexView, c: *Canvas, r: Rectangle, start: u64, ink: Color, back: Color) Error!void {
    const w = &v.group.widget;
    const s = v.sizes;
    const at = v.selected()[0];
    if (at < start) return;
    const x = r.x + s.place(s.text(v.columns, at % v.columns));
    const y = r.y + @as(i32, @intCast((at - start) / v.columns)) * s.line;
    app.setTextSpot(w, .init(x, y, 2, s.line));
    const composed = app.composedIn(w) orelse return;
    const wide: i32 = @intFromFloat(@ceil(try c.textWidth(composed.text)));
    c.color = back;
    c.fillRect(.init(x, y, wide, s.line));
    c.color = ink;
    try c.drawTextLine(composed.text, @floatFromInt(x), @as(f32, @floatFromInt(y)) + s.ascent);
    c.fillRect(.init(x, y + s.line - 1, wide, 1));
}
