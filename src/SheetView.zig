// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A sheet of cells, as in a spreadsheet: any number of columns and rows, of which the program is only asked for those in view. The user
//! selects a block of cells, types into them, and copies and pastes blocks, also from and to other programs. What is in the cells,
//! and what follows from them, is up to the program.
//!
//! For lists whose rows belong together, with columns that are known before, see Table.zig.

const std = @import("std");
const app = @import("app.zig");
const event = @import("event.zig");
const Event = event.Event;
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Font = @import("fonts.zig").Font;
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const fields = @import("fields.zig");
const in_place = @import("in_place.zig");
const label_text = @import("label_text.zig");
const SheetView = @This();
const Editing = in_place.Of(SheetView, "editing", .{ .give = giveText, .key = handleEditorKey });

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };
/// The field in which a cell is edited.
pub var editor_style: Style = .{ .parent = &Input.default_style, .box = &boxes.border.symbol };

/// Pixels are counted with 31 bits. There are never more than these.
pub const most_columns = 1 << 20;
pub const most_rows = 1 << 24;

pub const Place = struct {
    column: usize = 0,
    row: usize = 0,

    /// Such as "B7".
    pub fn name(p: Place, buffer: *[32]u8) []const u8 {
        const start = letters(buffer[0..12], p.column);
        const digits = std.fmt.bufPrint(buffer[start.len..], "{d}", .{p.row + 1}) catch unreachable;
        return buffer[0 .. start.len + digits.len];
    }
};

/// A block of cells.
pub const Range = struct {
    first: Place = .{},
    /// Also a part of it.
    last: Place = .{},

    /// With two opposite corners.
    pub fn of(a: Place, b: Place) Range {
        return .{
            .first = .{ .column = @min(a.column, b.column), .row = @min(a.row, b.row) },
            .last = .{ .column = @max(a.column, b.column), .row = @max(a.row, b.row) },
        };
    }
    pub fn columns(r: Range) usize {
        return r.last.column - r.first.column + 1;
    }
    pub fn rows(r: Range) usize {
        return r.last.row - r.first.row + 1;
    }
    pub fn contains(r: Range, p: Place) bool {
        return r.first.column <= p.column and p.column <= r.last.column and r.first.row <= p.row and p.row <= r.last.row;
    }
    fn isOne(r: Range) bool {
        return std.meta.eql(r.first, r.last);
    }
};

pub const Cell = struct {
    /// Only has to be valid until the next cell is asked for. There are no @ codes in it.
    text: []const u8 = "",
    alignment: Alignment = .automatic,
    /// Behind the text.
    color: ?Color = null,
    text_color: ?Color = null,
    font: ?Font = null,
    /// What the user gets to edit, if that is not the text: such as a formula.
    edit_text: ?[]const u8 = null,
    /// What is copied. If null this is the text.
    copy_text: ?[]const u8 = null,
    read_only: bool = false,

    /// Left is where one begins to read. Automatic is at the right for numbers.
    pub const Alignment = enum { automatic, left, center, right };
};

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    /// None of these may destroy the sheet or give it another source.
    pub const VTable = struct {
        cell: *const fn (*anyopaque, Place) Error!Cell,
        /// Keeps what the user has typed or pasted, or what is left after deleting: nothing. False if that cannot be used. The text is
        /// only valid during the call. Without this nothing can be edited.
        edit: ?*const fn (*anyopaque, Place, text: []const u8) Error!bool = null,
        /// Before and after one or more calls of edit() that belong together, such as those for pasting, with all cells that they may
        /// be for. A program that can undo keeps the old cells here.
        begin: ?*const fn (*anyopaque, Range) Error!void = null,
        end: ?*const fn (*anyopaque, Range) void = null,
        /// How many columns and rows at the start have something in them. Copying, deleting and the keys that go to the end stop
        /// there. Without this that is all of the sheet.
        filled: ?*const fn (*anyopaque) Filled = null,
        /// For the headings. They only have to be valid until the next one is asked for. Without them there are letters for the columns and
        /// numbers for the rows.
        columnName: ?*const fn (*anyopaque, usize) Error![]const u8 = null,
        rowName: ?*const fn (*anyopaque, usize) Error![]const u8 = null,
    };
    pub const Filled = struct { columns: usize, rows: usize };
};

/// The block goes from "anchor" to "corner".
const Selection = struct {
    current: Place = .{},
    anchor: Place = .{},
    corner: Place = .{},

    fn at(p: Place) Selection {
        return .{ .current = p, .anchor = p, .corner = p };
    }
};

/// A column that the user or the program has made wider or narrower. In pixels at the normal text size.
const Width = struct {
    column: usize,
    /// Null if it is as wide as the others.
    units: ?f32,
    /// What the program asked for. Only this counts for measure, or else the window would get larger when the user drags an edge.
    asked: ?f32 = null,
};

const Sizes = struct { column: i32 = 1, row: i32 = 1, head_w: i32 = 0, head_h: i32 = 0 };

const least_width = 6;

group: Group,
/// Change them with setSource() and setSize().
source: ?Source = null,
columns: usize = 0,
rows: usize = 0,
/// So many columns and rows at the start stay in view. Call relayout() of the widget after a change. If there is little room these are less.
frozen: Place = .{},
/// Letters above the columns and numbers beside the rows.
has_heads: bool = true,
/// If the tab key goes to the next cell. In the last column it goes to the next widget, and with shift in the first one to the one before.
tab_moves: bool = true,
/// If null it goes by the size of the text.
row_height: ?i32 = null,
/// How many it should have room for, see Widget.measure.
wanted_columns: u16 = 6,
wanted_rows: u16 = 10,
/// The cell for typing is "current". See select() and selected().
selection: Selection = .{},
/// Sorted by the column. Change them with setColumnWidth().
widths: std.ArrayList(Width) = .empty,
area: ScrollArea,
sizes: Sizes = .{},
/// What of "frozen" there is room for.
fixed: Place = .{},
/// The cell that is being edited. See startEdit() and stopEdit().
editing: ?Place = null,
/// The user has just begun to type into the cell, so all arrow keys go on to the next one.
is_typed: bool = false,
/// Made for the first cell that is edited.
editor: ?*Input = null,
/// While the mouse button is down.
held: ?struct {
    what: enum { cells, columns, rows, edge },
    old: Selection,
    /// For the edge of a column: which one, where it was taken, and how wide it was.
    column: usize = 0,
    from: i32 = 0,
    width: i32 = 0,
    old_width: Width = .{ .column = 0, .units = null },
} = null,
sets_cursor: bool = false,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back when the user has selected other cells.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*SheetView {
    const s = try app.gpa.create(SheetView);
    s.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &s.group.widget;
    errdefer w.destroy();
    s.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try s.area.init(&s.group);
    s.area.mirrors = true;
    try parent.add(w);
    return s;
}

fn from(w: *Widget) *SheetView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const s = from(w);
    s.widths.deinit(app.gpa);
    s.group.deinit();
    app.gpa.destroy(s);
}

/// The context has to live as long as the widget, or until there is another one. What is being edited is lost. The widths of the columns
/// stay.
pub fn setSource(s: *SheetView, source: ?Source, columns: usize, rows: usize) void {
    Editing.close(s);
    s.source = source;
    s.setSize(columns, rows);
    s.group.widget.redraw();
}

