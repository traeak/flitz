// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Choosing and watching files, and preferences.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Answer = helpers.Answer;
const Setup = helpers.Setup;
const hold = helpers.hold;
const press = helpers.press;
const single = helpers.single;
const typeText = helpers.typeText;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const Fixture = shared.Fixture;
const chooserWindow = shared.chooserWindow;
const rowPlace = shared.rowPlace;
const clickRow = shared.clickRow;
const selectedRows = shared.selectedRows;
const carry = shared.carry;
const expectText = std.testing.expectEqualStrings;

fn expectRows(f: *const flitz.FileChooser, names: []const []const u8) !void {
    try expectEqual(names.len, f.rows.len);
    for (names, f.rows) |name, r| try expectText(name, r.entry.name);
}

test "choosing a file" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = x.path, .filters = &.{.{ .label = "Text", .pattern = "*.txt" }}, .filter = 1 });
    defer window.destroy();
    const accept = &f.accept_button.widget;
    try expectRows(f, &.{ "other", "sub", "a2.txt", "a10.txt", "b & @c.zig", "x\u{f6}2", "x\u{fc}1" });
    try expectText(x.path, f.directory);
    try expect(accept.flags.inactive);
    // It is all there, and nothing is wider than the window.
    const size = try window.widget().measure();
    try expectEqual(size.w, window.widget().rect.w);

    try clickRow(&s, window, f, 2, .{});
    try expectText("a2.txt", f.name.text());
    try expect(!accept.flags.inactive);
    app.wait(0.2) catch unreachable;
    try expectEqual(3000, f.preview.text.len);
    try expectText("3.0 kB", f.preview.info);
    try press(&s, window, .enter, "");
    try expectEqual(1, shared.calls);
    try expectEqual(.accepted, f.outcome);
    const chosen = try std.fs.path.join(testing.allocator, &.{ x.path, "a2.txt" });
    defer testing.allocator.free(chosen);
    try expectText(chosen, f.paths[0]);

    // Sorting, which keeps the current one.
    const header = &f.list.header(1).?.widget;
    f.list.chosen_column = 1;
    f.list.reason = .column;
    f.list.group.widget.doCallback();
    try expectText("a2.txt", f.rows[6].entry.name);
    try expectEqual(6, f.list.current.?.path()[0]);
    try expect(std.mem.endsWith(u8, header.label, "@2>"));
    f.list.group.widget.doCallback();
    try expectText("a2.txt", f.rows[2].entry.name);
    f.list.chosen_column = 2;
    f.list.group.widget.doCallback();
    f.list.chosen_column = 0;
    f.list.group.widget.doCallback();
    try expectText("other", f.rows[0].entry.name);
    try app.check();

    // The filter, hidden files, and a pattern.
    f.filter_menu.setValue(0);
    f.filter_menu.widget().doCallback();
    try expectRows(f, &.{ "other", "sub", "a2.txt", "a10.txt" });
    _ = f.show_hidden.widget.setState(true);
    f.show_hidden.widget.doCallback();
    try expectRows(f, &.{ ".hidden", "other", "sub", "a2.txt", "a10.txt" });
    try f.name.setText("*.zig");
    accept.doCallback();
    try expectRows(f, &.{ ".hidden", "other", "sub", "b & @c.zig" });
    try expectText("", f.name.text());
    f.filter_menu.setValue(1);
    f.filter_menu.widget().doCallback();
    try expectEqual(9, f.rows.len);
    try expectEqual(1, shared.calls);
}

