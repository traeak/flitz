// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Where the syllables of Sinhala, Tibetan, Burmese and Khmer begin and end, and the order in which
//! fonts expect their characters. These are written without spaces between words, and a syllable has a
//! consonant with others below it, vowels on all sides, and signs, in an order that each script has rules for.

const std = @import("std");
const bidi = @import("bidi.zig");
const complex = @import("complex.zig");
const tables = @import("unicode_tables.zig");
const Codepoints = @import("fonts.zig").Codepoints;
const Glyph = @import("OpenType.zig").Glyph;
const Script = complex.Script;
const Position = tables.Position;
pub const Role = tables.Role;

pub fn roleOf(c: u21) Role {
    if (c == 0x200c) return .NonJoiner;
    if (c == 0x200d) return .Joiner;
    return bidi.rangeOf(tables.RoleRange, &tables.roles, c)[1];
}

fn isJoiner(c: u21) bool {
    return c == 0x200c or c == 0x200d;
}

fn isJoining(r: Role) bool {
    return r == .Joiner or r == .NonJoiner;
}

fn isBase(r: Role) bool {
    return switch (r) {
        .C, .Ra, .V, .GB => true,
        else => false,
    };
}

/// The two or three that a vowel on several sides consists of. 0 if there are less.
pub fn partsOf(c: u21) ?[3]u21 {
    return switch (c) {
        // The left part of these is a character, and the font has the rest where the whole is.
        0x17be, 0x17bf, 0x17c0, 0x17c4, 0x17c5 => .{ 0x17c1, c, 0 },
        // A letter that marks can be on.
        0x1026 => null,
        else => if (bidi.entryOf(tables.Parts, &tables.indic_parts, c)) |p| p[1] else null,
    };
}

/// Where the syllable begins and ends that the character at this byte belongs to. Null if it is too long.
/// Characters that are not part of any, such as the dots between them, are alone.
pub fn around(text: []const u8, at: usize, script: Script) ?[2]usize {
    // Most often in Tibetan.
    if (roleOf(complex.codeAt(text, at)) == .X) {
        var it: Codepoints = .{ .bytes = text, .pos = at };
        _ = it.next();
        if (it.pos == text.len or !isJoiner(complex.codeAt(text, it.pos))) return .{ at, it.pos };
    }
    var start = at;
    for (0..complex.longest + 1) |_| {
        if (start == 0 or isStart(text, start)) break;
        const p = complex.previous(text, start);
        const c = complex.codeAt(text, p);
        if (!isJoiner(c) and complex.scriptOf(c) != script) break;
        start = p;
    } else return null;
    // A joiner belongs to what is before it.
    while (start < at and isJoiner(complex.codeAt(text, start))) start += 3;
    const first = start;
    while (true) {
        const end = endOf(text, start, script) orelse return null;
        if (at < end) {
            var it: Codepoints = .{ .bytes = text[0..end], .pos = first };
            // The same for all characters of it.
            for (0..complex.longest) |_| _ = it.next() orelse break;
            return if (it.pos < end) null else .{ start, end };
        }
        start = end;
    }
}

/// If a syllable begins here for sure: with a consonant that nothing before it joins, or with what is no part of any.
fn isStart(text: []const u8, at: usize) bool {
    const role = roleOf(complex.codeAt(text, at));
    if (role == .X) return true;
    if (!isBase(role)) return false;
    var i = at;
    while (0 < i) {
        i = complex.previous(text, i);
        const c = complex.codeAt(text, i);
        switch (roleOf(c)) {
            .H, .Killer, .CS => return false,
            .Joiner, .NonJoiner => {},
            // Those that are sorted may have one of them before them.
            else => if (complex.combiningOf(c, .khmer) == 0) return true,
        }
    }
    return true;
}

const Unit = struct { at: usize, role: Role, class: u8 };

/// The end of the syllable that begins here.
fn endOf(text: []const u8, start: usize, script: Script) ?usize {
    var units: [3 * complex.longest]Unit = undefined;
    var count: usize = 0;
    var it: Codepoints = .{ .bytes = text, .pos = start };
    var stop = text.len;
    var is_whole = true;
    while (true) {
        const at = it.pos;
        const c = it.next() orelse break;
        if ((!isJoiner(c) and complex.scriptOf(c) != script) or (start < at and isStart(text, at))) {
            stop = at;
            break;
        }
        if (units.len < count + 3) {
            is_whole = false;
            break;
        }
        const parts = partsOf(c) orelse [3]u21{ c, 0, 0 };
        for (parts) |part| if (part != 0) {
            units[count] = .{ .at = at, .role = roleOf(part), .class = complex.combiningOf(part, script) };
            count += 1;
        };
    }
    const all = units[0..count];
    // Marks may be typed in any order.
    var i: usize = 0;
    while (i < count) : (i += 1) {
        const from = i;
        while (i < count and all[i].class != 0) i += 1;
        std.mem.sort(Unit, all[from..i], {}, struct {
            fn less(_: void, a: Unit, b: Unit) bool {
                return a.class < b.class;
            }
        }.less);
    }
    var n = @max(1, switch (script) {
        .khmer => khmer(all),
        .burmese => burmese(all),
        else => universal(all),
    });
    // Not between marks that changed places, or parts of a character, and not before a joiner.
    while (n < count) : (n += 1) {
        if (isJoining(all[n].role)) continue;
        var last: usize = 0;
        for (all[0..n]) |u| last = @max(last, u.at);
        var next = stop;
        for (all[n..]) |u| next = @min(next, u.at);
        if (last < next) return next;
    }
    return if (is_whole) stop else null;
}