/// If the program has more or less columns or rows now. If only what is in the cells has changed, redraw() of the widget is enough.
pub fn setSize(s: *SheetView, columns: usize, rows: usize) void {
    s.columns = if (s.source == null or rows == 0) 0 else @min(columns, most_columns);
    s.rows = if (s.columns == 0) 0 else @min(rows, most_rows);
    if (s.editing) |e| if (s.columns <= e.column or s.rows <= e.row) Editing.close(s);
    s.held = null;
    for ([_]*Place{ &s.selection.current, &s.selection.anchor, &s.selection.corner }) |p| p.* = s.inside(p.*);
    s.group.widget.relayout();
    s.group.widget.redraw();
}

/// The nearest one that there is.
fn inside(s: *const SheetView, p: Place) Place {
    return .{ .column = @min(p.column, s.columns -| 1), .row = @min(p.row, s.rows -| 1) };
}

/// In pixels. Null is for as wide as the others are.
pub fn setColumnWidth(s: *SheetView, column: usize, width: ?i32) Error!void {
    const units = if (width) |w| s.unitsOf(w) else null;
    try s.setWidth(.{ .column = column, .units = units, .asked = units });
}

fn unitsOf(s: *const SheetView, width: i32) f32 {
    return @as(f32, @floatFromInt(@max(least_width, width))) * 1000 / @as(f32, @floatFromInt(s.group.widget.scaled(1000)));
}

/// By the user.
fn dragWidth(s: *SheetView, column: usize, width: i32) Error!void {
    const old = s.widthOf(column);
    try s.setWidth(.{ .column = column, .units = s.unitsOf(width), .asked = old.asked });
}

fn widthOf(s: *const SheetView, column: usize) Width {
    return for (s.widths.items) |v| {
        if (v.column == column) break v;
    } else .{ .column = column, .units = null };
}

fn setWidth(s: *SheetView, new: Width) Error!void {
    const column = new.column;
    const all = s.widths.items;
    const i = for (all, 0..) |v, i| {
        if (column <= v.column) break i;
    } else all.len;
    const is_there = i < all.len and all[i].column == column;
    if (new.units != null or new.asked != null) {
        if (is_there) all[i] = new else try s.widths.insert(app.gpa, i, new);
    } else if (is_there) _ = s.widths.orderedRemove(i);
    s.group.widget.relayout();
    s.group.widget.redraw();
}

pub fn columnWidth(s: *const SheetView, column: usize) i32 {
    return s.pixels(s.widthOf(column).units, s.sizes.column);
}

fn pixels(s: *const SheetView, units: ?f32, usual: i32) i32 {
    const one = @as(f32, @floatFromInt(s.group.widget.scaled(1000))) / 1000;
    return if (units) |u| @intFromFloat(std.math.clamp(@round(u * one), 1, 100_000)) else usual;
}

// The selection

/// Null if there are no cells.
pub fn selected(s: *const SheetView) ?Range {
    return if (s.columns == 0) null else .of(s.selection.anchor, s.selection.corner);
}

/// The first one becomes the current cell. Does not call back.
pub fn select(s: *SheetView, first: Place, corner: Place) void {
    const a = s.inside(first);
    _ = s.setSelection(.{ .current = a, .anchor = a, .corner = s.inside(corner) });
}

fn setSelection(s: *SheetView, new: Selection) bool {
    if (std.meta.eql(new, s.selection)) return false;
    s.selection = new;
    s.group.widget.redraw();
    return true;
}

/// This may call back, so do nothing after it.
fn change(s: *SheetView, new: Selection) void {
    if (s.setSelection(new)) s.group.widget.tellChange();
}

/// How far keys and copying go.
fn filled(s: *const SheetView) Source.Filled {
    const all: Source.Filled = .{ .columns = s.columns, .rows = s.rows };
    const source = s.source orelse return all;
    const f = (source.vtable.filled orelse return all)(source.context);
    return .{ .columns = @min(f.columns, s.columns), .rows = @min(f.rows, s.rows) };
}

/// Null if there is nothing in any of them.
fn filledPart(s: *const SheetView, r: Range) ?Range {
    const f = s.filled();
    if (f.columns <= r.first.column or f.rows <= r.first.row) return null;
    return .{ .first = r.first, .last = .{ .column = @min(r.last.column, f.columns - 1), .row = @min(r.last.row, f.rows - 1) } };
}

/// Scrolls until this cell is seen.
pub fn reveal(s: *SheetView, place: Place) Error!void {
    if (s.columns == 0) return;
    try s.ready();
    const a = &s.area;
    const p = s.inside(place);
    var r: Rectangle = .init(a.x, a.y, a.view.w, a.view.h);
    if (s.fixed.column <= p.column) {
        const x = s.columnX(p.column) - s.columnX(s.fixed.column);
        r.w = s.columnWidth(p.column);
        r.x = if (a.from_right) a.content.w - x - r.w else x;
    }
    if (s.fixed.row <= p.row) {
        r.y = s.rowY(p.row) - s.rowY(s.fixed.row);
        r.h = s.sizes.row;
    }
    a.reveal(r);
}

/// Places are only right after that.
fn ready(s: *SheetView) Error!void {
    const w = &s.group.widget;
    if (w.layout_damage.any()) try w.layout();
}

// Places

fn lineHeight(font: Font, size: f32) Error!i32 {
    const m = try app.fonts.metrics(font, size);
    return @intFromFloat(@ceil(m.ascent + m.descent));
}

fn margin(w: *const Widget) i32 {
    return w.scaled(3);
}

fn findSizes(s: *const SheetView) Error!Sizes {
    const w = &s.group.widget;
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const head_font = w.style.get(.label_font);
    const head_size = w.style.get(.label_size);
    var out: Sizes = .{
        .column = @as(i32, @intFromFloat(@ceil(try app.fonts.width(font, size, "0000000000")))) + 2 * margin(w),
        .row = @max(least_width, s.row_height orelse try lineHeight(font, size) + w.scaled(4)),
    };
    if (!s.has_heads) return out;
    out.head_h = try lineHeight(head_font, head_size) + w.scaled(4);
    var widest: f32 = 0;
    if (s.source != null and s.source.?.vtable.rowName != null) {
        // Not a million of them.
        for (0..@min(s.rows, 200)) |i| widest = @max(widest, try app.fonts.width(head_font, head_size, try s.rowName(i, undefined)));
    } else {
        var buffer: [24]u8 = undefined;
        const digits = std.fmt.bufPrint(&buffer, "{d}", .{@max(100, s.rows)}) catch unreachable;
        @memset(digits, '0');
        widest = try app.fonts.width(head_font, head_size, digits);
    }
    out.head_w = @as(i32, @intFromFloat(@ceil(widest))) + 2 * w.scaled(5);
    return out;
}

fn measure(w: *const Widget) Error!Widget.Size {
    const s = from(@constCast(w));
    const free = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const z = try s.findSizes();
    var across: i32 = z.head_w;
    for (0..s.wanted_columns) |i| across += s.pixels(s.widthOf(i).asked, z.column);
    return .{
        .w = across + Scrollbar.thickness + 1000 - free.w,
        .h = z.head_h + z.row * s.wanted_rows + Scrollbar.thickness + 1000 - free.h,
    };
}

