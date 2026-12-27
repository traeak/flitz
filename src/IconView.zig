// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Pictures with their names below them, in as many columns as there is room for: photos, files, or things to choose from.
//! It asks the program for a name when that has to be drawn, and for a picture once while it is in view or near it. So a
//! million of them cost no more than those that can be seen.
//!
//! It remembers which items are selected by their numbers, so it has to know when items come and go: see itemsInserted(),
//! itemsRemoved() and itemsChanged().
//!
//! If the source has a "rename" the user can edit the names in place. With "moving" they can put the items in another order,
//! and into another view that has "receiving".

const std = @import("std");
const app = @import("app.zig");
const event = @import("event.zig");
const Event = event.Event;
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const ScrollArea = @import("ScrollArea.zig");
const Scrollbar = @import("Scrollbar.zig");
const Style = @import("Style.zig");
const Symbol = @import("Symbol.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const images = @import("image.zig");
const label_text = @import("label.zig");
const row_lists = @import("row_lists.zig");
const RowList = row_lists.RowList;
const Rectangle = @import("geometry.zig").Rectangle;
const IconView = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default };
/// The field in which a name is edited. A thin box leaves room for the text.
pub var editor_style: Style = .{ .parent = &Input.default_style, .box = &boxes.border.symbol };

pub const Item = struct {
    /// Only has to be valid until the next item is asked for. There are no @ codes in it.
    name: []const u8 = "",
    /// If there is no picture, such as one for all directories.
    symbol: ?*const Symbol = null,
    /// Behind the item.
    color: ?Color = null,
    text_color: ?Color = null,
    /// If empty a name that is too long for its place is shown.
    tooltip: []const u8 = "",
    /// The user cannot rename it.
    read_only: bool = false,
    /// So many bytes of the name are selected when the user begins to rename it, such as those before the ".jpg" of a file. Null
    /// is for all.
    stem: ?usize = null,
};

pub const Source = struct {
    context: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        count: *const fn (*anyopaque) usize,
        item: *const fn (*anyopaque, usize) Error!Item,
        /// The view keeps a copy that is only as large as needed, so this is asked once, and again after the item
        /// was out of sight for a while. The picture only has to be valid until the next call. If reading it takes long return null
        /// and call setPicture() later.
        picture: ?*const fn (*anyopaque, usize) Error!?images.Image = null,
        /// The user has changed the name of an item. Keep it, or return false if it cannot be used; then the field stays
        /// open. The text is gone afterwards. This may add and remove items, but not destroy the view.
        rename: ?*const fn (*anyopaque, item: usize, name: []const u8) Error!bool = null,
    };
};

pub const Reason = enum {
    /// Other items are selected.
    selected,
    /// A double click on the item "current", or the enter key if when.enter_key is set.
    activated,
};

/// For items that can be dragged to other widgets and programs.
pub const Dragging = struct {
    context: *anyopaque,
    /// Calls app.startDrag or app.startDragFiles for what is selected, with the widget of the view.
    /// False if there is nothing to drag.
    start: *const fn (*anyopaque, *IconView) app.Error!bool,
};

/// For items that the user can put elsewhere in the view.
pub const Moving = struct {
    context: *anyopaque,
    /// Puts the selected items, together and in the same order, in front of the one that has this number now, or at the
    /// end if it is the number of items. moveSelected() does that for a list. Must not destroy the view.
    move: *const fn (*anyopaque, *IconView, usize) app.Error!void,
    /// If the items may go there. Null is for everywhere.
    accepts: ?*const fn (*anyopaque, *IconView, usize) bool = null,
};

/// For items that come from another view, also in another window, or rows from a Table or Browser.
pub const Receiving = struct {
    context: *anyopaque,
    /// Takes the selected items out of the other list, and puts them in front of the item that has this number, or at the end.
    /// Then they should be the selected ones here. takeSelected() does all that between two views with the same kind of
    /// items. Must not destroy one of them.
    receive: *const fn (*anyopaque, *IconView, RowList, usize) app.Error!void,
    /// If the items may go there. Null is for everywhere, and from everywhere. Also asked while drawing, so it must not
    /// change anything.
    accepts: ?*const fn (*anyopaque, *IconView, RowList, usize) bool = null,
};

/// In front of this item. Between two rows that is at two places: behind the last one of a row, or before the first of the next.
const Landing = struct { to: usize, at_end: bool };

const Bits = std.DynamicBitSetUnmanaged;

const Kept = struct {
    /// With no more pixels than needed.
    image: images.Image,
    /// Of the whole one.
    width: u32,
    height: u32,
};

const Sizes = struct {
    picture: i32 = 1,
    pad: i32 = 0,
    gap: i32 = 0,
    /// 0 without names.
    line: i32 = 0,
    /// What is colored if an item is selected, and where it can be clicked. There is a gap between them.
    plate: Widget.Size = .{ .w = 1, .h = 1 },

    pub fn cell(s: Sizes) Widget.Size {
        return .{ .w = s.plate.w + s.gap, .h = s.plate.h + s.gap };
    }
};

/// Pixels are counted with 31 bits, and there has to be some room for sums.
const highest = 1 << 30;

group: Group,
/// Change it with setSource().
source: ?Source = null,
/// The side of the square that each picture is fitted into. They are not made larger than they are. If null it follows
/// the size of the text. Call group.widget.relayout() after setting this and the next two.
picture_size: ?i32 = null,
/// If the names are shown.
names: bool = true,
/// At least so many digits of a name have room. Longer ones are cut.
name_length: u16 = 12,
/// If more than one item can be selected.
multiple: bool = false,
/// If set the user can drag the selected items.
dragging: ?Dragging = null,
/// If set the user can put the selected items elsewhere with the mouse, and a line shows where. The escape key ends it. If
/// there is `dragging`, too, that begins when the mouse leaves the view. Alt with the arrow keys moves them, too.
moving: ?Moving = null,
/// If set the user can drag items of other views here, and rows of a Table or Browser, if those have `moving`. With the
/// keyboard ctrl+X there and ctrl+V here does the same, behind the current item. Ctrl+shift+V is in front of it.
receiving: ?Receiving = null,
/// How many it should have room for, see Widget.measure.
wanted_columns: u16 = 4,
wanted_rows: u16 = 3,
area: ScrollArea,
/// Why it called back.
reason: Reason = .selected,
/// The item with the focus. If only one can be selected, it is this.
current: ?usize = null,
/// As the source told it the last time.
count: usize = 0,
/// How many are beside each other now.
columns: usize = 1,
sizes: Sizes = .{},
/// If there are several, and one bit for each.
selection: Bits = .{},
/// Null if the program has none, or none yet.
pictures: std.AutoHashMapUnmanaged(usize, ?Kept) = .empty,
/// The size of a picture on the screen. If it changes they are asked for again.
picture_pixels: i32 = 0,
wanted_in_view: ?usize = null,
/// The item that is being renamed. See startRename() and stopRename().
renaming: ?usize = null,
/// Made for the first one.
editor: ?*Input = null,
/// Long names get more room than their items have.
editor_width: i32 = 0,
/// What stays in view when the number of columns changes, if it was not scrolled since then.
anchor: ?struct { item: usize, offset: i32, y: i32 } = null,
/// It is "stopped" after the escape key.
push: enum { nothing, hold, select, band, move, stopped } = .nothing,
/// Where the line is while items are moved.
landing: ?Landing = null,
/// Where the mouse button went down, from the start of the first item.
pushed_at: [2]i32 = .{ 0, 0 },
/// What was selected before.
base: Bits = .{},
/// If the items in the band change, instead of being selected.
toggles: bool = false,
/// If there is a timeout for scrolling.
scrolls: bool = false,
/// The start of a name, and when it was typed.
typed: std.ArrayList(u8) = .empty,
typed_at: i96 = 0,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .layout = layout, .destroy = destroy };

