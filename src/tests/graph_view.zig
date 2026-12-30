// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Boxes that are connected with lines.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const wheel = helpers.wheel;
const GraphView = flitz.GraphView;
const Link = GraphView.Link;

/// Three nodes with two inputs and one output each.
const Graph = struct {
    at: [3][2]i32 = .{ .{ 20, 20 }, .{ 200, 20 }, .{ 200, 140 } },
    count: usize = 3,
    links: std.ArrayList(Link) = .empty,
    moves: u32 = 0,
    view: *GraphView = undefined,
    changes_when_moved: bool = false,
    seen: u8 = 0,

    const all: GraphView.Source.VTable = .{ .count = countOf, .node = node, .linkCount = linkCount, .link = link, .move = move, .connect = connect, .disconnect = disconnect, .remove = remove };
    const plain: GraphView.Source.VTable = .{ .count = countOf, .node = node, .linkCount = linkCount, .link = link };

    fn of(context: *anyopaque) *Graph {
        return @ptrCast(@alignCast(context));
    }
    fn countOf(context: *anyopaque) usize {
        return of(context).count;
    }
    fn node(context: *anyopaque, i: usize) flitz.Widget.Error!GraphView.Node {
        const g = of(context);
        g.seen |= @as(u8, 1) << @intCast(i);
        return .{ .name = "Name", .x = g.at[i][0], .y = g.at[i][1], .inputs = &.{ "a", "b" }, .outputs = &.{"out"}, .color = .rgb(200, 0, 0), .tooltip = if (i == 1) "Hint" else "" };
    }
    fn linkCount(context: *anyopaque) usize {
        return of(context).links.items.len;
    }
    fn link(context: *anyopaque, i: usize) Link {
        return of(context).links.items[i];
    }
    fn move(context: *anyopaque, i: usize, x: i32, y: i32) void {
        const g = of(context);
        g.at[i] = .{ x, y };
        g.moves += 1;
        if (g.changes_when_moved) g.view.itemsChanged();
    }
    fn connect(context: *anyopaque, new: Link) flitz.Widget.Error!void {
        try of(context).links.append(testing.allocator, new);
    }
    fn disconnect(context: *anyopaque, i: usize) flitz.Widget.Error!void {
        _ = of(context).links.orderedRemove(i);
    }
    /// Only the last one.
    fn remove(context: *anyopaque, _: usize) flitz.Widget.Error!void {
        of(context).count -= 1;
    }
    /// Only to the first input.
    fn onlyFirst(_: *anyopaque, l: Link) bool {
        return l.input == 0;
    }
};

var reasons: std.EnumArray(GraphView.Reason, u32) = .initFill(0);
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *GraphView = @ptrCast(@alignCast(data.?));
    reasons.getPtr(v.reason).* += 1;
}

