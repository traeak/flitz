// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Panels around the main part of a window, such as those of an editor. The user arranges them: a panel can be put beside
//! another one or together with it, with a tab for each, and the edges between them can be dragged. A panel that was closed
//! can be opened again where it was. One that is dropped outside of all windows gets a window of its own, which can take others, too.
//!
//! Each place is a TabGroup, and these are the children, so do not add others. See add().

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const TabGroup = @import("TabGroup.zig");
const Widget = @import("Widget.zig");
const Window = @import("Window.zig");
const Monitor = @import("Monitor.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const label_text = @import("label_text.zig");
const layouts = @import("Layout.zig");
const DockGroup = @This();

const Error = Widget.Error;

/// The selection color shows where a panel goes. The color itself can be seen between them.
pub var default_style: Style = .{ .parent = &Group.default_style };

/// "Before" is at the left, or at the right in programs that are read from right to left.
pub const Side = enum {
    /// Together with the others that are there, with a tab for each.
    inside,
    before,
    after,
    above,
    below,

    fn isAcross(s: Side) bool {
        return s == .before or s == .after;
    }
    fn isFirst(s: Side) bool {
        return s == .before or s == .above;
    }
};

pub const Options = struct {
    /// For save() and restore(), so it should stay the same in all languages. If it is empty the label is used.
    name: []const u8 = "",
    /// Another panel. Null is for all that are there.
    near: ?*Widget = null,
    side: Side = .after,
    /// If its tab has a cross.
    can_close: bool = true,
};

pub const Reason = enum {
    /// A panel came to the front.
    chosen,
    /// It is at another place.
    moved,
    /// The user has closed it. It is still there, see open().
    closed,
    /// An edge was dragged.
    resized,
};

const Panel = struct {
    /// Only compared until it is known that it still exists.
    card: *Widget,
    name: []u8,
    can_close: bool,
    /// If it is closed: where it was.
    closed: ?Place = null,
};

const Place = struct {
    /// What was beside it. Some of these may not be there any more.
    near: []*Widget = &.{},
    side: Side = .after,
    size: ?f32 = null,
    /// If it was in a window of its own, or with others there: on the screen.
    window: ?Rectangle = null,
};

/// A window with panels. It belongs to that of the group.
const Float = struct { window: *Window, tabs: *TabGroup };

/// The places are the leaves of a tree.
const Node = struct {
    parent: ?*Node = null,
    /// How much it wants of its parent. In pixels for labels of the normal size, so that it follows the text. Null is for what it
    /// measures.
    size: ?f32 = null,
    /// As if everything went from left to right.
    rect: Rectangle = .{},
    what: union(enum) {
        tabs: *TabGroup,
        split: struct { across: bool, all: std.ArrayList(*Node) = .empty },
    },

    fn isSplit(n: *const Node, across: bool) bool {
        return n.what == .split and n.what.split.across == across;
    }
    fn length(n: *const Node, across: bool) i32 {
        return if (across) n.rect.w else n.rect.h;
    }
    fn start(n: *const Node, across: bool) i32 {
        return if (across) n.rect.x else n.rect.y;
    }
    fn indexOf(n: *const Node, child: *const Node) usize {
        return for (n.what.split.all.items, 0..) |other, i| {
            if (other == child) break i;
        } else unreachable;
    }
    /// The one that has this card.
    fn find(n: *Node, card: *const Widget) ?*Node {
        switch (n.what) {
            .tabs => |t| return if (t.indexOf(card) != null) n else null,
            .split => |s| for (s.all.items) |child| if (child.find(card)) |found| return found,
        }
        return null;
    }
    fn first(n: *Node) *Node {
        var at = n;
        while (at.what == .split) at = at.what.split.all.items[0];
        return at;
    }
    fn collect(n: *const Node, out: *std.ArrayList(*Widget)) Error!void {
        switch (n.what) {
            .tabs => |t| try out.appendSlice(app.gpa, t.group.children.items),
            .split => |s| for (s.all.items) |child| try child.collect(out),
        }
    }
};

/// Where a panel would go that is dragged now.
pub const Landing = struct {
    /// Null is for a side of the whole group.
    near: ?*TabGroup,
    side: Side,
    /// On the screen.
    rect: Rectangle,
};

/// The edge behind this child of a node.
const Grip = struct { split: *Node, index: usize, from: i32 = 0, sizes: [2]f32 = .{ 0, 0 }, moved: bool = false };

group: Group,
/// The panel that gets the room that is left over, and loses it first. Without it all of them grow and shrink together.
main: ?*Widget = null,
/// If the user can take panels out into windows of their own. This is never done with the main one.
has_windows: bool = true,
/// Why it called back, and for which panel. There is none if an edge was dragged.
reason: Reason = .chosen,
current: ?*Widget = null,
panels: std.ArrayList(Panel) = .empty,
root: ?*Node = null,
floats: std.ArrayList(Float) = .empty,
grip: ?Grip = null,
landing: ?Landing = null,
/// What it wants since the user has arranged something, in the same units as Node.size. Else the window would grow each time that
/// panels come beside each other.
wanted: ?[2]f32 = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back when the user has changed something, see "reason". With when.changed also while an edge is dragged.
pub fn create(parent: *Group, rect: Rectangle) Error!*DockGroup {
    const d = try app.gpa.create(DockGroup);
    d.* = .{ .group = .init(&vtable, rect, "") };
    d.group.widget.style = &default_style;
    d.group.mirrors = true;
    errdefer d.group.widget.destroy();
    try parent.add(&d.group.widget);
    return d;
}

fn from(w: *Widget) *DockGroup {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const d = from(w);
    app.removeTimeout(d.tidyCallback());
    while (d.floats.pop()) |f| f.window.destroy();
    d.floats.deinit(app.gpa);
    d.group.deinit();
    if (d.root) |n| d.freeAll(n);
    for (d.panels.items) |p| freePanel(p);
    d.panels.deinit(app.gpa);
    app.gpa.destroy(d);
}

fn freePanel(p: Panel) void {
    app.gpa.free(p.name);
    if (p.closed) |place| app.gpa.free(place.near);
}

fn freeAll(d: *DockGroup, n: *Node) void {
    if (n.what == .split) for (n.what.split.all.items) |child| d.freeAll(child);
    d.free(n);
}

fn free(d: *DockGroup, n: *Node) void {
    // It may point to this one.
    d.grip = null;
    if (n.what == .split) n.what.split.all.deinit(app.gpa);
    app.gpa.destroy(n);
}

// Panels

/// Makes a widget a panel, usually a group with a layout. It can be made with "group" of this as the parent, and its label is
/// on the tab. It begins with the size that it measures. One that is a panel already only gets another place. Destroy it to get rid
/// of it.
pub fn add(d: *DockGroup, card: *Widget, options: Options) Error!void {
    d.forgetGone();
    const at = if (options.near) |near| d.nodeOf(near) orelse d.root else d.root;
    if (d.panelOf(card)) |p| {
        try d.keepWanted();
        try d.put(card, at, options.side, null);
        d.setOpen(p);
        return;
    }
    d.wanted = null;
    try d.panels.ensureUnusedCapacity(app.gpa, 1);
    const name = try app.gpa.dupe(u8, if (options.name.len == 0) card.label else options.name);
    errdefer app.gpa.free(name);
    try d.put(card, at, options.side, null);
    d.panels.appendAssumeCapacity(.{ .card = card, .name = name, .can_close = options.can_close });
}

/// If it is a panel and not closed.
pub fn isOpen(d: *DockGroup, card: *const Widget) bool {
    return d.tabsOf(card) != null;
}

/// The window that the user has made for it, or null if it is in the group or closed.
pub fn windowOf(d: *DockGroup, card: *const Widget) ?*Window {
    return if (d.floatOf(d.tabsOf(card) orelse return null)) |f| f.window else null;
}

/// Hides a panel, as the cross on its tab does. Does not call back.
pub fn close(d: *DockGroup, card: *Widget) Error!void {
    d.forgetGone();
    const p = d.panelOf(card) orelse return;
    const t = d.tabsOf(card) orelse return;
    try d.keepWanted();
    const place = try d.placeOf(t, card);
    errdefer app.gpa.free(place.near);
    try d.group.children.ensureUnusedCapacity(app.gpa, 1);
    const had_focus = card.containsOptional(app.focus()) or t.group.widget.isFocused();
    card.hide();
    try d.group.add(card);
    p.closed = place;
    d.group.widget.relayout();
    d.group.widget.redraw();
    // The system chooses another window if this one goes away.
    if (!had_focus or (d.floatOf(t) != null and t.group.children.items.len == 0)) return;
    const next = t.current() orelse other: {
        if (d.main) |main| if (d.nodeOf(main) != null) break :other main;
        break :other for (d.panels.items) |other| {
            if (d.nodeOf(other.card) != null) break other.card;
        } else return;
    };
    d.toFront(next);
    if (!next.takeFocus()) _ = d.tabsOf(next).?.group.widget.takeFocus();
}

/// Shows a panel in front of those at the same place. If it was closed it goes to where it was, as far as that is still there. Does
/// not call back.
pub fn open(d: *DockGroup, card: *Widget) Error!void {
    d.forgetGone();
    const p = d.panelOf(card) orelse return;
    if (p.closed) |place| {
        try d.keepWanted();
        const others: ?*TabGroup = if (place.side != .inside) null else for (place.near) |near| {
            if (d.tabsOf(near)) |t| break t;
        } else null;
        if (others) |t| {
            try t.group.add(card);
        } else if (place.window) |r| {
            try d.putInWindow(card, r);
        } else try d.put(card, d.around(place.near), place.side, place.size);
        d.setOpen(p);
    }
    d.toFront(card);
    try d.showWindows();
    if (d.windowOf(card)) |window| if (window.isShown()) window.show() catch |err| app.fail(err);
}

/// Puts a panel into a window of its own, as dropping its tab outside does. Without a place on the screen it is near the window of the
/// group. If the size is zero it is what the panel measures. The main one stays where it is. Does not call back.
pub fn takeOut(d: *DockGroup, card: *Widget, place: ?Rectangle) Error!void {
    d.forgetGone();
    const p = d.panelOf(card) orelse return;
    if (card == d.main) return;
    try d.keepWanted();
    const near = if (d.group.widget.topWindow()) |window| window.widget().rect else Rectangle{};
    const by = d.group.widget.scaled(24);
    try d.putInWindow(card, place orelse .init(near.x + by, near.y + by, 0, 0));
    d.setOpen(p);
    d.toFront(card);
    try d.showWindows();
}

fn setOpen(_: *DockGroup, p: *Panel) void {
    p.card.show();
    if (p.closed) |place| app.gpa.free(place.near);
    p.closed = null;
}

fn toFront(d: *DockGroup, card: *Widget) void {
    if (d.tabsOf(card)) |t| t.setCurrent(card);
}

/// Those that it is in now, also in a window.
fn tabsOf(d: *const DockGroup, card: *const Widget) ?*TabGroup {
    if (d.nodeOf(card)) |n| return n.what.tabs;
    return for (d.floats.items) |f| {
        if (f.tabs.indexOf(card) != null) break f.tabs;
    } else null;
}

fn floatOf(d: *const DockGroup, t: *const TabGroup) ?Float {
    return for (d.floats.items) |f| {
        if (f.tabs == t) break f;
    } else null;
}

fn panelOf(d: *DockGroup, card: *const Widget) ?*Panel {
    return for (d.panels.items) |*p| {
        if (p.card == card) break p;
    } else null;
}

fn nodeOf(d: *const DockGroup, card: *const Widget) ?*Node {
    return (d.root orelse return null).find(card);
}

/// Also for one that may be gone.
fn nodeWith(n: *Node, t: *const TabGroup) ?*Node {
    if (n.what == .tabs) return if (n.what.tabs == t) n else null;
    return for (n.what.split.all.items) |child| {
        if (nodeWith(child, t)) |found| break found;
    } else null;
}

/// The smallest part with all of these that are still open.
fn around(d: *const DockGroup, cards: []const *Widget) ?*Node {
    var found: ?*Node = null;
    for (cards) |card| {
        const leaf = d.nodeOf(card) orelse continue;
        var n = found orelse leaf;
        while (n.find(card) == null) n = n.parent.?;
        found = n;
    }
    return found orelse d.root;
}

/// Destroyed ones are in no group any more.
fn forgetGone(d: *DockGroup) void {
    d.prune();
    var i: usize = 0;
    while (i < d.panels.items.len) {
        const card = d.panels.items[i].card;
        if (d.tabsOf(card) != null or std.mem.indexOfScalar(*Widget, d.group.children.items, card) != null) i += 1 else freePanel(d.panels.orderedRemove(i));
    }
}

fn placeOf(d: *DockGroup, t: *TabGroup, card: *const Widget) Error!Place {
    var near: std.ArrayList(*Widget) = .empty;
    defer near.deinit(app.gpa);
    var place: Place = .{};
    if (d.floatOf(t)) |f| place.window = f.window.widget().rect;
    const node = if (d.nodeOf(card)) |n| n else null;
    if (1 < t.group.children.items.len) {
        for (t.group.children.items) |other| if (other != card) try near.append(app.gpa, other);
        place.side = .inside;
    } else if (node) |n| if (n.parent) |parent| {
        const s = parent.what.split;
        const i = parent.indexOf(n);
        const is_last = i + 1 == s.all.items.len;
        place.side = if (s.across) (if (is_last) .after else .before) else (if (is_last) .below else .above);
        place.size = if (n.length(s.across) == 0) n.size else d.units(n.length(s.across));
        try s.all.items[if (is_last) i - 1 else i + 1].collect(&near);
    };
    place.near = try near.toOwnedSlice(app.gpa);
    return place;
}

fn put(d: *DockGroup, card: *Widget, at: ?*Node, side: Side, size: ?f32) Error!void {
    if (at) |n| if (side == .inside) return n.first().what.tabs.group.add(card);
    const n = try d.split(at, if (side == .inside) .after else side, try d.sizeFor(card, at, side, size));
    try n.what.tabs.group.add(card);
}

// The tree

fn factor(d: *const DockGroup) f32 {
    return d.group.widget.style.get(.label_size) / Style.normal_size;
}
fn units(d: *const DockGroup, pixels: i32) f32 {
    return @as(f32, @floatFromInt(pixels)) / d.factor();
}

/// What a new panel beside a node gets. Null if the places are not known yet.
fn sizeFor(d: *DockGroup, card: *const Widget, at: ?*Node, side: Side, size: ?f32) Error!?f32 {
    const n = at orelse return size;
    const room = n.length(side.isAcross());
    if (room <= 0) return size;
    if (size) |v| return @min(v, d.units(room) * 0.8);
    const wanted = try n.first().what.tabs.sizeWith(card);
    return d.units(@min(if (side.isAcross()) wanted.w else wanted.h, @divTrunc(room, 2)));
}

/// Makes a new place beside a node, or the first one. It is empty, and the next layout removes those.
fn split(d: *DockGroup, at: ?*Node, side: Side, size: ?f32) Error!*Node {
    const n = try d.newPlace(size);
    errdefer d.freePlace(n);
    const beside = at orelse {
        d.root = n;
        return n;
    };
    const across = side.isAcross();
    const is_own = beside.isSplit(across);
    const s = if (is_own) beside else if (beside.parent) |parent| (if (parent.isSplit(across)) parent else try d.wrap(beside, across)) else try d.wrap(beside, across);
    const all = &s.what.split.all;
    try all.ensureUnusedCapacity(app.gpa, 1);
    d.fix(s);
    if (!is_own) if (size) |v| if (beside.size) |old| {
        beside.size = @max(0, old - v);
    };
    all.insertAssumeCapacity(if (is_own) (if (side.isFirst()) 0 else all.items.len) else s.indexOf(beside) + @intFromBool(!side.isFirst()), n);
    n.parent = s;
    d.group.widget.relayout();
    return n;
}

fn newPlace(d: *DockGroup, size: ?f32) Error!*Node {
    const n = try app.gpa.create(Node);
    errdefer app.gpa.destroy(n);
    n.* = .{ .what = .{ .tabs = try d.newTabs(&d.group) }, .size = size };
    return n;
}

fn newTabs(d: *DockGroup, parent: *Group) Error!*TabGroup {
    const t: *TabGroup = try .create(parent, .{});
    t.dock = d;
    t.moving = true;
    t.keeps_width = true;
    t.closing = .{ .context = d, .close = closeCalled, .accepts = canClose };
    t.leaving = .{ .context = d, .open = openWindow, .accepts = canLeave };
    t.group.widget.setCallback(tabsCalled, d);
    return t;
}

fn freePlace(d: *DockGroup, n: *Node) void {
    n.what.tabs.group.widget.destroy();
    d.free(n);
}

/// Puts a split where the node is, with only that in it.
fn wrap(d: *DockGroup, n: *Node, across: bool) Error!*Node {
    const s = try app.gpa.create(Node);
    errdefer app.gpa.destroy(s);
    s.* = .{ .parent = n.parent, .size = n.size, .rect = n.rect, .what = .{ .split = .{ .across = across } } };
    try s.what.split.all.append(app.gpa, n);
    if (n.parent) |parent| parent.what.split.all.items[parent.indexOf(n)] = s else d.root = s;
    n.parent = s;
    n.size = null;
    return s;
}

/// From now on they want what they have.
fn fix(d: *DockGroup, s: *Node) void {
    const across = s.what.split.across;
    for (s.what.split.all.items) |n| if (0 < n.length(across)) {
        n.size = d.units(n.length(across));
    };
}

fn fixAll(d: *DockGroup, n: *Node) void {
    if (n.what == .tabs) return;
    d.fix(n);
    for (n.what.split.all.items) |child| d.fixAll(child);
}

/// Removes places without panels. This is not done when the last panel goes, as its TabGroup may still have something to do.
fn prune(d: *DockGroup) void {
    if (d.root) |n| {
        d.root = d.pruned(n);
        if (d.root) |root| root.parent = null;
    }
}

/// What is there instead of the node.
fn pruned(d: *DockGroup, n: *Node) ?*Node {
    if (n.what == .tabs) {
        const w = &n.what.tabs.group.widget;
        const is_here = std.mem.indexOfScalar(*Widget, d.group.children.items, w) != null;
        if (is_here and 0 < n.what.tabs.group.children.items.len) return n;
        d.free(n);
        return null;
    }
    const all = &n.what.split.all;
    var i: usize = 0;
    while (i < all.items.len) {
        const child = d.pruned(all.items[i]) orelse {
            _ = all.orderedRemove(i);
            continue;
        };
        child.parent = n;
        all.items[i] = child;
        i += if (d.merge(n, i)) child.what.split.all.items.len else 1;
        if (child.what == .split and child.parent == null) d.free(child);
    }
    if (1 < all.items.len) return n;
    const only: ?*Node = if (all.items.len == 1) all.items[0] else null;
    if (only) |child| child.size = n.size;
    d.free(n);
    return only;
}

/// Puts the parts of a child into this one if both go in the same direction. The child has no parent then.
fn merge(d: *DockGroup, n: *Node, i: usize) bool {
    const child = n.what.split.all.items[i];
    const across = n.what.split.across;
    if (!child.isSplit(across)) return false;
    const parts = child.what.split.all.items;
    n.what.split.all.ensureUnusedCapacity(app.gpa, parts.len) catch return false;
    d.fix(child);
    n.what.split.all.replaceRangeAssumeCapacity(i, 1, parts);
    for (parts) |part| part.parent = n;
    child.parent = null;
    return true;
}

// Windows

/// Without panels, and not shown yet. It goes away again soon if it does not get any.
fn newFloat(d: *DockGroup) Error!Float {
    try d.floats.ensureUnusedCapacity(app.gpa, 1);
    try d.tidyLater();
    const window: *Window = try .create(0, 0, "");
    errdefer window.destroy();
    // The panels may need the escape key.
    window.widget().shortcuts.clearRetainingCapacity();
    // Nor is a letter in the title one.
    window.widget().flags.raw_label = true;
    window.widget().setCallback(windowClosed, d);
    window.child_of = d.group.widget.topWindow();
    const f: Float = .{ .window = window, .tabs = try d.newTabs(&window.group) };
    try window.group.setLayout(layouts.column(&.{layouts.grow(f.tabs)}), .{ .border = 0 });
    d.floats.appendAssumeCapacity(f);
    return f;
}

/// All of it can be seen, if there is room, and its frame above it, too. Not shown yet.
fn putInWindow(d: *DockGroup, card: *Widget, place: Rectangle) Error!void {
    const f = try d.newFloat();
    try f.tabs.group.add(card);
    const w = f.window.widget();
    w.rect = place;
    try f.window.prepare();
    const room = Monitor.at(place.x, place.y).work;
    w.rect.x = @max(room.x, @min(w.rect.x, room.right() - w.rect.w));
    w.rect.y = @max(room.y + w.scaled(24), @min(w.rect.y, room.bottom() - w.rect.h));
    f.window.placed = true;
}

/// Those that are not there yet, if the group can be seen.
fn showWindows(d: *DockGroup) Error!void {
    const w = &d.group.widget;
    const own = w.topWindow() orelse return;
    if (!own.isShown() or !w.reallyVisible()) return;
    var i: usize = 0;
    while (i < d.floats.items.len) : (i += 1) {
        const f = d.floats.items[i];
        if (f.window.isShown() or f.tabs.group.children.items.len == 0) continue;
        f.window.child_of = own;
        f.window.show() catch |err| app.fail(err);
    }
}

fn tidyCallback(d: *DockGroup) app.Callback {
    return .{ .function = tidy, .data = d };
}

fn tidyLater(d: *DockGroup) Error!void {
    if (!app.hasTimeout(d.tidyCallback())) try app.addTimeout(0, d.tidyCallback());
}

/// Removes windows without panels. Not when the last one goes, as with places in the group.
fn tidy(data: ?*anyopaque) void {
    const d: *DockGroup = @ptrCast(@alignCast(data.?));
    var i = d.floats.items.len;
    while (0 < i) {
        i -= 1;
        if (d.floats.items[i].tabs.group.children.items.len == 0) d.floats.orderedRemove(i).window.destroy();
    }
    d.showWindows() catch |err| app.fail(err);
}

/// TabGroup calls this at the end of its layout.
pub fn wasLaidOut(d: *DockGroup, t: *TabGroup) Error!void {
    const f = d.floatOf(t) orelse return;
    const card = t.current() orelse return d.tidyLater();
    const w = f.window.widget();
    const title = try label_text.plain(app.gpa, card.label, card.flags);
    defer app.gpa.free(title);
    if (!std.mem.eql(u8, w.label, title)) try w.copyLabel(title);
}

fn openWindow(context: *anyopaque, _: *TabGroup, _: *Widget) app.Error!?*TabGroup {
    const d: *DockGroup = @ptrCast(@alignCast(context));
    return (try d.newFloat()).tabs;
}

/// TabGroup asks this before the user can put a panel there from another place.
pub fn accepts(d: *const DockGroup, to: *const TabGroup, card: *const Widget) bool {
    return d.floatOf(to) == null or (d.has_windows and card != d.main);
}

fn canLeave(context: *anyopaque, t: *TabGroup, card: *Widget) bool {
    const d: *DockGroup = @ptrCast(@alignCast(context));
    if (!d.has_windows or card == d.main) return false;
    return d.floatOf(t) == null or 1 < t.group.children.items.len;
}

fn windowClosed(w: *Widget, data: ?*anyopaque) void {
    const d: *DockGroup = @ptrCast(@alignCast(data.?));
    // The last chance for a text field that was edited.
    app.callPending();
    const f = for (d.floats.items) |f| {
        if (f.window.widget() == w) break f;
    } else return;
    d.closeAll(f) catch |err| app.fail(err);
}

/// Closes all panels in a window. Those that cannot be closed go back into the group. Calls back once.
fn closeAll(d: *DockGroup, f: Float) Error!void {
    d.forgetGone();
    const front = f.tabs.current();
    const cards = try app.gpa.dupe(*Widget, f.tabs.group.children.items);
    defer app.gpa.free(cards);
    try d.group.children.ensureUnusedCapacity(app.gpa, cards.len);
    // Before any of them is gone, so that they come together again.
    for (cards) |card| if (d.panelOf(card)) |p| if (p.can_close) {
        p.closed = try d.placeOf(f.tabs, card);
    };
    var any_closed = false;
    for (cards) |card| {
        const p = d.panelOf(card) orelse continue;
        if (p.closed == null) {
            try d.put(card, d.root, .after, null);
            card.show();
            continue;
        }
        card.hide();
        try d.group.add(card);
        any_closed = true;
    }
    f.window.hide();
    try d.tidyLater();
    d.group.widget.relayout();
    d.group.widget.redraw();
    d.tell(if (any_closed) .closed else .moved, front);
}

// Sizes

/// Between the panels.
pub fn gap(d: *const DockGroup) i32 {
    return d.group.widget.scaled(5);
}

/// No panel can be dragged smaller than this.
fn least(d: *const DockGroup) i32 {
    return d.group.widget.scaled(48);
}

fn measureNode(d: *const DockGroup, n: *const Node) Error!Widget.Size {
    const s = switch (n.what) {
        .tabs => |t| return t.group.widget.measure(),
        .split => |s| s,
    };
    var size: Widget.Size = .{ .w = 0, .h = 0 };
    for (s.all.items) |child| {
        const v = try d.measureNode(child);
        size = if (s.across) .{ .w = size.w + v.w, .h = @max(size.h, v.h) } else .{ .w = @max(size.w, v.w), .h = size.h + v.h };
    }
    const gaps = d.gap() * (@as(i32, @intCast(s.all.items.len)) - 1);
    if (s.across) size.w += gaps else size.h += gaps;
    return size;
}

/// Before the user changes something. TabGroup calls it, too.
pub fn keepWanted(d: *DockGroup) Error!void {
    const w = &d.group.widget;
    if (d.wanted != null or w.rect.isEmpty()) return;
    const size = try measure(w);
    d.wanted = .{ d.units(size.w), d.units(size.h) };
    // A larger panel does not make its new place larger.
    if (d.root) |n| d.fixAll(n);
}

/// All panels that are open have the size that they measure, until the user has moved some.
fn measure(w: *const Widget) Error!Widget.Size {
    const d = from(@constCast(w));
    if (d.wanted) |v| return .{ .w = @intFromFloat(@round(v[0] * d.factor())), .h = @intFromFloat(@round(v[1] * d.factor())) };
    d.prune();
    const size: Widget.Size = if (d.root) |n| try d.measureNode(n) else .{ .w = d.least(), .h = d.least() };
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = size.w + 1000 - inside.w, .h = size.h + 1000 - inside.h };
}

