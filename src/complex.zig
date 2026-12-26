// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Turns text of scripts whose letters change with their neighbors into glyphs, with the tables of
//! the font: Arabic and its relatives, Hebrew, Thai, Lao, nine scripts of India, Sinhala, Tibetan,
//! Burmese and Khmer. This goes by
//! pieces that have no influence on each other: a syllable, a letter with its marks, or Arabic
//! letters that join. They are short, so what they look like can be remembered.

const std = @import("std");
const bidi = @import("bidi.zig");
pub const OpenType = @import("OpenType.zig");
pub const TrueType = @import("TrueType.zig");
const syllables = @import("syllables.zig");
const tables = @import("unicode_tables.zig");
const Codepoints = @import("fonts.zig").Codepoints;
const Allocator = std.mem.Allocator;
const Glyph = OpenType.Glyph;
const Lookup = OpenType.Lookup;
const Category = tables.Category;
const Position = tables.Position;

pub const Script = enum(u8) {
    latin,
    greek,
    cyrillic,
    hebrew,
    arabic,
    syriac,
    nko,
    thai,
    lao,
    /// Pictures that several characters may stand for.
    emoji,
    devanagari,
    bengali,
    gurmukhi,
    gujarati,
    oriya,
    tamil,
    telugu,
    kannada,
    malayalam,
    sinhala,
    tibetan,
    burmese,
    khmer,

    pub fn isRtl(s: Script) bool {
        return switch (s) {
            .hebrew, .arabic, .syriac, .nko => true,
            else => false,
        };
    }
    /// Letters that stay what they are, except for ligatures and the distance between them.
    pub fn isPlain(s: Script) bool {
        return @backingInt(s) <= @backingInt(Script.cyrillic);
    }
    fn joins(s: Script) bool {
        return s == .arabic or s == .syriac or s == .nko;
    }
    fn isIndic(s: Script) bool {
        return @backingInt(Script.devanagari) <= @backingInt(s) and @backingInt(s) <= @backingInt(Script.malayalam);
    }
    /// Those that syllables.zig knows.
    pub fn isSyllabic(s: Script) bool {
        return @backingInt(Script.sinhala) <= @backingInt(s);
    }
    /// The newer way to write a font for it comes first.
    fn tags(s: Script) []const [4]u8 {
        return switch (s) {
            .latin => &.{"latn".*},
            .greek => &.{"grek".*},
            .cyrillic => &.{"cyrl".*},
            .hebrew => &.{"hebr".*},
            .arabic => &.{"arab".*},
            .syriac => &.{"syrc".*},
            .nko => &.{"nko ".*},
            .thai => &.{"thai".*},
            .lao => &.{"lao ".*},
            .emoji => &.{"DFLT".*},
            .devanagari => &.{ "dev2".*, "deva".* },
            .bengali => &.{ "bng2".*, "beng".* },
            .gurmukhi => &.{ "gur2".*, "guru".* },
            .gujarati => &.{ "gjr2".*, "gujr".* },
            .oriya => &.{ "ory2".*, "orya".* },
            .tamil => &.{ "tml2".*, "taml".* },
            .telugu => &.{ "tel2".*, "telu".* },
            .kannada => &.{ "knd2".*, "knda".* },
            .malayalam => &.{ "mlm2".*, "mlym".* },
            .sinhala => &.{"sinh".*},
            .tibetan => &.{"tibt".*},
            .burmese => &.{ "mym2".*, "mymr".* },
            .khmer => &.{"khmr".*},
        };
    }
};

const zwnj = 0x200c;
const zwj = 0x200d;

/// Null for all that is shown as it is, such as digits and most punctuation.
pub fn scriptOf(c: u21) ?Script {
    switch (c) {
        0...0x590 => return null,
        0x591...0x5ff, 0xfb1d...0xfb4f => return if (isIn(c, &.{ .R, .NSM })) .hebrew else null,
        0x600...0x6ff, 0x750...0x77f, 0x870...0x8ff => return if (c != 0x61c and isIn(c, &.{ .AL, .NSM })) .arabic else null,
        0x700...0x74f, 0x860...0x86f => return if (isIn(c, &.{ .AL, .NSM })) .syriac else null,
        0x7ca...0x7f5, 0x7fa, 0x7fd => return .nko,
        0xe01...0xe3a, 0xe40...0xe4e => return .thai,
        0xe81...0xece, 0xedc...0xedf => return .lao,
        0x900...0xd7f => {
            // Dandas and digits.
            if (0x64 <= c & 0x7f and c & 0x7f <= 0x6f) return null;
            if (indicOf(c)[1] == .X) return null;
            return @fromBackingInt(@intCast(@backingInt(Script.devanagari) + ((c - 0x900) >> 7)));
        },
        0xd80...0xdff, 0xf00...0x109f, 0x1780...0x17ff, 0xa9e0...0xa9ff, 0xaa60...0xaa7f => {
            // These are not seen.
            if (c == 0x17b4 or c == 0x17b5) return null;
            return if (c < 0xe00) .sinhala else if (c < 0x1000) .tibetan else if (c & ~@as(u21, 0x7f) == 0x1780) .khmer else .burmese;
        },
        else => return null,
    }
}

fn isIn(c: u21, classes: []const bidi.Class) bool {
    return std.mem.indexOfScalar(bidi.Class, classes, bidi.classOf(c)) != null;
}

/// If some of the text needs all this. Most text does not, and is not looked at any further.
pub fn isNeeded(text: []const u8) bool {
    for (text, 0..) |b, i| switch (b) {
        // U+0580 to U+1FFF, more of Burmese, Hebrew letters with marks, and what emoji consist of.
        0xd6...0xe2, 0xea, 0xef, 0xf0, 0xf3 => {
            const c = codeAt(text, i);
            if (scriptOf(c) != null or isPartOfEmoji(c)) return true;
        },
        else => {},
    };
    return false;
}

// Emoji

const text_selector = 0xfe0e;
const picture_selector = 0xfe0f;
const keycap = 0x20e3;

const Emoji = enum { no, text, picture };

fn emojiOf(c: u21) Emoji {
    switch (c) {
        0xa9, 0xae, 0x203c...0x3299, 0x1f000...0x1faff => {},
        else => return .no,
    }
    const r = bidi.rangeOf(tables.EmojiRange, &tables.emoji, c);
    return if (c < r[0] or r[1] < c) .no else if (r[2]) .picture else .text;
}

fn isFlagLetter(c: u21) bool {
    return 0x1f1e6 <= c and c <= 0x1f1ff;
}

/// The colors of skins.
fn isModifier(c: u21) bool {
    return 0x1f3fb <= c and c <= 0x1f3ff;
}

fn isTag(c: u21) bool {
    return 0xe0020 <= c and c <= 0xe007f;
}

/// Those that change the one before them.
fn isPartOfEmoji(c: u21) bool {
    return c == zwj or c == keycap or c == picture_selector or isModifier(c) or isFlagLetter(c) or isTag(c);
}

fn hasKeycap(c: u21) bool {
    return c == '#' or c == '*' or ('0' <= c and c <= '9');
}

/// The characters around this byte that are one picture, or several if the font does not have it. Null if it is text.
pub fn emojiAt(text: []const u8, at: usize) ?Piece {
    if (text[at] < 128) {
        // Most text is this.
        if (!hasKeycap(text[at]) or text.len <= at + 1 or (text[at + 1] != 0xef and text[at + 1] != 0xe2)) return null;
    } else {
        const c = codeAt(text, at);
        if (!isPartOfEmoji(c) and emojiOf(c) == .no) return null;
    }
    var start = at;
    for (0..longest) |_| {
        if (start == 0 or !goesOn(text, start)) break;
        start = previous(text, start);
    } else return null;
    const end = emojiEnd(text, start) orelse return null;
    var it: Codepoints = .{ .bytes = text[0..end], .pos = start };
    for (0..longest) |_| _ = it.next() orelse break;
    if (it.pos < end) return null;
    return if (at < end) .{ .start = start, .end = end, .script = .emoji } else null;
}

/// If the character at this byte belongs to the one before it.
fn goesOn(text: []const u8, at: usize) bool {
    const c = codeAt(text, at);
    const p = previous(text, at);
    const before = codeAt(text, p);
    if (isFlagLetter(c)) {
        // Two are a flag, counted from the first one.
        var count: usize = 0;
        var i = at;
        while (0 < i) {
            i = previous(text, i);
            if (!isFlagLetter(codeAt(text, i))) break;
            count += 1;
        }
        return count & 1 == 1;
    }
    if (before == zwj) {
        if (emojiOf(c) == .no) return false;
        // Only if there is another emoji on the other side.
        var i = p;
        for (0..longest) |_| {
            if (i == 0) return false;
            i = previous(text, i);
            const other = codeAt(text, i);
            if (emojiOf(other) != .no) return true;
            if (other == zwj or !isPartOfEmoji(other)) return false;
        }
        return false;
    }
    if (!isPartOfEmoji(c)) return false;
    return emojiOf(before) != .no or isPartOfEmoji(before) or ((c == picture_selector or c == keycap) and hasKeycap(before));
}

fn emojiEnd(text: []const u8, start: usize) ?usize {
    var it: Codepoints = .{ .bytes = text, .pos = start };
    const first = it.next().?;
    if (isFlagLetter(first)) return if (isFlagLetter(it.next() orelse return null)) it.pos else null;
    if (hasKeycap(first)) {
        var c = it.next();
        if (c == picture_selector) c = it.next();
        return if (c == keycap) it.pos else null;
    }
    var is_picture = false;
    var c = first;
    var end = it.pos;
    for (0..longest) |_| {
        switch (emojiOf(c)) {
            .no => return null,
            .text => {},
            .picture => is_picture = true,
        }
        end = it.pos;
        var next = it.next();
        if (next == text_selector) return null;
        while (next) |n| : (next = it.next()) {
            if (n != picture_selector and n != keycap and !isModifier(n) and !isTag(n)) break;
            is_picture = true;
            end = it.pos;
        }
        if (next != zwj) break;
        c = it.next() orelse break;
        if (emojiOf(c) == .no) break;
        is_picture = true;
    }
    return if (is_picture) end else null;
}

