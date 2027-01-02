// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Messages, and choosing colors and fonts.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Answer = helpers.Answer;
const Setup = helpers.Setup;
const press = helpers.press;
const single = helpers.single;
const typeText = helpers.typeText;
const shared = @import("shared.zig");
const countCall = shared.countCall;
const dragTo = shared.dragTo;
const FontDir = shared.FontDir;
const layout = flitz.layout;
const fixed = layout.fixed;
const grow = layout.grow;
const expectText = std.testing.expectEqualStrings;
const expectEqualSlices = std.testing.expectEqualSlices;

/// The least room between the buttons of the dialog and the edge of its window.
var edge: i32 = 0;
fn measureEdge(_: ?*anyopaque) void {
    const window = app.modal().?.topWindow().?;
    edge = 1000;
    leastEdge(&window.group.widget, 0, 0, window.group.widget.rect);
    window.hide();
}
fn leastEdge(w: *flitz.Widget, x: i32, y: i32, all: flitz.Rectangle) void {
    const g = w.asGroup() orelse return;
    for (g.children.items) |c| {
        const r = c.rect;
        const left = x + r.x;
        const top = y + r.y;
        if (c.asGroup() == null and !c.flags.invisible and 0 < r.w) edge = @min(edge, left, all.w - left - r.w, all.h - top - r.h);
        if (c.asGroup() != null and !c.flags.invisible) leastEdge(c, left, top, all);
    }
}

test "dialogs keep clear of round corners" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const old = app.backend.vtable;
    defer app.backend.vtable = old;
    var other = old.*;
    app.backend.vtable = &other;
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    const here = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator);
    defer testing.allocator.free(here);
    for ([_]i32{ 5, 12 }) |border| {
        other.window_border = border;
        try app.addTimeout(0, .{ .function = measureEdge });
        try expectEqual(null, try flitz.FileChooser.ask("Files", .{ .directory = here }));
        try expectEqual(border, edge);
        try app.addTimeout(0, .{ .function = measureEdge });
        try flitz.dialog.message("{s}", .{"Hello"});
        try expectEqual(@max(10, border), edge);
    }
}

test "messages and questions" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const dialog = flitz.dialog;
    const window: *flitz.Window = try .create(100, 100, "test");
    defer window.destroy();
    try window.show();
    try app.check();

    var a: Answer = .{ .s = &s, .key = .enter };
    try a.later();
    try dialog.alert("{d} & @more", .{3});
    try expectEqual(1, app.windows.items.len);
    const small = a.seen;
    try a.later();
    try dialog.message("{s}", .{"A long line that has to be broken because it does not fit at all. And some more of it, and more still, until it is enough."});
    try expect(small.w < a.seen.w and a.seen.w < 520);
    // So long that it scrolls.
    var long: [4000]u8 = @splat('x');
    for (0..long.len / 5) |i| long[5 * i] = ' ';
    try a.later();
    try dialog.message("{s}", .{long});
    try expect(a.seen.h < 520 and 400 < a.seen.h);

    try a.later();
    try expect(try dialog.ask("Yes?", .{}));
    a.key = .escape;
    try a.later();
    try expect(!try dialog.ask("Yes?", .{}));
    try a.later();
    try expectEqual(null, try dialog.choice("Which?", .{ .buttons = &.{ "A", "B", "C" }, .default = 1 }));
    a.key = .enter;
    try a.later();
    try expectEqual(1, try dialog.choice("Which?", .{ .buttons = &.{ "A", "B", "C" }, .default = 1 }));
    a = .{ .s = &s, .x = -20 };
    try a.later();
    try expectEqual(2, try dialog.choice("Which?", .{ .buttons = &.{ "A", "B", "C" }, .default = 1 }));

    // The old text is selected.
    a = .{ .s = &s, .text = "n", .key = .enter };
    try a.later();
    const text = (try dialog.input("Name:", "old")).?;
    defer testing.allocator.free(text);
    try expectEqualSlices(u8, "n", text);
    a = .{ .s = &s, .key = .escape };
    try a.later();
    try expectEqual(null, try dialog.password("Password:"));

    dialog.timeout = 0.01;
    defer dialog.timeout = null;
    try expectEqual(null, try dialog.choice("Nobody is here", .{ .buttons = &.{"A"} }));
    try expectEqual(1, app.windows.items.len);
}

