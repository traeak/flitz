// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Themes.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const flatPatch = helpers.flatPatch;
const shared = @import("shared.zig");
const checkEveryWidget = shared.checkEveryWidget;
const layout = flitz.layout;
const fixed = layout.fixed;

/// All that a theme can change.
fn stylesNow(out: *[flitz.Theme.styles.len]flitz.Style) @TypeOf(.{ flitz.Popup.box, flitz.Color.gray75.pixel(), flitz.Style.draw_boxes_inactive }) {
    for (flitz.Theme.styles, out) |s, *o| o.* = s.style.*;
    return .{ flitz.Popup.box, flitz.Color.gray75.pixel(), flitz.Style.draw_boxes_inactive };
}

const theme_text =
    \\# A comment.
    \\background = #406080
    \\fade_inactive = no
    \\
    \\[default]
    \\button_box = button.png
    \\box = field.PNG
    \\text_size = 15
    \\label_font = helvetica_bold
    \\highlight_color = none
    \\[Button.check]
    \\button_box = thin_up
    \\  [ Group ]
    \\box=none
    \\color = gray75
    \\[default]
    \\leading = -1
    \\label_type = engraved
    \\[Popup]
    \\box = button.png
    \\
;

test "a theme changes widgets that are there, and can be taken away again" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const normal = try flatPatch(gpa, 9, .{ 10, 200, 30 });
    defer gpa.free(normal);
    const pushed = try flatPatch(gpa, 9, .{ 200, 10, 30 });
    defer gpa.free(pushed);
    const files = [_]flitz.Theme.File{ .{ .name = "button.png", .bytes = normal }, .{ .name = "button-pushed.png", .bytes = pushed }, .{ .name = "field.PNG", .bytes = normal } };

    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const hidden: *flitz.Window = try .create(0, 0, "test");
    defer hidden.destroy();
    var buttons: [2]*flitz.Button = undefined;
    for ([_]*flitz.Window{ window, hidden }, &buttons) |w, *b| {
        b.* = try .create(&w.group, .{}, "Push");
        try w.group.setLayout(flitz.layout.column(&.{fixed(b.*)}), .{});
        try w.show();
    }
    hidden.hide();
    try app.check();
    var before: [flitz.Theme.styles.len]flitz.Style = undefined;
    const others = stylesNow(&before);
    const old_size = buttons[0].widget.rect;
    const first = try gpa.dupe(u32, window.surface.pixels);
    defer gpa.free(first);

    const theme: *flitz.Theme = try .parse(theme_text, &files, null);
    var is_there = true;
    defer if (is_there) theme.deinit();
    // Nothing has changed yet.
    var after: [flitz.Theme.styles.len]flitz.Style = undefined;
    try testing.expectEqual(others, stylesNow(&after));
    try testing.expectEqualSlices(flitz.Style, &before, &after);

    theme.apply();
    try expectEqual(theme, flitz.Theme.current.?);
    try app.check();
    const button = buttons[0];
    try expect(2 * 9 + 13 <= button.widget.rect.h);
    try expectEqual(0x0ac81e, window.surface.at(@intCast(button.widget.rect.x + 2), @intCast(button.widget.rect.y + 2)));
    _ = button.widget.setState(true);
    try app.check();
    try expectEqual(0xc80a1e, window.surface.at(@intCast(button.widget.rect.x + 2), @intCast(button.widget.rect.y + 2)));
    _ = button.widget.setState(false);
    // Sections that come twice are one.
    try expectEqual(15, flitz.Input.default_style.get(.text_size));
    try expectEqual(-1, flitz.Style.default.get(.leading));
    try expectEqual(.engraved, flitz.Style.default.get(.label_type));
    try expectEqual(&flitz.boxes.thin_up.symbol, flitz.Button.check_style.button_box.?);
    try expectEqual(&flitz.boxes.none.symbol, flitz.Group.default_style.box.?);
    try expectEqual(flitz.Style.default.button_box.?, flitz.Popup.box);
    try expectEqual(0x406080, flitz.Color.gray75.pixel());
    try expect(!flitz.Style.draw_boxes_inactive);
    // One that was not shown meanwhile.
    try hidden.show();
    try app.check();
    try expectEqual(button.widget.rect, buttons[1].widget.rect);

    // Another one takes its place, and leaves nothing of it.
    const other: *flitz.Theme = try .parse("[Input]\ncolor = #123456\n", &.{}, null);
    var other_is_there = true;
    defer if (other_is_there) other.deinit();
    other.apply();
    try expectEqual(&flitz.boxes.up.symbol, flitz.Popup.box);
    try expectEqual(12, flitz.Style.default.get(.text_size));
    theme.remove(); // It is not in use.
    try expectEqual(other, flitz.Theme.current.?);
    is_there = false;
    theme.deinit();
    other_is_there = false;
    other.deinit();
    try expectEqual(null, flitz.Theme.current);
    try testing.expectEqual(others, stylesNow(&after));
    try testing.expectEqualSlices(flitz.Style, &before, &after);
    // And it looks as before if the window has its old size.
    window.widget().resize(.init(0, 0, old_size.w + 2 * old_size.x, old_size.h + 2 * old_size.y));
    try app.check();
    try expectEqual(old_size, button.widget.rect);
    try testing.expectEqualSlices(u32, first, window.surface.pixels);
}

