// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What views have in common where the user selects whole lines. LogView and ChatView have a `cursor`, which is null until
//! there is one, and a `mark` at the other end of what is selected.

const event = @import("event.zig");

/// The first one, and the one after the last.
pub fn selected(v: anytype) [2]usize {
    const at = v.cursor orelse return .{ 0, 0 };
    return .{ @min(at, v.mark), @max(at, v.mark) + 1 };
}

/// True if something changed.
pub fn moveTo(v: anytype, to: usize, extends: bool) bool {
    return setEnds(v, to, if (extends and v.cursor != null) v.mark else to);
}

/// All of this many. True if something changed.
pub fn selectAll(v: anytype, count: usize) bool {
    return count != 0 and setEnds(v, 0, count - 1);
}

fn setEnds(v: anytype, cursor: usize, mark: usize) bool {
    if (v.cursor == cursor and v.mark == mark) return false;
    v.cursor = cursor;
    v.mark = mark;
    v.group.widget.redraw();
    return true;
}

/// Where the key goes in lines that all have the same height. Without a cursor it begins at what can be seen, which is from
/// seen[0] up to but without seen[1]. Null for other keys. It may be past the last one.
pub fn lineFor(key: event.Key, cursor: ?usize, seen: [2]usize, page: usize, last: usize) ?usize {
    return switch (key) {
        .up => if (cursor) |at| at -| 1 else seen[1] -| 1,
        .down => if (cursor) |at| at + 1 else seen[0],
        .page_up => (cursor orelse seen[1]) -| page,
        .page_down => (cursor orelse seen[0]) + page,
        .home => 0,
        .end => last,
        else => null,
    };
}