test "color chooser" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(200, 155, "test");
    defer window.destroy();
    const k: *flitz.ColorChooser = try .create(&window.group, .sized(200, 155), "");
    k.group.widget.setCallback(countCall, null);
    try window.show();
    try app.check();
    shared.calls = 0;
    try expect(k.setColor(.rgb(10, 20, 30)) and !k.setColor(.rgb(10, 20, 30)));
    for ([_]flitz.Color{ .rgb(1, 2, 3), .rgb(255, 0, 128), .rgb(7, 200, 7), .white, .black, .rgb(30, 30, 200) }) |c| {
        _ = k.setColor(c);
        try expectEqual(c.pixel(), k.color().?.pixel());
        try expectEqual(c.pixel(), k.hsv.rgb().color().pixel());
    }
    try expectEqual(0, shared.calls);
    // Red at the top left, at full brightness.
    _ = k.setHsv(.{ .h = 1, .s = 0.5, .v = 1 });
    try single(&s, window, 2, 2, .{});
    try expectEqual(1, shared.calls);
    try expectEqual(0xff0000, k.color().?.pixel());
    // The bar for the brightness, dragged past the end.
    try dragTo(&s, window, 190, 50, 190, 300);
    try expectEqual(0, k.color().?.pixel());
    try expectEqual(0, k.hsv.h);
    try expectEqual(1, k.hsv.s);
    // Only when the mouse button goes up.
    k.group.widget.when = .{ .release = true };
    shared.calls = 0;
    try dragTo(&s, window, 190, 100, 190, 2);
    try expectEqual(1, shared.calls);
    try expectEqual(0xff0000, k.color().?.pixel());
    // A cell, and putting a color there.
    const saved = flitz.ColorChooser.cells;
    defer flitz.ColorChooser.cells = saved;
    try single(&s, window, 200 * 4 / 16 + 5, 110, .{});
    try expectEqual(0x0000ff, k.color().?.pixel());
    for ([_]bool{ true, false }) |down|
        try s.headless.post(window, .{ .button = .{ .at = .{ .x = 20, .y = 150 }, .button = .right, .down = down, .time_ms = 0 } });
    try app.check();
    try expectEqual(0x0000ff, flitz.ColorChooser.cells[49].pixel());
    try expectEqual(null, if (k.setColor(null)) k.color() else .red);
    _ = k.setColor(.red);
    k.allows_none = true;
    try single(&s, window, 3, 110, .{});
    try expectEqual(null, k.color());
    // Of no size at all.
    k.showAlpha(true);
    window.widget().resize(.init(0, 0, 3, 3));
    try app.check();
    k.group.widget.resize(.sized(0, 0));
    try app.check();
}

test "color window" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const Chooser = flitz.ColorChooser;
    defer Chooser.mode = .rgb;
    var a: Answer = .{ .s = &s, .key = .escape };
    try a.later();
    try expectEqual(null, try Chooser.ask("Color", .{ .color = .red }, .{}));
    a.key = .enter;
    try a.later();
    const same = (try Chooser.ask("Color", .{ .color = null, .alpha = 0.5 }, .{ .none = true, .alpha = true })).?;
    try expectEqual(null, same.color);
    try expectEqual(0.5, same.alpha);

    var p: Chooser.Picker = undefined;
    try p.init("Color", .{ .color = .rgb(255, 128, 0) }, .{});
    defer p.deinit();
    try p.window.show();
    try app.check();
    try expectText("#ff8000", p.hex.text());
    try expectText("0.502", p.numbers[1].input.text());
    const modes = p.modes.widget();
    p.modes.setValue(1);
    modes.doCallback();
    try expectText("128", p.numbers[1].input.text());
    p.modes.setValue(2);
    modes.doCallback();
    try expectText("30", p.numbers[0].input.text());
    try p.hex.setText("#00ff00");
    p.hex.widget.doCallback();
    try expectText("120", p.numbers[0].input.text());
    // Not finished.
    try p.hex.setText("#00f");
    p.hex.widget.doCallback();
    try expectEqual(0x00ff00, p.chooser.color().?.pixel());
    try p.numbers[2].setValue(0.5);
    p.numbers[2].group.widget.doCallback();
    try expectText("#008000", p.hex.text());
}