/// Calls back for every change by the user, see "reason". With when.release only when the mouse button goes up.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*IconView {
    const v = try app.gpa.create(IconView);
    v.* = .{ .group = .init(&vtable, rect, label), .area = undefined };
    const w = &v.group.widget;
    errdefer w.destroy();
    v.group.resizable = .none;
    w.style = &default_style;
    w.when = .{ .changed = true };
    w.flags = .{ .align_top = true, .tab_to_focus = true, .click_to_focus = true };
    try v.area.init(&v.group);
    v.area.horizontal = .never;
    try parent.add(w);
    return v;
}

/// Null if it is something else.
pub fn fromWidget(w: *Widget) ?*IconView {
    return if (w.vtable == &vtable) from(w) else null;
}

fn from(w: *Widget) *IconView {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    v.group.deinit();
    v.forgetPictures();
    v.pictures.deinit(app.gpa);
    v.selection.deinit(app.gpa);
    v.base.deinit(app.gpa);
    v.typed.deinit(app.gpa);
    app.gpa.destroy(v);
}

// Items

/// Selects nothing. The source has to stay valid as long as it is used.
pub fn setSource(v: *IconView, source: ?Source) Error!void {
    v.closeEditor();
    v.source = source;
    v.current = null;
    v.selection.unsetAll();
    v.area.scrollToStart();
    try v.itemsChanged();
}

/// Call this when there are other items than before. Those with the same number stay selected; see selectOnly() if they mean
/// something else now. All pictures are asked for again. If only names or colors changed then
/// group.widget.redraw() is enough.
pub fn itemsChanged(v: *IconView) Error!void {
    v.forgetPictures();
    try v.setCount(if (v.source) |s| s.vtable.count(s.context) else 0);
}