test emojiAt {
    const Case = struct { []const u8, []const usize };
    // Where the pieces end, and text is not in one.
    for ([_]Case{
        .{ "\u{1f600}\u{1f601}", &.{ 4, 8 } },
        // Text, unless something says that it is a picture.
        .{ "\u{2764}", &.{} },
        .{ "\u{2764}\u{fe0f}", &.{6} },
        .{ "\u{1f600}\u{fe0e}", &.{} },
        .{ "1\u{fe0f}\u{20e3}", &.{7} },
        .{ "#\u{20e3}", &.{4} },
        .{ "1\u{fe0f}", &.{} },
        .{ "\u{a9}", &.{} },
        .{ "\u{a9}\u{fe0f}", &.{5} },
        // Skin, a family, a flag of tags.
        .{ "\u{1f44d}\u{1f3fd}", &.{8} },
        .{ "\u{1f468}\u{200d}\u{1f469}\u{200d}\u{1f467}", &.{18} },
        .{ "\u{1f468}\u{1f3fb}\u{200d}\u{2764}\u{fe0f}\u{200d}\u{1f468}\u{1f3ff}", &.{28} },
        .{ "\u{1f3f4}\u{e0067}\u{e0062}\u{e007f}\u{1f600}", &.{ 16, 20 } },
        // Two flags, and a letter that is left.
        .{ "\u{1f1e9}\u{1f1ea}\u{1f1eb}\u{1f1f7}\u{1f1e9}", &.{ 8, 16 } },
        // A joiner that joins nothing.
        .{ "\u{1f600}\u{200d}", &.{4} },
    }) |case| {
        var start: usize = 0;
        for (case[1]) |end| {
            var at = start;
            while (at < end) {
                const p = emojiAt(case[0], at) orelse return error.TestUnexpectedResult;
                try std.testing.expectEqual(Piece{ .start = start, .end = end, .script = .emoji }, p);
                var it: Codepoints = .{ .bytes = case[0], .pos = at };
                _ = it.next();
                at = it.pos;
            }
            start = end;
        }
        var it: Codepoints = .{ .bytes = case[0], .pos = start };
        while (it.pos < case[0].len) : (_ = it.next()) try std.testing.expectEqual(null, emojiAt(case[0], it.pos));
    }
    try std.testing.expectEqual(null, emojiAt("a\u{200d}\u{1f600}", 1));
    try std.testing.expectEqual(Piece{ .start = 4, .end = 8, .script = .emoji }, emojiAt("a\u{200d}\u{1f600}", 4));
    // Much more than there is in any. All of it is text, wherever one looks.
    const link = "\u{200d}\u{1f600}";
    var many: [4 + 40 * link.len]u8 = undefined;
    @memcpy(many[0..4], "\u{1f600}");
    for (0..40) |i| @memcpy(many[4 + i * link.len ..][0..link.len], link);
    var it: Codepoints = .{ .bytes = &many };
    while (it.pos < many.len) : (_ = it.next()) try std.testing.expectEqual(null, emojiAt(&many, it.pos));
}

pub fn joiningOf(c: u21) tables.Joining {
    return bidi.rangeOf(tables.JoiningRange, &tables.joining, c)[1];
}

pub fn joinsNext(j: tables.Joining) bool {
    return j == .D or j == .L or j == .C;
}

pub fn joinsLast(j: tables.Joining) bool {
    return j == .D or j == .R or j == .C;
}

fn indicOf(c: u21) tables.IndicRange {
    if (c == zwnj) return .{ c, .ZWNJ, .END };
    if (c == zwj) return .{ c, .ZWJ, .END };
    if (c < 0x900 or 0xd7f < c) return .{ c, .X, .END };
    return bidi.rangeOf(tables.IndicRange, &tables.indic, c);
}

// Pieces

pub const Piece = struct { start: usize, end: usize, script: Script };

pub const longest = 48;

/// How many pieces on each side can change what one looks like. With these, text comes out as if all of it was shaped at
/// once, or very nearly: a Tibetan font makes vowels narrower where several come close, and moves the dots between syllables.
fn neighborsOf(script: Script) usize {
    return if (!script.isSyllabic()) 0 else if (script == .tibetan) 4 else 1;
}

/// Where the text begins and ends that a piece is shaped with. Only fonts for some scripts change syllables because of others.
pub fn surroundings(text: []const u8, p: Piece) [2]usize {
    var start = p.start;
    var end = p.end;
    const count = neighborsOf(p.script);
    for (0..count) |_| {
        if (start == 0) break;
        const q = pieceAt(text, previous(text, start)) orelse break;
        if (q.script != p.script) break;
        start = q.start;
    }
    for (0..count) |_| {
        if (end == text.len) break;
        const q = pieceAt(text, end) orelse break;
        if (q.script != p.script) break;
        end = q.end;
    }
    return .{ start, end };
}

/// The piece that the character at this byte belongs to. Null if it does not need one, or if there
/// is no end to it.
pub fn pieceAt(text: []const u8, at: usize) ?Piece {
    var script: ?Script = null;
    var start = at;
    var it: Codepoints = .{ .bytes = text, .pos = at };
    const c = it.next().?;
    script = scriptOf(c);
    if (script == null and c != zwj and c != zwnj) return null;
    if (script == null) {
        // A joiner belongs to what is before it.
        var p = at;
        for (0..longest) |_| {
            if (p == 0) return null;
            p = previous(text, p);
            const before = codeAt(text, p);
            if (before == zwj or before == zwnj) continue;
            script = scriptOf(before) orelse return null;
            break;
        } else return null;
    }
    if (script.?.isSyllabic()) {
        const found = syllables.around(text, at, script.?) orelse return null;
        return .{ .start = found[0], .end = found[1], .script = script.? };
    }
    var next = c;
    for (0..longest) |_| {
        if (start == 0) break;
        const p = previous(text, start);
        const before = codeAt(text, p);
        if (before != zwj and before != zwnj) {
            const s = scriptOf(before) orelse break;
            if (script) |known| if (s != known) break;
            // A joiner belongs to what is before it.
            if (script == null) script = s;
        }
        if (script) |s| if (isBoundary(s, text, start, next)) break;
        start = p;
        next = before;
    } else return null;
    const s = script orelse return null;
    var end = it.pos;
    for (0..longest) |_| {
        if (text.len <= end) break;
        const after = codeAt(text, end);
        if (after != zwj and after != zwnj and scriptOf(after) != s) break;
        if (isBoundary(s, text, end, after)) break;
        it = .{ .bytes = text, .pos = end };
        _ = it.next();
        end = it.pos;
    } else return null;
    return .{ .start = start, .end = end, .script = s };
}

/// If what is before this byte is not part of a word.
pub fn endsWord(text: []const u8, at: usize) bool {
    const c = codeAt(text, previous(text, at));
    return scriptOf(c) == null and c != zwj and c != zwnj and !(c < 128 and std.ascii.isAlphabetic(@intCast(c)));
}

pub fn codeAt(text: []const u8, at: usize) u21 {
    var it: Codepoints = .{ .bytes = text, .pos = at };
    return it.next().?;
}

pub fn previous(text: []const u8, end: usize) usize {
    var p = end - 1;
    while (0 < p and end - p < 4 and text[p] & 0xc0 == 0x80) p -= 1;
    var it: Codepoints = .{ .bytes = text, .pos = p };
    _ = it.next();
    return if (it.pos == end) p else end - 1;
}

/// If the character `next` at this byte has nothing to do with what is before it.
fn isBoundary(script: Script, text: []const u8, at: usize, next: u21) bool {
    if (script.joins()) {
        const j = joiningOf(next);
        if (j == .T) return false;
        var end = at;
        for (0..longest) |_| {
            if (end == 0) return true;
            end = previous(text, end);
            const last = joiningOf(codeAt(text, end));
            if (last != .T) return !(joinsNext(last) and joinsLast(j));
        }
        return true;
    }
    if (next == zwj or next == zwnj) return false;
    if (!script.isIndic()) return switch (next) {
        // These have a part that goes on the letter before them.
        0xe33, 0xeb3 => false,
        else => bidi.classOf(next) != .NSM,
    };
    switch (indicOf(next)[1]) {
        .C, .Ra, .CS, .PLACEHOLDER, .Repha, .V, .Symbol => |kind| {
            var p = previous(text, at);
            var last = indicOf(codeAt(text, p))[1];
            if ((last == .Repha or last == .CS) and kind != .V) return false;
            if (last == .ZWJ and 0 < p) {
                p = previous(text, p);
                last = indicOf(codeAt(text, p))[1];
            }
            if (last != .H or p == 0) return true;
            // A virama after a vowel sign ends the syllable.
            p = previous(text, p);
            last = indicOf(codeAt(text, p))[1];
            if (kind == .V) return last != .Ra or (0 < p and !isBoundary(script, text, p, codeAt(text, p)));
            while ((last == .N or last == .ZWJ or last == .ZWNJ) and 0 < p) {
                p = previous(text, p);
                last = indicOf(codeAt(text, p))[1];
            }
            return switch (last) {
                .C, .Ra, .CS, .PLACEHOLDER, .V => kind == .Symbol,
                else => true,
            };
        },
        // After the virama of a consonant.
        .M, .MPst => |next_kind| {
            var p = previous(text, at);
            var last = indicOf(codeAt(text, p))[1];
            while ((last == .ZWJ or last == .ZWNJ) and 0 < p) {
                p = previous(text, p);
                last = indicOf(codeAt(text, p))[1];
            }
            if (last == .SM and next_kind == .M) return true;
            if (last != .H or p == 0) return false;
            last = indicOf(codeAt(text, previous(text, p)))[1];
            return last != .M and last != .MPst;
        },
        // Signs come last.
        .N => {
            const last = indicOf(codeAt(text, previous(text, at)))[1];
            return last == .SM or last == .A;
        },
        else => return false,
    }
}

// Shaping

/// A glyph of a piece, in units of the font.
pub const Placed = struct {
    glyph: u16,
    /// The byte of the character that it stands for, from the start of the piece.
    cluster: u32,
    advance: f32,
    /// From the left end of the piece, and up from the line.
    x: f32,
    y: f32,
};

const Char = struct { code: u21, cluster: u32 };

