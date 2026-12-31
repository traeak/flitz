// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A strip that tells something without stopping the user, such as that a file has changed. It is hidden until open() or
//! tell() is called. It can have a few buttons, and one that closes it.

const std = @import("std");
const app = @import("app.zig");
const bidi = @import("bidi.zig");
const label_text = @import("label_text.zig");
const Button = @import("Button.zig");
const Canvas = @import("Canvas.zig");
const Color = @import("color.zig").Color;
const Event = @import("event.zig").Event;
const Group = @import("Group.zig");
const Style = @import("Style.zig");
const Tooltip = @import("Tooltip.zig");
const Widget = @import("Widget.zig");
const boxes = @import("boxes.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const MessageBar = @This();

const Error = Widget.Error;

pub const Kind = enum { message, warning, failure };

pub var message_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_up.symbol, .color = Color.rgb(0xd8, 0xe6, 0xf8), .label_color = .black };
pub var warning_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_up.symbol, .color = Color.rgb(0xff, 0xee, 0xb0), .label_color = .black };
pub var failure_style: Style = .{ .parent = &Style.default, .box = &boxes.thin_up.symbol, .color = Color.rgb(0xf8, 0xcc, 0xc8), .label_color = .black };

/// Appears when the mouse rests on the button. Change it for another language, before the first bar is created.
pub var close_text: []const u8 = "Close";

pub const max_buttons = 3;

pub const Options = struct {
    kind: Kind = .message,
    /// From left to right, at most max_buttons.
    buttons: []const []const u8 = &.{},
    /// Then it closes by itself, but not while the mouse is on it or the focus is in it.
    seconds: ?f64 = null,
};

const gap = 4;

group: Group,
text: []u8 = &.{},
/// The text for the tooltip.
hint: []u8 = &.{},
kind: Kind = .message,
/// For the callback: which button closed it. Null for the one that only closes it, the escape key and the time.
chosen: ?usize = null,
buttons: [max_buttons]*Button,
close_button: *Button,
text_area: Rectangle = .{},

const vtable: Widget.VTable = .{
    .draw = draw,
    .handle = handle,
    .layout = layout,
    .measure = measure,
    .destroy = destroy,
};

/// Calls back after the user or the time has closed it, see `chosen`.
pub fn create(parent: *Group, rect: Rectangle) Error!*MessageBar {
    const b = try app.gpa.create(MessageBar);
    b.* = .{ .group = .init(&vtable, rect, ""), .buttons = undefined, .close_button = undefined };
    const g = &b.group;
    g.resizable = .none;
    g.mirrors = true;
    g.widget.style = &message_style;
    g.widget.flags.invisible = true;
    errdefer g.widget.destroy();
    for (&b.buttons) |*button| {
        button.* = try .create(g, .{}, "");
        button.*.widget.flags.invisible = true;
        button.*.widget.setCallback(pushed, b);
    }
    b.close_button = try .create(g, .{}, "@45+");
    b.close_button.widget.tooltip = close_text;
    b.close_button.widget.setCallback(pushed, b);
    try parent.add(&g.widget);
    return b;
}

fn from(w: *Widget) *MessageBar {
    return @alignCast(@fieldParentPtr("group", w.asGroup().?));
}

fn destroy(w: *Widget) void {
    const b = from(w);
    app.gpa.free(b.text);
    app.gpa.free(b.hint);
    b.group.deinit();
    app.gpa.destroy(b);
}

pub fn isOpen(b: *const MessageBar) bool {
    return b.group.widget.visible();
}

/// Shows a text, without taking the focus. It replaces the one that is there, which does not call back. The texts are
/// copied. In that of the bar "&" and "@" are nothing special.
pub fn open(b: *MessageBar, text: []const u8, options: Options) Error!void {
    std.debug.assert(options.buttons.len <= max_buttons);
    const w = &b.group.widget;
    const new = try app.gpa.dupe(u8, text);
    const hint = Tooltip.quoted(app.gpa, text) catch |err| {
        app.gpa.free(new);
        return err;
    };
    w.tooltip = "";
    // One with the old text may be there.
    Tooltip.forget(w);
    app.gpa.free(b.text);
    app.gpa.free(b.hint);
    b.text = new;
    b.hint = hint;
    b.kind = options.kind;
    b.chosen = null;
    w.style = switch (b.kind) {
        .message => &message_style,
        .warning => &warning_style,
        .failure => &failure_style,
    };
    const had_focus = w.containsOptional(app.focus());
    for (b.buttons, 0..) |button, i| {
        if (i < options.buttons.len) {
            try button.widget.copyLabel(options.buttons[i]);
            button.widget.show();
        } else {
            button.widget.hide();
            // Letters work on hidden widgets, too.
            button.widget.setLabel("");
        }
    }
    if (had_focus and !w.containsOptional(app.focus())) _ = b.close_button.widget.takeFocus();
    w.removeTimeout();
    if (options.seconds) |seconds| try w.addTimeout(seconds);
    w.show();
    w.relayout();
    w.redraw();
}

/// The same with a format, without buttons, until the user closes it.
pub fn tell(b: *MessageBar, kind: Kind, comptime format: []const u8, args: anytype) Error!void {
    const text = try std.fmt.allocPrint(app.gpa, format, args);
    defer app.gpa.free(text);
    try b.open(text, .{ .kind = kind });
}

