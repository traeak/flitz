// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A list below an Input with what the user may want to type, which changes with every letter. The field keeps the keyboard.
//! It works for each Input that has one line, also for the one inside of a ComboBox.

const std = @import("std");
const app = @import("app.zig");
const label_text = @import("label_text.zig");
const platform = @import("platform.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Input = @import("Input.zig");
const Popup = @import("Popup.zig");
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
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
/// So many are seen at once, or fewer on a small screen. The user can scroll to the others.
rows: usize = 10,
/// More are left out.
most: usize = 1000,
/// The widget that the field is a part of, if there is one. The list is below all of it.
around: ?*const Widget = null,
/// Which one the enter key takes. Null until the user goes to one.
index: ?usize = null,
texts: std.ArrayList([]u8) = .empty,
/// One for each of the texts, see addWith().
details: std.ArrayList([]u8) = .empty,
/// Made when it opens for the first time.
list: ?*List = null,
/// What the widest one needs. Null if it is not known yet.
width: ?i32 = null,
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
    s.details.deinit(app.gpa);
    s.input.suggestions = null;
    app.gpa.destroy(s);
}

fn clear(s: *Suggestions) void {
    for (s.texts.items) |t| app.gpa.free(t);
    for (s.details.items) |t| app.gpa.free(t);
    s.texts.clearRetainingCapacity();
    s.details.clearRetainingCapacity();
    s.width = null;
}

/// For a Source. Copies it. What is there already, or more than `most`, is left out.
pub fn add(s: *Suggestions, text: []const u8) Error!void {
    return s.addWith(text, "");
}

/// The same with something to show at the other side of the list, which does not go into the field.
pub fn addWith(s: *Suggestions, text: []const u8, detail: []const u8) Error!void {
    if (s.isFull()) return;
    for (s.texts.items) |t| if (std.mem.eql(u8, t, text)) return;
    try s.texts.ensureUnusedCapacity(app.gpa, 1);
    try s.details.ensureUnusedCapacity(app.gpa, 1);
    const copy = try app.gpa.dupe(u8, text);
    errdefer app.gpa.free(copy);
    s.details.appendAssumeCapacity(try app.gpa.dupe(u8, detail));
    s.texts.appendAssumeCapacity(copy);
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
        // All that begin with it are there.
        const at = std.ascii.findIgnoreCase(word, typed) orelse continue;
        if (at != 0) try s.add(word);
    }
}

