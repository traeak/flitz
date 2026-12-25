// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A bar for finding and replacing something in a TextDisplay. It finds while the user types, and shows how many there are.
//! It is hidden until open() is called.

const std = @import("std");
const app = @import("app.zig");
const layouts = @import("Layout.zig");
const Event = @import("event.zig").Event;
const Button = @import("Button.zig");
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const TextBuffer = @import("TextBuffer.zig");
const TextDisplay = @import("TextDisplay.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const FindBar = @This();

const Error = Widget.Error;

/// Change these for another language, before the first bar is created.
pub const Texts = struct {
    find: []const u8 = "&Find:",
    replace_with: []const u8 = "Replace &with:",
    match_case: []const u8 = "&Match case",
    replace: []const u8 = "&Replace",
    replace_all: []const u8 = "Replace &all",
    /// These appear when the mouse rests on a button.
    previous: []const u8 = "The one before (Shift+F3)",
    next: []const u8 = "The next one (F3)",
    close: []const u8 = "Close (Escape)",
    /// Such as in "3 of 17", "17 found" and "17 replaced".
    of: []const u8 = "of",
    found: []const u8 = "found",
    replaced: []const u8 = "replaced",
    nothing: []const u8 = "Not found",
};
pub var texts: Texts = .{};

pub var default_style: Style = .{ .parent = &Style.default };

/// It does not count further than this.
const most = 1000;

group: Group,
/// Change it with setDisplay().
display: ?*TextDisplay,
field: *Input,
replacement: *Input,
previous: *Button,
next: *Button,
count: *Widget,
match_case: *Button,
close_button: *Button,
replace_one: *Button,
replace_all: *Button,
/// Typing finds from here on.
from_place: usize = 0,

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = handle,
    .measure = measure,
    .layout = Group.layoutWidget,
    .destroy = destroy,
};
const field_vtable: Widget.VTable = keys: {
    var v = Input.vtable;
    v.handle = handleField;
    break :keys v;
};

/// The display must not be destroyed before this, except together with the window, or after setDisplay(null).
pub fn create(parent: *Group, rect: Rectangle, display: ?*TextDisplay) Error!*FindBar {
    const b = try app.gpa.create(FindBar);
    b.* = .{
        .group = .init(&vtable, rect, ""),
        .display = display,
        .field = undefined,
        .replacement = undefined,
        .previous = undefined,
        .next = undefined,
        .count = undefined,
        .match_case = undefined,
        .close_button = undefined,
        .replace_one = undefined,
        .replace_all = undefined,
    };
    const g = &b.group;
    g.widget.style = &default_style;
    g.widget.flags.invisible = true;
    errdefer g.widget.destroy();
    b.field = try .create(g, .{}, texts.find);
    b.previous = try .create(g, .{}, "@8>");
    b.next = try .create(g, .{}, "@2>");
    b.count = try .create(g, .{}, "");
    b.match_case = try .createCheck(g, .{}, texts.match_case);
    b.close_button = try .create(g, .{}, "@45+");
    b.replacement = try .create(g, .{}, texts.replace_with);
    b.replace_one = try .create(g, .{}, texts.replace);
    b.replace_all = try .create(g, .{}, texts.replace_all);
    for ([_]*Input{ b.field, b.replacement }) |i| i.widget.vtable = &field_vtable;
    b.field.widget.when = .{ .changed = true };
    b.field.widget.setCallback(typed, b);
    b.match_case.widget.setCallback(typed, b);
    for ([_]*Button{ b.previous, b.next, b.close_button, b.replace_one, b.replace_all }) |button| button.widget.setCallback(pushed, b);
    b.previous.widget.tooltip = texts.previous;
    b.next.widget.tooltip = texts.next;
    b.close_button.widget.tooltip = texts.close;
    try b.count.setStyle(.box, &boxes.none.symbol);
    b.count.flags = .{ .output = true, .align_left = true, .align_inside = true, .raw_label = true };
    try g.setLayout(layouts.column(&.{
        layouts.fixed(layouts.row(&.{
            layouts.grow(b.field),       layouts.fixed(b.previous),     layouts.fixed(b.next), layouts.fixed(b.count),
            layouts.fixed(b.match_case), layouts.fixed(b.close_button),
        })),
        layouts.fixed(layouts.row(&.{ layouts.grow(b.replacement), layouts.fixed(b.replace_one), layouts.fixed(b.replace_all) })),
    }), .{ .border = 0 });
    b.showReplacing(false);
    try b.tell();
    try parent.add(&g.widget);
    return b;
}

fn from(w: *Widget) *FindBar {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    b.group.deinit();
    app.gpa.destroy(b);
}

