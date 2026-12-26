// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A button that opens a panel for finding a command by its name: the user types a part of it, and the enter key or a click
//! runs it. The commands are those of a Menu, usually the menu bar, also the ones in its submenus.

const std = @import("std");
const app = @import("app.zig");
const items = @import("items.zig");
const label_text = @import("label.zig");
const layouts = @import("Layout.zig");
const Browser = @import("Browser.zig");
const Canvas = @import("Canvas.zig");
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Menu = @import("Menu.zig");
const Popover = @import("Popover.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Flags = @import("flags.zig").Flags;
const Rectangle = @import("geometry.zig").Rectangle;
const CommandFinder = @This();

const Error = Widget.Error;

pub var default_style: Style = .{ .parent = &Style.default, .box = &boxes.none.symbol, .color = .gray75 };

/// Shown in the list. Change it for another language.
pub var nothing: []const u8 = "Nothing found";

group: Group,
/// Has the button, such as for a shortcut that opens the panel.
popover: *Popover,
menu: *Menu,
field: *Input,
list: *Browser,
/// The list shows no more than this many at once. The others can be scrolled to.
most_rows: u16 = 12,
/// Draws all rows of the list, one after the other.
row: Widget,
/// Which command it is for now, or null if there is none.
drawn: ?*const Command = null,
/// For the commands and their texts. They are copies, as the menu may change while the panel is open.
arena: std.heap.ArenaAllocator,
commands: []const Command = &.{},
/// Indexes of those that fit what was typed, the best ones first.
shown: std.ArrayList(u32) = .empty,
/// How wide the parts of a row are.
marks_width: i32 = 0,
path_width: i32 = 0,
keys_width: i32 = 0,
gap: i32 = 0,
/// The list tells about another row, but nobody clicked on it.
is_key: bool = false,

const Command = struct {
    item: *Widget,
    name: []const u8,
    /// The menus it is in, such as "Edit / More".
    path: []const u8,
    /// Such as "Ctrl+S".
    keys: []const u8,
    type: Widget.Type,
    is_on: bool,
};

const vtable: Widget.VTable = .{ .draw = Group.drawWidget, .handle = Group.handleWidget, .layout = layout, .measure = measure, .destroy = destroy };
const row_vtable: Widget.VTable = .{ .draw = drawRow, .destroy = keepRow };
const field_vtable: Widget.VTable = keys: {
    var v = Input.vtable;
    v.handle = handleField;
    break :keys v;
};
const rows_vtable: Browser.Source.VTable = .{ .children = countRows, .item = rowAt };

/// The menu must not be destroyed before this, except together with the window.
pub fn create(parent: *Group, rect: Rectangle, label: []const u8, menu: *Menu) Error!*CommandFinder {
    const f = try app.gpa.create(CommandFinder);
    f.* = .{
        .group = .init(&vtable, rect, ""),
        .popover = undefined,
        .menu = menu,
        .field = undefined,
        .list = undefined,
        .row = .{ .vtable = &row_vtable, .rect = .{}, .style = &items.default_style },
        .arena = .init(app.gpa),
    };
    const w = &f.group.widget;
    errdefer w.destroy();
    w.style = &default_style;
    f.group.resizable = .none;
    f.popover = try .create(&f.group, .{}, label);
    f.popover.fills = .{ .function = opening, .data = f };
    const inside = f.popover.inside;
    f.field = try .create(inside, .{}, "");
    f.field.widget.vtable = &field_vtable;
    f.field.widget.when = .{ .changed = true };
    f.field.widget.setCallback(typed, f);
    f.list = try .create(inside, .{}, "");
    f.list.source = .{ .context = f, .vtable = &rows_vtable, .flat = true };
    f.list.area.horizontal = .never;
    const list = &f.list.group.widget;
    // The field keeps the focus.
    list.flags.tab_to_focus = false;
    list.flags.click_to_focus = false;
    list.when = .{ .release = true, .not_changed = true };
    list.setCallback(clicked, f);
    try inside.setLayout(layouts.column(&.{ layouts.fixed(f.field), layouts.grow(f.list) }), .{ .border = 6 });
    try parent.add(w);
    return f;
}

fn from(w: *Widget) *CommandFinder {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn fromData(data: ?*anyopaque) *CommandFinder {
    return @ptrCast(@alignCast(data.?));
}

fn destroy(w: *Widget) void {
    const f = from(w);
    f.group.deinit();
    f.row.deinit();
    f.shown.deinit(app.gpa);
    f.arena.deinit();
    app.gpa.destroy(f);
}

/// Returns at once. For a menu item that opens it, or something else than the button. See Popover.open().
pub fn open(f: *CommandFinder) app.Error!void {
    return f.popover.open();
}

fn measure(w: *const Widget) Error!Widget.Size {
    return from(@constCast(w)).popover.group.widget.measure();
}

fn layout(w: *Widget) Error!void {
    const f = from(w);
    try Widget.layoutDefault(w);
    f.popover.group.widget.resize(.sized(w.rect.w, w.rect.h));
    try f.group.layoutChildren();
}

// What there is

fn opening(_: *Widget, data: ?*anyopaque) void {
    fromData(data).fill() catch |err| app.fail(err);
}

fn fill(f: *CommandFinder) Error!void {
    if (f.menu.fills) |v| v.function(f.menu.widget(), v.data);
    f.commands = &.{};
    f.shown.clearRetainingCapacity();
    f.drawn = null;
    _ = f.arena.reset(.retain_capacity);
    f.commands = try collect(f.arena.allocator(), f.menu);
    try f.measureRows();
    try f.field.setText("");
    try f.update();
}

/// All that can be chosen now, in the order of the menu.
fn collect(arena: std.mem.Allocator, menu: *Menu) Error![]const Command {
    var all: std.ArrayList(Command) = .empty;
    if (menu.widget().reallyActive()) try collectIn(arena, &all, &menu.group, "");
    return all.items;
}

fn collectIn(arena: std.mem.Allocator, all: *std.ArrayList(Command), g: *const Group, path: []const u8) Error!void {
    for (g.children.items) |w| {
        if (!w.takesEvents()) continue;
        const label = try label_text.plain(arena, w.label, w.flags);
        // Some have only a picture.
        const name = if (label.len == 0) try label_text.plain(arena, w.tooltip, .{ .raw_label = true }) else label;
        if (w.asGroup()) |sub| {
            const both = path.len != 0 and name.len != 0;
            try collectIn(arena, all, sub, if (both) try std.fmt.allocPrint(arena, "{s} / {s}", .{ path, name }) else if (path.len == 0) name else path);
            continue;
        }
        if (name.len == 0) continue;
        var buffer: [64]u8 = undefined;
        const keys = if (w.shortcuts.items.len == 0) "" else try arena.dupe(u8, w.shortcuts.items[0].write(&buffer));
        try all.append(arena, .{ .item = w, .name = name, .path = path, .keys = keys, .type = w.type, .is_on = w.flags.state });
    }
}

/// For all commands, so that nothing changes its size while the user types.
fn measureRows(f: *CommandFinder) Error!void {
    const s = f.list.group.widget.style;
    const font = s.get(.text_font);
    const size = s.get(.text_size);
    var widths: [3]f32 = .{ try app.fonts.width(font, size, nothing), 0, 0 };
    f.marks_width = 0;
    for (f.commands) |k| {
        for (&widths, [_][]const u8{ k.name, k.path, k.keys }) |*width, text| width.* = @max(width.*, try app.fonts.width(font, size, text));
        if (hasMark(k)) f.marks_width = markSize(size) + 4;
    }
    const digit = try app.fonts.width(font, size, "0");
    // Very long ones are cut off.
    f.gap = @intFromFloat(@ceil(size));
    f.path_width = @intFromFloat(@ceil(@min(widths[1], 25 * digit)));
    f.keys_width = @intFromFloat(@ceil(@min(widths[2], 25 * digit)));
    var width: i32 = @intFromFloat(@ceil(std.math.clamp(widths[0], 20 * digit, 45 * digit)));
    for ([_]i32{ f.path_width, f.keys_width }) |part| if (0 < part) {
        width += part + f.gap;
    };
    // Half a gap at both ends.
    width += f.marks_width + f.gap;
    const w = &f.list.group.widget;
    f.list.rows = @intCast(std.math.clamp(f.commands.len, 1, @max(1, f.most_rows)));
    f.list.columns = 0;
    f.list.row_height = @as(i32, @intFromFloat(@ceil(size + s.get(.leading)))) + 2;
    w.wanted.w = null;
    w.wanted.w = width + (try w.measure()).w;
    f.popover.inside.widget.relayout();
}

fn hasMark(k: Command) bool {
    return k.type == .toggle or k.type == .radio;
}

fn markSize(text_size: f32) i32 {
    return @as(i32, @intFromFloat(text_size)) + 2;
}

// Finding

fn typed(_: *Widget, data: ?*anyopaque) void {
    fromData(data).update() catch |err| app.fail(err);
}

fn update(f: *CommandFinder) Error!void {
    f.shown.clearRetainingCapacity();
    try f.shown.ensureTotalCapacity(app.gpa, f.commands.len);
    const text = f.field.text();
    for (0..4) |wanted| for (f.commands, 0..) |k, i| {
        if (rank(k, text) == wanted) f.shown.appendAssumeCapacity(@intCast(i));
    };
    f.list.rowsChanged();
    const best: ?Browser.Mark = if (f.shown.items.len == 0) null else .init(&.{0});
    _ = try f.list.selectOnly(best);
    if (best) |m| try f.list.reveal(m);
}

/// How well it fits, the best one is 0. Null if one of the words is in neither the name nor the path. Large and small
/// letters are the same if they are ASCII.
fn rank(k: Command, text: []const u8) ?usize {
    if (std.ascii.startsWithIgnoreCase(k.name, std.mem.trim(u8, text, " "))) return 0;
    var worst: usize = 1;
    var words = std.mem.tokenizeAny(u8, text, " /");
    while (words.next()) |word| {
        const level: usize = if (beginsWord(k.name, word))
            1
        else if (std.ascii.findIgnoreCase(k.name, word) != null)
            2
        else if (std.ascii.findIgnoreCase(k.path, word) != null)
            3
        else
            return null;
        worst = @max(worst, level);
    }
    return worst;
}

fn beginsWord(name: []const u8, word: []const u8) bool {
    for (0..name.len) |i| {
        const inside = 0 < i and (128 <= name[i - 1] or std.ascii.isAlphanumeric(name[i - 1]));
        if (!inside and std.ascii.startsWithIgnoreCase(name[i..], word)) return true;
    }
    return false;
}

// Using it

fn clicked(w: *Widget, data: ?*anyopaque) void {
    const f = fromData(data);
    const area = &f.list.area;
    // Not if the mouse went elsewhere before the button went up.
    if (!f.is_key and Widget.eventInside(area.view.intersect(.sized(w.rect.w, w.rect.h)))) f.run();
}

/// Closes the panel, and does what is selected as if it was chosen in the menu. This calls back, so do nothing after it.
fn run(f: *CommandFinder) void {
    f.runSelected() catch |err| app.fail(err);
}

fn runSelected(f: *CommandFinder) Error!void {
    const m = f.list.current orelse return;
    const index = m.path()[0];
    if (f.shown.items.len <= index) return;
    var arena: std.heap.ArenaAllocator = .init(app.gpa);
    defer arena.deinit();
    const wanted = f.commands[f.shown.items[index]];
    const name = try arena.allocator().dupe(u8, wanted.name);
    const path = try arena.allocator().dupe(u8, wanted.path);
    const menu = f.menu;
    {
        // Closing may call back for a field elsewhere, and that may do anything.
        var own: app.Pushing = .{ .widget = &f.group.widget, .next = app.pushes };
        var other: app.Pushing = .{ .widget = menu.widget(), .next = &own };
        app.pushes = &other;
        defer app.pushes = own.next;
        f.popover.close();
        if (own.widget == null or other.widget == null) return;
    }
    // The menu may be another one since the panel was opened.
    const item = for (try collect(arena.allocator(), menu)) |k| {
        if (k.item == wanted.item and std.mem.eql(u8, k.name, name) and std.mem.eql(u8, k.path, path)) break k.item;
    } else return;
    menu.choose(item);
}

fn handleField(w: *Widget, e: Event) bool {
    if (e == .key) {
        const f = fromData(w.callback.data);
        const m = app.current.modifiers;
        if (!m.ctrl and !m.alt and !m.meta and !m.shift) switch (app.current.key) {
            .up, .down, .page_up, .page_down => {
                f.is_key = true;
                defer f.is_key = false;
                _ = f.list.group.widget.handle(.key);
                return true;
            },
            .enter, .keypad_enter => {
                // Not with the key that opened it, which is still down.
                if (!app.current.key_repeated) f.run();
                return true;
            },
            // The field would take back what was typed.
            .escape => {
                f.popover.close();
                return true;
            },
            else => {},
        };
    }
    return Input.vtable.handle(w, e);
}

// The rows

fn countRows(context: *anyopaque, path: []const u32) ?usize {
    // One that says so if there is nothing.
    return if (path.len == 0) @max(1, fromData(context).shown.items.len) else null;
}

fn rowAt(context: *anyopaque, path: []const u32) Error!*Widget {
    const f = fromData(context);
    f.drawn = if (path[0] < f.shown.items.len) &f.commands[f.shown.items[path[0]]] else null;
    f.row.flags = .{ .output = f.drawn == null };
    return &f.row;
}

fn keepRow(_: *Widget) void {}

fn drawRow(w: *Widget, c: *Canvas) Error!void {
    const f: *CommandFinder = @alignCast(@fieldParentPtr("row", w));
    const all: Rectangle = .sized(w.rect.w, w.rect.h);
    c.setStyle(w.style, .{});
    if (w.flags.selected) {
        c.background = w.style.get(.selection_color);
        c.color = c.background;
        c.fillRect(all);
        c.color = w.style.get(.selection_text_color).contrast(c.background);
    }
    const half = f.gap >> 1;
    var r: Rectangle = .init(half, 0, all.w - f.gap, all.h);
    const color = c.color;
    defer c.color = color;
    // The name is what to read first.
    const dim = if (w.flags.selected) color else color.lerp(c.background, 0.35);
    const k = f.drawn orelse {
        c.color = dim;
        return label_text.drawCut(c, nothing, w.placed(r), Widget.onScreen(.{ .raw_label = true, .align_left = true }));
    };
    if (hasMark(k.*)) {
        const side = markSize(w.style.get(.text_size));
        const mark = w.placed(.init(r.x, (r.h - side) >> 1, side, side));
        if (k.type == .radio) try items.drawRadioMark(c, mark, k.is_on) else try items.drawCheckMark(c, mark, k.is_on);
    }
    r.setLeft(r.x + f.marks_width);
    for ([_]i32{ f.keys_width, f.path_width }, [_][]const u8{ k.keys, k.path }, [_]Flags{ .{ .align_right = true }, .{ .align_left = true } }) |width, text, side| {
        if (width == 0) continue;
        c.color = dim;
        try label_text.drawCut(c, text, w.placed(.init(r.right() - width, r.y, width, r.h)), Widget.onScreen(side.with(.{ .raw_label = true })));
        r.w -= width + f.gap;
    }
    c.color = color;
    try label_text.drawCut(c, k.name, w.placed(r), Widget.onScreen(.{ .raw_label = true, .align_left = true }));
}
