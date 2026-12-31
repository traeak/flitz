// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Panels that the user arranges.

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

const shared = @import("shared.zig");
const countCall = shared.countCall;
const holdTo = helpers.holdTo;
const DockGroup = flitz.DockGroup;

/// Files at the left, two texts in the middle, and messages below these.
const Example = struct {
    s: Setup,
    window: *flitz.Window,
    d: *DockGroup,
    files: *flitz.Widget,
    text: *flitz.Widget,
    other: *flitz.Widget,
    messages: *flitz.Widget,

    fn start(e: *Example) !void {
        try e.s.start();
        errdefer flitz.deinit();
        e.window = try .create(0, 0, "test");
        errdefer e.window.destroy();
        e.d = try .create(&e.window.group, .{});
        for ([_]**flitz.Widget{ &e.files, &e.text, &e.other, &e.messages }, [_][]const u8{ "Files", "Text", "Other", "Messages" }, [_][2]i32{ .{ 100, 200 }, .{ 300, 200 }, .{ 300, 200 }, .{ 300, 80 } }) |out, name, size| {
            const b: *flitz.Button = try .create(&e.d.group, .{}, name);
            b.widget.wanted = .{ .w = size[0], .h = size[1] };
            out.* = &b.widget;
        }
        try e.d.add(e.text, .{ .can_close = false });
        try e.d.add(e.other, .{ .near = e.text, .side = .inside });
        try e.d.add(e.files, .{ .side = .before });
        try e.d.add(e.messages, .{ .near = e.text, .side = .below });
        e.d.main = e.text;
        e.d.group.widget.setCallback(countCall, null);
        shared.calls = 0;
        try e.window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(e.d)}), .{ .border = 0 });
        try e.window.show();
        try e.s.headless.post(e.window, .focus_in);
        try app.check();
    }
    fn stop(e: *Example) void {
        e.window.destroy();
        flitz.deinit();
    }
    /// Its place with the tabs.
    fn place(_: *Example, card: *flitz.Widget) flitz.Rectangle {
        return card.parentWidget().?.rect;
    }
    /// The middle of its tab.
    fn tab(e: *Example, card: *flitz.Widget) ![2]i32 {
        const t = flitz.TabGroup.fromWidget(card.parentWidget().?).?;
        var it = try t.tabs();
        while (try it.next()) |found| if (found[0] == card) return .{ e.place(card).x + if (app.right_to_left) found[1].right() - 12 else found[1].x + 12, e.place(card).y + found[1].centerY() };
        unreachable;
    }
    fn dragTo(e: *Example, card: *flitz.Widget, x: i32, y: i32) !void {
        try holdTo(&e.s, e.window, try e.tab(card), .{ x, y });
    }
    fn drop(e: *Example, x: i32, y: i32) !void {
        try mouse(&e.s, e.window, x, y, false);
    }
    fn expectSaved(e: *Example, expected: []const u8) !void {
        const text = try e.d.save(testing.allocator);
        defer testing.allocator.free(text);
        // Without the sizes, which depend on the font.
        var out: std.ArrayList(u8) = .empty;
        defer out.deinit(testing.allocator);
        var words = std.mem.tokenizeScalar(u8, text, ' ');
        while (words.next()) |word| if (std.mem.indexOfScalar(u8, word, '.') == null) try out.print(testing.allocator, "{s}{s}", .{ if (out.items.len == 0) "" else " ", word });
        try testing.expectEqualStrings(expected, out.items);
    }
};

const begin = "row 2 tabs 0 1 Files column 2 tabs 0 2 Text Other tabs 0 1 Messages";

test "places of panels" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    try e.expectSaved(begin);
    const files = e.place(e.files);
    const text = e.place(e.text);
    const messages = e.place(e.messages);
    // Each has the size that it wants.
    try expect(100 <= files.w and files.w <= 110);
    try expect(300 <= text.w and text.w <= 310 and 200 <= text.h);
    try expect(files.right() < text.x and text.x < files.right() + 10);
    try expectEqual(text.x, messages.x);
    try expect(text.bottom() < messages.y);
    try expectEqual(files.bottom(), messages.bottom());
    try expect(e.text.visible() and !e.other.visible());
    // The one in the middle gets what is left over.
    const size = e.window.widget().rect;
    try e.s.headless.post(e.window, .{ .rect = .init(0, 0, size.w + 200, size.h + 100) });
    try app.check();
    try expectEqual(files.w, e.place(e.files).w);
    try expectEqual(messages.h, e.place(e.messages).h);
    try expectEqual(text.w + 200, e.place(e.text).w);
    try expectEqual(text.h + 100, e.place(e.text).h);
    // Without it all of them do.
    e.d.main = null;
    e.d.group.widget.relayout();
    try app.check();
    const before = e.place(e.files).w;
    try e.s.headless.post(e.window, .{ .rect = .init(0, 0, 2 * size.w, size.h) });
    try app.check();
    try expect(before < e.place(e.files).w);
    // Too small for everything.
    try e.s.headless.post(e.window, .{ .rect = .init(0, 0, 9, 7) });
    try app.check();
    try e.s.headless.post(e.window, .{ .rect = .init(0, 0, size.w, size.h) });
    try app.check();
    try expectEqual(0, shared.calls);
}

