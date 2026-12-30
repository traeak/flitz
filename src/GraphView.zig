// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Boxes with inputs and outputs, and lines between them, such as filters that work on a picture one after the other. The user moves
//! the boxes, and drags from an output to an input to connect them. The program keeps all of it, and this asks for what it shows.

const std = @import("std");
const app = @import("app.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const PointInput = @import("PointInput.zig");
const ScrollArea = @import("ScrollArea.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const GraphView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_down.symbol };

/// All of this only has to be valid until the next one is asked for. There are no @ codes in the texts.
pub const Node = struct {
    name: []const u8 = "",
    /// Of its upper left corner, from 0 on. This is in pixels for text of the normal size, and grows with the text.
    x: i32,
    y: i32,
    /// The names of what is at its left side and at its right side.
    inputs: []const []const u8 = &.{},
    outputs: []const []const u8 = &.{},
    /// Behind the name.
    color: ?Color = null,
    tooltip: []const u8 = "",
};

/// From an output of a node to an input.
pub const Link = struct {
    from: usize,
    output: usize = 0,
    to: usize,
    input: usize = 0,
};

/// Nodes and links are known by their numbers. The user cannot do what has no function here.
pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        count: *const fn (*anyopaque) usize,
        /// Those that come later are on top of the others.
        node: *const fn (*anyopaque, usize) Error!Node,
        linkCount: *const fn (*anyopaque) usize,
        link: *const fn (*anyopaque, usize) Link,

        /// The user moves a node. This is called often.
        move: ?*const fn (*anyopaque, usize, x: i32, y: i32) void = null,
        /// If this link would make sense. It is asked while the user drags. Without it all between different nodes do.
        allows: ?*const fn (*anyopaque, Link) bool = null,
        /// An input may have several links. If the program wants only one this has to remove the others.
        connect: ?*const fn (*anyopaque, Link) Error!void = null,
        /// Removes a link.
        disconnect: ?*const fn (*anyopaque, usize) Error!void = null,
        /// Removes a node, and its links.
        remove: ?*const fn (*anyopaque, usize) Error!void = null,
    };
};

pub const Selected = union(enum) { node: usize, link: usize };

pub const Reason = enum {
    /// Something else is selected, or nothing.
    selected,
    /// A node is elsewhere. This comes when the mouse button goes up.
    moved,
    /// There is another link than before.
    connected,
    /// A link is gone.
    disconnected,
    /// A node is gone.
    removed,
    /// A double click on a node, or the enter key if when.enter_key is set.
    activated,
};

pub const Port = struct { node: usize, index: usize, is_output: bool };

/// Where a node is, in pixels from the start of the content.
const Box = struct { rect: Rectangle, inputs: usize, outputs: usize };

const Hold = union(enum) {
    /// "held" is where in the box the mouse is. The rest is as in Node.
    node: struct { index: usize, held: [2]i32, old: [2]i32, now: [2]i32 },
    /// "fixed" is the end that stays, and the other one is at the mouse. "was" is the link if there is one already.
    link: struct { fixed: Port, target: ?Port = null, mouse: [2]i32 = .{ 0, 0 }, was: ?struct { index: usize, link: Link } = null },
    /// The content is moved. Where the mouse and the content were.
    pan: struct { mouse: [2]i32, area: [2]i32 },
};

const Sizes = struct { line: i32, pad: i32, port: i32, margin: i32 };

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// Change it with select().
selected: ?Selected = null,
/// Why it called back.
reason: Reason = .selected,
area: ScrollArea,
nodes: std.ArrayList(Box) = .empty,
/// What "nodes" was measured with. Null if it has to be done again.
measured: ?struct { font: @import("fonts.zig").Font, size: f32, room: i32 } = null,
/// Of all nodes. It does not become smaller while the mouse holds something, or that would move away from the mouse.
extent: Widget.Size = .{ .w = 0, .h = 0 },
/// While the mouse button is down.
hold: ?Hold = null,
/// It is not only a click.
has_moved: bool = false,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for what the user does, see "reason".
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*GraphView {
    const v = try app.gpa.create(GraphView);
    v.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try v.area.init(&v.group);
    try parent.add(w);
    return v;
}

fn from(w: *Widget) *GraphView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.group.deinit();
    v.nodes.deinit(app.gpa);
    app.gpa.destroy(v);
}

// Items