fn setCount(v: *IconView, n: usize) Error!void {
    v.stopBand();
    // Until the mouse moves again.
    v.landing = null;
    try v.selection.resize(app.gpa, n, false);
    v.count = n;
    if (v.current) |item| if (n <= item) {
        v.current = null;
    };
    if (v.wanted_in_view) |item| if (n <= item) {
        v.wanted_in_view = null;
    };
    if (v.renaming) |item| if (n <= item) v.closeEditor();
    v.anchor = null;
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// Call this after the program has put new items in front of the one that had this number. The same
/// items as before stay selected.
pub fn itemsInserted(v: *IconView, at: usize, n: usize) Error!void {
    const old = v.count;
    const start = @min(at, old);
    try v.selection.resize(app.gpa, old + n, false);
    try v.movePictures(start, 0, n);
    var i = old;
    while (start < i) {
        i -= 1;
        v.selection.setValue(i + n, v.selection.isSet(i));
    }
    v.selection.setRangeValue(.{ .start = start, .end = start + n }, false);
    for ([_]*?usize{ &v.current, &v.wanted_in_view, &v.renaming }) |of| if (of.*) |*item| if (start <= item.*) {
        item.* += n;
    };
    try v.setCount(old + n);
}

/// Call this after the program has removed items, beginning with this one.
pub fn itemsRemoved(v: *IconView, at: usize, n: usize) Error!void {
    const old = v.count;
    const start = @min(at, old);
    const gone = @min(n, old - start);
    try v.movePictures(start, gone, 0);
    for (start + gone..old) |i| v.selection.setValue(i - gone, v.selection.isSet(i));
    if (v.current) |item| if (start <= item) {
        // The focus stays near. But if it is the selection then that is gone.
        v.current = if (start + gone <= item) item - gone else if (!v.multiple or old == gone) null else @min(start, old - gone - 1);
    };
    if (v.wanted_in_view) |item| if (start <= item) {
        v.wanted_in_view = if (start + gone <= item) item - gone else null;
    };
    if (v.renaming) |item| if (start + gone <= item) {
        v.renaming = item - gone;
    } else if (start <= item) v.closeEditor();
    try v.setCount(old - gone);
}

/// For Moving.move: puts the selected items in front of this one, in the list that the source takes them from. It has
/// one for each item.
pub fn moveSelected(v: *IconView, comptime T: type, list: []T, to: usize) Error!void {
    std.debug.assert(list.len == v.count);
    const numbers = try v.numbersAfterMove(to);
    defer app.gpa.free(numbers);
    const old = try app.gpa.dupe(T, list);
    defer app.gpa.free(old);
    try v.renumber(numbers);
    for (old, numbers) |one, n| list[n] = one;
}

/// Moves the selected items of another view in front of this one, or to the end. These are the lists that both sources take
/// their items from, with one for each. The items are the selected ones here then, or the first of them if only one can be.
/// They keep their pictures if these have the same size here, so the picture must follow from what is in the list.
pub fn takeSelected(v: *IconView, comptime T: type, gpa: std.mem.Allocator, list: *std.ArrayList(T), other: *IconView, other_list: *std.ArrayList(T), to: usize) Error!void {
    std.debug.assert(v != other and list.items.len == v.count and other_list.items.len == other.count);
    const n = if (other.multiple) other.selection.count() else @intFromBool(other.nextSelected(0) != null);
    if (n == 0) return;
    const at = @min(to, v.count);
    const new = try list.addManyAt(gpa, at, n);
    var it = other.nextSelected(0);
    for (new) |*one| {
        one.* = other_list.items[it.?];
        it = other.nextSelected(it.? + 1);
    }
    var result = v.itemsInserted(at, n);
    if (v.count != list.items.len) {
        list.replaceRangeAssumeCapacity(at, n, &.{});
        return result;
    }
    v.takePictures(other, at);
    _ = v.selectOnly(at);
    if (v.multiple) for (at + 1..at + n) |i| {
        _ = v.setSelected(i, true);
    };
    v.show(at);
    // From the end, so that the others keep their numbers. Several at once if they are together.
    var end = other.count;
    while (0 < end) {
        var start = end;
        while (0 < start and other.isSelected(start - 1)) start -= 1;
        if (start == end) {
            end -= 1;
            continue;
        }
        other_list.replaceRangeAssumeCapacity(start, end - start, &.{});
        other.itemsRemoved(start, end - start) catch |err| {
            result = err;
        };
        end = start;
    }
    return result;
}

/// Those that the other view still waits for are asked for again.
fn takePictures(v: *IconView, other: *IconView, at: usize) void {
    const s = v.source orelse return;
    if (s.vtable.picture == null or v.picture_pixels != other.picture_pixels) return;
    // They can be asked for, too.
    v.pictures.ensureUnusedCapacity(app.gpa, other.pictures.count()) catch return;
    var i = at;
    var it = other.nextSelected(0);
    while (it) |item| : (it = other.nextSelected(item + 1)) {
        if (other.pictures.get(item)) |known| if (known) |kept| {
            _ = other.pictures.remove(item);
            v.pictures.putAssumeCapacity(i, kept);
        };
        i += 1;
    }
}

/// Call this after the program has done the same by itself. The same items as before stay selected, and keep their pictures.
pub fn itemsMoved(v: *IconView, to: usize) Error!void {
    const numbers = try v.numbersAfterMove(to);
    defer app.gpa.free(numbers);
    try v.renumber(numbers);
}

/// The new number of each item.
fn numbersAfterMove(v: *const IconView, to: usize) Error![]usize {
    const numbers = try app.gpa.alloc(usize, v.count);
    const at = @min(to, v.count);
    var n: usize = 0;
    for ([_]struct { usize, usize, bool }{ .{ 0, at, false }, .{ 0, v.count, true }, .{ at, v.count, false } }) |part| {
        for (part[0]..part[1]) |item| if (v.isSelected(item) == part[2]) {
            numbers[item] = n;
            n += 1;
        };
    }
    return numbers;
}

/// Changes nothing if it fails.
fn renumber(v: *IconView, numbers: []const usize) Error!void {
    var selected: Bits = try .initEmpty(app.gpa, v.count);
    errdefer selected.deinit(app.gpa);
    var moved: @FieldType(IconView, "pictures") = .empty;
    try moved.ensureTotalCapacity(app.gpa, v.pictures.count());
    if (v.multiple) for (numbers, 0..) |n, old| if (v.selection.isSet(old)) selected.set(n);
    v.selection.deinit(app.gpa);
    v.selection = selected;
    var it = v.pictures.iterator();
    while (it.next()) |e| moved.putAssumeCapacity(numbers[e.key_ptr.*], e.value_ptr.*);
    v.pictures.deinit(app.gpa);
    v.pictures = moved;
    for ([_]*?usize{ &v.current, &v.wanted_in_view, &v.renaming }) |of| if (of.*) |*item| {
        item.* = numbers[item.*];
    };
    v.landing = null;
    v.anchor = null;
    v.group.widget.relayout();
    v.group.widget.redraw();
}

/// For a source whose picture() has returned null: here it is now. Copies what it needs, and nothing if the item is out
/// of sight, as then it is asked for again later.
pub fn setPicture(v: *IconView, item: usize, picture: images.Image) Error!void {
    if (!v.pictures.contains(item)) return;
    try v.keepPicture(item, picture);
    v.group.widget.redraw();
}

fn keepPicture(v: *IconView, item: usize, i: images.Image) Error!void {
    if (i.width == 0 or i.height == 0) return;
    const part = @as(f64, @floatFromInt(v.picture_pixels)) / @as(f64, @floatFromInt(@max(i.width, i.height)));
    const small = try i.reduced(app.gpa, images.levelFor(part));
    const to = v.pictures.getPtr(item).?;
    if (to.*) |old| old.image.deinit(app.gpa);
    to.* = .{ .image = small, .width = i.width, .height = i.height };
}

fn pictureOf(v: *IconView, item: usize) Error!?Kept {
    if (v.pictures.get(item)) |known| return known;
    const s = v.source orelse return null;
    const ask = s.vtable.picture orelse return null;
    try v.pictures.put(app.gpa, item, null);
    if (try ask(s.context, item)) |i| try v.keepPicture(item, i);
    return v.pictures.get(item) orelse null;
}

fn forgetPictures(v: *IconView) void {
    var it = v.pictures.valueIterator();
    while (it.next()) |kept| if (kept.*) |k| k.image.deinit(app.gpa);
    v.pictures.clearRetainingCapacity();
}

/// Gives them the new numbers after items were removed or added there.
fn movePictures(v: *IconView, start: usize, gone: usize, added: usize) Error!void {
    var new: @FieldType(IconView, "pictures") = .empty;
    try new.ensureTotalCapacity(app.gpa, v.pictures.count());
    var it = v.pictures.iterator();
    while (it.next()) |e| {
        const item = e.key_ptr.*;
        if (start <= item and item < start + gone) {
            if (e.value_ptr.*) |k| k.image.deinit(app.gpa);
        } else new.putAssumeCapacity(if (item < start) item else item - gone + added, e.value_ptr.*);
    }
    v.pictures.deinit(app.gpa);
    v.pictures = new;
}

/// Forgets those that are far from what is seen, but not each time.
fn thinPictures(v: *IconView, first: usize, end: usize) Error!void {
    const near = @max(end - first, 16);
    if (v.pictures.count() < 6 * near) return;
    var new: @FieldType(IconView, "pictures") = .empty;
    try new.ensureTotalCapacity(app.gpa, v.pictures.count());
    var it = v.pictures.iterator();
    while (it.next()) |e| {
        const item = e.key_ptr.*;
        if (first <= item + near and item < end + near) {
            new.putAssumeCapacity(item, e.value_ptr.*);
        } else if (e.value_ptr.*) |k| k.image.deinit(app.gpa);
    }
    v.pictures.deinit(app.gpa);
    v.pictures = new;
}

// Selection. None of these functions call back.

pub fn isSelected(v: *const IconView, item: usize) bool {
    if (!v.multiple) return v.current == item;
    return item < v.selection.capacity() and v.selection.isSet(item);
}

/// True if this changed anything.
pub fn setSelected(v: *IconView, item: usize, on: bool) bool {
    if (v.count <= item or v.isSelected(item) == on) return false;
    if (!v.multiple) return v.selectOnly(if (on) item else null);
    v.selection.setValue(item, on);
    v.group.widget.redraw();
    return true;
}

/// Makes this the current item, and the only one that is selected. True if other items are selected than before.
pub fn selectOnly(v: *IconView, wanted: ?usize) bool {
    const item = if (wanted) |i| (if (i < v.count) i else null) else null;
    var changed = v.current != item;
    if (v.multiple) {
        const was = if (item) |i| v.selection.isSet(i) else false;
        if (was) v.selection.unset(item.?);
        changed = !was and item != null or v.selection.findFirstSet() != null;
        v.selection.unsetAll();
        if (item) |i| v.selection.set(i);
    }
    v.setCurrent(item);
    return changed;
}

/// Moves the focus to an item.
pub fn setCurrent(v: *IconView, item: ?usize) void {
    v.current = item;
    v.group.widget.redraw();
}

/// All from one to the other, in the order in which they are read.
fn selectRange(v: *IconView, a: usize, b: usize, on: bool) bool {
    var changed = false;
    for (@min(a, b)..@max(a, b) + 1) |item| {
        if (v.selection.isSet(item) == on) continue;
        v.selection.setValue(item, on);
        changed = true;
    }
    if (changed) v.group.widget.redraw();
    return changed;
}

/// The first selected item whose number is not lower than this. For going through all of them:
/// `var it = v.nextSelected(0); while (it) |item| : (it = v.nextSelected(item + 1))`.
pub fn nextSelected(v: *const IconView, start: usize) ?usize {
    if (!v.multiple) return if (v.current) |item| (if (start <= item) item else null) else null;
    var item = start;
    const bits = @bitSizeOf(usize);
    while (item < v.count) {
        // Skips many at once.
        if (item % bits == 0 and v.selection.masks[item / bits] == 0) {
            item += bits;
        } else if (v.selection.isSet(item)) return item else item += 1;
    }
    return null;
}

/// The names of the selected items, one in each line. The caller frees it.
pub fn selectedText(v: *const IconView, gpa: std.mem.Allocator) Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(gpa);
    const s = v.source orelse return out.toOwnedSlice(gpa);
    var it = v.nextSelected(0);
    while (it) |item| : (it = v.nextSelected(item + 1)) {
        try out.appendSlice(gpa, (try s.vtable.item(s.context, item)).name);
        try out.append(gpa, '\n');
    }
    return out.toOwnedSlice(gpa);
}

// Renaming

