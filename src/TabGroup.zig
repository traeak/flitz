// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Cards on top of each other, with a tab for each. The children are the cards,
//! usually groups, and their labels are on the tabs. The cards get all of the
//! room, so give them layouts.
//!
//! For documents see "keeps_width", "closing", "moving", "receiving" and "leaving".

const std = @import("std");
const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const DockGroup = @import("DockGroup.zig");
const Group = @import("Group.zig");
const Item = @import("items.zig").Item;
const Menu = @import("Menu.zig");
const Popup = @import("Popup.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const items = @import("items.zig");
const label_text = @import("label_text.zig");
const platform = @import("platform.zig");
const Monitor = @import("Monitor.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const TabGroup = @This();

const Error = Widget.Error;

/// The tab in front has the color, as the edge around the cards, and a line in the selection color. The others are a little darker.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_up.symbol, .color = .gray75 };

/// Appear when the mouse rests on a cross, and on the arrow. Change them for another language.
pub var close_text: []const u8 = "Close";
pub var more_text: []const u8 = "All tabs";

/// For cards that the user can close.
pub const Closing = struct {
    context: *anyopaque,
    /// The user wants to close this card. Nothing happened yet: destroy it, or first ask what to do with something that was not
    /// saved. May also destroy the whole TabGroup.
    close: *const fn (*anyopaque, *TabGroup, *Widget) app.Error!void,
    /// Which cards have a cross. Null is for all. Also asked while measuring and drawing, so it must not change anything.
    accepts: ?*const fn (*anyopaque, *Widget) bool = null,
};

/// For cards of other groups, also in other windows.
pub const Receiving = struct {
    context: *anyopaque = undefined,
    /// If this group may get the card of the other one. Null is for all. Also asked while the mouse moves, so it must not change
    /// anything.
    accepts: ?*const fn (*anyopaque, to: *TabGroup, from: *TabGroup, card: *Widget) bool = null,
};

/// For cards that are dropped outside of all windows of the program.
pub const Leaving = struct {
    context: *anyopaque = undefined,
    /// The user wants this card in a window of its own. Create that, but do not show it yet, and return the group for the card, which
    /// need not have "receiving". It then opens with the tab below the mouse, whatever its place was. Null leaves the card where it
    /// is.
    open: *const fn (*anyopaque, from: *TabGroup, card: *Widget) app.Error!?*TabGroup,
    /// Which cards may leave, such as only those that are not alone in their window. Null is for all. Also asked while the mouse
    /// moves, so it must not change anything.
    accepts: ?*const fn (*anyopaque, from: *TabGroup, card: *Widget) bool = null,
};

pub const Reason = enum {
    /// Another card is in front.
    chosen,
    /// A card is at another place, and in front now if it was not before.
    moved,
    /// A card has gone to another group. Maybe none is left.
    gave,
    /// A card of another group is here now, and in front. That group has called back before.
    received,
};

/// The tabs behind are lower.
const lower = 2;
/// The one in front covers this much of those beside it.
const wider = 2;

group: Group,
at_bottom: bool = false,
/// If there is not enough room the tabs are as wide as before, and the wheel scrolls them. An arrow at the end opens a menu
/// with all of them. Else they get narrower. Call group.widget.relayout() after setting this.
keeps_width: bool = false,
/// If set there is a cross on each tab that has room for one. A click with the middle mouse button closes a card, too, and so
/// does the delete key while the tabs have the focus.
closing: ?Closing = null,
/// If the user can drag tabs to other places. Alt with the left and right keys does the same while the tabs have the focus.
moving: bool = false,
/// If set the user can drag tabs of other groups here, if those have "moving". Alt and shift with the left and right keys does the
/// same, for the next group that takes the card. `.{}` takes all.
receiving: ?Receiving = null,
/// If set, and also "moving", the user can drop a tab outside of all windows to have it in a new one. Alt and shift with the up key
/// does the same.
leaving: ?Leaving = null,
/// The one that has made this. Its cards only go to other places there, also to new ones.
dock: ?*DockGroup = null,
/// Why it called back.
reason: Reason = .chosen,
/// The tab that the mouse button went down on.
pushed: ?*Widget = null,
push: enum { nothing, tab, cross, middle, move } = .nothing,
/// Whose cross is below the mouse.
hovered: ?*Widget = null,
/// Which card was in front the last time. If it is gone this is the next one, or the one before if there is none, which comes
/// to the front with the next layout.
front: ?usize = null,
/// How much of the tabs is hidden before the first one that is seen.
offset: i32 = 0,
/// If the next layout scrolls to the one in front.
reveals: bool = true,
/// While a tab is moved: where in it the mouse is, and what was before.
grabbed: i32 = 0,
moved_from: struct { place: usize, front: usize } = .{ .place = 0, .front = 0 },
/// If the tab gets a window of its own when it is dropped here. The pointer looks different then, and this is the one of before.
is_out: bool = false,
old_cursor: ?platform.Cursor = null,
/// If there is a timeout for scrolling.
scrolls: bool = false,
/// Where the tab of another group would go.
landing: ?usize = null,
/// While it is open.
menu: ?*Menu = null,
/// How many cards there were when the one with the focus was about to be closed.
refocus: ?usize = null,

/// While a tab is dragged over another group. These are cleared if one of them goes away.
var giver: ?*TabGroup = null;
var target: ?*TabGroup = null;

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .removing = removing, .destroy = destroy };

/// Calls back when the user changes to another card, or moves one. See "reason".
pub fn create(parent: *Group, rect: Rectangle) Error!*TabGroup {
    const t = try app.gpa.create(TabGroup);
    t.* = .{ .group = .init(&vtable, rect, "") };
    t.group.widget.style = &default_style;
    t.group.mirrors = true;
    errdefer t.group.widget.destroy();
    try parent.add(&t.group.widget);
    return t;
}

fn from(w: *Widget) *TabGroup {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

pub fn fromWidget(w: *Widget) ?*TabGroup {
    return if (w.vtable == &vtable) from(w) else null;
}

fn destroy(w: *Widget) void {
    const t = from(w);
    // It is no child, so nobody else would close it.
    if (t.menu) |m| {
        app.forget(m.widget());
        m.widget().parent = null;
    }
    t.group.deinit();
    app.gpa.destroy(t);
}

/// The index of the card in front.
pub fn value(t: *const TabGroup) ?usize {
    const all = t.group.children.items;
    for (all, 0..) |card, i| if (card.visible()) return i;
    if (all.len == 0) return null;
    return @min(t.front orelse all.len, all.len - 1);
}

pub fn current(t: *const TabGroup) ?*Widget {
    return t.group.children.items[t.value() orelse return null];
}

/// Several may go away before the next layout.
fn removing(w: *Widget, i: usize) void {
    const t = from(w);
    const all = t.group.children.items;
    const front = t.value().?;
    if (i == front) t.reveals = true;
    t.front = if (all.len == 1) null else without(front, i, all.len);
    if (t.push != .move) return;
    const card = t.pushed orelse return;
    const now = t.indexOf(card) orelse return;
    if (i == now) return;
    // Where it was before the drag began.
    const m = &t.moved_from;
    const others = if (now < i) i - 1 else i;
    const old = if (m.place <= others) others + 1 else others;
    m.* = .{ .place = without(m.place, old, all.len), .front = without(m.front, old, all.len) };
}

/// What an index is when there is one less.
fn without(index: usize, removed: usize, len: usize) usize {
    return if (removed < index) index - 1 else @min(index, len - 2);
}

/// Does not call back.
pub fn setCurrent(t: *TabGroup, card: *Widget) void {
    const old = t.front;
    t.bringUp(card);
    if (t.front == old) return;
    t.reveals = true;
    t.group.widget.relayout();
}

fn bringUp(t: *TabGroup, card: *Widget) void {
    const w = &t.group.widget;
    const inside = w.containsOptional(app.focus()) and !w.isFocused() and !card.containsOptional(app.focus());
    t.front = t.indexOf(card);
    for (t.group.children.items) |other| if (other != card and other.visible()) {
        other.hide();
        w.redraw();
    };
    if (!card.visible()) {
        t.reveals = true;
        w.relayout();
        card.show();
        w.redraw();
    }
    if (inside and !card.takeFocus()) _ = w.takeFocus();
}

pub fn indexOf(t: *const TabGroup, card: *const Widget) ?usize {
    return for (t.group.children.items, 0..) |other, i| {
        if (other == card) break i;
    } else null;
}

/// Gives a card another place. It is "to" afterwards. Does not call back.
pub fn move(t: *TabGroup, card: *Widget, to: usize) void {
    const g = &t.group;
    const all = g.children.items;
    const from_place = t.indexOf(card) orelse return;
    const place = @min(to, all.len - 1);
    if (place == from_place) return;
    const shown = t.current();
    const focused = if (g.focus_index) |i| if (i < all.len) all[i] else null else null;
    // Not with insert(), as that takes the card out of the window for a moment, and the focus from what is in it.
    if (from_place < place) {
        std.mem.rotate(*Widget, all[from_place .. place + 1], 1);
    } else std.mem.rotate(*Widget, all[place .. from_place + 1], from_place - place);
    if (focused) |w| g.focus_index = t.indexOf(w);
    if (shown) |w| t.front = t.indexOf(w);
    g.forgetSizes();
    g.widget.redraw();
}

/// May call back, so do nothing after it.
fn choose(t: *TabGroup, card: *Widget) void {
    if (card == t.current()) return;
    t.setCurrent(card);
    t.tell(.chosen);
}

/// The same.
fn tell(t: *TabGroup, reason: Reason) void {
    t.reason = reason;
    t.group.widget.doCallback();
}

fn canClose(t: *const TabGroup, card: *Widget) bool {
    const c = t.closing orelse return false;
    return if (c.accepts) |accepts| accepts(c.context, card) else true;
}

/// Asks the program to close it. The group may be gone after this.
fn close(t: *TabGroup, card: *Widget) app.Error!void {
    if (!t.canClose(card)) return;
    t.refocus = if (card.containsOptional(app.focus())) t.group.children.items.len else null;
    const c = t.closing.?;
    try c.close(c.context, t, card);
}

fn step(t: *TabGroup, back: bool) void {
    const all = t.group.children.items;
    const i = t.value() orelse return;
    t.choose(all[if (back) (if (i == 0) all.len - 1 else i - 1) else (i + 1) % all.len]);
}

// Places

fn stripHeight(t: *const TabGroup) Error!i32 {
    var high: i32 = 0;
    for (t.group.children.items) |card| high = @max(high, (try tabLabelSize(card)).h);
    return t.heightFor(high);
}

fn heightFor(t: *const TabGroup, label: i32) i32 {
    return label + 2 * t.group.widget.scaled(4) + lower;
}

fn tabLabelSize(card: *const Widget) Error!Widget.Size {
    const s = card.style;
    var size = try label_text.measureWith(s.get(.label_font), s.get(.label_size), card.label, 0, .{ .raw_label = card.flags.raw_label });
    if (card.image) |image| {
        const i = image.measure(.{ .w = 0, .h = 0 });
        size = .{ .w = size.w + i.w, .h = @max(size.h, i.h) };
    }
    return size;
}

fn crossSize(t: *const TabGroup) i32 {
    return @max(5, t.group.widget.scaled(7));
}

/// With the room around it, which is a square.
fn crossRoom(t: *const TabGroup) i32 {
    return t.crossSize() + t.group.widget.scaled(6);
}

pub fn tabWidth(t: *const TabGroup, card: *Widget) Error!i32 {
    return (try tabLabelSize(card)).w + 2 * t.group.widget.scaled(9) + if (t.canClose(card)) t.crossRoom() else 0;
}

/// Goes through the tabs. If there is not enough room they get narrower, or some of them are outside of it.
pub const Tabs = struct {
    t: *const TabGroup,
    y: i32,
    h: i32,
    total: i32,
    room: i32,
    /// If they keep their width, and do not have enough room.
    scrolls: bool = false,
    offset: i32 = 0,
    sum: i32 = 0,
    i: usize = 0,

    pub fn next(it: *Tabs) Error!?struct { *Widget, Rectangle } {
        const all = it.t.group.children.items;
        if (it.i == all.len) return null;
        const card = all[it.i];
        const left = it.scaled(it.sum);
        it.sum += try it.widthOf(card);
        it.i += 1;
        return .{ card, it.t.group.widget.placed(.init(left - it.offset, it.y, it.scaled(it.sum) - left, it.h)) };
    }
    fn strip(it: *const Tabs) Rectangle {
        return .init(0, it.y, it.t.group.widget.rect.w, it.h);
    }
    /// Where they can be seen.
    pub fn view(it: *const Tabs) Rectangle {
        return if (it.scrolls) it.t.group.widget.placed(.init(0, it.y, @max(0, it.room), it.h)) else it.strip();
    }
    /// The one that opens the menu.
    pub fn arrow(it: *const Tabs) Rectangle {
        const left = @max(0, it.room);
        return if (it.scrolls) it.t.group.widget.placed(.init(left, it.y, it.t.group.widget.rect.w - left, it.h)) else .{};
    }
    /// One that is wider than the view would hide its cross.
    fn widthOf(it: *const Tabs, card: *Widget) Error!i32 {
        const wide = try it.t.tabWidth(card);
        return if (it.scrolls) @min(wide, @max(1, it.room)) else wide;
    }
    fn scaled(it: *const Tabs, x: i32) i32 {
        if (it.scrolls or it.total <= it.room) return x;
        return @intCast(@divTrunc(@as(i64, x) * @max(0, it.room), it.total));
    }
};

fn arrowWidth(t: *const TabGroup) i32 {
    return t.group.widget.scaled(20);
}

/// Where the tabs are now.
pub fn tabs(t: *const TabGroup) Error!Tabs {
    const r = t.group.widget.rect;
    const h = try t.stripHeight();
    var total: i32 = 0;
    for (t.group.children.items) |card| total += try t.tabWidth(card);
    var it: Tabs = .{ .t = t, .y = if (t.at_bottom) r.h - h else 0, .h = h, .total = total, .room = r.w };
    if (!t.keeps_width or total <= it.room) return it;
    it.scrolls = true;
    it.room -= t.arrowWidth();
    it.total = 0;
    for (t.group.children.items) |card| it.total += try it.widthOf(card);
    it.offset = std.math.clamp(t.offset, 0, @max(0, it.total - it.room));
    return it;
}

/// Scrolls no more than needed to show the one in front.
fn revealFront(t: *TabGroup) Error!void {
    const card = t.current() orelse return;
    var it = try t.tabs();
    if (!it.scrolls) {
        t.offset = 0;
        return;
    }
    while (try it.next()) |tab| if (tab[0] == card) {
        t.offset = @min(@max(it.offset, it.sum - it.room), it.sum - tab[1].w);
        return;
    };
}

fn scrollBy(t: *TabGroup, pixels: i32) Error!void {
    const it = try t.tabs();
    const old = it.offset;
    t.offset = std.math.clamp(old + pixels, 0, @max(0, it.total - it.room));
    if (it.scrolls and t.offset != old) t.group.widget.redraw();
}

/// The cross of a card. Empty if it has none, or no room for it beside the text.
pub fn crossOf(t: *const TabGroup, card: *Widget, tab: Rectangle) Rectangle {
    const size = t.crossRoom();
    if (!t.canClose(card) or tab.w < 3 * size + t.group.widget.scaled(5)) return .{};
    const d: i32 = if (t.at_bottom) 0 else lower;
    return Widget.placedIn(.init(tab.right() - size - t.group.widget.scaled(3), tab.y + d + @divTrunc(tab.h - lower - size, 2), size, size), tab);
}

fn crossAtMouse(t: *const TabGroup) Error!?*Widget {
    var it = try t.tabs();
    if (!Widget.eventInside(it.view())) return null;
    while (try it.next()) |tab| if (Widget.eventInside(t.crossOf(tab[0], tab[1]))) return tab[0];
    return null;
}

fn cardArea(t: *const TabGroup) Error!Rectangle {
    const r = t.group.widget.rect;
    const h = try t.stripHeight();
    return .init(0, if (t.at_bottom) 0 else h, r.w, r.h - h);
}

fn tabAtMouse(t: *const TabGroup) Error!?*Widget {
    var it = try t.tabs();
    if (!Widget.eventInside(it.view())) return null;
    while (try it.next()) |tab| if (Widget.eventInside(tab[1])) return tab[0];
    return null;
}

/// From the start of the first one.
fn mouseAlong(t: *const TabGroup) Error!i32 {
    const x = app.current.x;
    return (if (app.right_to_left) t.group.widget.rect.w - 1 - x else x) + (try t.tabs()).offset;
}

/// The tab that is moved goes where its start is nearest to where the mouse has it. This does not depend on where it is now,
/// so tabs of different widths do not change places again and again.
fn moveOn(t: *TabGroup) Error!void {
    const card = t.pushed.?;
    if (t.dock) |d| if (try d.offer(t, card)) {
        leave();
        t.setOut(false);
        return t.move(card, t.moved_from.place);
    };
    const is_offered = try t.offer(card);
    t.setOut(!is_offered and t.isOutside() and t.canLeave(card));
    if (t.is_out) return t.move(card, t.moved_from.place);
    if (is_offered) {
        if (!t.scrolls and try scrollTarget(false)) {
            try t.group.widget.addTimeout(0.05);
            t.scrolls = true;
        }
        return;
    }
    const wanted = try t.mouseAlong() - t.grabbed;
    const it = try t.tabs();
    var best: usize = 0;
    var nearest: i32 = std.math.maxInt(i32);
    var sum: i32 = 0;
    var place: usize = 0;
    for (t.group.children.items) |other| {
        if (other == card) continue;
        const d: i32 = @intCast(@abs(it.scaled(sum) - wanted));
        if (d < nearest) {
            nearest = d;
            best = place;
        }
        place += 1;
        sum += try it.widthOf(other);
    }
    if (@abs(it.scaled(sum) - wanted) < nearest) best = place;
    t.move(card, best);
    if (t.scrolls or !it.scrolls or try t.edgeAtMouse() == 0) return;
    try t.group.widget.addTimeout(0.05);
    t.scrolls = true;
}

/// -1 at the start of the tabs or before it, 1 at their end, else 0. Also if they do not scroll further.
fn edgeAtMouse(t: *const TabGroup) Error!i32 {
    const it = try t.tabs();
    const x = try t.mouseAlong() - it.offset;
    const near = @min(t.group.widget.scaled(12), @divTrunc(it.room, 4));
    if (x < near and 0 < it.offset) return -1;
    return if (it.room - near <= x and it.offset < it.total - it.room) 1 else 0;
}

fn startMoving(t: *TabGroup) Error!void {
    const card = t.pushed.?;
    t.moved_from = .{ .place = t.indexOf(card) orelse return, .front = t.value().? };
    t.push = .move;
    t.setCurrent(card);
    // Else it could scroll away from the mouse.
    t.reveals = false;
}

// To another group

/// True if there is another group below the mouse that takes the card. It then shows where, and here the card is where it was.
fn offer(t: *TabGroup, card: *Widget) Error!bool {
    const found = t.below(card);
    if (target) |old| if (old != found) old.setLanding(null);
    giver = t;
    target = found;
    const to = found orelse return false;
    t.move(card, t.moved_from.place);
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    to.group.widget.placeMouse();
    to.setLanding(try to.placeAtMouse());
    return true;
}

/// The innermost one.
fn below(t: *TabGroup, card: *Widget) ?*TabGroup {
    const own = &t.group.widget;
    const window = app.windowBelow(own.topWindow() orelse return null) orelse return null;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    var w = window.widget();
    var found: ?*TabGroup = null;
    search: while (true) {
        w.placeMouse();
        if (!Widget.eventInside(.sized(w.rect.w, w.rect.h))) return found;
        if (w == own) return null;
        if (fromWidget(w)) |other| if (other.takes(t, card)) {
            found = other;
        };
        const g = w.asGroup() orelse return found;
        var i = g.children.items.len;
        while (0 < i) {
            i -= 1;
            const child = g.children.items[i];
            if (child.takesEvents() and child.rect.contains(app.current.x, app.current.y)) {
                w = child;
                continue :search;
            }
        }
        return found;
    }
}

fn takes(to: *TabGroup, t: *TabGroup, card: *Widget) bool {
    if (to.dock != t.dock) return false;
    if (to.dock) |d| return d.accepts(to, card);
    const r = to.receiving orelse return false;
    return if (r.accepts) |accepts| accepts(r.context, to, t, card) else true;
}

/// Between two tabs, or at the end if the mouse is on the card.
fn placeAtMouse(t: *const TabGroup) Error!usize {
    const all = t.group.children.items;
    var it = try t.tabs();
    if (!Widget.eventInside(it.strip())) return all.len;
    const along = try t.mouseAlong();
    while (try it.next()) |tab| if (along < it.scaled(it.sum) - @divTrunc(tab[1].w, 2)) return it.i - 1;
    return all.len;
}

fn setLanding(t: *TabGroup, place: ?usize) void {
    if (t.landing == place) return;
    t.landing = place;
    t.group.widget.redraw();
}

/// Near the ends of the tabs. False if there is nothing to scroll. Without "now" this is all that it tells.
fn scrollTarget(now: bool) Error!bool {
    const to = target orelse return false;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    to.group.widget.placeMouse();
    const it = try to.tabs();
    if (!it.scrolls or !Widget.eventInside(it.strip())) return false;
    const edge = try to.edgeAtMouse();
    if (now) try to.scrollBy(edge * to.group.widget.scaled(12));
    return edge != 0;
}

/// The tab is dropped, or no longer dragged.
fn leave() void {
    if (target) |to| to.setLanding(null);
    giver = null;
    target = null;
}

/// The widget goes away or into another group, or it is hidden.
pub fn forget(w: *Widget) void {
    if (target) |to| if (w.contains(&to.group.widget)) {
        to.landing = null;
        target = null;
    };
    if (giver) |t| if (w.contains(&t.group.widget)) leave();
}

// To a new window

fn canLeave(t: *TabGroup, card: *Widget) bool {
    const l = t.leaving orelse return false;
    // It could not be used before the dialog is answered.
    if (app.modal() != null) return false;
    return if (l.accepts) |accepts| accepts(l.context, t, card) else true;
}

/// Not right beside the window, where its frame is, and where one gets easily while moving a tab.
fn isOutside(t: *TabGroup) bool {
    const w = &t.group.widget;
    const window = w.topWindow() orelse return false;
    const near: i64 = w.scaled(24);
    return near * near < Monitor.distance(window.widget().rect, app.current.x_root, app.current.y_root) and app.isOutside(window);
}

fn setOut(t: *TabGroup, out: bool) void {
    if (t.is_out == out) return;
    t.is_out = out;
    const w = &t.group.widget;
    if (out) t.old_cursor = w.cursor;
    w.setCursor(if (out) .move else t.old_cursor);
}

/// False if the program does not want that. May call back, so do nothing after it if it is true. Without a place for the
/// mouse the new window is near the old one.
fn giveOut(t: *TabGroup, card: *Widget, at: ?platform.Place) app.Error!bool {
    const l = t.leaving.?;
    // forget() clears this if the group goes away.
    giver = t;
    const opened = l.open(l.context, t, card);
    const is_here = giver == t;
    leave();
    const to = try opened orelse return !is_here;
    if (!is_here) return true;
    if (to == t or t.indexOf(card) == null) return false;
    try t.give(card, to, to.group.children.items.len, .{ .at = at });
    return true;
}

const Spot = struct { at: ?platform.Place };

/// Where the window opens that has the card now.
fn placeOpened(t: *TabGroup, card: *Widget, to: *TabGroup, spot: Spot) Error!void {
    const window = to.group.widget.topWindow() orelse return;
    if (window.isShown()) return;
    try window.prepare();
    const w = window.widget();
    const old = if (t.group.widget.topWindow()) |own| own.widget().rect else w.rect;
    const step_ = t.group.widget.scaled(24);
    var x = old.x + step_;
    var y = old.y + step_;
    if (spot.at) |at| {
        var it = try to.tabs();
        const tab = while (try it.next()) |tab| {
            if (tab[0] == card) break tab[1];
        } else it.strip();
        const along = std.math.clamp(t.grabbed, 0, @max(0, tab.w - 1));
        x = at.x - if (app.right_to_left) tab.right() - 1 - along else tab.x + along;
        y = at.y - tab.centerY();
        var v: ?*Widget = &to.group.widget;
        while (v) |inner| : (v = inner.parentWidget()) if (inner != w) {
            x -= inner.rect.x;
            y -= inner.rect.y;
        };
    }
    // All of it can be seen, if there is room, and its frame above it, too.
    const room = if (spot.at) |at| Monitor.at(at.x, at.y).work else Monitor.at(x, y).work;
    w.rect.x = @max(room.x, @min(x, room.right() - w.rect.w));
    w.rect.y = @max(room.y + step_, @min(y, room.bottom() - w.rect.h));
    window.placed = true;
}

/// Both call back, so do nothing after it. The card is at the place from where it was dragged. The spot is for a window that is
/// not open yet.
pub fn give(t: *TabGroup, card: *Widget, to: *TabGroup, place: usize, opened: ?Spot) Error!void {
    if (t.dock) |d| try d.keepWanted();
    const g = &t.group;
    const all = g.children.items;
    const i = t.indexOf(card).?;
    const front = @min(t.moved_from.front, all.len - 1);
    const next = if (front == i) null else all[front];
    const on_tabs = g.widget.isFocused();
    const focused = if (app.focus()) |f| (if (card.contains(f)) f else null) else null;
    // Changes nothing if it fails.
    try to.group.insert(card, @min(place, to.group.children.items.len));
    t.pushed = null;
    t.hovered = null;
    if (next) |other| t.setCurrent(other);
    g.widget.relayout();
    g.widget.redraw();
    to.bringUp(card);
    to.reveals = true;
    to.group.widget.relayout();
    to.group.widget.redraw();
    // The card is there already, so the window has to open in any case.
    if (opened) |spot| t.placeOpened(card, to, spot) catch |err| app.fail(err);
    // It may have had the focus before it was dragged.
    if (g.widget.topWindow() != to.group.widget.topWindow()) app.focusMoved(g.widget.topWindow(), if (on_tabs) &to.group.widget else card) else if (on_tabs) app.setFocus(&to.group.widget) else if (focused) |f| app.setFocus(f) else _ = to.group.widget.takeFocus();
    // The first callback may destroy the other group. Then forget() clears this.
    target = to;
    t.tell(.gave);
    const still = target;
    target = null;
    if (still) |other| other.tell(.received);
}

/// To the next group that takes it, or the one before. Those in other windows come after all that are here. False if there is
/// none. May call back.
fn giveByKey(t: *TabGroup, card: *Widget, back: bool) Error!bool {
    const window = t.group.widget.topWindow() orelse return false;
    var found: std.ArrayList(*TabGroup) = .empty;
    defer found.deinit(app.gpa);
    try t.findOthers(card, window.widget(), &found);
    for (app.windows.items) |other| {
        if (other != window and other.kind == .normal and !app.isBlocked(other)) try t.findOthers(card, other.widget(), &found);
    }
    const all = found.items;
    if (all.len < 2) return false;
    const i = std.mem.indexOfScalar(*TabGroup, all, t) orelse return false;
    const to = all[if (back) (i + all.len - 1) % all.len else (i + 1) % all.len];
    const place = t.indexOf(card).?;
    t.moved_from = .{ .place = place, .front = place };
    try t.give(card, to, to.group.children.items.len, null);
    return true;
}

/// With this one if it is there, in the order in which they are in the window.
fn findOthers(t: *TabGroup, card: *Widget, w: *Widget, found: *std.ArrayList(*TabGroup)) Error!void {
    if (w == card or !w.takesEvents()) return;
    if (fromWidget(w)) |other| if (other == t or other.takes(t, card)) try found.append(app.gpa, other);
    if (w.asGroup()) |g| for (g.children.items) |child| try t.findOthers(card, child, found);
}

/// With "undo" everything is as before it began.
fn stopPush(t: *TabGroup, undo: bool) void {
    if (t.push == .move) {
        leave();
        if (t.dock) |d| d.setLanding(null);
    }
    if (t.push == .move and undo) if (t.pushed) |card| if (t.indexOf(card) != null) {
        t.move(card, t.moved_from.place);
        const all = t.group.children.items;
        t.setCurrent(all[@min(t.moved_from.front, all.len - 1)]);
    };
    t.setOut(false);
    t.push = .nothing;
    t.pushed = null;
    t.group.widget.redraw();
}

/// All tabs in a menu. May call back, so do nothing after it.
fn openMenu(t: *TabGroup) app.Error!void {
    if (try t.askMenu()) |card| t.choose(card);
}

/// If it is null the group may be gone.
fn askMenu(t: *TabGroup) app.Error!?*Widget {
    const g = &t.group;
    const m: *Menu = try .create(.button, g, .{}, "");
    // It is not a card. While it is open it only has to know its window.
    g.remove(m.widget());
    m.widget().parent = g;
    t.menu = m;
    defer {
        // Else this group is gone.
        if (m.widget().parent != null) t.menu = null;
        m.widget().parent = null;
        m.widget().destroy();
    }
    m.drops_down = true;
    m.group.focus_index = t.value();
    const front = t.current();
    for (g.children.items) |card| {
        const item = &(try Item.create(&m.group, "", null)).widget;
        item.flags.raw_label = card.flags.raw_label;
        try item.copyLabel(card.label);
        item.image = card.image;
        item.tooltip = card.tooltip;
        item.type = .radio;
        item.flags.state = card == front;
        item.callback.data = card;
    }
    var area = (try t.tabs()).arrow();
    var w: ?*Widget = &g.widget;
    while (w) |v| : (w = v.parentWidget()) area = area.moved(v.rect.x, v.rect.y);
    // If this group is gone by then nothing was chosen.
    const chosen = try Popup.run(m, area) orelse return null;
    return for (g.children.items) |card| {
        if (@as(?*anyopaque, card) == chosen.callback.data) break card;
    } else null;
}

fn measure(w: *const Widget) Error!Widget.Size {
    const t = from(@constCast(w));
    var size: Widget.Size = .{ .w = 0, .h = 0 };
    for (t.group.children.items) |card| {
        const v = try card.measure();
        size = .{ .w = @max(size.w, v.w), .h = @max(size.h, v.h) };
    }
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    var wide: i32 = 0;
    for (t.group.children.items) |card| wide += try t.tabWidth(card);
    if (t.keeps_width) wide = @min(wide, w.scaled(100) + t.arrowWidth());
    return .{
        .w = @max(size.w + 1000 - inside.w, wide),
        .h = size.h + 1000 - inside.h + try t.stripHeight(),
    };
}

/// What this would measure with only that card.
pub fn sizeWith(t: *const TabGroup, card: *const Widget) Error!Widget.Size {
    const size = try card.measure();
    const inside = t.group.widget.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = size.w + 1000 - inside.w, .h = size.h + 1000 - inside.h + t.heightFor((try tabLabelSize(card)).h) };
}

fn layout(w: *Widget) Error!void {
    const t = from(w);
    try Widget.layoutDefault(w);
    // New cards are visible.
    if (t.current()) |card| t.bringUp(card);
    if (t.refocus) |before| if (t.group.children.items.len < before) {
        t.refocus = null;
        // After a question the window may have given it to the tabs, as no card could be seen then.
        if (app.focus() == null or w.isFocused()) if (t.current()) |card| if (!card.takeFocus()) {
            _ = w.takeFocus();
        };
    };
    if (t.reveals or (w.layout_damage.w and t.push != .move)) try t.revealFront();
    t.reveals = false;
    const place = w.style.get(.box).inset(.{}, try t.cardArea());
    for (t.group.children.items) |card| {
        card.resize(place);
        if (!card.layout_damage.any()) continue;
        // A label may have changed.
        if (card.layout_damage.contents) w.redraw();
        try card.layout();
        card.layout_damage = .{};
    }
    if (t.dock) |d| try d.wasLaidOut(t);
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(t: *TabGroup, e: Event) app.Error!bool {
    const w = &t.group.widget;
    const card = t.current() orelse return Widget.handleDefault(w, e);
    const contents = try t.cardArea();
    // The program did not close it then.
    if (e == .push or e == .key) t.refocus = null;
    switch (e) {
        .push => {
            if (w.isPushed()) return true;
            if (Widget.eventInside(contents)) return card.send(e);
            if (Widget.eventInside((try t.tabs()).arrow())) {
                try t.openMenu();
                return true;
            }
            t.pushed = try t.tabAtMouse();
            const tab = t.pushed orelse return false;
            w.redraw();
            t.push = if (app.current.button == .middle and t.canClose(tab)) .middle else if (try t.crossAtMouse() != null) .cross else .tab;
            var it = try t.tabs();
            while (try it.next()) |other| if (other[0] == tab) {
                t.grabbed = try t.mouseAlong() - (it.scaled(it.sum) - other[1].w);
            };
            return true;
        },
        .drag => {
            // It may have been destroyed meanwhile.
            if (t.pushed) |tab| if (t.indexOf(tab) == null) t.stopPush(false);
            if (t.push == .tab and t.moving and !app.current.is_click and t.pushed != null) try t.startMoving();
            switch (t.push) {
                .move => try t.moveOn(),
                .tab => {
                    const at = try t.tabAtMouse();
                    if (at != t.pushed) w.redraw();
                    t.pushed = at;
                },
                .cross => try t.hover(),
                else => {},
            }
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            const was = t.push;
            const tab = t.pushed;
            const from_place = t.moved_from;
            const to = if (was == .move) target else null;
            const landing = if (to) |other| other.landing else null;
            const docks = if (t.dock) |d| d.landing else null;
            const out = was == .move and t.is_out;
            t.stopPush(false);
            switch (was) {
                .tab => if (try t.tabAtMouse()) |chosen| t.choose(chosen),
                .cross => if (try t.crossAtMouse()) |at| if (at == tab) try t.close(at),
                .middle => if (try t.tabAtMouse()) |at| if (at == tab) try t.close(at),
                .move => {
                    if (docks) |place| if (t.indexOf(tab.?) != null) {
                        try t.dock.?.drop(t, tab.?, place);
                        return true;
                    };
                    if (to) |other| if (landing) |place| if (t.indexOf(tab.?) != null) {
                        try t.give(tab.?, other, place, null);
                        return true;
                    };
                    if (out and t.indexOf(tab.?) != null) if (try t.giveOut(tab.?, .{ .x = app.current.x_root, .y = app.current.y_root })) return true;
                    if (t.indexOf(tab.?)) |place| if (place != from_place.place) t.tell(.moved) else if (place != from_place.front) t.tell(.chosen);
                },
                .nothing => {},
            }
            return true;
        },
        .timeout => {
            t.scrolls = false;
            if (t.push != .move or t.indexOf(t.pushed.?) == null) return true;
            if (target != null) _ = try scrollTarget(true) else if (!t.is_out) try t.scrollBy(try t.edgeAtMouse() * w.scaled(12));
            try t.moveOn();
            return true;
        },
        .cancel => {
            if (t.push != .move) return false;
            t.stopPush(true);
            return true;
        },
        .hide => t.stopPush(true),
        .leave => {
            if (t.hovered != null) w.redraw();
            t.hovered = null;
        },
        .mouse_wheel => {
            if (Widget.eventInside(contents)) return card.send(e);
            if (!(try t.tabs()).scrolls) return false;
            try t.scrollBy(@intFromFloat(@round((app.current.dx + app.current.dy) * @as(f32, @floatFromInt(w.scaled(40))))));
            try t.hover();
            return true;
        },
        .dnd_drag => return Widget.eventInside(contents) and card.send(e),
        .enter, .move => {
            if (Widget.eventInside(contents) and card.send(e)) return true;
            _ = Widget.handleDefault(w, e);
            try t.hover();
            const it = try t.tabs();
            const arrow = it.arrow();
            if (Widget.eventInside(arrow)) {
                Tooltip.enter(w, arrow, more_text);
                return true;
            }
            // The hint of a card is also on its tab.
            const tab = try t.tabAtMouse();
            Tooltip.enter(w, it.strip(), if (t.hovered != null) close_text else if (tab) |other| other.tooltip else "");
            return true;
        },
        .focus => {
            if (w.isFocused()) {
                w.redraw();
                return true;
            }
            // The tabs come first, or last if they are at the bottom.
            const tabs_next = switch (t.group.navigationKey()) {
                .left, .up => t.at_bottom,
                .right, .down => !t.at_bottom,
                else => false,
            };
            return tabs_next or card.takeFocus() or true;
        },
        .unfocus => {
            w.redraw();
            return true;
        },
        .key => {
            const key = app.readingKey();
            const m = app.current.modifiers;
            if (w.isFocused() and t.moving and m.alt and !m.ctrl and !m.meta and !m.shift and (key == .left or key == .right)) {
                const i = t.value().?;
                if (if (key == .left) i == 0 else i + 1 == t.group.children.items.len) return true;
                t.move(card, if (key == .left) i - 1 else i + 1);
                t.reveals = true;
                t.tell(.moved);
                return true;
            }
            if (w.isFocused() and t.moving and m.alt and m.shift and !m.ctrl and !m.meta and (key == .left or key == .right)) return t.giveByKey(card, key == .left);
            if (w.isFocused() and t.moving and m.alt and m.shift and !m.ctrl and !m.meta and key == .up and t.canLeave(card)) {
                const place = t.indexOf(card).?;
                t.moved_from = .{ .place = place, .front = place };
                _ = try t.giveOut(card, null);
                return true;
            }
            if (t.dock) |d| if (w.isFocused() and m.ctrl and m.shift and !m.alt and !m.meta) if (@as(?DockGroup.Side, switch (key) {
                .left => .before,
                .right => .after,
                .up => .above,
                .down => .below,
                else => null,
            })) |side| {
                try d.moveTo(t, card, side);
                return true;
            };
            if (w.isFocused() and key == .delete and t.canClose(card)) {
                try t.close(card);
                return true;
            }
            if (w.isFocused()) switch (key) {
                .space, .right => {
                    t.step(false);
                    return true;
                },
                .backspace, .left => {
                    t.step(true);
                    return true;
                },
                else => {},
            };
            if (t.otherCard()) return true;
            const to_contents = switch (t.group.navigationKey()) {
                .left, .up => t.at_bottom,
                .right, .down => !t.at_bottom,
                else => return false,
            };
            if (to_contents and w.isFocused()) return card.takeFocus();
            if (to_contents or w.isFocused()) return false;
            app.setFocus(w);
            return true;
        },
        .shortcut => {
            if (card.send(e) or t.otherCard()) return true;
            if (!w.reallyVisible()) return false;
            for (t.group.children.items) |other| if (other.reallyActive() and other.testLabelShortcut()) {
                t.choose(other);
                return true;
            };
            return false;
        },
        else => {},
    }
    return Group.handleWidget(w, e);
}

fn hover(t: *TabGroup) Error!void {
    const at = try t.crossAtMouse();
    if (at == t.hovered) return;
    t.hovered = at;
    t.group.widget.redraw();
}

/// With ctrl and the tab key.
fn otherCard(t: *TabGroup) bool {
    const m = app.current.modifiers;
    if (app.current.key != .tab or !m.ctrl or !t.group.widget.reallyVisible()) return false;
    t.step(m.shift);
    return true;
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Error!void {
    const t = from(w);
    const card = t.current();
    if (!w.damage.own()) {
        if (card) |v| if (v.damage.any()) try Group.drawChild(v, c);
        return;
    }
    w.flags.highlight = false;
    try w.drawBackground(c);
    const area = try t.cardArea();
    c.setStyle(w.style, w.flags);
    try w.style.get(.box).draw(c, area);
    // From both sides to the one in front.
    var it = try t.tabs();
    var front: ?Rectangle = null;
    {
        // The one in front reaches into the edge of the card.
        const seen = it.view();
        if (it.scrolls) try c.pushClip(.init(seen.x, seen.y - 1, seen.w, seen.h + 2));
        defer if (it.scrolls) c.popClip();
        while (try it.next()) |tab| {
            if (tab[0] == card) front = tab[1] else try t.drawTab(c, tab[0], tab[1], false);
        }
        if (front) |r| try t.drawTab(c, card.?, r, true);
    }
    if (t.landing) |place| try t.drawLanding(c, place);
    if (it.scrolls) {
        c.setStyle(w.style, w.flags);
        c.color = c.color.contrast(w.style.get(.color));
        const r = it.arrow();
        const size = w.scaled(12);
        try items.drawArrow(c, .init(r.x + @divTrunc(r.w - size, 2), r.y + @divTrunc(r.h - size, 2), size, size), .down);
    }
    if (card) |v| {
        v.damage = .{ .all = true, .expose = true };
        try Group.drawChild(v, c);
    }
}

/// A line in front of a tab, or behind the last one.
fn drawLanding(t: *const TabGroup, c: *Canvas, place: usize) Error!void {
    const w = &t.group.widget;
    var it = try t.tabs();
    while (it.i < place) if (try it.next() == null) break;
    const thick = w.scaled(2);
    const most = @max(1, it.view().w - thick - 1);
    const r = w.placed(.init(std.math.clamp(it.scaled(it.sum) - it.offset - @divTrunc(thick, 2), 1, most), it.y, thick, it.h));
    // With light edges, as the tab in front has a line of the same color.
    c.color = w.style.get(.color);
    c.fillRect(.init(r.x - 1, r.y, r.w + 2, r.h));
    c.color = w.style.get(.selection_color);
    c.fillRect(r);
}

/// Around the sides and the edge away from the cards, whose corners are round.
fn traceTab(t: *const TabGroup, c: *Canvas, r: Rectangle, part: enum { all, start, end }) Error!void {
    const round: f32 = @floatFromInt(@min(t.group.widget.scaled(4), @divTrunc(r.w, 2)));
    const left = @as(f32, @floatFromInt(r.x)) + 0.5;
    const right = @as(f32, @floatFromInt(r.right())) - 0.5;
    const above = @as(f32, @floatFromInt(r.y)) + 0.5;
    const below_ = @as(f32, @floatFromInt(r.bottom())) - 0.5;
    const foot = if (t.at_bottom) @as(f32, @floatFromInt(r.y)) else @as(f32, @floatFromInt(r.bottom()));
    const top = if (t.at_bottom) below_ else above;
    const inward: f32 = if (t.at_bottom) -round else round;
    const steps = 6;
    if (part != .end) {
        try c.addVertex(left, foot);
        for (0..steps + 1) |i| {
            const angle = @as(f32, @floatFromInt(i)) / steps * std.math.pi / 2;
            try c.addVertex(left + round * (1 - @cos(angle)), top + inward * (1 - @sin(angle)));
        }
    }
    // Light and dark meet in the middle of the other corner.
    const half = steps / 2;
    const first: usize = if (part == .end) half else 0;
    const last: usize = if (part == .start) half else steps;
    for (first..last + 1) |i| {
        const angle = @as(f32, @floatFromInt(i)) / steps * std.math.pi / 2;
        try c.addVertex(right - round * (1 - @sin(angle)), top + inward * (1 - @cos(angle)));
    }
    if (part != .start) try c.addVertex(right, foot);
}

fn drawTab(t: *const TabGroup, c: *Canvas, card: *Widget, place: Rectangle, front: bool) Error!void {
    if (place.w <= 0) return;
    const w = &t.group.widget;
    const down = !front and t.pushed == card and t.push == .tab;
    const own = w.style.get(.color);
    const fill = if (front) own else own.lerp(w.style.get(.text_color).contrast(own), if (down) 0.2 else 0.08);
    var r = place;
    if (front) {
        // It also covers the edge around the cards, so that both are one.
        r.x = @max(0, place.x - wider);
        r.w = @min(w.rect.w, place.right() + wider) - r.x;
        r.h += 1;
        if (t.at_bottom) r.y -= 1;
    } else {
        r.h -= lower;
        if (!t.at_bottom) r.y += lower;
    }
    c.color = fill;
    try t.traceTab(c, r, .all);
    try c.fillPath();
    if (front) {
        // Below the light edge, and only as long as that is straight.
        const thick = w.scaled(2);
        const round = w.scaled(4);
        c.color = w.style.get(.selection_color);
        c.fillRect(.init(r.x + round, if (t.at_bottom) r.bottom() - 1 - thick else r.y + 1, @max(0, r.w - 2 * round), thick));
    }
    const line = c.line;
    c.line = .{ .width = 1 };
    // The light comes from above.
    c.color = .gray99;
    try t.traceTab(c, r, .start);
    try c.strokePath();
    c.color = .gray33;
    try t.traceTab(c, r, .end);
    try c.strokePath();
    if (t.at_bottom) c.fillRect(.init(r.x + w.scaled(4), r.bottom() - 1, @max(0, r.w - 2 * w.scaled(4)), 1));
    c.line = line;

    var inside = place;
    inside.h -= lower;
    if (!t.at_bottom) inside.y += lower;
    const cross = t.crossOf(card, place);
    if (!cross.isEmpty()) {
        const ink = card.style.get(.label_color).contrast(fill);
        if (t.hovered == card) {
            c.color = fill.lerp(ink, if (t.push == .cross and t.pushed == card) 0.35 else 0.2);
            c.fillRect(cross);
        }
        c.color = if (w.reallyActive()) ink else ink.lerp(fill, 0.5);
        try items.drawCross(c, cross, t.crossSize());
        inside = if (app.right_to_left) .init(cross.right(), inside.y, inside.right() - cross.right(), inside.h) else .init(inside.x, inside.y, cross.x - inside.x, inside.h);
    }
    try c.pushClip(inside);
    defer c.popClip();
    var flags = card.flags.without(.align_mask).with(.{ .output = true, .align_inside = true });
    flags.highlight = false;
    flags.focused = front and w.isFocused();
    // The start of a text is more useful than its middle.
    if (t.keeps_width and inside.w < (try tabLabelSize(card)).w) flags = flags.with(Widget.onScreen(.{ .align_left = true }));
    c.setStyle(card.style, flags);
    c.color = card.style.get(.label_color).contrast(fill);
    if (!card.reallyActive()) c.color = c.color.lerp(fill, 0.5);
    var text = inside;
    if (card.image) |image| {
        const size = image.measure(.{ .w = 0, .h = 0 });
        const before = @max(0, (text.w - (try tabLabelSize(card)).w) >> 1);
        try image.draw(c, Widget.placedIn(.init(text.x + before, text.y + ((text.h - size.h) >> 1), size.w, size.h), text));
        var rest = text;
        rest.setLeft(text.x + before + size.w);
        text = Widget.placedIn(rest, text);
        flags = flags.with(Widget.onScreen(.{ .align_left = true }));
    }
    try card.style.get(.label_type).draw(c, card.label, text, flags);
    if (flags.focused) c.focusRect(Rectangle.init(inside.x, inside.y, inside.w, inside.h).inset(w.scaled(3)));
}
