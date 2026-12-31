// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Fonts and their letters.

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
const press = helpers.press;
const single = helpers.single;
const shared = @import("shared.zig");
const ansiWindow = shared.ansiWindow;
const useTestFont = shared.useTestFont;
const FontDir = shared.FontDir;
const ctrl: flitz.event.Modifiers = .{ .ctrl = true };
const expectText = std.testing.expectEqualStrings;
const TrueType = @import("../TrueType.zig");
const Raster = @import("../Raster.zig");
const Fallback = @import("../Fallback.zig");
const emoji_fonts = .{ "emoji_colr.ttf", "emoji_cbdt.ttf", "emoji_sbix.ttf" };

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
    const collection = @embedFile("../testdata/outline.ttc");
    for ([_]TrueType{ try .init(@embedFile("../testdata/outline.otf"), 0), try .init(collection, 1), try .init(collection, 7) }, [_]f32{ 700, 900, 700 }) |f, width| {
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

const vary_font = @embedFile("../testdata/variable.ttf");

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
    const good = @embedFile("../testdata/outline.ttc");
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
    const good = @embedFile("../testdata/outline.otf");
    // The best names are broken, or no fonts at all.
    try tmp.dir.writeFile(io, .{ .sub_path = "NotoSansCJK-Regular.ttc", .data = "ttcf and nothing" });
    try tmp.dir.writeFile(io, .{ .sub_path = "SourceHanSans-Regular.otf", .data = good[0 .. good.len / 2] });
    try tmp.dir.writeFile(io, .{ .sub_path = "NotoSans-Bold.otf", .data = good });
    try tmp.dir.writeFile(io, .{ .sub_path = "zz.TTC", .data = @embedFile("../testdata/outline.ttc") });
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
    try tmp.dir.writeFile(io, .{ .sub_path = "NotoSansCJK-Regular.ttc", .data = @embedFile("../testdata/outline.ttc") });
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
    for ([_][]const u8{ "YuGothB.ttc", "YuGothL.ttc", "YuGothM.ttc" }) |name| try expect(rank("YuGothR.ttc", .other) < rank(name, .other));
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
    const line_break = @import("../line_break.zig");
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

test "the names of fonts" {
    const FontList = @import("../FontList.zig");
    var d: FontDir = try .init();
    defer d.deinit();
    try d.put("b.otf", "Outline Beta", 0, false, 700);
    try d.put("c.otf", "Outline Beta", 3, false, 700);
    try d.put("a.otf", "Outline Beta", 0, false, 700);
    try d.put("h.otf", "Outline Beta", 0, false, 700);
    try d.put("d.otf", "outline Alfa", 2, true, 700);
    try d.put("e.otf", ".utline Test", 0, false, 700);
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "f.ttc", .data = @embedFile("../testdata/outline.ttc") });
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "g.ttc", .data = "ttcf and nothing" });
    const good = @embedFile("../testdata/outline.otf");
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
    try d.tmp.dir.writeFile(testing.io, .{ .sub_path = "e.ttf", .data = @embedFile("../testdata/shaping.ttf") });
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

fn putEmoji(d: *FontDir) !void {
    inline for (emoji_fonts) |name| try d.tmp.dir.writeFile(testing.io, .{ .sub_path = name, .data = @embedFile("../testdata/" ++ name) });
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
    const data = try testing.allocator.dupe(u8, @embedFile("../testdata/shaping.ttf"));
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
    const good = @embedFile("../testdata/outline.otf");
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