fn layout(w: *Widget) Error!void {
    const s = from(w);
    try Widget.layoutDefault(w);
    const all = fields.inside(w);
    s.sizes = try s.findSizes();
    const z = &s.sizes;
    z.head_w = @min(z.head_w, @divTrunc(all.w, 2));
    z.head_h = @min(z.head_h, @divTrunc(all.h, 2));
    // There must be something left that can be scrolled.
    s.fixed = .{ .column = @min(s.frozen.column, s.columns), .row = @min(s.frozen.row, s.rows) };
    while (0 < s.fixed.column and @divTrunc((all.w - z.head_w) * 2, 3) < s.columnX(s.fixed.column)) s.fixed.column -= 1;
    while (0 < s.fixed.row and @divTrunc((all.h - z.head_h) * 2, 3) < s.rowY(s.fixed.row)) s.fixed.row -= 1;
    const x = z.head_w + s.columnX(s.fixed.column);
    const y = z.head_h + s.rowY(s.fixed.row);
    s.area.setLine(z.row);
    s.area.arrange(Widget.placedIn(.init(all.x + x, all.y + y, @max(0, all.w - x), @max(0, all.h - y)), all), .{
        .w = s.columnX(s.columns) - s.columnX(s.fixed.column),
        .h = s.rowY(s.rows) - s.rowY(s.fixed.row),
    });
    if (s.editing) |e| {
        var r = s.placeOf(e);
        // As wide as its text, if there is room.
        const part = s.paneOf(e);
        const room = if (app.right_to_left) r.right() - part.x else part.right() - r.x;
        const wide = @max(r.w, @min(room, try in_place.widthFor(s.editor.?)));
        if (app.right_to_left) r.x = r.right() - wide;
        r.w = wide;
        in_place.place(s.editor.?, r);
    }
    try s.group.layoutChildren();
}

/// From where the first column begins. Also for the end of the last one.
fn columnX(s: *const SheetView, column: usize) i32 {
    var x = @as(i32, @intCast(column)) * s.sizes.column;
    for (s.widths.items) |v| {
        if (column <= v.column) break;
        x += s.pixels(v.units, s.sizes.column) - s.sizes.column;
    }
    return x;
}

fn rowY(s: *const SheetView, row: usize) i32 {
    return @as(i32, @intCast(row)) * s.sizes.row;
}

/// The one that has this pixel. It may be past the end.
fn columnAt(s: *const SheetView, x: i32) usize {
    var column: usize = 0;
    var left = x;
    for (s.widths.items) |v| {
        const between = @as(i32, @intCast(v.column - column)) * s.sizes.column;
        if (left < between) break;
        const wide = s.pixels(v.units, s.sizes.column);
        if (left < between + wide) return v.column;
        left -= between + wide;
        column = v.column + 1;
    }
    return column + @as(usize, @intCast(@divTrunc(left, s.sizes.column)));
}

/// How much is hidden where one begins to read.
fn hidden(s: *const SheetView) [2]i32 {
    const a = &s.area;
    return .{ if (a.from_right) a.content.w - a.view.w - a.x else a.x, a.y };
}

/// Where a block is in the widget, as seen by the part that scrolls in these directions or not.
fn rectIn(s: *const SheetView, scrolled: [2]bool, r: Range) Rectangle {
    const all = fields.inside(&s.group.widget);
    const by = s.hidden();
    const x = s.columnX(r.first.column);
    const y = s.rowY(r.first.row);
    return Widget.placedIn(.init(
        all.x + s.sizes.head_w + x - if (scrolled[0]) by[0] else 0,
        all.y + s.sizes.head_h + y - if (scrolled[1]) by[1] else 0,
        s.columnX(r.last.column + 1) - x,
        s.rowY(r.last.row + 1) - y,
    ), all);
}

fn isScrolled(s: *const SheetView, p: Place) [2]bool {
    return .{ s.fixed.column <= p.column, s.fixed.row <= p.row };
}

/// Where a cell is in the widget, also if it cannot be seen.
pub fn placeOf(s: *const SheetView, p: Place) Rectangle {
    return s.rectIn(s.isScrolled(p), .{ .first = p, .last = p });
}

/// The part of the widget with the columns and rows that scroll in these directions or not.
fn pane(s: *const SheetView, scrolled: [2]bool) Rectangle {
    const all = fields.inside(&s.group.widget);
    const v = s.area.view;
    const wide = s.columnX(s.fixed.column);
    const high = s.rowY(s.fixed.row);
    return .init(
        if (scrolled[0]) v.x else Widget.placedIn(.init(all.x + s.sizes.head_w, 0, wide, 0), all).x,
        if (scrolled[1]) v.y else v.y - high,
        if (scrolled[0]) v.w else wide,
        if (scrolled[1]) v.h else high,
    );
}

/// The part of the widget where this cell is seen, if it is scrolled there.
pub fn paneOf(s: *const SheetView, p: Place) Rectangle {
    return s.pane(s.isScrolled(p));
}

/// How far the mouse is from where the first column and row begin, without scrolling. Negative on the headings.
fn mouseAt(s: *const SheetView) [2]i32 {
    const all = fields.inside(&s.group.widget);
    return .{
        (if (app.right_to_left) all.right() - 1 - app.current.x else app.current.x - all.x) - s.sizes.head_w,
        app.current.y - all.y - s.sizes.head_h,
    };
}

/// The same with scrolling: from the start of the sheet. Places beside the cells in view count as the nearest one of these.
fn contentAt(s: *const SheetView, at: [2]i32) [2]i32 {
    const by = s.hidden();
    const start = [2]i32{ s.columnX(s.fixed.column), s.rowY(s.fixed.row) };
    var out: [2]i32 = undefined;
    for (&out, at, start, [2]i32{ s.area.view.w, s.area.view.h }, by) |*to, v, frozen, room, scrolled| {
        const seen = std.math.clamp(v, 0, @max(0, frozen + room - 1));
        to.* = if (seen < frozen) seen else seen + scrolled;
    }
    return out;
}

fn nearestAtMouse(s: *const SheetView) Place {
    const at = s.contentAt(s.mouseAt());
    return s.inside(.{ .column = s.columnAt(at[0]), .row = @intCast(@divTrunc(at[1], s.sizes.row)) });
}

/// Which cell is at a place of the widget.
pub fn cellAt(s: *const SheetView, x: i32, y: i32) ?Place {
    if (s.columns == 0) return null;
    for ([_][2]bool{ .{ true, true }, .{ false, true }, .{ true, false }, .{ false, false } }) |scrolled| {
        if (!s.pane(scrolled).contains(x, y)) continue;
        const saved = .{ app.current.x, app.current.y };
        defer app.current.x, app.current.y = saved;
        app.current.x = x;
        app.current.y = y;
        const p = s.nearestAtMouse();
        return if (s.placeOf(p).contains(x, y)) p else null;
    }
    return null;
}

/// The column whose end is at the mouse, above the cells.
fn edgeAtMouse(s: *const SheetView) ?usize {
    const at = s.mouseAt();
    if (s.columns == 0 or !s.isOnHeads(true)) return null;
    const x = s.contentAt(at)[0];
    const near = s.group.widget.scaled(3);
    const column = @min(s.columnAt(x), s.columns - 1);
    if (@abs(s.columnX(column + 1) - 1 - x) <= near) return column;
    // Not where another one is hidden between them.
    if (0 < column and x - s.columnX(column) <= near and (at[0] < s.columnX(s.fixed.column) or s.fixed.column < column)) return column - 1;
    return null;
}

