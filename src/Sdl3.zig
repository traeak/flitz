// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Shows windows with SDL 3, for Windows, macOS, Wayland and others. Use it with
//! zig build -Dbackend=sdl3. Windows are drawn in memory as with any backend,
//! so this needs neither SDL's renderer nor a GPU, except for a GpuView.

const std = @import("std");
const app = @import("app.zig");
const event = @import("event.zig");
const platform = @import("platform.zig");
const FileChooser = @import("FileChooser.zig");
const Portal = @import("Portal.zig");
const GpuView = @import("GpuView.zig");
const Rectangle = @import("geometry.zig").Rectangle;
const Monitor = @import("Monitor.zig");
const Surface = @import("Surface.zig");
const Window = @import("Window.zig");
const Sdl3 = @This();

const Error = platform.Error;

gpa: std.mem.Allocator,
shown: std.ArrayList(Shown) = .empty,
/// The type of the event that wake() sends.
wake_type: u32,
/// One is in the queue already.
woken: std.atomic.Value(bool) = .init(false),
/// A menu is open.
grabbed: bool = false,
/// The mouse buttons at the last look, while a menu is open.
buttons: u32 = 0,
/// Programs do not know where their windows are.
is_wayland: bool,
/// The keys that are down, by scancode.
held: std.StaticBitSet(512) = .empty,
/// Made when they are first needed.
cursors: std.EnumArray(platform.Cursor.Kind, ?*sdl.Cursor) = .initFill(null),
/// Made from the last picture.
picture_cursor: ?*sdl.Cursor = null,
/// What another program drops, until all of it is there.
dropped_files: std.ArrayList([]const u8) = .empty,
dropped_text: std.ArrayList(u8) = .empty,
pens: Pens = .{},
/// While the user is asked for files, by SDL or by the desktop.
question: ?*Question = null,
portal: ?*Portal = null,
/// Opened for the first GpuView.
gpu_device: ?*anyopaque = null,
/// When SDL last said that all keys were released, in nanoseconds.
reset_time: u64 = 0,
/// SDL is looking for events right now, and nothing of flitz is running.
is_looking: bool = false,
/// In watch(), when the user may hold the window.
is_dragging: bool = false,
/// On a Mac, the window that brings the program to the front when it starts, and how often that is still tried.
first_window: ?sdl.WindowId = null,
raises_left: u8 = 20,

const NormalSize = struct {
    w: i32,
    h: i32,
    /// Of the units.
    scale: f32,
    /// How much of the width of the monitor it had.
    share: f32 = 0,
};

const Shown = struct {
    id: sdl.WindowId,
    sdl_window: *sdl.Window,
    window: *Window,
    kind: platform.Kind,
    /// Zero if none.
    parent: sdl.WindowId,
    /// Relative to the screen, as the toolkit knows it.
    rect: Rectangle,
    visible: bool = false,
    is_shaped: bool = false,
    limits: platform.SizeLimits = .{},
    /// Of the units that the size of rect is in. Zero if not known yet.
    scale: f32 = 0,
    /// It has come to a monitor with another scale, but keeps the old one until the user lets go of it.
    is_held: bool = false,
    /// The size it had when it was last neither maximized nor something else.
    normal: ?NormalSize = null,
    /// Freed with the window.
    mask: platform.Mask = .{ .width = 0, .height = 0, .pixels = &.{} },
};

pub fn create(gpa: std.mem.Allocator) app.InitError!platform.Backend {
    const b = try gpa.create(Sdl3);
    errdefer gpa.destroy(b);
    // These do not override what the user sets in the environment.
    for ([_][2][*:0]const u8{
        // Ctrl+C in the terminal ends the program as usual.
        .{ "SDL_NO_SIGNAL_HANDLERS", "1" },
        .{ "SDL_APP_ID", app.class },
        // app.run() decides about that.
        .{ "SDL_QUIT_ON_LAST_WINDOW_CLOSE", "0" },
        // The click that activates a window also counts.
        .{ "SDL_MOUSE_FOCUS_CLICKTHROUGH", "1" },
        .{ "SDL_VIDEO_ALLOW_SCREENSAVER", "1" },
        // Or else the system may show it, too.
        .{ "SDL_IME_IMPLEMENTED_UI", "composition" },
        // On X11 only. With it SDL 3.4 sometimes reports each click twice, and
        // menus do not notice clicks elsewhere.
        .{ "SDL_VIDEO_X11_XINPUT2", "0" },
    }) |hint| _ = sdl.SDL_SetHint(hint[0], hint[1]);
    sdl.SDL_SetMainReady();
    if (!sdl.SDL_InitSubSystem(sdl.INIT_VIDEO)) return error.NoDisplay;
    errdefer sdl.SDL_QuitSubSystem(sdl.INIT_VIDEO);
    const wake_type = sdl.SDL_RegisterEvents(1);
    if (wake_type == 0) return error.BackendFailed;
    const driver = sdl.SDL_GetCurrentVideoDriver();
    b.* = .{
        .gpa = gpa,
        .wake_type = wake_type,
        .is_wayland = if (driver) |name| std.mem.orderZ(u8, name, "wayland") == .eq else false,
    };
    // Without it the contents only follow when the mouse is released.
    if (stops_while_resizing) _ = sdl.SDL_AddEventWatch(watch, b);
    return .{ .context = b, .vtable = &.{
        .deinit = deinit,
        .create = createWindow,
        .destroy = destroyWindow,
        .show = show,
        .setTitle = setTitle,
        .setLimits = setLimits,
        .setRect = setRect,
        .scale = scaleOf,
        .window_border = if (@import("builtin").os.tag == .macos) 12 else 5,
        .rescale = rescale,
        .present = present,
        .setClipboard = setClipboard,
        .requestClipboard = requestClipboard,
        .grab = grab,
        .setCursor = setCursor,
        .setShape = setShape,
        .setState = setState,
        .setIcon = setIcon,
        .setTextSpot = setTextSpot,
        .endComposing = endComposing,
        .gpu = gpuOf,
        .monitors = monitors,
        .mouse = mouse,
        .windowAt = windowAt,
        .moveMouse = moveMouse,
        .file_dialog = .{ .open = openFileDialog, .close = closeFileDialog },
        .screen = screenAt,
        .wait = wait,
        .wake = wake,
    } };
}

fn from(context: *anyopaque) *Sdl3 {
    return @ptrCast(@alignCast(context));
}

fn deinit(context: *anyopaque) void {
    const b = from(context);
    if (stops_while_resizing) sdl.SDL_RemoveEventWatch(watch, b);
    for (b.shown.items) |s| b.gpa.free(s.mask.pixels);
    b.shown.deinit(b.gpa);
    b.forgetDropped();
    b.dropped_files.deinit(b.gpa);
    b.dropped_text.deinit(b.gpa);
    if (b.gpu_device) |d| sdl.SDL_DestroyGPUDevice(d);
    sdl.SDL_QuitSubSystem(sdl.INIT_VIDEO);
    b.gpa.destroy(b);
}

fn find(b: *Sdl3, id: sdl.WindowId) ?*Shown {
    for (b.shown.items) |*s| if (s.id == id) return s;
    return null;
}

fn get(b: *Sdl3, handle: platform.Handle) ?*Shown {
    return b.find(@intCast(@backingInt(handle)));
}

/// SDL has one for all windows. This is called again when the pointer comes
/// back or goes to another window.
fn setCursor(context: *anyopaque, handle: platform.Handle, cursor: platform.Cursor) void {
    const b = from(context);
    if (cursor == .picture) picture: {
        const new = (b.pictureCursor(b.get(handle), cursor.picture) catch null) orelse break :picture;
        _ = sdl.SDL_SetCursor(new);
        _ = sdl.SDL_ShowCursor();
        // Not before the other one is shown.
        if (b.picture_cursor) |old| sdl.SDL_DestroyCursor(old);
        b.picture_cursor = new;
        return;
    }
    if (cursor == .none) {
        _ = sdl.SDL_HideCursor();
        return;
    }
    const kept = b.cursors.getPtr(cursor);
    if (kept.* == null) kept.* = sdl.SDL_CreateSystemCursor(switch (cursor) {
        .default, .arrow, .help, .none, .picture => sdl.CURSOR_DEFAULT,
        .insert => sdl.CURSOR_TEXT,
        .wait => sdl.CURSOR_WAIT,
        .cross => sdl.CURSOR_CROSSHAIR,
        .nwse => sdl.CURSOR_NWSE_RESIZE,
        .nesw => sdl.CURSOR_NESW_RESIZE,
        .we => sdl.CURSOR_EW_RESIZE,
        .ns => sdl.CURSOR_NS_RESIZE,
        .move => sdl.CURSOR_MOVE,
        .no => sdl.CURSOR_NOT_ALLOWED,
        .hand => sdl.CURSOR_POINTER,
    });
    if (kept.*) |c| _ = sdl.SDL_SetCursor(c);
    _ = sdl.SDL_ShowCursor();
}

/// SDL wants it in the size of its places, and another one with all pixels if there are more of them.
fn pictureCursor(b: *Sdl3, s: ?*const Shown, picture: *const platform.CursorPicture) error{OutOfMemory}!?*sdl.Cursor {
    const places = b.unitsOf(s).scale;
    const pixels = scaleOf(b, if (s) |shown| @fromBackingInt(@intCast(shown.id)) else null);
    const p = try picture.scaled(b.gpa, places);
    defer p.image.deinit(b.gpa);
    const surface = copyOf(p.image) orelse return null;
    defer sdl.SDL_DestroySurface(surface);
    if (places == pixels) return sdl.SDL_CreateColorCursor(surface, @intCast(p.x), @intCast(p.y));
    const sharp = try picture.scaled(b.gpa, pixels);
    defer sharp.image.deinit(b.gpa);
    const other = copyOf(sharp.image) orelse return null;
    defer sdl.SDL_DestroySurface(other);
    _ = sdl.SDL_AddSurfaceAlternateImage(surface, other);
    return sdl.SDL_CreateColorCursor(surface, @intCast(p.x), @intCast(p.y));
}

/// One that SDL may keep for longer than the image is there.
fn copyOf(image: @import("image.zig").Image) ?*sdl.WindowSurface {
    const surface = surfaceOf(image) orelse return null;
    defer sdl.SDL_DestroySurface(surface);
    return sdl.SDL_DuplicateSurface(surface);
}

/// Only valid as long as the image is.
fn surfaceOf(image: @import("image.zig").Image) ?*sdl.WindowSurface {
    return sdl.SDL_CreateSurfaceFrom(@intCast(image.width), @intCast(image.height), sdl.PIXELFORMAT_RGBA32, image.rgba.ptr, @intCast(image.width * 4));
}

// Scale
//
// SDL has three kinds of places: with Wayland and on a Mac those of windows and of the
// mouse are already units and the surface has more pixels, but elsewhere they are pixels.

/// Pixels per unit.
fn scaleOf(context: *anyopaque, handle: ?platform.Handle) f32 {
    const b = from(context);
    if (app.forced_scale) |v| return v;
    if (handle) |h| if (b.get(h)) |s| return if (s.is_held) s.scale else usable(sdl.SDL_GetWindowDisplayScale(s.sdl_window));
    const display = sdl.SDL_GetPrimaryDisplay();
    return usable(usable(sdl.SDL_GetDisplayContentScale(display)) * densityOf(display));
}

