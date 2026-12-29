// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The names of colors that the web has, as in CSS. Some are other colors than those that X11 calls so, see x11_colors.zig.

const std = @import("std");

/// By the alphabet.
const all =
    \\aliceblue f0f8ff antiquewhite faebd7 aqua 00ffff aquamarine 7fffd4 azure f0ffff beige f5f5dc bisque ffe4c4
    \\black 000000 blanchedalmond ffebcd blue 0000ff blueviolet 8a2be2 brown a52a2a burlywood deb887 cadetblue 5f9ea0
    \\chartreuse 7fff00 chocolate d2691e coral ff7f50 cornflowerblue 6495ed cornsilk fff8dc crimson dc143c cyan 00ffff
    \\darkblue 00008b darkcyan 008b8b darkgoldenrod b8860b darkgray a9a9a9 darkgreen 006400 darkgrey a9a9a9 darkkhaki bdb76b
    \\darkmagenta 8b008b darkolivegreen 556b2f darkorange ff8c00 darkorchid 9932cc darkred 8b0000 darksalmon e9967a
    \\darkseagreen 8fbc8f darkslateblue 483d8b darkslategray 2f4f4f darkslategrey 2f4f4f darkturquoise 00ced1
    \\darkviolet 9400d3 deeppink ff1493 deepskyblue 00bfff dimgray 696969 dimgrey 696969 dodgerblue 1e90ff firebrick b22222
    \\floralwhite fffaf0 forestgreen 228b22 fuchsia ff00ff gainsboro dcdcdc ghostwhite f8f8ff gold ffd700 goldenrod daa520
    \\gray 808080 green 008000 greenyellow adff2f grey 808080 honeydew f0fff0 hotpink ff69b4 indianred cd5c5c indigo 4b0082
    \\ivory fffff0 khaki f0e68c lavender e6e6fa lavenderblush fff0f5 lawngreen 7cfc00 lemonchiffon fffacd lightblue add8e6
    \\lightcoral f08080 lightcyan e0ffff lightgoldenrodyellow fafad2 lightgray d3d3d3 lightgreen 90ee90 lightgrey d3d3d3
    \\lightpink ffb6c1 lightsalmon ffa07a lightseagreen 20b2aa lightskyblue 87cefa lightslategray 778899
    \\lightslategrey 778899 lightsteelblue b0c4de lightyellow ffffe0 lime 00ff00 limegreen 32cd32 linen faf0e6
    \\magenta ff00ff maroon 800000 mediumaquamarine 66cdaa mediumblue 0000cd mediumorchid ba55d3 mediumpurple 9370db
    \\mediumseagreen 3cb371 mediumslateblue 7b68ee mediumspringgreen 00fa9a mediumturquoise 48d1cc mediumvioletred c71585
    \\midnightblue 191970 mintcream f5fffa mistyrose ffe4e1 moccasin ffe4b5 navajowhite ffdead navy 000080 oldlace fdf5e6
    \\olive 808000 olivedrab 6b8e23 orange ffa500 orangered ff4500 orchid da70d6 palegoldenrod eee8aa palegreen 98fb98
    \\paleturquoise afeeee palevioletred db7093 papayawhip ffefd5 peachpuff ffdab9 peru cd853f pink ffc0cb plum dda0dd
    \\powderblue b0e0e6 purple 800080 rebeccapurple 663399 red ff0000 rosybrown bc8f8f royalblue 4169e1 saddlebrown 8b4513
    \\salmon fa8072 sandybrown f4a460 seagreen 2e8b57 seashell fff5ee sienna a0522d silver c0c0c0 skyblue 87ceeb
    \\slateblue 6a5acd slategray 708090 slategrey 708090 snow fffafa springgreen 00ff7f steelblue 4682b4 tan d2b48c
    \\teal 008080 thistle d8bfd8 tomato ff6347 turquoise 40e0d0 violet ee82ee wheat f5deb3 white ffffff whitesmoke f5f5f5
    \\yellow ffff00 yellowgreen 9acd32
;