/// Does not call back.
pub fn close(b: *MessageBar) void {
    const w = &b.group.widget;
    w.removeTimeout();
    if (!b.isOpen()) return;
    const had_focus = w.containsOptional(app.focus());
    w.hide();
    // Otherwise the keys would do nothing until the user clicks somewhere.
    if (had_focus) if (w.topWindow()) |window| {
        _ = window.widget().takeFocus();
    };
}

/// It may call back, so do nothing after.
fn finish(b: *MessageBar, chosen: ?usize) void {
    b.close();
    b.chosen = chosen;
    b.group.widget.doCallback();
}

fn pushed(w: *Widget, data: ?*anyopaque) void {
    const b: *MessageBar = @ptrCast(@alignCast(data.?));
    b.finish(for (b.buttons, 0..) |button, i| {
        if (&button.widget == w) break i;
    } else null);
}

fn iconSize(w: *const Widget) i32 {
    return @as(i32, @intFromFloat(w.style.get(.label_size))) + 6;
}

fn textSize(b: *const MessageBar) Error!Widget.Size {
    const s = b.group.widget.style;
    return label_text.measureWith(s.get(.label_font), s.get(.label_size), b.text, 0, .{ .raw_label = true });
}

/// The width does not depend on the text, or a long one would make the window wider.
fn measure(w: *const Widget) Error!Widget.Size {
    const g: *const Group = @alignCast(@fieldParentPtr("widget", w));
    const b: *const MessageBar = @alignCast(@fieldParentPtr("group", g));
    const icon = iconSize(w);
    var size: Widget.Size = .{ .w = icon + gap + 100, .h = @max(icon, (try b.textSize()).h) };
    for (g.children.items) |child| if (child.visible()) {
        const s = try child.measure();
        size = .{ .w = size.w + gap + s.w, .h = @max(size.h, s.h) };
    };
    const inside = w.style.get(.box).inset(.{}, .sized(1000, 1000));
    return .{ .w = size.w + 2 * gap + 1000 - inside.w, .h = size.h + gap + 1000 - inside.h };
}

fn layout(w: *Widget) Error!void {
    const b = from(w);
    try Widget.layoutDefault(w);
    const area = w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h));
    var r: Rectangle = .init(area.x + gap, area.y + gap / 2, area.w - 2 * gap, area.h - gap);
    // The last one is the first from the right.
    var i = b.group.children.items.len;
    while (0 < i) {
        i -= 1;
        const child = b.group.children.items[i];
        if (!child.visible()) continue;
        const size = try child.measure();
        child.resize(Widget.placedIn(.init(r.right() - size.w, r.y + ((r.h - size.h) >> 1), size.w, size.h), area));
        r.setRight(r.right() - size.w - gap);
    }
    r.setLeft(r.x + iconSize(w) + gap);
    r.w = @max(0, r.w);
    b.text_area = Widget.placedIn(r, area);
    w.tooltip = if (r.w < (try b.textSize()).w) b.hint else "";
    try b.group.layoutChildren();
}

fn startsRight(text: []const u8) Error!bool {
    if (!bidi.isNeeded(text)) return false;
    const p: bidi.Paragraph = try .init(app.gpa, text, .automatic);
    defer p.deinit(app.gpa);
    return p.level & 1 != 0;
}

fn draw(w: *Widget, c: *Canvas) Error!void {
    const b = from(w);
    const own = w.damage.own();
    try Group.drawWidget(w, c);
    if (!own) return;
    const area = w.style.get(.box).inset(.{}, .sized(w.rect.w, w.rect.h));
    const size = iconSize(w);
    c.setStyle(w.style, w.flags.with(.{ .output = true }));
    const text_color = c.color;
    const icon = Widget.placedIn(.init(area.x + gap, area.y + ((area.h - size) >> 1), size, size), area);
    c.background = .white;
    try boxes.oval.symbol.draw(c, icon);
    c.color = text_color;
    try label_text.drawText(c, if (b.kind == .message) "i" else "!", icon, .{ .raw_label = true });
    try c.pushClip(b.text_area);
    defer c.popClip();
    var r = b.text_area;
    const missing = (try b.textSize()).w - r.w;
    if (missing <= 0) return label_text.drawText(c, b.text, r, Widget.onScreen(.{ .raw_label = true, .align_left = true }));
    // What is too long loses its end and not its beginning, which depends on the text and not on the program.
    const from_right = try startsRight(b.text);
    r = .init(if (from_right) r.x - missing else r.x, r.y, r.w + missing, r.h);
    try label_text.drawText(c, b.text, r, .{ .raw_label = true, .align_left = !from_right, .align_right = from_right });
}

fn handle(w: *Widget, e: Event) bool {
    const b = from(w);
    switch (e) {
        .timeout => {
            const is_used = w.containsOptional(app.focus()) or w.containsOptional(app.belowMouse());
            if (is_used) w.addTimeout(1) catch |err| app.fail(err) else b.finish(null);
            return true;
        },
        .key => {
            const m = app.current.modifiers;
            if (app.current.key == .escape and !m.ctrl and !m.alt and !m.meta and !m.shift) {
                b.finish(null);
                return true;
            }
        },
        // It may stay longer than it is open.
        .shortcut => if (!w.reallyVisible()) return false,
        else => {},
    }
    return Group.handleWidget(w, e);
}
