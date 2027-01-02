// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A small spreadsheet. Cells can have formulas, such as =B2*1.19 or =sum(B2:B5). Select blocks with the mouse, type into the cells,
//! copy and paste, and undo it with ctrl+Z.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const Place = flitz.SheetView.Place;
const Range = flitz.SheetView.Range;
const Error = error{OutOfMemory};

const begin_with = [_][5][]const u8{
    .{ "Trip", "Price", "People", "Total", "Share" },
    .{ "Train", "38.5", "4", "=B2*C2", "=D2/D$7" },
    .{ "Hut", "24", "4", "=B3*C3", "=D3/D$7" },
    .{ "Food", "61.2", "1", "=B4*C4", "=D4/D$7" },
    .{ "Boat", "15", "3", "=B5*C5", "=D5/D$7" },
    .{ "", "", "", "", "" },
    .{ "All", "", "", "=sum(D2:D5)", "=sum(E2:E5)" },
};

const Sheet = struct {
    gpa: std.mem.Allocator,
    /// What the user has typed.
    cells: std.AutoHashMapUnmanaged(Place, []const u8) = .empty,
    /// The old texts of each change, and where a change begins.
    old: std.ArrayList(struct { place: Place, text: ?[]const u8 }) = .empty,
    changes: std.ArrayList(usize) = .empty,
    buffer: [64]u8 = undefined,
    /// What the formulas have given since the last change, or error.Loop while one is computed.
    known: std.AutoHashMapUnmanaged(Place, Failure!f64) = .empty,

    fn from(context: *anyopaque) *Sheet {
        return @ptrCast(@alignCast(context));
    }

    // These make it a source. Nothing is freed, as all of it comes from an arena.
    fn cell(context: *anyopaque, p: Place) Error!flitz.SheetView.Cell {
        const s = from(context);
        const text = s.cells.get(p) orelse return .{};
        const is_head = p.row == 0;
        if (text.len == 0 or text[0] != '=') return .{
            .text = text,
            .font = if (is_head) .helvetica_bold else null,
            .alignment = if (is_head and 0 < p.column) .right else .automatic,
        };
        const value = s.valueOf(p, 0) catch |err| return .{
            .text = switch (err) {
                error.Loop => "#loop",
                error.Wrong => "#wrong",
                error.Deep => "#deep",
            },
            .text_color = .rgb(190, 0, 0),
            .alignment = .center,
            .edit_text = text,
        };
        return .{ .text = std.fmt.bufPrint(&s.buffer, "{d:.2}", .{value}) catch "#wide", .edit_text = text, .color = .rgb(238, 245, 236) };
    }
    fn begin(context: *anyopaque, _: Range) Error!void {
        const s = from(context);
        try s.changes.append(s.gpa, s.old.items.len);
    }
    fn edit(context: *anyopaque, p: Place, text: []const u8) Error!bool {
        const s = from(context);
        const copy = try s.gpa.dupe(u8, text);
        try s.old.append(s.gpa, .{ .place = p, .text = s.cells.get(p) });
        try s.cells.put(s.gpa, p, copy);
        s.known.clearRetainingCapacity();
        return true;
    }
    fn end(_: *anyopaque, _: Range) void {
        showChosen();
    }
    fn filled(context: *anyopaque) flitz.SheetView.Source.Filled {
        var out: flitz.SheetView.Source.Filled = .{ .columns = 0, .rows = 0 };
        var it = from(context).cells.iterator();
        while (it.next()) |e| if (0 < e.value_ptr.len) {
            out.columns = @max(out.columns, e.key_ptr.column + 1);
            out.rows = @max(out.rows, e.key_ptr.row + 1);
        };
        return out;
    }

    fn undo(s: *Sheet) void {
        const start = s.changes.pop() orelse return;
        s.known.clearRetainingCapacity();
        while (start < s.old.items.len) {
            const o = s.old.pop().?;
            if (o.text) |text| s.cells.getPtr(o.place).?.* = text else _ = s.cells.remove(o.place);
        }
    }

    const Failure = error{ Loop, Wrong, Deep };

    fn valueOf(s: *Sheet, p: Place, depth: usize) Failure!f64 {
        const text = s.cells.get(p) orelse return 0;
        if (text.len == 0) return 0;
        if (text[0] != '=') return std.fmt.parseFloat(f64, text) catch error.Wrong;
        if (s.known.get(p)) |value| return value;
        // So many cells that depend on each other would need too much of the stack.
        if (depth == 1000) return error.Deep;
        // Whoever asks for it before it is known is a part of it.
        s.known.put(s.gpa, p, error.Loop) catch return error.Deep;
        const value = s.compute(text[1..], depth);
        // From another cell it may not be too deep.
        if (value == error.Deep) _ = s.known.remove(p) else s.known.getPtr(p).?.* = value;
        return value;
    }

    fn compute(s: *Sheet, text: []const u8, depth: usize) Failure!f64 {
        var f: Formula = .{ .s = s, .text = text, .depth = depth };
        const value = try f.sum();
        return if (f.at == f.text.len) value else error.Wrong;
    }
};

