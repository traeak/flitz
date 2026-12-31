// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Scales of a screen, and larger text.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const typeText = helpers.typeText;
const wheel = helpers.wheel;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const checkEveryWidget = shared.checkEveryWidget;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;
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
        const size = try @import("../label_text.zig").measureWith(.helvetica, 12, text, width, flags);
        var surface: flitz.Surface = .{ .scale = scale };
        defer surface.deinit(testing.allocator);
        try surface.resize(testing.allocator, flitz.Surface.count(width + 30, scale), flitz.Surface.count(size.h + 30, scale));
        @memset(surface.pixels, 0xffffff);
        var c: flitz.Canvas = .init(testing.allocator, &surface, &app.fonts);
        defer c.deinit();
        c.font = .helvetica;
        c.size = 12;
        c.color = .black;
        try @import("../label_text.zig").drawText(&c, text, .init(0, 0, width, size.h), flags);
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
    shared.calls = 0;
    try window.show();
    try app.check();
    try expectEqual(152, window.surface.width);
    try expectEqual(90, window.surface.height);
    try expect(s.headless.presented.eql(.init(0, 0, 152, 90)));
    // Everything but the drawing is in units.
    try expect(window.widget().rect.eql(.init(window.widget().rect.x, window.widget().rect.y, 101, 60)));
    try s.headless.click(window, 50, 30);
    try app.check();
    try expectEqual(1, shared.calls);
    try s.headless.click(window, 60, 40);
    try app.check();
    try expectEqual(1, shared.calls);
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
    shared.calls = 0;
    try hold(&f.s, f.window, plus, ctrl);
    try expectEqual(1, flitz.Style.text_scale);
    try expectEqual(1, shared.calls);
}
