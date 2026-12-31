// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What widgets get in handle(), and the details of the current event.

const builtin = @import("builtin");
const std = @import("std");
const Widget = @import("Widget.zig");

pub const Event = enum {
    push,
    release,
    enter,
    leave,
    drag,
    /// The escape key, while a mouse button that went down here is still down. True if this ended something, such as moving a
    /// row. Else the key goes to the focus, as always.
    cancel,
    focus,
    unfocus,
    key,
    key_up,
    /// The focus moved to another child of this group.
    focus_change,
    move,
    /// A key that the focus did not want.
    shortcut,
    deactivate,
    activate,
    hide,
    show,
    timeout,
    mouse_wheel,
    /// Alt was pressed and released with nothing in between. A menu bar opens.
    menu_key,
    /// What app.paste() asked for is in current.text.
    paste,
    /// The user composes text with an input method, and it has changed or is over: see
    /// app.composedIn(). Widgets that take text show it at the cursor, and return true. It is not
    /// part of their text. What comes out of it arrives like all that is typed.
    composing,
    /// Something is dragged over the widget, see current.dragged. True if it would
    /// take that. The innermost widget that does gets the other two events.
    dnd_drag,
    /// It is not over this widget any more, or was not dropped.
    dnd_leave,
    /// It was dropped here: current.text, and current.files if it is files. No
    /// dnd_leave follows.
    dnd_drop,
};

pub const Dragged = enum {
    /// Some systems tell only when it is dropped.
    unknown,
    text,
    files,
};

pub const Button = enum(u3) { left = 1, middle = 2, right = 3, back = 4, forward = 5 };

