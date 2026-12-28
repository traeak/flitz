// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The help window and the terminal.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const press = helpers.press;
const single = helpers.single;
const shared = @import("shared.zig");
const dragTo = shared.dragTo;
const ansiWindow = shared.ansiWindow;
const helpWindow = shared.helpWindow;
const layout = flitz.layout;
const fixed = layout.fixed;
const expectText = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;

fn countPixels(a: *const flitz.AnsiWidget, color: flitz.Color, r: flitz.Rectangle) usize {
    var n: usize = 0;
    const v = r.intersect(a.picture.bounds());
    var y = v.y;
    while (y < v.bottom()) : (y += 1) for (@as(usize, @intCast(v.x))..@intCast(v.right())) |x| {
        if (a.picture.at(@intCast(x), @intCast(y)) == color.pixel()) n += 1;
    };
    return n;
}

test "text for a terminal in pieces looks as in one" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const a = try ansiWindow(300, 120);
    defer window.destroy();
    const other_window, const b = try ansiWindow(300, 120);
    defer other_window.destroy();
    const text = "plain \x1b[1;31mbold\x1b[0m \x1b[4mline\x1b[24m\x1b[3m slanted\x1b[m\ttab\r\n\u{e9}\u{20ac} \xe9 \xe2\x82x" ++
        "\x1b]0;a title\x07\x1b[38;5;208;48;2;1;2;3mmany\x1b[7m colors\x1b[0m\x1b[?25l\x1b(B\n" ++
        "100%\r50%\x1b[18 Cbig\x1b[0 C\x1b[2;5H*\x1b[K\x1b[s\x1b[5;1Hlast\x1b[u+" ++
        "\n1\n2\n3\n4 a line that is so long that it has to go on in the next one, and once more";
    try a.print(text);
    for (text) |byte| try b.print(&.{byte});
    try expectEqualSlices(u32, a.picture.pixels, b.picture.pixels);
    try expectEqual(a.x, b.x);
    try expectEqual(a.y, b.y);
    // Any bytes are harmless.
    var prng: std.Random.DefaultPrng = .init(3);
    const random = prng.random();
    const usual = "\x1b\x1b[[;;0123456789mKJHABCDGTsu \n\r\t\x0c\x08\xe2\x82\xf0Cab";
    for (0..60) |_| {
        var bytes: [400]u8 = undefined;
        for (&bytes) |*c| c.* = if (random.uintLessThan(u8, 8) == 0) random.int(u8) else usual[random.uintLessThan(usize, usual.len)];
        try a.print(&bytes);
        try expect(0 <= a.x and 0 <= a.y and a.y < 200);
    }
}

test "colors, places and scrolling in a terminal" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const a = try ansiWindow(300, 120);
    defer window.destroy();
    const all = a.picture.bounds();
    const line = try a.lineHeight();
    try a.print("\x1b[41m  ");
    const wide = a.x;
    const red = countPixels(a, flitz.AnsiWidget.palette[1], all);
    try expectEqual(@as(usize, @intFromFloat(@round(wide) - 2)) * @as(usize, @intCast(line)), red);
    // A line end of both kinds keeps the line.
    try a.print("\x1b[0m\r\nx");
    try expectEqual(red, countPixels(a, flitz.AnsiWidget.palette[1], all));
    // Writing over it does not.
    try a.print("\x1b[A\r.");
    try expectEqual(0, countPixels(a, flitz.AnsiWidget.palette[1], all));
    // Scrolls by whole lines, and the last one can always be seen.
    try a.clear();
    try a.print("\x1b[44m \x1b[0m");
    const rows: usize = @intCast(@divTrunc(a.widget.rect.h, line));
    for (0..rows - 2) |_| try a.print("\n");
    const blue = flitz.AnsiWidget.palette[4];
    try expect(0 < countPixels(a, blue, .init(0, 2, 300, line)));
    for (0..2) |_| try a.print("\n");
    try expectEqual(0, countPixels(a, blue, .init(0, 2, 300, line)));
    // It keeps what no longer fits.
    try a.clear();
    try a.print("\x1b[5;30H\x1b[45m \x1b[0m");
    const magenta = flitz.AnsiWidget.palette[5];
    const n = countPixels(a, magenta, all);
    try expect(0 < n);
    window.widget().resize(.init(0, 0, 100, 60));
    try app.check();
    window.widget().resize(.init(0, 0, 400, 200));
    try app.check();
    try expectEqual(n, countPixels(a, magenta, a.picture.bounds()));
    // The rest of a larger one is empty, not black.
    try expectEqual(0, countPixels(a, .black, .init(300, 0, 90, 190)));
    // Drawing on it.
    var c = try a.canvas();
    c.color = .rgb(1, 2, 3);
    c.fillRect(.init(10, 10, 20, 20));
    c.deinit();
    a.widget.redraw();
    try app.check();
    try expectEqual(0x010203, window.surface.at(20, 20));
}

