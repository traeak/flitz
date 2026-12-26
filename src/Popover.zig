// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A button that opens a small panel below it, with any widgets in it. It stays open while they are used, and closes with a
//! click elsewhere, the escape key, or close(). Put them into "inside", which may have a layout like any group.

const app = @import("app.zig");
const platform = @import("platform.zig");
const Button = @import("Button.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Popup = @import("Popup.zig");
const ScrollGroup = @import("ScrollGroup.zig");
const Style = @import("Style.zig");
const Suggestions = @import("Suggestions.zig");
const Widget = @import("Widget.zig");
const Window = @import("Window.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Popover = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };
/// The frame is that of menus.
pub var panel_style: Style = .{ .parent = &Style.default, .color = .gray75 };

group: Group,
/// Has the label, and looks pushed while the panel is open.
button: *Button,
/// It is in a window of its own, so it is not measured with the button.
inside: *Group,
panel: *Panel,
/// Called each time before it opens, to show what is current. It must not destroy the button.
fills: ?Widget.Callback = null,

// While it is open:
/// The one that this was opened from, or null.
below: ?*Popover = null,
/// What was modal before.
saved: ?*Widget = null,
/// What had the focus before.
back: ?*Widget = null,
/// Where it was placed last. The system may have moved it.
wanted: Rectangle = .{},

/// The innermost one.
var open_one: ?*Popover = null;

const vtable: Widget.VTable = .{ .draw = draw, .handle = Group.handleWidget, .layout = layout, .measure = measure, .destroy = destroy };

/// Calls back after the user has closed it, which is not so for close().
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*Popover {
    const p = try app.gpa.create(Popover);
    const panel = Panel.create(p) catch |err| {
        app.gpa.destroy(p);
        return err;
    };
    p.* = .{ .group = .init(&vtable, rect, ""), .button = undefined, .panel = panel, .inside = panel.inside };
    const w = &p.group.widget;
    errdefer w.destroy();
    w.style = &default_style;
    p.group.resizable = .none;
    p.button = try .createOpener(&p.group, .{}, label);
    p.button.widget.setCallback(clicked, p);
    try parent.add(w);
    return p;
}

fn from(w: *Widget) *Popover {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const p = from(w);
    // This closes it, too.
    p.panel.window.destroy();
    p.group.deinit();
    app.gpa.destroy(p);
}

pub fn isOpen(p: *const Popover) bool {
    return p.panel.window.isShown();
}

fn clicked(_: *Widget, data: ?*anyopaque) void {
    const p: *Popover = @ptrCast(@alignCast(data.?));
    p.open() catch |err| app.fail(err);
}

/// Returns at once. It gets the focus. Does nothing where the user could not open it, as behind a dialog. A field that had
/// the focus may tell now what was typed.
pub fn open(p: *Popover) app.Error!void {
    const w = &p.group.widget;
    {
        var watched: app.Pushing = .{ .widget = w, .next = app.pushes };
        app.pushes = &watched;
        defer app.pushes = watched.next;
        app.endComposing();
        app.callPending();
        if (watched.widget == null) return;
    }
    const parent = w.topWindow() orelse return;
    if (p.isOpen() or !parent.isShown() or !w.reallyVisible() or app.isGrabbed() or app.isBlocked(parent)) return;
    if (p.fills) |f| f.function(w, f.data);
    Suggestions.closeAny();
    const window = &p.panel.window;
    if (window.restyled != app.restyled) window.restyle();
    p.wanted = try p.place();
    window.widget().rect = p.wanted;
    window.child_of = parent;
    try window.show();
    p.below = open_one;
    p.saved = app.modal();
    p.back = app.focus();
    open_one = p;
    _ = p.button.widget.setState(true);
    app.setModal(window.widget());
}

/// Does not call back, but if a field in there had the focus that may tell now what was typed. So the button may be gone
/// afterwards.
pub fn close(p: *Popover) void {
    _ = p.closeWatched();
}

/// False if it is gone.
fn closeWatched(p: *Popover) bool {
    const w = &p.group.widget;
    const own = p.panel.window.widget();
    var watched: app.Pushing = .{ .widget = w, .next = app.pushes };
    app.pushes = &watched;
    defer app.pushes = watched.next;
    // Those that were opened from this one.
    while (p.isOpen() and open_one != p) {
        open_one.?.close();
        if (watched.widget == null) return false;
    }
    if (!p.isOpen()) return true;
    app.endComposing();
    app.callPending();
    if (watched.widget == null) return false;
    if (!p.isOpen()) return true;
    // Also if a list inside is open.
    if (own.containsOptional(app.modal())) {
        // While it is still there, so that its widgets notice.
        const old = p.back orelse &p.button.widget;
        // No key moves it there, or else a field would select all of its text.
        const key = app.current.key;
        app.current.key = .none;
        defer app.current.key = key;
        if (!old.takeFocus() and p.button.widget.takesEvents()) _ = p.button.widget.takeFocus();
        if (watched.widget == null) return false;
    }
    p.panel.window.hide();
    app.fixFocus();
    return watched.widget != null;
}

/// The user did it. This calls back, so do nothing after it.
fn dismiss(p: *Popover) void {
    const was_open = p.isOpen();
    if (p.closeWatched() and was_open and !p.isOpen()) p.group.widget.doCallback();
}

fn place(p: *const Popover) Error!Rectangle {
    var anchor = p.group.widget.rect;
    var parent = p.group.widget.parentWidget();
    while (parent) |v| : (parent = v.parentWidget()) anchor = anchor.moved(v.rect.x, v.rect.y);
    return Popup.placeBeside(anchor, try p.panel.window.widget().measure());
}

/// The button may be in another place now, or the contents need another size.
fn follow(p: *Popover) Error!void {
    if (!p.isOpen()) return;
    const r = try p.place();
    if (r.eql(p.wanted)) return;
    p.wanted = r;
    p.panel.window.widget().resize(r);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const p = from(@constCast(w));
    const size = try p.button.widget.measure();
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = size.w + 1000 - inside.w, .h = size.h + 1000 - inside.h };
}

fn layout(w: *Widget) Error!void {
    const p = from(w);
    try Widget.layoutDefault(w);
    p.button.widget.resize(w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h)));
    try p.group.layoutChildren();
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    try from(w).follow();
    try Group.drawWidget(w, c);
}