/// Null if the font cannot do this script. `starts_word` matters for some vowel signs.
pub fn shape(gpa: Allocator, font: *const TrueType, text: []const u8, script: Script, starts_word: bool) Allocator.Error!?[]Placed {
    return shapePiece(gpa, font, text, .{ .start = 0, .end = text.len, .script = script }, starts_word, null);
}

/// A piece of the text, next to its surroundings. It is faster if the fonts have a memory.
pub fn shapePiece(gpa: Allocator, font: *const TrueType, text: []const u8, piece: Piece, starts_word: bool, memory: ?*OpenType.Memory) Allocator.Error!?[]Placed {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const list = run(arena.allocator(), font, text, piece, starts_word, memory) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidFont => return null,
    } orelse return null;
    return try gpa.dupe(Placed, list);
}

pub const Shaped = struct { piece: Piece, glyphs: []Placed };

/// A piece of a script with syllables, and those that come after it. As they have to be shaped with their surroundings,
/// this is faster than one by one. They also see what is further away, in the rare case that it matters. Returns how many there are now, 0 if the font cannot do it.
pub fn shapeFrom(gpa: Allocator, font: *const TrueType, text: []const u8, piece: Piece, memory: ?*OpenType.Memory, out: []Shaped) Allocator.Error!usize {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var s: Shaper = .init(arena.allocator(), font, piece.script, false);
    s.machine.glyphs = &s.glyphs;
    s.machine.memory = memory;
    if (!hasOwn(s.gsub orelse return 0, piece.script)) return 0;
    const from = surroundings(text, piece)[0];
    const pieces = try arena.allocator().alloc(Piece, out.len);
    var count: usize = 0;
    var next = piece;
    while (true) {
        out[count].piece = next;
        pieces[count] = .{ .start = next.start - from, .end = next.end - from, .script = next.script };
        count += 1;
        if (count == out.len or next.end == text.len) break;
        next = pieceAt(text, next.end) orelse break;
        if (next.script != piece.script) break;
    }
    const to = surroundings(text, out[count - 1].piece)[1];
    const lists = s.shapeBetween(text[from..to], pieces[0..count]) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.InvalidFont => return 0,
    };
    for (lists, 0..) |list, i| {
        errdefer for (out[0..i]) |o| gpa.free(o.glyphs);
        out[i].glyphs = try gpa.dupe(Placed, list);
    }
    return lists.len;
}

// Latin, Greek and Cyrillic

const common_features = [_]Shaper.Asked{ .{ .tag = "ccmp" }, .{ .tag = "locl" }, .{ .tag = "rlig" }, .{ .tag = "calt" }, .{ .tag = "clig" }, .{ .tag = "liga" }, .{ .tag = "rclt" } };

/// If the character can be part of a ligature, or be closer to its neighbors than others.
pub fn isSpaced(c: u21) bool {
    return switch (c) {
        0x21...0x7e, 0xa1...0xac, 0xae...0x2ff, 0x370...0x482, 0x48a...0x58f, 0x1e00...0x1fff, 0x2010...0x2027, 0x2030...0x205e, 0x20a0...0x20bf => true,
        else => false,
    };
}

/// What a letter belongs to. Null for digits, punctuation and the like.
fn alphabetOf(c: u21) ?Script {
    return switch (c) {
        'A'...'Z', 'a'...'z', 0xaa, 0xba, 0xc0...0xd6, 0xd8...0xf6, 0xf8...0x2ff, 0x1e00...0x1eff => .latin,
        0x370...0x37d, 0x37f...0x386, 0x388...0x3ff, 0x1f00...0x1fff => .greek,
        0x400...0x58f => .cyrillic,
        else => null,
    };
}

/// Null if they have nothing to do with each other.
pub fn scriptOfPair(a: u21, b: u21) ?Script {
    // Numbers keep their width when they change, and are below each other in tables.
    const digits = .{ isNumeric(a), isNumeric(b) };
    if (digits[0] and digits[1]) return null;
    const first = alphabetOf(a) orelse return alphabetOf(b) orelse .latin;
    const second = alphabetOf(b) orelse return first;
    return if (first == second) first else null;
}

fn isNumeric(c: u21) bool {
    return switch (c) {
        '0'...'9', '.', ',', ':', '+', '-', '%', 0x2212 => true,
        else => false,
    };
}

/// If the font has something else for two characters than their two glyphs, or may have it when there
/// are more of them, such as a ligature of three.
pub fn isExchanged(gpa: Allocator, font: *const TrueType, a: u21, b: u21, script: Script) Allocator.Error!bool {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const ids = [2]u32{ font.glyphIndex(a), font.glyphIndex(b) };
    return exchanges(arena.allocator(), font, ids, script) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.InvalidFont => false,
    };
}

fn exchanges(arena: Allocator, font: *const TrueType, ids: [2]u32, script: Script) OpenType.Error!bool {
    var s: Shaper = .init(arena, font, script, false);
    try s.takeGlyphs(ids);
    try s.exchangeAll();
    const list = s.glyphs.items;
    var lookups: std.ArrayList(Lookup) = .empty;
    if (s.gsub) |g| for (common_features) |t| {
        _ = try g.find(t.tag, &lookups, arena, t.mask);
    };
    if (try OpenType.isInLigature(&font.layout, lookups.items, @intCast(ids[0]), @intCast(ids[1]))) return true;
    return list.len != 2 or list[0].id != ids[0] or list[1].id != ids[1];
}

/// How much farther apart two glyphs are than their widths say, in units of the font.
pub fn kerning(gpa: Allocator, font: *const TrueType, a: u32, b: u32, script: Script) Allocator.Error!i32 {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    return findKerning(arena.allocator(), font, .{ a, b }, script) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        error.InvalidFont => 0,
    };
}

fn findKerning(arena: Allocator, font: *const TrueType, ids: [2]u32, script: Script) OpenType.Error!i32 {
    var s: Shaper = .init(arena, font, script, false);
    try s.takeGlyphs(ids);
    try s.placeAll();
    var total: i64 = 0;
    for (s.glyphs.items, ids) |g, id| total += @as(i64, g.advance) - @as(i64, @intFromFloat(font.advance(id)));
    return std.math.cast(i32, total) orelse error.InvalidFont;
}

/// The width of a ligature belongs to all of its letters, so that the cursor can go between them.
fn share(arena: Allocator, text: []const u8, list: []const Placed) Allocator.Error![]Placed {
    var out: std.ArrayList(Placed) = .empty;
    var i: usize = 0;
    while (i < list.len) {
        const cluster = list[i].cluster;
        var width: f32 = 0;
        const start = i;
        while (i < list.len and list[i].cluster == cluster) : (i += 1) width += list[i].advance;
        const end = if (i < list.len) list[i].cluster else text.len;
        var letters: usize = 0;
        var it: Codepoints = .{ .bytes = text, .pos = cluster };
        while (it.pos < end) : (letters += 1) _ = it.next();
        if (letters < 2) {
            try out.appendSlice(arena, list[start..i]);
            continue;
        }
        const part = width / @as(f32, @floatFromInt(letters));
        for (list[start..i], 0..) |g, k| {
            var first = g;
            first.advance = if (k == 0) part else 0;
            try out.append(arena, first);
        }
        it.pos = cluster;
        _ = it.next();
        while (it.pos < end) {
            try out.append(arena, .{ .glyph = 0xffff, .cluster = @intCast(it.pos), .advance = part, .x = 0, .y = 0 });
            _ = it.next();
        }
    }
    return out.items;
}

fn run(arena: Allocator, font: *const TrueType, around: []const u8, piece: Piece, starts_word: bool, memory: ?*OpenType.Memory) OpenType.Error!?[]Placed {
    const script = piece.script;
    const text = around[piece.start..piece.end];
    if (script == .emoji) {
        // Some fonts expect the selectors and others do not. The one with fewer glyphs is right.
        const without = try placeEmoji(arena, font, text, false);
        if (countShown(without) <= 1 or font.glyphIndex(picture_selector) == 0) return without;
        const with = try placeEmoji(arena, font, text, true);
        return if (countShown(with) < countShown(without)) with else without;
    }
    var s: Shaper = .init(arena, font, script, starts_word);
    s.machine.glyphs = &s.glyphs;
    s.machine.memory = memory;
    if (script.isPlain()) {
        // Without tables there is nothing to do.
    } else if (script.joins()) {
        const g = s.gsub orelse return null;
        if (!try s.hasFeature(g, "fina") or !try s.hasFeature(g, "init")) return null;
    } else if (script.isIndic() or script.isSyllabic()) {
        const g = s.gsub orelse return null;
        if (!hasOwn(g, script)) return null;
        if (script.isSyllabic()) return (try s.shapeBetween(around, &.{piece}))[0];
    } else {
        const g = s.gpos orelse return null;
        if (!try s.hasFeature(g, "mark")) return null;
    }
    try s.readText(text);
    if (script.joins()) try s.joinLetters() else if (script.isIndic()) try s.shapeSyllable() else try s.exchangeAll();
    try s.placeAll();
    const placed = try s.finish();
    return if (script.isPlain()) try share(arena, text, placed) else placed;
}

/// If the font says how to shape this script, and not only others.
fn hasOwn(g: OpenType.Script, script: Script) bool {
    for (script.tags()) |tag| if (std.mem.eql(u8, &g.tag, &tag)) return true;
    return false;
}

/// How many of these are not hidden.
pub fn countShown(list: []const Placed) usize {
    var n: usize = 0;
    for (list) |g| n += @intFromBool(g.glyph != 0xffff);
    return n;
}

fn placeEmoji(arena: Allocator, font: *const TrueType, text: []const u8, keep: bool) OpenType.Error![]Placed {
    var s: Shaper = .init(arena, font, .emoji, false);
    s.machine.glyphs = &s.glyphs;
    var it: Codepoints = .{ .bytes = text };
    while (true) {
        const cluster: u32 = @intCast(it.pos);
        const c = it.next() orelse break;
        const id = std.math.cast(u16, font.glyphIndex(c)) orelse return error.InvalidFont;
        if (c == picture_selector and !keep) continue;
        // To these fonts a joiner is like any other.
        try s.glyphs.append(arena, .{ .id = id, .cluster = cluster, .code = c, .kind = .base });
    }
    try s.exchangeAll();
    for (s.glyphs.items) |*g| {
        const is_hidden = !g.is_substituted and (g.code == zwj or g.code == picture_selector or isTag(g.code));
        g.is_joiner = is_hidden;
        g.advance = if (is_hidden) 0 else @intFromFloat(font.advance(g.id));
    }
    return s.finish();
}

