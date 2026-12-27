// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a picture that can be larger than the view: the user makes it larger or smaller, scrolls it and moves it with the
//! mouse. At first all of it is seen. For one that is only shown see Picture.zig.
//!
//! It can be turned, and with "marking" the user can mark a part of it, such as for cropping a photo.

const std = @import("std");
const app = @import("app.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const MovingImage = @import("MovingImage.zig");
const ScrollArea = @import("ScrollArea.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const images = @import("image.zig");
const platform = @import("platform.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const PictureView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .color = .gray50 };
/// No larger than this if there is no reason for another size. To change it for one of them set "wanted" of its widget.
pub var default_view: Widget.Size = .{ .w = 400, .h = 300 };

pub const Reason = enum {
    /// Another `zoom`, or `fits`.
    zoomed,
    turned,
    marked,
};

/// What of the marked part moves with the mouse.
const Grip = struct {
    x: Side = .none,
    y: Side = .none,

    const Side = enum { none, start, end };

    fn cursor(g: Grip) platform.Cursor {
        if (g.x == .none) return if (g.y == .none) .move else .ns;
        if (g.y == .none) return .we;
        return if (g.x == g.y) .nwse else .nesw;
    }
};

/// How much a step of the wheel and the keys for it change.
const step_size = 1.25;
/// In units. There have to be some left to count with.
const largest_side = 1 << 28;

group: Group,
/// Has the scrollbars and the position.
area: ScrollArea,
moving: MovingImage = .{},
/// How large a pixel of the picture is. Change it with setZoom() and fit().
zoom: f64 = 1,
/// If all of the picture is seen, also when the size of the view changes. It is not made larger than it is for that.
fits: bool = true,
most_zoom: f64 = 32,
/// From where on the pixels of the picture are shown as blocks. Below that they are smooth.
blocks_from: f64 = 3,
/// The next layout puts this place of the picture there in the view.
wanted: ?struct { x: f64, y: f64, at: [2]i32 } = null,
dragged: ?struct { x: i32, y: i32, area_x: i32, area_y: i32, cursor: ?platform.Cursor } = null,
/// Why it called back.
reason: Reason = .zoomed,
/// How the frames of a moving picture are turned. The pixels of others are turned at once.
frame_turn: images.Turn = .none,
frame: ?images.Image = null,
/// If the user can mark a part with the left mouse button. The middle one moves the picture then. While the mouse is over
/// the picture the view also sets the cursor of its widget.
marking: bool = false,
/// In pixels of the picture, as it is turned now. Never empty. Change it with mark().
marked: ?Rectangle = null,
/// The width of what the user marks, divided by its height. It is only as exact as whole pixels are.
proportion: ?f64 = null,
/// While the mouse button is down. Without a grip it is a new one. Places are counted from the start of the picture.
hold: ?struct { grip: ?Grip, from: [2]i32, size: Widget.Size, old: ?Rectangle, has_moved: bool = false } = null,
sets_cursor: bool = false,
/// The picture with less pixels, for when it is shown smaller.
reduced: ?struct { image: images.Image, level: u5 } = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back when the user has changed something, see "reason". For what is marked that is when the mouse button goes up, or
/// each time with when.changed.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*PictureView {
    const v = try app.gpa.create(PictureView);
    v.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try v.area.init(&v.group);
    try parent.add(w);
    return v;
}

fn from(w: *Widget) *PictureView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.group.deinit();
    v.forgetReduced();
    v.forgetFrame();
    v.moving.deinit();
    app.removeTimeout(.{ .function = scrollOn, .data = v });
    app.gpa.destroy(v);
}

/// A file of any format that image.zig reads, which is copied if need be. If it cannot be read the old picture stays. The new one is seen in
/// the same way as the old one: all of it, or as large and at the same place. It is not turned, and nothing is marked.
pub fn setBytes(v: *PictureView, bytes: []const u8) images.Error!void {
    v.replace(try .init(bytes));
}

/// One that the program has made with app.gpa. It belongs to the view then.
pub fn setImage(v: *PictureView, picture: images.Image) void {
    v.replace(.{ .content = .{ .still = picture } });
}

/// Shows nothing.
pub fn clear(v: *PictureView) void {
    v.replace(.{});
}

fn replace(v: *PictureView, new: MovingImage) void {
    v.moving.deinit();
    v.moving = new;
    v.forgetReduced();
    v.forgetFrame();
    v.frame_turn = .none;
    v.marked = null;
    v.endHold();
    v.wanted = null;
    v.group.widget.removeTimeout();
    v.group.widget.relayout();
}

fn forgetReduced(v: *PictureView) void {
    if (v.reduced) |r| r.image.deinit(app.gpa);
    v.reduced = null;
}

fn forgetFrame(v: *PictureView) void {
    if (v.frame) |i| i.deinit(app.gpa);
    v.frame = null;
}

/// What is shown now, as it is turned. Only valid until the next frame, turn or picture.
pub fn image(v: *const PictureView) ?images.Image {
    const i = v.frame orelse v.moving.image() orelse return null;
    return if (i.width == 0 or i.height == 0) null else i;
}

// Turning

/// What is in the middle of the view stays there, and what is marked is turned, too. Does nothing without a picture.
pub fn turn(v: *PictureView, by: images.Turn) Error!void {
    const w = &v.group.widget;
    const i = v.image() orelse return;
    if (by == .none) return;
    if (w.layout_damage.any()) try w.layout();
    const width: f64 = @floatFromInt(i.width);
    const height: f64 = @floatFromInt(i.height);
    const view = v.area.view;
    const p = v.place();
    const middle = by.point(
        std.math.clamp(@as(f64, @floatFromInt(view.centerX() - p.x)) / v.zoom, 0, width),
        std.math.clamp(@as(f64, @floatFromInt(view.centerY() - p.y)) / v.zoom, 0, height),
        width,
        height,
    );
    if (v.moving.content == .moving) {
        const both = v.frame_turn.then(by);
        const frame: ?images.Image = if (both == .none) null else try v.moving.image().?.turned(app.gpa, both);
        v.forgetFrame();
        v.frame = frame;
        v.frame_turn = both;
    } else {
        // Large ones need much memory, so it is not kept twice.
        const new = try i.turned(app.gpa, by);
        v.moving.content.still.deinit(app.gpa);
        v.moving.content.still = new;
    }
    v.forgetReduced();
    v.endHold();
    if (v.marked) |m| {
        const a = by.point(@floatFromInt(m.x), @floatFromInt(m.y), width, height);
        const b = by.point(@floatFromInt(m.right()), @floatFromInt(m.bottom()), width, height);
        v.marked = .init(@intFromFloat(@min(a[0], b[0])), @intFromFloat(@min(a[1], b[1])), @intFromFloat(@abs(a[0] - b[0])), @intFromFloat(@abs(a[1] - b[1])));
    }
    if (v.fits) v.zoom = v.fitting() else v.wanted = .{ .x = middle[0], .y = middle[1], .at = .{ view.centerX() - view.x, view.centerY() - view.y } };
    w.relayout();
}

/// This may call back, so do nothing after it.
fn turnByKey(v: *PictureView, by: images.Turn) void {
    if (v.image() == null) return;
    v.turn(by) catch |err| return app.fail(err);
    v.tell(.turned);
}

// Marking

/// Marks this part, as far as it is inside of the picture, or nothing. This does not call back, and works without "marking", too.
pub fn mark(v: *PictureView, part: ?Rectangle) void {
    v.endHold();
    v.setMarked(part);
}

fn setMarked(v: *PictureView, part: ?Rectangle) void {
    const i = v.image() orelse return;
    const r = if (part) |r| r.intersect(.sized(@intCast(i.width), @intCast(i.height))) else null;
    const new = if (r != null and r.?.isEmpty()) null else r;
    if (std.meta.eql(new, v.marked)) return;
    v.marked = new;
    v.group.widget.redraw();
}

/// A copy of the part that is marked, or of all if none is. Null without a picture. Free it with the same allocator.
pub fn cropped(v: *const PictureView, gpa: std.mem.Allocator) Error!?images.Image {
    const i = v.image() orelse return null;
    return try i.cropped(gpa, v.marked orelse .sized(@intCast(i.width), @intCast(i.height)));
}

/// Where a part of the picture is in the widget. If its pixels are blocks this has the edges of those.
fn onScreen(v: *const PictureView, r: Rectangle) Rectangle {
    const i = v.image().?;
    const p = v.place();
    const x = edgeAt(r.x, p.w, i.width);
    const y = edgeAt(r.y, p.h, i.height);
    return .init(p.x + x, p.y + y, @max(1, edgeAt(r.right(), p.w, i.width) - x), @max(1, edgeAt(r.bottom(), p.h, i.height) - y));
}

/// The first unit of a pixel.
fn edgeAt(pixel: i32, size: i32, count: u32) i32 {
    return @intCast(-@divFloor(-@as(i64, pixel) * size, count));
}

/// Null outside of it.
fn gripAtMouse(v: *const PictureView) ?Grip {
    const r = v.onScreen(v.marked orelse return null);
    const near = v.group.widget.scaled(5);
    if (!r.inset(-near).contains(app.current.x, app.current.y)) return null;
    return .{ .x = sideAt(app.current.x - r.x, r.w, near), .y = sideAt(app.current.y - r.y, r.h, near) };
}

/// Something is left to move all of it, also if it is small.
fn sideAt(at: i32, size: i32, near: i32) Grip.Side {
    const reach = @min(near, @divTrunc(size, 4));
    return if (at < reach) .start else if (size - reach <= at) .end else .none;
}

fn setMarkCursor(v: *PictureView) void {
    const w = &v.group.widget;
    if (v.marking and v.image() != null and Widget.eventInside(v.area.view)) {
        v.sets_cursor = true;
        w.cursor = if (v.gripAtMouse()) |g| g.cursor() else .cross;
    } else if (v.sets_cursor) {
        v.sets_cursor = false;
        w.cursor = null;
    }
}

fn startHold(v: *PictureView) void {
    const p = v.place();
    v.hold = .{ .grip = v.gripAtMouse(), .from = .{ app.current.x - p.x, app.current.y - p.y }, .size = .{ .w = p.w, .h = p.h }, .old = v.marked };
}

fn endHold(v: *PictureView) void {
    v.hold = null;
    app.removeTimeout(.{ .function = scrollOn, .data = v });
}

/// Puts back what was marked before. False if the mouse does not mark anything. This may call back, so do nothing after it.
fn cancelHold(v: *PictureView) bool {
    const h = v.hold orelse return false;
    v.endHold();
    if (std.meta.eql(v.marked, h.old)) return true;
    v.setMarked(h.old);
    if (v.group.widget.when.changed) v.tell(.marked);
    return true;
}

/// The mouse is elsewhere, or the picture has been scrolled below it. The same.
fn holdOn(v: *PictureView) Error!void {
    const w = &v.group.widget;
    const h = if (v.hold) |*h| h else return;
    if (app.current.is_click and !h.has_moved) return;
    h.has_moved = true;
    if (w.layout_damage.any()) try w.layout();
    const i = v.image() orelse return;
    const p = v.place();
    // Another zoom, so these places mean nothing now.
    if (p.w != h.size.w or p.h != h.size.h) {
        v.endHold();
        return;
    }
    const before = v.marked;
    v.setMarked(v.markedNow(i, p));
    const a = &v.area;
    if (scrollsBy(app.current.x, a.view.x, a.view.w, a.x, a.content.w) != 0 or scrollsBy(app.current.y, a.view.y, a.view.h, a.y, a.content.h) != 0) {
        const callback: app.Callback = .{ .function = scrollOn, .data = v };
        if (!app.hasTimeout(callback)) try app.addTimeout(0.05, callback);
    }
    if (w.when.changed and !std.meta.eql(before, v.marked)) v.tell(.marked);
}

/// If the mouse is past the edge. Faster if it is farther away.
fn scrollsBy(at: i32, start: i32, size: i32, scrolled: i32, content: i32) i32 {
    const past = at - start - std.math.clamp(at - start, 0, @max(0, size - 1));
    if (past < 0) return @max(past, -40, -scrolled);
    return @max(0, @min(past, 40, content - size - scrolled));
}

/// Not with the timeout of the widget, as moving pictures have that.
pub fn scrollOn(data: ?*anyopaque) void {
    const v: *PictureView = @ptrCast(@alignCast(data.?));
    const w = &v.group.widget;
    const x = app.current.x;
    const y = app.current.y;
    defer {
        app.current.x = x;
        app.current.y = y;
    }
    w.placeMouse();
    const a = &v.area;
    a.scrollBy(@floatFromInt(scrollsBy(app.current.x, a.view.x, a.view.w, a.x, a.content.w)), @floatFromInt(scrollsBy(app.current.y, a.view.y, a.view.h, a.y, a.content.h)));
    v.holdOn() catch |err| app.fail(err);
}

fn markedNow(v: *const PictureView, i: images.Image, p: Rectangle) ?Rectangle {
    const h = v.hold.?;
    const to = [2]i32{ app.current.x - p.x, app.current.y - p.y };
    const count = [2]u32{ i.width, i.height };
    const size = [2]i32{ p.w, p.h };
    const grip = h.grip orelse {
        // Every pixel that the mouse has touched.
        var anchor: [2]i32 = undefined;
        var end: [2]i32 = undefined;
        for (&anchor, &end, h.from, to, size, count) |*a, *e, one, other, s, n| {
            const back = other < one;
            a.* = pixelEdge(one, s, n, back);
            e.* = pixelEdge(other, s, n, !back);
        }
        return v.between(i, anchor, end, null, .{ .x = .end, .y = .end });
    };
    const old = h.old.?;
    var by: [2]i32 = undefined;
    for (&by, h.from, to, size, count) |*d, one, other, s, n| d.* = @intFromFloat(@round(@as(f64, @floatFromInt(other - one)) * @as(f64, @floatFromInt(n)) / @as(f64, @floatFromInt(s))));
    return v.changed(i, old, grip, by);
}

/// The old one with something moved by so many pixels.
fn changed(v: *const PictureView, i: images.Image, old: Rectangle, grip: Grip, by: [2]i32) Rectangle {
    if (grip.x == .none and grip.y == .none) return .init(
        std.math.clamp(old.x + by[0], 0, @as(i32, @intCast(i.width)) - old.w),
        std.math.clamp(old.y + by[1], 0, @as(i32, @intCast(i.height)) - old.h),
        old.w,
        old.h,
    );
    const anchor = [2]i32{ if (grip.x == .start) old.right() else old.x, if (grip.y == .start) old.bottom() else old.y };
    const end = [2]i32{ (if (grip.x == .start) old.x else old.right()) + by[0], (if (grip.y == .start) old.y else old.bottom()) + by[1] };
    return v.between(i, anchor, end, old, grip);
}

/// From a corner that stays, in the direction of another one. What the grip does not move is as in the old one, or follows from the
/// proportion.
fn between(v: *const PictureView, i: images.Image, anchor: [2]i32, end: [2]i32, old: ?Rectangle, grip: Grip) Rectangle {
    const all = [2]i32{ @intCast(i.width), @intCast(i.height) };
    var back: [2]bool = undefined;
    var room: [2]i32 = undefined;
    var length: [2]i32 = undefined;
    for (&back, &room, &length, anchor, end, all) |*b, *r, *l, from_edge, to_edge, most| {
        const to = std.math.clamp(to_edge, 0, most);
        b.* = to < from_edge or from_edge == most;
        r.* = if (b.*) from_edge else most - from_edge;
        l.* = @max(1, @as(i32, @intCast(@abs(to - from_edge))));
    }
    if (grip.x == .none) length[0] = old.?.w;
    if (grip.y == .none) length[1] = old.?.h;
    if (v.proportion) |part| if (0 < part and std.math.isFinite(part)) {
        const w: f64 = @floatFromInt(length[0]);
        const h: f64 = @floatFromInt(length[1]);
        const wide = if (grip.y == .none) w else if (grip.x == .none) h * part else @max(w, h * part);
        const fit_in = @min(wide, @as(f64, @floatFromInt(room[0])), @as(f64, @floatFromInt(room[1])) * part);
        for (&length, [_]f64{ fit_in, fit_in / part }, room) |*l, size, most| l.* = @intFromFloat(std.math.clamp(@round(size), 1, @as(f64, @floatFromInt(most))));
    };
    return .init(
        if (back[0]) anchor[0] - length[0] else anchor[0],
        if (back[1]) anchor[1] - length[1] else anchor[1],
        length[0],
        length[1],
    );
}

/// Before the pixel at a unit, or after it.
fn pixelEdge(unit: i32, size: i32, count: u32, after: bool) i32 {
    const at = std.math.clamp(unit, 0, size - 1);
    return @intCast(if (after) -@divFloor(-(@as(i64, at) + 1) * count, size) else @divFloor(@as(i64, at) * count, size));
}

/// With ctrl the arrow keys move what is marked, and with shift, too, its right and lower edge. This may call back, so do nothing
/// after it.
fn markByKey(v: *PictureView) bool {
    const m = app.current.modifiers;
    const i = v.image() orelse return false;
    if (!v.marking or v.hold != null) return false;
    const old = v.marked;
    const by: [2]i32 = switch (app.current.key) {
        .left => .{ -1, 0 },
        .right => .{ 1, 0 },
        .up => .{ 0, -1 },
        .down => .{ 0, 1 },
        .delete, .backspace => {
            if (old == null or m.ctrl or m.shift) return false;
            v.setMarked(null);
            v.tell(.marked);
            return true;
        },
        else => {
            if (!m.ctrl or m.shift or app.current.key.character() != 'a') return false;
            const all: Rectangle = .sized(@intCast(i.width), @intCast(i.height));
            v.setMarked(if (v.proportion == null) all else v.between(i, .{ 0, 0 }, .{ all.w, all.h }, null, .{ .x = .end, .y = .end }));
            if (!std.meta.eql(old, v.marked)) v.tell(.marked);
            return true;
        },
    };
    if (!m.ctrl or old == null) return false;
    const grip: Grip = if (!m.shift) .{} else if (by[0] != 0) .{ .x = .end } else .{ .y = .end };
    // An edge does not go past the other one.
    if (m.shift and (if (by[0] != 0) old.?.w + by[0] else old.?.h + by[1]) < 1) return true;
    v.setMarked(v.changed(i, old.?, grip, by));
    if (!std.meta.eql(old, v.marked)) v.tell(.marked);
    return true;
}

fn tell(v: *PictureView, reason: Reason) void {
    v.reason = reason;
    v.group.widget.doCallback();
}

// Size

/// 1 is as large as it is. What is in the middle of the view stays there.
pub fn setZoom(v: *PictureView, zoom: f64) Error!void {
    const view = v.area.view;
    _ = try v.zoomAt(zoom, .{ view.centerX(), view.centerY() });
}

/// Shows all of it from now on.
pub fn fit(v: *PictureView) void {
    v.fits = true;
    v.zoom = v.fitting();
    v.wanted = null;
    v.group.widget.relayout();
}

/// What is at this place of the widget stays there, as far as the picture reaches. False if nothing changes.
fn zoomAt(v: *PictureView, zoom: f64, at: [2]i32) Error!bool {
    const w = &v.group.widget;
    const i = v.image() orelse return false;
    // It may still be about to change.
    if (w.layout_damage.any()) try w.layout();
    const side: f64 = @floatFromInt(@max(i.width, i.height));
    const most = @max(1 / side, @min(v.most_zoom, largest_side / side));
    const new = std.math.clamp(if (std.math.isNan(zoom)) 1 else zoom, @min(most, 1.0 / 32.0, v.fitting()), most);
    if (new == v.zoom and !v.fits) return false;
    const p = v.place();
    const view = v.area.view;
    v.wanted = .{
        .x = std.math.clamp(@as(f64, @floatFromInt(at[0] - p.x)) / v.zoom, 0, @as(f64, @floatFromInt(i.width))),
        .y = std.math.clamp(@as(f64, @floatFromInt(at[1] - p.y)) / v.zoom, 0, @as(f64, @floatFromInt(i.height))),
        .at = .{ at[0] - view.x, at[1] - view.y },
    };
    v.fits = false;
    v.zoom = new;
    w.relayout();
    // The program may scroll right after it.
    try w.layout();
    return true;
}

fn inside(v: *const PictureView) Rectangle {
    const w = &v.group.widget;
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// The zoom with which all of it is seen.
fn fitting(v: *const PictureView) f64 {
    const i = v.image() orelse return 1;
    const r = v.inside();
    return @min(
        1,
        @as(f64, @floatFromInt(@max(1, r.w))) / @as(f64, @floatFromInt(i.width)),
        @as(f64, @floatFromInt(@max(1, r.h))) / @as(f64, @floatFromInt(i.height)),
    );
}

fn shownSize(v: *const PictureView) Widget.Size {
    const i = v.image() orelse return .{ .w = 0, .h = 0 };
    return .{ .w = v.pixels(@floatFromInt(i.width)), .h = v.pixels(@floatFromInt(i.height)) };
}

fn pixels(v: *const PictureView, side: f64) i32 {
    return @intFromFloat(std.math.clamp(@round(side * v.zoom), 1, largest_side));
}

/// Where the whole picture is. In the middle if there is more room than it needs.
fn place(v: *const PictureView) Rectangle {
    const size = v.shownSize();
    const a = &v.area;
    return .init(
        a.view.x + @divFloor(@max(0, a.view.w - size.w), 2) - a.x,
        a.view.y + @divFloor(@max(0, a.view.h - size.h), 2) - a.y,
        size.w,
        size.h,
    );
}

fn measure(w: *const Widget) Error!Widget.Size {
    const i = from(@constCast(w)).image();
    const free = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{
        .w = 1000 - free.w + if (i) |p| @min(default_view.w, @as(i32, @intCast(p.width))) else default_view.w,
        .h = 1000 - free.h + if (i) |p| @min(default_view.h, @as(i32, @intCast(p.height))) else default_view.h,
    };
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    if (v.fits) v.zoom = v.fitting();
    a.setLine(@intFromFloat(@max(8, 2 * w.style.get(.text_size))));
    a.arrange(v.inside(), v.shownSize());
    if (v.wanted) |t| {
        v.wanted = null;
        a.x = 0;
        a.y = 0;
        const p = v.place();
        a.x = @intFromFloat(@max(0, @round(t.x * v.zoom) + @as(f64, @floatFromInt(p.x - a.view.x - t.at[0]))));
        a.y = @intFromFloat(@max(0, @round(t.y * v.zoom) + @as(f64, @floatFromInt(p.y - a.view.y - t.at[1]))));
        a.arrange(v.inside(), v.shownSize());
    }
    w.redraw();
    try v.group.layoutChildren();
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        {
            try c.pushClip(v.area.view);
            defer c.popClip();
            try v.drawPicture(c);
            if (v.marked) |m| v.drawMark(c, m);
        }
        try v.waitForNext();
    }
    try v.area.draw(c, own);
}

fn drawPicture(v: *PictureView, c: *Canvas) Error!void {
    const i = v.image() orelse return;
    const p = v.place();
    // On the screen, which may have more pixels than there are units.
    const d = c.transform(p);
    if (d.isEmpty()) return;
    const across = @as(f64, @floatFromInt(d.w)) / @as(f64, @floatFromInt(i.width));
    const down = @as(f64, @floatFromInt(d.h)) / @as(f64, @floatFromInt(i.height));
    if (v.blocks_from <= v.zoom and 1 < @min(across, down)) return v.drawBlocks(c, i, p, d);
    const level = images.levelFor(@max(across, down));
    const shown = if (level == 0) i else try v.reducedTo(i, level);
    c.drawImageIn(shown.rgba, shown.width, p);
}

/// All else is darker.
fn drawMark(v: *const PictureView, c: *Canvas, m: Rectangle) void {
    const w = &v.group.widget;
    const view = v.area.view;
    const p = v.place().intersect(view);
    const r = v.onScreen(m);
    const top = std.math.clamp(r.y, p.y, p.bottom());
    const bottom = std.math.clamp(r.bottom(), p.y, p.bottom());
    const left = std.math.clamp(r.x, p.x, p.right());
    const right = std.math.clamp(r.right(), p.x, p.right());
    for ([_]Rectangle{
        .init(p.x, p.y, p.w, top - p.y),
        .init(p.x, top, left - p.x, bottom - top),
        .init(right, top, p.right() - right, bottom - top),
        .init(p.x, bottom, p.w, p.bottom() - bottom),
    }) |part| c.drawImageIn(&.{ 0, 0, 0, 130 }, 1, part);
    // Can be seen on any picture.
    drawFrame(c, r.inset(-1), view, .black);
    drawFrame(c, r, view, .white);
    if (!v.marking or !w.reallyActive()) return;
    const side = w.scaled(3) * 2 + 1;
    const half = @divTrunc(side, 2);
    for (0..9) |n| {
        const column: i32 = @intCast(n % 3);
        const row: i32 = @intCast(n / 3);
        if (n == 4 or (column == 1 and r.w < 4 * side) or (row == 1 and r.h < 4 * side)) continue;
        const square: Rectangle = .init(r.x + @divTrunc(column * (r.w - 1), 2) - half, r.y + @divTrunc(row * (r.h - 1), 2) - half, side, side);
        const seen = square.intersect(view);
        c.color = .black;
        c.fillRect(seen);
        c.color = .white;
        c.fillRect(square.inset(1).intersect(view));
    }
}

/// It may be far outside of the view.
fn drawFrame(c: *Canvas, r: Rectangle, view: Rectangle, color: Color) void {
    c.color = color;
    for ([_]Rectangle{
        .init(r.x, r.y, r.w, 1),
        .init(r.x, r.bottom() - 1, r.w, 1),
        .init(r.x, r.y, 1, r.h),
        .init(r.right() - 1, r.y, 1, r.h),
    }) |line| c.fillRect(line.intersect(view));
}

fn drawBlocks(v: *const PictureView, c: *Canvas, i: images.Image, p: Rectangle, d: Rectangle) Error!void {
    // Only what is seen, as all of it may be huge.
    const seen = p.intersect(v.area.view);
    const r = c.transform(seen);
    if (seen.isEmpty() or r.isEmpty()) return;
    const w: usize = @intCast(r.w);
    const h: usize = @intCast(r.h);
    const out = try app.gpa.alloc([4]u8, w * h);
    defer app.gpa.free(out);
    const source = std.mem.bytesAsSlice([4]u8, i.rgba);
    for (0..h) |y| {
        const row = pixelAt(r.y - d.y, y, d.h, i.height) * i.width;
        for (out[y * w ..][0..w], 0..) |*to, x| to.* = source[row + pixelAt(r.x - d.x, x, d.w, i.width)];
    }
    c.drawImageIn(std.mem.sliceAsBytes(out), @intCast(w), seen);
}

fn pixelAt(start: i32, n: usize, size: i32, count: u32) usize {
    const at = @as(i64, start) + @as(i64, @intCast(n));
    return @intCast(std.math.clamp(@divFloor(at * count, size), 0, count - 1));
}

/// Keeps it, so that scrolling is fast.
fn reducedTo(v: *PictureView, i: images.Image, level: u5) Error!images.Image {
    if (v.reduced) |r| if (r.level == level) return r.image;
    const new = try i.reduced(app.gpa, level);
    v.forgetReduced();
    v.reduced = .{ .image = new, .level = level };
    return new;
}

/// Only drawing starts this, so nothing happens while it cannot be seen.
fn waitForNext(v: *PictureView) Error!void {
    v.group.widget.removeTimeout();
    if (v.moving.untilNext()) |left| try v.group.widget.addTimeout(@as(f64, @floatFromInt(left)) / std.time.ns_per_s);
}

fn advance(v: *PictureView) Error!void {
    if (!v.moving.isDue()) return v.waitForNext();
    if (!try v.moving.goOn()) return;
    if (v.frame_turn != .none) {
        const new = try v.moving.image().?.turned(app.gpa, v.frame_turn);
        v.forgetFrame();
        v.frame = new;
    }
    v.forgetReduced();
    v.group.widget.redraw();
}

// Events

fn handle(w: *Widget, e: Event) bool {
    const v = from(w);
    const a = &v.area;
    switch (e) {
        .focus, .unfocus, .focus_change => return true,
        .enter, .move => {
            v.setMarkCursor();
            return a.send(e) or Widget.handleDefault(w, e);
        },
        .mouse_wheel => {
            if (!app.current.modifiers.ctrl or !Widget.eventInside(a.view)) return a.send(e) or a.turn(app.current.dx, app.current.dy);
            v.change(v.stepped(-app.current.dy), .{ app.current.x, app.current.y });
            return true;
        },
        .push => {
            if (w.isPushed()) return true;
            if (a.send(e)) return true;
            if (!Widget.eventInside(a.view) or app.current.button == .right) return false;
            if (app.current.button == .left and v.marking) {
                if (v.image() != null) v.startHold();
                return true;
            }
            if (app.current.button == .left and app.current.clicks % 2 == 1) {
                if (v.fits) v.change(1, .{ app.current.x, app.current.y }) else v.changeToFit();
                return true;
            }
            if (a.content.w <= a.view.w and a.content.h <= a.view.h) return true;
            v.dragged = .{ .x = app.current.x, .y = app.current.y, .area_x = a.x, .area_y = a.y, .cursor = w.cursor };
            w.setCursor(.move);
            return true;
        },
        .drag => {
            if (v.hold != null) {
                v.holdOn() catch |err| app.fail(err);
                return true;
            }
            const d = v.dragged orelse return true;
            a.scrollBy(@floatFromInt(d.area_x + d.x - app.current.x - a.x), @floatFromInt(d.area_y + d.y - app.current.y - a.y));
            return true;
        },
        .release => {
            if (app.current.buttons != 0) return true;
            v.endDrag();
            const h = v.hold orelse return true;
            v.endHold();
            // A click beside it.
            if (h.grip == null and !h.has_moved) v.setMarked(null);
            const is_new = !std.meta.eql(h.old, v.marked);
            // With when.changed the program knows it, except for the click.
            if (is_new and (!w.when.changed or !h.has_moved)) v.tell(.marked);
            return true;
        },
        .cancel => return v.cancelHold(),
        .hide, .deactivate => {
            v.endDrag();
            const used = Group.handleWidget(w, e);
            _ = v.cancelHold();
            return used;
        },
        .show, .activate => return Group.handleWidget(w, e),
        .timeout => {
            v.advance() catch |err| app.fail(err);
            return true;
        },
        .key => return v.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

fn endDrag(v: *PictureView) void {
    const d = v.dragged orelse return;
    v.dragged = null;
    v.group.widget.setCursor(d.cursor);
}

/// So many steps larger. It does not go past the size that the picture has.
fn stepped(v: *const PictureView, steps: f64) f64 {
    const new = v.zoom * std.math.pow(f64, step_size, std.math.clamp(steps, -20, 20));
    return if ((v.zoom < 1 and 1 < new) or (new < 1 and 1 < v.zoom)) 1 else new;
}

/// This may call back, so do nothing after it.
fn change(v: *PictureView, zoom: f64, at: [2]i32) void {
    const is_new = v.zoomAt(zoom, at) catch |err| return app.fail(err);
    if (is_new) v.tell(.zoomed);
}

/// The same.
fn changeToFit(v: *PictureView) void {
    if (v.fits or v.image() == null) return;
    v.fit();
    v.tell(.zoomed);
}

fn handleKey(v: *PictureView) bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    if (v.markByKey()) return true;
    const a = &v.area;
    const middle = [2]i32{ a.view.centerX(), a.view.centerY() };
    switch (app.current.key) {
        .char('+'), .char('='), .keypad_add => v.change(v.stepped(1), middle),
        .char('-'), .keypad_subtract => v.change(v.stepped(-1), middle),
        .char('1'), .keypad_1 => v.change(1, middle),
        .char('0'), .keypad_0 => v.changeToFit(),
        .char('r') => {
            if (m.ctrl) return false;
            v.turnByKey(if (m.shift) .left else .right);
        },
        else => {
            if (m.ctrl or m.shift) return false;
            const line = a.vertical_bar.slider.number.line();
            const old = .{ a.x, a.y };
            switch (app.current.key) {
                .left => a.scrollBy(-line, 0),
                .right => a.scrollBy(line, 0),
                .up => a.scrollBy(0, -line),
                .down => a.scrollBy(0, line),
                .page_up => a.scrollBy(0, -a.vertical_bar.page()),
                .page_down => a.scrollBy(0, a.vertical_bar.page()),
                .home => a.scrollTo(a.x, 0),
                .end => a.scrollTo(a.x, @max(0, a.content.h - a.view.h)),
                else => return false,
            }
            // Otherwise they move the focus.
            return a.x != old[0] or a.y != old[1];
        },
    }
    return true;
}
