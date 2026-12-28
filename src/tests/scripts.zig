// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Writing that needs more than one letter after the other.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const press = helpers.press;
const single = helpers.single;
const shared = @import("shared.zig");
const useTestFont = shared.useTestFont;
const FontDir = shared.FontDir;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };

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
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "e.ttf", .data = @embedFile("../testdata/shaping.ttf") });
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
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "e.ttf", .data = @embedFile("../testdata/shaping.ttf") });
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
