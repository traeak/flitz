// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for several short texts, such as names or keywords. Each gets a box with a cross that removes it. Enter or a
//! comma ends one, and so does going to another widget. They go on in further lines if there is no room.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const TagInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };
pub var input_style: Style = .{ .parent = &Style.default, .box = &boxes.flat.symbol };

group: Group,
/// For what is typed now. Its `columns` say how wide all of it wants to be, and it can have Suggestions.
input: *Input,
/// Change them with add(), remove() and clear().
tags: std.ArrayList([]u8) = .empty,
/// Any of these characters ends one.
separators: []const u8 = ",;",
/// What may not be added stays in the field. Null is for everything.
accepts: ?Filter = null,
/// How many there can be.
most: usize = std.math.maxInt(usize),
/// The one that was chosen with the keys or the mouse. The backspace and delete keys remove it.
current: ?usize = null,
/// Whose cross is below the mouse, or was pushed.
hovered: ?usize = null,
pushed: ?usize = null,
/// Where they are on the screen.
places: std.ArrayList(Rectangle) = .empty,
/// How many there were at the last layout.
lines: i32 = 1,
/// The field was to call back when the user leaves it.
is_waiting: bool = false,

pub const Filter = struct { function: *const fn (text: []const u8, data: ?*anyopaque) bool, data: ?*anyopaque = null };

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .layout = layout, .measure = measure, .destroy = destroy, .prefers_focus = true };
const field_vtable: Widget.VTable = v: {
    var v = Input.vtable;
    v.handle = handleField;
    break :v v;
};

/// The label goes to the left of it. Calls back when the user has added or removed something.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*TagInput {
    const t = try app.gpa.create(TagInput);
    t.* = .{ .group = .init(&vtable, rect, label), .input = undefined };
    const w = &t.group.widget;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_left = true, .tab_to_focus = true };
    errdefer w.destroy();
    t.group.resizable = .none;
    const i: *Input = try .create(&t.group, .{}, "");
    i.widget.vtable = &field_vtable;
    i.widget.style = &input_style;
    i.widget.when = .{ .changed = true };
    i.widget.setCallback(typed, t);
    i.columns = 30;
    t.input = i;
    try parent.add(w);
    return t;
}

fn from(w: *Widget) *TagInput {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const t = from(w);
    for (t.tags.items) |tag| app.gpa.free(tag);
    t.tags.deinit(app.gpa);
    t.places.deinit(app.gpa);
    t.group.deinit();
    app.gpa.destroy(t);
}

// The tags

pub fn find(t: *const TagInput, text: []const u8) ?usize {
    return for (t.tags.items, 0..) |tag, i| {
        if (std.mem.eql(u8, tag, text)) break i;
    } else null;
}

/// At the end. Copies it, and does not call back. False if it is there already, or not accepted.
pub fn add(t: *TagInput, text: []const u8) Error!bool {
    if (t.find(text) != null or !t.isAccepted(text)) return false;
    try t.tags.ensureUnusedCapacity(app.gpa, 1);
    t.tags.appendAssumeCapacity(try app.gpa.dupe(u8, text));
    t.changed();
    return true;
}

fn isAccepted(t: *const TagInput, text: []const u8) bool {
    if (text.len == 0 or t.most <= t.tags.items.len) return false;
    return if (t.accepts) |f| f.function(text, f.data) else true;
}

/// Does not call back.
pub fn remove(t: *TagInput, index: usize) void {
    app.gpa.free(t.tags.orderedRemove(index));
    if (t.current) |i| if (index <= i) {
        // The one before it, so that they can be removed one after the other.
        t.current = if (0 < i) i - 1 else null;
    };
    t.changed();
}

/// Does not call back. What is being typed stays.
pub fn clear(t: *TagInput) void {
    for (t.tags.items) |tag| app.gpa.free(tag);
    t.tags.clearRetainingCapacity();
    t.current = null;
    t.changed();
}

fn changed(t: *TagInput) void {
    t.hovered = null;
    t.pushed = null;
    // These are for the old ones, and another click may come before the next layout.
    t.places.clearRetainingCapacity();
    t.group.widget.relayout();
}

/// Adds what is being typed. This happens by itself when the user goes to another widget. False if it was not accepted
/// and is still there. This may call back, so do nothing after it.
pub fn finish(t: *TagInput) Error!bool {
    return t.take(true);
}