/// If the mouse is above the columns, or beside the rows.
fn isOnHeads(s: *const SheetView, above: bool) bool {
    const at = s.mouseAt();
    const v = s.area.view;
    const k = @intFromBool(above);
    const other = 1 - @as(usize, k);
    const end = [2]i32{ s.columnX(s.fixed.column) + v.w, s.rowY(s.fixed.row) + v.h };
    const head = [2]i32{ s.sizes.head_w, s.sizes.head_h };
    return at[k] < 0 and -head[k] <= at[k] and 0 <= at[other] and at[other] < end[other];
}

// Editing

fn canEdit(s: *const SheetView, p: Place) Error!bool {
    const source = s.source orelse return false;
    if (s.columns == 0 or source.vtable.edit == null or !s.group.widget.reallyActive()) return false;
    return !(try source.vtable.cell(source.context, p)).read_only;
}

/// Opens a field for a cell, which becomes the current one, and scrolls to it. False if that cannot be edited, or if a text that is being
/// edited now cannot be used. Does not call back.
pub fn startEdit(s: *SheetView, place: Place) Error!bool {
    return s.openEditor(place, false);
}

fn openEditor(s: *SheetView, place: Place, is_empty: bool) Error!bool {
    if (!try s.stopEdit(true)) return false;
    if (s.columns <= place.column or s.rows <= place.row or !try s.canEdit(place)) return false;
    const i = try Editing.make(s, &editor_style);
    const source = s.source.?;
    const cell = try source.vtable.cell(source.context, place);
    const text = if (is_empty) "" else cell.edit_text orelse cell.text;
    i.kind = if (std.mem.indexOfScalar(u8, text, '\n') != null) .multiline else .normal;
    try i.setText(text);
    i.select(text.len, if (is_empty) 0 else text.len);
    i.widget.flags.changed = false;
    if (!std.meta.eql(place, s.selection.current)) s.select(place, place);
    try s.reveal(place);
    s.editing = place;
    s.is_typed = is_empty;
    i.widget.show();
    s.group.widget.relayout();
    Editing.focus(s);
    return true;
}

/// Closes the field, after giving a changed text to the source if it is to be kept. False if the source did not take it; then the field
/// stays open. True if nothing was being edited.
pub fn stopEdit(s: *SheetView, keep: bool) Error!bool {
    return Editing.stop(s, keep);
}

fn giveText(s: *SheetView, text: []const u8) Error!bool {
    const p = s.editing.?;
    return 0 == try s.editAll(.{ .first = p, .last = p }, One{ .text = text });
}

const One = struct {
    text: []const u8,
    fn at(o: One, _: usize, _: usize) ?[]const u8 {
        return o.text;
    }
};

/// Gives a text to every cell, except for those where there is none and those that are read only. Returns how many the source has not taken.
fn editAll(s: *SheetView, r: Range, texts: anytype) Error!usize {
    const source = s.source orelse return 0;
    const edit = source.vtable.edit orelse return 0;
    if (source.vtable.begin) |begin| try begin(source.context, r);
    defer {
        if (source.vtable.end) |end| end(source.context, r);
        s.group.widget.redraw();
    }
    var refused: usize = 0;
    for (r.first.row..r.last.row + 1) |row| for (r.first.column..r.last.column + 1) |column| {
        const p: Place = .{ .column = column, .row = row };
        const text = texts.at(column - r.first.column, row - r.first.row) orelse continue;
        if ((try source.vtable.cell(source.context, p)).read_only or !try edit(source.context, p, text)) refused += 1;
    };
    return refused;
}

/// The keys that go on to other cells.
fn handleEditorKey(s: *SheetView) Error!bool {
    const m = app.current.modifiers;
    const several_lines = s.editor.?.kind == .multiline;
    const key = app.readingKey();
    if (m.ctrl or m.alt or m.meta) {
        // As enter does not make a new line there.
        if (!several_lines or !m.ctrl or (key != .enter and key != .keypad_enter)) return false;
        try s.editor.?.insert("\n");
        return true;
    }
    switch (key) {
        .tab, .enter, .keypad_enter => {},
        .up, .down => if (several_lines) return false,
        .left, .right => if (!s.is_typed or m.shift) return false,
        .f2 => {
            // Now the arrow keys move the cursor.
            s.is_typed = false;
            return true;
        },
        else => return false,
    }
    if (!try s.stopEdit(true)) return true;
    try s.ready();
    if (key == .tab or key == .enter or key == .keypad_enter) {
        _ = try s.step(key == .tab, m.shift);
    } else try s.go(.at(s.beside(s.selection.current, key)));
    return true;
}

fn beside(s: *const SheetView, p: Place, key: event.Key) Place {
    return s.inside(switch (key) {
        .left => .{ .column = p.column -| 1, .row = p.row },
        .right => .{ .column = p.column + 1, .row = p.row },
        .up => .{ .column = p.column, .row = p.row -| 1 },
        .down => .{ .column = p.column, .row = p.row + 1 },
        else => p,
    });
}

/// Scrolls to what has moved. This may call back, so do nothing after it.
fn go(s: *SheetView, new: Selection) Error!void {
    try s.reveal(if (std.meta.eql(new.corner, s.selection.corner)) new.current else new.corner);
    s.change(new);
}

/// To the next cell in the row or in the column, and around in the block if there is one. False if there is no other. This may call
/// back, so do nothing after it.
fn step(s: *SheetView, along: bool, back: bool) Error!bool {
    var r = s.selected() orelse return false;
    const is_one = r.isOne();
    if (is_one) {
        // The whole row or column.
        if (along) r = .of(.{ .row = r.first.row }, .{ .row = r.first.row, .column = s.columns - 1 }) else {
            r = .of(.{ .column = r.first.column }, .{ .column = r.first.column, .row = s.rows - 1 });
        }
    }
    const p = s.selection.current;
    const wide = r.columns();
    const high = r.rows();
    const x = p.column - r.first.column;
    const y = p.row - r.first.row;
    const count = wide * high;
    const at = if (along) y * wide + x else x * high + y;
    if (is_one and at == if (back) 0 else count - 1) return false;
    const to = if (back) (at + count - 1) % count else (at + 1) % count;
    const next: Place = if (along)
        .{ .column = r.first.column + to % wide, .row = r.first.row + to / wide }
    else
        .{ .column = r.first.column + to / high, .row = r.first.row + to % high };
    var new: Selection = .at(next);
    if (!is_one) {
        new = s.selection;
        new.current = next;
    }
    try s.go(new);
    return true;
}

// Copying

