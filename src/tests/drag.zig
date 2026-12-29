// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Drag and drop.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const typeText = helpers.typeText;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const currentLabel = shared.currentLabel;
const manyTabs = shared.manyTabs;
const Fixture = shared.Fixture;
const chooserWindow = shared.chooserWindow;
const rowPlace = shared.rowPlace;
const clickRow = shared.clickRow;
const selectedRows = shared.selectedRows;
const textWindow = shared.textWindow;
const carry = shared.carry;
const Orders = shared.Orders;
const Things = shared.Things;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;

test "the escape key ends what the mouse does before anything else" {
    const Move = struct {
        fn move(_: *anyopaque, _: *flitz.Table, _: usize) !void {
            unreachable;
        }
    };
    inline for (.{ .tabs, .tree, .table, .icons, .text }) |what| {
        errdefer std.debug.print("{t}\n", .{what});
        for (0..2) |no_focus| {
            var s: Setup = undefined;
            try s.start();
            defer flitz.deinit();
            const window: *flitz.Window = try .create(300, 200, "test");
            defer window.destroy();
            const field: *flitz.Input = try .create(&window.group, .init(0, 170, 100, 24), "");
            var orders: Orders = .{};
            defer orders.list.deinit(testing.allocator);
            var things: Things = .{ .count = 9 };
            var from = [2]i32{ 20, 12 };
            var to = [2]i32{ 20, 90 };
            const it = switch (what) {
                .tabs => tabs: {
                    const t = try manyTabs(window, 3);
                    t.moving = true;
                    to = .{ 290, 12 };
                    break :tabs t;
                },
                .tree => tree: {
                    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 160), "");
                    b.row_height = 20;
                    for ([_][]const u8{ "a", "b", "c" }) |name| _ = try b.add(name);
                    b.moving = .own_rows;
                    break :tree b;
                },
                .table => table: {
                    try orders.start(&window.group, .init(0, 0, 200, 160), 4);
                    orders.table.moving = .{ .context = &orders, .move = Move.move };
                    break :table orders.table;
                },
                .icons => icons: {
                    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 200, 160), "");
                    v.multiple = true;
                    try v.setSource(things.source());
                    break :icons v;
                },
                else => &window.group,
            };
            try window.show();
            try s.headless.post(window, .focus_in);
            try app.check();
            if (what == .table) from[1] = it.area.view.y + 10;
            if (what == .icons) {
                const r = it.onScreen(it.plateOf(0));
                from = .{ r.x, r.y - 1 };
            }
            // For text it is elsewhere, and dragging starts below.
            if (what == .text) {
                from = .{ 250, 100 };
                try expect(field.widget.takeFocus());
                try typeText(&s, window, "ab");
            }
            try holdTo(&s, window, from, to);
            if (what == .text) {
                try app.startDrag(&it.widget, "dragged");
                try moveTo(&s, window, to[0] + 5, to[1]);
            }
            const Busy = struct {
                fn is(setup: *const Setup, thing: @TypeOf(it)) bool {
                    return switch (what) {
                        .icons => thing.push == .band,
                        // What the mouse looks like then.
                        .text => setup.headless.cursor == .no or setup.headless.cursor == .hand,
                        else => thing.push == .move,
                    };
                }
            };
            try expect(Busy.is(&s, it));
            // A field got the focus meanwhile, and what was typed there could be taken back.
            if (what != .text) {
                try expect(field.widget.takeFocus());
                try typeText(&s, window, "ab");
            }
            if (no_focus == 1) app.setFocus(null);
            const typed = field.text();
            try expect(Busy.is(&s, it));
            try press(&s, window, .escape, "");
            try expect(!Busy.is(&s, it));
            try expectText(typed, field.text());
            // Holding the key does nothing else.
            try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true, .repeated = true } });
            try app.check();
            try expectText(typed, field.text());
            try mouse(&s, window, to[0], to[1], false);
            try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true, .repeated = true } });
            try app.check();
            try expectText(typed, field.text());
            try expect(window.isShown());
            // Now it is for the focus again.
            try press(&s, window, .escape, "");
            if (no_focus == 1) try expect(!window.isShown()) else try expectText("", field.text());
        }
    }
}