/// Adds the texts that are in the field, and the last one only if that is over.
fn take(t: *TagInput, is_over: bool) Error!bool {
    const i = t.input;
    const all = try app.gpa.dupe(u8, i.text());
    defer app.gpa.free(all);
    var rest: std.ArrayList(u8) = .empty;
    defer rest.deinit(app.gpa);
    var has_new = false;
    var start: usize = 0;
    while (start <= all.len) {
        const end, const next = t.partEnd(all, start);
        const part = all[start..end];
        start = next;
        const text = std.mem.trim(u8, part, " \t\r\n");
        const is_last = all.len < next;
        if (is_last and !is_over) {
            if (0 < rest.items.len and 0 < text.len) try rest.appendSlice(app.gpa, ", ");
            // A space at the end is kept, or it could never be typed. One at the beginning, such as after a comma, would
            // only be in the way of suggestions.
            try rest.appendSlice(app.gpa, std.mem.trimStart(u8, part, " \t\r\n"));
        } else if (try t.add(text)) {
            has_new = true;
        } else if (0 < text.len and t.find(text) == null) {
            if (0 < rest.items.len) try rest.appendSlice(app.gpa, ", ");
            try rest.appendSlice(app.gpa, text);
        }
    }
    if (!std.mem.eql(u8, all, rest.items)) try i.setText(rest.items);
    const is_empty = rest.items.len == 0;
    // Setting the text has cancelled this.
    t.is_waiting = false;
    if (!is_empty) t.wait();
    if (has_new) t.notify();
    return is_empty;
}

/// Where the part that begins here ends, and the next one begins. That is behind the end if there is none.
fn partEnd(t: *const TagInput, text: []const u8, start: usize) [2]usize {
    var i = start;
    while (i < text.len) {
        const next = @min(text.len, i + (std.unicode.utf8ByteSequenceLength(text[i]) catch 1));
        if (std.mem.find(u8, t.separators, text[i..next]) != null) return .{ i, next };
        i = next;
    }
    return .{ text.len, text.len + 1 };
}

/// Adds what is there when the user leaves the field or closes the window.
fn wait(t: *TagInput) void {
    t.is_waiting = t.input.widget.isFocused();
    if (t.is_waiting) app.setPendingCallback(&t.input.widget);
}

/// This may call back, so do nothing after it.
fn notify(t: *TagInput) void {
    const w = &t.group.widget;
    w.flags.changed = true;
    if (@as(u8, @bitCast(w.when)) != 0) w.doCallback();
}

/// The text in the field is another one, or it has lost the focus.
fn typed(w: *Widget, data: ?*anyopaque) void {
    const t: *TagInput = @ptrCast(@alignCast(data.?));
    // The user has gone to another program, and may come back.
    if (app.focus() == null) return;
    const was_chosen = if (t.input.suggestions) |s| s.was_chosen else false;
    // It still has the focus when the window is closed.
    const is_left = t.is_waiting and !app.isCallbackPending(w);
    const is_over = !w.isFocused() or was_chosen or is_left;
    if (!is_over) t.setCurrent(null);
    _ = t.take(is_over) catch |err| app.fail(err);
}

// Places

const Flow = struct { lines: i32, line_height: i32, gap: i32, field: Rectangle };

fn boxSize(t: *const TagInput) Widget.Size {
    const w = &t.group.widget;
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = 1000 - inside.w, .h = 1000 - inside.h };
}

fn textWidth(w: *const Widget, text: []const u8) Error!i32 {
    return @intFromFloat(@ceil(try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), text)));
}

/// Of the text and the cross.
fn padding(w: *const Widget) i32 {
    return w.scaled(5);
}
fn crossSize(w: *const Widget) i32 {
    return @intFromFloat(@round(0.55 * w.style.get(.text_size)));
}

