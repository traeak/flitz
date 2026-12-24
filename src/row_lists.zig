// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Rows that the user drags from one Browser or Table to another one in the same window. The list that they come from gets
//! all events of the mouse, and asks here what is below it.

const app = @import("app.zig");
const Browser = @import("Browser.zig");
const Table = @import("Table.zig");
const Widget = @import("Widget.zig");

const Error = app.Error;

/// Something with rows.
pub const RowList = union(enum) {
    browser: *Browser,
    table: *Table,

    pub fn widget(l: RowList) *Widget {
        return switch (l) {
            inline else => |v| &v.group.widget,
        };
    }

    fn of(w: *Widget) ?RowList {
        if (Browser.fromWidget(w)) |b| return .{ .browser = b };
        if (Table.fromWidget(w)) |t| return .{ .table = t };
        return null;
    }

    fn receives(l: RowList) bool {
        return switch (l) {
            inline else => |v| v.receiving != null,
        };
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

/// True if there is another list below the mouse that has "receiving". It then shows where the rows would go.
pub fn offer(from: RowList) Error!bool {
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
    const window = from.topWindow() orelse return null;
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

/// If the rows can go to another list in the window.
pub fn hasOther(from: *Widget) bool {
    const window = from.topWindow() orelse return false;
    return receiverIn(window.widget(), from);
}

fn receiverIn(w: *Widget, from: *Widget) bool {
    if (w == from or !w.takesEvents()) return false;
    if (RowList.of(w)) |l| if (l.receives()) return true;
    if (w.asGroup()) |g| for (g.children.items) |child| if (receiverIn(child, from)) return true;
    return false;
}

/// If the mouse is where the rows are dragged to other programs. That is anywhere outside of their list, but
/// if there is another one in the window it is outside of that.
pub fn isOutside(from: *Widget) bool {
    if (Widget.eventInside(.sized(from.rect.w, from.rect.h))) return false;
    if (!hasOther(from)) return true;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    const w = from.topWindow().?.widget();
    w.placeMouse();
    return !Widget.eventInside(.sized(w.rect.w, w.rect.h));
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
    _ = to.widget().takeFocus();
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

/// The widget goes away, or into another group.
pub fn forget(w: *Widget) void {
    if (target) |to| if (w.contains(to.widget())) {
        switch (to) {
            inline else => |v| v.landing = null,
        }
        target = null;
    };
    if (source) |from| if (w.contains(from.widget())) leave();
}