/// The bits of features that only apply to some glyphs.
const Bit = struct {
    const isol = 1 << 1;
    const fina = 1 << 2;
    const medi = 1 << 3;
    const init = 1 << 4;
    const fin2 = 1 << 5;
    const fin3 = 1 << 6;
    const med2 = 1 << 7;
    const rphf = 1 << 8;
    const pref = 1 << 9;
    const blwf = 1 << 10;
    const abvf = 1 << 11;
    const half = 1 << 12;
    const pstf = 1 << 13;
    const cfar = 1 << 14;
};

const Shaper = struct {
    arena: Allocator,
    font: *const TrueType,
    script: Script,
    starts_word: bool,
    glyphs: std.ArrayList(Glyph) = .empty,
    machine: OpenType.Machine,
    gsub: ?OpenType.Script,
    gpos: ?OpenType.Script,

    /// The list of glyphs has to be set after that, as this moves.
    fn init(arena: Allocator, font: *const TrueType, wanted: Script, starts_word: bool) Shaper {
        return .{
            .arena = arena,
            .font = font,
            .script = wanted,
            .starts_word = starts_word,
            .machine = .{ .font = &font.layout, .gpa = arena, .glyphs = undefined, .rtl = wanted.isRtl(), .table = font.layout.gsub },
            .gsub = OpenType.script(font.layout.gsub, wanted.tags()),
            .gpos = OpenType.script(font.layout.gpos, wanted.tags()),
        };
    }

    fn takeGlyphs(s: *Shaper, ids: [2]u32) OpenType.Error!void {
        s.machine.glyphs = &s.glyphs;
        for (ids, 0..) |wide, i| {
            const id = std.math.cast(u16, wide) orelse return error.InvalidFont;
            try s.glyphs.append(s.arena, .{ .id = id, .cluster = @intCast(i), .code = 'a', .kind = if (s.font.layout.hasKinds()) s.font.layout.kindOf(id) else .base });
        }
    }

    fn hasFeature(s: *Shaper, from: OpenType.Script, tag: *const [4]u8) OpenType.Error!bool {
        var list: std.ArrayList(Lookup) = .empty;
        return from.find(tag, &list, s.arena, OpenType.everywhere);
    }

    fn isSpacedByGpos(s: *Shaper) OpenType.Error!bool {
        return if (s.gpos) |g| try s.hasFeature(g, "kern") else false;
    }

    // The characters

    fn has(s: *Shaper, c: u21) bool {
        return s.font.glyphIndex(c) != 0;
    }

    fn readText(s: *Shaper, text: []const u8) OpenType.Error!void {
        var chars: std.ArrayList(Char) = .empty;
        var it: Codepoints = .{ .bytes = text };
        while (true) {
            // All of a syllable is one, as its parts change places.
            const cluster: u32 = if (s.script.joins() or s.script.isPlain()) @intCast(it.pos) else 0;
            const c = it.next() orelse break;
            try s.addParts(&chars, c, cluster);
        }
        var i: usize = 0;
        while (i < chars.items.len) {
            if (combiningOf(chars.items[i].code, s.script) == 0) {
                i += 1;
                continue;
            }
            const start = i;
            while (i < chars.items.len and combiningOf(chars.items[i].code, s.script) != 0) i += 1;
            s.sortMarks(chars.items[start..i]);
        }
        // Letters and marks that the font has as one.
        var k: usize = 1;
        var letter: usize = 0;
        while (k < chars.items.len) {
            const c = chars.items[k];
            const class = combiningOf(c.code, s.script);
            const composes = switch (s.script) {
                // Their vowels stay apart.
                .sinhala, .tibetan, .khmer => false,
                .burmese => class == 0,
                else => class != 0,
            };
            const free = letter + 1 == k or combiningOf(chars.items[k - 1].code, s.script) < class;
            if (composes and free) if (compose(chars.items[letter].code, c.code)) |both| if (s.has(both)) {
                chars.items[letter].code = both;
                _ = chars.orderedRemove(k);
                continue;
            };
            if (class == 0) letter = k;
            k += 1;
        }
        const has_kinds = s.font.layout.hasKinds();
        for (chars.items) |c| {
            const id = std.math.cast(u16, s.font.glyphIndex(c.code)) orelse return error.InvalidFont;
            const joiner = c.code == zwj or c.code == zwnj;
            try s.glyphs.append(s.arena, .{
                .id = id,
                .cluster = c.cluster,
                .code = c.code,
                .kind = if (has_kinds) s.font.layout.kindOf(id) else if (!joiner and bidi.classOf(c.code) == .NSM) .mark else .base,
                .is_joiner = c.code == zwj,
                .is_non_joiner = c.code == zwnj,
            });
        }
    }

    fn addParts(s: *Shaper, chars: *std.ArrayList(Char), c: u21, cluster: u32) OpenType.Error!void {
        const more: Char = .{ .code = c, .cluster = cluster };
        switch (c) {
            // A vowel sign that has a ring, which goes on the letter, below the marks for tones.
            0xe33, 0xeb3 => if (s.has(c - 0xe33 + 0xe4d) and s.has(c - 1)) {
                var at = chars.items.len;
                while (0 < at and isAbove(chars.items[at - 1].code)) at -= 1;
                try chars.insert(s.arena, at, .{ .code = c - 0xe33 + 0xe4d, .cluster = cluster });
                return chars.append(s.arena, .{ .code = c - 1, .cluster = cluster });
            },
            // Taken apart so that the marks can be sorted. They are put together again after that.
            0x622...0x626 => for (tables.compositions) |p| if (p[2] == c and s.has(p[0]) and s.has(p[1])) {
                try chars.append(s.arena, .{ .code = p[0], .cluster = cluster });
                return chars.append(s.arena, .{ .code = p[1], .cluster = cluster });
            },
            0x900...0xdff, 0xf00...0x17ff => if (syllables.partsOf(c)) |parts| {
                const all = for (parts) |part| {
                    if (part != 0 and !s.has(part)) break false;
                } else true;
                if (all) {
                    for (parts) |part| if (part != 0) try chars.append(s.arena, .{ .code = part, .cluster = cluster });
                    return;
                }
            },
            else => {},
        }
        try chars.append(s.arena, more);
    }

    fn isAbove(c: u21) bool {
        return switch (c & ~@as(u21, 0x80)) {
            0xe31, 0xe34...0xe37, 0xe3b, 0xe47...0xe4e => true,
            else => false,
        };
    }

    fn compose(a: u21, b: u21) ?u21 {
        for (tables.compositions) |c| if (c[0] == a and c[1] == b) return c[2];
        return null;
    }

    /// Those that are closer to the letter first, as far as it matters.
    fn sortMarks(s: *Shaper, marks: []Char) void {
        std.mem.sort(Char, marks, s.script, struct {
            fn less(script: Script, a: Char, b: Char) bool {
                return combiningOf(a.code, script) < combiningOf(b.code, script);
            }
        }.less);
        if (s.script != .arabic) return;
        // Hamza and the like are part of the letter.
        var done: usize = 0;
        for ([_]u8{ 220, 230 }) |class| {
            var i = done;
            while (i < marks.len and combiningOf(marks[i].code, s.script) < class) i += 1;
            const start = i;
            while (i < marks.len and combiningOf(marks[i].code, s.script) == class and isPartOfLetter(marks[i].code)) i += 1;
            std.mem.rotate(Char, marks[done..i], start - done);
            done += i - start;
        }
    }

    fn isPartOfLetter(c: u21) bool {
        return switch (c) {
            0x654, 0x655, 0x658, 0x6dc, 0x6e3, 0x6e7, 0x6e8, 0x8ca, 0x8cb, 0x8cd...0x8cf, 0x8d3, 0x8f3 => true,
            else => false,
        };
    }

    // Exchanging glyphs

    const Asked = struct {
        tag: *const [4]u8,
        mask: u32 = OpenType.everywhere,
        /// Joiners are nothing to these.
        skips: bool = false,
    };

    /// These features, all at once.
    fn stage(s: *Shaper, from: ?OpenType.Script, tags: []const Asked, sees_joiners: bool) OpenType.Error!void {
        const g = from orelse return;
        var list: std.ArrayList(Lookup) = .empty;
        for (tags) |t| {
            const from_here = list.items.len;
            _ = try g.find(t.tag, &list, s.arena, t.mask);
            for (list.items[from_here..]) |*l| {
                l.sees_joiners = sees_joiners and !t.skips;
                l.skips_non_joiners = s.script.isSyllabic() and s.script != .khmer;
            }
        }
        try s.machine.applyAll(list.items);
    }

    fn exchangeAll(s: *Shaper) OpenType.Error!void {
        try s.stage(s.gsub, &common_features, false);
    }

    fn joinLetters(s: *Shaper) OpenType.Error!void {
        var last: ?usize = null;
        const list = s.glyphs.items;
        const forms = struct {
            /// Joined to the last one, to the next one.
            fn bit(before: bool, after: bool) u32 {
                return if (before) (if (after) Bit.medi else Bit.fina) else if (after) Bit.init else Bit.isol;
            }
        };
        var joined = false;
        for (list, 0..) |*g, i| {
            const j = joiningOf(g.code);
            if (j == .T) continue;
            const joins = if (last) |l| joinsNext(joiningOf(list[l].code)) and joinsLast(j) else false;
            if (last) |l| if (joiningOf(list[l].code) != .U) {
                list[l].mask |= forms.bit(joined, joins);
            };
            joined = joins;
            last = i;
        }
        if (last) |l| if (joiningOf(list[l].code) != .U) {
            list[l].mask |= forms.bit(joined, false);
        };
        if (s.script == .syriac) for (list, 0..) |*g, i| {
            // The alaph at the end of a word looks different after some letters.
            if (g.code != 0x710 or g.mask & (Bit.isol | Bit.fina) == 0) continue;
            const before: ?u21 = for (0..i) |k| {
                if (joiningOf(list[i - 1 - k].code) != .T) break list[i - 1 - k].code;
            } else null;
            const b = before orelse continue;
            if (g.mask & Bit.fina != 0) continue;
            g.mask = OpenType.everywhere | @as(u32, if (b == 0x715 or b == 0x716 or b == 0x72a or b == 0x72f) Bit.fin3 else Bit.fin2);
        };
        try s.stage(s.gsub, &.{ .{ .tag = "ccmp" }, .{ .tag = "locl" } }, false);
        for ([_]Asked{
            .{ .tag = "isol", .mask = Bit.isol },
            .{ .tag = "fina", .mask = Bit.fina },
            .{ .tag = "fin2", .mask = Bit.fin2 },
            .{ .tag = "fin3", .mask = Bit.fin3 },
            .{ .tag = "medi", .mask = Bit.medi },
            .{ .tag = "med2", .mask = Bit.med2 },
            .{ .tag = "init", .mask = Bit.init },
        }) |t| try s.stage(s.gsub, &.{t}, false);
        try s.stage(s.gsub, &.{.{ .tag = "rlig" }}, true);
        try s.stage(s.gsub, &.{.{ .tag = "calt" }}, true);
        try s.stage(s.gsub, &.{ .{ .tag = "liga" }, .{ .tag = "clig" }, .{ .tag = "rclt" }, .{ .tag = "mset" } }, true);
    }

    // Syllables of India

    const Rules = struct {
        virama: u21,
        /// Where the hook goes that stands for a ra at the start.
        reph: Position,
        reph_by: enum { implicit, explicit, repha } = .implicit,
        /// If consonants before the main one can take their form below it.
        below_before: bool = true,
    };

    fn rules(s: *Shaper) Rules {
        return switch (s.script) {
            .devanagari => .{ .virama = 0x94d, .reph = .BEFORE_POST },
            .bengali => .{ .virama = 0x9cd, .reph = .AFTER_SUB },
            .gurmukhi => .{ .virama = 0xa4d, .reph = .BEFORE_SUB },
            .gujarati => .{ .virama = 0xacd, .reph = .BEFORE_POST },
            .oriya => .{ .virama = 0xb4d, .reph = .AFTER_MAIN },
            .tamil => .{ .virama = 0xbcd, .reph = .AFTER_POST },
            .telugu => .{ .virama = 0xc4d, .reph = .AFTER_POST, .reph_by = .explicit, .below_before = false },
            .kannada => .{ .virama = 0xccd, .reph = .AFTER_POST, .below_before = false },
            else => .{ .virama = 0xd4d, .reph = .AFTER_MAIN, .reph_by = .repha },
        };
    }

    fn would(s: *Shaper, tag: *const [4]u8, glyphs: []const u16) OpenType.Error!bool {
        var list: std.ArrayList(Lookup) = .empty;
        _ = try s.gsub.?.find(tag, &list, s.arena, OpenType.everywhere);
        return s.machine.wouldChange(list.items, glyphs);
    }

    fn category(g: Glyph) Category {
        return @fromBackingInt(@intCast(g.category));
    }
    fn position(g: Glyph) Position {
        return @fromBackingInt(@intCast(g.position));
    }
    fn setPosition(g: *Glyph, p: Position) void {
        g.position = @backingInt(p);
    }

    /// Once letters are part of a ligature they are not what they were.
    fn is(g: Glyph, wanted: []const Category) bool {
        return !g.is_ligated and std.mem.indexOfScalar(Category, wanted, category(g)) != null;
    }
    fn isJoiner(g: Glyph) bool {
        return is(g, &.{ .ZWJ, .ZWNJ });
    }
    fn isHalant(g: Glyph) bool {
        return is(g, &.{.H});
    }
    fn isConsonant(g: Glyph) bool {
        return is(g, &.{ .C, .CS, .Ra, .CM, .V, .PLACEHOLDER });
    }
    fn isLigature(g: Glyph) bool {
        return g.is_ligated and !g.is_multiplied;
    }

    fn shapeSyllable(s: *Shaper) OpenType.Error!void {
        const r = s.rules();
        const old = s.gsub.?.tag[3] != '2';
        for (s.glyphs.items) |*g| {
            const known = indicOf(g.code);
            g.category = @backingInt(known[1]);
            g.position = @backingInt(known[2]);
        }
        try s.stage(s.gsub, &.{ .{ .tag = "locl" }, .{ .tag = "ccmp" } }, false);
        const is_syllable = 0 < s.glyphs.items.len and !is(s.glyphs.items[0], &.{ .X, .Symbol });
        if (is_syllable) try s.orderBefore(r, old);
        for ([_]Asked{
            .{ .tag = "nukt" },
            .{ .tag = "akhn" },
            .{ .tag = "rphf", .mask = Bit.rphf },
            .{ .tag = "rkrf" },
            .{ .tag = "pref", .mask = Bit.pref },
            .{ .tag = "blwf", .mask = Bit.blwf },
            .{ .tag = "abvf", .mask = Bit.abvf },
            .{ .tag = "half", .mask = Bit.half },
            .{ .tag = "pstf", .mask = Bit.pstf },
            .{ .tag = "vatu" },
            .{ .tag = "cjct" },
        }) |t| try s.stage(s.gsub, &.{t}, true);
        if (is_syllable) try s.orderAfter(r);
        try s.stage(s.gsub, &.{
            .{ .tag = "init", .mask = Bit.init },
            .{ .tag = "pres" },
            .{ .tag = "abvs" },
            .{ .tag = "blws" },
            .{ .tag = "psts" },
            .{ .tag = "haln" },
            .{ .tag = "calt" },
            .{ .tag = "clig" },
            .{ .tag = "rlig" },
            .{ .tag = "rclt" },
        }, true);
    }

    /// Puts the glyphs in the order that fonts expect, and tells which features they can have.
    fn orderBefore(s: *Shaper, r: Rules, old: bool) OpenType.Error!void {
        const list = s.glyphs.items;
        const end = list.len;
        const virama = std.math.cast(u16, s.font.glyphIndex(r.virama)) orelse 0;
        if (virama != 0) for (list) |*g| if (position(g.*) == .BASE_C) {
            const both = [3]u16{ virama, g.id, virama };
            if (try s.would("blwf", both[0..2]) or try s.would("blwf", both[1..3]) or
                try s.would("vatu", both[0..2]) or try s.would("vatu", both[1..3]))
            {
                setPosition(g, .BELOW_C);
            } else if (try s.would("pstf", both[0..2]) or try s.would("pstf", both[1..3]) or
                try s.would("pref", both[0..2]) or try s.would("pref", both[1..3])) setPosition(g, .POST_C);
        };
        if (s.script == .kannada and 3 <= end and is(list[0], &.{.Ra}) and is(list[1], &.{.H}) and is(list[2], &.{.ZWJ}))
            std.mem.swap(Glyph, &list[1], &list[2]);

        // The main consonant is the last one that is not written below or after another.
        var base = end;
        var has_reph = false;
        var limit: usize = 0;
        if (r.reph_by == .repha) {
            if (category(list[0]) == .Repha) {
                limit = 1;
                has_reph = true;
            }
        } else if (3 <= end and try s.hasFeature(s.gsub.?, "rphf") and
            (if (r.reph_by == .implicit) !isJoiner(list[2]) else category(list[2]) == .ZWJ))
        {
            const three = [3]u16{ list[0].id, list[1].id, list[2].id };
            if (try s.would("rphf", three[0..2]) or (r.reph_by == .explicit and try s.would("rphf", &three))) {
                limit = 2;
                has_reph = true;
            }
        }
        if (has_reph) {
            while (limit < end and isJoiner(list[limit])) limit += 1;
            base = 0;
        }
        var i = end;
        var seen_below = false;
        while (limit < i) {
            i -= 1;
            if (isConsonant(list[i])) {
                const p = position(list[i]);
                base = i;
                if (p != .BELOW_C and (p != .POST_C or seen_below)) break;
                if (p == .BELOW_C) seen_below = true;
            } else if (0 < i and category(list[i]) == .ZWJ and category(list[i - 1]) == .H) break;
        }
        if (has_reph and base == 0 and limit <= 2) has_reph = false;

        for (list[0..@min(base, end)]) |*g| g.position = @min(g.position, @backingInt(Position.PRE_C));
        if (base < end) setPosition(&list[base], .BASE_C);
        if (has_reph) setPosition(&list[0], .RA_TO_BECOME_REPH);

        // Older fonts want the virama after the consonants that are below the main one.
        if (old and base < end) for (base + 1..end) |k| if (category(list[k]) == .H) {
            var j = end - 1;
            while (k < j) : (j -= 1) if (isConsonant(list[j]) or (s.script == .kannada and category(list[j]) == .H)) break;
            if (category(list[j]) != .H and k < j) std.mem.rotate(Glyph, list[k .. j + 1], 1);
            break;
        };

        // Signs without a place of their own stay with what is before them.
        var last: Position = .START;
        for (list, 0..) |*g, k| {
            if (is(g.*, &.{ .ZWJ, .ZWNJ, .N, .RS, .CM, .H })) {
                setPosition(g, last);
                if (category(g.*) == .H and last == .PRE_M) {
                    var j = k;
                    while (0 < j) : (j -= 1) if (position(list[j - 1]) != .PRE_M) {
                        g.position = list[j - 1].position;
                        break;
                    };
                }
            } else if (position(g.*) != .SMVD) {
                if (category(g.*) == .MPst and 0 < k and category(list[k - 1]) == .SM) list[k - 1].position = g.position;
                last = position(g.*);
            }
        }
        // And consonants after the main one take what is before them along.
        if (base < end) {
            var from = base;
            for (base + 1..end) |k| {
                if (isConsonant(list[k])) {
                    for (list[from + 1 .. k]) |*g| if (g.position < @backingInt(Position.SMVD)) {
                        g.position = list[k].position;
                    };
                    from = k;
                } else if (is(list[k], &.{ .M, .MPst })) from = k;
            }
        }
        std.mem.sort(Glyph, list, {}, struct {
            fn less(_: void, a: Glyph, b: Glyph) bool {
                return a.position < b.position;
            }
        }.less);
        base = end;
        var first_left: ?usize = null;
        var last_left: usize = 0;
        for (list, 0..) |g, k| {
            if (position(g) == .BASE_C) {
                base = k;
                break;
            }
            if (position(g) == .PRE_M) {
                if (first_left == null) first_left = k;
                last_left = k;
            }
        }
        // Several vowel signs at the left are written from the inside out.
        if (first_left) |f| if (f < last_left) {
            std.mem.reverse(Glyph, list[f .. last_left + 1]);
            var from = f;
            for (f..last_left + 1) |j| if (is(list[j], &.{ .M, .MPst })) {
                std.mem.reverse(Glyph, list[from .. j + 1]);
                from = j + 1;
            };
        };

        for (list) |*g| {
            if (position(g.*) != .RA_TO_BECOME_REPH) break;
            g.mask |= Bit.rphf;
        }
        for (list[0..base]) |*g| g.mask |= Bit.half | @as(u32, if (!old and r.below_before) Bit.blwf else 0);
        if (base < end) for (list[base + 1 ..]) |*g| {
            g.mask |= Bit.blwf | Bit.abvf | Bit.pstf;
        };
        if (old and s.script == .devanagari) for (0..base) |k| {
            if (k + 1 < base and category(list[k]) == .Ra and category(list[k + 1]) == .H and (k + 2 == base or category(list[k + 2]) != .ZWJ)) {
                list[k].mask |= Bit.blwf;
                list[k + 1].mask |= Bit.blwf;
            }
        };
        if (base + 2 < end and try s.hasFeature(s.gsub.?, "pref")) for (base + 1..end - 1) |k| {
            if (!try s.would("pref", &.{ list[k].id, list[k + 1].id })) continue;
            list[k].mask |= Bit.pref;
            list[k + 1].mask |= Bit.pref;
            break;
        };
        for (1..end) |k| if (isJoiner(list[k])) {
            const separates = category(list[k]) == .ZWNJ;
            var j = k;
            while (0 < j) {
                j -= 1;
                if (separates) list[j].mask &= ~@as(u32, Bit.half);
                if (isConsonant(list[j])) break;
            }
        };
    }

    /// Now that it is known what became of the consonants.
    fn orderAfter(s: *Shaper, r: Rules) OpenType.Error!void {
        const list = s.glyphs.items;
        const end = list.len;
        if (end == 0) return;
        const virama = std.math.cast(u16, s.font.glyphIndex(r.virama)) orelse 0;
        if (virama != 0) for (list) |*g| if (g.id == virama and g.is_ligated and g.is_multiplied) {
            g.category = @backingInt(Category.H);
            g.is_ligated = false;
            g.is_multiplied = false;
        };
        const slides = s.script == .malayalam or s.script == .tamil;
        var try_pref = try s.hasFeature(s.gsub.?, "pref");
        var base: usize = 0;
        while (base < end) : (base += 1) {
            if (@backingInt(position(list[base])) < @backingInt(Position.BASE_C)) continue;
            if (try_pref and base + 1 < end) for (base + 1..end) |i| if (list[i].mask & Bit.pref != 0) {
                if (!(list[i].is_substituted and isLigature(list[i]))) {
                    // It did not take that form, so it is the main one.
                    base = i;
                    while (base < end and isHalant(list[base])) base += 1;
                    if (base < end) setPosition(&list[base], .BASE_C);
                    try_pref = false;
                }
                break;
            };
            if (base == end) break;
            if (s.script == .malayalam) {
                var i = base + 1;
                while (i < end) : (i += 1) {
                    while (i < end and isJoiner(list[i])) i += 1;
                    if (i == end or !isHalant(list[i])) break;
                    i += 1;
                    while (i < end and isJoiner(list[i])) i += 1;
                    if (i < end and isConsonant(list[i]) and position(list[i]) == .BELOW_C) {
                        base = i;
                        setPosition(&list[base], .BASE_C);
                    }
                }
            }
            if (0 < base and @backingInt(Position.BASE_C) < @backingInt(position(list[base]))) base -= 1;
            break;
        }
        if (base == end and 0 < base and is(list[base - 1], &.{.ZWJ})) base -= 1;
        if (base < end) while (0 < base and is(list[base], &.{ .N, .H })) {
            base -= 1;
        };

        // Vowel signs at the left go before the main consonant, but after a visible virama.
        if (1 < end and 0 < base) {
            var to = if (base == end) base -| 2 else base - 1;
            if (!slides) {
                while (true) {
                    while (0 < to and !is(list[to], &.{ .M, .MPst, .H })) to -= 1;
                    if (isHalant(list[to]) and position(list[to]) != .PRE_M) {
                        if (to + 1 < end and category(list[to + 1]) == .ZWJ and 0 < to) {
                            to -= 1;
                            continue;
                        }
                    } else to = 0;
                    break;
                }
            }
            if (0 < to and position(list[to]) != .PRE_M) {
                var i = to;
                while (0 < i) : (i -= 1) if (position(list[i - 1]) == .PRE_M) {
                    if (i - 1 < base and base <= to) base -= 1;
                    std.mem.rotate(Glyph, list[i - 1 .. to + 1], 1);
                    if (to == 0) break;
                    to -= 1;
                };
            }
        }

        if (1 < end and position(list[0]) == .RA_TO_BECOME_REPH and (category(list[0]) == .Repha) != isLigature(list[0])) {
            const to = placeOfReph(list, base, r.reph);
            std.mem.rotate(Glyph, list[0 .. to + 1], 1);
            if (0 < base and base <= to) base -= 1;
        }

        // A consonant that is written before the main one, but spoken after it.
        if (try_pref and base + 1 < end) for (base + 1..end) |i| if (list[i].mask & Bit.pref != 0) {
            if (isLigature(list[i])) {
                var to = base;
                if (!slides) while (0 < to and !is(list[to - 1], &.{ .M, .MPst, .H })) {
                    to -= 1;
                };
                if (0 < to and isHalant(list[to - 1]) and isJoiner(list[to])) to += 1;
                if (to < i) std.mem.rotate(Glyph, list[to .. i + 1], i - to);
                if (to <= base and base < i) base += 1;
            }
            break;
        };
        if (position(list[0]) == .PRE_M and s.starts_word) list[0].mask |= Bit.init;
    }

    fn placeOfReph(list: []const Glyph, base: usize, wanted: Position) usize {
        const end = list.len;
        const after_halant = for (1..end) |i| {
            if (base <= i) break null;
            if (isHalant(list[i])) break if (i + 1 < base and isJoiner(list[i + 1])) i + 1 else i;
        } else null;
        if (after_halant) |i| return i;
        if (wanted == .AFTER_MAIN or wanted == .AFTER_SUB) {
            var to = base;
            while (to + 1 < end) : (to += 1) {
                const p = position(list[to + 1]);
                if (wanted == .AFTER_MAIN and @backingInt(Position.AFTER_MAIN) < @backingInt(p)) break;
                if (wanted == .AFTER_SUB and (p == .POST_C or p == .AFTER_POST or p == .SMVD)) break;
            }
            if (to < end) return to;
        }
        var to = end - 1;
        while (0 < to and position(list[to]) == .SMVD) to -= 1;
        if (isHalant(list[to])) for (list[@min(base + 1, to)..to]) |g| if (is(g, &.{ .M, .MPst })) {
            to -|= 1;
        };
        return to;
    }

    // Sinhala, Tibetan, Burmese and Khmer

    /// A font from before there were rules for Burmese, which does all by itself.
    fn isOld(s: *Shaper) bool {
        const g = s.gsub orelse return false;
        return std.mem.eql(u8, &g.tag, "mymr");
    }

    /// Syllables that follow each other, as the font has them between others. They only see each other once each of them
    /// is in order. Fewer of them, but at least one, if the font does not have all characters.
    fn shapeBetween(s: *Shaper, text: []const u8, pieces: []const Piece) OpenType.Error![][]Placed {
        const first = pieces[0];
        var all: std.ArrayList(Glyph) = .empty;
        var start = first.start;
        while (0 < start) {
            const q = pieceAt(text, previous(text, start)) orelse break;
            if (!s.hasAll(text[q.start..q.end])) break;
            start = q.start;
        }
        while (start < text.len) {
            const end = if (start == first.start) first.end else if (pieceAt(text, start)) |q| q.end else break;
            if (first.end < end and !s.hasAll(text[start..end])) break;
            s.glyphs = .empty;
            try s.readText(text[start..end]);
            if (!s.isOld()) try s.orderSyllable();
            for (s.glyphs.items) |*g| g.cluster = @intCast(start);
            try all.appendSlice(s.arena, s.glyphs.items);
            start = end;
        }
        s.glyphs = all;
        if (s.isOld()) try s.exchangeAll() else try s.finishSyllables();
        try s.placeAll();
        const placed = try s.finish();
        var out: std.ArrayList([]Placed) = .empty;
        for (pieces) |p| {
            if (start < p.end) break;
            var before: f32 = 0;
            var own: std.ArrayList(Placed) = .empty;
            for (placed) |g| {
                if (g.cluster < p.start) before += g.advance;
                if (g.cluster == p.start) try own.append(s.arena, g);
            }
            for (own.items) |*g| {
                g.x -= before;
                g.cluster = 0;
            }
            try out.append(s.arena, own.items);
        }
        return out.items;
    }

    fn hasAll(s: *Shaper, text: []const u8) bool {
        var it: Codepoints = .{ .bytes = text };
        while (it.next()) |c| if (c != zwj and c != zwnj and !s.has(c)) return false;
        return true;
    }

    fn orderSyllable(s: *Shaper) OpenType.Error!void {
        syllables.setRoles(s.glyphs.items);
        const first = [_]Asked{ .{ .tag = "locl", .skips = true }, .{ .tag = "ccmp", .skips = true } };
        switch (s.script) {
            .khmer => {
                syllables.orderKhmer(s.glyphs.items, .{ .before = Bit.pref, .after = Bit.cfar, .below = Bit.blwf | Bit.abvf | Bit.pstf });
                try s.stage(s.gsub, &(first ++ [_]Asked{
                    .{ .tag = "pref", .mask = Bit.pref },
                    .{ .tag = "blwf", .mask = Bit.blwf },
                    .{ .tag = "abvf", .mask = Bit.abvf },
                    .{ .tag = "pstf", .mask = Bit.pstf },
                    .{ .tag = "cfar", .mask = Bit.cfar },
                }), true);
            },
            .burmese => {
                try s.stage(s.gsub, &first, true);
                syllables.orderBurmese(s.glyphs.items);
                for ([_]Asked{ .{ .tag = "rphf" }, .{ .tag = "pref" }, .{ .tag = "blwf" }, .{ .tag = "pstf" } }) |t| try s.stage(s.gsub, &.{t}, true);
            },
            else => {
                try s.stage(s.gsub, &(first ++ [_]Asked{ .{ .tag = "nukt", .skips = true }, .{ .tag = "akhn" } }), true);
                for (s.glyphs.items, 0..) |*g, i| {
                    g.is_substituted = false;
                    if (i < 3) g.mask |= Bit.rphf;
                }
                try s.stage(s.gsub, &.{.{ .tag = "rphf", .mask = Bit.rphf }}, true);
                for (s.glyphs.items) |*g| if (g.is_substituted) {
                    g.category = @backingInt(syllables.Role.Repha);
                    break;
                };
                try s.stage(s.gsub, &.{
                    .{ .tag = "rkrf" }, .{ .tag = "abvf" }, .{ .tag = "blwf" }, .{ .tag = "half" },
                    .{ .tag = "pstf" }, .{ .tag = "vatu" }, .{ .tag = "cjct" },
                }, true);
                syllables.orderUniversal(s.glyphs.items);
            },
        }
    }

    fn finishSyllables(s: *Shaper) OpenType.Error!void {
        const last = [_]Asked{
            .{ .tag = "pres" },
            .{ .tag = "abvs" },
            .{ .tag = "blws" },
            .{ .tag = "psts" },
            .{ .tag = "rlig", .skips = true },
            .{ .tag = "calt", .skips = true },
            .{ .tag = "clig", .skips = true },
            .{ .tag = "rclt", .skips = true },
        };
        const liga: Asked = .{ .tag = "liga", .skips = true };
        switch (s.script) {
            // Fonts have ligatures there that are not for this.
            .khmer => try s.stage(s.gsub, &last, true),
            .burmese => try s.stage(s.gsub, &(last ++ [_]Asked{liga}), true),
            else => try s.stage(s.gsub, &(last ++ [_]Asked{ liga, .{ .tag = "haln" } }), true),
        }
    }

    // Places

    fn placeAll(s: *Shaper) OpenType.Error!void {
        const marks_first = s.script.isSyllabic() and s.script != .khmer and !s.isOld();
        for (s.glyphs.items) |*g| g.advance = if (marks_first and g.kind == .mark) 0 else @intFromFloat(s.font.advance(g.id));
        s.machine.table = s.font.layout.gpos;
        s.machine.places = true;
        try s.stage(s.gpos, &.{
            .{ .tag = "abvm" }, .{ .tag = "blwm" }, .{ .tag = "curs" }, .{ .tag = "dist" },
            .{ .tag = "kern" }, .{ .tag = "mark" }, .{ .tag = "mkmk" },
        }, false);
        if (s.script.isPlain() and !try s.isSpacedByGpos()) for (s.glyphs.items, 1..) |*g, i| {
            if (i < s.glyphs.items.len) g.advance += s.font.oldKerning(g.id, s.glyphs.items[i].id);
        };
        const has_marks = if (s.gpos) |g| try s.hasFeature(g, "mark") else false;
        if (!s.script.isIndic() and s.script != .khmer and !marks_first) for (s.glyphs.items, 0..) |*g, i| if (g.kind == .mark) {
            // Without a place from the font it goes to the middle of the letter.
            if (g.on == null and !has_marks and s.script.isRtl()) s.center(i);
            g.advance = 0;
        };
        for (s.glyphs.items) |*g| if ((g.is_joiner or g.is_non_joiner) and !g.is_substituted) {
            g.advance = 0;
        };
    }

    fn center(s: *Shaper, i: usize) void {
        const list = s.glyphs.items;
        var k = i;
        while (0 < k) {
            k -= 1;
            if (list[k].kind == .mark) continue;
            const box = (s.font.bounds(list[i].id) catch null) orelse return;
            list[i].on = @intCast(k);
            list[i].dx = @divTrunc(list[k].advance, 2) - @as(i32, @intFromFloat((box.x0 + box.x1) / 2));
            return;
        }
    }

    fn finish(s: *Shaper) OpenType.Error![]Placed {
        const list = s.glyphs.items;
        var out: std.ArrayList(Placed) = .empty;
        const origins = try s.arena.alloc(i64, list.len);
        var total: i64 = 0;
        for (list) |g| total += g.advance;
        var pen: i64 = if (s.script.isRtl()) total else 0;
        for (list, origins) |g, *x| {
            if (s.script.isRtl()) pen -= g.advance;
            x.* = pen;
            if (!s.script.isRtl()) pen += g.advance;
        }
        for (list, 0..) |g, i| {
            const hidden = (g.is_joiner or g.is_non_joiner) and !g.is_substituted;
            var x: i64 = g.dx;
            var y: i64 = 0;
            // Marks on marks, on a letter that is beside another.
            var at = i;
            for (0..list.len) |_| {
                const now = list[at];
                y += now.dy;
                if (now.on) |on| {
                    at = on;
                    x += list[at].dx;
                } else if (now.beside) |next| at = next else break;
            }
            var root = i;
            for (0..list.len) |_| root = list[root].on orelse break;
            try out.append(s.arena, .{
                .glyph = if (hidden) 0xffff else g.id,
                .cluster = g.cluster,
                .advance = @floatFromInt(g.advance),
                .x = @floatFromInt(origins[root] + x),
                .y = @floatFromInt(y),
            });
        }
        // No character may have a negative width.
        if (s.script.joins()) {
            var i: usize = 0;
            while (i < out.items.len) {
                const start = i;
                var sum: f32 = 0;
                while (i < out.items.len and out.items[i].cluster == out.items[start].cluster) : (i += 1) sum += out.items[i].advance;
                if (sum < 0 and 0 < start) {
                    const last = out.items[start - 1].cluster;
                    for (out.items[start..i]) |*g| g.cluster = last;
                }
            }
        }
        return out.items;
    }
};

