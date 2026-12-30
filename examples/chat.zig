// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Neighbors who write to each other. Type something and press enter. Older messages come when you scroll to the first one.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const ChatView = flitz.ChatView;

const kim: flitz.Color = .rgb(0x9a, 0x3b, 0x00);
const robin: flitz.Color = .rgb(0x00, 0x6b, 0x54);
const talk = [_]ChatView.Message{
    .{ .text = "Monday", .kind = .notice },
    .{ .text = "Has anybody seen a gray cat? Ours did not come home last night.", .author = "Kim", .color = kim, .note = "18:02" },
    .{ .text = "There was one on the roof of the garage this morning.", .kind = .own, .note = "18:05, read" },
    .{ .text = "Tuesday", .kind = .notice },
    .{ .text = "He is back! He was in the cellar of the R&D building all the time.", .author = "Kim", .color = kim, .note = "8:40" },
    .{ .text = "And very hungry.", .author = "Kim", .color = kim, .note = "8:41" },
    .{ .text = "Good to hear that.", .author = "Robin", .color = robin, .note = "8:55" },
    .{ .text = "By the way, who has the long ladder? I would like to cut the hedge on Saturday, if it does not rain.", .author = "Robin", .color = robin, .note = "8:56" },
    .{ .text = "I have it. You can get it any time after five.", .kind = .own, .note = "9:10, read" },
};
const answers = [_][]const u8{ "Yes.", "I think so, too.", "Not on Sunday, please.", "Let me see first if there is something in the cellar that we could use for that. I am at home at six." };

var gpa: std.mem.Allocator = undefined;
/// For what was typed.
var texts: std.heap.ArenaAllocator = undefined;
var messages: std.ArrayList(ChatView.Message) = .empty;
var older: usize = 0;
var answered: usize = 0;
var chat: *ChatView = undefined;
var input: *flitz.Input = undefined;
var status: *flitz.StatusBar = undefined;

fn count(_: *anyopaque) usize {
    return messages.items.len;
}
fn message(_: *anyopaque, i: usize) error{OutOfMemory}!ChatView.Message {
    return messages.items[i];
}

fn send(_: *flitz.Widget, _: ?*anyopaque) void {
    sendText() catch |err| flitz.app.fail(err);
}
fn sendText() !void {
    const text = std.mem.trim(u8, input.text(), " ");
    if (text.len == 0) return;
    try messages.append(gpa, .{ .text = try texts.allocator().dupe(u8, text), .kind = .own, .note = "now" });
    try chat.added();
    try input.setText("");
    try flitz.app.addTimeout(1.5, .{ .function = answer });
}

fn answer(_: ?*anyopaque) void {
    addAnswer() catch |err| flitz.app.fail(err);
}
fn addAnswer() !void {
    // The last own one was read.
    var i = messages.items.len;
    while (0 < i) {
        i -= 1;
        if (messages.items[i].kind != .own) continue;
        messages.items[i].note = "now, read";
        chat.messageChanged(i);
        break;
    }
    const who = answered % 3 == 0;
    try messages.append(gpa, .{ .text = answers[answered % answers.len], .author = if (who) "Kim" else "Robin", .color = if (who) kim else robin, .note = "now" });
    answered += 1;
    try chat.added();
}

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    if (chat.reason == .at_start and older < 5) {
        older += 1;
        try messages.insertSlice(gpa, 0, &talk);
        try chat.addedBefore(talk.len);
    }
    const start, const end = chat.selected();
    try status.set(.left, "{d} selected", .{end - start});
    try status.set(.right, "{d} messages", .{messages.items.len});
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    gpa = process.gpa;
    texts = .init(gpa);
    defer texts.deinit();
    defer messages.deinit(gpa);
    try messages.appendSlice(gpa, &talk);

    const window: *flitz.Window = try .create(0, 0, "chat");
    defer window.destroy();
    const g = &window.group;
    chat = try .create(g, .{}, "");
    // In characters and lines of its font.
    chat.wanted_columns = 58;
    chat.wanted_rows = 25;
    try chat.setSource(.{ .context = @ptrCast(&messages), .vtable = &.{ .count = count, .message = message } });
    chat.group.widget.setCallback(changed, null);
    input = try .create(g, .{}, "&Message:");
    input.widget.when = .{ .enter_key = true };
    input.widget.setCallback(send, null);
    const button: *flitz.Button = try .create(g, .{}, "&Send");
    button.widget.setCallback(send, null);
    status = try .create(g, .{});
    try g.setLayout(column(&.{
        grow(chat),
        fixed(row(&.{ grow(input), fixed(button) })),
        fixed(status),
    }), .{});
    chat.select(6, 7);
    chat.showEnd();
    try show();
    _ = input.widget.takeFocus();
    try common.run(window);
}