/// Characters are themselves (unshifted), the others match X11 keysyms.
/// Backends for other systems have to translate.
pub const Key = enum(u32) {
    none = 0,
    space = ' ',
    backspace = 0xff08,
    tab = 0xff09,
    clear = 0xff0b,
    enter = 0xff0d,
    pause = 0xff13,
    scroll_lock = 0xff14,
    escape = 0xff1b,
    home = 0xff50,
    left = 0xff51,
    up = 0xff52,
    right = 0xff53,
    down = 0xff54,
    page_up = 0xff55,
    page_down = 0xff56,
    end = 0xff57,
    print = 0xff61,
    insert = 0xff63,
    menu = 0xff67,
    help = 0xff68,
    num_lock = 0xff7f,
    keypad_enter = 0xff8d,
    keypad_multiply = 0xffaa,
    keypad_add = 0xffab,
    keypad_separator = 0xffac,
    keypad_subtract = 0xffad,
    keypad_decimal = 0xffae,
    keypad_divide = 0xffaf,
    keypad_0 = 0xffb0,
    keypad_1 = 0xffb1,
    keypad_2 = 0xffb2,
    keypad_3 = 0xffb3,
    keypad_4 = 0xffb4,
    keypad_5 = 0xffb5,
    keypad_6 = 0xffb6,
    keypad_7 = 0xffb7,
    keypad_8 = 0xffb8,
    keypad_9 = 0xffb9,
    keypad_equal = 0xffbd,
    f1 = 0xffbe,
    f2 = 0xffbf,
    f3 = 0xffc0,
    f4 = 0xffc1,
    f5 = 0xffc2,
    f6 = 0xffc3,
    f7 = 0xffc4,
    f8 = 0xffc5,
    f9 = 0xffc6,
    f10 = 0xffc7,
    f11 = 0xffc8,
    f12 = 0xffc9,
    f13 = 0xffca,
    f14 = 0xffcb,
    f15 = 0xffcc,
    f16 = 0xffcd,
    f17 = 0xffce,
    f18 = 0xffcf,
    f19 = 0xffd0,
    f20 = 0xffd1,
    f21 = 0xffd2,
    f22 = 0xffd3,
    f23 = 0xffd4,
    f24 = 0xffd5,
    f25 = 0xffd6,
    f26 = 0xffd7,
    f27 = 0xffd8,
    f28 = 0xffd9,
    f29 = 0xffda,
    f30 = 0xffdb,
    f31 = 0xffdc,
    f32 = 0xffdd,
    f33 = 0xffde,
    f34 = 0xffdf,
    f35 = 0xffe0,
    left_shift = 0xffe1,
    right_shift = 0xffe2,
    left_ctrl = 0xffe3,
    right_ctrl = 0xffe4,
    caps_lock = 0xffe5,
    left_meta = 0xffe7,
    right_meta = 0xffe8,
    left_alt = 0xffe9,
    right_alt = 0xffea,
    delete = 0xffff,
    _,

    /// Characters from here on are moved away from the keys that are none.
    const first_moved = 0xff00;
    const moved_by = 0x01000000;

    pub fn char(c: u21) Key {
        return @fromBackingInt(if (c < first_moved) c else @as(u32, c) + moved_by);
    }
    pub fn character(k: Key) ?u21 {
        const v: u32 = @backingInt(k);
        return switch (v) {
            ' '...first_moved - 1 => @intCast(v),
            moved_by + first_moved...moved_by + 0x10ffff => @intCast(v - moved_by),
            else => null,
        };
    }

    /// Such as "S", "Page up", "F5" or "Keypad 7", and a number like "0x1008ff13" if it has no name. Empty for `none`.
    pub fn write(k: Key, buffer: *[64]u8) []const u8 {
        var w: std.Io.Writer = .fixed(buffer);
        k.writeTo(&w) catch {};
        return w.buffered();
    }

    /// Takes all that write() gives, "PageUp" and "page_up", and a few other usual names such as "Esc". Upper and
    /// lower case are the same. Null if there is no such key.
    pub fn parse(name: []const u8) ?Key {
        // Before the spaces around it go.
        if (std.mem.eql(u8, name, " ")) return .space;
        const text = std.mem.trim(u8, name, " ");
        if (only(text)) |c| return if (hasPicture(c)) .char(small(c)) else null;
        if (std.ascii.startsWithIgnoreCase(text, "0x")) {
            const v = std.fmt.parseInt(u32, text[2..], 16) catch return null;
            return if (v == 0) null else @fromBackingInt(v);
        }
        const keypad = "Keypad";
        if (std.ascii.startsWithIgnoreCase(text, keypad)) {
            if (only(std.mem.trim(u8, text[keypad.len..], " _"))) |c| return switch (c) {
                '*'...'9', '=' => @fromBackingInt(@as(u32, 0xff80) + c),
                else => null,
            };
        }
        for (std.meta.fieldNames(Key)) |tag| if (isSame(tag, text)) {
            const k = std.meta.stringToEnum(Key, tag).?;
            return if (k == .none) null else k;
        };
        for (other_names) |o| if (isSame(o[0], text)) return o[1];
        return null;
    }

    const other_names = [_]struct { []const u8, Key }{
        .{ "return", .enter },     .{ "esc", .escape },         .{ "del", .delete },
        .{ "ins", .insert },       .{ "pgup", .page_up },       .{ "pgdn", .page_down },
        .{ "pgdown", .page_down }, .{ "print screen", .print }, .{ "break", .pause },
    };

    /// The one character in there.
    fn only(text: []const u8) ?u21 {
        const n = std.unicode.utf8ByteSequenceLength(if (0 < text.len) text[0] else return null) catch return null;
        return if (n == text.len) std.unicode.utf8Decode(text) catch null else null;
    }

    /// Spaces and control characters do not.
    fn hasPicture(c: u21) bool {
        return switch (c) {
            0...' ', 127...0xa0, 0xad, 0xd800...0xdfff => false,
            else => true,
        };
    }

    /// Keys are small letters. Knows those that are on keyboards in Europe.
    fn small(c: u21) u21 {
        return switch (c) {
            'A'...'Z', 0xc0...0xd6, 0xd8...0xde => c + 0x20,
            0x100...0x12f, 0x132...0x137, 0x14a...0x177 => c | 1,
            0x139...0x148, 0x179...0x17e => c + (c & 1),
            0x386 => 0x3ac,
            0x388...0x38a => c + 0x25,
            0x38c => 0x3cc,
            0x38e, 0x38f => c + 0x3f,
            0x391...0x3a1, 0x3a3...0x3ab, 0x410...0x42f => c + 0x20,
            0x400...0x40f => c + 0x50,
            0x460...0x481, 0x48a...0x4bf, 0x4d0...0x52f => c | 1,
            else => c,
        };
    }

    fn large(c: u21) u21 {
        for ([_]u21{ 0x20, 1, 0x50, 0x25, 0x26, 0x3f, 0x40 }) |far| {
            if (far <= c and c - far != c and small(c - far) == c) return c - far;
        }
        return c;
    }

    fn isSame(tag: []const u8, text: []const u8) bool {
        var i: usize = 0;
        for (text) |c| {
            if (c == ' ' or c == '_') continue;
            while (i < tag.len and (tag[i] == '_' or tag[i] == ' ')) i += 1;
            if (i == tag.len or tag[i] != std.ascii.toLower(c)) return false;
            i += 1;
        }
        return i == tag.len;
    }

    fn writeTo(k: Key, w: *std.Io.Writer) std.Io.Writer.Error!void {
        if (k == .none) return;
        if (k.character()) |c| if (hasPicture(c)) {
            return w.print("{u}", .{large(c)});
        };
        const v: u32 = @backingInt(k);
        switch (v) {
            0xffaa...0xffb9, 0xffbd => return w.print("Keypad {c}", .{@as(u8, @intCast(v - 0xff80))}),
            else => {},
        }
        const name = std.enums.tagName(Key, k) orelse return w.print("0x{x}", .{v});
        for (name, 0..) |c, i| try w.writeByte(if (c == '_') ' ' else if (i == 0) std.ascii.toUpper(c) else c);
    }

    /// Shift, ctrl and the like, which are only held for others.
    pub fn isModifier(k: Key) bool {
        return switch (k) {
            .left_shift, .right_shift, .left_ctrl, .right_ctrl, .left_alt, .right_alt, .left_meta, .right_meta => true,
            .caps_lock, .num_lock, .scroll_lock => true,
            else => false,
        };
    }
};