fn rescale(context: *anyopaque, to: ?f32) void {
    const b = from(context);
    const before = app.forced_scale;
    defer app.forced_scale = to;
    for (b.shown.items) |*s| {
        app.forced_scale = before;
        const old = b.unitsOf(s);
        app.forced_scale = to;
        const now = b.unitsOf(s);
        if (now.scale == old.scale) continue;
        // The corner stays where it is.
        var r: Rectangle = .init(now.placeBack(old.place(s.rect.x)), now.placeBack(old.place(s.rect.y)), s.rect.w, s.rect.h);
        if (s.kind == .normal) writeLimits(s.sdl_window, now.limits(s.limits));
        if (s.window.state == .normal) {
            _ = sdl.SDL_SetWindowSize(s.sdl_window, size(now.length(r.w)), size(now.length(r.h)));
        } else {
            r.w = now.lengthBack(old.length(r.w));
            r.h = now.lengthBack(old.length(r.h));
        }
        s.rect = r;
        s.scale = now.scale;
        if (s.window.state == .normal) s.normal = .{ .w = r.w, .h = r.h, .scale = now.scale };
        s.window.systemMoved(r);
    }
}

/// It is zero if SDL does not know. And it may come from sizes that were rounded, like
/// 1.498 for 1.5; the steps are those of Wayland.
fn usable(v: f32) f32 {
    return if (std.math.isFinite(v) and 1 <= v) @round(v * 120) / 120 else 1;
}

fn densityOf(display: sdl.DisplayId) f32 {
    const mode = sdl.SDL_GetDesktopDisplayMode(display) orelse return 1;
    return usable(mode.pixel_density);
}

/// Between units and SDL's places in and around this window.
fn unitsOf(b: *Sdl3, s: ?*const Shown) platform.Units {
    const window = s orelse return .{ .scale = scaleOf(b, null) / densityOf(sdl.SDL_GetPrimaryDisplay()) };
    // Not the pixel density of the window: that comes from its size, which was rounded.
    const content = usable(sdl.SDL_GetDisplayContentScale(sdl.SDL_GetDisplayForWindow(window.sdl_window)));
    const density = usable(usable(sdl.SDL_GetWindowDisplayScale(window.sdl_window)) / content);
    return .{ .scale = scaleOf(b, @fromBackingInt(@intCast(window.id))) / density };
}

/// For places that belong to no window.
fn screenUnits(b: *Sdl3) platform.Units {
    for (b.shown.items) |*s| if (s.kind == .normal) return b.unitsOf(s);
    return b.unitsOf(null);
}

// Pictures from the graphics card. SDL cannot have these on a part of a window, nor on one whose pixels come
// from memory. So they are copied.

const Drawn = struct {
    width: u32,
    height: u32,
    texture: *anyopaque,
    /// To get the pixels back.
    copy: *anyopaque,
    commands: ?*anyopaque = null,
};

fn gpuOf(_: *anyopaque) ?platform.Gpu {
    return .{ .textures = .{ .open = openTexture, .begin = beginTexture, .finish = finishTexture, .close = closeTexture } };
}

fn openTexture(context: *anyopaque, width: u32, height: u32) Error!usize {
    const b = from(context);
    if (b.gpu_device == null) b.gpu_device = sdl.SDL_CreateGPUDevice(GpuView.shader_formats, false, null);
    const device = b.gpu_device orelse return error.BackendFailed;
    const d = try b.gpa.create(Drawn);
    errdefer b.gpa.destroy(d);
    const texture = sdl.SDL_CreateGPUTexture(device, &.{ .width = width, .height = height }) orelse return error.BackendFailed;
    errdefer sdl.SDL_ReleaseGPUTexture(device, texture);
    const copy = sdl.SDL_CreateGPUTransferBuffer(device, &.{ .size = 4 * width * height }) orelse return error.BackendFailed;
    d.* = .{ .width = width, .height = height, .texture = texture, .copy = copy };
    return @intFromPtr(d);
}

fn beginTexture(context: *anyopaque, id: usize) Error!platform.Gpu.Texture {
    const device = from(context).gpu_device.?;
    const d: *Drawn = @ptrFromInt(id);
    const commands = sdl.SDL_AcquireGPUCommandBuffer(device) orelse return error.BackendFailed;
    d.commands = commands;
    return .{ .device = device, .commands = commands, .texture = d.texture };
}

fn finishTexture(context: *anyopaque, id: usize, pixels: []u32) Error!void {
    const device = from(context).gpu_device.?;
    const d: *Drawn = @ptrFromInt(id);
    const commands = d.commands.?;
    d.commands = null;
    const pass = sdl.SDL_BeginGPUCopyPass(commands) orelse {
        _ = sdl.SDL_SubmitGPUCommandBuffer(commands);
        return error.BackendFailed;
    };
    sdl.SDL_DownloadFromGPUTexture(
        pass,
        &.{ .texture = d.texture, .w = d.width, .h = d.height },
        &.{ .transfer_buffer = d.copy, .pixels_per_row = d.width, .rows_per_layer = d.height },
    );
    sdl.SDL_EndGPUCopyPass(pass);
    const fence = sdl.SDL_SubmitGPUCommandBufferAndAcquireFence(commands) orelse return error.BackendFailed;
    defer sdl.SDL_ReleaseGPUFence(device, fence);
    if (!sdl.SDL_WaitForGPUFences(device, true, &.{fence}, 1)) return error.BackendFailed;
    const drawn = sdl.SDL_MapGPUTransferBuffer(device, d.copy, false) orelse return error.BackendFailed;
    defer sdl.SDL_UnmapGPUTransferBuffer(device, d.copy);
    for (pixels, drawn[0..pixels.len]) |*to, p| to.* = std.mem.littleToNative(u32, p) & 0xffffff;
}

fn closeTexture(context: *anyopaque, id: usize) void {
    const b = from(context);
    const d: *Drawn = @ptrFromInt(id);
    sdl.SDL_ReleaseGPUTexture(b.gpu_device.?, d.texture);
    sdl.SDL_ReleaseGPUTransferBuffer(b.gpu_device.?, d.copy);
    b.gpa.destroy(d);
}

// Windows

fn createWindow(context: *anyopaque, options: platform.Options) Error!platform.Handle {
    const b = from(context);
    try b.shown.ensureUnusedCapacity(b.gpa, 1);
    const title = try b.gpa.dupeSentinel(u8, options.title, 0);
    defer b.gpa.free(title);
    const parent = if (options.parent) |p| b.get(p) else null;
    const r = options.rect;
    const units = b.unitsOf(parent);

    const p = sdl.SDL_CreateProperties();
    if (p == 0) return error.OutOfMemory;
    defer sdl.SDL_DestroyProperties(p);
    _ = sdl.SDL_SetStringProperty(p, "SDL.window.create.title", title);
    _ = sdl.SDL_SetNumberProperty(p, "SDL.window.create.width", size(units.length(r.w)));
    _ = sdl.SDL_SetNumberProperty(p, "SDL.window.create.height", size(units.length(r.h)));
    _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.hidden", true);
    _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.high_pixel_density", true);
    if (parent) |s| _ = sdl.SDL_SetPointerProperty(p, "SDL.window.create.parent", s.sdl_window);
    if (options.is_shaped or !options.has_frame) _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.borderless", true);
    if (options.is_shaped) {
        _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.transparent", true);
    }
    if (options.kind == .normal) {
        _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.resizable", !isFixed(options.limits));
        _ = sdl.SDL_SetNumberProperty(p, "SDL.window.create.x", if (options.position) |o| units.place(o.x) else sdl.WINDOWPOS_UNDEFINED);
        _ = sdl.SDL_SetNumberProperty(p, "SDL.window.create.y", if (options.position) |o| units.place(o.y) else sdl.WINDOWPOS_UNDEFINED);
    } else {
        const over = parent orelse return error.BackendFailed;
        const kind = if (options.kind == .popup) "SDL.window.create.menu" else "SDL.window.create.tooltip";
        _ = sdl.SDL_SetBooleanProperty(p, kind, true);
        // The keys stay with the window that opened the menu.
        _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.focusable", false);
        // Menus stay on the screen by themselves, or stick out in order to be
        // scrolled. With Wayland only the system can do that.
        _ = sdl.SDL_SetBooleanProperty(p, "SDL.window.create.constrain_popup", b.is_wayland);
        // SDL wants these relative to the parent.
        _ = sdl.SDL_SetNumberProperty(p, "SDL.window.create.x", units.place(r.x - over.rect.x));
        _ = sdl.SDL_SetNumberProperty(p, "SDL.window.create.y", units.place(r.y - over.rect.y));
    }
    const window = sdl.SDL_CreateWindowWithProperties(p) orelse return error.BackendFailed;
    const id = sdl.SDL_GetWindowID(window);
    b.shown.appendAssumeCapacity(.{
        .id = id,
        .sdl_window = window,
        .window = options.window,
        .kind = options.kind,
        .parent = if (parent) |s| s.id else 0,
        .rect = r,
        .is_shaped = options.is_shaped,
        .limits = options.limits,
    });
    if (options.kind == .normal) {
        const s = &b.shown.items[b.shown.items.len - 1];
        // It may have come to a screen with another scale.
        const now = b.unitsOf(s);
        if (now.scale != units.scale) _ = sdl.SDL_SetWindowSize(window, size(now.length(r.w)), size(now.length(r.h)));
        writeLimits(window, now.limits(options.limits));
        s.scale = now.scale;
        s.normal = .{ .w = r.w, .h = r.h, .scale = now.scale };
        // Also turns on input methods.
        _ = sdl.SDL_StartTextInput(window);
    }
    return @fromBackingInt(@intCast(id));
}

fn size(v: i32) c_int {
    return std.math.clamp(v, 1, 32767);
}

fn destroyWindow(context: *anyopaque, handle: platform.Handle) void {
    const b = from(context);
    for (b.shown.items, 0..) |s, i| if (s.id == @backingInt(handle)) {
        _ = b.shown.swapRemove(i);
        b.gpa.free(s.mask.pixels);
        sdl.SDL_DestroyWindow(s.sdl_window);
        break;
    };
}

fn show(context: *anyopaque, handle: platform.Handle) void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    if (s.visible) {
        if (sdl.SDL_GetWindowFlags(s.sdl_window) & sdl.WINDOW_MINIMIZED != 0) _ = sdl.SDL_RestoreWindow(s.sdl_window);
        _ = sdl.SDL_RaiseWindow(s.sdl_window);
    } else {
        s.visible = true;
        _ = sdl.SDL_ShowWindow(s.sdl_window);
        if (is_mac and s.kind == .normal and b.first_window == null) b.first_window = s.id;
    }
}

fn setState(context: *anyopaque, handle: platform.Handle, state: platform.State) void {
    const s = from(context).get(handle) orelse return;
    const w = s.sdl_window;
    const flags = sdl.SDL_GetWindowFlags(w);
    if (state == .minimized) {
        _ = sdl.SDL_MinimizeWindow(w);
        return;
    }
    if (flags & sdl.WINDOW_MINIMIZED != 0) _ = sdl.SDL_RestoreWindow(w);
    if (state != .fullscreen and flags & sdl.WINDOW_FULLSCREEN != 0) _ = sdl.SDL_SetWindowFullscreen(w, false);
    switch (state) {
        .fullscreen => _ = sdl.SDL_SetWindowFullscreen(w, true),
        .maximized => _ = sdl.SDL_MaximizeWindow(w),
        .normal => _ = sdl.SDL_RestoreWindow(w),
        .minimized => unreachable,
    }
}

fn stateOf(s: *const Shown) platform.State {
    const flags = sdl.SDL_GetWindowFlags(s.sdl_window);
    if (flags & sdl.WINDOW_MINIMIZED != 0) return .minimized;
    if (flags & sdl.WINDOW_FULLSCREEN != 0) return .fullscreen;
    return if (flags & sdl.WINDOW_MAXIMIZED != 0) .maximized else .normal;
}

fn setTextSpot(context: *anyopaque, handle: platform.Handle, r: Rectangle) void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    const u = b.unitsOf(s);
    const area: sdl.Rect = .{ .x = u.length(r.x), .y = u.length(r.y), .w = size(u.length(r.w)), .h = size(u.length(r.h)) };
    _ = sdl.SDL_SetTextInputArea(s.sdl_window, &area, 0);
}