test "edges between panels" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const files = e.place(e.files);
    const messages = e.place(e.messages);
    const x = files.right() + 2;
    try moveTo(&e.s, e.window, x, 50);
    try expectEqual(.we, e.d.group.widget.cursor);
    try moveTo(&e.s, e.window, files.right() + 60, messages.y - 2);
    try expectEqual(.ns, e.d.group.widget.cursor);
    try holdTo(&e.s, e.window, .{ x, 50 }, .{ x + 40, 50 });
    try expectEqual(files.w + 40, e.place(e.files).w);
    try expectEqual(0, shared.calls);
    try e.drop(x + 40, 50);
    try expectEqual(1, shared.calls);
    try expectEqual(.resized, e.d.reason);
    // The other edge has not moved, and it stays when a panel goes elsewhere.
    try expect(messages.h == e.place(e.messages).h);
    try expectEqual(messages.right(), e.place(e.messages).right());
    // Escape puts it back.
    try holdTo(&e.s, e.window, .{ x + 40, 50 }, .{ x + 90, 50 });
    try press(&e.s, e.window, .escape, "");
    try expectEqual(files.w + 40, e.place(e.files).w);
    try e.drop(x + 90, 50);
    try expectEqual(1, shared.calls);
    // Neither can be made too small.
    try holdTo(&e.s, e.window, .{ x + 40, 50 }, .{ -500, 50 });
    try expect(20 < e.place(e.files).w);
    try moveTo(&e.s, e.window, 5000, 50);
    try expect(20 < e.place(e.text).w);
    try e.drop(x, 50);
}

test "dragging panels" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const text = e.place(e.text);
    // Beside the one that it was with.
    try e.dragTo(e.other, text.right() - 20, text.centerY());
    const landing = e.d.landing.?;
    try expectEqual(.after, landing.side);
    try expect(text.x < landing.rect.x and landing.rect.right() == text.right());
    // Nothing yet, and escape leaves it so.
    try e.expectSaved("row 2 tabs 0 1 Files column 2 tabs 1 2 Text Other tabs 0 1 Messages");
    try press(&e.s, e.window, .escape, "");
    try expect(e.d.landing == null);
    try e.drop(text.right() - 20, text.centerY());
    try e.expectSaved(begin);
    try expectEqual(0, shared.calls);

    try e.dragTo(e.other, text.right() - 20, text.centerY());
    try e.drop(text.right() - 20, text.centerY());
    try expect(e.d.landing == null);
    try e.expectSaved("row 2 tabs 0 1 Files column 2 row 2 tabs 0 1 Text tabs 0 1 Other tabs 0 1 Messages");
    // It is where it was shown.
    try expectEqual(landing.rect, e.place(e.other));
    try expect(e.text.visible() and e.other.visible());
    try expectEqual(1, shared.calls);
    try expectEqual(.moved, e.d.reason);
    try expectEqual(e.other, e.d.current.?);
    // In the middle of another one: together with it. Its old place goes away, and so does the row.
    const messages = e.place(e.messages);
    try e.dragTo(e.other, messages.centerX(), messages.centerY() + 4);
    try expect(e.d.landing == null);
    try e.drop(messages.centerX(), messages.centerY() + 4);
    try e.expectSaved("row 2 tabs 0 1 Files column 2 tabs 0 1 Text tabs 1 2 Messages Other");
    try expect(e.other.visible() and !e.messages.visible());
    try expectEqual(2, shared.calls);
    try expectEqual(5, e.d.group.widget.asGroup().?.children.items.len + 2);

    // To the side of everything. The column has only one row then, and is gone.
    const all = e.d.group.widget.rect;
    try e.dragTo(e.files, all.centerX(), all.bottom() - 3);
    try expect(e.d.landing.?.near == null);
    try e.drop(all.centerX(), all.bottom() - 3);
    try e.expectSaved("column 3 tabs 0 1 Text tabs 1 2 Messages Other tabs 0 1 Files");
    try expectEqual(all.w, e.place(e.files).w);
    try expectEqual(all.bottom(), e.place(e.files).bottom());
    // Where it is already nothing would change.
    try e.dragTo(e.files, all.centerX(), all.bottom() - 3);
    try expect(e.d.landing == null);
    try e.drop(all.centerX(), all.bottom() - 3);
    try expectEqual(3, shared.calls);
    // Also a bit outside.
    try e.dragTo(e.files, all.centerX(), -5);
    try expectEqual(.above, e.d.landing.?.side);
    try e.drop(all.centerX(), -5);
    try e.expectSaved("column 3 tabs 0 1 Files tabs 0 1 Text tabs 1 2 Messages Other");
    // The tab key follows what is seen.
    try expect(e.d.group.children.items[0] == e.files.parentWidget().?);
}

