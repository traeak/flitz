// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The time zones that a user can choose from, for a ZoneInput. A zone is only read when somebody needs it, and then stays
//! until deinit().
//!
//!     var zones: calendar.ZoneList = .init(gpa, io);
//!     defer zones.deinit();
//!     if (!try zones.addSystem()) try zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");

const std = @import("std");
const flitz = @import("flitz");
const Zone = @import("Zone.zig");
const ZoneList = @This();

gpa: std.mem.Allocator,
io: std.Io,
places: std.ArrayList(Place) = .empty,
/// For their texts.
arena: std.heap.ArenaAllocator,

pub const Place = struct {
    /// As in "America/New_York".
    name: []const u8,
    /// As in "New York".
    city: []const u8,
    /// Empty if it is not known.
    country: []const u8,
    /// All that can be searched for, see fold(): the city, the country, its two letters with what else is known, and the
    /// first part of the name, with a line for each.
    folded: []const u8,
    /// Where these lines end.
    ends: [3]usize,
    /// Null until it is needed.
    zone: ?*Zone = null,
    /// There is no use in trying again.
    is_bad: bool = false,
    /// It is from addZone().
    is_added: bool = false,

    /// Null if it does not match, and else from 0, which is best, to 3. The text is from fold() and not empty.
    fn rank(p: *const Place, typed: []const u8) ?u2 {
        const city = p.folded[0..p.ends[0]];
        if (std.mem.startsWith(u8, city, typed) or std.mem.eql(u8, p.folded[p.ends[0] + 1 .. p.ends[1]], typed)) return 0;
        var worst: u2 = 1;
        var words = std.mem.tokenizeScalar(u8, typed, ' ');
        while (words.next()) |word| {
            const own: u2 = if (hasWord(p.folded[0..p.ends[1]], word)) 1 else if (hasWord(p.folded[0..p.ends[2]], word)) 2 else 3;
            if (own == 3 and std.mem.indexOf(u8, p.folded, word) == null) return null;
            worst = @max(worst, own);
        }
        return worst;
    }
};

/// If a word begins with it.
fn hasWord(text: []const u8, start: []const u8) bool {
    var from: usize = 0;
    while (std.mem.indexOfPos(u8, text, from, start)) |i| {
        if (i == 0 or !std.ascii.isAlphanumeric(text[i - 1])) return true;
        from = i + 1;
    }
    return false;
}

/// Without places.
pub fn init(gpa: std.mem.Allocator, io: std.Io) ZoneList {
    return .{ .gpa = gpa, .io = io, .arena = .init(gpa) };
}

/// Only after all that uses the zones is gone, such as the window with the field.
pub fn deinit(l: *ZoneList) void {
    for (l.places.items) |p| if (p.zone) |z| {
        z.deinit(l.gpa);
        l.gpa.destroy(z);
    };
    l.places.deinit(l.gpa);
    l.arena.deinit();
    l.* = undefined;
}

/// All that the system has, with the names of the countries in English, and UTC. False if there are none, as on Windows.
pub fn addSystem(l: *ZoneList) error{OutOfMemory}!bool {
    for (Zone.directories) |directory| {
        const table = try l.read(directory, "zone.tab") orelse continue;
        defer l.gpa.free(table);
        const countries = try l.read(directory, "iso3166.tab");
        defer if (countries) |c| l.gpa.free(c);
        try l.addTable(table, countries orelse "");
        return true;
    }
    return false;
}

fn read(l: *ZoneList, directory: []const u8, name: []const u8) error{OutOfMemory}!?[]u8 {
    const path = try std.fs.path.join(l.gpa, &.{ directory, name });
    defer l.gpa.free(path);
    return std.Io.Dir.cwd().readFileAlloc(l.io, path, l.gpa, .limited(1 << 20)) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => null,
    };
}

/// The content of the files zone.tab and iso3166.tab of the tz database. Leaves out lines that are not as they should be.
fn addTable(l: *ZoneList, table: []const u8, countries: []const u8) error{OutOfMemory}!void {
    if (!l.has("UTC")) {
        const p = try l.append("UTC", "", "", "");
        p.zone = try l.keep(Zone.utc);
    }
    var lines = std.mem.tokenizeAny(u8, table, "\r\n");
    while (lines.next()) |line| {
        if (line[0] == '#') continue;
        var parts = std.mem.splitScalar(u8, line, '\t');
        const code = parts.first();
        _ = parts.next();
        const name = parts.next() orelse continue;
        if (!Zone.isName(name) or l.has(name)) continue;
        _ = try l.append(name, countryOf(countries, code), code, parts.next() orelse "");
    }
}

