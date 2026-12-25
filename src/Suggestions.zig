// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A list below an Input with what the user may want to type, which changes with every letter. The field keeps the keyboard.
//! It works for each Input that has one line, also for the one inside of a ComboBox.

const std = @import("std");
const app = @import("app.zig");
const label_text = @import("label.zig");
const platform = @import("platform.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Input = @import("Input.zig");
const Popup = @import("Popup.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const Window = @import("Window.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Suggestions = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };

/// Calls add() for each one, the best ones first.
pub const Source = *const fn (s: *Suggestions, typed: []const u8, data: ?*anyopaque) Error!void;

input: *Input,
from: union(enum) {
    words: []const []const u8,
    source: struct { find: Source, data: ?*anyopaque },
},
/// More are not shown. The user can type another letter instead.
most: usize = 10,
/// Which one the enter key takes. Null until the user goes to one.
index: ?usize = null,
texts: std.ArrayList([]u8) = .empty,
/// Made when it opens for the first time.
list: ?*List = null,
/// The change that comes now is one of these texts.
is_choosing: bool = false,
/// The last change was one of these texts, for the callback of the field.
was_chosen: bool = false,
/// Where the mouse was. A list that appears below it selects nothing.
mouse: [2]i32 = .{ 0, 0 },

/// There is only one at a time, as only one field has the focus.
var open_one: ?*Suggestions = null;

/// Suggests those of the words that begin with what was typed, and then those that contain it. Large and small letters are
/// the same if they are ASCII. The words are not copied. The field has only one of these, and destroys it.
pub fn create(input: *Input, words: []const []const u8) Error!*Suggestions {
    return attach(input, .{ .words = words });
}

/// For what is not just a list of words. The function is called for each change that the user makes.
pub fn createFrom(input: *Input, find: Source, data: ?*anyopaque) Error!*Suggestions {
    return attach(input, .{ .source = .{ .find = find, .data = data } });
}

fn attach(input: *Input, from: @FieldType(Suggestions, "from")) Error!*Suggestions {
    const s = try app.gpa.create(Suggestions);
    s.* = .{ .input = input, .from = from };
    if (input.suggestions) |old| old.destroy();
    input.suggestions = s;
    return s;
}

/// The field stays, without suggestions.
pub fn destroy(s: *Suggestions) void {
    s.close();
    if (s.list) |l| l.window.widget().destroy();
    s.clear();
    s.texts.deinit(app.gpa);
    s.input.suggestions = null;
    app.gpa.destroy(s);
}

fn clear(s: *Suggestions) void {
    for (s.texts.items) |t| app.gpa.free(t);
    s.texts.clearRetainingCapacity();
}

/// For a Source. Copies it. What is there already, or more than `most`, is left out.
pub fn add(s: *Suggestions, text: []const u8) Error!void {
    if (s.isFull()) return;
    for (s.texts.items) |t| if (std.mem.eql(u8, t, text)) return;
    try s.texts.ensureUnusedCapacity(app.gpa, 1);
    s.texts.appendAssumeCapacity(try app.gpa.dupe(u8, text));
}

pub fn isFull(s: *const Suggestions) bool {
    return s.most <= s.texts.items.len;
}

pub fn isOpen(s: *const Suggestions) bool {
    return open_one == s;
}

pub fn close(s: *Suggestions) void {
    if (!s.isOpen()) return;
    open_one = null;
    s.index = null;
    if (s.list) |l| l.window.hide();
}

/// Looks again and opens the list, or closes it if there is nothing. Also for a Source that has found more later. Does
/// nothing while the field has no focus.
pub fn open(s: *Suggestions) Error!void {
    const i = s.input;
    if (!i.widget.isFocused() or i.read_only or i.kind != .normal) return s.close();
    s.clear();
    const typed = i.text();
    switch (s.from) {
        .words => |words| try s.findWords(words, typed),
        .source => |f| try f.find(s, typed, f.data),
    }
    s.index = null;
    const all = s.texts.items;
    if (all.len == 0 or (all.len == 1 and std.mem.eql(u8, all[0], typed))) return s.close();
    s.show() catch |err| switch (err) {
        // The field works without it.
        error.BackendFailed => s.close(),
        error.OutOfMemory => return error.OutOfMemory,
    };
}

fn findWords(s: *Suggestions, words: []const []const u8, typed: []const u8) Error!void {
    for (words) |word| if (std.ascii.startsWithIgnoreCase(word, typed)) try s.add(word);
    for (words) |word| {
        if (s.isFull()) return;
        if (std.ascii.findIgnoreCase(word, typed) != null) try s.add(word);
    }
}

fn show(s: *Suggestions) app.Error!void {
    const parent = s.input.widget.topWindow() orelse return;
    if (!parent.isShown()) return;
    const l = s.list orelse new: {
        const new = try app.gpa.create(List);
        new.* = .{ .window = .init(&List.vtable, 1, 1, ""), .of = s };
        new.window.kind = .popup;
        new.window.placed = true;
        new.window.limits = .{};
        new.window.widget().style = &default_style;
        s.list = new;
        break :new new;
    };
    const w = l.window.widget();
    const r = try s.place();
    if (!s.isOpen()) {
        if (open_one) |other| other.close();
        s.mouse = .{ app.current.x_root, app.current.y_root };
        w.rect = r;
        l.window.child_of = parent;
        try l.window.show();
        open_one = s;
    } else w.resize(r);
    w.redraw();
}

fn rowHeight() i32 {
    return @as(i32, @intFromFloat(@ceil(default_style.get(.text_size) + default_style.get(.leading)))) + 2;
}

/// Below the field, or above it if there is no room.
fn place(s: *const Suggestions) Error!Rectangle {
    var field = s.input.widget.rect;
    var parent = s.input.widget.parentWidget();
    while (parent) |p| : (parent = p.parentWidget()) field = field.moved(p.rect.x, p.rect.y);
    const screen = app.screen(field.x, field.y);
    var width: i32 = 0;
    for (s.texts.items) |t| {
        const size = try label_text.measureWith(default_style.get(.text_font), default_style.get(.text_size), t, 0, .{ .raw_label = true });
        width = @max(width, size.w);
    }
    const inside = Popup.box.inset(.{}, .sized(1000, 1000));
    const w = @min(screen.w, @max(field.w, width + 8 + 1000 - inside.w));
    const h = @as(i32, @intCast(s.texts.items.len)) * rowHeight() + 1000 - inside.h;
    const x = if (app.right_to_left) field.right() - w else field.x;
    const above = screen.bottom() < field.bottom() + h and screen.y <= field.y - h;
    return .init(@max(screen.x, @min(x, screen.right() - w)), if (above) field.y - h else field.bottom(), w, h);
}

fn select(s: *Suggestions, index: ?usize) void {
    if (s.index == index) return;
    s.index = index;
    if (s.list) |l| l.window.widget().redraw();
}

/// As if the user had typed it. This may call back, so do nothing after it.
fn choose(s: *Suggestions, index: usize) Error!void {
    const i = s.input;
    const text = try app.gpa.dupe(u8, s.texts.items[index]);
    defer app.gpa.free(text);
    s.close();
    if (i.read_only or !i.accepts.allows(text)) return;
    s.is_choosing = true;
    // It only fails before it calls back.
    i.replace(0, i.text().len, text) catch |err| {
        s.is_choosing = false;
        return err;
    };
}

// For Input.zig

/// The user has changed the text.
pub fn changed(s: *Suggestions) void {
    s.was_chosen = s.is_choosing;
    if (s.is_choosing) {
        s.is_choosing = false;
        return;
    }
    // All of the words would be of no use then.
    if (s.from == .words and s.input.text().len == 0) return s.close();
    s.open() catch |err| app.fail(err);
}

/// The field is drawn, so it may be in another place now.
pub fn follow(s: *Suggestions) Error!void {
    if (!s.isOpen()) return;
    const w = s.list.?.window.widget();
    const r = try s.place();
    if (!r.eql(w.rect)) w.resize(r);
}

/// True if the key was for the list. This may call back.
pub fn useKey(s: *Suggestions) Error!bool {
    const m = app.current.modifiers;
    const key = app.current.key;
    if (m.ctrl or m.meta) return false;
    if (!s.isOpen()) {
        if (key != .down or !m.alt) return false;
        try s.open();
        return true;
    }
    const n = s.texts.items.len;
    switch (key) {
        // Between the last and the first one none is selected.
        .down => s.select(if (s.index) |i| (if (i + 1 < n) i + 1 else null) else 0),
        .up => s.select(if (s.index) |i| (if (0 < i) i - 1 else null) else n - 1),
        .escape => s.close(),
        .enter, .keypad_enter => {
            const i = s.index orelse {
                s.close();
                return false;
            };
            try s.choose(i);
        },
        .tab => {
            s.close();
            return false;
        },
        else => return false,
    }
    return true;
}

// For app.zig

/// What happens elsewhere may close the list: it does not move along with the field.
pub fn notice(window: *Window, incoming: platform.Incoming) void {
    const s = open_one orelse return;
    if (s.list) |l| if (window == &l.window) return;
    switch (incoming) {
        .button => |b| if (b.down) s.close(),
        .rect => |r| {
            const old = window.widget().rect;
            if (window == s.input.widget.topWindow() and (r.x != old.x or r.y != old.y or r.w != old.w or r.h != old.h)) s.close();
        },
        .wheel, .close, .state => s.close(),
        else => {},
    }
}

/// Such as when a menu opens.
pub fn closeAny() void {
    if (open_one) |s| s.close();
}

const List = struct {
    window: Window,
    of: *Suggestions,

    const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .destroy = List.destroy };

    fn from(w: *Widget) *List {
        return @alignCast(@fieldParentPtr("window", w.asWindow().?));
    }

    fn destroy(w: *Widget) void {
        const l = List.from(w);
        l.window.deinit();
        app.gpa.destroy(l);
    }

    fn row(l: *const List, index: usize) Rectangle {
        const r = l.window.group.widget.rect;
        const inside = Popup.box.inset(.{}, .sized(r.w, r.h));
        return .init(inside.x, inside.y + @as(i32, @intCast(index)) * rowHeight(), inside.w, rowHeight());
    }

    fn atMouse(l: *const List) ?usize {
        return for (0..l.of.texts.items.len) |i| {
            if (l.row(i).contains(app.current.x, app.current.y)) break i;
        } else null;
    }

    fn handle(w: *Widget, e: Event) bool {
        const l = List.from(w);
        const s = l.of;
        const now: [2]i32 = .{ app.current.x_root, app.current.y_root };
        switch (e) {
            .enter => s.mouse = now,
            .move, .drag => if (now[0] != s.mouse[0] or now[1] != s.mouse[1]) {
                s.mouse = now;
                s.select(l.atMouse());
            },
            .push => s.select(l.atMouse()),
            // This may destroy the field, and this list with it.
            .release => if (l.atMouse()) |i| s.choose(i) catch |err| app.fail(err),
            .mouse_wheel => {},
            else => return false,
        }
        return true;
    }

    fn draw(w: *Widget, c: *Canvas) Error!void {
        const l = List.from(w);
        const s = l.of;
        const all: Rectangle = .sized(w.rect.w, w.rect.h);
        c.setStyle(w.style, .{});
        const color = c.color;
        c.color = c.background;
        c.fillRect(all);
        c.color = color;
        try Popup.box.draw(c, all);
        for (s.texts.items, 0..) |t, i| {
            const r = l.row(i);
            c.setStyle(w.style, .{});
            if (i == s.index) {
                const background = w.style.get(.selection_color);
                c.color = background;
                c.fillRect(r);
                c.color = w.style.get(.selection_text_color).contrast(background);
            }
            try c.pushClip(r);
            defer c.popClip();
            try label_text.drawText(c, t, .init(r.x + 4, r.y, r.w - 8, r.h), Widget.onScreen(.{ .raw_label = true, .align_left = true }));
        }
    }
};