test "a terminal without a size is as large as it wants to be" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const a: *flitz.AnsiWidget = try .create(&window.group, .{}, "");
    a.columns = 20;
    a.rows = 3;
    try a.print("0123456789012345678\x1b[42m \x1b[0m");
    try window.group.setLayout(fixed(a).layout, .{});
    try window.show();
    try app.check();
    try expectEqual(2, a.y);
    try expect(0 < countPixels(a, flitz.AnsiWidget.palette[2], a.picture.bounds()));
    try expectEqual((try a.widget.measure()).h, a.widget.rect.h);
}

/// In the window.
fn placeOfText(v: *const flitz.HelpView, text: []const u8) !struct { i32, i32 } {
    const at = std.mem.indexOf(u8, v.document.text, text) orelse return error.TestUnexpectedResult;
    for (v.lines.items) |l| for (v.pieces.items[l.first..l.last]) |p| if (p.start <= at and at < p.end) {
        return .{ @as(i32, @intFromFloat(p.x + 2)) + v.area.view.x + 6 - v.area.x, l.y + 5 + v.area.view.y + 6 - v.area.y };
    };
    return error.TestUnexpectedResult;
}

fn checkPage(v: *const flitz.HelpView) !void {
    var y: i32 = 0;
    var at: usize = 0;
    for (v.lines.items) |l| {
        try expect(0 < l.h and 0 <= l.y and l.y + l.h <= v.size.h);
        // In the order of the text, so that places can be found.
        try expect(at <= l.start);
        at = l.start;
        y = @max(y, l.y);
    }
    try expect(y <= v.size.h);
}

test "pages of the FLTK documentation, whole and cut off" {
    const io = testing.io;
    // Only if the C++ version is next to this one.
    var directory = std.Io.Dir.cwd().openDir(io, "../fltk-2.0/documentation", .{ .iterate = true }) catch return error.SkipZigTest;
    defer directory.close(io);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const v = try helpWindow(&s, 400, 300);
    defer window.destroy();
    var prng: std.Random.DefaultPrng = .init(4);
    const random = prng.random();
    var it = directory.iterate();
    var count: usize = 0;
    while (try it.next(io)) |entry| {
        if (!std.mem.endsWith(u8, entry.name, ".html")) continue;
        count += 1;
        const source = try directory.readFileAlloc(io, entry.name, testing.allocator, .unlimited);
        defer testing.allocator.free(source);
        for ([_]i32{ 400, 150, 900 }, 0..) |wide, i| {
            window.widget().resize(.init(0, 0, wide, 300));
            if (i == 0) try v.setText(source);
            try app.check();
            try checkPage(v);
            v.area.scrollTo(0, 1 << 20);
            try app.check();
        }
        for (0..4) |_| {
            try v.setText(source[0..random.uintLessThan(usize, source.len + 1)]);
            try app.check();
            try checkPage(v);
        }
    }
    try expect(5 < count);
}

