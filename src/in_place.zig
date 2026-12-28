// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A text field that opens over a part of a widget, for changing a name there, as in Table and IconView. The widget has a `group`, an
//! `editor`, which is null until the first use, and an optional that says what is being changed. It sets the latter itself, and also
//! places the field, as only it knows where that is.

const app = @import("app.zig");
const Event = @import("event.zig").Event;
const Canvas = @import("Canvas.zig");
const Group = @import("Group.zig");
const Input = @import("Input.zig");
const Style = @import("Style.zig");
const Widget = @import("Widget.zig");
const fields = @import("fields.zig");
const Rectangle = @import("geometry.zig").Rectangle;

const Error = Widget.Error;

/// The functions that T has for it.
pub fn Functions(comptime T: type) type {
    return struct {
        /// Gives the new text to the source. False if that does not take it. The text is gone afterwards.
        give: fn (t: *T, text: []const u8) Error!bool,
        /// For keys that do more there, before all others. True if it was one of them.
        key: ?fn (t: *T) Error!bool = null,
    };
}

/// `what` is the name of the optional.
pub fn Of(comptime T: type, comptime what: []const u8, comptime functions: Functions(T)) type {
    return struct {
        /// The field, which is not seen yet.
        pub fn make(t: *T, style: *const Style) Error!*Input {
            if (t.editor) |i| return i;
            const i: *Input = try .create(&t.group, .{}, "");
            i.widget.vtable = &vtable;
            i.widget.style = style;
            i.widget.flags.tab_to_focus = false;
            i.widget.setCallback(left, t);
            i.widget.flags.invisible = true;
            t.editor = i;
            return i;
        }

        /// Gives it the focus, also when the window has got the keyboard back. Does nothing if nothing is being changed.
        pub fn focus(t: *T) void {
            if (@field(t, what) == null) return;
            const w = &t.editor.?.widget;
            if (w.takeFocus()) app.setPendingCallback(w);
        }

        /// Closes it, after giving a changed text to the source if it is to be kept. False if the source did not take it; then it
        /// stays open. True if nothing was being changed.
        pub fn stop(t: *T, keep: bool) Error!bool {
            if (@field(t, what) == null) return true;
            const i = t.editor.?;
            if (keep and i.widget.flags.changed) {
                _ = app.cancelPendingCallback(&i.widget);
                const text = try app.gpa.dupe(u8, i.text());
                defer app.gpa.free(text);
                if (!try functions.give(t, text)) {
                    if (@field(t, what) == null) return true;
                    fields.selectAll(i);
                    if (i.widget.isFocused()) app.setPendingCallback(&i.widget);
                    return false;
                }
            }
            close(t);
            return true;
        }

        /// The user does something else. What the source does not take is lost.
        pub fn leave(t: *T) Error!void {
            if (!try stop(t, true)) close(t);
        }

        /// What was typed is lost.
        pub fn close(t: *T) void {
            if (@field(t, what) == null) return;
            @field(t, what) = null;
            const w = &t.editor.?.widget;
            _ = app.cancelPendingCallback(w);
            if (app.focus() == w) app.setFocus(&t.group.widget);
            w.hide();
            t.group.widget.redraw();
        }

        /// If the mouse is over it, in the part of the widget where it is seen.
        pub fn atMouse(t: *const T, view: Rectangle) ?*Widget {
            if (@field(t, what) == null or !Widget.eventInside(view)) return null;
            const w = &t.editor.?.widget;
            return if (Widget.eventInside(w.rect)) w else null;
        }

        /// The focus has gone somewhere else.
        fn left(_: *Widget, data: ?*anyopaque) void {
            const t: *T = @ptrCast(@alignCast(data.?));
            // The user has gone to another program, and may come back.
            if (app.focus() == null) return;
            leave(t) catch |err| app.fail(err);
        }

        const vtable: Widget.VTable = v: {
            var v = Input.vtable;
            v.handle = handle;
            break :v v;
        };

        fn handle(w: *Widget, e: Event) bool {
            if (e == .key) if (handleKey(@alignCast(@fieldParentPtr("group", w.parent.?))) catch |err| {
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
        fn handleKey(t: *T) Error!bool {
            if (@field(t, what) == null) return false;
            if (functions.key) |key| if (try key(t)) return true;
            const m = app.current.modifiers;
            if (m.ctrl or m.alt or m.meta) return false;
            switch (app.current.key) {
                .escape => close(t),
                .enter, .keypad_enter => _ = try stop(t, true),
                else => return false,
            }
            return true;
        }
    };
}

/// How wide it should be for its text, with some room for typing.
pub fn widthFor(i: *const Input) Error!i32 {
    const style = i.widget.style;
    return (try i.widget.measure()).h + @as(i32, @intFromFloat(@ceil(try app.fonts.width(style.get(.text_font), style.get(.text_size), i.text()))));
}

/// Moves it, while the widget has its layout.
pub fn place(i: *Input, r: Rectangle) void {
    const w = &i.widget;
    if (r.eql(w.rect)) return;
    w.rect = r;
    w.layout_damage.contents = true;
}

/// Over what the widget has drawn, if there is one. With `all` that was drawn again.
pub fn draw(editor: ?*Input, c: *Canvas, view: Rectangle, all: bool) Error!void {
    const i = editor orelse return;
    try c.pushClip(view);
    defer c.popClip();
    try fields.drawChild(&i.widget, c, all);
}
