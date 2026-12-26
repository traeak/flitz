// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Finds font files, and turns text into cached glyph bitmaps.

const std = @import("std");
const builtin = @import("builtin");
const OpenType = @import("OpenType.zig");
const complex = @import("complex.zig");
const Fallback = @import("Fallback.zig");
const files = @import("files.zig");
const FontList = @import("FontList.zig");
const shape = @import("shape.zig");
const TrueType = @import("TrueType.zig");
const Raster = @import("Raster.zig");

/// One of these, or any that is installed, see Fonts.get().
pub const Font = enum(u12) {
    helvetica,
    helvetica_bold,
    helvetica_italic,
    helvetica_bold_italic,
    courier,
    courier_bold,
    courier_italic,
    courier_bold_italic,
    times,
    times_bold,
    times_italic,
    times_bold_italic,
    /// Four in a row for each family, so that the functions below work for them, too.
    _,

    /// If the family has none, the regular one is drawn.
    pub fn bold(f: Font) Font {
        return @fromBackingInt(@intCast(@backingInt(f) | 1));
    }
    pub fn italic(f: Font) Font {
        return @fromBackingInt(@intCast(@backingInt(f) | 2));
    }
};

const font_count = @typeInfo(Font).@"enum".field_names.len;
/// Fonts that are not in the enum begin here.
const first_other = 16;
const most_families = ((1 << 12) - first_other) / 4;
/// In the numbers of faces.
const is_other = 1 << 15;
/// Has many symbols; the first choice for characters that a font lacks.
const fallback_slot = font_count;

/// Best first. Compared without regard to case.
const candidates: [font_count + 1][]const []const u8 = .{
    &.{ "LiberationSans-Regular.ttf", "Arimo-Regular.ttf", "arial.ttf", "DejaVuSans.ttf", "NotoSans-Regular.ttf" },
    &.{ "LiberationSans-Bold.ttf", "Arimo-Bold.ttf", "arialbd.ttf", "Arial Bold.ttf", "DejaVuSans-Bold.ttf", "NotoSans-Bold.ttf" },
    &.{ "LiberationSans-Italic.ttf", "Arimo-Italic.ttf", "ariali.ttf", "Arial Italic.ttf", "DejaVuSans-Oblique.ttf", "NotoSans-Italic.ttf" },
    &.{ "LiberationSans-BoldItalic.ttf", "Arimo-BoldItalic.ttf", "arialbi.ttf", "Arial Bold Italic.ttf", "DejaVuSans-BoldOblique.ttf", "NotoSans-BoldItalic.ttf" },
    &.{ "LiberationMono-Regular.ttf", "Cousine-Regular.ttf", "cour.ttf", "Courier New.ttf", "DejaVuSansMono.ttf" },
    &.{ "LiberationMono-Bold.ttf", "Cousine-Bold.ttf", "courbd.ttf", "Courier New Bold.ttf", "DejaVuSansMono-Bold.ttf" },
    &.{ "LiberationMono-Italic.ttf", "Cousine-Italic.ttf", "couri.ttf", "Courier New Italic.ttf", "DejaVuSansMono-Oblique.ttf" },
    &.{ "LiberationMono-BoldItalic.ttf", "Cousine-BoldItalic.ttf", "courbi.ttf", "Courier New Bold Italic.ttf", "DejaVuSansMono-BoldOblique.ttf" },
    &.{ "LiberationSerif-Regular.ttf", "Tinos-Regular.ttf", "times.ttf", "Times New Roman.ttf", "DejaVuSerif.ttf" },
    &.{ "LiberationSerif-Bold.ttf", "Tinos-Bold.ttf", "timesbd.ttf", "Times New Roman Bold.ttf", "DejaVuSerif-Bold.ttf" },
    &.{ "LiberationSerif-Italic.ttf", "Tinos-Italic.ttf", "timesi.ttf", "Times New Roman Italic.ttf", "DejaVuSerif-Italic.ttf" },
    &.{ "LiberationSerif-BoldItalic.ttf", "Tinos-BoldItalic.ttf", "timesbi.ttf", "Times New Roman Bold Italic.ttf", "DejaVuSerif-BoldItalic.ttf" },
    &.{ "DejaVuSans.ttf", "Arial Unicode.ttf", "segoeui.ttf", "NotoSans-Regular.ttf" },
};

const system_dirs: []const []const u8 = switch (builtin.os.tag) {
    .windows => &.{"C:\\Windows\\Fonts"},
    .macos => &.{ "/System/Library/Fonts", "/Library/Fonts" },
    else => &.{ "/usr/share/fonts", "/usr/local/share/fonts", "/run/current-system/sw/share/X11/fonts" },
};

/// In the home directory.
const user_dirs: []const []const u8 = switch (builtin.os.tag) {
    .windows => &.{"AppData\\Local\\Microsoft\\Windows\\Fonts"},
    .macos => &.{"Library/Fonts"},
    else => &.{ ".local/share/fonts", ".fonts" },
};

pub const Glyph = struct {
    /// From the pen position to the top left of the bitmap.
    left: i32 = 0,
    top: i32 = 0,
    width: u32 = 0,
    height: u32 = 0,
    coverage: []u8 = &.{},
    /// Of a picture, instead of the coverage, see ColorFont.
    pixels: []u32 = &.{},
    /// If the picture has the color of the text in it.
    takes_ink: bool = false,

    fn deinit(g: Glyph, gpa: std.mem.Allocator) void {
        gpa.free(g.coverage);
        gpa.free(g.pixels);
    }
};

pub const Metrics = struct { ascent: f32, descent: f32 };

const Key = packed struct(u128) {
    /// Or the number of a glyph in a face.
    codepoint: u21,
    /// In 1/64 pixel.
    size: u20,
    /// Horizontal position within the pixel, in quarters.
    phase: u2,
    /// The font, or the number of the face if it is a glyph.
    source: u16,
    is_glyph: bool = false,
    /// The color of the text, for glyphs that need it.
    ink: u24 = 0,
    unused: u44 = 0,
};