/// Opens a field for the name of an item and scrolls to it. False if it cannot be renamed, or if a name that is being
/// edited now cannot be used. The item becomes the current one, but this does not call back.
pub fn startRename(v: *IconView, item: usize) Error!bool {
    if (!try v.stopRename(true)) return false;
    const s = v.source orelse return false;
    const w = &v.group.widget;
    if (s.vtable.rename == null or !v.names or !w.reallyActive()) return false;
    try v.layoutNow();
    if (v.shown() <= item) return false;
    const known = try s.vtable.item(s.context, item);
    if (known.read_only) return false;
    const i = try v.makeEditor();
    try i.setText(known.name);
    var stem = @min(known.stem orelse known.name.len, known.name.len);
    // Not a part of a character.
    while (stem < known.name.len and known.name[stem] & 0xc0 == 0x80) stem += 1;
    // With some room for typing.
    v.editor_width = (try i.widget.measure()).h + @as(i32, @intFromFloat(@ceil(try app.fonts.width(i.widget.style.get(.text_font), i.widget.style.get(.text_size), i.text()))));
    v.renaming = item;
    if (v.multiple) v.setCurrent(item) else _ = v.selectOnly(item);
    v.show(item);
    i.widget.show();
    if (i.widget.takeFocus()) app.setPendingCallback(&i.widget);
    // After that, as a key has moved the focus there, which selects all of it.
    i.select(stem, 0);
    return true;
}

/// Closes the field, after giving a changed name to the source if it is to be kept. False if the source did not take it;
/// then the field stays open. True if nothing was being renamed.
pub fn stopRename(v: *IconView, keep: bool) Error!bool {
    const item = v.renaming orelse return true;
    const i = v.editor.?;
    if (keep and i.widget.flags.changed) if (v.source) |s| if (s.vtable.rename) |rename| {
        _ = app.cancelPendingCallback(&i.widget);
        const text = try app.gpa.dupe(u8, i.text());
        defer app.gpa.free(text);
        if (!try rename(s.context, item, text)) {
            if (v.renaming == null) return true;
            i.select(i.text().len, 0);
            if (i.widget.isFocused()) app.setPendingCallback(&i.widget);
            return false;
        }
    };
    v.closeEditor();
    return true;
}

/// The user does something else. What the source does not take is lost.
fn leaveEditor(v: *IconView) Error!void {
    if (!try v.stopRename(true)) v.closeEditor();
}

fn closeEditor(v: *IconView) void {
    if (v.renaming == null) return;
    v.renaming = null;
    const w = &v.editor.?.widget;
    _ = app.cancelPendingCallback(w);
    if (app.focus() == w) app.setFocus(&v.group.widget);
    w.hide();
    v.group.widget.redraw();
}

fn makeEditor(v: *IconView) Error!*Input {
    if (v.editor) |i| return i;
    const i: *Input = try .create(&v.group, .{}, "");
    i.widget.vtable = &editor_vtable;
    i.widget.style = &editor_style;
    i.widget.flags.tab_to_focus = false;
    i.widget.when = .{ .release = true };
    i.widget.setCallback(editorLeft, v);
    i.widget.flags.invisible = true;
    v.editor = i;
    return i;
}

/// The focus has gone somewhere else.
fn editorLeft(_: *Widget, data: ?*anyopaque) void {
    const v: *IconView = @ptrCast(@alignCast(data.?));
    // The user has gone to another program, and may come back.
    if (app.focus() == null) return;
    v.leaveEditor() catch |err| app.fail(err);
}

const editor_vtable: Widget.VTable = v: {
    var v = Input.vtable;
    v.handle = handleEditor;
    break :v v;
};

fn handleEditor(w: *Widget, e: Event) bool {
    if (e == .key) if (from(&w.parent.?.widget).handleEditorKey() catch |err| {
        app.fail(err);
        return true;
    }) return true;
    const used = Input.vtable.handle(w, e);
    // Or else the arrows would go on to the next widget.
    return used or (e == .key and switch (app.current.key) {
        .up, .down, .left, .right, .home, .end, .page_up, .page_down => true,
        else => false,
    });
}

/// The keys that end it.
fn handleEditorKey(v: *IconView) Error!bool {
    const item = v.renaming orelse return false;
    const m = app.current.modifiers;
    const key = app.current.key;
    if (key != .escape and key != .none) v.show(item);
    if (m.ctrl or m.alt or m.meta) return false;
    switch (key) {
        .escape => v.closeEditor(),
        .enter, .keypad_enter => _ = try v.stopRename(true),
        .tab => try v.renameNext(m.shift),
        else => return false,
    }
    return true;
}

/// The next item that can be renamed, or the one before. This may call back, so do nothing after it.
fn renameNext(v: *IconView, back: bool) Error!void {
    const place = v.renaming.?;
    if (!try v.stopRename(true)) return;
    try v.layoutNow();
    const s = v.source orelse return;
    // This may have put the item elsewhere.
    var item = v.current orelse place;
    // Not through a million that are read only.
    for (0..1000) |_| {
        if (back and item == 0) return;
        item = if (back) item - 1 else item + 1;
        if (v.shown() <= item) return;
        if ((try s.vtable.item(s.context, item)).read_only) continue;
        const changed = v.selectOnly(item);
        _ = try v.startRename(item);
        if (changed) v.tellAndFinish();
        return;
    }
}

/// Over the name, and in the view if there is room for it.
fn placeEditor(v: *IconView) void {
    const item = v.renaming orelse return;
    if (v.shown() <= item or v.sizes.line == 0) return v.closeEditor();
    const w = &v.editor.?.widget;
    const plate = v.onScreen(v.plateOf(item));
    const view = v.area.view;
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    const h = v.sizes.line + 1000 - inside.h;
    const wide = @min(@max(plate.w, v.editor_width), view.w);
    const x = @max(view.x, @min(plate.centerX() - @divTrunc(wide, 2), view.right() - wide));
    const r: Rectangle = .init(x, plate.bottom() - v.sizes.pad - v.sizes.line - @divTrunc(1000 - inside.h, 2), wide, h);
    if (r.eql(w.rect)) return;
    w.rect = r;
    w.layout_damage.contents = true;
}

fn editorAtMouse(v: *const IconView) ?*Widget {
    if (v.renaming == null or !Widget.eventInside(v.area.view)) return null;
    const w = &v.editor.?.widget;
    return if (Widget.eventInside(w.rect)) w else null;
}

// Places

/// Scrolls no more than needed to show this item.
pub fn show(v: *IconView, item: usize) void {
    v.wanted_in_view = item;
    v.group.widget.relayout();
}

/// The item at a place of the widget. Null between them, and if it is not seen.
pub fn itemAt(v: *const IconView, x: i32, y: i32) ?usize {
    const view = v.area.view;
    if (!view.contains(x, y)) return null;
    const across = if (app.right_to_left) view.right() - 1 - x else x - view.x;
    const n: i64 = @intCast(v.columns);
    const column: usize = @intCast(@divTrunc((@as(i64, across) + 1) * n - 1, view.w));
    const row: usize = @intCast(@divTrunc(y - view.y + v.area.y, v.sizes.cell().h));
    const item = row * v.columns + column;
    return if (item < v.shown() and v.onScreen(v.plateOf(item)).contains(x, y)) item else null;
}

/// How many have a place. More would need more pixels than can be counted.
fn shown(v: *const IconView) usize {
    return @min(v.count, @as(usize, @intCast(@divTrunc(highest, v.sizes.cell().h))) * v.columns);
}