/// SDL does not tell what the input method keeps. If it types that, it comes later.
fn endComposing(context: *anyopaque, handle: platform.Handle) error{OutOfMemory}!?[]u8 {
    if (from(context).get(handle)) |s| _ = sdl.SDL_ClearComposition(s.sdl_window);
    return null;
}

fn setIcon(context: *anyopaque, handle: platform.Handle, icon: *const @import("image.zig").Image) Error!void {
    const s = from(context).get(handle) orelse return;
    const surface = surfaceOf(icon.*) orelse return error.OutOfMemory;
    defer sdl.SDL_DestroySurface(surface);
    // Not every system has icons.
    _ = sdl.SDL_SetWindowIcon(s.sdl_window, surface);
}

fn setShape(context: *anyopaque, handle: platform.Handle, mask: platform.Mask) Error!void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    const kept = try b.gpa.dupe(bool, mask.pixels);
    b.gpa.free(s.mask.pixels);
    s.mask = .{ .width = mask.width, .height = mask.height, .pixels = kept };
    const pixels = try b.gpa.alloc(u32, kept.len);
    defer b.gpa.free(pixels);
    for (pixels, kept) |*p, on| p.* = if (on) 0xffffffff else 0;
    const surface = sdl.SDL_CreateSurfaceFrom(@intCast(mask.width), @intCast(mask.height), sdl.PIXELFORMAT_ARGB8888, pixels.ptr, @intCast(mask.width * 4)) orelse return error.OutOfMemory;
    defer sdl.SDL_DestroySurface(surface);
    // If the system has no shapes the rest may still be transparent.
    _ = sdl.SDL_SetWindowShape(s.sdl_window, surface);
}

fn setTitle(context: *anyopaque, handle: platform.Handle, title: []const u8) Error!void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    const copy = try b.gpa.dupeSentinel(u8, title, 0);
    defer b.gpa.free(copy);
    _ = sdl.SDL_SetWindowTitle(s.sdl_window, copy);
}

fn setLimits(context: *anyopaque, handle: platform.Handle, limits: platform.SizeLimits) void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    if (s.kind != .normal) return;
    s.limits = limits;
    _ = sdl.SDL_SetWindowResizable(s.sdl_window, !isFixed(limits));
    writeLimits(s.sdl_window, b.unitsOf(s).limits(limits));
}

fn isFixed(l: platform.SizeLimits) bool {
    return 0 < l.max_w and 0 < l.max_h and l.max_w <= l.min_w and l.max_h <= l.min_h;
}

fn writeLimits(window: *sdl.Window, limits: platform.SizeLimits) void {
    // SDL refuses a minimum that is over the old maximum.
    _ = sdl.SDL_SetWindowMaximumSize(window, 0, 0);
    _ = sdl.SDL_SetWindowMinimumSize(window, @max(0, limits.min_w), @max(0, limits.min_h));
    _ = sdl.SDL_SetWindowMaximumSize(window, @max(0, limits.max_w), @max(0, limits.max_h));
}

fn setRect(context: *anyopaque, handle: platform.Handle, r: Rectangle) void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    const old = s.rect;
    s.rect = r;
    const units = b.unitsOf(s);
    if (r.w != old.w or r.h != old.h) {
        _ = sdl.SDL_SetWindowSize(s.sdl_window, size(units.length(r.w)), size(units.length(r.h)));
        if (s.normal) |*n| if (stateOf(s) == .normal) {
            n.* = .{ .w = r.w, .h = r.h, .scale = units.scale, .share = n.share };
        };
    }
    if (r.x == old.x and r.y == old.y) return;
    const origin = b.originOf(s);
    _ = sdl.SDL_SetWindowPosition(s.sdl_window, units.place(r.x - origin.x), units.place(r.y - origin.y));
}

/// What SDL's position of the window is relative to, in units.
fn originOf(b: *Sdl3, s: *const Shown) Rectangle {
    if (s.kind == .normal) return .{};
    return if (b.find(s.parent)) |parent| parent.rect else .{};
}

/// Windows and SDL leave a window as many pixels as it had when it comes to a monitor with another scale. It has to have
/// as many units instead.
fn followScale(b: *Sdl3, s: *Shown) void {
    s.is_held = false;
    const old: platform.Units = .{ .scale = s.scale };
    const units = b.unitsOf(s);
    const is_other = old.scale != 0 and units.scale != old.scale;
    const is_normal = s.kind == .normal and stateOf(s) == .normal;
    // It would jump back and forth between the monitors while the user drags it.
    if (is_other and is_normal and b.is_dragging and keeps_pixels) {
        s.is_held = true;
        return;
    }
    s.scale = units.scale;
    if (s.kind != .normal) return;
    var w: c_int = 0;
    var h: c_int = 0;
    const has_size = sdl.SDL_GetWindowSize(s.sdl_window, &w, &h);
    // The old limits could be in the way.
    const limits = units.limits(s.limits);
    if (is_other) writeLimits(s.sdl_window, limits);
    if (!is_normal or !has_size) return;
    if (s.normal) |n| if (n.scale != units.scale) {
        const before: platform.Units = .{ .scale = n.scale };
        if (isLeft(w, before.length(n.w), limits.min_w) and isLeft(h, before.length(n.h), limits.min_h)) {
            s.normal = .{ .w = n.w, .h = n.h, .scale = units.scale, .share = n.share };
            return resizeInPlace(s, size(units.length(n.w)), size(units.length(n.h)));
        }
        // Windows wanted to give it a part of the monitor, but the old limits did not allow that.
        const least = old.length(s.limits.min_w);
        if (keeps_pixels and is_other and limits.min_w < w and w <= least + 2) {
            var share = n.share;
            // It was too wide before, too.
            if (n.w <= s.limits.min_w + 1) share = for ([_]f32{ 2.0 / 3.0, 0.5, 1.0 / 3.0 }) |v| {
                if (v < share) break v;
            } else 0.25;
            const wide = @max(limits.min_w, std.math.lossyCast(i32, share * widthOfMonitor(s)));
            if (wide < w) {
                _ = sdl.SDL_SetWindowSize(s.sdl_window, size(wide), h);
                w = size(wide);
            }
        }
    };
    s.normal = .{
        .w = units.lengthBack(w),
        .h = units.lengthBack(h),
        .scale = units.scale,
        .share = if (keeps_pixels) @as(f32, @floatFromInt(w)) / widthOfMonitor(s) else 0,
    };
}

/// Where a window has to be resized when its scale changes. Elsewhere the system does that.
const keeps_pixels = @import("builtin").os.tag == .windows;

/// If only the new limits have changed this length. Otherwise the system has, such as to half of the monitor.
fn isLeft(now: c_int, before: i32, least: i32) bool {
    return @abs(now - before) <= 2 or (before < now and now <= least + 2);
}

fn widthOfMonitor(s: *const Shown) f32 {
    var area: sdl.Rect = undefined;
    if (!sdl.SDL_GetDisplayUsableBounds(sdl.SDL_GetDisplayForWindow(s.sdl_window), &area)) return 1;
    return @floatFromInt(@max(1, area.w));
}

/// Its middle stays where it is. If it was the corner, the window could be mostly on the other monitor again.
fn resizeInPlace(s: *Shown, w: c_int, h: c_int) void {
    var x: c_int = 0;
    var y: c_int = 0;
    var old_w: c_int = 0;
    var old_h: c_int = 0;
    const has_place = sdl.SDL_GetWindowPosition(s.sdl_window, &x, &y) and sdl.SDL_GetWindowSize(s.sdl_window, &old_w, &old_h);
    _ = sdl.SDL_SetWindowSize(s.sdl_window, w, h);
    if (!has_place or (w == old_w and h == old_h)) return;
    x += @divTrunc(old_w - w, 2);
    y += @divTrunc(old_h - h, 2);
    // The title bar has to stay in reach.
    var area: sdl.Rect = undefined;
    var top: c_int = 0;
    _ = sdl.SDL_GetWindowBordersSize(s.sdl_window, &top, null, null, null);
    if (sdl.SDL_GetDisplayUsableBounds(sdl.SDL_GetDisplayForWindow(s.sdl_window), &area)) y = @max(y, area.y + top);
    _ = sdl.SDL_SetWindowPosition(s.sdl_window, x, y);
}

/// Tells the toolkit if the window is not where it thinks.
fn checkRect(b: *Sdl3, s: *Shown) void {
    b.followScale(s);
    var r = s.rect;
    const units = b.unitsOf(s);
    var x: c_int = 0;
    var y: c_int = 0;
    var w: c_int = 0;
    var h: c_int = 0;
    // The current ones, as the values in events may be outdated.
    if (sdl.SDL_GetWindowPosition(s.sdl_window, &x, &y)) {
        const origin = b.originOf(s);
        r.x = origin.x + units.placeBack(x);
        r.y = origin.y + units.placeBack(y);
    }
    if (sdl.SDL_GetWindowSize(s.sdl_window, &w, &h)) {
        r.w = units.lengthBack(w);
        r.h = units.lengthBack(h);
    }
    if (r.eql(s.rect)) return;
    const has_moved = r.x != s.rect.x or r.y != s.rect.y;
    s.rect = r;
    const window = s.window;
    // The place of the menu was relative to the old one. It stays if only the size changes, such as to make room for a message.
    if (b.grabbed and s.kind == .normal and has_moved) app.dispatch(window, .grab_lost);
    app.dispatch(window, .{ .rect = r });
}

fn present(context: *anyopaque, handle: platform.Handle, surface: *const Surface, r: Rectangle) Error!void {
    const b = from(context);
    const s = b.get(handle) orelse return;
    // Has to be asked for each time: resizing the window makes a new one.
    const target = sdl.SDL_GetWindowSurface(s.sdl_window) orelse return error.BackendFailed;
    // Where a window with a shape is not, its pixels have to be transparent.
    const cut: ?[]u32 = if (s.is_shaped) try b.gpa.dupe(u32, surface.pixels) else null;
    defer if (cut) |pixels| b.gpa.free(pixels);
    if (cut) |pixels| {
        const fits = s.mask.pixels.len == pixels.len and s.mask.width == surface.width;
        for (pixels, 0..) |*p, i| p.* = if (fits and !s.mask.pixels[i]) 0 else p.* | 0xff000000;
    }
    const source = sdl.SDL_CreateSurfaceFrom(
        @intCast(surface.width),
        @intCast(surface.height),
        if (cut != null) sdl.PIXELFORMAT_ARGB8888 else sdl.PIXELFORMAT_XRGB8888,
        if (cut) |pixels| pixels.ptr else surface.pixels.ptr,
        @intCast(surface.width * 4),
    ) orelse return error.OutOfMemory;
    defer sdl.SDL_DestroySurface(source);
    // Copies the transparency instead of using it.
    if (cut != null) _ = sdl.SDL_SetSurfaceBlendMode(source, 0);
    var part: sdl.Rect = .{ .x = r.x, .y = r.y, .w = r.w, .h = r.h };
    // A new one is empty, so it needs everything.
    const properties = sdl.SDL_GetSurfaceProperties(target);
    if (!sdl.SDL_GetBooleanProperty(properties, "flitz.filled", false)) {
        part = .{ .x = 0, .y = 0, .w = @intCast(surface.width), .h = @intCast(surface.height) };
        _ = sdl.SDL_SetBooleanProperty(properties, "flitz.filled", true);
    }
    // This also converts the pixels if the screen needs others.
    // The window may be a pixel smaller than what is drawn, or not have grown yet.
    var wide: c_int = 0;
    var high: c_int = 0;
    if (sdl.SDL_GetWindowSizeInPixels(s.sdl_window, &wide, &high)) {
        part.w = @min(part.w, wide - part.x);
        part.h = @min(part.h, high - part.y);
        if (part.w <= 0 or part.h <= 0) return;
    }
    var place = part;
    if (!sdl.SDL_BlitSurface(source, &part, target, &place)) return error.BackendFailed;
    // Fails if the window was resized just now, but then there will be an
    // event that shows it again.
    _ = sdl.SDL_UpdateWindowSurfaceRects(s.sdl_window, &part, 1);
}

