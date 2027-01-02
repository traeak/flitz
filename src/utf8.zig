// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Text from other programs, which may not be UTF-8.

const std = @import("std");

/// Some programs send Latin 1 whatever they say. A copy, if it is not UTF-8.
pub fn validText(arena: std.mem.Allocator, bytes: []const u8) error{OutOfMemory}![]const u8 {
    if (std.unicode.utf8ValidateSlice(bytes)) return bytes;
    var utf8: std.ArrayList(u8) = .empty;
    try appendLatin1(arena, &utf8, bytes);
    return utf8.items;
}

pub fn appendLatin1(gpa: std.mem.Allocator, to: *std.ArrayList(u8), bytes: []const u8) error{OutOfMemory}!void {
    for (bytes) |byte| {
        var buffer: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(byte, &buffer) catch unreachable;
        try to.appendSlice(gpa, buffer[0..n]);
    }
}

test validText {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    for ([_][2][]const u8{ .{ "", "" }, .{ "a\u{e4}\u{20ac}", "a\u{e4}\u{20ac}" }, .{ "a\xe4b", "a\u{e4}b" }, .{ "\xe2\x82", "\u{e2}\u{82}" } }) |v|
        try std.testing.expectEqualStrings(v[1], try validText(arena.allocator(), v[0]));
}