/// Another one, such as after the user has gone to another tab.
pub fn setDisplay(b: *FindBar, display: ?*TextDisplay) Error!void {
    if (display == b.display) return;
    b.display = display;
    b.from_place = 0;
    if (display) |d| {
        b.from_place = @min(d.cursor, d.mark);
        if (!d.editable) b.showReplacing(false);
    }
    try b.tell();
}

fn showReplacing(b: *FindBar, on: bool) void {
    for ([_]*Widget{ &b.replacement.widget, &b.replace_one.widget, &b.replace_all.widget }) |w| if (on) w.show() else w.hide();
}

/// Shows the bar, for the menu item that finds something, or replaces it. That is only possible in an editor. What is selected
/// is what to find, unless it is more than a line.
pub fn open(b: *FindBar, replaces: bool) Error!void {
    const d = b.display orelse return;
    const chosen = d.selected();
    b.from_place = @min(d.cursor, d.mark);
    if (0 < chosen.len and chosen.len <= 200 and std.mem.findScalar(u8, chosen, '\n') == null) try b.field.setText(chosen);
    b.field.select(b.field.text().len, 0);
    b.showReplacing(replaces and d.editable);
    b.group.widget.show();
    _ = b.field.widget.takeFocus();
    try b.tell();
}

/// Hides it, and goes back to the text.
pub fn close(b: *FindBar) void {
    // In a hidden widget there would be nothing with the focus.
    if (b.group.widget.contains(app.focus() orelse &b.group.widget)) if (b.display) |d| {
        _ = d.group.widget.takeFocus();
    };
    b.group.widget.hide();
}

fn options(b: *const FindBar) TextBuffer.Search {
    return .{ .match_case = b.match_case.value() };
}

const Which = enum { typed, next, previous };

/// Selects the next one in the text, or the one before. After the last one it starts over. False if there is none.
pub fn find(b: *FindBar, which: Which) Error!bool {
    const d = b.display orelse return false;
    const needle = b.field.text();
    const text = d.buffer;
    var how = b.options();
    const found = switch (which) {
        .typed => text.find(needle, @min(b.from_place, text.len()), how) orelse text.find(needle, 0, how),
        .next => text.find(needle, @max(d.cursor, d.mark), how) orelse text.find(needle, 0, how),
        .previous => before: {
            how.backwards = true;
            break :before text.find(needle, @min(d.cursor, d.mark), how) orelse text.find(needle, text.len(), how);
        },
    };
    if (found) |at| {
        d.select(at + needle.len, at);
        if (which != .typed) b.from_place = at;
    } else if (which == .typed) {
        // What was found for a shorter text.
        const at = @min(b.from_place, text.len());
        d.select(at, at);
    }
    try b.tell();
    return found != null;
}

fn isFoundSelected(b: *FindBar, d: *TextDisplay) bool {
    const needle = b.field.text();
    const at = @min(d.cursor, d.mark);
    return 0 < needle.len and d.selected().len == needle.len and d.buffer.find(needle, at, b.options()) == at;
}

/// Replaces the one that is selected and goes to the next one. If none is selected, this only finds one. The callback of the
/// display must not destroy this bar.
pub fn replace(b: *FindBar) Error!void {
    const d = b.display orelse return;
    if (!d.editable) return;
    if (b.isFoundSelected(d)) {
        // Undone by itself.
        d.buffer.endStep();
        try d.insert(b.replacement.text());
        _ = try b.find(.next);
        return;
    }
    // Beginning with the cursor, and not after it.
    const at = @min(d.cursor, d.mark);
    d.select(at, at);
    _ = try b.find(.next);
}

/// Replaces all of them in one step for undo. Returns how many there were. The callback of the display must not destroy
/// this bar.
pub fn replaceAll(b: *FindBar) Error!usize {
    const d = b.display orelse return 0;
    const needle = b.field.text();
    if (!d.editable or needle.len == 0) return 0;
    const how = b.options();
    const start = d.buffer.find(needle, 0, how) orelse {
        try b.tell();
        return 0;
    };
    var new: std.ArrayList(u8) = .empty;
    defer new.deinit(app.gpa);
    var n: usize = 0;
    var end = start;
    var at: ?usize = start;
    while (at) |place| : (at = d.buffer.find(needle, end, how)) {
        try new.appendSlice(app.gpa, d.buffer.slice(end, place));
        try new.appendSlice(app.gpa, b.replacement.text());
        end = place + needle.len;
        n += 1;
    }
    d.buffer.endStep();
    try d.replace(start, end, new.items);
    d.buffer.endStep();
    b.from_place = 0;
    var buffer: [100]u8 = undefined;
    try b.say(std.fmt.bufPrint(&buffer, "{d} {s}", .{ n, texts.replaced }) catch texts.replaced, false);
    return n;
}