test "going to other directories" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    // A double click.
    try clickRow(&s, window, f, 1, .{});
    try expectText("sub", f.name.text());
    const at_x, const at_y = rowPlace(f, 1);
    for ([_]bool{ true, false }) |down|
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = at_x, .y = at_y }, .button = .left, .down = down, .time_ms = 0 } });
    try app.check();
    try expectRows(f, &.{ "deep", "in.txt" });
    try expectText("", f.name.text());
    // The bar with the path, second from the end.
    const parts = f.path_bar.parts;
    const part = parts[parts.len - 2];
    const bar = f.path_bar.widget.rect;
    try single(&s, window, f.group.widget.rect.x + bar.x + part.x + 4, f.group.widget.rect.y + bar.y + 8, .{});
    try expectText(x.path, f.directory);
    // Letters are no shortcuts here, wherever the focus is.
    const list = f.place_list.group.widget;
    _ = f.place_list.group.widget.takeFocus();
    try expect(list.parent != null and !f.name.widget.isFocused());
    try typeText(&s, window, "c");
    try expectText("c", f.name.text());
    try expect(f.name.widget.isFocused());
    try expectEqual(0, shared.calls);
    try f.name.setText("");
    // A new directory.
    var named: Answer = .{ .s = &s, .text = "made", .key = .enter };
    try named.later();
    f.new_directory.widget.doCallback();
    try expect(std.mem.endsWith(u8, f.directory, "made"));
    // access() of Wine does not know what is in an open directory.
    try expectEqual(.directory, (try x.tmp.dir.statFile(testing.io, "made", .{})).kind);
    try f.go("..");
    try x.tmp.dir.deleteDir(testing.io, "made");
    f.reload();
    // Typed, with completion: only one begins with "s".
    _ = f.name.widget.takeFocus();
    try typeText(&s, window, "s");
    try expectText("sub", f.name.text());
    try expectText("ub", f.name.selected());
    // That can be deleted.
    try press(&s, window, .backspace, "");
    try expectText("s", f.name.text());
    try typeText(&s, window, "u");
    try expectText("sub", f.name.text());
    try press(&s, window, .end, "");
    try press(&s, window, .none, "/");
    try expect(std.mem.endsWith(u8, f.directory, "sub"));
    try expectText("", f.name.text());
    try typeText(&s, window, "../");
    try expectText(x.path, f.directory);
    // Not in the middle of a character, and not when deleting.
    try typeText(&s, window, "x");
    try expectText("x", f.name.text());
    try typeText(&s, window, "y");
    try press(&s, window, .backspace, "");
    try typeText(&s, window, "zz");
    try expectText("xzz", f.name.text());
    // Nothing like that, so there is a message.
    var a: Answer = .{ .s = &s, .key = .enter };
    try a.later();
    f.accept_button.widget.doCallback();
    try expect(0 < a.seen.w);
    try expectEqual(0, shared.calls);
    try expectText(x.path, f.directory);
    // Typing in the list, and the keys for the name and for going up.
    try clickRow(&s, window, f, 2, .{});
    try expect(!f.name.widget.isFocused());
    try hold(&s, window, @fromBackingInt('n'), .{ .alt = true });
    try expect(f.name.widget.isFocused());
    try expectText("a2.txt", f.name.selected());
    try clickRow(&s, window, f, 2, .{});
    try typeText(&s, window, "p");
    try expect(f.show_preview.value());
    try expectText("p", f.name.text());
    try f.go("sub/deep");
    try hold(&s, window, .up, .{ .alt = true });
    try expect(std.mem.endsWith(u8, f.directory, "sub"));
    try hold(&s, window, .up, .{ .alt = true });
    try expectText(x.path, f.directory);
    // One that is gone, and one that is too narrow to show.
    try x.tmp.dir.deleteTree(testing.io, "other");
    try clickRow(&s, window, f, 0, .{});
    try a.later();
    try f.name.setText("other/");
    f.accept_button.widget.doCallback();
    try expectText(x.path, f.directory);
    window.widget().resize(.init(0, 0, 60, 60));
    try app.check();
}