/// A line for each row, with tabs between the cells, as spreadsheets have it. Those with tabs, new lines or quotes at the start are
/// quoted. The caller frees it.
pub fn textOf(s: *const SheetView, gpa: std.mem.Allocator, range: Range) Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const source = s.source orelse return out.toOwnedSlice(gpa);
    const r = s.filledPart(range) orelse return out.toOwnedSlice(gpa);
    for (r.first.row..r.last.row + 1) |row| {
        for (r.first.column..r.last.column + 1) |column| {
            if (r.first.column < column) try out.append(gpa, '\t');
            const cell = try source.vtable.cell(source.context, .{ .column = column, .row = row });
            const text = cell.copy_text orelse cell.text;
            if (std.mem.indexOfAny(u8, text, "\t\n\r") == null and !std.mem.startsWith(u8, text, "\"")) {
                try out.appendSlice(gpa, text);
                continue;
            }
            try out.append(gpa, '"');
            for (text) |c| try out.appendSlice(gpa, if (c == '"') "\"\"" else &.{c});
            try out.append(gpa, '"');
        }
        // One cell is only its text.
        if (!r.isOne()) try out.append(gpa, '\n');
    }
    return out.toOwnedSlice(gpa);
}

pub fn copy(s: *const SheetView, to: event.Clipboard) app.Error!void {
    const text = try s.textOf(app.gpa, s.selected() orelse return);
    defer app.gpa.free(text);
    if (0 < text.len) try app.copy(text, to);
}

/// The rows of such a text. The arena has all of it.
fn parse(arena: std.mem.Allocator, text: []const u8) Error![]const []const []const u8 {
    var rows: std.ArrayList([]const []const u8) = .empty;
    var row: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (true) {
        const plain_end = std.mem.indexOfAnyPos(u8, text, i, "\t\n\r") orelse text.len;
        var cell = text[i..plain_end];
        i = plain_end;
        if (std.mem.startsWith(u8, text[i - cell.len ..], "\"")) quoted: {
            var out: std.ArrayList(u8) = .empty;
            var k = i - cell.len + 1;
            while (k < text.len) : (k += 1) {
                if (text[k] != '"') {
                    try out.append(arena, text[k]);
                } else if (k + 1 < text.len and text[k + 1] == '"') {
                    try out.append(arena, '"');
                    k += 1;
                } else break;
            } else break :quoted;
            // It only began with one.
            if (k + 1 < text.len and std.mem.indexOfScalar(u8, "\t\n\r", text[k + 1]) == null) break :quoted;
            cell = out.items;
            i = k + 1;
        }
        try row.append(arena, cell);
        const is_end = i == text.len;
        if (!is_end and text[i] == '\t') {
            i += 1;
            continue;
        }
        try rows.append(arena, try row.toOwnedSlice(arena));
        if (is_end) break;
        i += if (std.mem.startsWith(u8, text[i..], "\r\n")) 2 else 1;
        // The last line ends, too.
        if (i == text.len) break;
    }
    return rows.items;
}

const Block = struct {
    rows: []const []const []const u8,
    wide: usize,
    fn at(b: Block, column: usize, row: usize) ?[]const u8 {
        const cells = b.rows[row % b.rows.len];
        const x = column % b.wide;
        return if (x < cells.len) cells[x] else null;
    }
};

/// Puts a text such as the one from textOf() into the cells from the first selected one on, and selects them. It is repeated if the
/// selected block is so many times larger. What does not fit into the sheet is left out. Returns how many cells the source has not taken. Does
/// not call back.
pub fn insertText(s: *SheetView, text: []const u8) Error!usize {
    const old = s.selected() orelse return 0;
    if (text.len == 0) return 0;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const rows = try parse(arena.allocator(), text);
    var wide: usize = 1;
    for (rows) |r| wide = @max(wide, r.len);
    const size = [2]usize{
        if (old.columns() % wide == 0) old.columns() else wide,
        if (old.rows() % rows.len == 0) old.rows() else rows.len,
    };
    const new: Range = .{ .first = old.first, .last = s.inside(.{ .column = old.first.column + size[0] - 1, .row = old.first.row + size[1] - 1 }) };
    const refused = try s.editAll(new, Block{ .rows = rows, .wide = wide });
    s.select(new.first, new.last);
    return refused;
}

const Nothing = struct {
    s: *const SheetView,
    first: Place,
    /// Cells that are empty already are not told.
    fn at(n: Nothing, column: usize, row: usize) ?[]const u8 {
        const source = n.s.source.?;
        const cell = source.vtable.cell(source.context, .{ .column = n.first.column + column, .row = n.first.row + row }) catch return "";
        return if ((cell.edit_text orelse cell.text).len == 0) null else "";
    }
};

/// Deletes what is in the selected cells.
pub fn clearSelected(s: *SheetView) Error!void {
    const r = s.filledPart(s.selected() orelse return) orelse return;
    _ = try s.editAll(r, Nothing{ .s = s, .first = r.first });
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

fn editorAtMouse(s: *const SheetView) ?*Widget {
    return Editing.atMouse(s, s.paneOf(s.editing orelse return null));
}

fn handleEvent(s: *SheetView, e: Event) app.Error!bool {
    const w = &s.group.widget;
    const a = &s.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            // The window has got the keyboard back.
            if (e == .focus) Editing.focus(s);
            return true;
        },
        .focus_change => return true,
        .dnd_drag => return if (s.editorAtMouse()) |i| i.send(e) else Widget.handleDefault(w, e),
        .enter, .move => {
            s.setEdgeCursor();
            if (s.editorAtMouse()) |i| if (i.send(e)) return true;
            return a.send(e) or Widget.handleDefault(w, e);
        },
        .mouse_wheel => return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (s.editorAtMouse()) |i| return i.send(e);
            if (a.send(e)) return true;
            if (app.current.button != .left) return false;
            try Editing.leave(s);
            try s.ready();
            s.pushed();
            return true;
        },
        .drag => {
            try s.dragged();
            return true;
        },
        .timeout => {
            const past = s.pastMouse();
            a.scrollBy(@floatFromInt(past[0]), @floatFromInt(past[1]));
            try s.ready();
            try s.dragged();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            const h = s.held orelse return true;
            s.held = null;
            w.removeTimeout();
            s.setEdgeCursor();
            if (app.current.clicks != 1 or !app.current.is_click) return true;
            // Else a third click would be another double click.
            app.current.is_click = false;
            switch (h.what) {
                .cells => _ = try s.startEdit(s.selection.current),
                .edge => try s.fitColumn(h.column),
                .columns, .rows => {},
            }
            return true;
        },
        .cancel => {
            const h = s.held orelse return false;
            s.held = null;
            w.removeTimeout();
            if (h.what == .edge) try s.setWidth(h.old_width) else s.change(h.old);
            return true;
        },
        .key => return s.handleKey(),
        .paste => {
            // Asked for before the cells became something else.
            if (s.editing != null) return true;
            const text = try app.gpa.dupe(u8, app.current.text);
            defer app.gpa.free(text);
            const old = s.selection;
            _ = try s.insertText(text);
            if (!std.meta.eql(old, s.selection)) w.tellChange();
            return true;
        },
        .composing => {
            w.redraw();
            return s.editing == null and try s.canEdit(s.selection.current);
        },
        .show, .hide, .activate, .deactivate => {
            if (e == .hide or e == .deactivate) {
                try Editing.leave(s);
                s.held = null;
                w.removeTimeout();
            }
            return Group.handleWidget(w, e);
        },
        else => return Widget.handleDefault(w, e),
    }
}

fn setEdgeCursor(s: *SheetView) void {
    const w = &s.group.widget;
    if (s.edgeAtMouse() != null) {
        s.sets_cursor = true;
        w.cursor = .we;
    } else if (s.sets_cursor) {
        s.sets_cursor = false;
        w.cursor = null;
    }
}

