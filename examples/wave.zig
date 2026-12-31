// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows a sound recording:
//!   zig build run-wave -- FILE.wav
//! Drag to select a part, and hold ctrl and turn the wheel to zoom. "Play" only moves the marker, as flitz has no sound. Without a file it
//! has a made up melody.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const WaveView = flitz.WaveView;

const Recording = struct { data: []f32, channels: u8, rate: f64 };

/// Notes that fade, on both sides one after the other.
fn melody(gpa: std.mem.Allocator) !Recording {
    const rate = 22050;
    const notes = [_]f32{ 262, 330, 392, 523, 392, 330, 294, 349, 440, 587, 440, 349, 262, 262 };
    const each = rate / 2;
    const data = try gpa.alloc(f32, 2 * each * notes.len);
    for (0..each * notes.len) |i| {
        const n = i / each;
        const time = @as(f32, @floatFromInt(i % each)) / rate;
        const turns = time * notes[n];
        const loud = @min(1, time * 60) * @exp(-5 * time) * (0.45 + 0.4 * @abs(@sin(@as(f32, @floatFromInt(n)))));
        const value = loud * (@sin(turns * std.math.tau) + 0.4 * @sin(turns * 2 * std.math.tau) + 0.2 * @sin(turns * 3 * std.math.tau)) / 1.3;
        const right: f32 = if (n % 2 == 0) 0.45 else 1;
        data[2 * i] = value * (1.45 - right);
        data[2 * i + 1] = value * right;
    }
    return .{ .data = data, .channels = 2, .rate = rate };
}

/// With whole numbers of 16 bits, or numbers with a point of 32 bits, which most of these files have.
fn readWav(gpa: std.mem.Allocator, bytes: []const u8) !Recording {
    if (bytes.len < 12 or !std.mem.eql(u8, bytes[0..4], "RIFF") or !std.mem.eql(u8, bytes[8..12], "WAVE")) return error.NoWavFile;
    var out: Recording = .{ .data = &.{}, .channels = 0, .rate = 0 };
    var bits: u16 = 0;
    var at: usize = 12;
    while (at + 8 <= bytes.len) {
        const size: usize = std.mem.readInt(u32, bytes[at + 4 ..][0..4], .little);
        const part = bytes[at + 8 .. @min(bytes.len, at + 8 + size)];
        if (std.mem.eql(u8, bytes[at..][0..4], "fmt ") and 16 <= part.len) {
            out.channels = std.math.cast(u8, std.mem.readInt(u16, part[2..4], .little)) orelse return error.TooManyChannels;
            out.rate = @floatFromInt(std.mem.readInt(u32, part[4..8], .little));
            bits = std.mem.readInt(u16, part[14..16], .little);
        } else if (std.mem.eql(u8, bytes[at..][0..4], "data")) {
            if (out.channels == 0 or out.rate == 0) return error.NoWavFile;
            if (bits != 16 and bits != 32) return error.OtherSamples;
            const frame = @as(usize, bits / 8) * out.channels;
            out.data = try gpa.alloc(f32, part.len / frame * out.channels);
            for (out.data, 0..) |*to, i| to.* = if (bits == 16)
                @as(f32, @floatFromInt(std.mem.readInt(i16, part[2 * i ..][0..2], .little))) / 32768
            else
                @bitCast(std.mem.readInt(u32, part[4 * i ..][0..4], .little));
            return out;
        }
        at += 8 + size + size % 2;
    }
    return error.NoWavFile;
}

var wave: *WaveView = undefined;
var play: *flitz.Button = undefined;
var status: *flitz.Input = undefined;

fn changed(_: *flitz.Widget, _: ?*anyopaque) void {
    show() catch |err| flitz.app.fail(err);
}
fn show() !void {
    const rate = wave.source.?.rate;
    const r = wave.selected();
    var a: [48]u8 = undefined;
    var b: [48]u8 = undefined;
    var c: [48]u8 = undefined;
    var buffer: [200]u8 = undefined;
    const start = WaveView.write(&a, @as(f64, @floatFromInt(r.start)) / rate, 0.001);
    if (r.len() == 0) return status.setText(start);
    try status.setText(std.fmt.bufPrint(&buffer, "{s} to {s}, which is {s}", .{
        start,
        WaveView.write(&b, @as(f64, @floatFromInt(r.end)) / rate, 0.001),
        WaveView.write(&c, @as(f64, @floatFromInt(r.len())) / rate, 0.001),
    }) catch unreachable);
}

const tick: flitz.app.Callback = .{ .function = goOn };
const pause = 0.04;
/// The selected part, or all that comes after the place.
fn goOn(_: ?*anyopaque) void {
    const s = wave.source.?;
    const r = wave.selected();
    const end = if (r.len() == 0) s.count else r.end;
    const next = wave.marker.? + @as(usize, @intFromFloat(pause * s.rate));
    wave.setMarker(@min(next, end));
    wave.reveal(wave.marker.?) catch |err| return flitz.app.fail(err);
    if (end <= next) return stop();
    flitz.app.repeatTimeout(pause, tick) catch |err| flitz.app.fail(err);
}
fn stop() void {
    flitz.app.removeTimeout(tick);
    play.widget.setLabel("&Play");
}
fn playOrStop(_: *flitz.Widget, _: ?*anyopaque) void {
    if (flitz.app.hasTimeout(tick)) return stop();
    wave.setMarker(wave.selected().start);
    flitz.app.addTimeout(pause, tick) catch |err| return flitz.app.fail(err);
    play.widget.setLabel("Sto&p");
}
fn showAll(_: *flitz.Widget, _: ?*anyopaque) void {
    wave.showAll();
}
fn showSelected(_: *flitz.Widget, _: ?*anyopaque) void {
    const r = wave.selected();
    if (0 < r.len()) wave.show(r) catch |err| flitz.app.fail(err);
}

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    defer flitz.app.removeTimeout(tick);
    const arena = process.arena.allocator();
    const args = try process.minimal.args.toSlice(arena);
    const has_file = 1 < args.len and !std.mem.startsWith(u8, args[1], "--");
    const sound = if (has_file)
        try readWav(arena, try std.Io.Dir.cwd().readFileAlloc(process.io, args[1], arena, .limited(4 << 30)))
    else
        try melody(arena);
    var samples: WaveView.Samples = try .init(process.gpa, sound.data, sound.channels);
    defer samples.deinit(process.gpa);

    const window: *flitz.Window = try .create(0, 0, "wave");
    defer window.destroy();
    const g = &window.group;
    wave = try .create(g, .{}, "");
    wave.setSource(samples.source(sound.rate));
    wave.setMarker(0);
    wave.group.widget.setCallback(changed, null);
    // So many letters across. It knows its height itself.
    wave.group.widget.wanted.w = (try common.textRoom(&wave.group.widget, "000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000", 1)).w;
    play = try .create(g, .{}, "&Play");
    play.widget.setCallback(playOrStop, null);
    const all: *flitz.Button = try .create(g, .{}, "Show &all");
    all.widget.setCallback(showAll, null);
    const part: *flitz.Button = try .create(g, .{}, "Show &selected");
    part.widget.setCallback(showSelected, null);
    status = try .createOutput(g, .{}, "");
    try g.setLayout(column(&.{
        grow(wave),
        fixed(row(&.{ fixed(play), fixed(all), fixed(part), grow(status) })),
    }), .{ .border = 8 });
    const second: usize = @intFromFloat(sound.rate);
    wave.select(.{ .start = second, .end = 5 * second / 2 });
    try show();
    _ = wave.group.widget.takeFocus();
    try common.run(window);
}
