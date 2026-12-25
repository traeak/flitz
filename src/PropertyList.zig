// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Names at the left and something to change each of them at the right, which can be any widget. The names are as wide as
//! the widest one needs, and the user can drag the edge behind them. Headings open and close what follows them. If
//! there are many put it into a ScrollGroup.

const std = @import("std");
const app = @import("app.zig");
const Button = @import("Button.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Label = @import("Label.zig");
const PackedGroup = @import("PackedGroup.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const widgetOf = @import("Layout.zig").widgetOf;
const Rectangle = @import("geometry.zig").Rectangle;
const PropertyList = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };
pub var name_style: Style = .{ .parent = &Label.default_style };
pub var heading_style: Style = .{ .parent = &Button.arrow_style, .label_font = .helvetica_bold };

group: Group,
/// How wide the user has made the names. Null is for as wide as they need. Call relayout() after changing it.
names_width: ?i32 = null,
/// Between the rows, for labels of the normal size. See Widget.scaled. Call relayout() after changing it.
spacing: i32 = 2,
/// Where the edge was taken, as long as it is dragged.
grip: ?i32 = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .layout = layout, .measure = measure, .destroy = destroy };

/// Calls back after the user has opened or closed a heading. What changes a property calls back itself.
pub fn create(parent: *Group, rect: Rectangle) Error!*PropertyList {
    const p = try app.gpa.create(PropertyList);
    p.* = .{ .group = .init(&vtable, rect, "") };
    const w = &p.group.widget;
    errdefer w.destroy();
    w.style = &default_style;
    p.group.resizable = .none;
    p.group.mirrors = true;
    p.group.skips_empty = true;
    try parent.add(w);
    return p;
}

fn from(w: *Widget) *PropertyList {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const p = from(w);
    p.group.deinit();
    app.gpa.destroy(p);
}

/// Adds a row. Takes a pointer to any widget, which is moved here and needs no label of its own. The row goes away
/// with the widget, and is hidden along with it.
pub fn add(p: *PropertyList, name: []const u8, what: anytype) Error!*Label {
    const editor = widgetOf(what);
    const g = &p.group;
    const label: *Label = try .create(g, name, editor);
    errdefer label.widget.destroy();
    label.widget.style = &name_style;
    label.widget.flags.align_clip = true;
    if (editor.parent != g) {
        try g.add(editor);
    } else {
        // Behind its name, for the tab key.
        std.mem.rotate(*Widget, g.children.items[g.find(editor).?..], 1);
        g.focus_index = g.find(app.focus());
    }
    g.widget.relayout();
    return label;
}

/// What is added after this belongs to it, until the next one. It is open. Do not change its callback.
pub fn addHeading(p: *PropertyList, label: []const u8) Error!*Button {
    const b: *Button = try .createArrow(&p.group, .{}, label);
    b.widget.style = &heading_style;
    b.widget.flags.state = true;
    b.widget.setCallback(toggled, p);
    p.group.widget.relayout();
    return b;
}

/// True if this changed anything. Does not call back, but if a field in there had the focus that may tell now what was typed.
pub fn setOpen(p: *PropertyList, heading: *Button, on: bool) bool {
    if (!heading.widget.setState(on)) return false;
    p.openChanged(heading);
    return true;
}

fn openChanged(p: *PropertyList, heading: *Button) void {
    const w = &p.group.widget;
    w.relayout();
    w.redrawBehind();
    if (heading.widget.flags.state) return;
    const all = p.group.children.items;
    for (all[p.group.find(&heading.widget).? + 1 ..]) |child| {
        if (isHeading(child)) return;
        // Last, as it may call back.
        if (child.containsOptional(app.focus())) {
            _ = heading.widget.takeFocus();
            return;
        }
    }
}

/// The user did it.
fn toggled(heading: *Widget, data: ?*anyopaque) void {
    const p: *PropertyList = @ptrCast(@alignCast(data.?));
    const w = &p.group.widget;
    var watched: app.Pushing = .{ .widget = w, .next = app.pushes };
    app.pushes = &watched;
    p.openChanged(Button.of(heading).?);
    app.pushes = watched.next;
    if (watched.widget != null) w.doCallback();
}

fn isHeading(child: *Widget) bool {
    return Button.of(child) != null and child.callback.function == toggled;
}

const Row = struct {
    /// Or the heading.
    name: *Widget,
    editor: ?*Widget = null,
    /// False if it is hidden, or below a heading that is closed.
    is_shown: bool,

    fn height(r: Row) Error!i32 {
        const h = (try r.name.measure()).h;
        return if (r.editor) |e| @max(h, (try PackedGroup.wholeSize(e)).h) else h;
    }
};

const Rows = struct {
    list: *const PropertyList,
    at: usize = 0,
    is_open: bool = true,

    fn next(r: *Rows) ?Row {
        const g = &r.list.group;
        while (r.at < g.children.items.len) {
            const child = g.children.items[r.at];
            r.at += 1;
            if (isHeading(child)) {
                r.is_open = child.flags.state;
                return .{ .name = child, .is_shown = child.visible() };
            }
            const label = Label.of(child) orelse continue;
            // Its widget is gone.
            const editor = label.target orelse return .{ .name = child, .is_shown = false };
            // A label may also be something to look at.
            if (editor.parent != g) continue;
            return .{ .name = child, .editor = editor, .is_shown = r.is_open and child.visible() and editor.visible() };
        }
        return null;
    }
};

