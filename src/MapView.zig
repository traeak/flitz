// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A map that the user moves and zooms, with markers and lines on it. It is made of tiles, small pictures in the usual scheme for
//! maps on web pages (Web Mercator): at level 0 one tile has all of the world, and at each further level there are four in its place. The
//! view only asks the program for those that are in view, and they may come later. It loads nothing from the network by itself.
//!
//! For a picture that is all there see PictureView.zig.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const images = @import("image.zig");
const label_text = @import("label_text.zig");
const platform = @import("platform.zig");
const MapView = @This();

const Error = Widget.Error;

/// The color is where no tile is, or not yet.
pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol, .color = .gray75 };

/// Nothing is shown nearer to the poles than this, as they are infinitely far away on such a map.
pub const most_latitude = 85.05112877980659;

/// In degrees. North and east are positive.
pub const Place = struct {
    latitude: f64,
    longitude: f64,

    /// Along the surface, as if the earth was a ball. That is wrong by up to 0.6 percent.
    pub fn metersTo(a: Place, b: Place) f64 {
        const down = @sin(std.math.degreesToRadians(b.latitude - a.latitude) / 2);
        const across = @sin(std.math.degreesToRadians(b.longitude - a.longitude) / 2);
        const h = down * down + @cos(std.math.degreesToRadians(a.latitude)) * @cos(std.math.degreesToRadians(b.latitude)) * across * across;
        return 2 * 6371008.8 * std.math.asin(@sqrt(@min(1, h)));
    }

    /// Such as 48.8584° N, 2.2945° E.
    pub fn write(p: Place, buffer: *[64]u8) []const u8 {
        return std.fmt.bufPrint(buffer, "{d:.4}\u{b0} {s}, {d:.4}\u{b0} {s}", .{
            @abs(std.math.clamp(p.latitude, -90, 90)),    if (p.latitude < 0) "S" else "N",
            @abs(std.math.clamp(p.longitude, -180, 180)), if (p.longitude < 0) "W" else "E",
        }) catch unreachable;
    }

    /// As parts of the whole map, from its upper left corner.
    fn point(p: Place) [2]f64 {
        const at = std.math.degreesToRadians(std.math.clamp(p.latitude, -most_latitude, most_latitude));
        return .{ p.longitude / 360 + 0.5, 0.5 - std.math.asinh(@tan(at)) / std.math.tau };
    }

    fn fromPoint(at: [2]f64) Place {
        return .{
            .latitude = std.math.radiansToDegrees(std.math.atan(std.math.sinh((0.5 - at[1]) * std.math.tau))),
            .longitude = (at[0] - @floor(at[0]) - 0.5) * 360,
        };
    }
};

/// x goes to the east and y to the south, and both begin at 0.
pub const Tile = struct { level: u5, x: u32, y: u32 };

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,
    first_level: u5 = 0,
    /// The user can go nearer than this, and then these are made larger.
    last_level: u5 = 19,
    /// How large a tile is on the screen at its own level, in units. Its picture may have more pixels than that, for screens that have them, too.
    tile_size: i32 = 256,
    /// Who has made the map, which is shown in its corner. Most of them want that.
    credit: []const u8 = "",

    pub const VTable = struct {
        /// This tile is in view now. Call setTile() for it, at once or when it is there. This is called while the view is drawn, so do nothing
        /// else with the view. It is asked for again if it did not come before it went out of view, so what is not isWanted() anymore can be
        /// forgotten.
        load: *const fn (*anyopaque, *MapView, Tile) Error!void,
    };
};

pub const Marker = struct {
    place: Place,
    /// Copied. There are no @ codes in it.
    name: []const u8 = "",
    /// If null it is the selection color.
    color: ?Color = null,
};

pub const LineStyle = struct {
    /// If null it is the selection color.
    color: ?Color = null,
    width: f32 = 3,
};

pub const Reason = enum {
    /// The map was moved or zoomed.
    moved,
    /// Another marker is selected, or none.
    selected,
    /// A double click on a marker, or the enter key if when.enter_key is set.
    activated,
    /// A click beside the markers, see "clicked".
    clicked,
};

const Kept = struct {
    content: union(enum) {
        asked,
        /// There is no such tile.
        missing,
        image: images.Image,
    },
    /// When it was drawn the last time.
    used: u64,

    fn deinit(k: Kept) void {
        if (k.content == .image) k.content.image.deinit(app.gpa);
    }
};

/// Of the whole map.
const Part = struct { middle: [2]f64, size: [2]f64 };
const Line = struct { points: [][2]f64, style: LineStyle };