/// Letters that change with their neighbors, as they are drawn.
const Look = struct {
    face: u16,
    glyphs: []complex.Placed,
};

pub const Piece = struct {
    /// In the text.
    start: usize,
    end: usize,
    is_rtl: bool,
    face: u16,
    units_per_em: f32,
    /// Valid until the next piece is asked for.
    glyphs: []const complex.Placed,
    /// If a part of it is drawn by cutting it off, as with ligatures in Latin text. Of others whole
    /// glyphs belong to a character.
    is_cut: bool = false,

    /// Left and right of the characters between these bytes, from the left end.
    pub fn sides(p: Piece, start: usize, end: usize, size: f32) [2]f32 {
        var before: f32 = 0;
        var inside: f32 = 0;
        var total: f32 = 0;
        for (p.glyphs) |g| {
            total += g.advance;
            const at = p.start + g.cluster;
            if (at < start) before += g.advance else if (at < end) inside += g.advance;
        }
        const left = if (p.is_rtl) total - before - inside else before;
        const scale = size / p.units_per_em;
        return .{ left * scale, (left + inside) * scale };
    }
};

/// How many pieces are remembered.
const most_looks = 1 << 14;
const most_ahead = 1 << 10;
const most_pairs = 1 << 16;

/// Two characters of Latin, Greek or Cyrillic text next to each other.
const Pair = packed struct(u32) {
    /// What goes between them, in units of the font.
    kerning: i16 = 0,
    /// If the font has other glyphs for them, such as a ligature.
    is_exchanged: bool = false,
    is_known: bool = true,
    unused: u14 = 0,
};

const PairKey = packed struct(u64) {
    /// Or the numbers of glyphs.
    left: u21,
    right: u21,
    font: Font,
    is_glyphs: bool = false,
    script: u8 = 0,
    unused: u1 = 0,
};

const SiblingKey = packed struct(u32) { face: u16, style: u2, unused: u14 = 0 };

const first_ascii = '!';
const ascii_count = '~' - '!' + 1;
const AsciiPairs = [ascii_count * ascii_count]Pair;

const Face = struct { bytes: []u8, font: TrueType };

/// A family that the program uses.
const Used = struct {
    family: FontList.Family,
    /// None of its files can be used.
    is_broken: bool = false,
    faces: [4]?Face = @splat(null),
    ascii_pairs: [4]?*AsciiPairs = @splat(null),
};