fn show(s: *Suggestions) app.Error!void {
    const parent = s.input.widget.topWindow() orelse return;
    if (!parent.isShown()) return;
    const l = s.list orelse new: {
        const new = try app.gpa.create(List);
        new.* = .{ .window = .init(&List.vtable, 1, 1, ""), .of = s, .area = undefined };
        errdefer new.window.widget().destroy();
        try new.area.init(&new.window.group);
        new.area.horizontal = .never;
        new.window.kind = .popup;
        new.window.placed = true;
        new.window.limits = .{};
        new.window.widget().style = &default_style;
        s.list = new;
        break :new new;
    };
    const w = l.window.widget();
    const r = try s.place();
    l.area.y = 0;
    l.wanted = null;
    w.relayout();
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

fn textWidth(text: []const u8) Error!i32 {
    const size = try label_text.measureWith(default_style.get(.text_font), default_style.get(.text_size), text, 0, .{ .raw_label = true });
    return size.w;
}

/// What a detail needs, with the space before it.
fn detailWidth(detail: []const u8) Error!i32 {
    if (detail.len == 0) return 0;
    return try textWidth(detail) + rowHeight();
}

fn rowHeight() i32 {
    return @as(i32, @intFromFloat(@ceil(default_style.get(.text_size) + default_style.get(.leading)))) + 2;
}

/// Below the field, or above it if there is no room.
fn place(s: *Suggestions) Error!Rectangle {
    const all = s.around orelse &s.input.widget;
    var field = all.rect;
    var parent = all.parentWidget();
    while (parent) |p| : (parent = p.parentWidget()) field = field.moved(p.rect.x, p.rect.y);
    // This is for each time that the field is drawn, and there may be many.
    const width = s.width orelse all: {
        var most: i32 = 0;
        for (s.texts.items, s.details.items) |t, detail| most = @max(most, try textWidth(t) + try detailWidth(detail));
        s.width = most;
        break :all most;
    };
    const inside = Popup.box.inset(.{}, .sized(1000, 1000));
    const frame = 1000 - inside.h;
    const n = s.texts.items.len;
    var rows = @min(n, @max(1, s.rows));
    // As many as there is room for, where there is more of it.
    const screen = app.screen(field.x, field.y);
    const room = @max(screen.bottom() - field.bottom(), field.y - screen.y) - frame;
    rows = @min(rows, @as(usize, @intCast(@max(1, @divFloor(room, rowHeight())))));
    const bar = if (rows < n) Scrollbar.thickness else 0;
    const w = @max(field.w, width + 8 + bar + 1000 - inside.w);
    const h = @as(i32, @intCast(rows)) * rowHeight() + frame;
    var r = Popup.placeBeside(field, .{ .w = w, .h = h });
    // Without room for all of it the field is more important, as the user types there.
    if (r.y < field.bottom() and field.y < r.bottom()) r.y = field.bottom();
    return r;
}

fn select(s: *Suggestions, index: ?usize) void {
    if (s.index == index) return;
    s.index = index;
    if (s.list) |l| l.window.widget().redraw();
}

/// With the keys, so it has to be seen.
fn selectAndShow(s: *Suggestions, index: ?usize) void {
    s.select(index);
    const l = s.list orelse return;
    l.wanted = index;
    l.window.widget().relayout();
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
    // The one at the end is still seen then.
    const page = @max(2, s.list.?.shownRows()) - 1;
    switch (key) {
        // Between the last and the first one none is selected.
        .down => s.selectAndShow(if (s.index) |i| (if (i + 1 < n) i + 1 else null) else 0),
        .up => s.selectAndShow(if (s.index) |i| (if (0 < i) i - 1 else null) else n - 1),
        // These stop at the ends.
        .page_down => s.selectAndShow(@min(n - 1, if (s.index) |i| i + page else page)),
        .page_up => s.selectAndShow((s.index orelse n - 1) -| page),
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
    area: ScrollArea,
    /// To be seen after the next layout.
    wanted: ?usize = null,

    const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .layout = layout, .destroy = List.destroy };

    fn from(w: *Widget) *List {
        return @alignCast(@fieldParentPtr("window", w.asWindow().?));
    }

    fn destroy(w: *Widget) void {
        const l = List.from(w);
        l.window.deinit();
        app.gpa.destroy(l);
    }

    fn layout(w: *Widget) Error!void {
        const l = List.from(w);
        const inside = Popup.box.inset(.{}, .sized(w.rect.w, w.rect.h));
        const size: Widget.Size = .{ .w = 0, .h = @as(i32, @intCast(l.of.texts.items.len)) * rowHeight() };
        l.area.setLine(rowHeight());
        l.area.arrange(inside, size);
        if (l.wanted) |i| {
            l.area.reveal(.init(0, @as(i32, @intCast(i)) * rowHeight(), 0, rowHeight()));
            l.area.arrange(inside, size);
            l.wanted = null;
        }
        const bar = &l.area.vertical_bar.slider.widget;
        if (bar.visible()) try bar.layout();
        bar.layout_damage = .{};
        w.redraw();
    }

    fn row(l: *const List, index: usize) Rectangle {
        const v = l.area.view;
        return .init(v.x, v.y + @as(i32, @intCast(index)) * rowHeight() - l.area.y, v.w, rowHeight());
    }

    /// How many are seen as a whole.
    fn shownRows(l: *const List) usize {
        return @intCast(@divFloor(l.area.view.h, rowHeight()));
    }

    /// The first one that is seen, also if it is only a part of it.
    fn first(l: *const List) usize {
        return @intCast(@divFloor(l.area.y, rowHeight()));
    }

    fn atMouse(l: *const List) ?usize {
        if (!Widget.eventInside(l.area.view)) return null;
        const i: usize = @intCast(@divFloor(app.current.y - l.area.view.y + l.area.y, rowHeight()));
        return if (i < l.of.texts.items.len) i else null;
    }

    fn handle(w: *Widget, e: Event) bool {
        const l = List.from(w);
        const s = l.of;
        const now: [2]i32 = .{ app.current.x_root, app.current.y_root };
        // What is pushed there goes on there.
        if ((e == .enter or e == .move or e == .push) and l.area.send(e)) return true;
        switch (e) {
            .enter => s.mouse = now,
            .move, .drag => if (now[0] != s.mouse[0] or now[1] != s.mouse[1]) {
                s.mouse = now;
                s.select(l.atMouse());
            },
            .push => s.select(l.atMouse()),
            // This may destroy the field, and this list with it.
            .release => if (l.atMouse()) |i| s.choose(i) catch |err| app.fail(err),
            .mouse_wheel => {
                const old = l.area.y;
                if (!l.area.send(e)) _ = l.area.turn(0, app.current.dy);
                // Another one is below the mouse now, and a click takes that one.
                if (old != l.area.y) if (l.atMouse()) |i| s.select(i);
            },
            else => return false,
        }
        return true;
    }

    fn draw(w: *Widget, c: *Canvas) Error!void {
        const l = List.from(w);
        const all: Rectangle = .sized(w.rect.w, w.rect.h);
        c.setStyle(w.style, .{});
        const color = c.color;
        c.color = c.background;
        c.fillRect(all);
        c.color = color;
        try Popup.box.draw(c, all);
        try l.drawRows(w, c);
        try l.area.draw(c, true);
    }

    fn drawRows(l: *const List, w: *const Widget, c: *Canvas) Error!void {
        const s = l.of;
        try c.pushClip(l.area.view);
        defer c.popClip();
        for (l.first()..s.texts.items.len) |i| {
            const r = l.row(i);
            if (l.area.view.bottom() <= r.y) break;
            const t = s.texts.items[i];
            const detail = s.details.items[i];
            c.setStyle(w.style, .{});
            if (i == s.index) {
                const background = w.style.get(.selection_color);
                c.color = background;
                c.fillRect(r);
                c.color = w.style.get(.selection_text_color).contrast(background);
            }
            const inside: Rectangle = .init(r.x + 4, r.y, r.w - 8, r.h);
            // On a small screen the text is more important.
            const beside = @min(try detailWidth(detail), @max(0, inside.w - try textWidth(t)));
            {
                try c.pushClip(r);
                defer c.popClip();
                const place_of_text = Widget.placedIn(.init(inside.x, r.y, inside.w - beside, r.h), inside);
                try label_text.drawText(c, t, place_of_text, Widget.onScreen(.{ .raw_label = true, .align_left = true }));
            }
            if (beside == 0) continue;
            const other = Widget.placedIn(.init(inside.right() - beside, r.y, beside, r.h), inside);
            try c.pushClip(other);
            defer c.popClip();
            if (i != s.index) c.color = c.color.lerp(c.background, 0.35);
            try label_text.drawText(c, detail, other, Widget.onScreen(.{ .raw_label = true, .align_right = true }));
        }
    }
};