const GraphTest = struct {
    s: Setup,
    window: *flitz.Window,
    v: *GraphView,
    g: Graph,

    /// The view is 400 pixels wide and 300 high, and all is seen.
    fn begin(x: *GraphTest) !void {
        try x.s.start();
        x.g = .{};
        x.window = try .create(600, 500, "test");
        x.v = try .create(&x.window.group, .{}, "");
        x.g.view = x.v;
        const free = x.v.group.widget.style.get(.box).inset(.{}, .sized(1000, 1000));
        x.v.group.widget.resize(.init(50, 40, 400 + 1000 - free.w, 300 + 1000 - free.h));
        try x.g.links.append(testing.allocator, .{ .from = 0, .to = 1 });
        x.v.setSource(.{ .context = &x.g, .vtable = &Graph.all });
        x.v.group.widget.setCallback(note, x.v);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.v.group.widget.takeFocus();
        try app.check();
        reasons = .initFill(0);
    }
    fn end(x: *GraphTest) void {
        x.g.links.deinit(testing.allocator);
        x.window.destroy();
        flitz.deinit();
    }
    fn port(x: *GraphTest, node: usize, index: usize, is_output: bool) ![2]i32 {
        const at = (try x.v.portAt(.{ .node = node, .index = index, .is_output = is_output })).?;
        return .{ 50 + at[0], 40 + at[1] };
    }
    /// In its name.
    fn title(x: *GraphTest, node: usize) [2]i32 {
        const r = x.v.placeOf(node);
        return .{ 50 + r.centerX(), 40 + r.y + 6 };
    }
    fn push(x: *GraphTest, p: [2]i32, down: bool) !void {
        try mouse(&x.s, x.window, p[0], p[1], down);
    }
    fn move(x: *GraphTest, p: [2]i32) !void {
        try moveTo(&x.s, x.window, p[0], p[1]);
    }
    /// Drags without a release.
    fn pull(x: *GraphTest, a: [2]i32, b: [2]i32) !void {
        try x.move(.{ 0, 0 });
        try x.push(a, true);
        try x.move(.{ @divTrunc(a[0] + b[0], 2), @divTrunc(a[1] + b[1], 2) });
        try x.move(b);
    }
    fn click(x: *GraphTest, p: [2]i32) !void {
        try single(&x.s, x.window, p[0], p[1], .{});
    }
    fn expectLinks(x: *GraphTest, links: []const Link) !void {
        try testing.expectEqualSlices(Link, links, x.g.links.items);
    }
    fn expectReasons(x: *GraphTest, wanted: std.enums.EnumFieldStruct(GraphView.Reason, u32, 0)) !void {
        _ = x;
        try expectEqual(std.EnumArray(GraphView.Reason, u32).initDefault(0, wanted), reasons);
        reasons = .initFill(0);
    }
};

test "moving nodes" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const v = x.v;
    const p = x.title(1);
    try x.pull(p, .{ p[0] + 30, p[1] + 14 });
    try expectEqual([2]i32{ 230, 34 }, x.g.at[1]);
    try expectEqual(GraphView.Selected{ .node = 1 }, v.selected);
    try x.expectReasons(.{ .selected = 1 });
    try x.push(.{ p[0] + 30, p[1] + 14 }, false);
    try x.expectReasons(.{ .moved = 1 });
    try app.check();
    try expectEqual(@as(i32, 230), v.nodes.items[1].rect.x);
    // Not to where it could not be seen.
    try x.pull(x.title(0), .{ 52, 42 });
    try x.push(.{ 52, 42 }, false);
    try expectEqual([2]i32{ 0, 0 }, x.g.at[0]);
    // The escape key brings it back.
    reasons = .initFill(0);
    const old = x.g.at[2];
    const q = x.title(2);
    try x.pull(q, .{ q[0] - 50, q[1] - 50 });
    try expect(old[0] != x.g.at[2][0]);
    try press(&x.s, x.window, .escape, "");
    try expectEqual(old, x.g.at[2]);
    try x.push(.{ q[0] - 50, q[1] - 50 }, false);
    try x.expectReasons(.{ .selected = 1 });
    try expect(!v.group.widget.handle(.cancel));
    // Back to where it was is no change.
    try x.pull(q, .{ q[0] + 50, q[1] });
    try x.move(q);
    try x.push(q, false);
    try x.expectReasons(.{});
    // The program may change things in between.
    x.g.changes_when_moved = true;
    try x.pull(q, .{ q[0] + 50, q[1] });
    try expect(v.hold == null);
    try x.push(q, false);
    // It cannot be moved at all.
    v.setSource(.{ .context = &x.g, .vtable = &Graph.plain });
    try app.check();
    const before = x.g.at;
    try x.pull(x.title(1), .{ 300, 300 });
    try x.push(.{ 300, 300 }, false);
    try expectEqual(before, x.g.at);
}