test "several files, directories and saving" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const Chooser = flitz.FileChooser;
    {
        const window, const f = try chooserWindow(&s, .{ .kind = .open_many, .directory = x.path });
        defer window.destroy();
        try clickRow(&s, window, f, 1, .{});
        try clickRow(&s, window, f, 3, .{ .shift = true });
        try expectText("", f.name.text());
        try expectText("&Open (2)", f.accept_button.widget.label);
        try expect((try f.accept_button.widget.vtable.measure(&f.accept_button.widget)).w <= f.accept_button.widget.rect.w);
        f.accept_button.widget.doCallback();
        try expectEqual(2, f.paths.len);
        try expect(std.mem.endsWith(u8, f.paths[1], "a10.txt"));
        try clickRow(&s, window, f, 4, .{});
        try expectText("b & @c.zig", f.name.text());
        try expectText("&Open", f.accept_button.widget.label);
        // Typing something else deselects them.
        try f.name.setText("q");
        f.name.widget.doCallback();
        try expectEqual(0, selectedRows(f));
    }
    {
        const window, const f = try chooserWindow(&s, .{ .kind = .directory, .directory = x.path });
        defer window.destroy();
        try expectRows(f, &.{ "other", "sub" });
        f.accept_button.widget.doCallback();
        try expectText(x.path, f.paths[0]);
        try clickRow(&s, window, f, 1, .{});
        f.accept_button.widget.doCallback();
        try expect(std.mem.endsWith(u8, f.paths[0], "sub"));
    }
    {
        const window, const f = try chooserWindow(&s, .{ .kind = .save, .directory = x.path, .name = "new.tar" });
        defer window.destroy();
        try expectText("new", f.name.selected());
        // Going elsewhere keeps the name, and it is not completed.
        try f.go("sub");
        try expectText("new.tar", f.name.text());
        f.accept_button.widget.doCallback();
        try expect(std.mem.endsWith(u8, f.paths[0], "new.tar"));
        try expectEqual(1, shared.calls);
        _ = f.name.widget.takeFocus();
        f.name.select(100, 0);
        try typeText(&s, window, "i");
        try expectText("i", f.name.text());
        // Not without asking.
        try f.name.setText("in.txt");
        var a: Answer = .{ .s = &s, .key = .escape };
        try a.later();
        f.accept_button.widget.doCallback();
        try expectEqual(1, shared.calls);
        a.key = .enter;
        try a.later();
        f.accept_button.widget.doCallback();
        try expectEqual(2, shared.calls);
        // In a directory that does not exist.
        try f.name.setText("no/such");
        try a.later();
        f.accept_button.widget.doCallback();
        try expectEqual(2, shared.calls);
    }
    // The whole thing, beginning where the last one was.
    var a: Answer = .{ .s = &s, .text = "in.txt", .key = .enter };
    try a.later();
    const result = (try Chooser.ask("Open", .{})).?;
    defer result.deinit();
    try expect(std.mem.endsWith(u8, result.path(), "in.txt"));
    a = .{ .s = &s, .key = .escape };
    try a.later();
    try expectEqual(null, try Chooser.ask("Open", .{ .directory = "/no/such/directory" }));
    try expectEqual(0, app.windows.items.len);
}

test "places and pictures in the file chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const sub = try std.fs.path.join(testing.allocator, &.{ x.path, "sub" });
    defer testing.allocator.free(sub);
    flitz.FileChooser.places = &.{.{ .label = "My @work", .path = sub }};
    defer flitz.FileChooser.places = &.{};
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    const last: u32 = @intCast(f.place_list.items.children.items.len - 1);
    _ = try f.place_list.selectOnly(.init(&.{last}));
    f.place_list.group.widget.doCallback();
    try expectText(sub, f.directory);

    const bytes = try flitz.png.encode(testing.allocator, &window.surface);
    defer testing.allocator.free(bytes);
    try x.tmp.dir.writeFile(testing.io, .{ .sub_path = "p.png", .data = bytes });
    const picture = try std.fs.path.join(testing.allocator, &.{ x.path, "p.png" });
    defer testing.allocator.free(picture);
    try f.preview.setFile(picture);
    try expect(f.preview.picture.image() != null);
    try app.check();
    // Broken, or not a file.
    try x.tmp.dir.writeFile(testing.io, .{ .sub_path = "p.png", .data = bytes[0..200] });
    try f.preview.setFile(picture);
    try expectEqual(null, f.preview.picture.image());
    try f.preview.setFile(sub);
    try expectText("", f.preview.info);
    try app.check();
    // Files are taken everywhere, but what is in the preview is no way into a directory.
    var r = f.preview.widget.rect;
    var up = f.preview.widget.parentWidget();
    while (up) |w| : (up = w.parentWidget()) if (w.asWindow() == null) {
        r.x += w.rect.x;
        r.y += w.rect.y;
    };
    const before = try testing.allocator.dupe(u8, f.directory);
    defer testing.allocator.free(before);
    try f.preview.setFile(x.path);
    const at = [2]i32{ r.x + 20, r.y + 20 };
    try expect(app.dragOver(window, at[0], at[1], .files));
    app.dragLeave();
    try carry(&s, window, at, .{ at[0] + 30, at[1] + 30 }, .{});
    try expectText(before, f.directory);
    try f.preview.setFile(sub);
    _ = f.show_preview.widget.setState(false);
    f.show_preview.widget.doCallback();
    try app.check();
    try expect(!f.preview.widget.visible());
}

