// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A row of buttons. Those that have no room are in a menu, which a small arrow at the end opens. Put it at a side of a
//! PackedGroup, or in a cell of a layout that grows; set "Widget.side" to .left or .right for an upright one.
//!
//! Any widget can be in it, usually those of Button.createHighlight, and a Divider between them. Only buttons and dividers
//! can be in the menu. Another widget that has no room cannot be used until the bar is longer.

const std = @import("std");
const app = @import("app.zig");
const Button = @import("Button.zig");
const Divider = @import("items.zig").Divider;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Item = @import("items.zig").Item;
const Menu = @import("Menu.zig");
const PackedGroup = @import("PackedGroup.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const label_text = @import("label_text.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ToolBar = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.flat.symbol, .color = .gray75 };
/// For the arrow at the end.
pub var more_style: Style = .{ .parent = &Style.default, .button_box = &boxes.highlight_up.symbol, .color = .gray75, .leading = 4 };

/// Appears when the mouse rests on the arrow. Change it for another language, before the first bar is created.
pub var more_text: []const u8 = "More";

group: Group,
/// Opens what has no room. It is the last child, and has no room itself while everything else has.
more: *Menu,
/// Between the children, and around them, for labels of the normal size. See Widget.scaled. Call relayout() after changing these.
spacing: i32 = 2,
border: i32 = 2,

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = handle,
    .layout = layout,
    .measure = measure,
    .destroy = destroy,
};

pub fn create(parent: *Group, rect: Rectangle) Error!*ToolBar {
    const b = try app.gpa.create(ToolBar);
    b.* = .{ .group = .init(&vtable, rect, ""), .more = undefined };
    const g = &b.group;
    g.resizable = .none;
    g.mirrors = true;
    g.skips_empty = true;
    g.widget.style = &default_style;
    errdefer g.widget.destroy();
    b.more = try .create(.button, g, .{}, "");
    b.more.drops_down = true;
    b.more.fills = .{ .function = fillMenu };
    const w = b.more.widget();
    w.style = &more_style;
    w.tooltip = more_text;
    try parent.add(&g.widget);
    return b;
}

fn from(w: *Widget) *ToolBar {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    b.group.deinit();
    app.gpa.destroy(b);
}

/// Whether there is room for a child now.
pub fn hasRoom(child: *const Widget) bool {
    return !child.rect.isEmpty();
}

fn along(across: bool, size: Widget.Size) i32 {
    return if (across) size.w else size.h;
}

/// Only the arrow along the bar, or a window could not become smaller than all the buttons. It does not depend on what has
/// room now.
fn measure(w: *const Widget) Error!Widget.Size {
    const g: *const Group = @alignCast(@fieldParentPtr("widget", w));
    const b: *const ToolBar = @alignCast(@fieldParentPtr("group", g));
    const across = w.side.isHorizontal();
    const arrow = try b.more.widget().measure();
    var thick = along(!across, arrow);
    for (g.children.items) |child| if (child.visible()) {
        thick = @max(thick, along(!across, try PackedGroup.wholeSize(child)));
    };
    const length = along(across, arrow);
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{
        .w = (if (across) length else thick) + 2 * w.scaled(b.border) + 1000 - inside.w,
        .h = (if (across) thick else length) + 2 * w.scaled(b.border) + 1000 - inside.h,
    };
}