/// The order of marks, where it differs from Unicode's as in other programs.
pub fn combiningOf(c: u21, script: Script) u8 {
    const entry = bidi.entryOf(tables.Combining, &tables.combining, c) orelse return 0;
    return switch (entry[1]) {
        10 => 22,
        11 => 15,
        12 => 16,
        13 => 17,
        14 => 23,
        15 => 18,
        16 => 19,
        17 => 20,
        18 => 21,
        19 => 14,
        20 => 24,
        21 => 12,
        22 => 25,
        23 => 13,
        24 => 10,
        25 => 11,
        27 => 28,
        28 => 29,
        29 => 30,
        30 => 31,
        31 => 32,
        32 => 33,
        33 => 27,
        84, 91 => 0,
        103 => if (script == .thai) 3 else 103,
        // Tibetan: the u is closer than the i, and the sign on a tsa closer than all.
        130 => 132,
        132 => 131,
        216 => if (c == 0xf39) 127 else 216,
        220 => if (c == 0xfc6) 254 else 220,
        else => |v| v,
    };
}

test "pieces of text" {
    const Case = struct { Script, []const u8 };
    for ([_]Case{
        // Arabic letters that join, with marks.
        .{ .arabic, "\u{628}\u{64e}\u{627}|\u{628}\u{62a}" },
        .{ .arabic, "\u{62f}|\u{628}\u{640}\u{200d}" },
        .{ .hebrew, "\u{5e9}\u{5c1}\u{5b8}|\u{5dc}" },
        .{ .thai, "\u{e01}\u{e49}\u{e33}|\u{e40}|\u{e01}\u{e34}" },
        // Syllables: kshi, rka; a virama that is shown; two vowels.
        .{ .devanagari, "\u{915}\u{94d}\u{937}\u{93f}|\u{930}\u{94d}\u{915}" },
        .{ .devanagari, "\u{915}\u{94d}\u{200c}|\u{937}\u{902}|\u{905}|\u{906}" },
        .{ .devanagari, "\u{915}\u{94d}\u{200d}\u{937}|\u{915}\u{93e}\u{94d}|\u{915}" },
        // Consonants that a joiner writes together, and those that are only silent.
        .{ .sinhala, "\u{d9a}\u{dca}\u{200d}\u{dba}\u{dd9}|\u{d9a}\u{dca}|\u{d9a}\u{200d}\u{dca}\u{d9a}|\u{dbb}\u{dda}\u{d82}" },
        .{ .sinhala, "\u{d9a}\u{dca}\u{200c}|\u{d9a}\u{200c}\u{dd2}|\u{d9a}" },
        // The dot between syllables is alone.
        .{ .tibetan, "\u{f56}\u{f7c}|\u{f51}|\u{f0b}|\u{f66}|\u{f0d}|\u{f0d}" },
        .{ .tibetan, "\u{f56}|\u{f66}\u{f92}\u{fb2}\u{f74}|\u{f56}|\u{f40}\u{f72}\u{f71}\u{f7e}|\u{f69}\u{f77}" },
        // Marks that change places, with a joiner after them.
        .{ .tibetan, "\u{f5c}\u{f81}\u{f84}\u{200c}|\u{f46}\u{f74}" },
        // Nga above the next letter, a silent consonant, marks in any order.
        .{ .burmese, "\u{1021}|\u{1004}\u{103a}\u{1039}\u{1000}\u{102c}|\u{1014}\u{103a}|\u{1000}\u{103a}\u{1037}|\u{1000}\u{1037}\u{103a}\u{1038}" },
        .{ .burmese, "\u{1019}\u{103b}\u{103c}\u{103d}\u{103e}\u{1031}\u{102c}\u{1038}|\u{1040}|\u{1010}\u{1039}\u{1010}\u{102d}\u{102f}|\u{aa60}" },
        .{ .khmer, "\u{1781}\u{17d2}\u{1798}\u{17c2}|\u{179a}|\u{179f}\u{17d2}\u{178f}\u{17d2}\u{179a}\u{17b8}|\u{1780}\u{17ca}\u{200d}\u{17b7}\u{17c6}\u{17c7}|\u{17e0}" },
        // Signs without a letter, and one that joins nothing.
        .{ .khmer, "\u{17b6}|\u{17b6}|\u{1780}\u{17d2}|\u{17b6}" },
        .{ .burmese, "\u{103a}\u{1031}|\u{1050}\u{1039}|\u{1031}" },
        .{ .bengali, "\u{995}\u{9cb}|\u{9b0}\u{9cd}\u{9af}" },
    }) |case| {
        var text: [100]u8 = undefined;
        var starts: [20]usize = undefined;
        var n: usize = 0;
        var len: usize = 0;
        var it = std.mem.splitScalar(u8, case[1], '|');
        while (it.next()) |part| {
            starts[n] = len;
            n += 1;
            @memcpy(text[len..][0..part.len], part);
            len += part.len;
        }
        starts[n] = len;
        for (starts[0..n], starts[1 .. n + 1]) |start, end| {
            var at = start;
            while (at < end) {
                const p = pieceAt(text[0..len], at).?;
                try std.testing.expectEqual(Piece{ .start = start, .end = end, .script = case[0] }, p);
                var chars: Codepoints = .{ .bytes = text[0..len], .pos = at };
                _ = chars.next();
                at = chars.pos;
            }
        }
    }
    for ([_][]const u8{ "a", "\u{660}", "\u{60c}", "\u{966}", "\u{964}", "\u{e50}", "\u{6f22}", "\u{200d}" }) |text| try std.testing.expectEqual(null, pieceAt(text, 0));
    // Without an end.
    const long: [200]u8 = @bitCast(@as([100][2]u8, @splat("\u{628}".*)));
    try std.testing.expectEqual(null, pieceAt(&long, 100));
    const signs: [300]u8 = @bitCast(@as([100][3]u8, @splat("\u{17b6}".*)));
    try std.testing.expectEqual(null, pieceAt(&signs, 270));
}