// Copy and paste

fn setClipboard(context: *anyopaque, which: event.Clipboard, text: []const u8) Error!void {
    const b = from(context);
    const copy = try b.gpa.dupeSentinel(u8, text, 0);
    defer b.gpa.free(copy);
    _ = switch (which) {
        .clipboard => sdl.SDL_SetClipboardText(copy),
        .primary => sdl.SDL_SetPrimarySelectionText(copy),
    };
}

fn requestClipboard(_: *anyopaque, which: event.Clipboard) void {
    const text = switch (which) {
        .clipboard => sdl.SDL_GetClipboardText(),
        .primary => sdl.SDL_GetPrimarySelectionText(),
    } orelse return;
    defer sdl.SDL_free(text);
    const bytes = std.mem.span(text);
    if (0 < bytes.len) app.pasted(bytes);
}

// Menus

fn grab(context: *anyopaque, handle: ?platform.Handle) void {
    const b = from(context);
    b.grabbed = handle != null;
    // Not all systems can do this, or only while a button is down. So the menu
    // also closes if the window loses the focus, and see checkButtons().
    _ = sdl.SDL_CaptureMouse(b.grabbed);
    b.buttons = sdl.SDL_GetGlobalMouseState(null, null);
}

/// While a menu is open SDL may not report what happens outside of all windows,
/// so this sends what is missing: a press, which closes the menu, or the
/// release after dragging there.
fn checkButtons(b: *Sdl3) void {
    if (!b.grabbed) return;
    var x: f32 = 0;
    var y: f32 = 0;
    const old = b.buttons;
    b.buttons = sdl.SDL_GetGlobalMouseState(&x, &y);
    // SDL's idea of the window below the mouse is late.
    const place = at(b.screenUnits(), x, y);
    for (b.shown.items) |s| if (s.rect.contains(place.x, place.y)) return;
    const s = for (b.shown.items) |s| {
        if (s.kind == .normal) break s;
    } else return;
    if (old == 0 and b.buttons != 0) return app.dispatch(s.window, .grab_lost);
    for ([_]event.Button{ .left, .middle, .right }, 0..) |button, i| {
        const is_down = b.buttons >> @intCast(i) & 1 != 0;
        const was_down = app.current.buttons >> @backingInt(button) & 1 != 0;
        if (!was_down or is_down) continue;
        var p = place;
        p.x -= s.rect.x;
        p.y -= s.rect.y;
        app.dispatch(s.window, .{ .button = .{ .at = p, .button = button, .down = false, .time_ms = sdl.SDL_GetTicks() } });
    }
}

fn monitors(context: *anyopaque, list: *Monitor.Buffer) usize {
    const b = from(context);
    var count: c_int = 0;
    const ids = sdl.SDL_GetDisplays(&count) orelse return 0;
    defer sdl.SDL_free(ids);
    const main = sdl.SDL_GetPrimaryDisplay();
    const units = b.screenUnits();
    var n: usize = 0;
    for ([_]bool{ true, false }) |is_main| for (ids[0..@intCast(count)]) |id| {
        if ((id == main) != is_main or n == list.len) continue;
        var r: sdl.Rect = undefined;
        if (!sdl.SDL_GetDisplayBounds(id, &r)) continue;
        const rect = insideOf(units, r);
        if (rect.isEmpty()) continue;
        list[n] = .{
            .rect = rect,
            .work = if (sdl.SDL_GetDisplayUsableBounds(id, &r)) insideOf(units, r) else rect,
            .scale = app.forced_scale orelse usable(usable(sdl.SDL_GetDisplayContentScale(id)) * densityOf(id)),
        };
        n += 1;
    };
    return n;
}

/// Only what is there as a whole.
fn insideOf(units: platform.Units, r: sdl.Rect) Rectangle {
    const left = units.placeBack(r.x);
    const top = units.placeBack(r.y);
    return .init(left, top, units.pointBack(@floatFromInt(r.x + r.w)) - left, units.pointBack(@floatFromInt(r.y + r.h)) - top);
}

fn mouse(context: *anyopaque) ?platform.Place {
    const b = from(context);
    // It is only known there in relation to a window, whose place is not known.
    if (b.is_wayland) return null;
    var x: f32 = 0;
    var y: f32 = 0;
    _ = sdl.SDL_GetGlobalMouseState(&x, &y);
    const units = b.screenUnits();
    return .{ .x = units.pointBack(x), .y = units.pointBack(y) };
}

/// What other programs have over it is not known.
fn windowAt(context: *anyopaque, p: platform.Place) platform.Seen {
    return if (from(context).is_wayland) .unknown else .{ .window = app.lastWindowAt(p.x, p.y) };
}

fn moveMouse(context: *anyopaque, to: platform.Place) bool {
    const b = from(context);
    if (b.is_wayland) return false;
    const units = b.screenUnits();
    return sdl.SDL_WarpMouseGlobal(@floatFromInt(units.point(to.x)), @floatFromInt(units.point(to.y)));
}

fn screenAt(context: *anyopaque, x: i32, y: i32) Rectangle {
    // The system will move menus that do not fit.
    if (from(context).is_wayland) return .init(x - 16000, y - 16000, 32000, 32000);
    var r: sdl.Rect = undefined;
    const units = from(context).screenUnits();
    const display = sdl.SDL_GetDisplayForPoint(&.{ .x = units.place(x), .y = units.place(y) });
    if (display == 0 or !sdl.SDL_GetDisplayUsableBounds(display, &r)) return .init(x - 16000, y - 16000, 32000, 32000);
    return insideOf(units, r);
}

// Events

fn wake(context: *anyopaque) void {
    const b = from(context);
    if (b.woken.swap(true, .acq_rel)) return;
    var e: sdl.Event = .{ .type = b.wake_type };
    if (!sdl.SDL_PushEvent(&e)) b.woken.store(false, .release);
}

fn wait(context: *anyopaque, timeout_ns: ?u64) Error!void {
    const b = from(context);
    // SDL does not report where a new window is if it chose that itself.
    var i: usize = 0;
    while (i < b.shown.items.len) : (i += 1) if (b.shown.items[i].visible) b.checkRect(&b.shown.items[i]);

    // Rounded up, or else it would spin until the time is over.
    var ms: i32 = if (app.damaged) 0 else if (timeout_ns) |ns| std.math.lossyCast(i32, (ns +| 999_999) / 1_000_000) else -1;
    // Such a press is no event. With Wayland it cannot be found out at all.
    if (b.grabbed and !b.is_wayland and (ms < 0 or 25 < ms)) ms = 25;
    // SDL only looks for the answer when it is asked for events, and that is no event, either.
    if (b.question != null and (ms < 0 or 50 < ms)) ms = 50;
    const comes_to_front = is_mac and b.first_window != null and 0 < b.raises_left;
    if (comes_to_front and (ms < 0 or 50 < ms)) ms = 50;
    defer if (b.question) |q| q.look();
    defer b.checkButtons();
    defer if (comes_to_front) b.comeToFront();
    var e: sdl.Event = undefined;
    if (!b.nextEvent(&e, ms)) return;
    b.dispatch(&e);
    // One at a time, as a menu or dialog has its own loop that takes some. It
    // ends when those are done that were there, so that drawing gets its turn.
    while (b.nextEvent(&e, 0)) b.dispatch(&e);
    if (b.pens.takeHeld()) |held| b.dispatchFrom(&held.event, held.pen);
}

const is_mac = @import("builtin").os.tag == .macos;

/// Since macOS 14, SDL leaves a program that starts behind the others, such as the terminal it was started from. The system
/// ignores it if this is asked for before the program has looked for events, and maybe for a moment after that. Later windows
/// do not get in the way of what the user does elsewhere.
fn comeToFront(b: *Sdl3) void {
    const id = b.first_window orelse return;
    if (b.raises_left == 0) return;
    b.raises_left -= 1;
    const s = b.find(id) orelse {
        b.raises_left = 0;
        return;
    };
    const objc = sdl.SDL_LoadObject("/usr/lib/libobjc.A.dylib") orelse return;
    defer sdl.SDL_UnloadObject(objc);
    const classOf: *const fn ([*:0]const u8) callconv(.c) ?*anyopaque = @ptrCast(sdl.SDL_LoadFunction(objc, "objc_getClass") orelse return);
    const nameOf: *const fn ([*:0]const u8) callconv(.c) ?*anyopaque = @ptrCast(sdl.SDL_LoadFunction(objc, "sel_registerName") orelse return);
    const send = sdl.SDL_LoadFunction(objc, "objc_msgSend") orelse return;
    // It has to be called as what the method is.
    const fetch: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) ?*anyopaque = @ptrCast(send);
    const ask: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) bool = @ptrCast(send);
    const call: *const fn (?*anyopaque, ?*anyopaque) callconv(.c) void = @ptrCast(send);

    const program = fetch(classOf("NSApplication"), nameOf("sharedApplication"));
    if (ask(program, nameOf("isActive"))) {
        b.raises_left = 0;
        return;
    }
    _ = sdl.SDL_RaiseWindow(s.sdl_window);
    // In front of the windows of others even if the system does not let the program have the keyboard.
    const window = sdl.SDL_GetPointerProperty(sdl.SDL_GetWindowProperties(s.sdl_window), "SDL.window.cocoa.window", null) orelse return;
    call(window, nameOf("orderFrontRegardless"));
}

fn nextEvent(b: *Sdl3, e: *sdl.Event, ms: i32) bool {
    b.is_looking = true;
    defer b.is_looking = false;
    return if (ms == 0) sdl.SDL_PollEvent(e) else sdl.SDL_WaitEventTimeout(e, ms);
}

/// While the user drags the edge or the title bar of a window, these systems keep the program inside of
/// the call that looks for events until the mouse is released.
const stops_while_resizing = switch (@import("builtin").os.tag) {
    .windows, .macos => true,
    else => false,
};

/// Called for each event before it gets into the queue. During such a drag SDL sends this one again and
/// again so that the window can be drawn. Nothing else is done here: the other events wait for their turn.
fn watch(context: ?*anyopaque, e: *sdl.Event) callconv(.c) bool {
    // Others may come from another thread, such as the one from wake().
    if (e.type != sdl.EVENT_WINDOW_EXPOSED) return true;
    const b = from(context.?);
    // It is also sent while flitz changes a window itself, and then it may just be drawing.
    if (!b.is_looking) return true;
    b.is_looking = false;
    b.is_dragging = true;
    defer {
        b.is_looking = true;
        b.is_dragging = false;
    }
    b.checkRect(b.find(e.window.window_id) orelse return true);
    const s = b.find(e.window.window_id) orelse return true;
    app.dispatch(s.window, .{ .expose = .sized(s.rect.w, s.rect.h) });
    app.flush() catch |err| app.fail(err);
    return true;
}

// The dialog for files

/// SDL can also ask the portal, but it does not tell which filter was chosen, cannot close the dialog, and waits for ever
/// if the portal ends. So its own way is for Windows and macOS.
const has_portal = switch (@import("builtin").os.tag) {
    .windows, .macos => false,
    else => true,
};

/// The name of a window for the portal. The property for Wayland is not there if the desktop cannot do that.
fn portalName(b: *Sdl3, handle: ?platform.Handle, buffer: *[256]u8) []const u8 {
    const s = b.get(handle orelse return "") orelse return "";
    const props = sdl.SDL_GetWindowProperties(s.sdl_window);
    const name = if (b.is_wayland)
        std.fmt.bufPrint(buffer, "wayland:{s}", .{sdl.SDL_GetStringProperty(props, "SDL.window.wayland.xdg_toplevel_export_handle", null) orelse return ""})
    else x11: {
        const id = sdl.SDL_GetNumberProperty(props, "SDL.window.x11.window", 0);
        if (id <= 0) return "";
        break :x11 std.fmt.bufPrint(buffer, "x11:{x}", .{@as(u64, @intCast(id))});
    };
    return name catch "";
}