/// Where in the window a character of the field is.
fn dropPlace(window: *flitz.Window, i: *flitz.Input, index: usize) !i32 {
    defer app.dragLeave();
    const r = i.widget.rect;
    var first: ?i32 = null;
    var x = r.x;
    while (x < r.right()) : (x += 1) {
        try expect(app.dragOver(window, x, r.y + 12, .text));
        if (i.drop_at == index) {
            if (first == null) first = x;
        } else if (first) |f| return @divTrunc(f + x, 2);
    }
    return (first orelse return error.TestUnexpectedResult) + 3;
}

const DropTest = struct {
    s: Setup,
    window: *flitz.Window,
    a: *flitz.Input,
    b: *flitz.Input,

    /// "one two three", with "two" selected, above "abc".
    fn start(t: *DropTest) !void {
        try t.s.start();
        errdefer flitz.deinit();
        t.window = try .create(300, 100, "test");
        errdefer t.window.destroy();
        t.a = try .create(&t.window.group, .init(0, 0, 300, 24), "");
        t.b = try .create(&t.window.group, .init(0, 40, 300, 24), "");
        for ([_]*flitz.Input{ t.a, t.b }) |i| {
            i.widget.when = .{ .changed = true };
            i.widget.setCallback(countCall, null);
        }
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
        try t.reset();
    }
    fn end(t: *DropTest) void {
        t.window.destroy();
        flitz.deinit();
    }
    fn reset(t: *DropTest) !void {
        try t.a.setText("one two three");
        try t.b.setText("abc");
        try app.check();
        try expect(t.a.widget.takeFocus());
        t.a.select(7, 4);
        try app.check();
        shared.calls = 0;
    }
    fn dragToEnd(t: *DropTest, to: *flitz.Input, from: i32) !void {
        try carry(&t.s, t.window, .{ from, 12 }, .{ 290, to.widget.rect.y + 12 }, .{});
    }
    /// Drags from the middle of "two".
    fn drag(t: *DropTest, to: *flitz.Input, index: usize, modifiers: flitz.event.Modifiers) !void {
        const from = try dropPlace(t.window, t.a, 5);
        try carry(&t.s, t.window, .{ from, 12 }, .{ try dropPlace(t.window, to, index), to.widget.rect.y + 12 }, modifiers);
    }
};

test "dragging selected text within a field and to another" {
    var t: DropTest = undefined;
    try t.start();
    defer t.end();
    const a = t.a;
    const b = t.b;

    try t.drag(a, 0, .{});
    try testing.expectEqualStrings("twoone  three", a.text());
    try expectEqual(3, a.cursor);
    try expectEqual(1, shared.calls);
    try a.undo();
    try testing.expectEqualStrings("one two three", a.text());
    try t.reset();
    try t.drag(a, 13, .{});
    try testing.expectEqualStrings("one  threetwo", a.text());
    try expectEqual(13, a.cursor);
    try a.undo();
    try testing.expectEqualStrings("one two three", a.text());

    try t.reset();
    try t.drag(a, 0, .{ .ctrl = true });
    try testing.expectEqualStrings("twoone two three", a.text());

    // On itself nothing happens, and it stays selected.
    try t.reset();
    try t.drag(a, 6, .{});
    try testing.expectEqualStrings("one two three", a.text());
    try testing.expectEqualStrings("two", a.selected());
    try expectEqual(0, shared.calls);

    try t.drag(b, 1, .{});
    try testing.expectEqualStrings("one two three", a.text());
    try testing.expectEqualStrings("atwobc", b.text());
    try expect(b.widget.isFocused());
    try expectEqual(null, b.drop_at);
    try expectEqual(1, shared.calls);

    // A click goes to where it is, and then dragging selects.
    try t.reset();
    const x = try dropPlace(t.window, a, 5);
    try mouse(&t.s, t.window, x, 12, true);
    try app.check();
    try testing.expectEqualStrings("two", a.selected());
    try mouse(&t.s, t.window, x, 12, false);
    try app.check();
    try expectEqual(5, a.cursor);
    try expectEqual(5, a.mark);
    app.current.is_click = false;
    try t.drag(a, 0, .{});
    try testing.expectEqualStrings("one t", a.selected());
}