/// The context has to live as long as the widget, or until there is another one.
pub fn setSource(v: *GraphView, source: ?Source) void {
    v.source = source;
    v.selected = null;
    v.itemsChanged();
}

/// Call this when the program has changed anything. What the user holds with the mouse is let go.
pub fn itemsChanged(v: *GraphView) void {
    v.endHold();
    v.measured = null;
    // They may not exist any more.
    v.nodes.clearRetainingCapacity();
    if (v.selected) |s| {
        const n, const i = if (v.source) |from_| switch (s) {
            .node => |i| .{ from_.vtable.count(from_.context), i },
            .link => |i| .{ from_.vtable.linkCount(from_.context), i },
        } else .{ 0, 0 };
        if (n <= i) v.selected = null;
    }
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Does not call back.
pub fn select(v: *GraphView, to: ?Selected) void {
    if (std.meta.eql(to, v.selected)) return;
    v.selected = to;
    v.group.widget.redraw();
}

/// Scrolls until this node is seen.
pub fn reveal(v: *GraphView, node: usize) Error!void {
    const w = &v.group.widget;
    if (v.measured == null or w.layout_damage.any()) try w.layout();
    if (v.nodes.items.len <= node) return;
    v.area.reveal(v.nodes.items[node].rect.inset(-w.scaled(8)));
}

/// This may call back, so do nothing after it.
fn tell(v: *GraphView, reason: Reason) void {
    v.reason = reason;
    if (reason == .selected) v.group.widget.tellChange() else v.group.widget.doCallback();
}

// Places

fn sizesNow(w: *const Widget) Error!Sizes {
    const m = try app.fonts.metrics(w.style.get(.text_font), w.style.get(.text_size));
    return .{
        .line = @as(i32, @intFromFloat(@ceil(m.ascent + m.descent))) + w.scaled(4),
        .pad = w.scaled(8),
        .port = w.scaled(4),
        .margin = w.scaled(16),
    };
}

fn measure(w: *const Widget) Error!Widget.Size {
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{ .w = w.scaled(320) + 1000 - inside.w, .h = w.scaled(200) + 1000 - inside.h };
}

/// From pixels to what a Node has.
fn unscaled(w: *const Widget, pixels: i32) i32 {
    return @intFromFloat(@round(@as(f32, @floatFromInt(pixels)) / w.style.get(.label_size) * Style.normal_size));
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    const s = try sizesNow(w);
    a.setLine(s.line);
    const now: @TypeOf(v.measured) = .{ .font = w.style.get(.text_font), .size = w.style.get(.text_size), .room = w.scaled(1000) };
    if (!std.meta.eql(v.measured, now)) {
        try v.measureNodes(s);
        v.measured = now;
    }
    var size: Widget.Size = if (v.hold == null) .{ .w = 0, .h = 0 } else v.extent;
    for (v.nodes.items) |b| size = .{ .w = @max(size.w, b.rect.right() + s.margin), .h = @max(size.h, b.rect.bottom() + s.margin) };
    v.extent = size;
    a.arrange(w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h)), size);
    try v.group.layoutChildren();
}

fn measureNodes(v: *GraphView, s: Sizes) Error!void {
    const w = &v.group.widget;
    v.nodes.clearRetainingCapacity();
    const source = v.source orelse return;
    const n = source.vtable.count(source.context);
    try v.nodes.ensureTotalCapacity(app.gpa, n);
    for (0..n) |i| {
        const node = try source.vtable.node(source.context, i);
        var wide = try textWidth(w, node.name);
        const rows = @max(node.inputs.len, node.outputs.len);
        for (0..rows) |k| {
            var both: i32 = 0;
            if (k < node.inputs.len) both += try textWidth(w, node.inputs[k]);
            if (k < node.outputs.len) both += try textWidth(w, node.outputs[k]);
            if (k < node.inputs.len and k < node.outputs.len) both += 2 * s.pad;
            wide = @max(wide, both);
        }
        const height = s.line * @as(i32, @intCast(rows + 1)) + if (rows == 0) 0 else @divTrunc(s.pad, 2);
        v.nodes.appendAssumeCapacity(.{
            .rect = .init(@max(0, w.scaled(node.x)), @max(0, w.scaled(node.y)), wide + 2 * s.pad, height),
            .inputs = node.inputs.len,
            .outputs = node.outputs.len,
        });
    }
}

