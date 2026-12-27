// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows, or the items of an IconView, that the user drags from one Browser, Table or IconView to another one, also in another window. The list that they come from gets
//! all events of the mouse, and asks here what is below it. With the keyboard ctrl+X takes them, and ctrl+V puts them into the
//! list that has the focus then.

const app = @import("app.zig");
const Browser = @import("Browser.zig");
const Canvas = @import("Canvas.zig");
const IconView = @import("IconView.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Table = @import("Table.zig");
const Widget = @import("Widget.zig");

const Error = app.Error;

/// Something with rows. Those of an IconView are its items.
pub const RowList = union(enum) {
    browser: *Browser,
    table: *Table,
    icons: *IconView,

    pub fn widget(l: RowList) *Widget {
        return switch (l) {
            inline else => |v| &v.group.widget,
        };
    }

    fn of(w: *Widget) ?RowList {
        if (Browser.fromWidget(w)) |b| return .{ .browser = b };
        if (Table.fromWidget(w)) |t| return .{ .table = t };
        if (IconView.fromWidget(w)) |v| return .{ .icons = v };
        return null;
    }

    fn receives(l: RowList) bool {
        return switch (l) {
            inline else => |v| v.receiving != null,
        };
    }

    fn moves(l: RowList) bool {
        return switch (l) {
            inline else => |v| v.moving != null,
        };
    }

    fn hasSelected(l: RowList) Error!bool {
        return switch (l) {
            inline else => |v| v.hasSelected(),
        };
    }

    fn is(a: RowList, b: RowList) bool {
        return a.widget() == b.widget();
    }

    fn forgetLanding(l: RowList) void {
        switch (l) {
            inline else => |v| v.setLanding(null),
        }
    }
};

/// While the mouse is over another list than that of the rows. These are cleared if one of them goes away.
var source: ?RowList = null;
var target: ?RowList = null;
/// Its selected rows wait for ctrl+V.
var taken: ?RowList = null;

/// If the list has the focus. If this is true it may be gone, as both lists may have called back.
pub fn handleKey(l: RowList) Error!bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta or !l.widget().isFocused()) return false;
    if (app.current.key == .escape and !m.ctrl and !m.shift and takenNear(l) != null) {
        putBack();
        return true;
    }
    const c = app.current.key.character() orelse return false;
    if (!m.ctrl) return false;
    if (c == 'x' and !m.shift) {
        if (!l.moves() or !hasOther(l.widget()) or !try l.hasSelected()) return false;
        putBack();
        taken = l;
        l.widget().redraw();
        return true;
    }
    if (c != 'v') return false;
    const from = takenNear(l) orelse return false;
    if (from.is(l)) return true;
    if (!l.receives()) return false;
    // The program may have changed something since then.
    if (!from.moves() or !try from.hasSelected()) {
        putBack();
        return true;
    }
    const fits = switch (l) {
        inline else => |v| try v.landAtCurrent(from, m.shift),
    };
    // They can still go elsewhere.
    if (!fits) return true;
    putBack();
    source = from;
    target = l;
    return give(from);
}

fn putBack() void {
    const l = taken orelse return;
    taken = null;
    l.widget().redraw();
    // The line in there goes away.
    if (app.focus()) |w| w.redraw();
}

/// Where rows would go. Has light edges, as the rows beside it may be selected and have the same color.
pub fn drawLine(w: *const Widget, c: *Canvas, r: Rectangle) void {
    c.color = w.style.get(.color);
    c.fillRect(.init(r.x, r.y - 1, r.w, r.h + 2));
    c.color = w.style.get(.selection_color);
    c.fillRect(r);
}

/// Not if a dialog keeps the user from what is in the window of the rows.
fn takenNear(l: RowList) ?RowList {
    const from = taken orelse return null;
    const window = from.widget().topWindow() orelse return null;
    return if (window == l.widget().topWindow() or !app.isBlocked(window)) from else null;
}

pub fn isTaken(l: RowList) bool {
    return if (taken) |t| t.is(l) else false;
}

/// The list whose rows ctrl+V would put into this one.
pub fn waitingFor(l: RowList) ?RowList {
    const from = takenNear(l) orelse return null;
    return if (!from.is(l) and l.receives() and l.widget().isFocused()) from else null;
}