test "places keep their size when another panel comes there" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const files = e.place(e.files);
    const text = e.place(e.text);
    try e.dragTo(e.other, files.centerX(), files.centerY());
    try e.drop(files.centerX(), files.centerY());
    try e.expectSaved("row 2 tabs 1 2 Files Other column 2 tabs 0 1 Text tabs 0 1 Messages");
    try expectEqual(files, e.place(e.other));
    try expectEqual(text, e.place(e.text));
}

test "panels without a main one share what there is" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    e.d.main = null;
    const text = e.place(e.text);
    const files = e.place(e.files);
    try e.dragTo(e.other, text.right() - 20, text.centerY());
    const landing = e.d.landing.?;
    try e.drop(text.right() - 20, text.centerY());
    // About where it was shown, as the space between them comes from both.
    try expect(@abs(landing.rect.w - e.place(e.other).w) <= e.d.gap());
    try expect(@abs(e.place(e.text).w - e.place(e.other).w) <= 2);
    try expectEqual(files, e.place(e.files));
}

test "an inner edge between panels that go away" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const messages = e.place(e.messages);
    const x = messages.centerX();
    try holdTo(&e.s, e.window, .{ x, messages.y - 2 }, .{ x, messages.y - 20 });
    try expectEqual(messages.h + 18, e.place(e.messages).h);
    try e.d.close(e.messages);
    try app.check();
    try moveTo(&e.s, e.window, x, messages.y - 40);
    try e.drop(x, messages.y - 40);
    try e.expectSaved("row 2 tabs 0 1 Files tabs 0 2 Text Other closed Messages below 2 Text Other");
}

test "panels with the keyboard" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const t = e.text.parentWidget().?;
    app.setFocus(t);
    try hold(&e.s, e.window, .right, .{});
    try expect(e.other.visible());
    try expectEqual(.chosen, e.d.reason);
    try hold(&e.s, e.window, .up, .{ .ctrl = true, .shift = true });
    try e.expectSaved("row 2 tabs 0 1 Files column 3 tabs 0 1 Other tabs 0 1 Text tabs 0 1 Messages");
    // Its tab has the focus still, and as it is alone it goes to the side of everything now.
    try expect(e.other.parentWidget().?.isFocused());
    try hold(&e.s, e.window, .right, .{ .ctrl = true, .shift = true });
    try e.expectSaved("row 3 tabs 0 1 Files column 2 tabs 0 1 Text tabs 0 1 Messages tabs 0 1 Other");
    const calls = shared.calls;
    try hold(&e.s, e.window, .right, .{ .ctrl = true, .shift = true });
    try expectEqual(calls, shared.calls);
    // To the next place.
    try hold(&e.s, e.window, .right, .{ .alt = true, .shift = true });
    try e.expectSaved("row 2 tabs 1 2 Files Other column 2 tabs 0 1 Text tabs 0 1 Messages");
    try hold(&e.s, e.window, .delete, .{});
    try expectEqual(.closed, e.d.reason);
    try e.expectSaved("row 2 tabs 0 1 Files column 2 tabs 0 1 Text tabs 0 1 Messages closed Other inside 1 Files");
}