const Formula = struct {
    s: *Sheet,
    text: []const u8,
    at: usize = 0,
    depth: usize,

    fn next(f: *Formula) u8 {
        while (f.at < f.text.len and f.text[f.at] == ' ') f.at += 1;
        return if (f.at < f.text.len) f.text[f.at] else 0;
    }
    fn take(f: *Formula, c: u8) bool {
        if (f.next() != c) return false;
        f.at += 1;
        return true;
    }
    fn sum(f: *Formula) Sheet.Failure!f64 {
        var out = try f.product();
        while (true) {
            if (f.take('+')) out += try f.product() else if (f.take('-')) out -= try f.product() else return out;
        }
    }
    fn product(f: *Formula) Sheet.Failure!f64 {
        var out = try f.value();
        while (true) {
            if (f.take('*')) out *= try f.value() else if (f.take('/')) out /= try f.value() else return out;
        }
    }
    fn value(f: *Formula) Sheet.Failure!f64 {
        if (f.take('-')) return -try f.value();
        if (f.take('(')) {
            const out = try f.sum();
            return if (f.take(')')) out else error.Wrong;
        }
        const rest = f.text[f.at..];
        if (std.ascii.startsWithIgnoreCase(rest, "sum(")) {
            f.at += 4;
            const a = try f.place();
            if (!f.take(':')) return error.Wrong;
            const r: Range = .of(a, try f.place());
            if (!f.take(')') or 10_000 < r.columns() * r.rows()) return error.Wrong;
            var out: f64 = 0;
            for (r.first.row..r.last.row + 1) |y| for (r.first.column..r.last.column + 1) |x| {
                out += try f.s.valueOf(.{ .column = x, .row = y }, f.depth + 1);
            };
            return out;
        }
        if (std.ascii.isAlphabetic(f.next()) or f.next() == '$') return f.s.valueOf(try f.place(), f.depth + 1);
        const start = f.at;
        while (f.at < f.text.len and (std.ascii.isDigit(f.text[f.at]) or f.text[f.at] == '.')) f.at += 1;
        return std.fmt.parseFloat(f64, f.text[start..f.at]) catch error.Wrong;
    }
    /// Such as B7 or B$7, which is the same here.
    fn place(f: *Formula) Sheet.Failure!Place {
        var x: usize = 0;
        var y: usize = 0;
        _ = f.take('$');
        while (std.ascii.isAlphabetic(f.next()) and x < 10_000) : (f.at += 1) x = 26 * x + std.ascii.toUpper(f.text[f.at]) - 'A' + 1;
        _ = f.take('$');
        while (f.at < f.text.len and std.ascii.isDigit(f.text[f.at]) and y < 1_000_000) : (f.at += 1) y = 10 * y + f.text[f.at] - '0';
        return if (x == 0 or y == 0) error.Wrong else .{ .column = x - 1, .row = y - 1 };
    }
};

var sheet: Sheet = undefined;
var view: *flitz.SheetView = undefined;
var where: *flitz.Input = undefined;
var what: *flitz.Input = undefined;