widget: Widget,
/// Change it with setSource().
source: ?Source = null,
/// What is in the middle, as parts of the whole map. See center() and setView().
middle: [2]f64 = .{ 0.5, 0.5 },
/// Each step of 1 makes everything twice as large, and with a whole number the tiles of that level have their own size. Change it
/// with setZoom().
zoom: f64 = 0,
/// What show() wants to be seen, until the user or the program moves the map. At first that is everything.
wanted: ?Part = .{ .middle = .{ 0.5, 0.5 }, .size = .{ 1, 1 } },
most_zoom: f64 = 19,
/// Change them with addMarker(), moveMarker() and clearMarkers().
markers: std.ArrayList(Marker) = .empty,
/// Change it with select().
selected: ?usize = null,
lines: std.ArrayList(Line) = .empty,
/// Why it called back.
reason: Reason = .moved,
/// Where the user has clicked last.
clicked: Place = .{ .latitude = 0, .longitude = 0 },
/// Shows how long a part of the map is, in the other corner.
has_scale: bool = true,
/// More of them only stay if they are in view. A usual one needs 256 kB.
most_tiles: usize = 200,
tiles: std.array_hash_map.Auto(Tile, Kept) = .empty,
/// How often it was drawn.
drawn: u64 = 0,
is_asking: bool = false,
/// While the mouse button is down.
held: ?struct { from: [2]i32, middle: [2]f64, wanted: ?Part, marker: ?usize, has_moved: bool = false, cursor: ?platform.Cursor } = null,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*MapView {
    const v = try app.gpa.create(MapView);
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

fn from(w: *Widget) *MapView {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.forgetTiles();
    v.tiles.deinit(app.gpa);
    v.clearMarkers();
    v.markers.deinit(app.gpa);
    v.clearLines();
    v.lines.deinit(app.gpa);
    w.deinit();
    app.gpa.destroy(v);
}

// Tiles

/// The context has to live as long as the widget, or until there is another one. What is in view stays the same.
pub fn setSource(v: *MapView, source: ?Source) void {
    if (source) |s| std.debug.assert(0 < s.tile_size and s.first_level <= s.last_level and s.last_level <= 24);
    v.source = source;
    v.reload();
    v.keepInside();
}

/// Asks for all tiles again, as they look different now.
pub fn reload(v: *MapView) void {
    v.forgetTiles();
    v.widget.redraw();
}

fn forgetTiles(v: *MapView) void {
    for (v.tiles.values()) |k| k.deinit();
    v.tiles.clearRetainingCapacity();
}

/// A picture that was made with app.gpa, such as by image.decode(). It belongs to the view then, also after an error. Null if there is
/// no such tile; then those of the levels before it are made larger. Only call it from the thread that has the widgets.
pub fn setTile(v: *MapView, tile: Tile, picture: ?images.Image) Error!void {
    const has_pixels = if (picture) |i| 0 < i.width and 0 < i.height else false;
    const new: Kept = .{ .content = if (has_pixels) .{ .image = picture.? } else .missing, .used = v.drawn };
    if (!has_pixels) if (picture) |i| i.deinit(app.gpa);
    errdefer new.deinit();
    const slot = try v.tiles.getOrPut(app.gpa, tile);
    if (slot.found_existing) slot.value_ptr.deinit();
    slot.value_ptr.* = new;
    // Drawing has asked for it and goes on with it.
    if (v.is_asking) return;
    const g = v.geometry();
    if (tile.level != g.level) return v.widget.redraw();
    var it = v.inView(g);
    while (it.next()) |t| if (std.meta.eql(t.tile, tile)) v.widget.redrawPart(t.rect.intersect(g.view));
}

/// If it is in view and not there yet.
pub fn isWanted(v: *const MapView, tile: Tile) bool {
    if (v.tiles.get(tile)) |k| if (k.content != .asked) return false;
    var it = v.inView(v.geometry());
    while (it.next()) |t| if (std.meta.eql(t.tile, tile)) return true;
    return false;
}

/// What follows from the size and the zoom.
const Geometry = struct {
    view: Rectangle,
    /// Of the whole map, in units.
    size: f64,
    /// Of the tiles that are shown.
    level: u5,
};

fn geometry(v: *const MapView) Geometry {
    const w = &v.widget;
    const s = v.source orelse Source{ .context = undefined, .vtable = undefined };
    return .{
        .view = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h)),
        .size = @as(f64, @floatFromInt(s.tile_size)) * std.math.pow(f64, 2, v.zoom),
        .level = @intFromFloat(std.math.clamp(@round(v.zoom), @as(f64, @floatFromInt(s.first_level)), @as(f64, @floatFromInt(s.last_level)))),
    };
}

const Shown = struct { tile: Tile, rect: Rectangle };

const Shower = struct {
    v: *const MapView,
    g: Geometry,
    count: i64,
    first: [2]i64,
    end: [2]i64,
    now: [2]i64,

    fn next(i: *Shower) ?Shown {
        while (true) {
            if (i.end[0] <= i.now[0]) {
                i.now = .{ i.first[0], i.now[1] + 1 };
            }
            if (i.end[1] <= i.now[1] or i.end[0] <= i.first[0]) return null;
            const x, const y = i.now;
            i.now[0] += 1;
            const r = i.v.tileRect(i.g, x, y, i.count);
            if (r.intersect(i.g.view).isEmpty()) continue;
            // The world goes on at both sides.
            return .{ .tile = .{ .level = i.g.level, .x = @intCast(@mod(x, i.count)), .y = @intCast(y) }, .rect = r };
        }
    }
};

