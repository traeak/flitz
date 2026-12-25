// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Drag selected text to another field, or to another program. The panel takes files
//! from a file manager and text, the field for a file its name. The file in the preview
//! can be dragged out again.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

/// How a program makes a widget of its own that things can be dropped on.
const Target = struct {
    widget: flitz.Widget,
    preview: *flitz.FilePreview,

    const vtable: flitz.Widget.VTable = .{ .handle = handle, .measure = measure, .destroy = destroy };

    fn create(parent: *flitz.Group, preview: *flitz.FilePreview) !*Target {
        const t = try flitz.app.gpa.create(Target);
        t.* = .{ .widget = .{ .vtable = &vtable, .rect = .{}, .label = "Drop something here" }, .preview = preview };
        errdefer t.widget.destroy();
        t.widget.flags.align_wrap = true;
        try t.widget.setStyle(.box, &flitz.boxes.down.symbol);
        try parent.add(&t.widget);
        return t;
    }

    fn destroy(w: *flitz.Widget) void {
        w.deinit();
        flitz.app.gpa.destroy(@as(*Target, @fieldParentPtr("widget", w)));
    }

    fn measure(w: *const flitz.Widget) !flitz.Widget.Size {
        // For the names of a few files. Longer ones are divided.
        return w.withPadding(try common.textRoom(w, "Some name of a file.png", 6), w.style.get(.box));
    }

    fn handle(w: *flitz.Widget, e: flitz.Event) bool {
        const t: *Target = @fieldParentPtr("widget", w);
        switch (e) {
            .dnd_drag => t.show(true),
            .dnd_leave => t.show(false),
            .dnd_drop => {
                t.show(false);
                t.take(flitz.app.current.text, flitz.app.current.files) catch |err| flitz.app.fail(err);
            },
            else => return flitz.Widget.handleDefault(w, e),
        }
        return true;
    }

    fn show(t: *Target, is_over: bool) void {
        t.widget.setStyle(.color, if (is_over) .rgb(255, 245, 190) else .gray75) catch |err| flitz.app.fail(err);
        t.widget.redraw();
    }

    fn take(t: *Target, text: []const u8, files: []const []const u8) !void {
        var buffer: [80]u8 = undefined;
        if (0 < files.len) {
            try t.preview.setFile(files[0]);
            try t.widget.copyLabel(if (files.len == 1) std.fs.path.basename(files[0]) else std.fmt.bufPrint(&buffer, "{d} files", .{files.len}) catch unreachable);
        } else try t.widget.copyLabel(std.fmt.bufPrint(&buffer, "{d} characters", .{std.unicode.utf8CountCodepoints(text) catch text.len}) catch unreachable);
    }
};

fn pathChanged(w: *flitz.Widget, data: ?*anyopaque) void {
    const path: *flitz.FileInput = @alignCast(@fieldParentPtr("group", w.asGroup().?));
    const preview: *flitz.FilePreview = @ptrCast(@alignCast(data.?));
    preview.setFile(path.text()) catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "drop");
    defer window.destroy();
    const g = &window.group;
    const field: *flitz.Input = try .create(g, .{}, "Text:");
    try field.setText("Select a part of this and drag it");
    const path: *flitz.FileInput = try .create(g, .{}, "File:");
    const editor: *flitz.TextDisplay = try .createEditor(g, .{}, "");
    editor.columns = 46;
    editor.rows = 8;
    try editor.setText(
        \\Within a field the text moves, and with the
        \\ctrl key it is copied. Everywhere else it is
        \\always copied. The escape key ends it.
        \\
    );
    const preview: *flitz.FilePreview = try .create(g, .{});
    const target: *Target = try .create(g, preview);
    path.group.widget.when = .{ .changed = true };
    path.group.widget.setCallback(pathChanged, preview);
    try g.setLayout(column(&.{
        fixed(field),
        fixed(path),
        grow(row(&.{ grow(editor), fixed(column(&.{ fixed(target), grow(preview) })) })),
    }), .{ .border = 6, .spacing = 6 });
    try common.run(window);
}