fn wants(d: *const DockGroup, n: *const Node, across: bool) Error!f32 {
    if (n.size) |size| return size * d.factor();
    const size = try d.measureNode(n);
    return @floatFromInt(if (across) size.w else size.h);
}

fn arrange(d: *DockGroup, n: *Node, r: Rectangle) Error!void {
    n.rect = r;
    const s = switch (n.what) {
        .tabs => |t| return t.group.widget.resize(d.group.widget.placed(r)),
        .split => |s| s,
    };
    const all = s.all.items;
    const between = d.gap();
    const room: f32 = @floatFromInt(@max(0, n.length(s.across) - between * @as(i32, @intCast(all.len - 1))));
    var sum: f32 = 0;
    var main: ?usize = null;
    for (all, 0..) |child, i| {
        if (d.main) |card| if (child.find(card) != null) {
            main = i;
            continue;
        };
        sum += try d.wants(child, s.across);
    }
    // What the others share.
    const most = if (main == null) room else room - @min(room, @as(f32, @floatFromInt(d.least())));
    const scale = if (sum <= 0) 0 else if (main != null and sum <= most) 1 else most / sum;
    var at: f32 = 0;
    var begin: i32 = 0;
    for (all, 0..) |child, i| {
        at += if (main == i) room - sum * scale else if (main == null and sum <= 0) most / @as(f32, @floatFromInt(all.len)) else try d.wants(child, s.across) * scale;
        const end: i32 = @intFromFloat(@round(@min(at, room)));
        const before = begin + between * @as(i32, @intCast(i));
        try d.arrange(child, if (s.across) .init(r.x + before, r.y, end - begin, r.h) else .init(r.x, r.y + before, r.w, end - begin));
        begin = end;
    }
}

