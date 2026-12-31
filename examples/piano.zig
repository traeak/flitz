// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A piano. Play it with the mouse, or with the keys of the computer, whose letters are on it. Page up and page down go to another octave.
//! There is no sound, as flitz has none: it tells which notes are held, and which chord that is.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const KeyboardView = flitz.KeyboardView;

const Chord = struct { name: []const u8, steps: []const u8 };
const chords = [_]Chord{
    .{ .name = "major", .steps = &.{ 0, 4, 7 } },
    .{ .name = "minor", .steps = &.{ 0, 3, 7 } },
    .{ .name = "diminished", .steps = &.{ 0, 3, 6 } },
    .{ .name = "augmented", .steps = &.{ 0, 4, 8 } },
    .{ .name = "seventh", .steps = &.{ 0, 4, 7, 10 } },
    .{ .name = "major seventh", .steps = &.{ 0, 4, 7, 11 } },
    .{ .name = "minor seventh", .steps = &.{ 0, 3, 7, 10 } },
};

var piano: *KeyboardView = undefined;
var status: *flitz.Input = undefined;
var play: *flitz.Button = undefined;

/// Its lowest note, and what it is. It does not matter in which octaves the others are.
fn chordOf(notes: []const KeyboardView.Note) ?struct { KeyboardView.Note, []const u8 } {
    for (notes) |root| for (chords) |chord| {
        var wanted: u12 = 0;
        for (chord.steps) |s| wanted |= @as(u12, 1) << @intCast((@as(u32, root) + s) % 12);
        var there: u12 = 0;
        for (notes) |n| there |= @as(u12, 1) << @intCast(n % 12);
        if (wanted == there) return .{ root, chord.name };
    };
    return null;
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    tell() catch |err| flitz.app.fail(err);
}
fn tell() !void {
    var held: [128]KeyboardView.Note = undefined;
    var count: usize = 0;
    var text: [300]u8 = undefined;
    var w: std.Io.Writer = .fixed(&text);
    var name: [8]u8 = undefined;
    for (0..128) |i| {
        const note: KeyboardView.Note = @intCast(i);
        if (!piano.isHeld(note) and piano.marks[note] == null) continue;
        held[count] = note;
        count += 1;
        w.print("{s}  ", .{KeyboardView.write(&name, note)}) catch break;
    }
    if (count == 1) w.print("{d:.1} Hz", .{KeyboardView.frequency(held[0])}) catch {};
    if (chordOf(held[0..count])) |chord| {
        const root = KeyboardView.write(&name, chord[0]);
        // Without the octave.
        w.print("= {s} {s}", .{ root[0 .. root.len - 1], chord[1] }) catch {};
    }
    try status.setText(if (count == 0) "Play something" else w.buffered());
}

// A tune that the program plays

const tune = [_][3]KeyboardView.Note{ .{ 60, 64, 67 }, .{ 57, 60, 64 }, .{ 53, 57, 60 }, .{ 55, 59, 62 }, .{ 60, 64, 67 } };
var at: usize = 0;
const step: flitz.app.Callback = .{ .function = goOn };
fn goOn(_: ?*anyopaque) void {
    piano.clearMarks();
    at += 1;
    if (tune.len <= at) return finish();
    showChord() catch |err| return flitz.app.fail(err);
    flitz.app.repeatTimeout(0.8, step) catch |err| flitz.app.fail(err);
}
fn showChord() !void {
    for (tune[at]) |note| piano.setMark(note, .rgb(230, 140, 40));
    try tell();
}
fn finish() void {
    flitz.app.removeTimeout(step);
    piano.clearMarks();
    play.widget.setLabel("&Show a tune");
    tell() catch |err| flitz.app.fail(err);
}
fn playOrStop(_: *flitz.Widget, _: ?*anyopaque) void {
    if (flitz.app.hasTimeout(step)) return finish();
    at = 0;
    play.widget.setLabel("&Stop");
    piano.clearMarks();
    showChord() catch |err| return flitz.app.fail(err);
    flitz.app.addTimeout(0.8, step) catch |err| flitz.app.fail(err);
    _ = piano.widget.takeFocus();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer flitz.app.removeTimeout(step);
    const window: *flitz.Window = try .create(0, 0, "piano");
    defer window.destroy();
    const g = &window.group;
    piano = try .create(g, .{}, "");
    piano.names = .white;
    piano.shows_letters = true;
    piano.widget.setCallback(changed, null);
    play = try .create(g, .{}, "&Show a tune");
    play.widget.setCallback(playOrStop, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        grow(piano),
        fixed(row(&.{ fixed(play), grow(status) })),
    }), .{ .border = 8 });
    if (common.isPicture()) for (tune[0]) |note| piano.setMark(note, .rgb(230, 140, 40));
    try tell();
    _ = piano.widget.takeFocus();
    try common.run(window);
}
