// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A frame that stays where it is, with a picture behind it that the user moves, makes larger and puts straight until the right part
//! is in the frame. This is for pictures of persons, covers and others that must have a certain shape. The frame is always full.
//!
//! To mark a part of any shape in a picture that stays where it is see PictureView.zig.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const images = @import("image.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const CropView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .color = .gray50 };

/// What of the picture is in the frame. It does not depend on the sizes of the view and the picture, so a program can keep it
/// together with the whole picture.
pub const Place = struct {
    /// What is in the middle of the frame, as a part of the width and height of the picture. It is nearer to the middle of the
    /// picture if the frame would not be full otherwise.
    x: f64 = 0.5,
    y: f64 = 0.5,
    /// At 1 as much of the picture is in the frame as possible.
    zoom: f64 = 1,
    /// How far the picture is turned clockwise, in degrees. For quarters use turn().
    tilt: f64 = 0,
};

/// How much a step of the wheel and the keys for it change.
const step_size = 1.1;
const most_tilt = 45;

widget: Widget,
picture: ?images.Image = null,
/// Change it with setPlace(), setZoom() and setTilt().
place: Place = .{},
/// How the picture was turned since it is there. Change it with turn().
turned: images.Turn = .none,
/// The width of the frame, divided by its height. Change it with setProportion().
proportion: f64 = 1,
/// Shows a frame that is round. What cropped() returns has corners all the same.
is_round: bool = false,
/// Lines at the thirds, if the frame is not round.
has_lines: bool = true,
/// If the user can turn the picture by dragging beside the frame, and with keys.
can_tilt: bool = true,
most_zoom: f64 = 10,
held: ?struct { from: [2]i32, middle: [2]f64, tilt: f64, tilts: bool, old: Place } = null,
sets_cursor: bool = false,
/// The picture with less pixels, for when it is shown smaller.
reduced: images.Reduced = .{},

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

/// Calls back when the user has changed the place, or turned the picture.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*CropView {
    const v = try app.gpa.create(CropView);
    v.* = .{ .widget = .{
        .vtable = &vtable,
        .rect = rect,
        .label = label,
        .style = &default_style,
        .when = .{ .changed = true },
        .flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true },
    } };
    errdefer v.widget.destroy();
    try parent.add(&v.widget);
    return v;
}

fn from(w: *Widget) *CropView {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.reduced.forget(app.gpa);
    if (v.picture) |i| i.deinit(app.gpa);
    w.deinit();
    app.gpa.destroy(v);
}

/// A file of any format that image.zig reads. Of one that moves this is the first frame. If it cannot be read the old picture stays.
pub fn setBytes(v: *CropView, bytes: []const u8) images.Error!void {
    v.replace(try images.decode(app.gpa, bytes));
}

/// One that the program has made with app.gpa. It belongs to the view then. As much of it as possible is in the frame.
pub fn setImage(v: *CropView, picture: images.Image) void {
    v.replace(picture);
}

/// Shows nothing.
pub fn clear(v: *CropView) void {
    v.replace(null);
}

fn replace(v: *CropView, new: ?images.Image) void {
    v.reduced.forget(app.gpa);
    if (v.picture) |i| i.deinit(app.gpa);
    v.picture = new;
    v.place = .{};
    v.turned = .none;
    v.held = null;
    v.widget.redraw();
}

/// All of the picture, as it is turned by quarters. Only valid until the next turn or picture.
pub fn image(v: *const CropView) ?images.Image {
    const i = v.picture orelse return null;
    return if (i.width == 0 or i.height == 0) null else i;
}

/// Must be more than 0. The place stays the same.
pub fn setProportion(v: *CropView, proportion: f64) void {
    if (!(0 < proportion) or !std.math.isFinite(proportion) or proportion == v.proportion) return;
    v.proportion = proportion;
    v.holdAgain();
    v.widget.relayout();
    v.widget.redraw();
}

// The place. None of these call back.

pub fn setPlace(v: *CropView, place: Place) void {
    v.place = .{
        .x = std.math.clamp(place.x, 0, 1),
        .y = std.math.clamp(place.y, 0, 1),
        .zoom = std.math.clamp(place.zoom, 1, @max(1, v.most_zoom)),
        .tilt = std.math.clamp(place.tilt, -most_tilt, most_tilt),
    };
    v.holdAgain();
    v.widget.redraw();
}