test "small things about nodes" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const v = x.v;
    try expect(try v.portAt(.{ .node = 0, .index = 1, .is_output = false }) != null);
    try expectEqual(null, try v.portAt(.{ .node = 0, .index = 1, .is_output = true }));
    // The hand is not quite still during a click.
    const p = x.title(1);
    try x.push(p, true);
    try x.move(.{ p[0] + 1, p[1] });
    try expectEqual(0, x.g.moves);
    // Not twice to the same place.
    try x.move(.{ p[0] + 10, p[1] });
    try x.move(.{ p[0] + 20, p[1] });
    const moves = x.g.moves;
    try v.group.widget.addTimeout(0);
    try app.check();
    try expect(!v.group.widget.hasTimeout());
    try expectEqual(moves, x.g.moves);
    // Keys wait until the button is up.
    try hold(&x.s, x.window, .left, .{});
    try expectEqual(GraphView.Selected{ .node = 1 }, v.selected);
    try x.push(.{ p[0] + 20, p[1] }, false);
    // No double click: the escape key in between, the middle button, and moving away, if that is not for moving it.
    const q = x.title(1);
    try x.click(q);
    reasons = .initFill(0);
    try x.push(q, true);
    try press(&x.s, x.window, .escape, "");
    try x.push(q, false);
    try x.click(q);
    for ([_]bool{ true, false }) |_| for ([_]bool{ true, false }) |down| {
        try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = q[0], .y = q[1] }, .button = .middle, .down = down, .time_ms = 0 } });
        try app.check();
    };
    v.setSource(.{ .context = &x.g, .vtable = &Graph.plain });
    try app.check();
    try x.click(q);
    try x.push(q, true);
    try x.move(.{ q[0] + 60, q[1] + 60 });
    try x.push(.{ q[0] + 60, q[1] + 60 }, false);
    try expectEqual(0, reasons.get(.activated));
    // What is mostly to the side is not below, and nothing is out of reach at the left or above.
    v.setSource(.{ .context = &x.g, .vtable = &Graph.all });
    x.g.count = 2;
    x.g.at = .{ .{ -30, -5 }, .{ 200, 25 }, .{ 0, 0 } };
    try app.check();
    try expectEqual(0, v.nodes.items[0].rect.x);
    v.select(.{ .node = 0 });
    try hold(&x.s, x.window, .down, .{});
    try expectEqual(GraphView.Selected{ .node = 0 }, v.selected);
    // Moved out of the view it is scrolled to.
    x.g.at[1] = .{ 320, 25 };
    v.itemsChanged();
    v.select(.{ .node = 1 });
    for (0..8) |_| try hold(&x.s, x.window, .right, .{ .ctrl = true });
    try app.check();
    try expectEqual(400, x.g.at[1][0]);
    try expectEqual(v.placeOf(1), v.placeOf(1).intersect(v.area.view));
    // A link does not go to what is hidden by a scrollbar.
    v.area.scrollTo(0, 0);
    x.g.at = .{ .{ 20, 20 }, .{ v.area.view.w + 3, 100 }, .{ 0, 0 } };
    v.itemsChanged();
    try app.check();
    try x.pull(try x.port(0, 0, true), try x.port(1, 0, false));
    try expectEqual(null, v.hold.?.link.target);
    try press(&x.s, x.window, .escape, "");
    try x.push(.{ 0, 0 }, false);
}

test "larger text moves nodes apart" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const w = &x.v.group.widget;
    try w.setStyle(.label_size, 24);
    try w.setStyle(.text_size, 24);
    try app.check();
    try expectEqual(40, x.v.nodes.items[0].rect.x);
    const p = x.title(0);
    try x.pull(p, .{ p[0] + 20, p[1] + 40 });
    try x.push(.{ p[0] + 20, p[1] + 40 }, false);
    try expectEqual([2]i32{ 30, 40 }, x.g.at[0]);
}