fn countryOf(countries: []const u8, code: []const u8) []const u8 {
    var lines = std.mem.tokenizeAny(u8, countries, "\r\n");
    while (lines.next()) |line| if (std.mem.cutPrefix(u8, line, code)) |rest| if (1 < rest.len and rest[0] == '\t') return rest[1..];
    return "";
}

/// One of the program, with a rule as for Zone.fromRule(). Does nothing if there is one with this name.
pub fn add(l: *ZoneList, name: []const u8, country: []const u8, rule: []const u8) error{ OutOfMemory, BadRule }!void {
    var zone = Zone.fromRule("", rule) orelse return error.BadRule;
    if (l.has(name)) return;
    const p = try l.append(name, country, "", "");
    zone.name = p.name;
    errdefer l.places.items.len -= 1;
    p.zone = try l.keep(zone);
}

/// Where the one with this name is. If there is none, the system may know it still, such as "US/Eastern". Null if not.
pub fn request(l: *ZoneList, name: []const u8) error{OutOfMemory}!?usize {
    return l.indexOf(name) orelse l.fromSystem(name);
}

fn fromSystem(l: *ZoneList, name: []const u8) error{OutOfMemory}!?usize {
    var zone = Zone.load(l.gpa, l.io, name) catch |err| return if (err == error.OutOfMemory) error.OutOfMemory else null;
    errdefer zone.deinit(l.gpa);
    const p = try l.append(name, "", "", "");
    errdefer l.places.items.len -= 1;
    zone.name = p.name;
    p.zone = try l.keep(zone);
    return l.places.items.len - 1;
}

/// The one with exactly this name, also if only the system knows it, but not one of addZone().
pub fn named(l: *ZoneList, name: []const u8) error{OutOfMemory}!?*const Zone {
    if (l.placeOf(name)) |i| return if (l.places.items[i].is_added) null else l.get(i);
    return l.get(try l.fromSystem(name) orelse return null);
}

/// One that the program has made, such as with Zone.parse(). The list has it from now on, also if there is an error. If there
/// is another one with this name it gets a number behind it, unless they are the same.
pub fn addZone(l: *ZoneList, name: []const u8, zone: Zone) error{OutOfMemory}!*const Zone {
    var own = zone;
    errdefer own.deinit(l.gpa);
    var buffer: [longest + 12]u8 = undefined;
    const short = name[0..@min(name.len, longest)];
    var text: []const u8 = short;
    var n: u32 = 1;
    while (l.placeOf(text)) |i| {
        if (l.get(i)) |other| if (other.eql(&own)) {
            own.deinit(l.gpa);
            return other;
        };
        n += 1;
        text = std.fmt.bufPrint(&buffer, "{s} {d}", .{ short, n }) catch unreachable;
    }
    const p = try l.append(text, "", "", "");
    errdefer l.places.items.len -= 1;
    own.name = p.name;
    p.is_added = true;
    p.zone = try l.keep(own);
    return p.zone.?;
}

fn keep(l: *ZoneList, zone: Zone) error{OutOfMemory}!*Zone {
    const z = try l.gpa.create(Zone);
    z.* = zone;
    return z;
}

fn placeOf(l: *const ZoneList, name: []const u8) ?usize {
    return for (l.places.items, 0..) |p, i| {
        if (std.mem.eql(u8, p.name, name)) break i;
    } else null;
}

fn has(l: *const ZoneList, name: []const u8) bool {
    return l.placeOf(name) != null;
}

fn append(l: *ZoneList, name: []const u8, country: []const u8, code: []const u8, about: []const u8) error{OutOfMemory}!*Place {
    const arena = l.arena.allocator();
    const own = try arena.dupe(u8, name);
    const at = if (std.mem.lastIndexOfScalar(u8, own, '/')) |i| i + 1 else 0;
    const city = try arena.dupe(u8, own[at..]);
    std.mem.replaceScalar(u8, city, '_', ' ');
    const all = try std.fmt.allocPrint(arena, "{s}\n{s}\n{s} {s}\n{s}", .{ city, country, code, about, own[0..at] });
    var p: Place = .{ .name = own, .city = city, .country = try arena.dupe(u8, country), .folded = fold(all, all), .ends = undefined };
    var from: usize = 0;
    for (&p.ends) |*end| {
        end.* = std.mem.indexOfScalarPos(u8, p.folded, from, '\n').?;
        from = end.* + 1;
    }
    try l.places.append(l.gpa, p);
    return &l.places.items[l.places.items.len - 1];
}

