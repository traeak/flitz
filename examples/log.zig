// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Messages of a program that does not exist. New ones come all the time, and stay in view until somebody scrolls up. With the
//! name of a file it shows the lines of that instead:
//!   zig build run-log -- FILE

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const Message = struct { text: []const u8, kind: enum { info, warning, failure } = .info };
const messages = [_]Message{
    .{ .text = "GET 200\t/index.html, 5120 bytes" },
    .{ .text = "GET 200\t/pictures/tree.png, 48211 bytes" },
    .{ .text = "GET 404\t/old.html", .kind = .warning },
    .{ .text = "Connected to the database" },
    .{ .text = "POST 201\t/orders, 312 bytes" },
    .{ .text = "The disk is nearly full", .kind = .warning },
    .{ .text = "GET 304\t/style.css" },
    .{ .text = "Could not send the mail: the server does not answer", .kind = .failure },
};

var log: *flitz.LogView = undefined;
var needle: *flitz.Input = undefined;
var status: *flitz.Label = undefined;
var running: *flitz.Button = undefined;
var added: usize = 0;

/// The lines of a file, which are not copied.
var starts: []const usize = &.{};
var bytes: []const u8 = &.{};
fn count(_: *anyopaque) usize {
    return starts.len;
}
fn line(_: *anyopaque, i: usize) error{OutOfMemory}!flitz.LogView.Line {
    const end = if (i + 1 < starts.len) starts[i + 1] else bytes.len;
    return .{ .text = std.mem.trimEnd(u8, bytes[starts[i]..end], "\r\n") };
}

fn addMessage() !void {
    const m = messages[added * 5 % messages.len];
    var buffer: [200]u8 = undefined;
    const seconds = added * 7 / 3;
    try log.addLine(.{
        .text = try std.fmt.bufPrint(&buffer, "12:{d:0>2}:{d:0>2}  {s}", .{ seconds / 60 % 60, seconds % 60, m.text }),
        .color = switch (m.kind) {
            .info => null,
            .warning => .rgb(0x8a, 0x56, 0x00),
            .failure => .rgb(0xb0, 0x10, 0x10),
        },
        .background = if (m.kind == .failure) .rgb(0xff, 0xe6, 0xe2) else null,
    });
    added += 1;
}

fn tick(_: ?*anyopaque) void {
    again() catch |err| std.debug.print("{t}\n", .{err});
}
fn again() !void {
    if (running.value()) {
        try addMessage();
        try showStatus();
    }
    try flitz.app.repeatTimeout(0.4, .{ .function = tick });
}

fn showStatus() !void {
    const start, const end = log.selected();
    var buffer: [100]u8 = undefined;
    try status.widget.copyLabel(std.fmt.bufPrint(&buffer, "{d} lines, {d} selected", .{ log.count, end - start }) catch unreachable);
}
fn selected(_: *flitz.Widget, _: ?*anyopaque) void {
    showStatus() catch |err| flitz.app.fail(err);
}
fn clear(_: *flitz.Widget, _: ?*anyopaque) void {
    log.clear();
    showStatus() catch |err| flitz.app.fail(err);
}

/// The one before what is selected, as the newest are at the end. After the first one it begins at the end again.
fn find(_: *flitz.Widget, _: ?*anyopaque) void {
    findLine() catch |err| flitz.app.fail(err);
}
fn findLine() !void {
    const all = log.count;
    const start, const end = log.selected();
    const from = if (start < end and 0 < start) start - 1 else all;
    const found = try log.find(needle.text(), from, .backward) orelse try log.find(needle.text(), all, .backward) orelse return;
    log.select(found, found + 1);
    try showStatus();
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const arena = process.arena.allocator();
    const args = try process.minimal.args.toSlice(arena);

    const window: *flitz.Window = try .create(0, 0, "log");
    defer window.destroy();
    const g = &window.group;
    log = try .create(g, .{}, "");
    log.group.widget.setCallback(selected, null);
    // It is measured in characters of its font.
    log.wanted_columns = 72;
    log.wanted_rows = 14;
    needle = try .create(g, .{}, "&Text:");
    needle.widget.when = .{ .enter_key = true, .not_changed = true };
    needle.widget.setCallback(find, null);
    const next: *flitz.Button = try .create(g, .{}, "&Find");
    next.widget.setCallback(find, null);
    running = try .createCheck(g, .{}, "&New messages");
    const empty: *flitz.Button = try .create(g, .{}, "&Clear");
    empty.widget.setCallback(clear, null);
    status = try .create(g, "", &log.group.widget);
    status.widget.wanted.w = (try common.textRoom(&status.widget, "888888888 lines, 888888888 selected", 1)).w;

    if (1 < args.len and !std.mem.startsWith(u8, args[1], "--")) {
        bytes = try std.Io.Dir.cwd().readFileAlloc(process.io, args[1], arena, .limited(1 << 30));
        var list: std.ArrayList(usize) = .empty;
        var at: usize = 0;
        while (at < bytes.len) {
            try list.append(arena, at);
            at = if (std.mem.indexOfScalarPos(u8, bytes, at, '\n')) |end| end + 1 else bytes.len;
        }
        starts = list.items;
        log.setSource(.{ .context = @ptrCast(&starts), .vtable = &.{ .count = count, .line = line } });
        running.widget.deactivate();
        empty.widget.deactivate();
    } else {
        for (0..40) |_| try addMessage();
        _ = running.widget.setState(true);
        if (!common.isPicture()) try flitz.app.addTimeout(0.4, .{ .function = tick });
    }
    try showStatus();
    try g.setLayout(column(&.{
        grow(log),
        fixed(row(&.{ grow(needle), fixed(next), fixed(running), fixed(empty) })),
        fixed(status),
    }), .{ .border = 8 });
    _ = log.group.widget.takeFocus();
    try common.run(window);
}