test "closing and opening panels" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const files = e.place(e.files);
    const size = e.window.widget().rect;
    const x = files.right() + 2;
    try holdTo(&e.s, e.window, .{ x, 50 }, .{ x + 30, 50 });
    try e.drop(x + 30, 50);
    try expect(e.files.takeFocus());
    try e.d.close(e.files);
    try app.check();
    try e.expectSaved("column 2 tabs 0 2 Text Other tabs 0 1 Messages closed Files before 3 Text Other Messages");
    try expect(!e.d.isOpen(e.files) and !e.files.visible());
    // Something still has the focus.
    try expect(e.text.isFocused());
    // Beside both of the others again, and as wide as it was.
    try e.d.open(e.files);
    try app.check();
    try e.expectSaved(begin);
    try expectEqual(files.w + 30, e.place(e.files).w);
    // Those that were beside it are gone in part.
    try e.d.close(e.messages);
    e.other.destroy();
    try e.d.open(e.messages);
    try app.check();
    try e.expectSaved("row 2 tabs 0 1 Files column 2 tabs 0 1 Text tabs 0 1 Messages");
    // Its place is empty now, and one that is closed can be destroyed, too.
    try e.d.close(e.messages);
    e.messages.destroy();
    try app.check();
    try e.expectSaved("row 2 tabs 0 1 Files tabs 0 1 Text");
    // The cross.
    const t = flitz.TabGroup.fromWidget(e.files.parentWidget().?).?;
    var it = try t.tabs();
    const tab = (try it.next()).?;
    const cross = t.crossOf(e.files, tab[1]);
    try expect(!cross.isEmpty());
    try e.s.headless.click(e.window, e.place(e.files).x + cross.centerX(), cross.centerY());
    try app.check();
    try expectEqual(.closed, e.d.reason);
    try expectEqual(e.files, e.d.current.?);
    // The main one has none.
    const main = flitz.TabGroup.fromWidget(e.text.parentWidget().?).?;
    it = try main.tabs();
    try expect(main.crossOf(e.text, (try it.next()).?[1]).isEmpty());
    e.text.destroy();
    try app.check();
    try e.expectSaved("none closed Files before 0");
    // The window keeps its size meanwhile, but one that never had panels is small.
    try expectEqual(size, e.window.widget().rect);
    const other: *DockGroup = try .create(&e.window.group, .{});
    try expectEqual(other.group.widget.scaled(48), (try other.group.widget.measure()).w);
    other.group.widget.destroy();
    try e.d.open(e.files);
    try app.check();
    try e.expectSaved("tabs 0 1 Files");
}

test "arrangement as text" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const x = e.place(e.files).right() + 2;
    try holdTo(&e.s, e.window, .{ x, 50 }, .{ x + 30, 50 });
    try e.drop(x + 30, 50);
    const odd: *flitz.Button = try .create(&e.d.group, .{}, "Odd");
    try e.d.add(&odd.widget, .{ .name = "100% odd", .near = e.files, .side = .below });
    try e.d.close(e.other);
    try app.check();
    const text = try e.d.save(testing.allocator);
    defer testing.allocator.free(text);
    const files = e.place(e.files);
    const messages = e.place(e.messages);
    try e.d.add(e.messages, .{ .near = e.files, .side = .inside });
    try e.d.close(&odd.widget);
    try e.d.open(e.other);
    try e.d.open(e.messages);
    try app.check();
    try expect(e.messages.takeFocus());
    try expect(!files.eql(e.place(e.files)));

    try expect(try e.d.restore(text));
    try app.check();
    try expectEqual(files, e.place(e.files));
    try expectEqual(messages, e.place(e.messages));
    try expect(e.messages.isFocused());
    const again = try e.d.save(testing.allocator);
    defer testing.allocator.free(again);
    try testing.expectEqualStrings(text, again);
    try e.d.open(e.other);
    try app.check();
    try expect(e.other.parent == e.text.parent);

    // Nothing changes with something else.
    const before = try e.d.save(testing.allocator);
    defer testing.allocator.free(before);
    for ([_][]const u8{ "", "abc", "row", "row 1 2 tabs 1 0 1 Text", "tabs -4 0 1 Text", "tabs nan 0 1 Text", "tabs 1 0 9 Text", "tabs 1 0 1 %4", "tabs 1 0 1 %zz", "none closed Text up 1 0", "none more" }) |wrong| {
        try expect(!try e.d.restore(wrong));
    }
    const deep = try testing.allocator.alloc(u8, 8 * 9000);
    defer testing.allocator.free(deep);
    for (deep, 0..) |*b, i| b.* = "row 1 1 "[i % 8];
    try expect(!try e.d.restore(deep));
    const after = try e.d.save(testing.allocator);
    defer testing.allocator.free(after);
    try testing.expectEqualStrings(before, after);
    // Names that nobody has, one that is there twice, rows with nothing in them, and panels that are not mentioned.
    try expect(try e.d.restore("row 0 4 tabs 50 7 2 Text Gone column 9 0 tabs 9 0 1 Gone tabs 90 0 2 Text Files"));
    try app.check();
    try e.expectSaved("row 5 tabs 0 1 Text tabs 0 1 Files tabs 0 1 Other tabs 0 1 Messages tabs 0 1 100%25%20odd");
}