fn inView(v: *const MapView, g: Geometry) Shower {
    const count = @as(i64, 1) << g.level;
    const n: f64 = @floatFromInt(count);
    var out: Shower = .{ .v = v, .g = g, .count = count, .first = undefined, .end = undefined, .now = undefined };
    for (0..2) |i| {
        const half = @as(f64, @floatFromInt(if (i == 0) g.view.w else g.view.h)) / 2 / g.size;
        out.first[i] = @intFromFloat(@floor((v.middle[i] - half) * n));
        out.end[i] = @intFromFloat(@ceil((v.middle[i] + half) * n) + 1);
    }
    if (g.view.isEmpty() or v.source == null) out.end = out.first;
    out.first[1] = @max(0, out.first[1]);
    out.end[1] = @min(count, out.end[1]);
    out.now = out.first;
    return out;
}

/// Rounded such that there are no gaps between them.
fn tileRect(v: *const MapView, g: Geometry, x: i64, y: i64, count: i64) Rectangle {
    const n: f64 = @floatFromInt(count);
    const start = v.toScreen(g, .{ @as(f64, @floatFromInt(x)) / n, @as(f64, @floatFromInt(y)) / n });
    const end = v.toScreen(g, .{ @as(f64, @floatFromInt(x + 1)) / n, @as(f64, @floatFromInt(y + 1)) / n });
    const left = whole(start[0]);
    const top = whole(start[1]);
    return .init(left, top, whole(end[0]) - left, whole(end[1]) - top);
}

fn whole(at: f64) i32 {
    return @intFromFloat(@round(std.math.clamp(at, -(1 << 29), 1 << 29)));
}

fn toScreen(v: *const MapView, g: Geometry, point: [2]f64) [2]f64 {
    return .{
        @as(f64, @floatFromInt(g.view.x)) + @as(f64, @floatFromInt(g.view.w)) / 2 + (point[0] - v.middle[0]) * g.size,
        @as(f64, @floatFromInt(g.view.y)) + @as(f64, @floatFromInt(g.view.h)) / 2 + (point[1] - v.middle[1]) * g.size,
    };
}

fn toPoint(v: *const MapView, g: Geometry, x: i32, y: i32) [2]f64 {
    return .{
        v.middle[0] + (@as(f64, @floatFromInt(x - g.view.x)) - @as(f64, @floatFromInt(g.view.w)) / 2) / g.size,
        v.middle[1] + (@as(f64, @floatFromInt(y - g.view.y)) - @as(f64, @floatFromInt(g.view.h)) / 2) / g.size,
    };
}

/// The one that is nearest to another one, as the world goes on at both sides.
fn nearest(point: [2]f64, to: f64) [2]f64 {
    return .{ point[0] - @round(point[0] - to), point[1] };
}

// The view. None of these call back.

pub fn center(v: *const MapView) Place {
    return .fromPoint(v.middle);
}

pub fn setView(v: *MapView, place: Place, zoom: f64) void {
    v.wanted = null;
    if (std.math.isFinite(place.latitude) and std.math.isFinite(place.longitude)) v.middle = place.point();
    if (std.math.isFinite(zoom)) v.zoom = zoom;
    v.endHold();
    v.keepInside();
    v.widget.redraw();
}

/// What is in the middle stays there.
pub fn setZoom(v: *MapView, zoom: f64) void {
    const r = v.geometry().view;
    _ = v.zoomAt(zoom, .{ r.centerX(), r.centerY() });
}

/// Zooms such that all of these places are seen, also when the size of the widget changes later. This ends when the user moves the map.
pub fn show(v: *MapView, places: []const Place) void {
    if (places.len == 0) return;
    const first = places[0].point();
    var least = first;
    var most = first;
    for (places) |p| {
        const at = nearest(p.point(), first[0]);
        for (&least, &most, at) |*a, *b, c| {
            a.* = @min(a.*, c);
            b.* = @max(b.*, c);
        }
    }
    v.endHold();
    v.wanted = .{
        .middle = .{ (least[0] + most[0]) / 2, (least[1] + most[1]) / 2 },
        .size = .{ most[0] - least[0], most[1] - least[1] },
    };
    v.keepInside();
    v.widget.redraw();
}

/// All markers and lines. Does nothing without any.
pub fn showAll(v: *MapView) Error!void {
    var all: std.ArrayList(Place) = .empty;
    defer all.deinit(app.gpa);
    for (v.markers.items) |m| try all.append(app.gpa, m.place);
    for (v.lines.items) |l| for (l.points) |p| try all.append(app.gpa, .fromPoint(p));
    v.show(all.items);
}

/// Moves the map if this place is not in view.
pub fn reveal(v: *MapView, place: Place) void {
    const g = v.geometry();
    const at = v.toScreen(g, nearest(place.point(), v.middle[0]));
    // A marker is above its place.
    const edge = v.widget.scaled(30);
    const r = g.view.inset(@min(edge, @divTrunc(@min(g.view.w, g.view.h), 4)));
    if (r.contains(whole(at[0]), whole(at[1]))) return;
    v.setView(place, v.zoom);
}