test "color map" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const m: *flitz.ColorMap = try .create(&window.group, .{}, "");
    m.widget.setCallback(countCall, null);
    try window.group.setLayout(flitz.layout.column(&.{fixed(m)}), .{ .border = 0 });
    shared.calls = 0;
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    try expectEqual(null, m.color());
    // The third in the second row. The border is one and three pixels.
    try s.headless.click(window, 4 + 2 * 14 + 7, 4 + 14 + 7);
    try app.check();
    try expectEqual(1, shared.calls);
    try expectEqual(10, @backingInt(m.color().?));
    for ([_]flitz.event.Key{ .down, .right, .up, .left, .end, .right, .down, .home, .left }, [_]u32{ 18, 19, 11, 10, 255, 255, 255, 0, 0 }) |key, index| {
        try s.headless.post(window, .{ .key = .{ .key = key, .down = true } });
        try app.check();
        try expectEqual(index, @backingInt(m.color().?));
    }
    try expectEqual(7, shared.calls);
    m.setColor(.red);
    try app.check();
    try expectEqual(.red, m.color().?);
    // The colors themselves can be seen.
    try expectEqual(flitz.Color.red.pixel(), window.surface.at(4 + 7, 4 + 11 * 14 + 7));
    m.setColor(.rgb(1, 2, 3));
    try expectEqual(null, m.color());
    try expectEqual(7, shared.calls);
    // Any size works.
    for ([_][2]i32{ .{ 1, 1 }, .{ 9, 40 }, .{ 500, 300 } }) |size| {
        m.widget.resize(.init(0, 0, size[0], size[1]));
        try s.headless.click(window, 5, 5);
        try app.check();
    }
}

