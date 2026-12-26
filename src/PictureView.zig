// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a picture that can be larger than the view: the user makes it larger or smaller, scrolls it and moves it with the
//! mouse. At first all of it is seen. For one that is only shown see Picture.zig.

const std = @import("std");
const app = @import("app.zig");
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
/// The picture with less pixels, for when it is shown smaller.
reduced: ?struct { image: images.Image, level: u5 } = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back when the user has changed `zoom` or `fits`.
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
    v.moving.deinit();
    app.gpa.destroy(v);
}

/// A PNG, GIF or JPEG file, which is copied if need be. If it cannot be read the old picture stays. The new one is seen in
/// the same way as the old one: all of it, or as large and at the same place.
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
    v.wanted = null;
    v.group.widget.removeTimeout();
    v.group.widget.relayout();
}

fn forgetReduced(v: *PictureView) void {
    if (v.reduced) |r| r.image.deinit(app.gpa);
    v.reduced = null;
}

/// What is shown now. Only valid until the next frame or picture.
pub fn image(v: *const PictureView) ?images.Image {
    const i = v.moving.image() orelse return null;
    return if (i.width == 0 or i.height == 0) null else i;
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
    // Mixing four pixels is enough for half the size, below that some would be left out.
    var level: u5 = 0;
    while (level < 24 and @max(across, down) * @as(f64, @floatFromInt(@as(u32, 2) << level)) <= 1) level += 1;
    const shown = if (level == 0) i else try v.reducedTo(i, level);
    c.drawImageIn(shown.rgba, shown.width, p);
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
    const w = @max(1, i.width >> level);
    const h = @max(1, i.height >> level);
    const out = try app.gpa.alloc(u8, 4 * @as(usize, w) * h);
    for (0..h) |y| {
        const y0 = y * i.height / h;
        const y1 = (y + 1) * i.height / h;
        for (0..w) |x| {
            const x0 = x * i.width / w;
            const x1 = (x + 1) * i.width / w;
            var alpha: u64 = 0;
            var color: [3]u64 = @splat(0);
            for (y0..y1) |j| {
                const row = i.rgba[4 * (j * i.width + x0) ..][0 .. 4 * (x1 - x0)];
                for (0..x1 - x0) |k| {
                    const s = row[4 * k ..][0..4];
                    // The color of what is transparent does not count.
                    for (&color, s[0..3]) |*sum, part| sum.* += @as(u64, part) * s[3];
                    alpha += s[3];
                }
            }
            const to = out[4 * (y * w + x) ..][0..4];
            for (to[0..3], color) |*part, sum| part.* = if (alpha == 0) 0 else @intCast((sum + alpha / 2) / alpha);
            to[3] = @intCast(alpha / ((x1 - x0) * (y1 - y0)));
        }
    }
    v.forgetReduced();
    v.reduced = .{ .image = .{ .width = w, .height = h, .rgba = out }, .level = level };
    return v.reduced.?.image;
}

/// Only drawing starts this, so nothing happens while it cannot be seen.
fn waitForNext(v: *PictureView) Error!void {
    v.group.widget.removeTimeout();
    if (v.moving.untilNext()) |left| try v.group.widget.addTimeout(@as(f64, @floatFromInt(left)) / std.time.ns_per_s);
}

fn advance(v: *PictureView) Error!void {
    if (!v.moving.isDue()) return v.waitForNext();
    if (!try v.moving.goOn()) return;
    v.forgetReduced();
    v.group.widget.redraw();
}

// Events

fn handle(w: *Widget, e: Event) bool {
    const v = from(w);
    const a = &v.area;
    switch (e) {
        .focus, .unfocus, .focus_change => return true,
        .enter, .move => return a.send(e) or Widget.handleDefault(w, e),
        .mouse_wheel => {
            if (!app.current.modifiers.ctrl or !Widget.eventInside(a.view)) return a.send(e) or a.turn(app.current.dx, app.current.dy);
            v.change(v.stepped(-app.current.dy), .{ app.current.x, app.current.y });
            return true;
        },
        .push => {
            if (w.isPushed()) return true;
            if (a.send(e)) return true;
            if (!Widget.eventInside(a.view) or app.current.button == .right) return false;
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
            const d = v.dragged orelse return true;
            a.scrollBy(@floatFromInt(d.area_x + d.x - app.current.x - a.x), @floatFromInt(d.area_y + d.y - app.current.y - a.y));
            return true;
        },
        .release => {
            if (app.current.buttons == 0) v.endDrag();
            return true;
        },
        .hide, .deactivate => {
            v.endDrag();
            return Group.handleWidget(w, e);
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
    const changed = v.zoomAt(zoom, at) catch |err| return app.fail(err);
    if (changed) v.group.widget.doCallback();
}

/// The same.
fn changeToFit(v: *PictureView) void {
    if (v.fits or v.image() == null) return;
    v.fit();
    v.group.widget.doCallback();
}

fn handleKey(v: *PictureView) bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta) return false;
    const a = &v.area;
    const middle = [2]i32{ a.view.centerX(), a.view.centerY() };
    switch (app.current.key) {
        .char('+'), .char('='), .keypad_add => v.change(v.stepped(1), middle),
        .char('-'), .keypad_subtract => v.change(v.stepped(-1), middle),
        .char('1'), .keypad_1 => v.change(1, middle),
        .char('0'), .keypad_0 => v.changeToFit(),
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