test "icons for kinds of files" {
    const I = flitz.FileIcon;
    try expectEqual(&I.picture, I.find("Photo.JPG", false));
    try expectEqual(&I.archive, I.find("a.tar.gz", false));
    try expectEqual(&I.sound, I.find("a.ogg", false));
    try expectEqual(&I.film, I.find("a.webm", false));
    try expectEqual(&I.page, I.find("png", false));
    try expectEqual(&I.folder, I.find("pictures.png", true));
    defer I.own = &.{};
    I.own = &.{ .{ .pattern = "*.png", .symbol = &I.film }, .{ .pattern = ".git", .symbol = &I.archive, .directory = true } };
    try expectEqual(&I.film, I.find("a.png", false));
    try expectEqual(&I.picture, I.find("a.gif", false));
    try expectEqual(&I.archive, I.find(".git", true));
    try expectEqual(&I.page, I.find(".git", false));
    try expectEqual(14, I.film.measure(.{ .w = 0, .h = 0 }).w);
}

test "preferences: what is saved comes back" {
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(base);
    const path = try std.fs.path.join(gpa, &.{ base, "new/dir/app.prefs" });
    defer gpa.free(path);
    const Mode = enum { slow, fast };
    var every: [256]u8 = undefined;
    for (&every, 0..) |*c, i| c.* = @intCast(i);
    const long = "a line that is so long that it has to be written in several pieces, \\ and \r\n with \xc3\xa4\xc3\xb6\xc3\xbc\x01\x7f in it, and more of it, and more of it, and even more of it, until the end";
    {
        var p: flitz.Preferences = try .openFile(gpa, io, path, "example.org", "app");
        defer p.deinit();
        try p.root.set("count", 42);
        try p.root.set("size", @as(f64, 0.1));
        try p.root.set("large", @as(f64, 1.5e300));
        try p.root.set("on", true);
        const inner = try p.root.group("tools/brush");
        try expect(inner == p.root.findGroup("tools").?.findGroup("brush").?);
        try inner.set("mode", Mode.fast);
        try inner.setText("text", long);
        try inner.setText("empty", "");
        try inner.setText("every", &every);
        try inner.setText("colon", ":a:b [c] +d");
        try inner.setData("data", &every);
        for ([_][]const u8{ "", "a:b", "a\nb", "+a", ";a", "[a" }) |bad| try testing.expectError(error.InvalidName, inner.setText(bad, "x"));
        for ([_][]const u8{ "", "a//b", "a]", "/a", "../a/" }) |bad| try testing.expectError(error.InvalidName, inner.group(bad));
        try expectEqual(0, inner.groups.items.len);
        try p.save();
        try expect(!p.root.changed);
        // Too long for FLTK 2, but only all together.
        const deep = try p.root.group(&@as([60]u8, @splat('a')));
        try testing.expectError(error.InvalidName, deep.group(&@as([65]u8, @splat('b'))));
        _ = try deep.group(&@as([64]u8, @splat('b')));
        try expect(p.root.removeGroup(deep.name));
        p.root.changed = false;
        // The same again is no change.
        try p.root.set("count", 42);
        try expect(!p.root.changed);
        const more = try p.dataDirectory(gpa);
        defer gpa.free(more);
        try expectText("app", std.fs.path.basename(more));
        try expectEqual(.directory, (try tmp.dir.statFile(io, "new/dir/app", .{})).kind);
    }
    {
        var p: flitz.Preferences = try .openFile(gpa, io, path, "example.org", "app");
        defer p.deinit();
        try expect(!p.root.changed);
        try expectEqual(42, p.root.get(i32, "count"));
        try expectEqual(42, p.root.get(u8, "count"));
        try expectEqual(0.1, p.root.get(f64, "size"));
        try expectEqual(1.5e300, p.root.get(f64, "large"));
        try expectEqual(true, p.root.get(bool, "on"));
        const inner = p.root.findGroup("tools/brush").?;
        try expectEqual(Mode.fast, inner.get(Mode, "mode"));
        try expectEqual(@as(?i32, null), inner.get(i32, "mode"));
        try expectEqual(@as(?i32, null), inner.get(i32, "no"));
        try expectText(long, inner.text("text").?);
        try expectText("", inner.text("empty").?);
        try testing.expectEqualSlices(u8, &every, inner.text("every").?);
        try expectText(":a:b [c] +d", inner.text("colon").?);
        const data = (try inner.data(gpa, "data")).?;
        defer gpa.free(data);
        try testing.expectEqualSlices(u8, &every, data);
        try expectEqual(@as(?[]u8, null), try inner.data(gpa, "text"));
        try expect(inner.remove("text") and !inner.remove("text"));
        try expect(p.root.removeGroup("tools") and !p.root.removeGroup("tools"));
        try expect(p.root.changed);
    }
    // It is not saved by itself.
    var p: flitz.Preferences = try .openFile(gpa, io, path, "example.org", "app");
    defer p.deinit();
    try expect(p.root.findGroup("tools/brush") != null);
}

