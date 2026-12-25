// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A button for what is done most often, and beside it an arrow that opens a menu with the other things.

const app = @import("app.zig");
const Button = @import("Button.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Menu = @import("Menu.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const SplitButton = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

group: Group,
/// Has the label. The callback of the group is for this one.
button: *Button,
/// Add the other things to it. They have callbacks of their own.
menu: *Menu,

const vtable: Widget.VTable = .{ .draw = Group.drawWidget, .handle = handle, .layout = layout, .measure = measure, .destroy = destroy };

/// Calls back when the button is clicked. The tab key goes to the button, and the down key opens the menu there.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*SplitButton {
    const s = try app.gpa.create(SplitButton);
    s.* = .{ .group = .init(&vtable, rect, ""), .button = undefined, .menu = undefined };
    const w = &s.group.widget;
    errdefer w.destroy();
    w.style = &default_style;
    s.group.resizable = .none;
    s.button = try .create(&s.group, .{}, label);
    s.button.widget.setCallback(clicked, s);
    s.menu = try .create(.button, &s.group, .{}, "");
    s.menu.drops_down = true;
    s.menu.widget().flags.tab_to_focus = false;
    try parent.add(w);
    return s;
}

fn from(w: *Widget) *SplitButton {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const s = from(w);
    s.group.deinit();
    app.gpa.destroy(s);
}

/// This may destroy it.
fn clicked(_: *Widget, data: ?*anyopaque) void {
    const s: *SplitButton = @ptrCast(@alignCast(data.?));
    s.group.widget.doCallback();
}

fn measure(w: *const Widget) Error!Widget.Size {
    const s = from(@constCast(w));
    const size = try s.button.widget.measure();
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = size.w + arrowWidth(size.h) + 1000 - inside.w, .h = size.h + 1000 - inside.h };
}

fn arrowWidth(height: i32) i32 {
    return @divTrunc(4 * height, 5);
}

fn layout(w: *Widget) Error!void {
    const s = from(w);
    try Widget.layoutDefault(w);
    const r = w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h));
    // Not wider if it is higher than it has to be.
    const arrow = @max(0, @min(arrowWidth((try s.button.widget.measure()).h), r.w));
    s.button.widget.resize(Widget.placedIn(.init(r.x, r.y, r.w - arrow, r.h), r));
    s.menu.widget().resize(Widget.placedIn(.init(r.right() - arrow, r.y, arrow, r.h), r));
    try s.group.layoutChildren();
}

/// Waits until something is chosen. That may call back, so do nothing after it.
pub fn open(s: *SplitButton) void {
    if (s.menu.group.children.items.len == 0 and s.menu.fills == null) return;
    // Below all of it.
    const at = s.menu.widget().rect;
    s.menu.open(.init(-at.x, -at.y, s.group.widget.rect.w, s.group.widget.rect.h));
}

fn handle(w: *Widget, e: Event) bool {
    const s = from(w);
    switch (e) {
        .push => if (s.menu.widget().rect.contains(app.current.x, app.current.y) and s.menu.widget().takesEvents()) {
            s.open();
            return true;
        },
        .key => if (app.current.key == .down and s.button.widget.isFocused()) {
            s.open();
            return true;
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}