test "connecting nodes" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const v = x.v;
    const first: Link = .{ .from = 0, .to = 1 };
    // From an output to an input, and the other way.
    var to = try x.port(2, 1, false);
    try x.pull(try x.port(0, 0, true), .{ to[0] + 4, to[1] - 3 });
    try expectEqual(GraphView.Port{ .node = 2, .index = 1, .is_output = false }, v.hold.?.link.target);
    try x.expectLinks(&.{first});
    try x.push(to, false);
    const second: Link = .{ .from = 0, .to = 2, .input = 1 };
    try x.expectLinks(&.{ first, second });
    try x.expectReasons(.{ .selected = 1, .connected = 1 });
    to = try x.port(1, 0, true);
    try x.pull(try x.port(2, 0, false), to);
    try x.push(to, false);
    const third: Link = .{ .from = 1, .to = 2 };
    try x.expectLinks(&.{ first, second, third });
    try x.expectReasons(.{ .selected = 1, .connected = 1 });
    // Neither the same again, nor two outputs, nor into itself, nor into nothing.
    for ([_][2][2]i32{
        .{ try x.port(0, 0, true), try x.port(1, 0, false) },
        .{ try x.port(0, 0, true), try x.port(1, 0, true) },
        .{ try x.port(0, 0, true), try x.port(0, 0, false) },
        .{ try x.port(0, 0, true), .{ 100, 300 } },
        .{ try x.port(0, 1, false), .{ 100, 300 } },
    }) |pair| {
        try x.pull(pair[0], pair[1]);
        try x.push(pair[1], false);
        try x.expectLinks(&.{ first, second, third });
        try expectEqual(0, reasons.get(.connected) + reasons.get(.disconnected));
    }
    // The link of an input can be taken elsewhere,
    try x.pull(try x.port(1, 0, false), try x.port(1, 1, false));
    try x.push(try x.port(1, 1, false), false);
    const fourth: Link = .{ .from = 0, .to = 1, .input = 1 };
    try x.expectLinks(&.{ second, third, fourth });
    // but not to an output, nor to where it is,
    for ([_][2]i32{ try x.port(2, 0, true), try x.port(1, 1, false) }) |at| {
        try x.pull(try x.port(1, 1, false), .{ 300, 330 });
        try x.move(at);
        try x.push(at, false);
        try x.expectLinks(&.{ second, third, fourth });
    }
    // not if the escape key is pressed,
    try x.pull(try x.port(1, 1, false), .{ 300, 330 });
    try press(&x.s, x.window, .escape, "");
    try x.push(.{ 300, 330 }, false);
    try x.expectLinks(&.{ second, third, fourth });
    // and elsewhere it is gone.
    reasons = .initFill(0);
    try x.pull(try x.port(1, 1, false), .{ 300, 330 });
    try x.push(.{ 300, 330 }, false);
    try x.expectLinks(&.{ second, third });
    try x.expectReasons(.{ .disconnected = 1 });
    // A click does nothing to it.
    try x.click(try x.port(2, 1, false));
    try x.expectLinks(&.{ second, third });
    // The program can say no.
    var picky = Graph.all;
    picky.allows = Graph.onlyFirst;
    v.setSource(.{ .context = &x.g, .vtable = &picky });
    try app.check();
    for ([_]usize{ 1, 0 }) |input| {
        to = try x.port(1, input, false);
        try x.pull(try x.port(2, 0, true), to);
        try x.push(to, false);
        try expectEqual(@as(usize, if (input == 1) 2 else 3), x.g.links.items.len);
    }
}