test "panels from right to left" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    app.right_to_left = true;
    e.window.widget().relayout();
    e.d.group.widget.relayout();
    try app.check();
    const all = e.d.group.widget.rect;
    try expectEqual(all.right(), e.place(e.files).right());
    const w = e.place(e.files).w;
    const x = e.place(e.files).x - 3;
    try holdTo(&e.s, e.window, .{ x, 50 }, .{ x - 30, 50 });
    try e.drop(x - 30, 50);
    try expectEqual(w + 30, e.place(e.files).w);
    try e.dragTo(e.messages, 2, all.centerY());
    const landing = e.d.landing.?;
    try expectEqual(.after, landing.side);
    try expectEqual(0, landing.rect.x);
    try e.drop(2, all.centerY());
    try e.expectSaved("row 3 tabs 0 1 Files tabs 0 2 Text Other tabs 0 1 Messages");
    try expectEqual(0, e.place(e.messages).x);
}

/// Destroys the group while one of its panels is dropped, or takes a panel away.
fn destroyIt(w: *flitz.Widget, data: ?*anyopaque) void {
    _ = data;
    w.destroy();
}

test "panels that go away" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const text = e.place(e.text);
    // While it is dragged.
    try e.dragTo(e.other, text.right() - 20, text.centerY());
    e.other.destroy();
    try app.check();
    try moveTo(&e.s, e.window, text.centerX(), text.centerY());
    try e.drop(text.centerX(), text.centerY());
    try e.expectSaved("row 2 tabs 0 1 Files column 2 tabs 0 1 Text tabs 0 1 Messages");
    // The one below the mouse.
    const messages = e.place(e.messages);
    try e.dragTo(e.files, messages.right() - 20, messages.centerY() + 4);
    try expect(e.d.landing != null);
    e.messages.destroy();
    try e.drop(messages.right() - 20, messages.centerY() + 4);
    // An edge that is dragged.
    try e.expectSaved("row 2 tabs 0 1 Files tabs 0 1 Text");
    const x = e.place(e.files).right() + 2;
    try holdTo(&e.s, e.window, .{ x, 50 }, .{ x + 10, 50 });
    try e.d.close(e.files);
    try app.check();
    try moveTo(&e.s, e.window, x + 20, 50);
    try e.drop(x + 20, 50);
    try e.d.open(e.files);
    try app.check();
    e.d.group.widget.setCallback(destroyIt, null);
    try e.dragTo(e.files, text.centerX(), e.d.group.widget.rect.bottom() - 3);
    try e.drop(text.centerX(), e.d.group.widget.rect.bottom() - 3);
    try expectEqual(0, e.window.group.children.items.len);
}

/// Drops the tab this far from the window, and returns the new one.
fn dropOutside(e: *Example, card: *flitz.Widget) !*flitz.Window {
    const at = [2]i32{ e.window.widget().rect.w + 80, 60 };
    try e.dragTo(card, at[0], at[1]);
    try expect(e.d.landing == null);
    try expect(flitz.TabGroup.fromWidget(card.parentWidget().?).?.is_out);
    try e.drop(at[0], at[1]);
    try app.check();
    return e.d.windowOf(card).?;
}

/// The middle of a tab in another window, and drags it to a place in the window of the group.
fn dragBack(e: *Example, window: *flitz.Window, card: *flitz.Widget, x: i32, y: i32) !void {
    const start = try e.tab(card);
    const a = window.widget().rect;
    const b = e.window.widget().rect;
    try holdTo(&e.s, window, start, .{ b.x + x - a.x, b.y + y - a.y });
}

