// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A heading that opens and closes what is below it. Put widgets into "inside", which may have a layout like any group.
//! In a column those below move when it opens, so a ScrollGroup is a good place for some of them.

const std = @import("std");
const app = @import("app.zig");
const Button = @import("Button.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const ScrollGroup = @import("ScrollGroup.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const SectionGroup = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };
pub var heading_style: Style = .{ .parent = &Button.arrow_style, .label_font = .helvetica_bold };

group: Group,
/// Has the label, and is on while the section is open. Call setOpen() to change that.
heading: *Button,
/// Is hidden while it is closed.
inside: *Group,
/// How far "inside" begins after the heading. Call relayout() after changing it.
indent: i32 = 12,
/// Where it is placed by coordinates: how high it was before it was closed.
open_height: ?i32 = null,

const vtable: Widget.VTable = .{ .draw = Group.drawWidget, .handle = handle, .layout = layout, .measure = measure, .destroy = destroy };

/// It is open. Calls back after the user has opened or closed it.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*SectionGroup {
    const s = try app.gpa.create(SectionGroup);
    s.* = .{ .group = .init(&vtable, rect, ""), .heading = undefined, .inside = undefined };
    const w = &s.group.widget;
    errdefer w.destroy();
    w.style = &default_style;
    s.group.resizable = .none;
    s.group.mirrors = true;
    s.heading = try .createArrow(&s.group, .{}, label);
    s.heading.widget.style = &heading_style;
    s.heading.widget.flags.state = true;
    s.heading.widget.setCallback(toggled, s);
    s.inside = try .create(&s.group, .{}, "");
    s.inside.resizable = .none;
    try parent.add(w);
    return s;
}

fn from(w: *Widget) *SectionGroup {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const s = from(w);
    s.group.deinit();
    app.gpa.destroy(s);
}

pub fn isOpen(s: *const SectionGroup) bool {
    return !s.inside.widget.flags.invisible;
}

/// True if this changed anything. Does not call back, but if a field in there had the focus that may tell now what was
/// typed. So the section may be gone after closing it.
pub fn setOpen(s: *SectionGroup, on: bool) bool {
    _ = s.heading.widget.setState(on);
    if (on == s.isOpen()) return false;
    const w = &s.group.widget;
    const had_focus = s.inside.widget.containsOptional(app.focus());
    if (on) s.inside.widget.show() else s.inside.widget.hide();
    w.relayout();
    w.redrawBehind();
    // A layout does this by itself.
    if (w.parent) |p| if (p.kept_layout == null) {
        if (!on) s.open_height = w.rect.h;
        if (w.measure()) |size| {
            w.resize(.init(w.rect.x, w.rect.y, w.rect.w, if (on) s.open_height orelse size.h else size.h));
            // Otherwise it would get its old size back the next time.
            p.forgetSizes();
        } else |err| app.fail(err);
    };
    // Last, see above.
    if (had_focus) _ = s.heading.widget.takeFocus();
    return true;
}

/// The user did it.
fn toggled(heading: *Widget, data: ?*anyopaque) void {
    const s: *SectionGroup = @ptrCast(@alignCast(data.?));
    const w = &s.group.widget;
    var watched: app.Pushing = .{ .widget = w, .next = app.pushes };
    app.pushes = &watched;
    const changed = s.setOpen(heading.flags.state);
    app.pushes = watched.next;
    if (changed and watched.widget != null) w.doCallback();
}

fn headingHeight(s: *const SectionGroup) Error!i32 {
    return (try s.heading.widget.measure()).h;
}

/// As wide as when it is open, so that nothing moves to the side.
fn measure(w: *const Widget) Error!Widget.Size {
    const s = from(@constCast(w));
    const box = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    const heading = try s.heading.widget.measure();
    const inside = try ScrollGroup.sizeOf(s.inside);
    return .{
        .w = @max(heading.w, inside.w + s.indent) + 1000 - box.w,
        .h = heading.h + (if (s.isOpen()) inside.h else 0) + 1000 - box.h,
    };
}

fn layout(w: *Widget) Error!void {
    const s = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h));
    const h = try s.headingHeight();
    s.heading.widget.resize(.init(r.x, r.y, r.w, h));
    if (s.isOpen()) s.inside.widget.resize(Widget.placedIn(.init(r.x + s.indent, r.y + h, @max(0, r.w - s.indent), @max(0, r.h - h)), r));
    try s.group.layoutChildren();
}

fn handle(w: *Widget, e: Event) bool {
    const s = from(w);
    switch (e) {
        .key => {
            const m = app.current.modifiers;
            const plain = !m.ctrl and !m.alt and !m.meta and !m.shift;
            if (plain and s.heading.widget.isFocused()) {
                const key = app.readingKey();
                // As in a tree. It may be gone afterwards.
                if (key == .right and !s.isOpen() or key == .left and s.isOpen()) {
                    s.heading.click();
                    return true;
                }
            }
        },
        // Nothing should happen where nobody can see it.
        .shortcut => if (!s.isOpen()) return s.heading.widget.send(e),
        else => {},
    }
    return Group.handleWidget(w, e);
}
