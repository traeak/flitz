// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Sliders, dials, clocks, charts, meters and fields for numbers.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const firstInk = helpers.firstInk;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const single = helpers.single;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const destroyIt = shared.destroyIt;
const countDark = shared.countDark;
const dragTo = shared.dragTo;
const pixelsOf = shared.pixelsOf;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;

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
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    h.setRange(0, 100, 1);
    v.setRange(0, 100, 1);
    try app.check();
    try expectEqual(0, shared.calls);

    // Holding the knob does not move it, dragging moves it along.
    try mouse(&s, window, 13, 15, true);
    try expectEqual(0, h.value());
    try moveTo(&s, window, 43, 15);
    try expectEqual(30, h.value());
    try expectEqual(1, shared.calls);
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
    shared.calls = 0;
    try mouse(&s, window, 100, 15, true);
    try expectEqual(0, shared.calls);
    try mouse(&s, window, 100, 15, false);
    try expectEqual(1, shared.calls);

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
    shared.calls = 0;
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
    try expectEqual(3, shared.calls);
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
    shared.calls = 0;
    try window.show();
    try app.check();
    try expectEqual(34, bar.slider.knob);
    try s.headless.click(window, 7, 195);
    try app.check();
    try expectEqual(10, bar.value());
    try expectEqual(1, shared.calls);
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
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try std.testing.expectEqualStrings("0.0", n.input.text());
    try expect(n.input.widget.isFocused());

    n.input.select(0, 99);
    for ("2x.5") |c| try press(&s, window, .char(c), &.{c});
    try std.testing.expectEqualStrings("2.5", n.input.text()); // Not the x.
    try expectEqual(2.5, n.value());
    try expectEqual(2, shared.calls); // "2." is the same as "2".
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
    shared.calls = 0;
    n.input.select(0, 99);
    for ("42") |c| try press(&s, window, .char(c), &.{c});
    try expectEqual(0, shared.calls);
    try expect(other.widget.takeFocus());
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(42, n.value());
    w.when = .{ .enter_key = true };
    try expect(n.input.widget.takeFocus());
    n.input.select(0, 99);
    try press(&s, window, .char('5'), "5");
    try expectEqual(1, shared.calls);
    try press(&s, window, .enter, "\r");
    try expectEqual(2, shared.calls);
    try expect(other.widget.takeFocus());
    try app.check();
    try expectEqual(2, shared.calls);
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
    shared.calls = 0;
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
    try expectEqual(1, shared.calls);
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
    shared.calls = 0;
    _ = w.takeFocus();
    try expectEqual(0, k.current.?);
    try press(&s, window, .right, "");
    try expectEqual(1, k.current.?);
    try press(&s, window, .end, "");
    try press(&s, window, .right, "");
    try expectEqual(3, k.current.?);
    try press(&s, window, .enter, "");
    try expectEqual(1, shared.calls);
    try moveTo(&s, window, @divTrunc(all.w * 4, 10), half);
    try expectEqual(1, k.current.?);
    try single(&s, window, all.w - 15, half, .{});
    try expectEqual(.{ 3, 2 }, .{ k.current.?, shared.calls });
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