/// From 1 to "most_zoom".
pub fn setZoom(v: *CropView, zoom: f64) void {
    var new = v.place;
    new.zoom = zoom;
    v.setPlace(new);
}

/// Up to 45 degrees to each side.
pub fn setTilt(v: *CropView, degrees: f64) void {
    var new = v.place;
    new.tilt = degrees;
    v.setPlace(new);
}

/// Turns the picture by quarters, with or without a mirror. The same thing stays in the middle of the frame.
pub fn turn(v: *CropView, by: images.Turn) Error!void {
    const i = v.image() orelse return;
    if (by == .none) return;
    const m = v.middle();
    const size = sizeOf(i);
    const at = by.point(m[0] / size[0], m[1] / size[1], 1, 1);
    const new = try i.turned(app.gpa, by);
    i.deinit(app.gpa);
    v.picture = new;
    v.reduced.forget(app.gpa);
    v.turned = v.turned.then(by);
    v.held = null;
    v.setPlace(.{ .x = at[0], .y = at[1], .zoom = v.place.zoom, .tilt = if (by.isMirrored()) -v.place.tilt else v.place.tilt });
}

fn sizeOf(i: images.Image) [2]f64 {
    return .{ @floatFromInt(i.width), @floatFromInt(i.height) };
}

/// The width of what is in the frame, in pixels of the picture.
fn wide(v: *const CropView) f64 {
    const size = sizeOf(v.image() orelse return 1);
    const c = @abs(@cos(std.math.degreesToRadians(v.place.tilt)));
    const s = @abs(@sin(std.math.degreesToRadians(v.place.tilt)));
    // Then the upright box around it is as large as the picture.
    return @min(size[0] / (c + s / v.proportion), size[1] / (s + c / v.proportion)) / v.place.zoom;
}

/// What is in the middle of the frame, in pixels of the picture.
fn middle(v: *const CropView) [2]f64 {
    const i = v.image() orelse return .{ 0, 0 };
    const size = sizeOf(i);
    return v.inPicture(.{ v.place.x * size[0], v.place.y * size[1] });
}

/// The next one with which the frame is full.
fn inPicture(v: *const CropView, wanted: [2]f64) [2]f64 {
    const size = sizeOf(v.image().?);
    const c = @abs(@cos(std.math.degreesToRadians(v.place.tilt)));
    const s = @abs(@sin(std.math.degreesToRadians(v.place.tilt)));
    const w = v.wide();
    const h = w / v.proportion;
    var out: [2]f64 = undefined;
    for (&out, wanted, size, [2]f64{ (w * c + h * s) / 2, (w * s + h * c) / 2 }) |*to, at, whole, half| {
        to.* = @max(@min(half, whole / 2), @min(at, whole - half));
    }
    return out;
}

/// From a direction on the screen to that in the picture.
fn untilted(v: *const CropView, x: f64, y: f64) [2]f64 {
    const angle = std.math.degreesToRadians(v.place.tilt);
    return .{ x * @cos(angle) + y * @sin(angle), y * @cos(angle) - x * @sin(angle) };
}

// The result

/// How many pixels the picture has in the frame.
pub fn pixelSize(v: *const CropView) ?images.Size {
    const i = v.image() orelse return null;
    const w = v.wide();
    return .{
        .width = @intFromFloat(std.math.clamp(@round(w), 1, @as(f64, @floatFromInt(i.width)))),
        .height = @intFromFloat(std.math.clamp(@round(w / v.proportion), 1, @as(f64, @floatFromInt(i.height)))),
    };
}

/// A new picture of what is in the frame, or null without a picture. It is stretched to the size, which should have the proportion of
/// the frame. Without one it has as many pixels as the picture has there, and these stay as they are if it is not tilted. Free it with
/// the same allocator.
pub fn cropped(v: *const CropView, gpa: std.mem.Allocator, size: ?images.Size) Error!?images.Image {
    const i = v.image() orelse return null;
    const s = size orelse v.pixelSize().?;
    if (s.width == 0 or s.height == 0) return null;
    const m = v.middle();
    const all = v.wide();
    if (size == null and v.place.tilt == 0) {
        const w: i32 = @intCast(s.width);
        const h: i32 = @intCast(s.height);
        return try i.cropped(gpa, .init(
            std.math.clamp(@as(i32, @intFromFloat(@round(m[0] - @as(f64, @floatFromInt(w)) / 2))), 0, @as(i32, @intCast(i.width)) - w),
            std.math.clamp(@as(i32, @intFromFloat(@round(m[1] - @as(f64, @floatFromInt(h)) / 2))), 0, @as(i32, @intCast(i.height)) - h),
            w,
            h,
        ));
    }
    var small: images.Reduced = .{};
    defer small.forget(gpa);
    const step = [2]f64{ all / @as(f64, @floatFromInt(s.width)), all / v.proportion / @as(f64, @floatFromInt(s.height)) };
    return try v.sample(gpa, &small, s, .{ -all / 2, -all / v.proportion / 2 }, step);
}