/// SDL may call back from another thread, and after nobody wants to know any more. So this belongs to the callback
/// until that has come. If it never comes this is never freed.
const Question = struct {
    /// Used by one thread after the other.
    arena: std.heap.ArenaAllocator,
    state: std.atomic.Value(State) = .init(.open),
    filters: []sdl.DialogFileFilter = &.{},
    answer: platform.FileAnswer = .failed,

    const State = enum(u8) { open, answered, forgotten };

    fn free(q: *Question) void {
        q.arena.deinit();
        std.heap.c_allocator.destroy(q);
    }

    /// Whoever comes second frees it.
    fn answered(data: ?*anyopaque, list: ?[*:null]const ?[*:0]const u8, filter: c_int) callconv(.c) void {
        const q: *Question = @ptrCast(@alignCast(data.?));
        if (list) |all| q.answer = q.copy(std.mem.span(all), filter) catch .failed;
        if (q.state.cmpxchgStrong(.open, .answered, .acq_rel, .acquire) != null) q.free();
    }

    fn copy(q: *Question, list: []const ?[*:0]const u8, filter: c_int) error{OutOfMemory}!platform.FileAnswer {
        if (list.len == 0) return .canceled;
        const paths = try q.arena.allocator().alloc([]const u8, list.len);
        for (paths, list) |*to, path| to.* = try q.arena.allocator().dupe(u8, std.mem.span(path.?));
        return .{ .chosen = .{ .paths = paths, .filter = if (0 <= filter and filter < q.filters.len) @intCast(filter) else null } };
    }

    fn look(q: *Question) void {
        if (q.state.load(.acquire) == .answered) FileChooser.answer(q.answer);
    }

    fn forget(q: *Question) void {
        if (q.state.cmpxchgStrong(.open, .forgotten, .acq_rel, .acquire) != null) q.free();
    }
};

fn openFileDialog(context: *anyopaque, question: *const platform.FileQuestion) Error!bool {
    const b = from(context);
    if (has_portal) {
        var buffer: [256]u8 = undefined;
        b.portal = try .open(b.gpa, question, b.portalName(question.parent, &buffer));
        return b.portal != null;
    }
    const q = try std.heap.c_allocator.create(Question);
    q.* = .{ .arena = .init(std.heap.c_allocator) };
    errdefer q.free();
    const a = q.arena.allocator();
    q.filters = try a.alloc(sdl.DialogFileFilter, question.filters.len);
    for (q.filters, question.filters) |*to, f| to.* = .{
        .name = try a.dupeSentinel(u8, f.label, 0),
        // The other dialog can do it.
        .pattern = try extensions(a, f.pattern) orelse {
            q.free();
            return false;
        },
    };
    const props = sdl.SDL_CreateProperties();
    // SDL has copied what it needs of them.
    defer sdl.SDL_DestroyProperties(props);
    if (0 < q.filters.len) {
        _ = sdl.SDL_SetPointerProperty(props, "SDL.filedialog.filters", q.filters.ptr);
        _ = sdl.SDL_SetNumberProperty(props, "SDL.filedialog.nfilters", @intCast(q.filters.len));
    }
    if (question.parent) |h| if (b.get(h)) |s| {
        _ = sdl.SDL_SetPointerProperty(props, "SDL.filedialog.window", s.sdl_window);
    };
    const directory = question.directory;
    // With a separator at the end it is a directory.
    const between = if (std.fs.path.isSep(directory[directory.len - 1])) "" else std.fs.path.sep_str;
    const place = try std.mem.concatWithSentinel(a, u8, &.{ directory, between, if (question.kind == .save) question.name else "" }, 0);
    _ = sdl.SDL_SetStringProperty(props, "SDL.filedialog.location", place);
    _ = sdl.SDL_SetBooleanProperty(props, "SDL.filedialog.many", question.kind == .open_many);
    if (0 < question.title.len) _ = sdl.SDL_SetStringProperty(props, "SDL.filedialog.title", try a.dupeSentinel(u8, question.title, 0));
    if (question.accept_label) |label| _ = sdl.SDL_SetStringProperty(props, "SDL.filedialog.accept", try withoutMnemonic(a, label));
    b.question = q;
    sdl.SDL_ShowFileDialogWithProperties(switch (question.kind) {
        .open, .open_many => 0,
        .save => 1,
        .directory => 2,
    }, Question.answered, q, props);
    return true;
}

/// SDL cannot close its own. What the user chooses there does not matter any more.
fn closeFileDialog(context: *anyopaque) void {
    const b = from(context);
    if (has_portal) if (b.portal) |p| p.close();
    b.portal = null;
    if (b.question) |q| q.forget();
    b.question = null;
}

/// SDL knows nothing else, as in "png;jpg", or "*" for all. Null if the pattern is something else.
fn extensions(a: std.mem.Allocator, pattern: []const u8) error{OutOfMemory}!?[:0]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (try @import("files.zig").expand(a, pattern) orelse return null) |p| {
        if (std.mem.eql(u8, p, "*")) return "*";
        if (p.len < 3 or !std.mem.startsWith(u8, p, "*.")) return null;
        for (p[2..]) |c| switch (c) {
            'a'...'z', 'A'...'Z', '0'...'9', '-', '_', '.' => {},
            else => return null,
        };
        if (0 < out.items.len) try out.append(a, ';');
        try out.appendSlice(a, p[2..]);
    }
    return try out.toOwnedSliceSentinel(a, 0);
}

/// The text of a label without what "&" does.
fn withoutMnemonic(a: std.mem.Allocator, label: []const u8) error{OutOfMemory}![:0]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < label.len) : (i += 1) {
        if (label[i] == '&') {
            i += 1;
            if (label.len <= i) break;
        }
        try out.append(a, label[i]);
    }
    return out.toOwnedSliceSentinel(a, 0);
}

test extensions {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try std.testing.expectEqualStrings("png;jpg;tar.gz", (try extensions(a, "*.{png,jpg,tar.gz}")).?);
    try std.testing.expectEqualStrings("*", (try extensions(a, "*")).?);
    for ([_][]const u8{ "", "*.", "a*.c", "*.[ch]", "Makefile", "{*.c,Makefile}", "*.?" }) |p| try std.testing.expectEqual(null, try extensions(a, p));
    try std.testing.expectEqualStrings("Save & go", try withoutMnemonic(a, "&Save && go&"));
}

/// The pens of tablets. SDL also sends what they do as events of the mouse, but only after those comes how hard the pen is
/// pressed. So they are held back until something else comes, or nothing.
const Pens = struct {
    /// SDL only tells what has changed.
    list: [8]struct { id: u32 = 0, pen: event.Pen = .{} } = @splat(.{}),
    /// Which one told something last.
    last: usize = 0,
    held: ?sdl.Event = null,

    const Held = struct { event: sdl.Event, pen: ?event.Pen };

    fn takeHeld(p: *Pens) ?Held {
        const e = p.held orelse return null;
        p.held = null;
        return .{ .event = e, .pen = p.list[p.last].pen };
    }

    /// True if there is nothing more to do with it. Those before it go first.
    fn take(p: *Pens, e: *const sdl.Event) bool {
        switch (e.type) {
            sdl.EVENT_PEN_PROXIMITY_IN...sdl.EVENT_PEN_AXIS => {
                // All of them begin like this one.
                p.choose(e.pen_axis.which);
                const pen = &p.list[p.last].pen;
                pen.is_eraser = e.pen_axis.pen_state & sdl.PEN_INPUT_ERASER_TIP != 0;
                if (e.type != sdl.EVENT_PEN_AXIS) return true;
                switch (e.pen_axis.axis) {
                    0 => pen.pressure = std.math.clamp(e.pen_axis.value, 0, 1),
                    1 => pen.tilt_x = std.math.clamp(e.pen_axis.value, -90, 90),
                    2 => pen.tilt_y = std.math.clamp(e.pen_axis.value, -90, 90),
                    else => return true,
                }
                // It is only pressed harder and does not move.
                if (p.held == null) p.held = .{ .motion = .{
                    .type = sdl.EVENT_MOUSE_MOTION,
                    .reserved = 0,
                    .timestamp = e.pen_axis.timestamp,
                    .window_id = e.pen_axis.window_id,
                    .which = sdl.PEN_MOUSEID,
                    .state = 0,
                    .x = e.pen_axis.x,
                    .y = e.pen_axis.y,
                    .xrel = 0,
                    .yrel = 0,
                } };
                return true;
            },
            sdl.EVENT_MOUSE_MOTION, sdl.EVENT_MOUSE_BUTTON_DOWN, sdl.EVENT_MOUSE_BUTTON_UP => {
                if (e.motion.which != sdl.PEN_MOUSEID) return false;
                p.held = e.*;
                return true;
            },
            else => return false,
        }
    }

    fn choose(p: *Pens, id: u32) void {
        for (p.list, 0..) |v, i| if (v.id == id) {
            p.last = i;
            return;
        };
        p.last = for (p.list, 0..) |v, i| {
            if (v.id == 0) break i;
        } else (p.last + 1) % p.list.len;
        p.list[p.last] = .{ .id = id };
    }
};

fn dispatch(b: *Sdl3, e: *const sdl.Event) void {
    if (e.type != sdl.EVENT_PEN_AXIS) if (b.pens.takeHeld()) |held| b.dispatchFrom(&held.event, held.pen);
    if (!b.pens.take(e)) b.dispatchFrom(e, null);
}