/// This may call back, so do nothing after it.
fn pushed(s: *SheetView) void {
    const w = &s.group.widget;
    if (s.columns == 0) return;
    const old = s.selection;
    const extends = app.current.modifiers.shift;
    const last: Place = .{ .column = s.columns - 1, .row = s.rows - 1 };
    if (s.edgeAtMouse()) |column| {
        s.held = .{ .what = .edge, .old = old, .column = column, .from = s.mouseAt()[0], .width = s.columnWidth(column), .old_width = s.widthOf(column) };
        return;
    }
    const p = s.nearestAtMouse();
    var new: Selection = .at(p);
    if (s.isOnHeads(true)) {
        s.held = .{ .what = .columns, .old = old };
        new = .at(.{ .column = p.column });
        new.corner.row = last.row;
        if (extends) new.current.column = old.current.column;
    } else if (s.isOnHeads(false)) {
        s.held = .{ .what = .rows, .old = old };
        new = .at(.{ .row = p.row });
        new.corner.column = last.column;
        if (extends) new.current.row = old.current.row;
    } else if (s.cellAt(app.current.x, app.current.y) != null) {
        s.held = .{ .what = .cells, .old = old };
        if (extends) new.current = old.current;
    } else {
        const at = s.mouseAt();
        app.current.clicks = 0;
        // Between the headings is one place for all cells. Elsewhere there is nothing.
        if (at[0] < 0 and at[1] < 0) {
            new = old;
            new.anchor = .{};
            new.corner = last;
            s.change(new);
        }
        return;
    }
    new.anchor = new.current;
    // Two clicks on different ones are no double click.
    if (extends or !std.meta.eql(new, old)) app.current.clicks = 0;
    if (s.setSelection(new)) w.tellChange();
}

/// How far to scroll while the mouse selects something.
fn pastMouse(s: *const SheetView) [2]i32 {
    const h = s.held orelse return .{ 0, 0 };
    const past = s.area.pastMouse();
    // The frozen ones are beside the view, and not past it.
    const at = s.mouseAt();
    return switch (h.what) {
        .edge => .{ 0, 0 },
        .cells, .columns, .rows => .{
            if (h.what == .rows or (0 <= at[0] and at[0] < s.columnX(s.fixed.column))) 0 else past[0],
            if (h.what == .columns or (0 <= at[1] and at[1] < s.rowY(s.fixed.row))) 0 else past[1],
        },
    };
}

/// This may call back, so do nothing after it.
fn dragged(s: *SheetView) Error!void {
    const h = s.held orelse return;
    if (app.current.is_click) return;
    if (h.what == .edge) return s.dragWidth(h.column, h.width + s.mouseAt()[0] - h.from);
    const past = s.pastMouse();
    if (past[0] != 0 or past[1] != 0) {
        s.group.widget.removeTimeout();
        try s.group.widget.addTimeout(0.05);
    }
    const p = s.nearestAtMouse();
    var new = s.selection;
    if (h.what != .rows) new.corner.column = p.column;
    if (h.what != .columns) new.corner.row = p.row;
    s.change(new);
}

/// As wide as what is seen of it needs.
fn fitColumn(s: *SheetView, column: usize) Error!void {
    const w = &s.group.widget;
    const source = s.source orelse return;
    var buffer: [24]u8 = undefined;
    var widest: f32 = if (s.has_heads) try app.fonts.width(w.style.get(.label_font), w.style.get(.label_size), try s.columnName(column, &buffer)) else 0;
    for ([_]bool{ false, true }) |scrolled| {
        const r = s.inView(.{ true, scrolled }) orelse continue;
        for (r.first.row..r.last.row + 1) |row| {
            const cell = try source.vtable.cell(source.context, .{ .column = column, .row = row });
            var lines = std.mem.splitScalar(u8, cell.text, '\n');
            while (lines.next()) |line| widest = @max(widest, try app.fonts.width(cell.font orelse w.style.get(.text_font), w.style.get(.text_size), line));
        }
    }
    // The line at its end counts, too.
    try s.dragWidth(column, @as(i32, @intFromFloat(@ceil(widest))) + 2 * margin(w) + 1);
}

fn handleKey(s: *SheetView) app.Error!bool {
    // The field did not want the key.
    if (s.editing != null or s.columns == 0) return false;
    const m = app.current.modifiers;
    const typed = app.current.text;
    const now = s.selection;
    try s.ready();
    // Control and alt together are how some keyboards type characters.
    if (!m.meta and m.ctrl == m.alt and 0 < typed.len and ' ' <= typed[0] and typed[0] != 127) {
        if (!try s.openEditor(now.current, true)) return false;
        return s.editor.?.widget.send(.key);
    }
    const key = app.readingKey();
    const command = if (@import("builtin").os.tag.isDarwin()) m.meta else m.ctrl;
    if (key.character()) |c| {
        if (!command or m.alt) return false;
        switch (c) {
            'c' => try s.copy(.clipboard),
            'x' => {
                if (!try s.isEditable()) return false;
                try s.copy(.clipboard);
                try s.clearSelected();
            },
            'v' => {
                if (!try s.isEditable()) return false;
                app.paste(&s.group.widget, .clipboard);
            },
            'a' => {
                var new = now;
                new.anchor = .{};
                new.corner = .{ .column = s.columns - 1, .row = s.rows - 1 };
                s.change(new);
            },
            ' ' => {
                var new = now;
                // The rows with shift, or else the columns.
                if (m.shift) {
                    new.anchor.column = 0;
                    new.corner.column = s.columns - 1;
                } else {
                    new.anchor.row = 0;
                    new.corner.row = s.rows - 1;
                }
                s.change(new);
            },
            else => return false,
        }
        return true;
    }
    if (m.alt or m.meta) return false;
    const start = if (m.shift) now.corner else now.current;
    const f = s.filled();
    const last: Place = .{ .column = f.columns -| 1, .row = f.rows -| 1 };
    var to = start;
    switch (key) {
        .f2 => return s.startEdit(now.current),
        .tab => return s.tab_moves and !m.ctrl and try s.step(true, m.shift),
        .enter, .keypad_enter => {
            if (m.ctrl) return false;
            _ = try s.step(false, m.shift);
            return true;
        },
        .escape => {
            if (std.meta.eql(now.anchor, now.corner)) return false;
            s.change(.at(now.current));
            return true;
        },
        .delete, .backspace => {
            if (m.ctrl or !try s.isEditable()) return false;
            if (m.shift and key == .delete) try s.copy(.clipboard);
            try s.clearSelected();
            return true;
        },
        .insert => {
            if (m.ctrl == m.shift) return false;
            if (m.ctrl) try s.copy(.clipboard) else if (try s.isEditable()) app.paste(&s.group.widget, .clipboard);
            return true;
        },
        .left, .right, .up, .down => if (!m.ctrl) {
            to = s.beside(start, key);
        } else switch (key) {
            .left => to.column = if (last.column < start.column) last.column else 0,
            .right => to.column = if (start.column < last.column) last.column else s.columns - 1,
            .up => to.row = if (last.row < start.row) last.row else 0,
            else => to.row = if (start.row < last.row) last.row else s.rows - 1,
        },
        .home => to = .{ .column = 0, .row = if (m.ctrl) 0 else start.row },
        .end => to = .{ .column = last.column, .row = if (m.ctrl) last.row else start.row },
        .page_up, .page_down => {
            const page: usize = @intCast(@max(1, @divTrunc(s.area.view.h, s.sizes.row) - 1));
            to = s.inside(.{ .column = start.column, .row = if (key == .page_up) start.row -| page else start.row + page });
        },
        else => return false,
    }
    // What is frozen is always seen, but these go to where the sheet begins.
    const a = &s.area;
    if (key == .home or m.ctrl) a.scrollTo(
        if (to.column < s.fixed.column) if (a.from_right) a.content.w - a.view.w else 0 else a.x,
        if (m.ctrl and to.row < s.fixed.row) 0 else a.y,
    );
    try s.go(if (m.shift) .{ .current = now.current, .anchor = now.current, .corner = to } else .at(to));
    // At the edge it stays here, instead of moving the focus to other widgets.
    return true;
}