test "choosing a font" {
    var d: FontDir = try .init();
    defer d.deinit();
    try d.put("a.otf", "Outline Beta", 0, false, 300);
    try d.put("b.otf", "Outline Beta", 1, false, 400);
    try d.put("c.otf", "Outline Mono", 0, true, 500);
    var s: Setup = undefined;
    try d.start(&s.headless);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const k: *flitz.FontChooser = try .create(&window.group, .{}, "");
    k.group.widget.setCallback(countCall, null);
    try window.group.setLayout(layout.column(&.{grow(k)}), .{});
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    shared.calls = 0;
    const all = k.shown.items.len;
    try expectEqual((try app.fonts.families()).len, all);
    try expectEqual(flitz.Font.helvetica, k.value().font);

    // Only those with this text.
    _ = k.search.widget.takeFocus();
    try typeText(&s, window, "outline");
    try expectEqual(2, k.shown.items.len);
    try expectEqual(null, k.list.current);
    try expectEqual(0, shared.calls);
    const beta = (try app.fonts.get("Outline Beta")).?;
    _ = k.list.group.widget.takeFocus();
    try press(&s, window, .down, "");
    try expectEqual(beta, k.value().font);
    try expectEqual(1, shared.calls);
    try expectEqual(beta, k.sample.widget.style.get(.text_font));
    try expect(k.bold.widget.reallyActive() and !k.italic.widget.reallyActive());
    k.bold.click();
    try expectEqual(beta.bold(), k.value().font);
    try expectEqual(2, shared.calls);
    // The next one is not bold, but the one after it is again.
    try press(&s, window, .down, "");
    try expectEqual((try app.fonts.get("Outline Mono")).?, k.value().font);
    try expect(!k.bold.widget.reallyActive());
    try press(&s, window, .up, "");
    try expectEqual(beta.bold(), k.value().font);
    try expectEqual(4, shared.calls);
    // It stays the chosen one while it is not in the list.
    k.only_fixed.click();
    try expectEqual(1, k.shown.items.len);
    try expectEqual(null, k.list.current);
    try expectEqual(beta.bold(), k.value().font);
    k.only_fixed.click();
    try expectEqual(0, k.list.current.?.path()[0]);
    try expectEqual(4, shared.calls);

    _ = k.size.input.widget.takeFocus();
    try press(&s, window, .up, "");
    try expectEqual(13, k.value().size);
    try expectEqual(13, k.sample.widget.style.get(.text_size));
    try expectEqual(5, shared.calls);

    // The program sets one of ours. Its style can be changed, too.
    try k.setValue(.{ .font = .times_italic, .size = 20 });
    try expectEqual(5, shared.calls);
    try expectEqual(all, k.shown.items.len);
    try expect(k.italic.value() and !k.bold.value());
    try expectEqual(20, k.size.value());
    if (k.italic.widget.reallyActive()) {
        k.italic.click();
        try expectEqual(flitz.Font.times, k.value().font);
    }
    const calls_before = shared.calls;

    // Clicking on the row of the current one does not change it to another name for the same.
    try k.setValue(.{ .font = .helvetica });
    k.list.group.widget.doCallback();
    try expectEqual(flitz.Font.helvetica, k.value().font);
    try expectEqual(calls_before, shared.calls);
    // It scrolls to the chosen one.
    const mono = (try app.fonts.get("Outline Mono")).?;
    try k.setValue(.{ .font = mono });
    try app.check();
    const area = &k.list.area;
    const h = @divTrunc(area.content.h, @as(i32, @intCast(all)));
    const y = h * @as(i32, @intCast(k.list.current.?.path()[0]));
    try expect(area.y <= y and y + h <= area.y + area.view.h);

    var p: flitz.FontChooser.Picker = undefined;
    try p.init("Font", .{ .font = beta });
    defer p.deinit();
    try p.window.show();
    try app.check();
    try expectEqual(beta, p.chooser.value().font);
}

fn innerDialog(_: ?*anyopaque) void {
    flitz.dialog.timeout = null;
    flitz.dialog.message("inner", .{}) catch |err| app.fail(err);
}
test "a dialog expires below another one" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    defer flitz.dialog.timeout = null;
    try app.addTimeout(0.01, .{ .function = innerDialog });
    flitz.dialog.timeout = 0.05;
    try flitz.dialog.message("outer", .{});
    try expectEqual(null, app.modal());
}

fn endModal(_: ?*anyopaque) void {
    app.exitModal();
}
test "a dialog is used again after its first parent is gone" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const d: *flitz.Window = try .create(50, 50, "dialog");
    defer d.destroy();
    const first: *flitz.Window = try .create(100, 100, "first");
    try first.show();
    try app.addTimeout(0, .{ .function = endModal });
    try d.exec();
    first.destroy();
    try expect(d.child_of == null);
}

test "a hue that is far too large" {
    var s: Setup = undefined;
    try s.start();
    defer flitz.deinit();
    const Chooser = flitz.ColorChooser;
    defer Chooser.mode = .rgb;
    var p: Chooser.Picker = undefined;
    try p.init("Color", .{ .color = .rgb(255, 128, 0) }, .{});
    defer p.deinit();
    try p.window.show();
    try s.headless.post(p.window, .focus_in);
    try app.check();
    p.modes.setValue(2);
    p.modes.widget().doCallback();
    try expect(p.numbers[0].input.widget.takeFocus());
    try p.numbers[0].input.setText("");
    for (0..40) |_| try helpers.press(&s, p.window, @fromBackingInt(@intCast(@as(u32, '9'))), "9");
    try helpers.press(&s, p.window, .enter, "");
    try expect(std.math.isFinite(p.chooser.hsv.h));
}