/// Small letters, without the accents of the languages of Western Europe, and with a space for "_" and "/". The buffer has to
/// be as long as the text, and can be the same.
fn fold(buffer: []u8, text: []const u8) []u8 {
    // From U+00C0 on, and again for the small ones.
    const plain = "aaaaaaaceeeeiiiidnooooo*ouuuuyts";
    var n: usize = 0;
    var i: usize = 0;
    while (i < text.len) : (n += 1) {
        const c = text[i];
        if (c == 0xc3 and i + 1 < text.len and 0x80 <= text[i + 1] and text[i + 1] < 0xc0) {
            buffer[n] = plain[text[i + 1] & 0x1f];
            i += 2;
        } else if (std.mem.startsWith(u8, text[i..], "\u{2019}")) {
            buffer[n] = '\'';
            i += 3;
        } else {
            buffer[n] = if (c == '_' or c == '/') ' ' else std.ascii.toLower(c);
            i += 1;
        }
    }
    return buffer[0..n];
}

/// Longer ones match nothing.
const longest = 200;

/// The places that fit to what somebody has typed, the best ones first. All words of it have to be in the name of the city or
/// of the country, or in what else is known, such as "us pacific".
pub const Search = struct {
    list: *const ZoneList,
    buffer: [longest]u8 = undefined,
    len: usize,
    rank: usize = 0,
    index: usize = 0,

    pub fn next(s: *Search) ?usize {
        const typed = s.buffer[0..s.len];
        if (typed.len == 0) return null;
        while (s.rank < 4) : (s.rank += 1) {
            while (s.index < s.list.places.items.len) {
                const i = s.index;
                s.index += 1;
                if (s.list.places.items[i].rank(typed) == @as(u2, @intCast(s.rank))) return i;
            }
            s.index = 0;
        }
        return null;
    }
};

pub fn search(l: *const ZoneList, typed: []const u8) Search {
    var s: Search = .{ .list = l, .len = 0 };
    const text = std.mem.trim(u8, typed, " ");
    if (text.len <= longest) s.len = fold(&s.buffer, text).len;
    return s;
}

/// Which one has exactly this name. That of the city is enough if there is only one, and large and small letters are the same.
pub fn indexOf(l: *const ZoneList, text: []const u8) ?usize {
    const name = std.mem.trim(u8, text, " ");
    if (name.len == 0 or longest < name.len) return null;
    var buffer: [longest]u8 = undefined;
    const typed = fold(&buffer, name);
    var found: ?usize = null;
    var several = false;
    for (l.places.items, 0..) |*p, i| {
        const city = p.folded[0..p.ends[0]];
        const region = p.folded[p.ends[2] + 1 ..];
        if (std.mem.cutPrefix(u8, typed, region)) |rest| if (std.mem.eql(u8, rest, city)) return i;
        if (!std.mem.eql(u8, typed, city)) continue;
        several = found != null;
        found = i;
    }
    return if (several) null else found;
}

/// The name of the city, or all of the name if there are several cities with it. indexOf() finds it again.
pub fn textOf(l: *const ZoneList, index: usize) []const u8 {
    const p = &l.places.items[index];
    return if (l.indexOf(p.city) == index) p.city else p.name;
}

/// Reads it if it is needed for the first time. It stays where it is until deinit(). Null if it cannot be read.
pub fn get(l: *ZoneList, index: usize) ?*const Zone {
    const p = &l.places.items[index];
    if (p.zone) |z| return z;
    if (p.is_bad) return null;
    var zone = Zone.load(l.gpa, l.io, p.name) catch |err| {
        p.is_bad = err != error.OutOfMemory;
        return null;
    };
    p.zone = l.keep(zone) catch {
        zone.deinit(l.gpa);
        return null;
    };
    return p.zone;
}

fn expectFound(l: *const ZoneList, typed: []const u8, wanted: []const []const u8) !void {
    var s = l.search(typed);
    for (wanted) |name| try std.testing.expectEqualStrings(name, l.places.items[s.next() orelse return error.NotFound].name);
    try std.testing.expectEqual(null, s.next());
}