pub const Fonts = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    paths: [font_count + 1]?[]u8 = @splat(null),
    faces: [font_count + 1]?Face = @splat(null),
    /// The face to use when another one is missing.
    default_slot: usize = 0,
    glyphs: std.AutoHashMapUnmanaged(Key, Glyph) = .empty,
    /// By font and text. Null if no font can do it, and then the characters are drawn one by one.
    looks: std.StringHashMapUnmanaged(?Look) = .empty,
    /// Syllables that were shaped along with others, by the number of the face and the text. Those that are asked for move to `looks`.
    ahead: std.StringHashMapUnmanaged([]complex.Placed) = .empty,
    /// Which rules of the fonts are for which glyphs.
    rules: OpenType.Memory,
    pairs: std.AutoHashMapUnmanaged(PairKey, Pair) = .empty,
    /// The same for the most common characters.
    ascii_pairs: [font_count]?*AsciiPairs = @splat(null),
    raster: Raster = .{},
    /// All other fonts, for what the ones above do not have.
    fallback: Fallback,
    /// The bold and italic ones of those, by the numbers of their faces. Null if there is none.
    siblings: std.AutoHashMapUnmanaged(SiblingKey, ?u16) = .empty,
    /// Null until families() is called.
    list: ?[]FontList.Family = null,
    list_arena: std.heap.ArenaAllocator.State = .{},
    /// Those that get() was called for.
    used: std.ArrayList(*Used) = .empty,

    /// `extra_dirs` are absolute, and searched along with the system's.
    pub fn init(gpa: std.mem.Allocator, io: std.Io, extra_dirs: []const []const u8) error{ OutOfMemory, NoFontFound }!Fonts {
        var f: Fonts = .{ .gpa = gpa, .io = io, .rules = .{ .gpa = gpa }, .fallback = .{ .gpa = gpa, .io = io } };
        errdefer f.deinit();
        var ranks: [font_count + 1]usize = @splat(std.math.maxInt(usize));
        for ([_][]const []const u8{ extra_dirs, system_dirs }) |dirs| {
            for (dirs) |dir| try f.search(dir, &ranks);
        }
        if (files.home()) |home| for (user_dirs) |dir| {
            const path = try std.fs.path.join(gpa, &.{ home, dir });
            defer gpa.free(path);
            try f.search(path, &ranks);
        };
        for (0..f.paths.len) |slot| {
            if (try f.load(slot)) {
                f.default_slot = slot;
                return f;
            }
        }
        return error.NoFontFound;
    }

    pub fn deinit(f: *Fonts) void {
        var it = f.glyphs.valueIterator();
        while (it.next()) |g| g.deinit(f.gpa);
        f.glyphs.deinit(f.gpa);
        f.forgetLooks();
        f.looks.deinit(f.gpa);
        f.forgetAhead();
        f.ahead.deinit(f.gpa);
        f.rules.deinit();
        f.pairs.deinit(f.gpa);
        for (f.ascii_pairs) |table| if (table) |t| f.gpa.destroy(t);
        f.raster.deinit(f.gpa);
        f.fallback.deinit();
        f.siblings.deinit(f.gpa);
        for (f.used.items) |u| {
            for (u.faces) |loaded| if (loaded) |v| f.gpa.free(v.bytes);
            for (u.ascii_pairs) |table| if (table) |t| f.gpa.destroy(t);
            f.gpa.destroy(u);
        }
        f.used.deinit(f.gpa);
        f.list_arena.promote(f.gpa).deinit();
        for (f.paths) |path| if (path) |p| f.gpa.free(p);
        for (f.faces) |loaded| if (loaded) |v| f.gpa.free(v.bytes);
        f.* = undefined;
    }

    // Fonts by name

    pub const Family = FontList.Family;

    /// All that are installed, sorted by name. The first call looks into every font file.
    pub fn families(f: *Fonts) error{OutOfMemory}![]const Family {
        if (f.list) |l| return l;
        var arena = f.list_arena.promote(f.gpa);
        defer f.list_arena = arena.state;
        const sources = f.fallback.sources.items;
        const paths = try arena.allocator().alloc([]const u8, sources.len);
        for (paths, sources) |*path, s| path.* = s.path;
        f.list = try FontList.read(arena.allocator(), f.io, paths);
        return f.list.?;
    }

    /// The names in Font, or that of a family, which may have "bold" and "italic" after it. Null if it is not installed.
    /// It can be used until flitz.deinit(), and is the same one each time.
    pub fn get(f: *Fonts, name: []const u8) error{OutOfMemory}!?Font {
        inline for (@typeInfo(Font).@"enum".field_names) |own| if (std.mem.eql(u8, own, name)) return @field(Font, own);
        var rest = std.mem.trim(u8, name, " ");
        var style: u12 = 0;
        while (true) {
            for (try f.families()) |*family| if (std.ascii.eqlIgnoreCase(family.name, rest)) {
                const regular = try f.use(family) orelse return null;
                return @fromBackingInt(@intCast(@backingInt(regular) | style));
            };
            // Only then, as some families are called that.
            const space = std.mem.lastIndexOfScalar(u8, rest, ' ') orelse return null;
            const word = rest[space + 1 ..];
            if (std.ascii.eqlIgnoreCase(word, "bold")) style |= 1 else if (std.ascii.eqlIgnoreCase(word, "italic")) style |= 2 else return null;
            rest = std.mem.trimEnd(u8, rest[0..space], " ");
        }
    }

    /// The regular one of a family. Null if there are more than a thousand in use.
    pub fn use(f: *Fonts, family: *const Family) error{OutOfMemory}!?Font {
        const i = for (f.used.items, 0..) |u, i| {
            if (std.mem.eql(u8, u.family.name, family.name)) break i;
        } else new: {
            if (f.used.items.len == most_families) return null;
            try f.used.ensureUnusedCapacity(f.gpa, 1);
            const u = try f.gpa.create(Used);
            u.* = .{ .family = family.* };
            f.used.appendAssumeCapacity(u);
            break :new f.used.items.len - 1;
        };
        return @fromBackingInt(@intCast(first_other + 4 * i));
    }

    /// Null if it is one in Font whose file is not in the list.
    pub fn familyOf(f: *Fonts, font: Font) error{OutOfMemory}!?*const Family {
        if (f.usedOf(font)) |u| {
            for (try f.families()) |*family| if (std.mem.eql(u8, family.name, u.family.name)) return family;
            return null;
        }
        const slot: usize = @backingInt(font);
        const path = f.paths[if (try f.load(slot)) slot else f.default_slot] orelse return null;
        for (try f.families()) |*family| for (family.styles) |place| if (place) |p| if (std.mem.eql(u8, p.path, path)) return family;
        return null;
    }

    /// What get() finds it by, for keeping it in a file. The caller owns it.
    pub fn nameOf(f: *const Fonts, gpa: std.mem.Allocator, font: Font) error{OutOfMemory}![]u8 {
        const u = f.usedOf(font) orelse return gpa.dupe(u8, std.enums.tagName(Font, font) orelse "helvetica");
        const styles: [4][]const u8 = .{ "", " Bold", " Italic", " Bold Italic" };
        return std.mem.concat(gpa, u8, &.{ u.family.name, styles[@backingInt(font) & 3] });
    }

    /// Null for those in the enum, and those from before the last flitz.init().
    fn usedOf(f: *const Fonts, font: Font) ?*Used {
        const n: usize = @backingInt(font);
        if (n < first_other or f.used.items.len <= (n - first_other) / 4) return null;
        return f.used.items[(n - first_other) / 4];
    }

    /// Directories that cannot be read are skipped.
    fn search(f: *Fonts, path: []const u8, ranks: *[font_count + 1]usize) error{OutOfMemory}!void {
        var dir = std.Io.Dir.cwd().openDir(f.io, path, .{ .iterate = true }) catch return;
        defer dir.close(f.io);
        var walker = try dir.walk(f.gpa);
        defer walker.deinit();
        while (true) {
            const entry = walker.next(f.io) catch |err| switch (err) {
                error.OutOfMemory => return error.OutOfMemory,
                else => continue,
            } orelse return;
            if (entry.kind == .directory) continue;
            {
                const full = try std.fs.path.join(f.gpa, &.{ path, entry.path });
                defer f.gpa.free(full);
                try f.fallback.add(full);
            }
            for (candidates, &f.paths, ranks) |names, *slot, *rank| {
                for (names, 0..) |name, i| {
                    if (rank.* <= i) break;
                    if (!std.ascii.eqlIgnoreCase(name, entry.basename)) continue;
                    const full = try std.fs.path.join(f.gpa, &.{ path, entry.path });
                    if (slot.*) |old| f.gpa.free(old);
                    slot.* = full;
                    rank.* = i;
                    break;
                }
            }
        }
    }

    /// False if there is no such font or it is broken.
    fn load(f: *Fonts, slot: usize) error{OutOfMemory}!bool {
        if (f.faces[slot] != null) return true;
        const path = f.paths[slot] orelse return false;
        const bytes = std.Io.Dir.cwd().readFileAlloc(f.io, path, f.gpa, .limited(64 << 20)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                f.forget(slot);
                return false;
            },
        };
        const font = TrueType.init(bytes, 0) catch {
            f.gpa.free(bytes);
            f.forget(slot);
            return false;
        };
        f.faces[slot] = .{ .bytes = bytes, .font = font };
        return true;
    }

    fn forget(f: *Fonts, slot: usize) void {
        f.gpa.free(f.paths[slot].?);
        f.paths[slot] = null;
    }

    fn face(f: *Fonts, font: Font) error{OutOfMemory}!*const TrueType {
        return f.numbered(try f.faceNumber(font));
    }

    /// Loads it. See numbered().
    fn faceNumber(f: *Fonts, font: Font) error{OutOfMemory}!u16 {
        const n = @backingInt(font);
        if (f.usedOf(font)) |u| while (!u.is_broken) {
            const style = u.family.nearest(@truncate(n));
            if (u.faces[style] != null or try f.loadOther(u, style)) return is_other | @as(u16, n & ~@as(u12, 3)) | style;
            // The file is broken, so another style has to do.
            u.family.styles[style] = null;
            u.is_broken = for (u.family.styles) |place| {
                if (place != null) break false;
            } else true;
        };
        const slot: usize = if (n < font_count) n else 0;
        return @intCast(if (try f.load(slot)) slot else f.default_slot);
    }

    fn loadOther(f: *Fonts, u: *Used, style: u2) error{OutOfMemory}!bool {
        const place = u.family.styles[style].?;
        const bytes = std.Io.Dir.cwd().readFileAlloc(f.io, place.path, f.gpa, .limited(256 << 20)) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return false,
        };
        const font = TrueType.init(bytes, place.index) catch {
            f.gpa.free(bytes);
            return false;
        };
        u.faces[style] = .{ .bytes = bytes, .font = font };
        return true;
    }

    fn asciiPairs(f: *const Fonts, font: Font) *?*AsciiPairs {
        const n: usize = @backingInt(font);
        if (f.usedOf(font)) |u| return &u.ascii_pairs[n & 3];
        return @constCast(&f.ascii_pairs[if (n < font_count) n else 0]);
    }

    const Found = Fallback.Found;

    pub fn find(f: *Fonts, font: Font, codepoint: u21) error{OutOfMemory}!Found {
        const main = try f.face(font);
        const glyph = main.glyphIndex(codepoint);
        if (glyph == 0 and try f.load(fallback_slot)) {
            const other = &f.faces[fallback_slot].?.font;
            const replacement = other.glyphIndex(codepoint);
            if (replacement != 0) return f.inStyle(font, fallback_slot, codepoint);
        }
        if (glyph == 0) if (try f.fallback.find(codepoint)) |found| return f.inStyle(font, found.source + f.faces.len, codepoint);
        return .{ .face = main, .glyph = glyph };
    }

    fn inStyle(f: *Fonts, font: Font, number: usize, codepoint: u21) error{OutOfMemory}!Found {
        const regular = std.math.cast(u15, number) orelse return .{ .face = &f.fallback.sources.items[number - f.faces.len].font.?, .glyph = 0 };
        const v = f.numbered(try f.styledFace(font, regular, &.{codepoint}));
        return .{ .face = v, .glyph = v.glyphIndex(codepoint) };
    }

    /// The bold or italic one of the family of a fallback font, if it is installed and has all of these characters. Else
    /// the same one.
    fn styledFace(f: *Fonts, font: Font, regular: u16, codes: []const u21) error{OutOfMemory}!u16 {
        // The one that is drawn, which may not be the one that was asked for.
        const order: []const u2 = switch (@as(u2, @truncate(try f.faceNumber(font)))) {
            0 => return regular,
            1 => &.{1},
            2 => &.{2},
            3 => &.{ 3, 1, 2 },
        };
        next: for (order) |style| {
            const number = try f.sibling(regular, style) orelse continue;
            const v = f.numbered(number);
            for (codes) |c| {
                const glyph = v.glyphIndex(c);
                if (glyph == 0 or Fallback.isBlank(v, glyph, c)) continue :next;
            }
            return number;
        }
        return regular;
    }

    fn sibling(f: *Fonts, regular: u16, style: u2) error{OutOfMemory}!?u16 {
        const key: SiblingKey = .{ .face = regular, .style = style };
        if (f.siblings.get(key)) |known| return known;
        const found = try f.findSibling(regular, style);
        try f.siblings.put(f.gpa, key, found);
        return found;
    }

    fn findSibling(f: *Fonts, regular: u16, style: u2) error{OutOfMemory}!?u16 {
        const place: FontList.Place = if (regular < f.faces.len) .{ .path = f.paths[regular].?, .index = 0 } else place: {
            const s = f.fallback.sources.items[regular - f.faces.len];
            break :place .{ .path = s.path, .index = s.index };
        };
        var arena: std.heap.ArenaAllocator = .init(f.gpa);
        defer arena.deinit();
        const own = try FontList.describe(arena.allocator(), f.io, place) orelse return null;
        if (own.style == style) return regular;
        for (try f.families()) |family| if (std.mem.eql(u8, family.name, own.name)) {
            const other = family.styles[style] orelse return null;
            const i = try f.fallback.addStyled(other.path, other.index) orelse return null;
            return std.math.cast(u15, f.faces.len + f.fallback.sources.items.len + i) orelse null;
        };
        return null;
    }

    /// If the letter and another form of it are in the same font.
    pub fn hasForm(f: *Fonts, font: Font, codepoint: u21, form: u21) error{OutOfMemory}!bool {
        const a = try f.find(font, codepoint);
        const b = try f.find(font, form);
        return a.face == b.face and a.glyph != 0 and b.glyph != 0;
    }

    pub fn metrics(f: *Fonts, font: Font, size: f32) error{OutOfMemory}!Metrics {
        const v = try f.face(font);
        const scale = size / v.units_per_em;
        return .{ .ascent = @round(v.ascent * scale), .descent = @round(v.descent * scale) };
    }

    pub fn width(f: *Fonts, font: Font, size: f32, text: []const u8) error{OutOfMemory}!f32 {
        var total: f32 = 0;
        var at: usize = 0;
        while (at < text.len) total += try f.widthAt(font, size, text, &at);
        return total;
    }

    /// Of a part of the text, as it is next to the rest of it.
    pub fn widthOfPart(f: *Fonts, font: Font, size: f32, text: []const u8, start: usize, end: usize) error{OutOfMemory}!f32 {
        var total: f32 = 0;
        var at = start;
        while (at < end) total += try f.widthAt(font, size, text, &at);
        return total;
    }

    /// Of the character at this byte, next to its neighbors. Moves on to the next one.
    pub fn widthAt(f: *Fonts, font: Font, size: f32, text: []const u8, at: *usize) error{OutOfMemory}!f32 {
        if (f.quickKerning(font, text, at.*)) |kerning| {
            const w = try f.advance(font, size, text[at.*]);
            at.* += 1;
            return if (kerning == 0) w else w + @as(f32, @floatFromInt(kerning)) * size / (try f.face(font)).units_per_em;
        }
        if (try f.pieceAt(font, text, at.*)) |p| {
            var it: Codepoints = .{ .bytes = text, .pos = at.* };
            _ = it.next();
            const left, const right = p.sides(at.*, it.pos, size);
            const is_last = it.pos == p.end;
            at.* = it.pos;
            return right - left + if (is_last) try f.spaceAfter(font, size, text, it.pos) else 0;
        }
        const s = try shape.at(f, font, text, at.*);
        at.* = s.next;
        if (s.is_mark) return 0;
        const c = s.code orelse return 0;
        return try f.advance(font, size, c) + try f.spaceAfter(font, size, text, s.next);
    }

    // Kerning and ligatures

    /// The fixed ones have columns that have to stay below each other.
    pub fn isSpaced(f: *const Fonts, font: Font) bool {
        if (f.usedOf(font)) |u| return !u.family.is_fixed;
        return @backingInt(font) & 12 != @backingInt(Font.courier);
    }

    /// For most text, as this is done a lot. Null if it is not that simple, or not known yet.
    fn quickKerning(f: *const Fonts, font: Font, text: []const u8, at: usize) ?i16 {
        if (128 <= text[at]) return null;
        if (!f.isSpaced(font)) return 0;
        const table = f.asciiPairs(font).* orelse return null;
        const near: [4]u8 = .{
            if (0 < at) text[at - 1] else ' ',
            text[at],
            if (at + 1 < text.len) text[at + 1] else ' ',
            if (at + 2 < text.len) text[at + 2] else ' ',
        };
        var kerning: i16 = 0;
        for (near[0..3], near[1..4], 0..) |a, b, i| {
            if (128 <= a or 128 <= b) return null;
            if (a <= ' ' or b <= ' ' or a == 127 or b == 127) continue;
            const p = table[@as(usize, a - first_ascii) * ascii_count + (b - first_ascii)];
            if (!p.is_known or p.is_exchanged) return null;
            if (i == 1) kerning = p.kerning;
        }
        return kerning;
    }

    fn pair(f: *Fonts, font: Font, a: u21, b: u21) error{OutOfMemory}!Pair {
        if (!f.isSpaced(font) or !complex.isSpaced(a) or !complex.isSpaced(b)) return .{};
        if (a <= '~' and b <= '~') {
            const slot = f.asciiPairs(font);
            if (slot.* == null) {
                slot.* = try f.gpa.create(AsciiPairs);
                @memset(slot.*.?, .{ .is_known = false });
            }
            const known = &slot.*.?[@as(usize, a - first_ascii) * ascii_count + (b - first_ascii)];
            if (!known.is_known) known.* = try f.findPair(font, a, b);
            return known.*;
        }
        const key: PairKey = .{ .left = a, .right = b, .font = font };
        if (f.pairs.get(key)) |known| return known;
        const new = try f.findPair(font, a, b);
        try f.rememberPair(key, new);
        return new;
    }

    fn rememberPair(f: *Fonts, key: PairKey, new: Pair) error{OutOfMemory}!void {
        if (most_pairs <= f.pairs.count()) f.pairs.clearRetainingCapacity();
        try f.pairs.put(f.gpa, key, new);
    }

    /// Only for characters that the font has itself.
    fn findPair(f: *Fonts, font: Font, a: u21, b: u21) error{OutOfMemory}!Pair {
        const script = complex.scriptOfPair(a, b) orelse return .{};
        const main = try f.face(font);
        const left = main.glyphIndex(a);
        const right = main.glyphIndex(b);
        if (left == 0 or right == 0) return .{};
        if (try complex.isExchanged(f.gpa, main, a, b, script)) return .{ .is_exchanged = true };
        return .{ .kerning = small(try complex.kerning(f.gpa, main, left, right, script)) };
    }

    fn small(v: i32) i16 {
        return std.math.lossyCast(i16, v);
    }

    /// Between what ends at this byte and what comes next in the text. It belongs to the first of
    /// them.
    pub fn spaceAfter(f: *Fonts, font: Font, size: f32, text: []const u8, end: usize) error{OutOfMemory}!f32 {
        if (end == 0 or text.len <= end or text[end] <= ' ' or text[end - 1] <= ' ' or !f.isSpaced(font)) return 0;
        const at = complex.previous(text, end);
        const a = complex.codeAt(text, at);
        const b = complex.codeAt(text, end);
        const p = try f.pair(font, a, b);
        // Within a ligature it is in there already.
        if (p.is_exchanged) return 0;
        const main = try f.face(font);
        var kerning = p.kerning;
        const left = try f.edgeGlyph(font, text, at, true);
        const right = try f.edgeGlyph(font, text, end, false);
        if (left != null or right != null) if (complex.scriptOfPair(a, b)) |script| {
            const l = left orelse main.glyphIndex(a);
            const r = right orelse main.glyphIndex(b);
            if (l == 0 or r == 0) return 0;
            const key: PairKey = .{ .left = @intCast(l), .right = @intCast(r), .font = font, .is_glyphs = true, .script = @backingInt(script) };
            kerning = if (f.pairs.get(key)) |known| known.kerning else new: {
                const v = small(try complex.kerning(f.gpa, main, l, r, script));
                try f.rememberPair(key, .{ .kerning = v });
                break :new v;
            };
        };
        return @as(f32, @floatFromInt(kerning)) * size / main.units_per_em;
    }

    /// The last or first glyph of the ligature that the character at this byte belongs to.
    fn edgeGlyph(f: *Fonts, font: Font, text: []const u8, at: usize, is_last: bool) error{OutOfMemory}!?u16 {
        const p = try f.letters(font, text, at) orelse return null;
        const look = try f.lookOf(font, text, p, false) orelse return null;
        var found: ?u16 = null;
        for (look.glyphs) |g| if (g.glyph != 0xffff) {
            found = g.glyph;
            if (!is_last) break;
        };
        return found;
    }

    /// Latin, Greek or Cyrillic letters around this byte that the font exchanges for others. Null if
    /// there are none, or too many.
    fn letters(f: *Fonts, font: Font, text: []const u8, at: usize) error{OutOfMemory}!?complex.Piece {
        const c = complex.codeAt(text, at);
        if (!f.isSpaced(font) or !complex.isSpaced(c)) return null;
        var count: usize = 1;
        var start = at;
        var first = c;
        while (0 < start) {
            const p = complex.previous(text, start);
            const before = complex.codeAt(text, p);
            if (!(try f.pair(font, before, first)).is_exchanged) break;
            count += 1;
            if (complex.longest < count) return null;
            start = p;
            first = before;
        }
        var it: Codepoints = .{ .bytes = text, .pos = at };
        var last = it.next().?;
        var end = it.pos;
        while (it.next()) |after| {
            if (!(try f.pair(font, last, after)).is_exchanged) break;
            count += 1;
            if (complex.longest < count) return null;
            end = it.pos;
            last = after;
        }
        if (count == 1) return null;
        const second = complex.codeAt(text, blk: {
            var next: Codepoints = .{ .bytes = text, .pos = start };
            _ = next.next();
            break :blk next.pos;
        });
        return .{ .start = start, .end = end, .script = complex.scriptOfPair(first, second) orelse return null };
    }

    /// The letters around this byte, if they have to be drawn together.
    pub fn pieceAt(f: *Fonts, font: Font, text: []const u8, at: usize) error{OutOfMemory}!?Piece {
        const p = complex.emojiAt(text, at) orelse try f.letters(font, text, at) orelse other: {
            // Below U+0580 there are no others.
            if (text[at] < 0xd6) return null;
            break :other complex.pieceAt(text, at) orelse return null;
        };
        const starts_word = !p.script.isPlain() and (p.start == 0 or complex.endsWord(text, p.start));
        const look = try f.lookOf(font, text, p, starts_word) orelse return null;
        return .{
            .start = p.start,
            .end = p.end,
            .is_rtl = p.script.isRtl(),
            .face = look.face,
            .units_per_em = f.numbered(look.face).units_per_em,
            .glyphs = look.glyphs,
            .is_cut = p.script.isPlain(),
        };
    }

    fn lookOf(f: *Fonts, font: Font, text: []const u8, p: complex.Piece, starts_word: bool) error{OutOfMemory}!?Look {
        var key: LookKey = undefined;
        const name = lookName(&key, @as(u16, @backingInt(font)) | @as(u16, @intFromBool(starts_word)) << 12, text, p) orelse
            lookName(&key, @as(u16, @backingInt(font)) | @as(u16, @intFromBool(starts_word)) << 12, text[p.start..p.end], .{ .start = 0, .end = p.end - p.start, .script = p.script }) orelse
            return null;
        if (f.looks.get(name)) |known| return known;
        if (most_looks <= f.looks.count()) f.forgetLooks();
        const new = try f.findLook(font, text, p, starts_word);
        errdefer if (new) |l| f.gpa.free(l.glyphs);
        const copy = try f.gpa.dupe(u8, name);
        errdefer f.gpa.free(copy);
        try f.looks.put(f.gpa, copy, new);
        return new;
    }

    const LookKey = [1024]u8;

    /// Which font it is, where the piece is in the text that can change it, and that text. Null if it is too long.
    fn lookName(key: *LookKey, font: u16, text: []const u8, p: complex.Piece) ?[]const u8 {
        const head = 6;
        const start, const end = complex.surroundings(text, p);
        if (key.len < head + end - start) return null;
        std.mem.writeInt(u16, key[0..2], font, .little);
        std.mem.writeInt(u16, key[2..4], @intCast(p.start - start), .little);
        std.mem.writeInt(u16, key[4..6], @intCast(p.end - start), .little);
        @memcpy(key[head..][0 .. end - start], text[start..end]);
        return key[0 .. head + end - start];
    }

    /// Null if this face cannot do it.
    fn shaped(f: *Fonts, number: u16, text: []const u8, p: complex.Piece, starts_word: bool) error{OutOfMemory}!?[]complex.Placed {
        const own = f.numbered(number);
        var key: LookKey = undefined;
        const name = if (p.script.isSyllabic()) lookName(&key, number, text, p) else null;
        if (name) |n| {
            if (f.ahead.fetchRemove(n)) |known| {
                f.gpa.free(known.key);
                return known.value;
            }
            // Those after it are likely to be asked for next.
            var list: [24]complex.Shaped = undefined;
            const count = try complex.shapeFrom(f.gpa, own, text, p, &f.rules, &list);
            if (0 < count) {
                errdefer f.gpa.free(list[0].glyphs);
                if (most_ahead < f.ahead.count() + count) f.forgetAhead();
                for (list[1..count], 1..) |s, i| {
                    f.keepAhead(number, text, s) catch |err| {
                        for (list[i..count]) |rest| f.gpa.free(rest.glyphs);
                        return err;
                    };
                }
                return list[0].glyphs;
            }
        }
        return complex.shapePiece(f.gpa, own, text[p.start..p.end], .{ .start = 0, .end = p.end - p.start, .script = p.script }, starts_word, &f.rules);
    }

    /// Takes the glyphs, but not if this fails.
    fn keepAhead(f: *Fonts, number: u16, text: []const u8, s: complex.Shaped) error{OutOfMemory}!void {
        var key: LookKey = undefined;
        const name = lookName(&key, number, text, s.piece) orelse return f.gpa.free(s.glyphs);
        const slot = try f.ahead.getOrPut(f.gpa, name);
        if (slot.found_existing) {
            f.gpa.free(slot.value_ptr.*);
        } else {
            slot.key_ptr.* = f.gpa.dupe(u8, name) catch |err| {
                f.ahead.removeByPtr(slot.key_ptr);
                return err;
            };
        }
        slot.value_ptr.* = s.glyphs;
    }

    fn forgetAhead(f: *Fonts) void {
        var it = f.ahead.iterator();
        while (it.next()) |entry| {
            f.gpa.free(entry.key_ptr.*);
            f.gpa.free(entry.value_ptr.*);
        }
        f.ahead.clearRetainingCapacity();
    }

    /// After the fallback fonts were exchanged.
    pub fn forgetGlyphs(f: *Fonts) void {
        f.forgetLooks();
        f.forgetAhead();
        f.rules.clear();
        var it = f.glyphs.valueIterator();
        while (it.next()) |g| g.deinit(f.gpa);
        f.glyphs.clearRetainingCapacity();
        f.siblings.clearRetainingCapacity();
        f.list = null;
    }

    fn forgetLooks(f: *Fonts) void {
        var it = f.looks.iterator();
        while (it.next()) |entry| {
            f.gpa.free(entry.key_ptr.*);
            if (entry.value_ptr.*) |l| f.gpa.free(l.glyphs);
        }
        f.looks.clearRetainingCapacity();
    }

    /// Those in Font come first, then the ones that others lack. The families that the program uses have a bit of their own.
    pub fn numbered(f: *Fonts, number: u16) *const TrueType {
        if (number & is_other != 0) {
            const n = number - is_other;
            return &f.used.items[(n - first_other) / 4].faces[n & 3].?.font;
        }
        if (number < f.faces.len) return &f.faces[number].?.font;
        const n = number - f.faces.len;
        const count = f.fallback.sources.items.len;
        return if (n < count) &f.fallback.sources.items[n].font.? else &f.fallback.styled.items[n - count].font.?;
    }

    /// From the first font that has all of the characters and knows the script.
    fn findLook(f: *Fonts, font: Font, text: []const u8, piece: complex.Piece, starts_word: bool) error{OutOfMemory}!?Look {
        const bytes = text[piece.start..piece.end];
        const script = piece.script;
        var codes: [128]u21 = undefined;
        var count: usize = 0;
        var all: usize = 0;
        var it: Codepoints = .{ .bytes = bytes };
        while (it.next()) |c| {
            all += 1;
            if (isInvisible(c)) continue;
            if (count == codes.len) return null;
            codes[count] = c;
            count += 1;
        }
        if (script == .emoji) return f.findEmoji(font, bytes, codes[0..count]);
        if (script.isPlain()) {
            const main_face = try f.face(font);
            const glyphs = try complex.shape(f.gpa, main_face, bytes, script, false) orelse return null;
            return .{ .face = try f.faceNumber(font), .glyphs = glyphs };
        }
        // A letter alone is itself in these.
        if (all == 1 and (script == .hebrew or script == .thai or script == .lao)) return null;
        for ([_]?u16{ try f.faceNumber(font), if (try f.load(fallback_slot)) fallback_slot else null }) |wanted| {
            const slot = wanted orelse continue;
            const own = f.numbered(slot);
            for (codes[0..count]) |c| {
                if (own.glyphIndex(c) == 0) break;
            } else if (try f.shaped(slot, text, piece, starts_word)) |glyphs| {
                const look: Look = .{ .face = slot, .glyphs = glyphs };
                return if (slot == fallback_slot) try f.styledLook(font, look, codes[0..count], text, piece, starts_word) else look;
            }
        }
        var from: usize = 0;
        while (try f.fallback.findAll(codes[0..count], from)) |i| {
            const number = std.math.cast(u15, i + f.faces.len) orelse return null;
            if (try f.shaped(number, text, piece, starts_word)) |glyphs|
                return try f.styledLook(font, .{ .face = number, .glyphs = glyphs }, codes[0..count], text, piece, starts_word);
            from = i + 1;
        }
        return null;
    }

    /// The same in bold or italic, if there is a font for it.
    fn styledLook(f: *Fonts, font: Font, regular: Look, codes: []const u21, text: []const u8, piece: complex.Piece, starts_word: bool) error{OutOfMemory}!Look {
        errdefer f.gpa.free(regular.glyphs);
        const number = try f.styledFace(font, regular.face, codes);
        if (number == regular.face) return regular;
        const glyphs = try f.shaped(number, text, piece, starts_word) orelse return regular;
        f.gpa.free(regular.glyphs);
        return .{ .face = number, .glyphs = glyphs };
    }

    /// Where the emoji around this byte starts and ends, if it is one picture. Null if it is text, or if there is
    /// no font for it and its parts are shown one by one.
    pub fn emojiAt(f: *Fonts, font: Font, text: []const u8, at: usize) error{OutOfMemory}!?[2]usize {
        if (text.len <= at or complex.emojiAt(text, at) == null) return null;
        const p = try f.pieceAt(font, text, at) orelse return null;
        return if (complex.countShown(p.glyphs) == 1) .{ p.start, p.end } else null;
    }

    /// Only from a font with colors. Without one they are drawn like other characters.
    fn findEmoji(f: *Fonts, font: Font, bytes: []const u8, codes: []const u21) error{OutOfMemory}!?Look {
        var face_number = try f.faceNumber(font);
        const own = f.numbered(face_number);
        const has_own = own.colors != null and for (codes) |c| {
            if (own.glyphIndex(c) == 0) break false;
        } else true;
        if (!has_own) {
            const i = try f.fallback.findPicture(codes) orelse return null;
            face_number = std.math.cast(u15, i + f.faces.len) orelse return null;
        }
        const glyphs = try complex.shape(f.gpa, f.numbered(face_number), bytes, .emoji, false) orelse return null;
        return .{ .face = face_number, .glyphs = glyphs };
    }

    pub fn advance(f: *Fonts, font: Font, size: f32, codepoint: u21) error{OutOfMemory}!f32 {
        if (codepoint < ' ' or isInvisible(codepoint)) return 0;
        const found = try f.find(font, codepoint);
        return found.face.advance(found.glyph) * size / found.face.units_per_em;
    }

    /// `phase` is how many quarter pixels the glyph is moved right.
    pub fn glyphBitmap(f: *Fonts, font: Font, size: f32, codepoint: u21, phase: u2, ink: u24) error{OutOfMemory}!Glyph {
        const key: Key = .{
            .codepoint = codepoint,
            .size = @intFromFloat(std.math.clamp(size, 0, 4096) * 64),
            .phase = phase,
            .source = @backingInt(font),
        };
        if (f.glyphs.get(key)) |g| if (!g.takes_ink or ink == 0) return g;
        return f.remember(key, if (isInvisible(codepoint)) null else try f.find(font, codepoint), ink);
    }

    /// One of a piece.
    pub fn pieceBitmap(f: *Fonts, face_number: u16, size: f32, glyph: u16, phase: u2, ink: u24) error{OutOfMemory}!Glyph {
        const key: Key = .{
            .codepoint = glyph,
            .size = @intFromFloat(std.math.clamp(size, 0, 4096) * 64),
            // Pictures would only become less sharp.
            .phase = if (f.numbered(face_number).colors == null) phase else 0,
            .source = face_number,
            .is_glyph = true,
        };
        if (f.glyphs.get(key)) |g| if (!g.takes_ink or ink == 0) return g;
        return f.remember(key, .{ .face = f.numbered(face_number), .glyph = glyph }, ink);
    }

    fn remember(f: *Fonts, key: Key, wanted: ?Found, ink: u24) error{OutOfMemory}!Glyph {
        var inked = key;
        // Of the few that need it there is one for each color, and the one for black tells that they do.
        const again = f.glyphs.contains(key);
        if (again) inked.ink = ink;
        if (again) if (f.glyphs.get(inked)) |g| return g;
        const glyph = if (wanted) |found| f.render(found, @as(f32, @floatFromInt(key.size)) / 64, key.phase, inked.ink) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.InvalidFont => Glyph{},
        } else Glyph{};
        {
            errdefer glyph.deinit(f.gpa);
            try f.glyphs.put(f.gpa, inked, glyph);
        }
        return if (glyph.takes_ink and ink != inked.ink) f.remember(key, wanted, ink) else glyph;
    }

    fn render(f: *Fonts, found: Found, size: f32, phase: u2, ink: u24) (TrueType.Error || error{OutOfMemory})!Glyph {
        if (found.face.colors) |*colors| if (try colors.draw(f.gpa, found.face, found.glyph, size, ink)) |p|
            return .{ .left = p.left, .top = p.top, .width = p.width, .height = p.height, .pixels = p.pixels, .takes_ink = p.takes_ink };
        const box = try found.face.bounds(found.glyph) orelse return .{};
        const scale = size / found.face.units_per_em;
        const shift = @as(f32, @floatFromInt(phase)) / 4;
        const left = @floor(box.x0 * scale + shift);
        const right = @ceil(box.x1 * scale + shift);
        const top = @floor(-box.y1 * scale);
        const bottom = @ceil(-box.y0 * scale);
        for ([_]f32{ left, right, top, bottom }) |v| if (!(@abs(v) < 1e6)) return error.InvalidFont;
        if (right <= left or bottom <= top) return .{};
        // The header of a broken font could claim any size.
        if (16384 < right - left or 16384 < bottom - top) return error.InvalidFont;
        const w: u32 = @intFromFloat(right - left);
        const h: u32 = @intFromFloat(bottom - top);
        try f.raster.reset(f.gpa, w, h);
        try found.face.draw(found.glyph, .{ .xx = scale, .yy = -scale, .dx = shift - left, .dy = -top }, &f.raster);
        const coverage = try f.gpa.alloc(u8, @as(usize, w) * h);
        for (0..h) |y| f.raster.coverage(y, coverage[y * w ..][0..w]);
        return .{
            .left = @intFromFloat(left),
            .top = @intFromFloat(top),
            .width = w,
            .height = h,
            .coverage = coverage,
        };
    }
};