test "preferences: files of FLTK 2, and broken ones" {
    const io = testing.io;
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const base = try tmp.dir.realPathFileAlloc(io, ".", gpa);
    defer gpa.free(base);
    const path = try std.fs.path.join(gpa, &.{ base, "a.prefs" });
    defer gpa.free(path);
    try tmp.dir.writeFile(io, .{ .sub_path = "a.prefs", .data = "; FLTK preferences file format 1.0\n; vendor: v\n; application: a\n" ++
        "\n[.]\n\n; a remark\nn:3\nname:M\\303\\274ller\\nx\\\\y\nlong:ab\\1\n+01cd\n+ef\nalone\n" ++
        "\n[./a/b]\n\nx: 7\r\n\n[./a]\n\ny:8\n[else]\nlost:1\n[./bad//name]\nlost:2\n[.]\nn:4\nend:\\" });
    var p: flitz.Preferences = try .openFile(gpa, io, path, "v", "a");
    defer p.deinit();
    try expectEqual(4, p.root.get(i32, "n"));
    try expectText("M\xc3\xbcller\nx\\y", p.root.text("name").?);
    try expectText("abAcdef", p.root.text("long").?);
    try expectText("", p.root.text("alone").?);
    try expectText("\\", p.root.text("end").?);
    try expectEqual(7, p.root.findGroup("a/b").?.get(i32, "x"));
    try expectEqual(8, p.root.findGroup("a").?.get(i32, "y"));
    try expect(p.root.text("lost") == null);
    // Remarks stay.
    try p.root.set("n", 5);
    const can_set = std.Io.File.Permissions.has_executable_bit;
    if (can_set) try tmp.dir.setFilePermissions(io, "a.prefs", .fromMode(0o600), .{});
    try p.save();
    if (can_set) try expectEqual(0o600, (try tmp.dir.statFile(io, "a.prefs", .{})).permissions.toMode() & 0o777);
    const now = try tmp.dir.readFileAlloc(io, "a.prefs", gpa, .unlimited);
    defer gpa.free(now);
    try expect(std.mem.indexOf(u8, now, "\n; a remark\nn:5\n") != null);
    var random: std.Random.DefaultPrng = .init(1);
    for (0..300) |_| {
        const noise = try gpa.dupe(u8, now);
        defer gpa.free(noise);
        for (0..8) |_| noise[random.random().uintLessThan(usize, noise.len)] = "[]:+;\\\n/.\x001"[random.random().uintLessThan(usize, 11)];
        try tmp.dir.writeFile(io, .{ .sub_path = "b.prefs", .data = noise });
        const other = try std.fs.path.join(gpa, &.{ base, "b.prefs" });
        defer gpa.free(other);
        var q: flitz.Preferences = try .openFile(gpa, io, other, "v", "a");
        q.deinit();
    }
}

