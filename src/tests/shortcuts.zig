// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shortcuts that every view has are with ctrl, or with Cmd on a Mac.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const hold = helpers.hold;
const single = helpers.single;
const Error = flitz.Widget.Error;
const Modifiers = flitz.event.Modifiers;

/// Something for each view: three of everything.
const three = struct {
    fn count(_: *anyopaque) usize {
        return 3;
    }
    const names = [_][]const u8{ "One", "Two", "Three" };
    fn line(_: *anyopaque, i: usize) Error!flitz.LogView.Line {
        return .{ .text = names[i] };
    }
    fn message(_: *anyopaque, i: usize) Error!flitz.ChatView.Message {
        return .{ .text = names[i] };
    }
    fn cell(_: *anyopaque, row: usize, _: usize) Error!flitz.Table.Cell {
        return .{ .text = names[row] };
    }
    fn item(_: *anyopaque, i: usize) Error!flitz.IconView.Item {
        return .{ .name = names[i] };
    }
    fn size(_: *anyopaque) u64 {
        return 3;
    }
    fn read(_: *anyopaque, at: u64, to: []u8) Error!usize {
        for (to, 0..) |*b, i| b.* = @intCast(at + i + 1);
        return to.len;
    }
    fn peaks(_: *anyopaque, _: u8, _: flitz.WaveView.Range) Error!flitz.WaveView.Peaks {
        return .{ .low = -0.5, .high = 0.5 };
    }
};

const Views = struct {
    s: Setup,
    window: *flitz.Window,
    right: Modifiers,
    wrong: Modifiers,

    fn begin(t: *Views, cmd: bool) !void {
        try t.s.start();
        flitz.event.uses_cmd = cmd;
        const ctrl: Modifiers = .{ .ctrl = true };
        const meta: Modifiers = .{ .meta = true };
        t.right = if (cmd) meta else ctrl;
        t.wrong = if (cmd) ctrl else meta;
        t.window = try .create(400, 300, "test");
        try t.window.show();
        try t.s.headless.post(t.window, .focus_in);
    }
    fn end(t: *Views) void {
        t.window.destroy();
        flitz.deinit();
        flitz.event.uses_cmd = false;
    }
    /// Only with the right one something is selected and copied.
    fn check(t: *Views, w: *flitz.Widget, copied: ?[]const u8) !void {
        _ = w.takeFocus();
        try app.check();
        const kept = t.s.headless.clipboards.getPtr(.clipboard);
        try app.copy("old", .clipboard);
        for ([_]Modifiers{ t.wrong, .{ .ctrl = true, .meta = true }, .{ .alt = true, .ctrl = t.right.ctrl, .meta = t.right.meta } }) |m| {
            try hold(&t.s, t.window, .char('a'), m);
            try hold(&t.s, t.window, .char('c'), m);
            try testing.expectEqualStrings("old", kept.items);
        }
        try hold(&t.s, t.window, .char('a'), t.right);
        try hold(&t.s, t.window, .char('c'), t.right);
        if (copied) |text| try testing.expectEqualStrings(text, kept.items);
    }
};