/// The nearest zoom at which the map has no end in the view, and the last one.
fn limits(v: *const MapView, g: Geometry) [2]f64 {
    const s = v.source orelse Source{ .context = undefined, .vtable = undefined };
    const side: f64 = @floatFromInt(@max(1, g.view.w, g.view.h));
    const least = @max(@as(f64, @floatFromInt(s.first_level)), @log2(side / @as(f64, @floatFromInt(s.tile_size))));
    // Three steps after the last level there is not much to see.
    return .{ least, @max(least, @min(v.most_zoom, @as(f64, @floatFromInt(s.last_level)) + 3)) };
}

fn keepInside(v: *MapView) void {
    const g = v.geometry();
    // Its size comes later.
    if (g.view.isEmpty()) return;
    const least, const most = v.limits(g);
    if (v.wanted) |t| {
        const s = v.source orelse Source{ .context = undefined, .vtable = undefined };
        // Markers have some room there.
        const room = v.widget.scaled(40);
        var zoom = most;
        for (t.size, [_]i32{ g.view.w, g.view.h }) |size, side| if (0 < size) {
            const free: f64 = @floatFromInt(@max(@divTrunc(side, 3), side - 2 * room));
            zoom = @min(zoom, @log2(free / size / @as(f64, @floatFromInt(s.tile_size))));
        };
        // One place says nothing about the zoom.
        v.zoom = if (t.size[0] == 0 and t.size[1] == 0) @max(v.zoom, @min(most, 14)) else zoom;
        v.middle = t.middle;
    }
    v.zoom = std.math.clamp(v.zoom, least, most);
    const half = @as(f64, @floatFromInt(g.view.h)) / 2 / v.geometry().size;
    v.middle = .{ v.middle[0] - @floor(v.middle[0]), if (0.5 <= half) 0.5 else std.math.clamp(v.middle[1], half, 1 - half) };
}

/// What is at this place of the widget stays there. True if this changed anything.
fn zoomAt(v: *MapView, zoom: f64, at: [2]i32) bool {
    if (!std.math.isFinite(zoom)) return false;
    const old = v.geometry();
    const least, const most = v.limits(old);
    const to = std.math.clamp(zoom, least, most);
    if (to == v.zoom or old.view.isEmpty()) return false;
    const point = v.toPoint(old, at[0], at[1]);
    v.wanted = null;
    v.zoom = to;
    const now = v.toPoint(v.geometry(), at[0], at[1]);
    for (&v.middle, point, now) |*m, a, b| m.* += a - b;
    v.keepInside();
    v.widget.redraw();
    return true;
}

/// True if this changed anything.
fn moveBy(v: *MapView, x: i32, y: i32) bool {
    const old = v.middle;
    const g = v.geometry();
    v.middle[0] += @as(f64, @floatFromInt(x)) / g.size;
    v.middle[1] += @as(f64, @floatFromInt(y)) / g.size;
    v.wanted = null;
    v.keepInside();
    if (std.meta.eql(old, v.middle)) return false;
    v.widget.redraw();
    return true;
}

/// What is there in the widget.
pub fn placeAt(v: *const MapView, x: i32, y: i32) Place {
    return .fromPoint(v.toPoint(v.geometry(), x, y));
}

/// Where a place is in the widget, or would be, if it is not in view.
pub fn onScreen(v: *const MapView, place: Place) [2]i32 {
    const at = v.toScreen(v.geometry(), nearest(place.point(), v.middle[0]));
    return .{ whole(at[0]), whole(at[1]) };
}

// Markers and lines. None of these call back.

/// Its number is the count of those before it.
pub fn addMarker(v: *MapView, new: Marker) Error!void {
    var marker = new;
    marker.name = try app.gpa.dupe(u8, new.name);
    errdefer app.gpa.free(marker.name);
    try v.markers.append(app.gpa, marker);
    v.widget.redraw();
}

pub fn moveMarker(v: *MapView, i: usize, place: Place) void {
    v.markers.items[i].place = place;
    v.widget.redraw();
}

/// The numbers of those after it become smaller by one.
pub fn removeMarker(v: *MapView, i: usize) void {
    app.gpa.free(v.markers.orderedRemove(i).name);
    if (v.selected) |s| v.selected = if (s == i) null else if (i < s) s - 1 else s;
    if (v.held) |*h| h.marker = null;
    v.widget.redraw();
}

pub fn clearMarkers(v: *MapView) void {
    for (v.markers.items) |m| app.gpa.free(m.name);
    v.markers.clearRetainingCapacity();
    v.selected = null;
    if (v.held) |*h| h.marker = null;
    v.widget.redraw();
}

pub fn select(v: *MapView, i: ?usize) void {
    if (i == v.selected) return;
    if (i) |n| std.debug.assert(n < v.markers.items.len);
    v.selected = i;
    v.widget.redraw();
}

/// Such as the way that somebody has gone. The places are copied. From one to the next it goes the shorter way around the world.
pub fn addLine(v: *MapView, places: []const Place, style: LineStyle) Error!void {
    const points = try app.gpa.alloc([2]f64, places.len);
    errdefer app.gpa.free(points);
    for (points, places, 0..) |*to, p, i| to.* = if (i == 0) p.point() else nearest(p.point(), points[i - 1][0]);
    try v.lines.append(app.gpa, .{ .points = points, .style = style });
    v.widget.redraw();
}