fn layout(w: *Widget) Error!void {
    const d = from(w);
    d.forgetGone();
    var i = d.group.children.items.len;
    while (0 < i) {
        i -= 1;
        const t = TabGroup.fromWidget(d.group.children.items[i]) orelse continue;
        if (t.dock == d and t.group.children.items.len == 0) t.group.widget.destroy();
    }
    try Widget.layoutDefault(w);
    if (d.root) |n| {
        try d.arrange(n, w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h)));
        d.sort();
    }
    try d.group.layoutChildren();
}

/// So that the tab key goes through the panels in the order in which they are seen.
fn sort(d: *DockGroup) void {
    const g = &d.group;
    const focused = if (g.focus_index) |i| if (i < g.children.items.len) g.children.items[i] else null else null;
    var next: usize = 0;
    d.sortNode(d.root.?, &next);
    if (focused) |w| g.focus_index = g.find(w);
}

fn sortNode(d: *DockGroup, n: *const Node, next: *usize) void {
    switch (n.what) {
        .tabs => |t| {
            const all = d.group.children.items;
            const i = std.mem.indexOfScalar(*Widget, all, &t.group.widget).?;
            std.mem.rotate(*Widget, all[next.* .. i + 1], i - next.*);
            next.* += 1;
        },
        .split => |s| for (s.all.items) |child| d.sortNode(child, next),
    }
}

