// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Puts its children beside each other, and goes on below them when there is no more room, as words do in a text. For
//! buttons, checks, small pictures and the like, of which there may be many.
//!
//! Its height follows from its width, which others decide: a layout, a window that the user makes narrower, or a ScrollGroup
//! that has `area.horizontal` set to .never.

const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Share = @import("Layout.zig").Share;
const Widget = @import("Widget.zig");
const wholeSize = @import("PackedGroup.zig").wholeSize;
const place = @import("PackedGroup.zig").place;
const Insets = @import("geometry.zig").Insets;
const Rectangle = @import("geometry.zig").Rectangle;
const FlowGroup = @This();

const Error = Widget.Error;
const Size = Widget.Size;

group: Group,
// Call relayout() after changing one of these.
/// Between the children, and around them, for labels of the normal size. See Widget.scaled.
spacing: i32 = 5,
/// Between the lines, if that is not the same.
line_spacing: ?i32 = null,
border: Insets = .{},
/// What happens to the room that is left in a line.
alignment: Alignment = .start,
/// All are as wide as the widest one, so that they are below each other, too.
equal: bool = false,
/// There is always room for so many beside each other. This is the width that it asks for, and more is up to the others in
/// the window. A window with a layout does not get narrower than that.
least_per_line: usize = 1,

/// What it was last found to need.
needed: i32 = 0,
/// This layout is the one that it has asked for.
is_answer: bool = false,
/// How wide it was the last two times that it has asked, one directly after the other.
asked_at: [2]?i32 = .{ null, null },

/// From right to left the start is at the right.
pub const Alignment = enum {
    start,
    center,
    end,
    /// The children get it. Not those in the last line, which are as wide as they want to be, or with `equal` as those above them.
    fill,
};

const vtable: Widget.VTable = .{
    .draw = Group.drawWidget,
    .handle = handle,
    .layout = layout,
    .measure = measure,
    .destroy = destroy,
};

pub fn create(parent: *Group, rect: Rectangle) Error!*FlowGroup {
    const f = try app.gpa.create(FlowGroup);
    f.* = .{ .group = .init(&vtable, rect, "") };
    f.group.resizable = .none;
    f.group.mirrors = true;
    errdefer f.group.widget.destroy();
    try parent.add(&f.group.widget);
    return f;
}

fn from(w: *Widget) *FlowGroup {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const f = from(w);
    f.group.deinit();
    app.gpa.destroy(f);
}

/// Without the box and the border.
fn insideOf(f: *const FlowGroup, size: Rectangle) Rectangle {
    const w = &f.group.widget;
    const b = f.border;
    const border: Insets = .{ .left = w.scaled(b.left), .top = w.scaled(b.top), .right = w.scaled(b.right), .bottom = w.scaled(b.bottom) };
    return border.apply(w.style.get(.box).inset(.{}, size));
}

/// Children that can be seen, with their labels.
const Sizes = struct {
    children: []const *Widget,
    /// For all of them, if they are equal.
    common: ?i32,
    next: usize = 0,

    fn init(f: *const FlowGroup) Error!Sizes {
        var s: Sizes = .{ .children = f.group.children.items, .common = null };
        if (!f.equal) return s;
        var widest: i32 = 0;
        while (try s.take()) |one| widest = @max(widest, one.size.w);
        return .{ .children = s.children, .common = widest };
    }

    fn take(s: *Sizes) Error!?struct { child: *Widget, size: Size } {
        while (s.next < s.children.len) {
            const child = s.children[s.next];
            s.next += 1;
            if (!child.visible()) continue;
            const size = try wholeSize(child);
            return .{ .child = child, .size = .{ .w = s.common orelse size.w, .h = size.h } };
        }
        return null;
    }
};

const Line = struct { count: i32 = 0, w: i32 = 0, h: i32 = 0 };