fn dialWindow(s: *Setup, look: flitz.Dial.Look) !struct { *flitz.Window, *flitz.Dial } {
    const window: *flitz.Window = try .create(200, 120, "test");
    errdefer window.destroy();
    const d: *flitz.Dial = try .create(look, &window.group, .init(0, 0, 101, 101), "");
    d.setRange(0, 100, 0);
    d.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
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
    try expectEqual(places.len - 1, shared.calls);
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
    shared.calls = 0;
    const r = v.slider.widget.rect;
    try expect(120 <= r.w);
    // Only the field gets the focus.
    try expect(v.input.widget.isFocused());
    try single(&s, window, 50 + r.right() - 2, 12, .{});
    try expectEqual(100, v.value());
    try expectText("100", v.input.text());
    try expectEqual(1, shared.calls);
    try press(&s, window, .down, "");
    try expectText("99", v.input.text());
    try expectEqual(2, shared.calls);
    try hold(&s, window, .char('a'), ctrl);
    try hold(&s, window, .home, .{ .shift = true });
    v.input.select(0, v.input.text().len);
    try typeText(&s, window, "7");
    try expectEqual(7, v.value());
    try expectEqual(3, shared.calls);
    try typeText(&s, window, "5");
    try expectEqual(75, v.value());
    try expectEqual(4, shared.calls);
    // Only at the end.
    v.group.widget.when = .{ .release = true };
    try mouse(&s, window, 50 + r.x + 60, 12, true);
    try moveTo(&s, window, 50 + r.x + 40, 12);
    try moveTo(&s, window, 50 + r.x + 30, 12);
    try expectEqual(4, shared.calls);
    try mouse(&s, window, 50 + r.x + 30, 12, false);
    try expectEqual(5, shared.calls);
    try press(&s, window, .up, "");
    try expectEqual(6, shared.calls);
    // The one at the end may destroy it.
    v.group.widget.setCallback(destroyIt, null);
    try single(&s, window, 50 + r.right() - 2, 12, .{});
    try expectEqual(0, window.group.children.items.len);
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
    shared.calls = 0;
    v.input.select(0, v.input.text().len);
    try typeText(&s, window, "4");
    try expectEqual(0, shared.calls);
    try press(&s, window, .enter, "");
    try expectEqual(1, shared.calls);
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
    shared.calls = 0;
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
    try expectEqual(1, shared.calls);
    // One undo takes it back, another one brings it again.
    try i.undo();
    try expectText("a 19.5 b", i.text());
    try i.undo();
    try expectText("a 20.5 b", i.text());
    i.select(3, 4);
    shared.calls = 1;
    // The selected digit is the one that goes on.
    for (0..2) |_| try press(&s, window, .down, "");
    try expectText("a 18.5 b", i.text());
    try expectEqual(3, shared.calls);
    // Changes to the same digits are one step, as with typing.
    try i.undo();
    try expectText("a 20.5 b", i.text());
    try i.setText("0.5");
    i.select(0, 0);
    shared.calls = 0;
    try wheel(&s, window, 20, 10, -0.5);
    try expectEqual(0, shared.calls);
    try wheel(&s, window, 20, 10, -0.5);
    try expectText("1.5", i.text());
    try expectEqual(1, shared.calls);
    // The value is always the same as with the keys.
    try press(&s, window, .down, "");
    try press(&s, window, .down, "");
    try expectText("-1.5", i.text());

    // Dragging with alt: five pixels a step, one call for each event.
    try i.setText("10");
    shared.calls = 0;
    const alt: flitz.event.Modifiers = .{ .alt = true };
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 10, .modifiers = alt }, .button = .left, .down = true, .time_ms = 0 } });
    try app.check();
    try expectText("", i.selected());
    i.select(1, 1);
    try s.headless.post(window, .{ .pointer_move = .{ .x = 5 + 17, .y = 10, .modifiers = alt } });
    try app.check();
    try expectText("13", i.text());
    try expectEqual(1, shared.calls);
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = 5, .y = 10, .modifiers = alt }, .button = .left, .down = false, .time_ms = 0 } });
    try app.check();

    i.accepts = .integer;
    try i.setText("7");
    i.select(1, 1);
    try press(&s, window, .up, "");
    try expectText("8", i.text());
    // Nothing to change, and nothing that may be changed.
    shared.calls = 0;
    i.accepts = .anything;
    try i.setText("abc");
    try press(&s, window, .up, "");
    i.read_only = true;
    try i.setText("5");
    try press(&s, window, .up, "");
    try expectText("5", i.text());
    try expectEqual(0, shared.calls);
    i.read_only = false;
    i.widget.when = .{ .enter_key = true };
    i.select(0, 0);
    try press(&s, window, .up, "");
    try expectEqual(1, shared.calls);
    i.widget.setCallback(destroyIt, null);
    try press(&s, window, .up, "");
    try expectEqual(2, shared.calls);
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
        shared.calls = 0;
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
    try expectEqual(2, shared.calls);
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
    shared.calls = 0;
    try mouse(&x.s, x.window, 60, 15, true);
    try expectEqual(0, shared.calls);
    for ([_]i32{ 75, 500, -500, 61, 60 }, [_][2]f64{ .{ 35, 75 }, .{ 60, 100 }, .{ 0, 40 }, .{ 21, 61 }, .{ 20, 60 } }) |at, wanted| {
        try moveTo(&x.s, x.window, at, 15);
        try x.expectRange(wanted[0], wanted[1]);
    }
    try expectEqual(5, shared.calls);
    try mouse(&x.s, x.window, 60, 15, false);
    r.setRange(0, 1, 0.1);
    r.setValues(0.1, 0.8);
    try x.drag(60, 69);
    try x.expectRange(0.2, 0.9);

    // Only when it is let go, and only if there is something new.
    r.setRange(0, 100, 1);
    r.setValues(20, 60);
    r.widget().when = .{ .release = true };
    shared.calls = 0;
    for ([_][3]i32{ .{ 60, 60, 0 }, .{ 60, 70, 1 }, .{ 45, 45, 1 }, .{ 45, 44, 2 } }) |v| {
        try x.drag(v[0], v[1]);
        try expectEqual(v[2], @as(i32, @intCast(shared.calls)));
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

test "the scale of a meter with hardly any range" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(300, 500, "test");
    defer window.destroy();
    const m: *flitz.Meter = try .create(.vertical, &window.group, .init(10, 10, 100, 400), "");
    m.shows_scale = true;
    m.setRange(0.3, @as(f64, 0.1) + 0.2);
    try window.show();
    try app.check();
}

test "another button while a slider is dragged" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 200, "test");
    defer window.destroy();
    const h: *flitz.Slider = try .create(.horizontal, &window.group, .init(10, 10, 112, 20), "");
    h.widget.setCallback(countCall, null);
    h.setRange(0, 100, 1);
    h.widget.when = .{ .release = true };
    shared.calls = 0;
    try window.show();
    try app.check();
    try mouse(&s, window, 13, 15, true);
    try moveTo(&s, window, 63, 15);
    for ([_]bool{ true, false }) |down| {
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = 63, .y = 15 }, .button = .right, .down = down, .time_ms = 0 } });
        try app.check();
    }
    try mouse(&s, window, 63, 15, false);
    try expectEqual(50, h.value());
    try expectEqual(1, shared.calls);
}
