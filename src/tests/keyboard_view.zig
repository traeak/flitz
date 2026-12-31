// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The keys of a piano.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const press = helpers.press;
const KeyboardView = flitz.KeyboardView;
const Key = flitz.event.Key;

/// What it has told: a number for a note that is pressed, and a negative one for a note that is released.
var told: std.ArrayList(i32) = .empty;
fn note(_: *flitz.Widget, data: ?*anyopaque) void {
    const k: *KeyboardView = @ptrCast(@alignCast(data.?));
    for (k.released()) |n| told.append(testing.allocator, -@as(i32, n)) catch unreachable;
    if (k.pressed) |n| {
        std.debug.assert(0 < k.loudness and k.loudness <= 1);
        told.append(testing.allocator, n) catch unreachable;
    }
    std.debug.assert(k.pressed != null or 0 < k.released().len);
}

const Example = struct {
    s: Setup,
    window: *flitz.Window,
    k: *KeyboardView,

    /// The white keys from 60 to 71 are 40 wide each, from 0 on.
    fn start(e: *Example) !void {
        try e.s.start();
        e.window = try .create(400, 200, "test");
        e.k = try .create(&e.window.group, .init(0, 0, 280, 160), "");
        const w = &e.k.widget;
        try w.setStyle(.box, &flitz.boxes.flat.symbol);
        e.k.setRange(60, 71);
        w.setCallback(note, e.k);
        const other: *flitz.Button = try .create(&e.window.group, .init(0, 170, 80, 25), "Other");
        _ = other;
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        _ = w.takeFocus();
        try app.check();
        told = .empty;
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        told.deinit(testing.allocator);
        flitz.deinit();
    }
    fn up(e: *Example, key: Key) !void {
        try e.s.headless.post(e.window, .{ .key = .{ .key = key, .down = false, .text = "" } });
        try app.check();
    }
    fn expectTold(_: *Example, all: []const i32) !void {
        try testing.expectEqualSlices(i32, all, told.items);
        told.clearRetainingCapacity();
    }
};

test "notes and their names" {
    var buffer: [8]u8 = undefined;
    try testing.expectEqualStrings("C4", KeyboardView.write(&buffer, 60));
    try testing.expectEqualStrings("F#3", KeyboardView.write(&buffer, 54));
    try testing.expectEqualStrings("C-1", KeyboardView.write(&buffer, 0));
    try testing.expectEqualStrings("G9", KeyboardView.write(&buffer, 127));
    try expectEqual(440, KeyboardView.frequency(69));
    try testing.expectApproxEqAbs(261.626, KeyboardView.frequency(60), 0.001);
}

test "playing a piano with the mouse" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const k = e.k;
    // Every key can be found where it is, also with all of them.
    for ([_][2]KeyboardView.Note{ .{ 0, 127 }, .{ 61, 70 } }) |range| {
        k.setRange(range[0], range[1]);
        k.widget.resize(.init(0, 0, if (range[0] == 0) 1500 else 280, 160));
        try app.check();
        try expectEqual(@as(KeyboardView.Note, if (range[0] == 0) 0 else 60), k.first);
        try expectEqual(@as(KeyboardView.Note, if (range[0] == 0) 127 else 71), k.last);
        var end: i32 = 0;
        for (k.first..@as(usize, k.last) + 1) |i| {
            const n: KeyboardView.Note = @intCast(i);
            const r = k.placeOf(n);
            try expectEqual(n, k.noteAt(r.centerX(), r.bottom() - 1));
            if (KeyboardView.isBlack(n)) continue;
            try expectEqual(end, r.x);
            end = r.right();
        }
        try expectEqual(k.widget.rect.w, end);
    }
    try expect(k.placeOf(59).isEmpty() and k.placeOf(72).isEmpty());

    const at_rest = e.window.surface.at(20, 100);
    try mouse(&e.s, e.window, 20, 30, true);
    const quiet = k.loudness;
    try expect(k.isHeld(60));
    try expect(e.window.surface.at(20, 100) != at_rest);
    // Slides to others.
    try moveTo(&e.s, e.window, 22, 30);
    try moveTo(&e.s, e.window, 60, 150);
    try expect(quiet < k.loudness);
    try moveTo(&e.s, e.window, k.placeOf(63).centerX(), 20);
    // Away, and back.
    try moveTo(&e.s, e.window, 390, 190);
    try moveTo(&e.s, e.window, 100, 150);
    try mouse(&e.s, e.window, 100, 150, false);
    try e.expectTold(&.{ 60, -60, 62, -62, 63, -63, 64, -64 });
    try expectEqual(at_rest, e.window.surface.at(20, 100));

    try mouse(&e.s, e.window, 20, 150, true);
    try press(&e.s, e.window, .escape, "");
    try e.expectTold(&.{ 60, -60 });
    try moveTo(&e.s, e.window, 60, 150);
    try mouse(&e.s, e.window, 60, 150, false);
    try e.expectTold(&.{});

    k.read_only = true;
    try mouse(&e.s, e.window, 20, 150, true);
    try mouse(&e.s, e.window, 20, 150, false);
    try e.expectTold(&.{});
    try expect(!k.widget.handle(.focus));
}

