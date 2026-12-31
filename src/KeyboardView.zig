// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The keys of a piano. The user plays them with the mouse or the keys of the computer, several at once with those, and the program can color
//! some, such as those of a chord. There is no sound here: the program is told what is pressed and released.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Key = @import("event.zig").Key;
const Group = @import("Group.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label_text.zig");
const KeyboardView = @This();

const Error = Widget.Error;

/// The color is for the white keys, and that of the text for the black ones.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

/// Counted in half tones as in MIDI: 60 is the C in the middle of a piano, and 69 is the A with 440 Hz.
pub const Note = u7;

pub fn frequency(note: Note) f64 {
    return 440 * std.math.pow(f64, 2, (@as(f64, @floatFromInt(note)) - 69) / 12);
}

pub fn isBlack(note: Note) bool {
    return switch (note % 12) {
        1, 3, 6, 8, 10 => true,
        else => false,
    };
}

/// Such as "C4" for 60, and "C#4" for the one after it. The lowest one is "C-1".
pub fn write(buffer: *[8]u8, note: Note) []const u8 {
    const names = [12][]const u8{ "C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B" };
    return std.fmt.bufPrint(buffer, "{s}{d}", .{ names[note % 12], @as(i32, note / 12) - 1 }) catch unreachable;
}

pub const Names = enum {
    none,
    /// Only C, to find the way.
    first,
    /// All white ones.
    white,
};

/// A note that is held. More at once are not played, as nobody has so many fingers.
const Held = struct {
    /// Null for the mouse.
    by: ?Key,
    note: Note,
};

widget: Widget,
/// These are always white keys. Change them with setRange().
first: Note = 48,
last: Note = 84,
/// If the user cannot play, but only look.
read_only: bool = false,
names: Names = .first,
/// The keys of the computer for the half tones from "letters_from" on. This is how most programs do it: the row in the middle has the white
/// ones. It is a static string of ASCII, or belongs to the program.
letters: []const u8 = "awsedftgyhujkolp;'",
/// Page up and page down change it by an octave.
letters_from: Note = 60,
/// Writes them on the keys.
shows_letters: bool = false,
/// Change them with setMark().
marks: [128]?Color = @splat(null),
held: [16]Held = undefined,
held_count: u8 = 0,
/// The one that the arrow keys go to.
caret: Note = 60,
/// The mouse button is down.
is_playing: bool = false,

/// Why it called back: this one is pressed now, if any,
pressed: ?Note = null,
/// how hard, from 0 to 1. With the mouse that depends on how far down on the key it is, and with a pen on that.
loudness: f32 = 0,
/// and these are not pressed anymore. See released().
released_notes: [16]Note = undefined,
released_count: u8 = 0,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user presses or releases a key, see "pressed" and released().
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*KeyboardView {
    const k = try app.gpa.create(KeyboardView);
    k.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer k.widget.destroy();
    try parent.add(&k.widget);
    return k;
}

fn from(w: *Widget) *KeyboardView {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const k = from(w);
    w.deinit();
    app.gpa.destroy(k);
}

/// The lowest and the highest key. If one is black there is a white one beside it. A piano has 21 to 108. Does not call back, so
/// what is held stays held.
pub fn setRange(k: *KeyboardView, first: Note, last: Note) void {
    std.debug.assert(first <= last);
    // The lowest and the highest one of all are white.
    k.first = if (isBlack(first)) first - 1 else first;
    k.last = if (isBlack(last)) last + 1 else last;
    k.caret = std.math.clamp(k.caret, k.first, k.last);
    k.widget.relayout();
    k.widget.redraw();
}

/// Colors a key, such as one that the program plays. Null for the usual color. A key that the user holds has the selection color.
pub fn setMark(k: *KeyboardView, note: Note, color: ?Color) void {
    if (std.meta.eql(k.marks[note], color)) return;
    k.marks[note] = color;
    k.redrawKey(note);
}

pub fn clearMarks(k: *KeyboardView) void {
    k.marks = @splat(null);
    k.widget.redraw();
}