fn isEditable(s: *const SheetView) Error!bool {
    const source = s.source orelse return false;
    return source.vtable.edit != null and s.group.widget.reallyActive();
}

// Drawing

/// A, B, ... Z, AA and so on.
pub fn letters(buffer: *[12]u8, column: usize) []const u8 {
    var i: usize = buffer.len;
    var left = column + 1;
    while (0 < left) {
        i -= 1;
        buffer[i] = 'A' + @as(u8, @intCast((left - 1) % 26));
        left = (left - 1) / 26;
    }
    std.mem.copyForwards(u8, buffer, buffer[i..]);
    return buffer[0 .. buffer.len - i];
}

fn columnName(s: *const SheetView, i: usize, buffer: *[24]u8) Error![]const u8 {
    if (s.source) |source| if (source.vtable.columnName) |name| return name(source.context, i);
    return letters(buffer[0..12], i);
}

fn rowName(s: *const SheetView, i: usize, buffer: *[24]u8) Error![]const u8 {
    if (s.source) |source| if (source.vtable.rowName) |name| return name(source.context, i);
    return std.fmt.bufPrint(buffer, "{d}", .{i + 1}) catch unreachable;
}

/// What is seen in this part. Null if it has no cells.
fn inView(s: *const SheetView, scrolled: [2]bool) ?Range {
    const by = s.hidden();
    const v = s.pane(scrolled);
    if (s.columns == 0 or v.isEmpty()) return null;
    const x = if (scrolled[0]) s.columnX(s.fixed.column) + by[0] else 0;
    const y = if (scrolled[1]) s.rowY(s.fixed.row) + by[1] else 0;
    const first: Place = .{ .column = s.columnAt(x), .row = @intCast(@divTrunc(y, s.sizes.row)) };
    if (s.columns <= first.column or s.rows <= first.row) return null;
    return .{ .first = first, .last = s.inside(.{ .column = s.columnAt(x + v.w - 1), .row = @intCast(@divTrunc(y + v.h - 1, s.sizes.row)) }) };
}

fn isNumber(text: []const u8) bool {
    const rest = std.mem.trimStart(u8, text, "+-\u{2212}");
    if (rest.len == 0 or !(std.ascii.isDigit(rest[0]) or rest[0] == '.')) return false;
    for (rest) |c| if (!std.ascii.isDigit(c) and std.mem.indexOfScalar(u8, ".,' %eE+-", c) == null) return false;
    return true;
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const s = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        c.setStyle(w.style, .{ .inactive_r = !w.reallyActive() });
        c.color = w.style.get(.color);
        c.fillRect(fields.inside(w));
        for ([_]bool{ true, false }) |across| for ([_]bool{ true, false }) |down| {
            const scrolled = [2]bool{ across, down };
            const clip = s.pane(scrolled);
            if (clip.isEmpty()) continue;
            try c.pushClip(clip);
            defer c.popClip();
            try s.drawCells(c, scrolled);
        };
        // Beside the scrollbars, which are not as long as the sheet if something is frozen.
        const all = fields.inside(w);
        const v = s.area.view;
        c.color = w.style.get(.button_color);
        if (s.area.horizontal_bar.slider.widget.visible()) c.fillRect(.init(all.x, v.bottom(), all.w, all.bottom() - v.bottom()));
        const bar = &s.area.vertical_bar.slider.widget;
        if (bar.visible()) c.fillRect(.init(bar.rect.x, all.y, bar.rect.w, all.h));
        if (s.has_heads) try s.drawHeads(c);
        s.drawFrozenEdges(c);
        try s.drawComposed(c);
    }
    if (s.editing) |e| try in_place.draw(s.editor, c, s.paneOf(e), own);
    try s.area.draw(c, own);
}