fn dispatchFrom(b: *Sdl3, e: *const sdl.Event, pen: ?event.Pen) void {
    if (e.type == b.wake_type) {
        b.woken.store(false, .release);
        return;
    }
    if (e.type == sdl.EVENT_QUIT) return b.closeAll();
    if (sdl.EVENT_DROP_FILE <= e.type and e.type <= sdl.EVENT_DROP_POSITION)
        return b.dispatchDrop(&e.drop) catch |err| app.fail(err);
    const id = switch (e.type) {
        sdl.EVENT_WINDOW_FIRST...sdl.EVENT_WINDOW_LAST,
        sdl.EVENT_KEY_DOWN,
        sdl.EVENT_KEY_UP,
        sdl.EVENT_TEXT_EDITING,
        sdl.EVENT_TEXT_INPUT,
        sdl.EVENT_MOUSE_MOTION,
        sdl.EVENT_MOUSE_BUTTON_DOWN,
        sdl.EVENT_MOUSE_BUTTON_UP,
        sdl.EVENT_MOUSE_WHEEL,
        => e.window.window_id,
        else => return,
    };
    // With X11, SDL says nothing more about a dropped text that is very large.
    if (e.type == sdl.EVENT_MOUSE_BUTTON_DOWN) app.dragLeave();
    // Also for windows that are gone.
    const repeated = b.trackKey(e);
    const s = b.find(id) orelse return;
    const window = s.window;
    var incoming: platform.Incoming = switch (e.type) {
        sdl.EVENT_WINDOW_EXPOSED => .{ .expose = .sized(s.rect.w, s.rect.h) },
        sdl.EVENT_WINDOW_MOVED, sdl.EVENT_WINDOW_RESIZED => return b.checkRect(s),
        // Another number of pixels, so all of it is drawn again.
        sdl.EVENT_WINDOW_PIXEL_SIZE_CHANGED, sdl.EVENT_WINDOW_DISPLAY_SCALE_CHANGED => {
            if (s.kind == .normal) writeLimits(s.sdl_window, b.unitsOf(s).limits(s.limits));
            app.damaged = true;
            return b.checkRect(s);
        },
        sdl.EVENT_WINDOW_MINIMIZED,
        sdl.EVENT_WINDOW_MAXIMIZED,
        sdl.EVENT_WINDOW_RESTORED,
        sdl.EVENT_WINDOW_ENTER_FULLSCREEN,
        sdl.EVENT_WINDOW_LEAVE_FULLSCREEN,
        => if (s.kind == .normal) .{ .state = stateOf(s) } else return,
        sdl.EVENT_WINDOW_MOUSE_ENTER => enter: {
            // Only the current position is known.
            if (sdl.SDL_GetMouseFocus() != s.sdl_window) return;
            var x: f32 = 0;
            var y: f32 = 0;
            _ = sdl.SDL_GetMouseState(&x, &y);
            break :enter .{ .pointer_enter = at(b.unitsOf(s), x, y) };
        },
        sdl.EVENT_WINDOW_MOUSE_LEAVE => .pointer_leave,
        sdl.EVENT_WINDOW_FOCUS_GAINED => if (s.kind == .normal) .focus_in else return,
        sdl.EVENT_WINDOW_FOCUS_LOST => {
            if (s.kind != .normal) return;
            if (b.grabbed) app.dispatch(window, .grab_lost);
            return app.dispatch(window, .focus_out);
        },
        sdl.EVENT_WINDOW_CLOSE_REQUESTED => .close,
        sdl.EVENT_KEY_DOWN, sdl.EVENT_KEY_UP => return b.dispatchKey(window, &e.key, repeated),
        sdl.EVENT_TEXT_EDITING => {
            const text = b.gpa.dupe(u8, if (e.editing.text) |t| std.mem.span(t) else "") catch |err| return app.fail(err);
            defer b.gpa.free(text);
            // Without a place the cursor is at the end.
            const start = if (e.editing.start < 0) text.len else byteOf(text, 0, e.editing.start);
            const end = byteOf(text, start, e.editing.length);
            return app.dispatch(window, .{ .composing = .{ .text = text, .caret = end, .chosen = .{ start, end } } });
        },
        sdl.EVENT_TEXT_INPUT => {
            // Freed when a menu or dialog waits for events.
            const text = b.gpa.dupe(u8, std.mem.span(e.text.text orelse return)) catch |err| return app.fail(err);
            defer b.gpa.free(text);
            if (0 < text.len) app.dispatch(window, .{ .text = text });
            return;
        },
        sdl.EVENT_MOUSE_MOTION => .{ .pointer_move = at(b.unitsOf(s), e.motion.x, e.motion.y) },
        sdl.EVENT_MOUSE_BUTTON_DOWN, sdl.EVENT_MOUSE_BUTTON_UP => .{ .button = .{
            .at = at(b.unitsOf(s), e.button.x, e.button.y),
            .button = switch (e.button.button) {
                1 => .left,
                2 => .middle,
                3 => .right,
                4 => .back,
                5 => .forward,
                else => return,
            },
            .down = e.type == sdl.EVENT_MOUSE_BUTTON_DOWN,
            .time_ms = e.button.timestamp / 1_000_000,
        } },
        // Up is positive in SDL.
        sdl.EVENT_MOUSE_WHEEL => .{ .wheel = .{ .at = at(b.unitsOf(s), e.wheel.mouse_x, e.wheel.mouse_y), .dx = e.wheel.x, .dy = -e.wheel.y } },
        else => return,
    };
    switch (incoming) {
        .pointer_move => |*p| p.pen = pen,
        .button => |*v| v.at.pen = pen,
        else => {},
    }
    app.dispatch(window, incoming);
}

/// SDL does not tell what it is before it is dropped, and takes everything itself.
fn dispatchDrop(b: *Sdl3, e: *const sdl.DropEvent) error{OutOfMemory}!void {
    switch (e.type) {
        sdl.EVENT_DROP_BEGIN => b.forgetDropped(),
        sdl.EVENT_DROP_POSITION => if (b.find(e.window_id)) |s| {
            const p = at(b.unitsOf(s), e.x, e.y);
            _ = app.dragOver(s.window, p.x, p.y, .unknown);
        },
        // SDL frees these soon.
        sdl.EVENT_DROP_FILE => {
            const path = try b.gpa.dupe(u8, std.mem.span(e.data orelse return));
            errdefer b.gpa.free(path);
            try b.dropped_files.append(b.gpa, path);
        },
        // Each line comes separately.
        sdl.EVENT_DROP_TEXT => {
            if (0 < b.dropped_text.items.len) try b.dropped_text.append(b.gpa, '\n');
            try b.dropped_text.appendSlice(b.gpa, std.mem.span(e.data orelse return));
        },
        sdl.EVENT_DROP_COMPLETE => {
            // Something else may be dropped before this returns.
            var paths = b.dropped_files;
            b.dropped_files = .empty;
            var text = b.dropped_text;
            b.dropped_text = .empty;
            defer {
                for (paths.items) |path| b.gpa.free(path);
                paths.deinit(b.gpa);
                text.deinit(b.gpa);
            }
            const over = b.find(e.window_id);
            const p = at(b.unitsOf(over), e.x, e.y);
            const window = if (over) |s| s.window else null;
            const what: app.Dropped = if (0 < paths.items.len) .{ .files = paths.items } else .{ .text = text.items };
            const is_something = 0 < paths.items.len or 0 < text.items.len;
            // Without anything it only left the window.
            if (window == null or !is_something or !app.dropped(window.?, p.x, p.y, what)) app.dragLeave();
        },
        else => {},
    }
}

fn forgetDropped(b: *Sdl3) void {
    for (b.dropped_files.items) |path| b.gpa.free(path);
    b.dropped_files.clearRetainingCapacity();
    b.dropped_text.clearRetainingCapacity();
}

/// The user quits the program, or the session ends.
fn closeAll(b: *Sdl3) void {
    // Each may close others, or ask something first.
    var last: sdl.WindowId = std.math.maxInt(sdl.WindowId);
    while (true) {
        var next: ?*const Shown = null;
        for (b.shown.items) |*s| {
            if (s.kind == .normal and s.id < last and (next == null or next.?.id < s.id)) next = s;
        }
        const s = next orelse return;
        last = s.id;
        app.dispatch(s.window, .close);
    }
}

fn at(units: platform.Units, x: f32, y: f32) platform.Incoming.Pointer {
    return .{
        .x = units.pointBack(x),
        .y = units.pointBack(y),
        .modifiers = modifiers(sdl.SDL_GetModState()),
    };
}

fn modifiers(mod: u16) event.Modifiers {
    return .{
        .shift = mod & 0x0003 != 0,
        .ctrl = mod & 0x00c0 != 0,
        .alt = mod & 0x0300 != 0,
        .meta = mod & 0x0c00 != 0,
        .num_lock = mod & 0x1000 != 0,
        .caps_lock = mod & 0x2000 != 0,
    };
}

fn byteOf(text: []const u8, from_byte: usize, characters: i32) usize {
    var it: @import("fonts.zig").Codepoints = .{ .bytes = text, .pos = from_byte };
    var left = characters;
    while (0 < left) : (left -= 1) _ = it.next() orelse break;
    return it.pos;
}

/// True if the key was down already. SDL releases all keys when a window loses
/// the focus. If one is really held, such as the escape that closed a dialog,
/// it then looks like it is pressed again in the next window.
fn trackKey(b: *Sdl3, e: *const sdl.Event) bool {
    if (e.type != sdl.EVENT_KEY_DOWN and e.type != sdl.EVENT_KEY_UP) return false;
    const code = e.key.scancode;
    if (b.held.capacity() <= code) return e.key.repeat;
    if (e.type == sdl.EVENT_KEY_DOWN) {
        // It repeats sooner than that. After that it may have been released
        // without anyone telling.
        const recent = e.key.timestamp -| b.reset_time < std.time.ns_per_s;
        defer b.held.set(code);
        return e.key.repeat or (recent and b.held.isSet(code));
    }
    // Only real ones come from a keyboard.
    if (e.key.which == 0 and e.key.raw == 0) b.reset_time = e.key.timestamp else b.held.unset(code);
    return false;
}

fn dispatchKey(b: *Sdl3, window: *Window, e: *const sdl.KeyboardEvent, repeated: bool) void {
    const down = e.type == sdl.EVENT_KEY_DOWN;
    var held = modifiers(e.mod);
    var text: []u8 = "";
    defer b.gpa.free(text);
    if (down) {
        text = b.takeText(e.window_id) catch |err| return app.fail(err);
        const command = held.ctrl or held.alt or held.meta;
        // An input method took it, or it is a dead key. The text comes later,
        // and until then no shortcut should think that this is one.
        if (text.len == 0 and !command and isCharacter(e.key)) return;
        // On a Mac, alt types other characters.
        const system = @import("builtin").os.tag;
        if (0 < text.len and system.isDarwin()) held.alt = false;
        // On Windows, AltGr is the right alt, or ctrl and alt together. Either of
        // them alone types nothing.
        if (0 < text.len and system == .windows) {
            held.ctrl = false;
            held.alt = false;
        }
    }
    app.dispatch(window, .{ .key = .{
        .key = translate(e.key, held.num_lock, text),
        .down = down,
        .repeated = repeated,
        .modifiers = held,
        .text = text,
    } });
}

/// SDL sends what a key types as an event of its own, right after the key. They
/// belong together, or else a shortcut could act on a key that a text field
/// is about to insert.
fn takeText(b: *Sdl3, id: sdl.WindowId) error{OutOfMemory}![]u8 {
    var next: sdl.Event = undefined;
    for (0..2) |attempt| {
        // On some systems the text is not in the queue yet.
        if (attempt == 1) sdl.SDL_PumpEvents();
        const n = sdl.SDL_PeepEvents(@ptrCast(&next), 1, sdl.PEEKEVENT, sdl.EVENT_KEY_DOWN, sdl.EVENT_TEXT_INPUT);
        if (n < 1) continue;
        if (next.type != sdl.EVENT_TEXT_INPUT or next.text.window_id != id) return "";
        const text = try b.gpa.dupe(u8, if (next.text.text) |t| std.mem.span(t) else "");
        _ = sdl.SDL_PeepEvents(@ptrCast(&next), 1, sdl.GETEVENT, sdl.EVENT_TEXT_INPUT, sdl.EVENT_TEXT_INPUT);
        return text;
    }
    return "";
}

fn isCharacter(key: u32) bool {
    return ' ' <= key and key != 127 and key < 0x20000000;
}

fn translate(key: u32, num_lock: bool, text: []const u8) event.Key {
    const first_f13 = @backingInt(event.Key.f12) + 1;
    return switch (key) {
        8 => .backspace,
        9, 0x20000001 => .tab,
        13 => .enter,
        27 => .escape,
        127 => .delete,
        ' '...126, 128...0xfeff => @fromBackingInt(@intCast(key)),
        0xff00...0x10ffff => .char(@intCast(key)),
        0x40000039 => .caps_lock,
        0x4000003a...0x40000045 => @fromBackingInt(@intCast(@backingInt(event.Key.f1) + key - 0x4000003a)),
        0x40000046 => .print,
        0x40000047 => .scroll_lock,
        0x40000048 => .pause,
        0x40000049 => .insert,
        0x4000004a => .home,
        0x4000004b => .page_up,
        0x4000004d => .end,
        0x4000004e => .page_down,
        0x4000004f => .right,
        0x40000050 => .left,
        0x40000051 => .down,
        0x40000052 => .up,
        0x40000053 => .num_lock,
        0x40000054 => keypad('/'),
        0x40000055 => keypad('*'),
        0x40000056 => keypad('-'),
        0x40000057 => keypad('+'),
        0x40000058 => .keypad_enter,
        // 1 to 9, 0 and the decimal point.
        0x40000059...0x40000063 => number: {
            const i = key - 0x40000059;
            const cursor = [_]event.Key{ .end, .down, .page_down, .left, .clear, .right, .home, .up, .page_up, .insert, .delete };
            break :number if (num_lock or 0 < text.len) keypad("1234567890."[i]) else cursor[i];
        },
        0x40000065, 0x40000076 => .menu,
        0x40000067 => .keypad_equal,
        0x40000075 => .help,
        0x40000068...0x40000073 => @fromBackingInt(@intCast(first_f13 + key - 0x40000068)),
        0x400000e0 => .left_ctrl,
        0x400000e1 => .left_shift,
        0x400000e2 => .left_alt,
        0x400000e3 => .left_meta,
        0x400000e4 => .right_ctrl,
        0x400000e5 => .right_shift,
        0x400000e6, 0x40000101 => .right_alt,
        0x400000e7 => .right_meta,
        else => .none,
    };
}