test "random tags and widths in a help view" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    var prng: std.Random.DefaultPrng = .init(8);
    const random = prng.random();
    const parts = [_][]const u8{
        "<table border=2 width=90%>", "<table>", "</table>",   "<tr>", "<tr bgcolor=red>", "<td colspan=3>", "<td width=50>",                       "<th bgcolor=blue>", "<ul>",                    "</ul>", "<ol>", "<li>",              "<p align=right>", "<b>",  "</b>",
        "<pre>",                      "</pre>",  "<a href=x>", "</a>", "some words here",  " ",              "averyveryverylongwordthatdoesnotfit", "<img src=a>",       "<img src=\"\" alt=\"\">", "<hr>",  "<br>", "<h1 align=center>", "</h1>",           "<dd>", "<font size=7>",
    };
    for (0..400) |_| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(testing.allocator);
        for (0..random.uintLessThan(usize, 40)) |_| try source.appendSlice(testing.allocator, parts[random.uintLessThan(usize, parts.len)]);
        window.widget().resize(.init(0, 0, random.intRangeAtMost(i32, 1, 500), random.intRangeAtMost(i32, 1, 300)));
        try v.setText(source.items);
        try app.check();
        try checkPage(v);
        _ = v.find("words", 0);
        try v.group.widget.setStyle(.text_size, @floatFromInt(random.intRangeAtMost(u32, 5, 30)));
        v.group.widget.relayout();
        try app.check();
        try checkPage(v);
    }
}

test "lines, tables and places in a help view" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    // What fits needs no bars, and an image that cannot be read is no problem.
    try v.setText("<table border=1 width=100%><tr><td>one<td align=right>two</table><p align=right>right</p>");
    try app.check();
    try expect(!v.area.horizontal_bar.slider.widget.visible() and !v.area.vertical_bar.slider.widget.visible());
    const one = try placeOfText(v, "one");
    const two = try placeOfText(v, "two");
    try expectEqual(one[1], two[1]);
    try expect(200 < two[0]);
    // A word is only divided from the next at a space, whatever it looks like.
    try v.setText("aaaa bbbb cccc dddd eeee ffff gggg hhhh iiii jjjj <b>kk</b>k<i>k</i> llll mmmm nnnn");
    try app.check();
    try expect(1 < v.lines.items.len);
    for (v.lines.items) |l| try expect(l.start == 0 or v.document.text[l.start - 1] == ' ');
    for (v.pieces.items) |p| try expect(p.x + p.w <= @as(f32, @floatFromInt(v.area.view.w - 12)) or v.document.text[p.start] == ' ');

    // The place at the top stays when the window gets another size.
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(testing.allocator);
    for (0..100) |i| try source.print(testing.allocator, "<p id=p{d}>Number {d} and some more words that need several lines", .{ i, i });
    try v.setText(source.items);
    try app.check();
    try expect(v.showTarget("p50"));
    try app.check();
    const at = v.position();
    try expect(std.mem.startsWith(u8, v.document.text[at..], "Number 50 "));
    for ([_]i32{ 200, 500 }) |wide| {
        window.widget().resize(.init(0, 0, wide, 200));
        try app.check();
        try expect(std.mem.startsWith(u8, v.document.text[v.position()..], "Number 50 "));
    }
    const end = v.find("NUMBER 7", 0).?;
    try app.check();
    const seven = try placeOfText(v, "Number 7");
    try expect(0 < seven[1] and seven[1] < 200);
    try expect(std.mem.startsWith(u8, v.document.text[v.find("number 7", end).? - 1 ..], "70 "));
    try expectEqual(null, v.find("nothing", 0));
    try press(&s, window, .home, "");
    try expectEqual(0, v.position());
    try expectEqual(0, shared.calls);
}

var follow_what: enum { file, nothing, other_page, destroyed } = .file;
var followed: [200]u8 = undefined;
var followed_len: usize = 0;
fn followLink(v: *flitz.HelpView, name: []const u8, _: ?*anyopaque) ?[]const u8 {
    followed_len = name.len;
    @memcpy(followed[0..name.len], name);
    switch (follow_what) {
        .file => return name,
        .nothing => {},
        .other_page => v.setText("other") catch {},
        .destroyed => v.group.widget.destroy(),
    }
    return null;
}