test "what cannot be dragged or dropped on" {
    var t: DropTest = undefined;
    try t.start();
    defer t.end();
    const a = t.a;
    const b = t.b;

    b.read_only = true;
    const from = try dropPlace(t.window, a, 5);
    try mouse(&t.s, t.window, from, 12, true);
    try moveTo(&t.s, t.window, from + 9, 12);
    try app.check();
    try expectEqual(.hand, t.s.headless.cursor);
    try moveTo(&t.s, t.window, from, 52);
    try app.check();
    try expectEqual(.no, t.s.headless.cursor);
    try expectEqual(null, a.drop_at);
    try mouse(&t.s, t.window, from, 52, false);
    try app.check();
    try testing.expectEqualStrings("abc", b.text());
    b.read_only = false;

    // A field that is not active.
    b.widget.deactivate();
    try t.reset();
    try carry(&t.s, t.window, .{ from, 12 }, .{ from, 52 }, .{});
    try testing.expectEqualStrings("abc", b.text());
    b.widget.activate();

    // From one that is only for reading it can be copied.
    a.read_only = true;
    try t.reset();
    try carry(&t.s, t.window, .{ from, 12 }, .{ 2, 12 }, .{});
    try testing.expectEqualStrings("one two three", a.text());
    try t.dragToEnd(b, from);
    try testing.expectEqualStrings("abctwo", b.text());
    a.read_only = false;

    // Nobody should see what is in there.
    a.kind = .secret;
    try t.reset();
    try carry(&t.s, t.window, .{ from, 12 }, .{ 200, 52 }, .{});
    try testing.expectEqualStrings("abc", b.text());
    a.kind = .normal;

    // Only numbers.
    b.accepts = .integer;
    try t.reset();
    try t.dragToEnd(b, from);
    try testing.expectEqualStrings("abc", b.text());
}

test "a drag that is canceled, or loses its widgets" {
    var t: DropTest = undefined;
    try t.start();
    defer t.end();
    const from = try dropPlace(t.window, t.a, 5);
    try mouse(&t.s, t.window, from, 12, true);
    try moveTo(&t.s, t.window, from, 52);
    try app.check();
    try expect(t.b.drop_at != null);
    // Other keys do nothing.
    try press(&t.s, t.window, .none, "x");
    try app.check();
    try expect(t.b.drop_at != null);
    try press(&t.s, t.window, .escape, "\x1b");
    try app.check();
    try expect(t.window.isShown());
    try expectEqual(null, t.b.drop_at);
    try mouse(&t.s, t.window, from, 52, false);
    try app.check();
    try testing.expectEqualStrings("abc", t.b.text());
    try testing.expectEqualStrings("two", t.a.selected());

    // The source goes away: the text is still dropped.
    app.current.is_click = false;
    try mouse(&t.s, t.window, from, 12, true);
    try moveTo(&t.s, t.window, 200, 52);
    try app.check();
    t.a.widget.destroy();
    try mouse(&t.s, t.window, 200, 52, false);
    try app.check();
    try testing.expectEqualStrings("abctwo", t.b.text());

    // The target goes away.
    try expect(t.b.widget.takeFocus());
    t.b.select(6, 0);
    try app.check();
    app.current.is_click = false;
    const c: *flitz.Input = try .create(&t.window.group, .init(0, 70, 300, 24), "");
    try mouse(&t.s, t.window, 10, 52, true);
    try moveTo(&t.s, t.window, 100, 82);
    try app.check();
    try expectEqual(0, c.drop_at);
    c.widget.destroy();
    try mouse(&t.s, t.window, 100, 82, false);
    try app.check();
    try testing.expectEqualStrings("abctwo", t.b.text());

    // The window goes away.
    app.current.is_click = false;
    try mouse(&t.s, t.window, 10, 52, true);
    try moveTo(&t.s, t.window, 100, 82);
    try app.check();
    t.window.hide();
    try t.window.show();
    try app.check();
    try expect(!app.cancelPendingCallback(&t.b.widget));
    app.current.buttons = 0;
    try clickIn(&t, 10, 52);
    try expectEqual(t.b.cursor, t.b.mark);
}

fn clickIn(t: *DropTest, x: i32, y: i32) !void {
    try t.s.headless.click(t.window, x, y);
    try app.check();
}

const FileTarget = struct {
    widget: flitz.Widget,
    takes: bool = true,
    dragged: ?flitz.event.Dragged = null,
    left: usize = 0,
    count: usize = 0,
    last: [200]u8 = undefined,
    len: usize = 0,

    const vtable: flitz.Widget.VTable = .{ .handle = handle, .measure = measure, .destroy = flitz.Widget.deinit };
    fn measure(_: *const flitz.Widget) !flitz.Widget.Size {
        return .{ .w = 10, .h = 10 };
    }
    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const t: *FileTarget = @fieldParentPtr("widget", w);
        switch (e) {
            .dnd_drag => {
                t.dragged = app.current.dragged;
                return t.takes;
            },
            .dnd_leave => t.left += 1,
            .dnd_drop => {
                t.count = app.current.files.len;
                if (t.count == 0) return true;
                const name = app.current.files[t.count - 1];
                t.len = name.len;
                @memcpy(t.last[0..t.len], name);
            },
            else => return false,
        }
        return true;
    }
};