fn drawCells(s: *SheetView, c: *Canvas, scrolled: [2]bool) Error!void {
    const w = &s.group.widget;
    const seen = s.inView(scrolled) orelse return;
    const source = s.source.?;
    const back = w.style.get(.color);
    const ink = w.style.get(.text_color);
    const strong = w.style.get(.selection_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const line = back.lerp(ink, 0.2);
    const block = s.selected().?;
    const size = c.size;
    for (seen.first.row..seen.last.row + 1) |row| for (seen.first.column..seen.last.column + 1) |column| {
        const p: Place = .{ .column = column, .row = row };
        const r = s.rectIn(scrolled, .{ .first = p, .last = p });
        if (!c.isVisible(r)) continue;
        const cell = try source.vtable.cell(source.context, p);
        var color = cell.color orelse back;
        const text_color = cell.text_color orelse ink.contrast(color);
        // The one for typing looks as it is.
        if (block.contains(p) and !std.meta.eql(p, s.selection.current)) color = color.lerp(strong, 0.2);
        c.color = color;
        c.fillRect(r);
        c.color = line;
        c.fillRect(.init(r.x, r.bottom() - 1, r.w, 1));
        c.fillRect(.init(if (app.right_to_left) r.x else r.right() - 1, r.y, 1, r.h));
        if (cell.text.len == 0) continue;
        c.color = text_color.lerp(color, fades);
        c.background = color;
        c.font = cell.font orelse w.style.get(.text_font);
        c.size = size;
        const alignment: Cell.Alignment = if (cell.alignment != .automatic) cell.alignment else if (isNumber(cell.text)) .right else .left;
        const inner = Widget.placedIn(.init(r.x, r.y, r.w - 1, r.h - 1), r);
        try c.pushClip(inner);
        defer c.popClip();
        try label_text.drawCut(c, cell.text, .init(inner.x + margin(w), inner.y, inner.w - 2 * margin(w), inner.h), Widget.onScreen(.{
            .raw_label = true,
            .align_left = alignment == .left,
            .align_right = alignment == .right,
        }));
    };
    c.color = strong.lerp(back, if (w.isFocused() or s.editing != null) fades else 0.5);
    var frame = s.rectIn(scrolled, block);
    // On the lines around it.
    frame = if (app.right_to_left) .init(frame.x, frame.y - 1, frame.w + 1, frame.h + 1) else .init(frame.x - 1, frame.y - 1, frame.w + 1, frame.h + 1);
    for (0..@intCast(w.scaled(2))) |_| {
        if (frame.isEmpty()) break;
        drawFrame(c, frame);
        frame = frame.inset(1);
    }
}

/// It may be a million rows high.
fn drawFrame(c: *Canvas, r: Rectangle) void {
    for ([_]Rectangle{
        .init(r.x, r.y, r.w, 1),
        .init(r.x, r.bottom() - 1, r.w, 1),
        .init(r.x, r.y, 1, r.h),
        .init(r.right() - 1, r.y, 1, r.h),
    }) |side| c.fillRect(side);
}

fn drawHeads(s: *SheetView, c: *Canvas) Error!void {
    const w = &s.group.widget;
    const all = fields.inside(w);
    const z = s.sizes;
    const v = s.area.view;
    const back = w.style.get(.button_color);
    const ink = w.style.get(.label_color);
    const fades: f32 = if (w.reallyActive()) 0 else 0.5;
    const line = back.lerp(ink, 0.35);
    c.font = w.style.get(.label_font);
    c.size = w.style.get(.label_size);
    c.color = back;
    c.fillRect(.init(all.x, all.y, all.w, z.head_h));
    c.fillRect(Widget.placedIn(.init(all.x, all.y, z.head_w, all.h), all));
    for ([_]bool{ true, false }) |is_column| for ([_]bool{ true, false }) |is_scrolled| {
        const scrolled = [2]bool{ is_scrolled or !is_column, is_scrolled or is_column };
        const area = s.pane(scrolled);
        const seen = s.inView(scrolled) orelse continue;
        try c.pushClip(if (is_column)
            .init(area.x, all.y, area.w, z.head_h)
        else
            Widget.placedIn(.init(all.x, area.y, z.head_w, area.h), all));
        defer c.popClip();
        const first = if (is_column) seen.first.column else seen.first.row;
        const last = if (is_column) seen.last.column else seen.last.row;
        const block = s.selected().?;
        for (first..last + 1) |i| {
            const p: Place = if (is_column) .{ .column = i, .row = seen.first.row } else .{ .column = seen.first.column, .row = i };
            const cell = s.rectIn(scrolled, .{ .first = p, .last = p });
            const r = if (is_column) Rectangle.init(cell.x, all.y, cell.w, z.head_h) else Widget.placedIn(.init(all.x, cell.y, z.head_w, cell.h), all);
            const is_chosen = if (is_column) block.first.column <= i and i <= block.last.column else block.first.row <= i and i <= block.last.row;
            const color = if (is_chosen) back.lerp(w.style.get(.selection_color), 0.25) else back;
            c.color = color;
            c.fillRect(r);
            c.color = line;
            c.fillRect(.init(r.x, r.bottom() - 1, r.w, 1));
            c.fillRect(.init(if (app.right_to_left) r.x else r.right() - 1, r.y, 1, r.h));
            c.color = ink.contrast(color).lerp(color, fades);
            c.background = color;
            var buffer: [24]u8 = undefined;
            const text = if (is_column) try s.columnName(i, &buffer) else try s.rowName(i, &buffer);
            const inner = r.inset(1);
            const names_rows = !is_column and s.source.?.vtable.rowName != null;
            try label_text.drawCut(c, text, .init(inner.x + margin(w), inner.y, inner.w - 2 * margin(w), inner.h), Widget.onScreen(.{ .raw_label = true, .align_left = names_rows }));
        }
    };
    // Between them and the cells, also where there are none.
    c.color = line;
    c.fillRect(.init(all.x, all.y + z.head_h - 1, all.w, 1));
    c.fillRect(Widget.placedIn(.init(all.x + z.head_w - 1, all.y, 1, v.bottom() - all.y), all));
}

fn drawFrozenEdges(s: *SheetView, c: *Canvas) void {
    const w = &s.group.widget;
    const all = fields.inside(w);
    const v = s.area.view;
    c.color = w.style.get(.color).lerp(w.style.get(.text_color), 0.6);
    if (0 < s.fixed.column) c.fillRect(Widget.placedIn(.init(all.x + s.sizes.head_w + s.columnX(s.fixed.column) - 1, all.y, 1, v.bottom() - all.y), all));
    if (0 < s.fixed.row) c.fillRect(.init(@min(all.x, v.x), v.y - 1, all.w, 1));
}

/// What an input method shows before it is typed.
fn drawComposed(s: *SheetView, c: *Canvas) Error!void {
    const w = &s.group.widget;
    const composed = app.composedIn(w) orelse return;
    const p = s.selection.current;
    try c.pushClip(s.paneOf(p));
    defer c.popClip();
    const r = s.placeOf(p).inset(w.scaled(1));
    c.setStyle(w.style, .{});
    c.color = w.style.get(.color);
    c.fillRect(r);
    c.color = w.style.get(.text_color);
    const inner: Rectangle = .init(r.x + margin(w), r.y, r.w - 2 * margin(w), r.h);
    try label_text.drawCut(c, composed.text, inner, Widget.onScreen(.{ .raw_label = true, .align_left = true }));
    const wide: i32 = @intFromFloat(@ceil(try c.textWidth(composed.text)));
    c.fillRect(Widget.placedIn(.init(inner.x, inner.bottom() - w.scaled(2), @min(wide, inner.w), 1), inner));
}

test letters {
    for ([_]usize{ 0, 25, 26, 51, 701, 702, 16383 }, [_][]const u8{ "A", "Z", "AA", "AZ", "ZZ", "AAA", "XFD" }) |i, name| {
        var buffer: [12]u8 = undefined;
        try std.testing.expectEqualStrings(name, letters(&buffer, i));
        var other: [32]u8 = undefined;
        try std.testing.expectEqual(name.len + 2, (Place{ .column = i, .row = 41 }).name(&other).len);
    }
}

test isNumber {
    for ([_][]const u8{ "1", "-5", "+2.5", ".5", "1 000,25", "12 %", "1e6", "\u{2212}3" }) |text| try std.testing.expect(isNumber(text));
    for ([_][]const u8{ "", "-", "a1", "1 km", "2b", "%" }) |text| try std.testing.expect(!isNumber(text));
}

test parse {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const Case = struct { []const u8, []const []const []const u8 };
    for ([_]Case{
        .{ "one", &.{&.{"one"}} },
        .{ "a\tb\nc\td\n", &.{ &.{ "a", "b" }, &.{ "c", "d" } } },
        .{ "a\r\nb", &.{ &.{"a"}, &.{"b"} } },
        .{ "a\n\n", &.{ &.{"a"}, &.{""} } },
        .{ "\t\n", &.{&.{ "", "" }} },
        .{ "\"two\nlines\"\t\"say \"\"so\"\"\"\n", &.{&.{ "two\nlines", "say \"so\"" }} },
        // These are no quotes around a cell.
        .{ "\"a\" b\tc", &.{&.{ "\"a\" b", "c" }} },
        .{ "\"open\tc", &.{&.{ "\"open", "c" }} },
        .{ "\"\"", &.{&.{""}} },
        .{ "\"", &.{&.{"\""}} },
    }) |case| {
        const rows = try parse(arena.allocator(), case[0]);
        try std.testing.expectEqual(case[1].len, rows.len);
        for (case[1], rows) |wanted, found| {
            try std.testing.expectEqual(wanted.len, found.len);
            for (wanted, found) |a, b| try std.testing.expectEqualStrings(a, b);
        }
    }
}