/// Reads as far as the rules of a script go. All of them take as much as they can.
const Reader = struct {
    units: []const Unit,
    at: usize = 0,

    fn role(r: Reader, ahead: usize) Role {
        return if (r.at + ahead < r.units.len) r.units[r.at + ahead].role else .X;
    }
    fn one(r: *Reader, wanted: Role) bool {
        if (r.role(0) != wanted) return false;
        r.at += 1;
        return true;
    }
    fn maybe(r: *Reader, wanted: Role) void {
        _ = r.one(wanted);
    }
    fn many(r: *Reader, wanted: Role) void {
        while (r.one(wanted)) {}
    }
    fn isLetter(r: Reader, ahead: usize) bool {
        return switch (r.role(ahead)) {
            .C, .Ra, .V => true,
            else => false,
        };
    }
    fn afterJoiner(r: *Reader, wanted: Role) void {
        if (isJoining(r.role(0)) and r.role(1) == wanted) r.at += 1;
        r.maybe(wanted);
    }
};

fn khmer(units: []const Unit) usize {
    var r: Reader = .{ .units = units };
    const signs = struct {
        fn read(x: *Reader) void {
            while (true) {
                var ahead: usize = 0;
                while (isJoining(x.role(ahead))) ahead += 1;
                if (x.role(ahead) != .Xgroup) return;
                x.at += ahead + 1;
            }
        }
    }.read;
    if (r.isLetter(0)) {
        r.at += 1;
        r.afterJoiner(.Robatic);
    } else r.maybe(.GB);
    r.maybe(.Robatic);
    while (r.role(0) == .H and r.isLetter(1)) {
        r.at += 2;
        r.afterJoiner(.Robatic);
    }
    if (r.one(.H)) return r.at;
    signs(&r);
    r.maybe(.VPre);
    signs(&r);
    r.maybe(.VBlw);
    signs(&r);
    r.afterJoiner(.VAbv);
    signs(&r);
    r.maybe(.VPst);
    signs(&r);
    if (r.role(0) == .H and r.isLetter(1)) r.at += 2;
    r.many(.Ygroup);
    return r.at;
}

fn burmese(units: []const Unit) usize {
    var r: Reader = .{ .units = units };
    // A nga that is written above the next letter.
    if (r.role(0) == .Ra and r.role(1) == .As and r.role(2) == .H) {
        r.at = 3;
    } else if (r.role(0) == .CS) {
        r.at = 1;
        if (!isBase(r.role(0))) return r.at;
    }
    if (isBase(r.role(0))) r.at += 1;
    while (r.role(0) == .H and r.isLetter(1)) r.at += 2;
    if (r.one(.H)) return r.at;
    r.many(.As);
    r.maybe(.MY);
    r.maybe(.As);
    r.maybe(.MR);
    const has_w = r.one(.MW);
    const has_h = r.one(.MH);
    const has_l = r.one(.ML);
    if (has_w or has_h or has_l) r.maybe(.As);
    r.many(.VPre);
    vowels(&r);
    while (r.one(.VPst)) {
        r.maybe(.MH);
        r.maybe(.ML);
        r.many(.As);
        r.many(.VAbv);
        nasals(&r);
    }
    while (true) {
        if (r.one(.SM)) continue;
        if (!r.one(.PT)) break;
        nasals(&r);
    }
    return r.at;
}

fn vowels(r: *Reader) void {
    r.many(.VAbv);
    r.many(.VBlw);
    nasals(r);
}

fn nasals(r: *Reader) void {
    r.many(.A);
    if (r.one(.DB)) r.maybe(.As);
}