test "dragging rows out of the file chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    for ([_]flitz.FileChooser.Kind{ .open, .open_many }) |kind| {
        const window: *flitz.Window = try .create(0, 0, "test");
        defer window.destroy();
        const f: *flitz.FileChooser = try .create(&window.group, .{}, .{ .kind = kind, .directory = x.path });
        f.group.widget.setCallback(countCall, null);
        var target: FileTarget = .{ .widget = .{ .vtable = &FileTarget.vtable, .rect = .{} } };
        try window.group.add(&target.widget);
        try window.group.setLayout(flitz.layout.column(&.{ grow(f), fixed(&target.widget) }), .{});
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        shared.calls = 0;
        const to = [2]i32{ target.widget.rect.x + 5, target.widget.rect.y + 5 };
        const a10 = try std.fs.path.join(testing.allocator, &.{ x.path, "a10.txt" });
        defer testing.allocator.free(a10);
        const third = rowPlace(f, 3);
        if (kind == .open) {
            // Dragging selects the row, and only this one goes along, also a directory.
            try carry(&s, window, third, to, .{});
            try expectEqual(1, target.count);
            try expectText(a10, target.last[0..target.len]);
            try expectText("a10.txt", f.name.text());
            try carry(&s, window, rowPlace(f, 0), to, .{});
            try expectEqual(1, target.count);
            try expect(std.mem.endsWith(u8, target.last[0..target.len], "other"));
        } else {
            // One that is not selected only selects, up to the last one there.
            try carry(&s, window, rowPlace(f, 2), third, .{});
            try expectEqual(2, selectedRows(f));
            try expectEqual(0, target.count);
            // Now both can be dragged, and stay selected.
            try carry(&s, window, third, to, .{});
            try expectEqual(2, target.count);
            try expectText(a10, target.last[0..target.len]);
            try expectEqual(2, selectedRows(f));
            // A click without moving is for this one alone.
            try clickRow(&s, window, f, 3, .{});
            try expectEqual(1, selectedRows(f));
            try expectText("a10.txt", f.name.text());
            // With ctrl it still selects.
            try carry(&s, window, rowPlace(f, 2), rowPlace(f, 2), .{});
            try single(&s, window, third[0], third[1], ctrl);
            try expectEqual(2, selectedRows(f));
        }
        // The chooser does not take its own files.
        target.dragged = null;
        const directory = try testing.allocator.dupe(u8, f.directory);
        defer testing.allocator.free(directory);
        try clickRow(&s, window, f, 0, .{});
        try carry(&s, window, rowPlace(f, 0), .{ third[0], third[1] + 60 }, .{});
        try expectText(directory, f.directory);
        try expectEqual(null, target.dragged);
        try expectEqual(0, shared.calls);
        // A double click works as before.
        app.current.is_click = false;
        const first = rowPlace(f, 2);
        for (0..2) |_| try s.headless.click(window, first[0], first[1]);
        try app.check();
        try expectEqual(1, shared.calls);
        try expectEqual(.accepted, f.outcome);
    }
}

test "a row that is dragged with a callback at the release" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 100), "");
    b.row_height = 20;
    for ([_][]const u8{ "a", "b", "c" }) |path| _ = try b.add(path);
    b.group.widget.when = .{ .release = true };
    b.group.widget.setCallback(countCall, null);
    const field: *flitz.Input = try .create(&window.group, .init(0, 120, 200, 24), "");
    const Own = struct {
        fn start(context: *anyopaque, from: *flitz.Browser) !bool {
            const has: *bool = @ptrCast(@alignCast(context));
            if (!has.*) return false;
            try app.startDrag(&from.group.widget, (try from.currentItem()).?.label);
            return true;
        }
    };
    var has = true;
    b.dragging = .{ .context = &has, .start = Own.start };
    try window.show();
    try app.check();
    shared.calls = 0;
    try carry(&s, window, .{ 50, 30 }, .{ 50, 130 }, .{});
    try expectText("b", field.text());
    try expectEqual(1, shared.calls);
    // With nothing to drag it goes on selecting.
    has = false;
    try carry(&s, window, .{ 50, 30 }, .{ 50, 50 }, .{});
    try expectText("c", try currentLabel(b));
    try expectText("b", field.text());
    try expectEqual(2, shared.calls);
}

