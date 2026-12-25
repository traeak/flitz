// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows the name of each key that is pressed, and gives a button the shortcut that is typed into a field.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const app = flitz.app;
const Shortcut = flitz.event.Shortcut;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

/// Shows the last key while it has the focus.
const Pad = struct {
    widget: flitz.Widget,
    last: ?Shortcut = null,
    number: u32 = 0,

    const vtable: flitz.Widget.VTable = .{ .draw = draw, .measure = measure, .handle = handle, .destroy = destroy };

    fn from(w: *flitz.Widget) *Pad {
        return @fieldParentPtr("widget", w);
    }

    fn create(parent: *flitz.Group) !*Pad {
        const p = try app.gpa.create(Pad);
        p.* = .{ .widget = .{ .vtable = &vtable, .rect = .{}, .label = "" } };
        errdefer p.widget.destroy();
        try p.widget.setStyle(.box, &flitz.boxes.down.symbol);
        try parent.add(&p.widget);
        return p;
    }

    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        app.gpa.destroy(from(w));
    }

    fn measure(_: *const flitz.Widget) !flitz.Widget.Size {
        return .{ .w = 360, .h = 90 };
    }

    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const p = from(w);
        switch (e) {
            .push => return w.takeFocus(),
            .focus, .unfocus => {
                w.redraw();
                return true;
            },
            .key => {
                p.number = @backingInt(app.current.key);
                p.last = app.current.shortcut() orelse .{ .key = app.current.key };
                w.redraw();
                // Tab still goes to the next widget.
                return app.current.key != .tab;
            },
            else => return false,
        }
    }

    fn draw(w: *flitz.Widget, c: *flitz.Canvas) !void {
        const p = from(w);
        try w.drawBox(c);
        const inside = w.style.get(.box).inset(w.flags, .sized(w.rect.w, w.rect.h));
        c.color = .black;
        var name: [64]u8 = undefined;
        var text: [100]u8 = undefined;
        const last = p.last orelse return flitz.label.drawText(c, if (w.isFocused()) "Press a key" else "Click here", inside, .{});
        try flitz.label.drawText(c, std.fmt.bufPrint(&text, "{s}\n0x{x}", .{ last.write(&name), p.number }) catch unreachable, inside, .{});
    }
};

const Choice = struct {
    field: *flitz.Input,
    read: *flitz.Input,
    button: *flitz.Button,
    count: u32 = 0,

    fn changed(_: *flitz.Widget, data: ?*anyopaque) void {
        const c: *Choice = @ptrCast(@alignCast(data.?));
        c.update() catch |err| app.fail(err);
    }

    fn update(c: *Choice) !void {
        c.button.widget.shortcuts.clearRetainingCapacity();
        const shortcut = Shortcut.parse(c.field.text()) orelse return c.read.setText("This is no key");
        var buffer: [64]u8 = undefined;
        try c.read.setText(shortcut.write(&buffer));
        try c.button.widget.addShortcut(shortcut);
    }

    fn pressed(w: *flitz.Widget, data: ?*anyopaque) void {
        const c: *Choice = @ptrCast(@alignCast(data.?));
        c.count += 1;
        var buffer: [40]u8 = undefined;
        w.copyLabel(std.fmt.bufPrint(&buffer, "Pressed {d} times", .{c.count}) catch unreachable) catch |err| app.fail(err);
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "keys");
    defer window.destroy();
    const g = &window.group;
    const pad: *Pad = try .create(g);
    var choice: Choice = .{
        .field = try .create(g, .{}, "&Shortcut:"),
        .read = try .createOutput(g, .{}, "Read as:"),
        .button = try .create(g, .{}, "Pressed 0 times"),
    };
    try choice.field.setText("ctrl-shift-pgup");
    choice.field.widget.when = .{ .changed = true };
    choice.field.widget.setCallback(Choice.changed, &choice);
    choice.button.widget.setCallback(Choice.pressed, &choice);
    try choice.update();
    try g.setLayout(column(&.{
        grow(pad),
        fixed(choice.field),
        fixed(choice.read),
        fixed(row(&.{ fixed(choice.button), grow(space) })),
    }), .{});
    try common.run(window);
}