/// Begins so far from the middle of the frame, with so much for each pixel, both in pixels of the picture but as seen on the screen.
fn sample(v: *const CropView, gpa: std.mem.Allocator, small: *images.Reduced, size: images.Size, start: [2]f64, step: [2]f64) Error!images.Image {
    const i = v.image().?;
    const shown = try small.get(gpa, i, images.levelFor(1 / @min(step[0], step[1])));
    const m = v.middle();
    var parts = [3][2]f64{ v.untilted(start[0], start[1]), v.untilted(step[0], 0), v.untilted(0, step[1]) };
    for (&parts[0], m) |*to, at| to.* += at;
    for (&parts) |*p| for (p, sizeOf(shown), sizeOf(i)) |*to, now, whole| {
        to.* *= now / whole;
    };
    return shown.sampled(gpa, size, parts[0], parts[1], parts[2]);
}

// Places in the view

/// The longer side of the frame.
const usual_side = 200;

fn margin(w: *const Widget) i32 {
    return w.scaled(20);
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const free = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const side: f64 = @floatFromInt(w.scaled(usual_side));
    const around = 2 * margin(w);
    return .{
        .w = 1000 - free.w + around + @as(i32, @intFromFloat(@round(side * std.math.clamp(v.proportion, 0.1, 1)))),
        .h = 1000 - free.h + around + @as(i32, @intFromFloat(@round(side * std.math.clamp(1 / v.proportion, 0.1, 1)))),
    };
}

fn inside(v: *const CropView) Rectangle {
    const w = &v.widget;
    return w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
}

/// Where the frame is in the widget.
pub fn frame(v: *const CropView) Rectangle {
    const all = v.inside();
    const m = margin(&v.widget);
    const w: f64 = @floatFromInt(@max(1, all.w - 2 * @min(m, @divTrunc(all.w, 4))));
    const h: f64 = @floatFromInt(@max(1, all.h - 2 * @min(m, @divTrunc(all.h, 4))));
    const across = @min(w, h * v.proportion);
    return all.aligned(@intFromFloat(@max(1, @round(across))), @intFromFloat(@max(1, @round(across / v.proportion))), .{});
}

/// How many pixels of the picture there are in a unit.
fn density(v: *const CropView) f64 {
    return v.wide() / @as(f64, @floatFromInt(v.frame().w));
}

fn fromMiddle(f: Rectangle, at: [2]i32) [2]f64 {
    return .{
        @as(f64, @floatFromInt(at[0] - f.x)) - @as(f64, @floatFromInt(f.w)) / 2,
        @as(f64, @floatFromInt(at[1] - f.y)) - @as(f64, @floatFromInt(f.h)) / 2,
    };
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    w.flags.highlight = false;
    try w.drawBox(c);
    if (v.image() == null) return;
    const all = v.inside();
    try c.pushClip(all);
    defer c.popClip();
    const f = v.frame();
    try v.drawPicture(c, all, f);
    if (v.has_lines and !v.is_round) for (1..3) |n| {
        const x = f.x + @divTrunc(f.w * @as(i32, @intCast(n)), 3);
        const y = f.y + @divTrunc(f.h * @as(i32, @intCast(n)), 3);
        for ([_]Rectangle{ .init(x, f.y, 1, f.h), .init(f.x, y, f.w, 1) }) |line| c.drawImageIn(&.{ 255, 255, 255, 110 }, 1, line);
    };
    // Can be seen on any picture.
    const ink: Color = if (w.isFocused()) w.style.get(.selection_color) else .black;
    for ([_]i32{ if (w.isFocused()) 2 else 1, 1, 0 }, [_]Color{ ink, ink, .white }) |out, color| {
        const r = f.inset(-out);
        c.color = color;
        if (v.is_round) {
            try c.addArc(@as(f32, @floatFromInt(r.x)) + 0.5, @as(f32, @floatFromInt(r.y)) + 0.5, @floatFromInt(r.w - 1), @floatFromInt(r.h - 1), 0, 360);
            try c.closePath();
            try c.strokePath();
        } else c.strokeRect(r);
    }
}