// The arrangement as text

/// Describes where the panels are, such as for Preferences. The caller owns the text.
pub fn save(d: *DockGroup, gpa: std.mem.Allocator) Error![]u8 {
    d.forgetGone();
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    if (d.root) |n| try d.saveNode(gpa, &out, n) else try out.appendSlice(gpa, "none");
    for (d.floats.items) |f| {
        const n = d.countPanels(f.tabs.group.children.items);
        if (n == 0) continue;
        const r = f.window.widget().rect;
        try out.print(gpa, " window {d} {d} {d} {d} {d} {d}", .{ r.x, r.y, r.w, r.h, f.tabs.value() orelse 0, n });
        for (f.tabs.group.children.items) |card| if (d.panelOf(card)) |p| try writeName(gpa, &out, p.name);
    }
    for (d.panels.items) |p| if (p.closed) |place| {
        try out.print(gpa, " closed", .{});
        try writeName(gpa, &out, p.name);
        try out.print(gpa, " {t} {d:.1} {d}", .{ place.side, place.size orelse 0, d.countPanels(place.near) });
        for (place.near) |card| if (d.panelOf(card)) |other| try writeName(gpa, &out, other.name);
        if (place.window) |r| try out.print(gpa, " at {d} {d} {d} {d}", .{ r.x, r.y, r.w, r.h });
    };
    return out.toOwnedSlice(gpa);
}