/// If the user holds it.
pub fn isHeld(k: *const KeyboardView, note: Note) bool {
    for (k.held[0..k.held_count]) |h| if (h.note == note) return true;
    return false;
}

/// For the callback. There may be several, such as when the window loses the focus.
pub fn released(k: *const KeyboardView) []const Note {
    return k.released_notes[0..k.released_count];
}

// Playing

/// What this finger does now: it presses a key, or none. This may call back, so do nothing after it.
fn play(k: *KeyboardView, by: ?Key, to: ?Note, loudness: f32) void {
    k.pressed = null;
    k.released_count = 0;
    for (k.held[0..k.held_count], 0..) |h, i| {
        if (!std.meta.eql(h.by, by)) continue;
        if (h.note == to) return;
        k.held_count -= 1;
        k.held[i] = k.held[k.held_count];
        // Another finger may be on it, too.
        if (!k.isHeld(h.note)) k.letGo(h.note);
        break;
    }
    if (to) |note| if (k.held_count < k.held.len) {
        if (!k.isHeld(note)) {
            k.pressed = note;
            k.loudness = loudness;
            k.redrawKey(note);
        }
        k.held[k.held_count] = .{ .by = by, .note = note };
        k.held_count += 1;
    };
    if (k.pressed != null or 0 < k.released_count) k.widget.tellChange();
}

fn letGo(k: *KeyboardView, note: Note) void {
    k.released_notes[k.released_count] = note;
    k.released_count += 1;
    k.redrawKey(note);
}

/// The same.
fn stop(k: *KeyboardView) void {
    k.is_playing = false;
    k.pressed = null;
    k.released_count = 0;
    while (0 < k.held_count) {
        k.held_count -= 1;
        const note = k.held[k.held_count].note;
        if (!k.isHeld(note)) k.letGo(note);
    }
    if (0 < k.released_count) k.widget.tellChange();
}

/// Before a change of the letters this has to be asked again for each key.
fn noteOf(k: *const KeyboardView, key: Key) ?Note {
    const c = key.character() orelse return null;
    if (127 < c) return null;
    const i = std.mem.indexOfScalar(u8, k.letters, std.ascii.toLower(@intCast(c))) orelse return null;
    const note = k.letters_from + i;
    return if (note < k.first or k.last < note) null else @intCast(note);
}

fn letterOf(k: *const KeyboardView, note: Note) ?u8 {
    if (note < k.letters_from) return null;
    const i = note - k.letters_from;
    return if (i < k.letters.len) k.letters[i] else null;
}

// Places

/// How many white ones are before it.
fn whitesBefore(note: Note) i32 {
    const in_octave = [12]i32{ 0, 1, 1, 2, 2, 3, 4, 4, 5, 5, 6, 6 };
    return @as(i32, note / 12) * 7 + in_octave[note % 12];
}

