// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A scene that raylib draws, among widgets of flitz. Drag it with the mouse to look from elsewhere, and turn the wheel
//! to come closer.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common");
const rl = @import("raylib");
const RaylibView = @import("RaylibView.zig");
const app = flitz.app;
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;

const Scene = struct {
    view: *RaylibView = undefined,
    spins: *flitz.Button = undefined,
    count: *flitz.Slider = undefined,
    /// To the side and up.
    turned: [2]f32 = .{ 0.7, 0.45 },
    distance: f32 = 11,
    time: f32 = 0,
    last: ?i96 = null,
    held: ?[2]i32 = null,

    fn from(context: *anyopaque) *Scene {
        return @ptrCast(@alignCast(context));
    }

    fn draw(context: *anyopaque, _: i32, height: i32, scale: f32) void {
        const s = from(context);
        const now = app.now();
        if (s.view.every != null) {
            // Not a jump, if it could not be seen for a while.
            if (s.last) |last| s.time += @as(f32, @floatFromInt(@min(now - last, std.time.ns_per_s / 10))) / std.time.ns_per_s;
            s.last = now;
        } else s.last = null;

        rl.clearBackground(.init(226, 232, 240, 255));
        const level = @cos(s.turned[1]) * s.distance;
        rl.beginMode3D(.{
            .position = .{ .x = @sin(s.turned[0]) * level, .y = @sin(s.turned[1]) * s.distance, .z = @cos(s.turned[0]) * level },
            .target = .{ .x = 0, .y = 1, .z = 0 },
            .up = .{ .x = 0, .y = 1, .z = 0 },
            .fovy = 45,
            .projection = .perspective,
        });
        rl.drawGrid(10, 1);
        const n: usize = @intFromFloat(s.count.number.value);
        for (0..n) |i| {
            const part = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(n));
            const angle = std.math.tau * part + 0.6 * s.time;
            const at: rl.Vector3 = .{ .x = 3 * @cos(angle), .y = 1 + 0.6 * @sin(2 * s.time + 2 * std.math.tau * part), .z = 3 * @sin(angle) };
            rl.drawCube(at, 0.9, 0.9, 0.9, rl.colorFromHSV(360 * part, 0.65, 0.9));
            rl.drawCubeWires(at, 0.9, 0.9, 0.9, .init(40, 50, 70, 255));
        }
        rl.drawSphere(.{ .x = 0, .y = 1, .z = 0 }, 1, .init(250, 205, 90, 255));
        rl.endMode3D();
        const size: i32 = @intFromFloat(10 * scale);
        rl.drawText("raylib", size, height - 3 * size, 2 * size, .init(70, 80, 100, 255));
    }

    fn handle(context: *anyopaque, view: *RaylibView, e: flitz.Event) bool {
        const s = from(context);
        const at: [2]i32 = .{ app.current.x, app.current.y };
        switch (e) {
            .push => s.held = at,
            .drag => {
                const old = s.held orelse return false;
                s.held = at;
                s.turned[0] = @mod(s.turned[0] - 0.01 * @as(f32, @floatFromInt(at[0] - old[0])), std.math.tau);
                s.turned[1] = std.math.clamp(s.turned[1] + 0.01 * @as(f32, @floatFromInt(at[1] - old[1])), 0.05, 1.5);
                view.redraw();
            },
            // Not if another button is still down.
            .release => if (!view.widget.isPushed()) {
                s.held = null;
            },
            .mouse_wheel => {
                s.distance = std.math.clamp(s.distance * @exp(0.1 * @as(f32, @floatCast(app.current.dy))), 5, 25);
                view.redraw();
            },
            else => return false,
        }
        return true;
    }

    fn changed(_: *flitz.Widget, data: ?*anyopaque) void {
        const s = from(data.?);
        s.view.every = if (s.spins.widget.flags.state) 1.0 / 60.0 else null;
        s.view.redraw();
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "raylib");
    defer window.destroy();
    var scene: Scene = .{};
    scene.view = try .create(&window.group, .{ .context = &scene, .draw = Scene.draw, .handle = Scene.handle });
    scene.spins = try .createCheck(&window.group, .{}, "&Move");
    scene.spins.widget.setCallback(Scene.changed, &scene);
    scene.count = try .create(.horizontal, &window.group, .{}, "");
    scene.count.setRange(1, 24, 1);
    scene.count.setValue(9);
    scene.count.widget.tooltip = "How many cubes";
    scene.count.widget.setCallback(Scene.changed, &scene);
    // A picture for a file should always be the same.
    if (!common.isPicture()) _ = scene.spins.widget.setState(true);
    Scene.changed(&scene.spins.widget, &scene);
    try window.group.setLayout(column(&.{ grow(scene.view), fixed(row(&.{ fixed(scene.spins), grow(scene.count) })) }), .{});
    try common.run(window);
}