/// As wide as all names need, also those that are not shown, so that nothing moves to the side.
fn widestName(p: *const PropertyList) Error!i32 {
    var widest: i32 = 0;
    var rows: Rows = .{ .list = p };
    while (rows.next()) |r| if (r.editor != null) {
        widest = @max(widest, (try r.name.measure()).w);
    };
    return widest;
}

/// Between the names and the editors, with the line in the middle.
fn gap(p: *const PropertyList) i32 {
    return p.group.widget.scaled(7);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const p = from(@constCast(w));
    const names = try p.widestName();
    var size: Widget.Size = .{ .w = 0, .h = 0 };
    var rows: Rows = .{ .list = p };
    var is_first = true;
    while (rows.next()) |r| {
        if (r.editor) |e| size.w = @max(size.w, names + p.gap() + (try PackedGroup.wholeSize(e)).w);
        if (!r.is_shown) continue;
        size.w = @max(size.w, (try r.name.measure()).w);
        size.h += try r.height() + if (is_first) 0 else w.scaled(p.spacing);
        is_first = false;
    }
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = size.w + 1000 - inside.w, .h = size.h + 1000 - inside.h };
}

/// Without the box, and as if everything began at the left.
fn area(p: *const PropertyList) Rectangle {
    const w = &p.group.widget;
    return w.placed(w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h)));
}

/// How wide the names are now. Both sides keep some room.
fn namesWidth(p: *const PropertyList) Error!i32 {
    const least = p.group.widget.scaled(24);
    const most = p.area().w - p.gap() - least;
    return @max(0, @min(@max(least, p.names_width orelse try p.widestName()), most));
}

fn layout(w: *Widget) Error!void {
    const p = from(w);
    try Widget.layoutDefault(w);
    const all = p.area();
    const names = try p.namesWidth();
    const start = all.x + names + p.gap();
    var y = all.y;
    var rows: Rows = .{ .list = p };
    while (rows.next()) |r| {
        if (!r.is_shown) {
            r.name.resize(.{});
            // Else it could not be shown again.
            if (r.editor) |e| if (e.visible()) e.resize(.{});
            continue;
        }
        const h = try r.height();
        const e = r.editor orelse {
            r.name.resize(w.placed(.init(all.x, y, all.w, h)));
            y += h + w.scaled(p.spacing);
            continue;
        };
        r.name.resize(w.placed(.init(all.x, y, names, h)));
        const own = (try PackedGroup.wholeSize(e)).h;
        try PackedGroup.place(e, w.placed(.init(start, y + @divTrunc(h - own, 2), @max(1, all.right() - start), own)));
        y += h + w.scaled(p.spacing);
    }
    try p.group.layoutChildren();
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const p = from(w);
    const is_all = w.damage.own();
    try Group.drawWidget(w, c);
    if (!is_all) return;
    const x = p.area().x + try p.namesWidth() + @divTrunc(p.gap(), 2);
    c.color = w.style.get(.color).lerp(w.style.get(.label_color), 0.25);
    var rows: Rows = .{ .list = p };
    while (rows.next()) |r| if (r.editor != null and r.is_shown) c.fillRect(w.placed(.init(x, r.name.rect.y, 1, r.name.rect.h)));
}

/// How far the mouse is from the edge, if it is near enough to take it.
fn gripAtMouse(p: *const PropertyList) ?i32 {
    const w = &p.group.widget;
    const names = p.namesWidth() catch return null;
    const x = w.placed(.init(app.current.x, 0, 1, 1)).x - p.area().x - names;
    if (x < 0 or p.gap() <= x) return null;
    var rows: Rows = .{ .list = p };
    while (rows.next()) |r| if (r.editor != null and r.is_shown) {
        const n = r.name.rect;
        if (n.y <= app.current.y and app.current.y < n.bottom()) return x;
    };
    return null;
}

fn handle(w: *Widget, e: Event) bool {
    const p = from(w);
    switch (e) {
        .enter, .move => {
            w.cursor = if (p.gripAtMouse() != null) .we else null;
            if (w.cursor != null) return Widget.handleDefault(w, e);
        },
        .push => {
            p.grip = p.gripAtMouse();
            if (p.grip != null) {
                // A double click goes back to what they need.
                if (0 < app.current.clicks) {
                    p.names_width = null;
                    p.grip = null;
                    w.relayout();
                }
                return true;
            }
        },
        .drag => if (p.grip) |by| {
            p.names_width = w.placed(.init(app.current.x, 0, 1, 1)).x - p.area().x - by;
            // As far as it went, so that it comes back at once.
            p.names_width = p.namesWidth() catch |err| {
                app.fail(err);
                return true;
            };
            w.relayout();
            return true;
        },
        .release => if (p.grip != null) {
            p.grip = null;
            return true;
        },
        .key => {
            const m = app.current.modifiers;
            const focus = app.focus() orelse return Group.handleWidget(w, e);
            if (!m.ctrl and !m.alt and !m.meta and !m.shift and focus.parent == &p.group and isHeading(focus)) {
                const key = app.readingKey();
                // As in a tree. It may be gone afterwards.
                if (key == .right and !focus.flags.state or key == .left and focus.flags.state) {
                    Button.of(focus).?.click();
                    return true;
                }
            }
        },
        .shortcut => {
            // Nothing should happen where nobody can see it.
            const all = &p.group.children;
            var i: usize = 0;
            while (i < all.items.len) : (i += 1) {
                if (!all.items[i].rect.isEmpty() and all.items[i].send(e)) return true;
            }
            return false;
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}