fn inside(k: *const KeyboardView) Rectangle {
    const w = &k.widget;
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// Where a key is in the widget. The black ones are above the white ones. Empty if it is not there.
pub fn placeOf(k: *const KeyboardView, note: Note) Rectangle {
    if (note < k.first or k.last < note) return .{};
    const r = k.inside();
    const count = whitesBefore(k.last) - whitesBefore(k.first) + 1;
    const i = whitesBefore(note) - whitesBefore(k.first);
    const x = @divTrunc(r.w * i, count);
    if (!isBlack(note)) return .init(r.x + x, r.y, @divTrunc(r.w * (i + 1), count) - x, r.h);
    const white = @as(f32, @floatFromInt(r.w)) / @as(f32, @floatFromInt(count));
    // They are not exactly between two white ones, so that these have about the same room.
    const beside: f32 = switch (note % 12) {
        1 => -0.1,
        3 => 0.1,
        6 => -0.14,
        10 => 0.14,
        else => 0,
    };
    const wide: i32 = @intFromFloat(@round(white * 0.64));
    return .init(r.x + x + @as(i32, @intFromFloat(@round(white * beside))) - @divTrunc(wide, 2), r.y, wide, @divTrunc(r.h * 5, 8));
}

pub fn noteAt(k: *const KeyboardView, x: i32, y: i32) ?Note {
    for ([_]bool{ true, false }) |black| for (k.first..@as(usize, k.last) + 1) |i| {
        const note: Note = @intCast(i);
        if (isBlack(note) == black and k.placeOf(note).contains(x, y)) return note;
    };
    return null;
}

fn redrawKey(k: *KeyboardView, note: Note) void {
    k.widget.redrawPart(k.placeOf(note));
}

fn measure(w: *const Widget) Error!Widget.Size {
    const k = from(@constCast(w));
    const free = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const count = whitesBefore(k.last) - whitesBefore(k.first) + 1;
    return .{ .w = count * w.scaled(22) + 1000 - free.w, .h = w.scaled(110) + 1000 - free.h };
}

// Events

fn handle(w: *Widget, e: Event) bool {
    const k = from(w);
    if (k.read_only) return Widget.handleDefault(w, e);
    switch (e) {
        .focus => {
            w.redraw();
            return true;
        },
        // Nobody tells when they are released then.
        .unfocus => {
            w.redraw();
            k.stop();
            return true;
        },
        .hide, .deactivate => {
            k.stop();
            return true;
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            k.is_playing = true;
            k.playAtMouse();
            return true;
        },
        .drag => {
            // It may slide from one to the next.
            if (k.is_playing) k.playAtMouse();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            k.is_playing = false;
            k.play(null, null, 0);
            return true;
        },
        .cancel => {
            if (!k.is_playing) return false;
            k.is_playing = false;
            k.play(null, null, 0);
            return true;
        },
        .key => return k.handleKey(),
        .key_up => {
            const key = lower(app.current.key);
            for (k.held[0..k.held_count]) |h| if (h.by != null and h.by.? == key) {
                k.play(key, null, 0);
                return true;
            };
            return false;
        },
        else => return Widget.handleDefault(w, e),
    }
}

/// Shift may be pressed or released meanwhile.
fn lower(key: Key) Key {
    const c = key.character() orelse return key;
    return if (c <= 127) .char(std.ascii.toLower(@intCast(c))) else key;
}

/// This may call back, so do nothing after it.
fn playAtMouse(k: *KeyboardView) void {
    const note = k.noteAt(app.current.x, app.current.y) orelse return k.play(null, null, 0);
    const r = k.placeOf(note);
    if (k.caret != note) {
        k.redrawKey(k.caret);
        k.caret = note;
        k.redrawKey(note);
    }
    const down = @as(f32, @floatFromInt(app.current.y - r.y + 1)) / @as(f32, @floatFromInt(r.h));
    k.play(null, note, if (app.current.pen) |p| p.pressure else 0.3 + 0.7 * down);
}

/// The same.
fn handleKey(k: *KeyboardView) bool {
    const m = app.current.modifiers;
    const key = lower(app.current.key);
    if (m.alt or m.ctrl or m.meta) return false;
    // How hard is not known.
    const usual = 0.8;
    // The first one counts, also if it would be another one now.
    for (k.held[0..k.held_count]) |h| if (h.by != null and h.by.? == key) return true;
    if (k.noteOf(key)) |note| {
        if (!app.current.key_repeated) k.play(key, note, usual);
        return true;
    }
    const old = k.caret;
    // A piano is not mirrored, so these are the directions on the screen.
    switch (key) {
        .char(' '), .enter, .keypad_enter => {
            if (!app.current.key_repeated) k.play(key, k.caret, usual);
            return true;
        },
        .left => k.caret = @max(k.first, k.caret -| 1),
        .right => k.caret = @min(k.last, k.caret +| 1),
        .home => k.caret = k.first,
        .end => k.caret = k.last,
        .page_down, .page_up => {
            const new = @as(i32, k.letters_from) + @as(i32, if (key == .page_up) 12 else -12);
            // At least one of them has a key.
            if (k.last < new or new + 12 <= k.first or new < 0) return true;
            k.letters_from = @intCast(new);
            if (k.shows_letters) k.widget.redraw();
            return true;
        },
        else => return false,
    }
    k.redrawKey(old);
    k.redrawKey(k.caret);
    // At the ends it stays here, instead of moving the focus to other widgets.
    return true;
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const k = from(w);
    w.flags.highlight = false;
    try w.drawBox(c);
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.label_font);
    c.size = w.style.get(.label_size);
    const r = k.inside();
    try c.pushClip(r);
    defer c.popClip();
    for ([_]bool{ false, true }) |black| for (k.first..@as(usize, k.last) + 1) |i| {
        const note: Note = @intCast(i);
        const at = k.placeOf(note);
        if (isBlack(note) == black and c.isVisible(at)) try k.drawKey(c, note, at);
    };
    if (w.isFocused() and !k.read_only) {
        const at = k.placeOf(k.caret);
        // Below the black ones.
        const top = if (isBlack(k.caret)) at.y else r.y + @divTrunc(r.h * 5, 8);
        c.focusRect(Rectangle.init(at.x, top, at.w, at.bottom() - top).inset(w.scaled(2)));
    }
}