test "selecting nodes and links" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const v = x.v;
    // In the middle of the link.
    const a = try x.port(0, 0, true);
    const b = try x.port(1, 0, false);
    const middle: [2]i32 = .{ @divTrunc(a[0] + b[0], 2), @divTrunc(a[1] + b[1], 2) };
    try x.click(.{ middle[0], middle[1] + 2 });
    try expectEqual(GraphView.Selected{ .link = 0 }, v.selected);
    try x.click(.{ middle[0], middle[1] + 12 });
    try expectEqual(null, v.selected);
    try x.expectReasons(.{ .selected = 2 });
    // One that is selected is on top.
    x.g.at = .{ .{ 20, 20 }, .{ 40, 30 }, .{ 200, 140 } };
    v.itemsChanged();
    try app.check();
    const r = v.placeOf(0).intersect(v.placeOf(1)).moved(50, 40);
    try x.click(.{ r.centerX(), r.centerY() });
    try expectEqual(GraphView.Selected{ .node = 1 }, v.selected);
    v.select(.{ .node = 0 });
    try x.click(.{ r.centerX(), r.centerY() });
    try expectEqual(GraphView.Selected{ .node = 0 }, v.selected);
    // A double click.
    reasons = .initFill(0);
    const p = x.title(2);
    try x.click(p);
    try x.expectReasons(.{ .selected = 1 });
    for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{ .activated = 1 });
    for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{});
    // One click each on two of them.
    try x.click(p);
    v.select(null);
    for ([_]bool{ true, false }) |down| try x.push(p, down);
    try x.expectReasons(.{ .selected = 1 });
    // Links to what is not there are not shown, and what is selected is forgotten with it.
    x.g.links.items[0] = .{ .from = 0, .to = 7 };
    try x.g.links.append(testing.allocator, .{ .from = 0, .output = 1, .to = 1 });
    v.group.widget.redraw();
    try app.check();
    x.g.count = 2;
    v.itemsChanged();
    try expectEqual(null, v.selected);
    try app.check();
    v.setSource(null);
    try app.check();
    try x.click(p);
}

test "keys for nodes" {
    for ([_]bool{ false, true }) |rtl| {
        var x: GraphTest = undefined;
        try x.begin();
        defer x.end();
        app.setRightToLeft(rtl);
        defer app.setRightToLeft(false);
        const v = x.v;
        for ([_]flitz.event.Key{ .right, .right, .right, .down, .down, .up, .left }, [_]usize{ 0, 1, 1, 2, 2, 1, 0 }) |key, node| {
            try hold(&x.s, x.window, key, .{});
            try expectEqual(GraphView.Selected{ .node = node }, v.selected);
        }
        try x.expectReasons(.{ .selected = 5 });
        try hold(&x.s, x.window, .down, .{ .ctrl = true });
        try hold(&x.s, x.window, .right, .{ .ctrl = true });
        for (0..5) |_| try hold(&x.s, x.window, .up, .{ .ctrl = true });
        try expectEqual([2]i32{ 30, 0 }, x.g.at[0]);
        try x.expectReasons(.{ .moved = 5 });
        try press(&x.s, x.window, .enter, "\r");
        try x.expectReasons(.{});
        v.group.widget.when.enter_key = true;
        try press(&x.s, x.window, .enter, "\r");
        try x.expectReasons(.{ .activated = 1 });
        // Far away it is scrolled to.
        x.g.at[2] = .{ 900, 700 };
        v.itemsChanged();
        v.select(.{ .node = 1 });
        try hold(&x.s, x.window, .down, .{});
        try app.check();
        try expectEqual(GraphView.Selected{ .node = 2 }, v.selected);
        try expectEqual(v.placeOf(2), v.placeOf(2).intersect(v.area.view));
        // Removing.
        try press(&x.s, x.window, .delete, "");
        try expectEqual(2, x.g.count);
        try expectEqual(null, v.selected);
        try press(&x.s, x.window, .delete, "");
        try expectEqual(2, x.g.count);
        v.select(.{ .link = 0 });
        try press(&x.s, x.window, .backspace, "");
        try x.expectLinks(&.{});
        try x.expectReasons(.{ .selected = 1, .removed = 1, .disconnected = 1 });
        v.setSource(.{ .context = &x.g, .vtable = &Graph.plain });
        v.select(.{ .node = 1 });
        try press(&x.s, x.window, .delete, "");
        try hold(&x.s, x.window, .down, .{ .ctrl = true });
        try expectEqual(2, x.g.count);
        try x.expectReasons(.{});
    }
}