fn selected(_: *flitz.Widget, _: ?*anyopaque) void {
    showChosen();
}
/// The name and the content of the cell, or the sum if several are selected.
fn showChosen() void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    const r = view.selected() orelse return;
    var a: [32]u8 = undefined;
    var b: [32]u8 = undefined;
    var buffer: [100]u8 = undefined;
    const p = view.selection.current;
    if (r.columns() * r.rows() == 1) {
        try where.setText(p.name(&a));
        return what.setText(sheet.cells.get(p) orelse "");
    }
    try where.setText(std.fmt.bufPrint(&buffer, "{s}:{s}", .{ r.first.name(&a), r.last.name(&b) }) catch unreachable);
    var sum: f64 = 0;
    var it = sheet.cells.iterator();
    while (it.next()) |e| if (r.contains(e.key_ptr.*)) {
        sum += sheet.valueOf(e.key_ptr.*, 0) catch 0;
    };
    try what.setText(std.fmt.bufPrint(&buffer, "Sum: {d:.2}", .{sum}) catch "");
}
fn undo(_: *flitz.Widget, _: ?*anyopaque) void {
    sheet.undo();
    view.group.widget.redraw();
    showChosen();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    sheet = .{ .gpa = process.arena.allocator() };
    for (begin_with, 0..) |texts, y| for (texts, 0..) |text, x| {
        if (0 < text.len) try sheet.cells.put(sheet.gpa, .{ .column = x, .row = y }, text);
    };
    const window: *flitz.Window = try .create(0, 0, "sheet");
    defer window.destroy();
    const g = &window.group;
    where = try .createOutput(g, .{}, "");
    const w = &where.widget;
    w.wanted.w = w.withPadding(try common.textRoom(w, "B100000:C100000", 1), w.style.get(.box)).w;
    what = try .createOutput(g, .{}, "");
    const undoes: *flitz.Button = try .create(g, .{}, "&Undo");
    try undoes.widget.addShortcut(.{ .key = .char('z'), .ctrl = true });
    undoes.widget.setCallback(undo, null);
    view = try .create(g, .{}, "");
    view.setSource(.{ .context = &sheet, .vtable = &.{
        .cell = Sheet.cell,
        .edit = Sheet.edit,
        .begin = Sheet.begin,
        .end = Sheet.end,
        .filled = Sheet.filled,
    } }, 16_384, 1_000_000);
    view.frozen = .{ .column = 1, .row = 1 };
    view.wanted_rows = 14;
    view.group.widget.setCallback(selected, null);
    view.select(.{ .column = 3, .row = 1 }, .{ .column = 3, .row = 4 });
    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(where), grow(what), fixed(undoes) })),
        grow(view),
    }), .{ .border = 8 });
    showChosen();
    _ = view.group.widget.takeFocus();
    try common.run(window);
}

test "cells that depend on many others" {
    const testing = std.testing;
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (0..2) |i| {
        var s: Sheet = .{ .gpa = a };
        try s.cells.put(a, .{ .column = 0, .row = 0 }, "1");
        // With two in each cell this would take forever if nothing was kept.
        for (1..900) |y| try s.cells.put(a, .{ .column = 0, .row = y }, if (i == 0) try std.fmt.allocPrint(a, "=A{d}+1", .{y}) else try std.fmt.allocPrint(a, "=A{d}+A{d}", .{ y, y }));
        try testing.expectEqual(if (i == 0) 900 else std.math.pow(f64, 2, 899), try s.valueOf(.{ .column = 0, .row = 899 }, 0));
        // A change is seen by all of them.
        _ = try Sheet.edit(&s, .{ .column = 0, .row = 0 }, "2");
        try testing.expectEqual(if (i == 0) 901 else std.math.pow(f64, 2, 900), try s.valueOf(.{ .column = 0, .row = 899 }, 0));
        // So is a loop, and that it is gone.
        _ = try Sheet.edit(&s, .{ .column = 0, .row = 0 }, "=A900");
        for ([_]usize{ 0, 450, 899 }) |y| try testing.expectError(error.Loop, s.valueOf(.{ .column = 0, .row = y }, 0));
        _ = try Sheet.edit(&s, .{ .column = 0, .row = 0 }, "1");
        // Too many at once, but not if they are computed from the top.
        for (900..3000) |y| try s.cells.put(a, .{ .column = 0, .row = y }, try std.fmt.allocPrint(a, "=A{d}", .{y}));
        try testing.expectError(error.Deep, s.valueOf(.{ .column = 0, .row = 2999 }, 0));
        for (0..3000) |y| _ = try s.valueOf(.{ .column = 0, .row = y }, 0);
    }
}
