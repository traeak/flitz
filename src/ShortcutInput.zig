// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for a shortcut, which the user chooses by pressing it. A click, enter or space makes it wait for the keys, so that
//! the tab key and the shortcuts of the program work as usual before that.

const std = @import("std");
const app = @import("app.zig");
const event = @import("event.zig");
const label_text = @import("label_text.zig");
const Event = event.Event;
const Key = event.Key;
const Shortcut = event.Shortcut;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Symbol = @import("Symbol.zig");
const Widget = @import("Widget.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ShortcutInput = @This();

const Error = Widget.Error;

/// Change these for another language.
pub const Texts = struct {
    none: []const u8 = "None",
    waiting: []const u8 = "Press the keys",
};
pub var texts: Texts = .{};

pub var default_style: Style = .{ .parent = &Style.default };

widget: Widget,
/// Change it with setValue().
value: ?Shortcut = null,
/// Which ones can be chosen, such as only those that are not in use yet. It is asked for each one that is pressed. Another one
/// is shown in red, and the field goes on waiting.
allows: *const fn (*ShortcutInput, Shortcut) bool = isUsual,
/// How much text it should have room for, see Widget.measure.
columns: u16 = 18,
/// The next keys are for the value.
is_waiting: bool = false,
/// What is held while it waits, or what was pressed last but not allowed.
shown: Shortcut = .{ .key = .none },
/// Was chosen and is still held. What it repeats is not for the program, which may do something with it now.
taken: Key = .none,
/// The mouse is over the cross, or went down there.
cross: struct { is_below: bool = false, is_pushed: bool = false } = .{},

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// The label goes to the left of it. This calls back when the user has chosen another one, or none.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*ShortcutInput {
    const s = try app.gpa.create(ShortcutInput);
    s.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .flags = .{ .align_left = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer s.widget.destroy();
    try parent.add(&s.widget);
    return s;
}

fn from(w: *Widget) *ShortcutInput {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const s = from(w);
    w.deinit();
    app.gpa.destroy(s);
}

/// Does not call back, and does not ask `allows`.
pub fn setValue(s: *ShortcutInput, to: ?Shortcut) void {
    s.value = to;
    s.wait(false);
}

/// Those with ctrl, alt or meta, and keys that neither type something nor move the cursor, such as F5. Others would keep the
/// user from typing.
pub fn isUsual(_: *ShortcutInput, shortcut: Shortcut) bool {
    if (shortcut.ctrl or shortcut.alt or shortcut.meta) return true;
    if (shortcut.key.character() != null) return false;
    return switch (shortcut.key) {
        .print, .help, .pause => true,
        .delete => false,
        // Up to f1 there are the arrows, the keypad and the like. After it are more of its kind, and keys such as for
        // playing music.
        else => |key| @backingInt(Key.f1) <= @backingInt(key),
    };
}

fn wait(s: *ShortcutInput, on: bool) void {
    s.is_waiting = on;
    s.shown = .{ .key = .none };
    s.widget.redraw();
}

/// This may call back, so do nothing after it.
fn choose(s: *ShortcutInput, new: ?Shortcut) void {
    const is_same = std.meta.eql(s.value, new);
    s.setValue(new);
    const w = &s.widget;
    if (is_same and !w.when.not_changed) return;
    if (!w.when.changed and !w.when.release and !w.when.enter_key) {
        if (!is_same) w.flags.changed = true;
        return;
    }
    w.flags.changed = false;
    w.doCallback();
}

/// What is held after this key went down or up. The system may or may not count the key itself.
fn held(down: bool) Shortcut {
    const m = app.current.modifiers;
    var h: Shortcut = .{ .key = .none, .shift = m.shift, .ctrl = m.ctrl, .alt = m.alt, .meta = m.meta };
    switch (app.current.key) {
        .left_shift, .right_shift => h.shift = down,
        .left_ctrl, .right_ctrl => h.ctrl = down,
        .left_alt, .right_alt => h.alt = down,
        .left_meta, .right_meta => h.meta = down,
        else => {},
    }
    return h;
}

/// True if the key was used. This may call back, so do nothing after it.
fn press(s: *ShortcutInput) bool {
    const m = app.current.modifiers;
    const is_plain = !m.ctrl and !m.alt and !m.meta;
    const key = app.current.key;
    if (app.current.key_repeated and key == s.taken) return true;
    s.taken = .none;
    if (!s.is_waiting) {
        if (!is_plain or m.shift) return false;
        switch (key) {
            .enter, .keypad_enter, .space => s.wait(true),
            .backspace, .delete => s.choose(null),
            else => return false,
        }
        return true;
    }
    // Such as the enter key that made it wait.
    if (app.current.key_repeated or key == .none) return true;
    if (is_plain) switch (key) {
        // To the next widget.
        .tab => return false,
        .escape => {
            s.wait(false);
            return true;
        },
        .backspace, .delete => if (!m.shift) {
            s.choose(null);
            return true;
        },
        else => {},
    };
    s.shown = held(true);
    s.widget.redraw();
    const new = app.current.shortcut() orelse return true;
    if (s.allows(s, new)) {
        s.taken = new.key;
        s.choose(new);
    } else s.shown = new;
    return true;
}

fn inside(w: *const Widget) Rectangle {
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// Where the value can be removed.
fn crossPlace(w: *const Widget) Rectangle {
    const r = inside(w);
    const size = @min(r.w, r.h);
    return Widget.placedIn(.init(r.right() - size, r.y, size, r.h), r);
}

fn setCross(s: *ShortcutInput, is_below: bool) void {
    if (is_below == s.cross.is_below) return;
    s.cross.is_below = is_below;
    s.widget.redraw();
}

fn handle(w: *Widget, e: Event) bool {
    const s = from(w);
    const at_cross = s.value != null and crossPlace(w).contains(app.current.x, app.current.y);
    switch (e) {
        .enter, .move => s.setCross(at_cross),
        .leave => s.setCross(false),
        .push => {
            if (app.current.button != .left) return false;
            s.cross.is_pushed = at_cross;
            // Again to stop it.
            if (!at_cross) s.wait(!s.is_waiting);
            return true;
        },
        .drag => {
            s.setCross(at_cross);
            return true;
        },
        .release => {
            const is_pushed = s.cross.is_pushed;
            s.cross.is_pushed = false;
            if (is_pushed and at_cross) s.choose(null);
            return true;
        },
        .key => return s.press(),
        .key_up => {
            if (app.current.key == s.taken) s.taken = .none;
            if (!s.is_waiting) return false;
            if (s.shown.key == .none) {
                s.shown = held(false);
                w.redraw();
            }
            return true;
        },
        .shortcut => return w.reallyVisible() and w.testShortcut() and w.takeFocus(),
        .focus => {
            w.redraw();
            return true;
        },
        .unfocus, .hide, .deactivate => {
            if (e != .unfocus) s.cross = .{};
            s.taken = .none;
            s.wait(false);
        },
        else => {},
    }
    return Widget.handleDefault(w, e);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const s: *const ShortcutInput = @alignCast(@fieldParentPtr("widget", w));
    const size = w.style.get(.text_size);
    const digit = try app.fonts.width(w.style.get(.text_font), size, "0");
    const line: i32 = @max(1, @as(i32, @intFromFloat(size + w.style.get(.leading) + 0.5)));
    return w.withPadding(.{
        .w = @as(i32, @intFromFloat(@ceil(digit * @as(f32, @floatFromInt(s.columns))))) + line,
        .h = line,
    }, w.style.get(.box));
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const s = from(w);
    const flags = w.flags.without(.{ .highlight = true });
    const saved = w.flags;
    w.flags = flags;
    defer w.flags = saved;
    try w.drawBox(c);
    c.setStyle(w.style, flags);
    const r = inside(w);
    if (r.isEmpty()) return;
    try c.pushClip(r);
    defer c.popClip();
    const color = c.color;
    const faint = color.lerp(c.background, 0.5);

    var buffer: [64]u8 = undefined;
    var text: []const u8 = undefined;
    if (s.is_waiting and s.shown.key != .none) {
        text = s.shown.write(&buffer);
        c.color = .red;
    } else if (s.is_waiting) {
        const selection = w.style.get(.selection_color);
        c.color = selection;
        c.fillRect(r);
        c.color = w.style.get(.selection_text_color).contrast(selection);
        text = s.shown.writeHeld(&buffer);
        if (text.len == 0) text = texts.waiting;
    } else if (s.value) |v| {
        text = v.write(&buffer);
    } else {
        text = texts.none;
        c.color = faint;
    }
    const cross = crossPlace(w);
    const has_cross = s.value != null and !s.is_waiting and !flags.inactive_r;
    var area = r;
    if (has_cross) area = Widget.placedIn(.init(r.x, r.y, r.w - cross.w, r.h), r);
    try c.pushClip(area);
    // Not as a label, as the name of a key can be & or @.
    try label_text.drawText(c, text, .init(area.x + 3, area.y, area.w - 6, area.h), Widget.onScreen(.{ .raw_label = true, .align_left = true }));
    c.popClip();
    c.color = color;
    if (has_cross) {
        c.color = if (s.cross.is_below) color else faint;
        const size = @divTrunc(cross.w * 3, 5);
        try Symbol.shapes.get("+").?.drawTurned(c, .init(cross.x + @divTrunc(cross.w - size, 2), cross.y + @divTrunc(cross.h - size, 2), size, size), 45);
        c.color = color;
    }
    if (w.isFocused() and !s.is_waiting) try w.style.get(.box).overlay(c, .sized(w.rect.w, w.rect.h));
}