fn heightWith(v: *const IconView, columns: usize) i32 {
    const h = v.sizes.cell().h;
    const rows = std.math.divCeil(usize, v.count, columns) catch unreachable;
    return @as(i32, @intCast(@min(rows, @as(usize, @intCast(@divTrunc(highest, h)))))) * h;
}

/// Where an item is, from the start of the first one. See onScreen().
pub fn plateOf(v: *const IconView, item: usize) Rectangle {
    const plate = v.sizes.plate;
    const width: i64 = v.area.view.w;
    const n: i64 = @intCast(v.columns);
    const column: i64 = @intCast(item % v.columns);
    const left: i32 = @intCast(@divTrunc(column * width, n));
    const right: i32 = @intCast(@divTrunc((column + 1) * width, n));
    const x = left + @max(0, @divTrunc(right - left - plate.w, 2));
    return .init(
        if (app.right_to_left) v.area.view.w - x - plate.w else x,
        @as(i32, @intCast(item / v.columns)) * v.sizes.cell().h + @divTrunc(v.sizes.gap, 2),
        plate.w,
        plate.h,
    );
}

/// Where that is in the widget now.
pub fn onScreen(v: *const IconView, r: Rectangle) Rectangle {
    return r.moved(v.area.view.x, v.area.view.y - v.area.y);
}

fn sizesNow(v: *const IconView) Error!Sizes {
    const w = &v.group.widget;
    var s: Sizes = .{ .picture = @max(1, v.picture_size orelse w.scaled(64)), .pad = w.scaled(4), .gap = w.scaled(4) };
    s.plate = .{ .w = s.picture + 2 * s.pad, .h = s.picture + 2 * s.pad };
    if (!v.names) return s;
    const font = w.style.get(.text_font);
    const size = w.style.get(.text_size);
    const m = try app.fonts.metrics(font, size);
    s.line = @intFromFloat(@ceil(m.ascent + m.descent));
    const digits = @ceil(try app.fonts.width(font, size, "0") * @as(f32, @floatFromInt(v.name_length)));
    s.plate.w = @max(s.picture, @as(i32, @intFromFloat(digits))) + 2 * s.pad;
    s.plate.h += s.line + @divTrunc(s.pad, 2);
    return s;
}

fn measure(w: *const Widget) Error!Widget.Size {
    const v = from(@constCast(w));
    const cell = (try v.sizesNow()).cell();
    const inside = w.style.get(.box).inset(w.flags, .sized(1000, 1000));
    return .{
        .w = cell.w * v.wanted_columns + Scrollbar.thickness + 1000 - inside.w,
        .h = cell.h * v.wanted_rows + 1000 - inside.h,
    };
}

fn layout(w: *Widget) Error!void {
    const v = from(w);
    const a = &v.area;
    try Widget.layoutDefault(w);
    v.setAnchor();
    v.sizes = try v.sizesNow();
    const cell = v.sizes.cell();
    const inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
    // If all have room without a scrollbar there is none. Else there is one, and the columns go by the room that is left. With
    // less columns it is not lower, so the scrollbar is needed then, too.
    v.columns = columnsIn(inside.w, cell.w);
    if (a.vertical == .always or (a.vertical == .automatic and inside.h < v.heightWith(v.columns))) {
        v.columns = columnsIn(inside.w - Scrollbar.thickness, cell.w);
    }
    const size: Widget.Size = .{ .w = 0, .h = v.heightWith(v.columns) };
    if (v.anchor) |t| a.y = @max(0, v.plateOf(t.item).y - t.offset);
    a.setLine(@max(8, @divTrunc(cell.h, 3)));
    a.arrange(inside, size);
    if (v.wanted_in_view) |item| {
        v.wanted_in_view = null;
        if (item < v.shown() and !a.view.isEmpty()) {
            const top = @as(i32, @intCast(item / v.columns)) * cell.h;
            a.y = @min(@max(a.y, top + cell.h - a.view.h), top);
            a.arrange(inside, size);
            v.anchor = null;
        }
    }
    if (v.anchor) |*t| t.y = a.y;
    w.redraw();
    v.placeEditor();
    try v.group.layoutChildren();
}

fn columnsIn(width: i32, cell: i32) usize {
    return @intCast(@max(1, @divTrunc(width, cell)));
}

/// While the places are still those that the user sees.
fn setAnchor(v: *IconView) void {
    const a = &v.area;
    // Kept while the size changes many times, or else it would go up a little each time.
    if (v.anchor) |t| if (t.y == a.y) return;
    v.anchor = null;
    if (a.y == 0 or a.view.isEmpty()) return;
    const h = v.sizes.cell().h;
    var item = @as(usize, @intCast(@divTrunc(a.y, h))) * v.columns;
    if (v.current) |i| {
        const r = v.plateOf(i);
        if (a.y <= r.y and r.bottom() <= a.y + a.view.h) item = i;
    }
    if (item < v.shown()) v.anchor = .{ .item = item, .offset = v.plateOf(item).y - a.y, .y = a.y };
}

fn layoutNow(v: *IconView) Error!void {
    const w = &v.group.widget;
    if (w.layout_damage.any()) try w.layout();
}

// Events

fn handle(w: *Widget, e: Event) bool {
    return from(w).handleEvent(e) catch |err| {
        app.fail(err);
        return true;
    };
}

/// This may call back, so do nothing after it.
fn tell(v: *IconView, reason: Reason) void {
    const w = &v.group.widget;
    v.reason = reason;
    if (w.when.changed or reason == .activated) {
        w.flags.changed = false;
        return w.doCallback();
    }
    w.flags.changed = true;
}

/// At the end of a click, or after a key. Do nothing after it.
pub fn finish(v: *IconView) void {
    const w = &v.group.widget;
    if (!w.when.release or !(w.flags.changed or w.when.not_changed)) return;
    w.flags.changed = false;
    w.doCallback();
}

/// The same.
fn tellAndFinish(v: *IconView) void {
    // The callback may destroy the view.
    const told = v.group.widget.when.changed;
    v.tell(.selected);
    if (!told) v.finish();
}