test "panels in windows of their own" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const own = e.window.widget().rect;
    const window = try dropOutside(&e, e.files);
    try expect(window.isShown() and e.files.visible() and e.d.isOpen(e.files));
    try testing.expectEqualStrings("Files", window.widget().label);
    try expectEqual(.moved, e.d.reason);
    try expectEqual(1, shared.calls);
    // As large as it measures, and the tab is below the mouse.
    const r = window.widget().rect;
    try expect(100 <= r.w and r.w <= 120 and 200 <= r.h);
    try expect(own.x + own.w < r.right() and own.right() + 80 - 30 < r.x and r.y < own.y + 60 and own.y + 60 < r.y + 40);
    try expectEqual(own, e.window.widget().rect);
    // The main one never leaves, and one that is alone in a window has it already.
    // Its other window is not there.
    try e.dragTo(e.text, own.w + 80, own.h + 300);
    try expect(!flitz.TabGroup.fromWidget(e.text.parentWidget().?).?.is_out);
    try press(&e.s, e.window, .escape, "");
    try e.drop(own.w + 80, own.h + 300);
    try holdTo(&e.s, window, try e.tab(e.files), .{ 700, 500 });
    try expect(!flitz.TabGroup.fromWidget(e.files.parentWidget().?).?.is_out);
    try mouse(&e.s, window, 700, 500, false);
    try expectEqual(1, shared.calls);
    // Nor does the main one go to the others there, with the mouse or the keyboard.
    const strip = try e.tab(e.files);
    try e.dragTo(e.text, r.x + strip[0] - own.x, r.y + strip[1] - own.y);
    try expect(flitz.TabGroup.fromWidget(e.files.parentWidget().?).?.landing == null);
    try e.drop(r.x + strip[0] - own.x, r.y + strip[1] - own.y);
    const main = flitz.TabGroup.fromWidget(e.text.parentWidget().?).?;
    app.setFocus(&main.group.widget);
    main.setCurrent(e.text);
    for (0..4) |_| {
        try hold(&e.s, e.window, .right, .{ .alt = true, .shift = true });
        try expect(e.d.windowOf(e.text) == null);
        app.setFocus(e.text.parentWidget().?);
    }
    try e.d.takeOut(e.text, null);
    try expect(e.d.windowOf(e.text) == null);
    shared.calls = 1;
    // Another one goes there, too, with the keyboard.
    const messages = flitz.TabGroup.fromWidget(e.messages.parentWidget().?).?;
    app.setFocus(&messages.group.widget);
    try e.s.headless.post(e.window, .focus_in);
    while (e.d.windowOf(e.messages) == null) try hold(&e.s, e.window, .right, .{ .alt = true, .shift = true });
    try app.check();
    try expectEqual(window, e.d.windowOf(e.messages).?);
    try testing.expectEqualStrings("Messages", window.widget().label);
    // Back to a side of a panel, where a frame shows it in the other window.
    const text = e.place(e.text);
    try dragBack(&e, window, e.messages, text.centerX(), text.bottom() - 20);
    try expectEqual(.below, e.d.landing.?.side);
    try press(&e.s, window, .escape, "");
    try expect(e.d.landing == null);
    try mouse(&e.s, window, 0, 0, false);
    try dragBack(&e, window, e.messages, text.centerX(), text.bottom() - 20);
    const landing = e.d.landing.?;
    const back = window.widget().rect;
    try mouse(&e.s, window, own.x + text.centerX() - back.x, own.y + text.bottom() - 20 - back.y, false);
    try app.check();
    try expectEqual(landing.rect, e.place(e.messages));
    try testing.expectEqualStrings("Files", window.widget().label);
    // Into the tabs of the others. The window has none then, and is gone.
    const n = app.windows.items.len;
    const now = e.place(e.text);
    try dragBack(&e, window, e.files, now.centerX(), now.centerY());
    try expect(e.d.landing == null);
    const at = window.widget().rect;
    try mouse(&e.s, window, own.x + now.centerX() - at.x, own.y + now.centerY() - at.y, false);
    try app.check();
    try app.check();
    try expectEqual(n - 1, app.windows.items.len);
    try expectEqual(0, e.d.floats.items.len);
    try expect(e.files.parent == e.text.parent);
    try expectEqual(own, e.window.widget().rect);
}

test "a window of panels above the group" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const own = e.window.widget().rect;
    try e.d.takeOut(e.files, .init(own.x + 20, own.y + 40, 200, 220));
    try app.check();
    const window = e.d.windowOf(e.files).?;
    const r = window.widget().rect;
    // It is in the way, also where a side of a panel is below it.
    const text = e.place(e.text);
    try expect(r.contains(own.x + text.x + 20, own.y + text.centerY()));
    try dragBack(&e, window, e.files, text.x + 20, text.centerY());
    try expect(e.d.landing == null);
    try dragBack(&e, window, e.files, text.right() - 20, text.centerY());
    try expect(e.d.landing != null);
    try press(&e.s, window, .escape, "");
    try mouse(&e.s, window, 5, 5, false);
}

test "a panel back from its window with the keyboard" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const window = try dropOutside(&e, e.files);
    const t = flitz.TabGroup.fromWidget(e.files.parentWidget().?).?;
    try e.s.headless.post(e.window, .focus_out);
    try e.s.headless.post(window, .focus_in);
    try app.check();
    app.setFocus(&t.group.widget);
    try hold(&e.s, window, .left, .{ .ctrl = true, .shift = true });
    try app.check();
    try app.check();
    try e.expectSaved(begin);
    try expectEqual(1, app.windows.items.len);
    // Not if the program does not want that.
    e.d.has_windows = false;
    try e.dragTo(e.files, e.window.widget().rect.w + 80, 60);
    try expect(!flitz.TabGroup.fromWidget(e.files.parentWidget().?).?.is_out);
    try e.drop(e.window.widget().rect.w + 80, 60);
    try expectEqual(1, app.windows.items.len);
}