/// True if there is another list below the mouse that has "receiving". It then shows where the rows would go.
pub fn offer(from: RowList) Error!bool {
    putBack();
    const found = below(from.widget());
    if (target) |old| if (found == null or found.?.widget() != old.widget()) old.forgetLanding();
    source = from;
    target = found;
    const to = found orelse return false;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    to.widget().placeMouse();
    switch (to) {
        inline else => |v| try v.landFrom(from),
    }
    return true;
}

/// The innermost one.
fn below(from: *Widget) ?RowList {
    const window = app.windowBelow(from.topWindow() orelse return null) orelse return null;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    var w = window.widget();
    var found: ?RowList = null;
    search: while (true) {
        w.placeMouse();
        if (!Widget.eventInside(.sized(w.rect.w, w.rect.h))) return found;
        if (w == from) return null;
        if (RowList.of(w)) |l| if (l.receives()) {
            found = l;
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

/// If the rows can go to another list in a window that is open.
pub fn hasOther(from: *Widget) bool {
    const own = from.topWindow() orelse return false;
    if (receiverIn(own.widget(), from)) return true;
    for (app.windows.items) |window| {
        if (window != own and window.kind == .normal and !app.isBlocked(window) and receiverIn(window.widget(), from)) return true;
    }
    return false;
}

fn receiverIn(w: *Widget, from: *Widget) bool {
    if (w == from or !w.takesEvents()) return false;
    if (RowList.of(w)) |l| if (l.receives()) return true;
    if (w.asGroup()) |g| for (g.children.items) |child| if (receiverIn(child, from)) return true;
    return false;
}

/// If the mouse is where the rows are dragged to other programs. That is anywhere outside of their list, but
/// if there is another one that takes them it is outside of the window, and of others that have one.
pub fn isOutside(from: *Widget) bool {
    if (Widget.eventInside(.sized(from.rect.w, from.rect.h))) return false;
    if (!hasOther(from)) return true;
    const own = from.topWindow().?;
    const window = app.windowBelow(own) orelse return true;
    return window != own and !receiverIn(window.widget(), from);
}

/// See ScrollArea.edgeAtMouse(), for the other list. Null if the mouse is not over one.
pub fn edgeAtMouse() ?i32 {
    const to = target orelse return null;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    to.widget().placeMouse();
    return switch (to) {
        inline else => |v| v.area.edgeAtMouse(),
    };
}

/// Scrolls the other list near its edges. False if the mouse is not over one.
pub fn scroll() bool {
    const edge = edgeAtMouse() orelse return false;
    switch (target.?) {
        inline else => |v| v.scrollLines(edge),
    }
    return true;
}

/// The rows are dropped, or no longer dragged.
pub fn leave() void {
    if (target) |to| to.forgetLanding();
    source = null;
    target = null;
}

/// The mouse button was released. False if that was not over another list. Else both have told their
/// callbacks, which may have destroyed them.
pub fn give(from: RowList) bool {
    const to = target orelse return false;
    const received = switch (to) {
        inline else => |v| v.receiveFrom(from),
    } catch |err| failed: {
        app.fail(err);
        break :failed false;
    };
    if (!received) {
        leave();
        switch (from) {
            inline else => |v| v.finish(),
        }
        return true;
    }
    // From here on only the target must be known, see forget().
    source = null;
    app.focusMoved(from.widget().topWindow(), to.widget());
    // The first callback may destroy the other list. Then forget() clears the target.
    switch (from) {
        inline else => |v| v.rowsWereMoved(),
    }
    const still = target;
    target = null;
    if (still) |l| switch (l) {
        inline else => |v| v.rowsWereMoved(),
    };
    return true;
}

/// The widget goes away or into another group, or it is hidden or deactivated.
pub fn forget(w: *Widget) void {
    if (taken) |l| if (w.contains(l.widget())) {
        taken = null;
        // The line in there goes away.
        if (app.focus()) |f| if (!w.contains(f)) f.redraw();
    };
    if (target) |to| if (w.contains(to.widget())) {
        switch (to) {
            inline else => |v| v.landing = null,
        }
        target = null;
    };
    if (source) |from| if (w.contains(from.widget())) leave();
}
