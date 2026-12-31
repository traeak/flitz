// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What the tests of flitz share with those of flitz_calendar, see "testing" in root.zig.

const std = @import("std");
const flitz = @import("root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;

pub const Setup = struct {
    headless: flitz.Headless,

    pub fn start(s: *Setup) !void {
        s.headless = .init(testing.allocator, testing.io);
        flitz.init(testing.allocator, testing.io, .{ .backend = s.headless.backend() }) catch |err| switch (err) {
            error.NoFontFound => return error.SkipZigTest,
            else => return err,
        };
        // Not what the environment says.
        app.forced_scale = null;
        // Nor what the system uses.
        flitz.event.uses_cmd = false;
    }
};

pub fn mouse(s: *Setup, window: *flitz.Window, x: i32, y: i32, down: bool) !void {
    try s.headless.post(window, .{ .button = .{ .at = .{ .x = x, .y = y }, .button = .left, .down = down, .time_ms = 0 } });
    try app.check();
}

pub fn moveTo(s: *Setup, window: *flitz.Window, x: i32, y: i32) !void {
    try s.headless.post(window, .{ .pointer_move = .{ .x = x, .y = y } });
    try app.check();
}

pub fn press(s: *Setup, window: *flitz.Window, key: flitz.event.Key, text: []const u8) !void {
    try s.headless.post(window, .{ .key = .{ .key = key, .down = true, .text = text } });
    try app.check();
}

pub fn wheel(s: *Setup, window: *flitz.Window, x: i32, y: i32, dy: f32) !void {
    try s.headless.post(window, .{ .wheel = .{ .at = .{ .x = x, .y = y }, .dx = 0, .dy = dy } });
    try app.check();
}

/// Without a drag no widget keeps the escape key from the others.
pub fn expectNoneCancels(w: *flitz.Widget) !void {
    try expect(!w.handle(.cancel));
    if (w.asGroup()) |g| for (g.children.items) |child| try expectNoneCancels(child);
}

pub fn hold(s: *Setup, window: *flitz.Window, key: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
    try s.headless.post(window, .{ .key = .{ .key = key, .down = true, .modifiers = modifiers, .text = "" } });
    try app.check();
}

/// A click that is no double click, whatever came before it.
pub fn single(s: *Setup, window: *flitz.Window, x: i32, y: i32, modifiers: flitz.event.Modifiers) !void {
    try moveTo(s, window, 0, 0);
    app.current.is_click = false;
    for ([_]bool{ true, false }) |down| try s.headless.post(window, .{ .button = .{
        .at = .{ .x = x, .y = y, .modifiers = modifiers },
        .button = .left,
        .down = down,
        .time_ms = 0,
    } });
    try app.check();
}

/// The first dark pixel of a part of a line, which is not part of a box.
pub fn firstInk(window: *flitz.Window, from: u32, to: u32, top: u32, bottom: u32) ?u32 {
    for (from..to) |x| for (top..bottom) |y| {
        if (window.surface.at(@intCast(x), @intCast(y)) & 0xff < 0x60) return @intCast(x);
    };
    return null;
}

pub fn tipText() ?[]const u8 {
    return if (flitz.Tooltip.shown()) |window| window.widget().label else null;
}

/// Uses the window that opened last.
pub const Answer = struct {
    s: *Setup,
    text: []const u8 = "",
    key: flitz.event.Key = .none,
    x: i32 = 0,
    seen: flitz.Widget.Size = .{ .w = 0, .h = 0 },

    pub fn later(a: *Answer) !void {
        try app.addTimeout(0, .{ .function = give, .data = a });
    }
    pub fn give(data: ?*anyopaque) void {
        const a: *Answer = @ptrCast(@alignCast(data.?));
        const window = app.windows.items[0];
        const r = window.widget().rect;
        a.seen = .{ .w = r.w, .h = r.h };
        a.s.headless.post(window, .focus_in) catch unreachable;
        app.check() catch unreachable;
        if (0 < a.text.len) press(a.s, window, .none, a.text) catch unreachable;
        if (a.key != .none) press(a.s, window, a.key, "") catch unreachable;
        if (a.x != 0) a.s.headless.click(window, if (a.x < 0) r.w + a.x else a.x, r.h - 20) catch unreachable;
    }
};

pub fn typeText(s: *Setup, window: *flitz.Window, text: []const u8) !void {
    for (text, 0..) |_, i| try press(s, window, .none, text[i..][0..1]);
}

pub fn day(year: i32, month: i32, number: i32) flitz.Date {
    return flitz.Date.init(year, month, number).?;
}

pub fn timeOf(text: []const u8) flitz.Time {
    return flitz.Time.parse(text).?;
}

pub fn destroyOther(_: *flitz.Widget, data: ?*anyopaque) void {
    const w: *flitz.Widget = @ptrCast(@alignCast(data.?));
    w.destroy();
}

/// Holds the button at one place and goes to another one, without releasing it.
pub fn holdTo(s: *Setup, window: *flitz.Window, from: [2]i32, to: [2]i32) !void {
    app.current.is_click = false;
    try mouse(s, window, from[0], from[1], true);
    try moveTo(s, window, from[0] + 9, from[1]);
    try moveTo(s, window, to[0], to[1]);
}

/// A nine-patch with edges of this many pixels, in one color.
pub fn flatPatch(gpa: std.mem.Allocator, edge: u32, color: [3]u8) ![]u8 {
    var s: flitz.Surface = .{};
    defer s.deinit(gpa);
    const side = 2 * edge + 4;
    try s.resize(gpa, side, side);
    for (0..side) |y| for (0..side) |x| {
        const along = if (y == 0) x else y;
        const on_border = x == 0 or y == 0 or x == side - 1 or y == side - 1;
        const c: [3]u8 = if (!on_border)
            color
        else if (x == side - 1 and y == 0)
            .{ 0, 0, 0 }
        else if (along <= edge or edge + 2 < along)
            .{ 255, 0, 0 }
        else
            .{ 0, 255, 0 };
        s.pixels[y * side + x] = @as(u32, c[0]) << 16 | @as(u32, c[1]) << 8 | c[2];
    };
    return flitz.png.encode(gpa, &s);
}

/// What happens to widgets that are there already.
pub const Change = union(enum) {
    /// Taken away again without "true".
    theme: struct { *flitz.Theme, bool },
    text_scale: f32,
};

/// Below each other in a window, all of them have to get the size that they measure.
pub fn checkCells(window: *flitz.Window, cells: []const flitz.layout.Cell, focus: *flitz.Widget, change: ?Change) !void {
    try window.group.setLayout(flitz.layout.column(cells), .{});
    try window.show();
    // Without a cursor that blinks.
    _ = focus.takeFocus();
    try app.check();
    if (change) |c| {
        switch (c) {
            .theme => |t| {
                t[0].apply();
                try app.check();
                if (!t[1]) {
                    t[0].remove();
                    try app.check();
                }
            },
            .text_scale => |v| {
                app.setTextScale(v);
                try app.check();
            },
        }
        // It does not become smaller by itself.
        const least = try window.widget().measure();
        window.widget().resize(.sized(least.w, least.h));
        try app.check();
    }
    const room = window.widget().scaled(5);
    var y = room;
    for (cells) |cell| {
        const w = cell.layout.widget;
        const size = try w.measure();
        try expect(0 < size.w and 0 < size.h);
        try expectEqual(y, w.rect.y);
        try expectEqual(size.h, w.rect.h);
        try expect(size.w <= w.rect.w);
        y += size.h + room + (try w.labelMargins()).bottom;
    }
    try expectEqual(y, window.widget().rect.h);
}

/// Shows widgets with checkCells() and returns the pixels, which are from testing.allocator.
pub const Check = fn (change: ?Change) anyerror![]u32;

/// Widgets that were there before a theme look like those that were made with it, and are as before without it.
pub fn checkThemed(comptime check: Check, styles: []const flitz.Theme.Named) !void {
    const gpa = testing.allocator;
    const patch = try flatPatch(gpa, 7, .{ 200, 200, 200 });
    defer gpa.free(patch);
    // Everywhere where there is a box.
    var text: std.ArrayList(u8) = .empty;
    defer text.deinit(gpa);
    try text.appendSlice(gpa, "[default]\ntext_size = 17\nlabel_size = 15\nleading = 5\ntext_font = times\n");
    for (styles) |named| {
        // checkCells() knows where the first widget begins.
        if (std.mem.eql(u8, named.name, "Window")) continue;
        try text.print(gpa, "[{s}]\n", .{named.name});
        if (named.style.box) |b| if (b != &flitz.boxes.none.symbol) try text.appendSlice(gpa, "box = a.png\n");
        if (named.style.button_box) |b| if (b != &flitz.boxes.none.symbol) try text.appendSlice(gpa, "button_box = a.png\n");
    }
    const theme: *flitz.Theme = try .parse(text.items, &.{.{ .name = "a.png", .bytes = patch }}, null);
    defer theme.deinit();
    const plain = try check(null);
    defer gpa.free(plain);
    const back = try check(.{ .theme = .{ theme, false } });
    defer gpa.free(back);
    try testing.expectEqualSlices(u32, plain, back);
    const changed = try check(.{ .theme = .{ theme, true } });
    defer gpa.free(changed);
    const made = try check(null);
    defer gpa.free(made);
    try expect(plain.len < made.len);
    try testing.expectEqualSlices(u32, made, changed);
}

/// They fit from right to left, too.
pub fn checkMirrored(comptime check: Check) !void {
    const gpa = testing.allocator;
    const plain = try check(null);
    defer gpa.free(plain);
    app.setRightToLeft(true);
    const turned = try check(null);
    defer gpa.free(turned);
    try expectEqual(plain.len, turned.len);
    try expect(!std.mem.eql(u32, plain, turned));
    app.setRightToLeft(false);
    const back = try check(null);
    defer gpa.free(back);
    try testing.expectEqualSlices(u32, plain, back);
}

/// They follow the size of the text.
pub fn checkScaled(comptime check: Check) !void {
    const gpa = testing.allocator;
    const plain = try check(null);
    defer gpa.free(plain);
    for ([_]f32{ 1.5, 0.8 }) |v| {
        // One that was there before looks like one that was made with it.
        app.setTextScale(1);
        const changed = try check(.{ .text_scale = v });
        defer gpa.free(changed);
        const made = try check(null);
        defer gpa.free(made);
        try testing.expectEqualSlices(u32, made, changed);
        try expect(if (v < 1) made.len < plain.len else plain.len < made.len);
    }
    const back = try check(.{ .text_scale = 1 });
    defer gpa.free(back);
    try testing.expectEqualSlices(u32, plain, back);
}