fn countPanels(d: *DockGroup, cards: []const *Widget) usize {
    var n: usize = 0;
    for (cards) |card| n += @intFromBool(d.panelOf(card) != null);
    return n;
}

fn saveNode(d: *DockGroup, gpa: std.mem.Allocator, out: *std.ArrayList(u8), n: *const Node) Error!void {
    const size = if (n.parent) |parent| (if (n.length(parent.what.split.across) == 0) n.size orelse 0 else d.units(n.length(parent.what.split.across))) else 0;
    switch (n.what) {
        .tabs => |t| {
            try out.print(gpa, "tabs {d:.1} {d} {d}", .{ size, t.value() orelse 0, d.countPanels(t.group.children.items) });
            for (t.group.children.items) |card| if (d.panelOf(card)) |p| try writeName(gpa, out, p.name);
        },
        .split => |s| {
            try out.print(gpa, "{s} {d:.1} {d}", .{ if (s.across) "row" else "column", size, s.all.items.len });
            for (s.all.items) |child| {
                try out.append(gpa, ' ');
                try d.saveNode(gpa, out, child);
            }
        },
    }
}

/// With a space in front of it, and as one word.
fn writeName(gpa: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8) Error!void {
    try out.append(gpa, ' ');
    if (name.len == 0) try out.append(gpa, '%');
    for (name) |b| if (b <= ' ' or b == '%') try out.print(gpa, "%{x:0>2}", .{b}) else try out.append(gpa, b);
}