fn handleEvent(v: *IconView, e: Event) app.Error!bool {
    const w = &v.group.widget;
    const a = &v.area;
    switch (e) {
        .focus, .unfocus => {
            w.redraw();
            // The window has got the keyboard back.
            if (e == .focus and v.renaming != null) if (v.editor.?.widget.takeFocus()) app.setPendingCallback(&v.editor.?.widget);
            return true;
        },
        .dnd_drag => return if (v.editorAtMouse()) |i| i.send(e) else Widget.handleDefault(w, e),
        .focus_change => return true,
        .enter, .move => {
            if (v.editorAtMouse()) |i| if (i.send(e)) return true;
            if (a.send(e)) return true;
            _ = Widget.handleDefault(w, e);
            try v.showTooltip();
            return true;
        },
        .mouse_wheel => return a.send(e) or a.turn(app.current.dx, app.current.dy),
        .push => {
            if (w.isPushed()) return true;
            if (v.editorAtMouse()) |i| return i.send(e);
            if (!Widget.eventInside(a.view)) return a.send(e);
            // Before the click selects something, as this may change the items.
            try v.leaveEditor();
            try v.layoutNow();
            try v.pushed();
            return true;
        },
        .drag => {
            try v.dragged();
            return true;
        },
        .release => {
            if (w.isPushed()) return true;
            const was = v.push;
            v.stopBand();
            v.push = .nothing;
            if (was == .move or was == .stopped) {
                app.current.is_click = false;
                app.current.clicks = 0;
                if (was == .move and row_lists.give(.{ .icons = v })) return true;
                row_lists.leave();
                const landing = v.landing;
                v.setLanding(null);
                if (landing) |l| if (v.moving) |moving| try moving.move(moving.context, v, @min(l.to, v.count));
                v.finish();
                return true;
            }
            if (was == .hold and v.multiple and v.current != null and v.selectOnly(v.current)) {
                v.tellAndFinish();
            } else if (was != .hold or v.current == null or app.current.clicks == 0) {
                v.finish();
            } else {
                // Else a third click would be another double click.
                app.current.is_click = false;
                v.tell(.activated);
            }
            return true;
        },
        .timeout => {
            v.scrolls = false;
            if (v.push != .band and v.push != .move) return true;
            if (v.push != .move or !row_lists.scroll()) v.scrollLines(a.edgeAtMouse());
            try v.layoutNow();
            if (v.push == .band) try v.moveBand() else try v.moveOn();
            return true;
        },
        .key => return v.handleKey(),
        .cancel => {
            if (v.push == .move) {
                v.stopMoving();
                return true;
            }
            if (v.push != .band) return false;
            const changed = !v.base.eql(v.selection);
            std.mem.swap(Bits, &v.base, &v.selection);
            v.stopBand();
            if (changed) v.tellAndFinish();
            return true;
        },
        .show, .hide, .activate, .deactivate => {
            if (e == .hide or e == .deactivate) {
                v.stopBand();
                if (v.push == .move) v.stopMoving();
                try v.leaveEditor();
            }
            return Group.handleWidget(w, e);
        },
        else => return Widget.handleDefault(w, e),
    }
}

/// That of the item, or its name if not all of it is seen, or else that of the view.
fn showTooltip(v: *IconView) Error!void {
    const w = &v.group.widget;
    if (v.itemAt(app.current.x, app.current.y)) |i| if (v.source) |s| {
        const item = try s.vtable.item(s.context, i);
        const is_cut = v.names and @as(f32, @floatFromInt(v.sizes.plate.w - 2 * v.sizes.pad)) <
            try app.fonts.width(w.style.get(.text_font), w.style.get(.text_size), item.name);
        return Tooltip.enter(w, v.onScreen(v.plateOf(i)), if (0 < item.tooltip.len or !is_cut) item.tooltip else item.name);
    };
    Tooltip.enter(w, .{}, "");
}

/// This may call back, so do nothing after it.
fn pushed(v: *IconView) app.Error!void {
    const m = app.current.modifiers;
    const adds = v.multiple and (m.ctrl or m.shift);
    v.push = .nothing;
    v.pushed_at = v.mousePlace();
    var changed = false;
    const here = v.itemAt(app.current.x, app.current.y) orelse {
        app.current.is_click = false;
        app.current.clicks = 0;
        if (!adds) changed = v.selectOnly(null);
        if (v.multiple) try v.startBand(m.ctrl);
        if (changed) v.tell(.selected);
        return;
    };
    // Only the second click on the same item is a double click.
    if (v.current != here) app.current.clicks = 0;
    if (adds) {
        app.current.is_click = false;
        app.current.clicks = 0;
        if (m.shift) {
            changed = v.selectRange(v.current orelse here, here, true);
        } else changed = v.setSelected(here, !v.isSelected(here));
        v.setCurrent(here);
    } else {
        v.push = .hold;
        // The others stay selected until the button goes up, as they may be dragged, too.
        if (v.multiple and v.isSelected(here)) v.setCurrent(here) else changed = v.selectOnly(here);
    }
    v.show(here);
    if (changed) v.tell(.selected);
}

/// The same.
fn dragged(v: *IconView) app.Error!void {
    if (v.push == .hold) {
        if (app.current.is_click) return;
        if (v.moving != null and v.nextSelected(0) != null) {
            v.push = .move;
            return v.moveOn();
        }
        v.push = .nothing;
        if (v.dragging) |d| {
            // There will be no release if it begins.
            if (try d.start(d.context, v)) v.finish();
            return;
        }
        v.push = .select;
        if (v.multiple) {
            try v.startBand(false);
            v.base.unsetAll();
        }
    }
    switch (v.push) {
        .band => try v.moveBand(),
        .move => try v.moveOn(),
        .select => if (v.itemAt(app.current.x, app.current.y)) |item| {
            if (!v.selectOnly(item)) return;
            v.show(item);
            v.tell(.selected);
        },
        else => {},
    }
}

fn stopMoving(v: *IconView) void {
    v.push = .stopped;
    v.setLanding(null);
    row_lists.leave();
}

// These are for row_lists.zig.

/// Shows where items of the other list would go.
pub fn landFrom(v: *IconView, other: RowList) app.Error!void {
    // The program may have added or removed some.
    try v.layoutNow();
    const l = v.placeAtMouse();
    v.setLanding(if (l != null and v.acceptsFrom(other, l.?.to)) l else null);
}

/// Where the keyboard would put them: behind the current item, or before it if they cannot go there or with `in_front`.
fn placeAtCurrent(v: *IconView, other: RowList, in_front: bool) ?Landing {
    if (v.current) |i| if (i < v.shown()) {
        if (!in_front and v.acceptsFrom(other, i + 1)) return .{ .to = i + 1, .at_end = true };
        return if (v.acceptsFrom(other, i)) .{ .to = i, .at_end = false } else null;
    };
    return if (v.shown() == v.count and v.acceptsFrom(other, v.count)) .{ .to = v.count, .at_end = 0 < v.count } else null;
}

/// False if they cannot go there.
pub fn landAtCurrent(v: *IconView, other: RowList, in_front: bool) app.Error!bool {
    try v.layoutNow();
    v.setLanding(v.placeAtCurrent(other, in_front));
    return v.landing != null;
}

pub fn hasSelected(v: *const IconView) app.Error!bool {
    return v.nextSelected(0) != null;
}

fn acceptsFrom(v: *IconView, other: RowList, to: usize) bool {
    const r = v.receiving orelse return false;
    const accepts = r.accepts orelse return true;
    return accepts(r.context, v, other, to);
}

/// They are dropped there. False if they cannot go there.
pub fn receiveFrom(v: *IconView, other: RowList) app.Error!bool {
    const l = v.landing orelse return false;
    v.setLanding(null);
    const r = v.receiving orelse return false;
    // A name that is being edited here belongs to its item, and what the source does with it may change the numbers.
    try v.leaveEditor();
    try r.receive(r.context, v, other, @min(l.to, v.count));
    return true;
}

pub fn rowsWereMoved(v: *IconView) void {
    v.tellAndFinish();
}

/// A part of a row of items for each.
pub fn scrollLines(v: *IconView, n: i32) void {
    v.area.scrollBy(0, @floatFromInt(n * @divTrunc(v.sizes.cell().h, 6)));
}

pub fn setLanding(v: *IconView, landing: ?Landing) void {
    if (std.meta.eql(v.landing, landing)) return;
    v.landing = landing;
    v.group.widget.redraw();
}