/// Darker outside of the frame.
fn drawPicture(v: *CropView, c: *Canvas, all: Rectangle, f: Rectangle) Error!void {
    // On the screen, which may have more pixels than there are units.
    const d = c.transform(all);
    const hole = c.transform(f);
    if (d.isEmpty() or hole.isEmpty()) return;
    const by = v.density();
    const start = fromMiddle(f, .{ all.x, all.y });
    const step = [2]f64{
        by * @as(f64, @floatFromInt(all.w)) / @as(f64, @floatFromInt(d.w)),
        by * @as(f64, @floatFromInt(all.h)) / @as(f64, @floatFromInt(d.h)),
    };
    const shown = try v.sample(app.gpa, &v.reduced, .{ .width = @intCast(d.w), .height = @intCast(d.h) }, .{ start[0] * by, start[1] * by }, step);
    defer shown.deinit(app.gpa);
    const half = [2]f32{ @as(f32, @floatFromInt(hole.w)) / 2, @as(f32, @floatFromInt(hole.h)) / 2 };
    for (0..shown.height) |y| for (0..shown.width) |x| {
        const at = [2]i32{ d.x + @as(i32, @intCast(x)), d.y + @as(i32, @intCast(y)) };
        const light: f32 = if (v.is_round) round: {
            const across = (@as(f32, @floatFromInt(at[0] - hole.x)) + 0.5) / half[0] - 1;
            const down = (@as(f32, @floatFromInt(at[1] - hole.y)) + 0.5) / half[1] - 1;
            break :round std.math.clamp((1 - @sqrt(across * across + down * down)) * @min(half[0], half[1]) + 0.5, 0, 1);
        } else if (hole.contains(at[0], at[1])) 1 else 0;
        if (1 <= light) continue;
        for (shown.rgba[4 * (y * shown.width + x) ..][0..3]) |*p| p.* = @intFromFloat(@as(f32, @floatFromInt(p.*)) * (0.45 + 0.55 * light));
    };
    c.drawImageIn(shown.rgba, shown.width, all);
}

// Events