test "watching files" {
    if (@import("builtin").os.tag == .windows or !@import("builtin").link_libc) return error.SkipZigTest;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var pipe: [2]std.c.fd_t = undefined;
    try expectEqual(0, std.c.pipe(&pipe));
    defer _ = std.c.close(pipe[0]);
    const Reader = struct {
        var got: [10]u8 = undefined;
        var length: usize = 0;
        var ended = false;
        var writes: usize = 0;
        fn read(file: std.c.fd_t, _: ?*anyopaque) void {
            const n = std.c.read(file, got[length..].ptr, 10 - length);
            if (0 < n) length += @intCast(n) else {
                ended = true;
                app.removeFile(file, .{ .read = true });
            }
        }
        fn write(file: std.c.fd_t, _: ?*anyopaque) void {
            writes += 1;
            app.removeFile(file, .{ .write = true });
        }
    };
    Reader.length = 0;
    Reader.ended = false;
    Reader.writes = 0;
    try app.addFile(pipe[0], .{ .read = true }, .{ .function = Reader.read });
    try app.addFile(pipe[1], .{ .write = true }, .{ .function = Reader.write });
    try app.wait(0.001);
    try app.wait(0.001);
    try expectEqual(1, Reader.writes);
    try expectEqual(0, Reader.length);
    try expectEqual(3, std.c.write(pipe[1], "abc", 3));
    try app.wait(null);
    try expectText("abc", Reader.got[0..Reader.length]);
    _ = std.c.close(pipe[1]);
    try app.wait(null);
    try expect(Reader.ended);
}

test "favorites in the file chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    const gpa = testing.allocator;
    const sub = try std.fs.path.join(gpa, &.{ x.path, "sub" });
    defer gpa.free(sub);
    const path = try std.fs.path.join(gpa, &.{ x.path, "f.prefs" });
    defer gpa.free(path);
    var prefs: flitz.Preferences = try .openFile(gpa, testing.io, path, "fltk.org", "filechooser");
    defer prefs.deinit();
    try prefs.root.setText("favorite00", "/no/such/place");
    try prefs.root.setText("favorite01", "relative");
    flitz.FileChooser.favorites = &prefs;
    defer flitz.FileChooser.favorites = null;
    {
        const window, const f = try chooserWindow(&s, .{ .directory = sub });
        defer window.destroy();
        const items = &f.place_list.items.children;
        const before = items.items.len;
        try expectEqual(f.fixed_places + 1, before);
        const check = f.favorite.?;
        try expect(!check.value());
        var x_at: i32 = 8;
        var y_at: i32 = 8;
        var w: *flitz.Widget = &check.widget;
        while (w.parent) |p| : (w = &p.widget) {
            x_at += w.rect.x;
            y_at += w.rect.y;
        }
        try s.headless.click(window, x_at, y_at);
        try app.check();
        try expect(check.value());
        try expectEqual(before + 1, items.items.len);
        try expectText(sub, prefs.root.text("favorite01").?);
        // It was saved.
        var other: flitz.Preferences = try .openFile(gpa, testing.io, path, "fltk.org", "filechooser");
        defer other.deinit();
        try expectText(sub, other.root.text("favorite01").?);
        try f.go(x.path);
        try expect(!check.value());
        try f.go(sub);
        try expect(check.value());
        try app.check();
    }
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    // Shows it, and takes it away.
    _ = try f.place_list.selectOnly(.init(&.{@intCast(f.place_list.items.children.items.len - 1)}));
    f.place_list.group.widget.doCallback();
    try expectText(sub, f.directory);
    try expect(f.favorite.?.value());
    _ = f.favorite.?.widget.setState(false);
    f.favorite.?.widget.doCallback();
    try expectEqual(f.fixed_places + 1, f.place_list.items.children.items.len);
    try expect(prefs.root.text("favorite01") == null);
    try expectText("/no/such/place", prefs.root.text("favorite00").?);
    try app.check();
}

const SystemDialogTest = struct {
    s: Setup,
    window: *flitz.Window,
    button: *flitz.Button,
    answer: ?flitz.platform.FileAnswer = null,
    /// What was asked, copied.
    question: ?flitz.platform.FileQuestion = null,
    seen: u32 = 0,

    fn run(data: ?*anyopaque) void {
        const t: *@This() = @ptrCast(@alignCast(data.?));
        t.seen += 1;
        t.question = t.s.headless.file_question.?.*;
        const a = t.answer orelse return app.exitModal();
        flitz.FileChooser.answer(a);
        // Only the first one counts.
        flitz.FileChooser.answer(.canceled);
    }
    fn ask(t: *@This(), options: flitz.FileChooser.Options, a: ?flitz.platform.FileAnswer) !?flitz.FileChooser.Result {
        t.answer = a;
        try app.addTimeout(0, .{ .function = run, .data = t });
        const result = try flitz.FileChooser.ask("Files", options);
        try expectEqual(null, t.s.headless.file_question);
        try expectEqual(null, app.modal());
        return result;
    }
};