/// The same as from X11.
fn keypad(c: u8) event.Key {
    return @fromBackingInt(@intCast(@as(u32, 0xff80) + c));
}

test Pens {
    const expectEqual = std.testing.expectEqual;
    var p: Pens = .{};
    var moved: sdl.Event = .{ .padding = @splat(0) };
    moved.motion.type = sdl.EVENT_MOUSE_MOTION;
    try expectEqual(false, p.take(&moved));
    try std.testing.expect(p.takeHeld() == null);

    var pen: sdl.Event = .{ .padding = @splat(0) };
    pen.pen_axis.which = 5;
    pen.pen_axis.window_id = 3;
    pen.type = sdl.EVENT_PEN_PROXIMITY_IN;
    try expectEqual(true, p.take(&pen));
    // It moves, and then tells how hard it is pressed.
    moved.motion.which = sdl.PEN_MOUSEID;
    moved.motion.x = 40;
    try expectEqual(true, p.take(&moved));
    pen.type = sdl.EVENT_PEN_AXIS;
    for ([_]f32{ 0.5, 20, -120, 0.7 }, 0..) |v, axis| {
        pen.pen_axis.axis = @intCast(axis);
        pen.pen_axis.value = v;
        try expectEqual(true, p.take(&pen));
    }
    var held = p.takeHeld().?;
    try expectEqual(40, held.event.motion.x);
    try expectEqual(event.Pen{ .pressure = 0.5, .tilt_x = 20, .tilt_y = -90 }, held.pen.?);
    try std.testing.expect(p.takeHeld() == null);
    // Pressed harder at the same place.
    pen.pen_axis.axis = 0;
    pen.pen_axis.value = 0.75;
    pen.pen_axis.x = 41;
    try expectEqual(true, p.take(&pen));
    held = p.takeHeld().?;
    try expectEqual(sdl.EVENT_MOUSE_MOTION, held.event.type);
    try expectEqual(3, held.event.motion.window_id);
    try expectEqual(41, held.event.motion.x);
    try expectEqual(0.75, held.pen.?.pressure);
    // Another one, and then the first one again, of which nothing is told that has not changed.
    pen.pen_axis.which = 6;
    pen.pen_axis.pen_state = sdl.PEN_INPUT_ERASER_TIP;
    pen.type = sdl.EVENT_PEN_PROXIMITY_IN;
    _ = p.take(&pen);
    moved.type = sdl.EVENT_MOUSE_BUTTON_DOWN;
    try expectEqual(true, p.take(&moved));
    held = p.takeHeld().?;
    try expectEqual(sdl.EVENT_MOUSE_BUTTON_DOWN, held.event.type);
    try expectEqual(event.Pen{ .is_eraser = true }, held.pen.?);
    pen.pen_axis.which = 5;
    pen.pen_axis.pen_state = 0;
    _ = p.take(&pen);
    try expectEqual(true, p.take(&moved));
    try expectEqual(event.Pen{ .pressure = 0.75, .tilt_x = 20, .tilt_y = -90 }, p.takeHeld().?.pen.?);
}

test watch {
    // Only then the library is there.
    if (@import("build_options").backend != .sdl3) return error.SkipZigTest;
    const expectEqual = std.testing.expectEqual;
    // Also if the environment wants another one: no window should show up.
    _ = sdl.SDL_SetHintWithPriority("SDL_VIDEO_DRIVER", "dummy", sdl.HINT_OVERRIDE);
    defer _ = sdl.SDL_ResetHint("SDL_VIDEO_DRIVER");
    const backend = create(std.testing.allocator) catch |err| switch (err) {
        error.NoDisplay => return error.SkipZigTest,
        else => return err,
    };
    app.init(std.testing.allocator, std.testing.io, .{ .backend = backend, .scale = 1 }) catch |err| {
        backend.vtable.deinit(backend.context);
        return if (err == error.NoFontFound) error.SkipZigTest else err;
    };
    defer app.deinit();
    const b = from(backend.context);
    const window: *Window = try .create(200, 100, "test");
    defer window.destroy();
    window.group.resizable = .all;
    try window.show();
    for (0..3) |_| try app.check();
    try expectEqual(200, window.surface.width);

    // As if the user drags the edge.
    const s = b.shown.items[0];
    try std.testing.expect(sdl.SDL_SetWindowSize(s.sdl_window, 260, 140));
    var e: sdl.Event = .{ .padding = @splat(0) };
    e.window.type = sdl.EVENT_WINDOW_EXPOSED;
    e.window.window_id = s.id;
    // Flitz changes the window itself.
    _ = watch(b, &e);
    try expectEqual(200, window.surface.width);
    b.is_looking = true;
    defer b.is_looking = false;
    // This one waits for its turn.
    e.type = sdl.EVENT_WINDOW_RESIZED;
    _ = watch(b, &e);
    try expectEqual(200, window.surface.width);
    e.type = sdl.EVENT_WINDOW_EXPOSED;
    _ = watch(b, &e);
    try expectEqual(260, window.surface.width);
    try expectEqual(140, window.surface.height);
    try std.testing.expect(b.is_looking);
    // A window that is gone.
    e.window.window_id = s.id + 100;
    _ = watch(b, &e);
}

test translate {
    const expectEqual = std.testing.expectEqual;
    try expectEqual(event.Key.char('a'), translate('a', false, "A"));
    try expectEqual(event.Key.escape, translate(27, false, ""));
    try expectEqual(event.Key.f12, translate(0x40000045, false, ""));
    // The keypad types digits or moves the cursor.
    try expectEqual(event.Key.home, translate(0x4000005f, false, ""));
    try expectEqual(@as(u32, 0xffb7), @backingInt(translate(0x4000005f, true, "7")));
    try expectEqual(event.Key.insert, translate(0x40000062, false, ""));
    try expectEqual(@as(u32, 0xffae), @backingInt(translate(0x40000063, true, ".")));
    try expectEqual(event.Key.none, translate(0x40000110, false, ""));
    try expectEqual(event.Key.f14, translate(0x40000069, false, ""));
    try expectEqual(event.Key.keypad_equal, translate(0x40000067, false, "="));
    try expectEqual(event.Key.help, translate(0x40000075, false, ""));
    try expectEqual(0x1f600, translate(0x1f600, false, "").character());
}