test "every character of a syllable knows the same syllable" {
    var prng: std.Random.DefaultPrng = .init(3);
    const random = prng.random();
    const blocks = [_][2]u21{ .{ 0xd81, 0xddf }, .{ 0xf35, 0xfbc }, .{ 0x1000, 0x109d }, .{ 0x1780, 0x17dd } };
    for (0..20000) |n| {
        const block = blocks[n % blocks.len];
        var text: [40 * 3]u8 = undefined;
        var len: usize = 0;
        while (len < 60) {
            const c: u21 = switch (random.uintLessThan(u8, 12)) {
                0 => 0x200c,
                1 => 0x200d,
                2, 3 => ([_]u21{ 0xdca, 0xfb2, 0x1039, 0x17d2 })[n % blocks.len],
                else => random.intRangeAtMost(u21, block[0], block[1]),
            };
            len += try std.unicode.utf8Encode(c, text[len..]);
        }
        var at: usize = 0;
        while (at < len) {
            const p = pieceAt(text[0..len], at) orelse {
                // Joiners and signs that are no part of any, or more signs than any has.
                at += 3;
                continue;
            };
            try std.testing.expectEqual(at, p.start);
            while (at < p.end) : (at += 3) try std.testing.expectEqual(p, pieceAt(text[0..len], at).?);
        }
    }
}