test "layout: every kind of widget gets the size it measures in a theme" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    try helpers.checkThemed(checkEveryWidget, flitz.Theme.styles);
}

/// Widgets with places of their own, that nothing but the theme makes to look for theirs again.
fn drawFixedWidgets(change: ?struct { theme: *flitz.Theme, stays: bool }) ![]u32 {
    const window: *flitz.Window = try .create(620, 420, "test");
    defer window.destroy();
    const g = &window.group;
    const inner: *flitz.Group = try .create(g, .init(0, 0, 620, 420), "");
    const list: *flitz.Browser = try .create(inner, .init(10, 10, 140, 120), "");
    for (0..12) |i| _ = try list.add(if (i % 2 == 0) "Even" else "Odd and longer than others");
    const text: *flitz.TextDisplay = try .createEditor(inner, .init(160, 10, 140, 120), "");
    text.showLineNumbers(true);
    try text.buffer.setText("some words to wrap\nand\nmore\nlines\nthan\nfit\nin\nhere\n");
    const table: *flitz.Table = try .create(inner, .init(310, 10, 140, 120), "");
    try table.setColumns(&.{ .{ .label = "One", .width = 50 }, .{ .label = "Two", .width = 90 } });
    const tabs: *flitz.TabGroup = try .create(inner, .init(460, 10, 150, 120));
    const card: *flitz.Group = try .create(&tabs.group, .{}, "Card");
    _ = try flitz.Button.create(card, .init(5, 5, 60, 25), "On it");
    const scroll: *flitz.ScrollGroup = try .create(inner, .init(10, 140, 140, 120), "");
    _ = try flitz.Button.create(scroll.content, .init(0, 0, 100, 300), "tall");
    const combo: *flitz.ComboBox = try .create(inner, .init(160, 140, 140, 30), "");
    try combo.add("One");
    const number: *flitz.ValueInput = try .create(inner, .init(160, 180, 140, 30), "");
    try number.setValue(12);
    const both: *flitz.ValueSlider = try .create(.horizontal, inner, .init(160, 220, 140, 30), "");
    both.slider.setValue(0.5);
    const notes: *flitz.Input = try .create(inner, .init(310, 140, 140, 120), "");
    notes.kind = .word_wrap;
    try notes.setText("Some words that take more than one line of this field.");
    const file: *flitz.FileInput = try .create(inner, .init(460, 140, 150, 45), "");
    try file.input.setText("/a/b/c.txt");
    const help: *flitz.HelpView = try .create(inner, .init(10, 270, 290, 140), "");
    try help.setText("<h1>Title</h1><p>Some words that have to be wrapped in here.<ul><li>One<li>Two</ul>");
    const terminal: *flitz.AnsiWidget = try .create(inner, .init(310, 270, 140, 140), "");
    try terminal.print("Some text\n");
    const ok: *flitz.Button = try .create(inner, .init(460, 270, 100, 30), "OK");
    try window.show();
    _ = ok.widget.takeFocus();
    try app.check();
    if (change) |c| {
        c.theme.apply();
        try app.check();
        if (!c.stays) {
            c.theme.remove();
            try app.check();
        }
    }
    // What has been printed stays as it is.
    const r = terminal.widget.rect;
    for (@intCast(r.y)..@intCast(r.bottom())) |y| @memset(window.surface.pixels[y * window.surface.width + @as(usize, @intCast(r.x)) ..][0..@intCast(r.w)], 0);
    return testing.allocator.dupe(u32, window.surface.pixels);
}

test "a theme reaches what is in widgets that keep their size" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const patch = try flatPatch(gpa, 7, .{ 200, 200, 200 });
    defer gpa.free(patch);
    const theme: *flitz.Theme = try .parse("[default]\ntext_size = 17\nlabel_size = 15\nleading = 5\nbox = a.png\n", &.{.{ .name = "a.png", .bytes = patch }}, null);
    defer theme.deinit();
    const plain = try drawFixedWidgets(null);
    defer gpa.free(plain);
    const back = try drawFixedWidgets(.{ .theme = theme, .stays = false });
    defer gpa.free(back);
    const changed = try drawFixedWidgets(.{ .theme = theme, .stays = true });
    defer gpa.free(changed);
    const made = try drawFixedWidgets(null);
    defer gpa.free(made);
    try expect(!std.mem.eql(u32, plain, made));
    try testing.expectEqualSlices(u32, made, changed);
    try testing.expectEqualSlices(u32, plain, back);
}

