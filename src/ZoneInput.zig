// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A field for a time zone. The user types a part of the name of a city or a country, and the list below it shows what fits,
//! with the time there. Behind a zone that is complete is its time, too.

const std = @import("std");
const app = @import("app.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label.zig");
const Calendar = @import("Calendar.zig");
const Canvas = @import("Canvas.zig");
const DateInput = @import("DateInput.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Moment = @import("Moment.zig");
const Style = @import("Style.zig");
const Suggestions = @import("Suggestions.zig");
const Time = @import("Time.zig");
const Widget = @import("Widget.zig");
const Zone = @import("Zone.zig");
const ZoneList = @import("ZoneList.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ZoneInput = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };

group: Group,
input: *Input,
zones: *ZoneList,
/// What the user calls "here", for the name of the day beside a time that is on another one.
here: *const Zone = &Zone.user,
/// Call redraw() after changing this, or relayout() if there is a layout.
shows_time: bool = true,
/// For all times, in UTC, instead of the real time.
now: ?Moment = null,
/// What the program was told last.
told: ?*const Zone = null,
/// The list is for those with the clocks of the user.
offers_near: bool = false,

const vtable: Widget.VTable = .{
    .draw = draw,
    .handle = handle,
    .measure = measure,
    .layout = layout,
    .destroy = destroy,
    .prefers_focus = true,
};

/// The label goes to the left of it. The list has to stay longer than the field, and several fields can have the same. This
/// calls back when value() is another one, also when it becomes null; with when.release only when the user is done with it.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8, zones: *ZoneList) Error!*ZoneInput {
    const z = try app.gpa.create(ZoneInput);
    z.* = .{ .group = .init(&vtable, rect, label), .input = undefined, .zones = zones };
    const w = &z.group.widget;
    w.style = &default_style;
    w.flags = .{ .align_left = true, .tab_to_focus = true };
    w.when = .{ .changed = true };
    errdefer w.destroy();
    z.input = try .create(&z.group, .{}, "");
    z.input.columns = 16;
    z.input.widget.style = &DateInput.input_style;
    z.input.widget.when = .{ .changed = true };
    z.input.widget.setCallback(typed, z);
    const s: *Suggestions = try .createFrom(z.input, find, z);
    s.around = w;
    try parent.add(w);
    return z;
}

fn from(w: *Widget) *ZoneInput {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const z = from(w);
    z.group.deinit();
    app.gpa.destroy(z);
}

/// Null if the field is empty or the text is no zone of the list, see isEmpty(). It stays valid as long as the list, and its
/// name is one such as "Europe/Berlin", for storing it.
pub fn value(z: *const ZoneInput) ?*const Zone {
    return z.zones.get(z.zones.indexOf(z.input.text()) orelse return null);
}

pub fn isEmpty(z: *const ZoneInput) bool {
    return std.mem.trim(u8, z.input.text(), " ").len == 0;
}

/// Takes a name such as "Europe/Berlin", and an empty one makes the field empty. One that the list does not have is added to it
/// if the system knows it. If not, the field shows it, but value() is null. Does not call back.
pub fn setValue(z: *ZoneInput, name: []const u8) Error!void {
    const index = try z.zones.request(name);
    _ = app.cancelPendingCallback(&z.group.widget);
    try z.input.setText(if (index) |i| z.zones.textOf(i) else name);
    z.told = z.value();
    z.group.widget.redraw();
}

fn typed(_: *Widget, data: ?*anyopaque) void {
    const z: *ZoneInput = @ptrCast(@alignCast(data.?));
    z.notify();
}

/// This may call back, so do nothing after it.
fn notify(z: *ZoneInput) void {
    const zone = z.value();
    if (zone == z.told) return;
    z.told = zone;
    const w = &z.group.widget;
    w.redraw();
    if (w.when.changed) return w.doCallback();
    w.flags.changed = true;
    if (w.when.release or w.when.enter_key) app.setPendingCallback(w);
}

fn momentNow(z: *const ZoneInput) Moment {
    return z.now orelse Zone.utc.now();
}

/// With the day if it is not that of the user.
fn writeTime(z: *const ZoneInput, zone: *const Zone, buffer: *[40]u8) []const u8 {
    const now = z.momentNow();
    const there = zone.fromUtc(now) orelse return "";
    var time: [11]u8 = undefined;
    const text = there.time.write(&time, false);
    const own = z.here.fromUtc(now) orelse now;
    const day = if (there.date.eql(own.date)) "" else Calendar.day_names[@backingInt(there.date.weekday())];
    return std.fmt.bufPrint(buffer, "{s}{s}{s}", .{ day, if (day.len == 0) "" else " ", text }) catch text_only: {
        // The program has long names for the days.
        break :text_only std.fmt.bufPrint(buffer, "{s}", .{text}) catch unreachable;
    };
}

fn find(s: *Suggestions, text: []const u8, data: ?*anyopaque) Error!void {
    const z: *ZoneInput = @ptrCast(@alignCast(data.?));
    if (z.offers_near or z.isEmpty()) return z.findNear(s);
    var search = z.zones.search(text);
    while (!s.isFull()) try z.suggest(s, search.next() orelse return);
}

/// Those where the clocks show the same as here, now and in half a year.
fn findNear(z: *ZoneInput, s: *Suggestions) Error!void {
    const now = z.momentNow().number();
    const later = now + 182 * Time.day;
    for (0..z.zones.places.items.len) |i| {
        if (s.isFull()) return;
        const zone = z.zones.get(i) orelse continue;
        if (zone.offsetAt(now) == z.here.offsetAt(now) and zone.offsetAt(later) == z.here.offsetAt(later)) try z.suggest(s, i);
    }
}

fn suggest(z: *ZoneInput, s: *Suggestions, index: usize) Error!void {
    const zone = z.zones.get(index) orelse return;
    const country = z.zones.places.items[index].country;
    var time: [40]u8 = undefined;
    var buffer: [120]u8 = undefined;
    const detail = std.fmt.bufPrint(&buffer, "{s}{s}{s}", .{ country, if (country.len == 0) "" else "  ", z.writeTime(zone, &time) }) catch "";
    try s.addWith(z.zones.textOf(index), detail);
}

/// For the time behind the text, with the longest day that there is.
fn timeWidth(z: *const ZoneInput) Error!i32 {
    if (!z.shows_time) return 0;
    const w = &z.group.widget;
    var time: [11]u8 = undefined;
    const text = Time.init(20, 0, 0).?.write(&time, false);
    var widest: i32 = 0;
    for (Calendar.day_names) |name| {
        var buffer: [40]u8 = undefined;
        widest = @max(widest, try width(w, std.fmt.bufPrint(&buffer, "{s} {s}", .{ name, text }) catch continue));
    }
    return widest + w.scaled(8);
}

fn width(w: *const Widget, text: []const u8) Error!i32 {
    const size = try label_text.measureWith(w.style.get(.text_font), w.style.get(.text_size), text, 0, .{ .raw_label = true });
    return size.w;
}

/// Where the time is.
fn timePlace(z: *const ZoneInput) Error!Rectangle {
    const w = &z.group.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    // The text is more important.
    const room = std.math.clamp(try z.timeWidth(), 0, @max(0, @divTrunc(r.w, 2)));
    return Widget.placedIn(.init(r.right() - room, r.y, room, r.h), r);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const z = from(@constCast(w));
    // Its padding is enough for the box around it, too.
    const size = try z.input.widget.measure();
    return .{ .w = size.w + try z.timeWidth(), .h = size.h };
}

fn layout(w: *Widget) Error!void {
    const z = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const beside = try z.timePlace();
    z.input.widget.resize(Widget.placedIn(.init(r.x, r.y, r.w - beside.w, r.h), r));
    try z.group.layoutChildren();
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const z = from(w);
    w.flags.highlight = false;
    const all = w.damage.own();
    if (all) {
        try w.drawBox(c);
        try z.drawTime(c);
    }
    const field = &z.input.widget;
    if (all) field.damage = .{ .all = true, .expose = true };
    if (field.damage.any()) try Group.drawChild(field, c);
}

fn drawTime(z: *ZoneInput, c: *Canvas) Error!void {
    const w = &z.group.widget;
    w.removeTimeout();
    if (!z.shows_time) return;
    const zone = z.value() orelse return;
    if (z.now == null) {
        const minute = 60 * std.time.ns_per_s;
        const left: f64 = @floatFromInt(minute - @mod(std.Io.Clock.real.now(app.io).nanoseconds, minute));
        // A bit later, so that it is not still the same minute.
        try w.addTimeout(left / std.time.ns_per_s + 0.002);
    }
    const r = try z.timePlace();
    var buffer: [40]u8 = undefined;
    const text = z.writeTime(zone, &buffer);
    c.setStyle(w.style, .{ .inactive_r = !w.reallyActive() });
    c.color = c.color.lerp(c.background, 0.35);
    try c.pushClip(r);
    defer c.popClip();
    const gap = w.scaled(4);
    const inside: Rectangle = .init(r.x + gap, r.y, r.w - 2 * gap, r.h);
    try label_text.drawText(c, text, inside, Widget.onScreen(.{ .raw_label = true, .align_right = true }));
}

/// Shows the list with the zones that have the clocks of the user, unless a part of a name was typed.
fn open(z: *ZoneInput) void {
    z.offers_near = z.value() != null;
    defer z.offers_near = false;
    z.input.suggestions.?.open() catch |err| app.fail(err);
}

fn handle(w: *Widget, e: Event) bool {
    const z = from(w);
    switch (e) {
        .push => if (Widget.eventInside(z.timePlace() catch .{})) {
            _ = z.input.widget.takeFocus();
            return true;
        },
        .shortcut => if (w.reallyVisible() and w.testShortcut() and z.input.widget.takeFocus()) {
            z.input.select(z.input.text().len, 0);
            return true;
        },
        .timeout => {
            w.redraw();
            return true;
        },
        .key => switch (app.current.key) {
            .down => {
                z.open();
                return true;
            },
            .enter, .keypad_enter => if (w.when.enter_key) {
                z.input.select(z.input.text().len, 0);
                if (app.cancelPendingCallback(w) or w.when.not_changed) w.doCallback();
                return true;
            },
            else => {},
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}