test "a graph that is larger than its view" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const v = x.v;
    const a = &v.area;
    x.g.at[2] = .{ 900, 700 };
    v.itemsChanged();
    x.g.seen = 0;
    try app.check();
    try expect(a.vertical_bar.slider.widget.visible() and a.horizontal_bar.slider.widget.visible());
    // Only what is in view is asked for when it is drawn.
    x.g.seen = 0;
    v.group.widget.redraw();
    try app.check();
    try expectEqual(0b011, x.g.seen);
    // The background moves all, also with the middle button.
    try x.pull(.{ 250, 280 }, .{ 200, 250 });
    try expectEqual([2]i32{ 50, 30 }, [2]i32{ a.x, a.y });
    try press(&x.s, x.window, .escape, "");
    try app.check();
    try expectEqual([2]i32{ 0, 0 }, [2]i32{ a.x, a.y });
    try x.push(.{ 200, 250 }, false);
    const p = x.title(0);
    try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = p[0], .y = p[1] }, .button = .middle, .down = true, .time_ms = 0 } });
    try x.move(.{ p[0] - 10, p[1] });
    try x.move(.{ p[0] - 20, p[1] + 50 });
    try expectEqual([2]i32{ 20, 0 }, [2]i32{ a.x, a.y });
    try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = p[0] - 20, .y = p[1] + 50 }, .button = .middle, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual([2]i32{ 20, 20 }, x.g.at[0]);
    try expectEqual(null, v.selected);
    try wheel(&x.s, x.window, 200, 250, 1);
    try expect(0 < a.y);
    // At the edge it goes on, and the content becomes larger.
    a.scrollTo(0, 0);
    try app.check();
    const q = x.title(1);
    try x.pull(q, .{ 480, q[1] });
    try expect(v.group.widget.hasTimeout());
    var last = x.g.at[1][0];
    for (0..60) |_| {
        // As if the time had passed.
        v.group.widget.removeTimeout();
        try v.group.widget.addTimeout(0);
        try app.check();
        try expect(last < x.g.at[1][0]);
        last = x.g.at[1][0];
    }
    try expect(900 < last);
    // Where the mouse holds it is still seen.
    try expect(v.placeOf(1).x < a.view.right() and a.view.right() - 60 < v.placeOf(1).x);
    // It does not become smaller until the button is up.
    try x.move(.{ 300, q[1] });
    const wide = v.extent.w;
    try x.move(.{ 100, q[1] });
    try expectEqual(wide, v.extent.w);
    try x.push(.{ 100, q[1] }, false);
    try expect(!v.group.widget.hasTimeout());
    x.g.at[1] = .{ 0, 0 };
    x.g.at[2] = .{ 0, 0 };
    v.itemsChanged();
    try app.check();
    try expect(v.extent.w < 200);
}

test "nodes on the screen" {
    var x: GraphTest = undefined;
    try x.begin();
    defer x.end();
    const v = x.v;
    const Look = struct {
        fn at(k: *GraphTest, p: [2]i32) u32 {
            return k.window.surface.at(@intCast(p[0]), @intCast(p[1])) & 0xffffff;
        }
    };
    const r = v.placeOf(0).moved(50, 40);
    try expectEqual(0xc80000, Look.at(&x, .{ r.x + 2, r.y + 2 }));
    try expectEqual(0x000000, Look.at(&x, try x.port(0, 0, true)));
    // The line in the middle between its ends.
    const a = try x.port(0, 0, true);
    const b = try x.port(1, 0, false);
    const middle: [2]i32 = .{ @divTrunc(a[0] + b[0], 2), @divTrunc(a[1] + b[1], 2) };
    try expect(Look.at(&x, middle) != 0xffffff);
    try expectEqual(0xffffff, Look.at(&x, .{ middle[0], middle[1] + 5 }));
    v.select(.{ .link = 0 });
    try app.check();
    try expectEqual(flitz.Color.windows_blue.pixel(), Look.at(&x, middle));
    // It is at the mouse while that has it.
    try x.pull(b, .{ 300, 330 });
    try app.check();
    try expectEqual(0xffffff, Look.at(&x, middle));
    try expect(Look.at(&x, .{ 297, 330 }) != 0xffffff);
    try press(&x.s, x.window, .escape, "");
    try x.push(.{ 300, 330 }, false);
    // A hint.
    flitz.Tooltip.delay = 0;
    defer flitz.Tooltip.delay = 1;
    try x.move(x.title(1));
    try testing.expectEqualStrings("Hint", helpers.tipText().?);
}
