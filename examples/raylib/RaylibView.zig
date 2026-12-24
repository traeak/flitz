// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A widget in which raylib draws. Raylib is built for its "memory" platform, so it opens no window and needs no
//! graphics card, and the picture goes right into a Surface. That works with every backend of flitz.
//!
//! Raylib has only one state for the whole program, so there can only be one of these at a time. Its functions for the
//! mouse, the keyboard and the time between frames do not work here: use "handle" and app.now() instead. Do not call
//! BeginDrawing() or EndDrawing(): the last one reads from the terminal on this platform.

const std = @import("std");
const flitz = @import("flitz");
const rl = @import("raylib");
const app = flitz.app;
const Widget = flitz.Widget;
const RaylibView = @This();

pub const Program = struct {
    context: *anyopaque,
    /// Draws all of it, with this many pixels. The scale is how many of them are in a unit of flitz.
    draw: *const fn (*anyopaque, width: i32, height: i32, scale: f32) void,
    /// True if the event was used. app.current has the place of the mouse, in units.
    handle: ?*const fn (*anyopaque, *RaylibView, flitz.Event) bool = null,
};

widget: Widget,
program: Program,
natural: Widget.Size = .{ .w = 480, .h = 320 },
/// Draws again after so many seconds, as long as it can be seen.
every: ?f64 = null,
surface: flitz.Surface = .{},
target: ?rl.RenderTexture2D = null,
must_render: bool = true,

const vtable: Widget.VTable = .{ .draw = draw, .handle = handle, .measure = measure, .destroy = destroy };

pub fn create(parent: *flitz.Group, program: Program) app.Error!*RaylibView {
    std.debug.assert(!rl.isWindowReady());
    const v = try app.gpa.create(RaylibView);
    v.* = .{ .widget = .{ .vtable = &vtable, .rect = .{} }, .program = program };
    // The "window" is only some memory, and stays unused. It cannot change its size, but textures can be replaced.
    rl.setTraceLogLevel(.warning);
    rl.initWindow(16, 16, "");
    errdefer v.widget.destroy();
    if (!rl.isWindowReady()) return error.BackendFailed;
    try parent.add(&v.widget);
    return v;
}

fn from(w: *Widget) *RaylibView {
    return @alignCast(@fieldParentPtr("widget", w));
}

fn destroy(w: *Widget) void {
    const v = from(w);
    if (v.target) |t| rl.unloadRenderTexture(t);
    if (rl.isWindowReady()) rl.closeWindow();
    v.surface.deinit(app.gpa);
    w.deinit();
    app.gpa.destroy(v);
}

fn measure(w: *const Widget) Widget.Error!Widget.Size {
    const v: *const RaylibView = @alignCast(@fieldParentPtr("widget", w));
    return v.natural;
}

/// Lets the program draw again.
pub fn redraw(v: *RaylibView) void {
    v.must_render = true;
    v.widget.redraw();
}

fn handle(w: *Widget, e: flitz.Event) bool {
    const v = from(w);
    if (e == .timeout) {
        v.redraw();
        return true;
    }
    if (v.program.handle) |f| if (f(v.program.context, v, e)) return true;
    return Widget.handleDefault(w, e);
}

fn draw(w: *Widget, c: *flitz.Canvas) Widget.Error!void {
    const v = from(w);
    const pixels = c.transform(.sized(w.rect.w, w.rect.h));
    if (pixels.w <= 0 or pixels.h <= 0) return;
    const old = v.surface.bounds();
    if (v.must_render or old.w != pixels.w or old.h != pixels.h) {
        v.must_render = false;
        try v.render(pixels.w, pixels.h, c.surface.scale);
        if (v.every) |seconds| {
            w.removeTimeout();
            try w.addTimeout(seconds);
        }
    }
    c.drawSurface(&v.surface, 0, 0);
}

fn render(v: *RaylibView, width: i32, height: i32, scale: f32) Widget.Error!void {
    const has_size = if (v.target) |t| t.texture.width == width and t.texture.height == height else false;
    if (!has_size) {
        if (v.target) |t| rl.unloadRenderTexture(t);
        v.target = null;
        v.target = rl.loadRenderTexture(width, height) catch return error.OutOfMemory;
    }
    try v.surface.resize(app.gpa, @intCast(width), @intCast(height));
    v.surface.scale = scale;
    rl.beginTextureMode(v.target.?);
    v.program.draw(v.program.context, width, height, scale);
    rl.gl.rlDrawRenderBatchActive();
    // It writes blue, green, red and alpha, from the top. That is how a Surface has them, but without alpha.
    rl.gl.rlCopyFramebuffer(0, 0, width, height, @backingInt(rl.PixelFormat.uncompressed_r8g8b8a8), v.surface.pixels.ptr);
    rl.endTextureMode();
    for (v.surface.pixels) |*p| p.* = std.mem.littleToNative(u32, p.*) & 0xffffff;
}
