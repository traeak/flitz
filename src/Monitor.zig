// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The screens that a desktop consists of. All places are in units, and those of windows are relative to the same point.
//! They may change at any time, so do not keep them for long.

const std = @import("std");
const app = @import("app.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Window = @import("Window.zig");
const Monitor = @This();

/// All of it.
rect: Rectangle,
/// Without the panels of the desktop, if that is known.
work: Rectangle,
/// Pixels per unit.
scale: f32 = 1,

/// There are never more in the list.
pub const most = 16;
pub const Buffer = [most]Monitor;

/// At least one, and the main one is the first.
pub fn list(buffer: *Buffer) []Monitor {
    const vt = app.backend.vtable;
    if (vt.monitors) |get| {
        const found = buffer[0..get(app.backend.context, buffer)];
        for (found) |*m| {
            // What is known may be about all monitors together.
            m.work = m.work.intersect(m.rect);
            if (m.work.isEmpty()) m.work = m.rect;
        }
        if (0 < found.len) return found;
    }
    const r = vt.screen(app.backend.context, 0, 0);
    buffer[0] = .{ .rect = r, .work = r, .scale = app.scaleOf(null) };
    return buffer[0..1];
}

pub fn main() Monitor {
    var buffer: Buffer = undefined;
    return list(&buffer)[0];
}

/// The one that has this point, or else the nearest one.
pub fn at(x: i32, y: i32) Monitor {
    var buffer: Buffer = undefined;
    const found = list(&buffer);
    var best: usize = 0;
    var least: i64 = std.math.maxInt(i64);
    for (found, 0..) |m, i| {
        const d = distance(m.rect, x, y);
        if (least <= d) continue;
        least = d;
        best = i;
    }
    return found[best];
}

/// The one that has the middle of the window.
pub fn of(window: *Window) Monitor {
    const r = window.widget().rect;
    return at(r.x + @divTrunc(r.w, 2), r.y + @divTrunc(r.h, 2));
}

/// Around all of them. Parts of this may be on none.
pub fn all() Rectangle {
    var buffer: Buffer = undefined;
    var r: Rectangle = .{};
    for (list(&buffer)) |m| r = r.merge(m.rect);
    return r;
}

/// The square of it, and 0 inside.
pub fn distance(r: Rectangle, x: i32, y: i32) i64 {
    const dx: i64 = @max(@as(i64, r.x) - x, @as(i64, x) - (r.right() - 1), 0);
    const dy: i64 = @max(@as(i64, r.y) - y, @as(i64, y) - (r.bottom() - 1), 0);
    return dx * dx + dy * dy;
}