pub const Modifiers = packed struct(u8) {
    shift: bool = false,
    caps_lock: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    num_lock: bool = false,
    meta: bool = false,
    _: u2 = 0,

    /// The one for shortcuts such as copying, which is Cmd on a Mac and else ctrl. Others may be held, too.
    pub fn command(m: Modifiers) bool {
        return if (uses_cmd) m.meta else m.ctrl;
    }

    /// The same, but of the others only shift may be held.
    pub fn onlyCommand(m: Modifiers) bool {
        return m.command() and !m.alt and m.ctrl != m.meta;
    }
};

/// If shortcuts such as copying are with Cmd, the meta key, instead of ctrl. Only tests change this.
pub var uses_cmd: bool = builtin.os.tag.isDarwin();

/// A key together with the modifiers that must be held.
pub const Shortcut = struct {
    key: Key,
    shift: bool = false,
    ctrl: bool = false,
    alt: bool = false,
    meta: bool = false,

    /// Such as "Ctrl+Shift+S".
    pub fn write(s: Shortcut, buffer: *[64]u8) []const u8 {
        var w: std.Io.Writer = .fixed(buffer);
        s.print(&w) catch {};
        return w.buffered();
    }

    /// Only what is held with the key, such as "Ctrl+Shift+".
    pub fn writeHeld(s: Shortcut, buffer: *[64]u8) []const u8 {
        var w: std.Io.Writer = .fixed(buffer);
        s.printHeld(&w) catch {};
        return w.buffered();
    }

    /// Reads what write() gives, such as from the settings of the user. Upper and lower case are the same, so shift has to
    /// be there if it is meant. Also "ctrl-s", "Control + S", and "Cmd+S", which is with ctrl where there is no such key.
    /// Null if it is something else.
    pub fn parse(text: []const u8) ?Shortcut {
        var s: Shortcut = .{ .key = .none };
        var rest = text;
        while (std.mem.findAny(u8, rest, "+-")) |i| {
            const word = std.mem.trim(u8, rest[0..i], " ");
            const held = for (held_names) |h| {
                if (std.ascii.eqlIgnoreCase(h[0], word)) break h[1];
            } else break;
            switch (held) {
                .shift => s.shift = true,
                .ctrl => s.ctrl = true,
                .alt => s.alt = true,
                .meta => s.meta = true,
            }
            rest = rest[i + 1 ..];
        }
        s.key = Key.parse(rest) orelse return null;
        return s;
    }

    const has_cmd = builtin.os.tag.isDarwin();
    const Held = enum { shift, ctrl, alt, meta };
    const held_names = [_]struct { []const u8, Held }{
        .{ "shift", .shift }, .{ "ctrl", .ctrl }, .{ "control", .ctrl },
        .{ "alt", .alt },     .{ "meta", .meta }, .{ "cmd", if (has_cmd) .meta else .ctrl },
    };

    fn print(s: Shortcut, w: *std.Io.Writer) std.Io.Writer.Error!void {
        try s.printHeld(w);
        try s.key.writeTo(w);
    }

    fn printHeld(s: Shortcut, w: *std.Io.Writer) std.Io.Writer.Error!void {
        if (s.meta) try w.writeAll(if (has_cmd) "Cmd+" else "Meta+");
        if (s.alt) try w.writeAll("Alt+");
        if (s.ctrl) try w.writeAll("Ctrl+");
        if (s.shift) try w.writeAll("Shift+");
    }
};

