// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Puts its children against its sides, one after the other, such as the bars
//! around the work area of a window. "Widget.side" says which side; each takes
//! the whole length that those before it have left. One child can fill what is
//! left in the middle.
//!
//! How thick they are comes from what they measure, so hiding one or closing a
//! BarGroup makes room for the others.

const app = @import("app.zig");
const Group = @import("Group.zig");
const Widget = @import("Widget.zig");
const Insets = @import("geometry.zig").Insets;
const Rectangle = @import("geometry.zig").Rectangle;
const PackedGroup = @This();

const Error = Widget.Error;
const Size = Widget.Size;

group: Group,
/// Between the children, and around them, for labels of the normal size. See Widget.scaled. Call relayout() after changing these.
spacing: i32 = 0,
border: Insets = .{},

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = Group.handleWidget,
    .layout = layout,
    .measure = measure,
    .destroy = destroy,
};

pub fn create(parent: *Group, rect: Rectangle) Error!*PackedGroup {
    const p = try app.gpa.create(PackedGroup);
    p.* = .{ .group = .init(&vtable, rect, "") };
    p.group.resizable = .none;
    p.group.mirrors = true;
    errdefer p.group.widget.destroy();
    try parent.add(&p.group.widget);
    return p;
}

fn destroy(w: *Widget) void {
    const p: *PackedGroup = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    p.group.deinit();
    app.gpa.destroy(p);
}

/// Adds a widget, or moves one that is there already to another side. Takes a
/// pointer to any widget.
pub fn pack(p: *PackedGroup, side: Widget.Side, what: anytype) Error!void {
    const w = @import("Layout.zig").widgetOf(what);
    if (w.parent != &p.group) try p.group.add(w);
    w.side = side;
    p.group.widget.relayout();
}

/// This one gets what the others leave, wherever it is among them.
pub fn fill(p: *PackedGroup, what: anytype) Error!void {
    const w = @import("Layout.zig").widgetOf(what);
    if (w.parent != &p.group) try p.group.add(w);
    p.group.resizable = .{ .child = w };
    p.group.widget.relayout();
}

fn filling(g: *const Group) ?*Widget {
    return switch (g.resizable) {
        .child => |w| if (w.visible()) w else null,
        else => null,
    };
}

/// With the label, if that is outside.
/// With the label beside it.
pub fn wholeSize(w: *const Widget) Error!Size {
    const m = try w.labelMargins();
    const size = try w.measure();
    return .{ .w = size.w + m.left + m.right, .h = size.h + m.top + m.bottom };
}

fn scaledBorder(p: *const PackedGroup) Insets {
    const w = &p.group.widget;
    const b = p.border;
    return .{ .left = w.scaled(b.left), .top = w.scaled(b.top), .right = w.scaled(b.right), .bottom = w.scaled(b.bottom) };
}

fn measure(w: *const Widget) Error!Size {
    const g: *const Group = @alignCast(@fieldParentPtr("widget", w));
    const p: *const PackedGroup = @alignCast(@fieldParentPtr("group", g));
    const center = filling(g);
    var size: Size = if (center) |c| try wholeSize(c) else .{ .w = 0, .h = 0 };
    var empty = center == null;
    // From the inside out.
    var i = g.children.items.len;
    while (0 < i) {
        i -= 1;
        const child = g.children.items[i];
        if (!child.visible() or child == center) continue;
        const s = try wholeSize(child);
        const spacing = if (empty) 0 else w.scaled(p.spacing);
        empty = false;
        size = if (child.side.isHorizontal())
            .{ .w = @max(size.w, s.w), .h = size.h + spacing + s.h }
        else
            .{ .w = size.w + spacing + s.w, .h = @max(size.h, s.h) };
    }
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    const border = p.scaledBorder();
    return .{
        .w = size.w + border.left + border.right + 1000 - inside.w,
        .h = size.h + border.top + border.bottom + 1000 - inside.h,
    };
}

fn layout(w: *Widget) Error!void {
    const g = w.asGroup().?;
    const p: *PackedGroup = @alignCast(@fieldParentPtr("group", g));
    try Widget.layoutDefault(w);
    const spacing = w.scaled(p.spacing);
    var r = p.scaledBorder().apply(w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h)));
    const center = filling(g);
    for (g.children.items) |child| {
        if (!child.visible() or child == center) continue;
        const size = try wholeSize(child);
        const length = @max(0, if (child.side.isHorizontal()) @min(size.h, r.h) else @min(size.w, r.w));
        const side = if (!app.right_to_left) child.side else switch (child.side) {
            .left => .right,
            .right => .left,
            else => |same| same,
        };
        const at: Rectangle = switch (side) {
            .top => .init(r.x, r.y, r.w, length),
            .bottom => .init(r.x, r.bottom() - length, r.w, length),
            .left => .init(r.x, r.y, length, r.h),
            .right => .init(r.right() - length, r.y, length, r.h),
        };
        switch (side) {
            .top => r.setTop(at.bottom() + spacing),
            .bottom => r.setBottom(at.y - spacing),
            .left => r.setLeft(at.right() + spacing),
            .right => r.setRight(at.x - spacing),
        }
        try place(child, at);
    }
    if (center) |c| try place(c, r);
    try g.layoutChildren();
}

/// Leaves room for the label in the area.
pub fn place(w: *Widget, area: Rectangle) Error!void {
    var r = (try w.labelMargins()).apply(area);
    r.w = @max(0, r.w);
    r.h = @max(0, r.h);
    w.resize(r);
}