/// Where everything goes if there is so much room, from the left and the top. Keeps the places if told to.
fn flow(t: *TagInput, width: i32, keeps: bool) Error!Flow {
    const w = &t.group.widget;
    // As high as another field if there is one line. Its padding is enough for the box around it, too.
    const h = @max(1, (try t.input.widget.measure()).h - t.boxSize().h);
    const gap = w.scaled(2);
    if (keeps) {
        t.places.clearRetainingCapacity();
        try t.places.ensureTotalCapacity(app.gpa, t.tags.items.len);
    }
    var x: i32 = 0;
    var line: i32 = 0;
    for (t.tags.items) |tag| {
        const size = @min(@max(1, width), try textWidth(w, tag) + crossSize(w) + 3 * padding(w));
        if (0 < x and width < x + size) {
            x = 0;
            line += 1;
        }
        if (keeps) t.places.appendAssumeCapacity(.init(x, line * (h + gap), size, h));
        x += size + gap;
    }
    // Some letters should be seen at once.
    if (0 < x and width < x + try textWidth(w, "nnnnnnnn")) {
        x = 0;
        line += 1;
    }
    return .{ .lines = line + 1, .line_height = h, .gap = gap, .field = .init(x, line * (h + gap), @max(0, width - x), h) };
}

/// How high it has to be follows from how wide it is now.
fn measure(w: *const Widget) Error!Widget.Size {
    const t = from(@constCast(w));
    const wide = (try t.input.widget.measure()).w;
    const box = t.boxSize();
    const f = try t.flow((if (0 < w.rect.w) w.rect.w else wide) - box.w, false);
    return .{ .w = wide, .h = f.lines * (f.line_height + f.gap) - f.gap + box.h };
}

fn layout(w: *Widget) Error!void {
    const t = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const f = try t.flow(r.w, true);
    // If it is not high enough the end can be seen.
    const up = @max(0, f.field.bottom() - r.h);
    for (t.places.items) |*p| p.* = Widget.placedIn(p.moved(r.x, r.y - up), r);
    t.input.widget.resize(Widget.placedIn(f.field.moved(r.x, r.y - up), r));
    if (f.lines != t.lines) {
        t.lines = f.lines;
        // It wants another height now, which cannot be told in the middle of a layout.
        try w.addTimeout(0);
    }
    w.redraw();
    try t.group.layoutChildren();
}

/// Where a click removes it. Larger than what is drawn.
fn crossOf(t: *const TagInput, index: usize) Rectangle {
    const w = &t.group.widget;
    const p = t.places.items[index];
    const size = @min(p.w, crossSize(w) + 2 * padding(w));
    return Widget.placedIn(.init(p.right() - size, p.y, size, p.h), p);
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const t = from(w);
    w.flags.highlight = false;
    const all = w.damage.own();
    if (all) {
        try w.drawBox(c);
        try c.pushClip(w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h)));
        defer c.popClip();
        for (0..t.places.items.len) |i| try t.drawTag(c, i);
    }
    const i = &t.input.widget;
    if (all) i.damage = .{ .all = true, .expose = true };
    if (i.damage.any()) try Group.drawChild(i, c);
}

fn drawTag(t: *const TagInput, c: *Canvas, index: usize) Error!void {
    const w = &t.group.widget;
    const r = t.places.items[index];
    const back = w.style.get(.color);
    const is_current = index == t.current;
    const fill = if (is_current) w.style.get(.selection_color) else back.lerp(w.style.get(.text_color), 0.12);
    var ink = if (is_current) w.style.get(.selection_text_color).contrast(fill) else w.style.get(.text_color);
    if (w.flags.inactive_r) ink = ink.lerp(back, 0.5);
    c.color = fill;
    c.fillRect(r);
    const cross = t.crossOf(index);
    if (index == t.hovered) {
        c.color = fill.lerp(ink, 0.2);
        c.fillRect(cross);
    }
    c.color = ink;
    {
        const pad = padding(w);
        const room = Widget.placedIn(.init(r.x + pad, r.y, r.w - pad - cross.w, r.h), r);
        try c.pushClip(room);
        defer c.popClip();
        c.font = w.style.get(.text_font);
        c.size = w.style.get(.text_size);
        const m = try app.fonts.metrics(c.font, c.size);
        const text = t.tags.items[index];
        // One that is too long loses its end.
        const x = if (app.right_to_left) @max(room.x, room.right() - try textWidth(w, text)) else room.x;
        const y = @as(f32, @floatFromInt(r.y)) + (@as(f32, @floatFromInt(r.h)) - m.ascent - m.descent) / 2 + m.ascent;
        try c.drawTextLine(text, @floatFromInt(x), @round(y));
    }
    const saved = c.line;
    defer c.line = saved;
    c.line = .{ .width = @max(1, w.style.get(.text_size) / 9) };
    const size: f32 = @floatFromInt(crossSize(w));
    const x = @as(f32, @floatFromInt(cross.x)) + (@as(f32, @floatFromInt(cross.w)) - size) / 2;
    const y = @as(f32, @floatFromInt(cross.y)) + (@as(f32, @floatFromInt(cross.h)) - size) / 2;
    for ([_][4]f32{ .{ x, y, x + size, y + size }, .{ x, y + size, x + size, y } }) |p| {
        try c.addVertex(p[0], p[1]);
        try c.addVertex(p[2], p[3]);
        try c.strokePath();
    }
}