fn textWidth(w: *const Widget, text: []const u8) Error!i32 {
    return @intFromFloat(@ceil(try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), text)));
}

/// The start of the content in the widget.
fn origin(v: *const GraphView) [2]i32 {
    return .{ v.area.view.x - v.area.x, v.area.view.y - v.area.y };
}

/// Where a node is in the widget.
pub fn placeOf(v: *const GraphView, node: usize) Rectangle {
    const o = v.origin();
    return v.nodes.items[node].rect.moved(o[0], o[1]);
}

/// Where the middle of an input or output is in the widget. Null if there is none.
pub fn portAt(v: *const GraphView, p: Port) Error!?[2]i32 {
    if (v.nodes.items.len <= p.node) return null;
    const b = v.nodes.items[p.node];
    if ((if (p.is_output) b.outputs else b.inputs) <= p.index) return null;
    const s = try sizesNow(&v.group.widget);
    const r = v.placeOf(p.node);
    return .{ if (p.is_output) r.right() - 1 else r.x, r.y + s.line * @as(i32, @intCast(p.index + 1)) + @divTrunc(s.line, 2) };
}

const Curve = [4][2]f32;

fn curveOf(v: *const GraphView, link: Link) Error!?Curve {
    const a = try v.portAt(.{ .node = link.from, .index = link.output, .is_output = true }) orelse return null;
    const b = try v.portAt(.{ .node = link.to, .index = link.input, .is_output = false }) orelse return null;
    return curveFrom(&v.group.widget, a, b);
}

/// It leaves to the right, and arrives from the left.
fn curveFrom(w: *const Widget, a: [2]i32, b: [2]i32) Curve {
    const x0 = @as(f32, @floatFromInt(a[0])) + 0.5;
    const y0 = @as(f32, @floatFromInt(a[1])) + 0.5;
    const x1 = @as(f32, @floatFromInt(b[0])) + 0.5;
    const y1 = @as(f32, @floatFromInt(b[1])) + 0.5;
    const out = @max(@abs(x1 - x0) / 2, @as(f32, @floatFromInt(w.scaled(30))));
    return .{ .{ x0, y0 }, .{ x0 + out, y0 }, .{ x1 - out, y1 }, .{ x1, y1 } };
}

/// The i-th of the nodes, beginning with the topmost. That is the one that is selected.
fn fromTop(v: *const GraphView, i: usize) usize {
    const last = v.nodes.items.len - 1;
    const first = if (v.selected) |s| switch (s) {
        .node => |n| n,
        .link => last,
    } else last;
    if (i == 0) return first;
    return if (last - i < first) last - i else last + 1 - i;
}

/// Topmost first, as a node hides the ports of those below it.
fn thingAt(v: *const GraphView, x: i32, y: i32) Error!?union(enum) { node: usize, port: Port } {
    const near = v.group.widget.scaled(7);
    for (0..v.nodes.items.len) |i| {
        const n = v.fromTop(i);
        const r = v.placeOf(n);
        if (!r.inset(-near).contains(x, y)) continue;
        const b = v.nodes.items[n];
        for ([_]bool{ false, true }) |is_output| for (0..if (is_output) b.outputs else b.inputs) |k| {
            const p: Port = .{ .node = n, .index = k, .is_output = is_output };
            const at = (try v.portAt(p)).?;
            if (@abs(at[0] - x) <= near and @abs(at[1] - y) <= near) return .{ .port = p };
        };
        if (r.contains(x, y)) return .{ .node = n };
    }
    return null;
}

fn linkAt(v: *const GraphView, x: i32, y: i32) Error!?usize {
    const s = v.source orelse return null;
    const near: f32 = @floatFromInt(v.group.widget.scaled(5));
    const px = @as(f32, @floatFromInt(x)) + 0.5;
    const py = @as(f32, @floatFromInt(y)) + 0.5;
    var i = s.vtable.linkCount(s.context);
    while (0 < i) {
        i -= 1;
        const k = try v.curveOf(s.vtable.link(s.context, i)) orelse continue;
        var last = k[0];
        for (1..33) |step| {
            const next = pointOf(k, @as(f32, @floatFromInt(step)) / 32);
            if (distance(last, next, px, py) <= near) return i;
            last = next;
        }
    }
    return null;
}