fn say(b: *FindBar, text: []const u8, is_red: bool) Error!void {
    if (!std.mem.eql(u8, b.count.label, text)) try b.count.copyLabel(text);
    // Not a color of its own as long as there is something, as themes may have another one.
    if (is_red) return b.field.widget.setStyle(.text_color, .red);
    const own = b.field.widget.own_style orelse return;
    own.text_color = null;
    b.field.widget.redraw();
}

/// Shows how many there are.
fn tell(b: *FindBar) Error!void {
    const needle = b.field.text();
    const d = b.display;
    const buttons = [_]*Button{ b.previous, b.next, b.replace_one, b.replace_all };
    for (buttons) |button| if (d == null or needle.len == 0) button.widget.deactivate() else button.widget.activate();
    if (d == null or needle.len == 0) return b.say("", false);
    const how = b.options();
    const chosen = if (b.isFoundSelected(d.?)) @min(d.?.cursor, d.?.mark) else null;
    var n: usize = 0;
    var number: ?usize = null;
    var at = d.?.buffer.find(needle, 0, how);
    while (at) |place| : (at = d.?.buffer.find(needle, place + needle.len, how)) {
        if (n == most) break;
        n += 1;
        if (place == chosen) number = n;
    }
    if (n == 0) return b.say(texts.nothing, true);
    const more = if (at != null) "+" else "";
    var buffer: [100]u8 = undefined;
    try b.say((if (number) |i|
        std.fmt.bufPrint(&buffer, "{d} {s} {d}{s}", .{ i, texts.of, n, more })
    else
        std.fmt.bufPrint(&buffer, "{d}{s} {s}", .{ n, more, texts.found })) catch "", false);
}

fn typed(_: *Widget, data: ?*anyopaque) void {
    const b: *FindBar = @ptrCast(@alignCast(data.?));
    _ = b.find(.typed) catch |err| return app.fail(err);
}

fn pushed(w: *Widget, data: ?*anyopaque) void {
    const b: *FindBar = @ptrCast(@alignCast(data.?));
    b.push(w) catch |err| app.fail(err);
}

fn push(b: *FindBar, w: *Widget) Error!void {
    if (w == &b.close_button.widget) return b.close();
    if (w == &b.replace_one.widget) return b.replace();
    if (w == &b.replace_all.widget) _ = try b.replaceAll() else _ = try b.find(if (w == &b.next.widget) .next else .previous);
}

/// The keys that are for the bar and not for the field, which would undo something with the escape key.
fn useKey(b: *FindBar, w: *Widget) Error!bool {
    const m = app.current.modifiers;
    if (m.ctrl or m.alt or m.meta) return false;
    switch (app.current.key) {
        // What is between them has keys of its own.
        .tab => return !m.shift and w == &b.field.widget and b.replacement.widget.takeFocus(),
        .escape => b.close(),
        .enter, .keypad_enter => if (w == &b.replacement.widget) try b.replace() else if (w == &b.field.widget) {
            _ = try b.find(if (m.shift) .previous else .next);
        } else return false,
        else => return false,
    }
    return true;
}

fn handleField(w: *Widget, e: Event) bool {
    if (e == .key) {
        const b: *FindBar = @alignCast(@fieldParentPtr("group", w.parent.?));
        if (b.useKey(w) catch |err| failed: {
            app.fail(err);
            break :failed true;
        }) return true;
    }
    return Input.vtable.handle(w, e);
}

fn handle(w: *Widget, e: Event) bool {
    const b = from(w);
    const m = app.current.modifiers;
    switch (e) {
        .key => if (b.useKey(w) catch false) return true,
        .shortcut => {
            // Groups send it to hidden widgets, too, but nobody expects that something is replaced then.
            if (!w.reallyVisible()) return false;
            if (app.current.key == .f3 and !m.ctrl and !m.alt and !m.meta) {
                _ = b.find(if (m.shift) .previous else .next) catch |err| app.fail(err);
                return true;
            }
            return for (b.group.children.items) |child| {
                if (child.visible() and child.send(e)) break true;
            } else false;
        },
        // The text may have changed since then.
        .focus_change => b.tell() catch |err| app.fail(err),
        .unfocus => b.say("", false) catch |err| app.fail(err),
        else => {},
    }
    return Group.handleWidget(w, e);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const b = from(@constCast(w));
    // For the longest ones, so that nothing moves.
    const s = b.count.style;
    var width: f32 = 0;
    var buffer: [100]u8 = undefined;
    for ([_][]const u8{
        std.fmt.bufPrint(&buffer, "{d} {s} {d}+", .{ most, texts.of, most }) catch "",
        texts.nothing,
    }) |text| width = @max(width, try app.fonts.width(s.get(.label_font), s.get(.label_size), text));
    b.count.wanted.w = @as(i32, @intFromFloat(@ceil(width))) + 8;
    return Group.measureWidget(w);
}