fn layout(w: *Widget) Error!void {
    const b = from(w);
    try Widget.layoutDefault(w);
    const across = w.side.isHorizontal();
    const area = w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h)).inset(w.scaled(b.border));
    const spacing = w.scaled(b.spacing);
    const more = b.more.widget();
    b.keepLast(more);
    const all = b.group.children.items;

    var needed: i32 = 0;
    for (all) |child| if (child != more and child.visible()) {
        needed += along(across, try PackedGroup.wholeSize(child)) + spacing;
    };
    const room = if (across) area.w else area.h;
    const all_fit = needed - spacing <= room;
    const arrow = along(across, try more.measure());
    const end = if (all_fit) room else room - arrow - spacing;

    var at: i32 = 0;
    var is_full = false;
    var is_used = false;
    for (all) |child| {
        if (child == more or !child.visible()) continue;
        const length = along(across, try PackedGroup.wholeSize(child));
        // What comes after it does not go before it.
        if (end < at + length) is_full = true;
        if (is_full) {
            if (Button.of(child) != null) is_used = true;
            try giveNoRoom(child);
            continue;
        }
        try PackedGroup.place(child, slot(area, across, at, length));
        at += length + spacing;
    }
    if (is_used) more.resize(slot(area, across, room - arrow, arrow)) else try giveNoRoom(more);
    try b.group.layoutChildren();
}

/// So that the tab key goes there after the buttons, however many were added since then.
fn keepLast(b: *ToolBar, more: *Widget) void {
    const g = &b.group;
    const all = g.children.items;
    const at = g.find(more).?;
    if (at + 1 == all.len) return;
    std.mem.rotate(*Widget, all[at..], 1);
    if (g.focus_index) |i| if (i < all.len) {
        g.focus_index = if (i == at) all.len - 1 else if (at < i) i - 1 else i;
    };
}

fn slot(area: Rectangle, across: bool, at: i32, length: i32) Rectangle {
    if (!across) return .init(area.x, area.y + at, area.w, length);
    return Widget.placedIn(.init(area.x + at, area.y, length, area.h), area);
}

fn giveNoRoom(w: *Widget) Error!void {
    // Nobody could see where the focus is.
    if (w.containsOptional(app.focus())) w.throwFocus();
    w.resize(.{});
}

fn handle(w: *Widget, e: Event) bool {
    if (e != .shortcut) return Group.handleWidget(w, e);
    // Those of the buttons in the menu work, too. A field that cannot be seen must not get the focus. After one was used the
    // bar may be gone.
    const g = w.asGroup().?;
    for (g.children.items) |child| {
        if (!hasRoom(child) and Button.of(child) == null) continue;
        if (child.send(e)) return true;
    }
    return false;
}

fn fillMenu(w: *Widget, _: ?*anyopaque) void {
    from(w.parentWidget().?).fill() catch |err| app.fail(err);
}

/// They stand for the buttons only while the menu is open.
fn fill(b: *ToolBar) Error!void {
    const g = &b.more.group;
    while (g.children.getLastOrNull()) |old| old.destroy();
    b.more.item = null;
    g.focus_index = null;
    var divides = false;
    for (b.group.children.items) |child| {
        if (!child.visible() or hasRoom(child)) continue;
        if (Divider.of(child) != null) {
            divides = 0 < g.children.items.len;
            continue;
        }
        if (Button.of(child) == null) continue;
        if (divides) _ = try Divider.create(g);
        divides = false;
        const item = &(try Item.create(g, "", null)).widget;
        if (0 < child.label.len) {
            item.flags.raw_label = child.flags.raw_label;
            try item.copyLabel(child.label);
            item.tooltip = child.tooltip;
        } else {
            // Only a picture. The hint may have several lines and codes, for which a row has no room.
            const name = try label_text.plain(app.gpa, child.tooltip, .{});
            defer app.gpa.free(name);
            item.flags.raw_label = true;
            try item.copyLabel(name);
        }
        item.image = child.image;
        item.type = child.type;
        item.flags.state = child.flags.state;
        if (child.flags.inactive) item.deactivate();
        item.callback = .{ .function = choose, .data = child };
    }
}

fn choose(item: *Widget, data: ?*anyopaque) void {
    const b = from(item.parentWidget().?.parentWidget().?);
    // It may have gone while the menu was open.
    for (b.group.children.items) |child| {
        if (@as(?*anyopaque, child) != data) continue;
        const button = Button.of(child) orelse return;
        // This may destroy the bar.
        if (child.takesEvents()) button.click();
        return;
    }
}