/// The few parts of SDL that are used.
const sdl = struct {
    const WindowId = u32;
    const PropertiesId = u32;
    const DisplayId = u32;
    const Window = opaque {};
    const Cursor = opaque {};
    const WindowSurface = opaque {};
    const Point = extern struct { x: c_int, y: c_int };
    const Rect = extern struct { x: c_int, y: c_int, w: c_int, h: c_int };

    const INIT_VIDEO: u32 = 0x20;
    const WINDOWPOS_UNDEFINED = 0x1FFF0000;
    const PIXELFORMAT_XRGB8888: c_uint = 0x16161804;
    const PIXELFORMAT_ARGB8888: c_uint = 0x16362004;
    /// Red comes first in memory.
    const PIXELFORMAT_RGBA32 = if (@import("builtin").cpu.arch.endian() == .little) 0x16762004 else 0x16462004;
    const PEEKEVENT: c_uint = 1;
    const GETEVENT: c_uint = 2;

    const CURSOR_DEFAULT: c_uint = 0;
    const CURSOR_TEXT: c_uint = 1;
    const CURSOR_WAIT: c_uint = 2;
    const CURSOR_CROSSHAIR: c_uint = 3;
    const CURSOR_NWSE_RESIZE: c_uint = 5;
    const CURSOR_NESW_RESIZE: c_uint = 6;
    const CURSOR_EW_RESIZE: c_uint = 7;
    const CURSOR_NS_RESIZE: c_uint = 8;
    const CURSOR_MOVE: c_uint = 9;
    const CURSOR_NOT_ALLOWED: c_uint = 10;
    const CURSOR_POINTER: c_uint = 11;

    const EVENT_QUIT = 0x100;
    const EVENT_WINDOW_FIRST = 0x202;
    const EVENT_WINDOW_EXPOSED = 0x204;
    const EVENT_WINDOW_MOVED = 0x205;
    const EVENT_WINDOW_RESIZED = 0x206;
    const EVENT_WINDOW_PIXEL_SIZE_CHANGED = 0x207;
    const EVENT_WINDOW_MINIMIZED = 0x209;
    const EVENT_WINDOW_MAXIMIZED = 0x20a;
    const EVENT_WINDOW_RESTORED = 0x20b;
    const EVENT_WINDOW_MOUSE_ENTER = 0x20c;
    const EVENT_WINDOW_MOUSE_LEAVE = 0x20d;
    const EVENT_WINDOW_FOCUS_GAINED = 0x20e;
    const EVENT_WINDOW_FOCUS_LOST = 0x20f;
    const EVENT_WINDOW_CLOSE_REQUESTED = 0x210;
    const EVENT_WINDOW_DISPLAY_SCALE_CHANGED = 0x214;
    const EVENT_WINDOW_ENTER_FULLSCREEN = 0x217;
    const EVENT_WINDOW_LEAVE_FULLSCREEN = 0x218;
    const EVENT_WINDOW_LAST = EVENT_WINDOW_LEAVE_FULLSCREEN;

    const WINDOW_FULLSCREEN = 0x1;
    const WINDOW_MINIMIZED = 0x40;
    const WINDOW_MAXIMIZED = 0x80;
    const EVENT_PEN_PROXIMITY_IN = 0x1300;
    const EVENT_PEN_AXIS = 0x1307;
    const PEN_INPUT_ERASER_TIP = 1 << 30;
    const PEN_MOUSEID: u32 = 0xfffffffe;
    const EVENT_KEY_DOWN = 0x300;
    const EVENT_KEY_UP = 0x301;
    const EVENT_TEXT_EDITING = 0x302;
    const EVENT_TEXT_INPUT = 0x303;
    const EVENT_MOUSE_MOTION = 0x400;
    const EVENT_MOUSE_BUTTON_DOWN = 0x401;
    const EVENT_MOUSE_BUTTON_UP = 0x402;
    const EVENT_MOUSE_WHEEL = 0x403;
    const EVENT_DROP_FILE = 0x1000;
    const EVENT_DROP_TEXT = 0x1001;
    const EVENT_DROP_BEGIN = 0x1002;
    const EVENT_DROP_COMPLETE = 0x1003;
    const EVENT_DROP_POSITION = 0x1004;

    /// Only its start.
    const DisplayMode = extern struct { display: DisplayId, format: c_uint, w: c_int, h: c_int, pixel_density: f32 };

    /// All events of a window start like this.
    const WindowEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        data1: i32,
        data2: i32,
    };
    const KeyboardEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        which: u32,
        scancode: c_uint,
        key: u32,
        mod: u16,
        raw: u16,
        down: bool,
        repeat: bool,
    };
    const TextInputEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        text: ?[*:0]const u8,
    };
    /// Counted in characters, or negative.
    const TextEditingEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        text: ?[*:0]const u8,
        start: i32,
        length: i32,
    };
    const MouseMotionEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        which: u32,
        state: u32,
        x: f32,
        y: f32,
        xrel: f32,
        yrel: f32,
    };
    const PenAxisEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        which: u32,
        pen_state: u32,
        x: f32,
        y: f32,
        axis: c_uint,
        value: f32,
    };
    const MouseButtonEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        which: u32,
        button: u8,
        down: bool,
        clicks: u8,
        padding: u8,
        x: f32,
        y: f32,
    };
    const MouseWheelEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        which: u32,
        x: f32,
        y: f32,
        direction: c_uint,
        mouse_x: f32,
        mouse_y: f32,
        integer_x: i32,
        integer_y: i32,
    };
    const DropEvent = extern struct {
        type: u32,
        reserved: u32,
        timestamp: u64,
        window_id: WindowId,
        x: f32,
        y: f32,
        source: ?[*:0]const u8,
        data: ?[*:0]const u8,
    };
    const Event = extern union {
        type: u32,
        drop: DropEvent,
        window: WindowEvent,
        key: KeyboardEvent,
        text: TextInputEvent,
        editing: TextEditingEvent,
        motion: MouseMotionEvent,
        button: MouseButtonEvent,
        wheel: MouseWheelEvent,
        pen_axis: PenAxisEvent,
        padding: [128]u8,
    };

    const GpuTextureInfo = extern struct {
        type: c_uint = 0,
        /// B8G8R8A8_UNORM
        format: c_uint = 12,
        /// COLOR_TARGET
        usage: u32 = 2,
        width: u32,
        height: u32,
        layers: u32 = 1,
        levels: u32 = 1,
        samples: c_uint = 0,
        props: PropertiesId = 0,
    };
    const GpuTransferBufferInfo = extern struct {
        /// DOWNLOAD
        usage: c_uint = 1,
        size: u32,
        props: PropertiesId = 0,
    };
    const GpuTransfer = extern struct { transfer_buffer: *anyopaque, offset: u32 = 0, pixels_per_row: u32, rows_per_layer: u32 };
    const GpuRegion = extern struct { texture: *anyopaque, level: u32 = 0, layer: u32 = 0, x: u32 = 0, y: u32 = 0, z: u32 = 0, w: u32, h: u32, d: u32 = 1 };
    comptime {
        // As in SDL_gpu.h.
        std.debug.assert(@sizeOf(GpuTextureInfo) == 36 and @sizeOf(GpuTransferBufferInfo) == 12);
        if (@sizeOf(usize) == 8) std.debug.assert(@sizeOf(GpuTransfer) == 24 and @sizeOf(GpuRegion) == 40);
    }
    extern fn SDL_CreateGPUDevice(u32, bool, ?[*:0]const u8) ?*anyopaque;
    extern fn SDL_DestroyGPUDevice(*anyopaque) void;
    extern fn SDL_CreateGPUTexture(*anyopaque, *const GpuTextureInfo) ?*anyopaque;
    extern fn SDL_ReleaseGPUTexture(*anyopaque, *anyopaque) void;
    extern fn SDL_CreateGPUTransferBuffer(*anyopaque, *const GpuTransferBufferInfo) ?*anyopaque;
    extern fn SDL_ReleaseGPUTransferBuffer(*anyopaque, *anyopaque) void;
    extern fn SDL_AcquireGPUCommandBuffer(*anyopaque) ?*anyopaque;
    extern fn SDL_BeginGPUCopyPass(*anyopaque) ?*anyopaque;
    extern fn SDL_DownloadFromGPUTexture(*anyopaque, *const GpuRegion, *const GpuTransfer) void;
    extern fn SDL_EndGPUCopyPass(*anyopaque) void;
    extern fn SDL_SubmitGPUCommandBuffer(*anyopaque) bool;
    extern fn SDL_SubmitGPUCommandBufferAndAcquireFence(*anyopaque) ?*anyopaque;
    extern fn SDL_WaitForGPUFences(*anyopaque, bool, [*]const *anyopaque, u32) bool;
    extern fn SDL_ReleaseGPUFence(*anyopaque, *anyopaque) void;
    extern fn SDL_MapGPUTransferBuffer(*anyopaque, *anyopaque, bool) ?[*]u32;
    extern fn SDL_UnmapGPUTransferBuffer(*anyopaque, *anyopaque) void;

    extern fn SDL_SetHint([*:0]const u8, [*:0]const u8) bool;
    const HINT_OVERRIDE: c_uint = 2;
    extern fn SDL_SetHintWithPriority([*:0]const u8, [*:0]const u8, c_uint) bool;
    extern fn SDL_ResetHint([*:0]const u8) bool;
    extern fn SDL_SetMainReady() void;
    extern fn SDL_InitSubSystem(u32) bool;
    extern fn SDL_QuitSubSystem(u32) void;
    extern fn SDL_GetCurrentVideoDriver() ?[*:0]const u8;

    const DialogFileFilter = extern struct { name: [*:0]const u8, pattern: [*:0]const u8 };
    const DialogFileCallback = fn (?*anyopaque, ?[*:null]const ?[*:0]const u8, c_int) callconv(.c) void;
    extern fn SDL_ShowFileDialogWithProperties(c_uint, *const DialogFileCallback, ?*anyopaque, PropertiesId) void;

    extern fn SDL_CreateProperties() PropertiesId;
    extern fn SDL_DestroyProperties(PropertiesId) void;
    extern fn SDL_SetPointerProperty(PropertiesId, [*:0]const u8, ?*anyopaque) bool;
    extern fn SDL_SetStringProperty(PropertiesId, [*:0]const u8, [*:0]const u8) bool;
    extern fn SDL_SetNumberProperty(PropertiesId, [*:0]const u8, i64) bool;
    extern fn SDL_SetBooleanProperty(PropertiesId, [*:0]const u8, bool) bool;
    extern fn SDL_GetBooleanProperty(PropertiesId, [*:0]const u8, bool) bool;

    extern fn SDL_GetNumberProperty(PropertiesId, [*:0]const u8, i64) i64;
    extern fn SDL_GetStringProperty(PropertiesId, [*:0]const u8, ?[*:0]const u8) ?[*:0]const u8;
    extern fn SDL_GetWindowProperties(*sdl.Window) PropertiesId;

    extern fn SDL_CreateWindowWithProperties(PropertiesId) ?*sdl.Window;
    extern fn SDL_DestroyWindow(*sdl.Window) void;
    extern fn SDL_GetWindowID(*sdl.Window) WindowId;
    extern fn SDL_GetWindowFlags(*sdl.Window) u64;
    extern fn SDL_MinimizeWindow(*sdl.Window) bool;
    extern fn SDL_MaximizeWindow(*sdl.Window) bool;
    extern fn SDL_RestoreWindow(*sdl.Window) bool;
    extern fn SDL_SetWindowFullscreen(*sdl.Window, bool) bool;
    extern fn SDL_SetWindowIcon(*sdl.Window, *WindowSurface) bool;
    extern fn SDL_ShowWindow(*sdl.Window) bool;
    extern fn SDL_RaiseWindow(*sdl.Window) bool;
    extern fn SDL_SetWindowTitle(*sdl.Window, [*:0]const u8) bool;
    extern fn SDL_SetWindowResizable(*sdl.Window, bool) bool;
    extern fn SDL_SetWindowMinimumSize(*sdl.Window, c_int, c_int) bool;
    extern fn SDL_SetWindowMaximumSize(*sdl.Window, c_int, c_int) bool;
    extern fn SDL_SetWindowPosition(*sdl.Window, c_int, c_int) bool;
    extern fn SDL_GetWindowPosition(*sdl.Window, *c_int, *c_int) bool;
    extern fn SDL_SetWindowSize(*sdl.Window, c_int, c_int) bool;
    extern fn SDL_GetWindowSize(*sdl.Window, *c_int, *c_int) bool;
    extern fn SDL_GetWindowSizeInPixels(*sdl.Window, *c_int, *c_int) bool;
    extern fn SDL_GetDisplayForWindow(*sdl.Window) DisplayId;
    extern fn SDL_GetWindowDisplayScale(*sdl.Window) f32;
    extern fn SDL_GetPrimaryDisplay() DisplayId;
    extern fn SDL_GetDisplays(*c_int) ?[*]DisplayId;
    extern fn SDL_GetDisplayBounds(DisplayId, *Rect) bool;
    extern fn SDL_GetDisplayContentScale(DisplayId) f32;
    extern fn SDL_GetDesktopDisplayMode(DisplayId) ?*const DisplayMode;
    extern fn SDL_GetDisplayForPoint(*const Point) DisplayId;
    extern fn SDL_GetDisplayUsableBounds(DisplayId, *Rect) bool;

    extern fn SDL_GetWindowSurface(*sdl.Window) ?*WindowSurface;
    extern fn SDL_UpdateWindowSurfaceRects(*sdl.Window, *const Rect, c_int) bool;
    extern fn SDL_CreateSurfaceFrom(c_int, c_int, c_uint, *anyopaque, c_int) ?*WindowSurface;
    extern fn SDL_DestroySurface(*WindowSurface) void;
    extern fn SDL_DuplicateSurface(*WindowSurface) ?*WindowSurface;
    extern fn SDL_SetSurfaceBlendMode(*WindowSurface, u32) bool;
    extern fn SDL_SetWindowShape(*sdl.Window, *WindowSurface) bool;
    extern fn SDL_GetSurfaceProperties(*WindowSurface) PropertiesId;
    extern fn SDL_BlitSurface(*WindowSurface, *const Rect, *WindowSurface, *const Rect) bool;

    extern fn SDL_SetClipboardText([*:0]const u8) bool;
    extern fn SDL_GetClipboardText() ?[*:0]u8;
    extern fn SDL_SetPrimarySelectionText([*:0]const u8) bool;
    extern fn SDL_GetPrimarySelectionText() ?[*:0]u8;
    extern fn SDL_free(?*anyopaque) void;

    extern fn SDL_StartTextInput(*sdl.Window) bool;
    extern fn SDL_ClearComposition(*sdl.Window) bool;
    extern fn SDL_SetTextInputArea(*sdl.Window, *const sdl.Rect, c_int) bool;
    extern fn SDL_GetModState() u16;
    extern fn SDL_GetMouseState(*f32, *f32) u32;
    extern fn SDL_WarpMouseGlobal(f32, f32) bool;
    extern fn SDL_GetGlobalMouseState(?*f32, ?*f32) u32;
    extern fn SDL_GetMouseFocus() ?*sdl.Window;
    extern fn SDL_CreateSystemCursor(c_uint) ?*Cursor;
    extern fn SDL_SetCursor(*Cursor) bool;
    extern fn SDL_CreateColorCursor(*WindowSurface, c_int, c_int) ?*Cursor;
    extern fn SDL_DestroyCursor(*Cursor) void;
    extern fn SDL_AddSurfaceAlternateImage(*WindowSurface, *WindowSurface) bool;
    extern fn SDL_ShowCursor() bool;
    extern fn SDL_HideCursor() bool;
    extern fn SDL_CaptureMouse(bool) bool;
    extern fn SDL_GetTicks() u64;
    extern fn SDL_LoadObject([*:0]const u8) ?*anyopaque;
    extern fn SDL_UnloadObject(*anyopaque) void;
    extern fn SDL_LoadFunction(*anyopaque, [*:0]const u8) ?*const fn () callconv(.c) void;
    extern fn SDL_GetPointerProperty(PropertiesId, [*:0]const u8, ?*anyopaque) ?*anyopaque;

    extern fn SDL_RegisterEvents(c_int) u32;
    extern fn SDL_PushEvent(*Event) bool;
    const EventFilter = fn (?*anyopaque, *Event) callconv(.c) bool;
    extern fn SDL_GetWindowBordersSize(*sdl.Window, ?*c_int, ?*c_int, ?*c_int, ?*c_int) bool;
    extern fn SDL_AddEventWatch(*const EventFilter, ?*anyopaque) bool;
    extern fn SDL_RemoveEventWatch(*const EventFilter, ?*anyopaque) void;
    extern fn SDL_PumpEvents() void;
    extern fn SDL_PollEvent(*Event) bool;
    extern fn SDL_WaitEventTimeout(*Event, i32) bool;
    extern fn SDL_PeepEvents([*]Event, c_int, c_uint, u32, u32) c_int;
};