test "windows of panels that are closed" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const window = try dropOutside(&e, e.files);
    try e.d.takeOut(e.messages, null);
    try e.d.add(e.messages, .{ .near = e.files, .side = .inside });
    try app.check();
    // It was put into the first place of the group, as add() knows nothing of windows.
    try expect(e.d.windowOf(e.messages) == null);
    try e.d.takeOut(e.messages, .init(300, 200, 250, 150));
    try app.check();
    try app.check();
    try expectEqual(3, app.windows.items.len);
    const other = e.d.windowOf(e.messages).?;
    try expectEqual(flitz.Rectangle.init(300, 200, 250, 150).x, other.widget().rect.x);
    // The user closes the first one, and it opens where it was.
    const place = window.widget().rect;
    shared.calls = 0;
    try e.s.headless.post(window, .close);
    try app.check();
    try app.check();
    try expectEqual(2, app.windows.items.len);
    try expectEqual(1, shared.calls);
    try expectEqual(.closed, e.d.reason);
    try expectEqual(e.files, e.d.current.?);
    try expect(!e.d.isOpen(e.files));
    try e.d.open(e.files);
    try app.check();
    try expectEqual(place, e.d.windowOf(e.files).?.widget().rect);
    // The windows go away and come back with that of the group.
    e.window.hide();
    try app.check();
    try expectEqual(0, app.windows.items.len);
    try expect(e.d.isOpen(e.files) and e.d.isOpen(e.messages));
    try e.window.show();
    try app.check();
    try app.check();
    try expectEqual(3, app.windows.items.len);
    try expectEqual(place, e.d.windowOf(e.files).?.widget().rect);
    // One that is destroyed takes its window along.
    e.files.destroy();
    try app.check();
    try app.check();
    try expectEqual(2, app.windows.items.len);
}

test "a window with several panels is closed" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    e.d.main = null;
    try e.d.takeOut(e.files, null);
    const t = flitz.TabGroup.fromWidget(e.files.parentWidget().?).?;
    for ([_]*flitz.Widget{ e.messages, e.text }) |card| {
        const old = flitz.TabGroup.fromWidget(card.parentWidget().?).?;
        try old.give(card, t, 9, null);
    }
    try app.check();
    const window = e.d.windowOf(e.text).?;
    try expectEqual(3, t.group.children.items.len);
    shared.calls = 0;
    try e.s.headless.post(window, .close);
    try app.check();
    try app.check();
    try expectEqual(1, shared.calls);
    // "Text" cannot be closed, so it goes back.
    try expect(e.d.isOpen(e.text) and e.d.windowOf(e.text) == null and e.text.reallyVisible());
    try expect(!e.d.isOpen(e.files) and !e.d.isOpen(e.messages));
    // The others open together again.
    try e.d.close(e.text);
    try e.d.open(e.messages);
    try e.d.open(e.files);
    try app.check();
    try expect(e.d.windowOf(e.files).? == e.d.windowOf(e.messages).?);
    try expect(e.files.reallyVisible() and !e.messages.reallyVisible());
}

test "the group is empty while all panels are in windows" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const own = e.window.widget().rect;
    e.d.main = null;
    for ([_]*flitz.Widget{ e.files, e.text, e.other, e.messages }) |card| try e.d.takeOut(card, null);
    try app.check();
    try expect(e.d.root == null);
    try expectEqual(5, app.windows.items.len);
    try expectEqual(own, e.window.widget().rect);
    const window = e.d.windowOf(e.text).?;
    // The others would be in the way.
    for ([_]*flitz.Widget{ e.files, e.other, e.messages }) |card| try e.d.close(card);
    try e.s.headless.post(window, .{ .rect = .init(own.x + own.w + 100, own.y, 320, 240) });
    try app.check();
    try dragBack(&e, window, e.text, 100, 100);
    const landing = e.d.landing orelse return error.NoLanding;
    try expectEqual(own.w, landing.rect.w);
    const r = window.widget().rect;
    try mouse(&e.s, window, own.x + 100 - r.x, own.y + 100 - r.y, false);
    try app.check();
    try expectEqual(own.w, e.place(e.text).w);
    try expect(e.d.windowOf(e.text) == null);
}