/// The two places for copied text. X11 programs put the selected text into
/// `primary`, and the middle mouse button inserts it. Backends for systems
/// without one may ignore it.
pub const Clipboard = enum { clipboard, primary };

/// How the pen of a tablet is held.
pub const Pen = struct {
    /// From 0 to 1. Zero while it is only near the tablet.
    pressure: f32 = 0,
    /// In degrees, from -90 to 90: to the right and towards the user. Zero if it is upright, or if that is not known.
    tilt_x: f32 = 0,
    tilt_y: f32 = 0,
    /// The other end of it.
    is_eraser: bool = false,
};

/// Valid while a widget handles an event. x and y are relative to it.
pub const State = struct {
    x: i32 = 0,
    y: i32 = 0,
    x_root: i32 = 0,
    y_root: i32 = 0,
    /// How far the wheel turned; up and left are negative.
    dx: f32 = 0,
    dy: f32 = 0,
    modifiers: Modifiers = .{},
    /// For what a pen does as the mouse. Null if it is the mouse itself.
    pen: ?Pen = null,
    /// One bit per held mouse button.
    buttons: u8 = 0,
    button: Button = .left,
    /// Zero for the first click, 1 for a double click, and so on.
    clicks: u32 = 0,
    /// Not moved or held long since the button went down.
    is_click: bool = false,
    key: Key = .none,
    key_repeated: bool = false,
    /// What the key types, in UTF-8.
    text: []const u8 = "",
    dragged: Dragged = .unknown,
    /// The paths that were dropped. Then `text` has them, too, one in each line.
    files: []const []const u8 = &.{},
    /// Where what is dragged is from, if that is a widget of this program.
    dragged_from: ?*Widget = null,

    /// How hard the pen is pressed, from 0 to 1. For the mouse 1 while a button is held, or else 0.
    pub fn pressure(s: *const State) f32 {
        if (s.pen) |p| return p.pressure;
        return if (s.buttons != 0) 1 else 0;
    }

    /// The key with what is held, such as to let the user choose one. Null if it is only shift or the like.
    pub fn shortcut(s: *const State) ?Shortcut {
        if (s.key == .none or s.key.isModifier()) return null;
        const m = s.modifiers;
        return .{ .key = s.key, .shift = m.shift, .ctrl = m.ctrl, .alt = m.alt, .meta = m.meta };
    }

    /// The key as one ASCII character, also if held modifiers keep it from
    /// typing that.
    pub fn letter(s: *const State) ?u8 {
        const m = s.modifiers;
        if (s.text.len == 1 and ' ' <= s.text[0] and s.text[0] < 127) return s.text[0];
        if (!m.ctrl and !m.alt and !m.meta) return null;
        const c = s.key.character() orelse return null;
        return if (c < 127) @intCast(c) else null;
    }

    /// In lower case for a shortcut such as ctrl+C, which is Cmd+C on a Mac. Null for all other keys. Shift may be held.
    pub fn commandLetter(s: *const State) ?u8 {
        if (!s.modifiers.onlyCommand()) return null;
        return std.ascii.toLower(s.letter() orelse return null);
    }
};