fn pointOf(k: Curve, t: f32) [2]f32 {
    const s = 1 - t;
    var p: [2]f32 = undefined;
    for (&p, k[0], k[1], k[2], k[3]) |*to, a, b, c, d| to.* = s * s * s * a + 3 * s * s * t * b + 3 * s * t * t * c + t * t * t * d;
    return p;
}

/// From a point to a piece of a line.
fn distance(a: [2]f32, b: [2]f32, x: f32, y: f32) f32 {
    const dx = b[0] - a[0];
    const dy = b[1] - a[1];
    const length = dx * dx + dy * dy;
    const t = if (length == 0) 0 else std.math.clamp(((x - a[0]) * dx + (y - a[1]) * dy) / length, 0, 1);
    return std.math.hypot(a[0] + t * dx - x, a[1] + t * dy - y);
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn handleEvent(v: *GraphView, e: Event) Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            return true;
        },
        .focus_change => return true,
        .enter, .move => {
            if (a.send(e)) return true;
            try v.showTooltip();
            return Widget.handleDefault(w, e);
        },
        .mouse_wheel => return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (!Widget.eventInside(a.view)) return a.send(e);
            if (app.current.button != .left and app.current.button != .middle) return false;
            try v.pushed();
            return true;
        },
        .drag => {
            if (v.hold == null or (app.current.is_click and !v.has_moved)) return true;
            v.has_moved = true;
            try v.follow();
            return true;
        },
        // Goes on at the edge.
        .timeout => {
            if (v.hold == null or !w.isPushed()) return true;
            const by = v.pastEdge();
            // Faster if it is farther away.
            a.scrollBy(@floatFromInt(std.math.clamp(by[0], -40, 40)), @floatFromInt(std.math.clamp(by[1], -40, 40)));
            try v.follow();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            try v.released();
            return true;
        },
        .cancel => {
            const h = v.hold orelse return false;
            v.endHold();
            switch (h) {
                .node => |n| v.moveNode(n.index, n.old),
                .pan => |p| a.scrollTo(p.area[0], p.area[1]),
                .link => {},
            }
            return true;
        },
        .hide => {
            v.endHold();
            return Group.handleWidget(w, e);
        },
        .key => return v.handleKey(),
        else => return Widget.handleDefault(w, e),
    }
}

/// This may call back, so do nothing after it.
fn pushed(v: *GraphView) Error!void {
    const w = &v.group.widget;
    const a = &v.area;
    v.endHold();
    if (w.layout_damage.any()) try w.layout();
    const x = app.current.x;
    const y = app.current.y;
    const pan: Hold = .{ .pan = .{ .mouse = .{ x, y }, .area = .{ a.x, a.y } } };
    if (app.current.button == .middle) {
        v.hold = pan;
        return;
    }
    const s = v.source orelse return;
    var to: ?Selected = null;
    if (try v.thingAt(x, y)) |thing| {
        const index = switch (thing) {
            .node => |n| n,
            .port => |p| p.node,
        };
        if (thing == .port and s.vtable.connect != null) {
            v.hold = .{ .link = v.takeLink(s, thing.port) };
        } else if (s.vtable.move != null) {
            const node = try s.vtable.node(s.context, index);
            const r = v.placeOf(index);
            const at: [2]i32 = .{ node.x, node.y };
            v.hold = .{ .node = .{ .index = index, .held = .{ x - r.x, y - r.y }, .old = at, .now = at } };
        }
        to = .{ .node = index };
    } else if (try v.linkAt(x, y)) |i| {
        to = .{ .link = i };
    } else v.hold = pan;
    if (std.meta.eql(to, v.selected)) return;
    // Two clicks on different ones are no double click.
    app.current.clicks = 0;
    v.select(to);
    v.tell(.selected);
}

/// A new link, or the last one of an input that has some.
fn takeLink(_: *const GraphView, s: Source, p: Port) @FieldType(Hold, "link") {
    if (!p.is_output and s.vtable.disconnect != null) {
        var i = s.vtable.linkCount(s.context);
        while (0 < i) {
            i -= 1;
            const link = s.vtable.link(s.context, i);
            if (link.to == p.node and link.input == p.index)
                return .{ .fixed = .{ .node = link.from, .index = link.output, .is_output = true }, .was = .{ .index = i, .link = link } };
        }
    }
    return .{ .fixed = p };
}