/// What save() has written.
const Saved = struct {
    size: f32,
    what: union(enum) {
        tabs: struct { front: usize, names: []const []const u8 },
        split: struct { across: bool, all: []const Saved },
    },
    const Closed = struct { name: []const u8, side: Side, size: f32, near: []const []const u8, window: ?Rectangle };
    const InWindow = struct { rect: Rectangle, front: usize, names: []const []const u8 };
};

const Reader = struct {
    words: std.mem.TokenIterator(u8, .scalar),
    arena: std.mem.Allocator,

    const Failure = error{ Wrong, OutOfMemory };

    fn word(r: *Reader) Failure![]const u8 {
        return r.words.next() orelse error.Wrong;
    }
    fn number(r: *Reader) Failure!usize {
        return std.fmt.parseInt(u32, try r.word(), 10) catch error.Wrong;
    }
    fn rectangle(r: *Reader) Failure!Rectangle {
        var v: [4]i32 = undefined;
        for (&v) |*n| {
            n.* = std.fmt.parseInt(i32, try r.word(), 10) catch return error.Wrong;
            if (100_000 < @abs(n.*)) return error.Wrong;
        }
        return if (v[2] < 0 or v[3] < 0) error.Wrong else .init(v[0], v[1], v[2], v[3]);
    }
    fn length(r: *Reader) Failure!f32 {
        const v = std.fmt.parseFloat(f32, try r.word()) catch return error.Wrong;
        return if (0 <= v and v < 1e6) v else error.Wrong;
    }
    fn name(r: *Reader) Failure![]const u8 {
        const text = try r.word();
        var out: std.ArrayList(u8) = .empty;
        if (std.mem.eql(u8, text, "%")) return "";
        var i: usize = 0;
        while (i < text.len) : (i += 1) {
            if (text[i] != '%') {
                try out.append(r.arena, text[i]);
                continue;
            }
            if (text.len < i + 3) return error.Wrong;
            try out.append(r.arena, std.fmt.parseInt(u8, text[i + 1 ..][0..2], 16) catch return error.Wrong);
            i += 2;
        }
        return out.items;
    }
    fn names(r: *Reader) Failure![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        for (0..try r.number()) |_| try out.append(r.arena, try r.name());
        return out.items;
    }
    fn node(r: *Reader, kind: []const u8, depth: usize) Failure!Saved {
        if (depth == 0) return error.Wrong;
        const size = try r.length();
        if (std.mem.eql(u8, kind, "tabs")) {
            const front = try r.number();
            return .{ .size = size, .what = .{ .tabs = .{ .front = front, .names = try r.names() } } };
        }
        const across = std.mem.eql(u8, kind, "row");
        if (!across and !std.mem.eql(u8, kind, "column")) return error.Wrong;
        var all: std.ArrayList(Saved) = .empty;
        for (0..try r.number()) |_| try all.append(r.arena, try r.node(try r.word(), depth - 1));
        return .{ .size = size, .what = .{ .split = .{ .across = across, .all = all.items } } };
    }
};

/// Arranges the panels as they were at save(). Add all of them before. Those that the text does not know go to the end, if they are
/// open. False if it is not such a text, and nothing has changed then. Does not call back.
pub fn restore(d: *DockGroup, text: []const u8) Error!bool {
    d.forgetGone();
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    var r: Reader = .{ .words = std.mem.tokenizeScalar(u8, text, ' '), .arena = arena.allocator() };
    var closed: std.ArrayList(Saved.Closed) = .empty;
    var windows: std.ArrayList(Saved.InWindow) = .empty;
    const saved = readAll(&r, &closed, &windows) catch |err| switch (err) {
        error.Wrong => return false,
        error.OutOfMemory => |e| return e,
    };
    try d.keepWanted();
    const focused = if (d.group.widget.containsOptional(app.focus())) app.focus() else null;
    // All of them out of their places. The empty ones go away with the next layout.
    const open_before = try arena.allocator().alloc(bool, d.panels.items.len);
    try d.group.children.ensureUnusedCapacity(app.gpa, d.panels.items.len);
    for (d.panels.items, open_before) |*p, *was| {
        was.* = p.closed == null;
        if (p.closed != null) continue;
        p.card.hide();
        try d.group.add(p.card);
        p.closed = .{};
    }
    if (d.root) |n| d.freeAll(n);
    d.root = null;
    // These are empty now.
    for (d.floats.items) |f| f.window.hide();
    if (saved) |s| try d.build(s, null);
    for (windows.items) |s| {
        var t: ?*TabGroup = null;
        for (s.names, 0..) |name, i| {
            const p = d.named(name) orelse continue;
            if (p.card == d.main) {
                // It was another one when this was saved.
                try d.put(p.card, d.root, .after, null);
                d.setOpen(p);
                continue;
            }
            if (t) |tabs| try tabs.group.add(p.card) else try d.putInWindow(p.card, s.rect);
            t = d.tabsOf(p.card);
            const front = t.?.current();
            d.setOpen(p);
            t.?.setCurrent(if (i == s.front) p.card else front orelse p.card);
        }
    }
    for (closed.items) |c| if (d.named(c.name)) |p| {
        var near: std.ArrayList(*Widget) = .empty;
        defer near.deinit(app.gpa);
        for (c.near) |name| if (d.panelNamed(name)) |other| try near.append(app.gpa, other.card);
        const cards = try near.toOwnedSlice(app.gpa);
        app.gpa.free(p.closed.?.near);
        p.closed = .{ .near = cards, .side = c.side, .size = if (c.size == 0) null else c.size, .window = c.window };
    };
    // Those with nothing in them would be in the way.
    d.prune();
    for (d.panels.items, open_before) |*p, was| {
        if (!was or p.closed == null) continue;
        const known = for (closed.items) |c| {
            if (std.mem.eql(u8, c.name, p.name)) break true;
        } else false;
        if (known) continue;
        try d.put(p.card, d.root, .after, null);
        d.setOpen(p);
    }
    d.group.widget.relayout();
    d.group.widget.redraw();
    try d.tidyLater();
    if (focused) |w| if (w.reallyVisible() and w.topWindow() == d.group.widget.topWindow()) app.setFocus(w);
    return true;
}

