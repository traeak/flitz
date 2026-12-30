// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! How lines of text look in widgets that only show them, such as a LogView.

const std = @import("std");

/// So many bytes of a line are shown.
const longest = 4096;

/// With spaces for tabs, and without other control characters. It is in the buffer until the next one.
pub fn shown(gpa: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) error{OutOfMemory}![]const u8 {
    out.clearRetainingCapacity();
    var column: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        if (longest <= out.items.len) {
            try out.appendSlice(gpa, "\u{2026}");
            break;
        }
        const c = text[i];
        var n: usize = std.unicode.utf8ByteSequenceLength(c) catch 1;
        if (text.len - i < n or !std.unicode.utf8ValidateSlice(text[i..][0..n])) n = 1;
        if (c == '\t') {
            const spaces = 8 - column % 8;
            try out.appendNTimes(gpa, ' ', spaces);
            column += spaces;
        } else if (!std.ascii.isControl(c)) {
            try out.appendSlice(gpa, text[i..][0..n]);
            column += 1;
        }
        i += n;
    }
    return out.items;
}