fn endHold(v: *GraphView) void {
    if (v.hold == null) return;
    v.hold = null;
    v.has_moved = false;
    v.group.widget.removeTimeout();
    // The content may become smaller now.
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// How far the mouse is out of the view.
fn pastEdge(v: *const GraphView) [2]i32 {
    const r = v.area.view;
    const x = app.current.x - r.x;
    const y = app.current.y - r.y;
    return .{ x - std.math.clamp(x, 0, @max(0, r.w - 1)), y - std.math.clamp(y, 0, @max(0, r.h - 1)) };
}

/// The mouse is elsewhere, or the content has been scrolled below it.
fn follow(v: *GraphView) Error!void {
    const w = &v.group.widget;
    const a = &v.area;
    if (w.layout_damage.any()) try w.layout();
    const x = app.current.x;
    const y = app.current.y;
    const o = v.origin();
    const past = v.pastEdge();
    switch (v.hold orelse return) {
        .pan => |p| {
            a.scrollTo(
                std.math.clamp(p.area[0] + p.mouse[0] - x, 0, a.content.w - a.view.w),
                std.math.clamp(p.area[1] + p.mouse[1] - y, 0, a.content.h - a.view.h),
            );
            return;
        },
        .node => |n| {
            // It stays in view if the mouse goes out of that.
            const to: [2]i32 = .{ @max(0, unscaled(w, x - past[0] - n.held[0] - o[0])), @max(0, unscaled(w, y - past[1] - n.held[1] - o[1])) };
            v.moveNode(n.index, to);
            // If that has called itemsChanged() it is not held any more.
            if (v.hold) |*h| h.node.now = to else return;
        },
        .link => |k| {
            const target = try v.targetAtMouse(k.fixed);
            const link = &v.hold.?.link;
            link.target = target;
            link.mouse = .{ x, y };
            w.redraw();
        },
    }
    if ((past[0] != 0 or past[1] != 0) and !w.hasTimeout()) try w.addTimeout(0.05);
}

fn moveNode(v: *GraphView, i: usize, to: [2]i32) void {
    const w = &v.group.widget;
    const s = v.source orelse return;
    if (v.nodes.items.len <= i) return;
    const r = &v.nodes.items[i].rect;
    const new: Rectangle = .init(w.scaled(to[0]), w.scaled(to[1]), r.w, r.h);
    if (new.eql(r.*)) return;
    r.* = new;
    w.relayout();
    w.redraw();
    s.vtable.move.?(s.context, i, to[0], to[1]);
}

fn linkOf(a: Port, b: Port) ?Link {
    if (a.is_output == b.is_output) return null;
    const out, const in = if (a.is_output) .{ a, b } else .{ b, a };
    return .{ .from = out.node, .output = out.index, .to = in.node, .input = in.index };
}

/// An input or output there that can be connected with this one.
fn targetAtMouse(v: *const GraphView, fixed: Port) Error!?Port {
    const s = v.source orelse return null;
    if (!v.area.view.contains(app.current.x, app.current.y)) return null;
    const thing = try v.thingAt(app.current.x, app.current.y) orelse return null;
    if (thing != .port) return null;
    const link = linkOf(fixed, thing.port) orelse return null;
    const is_allowed = if (s.vtable.allows) |allows| allows(s.context, link) else link.from != link.to;
    return if (is_allowed) thing.port else null;
}

/// This may call back, so do nothing after it.
fn released(v: *GraphView) Error!void {
    const s = v.source orelse return v.endHold();
    const h = v.hold;
    const has_moved = v.has_moved;
    v.endHold();
    if (!has_moved) {
        const is_node = if (v.selected) |to| to == .node else false;
        if (is_node and app.current.button == .left and app.current.is_click and app.current.clicks == 1) v.tell(.activated);
        return;
    }
    switch (h.?) {
        .pan => {},
        .node => |n| if (!std.meta.eql(n.old, n.now)) v.tell(.moved),
        .link => |k| {
            const new = if (k.target) |t| linkOf(k.fixed, t) else null;
            if (new) |link| {
                // It may be there already, also as the one that was taken.
                for (0..s.vtable.linkCount(s.context)) |i| if (std.meta.eql(s.vtable.link(s.context, i), link)) return;
            } else if (k.was == null) return else if (try v.thingAt(app.current.x, app.current.y)) |thing| {
                // On something that does not take it.
                if (thing == .port) return;
            }
            if (k.was) |was| try s.vtable.disconnect.?(s.context, was.index);
            if (new) |link| try s.vtable.connect.?(s.context, link);
            v.itemsChanged();
            v.tell(if (new == null) .disconnected else .connected);
        },
    }
}

/// This may call back, so do nothing after it.
fn handleKey(v: *GraphView) Error!bool {
    const w = &v.group.widget;
    const m = app.current.modifiers;
    if (m.alt or m.meta or m.shift) return false;
    const s = v.source orelse return false;
    if (v.hold != null) return true;
    if (w.layout_damage.any()) try w.layout();
    const here: ?usize = if (v.selected) |to| switch (to) {
        .node => |i| if (i < v.nodes.items.len) i else null,
        .link => null,
    } else null;
    // It is not mirrored, so these are the directions on the screen.
    const direction: [2]i32 = switch (app.current.key) {
        .left => .{ -1, 0 },
        .right => .{ 1, 0 },
        .up => .{ 0, -1 },
        .down => .{ 0, 1 },
        .enter, .keypad_enter => {
            if (here == null or m.ctrl or !w.when.enter_key) return false;
            v.tell(.activated);
            return true;
        },
        .delete, .backspace => {
            if (m.ctrl) return false;
            switch (v.selected orelse return false) {
                .node => |i| try (s.vtable.remove orelse return false)(s.context, i),
                .link => |i| try (s.vtable.disconnect orelse return false)(s.context, i),
            }
            const reason: Reason = if (v.selected.? == .node) .removed else .disconnected;
            v.selected = null;
            v.itemsChanged();
            v.tell(reason);
            return true;
        },
        else => return false,
    };
    if (m.ctrl) {
        const i = here orelse return true;
        if (s.vtable.move == null) return true;
        const node = try s.vtable.node(s.context, i);
        const to: [2]i32 = .{ @max(0, node.x + 10 * direction[0]), @max(0, node.y + 10 * direction[1]) };
        if (to[0] == node.x and to[1] == node.y) return true;
        v.moveNode(i, to);
        try v.reveal(i);
        v.tell(.moved);
        return true;
    }
    const to = v.nextTo(here, direction) orelse return true;
    v.select(.{ .node = to });
    try v.reveal(to);
    v.tell(.selected);
    return true;
}

/// The nearest one that way. The first one if there is none to begin at.
fn nextTo(v: *const GraphView, start: ?usize, direction: [2]i32) ?usize {
    const all = v.nodes.items;
    if (all.len == 0) return null;
    const a = all[start orelse return 0].rect;
    var best: ?usize = null;
    var least: i32 = std.math.maxInt(i32);
    for (all, 0..) |b, i| {
        const dx = b.rect.centerX() - a.centerX();
        const dy = b.rect.centerY() - a.centerY();
        const away = dx * direction[0] + dy * direction[1];
        const aside: i32 = @intCast(@abs(dx * direction[1] + dy * direction[0]));
        // Others are more to the side than that way.
        if (away <= 0 or 2 * away < aside) continue;
        if (away + aside < least) {
            least = away + aside;
            best = i;
        }
    }
    return best;
}

fn showTooltip(v: *GraphView) Error!void {
    const w = &v.group.widget;
    if (v.source) |s| if (Widget.eventInside(v.area.view)) if (try v.thingAt(app.current.x, app.current.y)) |thing| if (thing == .node) {
        const node = try s.vtable.node(s.context, thing.node);
        if (0 < node.tooltip.len) return Tooltip.enter(w, v.placeOf(thing.node), node.tooltip);
    };
    Tooltip.enter(w, .{}, "");
}

// Drawing

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    const own = w.damage.own();
    if (own) {
        try w.drawBox(c);
        try c.pushClip(v.area.view);
        defer c.popClip();
        try v.drawAll(c);
    }
    try v.area.draw(c, own);
}

