// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What AppointmentForm and TaskForm have in common.

const std = @import("std");
const flitz = @import("flitz");
const app = flitz.app;
const dialog = flitz.dialog;
const layouts = flitz.layout;
const Button = flitz.Button;
const Menu = flitz.Menu;
const Reminders = @import("Reminders.zig");
const Widget = flitz.Widget;
const Window = flitz.Window;
const Zone = @import("Zone.zig");
const ZoneInput = @import("ZoneInput.zig");
const ZoneList = @import("ZoneList.zig");

const Error = Widget.Error;

/// Also true for one that only the program knows, or not even that, as long as the user leaves it alone.
pub fn isZoneKnown(field: *const ZoneInput, given: ?*const Zone, given_name: []const u8) bool {
    if (field.isEmpty() or field.value() != null) return true;
    return std.mem.eql(u8, field.input.text(), if (given) |z| z.name else given_name);
}

// Reminders

/// What the minutes are before.
pub const Anchor = enum { start, due };

/// Minutes, see Planner.Entry.reminders.
fn offered(all_day: bool) []const i32 {
    const day = 24 * 60;
    // On the day at 9 o'clock, and some days before at the same time.
    const nine = -9 * 60;
    return if (all_day) &.{ nine, nine + day, nine + 2 * day, nine + 7 * day } else &.{ 0, 5, 10, 15, 30, 60, 2 * 60, day, 2 * day, 7 * day };
}

/// The first item is for none, then come those that are offered, and at last these if they are not among them. Returns what that
/// last one stands for.
pub fn showReminders(m: *Menu, now: []const i32, all_day: bool, anchor: Anchor) Error![]const i32 {
    m.item = null;
    m.group.clear();
    _ = try m.add(Reminders.texts.none, null, null);
    var index: ?usize = if (now.len == 0) 0 else null;
    var text: std.Io.Writer.Allocating = .init(app.gpa);
    defer text.deinit();
    for (offered(all_day), 1..) |minutes, i| {
        if (now.len == 1 and now[0] == minutes) index = i;
        text.clearRetainingCapacity();
        describe(&text.writer, minutes, all_day, anchor) catch return error.OutOfMemory;
        _ = try m.add(text.written(), null, null);
    }
    const is_other = index == null;
    if (is_other) {
        text.clearRetainingCapacity();
        for (now, 0..) |minutes, i| {
            if (0 < i) text.writer.writeAll(", ") catch return error.OutOfMemory;
            describe(&text.writer, minutes, all_day, anchor) catch return error.OutOfMemory;
        }
        _ = try m.add(text.written(), null, null);
        index = m.group.children.items.len - 1;
    }
    m.setValue(index);
    m.widget().relayout();
    return if (is_other) now else &.{};
}

fn describe(to: *std.Io.Writer, minutes: i32, all_day: bool, anchor: Anchor) std.Io.Writer.Error!void {
    return switch (anchor) {
        .start => Reminders.describe(to, minutes, all_day),
        .due => Reminders.describeDue(to, minutes, all_day),
    };
}

/// With what showReminders() has returned.
pub fn chosenReminders(m: *const Menu, all_day: bool, given: []const i32) []const i32 {
    const i = m.value() orelse 0;
    const all = offered(all_day);
    if (i == 0) return &.{};
    return if (i <= all.len) all[i - 1 ..][0..1] else given;
}

/// The user has turned whole days on or off, and ten minutes before a whole day would be in the night. "other" has those of before
/// that.
pub fn otherReminders(old: []const i32, other: *?[]const i32, all_day: bool) []const i32 {
    const usual = offered(all_day)[if (all_day) 0 else 2..][0..1];
    defer other.* = old;
    return other.* orelse if (old.len == 0) old else usual;
}

// The window

fn larger(a: Widget.Size, b: Widget.Size) Widget.Size {
    return .{ .w = @max(a.w, b.w), .h = @max(a.h, b.h) };
}