pub fn clearLines(v: *MapView) void {
    for (v.lines.items) |l| app.gpa.free(l.points);
    v.lines.clearRetainingCapacity();
    v.widget.redraw();
}

/// The round part, above the place.
fn headOf(v: *const MapView, i: usize) Rectangle {
    const at = v.onScreen(v.markers.items[i].place);
    const r = v.widget.scaled(if (v.selected == i) 9 else 7);
    return .init(at[0] - r, at[1] - r * 3, 2 * r, 2 * r);
}

fn markerAt(v: *const MapView, x: i32, y: i32) ?usize {
    if (!v.geometry().view.contains(x, y)) return null;
    // The selected one is above the others, and else the last one.
    if (v.selected) |s| if (v.isMarkerAt(s, x, y)) return s;
    var i = v.markers.items.len;
    while (0 < i) {
        i -= 1;
        if (v.isMarkerAt(i, x, y)) return i;
    }
    return null;
}

fn isMarkerAt(v: *const MapView, i: usize, x: i32, y: i32) bool {
    const r = v.headOf(i);
    return Rectangle.init(r.x, r.y, r.w, @divTrunc(3 * r.h, 2)).contains(x, y);
}

// Events

/// This may call back, so do nothing after it.
fn tell(v: *MapView, reason: Reason) void {
    v.reason = reason;
    if (reason == .activated) v.widget.doCallback() else v.widget.tellChange();
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = w.scaled(360) + 1000 - inside.w, .h = w.scaled(240) + 1000 - inside.h };
}

fn layout(w: *Widget) Error!void {
    try Widget.layoutDefault(w);
    from(w).keepInside();
    w.redraw();
}