fn drawAll(v: *GraphView, c: *Canvas) Error!void {
    const w = &v.group.widget;
    c.setStyle(w.style, w.flags);
    c.font = w.style.get(.text_font);
    c.size = w.style.get(.text_size);
    const back = w.style.get(.color);
    c.color = back;
    c.fillRect(v.area.view);
    const s = v.source orelse return;
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const ink = w.style.get(.text_color).lerp(back, fades);
    const strong = w.style.get(.selection_color).lerp(back, if (w.isFocused()) fades else 0.4);
    const held = if (v.hold != null and v.hold.? == .link and v.has_moved) v.hold.?.link else null;

    const old = c.line;
    defer c.line = old;
    for (0..s.vtable.linkCount(s.context)) |i| {
        // This one is at the mouse.
        if (held) |k| if (k.was) |was| if (was.index == i) continue;
        const k = try v.curveOf(s.vtable.link(s.context, i)) orelse continue;
        const is_selected = std.meta.eql(v.selected, Selected{ .link = i });
        try drawCurve(w, c, k, if (is_selected) strong else ink.lerp(back, 0.35), is_selected);
    }
    c.line = old;

    const sizes = try sizesNow(w);
    var n = v.nodes.items.len;
    while (0 < n) {
        n -= 1;
        const i = v.fromTop(n);
        // With its ports, and the line around it.
        if (v.placeOf(i).inset(-2 * sizes.port).intersect(v.area.view).isEmpty()) continue;
        try v.drawNode(c, i, try s.vtable.node(s.context, i), sizes, ink, strong, fades);
    }
    const k = held orelse return;
    const fixed = try v.portAt(k.fixed) orelse return;
    const end = (if (k.target) |t| try v.portAt(t) else null) orelse k.mouse;
    try drawCurve(w, c, if (k.fixed.is_output) curveFrom(w, fixed, end) else curveFrom(w, end, fixed), strong, true);
    c.line = old;
    if (k.target != null) try PointInput.drawDot(w, c, end, sizes.port + w.scaled(2), true, strong);
}

