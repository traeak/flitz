// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows the installed fonts to pick one, with its style, size and a sample. ask() opens a window with one.

const std = @import("std");
const app = @import("app.zig");
const Browser = @import("Browser.zig");
const Button = @import("Button.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Item = @import("items.zig").Item;
const ValueInput = @import("ValueInput.zig");
const Widget = @import("Widget.zig");
const Window = @import("Window.zig");
const dialog = @import("dialog.zig");
const Font = @import("fonts.zig").Font;
const Fonts = @import("fonts.zig").Fonts;
const layouts = @import("Layout.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const row = layouts.row;
const column = layouts.column;
const fixed = layouts.fixed;
const grow = layouts.grow;
const FontChooser = @This();

const Error = Widget.Error;

pub const Choice = struct { font: Font, size: f32 = 12 };

/// What new ones show. The user can type something else.
pub var sample_text: []const u8 = "The quick brown fox jumps over the lazy dog 0123456789";

group: Group,
/// Only names with this text in them are in the list.
search: *Input,
only_fixed: *Button,
list: *Browser,
bold: *Button,
italic: *Button,
size: *ValueInput,
sample: *Input,
/// Call setValue() to change it.
choice: Choice = .{ .font = .helvetica },
/// Those that the list shows.
shown: std.ArrayList(*const Fonts.Family) = .empty,
/// Stands for each row.
item: *Item,

const vtable: Widget.VTable = .{ .draw = Group.drawWidget, .handle = Group.handleWidget, .layout = Group.layoutWidget, .measure = Group.measureWidget, .destroy = destroy };

/// Calls back for every change by the user.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8) Error!*FontChooser {
    const k = try app.gpa.create(FontChooser);
    k.* = .{
        .group = .init(&vtable, rect, label),
        .search = undefined,
        .only_fixed = undefined,
        .list = undefined,
        .bold = undefined,
        .italic = undefined,
        .size = undefined,
        .sample = undefined,
        .item = undefined,
    };
    const g = &k.group;
    const w = &g.widget;
    errdefer w.destroy();
    w.when = .{ .changed = true };

    k.search = try .create(g, .{}, "F&ind:");
    k.search.widget.when = .{ .changed = true };
    k.search.widget.setCallback(searched, k);
    k.only_fixed = try .createCheck(g, .{}, "Fixed &width");
    k.only_fixed.widget.tooltip = "Only fonts whose characters are all equally wide";
    k.only_fixed.widget.setCallback(searched, k);

    k.list = try .create(g, .{}, "");
    k.list.columns = 46;
    k.list.rows = 9;
    k.item = try .create(k.list.items, "", null);
    // Names may have any characters.
    k.item.widget.flags.raw_label = true;
    k.list.source = .{ .context = k, .flat = true, .vtable = &.{ .children = countRows, .item = rowAt } };
    k.list.group.widget.setCallback(picked, k);

    k.bold = try .createCheck(g, .{}, "&Bold");
    k.italic = try .createCheck(g, .{}, "&Italic");
    for ([_]*Button{ k.bold, k.italic }) |b| b.widget.setCallback(styled, k);
    k.size = try .create(g, .{}, "Si&ze:");
    k.size.input.columns = 5;
    try k.size.setRange(1, 200, 1);
    k.size.group.widget.setCallback(sized, k);
    k.sample = try .create(g, .{}, "");
    k.sample.widget.wanted.h = 60;
    try k.sample.setText(sample_text);
    k.sample.select(0, 0);

    try g.setLayout(column(&.{
        fixed(row(&.{ grow(k.search), fixed(k.only_fixed) })),
        grow(k.list),
        fixed(row(&.{ fixed(k.bold), fixed(k.italic), grow(layouts.space), fixed(k.size) })),
        fixed(k.sample),
    }), .{ .border = 0 });
    try k.setValue(k.choice);
    try parent.add(w);
    return k;
}

fn from(data: ?*anyopaque) *FontChooser {
    return @ptrCast(@alignCast(data.?));
}

fn destroy(w: *Widget) void {
    const k: *FontChooser = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    k.group.deinit();
    k.shown.deinit(app.gpa);
    app.gpa.destroy(k);
}

fn countRows(context: *anyopaque, path: []const u32) ?usize {
    return if (path.len == 0) from(context).shown.items.len else null;
}

fn rowAt(context: *anyopaque, path: []const u32) Error!*Widget {
    const k = from(context);
    k.item.widget.label = k.shown.items[path[0]].name;
    return &k.item.widget;
}

pub fn value(k: *const FontChooser) Choice {
    return k.choice;
}

/// Shows it in the list, and all others with it. Does not call back.
pub fn setValue(k: *FontChooser, to: Choice) Error!void {
    k.choice = .{ .font = to.font, .size = std.math.clamp(to.size, 1, 200) };
    try k.search.setText("");
    _ = k.only_fixed.widget.setState(false);
    const style = @backingInt(to.font) & 3;
    _ = k.bold.widget.setState(style & 1 != 0);
    _ = k.italic.widget.setState(style & 2 != 0);
    try k.size.setValue(k.choice.size);
    try k.fillList();
    try k.refresh();
}

/// Keeps the current font in the list if it is still there.
fn fillList(k: *FontChooser) Error!void {
    const all = try app.fonts.families();
    const chosen = try app.fonts.familyOf(k.choice.font);
    k.shown.clearRetainingCapacity();
    var current: ?Browser.Mark = null;
    for (all) |*family| {
        if (k.only_fixed.value() and !family.is_fixed) continue;
        if (std.ascii.findIgnoreCase(family.name, std.mem.trim(u8, k.search.text(), " ")) == null) continue;
        if (family == chosen) current = .init(&.{@intCast(k.shown.items.len)});
        try k.shown.append(app.gpa, family);
    }
    k.list.rowsChanged();
    _ = try k.list.selectOnly(current);
    if (current) |m| try k.list.reveal(m) else k.list.area.scrollTo(0, 0);
}

/// Shows what is chosen.
fn refresh(k: *FontChooser) Error!void {
    const family = try app.fonts.familyOf(k.choice.font);
    // What the family does not have cannot be chosen. It is remembered for the next one.
    for ([_]*Button{ k.bold, k.italic }, 0..) |b, i| {
        const has = if (family) |f| if (i == 0) f.hasBold() else f.hasItalic() else true;
        if (has) b.widget.activate() else b.widget.deactivate();
    }
    try k.sample.widget.setStyle(.text_font, k.choice.font);
    try k.sample.widget.setStyle(.text_size, k.choice.size);
}

/// The user did something. This may call back, so do nothing after it.
fn change(k: *FontChooser, to: Choice) void {
    if (std.meta.eql(to, k.choice)) return;
    k.choice = to;
    k.refresh() catch |err| return app.fail(err);
    const w = &k.group.widget;
    w.flags.changed = !w.when.changed;
    if (w.when.changed) w.doCallback();
}

fn withStyle(k: *const FontChooser, family: *const Fonts.Family, regular: Font) Font {
    var f = regular;
    if (k.bold.value() and family.hasBold()) f = f.bold();
    if (k.italic.value() and family.hasItalic()) f = f.italic();
    return f;
}

fn searched(_: *Widget, data: ?*anyopaque) void {
    from(data).fillList() catch |err| app.fail(err);
}

fn picked(_: *Widget, data: ?*anyopaque) void {
    const k = from(data);
    const m = k.list.current orelse return;
    const family = k.shown.items[m.path()[0]];
    // The one that it is already, which may be one of our own names for it.
    if (family == app.fonts.familyOf(k.choice.font) catch |err| return app.fail(err)) return;
    const regular = app.fonts.use(family) catch |err| return app.fail(err);
    k.change(.{ .font = k.withStyle(family, regular orelse return), .size = k.choice.size });
}

fn styled(_: *Widget, data: ?*anyopaque) void {
    const k = from(data);
    const regular: Font = @fromBackingInt(@intCast(@backingInt(k.choice.font) & ~@as(u12, 3)));
    const family = app.fonts.familyOf(regular) catch |err| return app.fail(err);
    const all: Fonts.Family = .{ .name = "", .is_fixed = false, .styles = @splat(.{ .path = "", .index = 0 }) };
    k.change(.{ .font = k.withStyle(family orelse &all, regular), .size = k.choice.size });
}

fn sized(_: *Widget, data: ?*anyopaque) void {
    const k = from(data);
    k.change(.{ .font = k.choice.font, .size = @floatCast(std.math.clamp(k.size.value(), 1, 200)) });
}

/// Waits for the user. Null if it was canceled.
pub fn ask(title: []const u8, start: Choice) app.Error!?Choice {
    var p: Picker = undefined;
    try p.init(title, start);
    defer p.deinit();
    try p.window.exec();
    return if (p.accepted) p.chooser.value() else null;
}

/// The window of ask(), for programs that do not want to wait.
pub const Picker = struct {
    window: *Window,
    chooser: *FontChooser,
    accepted: bool = false,

    /// It must stay in the same place until deinit().
    pub fn init(p: *Picker, title: []const u8, start: Choice) Error!void {
        p.* = .{ .window = try .create(0, 0, title), .chooser = undefined };
        errdefer p.window.destroy();
        const g = &p.window.group;
        p.chooser = try .create(g, .{}, "");
        try p.chooser.setValue(start);
        const accept: *Button = try .createReturn(g, .{}, dialog.ok);
        accept.widget.setCallback(acceptIt, p);
        const refuse: *Button = try .create(g, .{}, dialog.cancel);
        refuse.widget.setCallback(refuseIt, p);
        try layouts.sameWidth(&.{ &accept.widget, &refuse.widget });
        try g.setLayout(column(&.{
            grow(p.chooser),
            fixed(row(&.{ grow(layouts.space), fixed(accept), fixed(refuse) })),
        }), .{});
    }

    pub fn deinit(p: *Picker) void {
        p.window.destroy();
    }

    fn acceptIt(_: *Widget, data: ?*anyopaque) void {
        const p: *Picker = @ptrCast(@alignCast(data.?));
        p.accepted = true;
        p.window.hide();
    }
    fn refuseIt(_: *Widget, data: ?*anyopaque) void {
        const p: *Picker = @ptrCast(@alignCast(data.?));
        p.window.hide();
    }
};
