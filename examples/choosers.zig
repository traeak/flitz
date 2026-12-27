// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Windows that ask for something: messages, a color, a font and files.
//!   choosers files DIRECTORY, choosers color, choosers font and choosers message open one of
//!   them at once. The check button uses the dialogs of the system for files.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

var status: *flitz.Input = undefined;
var sample: *flitz.Widget = undefined;
var color: flitz.ColorChooser.Choice = .{ .color = .rgb(80, 140, 220), .alpha = 1 };

var font: flitz.FontChooser.Choice = .{ .font = .helvetica };

const pictures: []const flitz.FileChooser.Filter = &.{
    .{ .label = "Pictures", .pattern = "*.{png,jpg,jpeg,gif,bmp,pbm,pgm,ppm,xpm,xbm}" },
    .{ .label = "Zig", .pattern = "*.zig" },
};

fn say(comptime format: []const u8, args: anytype) !void {
    const text = try std.fmt.allocPrint(flitz.app.gpa, format, args);
    defer flitz.app.gpa.free(text);
    try status.setText(text);
}

fn askFiles(kind: flitz.FileChooser.Kind) !void {
    const result = try flitz.FileChooser.ask("Files", .{
        .kind = kind,
        .filters = pictures,
        .filter = pictures.len,
        .name = if (kind == .save) "untitled.txt" else "",
    }) orelse return say("canceled", .{});
    defer result.deinit();
    if (1 < result.paths.len) try say("{d} files, the first is {s}", .{ result.paths.len, result.path() }) else try say("{s}", .{result.path()});
}

/// Callbacks cannot return errors.
fn call(comptime function: fn () anyerror!void) fn (*flitz.Widget, ?*anyopaque) void {
    return struct {
        fn callback(_: *flitz.Widget, _: ?*anyopaque) void {
            function() catch |err| flitz.app.fail(if (err == error.OutOfMemory) error.OutOfMemory else error.BackendFailed);
        }
    }.callback;
}

fn systemChanged(w: *flitz.Widget, _: ?*anyopaque) void {
    flitz.FileChooser.use_system = w.flags.state;
}

fn open() !void {
    try askFiles(.open);
}
fn openMany() !void {
    try askFiles(.open_many);
}
fn save() !void {
    try askFiles(.save);
}
fn directory() !void {
    try askFiles(.directory);
}
fn pickColor() !void {
    color = try flitz.ColorChooser.ask("Color", color, .{ .alpha = true, .none = true }) orelse return say("canceled", .{});
    try sample.setStyle(.color, color.color orelse .gray75);
    if (color.color) |c| try say("#{x:0>6}, alpha {d:.2}", .{ c.pixel(), color.alpha }) else try say("no color", .{});
}
fn pickFont() !void {
    font = try flitz.FontChooser.ask("Font", font) orelse return say("canceled", .{});
    try status.widget.setStyle(.text_font, font.font);
    const name = try flitz.app.fonts.nameOf(flitz.app.gpa, font.font);
    defer flitz.app.gpa.free(name);
    try say("{s}, {d}", .{ name, font.size });
}
fn message() !void {
    if (try flitz.dialog.ask("Do you want to see an alert?", .{})) try flitz.dialog.alert("This is one. It may have several lines, and those that are too long are wrapped.", .{});
}
fn input() !void {
    const text = try flitz.dialog.input("What is your name?", "Nobody") orelse return say("canceled", .{});
    defer flitz.app.gpa.free(text);
    try say("Hello {s}", .{text});
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "choosers");
    defer window.destroy();
    const g = &window.group;
    const args = try process.minimal.args.toSlice(process.arena.allocator());

    // Remembers favorites. A picture should not depend on them.
    var prefs: ?flitz.Preferences = if (common.isPicture()) null else flitz.Preferences.openUser(process.gpa, process.io, "example.org", "choosers") catch null;
    defer if (prefs) |*p| p.deinit();
    if (prefs) |*p| flitz.FileChooser.favorites = p;

    var picker: flitz.ColorChooser.Picker = undefined;
    var font_picker: flitz.FontChooser.Picker = undefined;
    var box: flitz.dialog.Dialog = undefined;
    const first = if (1 < args.len) args[1] else "";
    if (std.mem.eql(u8, first, "files")) {
        const kind = if (3 < args.len) std.meta.stringToEnum(flitz.FileChooser.Kind, args[3]) orelse .open else .open;
        const f: *flitz.FileChooser = try .create(g, .{}, .{ .directory = if (2 < args.len) args[2] else null, .filters = pictures, .filter = pictures.len, .kind = kind });
        try g.setLayout(column(&.{grow(f)}), .{ .border = 0 });
        return common.run(window);
    }
    if (std.mem.eql(u8, first, "color")) {
        try picker.init("color", color, .{ .alpha = true, .none = true });
        defer picker.deinit();
        return common.run(picker.window);
    }
    if (std.mem.eql(u8, first, "font")) {
        try font_picker.init("font", font);
        defer font_picker.deinit();
        return common.run(font_picker.window);
    }
    if (std.mem.eql(u8, first, "message")) {
        flitz.dialog.title = "message";
        try box.init("The name of the file is longer than what the other program can read. Which name should it have there?", .{ .buttons = &.{ "&Shorten", "&Keep it", "&Cancel" }, .text = "a_long_name.txt" });
        defer box.deinit();
        return common.run(box.window);
    }

    const labels = [_][]const u8{ "&Open a file...", "Open &many...", "&Save as...", "&Directory...", "&Color...", "&Font...", "&Question...", "&Text..." };
    const callbacks = [_]*const fn (*flitz.Widget, ?*anyopaque) void{ call(open), call(openMany), call(save), call(directory), call(pickColor), call(pickFont), call(message), call(input) };
    var cells: [labels.len]flitz.layout.Cell = undefined;
    for (labels, callbacks, &cells) |label, callback, *cell| {
        const b: *flitz.Button = try .create(g, .{}, label);
        b.widget.setCallback(callback, null);
        cell.* = fixed(b);
    }
    const system: *flitz.Button = try .createCheck(g, .{}, "Files with the dialog of the s&ystem");
    system.widget.setCallback(systemChanged, null);
    sample = try .create(g, .{}, "");
    // As high as a line of the text beside it, and three times as wide.
    const line = (try common.textRoom(sample, "", 1)).h;
    sample.wanted = .{ .w = 3 * line, .h = line };
    try sample.setStyle(.color, color.color.?);
    status = try .createOutput(g, .{}, "Answer:");
    status.columns = 40;
    try g.setLayout(column(&.{ grow(column(&cells)), fixed(system), fixed(row(&.{ grow(status), fixed(sample) })) }), .{});
    try common.run(window);
}