/// The mouse is elsewhere while items are moved, or the view has scrolled. This may call back, so do nothing after it.
fn moveOn(v: *IconView) app.Error!void {
    const w = &v.group.widget;
    if (try row_lists.offer(.{ .icons = v })) v.setLanding(null) else {
        if (v.dragging) |d| if (row_lists.isOutside(w) and try d.start(d.context, v)) {
            // There will be no release.
            v.push = .nothing;
            v.setLanding(null);
            return v.finish();
        };
        // The program may have added or removed some.
        try v.layoutNow();
        const l = if (0 < v.count) v.placeAtMouse() else null;
        v.setLanding(if (l != null and v.canMoveTo(l.?.to)) l else null);
    }
    if (v.scrolls or (row_lists.edgeAtMouse() orelse v.area.edgeAtMouse()) == 0) return;
    try w.addTimeout(0.05);
    v.scrolls = true;
}

/// Null beside the view. Above and below it is as at its edges.
fn placeAtMouse(v: *const IconView) ?Landing {
    const w = &v.group.widget;
    const view = v.area.view;
    const all = v.shown();
    if (app.current.x < 0 or w.rect.w <= app.current.x or view.isEmpty()) return null;
    // For what comes from elsewhere.
    if (all == 0) return .{ .to = 0, .at_end = false };
    const x = std.math.clamp(app.current.x - view.x, 0, view.w - 1);
    const y = std.math.clamp(app.current.y - view.y, 0, view.h - 1) + v.area.y;
    const across: i64 = if (app.right_to_left) view.w - 1 - x else x;
    const n: i64 = @intCast(v.columns);
    // The nearest of the places between the columns.
    const side: usize = @intCast(@divTrunc(2 * across * n + view.w, 2 * @as(i64, view.w)));
    const start = @as(usize, @intCast(@divTrunc(y, v.sizes.cell().h))) * v.columns;
    // Below the last one.
    if (all <= start) return .{ .to = v.count, .at_end = true };
    const end = @min(start + v.columns, all);
    const to = @min(start + side, end);
    return .{ .to = to, .at_end = to == end };
}

fn canMoveTo(v: *IconView, to: usize) bool {
    if (!v.changesOrder(to)) return false;
    const accepts = v.moving.?.accepts orelse return true;
    return accepts(v.moving.?.context, v, to);
}

/// False if this is between the selected items, or beside them, and these are all.
fn changesOrder(v: *const IconView, to: usize) bool {
    var first = to;
    while (0 < first and v.isSelected(first - 1)) first -= 1;
    var end = to;
    while (end < v.count and v.isSelected(end)) end += 1;
    return end - first != if (v.multiple) v.selection.count() else 1;
}

/// By one item or one row. This also brings together those that are not.
fn moveByKey(v: *IconView, back: bool, step: usize) app.Error!bool {
    const moving = v.moving orelse return false;
    const first = v.nextSelected(0) orelse return false;
    var to = first;
    if (back) {
        if (step <= first) to -= step;
    } else {
        while (v.nextSelected(to)) |item| to = item + 1;
        // In the last row they stay, but the last row may be shorter.
        if (step == 1 or (to - 1) / step < (v.count - 1) / step) to = @min(to + step, v.count);
    }
    // At the end they stay there, instead of moving the focus to other widgets.
    if (!v.canMoveTo(to)) return true;
    try moving.move(moving.context, v, to);
    if (v.current) |item| v.show(item);
    return true;
}

/// A line between two items, as high as their row. See onScreen().
pub fn landingLine(v: *const IconView, l: Landing) Rectangle {
    const n: i64 = @intCast(v.columns);
    const h = v.sizes.cell().h;
    // The one at whose side it is.
    const item = if (l.at_end) l.to - 1 else l.to;
    const side = item % v.columns + @intFromBool(l.at_end);
    const thick = v.group.widget.scaled(2);
    const across: i32 = @intCast(@divTrunc(@as(i64, @intCast(side)) * v.area.view.w, n));
    const x = if (app.right_to_left) v.area.view.w - across else across;
    return .init(std.math.clamp(x - @divTrunc(thick, 2), 0, @max(0, v.area.view.w - thick)), @as(i32, @intCast(item / v.columns)) * h, thick, h);
}

fn mousePlace(v: *const IconView) [2]i32 {
    return .{ app.current.x - v.area.view.x, app.current.y - v.area.view.y + v.area.y };
}

/// A rectangle between the mouse and where it was pushed. It selects what it touches.
fn startBand(v: *IconView, toggles: bool) Error!void {
    v.base.deinit(app.gpa);
    v.base = .{};
    v.base = try v.selection.clone(app.gpa);
    v.toggles = toggles;
    v.push = .band;
}

fn stopBand(v: *IconView) void {
    if (v.push != .band) return;
    v.push = .nothing;
    v.group.widget.redraw();
}

fn band(v: *const IconView) Rectangle {
    const a = v.pushed_at;
    const b = v.mousePlace();
    const x = @min(a[0], b[0]);
    const y = @min(a[1], b[1]);
    return .init(x, y, @max(a[0], b[0]) - x + 1, @max(a[1], b[1]) - y + 1);
}

/// This may call back, so do nothing after it.
fn moveBand(v: *IconView) app.Error!void {
    const w = &v.group.widget;
    const r = v.band();
    var new = try v.base.clone(app.gpa);
    const h = v.sizes.cell().h;
    const first = @as(usize, @intCast(@divTrunc(@max(0, r.y), h))) * v.columns;
    const end = (@as(usize, @intCast(@divTrunc(@max(0, r.bottom()), h))) + 1) * v.columns;
    var item = first;
    while (item < @min(end, v.shown())) : (item += 1) {
        if (!v.plateOf(item).intersect(r).isEmpty()) new.setValue(item, !(v.toggles and v.base.isSet(item)));
    }
    const changed = !new.eql(v.selection);
    v.selection.deinit(app.gpa);
    v.selection = new;
    if (v.itemAt(app.current.x, app.current.y)) |i| v.current = i;
    w.redraw();
    if (!v.scrolls and v.area.edgeAtMouse() != 0) {
        try w.addTimeout(0.05);
        v.scrolls = true;
    }
    if (changed) v.tell(.selected);
}

fn handleKey(v: *IconView) app.Error!bool {
    const w = &v.group.widget;
    // The field did not want the key.
    if (v.renaming != null) return false;
    const m = app.current.modifiers;
    const key = app.current.key;
    try v.layoutNow();
    if (try row_lists.handleKey(.{ .icons = v })) return true;
    if (m.ctrl and !m.alt and !m.meta) {
        if (key.character() == 'c') {
            const text = try v.selectedText(app.gpa);
            defer app.gpa.free(text);
            if (text.len == 0) return false;
            try app.copy(text, .clipboard);
            return true;
        }
        if (v.multiple and key.character() == 'a') {
            // All, or none with shift.
            if (0 < v.count and v.selectRange(0, v.count - 1, !m.shift)) v.tellAndFinish();
            return true;
        }
    }
    if (!m.ctrl and !m.alt and !m.meta and 0 < app.current.text.len and 0x1f < app.current.text[0] and app.current.text[0] != 0x7f) {
        return v.typeText(app.current.text);
    }
    if (key.character() == ' ' and m.ctrl) return v.toggleCurrent();
    if (key == .enter or key == .keypad_enter) {
        if (!w.when.enter_key or v.current == null) return false;
        v.tell(.activated);
        return true;
    }
    if (m.alt and !m.ctrl and !m.meta and !m.shift) switch (app.readingKey()) {
        .left => return v.moveByKey(true, 1),
        .right => return v.moveByKey(false, 1),
        .up => return v.moveByKey(true, v.columns),
        .down => return v.moveByKey(false, v.columns),
        else => {},
    };
    if (m.alt or m.meta or v.shown() == 0) return false;
    if (key == .f2) return if (m.ctrl or m.shift) false else if (v.current) |item| v.startRename(item) else false;
    const last = v.shown() - 1;
    const n = v.columns;
    const page = n * @as(usize, @intCast(@max(1, @divTrunc(v.area.view.h, v.sizes.cell().h))));
    // Without one it begins at the first that is seen.
    const seen = @min(last, @as(usize, @intCast(@divTrunc(v.area.y, v.sizes.cell().h))) * n);
    const here = v.current orelse seen;
    const has = v.current != null;
    const to = switch (app.readingKey()) {
        .left => if (has and 0 < here) here - 1 else here,
        .right => if (has) @min(last, here + 1) else here,
        .up => if (has and n <= here) here - n else here,
        // The last row may be shorter.
        .down => if (has and here / n < last / n) @min(last, here + n) else here,
        .home => 0,
        .end => last,
        .page_up => if (!has) here else if (page <= here) here - page else here % n,
        .page_down => if (!has) here else if (here + page <= last) here + page else if (here / n == last / n) here else @min(last, last / n * n + here % n),
        else => return false,
    };
    // At the end it stays here, instead of moving the focus to other widgets.
    var changed = false;
    if (v.multiple and m.shift) {
        changed = v.selectRange(here, to, true);
        v.setCurrent(to);
    } else if (v.multiple and m.ctrl) {
        v.setCurrent(to);
    } else changed = v.selectOnly(to);
    v.show(to);
    if (changed) v.tellAndFinish();
    return true;
}