test "dropping something on a widget of another kind" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const field: *flitz.Input = try .create(&window.group, .init(0, 0, 200, 24), "");
    try field.setText("word");
    const box: *flitz.Group = try .create(&window.group, .init(0, 40, 200, 100), "");
    const inside: *flitz.Input = try .create(box, .init(100, 0, 90, 24), "");
    const Place = struct {
        accepts: bool = true,
        dropped: u32 = 0,
        x: i32 = 0,
        y: i32 = 0,
        destroys: bool = false,

        fn accept(context: ?*anyopaque, _: *flitz.Widget) bool {
            const p: *@This() = @ptrCast(@alignCast(context.?));
            return p.accepts and app.current.dragged == .text;
        }
        fn drop(context: ?*anyopaque, w: *flitz.Widget) app.Error!void {
            const p: *@This() = @ptrCast(@alignCast(context.?));
            p.dropped += 1;
            p.x = app.current.x;
            p.y = app.current.y;
            expectText("word", app.current.text) catch unreachable;
            if (p.destroys) w.destroy();
        }
        fn corner(from: *flitz.Window) u32 {
            return from.surface.row(1, 41, 1)[0];
        }
    };
    var place: Place = .{};
    box.widget.dropping = .{ .context = &place, .accepts = Place.accept, .drop = Place.drop };
    try window.show();
    try s.headless.post(window, .focus_in);
    _ = field.widget.takeFocus();
    try app.check();
    const from = [2]i32{ 10, 12 };
    const to = [2]i32{ 30, 100 };
    const plain = Place.corner(window);
    // A frame shows that it takes it, and goes away again.
    field.select(0, 4);
    try holdTo(&s, window, from, to);
    try app.check();
    try expect(Place.corner(window) != plain);
    try moveTo(&s, window, 30, 180);
    try app.check();
    try expectEqual(plain, Place.corner(window));
    try moveTo(&s, window, to[0], to[1]);
    try mouse(&s, window, to[0], to[1], false);
    try app.check();
    try expectEqual(1, place.dropped);
    try expectEqual([2]i32{ 30, 60 }, [2]i32{ place.x, place.y });
    try expectEqual(plain, Place.corner(window));
    // A field in it takes it by itself, also when it was over the other one before.
    try holdTo(&s, window, from, to);
    try moveTo(&s, window, 120, 50);
    try app.check();
    try expectEqual(plain, Place.corner(window));
    try mouse(&s, window, 120, 50, false);
    try expectText("word", inside.text());
    try expectEqual(1, place.dropped);
    // The escape key.
    _ = field.widget.takeFocus();
    field.select(0, 4);
    try holdTo(&s, window, from, to);
    try press(&s, window, .escape, "");
    try app.check();
    try expectEqual(plain, Place.corner(window));
    try mouse(&s, window, to[0], to[1], false);
    try expectEqual(1, place.dropped);
    // Where it is refused, or not active, there is no frame.
    for (0..2) |i| {
        place.accepts = i == 1;
        if (i == 1) box.widget.deactivate();
        try app.check();
        const old = Place.corner(window);
        try holdTo(&s, window, from, to);
        try app.check();
        try expectEqual(old, Place.corner(window));
        try mouse(&s, window, to[0], to[1], false);
        try expectEqual(1, place.dropped);
    }
    box.widget.activate();
    // It may go away.
    place.destroys = true;
    try carry(&s, window, from, to, .{});
    try expectEqual(2, place.dropped);
}