test "mistakes in themes" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    const patch = try flatPatch(gpa, 3, .{ 1, 2, 3 });
    defer gpa.free(patch);
    var tiny: flitz.Surface = .{};
    defer tiny.deinit(gpa);
    try tiny.resize(gpa, 2, 2);
    @memset(tiny.pixels, 0);
    const small = try flitz.png.encode(gpa, &tiny);
    defer gpa.free(small);
    const files = [_]flitz.Theme.File{
        .{ .name = "good.png", .bytes = patch },                           .{ .name = "junk.png", .bytes = "junk" },
        .{ .name = "small.png", .bytes = small },                          .{ .name = "half.png", .bytes = patch },
        .{ .name = "half-focus.png", .bytes = patch[0 .. patch.len / 2] },
    };
    var before: [flitz.Theme.styles.len]flitz.Style = undefined;
    const others = stylesNow(&before);
    const Case = struct { []const u8, []const u8 };
    for ([_]Case{
        .{ "[default", "theme.txt:1: there is no ] after [default" },
        .{ "\n[Buton]", "theme.txt:2: there are no widgets called Buton" },
        .{ "[]", "theme.txt:1: there are no widgets called " },
        .{ "what", "theme.txt:1: neither a [name] nor name = value: what" },
        .{ "= 3", "theme.txt:1: there is no  here" },
        .{ "color = red", "theme.txt:1: there is no color here" },
        .{ "[default]\r\ncolor =\r\n", "theme.txt:2: color has no value" },
        .{ "[default]\ncolor = reddish", "theme.txt:2: there is no color reddish" },
        .{ "[default]\nparent = red", "theme.txt:2: there is no parent here" },
        .{ "[default]\ntext_size = big", "theme.txt:2: not a number: big" },
        .{ "[default]\ntext_size = nan", "theme.txt:2: nan is not from 1 to 200" },
        .{ "[default]\ntext_font = nothing", "theme.txt:2: there is no font nothing" },
        .{ "[default]\nbox = upp", "theme.txt:2: neither a box nor a .png file: upp" },
        .{ "[default]\nbox = missing.png", "theme.txt:2: there is no file missing.png" },
        .{ "[default]\nbox = junk.png", "theme.txt:2: junk.png is not a PNG file that can be read" },
        .{ "[default]\nbox = small.png", "theme.txt:2: small.png has no border that tells its parts" },
        .{ "[default]\nbox = half.png", "theme.txt:2: half-focus.png is not a PNG file that can be read" },
        .{ "[default]\nbox = ../good.png", "theme.txt:2: the picture has to be next to theme.txt: ../good.png" },
        .{ "[default]\nbox = /good.png", "theme.txt:2: the picture has to be next to theme.txt: /good.png" },
        .{ "[Popup]\ncolor = red", "theme.txt:2: there is no color here" },
        .{ "density = 0", "theme.txt:1: 0 is not from 0.25 to 16" },
        .{ "fade_inactive = maybe", "theme.txt:1: neither yes nor no: maybe" },
    }) |case| {
        var problem: flitz.Theme.Problem = .{};
        try testing.expectError(error.InvalidTheme, flitz.Theme.parse(case[0], &files, &problem));
        var buffer: [300]u8 = undefined;
        try testing.expectEqualStrings(case[1], try std.fmt.bufPrint(&buffer, "{f}", .{problem}));
    }
    // More than there is room for.
    const long: [500]u8 = @splat('x');
    var problem: flitz.Theme.Problem = .{};
    try testing.expectError(error.InvalidTheme, flitz.Theme.parse(&long, &.{}, &problem));
    try expect(100 < problem.text().len);
    // Cut off anywhere, and without memory at any time.
    const good = [_]flitz.Theme.File{ .{ .name = "button.png", .bytes = patch }, .{ .name = "field.PNG", .bytes = patch } };
    for (0..theme_text.len) |n| if (flitz.Theme.parse(theme_text[0..n], &good, null)) |t| t.deinit() else |_| {};
    app.gpa = gpa;
    for (0..1000) |n| {
        var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = n });
        app.gpa = failing.allocator();
        defer app.gpa = gpa;
        const t = flitz.Theme.parse(theme_text, &good, null) catch |err| {
            try expectEqual(error.OutOfMemory, err);
            continue;
        };
        t.deinit();
        break;
    } else return error.TestUnexpectedResult;
    var after: [flitz.Theme.styles.len]flitz.Style = undefined;
    try testing.expectEqual(others, stylesNow(&after));
    try testing.expectEqualSlices(flitz.Style, &before, &after);
}

test "a theme in a directory" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const gpa = testing.allocator;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const patch = try flatPatch(gpa, 6, .{ 1, 2, 3 });
    defer gpa.free(patch);
    const path = ".zig-cache/tmp/" ++ tmp.sub_path;
    var problem: flitz.Theme.Problem = .{};
    try testing.expectError(error.InvalidTheme, flitz.Theme.load(path, &problem));
    try expect(std.mem.startsWith(u8, problem.text(), "there is no theme.txt in "));
    try testing.expectError(error.InvalidTheme, flitz.Theme.load(path ++ "/missing", &problem));
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "theme.txt", .data = "density = 2\n[default]\nbox = a.png\n" });
    try tmp.dir.writeFile(testing.io, .{ .sub_path = "a.png", .data = patch });
    const theme: *flitz.Theme = try .load(path, &problem);
    defer theme.deinit();
    theme.apply();
    // Two pixels for each unit.
    try expectEqual(3, flitz.Style.default.get(.box).insets.left);
}