/// This may call back, so do nothing after it.
fn toggleCurrent(v: *IconView) bool {
    const here = v.current orelse return false;
    if (!v.multiple) return false;
    _ = v.setSelected(here, !v.isSelected(here));
    v.tellAndFinish();
    return true;
}

/// Goes to the next name that begins with what was typed within a second. The same.
fn typeText(v: *IconView, text: []const u8) app.Error!bool {
    const s = v.source orelse return false;
    const time = app.now();
    if (std.time.ns_per_s < time - v.typed_at) v.typed.clearRetainingCapacity();
    if (v.typed.items.len == 0 and std.mem.eql(u8, text, " ")) return v.toggleCurrent();
    if (v.shown() == 0) return false;
    v.typed_at = time;
    const is_first = v.typed.items.len == 0;
    try v.typed.appendSlice(app.gpa, text);
    const found = try v.findName(s, v.typed.items, !is_first) orelse again: {
        // The same letter again and again goes through all that begin with it.
        if (std.mem.trim(u8, v.typed.items, text).len != 0) return true;
        break :again try v.findName(s, text, false) orelse return true;
    };
    const changed = v.selectOnly(found);
    v.show(found);
    if (changed) v.tellAndFinish();
    return true;
}

fn findName(v: *const IconView, s: Source, start: []const u8, with_current: bool) Error!?usize {
    const all = v.shown();
    const from_item = if (v.current) |i| i + @intFromBool(!with_current) else 0;
    for (0..all) |i| {
        const item = (from_item + i) % all;
        if (std.ascii.startsWithIgnoreCase((try s.vtable.item(s.context, item)).name, start)) return item;
    }
    return null;
}

// Appearance

fn draw(w: *Widget, c: *Canvas) Error!void {
    const v = from(w);
    const own = w.damage.own();
    w.flags.highlight = false;
    if (own) {
        try w.drawBox(c);
        try c.pushClip(v.area.view);
        defer c.popClip();
        try v.drawItems(c);
    }
    if (v.editor) |i| {
        try c.pushClip(v.area.view);
        defer c.popClip();
        if (own) i.widget.damage = .{ .all = true, .expose = true };
        if (i.widget.damage.any()) try Group.drawChild(&i.widget, c);
    }
    try v.area.draw(c, own);
}

fn drawItems(v: *IconView, c: *Canvas) Error!void {
    const w = &v.group.widget;
    const view = v.area.view;
    const inactive = !w.reallyActive();
    c.setStyle(w.style, .{ .inactive_r = inactive });
    const back = w.style.get(.color);
    c.color = back;
    c.fillRect(view);
    const s = v.source orelse return;
    if (view.isEmpty()) return;
    const pixels = c.transform(.sized(v.sizes.picture, v.sizes.picture)).w;
    if (pixels != v.picture_pixels) {
        v.forgetPictures();
        v.picture_pixels = pixels;
    }
    const h = v.sizes.cell().h;
    const is_taken = row_lists.isTaken(.{ .icons = v });
    const first = @min(v.shown(), @as(usize, @intCast(@divTrunc(v.area.y, h))) * v.columns);
    const end = @min(v.shown(), (@as(usize, @intCast(@divTrunc(v.area.y + view.h - 1, h))) + 1) * v.columns);
    for (first..end) |i| {
        const plate = v.onScreen(v.plateOf(i));
        if (!c.isVisible(plate)) continue;
        const item = try s.vtable.item(s.context, i);
        const selected = v.isSelected(i);
        const behind = if (selected) w.style.get(.selection_color) else item.color;
        if (behind) |color| {
            c.color = color;
            c.fillRect(plate);
        }
        const color = behind orelse back;
        const pad = v.sizes.pad;
        const box: Rectangle = .init(plate.x + @divTrunc(plate.w - v.sizes.picture, 2), plate.y + pad, v.sizes.picture, v.sizes.picture);
        const ink = if (selected) w.style.get(.selection_text_color).contrast(color) else item.text_color orelse w.style.get(.text_color).contrast(color);
        c.color = if (inactive) ink.lerp(color, 0.5) else ink;
        c.background = color;
        if (v.names) {
            c.font = w.style.get(.text_font);
            c.size = w.style.get(.text_size);
            const line: Rectangle = .init(plate.x + pad, plate.bottom() - pad - v.sizes.line, plate.w - 2 * pad, v.sizes.line);
            try c.pushClip(line);
            defer c.popClip();
            try label_text.drawCut(c, item.name, line, .{ .raw_label = true });
        }
        if (try v.pictureOf(i)) |k| {
            const wide: f64 = @floatFromInt(k.width);
            const high: f64 = @floatFromInt(k.height);
            const part = @min(1, @as(f64, @floatFromInt(v.sizes.picture)) / @max(wide, high));
            c.drawImageIn(k.image.rgba, k.image.width, .aligned(box, @intFromFloat(@max(1, @round(wide * part))), @intFromFloat(@max(1, @round(high * part))), .{}));
        } else if (item.symbol) |symbol| {
            const size = symbol.measure(.{ .w = box.w, .h = box.h });
            try symbol.draw(c, .aligned(box, @min(box.w, size.w), @min(box.h, size.h), .{}));
        }
        if (v.current == i and w.isFocused() or selected and is_taken) c.focusRect(plate);
    }
    const landing = v.landing orelse if (row_lists.waitingFor(.{ .icons = v })) |other| v.placeAtCurrent(other, false) else null;
    if (landing) |l| {
        const line = v.onScreen(v.landingLine(l));
        // With light edges, as the items beside it may be selected and have the same color.
        c.color = back;
        c.fillRect(.init(line.x - 1, line.y, line.w + 2, line.h));
        c.color = w.style.get(.selection_color);
        c.fillRect(line);
    }
    if (v.push == .band) {
        c.color = w.style.get(.selection_color);
        c.strokeRect(v.onScreen(v.band()));
    }
    try v.thinPictures(first, end);
}