fn readAll(r: *Reader, closed: *std.ArrayList(Saved.Closed), windows: *std.ArrayList(Saved.InWindow)) Reader.Failure!?Saved {
    const kind = try r.word();
    const saved: ?Saved = if (std.mem.eql(u8, kind, "none")) null else try r.node(kind, 50);
    while (r.words.next()) |word| {
        if (std.mem.eql(u8, word, "window")) {
            const rect = try r.rectangle();
            const front = try r.number();
            try windows.append(r.arena, .{ .rect = rect, .front = front, .names = try r.names() });
            continue;
        }
        if (!std.mem.eql(u8, word, "closed")) return error.Wrong;
        const name = try r.name();
        const side = std.meta.stringToEnum(Side, try r.word()) orelse return error.Wrong;
        const size = try r.length();
        const near = try r.names();
        var window: ?Rectangle = null;
        if (r.words.peek()) |next| if (std.mem.eql(u8, next, "at")) {
            _ = r.words.next();
            window = try r.rectangle();
        };
        try closed.append(r.arena, .{ .name = name, .side = side, .size = size, .near = near, .window = window });
    }
    return saved;
}

fn panelNamed(d: *DockGroup, name: []const u8) ?*Panel {
    return for (d.panels.items) |*p| {
        if (std.mem.eql(u8, p.name, name)) break p;
    } else null;
}

/// Only if it has no place yet.
fn named(d: *DockGroup, name: []const u8) ?*Panel {
    const p = d.panelNamed(name) orelse return null;
    return if (p.closed == null) null else p;
}

/// Adds it at the end of the parent. Splits without panels go away with the next layout.
fn build(d: *DockGroup, s: Saved, parent: ?*Node) Error!void {
    const size: ?f32 = if (s.size == 0) null else s.size;
    switch (s.what) {
        .tabs => |tabs| {
            var n: ?*Node = null;
            for (tabs.names, 0..) |name, i| {
                const p = d.named(name) orelse continue;
                if (n == null) {
                    const new = try d.newPlace(size);
                    errdefer d.freePlace(new);
                    try d.append(new, parent);
                    n = new;
                }
                const t = n.?.what.tabs;
                const front = t.current();
                try t.group.add(p.card);
                d.setOpen(p);
                t.setCurrent(if (i == tabs.front) p.card else front orelse p.card);
            }
        },
        .split => |parts| {
            const n = try app.gpa.create(Node);
            n.* = .{ .size = size, .what = .{ .split = .{ .across = parts.across } } };
            d.append(n, parent) catch |err| {
                app.gpa.destroy(n);
                return err;
            };
            for (parts.all) |part| try d.build(part, n);
        },
    }
}

fn append(d: *DockGroup, n: *Node, parent: ?*Node) Error!void {
    if (parent) |p| {
        try p.what.split.all.append(app.gpa, n);
        n.parent = p;
    } else d.root = n;
}

// What the places tell

fn canClose(context: *anyopaque, card: *Widget) bool {
    const d: *DockGroup = @ptrCast(@alignCast(context));
    return if (d.panelOf(card)) |p| p.can_close else false;
}

fn closeCalled(context: *anyopaque, _: *TabGroup, card: *Widget) app.Error!void {
    const d: *DockGroup = @ptrCast(@alignCast(context));
    try d.close(card);
    d.tell(.closed, card);
}

fn tabsCalled(w: *Widget, data: ?*anyopaque) void {
    const d: *DockGroup = @ptrCast(@alignCast(data.?));
    const t = TabGroup.fromWidget(w).?;
    switch (t.reason) {
        .chosen => d.tell(.chosen, t.current()),
        .moved, .received => d.tell(.moved, t.current()),
        // The other one tells it.
        .gave => {},
    }
}

/// The program may destroy the group, so do nothing after it.
fn tell(d: *DockGroup, reason: Reason, card: ?*Widget) void {
    d.reason = reason;
    d.current = card;
    d.group.widget.doCallback();
}

// For TabGroup, while one of its tabs is dragged

/// True if the panel would get a place of its own at the mouse, which is shown then.
pub fn offer(d: *DockGroup, t: *TabGroup, card: *const Widget) Error!bool {
    const own = t.group.widget.topWindow() orelse return false;
    const window = app.windowBelow(own) orelse own;
    if (window != d.group.widget.topWindow()) {
        d.setLanding(null);
        return false;
    }
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    d.group.widget.placeMouse();
    d.setLanding(try d.landingAt(t, card, app.current.x, app.current.y));
    return d.landing != null;
}

pub fn setLanding(d: *DockGroup, landing: ?Landing) void {
    if (std.meta.eql(d.landing, landing)) return;
    d.landing = landing;
    d.group.widget.redraw();
}

fn landingAt(d: *DockGroup, t: *TabGroup, card: *const Widget, screen_x: i32, y: i32) Error!?Landing {
    const w = &d.group.widget;
    const root = d.root orelse {
        // All of them are closed or in windows.
        const all: Rectangle = .sized(w.rect.w, w.rect.h);
        return if (all.contains(screen_x, y)) .{ .near = null, .side = .after, .rect = all } else null;
    };
    const x = if (app.right_to_left) w.rect.w - 1 - screen_x else screen_x;
    const near = w.scaled(12);
    const r = root.rect;
    // Also a bit outside, as the tabs are at the top.
    if (x < r.x - near or r.right() + near <= x or y < r.y - near or r.bottom() + near <= y) return null;
    const leaf = leafAt(root, x, y);
    if (leaf) |n| {
        const it = try n.what.tabs.tabs();
        const top = n.rect.y + it.y;
        if (top <= y and y < top + it.h) return null;
    }
    if (root.what == .split) if (nearest(r, x, y)) |found| {
        if (found.distance < near and !d.isAt(t, found.side)) return try d.landingIn(root, null, card, found.side);
    };
    const n = leaf orelse return null;
    const to = n.what.tabs;
    if (to == t and t.group.children.items.len == 1) return null;
    var area = n.rect;
    const strip = (try to.tabs()).h;
    area.y += strip;
    area.h -= strip;
    if (area.isEmpty()) return null;
    // The middle is for putting it together with the others.
    const parts = [_]struct { Side, i32, i32 }{
        .{ .before, x - area.x, area.w },
        .{ .after, area.right() - 1 - x, area.w },
        .{ .above, y - area.y, area.h },
        .{ .below, area.bottom() - 1 - y, area.h },
    };
    var best: f32 = 0.3;
    var side: ?Side = null;
    for (parts) |part| {
        const share = @as(f32, @floatFromInt(part[1])) / @as(f32, @floatFromInt(part[2]));
        if (best <= share) continue;
        best = share;
        side = part[0];
    }
    return try d.landingIn(n, to, card, side orelse return null);
}

fn landingIn(d: *DockGroup, n: *Node, near: ?*TabGroup, card: *const Widget, side: Side) Error!Landing {
    const size: i32 = @intFromFloat(@round((try d.sizeFor(card, n, side, null) orelse 0) * d.factor()));
    var r = n.rect;
    switch (side) {
        .before => r.w = size,
        .after => r = .init(r.right() - size, r.y, size, r.h),
        .above => r.h = size,
        .below => r = .init(r.x, r.bottom() - size, r.w, size),
        .inside => unreachable,
    }
    return .{ .near = near, .side = side, .rect = d.group.widget.placed(r) };
}

