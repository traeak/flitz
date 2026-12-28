// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What widgets with a text field inside have in common, such as DateInput and ComboBox. For one of your own, have a `group` and an
//! `input`, take `from`, `destroy` and `create` from Of(), and use the other functions in those of the VTable.

const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const Rectangle = @import("geometry.zig").Rectangle;

const Error = Widget.Error;

pub fn Of(comptime T: type) type {
    return struct {
        /// The one that waits for what the user chooses, see open(). Null again if it was destroyed meanwhile.
        pub var opened: ?*T = null;

        pub fn from(w: *Widget) *T {
            return @alignCast(@fieldParentPtr("group", w.asGroup().?));
        }

        pub fn destroy(w: *Widget) void {
            const t = from(w);
            if (opened == t) opened = null;
            t.group.deinit();
            app.gpa.destroy(t);
        }

        /// The label goes to the left of it. `start` has the fields that have no default, and its group and input are made here.
        /// `typed` is called for every change of the text.
        pub fn create(parent: *Group, rect: Rectangle, label: []const u8, vtable: *const Widget.VTable, style: *const Style, comptime typed: fn (t: *T) void, start: T) Error!*T {
            const t = try app.gpa.create(T);
            t.* = start;
            t.group = .init(vtable, rect, label);
            const w = &t.group.widget;
            w.style = style;
            w.flags = .{ .align_left = true, .tab_to_focus = true };
            w.when = .{ .changed = true };
            errdefer w.destroy();
            t.input = try .create(&t.group, .{}, "");
            t.input.widget.when = .{ .changed = true };
            t.input.widget.setCallback(struct {
                fn callback(_: *Widget, data: ?*anyopaque) void {
                    typed(@ptrCast(@alignCast(data.?)));
                }
            }.callback, t);
            try parent.add(w);
            return t;
        }

        /// Waits until something is chosen, and then puts it into the field with show(t, choice). If this is true the program has to
        /// be told. Else nothing was chosen, or the widget is gone.
        pub fn open(t: *T, comptime Choice: type, comptime ask: fn (t: *T) app.Error!?Choice, comptime show: anytype) bool {
            const w = &t.group.widget;
            if (t.input.read_only or opened != null) return false;
            _ = t.input.widget.takeFocus();
            // Leaving another field may have called back.
            if (!t.input.widget.isFocused()) return false;
            opened = t;
            w.redraw();
            const chosen = ask(t) catch |err| failed: {
                app.fail(err);
                break :failed null;
            };
            if (opened != t) return false;
            opened = null;
            w.redraw();
            show(t, chosen orelse return false) catch |err| {
                app.fail(err);
                return false;
            };
            selectAll(t.input);
            return true;
        }
    };
}

pub fn selectAll(input: *Input) void {
    input.select(input.text().len, 0);
}

/// The shortcut, the enter key, and what every group does. This may call back, so do nothing after it.
pub fn handle(w: *Widget, input: *Input, e: Event) bool {
    switch (e) {
        .shortcut => if (w.reallyVisible() and w.testShortcut() and input.widget.takeFocus()) {
            selectAll(input);
            return true;
        },
        .key => if (w.when.enter_key and (app.current.key == .enter or app.current.key == .keypad_enter)) {
            selectAll(input);
            if (app.cancelPendingCallback(w) or w.when.not_changed) w.doCallback();
            return true;
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}

/// The place inside of the box.
pub fn inside(w: *const Widget) Rectangle {
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// What is behind the field if that is so wide, such as a button.
pub fn behind(w: *const Widget, width: i32) Rectangle {
    const r = inside(w);
    const room = @max(0, @min(width, r.w));
    return Widget.placedIn(.init(r.right() - room, r.y, room, r.h), r);
}

/// The field gets what is left beside behind().
pub fn layout(w: *Widget, input: *Input, width: i32) Error!void {
    try Widget.layoutDefault(w);
    const r = inside(w);
    input.widget.resize(Widget.placedIn(.init(r.x, r.y, r.w - behind(w, width).w, r.h), r));
    try w.asGroup().?.layoutChildren();
}

/// A button that is drawn by the widget itself. Returns the place inside of it.
pub fn drawButton(w: *Widget, c: *Canvas, r: Rectangle, pushed: bool) Error!Rectangle {
    const flags = w.flags.without(.{ .focused = true, .highlight = true }).with(.{ .output = true, .pushed = pushed });
    c.setStyle(w.style, flags);
    const box = w.style.get(.button_box);
    try box.draw(c, r);
    return box.inset(flags, r);
}

/// Draws a child if it has changed, or in any case if what is below it was drawn.
pub fn drawChild(child: *Widget, c: *Canvas, all: bool) Error!void {
    if (all) child.damage = .{ .all = true, .expose = true };
    if (child.damage.any()) try Group.drawChild(child, c);
}