test "the same glyphs and places as HarfBuzz" {
    const gpa = std.testing.allocator;
    const font: TrueType = try .init(@embedFile("testdata/shaping.ttf"), 0);
    var memory: OpenType.Memory = .{ .gpa = gpa };
    defer memory.deinit();
    var lines = std.mem.tokenizeScalar(u8, @embedFile("testdata/shaping.txt"), '\n');
    while (lines.next()) |line| {
        // With several syllables.
        const is_run = line[0] == '+';
        var fields = std.mem.splitScalar(u8, if (is_run) line[2..] else line, '\t');
        var text: [64]u8 = undefined;
        var len: usize = 0;
        var codes = std.mem.tokenizeScalar(u8, fields.next().?, ' ');
        while (codes.next()) |code| len += try std.unicode.utf8Encode(try std.fmt.parseInt(u21, code, 16), text[len..]);
        var all: std.ArrayList(Placed) = .empty;
        defer all.deinit(gpa);
        var x: f32 = 0;
        var at: usize = 0;
        while (at < len) {
            const p = pieceAt(text[0..len], at).?;
            try std.testing.expectEqual(at, p.start);
            if (!is_run) try std.testing.expectEqual(len, p.end);
            const start, const end = surroundings(text[0..len], p);
            const placed = (try shapePiece(gpa, &font, text[start..end], .{ .start = p.start - start, .end = p.end - start, .script = p.script }, true, &memory)).?;
            defer gpa.free(placed);
            if (p.script.isSyllabic()) {
                // The same if it is shaped with those after it, however many.
                var ahead: [3]Shaped = undefined;
                const count = try shapeFrom(gpa, &font, text[0..len], p, null, &ahead);
                defer for (ahead[0..count]) |s| gpa.free(s.glyphs);
                try std.testing.expect(0 < count);
                try std.testing.expectEqual(p, ahead[0].piece);
                try std.testing.expectEqualDeep(placed, ahead[0].glyphs);
            }
            const from = x;
            for (placed) |g| {
                try all.append(gpa, g);
                all.items[all.items.len - 1].x += from;
                x += g.advance;
            }
            at = p.end;
        }
        const placed = all.items;
        std.mem.sort(Placed, placed, {}, struct {
            fn less(_: void, a: Placed, b: Placed) bool {
                if (a.glyph != b.glyph) return a.glyph < b.glyph;
                return if (a.x != b.x) a.x < b.x else a.y < b.y;
            }
        }.less);
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(gpa);
        var total: f32 = 0;
        for (placed) |g| {
            if (g.glyph != 0xffff) try out.print(gpa, "{s}{d},{d},{d}", .{ if (out.items.len == 0) "" else " ", g.glyph, g.x, g.y });
            total += g.advance;
        }
        try out.print(gpa, "\t{d}", .{total});
        std.testing.expectEqualStrings(fields.rest(), out.items) catch |err| {
            std.debug.print("in: {s}\n", .{line});
            return err;
        };
    }
}