test "dragging files out of a widget" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = testing.io;
    const base = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(base);
    try tmp.dir.writeFile(io, .{ .sub_path = "a b.txt", .data = "text" });
    const name = try std.fs.path.join(testing.allocator, &.{ base, "a b.txt" });
    defer testing.allocator.free(name);

    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const preview: *flitz.FilePreview = try .create(&window.group, .init(0, 0, 100, 100));
    const field: *flitz.Input = try .create(&window.group, .init(100, 0, 200, 24), "");
    const path: *flitz.FileInput = try .create(&window.group, .init(100, 30, 200, 40), "");
    var target: FileTarget = .{ .widget = .{ .vtable = &FileTarget.vtable, .rect = .init(100, 100, 100, 50) } };
    try window.group.add(&target.widget);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const from = [2]i32{ 50, 50 };

    // Nothing to drag yet, and not one that is not there.
    try carry(&s, window, from, .{ 150, 120 }, .{});
    try preview.setFile("/does/not/exist");
    try carry(&s, window, from, .{ 150, 120 }, .{});
    if (@import("builtin").os.tag != .windows) {
        try preview.setFile("/dev/null");
        try carry(&s, window, from, .{ 150, 120 }, .{});
    }
    try expectEqual(null, target.dragged);

    try preview.setFile(name);
    try expect(preview.path.?.ptr != name.ptr);
    // Its own name may be given to it.
    try preview.setFile(preview.path);
    try carry(&s, window, from, .{ 150, 120 }, .{});
    try expectEqual(.files, target.dragged.?);
    try expectEqual(1, target.count);
    try testing.expectEqualStrings(name, target.last[0..target.len]);
    try carry(&s, window, from, .{ 250, 12 }, .{});
    try testing.expectEqualStrings(name, field.text());
    try carry(&s, window, from, .{ 250, 60 }, .{});
    try testing.expectEqualStrings(name, path.text());

    // It is not taken, or the user thinks better of it.
    target.count = 0;
    target.takes = false;
    try carry(&s, window, from, .{ 150, 120 }, .{});
    try expectEqual(0, target.count);
    target.takes = true;
    target.dragged = null;
    try mouse(&s, window, from[0], from[1], true);
    try moveTo(&s, window, 150, 120);
    try app.check();
    try expectEqual(.hand, s.headless.cursor);
    try expectEqual(.files, target.dragged.?);
    const left = target.left;
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true } });
    try mouse(&s, window, 150, 120, false);
    try app.check();
    try expectEqual(left + 1, target.left);
    try expectEqual(0, target.count);

    // Relative ones become absolute. What was given is copied, and the source may go away.
    app.current.is_click = false;
    try mouse(&s, window, from[0], from[1], true);
    try app.check();
    var given = "x/y".*;
    try app.startDragFiles(&preview.widget, &.{});
    try app.startDragFiles(&preview.widget, &.{""});
    try app.startDragFiles(&preview.widget, &.{ name, "", &given });
    given = "???".*;
    preview.widget.destroy();
    try moveTo(&s, window, 150, 120);
    try mouse(&s, window, 150, 120, false);
    try app.check();
    try expectEqual(2, target.count);
    const last = target.last[0..target.len];
    try expect(std.fs.path.isAbsolute(last));
    try expect(std.mem.endsWith(u8, last, std.fs.path.sep_str ++ "x/y"));
}

test "dragging to another window, and with a dialog in front" {
    var t: DropTest = undefined;
    try t.start();
    defer t.end();
    const other: *flitz.Window = try .create(200, 50, "other");
    defer other.destroy();
    const c: *flitz.Input = try .create(&other.group, .init(0, 0, 200, 24), "");
    try other.show();
    try t.s.headless.post(other, .{ .rect = .init(1000, 500, 200, 50) });
    try app.check();
    const from = try dropPlace(t.window, t.a, 5);
    // The events come to the window where the button went down.
    try carry(&t.s, t.window, .{ from, 12 }, .{ 1100, 510 }, .{});
    try testing.expectEqualStrings("two", c.text());

    try t.reset();
    app.setModal(other.widget());
    try expect(!app.dragOver(t.window, from, 12, .text));
    try expect(!app.dropped(t.window, from, 12, .{ .text = "x" }));
    try expect(app.dragOver(other, 10, 10, .text));
    app.dragLeave();
    app.setModal(null);
    try expect(app.dropped(t.window, 290, 12, .{ .text = "x" }));
    try testing.expectEqualStrings("one two threex", t.a.text());
}