fn drawKey(k: *const KeyboardView, c: *Canvas, note: Note, at: Rectangle) Error!void {
    const w = &k.widget;
    const black = isBlack(note);
    const light = w.style.get(.color);
    const dark = w.style.get(.text_color);
    const back = w.style.get(.button_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const own = if (black) dark.lerp(light, 0.12) else light;
    const is_held = k.isHeld(note);
    const strong: ?Color = if (is_held) w.style.get(.selection_color) else k.marks[note];
    const color = (strong orelse own).lerp(back, fades);
    c.color = dark.lerp(back, 0.4 + fades / 2);
    c.fillRect(at);
    // The line between two white ones is to the right of each.
    const face: Rectangle = if (black) .init(at.x + 1, at.y, at.w - 2, at.h - 1) else .init(at.x, at.y, at.w - 1, at.h);
    c.color = color.lerp(if (black) .white else .black, if (is_held) 0 else 0.18);
    c.fillRect(face);
    // One that is held is farther down, so its front is not seen.
    const front = if (is_held) 0 else w.scaled(if (black) 6 else 4);
    c.color = color;
    c.fillRect(.init(face.x, face.y, face.w, face.h - front));

    var buffer: [8]u8 = undefined;
    const has_name = !black and switch (k.names) {
        .none => false,
        .first => note % 12 == 0,
        .white => true,
    };
    const m = try app.fonts.metrics(c.font, c.size);
    const line: i32 = @intFromFloat(@ceil(m.ascent + m.descent));
    var y = face.bottom() - w.scaled(4) - w.scaled(2);
    c.color = (if (isDark(color)) Color.white else Color.black).lerp(color, fades);
    if (has_name) try drawName(c, write(&buffer, note), face, y - line);
    // Beside each other, also if only some have names.
    if (!black and k.names != .none) y -= line;
    if (k.shows_letters and !k.read_only) if (k.letterOf(note)) |letter| {
        c.color = c.color.lerp(color, 0.35);
        try drawName(c, &.{std.ascii.toUpper(letter)}, face, y - line);
    };
}

fn isDark(color: Color) bool {
    const p = color.split();
    return 3 * @as(u32, p.r) + 6 * @as(u32, p.g) + @as(u32, p.b) < 1400;
}

/// All or nothing.
fn drawName(c: *Canvas, name: []const u8, face: Rectangle, y: i32) Error!void {
    const wide = try c.textWidth(name);
    if (@as(f32, @floatFromInt(face.w)) < wide or y < face.y) return;
    try label_text.drawText(c, name, .init(face.x, y, face.w, face.bottom() - y), .{ .align_top = true, .align_inside = true, .raw_label = true });
}