test "shaping with a broken font" {
    const gpa = std.testing.allocator;
    const good = @embedFile("testdata/shaping.ttf");
    var prng: std.Random.DefaultPrng = .init(7);
    const random = prng.random();
    const bytes = try gpa.dupe(u8, good);
    defer gpa.free(bytes);
    const texts = [_][]const u8{ "\u{633}\u{64e}\u{628}\u{651}\u{64e}\u{644}\u{627}", "\u{5e9}\u{5c1}\u{5b8}", "\u{e01}\u{e34}\u{e49}\u{e33}", "\u{930}\u{94d}\u{915}\u{94d}\u{937}\u{94d}\u{930}\u{93f}\u{902}", "AVffi", "\u{dbb}\u{dca}\u{200d}\u{d9a}\u{dca}\u{200d}\u{dba}\u{ddd}", "\u{f40}\u{fb1}\u{f74}\u{f72}\u{f7e}", "\u{1004}\u{103a}\u{1039}\u{101b}\u{1039}\u{1000}\u{103c}\u{103e}\u{1031}\u{102f}\u{1036}", "\u{1780}\u{17d2}\u{1780}\u{17d2}\u{179a}\u{17c4}\u{17bb}\u{17c6}", "\u{f40}\u{f72}\u{f0b}\u{f51}\u{f0b}\u{f51}\u{f0b}" };
    for (0..4000) |_| {
        @memcpy(bytes, good);
        for ([_][]const u8{ "GSUB", "GPOS", "GDEF" }) |tag| {
            // The directory has the place and the size.
            const entry = std.mem.indexOf(u8, bytes[0..400], tag).?;
            const at = std.mem.readInt(u32, bytes[entry + 8 ..][0..4], .big);
            const len = std.mem.readInt(u32, bytes[entry + 12 ..][0..4], .big);
            for (0..random.uintLessThan(usize, 6)) |_| bytes[at + random.uintLessThan(usize, len)] = if (random.boolean()) random.int(u8) else random.uintLessThan(u8, 4);
        }
        const font = TrueType.init(bytes, 0) catch continue;
        for (texts) |text| {
            const p = pieceAt(text, 0) orelse Piece{ .start = 0, .end = text.len, .script = .latin };
            if (p.script == .latin) for (text[0 .. text.len - 1], text[1..]) |a, b| {
                _ = try isExchanged(gpa, &font, a, b, .latin);
                _ = try kerning(gpa, &font, font.glyphIndex(a), font.glyphIndex(b), .latin);
            };
            if (p.script.isSyllabic()) {
                var memory: OpenType.Memory = .{ .gpa = gpa };
                defer memory.deinit();
                var ahead: [8]Shaped = undefined;
                const count = try shapeFrom(gpa, &font, text, p, &memory, &ahead);
                for (ahead[0..count]) |s| {
                    defer gpa.free(s.glyphs);
                    for (s.glyphs) |g| try std.testing.expect(std.math.isFinite(g.x + g.y + g.advance));
                }
            }
            const placed = try shape(gpa, &font, text[p.start..p.end], p.script, true) orelse continue;
            defer gpa.free(placed);
            for (placed) |g| {
                try std.testing.expect(g.cluster < p.end);
                try std.testing.expect(std.math.isFinite(g.x + g.y + g.advance));
            }
        }
    }
}

test "several characters that are one picture" {
    const gpa = std.testing.allocator;
    const font: TrueType = try .init(@embedFile("testdata/emoji_colr.ttf"), 0);
    const Case = struct { []const u8, u8 };
    for ([_]Case{
        .{ "\u{1f468}\u{200d}\u{1f469}", 1 },
        .{ "\u{1f468}\u{fe0f}\u{200d}\u{1f469}", 1 },
        .{ "\u{1f1e9}\u{1f1ea}", 1 },
        .{ "1\u{fe0f}\u{20e3}", 1 },
        .{ "\u{1f468}\u{1f3fd}", 1 },
        // Letters of a flag that the font does not have are not seen.
        .{ "\u{1f468}\u{e0067}\u{e007f}", 1 },
        // The font does not have these.
        .{ "\u{1f469}\u{200d}\u{1f468}", 2 },
        .{ "\u{1f469}\u{1f3fd}", 2 },
    }) |case| {
        const placed = (try shape(gpa, &font, case[0], .emoji, false)).?;
        defer gpa.free(placed);
        try std.testing.expectEqual(case[1], countShown(placed));
        var total: f32 = 0;
        for (placed) |g| total += g.advance;
        try std.testing.expectEqual(1000 * @as(f32, @floatFromInt(case[1])), total);
    }
}