fn nearest(r: Rectangle, x: i32, y: i32) ?struct { side: Side, distance: i32 } {
    const all = [_]struct { Side, i32 }{ .{ .before, x - r.x }, .{ .after, r.right() - 1 - x }, .{ .above, y - r.y }, .{ .below, r.bottom() - 1 - y } };
    var best = all[0];
    for (all[1..]) |other| if (other[1] < best[1]) {
        best = other;
    };
    return .{ .side = best[0], .distance = best[1] };
}

fn leafAt(n: *Node, x: i32, y: i32) ?*Node {
    if (!n.rect.contains(x, y)) return null;
    if (n.what == .tabs) return n;
    return for (n.what.split.all.items) |child| {
        if (leafAt(child, x, y)) |found| break found;
    } else null;
}

/// If its only panel has this side of the group already.
fn isAt(d: *const DockGroup, t: *const TabGroup, side: Side) bool {
    if (1 < t.group.children.items.len) return false;
    const root = d.root orelse return false;
    if (root.what == .tabs) return root.what.tabs == t;
    if (!root.isSplit(side.isAcross())) return false;
    const all = root.what.split.all.items;
    const end = all[if (side.isFirst()) 0 else all.len - 1];
    return end.what == .tabs and end.what.tabs == t;
}

/// Calls back, so do nothing after it. "moved_from" of the TabGroup has to be set.
pub fn drop(d: *DockGroup, t: *TabGroup, card: *Widget, to: Landing) Error!void {
    d.prune();
    try d.keepWanted();
    const at: ?*Node = if (to.near) |near| nodeWith(d.root orelse return, near) orelse return else d.root;
    const n = try d.split(at, to.side, try d.sizeFor(card, at, to.side, null));
    try t.give(card, n.what.tabs, 0, null);
}

/// With the keyboard: away from the others at its place, or to a side of the whole group if there are none, and from a window back
/// into the group. Calls back.
pub fn moveTo(d: *DockGroup, t: *TabGroup, card: *Widget, side: Side) Error!void {
    if (d.isAt(t, side)) return;
    const i = t.indexOf(card) orelse return;
    t.moved_from = .{ .place = i, .front = i };
    try d.drop(t, card, .{ .near = if (t.group.children.items.len == 1 or d.floatOf(t) != null) null else t, .side = side, .rect = .{} });
}

// Events

fn gripAt(n: *Node, x: i32, y: i32) ?Grip {
    if (n.what == .tabs or !n.rect.contains(x, y)) return null;
    const s = n.what.split;
    const at = if (s.across) x else y;
    for (s.all.items, 0..) |child, i| {
        if (at < child.start(s.across)) return if (i == 0) null else .{ .split = n, .index = i - 1 };
        if (at < child.start(s.across) + child.length(s.across)) return gripAt(child, x, y);
    }
    return null;
}

fn gripAtMouse(d: *DockGroup) ?Grip {
    const x = app.current.x;
    return gripAt(d.root orelse return null, if (app.right_to_left) d.group.widget.rect.w - 1 - x else x, app.current.y);
}

fn along(d: *const DockGroup, across: bool) i32 {
    if (!across) return app.current.y;
    return if (app.right_to_left) d.group.widget.rect.w - 1 - app.current.x else app.current.x;
}

fn handle(w: *Widget, e: Event) bool {
    const d = from(w);
    switch (e) {
        .enter, .move => {
            const grip = d.gripAtMouse();
            w.cursor = if (grip) |g| (if (g.split.what.split.across) .we else .ns) else null;
            if (grip != null) return Widget.handleDefault(w, e);
        },
        .push => {
            if (w.isPushed()) return true;
            if (d.gripAtMouse()) |found| {
                var g = found;
                d.fix(g.split);
                const s = g.split.what.split;
                g.from = d.along(s.across);
                for (&g.sizes, s.all.items[g.index..][0..2]) |*size, n| size.* = n.size orelse 0;
                d.grip = g;
                app.current.is_click = false;
                return true;
            }
        },
        .drag => {
            if (d.grip != null and d.dragEdge() and w.when.changed) d.tell(.resized, null);
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            const moved = if (d.grip) |g| g.moved else false;
            d.grip = null;
            if (moved and w.when.release) d.tell(.resized, null);
            return true;
        },
        .cancel => {
            const g = d.grip orelse return false;
            d.grip = null;
            for (g.sizes, g.split.what.split.all.items[g.index..][0..2]) |size, n| n.size = size;
            w.relayout();
            if (g.moved and w.when.changed) d.tell(.resized, null);
            return true;
        },
        .hide => {
            d.grip = null;
            d.setLanding(null);
            for (d.floats.items) |f| f.window.hide();
        },
        // After the window of the group is there.
        .show => if (d.floats.items.len != 0) d.tidyLater() catch |err| app.fail(err),
        else => {},
    }
    return Group.handleWidget(w, e);
}

fn dragEdge(d: *DockGroup) bool {
    const g = &d.grip.?;
    const s = g.split.what.split;
    const smallest = d.units(d.least());
    // One that is smaller already does not have to grow.
    const back = @max(0, g.sizes[0] - smallest);
    const on = @max(0, g.sizes[1] - smallest);
    const by = std.math.clamp(d.units(d.along(s.across) - g.from), -back, on);
    const both = s.all.items[g.index..][0..2];
    if (both[0].size == g.sizes[0] + by) return false;
    both[0].size = g.sizes[0] + by;
    both[1].size = g.sizes[1] - by;
    g.moved = true;
    d.group.widget.relayout();
    return true;
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Error!void {
    const d = from(w);
    w.flags.highlight = false;
    // What shows the new place is on top of them.
    const own = w.damage.own() or d.landing != null;
    if (own) try w.drawBox(c);
    for (d.group.children.items) |child| {
        if (own) child.damage = .{ .all = true, .expose = true };
        if (!child.damage.any()) continue;
        // The user can make it smaller than what is in it.
        try c.pushClip(child.rect);
        try Group.drawChild(child, c);
        c.popClip();
    }
    const landing = d.landing orelse return;
    const color = w.style.get(.selection_color);
    const r = landing.rect;
    const parts = color.split();
    c.drawImageIn(&.{ parts.r, parts.g, parts.b, 0x60 }, 1, r);
    c.color = color;
    for (0..@intCast(w.scaled(2))) |i| c.strokeRect(r.inset(@intCast(i)));
}