test ZoneList {
    const expectEqual = std.testing.expectEqual;
    var l: ZoneList = .init(std.testing.allocator, std.testing.io);
    defer l.deinit();
    try l.addTable("# A comment\n" ++
        "BR\t-2332-04637\tAmerica/Sao_Paulo\tBrazil (southeast)\n" ++
        "CI\t+0519-00402\tAfrica/Abidjan\n" ++
        "DE\t+5230+01322\tEurope/Berlin\tmost of Germany\r\n" ++
        "IN\t+2232+08822\tAsia/Kolkata\n" ++
        "nothing\n\tx\t../passwd\nXX\t\t\n" ++
        "US\t+404251-0740023\tAmerica/New_York\tEastern (most areas)\n" ++
        "US\t+394606-0860929\tAmerica/Indiana/Indianapolis\tEastern - IN (most areas)\n" ++
        "US\t+340308-1181434\tAmerica/Los_Angeles\tPacific\n", "BR\tBrazil\nCI\tC\u{f4}te d\u{2019}Ivoire\nDE\tGermany\nIN\tIndia\nUS\tUnited States\n");
    try expectEqual(8, l.places.items.len);

    try expectFound(&l, "", &.{});
    try expectFound(&l, "  ", &.{});
    try expectFound(&l, "new y", &.{"America/New_York"});
    try expectFound(&l, " YORK ", &.{"America/New_York"});
    // The city, then the start of the country, then what else there is.
    try expectFound(&l, "in", &.{ "America/Indiana/Indianapolis", "Asia/Kolkata", "Europe/Berlin" });
    try expectFound(&l, "india", &.{ "Asia/Kolkata", "America/Indiana/Indianapolis" });
    try expectFound(&l, "united states", &.{ "America/New_York", "America/Indiana/Indianapolis", "America/Los_Angeles" });
    try expectFound(&l, "us pac", &.{"America/Los_Angeles"});
    try expectFound(&l, "Europe/Ber", &.{"Europe/Berlin"});
    try expectFound(&l, "S\u{e3}o", &.{"America/Sao_Paulo"});
    try expectFound(&l, "c\u{d4}te d'iv", &.{"Africa/Abidjan"});
    try expectFound(&l, "cote", &.{"Africa/Abidjan"});
    try expectFound(&l, "New Y\u{f6}rk", &.{"America/New_York"});
    try expectFound(&l, "berlin france", &.{});
    try expectFound(&l, &@as([201]u8, @splat('a')), &.{});

    try expectEqual(null, l.indexOf(""));
    try expectEqual(null, l.indexOf("New"));
    const york = l.indexOf("new york").?;
    try expectEqual(york, l.indexOf("America/New_York").?);
    try std.testing.expectEqualStrings("New York", l.textOf(york));
    try std.testing.expectEqualStrings("United States", l.places.items[york].country);
    try expectEqual(0, l.get(l.indexOf("utc").?).?.offsetAt(0));

    // Another city with this name, and one that is there already.
    try l.add("Canada/New_York", "Canada", "AST4");
    try l.add("Canada/New_York", "Canada", "AST5");
    try expectEqual(9, l.places.items.len);
    try expectEqual(null, l.indexOf("New York"));
    try expectEqual(york, l.indexOf("America/New_York").?);
    try std.testing.expectEqualStrings("Canada/New_York", l.textOf(8));
    try expectEqual(8, l.indexOf(l.textOf(8)).?);
    const zone = l.get(8).?;
    try expectEqual(-4 * 3600, zone.offsetAt(0));
    try std.testing.expectEqualStrings("Canada/New_York", zone.name);
    try std.testing.expectError(error.BadRule, l.add("X", "", "?"));
    try expectEqual(null, try l.request("Nowhere/Nothing"));
    try expectEqual(8, (try l.request("Canada/New_York")).?);
    try expectEqual(9, l.places.items.len);
}

fn fillUntilFull(gpa: std.mem.Allocator) !void {
    var l: ZoneList = .init(gpa, std.testing.io);
    defer l.deinit();
    try l.addTable("DE\t+5230+01322\tEurope/Berlin\n", "DE\tGermany\n");
    try l.add("Asia/Tokyo", "Japan", "JST-9");
    _ = try l.request("Asia/Seoul");
}

test "a list of zones without memory" {
    try std.testing.checkAllAllocationFailures(std.testing.allocator, fillUntilFull, .{});
}

test addSystem {
    var l: ZoneList = .init(std.testing.allocator, std.testing.io);
    defer l.deinit();
    // Not all systems have them.
    if (!try l.addSystem()) return error.SkipZigTest;
    const n = l.places.items.len;
    try std.testing.expect(300 < n);
    for (l.places.items, 0..) |p, i| {
        try std.testing.expect(l.get(i) != null);
        try std.testing.expectEqual(i, l.indexOf(p.name).?);
        try std.testing.expectEqual(i, l.indexOf(l.textOf(i)).?);
    }
    // The same pointer, whatever comes later.
    const berlin = l.get(l.indexOf("Berlin").?).?;
    try std.testing.expectEqual(n, (try l.request("US/Eastern")).?);
    try std.testing.expectEqualStrings("US/Eastern", l.get(n).?.name);
    try std.testing.expectEqual(berlin, l.get(l.indexOf("Europe/Berlin").?).?);
    try std.testing.expect(try l.addSystem());
    try std.testing.expectEqual(n + 1, l.places.items.len);
}