// Events

fn setCurrent(t: *TagInput, to: ?usize) void {
    if (t.current == to) return;
    t.current = to;
    t.group.widget.redraw();
}

fn tagAtMouse(t: *const TagInput) ?usize {
    return for (t.places.items, 0..) |p, i| {
        if (Widget.eventInside(p)) break i;
    } else null;
}

fn crossAtMouse(t: *const TagInput) ?usize {
    const i = t.tagAtMouse() orelse return null;
    return if (Widget.eventInside(t.crossOf(i))) i else null;
}

fn setHovered(t: *TagInput, to: ?usize) void {
    if (t.hovered == to) return;
    t.hovered = to;
    t.group.widget.redraw();
}

fn handle(w: *Widget, e: Event) bool {
    const t = from(w);
    switch (e) {
        .enter, .move => t.setHovered(t.crossAtMouse()),
        .leave => t.setHovered(null),
        .push => {
            t.pushed = null;
            if (!Widget.eventInside(t.input.widget.rect)) {
                _ = t.input.widget.takeFocus();
                // Leaving another field may have called back.
                if (!t.input.widget.isFocused()) return true;
                t.pushed = t.crossAtMouse();
                if (t.pushed == null) t.setCurrent(t.tagAtMouse());
                return true;
            }
            t.setCurrent(null);
        },
        .drag => {
            const at = t.crossAtMouse();
            t.setHovered(if (at == t.pushed) at else null);
            return true;
        },
        .release => {
            const i = t.pushed orelse return true;
            t.pushed = null;
            if (t.crossAtMouse() == i) {
                t.remove(i);
                t.setCurrent(null);
                t.notify();
            }
            return true;
        },
        .shortcut => if (w.reallyVisible() and w.testShortcut() and t.input.widget.takeFocus()) return true,
        .timeout => {
            w.relayout();
            return true;
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}

fn handleField(w: *Widget, e: Event) bool {
    const t = from(&w.parent.?.widget);
    // The program may have set another text.
    t.is_waiting = app.isCallbackPending(w);
    switch (e) {
        .key => if (t.handleKey() catch |err| {
            app.fail(err);
            return true;
        }) return true,
        .focus => {
            const used = Input.vtable.handle(w, e);
            // It was not added when the user went to another program.
            if (0 < t.input.text().len) {
                t.is_waiting = true;
                app.setPendingCallback(w);
            }
            return used;
        },
        .unfocus, .composing => t.setCurrent(null),
        else => {},
    }
    return Input.vtable.handle(w, e);
}

/// True if the key was for the tags. This may call back.
fn handleKey(t: *TagInput) Error!bool {
    const i = t.input;
    const m = app.current.modifiers;
    const key = app.readingKey();
    if (m.ctrl or m.alt or m.meta) return false;
    if (key == .enter or key == .keypad_enter) {
        if (i.suggestions) |s| if (s.isOpen() and s.index != null) return false;
        if (std.mem.trim(u8, i.text(), " \t").len == 0) return false;
        _ = try t.finish();
        return true;
    }
    const n = t.tags.items.len;
    const at = t.current orelse {
        // From the beginning of the text.
        if (n == 0 or m.shift or i.cursor != 0 or i.mark != 0 or (key != .left and key != .backspace)) return false;
        t.setCurrent(n - 1);
        return true;
    };
    switch (key) {
        .left => t.setCurrent(if (0 < at) at - 1 else 0),
        .right => t.setCurrent(if (at + 1 < n) at + 1 else null),
        .home => t.setCurrent(0),
        .end, .escape => t.setCurrent(null),
        .backspace, .delete => {
            t.remove(at);
            t.notify();
        },
        else => {
            // What is typed goes into the field.
            t.setCurrent(null);
            return false;
        },
    }
    return true;
}