/// Sinhala and Tibetan, by the rules for all scripts that have none of their own.
fn universal(units: []const Unit) usize {
    // Joiners do not count, but one that is not to join ends the syllable, except before a mark.
    var at: usize = 0;
    const next = struct {
        fn role(list: []const Unit, from: usize) Role {
            for (list[from..]) |u| if (!isJoining(u.role)) return u.role;
            return .X;
        }
        fn take(list: []const Unit, from: *usize, wanted: []const Role) void {
            while (std.mem.indexOfScalar(Role, wanted, role(list, from.*)) != null) skip(list, from);
        }
        fn skip(list: []const Unit, from: *usize) void {
            while (isJoining(list[from.*].role)) from.* += 1;
            from.* += 1;
        }
    };
    if (isBase(next.role(units, 0))) next.skip(units, &at);
    while (true) {
        next.take(units, &at, &.{.CMAbv});
        next.take(units, &at, &.{.CMBlw});
        if (next.role(units, at) == .SUB) {
            next.skip(units, &at);
            continue;
        }
        if (next.role(units, at) != .Killer) break;
        // Two consonants are only written together if there is a joiner beside the sign.
        var after = at;
        next.skip(units, &after);
        const joins = units[at].role == .Joiner or (after < units.len and units[after].role == .Joiner);
        if (!joins or !isBase(next.role(units, after))) break;
        at = after;
        next.skip(units, &at);
    }
    for ([_]Role{ .VPre, .VAbv, .VBlw, .VPst }) |r| next.take(units, &at, &.{r});
    if (next.role(units, at) == .Killer) next.skip(units, &at);
    for ([_]Role{ .VMAbv, .VMBlw, .VMPst, .FMBlw }) |r| next.take(units, &at, &.{r});
    return at;
}

// The order for fonts

pub fn roleIn(g: Glyph) Role {
    return @fromBackingInt(@intCast(g.category));
}

pub fn setRoles(list: []Glyph) void {
    for (list) |*g| g.category = @backingInt(roleOf(g.code));
}

pub const KhmerMasks = struct { before: u32, after: u32, below: u32 };

/// Marks what is after the main letter, what is before it, and what comes after a ro that went there.
pub fn orderKhmer(list: []Glyph, masks: KhmerMasks) void {
    for (list, 0..) |*g, i| if (0 < i) {
        g.mask |= masks.below;
    };
    var joined: usize = 0;
    for (1..@max(1, list.len)) |i| switch (roleIn(list[i])) {
        .H => {
            if (joined == 2 or i + 1 == list.len) continue;
            joined += 1;
            if (roleIn(list[i + 1]) != .Ra) continue;
            for (list[i..][0..2]) |*g| g.mask |= masks.before;
            for (list[i + 2 ..]) |*g| g.mask |= masks.after;
            std.mem.rotate(Glyph, list[0 .. i + 2], i);
            joined = 2;
        },
        .VPre => std.mem.rotate(Glyph, list[0 .. i + 1], i),
        else => {},
    };
}

pub fn orderBurmese(list: []Glyph) void {
    const has_kinzi = 3 <= list.len and roleIn(list[0]) == .Ra and roleIn(list[1]) == .As and roleIn(list[2]) == .H;
    const from: usize = if (has_kinzi) 3 else 0;
    const base = for (list[from..], from..) |g, i| {
        if (isBase(roleIn(g)) or roleIn(g) == .CS) break i;
    } else from;
    var now: Position = .AFTER_MAIN;
    for (list, 0..) |*g, i| {
        const place: Position = if (i < from) .AFTER_MAIN else if (i < base) .PRE_C else if (i == base) .BASE_C else switch (roleIn(g.*)) {
            .MR => .PRE_C,
            .VPre => .PRE_M,
            .VBlw => blk: {
                if (now == .AFTER_MAIN) now = .BELOW_C;
                break :blk now;
            },
            .A => if (now == .BELOW_C) .BEFORE_SUB else now,
            else => blk: {
                if (now == .BELOW_C) now = .AFTER_SUB;
                break :blk now;
            },
        };
        g.position = @backingInt(place);
    }
    std.mem.sort(Glyph, list, {}, struct {
        fn less(_: void, a: Glyph, b: Glyph) bool {
            return a.position < b.position;
        }
    }.less);
    // Several vowels at the left are written from the inside out.
    var left: usize = 0;
    while (left < list.len and list[left].position == @backingInt(Position.PRE_M)) left += 1;
    std.mem.reverse(Glyph, list[0..left]);
}

pub fn orderUniversal(list: []Glyph) void {
    const isKiller = struct {
        fn is(g: Glyph) bool {
            return roleIn(g) == .Killer and !g.is_ligated;
        }
    }.is;
    // The sign for an r at the start goes after the consonants.
    if (1 < list.len and roleIn(list[0]) == .Repha) {
        const end = for (list[1..], 1..) |g, i| {
            switch (roleIn(g)) {
                .VPre, .VAbv, .VBlw, .VPst, .VMAbv, .VMBlw, .VMPst, .FMBlw => break i,
                else => if (isKiller(g)) break i,
            }
        } else list.len;
        std.mem.rotate(Glyph, list[0..end], 1);
    }
    // Vowels at the left go to the start, but not before a consonant that is silent.
    var to: usize = 0;
    for (list, 0..) |g, i| {
        if (isKiller(g)) {
            to = i + 1;
        } else if (roleIn(g) == .VPre and (!g.is_multiplied or g.part == 0) and to < i) std.mem.rotate(Glyph, list[to .. i + 1], i - to);
    }
}
