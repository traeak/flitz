// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Many settings, in sections that can be closed.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

/// Shows as much as possible of what was opened.
fn toggled(w: *flitz.Widget, data: ?*anyopaque) void {
    const scroll: *flitz.ScrollGroup = @ptrCast(@alignCast(data.?));
    scroll.reveal(w) catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "sections");
    defer window.destroy();
    const scroll: *flitz.ScrollGroup = try .create(&window.group, .{}, "");
    // The sections are as wide as there is room.
    scroll.area.horizontal = .never;
    // Twenty lines can be seen at once.
    scroll.group.widget.wanted.h = (try common.textRoom(&scroll.group.widget, "", 20)).h;
    const g = scroll.content;

    const person: *flitz.SectionGroup = try .create(g, .{}, "&Person");
    const name: *flitz.Input = try .create(person.inside, .{}, "Name:");
    const mail: *flitz.Input = try .create(person.inside, .{}, "Mail:");
    try person.inside.setLayout(column(&.{ fixed(name), fixed(mail) }), .{});

    const sound: *flitz.SectionGroup = try .create(g, .{}, "&Sound");
    const volume: *flitz.ValueSlider = try .create(.horizontal, sound.inside, .{}, "Volume:");
    const quiet: *flitz.TimeInput = try .create(sound.inside, .{}, "Quiet from:");
    try quiet.setValue(.init(22, 0, 0));
    const beeps: *flitz.Button = try .createCheck(sound.inside, .{}, "&Beep after mistakes");
    // One in another.
    const more: *flitz.SectionGroup = try .create(sound.inside, .{}, "&More");
    const left: *flitz.Button = try .createCheck(more.inside, .{}, "Only the &left speaker");
    try more.inside.setLayout(column(&.{fixed(left)}), .{});
    _ = more.setOpen(false);
    try sound.inside.setLayout(column(&.{ fixed(volume), fixed(row(&.{ fixed(quiet), grow(space) })), fixed(beeps), fixed(more) }), .{});

    const notes: *flitz.SectionGroup = try .create(g, .{}, "&Notes");
    const text: *flitz.TextDisplay = try .createEditor(notes.inside, .{}, "");
    text.rows = 5;
    text.columns = 30;
    try notes.inside.setLayout(column(&.{fixed(text)}), .{});
    _ = notes.setOpen(false);

    for ([_]*flitz.SectionGroup{ person, sound, more, notes }) |s| s.group.widget.setCallback(toggled, scroll);
    try g.setLayout(column(&.{ fixed(person), fixed(sound), fixed(notes), grow(space) }), .{});
    try window.group.setLayout(column(&.{grow(scroll)}), .{ .border = 0 });
    try common.run(window);
}