test "the dialog of the system for files" {
    const Chooser = flitz.FileChooser;
    var t: SystemDialogTest = .{ .s = undefined, .window = undefined, .button = undefined };
    try t.s.start();
    defer flitz.deinit();
    t.window = try .create(200, 100, "test");
    defer t.window.destroy();
    _ = try flitz.Button.create(&t.window.group, .init(10, 10, 80, 25), "One");
    t.button = try .create(&t.window.group, .init(10, 40, 80, 25), "Two");
    t.button.widget.setCallback(countCall, null);
    try t.window.show();
    try t.s.headless.post(t.window, .focus_in);
    try app.check();
    app.setFocus(&t.button.widget);
    t.s.headless.has_file_dialog = true;
    Chooser.use_system = true;
    defer Chooser.use_system = false;

    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const here = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(here);
    const paths = [_][]const u8{ try std.fs.path.join(testing.allocator, &.{ here, "a.png" }), "/b.png" };
    defer testing.allocator.free(paths[0]);
    const filters = [_]Chooser.Filter{ .{ .label = "Pictures", .pattern = "*.{png,jpg}" }, .{ .label = "Zig", .pattern = "*.zig" } };

    const chosen = (try t.ask(.{ .kind = .open_many, .directory = here, .filters = &filters, .filter = 9 }, .{ .chosen = .{ .paths = &paths, .filter = 1 } })).?;
    defer chosen.deinit();
    try expectEqual(2, chosen.paths.len);
    try testing.expectEqualStrings(paths[0], chosen.path());
    try testing.expectEqualStrings("/b.png", chosen.paths[1]);
    try expectEqual(1, chosen.filter);
    try expectEqual(t.window.handle, t.question.?.parent);
    try expectEqual(2, t.question.?.filter);
    // The keyboard is back where it was.
    try expectEqual(&t.button.widget, app.focus());

    // Without a directory it begins where the last file was. A system that does not tell the filter has that of the start.
    const again = (try t.ask(.{ .filters = &filters }, .{ .chosen = .{ .paths = paths[0..1] } })).?;
    defer again.deinit();
    try expectEqual(0, again.filter);

    try expectEqual(null, try t.ask(.{ .kind = .save, .name = "dir/x.txt" }, .canceled));
    try expectEqual(null, try t.ask(.{}, .{ .chosen = .{ .paths = &.{} } }));
    // As when a timeout ends it.
    try expectEqual(null, try t.ask(.{}, null));
    try expectEqual(5, t.seen);
}

const AskedTest = struct {
    s: *Setup,
    window: *flitz.Window,
    wants: []const u8,
    kind: enum { question, input, second, own },
    fn run(data: ?*anyopaque) void {
        const t: *@This() = @ptrCast(@alignCast(data.?));
        t.look() catch |err| std.debug.panic("{}", .{err});
    }
    fn look(t: *@This()) !void {
        const Chooser = flitz.FileChooser;
        const q = t.s.headless.file_question.?;
        switch (t.kind) {
            .question => {
                try testing.expectEqualStrings(t.wants, q.directory);
                try testing.expectEqualStrings("x.txt", q.name);
                try testing.expectEqualStrings("Files", q.title);
                // All files alone are nothing to choose from.
                try expectEqual(0, q.filters.len);
                Chooser.answer(.canceled);
            },
            .input => {
                // The windows are drawn, but get nothing.
                try t.s.headless.click(t.window, 20, 50);
                try t.s.headless.post(t.window, .{ .key = .{ .key = .escape, .down = true } });
                try t.s.headless.post(t.window, .close);
                try app.check();
                try expectEqual(0, shared.calls);
                try expect(t.window.isShown());
                // Nor does the escape key end it.
                try expect(!app.exitingModal());
                try expect(app.modal() != null);
                Chooser.answer(.canceled);
            },
            .second => {
                // Another one meanwhile is that of flitz.
                try app.addTimeout(0, .{ .function = closeOwn });
                try expectEqual(null, try Chooser.ask("Second", .{}));
                try expectEqual(q, t.s.headless.file_question.?);
                Chooser.answer(.canceled);
            },
            .own => {
                try app.addTimeout(0, .{ .function = closeOwn });
                Chooser.answer(.failed);
            },
        }
    }
    fn closeOwn(_: ?*anyopaque) void {
        shared.calls += 1;
        const own = app.modal().?.topWindow().?;
        if (!own.isShown()) std.debug.panic("not the own chooser", .{});
        own.hide();
    }
};