fn drawCurve(w: *const Widget, c: *Canvas, k: Curve, color: Color, is_strong: bool) Error!void {
    c.line = .{ .width = @floatFromInt(w.scaled(if (is_strong) 3 else 2)), .join = .round };
    c.color = color;
    try c.addCurve(k);
    try c.strokePath();
}

test fromTop {
    var v: GraphView = undefined;
    v.nodes = .empty;
    defer v.nodes.deinit(std.testing.allocator);
    try v.nodes.appendNTimes(std.testing.allocator, undefined, 3);
    for ([_]?Selected{ null, .{ .link = 0 }, .{ .node = 0 }, .{ .node = 1 }, .{ .node = 2 } }, [_][3]usize{ .{ 2, 1, 0 }, .{ 2, 1, 0 }, .{ 0, 2, 1 }, .{ 1, 2, 0 }, .{ 2, 1, 0 } }) |selected, wanted| {
        v.selected = selected;
        for (wanted, 0..) |n, i| try std.testing.expectEqual(n, v.fromTop(i));
    }
}

fn drawNode(v: *GraphView, c: *Canvas, i: usize, node: Node, s: Sizes, ink: Color, strong: Color, fades: f32) Error!void {
    const w = &v.group.widget;
    const back = w.style.get(.color);
    const r = v.placeOf(i);
    const ascent = @ceil((try app.fonts.metrics(c.font, c.size)).ascent) + @as(f32, @floatFromInt(@divTrunc(w.scaled(4), 2)));
    const is_selected = std.meta.eql(v.selected, Selected{ .node = i });
    c.color = back.lerp(w.style.get(.text_color), 0.05);
    c.fillRect(r);
    const color = (node.color orelse w.style.get(.button_color)).lerp(back, fades);
    c.color = color;
    c.fillRect(.init(r.x, r.y, r.w, s.line));
    c.color = Color.black.contrast(color).lerp(color, fades);
    try c.drawTextLine(node.name, @floatFromInt(r.x + s.pad), @as(f32, @floatFromInt(r.y)) + ascent);
    c.color = if (is_selected) strong else ink.lerp(back, 0.35);
    // Outwards, so that nothing in it is covered.
    for (0..if (is_selected) @intCast(w.scaled(2)) else 1) |k| c.strokeRect(r.inset(-@as(i32, @intCast(k))));
    for ([_]bool{ false, true }, [_][]const []const u8{ node.inputs, node.outputs }) |is_output, names| for (names, 0..) |name, k| {
        // The program may have more of them now than it has told.
        const at = try v.portAt(.{ .node = i, .index = k, .is_output = is_output }) orelse break;
        const base = @as(f32, @floatFromInt(at[1] - @divTrunc(s.line, 2))) + ascent;
        c.color = ink;
        try c.drawTextLine(name, @floatFromInt(if (is_output) r.right() - s.pad - try textWidth(w, name) else r.x + s.pad), base);
        try PointInput.drawDot(w, c, at, s.port, true, ink);
    };
}