/// How large a widget around a form has to be with all that it can show. "notes" are the texts for the line below. The first of the
/// anchors is that of now. Afterwards the form has to show again which times it has, and its note.
pub fn measureIn(f: anytype, around: *const Widget, can_repeat: bool, anchors: []const Anchor, notes: []const []const u8) Error!Widget.Size {
    var most = if (can_repeat) try f.repeat.measureIn(around) else try around.measure();
    for (notes) |text| {
        f.note.setLabel(text);
        most = larger(most, try around.measure());
    }
    const index = f.reminder.value();
    for (anchors) |anchor| for ([_]bool{ false, true }) |all_day| {
        _ = try showReminders(f.reminder, &.{}, all_day, anchor);
        most = larger(most, try around.measure());
    };
    // The given ones are there also if the user has chosen another one.
    _ = try showReminders(f.reminder, if (f.given_reminders.len == 0) f.given.reminders else f.given_reminders, f.given.all_day, anchors[0]);
    f.reminder.setValue(index);
    return most;
}

pub fn Answer(comptime T: type) type {
    return union(enum) {
        canceled,
        /// The program should remove it.
        remove,
        /// The user is done with it. The name, the place and the text are new, and all else that it points to is what was given.
        done: T,
    };
}

/// Waits until the user is done with a form in a window of its own. "set" and "get" are functions of the form. With the text for it
/// there is a button to remove the thing.
pub fn ask(
    comptime Form: type,
    comptime T: type,
    comptime set: fn (*Form, T) Error!void,
    comptime get: fn (*const Form) T,
    gpa: std.mem.Allocator,
    title: []const u8,
    about: T,
    zones: *ZoneList,
    remove: ?[]const u8,
) app.Error!Answer(T) {
    const Question = struct {
        form: *Form,
        ok: *Button,
        remove: ?*Button = null,
        chosen: enum { canceled, remove, done } = .canceled,

        fn update(_: *Widget, data: ?*anyopaque) void {
            const q: *@This() = @ptrCast(@alignCast(data.?));
            if (q.form.isComplete()) q.ok.widget.activate() else q.ok.widget.deactivate();
        }

        fn push(w: *Widget, data: ?*anyopaque) void {
            const q: *@This() = @ptrCast(@alignCast(data.?));
            if (w == &q.ok.widget) q.chosen = .done;
            if (q.remove) |b| if (w == &b.widget) {
                q.chosen = .remove;
            };
            w.topWindow().?.hide();
        }
    };
    const window: *Window = try .create(0, 0, title);
    defer window.destroy();
    const g = &window.group;
    var q: Question = .{ .form = try .create(g, .{}, "", zones), .ok = undefined };
    try set(q.form, about);
    q.form.group.widget.setCallback(Question.update, &q);
    if (remove) |label| q.remove = try .create(g, .{}, label);
    q.ok = try .createReturn(g, .{}, dialog.ok);
    const cancel: *Button = try .create(g, .{}, dialog.cancel);
    var all = [_]*Widget{ &q.ok.widget, &cancel.widget, undefined };
    if (q.remove) |b| all[2] = &b.widget;
    const buttons = all[0..if (q.remove == null) 2 else 3];
    for (buttons) |b| b.setCallback(Question.push, &q);
    try layouts.sameWidth(buttons);
    const end = [_]layouts.Cell{ layouts.grow(layouts.space), layouts.fixed(q.ok), layouts.fixed(cancel) };
    const row = if (q.remove) |b| layouts.row(&(.{layouts.fixed(b)} ++ end)) else layouts.row(&end);
    try g.setLayout(layouts.column(&.{ layouts.grow(q.form), layouts.fixed(row) }), .{ .spacing = 10, .border = 10 });
    Question.update(&q.form.group.widget, &q);
    q.form.name.select(q.form.name.text().len, 0);
    // It keeps this size when the user turns on what is hidden now. Until then the text has the room.
    const size = try q.form.measureIn(window.widget());
    window.widget().resize(.sized(size.w, size.h));
    try window.exec();
    switch (q.chosen) {
        .canceled => return .canceled,
        .remove => return .remove,
        .done => {},
    }
    var e = get(q.form);
    e.name = try gpa.dupe(u8, e.name);
    errdefer gpa.free(e.name);
    e.place = try gpa.dupe(u8, e.place);
    errdefer gpa.free(e.place);
    e.about = try gpa.dupe(u8, e.about);
    return .{ .done = e };
}