// For app.zig

/// What happens outside of the innermost one. True if nothing else should happen, as a click there only closes it.
pub fn notice(window: *Window, incoming: platform.Incoming) bool {
    const p = open_one orelse return false;
    if (app.modal() != p.panel.window.widget() or !app.isBlocked(window)) return false;
    switch (incoming) {
        .button => |b| {
            if (b.down) _ = closeAround(window);
            return b.down;
        },
        // Or else it would seem to be over the panel.
        .pointer_enter, .pointer_move => {
            if (app.pushed() != null) return false;
            app.setBelowMouse(null);
            return true;
        },
        .wheel => return true,
        .focus_out, .close, .state => {},
        .rect => |r| {
            const old = window.widget().rect;
            const moves = r.x != old.x or r.y != old.y or r.w != old.w or r.h != old.h;
            if (!moves or window != p.group.widget.topWindow()) return false;
        },
        else => return false,
    }
    // The callbacks may have destroyed the window.
    return !closeAround(window);
}

/// Closes those that this window is outside of. False if it is gone.
fn closeAround(window: *Window) bool {
    while (open_one) |p| {
        if (app.modal() != p.panel.window.widget() or !app.isBlocked(window)) break;
        p.dismiss();
        for (app.windows.items) |other| {
            if (other == window) break;
        } else return false;
        // It was opened again.
        if (open_one == p) break;
    }
    return true;
}

/// A widget is going away or was hidden. Nothing calls back here.
pub fn forget(w: *Widget) void {
    var next = open_one;
    while (next) |p| : (next = p.below) if (w.containsOptional(p.back)) {
        p.back = null;
    };
    next = open_one;
    while (next) |p| {
        next = p.below;
        const own = p.panel.window.widget();
        if (w == own) {
            if (open_one == p) open_one = p.below;
            var above = open_one;
            while (above) |a| : (above = a.below) {
                if (a.below == p) a.below = p.below;
            }
            app.leaveModal(own, p.saved);
            p.below = null;
            p.saved = null;
            p.back = null;
            _ = p.button.widget.setState(false);
        } else if (w.contains(&p.group.widget)) {
            // That comes back to here.
            p.panel.window.hide();
            next = open_one;
        }
    }
}

const Panel = struct {
    window: Window,
    inside: *Group,
    of: *Popover,

    const panel_vtable: Widget.VTable = .{ .draw = Panel.draw, .handle = Window.handleWidget, .layout = Panel.layout, .measure = Panel.measure, .destroy = Panel.destroy };

    fn create(of: *Popover) Error!*Panel {
        const panel = try app.gpa.create(Panel);
        panel.* = .{ .window = .init(&panel_vtable, 1, 1, ""), .inside = undefined, .of = of };
        const w = panel.window.widget();
        errdefer w.destroy();
        panel.window.kind = .popup;
        panel.window.placed = true;
        panel.window.limits = .{};
        w.style = &panel_style;
        w.setCallback(escaped, null);
        try w.addShortcut(.{ .key = .escape });
        panel.inside = try .create(&panel.window.group, .{}, "");
        panel.inside.resizable = .none;
        return panel;
    }

    fn from(w: *Widget) *Panel {
        return @alignCast(@fieldParentPtr("window", w.asWindow().?));
    }

    fn destroy(w: *Widget) void {
        const panel = Panel.from(w);
        panel.window.deinit();
        app.gpa.destroy(panel);
    }

    fn escaped(w: *Widget, _: ?*anyopaque) void {
        Panel.from(w).of.dismiss();
    }

    fn measure(w: *const Widget) Error!Widget.Size {
        const size = try ScrollGroup.sizeOf(Panel.from(@constCast(w)).inside);
        const inside = Popup.box.inset(.{}, .sized(1000, 1000));
        return .{ .w = size.w + 1000 - inside.w, .h = size.h + 1000 - inside.h };
    }

    fn layout(w: *Widget) Error!void {
        const panel = Panel.from(w);
        try panel.of.follow();
        try Widget.layoutDefault(w);
        panel.inside.widget.resize(Popup.box.inset(.{}, .sized(w.rect.w, w.rect.h)));
        try panel.window.group.layoutChildren();
    }

    fn draw(w: *Widget, c: *Canvas) Error!void {
        const inside = &Panel.from(w).inside.widget;
        w.flags.highlight = false;
        if (w.damage.own()) {
            const all: Rectangle = .sized(w.rect.w, w.rect.h);
            c.setStyle(w.style, .{});
            const color = c.color;
            c.color = c.background;
            c.fillRect(all);
            c.color = color;
            try Popup.box.draw(c, all);
            inside.damage = .{ .all = true, .expose = true };
        }
        if (inside.damage.any()) try Group.drawChild(inside, c);
    }
};