test "selecting all and copying with ctrl or Cmd" {
    for ([_]bool{ false, true }) |cmd| {
        var t: Views = undefined;
        try t.begin(cmd);
        defer t.end();
        const g = &t.window.group;
        const all: flitz.Rectangle = .init(0, 0, 400, 300);

        const log: *flitz.LogView = try .create(g, all, "");
        log.setSource(.{ .context = &t, .vtable = &.{ .count = three.count, .line = three.line } });
        try t.check(&log.group.widget, "One\nTwo\nThree");
        log.group.widget.destroy();

        const chat: *flitz.ChatView = try .create(g, all, "");
        try chat.setSource(.{ .context = &t, .vtable = &.{ .count = three.count, .message = three.message } });
        try t.check(&chat.group.widget, "One\n\nTwo\n\nThree");
        chat.group.widget.destroy();

        const diff: *flitz.DiffView = try .create(g, all, "");
        try diff.setTexts("a\nb\n", "a\nc\n");
        try t.check(&diff.group.widget, null);
        try expectEqual(0, diff.selection.cursor);
        try expect(0 < diff.selection.mark);
        diff.group.widget.destroy();

        const hex: *flitz.HexView = try .create(g, all, "");
        hex.setSource(.{ .context = &t, .vtable = &.{ .size = three.size, .read = three.read } });
        try t.check(&hex.group.widget, "01 02 03");
        hex.group.widget.destroy();

        const table: *flitz.Table = try .create(g, all, "");
        table.multiple = true;
        try table.setColumns(&.{.{ .label = "Name", .width = 100 }});
        table.source = .{ .context = &t, .vtable = &.{ .rows = three.count, .cell = three.cell } };
        try table.rowsChanged();
        try t.check(&table.group.widget, "One\nTwo\nThree\n");
        table.group.widget.destroy();

        const icons: *flitz.IconView = try .create(g, all, "");
        icons.multiple = true;
        try icons.setSource(.{ .context = &t, .vtable = &.{ .count = three.count, .item = three.item } });
        try t.check(&icons.group.widget, "One\nTwo\nThree\n");
        icons.group.widget.destroy();

        const text: *flitz.TextDisplay = try .create(g, all, "");
        try text.setText("Some text");
        try t.check(&text.group.widget, "Some text");
        text.group.widget.destroy();

        const wave: *flitz.WaveView = try .create(g, all, "");
        wave.setSource(.{ .context = &t, .vtable = &.{ .peaks = three.peaks }, .count = 1000, .rate = 1000 });
        try t.check(&wave.group.widget, null);
        try expectEqual(1000, wave.selected().len());
        wave.group.widget.destroy();
    }
}

test "rows of a list with ctrl or Cmd" {
    for ([_]bool{ false, true }) |cmd| {
        var t: Views = undefined;
        try t.begin(cmd);
        defer t.end();
        const b: *flitz.Browser = try .create(&t.window.group, .init(0, 0, 400, 300), "");
        b.multiple = true;
        b.row_height = 20;
        for (three.names) |name| _ = try b.add(name);
        _ = b.group.widget.takeFocus();
        try app.check();
        const row = b.area.view.y + 10;
        const selected = struct {
            fn of(list: *flitz.Browser) ![3]bool {
                var found: [3]bool = undefined;
                for (&found, 0..) |*f, i| f.* = try list.isSelected(.init(&.{@intCast(i)}));
                return found;
            }
        }.of;
        // Clicks add rows and take them away again.
        try single(&t.s, t.window, 50, row, .{});
        try single(&t.s, t.window, 50, row + 40, t.right);
        try expectEqual([3]bool{ true, false, true }, try selected(b));
        try single(&t.s, t.window, 50, row + 40, t.right);
        try expectEqual([3]bool{ true, false, false }, try selected(b));
        try single(&t.s, t.window, 50, row + 20, t.wrong);
        try expectEqual([3]bool{ false, true, false }, try selected(b));
        try hold(&t.s, t.window, .char('a'), t.wrong);
        try expectEqual([3]bool{ false, true, false }, try selected(b));
        try hold(&t.s, t.window, .char('a'), t.right);
        try expectEqual([3]bool{ true, true, true }, try selected(b));
    }
}

test "a larger scale with ctrl or Cmd" {
    for ([_]bool{ false, true }) |cmd| {
        var t: Views = undefined;
        try t.begin(cmd);
        defer t.end();
        app.scale_keys = .text;
        defer app.scale_keys = .none;
        defer flitz.Style.text_scale = 1;
        try hold(&t.s, t.window, .char('+'), t.wrong);
        try expectEqual(1, flitz.Style.text_scale);
        try hold(&t.s, t.window, .char('+'), t.right);
        try expect(1 < flitz.Style.text_scale);
        try hold(&t.s, t.window, .char('0'), t.right);
        try expectEqual(1, flitz.Style.text_scale);
    }
}