const Iterator = struct {
    it: std.mem.TokenIterator(u8, .any) = std.mem.tokenizeAny(u8, all, " \n"),

    const One = struct { name: []const u8, rgb: [3]u8 };

    fn next(i: *Iterator) ?One {
        const name = i.it.next() orelse return null;
        var rgb: [3]u8 = undefined;
        return .{ .name = name, .rgb = (std.fmt.hexToBytes(&rgb, i.it.next().?) catch unreachable)[0..3].* };
    }
};

/// Large and small letters are the same.
pub fn find(name: []const u8) ?[3]u8 {
    var it: Iterator = .{};
    while (it.next()) |one| if (std.ascii.eqlIgnoreCase(one.name, name)) return one.rgb;
    return null;
}

/// The name of the color that looks most like this one. Of two for the same color it is the first by the alphabet.
pub fn nearest(rgb: [3]u8) []const u8 {
    var best: []const u8 = "";
    var least = std.math.floatMax(f32);
    const wanted = labOf(rgb);
    var it: Iterator = .{};
    while (it.next()) |one| {
        const l = labOf(one.rgb);
        // Another hue is worse than a lighter or darker one.
        const d = 0.5 * square(l[0] - wanted[0]) + square(l[1] - wanted[1]) + square(l[2] - wanted[2]);
        // This one is much newer than the others, so many programs do not know it.
        if (least <= d or std.mem.eql(u8, one.name, "rebeccapurple")) continue;
        least = d;
        best = one.name;
    }
    return best;
}

fn square(x: f32) f32 {
    return x * x;
}

/// Oklab, where the same distance looks about as different everywhere: how light it is, and then from green to red and from blue to
/// yellow. See https://bottosson.github.io/posts/oklab/
fn labOf(rgb: [3]u8) [3]f32 {
    var v: [3]f32 = undefined;
    for (&v, rgb) |*to, c| {
        const s = @as(f32, @floatFromInt(c)) / 255;
        to.* = if (s <= 0.04045) s / 12.92 else std.math.pow(f32, (s + 0.055) / 1.055, 2.4);
    }
    const l = std.math.cbrt(0.4122214708 * v[0] + 0.5363325363 * v[1] + 0.0514459929 * v[2]);
    const m = std.math.cbrt(0.2119034982 * v[0] + 0.6806995451 * v[1] + 0.1073969566 * v[2]);
    const s = std.math.cbrt(0.0883024619 * v[0] + 0.2817188376 * v[1] + 0.6299787005 * v[2]);
    return .{
        0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
    };
}

test "names of web colors" {
    const expectEqual = std.testing.expectEqual;
    const expectEqualStrings = std.testing.expectEqualStrings;
    try expectEqual([3]u8{ 0, 128, 0 }, find("Green").?);
    try expectEqual([3]u8{ 250, 250, 210 }, find("lightGoldenrodYellow").?);
    try expectEqual([3]u8{ 0x66, 0x33, 0x99 }, find("rebeccapurple").?);
    for ([_][]const u8{ "", "ff0000", "light blue", "gray75", "blue1" }) |name| try expectEqual(null, find(name));
    var n: usize = 0;
    var last: []const u8 = "";
    var it: Iterator = .{};
    while (it.next()) |one| : (n += 1) {
        try std.testing.expect(std.mem.lessThan(u8, last, one.name));
        last = one.name;
        if (!std.mem.eql(u8, one.name, "rebeccapurple")) try expectEqual(one.rgb, find(nearest(one.rgb)).?);
    }
    try expectEqual(148, n);
    try expectEqualStrings("aqua", nearest(.{ 0, 255, 255 }));
    try expectEqualStrings("black", nearest(.{ 2, 0, 1 }));
    try expectEqualStrings("steelblue", nearest(.{ 0x3b, 0x74, 0xc4 }));
    // Purple, and not a red that is as light.
    try expectEqualStrings("mediumvioletred", nearest(.{ 0xa8, 0x4a, 0x8c }));
    try expectEqualStrings("cornflowerblue", nearest(.{ 0x79, 0x86, 0xcb }));
    try expectEqualStrings("gold", nearest(.{ 0xf6, 0xbf, 0x26 }));
    try expectEqualStrings("darkslateblue", nearest(.{ 0x66, 0x33, 0x99 }));
}