/// These only tell how to show the characters next to them. Few fonts have them, and a box for
/// something missing would be wrong.
fn isInvisible(c: u21) bool {
    return switch (c) {
        0x17b4, 0x17b5, 0x200b...0x200f, 0x2028...0x202e, 0x2060...0x206f, 0xfe00...0xfe0f, 0xfeff, 0xe0000...0xe01ef => true,
        else => false,
    };
}

/// Bytes that are not UTF-8 are taken to be Latin-1.
pub const Codepoints = struct {
    bytes: []const u8,
    pos: usize = 0,

    pub fn next(it: *Codepoints) ?u21 {
        if (it.bytes.len <= it.pos) return null;
        const first = it.bytes[it.pos];
        const len = std.unicode.utf8ByteSequenceLength(first) catch 1;
        if (1 < len and it.pos + len <= it.bytes.len) {
            if (std.unicode.utf8Decode(it.bytes[it.pos..][0..len])) |c| {
                it.pos += len;
                return c;
            } else |_| {}
        }
        it.pos += 1;
        return first;
    }
};

test "glyphs that are too large or too far away" {
    const gpa = std.testing.allocator;
    var f: Fonts = .{ .gpa = gpa, .io = std.testing.io, .rules = .{ .gpa = gpa }, .fallback = .{ .gpa = gpa, .io = std.testing.io } };
    defer f.deinit();
    const face: TrueType = try .init(@embedFile("testdata/outline.otf"), 0);
    const found: Fonts.Found = .{ .face = &face, .glyph = face.glyphIndex('A') };
    const good = try f.render(found, 10, 0, 0);
    defer gpa.free(good.coverage);
    try std.testing.expectEqual(5, good.width);
    for ([_]f32{ 1e5, 1e12, 1e30, std.math.inf(f32), std.math.nan(f32) }) |size|
        try std.testing.expectError(error.InvalidFont, f.render(found, size, 0, 0));
}

test "codepoints of good and bad UTF-8" {
    var it: Codepoints = .{ .bytes = "a\u{e9}\xe9b\xe2\x82" };
    for ([_]u21{ 'a', 0xe9, 0xe9, 'b', 0xe2, 0x82 }) |c| try std.testing.expectEqual(c, it.next().?);
    try std.testing.expectEqual(null, it.next());
}