fn handle(w: *Widget, e: Event) bool {
    const v = from(w);
    switch (e) {
        .focus, .unfocus => w.redraw(),
        .enter, .move => {
            v.setMouseCursor();
            return Widget.handleDefault(w, e);
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left) return false;
            if (v.image() == null) return true;
            v.held = .{ .from = undefined, .middle = undefined, .tilt = undefined, .tilts = v.isTurnedAtMouse(), .old = v.place };
            v.holdAgain();
        },
        .drag => if (v.held != null and !app.current.is_click) v.follow(),
        .release => if (!w.isPushed()) {
            v.held = null;
        },
        .cancel => {
            const h = v.held orelse return false;
            v.held = null;
            v.change(h.old);
        },
        .hide => {
            v.held = null;
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => {
            if (v.image() == null or app.current.dy == 0 or !Widget.eventInside(v.inside())) return false;
            v.zoomBy(-app.current.dy, fromMiddle(v.frame(), .{ app.current.x, app.current.y }));
        },
        .key => return v.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
    return true;
}

/// This may call back, so do nothing after it.
fn change(v: *CropView, new: Place) void {
    const old = v.place;
    v.setPlace(new);
    if (!std.meta.eql(old, v.place)) v.widget.tellChange();
}

/// Beside the frame it is turned.
fn isTurnedAtMouse(v: *const CropView) bool {
    if (!v.can_tilt) return false;
    const f = v.frame();
    if (!v.is_round) return !f.contains(app.current.x, app.current.y);
    const d = fromMiddle(f, .{ app.current.x, app.current.y });
    return 1 < std.math.hypot(2 * d[0] / @as(f64, @floatFromInt(f.w)), 2 * d[1] / @as(f64, @floatFromInt(f.h)));
}

fn setMouseCursor(v: *CropView) void {
    const w = &v.widget;
    if (v.image() != null and Widget.eventInside(v.inside())) {
        v.sets_cursor = true;
        w.cursor = if (v.isTurnedAtMouse()) .hand else .move;
    } else if (v.sets_cursor) {
        v.sets_cursor = false;
        w.cursor = null;
    }
}

/// From where the mouse is now, as something else has changed the place while it is down.
fn holdAgain(v: *CropView) void {
    const h = if (v.held) |*h| h else return;
    h.from = .{ app.current.x, app.current.y };
    h.middle = v.middle();
    h.tilt = v.place.tilt;
}

/// This may call back, so do nothing after it.
fn follow(v: *CropView) void {
    const h = v.held.?;
    const now = [2]i32{ app.current.x, app.current.y };
    var new = v.place;
    if (h.tilts) {
        const f = v.frame();
        const a = fromMiddle(f, h.from);
        const b = fromMiddle(f, now);
        const angle = std.math.radiansToDegrees(std.math.atan2(b[1], b[0]) - std.math.atan2(a[1], a[0]));
        // The short way around.
        new.tilt = @round(10 * (h.tilt + angle - 360 * @round(angle / 360))) / 10;
    } else {
        const by = v.untilted(@floatFromInt(now[0] - h.from[0]), @floatFromInt(now[1] - h.from[1]));
        new = v.placeAt(.{ h.middle[0] - by[0] * v.density(), h.middle[1] - by[1] * v.density() });
    }
    const old = v.place;
    v.setPlace(new);
    // Still from where it began, or what was too far would be lost on the way back.
    v.held = h;
    if (!std.meta.eql(old, v.place)) v.widget.tellChange();
}

/// With this in the middle, as far as possible.
fn placeAt(v: *const CropView, wanted: [2]f64) Place {
    const size = sizeOf(v.image().?);
    const m = v.inPicture(wanted);
    return .{ .x = m[0] / size[0], .y = m[1] / size[1], .zoom = v.place.zoom, .tilt = v.place.tilt };
}

/// So many steps larger. What is so far from the middle of the frame stays there. This may call back, so do nothing after it.
fn zoomBy(v: *CropView, steps: f64, at: [2]f64) void {
    const old = v.place;
    const m = v.middle();
    const before = v.density();
    const by = v.untilted(at[0], at[1]);
    // Where it is shown now, and not again where the program wanted it before.
    v.place = v.placeAt(m);
    v.place.zoom = std.math.clamp(old.zoom * std.math.pow(f64, step_size, std.math.clamp(steps, -20, 20)), 1, @max(1, v.most_zoom));
    const now = v.density();
    const new = if (v.place.zoom == old.zoom) old else v.placeAt(.{ m[0] + by[0] * (before - now), m[1] + by[1] * (before - now) });
    v.place = old;
    v.change(new);
}

/// This may call back, so do nothing after it.
fn handleKey(v: *CropView) bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta or v.image() == null) return false;
    if (m.ctrl) {
        if (!v.can_tilt or m.shift) return false;
        const by: f64 = switch (app.current.key) {
            .left => -0.5,
            .right => 0.5,
            else => return false,
        };
        var new = v.place;
        new.tilt += by;
        v.change(new);
        return true;
    }
    const far: f64 = if (m.shift) 10 else 1;
    const by: [2]f64 = switch (app.current.key) {
        .left => .{ -far, 0 },
        .right => .{ far, 0 },
        .up => .{ 0, -far },
        .down => .{ 0, far },
        .char('+'), .char('='), .keypad_add => {
            v.zoomBy(1, .{ 0, 0 });
            return true;
        },
        .char('-'), .keypad_subtract => {
            v.zoomBy(-1, .{ 0, 0 });
            return true;
        },
        .char('0'), .keypad_0 => {
            v.change(.{});
            return true;
        },
        .char('r') => {
            v.turn(if (m.shift) .left else .right) catch |err| {
                app.fail(err);
                return true;
            };
            v.widget.tellChange();
            return true;
        },
        else => return false,
    };
    const old = v.middle();
    const d = v.untilted(by[0], by[1]);
    const new = v.placeAt(.{ old[0] - d[0] * v.density(), old[1] - d[1] * v.density() });
    const to = v.inPicture(.{ old[0] - d[0] * v.density(), old[1] - d[1] * v.density() });
    // Otherwise they move the focus.
    if (@abs(to[0] - old[0]) + @abs(to[1] - old[1]) < 1e-6) return false;
    v.change(new);
    return true;
}