test "while the system asks for files" {
    const Chooser = flitz.FileChooser;
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 100, "test");
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .init(10, 40, 80, 25), "Push");
    button.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    s.headless.has_file_dialog = true;
    Chooser.use_system = true;
    defer Chooser.use_system = false;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const here = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(here);

    shared.calls = 0;
    var t: AskedTest = .{ .s = &s, .window = window, .wants = here, .kind = .question };
    const callback: app.Callback = .{ .function = AskedTest.run, .data = &t };
    try app.addTimeout(0, callback);
    try expectEqual(null, try Chooser.ask("Files", .{ .kind = .save, .directory = here, .name = "dir/x.txt" }));
    // One that is not there is not passed on.
    const file = try std.fs.path.join(testing.allocator, &.{ here, "x.txt" });
    defer testing.allocator.free(file);
    const last = (try answerWith(file)).?;
    last.deinit();
    try app.addTimeout(0, callback);
    try expectEqual(null, try Chooser.ask("Files", .{ .kind = .save, .directory = "/not/there", .name = "x.txt" }));

    t.kind = .input;
    try app.addTimeout(0, callback);
    try expectEqual(null, try Chooser.ask("Files", .{}));
    try s.headless.click(window, 20, 50);
    try app.check();
    try expectEqual(1, shared.calls);

    // If it turns out that there is none the own chooser opens.
    for ([_]@TypeOf(t.kind){ .second, .own }) |kind| {
        shared.calls = 0;
        t.kind = kind;
        try app.addTimeout(0, callback);
        try expectEqual(null, try Chooser.ask("Files", .{}));
        try expectEqual(1, shared.calls);
    }
    shared.calls = 0;
    s.headless.has_file_dialog = false;
    try app.addTimeout(0, .{ .function = AskedTest.closeOwn });
    try expectEqual(null, try Chooser.ask("Files", .{}));
    try expectEqual(1, shared.calls);
}

var answer_path: []const u8 = "";
fn answerPath(_: ?*anyopaque) void {
    flitz.FileChooser.answer(.{ .chosen = .{ .paths = &.{answer_path} } });
}

fn answerWith(path: []const u8) !?flitz.FileChooser.Result {
    answer_path = path;
    try app.addTimeout(0, .{ .function = answerPath });
    return flitz.FileChooser.ask("Files", .{});
}

test "drives" {
    const all = @import("../files.zig").drives();
    if (@import("builtin").os.tag != .windows) return expectEqual(0, all);
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    // C: is always there.
    try expect(all & 4 != 0);
    var x: Fixture = try .init();
    defer x.deinit();
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    for (f.place_list.items.children.items) |w| {
        if (std.mem.eql(u8, w.label, "C:\\")) break;
    } else return error.TestUnexpectedResult;
}

test "a directory called ~" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    var x: Fixture = try .init();
    defer x.deinit();
    try x.tmp.dir.createDir(testing.io, "~", .default_dir);
    const window, const f = try chooserWindow(&s, .{ .directory = x.path });
    defer window.destroy();
    for (f.rows, 0..) |r, i| if (std.mem.eql(u8, r.entry.name, "~")) f.list.setCurrent(.init(&.{@intCast(i)}));
    f.list.reason = .activated;
    f.list.group.widget.doCallback();
    const wanted = try std.fs.path.join(testing.allocator, &.{ x.path, "~" });
    defer testing.allocator.free(wanted);
    try expectText(wanted, f.directory);
}