fn handle(w: *Widget, e: Event) bool {
    const v = from(w);
    const at = [2]i32{ app.current.x, app.current.y };
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .enter, .move => {
            v.showTooltip() catch |err| app.fail(err);
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => {
            // Nothing is there to scroll, so it needs no ctrl.
            if (app.current.dy == 0 or v.held != null) return v.held != null;
            if (v.zoomAt(v.zoom - std.math.clamp(app.current.dy, -8, 8) / 2, at)) v.tell(.moved);
            return true;
        },
        .push => {
            if (w.isPushed()) return true;
            if (app.current.button != .left and app.current.button != .middle) return false;
            const marker = if (app.current.button == .left) v.markerAt(at[0], at[1]) else null;
            v.held = .{ .from = at, .middle = v.middle, .wanted = v.wanted, .marker = marker, .cursor = w.cursor };
            return true;
        },
        .drag => {
            const h = if (v.held) |*h| h else return true;
            if (app.current.is_click and !h.has_moved) return true;
            if (!h.has_moved) w.setCursor(.move);
            h.has_moved = true;
            const old = v.middle;
            v.middle = h.middle;
            _ = v.moveBy(h.from[0] - at[0], h.from[1] - at[1]);
            v.widget.redraw();
            if (!std.meta.eql(old, v.middle)) v.tell(.moved);
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            const h = v.held orelse return true;
            v.endHold();
            if (!h.has_moved and app.current.button == .left) v.click(h.marker, at);
            return true;
        },
        .cancel => {
            const h = v.held orelse return false;
            v.endHold();
            if (!h.has_moved) return true;
            v.middle = h.middle;
            v.wanted = h.wanted;
            v.keepInside();
            w.redraw();
            v.tell(.moved);
            return true;
        },
        .hide, .deactivate => {
            v.endHold();
            return Widget.handleDefault(w, e);
        },
        .key => return v.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

fn endHold(v: *MapView) void {
    const h = v.held orelse return;
    v.held = null;
    if (h.has_moved) v.widget.setCursor(h.cursor);
}

/// This may call back, so do nothing after it.
fn click(v: *MapView, marker: ?usize, at: [2]i32) void {
    const is_double = app.current.clicks % 2 == 1;
    if (marker) |i| {
        if (v.selected == i) return if (is_double) v.tell(.activated);
        // Two clicks on different ones are no double click.
        app.current.clicks = 0;
        v.select(i);
        return v.tell(.selected);
    }
    if (is_double) {
        if (v.zoomAt(v.zoom + 1, at)) v.tell(.moved);
        return;
    }
    v.select(null);
    v.clicked = v.placeAt(at[0], at[1]);
    v.tell(.clicked);
}

/// This may call back, so do nothing after it.
fn handleKey(v: *MapView) bool {
    const m = app.current.modifiers;
    if (m.alt or m.meta or m.ctrl) return false;
    if (v.held != null) return true;
    const r = v.geometry().view;
    const count = v.markers.items.len;
    const step: i32 = @max(1, @divTrunc(@min(r.w, r.h), 5));
    // Maps are not mirrored, so these are the directions on the screen.
    const has_moved = switch (app.current.key) {
        .left => v.moveBy(-step, 0),
        .right => v.moveBy(step, 0),
        .up => v.moveBy(0, -step),
        .down => v.moveBy(0, step),
        .page_up, .page_down => |key| {
            if (count == 0) return false;
            const next = if (v.selected) |s| (if (key == .page_down) s + 1 else s + count - 1) % count else if (key == .page_down) 0 else count - 1;
            v.reveal(v.markers.items[next].place);
            if (v.selected == next) return true;
            v.select(next);
            v.tell(.selected);
            return true;
        },
        .enter, .keypad_enter => {
            if (v.selected == null or !v.widget.when.enter_key) return false;
            v.tell(.activated);
            return true;
        },
        else => zoomed: {
            const larger = std.mem.eql(u8, app.current.text, "+");
            if (!larger and !std.mem.eql(u8, app.current.text, "-")) return false;
            break :zoomed v.zoomAt(v.zoom + @as(f64, if (larger) 1 else -1), .{ r.centerX(), r.centerY() });
        },
    };
    if (has_moved) v.tell(.moved);
    // At the ends it stays here, instead of moving the focus to other widgets.
    return true;
}

fn showTooltip(v: *MapView) Error!void {
    const w = &v.widget;
    const i = v.markerAt(app.current.x, app.current.y) orelse return Tooltip.enter(w, .{}, "");
    const hint = try Tooltip.quoted(app.gpa, v.markers.items[i].name);
    defer app.gpa.free(hint);
    Tooltip.enter(w, v.headOf(i), hint);
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    w.flags.highlight = false;
    try w.drawBox(c);
    const g = v.geometry();
    if (g.view.isEmpty()) return;
    try v.ask(g);
    try c.pushClip(g.view);
    defer c.popClip();
    var it = v.inView(g);
    while (it.next()) |t| if (c.isVisible(t.rect)) try v.drawTile(c, g, t);
    for (v.lines.items) |l| try v.drawLine(c, g, l);
    for (0..v.markers.items.len) |i| if (v.selected != i) try v.drawMarker(c, i);
    c.setStyle(w.style, .{ .output = true });
    if (v.selected) |i| {
        try v.drawMarker(c, i);
        try v.drawName(c, g, i);
    }
    try v.drawCorners(c, g);
    // Paler.
    if (!w.reallyActive()) drawSheet(c, w.style.get(.button_color), 130, g.view);
    if (w.isFocused()) c.focusRect(g.view);
}

/// For the tiles that are in view, those in the middle first. Then others go if there are too many.
fn ask(v: *MapView, g: Geometry) Error!void {
    const s = v.source orelse return;
    v.drawn += 1;
    var new: std.ArrayList(Shown) = .empty;
    defer new.deinit(app.gpa);
    var it = v.inView(g);
    while (it.next()) |t| {
        const slot = try v.tiles.getOrPut(app.gpa, t.tile);
        if (!slot.found_existing) {
            slot.value_ptr.* = .{ .content = .asked, .used = 0 };
            errdefer _ = v.tiles.swapRemove(t.tile);
            try new.append(app.gpa, t);
        }
        slot.value_ptr.used = v.drawn;
    }
    std.mem.sort(Shown, new.items, [2]i32{ g.view.centerX(), g.view.centerY() }, isNearer);
    {
        v.is_asking = true;
        defer v.is_asking = false;
        for (new.items, 0..) |t, i| s.vtable.load(s.context, v, t.tile) catch |err| {
            // It is asked for these again.
            for (new.items[i..]) |left| if (v.tiles.get(left.tile)) |k| if (k.content == .asked) {
                _ = v.tiles.swapRemove(left.tile);
            };
            return err;
        };
    }
    var i = v.tiles.count();
    while (0 < i) {
        i -= 1;
        const k = v.tiles.values()[i];
        if (k.content == .asked and k.used < v.drawn) v.tiles.swapRemoveAt(i);
    }
    while (v.most_tiles < v.tiles.count()) {
        var oldest: usize = 0;
        for (v.tiles.values(), 0..) |k, n| if (k.used < v.tiles.values()[oldest].used) {
            oldest = n;
        };
        const k = v.tiles.values()[oldest];
        if (v.drawn <= k.used) break;
        k.deinit();
        v.tiles.swapRemoveAt(oldest);
    }
}

fn isNearer(middle: [2]i32, a: Shown, b: Shown) bool {
    return distance(middle, a.rect) < distance(middle, b.rect);
}
fn distance(middle: [2]i32, r: Rectangle) i64 {
    const x: i64 = r.centerX() - middle[0];
    const y: i64 = r.centerY() - middle[1];
    return x * x + y * y;
}

fn pictureOf(v: *MapView, tile: Tile) ?images.Image {
    const k = v.tiles.getPtr(tile) orelse return null;
    if (k.content != .image) return null;
    k.used = v.drawn;
    return k.content.image;
}

fn drawTile(v: *MapView, c: *Canvas, g: Geometry, t: Shown) Error!void {
    if (v.pictureOf(t.tile)) |i| return drawPicture(c, i, t.rect);
    // Until it is there the same part of another one, which is larger or smaller then. First what is known from farther away.
    try c.pushClip(t.rect);
    defer c.popClip();
    var tile = t.tile;
    // Which part of that one this is.
    var x: u32 = 0;
    var y: u32 = 0;
    for (1..6) |n| {
        if (tile.level == 0) break;
        x |= (tile.x & 1) << @intCast(n - 1);
        y |= (tile.y & 1) << @intCast(n - 1);
        tile = .{ .level = tile.level - 1, .x = tile.x / 2, .y = tile.y / 2 };
        const i = v.pictureOf(tile) orelse continue;
        const times = @as(i32, 1) << @intCast(n);
        drawPicture(c, i, .init(
            t.rect.x - @as(i32, @intCast(x)) * t.rect.w,
            t.rect.y - @as(i32, @intCast(y)) * t.rect.h,
            t.rect.w * times,
            t.rect.h * times,
        ));
        break;
    }
    if (g.level == 24) return;
    for (0..4) |n| {
        const right: u1 = @intCast(n % 2);
        const down: u1 = @intCast(n / 2);
        const i = v.pictureOf(.{ .level = t.tile.level + 1, .x = 2 * t.tile.x + right, .y = 2 * t.tile.y + down }) orelse continue;
        const half_w = @divTrunc(t.rect.w, 2);
        const half_h = @divTrunc(t.rect.h, 2);
        drawPicture(c, i, .init(
            t.rect.x + right * half_w,
            t.rect.y + down * half_h,
            if (right == 0) half_w else t.rect.w - half_w,
            if (down == 0) half_h else t.rect.h - half_h,
        ));
    }
}

fn drawPicture(c: *Canvas, i: images.Image, r: Rectangle) void {
    c.drawImageIn(i.rgba, i.width, r);
}

/// Only the parts that are near the view, as the others may be so far away that they cannot be counted exactly.
fn drawLine(v: *const MapView, c: *Canvas, g: Geometry, l: Line) Error!void {
    const w = &v.widget;
    const old = c.line;
    defer c.line = old;
    if (!(0 < l.style.width) or !std.math.isFinite(l.style.width)) return;
    c.line = .{ .width = l.style.width * w.style.get(.label_size) / Style.normal_size, .cap = .round, .join = .round };
    c.color = l.style.color orelse w.style.get(.selection_color);
    if (l.points.len < 2) return;
    const room = g.view.inset(-(@as(i32, @intFromFloat(@min(1000, c.line.width))) + 2));
    var least = l.points[0][0];
    var most = least;
    for (l.points) |p| {
        least = @min(least, p[0]);
        most = @max(most, p[0]);
    }
    // It may be seen at more than one place, or on the other side of where the map begins.
    const half = @as(f64, @floatFromInt(room.w)) / 2 / g.size;
    var turn = @ceil(v.middle[0] - half - most);
    while (turn <= v.middle[0] + half - least) : (turn += 1) {
        var last: ?[2]f64 = null;
        var before = v.toScreen(g, .{ l.points[0][0] + turn, l.points[0][1] });
        for (l.points[1..], 2..) |p, n| {
            const now = v.toScreen(g, .{ p[0] + turn, p[1] });
            // Many of them may be in the same pixel.
            if (n < l.points.len and @abs(now[0] - before[0]) < 1 and @abs(now[1] - before[1]) < 1) continue;
            defer before = now;
            const part = clipped(before, now, room) orelse continue;
            if (last == null or !std.meta.eql(last.?, part[0])) {
                try c.endPart();
                try c.addVertex(@floatCast(part[0][0]), @floatCast(part[0][1]));
            }
            try c.addVertex(@floatCast(part[1][0]), @floatCast(part[1][1]));
            last = part[1];
        }
        try c.strokePath();
    }
}

/// The part of a line that is inside of the rectangle.
fn clipped(a: [2]f64, b: [2]f64, r: Rectangle) ?[2][2]f64 {
    var start: f64 = 0;
    var end: f64 = 1;
    for (a, b, [_]i32{ r.x, r.y }, [_]i32{ r.right(), r.bottom() }) |from_, to, low_, high_| {
        const low: f64 = @floatFromInt(low_);
        const high: f64 = @floatFromInt(high_);
        const by = to - from_;
        if (by == 0) {
            if (from_ < low or high < from_) return null;
            continue;
        }
        const one = (low - from_) / by;
        const other = (high - from_) / by;
        start = @max(start, @min(one, other));
        end = @min(end, @max(one, other));
    }
    if (end < start) return null;
    var out: [2][2]f64 = .{ a, b };
    // Exactly the ends if they are inside, so that the parts join.
    if (0 < start) for (&out[0], a, b) |*to, p, q| {
        to.* = p + (q - p) * start;
    };
    if (end < 1) for (&out[1], a, b) |*to, p, q| {
        to.* = p + (q - p) * end;
    };
    return out;
}

/// A pin whose point is at the place.
fn drawMarker(v: *const MapView, c: *Canvas, i: usize) Error!void {
    const w = &v.widget;
    const head = v.headOf(i);
    if (!c.isVisible(.init(head.x - 2, head.y - 2, head.w + 4, 2 * head.h + 4))) return;
    const color = v.markers.items[i].color orelse w.style.get(.selection_color);
    const x: f32 = @floatFromInt(head.x);
    const y: f32 = @floatFromInt(head.y);
    const side: f32 = @floatFromInt(head.w);
    const old = c.line;
    defer c.line = old;
    c.line = .{ .width = @floatFromInt(w.scaled(if (v.selected == i) 2 else 1)), .join = .round };
    try c.addArc(x, y, side, side, -30, 210);
    try c.addVertex(x + side / 2, y + side * 1.5);
    try c.closePath();
    c.color = color;
    try c.fillStrokePath(if (v.selected == i) w.style.get(.selection_text_color) else color.lerp(.black, 0.5));
    // Something to see on every color.
    c.color = .white;
    try c.addArc(x + side * 0.32, y + side * 0.32, side * 0.36, side * 0.36, 0, 360);
    try c.fillPath();
}

/// Of the selected one, above it, or below if there is no room.
fn drawName(v: *const MapView, c: *Canvas, g: Geometry, i: usize) Error!void {
    const w = &v.widget;
    const name = v.markers.items[i].name;
    if (name.len == 0) return;
    const pad = w.scaled(4);
    const size = try textSize(w, name);
    const wide = @min(size.w + 2 * pad, g.view.w);
    const high = size.h + pad;
    const head = v.headOf(i);
    if (!Rectangle.init(head.x, head.y, head.w, 2 * head.h).intersect(g.view).isEmpty()) {
        const above = head.y - high - pad;
        const r: Rectangle = .init(
            std.math.clamp(head.centerX() - @divTrunc(wide, 2), g.view.x, g.view.right() - wide),
            if (above < g.view.y) head.y + @divTrunc(3 * head.h, 2) + pad else above,
            wide,
            high,
        );
        try drawNote(w, c, name, r, 235);
    }
}

fn textSize(w: *const Widget, text: []const u8) Error!Widget.Size {
    const font = w.style.get(.label_font);
    const size = w.style.get(.label_size);
    const m = try app.fonts.metrics(font, size);
    return .{ .w = @intFromFloat(@ceil(try app.fonts.width(font, size, text))), .h = @intFromFloat(@ceil(m.ascent + m.descent)) };
}

fn drawSheet(c: *Canvas, color: Color, opacity: u8, r: Rectangle) void {
    const p = color.split();
    c.drawImageIn(&.{ p.r, p.g, p.b, opacity }, 1, r);
}

/// Can be read on any map.
fn drawNote(w: *const Widget, c: *Canvas, text: []const u8, r: Rectangle, opacity: u8) Error!void {
    const pad = w.scaled(4);
    drawSheet(c, w.style.get(.button_color), opacity, r);
    c.color = w.style.get(.label_color);
    try label_text.drawCut(c, text, .init(r.x + pad, r.y, @max(0, r.w - 2 * pad), r.h), .{ .align_left = true });
}

/// The scale at the left, and who has made the map at the right.
fn drawCorners(v: *const MapView, c: *Canvas, g: Geometry) Error!void {
    const w = &v.widget;
    const pad = w.scaled(4);
    var free = g.view;
    if (v.has_scale) {
        const meters = 40075016.686 * @cos(std.math.degreesToRadians(v.center().latitude)) / g.size;
        const length = roundLength(meters * @as(f64, @floatFromInt(w.scaled(100))));
        const long: i32 = @intFromFloat(@round(length / meters));
        var buffer: [32]u8 = undefined;
        const text = writeLength(&buffer, length);
        const size = try textSize(w, text);
        const line = w.scaled(2);
        const r: Rectangle = .init(g.view.x, g.view.bottom() - size.h - 2 * line - pad, @max(long, size.w) + 2 * pad, size.h + 2 * line + pad);
        try drawNote(w, c, text, .init(r.x, r.y, r.w, size.h + pad), 200);
        drawSheet(c, w.style.get(.button_color), 200, .init(r.x, r.y + size.h + pad, r.w, 2 * line));
        c.color = w.style.get(.label_color);
        const y = r.y + size.h + pad;
        c.fillRect(.init(r.x + pad, y, long, line));
        for ([_]i32{ r.x + pad, r.x + pad + long - line }) |x| c.fillRect(.init(x, y - 2 * line, line, 2 * line));
        free = .init(r.right() + pad, g.view.y, @max(0, g.view.right() - r.right() - pad), g.view.h);
    }
    const credit = if (v.source) |s| s.credit else return;
    if (credit.len == 0 or free.isEmpty()) return;
    const size = try textSize(w, credit);
    const wide = @min(free.w, size.w + 2 * pad);
    try drawNote(w, c, credit, .init(free.right() - wide, free.bottom() - size.h, wide, size.h), 200);
}

/// The largest one of 1, 2, 5, 10, 20 and so on that is not longer.
fn roundLength(most: f64) f64 {
    const ten = std.math.pow(f64, 10, @floor(@log10(most)));
    // The power may not be exact.
    const times: f64 = if (5 <= most / ten) 5 else if (2 <= most / ten) 2 else 1;
    return times * ten;
}

fn writeLength(buffer: *[32]u8, meters: f64) []const u8 {
    if (1000 <= @round(meters)) return std.fmt.bufPrint(buffer, "{d:.0} km", .{meters / 1000}) catch unreachable;
    if (1 <= meters + 0.01) return std.fmt.bufPrint(buffer, "{d:.0} m", .{meters}) catch unreachable;
    return std.fmt.bufPrint(buffer, "{d:.0} cm", .{meters * 100}) catch unreachable;
}