test "dropping on what is inside of groups" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 150, 100), "");
    const first: *flitz.Input = try .create(scroll.content, .init(0, 0, 100, 24), "");
    const far: *flitz.Input = try .create(scroll.content, .init(0, 300, 100, 24), "");
    const tabs: *flitz.TabGroup = try .create(&window.group, .init(150, 0, 150, 100));
    const card: *flitz.Group = try .create(&tabs.group, .init(0, 20, 150, 80), "Card");
    const inside: *flitz.Input = try .create(card, .init(0, 0, 100, 24), "");
    const hidden: *flitz.Group = try .create(&tabs.group, .{}, "Other");
    _ = try flitz.Input.create(hidden, .init(0, 0, 100, 24), "");
    try window.show();
    try app.check();
    try expect(app.dragOver(window, 20, 12, .text));
    try expectEqual(0, first.drop_at);
    // Leaves the one, then enters the other.
    var place: ?[2]i32 = null;
    for (0..100) |y| if (app.dragOver(window, 170, @intCast(y), .unknown) and inside.drop_at != null) {
        place = .{ 170, @intCast(y) };
        break;
    };
    try expect(place != null);
    try expectEqual(null, first.drop_at);
    try expect(app.dropped(window, place.?[0], place.?[1], .{ .files = &.{ "/a b", "/c" } }));
    try testing.expectEqualStrings("/a b\n/c", inside.text());
    try expectEqual(0, app.current.files.len);
    try expect(!app.dragOver(window, 20, 150, .text));
    // Cut off.
    scroll.area.scrollTo(0, 280);
    try app.check();
    const y = 312 - scroll.area.y;
    try expect(24 < y and y < 100);
    try expect(app.dragOver(window, 20, y, .text));
    try expectEqual(0, far.drop_at);
    app.dragLeave();
    try expectEqual(null, far.drop_at);
}

test "dragging text in an editor" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 120);
    defer window.destroy();
    d.editable = true;
    d.group.widget.when = .{ .changed = true };
    d.group.widget.setCallback(countCall, null);
    try d.setText("first\nsecond\nthird\n");
    d.select(13, 6);
    try app.check();
    shared.calls = 0;
    const place = struct {
        fn of(e: *flitz.TextDisplay, at: usize) ![2]i32 {
            const p = try e.placeOf(at);
            const r = e.group.widget.rect;
            const v = e.area.view;
            const line = e.line_height;
            return .{
                r.x + v.x - e.area.x + 4 + @as(i32, @intFromFloat(p.x)),
                r.y + v.y - e.area.y + @as(i32, @intCast(p.row)) * line + @divTrunc(line, 2),
            };
        }
    };
    try carry(&s, window, try place.of(d, 8), try place.of(d, 0), .{});
    try testing.expectEqualStrings("second\nfirst\nthird\n", d.text());
    try expectEqual(7, d.cursor);
    try expectEqual(1, shared.calls);
    try expectEqual(null, d.drop_at);
    try expect((try d.buffer.undo()) != null);
    try testing.expectEqualStrings("first\nsecond\nthird\n", d.text());
    d.select(0, 6);
    try app.check();
    try carry(&s, window, try place.of(d, 2), try place.of(d, 19), .{});
    try testing.expectEqualStrings("second\nthird\nfirst\n", d.text());
    d.select(0, 6);
    try app.check();
    try carry(&s, window, try place.of(d, 2), try place.of(d, 13), .{ .ctrl = true });
    try testing.expectEqualStrings("second\nthird\nsecondfirst\n", d.text());
    // A click.
    d.select(0, 6);
    try app.check();
    const at = try place.of(d, 3);
    try mouse(&s, window, at[0], at[1], true);
    try mouse(&s, window, at[0], at[1], false);
    try app.check();
    try expectEqual(3, d.cursor);
    try expectEqual(3, d.mark);
    d.editable = false;
    try expect(!app.dragOver(window, at[0], at[1], .text));
    d.editable = true;

    // Held at the edge it scrolls.
    const lines: [200][5]u8 = @splat("line\n".*);
    try d.setText(std.mem.asBytes(&lines));
    try app.check();
    try expect(app.dragOver(window, 50, 118, .text));
    const before = d.drop_at.?;
    for (0..8) |_| try app.wait(0.1);
    try expect(0 < d.area.y);
    try expect(before < d.drop_at.?);
    app.dragLeave();
    try app.check();
    const y = d.area.y;
    try app.wait(0.1);
    try expectEqual(y, d.area.y);
}