test "links in a help view, and going back" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    try tmp.dir.createDir(io, "sub", .default_dir);
    var long: std.ArrayList(u8) = .empty;
    defer long.deinit(testing.allocator);
    try long.appendSlice(testing.allocator, "<title>First &amp; page</title><a href='#end'>down</a> <a href='sub/b%20c.html#there'>other</a> <a href='http://example.com/'>far</a>");
    for (0..60) |_| try long.appendSlice(testing.allocator, "<p>text");
    try long.appendSlice(testing.allocator, "<p><a name=end>end</a> <a href='sub/b%20c.html'>again</a><p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x<p>x");
    try tmp.dir.writeFile(io, .{ .sub_path = "a.html", .data = long.items });
    try tmp.dir.writeFile(io, .{ .sub_path = "sub/b c.html", .data = "<p>second <a href=../a.html>back</a><p id=there>there" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const first = try std.fs.path.join(testing.allocator, &.{ root, "a.html" });
    defer testing.allocator.free(first);

    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    v.follow = .{ .function = followLink };
    follow_what = .file;
    try v.load(first);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectText("First & page", v.title());
    const click = struct {
        fn click(setup: *Setup, w: *flitz.Window, view: *const flitz.HelpView, text: []const u8) !void {
            const p = try placeOfText(view, text);
            try single(setup, w, p[0], p[1], .{});
        }
    }.click;
    try click(&s, window, v, "down");
    try expectEqual(2, shared.calls);
    try expect(std.mem.startsWith(u8, v.document.text[v.position()..], "end"));
    try expectEqual(0, v.previous_position);
    // Pressed on a link but released elsewhere.
    const link = try placeOfText(v, "again");
    try dragTo(&s, window, link[0], link[1], link[0], link[1] + 60);
    try expectEqual(2, shared.calls);
    try click(&s, window, v, "again");
    try expect(std.mem.startsWith(u8, v.document.text, "second"));
    try expect(std.mem.endsWith(u8, followed[0..followed_len], "sub/b%20c.html"));
    try click(&s, window, v, "back");
    try expectText("First & page", v.title());
    // What cannot be shown says so.
    try click(&s, window, v, "far");
    try expect(std.mem.indexOf(u8, v.document.text, "http://example.com/") != null);
    try expectText("Error", v.title());
    try v.load("no <b>file");
    try expect(std.mem.indexOf(u8, v.document.text, "no <b>file") != null);

    try v.load(first);
    try app.check();
    shared.calls = 0;
    follow_what = .nothing;
    try click(&s, window, v, "other");
    try expectText("First & page", v.title());
    follow_what = .other_page;
    try click(&s, window, v, "other");
    try expectText("other\n", v.document.text);
    try expectEqual(0, shared.calls);
    follow_what = .file;
    try v.load(first);
    try app.check();
    follow_what = .destroyed;
    try click(&s, window, v, "other");
    try expectEqual(0, window.group.children.items.len);

    // The same in a dialog.
    follow_what = .file;
    const d: *flitz.HelpDialog = try .create();
    defer d.destroy();
    d.view.rows = 8;
    try d.load(first);
    try d.show();
    try app.check();
    try expectText("First & page", d.window.widget().label);
    try expect(!d.back.widget.reallyActive() and !d.forward.widget.reallyActive());
    const inside = struct {
        fn follow(setup: *Setup, dialog: *flitz.HelpDialog, text: []const u8) !void {
            const p = try placeOfText(dialog.view, text);
            const r = dialog.view.group.widget.rect;
            try single(setup, dialog.window, p[0] + r.x, p[1] + r.y, .{});
        }
        fn push(setup: *Setup, dialog: *flitz.HelpDialog, b: *flitz.Button) !void {
            try setup.headless.click(dialog.window, b.widget.rect.x + 5, b.widget.rect.y + 5);
            try app.check();
        }
    };
    try inside.follow(&s, d, "down");
    const at_end = d.view.position();
    try inside.follow(&s, d, "again");
    try expectEqual(3, d.visits.items.len);
    try inside.push(&s, d, d.back);
    try expectEqual(at_end, d.view.position());
    try inside.push(&s, d, d.larger);
    try expectEqual(at_end, d.view.position());
    try inside.push(&s, d, d.back);
    try expectEqual(0, d.view.position());
    try expect(!d.back.widget.reallyActive() and d.forward.widget.reallyActive());
    try inside.push(&s, d, d.forward);
    try inside.push(&s, d, d.forward);
    try expect(std.mem.startsWith(u8, d.view.document.text, "second"));
    try inside.push(&s, d, d.back);
    // Another way from here.
    try inside.follow(&s, d, "again");
    try expectEqual(3, d.visits.items.len);
    try d.field.setText("THERE");
    d.field.widget.doCallback();
    try expect(0 < d.found_end);
    // With a page of its own one can also go back to that.
    try d.setText("<title>Own</title><a href=\"nofile.html\">go</a>");
    try app.check();
    try inside.follow(&s, d, "go");
    try expectText("Error", d.window.widget().label);
    try inside.push(&s, d, d.back);
    try expectText("Own", d.window.widget().label);
    try expectEqual(2, d.visits.items.len);
}

test "images in a help view" {
    const io = testing.io;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var picture: flitz.Surface = .{};
    defer picture.deinit(testing.allocator);
    try picture.resize(testing.allocator, 30, 50);
    @memset(picture.pixels, 0x12ab34);
    const bytes = try flitz.png.encode(testing.allocator, &picture);
    defer testing.allocator.free(bytes);
    try tmp.dir.createDir(io, "images", .default_dir);
    try tmp.dir.writeFile(io, .{ .sub_path = "images/a b.png", .data = bytes });
    try tmp.dir.writeFile(io, .{ .sub_path = "page.html", .data = "<p>text<p>x <a href='#end'><img src='images/a%20b.png' alt=no></a> y<p><a name=end>end</a>" });
    const root = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator);
    defer testing.allocator.free(root);
    const name = try std.fs.path.join(testing.allocator, &.{ root, "page.html" });
    defer testing.allocator.free(name);
    const window, const v = try helpWindow(&s, 300, 200);
    defer window.destroy();
    try v.load(name);
    try app.check();
    shared.calls = 0;
    const line = v.lines.items[1];
    try expect(50 <= line.h);
    const piece = for (v.pieces.items[line.first..line.last]) |p| {
        if (v.document.runs[p.run].image != null) break p;
    } else return error.TestUnexpectedResult;
    try expectEqual(30, piece.w);
    // It stands on the baseline.
    const x = v.area.view.x + 6 + @as(i32, @intFromFloat(@round(piece.x)));
    const y = v.area.view.y + 6 + line.baseline - 50;
    for ([_][2]i32{ .{ 0, 0 }, .{ 29, 49 } }) |p| try expectEqual(0x12ab34, window.surface.at(@intCast(x + p[0]), @intCast(y + p[1])));
    for ([_][2]i32{ .{ -1, 5 }, .{ 30, 5 }, .{ 5, -1 } }) |p| try expect(window.surface.at(@intCast(x + p[0]), @intCast(y + p[1])) != 0x12ab34);
    try single(&s, window, x + 5, y + 5, .{});
    try expectEqual(1, shared.calls);
}

test "large text in a terminal is not written over" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window, const a = try ansiWindow(300, 200);
    defer window.destroy();
    const small = try a.lineHeight();
    try a.print("\x1b[31m\x1b[40 Cgyp\x1b[0m");
    const red = flitz.AnsiWidget.palette[1];
    const before = countPixels(a, red, a.picture.bounds());
    try expect(0 < before);
    const top = a.y;
    try a.print("\nsmall text here");
    try expect(2 * small < a.y - top);
    try expectEqual(before, countPixels(a, red, a.picture.bounds()));
    // The next one is as high as usual.
    const second = a.y;
    try a.print("\nx");
    try expectEqual(small, a.y - second);
}