/// What goes beside each other from here on. Leaves `s` at the beginning of the next line. One that is wider than all the room
/// has a line for itself.
fn takeLine(s: *Sizes, width: i32, spacing: i32) Error!Line {
    var line: Line = .{};
    while (true) {
        const start = s.next;
        const one = try s.take() orelse break;
        const wide = line.w + one.size.w + if (0 < line.count) spacing else 0;
        if (0 < line.count and width < wide) {
            s.next = start;
            break;
        }
        line = .{ .count = line.count + 1, .w = wide, .h = @max(line.h, one.size.h) };
    }
    return line;
}

/// How high the lines are together in so much room. Places the children if there is an area for them.
fn flow(f: *const FlowGroup, width: i32, area: ?Rectangle) Error!i32 {
    const w = &f.group.widget;
    const spacing = w.scaled(f.spacing);
    const line_spacing = w.scaled(f.line_spacing orelse f.spacing);
    var s: Sizes = try .init(f);
    var y: i32 = 0;
    // The first line is the longest one if they are equal.
    var columns: Line = .{};
    while (true) {
        var again = s;
        const line = try takeLine(&s, width, spacing);
        if (line.count == 0) break;
        if (columns.count == 0) columns = line;
        if (0 < y) y += line_spacing;
        if (area) |r| {
            var ahead = s;
            const is_last = try ahead.take() == null;
            const as = if (f.equal) columns else line;
            const extra = @max(0, width - as.w);
            const grows = f.alignment == .fill and (f.equal or !is_last);
            var share: Share = .init(if (grows) extra else 0, as.count);
            var x: i32 = switch (f.alignment) {
                .start, .fill => 0,
                .center => @divTrunc(extra, 2),
                .end => extra,
            };
            for (0..@intCast(line.count)) |_| {
                const one = (try again.take()).?;
                const wide = @min(@max(0, width), one.size.w + share.next());
                try place(one.child, Widget.placedIn(.init(r.x + x, r.y + y, wide, line.h), r));
                x += wide + spacing;
            }
        }
        y += line.h;
    }
    return y;
}

/// Enough for any `least_per_line` of them that follow each other.
fn leastWidth(f: *const FlowGroup) Error!i32 {
    const spacing = f.group.widget.scaled(f.spacing);
    var first: Sizes = try .init(f);
    var widest: i32 = 0;
    while (true) {
        var s = first;
        var wide: i32 = 0;
        for (0..@max(1, f.least_per_line)) |i| {
            const one = try s.take() orelse break;
            wide += one.size.w + if (0 < i) spacing else 0;
        }
        widest = @max(widest, wide);
        if (try first.take() == null) return widest;
    }
}

/// How high it has to be follows from how wide it is now.
fn measure(w: *const Widget) Error!Size {
    const f = from(@constCast(w));
    const inside = f.insideOf(.sized(1000, 1000));
    const around: Size = .{ .w = 1000 - inside.w, .h = 1000 - inside.h };
    const least = try f.leastWidth() + around.w;
    const width = if (0 < w.rect.w) w.rect.w else w.wanted.w orelse least;
    return .{ .w = least, .h = try f.flow(width - around.w, null) + around.h };
}

fn layout(w: *Widget) Error!void {
    const f = from(w);
    try Widget.layoutDefault(w);
    const area = f.insideOf(.sized(w.rect.w, w.rect.h));
    const needed = try f.flow(area.w, area);
    try f.group.layoutChildren();

    if (!f.is_answer) f.asked_at = .{ null, null };
    f.is_answer = false;
    if (needed == f.needed) return;
    // With a scrollbar beside it, it may need less room than without, and then the bar goes away again. That has to end.
    if (f.asked_at[0] == w.rect.w) return;
    f.needed = needed;
    f.asked_at = .{ f.asked_at[1], w.rect.w };
    // It wants another height now, which cannot be told in the middle of a layout.
    try w.addTimeout(0);
}

fn handle(w: *Widget, e: Event) bool {
    if (e == .timeout) {
        from(w).is_answer = true;
        w.relayout();
        return true;
    }
    return Group.handleWidget(w, e);
}
