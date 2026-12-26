// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Buttons beside each other, one of which is chosen, such as "Day", "Week" and "Month". For a few short choices that should all
//! be seen. For more of them see Menu.zig as a .choice, and TabGroup.zig for pages.

const app = @import("app.zig");
const Button = @import("Button.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ChoiceBar = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };
/// Of the buttons.
pub var button_style: Style = .{ .parent = &Button.default_style };

group: Group,
/// The one that was chosen last. Only to compare with, as it may be gone.
known: ?*const Widget = null,

const vtable: Widget.VTable = .{ .draw = Group.drawWidget, .handle = handle, .layout = layout, .measure = measure, .destroy = destroy };

/// Calls back when the user chooses another one. The tab key goes to the one that is chosen, and the arrow keys choose
/// the ones beside it.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*ChoiceBar {
    const b = try app.gpa.create(ChoiceBar);
    b.* = .{ .group = .init(&vtable, rect, label) };
    const w = &b.group.widget;
    errdefer w.destroy();
    w.style = &default_style;
    w.flags.align_top = false;
    w.flags.align_left = true;
    b.group.resizable = .none;
    try parent.add(w);
    return b;
}

fn from(w: *Widget) *ChoiceBar {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    b.group.deinit();
    app.gpa.destroy(b);
}

/// At the end. The button is for a tooltip, a picture, or to deactivate or hide it. Its callback is taken.
pub fn add(b: *ChoiceBar, label: []const u8) Error!*Button {
    const new: *Button = try .create(&b.group, .{}, label);
    new.widget.type = .radio;
    new.widget.style = &button_style;
    new.widget.setCallback(clicked, b);
    // Another one may have been there.
    if (b.known == &new.widget) b.known = null;
    b.setStop();
    return new;
}

/// The number of the one that is chosen. Null if none is, as at first.
pub fn value(b: *const ChoiceBar) ?usize {
    for (b.group.children.items, 0..) |child, i| if (child.flags.state) return i;
    return null;
}

/// Null for none. Does not call back.
pub fn choose(b: *ChoiceBar, index: ?usize) void {
    for (b.group.children.items, 0..) |child, i| _ = child.setState(i == index);
    b.known = b.chosen();
    b.setStop();
}

fn chosen(b: *const ChoiceBar) ?*Widget {
    return if (b.value()) |i| b.group.children.items[i] else null;
}

/// There is one stop for the tab key. If the focus is in here it goes there, as the arrow keys begin at it.
fn setStop(b: *ChoiceBar) void {
    var stop: ?*Widget = b.chosen();
    if (stop) |w| if (!w.takesEvents()) {
        stop = null;
    };
    for (b.group.children.items) |child| {
        if (stop == null and child.takesEvents()) stop = child;
        child.flags.tab_to_focus = child == stop;
    }
    if (stop) |w| if (b.group.find(app.focus()) != null) {
        _ = w.takeFocus();
    };
}

/// This may destroy it.
fn clicked(_: *Widget, data: ?*anyopaque) void {
    const b: *ChoiceBar = @ptrCast(@alignCast(data.?));
    const now = b.chosen();
    b.setStop();
    if (now == b.known) return;
    b.known = now;
    b.group.widget.doCallback();
}

fn measure(w: *const Widget) Error!Widget.Size {
    const b = from(@constCast(w));
    var each: Widget.Size = .{ .w = 0, .h = 0 };
    var count: i32 = 0;
    for (b.group.children.items) |child| if (child.visible()) {
        const size = try child.measure();
        each = .{ .w = @max(each.w, size.w), .h = @max(each.h, size.h) };
        count += 1;
    };
    const free = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = count * each.w + 1000 - free.w, .h = each.h + 1000 - free.h };
}

/// All are as wide as each other.
fn layout(w: *Widget) Error!void {
    const b = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h));
    var count: i32 = 0;
    for (b.group.children.items) |child| count += @intFromBool(child.visible());
    var i: i32 = 0;
    for (b.group.children.items) |child| if (child.visible()) {
        const left = @divFloor(r.w * i, count);
        i += 1;
        child.resize(Widget.placedIn(.init(r.x + left, r.y, @divFloor(r.w * i, count) - left, r.h), r));
    };
    try b.group.layoutChildren();
}

fn handle(w: *Widget, e: Event) bool {
    const b = from(w);
    // One may have been hidden or shown.
    if (e == .focus) b.setStop();
    if (e == .key) if (b.move()) |moved| return moved;
    return Group.handleWidget(w, e);
}

/// With the arrow keys. Null if it is another key.
fn move(b: *ChoiceBar) ?bool {
    const m = app.current.modifiers;
    if (m.alt or m.ctrl or m.meta or m.shift) return null;
    const right = switch (app.readingKey()) {
        .left => false,
        .right => true,
        else => return null,
    };
    const all = b.group.children.items;
    var i = b.group.find(app.focus()) orelse return null;
    while (true) {
        // At the end nothing happens, as the focus would leave it otherwise.
        if (if (right) i + 1 == all.len else i == 0) return true;
        i = if (right) i + 1 else i - 1;
        if (all[i].takesEvents()) break;
    }
    all[i].setOnly();
    clicked(all[i], b);
    return true;
}