test "dropping files on fields and choosers" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    {
        const window: *flitz.Window = try .create(300, 60, "test");
        defer window.destroy();
        const f: *flitz.FileInput = try .create(&window.group, .init(0, 0, 300, 50), "");
        f.group.widget.setCallback(countCall, null);
        try f.setText("/old");
        try window.show();
        try app.check();
        shared.calls = 0;
        try expect(app.dropped(window, 100, 40, .{ .files = &.{ "/new/name", "/b" } }));
        try testing.expectEqualStrings("/new/name", f.text());
        try expectEqual(1, shared.calls);
        try expect(app.dropped(window, 299, 40, .{ .text = "s\n" }));
        try testing.expectEqualStrings("/new/names", f.text());
    }
    var fixture: Fixture = try .init();
    defer fixture.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = "/" });
    defer window.destroy();
    const sub = try std.fs.path.join(testing.allocator, &.{ fixture.path, "sub" });
    defer testing.allocator.free(sub);
    try expect(app.dropped(window, 100, 100, .{ .files = &.{sub} }));
    try testing.expectEqualStrings(sub, f.directory);
    const name = "a10.txt";
    const path = try std.fs.path.join(testing.allocator, &.{ fixture.path, name });
    defer testing.allocator.free(path);
    try expect(app.dropped(window, 100, 100, .{ .files = &.{path} }));
    try testing.expectEqualStrings(fixture.path, f.directory);
    try testing.expectEqualStrings(name, f.name.text());
    try expect(f.list.current != null);
}

test "a target that is hidden or deactivated, and focus after a drop" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(0, 0, 300, 24), "");
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 100, 300, 100), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(app.dragOver(window, 10, 10, .text));
    i.widget.deactivate();
    try expectEqual(null, i.drop_at);
    i.widget.activate();
    try expect(app.dragOver(window, 10, 190, .text));
    try expect(d.drop_at != null and d.drop_scrolls);
    d.group.widget.hide();
    try expect(d.drop_at == null and !d.drop_scrolls);
    d.group.widget.show();
    try app.check();
    try expect(i.widget.takeFocus());
    try expect(app.dropped(window, 10, 110, .{ .text = "abc" }));
    try testing.expectEqualStrings("abc", d.text());
    try expect(d.group.widget.isFocused());
}

test "every group passes on what is dragged" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const tiled: *flitz.TiledGroup = try .create(g, .{});
    const in_tile: *flitz.Input = try .create(&tiled.group, .{}, "");
    try tiled.setTiles(flitz.layout.row(&.{flitz.layout.grow(in_tile)}));
    const bar: *flitz.BarGroup = try .create(g, .init(0, 0, 150, 50), "Bar");
    const in_bar: *flitz.Input = try .create(&bar.group, .init(0, 0, 100, 24), "");
    const wizard: *flitz.WizardGroup = try .create(g, .init(0, 0, 150, 40));
    const page: *flitz.Group = try .create(&wizard.group, .init(0, 0, 150, 40), "");
    const in_page: *flitz.Input = try .create(page, .init(0, 0, 100, 24), "");
    const pack: *flitz.PackedGroup = try .create(g, .init(0, 0, 100, 30));
    const in_pack: *flitz.Input = try .create(&pack.group, .init(0, 0, 100, 24), "");
    const value: *flitz.ValueInput = try .create(g, .{}, "");
    const combo: *flitz.ComboBox = try .create(g, .{}, "");
    const date: *flitz.DateInput = try .create(g, .{}, "");
    const time: *flitz.TimeInput = try .create(g, .{}, "");
    const font_list: *flitz.FontChooser = try .create(g, .{}, "");
    const section: *flitz.SectionGroup = try .create(g, .{}, "Section");
    const in_section: *flitz.Input = try .create(section.inside, .init(0, 0, 100, 24), "");
    try g.setLayout(flitz.layout.column(&.{
        flitz.layout.fixed(tiled),     flitz.layout.fixed(bar),   flitz.layout.fixed(wizard),
        flitz.layout.fixed(pack),      flitz.layout.fixed(value), flitz.layout.fixed(combo),
        flitz.layout.fixed(date),      flitz.layout.fixed(time),  flitz.layout.fixed(section),
        flitz.layout.fixed(font_list),
    }), .{});
    try window.show();
    try app.check();
    for ([_]*flitz.Input{ in_tile, in_bar, in_page, in_pack, value.input, combo.input, date.input, time.input, in_section, font_list.search }, 0..) |input, n| {
        errdefer std.debug.print("group {d}\n", .{n});
        var x: i32 = 5;
        var y: i32 = 5;
        var w: ?*const flitz.Widget = &input.widget;
        while (w) |v| : (w = if (v.parent) |p| &p.widget else null) if (v.parent != null) {
            x += v.rect.x;
            y += v.rect.y;
        };
        errdefer std.debug.print("at {d} {d}, {any}\n", .{ x, y, input.widget.rect });
        try expect(app.dragOver(window, x, y, .text));
        try expectEqual(0, input.drop_at);
    }
    app.dragLeave();
}