test "playing a piano with keys" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const k = e.k;
    // Several at once, and they do not repeat.
    try press(&e.s, e.window, .char('a'), "a");
    try press(&e.s, e.window, .char('d'), "d");
    try e.s.headless.post(e.window, .{ .key = .{ .key = .char('d'), .down = true, .repeated = true, .text = "d" } });
    try press(&e.s, e.window, .char('g'), "g");
    try expect(k.isHeld(60) and k.isHeld(64) and k.isHeld(67));
    // Two fingers on one key.
    try mouse(&e.s, e.window, 20, 150, true);
    try e.up(.char('a'));
    try e.expectTold(&.{ 60, 64, 67 });
    try mouse(&e.s, e.window, 20, 150, false);
    // Shift was pressed meanwhile.
    try e.up(.char('D'));
    try e.expectTold(&.{ -60, -64 });
    // Another widget gets the focus, so nobody tells about the others.
    try press(&e.s, e.window, .char('a'), "a");
    _ = e.window.group.children.items[1].takeFocus();
    try e.expectTold(&.{ 60, -60, -67 });
    try e.up(.char('g'));
    try e.expectTold(&.{});
    _ = k.widget.takeFocus();
    // With ctrl it is something else, and this letter has no key here.
    try hold(&e.s, e.window, .char('a'), .{ .ctrl = true });
    try press(&e.s, e.window, .char('k'), "k");
    try press(&e.s, e.window, .char('q'), "q");
    try e.expectTold(&.{});

    // Another octave, while one is held.
    k.setRange(48, 84);
    try press(&e.s, e.window, .char('a'), "a");
    try press(&e.s, e.window, .page_up, "");
    try press(&e.s, e.window, .char('a'), "a");
    try e.up(.char('a'));
    try press(&e.s, e.window, .char('a'), "a");
    try e.up(.char('a'));
    try e.expectTold(&.{ 60, -60, 72, -72 });
    for (0..9) |_| try press(&e.s, e.window, .page_up, "");
    try expectEqual(84, k.letters_from);
    for (0..9) |_| try press(&e.s, e.window, .page_down, "");
    try expectEqual(48, k.letters_from);

    // One after the other.
    try press(&e.s, e.window, .home, "");
    for (0..3) |_| try press(&e.s, e.window, .right, "");
    try press(&e.s, e.window, .char(' '), " ");
    try press(&e.s, e.window, .left, "");
    try e.up(.char(' '));
    try press(&e.s, e.window, .enter, "");
    try e.up(.enter);
    try e.expectTold(&.{ 51, -51, 50, -50 });
    for (0..50) |_| try press(&e.s, e.window, .right, "");
    try expectEqual(84, k.caret);

    // More than there is room for.
    k.setRange(0, 127);
    k.letters_from = 60;
    for (k.letters) |c| try press(&e.s, e.window, .char(c), &.{c});
    try expectEqual(16, told.items.len);
    for (k.letters) |c| try e.up(.char(c));
    try expectEqual(32, told.items.len);
    try expectEqual(0, k.held_count);
    told.clearRetainingCapacity();
    // A window that is closed holds nothing.
    try press(&e.s, e.window, .char('s'), "s");
    k.widget.hide();
    try e.expectTold(&.{ 62, -62 });
}

test "marks on a piano" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const k = e.k;
    k.setMark(62, .rgb(0, 200, 0));
    k.setMark(61, .rgb(0, 0, 250));
    try app.check();
    try expectEqual(0x00c800, e.window.surface.at(60, 120) & 0xffffff);
    try expectEqual(0x0000fa, e.window.surface.at(@intCast(k.placeOf(61).centerX()), 40) & 0xffffff);
    k.clearMarks();
    try app.check();
    try expectEqual(e.window.surface.at(140, 120), e.window.surface.at(60, 120));
}