test "letters in the names of panels do not close windows" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    e.files.setLabel("&Files");
    const window = try dropOutside(&e, e.files);
    try testing.expectEqualStrings("Files", window.widget().label);
    e.files.setLabel("R&D");
    e.files.flags.raw_label = true;
    try app.check();
    try testing.expectEqualStrings("R&D", window.widget().label);
    try e.s.headless.post(e.window, .focus_out);
    try e.s.headless.post(window, .focus_in);
    for ([_]flitz.event.Key{ .char('d'), .escape }) |key| {
        try press(&e.s, window, key, "");
        try hold(&e.s, window, key, .{ .alt = true });
        try expect(window.isShown());
    }
}

test "windows of a group that is hidden, and with one panel left in it" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    const window = try dropOutside(&e, e.files);
    e.d.group.widget.hide();
    try app.check();
    try expect(!window.isShown() and e.window.isShown());
    e.d.group.widget.show();
    try app.check();
    try app.check();
    try expect(window.isShown());
    for ([_]*flitz.Widget{ e.other, e.messages }) |card| try e.d.close(card);
    try app.check();
    try e.s.headless.post(e.window, .focus_out);
    try e.s.headless.post(window, .focus_in);
    try app.check();
    app.setFocus(e.files.parentWidget().?);
    try hold(&e.s, window, .right, .{ .ctrl = true, .shift = true });
    try app.check();
    try expect(e.d.windowOf(e.files) == null);
    try expect(e.place(e.text).right() < e.place(e.files).x);
}

test "windows of panels as text" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    try e.d.takeOut(e.files, .init(300, 200, 250, 260));
    const t = flitz.TabGroup.fromWidget(e.files.parentWidget().?).?;
    const old = flitz.TabGroup.fromWidget(e.other.parentWidget().?).?;
    try old.give(e.other, t, 9, null);
    try e.d.takeOut(e.messages, .init(20, 400, 320, 130));
    try app.check();
    try e.d.close(e.messages);
    try app.check();
    const text = try e.d.save(testing.allocator);
    defer testing.allocator.free(text);
    try expect(std.mem.indexOf(u8, text, " window 300 200 ") != null);
    try expect(std.mem.indexOf(u8, text, " at 20 400 ") != null);
    const place = e.d.windowOf(e.files).?.widget().rect;
    for ([_]*flitz.Widget{ e.files, e.other, e.messages }) |card| try e.d.add(card, .{});
    try app.check();
    try app.check();
    try expectEqual(1, app.windows.items.len);
    for (0..2) |_| {
        try expect(try e.d.restore(text));
        try app.check();
        try app.check();
        try expectEqual(2, app.windows.items.len);
        try expectEqual(place, e.d.windowOf(e.files).?.widget().rect);
        try expect(e.other.reallyVisible() and !e.files.reallyVisible());
        const again = try e.d.save(testing.allocator);
        defer testing.allocator.free(again);
        try testing.expectEqualStrings(text, again);
    }
    try e.d.open(e.messages);
    try expectEqual(20, e.d.windowOf(e.messages).?.widget().rect.x);
    for ([_][]const u8{ "none window 1 2 3 0 1 Files", "none window 1 2 -3 4 0 1 Files", "none window 1 2 999999999999 4 0 1 Files", "none closed Files after 0 0 at 1 2 3" }) |wrong| try expect(!try e.d.restore(wrong));
    try expect(try e.d.restore("tabs 0 0 1 Other window 300 200 200 200 0 2 Files Text"));
    try app.check();
    try expect(e.d.windowOf(e.files) != null and e.d.windowOf(e.text) == null and e.text.reallyVisible());
    // Far away, such as on a monitor that is not there any more.
    try expect(try e.d.restore("tabs 0 0 1 Text window 90000 -90000 200 200 0 1 Files window 5 5 9 9 0 1 Gone"));
    try app.check();
    try app.check();
    const r = e.d.windowOf(e.files).?.widget().rect;
    try expect(0 <= r.x and r.right() <= 1920 and 0 < r.y and r.bottom() <= 1080);
}

test "the group goes away while panels are in windows" {
    var e: Example = undefined;
    try e.start();
    defer e.stop();
    // While one is dropped outside.
    e.d.group.widget.setCallback(destroyIt, null);
    try e.dragTo(e.files, e.window.widget().rect.w + 80, 60);
    try e.drop(e.window.widget().rect.w + 80, 60);
    try app.check();
    try expectEqual(1, app.windows.items.len);
    try expectEqual(0, e.window.group.children.items.len);
}
