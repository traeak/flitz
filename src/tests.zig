// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Runs widgets without a display.

const std = @import("std");
const flitz = @import("root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("test_helpers.zig");
const Answer = helpers.Answer;
const Setup = helpers.Setup;
const day = helpers.day;
const destroyOther = helpers.destroyOther;
const expectNoneCancels = helpers.expectNoneCancels;
const firstInk = helpers.firstInk;
const flatPatch = helpers.flatPatch;
const hold = helpers.hold;
const holdTo = helpers.holdTo;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const timeOf = helpers.timeOf;
const tipText = helpers.tipText;
const typeText = helpers.typeText;
const wheel = helpers.wheel;

var calls: u32 = 0;
fn countCall(_: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
}

test "a click calls back, and only the button is shown again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "&Push");
    button.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    try expect(s.headless.presented.eql(.init(0, 0, 200, 100)));
    try expectEqual(0xe0e0e0, window.surface.at(150, 50));
    const at_rest = window.surface.at(10, 10);

    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expect(button.widget.flags.pushed);
    try expect(s.headless.presented.eql(.init(10, 10, 80, 25)));
    try expect(window.surface.at(10, 10) != at_rest);
    try expectEqual(0, calls);
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = false, .time_ms = 9 } });
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(at_rest, window.surface.at(10, 10));

    // Released elsewhere.
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 150, .y = 80 }, .button = .left, .down = false, .time_ms = 0 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 150, .y = 80 } });
    try app.check();
    try expectEqual(2, calls); // Without a drag in between it still counts.
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 150, .y = 80 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 150, .y = 80 }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual(2, calls);
}

test "keys: shortcut letters, tab, space and escape" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const a: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "&Apple");
    const b: *flitz.Button = try .create(&window.group, .init(10, 40, 80, 25), "&Bear");
    a.widget.setCallback(countCall, null);
    b.widget.type = .toggle;
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(a.widget.isFocused());
    try s.headless.post(window, .{ .key = .{ .key = .char('a'), .down = true, .text = "a" } });
    try app.check();
    try expectEqual(1, calls);
    try s.headless.post(window, .{ .key = .{ .key = .tab, .down = true, .text = "\t" } });
    try app.check();
    try expect(b.widget.isFocused());
    try expect(window.widget().flags.focused);
    try s.headless.post(window, .{ .key = .{ .key = .space, .down = true, .text = " " } });
    try app.check();
    try expect(b.value());
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true, .text = "\x1b" } });
    try app.check();
    try expect(!window.isShown());
    try expectEqual(null, app.focus());
    try flitz.run(); // There is nothing left to wait for.
}

fn destroyIt(w: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
    w.destroy();
}

test "a callback may destroy its button" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    calls = 0;
    for (0..3) |i| {
        const b: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "x");
        b.widget.type = @fromBackingInt(@intCast(i));
        b.widget.setCallback(destroyIt, null);
    }
    try window.show();
    for (0..3) |_| try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(3, calls);
    try expectEqual(0, window.group.children.items.len);
}

test "radio buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    var b: [3]*flitz.Button = undefined;
    for (&b, 0..) |*v, i| {
        v.* = try .create(&window.group, .init(@intCast(i * 100), 0, 90, 25), "x");
        v.*.widget.type = .radio;
    }
    try window.show();
    try s.headless.click(window, 10, 10);
    try s.headless.click(window, 210, 10);
    try app.check();
    try expect(!b[0].value() and !b[1].value() and b[2].value());
}

test "resizing moves the children, and back again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const left: *flitz.Button = try .create(&window.group, .init(10, 10, 50, 25), "a");
    const middle: *flitz.Button = try .create(&window.group, .init(70, 10, 60, 80), "b");
    const right: *flitz.Button = try .create(&window.group, .init(140, 70, 50, 25), "c");
    window.group.resizable = .{ .child = &middle.widget };
    try window.show();
    try app.check();
    for ([_]i32{ 317, 80, 200 }) |w| {
        try s.headless.post(window, .{ .rect = .init(5, 5, w, 100) });
        try app.check();
        try expect(left.widget.rect.eql(.init(10, 10, 50, 25)));
        try expect(middle.widget.rect.eql(.init(70, 10, w - 140, 80)));
        try expect(right.widget.rect.eql(.init(w - 60, 70, 50, 25)));
        try expectEqual(@as(u32, @intCast(w)), window.surface.width);
    }
}

test "hidden and inactive widgets get no clicks" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const g: *flitz.Group = try .create(&window.group, .init(10, 10, 100, 50), "");
    const b: *flitz.Button = try .create(g, .init(5, 5, 50, 25), "x");
    b.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    g.widget.deactivate();
    try expect(!b.widget.reallyActive());
    try s.headless.click(window, 20, 20);
    try app.check();
    g.widget.activate();
    b.widget.hide();
    try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(0, calls);
    try expectEqual(0xe0e0e0, window.surface.at(16, 16));
    b.widget.show();
    try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(1, calls);
}

var ticks: u32 = 0;
fn tick(_: ?*anyopaque) void {
    ticks += 1;
    if (ticks < 3) app.repeatTimeout(0.002, .{ .function = tick }) catch unreachable;
}

test "timeouts and awake" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    ticks = 0;
    try app.addTimeout(100, .{ .function = tick, .data = &s });
    try app.addTimeout(0.001, .{ .function = tick });
    while (ticks < 3) try app.wait(null);
    try expect(app.hasTimeout(.{ .function = tick, .data = &s }));
    app.removeTimeout(.{ .function = tick, .data = &s });
    const thread = try std.Thread.spawn(.{}, app.awake, .{});
    thread.join();
    try app.wait(null);
    try testing.expectError(error.BackendFailed, app.wait(null));
}

test "label layout" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 100, 100);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();

    const measure = flitz.label.measure;
    const one = try measure(&c, "word", 100, .{});
    try expectEqual(14, one.h);
    try expectEqual(28, (try measure(&c, "word\nword", 100, .{})).h);
    try expectEqual(one.w, (try measure(&c, "word\nword", 100, .{})).w);
    try expectEqual(one.w, (try measure(&c, "wo&rd", 100, .{})).w);
    try expectEqual(one.w, (try measure(&c, "@Cred;word", 100, .{})).w);
    try expect((try measure(&c, "@s24;word", 100, .{})).h == 26);
    try expect(one.w < (try measure(&c, "@@word", 100, .{})).w);
    try expect(one.w < (try measure(&c, "@Cred;word", 100, .{ .raw_label = true })).w);
    // Wraps between words, and does not hang on words that are too long.
    const wrap: flitz.Flags = .{ .align_wrap = true };
    try expectEqual(42, (try measure(&c, "word word word", one.w + 5, wrap)).h);
    try expectEqual(42, (try measure(&c, "word @b;word word", one.w + 6, wrap)).h);
    try expectEqual(28, (try measure(&c, "wordwordword word", 10, wrap)).h);
    try expectEqual(14, (try measure(&c, "word word", 200, wrap)).h);
    // Odd input.
    for ([_][]const u8{ "@", "&", "@;", "@@", "&&", "@ ", "@s", "@snan;x", "@99999>", "\t\n\t", "\xff&\xe2", "a@;b", "@b" }) |text| {
        _ = try measure(&c, text, 10, wrap);
        try flitz.label.drawText(&c, text, .init(0, 0, 100, 100), .{});
    }
}

fn testPatch(edge: [4]u8, middle: [4]u8) [7 * 7 * 4]u8 {
    var out: [7 * 7 * 4]u8 = undefined;
    for (0..7) |y| {
        for (0..7) |x| {
            const on_border = x == 0 or y == 0 or x == 6 or y == 6;
            const at = if (y == 0) x else y;
            out[(y * 7 + x) * 4 ..][0..4].* = if (x == 6)
                .{ 0, 0, 0, 255 }
            else if (on_border)
                (if (at <= 2 or 5 <= at) .{ 255, 0, 0, 255 } else .{ 0, 255, 0, 255 })
            else if (x == 1 or y == 1 or x == 5 or y == 5) edge else middle;
        }
    }
    return out;
}

test "nine patch box" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var normal: flitz.NinePatch = try .init(gpa, &testPatch(.{ 1, 2, 3, 255 }, .{ 100, 110, 120, 255 }), 7, 7);
    defer normal.deinit();
    var pushed: flitz.NinePatch = try .init(gpa, &testPatch(.{ 4, 5, 6, 255 }, .{ 0, 0, 0, 0 }), 7, 7);
    defer pushed.deinit();
    try expectEqual(flitz.Insets{ .left = 2, .top = 2, .right = 1, .bottom = 1 }, normal.insets);
    try expect(normal.is_opaque and !pushed.is_opaque);
    const box: flitz.NinePatchBox = .init(.{ .normal = &normal, .pushed = &pushed });
    try expect(!box.symbol.fills_rectangle);

    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "");
    try b.widget.setStyle(.button_box, &box.symbol);
    try window.show();
    try app.check();
    const px = &window.surface;
    // The edges stay one pixel wide.
    try expectEqual(0x010203, px.at(10, 20));
    try expectEqual(0x646e78, px.at(11, 20));
    try expectEqual(0x646e78, px.at(88, 33));
    try expectEqual(0x010203, px.at(89, 34));
    try expectEqual(0xe0e0e0, px.at(90, 20));
    // Transparent parts show the window, not the previous state.
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 20 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expectEqual(0x040506, px.at(10, 20));
    try expectEqual(0xe0e0e0, px.at(50, 20));

    // Smaller than the image, down to nothing.
    for ([_]i32{ 40, 5, 4, 1, 0 }) |size| {
        b.widget.resize(.init(10, 10, size, size));
        try app.check();
    }
    try testing.expectError(error.InvalidNinePatch, flitz.NinePatch.init(gpa, &@as([16]u8, @splat(0)), 2, 2));
}

test "every box in every state and size stays inside its rectangle" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 60, 60);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    inline for (.{ "none", "flat", "border_frame", "down", "up", "thin_down", "thin_up", "engraved", "embossed", "border", "highlight_up", "highlight_down", "round_down", "round_up", "plastic_down", "plastic_up" }) |name| {
        const symbol = &@field(flitz.boxes, name).symbol;
        for ([_]flitz.Flags{ .{}, .{ .pushed = true }, .{ .inactive_r = true }, .{ .invisible = true }, .{ .highlight = true } }) |flags| {
            for ([_]i32{ 0, 1, 2, 3, 7, 40 }) |w| for ([_]i32{ 0, 1, 2, 3, 16, 40 }) |h| {
                @memset(surface.pixels, 0x123456);
                c.setStyle(&flitz.Style.default, flags);
                const r: flitz.Rectangle = .init(10, 10, w, h);
                try symbol.draw(&c, r);
                for (0..60) |y| for (0..60) |x| {
                    const inside = r.contains(@intCast(x), @intCast(y));
                    const pixel = surface.at(@intCast(x), @intCast(y));
                    if (!inside and pixel != 0x123456) {
                        std.debug.print("{s} {d}x{d} painted {d},{d}\n", .{ name, w, h, x, y });
                        return error.PaintedOutside;
                    }
                    if (inside and symbol.fills_rectangle and !flags.invisible) try expect(pixel != 0x123456);
                };
            };
        }
    }
}

test "an image next to a label" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var source: flitz.Surface = .{};
    defer source.deinit(gpa);
    try source.resize(gpa, 16, 12);
    @memset(source.pixels, 0x00ff00);
    const bytes = try flitz.png.encode(gpa, &source);
    defer gpa.free(bytes);
    var image: flitz.ImageSymbol = try .initPng(gpa, bytes);
    defer image.deinit(gpa);

    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const alone: *flitz.Button = try .create(&window.group, .init(0, 0, 60, 40), "");
    alone.widget.image = &image.symbol;
    const above: *flitz.Button = try .create(&window.group, .init(100, 0, 80, 60), "Text");
    above.widget.image = &image.symbol;
    try window.show();
    try app.check();
    var counts: [2]u32 = .{ 0, 0 };
    var lowest: u32 = 0;
    for (0..100) |y| for (0..200) |x| if (window.surface.at(@intCast(x), @intCast(y)) == 0x00ff00) {
        counts[x / 100] += 1;
        if (100 <= x) lowest = @intCast(y);
    };
    try expectEqual([2]u32{ 16 * 12, 16 * 12 }, counts);
    // The label is below the image.
    var dark = false;
    for (lowest + 1..55) |y| for (110..170) |x| {
        if (window.surface.at(@intCast(x), @intCast(y)) & 0xff < 0x60) dark = true;
    };
    try expect(dark);
}

test "a window inside of a window clips and gets events" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const inner: *flitz.Window = try .createInside(&window.group, .init(50, 20, 60, 50), "");
    try inner.widget().setStyle(.color, .red);
    // Sticks out on the right and at the bottom.
    const b: *flitz.Button = try .create(&inner.group, .init(30, 30, 100, 100), "");
    b.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    try expectEqual(0xff0000, window.surface.at(50, 20));
    try expect(window.surface.at(100, 60) != 0xff0000);
    try expectEqual(0xe0e0e0, window.surface.at(110, 60));
    try expectEqual(0xe0e0e0, window.surface.at(100, 70));
    try s.headless.click(window, 100, 60);
    try s.headless.click(window, 115, 60);
    try s.headless.click(window, 60, 30);
    try app.check();
    try expectEqual(1, calls);
}

var modal_setup: struct { headless: *flitz.Headless, main: *flitz.Window, dialog: *flitz.Window } = undefined;
fn useDialog(_: ?*anyopaque) void {
    const m = modal_setup;
    // Blocked, then the dialog closes.
    m.headless.click(m.main, 20, 20) catch unreachable;
    m.headless.post(m.main, .close) catch unreachable;
    m.headless.post(m.dialog, .close) catch unreachable;
}

test "exec blocks other windows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(10, 10, 80, 25), "x");
    b.widget.setCallback(countCall, null);
    const dialog: *flitz.Window = try .create(100, 50, "dialog");
    defer dialog.destroy();
    calls = 0;
    try window.show();
    modal_setup = .{ .headless = &s.headless, .main = window, .dialog = dialog };
    try app.addTimeout(0, .{ .function = useDialog });
    try dialog.exec();
    try expect(!dialog.isShown() and window.isShown());
    try expectEqual(0, calls);
    try expectEqual(null, app.modal());
    try s.headless.click(window, 20, 20);
    try app.check();
    try expectEqual(1, calls);
}

const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;

test "layout: rows, columns, stacks and what grows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const a: *flitz.Button = try .create(g, .{}, "A");
    const b: *flitz.Button = try .create(g, .{}, "Longer");
    const c: *flitz.Button = try .create(g, .{}, "C");
    const page1: *flitz.Button = try .create(g, .{}, "1");
    const page2: *flitz.Button = try .create(g, .{}, "Page 2");
    page2.widget.hide();
    try g.setLayout(layout.column(&.{
        fixed(layout.row(&.{ fixed(c), grow(layout.space), fixed(a), fixed(b) })),
        grow(layout.stack(&.{ fixed(page1), fixed(page2) })),
    }), .{});
    // The tab key follows the layout.
    try expectEqual(&c.widget, g.children.items[0]);
    try expectEqual(&page2.widget, g.children.items[4]);

    try window.show();
    try app.check();
    const small = window.widget().rect;
    const size_a = try a.widget.measure();
    const size_b = try b.widget.measure();
    try expect(size_a.w < size_b.w);
    // Spacing 5 four times in the row, around the gap, and the border.
    const size_c = try c.widget.measure();
    try expectEqual(size_c.w + size_a.w + size_b.w + 15 + 10, small.w);
    try expectEqual(2 * size_a.h + 5 + 10, small.h);
    try expectEqual(small.w, window.known_limits.min_w);
    try expect(c.widget.rect.eql(.init(5, 5, size_c.w, size_a.h)));
    try expectEqual(small.w - 5, b.widget.rect.right());
    try expect(page1.widget.rect.eql(page2.widget.rect));

    try s.headless.post(window, .{ .rect = .init(0, 0, small.w + 50, small.h + 30) });
    try app.check();
    try expectEqual(5, c.widget.rect.x);
    try expectEqual(small.w + 45, b.widget.rect.right());
    try expectEqual(size_b.w, b.widget.rect.w);
    try expectEqual(size_a.h + 30, page1.widget.rect.h);

    // Hidden ones leave no gap, and longer labels get room at once.
    a.widget.hide();
    try app.check();
    c.widget.setLabel("CCCC");
    try app.check();
    try expectEqual((try c.widget.measure()).w, c.widget.rect.w);
    try expect(size_a.w < c.widget.rect.w);
    try expectEqual(small.w + 45, b.widget.rect.right());
    // The window grows if it has to.
    c.widget.setLabel("Much much much much much longer than all of the window before");
    try app.check();
    try expect(small.w + 50 < window.widget().rect.w);
    try expect(c.widget.rect.right() + 5 <= b.widget.rect.x);

    a.widget.destroy();
    window.widget().relayout();
    try app.check();
    g.showOnly(&page2.widget);
    try expect(page2.widget.visible() and !page1.widget.visible());
}

test "layout: odd pixels, and nothing that grows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 20, "test");
    defer window.destroy();
    var b: [3]*flitz.Button = undefined;
    for (&b) |*v| {
        v.* = try .create(&window.group, .{}, "");
        v.*.widget.wanted = .{ .w = 10, .h = 20 };
    }
    const none: layout.Options = .{ .spacing = 0, .border = 0 };
    try window.group.setLayout(layout.row(&.{ grow(b[0]), grow(b[1]), grow(b[2]) }), none);
    try window.show();
    try app.check();
    try expect(b[0].widget.rect.eql(.init(0, 0, 34, 20)));
    try expect(b[1].widget.rect.eql(.init(34, 0, 33, 20)));
    try expect(b[2].widget.rect.eql(.init(67, 0, 33, 20)));
    try window.group.setLayout(layout.row(&.{ fixed(b[0]), fixed(b[1]), fixed(b[2]) }), none);
    try app.check();
    try expectEqual([3]i32{ 0, 45, 90 }, [3]i32{ b[0].widget.rect.x, b[1].widget.rect.x, b[2].widget.rect.x });
    try layout.sameWidth(&.{ &b[0].widget, &b[1].widget });
}

test "layout: labels to the left line up, nested groups are measured" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const frame: *flitz.Group = try .create(&window.group, .{}, "");
    try frame.widget.setStyle(.box, &flitz.boxes.engraved.symbol);
    const x: *flitz.Input = try .create(frame, .{}, "X");
    const name: *flitz.Input = try .create(frame, .{}, "A longer name");
    const plain: *flitz.Button = try .create(frame, .{}, "Button");
    try frame.setLayout(layout.column(&.{ fixed(x), fixed(name), fixed(plain) }), .{});
    try window.group.setLayout(layout.column(&.{grow(frame)}), .{ .border = 10 });
    try window.show();
    try app.check();
    const margin = (try name.widget.labelMargins()).left;
    try expect(40 < margin);
    try expectEqual(2 + 5 + margin, x.widget.rect.x);
    try expectEqual(x.widget.rect.x, name.widget.rect.x);
    try expectEqual(7, plain.widget.rect.x);
    const size = try frame.widget.measure();
    try expect(frame.widget.rect.eql(.init(10, 10, size.w, size.h)));
    try expectEqual(size.w + 20, window.widget().rect.w);
}

test "layout: rows that begin with a label line up" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const name: *flitz.Input = try .create(g, .{}, "A longer name");
    const hidden: *flitz.Input = try .create(g, .{}, "The longest one of all of them");
    const first: *flitz.Input = try .create(g, .{}, "X");
    const second: *flitz.Input = try .create(g, .{}, "Y");
    const plain: *flitz.Button = try .create(g, .{}, "Button");
    const beside: *flitz.Input = try .create(g, .{}, "Beside the button");
    try g.setLayout(layout.column(&.{
        fixed(name),
        fixed(layout.row(&.{ fixed(hidden), fixed(first), fixed(second) })),
        fixed(layout.row(&.{ fixed(plain), fixed(beside) })),
    }), .{});
    hidden.widget.hide();
    try window.show();
    for ([_]bool{ false, true }) |right_to_left| {
        app.setRightToLeft(right_to_left);
        try app.check();
        const margins = try name.widget.labelMargins();
        const short = try second.widget.labelMargins();
        const width = window.widget().rect.w;
        if (right_to_left) {
            try expectEqual(width - 5 - margins.right, name.widget.rect.right());
            try expectEqual(name.widget.rect.right(), first.widget.rect.right());
            try expectEqual(first.widget.rect.x - 5 - short.right, second.widget.rect.right());
            try expectEqual(width - 5, plain.widget.rect.right());
        } else {
            try expectEqual(5 + margins.left, name.widget.rect.x);
            try expectEqual(name.widget.rect.x, first.widget.rect.x);
            // Only the first one of a row.
            try expectEqual(first.widget.rect.right() + 5 + short.left, second.widget.rect.x);
            try expectEqual(5, plain.widget.rect.x);
        }
        // There is room for all of it.
        for ([_]*flitz.Input{ name, first, second, beside }) |i| try expect((try i.widget.measure()).w <= i.widget.rect.w);
        try expect(0 <= second.widget.rect.x and second.widget.rect.right() <= width);
    }
    app.setRightToLeft(false);
}

test "layout: the room between things follows the font" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const outside = window.widget();
    const a = try sizedWidget(&window.group, 30, 20);
    const inner: *flitz.Group = try .create(&window.group, .{}, "");
    const b = try sizedWidget(inner, 30, 20);
    const c = try sizedWidget(inner, 30, 20);
    try inner.setLayout(layout.row(&.{ fixed(b), fixed(c) }), .{ .border = 0, .spacing = 2 });
    try window.group.setLayout(layout.column(&.{ fixed(a), fixed(inner) }), .{});
    try window.show();
    try app.check();
    try expectRect(0, 0, 10 + 62, 10 + 45, outside);

    // Of the window only. The group inside has a style of its own.
    try outside.setStyle(.label_size, 24);
    try app.check();
    try expectRect(10, 10, 62, 20, a);
    try expectRect(10, 40, 62, 20, &inner.widget);
    try expectRect(0, 0, 20 + 62, 20 + 50, outside);
    try expectRect(32, 0, 30, 20, c);
    try inner.widget.setStyle(.label_size, 24);
    try app.check();
    try expectRect(34, 0, 30, 20, c);
    try expectEqual(20 + 64, outside.rect.w);
    // Never nothing, unless that was asked for.
    try inner.widget.setStyle(.label_size, 1);
    try app.check();
    try expectEqual(61, (try inner.widget.measure()).w);
    try expectEqual(3, outside.scaled(1) + outside.scaled(0) + inner.widget.scaled(1));

    // From a theme it goes to all of them.
    const second: *flitz.Window = try .create(0, 0, "test");
    defer second.destroy();
    const d = try sizedWidget(&second.group, 30, 20);
    const e = try sizedWidget(&second.group, 30, 20);
    try second.group.setLayout(layout.row(&.{ fixed(d), fixed(e) }), .{});
    try second.show();
    try app.check();
    const old_size = flitz.Style.default.label_size;
    flitz.Style.default.label_size = 18;
    defer flitz.Style.default.label_size = old_size;
    app.restyle();
    try app.check();
    try expectRect(8, 8, 30, 20, d);
    try expectEqual(46, e.rect.x);
    try expectEqual(16 + 60 + 8, second.widget().rect.w);
}

test "bars and packed groups: the room between things follows the font" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const g = &p.group;
    const top = try sizedWidget(g, 50, 20);
    const left = try sizedWidget(g, 30, 10);
    const center = try sizedWidget(g, 100, 60);
    try p.pack(.left, left);
    try p.fill(center);
    p.spacing = 2;
    p.border = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 };
    try g.widget.setStyle(.label_size, 24);
    const bar: *flitz.ToolBar = try .create(&window.group, .{});
    const x = try sizedWidget(&bar.group, 30, 40);
    const y = try sizedWidget(&bar.group, 30, 40);
    try bar.group.widget.setStyle(.label_size, 24);
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(bar) }), .{ .border = 0, .spacing = 0 });
    try window.show();
    try app.check();
    try expectRect(2, 4, 134, 20, top);
    try expectRect(2, 28, 30, 60, left);
    try expectRect(36, 28, 100, 60, center);
    try expectRect(0, 0, 142, 96, &g.widget);
    try expectRect(4, 4, 30, 40, x);
    try expectRect(38, 4, 30, 40, y);
    try expectEqual(48, bar.group.widget.rect.h);
}

const Typist = struct {
    s: *Setup,
    window: *flitz.Window,

    fn text(t: Typist, string: []const u8) !void {
        for (string) |*c| {
            try t.s.headless.post(t.window, .{ .key = .{ .key = .char(c.*), .down = true, .text = c[0..1] } });
            try app.check();
        }
    }
    fn key(t: Typist, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try t.s.headless.post(t.window, .{ .key = .{ .key = k, .down = true, .modifiers = modifiers } });
        try app.check();
    }
};
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const key_x: flitz.event.Key = .char('x');
const key_v: flitz.event.Key = .char('v');
const shift: flitz.event.Modifiers = .{ .shift = true };

test "typing, undo, copy and paste" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const other: *flitz.Button = try .create(&window.group, .init(200, 10, 80, 25), "&hello");
    other.widget.setCallback(countCall, null);
    const input: *flitz.Input = try .create(&window.group, .init(50, 10, 120, 25), "Text");
    input.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Fields are preferred, and letters go there instead of to the button.
    try expect(input.widget.isFocused());
    const t: Typist = .{ .s = &s, .window = window };
    const same = testing.expectEqualStrings;
    try t.text("hello world");
    try same("hello world", input.text());
    try expectEqual(0, calls);

    try t.key(.left, .{ .ctrl = true, .shift = true });
    try same("world", input.selected());
    try t.key(.char('x'), ctrl);
    try same("hello ", input.text());
    try t.key(.char('v'), ctrl);
    try t.key(.char('v'), ctrl);
    try same("hello worldworld", input.text());
    // Changes that touch are undone together, as in the C++ version.
    try t.key(.char('z'), ctrl);
    try same("", input.text());
    try t.key(.char('y'), ctrl);
    try same("hello worldworld", input.text());
    try t.key(.home, .{});
    try t.text("X");
    try t.key(.char('z'), ctrl);
    try same("hello worldworld", input.text());
    try t.key(.char('z'), .{ .ctrl = true, .shift = true });
    try same("Xhello worldworld", input.text());

    try input.setText("a\u{e9}\u{20ac}b");
    try t.key(.left, .{});
    try t.key(.backspace, .{});
    try same("a\u{e9}b", input.text());
    try t.key(.backspace, .{});
    try t.key(.delete, .{});
    try t.key(.delete, .{});
    try same("a", input.text());
    try t.key(.home, .{});
    try t.key(.left, .{});
    try t.key(.backspace, .{});
    try t.key(.end, shift);
    try same("a", input.selected());

    // Also when the system sends text by itself.
    try s.headless.post(window, .{ .text = "\u{fc}" });
    try app.check();
    try same("\u{fc}", input.text());

    // Calls back when the focus leaves, once.
    try expectEqual(0, calls);
    try t.key(.tab, .{});
    try expect(other.widget.isFocused());
    try expectEqual(1, calls);
    try t.key(.tab, shift);
    try same("\u{fc}", input.selected());
    try expectEqual(1, calls);

    input.kind = .secret;
    try t.key(.char('c'), ctrl);
    try same("world", s.headless.clipboards.get(.clipboard).items);
    input.kind = .normal;

    // The mouse: a double click takes the word, and copies it for the middle button.
    try input.setText("one two");
    try s.headless.click(window, 57, 20);
    try s.headless.click(window, 57, 20);
    try app.check();
    try same("one", input.selected());
    try same("one", s.headless.clipboards.get(.primary).items);
}

test "several lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(10, 10, 100, 60), "");
    input.kind = .multiline;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const t: Typist = .{ .s = &s, .window = window };
    try t.text("first");
    try t.key(.enter, .{});
    try t.text("ab");
    try t.key(.enter, .{});
    try t.text("third line");
    try testing.expectEqualStrings("first\nab\nthird line", input.text());
    try t.key(.home, .{});
    try expectEqual(9, input.cursor);
    try t.key(.end, .{});
    try t.key(.up, .{});
    try expectEqual(8, input.cursor);
    // Remembers where it was.
    try t.key(.up, .{});
    try expectEqual(5, input.cursor);
    try t.key(.home, ctrl);
    try t.key(.down, shift);
    try testing.expectEqualStrings("first\n", input.selected());
    for ([_]flitz.event.Key{ .page_down, .page_down, .page_up, .page_up, .up, .down }) |k| try t.key(k, .{});

    input.kind = .word_wrap;
    try input.setText("some words that do not fit into one line at all, nor into the few that can be seen at once");
    try app.check();
    try expect(10 < try countDark(window, .init(12, 40, 90, 14)));
    try t.key(.end, .{});
    try expect(5 < input.cursor and input.cursor < 25);
    try t.key(.down, .{});
    try expect(20 < input.cursor);
    try t.key(.end, ctrl);
    try app.check();
    try expect(0 < input.scroll_y);
}

fn countDark(window: *flitz.Window, r: flitz.Rectangle) !u32 {
    var n: u32 = 0;
    for (0..@intCast(r.h)) |y| for (0..@intCast(r.w)) |x| {
        const p = window.surface.at(@intCast(r.x + @as(i32, @intCast(x))), @intCast(r.y + @as(i32, @intCast(y))));
        n += @intFromBool(p & 0xff < 0x60);
    };
    return n;
}

const MenuTest = struct {
    s: Setup,
    window: *flitz.Window,
    menu: *flitz.Menu,
    open: *flitz.Widget,
    wrap: *flitz.Widget,
    deep: *flitz.Widget,

    fn start(m: *MenuTest, look: flitz.Menu.Look) !void {
        try m.s.start();
        m.window = try .create(300, 200, "test");
        m.menu = try .create(look, &m.window.group, .init(0, 0, if (look == .context) 300 else 150, if (look == .context) 200 else 24), "");
        const callback: flitz.Widget.Callback = .{ .function = countCall };
        m.open = try m.menu.add("&File/&Open", .{ .key = .char('o'), .ctrl = true }, callback);
        _ = try m.menu.add("File/&Close", null, null);
        _ = try m.menu.add("&Edit/&Undo", null, null);
        m.wrap = try m.menu.add("Edit/&Wrap", null, callback);
        m.wrap.type = .toggle;
        m.deep = try m.menu.add("Edit/More/&Deep", null, callback);
        calls = 0;
        try m.window.show();
        try m.s.headless.post(m.window, .focus_in);
        try app.check();
    }
    fn end(m: *MenuTest) void {
        m.window.destroy();
        flitz.deinit();
    }
    fn post(m: *MenuTest, incoming: flitz.platform.Incoming) !void {
        try m.s.headless.post(m.window, incoming);
    }
    fn mouse(m: *MenuTest, x: i32, y: i32, down: ?bool) !void {
        const at: flitz.platform.Incoming.Pointer = .{ .x = x, .y = y };
        try m.post(.{ .pointer_move = at });
        if (down) |d| try m.post(.{ .button = .{ .at = at, .button = .left, .down = d, .time_ms = 0 } });
    }
    fn key(m: *MenuTest, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try m.post(.{ .key = .{ .key = k, .down = true, .modifiers = modifiers } });
    }
};

test "menu bar" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try expectEqual(2, m.menu.group.children.items.len);
    const file = m.menu.barItem(0);
    const edit = m.menu.barItem(1);
    try expect(edit.x == file.right());
    const inside_edit = edit.x + 10;

    // Hold the button down all the way.
    try m.mouse(file.x + 5, 10, true);
    try m.mouse(inside_edit, 10, null);
    try m.mouse(inside_edit, 24 + 24, false);
    try app.check();
    try expectEqual(1, calls);
    try expect(m.wrap.flags.state);
    try expectEqual(m.wrap, m.menu.current().?);
    // Everything is as before.
    try expectEqual(1, app.windows.items.len);
    try expectEqual(null, app.modal());
    try expect(!m.s.headless.grabbed);

    // One click opens, another chooses.
    try m.s.headless.click(m.window, file.x + 5, 10);
    try m.s.headless.click(m.window, file.x + 10, 24 + 8);
    try app.check();
    try expectEqual(2, calls);
    // Clicking the title twice, or elsewhere, chooses nothing.
    for ([_][2]i32{ .{ file.x + 5, 10 }, .{ 200, 150 } }) |at| {
        try m.s.headless.click(m.window, file.x + 5, 10);
        try m.s.headless.click(m.window, at[0], at[1]);
        try app.check();
        try expectEqual(1, app.windows.items.len);
    }
    try expectEqual(2, calls);

    // Keys: ctrl+O, and alt+E down down down right enter.
    try m.key(.char('o'), ctrl);
    try app.check();
    try expectEqual(3, calls);
    try m.key(.char('e'), .{ .alt = true });
    for ([_]flitz.event.Key{ .down, .down, .down, .right, .enter }) |k| try m.key(k, .{});
    try app.check();
    try expectEqual(4, calls);
    try expectEqual(m.deep, m.menu.current().?);
    // Letters.
    try m.key(.char('e'), .{ .alt = true });
    try m.post(.{ .key = .{ .key = .char('w'), .down = true, .text = "w" } });
    try app.check();
    try expectEqual(5, calls);
    try expect(!m.wrap.flags.state);
    try m.key(.char('f'), .{ .alt = true });
    try m.key(.escape, .{});
    try app.check();
    try expect(m.window.isShown());
}

test "a menu closes when the grab is lost" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try m.key(.char('e'), .{ .alt = true });
    try m.key(.down, .{});
    try m.post(.focus_out);
    try m.post(.grab_lost);
    try app.check();
    try expectEqual(1, app.windows.items.len);
    try expect(!m.s.headless.grabbed);
    try expectEqual(0, calls);
    // Means nothing without a menu.
    try m.post(.grab_lost);
    try app.check();
    try expect(m.window.isShown());
}

test "choice" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const choice: *flitz.Menu = try .create(.choice, &window.group, .init(100, 100, 100, 24), "Pick");
    choice.widget().setCallback(countCall, null);
    for ([_][]const u8{ "One", "Two", "Three" }) |name| _ = try choice.add(name, null, null);
    try expectEqual(0, choice.value().?);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.down, .{});
    try expectEqual(1, choice.value().?);
    try expectEqual(1, calls);
    // The current item is over the choice, so the next is below it.
    try s.headless.click(window, 110, 112);
    try s.headless.click(window, 110, 112 + 18);
    try app.check();
    try expectEqual(2, choice.value().?);
    try expectEqual(2, calls);
    try s.headless.click(window, 110, 112);
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true } });
    try app.check();
    try expectEqual(2, choice.value().?);
    try expectEqual(2, calls);

    // Opened with a key: the system then tells that the mouse is elsewhere, which is no reason to go away from the item.
    // If the user really moves it, that counts, also when it comes into the menu.
    for ([_]enum { stays, moves, comes_in }{ .stays, .moves, .comes_in }, [_]usize{ 1, 0, 2 }, 0..) |what, wanted, i| {
        choice.setValue(0);
        try expect(choice.widget().takeFocus());
        // It was elsewhere before.
        try s.headless.post(window, .pointer_leave);
        try s.headless.post(window, .{ .key = .{ .key = .space, .down = true, .text = " " } });
        try s.headless.post(window, .{ .pointer_enter = .{ .x = -50, .y = -50 - 10 * @as(i32, @intCast(i)) } });
        switch (what) {
            .stays => {},
            .moves => try s.headless.post(window, .{ .pointer_move = .{ .x = -50, .y = -90 } }),
            .comes_in => {
                try s.headless.post(window, .pointer_leave);
                try s.headless.post(window, .{ .pointer_enter = .{ .x = 110, .y = 112 + 2 * 18 } });
            },
        }
        if (what != .comes_in) try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
        try s.headless.post(window, .{ .key = .{ .key = .enter, .down = true } });
        try app.check();
        try expectEqual(wanted, choice.value().?);
        try expect(!s.headless.grabbed);
    }
}

fn closeAll(w: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
    w.topWindow().?.group.clear();
}

test "context menu, and a callback that destroys the menu" {
    var m: MenuTest = undefined;
    try m.start(.context);
    defer m.end();
    m.open.callback.function = closeAll;
    // The left button is for others.
    try m.s.headless.click(m.window, 100, 100);
    try app.check();
    try expectEqual(1, app.windows.items.len);
    const at: flitz.platform.Incoming.Pointer = .{ .x = 100, .y = 100 };
    for ([_]bool{ true, false }) |down| try m.post(.{ .button = .{ .at = at, .button = .right, .down = down, .time_ms = 0 } });
    for ([_]flitz.event.Key{ .down, .right, .enter }) |k| try m.key(k, .{});
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(0, m.window.group.children.items.len);
}

fn destroyData(data: ?*anyopaque) void {
    const w: *flitz.Widget = @ptrCast(@alignCast(data.?));
    w.destroy();
}

test "a menu that disappears while it is open" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try app.addTimeout(0, .{ .function = destroyData, .data = m.menu.widget() });
    try m.key(.char('f'), .{ .alt = true });
    try app.check();
    try expectEqual(1, app.windows.items.len);
    try expectEqual(null, app.modal());
    try expect(!m.s.headless.grabbed);
}

var tall: struct { s: *Setup, window: *flitz.Window, top: i32, last: i32 } = undefined;
fn lookAtTall(_: ?*anyopaque) void {
    tall.top = app.windows.items[0].widget().rect.y;
    tall.s.headless.post(tall.window, .{ .key = .{ .key = .char('z'), .down = true, .text = "z" } }) catch unreachable;
    app.addTimeout(0, .{ .function = lookAgain }) catch unreachable;
}
fn lookAgain(_: ?*anyopaque) void {
    tall.last = app.windows.items[0].widget().rect.bottom();
    // At the top edge of the screen it scrolls back.
    for (0..3) |i| tall.s.headless.post(tall.window, .{ .pointer_move = .{ .x = 20 + @as(i32, @intCast(i)), .y = 0 } }) catch unreachable;
    tall.s.headless.post(tall.window, .{ .key = .{ .key = .enter, .down = true } }) catch unreachable;
}

test "a menu that is taller than the screen scrolls" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.screen_rect = .sized(300, 200);
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const m: *flitz.Menu = try .create(.button, &window.group, .init(10, 10, 100, 24), "&Menu");
    m.widget().setCallback(countCall, null);
    for (0..30) |_| _ = try m.add("item", null, null);
    // Two of them, so that the letter only selects.
    _ = try m.add("z1", null, null);
    _ = try m.add("z2", null, null);
    calls = 0;
    try window.show();
    try app.check();
    tall = .{ .s = &s, .window = window, .top = -1, .last = -1 };
    try app.addTimeout(0, .{ .function = lookAtTall });
    try s.headless.post(window, .{ .key = .{ .key = .char('m'), .down = true, .text = "m" } });
    try app.check();
    try expectEqual(0, tall.top);
    try expect(200 <= tall.last and tall.last < 240);
    try expectEqual(1, calls);
    try expect(m.value().? < 30);
}

test "check, radio and return buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const g = &window.group;
    const check: *flitz.Button = try .createCheck(g, .init(10, 10, 100, 20), "Check");
    const a: *flitz.Button = try .createRadio(g, .init(10, 40, 100, 20), "A");
    const b: *flitz.Button = try .createRadio(g, .init(10, 60, 100, 20), "B");
    const ok: *flitz.Button = try .createReturn(g, .init(10, 100, 100, 25), "OK");
    ok.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(0xffffff, window.surface.at(20, 20));
    try s.headless.click(window, 90, 20);
    try s.headless.click(window, 20, 50);
    try s.headless.click(window, 20, 70);
    try app.check();
    try expect(check.value() and !a.value() and b.value());
    var black = false;
    for (14..26) |x| black = black or window.surface.at(@intCast(x), 20) == 0;
    try expect(black);
    // There is no default button if the focus wants the key, as for any button.
    try expect(ok.widget.isFocused());
    try press(&s, window, .enter, "\r");
    try expectEqual(1, calls);
    ok.widget.setLabel("&OK");
    try expect(check.widget.takeFocus());
    try press(&s, window, .char('o'), "o");
    try expectEqual(2, calls);
    ok.widget.setLabel("OK");
    // Room for the mark and the label.
    const plain: *flitz.Button = try .create(g, .{}, "OK");
    try expectEqual((try plain.widget.measure()).w + 27, (try ok.widget.measure()).w);
    try expect(14 + 30 < (try check.widget.measure()).w);
}

test "slider: the mouse, keys and the scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    // The knob has 100 pixels to move.
    const h: *flitz.Slider = try .create(.horizontal, &window.group, .init(10, 10, 112, 20), "");
    const v: *flitz.Slider = try .create(.vertical, &window.group, .init(150, 10, 20, 112), "");
    h.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    h.setRange(0, 100, 1);
    v.setRange(0, 100, 1);
    try app.check();
    try expectEqual(0, calls);

    // Holding the knob does not move it, dragging moves it along.
    try mouse(&s, window, 13, 15, true);
    try expectEqual(0, h.value());
    try moveTo(&s, window, 43, 15);
    try expectEqual(30, h.value());
    try expectEqual(1, calls);
    try moveTo(&s, window, 500, 15);
    try expectEqual(100, h.value());
    try moveTo(&s, window, -500, 15);
    try expectEqual(0, h.value());
    try mouse(&s, window, -500, 15, false);
    // Beside the knob it comes to the mouse.
    try mouse(&s, window, 66, 15, true);
    try expectEqual(50, h.value());
    try mouse(&s, window, 66, 15, false);
    // At the top is the maximum.
    try mouse(&s, window, 160, 16, true);
    try expectEqual(100, v.value());
    try mouse(&s, window, 160, 16, false);

    h.widget.when = .{ .release = true };
    calls = 0;
    try mouse(&s, window, 100, 15, true);
    try expectEqual(0, calls);
    try mouse(&s, window, 100, 15, false);
    try expectEqual(1, calls);

    h.widget.when = .{ .changed = true };
    h.setValue(50);
    try expect(h.widget.takeFocus());
    try press(&s, window, .right, "");
    try expectEqual(51, h.value());
    try press(&s, window, .home, "");
    try expectEqual(0, h.value());
    h.setRange(100, 0, 1);
    try press(&s, window, .right, "");
    try expectEqual(0, h.value()); // To the right are smaller values now.
    try press(&s, window, .left, "");
    try expectEqual(1, h.value());

    // Every kind of scale can go to every place and back.
    const ranges = [_][2]f64{ .{ 0, 1 }, .{ 1, 1000 }, .{ -5, 5 }, .{ -10, -1 }, .{ 1, 0 }, .{ -3, 0 }, .{ 2, 2 } };
    for (ranges) |range| for ([_]bool{ false, true }) |logarithmic| for ([_]*flitz.Slider{ h, v }) |slider| {
        slider.setRange(range[0], range[1], 0);
        slider.logarithmic = logarithmic;
        slider.ticks = .{ .above = true, .below = true };
        slider.setValue(range[0]);
        const start = if (slider == h) flitz.Rectangle.init(10, 15, 0, 0) else flitz.Rectangle.init(160, 10, 0, 0);
        var before: ?f64 = null;
        for (0..11) |i| {
            const d: i32 = @intCast(i * 10 + 6);
            const x = if (slider == h) start.x + d else start.x;
            const y = if (slider == h) start.y else start.y + d;
            try mouse(&s, window, x, y, true);
            const now = slider.value();
            try expect(@min(range[0], range[1]) <= now and now <= @max(range[0], range[1]));
            // As far along as the mouse, to a pixel.
            if (range[0] != range[1]) try expect(@abs(slider.position(now, 112) - (d - 6)) <= 1);
            if (before) |b| try expect(b != now or range[0] == range[1]);
            before = now;
            try mouse(&s, window, x, y, false);
        }
    };
}

test "a callback at the release may destroy a slider" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    calls = 0;
    const slider: *flitz.Slider = try .create(.horizontal, &window.group, .init(10, 10, 112, 20), "");
    slider.widget.setCallback(destroyIt, null);
    const bar: *flitz.Scrollbar = try .create(.vertical, &window.group, .init(150, 0, 15, 200));
    bar.set(0, 10, 100);
    bar.slider.widget.setCallback(destroyIt, null);
    const number: *flitz.ValueInput = try .create(&window.group, .init(10, 100, 100, 24), "");
    number.group.widget.setCallback(destroyIt, null);
    for ([_]*flitz.Widget{ &slider.widget, &bar.slider.widget, &number.group.widget }) |w| w.when = .{ .release = true };
    try window.show();
    for ([_][2]i32{ .{ 90, 20 }, .{ 157, 195 }, .{ 105, 104 } }) |at| {
        try s.headless.click(window, at[0], at[1]);
        try app.check();
    }
    try expectEqual(3, calls);
    try expectEqual(0, window.group.children.items.len);
}

test "scrollbar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 200, "test");
    defer window.destroy();
    const bar: *flitz.Scrollbar = try .create(.vertical, &window.group, .init(0, 0, 15, 200));
    bar.slider.widget.setCallback(countCall, null);
    bar.slider.number.line_size = 10;
    bar.set(0, 200, 1000);
    calls = 0;
    try window.show();
    try app.check();
    try expectEqual(34, bar.slider.knob);
    try s.headless.click(window, 7, 195);
    try app.check();
    try expectEqual(10, bar.value());
    try expectEqual(1, calls);
    try s.headless.click(window, 7, 180); // Below the knob, a page.
    try app.check();
    try expectEqual(200, bar.value());
    try s.headless.click(window, 7, 5);
    try app.check();
    try expectEqual(190, bar.value());
    try wheel(&s, window, 7, 100, 1);
    try expectEqual(220, bar.value());
    try wheel(&s, window, 7, 100, -100);
    try expectEqual(30, bar.value()); // At most a page.

    // Holding an arrow goes on, until the mouse leaves it.
    bar.set(0, 200, 1000);
    try moveTo(&s, window, 7, 195);
    try mouse(&s, window, 7, 195, true);
    const w = &bar.slider.widget;
    try expectEqual(10, bar.value());
    _ = w.handle(.timeout);
    try expectEqual(20, bar.value());
    try moveTo(&s, window, 7, 100);
    _ = w.handle(.timeout);
    try expectEqual(20, bar.value());
    try mouse(&s, window, 7, 100, false);
    // A knob can be dragged to the end.
    try mouse(&s, window, 7, 25, true);
    try moveTo(&s, window, 7, 400);
    try expectEqual(800, bar.value());
    try mouse(&s, window, 7, 400, false);
    // Something that fits.
    bar.set(0, 200, 50);
    try expectEqual(170, bar.slider.knob);
    try s.headless.click(window, 7, 195);
    try app.check();
    try expectEqual(0, bar.value());
}

test "a number that is typed or changed with the buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const n: *flitz.ValueInput = try .create(&window.group, .init(50, 10, 100, 24), "N:");
    const w = &n.group.widget;
    w.setCallback(countCall, null);
    try n.setRange(0, 10, 0.5);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try std.testing.expectEqualStrings("0.0", n.input.text());
    try expect(n.input.widget.isFocused());

    n.input.select(0, 99);
    for ("2x.5") |c| try press(&s, window, .char(c), &.{c});
    try std.testing.expectEqualStrings("2.5", n.input.text()); // Not the x.
    try expectEqual(2.5, n.value());
    try expectEqual(2, calls); // "2." is the same as "2".
    try press(&s, window, .up, "");
    try expectEqual(3, n.value());
    try std.testing.expectEqualStrings("3.0", n.input.text());
    try s.headless.click(window, 145, 14);
    try app.check();
    try expectEqual(3.5, n.value());
    try s.headless.click(window, 145, 30);
    try s.headless.click(window, 145, 30);
    try app.check();
    try expectEqual(2.5, n.value());
    // Typing may leave the range, the buttons may not.
    n.input.select(0, 99);
    for ("9.8") |c| try press(&s, window, .char(c), &.{c});
    try press(&s, window, .up, "");
    try expectEqual(10, n.value());

    // Only when done.
    w.when = .{ .release = true };
    const other: *flitz.Input = try .create(&window.group, .init(50, 50, 100, 24), "");
    calls = 0;
    n.input.select(0, 99);
    for ("42") |c| try press(&s, window, .char(c), &.{c});
    try expectEqual(0, calls);
    try expect(other.widget.takeFocus());
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(42, n.value());
    w.when = .{ .enter_key = true };
    try expect(n.input.widget.takeFocus());
    n.input.select(0, 99);
    try press(&s, window, .char('5'), "5");
    try expectEqual(1, calls);
    try press(&s, window, .enter, "\r");
    try expectEqual(2, calls);
    try expect(other.widget.takeFocus());
    try app.check();
    try expectEqual(2, calls);
    try n.setValue(42);
    // Without the focus the wheel does nothing.
    try wheel(&s, window, 70, 20, 1);
    try expectEqual(42, n.value());
    // Buttons begin from text that did not call back yet.
    try expect(n.input.widget.takeFocus());
    try n.setRange(0, 100, 1);
    n.input.select(0, 99);
    try press(&s, window, .char('7'), "7");
    try s.headless.click(window, 145, 14);
    try app.check();
    try expectEqual(8, n.value());
}

test "scroll group" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 200, 100), "");
    const top: *flitz.Button = try .create(scroll.content, .init(0, 0, 50, 20), "top");
    const low: *flitz.Button = try .create(scroll.content, .init(0, 280, 50, 20), "low");
    top.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    const down = &scroll.area.vertical_bar.slider.widget;
    const across = &scroll.area.horizontal_bar.slider.widget;
    try expect(down.visible() and !across.visible());
    try expect(down.rect.eql(.init(185, 0, 15, 100)));
    try s.headless.click(window, 10, 10);
    try app.check();
    try expectEqual(1, calls);

    try wheel(&s, window, 100, 50, 1);
    try expectEqual(48, scroll.area.y);
    try expectEqual(-48, scroll.content.widget.rect.y);
    // It is out of sight.
    try s.headless.click(window, 10, 10);
    try app.check();
    try expectEqual(1, calls);
    try scroll.reveal(&low.widget);
    try app.check();
    try expectEqual(200, scroll.area.y);
    try expectEqual(200, scroll.area.vertical_bar.value());
    const corner = window.surface.at(0, 80);
    try expect(corner != window.surface.at(100, 90));
    try wheel(&s, window, 100, 50, 1);
    try expectEqual(200, scroll.area.y);

    // The other bar is needed when it takes away room.
    low.widget.resize(.init(0, 280, 190, 20));
    scroll.content.forgetSizes();
    try app.check();
    try expect(across.visible());
    try expect(scroll.area.view.eql(.init(0, 0, 185, 85)));
    // Then neither.
    low.widget.hide();
    try app.check();
    try expect(!down.visible() and !across.visible());
    try expectEqual(0, scroll.area.y);
    try expect(scroll.area.view.eql(.init(0, 0, 200, 100)));
}

test "scroll group with a layout" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .{}, "");
    scroll.area.horizontal = .never;
    var cells: [40]flitz.layout.Cell = undefined;
    for (&cells) |*c| c.* = .{ .layout = .{ .widget = &(try flitz.Button.create(scroll.content, .{}, "Button")).widget }, .grows = false };
    try scroll.content.setLayout(flitz.layout.column(&cells), .{});
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(scroll)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // Not as high as everything in it.
    try expectEqual(150, window.widget().rect.h);
    const first = scroll.content.children.items[0];
    const wide = first.rect.w;
    try expectEqual(scroll.area.view.w - 10, wide);
    try s.headless.post(window, .{ .rect = .init(0, 0, window.widget().rect.w + 60, 150) });
    try app.check();
    try expectEqual(wide + 60, first.rect.w);
}

test "progress bar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 40, "test");
    defer window.destroy();
    const p: *flitz.ProgressBar = try .create(.horizontal, &window.group, .init(0, 0, 104, 20), "");
    p.shows_percent = false;
    try window.show();
    p.setValue(50);
    try app.check();
    const blue = flitz.Color.blue.pixel();
    try expectEqual(blue, window.surface.at(51, 10));
    try expectEqual(0xffffff, window.surface.at(53, 10));
    p.setValue(500);
    try app.check();
    try expectEqual(1, p.done());
}

test "layout: every kind of widget gets the size it measures" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    testing.allocator.free(try checkEveryWidget(null));
}

/// Returns the pixels. A theme is used while the window is open, and taken away again without "true". Or the text gets another size.
fn checkEveryWidget(change: ?helpers.Change) anyerror![]u32 {
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const down: *flitz.Scrollbar = try .create(.vertical, g, .{});
    const across: *flitz.Scrollbar = try .create(.horizontal, g, .{});
    const slider: *flitz.Slider = try .create(.horizontal, g, .{}, "");
    const upright: *flitz.Slider = try .create(.vertical, g, .{}, "");
    const bar: *flitz.ProgressBar = try .create(.horizontal, g, .{}, "");
    const number: *flitz.ValueInput = try .create(g, .{}, "");
    const meter: *flitz.Meter = try .create(.horizontal, g, .{}, "");
    meter.shows_scale = true;
    try meter.setZones(&.{.{ .from = 80, .color = .red }});
    const upright_meter: *flitz.Meter = try .create(.vertical, g, .{}, "");
    upright_meter.setValue(30);
    const scroll: *flitz.ScrollGroup = try .create(g, .{}, "");
    _ = try flitz.Button.create(scroll.content, .init(0, 0, 80, 500), "tall");
    const check: *flitz.Button = try .createCheck(g, .{}, "Check");
    const radio: *flitz.Button = try .createRadio(g, .{}, "Radio");
    const ok: *flitz.Button = try .createReturn(g, .{}, "OK");
    const combo: *flitz.ComboBox = try .create(g, .{}, "");
    try combo.add("something long to choose from the list");
    const around: *flitz.PackedGroup = try .create(g, .{});
    try around.pack(.left, try flitz.Button.create(&around.group, .{}, "Left"));
    try around.fill(try flitz.Input.create(&around.group, .{}, "Name:"));
    const flow: *flitz.FlowGroup = try .create(g, .{});
    for ([_][]const u8{ "One", "Another one", "The third" }) |name| _ = try flitz.Button.createCheck(&flow.group, .{}, name);
    flow.least_per_line = 2;
    const closing: *flitz.BarGroup = try .create(g, .init(0, 0, 90, 30), "Bar");
    const arrow: *flitz.Button = try .createArrow(g, .{}, "Arrow");
    const section: *flitz.SectionGroup = try .create(g, .{}, "Section");
    _ = try flitz.Button.create(section.inside, .init(0, 0, 80, 25), "Inside");
    const shut: *flitz.SectionGroup = try .create(g, .{}, "Shut");
    _ = try flitz.Button.create(shut.inside, .init(0, 0, 80, 25), "Inside");
    try expect(shut.setOpen(false));
    const popover: *flitz.Popover = try .create(g, .{}, "Popover");
    const opener: *flitz.Button = try .createOpener(g, .{}, "Opens");
    const commands: *flitz.Menu = try .create(.button, g, .{}, "Commands");
    _ = try commands.add("One", null, null);
    const finder: *flitz.CommandFinder = try .create(g, .{}, "Find", commands);
    const status: *flitz.StatusBar = try .create(g, .{});
    const shown: *flitz.TextDisplay = try .create(g, .{}, "");
    shown.rows = 4;
    const edited: *flitz.TextDisplay = try .createEditor(g, .{}, "");
    edited.rows = 4;
    edited.showLineNumbers(true);
    const dial: *flitz.Dial = try .create(.knob, g, .{}, "Dial");
    const roller: *flitz.ThumbWheel = try .create(.vertical, g, .{}, "");
    const flat_roller: *flitz.ThumbWheel = try .create(.horizontal, g, .{}, "");
    const plain_number: *flitz.ValueOutput = try .create(g, .{}, "Number:");
    const both: *flitz.ValueSlider = try .create(.horizontal, g, .{}, "Both:");
    const both_upright: *flitz.ValueSlider = try .create(.vertical, g, .{}, "");
    const clock: *flitz.Clock = try .create(g, .{}, "");
    const gpu: *flitz.GpuView = try .create(g, .{}, "Nothing");
    const picture: *flitz.Picture = try .create(g, .{});
    try picture.setBytes(@embedFile("testdata/moving.gif"));
    // This compares what it draws at different times.
    picture.pause();
    const light: *flitz.Button = try .createLight(g, .{}, "Light");
    const flat: *flitz.Button = try .createHighlight(g, .{}, "Flat");
    const again: *flitz.Button = try .createRepeat(g, .{}, "Again");
    const cycle: *flitz.Menu = try .create(.cycle, g, .{}, "Cycle:");
    _ = try cycle.add("something", null, null);
    const wizard: *flitz.WizardGroup = try .create(g, .{});
    _ = try flitz.Button.create(&wizard.group, .{}, "Page");
    const digits: *flitz.Input = try .createNumeric(g, .{}, "Digits:");
    const file: *flitz.FileInput = try .create(g, .{}, "File:");
    const terminal: *flitz.AnsiWidget = try .create(g, .{}, "");
    terminal.rows = 3;
    const help: *flitz.HelpView = try .create(g, .{}, "");
    help.rows = 4;
    const colors: *flitz.ColorMap = try .create(g, .{}, "");
    const calendar: *flitz.Calendar = try .create(g, .{}, "");
    const font_list: *flitz.FontChooser = try .create(g, .{}, "");
    const date: *flitz.DateInput = try .create(g, .{}, "Date:");
    const dates: *flitz.DateInput = try .createPeriod(g, .{}, "Dates:");
    const time: *flitz.TimeInput = try .create(g, .{}, "Time:");
    const keys: *flitz.ShortcutInput = try .create(g, .{}, "Keys:");
    keys.setValue(.{ .key = .f5 });
    const range: *flitz.RangeSlider = try .create(.horizontal, g, .{}, "");
    const range_upright: *flitz.RangeSlider = try .create(.vertical, g, .{}, "");
    range.setValues(0.2, 0.6);
    const chosen_color: *flitz.ColorInput = try .create(g, .{}, "Color:");
    try chosen_color.setValue(.red);
    const tools: *flitz.ToolBar = try .create(g, .{});
    _ = try flitz.Button.createHighlight(&tools.group, .{}, "New");
    _ = try flitz.Divider.create(&tools.group);
    _ = try flitz.Button.create(&tools.group, .{}, "Open");
    const telling: *flitz.MessageBar = try .create(g, .{});
    try telling.open("Something has changed", .{ .kind = .warning, .buttons = &.{"Look"} });
    const finding: *flitz.FindBar = try .create(g, .{}, edited);
    try finding.open(true);
    const table: *flitz.Table = try .create(g, .{}, "");
    try table.setColumns(&.{ .{ .label = "One", .width = 50 }, .{ .label = "Two", .width = 60 } });
    table.rows = 3;
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(g, .{}, 5);
    orders.table.rows = 2;
    const chart: *flitz.Chart = try .create(g, .{}, "");
    try chart.setNames(&.{ "One", "Two" });
    for ([_][]const u8{ "First", "Second" }) |name| _ = try chart.addSeries(name, &.{ 3, 4.5 });
    const properties: *flitz.PropertyList = try .create(g, .{});
    _ = try properties.addHeading("Heading");
    _ = try properties.add("Name", try flitz.Input.create(&properties.group, .{}, ""));
    const slides: *flitz.Button = try .createSwitch(g, .{}, "Switch");
    const split: *flitz.SplitButton = try .create(g, .{}, "Split");
    _ = try split.menu.add("Other", null, null);
    const tags: *flitz.TagInput = try .create(g, .{}, "");
    for ([_][]const u8{ "one", "two" }) |tag| try expect(try tags.add(tag));
    const periods: *flitz.ChoiceBar = try .create(g, .{}, "");
    for ([_][]const u8{ "Day", "Month" }) |name| _ = try periods.add(name);
    periods.choose(1);
    const viewer: *flitz.PictureView = try .create(g, .{}, "");
    viewer.setImage(.{ .width = 3, .height = 2, .rgba = try testing.allocator.dupe(u8, &@as([24]u8, @splat(200))) });
    const icons: *flitz.IconView = try .create(g, .{}, "");
    icons.wanted_rows = 1;
    var things: Things = .{ .count = 9 };
    try icons.setSource(things.source());
    const documents: *flitz.TabGroup = try .create(g, .{});
    documents.keeps_width = true;
    var closer: TabCloser = .{};
    documents.closing = closer.closing();
    for ([_][]const u8{ "One text", "Another text", "And a third one that is long" }) |name| {
        _ = try flitz.Button.create(&documents.group, .{}, name);
    }
    const belongs: *flitz.Label = try .create(g, "Belongs to it", &check.widget);
    const leads: *flitz.Label = try .createLeading(g, "In front:", &check.widget);
    const cells = [_]flitz.layout.Cell{
        fixed(colors),
        fixed(calendar),
        fixed(dates),
        fixed(font_list),
        fixed(date),
        fixed(time),
        fixed(keys),
        fixed(finding),
        fixed(range),
        fixed(range_upright),
        fixed(chosen_color),
        fixed(table),
        fixed(orders.table),
        fixed(belongs),
        fixed(chart),
        fixed(properties),
        fixed(slides),
        fixed(split),
        fixed(tags),
        fixed(periods),
        fixed(viewer),
        fixed(icons),
        fixed(documents),
        fixed(leads),
        fixed(help),
        fixed(digits),
        fixed(file),
        fixed(terminal),
        fixed(dial),
        fixed(roller),
        fixed(flat_roller),
        fixed(plain_number),
        fixed(both),
        fixed(both_upright),
        fixed(clock),
        fixed(tools),
        fixed(telling),
        fixed(gpu),
        fixed(picture),
        fixed(light),
        fixed(flat),
        fixed(again),
        fixed(cycle),
        fixed(wizard),
        fixed(shown),
        fixed(edited),
        fixed(combo),
        fixed(around),
        fixed(flow),
        fixed(closing),
        fixed(arrow),
        fixed(section),
        fixed(shut),
        fixed(popover),
        fixed(opener),
        fixed(commands),
        fixed(meter),
        fixed(upright_meter),
        fixed(finder),
        fixed(status),
        fixed(down),
        fixed(across),
        fixed(slider),
        fixed(upright),
        fixed(bar),
        fixed(number),
        fixed(scroll),
        fixed(check),
        fixed(radio),
        fixed(ok),
    };
    try helpers.checkCells(window, &cells, &ok.widget, change);
    // It shows the chosen one, but where depends on how high the rows were before.
    font_list.list.area.scrollTo(0, 0);
    try app.check();
    try expectEqual(flitz.Scrollbar.thickness, (try across.slider.widget.measure()).h);
    // It shows what time it is.
    const row: usize = @intCast(window.surface.width);
    const top: usize = @intCast(clock.widget.rect.y);
    @memset(window.surface.pixels[top * row ..][0 .. row * @as(usize, @intCast(clock.widget.rect.h))], 0);
    const pixels = try testing.allocator.dupe(u32, window.surface.pixels);
    errdefer testing.allocator.free(pixels);
    try expectNoneCancels(window.widget());
    return pixels;
}

const Scene = struct {
    drawn: u32 = 0,
    closed: u32 = 0,
    pushed: u32 = 0,
    last: ?flitz.GpuView.Target = null,
    fails: bool = false,
    /// So often it has to try again.
    retries: u32 = 0,
    /// It must still be there when close() is called.
    headless: *flitz.Headless,

    fn draw(context: *anyopaque, view: *flitz.GpuView, target: flitz.GpuView.Target) app.Error!void {
        const s: *Scene = @ptrCast(@alignCast(context));
        if (0 < s.retries) {
            s.retries -= 1;
            try view.redrawAfter(0.001);
        }
        s.drawn += 1;
        s.last = target;
        if (s.fails) return error.BackendFailed;
    }
    fn close(context: *anyopaque, _: *flitz.GpuView) void {
        const s: *Scene = @ptrCast(@alignCast(context));
        s.closed += 1;
        std.debug.assert(0 < s.headless.gpu_open);
    }
    fn handle(context: *anyopaque, _: *flitz.GpuView, e: flitz.event.Event) bool {
        const s: *Scene = @ptrCast(@alignCast(context));
        if (e != .push) return false;
        s.pushed += 1;
        return true;
    }
    fn program(s: *Scene) flitz.GpuView.Program {
        return .{ .context = s, .draw = draw, .close = close, .handle = handle };
    }
};

test "a view whose picture comes from the graphics card" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.gpu = .textures;
    s.headless.gpu_color = 0x123456;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 100, 100), "");
    const v: *flitz.GpuView = try .create(scroll.content, .init(0, 0, 60, 150), "");
    var scene: Scene = .{ .headless = &s.headless };
    v.setProgram(scene.program());
    try window.show();
    try app.check();
    try expectEqual(1, scene.drawn);
    try expectEqual(60, scene.last.?.width);
    try expectEqual(150, scene.last.?.height);
    try expectEqual(0x123456, window.surface.at(30, 50));
    // What is beside it stays as it is, and scrolling does not draw the picture again.
    try expect(window.surface.at(30, 150) != 0x123456);
    scroll.area.scrollTo(0, 40);
    try app.check();
    try expectEqual(1, scene.drawn);
    try expectEqual(0x123456, window.surface.at(30, 95));
    s.headless.gpu_color = 0x654321;
    v.redraw();
    try app.check();
    try expectEqual(2, scene.drawn);
    try expectEqual(0x654321, window.surface.at(30, 50));
    try mouse(&s, window, 30, 50, true);
    try mouse(&s, window, 30, 50, false);
    try expectEqual(1, scene.pushed);
    // Only the size of the picture changes, so the program keeps what it has.
    v.widget.resize(.init(0, 0, 50, 150));
    try app.check();
    try expectEqual(3, scene.drawn);
    try expectEqual(50, scene.last.?.width);
    try expectEqual(0, scene.closed);
    try expectEqual(1, s.headless.gpu_open);
    // More pixels.
    s.headless.scale = 2;
    window.widget().redraw();
    try app.check();
    try expectEqual(100, scene.last.?.width);
    try expectEqual(0x654321, window.surface.at(60, 100));
    // One to one, not made larger.
    try expectEqual(2, v.opened.?.on.texture.pixels.scale);
    // By itself, while it is seen.
    v.every = 0.01;
    v.redraw();
    const before = scene.drawn;
    for (0..200) |_| {
        if (before + 3 <= scene.drawn) break;
        try app.wait(0.02);
    } else return error.TestUnexpectedResult;
    // Once more a bit later, without "every" or before that time is over.
    for ([_]?f64{ null, 1000 }) |every| {
        v.every = every;
        scene.retries = 2;
        const drawn = scene.drawn;
        v.redraw();
        for (0..200) |_| {
            if (drawn + 3 <= scene.drawn) break;
            try app.wait(0.02);
        } else return error.TestUnexpectedResult;
        try app.wait(0.02);
        try app.check();
        try expectEqual(drawn + 3, scene.drawn);
    }
    v.every = 0.01;
    v.redraw();
    try app.check();
    v.every = null;
    v.widget.hide();
    try app.check();
    const hidden = scene.drawn;
    try app.wait(0.03);
    try app.check();
    try expectEqual(hidden, scene.drawn);
    v.widget.show();
    // With the window the graphics card is given back, and comes again.
    window.hide();
    try expectEqual(1, scene.closed);
    try expectEqual(0, s.headless.gpu_open);
    try window.show();
    try app.check();
    try expectEqual(1, s.headless.gpu_open);
    try expect(hidden < scene.drawn);
    // The program's own mistakes come out of wait().
    scene.fails = true;
    v.redraw();
    try testing.expectError(error.BackendFailed, app.check());
    v.widget.destroy();
    try expectEqual(2, scene.closed);
    try expectEqual(0, s.headless.gpu_open);
}

test "a view with a window of its own" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.gpu = .windows;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const tabs: *flitz.TabGroup = try .create(&window.group, .init(10, 0, 180, 190));
    const page: *flitz.Group = try .create(&tabs.group, .init(0, 30, 180, 160), "One");
    const other: *flitz.Group = try .create(&tabs.group, .init(0, 30, 180, 160), "Two");
    const scroll: *flitz.ScrollGroup = try .create(page, .init(20, 10, 100, 100), "");
    const v: *flitz.GpuView = try .create(scroll.content, .init(5, 0, 60, 150), "");
    var scene: Scene = .{ .headless = &s.headless };
    v.setProgram(scene.program());
    try window.show();
    try app.check();
    const h = &s.headless;
    const top = page.widget.rect.y + 10 + scroll.area.view.y;
    const left = 10 + page.widget.rect.x + 20 + scroll.area.view.x + 5;
    try expectEqual(flitz.Rectangle.init(left, top, 60, 150), h.gpu_whole);
    try expectEqual(flitz.Rectangle.init(left, top, 60, scroll.area.view.h), h.gpu_seen);
    try expectEqual(1, scene.drawn);
    // It is cut off at the top. The system still has what was drawn, or asks for it.
    scroll.area.scrollTo(0, 40);
    try app.check();
    try expectEqual(top - 40, h.gpu_whole.y);
    try expectEqual(top, h.gpu_seen.y);
    try expectEqual(1, scene.drawn);
    v.widget.resize(.init(5, 0, 50, 150));
    try app.check();
    try expectEqual(2, scene.drawn);
    try expectEqual(50, scene.last.?.width);
    // Not over the scrollbar.
    v.widget.resize(.init(5, 0, 300, 150));
    try app.check();
    try expect(scroll.area.view.w < 100);
    try expectEqual(scroll.area.view.w - 5, h.gpu_seen.w);
    try expectEqual(300, h.gpu_whole.w);
    try expectEqual(3, scene.drawn);
    // Hidden with its page, but the program keeps it.
    tabs.setCurrent(&other.widget);
    try app.check();
    try expect(!page.widget.visible() and other.widget.visible());
    try expect(h.gpu_seen.isEmpty());
    v.redraw();
    try app.check();
    try expectEqual(3, scene.drawn);
    try expectEqual(0, scene.closed);
    // Also closed with the window if it cannot be seen.
    window.hide();
    try expectEqual(1, scene.closed);
    try expectEqual(0, h.gpu_open);
    try window.show();
    try app.check();
    try expectEqual(0, h.gpu_open);
    tabs.setCurrent(&page.widget);
    try app.check();
    try expectEqual(1, h.gpu_open);
    try expectEqual(4, scene.drawn);
    // Taken out without being destroyed.
    scroll.content.remove(&v.widget);
    window.widget().redraw();
    try app.check();
    try expectEqual(2, scene.closed);
    try expectEqual(0, h.gpu_open);
    v.widget.destroy();
}

test "a view without a graphics card shows its label" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const v: *flitz.GpuView = try .create(&window.group, .init(0, 0, 200, 100), "Nothing");
    var scene: Scene = .{ .headless = &s.headless };
    v.setProgram(scene.program());
    try window.show();
    try app.check();
    try expect(v.is_unavailable);
    try expectEqual(0, scene.drawn + scene.closed);
    // White on black, with smooth edges.
    var lightest: u32 = 0;
    for (window.surface.pixels) |p| lightest = @max(lightest, p & 0xff);
    try expect(150 < lightest);
    // As large as it says, with the box.
    v.natural = .{ .w = 90, .h = 70 };
    const size = try v.widget.measure();
    try expectEqual(90, size.w);
    try expectEqual(70, size.h);
    // Tried again for another program.
    s.headless.gpu = .textures;
    v.setProgram(scene.program());
    try app.check();
    try expectEqual(1, scene.drawn);
}

test "a smooth wheel gets as far as one with steps" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 100, 100), "");
    _ = try flitz.Button.create(scroll.content, .init(0, 0, 50, 1000), "");
    const bar: *flitz.Scrollbar = try .create(.vertical, &window.group, .init(100, 0, 15, 100));
    bar.set(0, 100, 1000);
    const slider: *flitz.Slider = try .create(.horizontal, &window.group, .init(150, 0, 100, 20), "");
    slider.setRange(0, 100, 1);
    slider.setValue(50);
    try window.show();
    try app.check();
    // Exact in binary, so that the sums are, too.
    for ([_]f32{ 0.03125, -0.03125 }, [_]i32{ 96, 0 }, [_]f64{ 6, 0 }, [_]f64{ 48, 50 }) |by, y, first, value| {
        for (0..64) |_| {
            try wheel(&s, window, 50, 50, by);
            try wheel(&s, window, 107, 50, by);
            try wheel(&s, window, 200, 10, by);
        }
        try expectEqual(y, scroll.area.y);
        try expectEqual(first, bar.value());
        try expectEqual(value, slider.value());
    }
}

test "typing a number and then using its buttons calls back once" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const n: *flitz.ValueInput = try .create(&window.group, .init(50, 10, 100, 24), "");
    const other: *flitz.Input = try .create(&window.group, .init(50, 50, 100, 24), "");
    n.group.widget.setCallback(countCall, null);
    n.group.widget.when = .{ .release = true };
    try n.setRange(0, 100, 1);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    n.input.select(0, 99);
    try press(&s, window, .char('7'), "7");
    try s.headless.click(window, 145, 14);
    try app.check();
    try expect(other.widget.takeFocus());
    try app.check();
    try expectEqual(8, n.value());
    try expectEqual(1, calls);
}

fn currentLabel(b: *flitz.Browser) ![]const u8 {
    return if (try b.currentItem()) |w| w.label else "";
}

const expectText = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;

test "a tree in a browser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 124), "");
    b.row_height = 20;
    b.group.widget.setCallback(countCall, null);
    for ([_][]const u8{ "a/1", "a/2/x", "a/2/y", "b", "c", "d", "e", "f", "g" }) |path| _ = try b.add(path);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(7 * 20, b.extent.h);
    try expect(b.area.vertical_bar.slider.widget.visible());

    // The box of "a" is before it, in the first row.
    try s.headless.click(window, 2 + 6, 2 + 9);
    try app.check();
    try expectEqual(9 * 20, b.extent.h);
    try expectEqual(.opened, b.reason);
    try expectEqualSlices(u32, &.{0}, b.toggled.path());
    try expectEqual(null, b.current); // It did not select the row.
    try expectEqual(1, calls);
    try single(&s, window, 100, 12, .{});
    try expectText("a", try currentLabel(b));
    try expectEqual(.selected, b.reason);
    try single(&s, window, 100, 52, .{});
    try expectText("2", try currentLabel(b));
    calls = 0;
    try press(&s, window, .right, "");
    try expectEqual(1, calls);
    try press(&s, window, .right, "");
    try press(&s, window, .down, "");
    try expectText("y", try currentLabel(b));
    try press(&s, window, .down, "");
    try expectText("b", try currentLabel(b));
    // It scrolled that far.
    try expectEqual(5 * 20 + 20 - 120, b.area.y);
    try press(&s, window, .down, "");
    try expectEqual(20, b.area.y);
    try press(&s, window, .end, "");
    try expectText("g", try currentLabel(b));
    try press(&s, window, .page_up, "");
    try expectText("b", try currentLabel(b));
    try press(&s, window, .home, "");
    try expectText("a", try currentLabel(b));
    try press(&s, window, .up, "");
    try expectText("a", try currentLabel(b));

    // A program can go to a hidden row.
    const y = b.items.children.items[0].asGroup().?.children.items[1].asGroup().?.children.items[1];
    const mark = b.find(y).?;
    try expect(try b.setOpen(.init(&.{0}), false));
    try expect(try b.selectOnly(mark));
    try b.reveal(mark);
    try app.check();
    try expectText("y", try currentLabel(b));
    try press(&s, window, .left, "");
    try expectText("2", try currentLabel(b));
    // Closing takes the focus out.
    try b.reveal(mark);
    _ = try b.selectOnly(mark);
    _ = try b.setOpen(.init(&.{0}), false);
    try app.check();
    try expectText("a", try currentLabel(b));

    // Rows may change at any time.
    b.items.children.items[0].destroy();
    b.items.children.items[1].hide();
    try app.check();
    try expectEqual(5 * 20, b.extent.h);
    try expect(!b.area.vertical_bar.slider.widget.visible());
    b.items.clear();
    try app.check();
    try expectEqual(null, try b.currentItem());
    try press(&s, window, .down, "");
    try single(&s, window, 50, 50, .{});
}

test "double clicks in a browser, and callbacks at the release" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 124), "");
    b.row_height = 20;
    for ([_][]const u8{ "a", "b", "c" }) |path| _ = try b.add(path);
    b.group.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    try single(&s, window, 100, 30, .{});
    try expectEqual(1, calls);
    try s.headless.click(window, 100, 30);
    try app.check();
    try expectEqual(2, calls);
    try expectEqual(.activated, b.reason);
    b.group.widget.when = .{ .release = true };
    try mouse(&s, window, 100, 50, true);
    try moveTo(&s, window, 100, 10);
    try expectText("a", try currentLabel(b));
    try expectEqual(2, calls);
    try mouse(&s, window, 100, 10, false);
    try expectEqual(3, calls);
    // Below the last one.
    try single(&s, window, 100, 100, .{});
    try expectEqual(4, calls);
    try expectEqual(null, b.current);
    b.group.widget.setCallback(destroyIt, null);
    try single(&s, window, 100, 30, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "selecting several rows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 204, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 204), "");
    b.row_height = 20;
    b.multiple = true;
    for (0..9) |_| _ = try b.add("row");
    b.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const check = struct {
        fn check(browser: *flitz.Browser, wanted: []const u8) !void {
            var got: [9]u8 = undefined;
            for (browser.items.children.items, &got) |w, *c| c.* = if (w.flags.selected) 'x' else '.';
            try expectText(wanted, &got);
        }
    }.check;
    try single(&s, window, 100, 30, .{});
    try check(b, ".x.......");
    try single(&s, window, 100, 90, .{ .shift = true });
    try check(b, ".xxxx....");
    try single(&s, window, 100, 50, .{ .ctrl = true });
    try check(b, ".x.xx....");
    calls = 0;
    try single(&s, window, 100, 10, .{});
    try check(b, "x........");
    try expectEqual(1, calls); // Once, not for each row.
    try hold(&s, window, .down, .{ .shift = true });
    try hold(&s, window, .down, .{ .ctrl = true });
    try check(b, "xx.......");
    try press(&s, window, .space, " ");
    try check(b, "xxx......");
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try check(b, "xxxxxxxxx");
    try hold(&s, window, .char('a'), .{ .ctrl = true, .shift = true });
    try check(b, ".........");
    // Dragging, also back up.
    try mouse(&s, window, 100, 70, true);
    try moveTo(&s, window, 100, 110);
    try mouse(&s, window, 100, 110, false);
    try check(b, "...xxx...");
}

const Endless = struct {
    item: *flitz.Widget,
    asked: usize = 0,
    counted: usize = 0,
    selected: ?u32 = null,

    const count = 50_000_000;
    fn children(context: *anyopaque, path: []const u32) ?usize {
        const e: *Endless = @ptrCast(@alignCast(context));
        e.counted += 1;
        return if (path.len == 0) count else null;
    }
    fn get(context: *anyopaque, path: []const u32) error{OutOfMemory}!*flitz.Widget {
        const e: *Endless = @ptrCast(@alignCast(context));
        e.asked += 1;
        e.item.flags.selected = e.selected == path[0];
        return e.item;
    }
    fn flagsChanged(context: *anyopaque, path: []const u32, w: *flitz.Widget) void {
        const e: *Endless = @ptrCast(@alignCast(context));
        e.selected = if (w.flags.selected) path[0] else null;
    }
    fn deselectAll(context: *anyopaque) bool {
        const e: *Endless = @ptrCast(@alignCast(context));
        defer e.selected = null;
        return e.selected != null;
    }
};

test "a browser only asks for rows that can be seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 204, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var rows: Endless = .{ .item = &stamp.widget };
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 204), "");
    b.source = .{ .context = &rows, .flat = true, .vtable = &.{
        .children = Endless.children,
        .item = Endless.get,
        .flagsChanged = Endless.flagsChanged,
        .deselectAll = Endless.deselectAll,
    } };
    b.row_height = 20;
    b.multiple = true;
    _ = try b.group.widget.measure();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // A few times for each of the ten rows.
    try expect(0 < rows.asked and rows.asked < 80);
    try expect(rows.counted < 300);
    rows.counted = 0;
    b.rowsChanged();
    try app.check();
    try expect(rows.counted < 300);
    for ([_]flitz.event.Key{ .end, .page_up, .home, .down }) |key| {
        rows.asked = 0;
        try press(&s, window, key, "");
        try expect(rows.asked < 100);
        if (key == .end) try expectEqual(Endless.count - 1, rows.selected);
    }
    try expectEqual(1, rows.selected);
    // Nor with columns.
    try b.setColumns(&.{ .{ .label = "A", .width = 50 }, .{ .label = "B", .grow = 1 } });
    rows.asked = 0;
    rows.counted = 0;
    try app.check();
    try expect(0 < rows.asked and rows.asked < 80 and rows.counted < 300);
}

test "tabs" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const t: *flitz.TabGroup = try .create(&window.group, .{});
    var cards: [3]*flitz.Group = undefined;
    var buttons: [3]*flitz.Button = undefined;
    for (&cards, &buttons, [_][]const u8{ "&One", "&Two", "T&hree" }) |*card, *b, label| {
        card.* = try .create(&t.group, .{}, label);
        b.* = try .create(card.*, .{}, "&Go");
        b.*.widget.setCallback(countCall, null);
        try card.*.setLayout(flitz.layout.column(&.{fixed(b.*)}), .{});
    }
    cards[1].widget.wanted = .{ .w = 250, .h = 90 };
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(t)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Big enough for each of them, and only one is shown.
    try expect(250 <= window.widget().rect.w and 90 + 20 < window.widget().rect.h);
    try expectEqual(0, t.value());
    try expect(cards[0].widget.visible() and !cards[1].widget.visible() and !cards[2].widget.visible());
    try expect(cards[2].widget.rect.eql(cards[0].widget.rect));

    calls = 0;
    t.group.widget.setCallback(countCall, null);
    var x: i32 = 0;
    while (t.value() != 1 and x < 200) : (x += 10) {
        try s.headless.click(window, x, 12);
        try app.check();
    }
    try expectEqual(1, t.value());
    try expectEqual(1, calls);
    // Hidden cards still count.
    const size = try t.group.widget.measure();
    try expect(250 <= size.w and 90 + 20 < size.h);
    t.setCurrent(&cards[0].widget);
    try std.testing.expectEqual(size, try t.group.widget.measure());
    t.setCurrent(&cards[1].widget);
    // The focus went along.
    try expect(buttons[1].widget.isFocused());
    // Letters are only for the card in front, and for tabs.
    try press(&s, window, .char('g'), "g");
    try expectEqual(2, calls);
    try press(&s, window, .char('h'), "h");
    try expectEqual(2, t.value());
    try hold(&s, window, .tab, .{ .ctrl = true });
    try expectEqual(0, t.value());
    try hold(&s, window, .tab, .{ .ctrl = true, .shift = true });
    try expectEqual(2, t.value());
    // From the button to the tabs and back.
    try hold(&s, window, .tab, .{ .shift = true });
    try expect(t.group.widget.isFocused());
    try press(&s, window, .left, "");
    try expectEqual(1, t.value());
    try expect(t.group.widget.isFocused());
    try press(&s, window, .tab, "\t");
    try expect(buttons[1].widget.isFocused());
    // Released elsewhere.
    calls = 0;
    try mouse(&s, window, 15, 12, true);
    try moveTo(&s, window, 100, 100);
    try mouse(&s, window, 100, 100, false);
    try expectEqual(0, calls);
    // One that is taken away is not in front any more.
    cards[1].widget.destroy();
    try app.check();
    try expectEqual(1, t.value());
    try expect(cards[2].widget.visible());
    t.at_bottom = true;
    t.group.widget.relayout();
    try app.check();
    try expect(cards[2].widget.rect.y < 5);
    t.group.clear();
    try app.check();
    try expectEqual(null, t.value());
}

/// What the user wanted to close, for a TabGroup.
const TabCloser = struct {
    does: enum { nothing, card, card_and_focus, group, before } = .card,
    asked: usize = 0,
    last: ?*flitz.Widget = null,
    fixed_card: ?*flitz.Widget = null,

    fn closing(k: *TabCloser) flitz.TabGroup.Closing {
        return .{ .context = k, .close = close, .accepts = accepts };
    }
    fn close(context: *anyopaque, t: *flitz.TabGroup, card: *flitz.Widget) app.Error!void {
        const k: *TabCloser = @ptrCast(@alignCast(context));
        k.asked += 1;
        k.last = card;
        switch (k.does) {
            .nothing => {},
            .card => card.destroy(),
            // As if the window gets the focus back after a question.
            .card_and_focus => {
                card.destroy();
                app.setFocus(&t.group.widget);
            },
            .group => t.group.widget.destroy(),
            // All in front of it, too.
            .before => while (true) {
                const first = t.group.children.items[0];
                first.destroy();
                if (first == card) break;
            },
        }
    }
    fn accepts(context: *anyopaque, card: *flitz.Widget) bool {
        const k: *TabCloser = @ptrCast(@alignCast(context));
        return card != k.fixed_card;
    }
};

/// The tabs in a window of their own, each with a field.
fn manyTabs(window: *flitz.Window, n: usize) !*flitz.TabGroup {
    const t: *flitz.TabGroup = try .create(&window.group, .init(0, 0, 300, 120));
    for (0..n) |i| {
        const card: *flitz.Group = try .create(&t.group, .{}, "");
        // Of different widths.
        const name = "Tab number one of them all"[0 .. 3 + i * 7 % 17];
        card.widget.label = name;
        const field: *flitz.Input = try .create(card, .{}, "");
        try card.setLayout(flitz.layout.column(&.{fixed(field)}), .{});
    }
    return t;
}
fn tabPlace(t: *const flitz.TabGroup, card: *const flitz.Widget) !flitz.Rectangle {
    var it = try t.tabs();
    while (try it.next()) |tab| if (tab[0] == card) return tab[1];
    return error.TestUnexpectedResult;
}
fn pushMiddle(s: *Setup, window: *flitz.Window, r: flitz.Rectangle, button: flitz.event.Button) !void {
    app.current.is_click = false;
    try moveTo(s, window, r.centerX(), r.centerY());
    for ([_]bool{ true, false }) |down| {
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = r.centerX(), .y = r.centerY() }, .button = button, .down = down, .time_ms = 0 } });
        try app.check();
    }
}

test "tabs that keep their width" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |at_bottom| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 12);
        const w = &t.group.widget;
        t.at_bottom = at_bottom;
        const all = t.group.children.items;
        const wide = try w.measure();
        t.keeps_width = true;
        const less = try w.measure();
        try expect(less.w < wide.w and less.h == wide.h);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        // Each of them can be brought to where it is seen, with all of its width.
        for ([_]usize{ 5, 11, 0, 7, 6, 1, 10 }) |i| {
            t.setCurrent(all[i]);
            try app.check();
            const seen = (try t.tabs()).view();
            const r = try tabPlace(t, all[i]);
            try expectEqual(r, r.intersect(seen));
            try expectEqual(try t.tabWidth(all[i]), r.w);
            try expect((try t.tabs()).arrow().intersect(seen).isEmpty());
        }
        // Also one that is new, and gets the focus from the old one.
        t.setCurrent(all[0]);
        try app.check();
        try expect(all[0].takeFocus());
        const added: *flitz.Group = try .create(&t.group, .{}, "Added");
        const its_field: *flitz.Input = try .create(added, .{}, "");
        t.setCurrent(&added.widget);
        try app.check();
        const new_place = try tabPlace(t, &added.widget);
        try expectEqual(new_place, new_place.intersect((try t.tabs()).view()));
        try expect(t.current() == &added.widget and its_field.widget.isFocused());
        // But not if it stays behind.
        const kept_offset = t.offset;
        t.setCurrent(all[11]);
        try app.check();
        added.widget.destroy();
        const behind: *flitz.Group = try .create(&t.group, .{}, "Behind");
        try wheel(&s, window, 100, (try t.tabs()).y + 8, -1000);
        try expect(0 < kept_offset and t.offset == 0 and t.value() == 11);
        behind.widget.destroy();
        try app.check();
        try expect(t.offset == 0 and t.value() == 11);
        // The hints.
        const saved = flitz.Tooltip.delay;
        defer flitz.Tooltip.delay = saved;
        flitz.Tooltip.delay = 0;
        var closer: TabCloser = .{};
        t.closing = closer.closing();
        t.group.children.items[1].tooltip = "hint";
        t.setCurrent(t.group.children.items[1]);
        try app.check();
        const hinted = try tabPlace(t, t.group.children.items[1]);
        const its_cross = t.crossOf(t.group.children.items[1], hinted);
        const its_arrow = (try t.tabs()).arrow();
        const text_x = if (rtl) hinted.right() - 12 else hinted.x + 12;
        for ([_][2]i32{ .{ text_x, hinted.centerY() }, .{ its_cross.centerX(), its_cross.centerY() }, .{ its_arrow.centerX(), its_arrow.centerY() } }, [_][]const u8{ "hint", flitz.TabGroup.close_text, flitz.TabGroup.more_text }, 0..) |p, wanted, i| {
            try moveTo(&s, window, p[0], p[1]);
            try testing.expectEqualStrings(wanted, tipText().?);
            try expectEqual(i == 1, t.hovered != null);
        }
        t.closing = null;
        // The wheel scrolls them, but not further than they go, and not away from the user when the card changes.
        t.setCurrent(all[0]);
        try app.check();
        try expectEqual(0, t.offset);
        const y = (try t.tabs()).y + 8;
        try wheel(&s, window, 100, y, 1);
        try expect(0 < t.offset and t.value() == 0);
        const offset = t.offset;
        all[0].relayout();
        try app.check();
        try expectEqual(offset, t.offset);
        try wheel(&s, window, 100, y, 1000);
        const last = try tabPlace(t, all[11]);
        const seen = (try t.tabs()).view();
        try expectEqual(last, last.intersect(seen));
        try wheel(&s, window, 100, y, -1000);
        try expectEqual(0, t.offset);
        // The menu has all of them.
        calls = 0;
        w.setCallback(countCall, null);
        const arrow = (try t.tabs()).arrow();
        const Chooser = struct {
            var setup: *Setup = undefined;
            var win: *flitz.Window = undefined;
            var marked: usize = 0;
            var rows: usize = 0;
            var key: enum { down, escape, destroy } = .down;
            fn act(data: ?*anyopaque) void {
                const g: *flitz.TabGroup = @ptrCast(@alignCast(data.?));
                const m = &flitz.Popup.active.?.menu.group;
                rows = m.children.items.len;
                for (m.children.items, 0..) |item, i| if (item.flags.state) {
                    marked = i;
                };
                // It is no card.
                std.debug.assert(rows == g.group.children.items.len);
                switch (key) {
                    .down => for ([_]flitz.event.Key{ .down, .enter }) |k| post(k),
                    .escape => post(.escape),
                    .destroy => g.group.widget.destroy(),
                }
            }
            fn post(k: flitz.event.Key) void {
                setup.headless.post(win, .{ .key = .{ .key = k, .down = true, .text = "" } }) catch unreachable;
            }
        };
        Chooser.setup = &s;
        Chooser.win = window;
        t.setCurrent(all[3]);
        for ([_]@TypeOf(Chooser.key){ .down, .escape, .destroy }) |key| {
            Chooser.key = key;
            try app.check();
            try app.addTimeout(0.01, .{ .function = Chooser.act, .data = t });
            try mouse(&s, window, arrow.centerX(), arrow.centerY(), true);
            try mouse(&s, window, arrow.centerX(), arrow.centerY(), false);
            try expectEqual(null, flitz.Popup.active);
            try expectEqual(12, Chooser.rows);
            if (key == .destroy) break;
            try expectEqual(@as(usize, if (key == .down) 3 else 4), Chooser.marked);
            try expectEqual(4, t.value().?);
            try expectEqual(1, calls);
        }
        try expectEqual(0, window.group.children.items.len);
    };
}

test "closing tabs" {
    for ([_]bool{ false, true }) |rtl| for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 8);
        const w = &t.group.widget;
        t.keeps_width = true;
        t.at_bottom = scale == 1 or scale == 1.5;
        var closer: TabCloser = .{ .does = .nothing };
        t.closing = closer.closing();
        calls = 0;
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        const all = t.group.children.items;
        closer.fixed_card = all[1];
        // Those that cannot be closed have none.
        try expect(t.crossOf(all[1], try tabPlace(t, all[1])).isEmpty());
        try pushMiddle(&s, window, try tabPlace(t, all[1]), .middle);
        try expect(closer.asked == 0 and t.value() == 1);
        t.setCurrent(all[2]);
        try app.check();
        calls = 0;
        const place = try tabPlace(t, all[2]);
        const cross = t.crossOf(all[2], place);
        try expect(!cross.isEmpty() and cross.eql(cross.intersect(place)));
        try expect(if (rtl) cross.x == place.x else cross.right() == place.right());
        // Something is drawn in its middle, on every screen.
        const x: u32 = @intFromFloat((@as(f32, @floatFromInt(cross.x)) + @as(f32, @floatFromInt(cross.w)) / 2) * scale);
        const y: u32 = @intFromFloat((@as(f32, @floatFromInt(cross.y)) + @as(f32, @floatFromInt(cross.h)) / 2) * scale);
        try expect(window.surface.at(x, y) != window.surface.at(@intFromFloat(@as(f32, @floatFromInt(cross.x + 1)) * scale), y));
        // The program may refuse. The tab stays as it is, and a release elsewhere does nothing.
        try pushMiddle(&s, window, cross, .left);
        try expect(closer.asked == 1 and closer.last == all[2] and calls == 0 and t.value() == 2);
        app.current.is_click = false;
        try mouse(&s, window, cross.centerX(), cross.centerY(), true);
        try moveTo(&s, window, 150, 90);
        try mouse(&s, window, 150, 90, false);
        try expectEqual(1, closer.asked);
        // The next one comes to the front, and gets the focus that was in the old one.
        closer.does = if (rtl) .card else .card_and_focus;
        const field = all[2].asGroup().?.children.items[0];
        try expect(field.takeFocus());
        const following = all[3];
        try pushMiddle(&s, window, cross, .left);
        try expect(t.current() == following and following.visible() and following.containsOptional(app.focus()));
        try expectEqual(7, t.group.children.items.len);
        // One behind does not change what is in front.
        closer.does = .card;
        const other = t.group.children.items[0];
        t.offset = 0;
        w.redraw();
        try app.check();
        try pushMiddle(&s, window, try tabPlace(t, other), .middle);
        try expect(t.current() == following and closer.last == other and t.group.children.items.len == 6);
        // The last one: then it is the one before.
        const end = t.group.children.items[5];
        const before = t.group.children.items[4];
        t.setCurrent(end);
        try app.check();
        try expect(w.takeFocus());
        app.setFocus(w);
        try press(&s, window, .delete, "");
        try expect(closer.last == end and t.current() == before and w.isFocused());
        // Several at once, and then all with the group.
        closer.does = .before;
        try press(&s, window, .delete, "");
        try app.check();
        try expectEqual(0, t.group.children.items.len);
        try expectEqual(null, t.value());
        const again = try manyTabs(window, 3);
        closer.does = .group;
        again.closing = closer.closing();
        try app.check();
        const first = again.group.children.items[0];
        try pushMiddle(&s, window, try tabPlace(again, first), .middle);
        try expectEqual(1, window.group.children.items.len);
        // No room for a cross in narrow ones.
        closer.does = .card;
        const narrow = try manyTabs(window, 30);
        narrow.closing = closer.closing();
        try app.check();
        for (narrow.group.children.items) |card| try expect(narrow.crossOf(card, try tabPlace(narrow, card)).isEmpty());
        const chosen = narrow.group.children.items[9];
        try pushMiddle(&s, window, try tabPlace(narrow, chosen), .left);
        try expect(narrow.current() == chosen);
    };
}

test "several cards that go away at once" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 120, "test");
    defer window.destroy();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const n = 5;
    for (0..n) |front| for (0..n) |a| for (0..n) |b| {
        if (a == b) continue;
        const t = try manyTabs(window, n);
        defer t.group.widget.destroy();
        var cards: [n]*flitz.Widget = undefined;
        @memcpy(&cards, t.group.children.items);
        t.setCurrent(cards[front]);
        try app.check();
        // The next one that is left, or else the last one before it.
        var wanted: ?usize = null;
        for (0..n) |i| {
            if (i == a or i == b) continue;
            if (wanted == null or wanted.? < front) wanted = i;
        }
        cards[a].destroy();
        cards[b].destroy();
        try expect(t.current() == cards[wanted.?]);
        try app.check();
        try expect(t.current() == cards[wanted.?] and cards[wanted.?].visible());
        try expectEqual(t.indexOf(cards[wanted.?]), t.front);
    };

    // One takes the place of the last one, and is scrolled to.
    const t = try manyTabs(window, 12);
    t.keeps_width = true;
    const last = t.group.children.items[11];
    t.setCurrent(last);
    try app.check();
    t.offset = 0;
    t.group.widget.redraw();
    try app.check();
    const new: *flitz.Group = try .create(&t.group, .{}, "In its place");
    last.destroy();
    t.setCurrent(&new.widget);
    try app.check();
    const place = try tabPlace(t, &new.widget);
    try expectEqual(place, place.intersect((try t.tabs()).view()));

    // While a tab is dragged. Escape puts it where it was among those that are left.
    t.group.widget.destroy();
    // The user closes one, and the program all before it, too. The focus goes along.
    {
        const c = try manyTabs(window, 6);
        defer c.group.widget.destroy();
        var closer: TabCloser = .{ .does = .before };
        c.closing = closer.closing();
        c.keeps_width = true;
        const third = c.group.children.items[2];
        const fourth = c.group.children.items[3];
        c.setCurrent(third);
        try app.check();
        try expect(third.takeFocus() and third.containsOptional(app.focus()));
        try pushMiddle(&s, window, try tabPlace(c, third), .middle);
        try expectEqual(3, c.group.children.items.len);
        try expect(c.current() == fourth and fourth.visible() and fourth.containsOptional(app.focus()));
    }
    for (0..n) |gone| for (0..n) |from| for (0..n) |front| {
        if (gone == from) continue;
        const d = try manyTabs(window, n);
        defer d.group.widget.destroy();
        d.moving = true;
        var cards: [n]*flitz.Widget = undefined;
        @memcpy(&cards, d.group.children.items);
        d.setCurrent(cards[front]);
        try app.check();
        const r = try tabPlace(d, cards[from]);
        const y = r.y + 8;
        app.current.is_click = false;
        try mouse(&s, window, r.centerX(), y, true);
        try moveTo(&s, window, r.centerX() + if (from == n - 1) @as(i32, -20) else 20, y);
        try moveTo(&s, window, if (from == n - 1) 1 else 298, y);
        try expect(d.push == .move and d.indexOf(cards[from]) == @as(usize, if (from == n - 1) 0 else n - 1));
        cards[gone].destroy();
        try app.check();
        try expect(d.current() == cards[from]);
        try press(&s, window, .escape, "");
        try expect(window.isShown() and d.push == .nothing);
        var i: usize = 0;
        for (cards, 0..) |card, k| {
            if (k == gone) continue;
            try expect(d.group.children.items[i] == card);
            i += 1;
        }
        const then = if (front != gone) front else if (gone == n - 1) gone - 1 else gone + 1;
        try expect(d.current() == cards[then]);
        try mouse(&s, window, 150, 90, false);
    };
}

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

test "moving tabs" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |keeps_width| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 120, "test");
        defer window.destroy();
        const t = try manyTabs(window, 5);
        const w = &t.group.widget;
        t.keeps_width = keeps_width;
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        const total = (try t.tabs()).total + 40;
        window.widget().resize(.sized(total, 120));
        w.resize(.sized(total, 120));
        try app.check();
        var first: [5]*flitz.Widget = undefined;
        @memcpy(&first, t.group.children.items);
        // Not if it is not allowed.
        const from_place = try tabPlace(t, first[1]);
        const end_place = try tabPlace(t, first[4]);
        app.current.is_click = false;
        try mouse(&s, window, from_place.centerX(), from_place.centerY(), true);
        try moveTo(&s, window, end_place.centerX(), end_place.centerY());
        try mouse(&s, window, end_place.centerX(), end_place.centerY(), false);
        try testing.expectEqualSlices(*flitz.Widget, &first, t.group.children.items);
        try expectEqual(4, t.value().?);
        t.moving = true;
        // Type into it, then move it: the field keeps the focus.
        t.setCurrent(first[1]);
        try app.check();
        const field = first[1].asGroup().?.children.items[0];
        try expect(field.takeFocus());
        calls = 0;
        app.current.is_click = false;
        const y = from_place.centerY();
        try mouse(&s, window, from_place.centerX(), y, true);
        // Pixel by pixel to the end and back. It only goes one way, though the tabs have different widths.
        var changes: usize = 0;
        var place: usize = 1;
        const onward: i32 = if (rtl) -1 else 1;
        for ([_]i32{ onward, -onward }) |step| {
            for (0..@as(usize, @intCast(total)) * @as(usize, if (step == onward) 1 else 2)) |_| {
                try moveTo(&s, window, app.current.x + step, y);
                // Also when the mouse does not move.
                for (0..2) |_| {
                    const now = t.indexOf(first[1]).?;
                    if (now != place) {
                        try expect(if (step == onward) now == place + 1 else now + 1 == place);
                        changes += 1;
                        place = now;
                    }
                    try moveTo(&s, window, app.current.x, y);
                }
            }
            try expectEqual(@as(usize, if (step == onward) 4 else 0), place);
        }
        try expectEqual(3 + 4, changes);
        try expect(calls == 0 and field.isFocused());
        try mouse(&s, window, app.current.x, y, false);
        try expect(calls == 1 and t.reason == .moved and t.current() == first[1] and field.isFocused());
        try testing.expectEqualSlices(*flitz.Widget, &.{ first[1], first[0], first[2], first[3], first[4] }, t.group.children.items);
        // The group remembers whose card had it last.
        try expectEqual(0, t.group.focus_index.?);
        t.move(first[1], 2);
        try expectEqual(2, t.group.focus_index.?);
        t.move(first[4], 0);
        try expect(t.group.focus_index.? == 3 and t.current() == first[1] and field.isFocused());
        t.move(first[4], 4);
        t.move(first[1], 0);
        try testing.expectEqualSlices(*flitz.Widget, &.{ first[1], first[0], first[2], first[3], first[4] }, t.group.children.items);
        try app.check();
        // Escape puts it back, and what was in front.
        const other = try tabPlace(t, first[3]);
        app.current.is_click = false;
        try mouse(&s, window, other.centerX(), y, true);
        try moveTo(&s, window, if (rtl) total - 1 else 0, y);
        try expect(t.current() == first[3] and t.indexOf(first[3]).? == 0);
        // The focus is in the card, as usual.
        try expect(first[3].containsOptional(app.focus()));
        try press(&s, window, .escape, "");
        try expect(t.current() == first[1] and t.indexOf(first[3]).? == 3);
        try mouse(&s, window, 5, y, false);
        try expectEqual(1, calls);
        // Only a little: then it is a click. The callback comes once.
        app.current.is_click = false;
        try mouse(&s, window, other.centerX(), y, true);
        try moveTo(&s, window, other.centerX() + 5, y);
        try mouse(&s, window, other.centerX() + 5, y, false);
        try expect(calls == 2 and t.reason == .chosen and t.current() == first[3]);
        // With the keys, as they are seen.
        app.setFocus(w);
        try hold(&s, window, if (rtl) .left else .right, .{ .alt = true });
        try expect(calls == 3 and t.reason == .moved and t.indexOf(first[3]).? == 4);
        try hold(&s, window, if (rtl) .left else .right, .{ .alt = true });
        try expectEqual(3, calls);
        try hold(&s, window, if (rtl) .right else .left, .{ .alt = true });
        try expect(calls == 4 and t.indexOf(first[3]).? == 3 and t.current() == first[3]);
        if (!keeps_width) continue;
        // At the edge they scroll.
        w.resize(.sized(150, 120));
        t.setCurrent(first[1]);
        try app.check();
        const start = try tabPlace(t, first[1]);
        app.current.is_click = false;
        try mouse(&s, window, start.centerX(), y, true);
        const edge = (try t.tabs()).view();
        try moveTo(&s, window, if (rtl) edge.x + 1 else edge.right() - 2, y);
        var left: usize = 200;
        while (t.indexOf(first[1]).? < 4) : (left -= 1) {
            try expect(0 < left);
            _ = try app.wait(0.02);
        }
        // It goes away while it is moved.
        first[1].destroy();
        try app.check();
        try moveTo(&s, window, 20, y);
        try mouse(&s, window, 20, y, false);
        try expectEqual(4, t.group.children.items.len);
    };
}

test "output fields can be copied, but not changed" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const o: *flitz.Input = try .createOutput(&window.group, .init(10, 10, 100, 24), "");
    const b: *flitz.Button = try .create(&window.group, .init(10, 50, 100, 24), "&Go");
    b.widget.setCallback(countCall, null);
    calls = 0;
    try o.setText("text");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(o.widget.takeFocus());
    o.select(0, 4);
    try press(&s, window, .char('g'), "g"); // It does not take the letter.
    try expectEqual(1, calls);
    try press(&s, window, .delete, "");
    try hold(&s, window, .char('v'), .{ .ctrl = true });
    try hold(&s, window, .char('x'), .{ .ctrl = true });
    try app.check();
    try expectText("text", o.text());
    try expectText("text", s.headless.clipboards.get(.clipboard).items);
}

test "a key in a browser may destroy it" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 124, "test");
    defer window.destroy();
    for ([_]flitz.event.Key{ .down, .right, .enter }) |key| {
        const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 124), "");
        _ = try b.add("a/b");
        b.group.widget.setCallback(destroyIt, null);
        b.group.widget.when = .{ .changed = true, .release = true, .enter_key = true };
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        try expect(b.group.widget.takeFocus());
        if (key != .down) _ = try b.selectOnly(.init(&.{0}));
        try press(&s, window, key, "");
        try expectEqual(0, window.group.children.items.len);
    }
}

test "columns are at the same place on all levels" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 200), "");
    b.row_height = 20;
    for ([_][]const u8{ "a/b/c\tHH\t@r;HH", "d\tHH\t@r;HH", "WWWWWWWWWWWWWWWWWWWWWWWWWWWW\tHH" }) |path| _ = try b.add(path);
    _ = try b.setOpen(.init(&.{0}), true);
    _ = try b.setOpen(.init(&.{ 0, 0 }), true);
    // Without labels there is no header.
    try b.setColumns(&.{ .{ .width = 100 }, .{ .width = 60 }, .{ .width = 60 } });
    try window.show();
    try app.check();
    try expectEqual(0, b.heads.strip.h);
    try expectEqual(null, b.header(0));
    const deep = firstInk(window, 102, 160, 42, 61).?;
    try expectEqual(deep, firstInk(window, 102, 160, 62, 81).?);
    // The long text ends where its column does.
    try expectEqual(deep, firstInk(window, 102, 160, 82, 101).?);
    try expect(102 + 3 <= deep and deep < 102 + 8);
    // At the right of its column.
    const right = firstInk(window, 163, 230, 42, 61).?;
    try expect(190 < right and right < 222);
    try expectEqual(right, firstInk(window, 163, 230, 62, 81).?);
}

test "the header of a browser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .{}, "");
    const plain = try b.group.widget.measure();
    for (0..4) |_| _ = try b.add("a\tb\tc");
    b.group.widget.setCallback(countCall, null);
    try b.setColumns(&.{ .{ .label = "One", .width = 100 }, .{ .label = "Two", .width = 60 }, .{ .label = "Three", .width = 80 } });
    const size = try b.group.widget.measure();
    try expect(plain.h + 10 < size.h and 240 <= size.w);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(b)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(b.area.view.y, b.heads.strip.bottom());
    try expect(!b.area.horizontal_bar.slider.widget.visible());
    const y = b.heads.strip.y + 5;
    const left = b.area.view.x;

    // Clicks, also when double, are only for the column.
    _ = try b.selectOnly(.init(&.{2}));
    calls = 0;
    try single(&s, window, left + 130, y, .{});
    try expectEqual(1, calls);
    try expectEqual(.column, b.reason);
    try expectEqual(1, b.chosen_column);
    try s.headless.click(window, left + 130, y);
    try app.check();
    try expectEqual(2, calls);
    try expectEqual(.column, b.reason);
    // Dragging an edge does not select anything or call back.
    try mouse(&s, window, left + 101, y, true);
    try moveTo(&s, window, left + 121, y + 60);
    try expectEqual(120, b.columnWidth(0));
    try expectEqual(60, b.columnWidth(1));
    try moveTo(&s, window, left - 50, y + 60);
    try expectEqual(4, b.columnWidth(0));
    try moveTo(&s, window, left + 301, y);
    try mouse(&s, window, left + 301, y, false);
    try expectEqual(300, b.columnWidth(0));
    try expectEqual(2, calls);
    try expectEqualSlices(u32, &.{2}, b.current.?.path());
    try expectEqual(size, try b.group.widget.measure());
    try expectEqual(size.w, window.widget().rect.w);
    // Now they do not fit, and the header scrolls along.
    try expect(b.area.horizontal_bar.slider.widget.visible());
    b.area.scrollTo(50, 0);
    try app.check();
    try expectEqual(left - 50, b.header(0).?.widget.rect.x);
    try expectEqual(left + 250, b.header(1).?.widget.rect.x);

    // Above the vertical bar there is nothing to click or drag.
    for (0..40) |_| _ = try b.add("a");
    try app.check();
    try expect(b.area.vertical_bar.slider.widget.visible());
    b.area.scrollTo(300 - b.area.view.w - 5, 0);
    try app.check();
    const corner = b.area.view.right() + 5;
    try expectEqual(corner, b.header(0).?.widget.rect.right());
    calls = 0;
    try mouse(&s, window, corner, y, true);
    try moveTo(&s, window, corner + 9, y);
    try mouse(&s, window, corner, y, false);
    try expectEqual(300, b.columnWidth(0));
    try expectEqual(0, calls);
    b.items.clear();

    // One that grows takes what is left.
    try b.setColumns(&.{ .{ .label = "One", .width = 20, .grow = 1 }, .{ .label = "Two", .width = 60 }, .{ .label = "Three", .width = 80 } });
    try app.check();
    try expect(!b.area.horizontal_bar.slider.widget.visible());
    const all = b.area.view.w;
    try expectEqual(all - 140, b.columnWidth(0));
    try mouse(&s, window, left + all - 140, y, true);
    try moveTo(&s, window, left + all - 120, y);
    try expectEqual(all - 120, b.columnWidth(0));
    try expectEqual(40, b.columnWidth(1));
    try moveTo(&s, window, left + all + 500, y);
    try expectEqual(4, b.columnWidth(1));
    try mouse(&s, window, left + all - 120, y, false);
    try expectEqual(80, b.columnWidth(2));
    try expectEqual(all, b.columnWidth(0) + b.columnWidth(1) + b.columnWidth(2));
    // It still grows and shrinks after that.
    const wide = window.widget().rect;
    window.widget().resize(.init(wide.x, wide.y, wide.w + 70, wide.h));
    try app.check();
    try expectEqual(all + 70, b.columnWidth(0) + b.columnWidth(1) + b.columnWidth(2));
    try expectEqual(80, b.columnWidth(2));

    try b.setColumns(&.{});
    try app.check();
    try expectEqual(0, b.heads.strip.h);
    // The callback may destroy the browser.
    try b.setColumns(&.{.{ .label = "One", .width = 100 }});
    b.group.widget.setCallback(destroyIt, null);
    try app.check();
    try single(&s, window, left + 40, y, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "the mouse pointer" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const field: *flitz.Input = try .create(&window.group, .init(0, 0, 100, 20), "");
    const b: *flitz.Browser = try .create(&window.group, .init(0, 100, 300, 200), "");
    _ = try b.add("row");
    try b.setColumns(&.{ .{ .label = "A", .width = 100 }, .{ .label = "B", .width = 100 } });
    try window.show();
    try app.check();
    const cursor = &s.headless.cursor;
    try moveTo(&s, window, 200, 50);
    try expectEqual(.default, cursor.*);
    try moveTo(&s, window, 50, 10);
    try expectEqual(.insert, cursor.*);
    // It stays while the button is held.
    try mouse(&s, window, 50, 10, true);
    try moveTo(&s, window, 200, 50);
    try expectEqual(.insert, cursor.*);
    try mouse(&s, window, 200, 50, false);
    try moveTo(&s, window, 201, 50);
    try expectEqual(.default, cursor.*);
    field.widget.deactivate();
    try moveTo(&s, window, 50, 10);
    try expectEqual(.default, cursor.*);

    const y = b.group.widget.rect.y + b.heads.strip.y + 5;
    const edge = b.area.view.x + 100;
    try moveTo(&s, window, edge, y);
    try expectEqual(.we, cursor.*);
    try moveTo(&s, window, edge + 30, y);
    try expectEqual(.default, cursor.*);
    try moveTo(&s, window, edge, y);
    try mouse(&s, window, edge, y, true);
    try moveTo(&s, window, edge + 20, y + 80);
    try expectEqual(.we, cursor.*);
    try mouse(&s, window, edge + 20, y + 80, false);
    try expectEqual(.default, cursor.*);

    // Inherited, and set while nothing moves.
    window.widget().setCursor(.cross);
    try expectEqual(.cross, cursor.*);
    app.setCursor(.wait);
    try expectEqual(.wait, cursor.*);
    app.setCursor(null);
    try expectEqual(.cross, cursor.*);
    // The system may have shown another one outside.
    try s.headless.post(window, .pointer_leave);
    try app.check();
    cursor.* = .default;
    try moveTo(&s, window, 200, 50);
    try expectEqual(.cross, cursor.*);

    // One of the program's own, and then another one.
    var rgba: [16]u8 = @splat(255);
    const pictures: [2]flitz.CursorPicture = @splat(.{ .image = .{ .width = 2, .height = 2, .rgba = &rgba }, .x = 0, .y = 1 });
    for (&pictures) |*p| {
        window.widget().setCursor(.{ .picture = p });
        try expect(cursor.* == .picture and cursor.picture == p);
    }
    // Only told when it is another one.
    cursor.* = .wait;
    try moveTo(&s, window, 202, 50);
    try expectEqual(.wait, cursor.*);
    const empty: flitz.CursorPicture = .{ .image = .{ .width = 0, .height = 0, .rgba = &.{} }, .x = 0, .y = 0 };
    window.widget().setCursor(.{ .picture = &empty });
    try expectEqual(.default, cursor.*);
    window.widget().setCursor(.{ .picture = &pictures[0] });
    try expect(cursor.* == .picture);
    window.widget().setCursor(null);
    try expectEqual(.default, cursor.*);
}

test "sizes of a picture for the mouse pointer" {
    const gpa = testing.allocator;
    // Red, half of a green that cannot be seen, blue and white.
    var four = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 0, 0, 0, 255, 255, 255, 255, 255, 255 };
    const p: flitz.CursorPicture = .{ .image = .{ .width = 2, .height = 2, .rgba = &four }, .x = 1, .y = 0 };
    const same = try p.scaled(gpa, 1);
    defer same.image.deinit(gpa);
    try testing.expectEqualSlices(u8, &four, same.image.rgba);
    try expect(same.x == 1 and same.y == 0);

    const twice = try p.scaled(gpa, 2);
    defer twice.image.deinit(gpa);
    try expect(twice.image.width == 4 and twice.image.height == 4);
    // The middle of the old pixel.
    try expect(twice.x == 3 and twice.y == 1);
    for (0..4) |y| for (0..4) |x| {
        const old = four[4 * (y / 2 * 2 + x / 2) ..][0..4];
        const new = twice.image.rgba[4 * (y * 4 + x) ..][0..4];
        try expectEqual(old[3], new[3]);
        if (old[3] != 0) try testing.expectEqualSlices(u8, old, new);
    };

    // The green does not shine through.
    const sharp: flitz.CursorPicture = .{ .image = p.image, .x = 1, .y = 1, .density = 2 };
    const half = try sharp.scaled(gpa, 1);
    defer half.image.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 170, 85, 170, 191 }, half.image.rgba);
    try expect(half.x == 0 and half.y == 0);
    const middle = try sharp.scaled(gpa, 3);
    defer middle.image.deinit(gpa);
    try expectEqual(3, middle.image.width);
    try testing.expectEqualSlices(u8, four[0..4], middle.image.rgba[0..4]);
    try testing.expectEqualSlices(u8, four[12..16], middle.image.rgba[32..36]);
    try testing.expectEqualSlices(u8, &.{ 255, 0, 0 }, middle.image.rgba[4..7]);
    try expect(126 < middle.image.rgba[7] and middle.image.rgba[7] < 129);

    // Half of the pixel in the middle for each.
    var grays = [_]u8{ 0, 0, 0, 255, 90, 90, 90, 255, 255, 255, 255, 255 };
    const three: flitz.CursorPicture = .{ .image = .{ .width = 3, .height = 1, .rgba = &grays }, .x = 0, .y = 0, .density = 1.5 };
    const two = try three.scaled(gpa, 1);
    defer two.image.deinit(gpa);
    try testing.expectEqualSlices(u8, &.{ 30, 30, 30, 255, 200, 200, 200, 255 }, two.image.rgba);

    // Never too large, and the shape stays.
    const wide = try gpa.alloc(u8, 1000 * 100 * 4);
    defer gpa.free(wide);
    @memset(wide, 255);
    const large: flitz.CursorPicture = .{ .image = .{ .width = 1000, .height = 100, .rgba = wide }, .x = 999, .y = 5000 };
    const smaller = try large.scaled(gpa, 3);
    defer smaller.image.deinit(gpa);
    try expect(smaller.image.width == 256 and smaller.image.height == 26);
    try expect(smaller.x == 255 and smaller.y == 25);
    for (smaller.image.rgba) |v| try expectEqual(255, v);
}

test "tooltips" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0.15;
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const g: *flitz.Group = try .create(&window.group, .init(0, 0, 200, 100), "");
    g.widget.tooltip = "group";
    const one: *flitz.Button = try .create(g, .init(0, 0, 100, 20), "one");
    one.widget.tooltip = "a@b;b";
    _ = try flitz.Button.create(g, .init(0, 40, 100, 20), "two");
    try window.show();
    try app.check();
    // Only after a while.
    try moveTo(&s, window, 10, 10);
    try expectEqual(null, flitz.Tooltip.shown());
    try app.wait(1);
    try expectText("a@b;b", tipText().?);
    const tip = flitz.Tooltip.shown().?;
    const r = tip.widget().rect;
    try expect(window.widget().rect.y + 20 <= r.y and 10 < r.w and r.w < 60);
    try expectEqual(0xffffe1, tip.surface.at(2, 2));
    // The next one at once. This has none, so that of the group is used.
    try moveTo(&s, window, 10, 50);
    try expectText("group", tipText().?);
    // A click hides it until the mouse is elsewhere.
    try mouse(&s, window, 10, 50, true);
    try expectEqual(null, flitz.Tooltip.shown());
    try mouse(&s, window, 10, 50, false);
    try moveTo(&s, window, 12, 50);
    try app.wait(0.25);
    try expectEqual(null, flitz.Tooltip.shown());
    try moveTo(&s, window, 250, 200);
    flitz.Tooltip.delay = 0;
    try moveTo(&s, window, 10, 10);
    try expect(flitz.Tooltip.shown() != null);
    // Long ones become several lines, and it stays on the screen.
    s.headless.screen_rect = .sized(320, 60);
    try moveTo(&s, window, 250, 200);
    try expectEqual(null, flitz.Tooltip.shown());
    one.widget.tooltip = "many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words many words";
    s.headless.screen_rect = .sized(500, 400);
    try moveTo(&s, window, 99, 19);
    const long = flitz.Tooltip.shown().?.widget().rect;
    try expect(long.w <= 407 and 30 < long.h and long.right() <= 500);
    // Taking away the widget, or the window.
    one.widget.destroy();
    try expectEqual(null, flitz.Tooltip.shown());
    try moveTo(&s, window, 10, 50);
    try expect(flitz.Tooltip.shown() != null);
    window.hide();
    try expectEqual(null, flitz.Tooltip.shown());
    try expectEqual(0, app.windows.items.len);
}

test "tooltips of parts of widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const bar: *flitz.Menu = try .create(.bar, &window.group, .init(0, 0, 300, 24), "");
    _ = try bar.add("File/Open", null, null);
    _ = try bar.add("Edit/Copy", null, null);
    bar.group.children.items[1].tooltip = "edit";
    const t: *flitz.TabGroup = try .create(&window.group, .init(0, 30, 300, 120));
    const card: *flitz.Group = try .create(&t.group, .{}, "Card");
    card.widget.tooltip = "card";
    const b: *flitz.Browser = try .create(&window.group, .init(0, 160, 300, 140), "");
    b.row_height = 20;
    b.group.widget.tooltip = "browser";
    (try b.add("a")).tooltip = "first";
    _ = try b.add("b");
    try b.setColumns(&.{.{ .label = "A", .width = 100 }});
    b.header(0).?.widget.tooltip = "header";
    try window.show();
    try app.check();
    const title = bar.barItem(1);
    try moveTo(&s, window, title.x + 5, 10);
    try expectText("edit", tipText().?);
    try moveTo(&s, window, bar.barItem(0).x + 5, 10);
    try expectEqual(null, flitz.Tooltip.shown());
    try moveTo(&s, window, 12, 42);
    try expectText("card", tipText().?);
    try moveTo(&s, window, 50, 160 + b.heads.strip.y + 5);
    try expectText("header", tipText().?);
    const top = 160 + b.area.view.y;
    try moveTo(&s, window, 50, top + 5);
    try expectText("first", tipText().?);
    try expect(window.widget().rect.y + top + 20 <= flitz.Tooltip.shown().?.widget().rect.y);
    try moveTo(&s, window, 50, top + 25);
    try expectText("browser", tipText().?);
    try press(&s, window, .escape, "");
    try expectEqual(null, flitz.Tooltip.shown());
}

fn plainTile(t: *flitz.TiledGroup, r: flitz.Rectangle) !*flitz.Widget {
    return .create(&t.group, r, "");
}

fn dragTo(s: *Setup, window: *flitz.Window, x: i32, y: i32, to_x: i32, to_y: i32) !void {
    try mouse(s, window, x, y, true);
    try moveTo(s, window, to_x, to_y);
    try mouse(s, window, to_x, to_y, false);
}

test "tiles with places" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const t: *flitz.TiledGroup = try .create(&window.group, .sized(300, 300));
    t.group.widget.setCallback(countCall, null);
    const a = try plainTile(t, .init(0, 0, 150, 150));
    const b = try plainTile(t, .init(150, 0, 150, 150));
    const c = try plainTile(t, .init(0, 150, 70, 150));
    const d = try plainTile(t, .init(70, 150, 80, 150));
    const e = try plainTile(t, .init(150, 150, 150, 150));
    try window.show();
    try app.check();
    calls = 0;
    const cursor = &s.headless.cursor;
    try moveTo(&s, window, 148, 50);
    try expectEqual(.we, cursor.*);
    try moveTo(&s, window, 30, 152);
    try expectEqual(.ns, cursor.*);
    try moveTo(&s, window, 151, 149);
    try expectEqual(.move, cursor.*);
    // Not at the outside, and not where the edge does not go.
    try moveTo(&s, window, 299, 50);
    try expectEqual(.default, cursor.*);
    try moveTo(&s, window, 70, 50);
    try expectEqual(.default, cursor.*);

    // In a corner in both directions, for all that are in line.
    try dragTo(&s, window, 151, 149, 171, 99);
    try expect(a.rect.eql(.init(0, 0, 170, 100)));
    try expect(b.rect.eql(.init(170, 0, 130, 100)));
    try expect(d.rect.eql(.init(70, 100, 100, 200)));
    try expect(e.rect.eql(.init(170, 100, 130, 200)));
    try expectEqual(1, calls);
    // Only a click.
    try single(&s, window, 170, 50, .{});
    try expectEqual(1, calls);
    // It takes others along, but not out of the group.
    t.group.widget.when.changed = true;
    try dragTo(&s, window, 170, 50, -80, 50);
    try expectEqual(3, calls);
    try expectEqual(0, a.rect.w);
    try expectEqual(0, c.rect.w);
    try expectEqual(0, d.rect.w);
    try expect(b.rect.eql(.init(0, 0, 300, 100)));
    // They come out again, one after the other.
    try dragTo(&s, window, 2, 200, 42, 200);
    try expectEqual(40, c.rect.w);
    try expectEqual(0, d.rect.w);
    try expectEqual(40, a.rect.w);
    try dragTo(&s, window, 40, 50, 100, 50);
    try expectEqual(100, a.rect.w);

    t.reset();
    try app.check();
    try expect(d.rect.eql(.init(70, 150, 80, 150)));
    // The last ones take the change. The place that was dragged to is kept
    // when there is no room for it.
    try t.moveRight(a, 200);
    try t.moveBottom(b, 50);
    try t.moveRight(b, 10); // Cannot move.
    window.widget().resize(.init(0, 0, 400, 300));
    try app.check();
    try expect(b.rect.eql(.init(200, 0, 200, 50)));
    window.widget().resize(.init(0, 0, 100, 300));
    try app.check();
    try expectEqual(100, a.rect.w);
    try expectEqual(0, b.rect.w);
    window.widget().resize(.init(0, 0, 300, 300));
    try app.check();
    try expect(a.rect.eql(.init(0, 0, 200, 50)));

    // Less of them, and none.
    t.reset();
    try app.check();
    t.group.widget.setCallback(destroyIt, null);
    t.group.widget.when = .{ .release = true };
    c.destroy();
    try app.check();
    try dragTo(&s, window, 150, 50, 160, 50);
    try expectEqual(0, window.group.children.items.len);
    const empty: *flitz.TiledGroup = try .create(&window.group, .sized(300, 300));
    try app.check();
    try single(&s, window, 100, 100, .{});
    try expect(empty.group.widget.visible());
}

test "tiles from a layout" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const layout_ = flitz.layout;
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const t: *flitz.TiledGroup = try .create(&window.group, .{});
    var tiles: [3]*flitz.Widget = undefined;
    for (&tiles) |*w| {
        w.* = try plainTile(t, .{});
        w.*.wanted = .{ .w = 100, .h = 60 };
    }
    try t.setTiles(layout_.row(&.{ layout_.fixed(tiles[0]), layout_.grow(layout_.column(&.{ layout_.grow(tiles[1]), layout_.fixed(tiles[2]) })) }));
    try window.group.setLayout(layout_.column(&.{layout_.grow(t)}), .{ .border = 0 });
    const size = try t.group.widget.measure();
    try expectEqual(200, size.w);
    try expectEqual(120, size.h);
    try window.show();
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 100, 120)));
    try expect(tiles[2].rect.eql(.init(100, 60, 100, 60)));
    try dragTo(&s, window, 100, 30, 60, 30);
    try dragTo(&s, window, 150, 60, 150, 90);
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 120)));
    try expect(tiles[1].rect.eql(.init(60, 0, 140, 90)));
    // The window stays as it is, and what grows is as the layout says.
    try expectEqual(size, try t.group.widget.measure());
    try expectEqual(200, window.widget().rect.w);
    window.widget().resize(.init(0, 0, 300, 220));
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 220)));
    try expect(tiles[2].rect.eql(.init(60, 190, 240, 30)));
    // The others take the place of a hidden one.
    tiles[2].hide();
    try app.check();
    try expect(tiles[1].rect.eql(.init(60, 0, 240, 220)));
    try expectEqual(60, tiles[0].rect.w);
    tiles[2].show();
    try app.check();
    try expect(tiles[2].rect.eql(.init(60, 190, 240, 30)));
    tiles[0].hide();
    try app.check();
    try expect(tiles[1].rect.eql(.init(0, 0, 300, 190)));
    tiles[0].show();
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 220)));
    t.reset();
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 100, 220)));
    try expectEqual(160, tiles[1].rect.h);
}

test "one tile grows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const t: *flitz.TiledGroup = try .create(&window.group, .sized(300, 100));
    var tiles: [3]*flitz.Widget = undefined;
    for (&tiles, 0..) |*w, i| w.* = try plainTile(t, .init(@intCast(100 * i), 0, 100, 100));
    t.group.resizable = .{ .child = tiles[1] };
    try window.show();
    try app.check();
    try dragTo(&s, window, 100, 50, 80, 50);
    window.widget().resize(.init(0, 0, 400, 100));
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 80, 100)));
    try expect(tiles[1].rect.eql(.init(80, 0, 220, 100)));
    try expect(tiles[2].rect.eql(.init(300, 0, 100, 100)));
}

test "a tile does not draw over others" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 50, "test");
    defer window.destroy();
    const t: *flitz.TiledGroup = try .create(&window.group, .sized(200, 50));
    const g: *flitz.Group = try .create(&t.group, .init(0, 0, 100, 50), "");
    g.resizable = .none;
    const wide: *flitz.Widget = try .create(g, .init(0, 0, 100, 50), "");
    try wide.setStyle(.box, &flitz.boxes.flat.symbol);
    try wide.setStyle(.color, .red);
    _ = try plainTile(t, .init(100, 0, 100, 50));
    try window.show();
    try app.check();
    const other = window.surface.at(150, 25);
    try t.moveRight(&g.widget, 40);
    try app.check();
    try expectEqual(0xff0000, window.surface.at(39, 25));
    try expectEqual(other, window.surface.at(45, 25));
    // Also when only that one is drawn again.
    wide.redraw();
    try app.check();
    try expectEqual(other, window.surface.at(45, 25));
}

test "messages and questions" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const dialog = flitz.dialog;
    const window: *flitz.Window = try .create(100, 100, "test");
    defer window.destroy();
    try window.show();
    try app.check();

    var a: Answer = .{ .s = &s, .key = .enter };
    try a.later();
    try dialog.alert("{d} & @more", .{3});
    try expectEqual(1, app.windows.items.len);
    const small = a.seen;
    try a.later();
    try dialog.message("{s}", .{"A long line that has to be broken because it does not fit at all. And some more of it, and more still, until it is enough."});
    try expect(small.w < a.seen.w and a.seen.w < 520);
    // So long that it scrolls.
    var long: [4000]u8 = @splat('x');
    for (0..long.len / 5) |i| long[5 * i] = ' ';
    try a.later();
    try dialog.message("{s}", .{long});
    try expect(a.seen.h < 520 and 400 < a.seen.h);

    try a.later();
    try expect(try dialog.ask("Yes?", .{}));
    a.key = .escape;
    try a.later();
    try expect(!try dialog.ask("Yes?", .{}));
    try a.later();
    try expectEqual(null, try dialog.choice("Which?", .{ .buttons = &.{ "A", "B", "C" }, .default = 1 }));
    a.key = .enter;
    try a.later();
    try expectEqual(1, try dialog.choice("Which?", .{ .buttons = &.{ "A", "B", "C" }, .default = 1 }));
    a = .{ .s = &s, .x = -20 };
    try a.later();
    try expectEqual(2, try dialog.choice("Which?", .{ .buttons = &.{ "A", "B", "C" }, .default = 1 }));

    // The old text is selected.
    a = .{ .s = &s, .text = "n", .key = .enter };
    try a.later();
    const text = (try dialog.input("Name:", "old")).?;
    defer testing.allocator.free(text);
    try expectEqualSlices(u8, "n", text);
    a = .{ .s = &s, .key = .escape };
    try a.later();
    try expectEqual(null, try dialog.password("Password:"));

    dialog.timeout = 0.01;
    defer dialog.timeout = null;
    try expectEqual(null, try dialog.choice("Nobody is here", .{ .buttons = &.{"A"} }));
    try expectEqual(1, app.windows.items.len);
}

test "color chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 155, "test");
    defer window.destroy();
    const k: *flitz.ColorChooser = try .create(&window.group, .sized(200, 155), "");
    k.group.widget.setCallback(countCall, null);
    try window.show();
    try app.check();
    calls = 0;
    try expect(k.setColor(.rgb(10, 20, 30)) and !k.setColor(.rgb(10, 20, 30)));
    for ([_]flitz.Color{ .rgb(1, 2, 3), .rgb(255, 0, 128), .rgb(7, 200, 7), .white, .black, .rgb(30, 30, 200) }) |c| {
        _ = k.setColor(c);
        try expectEqual(c.pixel(), k.color().?.pixel());
        try expectEqual(c.pixel(), k.hsv.rgb().color().pixel());
    }
    try expectEqual(0, calls);
    // Red at the top left, at full brightness.
    _ = k.setHsv(.{ .h = 1, .s = 0.5, .v = 1 });
    try single(&s, window, 2, 2, .{});
    try expectEqual(1, calls);
    try expectEqual(0xff0000, k.color().?.pixel());
    // The bar for the brightness, dragged past the end.
    try dragTo(&s, window, 190, 50, 190, 300);
    try expectEqual(0, k.color().?.pixel());
    try expectEqual(0, k.hsv.h);
    try expectEqual(1, k.hsv.s);
    // Only when the mouse button goes up.
    k.group.widget.when = .{ .release = true };
    calls = 0;
    try dragTo(&s, window, 190, 100, 190, 2);
    try expectEqual(1, calls);
    try expectEqual(0xff0000, k.color().?.pixel());
    // A cell, and putting a color there.
    const saved = flitz.ColorChooser.cells;
    defer flitz.ColorChooser.cells = saved;
    try single(&s, window, 200 * 4 / 16 + 5, 110, .{});
    try expectEqual(0x0000ff, k.color().?.pixel());
    for ([_]bool{ true, false }) |down|
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 150 }, .button = .right, .down = down, .time_ms = 0 } });
    try app.check();
    try expectEqual(0x0000ff, flitz.ColorChooser.cells[49].pixel());
    try expectEqual(null, if (k.setColor(null)) k.color() else .red);
    _ = k.setColor(.red);
    k.allows_none = true;
    try single(&s, window, 3, 110, .{});
    try expectEqual(null, k.color());
    // Of no size at all.
    k.showAlpha(true);
    window.widget().resize(.init(0, 0, 3, 3));
    try app.check();
    k.group.widget.resize(.sized(0, 0));
    try app.check();
}

test "color window" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const Chooser = flitz.ColorChooser;
    defer Chooser.mode = .rgb;
    var a: Answer = .{ .s = &s, .key = .escape };
    try a.later();
    try expectEqual(null, try Chooser.ask("Color", .{ .color = .red }, .{}));
    a.key = .enter;
    try a.later();
    const same = (try Chooser.ask("Color", .{ .color = null, .alpha = 0.5 }, .{ .none = true, .alpha = true })).?;
    try expectEqual(null, same.color);
    try expectEqual(0.5, same.alpha);

    var p: Chooser.Picker = undefined;
    try p.init("Color", .{ .color = .rgb(255, 128, 0) }, .{});
    defer p.deinit();
    try p.window.show();
    try app.check();
    try expectText("#ff8000", p.hex.text());
    try expectText("0.502", p.numbers[1].input.text());
    const modes = p.modes.widget();
    p.modes.setValue(1);
    modes.doCallback();
    try expectText("128", p.numbers[1].input.text());
    p.modes.setValue(2);
    modes.doCallback();
    try expectText("30", p.numbers[0].input.text());
    try p.hex.setText("#00ff00");
    p.hex.widget.doCallback();
    try expectText("120", p.numbers[0].input.text());
    // Not finished.
    try p.hex.setText("#00f");
    p.hex.widget.doCallback();
    try expectEqual(0x00ff00, p.chooser.color().?.pixel());
    try p.numbers[2].setValue(0.5);
    p.numbers[2].group.widget.doCallback();
    try expectText("#008000", p.hex.text());
}

/// A directory with some files in it.
const Fixture = struct {
    tmp: testing.TmpDir,
    path: [:0]u8,

    fn init() !Fixture {
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const io = testing.io;
        for ([_][]const u8{ "sub", "sub/deep", "other", ".hidden" }) |name| try tmp.dir.createDir(io, name, .default_dir);
        for ([_]struct { []const u8, usize }{
            .{ "a10.txt", 5 }, .{ "a2.txt", 3000 }, .{ "b & @c.zig", 10 }, .{ ".secret", 1 }, .{ "sub/in.txt", 1 }, .{ "x\u{fc}1", 1 }, .{ "x\u{f6}2", 1 },
        }) |v| {
            const data = try testing.allocator.alloc(u8, v[1]);
            defer testing.allocator.free(data);
            @memset(data, 'x');
            try tmp.dir.writeFile(io, .{ .sub_path = v[0], .data = data });
        }
        return .{ .tmp = tmp, .path = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator) };
    }
    fn deinit(f: *Fixture) void {
        testing.allocator.free(f.path);
        f.tmp.cleanup();
    }
};

fn expectRows(f: *const flitz.FileChooser, names: []const []const u8) !void {
    try expectEqual(names.len, f.rows.len);
    for (names, f.rows) |name, r| try expectText(name, r.entry.name);
}

fn chooserWindow(s: *Setup, options: flitz.FileChooser.Options) !struct { *flitz.Window, *flitz.FileChooser } {
    const window: *flitz.Window = try .create(0, 0, "test");
    errdefer window.destroy();
    const f: *flitz.FileChooser = try .create(&window.group, .{}, options);
    f.group.widget.setCallback(countCall, null);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(f)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try expect(f.name.widget.isFocused());
    return .{ window, f };
}

/// Where a row is in the window.
fn rowPlace(f: *const flitz.FileChooser, index: usize) struct { i32, i32 } {
    var x: i32 = 40;
    var y = f.list.area.view.y - f.list.area.y + f.list.row_height.? * @as(i32, @intCast(index)) + 5;
    var w: ?*const flitz.Widget = &f.list.group.widget;
    while (w) |v| : (w = if (v.parent) |g| &g.widget else null) if (v.parent != null) {
        x += v.rect.x;
        y += v.rect.y;
    };
    return .{ x, y };
}

fn clickRow(s: *Setup, window: *flitz.Window, f: *const flitz.FileChooser, index: usize, modifiers: flitz.event.Modifiers) !void {
    const x, const y = rowPlace(f, index);
    try single(s, window, x, y, modifiers);
}

fn selectedRows(f: *const flitz.FileChooser) usize {
    var n: usize = 0;
    for (f.rows) |r| n += @intFromBool(r.selected);
    return n;
}

test "a new text is shown from its beginning" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 40, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(0, 0, 100, 24), "&Name:");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = i.widget.takeFocus();
    try i.setText("a text that is a lot wider than the field");
    try app.check();
    try expect(0 < i.scroll_x);
    try i.setText("short");
    try app.check();
    try expectEqual(0, i.scroll_x);
}

test "choosing a file" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = x.path, .filters = &.{.{ .label = "Text", .pattern = "*.txt" }}, .filter = 1 });
    defer window.destroy();
    const accept = &f.accept_button.widget;
    try expectRows(f, &.{ "other", "sub", "a2.txt", "a10.txt", "b & @c.zig", "x\u{f6}2", "x\u{fc}1" });
    try expectText(x.path, f.directory);
    try expect(accept.flags.inactive);
    // It is all there, and nothing is wider than the window.
    const size = try window.widget().measure();
    try expectEqual(size.w, window.widget().rect.w);

    try clickRow(&s, window, f, 2, .{});
    try expectText("a2.txt", f.name.text());
    try expect(!accept.flags.inactive);
    app.wait(0.2) catch unreachable;
    try expectEqual(3000, f.preview.text.len);
    try expectText("3.0 kB", f.preview.info);
    try press(&s, window, .enter, "");
    try expectEqual(1, calls);
    try expectEqual(.accepted, f.outcome);
    const chosen = try std.fs.path.join(testing.allocator, &.{ x.path, "a2.txt" });
    defer testing.allocator.free(chosen);
    try expectText(chosen, f.paths[0]);

    // Sorting, which keeps the current one.
    const header = &f.list.header(1).?.widget;
    f.list.chosen_column = 1;
    f.list.reason = .column;
    f.list.group.widget.doCallback();
    try expectText("a2.txt", f.rows[6].entry.name);
    try expectEqual(6, f.list.current.?.path()[0]);
    try expect(std.mem.endsWith(u8, header.label, "@2>"));
    f.list.group.widget.doCallback();
    try expectText("a2.txt", f.rows[2].entry.name);
    f.list.chosen_column = 2;
    f.list.group.widget.doCallback();
    f.list.chosen_column = 0;
    f.list.group.widget.doCallback();
    try expectText("other", f.rows[0].entry.name);
    try app.check();

    // The filter, hidden files, and a pattern.
    f.filter_menu.setValue(0);
    f.filter_menu.widget().doCallback();
    try expectRows(f, &.{ "other", "sub", "a2.txt", "a10.txt" });
    _ = f.show_hidden.widget.setState(true);
    f.show_hidden.widget.doCallback();
    try expectRows(f, &.{ ".hidden", "other", "sub", "a2.txt", "a10.txt" });
    try f.name.setText("*.zig");
    accept.doCallback();
    try expectRows(f, &.{ ".hidden", "other", "sub", "b & @c.zig" });
    try expectText("", f.name.text());
    f.filter_menu.setValue(1);
    f.filter_menu.widget().doCallback();
    try expectEqual(9, f.rows.len);
    try expectEqual(1, calls);
}

test "going to other directories" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    // A double click.
    try clickRow(&s, window, f, 1, .{});
    try expectText("sub", f.name.text());
    const at_x, const at_y = rowPlace(f, 1);
    for ([_]bool{ true, false }) |down|
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = at_x, .y = at_y }, .button = .left, .down = down, .time_ms = 0 } });
    try app.check();
    try expectRows(f, &.{ "deep", "in.txt" });
    try expectText("", f.name.text());
    // The bar with the path, second from the end.
    const parts = f.path_bar.parts;
    const part = parts[parts.len - 2];
    const bar = f.path_bar.widget.rect;
    try single(&s, window, f.group.widget.rect.x + bar.x + part.x + 4, f.group.widget.rect.y + bar.y + 8, .{});
    try expectText(x.path, f.directory);
    // Letters are no shortcuts here, wherever the focus is.
    const list = f.place_list.group.widget;
    _ = f.place_list.group.widget.takeFocus();
    try expect(list.parent != null and !f.name.widget.isFocused());
    try typeText(&s, window, "c");
    try expectText("c", f.name.text());
    try expect(f.name.widget.isFocused());
    try expectEqual(0, calls);
    try f.name.setText("");
    // A new directory.
    var named: Answer = .{ .s = &s, .text = "made", .key = .enter };
    try named.later();
    f.new_directory.widget.doCallback();
    try expect(std.mem.endsWith(u8, f.directory, "made"));
    // access() of Wine does not know what is in an open directory.
    try expectEqual(.directory, (try x.tmp.dir.statFile(testing.io, "made", .{})).kind);
    try f.go("..");
    try x.tmp.dir.deleteDir(testing.io, "made");
    f.reload();
    // Typed, with completion: only one begins with "s".
    _ = f.name.widget.takeFocus();
    try typeText(&s, window, "s");
    try expectText("sub", f.name.text());
    try expectText("ub", f.name.selected());
    // That can be deleted.
    try press(&s, window, .backspace, "");
    try expectText("s", f.name.text());
    try typeText(&s, window, "u");
    try expectText("sub", f.name.text());
    try press(&s, window, .end, "");
    try press(&s, window, .none, "/");
    try expect(std.mem.endsWith(u8, f.directory, "sub"));
    try expectText("", f.name.text());
    try typeText(&s, window, "../");
    try expectText(x.path, f.directory);
    // Not in the middle of a character, and not when deleting.
    try typeText(&s, window, "x");
    try expectText("x", f.name.text());
    try typeText(&s, window, "y");
    try press(&s, window, .backspace, "");
    try typeText(&s, window, "zz");
    try expectText("xzz", f.name.text());
    // Nothing like that, so there is a message.
    var a: Answer = .{ .s = &s, .key = .enter };
    try a.later();
    f.accept_button.widget.doCallback();
    try expect(0 < a.seen.w);
    try expectEqual(0, calls);
    try expectText(x.path, f.directory);
    // Typing in the list, and the keys for the name and for going up.
    try clickRow(&s, window, f, 2, .{});
    try expect(!f.name.widget.isFocused());
    try hold(&s, window, @fromBackingInt('n'), .{ .alt = true });
    try expect(f.name.widget.isFocused());
    try expectText("a2.txt", f.name.selected());
    try clickRow(&s, window, f, 2, .{});
    try typeText(&s, window, "p");
    try expect(f.show_preview.value());
    try expectText("p", f.name.text());
    try f.go("sub/deep");
    try hold(&s, window, .up, .{ .alt = true });
    try expect(std.mem.endsWith(u8, f.directory, "sub"));
    try hold(&s, window, .up, .{ .alt = true });
    try expectText(x.path, f.directory);
    // One that is gone, and one that is too narrow to show.
    try x.tmp.dir.deleteTree(testing.io, "other");
    try clickRow(&s, window, f, 0, .{});
    try a.later();
    try f.name.setText("other/");
    f.accept_button.widget.doCallback();
    try expectText(x.path, f.directory);
    window.widget().resize(.init(0, 0, 60, 60));
    try app.check();
}

test "several files, directories and saving" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const Chooser = flitz.FileChooser;
    {
        const window, const f = try chooserWindow(&s, .{ .kind = .open_many, .directory = x.path });
        defer window.destroy();
        try clickRow(&s, window, f, 1, .{});
        try clickRow(&s, window, f, 3, .{ .shift = true });
        try expectText("", f.name.text());
        try expectText("&Open (2)", f.accept_button.widget.label);
        try expect((try f.accept_button.widget.vtable.measure(&f.accept_button.widget)).w <= f.accept_button.widget.rect.w);
        f.accept_button.widget.doCallback();
        try expectEqual(2, f.paths.len);
        try expect(std.mem.endsWith(u8, f.paths[1], "a10.txt"));
        try clickRow(&s, window, f, 4, .{});
        try expectText("b & @c.zig", f.name.text());
        try expectText("&Open", f.accept_button.widget.label);
        // Typing something else deselects them.
        try f.name.setText("q");
        f.name.widget.doCallback();
        try expectEqual(0, selectedRows(f));
    }
    {
        const window, const f = try chooserWindow(&s, .{ .kind = .directory, .directory = x.path });
        defer window.destroy();
        try expectRows(f, &.{ "other", "sub" });
        f.accept_button.widget.doCallback();
        try expectText(x.path, f.paths[0]);
        try clickRow(&s, window, f, 1, .{});
        f.accept_button.widget.doCallback();
        try expect(std.mem.endsWith(u8, f.paths[0], "sub"));
    }
    {
        const window, const f = try chooserWindow(&s, .{ .kind = .save, .directory = x.path, .name = "new.tar" });
        defer window.destroy();
        try expectText("new", f.name.selected());
        // Going elsewhere keeps the name, and it is not completed.
        try f.go("sub");
        try expectText("new.tar", f.name.text());
        f.accept_button.widget.doCallback();
        try expect(std.mem.endsWith(u8, f.paths[0], "new.tar"));
        try expectEqual(1, calls);
        _ = f.name.widget.takeFocus();
        f.name.select(100, 0);
        try typeText(&s, window, "i");
        try expectText("i", f.name.text());
        // Not without asking.
        try f.name.setText("in.txt");
        var a: Answer = .{ .s = &s, .key = .escape };
        try a.later();
        f.accept_button.widget.doCallback();
        try expectEqual(1, calls);
        a.key = .enter;
        try a.later();
        f.accept_button.widget.doCallback();
        try expectEqual(2, calls);
        // In a directory that does not exist.
        try f.name.setText("no/such");
        try a.later();
        f.accept_button.widget.doCallback();
        try expectEqual(2, calls);
    }
    // The whole thing, beginning where the last one was.
    var a: Answer = .{ .s = &s, .text = "in.txt", .key = .enter };
    try a.later();
    const result = (try Chooser.ask("Open", .{})).?;
    defer result.deinit();
    try expect(std.mem.endsWith(u8, result.path(), "in.txt"));
    a = .{ .s = &s, .key = .escape };
    try a.later();
    try expectEqual(null, try Chooser.ask("Open", .{ .directory = "/no/such/directory" }));
    try expectEqual(0, app.windows.items.len);
}

test "places and pictures in the file chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const sub = try std.fs.path.join(testing.allocator, &.{ x.path, "sub" });
    defer testing.allocator.free(sub);
    flitz.FileChooser.places = &.{.{ .label = "My @work", .path = sub }};
    defer flitz.FileChooser.places = &.{};
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    const last: u32 = @intCast(f.place_list.items.children.items.len - 1);
    _ = try f.place_list.selectOnly(.init(&.{last}));
    f.place_list.group.widget.doCallback();
    try expectText(sub, f.directory);

    const bytes = try flitz.png.encode(testing.allocator, &window.surface);
    defer testing.allocator.free(bytes);
    try x.tmp.dir.writeFile(testing.io, .{ .sub_path = "p.png", .data = bytes });
    const picture = try std.fs.path.join(testing.allocator, &.{ x.path, "p.png" });
    defer testing.allocator.free(picture);
    try f.preview.setFile(picture);
    try expect(f.preview.picture.image() != null);
    try app.check();
    // Broken, or not a file.
    try x.tmp.dir.writeFile(testing.io, .{ .sub_path = "p.png", .data = bytes[0..200] });
    try f.preview.setFile(picture);
    try expectEqual(null, f.preview.picture.image());
    try f.preview.setFile(sub);
    try expectText("", f.preview.info);
    try app.check();
    // Files are taken everywhere, but what is in the preview is no way into a directory.
    var r = f.preview.widget.rect;
    var up = f.preview.widget.parentWidget();
    while (up) |w| : (up = w.parentWidget()) if (w.asWindow() == null) {
        r.x += w.rect.x;
        r.y += w.rect.y;
    };
    const before = try testing.allocator.dupe(u8, f.directory);
    defer testing.allocator.free(before);
    try f.preview.setFile(x.path);
    const at = [2]i32{ r.x + 20, r.y + 20 };
    try expect(app.dragOver(window, at[0], at[1], .files));
    app.dragLeave();
    try carry(&s, window, at, .{ at[0] + 30, at[1] + 30 }, .{});
    try expectText(before, f.directory);
    try f.preview.setFile(sub);
    _ = f.show_preview.widget.setState(false);
    f.show_preview.widget.doCallback();
    try app.check();
    try expect(!f.preview.widget.visible());
}

fn comboWindow(s: *Setup, y: i32) !struct { *flitz.Window, *flitz.ComboBox } {
    const window: *flitz.Window = try .create(300, 300, "test");
    errdefer window.destroy();
    const b: *flitz.ComboBox = try .create(&window.group, .init(100, y, 120, 24), "&Size:");
    for ([_][]const u8{ "One", "T&wo @x", "Three" }) |name| try b.add(name);
    b.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, b };
}

test "combo box" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const b = try comboWindow(&s, 100);
    defer window.destroy();
    const t: Typist = .{ .s = &s, .window = window };
    try expect(b.input.widget.isFocused());
    try expectEqual(null, b.value());
    // The first one is below the field, although nothing is over it.
    try s.headless.click(window, 210, 112);
    try s.headless.click(window, 110, 124 + 20 + 9);
    try app.check();
    try expectText("T&wo @x", b.text());
    try expectEqual(1, b.value().?);
    try expectEqual(1, calls);
    try expect(b.group.widget.flags.changed);
    try expect(b.input.widget.isFocused());
    try expectText("T&wo @x", b.input.selected());
    // Typing replaces it, and is told about when the user is done.
    try typeText(&s, window, "One");
    try expectEqual(0, b.value().?);
    try typeText(&s, window, "x");
    try expectEqual(null, b.value());
    try expectEqual(1, calls);
    app.setFocus(null);
    try expectEqual(2, calls);
    _ = b.group.widget.takeFocus();
    // With the keys: down opens at the first, up at the last.
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try t.key(.enter, .{});
    try expectText("One", b.text());
    try expectEqual(3, calls);
    try b.setText("other");
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try t.key(.enter, .{});
    try expectText("Three", b.text());
    // Starts where it is, and escape leaves it.
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try t.key(.enter, .{});
    try expectEqual(1, b.value().?);
    try expectEqual(5, calls);
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try t.key(.escape, .{});
    try expectEqual(5, calls);
    // The letter of the label.
    app.setFocus(null);
    try hold(&s, window, .char('s'), .{ .alt = true });
    try expect(b.input.widget.isFocused());
    try b.setValue(null);
    try expectText("", b.text());
    try b.setValue(7);
    try expectText("", b.text());
    // An item may go away with the whole window.
    b.clear();
    try t.key(.down, .{});
    try b.add("last");
    b.group.widget.callback = .{ .function = closeAll };
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try t.key(.enter, .{});
    try expectEqual(0, window.group.children.items.len);
}

var popup_y: i32 = 0;
fn lookAtPopup(_: ?*anyopaque) void {
    for (app.windows.items) |w| if (w.kind == .popup) {
        popup_y = w.widget().rect.bottom();
    };
    flitz.app.modal().?.topWindow().?.group.clear();
}

test "a combo box at the bottom of the screen opens above" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const b = try comboWindow(&s, 100);
    defer window.destroy();
    const screen = app.screen(0, 0);
    window.widget().resize(.init(0, screen.bottom() - 130, 300, 130));
    b.group.widget.resize(.init(100, 100, 120, 24));
    try app.check();
    try app.addTimeout(0, .{ .function = lookAtPopup, .data = null });
    const y = window.widget().rect.y + b.group.widget.rect.y;
    try s.headless.click(window, 210, b.group.widget.rect.y + 12);
    try app.check();
    try expectEqual(y, popup_y);
}

fn expectRect(x: i32, y: i32, w: i32, h: i32, widget: *const flitz.Widget) !void {
    const r = widget.rect;
    try testing.expectEqualSlices(i32, &.{ x, y, w, h }, &.{ r.x, r.y, r.w, r.h });
}

fn sizedWidget(g: *flitz.Group, w: i32, h: i32) !*flitz.Widget {
    const new: *flitz.Widget = try .create(g, .{}, "");
    new.wanted = .{ .w = w, .h = h };
    return new;
}

test "packed group" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const g = &p.group;
    const top = try sizedWidget(g, 50, 20);
    const center = try sizedWidget(g, 100, 60);
    const left = try sizedWidget(g, 30, 10);
    const bottom = try sizedWidget(g, 200, 10);
    const right = try sizedWidget(g, 5, 70);
    try p.pack(.left, left);
    try p.pack(.bottom, bottom);
    try p.pack(.right, right);
    try p.fill(center);
    p.spacing = 2;
    p.border = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 };
    try window.group.setLayout(layout.column(&.{grow(p)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // 30 + 200 wide, and the right one decides the height.
    try expectRect(0, 0, 4 + 30 + 2 + 200, 6 + 20 + 2 + 10 + 2 + 70, window.widget());
    try expectRect(1, 2, 232, 20, top);
    try expectRect(1, 24, 30, 82, left);
    try expectRect(33, 96, 200, 10, bottom);
    try expectRect(228, 24, 5, 70, right);
    try expectRect(33, 24, 193, 70, center);
    // The middle takes what a hidden one leaves, and all of the change.
    top.hide();
    try app.check();
    try expectRect(33, 2, 193, 92, center);
    window.widget().resize(.init(0, 0, 336, 210));
    try app.check();
    try expectRect(33, 2, 293, 192, center);
    // Too small for all of them.
    window.widget().resize(.init(0, 0, 20, 5));
    try app.check();
    for (g.children.items) |w| try expect(0 <= w.rect.w and 0 <= w.rect.h);
    center.destroy();
    try app.check();
    try expectEqual(6 + 70 + 2 + 10, (try g.widget.measure()).h);
}

/// Enough for heights that follow from widths, and to see that this ends.
fn settle() !void {
    for (0..4) |_| try app.check();
}

test "a group that goes on in the next line" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .{});
    const w = &f.group.widget;
    const a = try sizedWidget(&f.group, 40, 10);
    const b = try sizedWidget(&f.group, 60, 20);
    const c = try sizedWidget(&f.group, 30, 15);
    const d = try sizedWidget(&f.group, 50, 10);
    f.spacing = 4;
    f.line_spacing = 2;
    f.border = .{ .left = 1, .top = 2, .right = 3, .bottom = 4 };
    const below = try sizedWidget(&window.group, 142, 10);
    try window.group.setLayout(layout.column(&.{ fixed(f), fixed(below), grow(layout.space) }), .{ .border = 0, .spacing = 0 });
    // It asks for the widest, and the other one makes the window wider. The height is right at once.
    try expectEqual(4 + 60, (try w.measure()).w);
    try window.show();
    try expectRect(0, 0, 142, 6 + 20 + 2 + 10 + 10, window.widget());
    try settle();
    try expectRect(0, 0, 142, 48, window.widget());
    // All in a line are as high as the highest of them. There is just enough room for 40 + 4 + 60 + 4 + 30.
    try expectRect(1, 2, 40, 20, a);
    try expectRect(45, 2, 60, 20, b);
    try expectRect(109, 2, 30, 20, c);
    try expectRect(1, 24, 50, 10, d);
    try expectRect(0, 38, 142, 10, below);

    // One pixel less. The window gets as high as it needs then, and what is below moves.
    below.wanted.w = 20;
    below.relayout();
    try settle();
    window.widget().resize(.sized(141, 48));
    try settle();
    try expectRect(45, 2, 60, 20, b);
    try expectRect(1, 24, 30, 15, c);
    try expectRect(35, 24, 50, 15, d);
    try expectRect(0, 43, 141, 10, below);
    try expectRect(0, 0, 141, 53, window.widget());
    try expectEqual(@as(i32, 53), window.known_limits.min_h);
    // Not narrower than the widest one, all below each other.
    window.widget().resize(.sized(10, 53));
    try settle();
    try expectRect(0, 0, 64, 6 + 10 + 20 + 15 + 10 + 3 * 2 + 10, window.widget());
    // Wide enough for one line. The window stays high, but may become lower again.
    window.widget().resize(.sized(300, 200));
    try settle();
    try expectEqual(26, w.rect.h);
    try expectEqual(@as(i32, 36), window.known_limits.min_h);
    try expectRect(143, 2, 50, 20, d);

    // Hidden ones take no room, and those that are new or gone count at once.
    b.hide();
    try settle();
    try expectRect(45, 2, 30, 15, c);
    try expectEqual(21, w.rect.h);
    a.destroy();
    try settle();
    try expectRect(1, 2, 30, 15, c);
    _ = try sizedWidget(&f.group, 5, 40);
    try settle();
    try expectEqual(46, w.rect.h);
    f.group.clear();
    try settle();
    try expectEqual(6, w.rect.h);
    try expectEqual(4, (try w.measure()).w);
    // Destroyed while it is about to ask for another height.
    _ = try sizedWidget(&f.group, 5, 40);
    try window.widget().layout();
    w.destroy();
    try settle();
}

test "how a group with lines uses the room that is left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 200, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .sized(120, 200));
    var all: [5]*flitz.Widget = undefined;
    for (&all, [_]i32{ 40, 50, 30, 20, 45 }) |*w, wide| w.* = try sizedWidget(&f.group, wide, 10);
    f.spacing = 5;
    try window.show();
    const Case = struct { alignment: flitz.FlowGroup.Alignment, equal: bool, x: [5]i32, w: [5]i32 };
    const cases = [_]Case{
        // 95, 105 and nothing more: 40 50 | 30 20 45.
        .{ .alignment = .start, .equal = false, .x = .{ 0, 45, 0, 35, 60 }, .w = .{ 40, 50, 30, 20, 45 } },
        .{ .alignment = .center, .equal = false, .x = .{ 12, 57, 7, 42, 67 }, .w = .{ 40, 50, 30, 20, 45 } },
        .{ .alignment = .end, .equal = false, .x = .{ 25, 70, 15, 50, 75 }, .w = .{ 40, 50, 30, 20, 45 } },
        // Not the last line.
        .{ .alignment = .fill, .equal = false, .x = .{ 0, 58, 0, 35, 60 }, .w = .{ 53, 62, 30, 20, 45 } },
        // Two of 50 beside each other, also the lonely one at the end.
        .{ .alignment = .start, .equal = true, .x = .{ 0, 55, 0, 55, 0 }, .w = @splat(50) },
        .{ .alignment = .center, .equal = true, .x = .{ 7, 62, 7, 62, 7 }, .w = @splat(50) },
        .{ .alignment = .end, .equal = true, .x = .{ 15, 70, 15, 70, 15 }, .w = @splat(50) },
        .{ .alignment = .fill, .equal = true, .x = .{ 0, 63, 0, 63, 0 }, .w = .{ 58, 57, 58, 57, 58 } },
    };
    for ([_]bool{ false, true }) |right_to_left| {
        app.setRightToLeft(right_to_left);
        for (cases) |case| {
            f.alignment = case.alignment;
            f.equal = case.equal;
            f.group.widget.relayout();
            try settle();
            for (all, case.x, case.w, 0..) |w, x, wide, i| {
                const line: i32 = @intCast(i / 2);
                const y = 15 * if (case.equal) line else @min(1, line);
                try expectRect(if (right_to_left) 120 - x - wide else x, y, wide, 10, w);
            }
        }
    }
    app.setRightToLeft(false);
    // The room for so many that follow each other, or for all if there are fewer.
    f.equal = false;
    f.least_per_line = 2;
    try expectEqual(95, (try f.group.widget.measure()).w);
    f.least_per_line = 3;
    try expectEqual(130, (try f.group.widget.measure()).w);
    f.least_per_line = 99;
    try expectEqual(205, (try f.group.widget.measure()).w);
    f.least_per_line = 0;
    try expectEqual(50, (try f.group.widget.measure()).w);
    // Before it has a place, it is as high as it needs to be for the width that it was given.
    const other: *flitz.FlowGroup = try .create(&window.group, .{});
    for (0..4) |_| _ = try sizedWidget(&other.group, 40, 10);
    try expectEqual(55, (try other.group.widget.measure()).h);
    other.group.widget.wanted.w = 85;
    try expectEqual(25, (try other.group.widget.measure()).h);
    // One that is wider than all of the room, and then no room at all.
    all[3].wanted.w = 500;
    all[3].relayout();
    try settle();
    try expectRect(0, 30, 120, 10, all[3]);
    f.group.widget.resize(.sized(0, 0));
    try settle();
    for (all) |w| try expect(0 <= w.rect.w and 0 <= w.rect.h);
}

test "the labels and the font of a group with lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 300, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .sized(400, 300));
    const plain = try sizedWidget(&f.group, 40, 10);
    const name: *flitz.Input = try .create(&f.group, .{}, "A name:");
    const last = try sizedWidget(&f.group, 40, 10);
    f.border = .all(3);
    try window.show();
    try s.headless.post(window, .focus_in);
    try settle();
    const m = try name.widget.labelMargins();
    try expect(20 < m.left);
    try expectEqual(3 + 40 + 5 + m.left, name.widget.rect.x);
    try expectEqual(name.widget.rect.right() + m.right + 5, last.rect.x);
    // Twice as much room between and around them for letters that are twice as large.
    try f.group.widget.setStyle(.label_size, 24);
    f.group.widget.relayout();
    try settle();
    try expectRect(6, 6, 40, name.widget.rect.h, plain);
    try expectEqual(6 + 40 + 10 + m.left, name.widget.rect.x);

    // The keys go through it as they do through a row, and up and down to what is above and below.
    f.group.clear();
    var buttons: [4]*flitz.Button = undefined;
    for (&buttons) |*b| b.* = try .createCheck(&f.group, .{}, "Check");
    f.border = .{};
    f.group.widget.resize(.sized(2 * (try buttons[0].widget.measure()).w + 10, 300));
    try settle();
    try expectEqual(buttons[0].widget.rect.x, buttons[2].widget.rect.x);
    try expect(buttons[0].widget.rect.y < buttons[2].widget.rect.y);
    _ = buttons[0].widget.takeFocus();
    try press(&s, window, .right, "");
    try expect(buttons[1].widget.isFocused());
    try press(&s, window, .down, "");
    try expect(buttons[3].widget.isFocused());
    try press(&s, window, .left, "");
    try expect(buttons[2].widget.isFocused());
    try press(&s, window, .up, "");
    try expect(buttons[0].widget.isFocused());
    app.setRightToLeft(true);
    try settle();
    try press(&s, window, .left, "");
    try expect(buttons[1].widget.isFocused());
    app.setRightToLeft(false);
}

test "a group with lines that scrolls, and one in a section" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 90, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .sized(200, 90), "");
    try scroll.group.widget.setStyle(.box, &flitz.boxes.none.symbol);
    scroll.area.horizontal = .never;
    const f: *flitz.FlowGroup = try .create(scroll.content, .{});
    const w = &f.group.widget;
    for (0..10) |_| _ = try sizedWidget(&f.group, 60, 20);
    try scroll.content.setLayout(layout.column(&.{fixed(f)}), .{ .border = 0 });
    try window.show();
    try settle();
    // Three beside each other would need 190, which there is not beside the scrollbar.
    const thick = flitz.Scrollbar.thickness;
    try expectEqual(200 - thick, w.rect.w);
    try expectEqual(5 * 20 + 4 * 5, w.rect.h);
    try expectEqual(w.rect.h, scroll.area.content.h);
    window.widget().resize(.sized(190, 200));
    scroll.group.widget.resize(.sized(190, 200));
    try settle();
    try expect(!scroll.area.vertical_bar.slider.widget.visible());
    try expectRect(0, 0, 190, 4 * 20 + 3 * 5, w);

    // With the scrollbar it is lower than without. It does not go on forever.
    f.group.clear();
    for ([_][2]i32{ .{ 100, 20 }, .{ 60, 50 }, .{ 60, 50 } }) |size| _ = try sizedWidget(&f.group, size[0], size[1]);
    scroll.group.widget.resize(.sized(170, 90));
    try settle();
    try settle();
    var layouts: usize = 0;
    for (0..20) |_| {
        const before = w.rect;
        try app.check();
        layouts += @intFromBool(!before.eql(w.rect) or app.damaged);
    }
    try expectEqual(0, layouts);

    // In a section in a window that has no spare room.
    const second: *flitz.Window = try .create(0, 0, "test");
    defer second.destroy();
    const section: *flitz.SectionGroup = try .create(&second.group, .{}, "Section");
    const inner: *flitz.FlowGroup = try .create(section.inside, .{});
    for (0..6) |_| _ = try sizedWidget(&inner.group, 60, 20);
    inner.least_per_line = 2;
    try section.inside.setLayout(layout.column(&.{fixed(inner)}), .{});
    try second.group.setLayout(layout.column(&.{ fixed(section), grow(layout.space) }), .{});
    try second.show();
    try settle();
    try expectEqual(3 * 20 + 2 * 5, inner.group.widget.rect.h);
    const low = second.widget().rect;
    second.widget().resize(.sized(low.w + 65, low.h));
    try settle();
    try expectEqual(2 * 20 + 5, inner.group.widget.rect.h);
    second.widget().resize(.sized(low.w + 65, second.known_limits.min_h));
    try settle();
    try expect(second.widget().rect.h < low.h);
    second.widget().resize(.sized(low.w, second.widget().rect.h));
    try settle();
    try expect(low.eql(second.widget().rect));
    try expectEqual(3 * 20 + 2 * 5, inner.group.widget.rect.h);
}

/// The next picture has all in its place, and nothing changes after it.
fn expectSettled(window: *flitz.Window) !void {
    try app.flush();
    const r = window.widget().rect;
    const pixels = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(pixels);
    try settle();
    try expectEqual(r, window.widget().rect);
    try testing.expectEqualSlices(u32, pixels, window.surface.pixels);
    try expect(!app.damaged);
}

test "a height that follows from the width is right before anything is drawn" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const f: *flitz.FlowGroup = try .create(&window.group, .{});
    for (0..6) |_| _ = try sizedWidget(&f.group, 60, 20);
    const tags: *flitz.TagInput = try .create(&window.group, .{}, "");
    tags.input.columns = 5;
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .{}, "");
    scroll.area.horizontal = .never;
    const inner: *flitz.FlowGroup = try .create(scroll.content, .{});
    for (0..9) |_| _ = try sizedWidget(&inner.group, 60, 20);
    const inner_tags: *flitz.TagInput = try .create(scroll.content, .{}, "");
    inner_tags.input.columns = 5;
    const last = try sizedWidget(scroll.content, 10, 10);
    try scroll.content.setLayout(layout.column(&.{ fixed(inner), fixed(inner_tags), fixed(last) }), .{});
    try window.group.setLayout(layout.column(&.{ fixed(f), fixed(tags), grow(scroll) }), .{});
    try window.show();
    try expectSettled(window);
    const h = window.widget().rect.h;
    for ([_]i32{ 500, 200, 290, 150, 1000, 180 }) |w| {
        window.widget().resize(.sized(w, h));
        try expectSettled(window);
        for ([_]*flitz.Widget{ &f.group.widget, &tags.group.widget, &inner.group.widget, &inner_tags.group.widget }) |v|
            try expectEqual((try v.measure()).h, v.rect.h);
    }
    var buffer: [10]u8 = undefined;
    for (0..12) |i| {
        const tag = try std.fmt.bufPrint(&buffer, "number {d}", .{i});
        try expect(try tags.add(tag));
        try expect(try inner_tags.add(tag));
        try expectSettled(window);
        try expectEqual((try tags.group.widget.measure()).h, tags.group.widget.rect.h);
        try expectEqual((try inner_tags.group.widget.measure()).h, inner_tags.group.widget.rect.h);
    }
    // One in a window that is not open yet waits for that.
    const other: *flitz.Window = try .create(130, 200, "test");
    defer other.destroy();
    const early: *flitz.FlowGroup = try .create(&other.group, .{});
    for (0..4) |_| _ = try sizedWidget(&early.group, 60, 20);
    try other.group.setLayout(layout.column(&.{ fixed(early), grow(layout.space) }), .{ .border = 0 });
    try other.widget().layout();
    try settle();
    try other.show();
    try expectSettled(other);
    try expectEqual(2 * 20 + 5, early.group.widget.rect.h);
}

test "tags beside a scrollbar that comes and goes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .sized(200, 90), "");
    try scroll.group.widget.setStyle(.box, &flitz.boxes.none.symbol);
    scroll.area.horizontal = .never;
    const tags: *flitz.TagInput = try .create(scroll.content, .{}, "");
    tags.input.columns = 5;
    for ([_][]const u8{ "one", "two", "three", "four", "five", "six", "seven" }) |tag| try expect(try tags.add(tag));
    try scroll.content.setLayout(layout.column(&.{fixed(tags)}), .{ .border = 0 });
    try window.show();
    // It ends with each size, also where the bar takes the room that makes it unnecessary.
    for (60..200) |w| for ([_]i32{ 30, 55, 80 }) |h| {
        scroll.group.widget.resize(.sized(@intCast(w), h));
        try settle();
        try expect(!app.damaged);
    };
}

test "a window is as high as its lines need from the start" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const tags: *flitz.TagInput = try .create(&window.group, .{}, "");
    tags.input.columns = 10;
    for ([_][]const u8{ "one", "two", "three", "four", "five", "six" }) |tag| try expect(try tags.add(tag));
    const wide = try sizedWidget(&window.group, 500, 10);
    try window.group.setLayout(layout.column(&.{ fixed(tags), fixed(wide) }), .{});
    try window.show();
    const h = window.widget().rect.h;
    try settle();
    try expectEqual(1, tags.height.needed);
    try expectEqual(h, window.widget().rect.h);
    try expectEqual((try window.widget().measure()).h, h);
}

test "bars that close" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const top: *flitz.BarGroup = try .create(&p.group, .{}, "Top");
    const field: *flitz.Input = try .create(&top.group, .{}, "&Name:");
    try top.group.setLayout(layout.row(&.{grow(field)}), .{ .border = 1 });
    const side: *flitz.BarGroup = try .create(&p.group, .{}, "Side");
    const button: *flitz.Button = try .create(&side.group, .{}, "&Go");
    button.widget.setCallback(countCall, null);
    try p.pack(.left, side);
    try side.group.setLayout(layout.column(&.{grow(button)}), .{ .border = 1 });
    const center = try sizedWidget(&p.group, 100, 60);
    try p.fill(center);
    // One beside it in a layout.
    const other: *flitz.BarGroup = try .create(&window.group, .{}, "Other");
    _ = try sizedWidget(&other.group, 20, 20);
    try other.group.setLayout(layout.row(&.{grow(other.group.children.items[0])}), .{ .border = 0 });
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(other) }), .{ .border = 0, .spacing = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    const open_size = (try top.group.widget.measure()).h;
    try expectEqual(open_size, top.group.widget.rect.h);
    try expect(20 < open_size);
    try expectEqual(1 + top.strip + 1 + (try field.widget.labelMargins()).left, field.widget.rect.x);
    const center_h = center.rect.h;
    _ = field.widget.takeFocus();

    // A click on the strip closes it, and nothing in it has the focus then.
    try single(&s, window, 5, 10, .{});
    try expect(!top.is_open);
    try expect(!top.group.widget.containsOptional(app.focus()));
    try expectEqual(top.strip, top.group.widget.rect.h);
    try expectEqual(center_h + open_size - top.strip, center.rect.h);
    // The tab key does not go there.
    for (0..4) |_| {
        try press(&s, window, .tab, "");
        try expect(!top.group.widget.containsOptional(app.focus()));
    }
    // A shortcut for a button works while its bar is closed.
    try expect(side.setOpen(false));
    try expect(!side.setOpen(false));
    try app.check();
    try expectEqual(side.strip, side.group.widget.rect.w);
    try hold(&s, window, .char('g'), .{ .alt = true });
    try expectEqual(1, calls);
    try expect(!side.is_open);
    // One for a field has to show it.
    try hold(&s, window, .char('n'), .{ .alt = true });
    try expect(top.is_open and field.widget.isFocused());
    try expectEqual(open_size, top.group.widget.rect.h);
    // Leaving the strip before the release does nothing.
    try mouse(&s, window, 5, 10, true);
    try moveTo(&s, window, 60, 60);
    try mouse(&s, window, 60, 60, false);
    try expect(top.is_open);
    // Anywhere on the closed bar opens it.
    try expect(top.setOpen(false));
    try app.check();
    try single(&s, window, 60, 5, .{});
    try expect(top.is_open);

    const other_y = other.group.widget.rect.y;
    try expect(other.setOpen(false));
    try app.check();
    try expectEqual(other.strip, other.group.widget.rect.h);
    try expect(other_y < other.group.widget.rect.y);
    try expect(other.setOpen(true));
    try app.check();
    try expectEqual(other_y, other.group.widget.rect.y);
    top.group.widget.callback = .{ .function = destroyIt };
    try single(&s, window, 5, 10, .{});
    try expectEqual(1, p.group.children.items.len - 1);
}

test "a bar that is placed by coordinates" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const b: *flitz.BarGroup = try .create(&window.group, .init(0, 0, 200, 30), "Bar");
    const inside: *flitz.Widget = try .create(&b.group, .init(20, 5, 50, 20), "");
    try window.show();
    try app.check();
    try expectEqual(30, (try b.group.widget.measure()).h);
    try expect(b.setOpen(false));
    try app.check();
    try expectEqual(b.strip, b.group.widget.rect.h);
    // It must not grow back with the window.
    window.widget().resize(.init(0, 0, 300, 100));
    try app.check();
    try expectRect(0, 0, 300, b.strip, &b.group.widget);
    try expectRect(20, 5, 50, 20, inside);
    try expect(b.setOpen(true));
    try app.check();
    try expectRect(0, 0, 300, 30, &b.group.widget);
    try expectRect(20, 5, 50, 20, inside);
    try expectEqual(30, (try b.group.widget.measure()).h);
}

test "a bar with coordinates keeps the size it was made for" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PackedGroup = try .create(&window.group, .{});
    const packed_bar: *flitz.BarGroup = try .create(&p.group, .init(0, 0, 200, 30), "One");
    const upright: *flitz.BarGroup = try .create(&p.group, .init(0, 0, 40, 50), "Two");
    try p.pack(.left, upright);
    const below: *flitz.BarGroup = try .create(&window.group, .init(0, 0, 150, 26), "Three");
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(below) }), .{ .border = 0, .spacing = 0 });
    try window.show();
    try app.check();
    const before = try window.widget().measure();
    try expectEqual(200, before.w);
    window.widget().resize(.init(0, 0, 500, 300));
    try app.check();
    for ([_]*flitz.BarGroup{ packed_bar, upright, below }) |b| {
        const size = try b.group.widget.measure();
        try expect(b.setOpen(false));
        try app.check();
        try expect(b.setOpen(true));
        try app.check();
        const after = try b.group.widget.measure();
        try expectEqual(size.w, after.w);
        try expectEqual(size.h, after.h);
    }
    const after = try window.widget().measure();
    try expectEqual(before.w, after.w);
    try expectEqual(before.h, after.h);
    window.widget().resize(.init(0, 0, 210, 120));
    try app.check();
    try expectRect(0, 0, 210, 30, &packed_bar.group.widget);
    try expectRect(0, 30, 40, 64, &upright.group.widget);
    // The label is a tooltip while there is no room for it.
    _ = upright.setOpen(false);
    try expectText("Two", upright.group.widget.tooltip);
    _ = upright.setOpen(true);
    try expectText("", upright.group.widget.tooltip);
}

const SectionTest = struct {
    s: Setup,
    window: *flitz.Window,
    section: *flitz.SectionGroup,
    field: *flitz.Input,
    loud: *flitz.Button,
    below: *flitz.Button,

    fn start(x: *SectionTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 300, "test");
        errdefer x.window.destroy();
        const g = &x.window.group;
        x.section = try .create(g, .{}, "&Section");
        x.section.group.widget.setCallback(countCall, null);
        x.field = try .create(x.section.inside, .{}, "");
        x.loud = try .createCheck(x.section.inside, .{}, "&Loud");
        try x.section.inside.setLayout(layout.column(&.{ fixed(x.field), fixed(x.loud) }), .{});
        x.below = try .create(g, .{}, "Below");
        try g.setLayout(layout.column(&.{ fixed(x.section), fixed(x.below), grow(layout.space) }), .{ .border = 0, .spacing = 0 });
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        calls = 0;
    }

    fn end(x: *SectionTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn clickHeading(x: *SectionTest) !void {
        const r = x.section.heading.widget.rect;
        try single(&x.s, x.window, 40, @divTrunc(r.h, 2), .{});
    }
};

test "a section that opens and closes" {
    var x: SectionTest = undefined;
    try x.start();
    defer x.end();
    const s = x.section;
    const w = &s.group.widget;
    const h = s.heading.widget.rect.h;
    const open = try w.measure();
    try expect(s.isOpen() and s.heading.value());
    try expectRect(0, 0, 300, open.h, w);
    try expectRect(s.indent, h, 300 - s.indent, open.h - h, &s.inside.widget);
    try expectEqual(open.h, x.below.widget.rect.y);

    // What is below moves, and it does not become narrower.
    try x.clickHeading();
    try expect(!s.isOpen() and !s.heading.value());
    try expectEqual(1, calls);
    try expectEqual(h, w.rect.h);
    try expectEqual(h, x.below.widget.rect.y);
    try expectEqual(open.w, (try w.measure()).w);
    try expect(!x.field.widget.reallyVisible());
    try x.clickHeading();
    try expect(s.isOpen());
    try expectEqual(2, calls);
    try expectRect(0, 0, 300, open.h, w);
    try expectEqual(open.h, x.below.widget.rect.y);

    // The program does not hear about itself.
    try expect(!s.setOpen(true));
    try expect(s.setOpen(false));
    try expect(!s.setOpen(false));
    try expect(!s.heading.value());
    try expectEqual(2, calls);
    try app.check();
    try expectEqual(h, x.below.widget.rect.y);
}

test "the keys for a section" {
    var x: SectionTest = undefined;
    try x.start();
    defer x.end();
    const s = x.section;
    // The arrow keys open and close it, as in a tree.
    for ([_]bool{ false, true }) |mirrored| {
        app.right_to_left = mirrored;
        defer app.right_to_left = false;
        calls = 0;
        try expect(s.heading.widget.takeFocus());
        const close: flitz.event.Key = if (mirrored) .right else .left;
        const open: flitz.event.Key = if (mirrored) .left else .right;
        try press(&x.s, x.window, close, "");
        try expect(!s.isOpen());
        try press(&x.s, x.window, open, "");
        try expect(s.isOpen() and s.heading.widget.isFocused());
        try expectEqual(2, calls);
        // Those are for something else.
        try hold(&x.s, x.window, close, .{ .shift = true });
        try expect(s.isOpen());
    }
    try expect(s.heading.widget.takeFocus());
    try press(&x.s, x.window, .space, " ");
    try expect(!s.isOpen());
    // The tab key goes past what is closed, and into what is open.
    try press(&x.s, x.window, .tab, "");
    try expect(x.below.widget.isFocused());
    try hold(&x.s, x.window, .tab, .{ .shift = true });
    try expect(s.heading.widget.isFocused());
    try press(&x.s, x.window, .space, " ");
    try press(&x.s, x.window, .tab, "");
    try expect(x.field.widget.isFocused());

    // Nothing in there reacts while it is closed.
    try hold(&x.s, x.window, .char('l'), .{ .alt = true });
    try expect(x.loud.value());
    _ = s.setOpen(false);
    try hold(&x.s, x.window, .char('l'), .{ .alt = true });
    try expect(x.loud.value());
    try hold(&x.s, x.window, .char('s'), .{ .alt = true });
    try expect(s.isOpen());
}

test "a section that opens in a window without spare room" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const a: *flitz.SectionGroup = try .create(&window.group, .{}, "Section");
    _ = try flitz.Widget.create(a.inside, .init(0, 0, 50, 100), "");
    const below: *flitz.Button = try .create(&window.group, .{}, "Below");
    try window.group.setLayout(layout.column(&.{ fixed(a), fixed(below) }), .{});
    _ = a.setOpen(false);
    try window.show();
    try app.check();
    const old = window.widget().rect.h;
    _ = a.setOpen(true);
    try app.check();
    try expectEqual(old + 100, window.widget().rect.h);
    try expect(below.widget.rect.bottom() < window.widget().rect.h);
    // It does not become smaller by itself.
    _ = a.setOpen(false);
    try app.check();
    try expectEqual(old + 100, window.widget().rect.h);
}

var section_order: [4]u8 = undefined;
var section_calls: usize = 0;
fn noteSection(_: *flitz.Widget, data: ?*anyopaque) void {
    const letter: *const u8 = @ptrCast(data.?);
    section_order[section_calls] = letter.*;
    section_calls += 1;
}
fn destroySection(_: *flitz.Widget, data: ?*anyopaque) void {
    const s: *flitz.SectionGroup = @ptrCast(@alignCast(data.?));
    section_calls += 1;
    s.group.widget.destroy();
}

test "the focus in a section that is closed" {
    for ([_]bool{ false, true }) |destroys| {
        var x: SectionTest = undefined;
        try x.start();
        defer x.end();
        const s = x.section;
        x.field.widget.when = .{ .release = true };
        section_calls = 0;
        if (destroys) {
            x.field.widget.setCallback(destroySection, s);
        } else {
            x.field.widget.setCallback(noteSection, @constCast(&"fs"[0]));
            s.group.widget.setCallback(noteSection, @constCast(&"fs"[1]));
        }
        try expect(x.field.widget.takeFocus());
        try typeText(&x.s, x.window, "ab");
        try expectEqual(0, section_calls);
        // The heading gets it, and the field tells first what was typed.
        try x.clickHeading();
        if (destroys) {
            // The section did not call back after that.
            try expectEqual(1, section_calls);
            try expectEqual(0, calls);
            try expectEqual(2, x.window.group.children.items.len + 1);
            continue;
        }
        try expectText("fs", section_order[0..section_calls]);
        try expect(s.heading.widget.isFocused());
        // Elsewhere it stays.
        _ = s.setOpen(true);
        try expect(x.below.widget.takeFocus());
        _ = s.setOpen(false);
        try expect(x.below.widget.isFocused());
    }
}

/// How many pixels have this color in a part of the window.
fn pixelsOf(window: *flitz.Window, r: flitz.Rectangle, color: flitz.Color) usize {
    var n: usize = 0;
    var y = r.y;
    while (y < r.bottom()) : (y += 1) for (window.surface.row(r.x, y, r.w)) |pixel| {
        n += @intFromBool(pixel == color.pixel());
    };
    return n;
}

test "property list" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const p: *flitz.PropertyList = try .create(&window.group, .{});
    const g = &p.group;
    // All of them are there before their rows.
    const a: *flitz.Input = try .create(g, .{}, "");
    const check: *flitz.Button = try .createCheck(g, .{}, "");
    const b: *flitz.Input = try .create(&window.group, .{}, "");
    const first = try p.add("&Name", a);
    const heading = try p.addHeading("&More");
    const second = try p.add("A much longer name", b);
    const third = try p.add("&Check", check);
    try window.group.setLayout(layout.column(&.{ grow(p), fixed(try flitz.Button.create(&window.group, .{}, "OK")) }), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(b.widget.parent == g);
    const wide = (try second.widget.measure()).w;
    const start = a.widget.rect.x;
    try expect(wide < start);
    for ([_]*flitz.Label{ first, second, third }) |l| try expectRect(0, l.widget.rect.y, wide, l.widget.rect.h, &l.widget);
    for ([_]*flitz.Widget{ &a.widget, &b.widget, &check.widget }) |w| try expectEqual(.{ start, g.widget.rect.w - start }, .{ w.rect.x, w.rect.w });
    try expect(a.widget.rect.bottom() < heading.widget.rect.y and heading.widget.rect.bottom() < b.widget.rect.y);
    const open_height = (try g.widget.measure()).h;

    // The tab key follows the rows.
    _ = a.widget.takeFocus();
    for ([_]*flitz.Widget{ &heading.widget, &b.widget, &check.widget }) |w| {
        try press(&s, window, .tab, "");
        try expect(w.isFocused());
    }
    // Closing it takes the focus out, and what is in there does nothing then.
    calls = 0;
    g.widget.setCallback(countCall, null);
    try single(&s, window, 20, heading.widget.rect.centerY(), .{});
    try expectEqual(1, calls);
    try expect(heading.widget.isFocused() and check.widget.rect.isEmpty() and second.widget.rect.isEmpty());
    try expectEqual(b.widget.rect.y, 0);
    try expect((try g.widget.measure()).h < open_height);
    try expectEqual(g.widget.rect.w, (try g.widget.measure()).w);
    try s.headless.post(window, .{ .key = .{ .key = .char('c'), .down = true, .text = "", .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(!check.widget.flags.state);
    try press(&s, window, .tab, "");
    try expect(!b.widget.isFocused() and !check.widget.isFocused());
    _ = heading.widget.takeFocus();
    try press(&s, window, .right, "");
    try expect(heading.widget.flags.state and calls == 2);
    try expectEqual(open_height, (try g.widget.measure()).h);
    try s.headless.post(window, .{ .key = .{ .key = .char('c'), .down = true, .text = "", .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(check.widget.flags.state);

    // The edge, which stops where one side would have no room.
    const y = first.widget.rect.centerY();
    try moveTo(&s, window, wide + 3, y);
    try expectEqual(.we, g.widget.cursor.?);
    try dragTo(&s, window, wide + 3, y, wide + 3 - 30, y);
    try expectEqual(.{ wide - 30, start - 30 }, .{ first.widget.rect.w, b.widget.rect.x });
    try dragTo(&s, window, wide - 30 + 3, y, -500, y);
    try expectEqual(24, first.widget.rect.w);
    try dragTo(&s, window, 24 + 3, y, 5000, y);
    try expectEqual(24, a.widget.rect.w);
    p.names_width = null;
    g.widget.relayout();
    try app.check();
    try expectEqual(start, a.widget.rect.x);

    // A row goes with its widget, and is hidden with it.
    check.widget.hide();
    try app.check();
    try expect(third.widget.rect.isEmpty());
    check.widget.show();
    try app.check();
    try expect(!third.widget.rect.isEmpty());
    b.widget.destroy();
    try app.check();
    try expect(second.widget.rect.isEmpty());
    try expect(start != a.widget.rect.x and a.widget.rect.y == 0);

    // From right to left it is the mirror image.
    const old = .{ first.widget.rect, a.widget.rect };
    app.setRightToLeft(true);
    try app.check();
    try expect(first.widget.rect.eql(old[0].mirroredIn(.sized(g.widget.rect.w, 0))));
    try expect(a.widget.rect.eql(old[1].mirroredIn(.sized(g.widget.rect.w, 0))));
    const edge = first.widget.rect.x - 3;
    try dragTo(&s, window, edge, y, edge + 10, y);
    try expectEqual(old[0].w - 10, first.widget.rect.w);
}

test "chart" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Chart = try .create(&window.group, .{}, "");
    const w = &k.widget;
    w.setCallback(countCall, null);
    try window.group.setLayout(layout.column(&.{grow(k)}), .{ .border = 0 });
    const empty = try w.measure();
    try expect(0 < empty.w and 0 < empty.h);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // With nothing in it there is nothing to choose.
    _ = w.takeFocus();
    try press(&s, window, .right, "");
    try expect(k.current == null);
    _ = w.throwFocus();

    try expectEqual(0, try k.addSeries("", &.{ 10, 20, 40, 0 }));
    try app.check();
    const blue = flitz.Chart.colors[0];
    const all = window.widget().rect;
    const one = pixelsOf(window, .sized(all.w, all.h), blue);
    try expect(0 < one);
    // Twice as high is twice as many pixels, and all of them stand on the same line.
    try k.setValues(0, &.{ 40, 40, 40, 40 });
    try app.check();
    const four = pixelsOf(window, .sized(all.w, all.h), blue);
    try expect(four * 70 < one * 4 * 40 + 4 * 70 * 40 and one * 16 < four * 8);
    // Below zero they go down from there.
    try k.setValues(0, &.{ 40, -40, 40, -40 });
    try app.check();
    const half = @divTrunc(all.h, 2);
    const above = pixelsOf(window, .init(0, 0, all.w, half), blue);
    const below = pixelsOf(window, .init(0, half, all.w, all.h - half), blue);
    try expect(0 < above and 0 < below);

    // The keys and the mouse choose a group.
    calls = 0;
    _ = w.takeFocus();
    try expectEqual(0, k.current.?);
    try press(&s, window, .right, "");
    try expectEqual(1, k.current.?);
    try press(&s, window, .end, "");
    try press(&s, window, .right, "");
    try expectEqual(3, k.current.?);
    try press(&s, window, .enter, "");
    try expectEqual(1, calls);
    try moveTo(&s, window, @divTrunc(all.w * 4, 10), half);
    try expectEqual(1, k.current.?);
    try single(&s, window, all.w - 15, half, .{});
    try expectEqual(.{ 3, 2 }, .{ k.current.?, calls });
    // A group that is gone is not chosen any more.
    try k.setValues(0, &.{ 1, 2, 3 });
    try expect(k.current == null);
    try app.check();

    // A second series adds the names above. Each has a color of its own, and nine have no color twice.
    const before = (try w.measure()).h;
    _ = try k.addSeries("Second", &.{ 3, 4, 5 });
    try expect(before < (try w.measure()).h);
    try expectEqual(3, k.count());
    for (0..8) |_| _ = try k.addSeries("Another", &.{1});
    for (0..9) |i| for (0..i) |j| try expect(k.colorOf(i) != k.colorOf(j));
    try w.setStyle(.color, .rgb(20, 20, 20));
    try expectEqual(flitz.Chart.colors_on_dark[0], k.colorOf(0));
    k.series.items[0].color = .red;
    try expectEqual(flitz.Color.red, k.colorOf(0));
    k.clear();
    try expectEqual(0, k.count());

    // The room comes from the font.
    try k.setNames(&.{ "January", "February", "March" });
    const small = try w.measure();
    try w.setStyle(.text_size, 24);
    const large = try w.measure();
    try expect(3 * small.h < 2 * large.h and 3 * small.w < 2 * large.w);
}

test "chart: whatever numbers there are, and any size" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const k: *flitz.Chart = try .create(&window.group, .sized(300, 200), "");
    try window.show();
    const nan = std.math.nan(f64);
    const inf = std.math.inf(f64);
    const most = std.math.floatMax(f64);
    const many = try testing.allocator.alloc(f64, 5000);
    defer testing.allocator.free(many);
    for (many, 0..) |*v, i| v.* = @floatFromInt(i % 97);
    for ([_][]const f64{ &.{}, &.{0}, &.{ nan, nan }, &.{ inf, -inf, 1 }, &.{ most, -most, 1e-300 }, &.{ 5, nan, 5, nan, nan, 6, 7 }, many }) |values| {
        k.clear();
        for ([_][]const u8{ "One", "", "The third" }) |name| _ = try k.addSeries(name, values);
        for (std.enums.values(flitz.Chart.Kind)) |kind| for ([_]bool{ false, true }) |mirrored| {
            app.setRightToLeft(mirrored);
            k.setKind(kind);
            for ([_][2]i32{ .{ 300, 200 }, .{ 40, 200 }, .{ 300, 25 }, .{ 1, 1 } }) |size| {
                window.widget().resize(.sized(size[0], size[1]));
                k.current = if (0 < k.count()) k.count() - 1 else null;
                k.widget.redraw();
                try app.check();
                try moveTo(&s, window, @divTrunc(size[0], 2), @divTrunc(size[1], 2));
            }
            _ = try k.widget.measure();
        };
    }
    app.setRightToLeft(false);
    window.widget().resize(.sized(300, 200));
    // One number between two gaps can be seen, too, also as the last one.
    for ([_][]const f64{ &.{ nan, 5, nan }, &.{ nan, 5 }, &.{5} }) |values| {
        k.clear();
        k.setKind(.lines);
        _ = try k.addSeries("", values);
        k.current = null;
        try app.check();
        try expect(3 < pixelsOf(window, .sized(300, 200), flitz.Chart.colors[0]));
    }
}

test "sections that are placed by coordinates, and in others" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    window.group.resizable = .all;
    const a: *flitz.SectionGroup = try .create(&window.group, .init(0, 0, 200, 100), "One");
    _ = try flitz.Widget.create(a.inside, .init(0, 0, 50, 20), "");
    try window.show();
    try app.check();
    const h = a.heading.widget.rect.h;
    try expect(a.setOpen(false));
    try app.check();
    try expectRect(0, 0, 200, h, &a.group.widget);
    // It must not grow back with the window.
    window.widget().resize(.init(0, 0, 300, 200));
    try app.check();
    try expectRect(0, 0, 300, h, &a.group.widget);
    try expect(a.setOpen(true));
    try app.check();
    try expectRect(0, 0, 300, 100, &a.group.widget);

    // Closed from the start, inside of another one, and with something to scroll.
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .init(0, 100, 200, 100), "");
    const outer: *flitz.SectionGroup = try .create(scroll.content, .{}, "Outer");
    try scroll.content.setLayout(layout.column(&.{fixed(outer)}), .{ .border = 0 });
    const inner: *flitz.SectionGroup = try .create(outer.inside, .{}, "Inner");
    try outer.inside.setLayout(layout.column(&.{fixed(inner)}), .{ .border = 0 });
    _ = try flitz.Widget.create(inner.inside, .init(0, 0, 50, 300), "");
    _ = inner.setOpen(false);
    try app.check();
    try expectEqual(2 * h, (try scroll.content.widget.measure()).h);
    _ = inner.setOpen(true);
    try app.check();
    try expectEqual(2 * h + 300, scroll.content.widget.rect.h);
    _ = outer.setOpen(false);
    try app.check();
    try expectEqual(h, (try outer.group.widget.measure()).h);
    // The inner one is as it was.
    _ = outer.setOpen(true);
    try app.check();
    try expect(inner.isOpen());
    try expectEqual(2 * h + 300, scroll.content.widget.rect.h);
}

test "status bar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const bar: *flitz.StatusBar = try .create(&window.group, .{});
    try window.group.setLayout(layout.column(&.{fixed(bar)}), .{ .border = 0 });
    try window.show();
    try app.check();
    const size = window.widget().rect;
    const h: u32 = @intCast(size.h);
    const w: u32 = @intCast(size.w);
    try expectEqual(null, firstInk(window, 2, w - 2, 3, h - 3));
    try bar.set(.right, "{d}%", .{50});
    try app.check();
    try expectText("50%", bar.text(.right));
    try expect(w / 2 < firstInk(window, 2, w - 2, 3, h - 3).?);
    // It keeps its size with a text that is too long, and shows the right one.
    try bar.set(.left, "a text that is a lot longer than there is room for it", .{});
    try app.check();
    try expect(size.eql(window.widget().rect));
    try expect(firstInk(window, 2, w - 2, 3, h - 3).? < 12);
    try bar.set(.left, "", .{});
    try bar.set(.right, "", .{});
    try bar.set(.center, "x", .{});
    try app.check();
    try expect(@abs(@as(i32, @intCast(firstInk(window, 2, w - 2, 3, h - 3).?)) - @divTrunc(size.w, 2)) < 6);
}

fn textWindow(s: *Setup, w: i32, h: i32) !struct { *flitz.Window, *flitz.TextDisplay } {
    const window: *flitz.Window = try .create(w, h, "test");
    errdefer window.destroy();
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, w, h), "");
    d.group.widget.setCallback(countCall, null);
    d.group.widget.when = .{ .changed = true };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, d };
}

test "editing in a text editor" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 200);
    defer window.destroy();
    try expect(d.group.widget.isFocused());
    try typeText(&s, window, "one two");
    try press(&s, window, .enter, "");
    try press(&s, window, .tab, "");
    try typeText(&s, window, "three");
    try expectText("one two\n\tthree", d.text());
    try expectEqual(14, calls);
    try hold(&s, window, .left, ctrl);
    try expectEqual(9, d.cursor);
    try hold(&s, window, .left, .{ .ctrl = true, .shift = true });
    try expectText("two\n\t", d.selected());
    try hold(&s, window, .char('x'), ctrl);
    try expectText("one three", d.text());
    try hold(&s, window, .char('v'), ctrl);
    try hold(&s, window, .char('v'), ctrl);
    try expectText("one two\n\ttwo\n\tthree", d.text());
    for (0..2) |_| try hold(&s, window, .char('z'), ctrl);
    try expectText("one three", d.text());
    try hold(&s, window, .char('y'), ctrl);
    try expectText("one two\n\tthree", d.text());
    while (0 < d.buffer.done) try hold(&s, window, .char('z'), ctrl);
    try expectText("", d.text());
    try hold(&s, window, .char('z'), ctrl);

    try d.setText("a\u{e9}c\nxy");
    try hold(&s, window, .home, ctrl);
    try press(&s, window, .right, "");
    try press(&s, window, .delete, "");
    try expectText("ac\nxy", d.text());
    // Replacing what is there, but not the end of the line.
    try press(&s, window, .insert, "");
    try typeText(&s, window, "123");
    try expectText("a123\nxy", d.text());
    try press(&s, window, .insert, "");
    try press(&s, window, .down, "");
    try expectEqual(d.buffer.len(), d.cursor);
    // Going back up it stays in the same column.
    try press(&s, window, .up, "");
    try expectEqual(4, d.cursor);
    try hold(&s, window, .char('a'), ctrl);
    try expectText(d.text(), d.selected());
    try press(&s, window, .backspace, "");
    try expectText("", d.text());
    // Only to be read.
    const count = calls;
    d.editable = false;
    try d.setText("fixed");
    try typeText(&s, window, "x");
    try press(&s, window, .enter, "");
    try press(&s, window, .delete, "");
    try hold(&s, window, .char('v'), ctrl);
    try expectText("fixed", d.text());
    try expectEqual(count, calls);
    // The callback may destroy it.
    d.editable = true;
    d.cursor_callback = null;
    d.group.widget.callback = .{ .function = destroyIt };
    try typeText(&s, window, "x");
    try expectEqual(0, window.group.children.items.len);
}

test "the mouse in a text" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    try d.setText("some words here\nand (more) here\nlast\n" ++ "a\nb\nc\nd\ne\nf\ng\nh\ni\nj\nk\nl\nm\nn\no\n");
    try app.check();
    const letter = d.looks[0].ascii['a'];
    const x0 = d.area.view.x + 3;
    const y0 = d.area.view.y + 5;
    const at = struct {
        fn f(x: i32, w: f32, column: f32) i32 {
            return x + @as(i32, @intFromFloat(w * column));
        }
    }.f;
    try single(&s, window, at(x0, letter, 5.2), y0, .{});
    try expectEqual(5, d.cursor);
    // The second and third click select words and lines.
    for ([_][]const u8{ "words", "some words here\n" }) |wanted| {
        for ([_]bool{ true, false }) |down| try mouse(&s, window, at(x0, letter, 5.2), y0, down);
        try expectText(wanted, d.selected());
    }
    try single(&s, window, at(x0, letter, 2.1), y0, .{});
    try single(&s, window, at(x0, letter, 3.1), y0 + d.line_height, shift);
    try expectText("me words here\nand", d.selected());
    try expectText("me words here\nand", s.headless.clipboards.get(.primary).items);
    // The middle button puts it somewhere else.
    try moveTo(&s, window, x0, y0 + 2 * d.line_height);
    for ([_]bool{ true, false }) |down| try s.headless.post(window, .{ .button = .{ .at = .{ .x = x0, .y = y0 + 2 * d.line_height }, .button = .middle, .down = down, .time_ms = 9000 } });
    try app.check();
    try expectText("me words here", d.buffer.lineText(2));
    try expectText("andlast", d.buffer.lineText(3));
    // Below the edge it goes on scrolling.
    try expectEqual(0, d.area.y);
    try hold(&s, window, .home, ctrl);
    try single(&s, window, x0, y0, .{});
    try mouse(&s, window, x0, y0, true);
    try moveTo(&s, window, x0, 130);
    const first = d.area.y;
    for (0..5) |_| try app.wait(0.06);
    try expect(first < d.area.y);
    try expect(d.mark < d.cursor);
    try mouse(&s, window, x0, 130, false);
    const stopped = d.area.y;
    try app.wait(0.06);
    try expectEqual(stopped, d.area.y);
    // The wheel, and a key brings the cursor back.
    try wheel(&s, window, 50, 50, -100);
    try expectEqual(0, d.area.y);
    try hold(&s, window, .end, ctrl);
    try expect(0 < d.area.y);
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
}

/// Everything after a "<" is in a comment, until a ">" on any line.
fn comments(_: ?*anyopaque, state: u32, line: []const u8, styles: []u8) u32 {
    var inside = state;
    for (line, styles) |c, *style| {
        styled += 1;
        if (c == '<') inside = 1;
        style.* = @intCast(inside);
        if (c == '>') inside = 0;
    }
    return inside;
}
var styled: usize = 0;

test "two displays of a text that changes at random" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var buffer: flitz.TextBuffer = .init(testing.allocator);
    defer buffer.deinit();
    const window: *flitz.Window = try .create(400, 150, "test");
    defer window.destroy();
    const styles = [_]flitz.TextDisplay.TextStyle{.{ .color = .red, .font = .courier_bold }};
    const wide = [_]flitz.TextDisplay.TextStyle{.{ .size = 17, .font = .helvetica_bold, .underline = true }};
    var all: [3]*flitz.TextDisplay = undefined;
    for (&all, 0..) |*d, i| {
        d.* = try .createEditor(&window.group, .init(@intCast(130 * i), 0, 130, 150), "");
        try d.*.setBuffer(&buffer);
    }
    all[1].setWrap(true, 0);
    all[1].setHighlighter(.{ .function = comments }, &styles);
    all[2].setWrap(true, 9);
    all[2].setHighlighter(.{ .function = comments }, &wide);
    try window.show();
    var prng: std.Random.DefaultPrng = .init(3);
    const random = prng.random();
    for (0..700) |round| {
        const d = all[random.uintLessThan(usize, 3)];
        const start = random.uintAtMost(usize, buffer.len());
        const end = @min(buffer.len(), start + random.uintLessThan(usize, if (2000 < buffer.len()) 300 else 20));
        var new: [30]u8 = undefined;
        const n = random.uintLessThan(usize, new.len);
        for (new[0..n]) |*c| c.* = "abcdef  \n\t<>\x01"[random.uintLessThan(usize, 13)];
        // Also pieces of characters.
        if (8 < n and round % 4 == 0) new[1..8].* = "\u{e9}\u{20ac}\xff\xe2".*;
        switch (random.uintLessThan(u8, 10)) {
            0 => _ = try buffer.undo(),
            1 => _ = try buffer.redo(),
            2 => try d.append(new[0..n]),
            3, 4 => try buffer.replace(start, end, new[0..n]),
            else => try d.replace(start, end, new[0..n]),
        }
        // Several changes at once, too.
        if (round % 3 == 0) continue;
        if (round % 40 == 1) window.widget().resize(.init(0, 0, random.intRangeLessThan(i32, 300, 500), 150));
        try app.check();
        for (all) |v| {
            try expect(v.cursor <= buffer.len() and v.mark <= buffer.len());
            try v.expectConsistent(random);
        }
    }
}

test "a text of many lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 400, 200);
    defer window.destroy();
    const styles = [_]flitz.TextDisplay.TextStyle{.{ .color = .red }};
    d.setHighlighter(.{ .function = comments }, &styles);
    var long: std.ArrayList(u8) = .empty;
    defer long.deinit(testing.allocator);
    const lines = 100_000;
    for (0..lines) |i| try long.print(testing.allocator, "This is line {d}.\n", .{i});
    styled = 0;
    try d.setText(long.items);
    try app.check();
    // Only a few of the lines were looked at.
    try expect(styled < 10_000);
    try expectEqual(lines + 1, d.rowCount());
    try hold(&s, window, .end, ctrl);
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    try expect(long.items.len / 2 < styled);
    // Now it is known for all of them, and stays so.
    styled = 0;
    try typeText(&s, window, "x");
    try d.buffer.insert(0, "first\n");
    try app.check();
    try expect(styled < 10_000);
    // The part that is seen stays the same.
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    // A comment that changes all of them.
    try d.buffer.insert(0, "<");
    try app.check();
    try expect(long.items.len / 2 < styled);
    // Without wrapping every line it is still known how many rows there are.
    d.setHighlighter(null, &.{});
    d.setWrap(true, 12);
    try app.check();
    try expectEqual(2 * lines + 2, d.rowCount());
    try d.insert("y");
    try app.check();
    try expectEqual(2 * lines + 2, d.rowCount());
}

test "a change above does not move what is seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    for (0..50) |i| try d.buffer.insert(d.buffer.len(), if (i % 2 == 0) "even\n" else "a line that is a bit longer than the others, and wraps\n");
    for ([_]bool{ false, true }) |wraps| {
        d.setWrap(wraps, 0);
        try app.check();
        d.area.scrollTo(0, 20 * d.line_height + 5);
        try app.check();
        const at = d.lineOfRow(20);
        const start = d.buffer.lineStart(at.line);
        try d.buffer.insert(0, "one\ntwo\n");
        try app.check();
        const now = d.lineOfRow(@intCast(@divTrunc(d.area.y, d.line_height)));
        try expectEqual(start + 8, d.buffer.lineStart(now.line));
        try expectEqual(@as(i32, 5), @mod(d.area.y, d.line_height));
        // Another width.
        window.widget().resize(.init(0, 0, 300, 100));
        d.group.widget.resize(.init(0, 0, 200, 100));
        try app.check();
        try expectEqual(now.line, d.lineOfRow(@intCast(@divTrunc(d.area.y, d.line_height))).line);
        d.group.widget.resize(.init(0, 0, 300, 100));
    }
}

test "a log stays at its end" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const d: *flitz.TextDisplay = try .create(&window.group, .{}, "");
    d.rows = 5;
    d.columns = 20;
    d.showLineNumbers(true);
    try window.group.setLayout(layout.column(&.{grow(d)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const size = window.widget().rect;
    try expectEqual((try d.group.widget.measure()).h, size.h);
    for (0..1200) |_| try d.append("message\n");
    try app.check();
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    // It does not grow with the text.
    try expect(size.eql(window.widget().rect));
    try expectEqual(size.w, (try window.widget().measure()).w);
    try d.append("message\n");
    try app.check();
    try expectEqual(d.area.content.h - d.area.view.h, d.area.y);
    // Not if the user looks at something else. The keys scroll.
    try expect(d.group.widget.takeFocus());
    try press(&s, window, .home, "");
    try expectEqual(0, d.area.y);
    try press(&s, window, .down, "");
    try expectEqual(d.line_height, d.area.y);
    try d.append("message\n");
    try app.check();
    try expectEqual(d.line_height, d.area.y);
    // Finding, which selects.
    try expect(d.findNext("SAGE", .{}));
    try expectEqual(3, d.mark);
    try expect(d.findNext("SAGE", .{ .backwards = true }) == false);
    try d.append("a line that is wider than the display is\n");
    try expect(d.findNext("display", .{}));
    try app.check();
    try expect(0 < d.area.x);
    try expect(d.area.horizontal_bar.slider.widget.visible());
}

test "the keys and the mouse in wrapped lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    try d.setText("aaaa bbbb cccc\nd");
    d.setWrap(true, 6);
    try app.check();
    try expectEqual(4, d.rowCount());
    // Right of the first row, which is not the start of the second one.
    try single(&s, window, 200, d.area.view.y + 5, .{});
    try expectEqual(4, d.cursor);
    try expectEqual(0, (try d.placeOf(d.cursor)).row);
    try press(&s, window, .down, "");
    try expectEqual(9, d.cursor);
    try press(&s, window, .down, "");
    try expectEqual(14, d.cursor);
    try press(&s, window, .down, "");
    try expectEqual(16, d.cursor);
    try press(&s, window, .up, "");
    try expectEqual(14, d.cursor);
    try press(&s, window, .home, "");
    try expectEqual(0, d.cursor);
    // A word that is too long is broken anywhere.
    try d.setText("abcdefghijklmnop");
    try app.check();
    try expectEqual(3, d.rowCount());
}

test "a text before it is laid out" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    // Nothing was measured for this one.
    const other: *flitz.TextDisplay = try .create(&window.group, .{}, "");
    try other.setText("one two three\nfour");
    other.setWrap(true, 5);
    try expectEqual(3, (try other.placeOf(16)).row);
    try expectEqual(16, try other.placeIn(3, (try other.placeOf(16)).x));
    other.group.widget.destroy();

    try d.setText("one two three\n\nx\ny\nz");
    d.setWrap(true, 5);
    try app.check();
    const styles = [_]flitz.TextDisplay.TextStyle{.{ .color = .red }};
    d.setHighlighter(.{ .function = comments }, &styles);
    try press(&s, window, .down, "");
    try expectEqual(4, d.cursor);
    d.setHighlighter(null, &.{});
    d.setWrap(true, 0);
    try single(&s, window, 200, d.area.view.y + 5, .{});
    try expectEqual(13, d.cursor);
    // Several events before the next layout.
    try hold(&s, window, .end, ctrl);
    try d.replace(1, d.buffer.len(), "");
    for (0..2) |_| try s.headless.post(window, .{ .key = .{ .key = .up, .text = "", .down = true } });
    try app.check();
    try expectEqual(0, d.cursor);
    // A piece of a character at the end of a line.
    try d.setText("ab\xe2\x82\nc\xff");
    try app.check();
    try hold(&s, window, .end, ctrl);
    try expectEqual(d.buffer.len(), d.cursor);
    // One step for each broken byte.
    for (0..5) |_| try press(&s, window, .left, "");
    try expectEqual(2, d.cursor);
}

fn swallowUp(_: *flitz.TextDisplay, data: ?*anyopaque) bool {
    const count: *u32 = @ptrCast(@alignCast(data));
    count.* += 1;
    return app.current.key == .up;
}

test "hooks of a text editor" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try textWindow(&s, 300, 100);
    defer window.destroy();
    try d.setText("a\nb");
    try app.check();
    var count: u32 = 0;
    d.key_hook = swallowUp;
    d.key_hook_data = &count;
    try hold(&s, window, .end, ctrl);
    try press(&s, window, .up, "");
    try expectEqual(3, d.cursor);
    try expectEqual(2, count);
    d.key_hook = null;
    // Told when it moves, but not if it stays.
    calls = 0;
    d.cursor_callback = .{ .function = countCall };
    try press(&s, window, .up, "");
    try expectEqual(1, calls);
    try hold(&s, window, .home, ctrl);
    try hold(&s, window, .home, ctrl);
    try expect(calls <= 2);
    d.cursor_callback = null;
    // What is marked moves with the text.
    d.highlight(2, 3);
    try d.buffer.insert(0, "xx");
    try expectEqual([2]usize{ 4, 5 }, d.highlighted);
    // Its callback may destroy it when something is pasted.
    d.select(0, 2);
    try hold(&s, window, .char('c'), ctrl);
    d.group.widget.callback = .{ .function = destroyIt };
    try hold(&s, window, .char('v'), ctrl);
    try expectEqual(0, window.group.children.items.len);
}

fn dialWindow(s: *Setup, look: flitz.Dial.Look) !struct { *flitz.Window, *flitz.Dial } {
    const window: *flitz.Window = try .create(200, 120, "test");
    errdefer window.destroy();
    const d: *flitz.Dial = try .create(look, &window.group, .init(0, 0, 101, 101), "");
    d.setRange(0, 100, 0);
    d.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, d };
}

test "dial" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const d = try dialWindow(&s, .knob);
    defer window.destroy();
    const near = std.testing.expectApproxEqAbs;
    // Lower left, left, top, right and lower right, also from the other end.
    const places = [_]struct { i32, i32, f64 }{
        .{ 20, 80, 0 }, .{ 10, 50, 100.0 / 6.0 }, .{ 50, 10, 50 }, .{ 90, 50, 500.0 / 6.0 }, .{ 80, 80, 100 }, .{ 20, 80, 0 }, .{ 80, 80, 100 },
        // Between the ends.
        .{ 45, 90, 0 }, .{ 55, 90, 100 },
    };
    for (places) |p| {
        try single(&s, window, p[0], p[1], .{});
        try near(p[2], d.value(), 0.01);
    }
    // The first one was there already.
    try expectEqual(places.len - 1, calls);
    // Dragging on past an end stays there.
    try single(&s, window, 20, 80, .{});
    try mouse(&s, window, 20, 80, true);
    for ([_][2]i32{ .{ 45, 90 }, .{ 55, 90 }, .{ 78, 80 } }) |to| {
        try moveTo(&s, window, to[0], to[1]);
        try expectEqual(0, d.value());
    }
    try moveTo(&s, window, 10, 50);
    try near(100.0 / 6.0, d.value(), 0.01);
    // The center says nothing.
    try moveTo(&s, window, 50, 50);
    try near(100.0 / 6.0, d.value(), 0.01);
    try mouse(&s, window, 50, 50, false);
    // The other way around.
    d.first_angle = 315;
    d.last_angle = 45;
    try single(&s, window, 80, 80, .{});
    try near(0, d.value(), 0.01);
    try single(&s, window, 10, 50, .{});
    try near(500.0 / 6.0, d.value(), 0.01);
    d.first_angle = 45;
    d.last_angle = 315;
    // Keys and the wheel.
    d.setRange(0, 100, 1);
    d.setValue(50);
    try expect(d.widget.takeFocus());
    try press(&s, window, .up, "");
    try expectEqual(51, d.value());
    try press(&s, window, .home, "");
    try expectEqual(0, d.value());
    try wheel(&s, window, 50, 20, -1);
    try expectEqual(1, d.value());
    // A range that is empty, or has no end.
    d.setRange(5, 5, 0);
    d.setValue(5);
    try single(&s, window, 90, 50, .{});
    try expectEqual(5, d.value());
    d.setRange(0, std.math.inf(f64), 1);
    try press(&s, window, .end, "");
    try expectEqual(5, d.value());
    try app.check();
}

test "a dial points to its value" {
    for ([_]flitz.Dial.Look{ .knob, .line, .fill }) |look| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window, const d = try dialWindow(&s, look);
        defer window.destroy();
        try d.widget.setStyle(.selection_color, .black);
        // Ink at the left, the top and the right, without the edge.
        const parts = [_]flitz.Rectangle{ .init(12, 42, 25, 17), .init(42, 12, 17, 25), .init(64, 42, 25, 17) };
        for ([_]f64{ 100.0 / 6.0, 50, 500.0 / 6.0 }, 0..) |v, i| {
            d.setValue(v);
            try app.check();
            for (parts, 0..) |part, k| {
                const ink = try countDark(window, part);
                // The pie has all up to the value, and half of the last part.
                const wanted = if (look == .fill) k <= i else k == i;
                try expectEqual(wanted, 15 < ink);
            }
        }
    }
}

test "dials and clocks stay round" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const d: *flitz.Dial = try .create(.knob, &window.group, .init(0, 0, 200, 50), "");
    const k: *flitz.Clock = try .create(&window.group, .init(0, 100, 50, 100), "");
    k.setTime(.{});
    try window.show();
    try app.check();
    // The edges are at the sides of a square in the middle.
    const edge = firstInk(window, 0, 200, 24, 26).?;
    try expect(75 <= edge and edge <= 77);
    try expect(try countDark(window, .init(0, 100, 50, 25)) == 0);
    try expect(0 < try countDark(window, .init(0, 125, 50, 50)));
    // The mouse goes by the same center.
    try single(&s, window, 100, 3, .{});
    try std.testing.expectApproxEqAbs(0.5, d.value(), 0.01);
}

test "thumb wheel" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const inf = std.math.inf(f64);
    const across: *flitz.ThumbWheel = try .create(.horizontal, &window.group, .init(0, 0, 100, 20), "");
    const upright: *flitz.ThumbWheel = try .create(.vertical, &window.group, .init(0, 50, 20, 100), "");
    across.setRange(-inf, inf, 0.5);
    upright.setRange(-inf, inf, 1);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // It has no place for a value, so a click changes nothing.
    try single(&s, window, 70, 10, .{});
    try expectEqual(0, across.value());
    try dragTo(&s, window, 50, 10, 60, 10);
    try expectEqual(5, across.value());
    // From there on, and past the edge.
    try dragTo(&s, window, 50, 10, 190, 10);
    try expectEqual(75, across.value());
    try dragTo(&s, window, 10, 100, 10, 90);
    try expectEqual(10, upright.value());
    try expect(upright.widget.takeFocus());
    try press(&s, window, .up, "");
    try expectEqual(11, upright.value());
    try press(&s, window, .home, "");
    try expectEqual(11, upright.value());
    // A long one does not show the back of the wheel.
    window.widget().resize(.init(0, 0, 1600, 200));
    across.widget.resize(.init(0, 0, 1500, 20));
    for (0..24) |i| {
        across.setValue(@as(f64, @floatFromInt(i)) * 7);
        try app.check();
        var ridges: u32 = 0;
        for (4..1496) |x| ridges += @intFromBool(window.surface.at(@intCast(x), 10) == flitz.Color.gray33.pixel() and window.surface.at(@intCast(x - 1), 10) != flitz.Color.gray33.pixel());
        try expect(12 <= ridges and ridges <= 18);
    }
    // Any value can be drawn.
    for ([_]f64{ -1e300, 1e300, -3, inf, std.math.nan(f64) }) |v| {
        across.setValue(v);
        try app.check();
    }
}

test "a slider with a field" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.ValueSlider = try .create(.horizontal, &window.group, .init(50, 0, 250, 24), "&Size:");
    try v.setRange(0, 100, 1);
    v.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    const r = v.slider.widget.rect;
    try expect(120 <= r.w);
    // Only the field gets the focus.
    try expect(v.input.widget.isFocused());
    try single(&s, window, 50 + r.right() - 2, 12, .{});
    try expectEqual(100, v.value());
    try expectText("100", v.input.text());
    try expectEqual(1, calls);
    try press(&s, window, .down, "");
    try expectText("99", v.input.text());
    try expectEqual(2, calls);
    try hold(&s, window, .char('a'), ctrl);
    try hold(&s, window, .home, .{ .shift = true });
    v.input.select(0, v.input.text().len);
    try typeText(&s, window, "7");
    try expectEqual(7, v.value());
    try expectEqual(3, calls);
    try typeText(&s, window, "5");
    try expectEqual(75, v.value());
    try expectEqual(4, calls);
    // Only at the end.
    v.group.widget.when = .{ .release = true };
    try mouse(&s, window, 50 + r.x + 60, 12, true);
    try moveTo(&s, window, 50 + r.x + 40, 12);
    try moveTo(&s, window, 50 + r.x + 30, 12);
    try expectEqual(4, calls);
    try mouse(&s, window, 50 + r.x + 30, 12, false);
    try expectEqual(5, calls);
    try press(&s, window, .up, "");
    try expectEqual(6, calls);
    // The one at the end may destroy it.
    v.group.widget.setCallback(destroyIt, null);
    try single(&s, window, 50 + r.right() - 2, 12, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "a repeating button" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .createRepeat(&window.group, .init(0, 0, 50, 20), "&More");
    b.repeats = .{ .first = 0.03, .next = 0.01 };
    b.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try mouse(&s, window, 10, 10, true);
    try expectEqual(1, calls);
    for (0..10) |_| try app.wait(0.02);
    try expect(3 < calls);
    // Not while the mouse is somewhere else.
    try moveTo(&s, window, 100, 50);
    var before = calls;
    for (0..3) |_| try app.wait(0.02);
    try expectEqual(before, calls);
    try moveTo(&s, window, 10, 10);
    try expect(before < calls);
    try mouse(&s, window, 10, 10, false);
    before = calls;
    for (0..3) |_| try app.wait(0.02);
    try expectEqual(before, calls);
    try hold(&s, window, .char('m'), .{ .alt = true });
    try expectEqual(before + 1, calls);
    // Hiding it stops it.
    try mouse(&s, window, 10, 10, true);
    b.widget.hide();
    before = calls;
    for (0..3) |_| try app.wait(0.02);
    try expectEqual(before, calls);
    try mouse(&s, window, 10, 10, false);
    b.widget.show();
    // The callback may destroy it when it repeats.
    try mouse(&s, window, 10, 10, true);
    b.widget.setCallback(destroyIt, null);
    for (0..5) |_| try app.wait(0.02);
    try expectEqual(0, window.group.children.items.len);
    try mouse(&s, window, 10, 10, false);
}

test "a button that goes through its items" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const m: *flitz.Menu = try .create(.cycle, &window.group, .init(50, 0, 80, 24), "C&ycle:");
    var all: [4]*flitz.Widget = undefined;
    for (&all, [_][]const u8{ "One", "Two", "Three", "Four" }) |*item, name| item.* = try m.add(name, null, null);
    all[1].deactivate();
    all[2].hide();
    m.widget().setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try expectEqual(0, m.value());
    try single(&s, window, 60, 10, .{});
    try expectEqual(3, m.value());
    try expectEqual(1, calls);
    try single(&s, window, 60, 10, .{});
    try expectEqual(0, m.value());
    try single(&s, window, 60, 10, shift);
    try expectEqual(3, m.value());
    for ([_]bool{ true, false }) |down| try s.headless.post(window, .{ .button = .{ .at = .{ .x = 60, .y = 10 }, .button = .right, .down = down, .time_ms = 9000 } });
    try app.check();
    try expectEqual(0, m.value());
    try single(&s, window, 60, 10, shift);
    // Not if it is let go somewhere else.
    try dragTo(&s, window, 60, 10, 150, 50);
    try expectEqual(3, m.value());
    all[1].activate();
    try expect(m.widget().takeFocus());
    try press(&s, window, .up, "");
    try expectEqual(1, m.value());
    try hold(&s, window, .char('y'), .{ .alt = true });
    try expectEqual(3, m.value());
    try expectEqual(7, calls);
    // With nothing else to choose.
    for (all[0..3]) |item| item.hide();
    try single(&s, window, 60, 10, .{});
    try expectEqual(7, calls);
    all[0].show();
    m.widget().setCallback(destroyIt, null);
    try single(&s, window, 60, 10, .{});
    try expectEqual(0, window.group.children.items.len);
}

test "buttons with a light, and flat ones" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const light: *flitz.Button = try .createLight(&window.group, .init(0, 0, 80, 24), "Light");
    const flat: *flitz.Button = try .createHighlight(&window.group, .init(0, 50, 80, 24), "Flat");
    try window.show();
    try app.check();
    const yellow = flitz.Color.yellow.pixel();
    try expect(window.surface.at(11, 12) != yellow);
    try single(&s, window, 40, 12, .{});
    try expect(light.value());
    try expectEqual(yellow, window.surface.at(11, 12));
    try single(&s, window, 40, 12, .{});
    try expect(!light.value());
    // As radio buttons.
    var pair: [2]*flitz.Button = undefined;
    for (&pair, 0..) |*b, i| {
        b.* = try .createLight(&window.group, .init(100, @intCast(25 * i), 80, 24), "One");
        b.*.widget.type = .radio;
    }
    try single(&s, window, 140, 12, .{});
    try expect(pair[0].value());
    try single(&s, window, 140, 37, .{});
    try expect(pair[1].value() and !pair[0].value());
    for (pair) |b| b.widget.destroy();
    // The edge only appears below the mouse.
    try moveTo(&s, window, 190, 90);
    const behind = window.surface.at(100, 60);
    try expectEqual(behind, window.surface.at(0, 60));
    try moveTo(&s, window, 40, 60);
    try expect(flat.widget.flags.highlight);
    try expect(window.surface.at(0, 60) != behind);
}

test "clock" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 120, "test");
    defer window.destroy();
    const k: *flitz.Clock = try .create(&window.group, .init(0, 0, 113, 113), "");
    try k.widget.setStyle(.selection_color, .black);
    k.setTime(.{ .hour = 15 });
    try window.show();
    try app.check();
    // Around the middle, up to the end of the short hand, and past that.
    const right: flitz.Rectangle = .init(62, 53, 16, 7);
    const left: flitz.Rectangle = .init(35, 53, 14, 7);
    const above: flitz.Rectangle = .init(54, 22, 6, 12);
    const below: flitz.Rectangle = .init(54, 80, 6, 12);
    const far_right: flitz.Rectangle = .init(86, 53, 7, 7);
    const ink = struct {
        fn f(window_: *flitz.Window, r: flitz.Rectangle) !bool {
            return 5 < try countDark(window_, r);
        }
    }.f;
    try expect(try ink(window, right) and try ink(window, above));
    try expect(!try ink(window, left) and !try ink(window, below) and !try ink(window, far_right));
    k.setTime(.{ .hour = 21, .minute = 30, .second = 30 });
    try app.check();
    try expect(try ink(window, left) and try ink(window, below));
    try expect(!try ink(window, right) and !try ink(window, above));
    // The time of the system goes on, but not if the window is hidden.
    k.run();
    try app.check();
    const first = k.time;
    const done = struct {
        fn f(data: ?*anyopaque) void {
            const flag: *bool = @ptrCast(@alignCast(data.?));
            flag.* = true;
        }
    }.f;
    var late = false;
    try app.addTimeout(1.3, .{ .function = done, .data = &late });
    while (!late) try app.wait(null);
    try expect(!std.meta.eql(first, k.time));
    try expect(k.time.hour < 24 and k.time.minute < 60 and k.time.second < 61);
}

test "one page at a time" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const z: *flitz.WizardGroup = try .create(&window.group, .{});
    try window.group.setLayout(layout.column(&.{grow(z)}), .{ .border = 0 });
    try expectEqual(null, z.value());
    z.next();
    var buttons: [3]*flitz.Button = undefined;
    var pages: [3]*flitz.Group = undefined;
    for (&pages, &buttons, [_][]const u8{ "A", "B is wider\nand higher", "C" }) |*page, *b, name| {
        page.* = try .create(&z.group, .{}, "");
        b.* = try .createReturn(page.*, .{}, name);
        b.*.widget.setCallback(countCall, null);
        try page.*.setLayout(layout.column(&.{fixed(b.*)}), .{});
    }
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try expectEqual(0, z.value());
    const size = window.widget().rect;
    const largest = try pages[1].widget.measure();
    try expect(largest.w <= size.w and largest.h <= size.h);
    try expect(buttons[0].widget.takeFocus());
    z.previous();
    try expectEqual(0, z.value());
    z.next();
    try app.check();
    try expectEqual(1, z.value());
    // The focus went along.
    try expect(buttons[1].widget.isFocused());
    try expect(size.eql(window.widget().rect));
    // Only the button that can be seen gets the enter key.
    app.setFocus(null);
    buttons[1].widget.setCallback(destroyNothing, null);
    try press(&s, window, .enter, "");
    try expectEqual(0, calls);
    z.next();
    z.next();
    try expectEqual(2, z.value());
    try app.check();
    try press(&s, window, .enter, "");
    try expectEqual(1, calls);
}
fn destroyNothing(_: *flitz.Widget, _: ?*anyopaque) void {}

test "an upright slider with a field, and the enter key" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const v: *flitz.ValueSlider = try .create(.vertical, &window.group, .init(0, 0, 60, 180), "");
    try v.setRange(0, 10, 1);
    v.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const r = v.slider.widget.rect;
    try expect(r.bottom() <= v.input.widget.rect.y);
    try dragTo(&s, window, 30, r.bottom() - 6, 30, r.y + 2);
    try expectEqual(10, v.value());
    try expectText("10", v.input.text());
    v.group.widget.when = .{ .enter_key = true };
    calls = 0;
    v.input.select(0, v.input.text().len);
    try typeText(&s, window, "4");
    try expectEqual(0, calls);
    try press(&s, window, .enter, "");
    try expectEqual(1, calls);
    try expectEqual(4, v.value());
}

fn inputWindow(s: *Setup) !struct { *flitz.Window, *flitz.Input } {
    const window: *flitz.Window = try .create(300, 100, "test");
    errdefer window.destroy();
    const i: *flitz.Input = try .createNumeric(&window.group, .init(0, 0, 200, 24), "");
    i.widget.setCallback(countCall, null);
    i.widget.when = .{ .changed = true };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, i };
}

test "keys, the wheel and the mouse change digits" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const i = try inputWindow(&s);
    defer window.destroy();
    try i.setText("a 19.5 b");
    i.select(3, 3);
    try press(&s, window, .up, "");
    try expectText("a 20.5 b", i.text());
    try expectText("0", i.selected());
    try expectEqual(1, calls);
    // One undo takes it back, another one brings it again.
    try i.undo();
    try expectText("a 19.5 b", i.text());
    try i.undo();
    try expectText("a 20.5 b", i.text());
    i.select(3, 4);
    calls = 1;
    // The selected digit is the one that goes on.
    for (0..2) |_| try press(&s, window, .down, "");
    try expectText("a 18.5 b", i.text());
    try expectEqual(3, calls);
    // Changes to the same digits are one step, as with typing.
    try i.undo();
    try expectText("a 20.5 b", i.text());
    try i.setText("0.5");
    i.select(0, 0);
    calls = 0;
    try wheel(&s, window, 20, 10, -0.5);
    try expectEqual(0, calls);
    try wheel(&s, window, 20, 10, -0.5);
    try expectText("1.5", i.text());
    try expectEqual(1, calls);
    // The value is always the same as with the keys.
    try press(&s, window, .down, "");
    try press(&s, window, .down, "");
    try expectText("-1.5", i.text());

    // Dragging with alt: five pixels a step, one call for each event.
    try i.setText("10");
    calls = 0;
    const alt: flitz.event.Modifiers = .{ .alt = true };
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 10, .modifiers = alt }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expectText("", i.selected());
    i.select(1, 1);
    try s.headless.post(window, .{ .pointer_move = .{ .x = 5 + 17, .y = 10, .modifiers = alt } });
    try app.check();
    try expectText("13", i.text());
    try expectEqual(1, calls);
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 10, .modifiers = alt }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();

    i.accepts = .integer;
    try i.setText("7");
    i.select(1, 1);
    try press(&s, window, .up, "");
    try expectText("8", i.text());
    // Nothing to change, and nothing that may be changed.
    calls = 0;
    i.accepts = .anything;
    try i.setText("abc");
    try press(&s, window, .up, "");
    i.read_only = true;
    try i.setText("5");
    try press(&s, window, .up, "");
    try expectText("5", i.text());
    try expectEqual(0, calls);
    i.read_only = false;
    i.widget.when = .{ .enter_key = true };
    i.select(0, 0);
    try press(&s, window, .up, "");
    try expectEqual(1, calls);
    i.widget.setCallback(destroyIt, null);
    try press(&s, window, .up, "");
    try expectEqual(2, calls);
}

test "a field for a file" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(testing.io, "deep", .default_dir);
    const root = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const window: *flitz.Window = try .create(900, 100, "test");
    defer window.destroy();
    const f: *flitz.FileInput = try .create(&window.group, .init(0, 0, 900, 50), "");
    f.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try expect(f.input.widget.isFocused());
    try expectEqual(0, f.bar.parts.len);
    const name = try std.fs.path.join(testing.allocator, &.{ root, "deep", "x.txt" });
    defer testing.allocator.free(name);
    try f.setText(name);
    try app.check();
    try expectEqual(0, calls);
    const parts = f.bar.parts;
    try expectText("deep", parts[parts.len - 1].name);
    const parent = parts[parts.len - 2];
    try single(&s, window, parent.x + 5, 5, .{});
    const short = try std.fs.path.join(testing.allocator, &.{ root, "x.txt" });
    defer testing.allocator.free(short);
    try expectText(short, f.text());
    try expectEqual(1, calls);
    // The one that is there already.
    try app.check();
    try single(&s, window, f.bar.parts[f.bar.parts.len - 1].x + 5, 5, .{});
    try expectEqual(1, calls);
    // A directory is not kept.
    const deep = try std.fs.path.join(testing.allocator, &.{ root, "deep" });
    defer testing.allocator.free(deep);
    try f.setText(deep);
    try app.check();
    try single(&s, window, f.bar.parts[0].x + 5, 5, .{});
    try expectText(std.fs.path.parsePath(root).root, f.text());
    try expectEqual(2, calls);
    try typeText(&s, window, "ab/c");
    try expectEqual(6, calls);
    try expectText("ab", f.bar.parts[1].name);
    f.group.widget.when = .{ .enter_key = true };
    try typeText(&s, window, "d");
    try expectEqual(6, calls);
    try press(&s, window, .enter, "");
    try expectEqual(7, calls);
    f.group.widget.when = .{ .changed = true };
    f.group.widget.setCallback(destroyIt, null);
    try app.check();
    try single(&s, window, 5, 5, .{});
    try expectEqual(8, calls);
}

fn ansiWindow(w: i32, h: i32) !struct { *flitz.Window, *flitz.AnsiWidget } {
    const window: *flitz.Window = try .create(w, h, "test");
    errdefer window.destroy();
    window.group.resizable = .all;
    const a: *flitz.AnsiWidget = try .create(&window.group, .init(0, 0, w, h), "");
    try window.show();
    try app.check();
    return .{ window, a };
}

fn countPixels(a: *const flitz.AnsiWidget, color: flitz.Color, r: flitz.Rectangle) usize {
    var n: usize = 0;
    const v = r.intersect(a.picture.bounds());
    var y = v.y;
    while (y < v.bottom()) : (y += 1) for (@as(usize, @intCast(v.x))..@intCast(v.right())) |x| {
        if (a.picture.at(@intCast(x), @intCast(y)) == color.pixel()) n += 1;
    };
    return n;
}

test "text for a terminal in pieces looks as in one" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const a = try ansiWindow(300, 120);
    defer window.destroy();
    const other_window, const b = try ansiWindow(300, 120);
    defer other_window.destroy();
    const text = "plain \x1b[1;31mbold\x1b[0m \x1b[4mline\x1b[24m\x1b[3m slanted\x1b[m\ttab\r\n\u{e9}\u{20ac} \xe9 \xe2\x82x" ++
        "\x1b]0;a title\x07\x1b[38;5;208;48;2;1;2;3mmany\x1b[7m colors\x1b[0m\x1b[?25l\x1b(B\n" ++
        "100%\r50%\x1b[18 Cbig\x1b[0 C\x1b[2;5H*\x1b[K\x1b[s\x1b[5;1Hlast\x1b[u+" ++
        "\n1\n2\n3\n4 a line that is so long that it has to go on in the next one, and once more";
    try a.print(text);
    for (text) |byte| try b.print(&.{byte});
    try expectEqualSlices(u32, a.picture.pixels, b.picture.pixels);
    try expectEqual(a.x, b.x);
    try expectEqual(a.y, b.y);
    // Any bytes are harmless.
    var prng: std.Random.DefaultPrng = .init(3);
    const random = prng.random();
    const usual = "\x1b\x1b[[;;0123456789mKJHABCDGTsu \n\r\t\x0c\x08\xe2\x82\xf0Cab";
    for (0..60) |_| {
        var bytes: [400]u8 = undefined;
        for (&bytes) |*c| c.* = if (random.uintLessThan(u8, 8) == 0) random.int(u8) else usual[random.uintLessThan(usize, usual.len)];
        try a.print(&bytes);
        try expect(0 <= a.x and 0 <= a.y and a.y < 200);
    }
}

test "colors, places and scrolling in a terminal" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const a = try ansiWindow(300, 120);
    defer window.destroy();
    const all = a.picture.bounds();
    const line = try a.lineHeight();
    try a.print("\x1b[41m  ");
    const wide = a.x;
    const red = countPixels(a, flitz.AnsiWidget.palette[1], all);
    try expectEqual(@as(usize, @intFromFloat(@round(wide) - 2)) * @as(usize, @intCast(line)), red);
    // A line end of both kinds keeps the line.
    try a.print("\x1b[0m\r\nx");
    try expectEqual(red, countPixels(a, flitz.AnsiWidget.palette[1], all));
    // Writing over it does not.
    try a.print("\x1b[A\r.");
    try expectEqual(0, countPixels(a, flitz.AnsiWidget.palette[1], all));
    // Scrolls by whole lines, and the last one can always be seen.
    try a.clear();
    try a.print("\x1b[44m \x1b[0m");
    const rows: usize = @intCast(@divTrunc(a.widget.rect.h, line));
    for (0..rows - 2) |_| try a.print("\n");
    const blue = flitz.AnsiWidget.palette[4];
    try expect(0 < countPixels(a, blue, .init(0, 2, 300, line)));
    for (0..2) |_| try a.print("\n");
    try expectEqual(0, countPixels(a, blue, .init(0, 2, 300, line)));
    // It keeps what no longer fits.
    try a.clear();
    try a.print("\x1b[5;30H\x1b[45m \x1b[0m");
    const magenta = flitz.AnsiWidget.palette[5];
    const n = countPixels(a, magenta, all);
    try expect(0 < n);
    window.widget().resize(.init(0, 0, 100, 60));
    try app.check();
    window.widget().resize(.init(0, 0, 400, 200));
    try app.check();
    try expectEqual(n, countPixels(a, magenta, a.picture.bounds()));
    // The rest of a larger one is empty, not black.
    try expectEqual(0, countPixels(a, .black, .init(300, 0, 90, 190)));
    // Drawing on it.
    var c = try a.canvas();
    c.color = .rgb(1, 2, 3);
    c.fillRect(.init(10, 10, 20, 20));
    c.deinit();
    a.widget.redraw();
    try app.check();
    try expectEqual(0x010203, window.surface.at(20, 20));
}

test "a terminal without a size is as large as it wants to be" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const a: *flitz.AnsiWidget = try .create(&window.group, .{}, "");
    a.columns = 20;
    a.rows = 3;
    try a.print("0123456789012345678\x1b[42m \x1b[0m");
    try window.group.setLayout(fixed(a).layout, .{});
    try window.show();
    try app.check();
    try expectEqual(2, a.y);
    try expect(0 < countPixels(a, flitz.AnsiWidget.palette[2], a.picture.bounds()));
    try expectEqual((try a.widget.measure()).h, a.widget.rect.h);
}

fn helpWindow(s: *Setup, w: i32, h: i32) !struct { *flitz.Window, *flitz.HelpView } {
    const window: *flitz.Window = try .create(w, h, "test");
    errdefer window.destroy();
    window.group.resizable = .all;
    const v: *flitz.HelpView = try .create(&window.group, .init(0, 0, w, h), "");
    v.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, v };
}

/// In the window.
fn placeOfText(v: *const flitz.HelpView, text: []const u8) !struct { i32, i32 } {
    const at = std.mem.indexOf(u8, v.document.text, text) orelse return error.TestUnexpectedResult;
    for (v.lines.items) |l| for (v.pieces.items[l.first..l.last]) |p| if (p.start <= at and at < p.end) {
        return .{ @as(i32, @intFromFloat(p.x + 2)) + v.area.view.x + 6 - v.area.x, l.y + 5 + v.area.view.y + 6 - v.area.y };
    };
    return error.TestUnexpectedResult;
}

fn checkPage(v: *const flitz.HelpView) !void {
    var y: i32 = 0;
    var at: usize = 0;
    for (v.lines.items) |l| {
        try expect(0 < l.h and 0 <= l.y and l.y + l.h <= v.size.h);
        // In the order of the text, so that places can be found.
        try expect(at <= l.start);
        at = l.start;
        y = @max(y, l.y);
    }
    try expect(y <= v.size.h);
}

test "pages of the FLTK documentation, whole and cut off" {
    const io = testing.io;
    // Only if the C++ version is next to this one.
    var directory = std.Io.Dir.cwd().openDir(io, "../fltk-2.0/documentation", .{ .iterate = true }) catch return error.SkipZigTest;
    defer directory.close(io);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const v = try helpWindow(&s, 400, 300);
    defer window.destroy();
    var prng: std.Random.DefaultPrng = .init(4);
    const random = prng.random();
    var it = directory.iterate();
    var count: usize = 0;
    while (try it.next(io)) |entry| {
        if (!std.mem.endsWith(u8, entry.name, ".html")) continue;
        count += 1;
        const source = try directory.readFileAlloc(io, entry.name, testing.allocator, .unlimited);
        defer testing.allocator.free(source);
        for ([_]i32{ 400, 150, 900 }, 0..) |wide, i| {
            window.widget().resize(.init(0, 0, wide, 300));
            if (i == 0) try v.setText(source);
            try app.check();
            try checkPage(v);
            v.area.scrollTo(0, 1 << 20);
            try app.check();
        }
        for (0..4) |_| {
            try v.setText(source[0..random.uintLessThan(usize, source.len + 1)]);
            try app.check();
            try checkPage(v);
        }
    }
    try expect(5 < count);
}

test "random tags and widths in a help view" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    var prng: std.Random.DefaultPrng = .init(8);
    const random = prng.random();
    const parts = [_][]const u8{
        "<table border=2 width=90%>", "<table>", "</table>",   "<tr>", "<tr bgcolor=red>", "<td colspan=3>", "<td width=50>",                       "<th bgcolor=blue>", "<ul>",                    "</ul>", "<ol>", "<li>",              "<p align=right>", "<b>",  "</b>",
        "<pre>",                      "</pre>",  "<a href=x>", "</a>", "some words here",  " ",              "averyveryverylongwordthatdoesnotfit", "<img src=a>",       "<img src=\"\" alt=\"\">", "<hr>",  "<br>", "<h1 align=center>", "</h1>",           "<dd>", "<font size=7>",
    };
    for (0..400) |_| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(testing.allocator);
        for (0..random.uintLessThan(usize, 40)) |_| try source.appendSlice(testing.allocator, parts[random.uintLessThan(usize, parts.len)]);
        window.widget().resize(.init(0, 0, random.intRangeAtMost(i32, 1, 500), random.intRangeAtMost(i32, 1, 300)));
        try v.setText(source.items);
        try app.check();
        try checkPage(v);
        _ = v.find("words", 0);
        try v.group.widget.setStyle(.text_size, @floatFromInt(random.intRangeAtMost(u32, 5, 30)));
        v.group.widget.relayout();
        try app.check();
        try checkPage(v);
    }
}

test "lines, tables and places in a help view" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    // What fits needs no bars, and an image that cannot be read is no problem.
    try v.setText("<table border=1 width=100%><tr><td>one<td align=right>two</table><p align=right>right</p>");
    try app.check();
    try expect(!v.area.horizontal_bar.slider.widget.visible() and !v.area.vertical_bar.slider.widget.visible());
    const one = try placeOfText(v, "one");
    const two = try placeOfText(v, "two");
    try expectEqual(one[1], two[1]);
    try expect(200 < two[0]);
    // A word is only divided from the next at a space, whatever it looks like.
    try v.setText("aaaa bbbb cccc dddd eeee ffff gggg hhhh iiii jjjj <b>kk</b>k<i>k</i> llll mmmm nnnn");
    try app.check();
    try expect(1 < v.lines.items.len);
    for (v.lines.items) |l| try expect(l.start == 0 or v.document.text[l.start - 1] == ' ');
    for (v.pieces.items) |p| try expect(p.x + p.w <= @as(f32, @floatFromInt(v.area.view.w - 12)) or v.document.text[p.start] == ' ');

    // The place at the top stays when the window gets another size.
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(testing.allocator);
    for (0..100) |i| try source.print(testing.allocator, "<p id=p{d}>Number {d} and some more words that need several lines", .{ i, i });
    try v.setText(source.items);
    try app.check();
    try expect(v.showTarget("p50"));
    try app.check();
    const at = v.position();
    try expect(std.mem.startsWith(u8, v.document.text[at..], "Number 50 "));
    for ([_]i32{ 200, 500 }) |wide| {
        window.widget().resize(.init(0, 0, wide, 200));
        try app.check();
        try expect(std.mem.startsWith(u8, v.document.text[v.position()..], "Number 50 "));
    }
    const end = v.find("NUMBER 7", 0).?;
    try app.check();
    const seven = try placeOfText(v, "Number 7");
    try expect(0 < seven[1] and seven[1] < 200);
    try expect(std.mem.startsWith(u8, v.document.text[v.find("number 7", end).? - 1 ..], "70 "));
    try expectEqual(null, v.find("nothing", 0));
    try press(&s, window, .home, "");
    try expectEqual(0, v.position());
    try expectEqual(0, calls);
}

var follow_what: enum { file, nothing, other_page, destroyed } = .file;
var followed: [200]u8 = undefined;
var followed_len: usize = 0;
fn followLink(v: *flitz.HelpView, name: []const u8, _: ?*anyopaque) ?[]const u8 {
    followed_len = name.len;
    @memcpy(followed[0..name.len], name);
    switch (follow_what) {
        .file => return name,
        .nothing => {},
        .other_page => v.setText("other") catch {},
        .destroyed => v.group.widget.destroy(),
    }
    return null;
}

test "links in a help view, and going back" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, "sub", .default_dir);
    var long: std.ArrayList(u8) = .empty;
    defer long.deinit(testing.allocator);
    try long.appendSlice(testing.allocator, "<title>First &amp; page</title><a href='#end'>down</a> <a href='sub/b%20c.html#there'>other</a> <a href='http://example.com/'>far</a>");
    for (0..60) |_| try long.appendSlice(testing.allocator, "<p>text");
    try long.appendSlice(testing.allocator, "<p><a name=end>end</a> <a href='sub/b%20c.html'>again</a><p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x");
    try tmp.dir.writeFile(io, .{ .sub_path = "a.html", .data = long.items });
    try tmp.dir.writeFile(io, .{ .sub_path = "sub/b c.html", .data = "<p>second <a href=../a.html>back</a><p id=there>there" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const first = try std.fs.path.join(testing.allocator, &.{ root, "a.html" });
    defer testing.allocator.free(first);

    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    v.follow = .{ .function = followLink };
    follow_what = .file;
    try v.load(first);
    try app.check();
    try expectEqual(1, calls);
    try expectText("First & page", v.title());
    const click = struct {
        fn click(setup: *Setup, w: *flitz.Window, view: *const flitz.HelpView, text: []const u8) !void {
            const p = try placeOfText(view, text);
            try single(setup, w, p[0], p[1], .{});
        }
    }.click;
    try click(&s, window, v, "down");
    try expectEqual(2, calls);
    try expect(std.mem.startsWith(u8, v.document.text[v.position()..], "end"));
    try expectEqual(0, v.previous_position);
    // Pressed on a link but released elsewhere.
    const link = try placeOfText(v, "again");
    try dragTo(&s, window, link[0], link[1], link[0], link[1] + 60);
    try expectEqual(2, calls);
    try click(&s, window, v, "again");
    try expect(std.mem.startsWith(u8, v.document.text, "second"));
    try expect(std.mem.endsWith(u8, followed[0..followed_len], "sub/b%20c.html"));
    try click(&s, window, v, "back");
    try expectText("First & page", v.title());
    // What cannot be shown says so.
    try click(&s, window, v, "far");
    try expect(std.mem.indexOf(u8, v.document.text, "http://example.com/") != null);
    try expectText("Error", v.title());
    try v.load("no <b>file");
    try expect(std.mem.indexOf(u8, v.document.text, "no <b>file") != null);

    try v.load(first);
    try app.check();
    calls = 0;
    follow_what = .nothing;
    try click(&s, window, v, "other");
    try expectText("First & page", v.title());
    follow_what = .other_page;
    try click(&s, window, v, "other");
    try expectText("other\n", v.document.text);
    try expectEqual(0, calls);
    follow_what = .file;
    try v.load(first);
    try app.check();
    follow_what = .destroyed;
    try click(&s, window, v, "other");
    try expectEqual(0, window.group.children.items.len);

    // The same in a dialog.
    follow_what = .file;
    const d: *flitz.HelpDialog = try .create();
    defer d.destroy();
    d.view.rows = 8;
    try d.load(first);
    try d.show();
    try app.check();
    try expectText("First & page", d.window.widget().label);
    try expect(!d.back.widget.reallyActive() and !d.forward.widget.reallyActive());
    const inside = struct {
        fn follow(setup: *Setup, dialog: *flitz.HelpDialog, text: []const u8) !void {
            const p = try placeOfText(dialog.view, text);
            const r = dialog.view.group.widget.rect;
            try single(setup, dialog.window, p[0] + r.x, p[1] + r.y, .{});
        }
        fn push(setup: *Setup, dialog: *flitz.HelpDialog, b: *flitz.Button) !void {
            try setup.headless.click(dialog.window, b.widget.rect.x + 5, b.widget.rect.y + 5);
            try app.check();
        }
    };
    try inside.follow(&s, d, "down");
    const at_end = d.view.position();
    try inside.follow(&s, d, "again");
    try expectEqual(3, d.visits.items.len);
    try inside.push(&s, d, d.back);
    try expectEqual(at_end, d.view.position());
    try inside.push(&s, d, d.larger);
    try expectEqual(at_end, d.view.position());
    try inside.push(&s, d, d.back);
    try expectEqual(0, d.view.position());
    try expect(!d.back.widget.reallyActive() and d.forward.widget.reallyActive());
    try inside.push(&s, d, d.forward);
    try inside.push(&s, d, d.forward);
    try expect(std.mem.startsWith(u8, d.view.document.text, "second"));
    try inside.push(&s, d, d.back);
    // Another way from here.
    try inside.follow(&s, d, "again");
    try expectEqual(3, d.visits.items.len);
    try d.field.setText("THERE");
    d.field.widget.doCallback();
    try expect(0 < d.found_end);
    // With a page of its own one can also go back to that.
    try d.setText("<title>Own</title><a href=\"nofile.html\">go</a>");
    try app.check();
    try inside.follow(&s, d, "go");
    try expectText("Error", d.window.widget().label);
    try inside.push(&s, d, d.back);
    try expectText("Own", d.window.widget().label);
    try expectEqual(2, d.visits.items.len);
}

fn drawHalf(c: *flitz.Canvas, r: flitz.Rectangle, _: ?*anyopaque) !void {
    calls += 1;
    c.fillRect(.init(0, 0, @divTrunc(r.w, 2), r.h));
}

test "a window with a shape" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(40, 20, "test");
    defer window.destroy();
    window.setShape(.{ .draw = drawHalf });
    calls = 0;
    try window.show();
    try app.check();
    const m = &s.headless.mask;
    try expectEqual(1, calls);
    try expectEqual(40 * 20 / 2, std.mem.count(bool, m.pixels, &.{true}));
    try expect(m.pixels[19] and !m.pixels[20]);
    // Only drawn again when it has to be.
    window.widget().redraw();
    try app.check();
    try expectEqual(1, calls);
    window.widget().resize(.init(0, 0, 60, 30));
    try app.check();
    try expectEqual(2, calls);
    try expectEqual(60, m.width);
    try expect(m.pixels[29] and !m.pixels[30]);
    var rgba: [2 * 1 * 4]u8 = .{ 9, 9, 9, 0, 9, 9, 9, 255 };
    const image: flitz.png.Image = .{ .width = 2, .height = 1, .rgba = &rgba };
    window.setShape(.fromImage(&image));
    try app.check();
    try expectEqual(1, std.mem.count(bool, m.pixels, &.{true}));
    try expect(m.pixels[1]);
}

test "images in a help view" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var picture: flitz.Surface = .{};
    defer picture.deinit(testing.allocator);
    try picture.resize(testing.allocator, 30, 50);
    @memset(picture.pixels, 0x12ab34);
    const bytes = try flitz.png.encode(testing.allocator, &picture);
    defer testing.allocator.free(bytes);
    try tmp.dir.createDir(io, "images", .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = "images/a b.png", .data = bytes });
    try tmp.dir.writeFile(io, .{ .sub_path = "page.html", .data = "<p>text<p>x <a href='#end'><img src='images/a%20b.png' alt=no></a> y<p><a name=end>end</a>" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const name = try std.fs.path.join(testing.allocator, &.{ root, "page.html" });
    defer testing.allocator.free(name);
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    try v.load(name);
    try app.check();
    calls = 0;
    const line = v.lines.items[1];
    try expect(50 <= line.h);
    const piece = for (v.pieces.items[line.first..line.last]) |p| {
        if (v.document.runs[p.run].image != null) break p;
    } else return error.TestUnexpectedResult;
    try expectEqual(30, piece.w);
    // It stands on the baseline.
    const x = v.area.view.x + 6 + @as(i32, @intFromFloat(@round(piece.x)));
    const y = v.area.view.y + 6 + line.baseline - 50;
    for ([_][2]i32{ .{ 0, 0 }, .{ 29, 49 } }) |p| try expectEqual(0x12ab34, window.surface.at(@intCast(x + p[0]), @intCast(y + p[1])));
    for ([_][2]i32{ .{ -1, 5 }, .{ 30, 5 }, .{ 5, -1 } }) |p| try expect(window.surface.at(@intCast(x + p[0]), @intCast(y + p[1])) != 0x12ab34);
    try single(&s, window, x + 5, y + 5, .{});
    try expectEqual(1, calls);
}

test "large text in a terminal is not written over" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const a = try ansiWindow(300, 200);
    defer window.destroy();
    const small = try a.lineHeight();
    try a.print("\x1b[31m\x1b[40 Cgyp\x1b[0m");
    const red = flitz.AnsiWidget.palette[1];
    const before = countPixels(a, red, a.picture.bounds());
    try expect(0 < before);
    const top = a.y;
    try a.print("\nsmall text here");
    try expect(2 * small < a.y - top);
    try expectEqual(before, countPixels(a, red, a.picture.bounds()));
    // The next one is as high as usual.
    const second = a.y;
    try a.print("\nx");
    try expectEqual(small, a.y - second);
}

test "GIF and JPEG pictures in the widgets" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    // The names are wrong on purpose.
    try tmp.dir.writeFile(io, .{ .sub_path = "a.jpg", .data = @embedFile("testdata/plain.gif") });
    try tmp.dir.writeFile(io, .{ .sub_path = "b.gif", .data = @embedFile("testdata/progressive.jpg") });
    try tmp.dir.writeFile(io, .{ .sub_path = "page.html", .data = "<img src=a.jpg><img src=b.gif>" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    for ([_][]const u8{ "page.html", "a.jpg", "b.gif" }, 0..) |name, i| {
        const path = try std.fs.path.join(testing.allocator, &.{ root, name });
        defer testing.allocator.free(path);
        if (i == 0) {
            try v.load(path);
            for (v.pictures) |p| try expectEqual(61, p.image().?.width);
            continue;
        }
        const p: *flitz.FilePreview = try .create(&window.group, .init(0, 0, 100, 100));
        try p.setFile(path);
        try expect(std.mem.startsWith(u8, p.info, "61 x 43"));
        try expectEqual(43, p.picture.image().?.height);
    }
    var symbol: flitz.ImageSymbol = try .init(testing.allocator, @embedFile("testdata/420.jpg"));
    defer symbol.deinit(testing.allocator);
    try expectEqual(61, symbol.symbol.vtable.measure(&symbol.symbol, .{ .w = 0, .h = 0 }).w);
    try expectEqual(error.UnknownFormat, flitz.ImageSymbol.init(testing.allocator, "BM"));
}

test "a label that belongs to another widget" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const g = &window.group;
    const check: *flitz.Button = try .createCheck(g, .init(0, 0, 20, 20), "");
    check.widget.setCallback(countCall, null);
    check.widget.tooltip = "Says more";
    const input: *flitz.Input = try .create(g, .init(0, 30, 60, 20), "");
    const a: *flitz.Label = try .create(g, "&Agree", &check.widget);
    a.widget.rect = .init(100, 0, 100, 20);
    const b: *flitz.Label = try .createLeading(g, "&Name", &input.widget);
    b.widget.rect = .init(100, 30, 100, 20);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try s.headless.click(window, 150, 10);
    try app.check();
    try expectEqual(1, calls);
    try expect(check.value());
    try s.headless.click(window, 150, 40);
    try app.check();
    try expect(input.widget.isFocused());
    try expect(check.widget.takeFocus());
    try s.headless.post(window, .{ .key = .{ .key = .char('n'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(input.widget.isFocused());
    try s.headless.post(window, .{ .key = .{ .key = .char('a'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expectEqual(2, calls);
    try expect(!check.value());

    // Letting go somewhere else is no click.
    const inside: flitz.platform.Incoming.Pointer = .{ .x = 150, .y = 10 };
    const outside: flitz.platform.Incoming.Pointer = .{ .x = 250, .y = 90 };
    try s.headless.post(window, .{ .button = .{ .at = inside, .button = .left, .down = true, .time_ms = 0 } });
    try s.headless.post(window, .{ .button = .{ .at = outside, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual(2, calls);

    // It gets gray together with the widget.
    const saved = flitz.Tooltip.delay;
    flitz.Tooltip.delay = 0;
    defer flitz.Tooltip.delay = saved;
    const dark = darkIn(window, a.widget.rect);
    check.widget.deactivate();
    try app.check();
    try expect(0 < dark and darkIn(window, a.widget.rect) == 0);
    try s.headless.click(window, 150, 10);
    try app.check();
    try expectEqual(2, calls);
    check.widget.activate();
    try app.check();
    try expectEqual(dark, darkIn(window, a.widget.rect));
    // The tooltip is that of the widget.
    const windows = app.windows.items.len;
    try s.headless.post(window, .{ .pointer_move = .{ .x = 150, .y = 90 } });
    try s.headless.post(window, .{ .pointer_move = .{ .x = 151, .y = 10 } });
    try app.check();
    try expectEqual(windows + 1, app.windows.items.len);

    check.widget.destroy();
    try expectEqual(null, a.target);
    try s.headless.click(window, 150, 10);
    try app.check();
    a.widget.destroy();
    try s.headless.click(window, 150, 40);
    try app.check();
    try expect(input.widget.isFocused());
}

fn darkIn(window: *const flitz.Window, r: flitz.Rectangle) usize {
    var n: usize = 0;
    var y = r.y;
    while (y < r.bottom()) : (y += 1) {
        var x = r.x;
        while (x < r.right()) : (x += 1) {
            if (window.surface.at(@intCast(x), @intCast(y)) & 0xff < 0x40) n += 1;
        }
    }
    return n;
}

test "color map" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const m: *flitz.ColorMap = try .create(&window.group, .{}, "");
    m.widget.setCallback(countCall, null);
    try window.group.setLayout(flitz.layout.column(&.{fixed(m)}), .{ .border = 0 });
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(null, m.color());
    // The third in the second row. The border is one and three pixels.
    try s.headless.click(window, 4 + 2 * 14 + 7, 4 + 14 + 7);
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(10, @backingInt(m.color().?));
    for ([_]flitz.event.Key{ .down, .right, .up, .left, .end, .right, .down, .home, .left }, [_]u32{ 18, 19, 11, 10, 255, 255, 255, 0, 0 }) |key, index| {
        try s.headless.post(window, .{ .key = .{ .key = key, .down = true } });
        try app.check();
        try expectEqual(index, @backingInt(m.color().?));
    }
    try expectEqual(7, calls);
    m.setColor(.red);
    try app.check();
    try expectEqual(.red, m.color().?);
    // The colors themselves can be seen.
    try expectEqual(flitz.Color.red.pixel(), window.surface.at(4 + 7, 4 + 11 * 14 + 7));
    m.setColor(.rgb(1, 2, 3));
    try expectEqual(null, m.color());
    try expectEqual(7, calls);
    // Any size works.
    for ([_][2]i32{ .{ 1, 1 }, .{ 9, 40 }, .{ 500, 300 } }) |size| {
        m.widget.resize(.init(0, 0, size[0], size[1]));
        try s.headless.click(window, 5, 5);
        try app.check();
    }
}

var asked: struct { s: *Setup, window: *flitz.Window, how: enum { click, escape, keys, close, outside }, seen: bool } = undefined;
fn answerColors(_: ?*anyopaque) void {
    const popup = app.windows.items[0];
    asked.seen = popup.kind == .popup and asked.s.headless.grabbed;
    const at: flitz.platform.Incoming.Pointer = .{ .x = 4 + 14 + 7, .y = 4 + 7 };
    const post = struct {
        fn post(w: *flitz.Window, incoming: flitz.platform.Incoming) void {
            asked.s.headless.post(w, incoming) catch unreachable;
        }
    }.post;
    switch (asked.how) {
        .click => {
            post(popup, .{ .pointer_move = at });
            for ([_]bool{ true, false }) |down| post(popup, .{ .button = .{ .at = at, .button = .left, .down = down, .time_ms = 0 } });
        },
        .outside => for ([_]bool{ true, false }) |down|
            post(asked.window, .{ .button = .{ .at = .{ .x = -500, .y = -500 }, .button = .left, .down = down, .time_ms = 0 } }),
        .escape, .keys => {
            post(asked.window, .{ .key = .{ .key = .right, .down = true } });
            post(asked.window, .{ .key = .{ .key = if (asked.how == .keys) .enter else .escape, .down = true } });
        },
        .close => asked.window.hide(),
    }
}

/// The middle of a cell. The rows begin with that of the title, and the columns at the left.
fn calendarCell(k: *const flitz.Calendar, column: i32, row: i32) [2]i32 {
    const w = &k.widget;
    const r = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    const columns: i32 = if (k.shows_weeks) 8 else 7;
    return .{ w.rect.x + r.x + @divTrunc(r.w * (2 * column + 1), 2 * columns), w.rect.y + r.y + @divTrunc(r.h * (2 * row + 1), 16) };
}

test "a widget that is destroyed when it is pushed" {
    for ([_]bool{ false, true }) |whole_group| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(300, 300, "test");
        defer window.destroy();
        const inner: *flitz.Group = try .create(&window.group, .init(0, 0, 300, 300), "");
        const m: *flitz.ColorMap = try .create(inner, .init(0, 0, 120, 300), "");
        const Own = struct {
            fn destroyIt(_: *flitz.Widget, data: ?*anyopaque) void {
                @as(*flitz.Widget, @ptrCast(@alignCast(data.?))).destroy();
            }
        };
        m.widget.setCallback(Own.destroyIt, if (whole_group) &inner.widget else &m.widget);
        try window.show();
        try app.check();
        try mouse(&s, window, 50, 50, true);
        try expectEqual(@as(usize, if (whole_group) 0 else 1), window.group.children.items.len);
        if (!whole_group) try expectEqual(0, inner.children.items.len);
        try mouse(&s, window, 50, 50, false);
    }
}

test "choosing a day in a calendar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.widget.setCallback(countCall, null);
    k.setDate(day(2026, 12, 24));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // The first of December is a Tuesday, so the 24th is in the fourth week.
    const ink = flitz.Calendar.default_style.get(.selection_color).pixel();
    const at = calendarCell(k, 3, 5);
    try expectEqual(ink, window.surface.at(@intCast(at[0] - 9), @intCast(at[1] - 5)));
    const next = calendarCell(k, 4, 5);
    try expect(ink != window.surface.at(@intCast(next[0] - 9), @intCast(next[1] - 5)));
    try s.headless.click(window, next[0], next[1]);
    try app.check();
    try expectEqual(day(2026, 12, 25), k.date.?);
    try expectEqual(1, calls);
    // Dragging tells at the end. The page only changes then, too.
    const january = calendarCell(k, 5, 6);
    try holdTo(&s, window, next, january);
    try expectEqual(day(2027, 1, 2), k.date.?);
    try expectEqual(12, k.page.month);
    try expectEqual(1, calls);
    try mouse(&s, window, january[0], january[1], false);
    try expectEqual(2, calls);
    try expectEqual(1, k.page.month);
    try expectEqual(2027, k.page.year);

    // The arrows, the title and the wheel turn the pages, and choose nothing.
    for ([_]i32{ 0, 1, 5, 6, 6, 3 }, [_]flitz.Date{ day(2026, 1, 1), day(2025, 12, 1), day(2026, 1, 1), day(2027, 1, 1), day(2028, 1, 1), day(2026, 12, 1) }) |column, page| {
        const p = calendarCell(k, column, 0);
        try holdTo(&s, window, p, at);
        try mouse(&s, window, at[0], at[1], false);
        try expectEqual(page.year, k.page.year);
        try expectEqual(page.month, k.page.month);
    }
    try wheel(&s, window, at[0], at[1], 1);
    try expectEqual(1, k.page.month);
    try wheel(&s, window, at[0], at[1], -1);
    try expectEqual(12, k.page.month);
    try expectEqual(day(2027, 1, 2), k.date.?);
    try expectEqual(2, calls);

    // The keys.
    k.setDate(null);
    for ([_]flitz.event.Key{ .right, .right, .down, .up, .left, .home, .left, .end, .page_down, .page_down, .page_up }, [_][3]i32{
        .{ 2026, 12, 24 }, .{ 2026, 12, 25 }, .{ 2027, 1, 1 },   .{ 2026, 12, 25 }, .{ 2026, 12, 24 }, .{ 2026, 12, 1 },
        .{ 2026, 11, 30 }, .{ 2026, 11, 30 }, .{ 2026, 12, 30 }, .{ 2027, 1, 30 },  .{ 2026, 12, 30 },
    }) |key, wanted| {
        try hold(&s, window, key, .{});
        try expectEqual(day(wanted[0], wanted[1], wanted[2]), k.date.?);
        try expectEqual(k.date.?.month, k.page.month);
    }
    // Not for that which stayed where it was.
    try expectEqual(2 + 10, calls);
    try hold(&s, window, .page_down, .{ .shift = true });
    try expectEqual(day(2027, 12, 30), k.date.?);

    // The ends of time.
    k.setDate(day(9999, 12, 31));
    try app.check();
    for ([_]flitz.event.Key{ .right, .down, .page_down }) |key| try hold(&s, window, key, .{});
    const end = calendarCell(k, 6, 0);
    try s.headless.click(window, end[0], end[1]);
    try app.check();
    try expectEqual(day(9999, 12, 31), k.date.?);
    k.setDate(day(1, 1, 1));
    try app.check();
    for ([_]flitz.event.Key{ .left, .up, .page_up }) |key| try hold(&s, window, key, .{});
    try expectEqual(day(1, 1, 1), k.date.?);
    // Any size works.
    for ([_][2]i32{ .{ 1, 1 }, .{ 9, 40 }, .{ 500, 300 } }) |size| {
        k.widget.resize(.init(0, 0, size[0], size[1]));
        try s.headless.click(window, 5, 5);
        try app.check();
    }
}

fn expectPeriod(k: *const flitz.Calendar, first: flitz.Date, last: flitz.Date) !void {
    const p = k.period() orelse return error.TestUnexpectedResult;
    try expectEqual(first, p.first);
    try expectEqual(last, p.last);
}

test "choosing from one day to another in a calendar" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.picks_period = true;
    k.widget.setCallback(countCall, null);
    k.setDate(day(2026, 12, 24));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectPeriod(k, day(2026, 12, 24), day(2026, 12, 24));
    try expectEqual(1, k.period().?.days());
    // The 8th to the 11th, which is a Friday, and the 15th.
    const eighth = calendarCell(k, 1, 3);
    const tenth = calendarCell(k, 3, 3);
    const eleventh = calendarCell(k, 4, 3);
    const fifteenth = calendarCell(k, 1, 4);
    const inkAt = struct {
        fn inkAt(w: *flitz.Window, p: [2]i32) u32 {
            return @bitCast(w.surface.at(@intCast(p[0] - 9), @intCast(p[1] - 5)));
        }
    }.inkAt;
    const plain = inkAt(window, tenth);

    // Dragging, in both directions. It tells at the end.
    try holdTo(&s, window, eighth, eleventh);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try expectEqual(0, calls);
    try mouse(&s, window, eleventh[0], eleventh[1], false);
    try expectEqual(1, calls);
    try expectEqual(4, k.period().?.days());
    try expect(!k.awaits_end);
    const between = inkAt(window, tenth);
    const strong = inkAt(window, eighth);
    try expect(between != plain and between != strong);
    try expectEqual(strong, inkAt(window, eleventh));
    try expectEqual(plain, inkAt(window, fifteenth));
    try holdTo(&s, window, eleventh, eighth);
    try mouse(&s, window, eighth[0], eighth[1], false);
    // The same days, but the other end is the one that moves.
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try expectEqual(day(2026, 12, 8), k.date.?);

    // Two clicks. In between it shows what the second one would do, and the pages can be turned.
    calls = 0;
    try single(&s, window, fifteenth[0], fifteenth[1], .{});
    try app.check();
    try expectPeriod(k, day(2026, 12, 15), day(2026, 12, 15));
    try expect(k.awaits_end);
    try expectEqual(1, calls);
    try moveTo(&s, window, eighth[0], eighth[1]);
    const offered = inkAt(window, tenth);
    try expect(offered != plain and offered != between);
    try expectPeriod(k, day(2026, 12, 15), day(2026, 12, 15));
    try s.headless.post(window, .pointer_leave);
    try app.check();
    try expectEqual(plain, inkAt(window, tenth));
    try wheel(&s, window, tenth[0], tenth[1], 1);
    // The 5th of January.
    const fifth = calendarCell(k, 1, 3);
    try single(&s, window, fifth[0], fifth[1], .{});
    try app.check();
    try expectPeriod(k, day(2026, 12, 15), day(2027, 1, 5));
    try expect(!k.awaits_end);
    try expectEqual(2, calls);
    // The next one begins again, and twice the same day is a period, too.
    for (0..2) |i| {
        try single(&s, window, fifth[0], fifth[1], .{});
        try app.check();
        try expectPeriod(k, day(2027, 1, 5), day(2027, 1, 5));
        try expectEqual(i == 0, k.awaits_end);
        try expectEqual(3, calls);
    }

    // With shift the end moves, also over the one that stays. A click on the end that moved begins anew.
    k.setPeriod(day(2026, 12, 11), day(2026, 12, 15));
    try app.check();
    try single(&s, window, eighth[0], eighth[1], .{ .shift = true });
    try app.check();
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try expect(!k.awaits_end);
    try expectEqual(4, calls);
    try single(&s, window, eighth[0], eighth[1], .{});
    try app.check();
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 8));
    try expectEqual(5, calls);

    // The keys.
    k.setDate(null);
    try expectEqual(null, k.period());
    for ([_]flitz.event.Key{ .right, .down, .left, .page_down, .page_up, .page_down, .right }, [_]flitz.event.Modifiers{
        .{ .shift = true }, .{ .shift = true }, .{ .shift = true }, .{ .shift = true }, .{ .shift = true, .ctrl = true }, .{ .ctrl = true }, .{},
    }, [_][2]flitz.Date{
        .{ day(2026, 12, 24), day(2026, 12, 24) }, .{ day(2026, 12, 24), day(2026, 12, 31) }, .{ day(2026, 12, 24), day(2026, 12, 30) },
        .{ day(2026, 12, 24), day(2027, 1, 30) },  .{ day(2026, 1, 30), day(2026, 12, 24) },  .{ day(2027, 1, 30), day(2027, 1, 30) },
        .{ day(2027, 1, 31), day(2027, 1, 31) },
    }, 0..) |key, modifiers, wanted, i| {
        errdefer std.debug.print("key {d}\n", .{i});
        try hold(&s, window, key, modifiers);
        try expectPeriod(k, wanted[0], wanted[1]);
        try expectEqual(k.date.?.month, k.page.month);
    }

    // The escape key brings back what was there, and the button is then no longer of use.
    for ([_]bool{ false, true }) |at_once| {
        // Not even those that want to know of every click hear of it.
        k.widget.when = .{ .release = true, .changed = at_once, .not_changed = true };
        k.setPeriod(day(2026, 12, 15), day(2026, 12, 11));
        calls = 0;
        try app.check();
        try holdTo(&s, window, eighth, tenth);
        try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 10));
        const told = calls;
        try expectEqual(@as(@TypeOf(calls), if (at_once) 2 else 0), told);
        try hold(&s, window, .escape, .{});
        try expectPeriod(k, day(2026, 12, 11), day(2026, 12, 15));
        try expectEqual(day(2026, 12, 11), k.date.?);
        try expectEqual(@as(@TypeOf(calls), if (at_once) 3 else 0), calls);
        try moveTo(&s, window, eighth[0], eighth[1]);
        try mouse(&s, window, eighth[0], eighth[1], false);
        try expectPeriod(k, day(2026, 12, 11), day(2026, 12, 15));
        try expectEqual(@as(@TypeOf(calls), if (at_once) 3 else 0), calls);
        try expect(!k.awaits_end);
    }
    k.widget.when = .{ .release = true };
    // Also if it had one end only.
    try single(&s, window, eighth[0], eighth[1], .{});
    try app.check();
    try holdTo(&s, window, tenth, eleventh);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try hold(&s, window, .escape, .{});
    try mouse(&s, window, eleventh[0], eleventh[1], false);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 8));
    try expect(k.awaits_end);

    // From right to left. The 8th is the second one from the right.
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    k.setDate(null);
    try app.check();
    try holdTo(&s, window, calendarCell(k, 5, 3), calendarCell(k, 2, 3));
    const at = calendarCell(k, 2, 3);
    try mouse(&s, window, at[0], at[1], false);
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
    try hold(&s, window, .left, .{ .shift = true });
    try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 12));

    // Without periods it is as ever, whatever was there before. The escape key works there, too.
    k.picks_period = false;
    try expectPeriod(k, day(2026, 12, 12), day(2026, 12, 12));
    try holdTo(&s, window, calendarCell(k, 5, 3), at);
    try expectEqual(day(2026, 12, 11), k.date.?);
    try hold(&s, window, .escape, .{});
    try expectEqual(day(2026, 12, 12), k.date.?);
    try mouse(&s, window, at[0], at[1], false);
    try expectEqual(day(2026, 12, 12), k.date.?);
    try expect(!k.awaits_end);
}

test "a period over days that cannot be chosen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    k.picks_period = true;
    const Own = struct {
        fn isWorkday(_: ?*anyopaque, d: flitz.Date) bool {
            return d.weekday() != .saturday and d.weekday() != .sunday;
        }
    };
    k.limits = .{ .minimum = day(2026, 12, 3), .accepts = Own.isWorkday };
    k.showMonth(day(2026, 12, 1));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // It does not begin on a Saturday, nor before the first day.
    const eighth = calendarCell(k, 1, 3);
    for ([_][2]i32{ calendarCell(k, 5, 3), calendarCell(k, 1, 2) }) |p| {
        try holdTo(&s, window, p, eighth);
        try mouse(&s, window, eighth[0], eighth[1], false);
        try expectEqual(null, k.period());
    }
    const saturday = calendarCell(k, 5, 3);
    const friday = calendarCell(k, 4, 3);
    const tuesday = calendarCell(k, 1, 4);
    for ([_]bool{ true, false }) |crosses| {
        k.crosses = crosses;
        k.setDate(null);
        // It cannot end there either, but it goes on behind that.
        try holdTo(&s, window, eighth, friday);
        try moveTo(&s, window, saturday[0], saturday[1]);
        try expectPeriod(k, day(2026, 12, 8), day(2026, 12, 11));
        try moveTo(&s, window, tuesday[0], tuesday[1]);
        try mouse(&s, window, tuesday[0], tuesday[1], false);
        try expectPeriod(k, day(2026, 12, 8), day(2026, 12, @as(i32, if (crosses) 15 else 11)));
        // Backwards with two clicks.
        for ([_][2]i32{ tuesday, eighth }) |p| {
            try single(&s, window, p[0], p[1], .{});
            try app.check();
        }
        try expectPeriod(k, day(2026, 12, @as(i32, if (crosses) 8 else 14)), day(2026, 12, 15));
        k.setDate(day(2026, 12, 11));
        try hold(&s, window, .right, .{ .shift = true });
        try expectPeriod(k, day(2026, 12, 11), day(2026, 12, @as(i32, if (crosses) 14 else 11)));
        // Without shift it is one day again, which can be anywhere.
        try hold(&s, window, .right, .{});
        try expectPeriod(k, day(2026, 12, @as(i32, if (crosses) 15 else 14)), day(2026, 12, @as(i32, if (crosses) 15 else 14)));
    }
}

test "days that cannot be chosen, and other weeks" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.Calendar = try .create(&window.group, .{}, "");
    k.today = day(2026, 12, 24);
    const Own = struct {
        fn isWorkday(_: ?*anyopaque, d: flitz.Date) bool {
            return d.weekday() != .saturday and d.weekday() != .sunday;
        }
        fn none(_: ?*anyopaque, _: flitz.Date) bool {
            return false;
        }
    };
    k.limits = .{ .minimum = day(2026, 12, 3), .maximum = day(2027, 1, 20), .accepts = Own.isWorkday };
    k.setDate(day(2026, 12, 18));
    try window.group.setLayout(flitz.layout.column(&.{fixed(k)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = k.widget.takeFocus();
    // Over the weekend, and to the ends.
    for ([_]flitz.event.Key{ .right, .left, .end, .home, .left, .up, .page_up, .page_down, .page_down, .page_down, .right, .down }, [_][3]i32{
        .{ 2026, 12, 21 }, .{ 2026, 12, 18 }, .{ 2026, 12, 31 }, .{ 2026, 12, 3 }, .{ 2026, 12, 3 }, .{ 2026, 12, 3 },
        .{ 2026, 12, 3 },  .{ 2027, 1, 4 },   .{ 2027, 1, 20 },  .{ 2027, 1, 20 }, .{ 2027, 1, 20 }, .{ 2027, 1, 20 },
    }, 0..) |key, wanted, i| {
        errdefer std.debug.print("key {d}\n", .{i});
        try hold(&s, window, key, .{});
        try expectEqual(day(wanted[0], wanted[1], wanted[2]), k.date.?);
    }
    // A Saturday, and a day after the last one.
    for ([_][2]i32{ .{ 5, 3 }, .{ 3, 5 } }) |cell| {
        const p = calendarCell(k, cell[0], cell[1]);
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expectEqual(day(2027, 1, 20), k.date.?);
    }
    // From outside of the limits any key goes to where they end.
    for ([_]flitz.event.Key{ .right, .left, .page_down }) |key| {
        k.setDate(day(2027, 3, 1));
        try hold(&s, window, key, .{});
        try expectEqual(day(2027, 1, 20), k.date.?);
    }
    k.limits = .{ .accepts = Own.none };
    k.setDate(null);
    for ([_]flitz.event.Key{ .right, .page_up }) |key| try hold(&s, window, key, .{});
    try expectEqual(null, k.date);

    // Weeks from Sunday, with their numbers at the side, and from right to left.
    k.limits = .{};
    flitz.Calendar.first_day = .sunday;
    defer flitz.Calendar.first_day = .monday;
    k.shows_weeks = true;
    k.setDate(day(2026, 12, 24));
    window.group.widget.relayout();
    k.widget.redraw();
    try app.check();
    var p = calendarCell(k, 1, 2);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(day(2026, 11, 29), k.date.?);
    p = calendarCell(k, 0, 2);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(day(2026, 11, 29), k.date.?);
    k.setDate(day(2026, 12, 24));
    app.setRightToLeft(true);
    defer app.setRightToLeft(false);
    try app.check();
    p = calendarCell(k, 6, 2);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(day(2026, 11, 29), k.date.?);
    try hold(&s, window, .left, .{});
    try expectEqual(day(2026, 11, 30), k.date.?);
    p = calendarCell(k, 7, 0);
    try s.headless.click(window, p[0], p[1]);
    try app.check();
    try expectEqual(2025, k.page.year);
}

var asked_below: struct { s: *Setup, window: *flitz.Window, moves: bool } = undefined;
fn answerBelowMouse(_: ?*anyopaque) void {
    const a = asked_below;
    const popup = app.windows.items[0].widget().rect;
    const own = a.window.widget().rect;
    var at: flitz.platform.Incoming.Pointer = .{ .x = app.current.x_root - popup.x, .y = app.current.y_root - popup.y };
    std.debug.assert(popup.contains(own.x + 100, own.y + 120));
    if (a.moves) at.x += 1;
    a.s.headless.post(app.windows.items[0], .{ .pointer_move = at }) catch unreachable;
    a.s.headless.post(a.window, .{ .key = .{ .key = .enter, .down = true } }) catch unreachable;
}

test "a calendar that opens below the mouse" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(20, 10, 80, 25), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try moveTo(&s, window, 100, 120);
    // Only a mouse that moves chooses another day.
    for ([_]bool{ false, true }) |moves| {
        asked_below = .{ .s = &s, .window = window, .moves = moves };
        try app.addTimeout(0, .{ .function = answerBelowMouse });
        const got = try flitz.Calendar.ask(&b.widget, .sized(80, 25), day(2026, 12, 31), .{});
        try expectEqual(!moves, got.?.eql(day(2026, 12, 31)));
    }
    // The enter key does not take one that cannot be chosen.
    asked_below = .{ .s = &s, .window = window, .moves = false };
    try app.addTimeout(0, .{ .function = answerBelowMouse });
    try expectEqual(null, try flitz.Calendar.ask(&b.widget, .sized(80, 25), day(2026, 12, 31), .{ .maximum = day(2026, 12, 30) }));
}

var date_asked: struct {
    s: *Setup,
    window: *flitz.Window,
    input: *flitz.DateInput,
    how: enum { click, hold, turn, escape, keys, outside, close, gone, refused },
    seen: bool,
} = undefined;
fn answerDate(_: ?*anyopaque) void {
    const a = &date_asked;
    const popup = app.windows.items[0];
    a.seen = popup.kind == .popup and a.s.headless.grabbed;
    const k: *flitz.Calendar = @alignCast(@fieldParentPtr("widget", popup.group.children.items[0]));
    const post = struct {
        fn post(w: *flitz.Window, incoming: flitz.platform.Incoming) void {
            date_asked.s.headless.post(w, incoming) catch unreachable;
        }
        fn click(w: *flitz.Window, p: [2]i32) void {
            const at: flitz.platform.Incoming.Pointer = .{ .x = p[0], .y = p[1] };
            post(w, .{ .pointer_move = at });
            for ([_]bool{ true, false }) |down| post(w, .{ .button = .{ .at = at, .button = .left, .down = down, .time_ms = 0 } });
        }
        fn key(which: flitz.event.Key) void {
            post(date_asked.window, .{ .key = .{ .key = which, .down = true } });
        }
    };
    switch (a.how) {
        // After the end of the click that opened it.
        .click => {
            post.post(a.window, .{ .button = .{ .at = .{ .x = 160, .y = 22 }, .button = .left, .down = false, .time_ms = 0 } });
            // Else that would come at the same time.
            app.addTimeout(0.01, .{ .function = struct {
                fn later(_: ?*anyopaque) void {
                    const now = app.windows.items[0];
                    if (now.kind == .popup) post.click(now, calendarCell(@alignCast(@fieldParentPtr("widget", now.group.children.items[0])), 0, 5));
                }
            }.later }) catch unreachable;
        },
        // Over a day while the button that opened it is still down, and released there.
        .hold => {
            const p = calendarCell(k, 0, 5);
            const at: flitz.platform.Incoming.Pointer = .{ .x = p[0], .y = p[1] };
            post.post(popup, .{ .pointer_move = at });
            post.post(popup, .{ .button = .{ .at = at, .button = .left, .down = false, .time_ms = 0 } });
        },
        .turn => {
            post.click(popup, calendarCell(k, 5, 0));
            post.click(popup, calendarCell(k, 3, 1));
            post.click(popup, calendarCell(k, 0, 5));
        },
        .outside => post.click(a.window, .{ -500, -500 }),
        .keys => {
            post.key(.right);
            post.key(.enter);
        },
        .escape => {
            post.key(.right);
            post.key(.escape);
        },
        .refused => {
            post.click(popup, calendarCell(k, 0, 5));
            post.key(.escape);
        },
        .close => a.window.hide(),
        .gone => a.input.group.widget.destroy(),
    }
}

const TimeTest = struct {
    s: Setup,
    window: *flitz.Window,
    t: *flitz.TimeInput,
    other: *flitz.Input,

    fn start(x: *TimeTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 100, "test");
        errdefer x.window.destroy();
        x.t = try .create(&x.window.group, .init(50, 10, 120, 24), "");
        x.t.group.widget.setCallback(countCall, null);
        x.other = try .create(&x.window.group, .init(50, 50, 120, 24), "");
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        calls = 0;
    }

    fn end(x: *TimeTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    /// The middle of a button.
    fn button(x: *TimeTest, up: bool) [2]i32 {
        const w = &x.t.group.widget;
        const p = flitz.ValueInput.places(w);
        const r = if (up) p.up else p.down;
        return .{ w.rect.x + r.x + @divTrunc(r.w, 2), w.rect.y + r.y + @divTrunc(r.h, 2) };
    }

    fn key(x: *TimeTest, k: flitz.event.Key) !void {
        try press(&x.s, x.window, k, "");
    }
};

test "a field for a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    _ = t.input.widget.takeFocus();
    // Each time that there is another one. Letters that are in no time are not taken.
    try typeText(&x.s, x.window, "18:3x0");
    try expectText("18:30", t.input.text());
    try expectEqual(timeOf("18:30"), t.value().?);
    try expectEqual(1, calls);
    try x.key(.backspace);
    try expectEqual(null, t.value());
    try expectEqual(2, calls);
    // Only when the user is done.
    t.group.widget.when = .{ .release = true };
    try typeText(&x.s, x.window, "5");
    try expectEqual(2, calls);
    try expect(x.other.widget.takeFocus());
    try expectEqual(3, calls);
    t.group.widget.when = .{ .changed = true };
    // Out of the limits it is none.
    t.maximum = timeOf("18:34");
    try expectEqual(null, t.value());
    t.maximum = timeOf("18:35");
    try expectEqual(timeOf("18:35"), t.value().?);
    t.minimum = timeOf("18:36");
    try expectEqual(null, t.value());
    t.minimum = null;
    t.maximum = null;

    flitz.Time.format = .hours_12;
    defer flitz.Time.format = .hours_24;
    t.shows_seconds = true;
    try t.setValue(timeOf("18:30:05"));
    try expectText("6:30:05 pm", t.input.text());
    try t.setValue(null);
    try expectText("", t.input.text());
    try expectEqual(3, calls);
}

test "the keys and the wheel in a field for a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const i = t.input;
    // Without the focus the wheel does nothing.
    try expect(x.other.widget.takeFocus());
    try t.setValue(timeOf("09:59"));
    try wheel(&x.s, x.window, 70, 22, -1);
    try expectEqual(timeOf("09:59"), t.value().?);
    _ = i.widget.takeFocus();
    // All of it is selected.
    i.select(5, 0);
    try x.key(.up);
    try expectText("10:00", i.text());
    try expectText("00", i.selected());
    try expectEqual(1, calls);
    try wheel(&x.s, x.window, 70, 22, 1);
    try expectText("09:59", i.text());
    try wheel(&x.s, x.window, 70, 22, -1);
    try expectText("10:00", i.text());
    // The part with the cursor, and it stays that one.
    i.select(1, 1);
    for (0..2) |_| try x.key(.down);
    try expectText("08:00", i.text());
    try expectText("08", i.selected());
    // Typing replaces it.
    try typeText(&x.s, x.window, "23");
    try expectText("23:00", i.text());
    // Around midnight.
    try x.key(.up);
    try expectText("00:00", i.text());
    try x.key(.down);
    try expectText("23:00", i.text());
    t.shows_seconds = true;
    try t.setValue(timeOf("23:59:59"));
    i.select(6, 6);
    try x.key(.up);
    try expectText("00:00:00", i.text());
    try expectText("00", i.selected());
    try expectEqual(8, i.cursor);
    t.shows_seconds = false;
    // Four digits have the same parts.
    for ([_]usize{ 1, 4 }, [_][]const u8{ "10:30", "09:31" }) |at, wanted| {
        try i.setText("0930");
        i.select(at, at);
        try x.key(.up);
        try expectText(wanted, i.text());
    }

    // Parts that are typed but not shown.
    for ([_][]const u8{ "09:30:15", "9:30 am" }, [_]usize{ 6, 5 }) |typed, at| for ([_]usize{ at, typed.len }) |cursor| {
        try i.setText(typed);
        i.select(cursor, cursor);
        try x.key(.up);
        try expectText("09:31", i.text());
    };

    flitz.Time.format = .hours_12;
    defer flitz.Time.format = .hours_24;
    // At the end the cursor says nothing.
    try t.setValue(timeOf("11:29"));
    try x.key(.up);
    try expectText("11:30 am", i.text());
    try expectText("30", i.selected());
    i.select(6, 6);
    try x.key(.up);
    try expectText("11:30 pm", i.text());
    try expectText("pm", i.selected());
    // The other half is not allowed.
    t.maximum = timeOf("23:45");
    t.minimum = timeOf("12:00");
    try x.key(.down);
    try expectText("11:30 pm", i.text());

    i.read_only = true;
    calls = 0;
    i.select(0, 0);
    try x.key(.down);
    try expectText("11:30 pm", i.text());
    try expectEqual(0, calls);
}

test "when a field for a time calls back" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const w = &t.group.widget;
    _ = t.input.widget.takeFocus();
    // The keys and the wheel are done at once, and also tell about what was typed.
    w.when = .{ .release = true };
    try typeText(&x.s, x.window, "09:30");
    try expectEqual(0, calls);
    try x.key(.up);
    try expectEqual(1, calls);
    try wheel(&x.s, x.window, 70, 22, -1);
    try expectEqual(2, calls);
    try expect(x.other.widget.takeFocus());
    try expectEqual(2, calls);
    // Only with the enter key, and once.
    w.when = .{ .enter_key = true };
    _ = t.input.widget.takeFocus();
    try x.key(.up);
    try expectEqual(2, calls);
    for (0..2) |_| {
        try x.key(.enter);
        try expectEqual(3, calls);
        try expectText("09:33", t.input.selected());
    }
    // The shortcut of the label selects it.
    w.label = "&At:";
    try expect(x.other.widget.takeFocus());
    t.input.select(0, 0);
    try hold(&x.s, x.window, .char('a'), .{ .alt = true });
    try expect(t.input.widget.isFocused());
    try expectText("09:33", t.input.selected());
}

test "steps of some minutes, and limits of a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const i = t.input;
    _ = i.widget.takeFocus();
    t.minutes = 15;
    // To the next multiple, and from the last one to midnight.
    for ([_][3][]const u8{
        .{ "09:07", "09:15", "09:00" }, .{ "09:15", "09:30", "09:00" },
        .{ "23:50", "00:00", "23:45" }, .{ "00:00", "00:15", "23:45" },
        .{ "00:05", "00:15", "00:00" },
    }) |v| for ([_]flitz.event.Key{ .up, .down }, v[1..]) |k, wanted| {
        errdefer std.debug.print("{s} {any}\n", .{ v[0], k });
        try t.setValue(timeOf(v[0]));
        try x.key(k);
        try expectText(wanted, i.text());
    };
    // These begin again at midnight.
    t.minutes = 50;
    try t.setValue(timeOf("23:20"));
    try x.key(.up);
    try expectText("00:00", i.text());
    try x.key(.down);
    try expectText("23:20", i.text());
    t.minutes = 15;
    // It stops at the limits, and does not call back there.
    t.minimum = timeOf("08:10");
    t.maximum = timeOf("17:50");
    for ([_][3][]const u8{
        .{ "17:40", "17:45", "17:30" }, .{ "17:45", "17:50", "17:30" }, .{ "08:15", "08:30", "08:10" },
        .{ "23:55", "17:50", "17:50" }, .{ "00:00", "08:10", "08:10" },
    }) |v| for ([_]flitz.event.Key{ .up, .down }, v[1..]) |k, wanted| {
        errdefer std.debug.print("{s} {any}\n", .{ v[0], k });
        try t.setValue(timeOf(v[0]));
        try x.key(k);
        try expectText(wanted, i.text());
        calls = 0;
        if (std.mem.eql(u8, wanted, "17:50") and k == .up) {
            try x.key(k);
            try expectEqual(0, calls);
        }
    };
    // With one limit it does not go around midnight either.
    t.minimum = null;
    t.maximum = timeOf("23:50");
    try t.setValue(timeOf("00:00"));
    try x.key(.down);
    try expectText("00:00", i.text());
    t.maximum = null;
    // An empty one begins with now.
    try t.setValue(null);
    try x.key(.down);
    try expectEqual(0, t.value().?.minute % 15);
}

test "the buttons of a field for a time" {
    var x: TimeTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const w = &t.group.widget;
    try t.setValue(timeOf("09:30"));
    const up = x.button(true);
    const down = x.button(false);
    try mouse(&x.s, x.window, up[0], up[1], true);
    try expectText("09:31", t.input.text());
    // It goes on while it is held.
    for (0..3) |_| _ = w.handle(.timeout);
    try expectText("09:34", t.input.text());
    try expectEqual(4, calls);
    // To the other one, and to none.
    try moveTo(&x.s, x.window, down[0], down[1]);
    try expectText("09:33", t.input.text());
    try moveTo(&x.s, x.window, 5, 90);
    _ = w.handle(.timeout);
    try expectText("09:33", t.input.text());
    try mouse(&x.s, x.window, 5, 90, false);
    try expectEqual(5, calls);

    // Once at the end, and not if it is the same again.
    w.when = .{ .release = true };
    calls = 0;
    try mouse(&x.s, x.window, up[0], up[1], true);
    _ = w.handle(.timeout);
    try expectEqual(0, calls);
    try mouse(&x.s, x.window, up[0], up[1], false);
    try expectText("09:35", t.input.text());
    try expectEqual(1, calls);
    try mouse(&x.s, x.window, up[0], up[1], true);
    try moveTo(&x.s, x.window, down[0], down[1]);
    try mouse(&x.s, x.window, down[0], down[1], false);
    try expectText("09:35", t.input.text());
    try expectEqual(1, calls);
}

test "a field for a date" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const d: *flitz.DateInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    d.group.widget.setCallback(countCall, null);
    const other: *flitz.Input = try .create(&window.group, .init(50, 50, 120, 24), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = d.input.widget.takeFocus();
    calls = 0;
    // Each time that there is another one.
    for ("2026-12-x24") |c| try press(&s, window, @fromBackingInt(@as(u32, c)), &.{c});
    try expectText("2026-12-24", d.input.text());
    try expectEqual(day(2026, 12, 24), d.value().?);
    try expectEqual(2, calls);
    try press(&s, window, .backspace, "");
    try press(&s, window, .backspace, "");
    try expectEqual(null, d.value());
    try expectEqual(4, calls);
    // Only when the user is done.
    d.group.widget.when = .{ .release = true };
    for ("24") |c| try press(&s, window, @fromBackingInt(@as(u32, c)), &.{c});
    try expectEqual(4, calls);
    try expect(other.widget.takeFocus());
    try expectEqual(5, calls);
    d.group.widget.when = .{ .changed = true };
    // Out of the limits it is none.
    d.limits.maximum = day(2026, 12, 23);
    try expectEqual(null, d.value());
    d.limits = .{};
    flitz.Date.format = .day_first;
    defer flitz.Date.format = .iso;
    try d.setValue(day(2026, 12, 24));
    try expectText("24.12.2026", d.input.text());
    try expectEqual(5, calls);
    try d.setValue(null);
    try expectText("", d.input.text());

    inline for (.{ .click, .hold, .turn, .keys, .escape, .outside, .refused, .close, .gone }) |how| {
        errdefer std.debug.print("{s}\n", .{@tagName(how)});
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        // The first day of its week is the 21st, and with the next month the 18th of January.
        try d.setValue(day(2026, 12, 24));
        d.limits = if (how == .refused) .{ .minimum = day(2026, 12, 22) } else .{};
        date_asked = .{ .s = &s, .window = window, .input = d, .how = how, .seen = false };
        calls = 0;
        try app.addTimeout(0, .{ .function = answerDate });
        if (how == .keys) {
            _ = d.input.widget.takeFocus();
            try press(&s, window, .down, "");
        } else {
            app.current.is_click = false;
            try mouse(&s, window, 160, 22, true);
            if (how != .hold and how != .gone and how != .click) try mouse(&s, window, 160, 22, false);
        }
        try expect(date_asked.seen);
        try expect(!s.headless.grabbed);
        try expectEqual(null, app.modal());
        if (how == .gone) break;
        const wanted = switch (@as(@TypeOf(date_asked.how), how)) {
            .click, .hold => day(2026, 12, 21),
            .turn => day(2027, 1, 18),
            .keys => day(2026, 12, 25),
            else => day(2026, 12, 24),
        };
        try expectEqual(wanted, d.value().?);
        try expectEqual(@as(u32, if (wanted.eql(day(2026, 12, 24))) 0 else 1), calls);
        try expectEqual(@as(usize, if (how == .close) 0 else 1), app.windows.items.len);
    }
    try app.check();
}

const PeriodStep = union(enum) { down: [2]i32, move: [2]i32, up: [2]i32, click: [2]i32, key: flitz.event.Key, shift: flitz.event.Key, outside };
var period_asked: struct { s: *Setup, window: *flitz.Window, steps: []const PeriodStep, late: bool } = undefined;

/// All cells are those of the calendar that opened.
fn answerPeriod(_: ?*anyopaque) void {
    const a = &period_asked;
    const popup = app.windows.items[0];
    std.debug.assert(popup.kind == .popup);
    const k: *flitz.Calendar = @alignCast(@fieldParentPtr("widget", popup.group.children.items[0]));
    for (a.steps) |step| {
        const cell = switch (step) {
            .down, .move, .up, .click => |c| calendarCell(k, c[0], c[1]),
            .outside => [2]i32{ -500, -500 },
            .key, .shift => |key| {
                a.s.headless.post(a.window, .{ .key = .{ .key = key, .down = true, .modifiers = .{ .shift = step == .shift } } }) catch unreachable;
                continue;
            },
        };
        const at: flitz.platform.Incoming.Pointer = .{ .x = cell[0], .y = cell[1] };
        a.s.headless.post(popup, .{ .pointer_move = at }) catch unreachable;
        for ([_]bool{ true, false }) |down| {
            if (step == .move or (step == .down and !down) or (step == .up and down)) continue;
            a.s.headless.post(popup, .{ .button = .{ .at = at, .button = .left, .down = down, .time_ms = 0 } }) catch unreachable;
        }
    }
    // It should be closed by then.
    app.addTimeout(0.2, .{ .function = giveUp }) catch unreachable;
}
fn giveUp(_: ?*anyopaque) void {
    period_asked.late = true;
    app.exitModal();
}

test "a field for a period" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const d: *flitz.DateInput = try .createPeriod(&window.group, .init(50, 10, 200, 24), "");
    d.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = d.input.widget.takeFocus();
    calls = 0;
    // One date is a period, too. Then there is none until the second one is complete.
    try typeText(&s, window, "2026-12-24");
    try expectEqual(1, d.period().?.days());
    // Also with the first digit of the day.
    try expectEqual(2, calls);
    try typeText(&s, window, " - 2027-01-");
    try expectEqual(null, d.period());
    try expectEqual(3, calls);
    try typeText(&s, window, "03");
    try expectEqual(flitz.Date.Period.init(day(2026, 12, 24), day(2027, 1, 3)), d.period().?);
    try expectEqual(day(2026, 12, 24), d.value().?);
    calls = 0;
    // The ends are Thursday and Sunday.
    const Own = struct {
        fn isWorkday(_: ?*anyopaque, date: flitz.Date) bool {
            return date.weekday() != .saturday and date.weekday() != .sunday;
        }
    };
    d.limits.accepts = Own.isWorkday;
    try expectEqual(null, d.period());
    try d.setPeriod(.init(day(2027, 1, 4), day(2026, 12, 24)));
    try expectText("2026-12-24 - 2027-01-04", d.input.text());
    try expectEqual(12, d.period().?.days());
    d.crosses = false;
    try expectEqual(null, d.period());
    d.crosses = true;
    d.limits = .{ .maximum = day(2027, 1, 3) };
    try expectEqual(null, d.period());
    d.limits = .{ .minimum = day(2026, 12, 25) };
    try expectEqual(null, d.period());
    d.limits = .{};
    try d.setValue(day(2026, 12, 24));
    try expectText("2026-12-24", d.input.text());
    try d.setPeriod(null);
    try expectText("", d.input.text());
    try expectEqual(0, calls);
    // Room for the longest one.
    try d.setPeriod(.init(day(2026, 12, 24), day(2027, 1, 4)));
    const size = try d.group.widget.measure();
    d.group.widget.resize(.init(10, 10, size.w, size.h));
    try app.check();
    const text = try flitz.label.measureWith(d.input.widget.style.get(.text_font), d.input.widget.style.get(.text_size), d.input.text(), 0, .{ .raw_label = true });
    try expect(text.w < d.input.widget.rect.w);
    d.group.widget.resize(.init(50, 10, 200, 24));

    // In December 2026 the row 3 begins with the 7th, and in January the row 2 with the 28th.
    const old: flitz.Date.Period = .init(day(2026, 12, 15), day(2026, 12, 17));
    const Case = struct { []const PeriodStep, ?flitz.Date.Period };
    const cases = [_]Case{
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 4, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        .{ &.{ .{ .click = .{ 4, 3 } }, .{ .click = .{ 1, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 1, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 8)) },
        .{ &.{ .{ .down = .{ 1, 3 } }, .{ .move = .{ 2, 3 } }, .{ .up = .{ 4, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        // The month, a day of the week and the edge choose nothing.
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 5, 0 } }, .{ .click = .{ 2, 1 } }, .{ .click = .{ 1, 3 } } }, .init(day(2026, 12, 8), day(2027, 1, 5)) },
        .{ &.{ .{ .shift = .right }, .{ .shift = .down }, .{ .key = .enter } }, .init(day(2026, 12, 15), day(2026, 12, 25)) },
        .{ &.{ .{ .key = .right }, .{ .key = .enter } }, .init(day(2026, 12, 18), day(2026, 12, 18)) },
        // The escape key only ends the dragging, and what was clicked before that still counts.
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .down = .{ 2, 3 } }, .{ .move = .{ 3, 3 } }, .{ .key = .escape }, .{ .up = .{ 3, 3 } }, .{ .click = .{ 4, 3 } } }, .init(day(2026, 12, 8), day(2026, 12, 11)) },
        .{ &.{.{ .key = .escape }}, null },
        .{ &.{ .{ .click = .{ 1, 3 } }, .{ .key = .escape } }, null },
        .{ &.{ .{ .click = .{ 1, 3 } }, .outside }, null },
    };
    for (cases, 0..) |case, i| {
        errdefer std.debug.print("case {d}\n", .{i});
        try d.setPeriod(old);
        calls = 0;
        period_asked = .{ .s = &s, .window = window, .steps = case[0], .late = false };
        try app.addTimeout(0, .{ .function = answerPeriod });
        try press(&s, window, .down, "");
        app.removeTimeout(.{ .function = giveUp });
        try expect(!period_asked.late and !s.headless.grabbed);
        try expectEqual(case[1] orelse old, d.period().?);
        try expectEqual(@as(@TypeOf(calls), if (case[1] == null) 0 else 1), calls);
        try app.check();
    }
    // The enter key does not take one that is not allowed.
    d.crosses = false;
    d.limits.accepts = Own.isWorkday;
    // It would be written in another way.
    try d.input.setText("2026-12-11 2026-12-14");
    try expectEqual(null, d.period());
    period_asked = .{ .s = &s, .window = window, .steps = &.{.{ .key = .enter }}, .late = false };
    try app.addTimeout(0, .{ .function = answerPeriod });
    try press(&s, window, .down, "");
    app.removeTimeout(.{ .function = giveUp });
    try expectText("2026-12-11 2026-12-14", d.input.text());
    try expect(!period_asked.late);
    // It stops before the weekend.
    period_asked.steps = &.{ .{ .click = .{ 1, 3 } }, .{ .click = .{ 1, 4 } } };
    try app.addTimeout(0, .{ .function = answerPeriod });
    try press(&s, window, .down, "");
    app.removeTimeout(.{ .function = giveUp });
    try expectText("2026-12-08 - 2026-12-11", d.input.text());
    d.limits = .{};

    // With the button that opened it still down, letting it go over a day makes that the first one.
    try d.setPeriod(old);
    period_asked = .{ .s = &s, .window = window, .steps = &.{ .{ .move = .{ 0, 3 } }, .{ .up = .{ 1, 3 } }, .{ .click = .{ 4, 3 } } }, .late = false };
    try app.addTimeout(0, .{ .function = answerPeriod });
    app.current.is_click = false;
    try mouse(&s, window, 240, 22, true);
    app.removeTimeout(.{ .function = giveUp });
    try expect(!period_asked.late);
    try expectText("2026-12-08 - 2026-12-11", d.input.text());
}

test "asking for a color of the color map" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .create(&window.group, .init(0, 0, 80, 25), "");
    asked = .{ .s = &s, .window = window, .how = .click, .seen = false };
    inline for (.{ .click, .escape, .keys, .outside, .close }) |how| {
        try window.show();
        try app.check();
        asked.how = how;
        asked.seen = false;
        try app.addTimeout(0, .{ .function = answerColors });
        const got = try flitz.ColorMap.ask(&b.widget, .red);
        try expect(asked.seen);
        const wanted: ?u32 = switch (@as(@TypeOf(asked.how), how)) {
            .click => 1,
            .keys => @backingInt(flitz.Color.red) + 1,
            else => null,
        };
        try expectEqual(wanted, if (got) |c| @backingInt(c) else null);
        try expect(!s.headless.grabbed);
        try expectEqual(null, app.modal());
        try expectEqual(@as(usize, if (how == .close) 0 else 1), app.windows.items.len);
    }
}

test "pictures that depend on the state, and tiles" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 60, "test");
    defer window.destroy();
    var pixels: [3][4 * 4 * 4]u8 = undefined;
    for (&pixels, [_][3]u8{ .{ 255, 0, 0 }, .{ 0, 255, 0 }, .{ 0, 0, 255 } }) |*p, color|
        for (0..16) |i| {
            p[4 * i ..][0..4].* = color ++ [1]u8{255};
        };
    var images: [3]flitz.ImageSymbol = undefined;
    for (&images, &pixels) |*i, *p| i.* = .{ .image = .{ .width = 4, .height = 4, .rgba = p } };
    const picture: flitz.StateImage = .init(&images[0].symbol, &.{
        .{ .flags = .{ .state = true }, .symbol = &images[1].symbol },
        .{ .flags = .{ .inactive_r = true }, .symbol = &images[2].symbol },
    });
    try expect(picture.current(.{}) == &images[0].symbol);
    try expect(picture.current(.{ .state = true, .focused = true }) == &images[1].symbol);
    try expect(picture.current(.{ .state = true, .inactive_r = true }) == &images[2].symbol);
    try expectEqual(4, picture.symbol.measure(.{ .w = 0, .h = 0 }).w);

    const b: *flitz.Button = try .create(&window.group, .init(0, 0, 40, 40), "");
    b.widget.type = .toggle;
    b.widget.image = &picture.symbol;
    const tiles: flitz.TiledImage = .init(&images[0].symbol);
    const area: *flitz.Widget = try .create(&window.group, .init(50, 10, 30, 30), "");
    try area.setStyle(.box, &tiles.symbol);
    try window.show();
    try app.check();
    try expectEqual(0xff0000, window.surface.at(20, 20));
    _ = b.widget.setState(true);
    try app.check();
    try expectEqual(0x00ff00, window.surface.at(20, 20));
    b.widget.deactivate();
    try app.check();
    try expectEqual(0x0000ff, window.surface.at(20, 20));
    // Up to the edges, and not over them.
    for ([_][2]u32{ .{ 50, 10 }, .{ 79, 39 }, .{ 65, 25 } }) |p| try expectEqual(0xff0000, window.surface.at(p[0], p[1]));
    for ([_][2]u32{ .{ 49, 10 }, .{ 80, 39 }, .{ 65, 40 } }) |p| try expectEqual(0xe0e0e0, window.surface.at(p[0], p[1]));
}

test "shadow, round and diamond boxes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(100, 60, "test");
    defer window.destroy();
    const w: *flitz.Widget = try .create(&window.group, .init(10, 10, 41, 41), "");
    try w.setStyle(.color, .yellow);
    try window.show();
    const Case = struct { box: *const flitz.Symbol, corner: bool, edge: bool };
    const boxes = flitz.boxes;
    for ([_]Case{
        .{ .box = &boxes.shadow.symbol, .corner = true, .edge = true },
        .{ .box = &boxes.rounded.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.rounded_shadow.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.rounded_flat.symbol, .corner = false, .edge = false },
        .{ .box = &boxes.diamond_up.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.diamond_down.symbol, .corner = false, .edge = true },
        .{ .box = &boxes.oval.symbol, .corner = false, .edge = true },
    }, 0..) |case, number| {
        try w.setStyle(.box, case.box);
        w.redraw();
        for ([_]u32{ 41, 40, 9, 5, 2, 1 }) |size| {
            w.resize(.init(10, 10, @intCast(size), @intCast(size)));
            window.widget().redraw();
            try app.check();
            // Nothing outside.
            for (0..60) |y| for (0..60) |x| {
                if (10 <= x and 10 <= y and x < 10 + size and y < 10 + size) continue;
                if (window.surface.at(@intCast(x), @intCast(y)) == 0xe0e0e0) continue;
                std.debug.print("box {d} with size {d} draws at {d}, {d}\n", .{ number, size, x, y });
                return error.TestUnexpectedResult;
            };
        }
        w.resize(.init(10, 10, 41, 41));
        window.widget().redraw();
        try app.check();
        try expectEqual(flitz.Color.yellow.pixel(), window.surface.at(30, 30));
        try expectEqual(case.corner, window.surface.at(10, 10) != 0xe0e0e0);
        try expectEqual(case.edge, window.surface.at(30, 10) != flitz.Color.yellow.pixel());
    }
}

test "the title of a context menu" {
    var m: MenuTest = undefined;
    try m.start(.context);
    defer m.end();
    m.menu.widget().setLabel("Choose:");
    title_test = .{ .m = &m };
    try app.addTimeout(0, .{ .function = lookAtTitle });
    const at: flitz.platform.Incoming.Pointer = .{ .x = 100, .y = 100 };
    try m.post(.{ .button = .{ .at = at, .button = .right, .down = true, .time_ms = 0 } });
    try app.check();
    m.menu.widget().setLabel("");
    title_test.with = title_test.height;
    try app.addTimeout(0, .{ .function = lookAtTitle });
    try m.post(.{ .button = .{ .at = at, .button = .right, .down = true, .time_ms = 0 } });
    try app.check();
    try expect(title_test.height + 14 < title_test.with);
}

var title_test: struct { m: *MenuTest, height: i32 = 0, with: i32 = 0 } = undefined;
fn lookAtTitle(_: ?*anyopaque) void {
    title_test.height = app.windows.items[0].widget().rect.h;
    title_test.m.key(.escape, .{}) catch unreachable;
}

// Drag and drop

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

fn carry(s: *Setup, window: *flitz.Window, from: [2]i32, to: [2]i32, modifiers: flitz.event.Modifiers) !void {
    try mouse(s, window, from[0], from[1], true);
    try moveTo(s, window, from[0] + 9, from[1]);
    try s.headless.post(window, .{ .pointer_move = .{ .x = to[0], .y = to[1], .modifiers = modifiers } });
    try s.headless.post(window, .{ .button = .{
        .at = .{ .x = to[0], .y = to[1], .modifiers = modifiers },
        .button = .left,
        .down = false,
        .time_ms = 0,
    } });
    try app.check();
    // Such that the next push is no double click.
    app.current.is_click = false;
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
        calls = 0;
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
    try expectEqual(1, calls);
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
    try expectEqual(0, calls);

    try t.drag(b, 1, .{});
    try testing.expectEqualStrings("one two three", a.text());
    try testing.expectEqualStrings("atwobc", b.text());
    try expect(b.widget.isFocused());
    try expectEqual(null, b.drop_at);
    try expectEqual(1, calls);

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
        calls = 0;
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
        try expectEqual(0, calls);
        // A double click works as before.
        app.current.is_click = false;
        const first = rowPlace(f, 2);
        for (0..2) |_| try s.headless.click(window, first[0], first[1]);
        try app.check();
        try expectEqual(1, calls);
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
    calls = 0;
    try carry(&s, window, .{ 50, 30 }, .{ 50, 130 }, .{});
    try expectText("b", field.text());
    try expectEqual(1, calls);
    // With nothing to drag it goes on selecting.
    has = false;
    try carry(&s, window, .{ 50, 30 }, .{ 50, 50 }, .{});
    try expectText("c", try currentLabel(b));
    try expectText("b", field.text());
    try expectEqual(2, calls);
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
    calls = 0;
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
    try expectEqual(1, calls);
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
        calls = 0;
        try expect(app.dropped(window, 100, 40, .{ .files = &.{ "/new/name", "/b" } }));
        try testing.expectEqualStrings("/new/name", f.text());
        try expectEqual(1, calls);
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

test "tapping alt opens and closes the menu bar" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    const input: *flitz.Input = try .create(&m.window.group, .init(0, 50, 100, 24), "");
    try app.check();
    try expect(input.widget.takeFocus());
    const alt: flitz.event.Modifiers = .{ .alt = true };
    const up: flitz.platform.Incoming = .{ .key = .{ .key = .left_alt, .down = false, .modifiers = alt } };
    // Something in between, so it is not a tap.
    const between = [_]flitz.platform.Incoming{
        .{ .key = .{ .key = .char('x'), .down = true, .modifiers = alt } },
        .{ .button = .{ .at = .{ .x = 200, .y = 150 }, .button = .left, .down = true, .time_ms = 0 } },
        .{ .wheel = .{ .at = .{ .x = 200, .y = 150 }, .dx = 0, .dy = 1 } },
        .pointer_leave,
        .focus_out,
    };
    for (between) |incoming| {
        try m.key(.left_alt, .{});
        try m.post(incoming);
        if (incoming == .button) try m.post(.{ .button = .{ .at = .{ .x = 200, .y = 150 }, .button = .left, .down = false, .time_ms = 0 } });
        try m.post(up);
        try app.check();
        try expectEqual(1, app.windows.items.len);
        try expect(!m.s.headless.grabbed);
    }
    try m.post(.focus_in);
    // With another modifier, and only released here.
    try m.key(.left_alt, ctrl);
    try m.post(up);
    try m.post(up);
    // Alt+E opens it, and that is all.
    try m.key(.left_alt, .{});
    try m.key(.char('e'), alt);
    try m.post(up);
    try m.key(.down, .{});
    try m.key(.down, .{});
    try m.key(.enter, .{});
    try app.check();
    try expectEqual(1, calls);
    try expect(m.wrap.flags.state);
    // A tap, then with the arrow keys.
    try m.key(.left_alt, .{});
    try m.post(up);
    try m.key(.down, .{});
    try m.key(.enter, .{});
    try app.check();
    try expectEqual(2, calls);
    try expectEqual(m.open, m.menu.current().?);
    try expectEqual(&input.widget, app.focus().?);
    // The second tap closes it, or nothing would end the menu here.
    for (0..2) |_| {
        try m.key(.left_alt, .{});
        try m.post(up);
    }
    try app.check();
    try expectEqual(2, calls);
    try expectEqual(1, app.windows.items.len);
}

/// Looks at the tooltip while a menu is open, and closes the menu.
const HintCheck = struct {
    m: *MenuTest,
    step: usize = 0,
    seen: [4]?[]const u8 = @splat(null),
    below: bool = false,
    failed: bool = false,

    fn run(data: ?*anyopaque) void {
        const h: *HintCheck = @ptrCast(@alignCast(data.?));
        h.next() catch {
            h.failed = true;
            flitz.Popup.active.?.cancel();
        };
    }
    fn next(h: *HintCheck) !void {
        if (0 < h.step) h.seen[h.step - 1] = tipText();
        if (h.step == 1) if (flitz.Tooltip.shown()) |tip| {
            h.below = h.m.window.widget().rect.y + 24 + 20 <= tip.widget().rect.y;
        };
        const x = h.m.menu.barItem(0).x + 10;
        switch (h.step) {
            0 => try h.m.mouse(x, 24 + 8, null),
            1 => try h.m.mouse(x, 24 + 30, null),
            2 => try h.m.mouse(x + 1, 24 + 8, null),
            3 => try h.m.mouse(250, 190, null),
            else => return h.m.key(.escape, .{}),
        }
        h.step += 1;
        try app.addTimeout(0.02, .{ .function = run, .data = h });
    }
};

test "tooltips in an open menu" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    m.open.tooltip = "opens a file";
    var h: HintCheck = .{ .m = &m };
    try app.addTimeout(0.01, .{ .function = HintCheck.run, .data = &h });
    try m.s.headless.click(m.window, m.menu.barItem(0).x + 5, 10);
    try app.check();
    while (app.modal() != null) try app.wait(0.05);
    try expect(!h.failed);
    try expectText("opens a file", h.seen[0].?);
    try expect(h.below);
    try expectEqual(null, h.seen[1]);
    try expect(h.seen[2] != null);
    try expectEqual(null, h.seen[3]);
    try expectEqual(null, flitz.Tooltip.shown());
    try expectEqual(1, app.windows.items.len);
}

test "dragging a scroll group with alt" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const outer: *flitz.ScrollGroup = try .create(&window.group, .init(0, 0, 200, 100), "");
    // This has nothing to scroll itself.
    const inner: *flitz.ScrollGroup = try .create(outer.content, .init(0, 0, 150, 300), "");
    const button: *flitz.Button = try .create(inner.content, .init(0, 0, 50, 20), "a");
    button.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    const Drag = struct {
        fn go(setup: *Setup, win: *flitz.Window, m: flitz.event.Modifiers, x: i32, y: i32, to_y: i32) !void {
            try setup.headless.post(win, .{ .button = .{ .at = .{ .x = x, .y = y, .modifiers = m }, .button = .left, .down = true, .time_ms = 0 } });
            try setup.headless.post(win, .{ .pointer_move = .{ .x = x, .y = to_y, .modifiers = m } });
            try app.check();
        }
        fn end(setup: *Setup, win: *flitz.Window, x: i32, y: i32) !void {
            try setup.headless.post(win, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = false, .time_ms = 0 } });
            try app.check();
        }
    };
    const alt: flitz.event.Modifiers = .{ .alt = true };
    try Drag.go(&s, window, .{}, 100, 80, 50);
    try Drag.end(&s, window, 100, 50);
    try expectEqual(0, outer.area.y);
    try Drag.go(&s, window, alt, 100, 80, 50);
    try expectEqual(30, outer.area.y);
    try expectEqual(.move, outer.group.widget.cursor.?);
    // No further than there is something, and back to where it was held.
    try moveTo(&s, window, 100, -900);
    try expectEqual(200, outer.area.y);
    try moveTo(&s, window, 100, 70);
    try expectEqual(10, outer.area.y);
    try Drag.end(&s, window, 100, 70);
    try expectEqual(null, outer.group.widget.cursor);
    try moveTo(&s, window, 100, 20);
    try expectEqual(10, outer.area.y);
    // The button wants the click itself.
    try Drag.go(&s, window, alt, 10, 5, 6);
    try Drag.end(&s, window, 10, 6);
    try expectEqual(10, outer.area.y);
    try expectEqual(1, calls);
    // Hidden in the middle of it.
    try Drag.go(&s, window, alt, 100, 80, 60);
    try expectEqual(30, outer.area.y);
    outer.group.widget.hide();
    try expectEqual(null, outer.group.widget.cursor);
    outer.group.widget.show();
    try Drag.end(&s, window, 100, 60);
    outer.drag_scrolls = false;
    try Drag.go(&s, window, alt, 100, 80, 60);
    try expectEqual(30, outer.area.y);
}

test "icons for kinds of files" {
    const I = flitz.FileIcon;
    try expectEqual(&I.picture, I.find("Photo.JPG", false));
    try expectEqual(&I.archive, I.find("a.tar.gz", false));
    try expectEqual(&I.sound, I.find("a.ogg", false));
    try expectEqual(&I.film, I.find("a.webm", false));
    try expectEqual(&I.page, I.find("png", false));
    try expectEqual(&I.folder, I.find("pictures.png", true));
    defer I.own = &.{};
    I.own = &.{ .{ .pattern = "*.png", .symbol = &I.film }, .{ .pattern = ".git", .symbol = &I.archive, .directory = true } };
    try expectEqual(&I.film, I.find("a.png", false));
    try expectEqual(&I.picture, I.find("a.gif", false));
    try expectEqual(&I.archive, I.find(".git", true));
    try expectEqual(&I.page, I.find(".git", false));
    try expectEqual(14, I.film.measure(.{ .w = 0, .h = 0 }).w);
}

const scales = [_]f32{ 1, 1.1, 1.25, 4.0 / 3.0, 1.5, 1.75, 2, 2.6, 3 };

test "units and pixels: there and back" {
    for (scales) |scale| {
        const u: flitz.platform.Units = .{ .scale = scale };
        var v: i32 = -50;
        while (v < 3000) : (v += 1) {
            try expectEqual(v, u.placeBack(u.place(v)));
            if (v < 0) continue;
            // Otherwise windows would grow by themselves.
            try expectEqual(v, u.lengthBack(u.length(v)));
            if (v == 0) continue;
            // All pixels of a window are drawn, also if the user gave it any size.
            try expect(v <= flitz.Surface.count(u.lengthBack(v), scale));
            try expect(u.length(v) <= flitz.Surface.count(v, scale));
        }
        // A pixel is within the unit that is drawn there.
        for (0..200) |i| {
            const n: i32 = @intCast(i);
            try expectEqual(n, u.pointBack(@floatFromInt(u.place(n) + @intFromBool(@round(@as(f32, @floatFromInt(n)) * scale) < @as(f32, @floatFromInt(n)) * scale))));
        }
        const r = u.areaBack(.init(7, 8, 13, 1));
        try expect(u.place(r.x) <= 7 and u.place(r.y) <= 8 and 20 <= u.place(r.right()) and 9 <= u.place(r.bottom()));
    }
}

test "canvas: neighbors touch at every scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for (scales) |scale| {
        var surface: flitz.Surface = .{ .scale = scale };
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, flitz.Surface.count(60, scale), flitz.Surface.count(9, scale));
        try expectEqual(scale, surface.scale);
        @memset(surface.pixels, 0x123456);
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        // In steps, as nested widgets do.
        try c.pushMatrix();
        for (0..60) |i| {
            c.color = if (i % 2 == 0) .white else .black;
            c.fillRect(.init(0, 0, 1, 9));
            c.translate(1, 0);
        }
        c.popMatrix();
        for (surface.pixels) |p| try expect(p == 0 or p == 0xffffff);
        // The same places without the steps.
        const copy = try testing.allocator.dupe(u32, surface.pixels);
        defer testing.allocator.free(copy);
        for (0..60) |i| {
            c.color = if (i % 2 == 0) .white else .black;
            c.fillRect(.init(@intCast(i), 0, 1, 9));
        }
        try testing.expectEqualSlices(u32, copy, surface.pixels);
        // A line covers its last unit, and so does a frame.
        c.color = .red;
        c.drawLine(0, 8, 59, 8);
        try expectEqual(0xff0000, surface.at(0, surface.height - 1));
        try expectEqual(0xff0000, surface.at(surface.width - 1, surface.height - 1));
        // Images reach the edges, too.
        c.drawImage(&@as([8 * 4]u8, @splat(255)), 8, 52, 0);
        try expectEqual(0xffffff, surface.at(surface.width - 1, 0));
    }
}

test "images on a surface with a scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var surface: flitz.Surface = .{ .scale = 2 };
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 8, 8);
    @memset(surface.pixels, 0xffffff);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    const red_and_clear = [_]u8{ 255, 0, 0, 255, 0, 255, 0, 0 };
    c.drawImage(&red_and_clear, 2, 0, 0);
    try expectEqual(0xff0000, surface.at(0, 0));
    try expectEqual(0xff0000, surface.at(0, 1));
    // Clear green leaves no green behind.
    try expectEqual(0xff, surface.at(1, 0) >> 16);
    try expectEqual(surface.at(1, 0) >> 8 & 0xff, surface.at(1, 0) & 0xff);
    try expectEqual(0xffffff, surface.at(3, 0));
    try expectEqual(0xffffff, surface.at(0, 2));
    // One with as many pixels as there are is copied.
    const four = [_]u8{ 1, 2, 3, 255, 4, 5, 6, 255, 7, 8, 9, 255, 10, 11, 12, 255 };
    c.drawImageIn(&four, 2, .init(1, 1, 1, 1));
    try expectEqual(0x010203, surface.at(2, 2));
    try expectEqual(0x0a0b0c, surface.at(3, 3));
    var symbol: flitz.ImageSymbol = .{ .image = .{ .width = 2, .height = 2, .rgba = @constCast(&four) }, .density = 2 };
    try expectEqual(1, symbol.symbol.measure(.{ .w = 0, .h = 0 }).w);
    try symbol.symbol.draw(&c, .init(2, 2, 1, 1));
    try expectEqual(0x040506, surface.at(5, 4));
    // A picture of the same scale is copied, another one stretched.
    var other: flitz.Surface = .{};
    defer other.deinit(testing.allocator);
    try other.resize(testing.allocator, 2, 2);
    @memset(other.pixels, 0x445566);
    c.drawSurface(&other, 2, 0);
    for ([_]u32{ 4, 7 }) |x| try expectEqual(0x445566, surface.at(x, 3));
    try expect(surface.at(4, 4) != 0x445566);
}

test "labels break where they were measured" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const text = "some words that need several lines, because there is little room for them";
    for (scales) |scale| for ([_]i32{ 50, 77, 100, 131 }) |width| {
        const flags: flitz.Flags = .{ .align_wrap = true, .align_left = true, .align_top = true, .align_inside = true };
        const size = try @import("label.zig").measureWith(.helvetica, 12, text, width, flags);
        var surface: flitz.Surface = .{ .scale = scale };
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, flitz.Surface.count(width + 30, scale), flitz.Surface.count(size.h + 30, scale));
        @memset(surface.pixels, 0xffffff);
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        c.font = .helvetica;
        c.size = 12;
        c.color = .black;
        try @import("label.zig").drawText(&c, text, .init(0, 0, width, size.h), flags);
        // The last line is there, and nothing below it.
        const u: flitz.platform.Units = .{ .scale = scale };
        var last: u32 = 0;
        var right: usize = 0;
        for (surface.pixels, 0..) |p, i| if (p != 0xffffff) {
            last = @intCast(i / surface.width);
            right = @max(right, i % surface.width);
        };
        try expect(right <= u.place(width));
        try expect(last <= u.place(size.h));
        try expect(u.place(size.h - 14) < last);
    };
}

test "a window with a scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.scale = 1.5;
    const window: *flitz.Window = try .create(101, 60, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 41, 25), "&Push");
    button.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    try expectEqual(152, window.surface.width);
    try expectEqual(90, window.surface.height);
    try expect(s.headless.presented.eql(.init(0, 0, 152, 90)));
    // Everything but the drawing is in units.
    try expect(window.widget().rect.eql(.init(window.widget().rect.x, window.widget().rect.y, 101, 60)));
    try s.headless.click(window, 50, 30);
    try app.check();
    try expectEqual(1, calls);
    try s.headless.click(window, 60, 40);
    try app.check();
    try expectEqual(1, calls);
    // Drawing only the button gives the same as drawing everything.
    button.widget.redraw();
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    // A part that was covered.
    try s.headless.post(window, .{ .expose = .init(1, 1, 1, 1) });
    try app.check();
    try expect(s.headless.presented.x <= 1 and 3 <= s.headless.presented.right() and s.headless.presented.w <= 3);
    // Another screen.
    const count = s.headless.present_count;
    s.headless.scale = 2;
    app.damaged = true;
    try app.check();
    try expectEqual(count + 1, s.headless.present_count);
    try expectEqual(202, window.surface.width);
    try expectEqual(101, window.widget().rect.w);
    // And then nothing more.
    app.damaged = true;
    try app.check();
    try expectEqual(count + 1, s.headless.present_count);
}

test "a shape and a terminal with a scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    s.headless.scale = 1.5;
    const window: *flitz.Window = try .create(100, 101, "test");
    defer window.destroy();
    const Half = struct {
        var drawn: u32 = 0;
        fn draw(c: *flitz.Canvas, size: flitz.Rectangle, _: ?*anyopaque) error{OutOfMemory}!void {
            drawn += 1;
            c.fillRect(.init(0, 0, @divTrunc(size.w, 2), size.h));
        }
    };
    Half.drawn = 0;
    window.setShape(.{ .draw = Half.draw });
    const a: *flitz.AnsiWidget = try .create(&window.group, .init(0, 0, 100, 101), "");
    // Before it is shown, in the final scale already.
    for (0..30) |_| try a.print("line\n");
    try window.show();
    try app.check();
    try app.check();
    try expectEqual(1, Half.drawn);
    const mask = s.headless.mask;
    try expectEqual(150, mask.width);
    try expectEqual(152, mask.height);
    try expect(mask.pixels[74] and !mask.pixels[75]);
    try expectEqual(1.5, a.picture.scale);
    // The size stays the same however often it is asked.
    const width = a.picture.width;
    const height = a.picture.height;
    for (0..5) |_| {
        try a.print("more\n");
        try app.check();
    }
    try expectEqual(width, a.picture.width);
    try expectEqual(height, a.picture.height);
    s.headless.scale = 2;
    app.damaged = true;
    try app.check();
    try expectEqual(2, a.picture.scale);
    try expectEqual(2, Half.drawn);
    var ink: usize = 0;
    for (a.picture.pixels) |p| ink += @intFromBool(p != a.widget.style.get(.color).pixel());
    try expect(100 < ink);
}

test "a nine patch with more pixels" {
    // Fixed 4, stretched 2, fixed 4, and the border.
    const n = 12;
    var rgba: [n * n * 4]u8 = @splat(255);
    for (0..n) |y| for (0..n) |x| {
        const on_border = x == 0 or y == 0 or x == n - 1 or y == n - 1;
        const fixed_x = x < 5 or 6 < x;
        const fixed_y = y < 5 or 6 < y;
        const value: u8 = if (!on_border) 200 else if ((x == 0 or x == n - 1) and !fixed_y or (y == 0 or y == n - 1) and !fixed_x) 100 else if (x == n - 1 and y == 0) 50 else 0;
        @memset(rgba[(y * n + x) * 4 ..][0..3], value);
    };
    var patch: flitz.NinePatch = try .init(testing.allocator, &rgba, n, n);
    defer patch.deinit();
    try expectEqual(4, patch.insets.left);
    patch.setDensity(2);
    try expectEqual(2, patch.insets.left);
    try expectEqual(2, patch.insets.bottom);
}

test "scrolling with a scale leaves the same as drawing everything" {
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(401, 303, "test");
        defer window.destroy();
        const g = &window.group;
        const b: *flitz.Browser = try .create(g, .init(3, 3, 150, 101), "");
        var name: [40]u8 = undefined;
        for (0..60) |i| _ = try b.add(try std.fmt.bufPrint(&name, "row number {d}", .{i}));
        const e: *flitz.TextDisplay = try .createEditor(g, .init(157, 3, 201, 101), "");
        for (0..60) |i| try e.insert(try std.fmt.bufPrint(&name, "line {d} of this text, which is long\n", .{i}));
        const scroll: *flitz.ScrollGroup = try .create(g, .init(3, 111, 151, 99), "");
        for (0..20) |i| _ = try flitz.Button.create(scroll.content, .init(1, @intCast(i * 27), 101, 25), "Button");
        const h: *flitz.HelpView = try .create(g, .init(157, 111, 201, 99), "");
        const part = "<p>Some <b>words</b> in a page that is long enough to be scrolled.</p><hr>";
        const page: [12][part.len]u8 = @splat(part.*);
        try h.setText(std.mem.sliceAsBytes(&page));
        const in: *flitz.Input = try .create(g, .init(3, 217, 151, 25), "");
        try in.setText("illicit fluffy text that is wider than this field, WWWW");
        try window.show();
        try app.check();
        for ([_]f32{ 1, 1, 0.37, 0.4, -1, 2, 0.11, -0.7, 3 }) |by| {
            for ([_][2]i32{ .{ 50, 50 }, .{ 200, 50 }, .{ 50, 150 }, .{ 200, 150 } }) |p| try wheel(&s, window, p[0], p[1], by);
            try app.check();
            const alone = try testing.allocator.dupe(u32, window.surface.pixels);
            defer testing.allocator.free(alone);
            window.widget().redraw();
            try app.check();
            try testing.expectEqualSlices(u32, alone, window.surface.pixels);
        }
    }
}

test "old lines of a terminal stay where they belong at every scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for (scales) |scale| {
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(120, 203, "test");
        defer window.destroy();
        const a: *flitz.AnsiWidget = try .create(&window.group, .init(0, 0, 120, 203), "");
        try window.show();
        try app.check();
        const start = a.y;
        try a.print("\n");
        const height = a.y - start;
        for (0..101) |i| try a.print(if (i % 2 == 0) "\x1b[41m    \x1b[0m\n" else "\x1b[42m    \x1b[0m\n");
        // From below, the last one is red.
        var y = a.y - height;
        var red = true;
        const u: flitz.platform.Units = .{ .scale = scale };
        while (height < y) : (y -= height) {
            const p = a.picture.at(@intCast(u.place(start + 5)), @intCast(@divTrunc(u.place(y) + u.place(y + height), 2)));
            try expectEqual(red, 0 < p >> 16);
            // Also close to the edges.
            for ([_]i32{ u.place(y) + 1, u.place(y + height) - 2 }) |edge| {
                try expectEqual(p, a.picture.at(@intCast(u.place(start + 5)), @intCast(edge)));
            }
            try expect(p != 0xffffff);
            red = !red;
        }
    }
}

test "browser rows with widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(420, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(10, 10, 400, 104), "");
    const plain = try b.add("text");
    const check: *flitz.Button = try .createCheck(b.items, .{}, "check");
    check.widget.setCallback(countCall, null);
    const line: *flitz.Group = try .create(b.items, .{}, "");
    const input: *flitz.Input = try .create(line, .{}, "Name:");
    const push: *flitz.Button = try .create(line, .{}, "Push");
    push.widget.setCallback(countCall, null);
    try line.setLayout(flitz.layout.row(&.{ flitz.layout.grow(input), flitz.layout.fixed(push) }), .{});
    const inner: *flitz.Submenu = try .create(b.items, "more");
    const deep: *flitz.Button = try .createCheck(&inner.group, .{}, "deep");
    for (0..20) |_| _ = try b.add("more text");
    calls = 0;
    try window.show();
    try app.check();
    // As high as they measure, and as wide as there is room.
    try expectEqual((try check.widget.measure()).h, check.widget.rect.h);
    try expectEqual((try line.widget.measure()).h, line.widget.rect.h);
    try expectEqual(b.area.view.w, b.area.content.w);
    try expectEqual(b.area.view.right(), check.widget.rect.right());
    try expect(push.widget.rect.right() <= line.widget.rect.w);
    // A group with a layout is no tree.
    try expect(!try b.setOpen(.init(&.{2}), true));

    const Place = struct {
        fn x(w: *const flitz.Widget) i32 {
            return w.rect.x + @divTrunc(w.rect.w, 2) + if (w.parent) |p| corner(&p.widget)[0] else 0;
        }
        fn y(w: *const flitz.Widget) i32 {
            return w.rect.y + @divTrunc(w.rect.h, 2) + if (w.parent) |p| corner(&p.widget)[1] else 0;
        }
        fn corner(start: *const flitz.Widget) [2]i32 {
            var at: [2]i32 = .{ 0, 0 };
            var w = start;
            while (w.parent) |p| : (w = &p.widget) {
                at[0] += w.rect.x;
                at[1] += w.rect.y;
            }
            return at;
        }
    };
    try s.headless.click(window, Place.x(&check.widget), Place.y(&check.widget));
    try app.check();
    try expectEqual(1, calls);
    try expect(check.widget.flags.state);
    try expect((try b.currentItem()).? == &check.widget);
    try s.headless.click(window, Place.x(&push.widget), Place.y(&push.widget));
    try app.check();
    try expectEqual(2, calls);
    try expect((try b.currentItem()).? == &line.widget);
    try expectEqual(2, b.find(&push.widget).?.indexes[0]);
    // Text goes where it was clicked.
    try s.headless.click(window, Place.x(&input.widget), Place.y(&input.widget));
    try s.headless.post(window, .{ .key = .{ .key = @fromBackingInt('a'), .down = true, .text = "a" } });
    try app.check();
    try expectText("a", input.text());
    // The arrow keys go to the next row and take the focus along.
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try app.check();
    try expect((try b.currentItem()).? == &check.widget);
    try expect(app.focus() == &check.widget);
    try s.headless.post(window, .{ .key = .{ .key = .up, .down = true } });
    try app.check();
    try expect((try b.currentItem()).? == plain);
    try expect(app.focus() == &b.group.widget);
    // Text can be dropped there.
    try expect(app.dragOver(window, Place.x(&input.widget), Place.y(&input.widget), .text));
    app.dragLeave();

    // In a tree, and gone when that closes.
    _ = try b.setOpen(.init(&.{3}), true);
    try b.reveal(.init(&.{ 3, 0 }));
    try app.check();
    try s.headless.click(window, Place.x(&deep.widget), Place.y(&deep.widget));
    try app.check();
    try expect(deep.widget.flags.state);
    try expect(deep.widget.takeFocus());
    _ = try b.setOpen(.init(&.{3}), false);
    try expect(app.focus() == &b.group.widget);
    try app.check();

    // What was scrolled away gets no clicks.
    const old_x = Place.x(&check.widget);
    const old_y = Place.y(&check.widget);
    try wheel(&s, window, 50, 50, 5);
    try app.check();
    const before = calls;
    try s.headless.click(window, old_x, old_y);
    try app.check();
    try expectEqual(before, calls);
    try wheel(&s, window, 50, 50, -50);
    try app.check();

    // More room for all when one needs more.
    const y = inner.group.widget.parent.?.find(&inner.group.widget).?;
    try expectEqual(3, y);
    const height = line.widget.rect.h;
    try push.widget.setStyle(.label_size, 30);
    push.widget.relayout();
    try app.check();
    try expect(height < line.widget.rect.h);
    try expectEqual(line.widget.rect.h, (try line.widget.measure()).h);
    // Drawing one changes nothing else.
    push.widget.redraw();
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    // Up and down stay in the column, and begin at the first widget.
    const second: *flitz.Group = try .create(b.items, .{}, "");
    const second_input: *flitz.Input = try .create(second, .{}, "");
    const second_push: *flitz.Button = try .create(second, .{}, "Push");
    try second.setLayout(flitz.layout.row(&.{ flitz.layout.grow(second_input), flitz.layout.fixed(second_push) }), .{});
    b.items.remove(&second.widget);
    try b.items.insert(&second.widget, 3);
    try app.check();
    const up: flitz.platform.Incoming = .{ .key = .{ .key = .up, .down = true } };
    const down: flitz.platform.Incoming = .{ .key = .{ .key = .down, .down = true } };
    b.setCurrent(.init(&.{2}));
    try expect(push.widget.takeFocus());
    try s.headless.post(window, down);
    try app.check();
    try expect(app.focus() == &second_push.widget);
    try s.headless.post(window, up);
    try app.check();
    try expect(app.focus() == &push.widget);
    b.setCurrent(.init(&.{4}));
    try expect(b.group.widget.takeFocus());
    app.setFocus(&b.group.widget);
    try s.headless.post(window, up);
    try app.check();
    try expect(app.focus() == &second_input.widget);
    second.widget.destroy();
    try app.check();
    // Rows may go away while they have the focus.
    try expect(input.widget.takeFocus());
    line.widget.destroy();
    try app.check();
    try expect((try b.item(.init(&.{2}))) == &inner.group.widget);
}

test "the state and the icon of a window" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var rgba: [3 * 2 * 4]u8 = @splat(255);
    const picture: flitz.png.Image = .{ .width = 3, .height = 2, .rgba = &rgba };
    var big: [4 * 4 * 4]u8 = @splat(255);
    const other: flitz.png.Image = .{ .width = 4, .height = 4, .rgba = &big };
    flitz.Window.default_icon = &picture;
    defer flitz.Window.default_icon = null;
    const window: *flitz.Window = try .create(100, 50, "test");
    defer window.destroy();
    window.setState(.maximized);
    try window.show();
    try expectEqual(.maximized, s.headless.state);
    try expect(s.headless.icon_size.eql(.sized(3, 2)));
    try window.setIcon(&other);
    try expect(s.headless.icon_size.eql(.sized(4, 4)));
    // It is only true when the system says so.
    window.setState(.fullscreen);
    try expectEqual(.fullscreen, s.headless.state);
    try expectEqual(.maximized, window.state);
    try s.headless.post(window, .{ .state = .fullscreen });
    try s.headless.post(window, .{ .rect = .init(0, 0, 640, 480) });
    try app.check();
    try expectEqual(.fullscreen, window.state);
    try expectEqual(640, window.surface.width);
    // One inside of another has none.
    const inside: *flitz.Window = try .createInside(&window.group, .init(0, 0, 20, 20), "");
    inside.setState(.minimized);
    try expectEqual(.normal, inside.state);
}

test "preferences: what is saved comes back" {
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(base);
    const path = try std.fs.path.join(gpa, &.{ base, "new/dir/app.prefs" });
    defer gpa.free(path);
    const Mode = enum { slow, fast };
    var every: [256]u8 = undefined;
    for (&every, 0..) |*c, i| c.* = @intCast(i);
    const long = "a line that is so long that it has to be written in several pieces, \\ and \r\n with \xc3\xa4\xc3\xb6\xc3\xbc\x01\x7f in it, and more of it, and more of it, and even more of it, until the end";
    {
        var p: flitz.Preferences = try .openFile(gpa, io, path, "example.org", "app");
        defer p.deinit();
        try p.root.set("count", 42);
        try p.root.set("size", @as(f64, 0.1));
        try p.root.set("large", @as(f64, 1.5e300));
        try p.root.set("on", true);
        const inner = try p.root.group("tools/brush");
        try expect(inner == p.root.findGroup("tools").?.findGroup("brush").?);
        try inner.set("mode", Mode.fast);
        try inner.setText("text", long);
        try inner.setText("empty", "");
        try inner.setText("every", &every);
        try inner.setText("colon", ":a:b [c] +d");
        try inner.setData("data", &every);
        for ([_][]const u8{ "", "a:b", "a\nb", "+a", ";a", "[a" }) |bad| try testing.expectError(error.InvalidName, inner.setText(bad, "x"));
        for ([_][]const u8{ "", "a//b", "a]", "/a", "../a/" }) |bad| try testing.expectError(error.InvalidName, inner.group(bad));
        try expectEqual(0, inner.groups.items.len);
        try p.save();
        try expect(!p.root.changed);
        // Too long for FLTK 2, but only all together.
        const deep = try p.root.group(&@as([60]u8, @splat('a')));
        try testing.expectError(error.InvalidName, deep.group(&@as([65]u8, @splat('b'))));
        _ = try deep.group(&@as([64]u8, @splat('b')));
        try expect(p.root.removeGroup(deep.name));
        p.root.changed = false;
        // The same again is no change.
        try p.root.set("count", 42);
        try expect(!p.root.changed);
        const more = try p.dataDirectory(gpa);
        defer gpa.free(more);
        try expectText("app", std.fs.path.basename(more));
        try expectEqual(.directory, (try tmp.dir.statFile(io, "new/dir/app", .{})).kind);
    }
    {
        var p: flitz.Preferences = try .openFile(gpa, io, path, "example.org", "app");
        defer p.deinit();
        try expect(!p.root.changed);
        try expectEqual(42, p.root.get(i32, "count"));
        try expectEqual(42, p.root.get(u8, "count"));
        try expectEqual(0.1, p.root.get(f64, "size"));
        try expectEqual(1.5e300, p.root.get(f64, "large"));
        try expectEqual(true, p.root.get(bool, "on"));
        const inner = p.root.findGroup("tools/brush").?;
        try expectEqual(Mode.fast, inner.get(Mode, "mode"));
        try expectEqual(@as(?i32, null), inner.get(i32, "mode"));
        try expectEqual(@as(?i32, null), inner.get(i32, "no"));
        try expectText(long, inner.text("text").?);
        try expectText("", inner.text("empty").?);
        try testing.expectEqualSlices(u8, &every, inner.text("every").?);
        try expectText(":a:b [c] +d", inner.text("colon").?);
        const data = (try inner.data(gpa, "data")).?;
        defer gpa.free(data);
        try testing.expectEqualSlices(u8, &every, data);
        try expectEqual(@as(?[]u8, null), try inner.data(gpa, "text"));
        try expect(inner.remove("text") and !inner.remove("text"));
        try expect(p.root.removeGroup("tools") and !p.root.removeGroup("tools"));
        try expect(p.root.changed);
    }
    // It is not saved by itself.
    var p: flitz.Preferences = try .openFile(gpa, io, path, "example.org", "app");
    defer p.deinit();
    try expect(p.root.findGroup("tools/brush") != null);
}

test "preferences: files of FLTK 2, and broken ones" {
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(base);
    const path = try std.fs.path.join(gpa, &.{ base, "a.prefs" });
    defer gpa.free(path);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.prefs", .data = "; FLTK preferences file format 1.0\n; vendor: v\n; application: a\n" ++
        "\n[.]\n\n; a remark\nn:3\nname:M\\303\\274ller\\nx\\\\y\nlong:ab\\1\n+01cd\n+ef\nalone\n" ++
        "\n[./a/b]\n\nx: 7\r\n\n[./a]\n\ny:8\n[else]\nlost:1\n[./bad//name]\nlost:2\n[.]\nn:4\nend:\\" });
    var p: flitz.Preferences = try .openFile(gpa, io, path, "v", "a");
    defer p.deinit();
    try expectEqual(4, p.root.get(i32, "n"));
    try expectText("M\xc3\xbcller\nx\\y", p.root.text("name").?);
    try expectText("abAcdef", p.root.text("long").?);
    try expectText("", p.root.text("alone").?);
    try expectText("\\", p.root.text("end").?);
    try expectEqual(7, p.root.findGroup("a/b").?.get(i32, "x"));
    try expectEqual(8, p.root.findGroup("a").?.get(i32, "y"));
    try expect(p.root.text("lost") == null);
    // Remarks stay.
    try p.root.set("n", 5);
    const can_set = std.Io.File.Permissions.has_executable_bit;
    if (can_set) try tmp.dir.setFilePermissions(io, "a.prefs", .fromMode(0o600), .{});
    try p.save();
    if (can_set) try expectEqual(0o600, (try tmp.dir.statFile(io, "a.prefs", .{})).permissions.toMode() & 0o777);
    const now = try tmp.dir.readFileAlloc(io, "a.prefs", gpa, .unlimited);
    defer gpa.free(now);
    try expect(std.mem.indexOf(u8, now, "\n; a remark\nn:5\n") != null);
    var random: std.Random.DefaultPrng = .init(1);
    for (0..300) |_| {
        const noise = try gpa.dupe(u8, now);
        defer gpa.free(noise);
        for (0..8) |_| noise[random.random().uintLessThan(usize, noise.len)] = "[]:+;\\\n/.\x001"[random.random().uintLessThan(usize, 11)];
        try tmp.dir.writeFile(io, .{ .sub_path = "b.prefs", .data = noise });
        const other = try std.fs.path.join(gpa, &.{ base, "b.prefs" });
        defer gpa.free(other);
        var q: flitz.Preferences = try .openFile(gpa, io, other, "v", "a");
        q.deinit();
    }
}

test "idle callbacks take turns" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const Counter = struct {
        var order: [8]u8 = undefined;
        var n: usize = 0;
        fn call(data: ?*anyopaque) void {
            const which: *const u8 = @ptrCast(data.?);
            order[n] = which.*;
            n += 1;
            // Does not call them again from here.
            app.check() catch unreachable;
            if (n == 5) app.removeIdle(.{ .function = call, .data = data });
        }
    };
    Counter.n = 0;
    const a: u8 = 'a';
    const b: u8 = 'b';
    try app.addIdle(.{ .function = Counter.call, .data = @constCast(&a) });
    try app.addIdle(.{ .function = Counter.call, .data = @constCast(&b) });
    // Would fail if it waited, as nothing ends that.
    for (0..7) |_| try app.wait(null);
    try expectText("ababa" ++ "bb", Counter.order[0..Counter.n]);
    try expect(!app.hasIdle(.{ .function = Counter.call, .data = @constCast(&a) }));
    app.removeIdle(.{ .function = Counter.call, .data = @constCast(&b) });
}

test "watching files" {
    if (@import("builtin").os.tag == .windows or !@import("builtin").link_libc) return error.SkipZigTest;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var pipe: [2]std.c.fd_t = undefined;
    try expectEqual(0, std.c.pipe(&pipe));
    defer _ = std.c.close(pipe[0]);
    const Reader = struct {
        var got: [10]u8 = undefined;
        var length: usize = 0;
        var ended = false;
        var writes: usize = 0;
        fn read(file: std.c.fd_t, _: ?*anyopaque) void {
            const n = std.c.read(file, got[length..].ptr, 10 - length);
            if (0 < n) length += @intCast(n) else {
                ended = true;
                app.removeFile(file, .{ .read = true });
            }
        }
        fn write(file: std.c.fd_t, _: ?*anyopaque) void {
            writes += 1;
            app.removeFile(file, .{ .write = true });
        }
    };
    Reader.length = 0;
    Reader.ended = false;
    Reader.writes = 0;
    try app.addFile(pipe[0], .{ .read = true }, .{ .function = Reader.read });
    try app.addFile(pipe[1], .{ .write = true }, .{ .function = Reader.write });
    try app.wait(0.001);
    try app.wait(0.001);
    try expectEqual(1, Reader.writes);
    try expectEqual(0, Reader.length);
    try expectEqual(3, std.c.write(pipe[1], "abc", 3));
    try app.wait(null);
    try expectText("abc", Reader.got[0..Reader.length]);
    _ = std.c.close(pipe[1]);
    try app.wait(null);
    try expect(Reader.ended);
}

test "favorites in the file chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const gpa = testing.allocator;
    const sub = try std.fs.path.join(gpa, &.{ x.path, "sub" });
    defer gpa.free(sub);
    const path = try std.fs.path.join(gpa, &.{ x.path, "f.prefs" });
    defer gpa.free(path);
    var prefs: flitz.Preferences = try .openFile(gpa, testing.io, path, "fltk.org", "filechooser");
    defer prefs.deinit();
    try prefs.root.setText("favorite00", "/no/such/place");
    try prefs.root.setText("favorite01", "relative");
    flitz.FileChooser.favorites = &prefs;
    defer flitz.FileChooser.favorites = null;
    {
        const window, const f = try chooserWindow(&s, .{ .directory = sub });
        defer window.destroy();
        const items = &f.place_list.items.children;
        const before = items.items.len;
        try expectEqual(f.fixed_places + 1, before);
        const check = f.favorite.?;
        try expect(!check.value());
        var x_at: i32 = 8;
        var y_at: i32 = 8;
        var w: *flitz.Widget = &check.widget;
        while (w.parent) |p| : (w = &p.widget) {
            x_at += w.rect.x;
            y_at += w.rect.y;
        }
        try s.headless.click(window, x_at, y_at);
        try app.check();
        try expect(check.value());
        try expectEqual(before + 1, items.items.len);
        try expectText(sub, prefs.root.text("favorite01").?);
        // It was saved.
        var other: flitz.Preferences = try .openFile(gpa, testing.io, path, "fltk.org", "filechooser");
        defer other.deinit();
        try expectText(sub, other.root.text("favorite01").?);
        try f.go(x.path);
        try expect(!check.value());
        try f.go(sub);
        try expect(check.value());
        try app.check();
    }
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    // Shows it, and takes it away.
    _ = try f.place_list.selectOnly(.init(&.{@intCast(f.place_list.items.children.items.len - 1)}));
    f.place_list.group.widget.doCallback();
    try expectText(sub, f.directory);
    try expect(f.favorite.?.value());
    _ = f.favorite.?.widget.setState(false);
    f.favorite.?.widget.doCallback();
    try expectEqual(f.fixed_places + 1, f.place_list.items.children.items.len);
    try expect(prefs.root.text("favorite01") == null);
    try expectText("/no/such/place", prefs.root.text("favorite00").?);
    try app.check();
}

test "where the text cursor is" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const inner: *flitz.Group = try .create(&window.group, .init(20, 30, 260, 160), "");
    const input: *flitz.Input = try .create(inner, .init(10, 5, 200, 24), "");
    const editor: *flitz.TextDisplay = try .createEditor(inner, .init(0, 40, 260, 120), "");
    try input.setText("abc");
    try editor.setText("one\ntwo\nthree");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = input.widget.takeFocus();
    input.select(0, 0);
    try app.check();
    const first = s.headless.text_spot;
    try expect(30 <= first.x and first.x < 36 and 35 <= first.y and first.bottom() <= 59);
    // Also with a selection, as it will be replaced.
    input.select(3, 0);
    try app.check();
    try expect(first.x + 10 < s.headless.text_spot.x);
    _ = editor.group.widget.takeFocus();
    try app.check();
    const top = s.headless.text_spot;
    try expect(20 <= top.x and top.x < 40 and 70 <= top.y and top.y < 80);
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try app.check();
    try expectEqual(top.y + editor.line_height, s.headless.text_spot.y);
    // It moves with the widgets around it.
    inner.widget.resize(.init(25, 30, 260, 160));
    try app.check();
    try expectEqual(top.x + 5, s.headless.text_spot.x);
    // Nobody else can say where it is.
    app.setTextSpot(&input.widget, .init(1, 2, 3, 4));
    window.widget().redraw();
    try app.check();
    try expectEqual(top.x + 5, s.headless.text_spot.x);
}

fn composeText(s: *Setup, window: *flitz.Window, text: []const u8, caret: usize, chosen: [2]usize) !void {
    try s.headless.post(window, .{ .composing = .{ .text = text, .caret = caret, .chosen = chosen } });
    try app.check();
}

/// What comes next is typed where it was composed, and the difference is only the line below it.
fn expectLikeTyped(s: *Setup, window: *flitz.Window, y: i32, text: []const u8) !void {
    try composeText(s, window, text, text.len, .{ 0, 0 });
    const shown = try fieldPixels(window, y);
    defer testing.allocator.free(shown);
    try s.headless.post(window, .{ .composing = .{} });
    try s.headless.post(window, .{ .text = text });
    try app.check();
    try expectEqual(1, try differentRows(window, y, shown));
}

/// Of a field that is 200 by 24.
fn fieldPixels(window: *flitz.Window, y: i32) ![]u32 {
    var all: std.ArrayList(u32) = .empty;
    errdefer all.deinit(testing.allocator);
    for (0..24) |row| try all.appendSlice(testing.allocator, window.surface.row(10, y + @as(i32, @intCast(row)), 200));
    return all.toOwnedSlice(testing.allocator);
}

fn differentRows(window: *flitz.Window, y: i32, other: []const u32) !usize {
    const now = try fieldPixels(window, y);
    defer testing.allocator.free(now);
    var count: usize = 0;
    for (0..24) |row| count += @intFromBool(!std.mem.eql(u32, now[row * 200 ..][0..200], other[row * 200 ..][0..200]));
    return count;
}

test "composed text is shown in a field, but not a part of it" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(10, 5, 200, 24), "");
    const other: *flitz.Input = try .create(&window.group, .init(10, 40, 200, 24), "");
    const output: *flitz.Input = try .createOutput(&window.group, .init(10, 75, 200, 24), "");
    for ([_]*flitz.Input{ input, other }) |i| {
        i.widget.when = .{ .changed = true };
        i.widget.callback = .{ .function = countCall };
    }
    try input.setText("abcd");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = input.widget.takeFocus();
    input.select(2, 2);
    try app.check();
    calls = 0;
    const spot = s.headless.text_spot;
    const before = try fieldPixels(window, 5);
    defer testing.allocator.free(before);
    // The text after it moves, and the input method hears where it begins.
    try composeText(&s, window, "xyz", 3, .{ 0, 0 });
    try expectText("abcd", input.text());
    try expectEqual(spot, s.headless.text_spot);
    try expect(2 < try differentRows(window, 5, before));
    // As if it was typed, except for the line below it.
    {
        const same: *flitz.Input = try .create(&window.group, .init(10, 110, 200, 24), "");
        defer same.widget.destroy();
        try same.setText("abxyzcd");
        try composeText(&s, window, "", 0, .{ 0, 0 });
        _ = same.widget.takeFocus();
        same.select(5, 5);
        try app.check();
        const typed = try fieldPixels(window, 110);
        defer testing.allocator.free(typed);
        _ = input.widget.takeFocus();
        input.select(2, 2);
        try composeText(&s, window, "xyz", 3, .{ 0, 0 });
        try expectEqual(1, try differentRows(window, 5, typed));
        // A thicker one below the chosen part.
        try composeText(&s, window, "xyz", 3, .{ 1, 3 });
        try expectEqual(2, try differentRows(window, 5, typed));
        try expect(spot.x < s.headless.text_spot.x);
    }
    try expectEqual(0, calls);
    // It takes the place of the selection, which is back if nothing comes of it.
    input.select(1, 3);
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expectText("bc", input.selected());
    try composeText(&s, window, "", 0, .{ 0, 0 });
    try expectText("bc", input.selected());
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.post(window, .{ .composing = .{} });
    try s.headless.post(window, .{ .text = "XYZ" });
    try app.check();
    try expectText("aXYZd", input.text());
    try expectEqual(1, calls);
    try expect(app.composedIn(&input.widget) == null);
    try input.undo();
    try expectText("abcd", input.text());

    // Where the direction changes the cursor is beside it.
    input.select(2, 2);
    try expectLikeTyped(&s, window, 5, "\u{5d0}\u{5d1}");
    try input.setText("abcd");

    // Another widget with the focus ends it. What the input method keeps goes where it was.
    calls = 0;
    input.select(4, 4);
    s.headless.composed_kept = "kept";
    s.headless.composing_ended = 0;
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    _ = other.widget.takeFocus();
    try expectEqual(1, s.headless.composing_ended);
    try expectText("abcdkept", input.text());
    try expectText("", other.text());
    try expectEqual(1, calls);
    try expect(app.composedIn(&other.widget) == null);
    // So does a click, and that the window loses the keyboard.
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.click(window, 200, 50);
    try app.check();
    try expectEqual(2, s.headless.composing_ended);
    try expectText("kept", other.text());
    try expectEqual(4, other.cursor);
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.post(window, .focus_out);
    try app.check();
    try expectEqual(3, s.headless.composing_ended);
    try expectText("keptkept", other.text());
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expectEqual(3, s.headless.composing_ended);
    try s.headless.post(window, .focus_in);
    // Not if it comes to another window, or while a menu has the keys.
    const second: *flitz.Window = try .create(100, 100, "second");
    try second.show();
    try composeText(&s, second, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&other.widget) == null);
    second.destroy();
    const saved = app.beginGrab(window.widget(), window.handle.?);
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&other.widget) == null);
    app.endGrab(saved);
    _ = other.widget.takeFocus();
    // Not in what only shows text.
    _ = output.widget.takeFocus();
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&output.widget) == null);
    // Nobody gets it if the widget goes away.
    const last: *flitz.Input = try .create(&window.group, .init(10, 110, 200, 24), "");
    try app.check();
    _ = last.widget.takeFocus();
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&last.widget) != null);
    last.widget.destroy();
    try expectEqual(4, s.headless.composing_ended);
    try app.check();
}

test "what is composed gets into cells and numbers before they lose the focus" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var m: EditTable = .{};
    defer m.list.deinit(gpa);
    for (0..3) |i| try m.list.append(gpa, .{ .number = @intCast(2 * i) });
    const window: *flitz.Window = try .create(320, 240, "test");
    defer window.destroy();
    const t: *flitz.Table = try .create(&window.group, .init(10, 10, 300, 120), "");
    const other: *flitz.Input = try .create(&window.group, .init(100, 200, 100, 25), "");
    const number: *flitz.ValueInput = try .create(&window.group, .init(100, 160, 100, 25), "");
    m.table = t;
    try t.setColumns(&.{.{ .label = "Name", .width = 90, .editable = true }});
    try t.setSource(.{ .context = &m, .vtable = &.{ .rows = EditTable.rows, .cell = EditTable.cell, .edit = EditTable.edit } });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    s.headless.composed_kept = "42";
    try expect(try t.startEdit(1, 0));
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try expect(app.composedIn(&t.editor.?.widget) != null);
    _ = other.widget.takeFocus();
    try expect(t.editing == null);
    try expectText("42", m.name(1));
    try expectEqual(1, m.edits);

    number.input.select(number.input.text().len, 0);
    _ = number.input.widget.takeFocus();
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    _ = other.widget.takeFocus();
    try expectEqual(42, number.value());

    // The callback destroys what was going to get the focus.
    const last: *flitz.Input = try .create(&window.group, .init(210, 200, 100, 25), "");
    other.widget.when = .{ .changed = true };
    other.widget.callback = .{ .function = destroyOther, .data = &last.widget };
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    app.setFocus(&last.widget);
    try expect(app.focus() == &other.widget);
    try expectText("42", other.text());
    try app.check();
}

fn destroyWindowOf(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.destroy();
}

test "a window that goes away when composing ends" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    const input: *flitz.Input = try .create(&window.group, .init(10, 5, 200, 24), "");
    input.widget.when = .{ .changed = true };
    input.widget.callback = .{ .function = destroyWindowOf };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = input.widget.takeFocus();
    s.headless.composed_kept = "kept";
    try composeText(&s, window, "xyz", 0, .{ 0, 0 });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 100, .y = 100 }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expectEqual(0, app.windows.items.len);
}

test "composed text in an editor" {
    var prng: std.Random.DefaultPrng = .init(5);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 400, "test");
    defer window.destroy();
    const editor: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, 200, 150), "");
    const other: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 200, 200, 150), "");
    editor.setWrap(true, 0);
    other.setWrap(true, 0);
    try editor.setText("one\ntwo words\nthree");
    try other.setBuffer(editor.buffer);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = editor.group.widget.takeFocus();
    editor.select(7, 7);
    try app.check();
    calls = 0;
    editor.group.widget.when = .{ .changed = true };
    editor.group.widget.callback = .{ .function = countCall };
    const spot = s.headless.text_spot;
    const word = try editor.placeOf(8);
    try expectEqual(3, editor.rowCount());
    try composeText(&s, window, "xyz", 3, .{ 0, 0 });
    try expectText("one\ntwo words\nthree", editor.text());
    try expectEqual(spot, s.headless.text_spot);
    const moved = try editor.placeOf(8);
    try expect(word.x + 10 < moved.x and moved.row == word.row);
    try expectEqual(word.x, (try other.placeOf(8)).x);
    // The mouse finds what is around it.
    try expectEqual(8, try editor.placeIn(1, moved.x + 0.1));
    try expectEqual(6, try editor.placeIn(1, (try editor.placeOf(6)).x + 0.1));
    try expectEqual(7, try editor.placeIn(1, word.x + 0.1));
    // It takes more rows, and that is over afterwards.
    try composeText(&s, window, "long words that need much more than a line", 0, .{ 5, 10 });
    try expect(3 < editor.rowCount());
    try expectEqual(3, other.rowCount());
    try expect(spot.x < s.headless.text_spot.x);
    try editor.expectConsistent(prng.random());
    // Also when the lines before it change meanwhile.
    try editor.buffer.insert(0, "new\nlines\n");
    try app.check();
    try expect(5 < editor.rowCount());
    try editor.buffer.insert(0, "new\nlines\n");
    // Before the next layout.
    app.dispatch(window, .{ .composing = .{} });
    try app.check();
    try expectEqual(7, editor.rowCount());
    try expectEqual(0, calls);
    try editor.setText("one\ntwo words\nthree");
    // The selection goes at once.
    editor.select(1, 6);
    try composeText(&s, window, "x", 1, .{ 0, 0 });
    try expectText("oo words\nthree", editor.text());
    try expectEqual(1, calls);
    try s.headless.post(window, .{ .composing = .{} });
    try s.headless.post(window, .{ .text = "X" });
    try app.check();
    try expectText("oXo words\nthree", editor.text());
    // With a highlighter, and in Hebrew.
    try editor.setText("abcccd");
    editor.group.widget.resize(.init(10, 0, 200, 150));
    editor.setHighlighter(.{ .function = markC }, &.{.{ .background = .rgb(0, 255, 0) }});
    editor.select(1, 1);
    try expectLikeTyped(&s, window, 0, "xyz");
    try expectLikeTyped(&s, window, 0, "\u{5d0}\u{5d1}");
    try editor.setText("\u{5d0}\u{5d1} abc\nthree");
    editor.select(2, 2);
    try composeText(&s, window, "\u{5d2}\u{5d3}", 2, .{ 0, 2 });
    try app.check();
    try editor.expectConsistent(prng.random());
    editor.editable = false;
    try composeText(&s, window, "x", 1, .{ 0, 0 });
    try expect(app.composedIn(&editor.group.widget) == null);
}

fn markC(_: ?*anyopaque, _: u32, line: []const u8, styles: []u8) u32 {
    for (line, styles) |c, *style| style.* = @intFromBool(c == 'c');
    return 0;
}

const TrueType = @import("TrueType.zig");
const Raster = @import("Raster.zig");
const Fallback = @import("Fallback.zig");

test "PostScript outlines" {
    const gpa = testing.allocator;
    const Expected = struct { c: u21, box: [4]f32, area: f32 };
    // Measured with fontTools. Each letter draws in another way.
    const all = [_]Expected{
        .{ .c = 'A', .box = .{ 100, 0, 600, 600 }, .area = 300000 },
        .{ .c = 'B', .box = .{ 50, 0, 750, 400 }, .area = 280000 },
        .{ .c = 'C', .box = .{ 290, 0, 570, 460 }, .area = 93405 },
        .{ .c = 'D', .box = .{ 100, 100, 640, 430 }, .area = 69230 },
        .{ .c = 'E', .box = .{ 100, 0, 520, 330 }, .area = 69210 },
        .{ .c = 'F', .box = .{ 100, 0, 460, 330 }, .area = 60750 },
        .{ .c = 'G', .box = .{ 100, 0, 470, 330 }, .area = 62685 },
        .{ .c = 'H', .box = .{ 100, 0, 470, 335 }, .area = 63182 },
        .{ .c = 'I', .box = .{ 100, 100, 400, 300 }, .area = 30500 },
        .{ .c = 'J', .box = .{ 100, 100, 300, 300 }, .area = 26450 },
        .{ .c = 'K', .box = .{ 99.5, 0, 400, 400 }, .area = 60100 },
        .{ .c = 'L', .box = .{ 100, 0, 350, 350 }, .area = 87500 },
        .{ .c = 'M', .box = .{ 200, 0, 350, 250 }, .area = 37500 },
        .{ .c = 'N', .box = .{ 100, 0, 500, 300 }, .area = 75000 },
        .{ .c = 'O', .box = .{ 140, 0, 450, 260 }, .area = 58835 },
    };
    // Two fonts in one file, which only differ in the width.
    const collection = @embedFile("testdata/outline.ttc");
    for ([_]TrueType{ try .init(@embedFile("testdata/outline.otf"), 0), try .init(collection, 1), try .init(collection, 7) }, [_]f32{ 700, 900, 700 }) |f, width| {
        var raster: Raster = .{};
        defer raster.deinit(gpa);
        for (all) |e| {
            const glyph = f.glyphIndex(e.c);
            try expectEqual(width, f.advance(glyph));
            const box = (try f.bounds(glyph)).?;
            try testing.expectEqualDeep(TrueType.Box{ .x0 = e.box[0], .y0 = e.box[1], .x1 = e.box[2], .y1 = e.box[3] }, box);
            try raster.reset(gpa, 100, 100);
            try f.draw(glyph, .{ .xx = 0.125, .yy = -0.125, .dy = 90 }, &raster);
            var ink: f32 = 0;
            for (0..100) |y| {
                var line: [100]u8 = undefined;
                raster.coverage(y, &line);
                for (line) |v| ink += @as(f32, @floatFromInt(v)) / 255 * 64;
            }
            try testing.expectApproxEqRel(e.area, ink, 0.01);
        }
        try expectEqual(null, try f.bounds(f.glyphIndex('P')));
        try expectEqual(0, f.glyphIndex('Q'));
    }
}

const vary_font = @embedFile("testdata/variable.ttf");

test "fonts that vary" {
    const gpa = testing.allocator;
    // Measured with fontTools, see testdata/variable.py. The space has no outline.
    const all = [_]struct { weight: f32, is_italic: bool, c: u21, width: f32, box: [4]f32, area: f32 }{
        .{ .weight = 400, .is_italic = false, .c = 'A', .width = 500, .box = .{ 50, 0, 450, 700 }, .area = 150400 },
        .{ .weight = 400, .is_italic = false, .c = 'B', .width = 480, .box = .{ 100, 0, 380, 500 }, .area = 111250 },
        .{ .weight = 400, .is_italic = false, .c = 'C', .width = 900, .box = .{ 50, 0, 690, 700 }, .area = 178212 },
        .{ .weight = 400, .is_italic = false, .c = ' ', .width = 280, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 200, .is_italic = false, .c = 'A', .width = 460, .box = .{ 50, 0, 410, 700 }, .area = 60000 },
        .{ .weight = 200, .is_italic = false, .c = 'B', .width = 430, .box = .{ 100, 0, 330, 500 }, .area = 86250 },
        .{ .weight = 200, .is_italic = false, .c = 'C', .width = 860, .box = .{ 50, 0, 625, 700 }, .area = 81562 },
        .{ .weight = 200, .is_italic = false, .c = ' ', .width = 230, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 300, .is_italic = false, .c = 'A', .width = 480, .box = .{ 50, 0, 430, 700 }, .area = 106700 },
        .{ .weight = 300, .is_italic = false, .c = 'B', .width = 455, .box = .{ 100, 0, 355, 500 }, .area = 98750 },
        .{ .weight = 300, .is_italic = false, .c = 'C', .width = 880, .box = .{ 50, 0, 657.5, 700 }, .area = 131387 },
        .{ .weight = 300, .is_italic = false, .c = ' ', .width = 255, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 500, .is_italic = false, .c = 'A', .width = 510, .box = .{ 50, 0, 460, 700 }, .area = 182001 },
        .{ .weight = 500, .is_italic = false, .c = 'B', .width = 500, .box = .{ 100, 0, 400, 500 }, .area = 121250 },
        .{ .weight = 500, .is_italic = false, .c = 'C', .width = 910, .box = .{ 50, 0, 710, 700 }, .area = 212314 },
        .{ .weight = 500, .is_italic = false, .c = ' ', .width = 300, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 700, .is_italic = false, .c = 'A', .width = 530.01, .box = .{ 50, 0, 480.01, 700 }, .area = 238004 },
        .{ .weight = 700, .is_italic = false, .c = 'B', .width = 540, .box = .{ 100, 0, 440, 500 }, .area = 141251 },
        .{ .weight = 700, .is_italic = false, .c = 'C', .width = 930.01, .box = .{ 50, 0, 750.01, 700 }, .area = 273316 },
        .{ .weight = 700, .is_italic = false, .c = ' ', .width = 340, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 800, .is_italic = false, .c = 'A', .width = 575, .box = .{ 50, 0, 525, 700 }, .area = 268152 },
        .{ .weight = 800, .is_italic = false, .c = 'B', .width = 555, .box = .{ 100, 0, 455, 500 }, .area = 148750 },
        .{ .weight = 800, .is_italic = false, .c = 'C', .width = 975, .box = .{ 50, 0, 802.5, 700 }, .area = 305339 },
        .{ .weight = 800, .is_italic = false, .c = ' ', .width = 355, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 900, .is_italic = false, .c = 'A', .width = 620, .box = .{ 50, 0, 570, 700 }, .area = 299200 },
        .{ .weight = 900, .is_italic = false, .c = 'B', .width = 570, .box = .{ 100, 0, 470, 500 }, .area = 156250 },
        .{ .weight = 900, .is_italic = false, .c = 'C', .width = 1020, .box = .{ 50, 0, 855, 700 }, .area = 338262 },
        .{ .weight = 900, .is_italic = false, .c = ' ', .width = 370, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 400, .is_italic = true, .c = 'A', .width = 490, .box = .{ 50, 0, 580, 700 }, .area = 133000 },
        .{ .weight = 400, .is_italic = true, .c = 'B', .width = 470, .box = .{ 100, 0, 470, 500 }, .area = 106250 },
        .{ .weight = 400, .is_italic = true, .c = 'C', .width = 890, .box = .{ 50, 0, 725, 700 }, .area = 159562 },
        .{ .weight = 400, .is_italic = true, .c = ' ', .width = 270, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 700, .is_italic = true, .c = 'A', .width = 511.2, .box = .{ 50, 0, 614.41, 700 }, .area = 216035 },
        .{ .weight = 700, .is_italic = true, .c = 'B', .width = 525.6, .box = .{ 100, 0, 534.84, 500 }, .area = 134001 },
        .{ .weight = 700, .is_italic = true, .c = 'C', .width = 911.2, .box = .{ 50, 0, 778.63, 700 }, .area = 249535 },
        .{ .weight = 700, .is_italic = true, .c = ' ', .width = 325.6, .box = .{ 0, 0, 0, 0 }, .area = 0 },
        .{ .weight = 900, .is_italic = true, .c = 'A', .width = 590, .box = .{ 50, 0, 710, 700 }, .area = 267000 },
        .{ .weight = 900, .is_italic = true, .c = 'B', .width = 550, .box = .{ 100, 0, 571, 500 }, .area = 146137 },
        .{ .weight = 900, .is_italic = true, .c = 'C', .width = 990, .box = .{ 50, 0, 875.5, 700 }, .area = 303534 },
        .{ .weight = 900, .is_italic = true, .c = ' ', .width = 350, .box = .{ 0, 0, 0, 0 }, .area = 0 },
    };
    // Without this table the widths come from the outlines.
    const without = try gpa.dupe(u8, vary_font);
    defer gpa.free(without);
    const record = std.mem.indexOf(u8, without, "HVAR").?;
    without[record] = 'X';
    var raster: Raster = .{};
    defer raster.deinit(gpa);
    for ([_][]const u8{ vary_font, without }) |data| for (all) |e| {
        const f: TrueType = try .initLook(data, 0, .{ .weight = e.weight, .is_italic = e.is_italic });
        const glyph = f.glyphIndex(e.c);
        try testing.expectApproxEqAbs(e.width, f.advance(glyph), 0.51);
        if (e.c == ' ') {
            try expectEqual(null, try f.bounds(glyph));
            continue;
        }
        const box = (try f.bounds(glyph)).?;
        for (e.box, [_]f32{ box.x0, box.y0, box.x1, box.y1 }) |wanted, found| try testing.expectApproxEqAbs(wanted, found, 0.02);
        try raster.reset(gpa, 125, 100);
        try f.draw(glyph, .{ .xx = 0.125, .yy = -0.125, .dy = 90 }, &raster);
        var ink: f32 = 0;
        for (0..100) |y| {
            var line: [125]u8 = undefined;
            raster.coverage(y, &line);
            for (line) |v| ink += @as(f32, @floatFromInt(v)) / 255 * 64;
        }
        try testing.expectApproxEqRel(e.area, ink, 0.01);
    };
    // There is nothing beyond the last ones, and the regular one is what is drawn if nothing is said.
    const Case = struct { TrueType.Look, TrueType.Look };
    for ([_]Case{
        .{ .{ .weight = 1000 }, .{ .weight = 900 } },
        .{ .{ .weight = 1 }, .{ .weight = 200 } },
        .{ .{}, .{ .weight = 400 } },
    }) |case| {
        const a: TrueType = try .initLook(vary_font, 0, case[0]);
        const b: TrueType = try .initLook(vary_font, 0, case[1]);
        try testing.expectEqualDeep(try b.bounds(b.glyphIndex('C')), try a.bounds(a.glyphIndex('C')));
    }
}

test "broken fonts that vary" {
    const gpa = testing.allocator;
    var random: std.Random.DefaultPrng = .init(1);
    const r = random.random();
    var raster: Raster = .{};
    defer raster.deinit(gpa);
    const data = try gpa.dupe(u8, vary_font);
    defer gpa.free(data);
    var ranges: [3][2]usize = undefined;
    for (&ranges, [_][]const u8{ "gvar", "HVAR", "fvar" }) |*range, tag| {
        const at = std.mem.indexOf(u8, vary_font, tag).?;
        range.* = .{ std.mem.readInt(u32, vary_font[at + 8 ..][0..4], .big), std.mem.readInt(u32, vary_font[at + 12 ..][0..4], .big) };
    }
    for (0..3000) |i| {
        @memcpy(data, vary_font);
        const range = ranges[i % 3];
        for (0..1 + i % 4) |_| data[range[0] + r.uintLessThan(usize, range[1])] = r.int(u8);
        const f = TrueType.initLook(data, 0, .{ .weight = 650, .is_italic = true }) catch continue;
        for (0..5) |glyph| {
            _ = f.advance(@intCast(glyph));
            _ = f.bounds(@intCast(glyph)) catch null;
            try raster.reset(gpa, 100, 100);
            f.draw(@intCast(glyph), .{ .xx = 0.1, .yy = -0.1, .dy = 80 }, &raster) catch {};
        }
    }
    // Cut off anywhere.
    for (0..200) |i| {
        const f = TrueType.initLook(vary_font[0 .. vary_font.len * i / 200], 0, .{ .weight = 650 }) catch continue;
        for (0..5) |glyph| _ = f.advance(@intCast(glyph));
    }
}

test "the weights of a font that varies by name" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "v.ttf", .data = vary_font });
    var headless: flitz.Headless = undefined;
    try d.start(&headless);
    defer flitz.deinit();
    const f = &app.fonts;
    var found: usize = 0;
    for (try f.families()) |family| if (std.mem.startsWith(u8, family.name, "Outline Vary")) {
        const names = [_][]const u8{ "Outline Vary", "Outline Vary Black", "Outline Vary Light" };
        try expectText(names[found], family.name);
        // The light and the black one have no bold one, as if they had their own files.
        try expectEqual(found == 0, family.hasBold());
        try expect(family.hasItalic());
        found += 1;
    };
    try expectEqual(3, found);
    const vary = (try f.get("Outline Vary")).?;
    const light = (try f.get("outline vary light")).?;
    const black = (try f.get("Outline Vary Black Italic")).?;
    try expectEqual(vary.bold().italic(), (try f.get("Outline Vary Bold Italic")).?);
    const Case = struct { flitz.Font, f32 };
    // The widths of the letter B, which are also remembered for each.
    for (0..2) |_| for ([_]Case{
        .{ vary, 480 },
        .{ vary.bold(), 540 },
        .{ vary.italic(), 470 },
        .{ vary.bold().italic(), 526 },
        .{ light, 430 },
        .{ light.bold(), 430 },
        .{ black, 550 },
    }) |case| try testing.expectApproxEqAbs(case[1], try f.width(case[0], 1000, "B"), 0.01);
    const thin = try f.glyphBitmap(vary, 100, 'B', 0, 0);
    const thick = try f.glyphBitmap(vary.bold(), 100, 'B', 0, 0);
    try expectEqual(28, thin.width);
    try expect(thin.width + 6 <= thick.width);
    const name = try f.nameOf(testing.allocator, light.italic());
    defer testing.allocator.free(name);
    try expectText("Outline Vary Light Italic", name);
    try expectText("Outline Vary Light", (try f.familyOf(light)).?.name);

    // One that others fall back to.
    try useFallback(&d, &.{"v.ttf"});
    if (f.paths[1] == null or f.paths[2] == null or f.paths[3] == null) return error.SkipZigTest;
    const regular: flitz.Font = .helvetica;
    for ([_]flitz.Font{ regular, regular.bold(), regular.italic(), regular.bold().italic() }, [_]f32{ 500, 530, 490, 511 }) |font, width|
        try testing.expectApproxEqAbs(width, try f.width(font, 1000, "\u{10fff3}"), 0.01);
}

test "broken PostScript outlines" {
    const gpa = testing.allocator;
    var random: std.Random.DefaultPrng = .init(1);
    const r = random.random();
    var raster: Raster = .{};
    defer raster.deinit(gpa);
    const good = @embedFile("testdata/outline.ttc");
    for (0..4000) |round| {
        var bytes = good.*;
        for (0..1 + round % 6) |_| bytes[r.uintLessThan(usize, bytes.len)] = r.int(u8);
        const f = TrueType.init(bytes[0 .. bytes.len - if (round % 5 == 0) r.uintLessThan(usize, 600) else 0], 1) catch continue;
        if (TrueType.coverage(gpa, f.cmap)) |list| gpa.free(list) else |err| if (err == error.OutOfMemory) return err;
        for (0..18) |glyph| {
            _ = f.bounds(@intCast(glyph)) catch continue;
            try raster.reset(gpa, 40, 40);
            f.draw(@intCast(glyph), .{ .xx = 0.05, .yy = -0.05, .dy = 30 }, &raster) catch {};
        }
    }
}

test "fonts for characters that others lack" {
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(base);
    const good = @embedFile("testdata/outline.otf");
    // The best names are broken, or no fonts at all.
    try tmp.dir.writeFile(io, .{ .sub_path = "NotoSansCJK-Regular.ttc", .data = "ttcf and nothing" });
    try tmp.dir.writeFile(io, .{ .sub_path = "SourceHanSans-Regular.otf", .data = good[0 .. good.len / 2] });
    try tmp.dir.writeFile(io, .{ .sub_path = "NotoSans-Bold.otf", .data = good });
    try tmp.dir.writeFile(io, .{ .sub_path = "zz.TTC", .data = @embedFile("testdata/outline.ttc") });
    try tmp.dir.writeFile(io, .{ .sub_path = "notes.txt", .data = good });
    var f: Fallback = .{ .gpa = gpa, .io = io };
    defer f.deinit();
    for ([_][]const u8{ "NotoSansCJK-Regular.ttc", "SourceHanSans-Regular.otf", "NotoSans-Bold.otf", "zz.TTC", "notes.txt", "gone.otf" }) |name| {
        const path = try std.fs.path.join(gpa, &.{ base, name });
        defer gpa.free(path);
        try f.add(path);
    }
    try expectEqual(5, f.sources.items.len);
    f.sort(.other);
    const found = (try f.find(0x10fff1)).?;
    // Not the bold one, even if its name is better otherwise.
    try expectText("zz.TTC", std.fs.path.basename(f.sources.items[f.found.get(0x10fff1).?.?].path));
    try expectEqual(280000 / 400, (try found.face.bounds(found.glyph)).?.x1 - (try found.face.bounds(found.glyph)).?.x0);
    try expectEqual(found.glyph, (try f.find(0x10fff1)).?.glyph);
    try expect((try f.find(0x4e00)) != null);
    // Blank, so it is not what was looked for.
    try expect((try f.find(0x10fff3)) == null);
    try expect((try f.find(0x10ffff)) == null);
    try expect((try f.find(0x10ffff)) == null);

    try expect(Fallback.languageOf("ja_JP.UTF-8") == .japanese and Fallback.languageOf("zh_CN") == .simplified and
        Fallback.languageOf("zh_TW.UTF-8") == .traditional and Fallback.languageOf("C") == .other);
    const rank = Fallback.rankOf;
    try expect(rank("/a/NotoSansTC-Regular.otf", .traditional) < rank("/a/NotoSansJP-Regular.otf", .traditional));
    try expect(rank("/a/NotoSansJP-Regular.otf", .japanese) < rank("/a/NotoSansTC-Regular.otf", .japanese));
    for ([_]Fallback.Language{ .japanese, .korean, .simplified, .traditional }, 0..) |language, i| {
        for ([_][4][]const u8{
            .{ "NotoSansCJKjp-Regular.otf", "NotoSansCJKkr-Regular.otf", "NotoSansCJKsc-Regular.otf", "NotoSansCJKtc-Regular.otf" },
            .{ "SourceHanSansJP-Regular.otf", "SourceHanSansKR-Regular.otf", "SourceHanSansCN-Regular.otf", "SourceHanSansTW-Regular.otf" },
        }) |names| for (names, 0..) |name, j| {
            if (i != j) try expect(rank(names[i], language) < rank(name, language));
        };
    }
    // The second font in a collection for all of them is the Korean one.
    try tmp.dir.writeFile(io, .{ .sub_path = "NotoSansCJK-Regular.ttc", .data = @embedFile("testdata/outline.ttc") });
    const all = try std.fs.path.join(gpa, &.{ base, "NotoSansCJK-Regular.ttc" });
    defer gpa.free(all);
    for ([_]Fallback.Language{ .japanese, .korean }, [_]f32{ 700, 900 }) |language, width| {
        var g: Fallback = .{ .gpa = gpa, .io = io };
        defer g.deinit();
        try g.add(all);
        g.sort(language);
        const one = (try g.find(0x4e00)).?;
        try expectEqual(width, one.face.advance(one.glyph));
    }
    try expect(rank("/a/Unknown.ttf", .other) < rank("/a/NotoSansCJK-Bold.ttc", .other));
}

test "characters that only change others" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const plain = try app.fonts.width(.helvetica, 14, "ab");
    try expectEqual(plain, try app.fonts.width(.helvetica, 14, "a\u{200d}\u{fe0f}\u{feff}b"));
    try expectEqual(0, (try app.fonts.glyphBitmap(.helvetica, 14, 0xfe0f, 0, 0)).width);
}

test "wrapping Chinese and Japanese text" {
    // Also as if no font had the characters.
    for ([_]bool{ true, false }) |has_fonts| try wrapWithoutSpaces(has_fonts);
}

fn wrapWithoutSpaces(has_fonts: bool) !void {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    if (!has_fonts) {
        app.fonts.fallback.deinit();
        app.fonts.fallback = .{ .gpa = testing.allocator, .io = testing.io, .sorted = true };
    }
    const line_break = @import("line_break.zig");
    const sentence = "これは、とても長い文章です。「改行」が必要（ひつよう）です。これは、とても長い文章です。「改行」が必要（ひつよう）です。";
    const window: *flitz.Window = try .create(400, 500, "test");
    defer window.destroy();
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, 150, 150), "");
    d.setWrap(true, 0);
    try d.setText(sentence);
    const input: *flitz.Input = try .create(&window.group, .init(0, 160, 150, 150), "");
    input.kind = .word_wrap;
    try input.setText(sentence);
    const v: *flitz.HelpView = try .create(&window.group, .init(0, 320, 150, 150), "");
    try v.setText("<p>before<p>" ++ sentence ++ "<b>太字</b>");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();

    // The text display: every row is as full as it can be, and begins well.
    try expect(2 < d.rowCount());
    for (1..d.rowCount()) |row| {
        const at = try d.placeIn(row, 0);
        try expect(line_break.allowed(sentence, at));
        try expectEqual(row, (try d.placeOf(at)).row);
    }
    // Clicking to the right of the first row stays there, although the next one starts there.
    const divided = try d.placeIn(1, 0);
    try single(&s, window, 130, d.area.view.y + 5, .{});
    try app.check();
    try expectEqual(divided, d.cursor);
    try expectEqual(d.area.view.y, s.headless.text_spot.y);
    try press(&s, window, .down, "");
    try press(&s, window, .up, "");
    try app.check();
    try expectEqual(divided, d.cursor);
    try expectEqual(d.area.view.y, s.headless.text_spot.y);
    try press(&s, window, .none, "x");
    try app.check();
    try expectEqual('x', d.buffer.byte(divided));
    try press(&s, window, .backspace, "");
    try hold(&s, window, .home, ctrl);
    var there: usize = 0;
    while (d.cursor < sentence.len) : (there += 1) try press(&s, window, .right, "");
    try expectEqual(try std.unicode.utf8CountCodepoints(sentence), there);

    // The input: the end of a line is the start of the next one, but the cursor knows which.
    try expect(input.widget.takeFocus());
    input.select(0, 0);
    try app.check();
    const height = s.headless.text_spot.h;
    const top = s.headless.text_spot.y;
    try press(&s, window, .end, "");
    try app.check();
    const first_end = input.cursor;
    try expectEqual(top, s.headless.text_spot.y);
    try expect(9 < first_end and first_end < sentence.len);
    try press(&s, window, .end, "");
    try expectEqual(first_end, input.cursor);
    try expect(line_break.allowed(sentence, first_end));
    const second = first_end;
    input.select(second, second);
    try app.check();
    try expectEqual(top + height, s.headless.text_spot.y);
    try press(&s, window, .home, "");
    try expectEqual(second, input.cursor);
    try press(&s, window, .up, "");
    try expectEqual(0, input.cursor);
    try press(&s, window, .down, "");
    try expectEqual(second, input.cursor);
    // Clicking to the right of the first line stays there.
    try s.headless.click(window, 146, input.widget.rect.y + 6);
    try app.check();
    try expectEqual(first_end, input.cursor);
    try expectEqual(top, s.headless.text_spot.y);
    try press(&s, window, .down, "");
    try press(&s, window, .up, "");
    try app.check();
    try expectEqual(first_end, input.cursor);
    try expectEqual(top, s.headless.text_spot.y);
    // Typing goes to the end, not in front of the last character.
    try press(&s, window, .none, "x");
    try expectEqual('x', input.text()[first_end]);
    try press(&s, window, .backspace, "");
    // The first line, with three clicks to the right of it, and the second one.
    for ([_]i32{ 0, 1 }, [_]usize{ 0, second }) |n, from_index| {
        try single(&s, window, 146, input.widget.rect.y + 6 + n * height, .{});
        for (0..2) |_| {
            // The second click takes all of it as a word, and a line in that would start over.
            input.select(0, 0);
            try s.headless.click(window, 146, input.widget.rect.y + 6 + n * height);
            try app.check();
        }
        try expectEqual(from_index, @min(input.cursor, input.mark));
        try expect(from_index < @max(input.cursor, input.mark));
        if (n == 0) try expectEqual(second, @max(input.cursor, input.mark));
        input.select(0, 0);
    }
    // Each character can be reached, one after the other.
    input.select(0, 0);
    var steps: usize = 0;
    var row = top;
    while (input.cursor < sentence.len) : (steps += 1) {
        try press(&s, window, .right, "");
        try app.check();
        try expect(s.headless.text_spot.y == row or s.headless.text_spot.y == row + height);
        row = s.headless.text_spot.y;
    }
    try expectEqual(try std.unicode.utf8CountCodepoints(sentence), steps);

    // The help view, where nothing sticks out.
    try expect(3 < v.lines.items.len);
    try expect(v.size.w <= 150);
    const text = v.document.text;
    const begin = std.mem.indexOf(u8, text, sentence).?;
    for (v.lines.items) |l| if (begin < l.start) try expect(line_break.allowed(text, l.start));

    // Labels. Two lines of about half the width.
    const one = try flitz.label.measureWith(.helvetica, 14, sentence, 10000, .{ .align_wrap = true });
    const two = try flitz.label.measureWith(.helvetica, 14, sentence, @divTrunc(one.w, 2) + 30, .{ .align_wrap = true });
    try expectEqual(2 * one.h, two.h);
    try expect(two.w <= @divTrunc(one.w, 2) + 30 and @divTrunc(one.w, 2) - 30 < two.w);
}

test "editing Hebrew and Arabic" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 400, "test");
    defer window.destroy();
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, 400, 100), "");
    const input: *flitz.Input = try .create(&window.group, .init(0, 110, 400, 25), "");
    const text = "ab \u{5d0}\u{5d1}\u{5d2} 12 cd";
    try d.setText(text);
    try input.setText(text);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    for ([_]*flitz.Widget{ &d.group.widget, &input.widget }) |w| {
        try expect(w.takeFocus());
        const cursor = if (w == &input.widget) &input.cursor else &d.cursor;
        if (w == &input.widget) input.select(0, 0) else d.select(0, 0);
        try app.check();
        // The right key goes to the right on the screen, through both directions, and the left
        // key back. A click there finds the same place.
        var x = s.headless.text_spot.x;
        const start = x;
        for (0..12) |_| {
            try press(&s, window, .right, "");
            try app.check();
            try expect(x < s.headless.text_spot.x);
            x = s.headless.text_spot.x;
            const at = cursor.*;
            try single(&s, window, x + 1, w.rect.y + 8, .{});
            try app.check();
            try expect(@abs(s.headless.text_spot.x - x) <= 1);
            x = s.headless.text_spot.x;
            // The same, or the other side of where the direction changes.
            try expect(cursor.* == at or cursor.* == 3 or cursor.* == 9 or cursor.* == 10 or cursor.* == 12);
        }
        try expectEqual(text.len, cursor.*);
        for (0..12) |_| {
            try press(&s, window, .left, "");
            try app.check();
            try expect(s.headless.text_spot.x < x);
            x = s.headless.text_spot.x;
        }
        try expect(@abs(x - start) <= 1);
        // What is typed goes on to the left, and the cursor stays beside it.
        try press(&s, window, .end, "");
        try app.check();
        const end = s.headless.text_spot.x;
        try press(&s, window, .none, "\u{5d3}");
        try app.check();
        try expect(@abs(s.headless.text_spot.x - end) <= 1);
        try press(&s, window, .none, "\u{5d4}");
        try app.check();
        try expect(@abs(s.headless.text_spot.x - end) <= 1);
        // And then to the right.
        try press(&s, window, .none, "x");
        try app.check();
        try expect(end + 10 < s.headless.text_spot.x);
        for (0..3) |_| try press(&s, window, .backspace, "");
        try expectEqual(text.len, cursor.*);
    }
    try testing.expectEqualStrings(text, input.text());
    try testing.expectEqualStrings(text, d.text());

    // A line that begins with Hebrew: the left key goes on in the text.
    try input.setText("\u{5d0}\u{5d1} \u{5d2}");
    input.select(0, 0);
    for ([_]usize{ 2, 4, 5, 7, 7 }) |wanted| {
        try press(&s, window, .left, "");
        try expectEqual(wanted, input.cursor);
    }
    try press(&s, window, .home, "");
    try expectEqual(0, input.cursor);
    try hold(&s, window, .left, .{ .shift = true });
    try testing.expectEqualStrings("\u{5d0}", input.selected());
    try press(&s, window, .right, "");
    try expectEqual(0, input.cursor);
}

/// Uses the one with boxes, which is the same everywhere, as the first font.
fn useTestFont() !void {
    const f = &app.fonts;
    const bytes = try f.gpa.dupe(u8, @embedFile("testdata/shaping.ttf"));
    errdefer f.gpa.free(bytes);
    const face: @import("TrueType.zig") = try .init(bytes, 0);
    if (f.faces[0]) |old| f.gpa.free(old.bytes);
    f.faces[0] = .{ .bytes = bytes, .font = face };
}

/// Fonts of our own, with other names, styles and widths.
const FontDir = struct {
    tmp: testing.TmpDir,
    path: [:0]u8,

    fn init() !FontDir {
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        return .{ .tmp = tmp, .path = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator) };
    }
    fn deinit(d: *FontDir) void {
        testing.allocator.free(d.path);
        d.tmp.cleanup();
    }

    /// The name has as many letters as "Outline Test".
    fn put(d: *FontDir, sub_path: []const u8, name: *const [12]u8, style: u2, is_fixed: bool, width: u16) !void {
        const data = try testing.allocator.dupe(u8, @embedFile("testdata/outline.otf"));
        defer testing.allocator.free(data);
        for (0..std.mem.readInt(u16, data[4..6], .big)) |i| {
            const record = data[12 + 16 * i ..][0..16];
            const table = data[std.mem.readInt(u32, record[8..12], .big)..][0..std.mem.readInt(u32, record[12..16], .big)];
            if (std.mem.eql(u8, record[0..4], "head")) std.mem.writeInt(u16, table[44..46], style, .big);
            if (std.mem.eql(u8, record[0..4], "OS/2")) std.mem.writeInt(u16, table[62..64], 0, .big);
            if (std.mem.eql(u8, record[0..4], "post")) std.mem.writeInt(u32, table[12..16], @intFromBool(is_fixed), .big);
            if (std.mem.eql(u8, record[0..4], "hmtx")) for (0..table.len / 4) |n| std.mem.writeInt(u16, table[4 * n ..][0..2], width, .big);
            if (std.mem.eql(u8, record[0..4], "name")) {
                var from: [24]u8 = undefined;
                var to: [24]u8 = undefined;
                for ("Outline Test", name, 0..) |a, b, n| {
                    from[2 * n ..][0..2].* = .{ 0, a };
                    to[2 * n ..][0..2].* = .{ 0, b };
                }
                try expect(0 < std.mem.replace(u8, table, &from, &to, table));
                _ = std.mem.replace(u8, table, "Outline Test", name, table);
            }
        }
        try d.tmp.dir.writeFile(testing.io, .{ .sub_path = sub_path, .data = data });
    }

    fn file(d: *const FontDir, sub_path: []const u8) ![]u8 {
        return std.fs.path.join(testing.allocator, &.{ d.path, sub_path });
    }

    fn start(d: *const FontDir, headless: *flitz.Headless) !void {
        headless.* = .init(testing.allocator, testing.io);
        flitz.init(testing.allocator, testing.io, .{ .backend = headless.backend(), .font_dirs = &.{d.path} }) catch |err| switch (err) {
            error.NoFontFound => return error.SkipZigTest,
            else => return err,
        };
        app.forced_scale = null;
    }
};

test "the names of fonts" {
    const FontList = @import("FontList.zig");
    var d: FontDir = try .init();
    defer d.deinit();
    try d.put("b.otf", "Outline Beta", 0, false, 700);
    try d.put("c.otf", "Outline Beta", 3, false, 700);
    try d.put("a.otf", "Outline Beta", 0, false, 700);
    try d.put("h.otf", "Outline Beta", 0, false, 700);
    try d.put("d.otf", "outline Alfa", 2, true, 700);
    try d.put("e.otf", ".utline Test", 0, false, 700);
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "f.ttc", .data = @embedFile("testdata/outline.ttc") });
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "g.ttc", .data = "ttcf and nothing" });
    const good = @embedFile("testdata/outline.otf");
    var paths: [40][]const u8 = undefined;
    var n: usize = 0;
    defer for (paths[0..n]) |p| testing.allocator.free(p);
    for ([_][]const u8{ "b.otf", "c.otf", "a.otf", "d.otf", "e.otf", "f.ttc", "g.ttc", "h.otf", "gone.otf" }) |name| {
        paths[n] = try d.file(name);
        n += 1;
    }
    // Cut off anywhere it may be left out, but nothing worse.
    for (0..20) |i| {
        var name: [20]u8 = undefined;
        const sub_path = try std.fmt.bufPrint(&name, "x{d}.otf", .{i});
        try d.tmp.dir.writeFile(testing.io, .{ .sub_path = sub_path, .data = good[0 .. good.len * i / 20] });
        paths[n] = try d.file(sub_path);
        n += 1;
    }
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const list = try FontList.read(arena.allocator(), testing.io, paths[0..n]);
    try expectEqual(3, list.len);
    for (list, [_][]const u8{ "outline Alfa", "Outline Beta", "Outline Test" }) |family, name| try expectText(name, family.name);
    try expect(list[0].is_fixed and !list[1].is_fixed);
    try expect(list[0].hasItalic() and !list[0].hasBold() and list[1].hasBold());
    // Of two with the same name always the same one.
    try expect(std.mem.endsWith(u8, list[1].styles[0].?.path, "a.otf"));
    try expectEqual(null, list[1].styles[1]);
    for ([_]u2{ 0, 1, 2, 3 }, [_]u2{ 0, 0, 0, 3 }) |style, wanted| try expectEqual(wanted, list[1].nearest(style));
    for (0..4) |style| try expectEqual(2, list[0].nearest(@intCast(style)));
}

test "installed fonts by name" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.put("a.otf", "Outline Beta", 0, false, 300);
    try d.put("b.otf", "Outline Beta", 1, false, 400);
    try d.put("c.otf", "Outline Mono", 0, true, 500);
    // Is called that, and is no style.
    try d.put("d.otf", "Outline Bold", 0, false, 600);
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "e.ttf", .data = @embedFile("testdata/shaping.ttf") });
    var headless: flitz.Headless = undefined;
    try d.start(&headless);
    defer flitz.deinit();
    const f = &app.fonts;
    const width = struct {
        fn of(font: flitz.Font) !f32 {
            return app.fonts.width(font, 1000, "A");
        }
    }.of;
    const beta = (try f.get("outline beta")).?;
    try expectEqual(300, try width(beta));
    try expectEqual(400, try width(beta.bold()));
    // There is no italic one.
    try expectEqual(300, try width(beta.italic()));
    try expectEqual(400, try width(beta.bold().italic()));
    try expectEqual(beta, (try f.get("Outline Beta")).?);
    try expectEqual(beta.bold().italic(), (try f.get("Outline Beta Bold Italic")).?);
    try expectEqual(600, try width((try f.get("Outline Bold")).?));
    try expectEqual(flitz.Font.times_bold, (try f.get("times_bold")).?);
    for ([_][]const u8{ "", "Outline", "Outline Gone", "bold", "Outline Beta Thin" }) |name| try expectEqual(null, try f.get(name));

    for ([_]flitz.Font{ beta, beta.bold(), beta.bold().italic(), .courier_italic }) |font| {
        const name = try f.nameOf(testing.allocator, font);
        defer testing.allocator.free(name);
        try expectEqual(font, (try f.get(name)).?);
    }
    try expectText("Outline Beta", (try f.familyOf(beta.bold())).?.name);

    // Characters it does not have come from others, and bitmaps are not mixed up.
    try expect(0 < try f.width(beta, 1000, "Z"));
    const thin = try f.glyphBitmap(beta, 50, 'A', 0, 0);
    try expectEqual(thin.width, (try f.glyphBitmap(beta, 50, 'A', 0, 0)).width);
    try expect(thin.width != (try f.glyphBitmap(.helvetica, 50, 'A', 0, 0)).width);
    // Ligatures and kerning, but not where columns have to stay below each other.
    const shaping = (try f.get("Shaping")).?;
    var at: usize = 0;
    try testing.expectApproxEqAbs(495, try f.widthAt(shaping, 1000, "fi", &at), 0.01);
    const piece = (try f.pieceAt(shaping, "fi", 0)).?;
    try expect(0 < (try f.pieceBitmap(piece.face, 50, piece.glyphs[0].glyph, 0, 0)).width);
    // Letters that join are remembered for each font.
    for (std.enums.values(flitz.Font)) |font| _ = try f.pieceAt(font, "\u{633}\u{628}", 0);
    const joined = (try f.pieceAt(shaping, "\u{633}\u{628}", 0)).?;
    try expectEqual(piece.face, joined.face);
    const mono = (try f.get("Outline Mono")).?;
    try expect(!f.isSpaced(mono) and f.isSpaced(beta));

    // It also works in themes.
    var problem: flitz.Theme.Problem = .{};
    const theme: *flitz.Theme = try .parse("[Input]\ntext_font = Outline Beta Bold", &.{}, &problem);
    defer theme.deinit();
    theme.apply();
    try expectEqual(beta.bold(), flitz.Input.default_style.text_font.?);
}

test "a font whose file is gone" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.put("a.otf", "Outline Beta", 0, false, 300);
    try d.put("b.otf", "Outline Beta", 1, false, 400);
    var headless: flitz.Headless = undefined;
    try d.start(&headless);
    defer flitz.deinit();
    const f = &app.fonts;
    const beta = (try f.get("Outline Beta")).?;
    try d.tmp.dir.deleteFile(testing.io, "a.otf");
    try expectEqual(400, try f.width(beta, 1000, "A"));
    const other = (try f.get("Outline Test")) == null;
    try expect(other);
    try d.put("c.otf", "Outline Test", 0, false, 300);
    // Nothing is left of it.
    try d.tmp.dir.deleteFile(testing.io, "b.otf");
    f.used.items[0].family.styles = .{ .{ .path = "gone", .index = 0 }, null, null, null };
    f.gpa.free(f.used.items[0].faces[1].?.bytes);
    f.used.items[0].faces[1] = null;
    f.glyphs.clearRetainingCapacity();
    try expectEqual(try f.width(.helvetica, 1000, "A"), try f.width(beta, 1000, "A"));
    try expect(f.used.items[0].is_broken);
    // One from before flitz.init() was called again.
    const old: flitz.Font = @fromBackingInt(4000);
    try expectEqual(try f.width(.helvetica, 1000, "A"), try f.width(old, 1000, "A"));
}

test "choosing a font" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.put("a.otf", "Outline Beta", 0, false, 300);
    try d.put("b.otf", "Outline Beta", 1, false, 400);
    try d.put("c.otf", "Outline Mono", 0, true, 500);
    var s: Setup = undefined;
    try d.start(&s.headless);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.FontChooser = try .create(&window.group, .{}, "");
    k.group.widget.setCallback(countCall, null);
    try window.group.setLayout(layout.column(&.{grow(k)}), .{});
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    const all = k.shown.items.len;
    try expectEqual((try app.fonts.families()).len, all);
    try expectEqual(flitz.Font.helvetica, k.value().font);

    // Only those with this text.
    _ = k.search.widget.takeFocus();
    try typeText(&s, window, "outline");
    try expectEqual(2, k.shown.items.len);
    try expectEqual(null, k.list.current);
    try expectEqual(0, calls);
    const beta = (try app.fonts.get("Outline Beta")).?;
    _ = k.list.group.widget.takeFocus();
    try press(&s, window, .down, "");
    try expectEqual(beta, k.value().font);
    try expectEqual(1, calls);
    try expectEqual(beta, k.sample.widget.style.get(.text_font));
    try expect(k.bold.widget.reallyActive() and !k.italic.widget.reallyActive());
    k.bold.click();
    try expectEqual(beta.bold(), k.value().font);
    try expectEqual(2, calls);
    // The next one is not bold, but the one after it is again.
    try press(&s, window, .down, "");
    try expectEqual((try app.fonts.get("Outline Mono")).?, k.value().font);
    try expect(!k.bold.widget.reallyActive());
    try press(&s, window, .up, "");
    try expectEqual(beta.bold(), k.value().font);
    try expectEqual(4, calls);
    // It stays the chosen one while it is not in the list.
    k.only_fixed.click();
    try expectEqual(1, k.shown.items.len);
    try expectEqual(null, k.list.current);
    try expectEqual(beta.bold(), k.value().font);
    k.only_fixed.click();
    try expectEqual(0, k.list.current.?.path()[0]);
    try expectEqual(4, calls);

    _ = k.size.input.widget.takeFocus();
    try press(&s, window, .up, "");
    try expectEqual(13, k.value().size);
    try expectEqual(13, k.sample.widget.style.get(.text_size));
    try expectEqual(5, calls);

    // The program sets one of ours. Its style can be changed, too.
    try k.setValue(.{ .font = .times_italic, .size = 20 });
    try expectEqual(5, calls);
    try expectEqual(all, k.shown.items.len);
    try expect(k.italic.value() and !k.bold.value());
    try expectEqual(20, k.size.value());
    if (k.italic.widget.reallyActive()) {
        k.italic.click();
        try expectEqual(flitz.Font.times, k.value().font);
    }
    const calls_before = calls;

    // Clicking on the row of the current one does not change it to another name for the same.
    try k.setValue(.{ .font = .helvetica });
    k.list.group.widget.doCallback();
    try expectEqual(flitz.Font.helvetica, k.value().font);
    try expectEqual(calls_before, calls);
    // It scrolls to the chosen one.
    const mono = (try app.fonts.get("Outline Mono")).?;
    try k.setValue(.{ .font = mono });
    try app.check();
    const area = &k.list.area;
    const h = @divTrunc(area.content.h, @as(i32, @intCast(all)));
    const y = h * @as(i32, @intCast(k.list.current.?.path()[0]));
    try expect(area.y <= y and y + h <= area.y + area.view.h);

    var p: flitz.FontChooser.Picker = undefined;
    try p.init("Font", .{ .font = beta });
    defer p.deinit();
    try p.window.show();
    try app.check();
    try expectEqual(beta, p.chooser.value().font);
}

test "drawing a part of letters that join" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useTestFont();
    const gpa = testing.allocator;
    // Seen, fatha, beh, lam, alef.
    const text = "\u{633}\u{64e}\u{628}\u{644}\u{627}";
    const size = 50;
    var pictures: [3]flitz.Surface = @splat(.{});
    for (&pictures) |*p| try p.resize(gpa, 200, 80);
    defer for (&pictures) |*p| p.deinit(gpa);
    const wide = try app.fonts.width(.helvetica, size, text);
    for (&pictures, 0..) |*p, i| {
        var c: flitz.Canvas = .init(gpa, p, &app.fonts);
        defer c.deinit();
        c.color = .white;
        c.fillRect(.init(0, 0, 200, 80));
        c.color = .black;
        c.font = .helvetica;
        c.size = size;
        switch (i) {
            0 => try c.drawTextLine(text, 20, 60),
            1 => try c.drawPart(text, 0, text.len, 20, 60, true),
            // The first letters are at the right.
            else => {
                var at: usize = 0;
                var right = 20 + wide;
                for ([_]usize{ 4, 6, text.len }) |end| {
                    const start = at;
                    var w: f32 = 0;
                    while (at < end) w += try app.fonts.widthAt(.helvetica, size, text, &at);
                    right -= w;
                    try c.drawPart(text, start, end, right, 60, true);
                }
                try testing.expectApproxEqAbs(20, right, 0.01);
            },
        }
    }
    try testing.expectEqualSlices(u32, pictures[0].pixels, pictures[1].pixels);
    try testing.expectEqualSlices(u32, pictures[0].pixels, pictures[2].pixels);
    // One for the letters that join, however often it is drawn.
    try expectEqual(1, app.fonts.looks.count());
}

test "editing Hindi and Thai" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useTestFont();
    // The font of the tests lacks the last one, which others usually have.
    if ((try app.fonts.find(.helvetica, 0xe33)).glyph == 0) return error.SkipZigTest;
    // Ka, virama, ssa, i; ta, aa; ko kai, mai tho, sara am.
    const text = "\u{915}\u{94d}\u{937}\u{93f}\u{924}\u{93e}\u{e01}\u{e49}\u{e33}";
    const stops = [_]usize{ 0, 12, 18, text.len };
    var at: usize = 0;
    for (stops[1..]) |end| {
        try expect(0 < try app.fonts.widthAt(.helvetica, 14, text, &at));
        while (at < end) try expectEqual(0, try app.fonts.widthAt(.helvetica, 14, text, &at));
    }
    const window: *flitz.Window = try .create(400, 200, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(0, 0, 400, 30), "");
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 40, 400, 150), "");
    try input.setText(text);
    try d.setText(text);
    try window.show();
    try s.headless.post(window, .focus_in);

    // The cursor goes from syllable to syllable.
    try expect(input.widget.takeFocus());
    input.select(0, 0);
    for (stops[1..]) |stop| {
        try press(&s, window, .right, "");
        try expectEqual(stop, input.cursor);
    }
    try press(&s, window, .left, "");
    try expectEqual(stops[2], input.cursor);
    try expect(d.group.widget.takeFocus());
    try hold(&s, window, .home, ctrl);
    for (stops[1..]) |stop| {
        try press(&s, window, .right, "");
        try expectEqual(stop, d.cursor);
    }
    // But single characters can be removed, to correct them.
    try press(&s, window, .backspace, "");
    try testing.expectEqualStrings(text[0 .. text.len - 3], d.buffer.text());
}

test "editing Burmese, Khmer, Sinhala and Tibetan" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "e.ttf", .data = @embedFile("testdata/shaping.ttf") });
    var s: Setup = undefined;
    try d.start(&s.headless);
    defer flitz.deinit();
    const font = (try app.fonts.get("Shaping")).?;
    // Nga above a ka, a ka with an asat; ka, coeng, ro, e; ka, virama, joiner, ya, e; ka, subjoined ya, u.
    const text = "\u{1004}\u{103a}\u{1039}\u{1000}\u{102c}\u{1000}\u{103a}" ++ "\u{1780}\u{17d2}\u{179a}\u{17c1}" ++
        "\u{d9a}\u{dca}\u{200d}\u{dba}\u{dd9}" ++ "\u{f40}\u{fb1}\u{f74}";
    const stops = [_]usize{ 0, 15, 21, 33, 48, text.len };
    var at: usize = 0;
    for (stops[1..]) |end| {
        try expect(0 < try app.fonts.widthAt(font, 14, text, &at));
        while (at < end) try expectEqual(0, try app.fonts.widthAt(font, 14, text, &at));
    }
    const window: *flitz.Window = try .create(400, 200, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(0, 0, 400, 30), "");
    const style: flitz.Style = .{ .parent = input.widget.style, .text_font = font };
    input.widget.style = &style;
    try input.setText(text);
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(input.widget.takeFocus());
    input.select(0, 0);
    for (stops[1..]) |stop| {
        try press(&s, window, .right, "");
        try expectEqual(stop, input.cursor);
    }
    try press(&s, window, .left, "");
    try expectEqual(stops[4], input.cursor);
    // Only the last sign of the syllable.
    try press(&s, window, .backspace, "");
    try testing.expectEqualStrings(text[0..45], input.text()[0..45]);
    try expectEqual(text.len - 3, input.text().len);
}

test "Tibetan syllables next to each other" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "e.ttf", .data = @embedFile("testdata/shaping.ttf") });
    var s: Setup = undefined;
    try d.start(&s.headless);
    defer flitz.deinit();
    const font = (try app.fonts.get("Shaping")).?;
    // The dot is closer to a da before it, and to a ka after it. The second da is another letter.
    const ka = "\u{f40}";
    const da = "\u{f51}";
    const dot = "\u{f0b}";
    const Case = struct { []const u8, []const f32 };
    // In both orders, as they are remembered.
    for ([_]Case{
        .{ da ++ dot, &.{ 1030, 1590 } },
        .{ ka ++ dot, &.{ 1090, 1590 } },
        .{ dot ++ ka, &.{ 1557, 1090 } },
        .{ dot ++ da, &.{ 1590, 1100 } },
        .{ da ++ dot, &.{ 1030, 1590 } },
        .{ da ++ dot ++ da ++ dot, &.{ 1030, 1557, 1090, 1590 } },
        .{ ka ++ dot ++ ka ++ dot ++ da, &.{ 1090, 1557, 1090, 1590, 1100 } },
    }) |case| {
        var at: usize = 0;
        for (case[1]) |w| try testing.expectApproxEqAbs(w, try app.fonts.widthAt(font, 1000, case[0], &at), 0.01);
        try expectEqual(case[0].len, at);
        // From the end, where nothing was shaped ahead.
        app.fonts.forgetGlyphs();
        var n = case[1].len;
        while (0 < n) {
            n -= 1;
            at = 3 * n;
            try testing.expectApproxEqAbs(case[1][n], try app.fonts.widthAt(font, 1000, case[0], &at), 0.01);
        }
        try testing.expectApproxEqAbs(case[1][0], try app.fonts.widthOfPart(font, 1000, case[0], 0, 3), 0.01);
    }
    // More than is remembered, and text that is too long to know its neighbors.
    var random: std.Random.DefaultPrng = .init(5);
    var text: [3 * 3000]u8 = undefined;
    for (0..3000) |i| @memcpy(text[3 * i ..][0..3], if (i & 1 != 0) dot else if (random.random().boolean()) ka else da);
    const width = try app.fonts.width(font, 14, &text);
    try expectEqual(width, try app.fonts.width(font, 14, &text));
    app.fonts.forgetGlyphs();
    try expectEqual(width, try app.fonts.width(font, 14, &text));

    // Each word of a help text is measured by itself.
    const window: *flitz.Window = try .create(900, 200, "test");
    defer window.destroy();
    const help: *flitz.HelpView = try .create(&window.group, .init(0, 0, 900, 200), "");
    const style: flitz.Style = .{ .parent = help.group.widget.style, .text_font = font };
    help.group.widget.style = &style;
    try help.setText(ka ++ dot ++ ka ++ dot ++ da);
    try window.show();
    try s.headless.post(window, .focus_in);
    try flitz.app.flush();
    var total: f32 = 0;
    for (help.pieces.items) |p| total += p.w;
    const size = help.group.widget.style.get(.text_size);
    try testing.expectApproxEqAbs(6427 * size / 1000, total, 0.01);
}

test "editing Hebrew and Arabic at random" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 300, "test");
    defer window.destroy();
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, 200, 140), "");
    d.setWrap(true, 0);
    const input: *flitz.Input = try .create(&window.group, .init(0, 150, 200, 140), "");
    input.kind = .word_wrap;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const typed = [_][]const u8{ "a", "b ", " ", "1", "(", ")", "\t", "\u{5d0}", "\u{5d1}", "\u{5b8}", "\u{644}", "\u{627}", "\u{628}", "\u{64e}", "\u{202b}", "\u{2069}", "\n", "\u{915}", "\u{930}\u{94d}", "\u{93f}", "\u{200d}", "\u{e01}", "\u{e49}", "\u{e33}", "\u{6f22}", "\xd7" };
    const keys = [_]flitz.event.Key{ .left, .right, .up, .down, .home, .end, .backspace, .delete };
    var prng: std.Random.DefaultPrng = .init(11);
    const random = prng.random();
    for ([_]*flitz.Widget{ &d.group.widget, &input.widget }) |w| {
        try expect(w.takeFocus());
        for (0..1500) |_| {
            switch (random.uintLessThan(u8, 10)) {
                0...4 => if (w == &input.widget) try input.insert(typed[random.uintLessThan(usize, typed.len)]) else try d.insert(typed[random.uintLessThan(usize, typed.len)]),
                5 => try single(&s, window, random.uintLessThan(u8, 180), w.rect.y + random.uintLessThan(u8, 130), .{ .shift = random.boolean() }),
                else => try hold(&s, window, keys[random.uintLessThan(usize, keys.len)], .{ .shift = random.uintLessThan(u8, 4) == 0, .ctrl = random.uintLessThan(u8, 6) == 0 }),
            }
            try app.check();
        }
    }
    // To the end and back, by the arrow keys alone.
    for ([_]*flitz.Widget{ &d.group.widget, &input.widget }) |w| {
        const text = "abc \u{5d0}\u{5d1}\u{5d2} def\n\u{5d0}\u{5d1} abc \u{5d2}\u{5d3} \u{5d4}\u{5d5}\u{5d6}\u{5d7} \u{5d8}\u{5d9}\u{5da}\u{5db} \u{5dc}\u{5dd}\u{5de}\u{5df} \u{5e0}\u{5e1}\nx";
        try d.setText(text);
        try input.setText(text);
        input.select(0, 0);
        try expect(w.takeFocus());
        const cursor = if (w == &input.widget) &input.cursor else &d.cursor;
        // The middle line is written from right to left, so there the left key goes on.
        var steps: usize = 0;
        while (cursor.* < text.len) : (steps += 1) {
            try expect(steps < 200);
            const middle = std.mem.indexOfScalar(u8, text[0..cursor.*], '\n') != null and std.mem.indexOfScalarPos(u8, text, cursor.*, '\n') != null;
            try press(&s, window, if (middle) .left else .right, "");
        }
        steps = 0;
        while (0 < cursor.*) : (steps += 1) {
            try expect(steps < 200);
            const middle = std.mem.indexOfScalar(u8, text[0..cursor.*], '\n') != null and std.mem.indexOfScalarPos(u8, text, cursor.*, '\n') != null;
            try press(&s, window, if (middle) .right else .left, "");
        }
    }
}

test "labels and pages from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 300, "test");
    defer window.destroy();
    const v: *flitz.HelpView = try .create(&window.group, .init(0, 0, 400, 300), "");
    try v.setText("<p>\u{5d0}\u{5d1} \u{5d2} ab cd<ul><li>\u{5d3}</ul><p dir=ltr>\u{5d0} x<p align=left>\u{5d0}<p dir=rtl>ab");
    try window.show();
    try app.check();
    const all = v.pieces.items;
    const line = all[v.lines.items[0].first..v.lines.items[0].last];
    // The first word is at the right edge, and those in English go from left to right.
    const edge = line[0].x + line[0].w;
    try expect(line[2].x < line[0].x and line[6].x < line[2].x and line[4].x < line[6].x);
    try expect(380 - 2 * 3 - 20 < edge);
    // The bullet is right of its text.
    const item = all[v.lines.items[1].first..v.lines.items[1].last];
    try expect(item[1].x + item[1].w < item[0].x);
    try expect(all[v.lines.items[2].first].x == 0);
    try expect(all[v.lines.items[3].first].x == 0);
    try expect(300 < all[v.lines.items[4].first].x);

    // As wide as in any other order, and commands do not disturb it.
    const flags: flitz.Flags = .{ .align_wrap = true };
    const a = try flitz.label.measureWith(.helvetica, 14, "\u{5d0}\u{5d1} ab @b;\u{5d2}@n; &cd", 1000, flags);
    const b = try flitz.label.measureWith(.helvetica, 14, "cd @b;\u{5d2}@n; ab \u{5d0}\u{5d1}", 1000, flags);
    try expect(@abs(a.w - b.w) <= 1 and a.h == b.h);
}

/// Cells are "row,column". Remembers which were asked for.
const TestTable = struct {
    count: usize,
    heights: ?[]const i32 = null,
    asked: usize = 0,
    last_row: usize = 0,
    last_column: usize = 0,
    text: [40]u8 = undefined,
    special: ?[2]usize = null,

    fn from(context: *anyopaque) *TestTable {
        return @ptrCast(@alignCast(context));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).count;
    }
    fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const m = from(context);
        m.asked += 1;
        m.last_row = @max(m.last_row, row);
        m.last_column = @max(m.last_column, column);
        const text = std.fmt.bufPrint(&m.text, "{d},{d}", .{ row, column }) catch unreachable;
        if (m.special) |s| if (s[0] == row and s[1] == column) return .{ .text = "a\tb\n@c", .color = .rgb(1, 2, 3) };
        return .{ .text = text };
    }
    fn height(context: *anyopaque, row: usize) i32 {
        return from(context).heights.?[row];
    }
    fn source(m: *TestTable) flitz.Table.Source {
        const even: *const flitz.Table.Source.VTable = &.{ .rows = rows, .cell = cell };
        const uneven: *const flitz.Table.Source.VTable = &.{ .rows = rows, .cell = cell, .height = height };
        return .{ .context = m, .vtable = if (m.heights == null) even else uneven };
    }
};

fn rowsSelected(t: *const flitz.Table, buffer: []usize) []usize {
    var n: usize = 0;
    var it = t.nextSelected(0);
    while (it) |row| : (it = t.nextSelected(row + 1)) {
        buffer[n] = row;
        n += 1;
    }
    return buffer[0..n];
}

test "a table only asks for the cells that are seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 1_000_000 };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    t.row_height = 20;
    var columns: [100]flitz.Table.Column = @splat(.{ .width = 100 });
    try t.setColumns(&columns);
    try t.setSource(model.source());
    _ = try t.group.widget.measure();
    try expectEqual(0, model.asked);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Once for each cell.
    const most = 10 * 3;
    model.asked = 0;
    t.group.widget.redraw();
    try app.check();
    try expectEqual(most, model.asked);
    try expect(model.last_row < 10 and model.last_column < 3);
    // Anywhere in it.
    model.asked = 0;
    t.reveal(500_000);
    try app.check();
    try expect(model.asked <= most and 500_000 <= model.last_row and model.last_row < 500_010);
    t.area.scrollBy(1000, 0);
    try app.check();
    try expect(10 <= model.last_column and model.last_column < 14);
    // The keys, too.
    model.asked = 0;
    try hold(&s, window, .end, .{});
    try expectEqual(999_999, t.current.?);
    try hold(&s, window, .up, .{});
    try expectEqual(999_998, t.current.?);
    try expect(model.asked <= 2 * most);
    // More than there are pixels for does no harm.
    model.count = 60_000_000;
    try t.rowsChanged();
    try app.check();
    try expectEqual(999_998, t.current.?);
    try expect(1 << 29 < t.full_height and t.full_height <= 1 << 30);
    try hold(&s, window, .end, .{});
    try expectEqual(t.shown - 1, t.current.?);
    try expect(t.shown < 60_000_000);
    t.reveal(59_999_999);
    try app.check();
}

test "colors in a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 5, .special = .{ 1, 1 } };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    t.row_height = 20;
    t.stripe_color = .rgb(9, 9, 9);
    try t.setColumns(&.{ .{ .width = 100 }, .{ .width = 100, .color = .rgb(7, 7, 7) } });
    try t.setSource(model.source());
    _ = t.selectOnly(3);
    try window.show();
    try app.check();
    const v = t.area.view;
    // At the upper left corner of a cell there is no text.
    const Look = struct { row: i32, x: i32, color: flitz.Color };
    for ([_]Look{
        .{ .row = 0, .x = 1, .color = .white },
        .{ .row = 1, .x = 1, .color = .rgb(9, 9, 9) },
        .{ .row = 0, .x = 101, .color = .rgb(7, 7, 7) },
        // The cell goes before the column, and the selection before all.
        .{ .row = 1, .x = 101, .color = .rgb(1, 2, 3) },
        .{ .row = 3, .x = 1, .color = .windows_blue },
        .{ .row = 3, .x = 101, .color = .windows_blue },
        // Right of the columns and below the rows.
        .{ .row = 1, .x = 201, .color = .rgb(9, 9, 9) },
        .{ .row = 5, .x = 101, .color = .white },
    }) |look| {
        const pixel = window.surface.at(@intCast(v.x + look.x), @intCast(v.y + 20 * look.row + 1));
        try expectEqual(look.color.pixel(), pixel & 0xffffff);
    }
    t.setColumnColors(1, .rgb(5, 5, 5), null);
    try app.check();
    try expectEqual(0x050505, window.surface.at(@intCast(v.x + 101), @intCast(v.y + 1)) & 0xffffff);
}

test "selecting and copying rows of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 100, .special = .{ 4, 0 } };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    t.row_height = 20;
    t.multiple = true;
    try t.setColumns(&.{ .{ .width = 100 }, .{ .width = 100 } });
    try t.setSource(model.source());
    t.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.area.view.x + 110;
    const y = t.area.view.y + 10;
    var buffer: [100]usize = undefined;

    calls = 0;
    try single(&s, window, x, y + 40, .{});
    try expectEqual(1, calls);
    try expectEqual(.selected, t.reason);
    try expectEqual(1, t.chosen_column);
    try single(&s, window, x, y + 80, .{ .shift = true });
    try expectEqualSlices(usize, &.{ 2, 3, 4 }, rowsSelected(t, &buffer));
    try single(&s, window, x, y + 60, ctrl);
    try expectEqualSlices(usize, &.{ 2, 4 }, rowsSelected(t, &buffer));
    // Tabs and lines within a cell would make more cells of it.
    const text = try t.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try testing.expectEqualStrings("2,0\t2,1\na b @c\t4,1\n", text);
    try hold(&s, window, .char('c'), ctrl);
    try testing.expectEqualStrings(text, s.headless.clipboards.get(.clipboard).items);

    // Rows come and go, and the same ones stay selected.
    model.count = 103;
    try t.rowsInserted(3, 3);
    try expectEqualSlices(usize, &.{ 2, 7 }, rowsSelected(t, &buffer));
    try expectEqual(6, t.current.?);
    model.count = 101;
    try t.rowsRemoved(0, 2);
    try expectEqualSlices(usize, &.{ 0, 5 }, rowsSelected(t, &buffer));
    model.count = 98;
    try t.rowsRemoved(3, 3);
    try expectEqualSlices(usize, &.{0}, rowsSelected(t, &buffer));
    try expectEqual(3, t.current.?);
    model.count = 1;
    try t.rowsChanged();
    try expectEqual(null, t.current);

    model.count = 100;
    try t.rowsChanged();
    _ = t.selectOnly(null);
    calls = 0;
    try hold(&s, window, .char('a'), ctrl);
    try expectEqual(100, rowsSelected(t, &buffer).len);
    try expectEqual(1, calls);
    try hold(&s, window, .char('a'), .{ .ctrl = true, .shift = true });
    try expectEqual(0, rowsSelected(t, &buffer).len);
    try hold(&s, window, .home, .{});
    try hold(&s, window, .down, .{ .shift = true });
    try hold(&s, window, .down, ctrl);
    try expectEqualSlices(usize, &.{ 0, 1 }, rowsSelected(t, &buffer));
    try hold(&s, window, .char(' '), .{});
    try expectEqualSlices(usize, &.{ 0, 1, 2 }, rowsSelected(t, &buffer));
    try hold(&s, window, .page_down, .{});
    try expect(8 < t.current.? and 0 < t.area.y);

    // A double click, after which the table may be gone.
    try app.check();
    t.multiple = false;
    _ = t.selectOnly(null);
    t.area.scrollTo(0, 0);
    try app.check();
    t.group.widget.when = .{ .not_changed = true };
    t.group.widget.setCallback(destroyIt, null);
    try s.headless.click(window, x, y);
    try app.check();
    try s.headless.click(window, x, y);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
}

test "dragging the rows of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 260, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 440, 200), 5);
    const t = orders.table;
    for (orders.list.items, "abcde") |*order, name| order.name = name;
    t.row_height = 24;
    const field: *flitz.Input = try .create(&window.group, .init(0, 210, 440, 40), "");
    field.kind = .multiline;
    t.group.widget.setCallback(countCall, null);
    const Own = struct {
        has: bool = true,
        count: usize = 0,
        fn start(context: *anyopaque, from: *flitz.Table) !bool {
            const own: *@This() = @ptrCast(@alignCast(context));
            own.count += 1;
            if (!own.has) return false;
            var text: [10]u8 = undefined;
            var len: usize = 0;
            var it = from.nextSelected(0);
            while (it) |i| : (it = from.nextSelected(i + 1)) {
                text[len] = Orders.from(from.source.?.context).list.items[i].name;
                len += 1;
            }
            try app.startDrag(&from.group.widget, text[0..len]);
            return true;
        }
    };
    var own: Own = .{};
    t.dragging = .{ .context = &own, .start = Own.start };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.area.view.x + 8;
    const y = t.area.view.y + 12;
    const to = [2]i32{ 100, 230 };

    // One: it is selected, and goes along.
    calls = 0;
    try carry(&s, window, .{ x, y + 24 }, to, .{});
    try expectText("b", field.text());
    try expectEqual(1, t.current.?);
    try expectEqual(1, calls);
    // The program has nothing to drag, so it goes on selecting.
    own.has = false;
    try carry(&s, window, .{ x, y + 24 }, .{ x + 9, y + 72 }, .{});
    try expectEqual(3, t.current.?);
    try expectEqual(2, own.count);
    own.has = true;

    // Several: at first the mouse selects them.
    t.multiple = true;
    try t.rowsChanged();
    try app.check();
    _ = t.selectOnly(null);
    try field.setText("");
    try carry(&s, window, .{ x, y }, .{ x + 9, y + 48 }, .{});
    try expectEqual(2, own.count);
    try expect(t.isSelected(0) and t.isSelected(1) and t.isSelected(2) and !t.isSelected(3));
    try carry(&s, window, .{ x, y + 24 }, to, .{});
    try expectText("abc", field.text());
    try expect(t.isSelected(0) and t.isSelected(2));
    // A click alone leaves only this one, with one callback.
    calls = 0;
    try single(&s, window, x, y + 24, .{});
    try expect(!t.isSelected(0) and t.isSelected(1) and !t.isSelected(2));
    try expectEqual(1, calls);
    // The same at the release, also when a drag has changed the row.
    t.group.widget.when = .{ .release = true };
    t.multiple = false;
    calls = 0;
    try field.setText("");
    try carry(&s, window, .{ x, y + 72 }, to, .{});
    try expectText("d", field.text());
    try expectEqual(1, calls);
    // The edges in the header still move, and a double click still edits.
    const dragged = own.count;
    try carry(&s, window, .{ t.area.view.x + t.columnWidth(0), t.heads.strip.y + 5 }, .{ t.area.view.x + 70, t.heads.strip.y + 5 }, .{});
    try expectEqual(dragged, own.count);
    try expectEqual(70, t.columnWidth(0));
    for (0..2) |_| try s.headless.click(window, x, y + 72);
    try app.check();
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 0 }, t.editing.?);
}

fn labelsOf(b: *flitz.Browser, buffer: []u8) ![]const u8 {
    var n: usize = 0;
    var it = try b.first();
    while (it) |m| : (it = try b.next(m)) {
        const text = std.fmt.bufPrint(buffer[n..], "{d}{s} ", .{ m.level, (try b.item(m)).label }) catch unreachable;
        n += text.len;
    }
    return buffer[0..n];
}

test "putting the rows of a tree elsewhere" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 300, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 300), "");
    b.row_height = 20;
    for ([_][]const u8{ "p/a", "p/b", "q/c", "d", "e" }) |path| _ = try b.add(path);
    b.moving = .own_rows;
    b.group.widget.when = .{ .release = true };
    b.group.widget.setCallback(countCall, null);
    _ = try b.setOpen(.init(&.{0}), true);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    try expectText("0p 1a 1b 0q 0d 0e ", try labelsOf(b, &buffer));
    const x = 100;
    const top = b.area.view.y;

    // "e" in front of "p".
    calls = 0;
    try holdTo(&s, window, .{ x, top + 110 }, .{ x, top + 2 });
    try expect(b.landing != null and b.landing.?.h == 0 and b.landing.?.y == 0);
    // There is a line.
    const ink = flitz.Browser.default_style.get(.selection_color).pixel();
    try expectEqual(ink, window.surface.at(150, @intCast(top)));
    try mouse(&s, window, x, top + 2, false);
    try expect(b.landing == null);
    try expectText("0e 0p 1a 1b 0q 0d ", try labelsOf(b, &buffer));
    try expectText("e", try currentLabel(b));
    try expectEqual(1, calls);
    // Now "d" into "q", which was closed, and "a" after it in there.
    try holdTo(&s, window, .{ x, top + 110 }, .{ x, top + 90 });
    try expectEqual(20, b.landing.?.h);
    try expectEqual(ink, window.surface.at(150, @intCast(top + 80)));
    try mouse(&s, window, x, top + 90, false);
    try expectText("0e 0p 1a 1b 0q 1c 1d ", try labelsOf(b, &buffer));
    try expectText("d", try currentLabel(b));
    try carry(&s, window, .{ x, top + 50 }, .{ x, top + 138 }, .{});
    try expectText("0e 0p 1b 0q 1c 1d 1a ", try labelsOf(b, &buffer));
    // Farther out it is after the parent.
    try carry(&s, window, .{ x, top + 130 }, .{ b.area.view.x + 5, top + 138 }, .{});
    try expectText("0e 0p 1b 0q 1c 1d 0a ", try labelsOf(b, &buffer));
    // Below all rows, and with all that is in it.
    try carry(&s, window, .{ x, top + 30 }, .{ x, top + 220 }, .{});
    try expectText("0e 0q 1c 1d 0a 0p 1b ", try labelsOf(b, &buffer));

    // Not into itself, not where it is, and not beside the browser.
    const before = try testing.allocator.dupe(u8, try labelsOf(b, &buffer));
    defer testing.allocator.free(before);
    for ([_][2]i32{ .{ x, top + 30 }, .{ x, top + 45 }, .{ x, top + 22 }, .{ x, top + 2 + 60 }, .{ 250, top + 2 } }) |to| {
        try holdTo(&s, window, .{ x, top + 30 }, to);
        if (b.landing) |l| std.debug.print("{any} {any}\n", .{ to, l.to.path() });
        try expect(b.landing == null);
        try mouse(&s, window, to[0], to[1], false);
    }
    try expectText(before, try labelsOf(b, &buffer));
    // The escape key ends it, and then moving on does nothing.
    try holdTo(&s, window, .{ x, top + 10 }, .{ x, top + 220 });
    try expect(b.landing != null);
    try press(&s, window, .escape, "");
    try expect(b.landing == null);
    try moveTo(&s, window, x, top + 200);
    try expect(b.landing == null);
    try mouse(&s, window, x, top + 200, false);
    try expectText(before, try labelsOf(b, &buffer));
    try expectText("e", try currentLabel(b));

    // Several, some of them inside of others. They go in the order in which they are.
    b.multiple = true;
    _ = try b.selectOnly(null);
    for ([_]flitz.Browser.Mark{ .init(&.{0}), .init(&.{1}), .init(&.{ 1, 1 }), .init(&.{ 3, 0 }) }) |m| _ = try b.setSelected(m, true);
    try carry(&s, window, .{ x, top + 10 }, .{ x, top + 98 }, .{});
    try expectText("0a 0e 0q 1c 1d 0b 0p ", try labelsOf(b, &buffer));
    try expectText("e", try currentLabel(b));
    try expect(try b.isSelected(.init(&.{3})) and !try b.isSelected(.init(&.{0})));
    // What the program does not accept.
    const Own = struct {
        fn move(_: ?*anyopaque, browser: *flitz.Browser, to: flitz.Browser.Mark) !void {
            try browser.moveSelected(to);
        }
        fn accepts(_: ?*anyopaque, _: *flitz.Browser, to: flitz.Browser.Mark) bool {
            return to.level == 0;
        }
    };
    b.multiple = false;
    b.moving = .{ .move = Own.move, .accepts = Own.accepts };
    b.setCurrent(null);
    try holdTo(&s, window, .{ x, top + 10 }, .{ x, top + 50 });
    try expect(b.landing == null);
    try moveTo(&s, window, x, top + 42);
    try expect(b.landing != null);
    try mouse(&s, window, x, top + 42, false);
    try expectText("0e 0a 0q 1c 1d 0b 0p ", try labelsOf(b, &buffer));
}

test "moving rows with the keyboard" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 300, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 90), "");
    b.row_height = 20;
    for ([_][]const u8{ "p/a", "p/b", "c", "d", "e" }) |path| _ = try b.add(path);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(b.group.widget.takeFocus());
    const alt: flitz.event.Modifiers = .{ .alt = true };
    var buffer: [200]u8 = undefined;
    _ = try b.selectOnly(.init(&.{3}));
    // Only if the program wants it.
    try hold(&s, window, .up, alt);
    try expectText("0p 0c 0d 0e ", try labelsOf(b, &buffer));
    b.moving = .own_rows;
    const Step = struct { flitz.event.Key, []const u8 };
    for ([_]Step{
        .{ .up, "0p 0c 0e 0d " },
        .{ .up, "0p 0e 0c 0d " },
        // Into the one before it, which opens.
        .{ .right, "0p 1a 1b 1e 0c 0d " },
        .{ .right, "0p 1a 1b 1e 0c 0d " },
        .{ .up, "0p 1a 1e 1b 0c 0d " },
        .{ .up, "0p 1e 1a 1b 0c 0d " },
        .{ .up, "0p 1e 1a 1b 0c 0d " },
        .{ .down, "0p 1a 1e 1b 0c 0d " },
        .{ .left, "0p 1a 1b 0e 0c 0d " },
        .{ .left, "0p 1a 1b 0e 0c 0d " },
        .{ .down, "0p 1a 1b 0c 0e 0d " },
        .{ .down, "0p 1a 1b 0c 0d 0e " },
        .{ .down, "0p 1a 1b 0c 0d 0e " },
    }, 0..) |step, i| {
        errdefer std.debug.print("step {d}\n", .{i});
        if (i == 0) _ = b.setCurrent(.init(&.{3}));
        try hold(&s, window, step[0], alt);
        try expectText(step[1], try labelsOf(b, &buffer));
        try expectText("e", try currentLabel(b));
        try expect(b.group.widget.isFocused());
    }
    // It can be seen.
    try expect(100 + 20 - b.area.view.h <= b.area.y);
    // From right to left the other key goes in.
    app.setRightToLeft(true);
    for (0..2) |_| try hold(&s, window, .up, alt);
    try hold(&s, window, .left, alt);
    try expectText("0p 1a 1b 1e 0c 0d ", try labelsOf(b, &buffer));
    app.setRightToLeft(false);
    // Several are brought together.
    b.multiple = true;
    _ = try b.selectOnly(.init(&.{ 0, 1 }));
    _ = try b.setSelected(.init(&.{2}), true);
    try hold(&s, window, .up, alt);
    try expectText("0p 1b 1d 1a 1e 0c ", try labelsOf(b, &buffer));

    // Also what a program moves by itself comes into view.
    const Far = struct {
        fn move(_: ?*anyopaque, browser: *flitz.Browser, _: flitz.Browser.Mark) !void {
            browser.setCurrent(.init(&.{1}));
        }
    };
    b.multiple = false;
    _ = try b.selectOnly(.init(&.{ 0, 1 }));
    b.moving = .{ .move = Far.move };
    b.area.scrollTo(0, 0);
    try app.check();
    try expectEqual(0, b.area.y);
    try hold(&s, window, .up, alt);
    try expectEqual(120 - b.area.view.h, b.area.y);

    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 100, 440, 100), 20);
    const t = orders.table;
    t.row_height = 24;
    const Own = struct {
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
    };
    try app.check();
    try expect(t.group.widget.takeFocus());
    _ = t.selectOnly(1);
    try hold(&s, window, .down, alt);
    try expectEqual(1, orders.list.items[1].number);
    t.moving = .{ .context = &orders, .move = Own.move };
    try hold(&s, window, .down, alt);
    try expectEqual(1, orders.list.items[2].number);
    for (0..3) |_| try hold(&s, window, .up, alt);
    try expectEqual(1, orders.list.items[0].number);
    try expectEqual(0, orders.list.items[1].number);
    for (0..25) |_| try hold(&s, window, .down, alt);
    // The table keeps the key at the end, so that nothing else gets it.
    app.current.key = .down;
    app.current.modifiers = alt;
    try expect(t.group.widget.handle(.key));
    try expectEqual(1, orders.list.items[19].number);
    try expectEqual(19, t.current.?);
    try expectEqual(t.area.content.h - t.area.view.h, t.area.y);
    // Alone these keys still only go from row to row.
    try hold(&s, window, .up, .{});
    try expectEqual(18, t.current.?);
    try expectEqual(1, orders.list.items[19].number);
    t.setSorted(.{ .column = 0 });
    try app.check();
    const number = orders.list.items[5].number;
    _ = t.selectOnly(5);
    try hold(&s, window, .down, alt);
    try expectEqual(number, orders.list.items[5].number);
    t.setSorted(null);
    t.multiple = true;
    try t.rowsChanged();
    try app.check();
    _ = t.selectOnly(3);
    _ = t.setSelected(5, true);
    const numbers = [_]u32{ orders.list.items[3].number, orders.list.items[5].number };
    try hold(&s, window, .down, alt);
    try expect(t.isSelected(5) and t.isSelected(6) and !t.isSelected(3));
    for (numbers, orders.list.items[5..7]) |wanted, order| try expectEqual(wanted, order.number);
}

test "moving rows from one browser to another" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(420, 300, "test");
    defer window.destroy();
    const a: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    // Within another group.
    const inner: *flitz.Group = try .create(&window.group, .init(210, 10, 210, 200), "");
    const b: *flitz.Browser = try .create(inner, .init(10, 0, 200, 200), "");
    const field: *flitz.Input = try .create(&window.group, .init(0, 270, 420, 24), "");
    for ([_]*flitz.Browser{ a, b }) |list| {
        list.row_height = 20;
        list.multiple = true;
        list.moving = .own_rows;
        list.group.widget.when = .{ .release = true };
        list.group.widget.setCallback(countCall, null);
    }
    for ([_][]const u8{ "p/x", "p/y", "c", "d", "e" }) |path| _ = try a.add(path);
    for ([_][]const u8{ "1", "2", "q/3" }) |path| _ = try b.add(path);
    _ = try a.setOpen(.init(&.{0}), true);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    const top = a.area.view.y;
    const x = 100;
    const bx = 320;
    const by = 10 + b.area.view.y;

    // Not unless it receives them.
    _ = try a.selectOnly(.init(&.{1}));
    try holdTo(&s, window, .{ x, top + 70 }, .{ bx, by + 18 });
    try expect(a.landing == null and b.landing == null);
    try mouse(&s, window, bx, by + 18, false);
    try expectText("01 02 0q ", try labelsOf(b, &buffer));

    // Two that are not together. The line is only in the other one.
    b.receiving = .own_rows;
    _ = try a.selectOnly(.init(&.{ 0, 1 }));
    _ = try a.setSelected(.init(&.{2}), true);
    _ = try b.selectOnly(.init(&.{0}));
    calls = 0;
    try holdTo(&s, window, .{ x, top + 90 }, .{ x, top + 2 });
    try expect(a.landing != null);
    try moveTo(&s, window, bx, by + 18);
    try expect(a.landing == null);
    try expectEqual(20, b.landing.?.y);
    const ink = flitz.Browser.default_style.get(.selection_color).pixel();
    try expectEqual(ink, window.surface.at(bx + 50, @intCast(by + 20)));
    // Back, and there again.
    try moveTo(&s, window, x, top + 2);
    try expect(a.landing != null and b.landing == null);
    try expect(ink != window.surface.at(bx + 50, @intCast(by + 20)));
    try moveTo(&s, window, bx, by + 18);
    try expectEqual(0, calls);
    try mouse(&s, window, bx, by + 18, false);
    try expectText("0p 1x 0c 0e ", try labelsOf(a, &buffer));
    try expectText("01 0y 0d 02 0q ", try labelsOf(b, &buffer));
    try expectText("y", try currentLabel(b));
    try expect(a.current == null and b.landing == null);
    try expect(try b.isSelected(.init(&.{1})) and try b.isSelected(.init(&.{2})) and !try b.isSelected(.init(&.{0})));
    try expect(b.group.widget.containsOptional(app.focus()));
    try expectEqual(2, calls);

    // Into a parent that was closed, with all that is in it.
    _ = try a.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ x, top + 10 }, .{ bx, by + 90 }, .{});
    try expectText("0c 0e ", try labelsOf(a, &buffer));
    try expectText("01 0y 0d 02 0q 13 1p 2x ", try labelsOf(b, &buffer));
    // There is no way back, as the first one receives nothing.
    _ = try b.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ bx, by + 10 }, .{ x, top + 10 }, .{});
    try expectText("0c 0e ", try labelsOf(a, &buffer));

    // Only one can be selected.
    a.receiving = .own_rows;
    a.multiple = false;
    _ = try b.selectOnly(.init(&.{0}));
    _ = try b.setSelected(.init(&.{1}), true);
    try carry(&s, window, .{ bx, by + 10 }, .{ x, top + 150 }, .{});
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));
    try expectText("1", try currentLabel(a));
    a.multiple = true;

    // The escape key, and beside both.
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 2 });
    try expect(b.landing != null);
    try press(&s, window, .escape, "");
    try expect(b.landing == null);
    try moveTo(&s, window, bx, by + 18);
    try expect(b.landing == null);
    try mouse(&s, window, bx, by + 18, false);
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 2 });
    try moveTo(&s, window, bx, 240);
    try expect(b.landing == null);
    try mouse(&s, window, bx, 240, false);
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));

    // Dragging out only begins outside of the window, unless nothing else receives rows.
    const Own = struct {
        var refused: u32 = 0;
        var drags: u32 = 0;
        fn drag(_: *anyopaque, browser: *flitz.Browser) !bool {
            drags += 1;
            try app.startDrag(&browser.group.widget, "dragged");
            return true;
        }
        fn accepts(_: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) bool {
            if (other.browser == browser or to.level == 0) return true;
            refused += 1;
            return false;
        }
        fn receive(_: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) !void {
            try browser.takeSelected(other.browser, to);
        }
        fn destroyOther(_: *flitz.Widget, data: ?*anyopaque) void {
            const other: *flitz.Browser = @ptrCast(@alignCast(data.?));
            other.group.widget.destroy();
        }
    };
    a.dragging = .{ .context = a, .start = Own.drag };
    try holdTo(&s, window, .{ x, top + 10 }, .{ x, 280 });
    try expectText("", field.text());
    try expectEqual(0, Own.drags);
    try moveTo(&s, window, bx, by + 2);
    try expect(b.landing != null);
    try moveTo(&s, window, bx, -20);
    try expectEqual(1, Own.drags);
    try expect(b.landing == null);
    try mouse(&s, window, bx, -20, false);
    b.receiving = null;
    try carry(&s, window, .{ x, top + 10 }, .{ x, 280 }, .{});
    try expectText("dragged", field.text());
    a.dragging = null;

    // Not where the program does not want them.
    b.receiving = .{ .receive = Own.receive, .accepts = Own.accepts };
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 70 });
    try expect(b.landing == null and 0 < Own.refused);
    try mouse(&s, window, bx, by + 70, false);
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));

    // Hidden, or gone, while the rows are over it.
    try holdTo(&s, window, .{ x, top + 10 }, .{ bx, by + 2 });
    inner.widget.hide();
    try moveTo(&s, window, bx, by + 3);
    try expect(b.landing == null);
    inner.widget.show();
    try moveTo(&s, window, bx, by + 2);
    try expect(b.landing != null);
    a.group.widget.hide();
    try expect(b.landing == null);
    try mouse(&s, window, bx, by + 2, false);
    a.group.widget.show();
    try expectText("0c 0e 01 0y ", try labelsOf(a, &buffer));

    // The callback of either may destroy the other one.
    a.group.widget.when = .{ .changed = true };
    b.group.widget.when = .{ .changed = true };
    b.receiving = .own_rows;
    try app.check();
    const c: *flitz.Browser = try .create(&window.group, .init(0, 205, 200, 60), "");
    c.row_height = 20;
    c.receiving = .own_rows;
    window.group.widget.redraw();
    try app.check();
    calls = 0;
    a.group.widget.setCallback(Own.destroyOther, c);
    _ = try a.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ x, top + 10 }, .{ x, 220 }, .{});
    try expectText("0e 01 0y ", try labelsOf(a, &buffer));
    a.group.widget.setCallback(countCall, null);
    b.group.widget.setCallback(Own.destroyOther, a);
    _ = try a.selectOnly(.init(&.{0}));
    try carry(&s, window, .{ x, top + 10 }, .{ bx, by + 2 }, .{});
    try expectEqual(1, calls);
    try expectText("e", try currentLabel(b));
}

test "moving rows to another list with the keyboard" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(420, 300, "test");
    defer window.destroy();
    const a: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    const b: *flitz.Browser = try .create(&window.group, .init(210, 0, 200, 200), "");
    const Own = struct {
        var refused: enum { nothing, inside, all } = .nothing;
        fn accepts(_: ?*anyopaque, _: *flitz.Browser, _: flitz.RowList, to: flitz.Browser.Mark) bool {
            return switch (refused) {
                .nothing => true,
                .inside => to.level == 0,
                .all => false,
            };
        }
        fn receive(_: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) !void {
            try browser.takeSelected(other.browser, to);
        }
    };
    const put: flitz.Browser.Receiving = .{ .receive = Own.receive, .accepts = Own.accepts };
    for ([_]*flitz.Browser{ a, b }) |list| {
        list.row_height = 20;
        list.multiple = true;
        list.moving = .own_rows;
        list.group.widget.when = .{ .release = true };
        list.group.widget.setCallback(countCall, null);
    }
    for ([_][]const u8{ "1", "2", "3", "4", "5" }) |path| _ = try a.add(path);
    for ([_][]const u8{ "p/x", "q" }) |path| _ = try b.add(path);
    const empty = try b.add("e/z");
    empty.destroy();
    b.rowsChanged();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    const top = b.area.view.y;
    const x = key_x;
    const lineAt = struct {
        fn f(w: *flitz.Window, y: i32) bool {
            return w.surface.at(390, @intCast(y)) == flitz.Browser.default_style.get(.selection_color).pixel();
        }
    }.f;

    // Nothing receives them, or nothing is selected.
    _ = try a.selectOnly(.init(&.{0}));
    _ = try a.setSelected(.init(&.{2}), true);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    b.receiving = put;
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 0e ", try labelsOf(b, &buffer));
    _ = try b.selectOnly(null);
    try hold(&s, window, x, ctrl);
    try hold(&s, window, key_v, ctrl);
    try expectText("01 02 03 04 05 ", try labelsOf(a, &buffer));

    // The line shows only while the other one has the focus. The rows have frames.
    calls = 0;
    b.setCurrent(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try app.check();
    var before: [200]u32 = undefined;
    for (&before, 0..) |*p, i| p.* = window.surface.at(@intCast(i), @intCast(a.area.view.y + 40));
    try hold(&s, window, x, ctrl);
    var differs = false;
    for (before, 0..) |p, i| differs = differs or p != window.surface.at(@intCast(i), @intCast(a.area.view.y + 40));
    try expect(differs);
    try expect(!lineAt(window, top + 20));
    try expect(b.group.widget.takeFocus());
    try app.check();
    try expect(lineAt(window, top + 20) and !lineAt(window, top + 40));
    try press(&s, window, .down, "");
    try expect(lineAt(window, top + 40));
    // Its light edge, as the row above it is selected.
    try expect(lineAt(window, top + 37) and !lineAt(window, top + 38) and lineAt(window, top + 39) and !lineAt(window, top + 41));
    try expect(a.group.widget.takeFocus());
    try app.check();
    try expect(b.landing == null and !lineAt(window, top + 40));
    try expect(b.group.widget.takeFocus());

    // The escape key, once for this and then for others.
    try s.headless.post(window, .{ .key = .{ .key = .escape, .down = true, .text = "" } });
    try app.check();
    try expect(!lineAt(window, top + 40));
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 0e ", try labelsOf(b, &buffer));

    // Behind the current one, which is "q" now. In a list that has them they stay.
    calls = 0;
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try hold(&s, window, key_v, ctrl);
    try expectText("01 02 03 04 05 ", try labelsOf(a, &buffer));
    try expect(b.group.widget.takeFocus());
    Own.refused = .all;
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 0e ", try labelsOf(b, &buffer));
    Own.refused = .nothing;
    try expectEqual(0, calls);
    try hold(&s, window, key_v, ctrl);
    try expectText("02 04 05 ", try labelsOf(a, &buffer));
    try expectText("0p 0q 01 03 0e ", try labelsOf(b, &buffer));
    try expectText("1", try currentLabel(b));
    try expect(b.landing == null);
    try expectEqual(2, calls);
    // Nothing is selected any more, so nobody is told anything.
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    _ = try a.selectOnly(null);
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try expectEqual(2, calls);

    // Not in a list of another window that takes none.
    const second: *flitz.Window = try .create(200, 200, "second");
    defer second.destroy();
    const c: *flitz.Browser = try .create(&second.group, .init(0, 0, 200, 200), "");
    try second.show();
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try s.headless.post(second, .focus_in);
    try app.check();
    try expect(c.group.widget.takeFocus());
    try hold(&s, second, key_v, ctrl);
    try expectText("", try labelsOf(c, &buffer));
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(a.group.widget.takeFocus());
    try press(&s, window, .escape, "");
    try expect(b.group.widget.takeFocus());

    // They are there only once.
    try hold(&s, window, key_v, ctrl);
    try expectText("0p 0q 01 03 0e ", try labelsOf(b, &buffer));

    // Into an open one, in front of what is there, or beside it if that is refused.
    _ = try b.setOpen(.init(&.{0}), true);
    _ = try b.selectOnly(.init(&.{0}));
    for ([_][]const u8{ "0p 12 1x 0q 01 03 0e ", "04 0p 12 1x 0q 01 03 0e " }) |wanted| {
        _ = try a.selectOnly(.init(&.{0}));
        try expect(a.group.widget.takeFocus());
        try hold(&s, window, x, ctrl);
        try expect(b.group.widget.takeFocus());
        b.setCurrent(b.find(b.items.children.items[0]));
        try hold(&s, window, key_v, ctrl);
        try expectText(wanted, try labelsOf(b, &buffer));
        Own.refused = .inside;
    }
    Own.refused = .nothing;

    // An open one with nothing in it has a frame.
    const e: flitz.Browser.Mark = .init(&.{5});
    try expectText("e", (try b.item(e)).label);
    _ = try b.setOpen(e, true);
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(b.group.widget.takeFocus());
    _ = try b.selectOnly(null);
    b.setCurrent(e);
    try app.check();
    try expect(lineAt(window, top + 7 * 20) and lineAt(window, top + 8 * 20 - 1) and !lineAt(window, top + 7 * 20 + 10));
    try hold(&s, window, key_v, ctrl);
    try expectText("04 0p 12 1x 0q 01 03 0e 15 ", try labelsOf(b, &buffer));
    try expectEqual(0, a.items.children.items.len);

    // Back to one that is empty. Dragging others ends it.
    a.receiving = .own_rows;
    _ = try b.selectOnly(.init(&.{0}));
    try hold(&s, window, x, ctrl);
    try holdTo(&s, window, .{ 310, top + 10 }, .{ 310, top + 50 });
    try press(&s, window, .escape, "");
    try mouse(&s, window, 310, top + 50, false);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try expectText("", try labelsOf(a, &buffer));
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try expectText("04 ", try labelsOf(a, &buffer));

    // In front of the first one.
    const shifted: flitz.event.Modifiers = .{ .ctrl = true, .shift = true };
    _ = try b.selectOnly(.init(&.{1}));
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, x, shifted);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, shifted);
    try expectText("04 ", try labelsOf(a, &buffer));
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, x, ctrl);
    try expect(a.group.widget.takeFocus());
    a.setCurrent(.init(&.{0}));
    try hold(&s, window, key_v, shifted);
    try expectText("0q 04 ", try labelsOf(a, &buffer));

    // Hidden, or not to be used, in between.
    for ([_]bool{ false, true }) |hides| {
        _ = try a.selectOnly(.init(&.{0}));
        try expect(a.group.widget.takeFocus());
        try hold(&s, window, x, ctrl);
        try expect(b.group.widget.takeFocus());
        _ = try b.selectOnly(null);
        for ([_]bool{ true, false }) |has_line| {
            try app.check();
            var found = false;
            for (0..180) |i| found = found or lineAt(window, top + @as(i32, @intCast(i)));
            try expectEqual(has_line, found);
            if (!has_line) break;
            if (hides) a.group.widget.hide() else a.group.widget.deactivate();
        }
        try hold(&s, window, key_v, ctrl);
        if (hides) a.group.widget.show() else a.group.widget.activate();
        try hold(&s, window, key_v, ctrl);
        try expectText("0q 04 ", try labelsOf(a, &buffer));
    }
    _ = try a.selectOnly(.init(&.{0}));
    try expect(a.group.widget.takeFocus());
    const now = try testing.allocator.dupe(u8, try labelsOf(b, &buffer));
    defer testing.allocator.free(now);

    // The list with the rows goes away.
    try hold(&s, window, x, ctrl);
    a.group.widget.destroy();
    try expect(b.group.widget.takeFocus());
    try app.check();
    try hold(&s, window, key_v, ctrl);
    try expectText(now, try labelsOf(b, &buffer));
}

test "rows between three lists that all receive them" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(600, 200, "test");
    defer window.destroy();
    var lists: [3]*flitz.Browser = undefined;
    for (&lists, 0..) |*list, i| {
        list.* = try .create(&window.group, .init(@intCast(200 * i), 0, 200, 200), "");
        list.*.row_height = 20;
        list.*.moving = .own_rows;
        list.*.receiving = .own_rows;
        list.*.group.widget.when = .{ .release = true };
    }
    const a, const b, const c = lists;
    for ([_][]const u8{ "1", "2", "3" }) |label| _ = try a.add(label);
    for (0..40) |_| _ = try b.add("b");
    _ = try c.add("c");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [200]u8 = undefined;
    const top = a.area.view.y;

    // Within one that also receives.
    try holdTo(&s, window, .{ 100, top + 10 }, .{ 100, top + 38 });
    try expect(a.landing != null);
    try mouse(&s, window, 100, top + 38, false);
    try expectText("02 01 03 ", try labelsOf(a, &buffer));

    // From one straight to the next.
    try holdTo(&s, window, .{ 100, top + 10 }, .{ 300, top + 2 });
    try expect(b.landing != null and c.landing == null);
    try moveTo(&s, window, 500, top + 2);
    try expect(b.landing == null and c.landing != null);

    // Near the edge the other one scrolls.
    const near_end = b.area.view.bottom() - 3;
    try moveTo(&s, window, 300, near_end);
    for (0..400) |_| {
        if (b.area.y == b.area.content.h - b.area.view.h) break;
        try app.wait(0.06);
    } else return error.TestUnexpectedResult;
    try expectEqual(0, a.area.y);
    try mouse(&s, window, 300, near_end, false);
    try expectText("01 03 ", try labelsOf(a, &buffer));
    try expectText("2", b.items.children.items[40].label);

    // Hidden while its rows are over itself.
    try holdTo(&s, window, .{ 100, top + 10 }, .{ 100, top + 38 });
    try expect(a.landing != null);
    a.group.widget.hide();
    try expect(a.landing == null);
    try mouse(&s, window, 100, top + 38, false);
    a.group.widget.show();
    try app.check();
    try expectText("01 03 ", try labelsOf(a, &buffer));

    // It destroys itself in its callback. The other one still calls back, and destroys something as well.
    const Own = struct {
        var told: u32 = 0;
        fn destroySelf(w: *flitz.Widget, _: ?*anyopaque) void {
            told += 1;
            w.destroy();
        }
        fn destroyOther(_: *flitz.Widget, data: ?*anyopaque) void {
            told += 10;
            const other: *flitz.Browser = @ptrCast(@alignCast(data.?));
            other.group.widget.destroy();
        }
    };
    a.group.widget.setCallback(Own.destroySelf, null);
    c.group.widget.setCallback(Own.destroyOther, b);
    try carry(&s, window, .{ 100, top + 10 }, .{ 500, top + 2 }, .{});
    try expectEqual(11, Own.told);
    try expectText("01 0c ", try labelsOf(c, &buffer));
}

test "moving rows between a browser and a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(640, 300, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 430, 300), 4);
    for (orders.list.items, "dacb") |*order, name| order.name = name;
    const t = orders.table;
    const b: *flitz.Browser = try .create(&window.group, .init(440, 0, 200, 300), "");
    const Own = struct {
        var refuses: bool = false;
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
        fn accepts(_: *anyopaque, _: *flitz.Table, to: usize) bool {
            return !refuses or to != 2;
        }
        fn toTable(context: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) !void {
            const list = &Orders.from(context).list;
            const from = other.browser;
            const item = (try from.currentItem()).?;
            list.insert(testing.allocator, to, .{ .number = 9, .name = item.label[0] }) catch return error.OutOfMemory;
            try table.rowsInserted(to, 1);
            _ = table.selectOnly(to);
            _ = try from.selectOnly(null);
            item.destroy();
            from.rowsChanged();
        }
        fn toBrowser(context: ?*anyopaque, browser: *flitz.Browser, other: flitz.RowList, to: flitz.Browser.Mark) !void {
            const list = &Orders.from(context).list;
            const row = other.table.nextSelected(0).?;
            const order = list.orderedRemove(row);
            try other.table.rowsRemoved(row, 1);
            const item = try browser.add(&.{order.name});
            try browser.items.insert(item, to.indexes[0]);
            browser.rowsChanged();
            _ = try browser.selectOnly(browser.find(item));
        }
        fn names(o: *const Orders, buffer: []u8) []const u8 {
            for (o.list.items, buffer[0..o.list.items.len]) |order, *c| c.* = order.name;
            return buffer[0..o.list.items.len];
        }
    };
    t.row_height = 24;
    t.moving = .{ .context = &orders, .move = Own.move, .accepts = Own.accepts };
    t.receiving = .{ .context = &orders, .receive = Own.toTable };
    b.row_height = 24;
    b.moving = .own_rows;
    b.receiving = .{ .context = &orders, .receive = Own.toBrowser };
    for ([_][]const u8{ "x", "y" }) |label| _ = try b.add(label);
    for ([_]*flitz.Widget{ &t.group.widget, &b.group.widget }) |w| {
        w.when = .{ .release = true };
        w.setCallback(countCall, null);
    }
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var buffer: [100]u8 = undefined;
    const x = t.area.view.x + 8;
    const y = t.area.view.y + 12;
    const bx = 540;
    const by = b.area.view.y + 12;

    // A browser with its own rows only takes those of browsers.
    const receiving = b.receiving;
    b.receiving = .own_rows;
    try holdTo(&s, window, .{ x, y }, .{ bx, by + 5 });
    try expect(b.landing == null);
    try mouse(&s, window, bx, by + 5, false);
    try expectEqual(4, t.count);
    b.receiving = receiving;

    calls = 0;
    try carry(&s, window, .{ x, y + 24 }, .{ bx, by + 5 }, .{});
    try expectText("dcb", Own.names(&orders, &buffer));
    try expectText("0x 0a 0y ", try labelsOf(b, &buffer));
    try expectText("a", try currentLabel(b));
    try expectEqual(2, calls);
    try app.check();
    calls = 0;
    try carry(&s, window, .{ bx, by }, .{ x, y + 5 }, .{});
    try expectText("dxcb", Own.names(&orders, &buffer));
    try expectText("0a 0y ", try labelsOf(b, &buffer));
    try expectEqual(1, t.current.?);
    try expectEqual(2, calls);
    try app.check();

    // Within the table the program can refuse places, too, for the mouse and the keys.
    Own.refuses = true;
    try holdTo(&s, window, .{ x, y + 72 }, .{ x, y + 24 + 5 });
    try expect(t.landing == null);
    try moveTo(&s, window, x, y - 5);
    try expect(t.landing != null);
    try mouse(&s, window, x, y - 5, false);
    try expectText("bdxc", Own.names(&orders, &buffer));
    _ = t.selectOnly(3);
    try expect(t.group.widget.takeFocus());
    try hold(&s, window, .up, .{ .alt = true });
    try expectText("bdxc", Own.names(&orders, &buffer));
    Own.refuses = false;
    try hold(&s, window, .up, .{ .alt = true });
    try expectText("bdcx", Own.names(&orders, &buffer));
}

test "rows of a sorted table go to another one as they are shown" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(880, 300, "test");
    defer window.destroy();
    var one: Orders = .{};
    defer one.list.deinit(testing.allocator);
    try one.start(&window.group, .init(0, 0, 430, 300), 4);
    var two: Orders = .{};
    defer two.list.deinit(testing.allocator);
    try two.start(&window.group, .init(440, 0, 430, 300), 1);
    for (one.list.items, "dacb") |*order, name| order.name = name;
    const a = one.table;
    a.multiple = true;
    try a.setColumns(&.{.{ .label = "Name", .width = 90, .sort = .text }});
    a.setSorted(.{ .column = 0 });
    try window.show();
    try app.check();
    try expectEqual(1, a.rowAt(0));
    // "d", "c" and "b" in the list.
    for ([_]usize{ 0, 2, 3 }) |row| _ = a.setSelected(row, true);
    try two.table.takeSelected(Orders.Order, testing.allocator, &two.list, a, &one.list, 0);
    for ("bcdn", two.list.items) |name, order| try expectEqual(name, order.name);
    try expectEqual(1, one.list.items.len);
    try expectEqual('a', one.list.items[0].name);
}

test "a list goes away while rows are over it" {
    for ([_]bool{ false, true }) |first| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const window: *flitz.Window = try .create(420, 200, "test");
        defer window.destroy();
        const a: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
        const b: *flitz.Browser = try .create(&window.group, .init(210, 0, 200, 200), "");
        for ([_]*flitz.Browser{ a, b }) |list| {
            list.row_height = 20;
            list.moving = .own_rows;
            list.receiving = .own_rows;
            for ([_][]const u8{ "1", "2" }) |label| _ = try list.add(label);
        }
        try window.show();
        try app.check();
        try holdTo(&s, window, .{ 100, 10 }, .{ 310, 10 });
        try expect(b.landing != null);
        const gone, const other = if (first) .{ a, b } else .{ b, a };
        gone.group.widget.destroy();
        try expect(other.landing == null);
        try moveTo(&s, window, 310, 12);
        try mouse(&s, window, 310, 12, false);
        var buffer: [50]u8 = undefined;
        try expectText("01 02 ", try labelsOf(other, &buffer));
    }
}

test "moving rows from one table to another" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(880, 300, "test");
    defer window.destroy();
    var one: Orders = .{};
    defer one.list.deinit(testing.allocator);
    try one.start(&window.group, .init(0, 0, 430, 300), 6);
    var two: Orders = .{};
    defer two.list.deinit(testing.allocator);
    try two.start(&window.group, .init(440, 0, 430, 300), 40);
    for (two.list.items) |*order| order.number += 100;
    const Own = struct {
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
        fn receive(context: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) !void {
            const list = Orders.from(other.table.source.?.context);
            try table.takeSelected(Orders.Order, testing.allocator, &Orders.from(context).list, other.table, &list.list, to);
        }
        fn onlyFirst(_: *anyopaque, _: *flitz.Table, _: flitz.RowList, to: usize) bool {
            return to == 0;
        }
        fn notFirst(_: *anyopaque, _: *flitz.Table, _: flitz.RowList, to: usize) bool {
            return 0 < to;
        }
        fn expectOrder(o: *const Orders, wanted: []const u32) !void {
            for (wanted, o.list.items[0..wanted.len]) |number, order| try expectEqual(number, order.number);
        }
    };
    const a = one.table;
    const b = two.table;
    for ([_]*Orders{ &one, &two }) |o| {
        o.table.row_height = 24;
        o.table.multiple = true;
        o.table.moving = .{ .context = o, .move = Own.move };
        o.table.receiving = .{ .context = o, .receive = Own.receive };
        o.table.group.widget.when = .{ .release = true };
        o.table.group.widget.setCallback(countCall, null);
        try o.table.rowsChanged();
    }
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = a.area.view.x + 8;
    const y = a.area.view.y + 12;
    const bx = 440 + x;

    // Three, two of them together.
    calls = 0;
    _ = a.selectOnly(1);
    for ([_]usize{ 2, 4 }) |row| _ = a.setSelected(row, true);
    a.setCurrent(4);
    try holdTo(&s, window, .{ x, y + 24 }, .{ bx, y + 24 + 5 });
    try expectEqual(2, b.landing.?.to);
    try expect(a.landing == null);
    try mouse(&s, window, bx, y + 24 + 5, false);
    try Own.expectOrder(&one, &.{ 0, 3, 5 });
    try Own.expectOrder(&two, &.{ 100, 101, 1, 2, 4, 102 });
    try expectEqual(3, a.count);
    try expectEqual(43, b.count);
    try expect(b.isSelected(2) and b.isSelected(3) and b.isSelected(4) and !b.isSelected(1) and !b.isSelected(5));
    try expectEqual(2, b.current.?);
    try expect(a.nextSelected(0) == null);
    try expectEqual(2, calls);
    try app.check();

    // It scrolls the other one, to the end.
    _ = a.selectOnly(0);
    const near_end = b.area.view.bottom() - 3;
    try holdTo(&s, window, .{ x, y }, .{ bx, near_end });
    for (0..400) |_| {
        if (b.area.y == b.area.content.h - b.area.view.h) break;
        try app.wait(0.06);
    } else return error.TestUnexpectedResult;
    try expectEqual(0, a.area.y);
    try expectEqual(43, b.landing.?.to);
    try mouse(&s, window, bx, near_end, false);
    try expectEqual(0, two.list.items[43].number);

    // All that are left, and from a table that has none to one that has.
    _ = a.selectOnly(0);
    _ = a.setSelected(1, true);
    b.area.scrollTo(0, 0);
    try app.check();
    try carry(&s, window, .{ x, y }, .{ bx, y - 5 }, .{});
    try expectEqual(0, a.count);
    try Own.expectOrder(&two, &.{ 3, 5, 100 });
    _ = b.selectOnly(1);
    try carry(&s, window, .{ bx, y + 24 }, .{ x, y + 100 }, .{});
    try Own.expectOrder(&one, &.{5});
    try Own.expectOrder(&two, &.{ 3, 100 });

    // Out of a sorted one, but not into it, nor where the program does not want them.
    b.setSorted(.{ .column = 0 });
    try app.check();
    _ = b.selectOnly(0);
    const place = b.placeOfRow(0);
    try expectEqual(0, place);
    try holdTo(&s, window, .{ bx, y }, .{ bx, y + 53 });
    try expect(b.landing == null);
    try moveTo(&s, window, x, y + 5);
    try mouse(&s, window, x, y + 5, false);
    try Own.expectOrder(&one, &.{ 5, 3 });
    try app.check();
    _ = a.selectOnly(0);
    try holdTo(&s, window, .{ x, y }, .{ bx, y + 5 });
    try expect(b.landing == null);
    try mouse(&s, window, bx, y + 5, false);
    try Own.expectOrder(&one, &.{ 5, 3 });
    // The same with the keys.
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{ 5, 3 });
    b.setSorted(null);
    b.setCurrent(1);
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{3});
    try Own.expectOrder(&two, &.{ 100, 101, 5, 1 });
    try expectEqual(2, b.current.?);
    try expect(b.isSelected(2));
    // In front of the current one, or of the first one, as others are refused.
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(0);
    try hold(&s, window, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(1);
    try hold(&s, window, key_v, .{ .ctrl = true, .shift = true });
    try Own.expectOrder(&two, &.{ 100, 3, 101, 5 });
    try expect(b.group.widget.takeFocus());
    try hold(&s, window, key_x, ctrl);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{3});
    try expect(b.group.widget.takeFocus());
    _ = b.selectOnly(2);
    try hold(&s, window, key_x, ctrl);
    a.receiving.?.accepts = Own.onlyFirst;
    a.setCurrent(0);
    try expect(a.group.widget.takeFocus());
    try hold(&s, window, key_v, ctrl);
    try Own.expectOrder(&one, &.{ 5, 3 });
    a.receiving.?.accepts = null;
    try app.check();
    _ = a.selectOnly(0);
    b.receiving.?.accepts = Own.notFirst;
    try app.check();
    try holdTo(&s, window, .{ x, y }, .{ bx, y - 5 });
    try expect(b.landing == null);
    try moveTo(&s, window, bx, y + 5);
    try expectEqual(1, b.landing.?.to);
    try mouse(&s, window, bx, y + 5, false);
    try Own.expectOrder(&one, &.{3});
    try Own.expectOrder(&two, &.{ 100, 5, 101 });
}

test "putting the rows of a table elsewhere" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 300, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 440, 200), 40);
    const t = orders.table;
    t.row_height = 24;
    try t.rowsChanged();
    const field: *flitz.Input = try .create(&window.group, .init(0, 210, 440, 24), "");
    const Own = struct {
        fn move(context: *anyopaque, table: *flitz.Table, to: usize) !void {
            try table.moveSelected(Orders.Order, Orders.from(context).list.items, to);
        }
        fn drag(_: *anyopaque, table: *flitz.Table) !bool {
            try app.startDrag(&table.group.widget, "dragged");
            return true;
        }
        fn expectOrder(o: *const Orders, wanted: []const u32) !void {
            for (wanted, o.list.items[0..wanted.len]) |number, order| try expectEqual(number, order.number);
        }
    };
    t.moving = .{ .context = &orders, .move = Own.move };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.area.view.x + 8;
    const y = t.area.view.y + 12;

    // Down, up, and to where it was.
    try holdTo(&s, window, .{ x, y }, .{ x, y + 48 + 5 });
    try expectEqual(3, t.landing.?.to);
    const ink = flitz.Table.default_style.get(.selection_color).pixel();
    try expectEqual(ink, window.surface.at(300, @intCast(t.area.view.y + 72)));
    try mouse(&s, window, x, y + 53, false);
    try Own.expectOrder(&orders, &.{ 1, 2, 0, 3 });
    try expectEqual(2, t.current.?);
    try carry(&s, window, .{ x, y + 72 }, .{ x, y - 5 }, .{});
    try Own.expectOrder(&orders, &.{ 3, 1, 2, 0, 4 });
    for ([_]i32{ 19, 5, -5, 24 - 5 }) |by| {
        try holdTo(&s, window, .{ x, y }, .{ x, y + by });
        try expect(t.landing == null);
        try mouse(&s, window, x, y + by, false);
    }
    try Own.expectOrder(&orders, &.{ 3, 1, 2, 0, 4 });

    // Several that are not together, with their widgets.
    t.multiple = true;
    try t.rowsChanged();
    _ = t.selectOnly(1);
    _ = t.setSelected(3, true);
    t.setCurrent(3);
    try app.check();
    const part = orders.part(1, 1).?;
    try expect(part.takeFocus());
    try carry(&s, window, .{ x, y + 24 }, .{ x, y + 96 + 5 }, .{});
    try Own.expectOrder(&orders, &.{ 3, 2, 4, 1, 0, 5 });
    try expect(t.isSelected(3) and t.isSelected(4) and !t.isSelected(1));
    try expectEqual(3, t.current.?);
    try app.check();
    try expectEqual(3, t.placeOf(orders.part(1, 1).?).?.row);

    // The one that has the focus goes along with its row.
    const busy = orders.part(1, 1).?;
    try expect(busy.takeFocus());
    try t.moveSelected(Orders.Order, orders.list.items, 2);
    try expectEqual(2, t.placeOf(busy).?.row);
    try app.check();
    try expectEqual(busy, orders.part(1, 1).?);
    try expect(busy.containsOptional(app.focus()));
    try Own.expectOrder(&orders, &.{ 3, 2, 1, 0, 4, 5 });
    try t.moveSelected(Orders.Order, orders.list.items, 5);
    try app.check();
    try Own.expectOrder(&orders, &.{ 3, 2, 4, 1, 0, 5 });

    // It scrolls near the edge, down to the end, also without moving.
    try holdTo(&s, window, .{ x, y + 72 }, .{ x, t.area.view.bottom() - 3 });
    for (0..400) |_| {
        if (t.area.y == t.area.content.h - t.area.view.h) break;
        try app.wait(0.06);
    } else return error.TestUnexpectedResult;
    try app.check();
    try expectEqual(40, t.landing.?.to);
    try mouse(&s, window, x, t.area.view.bottom() - 3, false);
    try expectEqual(1, orders.list.items[38].number);
    try expectEqual(0, orders.list.items[39].number);
    try expect(t.isSelected(38) and t.isSelected(39));

    // Leaving the table drags, and the escape key ends both.
    t.dragging = .{ .context = &orders, .start = Own.drag };
    t.area.scrollTo(0, 0);
    try app.check();
    _ = t.selectOnly(0);
    try carry(&s, window, .{ x, y }, .{ 100, 220 }, .{});
    try expectText("dragged", field.text());
    try expect(t.landing == null);
    try Own.expectOrder(&orders, &.{ 3, 2, 4 });
    try expect(t.group.widget.takeFocus());
    try holdTo(&s, window, .{ x, y }, .{ x, y + 53 });
    try expect(t.landing != null);
    try press(&s, window, .escape, "");
    try mouse(&s, window, x, y + 53, false);
    try Own.expectOrder(&orders, &.{ 3, 2, 4 });
    // Not while it is sorted.
    t.dragging = null;
    t.multiple = false;
    t.setSorted(.{ .column = 0 });
    try app.check();
    try holdTo(&s, window, .{ x, y }, .{ x, y + 53 });
    try expect(t.landing == null);
    try mouse(&s, window, x, y + 53, false);
    try Own.expectOrder(&orders, &.{ 3, 2, 4 });
}

test "rows of a table with different heights" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 120, "test");
    defer window.destroy();
    var heights: [50]i32 = undefined;
    for (&heights, 0..) |*h, i| h.* = if (i % 5 == 1 or i == 0) 0 else 10 + @as(i32, @intCast(i));
    var model: TestTable = .{ .count = heights.len, .heights = &heights };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 120), "");
    t.multiple = true;
    try t.setColumns(&.{.{ .width = 100 }});
    try t.setSource(model.source());
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    var sum: i32 = 0;
    for (heights) |h| sum += h;
    try expectEqual(sum, t.full_height);
    // Hidden ones are skipped by the keys and the mouse, and cannot be selected with others.
    try single(&s, window, t.area.view.x + 5, t.area.view.y + 2, .{});
    try expectEqual(2, t.current.?);
    for (0..3) |_| try hold(&s, window, .down, .{});
    try expectEqual(5, t.current.?);
    try hold(&s, window, .down, .{ .shift = true });
    var buffer: [50]usize = undefined;
    try expectEqualSlices(usize, &.{ 5, 7 }, rowsSelected(t, &buffer));
    // A row far away is completely seen after this, and nothing below it.
    t.reveal(40);
    try app.check();
    var y: i32 = 0;
    for (heights[0..41]) |h| y += h;
    try expectEqual(y, t.area.y + t.area.view.h);
    try hold(&s, window, .end, .{});
    try expectEqual(49, t.current.?);
    try hold(&s, window, .page_up, .{});
    try expect(t.current.? < 49 and 0 < heights[t.current.?]);
}

test "sorting and resizing the columns of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    var model: TestTable = .{ .count = 100 };
    const t: *flitz.Table = try .create(&window.group, .{}, "");
    try t.setColumns(&.{ .{ .label = "One", .width = 100 }, .{ .label = "Two", .width = 60 } });
    try t.setSource(model.source());
    t.sorts = true;
    t.group.widget.setCallback(countCall, null);
    const size = try t.group.widget.measure();
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(t)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // It has exactly the room that it wants.
    try expect(!t.area.horizontal_bar.slider.widget.visible());
    try expectEqual(16 * 10, t.area.view.h);
    const x = t.area.view.x;
    const y = t.heads.strip.y + 5;
    calls = 0;
    try single(&s, window, x + 120, y, .{});
    try expectEqual(.column, t.reason);
    try expectEqual(flitz.Table.Sorted{ .column = 1 }, t.sorted.?);
    try single(&s, window, x + 120, y, .{});
    try expectEqual(flitz.Table.Sorted{ .column = 1, .descending = true }, t.sorted.?);
    try single(&s, window, x + 20, y, .{});
    try expectEqual(flitz.Table.Sorted{ .column = 0 }, t.sorted.?);
    try expectEqual(3, calls);
    try expectEqual(null, t.current);
    // Dragging the edge.
    try mouse(&s, window, x + 100, y, true);
    try moveTo(&s, window, x + 80, y);
    try mouse(&s, window, x + 80, y, false);
    try expectEqual(80, t.columnWidth(0));
    try expectEqual(3, calls);
    try expectEqual(size, try t.group.widget.measure());
}

test "rows of a table come and go at random" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const gpa = testing.allocator;
    // What is selected, by row.
    var wanted: std.ArrayList(bool) = .empty;
    defer wanted.deinit(gpa);
    var model: TestTable = .{ .count = 0 };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 200, 100), "");
    t.multiple = true;
    try t.setColumns(&.{.{ .width = 50 }});
    try t.setSource(model.source());
    try window.show();
    var prng: std.Random.DefaultPrng = .init(4);
    const random = prng.random();
    for (0..2000) |_| {
        const at = random.uintAtMost(usize, wanted.items.len);
        switch (random.uintLessThan(u8, 4)) {
            0 => {
                const n = random.uintLessThan(usize, 90);
                for (0..n) |_| try wanted.insert(gpa, at, false);
                model.count = wanted.items.len;
                try t.rowsInserted(at, n);
            },
            1 => {
                const n = random.uintAtMost(usize, @min(80, wanted.items.len - at));
                for (0..n) |_| _ = wanted.orderedRemove(at);
                model.count = wanted.items.len;
                try t.rowsRemoved(at, n);
            },
            2 => if (at < wanted.items.len) {
                wanted.items[at] = !wanted.items[at];
                try expect(t.setSelected(at, wanted.items[at]));
                t.setCurrent(at);
            },
            else => try app.check(),
        }
        try expectEqual(wanted.items.len, t.count);
        for (wanted.items, 0..) |on, row| try expectEqual(on, t.isSelected(row));
        var it = t.nextSelected(0);
        for (wanted.items, 0..) |on, row| if (on) {
            try expectEqual(row, it.?);
            it = t.nextSelected(row + 1);
        };
        try expectEqual(null, it);
        if (t.current) |row| try expect(row < t.count);
    }
}

test "text that is too wide for its column in a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const Model = struct {
        fn rows(_: *anyopaque) usize {
            return 5;
        }
        fn cell(_: *anyopaque, row: usize, _: usize) error{OutOfMemory}!flitz.Table.Cell {
            return .{
                .text = switch (row) {
                    0 => "1000000",
                    1 => "1000000000000",
                    2 => "\u{5d0}\u{5d1}\u{5d2}\u{5d3}\u{5d4}\u{5d5}\u{5d6}\u{5d7}\u{5d8}\u{5d9}\u{5da}\u{5db}\u{5dc}",
                    // These are only text here.
                    3 => "@B1;&",
                    else => "",
                },
            };
        }
    };
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 100), "");
    t.row_height = 20;
    try t.setColumns(&.{.{ .width = 60, .alignment = .right }});
    try t.setSource(.{ .context = t, .vtable = &.{ .rows = Model.rows, .cell = Model.cell } });
    try window.show();
    try app.check();
    const x: u32 = @intCast(t.area.view.x);
    const y: u32 = @intCast(t.area.view.y);
    // The one that fits is at the right. The other one starts at the left, with the 1.
    try expect(x + 8 < firstInk(window, x, x + 60, y, y + 19).?);
    const start = firstInk(window, x, x + 60, y + 20, y + 39).?;
    try expect(x + 3 <= start and start < x + 8);
    // Only dots at the end, which are low.
    try expectEqual(null, firstInk(window, x + 48, x + 60, y + 20, y + 30));
    try expect(firstInk(window, x + 48, x + 60, y + 30, y + 39) != null);
    // Hebrew has the dots at the left.
    try expectEqual(null, firstInk(window, x, x + 12, y + 40, y + 50));
    try expect(firstInk(window, x, x + 12, y + 50, y + 59) != null);
    // As wide as in the text field, which has no codes either.
    const literal: i32 = @intFromFloat(try app.fonts.width(.helvetica, 12, "@B1;&"));
    const at: i32 = @intCast(firstInk(window, x, x + 60, y + 60, y + 79).?);
    try expect(@abs(@as(i32, @intCast(x)) + 57 - literal - at) <= 2);
    try expectEqual(null, firstInk(window, x, x + 60, y + 81, y + 90));
    // Without room for anything.
    try t.setColumns(&.{.{ .width = 0, .alignment = .right }});
    try app.check();
}

test "kerning and ligatures" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useTestFont();
    // The units of the font.
    const Case = struct { []const u8, f32 };
    for ([_]Case{
        .{ "AV", 960 + 970 - 80 },
        .{ "VAV", 970 + 960 + 970 - 90 - 80 },
        .{ "A V", 960 + 410 + 970 },
        .{ "fi", 990 },
        .{ "ff", 2 * 940 },
        // There is no ligature of the first two alone.
        .{ "ffi", 1000 },
        .{ "fffi", 940 + 1000 },
        // Next to a ligature its own distances count.
        .{ "Vf", 970 + 940 - 20 },
        .{ "VfiA", 970 + 990 + 960 - 50 },
        .{ "VffiA", 970 + 1000 + 960 - 60 },
        // Numbers do not change their width.
        .{ "11", 2 * 980 },
    }) |case| {
        const text, const wanted = case;
        try testing.expectApproxEqAbs(wanted, try app.fonts.width(.helvetica, 1000, text), 0.01);
        // Again, as the second time takes a shorter way. From the end, too.
        try testing.expectApproxEqAbs(wanted, try app.fonts.width(.helvetica, 1000, text), 0.01);
        var total: f32 = 0;
        var i = text.len;
        while (0 < i) {
            i -= 1;
            var at = i;
            const w = try app.fonts.widthAt(.helvetica, 1000, text, &at);
            try expectEqual(i + 1, at);
            try expect(0 < w);
            total += w;
        }
        try testing.expectApproxEqAbs(wanted, total, 0.01);
    }
    // The cursor can go between the letters.
    var at: usize = 1;
    try testing.expectApproxEqAbs(495, try app.fonts.widthAt(.helvetica, 1000, "fi", &at), 0.01);
    // Columns stay where they are.
    const wide = try app.fonts.width(.courier, 100, "f");
    try testing.expectApproxEqAbs(3 * wide, try app.fonts.width(.courier, 100, "ffi"), 0.01);
}

test "drawing Latin text in parts" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useTestFont();
    const gpa = testing.allocator;
    const text = "AVffiVfiAff";
    const size = 37;
    var whole: flitz.Surface = .{};
    defer whole.deinit(gpa);
    for (0..text.len + 1) |cut| {
        var p: flitz.Surface = .{};
        defer p.deinit(gpa);
        try p.resize(gpa, 420, 60);
        var c: flitz.Canvas = .init(gpa, &p, &app.fonts);
        defer c.deinit();
        c.color = .white;
        c.fillRect(.init(0, 0, 420, 60));
        c.color = .black;
        c.font = .helvetica;
        c.size = size;
        var x: f32 = 10;
        try c.drawPart(text, 0, cut, x, 45, false);
        var at: usize = 0;
        while (at < cut) x += try app.fonts.widthAt(.helvetica, size, text, &at);
        try c.drawPart(text, cut, text.len, x, 45, false);
        if (cut == 0) {
            try whole.resize(gpa, 420, 60);
            @memcpy(whole.pixels, p.pixels);
        } else try testing.expectEqualSlices(u32, whole.pixels, p.pixels);
    }
}

test "selecting does not move letters" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useTestFont();
    const gpa = testing.allocator;
    const text = "AVffi VfiA";
    // What is selected looks the same here.
    const style: flitz.Style = .{ .parent = &flitz.Style.default, .text_size = 24, .selection_color = .white, .selection_text_color = .black };
    const window: *flitz.Window = try .create(400, 120, "test");
    defer window.destroy();
    const input: *flitz.Input = try .create(&window.group, .init(0, 0, 400, 40), "");
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 50, 400, 60), "");
    input.widget.style = &style;
    d.group.widget.style = &style;
    try input.setText(text);
    try d.buffer.setText(text);
    try window.show();
    try app.check();
    const first = try gpa.alloc(u32, window.surface.pixels.len);
    defer gpa.free(first);
    for ([_]*flitz.Widget{ &input.widget, &d.group.widget }) |w| {
        _ = w.takeFocus();
        for (1..text.len + 1) |n| {
            if (w == &input.widget) {
                input.mark = 0;
                input.cursor = n;
            } else {
                // It shows its cursor all the time, so that one stays.
                d.mark = n;
                d.cursor = 0;
            }
            w.redraw();
            try app.check();
            if (n == 1) @memcpy(first, window.surface.pixels) else try testing.expectEqualSlices(u32, first, window.surface.pixels);
        }
    }
    // The cursor at the end is where the text ends.
    const wide = try app.fonts.width(.helvetica, 24, text);
    var places: [2]u32 = undefined;
    _ = input.widget.takeFocus();
    for (&places, [_]usize{ 0, text.len }) |*place, n| {
        input.cursor = n;
        input.mark = n;
        input.widget.redraw();
        try app.check();
        // Above the letters, which are low.
        place.* = firstInk(window, 4, 390, 8, 13).?;
    }
    try expectEqual(@as(u32, @intFromFloat(@round(wide))), places[1] - places[0]);
}

test "the terminal does not kern" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useTestFont();
    const window, const a = try ansiWindow(300, 100);
    defer window.destroy();
    const style: flitz.Style = .{ .parent = a.widget.style, .text_font = .helvetica, .text_size = 100 };
    a.widget.style = &style;
    try testing.expectApproxEqAbs(96 + 97, try a.textWidth("AV"), 0.01);
}

/// All that a theme can change.
fn stylesNow(out: *[flitz.Theme.styles.len]flitz.Style) @TypeOf(.{ flitz.Popup.box, flitz.Color.gray75.pixel(), flitz.Style.draw_boxes_inactive }) {
    for (flitz.Theme.styles, out) |s, *o| o.* = s.style.*;
    return .{ flitz.Popup.box, flitz.Color.gray75.pixel(), flitz.Style.draw_boxes_inactive };
}

const theme_text =
    \\# A comment.
    \\background = #406080
    \\fade_inactive = no
    \\
    \\[default]
    \\button_box = button.png
    \\box = field.PNG
    \\text_size = 15
    \\label_font = helvetica_bold
    \\highlight_color = none
    \\[Button.check]
    \\button_box = thin_up
    \\  [ Group ]
    \\box=none
    \\color = gray75
    \\[default]
    \\leading = -1
    \\label_type = engraved
    \\[Popup]
    \\box = button.png
    \\
;

test "a theme changes widgets that are there, and can be taken away again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const normal = try flatPatch(gpa, 9, .{ 10, 200, 30 });
    defer gpa.free(normal);
    const pushed = try flatPatch(gpa, 9, .{ 200, 10, 30 });
    defer gpa.free(pushed);
    const files = [_]flitz.Theme.File{ .{ .name = "button.png", .bytes = normal }, .{ .name = "button-pushed.png", .bytes = pushed }, .{ .name = "field.PNG", .bytes = normal } };

    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const hidden: *flitz.Window = try .create(0, 0, "test");
    defer hidden.destroy();
    var buttons: [2]*flitz.Button = undefined;
    for ([_]*flitz.Window{ window, hidden }, &buttons) |w, *b| {
        b.* = try .create(&w.group, .{}, "Push");
        try w.group.setLayout(flitz.layout.column(&.{fixed(b.*)}), .{});
        try w.show();
    }
    hidden.hide();
    try app.check();
    var before: [flitz.Theme.styles.len]flitz.Style = undefined;
    const others = stylesNow(&before);
    const old_size = buttons[0].widget.rect;
    const first = try gpa.dupe(u32, window.surface.pixels);
    defer gpa.free(first);

    const theme: *flitz.Theme = try .parse(theme_text, &files, null);
    var is_there = true;
    defer if (is_there) theme.deinit();
    // Nothing has changed yet.
    var after: [flitz.Theme.styles.len]flitz.Style = undefined;
    try testing.expectEqual(others, stylesNow(&after));
    try testing.expectEqualSlices(flitz.Style, &before, &after);

    theme.apply();
    try expectEqual(theme, flitz.Theme.current.?);
    try app.check();
    const button = buttons[0];
    try expect(2 * 9 + 13 <= button.widget.rect.h);
    try expectEqual(0x0ac81e, window.surface.at(@intCast(button.widget.rect.x + 2), @intCast(button.widget.rect.y + 2)));
    _ = button.widget.setState(true);
    try app.check();
    try expectEqual(0xc80a1e, window.surface.at(@intCast(button.widget.rect.x + 2), @intCast(button.widget.rect.y + 2)));
    _ = button.widget.setState(false);
    // Sections that come twice are one.
    try expectEqual(15, flitz.Input.default_style.get(.text_size));
    try expectEqual(-1, flitz.Style.default.get(.leading));
    try expectEqual(.engraved, flitz.Style.default.get(.label_type));
    try expectEqual(&flitz.boxes.thin_up.symbol, flitz.Button.check_style.button_box.?);
    try expectEqual(&flitz.boxes.none.symbol, flitz.Group.default_style.box.?);
    try expectEqual(flitz.Style.default.button_box.?, flitz.Popup.box);
    try expectEqual(0x406080, flitz.Color.gray75.pixel());
    try expect(!flitz.Style.draw_boxes_inactive);
    // One that was not shown meanwhile.
    try hidden.show();
    try app.check();
    try expectEqual(button.widget.rect, buttons[1].widget.rect);

    // Another one takes its place, and leaves nothing of it.
    const other: *flitz.Theme = try .parse("[Input]\ncolor = #123456\n", &.{}, null);
    var other_is_there = true;
    defer if (other_is_there) other.deinit();
    other.apply();
    try expectEqual(&flitz.boxes.up.symbol, flitz.Popup.box);
    try expectEqual(12, flitz.Style.default.get(.text_size));
    theme.remove(); // It is not in use.
    try expectEqual(other, flitz.Theme.current.?);
    is_there = false;
    theme.deinit();
    other_is_there = false;
    other.deinit();
    try expectEqual(null, flitz.Theme.current);
    try testing.expectEqual(others, stylesNow(&after));
    try testing.expectEqualSlices(flitz.Style, &before, &after);
    // And it looks as before if the window has its old size.
    window.widget().resize(.init(0, 0, old_size.w + 2 * old_size.x, old_size.h + 2 * old_size.y));
    try app.check();
    try expectEqual(old_size, button.widget.rect);
    try testing.expectEqualSlices(u32, first, window.surface.pixels);
}

test "layout: every kind of widget gets the size it measures in a theme" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try helpers.checkThemed(checkEveryWidget, flitz.Theme.styles);
}

/// Widgets with places of their own, that nothing but the theme makes to look for theirs again.
fn drawFixedWidgets(change: ?struct { theme: *flitz.Theme, stays: bool }) ![]u32 {
    const window: *flitz.Window = try .create(620, 420, "test");
    defer window.destroy();
    const g = &window.group;
    const inner: *flitz.Group = try .create(g, .init(0, 0, 620, 420), "");
    const list: *flitz.Browser = try .create(inner, .init(10, 10, 140, 120), "");
    for (0..12) |i| _ = try list.add(if (i % 2 == 0) "Even" else "Odd and longer than others");
    const text: *flitz.TextDisplay = try .createEditor(inner, .init(160, 10, 140, 120), "");
    text.showLineNumbers(true);
    try text.buffer.setText("some words to wrap\nand\nmore\nlines\nthan\nfit\nin\nhere\n");
    const table: *flitz.Table = try .create(inner, .init(310, 10, 140, 120), "");
    try table.setColumns(&.{ .{ .label = "One", .width = 50 }, .{ .label = "Two", .width = 90 } });
    const tabs: *flitz.TabGroup = try .create(inner, .init(460, 10, 150, 120));
    const card: *flitz.Group = try .create(&tabs.group, .{}, "Card");
    _ = try flitz.Button.create(card, .init(5, 5, 60, 25), "On it");
    const scroll: *flitz.ScrollGroup = try .create(inner, .init(10, 140, 140, 120), "");
    _ = try flitz.Button.create(scroll.content, .init(0, 0, 100, 300), "tall");
    const combo: *flitz.ComboBox = try .create(inner, .init(160, 140, 140, 30), "");
    try combo.add("One");
    const number: *flitz.ValueInput = try .create(inner, .init(160, 180, 140, 30), "");
    try number.setValue(12);
    const both: *flitz.ValueSlider = try .create(.horizontal, inner, .init(160, 220, 140, 30), "");
    both.slider.setValue(0.5);
    const notes: *flitz.Input = try .create(inner, .init(310, 140, 140, 120), "");
    notes.kind = .word_wrap;
    try notes.setText("Some words that take more than one line of this field.");
    const file: *flitz.FileInput = try .create(inner, .init(460, 140, 150, 45), "");
    try file.input.setText("/a/b/c.txt");
    const help: *flitz.HelpView = try .create(inner, .init(10, 270, 290, 140), "");
    try help.setText("<h1>Title</h1><p>Some words that have to be wrapped in here.<ul><li>One<li>Two</ul>");
    const terminal: *flitz.AnsiWidget = try .create(inner, .init(310, 270, 140, 140), "");
    try terminal.print("Some text\n");
    const ok: *flitz.Button = try .create(inner, .init(460, 270, 100, 30), "OK");
    try window.show();
    _ = ok.widget.takeFocus();
    try app.check();
    if (change) |c| {
        c.theme.apply();
        try app.check();
        if (!c.stays) {
            c.theme.remove();
            try app.check();
        }
    }
    // What has been printed stays as it is.
    const r = terminal.widget.rect;
    for (@intCast(r.y)..@intCast(r.bottom())) |y| @memset(window.surface.pixels[y * window.surface.width + @as(usize, @intCast(r.x)) ..][0..@intCast(r.w)], 0);
    return testing.allocator.dupe(u32, window.surface.pixels);
}

test "a theme reaches what is in widgets that keep their size" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const patch = try flatPatch(gpa, 7, .{ 200, 200, 200 });
    defer gpa.free(patch);
    const theme: *flitz.Theme = try .parse("[default]\ntext_size = 17\nlabel_size = 15\nleading = 5\nbox = a.png\n", &.{.{ .name = "a.png", .bytes = patch }}, null);
    defer theme.deinit();
    const plain = try drawFixedWidgets(null);
    defer gpa.free(plain);
    const back = try drawFixedWidgets(.{ .theme = theme, .stays = false });
    defer gpa.free(back);
    const changed = try drawFixedWidgets(.{ .theme = theme, .stays = true });
    defer gpa.free(changed);
    const made = try drawFixedWidgets(null);
    defer gpa.free(made);
    try expect(!std.mem.eql(u32, plain, made));
    try testing.expectEqualSlices(u32, made, changed);
    try testing.expectEqualSlices(u32, plain, back);
}

test "mistakes in themes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const patch = try flatPatch(gpa, 3, .{ 1, 2, 3 });
    defer gpa.free(patch);
    var tiny: flitz.Surface = .{};
    defer tiny.deinit(gpa);
    try tiny.resize(gpa, 2, 2);
    @memset(tiny.pixels, 0);
    const small = try flitz.png.encode(gpa, &tiny);
    defer gpa.free(small);
    const files = [_]flitz.Theme.File{
        .{ .name = "good.png", .bytes = patch },                           .{ .name = "junk.png", .bytes = "junk" },
        .{ .name = "small.png", .bytes = small },                          .{ .name = "half.png", .bytes = patch },
        .{ .name = "half-focus.png", .bytes = patch[0 .. patch.len / 2] },
    };
    var before: [flitz.Theme.styles.len]flitz.Style = undefined;
    const others = stylesNow(&before);
    const Case = struct { []const u8, []const u8 };
    for ([_]Case{
        .{ "[default", "theme.txt:1: there is no ] after [default" },
        .{ "\n[Buton]", "theme.txt:2: there are no widgets called Buton" },
        .{ "[]", "theme.txt:1: there are no widgets called " },
        .{ "what", "theme.txt:1: neither a [name] nor name = value: what" },
        .{ "= 3", "theme.txt:1: there is no  here" },
        .{ "color = red", "theme.txt:1: there is no color here" },
        .{ "[default]\r\ncolor =\r\n", "theme.txt:2: color has no value" },
        .{ "[default]\ncolor = reddish", "theme.txt:2: there is no color reddish" },
        .{ "[default]\nparent = red", "theme.txt:2: there is no parent here" },
        .{ "[default]\ntext_size = big", "theme.txt:2: not a number: big" },
        .{ "[default]\ntext_size = nan", "theme.txt:2: nan is not from 1 to 200" },
        .{ "[default]\ntext_font = nothing", "theme.txt:2: there is no font nothing" },
        .{ "[default]\nbox = upp", "theme.txt:2: neither a box nor a .png file: upp" },
        .{ "[default]\nbox = missing.png", "theme.txt:2: there is no file missing.png" },
        .{ "[default]\nbox = junk.png", "theme.txt:2: junk.png is not a PNG file that can be read" },
        .{ "[default]\nbox = small.png", "theme.txt:2: small.png has no border that tells its parts" },
        .{ "[default]\nbox = half.png", "theme.txt:2: half-focus.png is not a PNG file that can be read" },
        .{ "[default]\nbox = ../good.png", "theme.txt:2: the picture has to be next to theme.txt: ../good.png" },
        .{ "[default]\nbox = /good.png", "theme.txt:2: the picture has to be next to theme.txt: /good.png" },
        .{ "[Popup]\ncolor = red", "theme.txt:2: there is no color here" },
        .{ "density = 0", "theme.txt:1: 0 is not from 0.25 to 16" },
        .{ "fade_inactive = maybe", "theme.txt:1: neither yes nor no: maybe" },
    }) |case| {
        var problem: flitz.Theme.Problem = .{};
        try testing.expectError(error.InvalidTheme, flitz.Theme.parse(case[0], &files, &problem));
        var buffer: [300]u8 = undefined;
        try testing.expectEqualStrings(case[1], try std.fmt.bufPrint(&buffer, "{f}", .{problem}));
    }
    // More than there is room for.
    const long: [500]u8 = @splat('x');
    var problem: flitz.Theme.Problem = .{};
    try testing.expectError(error.InvalidTheme, flitz.Theme.parse(&long, &.{}, &problem));
    try expect(100 < problem.text().len);
    // Cut off anywhere, and without memory at any time.
    const good = [_]flitz.Theme.File{ .{ .name = "button.png", .bytes = patch }, .{ .name = "field.PNG", .bytes = patch } };
    for (0..theme_text.len) |n| if (flitz.Theme.parse(theme_text[0..n], &good, null)) |t| t.deinit() else |_| {};
    app.gpa = gpa;
    for (0..1000) |n| {
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = n });
        app.gpa = failing.allocator();
        defer app.gpa = gpa;
        const t = flitz.Theme.parse(theme_text, &good, null) catch |err| {
            try expectEqual(error.OutOfMemory, err);
            continue;
        };
        t.deinit();
        break;
    } else return error.TestUnexpectedResult;
    var after: [flitz.Theme.styles.len]flitz.Style = undefined;
    try testing.expectEqual(others, stylesNow(&after));
    try testing.expectEqualSlices(flitz.Style, &before, &after);
}

test "a theme in a directory" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const patch = try flatPatch(gpa, 6, .{ 1, 2, 3 });
    defer gpa.free(patch);
    const path = ".zig-cache/tmp/" ++ tmp.sub_path;
    var problem: flitz.Theme.Problem = .{};
    try testing.expectError(error.InvalidTheme, flitz.Theme.load(path, &problem));
    try expect(std.mem.startsWith(u8, problem.text(), "there is no theme.txt in "));
    try testing.expectError(error.InvalidTheme, flitz.Theme.load(path ++ "/missing", &problem));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "theme.txt", .data = "density = 2\n[default]\nbox = a.png\n" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.png", .data = patch });
    const theme: *flitz.Theme = try .load(path, &problem);
    defer theme.deinit();
    theme.apply();
    // Two pixels for each unit.
    try expectEqual(3, flitz.Style.default.get(.box).insets.left);
}

/// Many rows with a check button, a field and a button that removes the row.
const Tasks = struct {
    browser: *flitz.Browser = undefined,
    names: std.ArrayList(u32) = .empty,
    done: std.ArrayList(bool) = .empty,
    typed: std.AutoHashMapUnmanaged(u32, u8) = .empty,
    stamp: *flitz.Widget,
    made: u32 = 0,
    filled: u32 = 0,
    reports: u32 = 0,

    fn from(context: ?*anyopaque) *Tasks {
        return @ptrCast(@alignCast(context.?));
    }
    fn deinit(t: *Tasks) void {
        t.names.deinit(testing.allocator);
        t.done.deinit(testing.allocator);
        t.typed.deinit(testing.allocator);
    }
    fn children(context: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) from(context).names.items.len else null;
    }
    fn get(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).stamp;
    }
    fn create(context: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        const t = from(context);
        t.made += 1;
        const line: *flitz.Group = try .create(g, .{}, "");
        const check: *flitz.Button = try .createCheck(line, .{}, "");
        check.widget.setCallback(checked, t);
        const input: *flitz.Input = try .create(line, .{}, "");
        input.widget.when = .{ .release = true };
        input.widget.setCallback(edited, t);
        const remove: *flitz.Button = try .create(line, .{}, "Remove");
        remove.widget.setCallback(removed, t);
        try line.setLayout(flitz.layout.row(&.{ flitz.layout.fixed(check), flitz.layout.grow(input), flitz.layout.fixed(remove) }), .{ .border = 0 });
        return &line.widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        const t = from(context);
        t.filled += 1;
        const parts = w.asGroup().?.children.items;
        _ = parts[0].setState(t.done.items[path[0]]);
        var buffer: [20]u8 = undefined;
        const name = t.names.items[path[0]];
        try parts[2].copyLabel(std.fmt.bufPrint(&buffer, "Remove {d}", .{name}) catch unreachable);
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", parts[1]));
        const text: []const u8 = if (t.typed.getPtr(name)) |c| c[0..1] else "";
        if (!std.mem.eql(u8, text, input.text())) try input.setText(text);
    }
    fn row(t: *Tasks, w: *const flitz.Widget) u32 {
        return t.browser.find(w).?.path()[0];
    }
    fn checked(w: *flitz.Widget, data: ?*anyopaque) void {
        const t = from(data);
        t.done.items[t.row(w)] = w.flags.state;
    }
    fn edited(w: *flitz.Widget, data: ?*anyopaque) void {
        const t = from(data);
        t.reports += 1;
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        t.typed.put(testing.allocator, t.names.items[t.row(w)], input.text()[0]) catch unreachable;
    }
    fn removed(w: *flitz.Widget, data: ?*anyopaque) void {
        const t = from(data);
        const i = t.row(w);
        _ = t.names.orderedRemove(i);
        _ = t.done.orderedRemove(i);
        t.browser.rowsChanged();
    }
    const vtable: flitz.Browser.Source.VTable = .{ .children = children, .item = get, .widgets = &.{ .create = create, .fill = fill } };

    /// The part of a row that is in sight.
    fn part(t: *Tasks, name: u32, i: usize) ?*flitz.Widget {
        for (t.browser.items.children.items) |line| {
            if (!line.visible()) continue;
            const mark = t.browser.find(line) orelse continue;
            if (t.names.items[mark.path()[0]] == name) return line.asGroup().?.children.items[i];
        }
        return null;
    }
    fn click(t: *Tasks, s: *Setup, name: u32, i: usize) !void {
        const w = t.part(name, i).?;
        const line = &w.parent.?.widget;
        try s.headless.click(t.browser.group.widget.topWindow().?, t.browser.group.widget.rect.x + line.rect.x + w.rect.x + @divTrunc(w.rect.w, 2), t.browser.group.widget.rect.y + line.rect.y + w.rect.y + @divTrunc(w.rect.h, 2));
        try app.check();
    }
};

test "rows of a source with widgets that work" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(320, 220, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var t: Tasks = .{ .stamp = &stamp.widget };
    defer t.deinit();
    const count = 100_000;
    for (0..count) |i| {
        try t.names.append(testing.allocator, @intCast(i));
        try t.done.append(testing.allocator, false);
    }
    const b: *flitz.Browser = try .create(&window.group, .init(10, 10, 300, 200), "");
    t.browser = b;
    b.source = .{ .context = &t, .vtable = &Tasks.vtable, .flat = true };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // As high as they measure, and no more than can be seen.
    const line = &t.part(0, 0).?.parent.?.widget;
    const high = (try line.measure()).h;
    try expectEqual(high, line.rect.h);
    try expectEqual(high * count, b.area.content.h);
    try expectEqual(b.area.view.right(), line.rect.right());
    const shown: u32 = @intCast(@divTrunc(b.area.view.h, high) + 2);
    try expect(t.made <= shown);

    // Each row has its own state.
    try t.click(&s, 1, 0);
    try expect(t.done.items[1] and !t.done.items[0] and !t.done.items[2]);
    try expectEqual(1, b.current.?.path()[0]);
    try expect(t.part(1, 0).?.takeFocus());
    for ([_]flitz.event.Key{ .end, .page_up, .page_up, .home }) |key| try press(&s, window, key, "");
    try expect(t.part(1, 0).?.flags.state and !t.part(0, 0).?.flags.state);
    // One for a row that is busy, one that has just lost it.
    try expect(t.made <= shown + 2);
    const all_made = t.made;

    // A row may go away in its own callback.
    try t.click(&s, 1, 2);
    try expectEqual(count - 1, t.names.items.len);
    try expect(t.part(1, 0) == null);
    try expect(!t.part(2, 0).?.flags.state);
    try expectText("Remove 2", t.part(2, 2).?.label);

    // What is being typed stays in its row when that is scrolled away.
    try t.click(&s, 2, 1);
    const field = t.part(2, 1).?;
    try expect(app.focus() == field);
    try press(&s, window, @fromBackingInt('x'), "x");
    try expectEqual(0, t.reports);
    // Not even now is it lost.
    b.rowsChanged();
    try app.check();
    try wheel(&s, window, 50, 50, 100);
    try app.check();
    try expect(t.part(5, 1) == null);
    try expect(app.focus() == field);
    try expectEqual(2, t.names.items[b.find(field).?.path()[0]]);
    for (0..8) |i| if (t.part(@intCast(100 + i), 1)) |w| try expect(w != field);
    // Reported for the right row.
    app.setFocus(&b.group.widget);
    try expectEqual(1, t.reports);
    try expectEqual('x', t.typed.get(2).?);
    try app.check();
    for (0..count) |i| if (t.part(@intCast(i), 1)) |w| {
        if (400 < i) break;
        // Still in its row, out of sight.
        if (i == 2) continue;
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        try expectText("", input.text());
    };
    try wheel(&s, window, 50, 50, -200);
    try app.check();
    const again: *flitz.Input = @alignCast(@fieldParentPtr("widget", t.part(2, 1).?));
    try expectText("x", again.text());

    // A button that is held stays with its row, and works on that one.
    const held = t.part(3, 2).?;
    const y = b.group.widget.rect.y + held.parent.?.widget.rect.y + held.rect.y + 5;
    const x = b.group.widget.rect.x + held.rect.x + 15;
    const before = t.names.items.len;
    try s.headless.post(window, .{ .pointer_move = .{ .x = x, .y = y } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expect(app.pushed() == held);
    b.area.scrollBy(0, 50 * high);
    try app.check();
    try expectEqual(3, t.names.items[b.find(held).?.path()[0]]);
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();
    try expectEqual(before - 1, t.names.items.len);
    try expect(std.mem.indexOfScalar(u32, t.names.items, 3) == null);
    try press(&s, window, .home, "");

    // The focus alone keeps a row, too.
    const only_focused = t.part(4, 0).?;
    try expect(only_focused.takeFocus());
    try wheel(&s, window, 50, 50, 100);
    try expect(app.focus() == only_focused and t.part(4, 0) == only_focused);
    try expect(only_focused.parent.?.widget.rect.bottom() <= 0);
    // But not when a button is clicked in another one.
    const far = t.names.items[b.first_visible.?.path()[0] + 1];
    const far_check = t.part(far, 0).?;
    try t.click(&s, far, 0);
    try expect(far_check.flags.state and app.focus() == &b.group.widget);
    try wheel(&s, window, 50, 50, -200);
    try expect(0 < t.part(4, 0).?.parent.?.widget.rect.y);

    // The arrow keys stay in the column, also where nothing was before.
    b.setCurrent(.init(&.{0}));
    try expect(t.part(0, 0).?.takeFocus());
    for (0..20) |_| try press(&s, window, .down, "");
    const now = b.current.?.path()[0];
    try expectEqual(20, now);
    try expect(app.focus() == t.part(t.names.items[now], 0).?);
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(t.done.items[now]);
    // Text can be dropped there.
    const target = t.part(t.names.items[now], 1).?;
    const row = &target.parent.?.widget;
    try expect(app.dragOver(window, 10 + row.rect.x + target.rect.x + 5, 10 + row.rect.y + target.rect.y + 5, .text));
    app.dragLeave();

    // Drawing one of them looks like drawing all.
    target.redraw();
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);

    // Other styles, as from a theme, give all rows another height.
    const old_size = flitz.Style.default.label_size;
    flitz.Style.default.label_size = 24;
    app.restyle();
    defer flitz.Style.default.label_size = old_size;
    try app.check();
    flitz.Style.default.label_size = old_size;
    const higher = @divExact(b.area.content.h, @as(i32, @intCast(t.names.items.len)));
    try expect(high < higher);
    app.restyle();
    try app.check();
    try expectEqual(high * @as(i32, @intCast(t.names.items.len)), b.area.content.h);

    // No rows, while one has the focus.
    try expect(app.focus() != &b.group.widget);
    t.names.clearRetainingCapacity();
    t.done.clearRetainingCapacity();
    b.rowsChanged();
    try app.check();
    try expect(app.focus() == &b.group.widget);
    try expect(t.made <= all_made + 2);
    // And without the source nothing is left of it.
    b.source = null;
    b.rowsChanged();
    try app.check();
    try expectEqual(0, b.items.children.items.len);
    _ = try b.add("text");
    try app.check();
    try expect((try b.first()) != null);
}

/// A tree whose leaves have a check button.
const Leaves = struct {
    folder: *flitz.Widget,
    open: [3]bool = @splat(false),
    on: [3][4]bool = @splat(@splat(false)),

    fn from(context: *anyopaque) *Leaves {
        return @ptrCast(@alignCast(context));
    }
    fn children(_: *anyopaque, path: []const u32) ?usize {
        return switch (path.len) {
            0 => 3,
            1 => 4,
            else => null,
        };
    }
    fn get(context: *anyopaque, path: []const u32) error{OutOfMemory}!*flitz.Widget {
        const l = from(context);
        l.folder.flags.state = path.len == 1 and l.open[path[0]];
        return l.folder;
    }
    fn flagsChanged(context: *anyopaque, path: []const u32, w: *flitz.Widget) void {
        if (path.len == 1) from(context).open[path[0]] = w.flags.state;
    }
    fn has(_: *anyopaque, path: []const u32) bool {
        return path.len == 2;
    }
    fn create(_: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Button.createCheck(g, .{}, "Leaf")).widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        _ = w.setState(from(context).on[path[0]][path[1]]);
    }
};

test "a tree from a source with widgets in some rows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 300, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "Folder", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var leaves: Leaves = .{ .folder = &stamp.widget };
    leaves.on[1][2] = true;
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 300), "");
    b.source = .{ .context = &leaves, .vtable = &.{
        .children = Leaves.children,
        .item = Leaves.get,
        .flagsChanged = Leaves.flagsChanged,
        .widgets = &.{ .create = Leaves.create, .fill = Leaves.fill, .has = Leaves.has },
    } };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(0, b.items.children.items.len);
    const closed = b.extent.h;
    try expect(try b.setOpen(.init(&.{1}), true));
    try app.check();
    try expectEqual(4, b.items.children.items.len);
    const high = b.items.children.items[0].rect.h;
    try expectEqual(closed + 4 * high, b.extent.h);
    for (b.items.children.items) |w| {
        const m = b.find(w).?;
        try expectEqual(m.path()[1] == 2, w.flags.state);
        // Next to the lines.
        try expect(b.area.view.x < w.rect.x);
    }
    // Closing takes the focus out.
    b.setCurrent(.init(&.{1}));
    try expect(b.group.widget.takeFocus());
    try press(&s, window, .down, "");
    try expect(b.items.widget.containsOptional(app.focus()));
    try expect(try b.setOpen(.init(&.{1}), false));
    try expect(app.focus() == &b.group.widget);
    try app.check();
    for (b.items.children.items) |w| try expect(!w.visible());
    try expectEqual(closed, b.extent.h);
}

test "the arrow keys keep what was chosen in a browser row" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    const check: *flitz.Button = try .createCheck(b.items, .{}, "Check");
    const choice: *flitz.Menu = try .create(.choice, b.items, .{}, "");
    for ([_][]const u8{ "One", "Two", "Three" }) |name| _ = try choice.add(name, null, null);
    choice.setValue(2);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    b.setCurrent(.init(&.{0}));
    try expect(check.widget.takeFocus());
    try press(&s, window, .down, "");
    try expect(app.focus() == choice.widget());
    try expectEqual(2, choice.value());
}

/// A table with a name that can be edited, a number that must be even, and one that cannot be edited.
const EditTable = struct {
    const Row = struct { name: [12]u8 = @splat(0), number: u32, is_fixed: bool = false };

    list: std.ArrayList(Row) = .empty,
    edits: u32 = 0,
    last: flitz.Table.Place = .{ .row = 0, .column = 0 },
    table: *flitz.Table = undefined,
    text: [40]u8 = undefined,
    then: enum { nothing, sort, remove } = .nothing,

    fn from(context: *anyopaque) *EditTable {
        return @ptrCast(@alignCast(context));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const m = from(context);
        const r = &m.list.items[row];
        return switch (column) {
            0 => .{ .text = std.mem.sliceTo(&r.name, 0), .read_only = r.is_fixed },
            1 => .{ .text = "always" },
            else => .{
                .text = std.fmt.bufPrint(m.text[0..20], "{d} km", .{r.number}) catch unreachable,
                .edit_text = std.fmt.bufPrint(m.text[20..], "{d}", .{r.number}) catch unreachable,
            },
        };
    }
    fn edit(context: *anyopaque, row: usize, column: usize, text: []const u8) error{OutOfMemory}!bool {
        const m = from(context);
        m.edits += 1;
        m.last = .{ .row = row, .column = column };
        const r = &m.list.items[row];
        if (column == 0) {
            if (r.name.len < text.len) return false;
            r.name = @splat(0);
            @memcpy(r.name[0..text.len], text);
        } else {
            const number = std.fmt.parseInt(u32, text, 10) catch return false;
            if (number % 2 != 0) return false;
            r.number = number;
        }
        switch (m.then) {
            .nothing => {},
            .sort => {
                std.mem.reverse(Row, m.list.items);
                try m.table.rowsChanged();
            },
            .remove => {
                _ = m.list.orderedRemove(row);
                try m.table.rowsRemoved(row, 1);
            },
        }
        return true;
    }
    fn callback(_: *flitz.Widget, data: ?*anyopaque) void {
        const m = from(data.?);
        calls += 1;
        if (m.table.reason == .column) std.mem.reverse(Row, m.list.items);
    }
    fn name(m: *const EditTable, row: usize) []const u8 {
        return std.mem.sliceTo(&m.list.items[row].name, 0);
    }
};

test "editing the cells of a table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var m: EditTable = .{};
    defer m.list.deinit(gpa);
    for (0..100) |i| {
        var r: EditTable.Row = .{ .number = @intCast(2 * i), .is_fixed = i == 3 };
        _ = std.fmt.bufPrint(&r.name, "row{d}", .{i}) catch unreachable;
        try m.list.append(gpa, r);
    }
    const window: *flitz.Window = try .create(320, 240, "test");
    defer window.destroy();
    const t: *flitz.Table = try .create(&window.group, .init(10, 10, 300, 180), "");
    const other: *flitz.Input = try .create(&window.group, .init(100, 200, 100, 25), "");
    m.table = t;
    t.row_height = 20;
    try t.setColumns(&.{
        .{ .label = "Name", .width = 90, .editable = true },
        .{ .label = "Fixed", .width = 60 },
        .{ .label = "Number", .width = 90, .editable = true, .accepts = .integer },
    });
    try t.setSource(.{ .context = &m, .vtable = &.{ .rows = EditTable.rows, .cell = EditTable.cell, .edit = EditTable.edit } });
    t.group.widget.setCallback(EditTable.callback, &m);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const x = t.group.widget.rect.x + t.area.view.x + 20;
    const y = t.group.widget.rect.y + t.area.view.y + 10;
    const Do = struct {
        fn twice(setup: *Setup, w: *flitz.Window, at_x: i32, at_y: i32) !void {
            for (0..2) |_| {
                try setup.headless.click(w, at_x, at_y);
                try app.check();
            }
        }
        /// Over all that is there, as it is selected at first.
        fn typed(setup: *Setup, w: *flitz.Window, text: []const u8) !void {
            for (0..text.len) |i| try setup.headless.post(w, .{ .key = .{ .key = .char(text[i]), .down = true, .text = text[i .. i + 1] } });
            try app.check();
        }
    };

    // A double click opens the field where the cell is, and enter keeps the text.
    try Do.twice(&s, window, x, y + 20);
    try expectEqual(flitz.Table.Place{ .row = 1, .column = 0 }, t.editing.?);
    const field = &t.editor.?.widget;
    try expect(app.focus() == field);
    try expect(field.rect.eql(.init(t.area.view.x, t.area.view.y + 20, 90, 20)));
    try expectText("row1", t.editor.?.text());
    try Do.typed(&s, window, "new");
    // Drawing only the field looks like drawing all.
    const alone = try gpa.dupe(u32, window.surface.pixels);
    defer gpa.free(alone);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    try expectEqual(0, m.edits);
    try press(&s, window, .enter, "");
    try expectEqual(1, m.edits);
    try expectText("new", m.name(1));
    try expect(t.editing == null and !field.visible() and app.focus() == &t.group.widget);

    // Escape does not, nor does it close the window. Nothing is told if nothing has changed.
    try press(&s, window, .f2, "");
    try expectEqual(1, t.editing.?.row);
    try Do.typed(&s, window, "zzz");
    try press(&s, window, .escape, "");
    try expect(t.editing == null and window.handle != null);
    try expect(try t.startEdit(1, 0));
    try press(&s, window, .enter, "");
    try expectEqual(1, m.edits);
    try expectText("new", m.name(1));

    // Those that cannot be edited are activated instead.
    calls = 0;
    try Do.twice(&s, window, x + 90, y + 40);
    try expect(t.editing == null and t.reason == .activated);
    try Do.twice(&s, window, x, y + 60);
    try expect(t.editing == null);
    try expect(!try t.startEdit(3, 0) and !try t.startEdit(0, 1) and !try t.startEdit(0, 7) and !try t.startEdit(1000, 0));

    // Tab goes on to the next cell that can be edited, and shift with it back.
    try expect(try t.startEdit(2, 0));
    try Do.typed(&s, window, "two");
    try press(&s, window, .tab, "");
    try expectText("two", m.name(2));
    try expectEqual(flitz.Table.Place{ .row = 2, .column = 2 }, t.editing.?);
    // Without what is only there to be read.
    try expectText("4", t.editor.?.text());
    try press(&s, window, .tab, "");
    // Row 3 has a fixed name.
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 2 }, t.editing.?);
    try expectEqual(3, t.current.?);
    try hold(&s, window, .tab, .{ .shift = true });
    try expectEqual(flitz.Table.Place{ .row = 2, .column = 2 }, t.editing.?);
    try press(&s, window, .down, "");
    try press(&s, window, .down, "");
    try expectEqual(flitz.Table.Place{ .row = 4, .column = 2 }, t.editing.?);

    // Only numbers can be typed, and the program may refuse one.
    const before = m.edits;
    try Do.typed(&s, window, "7x");
    try expectText("7", t.editor.?.text());
    for ([_]flitz.event.Key{ .enter, .tab, .down }) |key| {
        try press(&s, window, key, "");
        try expectEqual(4, t.editing.?.row);
        try expect(app.focus() == field);
    }
    try expectEqual(before + 3, m.edits);
    try Do.typed(&s, window, "70");
    // Another widget gets the focus, so this is done.
    try s.headless.click(window, other.widget.rect.x + 20, other.widget.rect.y + 10);
    try app.check();
    try expect(t.editing == null and app.focus() == &other.widget);
    try expectEqual(70, m.list.items[4].number);

    // While the window does not have the keyboard it waits.
    try expect(try t.startEdit(5, 0));
    try app.check();
    try Do.typed(&s, window, "wait");
    try s.headless.post(window, .focus_out);
    try app.check();
    try expect(t.editing != null and app.focus() == null);
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(app.focus() == field);
    try expectText("wait", t.editor.?.text());

    // It stays with its row, and scrolls with it.
    var added: EditTable.Row = .{ .number = 0 };
    added.name[0] = '+';
    try m.list.insertSlice(gpa, 2, &.{ added, added });
    try t.rowsInserted(2, 2);
    try app.check();
    try expectEqual(7, t.editing.?.row);
    try expectEqual(t.area.view.y + 7 * 20 - t.area.y, field.rect.y);
    _ = m.list.orderedRemove(0);
    try t.rowsRemoved(0, 1);
    try expectEqual(6, t.editing.?.row);
    try app.check();
    const old = field.rect;
    try wheel(&s, window, x, y, 10);
    try app.check();
    try expect(field.rect.bottom() < 0);
    // A click where it was selects what is there now, and keeps the text in its own row.
    try s.headless.click(window, 10 + old.x + 5, 10 + old.y + 5);
    try app.check();
    try expect(t.editing == null and 6 < t.current.?);
    try expectText("wait", m.name(6));
    // Typing scrolls back to it.
    try expect(try t.startEdit(6, 0));
    try app.check();
    try wheel(&s, window, x, y, 10);
    try Do.typed(&s, window, "back");
    try expect(t.area.view.y <= field.rect.y and field.rect.bottom() <= t.area.view.bottom());

    // A header sorts the rows. The text was for the row as it was before.
    try s.headless.click(window, x, 10 + 8);
    try app.check();
    try expect(t.editing == null);
    try expectText("back", m.name(m.list.items.len - 1 - 6));
    // The program may do it, too, or remove the row.
    t.area.scrollTo(0, 0);
    try expect(try t.startEdit(0, 0));
    m.then = .sort;
    try Do.typed(&s, window, "last");
    try press(&s, window, .enter, "");
    try expectText("last", m.name(m.list.items.len - 1));
    try expect(t.editing == null);
    m.then = .remove;
    const count = m.list.items.len;
    try expect(try t.startEdit(count - 1, 0));
    try Do.typed(&s, window, "gone");
    try press(&s, window, .tab, "");
    try expectEqual(count - 1, m.list.items.len);
    m.then = .nothing;
    _ = try t.stopEdit(false);

    // The row goes away while it is edited.
    try expect(try t.startEdit(1, 0));
    const now = m.edits;
    try Do.typed(&s, window, "x");
    _ = m.list.orderedRemove(1);
    try t.rowsRemoved(1, 1);
    try expect(t.editing == null and app.focus() == &t.group.widget);
    try expectEqual(now, m.edits);

    // Text can be dropped into it, and it is kept when the table is hidden.
    try expect(try t.startEdit(1, 0));
    try app.check();
    try expect(app.dragOver(window, 10 + field.rect.x + 5, 10 + field.rect.y + 5, .text));
    app.dragLeave();
    try Do.typed(&s, window, "kept");
    t.group.widget.hide();
    try expect(t.editing == null);
    try expectText("kept", m.name(1));
    t.group.widget.show();
    try app.check();
    // With several rows selected, those stay so.
    t.multiple = true;
    try t.rowsChanged();
    _ = t.setSelected(5, true);
    try expect(try t.startEdit(1, 0));
    try expect(t.isSelected(5) and !t.isSelected(1));
    try press(&s, window, .escape, "");
    // Enter ends it also if there are several lines.
    m.list.items[1].name = "a\nb".* ++ @as([9]u8, @splat(0));
    try expect(try t.startEdit(1, 0));
    t.editor.?.select(3, 3);
    try hold(&s, window, .enter, .{ .ctrl = true });
    try Do.typed(&s, window, "c");
    try press(&s, window, .enter, "");
    try expect(t.editing == null);
    try expectText("a\nb\nc", m.name(1));
    // It is fine to end with an open field.
    try expect(try t.startEdit(1, 0));
}

/// A table with an input field, a check, a choice, a bar and a button in each row.
const Orders = struct {
    const Order = struct { number: u32, text: u8 = 0, is_paid: bool = false, way: u8 = 0, name: u8 = 'n' };

    list: std.ArrayList(Order) = .empty,
    table: *flitz.Table = undefined,
    made: u32 = 0,
    filled: u32 = 0,
    reports: u32 = 0,
    replaces: bool = false,

    fn from(context: ?*anyopaque) *Orders {
        return @ptrCast(@alignCast(context.?));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const order = &from(context).list.items[row];
        return switch (column) {
            0 => .{ .text = (&order.name)[0..1] },
            2 => .{ .text = if (order.is_paid) "paid" else "open", .color = .rgb(220, 240, 220) },
            else => .{ .text = "-" },
        };
    }
    fn edit(context: *anyopaque, row: usize, _: usize, text: []const u8) error{OutOfMemory}!bool {
        const o = from(context);
        o.list.items[row].name = if (text.len == 1) text[0] else return false;
        if (o.replaces) {
            std.mem.reverse(Order, o.list.items);
            try o.table.rowsChanged();
        }
        return true;
    }
    fn has(context: *anyopaque, row: usize, column: usize) bool {
        return column != 5 or from(context).list.items[row].number != 3;
    }
    fn create(context: *anyopaque, g: *flitz.Group, column: usize) error{OutOfMemory}!*flitz.Widget {
        from(context).made += 1;
        const w = switch (column) {
            1 => input: {
                const input: *flitz.Input = try .create(g, .{}, "");
                input.widget.when = .{ .release = true };
                break :input &input.widget;
            },
            2 => &(try flitz.Button.createCheck(g, .{}, "")).widget,
            3 => choice: {
                const menu: *flitz.Menu = try .create(.choice, g, .{}, "");
                for ([_][]const u8{ "train", "ship", "bicycle" }) |name| _ = try menu.add(name, null, null);
                break :choice &menu.group.widget;
            },
            4 => &(try flitz.ProgressBar.create(.horizontal, g, .{}, "")).widget,
            else => &(try flitz.Button.create(g, .{}, "Remove")).widget,
        };
        w.setCallback(used, context);
        return w;
    }
    fn fill(context: *anyopaque, row: usize, column: usize, w: *flitz.Widget) error{OutOfMemory}!void {
        const o = from(context);
        o.filled += 1;
        const order = &o.list.items[row];
        switch (column) {
            1 => {
                const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
                const text: []const u8 = if (order.text == 0) "" else (&order.text)[0..1];
                if (!std.mem.eql(u8, text, input.text())) try input.setText(text);
            },
            2 => _ = w.setState(order.is_paid),
            else => {},
        }
    }
    fn used(w: *flitz.Widget, data: ?*anyopaque) void {
        const o = from(data);
        const place = o.table.placeOf(w) orelse return;
        const order = &o.list.items[place.row];
        o.reports += 1;
        switch (place.column) {
            1 => {
                const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
                order.text = if (input.text().len == 0) 0 else input.text()[0];
            },
            2 => order.is_paid = w.flags.state,
            5 => {
                _ = o.list.orderedRemove(place.row);
                o.table.rowsRemoved(place.row, 1) catch unreachable;
            },
            else => {},
        }
    }
    const kit: flitz.Table.Source.Widgets = .{ .create = create, .fill = fill, .has = has };
    const vtable: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell, .edit = edit, .widgets = &kit };
    const columns = [_]flitz.Table.Column{
        .{ .label = "Name", .width = 40, .editable = true },
        .{ .label = "Note", .width = 60, .widgets = true },
        .{ .label = "Paid", .widgets = true, .alignment = .center },
        .{ .label = "By", .widgets = true },
        .{ .label = "Done", .width = 50, .widgets = true, .editable = true },
        .{ .widgets = true },
    };

    fn start(o: *Orders, parent: *flitz.Group, rect: flitz.Rectangle, count: usize) !void {
        for (0..count) |i| try o.list.append(testing.allocator, .{ .number = @intCast(i) });
        o.table = try .create(parent, rect, "");
        try o.table.setColumns(&columns);
        try o.table.setSource(.{ .context = o, .vtable = &vtable });
    }
    fn part(o: *Orders, number: u32, column: usize) ?*flitz.Widget {
        for (o.list.items, 0..) |order, row| if (order.number == number) return o.table.widgetAt(row, column);
        return null;
    }
    fn click(o: *Orders, s: *Setup, w: *const flitz.Widget) !void {
        const at = o.table.group.widget.rect;
        try s.headless.click(o.table.group.widget.topWindow().?, at.x + w.rect.x + @divTrunc(w.rect.w, 2), at.y + w.rect.y + @divTrunc(w.rect.h, 2));
        try app.check();
    }
};

test "a table with widgets in its cells" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 220, "test");
    defer window.destroy();
    var o: Orders = .{};
    defer o.list.deinit(testing.allocator);
    const count = 100_000;
    try o.start(&window.group, .init(10, 10, 420, 200), count);
    const t = o.table;
    // It measures them even before it is shown.
    const size = try t.group.widget.measure();
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(size, try t.group.widget.measure());

    // Rows are as high as the highest one, and columns without a width as wide as theirs.
    var high: i32 = 0;
    for (1..6) |column| high = @max(high, (try o.part(0, column).?.measure()).h);
    try expectEqual(high * count, t.area.content.h);
    try expectEqual((try o.part(0, 5).?.measure()).w, t.columnWidth(5));
    try expect((try o.part(0, 3).?.measure()).w <= t.columnWidth(3));
    // Only one that is not at the left keeps its own width.
    const check = o.part(0, 2).?;
    try expectEqual((try check.measure()).w, check.rect.w);
    try expect(@abs(check.rect.x + @divTrunc(check.rect.w, 2) - (t.area.view.x + 100 + @divTrunc(t.columnWidth(2), 2))) <= 1);
    try expectEqual(60, o.part(0, 1).?.rect.w);
    const shown: u32 = @intCast(@divTrunc(t.area.view.h, high) + 2);
    try expect(o.made <= 5 * shown);
    // One row has text there.
    try expect(o.part(3, 5) == null and o.part(3, 4) != null);

    // Each row has its own state, and the click selects the row.
    try o.click(&s, o.part(1, 2).?);
    try expect(o.list.items[1].is_paid and !o.list.items[0].is_paid and !o.list.items[2].is_paid);
    try expectEqual(1, t.current.?);
    try expect(o.part(1, 2).?.takeFocus());
    for ([_]flitz.event.Key{ .end, .page_up, .home }) |key| try press(&s, window, key, "");
    try expect(app.focus() == o.part(0, 2).?);
    try expect(o.part(1, 2).?.flags.state and !o.part(0, 2).?.flags.state);
    try expect(o.made <= 5 * (shown + 2));
    // What takes no clicks leaves them to the table. It is not edited.
    try o.click(&s, o.part(2, 4).?);
    try expectEqual(2, t.current.?);
    try o.click(&s, o.part(2, 4).?);
    try expect(t.editing == null and t.reason == .activated);
    try expect(!try t.startEdit(2, 4) and try t.startEdit(2, 0));
    // Tab goes over it to the next name.
    try press(&s, window, .tab, "");
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 0 }, t.editing.?);
    try press(&s, window, .escape, "");
    try expectEqual(3, t.current.?);

    // The keys go from cell to cell, but not to a bar, and at the end to other widgets.
    t.chosen_column = 0;
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(app.focus() == o.part(3, 1).?);
    try expectText(" ", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", o.part(3, 1).?))).text());
    try press(&s, window, .backspace, "");
    try press(&s, window, .tab, "");
    try expect(app.focus() == o.part(3, 2).?);
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(o.list.items[3].is_paid);
    try press(&s, window, .down, "");
    try expect(app.focus() == o.part(4, 2).? and t.current.? == 4);
    try press(&s, window, .right, "");
    try expect(app.focus() == o.part(4, 3).?);
    try press(&s, window, .right, "");
    try expect(app.focus() == o.part(4, 5).?);
    try hold(&s, window, .tab, .{ .shift = true });
    try expect(app.focus() == o.part(4, 3).?);
    try press(&s, window, .escape, "");
    try expect(app.focus() == &t.group.widget and window.handle != null);
    // Where there is none in the next row the table gets the focus.
    try expect(o.part(4, 5).?.takeFocus());
    try press(&s, window, .up, "");
    try expect(app.focus() == &t.group.widget and t.current.? == 3);

    // What is typed stays in its row when that moves or is scrolled away.
    const field = o.part(2, 1).?;
    try o.click(&s, field);
    try expect(app.focus() == field);
    try press(&s, window, @fromBackingInt('x'), "x");
    const reports = o.reports;
    try o.list.insertSlice(testing.allocator, 0, &.{ .{ .number = 900_000 }, .{ .number = 900_001 } });
    try t.rowsInserted(0, 2);
    try expectEqual(flitz.Table.Place{ .row = 4, .column = 1 }, t.placeOf(field).?);
    try app.check();
    try expect(o.part(2, 1).? == field and field.rect.y == t.area.view.y + 4 * high - t.area.y);
    try wheel(&s, window, 50, 50, 100);
    try app.check();
    try expect(app.focus() == field and field.rect.bottom() <= 0);
    try expectEqual(4, t.placeOf(field).?.row);
    app.setFocus(&t.group.widget);
    try expectEqual(reports + 1, o.reports);
    try expectEqual('x', o.list.items[4].text);
    try wheel(&s, window, 50, 50, -200);
    try app.check();
    const others = @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", o.part(1, 1).?)));
    try expectText("", others.text());
    try expectText("x", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", o.part(2, 1).?))).text());

    // A row may go away in its own callback.
    try o.click(&s, o.part(1, 5).?);
    try expectEqual(count + 1, o.list.items.len);
    try expect(o.part(1, 2) == null and o.part(2, 2) != null);
    try expect(!o.part(2, 2).?.flags.state and o.part(3, 2).?.flags.state);
    // With the focus in it, and by the program.
    try expect(o.part(0, 2).?.takeFocus());
    const row = t.placeOf(app.focus().?).?.row;
    _ = o.list.orderedRemove(row);
    try t.rowsRemoved(row, 1);
    try app.check();
    try expect(app.focus() == &t.group.widget);

    // The click ends editing, which sorts the rows. It is for the row that is there after that.
    o.replaces = true;
    try expect(try t.startEdit(0, 0));
    try app.check();
    try press(&s, window, @fromBackingInt('z'), "z");
    const place = o.part(2, 2).?.rect;
    const place_row = t.placeOf(o.part(2, 2).?).?.row;
    // It is not the same as the row that is there before.
    o.list.items[count - 1 - place_row].is_paid = !o.list.items[place_row].is_paid;
    const paid = o.list.items[count - 1 - place_row].is_paid;
    try s.headless.click(window, 10 + place.x + 6, 10 + place.y + 10);
    try app.check();
    o.replaces = false;
    try expectEqual('z', o.list.items[count - 1].name);
    try expectEqual(!paid, o.list.items[place_row].is_paid);

    // The focus does not stay in a row out of sight when a button is clicked elsewhere, and what
    // was typed there is kept.
    const left = t.widgetAt(1, 1).?;
    const left_number = o.list.items[1].number;
    try expect(left.takeFocus());
    try press(&s, window, @fromBackingInt('q'), "q");
    try wheel(&s, window, 50, 50, 30);
    try app.check();
    try expect(app.focus() == left);
    const seen = for (t.pool.items) |p| {
        if (p.column == 2 and p.widget.visible() and t.area.view.y + 2 < p.widget.rect.y) break p.widget;
    } else unreachable;
    const seen_row = t.placeOf(seen).?.row;
    const was_paid = o.list.items[seen_row].is_paid;
    try o.click(&s, seen);
    try expect(app.focus() == &t.group.widget);
    for (o.list.items) |order| if (order.number == left_number) try expectEqual('q', order.text);
    try press(&s, window, @fromBackingInt(' '), " ");
    try expect(app.focus() == seen);
    try expectEqual(was_paid, o.list.items[seen_row].is_paid);
    try press(&s, window, .home, "");
    app.setFocus(&t.group.widget);
    try app.check();
    // Text can be dropped there.
    const target = t.widgetAt(1, 1).?;
    try expect(app.dragOver(window, 10 + target.rect.x + 5, 10 + target.rect.y + 5, .text));
    app.dragLeave();
    // Drawing one of them looks like drawing all, also in a selected row.
    _ = t.selectOnly(1);
    try app.check();
    for (1..6) |column| {
        const w = t.widgetAt(1, column) orelse continue;
        w.redraw();
        try app.check();
    }
    const before = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(before);
    const changing = t.widgetAt(1, 2).?;
    try expect(changing.setState(!changing.flags.state));
    try app.check();
    const alone = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(alone);
    try expect(!std.mem.eql(u32, before, alone));
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    // The program changes a row that is in sight.
    o.list.items[1].is_paid = !changing.flags.state;
    try t.rowsChanged();
    try app.check();
    try expectEqual(o.list.items[1].is_paid, t.widgetAt(1, 2).?.flags.state);
    // The text for copying comes from the source.
    const copied = try t.selectedText(testing.allocator);
    defer testing.allocator.free(copied);
    try expectText(if (o.list.items[1].is_paid) "n\t-\tpaid\t-\t-\t-\n" else "n\t-\topen\t-\t-\t-\n", copied);

    // Many selected rows stay so when a widget is used.
    t.multiple = true;
    try t.rowsChanged();
    _ = t.setSelected(4, true);
    try app.check();
    try o.click(&s, t.widgetAt(2, 2).?);
    try expect(t.isSelected(4) and !t.isSelected(2) and t.current.? == 2);

    // A theme with larger text makes the rows higher, and back.
    const old_size = flitz.Style.default.label_size;
    flitz.Style.default.label_size = 30;
    app.restyle();
    defer flitz.Style.default.label_size = old_size;
    try app.check();
    try expect(high * count < t.area.content.h);
    flitz.Style.default.label_size = old_size;
    app.restyle();
    try app.check();
    try expectEqual(high * count, t.area.content.h);

    // Other columns, from the callback of a widget in the old ones, and no rows, and no source.
    const Change = struct {
        fn columns(_: *flitz.Widget, data: ?*anyopaque) void {
            const table: *flitz.Table = @ptrCast(@alignCast(data.?));
            table.setColumns(Orders.columns[0..3]) catch unreachable;
        }
    };
    const last = t.widgetAt(0, 3).?;
    last.setCallback(Change.columns, t);
    try expect(last.takeFocus());
    last.doCallback();
    try expect(t.placeOf(last) == null and app.focus() == &t.group.widget);
    // It still calls back, so it is only destroyed after that.
    try expect(std.mem.indexOfScalar(*flitz.Widget, t.retired.items, last) != null);
    try app.check();
    try expect(t.widgetAt(0, 2) != null and t.pool.items.len <= 2 * (shown + 1));
    try expect(t.widgetAt(0, 2).?.takeFocus());
    o.list.clearRetainingCapacity();
    try t.rowsChanged();
    try app.check();
    try expect(app.focus() == &t.group.widget);
    try t.setSource(null);
    try app.check();
    try expectEqual(0, t.pool.items.len + t.retired.items.len);
}

/// Rows with a name and a number, and a third column that only the source can compare.
const SortTable = struct {
    const Row = struct { name: []const u8, amount: []const u8, rank: u8 };

    list: std.ArrayList(Row) = .empty,
    has_heights: bool = false,
    edited: ?usize = null,

    fn from(context: *anyopaque) *SortTable {
        return @ptrCast(@alignCast(context));
    }
    fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const r = from(context).list.items[row];
        return switch (column) {
            0 => .{ .text = r.name },
            1 => .{ .text = r.amount },
            else => .{ .text = "?" },
        };
    }
    fn height(_: *anyopaque, row: usize) i32 {
        // The third one is hidden.
        return if (row == 2) 0 else 10 + 5 * @as(i32, @intCast(row));
    }
    fn compare(context: *anyopaque, a: usize, b: usize, _: usize) std.math.Order {
        const list = from(context).list.items;
        return std.math.order(list[a].rank, list[b].rank);
    }
    fn edit(context: *anyopaque, row: usize, _: usize, _: []const u8) error{OutOfMemory}!bool {
        from(context).edited = row;
        return true;
    }
    fn shown(t: *const flitz.Table, wanted: []const usize) !void {
        try expectEqual(wanted.len, t.count);
        for (wanted, 0..) |row, place| {
            errdefer std.debug.print("place {d}\n", .{place});
            try expectEqual(row, t.rowAt(place));
            try expectEqual(place, t.placeOfRow(row));
        }
    }
    const even: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell, .compare = compare, .edit = edit };
    const uneven: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell, .compare = compare, .edit = edit, .height = height };
};

test "a table that sorts its rows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(320, 240, "test");
    defer window.destroy();
    var m: SortTable = .{};
    defer m.list.deinit(testing.allocator);
    try m.list.appendSlice(testing.allocator, &.{
        .{ .name = "b", .amount = "12 km", .rank = 2 },
        .{ .name = "a10", .amount = "none", .rank = 1 },
        .{ .name = "", .amount = "\u{2212}3.5 km", .rank = 2 },
        .{ .name = "A2", .amount = "12", .rank = 0 },
        .{ .name = "c", .amount = "$ 1.25", .rank = 9 },
    });
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    try t.setColumns(&.{
        .{ .label = "Name", .width = 90, .sort = .text, .editable = true },
        .{ .label = "Amount", .width = 90, .sort = .number },
        .{ .label = "Rank", .width = 50, .sort = .compare },
        .{ .label = "Not", .width = 40 },
    });
    t.row_height = 20;
    t.multiple = true;
    try t.setSource(.{ .context = &m, .vtable = &SortTable.even });
    t.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 3, 4 });
    const x = t.area.view.x;
    const top = t.area.view.y;
    const head = t.heads.strip.y + 5;

    // Empty ones and those without a number are always at the end.
    calls = 0;
    try single(&s, window, x + 20, head, .{});
    try app.check();
    try expectEqual(1, calls);
    try expect(t.reason == .column);
    try SortTable.shown(t, &.{ 3, 1, 0, 4, 2 });
    try single(&s, window, x + 20, head, .{});
    try app.check();
    try SortTable.shown(t, &.{ 4, 0, 1, 3, 2 });
    try single(&s, window, x + 100, head, .{});
    try app.check();
    // Equal ones stay as they were, also the other way round.
    try SortTable.shown(t, &.{ 2, 4, 0, 3, 1 });
    try single(&s, window, x + 100, head, .{});
    try app.check();
    try SortTable.shown(t, &.{ 0, 3, 4, 2, 1 });
    // One that does not sort changes nothing.
    try single(&s, window, x + 250, head, .{});
    try app.check();
    try expectEqual(flitz.Table.Sorted{ .column = 1, .descending = true }, t.sorted.?);
    t.setSorted(.{ .column = 2 });
    try app.check();
    try SortTable.shown(t, &.{ 3, 1, 0, 2, 4 });

    // Clicks and keys go by what is seen, and tell the numbers of the source.
    try single(&s, window, x + 5, top + 30, .{});
    try expectEqual(1, t.current.?);
    try single(&s, window, x + 5, top + 70, .{ .shift = true });
    var buffer: [8]usize = undefined;
    try testing.expectEqualSlices(usize, &.{ 0, 1, 2 }, rowsSelected(t, &buffer));
    // Copied as they are shown.
    const text = try t.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try expectText("a10\tnone\t?\t?\nb\t12 km\t?\t?\n\t\u{2212}3.5 km\t?\t?\n", text);
    try press(&s, window, .down, "");
    try expectEqual(4, t.current.?);
    try press(&s, window, .home, "");
    try expectEqual(3, t.current.?);
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectEqual(5, rowsSelected(t, &buffer).len);

    // The selected ones stay so in another order.
    _ = t.selectOnly(4);
    t.setSorted(.{ .column = 0, .descending = true });
    try app.check();
    try SortTable.shown(t, &.{ 4, 0, 1, 3, 2 });
    try expect(t.isSelected(4) and t.current.? == 4);
    try expectEqual(1, rowsSelected(t, &buffer).len);

    // Editing, and going on to the row that is seen below.
    try expect(try t.startEdit(0, 0));
    try app.check();
    try expectEqual(top + 20, t.editor.?.widget.rect.y);
    try press(&s, window, @fromBackingInt('z'), "z");
    try press(&s, window, .down, "");
    try expectEqual(0, m.edited.?);
    try expectEqual(flitz.Table.Place{ .row = 1, .column = 0 }, t.editing.?);
    try press(&s, window, .tab, "");
    try expectEqual(flitz.Table.Place{ .row = 3, .column = 0 }, t.editing.?);
    try press(&s, window, .escape, "");

    // Changes are only sorted in when the program says so.
    m.list.items[0].name = "zebra";
    try app.check();
    try SortTable.shown(t, &.{ 4, 0, 1, 3, 2 });
    try t.rowsChanged();
    try app.check();
    try SortTable.shown(t, &.{ 0, 4, 1, 3, 2 });
    try m.list.insert(testing.allocator, 1, .{ .name = "k", .amount = "", .rank = 5 });
    try t.rowsInserted(1, 1);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 5, 2, 4, 3 });
    // The focus stays near to where the removed row was seen.
    _ = t.selectOnly(5);
    _ = m.list.orderedRemove(5);
    try t.rowsRemoved(5, 1);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 4, 3 });
    try expectEqual(2, t.current.?);
    _ = t.selectOnly(3);
    _ = m.list.orderedRemove(3);
    try t.rowsRemoved(3, 1);
    try app.check();
    try expectEqual(3, t.current.?);

    // Rows of different heights, one of them hidden.
    try t.setSource(.{ .context = &m, .vtable = &SortTable.uneven });
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 3 });
    t.setSorted(.{ .column = 0 });
    try app.check();
    try SortTable.shown(t, &.{ 3, 2, 1, 0 });
    try single(&s, window, x + 5, top + 26, .{});
    try expectEqual(1, t.current.?);
    try single(&s, window, x + 5, top + 24, .{});
    try expectEqual(3, t.current.?);
    try press(&s, window, .end, "");
    try expectEqual(0, t.current.?);
    // And back to the order of the source, or no rows at all.
    t.setSorted(null);
    try app.check();
    try SortTable.shown(t, &.{ 0, 1, 2, 3 });
    t.setSorted(.{ .column = 1 });
    m.list.clearRetainingCapacity();
    try t.rowsChanged();
    try app.check();
    try expectEqual(0, t.count);
}

test "widgets in the cells of a sorted table" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(440, 220, "test");
    defer window.destroy();
    var o: Orders = .{};
    defer o.list.deinit(testing.allocator);
    try o.start(&window.group, .init(10, 10, 420, 200), 50);
    const t = o.table;
    for (0..50) |i| o.list.items[i].name = @intCast('A' + i);
    var columns = Orders.columns;
    columns[0].sort = .text;
    try t.setColumns(&columns);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const field = o.part(1, 1).?;
    try expect(field.takeFocus());
    try press(&s, window, @fromBackingInt('x'), "x");
    t.setSorted(.{ .column = 0, .descending = true });
    try app.check();
    // It went along with its row, which is out of sight now.
    try expectEqual(1, t.placeOf(field).?.row);
    try expect(app.focus() == field and field.rect.bottom() <= 0);
    app.setFocus(&t.group.widget);
    try expectEqual('x', o.list.items[1].text);
    const first = t.rowAt(0);
    try expect(first != 0);
    try o.click(&s, t.widgetAt(first, 2).?);
    try expect(o.list.items[first].is_paid);
    try expectEqual(first, t.current.?);
}

test "a picture that moves" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const p: *flitz.Picture = try .create(&window.group, .init(10, 10, 60, 40));
    const w = &p.widget;
    w.setCallback(countCall, null);
    const Do = struct {
        /// As when the time is over.
        fn tick(picture: *flitz.Picture) !void {
            picture.widget.removeTimeout();
            _ = picture.widget.handle(.timeout);
            try app.check();
        }
        fn index(picture: *flitz.Picture) usize {
            return picture.moving.content.moving.frames.index;
        }
    };
    try expectEqual(flitz.Widget.Size{ .w = 0, .h = 0 }, try w.measure());
    try p.setBytes(@embedFile("testdata/moving.gif"));
    try expectEqual(flitz.Widget.Size{ .w = 24, .h = 16 }, try w.measure());
    try expect(!p.is_waiting);
    calls = 0;
    try window.show();
    try app.check();
    // In the middle, in its own size.
    const row = window.surface.width;
    try expectEqual(0xdc1e1e, window.surface.pixels[22 * row + 28] & 0xffffff);
    try expectEqual(window.surface.pixels[21 * row + 28], window.surface.pixels[22 * row + 27]);
    try expect(p.is_waiting);
    // By itself, after about 50 ms.
    const start = app.now();
    while (Do.index(p) == 0) try app.wait(null);
    try expect(40 * std.time.ns_per_ms < app.now() - start);
    try expectEqual(1, Do.index(p));
    // Drawing it again does not make it wait longer.
    const due = p.moving.due.?;
    w.redraw();
    try app.check();
    if (Do.index(p) == 1 and p.is_waiting) try expectEqual(due, p.moving.due.?);

    // Nothing happens while it is hidden, or if it is outside of what is seen.
    try app.check();
    w.hide();
    try Do.tick(p);
    try expect(!p.is_waiting);
    const hidden_at = Do.index(p);
    w.show();
    try app.check();
    try expect(p.is_waiting and Do.index(p) == hidden_at);
    w.resize(.init(10, 500, 60, 40));
    w.redraw();
    try app.check();
    try Do.tick(p);
    try expect(!p.is_waiting);
    w.resize(.init(10, 10, 60, 40));
    w.redraw();
    try app.check();
    try expect(p.is_waiting);

    // It stays while it is paused, but can go by hand.
    p.pause();
    try app.check();
    const paused_at = Do.index(p);
    try Do.tick(p);
    try expect(Do.index(p) == paused_at and !p.is_waiting);
    try expect(try p.step());
    try app.check();
    try expect(Do.index(p) == paused_at + 1 and !p.is_waiting);
    try p.restart();
    try p.play();
    try app.check();
    // Three times, as the file says. The last frame stays.
    for (0..2) |_| {
        for (0..6) |i| {
            try expectEqual(i, Do.index(p));
            try Do.tick(p);
        }
    }
    for (0..6) |_| try Do.tick(p);
    try expectEqual(1, calls);
    try expect(p.moving.isAtEnd() and Do.index(p) == 5 and !p.is_waiting);
    w.redraw();
    try app.check();
    try expect(!p.is_waiting);
    // Again from the start.
    try p.play();
    try app.check();
    try expect(Do.index(p) == 0 and p.is_waiting);
    p.moving.repeats = .{ .times = 0 };
    for (0..6) |_| try Do.tick(p);
    try expect(p.moving.isAtEnd() and calls == 2);
    p.moving.repeats = .forever;
    try p.play();
    try app.check();
    for (0..6) |_| try Do.tick(p);
    try expect(!p.moving.isAtEnd() and p.is_waiting);

    // What is behind it is seen where a frame leaves it free, and no old frame.
    const moved = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(moved);
    window.widget().redraw();
    try app.check();
    try testing.expectEqualSlices(u32, moved, window.surface.pixels);

    // A bad file changes nothing. One with a single frame does not move, and other files work, too.
    try testing.expectError(error.UnknownFormat, p.setBytes("nothing"));
    try testing.expectError(error.InvalidGif, p.setBytes("GIF89a"));
    try expectEqual(24, p.image().?.width);
    for ([_][]const u8{ @embedFile("testdata/plain.gif"), @embedFile("testdata/plain.png") }) |bytes| {
        try p.setBytes(bytes);
        try app.check();
        try expect(p.moving.content == .still and !p.is_waiting);
        try expect(!try p.step());
    }
    try p.setBytes(@embedFile("testdata/moving.gif"));
    try app.check();
    p.clear();
    try app.check();
    try expect(p.image() == null and !p.is_waiting);
    // It may be destroyed while it waits.
    try p.setBytes(@embedFile("testdata/moving.gif"));
    try app.check();
    try expect(p.is_waiting);
    w.destroy();
    try app.check();
}

test "pictures that move in a page and in a preview" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "moving.gif", .data = @embedFile("testdata/moving.gif") });
    try tmp.dir.writeFile(io, .{ .sub_path = "plain.png", .data = @embedFile("testdata/plain.png") });
    // The last one is far below.
    try tmp.dir.writeFile(io, .{
        .sub_path = "page.html",
        .data = "<body bgcolor=#ffeecc>Some text <img src=moving.gif> and <i>jfjf</i> <img src=plain.png><br>jgjg <img src=moving.gif> more<br>" ++
            "x<br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><br><img src=moving.gif>",
    });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    const page = try std.fs.path.join(testing.allocator, &.{ root, "page.html" });
    defer testing.allocator.free(page);
    try v.load(page);
    try app.check();
    try expectEqual(4, v.pictures.len);
    const Do = struct {
        fn index(view: *flitz.HelpView, i: usize) usize {
            return view.pictures[i].moving.content.moving.frames.index;
        }
        /// As when the time is over for these.
        fn tick(view: *flitz.HelpView, which: []const usize) !void {
            const now = app.now();
            for (view.pictures) |*p| if (p.moving.due) |*due| {
                due.* = now + std.time.ns_per_s;
            };
            for (which) |i| view.pictures[i].moving.due = now;
            _ = view.group.widget.handle(.timeout);
            try app.check();
        }
    };
    try expect(v.pictures[0].place != null and v.pictures[2].place != null and v.pictures[3].place == null);
    try expect(v.pictures[1].moving.content == .still);
    // By themselves.
    while (Do.index(v, 0) == 0) try app.wait(null);
    // Each has its own time.
    try v.pictures[0].moving.restart();
    try v.pictures[2].moving.restart();
    v.group.widget.redraw();
    try app.check();
    try Do.tick(v, &.{0});
    try expect(Do.index(v, 0) == 1 and Do.index(v, 2) == 0);
    for (0..4) |i| {
        try Do.tick(v, if (i % 2 == 0) &.{ 0, 2 } else &.{2});
        // Drawing only these looks like drawing all.
        const alone = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(alone);
        window.widget().redraw();
        try app.check();
        try testing.expectEqualSlices(u32, alone, window.surface.pixels);
    }
    try expect(Do.index(v, 0) == 3 and Do.index(v, 2) == 4);
    // The one that cannot be seen waits until then, and then the others do.
    try expect(Do.index(v, 3) == 0 and v.pictures[3].moving.due == null);
    try press(&s, window, .end, "");
    try app.check();
    try expect(v.pictures[3].moving.due != null and v.pictures[0].place == null);
    try Do.tick(v, &.{ 0, 3 });
    try expect(Do.index(v, 0) == 3 and Do.index(v, 3) == 1);
    // Another page forgets about it.
    try v.setText("text");
    try app.check();
    try expectEqual(0, v.pictures.len);
    _ = v.group.widget.handle(.timeout);

    const p: *flitz.FilePreview = try .create(&window.group, .init(0, 0, 150, 150));
    const picture = try std.fs.path.join(testing.allocator, &.{ root, "moving.gif" });
    defer testing.allocator.free(picture);
    try p.setFile(picture);
    try app.check();
    try expect(p.is_waiting);
    while (p.picture.content.moving.frames.index == 0) try app.wait(null);
    try p.setFile(page);
    try expect(!p.is_waiting and p.picture.image() == null);
    try app.check();
    try p.setFile(picture);
    try app.check();
    p.widget.destroy();
    try app.check();
}

/// Rows with a field whose size the program knows.
const Notes = struct {
    stamp: *flitz.Widget,
    heights: [40]i32,

    fn from(context: *anyopaque) *Notes {
        return @ptrCast(@alignCast(context));
    }
    fn children(context: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) from(context).heights.len else null;
    }
    fn get(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).stamp;
    }
    fn create(_: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Input.create(g, .{}, "")).widget;
    }
    fn fill(_: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        var buffer: [10]u8 = undefined;
        const text = std.fmt.bufPrint(&buffer, "{d}", .{path[0]}) catch unreachable;
        const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        if (!std.mem.eql(u8, text, input.text())) try input.setText(text);
    }
    fn height(context: *anyopaque, path: []const u32) i32 {
        return from(context).heights[path[0]];
    }
};

test "rows of a browser with widgets of different heights" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var notes: Notes = .{ .stamp = &stamp.widget, .heights = undefined };
    var sum: i32 = 0;
    for (&notes.heights, 0..) |*h, i| {
        // The third one is hidden.
        h.* = if (i == 2) 0 else 20 + 10 * @as(i32, @intCast(i % 4));
        sum += h.*;
    }
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    b.source = .{ .context = &notes, .flat = true, .vtable = &.{
        .children = Notes.children,
        .item = Notes.get,
        .widgets = &.{ .create = Notes.create, .fill = Notes.fill, .height = Notes.height },
    } };
    // This is for rows without widgets.
    b.row_height = 16;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(sum, b.extent.h);
    const Check = struct {
        fn places(browser: *flitz.Browser, model: *const Notes) !void {
            var seen: usize = 0;
            for (browser.items.children.items) |w| {
                if (!w.visible() or w.rect.bottom() <= 0) continue;
                const row = browser.find(w).?.path()[0];
                var y: i32 = browser.area.view.y - browser.area.y;
                for (model.heights[0..row]) |h| y += h;
                try expectEqual(y, w.rect.y);
                try expectEqual(model.heights[row], w.rect.h);
                seen += 1;
            }
            try expect(4 <= seen);
        }
    };
    try Check.places(b, &notes);
    try single(&s, window, 50, b.area.view.y + 25, .{});
    try expectEqual(1, b.current.?.path()[0]);
    // Over the hidden one.
    try press(&s, window, .down, "");
    try expectEqual(3, b.current.?.path()[0]);
    try wheel(&s, window, 50, 50, 7);
    try app.check();
    try Check.places(b, &notes);
    // A field that has the focus uses these keys itself.
    app.setFocus(&b.group.widget);
    try press(&s, window, .end, "");
    try app.check();
    try expectEqual(39, b.current.?.path()[0]);
    try expectEqual(sum - b.area.view.h, b.area.y);
    try Check.places(b, &notes);
    // One becomes higher.
    app.setFocus(&b.group.widget);
    try press(&s, window, .home, "");
    notes.heights[0] = 77;
    b.rowsChanged();
    try app.check();
    try expectEqual(sum + 57, b.extent.h);
    try Check.places(b, &notes);
}

/// Fields with as many lines as the number of their row says.
const Lines = struct {
    lines: [60]u16,
    /// Of the table.
    count: usize = 60,
    stamp: *flitz.Widget = undefined,
    is_open: bool = true,
    filled: usize = 0,
    others_filled: usize = 0,

    fn from(context: *anyopaque) *Lines {
        return @ptrCast(@alignCast(context));
    }
    fn start() Lines {
        var l: Lines = .{ .lines = undefined };
        for (&l.lines, 0..) |*n, i| n.* = @intCast(1 + i % 5);
        return l;
    }
    fn heightOf(l: *const Lines, row: usize, least: i32) !i32 {
        const window: *flitz.Window = try .create(10, 10, "");
        defer window.destroy();
        const i: *flitz.Input = try .create(&window.group, .{}, "");
        i.rows = l.lines[row];
        return @max(least, (try i.widget.measure()).h);
    }
    fn fillInput(l: *Lines, row: usize, w: *flitz.Widget) void {
        l.filled += 1;
        const i: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        i.rows = l.lines[row];
    }

    // In a browser there is a row 0 with rows 0 to 9 in it, and then the others.
    fn index(path: []const u32) usize {
        return if (path.len == 2) path[1] else 9 + path[0];
    }
    fn children(_: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) 51 else if (path.len == 1 and path[0] == 0) 10 else null;
    }
    fn item(context: *anyopaque, path: []const u32) error{OutOfMemory}!*flitz.Widget {
        const l = from(context);
        l.stamp.flags.state = path.len == 1 and path[0] == 0 and l.is_open;
        return l.stamp;
    }
    fn flagsChanged(context: *anyopaque, path: []const u32, w: *flitz.Widget) void {
        if (path.len == 1 and path[0] == 0) from(context).is_open = w.flags.state;
    }
    fn has(_: *anyopaque, path: []const u32) bool {
        return path.len == 2 or path[0] != 0;
    }
    fn create(_: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Input.create(g, .{}, "")).widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        // The same one is used for all rows, and this may do that, too.
        _ = try item(context, &.{5});
        from(context).fillInput(index(path), w);
    }

    fn rows(context: *anyopaque) usize {
        return from(context).count;
    }
    fn cell(context: *anyopaque, row: usize, _: usize) error{OutOfMemory}!flitz.Table.Cell {
        return .{ .text = if (from(context).lines[row] == 1) "a" else "b" };
    }
    fn hasCell(context: *anyopaque, row: usize, column: usize) bool {
        return column != 2 or from(context).lines[row] == 2;
    }
    fn createCell(_: *anyopaque, g: *flitz.Group, _: usize) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Input.create(g, .{}, "")).widget;
    }
    fn fillCell(context: *anyopaque, row: usize, column: usize, w: *flitz.Widget) error{OutOfMemory}!void {
        const l = from(context);
        if (column == 1) return l.fillInput(row, w);
        l.others_filled += 1;
        const i: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        i.rows = 3;
    }
};

fn rowWidget(b: *flitz.Browser, path: []const u32) ?*flitz.Widget {
    for (b.items.children.items) |w| if (w.visible()) if (b.find(w)) |m| if (std.mem.eql(u32, m.path(), path)) return w;
    return null;
}

fn setRows(w: *flitz.Widget, n: u16) void {
    const i: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
    i.rows = n;
    w.relayout();
}

test "rows of a browser that are as high as their widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var l: Lines = .start();
    l.stamp = &stamp.widget;
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    b.source = .{ .context = &l, .vtable = &.{
        .children = Lines.children,
        .item = Lines.item,
        .flagsChanged = Lines.flagsChanged,
        .widgets = &.{ .create = Lines.create, .fill = Lines.fill, .has = Lines.has, .measures_each = true },
    } };
    b.row_height = 30;
    try window.show();
    try app.check();
    var sum: i32 = 30;
    for (0..60) |i| sum += try l.heightOf(i, 30);
    try expectEqual(sum, b.extent.h);
    // One for each row, and those in sight for a second time at most.
    try expect(60 <= l.filled and l.filled < 75);
    try expect(b.pool.items.len < 10);
    var seen: usize = 0;
    var y = b.area.view.y + 30;
    for (0..10) |i| {
        const h = try l.heightOf(i, 30);
        const p = rowWidget(b, &.{ 0, @intCast(i) }) orelse break;
        try expectEqual(y, p.rect.y);
        try expectEqual(h, p.rect.h);
        y += h;
        seen += 1;
    }
    try expect(3 <= seen);

    // Scrolling fills only what comes into sight.
    l.filled = 0;
    try wheel(&s, window, 50, 50, 3);
    try app.check();
    try expect(l.filled < 10);
    try expectEqual(sum, b.extent.h);
    try wheel(&s, window, 50, 50, -50);
    try app.check();

    // A widget changes while it is there.
    const before = try l.heightOf(1, 30);
    setRows(rowWidget(b, &.{ 0, 1 }).?, 9);
    l.filled = 0;
    try app.check();
    l.lines[1] = 9;
    sum += try l.heightOf(1, 30) - before;
    try expectEqual(sum, b.extent.h);
    try expectEqual(try l.heightOf(1, 30), rowWidget(b, &.{ 0, 1 }).?.rect.h);
    try expect(l.filled < 10);

    // It goes on to other rows, and comes back as the source says.
    setRows(rowWidget(b, &.{ 0, 1 }).?, 4);
    try app.check();
    try expectEqual(sum - try l.heightOf(1, 30) + try l.heightOf(3, 30), b.extent.h);
    b.area.scrollTo(0, 900);
    b.group.widget.relayout();
    try app.check();
    try expectEqual(null, rowWidget(b, &.{ 0, 1 }));
    b.area.scrollTo(0, 0);
    b.group.widget.relayout();
    try app.check();
    try expectEqual(sum, b.extent.h);
    try expectEqual(try l.heightOf(1, 30), rowWidget(b, &.{ 0, 1 }).?.rect.h);

    // Closing asks nothing again, and opening does not either.
    var inside: i32 = 0;
    for (0..10) |i| inside += try l.heightOf(i, 30);
    l.filled = 0;
    try expect(try b.setOpen(.init(&.{0}), false));
    try app.check();
    try expectEqual(sum - inside, b.extent.h);
    try expect(try b.setOpen(.init(&.{0}), true));
    try app.check();
    try expectEqual(sum, b.extent.h);
    try expect(l.filled < 25);

    // Another number of lines, and another size of the letters.
    l.lines[50] = 7;
    b.rowsChanged();
    try app.check();
    sum = 30;
    for (0..60) |i| sum += try l.heightOf(i, 30);
    try expectEqual(sum, b.extent.h);
    const old = flitz.Input.default_style;
    defer flitz.Input.default_style = old;
    flitz.Input.default_style.text_size = 24;
    app.restyle();
    try app.check();
    var larger: i32 = 30;
    for (0..60) |i| larger += try l.heightOf(i, 30);
    try expect(sum < larger);
    try expectEqual(larger, b.extent.h);
}

test "rows of a table that are as high as their widgets" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    var l: Lines = .start();
    const t: *flitz.Table = try .create(&window.group, .init(0, 0, 300, 200), "");
    try t.setColumns(&.{ .{ .label = "Name", .width = 60, .sort = .text }, .{ .label = "Lines", .width = 100, .widgets = true }, .{ .label = "Some", .width = 100, .widgets = true } });
    try t.setSource(.{ .context = &l, .vtable = &.{
        .rows = Lines.rows,
        .cell = Lines.cell,
        .widgets = &.{ .create = Lines.createCell, .fill = Lines.fillCell, .has = Lines.hasCell, .measures_each = true },
    } });
    try window.show();
    try app.check();
    const Check = struct {
        fn all(table: *flitz.Table, lines: *Lines) !void {
            var three: Lines = .start();
            three.lines[0] = 3;
            const any = table.row_height orelse 0;
            const least = try three.heightOf(0, any);
            var y: i32 = 0;
            var seen: usize = 0;
            for (0..lines.count) |place| {
                const row = table.rowAt(place);
                const h = try lines.heightOf(row, if (lines.lines[row] == 2) least else any);
                if (table.widgetAt(row, 1)) |w| if (w.visible() and 0 < w.rect.bottom()) {
                    try expectEqual(table.area.view.y + y - table.area.y, w.rect.y);
                    try expectEqual(h, w.rect.h);
                    seen += 1;
                };
                y += h;
            }
            try expectEqual(y, table.full_height);
            try expect(3 <= seen);
        }
    };
    try Check.all(t, &l);
    try expect(60 <= l.filled and l.filled < 75);
    l.filled = 0;
    try wheel(&s, window, 50, 100, 4);
    try app.check();
    try Check.all(t, &l);
    try expect(l.filled < 10);
    // Sorting asks nothing again but what comes into sight.
    l.filled = 0;
    t.setSorted(.{ .column = 0, .descending = true });
    try app.check();
    try Check.all(t, &l);
    // A widget changes while it is there.
    const row = t.rowAt(t.first_visible.?.indexes[0]);
    setRows(t.widgetAt(row, 1).?, 8);
    try app.check();
    l.lines[row] = 8;
    try Check.all(t, &l);
    // The rows after the one that is gone keep theirs.
    t.setSorted(null);
    std.mem.copyForwards(u16, l.lines[4..59], l.lines[5..60]);
    // Only what is in sight and what is new gets filled.
    t.area.scrollTo(0, 0);
    try app.check();
    l.filled = 0;
    l.count = 59;
    try t.rowsRemoved(4, 1);
    try app.check();
    try Check.all(t, &l);
    try expect(l.filled < 20);
    std.mem.copyBackwards(u16, l.lines[31..60], l.lines[30..59]);
    l.lines[30] = 6;
    l.count = 60;
    l.filled = 0;
    try t.rowsInserted(30, 1);
    try app.check();
    try Check.all(t, &l);
    try expect(l.filled < 20);
    // Out of sight.
    std.mem.copyForwards(u16, l.lines[41..59], l.lines[42..60]);
    l.count = 59;
    try t.rowsRemoved(41, 1);
    try app.check();
    try Check.all(t, &l);
    // This is the least that a row has.
    t.row_height = 40;
    try t.rowsChanged();
    try app.check();
    try Check.all(t, &l);
    t.row_height = null;
    try t.rowsChanged();
    try app.check();
    // It goes on to other rows, and comes back as the source says.
    setRows(t.widgetAt(1, 1).?, 12);
    try app.check();
    t.area.scrollTo(0, 900);
    t.group.widget.relayout();
    try app.check();
    try expectEqual(null, t.widgetAt(1, 1));
    t.area.scrollTo(0, 0);
    t.group.widget.relayout();
    try app.check();
    try Check.all(t, &l);
    // One with the focus is kept when it is out of sight, but the rest of its row is not filled each time.
    try expectEqual(2, l.lines[1]);
    try expect(t.widgetAt(1, 1).?.takeFocus());
    t.area.scrollTo(0, 900);
    t.group.widget.relayout();
    try app.check();
    try expect(t.widgetAt(1, 1) != null);
    try expectEqual(null, t.widgetAt(1, 2));
    l.others_filled = 0;
    for (0..5) |_| {
        t.group.widget.relayout();
        try app.check();
    }
    try expectEqual(0, l.others_filled);
    const old = flitz.Input.default_style;
    defer flitz.Input.default_style = old;
    flitz.Input.default_style.text_size = 24;
    app.restyle();
    try app.check();
    try Check.all(t, &l);
}

/// Rows with a button that shows and hides a text below it.
const Folds = struct {
    browser: *flitz.Browser = undefined,
    stamp: *flitz.Widget = undefined,
    is_open: [30]bool = @splat(false),

    fn from(context: ?*anyopaque) *Folds {
        return @ptrCast(@alignCast(context.?));
    }
    fn children(context: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) from(context).is_open.len else null;
    }
    fn item(context: *anyopaque, _: []const u32) error{OutOfMemory}!*flitz.Widget {
        return from(context).stamp;
    }
    fn create(context: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        const card: *flitz.Group = try .create(g, .{}, "");
        const fold: *flitz.Button = try .createCheck(card, .{}, "More");
        fold.widget.setCallback(turned, context);
        const text: *flitz.Input = try .create(card, .{}, "");
        text.rows = 4;
        try card.setLayout(layout.column(&.{ layout.fixed(fold), layout.fixed(text) }), .{});
        return &card.widget;
    }
    fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        const parts = w.asGroup().?.children.items;
        const on = from(context).is_open[path[0]];
        _ = parts[0].setState(on);
        if (on) parts[1].show() else parts[1].hide();
    }
    fn turned(w: *flitz.Widget, data: ?*anyopaque) void {
        const f = from(data);
        f.is_open[f.browser.find(w).?.path()[0]] = w.flags.state;
        const text = w.parent.?.children.items[1];
        // Nothing else is needed for the row to become higher.
        if (w.flags.state) text.show() else text.hide();
    }
};

test "a row becomes higher when a part of it is shown" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const stamp: *flitz.Item = try .create(&window.group, "row", null);
    defer stamp.widget.destroy();
    window.group.remove(&stamp.widget);
    var f: Folds = .{ .stamp = &stamp.widget };
    f.is_open[20] = true;
    f.browser = try .create(&window.group, .init(0, 0, 200, 200), "");
    const b = f.browser;
    b.source = .{ .context = &f, .flat = true, .vtable = &.{
        .children = Folds.children,
        .item = Folds.item,
        .widgets = &.{ .create = Folds.create, .fill = Folds.fill, .measures_each = true },
    } };
    try window.show();
    try app.check();
    const low = rowWidget(b, &.{0}).?.rect.h;
    const high = b.extent.h - 29 * low;
    try expect(low + 30 < high);
    const fold = rowWidget(b, &.{1}).?.asGroup().?.children.items[0];
    try single(&s, window, 12, low + 10, .{});
    try app.check();
    try expect(f.is_open[1]);
    try expect(fold.flags.state);
    try expectEqual(28 * low + 2 * high, b.extent.h);
    try expectEqual(high, rowWidget(b, &.{1}).?.rect.h);
    const third = rowWidget(b, &.{2}).?;
    try expectEqual(b.area.view.y + low + high, third.rect.y);
    try expectEqual(low, third.rect.h);
    try single(&s, window, 12, low + 10, .{});
    try app.check();
    try expectEqual(29 * low + high, b.extent.h);
    // The one far down is found where it is, and is as high as its widget.
    try b.reveal(.init(&.{20}));
    try app.check();
    const far = rowWidget(b, &.{20}).?;
    try expectEqual(high, far.rect.h);
    try expect(far.rect.bottom() <= b.area.view.bottom());
}

const moving_gif = @embedFile("testdata/moving.gif");

/// Those in which something will be drawn again by itself.
fn windowsWaiting() usize {
    var n: usize = 0;
    for (app.windows.items) |w| n += @intFromBool(w.wakes_at != null);
    return n;
}

test "a symbol that moves, wherever it is shown" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var symbol: flitz.ImageSymbol = try .initMoving(moving_gif);
    defer symbol.deinit(testing.allocator);
    const m = symbol.moving.?;
    m.repeats = .forever;
    const other: *flitz.Window = try .create(60, 40, "other");
    defer other.destroy();
    const far: *flitz.Button = try .create(&other.group, .init(4, 4, 40, 30), "");
    far.widget.image = &symbol.symbol;
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(0, 0, 40, 30), "");
    button.widget.image = &symbol.symbol;
    const tiled: flitz.TiledImage = .init(&symbol.symbol);
    const box: *flitz.Widget = try .create(&window.group, .init(50, 50, 72, 48), "");
    try box.setStyle(.box, &tiled.symbol);
    const states: flitz.StateImage = .init(&symbol.symbol, &.{});
    const browser: *flitz.Browser = try .create(&window.group, .init(0, 110, 200, 80), "");
    (try browser.add("row")).image = &states.symbol;
    try expectEqual(0, windowsWaiting());
    try window.show();
    try other.show();
    try app.check();
    const Do = struct {
        fn next(moving: *flitz.MovingImage) !void {
            const old = moving.content.moving.frames.index;
            while (moving.content.moving.frames.index == old) try app.wait(null);
            // The other window may be drawn a moment later.
            try app.check();
        }
        /// Everything looks as if it was all drawn just now.
        fn compare(w: *flitz.Window, picture: *flitz.MovingImage) !void {
            const at = picture.content.moving.frames.index;
            const pixels = try testing.allocator.dupe(u32, w.surface.pixels);
            defer testing.allocator.free(pixels);
            w.widget().redraw();
            try w.flush();
            // Or else it was too slow for this.
            if (picture.content.moving.frames.index != at) return;
            try testing.expectEqualSlices(u32, pixels, w.surface.pixels);
        }
    };
    const start = app.now();
    try Do.next(m);
    try expect(40 * std.time.ns_per_ms < app.now() - start);
    for (0..7) |_| {
        try Do.next(m);
        try Do.compare(window, m);
        try Do.compare(other, m);
    }
    // One timeout for each window, though there are several places.
    try app.check();
    try expectEqual(2, windowsWaiting());
    // If one is drawn for another reason just when the time is over, all others still follow.
    while (!m.isDue()) {}
    const due_at = m.content.moving.frames.index;
    button.widget.redraw();
    try window.flush();
    try expect(m.content.moving.frames.index != due_at);
    try app.check();
    try Do.compare(window, m);
    try Do.compare(other, m);
    // Only what moves is drawn again.
    window.surface.pixels[199 * window.surface.width + 45] = 0x123456;
    try Do.next(m);
    try expectEqual(0x123456, window.surface.pixels[199 * window.surface.width + 45]);

    // Nothing happens where it cannot be seen.
    other.hide();
    box.hide();
    browser.group.widget.hide();
    button.widget.resize(.init(0, 500, 40, 30));
    try app.check();
    while (0 < windowsWaiting()) try app.wait(null);
    const stays = m.content.moving.frames.index;
    window.widget().redraw();
    try app.check();
    try expectEqual(0, windowsWaiting());
    try expectEqual(stays, m.content.moving.frames.index);
    button.widget.resize(.init(0, 0, 40, 30));
    window.widget().redraw();
    try app.check();
    try expectEqual(1, windowsWaiting());
    try Do.next(m);

    // One that is destroyed while it waits.
    const short: *flitz.Window = try .create(60, 40, "short");
    const third = flitz.Button.create(&short.group, .init(4, 4, 40, 30), "") catch |err| {
        short.destroy();
        return err;
    };
    third.widget.image = &symbol.symbol;
    short.show() catch |err| {
        short.destroy();
        return err;
    };
    try app.check();
    try expectEqual(2, windowsWaiting());
    short.destroy();
    for (0..3) |_| try Do.next(m);

    // At the end it stays there.
    m.repeats = .{ .times = 0 };
    try m.restart();
    while (!m.isAtEnd()) try app.wait(null);
    try app.check();
    while (0 < windowsWaiting()) try app.wait(null);
    try expectEqual(5, m.content.moving.frames.index);

    // On something that is no window it only shows the frame.
    m.repeats = .forever;
    try m.restart();
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 30, 30);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    try symbol.symbol.draw(&c, .init(0, 0, 30, 30));
    try expect(m.due == null);
    // The windows may be destroyed while they wait.
    window.widget().redraw();
    try app.check();
    try expectEqual(1, windowsWaiting());
}

test "a part of a window is drawn again later" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for ([_]f32{ 1, 1.5, 2 }) |scale| {
        var surface: flitz.Surface = .{ .scale = scale };
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, flitz.Surface.count(100, scale), flitz.Surface.count(100, scale));
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        var later: std.ArrayList(flitz.Canvas.Later) = .empty;
        defer later.deinit(testing.allocator);
        try c.drawAgain(.init(0, 0, 9, 9), 5);
        c.later = &later;
        try c.pushClip(.init(0, 0, 50, 50));
        c.translate(10, 20);
        try c.drawAgain(.init(2, 4, 100, 6), 5);
        try expectEqual(1, later.items.len);
        try expectEqual(flitz.Rectangle.init(12, 24, 38, 6), later.items[0].area);
        try c.drawAgain(.init(60, 0, 9, 9), 5);
        try c.drawAgain(.init(1, 10, 2, 2), 5);
        try c.drawAgain(.init(1, 10, 2, 2), 6);
        try expectEqual(2, later.items.len);
        try expectEqual(flitz.Rectangle.init(11, 24, 39, 8), later.items[0].area);
        try expectEqual(6, later.items[1].at);
    }
}

test "pictures by name" {
    const Shared = flitz.SharedImage;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const io = testing.io;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const plain = @embedFile("testdata/plain.png");
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = plain });
    try tmp.dir.writeFile(io, .{ .sub_path = "bad.png", .data = "nothing" });
    const root = try std.fs.path.join(testing.allocator, &.{ ".zig-cache", "tmp", &tmp.sub_path });
    defer testing.allocator.free(root);
    Shared.directory = root;

    const a: *Shared = try .get("a.png");
    const width = a.symbol.image.width;
    // The same file, also with another name for it and after it is gone.
    try tmp.dir.deleteFile(io, "a.png");
    try expectEqual(a, try Shared.get("./a.png"));
    try expectEqual(2, a.users);
    try testing.expectError(error.FileNotFound, a.reload());
    try expectEqual(width, a.symbol.image.width);
    try testing.expectError(error.FileNotFound, Shared.get("none.png"));
    // Is tried again.
    try testing.expectError(error.UnknownFormat, Shared.get("bad.png"));
    try tmp.dir.writeFile(io, .{ .sub_path = "bad.png", .data = plain });
    (try Shared.get("bad.png")).release();

    // From the program. The bytes only matter the first time.
    const b: *Shared = try .getBytes("b", plain);
    try expectEqual(b, try Shared.getBytes("b", "nothing"));
    try expectEqual(b, try Shared.get("b"));
    try testing.expectError(error.UnknownFormat, Shared.getBytes("c", "nothing"));
    try b.reload();
    b.release();
    b.release();
    b.release();
    var buffer: [10]u8 = undefined;
    for (0..100) |i| _ = try Shared.getBytes(try std.fmt.bufPrint(&buffer, "n{d}", .{i}), plain);
    try expectEqual(a, try Shared.get("a.png"));

    // All who show it see another content.
    const window: *flitz.Window = try .create(100, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .{}, "");
    button.widget.image = &a.symbol.symbol;
    try window.group.setLayout(layout.column(&.{layout.fixed(button)}), .{ .border = 0 });
    try window.show();
    try app.check();
    const before = button.widget.rect.h;
    a.symbol.moving.?.repeats = .forever;
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = moving_gif });
    try a.reload();
    try app.check();
    try expectEqual(24, a.symbol.image.width);
    try expect(a.symbol.moving.?.repeats == .forever);
    try expect(button.widget.rect.h != before);
    try expectEqual(1, windowsWaiting());

    // With the same size only the picture is another one.
    const measured = app.restyled;
    try a.reload();
    try expectEqual(measured, app.restyled);
    try app.check();
    try tmp.dir.writeFile(io, .{ .sub_path = "a.png", .data = plain });
    try a.reload();
    try expect(measured != app.restyled);
    try app.check();
    try expectEqual(before, button.widget.rect.h);

    // Unused ones stay while there is room, and the one that was used last the longest.
    for ([_][]const u8{ "n0", "n1", "n2" }) |name| {
        const n: *Shared = try .getBytes(name, "nothing");
        n.release();
        n.release();
    }
    (try Shared.getBytes("n0", "nothing")).release();
    const n0: *Shared = try .getBytes("n0", "nothing");
    n0.release();
    Shared.freeUnused(n0.symbol.image.rgba.len + 200);
    try expectEqual(n0, try Shared.getBytes("n0", "nothing"));
    n0.release();
    try testing.expectError(error.UnknownFormat, Shared.getBytes("n1", "nothing"));
    try testing.expectError(error.UnknownFormat, Shared.getBytes("n2", "nothing"));
    try testing.expectError(error.UnknownFormat, Shared.getBytes("b", "nothing"));
    // Those in use stay in any case.
    Shared.freeUnused(0);
    try testing.expectError(error.UnknownFormat, Shared.getBytes("n0", "nothing"));
    try expectEqual(width, a.symbol.image.width);
    _ = try Shared.getBytes("n3", "nothing");
    // With no room at all they are gone at once.
    Shared.most_unused = 0;
    (try Shared.getBytes("last", plain)).release();
    try testing.expectError(error.UnknownFormat, Shared.getBytes("last", "nothing"));
}

// From right to left

const Seen = struct { widget: *flitz.Widget, rect: flitz.Rectangle };

/// All that can be seen in it, except where the children stay on their places.
fn seeAll(list: *std.ArrayList(Seen), g: *flitz.Group) !void {
    for (g.children.items) |w| {
        if (!w.visible()) continue;
        try list.append(testing.allocator, .{ .widget = w, .rect = w.rect });
        if (w.asGroup()) |inside| try seeAll(list, inside);
    }
}

/// The last column with something dark, as firstInk() finds the first one.
fn lastInk(window: *flitz.Window, from: u32, to: u32, top: u32, bottom: u32) ?u32 {
    var x = to;
    while (from < x) {
        x -= 1;
        if (firstInk(window, x, x + 1, top, bottom) != null) return x;
    }
    return null;
}

fn expectNear(wanted: i32, found: i32, reach: i32) !void {
    if (@abs(wanted - found) <= reach) return;
    std.debug.print("{d} is not near {d}\n", .{ found, wanted });
    return error.TestUnexpectedResult;
}

test "from right to left every widget fits, and is the mirror of what it was" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    try helpers.checkMirrored(checkEveryWidget);

    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const button: *flitz.Button = try .create(g, .{}, "One");
    const check: *flitz.Button = try .createCheck(g, .{}, "Two");
    const name: *flitz.Input = try .create(g, .{}, "A name:");
    const number: *flitz.ValueInput = try .create(g, .{}, "No:");
    const combo: *flitz.ComboBox = try .create(g, .{}, "");
    const both: *flitz.ValueSlider = try .create(.horizontal, g, .{}, "Both:");
    const packed_group: *flitz.PackedGroup = try .create(g, .{});
    try packed_group.pack(.left, try flitz.Button.create(&packed_group.group, .{}, "Left"));
    try packed_group.pack(.right, try flitz.Button.create(&packed_group.group, .{}, "To the right"));
    try packed_group.fill(try flitz.Button.create(&packed_group.group, .{}, ""));
    const tabs: *flitz.TabGroup = try .create(g, .{});
    const card: *flitz.Group = try .create(&tabs.group, .{}, "Card");
    try card.setLayout(flitz.layout.row(&.{ fixed(try flitz.Button.create(card, .{}, "In")), grow(flitz.layout.space), fixed(try flitz.Button.create(card, .{}, "it")) }), .{});
    const bar: *flitz.BarGroup = try .create(g, .{}, "Bar");
    try bar.group.setLayout(flitz.layout.row(&.{ fixed(try flitz.Button.create(&bar.group, .{}, "Here")), grow(flitz.layout.space) }), .{});
    try g.setLayout(flitz.layout.column(&.{
        fixed(flitz.layout.row(&.{ fixed(button), grow(check), fixed(flitz.layout.gap(30, 0)) })),
        fixed(name),
        fixed(number),
        fixed(combo),
        fixed(both),
        fixed(packed_group),
        fixed(tabs),
        fixed(bar),
    }), .{});
    try window.show();
    try app.check();
    var seen: std.ArrayList(Seen) = .empty;
    defer seen.deinit(gpa);
    try seeAll(&seen, g);
    try expect(15 < seen.items.len);
    const size = window.widget().rect;
    app.setRightToLeft(true);
    try app.check();
    try expect(size.eql(window.widget().rect));
    var moved: usize = 0;
    for (seen.items) |v| {
        const inside: flitz.Rectangle = .sized(v.widget.parent.?.widget.rect.w, 0);
        try expect(v.rect.mirroredIn(inside).eql(v.widget.rect));
        moved += @intFromBool(!v.rect.eql(v.widget.rect));
    }
    try expect(10 < moved);
    // The label is in front of the field, and both labels end at the same place.
    const at = name.widget.rect;
    const label = firstInk(window, @intCast(at.right() + 1), @intCast(size.w), @intCast(at.y), @intCast(at.bottom())).?;
    try expectNear(at.right() + 4, @intCast(label), 3);
    try expectEqual(at.right(), number.group.widget.rect.right());
    // The box of a check button, too.
    const c = check.widget.rect;
    const lit = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(lit);
    _ = check.widget.setState(true);
    try app.check();
    var first: ?i32 = null;
    for (lit, window.surface.pixels, 0..) |a, b, i| if (a != b) {
        const x: i32 = @intCast(i % @as(usize, @intCast(window.surface.width)));
        first = @min(first orelse x, x);
    };
    try expect(c.right() - 25 < first.? and first.? < c.right());
}

test "keys from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    var all: [3]*flitz.Button = undefined;
    for (&all) |*b| b.* = try .create(g, .{}, "Button");
    const tabs: *flitz.TabGroup = try .create(g, .{});
    for ([_][]const u8{ "One", "Two", "Three" }) |label| _ = try flitz.Group.create(&tabs.group, .{}, label);
    try g.setLayout(flitz.layout.column(&.{ fixed(flitz.layout.row(&.{ fixed(all[0]), fixed(all[1]), fixed(all[2]) })), fixed(tabs) }), .{});
    app.setRightToLeft(true);
    try window.show();
    try s.headless.post(window, .focus_in);
    _ = all[0].widget.takeFocus();
    try app.check();
    try expect(all[1].widget.rect.x < all[0].widget.rect.x);
    try press(&s, window, .left, "");
    try expect(all[1].widget.isFocused());
    try press(&s, window, .right, "");
    try expect(all[0].widget.isFocused());
    // This one is not a direction on the screen.
    try press(&s, window, .tab, "");
    try expect(all[1].widget.isFocused());
    try expect(tabs.group.widget.takeFocus());
    try app.check();
    try press(&s, window, .left, "");
    try expectEqual(1, tabs.value());
    try press(&s, window, .right, "");
    try expectEqual(0, tabs.value());
    // The first tab is at the right.
    const r = tabs.group.widget.rect;
    try s.headless.click(window, r.right() - 25, r.y + 10);
    try app.check();
    try expectEqual(0, tabs.value());
    try s.headless.click(window, r.right() - 75, r.y + 10);
    try app.check();
    try expectEqual(1, tabs.value());
}

/// If not all of it has the same color.
fn hasMark(window: *flitz.Window, left: u32, right: u32, top: u32, bottom: u32) bool {
    const plain = window.surface.at(@intCast(left), @intCast(top));
    for (left..right) |x| for (top..bottom) |y| if (window.surface.at(@intCast(x), @intCast(y)) != plain) return true;
    return false;
}

var turned_menu: struct { m: *MenuTest, tries: u32 = 0, panels: [3]flitz.Rectangle = @splat(.{}), arrows: [2]bool = @splat(false), points_left: bool = false } = undefined;
fn lookAtPanels(_: ?*anyopaque) void {
    const all = app.windows.items;
    // Until all of them have been drawn.
    if (all.len < 3 or all[0].surface.pixels.len == 0 or all[1].surface.pixels.len == 0) {
        turned_menu.tries += 1;
        if (turned_menu.tries < 100) return app.addTimeout(0.001, .{ .function = lookAtPanels }) catch unreachable;
        return turned_menu.m.key(.escape, .{}) catch unreachable;
    }
    for (all[0..3], &turned_menu.panels) |w, *to| to.* = w.widget().rect;
    // In "Edit" only the last of three rows has an arrow, at the left.
    const panel = all[1];
    const third: u32 = @intCast(@divTrunc(panel.widget().rect.h, 3));
    turned_menu.arrows = .{ hasMark(panel, 4, 16, 4, third - 2), hasMark(panel, 4, 16, 2 * third + 4, 3 * third - 4) };
    // It is higher at the end than at the point.
    const plain = panel.surface.at(4, @intCast(2 * third + 4));
    var heights: [2]usize = @splat(0);
    for (4..18) |x| {
        var n: usize = 0;
        for (2 * third + 4..3 * third - 4) |y| n += @intFromBool(panel.surface.at(@intCast(x), @intCast(y)) != plain);
        if (n == 0) continue;
        if (heights[0] == 0) heights[0] = n;
        heights[1] = n;
    }
    turned_menu.points_left = heights[0] < heights[1];
    turned_menu.m.key(.enter, .{}) catch unreachable;
}

test "menus from right to left" {
    var m: MenuTest = undefined;
    try m.start(.bar);
    defer m.end();
    try m.post(.{ .rect = .init(1000, 500, 300, 200) });
    try app.check();
    const file = m.menu.barItem(0);
    const edit = m.menu.barItem(1);
    app.setRightToLeft(true);
    try app.check();
    const all: flitz.Rectangle = .sized(150, 24);
    try expect(m.menu.barItem(0).eql(file.mirroredIn(all)));
    try expect(m.menu.barItem(1).eql(edit.mirroredIn(all)));
    try expectEqual(1, m.menu.barItemAt(149 - edit.x - 5, 10));

    // To "Edit", down to "More", and to the left into it.
    turned_menu = .{ .m = &m };
    try app.addTimeout(0, .{ .function = lookAtPanels });
    try m.s.headless.click(m.window, 150 - file.x - 5, 10);
    try m.key(.left, .{});
    for (0..3) |_| try m.key(.down, .{});
    try m.key(.left, .{});
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(m.deep, m.menu.current().?);
    const deep, const panel, _ = turned_menu.panels;
    try expectEqual(1000 + 150 - edit.x, panel.right());
    try expectEqual(panel.x, deep.right());
    try expectEqual([2]bool{ false, true }, turned_menu.arrows);
    try expect(turned_menu.points_left);

    // Back out of it with the other arrow, and then to the bar.
    try m.s.headless.click(m.window, 150 - edit.x - 5, 10);
    for (0..3) |_| try m.key(.down, .{});
    try m.key(.left, .{});
    try m.key(.right, .{});
    try m.key(.up, .{});
    try m.key(.enter, .{});
    try app.check();
    try expect(m.wrap.flags.state);

    // There is no room at the left.
    try m.post(.{ .rect = .init(0, 500, 300, 200) });
    turned_menu = .{ .m = &m };
    try app.addTimeout(0, .{ .function = lookAtPanels });
    try m.s.headless.click(m.window, 150 - edit.x - 5, 10);
    for (0..3) |_| try m.key(.down, .{});
    try m.key(.left, .{});
    try app.check();
    try expectEqual(turned_menu.panels[1].right(), turned_menu.panels[0].x);
}

test "a context menu from right to left" {
    var m: MenuTest = undefined;
    try m.start(.context);
    defer m.end();
    app.setRightToLeft(true);
    m.open.callback.function = closeAll;
    const at: flitz.platform.Incoming.Pointer = .{ .x = 100, .y = 100 };
    for ([_]bool{ true, false }) |down| try m.post(.{ .button = .{ .at = at, .button = .right, .down = down, .time_ms = 0 } });
    for ([_]flitz.event.Key{ .down, .left, .enter }) |k| try m.key(k, .{});
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(0, m.window.group.children.items.len);
}

test "tiles from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const t: *flitz.TiledGroup = try .create(&window.group, .{});
    var tiles: [3]*flitz.Widget = undefined;
    for (&tiles, [_]i32{ 100, 60, 40 }) |*w, wide| {
        w.* = try plainTile(t, .{});
        w.*.wanted = .{ .w = wide, .h = 60 };
    }
    try t.setTiles(flitz.layout.row(&.{ fixed(tiles[0]), fixed(tiles[1]), grow(tiles[2]) }));
    try window.group.setLayout(flitz.layout.column(&.{grow(t)}), .{ .border = 0 });
    try window.show();
    try app.check();
    // 100 | 60 | 40 becomes 80 | 90 | 30.
    try dragTo(&s, window, 100, 30, 80, 30);
    try dragTo(&s, window, 160, 30, 170, 30);
    try expect(tiles[1].rect.eql(.init(80, 0, 90, 60)));
    app.setRightToLeft(true);
    try app.check();
    try expect(tiles[0].rect.eql(.init(120, 0, 80, 60)));
    try expect(tiles[1].rect.eql(.init(30, 0, 90, 60)));
    try expect(tiles[2].rect.eql(.init(0, 0, 30, 60)));
    // The edge goes with the mouse.
    try dragTo(&s, window, 120, 30, 140, 30);
    try expect(tiles[0].rect.eql(.init(140, 0, 60, 60)));
    try expect(tiles[1].rect.eql(.init(30, 0, 110, 60)));
    app.setRightToLeft(false);
    try app.check();
    try expect(tiles[0].rect.eql(.init(0, 0, 60, 60)));
    try expect(tiles[1].rect.eql(.init(60, 0, 110, 60)));
    try expect(tiles[2].rect.eql(.init(170, 0, 30, 60)));
}

test "the buttons of a number from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(200, 40, "test");
    defer window.destroy();
    const n: *flitz.ValueInput = try .create(&window.group, .init(0, 0, 100, 30), "");
    try window.show();
    try app.check();
    const start = n.value();
    try s.headless.click(window, 5, 5);
    try app.check();
    try expect(start < n.value());
    try s.headless.click(window, 5, 25);
    try app.check();
    try expectEqual(start, n.value());
    try expect(window.surface.at(5, 5) != window.surface.at(50, 5));
}

test "arrow keys among widgets that were placed by coordinates" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(200, 40, "test");
    defer window.destroy();
    const a: *flitz.Button = try .create(&window.group, .init(0, 0, 60, 30), "A");
    const b: *flitz.Button = try .create(&window.group, .init(70, 0, 60, 30), "B");
    // With two of them each is next to the other in both directions.
    _ = try flitz.Button.create(&window.group, .init(140, 0, 60, 30), "C");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    _ = a.widget.takeFocus();
    try press(&s, window, .right, "");
    try expect(b.widget.isFocused());
    try press(&s, window, .left, "");
    try expect(a.widget.isFocused());
}

/// How many pixels are not the mirror image, where only it matters if there is something.
fn unlikeMirror(before: []const u32, window: *flitz.Window, r: flitz.Rectangle, background: u32) usize {
    const wide: i32 = @intCast(window.surface.width);
    var n: usize = 0;
    var y = r.y;
    while (y < r.bottom()) : (y += 1) {
        var x = r.x;
        while (x < r.right()) : (x += 1) {
            const old = before[@intCast(y * wide + r.x + r.right() - 1 - x)];
            n += @intFromBool((old == background) != (window.surface.at(@intCast(x), @intCast(y)) == background));
        }
    }
    return n;
}

test "what is only drawn is mirrored, too" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const window: *flitz.Window = try .create(300, 330, "test");
    defer window.destroy();
    // Lines and boxes of a tree, without any text.
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 124), "");
    b.row_height = 20;
    for ([_][]const u8{ "a/b/c", "a/d", "e/f" }) |path| _ = try b.add(path);
    _ = try b.setOpen(.init(&.{0}), true);
    _ = try b.setOpen(.init(&.{ 0, 0 }), true);
    try unlabel(b.items);
    const tabs: *flitz.TabGroup = try .create(&window.group, .init(0, 130, 300, 60));
    for (0..3) |_| _ = try flitz.Group.create(&tabs.group, .{}, "");
    const bar: *flitz.BarGroup = try .create(&window.group, .init(0, 200, 300, 40), "");
    const t: *flitz.Table = try .create(&window.group, .init(0, 250, 300, 80), "");
    try t.setColumns(&.{ .{ .label = " ", .width = 100, .sort = .text }, .{ .label = " ", .width = 60 } });
    t.setSorted(.{ .column = 0 });
    try window.show();
    try app.check();
    const before = try gpa.dupe(u32, window.surface.pixels);
    defer gpa.free(before);
    const view = b.area.view;
    const heads = t.heads.strip.moved(0, 250);
    app.setRightToLeft(true);
    try app.check();
    try expect(view.eql(b.area.view));
    try expectEqual(0, unlikeMirror(before, window, view, 0xffffff));
    const gray = flitz.Color.gray75.pixel();
    // The edges of a box are light at one side and dark at the other, and only one of the lines
    // that cross is on top.
    try expect(unlikeMirror(before, window, .init(0, 130, 300, 60), gray) < 10);
    try expect(unlikeMirror(before, window, bar.group.widget.rect, gray) < 25);
    try expect(0 < heads.h);
    try expect(unlikeMirror(before, window, heads, gray) <= @as(usize, @intCast(4 * heads.h)));
}

test "the arrows of a help window from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const d: *flitz.HelpDialog = try .create();
    defer d.destroy();
    try d.setText("text");
    try d.show();
    try app.check();
    const looks = struct {
        /// Without the box, whose edges differ in color.
        fn of(dialog: *flitz.HelpDialog, b: *flitz.Button) ![]u32 {
            const r = b.widget.rect;
            var list: std.ArrayList(u32) = .empty;
            errdefer list.deinit(testing.allocator);
            var y = r.y + 4;
            while (y < r.bottom() - 4) : (y += 1) {
                var x = r.x + 4;
                while (x < r.right() - 4) : (x += 1) try list.append(testing.allocator, dialog.window.surface.at(@intCast(x), @intCast(y)));
            }
            return list.toOwnedSlice(testing.allocator);
        }
    };
    const gpa = testing.allocator;
    const back = try looks.of(d, d.back);
    defer gpa.free(back);
    const forward = try looks.of(d, d.forward);
    defer gpa.free(forward);
    try expect(!std.mem.eql(u32, back, forward));
    // Also while it is open, and back again.
    for ([_]bool{ true, false }) |on| {
        app.setRightToLeft(on);
        try app.check();
        try expectEqual(on, d.forward.widget.rect.x < d.back.widget.rect.x);
        const now = try looks.of(d, d.back);
        defer gpa.free(now);
        try testing.expectEqualSlices(u32, if (on) forward else back, now);
        const other = try looks.of(d, d.forward);
        defer gpa.free(other);
        try testing.expectEqualSlices(u32, if (on) back else forward, other);
    }
}

test "signs in buttons and closed bars from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 330, "test");
    defer window.destroy();
    const g = &window.group;
    const ok: *flitz.Button = try .createReturn(g, .init(0, 0, 300, 30), "");
    const choice: *flitz.Menu = try .create(.choice, g, .init(0, 40, 300, 30), "");
    const button: *flitz.Menu = try .create(.button, g, .init(0, 80, 300, 30), "");
    const bar: *flitz.BarGroup = try .create(g, .init(0, 120, 300, 40), "");
    const d: *flitz.TextDisplay = try .createEditor(g, .init(0, 200, 300, 100), "");
    try d.setText("one two\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "x\n" ++ "end");
    try window.show();
    _ = bar.setOpen(false);
    try app.check();
    const at = [_]flitz.Rectangle{ ok.widget.rect, choice.group.widget.rect, button.group.widget.rect, bar.group.widget.rect };
    try expectEqual(at[3].h, bar.group.widget.rect.h);
    // Where each has its sign.
    var places: [4]flitz.Rectangle = undefined;
    for (at, &places) |r, *place| {
        var first: i32 = r.w;
        var last: i32 = 0;
        for (4..@intCast(r.w - 4)) |x| if (hasMark(window, @intCast(x), @intCast(x + 1), @intCast(r.y + 5), @intCast(r.bottom() - 5)) or
            window.surface.at(@intCast(x), @intCast(r.y + 5)) != window.surface.at(150, @intCast(r.y + 5)))
        {
            first = @min(first, @as(i32, @intCast(x)));
            last = @max(last, @as(i32, @intCast(x)));
        };
        try expect(first < last);
        place.* = .init(first, r.y + 5, last + 1 - first, r.h - 10);
    }
    const before = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(before);
    app.setRightToLeft(true);
    try app.check();
    for (places, 0..) |old, i| {
        const now = old.mirroredIn(.sized(300, 0));
        try expect(hasMark(window, @intCast(now.x), @intCast(now.right()), @intCast(old.y), @intCast(old.bottom())));
        try expect(!hasMark(window, @intCast(old.x), @intCast(old.right()), @intCast(old.y), @intCast(old.bottom())));
        // The arrow of a closed bar points to the other side now.
        if (i == 3) try expect(unlikeMirror(before, window, .init(4, old.y, 292, old.h), before[@intCast(old.y * 300 + 150)]) <= 6);
    }
    // The scrollbar of a text is at the left, and clicks find the right letter.
    const down = &d.area.vertical_bar.slider.widget;
    try expect(down.visible() and down.rect.right() == d.area.view.x);
    try s.headless.click(window, d.area.view.x + 4, 200 + d.area.view.y + 6);
    try app.check();
    try expectEqual(0, d.cursor);
    try s.headless.click(window, d.area.view.right() - 5, 200 + d.area.view.y + 6);
    try app.check();
    try expectEqual(7, d.cursor);
}

fn unlabel(g: *flitz.Group) !void {
    for (g.children.items) |w| {
        try w.copyLabel("");
        if (w.asGroup()) |inside| try unlabel(inside);
    }
}

test "a tree and columns from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(300, 124, "test");
    defer window.destroy();
    const b: *flitz.Browser = try .create(&window.group, .init(0, 0, 300, 124), "");
    b.row_height = 20;
    b.group.widget.setCallback(countCall, null);
    for ([_][]const u8{ "a/1", "a/2", "b\tHH\tHH", "WWWWWWWWWWWWWWWWWWWWWWWWWWWW\tHH", "d", "e", "f" }) |path| _ = try b.add(path);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const view = b.area.view;
    // The scrollbar is at the left, the box of "a" at the right.
    const down = &b.area.vertical_bar.slider.widget;
    try expect(down.visible());
    try expectEqual(view.x, down.rect.right());
    try expectEqual(298, view.right());
    try s.headless.click(window, 298 - 6, 2 + 9);
    try app.check();
    try expectEqualSlices(u32, &.{0}, b.toggled.path());
    try expect(b.items.children.items[0].flags.state);
    // One that is closed opens to the left.
    _ = try b.selectOnly(.init(&.{0}));
    try press(&s, window, .right, "");
    try expect(!b.items.children.items[0].flags.state);
    try press(&s, window, .left, "");
    try expect(b.items.children.items[0].flags.state);
    try press(&s, window, .left, "");
    try expectText("1", try currentLabel(b));
    try press(&s, window, .right, "");
    try expectText("a", try currentLabel(b));
    _ = try b.setOpen(.init(&.{0}), false);
    _ = try b.selectOnly(null);

    try b.setColumns(&.{ .{ .label = "One", .width = 100 }, .{ .label = "Two", .width = 60 }, .{ .label = "Three", .width = 60 } });
    try app.check();
    const top: u32 = @intCast(b.area.view.y);
    for ([_]i32{ 298, 198, 138 }, 0..) |right, i| try expectEqual(right, b.header(i).?.widget.rect.right());
    // The text of each column begins at its right, also that of the long one behind it.
    const text = lastInk(window, 140, 197, top + 20, top + 39).?;
    try expectNear(198 - 4, @intCast(text), 2);
    try expectEqual(text, lastInk(window, 140, 197, top + 40, top + 59).?);
    try expectNear(138 - 4, @intCast(lastInk(window, 80, 138, top + 20, top + 39).?), 2);
    // Dragging the edge where it ends.
    const y = b.heads.strip.y + 5;
    try mouse(&s, window, 198, y, true);
    try moveTo(&s, window, 178, y);
    try mouse(&s, window, 178, y, false);
    try expectEqual(120, b.columnWidth(0));
    try expectEqual(298, b.header(0).?.widget.rect.right());
    calls = 0;
    try single(&s, window, 150, y, .{});
    try expectEqual(1, b.chosen_column);

    // Too wide: it begins at the right, and stays there when the size changes.
    try b.setColumns(&.{ .{ .label = "One", .width = 200 }, .{ .label = "Two", .width = 300 } });
    try app.check();
    try expect(b.area.horizontal_bar.slider.widget.visible());
    try expectEqual(500 - b.area.view.w, b.area.x);
    try expectEqual(298, b.header(0).?.widget.rect.right());
    b.group.widget.resize(.init(0, 0, 250, 124));
    try app.check();
    try expectEqual(248, b.header(0).?.widget.rect.right());
    b.area.scrollBy(-30, 0);
    try app.check();
    try expectEqual(278, b.header(0).?.widget.rect.right());
    b.group.widget.resize(.init(0, 0, 300, 124));
    try app.check();
    try expectEqual(328, b.header(0).?.widget.rect.right());
    // And the other way round.
    app.setRightToLeft(false);
    try app.check();
    try expectEqual(2 - 30, b.header(0).?.widget.rect.x);
}

test "the file chooser from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    app.setRightToLeft(true);
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    // The icon is at the right of the row, and the name does not run into it.
    var left: i32 = 0;
    var top: i32 = 0;
    var w: ?*flitz.Widget = &f.list.group.widget;
    while (w) |v| : (w = v.parentWidget()) if (v.parent != null) {
        left += v.rect.x;
        top += v.rect.y;
    };
    const view = f.list.area.view.moved(left, top);
    const y: u32 = @intCast(view.y + 1);
    const end: u32 = @intCast(view.right());
    const high: u32 = @intCast(f.list.row_height.?);
    const text_end = end - 3 - 16 - 3;
    const column: u32 = @intCast(f.list.columnWidth(0));
    try expectNear(@intCast(text_end - 3), @intCast(lastInk(window, end - column, text_end, y, y + high - 2).?), 6);
    try clickRow(&s, window, f, 0, .{});
    try expectEqual(0, f.list.current.?.path()[0]);
    // Neither do Hebrew names and long ones.
    for ([_][]const u8{ "\u{5e9}\u{5dc}\u{5d5}\u{5dd}", &@as([60]u8, @splat('W')), "\u{5e9}\u{5dc}\u{5d5}\u{5dd}" ++ "\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}\u{5e9}\u{5dc}\u{5d5}\u{5dd}" }) |name| {
        const kept = f.rows[1].entry.name;
        defer f.rows[1].entry.name = kept;
        f.rows[1].entry.name = name;
        f.list.group.widget.redraw();
        try app.check();
        const at = y + high;
        try expectNear(@intCast(text_end - 3), @intCast(lastInk(window, end - column, end - 21, at, at + high - 2).?), 6);
        try expectEqual(null, firstInk(window, end - 22, end - 19, at, at + high - 2));
    }
    // The parts of the path begin at the right.
    const parts = f.path_bar.parts;
    try expect(1 < parts.len);
    for (parts[0 .. parts.len - 1], parts[1..]) |before, after| if (0 < before.w) try expectEqual(before.x, after.x + after.w);
    const seen = for (parts) |p| {
        if (0 < p.w) break p;
    } else unreachable;
    try expectEqual(f.path_bar.widget.rect.w, seen.x + seen.w);
}

test "status bar and tooltips from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(100, 0, 100, 30), "");
    button.widget.tooltip = "a tip";
    const bar: *flitz.StatusBar = try .create(&window.group, .{});
    bar.widget.resize(.init(0, 60, 300, 30));
    try bar.set(.left, "ab", .{});
    app.setRightToLeft(true);
    try window.show();
    try s.headless.post(window, .{ .rect = .init(500, 500, 300, 100) });
    try app.check();
    try expect(270 < firstInk(window, 3, 297, 64, 86).?);
    try bar.set(.left, "", .{});
    try bar.set(.right, "ab", .{});
    try app.check();
    try expect(lastInk(window, 3, 297, 64, 86).? < 30);
    // It goes to the left from the mouse.
    try moveTo(&s, window, 150, 10);
    try expectEqual(650, flitz.Tooltip.shown().?.widget().rect.right());
}

test "a table from right to left" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    app.setRightToLeft(true);
    const window: *flitz.Window = try .create(440, 220, "test");
    defer window.destroy();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&window.group, .init(0, 0, 440, 220), 5);
    const t = orders.table;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // The columns follow each other to the left, with their widgets and headers.
    var right = t.area.view.right();
    for (t.heads.list, 0..) |c, i| {
        try expectEqual(right, c.button.?.widget.rect.right());
        if (t.widgetAt(1, i)) |w| {
            try expect(right - c.width <= w.rect.x and w.rect.right() <= right);
        }
        right -= c.width;
    }
    // The name of each is at the right of the first one.
    const top: u32 = @intCast(t.area.view.y);
    const end: u32 = @intCast(t.area.view.right());
    try expect(end - 8 < lastInk(window, end - 38, end, top + 2, top + 12).?);
    try orders.click(&s, t.widgetAt(2, 2).?);
    try expect(orders.list.items[2].is_paid);
    // Too narrow for all of them: it begins with the first ones, and shows a cell that is asked for.
    t.group.widget.resize(.init(0, 0, 120, 220));
    try app.check();
    try expectEqual(t.area.content.w - t.area.view.w, t.area.x);
    const seen = t.area.view;
    try expect(seen.x <= t.widgetAt(1, 1).?.rect.x and t.widgetAt(1, 1).?.rect.right() <= seen.right());
    try expect(t.widgetAt(1, 5).?.rect.right() <= seen.x);
    t.area.scrollTo(0, 0);
    try app.check();
    try expect(seen.right() <= t.widgetAt(1, 1).?.rect.x and seen.x <= t.widgetAt(1, 5).?.rect.x);
    // It shows a cell from where it begins, also if there is not enough room.
    t.group.widget.resize(.init(0, 0, 80, 220));
    try app.check();
    try expect(t.area.view.w < t.columnWidth(3));
    try expect(t.widgetAt(1, 2).?.takeFocus());
    try press(&s, window, .left, "");
    try app.check();
    const wide = t.widgetAt(1, 3).?;
    try expect(wide.containsOptional(app.focus()));
    try expectNear(t.area.view.right(), wide.rect.right(), 4);
    try expect(wide.rect.right() <= t.area.view.right());
    t.group.widget.resize(.init(0, 0, 440, 220));
    try app.check();
    // The keys go from one to the next.
    const paid = t.widgetAt(1, 2).?;
    try expect(paid.takeFocus());
    try press(&s, window, .left, "");
    try expect(t.widgetAt(1, 3).?.containsOptional(app.focus()));
    try expect(t.widgetAt(1, 3).?.rect.right() <= paid.rect.x);
    try expect(paid.takeFocus());
    try press(&s, window, .right, "");
    try expect(t.widgetAt(1, 1).?.containsOptional(app.focus()));
}

/// A canvas of its own, white with black ink.
const Paper = struct {
    surface: flitz.Surface,
    c: flitz.Canvas,

    fn start(p: *Paper, w: i32, h: i32, scale: f32) !void {
        p.surface = .{ .scale = scale };
        try p.surface.resize(testing.allocator, flitz.Surface.count(w, scale), flitz.Surface.count(h, scale));
        p.c = .init(testing.allocator, &p.surface, &app.fonts);
        p.clear();
    }
    fn stop(p: *Paper) void {
        p.c.deinit();
        p.surface.deinit(testing.allocator);
    }
    fn clear(p: *Paper) void {
        p.c.color = .white;
        p.c.fillRect(.init(0, 0, 10000, 10000));
        p.c.color = .black;
        p.c.line = .{};
    }
    /// From 0 to 255.
    fn ink(p: *const Paper, x: usize, y: usize) u32 {
        return 255 - (p.surface.at(@intCast(x), @intCast(y)) & 0xff);
    }
    fn total(p: *const Paper) f64 {
        var sum: f64 = 0;
        const all = p.surface.bounds();
        for (0..@intCast(all.h)) |y| for (0..@intCast(all.w)) |x| {
            sum += @floatFromInt(p.ink(x, y));
        };
        return sum / 255;
    }
    /// '#' is black, '.' is white, and '+' is between.
    fn expectRow(p: *const Paper, y: usize, wanted: []const u8) !void {
        var found: [100]u8 = undefined;
        for (found[0..wanted.len], 0..) |*to, x| to.* = switch (p.ink(x, y)) {
            0 => '.',
            255 => '#',
            else => '+',
        };
        try expectText(wanted, found[0..wanted.len]);
    }
    fn trace(p: *Paper, points: []const [2]f32) !void {
        for (points) |v| try p.c.addVertex(v[0], v[1]);
    }
};

test "corners and ends of lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    const square = [_][2]f32{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } };

    // The middle of the line is on the path.
    c.line.width = 4;
    try p.trace(&square);
    try c.closePath();
    try c.strokePath();
    try p.expectRow(7, "........................................");
    for ([_]usize{ 8, 11, 28, 31 }) |y| try p.expectRow(y, "........########################........");
    for ([_]usize{ 12, 20, 27 }) |y| try p.expectRow(y, "........####................####........");
    try expectEqual(24 * 24 - 16 * 16, p.total());
    // In the other direction it is the same, and with an outline of its own.
    for (0..2) |i| {
        p.clear();
        c.line.width = 4;
        for (0..4) |n| try c.addVertex(square[3 - n][0], square[3 - n][1]);
        if (i == 0) {
            try c.closePath();
            try c.strokePath();
        } else {
            c.color = .white;
            try c.fillStrokePath(.black);
            try expect(c.color == flitz.Color.white);
        }
        try expectEqual(24 * 24 - 16 * 16, p.total());
    }
    // Not closed: without the last side, and without the corners at its ends.
    p.clear();
    c.line.width = 4;
    try p.trace(&square);
    try c.strokePath();
    try expectEqual(24 * 24 - 16 * 16 - 4 * 20, p.total());

    // How much of the 2 x 2 pixels at each corner is there: half, and a quarter of a circle.
    for ([_]flitz.Line.Join{ .bevel, .round }, [_]f64{ 2, std.math.pi }) |join, part| {
        p.clear();
        c.line = .{ .width = 4, .join = join };
        try p.trace(&square);
        try c.closePath();
        try c.strokePath();
        try std.testing.expectApproxEqAbs(24 * 24 - 16 * 16 - 4 * (4 - part), p.total(), 0.3);
        try expect(p.ink(8, 8) < 130 and p.ink(31, 31) < 130);
    }

    // The ends.
    for ([_]flitz.Line.Cap{ .flat, .square, .round }, [_]f64{ 0, 16, 4 * std.math.pi }) |cap, more| {
        p.clear();
        c.line = .{ .width = 4, .cap = cap };
        try p.trace(&.{ .{ 10, 20 }, .{ 30, 20 } });
        try c.strokePath();
        try std.testing.expectApproxEqAbs(80 + more, p.total(), 0.3);
        if (cap == .square) try p.expectRow(18, "........########################........");
        if (cap == .round) try expect(p.ink(8, 18) < 100 and 200 < p.ink(8, 19) and p.ink(7, 19) == 0);
        // A place without a length only has ends.
        p.clear();
        c.line = .{ .width = 4, .cap = cap };
        try p.trace(&.{ .{ 10, 20 }, .{ 10, 20 } });
        try c.strokePath();
        try std.testing.expectApproxEqAbs(more, p.total(), 0.3);
    }

    // Many short parts look like one long one, as no pixel gets the color twice.
    var pictures: [2][1600]u32 = undefined;
    for (&pictures, [_]usize{ 1, 37 }) |*picture, n| {
        p.clear();
        c.line.width = 3;
        for (0..n + 1) |i| {
            const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
            try c.addVertex(5 + 28 * t, 6 + 17 * t);
        }
        try c.strokePath();
        for (picture, 0..) |*v, i| v.* = p.ink(i % 40, i / 40);
    }
    for (pictures[0], pictures[1]) |a, b| try expect(@max(a, b) - @min(a, b) <= 3);

    // A tip that would be very long is cut off, but not one that is just long.
    for ([_]f32{ 0.2, 3, 4 }, [_]bool{ false, false, true }) |apart, has_tip| {
        p.clear();
        c.line.width = 2;
        try p.trace(&.{ .{ 2, 20 }, .{ 20, 20 }, .{ 2, 20 + apart } });
        try c.strokePath();
        try expectEqual(has_tip, 0 < p.ink(24, 20));
    }

    // Large ones are drawn in several tiles, which nobody can see.
    var large: Paper = undefined;
    try large.start(400, 300, 1);
    defer large.stop();
    large.c.line = .{ .width = 8, .join = .round };
    try large.trace(&.{ .{ 20, 20 }, .{ 380, 20 }, .{ 380, 280 }, .{ 20, 280 } });
    try large.c.closePath();
    try large.c.strokePath();
    try std.testing.expectApproxEqAbs(368 * 268 - 352 * 252 - (4 - std.math.pi) * 4 * 4, large.total(), 0.5);
    large.clear();
    large.c.line.width = 9;
    try large.trace(&.{ .{ 20, 20 }, .{ 380, 260 } });
    try large.c.strokePath();
    try std.testing.expectApproxEqAbs(9 * @sqrt(360.0 * 360 + 240 * 240), large.total(), 3);

    // The width does not grow with the matrix, but with the scale of the screen.
    p.clear();
    c.line.width = 2;
    try c.pushMatrix();
    c.scale(10, 10);
    try p.trace(&.{ .{ 1, 2 }, .{ 3, 2 } });
    try c.strokePath();
    c.popMatrix();
    try expectEqual(40, p.total());
}

test "dashes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    const Case = struct { flitz.Line, []const u8 };
    // From 4 to 24, with a line of width 2 and with a thin one, which also has the pixel at its end.
    for ([_]Case{
        .{ .{ .width = 2, .dashes = .dash }, "....######..######..####................" },
        .{ .{ .width = 2, .dashes = .dot }, "....##..##..##..##..##.................." },
        .{ .{ .width = 2, .dashes = .dash_dot }, "....######..##..######.................." },
        .{ .{ .width = 2, .dashes = .dash_dot_dot }, "....######..##..##..####................" },
        .{ .{ .width = 2, .cap = .square, .dashes = .dash }, "...######..######..######..............." },
        .{ .{ .width = 2, .cap = .square, .dashes = .dot }, "...##..##..##..##..##..................." },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 5, 1 } } }, "....#####.#####.#####.##................" },
        // An odd number of them: what was drawn is not drawn the next time.
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{3} } }, "....###...###...###...##................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 1, 2, 3 } } }, "....#..###.##...#..###.#................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 4, -7, 2, 3 } } }, "....######...######...##................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{} } }, "....####################................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ 0, 0 } } }, "....####################................" },
        .{ .{ .width = 2, .dashes = .{ .lengths = &.{ std.math.nan(f32), 2 } } }, "........................................" },
        .{ .{ .dashes = .dash }, "....###.###.###.###.###.#..............." },
        .{ .{ .dashes = .dot }, "....#.#.#.#.#.#.#.#.#.#.#..............." },
        .{ .{ .cap = .round, .dashes = .dot }, "....#.#.#.#.#.#.#.#.#.#.#..............." },
        .{ .{ .dashes = .{ .lengths = &.{ 4, 4 } } }, "....####....####....####................" },
    }) |case| {
        const line, const wanted = case;
        p.clear();
        c.line = line;
        try p.trace(&.{ .{ 4, 20 }, .{ 24, 20 } });
        try c.strokePath();
        errdefer std.debug.print("{any}\n", .{line});
        try p.expectRow(20, wanted);
        // The same downwards, and in the other direction.
        for (wanted, 0..) |v, i| if (v != '.' and line.cap == .flat) try expect(0 < p.ink(i, 20));
        p.clear();
        c.line = line;
        try p.trace(&.{ .{ 20, 4 }, .{ 20, 11 }, .{ 20, 24 } });
        try c.strokePath();
        for (wanted, 0..) |v, i| try expectEqual(v == '#', p.ink(20, i) == 255);
    }

    // Around a corner, where a dash has the same corner as a whole line.
    p.clear();
    c.line = .{ .width = 2, .dashes = .{ .lengths = &.{ 6, 4 } } };
    try p.trace(&.{ .{ 7, 10 }, .{ 20, 10 }, .{ 20, 30 } });
    try c.strokePath();
    try p.expectRow(9, ".......######....####...................");
    try p.expectRow(12, "...................##...................");
    try p.expectRow(13, "........................................");

    // All around: the last dash goes on in the first one, with a corner there, and not if there is a gap.
    for ([_]f32{ 12, 10, 15 }, [_]bool{ true, true, false }) |length, has_corner| {
        p.clear();
        c.line = .{ .width = 2, .dashes = .{ .lengths = &.{ length, 5 } } };
        try p.trace(&.{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } });
        try c.closePath();
        try c.strokePath();
        try expectEqual(has_corner, p.ink(9, 9) == 255);
        try expectEqual(255, p.ink(10, 9));
    }
    p.clear();
    c.line = .{ .width = 2, .dashes = .{ .lengths = &.{ 1000, 5 } } };
    try p.trace(&.{ .{ 10, 10 }, .{ 30, 10 }, .{ 30, 30 }, .{ 10, 30 } });
    try c.closePath();
    try c.strokePath();
    try expectEqual(22 * 22 - 18 * 18, p.total());

    // Round dots are circles.
    p.clear();
    c.line = .{ .width = 6, .cap = .round, .dashes = .dot };
    try p.trace(&.{ .{ 6, 20 }, .{ 32, 20 } });
    try c.strokePath();
    try std.testing.expectApproxEqAbs(3 * 9 * std.math.pi, p.total(), 1.5);

    // Square ones are turned as the line is.
    p.clear();
    c.line = .{ .width = 8, .cap = .square, .dashes = .{ .lengths = &.{ 0, 100 } } };
    try p.trace(&.{ .{ 20, 20 }, .{ 30, 30 } });
    try c.strokePath();
    try expect(0 < p.ink(14, 20) and p.ink(16, 16) < 255);
    try std.testing.expectApproxEqAbs(64, p.total(), 0.5);

    // Two parts each begin with a dash.
    p.clear();
    c.line = .{ .dashes = .{ .lengths = &.{ 4, 3 } } };
    try p.trace(&.{ .{ 2, 5 }, .{ 7, 5 } });
    try c.endPart();
    try c.endPart();
    try p.trace(&.{ .{ 2, 8 }, .{ 7, 8 } });
    try c.strokePath();
    for ([_]usize{ 5, 8 }) |y| try p.expectRow(y, "..####..........");

    // Lines that nobody could see all of do not take forever.
    for ([_]f32{ 0, 1 }) |width| {
        p.clear();
        c.line = .{ .width = width, .dashes = .{ .lengths = &.{ 0.0001, 0.0001 } } };
        try p.trace(&.{ .{ 0, 5 }, .{ 40, 5 } });
        try c.strokePath();
        c.line.dashes = .dash;
        try p.trace(&.{ .{ 0, 15 }, .{ 1e12, 15 } });
        try c.strokePath();
        try expect(0 < p.ink(20, 5) and 0 < p.ink(20, 15));
    }

    // With two pixels for each unit.
    var large: Paper = undefined;
    try large.start(20, 20, 2);
    defer large.stop();
    for ([_]f32{ 0, 1 }) |width| {
        large.clear();
        large.c.line = .{ .width = width, .dashes = .dash };
        // The middle of a thin line is that of the pixel.
        const y: f32 = if (width == 0) 5 else 5.5;
        try large.trace(&.{ .{ 2, y }, .{ 10, y } });
        try large.c.strokePath();
        try large.expectRow(10, if (width == 0) "....######..######..##......" else "....######..######..........");
        try large.expectRow(11, if (width == 0) "....######..######..##......" else "....######..######..........");
        try large.expectRow(12, "............................");
    }
}

test "curves, pies and chords" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(100, 100, 1);
    defer p.stop();
    const c = &p.c;
    // Nearly a quarter of a circle.
    const k = 80 * 0.5522848;
    try c.addVertex(10, 10);
    try c.addCurve(.{ .{ 90, 10 }, .{ 90, 10 + k }, .{ 10 + k, 90 }, .{ 10, 90 } });
    try expect(c.points.items.len < 40);
    try expectEqual(flitz.Canvas.Point{ .x = 10, .y = 90 }, c.points.getLast());
    for (c.points.items[1..]) |v| try std.testing.expectApproxEqAbs(80, std.math.hypot(v.x - 10, v.y - 10), 0.05);
    try c.fillPath();
    const quarter = 80 * 80 * std.math.pi / 4.0;
    try std.testing.expectApproxEqAbs(quarter, p.total(), 8);
    // More pixels need more points, and a straight one needs none.
    try c.pushMatrix();
    c.scale(100, 100);
    try c.addCurve(.{ .{ 0, 0 }, .{ 0, 1 }, .{ 1, 1 }, .{ 1, 0 } });
    c.popMatrix();
    try expect(20 < c.points.items.len);
    try c.strokePath();
    try c.addCurve(.{ .{ 0, 0 }, .{ 10, 10 }, .{ 20, 20 }, .{ 30, 30 } });
    try expectEqual(2, c.points.items.len);
    try c.strokePath();
    try c.addCurve(.{ .{ 0, 0 }, .{ 1e30, 0 }, .{ std.math.nan(f32), 0 }, .{ 1, 1 } });
    try expect(c.points.items.len < 1002);
    c.points.clearRetainingCapacity();

    p.clear();
    try c.addPie(-70, -70, 160, 160, 0, -90);
    try c.fillPath();
    try std.testing.expectApproxEqAbs(quarter, p.total(), 8);
    p.clear();
    try c.addChord(-70, -70, 160, 160, 0, -90);
    try c.fillPath();
    try std.testing.expectApproxEqAbs(quarter - 80 * 80 / 2, p.total(), 8);
    // Each is a part of its own.
    p.clear();
    try p.trace(&.{ .{ 0, 0 }, .{ 10, 0 }, .{ 10, 10 }, .{ 0, 10 } });
    try c.addPie(20, 0, 20, 20, 0, 360);
    try c.addChord(50, 0, 20, 20, 0, 360);
    try c.fillPath();
    try std.testing.expectApproxEqAbs(100 + 2 * 100 * std.math.pi, p.total(), 5);
}

test "boxes and lines that are set" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var p: Paper = undefined;
    try p.start(40, 40, 1);
    defer p.stop();
    const c = &p.c;
    for ([_]*const flitz.Symbol{ &flitz.boxes.rounded.symbol, &flitz.boxes.oval.symbol, &flitz.boxes.round_up.symbol }) |box| {
        p.clear();
        try box.draw(c, .init(0, 0, 40, 40));
        const before = p.total();
        p.clear();
        c.line = .{ .width = 5, .cap = .round, .dashes = .dot };
        try box.draw(c, .init(0, 0, 40, 40));
        try expectEqual(before, p.total());
        try expectEqual(5, c.line.width);
        try expect(c.line.dashes == .dot);
    }
}

test "monitors, and windows that go to one of them" {
    const Monitor = flitz.Monitor;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var buffer: Monitor.Buffer = undefined;
    // One if the backend knows nothing else.
    try expectEqual(1, Monitor.list(&buffer).len);
    try expectEqual(flitz.Rectangle.sized(1920, 1080), Monitor.main().rect);
    try expectEqual(flitz.Rectangle.sized(1920, 1080), Monitor.main().work);

    // One to the left of the main one, and a higher one to the right.
    s.headless.monitors = &.{
        .{ .rect = .sized(1000, 800), .work = .init(0, 30, 1000, 770) },
        .{ .rect = .init(-600, 100, 600, 400), .work = .init(-600, 30, 5000, 5000), .scale = 2 },
        .{ .rect = .init(1100, -100, 900, 1200), .work = .init(0, 30, 1000, 770) },
    };
    const list = Monitor.list(&buffer);
    try expectEqual(3, list.len);
    // Only what is on it, and all of it if nothing is.
    try expectEqual(flitz.Rectangle.init(-600, 100, 600, 400), list[1].work);
    try expectEqual(list[2].rect, list[2].work);
    try expectEqual(2, list[1].scale);
    try expectEqual(flitz.Rectangle.init(-600, -100, 2600, 1200), Monitor.all());
    // The last one is beside all of them, and nearer to the second.
    for ([_][2]i32{ .{ 0, 0 }, .{ 999, 799 }, .{ -1, 300 }, .{ 1100, 0 }, .{ 1040, 300 }, .{ 1060, 300 }, .{ -5000, 9000 } }, [_]usize{ 0, 0, 1, 2, 0, 2, 1 }) |p, i|
        try expectEqual(list[i].rect, Monitor.at(p[0], p[1]).rect);
    try expectEqual(list[1].rect, Monitor.at(std.math.minInt(i32), 0).rect);

    // Before it is shown.
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    try window.centerOn(list[0]);
    try expect(window.placed);
    try expectEqual(flitz.Rectangle.init(400, 365, 200, 100), window.widget().rect);
    try window.setFullscreenOn(list[1]);
    try expectEqual(flitz.Rectangle.init(-400, 250, 200, 100), window.widget().rect);
    try expectEqual(.fullscreen, window.state);
    try window.show();
    try expectEqual(.fullscreen, s.headless.state);
    try s.headless.post(window, .{ .state = .fullscreen });
    try s.headless.post(window, .{ .rect = list[1].rect });
    try app.check();
    try expectEqual(list[1].rect, Monitor.of(window).rect);

    // Already there, so nothing happens. Then on another one, with the size it had when it was normal.
    s.headless.state = .normal;
    try window.setFullscreenOn(list[1]);
    try expectEqual(.normal, s.headless.state);
    // The system has to make it normal before it can be moved.
    s.headless.state = .minimized;
    try window.setFullscreenOn(list[2]);
    try expectEqual(.normal, s.headless.state);
    try expectEqual(list[1].rect, window.widget().rect);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(flitz.Rectangle.init(1450, 450, 200, 100), window.widget().rect);
    // And then to move it. First it may come back to its old place.
    for ([_]flitz.Rectangle{ .init(-400, 250, 200, 100), .init(1454, 474, 200, 100) }, [_]flitz.platform.State{ .normal, .fullscreen }) |r, state| {
        try expectEqual(.normal, s.headless.state);
        // Told twice, which means nothing.
        try s.headless.post(window, .{ .state = .normal });
        try app.check();
        try expectEqual(.normal, s.headless.state);
        try s.headless.post(window, .{ .rect = r });
        try app.check();
        try expectEqual(state, s.headless.state);
    }
    try expect(window.next_place == null);
    try s.headless.post(window, .{ .state = .fullscreen });
    try s.headless.post(window, .{ .rect = list[2].rect });
    try app.check();
    try window.centerOn(list[0]);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(.normal, s.headless.state);
    try expectEqual(flitz.Rectangle.init(400, 365, 200, 100), window.widget().rect);
    // Something else was wanted before that.
    try s.headless.post(window, .{ .state = .maximized });
    try app.check();
    try window.centerOn(list[2]);
    window.setState(.normal);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(flitz.Rectangle.init(400, 365, 200, 100), window.widget().rect);

    // Not all desktops tell that it has moved.
    try window.setFullscreenOn(list[1]);
    try expectEqual(.normal, s.headless.state);
    for (0..100) |_| {
        if (s.headless.state == .fullscreen) break;
        try app.wait(0.1);
    } else return error.TestUnexpectedResult;
    // Something else is wanted before that.
    s.headless.state = .normal;
    try window.setFullscreenOn(list[2]);
    try expect(window.next_place != null);
    try window.centerOn(list[0]);
    try expect(window.next_place == null);
    try app.wait(0.4);
    try expectEqual(.normal, s.headless.state);
    // Or it is destroyed.
    const brief: *flitz.Window = try .create(100, 100, "brief");
    try brief.show();
    try app.check();
    try brief.setFullscreenOn(list[1]);
    try expect(brief.next_place != null);
    brief.widget().destroy();
    try app.wait(0.4);
    // It may be closed meanwhile.
    s.headless.state = .normal;
    try window.setFullscreenOn(list[2]);
    try expect(window.next_place != null);
    window.hide();
    try expect(window.next_place == null);
    try app.wait(0.4);
    try expectEqual(.normal, window.state);
    try window.show();
    try app.check();

    // The user has made it larger before. One that is too large keeps its title on the monitor.
    try s.headless.post(window, .{ .rect = .init(0, 0, 700, 300) });
    try app.check();
    try window.centerOn(list[1]);
    try expectEqual(flitz.Rectangle.init(-600, 150, 700, 300), window.widget().rect);
    // If it never was normal it gets a part of the monitor, but not less than it needs.
    try s.headless.post(window, .{ .state = .maximized });
    try app.check();
    window.normal_size = null;
    window.known_limits.min_w = 500;
    try window.centerOn(list[1]);
    try s.headless.post(window, .{ .state = .normal });
    try app.check();
    try expectEqual(flitz.Rectangle.init(-550, 167, 500, 266), window.widget().rect);
    // As large as its contents if it has no size yet.
    const other: *flitz.Window = try .create(0, 0, "other");
    defer other.destroy();
    const field: *flitz.Input = try .create(&other.group, .{}, "");
    try other.group.setLayout(flitz.layout.column(&.{flitz.layout.fixed(field)}), .{});
    try other.setFullscreenOn(list[0]);
    const r = other.widget().rect;
    try expect(!r.isEmpty());
    try expect(@abs(r.centerX() - 500) <= 1 and @abs(r.centerY() - 415) <= 1);
    // Not for those inside of others.
    const inside: *flitz.Window = try .createInside(&window.group, .init(1, 2, 20, 20), "");
    try inside.setFullscreenOn(list[0]);
    try expectEqual(flitz.Rectangle.init(1, 2, 20, 20), inside.widget().rect);
}

var pressed_shortcut: ?flitz.event.Shortcut = null;
fn notePressed(_: *flitz.Widget, _: ?*anyopaque) void {
    pressed_shortcut = app.current.shortcut();
    calls += 1;
}

test "names for keys" {
    const Key = flitz.event.Key;
    const Shortcut = flitz.event.Shortcut;
    var buffer: [64]u8 = undefined;
    const names = [_]struct { Key, []const u8 }{
        .{ .char('s'), "S" },               .{ .char('+'), "+" },
        .{ .char('ф'), "Ф" },
        .{ .space, "Space" },               .{ .page_up, "Page up" },
        .{ .left_shift, "Left shift" },     .{ .f1, "F1" },
        .{ .f35, "F35" },                   .{ .keypad_7, "Keypad 7" },
        .{ .keypad_add, "Keypad +" },       .{ .keypad_equal, "Keypad =" },
        .{ .keypad_enter, "Keypad enter" }, .{ .none, "" },
        .{ .char(0xa0), "0xa0" },           .{ .char(0x1f600), "\u{1f600}" },
        .{ .char(0xff21), "\u{ff21}" },     .{ @fromBackingInt(0x1008ff13), "0x1008ff13" },
    };
    for (names) |n| try std.testing.expectEqualStrings(n[1], n[0].write(&buffer));
    // What is written can be read, with and without modifiers.
    for (names) |n| if (n[0] != .none) try expectEqual(n[0], Key.parse(n[1]).?);
    for (std.meta.fieldNames(Key)) |tag| {
        const key = std.meta.stringToEnum(Key, tag).?;
        try expectEqual(if (key == .none) null else key, Key.parse(tag));
        try expectEqual(if (key == .none) null else key, Key.parse(key.write(&buffer)));
    }
    for (' '..127) |c| for (0..16) |held| {
        if (std.ascii.isUpper(@intCast(c))) continue;
        const s: Shortcut = .{ .key = .char(@intCast(c)), .shift = held & 1 != 0, .ctrl = held & 2 != 0, .alt = held & 4 != 0, .meta = held & 8 != 0 };
        try expectEqual(s, Shortcut.parse(s.write(&buffer)).?);
    };

    // Letters are small in keys and large in names.
    var small = (try std.unicode.Utf8View.init("säþąłźžŋωάήόύώςфёґß€")).iterator();
    var large = (try std.unicode.Utf8View.init("SÄÞĄŁŹŽŊΩΆΉΌΎΏςФЁҐß€")).iterator();
    while (small.nextCodepoint()) |c| {
        const start = large.i;
        _ = large.nextCodepoint().?;
        const name = large.bytes[start..large.i];
        try std.testing.expectEqualStrings(name, Key.char(c).write(&buffer));
        try expectEqual(Key.char(c), Key.parse(name).?);
    }
    try expectEqual(null, large.nextCodepoint());

    // What people write.
    const ctrl_s: Shortcut = .{ .key = .char('s'), .ctrl = true };
    for ([_][]const u8{ "Ctrl+S", "ctrl+s", "CTRL-S", " Control + s " }) |text| try expectEqual(ctrl_s, Shortcut.parse(text).?);
    const others = [_]struct { []const u8, Shortcut }{
        .{ "shift+PageUp", .{ .key = .page_up, .shift = true } },
        .{ "Alt+page_up", .{ .key = .page_up, .alt = true } },
        .{ "PgUp", .{ .key = .page_up } },
        .{ "Return", .{ .key = .enter } },
        .{ "esc", .{ .key = .escape } },
        .{ "f11", .{ .key = .f11 } },
        .{ "F", .{ .key = .char('f') } },
        .{ "Ctrl++", .{ .key = .char('+'), .ctrl = true } },
        .{ "Ctrl--", .{ .key = .char('-'), .ctrl = true } },
        .{ "Ctrl + +", .{ .key = .char('+'), .ctrl = true } },
        .{ "-", .{ .key = .char('-') } },
        .{ "Ctrl+ ", .{ .key = .space, .ctrl = true } },
        .{ "ctrl+keypad -", .{ .key = .keypad_subtract, .ctrl = true } },
        .{ "KeypadEnter", .{ .key = .keypad_enter } },
        .{ "keypad*", .{ .key = .keypad_multiply } },
        .{ "Meta+0XFF1B", .{ .key = .escape, .meta = true } },
    };
    for (others) |o| try expectEqual(o[1], Shortcut.parse(o[0]).?);
    for ([_][]const u8{ "", "  ", "Ctrl", "Ctrl+", "Ctrl+Foo", "Foo+S", "None", "F0", "F36", "ab", "Page", "Page upp", "0x", "0x0", "0xg", "0x123456789", "Keypad x", "Keypad", "\n", "\xff", "+S", "Ctrl+S+", "a\xcc" }) |text|
        try expectEqual(null, Shortcut.parse(text));

    // The one of a menu item comes from text, and works.
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 100, 24), "Save");
    button.widget.setCallback(notePressed, null);
    try button.widget.addShortcut(Shortcut.parse("Ctrl+Shift+ф").?);
    try window.show();
    try s.headless.post(window, .focus_in);
    calls = 0;
    const t: Typist = .{ .s = &s, .window = window };
    try t.key(.char('ф'), ctrl);
    try expectEqual(0, calls);
    try t.key(.char('ф'), .{ .ctrl = true, .shift = true, .num_lock = true });
    try expectEqual(1, calls);
    try expectEqual(button.widget.shortcuts.items[0], pressed_shortcut.?);
    // Not while there is only a modifier.
    for ([_]Key{ .none, .left_ctrl, .right_meta, .caps_lock }) |key|
        try expectEqual(null, (flitz.event.State{ .key = key, .modifiers = ctrl }).shortcut());
}

fn stayBelowMouse(w: *flitz.Widget, _: ?*anyopaque) void {
    const window = w.topWindow().?.widget();
    window.resize(.init(window.rect.x, window.rect.y, window.rect.w, window.rect.h + 40));
    calls += @intFromBool(app.moveMouse(app.current.x_root, app.current.y_root + 40));
}

test "moving the mouse" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 10, 100, 24), "Down");
    button.widget.setCallback(stayBelowMouse, null);
    try window.show();
    try s.headless.post(window, .{ .rect = .init(300, 200, 200, 100) });
    calls = 0;
    try s.headless.click(window, 20, 15);
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(flitz.platform.Place{ .x = 320, .y = 255 }, app.mousePlace().?);
    // Where the system does not allow it.
    s.headless.mouse_place = null;
    try s.headless.click(window, 20, 15);
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(null, app.mousePlace());

    // It comes to the unit that was wanted, and to its first pixel.
    for ([_]f32{ 1, 1.1, 1.25, 1.5, 1.75, 2, 2.4, 3 }) |scale| {
        const u: flitz.platform.Units = .{ .scale = scale };
        var v: i32 = -3000;
        while (v < 3000) : (v += 1) {
            const pixel = u.point(v);
            try expectEqual(v, u.pointBack(@floatFromInt(pixel)));
            try expectEqual(v - 1, u.pointBack(@floatFromInt(pixel - 1)));
        }
    }
}

var pens_seen: [8]struct { e: flitz.Event, pen: ?flitz.event.Pen, pressure: f32 } = undefined;
var pens_count: usize = 0;
fn notePen(_: *flitz.Widget, e: flitz.Event) bool {
    if (e == .push or e == .drag or e == .release or e == .move) {
        pens_seen[pens_count] = .{ .e = e, .pen = app.current.pen, .pressure = app.current.pressure() };
        pens_count += 1;
    }
    return e != .shortcut;
}

test "the pen of a tablet" {
    const Pen = flitz.event.Pen;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const w: *flitz.Widget = try .create(&window.group, .init(0, 0, 200, 100), "");
    const usual = w.vtable;
    defer w.vtable = usual;
    var noting = usual.*;
    noting.handle = notePen;
    w.vtable = &noting;
    try window.show();
    pens_count = 0;
    const soft: Pen = .{ .pressure = 0.25, .tilt_x = 10 };
    const hard: Pen = .{ .pressure = 0.75, .is_eraser = true };
    try s.headless.post(window, .{ .pointer_enter = .{ .x = 5, .y = 5 } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 5, .pen = soft }, .button = .left, .down = true, .time_ms = 0 } });
    // It does not have to move.
    try s.headless.post(window, .{ .pointer_move = .{ .x = 5, .y = 5, .pen = hard } });
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 5, .pen = .{} }, .button = .left, .down = false, .time_ms = 9 } });
    // And now the mouse.
    try s.headless.click(window, 8, 8);
    try app.check();
    try expectEqual(6, pens_count);
    for ([_]struct { flitz.Event, ?Pen, f32 }{ .{ .push, soft, 0.25 }, .{ .drag, hard, 0.75 }, .{ .release, .{}, 0 }, .{ .move, null, 0 }, .{ .push, null, 1 }, .{ .release, null, 0 } }, pens_seen[0..6]) |wanted, seen| {
        try expectEqual(wanted[0], seen.e);
        try expectEqual(wanted[1], seen.pen);
        try expectEqual(wanted[2], seen.pressure);
    }
}

const Held = flitz.event.Modifiers;

const KeysTest = struct {
    s: Setup,
    window: *flitz.Window,
    field: *flitz.ShortcutInput,
    other: *flitz.Input,

    fn start(x: *KeysTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 100, "test");
        errdefer x.window.destroy();
        x.field = try .create(&x.window.group, .init(50, 10, 150, 24), "");
        x.field.widget.setCallback(countCall, null);
        x.other = try .create(&x.window.group, .init(50, 50, 150, 24), "");
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        _ = x.field.widget.takeFocus();
        calls = 0;
    }

    fn end(x: *KeysTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn key(x: *KeysTest, k: flitz.event.Key, held: Held, down: bool) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = k, .down = down, .modifiers = held } });
        try app.check();
    }

    fn shown(x: *KeysTest, buffer: *[64]u8) []const u8 {
        return if (x.field.shown.key == .none) x.field.shown.writeHeld(buffer) else x.field.shown.write(buffer);
    }
};

test "a field for a shortcut" {
    var x: KeysTest = undefined;
    try x.start();
    defer x.end();
    const f = x.field;
    var buffer: [64]u8 = undefined;
    // Before it waits, keys do what they usually do.
    try x.key(.char('s'), .{ .ctrl = true }, true);
    try expectEqual(null, f.value);
    try x.key(.tab, .{}, true);
    try expect(x.other.widget.isFocused());
    _ = f.widget.takeFocus();
    try x.key(.enter, .{}, true);
    try expect(f.is_waiting);
    try x.s.headless.post(x.window, .{ .key = .{ .key = .enter, .down = true, .repeated = true } });
    try app.check();
    try expectText("", x.shown(&buffer));
    // Whether the system counts a key that has just gone down or up, or not.
    try x.key(.left_ctrl, .{}, true);
    try expectText("Ctrl+", x.shown(&buffer));
    try x.key(.left_shift, .{ .ctrl = true, .shift = true }, true);
    try expectText("Ctrl+Shift+", x.shown(&buffer));
    try x.key(.left_ctrl, .{ .ctrl = true, .shift = true }, false);
    try expectText("Shift+", x.shown(&buffer));
    // This would keep the user from typing.
    try x.key(.char('s'), .{ .shift = true }, true);
    try expectText("Shift+S", x.shown(&buffer));
    try expect(f.is_waiting);
    try expectEqual(0, calls);
    // Also what would undo something, or go to another widget.
    try x.key(.tab, .{ .ctrl = true }, true);
    try expect(!f.is_waiting);
    try expectText("Ctrl+Tab", f.value.?.write(&buffer));
    try expectEqual(1, calls);
    // While it is still held it does nothing else.
    try x.s.headless.post(x.window, .{ .key = .{ .key = .tab, .down = true, .repeated = true } });
    try app.check();
    try expect(f.widget.isFocused());
    try x.key(.tab, .{}, false);
    try x.s.headless.post(x.window, .{ .key = .{ .key = .tab, .down = true, .repeated = true } });
    try app.check();
    try expect(!f.widget.isFocused());
    _ = f.widget.takeFocus();
    // The same one again is no change.
    try x.key(.space, .{}, true);
    try x.key(.tab, .{ .ctrl = true }, true);
    try expectEqual(1, calls);
    // Leaving it alone.
    try x.key(.space, .{}, true);
    try x.key(.escape, .{}, true);
    try expect(!f.is_waiting);
    try x.key(.space, .{}, true);
    try x.key(.tab, .{}, true);
    try expect(!f.is_waiting and x.other.widget.isFocused());
    try expectText("Ctrl+Tab", f.value.?.write(&buffer));
    _ = f.widget.takeFocus();
    try x.key(.backspace, .{}, true);
    try expectEqual(null, f.value);
    try expectEqual(2, calls);

    const isUsual = flitz.ShortcutInput.isUsual;
    for ([_][]const u8{ "F5", "Shift+F3", "Alt+Left", "Ctrl+Delete", "Pause", "0x1008ff13" }) |t| try expect(isUsual(f, flitz.event.Shortcut.parse(t).?));
    for ([_][]const u8{ "S", "Shift+S", "Left", "Delete", "Enter", "Keypad 7", "Space", "Home" }) |t| try expect(!isUsual(f, flitz.event.Shortcut.parse(t).?));
}

fn allowsNoS(_: *flitz.ShortcutInput, s: flitz.event.Shortcut) bool {
    return s.key != flitz.event.Key.char('s');
}

test "a field for a shortcut and the mouse" {
    var x: KeysTest = undefined;
    try x.start();
    defer x.end();
    const f = x.field;
    f.allows = allowsNoS;
    _ = x.other.widget.takeFocus();
    // The first click makes it wait, and the next one stops that.
    try x.s.headless.click(x.window, 80, 20);
    try app.check();
    try expect(f.is_waiting and f.widget.isFocused());
    try x.s.headless.click(x.window, 80, 20);
    try app.check();
    try expect(!f.is_waiting);
    try x.s.headless.click(x.window, 80, 20);
    try app.check();
    try x.key(.char('s'), .{ .ctrl = true }, true);
    try expect(f.is_waiting);
    try x.key(.char('d'), .{}, true);
    try expectEqual(flitz.event.Shortcut{ .key = .char('d') }, f.value.?);
    try expectEqual(1, calls);
    // The cross, but not if the button goes up somewhere else.
    for ([_]i32{ 80, 188 }) |up| {
        for ([_]i32{ 188, up }, [_]bool{ true, false }) |at, down| {
            try x.s.headless.post(x.window, .{ .pointer_move = .{ .x = at, .y = 20 } });
            try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = at, .y = 20 }, .button = .left, .down = down, .time_ms = 0 } });
        }
        try app.check();
        try expectEqual(up == 188, f.value == null);
        try expect(!f.is_waiting);
    }
    try expectEqual(2, calls);
    // There is nothing to remove now.
    try x.s.headless.click(x.window, 188, 20);
    try app.check();
    try expect(f.is_waiting);
}

const FindTest = struct {
    s: Setup,
    window: *flitz.Window,
    d: *flitz.TextDisplay,
    b: *flitz.FindBar,

    fn start(x: *FindTest, text: []const u8) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(600, 300, "test");
        errdefer x.window.destroy();
        x.d = try .createEditor(&x.window.group, .{}, "");
        try x.d.setText(text);
        x.b = try .create(&x.window.group, .{}, x.d);
        try x.window.group.setLayout(flitz.layout.column(&.{ grow(x.d), fixed(x.b) }), .{});
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        _ = x.d.group.widget.takeFocus();
        try app.check();
    }

    fn end(x: *FindTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn key(x: *FindTest, k: flitz.event.Key, held: Held) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = k, .down = true, .modifiers = held } });
        try app.check();
    }

    fn expectAt(x: *FindTest, at: usize, end_: usize, count: []const u8) !void {
        try expectEqual(@as([2]usize, .{ at, end_ }), .{ x.d.mark, x.d.cursor });
        try expectText(count, x.b.count.label);
    }
};

test "a bar that finds" {
    var x: FindTest = undefined;
    try x.start("one two One three\none tone");
    defer x.end();
    const b = x.b;
    try expect(!b.group.widget.visible());
    // From the cursor on, while the user types.
    x.d.select(5, 5);
    try b.open(false);
    try expect(b.field.widget.isFocused() and !b.replacement.widget.visible());
    try expect(b.next.widget.flags.inactive);
    try typeText(&x.s, x.window, "o");
    try x.expectAt(6, 7, "2 of 5");
    try typeText(&x.s, x.window, "n");
    try x.expectAt(8, 10, "2 of 4");
    try x.key(.backspace, .{});
    try x.expectAt(6, 7, "2 of 5");
    try typeText(&x.s, x.window, "ne");
    try x.expectAt(8, 11, "2 of 4");
    // Around the end, and back.
    for ([_]usize{ 18, 23, 0 }, [_][]const u8{ "3 of 4", "4 of 4", "1 of 4" }) |at, count| {
        try x.key(.enter, .{});
        try x.expectAt(at, at + 3, count);
    }
    try x.key(.enter, .{ .shift = true });
    try x.expectAt(23, 26, "4 of 4");
    try x.key(.f3, .{ .shift = true });
    try x.expectAt(18, 21, "3 of 4");
    // Large letters are others then, and it stays at the one that it has.
    b.match_case.widget.flags.state = true;
    b.match_case.widget.doCallback();
    try x.expectAt(18, 21, "2 of 3");
    // Nothing.
    try typeText(&x.s, x.window, "x");
    try x.expectAt(18, 18, "Not found");
    try expectEqual(.red, b.field.widget.style.get(.text_color));
    try x.key(.backspace, .{});
    try x.expectAt(18, 21, "2 of 3");
    try expect(b.field.widget.style.get(.text_color) != .red);
    // The keys also work in the text, where the number could be wrong soon.
    _ = x.d.group.widget.takeFocus();
    try expectText("", b.count.label);
    try x.key(.f3, .{});
    try x.expectAt(23, 26, "3 of 3");
    // This closes it, and does not undo what was typed.
    _ = b.field.widget.takeFocus();
    try x.key(.escape, .{});
    try expect(!b.group.widget.visible() and x.d.group.widget.isFocused());
    try expectText("one", b.field.text());
    try x.key(.f3, .{});
    try expectEqual(26, x.d.cursor);
    // What is selected, but not several lines.
    x.d.select(7, 4);
    try b.open(false);
    try x.expectAt(4, 7, "1 of 1");
    try expectText("two", b.field.text());
    x.d.select(20, 12);
    try b.open(false);
    try expectText("two", b.field.text());
    // Without a text.
    try b.setDisplay(null);
    try expect(b.next.widget.flags.inactive);
    try expect(!try b.find(.next));
    try b.open(true);
    b.close();
}

test "a bar that replaces" {
    var x: FindTest = undefined;
    try x.start("a b a b aa");
    defer x.end();
    const b = x.b;
    try b.open(true);
    try expect(b.replacement.widget.visible());
    try typeText(&x.s, x.window, "a");
    try x.expectAt(0, 1, "1 of 4");
    try x.key(.tab, .{});
    try expect(b.replacement.widget.isFocused());
    // What it is replaced with is not found again.
    try typeText(&x.s, x.window, "aa");
    try x.key(.enter, .{});
    try expectText("aa b a b aa", x.d.text());
    try x.expectAt(5, 6, "3 of 5");
    // The first time only finds one, if the user has gone somewhere else.
    x.d.select(3, 3);
    try b.replace();
    try expectText("aa b a b aa", x.d.text());
    try x.expectAt(5, 6, "3 of 5");
    // All of them at once, and undone at once.
    try expectEqual(5, try b.replaceAll());
    try expectText("aaaa b aa b aaaa", x.d.text());
    try expectText("5 replaced", b.count.label);
    _ = try x.d.buffer.undo();
    try expectText("aa b a b aa", x.d.text());
    _ = try x.d.buffer.undo();
    try expectText("a b a b aa", x.d.text());
    try b.replacement.setText("");
    try expectEqual(4, try b.replaceAll());
    try expectText(" b  b ", x.d.text());
    try expectEqual(0, try b.replaceAll());
    try expectText("Not found", b.count.label);
    // Only in an editor.
    x.d.editable = false;
    try b.open(true);
    try expect(!b.replacement.widget.visible());
    try b.field.setText("b");
    try b.replace();
    try expectEqual(0, try b.replaceAll());
    try expectText(" b  b ", x.d.text());
}

test "a bar does not count without an end" {
    var x: FindTest = undefined;
    try x.start(&@as([1500]u8, @splat('x')));
    defer x.end();
    try x.b.open(false);
    try typeText(&x.s, x.window, "x");
    try x.expectAt(0, 1, "1 of 1000+");
    x.d.select(1300, 1300);
    _ = try x.b.find(.next);
    try x.expectAt(1300, 1301, "1000+ found");
}

const RangeTest = struct {
    s: Setup,
    window: *flitz.Window,
    r: *flitz.RangeSlider,

    /// The knobs have 100 pixels to move.
    fn start(x: *RangeTest, direction: flitz.Slider.Direction) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(200, 200, "test");
        errdefer x.window.destroy();
        x.r = try .create(direction, &x.window.group, if (direction == .vertical) .init(10, 10, 20, 120) else .init(10, 10, 120, 20), "");
        x.r.setRange(0, 100, 1);
        x.r.setValues(60, 20);
        x.r.widget().setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        calls = 0;
    }

    fn end(x: *RangeTest) void {
        x.window.destroy();
        flitz.deinit();
    }

    fn expectRange(x: *RangeTest, low: f64, high: f64) !void {
        try expectEqual(@as([2]f64, .{ low, high }), .{ x.r.low(), x.r.high() });
    }

    fn drag(x: *RangeTest, from: i32, to: i32) !void {
        try dragTo(&x.s, x.window, from, 15, to, 15);
    }

    fn key(x: *RangeTest, k: flitz.event.Key, backwards: bool) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = k, .down = true, .modifiers = .{ .shift = backwards } } });
        try app.check();
    }
};

test "a slider for a range" {
    var x: RangeTest = undefined;
    try x.start(.horizontal);
    defer x.end();
    const r = x.r;
    try x.expectRange(20, 60);
    // The knobs are left and right of the numbers, and each stops at the other one.
    try x.drag(35, 45);
    try x.expectRange(30, 60);
    try x.drag(45, 500);
    try x.expectRange(60, 60);
    try expectEqual(2, calls);
    // They do not cover each other there.
    try x.drag(80, 85);
    try x.expectRange(60, 65);
    try x.drag(79, 59);
    try x.expectRange(40, 65);
    try x.drag(125, -500);
    try x.expectRange(40, 40);
    // Beside the knobs the nearer one comes to the mouse.
    try x.drag(100, 100);
    try x.expectRange(40, 75);
    try x.drag(15, 15);
    try x.expectRange(0, 75);
    r.least = 10;
    try x.drag(15, 500);
    try x.expectRange(65, 75);
    try x.drag(100, -500);
    try x.expectRange(65, 75);

    // What is between them keeps its size.
    r.setValues(20, 60);
    calls = 0;
    try mouse(&x.s, x.window, 60, 15, true);
    try expectEqual(0, calls);
    for ([_]i32{ 75, 500, -500, 61, 60 }, [_][2]f64{ .{ 35, 75 }, .{ 60, 100 }, .{ 0, 40 }, .{ 21, 61 }, .{ 20, 60 } }) |at, wanted| {
        try moveTo(&x.s, x.window, at, 15);
        try x.expectRange(wanted[0], wanted[1]);
    }
    try expectEqual(5, calls);
    try mouse(&x.s, x.window, 60, 15, false);
    r.setRange(0, 1, 0.1);
    r.setValues(0.1, 0.8);
    try x.drag(60, 69);
    try x.expectRange(0.2, 0.9);

    // Only when it is let go, and only if there is something new.
    r.setRange(0, 100, 1);
    r.setValues(20, 60);
    r.widget().when = .{ .release = true };
    calls = 0;
    for ([_][3]i32{ .{ 60, 60, 0 }, .{ 60, 70, 1 }, .{ 45, 45, 1 }, .{ 45, 44, 2 } }) |v| {
        try x.drag(v[0], v[1]);
        try expectEqual(v[2], @as(i32, @intCast(calls)));
    }
    try x.expectRange(29, 70);
}

test "the keys and the wheel for a range" {
    var x: RangeTest = undefined;
    try x.start(.horizontal);
    defer x.end();
    const r = x.r;
    const before: *flitz.Button = try .create(&x.window.group, .init(10, 100, 60, 20), "");
    try expect(before.widget.takeFocus());
    try x.key(.tab, false);
    try expect(r.widget().isFocused());
    try x.key(.right, false);
    try x.expectRange(21, 60);
    // First to the other knob, and then to the next widget.
    try x.key(.tab, false);
    try x.key(.left, false);
    try x.expectRange(21, 59);
    try x.key(.home, false);
    try x.expectRange(21, 21);
    try x.key(.end, false);
    try x.expectRange(21, 100);
    try x.key(.tab, false);
    try expect(before.widget.isFocused());
    try x.key(.tab, true);
    try expect(r.widget().isFocused() and r.active == .high);
    try x.key(.tab, true);
    try expect(r.widget().isFocused() and r.active == .low);
    try x.key(.end, false);
    try x.expectRange(100, 100);
    try x.key(.tab, true);
    try expect(before.widget.isFocused());
    // The wheel moves the one that is nearer.
    r.setValues(20, 60);
    try wheel(&x.s, x.window, 45, 15, -1);
    try x.expectRange(21, 60);
    try wheel(&x.s, x.window, 75, 15, 1);
    try x.expectRange(21, 59);
}

test "ranges in other directions" {
    var x: RangeTest = undefined;
    try x.start(.vertical);
    defer x.end();
    const r = x.r;
    // Small numbers are below.
    try dragTo(&x.s, x.window, 15, 105, 15, 95);
    try x.expectRange(30, 60);
    try dragTo(&x.s, x.window, 15, 55, 15, -500);
    try x.expectRange(30, 100);
    try dragTo(&x.s, x.window, 15, 60, 15, 80);
    try x.expectRange(10, 80);
    // From the top to the bottom.
    r.setRange(100, 0, 1);
    r.setValues(20, 60);
    try dragTo(&x.s, x.window, 15, 35, 15, 45);
    try x.expectRange(30, 60);
    try dragTo(&x.s, x.window, 15, 60, 15, 500);
    try x.expectRange(70, 100);
    // With roots each end goes as far as the mouse, and all sizes can be drawn.
    r.setRange(0, 100, 0);
    r.slider.logarithmic = true;
    r.slider.ticks = .{ .above = true, .below = true };
    r.setValues(4, 25);
    try dragTo(&x.s, x.window, 15, 85, 15, 75);
    try expect(@abs(r.low() - 9) < 0.01 and @abs(r.high() - 36) < 0.01);
    for (0..40) |i| {
        r.widget().resize(.init(10, 10, @intCast(i / 2), @intCast(i)));
        try app.check();
        try dragTo(&x.s, x.window, 11, 12, 11, 30);
        try expect(r.low() <= r.high());
    }
}

test "a field for a color" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const i: *flitz.ColorInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    i.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try i.setValue(.red);
    try expectText("#ff0000", i.input.text());
    try i.setValue(null);
    try expectText("", i.input.text());
    try expectEqual(0, calls);
    _ = i.input.widget.takeFocus();
    // Once, when it is complete.
    try typeText(&s, window, "#ff8000");
    try expectEqual(1, calls);
    try expectEqual(0xff8000, i.value().?.pixel());
    try press(&s, window, .backspace, "");
    try expectEqual(null, i.value());
    try expectEqual(2, calls);
    // What it looks like in the field and in the sample.
    try i.setValue(.rgb(0, 128, 0));
    try app.check();
    const r = i.group.widget.rect;
    try expectEqual(0x008000, window.surface.pixels[@intCast((r.y + 12) * 300 + r.right() - 14)] & 0xffffff);

    // The window, canceled and accepted.
    var a: Answer = .{ .s = &s, .key = .escape };
    try a.later();
    try s.headless.click(window, r.right() - 14, r.y + 12);
    try app.check();
    try expectEqual(0x008000, i.value().?.pixel());
    try expectEqual(2, calls);
    a.key = .enter;
    try a.later();
    const alt_down: flitz.platform.Incoming = .{ .key = .{ .key = .down, .down = true, .modifiers = .{ .alt = true } } };
    a.seen.w = 0;
    try s.headless.post(window, .focus_in);
    try s.headless.post(window, alt_down);
    try app.check();
    // Accepted as it was, so there is nothing to tell.
    try expect(300 != a.seen.w and a.seen.w != 0);
    try expectEqual(0x008000, i.value().?.pixel());
    try expectEqual(2, calls);
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(i.input.widget.isFocused());
    // Another one, and none, which is in the first cell.
    i.allows_none = true;
    for ([_][2]i32{ .{ 60, 30 }, .{ 9, 113 } }, 3..) |at, count| {
        color_spot = at;
        try app.addTimeout(0, .{ .function = chooseColor, .data = &s });
        try s.headless.post(window, .focus_in);
        try s.headless.post(window, alt_down);
        try app.check();
        try expectEqual(count, calls);
        if (count == 3) try expect(i.value().?.pixel() != 0x008000) else try expectEqual(null, i.value());
        try expectText(if (count == 3) i.input.text() else "", i.input.selected());
        try expectEqual(count == 3, std.mem.startsWith(u8, i.input.text(), "#"));
    }
    // Without alt, and in one that the user cannot change, no window opens that this would wait for.
    try s.headless.post(window, .focus_in);
    try press(&s, window, .down, "");
    try expect(i.input.widget.isFocused());
    i.input.read_only = true;
    try s.headless.post(window, alt_down);
    try app.check();
    try expectEqual(1, app.windows.items.len);
}

var color_spot: [2]i32 = undefined;
fn chooseColor(data: ?*anyopaque) void {
    const s: *Setup = @ptrCast(@alignCast(data.?));
    const window = app.windows.items[0];
    s.headless.post(window, .focus_in) catch unreachable;
    s.headless.click(window, color_spot[0], color_spot[1]) catch unreachable;
    app.check() catch unreachable;
    press(s, window, .enter, "") catch unreachable;
}

fn destroyColor(data: ?*anyopaque) void {
    const i: *flitz.ColorInput = @ptrCast(@alignCast(data.?));
    i.group.widget.destroy();
    app.windows.items[0].hide();
}

test "a field for a color is gone while its window is open" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 100, "test");
    defer window.destroy();
    const i: *flitz.ColorInput = try .create(&window.group, .init(50, 10, 120, 24), "");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try app.addTimeout(0, .{ .function = destroyColor, .data = i });
    try s.headless.click(window, 156, 22);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
}

// Bars for tools and messages

const Tools = struct {
    s: Setup,
    window: *flitz.Window,
    bar: *flitz.ToolBar,
    buttons: [5]*flitz.Button,
    keys: []const flitz.event.Key = &.{},
    rows: usize = 0,

    /// Two buttons, a line, a check button, and two radio buttons.
    fn start(t: *Tools) !void {
        try t.s.start();
        t.keys = &.{};
        t.window = try .create(0, 0, "test");
        t.bar = try .create(&t.window.group, .{});
        const g = &t.bar.group;
        t.buttons[0] = try .createHighlight(g, .{}, "&New");
        t.buttons[1] = try .createHighlight(g, .{}, "&Open");
        _ = try flitz.Divider.create(g);
        t.buttons[2] = try .createCheck(g, .{}, "&Grid");
        t.buttons[3] = try .createRadio(g, .{}, "&Left");
        t.buttons[4] = try .createRadio(g, .{}, "&Right");
        for (t.buttons) |b| b.widget.setCallback(countCall, null);
        calls = 0;
        try t.window.group.setLayout(flitz.layout.column(&.{ flitz.layout.fixed(t.bar), flitz.layout.grow(flitz.layout.space) }), .{ .border = 0 });
    }
    fn width(t: *Tools, w: i32) !void {
        const r = t.window.widget().rect;
        t.window.widget().resize(.init(r.x, r.y, w, r.h));
        try app.check();
    }
    fn expectRoom(t: *Tools, wanted: [5]bool) !void {
        for (t.buttons, wanted) |b, on| try expectEqual(on, flitz.ToolBar.hasRoom(&b.widget));
    }
    /// Opens the menu and presses the keys in it.
    fn choose(t: *Tools, keys: []const flitz.event.Key) !void {
        t.keys = keys;
        try app.addTimeout(0, .{ .function = answer, .data = t });
        const r = t.bar.more.widget().rect;
        try t.s.headless.click(t.window, r.x + 5, r.y + 5);
        try app.check();
    }
    fn answer(data: ?*anyopaque) void {
        const t: *Tools = @ptrCast(@alignCast(data.?));
        t.rows = t.bar.more.group.children.items.len;
        for (t.keys) |key| press(&t.s, t.window, key, "") catch unreachable;
    }
};

test "a bar with tools that have no room" {
    var t: Tools = undefined;
    try t.start();
    defer flitz.deinit();
    defer t.window.destroy();
    const least = try t.bar.group.widget.measure();
    try t.window.show();
    try app.check();
    // The window may be small, and nothing has room.
    try expectEqual(least.w, t.window.known_limits.min_w);
    try t.expectRoom(@splat(false));
    try expect(flitz.ToolBar.hasRoom(t.bar.more.widget()));

    try t.width(600);
    try t.expectRoom(@splat(true));
    try expect(!flitz.ToolBar.hasRoom(t.bar.more.widget()));
    try expectEqual(least, try t.bar.group.widget.measure());
    // Exactly enough, and one less.
    const last = t.buttons[4].widget.rect;
    try t.width(last.right() + t.bar.border);
    try t.expectRoom(@splat(true));
    try t.width(last.right() + t.bar.border - 1);
    try expect(!flitz.ToolBar.hasRoom(&t.buttons[4].widget));
    const more = t.bar.more.widget().rect;
    try expectEqual(last.right() - 1, more.right());
    for (t.buttons) |b| if (flitz.ToolBar.hasRoom(&b.widget)) try expect(b.widget.rect.right() <= more.x);

    // The tab key leaves out those in the menu, and one that goes there loses the focus.
    const narrow = t.buttons[1].widget.rect.right() + 40;
    try expect(t.buttons[3].widget.takeFocus());
    try t.width(narrow);
    try t.expectRoom(.{ true, true, false, false, false });
    try expect(app.focus() == null or !t.buttons[3].widget.isFocused());
    try t.s.headless.post(t.window, .focus_in);
    try app.check();
    // The arrow comes after the buttons. The window has nothing else.
    try expectEqual(t.bar.more.widget(), t.bar.group.children.getLast());
    try expect(t.buttons[0].widget.takeFocus());
    for ([_]*flitz.Widget{ &t.buttons[1].widget, t.bar.more.widget(), &t.buttons[0].widget }) |next| {
        try press(&t.s, t.window, .tab, "");
        try expect(next.isFocused());
    }

    // The line before the first of them is not in the menu.
    try t.choose(&.{ .down, .enter });
    try expectEqual(3, t.rows);
    try expect(t.buttons[2].value());
    try expectEqual(1, calls);
    try t.choose(&.{ .down, .down, .down, .enter });
    try expect(t.buttons[4].value() and !t.buttons[3].value());
    try t.choose(&.{ .down, .down, .enter });
    try expect(!t.buttons[4].value() and t.buttons[3].value());
    try expectEqual(3, calls);
    try t.choose(&.{.escape});
    try expectEqual(3, calls);

    // Their shortcuts work.
    try t.s.headless.post(t.window, .{ .key = .{ .key = .char('g'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(!t.buttons[2].value());

    // One that the program hides is nowhere, also not after there is room again.
    t.buttons[3].widget.hide();
    t.buttons[4].widget.deactivate();
    try app.check();
    try t.choose(&.{ .down, .down, .enter });
    try expectEqual(2, t.rows);
    try expect(!t.buttons[4].value());
    try t.width(600);
    try expect(!t.buttons[3].widget.visible());
    t.buttons[3].widget.show();
    try app.check();
    try t.expectRoom(@splat(true));
}

test "a bar with tools and what else can be in it" {
    var t: Tools = undefined;
    try t.start();
    defer flitz.deinit();
    defer t.window.destroy();
    try t.window.show();
    // A field cannot be in the menu, and gets no focus while it has no room.
    const field: *flitz.Input = try .create(&t.bar.group, .{}, "&Size:");
    try t.width(120);
    const alt_s: flitz.platform.Incoming = .{ .key = .{ .key = .char('s'), .down = true, .modifiers = .{ .alt = true } } };
    try t.s.headless.post(t.window, alt_s);
    try app.check();
    try expect(!field.widget.isFocused());
    try t.choose(&.{.escape});
    const rows = t.rows;
    // One is destroyed while it has no room.
    t.buttons[4].widget.destroy();
    try app.check();
    try t.choose(&.{.escape});
    try expectEqual(rows - 1, t.rows);
    try t.width(700);
    // The label is beside it.
    try expect(t.buttons[3].widget.rect.right() + 20 < field.widget.rect.x);
    try t.s.headless.post(t.window, alt_s);
    try app.check();
    try expect(field.widget.isFocused());

    // From outside the tab key goes to the first button, and back from there to the arrow.
    const outside: *flitz.Button = try .create(&t.window.group, .{}, "Outside");
    try t.width(150);
    try t.s.headless.post(t.window, .focus_in);
    try app.check();
    try expect(outside.widget.takeFocus());
    try press(&t.s, t.window, .tab, "");
    try expect(t.buttons[0].widget.isFocused());
    try expect(outside.widget.takeFocus());
    try t.s.headless.post(t.window, .{ .key = .{ .key = .tab, .down = true, .modifiers = .{ .shift = true } } });
    try app.check();
    try expect(t.bar.more.widget().isFocused());

    // From right to left the arrow is at the left.
    app.right_to_left = true;
    defer app.right_to_left = false;
    t.bar.group.widget.relayout();
    try t.width(150);
    try expectEqual(t.bar.border, t.bar.more.widget().rect.x);
    try expectEqual(150 - t.bar.border, t.buttons[0].widget.rect.right());

    // An upright one.
    app.right_to_left = false;
    const upright: *flitz.ToolBar = try .create(&t.window.group, .{});
    upright.group.widget.side = .left;
    for (0..4) |_| _ = try flitz.Button.create(&upright.group, .{}, "Tool");
    upright.group.widget.resize(.init(0, 40, 60, 70));
    try upright.group.widget.layout();
    const all = upright.group.children.items;
    try expect(flitz.ToolBar.hasRoom(all[0]) and !flitz.ToolBar.hasRoom(all[3]));
    try expectEqual(70 - upright.border, all[4].rect.bottom());
    try expect(all[0].rect.bottom() <= all[4].rect.y);
}

test "a tool in the menu destroys the bar" {
    var t: Tools = undefined;
    try t.start();
    defer flitz.deinit();
    defer t.window.destroy();
    try t.window.show();
    try t.width(100);
    for (t.buttons) |b| b.widget.setCallback(destroyOther, &t.bar.group.widget);
    try t.choose(&.{ .down, .enter });
    try expectEqual(0, t.window.group.children.items.len);
}

test "a bar that tells something" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const bar: *flitz.MessageBar = try .create(&window.group, .{});
    const field: *flitz.Input = try .create(&window.group, .{}, "");
    field.columns = 60;
    try window.group.setLayout(flitz.layout.column(&.{ flitz.layout.fixed(bar), flitz.layout.fixed(field), flitz.layout.grow(flitz.layout.space) }), .{});
    const w = &bar.group.widget;
    calls = 0;
    w.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expect(!bar.isOpen());
    window.widget().resize(.init(0, 0, window.widget().rect.w, 200));
    try app.check();
    const before = window.widget().rect;
    try expect(field.widget.isFocused());

    // A long one does not change the window, and nothing takes the focus. All of it is in the tooltip.
    try bar.tell(.failure, "{s} & @more", .{@as([]const u8, "A long text that has no room in the window. A long text that has no room in the window. A long text that has no room in the window. A long text that has no room.")});
    try app.check();
    try expect(bar.isOpen());
    try expectEqual(before, window.widget().rect);
    try expect(field.widget.isFocused());
    try testing.expectEqualStrings(bar.text, w.tooltip);
    try expect(w.rect.bottom() < field.widget.rect.y);
    try bar.tell(.message, "Short", .{});
    try app.check();
    try testing.expectEqualStrings("", w.tooltip);
    try expectEqual(0, calls);

    // The buttons.
    try bar.open("Deleted", .{ .buttons = &.{ "&Undo", "&More" } });
    try app.check();
    const more = bar.buttons[1].widget.rect;
    try expect(bar.buttons[0].widget.rect.right() < more.x and more.right() < bar.close_button.widget.rect.x);
    try expect(!bar.buttons[2].widget.visible());
    try s.headless.click(window, w.rect.x + more.x + 5, w.rect.y + more.y + 5);
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(1, bar.chosen);
    try expect(!bar.isOpen());
    try expectEqual(before, window.widget().rect);

    // The letter of a button that is not there any more does nothing.
    try bar.open("Deleted", .{ .buttons = &.{"Undo"} });
    try s.headless.post(window, .{ .key = .{ .key = .char('m'), .down = true, .modifiers = .{ .alt = true } } });
    try app.check();
    try expect(bar.isOpen());
    try expectEqual(1, calls);

    // The tooltip of the old text goes away with it.
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    try bar.tell(.warning, "{s}", .{"One that is too long for this window. " ++ "One that is too long for this window. " ++ "One that is too long for this window. "});
    try app.check();
    try moveTo(&s, window, w.rect.x + 40, w.rect.y + 8);
    try testing.expectEqualStrings(bar.text, flitz.Tooltip.shown().?.widget().label);
    try bar.tell(.message, "Short", .{});
    try app.check();
    try expectEqual(null, flitz.Tooltip.shown());
    flitz.Tooltip.delay = saved;

    // The escape key, and then the focus goes back.
    try bar.open("Deleted", .{ .buttons = &.{"Undo"} });
    try app.check();
    try expect(bar.buttons[0].widget.takeFocus());
    // Another one while the focus is in it.
    try bar.open("Saved", .{});
    try expect(bar.close_button.widget.isFocused());
    try press(&s, window, .escape, "");
    try app.check();
    try expectEqual(2, calls);
    try expectEqual(null, bar.chosen);
    try expect(!bar.isOpen() and field.widget.isFocused());

    // It closes by itself, but not while the mouse is on it.
    try moveTo(&s, window, 5, 190);
    try bar.open("Saved", .{ .seconds = 0 });
    try app.check();
    try app.check();
    try expect(!bar.isOpen());
    try expectEqual(3, calls);
    try bar.open("Saved", .{});
    try app.check();
    try moveTo(&s, window, w.rect.x + 30, w.rect.y + 8);
    try expect(w.containsOptional(app.belowMouse()));
    try bar.open("Saved", .{ .seconds = 0 });
    try app.check();
    try app.check();
    try expect(bar.isOpen());
    bar.close();
    try expectEqual(3, calls);
    // Another one without a time stays.
    try moveTo(&s, window, 5, 190);
    try bar.open("Saved", .{ .seconds = 0 });
    try bar.open("Saved", .{});
    try app.check();
    try expect(bar.isOpen());

    // The callback may destroy it.
    w.setCallback(destroyOther, w);
    const close = bar.close_button.widget.rect;
    try s.headless.click(window, w.rect.x + close.x + 5, w.rect.y + close.y + 5);
    try app.check();
    try expectEqual(1, window.group.children.items.len);
}

test "the letters of a find bar that is not there" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(500, 200, "test");
    defer window.destroy();
    const editor: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 60, 500, 140), "");
    const bar: *flitz.FindBar = try .create(&window.group, .init(0, 0, 500, 60), editor);
    try editor.buffer.setText("one two one");
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const alt = struct {
        fn press(setup: *Setup, to: *flitz.Window, letter: u8) !void {
            try setup.headless.post(to, .{ .key = .{ .key = .char(letter), .down = true, .modifiers = .{ .alt = true } } });
            try app.check();
        }
    };
    try bar.field.setText("one");
    // Open for finding only, and closed.
    for (0..2) |i| {
        if (i == 0) try bar.open(false) else bar.close();
        try app.check();
        try alt.press(&s, window, 'a');
        try alt.press(&s, window, 'r');
        try expectEqual(11, editor.buffer.len());
    }
    try alt.press(&s, window, 'm');
    try expect(!bar.match_case.value());
    // They work when it is there.
    try bar.open(true);
    try app.check();
    try alt.press(&s, window, 'm');
    try expect(bar.match_case.value());
    try alt.press(&s, window, 'a');
    try expectEqual(5, editor.buffer.len());
}

test "a message that is too long keeps its beginning" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    defer app.right_to_left = false;
    const window: *flitz.Window = try .create(260, 40, "test");
    defer window.destroy();
    const bar: *flitz.MessageBar = try .create(&window.group, .init(0, 0, 260, 40));
    try window.show();
    const latin = "The beginning of a text that is too long for this " ++ "small window, and has ";
    const hebrew = "\u{5d0}\u{5d1}\u{5d2}\u{5d3} \u{5d4}\u{5d5}\u{5d6}\u{5d7} " ++ "\u{5d8}\u{5d9}\u{5db}\u{5dc} \u{5de}\u{5e0}\u{5e1}\u{5e2} " ++
        "\u{5d0}\u{5d1}\u{5d2}\u{5d3} \u{5d4}\u{5d5}\u{5d6}\u{5d7} " ++ "\u{5d8}\u{5d9}\u{5db}\u{5dc} \u{5de}\u{5e0}\u{5e1}\u{5e2} ";
    for ([_]bool{ false, true }) |right_to_left| {
        app.right_to_left = right_to_left;
        for ([_][]const u8{ latin, hebrew }) |start| {
            var seen: [3][]u32 = undefined;
            var n: usize = 0;
            defer for (seen[0..n]) |p| testing.allocator.free(p);
            // The last one has another beginning.
            for ([_][3][]const u8{ .{ "", start, "one end" }, .{ "", start, "quite another end here" }, .{ if (start.ptr == latin.ptr) "Not " else "\u{5ea}\u{5ea}\u{5ea} ", start, "one end" } }) |parts| {
                try bar.tell(.message, "{s}{s}{s}", .{ parts[0], parts[1], parts[2] });
                try app.check();
                try expect(0 < bar.group.widget.tooltip.len);
                seen[n] = try testing.allocator.dupe(u32, window.surface.pixels);
                n += 1;
            }
            try testing.expectEqualSlices(u32, seen[0], seen[1]);
            try expect(!std.mem.eql(u32, seen[0], seen[2]));
        }
    }
}

// Suggestions

const SuggestTest = struct {
    s: Setup,
    window: *flitz.Window,
    i: *flitz.Input,
    all: *flitz.Suggestions,

    const words = [_][]const u8{ "Berlin", "Bern", "Lisbon", "Oslo & @x", "Paris", "Bergen" };

    fn start(x: *SuggestTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 200, "test");
        x.i = try .create(&x.window.group, .init(10, 10, 150, 24), "");
        _ = try flitz.Button.create(&x.window.group, .init(200, 100, 80, 24), "Other");
        x.all = try .create(x.i, &words);
        calls = 0;
        x.i.widget.when = .{ .changed = true };
        x.i.widget.setCallback(countCall, null);
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.i.widget.takeFocus());
    }
    fn end(x: *SuggestTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn expectList(x: *SuggestTest, wanted: []const []const u8) !void {
        try expect(x.all.isOpen() and x.all.list.?.window.isShown());
        try expectEqual(wanted.len, x.all.texts.items.len);
        for (wanted, x.all.texts.items) |w, t| try expectText(w, t);
    }
    fn alt_down(x: *SuggestTest) !void {
        try x.s.headless.post(x.window, .{ .key = .{ .key = .down, .down = true, .modifiers = .{ .alt = true } } });
        try app.check();
    }
};

test "suggestions while typing" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    // Those that begin with it are first.
    try typeText(&x.s, x.window, "b");
    try x.expectList(&.{ "Berlin", "Bern", "Bergen", "Lisbon" });
    try expect(x.i.widget.isFocused());
    const list = &x.all.list.?.window;
    const r = list.widget().rect;
    try expectEqual(x.window.widget().rect.x + 10, r.x);
    try expectEqual(x.window.widget().rect.y + 34, r.y);
    try expect(150 <= r.w);
    try typeText(&x.s, x.window, "er");
    try x.expectList(&.{ "Berlin", "Bern", "Bergen" });
    try expect(list.widget().rect.h < r.h);
    try expectEqual(3, calls);

    // Enter belongs to the field until one is selected. The keys go around, with none between the ends.
    try press(&x.s, x.window, .enter, "");
    try expect(!x.all.isOpen());
    try expectText("ber", x.i.text());
    try x.alt_down();
    for ([_]?usize{ 0, 1, 2, null, 0 }) |wanted| {
        try press(&x.s, x.window, .down, "");
        try expectEqual(wanted, x.all.index);
    }
    for ([_]?usize{ null, 2, 1 }) |wanted| {
        try press(&x.s, x.window, .up, "");
        try expectEqual(wanted, x.all.index);
    }
    try press(&x.s, x.window, .enter, "");
    try expectText("Bern", x.i.text());
    try expect(!x.all.isOpen() and !list.isShown());
    try expectEqual(4, calls);
    // As if it was typed.
    try x.i.undo();
    try expect(!std.mem.eql(u8, "Bern", x.i.text()));

    // Only what is there already, and nothing at all.
    try x.i.setText("");
    try typeText(&x.s, x.window, "Paris");
    try expect(!x.all.isOpen());
    try typeText(&x.s, x.window, "x");
    try expect(!x.all.isOpen());
    try x.i.setText("o");
    try typeText(&x.s, x.window, "s");
    try x.expectList(&.{"Oslo & @x"});
    // Escape closes the list and leaves the text.
    try press(&x.s, x.window, .escape, "");
    try expect(!x.all.isOpen());
    try expectText("os", x.i.text());
    // All of the words are only for alt with the down key.
    try press(&x.s, x.window, .backspace, "");
    try press(&x.s, x.window, .backspace, "");
    try expect(!x.all.isOpen());
    try x.alt_down();
    try expectEqual(6, x.all.texts.items.len);
    x.all.most = 2;
    try x.alt_down();
    x.all.close();
    try x.alt_down();
    try x.expectList(&.{ "Berlin", "Bern" });
    // The tab key goes on.
    try press(&x.s, x.window, .tab, "");
    try expect(!x.all.isOpen() and !x.i.widget.isFocused());
}

test "suggestions without room do not cover the field" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    const field = x.i.widget.rect.moved(x.window.widget().rect.x, x.window.widget().rect.y);
    x.s.headless.screen_rect = .init(0, field.y - 5, 1000, field.h + 15);
    try typeText(&x.s, x.window, "ber");
    try expectEqual(field.bottom(), x.all.list.?.window.widget().rect.y);
}

test "suggestions and the mouse" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    try typeText(&x.s, x.window, "ber");
    const list = &x.all.list.?.window;
    const height = @divTrunc(list.widget().rect.h, 3);
    // It appeared below the mouse, which does not select anything.
    const at: flitz.platform.Incoming.Pointer = .{ .x = 20, .y = height + 5 };
    try x.s.headless.post(list, .{ .pointer_enter = at });
    try x.s.headless.post(list, .{ .pointer_move = at });
    try app.check();
    try expectEqual(null, x.all.index);
    try moveTo(&x.s, list, 22, height + 5);
    try expectEqual(1, x.all.index);
    try expect(x.i.widget.isFocused());
    try x.s.headless.click(list, 22, height + 5);
    try app.check();
    try expectText("Bern", x.i.text());
    try expect(!x.all.isOpen() and x.i.widget.isFocused());
    try expectEqual(4, calls);

    // What closes it. Not a move of the window to where it is.
    const Closes = enum { window_hidden, click, wheel, moved, menu, hidden, inactive, focus, text, left };
    for (std.enums.values(Closes)) |how| {
        try x.i.setText("");
        _ = x.i.widget.takeFocus();
        try typeText(&x.s, x.window, "ber");
        try x.expectList(&.{ "Berlin", "Bern", "Bergen" });
        const r = x.window.widget().rect;
        try x.s.headless.post(x.window, .{ .rect = r });
        try app.check();
        try expect(x.all.isOpen());
        switch (how) {
            .window_hidden => x.window.hide(),
            .click => try x.s.headless.click(x.window, 150, 180),
            .wheel => try x.s.headless.post(x.window, .{ .wheel = .{ .at = .{ .x = 150, .y = 180 }, .dx = 0, .dy = 1 } }),
            .moved => try x.s.headless.post(x.window, .{ .rect = r.moved(5, 0) }),
            .menu => app.endGrab(app.beginGrab(&x.i.widget, x.window.handle.?)),
            .hidden => x.i.widget.hide(),
            .inactive => x.i.widget.deactivate(),
            .focus => app.setFocus(null),
            .text => try x.i.setText("Be"),
            .left => try x.s.headless.post(x.window, .focus_out),
        }
        try app.check();
        try expect(!x.all.isOpen() and !list.isShown());
        x.i.widget.show();
        x.i.widget.activate();
        if (how == .window_hidden) try x.window.show();
        if (how == .left or how == .window_hidden) try x.s.headless.post(x.window, .focus_in);
        try app.check();
    }

    // In a dialog, and it follows the field.
    app.setModal(x.window.widget());
    _ = x.i.widget.takeFocus();
    try x.i.setText("");
    try typeText(&x.s, x.window, "ber");
    const before = list.widget().rect;
    x.i.widget.resize(x.i.widget.rect.moved(3, 30));
    try app.check();
    try expectEqual(before.moved(3, 30), list.widget().rect);
    try expectEqual(before.moved(3, 30), list.system_rect);
    try moveTo(&x.s, list, 22, 2 * height + 3);
    try moveTo(&x.s, list, 22, 2 * height + 5);
    try expectEqual(2, x.all.index);
    try x.s.headless.click(list, 22, 2 * height + 5);
    try app.check();
    try expectText("Bergen", x.i.text());
    app.setModal(null);

    // The callback destroys the field while its list has the mouse.
    _ = x.i.widget.takeFocus();
    try x.i.setText("");
    try typeText(&x.s, x.window, "ber");
    x.i.widget.setCallback(destroyOther, &x.i.widget);
    try x.s.headless.click(list, 22, 5);
    try app.check();
    try expectEqual(1, x.window.group.children.items.len);
    try expectEqual(1, app.windows.items.len);
}

fn suggestTwice(s: *flitz.Suggestions, typed: []const u8, _: ?*anyopaque) flitz.Widget.Error!void {
    var buffer: [20]u8 = undefined;
    try s.add(std.fmt.bufPrint(&buffer, "{s}{s}", .{ typed, typed }) catch return);
    try s.add(typed);
    try s.add(typed);
}

test "suggestions from a function, and where they are" {
    var x: SuggestTest = undefined;
    try x.start();
    defer x.end();
    // It takes the place of the other one.
    x.all = try .createFrom(x.i, suggestTwice, null);
    try typeText(&x.s, x.window, "ab");
    try x.expectList(&.{ "abab", "ab" });
    // What was chosen is not a reason for others, but the next letter is.
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("abab", x.i.text());
    try expect(!x.all.isOpen());
    try press(&x.s, x.window, .backspace, "");
    try expect(x.all.isOpen());
    try x.i.setText("a");
    try typeText(&x.s, x.window, "b");

    // Not for numbers only, and not for more than one line.
    x.i.accepts = .integer;
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("ab", x.i.text());
    x.i.accepts = .anything;
    x.i.kind = .multiline;
    try typeText(&x.s, x.window, "c");
    try expect(!x.all.isOpen());
    x.i.kind = .normal;

    // Without room below it is above the field.
    const screen = app.screen(0, 0);
    try x.s.headless.post(x.window, .{ .rect = .init(50, screen.bottom() - 50, 300, 200) });
    try app.check();
    try typeText(&x.s, x.window, "d");
    try expectEqual(screen.bottom() - 40, x.all.list.?.window.widget().rect.bottom());
    // From right to left it is at the right side of the field, and stays on the screen.
    app.right_to_left = true;
    defer app.right_to_left = false;
    try typeText(&x.s, x.window, "eeeeee");
    try expectEqual(50 + 160, x.all.list.?.window.widget().rect.right());
    x.all.destroy();
    try expectEqual(null, x.i.suggestions);
    try typeText(&x.s, x.window, "x");

    // In the field of a combo box.
    app.right_to_left = false;
    const box: *flitz.ComboBox = try .create(&x.window.group, .init(10, 40, 150, 24), "");
    try box.add("one");
    const more: *flitz.Suggestions = try .create(box.input, &SuggestTest.words);
    try expect(box.input.widget.takeFocus());
    try typeText(&x.s, x.window, "par");
    try expect(more.isOpen());
    try press(&x.s, x.window, .down, "");
    try press(&x.s, x.window, .enter, "");
    try expectText("Paris", box.text());
}

test "a progress bar that is busy" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(120, 140, "test");
    defer window.destroy();
    const p: *flitz.ProgressBar = try .create(.horizontal, &window.group, .init(0, 0, 104, 20), "");
    const upright: *flitz.ProgressBar = try .create(.vertical, &window.group, .init(0, 30, 20, 104), "");
    const size = try p.widget.measure();
    p.setBusy(true);
    upright.setBusy(true);
    try expectEqual(size, try p.widget.measure());
    try window.show();
    const blue = flitz.Color.blue.pixel();
    var places: [2]usize = undefined;
    for (&places) |*place| {
        try app.check();
        var first: ?usize = null;
        var n: usize = 0;
        var n_upright: usize = 0;
        for (2..102) |at| {
            if (window.surface.at(@intCast(at), 10) == blue) {
                first = first orelse at;
                n += 1;
            }
            if (window.surface.at(10, @intCast(30 + at)) == blue) n_upright += 1;
        }
        try expectEqual(30, n);
        try expectEqual(30, n_upright);
        place.* = first.?;
        // A quarter of the way there and back.
        const until = app.now() + 600 * std.time.ns_per_ms;
        while (app.now() < until) try app.wait(0.05);
    }
    // It starts at the beginning.
    try expect(places[0] < places[1]);
    // Nothing wakes the program while it cannot be seen.
    p.widget.hide();
    upright.widget.hide();
    for (0..3) |_| try app.wait(0.04);
    try expect(!p.is_waiting and !upright.is_waiting);
    p.widget.show();
    try app.check();
    try expect(p.is_waiting);
    p.setValue(50);
    p.setBusy(false);
    try app.check();
    try expectEqual(blue, window.surface.at(20, 10));
    try expect(!p.is_waiting);
}

const SystemDialogTest = struct {
    s: Setup,
    window: *flitz.Window,
    button: *flitz.Button,
    answer: ?flitz.platform.FileAnswer = null,
    /// What was asked, copied.
    question: ?flitz.platform.FileQuestion = null,
    seen: u32 = 0,

    fn run(data: ?*anyopaque) void {
        const t: *@This() = @ptrCast(@alignCast(data.?));
        t.seen += 1;
        t.question = t.s.headless.file_question.?.*;
        const a = t.answer orelse return app.exitModal();
        flitz.FileChooser.answer(a);
        // Only the first one counts.
        flitz.FileChooser.answer(.canceled);
    }
    fn ask(t: *@This(), options: flitz.FileChooser.Options, a: ?flitz.platform.FileAnswer) !?flitz.FileChooser.Result {
        t.answer = a;
        try app.addTimeout(0, .{ .function = run, .data = t });
        const result = try flitz.FileChooser.ask("Files", options);
        try expectEqual(null, t.s.headless.file_question);
        try expectEqual(null, app.modal());
        return result;
    }
};

test "the dialog of the system for files" {
    const Chooser = flitz.FileChooser;
    var t: SystemDialogTest = .{ .s = undefined, .window = undefined, .button = undefined };
    try t.s.start();
    defer flitz.deinit();
    t.window = try .create(200, 100, "test");
    defer t.window.destroy();
    _ = try flitz.Button.create(&t.window.group, .init(10, 10, 80, 25), "One");
    t.button = try .create(&t.window.group, .init(10, 40, 80, 25), "Two");
    t.button.widget.setCallback(countCall, null);
    try t.window.show();
    try t.s.headless.post(t.window, .focus_in);
    try app.check();
    app.setFocus(&t.button.widget);
    t.s.headless.has_file_dialog = true;
    Chooser.use_system = true;
    defer Chooser.use_system = false;

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const here = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(here);
    const paths = [_][]const u8{ try std.fs.path.join(testing.allocator, &.{ here, "a.png" }), "/b.png" };
    defer testing.allocator.free(paths[0]);
    const filters = [_]Chooser.Filter{ .{ .label = "Pictures", .pattern = "*.{png,jpg}" }, .{ .label = "Zig", .pattern = "*.zig" } };

    const chosen = (try t.ask(.{ .kind = .open_many, .directory = here, .filters = &filters, .filter = 9 }, .{ .chosen = .{ .paths = &paths, .filter = 1 } })).?;
    defer chosen.deinit();
    try expectEqual(2, chosen.paths.len);
    try testing.expectEqualStrings(paths[0], chosen.path());
    try testing.expectEqualStrings("/b.png", chosen.paths[1]);
    try expectEqual(1, chosen.filter);
    try expectEqual(t.window.handle, t.question.?.parent);
    try expectEqual(2, t.question.?.filter);
    // The keyboard is back where it was.
    try expectEqual(&t.button.widget, app.focus());

    // Without a directory it begins where the last file was. A system that does not tell the filter has that of the start.
    const again = (try t.ask(.{ .filters = &filters }, .{ .chosen = .{ .paths = paths[0..1] } })).?;
    defer again.deinit();
    try expectEqual(0, again.filter);

    try expectEqual(null, try t.ask(.{ .kind = .save, .name = "dir/x.txt" }, .canceled));
    try expectEqual(null, try t.ask(.{}, .{ .chosen = .{ .paths = &.{} } }));
    // As when a timeout ends it.
    try expectEqual(null, try t.ask(.{}, null));
    try expectEqual(5, t.seen);
}

const AskedTest = struct {
    s: *Setup,
    window: *flitz.Window,
    wants: []const u8,
    kind: enum { question, input, second, own },
    fn run(data: ?*anyopaque) void {
        const t: *@This() = @ptrCast(@alignCast(data.?));
        t.look() catch |err| std.debug.panic("{}", .{err});
    }
    fn look(t: *@This()) !void {
        const Chooser = flitz.FileChooser;
        const q = t.s.headless.file_question.?;
        switch (t.kind) {
            .question => {
                try testing.expectEqualStrings(t.wants, q.directory);
                try testing.expectEqualStrings("x.txt", q.name);
                try testing.expectEqualStrings("Files", q.title);
                // All files alone are nothing to choose from.
                try expectEqual(0, q.filters.len);
                Chooser.answer(.canceled);
            },
            .input => {
                // The windows are drawn, but get nothing.
                try t.s.headless.click(t.window, 20, 50);
                try t.s.headless.post(t.window, .{ .key = .{ .key = .escape, .down = true } });
                try t.s.headless.post(t.window, .close);
                try app.check();
                try expectEqual(0, calls);
                try expect(t.window.isShown());
                // Nor does the escape key end it.
                try expect(!app.exitingModal());
                try expect(app.modal() != null);
                Chooser.answer(.canceled);
            },
            .second => {
                // Another one meanwhile is that of flitz.
                try app.addTimeout(0, .{ .function = closeOwn });
                try expectEqual(null, try Chooser.ask("Second", .{}));
                try expectEqual(q, t.s.headless.file_question.?);
                Chooser.answer(.canceled);
            },
            .own => {
                try app.addTimeout(0, .{ .function = closeOwn });
                Chooser.answer(.failed);
            },
        }
    }
    fn closeOwn(_: ?*anyopaque) void {
        calls += 1;
        const own = app.modal().?.topWindow().?;
        if (!own.isShown()) std.debug.panic("not the own chooser", .{});
        own.hide();
    }
};

test "while the system asks for files" {
    const Chooser = flitz.FileChooser;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 40, 80, 25), "Push");
    button.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    s.headless.has_file_dialog = true;
    Chooser.use_system = true;
    defer Chooser.use_system = false;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const here = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(here);

    calls = 0;
    var t: AskedTest = .{ .s = &s, .window = window, .wants = here, .kind = .question };
    const callback: app.Callback = .{ .function = AskedTest.run, .data = &t };
    try app.addTimeout(0, callback);
    try expectEqual(null, try Chooser.ask("Files", .{ .kind = .save, .directory = here, .name = "dir/x.txt" }));
    // One that is not there is not passed on.
    const file = try std.fs.path.join(testing.allocator, &.{ here, "x.txt" });
    defer testing.allocator.free(file);
    const last = (try answerWith(file)).?;
    last.deinit();
    try app.addTimeout(0, callback);
    try expectEqual(null, try Chooser.ask("Files", .{ .kind = .save, .directory = "/not/there", .name = "x.txt" }));

    t.kind = .input;
    try app.addTimeout(0, callback);
    try expectEqual(null, try Chooser.ask("Files", .{}));
    try s.headless.click(window, 20, 50);
    try app.check();
    try expectEqual(1, calls);

    // If it turns out that there is none the own chooser opens.
    for ([_]@TypeOf(t.kind){ .second, .own }) |kind| {
        calls = 0;
        t.kind = kind;
        try app.addTimeout(0, callback);
        try expectEqual(null, try Chooser.ask("Files", .{}));
        try expectEqual(1, calls);
    }
    calls = 0;
    s.headless.has_file_dialog = false;
    try app.addTimeout(0, .{ .function = AskedTest.closeOwn });
    try expectEqual(null, try Chooser.ask("Files", .{}));
    try expectEqual(1, calls);
}

var answer_path: []const u8 = "";
fn answerPath(_: ?*anyopaque) void {
    flitz.FileChooser.answer(.{ .chosen = .{ .paths = &.{answer_path} } });
}
fn answerWith(path: []const u8) !?flitz.FileChooser.Result {
    answer_path = path;
    try app.addTimeout(0, .{ .function = answerPath });
    return flitz.FileChooser.ask("Files", .{});
}

/// The only fonts for what the usual ones lack.
fn useFallback(d: *const FontDir, names: []const []const u8) !void {
    app.fonts.fallback.deinit();
    app.fonts.fallback = .{ .gpa = testing.allocator, .io = testing.io, .sorted = true };
    for (names) |name| {
        const path = try d.file(name);
        defer testing.allocator.free(path);
        try app.fonts.fallback.add(path);
    }
    app.fonts.forgetGlyphs();
}

const emoji_fonts = .{ "emoji_colr.ttf", "emoji_cbdt.ttf", "emoji_sbix.ttf" };

fn putEmoji(d: *FontDir) !void {
    inline for (emoji_fonts) |name| try d.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = @embedFile("testdata/" ++ name) });
}

/// If any pixel has this color.
fn hasColor(surface: *const flitz.Surface, color: u32) bool {
    return std.mem.indexOfScalar(u32, surface.pixels, color) != null;
}

test "emoji in colors" {
    var d: FontDir = try .init();
    defer d.deinit();
    try putEmoji(&d);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    inline for (emoji_fonts, .{ 0x00ff00, 0x00ff00, 0x00ff00 }) |name, color| {
        try useFallback(&d, &.{name});
        var surface: flitz.Surface = .{};
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, 100, 30);
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        c.size = 16;
        c.color = .rgb(255, 255, 255);
        const Case = struct { []const u8, bool };
        for ([_]Case{
            .{ "\u{1f468}\u{200d}\u{1f469}", true },
            // Shown like letters: a heart, as it is no picture by itself, and one that has to be text.
            .{ "\u{2764}", false },
            .{ "\u{1f600}\u{fe0e}", false },
        }) |case| {
            @memset(surface.pixels, 0);
            try c.drawText(case[0], 0, 20);
            try expectEqual(case[1], hasColor(&surface, color));
            for (surface.pixels) |p| if (!case[1]) try expectEqual(p & 0xff, p >> 16);
        }
        // No other font has this one. Better in colors than a box.
        @memset(surface.pixels, 0);
        try c.drawText("\u{1f468}\u{fe0e}", 0, 20);
        try expectEqual(comptime std.mem.eql(u8, name, "emoji_colr.ttf"), hasColor(&surface, 0xff0000));
        // As wide as the font says, and no wider because of the characters that are not seen.
        try expectEqual(16, try app.fonts.width(.helvetica, 16, "\u{1f468}\u{200d}\u{1f469}"));
        try expectEqual(16, try app.fonts.width(.helvetica, 16, "\u{1f600}"));
        // Where it is cut off, and paler for something inactive.
        @memset(surface.pixels, 0);
        c.flags.inactive_r = true;
        try c.pushClip(.init(0, 0, 14, 30));
        try c.drawText("\u{1f468}\u{200d}\u{1f469}", 0, 20);
        c.popClip();
        try expectEqual(0x008000, surface.at(12, 15));
        try expectEqual(0, surface.at(14, 15));
    }
    // Text in its own color, also after another.
    try useFallback(&d, &.{"emoji_colr.ttf"});
    for ([_]flitz.Color{ .rgb(0, 0, 0), .rgb(1, 2, 250), .rgb(0, 200, 7), .rgb(1, 2, 250) }) |ink| {
        var surface: flitz.Surface = .{};
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, 30, 30);
        @memset(surface.pixels, 0xffffff);
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        c.size = 16;
        c.color = ink;
        try c.drawText("\u{1f608}", 0, 20);
        try expectEqual(ink.pixel(), surface.at(1, 18));
    }
}

test "a font with colors that a program chose" {
    var d: FontDir = try .init();
    defer d.deinit();
    try putEmoji(&d);
    var headless: flitz.Headless = undefined;
    try d.start(&headless);
    defer flitz.deinit();
    const own = (try app.fonts.get("emoji_colr")).?;
    _ = try app.fonts.width(own, 16, "a");
    // It does not need the others.
    try useFallback(&d, &.{});
    const p = (try app.fonts.pieceAt(own, "\u{1f600}", 0)).?;
    try expect(0 < (try app.fonts.pieceBitmap(p.face, 16, p.glyphs[0].glyph, 0, 0)).pixels.len);
    // Not from anywhere else, and then it is text.
    try expectEqual(null, try app.fonts.pieceAt(.helvetica, "\u{1f600}", 0));
}

test "moving over emoji and deleting them" {
    var d: FontDir = try .init();
    defer d.deinit();
    try putEmoji(&d);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const couple = "\u{1f468}\u{200d}\u{1f469}";
    const text = "a" ++ couple ++ "\u{1f1e9}\u{1f1ea}b";
    const places = [_]usize{ 0, 1, 12, 20, 21 };
    // Without a font for them the parts are shown, and each goes by itself.
    for ([_]bool{ true, false }) |has_font| {
        try useFallback(&d, if (has_font) &.{"emoji_colr.ttf"} else &.{});
        const window: *flitz.Window = try .create(300, 100, "test");
        defer window.destroy();
        const input: *flitz.Input = try .create(&window.group, .init(0, 0, 300, 25), "");
        const editor: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 30, 300, 70), "");
        try window.show();
        try s.headless.post(window, .focus_in);
        inline for (.{ input, editor }) |w| {
            try w.setText(text);
            const widget = if (@TypeOf(w) == *flitz.Input) &input.widget else &editor.group.widget;
            _ = widget.takeFocus();
            w.select(0, 0);
            try app.check();
            if (has_font) {
                for (places[1..]) |at| {
                    try press(&s, window, .right, "");
                    try expectEqual(at, w.cursor);
                }
                for (1..places.len) |n| {
                    try press(&s, window, .left, "");
                    try expectEqual(places[places.len - 1 - n], w.cursor);
                }
            }
            // From behind the flag, and from in front of the couple.
            w.select(20, 20);
            try press(&s, window, .backspace, "");
            w.select(1, 1);
            try press(&s, window, .delete, "");
            const left = if (@TypeOf(w) == *flitz.Input) w.buffer.items else w.text();
            try expectText(if (has_font) "ab" else "a\u{200d}\u{1f469}\u{1f1e9}b", left);
        }
    }
}

test "emoji in a terminal" {
    var d: FontDir = try .init();
    defer d.deinit();
    try putEmoji(&d);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try useFallback(&d, &.{"emoji_cbdt.ttf"});
    const window, const a = try ansiWindow(300, 120);
    defer window.destroy();
    const before = a.x;
    try a.print("\u{1f600}");
    try expectEqual(before + a.widget.style.get(.text_size), a.x);
    try expectEqual(a.x - before, try a.textWidth("\u{1f600}"));
    try expect(hasColor(&a.picture, 0x00ff00) or hasColor(&a.picture, 0x0000ff));
}

/// Of a family called Shaping.
fn putShaping(d: *FontDir, sub_path: []const u8, style: u2) !void {
    const data = try testing.allocator.dupe(u8, @embedFile("testdata/shaping.ttf"));
    defer testing.allocator.free(data);
    for (0..std.mem.readInt(u16, data[4..6], .big)) |i| {
        const record = data[12 + 16 * i ..][0..16];
        const table = data[std.mem.readInt(u32, record[8..12], .big)..][0..std.mem.readInt(u32, record[12..16], .big)];
        if (std.mem.eql(u8, record[0..4], "head")) std.mem.writeInt(u16, table[44..46], style, .big);
        if (std.mem.eql(u8, record[0..4], "OS/2")) std.mem.writeInt(u16, table[62..64], 0, .big);
    }
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = sub_path, .data = data });
}

test "bold and italic letters from fallback fonts" {
    var d: FontDir = try .init();
    defer d.deinit();
    // The names of the files say nothing about the styles.
    try d.put("a.otf", "Outline Beta", 0, false, 300);
    try d.put("b.otf", "Outline Beta", 1, false, 400);
    try d.put("c.otf", "Outline Beta", 2, false, 500);
    try d.put("d.otf", "Outline Beta", 3, false, 600);
    try d.put("e.otf", "Outline Gama", 1, false, 700);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    // Only if the usual fonts have these styles themselves.
    const f = &app.fonts;
    if (f.paths[1] == null or f.paths[2] == null or f.paths[3] == null) return error.SkipZigTest;
    const width = struct {
        fn of(font: flitz.Font) !f32 {
            return app.fonts.width(font, 1000, "\u{10fff1}");
        }
    }.of;
    const regular: flitz.Font = .helvetica;
    // The one that is asked first, with a snowman that Liberation does not have.
    const snowman = try f.find(regular, 0x2603);
    const has_bold = for (f.fallback.sources.items) |source| {
        if (std.mem.eql(u8, std.fs.path.basename(source.path), "DejaVuSans-Bold.ttf")) break true;
    } else false;
    if (has_bold and f.faces[12] != null and snowman.face == &f.faces[12].?.font) {
        const thick = try f.find(regular.bold(), 0x2603);
        try expect(thick.face != snowman.face and thick.glyph != 0);
    }
    const Case = struct { []const []const u8, [4]f32 };
    for ([_]Case{
        .{ &.{ "a.otf", "b.otf", "c.otf", "d.otf" }, .{ 300, 400, 500, 600 } },
        // Those that are missing are not made up, and another family does not do.
        .{ &.{ "a.otf", "e.otf" }, .{ 300, 300, 300, 300 } },
        .{ &.{ "a.otf", "b.otf", "e.otf" }, .{ 300, 400, 300, 400 } },
        .{ &.{ "a.otf", "c.otf" }, .{ 300, 300, 500, 500 } },
        // The only one that there is.
        .{ &.{"b.otf"}, .{ 400, 400, 400, 400 } },
    }) |case| {
        try useFallback(&d, case[0]);
        // Twice, as it is remembered.
        for (0..2) |_| for (case[1], [_]flitz.Font{ regular, regular.bold(), regular.italic(), regular.bold().italic() }) |wanted, font|
            try expectEqual(wanted, try width(font));
    }

    // A bold one that lacks the character, or shows nothing for it, or is broken.
    const good = @embedFile("testdata/outline.otf");
    try d.put("x.otf", "Outline Beta", 1, false, 400);
    const path = try d.file("x.otf");
    defer testing.allocator.free(path);
    const data = try std.Io.Dir.cwd().readFileAlloc(testing.io, path, testing.allocator, .unlimited);
    defer testing.allocator.free(data);
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "x.otf", .data = data[0 .. good.len * 9 / 10] });
    try useFallback(&d, &.{ "a.otf", "x.otf" });
    try expectEqual(300, try width(regular.bold()));
    const first = std.mem.indexOf(u8, data, "\x00\x10\xff\xf0\x00\x10\xff\xf2").?;
    data[first + 7] = 0xf0;
    for ([_]bool{ false, true }) |is_blank| {
        // From the one that has nothing to show.
        if (is_blank) data[first + 12 ..][0..8].* = "\x00\x10\xff\xf1\x00\x10\xff\xf1".*;
        try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "x.otf", .data = data });
        try useFallback(&d, &.{ "a.otf", "x.otf" });
        try expectEqual(300, try width(regular.bold()));
        // It is used for others.
        try expect((try f.find(regular, 0x10fff0)).face != (try f.find(regular.bold(), 0x10fff0)).face);
    }
    try putShaping(&d, "g.ttf", 0);
    try putShaping(&d, "h.ttf", 1);
    try useFallback(&d, &.{ "a.otf", "g.ttf", "h.ttf" });

    // Letters that change with their neighbors.
    const text = "\u{915}\u{94d}\u{937}";
    const piece = (try f.pieceAt(regular, text, 0)).?;
    const thick = (try f.pieceAt(regular.bold(), text, 0)).?;
    if (f.numbered(piece.face).glyphIndex(0x915) != f.numbered(thick.face).glyphIndex(0x915)) return error.TestUnexpectedResult;
    try expect(piece.face != thick.face);
    try expectEqual(piece.face, (try f.pieceAt(regular.italic(), text, 0)).?.face);
    try expect(0 < (try f.pieceBitmap(thick.face, 50, thick.glyphs[0].glyph, 0, 0)).width);

    // What is drawn is as wide as what was measured, and is the bold one.
    try useFallback(&d, &.{ "a.otf", "b.otf" });
    try expect((try f.glyphBitmap(regular, 50, 0x10fff1, 0, 0)).width == (try f.glyphBitmap(regular.bold(), 50, 0x10fff1, 0, 0)).width);
    try expect((try f.find(regular, 0x10fff1)).face != (try f.find(regular.bold(), 0x10fff1)).face);
}

test "switch" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const b: *flitz.Button = try .createSwitch(&window.group, .init(10, 10, 150, 24), "&Light");
    b.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try app.check();
    const check: *flitz.Button = try .createCheck(&window.group, .init(10, 50, 150, 24), "&Light");
    try expect((try check.widget.measure()).w < (try b.widget.measure()).w);
    try expectEqual((try check.widget.measure()).h, (try b.widget.measure()).h);
    check.widget.destroy();

    // Where the knob is, not only the color, says if it is on.
    const selection = b.widget.style.get(.selection_color);
    const left: flitz.Rectangle = .init(14, 12, 10, 20);
    const right: flitz.Rectangle = .init(28, 12, 10, 20);
    try expectEqual(0, pixelsOf(window, left.merge(right), selection));
    const paper = b.widget.style.get(.color);
    try expect(pixelsOf(window, left, paper) < pixelsOf(window, right, paper));
    try s.headless.click(window, 20, 20);
    try app.check();
    try expect(b.value());
    try expectEqual(1, calls);
    try expect(pixelsOf(window, right, selection) < pixelsOf(window, left, selection));
    app.right_to_left = true;
    defer app.right_to_left = false;
    window.widget().redraw();
    try app.check();
    // At the other end of it, with the knob at the left.
    try expectEqual(0, pixelsOf(window, left, selection));
    const far: flitz.Rectangle = .init(133, 12, 10, 20);
    try expect(pixelsOf(window, far, selection) < pixelsOf(window, far.moved(13, 0), selection));
    try hold(&s, window, .char('l'), .{ .alt = true });
    try expect(!b.value());
    try expectEqual(2, calls);
    _ = b.widget.takeFocus();
    try press(&s, window, .space, " ");
    try expect(b.value());
}

var other_calls: u32 = 0;
fn countOther(_: *flitz.Widget, _: ?*anyopaque) void {
    other_calls += 1;
}
fn destroySplit(_: *flitz.Widget, data: ?*anyopaque) void {
    const b: *flitz.SplitButton = @ptrCast(@alignCast(data.?));
    b.group.widget.destroy();
}

test "button with a menu" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const b: *flitz.SplitButton = try .create(&window.group, .init(50, 10, 120, 24), "&Save");
    b.group.widget.setCallback(countCall, null);
    calls = 0;
    other_calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    const arrow = &b.menu.group.widget;
    try expectEqual(b.button.widget.rect.right(), arrow.rect.x);
    try expectEqual(120, arrow.rect.right());
    // Nothing is in the menu.
    try s.headless.click(window, 160, 20);
    try app.check();
    try expectEqual(0, calls);
    _ = try b.menu.add("Save a &copy", null, .{ .function = countOther });
    _ = try b.menu.add("&Remove", null, .{ .function = destroySplit, .data = b });
    try s.headless.click(window, 60, 20);
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(0, other_calls);
    // The menu is below all of it.
    try s.headless.click(window, 160, 20);
    try s.headless.click(window, 60, 34 + 9);
    try app.check();
    try expectEqual(1, calls);
    try expectEqual(1, other_calls);
    // The keys: one stop for both of them.
    try expect(b.group.widget.takeFocus() and b.button.widget.isFocused());
    try s.headless.post(window, .{ .key = .{ .key = .down, .down = true } });
    try press(&s, window, .enter, "");
    try expectEqual(2, other_calls);
    try press(&s, window, .space, " ");
    try expectEqual(2, calls);
    try hold(&s, window, .char('s'), .{ .alt = true });
    try expectEqual(3, calls);
    // Higher than it has to be, and from right to left.
    const width = arrow.rect.w;
    b.group.widget.resize(.init(50, 10, 120, 60));
    app.right_to_left = true;
    defer app.right_to_left = false;
    try app.check();
    try expectEqual(width, arrow.rect.w);
    try expectEqual(0, arrow.rect.x);
    // What is in the menu may destroy it.
    try s.headless.click(window, 60, 40);
    try s.headless.click(window, 150, 70 + 27);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
    try expectEqual(3, calls);
    const second: *flitz.SplitButton = try .create(&window.group, .init(50, 10, 120, 24), "Save");
    second.group.widget.setCallback(destroySplit, second);
    try app.check();
    try s.headless.click(window, 160, 20);
    try app.check();
    try expectEqual(0, window.group.children.items.len);
}

/// Each pixel says where it is.
fn placesPicture(width: u32, height: u32) !flitz.image.Image {
    const rgba = try app.gpa.alloc(u8, 4 * width * height);
    for (0..width * height) |i| rgba[4 * i ..][0..4].* = .{ @truncate(i % width), @truncate(i / width), 77, 255 };
    return .{ .width = width, .height = height, .rgba = rgba };
}
/// The place of the picture that is at a place of the widget.
fn placeIn(v: *const flitz.PictureView, x: i32, y: i32) [2]f64 {
    const a = &v.area;
    const i = v.image().?;
    const left = @max(0, @divFloor(a.view.w - @as(i32, @intFromFloat(@round(@as(f64, @floatFromInt(i.width)) * v.zoom))), 2));
    const top = @max(0, @divFloor(a.view.h - @as(i32, @intFromFloat(@round(@as(f64, @floatFromInt(i.height)) * v.zoom))), 2));
    return .{ @as(f64, @floatFromInt(x - a.view.x - left + a.x)) / v.zoom, @as(f64, @floatFromInt(y - a.view.y - top + a.y)) / v.zoom };
}
fn zoomWheel(s: *Setup, window: *flitz.Window, x: i32, y: i32, dy: f32) !void {
    try s.headless.post(window, .{ .wheel = .{ .at = .{ .x = x, .y = y, .modifiers = .{ .ctrl = true } }, .dx = 0, .dy = dy } });
    try app.check();
}
fn destroyView(_: *flitz.Widget, data: ?*anyopaque) void {
    const v: *flitz.PictureView = @ptrCast(@alignCast(data.?));
    v.group.widget.destroy();
}

test "looking at a picture" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
    v.group.widget.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Nothing is there yet.
    try zoomWheel(&s, window, 50, 30, -1);
    try press(&s, window, .char('+'), "+");
    v.setImage(try placesPicture(200, 100));
    try app.check();
    try expectEqual(0, calls);
    const a = &v.area;
    const across = &a.horizontal_bar.slider.widget;
    try expectEqual(flitz.Rectangle.init(2, 2, 100, 60), a.view);
    try expectEqual(0.5, v.zoom);
    try expect(!across.visible());
    // In the middle, with what is behind it above and below.
    const back = flitz.PictureView.default_style.get(.color).pixel();
    try expectEqual(back, window.surface.at(50, 6));
    try expect(window.surface.at(50, 7) != back and window.surface.at(50, 56) != back);
    try expectEqual(back, window.surface.at(50, 57));
    // Without a size of its own it is as large as the picture, or as default_view.
    try expectEqual(flitz.Widget.Size{ .w = 204, .h = 104 }, try v.group.widget.measure());
    v.group.widget.resize(.init(0, 0, 54, 64));
    try app.check();
    try expectEqual(0.25, v.zoom);
    v.group.widget.resize(.init(0, 0, 104, 64));
    try app.check();

    // The wheel, at a place that stays where it is. It stops at 1 on the way.
    var here = placeIn(v, 30, 25);
    for ([_]f64{ 0.625, 0.78125, 0.9765625, 1, 1.25 }, 1..) |zoom, n| {
        try zoomWheel(&s, window, 30, 25, -1);
        try expectEqual(n, calls);
        try testing.expectApproxEqAbs(zoom, v.zoom, 1e-9);
        const now = placeIn(v, 30, 25);
        // What fits is in the middle instead.
        if (a.view.w < a.content.w) try testing.expectApproxEqAbs(here[0], now[0], 1.7);
    }
    try expect(!v.fits and across.visible());
    try v.setZoom(8);
    try app.check();
    try expectEqual(5, calls);
    // Now the pixels are blocks.
    for ([_][2]i32{ .{ 10, 10 }, .{ 30, 25 }, .{ 77, 40 } }) |at| {
        here = placeIn(v, at[0], at[1]);
        const color: flitz.Color = .rgb(@intFromFloat(here[0]), @intFromFloat(here[1]), 77);
        try expectEqual(color.pixel(), window.surface.at(@intCast(at[0]), @intCast(at[1])));
    }
    here = placeIn(v, 77, 40);
    try zoomWheel(&s, window, 77, 40, -2);
    try expectEqual(12.5, v.zoom);
    const now = placeIn(v, 77, 40);
    for (here, now) |before, after| try testing.expectApproxEqAbs(before, after, 0.05);
    // Without ctrl it scrolls, and dragging moves it.
    const top = a.y;
    try wheel(&s, window, 50, 30, 1);
    try expect(top < a.y);
    here = placeIn(v, 60, 30);
    app.current.is_click = false;
    try mouse(&s, window, 60, 30, true);
    try expectEqual(.move, v.group.widget.cursor.?);
    try moveTo(&s, window, 41, 38);
    try expectEqual(here, placeIn(v, 41, 38));
    try mouse(&s, window, 41, 38, false);
    try expectEqual(null, v.group.widget.cursor);
    // No further than its edge.
    app.current.is_click = false;
    try mouse(&s, window, 10, 10, true);
    try moveTo(&s, window, 30000, 30000);
    try mouse(&s, window, 30000, 30000, false);
    try expectEqual(.{ 0, 0 }, .{ a.x, a.y });

    // A double click shows all of it, and another one its own size.
    calls = 0;
    try single(&s, window, 40, 30, .{});
    try expectEqual(0, calls);
    try s.headless.click(window, 40, 30);
    try app.check();
    try expect(v.fits and v.zoom == 0.5 and calls == 1);
    here = placeIn(v, 40, 30);
    try single(&s, window, 40, 30, .{});
    try s.headless.click(window, 40, 30);
    try app.check();
    try expect(!v.fits and v.zoom == 1 and calls == 2);
    try expectEqual(here, placeIn(v, 40, 30));
    // The keys.
    const other: *flitz.Button = try .create(&window.group, .init(120, 0, 60, 30), "Other");
    try app.check();
    try expect(v.group.widget.takeFocus());
    try press(&s, window, .end, "");
    try expectEqual(a.content.h - a.view.h, a.y);
    try press(&s, window, .home, "");
    try expectEqual(0, a.y);
    const x = a.x;
    try press(&s, window, .right, "");
    try expect(x < a.x);
    try press(&s, window, .char('-'), "-");
    try expectEqual(0.8, v.zoom);
    try press(&s, window, .keypad_add, "+");
    try press(&s, window, .char('+'), "+");
    try expectEqual(1.25, v.zoom);
    try press(&s, window, .char('1'), "1");
    try expectEqual(1, v.zoom);
    try press(&s, window, .char('0'), "0");
    try expect(v.fits and v.zoom == 0.5 and calls == 7);
    try press(&s, window, .char('0'), "0");
    try expectEqual(7, calls);
    // There is nothing to scroll, so it moves the focus.
    try press(&s, window, .right, "");
    try expect(other.widget.isFocused());

    // The limits.
    for ([_]f64{ 1e300, std.math.inf(f64) }) |zoom| {
        try v.setZoom(zoom);
        try app.check();
        try expectEqual(32, v.zoom);
    }
    for ([_]f64{ 0, -3, 1e-300 }) |zoom| {
        try v.setZoom(zoom);
        try app.check();
        try expectEqual(1.0 / 32.0, v.zoom);
    }
    v.setImage(try placesPicture(5000, 1));
    v.most_zoom = 1e9;
    try v.setZoom(1e9);
    try app.check();
    try v.setZoom(std.math.nan(f64));
    try app.check();
    try expectEqual(1, v.zoom);
    v.setImage(.{ .width = 0, .height = 0, .rgba = &.{} });
    try app.check();
    v.clear();
    try app.check();
    try testing.expectError(error.UnknownFormat, v.setBytes("nothing"));
    // This may destroy it.
    v.setImage(try placesPicture(20, 20));
    v.group.widget.setCallback(destroyView, v);
    try app.check();
    try zoomWheel(&s, window, 50, 30, -1);
    try expectEqual(1, window.group.children.items.len);
}

test "the pixels of a picture on a screen with more of them" {
    for ([_]f32{ 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(104, 64, "test");
        defer window.destroy();
        const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
        v.setImage(try placesPicture(200, 100));
        try window.show();
        try v.setZoom(4);
        v.area.scrollTo(37, 21);
        try app.check();
        // The middle of each block. Its edges may be rounded to either side.
        for (0..14) |j| for (0..24) |i| {
            const x = 4 * @as(i32, @intCast(i + 10)) + 2 - v.area.x + 2;
            const y = 4 * @as(i32, @intCast(j + 6)) + 2 - v.area.y + 2;
            if (v.area.view.right() - 2 <= x or v.area.view.bottom() - 2 <= y) continue;
            const color: flitz.Color = .rgb(@intCast(i + 10), @intCast(j + 6), 77);
            try expectEqual(color.pixel(), window.surface.at(@intFromFloat(@as(f32, @floatFromInt(x)) * scale), @intFromFloat(@as(f32, @floatFromInt(y)) * scale)));
        };
    }
}

test "a picture much smaller than it is, and one that moves" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(104, 104, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 104), "");
    // Every eighth line is white, and all lines count.
    const side = 800;
    const rgba = try app.gpa.alloc(u8, 4 * side * side);
    for (0..side * side) |i| rgba[4 * i ..][0..4].* = if (i / side % 8 == 3) .{ 255, 255, 255, 255 } else .{ 0, 0, 0, 255 };
    v.setImage(.{ .width = side, .height = side, .rgba = rgba });
    try window.show();
    try app.check();
    try expectEqual(0.125, v.zoom);
    for ([_]u32{ 2, 50, 101 }) |y| for ([_]u32{ 2, 50, 101 }) |x| try expectEqual(0x202020, window.surface.at(x, y) & 0xffffff);
    try expectEqual(3, v.reduced.?.level);
    // Scrolling does not do that again.
    try v.setZoom(0.25);
    try app.check();
    const kept = v.reduced.?.image.rgba.ptr;
    v.area.scrollBy(20, 20);
    try app.check();
    try expectEqual(kept, v.reduced.?.image.rgba.ptr);
    // What is transparent has no color.
    const glass = try app.gpa.alloc(u8, 4 * side * side);
    for (0..side * side) |i| glass[4 * i ..][0..4].* = if (i % 2 == 0) .{ 255, 255, 255, 255 } else .{ 0, 0, 0, 0 };
    v.setImage(.{ .width = side, .height = side, .rgba = glass });
    v.fit();
    try app.check();
    const behind: u32 = flitz.PictureView.default_style.get(.color).pixel() & 0xff;
    try testing.expectApproxEqAbs(@as(f32, @floatFromInt(255 + behind)) / 2, @as(f32, @floatFromInt(window.surface.at(50, 50) & 0xff)), 1.5);

    try v.setBytes(@embedFile("testdata/moving.gif"));
    try app.check();
    // Also from a copy with less pixels.
    for ([_]f64{ 1, 0.5 }) |zoom| {
        try v.setZoom(zoom);
        try app.check();
        try expectEqual(zoom != 1, v.reduced != null);
        const first = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(first);
        var left: usize = 200;
        while (std.mem.eql(u32, first, window.surface.pixels)) : (left -= 1) {
            try expect(0 < left);
            _ = try app.wait(0.02);
        }
    }
    // Not while it is hidden.
    v.group.widget.hide();
    _ = try app.wait(0.3);
    const shown = try testing.allocator.dupe(u8, v.image().?.rgba);
    defer testing.allocator.free(shown);
    for (0..20) |_| {
        _ = try app.wait(0.05);
        try testing.expectEqualSlices(u8, shown, v.image().?.rgba);
    }
}

test "a picture that gets its size before the window is seen" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .{}, "");
    v.setImage(try placesPicture(200, 100));
    try v.setZoom(2);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(v)}), .{});
    try window.show();
    try app.check();
    try expect(v.zoom == 2 and !v.fits);
    try expectEqual(flitz.Widget.Size{ .w = 400, .h = 200 }, v.area.content);
    try expect(100 < v.area.view.w and 0 <= v.area.x and v.area.x <= 400 - v.area.view.w and 0 <= v.area.y and v.area.y <= 200 - v.area.view.h);
    // Known at once.
    v.fit();
    try expect(v.fits and v.zoom <= 1);
    const zoom = v.zoom;
    try app.check();
    try expectEqual(zoom, v.zoom);
    // Dragging gives back the cursor that the program has set.
    try v.setZoom(8);
    v.group.widget.setCursor(.cross);
    try app.check();
    app.current.is_click = false;
    try mouse(&s, window, 60, 30, true);
    try expectEqual(.move, v.group.widget.cursor.?);
    try mouse(&s, window, 60, 30, false);
    try expectEqual(.cross, v.group.widget.cursor.?);
}

fn destroyBar(_: *flitz.Widget, data: ?*anyopaque) void {
    const b: *flitz.ChoiceBar = @ptrCast(@alignCast(data.?));
    b.group.widget.destroy();
}

/// Items for an IconView. The pictures have the color of their number.
const Things = struct {
    count: usize,
    asked: usize = 0,
    named: usize = 0,
    /// Gives no pictures at first.
    is_slow: bool = false,
    side: u32 = 8,
    first: usize = 0,
    names: []const []const u8 = &.{},
    drags: usize = 0,
    rgba: [4 * 64 * 64]u8 = undefined,

    fn source(t: *Things) flitz.IconView.Source {
        return .{ .context = t, .vtable = &.{ .count = number, .item = item, .picture = picture } };
    }
    fn number(context: *anyopaque) usize {
        const t: *Things = @ptrCast(@alignCast(context));
        return t.count;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const t: *Things = @ptrCast(@alignCast(context));
        t.named += 1;
        std.debug.assert(i < t.count);
        return .{ .name = if (i < t.names.len) t.names[i] else "Thing" };
    }
    fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const t: *Things = @ptrCast(@alignCast(context));
        t.asked += 1;
        return if (t.is_slow) null else t.imageOf(i + t.first);
    }
    fn imageOf(t: *Things, i: usize) flitz.image.Image {
        const n = 4 * t.side * t.side;
        for (0..n / 4) |k| t.rgba[4 * k ..][0..4].* = colorOf(i);
        return .{ .width = t.side, .height = t.side, .rgba = t.rgba[0..n] };
    }
    fn colorOf(i: usize) [4]u8 {
        return .{ @intCast(i % 200), @intCast(i / 200 % 200), 99, 255 };
    }
    fn pixelOf(i: usize) u32 {
        const c = colorOf(i);
        return flitz.Color.rgb(c[0], c[1], c[2]).pixel();
    }
    fn startDrag(context: *anyopaque, v: *flitz.IconView) app.Error!bool {
        const t: *Things = @ptrCast(@alignCast(context));
        t.drags += 1;
        const text = try v.selectedText(testing.allocator);
        defer testing.allocator.free(text);
        try app.startDrag(&v.group.widget, text);
        return true;
    }
};

/// The middle of an item in the window. The view is at its top left.
fn middleOf(v: *const flitz.IconView, item: usize) [2]i32 {
    const r = v.onScreen(v.plateOf(item));
    return .{ v.group.widget.rect.x + r.centerX(), v.group.widget.rect.y + r.centerY() };
}
fn expectSelected(v: *const flitz.IconView, wanted: []const usize) !void {
    var n: usize = 0;
    var it = v.nextSelected(0);
    while (it) |i| : (it = v.nextSelected(i + 1)) {
        try expect(n < wanted.len);
        try expectEqual(wanted[n], i);
        n += 1;
    }
    try expectEqual(wanted.len, n);
}

test "pictures with names in as many columns as fit" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 200, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 200), "");
        const w = &v.group.widget;
        v.picture_size = 30;
        v.name_length = 6;
        var things: Things = .{ .count = 11 };
        try v.setSource(things.source());
        try window.show();
        try app.check();
        const cell = v.sizes.cell();
        const frame = w.rect.w - v.area.view.w;
        // Every width, also those where the scrollbar takes the room for a column.
        var both = [2]bool{ false, false };
        for (1..11) |count| {
            things.count = count;
            try v.itemsChanged();
            for (0..3 * @as(usize, @intCast(cell.w))) |more| {
                const width = cell.w + @as(i32, @intCast(more));
                const high = 2 * cell.h;
                w.resize(.init(0, 0, width + frame, high + frame));
                try app.check();
                const fits = struct {
                    fn columns(room: i32, one: i32) usize {
                        return @intCast(@max(1, @divTrunc(room, one)));
                    }
                }.columns;
                const wide = fits(width, cell.w);
                const has_bar = 2 * wide < count;
                both[@intFromBool(has_bar)] = true;
                try expectEqual(has_bar, v.area.vertical_bar.slider.widget.visible());
                try expectEqual(if (has_bar) fits(width - flitz.Scrollbar.thickness, cell.w) else wide, v.columns);
                try expect(!w.layout_damage.any());
                // No two in the same place, all inside, and found where they are.
                for (0..count) |i| {
                    const r = v.plateOf(i);
                    if (v.plateOf(0).w <= v.area.view.w) try expect(0 <= r.x and r.right() <= v.area.view.w);
                    if (i % v.columns != 0) {
                        const before = v.plateOf(i - 1);
                        try expect(before.y == r.y and if (rtl) r.right() < before.x else before.right() < r.x);
                    }
                    const seen = v.onScreen(r);
                    for ([_][2]i32{ .{ seen.x, seen.y }, .{ seen.right() - 1, seen.bottom() - 1 } }) |p| {
                        if (v.area.view.contains(p[0], p[1])) try expectEqual(i, v.itemAt(p[0], p[1]).?);
                    }
                    try expect(v.itemAt(seen.x - 1, seen.y) != i and v.itemAt(seen.x, seen.bottom()) != i);
                }
            }
        }
        try expect(both[0] and both[1]);
    }
}

test "choosing pictures with the mouse and the keys" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(300, 260, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
        const w = &v.group.widget;
        v.picture_size = 30;
        v.name_length = 6;
        v.multiple = true;
        var things: Things = .{ .count = 1000 };
        try v.setSource(things.source());
        calls = 0;
        w.setCallback(countCall, null);
        w.when.enter_key = true;
        try window.show();
        try s.headless.post(window, .focus_in);
        try expect(w.takeFocus());
        try app.check();
        const n = v.columns;
        try expect(4 <= n and n < 8);
        const onward: flitz.event.Key = if (rtl) .left else .right;
        const back: flitz.event.Key = if (rtl) .right else .left;
        // The first key goes to the first one.
        for ([_]struct { flitz.event.Key, usize }{ .{ .down, 0 }, .{ onward, 1 }, .{ .down, n + 1 }, .{ back, n }, .{ back, n - 1 }, .{ .up, n - 1 }, .{ .end, 999 }, .{ .down, 999 }, .{ onward, 999 }, .{ .home, 0 }, .{ back, 0 } }) |k| {
            try press(&s, window, k[0], "");
            try app.check();
            try expectEqual(k[1], v.current.?);
            try expectSelected(v, &.{k[1]});
            const r = v.onScreen(v.plateOf(k[1]));
            try expect(v.area.view.contains(r.x, r.y) and v.area.view.contains(r.right() - 1, r.bottom() - 1));
        }
        // Only when something changes.
        try expectEqual(7, calls);
        try press(&s, window, .page_down, "");
        try expect(n <= v.current.? and v.current.? % n == 0);
        try press(&s, window, .page_up, "");
        try expectEqual(0, v.current.?);
        // A row that is not full.
        _ = v.selectOnly(999 / n * n - 1);
        try press(&s, window, .down, "");
        try expectEqual(999, v.current.?);
        _ = v.selectOnly(0);
        v.show(0);
        try app.check();
        // With shift all between them in reading order, with ctrl one more.
        try hold(&s, window, .down, .{ .shift = true });
        try expectEqual(n + 1, v.selection.count());
        try expect(v.isSelected(n) and !v.isSelected(n + 1));
        try single(&s, window, middleOf(v, 2)[0], middleOf(v, 2)[1], .{});
        try expectSelected(v, &.{2});
        try hold(&s, window, onward, .{ .ctrl = true });
        try expectSelected(v, &.{2});
        try hold(&s, window, .char(' '), .{ .ctrl = true });
        try expectSelected(v, &.{ 2, 3 });
        try press(&s, window, .char(' '), " ");
        try expectSelected(v, &.{2});
        try hold(&s, window, .char('a'), .{ .ctrl = true });
        try expectEqual(1000, v.selection.count());
        try hold(&s, window, .char('a'), .{ .ctrl = true, .shift = true });
        try expectSelected(v, &.{});
        // Between them.
        try single(&s, window, middleOf(v, 1)[0], middleOf(v, 1)[1], .{});
        const gap = v.onScreen(v.plateOf(0));
        try single(&s, window, gap.centerX(), gap.y - 1, .{});
        try expectSelected(v, &.{});
        try expectEqual(null, v.current);
        // Twice.
        calls = 0;
        const p = middleOf(v, 3);
        app.current.is_click = false;
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expect(calls == 1 and v.reason == .selected);
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expect(calls == 2 and v.reason == .activated and v.current == 3);
        try press(&s, window, .enter, "\r");
        try expect(calls == 3 and v.reason == .activated);
    }
}

test "a rectangle around pictures" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
    const w = &v.group.widget;
    v.picture_size = 30;
    v.name_length = 6;
    v.multiple = true;
    var things: Things = .{ .count = 200 };
    try v.setSource(things.source());
    calls = 0;
    w.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(w.takeFocus());
    try app.check();
    const n = v.columns;
    const first = v.onScreen(v.plateOf(0));
    const last = middleOf(v, n + 1);
    _ = v.setSelected(1, true);
    _ = v.setSelected(n + 3, true);
    app.current.is_click = false;
    try mouse(&s, window, first.x, first.y - 1, true);
    try expectSelected(v, &.{});
    try moveTo(&s, window, last[0], last[1]);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try expectEqual(n + 1, v.current.?);
    // Smaller again.
    try moveTo(&s, window, first.right() - 1, first.bottom() - 1);
    try expectSelected(v, &.{0});
    try expectEqual(3, calls);
    try mouse(&s, window, first.right() - 1, first.bottom() - 1, false);
    try expect(v.push == .nothing);
    // Escape brings back what was there, and ctrl changes each that is in it.
    _ = v.setSelected(n + 3, true);
    const button: flitz.event.Modifiers = .{ .ctrl = true };
    for ([_]bool{ true, false }) |escape| {
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = first.x, .y = first.y - 1, .modifiers = button }, .button = .left, .down = true, .time_ms = 0 } });
        try app.check();
        try moveTo(&s, window, last[0], last[1]);
        try expectSelected(v, &.{ 1, n, n + 1, n + 3 });
        if (escape) {
            try press(&s, window, .escape, "");
            try expectSelected(v, &.{ 0, n + 3 });
            try moveTo(&s, window, last[0], last[1] + 1);
        }
        try mouse(&s, window, last[0], last[1], false);
        if (escape) try expectSelected(v, &.{ 0, n + 3 });
    }
    try expectSelected(v, &.{ 1, n, n + 1, n + 3 });
    // At the edge it scrolls, and what was passed stays selected.
    try mouse(&s, window, first.x, first.y - 1, true);
    try moveTo(&s, window, last[0], 258);
    var left: usize = 200;
    while (v.area.y < 2 * v.sizes.cell().h) : (left -= 1) {
        try expect(0 < left);
        _ = try app.wait(0.02);
    }
    try expect(v.isSelected(0) and v.isSelected(5 * n + 1) and !v.isSelected(2));
    // Other items end it.
    try v.itemsInserted(0, 1);
    try expect(v.push == .nothing and v.isSelected(1) and !v.isSelected(0));
    try mouse(&s, window, last[0], 258, false);
    // From an item, if there is nothing to drag.
    v.area.scrollTo(0, 0);
    try app.check();
    const one = middleOf(v, 0);
    try mouse(&s, window, one[0], one[1], true);
    try moveTo(&s, window, last[0], last[1]);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try mouse(&s, window, last[0], last[1], false);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    // The same again changes nothing.
    calls = 0;
    try mouse(&s, window, one[0], one[1], true);
    try moveTo(&s, window, last[0], last[1]);
    try mouse(&s, window, last[0], last[1], false);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try expectEqual(0, calls);
    // Else the selected ones are dragged together.
    v.dragging = .{ .context = &things, .start = Things.startDrag };
    try mouse(&s, window, one[0], one[1], true);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try moveTo(&s, window, last[0], last[1]);
    try expectEqual(1, things.drags);
    try expectSelected(v, &.{ 0, 1, n, n + 1 });
    try mouse(&s, window, last[0], last[1], false);
    // A click only leaves one.
    try single(&s, window, one[0], one[1], .{});
    try expectSelected(v, &.{0});
}

test "pictures are asked for when they are seen" {
    for ([_]f32{ 1, 1.25, 1.5, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(300, 260, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
        v.picture_size = 30;
        v.name_length = 6;
        v.multiple = true;
        var things: Things = .{ .count = 1_000_000, .side = 60 };
        try v.setSource(things.source());
        try window.show();
        try app.check();
        const Shown = struct {
            fn check(view: *flitz.IconView, win: *flitz.Window, by: f32, first: usize) !void {
                try app.check();
                const start = @as(usize, @intCast(@divTrunc(view.area.y, view.sizes.cell().h))) * view.columns;
                for (start..start + 2 * view.columns) |i| {
                    const r = view.onScreen(view.plateOf(i));
                    const y = r.y + view.sizes.pad + 15;
                    if (y < view.area.view.y or view.area.view.bottom() <= y) continue;
                    try expectEqual(Things.pixelOf(i + first), win.surface.at(@intFromFloat(@as(f32, @floatFromInt(r.centerX())) * by), @intFromFloat(@as(f32, @floatFromInt(y)) * by)));
                }
            }
        };
        try Shown.check(v, window, scale, 0);
        const in_view = things.asked;
        try expect(v.columns * 3 <= in_view and in_view <= v.columns * 6);
        try expect(things.named <= 2 * in_view);
        // Kept, though something else changes.
        _ = v.setSelected(2, true);
        try Shown.check(v, window, scale, 0);
        try expectEqual(in_view, things.asked);
        // With new numbers.
        things.first = 0;
        try v.itemsRemoved(1, 2);
        things.count -= 2;
        try app.check();
        try expectSelected(v, &.{});
        try expectEqual(in_view + 2, things.asked);
        for (1..v.columns) |i| {
            const r = v.onScreen(v.plateOf(i));
            try expectEqual(Things.pixelOf(i + 2), window.surface.at(@intFromFloat(@as(f32, @floatFromInt(r.centerX())) * scale), @intFromFloat(@as(f32, @floatFromInt(r.y + v.sizes.pad + 15)) * scale)));
        }
        try v.itemsChanged();
        try Shown.check(v, window, scale, 0);
        // Far away and back. It does not keep them all.
        for (0..40) |i| {
            v.show(i * 24_000);
            try Shown.check(v, window, scale, 0);
        }
        try expect(v.pictures.count() < 8 * in_view);
        v.show(0);
        const before = things.asked;
        try Shown.check(v, window, scale, 0);
        try expectEqual(before + in_view, things.asked);
        v.show(999_997);
        try app.check();
        try expectEqual(999_998, v.count);
        try expect(v.itemAt(v.onScreen(v.plateOf(999_997)).x, v.onScreen(v.plateOf(999_997)).y) == 999_997);
        // Later.
        things.is_slow = true;
        v.show(0);
        try v.itemsChanged();
        try app.check();
        try v.setPicture(3, things.imageOf(77));
        // Nobody sees it.
        try v.setPicture(500_000, things.imageOf(78));
        try app.check();
        try expect(!v.pictures.contains(500_000));
        const r = v.onScreen(v.plateOf(3));
        try expectEqual(Things.pixelOf(77), window.surface.at(@intFromFloat(@as(f32, @floatFromInt(r.centerX())) * scale), @intFromFloat(@as(f32, @floatFromInt(r.y + v.sizes.pad + 15)) * scale)));
    }
}

test "names that are cut where they end" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    for ([_][]const u8{ "Something that is long", "\u{5d0}\u{5d1}\u{5d2} \u{5d3}\u{5d4}\u{5d5} \u{5d6}\u{5d7}\u{5d8} \u{5d9}\u{5da}\u{5db}" }, [_]bool{ false, true }) |text, rtl| {
        for ([_]flitz.Flags{ .{ .align_left = true }, .{ .align_right = true }, .{} }) |sides| for (30..70) |room_width| {
            var drawn: [2]flitz.Surface = .{ .{}, .{} };
            defer for (&drawn) |*d| d.deinit(testing.allocator);
            var x: i32 = 0;
            var width: i32 = 0;
            var dots: i32 = 0;
            for (&drawn, 0..) |*d, i| {
                try d.resize(testing.allocator, 600, 30);
                @memset(d.pixels, 0xffffff);
                var c: flitz.Canvas = .init(testing.allocator, d, &app.fonts);
                defer c.deinit();
                c.color = .black;
                if (i == 0) {
                    const room: i32 = @intCast(room_width);
                    dots = @intFromFloat(@ceil(try c.textWidth("\u{2026}")));
                    // One letter after the other.
                    var end: usize = 1;
                    while (end < text.len) : (end += 1) {
                        if (text[end] & 0xc0 == 0x80) continue;
                        const w: i32 = @intFromFloat(@ceil(try c.textWidth(text[0..end])));
                        if (room - dots < w) break;
                        width = w;
                    }
                    try expect(0 < width);
                    const free = room - width - dots;
                    x = 300 + if (sides.align_left) 0 else if (sides.align_right) free else @divFloor(free, 2);
                    try flitz.label.drawCut(&c, text, .init(300, 0, room, 30), sides);
                } else {
                    // All of it, with its start at the same place.
                    try flitz.label.drawText(&c, text, if (rtl) .init(0, 0, x + dots + width, 30) else .init(x, 0, 600, 30), .{ .align_left = !rtl, .align_right = rtl });
                }
            }
            var used: usize = 0;
            const start = if (rtl) x + dots else x;
            const dots_x = if (rtl) x else x + width;
            for (0..30) |y| for (0..600) |at| {
                const px: i32 = @intCast(at);
                const got = drawn[0].at(@intCast(at), @intCast(y)) & 0xffffff;
                // The pixel beside the dots can have a part of the next letter in the other one.
                if (px == if (rtl) start else start + width - 1) {
                    try expect(got == 0xffffff or got == drawn[1].at(@intCast(at), @intCast(y)) & 0xffffff);
                } else if (start <= px and px < start + width) {
                    try expectEqual(drawn[1].at(@intCast(at), @intCast(y)) & 0xffffff, got);
                } else if (got != 0xffffff) {
                    try expect(dots_x <= px and px < dots_x + dots);
                    used += 1;
                }
            };
            try expect(0 < used);
        };
    }
    // No room, not even for the dots.
    var surface: flitz.Surface = .{};
    defer surface.deinit(testing.allocator);
    try surface.resize(testing.allocator, 20, 20);
    var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
    defer c.deinit();
    for ([_][]const u8{ "a", "\u{5d0}", "\xff\x80\x80", "\x80" }) |text| for (0..3) |room| try flitz.label.drawCut(&c, text, .init(0, 0, @intCast(room), 20), .{});
}

test "one picture with a name at a time" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .{}, "");
    const w = &v.group.widget;
    v.picture_size = 30;
    v.name_length = 6;
    var things: Things = .{ .count = 100 };
    try v.setSource(things.source());
    calls = 0;
    w.setCallback(countCall, null);
    // Before it has a size.
    try expect(v.selectOnly(90));
    v.show(90);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(v)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(w.takeFocus());
    try app.check();
    const there = middleOf(v, 90);
    try expect(v.itemAt(there[0] - w.rect.x, there[1] - w.rect.y) == 90 and calls == 0);
    const n = v.columns;
    for ([_]struct { flitz.event.Key, usize }{ .{ .home, 0 }, .{ .down, n }, .{ .right, n + 1 }, .{ .left, n }, .{ .up, 0 } }) |k| {
        for ([_]bool{ false, true }) |with_ctrl| {
            _ = v.selectOnly(if (k[0] == .home) 50 else if (k[0] == .down) 0 else if (k[0] == .right) n else if (k[0] == .left) n + 1 else n);
            try hold(&s, window, k[0], .{ .ctrl = with_ctrl });
            try expectEqual(k[1], v.current.?);
            try expectSelected(v, &.{k[1]});
        }
    }
    // There is nothing to change with space or ctrl+A.
    try press(&s, window, .char(' '), " ");
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectSelected(v, &.{0});
    calls = 0;
    const p = middleOf(v, 2);
    try single(&s, window, p[0], p[1], .{ .ctrl = true });
    try expect(v.current == 2 and calls == 1);
    // Along with the mouse, over gaps too.
    const q = middleOf(v, n + 1);
    app.current.is_click = false;
    try mouse(&s, window, middleOf(v, 0)[0], middleOf(v, 0)[1], true);
    try moveTo(&s, window, q[0], q[1]);
    try expectSelected(v, &.{n + 1});
    const gap = v.onScreen(v.plateOf(0));
    try moveTo(&s, window, w.rect.x + gap.centerX(), w.rect.y + gap.y - 1);
    try expectSelected(v, &.{n + 1});
    try expect(v.push == .select);
    try mouse(&s, window, w.rect.x + gap.centerX(), w.rect.y + gap.y - 1, false);
    try expectEqual(3, calls);
    try single(&s, window, w.rect.x + gap.centerX(), w.rect.y + gap.y - 1, .{});
    try expect(v.current == null and v.push == .nothing and calls == 4);
    app.current.is_click = false;
    for ([_]flitz.IconView.Reason{ .selected, .activated }) |reason| {
        try s.headless.click(window, p[0], p[1]);
        try app.check();
        try expectEqual(reason, v.reason);
    }
    const text = try v.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try testing.expectEqualStrings("Thing\n", text);
    // With the item the selection is gone.
    things.count = 99;
    try v.itemsRemoved(0, 1);
    try expectEqual(1, v.current.?);
    things.count = 98;
    try v.itemsRemoved(1, 1);
    try expectEqual(null, v.current);
    // Only when the mouse button goes up.
    w.when = .{ .release = true };
    calls = 0;
    app.current.is_click = false;
    try mouse(&s, window, p[0], p[1], true);
    try expectEqual(0, calls);
    try mouse(&s, window, p[0], p[1], false);
    try expectEqual(1, calls);
}

test "what an item with a name can look like" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 260), "");
    v.picture_size = 30;
    v.name_length = 6;
    const Fancy = struct {
        fn fillSquare(_: *const flitz.Symbol, c: *flitz.Canvas, r: flitz.Rectangle) flitz.Canvas.Error!void {
            c.fillRect(r);
        }
        fn count(_: *anyopaque) usize {
            return 40;
        }
        fn item(_: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
            return switch (i) {
                0 => .{ .name = "A long name with a hint", .symbol = &.{ .vtable = &.{ .draw = fillSquare } }, .color = .rgb(1, 2, 3), .text_color = .rgb(250, 9, 9), .tooltip = "hint" },
                1 => .{ .name = "A long name without one" },
                else => .{},
            };
        }
    };
    var nothing: u8 = 0;
    try v.setSource(.{ .context = &nothing, .vtable = &.{ .count = Fancy.count, .item = Fancy.item } });
    try window.show();
    try app.check();
    const r = v.onScreen(v.plateOf(0));
    try expectEqual(flitz.Color.rgb(1, 2, 3).pixel(), window.surface.at(@intCast(r.x), @intCast(r.y)));
    var red: usize = 0;
    for (@intCast(r.bottom() - v.sizes.line - v.sizes.pad)..@intCast(r.bottom())) |y| for (@intCast(r.x)..@intCast(r.right())) |x| {
        if (150 < (window.surface.at(@intCast(x), @intCast(y)) >> 16) & 0xff) red += 1;
    };
    try expect(5 < red);
    // The symbol fills its square.
    const middle = window.surface.at(@intCast(r.centerX()), @intCast(r.y + v.sizes.pad + 15));
    try expectEqual(flitz.Color.rgb(250, 9, 9).pixel(), middle);
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    const high = v.sizes.plate.h;
    for ([_]bool{ true, false }) |names| {
        v.names = names;
        v.group.widget.relayout();
        try app.check();
        for ([_][]const u8{ "hint", if (names) "A long name without one" else "", "" }, 0..) |wanted, i| {
            const p = middleOf(v, i);
            try expectEqual(i, v.itemAt(p[0], p[1]).?);
            try moveTo(&s, window, p[0], p[1]);
            try testing.expectEqualStrings(wanted, tipText() orelse "");
        }
    }
    try expect(v.sizes.plate.h < high and v.sizes.plate.w == v.sizes.plate.h);
}

test "pictures with names that come and go" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 260, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 400, 260), "");
    const w = &v.group.widget;
    v.picture_size = 30;
    v.name_length = 6;
    v.multiple = true;
    const names = [_][]const u8{ "Apple", "Apricot", "Banana", "blueberry", "Blackberry pie with cream", "Cherry", "a b" };
    var things: Things = .{ .count = names.len, .names = &names };
    try v.setSource(things.source());
    try window.show();
    try s.headless.post(window, .focus_in);
    try expect(w.takeFocus());
    // Typing. The same letter again goes on.
    for ([_]struct { flitz.event.Key, []const u8, usize }{ .{ .char('b'), "b", 2 }, .{ .char('b'), "b", 3 }, .{ .char('b'), "b", 4 }, .{ .char('b'), "b", 2 } }) |k| {
        try press(&s, window, k[0], k[1]);
        try expectEqual(k[2], v.current.?);
    }
    v.typed_at -= 2 * std.time.ns_per_s;
    for ([_]struct { flitz.event.Key, []const u8, usize }{ .{ .char('b'), "b", 3 }, .{ .char('l'), "l", 3 }, .{ .char('a'), "a", 4 }, .{ .char('x'), "x", 4 } }) |k| {
        try press(&s, window, k[0], k[1]);
        try expectEqual(k[2], v.current.?);
    }
    v.typed_at -= 2 * std.time.ns_per_s;
    for ([_][]const u8{ "a", " ", "b" }) |text| try press(&s, window, .char(text[0]), text);
    try expectSelected(v, &.{6});
    const text = try v.selectedText(testing.allocator);
    defer testing.allocator.free(text);
    try testing.expectEqualStrings("a b\n", text);
    // Numbers after inserting and removing, as with a list.
    things.names = &.{};
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    var model: std.ArrayList(bool) = .empty;
    defer model.deinit(testing.allocator);
    try model.appendNTimes(testing.allocator, false, names.len);
    _ = v.selectOnly(null);
    for (0..500) |_| {
        const at = random.uintAtMost(usize, model.items.len);
        const n = random.uintLessThan(usize, 9);
        if (random.boolean()) {
            for (0..n) |_| try model.insert(testing.allocator, at, false);
            things.count = model.items.len;
            try v.itemsInserted(at, n);
        } else {
            const gone = @min(n, model.items.len - at);
            try model.replaceRange(testing.allocator, at, gone, &.{});
            things.count = model.items.len;
            try v.itemsRemoved(at, n);
        }
        if (0 < model.items.len) {
            const i = random.uintLessThan(usize, model.items.len);
            model.items[i] = !model.items[i];
            try expect(v.setSelected(i, model.items[i]));
            v.setCurrent(i);
        }
        try app.check();
        for (model.items, 0..) |on, i| try expectEqual(on, v.isSelected(i));
        try expectEqual(model.items.len, v.count);
    }
    // The same one stays in view while the size changes, and comes back to its place.
    things.count = 500;
    try v.itemsChanged();
    _ = v.selectOnly(null);
    try app.check();
    v.area.scrollTo(0, 20 * v.sizes.cell().h);
    try app.check();
    const top = 20 * v.columns;
    const y = v.area.y;
    var width: i32 = 400;
    while (100 < width) : (width -= 7) {
        w.resize(.init(0, 0, width, 260));
        try app.check();
        try expectEqual(v.plateOf(top).y, v.area.y + @divTrunc(v.sizes.gap, 2));
    }
    w.resize(.init(0, 0, 400, 260));
    try app.check();
    try expectEqual(y, v.area.y);
    // A name that is too long is there as a tooltip.
    things.names = &names;
    try v.itemsChanged();
    v.area.scrollTo(0, 0);
    try app.check();
    const saved = flitz.Tooltip.delay;
    defer flitz.Tooltip.delay = saved;
    flitz.Tooltip.delay = 0;
    for ([_]usize{ 4, 0 }) |i| {
        const p = middleOf(v, i);
        try moveTo(&s, window, p[0], p[1]);
        try testing.expectEqualStrings(if (i == 4) names[4] else "", tipText() orelse "");
    }
}

test "one of several buttons" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 100, "test");
    defer window.destroy();
    const before: *flitz.Button = try .create(&window.group, .init(0, 60, 50, 24), "Before");
    const b: *flitz.ChoiceBar = try .create(&window.group, .init(50, 10, 200, 24), "Show:");
    const after: *flitz.Button = try .create(&window.group, .init(300, 60, 50, 24), "After");
    b.group.widget.setCallback(countCall, null);
    calls = 0;
    // It may be empty.
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(null, b.value());
    const first = try b.add("&Day");
    const week = try b.add("&Week");
    const month = try b.add("A &month");
    try app.check();
    try expectEqual(null, b.value());
    // All are as wide as the widest needs, and leave nothing over.
    const widest = (try month.widget.measure()).w;
    try expectEqual(3 * widest, (try b.group.widget.measure()).w);
    try expectEqual(.{ 0, 66, 133, 200 }, .{ first.widget.rect.x, week.widget.rect.x, month.widget.rect.x, month.widget.rect.right() });
    try s.headless.click(window, 50 + 80, 20);
    try app.check();
    try expect(b.value() == 1 and calls == 1);
    // The same again.
    try s.headless.click(window, 50 + 80, 20);
    try app.check();
    try expect(b.value() == 1 and calls == 1);
    b.choose(0);
    try expect(b.value() == 0 and calls == 1 and !week.widget.flags.state);
    try hold(&s, window, .char('m'), .{ .alt = true });
    try expect(b.value() == 2 and calls == 2);
    // One stop for the tab key, at the one that is chosen.
    try expect(before.widget.takeFocus());
    try press(&s, window, .tab, "");
    try expect(month.widget.isFocused());
    try press(&s, window, .tab, "");
    try expect(after.widget.isFocused());
    try hold(&s, window, .tab, .{ .shift = true });
    try expect(month.widget.isFocused());
    // The arrow keys choose, and stay in there.
    try press(&s, window, .right, "");
    try expect(month.widget.isFocused() and calls == 2);
    week.widget.deactivate();
    try press(&s, window, .left, "");
    try expect(first.widget.isFocused() and b.value() == 0 and calls == 3);
    try press(&s, window, .left, "");
    try expect(first.widget.isFocused() and calls == 3);
    week.widget.activate();
    // From right to left.
    app.right_to_left = true;
    b.group.widget.relayout();
    try app.check();
    try expectEqual(200, first.widget.rect.right());
    try press(&s, window, .left, "");
    app.right_to_left = false;
    try expect(week.widget.isFocused() and b.value() == 1 and calls == 4);
    b.group.widget.relayout();
    // The focus goes along with a click, and with what the program chooses.
    try app.check();
    try s.headless.click(window, 50 + 180, 20);
    try app.check();
    try expect(month.widget.isFocused() and b.value() == 2 and calls == 5);
    b.choose(1);
    try expect(week.widget.isFocused());
    // But not if it was elsewhere.
    try expect(before.widget.takeFocus());
    b.choose(2);
    try s.headless.click(window, 50 + 80, 20);
    try app.check();
    try expect(before.widget.isFocused() and calls == 6);
    // Hidden ones leave their room to the others. The first is the stop if none is chosen.
    first.widget.hide();
    b.choose(null);
    try app.check();
    try expectEqual(null, b.value());
    try expectEqual(.{ 0, 100, 200 }, .{ week.widget.rect.x, month.widget.rect.x, month.widget.rect.right() });
    try expect(before.widget.takeFocus());
    try press(&s, window, .tab, "");
    try expect(week.widget.isFocused());
    // The program may remove one.
    b.choose(1);
    week.widget.destroy();
    try app.check();
    try expectEqual(null, b.value());
    try s.headless.click(window, 60, 20);
    try app.check();
    try expect(b.value() == 1 and calls == 7);
    // This may destroy it.
    b.choose(null);
    b.group.widget.setCallback(destroyBar, b);
    try s.headless.click(window, 60, 20);
    try app.check();
    try expectEqual(2, window.group.children.items.len);
}

const TagTest = struct {
    s: Setup,
    window: *flitz.Window,
    t: *flitz.TagInput,
    other: *flitz.Button,

    fn start(x: *TagTest) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.window = try .create(300, 200, "test");
        x.t = try .create(&x.window.group, .init(50, 10, 200, 100), "&Tags:");
        x.other = try .create(&x.window.group, .init(200, 150, 80, 24), "Other");
        x.other.widget.flags.click_to_focus = true;
        x.t.group.widget.setCallback(countCall, null);
        calls = 0;
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.t.group.widget.takeFocus());
        try expect(x.t.input.widget.isFocused());
    }
    fn end(x: *TagTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn typing(x: *TagTest, text: []const u8) !void {
        try typeText(&x.s, x.window, text);
    }
    fn key(x: *TagTest, k: flitz.event.Key) !void {
        try press(&x.s, x.window, k, "");
    }
    fn paste(x: *TagTest, text: []const u8) !void {
        try x.t.input.insert(text);
        try app.check();
    }
    fn expectTags(x: *TagTest, wanted: []const []const u8, rest: []const u8) !void {
        try expectEqual(wanted.len, x.t.tags.items.len);
        for (wanted, x.t.tags.items) |w, tag| try expectText(w, tag);
        try expectText(rest, x.t.input.text());
    }
    /// In the window.
    fn cross(x: *TagTest, index: usize) [2]i32 {
        const p = x.t.places.items[index].moved(50, 10);
        return .{ if (app.right_to_left) p.x + 6 else p.right() - 6, p.centerY() };
    }
};

fn isShort(text: []const u8, data: ?*anyopaque) bool {
    const most: *const usize = @ptrCast(@alignCast(data.?));
    return text.len <= most.*;
}

test "tags from the keyboard" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    try x.typing("one");
    try expectEqual(0, calls);
    try x.key(.enter);
    try x.expectTags(&.{"one"}, "");
    try expectEqual(1, calls);
    try expect(t.group.widget.flags.changed);
    // Spaces around it do not count, those in it do.
    try x.typing(" two words ,");
    try x.expectTags(&.{ "one", "two words" }, "");
    try expectEqual(2, calls);
    // Not twice, and nothing empty.
    try x.typing("one;,  ,");
    try x.expectTags(&.{ "one", "two words" }, "");
    try expectEqual(2, calls);
    // All that is complete in what was pasted, with one callback.
    try x.paste("a, b\n; c,d");
    try x.expectTags(&.{ "one", "two words", "a", "b", "c" }, "d");
    try expectEqual(3, calls);
    // The rest when the focus goes away.
    try expect(x.other.widget.takeFocus());
    try x.expectTags(&.{ "one", "two words", "a", "b", "c", "d" }, "");
    try expectEqual(4, calls);

    // The backspace key first shows what it would remove.
    _ = t.group.widget.takeFocus();
    try x.key(.backspace);
    try expectEqual(5, t.current);
    try expectEqual(6, t.tags.items.len);
    try x.key(.backspace);
    try expectEqual(4, t.current);
    try x.expectTags(&.{ "one", "two words", "a", "b", "c" }, "");
    try expectEqual(5, calls);
    try x.key(.left);
    try x.key(.left);
    try expectEqual(2, t.current);
    try x.key(.right);
    try expectEqual(3, t.current);
    try x.key(.home);
    try x.key(.left);
    try expectEqual(0, t.current);
    try x.key(.delete);
    try expectEqual(null, t.current);
    try x.expectTags(&.{ "two words", "a", "b", "c" }, "");
    try x.key(.left);
    try expectEqual(3, t.current);
    try x.key(.right);
    try expectEqual(null, t.current);
    // Typing goes on in the field.
    try x.key(.left);
    try x.typing("e");
    try expectEqual(null, t.current);
    try expectText("e", t.input.text());
    // Only from its beginning.
    try x.key(.backspace);
    try expectEqual(null, t.current);
    try expectText("", t.input.text());
    app.right_to_left = true;
    defer app.right_to_left = false;
    try x.key(.right);
    try expectEqual(3, t.current);
    try x.key(.left);
    try expectEqual(null, t.current);
    try hold(&x.s, x.window, .char('t'), .{ .alt = true });
    try expect(t.input.widget.isFocused());
}

test "tags that are not accepted, and those of the program" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    var most: usize = 3;
    t.accepts = .{ .function = isShort, .data = &most };
    // It stays there, to be changed.
    try x.typing("long");
    try x.key(.enter);
    try x.expectTags(&.{}, "long");
    try expectEqual(0, calls);
    try expect(!try t.finish());
    try x.key(.backspace);
    try expect(try t.finish());
    try x.expectTags(&.{"lon"}, "");
    try expectEqual(1, calls);
    try x.paste("wrong, a, false, b, c");
    try x.expectTags(&.{ "lon", "a", "b" }, "wrong, false, c");
    // This is still told about, although the text was changed.
    try t.input.setText("");
    try x.paste("x, yy");
    try expect(x.other.widget.takeFocus());
    try x.expectTags(&.{ "lon", "a", "b", "x", "yy" }, "");

    calls = 0;
    t.accepts = null;
    try expect(!try t.add("a") and !try t.add(""));
    t.most = 6;
    try expect(try t.add("a, b"));
    try expect(!try t.add("more"));
    try expectEqual(5, t.find("a, b"));
    t.remove(0);
    try expectEqual(null, t.find("lon"));
    try expectEqual(0, calls);

    // The program sets another text while something is to be added.
    t.clear();
    _ = t.group.widget.takeFocus();
    try x.typing("ab");
    try t.input.setText("c");
    try x.typing("d");
    try x.expectTags(&.{}, "cd");
    // Another program gets the keyboard, and then the window is closed.
    try x.s.headless.post(x.window, .focus_out);
    try app.check();
    try x.expectTags(&.{}, "cd");
    try x.s.headless.post(x.window, .focus_in);
    try app.check();
    try x.expectTags(&.{}, "cd");
    try expectEqual(0, calls);
    try x.s.headless.post(x.window, .close);
    try app.check();
    try x.expectTags(&.{"cd"}, "");
    try expectEqual(1, calls);
}

test "tags and the mouse" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    for ([_][]const u8{ "one", "two", "three" }) |tag| try expect(try t.add(tag));
    try app.check();
    // A click on the text chooses it.
    const p = t.places.items[1].moved(50, 10);
    try clickOn(&x, p.x + 8, p.centerY());
    try expectEqual(1, t.current);
    try expect(t.input.widget.isFocused());
    try x.key(.delete);
    try x.expectTags(&.{ "one", "three" }, "");
    try expectEqual(1, calls);
    // Released elsewhere.
    const at = x.cross(1);
    try dragTo(&x.s, x.window, at[0], at[1], 60, 90);
    try expectEqual(2, t.tags.items.len);
    try moveTo(&x.s, x.window, at[0], at[1]);
    try expectEqual(1, t.hovered);
    try moveTo(&x.s, x.window, 280, 5);
    try expectEqual(null, t.hovered);
    // Two clicks before anything is placed again remove only one.
    for (0..2) |_| try x.s.headless.click(x.window, at[0], at[1]);
    try app.check();
    try x.expectTags(&.{"one"}, "");
    try expectEqual(2, calls);
    try expect(try t.add("four"));
    try app.check();
    const last = x.cross(1);
    t.clear();
    try x.s.headless.click(x.window, last[0], last[1]);
    try app.check();
    try expectEqual(2, calls);

    // The field still gets the mouse for itself.
    try x.typing("some text");
    const f = t.input.widget.rect.moved(50, 10);
    try dragTo(&x.s, x.window, f.x + 1, f.centerY(), f.right() - 3, f.centerY());
    try expectText("some text", t.input.selected());
    // Which copies it, and the middle button pastes that.
    for ([_]bool{ true, false }) |down| try x.s.headless.post(x.window, .{ .button = .{
        .at = .{ .x = f.right() - 3, .y = f.centerY() },
        .button = .middle,
        .down = down,
        .time_ms = 0,
    } });
    try app.check();
    try app.check();
    try expectText("some textsome text", t.input.text());

    // From right to left the cross is at the left.
    try t.input.setText("");
    try expect(try t.add("five"));
    app.right_to_left = true;
    defer app.right_to_left = false;
    t.group.widget.relayout();
    try app.check();
    const mirrored = x.cross(0);
    try expect(150 < mirrored[0]);
    try clickOn(&x, mirrored[0], mirrored[1]);
    try x.expectTags(&.{}, "");
    // Not while it cannot be changed.
    try expect(try t.add("six"));
    try app.check();
    const off = x.cross(0);
    t.group.widget.deactivate();
    try clickOn(&x, off[0], off[1]);
    try expectEqual(1, t.tags.items.len);
}

fn clickOn(x: *TagTest, at_x: i32, at_y: i32) !void {
    try x.s.headless.click(x.window, at_x, at_y);
    try app.check();
}

test "a field with tags is as high as its lines" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const t: *flitz.TagInput = try .create(g, .{}, "");
    const plain: *flitz.Input = try .create(g, .{}, "");
    plain.columns = 5;
    t.input.columns = 40;
    try g.setLayout(flitz.layout.column(&.{ fixed(t), fixed(plain), grow(flitz.layout.space) }), .{});
    try window.show();
    try app.check();
    // Like another field at first.
    const w = &t.group.widget;
    const line = plain.widget.rect.h;
    try expectEqual(line, w.rect.h);
    var buffer: [10]u8 = undefined;
    for (0..12) |i| try expect(try t.add(try std.fmt.bufPrint(&buffer, "number {d}", .{i})));
    for (0..3) |_| try app.check();
    try expect(line < w.rect.h);
    try expectEqual((try w.measure()).h, w.rect.h);
    try expectEqual(w.rect.bottom() + window.widget().scaled(5), plain.widget.rect.y);
    for (t.places.items) |p| try expect(p.right() <= w.rect.w and p.bottom() <= w.rect.h);
    try expect(t.input.widget.rect.bottom() <= w.rect.h);

    // Another width makes other lines, and then it stays as it is.
    const before = w.rect.h;
    const wide = window.widget().rect.w;
    window.widget().resize(.sized(wide * 2, 400));
    for (0..3) |_| try app.check();
    try expect(w.rect.h < before);
    try expectEqual((try w.measure()).h, w.rect.h);
    const settled = w.rect;
    window.widget().resize(.sized(wide, 400));
    for (0..3) |_| try app.check();
    try expectEqual(before, w.rect.h);
    window.widget().resize(.sized(wide * 2, 400));
    for (0..3) |_| try app.check();
    try expect(settled.eql(w.rect));
    // The window becomes higher if there is no room for them.
    window.widget().resize(.sized(wide * 2, 1));
    for (0..3) |_| try app.check();
    const low = window.widget().rect.h;
    window.widget().resize(.sized(wide, low));
    for (0..3) |_| try app.check();
    try expect(low < window.widget().rect.h);
    try expectEqual(before, w.rect.h);
    try expect(plain.widget.rect.bottom() <= window.widget().rect.h);
    window.widget().resize(.sized(wide * 2, 400));
    // One that is wider than all of the field, and no room at all.
    try expect(try t.add("another one"));
    try expect(try t.add(&@as([300]u8, @splat('m'))));
    for (0..3) |_| try app.check();
    try expect(t.places.items[t.places.items.len - 1].right() <= w.rect.w);
    w.resize(.sized(3, 3));
    try app.check();
    // Destroyed while it is about to ask for another height.
    window.widget().resize(.sized(wide, 400));
    try window.widget().layout();
    w.destroy();
    try app.check();
}

test "tags with suggestions" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    const all: *flitz.Suggestions = try .create(t.input, &.{ "beach", "bear", "bee" });
    try x.typing("be");
    try expect(all.isOpen());
    try x.key(.down);
    try x.key(.down);
    try x.key(.enter);
    try x.expectTags(&.{"bear"}, "");
    try expect(!all.isOpen());
    try expectEqual(1, calls);
    // Enter without one takes what was typed.
    try x.typing("be");
    try x.key(.enter);
    try x.expectTags(&.{ "bear", "be" }, "");
    try expect(!all.isOpen());
    try x.typing("b");
    const list = &all.list.?.window;
    try x.s.headless.click(list, 20, 8);
    try app.check();
    try x.expectTags(&.{ "bear", "be", "beach" }, "");
    try expect(t.input.widget.isFocused());
    // The space after a comma does not matter.
    try x.typing("new one, bee");
    try x.expectTags(&.{ "bear", "be", "beach", "new one" }, "bee");
    try x.key(.backspace);
    try expect(all.isOpen());
    try expectEqual(3, all.texts.items.len);
}

test "tags that are composed, and other separators" {
    var x: TagTest = undefined;
    try x.start();
    defer x.end();
    const t = x.t;
    try expect(try t.add("one"));
    try x.key(.backspace);
    try expectEqual(0, t.current);
    try composeText(&x.s, x.window, "ka", 2, .{ 0, 0 });
    // Nothing of it is in the text yet.
    try expectEqual(null, t.current);
    try x.expectTags(&.{"one"}, "");
    try x.s.headless.post(x.window, .{ .composing = .{} });
    try x.s.headless.post(x.window, .{ .text = "\u{304b}, \u{304d}" });
    try app.check();
    try x.expectTags(&.{ "one", "\u{304b}" }, "\u{304d}");
    try x.key(.enter);
    try x.expectTags(&.{ "one", "\u{304b}", "\u{304d}" }, "");

    // The Arabic comma, whose first byte is that of many letters.
    t.clear();
    t.separators = "\u{60c}";
    try x.paste("\u{633}\u{644}\u{60c}a,b\u{60c}\u{627}");
    try x.expectTags(&.{ "\u{633}\u{644}", "a,b" }, "\u{627}");
}

test "the callback of a field with tags may destroy it" {
    for (0..5) |way| {
        var x: TagTest = undefined;
        try x.start();
        defer x.end();
        _ = try flitz.Suggestions.create(x.t.input, &.{"beach"});
        try expect(try x.t.add("one"));
        try app.check();
        const w = &x.t.group.widget;
        w.setCallback(destroyIt, null);
        const at = x.cross(0);
        if (way != 1) try x.typing("be");
        try expectEqual(0, calls);
        switch (way) {
            0 => try x.key(.enter),
            1 => try clickOn(&x, at[0], at[1]),
            2 => _ = x.other.widget.takeFocus(),
            3 => {
                try x.key(.down);
                try x.key(.enter);
            },
            else => try x.typing(","),
        }
        try app.check();
        try expectEqual(1, calls);
        try expectEqual(1, x.window.group.children.items.len);
    }
}

test "drives" {
    const all = @import("files.zig").drives();
    if (@import("builtin").os.tag != .windows) return expectEqual(0, all);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    // C: is always there.
    try expect(all & 4 != 0);
    var x: Fixture = try .init();
    defer x.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    for (f.place_list.items.children.items) |w| {
        if (std.mem.eql(u8, w.label, "C:\\")) break;
    } else return error.TestUnexpectedResult;
}

const Handles = struct {
    var got: [10]u8 = undefined;
    var length: usize = 0;
    var ended = false;
    var writes: usize = 0;

    fn start() void {
        length = 0;
        ended = false;
        writes = 0;
    }
    fn read(handle: std.posix.fd_t, data: ?*anyopaque) void {
        const f: std.Io.File = .{ .handle = handle, .flags = .{ .nonblocking = data != null } };
        const n = f.readStreaming(testing.io, &.{got[length..]}) catch 0;
        length += n;
        if (n != 0) return;
        ended = true;
        app.removeFile(handle, .{ .read = true });
    }
    fn write(handle: std.posix.fd_t, _: ?*anyopaque) void {
        writes += 1;
        app.removeFile(handle, .{ .write = true });
    }
};

test "watching sockets" {
    // Wine cannot do this with sockets of Zig, see the next one.
    if (@import("builtin").os.tag == .windows and kernel32.isWine()) return error.SkipZigTest;
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var address: std.Io.net.IpAddress = try .parse("127.0.0.1", 0);
    var server = address.listen(io, .{}) catch return error.SkipZigTest;
    defer server.deinit(io);
    calls = 0;
    const Coming = struct {
        fn come(_: std.posix.fd_t, _: ?*anyopaque) void {
            calls += 1;
        }
    };
    try app.addFile(server.socket.handle, .{ .read = true }, .{ .function = Coming.come });
    try app.wait(0.001);
    try expectEqual(0, calls);
    const near = try server.socket.address.connect(io, .{ .mode = .stream });
    defer near.close(io);
    try app.wait(1);
    try expect(0 < calls);
    app.removeFile(server.socket.handle, .{ .read = true });
    const far = try server.accept(io);

    Handles.start();
    try app.addFile(near.socket.handle, .{ .read = true }, .{ .function = Coming.come });
    calls = 0;
    try app.addFile(near.socket.handle, .{ .write = true }, .{ .function = Handles.write });
    try app.wait(1);
    try app.wait(0.001);
    try expectEqual(1, Handles.writes);
    try expectEqual(0, calls);
    var writer = far.writer(io, &.{});
    try writer.interface.writeAll("abc");
    try app.wait(1);
    try expect(0 < calls);
    var buffer: [10]u8 = undefined;
    var reader = near.reader(io, &buffer);
    try expectText("abc", try reader.interface.take(3));
    calls = 0;
    try app.wait(0.001);
    try expectEqual(0, calls);
    // The other end is gone.
    far.close(io);
    try app.wait(1);
    try expect(0 < calls);
    app.removeFile(near.socket.handle, .{ .read = true });
}

const kernel32 = struct {
    extern "kernel32" fn CreatePipe(read: *std.posix.fd_t, write: *std.posix.fd_t, security: ?*anyopaque, size: u32) callconv(.winapi) i32;
    extern "kernel32" fn AllocConsole() callconv(.winapi) i32;
    extern "kernel32" fn FreeConsole() callconv(.winapi) i32;
    extern "kernel32" fn GetModuleHandleW(name: [*:0]const u16) callconv(.winapi) ?*anyopaque;
    extern "kernel32" fn GetProcAddress(module: ?*anyopaque, name: [*:0]const u8) callconv(.winapi) ?*anyopaque;

    /// It says that all of a pipe is free, whatever is in it.
    fn isWine() bool {
        return GetProcAddress(GetModuleHandleW(std.unicode.utf8ToUtf16LeStringLiteral("ntdll.dll")), "wine_get_version") != null;
    }
    fn openConsole() std.posix.fd_t {
        return CreateFileW(std.unicode.utf8ToUtf16LeStringLiteral("CONIN$"), 0xc0000000, 3, null, 3, 0, null);
    }
    extern "kernel32" fn CreateFileW(name: [*:0]const u16, access: u32, share: u32, security: ?*anyopaque, how: u32, flags: u32, template: ?*anyopaque) callconv(.winapi) std.posix.fd_t;
    extern "kernel32" fn WriteConsoleInputW(console: std.posix.fd_t, records: [*]const [5]u32, count: u32, written: *u32) callconv(.winapi) i32;
    extern "kernel32" fn GetConsoleMode(console: std.posix.fd_t, mode: *u32) callconv(.winapi) i32;
    extern "kernel32" fn FlushConsoleInputBuffer(console: std.posix.fd_t) callconv(.winapi) i32;
    extern "kernel32" fn SetConsoleMode(console: std.posix.fd_t, mode: u32) callconv(.winapi) i32;
};

test "watching handles on Windows" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var from: std.posix.fd_t = undefined;
    var to: std.posix.fd_t = undefined;
    try expect(kernel32.CreatePipe(&from, &to, null, 100) != 0);
    const far: std.Io.File = .{ .handle = to, .flags = .{ .nonblocking = false } };
    Handles.start();
    try app.addFile(from, .{ .read = true }, .{ .function = Handles.read });
    try app.addFile(to, .{ .write = true }, .{ .function = Handles.write });
    for (0..2) |_| try app.wait(0.001);
    try expectEqual(1, Handles.writes);
    try expectEqual(0, Handles.length);
    try far.writeStreamingAll(io, "abc");
    try app.wait(1);
    try expectText("abc", Handles.got[0..Handles.length]);
    // A full one has no room until something is read.
    app.removeFile(from, .{ .read = true });
    try far.writeStreamingAll(io, &@as([100]u8, @splat('x')));
    try app.addFile(to, .{ .write = true }, .{ .function = Handles.write });
    for (0..2) |_| try app.wait(0.001);
    if (!kernel32.isWine()) try expectEqual(1, Handles.writes);
    const near: std.Io.File = .{ .handle = from, .flags = .{ .nonblocking = false } };
    var buffer: [100]u8 = undefined;
    try expectEqual(100, try near.readStreaming(io, &.{&buffer}));
    try app.wait(1);
    try expectEqual(2, Handles.writes);
    // The end, and then a handle that is closed.
    try app.addFile(from, .{ .read = true }, .{ .function = Handles.read });
    far.close(io);
    try app.wait(1);
    try expect(Handles.ended);
    try app.addFile(from, .{ .read = true }, .{ .function = Handles.read });
    near.close(io);
    Handles.ended = false;
    for (0..2) |_| try app.wait(0.001);
    try expect(!Handles.ended);

    // Files are always ready.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.writeFile(io, .{ .sub_path = "a", .data = "file" });
    const on_disk = try tmp.dir.openFile(io, "a", .{});
    defer on_disk.close(io);
    Handles.start();
    try app.addFile(on_disk.handle, .{ .read = true }, .{ .function = Handles.read });
    for (0..3) |_| try app.wait(0.01);
    try expectText("file", Handles.got[0..Handles.length]);
    try expect(Handles.ended);
}

const winsock = struct {
    const Socket = std.posix.fd_t;
    extern "ws2_32" fn WSAStartup(version: u16, data: *[512]u8) callconv(.winapi) i32;
    extern "ws2_32" fn socket(family: i32, kind: i32, protocol: i32) callconv(.winapi) Socket;
    extern "ws2_32" fn bind(s: Socket, address: *const [16]u8, length: i32) callconv(.winapi) i32;
    extern "ws2_32" fn getsockname(s: Socket, address: *[16]u8, length: *i32) callconv(.winapi) i32;
    extern "ws2_32" fn listen(s: Socket, count: i32) callconv(.winapi) i32;
    extern "ws2_32" fn connect(s: Socket, address: *const [16]u8, length: i32) callconv(.winapi) i32;
    extern "ws2_32" fn accept(s: Socket, address: ?*[16]u8, length: ?*i32) callconv(.winapi) Socket;
    extern "ws2_32" fn send(s: Socket, data: [*]const u8, length: i32, flags: i32) callconv(.winapi) i32;
    extern "ws2_32" fn recv(s: Socket, data: [*]u8, length: i32, flags: i32) callconv(.winapi) i32;
    extern "ws2_32" fn closesocket(s: Socket) callconv(.winapi) i32;
};

test "watching sockets of Winsock" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const look = @import("windows_files.zig").look;
    const both: app.FileEvents = .{ .read = true, .write = true };
    var data: [512]u8 = undefined;
    try expectEqual(0, winsock.WSAStartup(0x202, &data));
    // 127.0.0.1, and any port.
    var address: [16]u8 = @splat(0);
    address[0] = 2;
    address[4..8].* = .{ 127, 0, 0, 1 };
    var length: i32 = address.len;
    const server = winsock.socket(2, 1, 6);
    try expectEqual(0, winsock.bind(server, &address, length));
    try expectEqual(0, winsock.listen(server, 5));
    try expectEqual(0, winsock.getsockname(server, &address, &length));
    try expectEqual(app.FileEvents{}, look(server, both).?);
    const near = winsock.socket(2, 1, 6);
    try expectEqual(0, winsock.connect(near, &address, length));
    try expect(look(server, both).?.read);
    const far = winsock.accept(server, null, null);
    try expectEqual(app.FileEvents{ .write = true }, look(near, both).?);
    try expectEqual(app.FileEvents{}, look(near, .{ .read = true }).?);

    const Coming = struct {
        fn come(_: std.posix.fd_t, _: ?*anyopaque) void {
            calls += 1;
        }
    };
    calls = 0;
    try app.addFile(near, .{ .read = true }, .{ .function = Coming.come });
    try app.wait(0.001);
    try expectEqual(0, calls);
    try expectEqual(3, winsock.send(far, "abc", 3, 0));
    try app.wait(1);
    try expect(0 < calls);
    try expectEqual(both, look(near, both).?);
    try expectEqual(3, winsock.recv(near, &data, data.len, 0));
    calls = 0;
    try app.wait(0.001);
    try expectEqual(0, calls);
    try expectEqual(0, winsock.closesocket(far));
    try app.wait(1);
    try expect(0 < calls);
    try expectEqual(0, winsock.recv(near, &data, data.len, 0));
    try expectEqual(0, winsock.closesocket(near));
    try expectEqual(null, look(near, both));
    // It is not asked again.
    calls = 0;
    for (0..2) |_| try app.wait(0.001);
    try expectEqual(0, calls);
    try expectEqual(0, winsock.closesocket(server));
}

test "watching a console" {
    if (@import("builtin").os.tag != .windows) return error.SkipZigTest;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var console = kernel32.openConsole();
    if (console == std.os.windows.INVALID_HANDLE_VALUE) {
        _ = kernel32.FreeConsole();
        _ = kernel32.AllocConsole();
        console = kernel32.openConsole();
    }
    if (console == std.os.windows.INVALID_HANDLE_VALUE) return error.SkipZigTest;
    defer std.os.windows.CloseHandle(console);
    // It may be the one that the tests were started in.
    var old: u32 = 0;
    try expect(kernel32.GetConsoleMode(console, &old) != 0);
    defer _ = kernel32.SetConsoleMode(console, old);
    defer _ = kernel32.FlushConsoleInputBuffer(console);
    // Lines, without showing them.
    try expect(kernel32.SetConsoleMode(console, 3) != 0);
    const Typed = struct {
        fn send(to: std.posix.fd_t, char: u16) !void {
            // Down and up: the kind, down, how often and the key, scan code and character, state.
            const key = 1 | @as(u32, std.ascii.toUpper(@intCast(char))) << 16;
            const records = [2][5]u32{ .{ 1, 1, key, @as(u32, char) << 16, 0 }, .{ 1, 0, key, @as(u32, char) << 16, 0 } };
            var written: u32 = 0;
            try expect(kernel32.WriteConsoleInputW(to, &records, 2, &written) != 0);
        }
    };
    Handles.start();
    try app.addFile(console, .{ .read = true }, .{ .function = Handles.read });
    for ("ab") |char| try Typed.send(console, char);
    for (0..2) |_| try app.wait(0.001);
    try expectEqual(0, Handles.length);
    try Typed.send(console, '\r');
    try app.wait(1);
    try expectText("ab\r\n", Handles.got[0..Handles.length]);
    // A long one still waits for the enter key.
    app.removeFile(console, .{ .read = true });
    for (0..400) |_| try Typed.send(console, 'x');
    try expectEqual(app.FileEvents{}, @import("windows_files.zig").look(console, .{ .read = true }).?);
    try Typed.send(console, '\r');
    try expect(@import("windows_files.zig").look(console, .{ .read = true }).?.read);
    try expect(kernel32.FlushConsoleInputBuffer(console) != 0);
    try app.addFile(console, .{ .read = true }, .{ .function = Handles.read });
    // Without lines each letter counts.
    try expect(kernel32.SetConsoleMode(console, 0) != 0);
    try Typed.send(console, 'c');
    try app.wait(1);
    try expectText("ab\r\nc", Handles.got[0..Handles.length]);
}

const PopoverTest = struct {
    s: Setup,
    window: *flitz.Window,
    before: *flitz.Input,
    p: *flitz.Popover,
    other: *flitz.Button,
    name: *flitz.Input,
    all: *flitz.Suggestions,
    choice: *flitz.ComboBox,
    done: *flitz.Button,

    var others: u32 = 0;
    fn countElsewhere(_: *flitz.Widget, _: ?*anyopaque) void {
        others += 1;
    }

    fn start(x: *PopoverTest, scale: f32, rtl: bool) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.s.headless.scale = scale;
        app.right_to_left = rtl;
        x.window = try .create(300, 200, "test");
        errdefer x.window.destroy();
        x.window.widget().rect = .init(100, 50, 300, 200);
        x.window.placed = true;
        const g = &x.window.group;
        x.before = try .create(g, .init(10, 10, 80, 24), "");
        x.p = try .create(g, .init(100, 50, 90, 24), "&Filter");
        x.p.group.widget.setCallback(countCall, null);
        x.other = try .create(g, .init(200, 150, 80, 24), "&Other");
        x.other.widget.setCallback(countElsewhere, null);
        const inside = x.p.inside;
        x.name = try .create(inside, .{}, "");
        x.all = try .create(x.name, &.{ "Berlin", "Bern" });
        x.choice = try .create(inside, .{}, "");
        try x.choice.add("One");
        try x.choice.add("Two");
        x.done = try .create(inside, .{}, "&Done");
        try inside.setLayout(layout.column(&.{ fixed(x.name), fixed(x.choice), fixed(x.done) }), .{ .border = 6 });
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.before.widget.takeFocus());
        calls = 0;
        others = 0;
    }
    fn end(x: *PopoverTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn click(x: *PopoverTest, w: *flitz.Widget) !void {
        var at = [2]i32{ @divTrunc(w.rect.w, 2), @divTrunc(w.rect.h, 2) };
        var v = w;
        while (v.parentWidget()) |parent| : (v = parent) at = .{ at[0] + v.rect.x, at[1] + v.rect.y };
        try single(&x.s, v.asWindow().?, at[0], at[1], .{});
    }
    fn open(x: *PopoverTest) !void {
        try x.click(&x.p.button.widget);
        try x.expectOpen(true);
    }
    fn expectOpen(x: *PopoverTest, on: bool) !void {
        const window = &x.p.panel.window;
        try expect(x.p.isOpen() == on and window.isShown() == on and x.p.button.value() == on);
        try expect((app.modal() == window.widget()) == on);
        if (on) try expect(window.widget().containsOptional(app.focus()));
    }
};

test "a button with a panel" {
    for ([_]f32{ 1, 1.5, 2 }, [_]bool{ false, true, false }) |scale, rtl| {
        var x: PopoverTest = undefined;
        try x.start(scale, rtl);
        defer x.end();
        const panel = x.p.panel.window.widget();
        try x.open();
        const size = try panel.measure();
        const button = x.p.group.widget.rect.moved(100, 50);
        try expectEqual(flitz.Rectangle.init(if (rtl) button.right() - size.w else button.x, button.bottom(), size.w, size.h), panel.rect);
        try expect(x.name.widget.isFocused());

        // The keys come to the other window, as the system gives none to this one.
        try typeText(&x.s, x.window, "xy");
        try expectText("xy", x.name.text());
        try expectText("", x.before.text());
        try x.click(&x.name.widget);
        try x.expectOpen(true);
        // So do the shortcuts, but not those outside, and the tab key stays inside.
        x.done.widget.setCallback(PopoverTest.countElsewhere, null);
        try hold(&x.s, x.window, @fromBackingInt('o'), .{ .alt = true });
        try expectEqual(0, PopoverTest.others);
        try hold(&x.s, x.window, @fromBackingInt('d'), .{ .alt = true });
        try expectEqual(1, PopoverTest.others);
        for (0..5) |_| {
            try press(&x.s, x.window, .tab, "\t");
            try x.expectOpen(true);
        }
        try expectEqual(0, calls);

        // Escape closes it, and only it. The focus comes back.
        _ = x.done.widget.takeFocus();
        try press(&x.s, x.window, .escape, "");
        try x.expectOpen(false);
        try expect(x.window.isShown() and x.before.widget.isFocused());
        try expectEqual(1, calls);

        // From a field that takes back first what was typed, and only the panel's own if nothing was.
        try x.name.setText("");
        try x.open();
        // The last one that had the focus in there has it again.
        try expect(x.done.widget.isFocused() and x.name.widget.takeFocus());
        try typeText(&x.s, x.window, "xy");
        try press(&x.s, x.window, .escape, "");
        try expectText("", x.name.text());
        try x.expectOpen(true);
        try press(&x.s, x.window, .escape, "");
        try x.expectOpen(false);
        try expectEqual(2, calls);
        try x.name.setText("");
        try x.open();
        try press(&x.s, x.window, .escape, "");
        try x.expectOpen(false);
        try expectEqual(3, calls);
        calls = 1;

        // The lists of its widgets take all events, and give them back.
        const date: *flitz.DateInput = try .create(x.p.inside, .init(0, 0, 120, 24), "");
        try date.setValue(day(2026, 12, 24));
        try x.open();
        try expect(x.choice.input.widget.takeFocus());
        for ([_]flitz.event.Key{ .down, .down, .enter }) |key| try x.s.headless.post(x.window, .{ .key = .{ .key = key, .down = true } });
        try app.check();
        try expectText("Two", x.choice.text());
        try x.expectOpen(true);
        try expect(x.choice.input.widget.isFocused());
        try expect(date.input.widget.takeFocus());
        for ([_]flitz.event.Key{ .down, .right, .enter }) |key| try x.s.headless.post(x.window, .{ .key = .{ .key = key, .down = true } });
        try app.check();
        try expectEqual(day(2026, 12, if (rtl) 23 else 25), date.value().?);
        try x.expectOpen(true);
        x.p.close();
        date.group.widget.destroy();

        // A click elsewhere only closes it, also one on the button.
        for ([_]*flitz.Widget{ &x.other.widget, &x.p.button.widget }, 2..) |w, n| {
            try x.open();
            try x.click(w);
            try x.expectOpen(false);
            try expectEqual(n, calls);
            try expectEqual(1, PopoverTest.others);
        }
        try x.click(&x.other.widget);
        try expectEqual(2, PopoverTest.others);

        // The program does it, which is no news to it.
        try x.p.open();
        try x.expectOpen(true);
        try x.p.open();
        x.p.close();
        x.p.close();
        try x.expectOpen(false);
        try expectEqual(3, calls);
        try expect(x.before.widget.isFocused());
        // With the keyboard.
        try expect(x.p.button.widget.takeFocus());
        try press(&x.s, x.window, .space, " ");
        try x.expectOpen(true);
        x.p.close();
        try expect(x.p.button.widget.isFocused());
        try app.check();
    }
}

test "what a panel is not closed by" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    try x.open();
    const panel = &x.p.panel.window;
    // A list that belongs to a field in it, and one that takes all events.
    try typeText(&x.s, x.window, "be");
    try expect(x.all.isOpen());
    const list = &x.all.list.?.window;
    try single(&x.s, list, 20, 8, .{});
    try expectText("Berlin", x.name.text());
    try x.expectOpen(true);
    try x.name.setText("");
    try typeText(&x.s, x.window, "be");
    try expect(x.all.isOpen());
    // The first escape is for the list.
    try press(&x.s, x.window, .escape, "");
    try expect(!x.all.isOpen());
    try x.expectOpen(true);

    // The mouse outside means nothing, also where it would be over something inside.
    const r = x.name.widget.rect.moved(x.p.inside.widget.rect.x, x.p.inside.widget.rect.y);
    try moveTo(&x.s, panel, r.centerX(), r.centerY());
    try expect(x.p.inside.widget.contains(app.belowMouse().?));
    try moveTo(&x.s, x.window, r.centerX(), r.centerY());
    try expectEqual(null, app.belowMouse());
    try wheel(&x.s, x.window, 150, 180, 1);
    // The window did not move.
    try x.s.headless.post(x.window, .{ .rect = x.window.widget().rect });
    // A drag out of the panel, and its end.
    try mouse(&x.s, panel, r.centerX(), r.centerY(), true);
    try moveTo(&x.s, panel, -300, -300);
    try mouse(&x.s, panel, -300, -300, false);
    try x.expectOpen(true);

    // Its contents need more room, and then the button moves.
    const old = panel.widget().rect;
    x.done.widget.setLabel("A label that is a lot longer than the one before it was");
    try app.check();
    try app.check();
    try expect(old.w < panel.widget().rect.w and old.x == panel.widget().rect.x);
    x.p.group.widget.resize(x.p.group.widget.rect.moved(7, 9));
    try app.check();
    try app.check();
    try expect(old.x + 7 == panel.widget().rect.x and old.y + 9 == panel.widget().rect.y);

    // The system puts it elsewhere, and that is respected.
    const moved = panel.widget().rect.moved(-30, 0);
    try x.s.headless.post(panel, .{ .rect = moved });
    try app.check();
    try app.check();
    try expectEqual(moved, panel.widget().rect);
    try expectEqual(0, calls);
}

test "what closes a panel" {
    const Closes = enum { window_hidden, window_closed, moved, left, hidden, inactive_parent, panel_hidden };
    for (std.enums.values(Closes)) |how| {
        var x: PopoverTest = undefined;
        try x.start(1, false);
        defer x.end();
        try x.open();
        const r = x.window.widget().rect;
        switch (how) {
            .window_hidden => x.window.hide(),
            .window_closed => try x.s.headless.post(x.window, .close),
            .moved => try x.s.headless.post(x.window, .{ .rect = r.moved(5, 0) }),
            .left => try x.s.headless.post(x.window, .focus_out),
            .hidden => x.p.group.widget.hide(),
            .inactive_parent => x.p.group.widget.deactivate(),
            .panel_hidden => x.p.panel.window.hide(),
        }
        try app.check();
        try x.expectOpen(false);
        try expectEqual(null, app.modal());
        // Only when the user did it.
        try expectEqual(@as(u32, if (how == .moved or how == .left or how == .window_closed) 1 else 0), calls);
        // The close button of the window works at once.
        try expectEqual(how != .window_hidden and how != .window_closed, x.window.isShown());
        if (how == .left) try expectEqual(null, app.focus());
        x.p.group.widget.show();
        x.p.group.widget.activate();
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try x.open();
    }
}

test "where a panel opens" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    const w = x.p.panel.window.widget();
    const size = try w.measure();
    const button = x.p.group.widget.rect.moved(100, 50);
    // Above, at the edge, and with too little room for all of it.
    x.s.headless.screen_rect = .init(0, button.y - size.h, button.x + size.w - 10, size.h + 60);
    try x.open();
    try expectEqual(flitz.Rectangle.init(button.x - 10, button.y - size.h, size.w, size.h), w.rect);
    x.p.close();
    x.s.headless.screen_rect = .init(button.x - 20, button.y, size.w - 5, size.h - 10);
    try x.open();
    try expectEqual(x.s.headless.screen_rect, w.rect);
}

test "composing in a panel" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    try app.check();
    try x.open();
    try app.check();
    // The place is told for the window that has the keys.
    const spot = x.s.headless.text_spot;
    const panel = x.p.panel.window.widget().rect;
    try expect(panel.x - 100 < spot.x and panel.y - 50 < spot.y and spot.y < panel.y - 50 + x.name.widget.rect.bottom() + 10);
    try composeText(&x.s, x.window, "ka", 2, .{ 0, 0 });
    try expect(app.composedIn(&x.name.widget) != null);
    try x.s.headless.post(x.window, .{ .composing = .{} });
    try typeText(&x.s, x.window, "k");
    try expectText("k", x.name.text());
    // What the input method keeps goes to the field while the panel closes.
    try composeText(&x.s, x.window, "e", 1, .{ 0, 0 });
    x.s.headless.composed_kept = "e";
    const ended = x.s.headless.composing_ended;
    x.p.close();
    try expectEqual(ended + 1, x.s.headless.composing_ended);
    try expectEqual(x.window.handle, x.s.headless.composing_window);
    try app.check();
    try expectText("ke", x.name.text());
    try expectText("", x.before.text());
}

const PopoverRun = struct {
    var x: *PopoverTest = undefined;
    var step: enum { choice, close, destroy, ask, below } = .choice;
    var seen: bool = false;

    /// While something waits for the user.
    fn later(_: ?*anyopaque) void {
        run() catch |err| std.debug.panic("{t}", .{err});
    }
    fn run() !void {
        seen = true;
        switch (step) {
            .choice => {
                // A click outside of both closes only the list.
                try expect(app.isGrabbed());
                try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = 250, .y = 190 }, .button = .left, .down = true, .time_ms = 0 } });
                try x.s.headless.post(x.window, .{ .button = .{ .at = .{ .x = 250, .y = 190 }, .button = .left, .down = false, .time_ms = 0 } });
            },
            .close => x.p.close(),
            .destroy => x.p.group.widget.destroy(),
            .ask => {
                const dialog = app.windows.items[0];
                try expect(app.modal() == dialog.widget());
                // It is not outside, although it is another window.
                try x.s.headless.post(x.window, .focus_out);
                try x.s.headless.post(dialog, .focus_in);
                try x.s.headless.post(dialog, .{ .key = .{ .key = .escape, .down = true } });
            },
            .below => x.p.close(),
        }
    }
    fn destroyAll(_: *flitz.Widget, _: ?*anyopaque) void {
        x.p.group.widget.destroy();
    }
};

test "lists and dialogs from a panel" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    PopoverRun.x = &x;
    // A list that waits.
    const menu: *flitz.Menu = try .create(.choice, x.p.inside, .init(0, 0, 60, 24), "");
    _ = try menu.add("One", null, null);
    for ([_]@TypeOf(PopoverRun.step){ .choice, .close, .destroy }) |step| {
        if (!x.p.isOpen()) try x.open();
        PopoverRun.step = step;
        PopoverRun.seen = false;
        try app.addTimeout(0, .{ .function = PopoverRun.later });
        menu.open(.sized(60, 24));
        try expect(PopoverRun.seen and !app.isGrabbed());
        try app.check();
        if (step == .choice) try x.expectOpen(true) else try expectEqual(null, app.modal());
    }
    try expect(x.window.isShown());
    try x.click(&x.other.widget);
    try expectEqual(1, PopoverTest.others);
}

test "a dialog from a panel, and a panel in a dialog" {
    for ([_]@TypeOf(PopoverRun.step){ .ask, .below }) |step| {
        var x: PopoverTest = undefined;
        try x.start(1, false);
        defer x.end();
        PopoverRun.x = &x;
        // As if the window was a dialog itself.
        app.setModal(x.window.widget());
        try x.open();
        PopoverRun.step = step;
        const dialog: *flitz.Window = try .create(100, 100, "dialog");
        defer dialog.destroy();
        try app.addTimeout(0, .{ .function = PopoverRun.later });
        if (step == .below) try app.addTimeout(0.01, .{ .function = struct {
            fn call(_: ?*anyopaque) void {
                app.exitModal();
            }
        }.call });
        try dialog.exec();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        if (step == .ask) {
            try x.expectOpen(true);
            x.p.close();
        }
        // What was below it is modal again, also if the panel closed first.
        try expect(!x.p.isOpen() and app.modal() == x.window.widget());
        app.setModal(null);
    }
}

test "a panel in a panel" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    const more: *flitz.Popover = try .create(x.p.inside, .{}, "&More");
    more.group.widget.setCallback(PopoverTest.countElsewhere, null);
    _ = try flitz.Button.create(more.inside, .init(5, 5, 60, 24), "Deep");
    try x.p.inside.setLayout(layout.column(&.{ fixed(x.name), fixed(x.choice), fixed(x.done), fixed(more) }), .{});
    for (0..4) |how| {
        calls = 0;
        PopoverTest.others = 0;
        try x.open();
        try x.click(&more.button.widget);
        try expect(more.isOpen() and x.p.isOpen() and app.modal() == more.panel.window.widget());
        switch (how) {
            // Elsewhere, both. On the outer one, or with escape, only the inner one.
            0 => {
                try x.click(&x.other.widget);
                try expect(!x.p.isOpen());
                try expect(calls == 1 and PopoverTest.others == 1);
            },
            1 => {
                try x.click(&x.name.widget);
                try expect(PopoverTest.others == 1 and calls == 0);
                try x.expectOpen(true);
            },
            2 => {
                try press(&x.s, x.window, .escape, "");
                try x.expectOpen(true);
                try expect(more.button.widget.takeFocus());
            },
            else => {},
        }
        x.p.close();
        try expect(!more.isOpen() and app.modal() == null and x.before.widget.isFocused());
        try x.expectOpen(false);
    }
}

test "a panel that goes away while it is used" {
    for (0..3) |how| {
        var x: PopoverTest = undefined;
        try x.start(1, false);
        defer x.end();
        PopoverRun.x = &x;
        // From inside, when it closes, and when what was typed is told.
        const destroys: flitz.Widget.Callback = .{ .function = PopoverRun.destroyAll };
        switch (how) {
            0 => x.done.widget.callback = destroys,
            1 => x.p.group.widget.callback = destroys,
            else => {
                x.name.widget.when = .{ .release = true };
                x.name.widget.callback = destroys;
            },
        }
        try x.open();
        if (how == 2) try typeText(&x.s, x.window, "a");
        if (how == 0) try x.click(&x.done.widget) else try x.click(&x.other.widget);
        try expect(app.modal() == null and x.window.group.children.items.len == 2);
        try x.click(&x.other.widget);
        try expectEqual(1, PopoverTest.others);
    }
    // The window goes, and what had the focus.
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer flitz.deinit();
    try x.open();
    x.before.widget.destroy();
    x.p.close();
    try expect(x.p.button.widget.isFocused());
    try x.open();
    x.window.destroy();
    try expect(app.modal() == null and app.windows.items.len == 0);
    try app.check();
}

test "a panel that is filled each time, and dropping into it" {
    var x: PopoverTest = undefined;
    try x.start(1, false);
    defer x.end();
    x.p.fills = .{ .function = struct {
        fn call(w: *flitz.Widget, data: ?*anyopaque) void {
            const t: *PopoverTest = @ptrCast(@alignCast(data.?));
            std.debug.assert(w == &t.p.group.widget and !t.p.isOpen());
            t.name.setText("filled") catch unreachable;
        }
    }.call, .data = &x };
    try x.open();
    try expectText("filled", x.name.text());
    try x.name.setText("");
    // It is open already.
    try x.p.open();
    try expectText("", x.name.text());
    const r = x.name.widget.rect;
    try expect(app.dropped(&x.p.panel.window, r.centerX(), r.centerY(), .{ .text = "dropped" }));
    try expectText("dropped", x.name.text());
    try expect(!app.dropped(x.window, 20, 20, .{ .text = "outside" }));
    // Not behind a dialog, and not where nobody can see it.
    x.p.close();
    const dialog: *flitz.Window = try .create(50, 50, "dialog");
    defer dialog.destroy();
    app.setModal(dialog.widget());
    try x.p.open();
    try expect(!x.p.isOpen());
    try expectText("dropped", x.name.text());
    app.setModal(null);
    x.p.group.widget.hide();
    try x.p.open();
    try expect(!x.p.isOpen());
}

test "the text of a label without its codes" {
    const raw: flitz.Flags = .{ .raw_label = true };
    for ([_]struct { []const u8, []const u8, flitz.Flags }{
        .{ "&Save && close", "Save & close", .{} },
        .{ "Q&&A &", "Q&A &", .{} },
        .{ "@b;Bold@n; and @Cred;red", "Bold and red", .{} },
        .{ "@-> Next", "Next", .{} },
        .{ "me@@home", "me@home", .{} },
        .{ "@.;a@b;c && d", "a@b;c && d", .{} },
        .{ "&Save @b;", "&Save @b;", raw },
        .{ "Two\nlines\tand", "Two lines and", .{} },
        .{ "@->", "", .{} },
        .{ "", "", .{} },
    }) |c| {
        const got = try flitz.label.plain(testing.allocator, c[0], c[2]);
        defer testing.allocator.free(got);
        try expectText(c[1], got);
    }
}

const FinderTest = struct {
    s: Setup,
    window: *flitz.Window,
    menu: *flitz.Menu,
    f: *flitz.CommandFinder,
    before: *flitz.Input,
    wrap: *flitz.Widget,

    var ran: [40]u8 = undefined;
    var ran_len: usize = 0;
    var runs: u32 = 0;
    fn count(w: *flitz.Widget, _: ?*anyopaque) void {
        ran_len = w.label.len;
        @memcpy(ran[0..ran_len], w.label);
        runs += 1;
    }

    fn start(x: *FinderTest, scale: f32, rtl: bool) !void {
        try x.s.start();
        errdefer flitz.deinit();
        x.s.headless.scale = scale;
        app.right_to_left = rtl;
        x.window = try .create(400, 200, "test");
        errdefer x.window.destroy();
        x.window.widget().rect = .init(100, 50, 400, 200);
        x.window.placed = true;
        const g = &x.window.group;
        x.menu = try .create(.bar, g, .init(0, 0, 250, 24), "");
        const call: flitz.Widget.Callback = .{ .function = count };
        for ([_][]const u8{ "&File/&Open", "File/&Save", "File/Save &as", "&Edit/&Case/&Upper", "Edit/Case/&Lower", "Edit/Unsaved" }) |path| _ = try x.menu.add(path, null, call);
        try (try x.menu.add("Edit/&Paste", null, call)).addShortcut(.{ .key = .char('v'), .ctrl = true });
        x.wrap = try x.menu.add("&View/&Wrap", null, call);
        x.wrap.type = .toggle;
        _ = try flitz.Divider.create(x.menu.group.children.items[2].asGroup().?);
        x.f = try .create(g, .init(260, 0, 100, 24), "Find", x.menu);
        x.before = try .create(g, .init(10, 60, 80, 24), "");
        try x.window.show();
        try x.s.headless.post(x.window, .focus_in);
        try app.check();
        try expect(x.before.widget.takeFocus());
        ran_len = 0;
        runs = 0;
    }
    fn end(x: *FinderTest) void {
        x.window.destroy();
        flitz.deinit();
    }
    fn open(x: *FinderTest) !void {
        try x.f.open();
        try app.check();
        try expect(x.f.popover.isOpen() and x.f.field.widget.isFocused());
    }
    fn find(x: *FinderTest, text: []const u8) !void {
        try x.f.field.setText("");
        try typeText(&x.s, x.window, text);
        try app.check();
    }
    fn expectShown(x: *FinderTest, names: []const []const u8) !void {
        try expectEqual(names.len, x.f.shown.items.len);
        for (names, x.f.shown.items) |name, i| try expectText(name, x.f.commands[i].name);
        if (0 < names.len) try expectEqual(0, x.f.list.current.?.path()[0]) else try expect(x.f.list.current == null);
    }
    /// In the middle of a row of the list.
    fn atRow(x: *FinderTest, n: i32) [2]i32 {
        const list = x.f.list;
        const r = list.area.view.moved(list.group.widget.rect.x, list.group.widget.rect.y).moved(x.f.popover.inside.widget.rect.x, x.f.popover.inside.widget.rect.y);
        return .{ r.centerX(), r.y + n * list.row_height.? + 3 };
    }
};

test "finding a command" {
    for ([_]f32{ 1, 1.5 }, [_]bool{ false, true }) |scale, rtl| {
        var x: FinderTest = undefined;
        try x.start(scale, rtl);
        defer x.end();
        try x.open();
        const size = x.f.popover.panel.window.widget().rect;
        // All of them first, in the order of the menu.
        try x.expectShown(&.{ "Open", "Save", "Save as", "Upper", "Lower", "Unsaved", "Paste", "Wrap" });
        try expectText("Edit / Case", x.f.commands[3].path);
        try expectText("Ctrl+V", x.f.commands[6].keys);
        // The start of the name, then the start of a word in it, then the rest.
        try x.find("SA");
        try x.expectShown(&.{ "Save", "Save as", "Unsaved" });
        try x.find("as");
        try x.expectShown(&.{ "Save as", "Paste", "Upper", "Lower" });
        // The words may be in the path, in any order.
        try x.find("low edit");
        try x.expectShown(&.{"Lower"});
        try x.find("case/upp");
        try x.expectShown(&.{"Upper"});
        try x.find("xyz");
        try x.expectShown(&.{});
        // The panel stays as large as it was.
        try expect(size.eql(x.f.popover.panel.window.widget().rect));
        // Then the enter key does nothing, nor does a click on the row that says so.
        try press(&x.s, x.window, .enter, "\r");
        const at = x.atRow(0);
        try single(&x.s, &x.f.popover.panel.window, at[0], at[1], .{});
        try expect(x.f.popover.isOpen());
        try expectEqual(0, FinderTest.runs);

        try x.find("low");
        try press(&x.s, x.window, .enter, "\r");
        try expect(!x.f.popover.isOpen() and x.before.widget.isFocused());
        try expectEqual(1, FinderTest.runs);
        try expectText("&Lower", FinderTest.ran[0..FinderTest.ran_len]);
        try expectText("&Lower", x.menu.current().?.label);

        // What was typed is gone when it opens again. The keys go to other rows.
        try x.open();
        try expectText("", x.f.field.text());
        for ([_]flitz.event.Key{ .down, .down, .up, .down }) |key| try press(&x.s, x.window, key, "");
        try expectEqual(2, x.f.list.current.?.path()[0]);
        try expect(x.f.field.widget.isFocused());
        try expectEqual(1, FinderTest.runs);
        try press(&x.s, x.window, .keypad_enter, "\r");
        try expectText("Save &as", FinderTest.ran[0..FinderTest.ran_len]);

        // Escape closes it at once, without anything else.
        try x.open();
        try x.find("sa");
        try press(&x.s, x.window, .escape, "");
        // The cursor in the field elsewhere is where it was, as the command may be for what is selected there.
        try x.before.setText("abcdef");
        x.before.select(2, 4);
        for ([_]flitz.event.Key{ .escape, .enter }) |key| {
            try x.open();
            try press(&x.s, x.window, key, "");
            try expect(x.before.widget.isFocused());
            try expectText("cd", x.before.selected());
        }
        FinderTest.runs -= 1;
        try expect(!x.f.popover.isOpen() and x.window.isShown());
        try expectEqual(2, FinderTest.runs);
    }
}

test "choosing an item of a menu without opening it" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    const edit = x.menu.group.children.items[1];
    const case = edit.asGroup().?.children.items[0];
    const upper = case.asGroup().?.children.items[0];
    x.menu.choose(upper);
    try expectEqual(1, FinderTest.runs);
    try expect(x.menu.current() == upper);
    x.menu.choose(x.wrap);
    try expect(x.wrap.flags.state);
    try expectEqual(2, FinderTest.runs);
    // Not one that the user could not choose, a submenu, or something else.
    for ([_]*flitz.Widget{ edit, case, upper }) |w| {
        w.deactivate();
        x.menu.choose(upper);
        w.activate();
    }
    x.menu.choose(case);
    x.menu.choose(&x.before.widget);
    try expectEqual(2, FinderTest.runs);
}

test "clicking on a command, and what cannot be chosen" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    const panel = &x.f.popover.panel.window;
    try x.open();
    const second = x.atRow(1);
    try single(&x.s, panel, second[0], second[1], .{});
    try expect(!x.f.popover.isOpen());
    try expectText("&Save", FinderTest.ran[0..FinderTest.ran_len]);
    // Not if the button goes up somewhere else.
    try x.open();
    const field = x.f.field.widget.rect;
    try holdTo(&x.s, panel, second, .{ field.centerX(), field.centerY() });
    try mouse(&x.s, panel, field.centerX(), field.centerY(), false);
    try expect(x.f.popover.isOpen());
    try expectEqual(1, FinderTest.runs);
    x.f.popover.close();

    // Checked items change as in the menu, and tell what they are.
    for ([_]bool{ true, false }) |on| {
        try x.open();
        try x.find("wrap");
        try expectEqual(!on, x.f.commands[x.f.shown.items[0]].is_on);
        try press(&x.s, x.window, .enter, "\r");
        try expectEqual(on, x.wrap.flags.state);
    }

    // Those that the user could not choose in the menu are missing.
    x.menu.group.children.items[1].deactivate();
    x.menu.group.children.items[0].asGroup().?.children.items[0].hide();
    try x.open();
    try x.expectShown(&.{ "Save", "Save as", "Wrap" });
    x.f.popover.close();
    x.menu.widget().deactivate();
    try x.open();
    try x.expectShown(&.{});
    x.f.popover.close();
}

fn addLater(w: *flitz.Widget, data: ?*anyopaque) void {
    const menu: *flitz.Menu = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    const n: *u32 = @ptrCast(@alignCast(data.?));
    n.* += 1;
    _ = menu.add("Late", null, .{ .function = FinderTest.count }) catch |err| app.fail(err);
}

test "a menu that changes while its commands are shown" {
    var x: FinderTest = undefined;
    try x.start(1, false);
    defer x.end();
    // What is selected is gone, or is another one now.
    const file = x.menu.group.children.items[0].asGroup().?;
    try x.open();
    file.children.items[0].destroy();
    try x.window.widget().layout();
    try app.check();
    try press(&x.s, x.window, .enter, "\r");
    try expect(!x.f.popover.isOpen());
    try x.open();
    try x.expectShown(&.{ "Save", "Save as", "Upper", "Lower", "Unsaved", "Paste", "Wrap" });
    try file.children.items[0].copyLabel("Delete everything");
    try press(&x.s, x.window, .enter, "\r");
    try x.open();
    file.children.items[0].deactivate();
    try press(&x.s, x.window, .enter, "\r");
    try expectEqual(0, FinderTest.runs);
    file.children.items[0].activate();

    // Items that are made only when the menu opens.
    var filled: u32 = 0;
    x.menu.fills = .{ .function = addLater, .data = &filled };
    try x.open();
    try expectEqual(1, filled);
    try x.find("late");
    try press(&x.s, x.window, .enter, "\r");
    try expectEqual(1, filled);
    try expectText("Late", FinderTest.ran[0..FinderTest.ran_len]);
}

fn destroyParent(w: *flitz.Widget, data: ?*anyopaque) void {
    FinderTest.count(w, null);
    const f: *flitz.CommandFinder = @ptrCast(@alignCast(data.?));
    f.group.widget.destroy();
}

test "commands that destroy what found them, and a key that is held" {
    for ([_]bool{ false, true }) |clicks| {
        var x: FinderTest = undefined;
        try x.start(1, false);
        defer x.end();
        const first = x.menu.group.children.items[0].asGroup().?.children.items[0];
        first.callback = .{ .function = destroyParent, .data = x.f };
        // The key that opens it is still down.
        try expect(x.f.popover.button.widget.takeFocus());
        try press(&x.s, x.window, .enter, "\r");
        try expect(x.f.popover.isOpen());
        try x.s.headless.post(x.window, .{ .key = .{ .key = .enter, .down = true, .repeated = true } });
        try app.check();
        try expect(x.f.popover.isOpen());
        try expectEqual(0, FinderTest.runs);
        const at = x.atRow(0);
        if (clicks) try single(&x.s, &x.f.popover.panel.window, at[0], at[1], .{}) else try press(&x.s, x.window, .enter, "\r");
        try expectEqual(1, FinderTest.runs);
        try app.check();
    }
}

test "a meter with colored ranges" {
    for ([_]bool{ false, true }) |upright| for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.right_to_left = rtl;
        const window: *flitz.Window = try .create(130, 130, "test");
        defer window.destroy();
        const m: *flitz.Meter = try .create(if (upright) .vertical else .horizontal, &window.group, if (upright) .init(0, 0, 20, 104) else .init(0, 0, 104, 20), "");
        try m.widget.setStyle(.box, &flitz.boxes.none.symbol);
        try m.widget.setStyle(.color, .white);
        m.widget.rect = if (upright) .init(0, 0, 20, 100) else .init(0, 0, 100, 20);
        // In any order.
        try m.setZones(&.{ .{ .from = 90, .color = .red }, .{ .from = 50, .color = .blue } });
        try window.show();
        const Look = struct {
            fn at(w: *flitz.Window, up: bool, place: i32) u32 {
                const n: u32 = @intCast(place);
                return if (up) w.surface.at(10, 99 - n) else w.surface.at(n, 10);
            }
        };
        const first = m.widget.style.get(.selection_color);
        for ([_]f64{ 95, 60, 20, 0, -std.math.inf(f64), std.math.inf(f64), 100 }) |v| {
            m.setValue(v);
            try app.check();
            for ([_]i32{ 1, 48, 51, 88, 91, 98 }, [_]flitz.Color{ first, first, .blue, .blue, .red, .red }) |place, color| {
                const want = if (@as(f64, @floatFromInt(place)) < v) color else color.lerp(.white, 0.75);
                try expectEqual(want.pixel(), Look.at(window, upright, place));
            }
        }
        // What is no number changes nothing.
        m.setValue(std.math.nan(f64));
        try expectEqual(100, m.value);
        // A range without a length is empty, and shows no scale.
        m.shows_scale = true;
        m.setRange(5, 5);
        try app.check();
        // All zones begin at its start, so the last one has all of it.
        try expectEqual(flitz.Color.red.lerp(.white, 0.75).pixel(), Look.at(window, upright, 50));
        m.setRange(-std.math.inf(f64), std.math.inf(f64));
        try app.check();
        // Whole blocks, with gaps between them. A zone begins with a block.
        m.shows_scale = false;
        m.setRange(0, 100);
        m.blocks = true;
        m.setValue(50);
        try app.check();
        for ([_]i32{ 0, 5, 49, 54 }) |place| try expectEqual(first.pixel(), Look.at(window, upright, place));
        for ([_]i32{ 6, 13, 55 }) |place| try expectEqual(0xffffff, Look.at(window, upright, place));
        try expectEqual(flitz.Color.blue.lerp(.white, 0.75).pixel(), Look.at(window, upright, 57));
    };
}

test "the mark at the highest place of a meter" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(130, 40, "test");
    defer window.destroy();
    const m: *flitz.Meter = try .create(.horizontal, &window.group, .init(0, 0, 100, 20), "");
    try m.widget.setStyle(.box, &flitz.boxes.none.symbol);
    const mark = m.widget.style.get(.text_color).pixel();
    // Without it nothing stays, and nothing wakes the program.
    m.setValue(-50);
    m.setValue(-60);
    try expectEqual(-60, m.highest());
    m.setRange(0, 100);
    m.hold = 0.15;
    m.setValue(80);
    try window.show();
    m.setValue(30);
    m.setValue(40);
    try app.check();
    try expectEqual(80, m.highest());
    try expect(m.is_waiting);
    try expectEqual(mark, window.surface.at(79, 10));
    try expect(window.surface.at(81, 10) != mark and window.surface.at(76, 10) != mark);
    // A higher one stays longer than the first would have.
    m.setValue(90);
    const since = app.now();
    m.setValue(10);
    while (m.is_waiting and app.now() < since + 5 * std.time.ns_per_s) try app.wait(0.02);
    try expect(140 * std.time.ns_per_ms < app.now() - since);
    try expect(!m.is_waiting);
    try expectEqual(10, m.highest());
    try expect(window.surface.at(89, 10) != mark);
    // It is as long at the highest place as the value is there, and then the time begins.
    m.setValue(70);
    const until = app.now() + 200 * std.time.ns_per_ms;
    while (app.now() < until) try app.wait(0.05);
    m.setValue(20);
    try expectEqual(70, m.highest());
}

test "the scale of a meter" {
    for ([_]f32{ 1, 1.5 }) |scale| for ([_]f32{ 12, 24 }) |size| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(0, 0, "test");
        defer window.destroy();
        const g = &window.group;
        const plain: *flitz.Meter = try .create(.horizontal, g, .{}, "");
        const lower: *flitz.Meter = try .create(.horizontal, g, .{}, "");
        const upright: *flitz.Meter = try .create(.vertical, g, .{}, "");
        for ([_]*flitz.Meter{ plain, lower, upright }) |m| try m.widget.setStyle(.label_size, size);
        lower.shows_scale = true;
        upright.shows_scale = true;
        const digits = try app.fonts.width(lower.widget.style.get(.label_font), size, "100");
        // It takes the room of the numbers below or beside the bar.
        const a = try plain.widget.measure();
        const b = try lower.widget.measure();
        try expect(@as(f32, @floatFromInt(a.h)) + size <= @as(f32, @floatFromInt(b.h)));
        try expect(@as(f32, @floatFromInt(a.h)) + digits <= @as(f32, @floatFromInt((try upright.widget.measure()).w)));
        // Longer numbers need more.
        lower.setRange(0, 1e9);
        try expect(b.w < (try lower.widget.measure()).w);
        try g.setLayout(layout.column(&.{ fixed(plain), fixed(lower), fixed(upright) }), .{});
        try window.show();
        try app.check();
        for ([_]*flitz.Meter{ lower, upright }) |m| try expectEqual(try m.widget.measure(), flitz.Widget.Size{ .w = @min(m.widget.rect.w, (try m.widget.measure()).w), .h = m.widget.rect.h });
    };
}

const Renamed = struct {
    things: Things,
    names: [30][]const u8 = undefined,
    kept: std.heap.ArenaAllocator,
    asked: usize = 0,
    view: *flitz.IconView = undefined,
    does: enum { keep, sort, remove_all } = .keep,

    fn source(r: *Renamed) flitz.IconView.Source {
        r.things.names = &r.names;
        return .{ .context = r, .vtable = &.{ .count = number, .item = item, .rename = rename } };
    }
    fn number(context: *anyopaque) usize {
        const r: *Renamed = @ptrCast(@alignCast(context));
        return r.things.count;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const r: *Renamed = @ptrCast(@alignCast(context));
        const name = r.names[i];
        return .{ .name = name, .read_only = i == 3, .stem = std.mem.findScalar(u8, name, '.') };
    }
    fn rename(context: *anyopaque, i: usize, name: []const u8) error{OutOfMemory}!bool {
        const r: *Renamed = @ptrCast(@alignCast(context));
        r.asked += 1;
        if (std.mem.findScalar(u8, name, '/') != null) return false;
        const new = try r.kept.allocator().dupe(u8, name);
        r.names[i] = new;
        switch (r.does) {
            .keep => {},
            // To the end.
            .sort => {
                const all = r.names[0..r.things.count];
                std.mem.copyForwards([]const u8, all[i .. all.len - 1], all[i + 1 ..]);
                all[all.len - 1] = new;
                try r.view.itemsChanged();
                _ = r.view.selectOnly(all.len - 1);
            },
            .remove_all => {
                r.things.count = 0;
                try r.view.itemsChanged();
            },
        }
        return true;
    }
};

test "renaming pictures" {
    for ([_]f32{ 1, 1.5 }, [_]bool{ false, true }, [_]bool{ false, true }) |scale, rtl, multiple| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        app.right_to_left = rtl;
        const window: *flitz.Window = try .create(400, 300, "test");
        defer window.destroy();
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 400, 250), "");
        const w = &v.group.widget;
        const other: *flitz.Input = try .create(&window.group, .init(10, 260, 100, 25), "");
        v.picture_size = 30;
        v.name_length = 6;
        v.multiple = multiple;
        var r: Renamed = .{ .things = .{ .count = 30 }, .kept = .init(testing.allocator), .view = v };
        defer r.kept.deinit();
        for (&r.names, 0..) |*name, i| name.* = try std.fmt.allocPrint(r.kept.allocator(), "p{d}.jpg", .{i});
        try v.setSource(r.source());
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        calls = 0;
        const click = struct {
            fn on(setup: *Setup, view: *flitz.IconView, i: usize) !void {
                const at = middleOf(view, i);
                try single(setup, view.group.widget.topWindow().?, at[0], at[1], .{});
            }
        }.on;

        // Nothing to rename.
        try expect(w.takeFocus());
        try press(&s, window, .f2, "");
        try expect(v.renaming == null and v.editor == null);
        try click(&s, v, 1);
        try expectEqual(1, calls);
        try press(&s, window, .f2, "");
        try expectEqual(1, v.renaming.?);
        const field = v.editor.?;
        try expect(field.widget.isFocused());
        // Without the ending, so that typing keeps that.
        try expectText("p1", field.selected());
        // Over the name, below the picture.
        const plate = v.onScreen(v.plateOf(1));
        try expect(plate.y + v.sizes.pad + v.sizes.picture <= field.widget.rect.y + 1);
        try expect(field.widget.rect.bottom() <= plate.bottom() + v.sizes.gap);
        try expect(v.area.view.eql(v.area.view.merge(field.widget.rect)));
        try typeText(&s, window, "new");
        // Drawing only the field looks like drawing all.
        const alone = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(alone);
        window.widget().redraw();
        try app.check();
        try testing.expectEqualSlices(u32, alone, window.surface.pixels);
        try press(&s, window, .enter, "\r");
        try expectText("new.jpg", r.names[1]);
        try expect(v.renaming == null and !field.widget.visible() and w.isFocused());

        // Escape keeps the old one, and does nothing else.
        try press(&s, window, .f2, "");
        try typeText(&s, window, "zzz");
        try press(&s, window, .escape, "");
        try expect(v.renaming == null and window.isShown());
        try expectText("new.jpg", r.names[1]);
        // Nothing is told if nothing has changed.
        try press(&s, window, .f2, "");
        try press(&s, window, .enter, "\r");
        try expectEqual(1, r.asked);
        try expectEqual(1, calls);

        // The next ones, without the one that is read only.
        try press(&s, window, .f2, "");
        try press(&s, window, .tab, "\t");
        try expectEqual(2, v.renaming.?);
        try expectSelected(v, &.{2});
        try expectEqual(2, calls);
        try typeText(&s, window, "two");
        try press(&s, window, .tab, "\t");
        try expectEqual(4, v.renaming.?);
        try expectText("two.jpg", r.names[2]);
        try hold(&s, window, .tab, .{ .shift = true });
        try expectEqual(2, v.renaming.?);
        try expect(try v.stopRename(false));
        try expect(!try v.startRename(3) and !try v.startRename(30));
        // At the end there is no other.
        try expect(try v.startRename(29));
        try app.check();
        try expect(v.area.view.eql(v.area.view.merge(field.widget.rect)));
        try press(&s, window, .tab, "\t");
        try expect(v.renaming == null and w.isFocused());

        // One that cannot be used. The field stays, until the user goes elsewhere.
        try expect(try v.startRename(5));
        try typeText(&s, window, "a/b");
        for ([_]flitz.event.Key{ .enter, .tab }) |key| {
            try press(&s, window, key, "");
            try expectEqual(5, v.renaming.?);
            try expect(field.widget.isFocused());
        }
        try single(&s, window, 60, 270, .{});
        try expect(v.renaming == null and other.widget.isFocused());
        try expectText("p5.jpg", r.names[5]);
        // A good one is kept then, also with a click on another item.
        try expect(try v.startRename(5));
        try typeText(&s, window, "five");
        try single(&s, window, 60, 270, .{});
        try expectText("five.jpg", r.names[5]);
        try expect(try v.startRename(5));
        try typeText(&s, window, "V");
        try click(&s, v, 6);
        try expectText("V.jpg", r.names[5]);
        try expectEqual(6, v.current.?);
        // A click in the field only puts the cursor there.
        try expect(try v.startRename(5));
        try app.check();
        const inside = field.widget.rect;
        try single(&s, window, inside.centerX(), inside.centerY(), .{});
        try expectEqual(5, v.renaming.?);
        try expectText("", field.selected());

        // It waits while the window does not have the keyboard.
        try typeText(&s, window, "x");
        const typed = try testing.allocator.dupe(u8, field.text());
        defer testing.allocator.free(typed);
        try s.headless.post(window, .focus_out);
        try app.check();
        try expectEqual(5, v.renaming.?);
        try s.headless.post(window, .focus_in);
        try app.check();
        try expect(field.widget.isFocused());
        try expectText(typed, field.text());

        // It stays with its item.
        try v.itemsRemoved(0, 2);
        try expectEqual(3, v.renaming.?);
        try v.itemsInserted(1, 2);
        try expectEqual(5, v.renaming.?);
        try app.check();
        try v.itemsRemoved(5, 1);
        try expect(v.renaming == null and w.isFocused());
        try v.itemsInserted(5, 1);

        // Another order, and none at all.
        r.does = .sort;
        try expect(try v.startRename(7));
        try typeText(&s, window, "last");
        try press(&s, window, .enter, "\r");
        try expect(v.renaming == null);
        try expectEqual(29, v.current.?);
        try expectText("last.jpg", r.names[29]);
        r.does = .remove_all;
        try expect(try v.startRename(7));
        try typeText(&s, window, "none");
        try press(&s, window, .tab, "\t");
        try expect(v.renaming == null and v.count == 0);
        try app.check();
    }
}

test "renaming what has a long name, or none, or is hidden" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 300, 200), "");
    v.picture_size = 30;
    v.name_length = 6;
    const names = [_][]const u8{ "A name that has no room below its picture", "\u{e4}\u{f6}", "" };
    var things: Renamed = .{ .things = .{ .count = 3 }, .kept = .init(testing.allocator), .view = v };
    defer things.kept.deinit();
    @memcpy(things.names[0..3], &names);
    try v.setSource(things.source());
    try window.show();
    try s.headless.post(window, .focus_in);
    for (0..3) |i| {
        try expect(try v.startRename(i));
        try app.check();
        const r = v.editor.?.widget.rect;
        try expect(v.area.view.eql(v.area.view.merge(r)));
        try expect(if (i == 0) v.sizes.plate.w + 50 < r.w else r.w == v.sizes.plate.w);
        try expectText(names[i], v.editor.?.selected());
    }
    // What was typed is not lost when it is hidden.
    try typeText(&s, window, "typed");
    v.group.widget.hide();
    try app.check();
    try expectText("typed", things.names[2]);
    v.group.widget.show();
    // Without names there is nothing to edit.
    v.names = false;
    v.group.widget.relayout();
    try expect(!try v.startRename(1));
    v.names = true;
    v.group.widget.deactivate();
    try expect(!try v.startRename(1));
    v.group.widget.activate();
    try expect(try v.startRename(1));
    v.names = false;
    v.group.widget.relayout();
    try app.check();
    try expect(v.renaming == null);
    v.names = true;
    // There are fewer now. The program is not asked for one that is gone.
    try expect(try v.startRename(2));
    try typeText(&s, window, "more");
    const times = things.asked;
    things.things.count = 1;
    try v.itemsChanged();
    try expect(v.renaming == null and try v.stopRename(true));
    try expectEqual(times, things.asked);
}

/// An IconView with a list that can become shorter and longer.
const Shelf = struct {
    view: *flitz.IconView = undefined,
    list: std.ArrayList(u8) = .empty,
    asked: usize = 0,
    /// The least place where others may go.
    first: usize = 0,
    things: Things = .{ .count = 0 },
    name: [4]u8 = undefined,

    fn from(context: *anyopaque) *Shelf {
        return @ptrCast(@alignCast(context));
    }
    fn start(a: *Shelf, window: *flitz.Window, x: i32, numbers: []const u8) !void {
        try a.list.appendSlice(testing.allocator, numbers);
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 10, 10), "");
        a.view = v;
        v.picture_size = 30;
        v.name_length = 4;
        v.multiple = true;
        v.moving = .{ .context = a, .move = move };
        v.receiving = .{ .context = a, .receive = receive, .accepts = accepts };
        v.group.widget.when = .{ .release = true };
        v.group.widget.setCallback(countCall, null);
        try v.setSource(.{ .context = a, .vtable = &.{ .count = number, .item = item, .picture = picture } });
        v.wanted_columns = 3;
        v.wanted_rows = 3;
        const size = try v.group.widget.measure();
        v.group.widget.resize(.init(x, 0, size.w, size.h));
    }
    fn number(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const a = from(context);
        return .{ .name = std.fmt.bufPrint(&a.name, "{d}", .{a.list.items[i]}) catch unreachable };
    }
    fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const a = from(context);
        a.asked += 1;
        a.things.side = 30;
        return a.things.imageOf(a.list.items[i]);
    }
    fn move(context: *anyopaque, v: *flitz.IconView, to: usize) app.Error!void {
        try v.moveSelected(u8, from(context).list.items, to);
    }
    fn accepts(context: *anyopaque, _: *flitz.IconView, other: flitz.RowList, to: usize) bool {
        return other == .icons and from(context).first <= to;
    }
    fn receive(context: *anyopaque, v: *flitz.IconView, other: flitz.RowList, to: usize) app.Error!void {
        const theirs = from(other.icons.source.?.context);
        try v.takeSelected(u8, testing.allocator, &from(context).list, other.icons, &theirs.list, to);
    }
    /// Also that each picture belongs to its item.
    fn expectItems(a: *Shelf, wanted: []const u8) !void {
        try testing.expectEqualSlices(u8, wanted, a.list.items);
        try app.check();
        const v = a.view;
        try expectEqual(wanted.len, v.count);
        for (0..v.count) |i| {
            const r = v.onScreen(v.plateOf(i));
            if (!v.area.view.eql(v.area.view.merge(r))) continue;
            const o = v.group.widget.rect;
            try expectEqual(Things.pixelOf(a.list.items[i]), v.group.widget.topWindow().?.surface.at(@intCast(o.x + r.centerX()), @intCast(o.y + r.y + v.sizes.pad + 15)));
        }
    }
    /// In the window, left or right of the middle of an item, in the order of reading.
    fn beside(a: *const Shelf, i: usize, after: bool) [2]i32 {
        const r = a.view.onScreen(a.view.plateOf(i));
        const o = a.view.group.widget.rect;
        return .{ o.x + r.centerX() + @as(i32, if (after != app.right_to_left) 12 else -12), o.y + r.centerY() };
    }
};

const Shelves = struct {
    s: Setup = undefined,
    window: *flitz.Window = undefined,
    a: Shelf = .{},
    b: Shelf = .{},

    fn start(p: *Shelves, a: []const u8, b: []const u8) !void {
        try p.s.start();
        errdefer flitz.deinit();
        p.window = try .create(500, 400, "test");
        try p.a.start(p.window, 0, a);
        try p.b.start(p.window, 250, b);
        try p.window.show();
        try p.s.headless.post(p.window, .focus_in);
        try app.check();
        calls = 0;
    }
    fn end(p: *Shelves) void {
        p.window.destroy();
        p.a.list.deinit(testing.allocator);
        p.b.list.deinit(testing.allocator);
        flitz.deinit();
    }
};

test "dragging pictures to another view" {
    for ([_]bool{ false, true }) |rtl| {
        var p: Shelves = .{};
        try p.start(&.{ 0, 1, 2, 3, 4, 5 }, &.{ 10, 11, 12, 13 });
        defer p.end();
        app.setRightToLeft(rtl);
        try app.check();
        const a = p.a.view;
        const b = p.b.view;
        const w = p.window;
        try p.a.expectItems(&.{ 0, 1, 2, 3, 4, 5 });
        try p.b.expectItems(&.{ 10, 11, 12, 13 });

        // Three, two of them together. The line is only in the other view.
        _ = a.selectOnly(1);
        for ([_]usize{ 2, 4 }) |i| _ = a.setSelected(i, true);
        a.setCurrent(4);
        const asked_before = .{ p.a.asked, p.b.asked };
        const to = p.b.beside(1, true);
        try holdTo(&p.s, w, p.a.beside(1, true), to);
        try expect(a.landing == null);
        try expectEqual(2, b.landing.?.to);
        const line = b.onScreen(b.landingLine(b.landing.?));
        try expectEqual(b.group.widget.style.get(.selection_color).pixel(), w.surface.at(@intCast(b.group.widget.rect.x + line.x), @intCast(line.centerY())));
        try expectEqual(0, calls);
        try mouse(&p.s, w, to[0], to[1], false);
        try p.a.expectItems(&.{ 0, 3, 5 });
        try p.b.expectItems(&.{ 10, 11, 1, 2, 4, 12, 13 });
        try expectSelected(b, &.{ 2, 3, 4 });
        try expectSelected(a, &.{});
        try expectEqual(2, b.current.?);
        try expect(b.group.widget.isFocused());
        try expect(a.landing == null and b.landing == null and a.push == .nothing);
        // Each has told it once, and the pictures have come along.
        try expectEqual(2, calls);
        try expectEqual(asked_before[0], p.a.asked);
        try expectEqual(asked_before[1], p.b.asked);

        // It still works within one view, also after the mouse was over the other.
        const back = p.a.beside(2, true);
        try holdTo(&p.s, w, p.a.beside(0, true), to);
        try expect(b.landing != null and a.landing == null);
        try moveTo(&p.s, w, back[0], back[1]);
        try expect(b.landing == null);
        try expectEqual(3, a.landing.?.to);
        try mouse(&p.s, w, back[0], back[1], false);
        try p.a.expectItems(&.{ 3, 5, 0 });

        // The escape key, and a place that is refused.
        try holdTo(&p.s, w, p.a.beside(0, true), to);
        try press(&p.s, w, .escape, "");
        try expect(b.landing == null and w.isShown());
        try moveTo(&p.s, w, to[0], to[1]);
        try mouse(&p.s, w, to[0], to[1], false);
        p.b.first = 3;
        try holdTo(&p.s, w, p.a.beside(0, true), to);
        try expect(b.landing == null);
        try mouse(&p.s, w, to[0], to[1], false);
        try p.a.expectItems(&.{ 3, 5, 0 });
        p.b.first = 0;

        // All that are there, and into the empty view again.
        for (0..3) |i| _ = a.setSelected(i, true);
        const start = p.b.beside(0, false);
        try carry(&p.s, w, p.a.beside(0, true), start, .{});
        try p.b.expectItems(&.{ 3, 5, 0, 10, 11, 1, 2, 4, 12, 13 });
        try p.a.expectItems(&.{});
        _ = b.selectOnly(3);
        const empty = [2]i32{ a.area.view.centerX(), a.area.view.centerY() };
        try holdTo(&p.s, w, p.b.beside(3, true), empty);
        try expectEqual(0, a.landing.?.to);
        try mouse(&p.s, w, empty[0], empty[1], false);
        try p.a.expectItems(&.{10});
        try expectEqual(0, a.current.?);

        // Pictures of another size are asked for again.
        b.picture_size = 40;
        b.group.widget.relayout();
        try app.check();
        const before = p.b.asked;
        try carry(&p.s, w, p.a.beside(0, true), p.b.beside(0, false), .{});
        try expect(before < p.b.asked);
        try p.b.expectItems(&.{ 10, 3, 5, 0, 11, 1, 2, 4, 12, 13 });
        app.setRightToLeft(false);
    }
}

test "pictures for another view with the keyboard" {
    var p: Shelves = .{};
    try p.start(&.{ 0, 1, 2, 3 }, &.{ 10, 11 });
    defer p.end();
    const a = p.a.view;
    const b = p.b.view;
    const w = p.window;
    // Nothing is selected.
    try expect(a.group.widget.takeFocus());
    try hold(&p.s, w, key_x, ctrl);
    try hold(&p.s, w, key_v, ctrl);
    _ = a.selectOnly(1);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(0);
    // The line shows where, before the keys are pressed.
    try app.check();
    const line = b.onScreen(b.landingLine(.{ .to = 1, .at_end = true }));
    const at = [2]u32{ @intCast(b.group.widget.rect.x + line.x), @intCast(line.y + 1) };
    const blue = b.group.widget.style.get(.selection_color).pixel();
    try expectEqual(blue, w.surface.at(at[0], at[1]));
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{ 0, 2, 3 });
    try p.b.expectItems(&.{ 10, 1, 11 });
    try expect(blue != w.surface.at(at[0], at[1]));
    // In front of the current one. Then nothing waits any longer.
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(2);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(0);
    try hold(&p.s, w, key_v, .{ .ctrl = true, .shift = true });
    try p.b.expectItems(&.{ 3, 10, 1, 11 });
    try hold(&p.s, w, key_v, ctrl);
    try p.b.expectItems(&.{ 3, 10, 1, 11 });
    // The escape key, from the other view.
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(0);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    try press(&p.s, w, .escape, "");
    try expect(w.isShown());
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{ 0, 2 });
    // Behind the last one if none is current, and into an empty one.
    try expect(a.group.widget.takeFocus());
    for (0..2) |i| _ = a.setSelected(i, true);
    try hold(&p.s, w, key_x, ctrl);
    try expect(b.group.widget.takeFocus());
    b.setCurrent(null);
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{});
    try p.b.expectItems(&.{ 3, 10, 1, 11, 0, 2 });
    _ = b.selectOnly(5);
    try hold(&p.s, w, key_x, ctrl);
    try expect(a.group.widget.takeFocus());
    try hold(&p.s, w, key_v, ctrl);
    try p.a.expectItems(&.{2});
}

test "another view for pictures scrolls, and may go away" {
    var p: Shelves = .{};
    var many: [60]u8 = undefined;
    for (&many, 0..) |*one, i| one.* = @intCast(i + 10);
    try p.start(&.{ 0, 1, 2 }, &many);
    defer p.end();
    const a = p.a.view;
    const b = p.b.view;
    const w = p.window;
    const o = b.group.widget.rect;
    const near = [2]i32{ o.x + b.area.view.centerX(), o.y + b.area.view.bottom() - 3 };
    try holdTo(&p.s, w, p.a.beside(0, true), near);
    const until = app.now() + 20 * std.time.ns_per_s;
    while (b.area.y < b.area.content.h - b.area.view.h and app.now() < until) try app.wait(0.02);
    try expectEqual(b.area.content.h - b.area.view.h, b.area.y);
    try expectEqual(0, a.area.y);
    try mouse(&p.s, w, near[0], near[1], false);
    try expect(57 < b.current.?);
    try expectEqual(0, p.b.list.items[b.current.?]);
    try expectEqual(61, b.count);
    try app.check();

    // Something else happens to the other view while the mouse is over it.
    const to = [2]i32{ near[0], o.y + 40 };
    try holdTo(&p.s, w, p.a.beside(0, true), to);
    try expect(b.landing != null);
    b.group.widget.hide();
    try app.check();
    try expect(b.landing == null);
    try mouse(&p.s, w, to[0], to[1], false);
    try expectEqual(2, a.count);
    b.group.widget.show();
    try app.check();
    // The one with the items is hidden.
    try holdTo(&p.s, w, p.a.beside(0, true), to);
    try expect(b.landing != null);
    a.group.widget.hide();
    try app.check();
    try expect(b.landing == null);
    try mouse(&p.s, w, to[0], to[1], false);
    a.group.widget.show();
    try app.check();
    // Without "moving" nothing goes, and without "receiving" nothing comes.
    const receiving = b.receiving;
    b.receiving = null;
    try carry(&p.s, w, p.a.beside(0, true), to, .{});
    b.receiving = receiving;
    try expectEqual(2, a.count);
    try holdTo(&p.s, w, p.a.beside(0, true), to);
    try expect(b.landing != null);
    b.group.widget.destroy();
    try app.check();
    try mouse(&p.s, w, to[0], to[1], false);
    try expectEqual(2, a.count);
    // Taken with the keyboard, and then its view is gone.
    var c: Shelf = .{};
    defer c.list.deinit(testing.allocator);
    try c.start(w, 250, &.{20});
    try app.check();
    try expect(a.group.widget.takeFocus());
    _ = a.selectOnly(0);
    try hold(&p.s, w, key_x, ctrl);
    a.group.widget.destroy();
    try expect(c.view.group.widget.takeFocus());
    try hold(&p.s, w, key_v, ctrl);
    try c.expectItems(&.{20});
}

test "pictures and the rows of a table" {
    var p: Shelves = .{};
    try p.start(&.{ 1, 2, 3 }, &.{});
    defer p.end();
    const v = p.a.view;
    const w = p.window;
    p.b.view.group.widget.hide();
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(&w.group, .init(250, 0, 240, 300), 3);
    const t = orders.table;
    const Own = struct {
        var shelf: *Shelf = undefined;
        var all: *Orders = undefined;
        fn move(_: *anyopaque, table: *flitz.Table, to: usize) app.Error!void {
            try table.moveSelected(Orders.Order, all.list.items, to);
        }
        fn toTable(_: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) app.Error!void {
            const i = other.icons.nextSelected(0).?;
            try all.list.insert(testing.allocator, to, .{ .number = shelf.list.orderedRemove(i) });
            try other.icons.itemsRemoved(i, 1);
            try table.rowsInserted(to, 1);
            _ = table.selectOnly(to);
        }
        fn toView(_: *anyopaque, view: *flitz.IconView, other: flitz.RowList, to: usize) app.Error!void {
            const i = other.table.nextSelected(0).?;
            try shelf.list.insert(testing.allocator, to, @intCast(all.list.orderedRemove(i).number));
            try other.table.rowsRemoved(i, 1);
            try view.itemsInserted(to, 1);
            _ = view.selectOnly(to);
        }
    };
    Own.shelf = &p.a;
    Own.all = &orders;
    for (orders.list.items, 50..) |*order, i| order.number = @intCast(i);
    t.row_height = 24;
    t.moving = .{ .context = &orders, .move = Own.move };
    t.receiving = .{ .context = &orders, .receive = Own.toTable };
    try app.check();
    const x = 250 + t.area.view.x + 8;
    const y = t.area.view.y + 12;
    // The view only takes items of views at first.
    _ = t.selectOnly(0);
    try holdTo(&p.s, w, .{ x, y }, p.a.beside(0, true));
    try expect(v.landing == null);
    try mouse(&p.s, w, p.a.beside(0, true)[0], p.a.beside(0, true)[1], false);
    try expectEqual(3, t.count);
    v.receiving = .{ .context = &p.a, .receive = Own.toView };
    try carry(&p.s, w, .{ x, y }, p.a.beside(0, true), .{});
    try p.a.expectItems(&.{ 1, 50, 2, 3 });
    try expectEqual(2, t.count);
    _ = v.selectOnly(3);
    try holdTo(&p.s, w, p.a.beside(3, true), .{ x, y + 5 });
    try expectEqual(1, t.landing.?.to);
    try mouse(&p.s, w, x, y + 5, false);
    try p.a.expectItems(&.{ 1, 50, 2 });
    for ([_]u32{ 51, 3, 52 }, orders.list.items) |number, order| try expectEqual(number, order.number);
}

/// An IconView whose items have a number each, as their name and as the color of the picture.
const Album = struct {
    view: *flitz.IconView = undefined,
    list: [40]u8 = undefined,
    count: usize = 0,
    asked: usize = 0,
    moves: usize = 0,
    /// Nothing may go in front of the first ones.
    fixed: usize = 0,
    does: enum { list, itself } = .list,
    things: Things = .{ .count = 0 },
    name: [4]u8 = undefined,

    fn start(a: *Album, window: *flitz.Window, columns: i32, rows: i32, n: usize) !void {
        a.count = n;
        for (&a.list, 0..) |*one, i| one.* = @intCast(i);
        const v: *flitz.IconView = try .create(&window.group, .init(0, 0, 10, 10), "");
        a.view = v;
        v.picture_size = 30;
        v.name_length = 4;
        v.moving = .{ .context = a, .move = move, .accepts = accepts };
        try v.setSource(.{ .context = a, .vtable = &.{ .count = number, .item = item, .picture = picture } });
        v.wanted_columns = @intCast(columns);
        v.wanted_rows = @intCast(rows);
        const size = try v.group.widget.measure();
        v.group.widget.resize(.init(0, 0, size.w, size.h));
    }
    fn number(context: *anyopaque) usize {
        const a: *Album = @ptrCast(@alignCast(context));
        return a.count;
    }
    fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const a: *Album = @ptrCast(@alignCast(context));
        return .{ .name = std.fmt.bufPrint(&a.name, "{d}", .{a.list[i]}) catch unreachable };
    }
    fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const a: *Album = @ptrCast(@alignCast(context));
        a.asked += 1;
        a.things.side = 30;
        return a.things.imageOf(a.list[i]);
    }
    fn accepts(context: *anyopaque, _: *flitz.IconView, to: usize) bool {
        const a: *Album = @ptrCast(@alignCast(context));
        return a.fixed <= to;
    }
    fn move(context: *anyopaque, v: *flitz.IconView, to: usize) app.Error!void {
        const a: *Album = @ptrCast(@alignCast(context));
        a.moves += 1;
        if (a.does == .list) return v.moveSelected(u8, a.list[0..a.count], to);
        // Only for one item.
        const at = v.nextSelected(0).?;
        const one = a.list[at];
        std.mem.copyForwards(u8, a.list[at .. a.count - 1], a.list[at + 1 .. a.count]);
        const then = if (at < to) to - 1 else to;
        std.mem.copyBackwards(u8, a.list[then + 1 .. a.count], a.list[then .. a.count - 1]);
        a.list[then] = one;
        try v.itemsMoved(to);
    }
    fn expectOrder(a: *Album, wanted: []const u8) !void {
        try testing.expectEqualSlices(u8, wanted, a.list[0..wanted.len]);
        // The pictures have gone with them.
        const v = a.view;
        for (0..a.count) |i| {
            const p = middleOf(v, i);
            const r = v.onScreen(v.plateOf(i));
            if (!v.area.view.eql(v.area.view.merge(r))) continue;
            const y = r.y + v.sizes.pad + 15;
            try expectEqual(Things.pixelOf(a.list[i]), v.group.widget.topWindow().?.surface.at(@intCast(p[0]), @intCast(y)));
        }
    }
    /// Left or right of the middle of an item, in the order of reading.
    fn beside(a: *const Album, i: usize, after: bool) [2]i32 {
        const p = middleOf(a.view, i);
        return .{ if (after != app.right_to_left) p[0] + 12 else p[0] - 12, p[1] };
    }
};

test "putting pictures in another order" {
    for ([_]bool{ false, true, false, true }, [_]bool{ false, false, true, true }) |rtl, multiple| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(400, 400, "test");
        defer window.destroy();
        var a: Album = .{};
        try a.start(window, 3, 3, 8);
        const v = a.view;
        v.multiple = multiple;
        try v.itemsChanged();
        const w = &v.group.widget;
        w.setCallback(countCall, null);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        try expectEqual(3, v.columns);
        try a.expectOrder(&.{ 0, 1, 2, 3, 4, 5, 6, 7 });
        const asked_before = a.asked;

        // To the right, and the line is at the end of the first row.
        try holdTo(&s, window, middleOf(v, 0), a.beside(2, true));
        try expect(v.push == .move);
        try expectEqual(3, v.landing.?.to);
        try expect(v.landing.?.at_end);
        const line = v.onScreen(v.landingLine(v.landing.?));
        try expectEqual(v.onScreen(v.plateOf(2)).y, line.y + @divTrunc(v.sizes.gap, 2));
        try expect(if (rtl) line.x < v.onScreen(v.plateOf(2)).x else v.onScreen(v.plateOf(2)).right() < line.right());
        try expectEqual(w.style.get(.selection_color).pixel(), window.surface.at(@intCast(line.x), @intCast(line.centerY())));
        // The same place in the list, but at the start of the next row.
        const next = a.beside(3, false);
        try moveTo(&s, window, next[0], next[1]);
        try expectEqual(3, v.landing.?.to);
        try expect(!v.landing.?.at_end);
        try expect(line.y < v.onScreen(v.landingLine(v.landing.?)).y);
        try mouse(&s, window, next[0], next[1], false);
        try expect(v.push == .nothing and v.landing == null);
        try a.expectOrder(&.{ 1, 2, 0, 3, 4, 5, 6, 7 });
        try expectSelected(v, &.{2});
        try expectEqual(2, v.current.?);

        // Beside itself it stays, and there is no line.
        for ([_][2]i32{ a.beside(2, false), a.beside(2, true), a.beside(1, true), a.beside(3, false) }) |to| {
            const before = a.moves;
            try holdTo(&s, window, middleOf(v, 2), to);
            try expect(v.push == .move and v.landing == null);
            try mouse(&s, window, to[0], to[1], false);
            try expectEqual(before, a.moves);
        }
        // To the end, below the last one and also far below the view.
        for ([_]i32{ v.onScreen(v.plateOf(7)).bottom() - 2, 390 }) |y| {
            const at = middleOf(v, 0);
            const x = a.beside(7, true)[0];
            try holdTo(&s, window, at, .{ x, y });
            try expectEqual(8, v.landing.?.to);
            try mouse(&s, window, x, y, false);
        }
        try a.expectOrder(&.{ 0, 3, 4, 5, 6, 7, 1, 2 });

        // The escape key ends it, and nothing more comes from the mouse.
        const moves = a.moves;
        try holdTo(&s, window, middleOf(v, 0), a.beside(4, true));
        try expect(v.landing != null);
        try press(&s, window, .escape, "");
        try expect(window.isShown() and v.landing == null);
        try moveTo(&s, window, 50, 60);
        try expect(v.landing == null);
        try mouse(&s, window, 50, 60, false);
        // So does hiding.
        try holdTo(&s, window, middleOf(v, 0), a.beside(4, true));
        w.hide();
        try app.check();
        try expect(v.landing == null and v.push != .move);
        w.show();
        try mouse(&s, window, 50, 60, false);
        try app.check();
        // Beside the view there is no place.
        try holdTo(&s, window, middleOf(v, 0), .{ w.rect.right() + 20, 60 });
        try expect(v.push == .move and v.landing == null);
        try mouse(&s, window, w.rect.right() + 20, 60, false);
        try expectEqual(moves, a.moves);

        // The program refuses some.
        a.fixed = 2;
        try holdTo(&s, window, middleOf(v, 5), a.beside(0, true));
        try expect(v.landing == null);
        const at = a.beside(1, true);
        try moveTo(&s, window, at[0], at[1]);
        try expectEqual(2, v.landing.?.to);
        try mouse(&s, window, at[0], at[1], false);
        try a.expectOrder(&.{ 0, 3, 7, 4, 5, 6, 1, 2 });
        a.fixed = 0;

        // Several, from places that are apart.
        if (multiple) {
            _ = v.selectOnly(1);
            _ = v.setSelected(4, true);
            _ = v.setSelected(6, true);
            try app.check();
            try holdTo(&s, window, middleOf(v, 4), a.beside(3, false));
            try expectSelected(v, &.{ 1, 4, 6 });
            const to = a.beside(3, false);
            try mouse(&s, window, to[0], to[1], false);
            try a.expectOrder(&.{ 0, 7, 3, 5, 1, 4, 6, 2 });
            try expectSelected(v, &.{ 2, 3, 4 });
            try expectEqual(3, v.current.?);
        }
        // The program does it without a list for the view.
        a.does = .itself;
        _ = v.selectOnly(1);
        const was = a.list[1];
        try holdTo(&s, window, middleOf(v, 1), a.beside(5, false));
        const to = a.beside(5, false);
        try mouse(&s, window, to[0], to[1], false);
        try expectEqual(was, a.list[4]);
        try expectSelected(v, &.{4});
        try a.expectOrder(a.list[0..8]);
        // Every picture was asked for only once.
        try expectEqual(asked_before, a.asked);
    }
}

test "putting pictures in another order with the keyboard" {
    for ([_]bool{ false, true }) |rtl| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        app.setRightToLeft(rtl);
        const window: *flitz.Window = try .create(400, 400, "test");
        defer window.destroy();
        var a: Album = .{};
        try a.start(window, 3, 3, 8);
        const v = a.view;
        v.multiple = true;
        try v.itemsChanged();
        const other: *flitz.Button = try .create(&window.group, .init(300, 370, 90, 20), "Other");
        _ = other;
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        const w = &v.group.widget;
        try expect(w.takeFocus());
        const next: flitz.event.Key = if (rtl) .left else .right;
        const back: flitz.event.Key = if (rtl) .right else .left;
        // Nothing is selected.
        try hold(&s, window, next, .{ .alt = true });
        try expectEqual(0, a.moves);
        _ = v.selectOnly(1);
        const steps = [_]struct { flitz.event.Key, []const u8, usize }{
            .{ next, &.{ 0, 2, 1, 3, 4, 5, 6, 7 }, 2 },
            .{ next, &.{ 0, 2, 3, 1, 4, 5, 6, 7 }, 3 },
            .{ .up, &.{ 1, 0, 2, 3, 4, 5, 6, 7 }, 0 },
            .{ .up, &.{ 1, 0, 2, 3, 4, 5, 6, 7 }, 0 },
            .{ back, &.{ 1, 0, 2, 3, 4, 5, 6, 7 }, 0 },
            .{ .down, &.{ 0, 2, 3, 1, 4, 5, 6, 7 }, 3 },
            .{ next, &.{ 0, 2, 3, 4, 1, 5, 6, 7 }, 4 },
            .{ next, &.{ 0, 2, 3, 4, 5, 1, 6, 7 }, 5 },
            // The last row is shorter.
            .{ .down, &.{ 0, 2, 3, 4, 5, 6, 7, 1 }, 7 },
            .{ .down, &.{ 0, 2, 3, 4, 5, 6, 7, 1 }, 7 },
            .{ next, &.{ 0, 2, 3, 4, 5, 6, 7, 1 }, 7 },
            .{ back, &.{ 0, 2, 3, 4, 5, 6, 1, 7 }, 6 },
        };
        for (steps) |step| {
            try hold(&s, window, step[0], .{ .alt = true });
            try a.expectOrder(step[1]);
            try expectSelected(v, &.{step[2]});
            try expectEqual(step[2], v.current.?);
            try expect(w.isFocused());
        }
        // Several come together first.
        _ = v.selectOnly(0);
        _ = v.setSelected(3, true);
        try hold(&s, window, .up, .{ .alt = true });
        try a.expectOrder(&.{ 0, 4, 2, 3, 5, 6, 1, 7 });
        // Without "moving" the keys are for others.
        v.moving = null;
        const n = a.moves;
        try hold(&s, window, .down, .{ .alt = true });
        try expectEqual(n, a.moves);
    }
}

test "moving pictures past the edge, out of the view, and while others come and go" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(400, 400, "test");
    defer window.destroy();
    var a: Album = .{};
    try a.start(window, 3, 2, 12);
    const v = a.view;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    // Near the lower edge it scrolls to the end.
    const x = a.beside(2, true)[0];
    const low = v.area.view.bottom() - 3;
    try holdTo(&s, window, middleOf(v, 0), .{ x, low });
    const until = app.now() + 20 * std.time.ns_per_s;
    while (v.scrolls and app.now() < until) _ = try app.wait(0.02);
    try expectEqual(0, v.area.edgeAtMouse());
    try expect(!v.scrolls);
    try expectEqual(12, v.landing.?.to);
    try mouse(&s, window, x, low, false);
    try expectEqual(0, a.list[11]);
    try expectEqual(11, v.current.?);

    // The program removes some meanwhile.
    v.area.y = 0;
    v.group.widget.relayout();
    _ = v.selectOnly(1);
    v.area.y = 0;
    try app.check();
    try holdTo(&s, window, middleOf(v, 1), a.beside(5, true));
    try expectEqual(6, v.landing.?.to);
    a.count = 4;
    try v.itemsRemoved(4, 8);
    try expect(v.landing == null);
    try app.check();
    const end = a.beside(3, true);
    try moveTo(&s, window, end[0], end[1]);
    try expectEqual(4, v.landing.?.to);
    a.count = 0;
    try v.itemsRemoved(0, 4);
    try moveTo(&s, window, end[0], end[1] + 1);
    try expect(v.landing == null);
    const moves = a.moves;
    try mouse(&s, window, end[0], end[1], false);
    try expectEqual(moves, a.moves);

    // A name that is being edited goes with its item.
    a.count = 8;
    try v.itemsInserted(0, 8);
    var renamed: Renamed = .{ .things = .{ .count = 8 }, .kept = .init(testing.allocator), .view = v };
    defer renamed.kept.deinit();
    for (&renamed.names) |*name| name.* = "name";
    try v.setSource(renamed.source());
    try app.check();
    try expect(try v.startRename(1));
    try v.itemsMoved(5);
    try app.check();
    try expectEqual(4, v.renaming.?);
    try expectEqual(v.onScreen(v.plateOf(4)).centerX(), v.editor.?.widget.rect.centerX());
    try expect(v.onScreen(v.plateOf(4)).contains(v.editor.?.widget.rect.centerX(), v.editor.?.widget.rect.centerY()));
    try expect(try v.stopRename(false));

    // With both, it is dragged to others outside of the view.
    var things: Things = .{ .count = 8 };
    v.dragging = .{ .context = &things, .start = Things.startDrag };
    try holdTo(&s, window, middleOf(v, 0), a.beside(1, true));
    try expect(v.push == .move and v.landing != null and things.drags == 0);
    try moveTo(&s, window, v.group.widget.rect.right() + 20, 60);
    try expectEqual(1, things.drags);
    try expect(v.push == .nothing and v.landing == null);
    try mouse(&s, window, v.group.widget.rect.right() + 20, 60, false);
    try app.check();
}

const PixelTurn = flitz.image.Turn;

test "turning the pixels of a picture" {
    const gpa = testing.allocator;
    for ([_][2]u32{ .{ 2, 3 }, .{ 5, 4 }, .{ 1, 7 }, .{ 1, 1 } }) |size| {
        const w: f64 = @floatFromInt(size[0]);
        const h: f64 = @floatFromInt(size[1]);
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        const one = try placesPicture(size[0], size[1]);
        defer one.deinit(gpa);
        for (std.enums.values(PixelTurn)) |first| {
            const a = try one.turned(gpa, first);
            defer a.deinit(gpa);
            // Points go where the pixels go.
            for (0..size[1]) |y| for (0..size[0]) |x| {
                const p = first.point(@as(f64, @floatFromInt(x)) + 0.5, @as(f64, @floatFromInt(y)) + 0.5, w, h);
                const at = @as(usize, @intFromFloat(p[1])) * a.width + @as(usize, @intFromFloat(p[0]));
                try expectEqual([2]u8{ @intCast(x), @intCast(y) }, a.rgba[4 * at ..][0..2].*);
            };
            for (std.enums.values(PixelTurn)) |second| {
                const b = try a.turned(gpa, second);
                defer b.deinit(gpa);
                const both = try one.turned(gpa, first.then(second));
                defer both.deinit(gpa);
                try expectEqual(b.width, both.width);
                try testing.expectEqualSlices(u8, b.rgba, both.rgba);
            }
        }
        try expectEqual(PixelTurn.half, PixelTurn.right.then(.right));
        try expectEqual(PixelTurn.none, PixelTurn.right.then(.left));
        const part = try one.cropped(gpa, .init(@intCast(size[0] - 1), @intCast(size[1] - 1), 1, 1));
        defer part.deinit(gpa);
        try expectEqual([2]u8{ @intCast(size[0] - 1), @intCast(size[1] - 1) }, part.rgba[0..2].*);
    }
}

test "turning what a view shows" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 104, 64), "");
    const w = &v.group.widget;
    w.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try v.turn(.right);
    try expect(w.takeFocus());
    try press(&s, window, .char('r'), "r");
    try expectEqual(0, calls);
    v.setImage(try placesPicture(200, 100));
    try app.check();
    // All of it is seen, so it gets another size.
    try expectEqual(0.5, v.zoom);
    v.mark(.init(10, 20, 30, 5));
    try press(&s, window, .char('r'), "r");
    try expect(v.reason == .turned and calls == 1);
    try expectEqual(0.3, v.zoom);
    try expectEqual(100, v.image().?.width);
    try expectEqual(flitz.Rectangle.init(75, 10, 5, 30), v.marked.?);
    try hold(&s, window, .char('r'), .{ .shift = true });
    try expectEqual(0.5, v.zoom);
    try expectEqual(flitz.Rectangle.init(10, 20, 30, 5), v.marked.?);
    v.mark(null);

    // The same place is in the middle, in all sizes. The two ways of drawing show the same as for a picture that was made so.
    for ([_]f64{ 0.3, 0.7, 1, 2, 8 }) |zoom| for (std.enums.values(PixelTurn)) |t| {
        v.setImage(try placesPicture(200, 100));
        try v.setZoom(zoom);
        v.area.scrollBy(23, 9);
        try app.check();
        const at = [2]i32{ v.area.view.centerX(), v.area.view.centerY() };
        const before = placeIn(v, at[0], at[1]);
        // It keeps one with less pixels then.
        try expectEqual(zoom < 0.5, v.reduced != null);
        try v.turn(t);
        try app.check();
        try expectEqual(zoom, v.zoom);
        const wanted = t.point(before[0], before[1], 200, 100);
        const now = placeIn(v, at[0], at[1]);
        for (wanted, now, [_]i32{ v.area.content.w, v.area.content.h }, [_]i32{ v.area.view.w, v.area.view.h }) |a, b, all, room| {
            // Unless it is near an edge.
            if (room < all and @as(f64, @floatFromInt(room)) / 2 < a * zoom and a * zoom < @as(f64, @floatFromInt(all)) - @as(f64, @floatFromInt(room)) / 2) try testing.expectApproxEqAbs(a, b, 1.01 / zoom);
        }
        const shown = try testing.allocator.dupe(u32, window.surface.pixels);
        defer testing.allocator.free(shown);
        const place = [2]i32{ v.area.x, v.area.y };
        const plain = try placesPicture(200, 100);
        defer plain.deinit(testing.allocator);
        v.setImage(try plain.turned(app.gpa, t));
        v.area.scrollTo(place[0], place[1]);
        try app.check();
        try testing.expectEqualSlices(u32, shown, window.surface.pixels);
    };

    // One that moves goes on as it is turned.
    try v.setBytes(@embedFile("testdata/moving.gif"));
    v.fit();
    try app.check();
    try v.turn(.right);
    try v.turn(.mirror);
    try expectEqual(PixelTurn.transpose, v.frame_turn);
    for (0..3) |_| {
        const frame = v.moving.content.moving.frames.index;
        const raw = try v.moving.image().?.turned(testing.allocator, .transpose);
        defer raw.deinit(testing.allocator);
        try testing.expectEqualSlices(u8, raw.rgba, v.image().?.rgba);
        try expectEqual(16, v.image().?.width);
        v.moving.due = app.now();
        _ = w.handle(.timeout);
        try app.check();
        try expect(frame != v.moving.content.moving.frames.index);
    }
    try v.turn(.transpose);
    try expect(v.frame == null and v.image().?.width == 24);
    try v.turn(.left);
    // The next one is not turned.
    v.setImage(try placesPicture(20, 10));
    try expect(v.frame == null and v.frame_turn == .none and v.image().?.width == 20);
}

test "marking a part of a picture" {
    for ([_]f32{ 1, 1.25, 2 }) |scale| {
        var s: Setup = undefined;
        try s.start();
        defer flitz.deinit();
        s.headless.scale = scale;
        const window: *flitz.Window = try .create(300, 200, "test");
        defer window.destroy();
        const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 204, 104), "");
        const w = &v.group.widget;
        w.setCallback(countCall, null);
        v.setImage(try placesPicture(20, 10));
        try v.setZoom(10);
        try window.show();
        try s.headless.post(window, .focus_in);
        try app.check();
        try expectEqual(flitz.Rectangle.init(2, 2, 200, 100), v.area.view);
        calls = 0;
        const Do = struct {
            fn drag(setup: *Setup, win: *flitz.Window, from: [2]i32, to: [2]i32) !void {
                try holdTo(setup, win, from, to);
                try mouse(setup, win, to[0], to[1], false);
            }
        };
        const R = flitz.Rectangle;
        // Not before the program wants it.
        try Do.drag(&s, window, .{ 30, 30 }, .{ 80, 60 });
        try expect(v.marked == null and calls == 0);
        v.marking = true;
        // Each pixel that was touched, in any direction. It calls back at the end.
        try holdTo(&s, window, .{ 2 + 35, 2 + 25 }, .{ 2 + 81, 2 + 60 });
        try expectEqual(R.init(3, 2, 6, 5), v.marked.?);
        try expectEqual(0, calls);
        try mouse(&s, window, 83, 62, false);
        try expect(calls == 1 and v.reason == .marked);
        // The frame is at the edges of the blocks, and all else is darker.
        const px = struct {
            fn at(win: *flitz.Window, density: f32, x: i32, y: i32) u32 {
                return win.surface.at(@intFromFloat((@as(f32, @floatFromInt(x)) + 0.5) * density), @intFromFloat((@as(f32, @floatFromInt(y)) + 0.5) * density)) & 0xffffff;
            }
        }.at;
        try expectEqual(0xffffff, px(window, scale, 2 + 30, 2 + 45));
        try expectEqual(0xffffff, px(window, scale, 2 + 89, 2 + 45 + 10));
        try expectEqual(flitz.Color.rgb(5, 4, 77).pixel() & 0xffffff, px(window, scale, 2 + 55, 2 + 45));
        try expect(px(window, scale, 2 + 155, 2 + 45) & 0xff < 50);

        // Its right edge, a corner past the other one, and all of it as far as there is room.
        try Do.drag(&s, window, .{ 2 + 89, 2 + 45 }, .{ 2 + 119, 2 + 90 });
        try expectEqual(R.init(3, 2, 9, 5), v.marked.?);
        try Do.drag(&s, window, .{ 2 + 31, 2 + 21 }, .{ 2 + 151, 2 + 81 });
        try expectEqual(R.init(12, 7, 3, 1), v.marked.?);
        v.mark(.init(3, 2, 9, 5));
        try Do.drag(&s, window, .{ 2 + 60, 2 + 45 }, .{ 2 + 80, 2 + 55 });
        try expectEqual(R.init(5, 3, 9, 5), v.marked.?);
        try Do.drag(&s, window, .{ 2 + 80, 2 + 55 }, .{ 290, 190 });
        try expectEqual(R.init(11, 5, 9, 5), v.marked.?);
        // The size stays while it is moved.
        try Do.drag(&s, window, .{ 2 + 150, 2 + 75 }, .{ 2, -90 });
        try expectEqual(R.init(0, 0, 9, 5), v.marked.?);

        // What the pointer looks like, and the old one comes back.
        for ([_]struct { i32, i32, flitz.platform.Cursor }{ .{ 45, 25, .move }, .{ 89, 25, .we }, .{ 45, 49, .ns }, .{ 89, 49, .nwse }, .{ 89, 1, .nesw }, .{ 150, 80, .cross } }) |c| {
            try moveTo(&s, window, 2 + c[0], 2 + c[1]);
            try expectEqual(c[2], s.headless.cursor);
        }
        v.marking = false;
        try moveTo(&s, window, 2 + 151, 2 + 80);
        try expect(w.cursor == null);
        v.marking = true;

        // Escape puts the old one back, and the window stays.
        calls = 0;
        const old = v.marked.?;
        for ([_][2]i32{ .{ 2 + 45, 2 + 25 }, .{ 2 + 150, 2 + 80 }, .{ 2 + 89, 2 + 49 } }) |at| {
            try holdTo(&s, window, at, .{ 2 + 120, 2 + 62 });
            try expect(!std.meta.eql(old, v.marked.?));
            try press(&s, window, .escape, "");
            try expect(std.meta.eql(old, v.marked.?) and window.isShown());
            try moveTo(&s, window, 2 + 20, 2 + 20);
            try mouse(&s, window, 2 + 20, 2 + 20, false);
            try expectEqual(old, v.marked.?);
        }
        try expectEqual(0, calls);
        // A click in it does nothing, and one beside it unmarks.
        try single(&s, window, 2 + 45, 2 + 25, .{});
        try expect(calls == 0 and v.marked != null);
        try single(&s, window, 2 + 150, 2 + 80, .{});
        try expect(calls == 1 and v.marked == null);
        try single(&s, window, 2 + 150, 2 + 80, .{});
        try s.headless.click(window, 2 + 150, 2 + 80);
        try app.check();
        try expect(calls == 1 and !v.fits and v.zoom == 10);

        // The program, also with something that is not all inside.
        v.mark(.init(15, -3, 100, 5));
        try expectEqual(R.init(15, 0, 5, 2), v.marked.?);
        const part = (try v.cropped(testing.allocator)).?;
        defer part.deinit(testing.allocator);
        try expect(part.width == 5 and part.height == 2);
        try expectEqual([2]u8{ 19, 1 }, part.rgba[part.rgba.len - 4 ..][0..2].*);
        v.mark(.init(30, 30, 5, 5));
        try expect(v.marked == null);
        // Another picture has nothing marked, also while the mouse does that.
        v.mark(.init(1, 1, 2, 2));
        try holdTo(&s, window, .{ 60, 60 }, .{ 90, 90 });
        v.setImage(try placesPicture(3, 2));
        try expect(v.marked == null);
        try moveTo(&s, window, 100, 50);
        try mouse(&s, window, 100, 50, false);
        try expect(v.marked == null);
        v.clear();
        try single(&s, window, 100, 50, .{});
        try expect(try v.cropped(testing.allocator) == null);
        try app.check();
    }
}

test "marking with a proportion, and with the keyboard" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 204, 104), "");
    const w = &v.group.widget;
    const R = flitz.Rectangle;
    v.setImage(try placesPicture(200, 100));
    v.marking = true;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(1, v.zoom);
    var prng: std.Random.DefaultPrng = .init(11);
    const random = prng.random();
    for ([_]?f64{ null, 1, 1.5, 0.4, 20, 0.01 }) |proportion| {
        v.proportion = proportion;
        v.mark(null);
        for (0..150) |_| {
            var from = [2]i32{ random.intRangeAtMost(i32, 2, 201), random.intRangeAtMost(i32, 2, 101) };
            // Often at an edge of what is there.
            if (v.marked) |m| if (random.boolean()) {
                from = .{ 2 + @min(199, m.x + @divTrunc(m.w * random.intRangeAtMost(i32, 0, 2), 2)), 2 + @min(99, m.y + @divTrunc(m.h * random.intRangeAtMost(i32, 0, 2), 2)) };
            };
            const to = [2]i32{ random.intRangeAtMost(i32, -30, 240), random.intRangeAtMost(i32, -30, 130) };
            const before = v.marked;
            try holdTo(&s, window, from, to);
            const grip = v.hold.?.grip;
            try mouse(&s, window, to[0], to[1], false);
            const m = v.marked.?;
            try expect(!m.isEmpty() and 0 <= m.x and 0 <= m.y and m.right() <= 200 and m.bottom() <= 100);
            if (grip) |g| if (g.x == .none and g.y == .none) try expect(m.w == before.?.w and m.h == before.?.h);
            if (proportion) |p| {
                // Within half a pixel of what it should be for one side or the other.
                const wide: f64 = @floatFromInt(m.w);
                const high: f64 = @floatFromInt(m.h);
                try expect(@abs(wide - high * p) <= 0.51 + 0.51 * p or m.w == 1 or m.h == 1);
            }
        }
    }
    v.proportion = null;
    // The keys.
    v.mark(.init(10, 10, 20, 10));
    w.setCallback(countCall, null);
    calls = 0;
    try expect(w.takeFocus());
    const keys = [_]struct { flitz.event.Key, bool, R }{
        .{ .right, false, .init(11, 10, 20, 10) }, .{ .down, false, .init(11, 11, 20, 10) },
        .{ .left, false, .init(10, 11, 20, 10) },  .{ .up, false, .init(10, 10, 20, 10) },
        .{ .right, true, .init(10, 10, 21, 10) },  .{ .down, true, .init(10, 10, 21, 11) },
        .{ .left, true, .init(10, 10, 20, 11) },   .{ .up, true, .init(10, 10, 20, 10) },
    };
    for (keys, 1..) |k, n| {
        try hold(&s, window, k[0], .{ .ctrl = true, .shift = k[1] });
        try expectEqual(k[2], v.marked.?);
        try expectEqual(n, calls);
    }
    // Not to nothing, nor out of the picture.
    v.mark(.init(0, 0, 1, 1));
    for ([_]bool{ false, true }) |with_shift| for ([_]flitz.event.Key{ .left, .up }) |key| {
        try hold(&s, window, key, .{ .ctrl = true, .shift = with_shift });
        try expectEqual(R.init(0, 0, 1, 1), v.marked.?);
    };
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectEqual(R.init(0, 0, 200, 100), v.marked.?);
    v.proportion = 1;
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expectEqual(R.init(0, 0, 100, 100), v.marked.?);
    try press(&s, window, .delete, "");
    try expect(v.marked == null);
    // For others when there is no marking.
    v.marking = false;
    const n = calls;
    try hold(&s, window, .char('a'), .{ .ctrl = true });
    try expect(calls == n and v.marked == null);
}

test "marking past the edge of the view" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 200, "test");
    defer window.destroy();
    const v: *flitz.PictureView = try .create(&window.group, .init(0, 0, 120, 100), "");
    const w = &v.group.widget;
    v.setImage(try placesPicture(200, 150));
    try v.setZoom(1);
    v.marking = true;
    w.when.changed = true;
    w.setCallback(countCall, null);
    calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    v.area.scrollTo(0, 0);
    try app.check();
    const pending: app.Callback = .{ .function = flitz.PictureView.scrollOn, .data = v };
    try holdTo(&s, window, .{ 30, 40 }, .{ 160, 140 });
    try expect(app.hasTimeout(pending));
    const until = app.now() + 20 * std.time.ns_per_s;
    while (app.hasTimeout(pending) and app.now() < until) try app.wait(0.02);
    // All the way to the corner, and the start has stayed where it was.
    try expectEqual(flitz.Rectangle.init(28, 38, 172, 112), v.marked.?);
    try expect(2 < calls);
    const n = calls;
    try mouse(&s, window, 160, 140, false);
    // The program knows it already.
    try expectEqual(n, calls);
    // Hiding puts the old one back.
    try holdTo(&s, window, .{ 60, 60 }, .{ -30, -20 });
    try expect(app.hasTimeout(pending));
    w.hide();
    try expect(!app.hasTimeout(pending) and v.hold == null);
    try expectEqual(flitz.Rectangle.init(28, 38, 172, 112), v.marked.?);
    w.show();
    try mouse(&s, window, 5, 5, false);
    try app.check();
    // It may be destroyed by its callback, and while it scrolls.
    v.mark(null);
    v.area.scrollTo(0, 0);
    try app.check();
    try holdTo(&s, window, .{ 30, 40 }, .{ 160, 140 });
    w.setCallback(destroyView, v);
    const end = app.now() + 20 * std.time.ns_per_s;
    while (0 < window.group.children.items.len and app.now() < end) try app.wait(0.02);
    try expectEqual(0, window.group.children.items.len);
    try expect(!app.hasTimeout(pending));
    try mouse(&s, window, 160, 140, false);
}

/// Two groups of tabs, one above the other, and what they told.
const TabPair = struct {
    s: Setup = undefined,
    window: *flitz.Window = undefined,
    a: *flitz.TabGroup = undefined,
    b: *flitz.TabGroup = undefined,
    told: [8]struct { *flitz.TabGroup, flitz.TabGroup.Reason } = undefined,
    n: usize = 0,
    destroys: ?*flitz.TabGroup = null,
    refused: ?*flitz.Widget = null,

    fn start(p: *TabPair, first: usize, second: usize) !void {
        try p.s.start();
        p.window = try .create(300, 260, "test");
        p.a = try manyTabs(p.window, first);
        p.b = try manyTabs(p.window, second);
        p.b.group.widget.resize(.init(0, 130, 300, 120));
        p.a.moving = true;
        p.b.receiving = .{ .context = p, .accepts = accepts };
        for ([_]*flitz.TabGroup{ p.a, p.b }) |t| t.group.widget.setCallback(callback, p);
        try p.window.show();
        try p.s.headless.post(p.window, .focus_in);
        try app.check();
    }
    fn end(p: *TabPair) void {
        p.window.destroy();
        flitz.deinit();
    }
    fn accepts(context: *anyopaque, to: *flitz.TabGroup, t: *flitz.TabGroup, card: *flitz.Widget) bool {
        const p: *TabPair = @ptrCast(@alignCast(context));
        std.debug.assert(to != t and t.indexOf(card) != null);
        return card != p.refused;
    }
    fn callback(w: *flitz.Widget, data: ?*anyopaque) void {
        const p: *TabPair = @ptrCast(@alignCast(data.?));
        const t = flitz.TabGroup.fromWidget(w).?;
        p.told[p.n] = .{ t, t.reason };
        p.n += 1;
        if (p.destroys) |other| {
            p.destroys = null;
            other.group.widget.destroy();
        }
    }
    /// In the window.
    fn middle(t: *flitz.TabGroup, card: *flitz.Widget) ![2]i32 {
        const r = try tabPlace(t, card);
        return .{ r.centerX(), t.group.widget.rect.y + r.centerY() };
    }
    fn expectShown(t: *flitz.TabGroup, card: ?*flitz.Widget) !void {
        try app.check();
        try expect(t.current() == card);
        for (t.group.children.items) |other| {
            try expectEqual(other == card, other.visible());
            try expect(other.parent == &t.group);
        }
    }
};

test "dragging tabs to another group" {
    for ([_]bool{ false, true }) |rtl| for ([_]bool{ false, true }) |keeps_width| {
        var p: TabPair = .{};
        try p.start(4, 3);
        defer p.end();
        app.setRightToLeft(rtl);
        for ([_]*flitz.TabGroup{ p.a, p.b }) |t| {
            t.keeps_width = keeps_width;
            t.group.widget.relayout();
        }
        try app.check();
        var one: [4]*flitz.Widget = undefined;
        @memcpy(&one, p.a.group.children.items);
        var two: [3]*flitz.Widget = undefined;
        @memcpy(&two, p.b.group.children.items);
        // What is typed in it stays, and so does the focus.
        p.a.setCurrent(one[1]);
        try app.check();
        const field = one[1].asGroup().?.children.items[0];
        try expect(field.takeFocus());
        try typeText(&p.s, p.window, "ab");
        const start = try TabPair.middle(p.a, one[1]);
        // In front of the second tab, and behind it.
        for ([_]usize{ 1, 2 }, [_]i32{ -4, 4 }) |place, side| {
            const at = try TabPair.middle(p.b, two[1]);
            try holdTo(&p.s, p.window, start, .{ at[0] + if (rtl) -side else side, at[1] });
            try expectEqual(place, p.b.landing.?);
            // Meanwhile it is where it was.
            try testing.expectEqualSlices(*flitz.Widget, &one, p.a.group.children.items);
            try press(&p.s, p.window, .escape, "");
            try expect(p.b.landing == null and p.window.isShown());
            try mouse(&p.s, p.window, at[0], at[1], false);
            try testing.expectEqualSlices(*flitz.Widget, &one, p.a.group.children.items);
            try expectEqual(0, p.n);
        }
        // It may have been elsewhere in its own group before.
        const last = try TabPair.middle(p.a, one[3]);
        try holdTo(&p.s, p.window, start, last);
        try expect(1 < p.a.indexOf(one[1]).?);
        try moveTo(&p.s, p.window, 150, 200);
        try expectEqual(3, p.b.landing.?);
        try testing.expectEqualSlices(*flitz.Widget, &one, p.a.group.children.items);
        try press(&p.s, p.window, .escape, "");
        try mouse(&p.s, p.window, 150, 200, false);
        try expect(p.n == 0 and p.a.current() == one[1]);
        try app.check();
        // Back to its own group, or beside both, there is no line.
        const at = try TabPair.middle(p.b, two[1]);
        const front = [2]i32{ at[0] + if (rtl) @as(i32, 4) else -4, at[1] };
        try holdTo(&p.s, p.window, start, front);
        const with_line = try testing.allocator.dupe(u32, p.window.surface.pixels);
        defer testing.allocator.free(with_line);
        try moveTo(&p.s, p.window, front[0], 125);
        try expect(p.b.landing == null);
        try app.check();
        try expect(!std.mem.eql(u32, with_line, p.window.surface.pixels));
        try moveTo(&p.s, p.window, front[0], front[1]);
        try expectEqual(1, p.b.landing.?);
        try mouse(&p.s, p.window, front[0], front[1], false);
        try testing.expectEqualSlices(*flitz.Widget, &.{ one[0], one[2], one[3] }, p.a.group.children.items);
        try testing.expectEqualSlices(*flitz.Widget, &.{ two[0], one[1], two[1], two[2] }, p.b.group.children.items);
        try expect(field.isFocused() and p.b.landing == null and p.a.push == .nothing);
        try expectText("ab", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", field))).text());
        // First the one that gave it.
        try expectEqual(2, p.n);
        try expect(p.told[0][0] == p.a and p.told[0][1] == .gave and p.told[1][0] == p.b and p.told[1][1] == .received);
        try TabPair.expectShown(p.a, one[2]);
        try TabPair.expectShown(p.b, one[1]);
        // It has the size that a card has there.
        try expectEqual(two[0].rect, one[1].rect);
        // This one does not give any, nor does the other one take any.
        const back = try TabPair.middle(p.b, two[0]);
        try holdTo(&p.s, p.window, back, try TabPair.middle(p.a, one[0]));
        try expect(p.a.landing == null);
        try mouse(&p.s, p.window, 10, 60, false);
        try expectEqual(4, p.b.group.children.items.len);
        try app.check();
        p.n = 0;
        // Dropped on the card it goes to the end. What was in front before comes back, as only dragging has put this one in front.
        p.a.setCurrent(one[3]);
        try app.check();
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, one[0]), .{ 150, 200 });
        try expect(p.a.current() == one[0]);
        try expectEqual(4, p.b.landing.?);
        try mouse(&p.s, p.window, 150, 200, false);
        try expect(p.b.group.children.items[4] == one[0]);
        try TabPair.expectShown(p.a, one[3]);
        try TabPair.expectShown(p.b, one[0]);
        // One that is refused moves in its own group.
        p.refused = one[2];
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, one[2]), .{ if (rtl) 1 else 298, 200 });
        try expect(p.b.landing == null);
        try testing.expectEqualSlices(*flitz.Widget, &.{ one[3], one[2] }, p.a.group.children.items);
        try mouse(&p.s, p.window, if (rtl) 1 else 298, 200, false);
        try expectEqual(.moved, p.told[p.n - 1][1]);
        p.refused = null;
        p.n = 0;
        // All of them, and back into the empty one.
        for ([_]*flitz.Widget{ one[2], one[3] }) |card| {
            try holdTo(&p.s, p.window, try TabPair.middle(p.a, card), .{ 150, 200 });
            try mouse(&p.s, p.window, 150, 200, false);
            try app.check();
        }
        try expectEqual(0, p.a.group.children.items.len);
        try TabPair.expectShown(p.a, null);
        p.b.moving = true;
        p.a.receiving = .{};
        const shown = p.b.current().?;
        try expect(shown == one[3]);
        try holdTo(&p.s, p.window, try TabPair.middle(p.b, shown), .{ 150, 60 });
        try expectEqual(0, p.a.landing.?);
        try mouse(&p.s, p.window, 150, 60, false);
        try TabPair.expectShown(p.a, one[3]);
        try expectEqual(6, p.b.group.children.items.len);
    };
}

test "tabs for another group when something goes away" {
    // The first callback destroys one of the groups.
    for (0..2) |which| {
        var p: TabPair = .{};
        try p.start(3, 2);
        defer p.end();
        p.destroys = if (which == 0) p.a else p.b;
        const at = try TabPair.middle(p.b, p.b.group.children.items[0]);
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[1]), at);
        try mouse(&p.s, p.window, at[0], at[1], false);
        try expectEqual(@as(usize, if (which == 0) 2 else 1), p.n);
        try app.check();
        try expectEqual(1, p.window.group.children.items.len);
    }
    // While it is dragged: the other group, this one, the card, and others of either group.
    for (0..5) |what| {
        var p: TabPair = .{};
        try p.start(3, 2);
        defer p.end();
        const card = p.a.group.children.items[1];
        const at = [2]i32{ 150, 200 };
        try holdTo(&p.s, p.window, try TabPair.middle(p.a, card), at);
        try expectEqual(2, p.b.landing.?);
        switch (what) {
            0 => p.b.group.widget.destroy(),
            1 => p.a.group.widget.destroy(),
            2 => card.destroy(),
            3 => while (0 < p.b.group.children.items.len) p.b.group.children.items[0].destroy(),
            else => p.a.group.children.items[0].destroy(),
        }
        try app.check();
        if (what == 1) try expect(p.b.landing == null);
        try mouse(&p.s, p.window, at[0], at[1], false);
        try app.check();
        try expectEqual(([_]usize{ 1, 0, 0, 2, 2 })[what], p.n);
        // It has stayed, but is in front now.
        if (what == 0) try expect(p.told[0][1] == .chosen and p.a.current() == card and p.a.indexOf(card) == 1);
        if (what != 0) try expect(p.b.landing == null);
        if (what == 3) try testing.expectEqualSlices(*flitz.Widget, &.{card}, p.b.group.children.items);
        if (what == 4) try expect(p.b.group.children.items[2] == card);
    }
    // Hiding the other one ends it.
    var p: TabPair = .{};
    try p.start(3, 2);
    defer p.end();
    try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[1]), .{ 150, 200 });
    p.b.group.widget.hide();
    try expect(p.b.landing == null);
    try mouse(&p.s, p.window, 150, 200, false);
    try expectEqual(3, p.a.group.children.items.len);
}

test "tabs for another group near its end, and with the keyboard" {
    var p: TabPair = .{};
    try p.start(3, 14);
    defer p.end();
    p.b.keeps_width = true;
    p.b.group.widget.relayout();
    p.b.setCurrent(p.b.group.children.items[0]);
    try app.check();
    var it = try p.b.tabs();
    try expect(it.scrolls and p.b.offset == 0);
    const x = it.view().right() - 6;
    try holdTo(&p.s, p.window, try TabPair.middle(p.a, p.a.group.children.items[0]), .{ x, 140 });
    const until = app.now() + 20 * std.time.ns_per_s;
    while (p.a.scrolls and app.now() < until) try app.wait(0.02);
    it = try p.b.tabs();
    try expectEqual(it.total - it.room, it.offset);
    const card = p.a.group.children.items[0];
    try mouse(&p.s, p.window, x, 140, false);
    try app.check();
    try expect(p.b.current() == card and 13 <= p.b.indexOf(card).?);

    // To the next one and round, with the tabs having the focus.
    p.n = 0;
    p.b.moving = true;
    p.a.receiving = .{};
    const c: *flitz.TabGroup = try .create(&p.window.group, .init(0, 250, 300, 10));
    c.receiving = .{};
    c.moving = true;
    try app.check();
    const one = p.a.current().?;
    app.setFocus(&p.a.group.widget);
    for ([_]*flitz.TabGroup{ p.b, c, p.a }) |to| {
        try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
        try expect(to.current() == one and to.group.widget.isFocused());
        try app.check();
    }
    try hold(&p.s, p.window, .left, .{ .alt = true, .shift = true });
    try expect(c.current() == one and c.group.children.items.len == 1);
    // Nowhere to go.
    p.a.receiving = null;
    p.b.receiving = null;
    try hold(&p.s, p.window, .left, .{ .alt = true, .shift = true });
    try expect(c.current() == one);
}

/// Another window, at the right of the first one. That is where the mouse is then, in the first one.
fn windowBeside(s: *Setup, first: *flitz.Window, w: i32, h: i32) !struct { *flitz.Window, i32 } {
    const window: *flitz.Window = try .create(w, h, "beside");
    try window.show();
    const x = first.widget().rect.right() + 20;
    try s.headless.post(window, .{ .rect = .init(x, first.widget().rect.y, w, h) });
    try s.headless.post(window, .focus_in);
    try s.headless.post(window, .focus_out);
    try s.headless.post(first, .focus_in);
    try app.check();
    return .{ window, x };
}

test "dragging tabs to another window" {
    var p: TabPair = .{};
    try p.start(3, 1);
    defer p.end();
    const window, const left = try windowBeside(&p.s, p.window, 300, 120);
    defer window.destroy();
    const c = try manyTabs(window, 2);
    c.receiving = .{ .context = &p, .accepts = TabPair.accepts };
    c.group.widget.setCallback(TabPair.callback, &p);
    // The first one that could have the focus is another one.
    const before: *flitz.Input = try .create(&window.group, .init(290, 110, 10, 10), "");
    try window.group.insert(&before.widget, 0);
    try app.check();
    const card = p.a.group.children.items[1];
    const other = p.a.group.children.items[2];
    p.a.setCurrent(card);
    try app.check();
    const field = card.asGroup().?.children.items[0];
    try expect(field.takeFocus());
    try typeText(&p.s, p.window, "ab");
    const start = try TabPair.middle(p.a, card);
    const first = try TabPair.middle(c, c.group.children.items[0]);
    const at = [2]i32{ left + first[0] + 4, first[1] };

    // Between the windows there is nothing, and where another one is over it neither.
    try holdTo(&p.s, p.window, start, at);
    try expectEqual(1, c.landing.?);
    try moveTo(&p.s, p.window, left - 10, at[1]);
    try expect(c.landing == null);
    const cover: *flitz.Window = try .create(50, 50, "cover");
    defer cover.destroy();
    try cover.show();
    try p.s.headless.post(cover, .{ .rect = .init(left, 0, 300, 120) });
    try moveTo(&p.s, p.window, at[0], at[1]);
    try expect(c.landing == null);
    cover.hide();
    try moveTo(&p.s, p.window, at[0], at[1]);
    try expectEqual(1, c.landing.?);
    // Nor if the system does not tell where windows are. In its own window it goes on.
    p.s.headless.hides_places = true;
    try moveTo(&p.s, p.window, at[0], at[1] + 1);
    try expect(c.landing == null);
    try moveTo(&p.s, p.window, 150, 200);
    try expectEqual(1, p.b.landing.?);
    p.s.headless.hides_places = false;
    // A dialog keeps the user from the other window.
    app.setModal(p.window.widget());
    try moveTo(&p.s, p.window, at[0], at[1]);
    try expect(c.landing == null and p.b.landing == null);
    app.setModal(null);
    try expectEqual(0, p.n);

    try moveTo(&p.s, p.window, at[0], at[1]);
    p.s.headless.raised = null;
    try mouse(&p.s, p.window, at[0], at[1], false);
    try expect(c.indexOf(card) == 1 and c.landing == null);
    try TabPair.expectShown(c, card);
    try TabPair.expectShown(p.a, other);
    try expect(p.a.indexOf(other) == 1);
    try expect(p.n == 2 and p.told[0][0] == p.a and p.told[0][1] == .gave and p.told[1][0] == c and p.told[1][1] == .received);
    // The keys go to where they went before until the system changes that.
    try expectEqual(window.handle.?, p.s.headless.raised.?);
    try expect(p.window.widget().containsOptional(app.focus()));
    try p.s.headless.post(p.window, .focus_out);
    try p.s.headless.post(window, .focus_in);
    try app.check();
    try expect(field.isFocused());
    try expectText("ab", @as(*flitz.Input, @alignCast(@fieldParentPtr("widget", field))).text());

    // With the keyboard those in the same window come first.
    p.n = 0;
    p.b.moving = true;
    try p.s.headless.post(window, .focus_out);
    try p.s.headless.post(p.window, .focus_in);
    try app.check();
    p.a.setCurrent(other);
    app.setFocus(&p.a.group.widget);
    try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
    try expect(p.b.current() == other and p.b.group.widget.isFocused());
    try hold(&p.s, p.window, .right, .{ .alt = true, .shift = true });
    try expect(c.current() == other);

    // The callback closes the window from which it came.
    c.moving = true;
    p.a.receiving = .{};
    try app.check();
    const last = try TabPair.middle(c, other);
    try holdTo(&p.s, window, last, .{ 150 - left, 60 });
    try expect(p.a.landing != null);
    window.hide();
    try expect(p.a.landing == null);
}

test "dragging rows to another window" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const one: *flitz.Window = try .create(200, 150, "one");
    defer one.destroy();
    const a: *flitz.Browser = try .create(&one.group, .init(0, 0, 200, 150), "");
    a.row_height = 20;
    for ([_][]const u8{ "a", "b", "c" }) |name| _ = try a.add(name);
    a.moving = .own_rows;
    a.receiving = .own_rows;
    try one.show();
    try app.check();
    const two, const left = try windowBeside(&s, one, 200, 150);
    defer two.destroy();
    const b: *flitz.Browser = try .create(&two.group, .init(0, 0, 200, 150), "");
    b.row_height = 20;
    for ([_][]const u8{ "x", "y" }) |name| _ = try b.add(name);
    b.moving = .own_rows;
    b.receiving = .own_rows;
    try app.check();
    var buffer: [100]u8 = undefined;
    const top = a.area.view.y;

    _ = try a.selectOnly(.init(&.{1}));
    try expect(a.group.widget.takeFocus());
    try holdTo(&s, one, .{ 50, top + 25 }, .{ left + 50, top + 2 });
    try expect(a.landing == null and b.landing != null);
    try moveTo(&s, one, left - 10, top + 2);
    try expect(b.landing == null);
    try moveTo(&s, one, left + 50, top + 2);
    try mouse(&s, one, left + 50, top + 2, false);
    try expectText("0a 0c ", try labelsOf(a, &buffer));
    try expectText("0b 0x 0y ", try labelsOf(b, &buffer));
    try expectEqual(two.handle.?, s.headless.raised.?);
    try expect(one.widget().containsOptional(app.focus()));

    // With the keyboard.
    _ = try a.selectOnly(.init(&.{0}));
    try hold(&s, one, key_x, ctrl);
    try s.headless.post(one, .focus_out);
    try s.headless.post(two, .focus_in);
    try app.check();
    try expect(b.group.widget.isFocused());
    // Not while a dialog keeps the user from the first one.
    app.setModal(two.widget());
    try hold(&s, two, key_v, ctrl);
    try expectText("0a 0c ", try labelsOf(a, &buffer));
    app.setModal(null);
    try hold(&s, two, key_v, ctrl);
    try expectText("0c ", try labelsOf(a, &buffer));
    try expectEqual(4, b.items.children.items.len);
}

/// A window that is as large as its contents.
const Form = struct {
    s: Setup = undefined,
    window: *flitz.Window = undefined,
    field: *flitz.Input = undefined,
    button: *flitz.Button = undefined,
    told: usize = 0,

    fn start(f: *Form) !void {
        try f.s.start();
        f.window = try .create(0, 0, "form");
        f.field = try .create(&f.window.group, .{}, "Name:");
        f.button = try .create(&f.window.group, .{}, "Push");
        try f.window.group.setLayout(layout.column(&.{ fixed(f.field), fixed(f.button), grow(layout.space) }), .{});
        try f.window.show();
        try f.s.headless.post(f.window, .focus_in);
        try app.check();
        app.scale_callback = .{ .function = tell, .data = f };
    }
    fn end(f: *Form) void {
        f.window.destroy();
        flitz.deinit();
    }
    fn tell(data: ?*anyopaque) void {
        const f: *Form = @ptrCast(@alignCast(data.?));
        f.told += 1;
    }
    fn size(f: *const Form) [2]i32 {
        const r = f.window.widget().rect;
        return .{ r.w, r.h };
    }
};

test "another scale while the program runs" {
    var f: Form = .{};
    try f.start();
    defer f.end();
    const start = f.size();
    const field = f.field.widget.rect;
    app.setScale(2);
    try app.check();
    // The same in units, with more pixels.
    try expectEqual(start, f.size());
    try expectEqual(field, f.field.widget.rect);
    try expectEqual(@as(u32, @intCast(2 * start[0])), f.window.surface.width);
    try expectEqual(1, f.told);
    app.setScale(2);
    app.setScale(std.math.nan(f32));
    try expectEqual(1, f.told);
    app.setScale(0.1);
    try expectEqual(1, app.scaleOf(f.window));
    // At the start there was none.
    app.setScale(null);
    try expect(app.forced_scale == null);

    // Not over the monitor, unless the contents need that. And back.
    f.s.headless.screen_rect = .sized(500, 300);
    f.window.widget().resize(.init(0, 0, 450, 280));
    try app.check();
    f.s.headless.screen_rect = .sized(250, 20);
    app.setScale(2);
    try app.check();
    try expectEqual([2]i32{ 250, start[1] }, f.size());
    f.s.headless.screen_rect = .sized(500, 300);
    app.setScale(1);
    try app.check();
    try expectEqual([2]i32{ 450, 280 }, f.size());
    // The user changes it in between.
    f.s.headless.screen_rect = .sized(250, 200);
    app.setScale(2);
    try app.check();
    try f.s.headless.post(f.window, .{ .rect = .init(0, 0, 240, 190) });
    try app.check();
    f.s.headless.screen_rect = .sized(500, 300);
    app.setScale(1);
    try app.check();
    try expectEqual([2]i32{ 240, 190 }, f.size());
    // One that is maximized is up to the system.
    try f.s.headless.post(f.window, .{ .state = .maximized });
    try app.check();
    f.s.headless.screen_rect = .sized(230, 180);
    app.setScale(2);
    try app.check();
    try expectEqual([2]i32{ 240, 190 }, f.size());
}

test "larger text while the program runs" {
    for ([_]bool{ false, true }) |rtl| {
        var f: Form = .{};
        try f.start();
        defer f.end();
        app.setRightToLeft(rtl);
        // Sizes that a widget has itself follow, too.
        try f.button.widget.setStyle(.label_size, 10);
        f.button.widget.relayout();
        try app.check();
        const start = f.size();
        const field = f.field.widget.rect;
        const button = f.button.widget.rect;
        app.setTextScale(2);
        try app.check();
        try expectEqual(20, f.button.widget.style.get(.label_size));
        try expectEqual(10, f.button.widget.style.plain(.label_size));
        try expectEqual(10, f.window.widget().scaled(5));
        try expect(button.h + 8 <= f.button.widget.rect.h and field.h + 8 <= f.field.widget.rect.h);
        const least = try f.window.widget().measure();
        try expectEqual([2]i32{ least.w, least.h }, f.size());
        try expect(start[0] < least.w and start[1] < least.h);
        // There is still one pixel for each unit.
        try expectEqual(@as(u32, @intCast(least.w)), f.window.surface.width);
        app.setTextScale(1.25);
        try app.check();
        try expect(f.size()[0] < least.w and start[0] < f.size()[0]);
        app.setTextScale(1);
        try app.check();
        try expectEqual(start, f.size());
        try expectEqual(field, f.field.widget.rect);
        // Smaller text leaves the window as it is.
        app.setTextScale(0.5);
        app.setTextScale(0.1);
        app.setTextScale(std.math.inf(f32));
        try app.check();
        try expectEqual(0.5, flitz.Style.text_scale);
        try expectEqual(start, f.size());
        try expectEqual(4, f.told);
        app.setTextScale(1);
        // Both at once.
        app.setScale(1.5);
        app.setTextScale(2);
        try app.check();
        try expectEqual([2]i32{ least.w, least.h }, f.size());
        try expectEqual(flitz.Surface.count(least.w, 1.5), f.window.surface.width);
    }
    // The next program begins without it.
    var f: Form = .{};
    try f.start();
    defer f.end();
    try expectEqual(1, flitz.Style.text_scale);
}

test "the buttons for the text of the help window count from the size without the scale" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const d: *flitz.HelpDialog = try .create();
    defer d.destroy();
    try d.view.setText("<p>Some words");
    try d.window.show();
    app.setTextScale(2);
    try app.check();
    const style = &d.view.group.widget;
    const old = style.style.plain(.text_size);
    d.larger.widget.doCallback();
    try app.check();
    try expectEqual(old + 2, style.style.plain(.text_size));
    try expectEqual(2 * old + 4, style.style.get(.text_size));
}

test "every widget follows the size of the text" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try helpers.checkScaled(checkEveryWidget);
}

test "the keys for the scale" {
    var f: Form = .{};
    try f.start();
    defer f.end();
    try expect(f.field.widget.takeFocus());
    try typeText(&f.s, f.window, "ab");
    const plus: flitz.event.Key = .char('=');
    const minus: flitz.event.Key = .char('-');
    try hold(&f.s, f.window, plus, ctrl);
    try expect(app.forced_scale == null);
    app.scale_keys = .everything;
    for ([_]f32{ 1.25, 1.5 }) |v| {
        try hold(&f.s, f.window, plus, ctrl);
        try expectEqual(v, app.scaleOf(f.window));
    }
    try hold(&f.s, f.window, .char('+'), .{ .ctrl = true, .shift = true });
    try expectEqual(1.75, app.scaleOf(f.window));
    try hold(&f.s, f.window, .keypad_subtract, ctrl);
    try expectEqual(1.5, app.scaleOf(f.window));
    // Without ctrl, or with others, it is something else.
    try hold(&f.s, f.window, plus, .{ .ctrl = true, .alt = true });
    try hold(&f.s, f.window, plus, .{});
    try expectEqual(1.5, app.scaleOf(f.window));
    try hold(&f.s, f.window, .char('0'), ctrl);
    try expect(app.forced_scale == null);
    // There is nothing smaller.
    f.told = 0;
    try hold(&f.s, f.window, minus, ctrl);
    try expectEqual(0, f.told);

    app.scale_keys = .text;
    try hold(&f.s, f.window, minus, ctrl);
    try expectEqual(0.9, flitz.Style.text_scale);
    for (0..20) |_| try hold(&f.s, f.window, plus, ctrl);
    try expectEqual(3, flitz.Style.text_scale);
    try hold(&f.s, f.window, .keypad_0, ctrl);
    try expectEqual(1, flitz.Style.text_scale);
    try expect(app.forced_scale == null);
    try expectText("ab", f.field.text());

    // A widget that has another use for them goes first.
    try f.button.widget.addShortcut(.{ .key = plus, .ctrl = true });
    f.button.widget.setCallback(countCall, null);
    calls = 0;
    try hold(&f.s, f.window, plus, ctrl);
    try expectEqual(1, flitz.Style.text_scale);
    try expectEqual(1, calls);
}

test "a field scrolls back when all of its text fits again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 40, "test");
    defer window.destroy();
    const i: *flitz.Input = try .create(&window.group, .init(0, 0, 80, 24), "");
    try i.setText("some words that are too long");
    try window.show();
    try app.check();
    const far = i.scroll_x;
    try expect(0 < far);
    i.widget.resize(.init(0, 0, 100, 24));
    try app.check();
    // The end stays where it was seen.
    try expectEqual(far - 20, i.scroll_x);
    i.widget.resize(.init(0, 0, 300, 24));
    try app.check();
    try expectEqual(0, i.scroll_x);
}

test "what widgets with a field have in common" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 400, "test");
    defer window.destroy();
    const g = &window.group;
    const color: *flitz.ColorInput = try .create(g, .init(100, 0, 150, 24), "&Color:");
    try color.setValue(.red);
    const date: *flitz.DateInput = try .create(g, .init(100, 30, 150, 24), "&Date:");
    try date.setValue(day(2026, 12, 24));
    const time: *flitz.TimeInput = try .create(g, .init(100, 60, 150, 24), "&Time:");
    try time.setValue(timeOf("12:00"));
    const combo: *flitz.ComboBox = try .create(g, .init(100, 90, 150, 24), "C&ombo:");
    try combo.setText("text");
    const name: *flitz.FileInput = try .create(g, .init(100, 120, 150, 50), "&File:");
    try name.setText("/some/file");
    const number: *flitz.ValueInput = try .create(g, .init(100, 180, 150, 24), "&Number:");
    const both: *flitz.ValueSlider = try .create(.horizontal, g, .init(100, 210, 150, 24), "&Slider:");
    const upright: *flitz.ValueSlider = try .create(.vertical, g, .init(100, 240, 50, 100), "&Upright:");
    const inputs = [_]*flitz.Input{ color.input, date.input, time.input, combo.input, name.input, number.input, both.input, upright.input };
    try window.show();
    try app.check();
    for (inputs, "cdtofnsu", 0..) |i, key, n| {
        const w = i.widget.parentWidget().?;
        // Above an upright slider there is no room for it.
        try expectEqual(i != upright.input, w.flags.align_left);
        // Only a combo box tells what is typed when the user is done, as an Input.
        try expectEqual(i != combo.input, w.when.changed);
        try expectEqual(i == combo.input, w.when.release);
        // The shortcut goes there and selects all of it.
        try s.headless.post(window, .{ .key = .{ .key = .char(key), .down = true, .modifiers = .{ .alt = true } } });
        try app.check();
        try expect(i.widget.isFocused());
        try expectText(i.text(), i.selected());
        // The enter key only calls back if it should, and then also for what was typed.
        calls = 0;
        w.setCallback(countCall, null);
        w.when = .{ .enter_key = true };
        try press(&s, window, .enter, "");
        try expectEqual(0, calls);
        i.select(0, 0);
        try typeText(&s, window, "1");
        try expectEqual(0, calls);
        try press(&s, window, .enter, "");
        try expectEqual(1, calls);
        try expectText(i.text(), i.selected());
        // What was typed is told when the user goes elsewhere, too.
        i.select(0, 0);
        try typeText(&s, window, "2");
        try expect(inputs[(n + 1) % inputs.len].widget.takeFocus());
        try app.check();
        // For these it is still no value, so there is nothing new.
        const is_same = i == color.input or i == date.input or i == time.input;
        try expectEqual(@as(u32, if (is_same) 1 else 2), calls);
    }
    // The bar with the directories is in front of the name.
    try expect(name.group.children.items[0] == &name.bar.widget);

    // The button stays down while something is chosen.
    const w = &date.group.widget;
    const Look = struct {
        s: *Setup,
        window: *flitz.Window,
        edge: [2]u32,
        seen: u32 = 0,
        fn look(data: ?*anyopaque) void {
            const l: *@This() = @ptrCast(@alignCast(data.?));
            app.check() catch unreachable;
            l.seen = l.window.surface.at(l.edge[0], l.edge[1]);
            l.s.headless.post(app.windows.items[0], .{ .key = .{ .key = .escape, .down = true } }) catch unreachable;
        }
    };
    const at = w.rect;
    var look: Look = .{ .s = &s, .window = window, .edge = .{ @intCast(at.right() - 12), @intCast(at.y + 2) } };
    const up = window.surface.at(look.edge[0], look.edge[1]);
    try app.addTimeout(0, .{ .function = Look.look, .data = &look });
    try mouse(&s, window, at.right() - 10, at.centerY(), true);
    try mouse(&s, window, at.right() - 10, at.centerY(), false);
    // The upper edge of what is up is in the light.
    try expect(look.seen != 0 and look.seen < up);
    try app.check();
    try expectEqual(up, window.surface.at(look.edge[0], look.edge[1]));
    // It does not open if the callback of the field that is left goes elsewhere.
    const Elsewhere = struct {
        fn go(_: *flitz.Widget, data: ?*anyopaque) void {
            const i: *flitz.Input = @ptrCast(@alignCast(data.?));
            _ = i.widget.takeFocus();
        }
    };
    const first: *flitz.Input = try .create(g, .init(100, 350, 100, 24), "");
    first.widget.setCallback(Elsewhere.go, number.input);
    try expect(first.widget.takeFocus());
    try typeText(&s, window, "a");
    try mouse(&s, window, at.right() - 10, at.centerY(), true);
    try mouse(&s, window, at.right() - 10, at.centerY(), false);
    try expect(number.input.widget.isFocused());
    try expectEqual(1, app.windows.items.len);
}

/// A name that can be changed in place, of which only the left half is seen.
const NameTag = struct {
    group: flitz.Group,
    editor: ?*flitz.Input = null,
    changing: ?u32 = null,
    given: u32 = 0,
    keys: u32 = 0,
    then: enum { take, refuse, close } = .take,

    const Editing = flitz.in_place.Of(NameTag, "changing", .{ .give = give });
    const vtable: flitz.Widget.VTable = .{ .draw = draw, .handle = handle, .layout = arrange, .destroy = destroy };
    const view: flitz.Rectangle = .sized(50, 24);

    fn create(parent: *flitz.Group, rect: flitz.Rectangle) !*NameTag {
        const t = try app.gpa.create(NameTag);
        t.* = .{ .group = .init(&vtable, rect, "") };
        t.group.widget.flags.click_to_focus = true;
        errdefer t.group.widget.destroy();
        try parent.add(&t.group.widget);
        return t;
    }
    fn from(w: *flitz.Widget) *NameTag {
        return @alignCast(@fieldParentPtr("group", w.asGroup().?));
    }
    fn destroy(w: *flitz.Widget) void {
        const t = from(w);
        t.group.deinit();
        app.gpa.destroy(t);
    }
    fn start(t: *NameTag) !void {
        const i = try Editing.make(t, &flitz.Input.default_style);
        try i.setText("name");
        t.changing = 1;
        i.widget.show();
        t.group.widget.relayout();
        Editing.focus(t);
        try app.check();
    }
    fn give(t: *NameTag, _: []const u8) flitz.Widget.Error!bool {
        t.given += 1;
        if (t.then == .close) Editing.close(t);
        return t.then == .take;
    }
    fn arrange(w: *flitz.Widget) !void {
        try flitz.Widget.layoutDefault(w);
        const t = from(w);
        if (t.editor) |i| flitz.in_place.place(i, .sized(w.rect.w, w.rect.h));
        try t.group.layoutChildren();
    }
    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        if (w.damage.own()) try w.drawBox(c);
        try flitz.in_place.draw(from(w).editor, c, view, w.damage.own());
    }
    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const t = from(w);
        switch (e) {
            .focus => Editing.focus(t),
            .push => if (Editing.atMouse(t, view)) |i| return i.send(e),
            .key => t.keys += 1,
            else => return flitz.Widget.handleDefault(w, e),
        }
        return e != .key;
    }
};

test "changing a name in place" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const t: *NameTag = try .create(&window.group, .init(10, 10, 100, 24));
    const other: *flitz.Input = try .create(&window.group, .init(10, 50, 100, 24), "");
    try window.show();
    try app.check();
    const plain = try testing.allocator.dupe(u32, window.surface.pixels);
    defer testing.allocator.free(plain);
    // Nothing happens before the first use.
    try expect(try NameTag.Editing.stop(t, true));
    NameTag.Editing.focus(t);
    try expect(t.editor == null and NameTag.Editing.atMouse(t, NameTag.view) == null);

    // It ends when the focus goes elsewhere, also if nothing was typed.
    try t.start();
    const i = t.editor.?;
    try expect(i.widget.isFocused() and !i.widget.flags.tab_to_focus);
    try expect(try flitz.in_place.widthFor(i) < 100 and 24 < try flitz.in_place.widthFor(i));
    // It is only drawn in the part that is seen.
    for (plain, window.surface.pixels, 0..) |old, new, n| {
        const x = n % 200;
        if (60 <= x) try expectEqual(old, new);
    }
    try expect(!std.mem.eql(u32, plain, window.surface.pixels));
    try s.headless.click(window, 30, 60);
    try app.check();
    try expect(t.changing == null and other.widget.isFocused() and !i.widget.visible());
    try expectEqual(0, t.given);

    // A click goes to the field only where that is seen.
    try t.start();
    i.select(0, 0);
    try s.headless.click(window, 50, 20);
    try app.check();
    try expect(0 < i.cursor);
    i.select(0, 0);
    try s.headless.click(window, 90, 20);
    try app.check();
    try expectEqual(0, i.cursor);

    // With a modifier the keys do not end it, and those that move the cursor stay in the field.
    try t.start();
    t.keys = 0;
    try hold(&s, window, .enter, .{ .ctrl = true });
    try hold(&s, window, .escape, .{ .alt = true });
    try expect(t.changing != null);
    t.keys = 0;
    try press(&s, window, .page_down, "");
    try expectEqual(0, t.keys);
    try press(&s, window, .f5, "");
    try expectEqual(1, t.keys);

    // A text that is refused stays, and all of it is selected. Elsewhere it is offered again, and then lost.
    t.then = .refuse;
    i.select(4, 4);
    try typeText(&s, window, "s");
    try press(&s, window, .enter, "");
    try expect(t.changing != null and i.widget.isFocused());
    try expectText("names", i.selected());
    try s.headless.click(window, 30, 60);
    try app.check();
    try expect(t.changing == null and other.widget.isFocused());
    try expectEqual(2, t.given);
    // It may be closed meanwhile.
    t.then = .close;
    try t.start();
    try typeText(&s, window, "s");
    try expect(try NameTag.Editing.stop(t, true));
    try expect(t.changing == null and t.group.widget.isFocused());
    try expectEqual(3, t.given);

    // Its text is arranged again if it is moved.
    try app.check();
    flitz.in_place.place(i, i.widget.rect);
    try expect(!i.widget.layout_damage.any());
    flitz.in_place.place(i, .sized(40, 24));
    try expect(i.widget.layout_damage.any());
}
