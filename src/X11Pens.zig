// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The pens of tablets, for X11. Each is a device of its own in XInput 2, and the mouse follows it. What the window gets
//! from the mouse stays as it is. Just before that, and with the same time, the pen tells how it is held.

const std = @import("std");
const event = @import("event.zig");
const X11Pens = @This();

const Display = anyopaque;
const Id = c_ulong;

functions: ?Functions = null,
/// What the events of XInput have as their extension.
opcode: c_int = 0,
list: [8]Pen = undefined,
count: usize = 0,
/// Which one told something last, and when.
last: usize = 0,
time: c_ulong = 0,

const Pen = struct {
    id: c_int,
    /// The numbers of its axes.
    pressure: Axis,
    tilt_x: ?c_int = null,
    tilt_y: ?c_int = null,
    now: event.Pen,

    const Axis = struct { number: c_int, min: f64, max: f64 };

    /// Only what is in there has changed.
    fn update(p: *Pen, v: *const ValuatorState) void {
        p.set(
            v.get(p.pressure.number),
            if (p.tilt_x) |n| v.get(n) else null,
            if (p.tilt_y) |n| v.get(n) else null,
        );
    }

    fn set(p: *Pen, pressure: ?f64, tilt_x: ?f64, tilt_y: ?f64) void {
        if (pressure) |v| p.now.pressure = @floatCast(std.math.clamp((v - p.pressure.min) / (p.pressure.max - p.pressure.min), 0, 1));
        // The drivers give degrees.
        if (tilt_x) |v| p.now.tilt_x = @floatCast(std.math.clamp(v, -90, 90));
        if (tilt_y) |v| p.now.tilt_y = @floatCast(std.math.clamp(v, -90, 90));
    }
};

/// Without libXi, or a server that knows it, there are no pens.
pub fn open(p: *X11Pens, display: *Display, root: Id) void {
    var unused: [2]c_int = undefined;
    if (XQueryExtension(display, "XInputExtension", &p.opcode, &unused[0], &unused[1]) == 0) return;
    var library = for ([_][]const u8{ "libXi.so.6", "libXi.so" }) |name| {
        break std.DynLib.open(name) catch continue;
    } else return;
    const f: Functions = .{
        .queryVersion = library.lookup(*const QueryVersion, "XIQueryVersion") orelse return,
        .queryDevice = library.lookup(*const QueryDevice, "XIQueryDevice") orelse return,
        .freeDeviceInfo = library.lookup(*const FreeDeviceInfo, "XIFreeDeviceInfo") orelse return,
        .selectEvents = library.lookup(*const SelectEvents, "XISelectEvents") orelse return,
    };
    var version: [2]c_int = .{ 2, 0 };
    if (f.queryVersion(display, &version[0], &version[1]) != 0) return;
    p.functions = f;
    // When one is plugged in.
    var bits = [_]u8{ 0, 1 << hierarchy_changed - 8 };
    _ = f.selectEvents(display, root, &.{ .device = all_devices, .len = bits.len, .bits = &bits }, 1);
    p.find(display);
}

fn find(p: *X11Pens, display: *Display) void {
    const f = p.functions orelse return;
    p.count = 0;
    p.time = 0;
    var n: c_int = 0;
    const devices = f.queryDevice(display, all_devices, &n) orelse return;
    defer f.freeDeviceInfo(devices);
    const names = [_][*:0]const u8{ "Abs Pressure", "Abs Tilt X", "Abs Tilt Y" };
    var labels: [names.len]Id = undefined;
    for (names, &labels) |name, *label| label.* = XInternAtom(display, name, 0);
    for (devices[0..@intCast(n)]) |*d| {
        if (p.count == p.list.len) break;
        p.list[p.count] = penOf(d, labels) orelse continue;
        p.count += 1;
    }
}

/// What tells how hard it is pressed, unless it is a finger.
fn penOf(d: *const DeviceInfo, labels: [3]Id) ?Pen {
    if (d.enabled == 0 or (d.use != slave_pointer and d.use != floating_slave)) return null;
    var axes: [3]?*const ValuatorInfo = @splat(null);
    for (d.classes[0..@intCast(d.num_classes)]) |class| switch (class.type) {
        touch_class => return null,
        valuator_class => {
            const v: *const ValuatorInfo = @ptrCast(@alignCast(class));
            for (labels, &axes) |label, *axis| if (label == v.label) {
                axis.* = v;
            };
        },
        else => {},
    };
    const pressure = axes[0] orelse return null;
    if (pressure.max <= pressure.min) return null;
    var pen: Pen = .{
        .id = d.id,
        .pressure = .{ .number = pressure.number, .min = pressure.min, .max = pressure.max },
        .tilt_x = if (axes[1]) |v| v.number else null,
        .tilt_y = if (axes[2]) |v| v.number else null,
        // There is nothing better to tell it from.
        .now = .{ .is_eraser = std.ascii.findIgnoreCase(std.mem.span(d.name), "eraser") != null },
    };
    // It may be in use already.
    pen.set(pressure.value, if (axes[1]) |v| v.value else null, if (axes[2]) |v| v.value else null);
    return pen;
}

/// For each window that gets events from the mouse, and again if others were found.
pub fn select(p: *const X11Pens, display: *Display, window: Id) void {
    const f = p.functions orelse return;
    var bits = [_]u8{1 << button_press | 1 << button_release | 1 << motion};
    for (p.list[0..p.count]) |pen|
        _ = f.selectEvents(display, window, &.{ .device = pen.id, .len = bits.len, .bits = &bits }, 1);
}

/// For events of the type GenericEvent. True if there may be other pens now.
pub fn take(p: *X11Pens, display: *Display, e: *Cookie) bool {
    if (p.functions == null or e.extension != p.opcode) return false;
    if (e.evtype == hierarchy_changed) {
        p.find(display);
        return true;
    }
    if (e.evtype != motion and e.evtype != button_press and e.evtype != button_release) return false;
    if (XGetEventData(display, e) == 0) return false;
    defer XFreeEventData(display, e);
    p.update(@ptrCast(@alignCast(e.data.?)));
    return false;
}

fn update(p: *X11Pens, e: *const DeviceEvent) void {
    for (p.list[0..p.count], 0..) |*pen, i| if (pen.id == e.device) {
        pen.update(&e.valuators);
        p.last = i;
        p.time = e.time;
    };
}

/// The one that an event of the mouse with this time is from. Null if it is from something else.
pub fn at(p: *const X11Pens, time: c_ulong) ?event.Pen {
    return if (0 < p.count and p.time != 0 and p.time == time) p.list[p.last].now else null;
}

// The few parts of Xlib and libXi that are used.

const Functions = struct {
    queryVersion: *const QueryVersion,
    queryDevice: *const QueryDevice,
    freeDeviceInfo: *const FreeDeviceInfo,
    selectEvents: *const SelectEvents,
};
const QueryVersion = fn (*Display, *c_int, *c_int) callconv(.c) c_int;
const QueryDevice = fn (*Display, c_int, *c_int) callconv(.c) ?[*]DeviceInfo;
const FreeDeviceInfo = fn ([*]DeviceInfo) callconv(.c) void;
const SelectEvents = fn (*Display, Id, *const EventMask, c_int) callconv(.c) c_int;
extern fn XQueryExtension(*Display, [*:0]const u8, *c_int, *c_int, *c_int) c_int;
extern fn XInternAtom(*Display, [*:0]const u8, c_int) Id;
extern fn XGetEventData(*Display, *Cookie) c_int;
extern fn XFreeEventData(*Display, *Cookie) void;

const all_devices = 0;
const slave_pointer = 3;
const floating_slave = 5;
const valuator_class = 2;
const touch_class = 8;
const button_press = 4;
const button_release = 5;
const motion = 6;
const hierarchy_changed = 11;

const EventMask = extern struct { device: c_int, len: c_int, bits: [*]u8 };
const AnyClass = extern struct { type: c_int, source: c_int };
const ValuatorInfo = extern struct {
    type: c_int = valuator_class,
    source: c_int = 0,
    number: c_int,
    label: Id,
    min: f64,
    max: f64,
    value: f64 = 0,
    resolution: c_int = 0,
    mode: c_int = 1,
};
const DeviceInfo = extern struct {
    id: c_int,
    name: [*:0]const u8,
    use: c_int,
    attachment: c_int,
    enabled: c_int,
    num_classes: c_int,
    classes: [*]const *const AnyClass,
};
pub const Cookie = extern struct {
    type: c_int,
    serial: c_ulong,
    send_event: c_int,
    display: ?*Display,
    extension: c_int,
    evtype: c_int,
    cookie: c_uint,
    data: ?*anyopaque,
};
const Bits = extern struct { len: c_int, bits: ?[*]const u8 };
const ValuatorState = extern struct {
    len: c_int,
    bits: [*]const u8,
    /// Only of those whose bit is set.
    values: [*]const f64,

    fn get(v: *const ValuatorState, number: c_int) ?f64 {
        if (8 * v.len <= number) return null;
        var place: usize = 0;
        for (0..@intCast(number + 1)) |i| {
            const is_there = v.bits[i / 8] >> @intCast(i % 8) & 1 != 0;
            if (i == number) return if (is_there) v.values[place] else null;
            place += @intFromBool(is_there);
        }
        unreachable;
    }
};
const DeviceEvent = extern struct {
    type: c_int,
    serial: c_ulong,
    send_event: c_int,
    display: ?*Display,
    extension: c_int,
    evtype: c_int,
    time: c_ulong,
    device: c_int,
    source: c_int,
    detail: c_int,
    root: Id,
    window: Id,
    child: Id,
    root_x: f64,
    root_y: f64,
    x: f64,
    y: f64,
    flags: c_int,
    buttons: Bits,
    valuators: ValuatorState,
    // The modifiers follow, which the mouse has, too.
};

test X11Pens {
    const expectEqual = std.testing.expectEqual;
    const labels = [3]Id{ 70, 71, 72 };
    const axes = [_]ValuatorInfo{
        .{ .number = 0, .label = 1, .min = 0, .max = 1000 },
        .{ .number = 1, .label = 2, .min = 0, .max = 1000 },
        .{ .number = 2, .label = 70, .min = 100, .max = 2100 },
        .{ .number = 8, .label = 71, .min = -64, .max = 64 },
        .{ .number = 9, .label = 72, .min = -64, .max = 64, .value = 12 },
    };
    var classes: [axes.len + 1]*const AnyClass = undefined;
    for (&axes, classes[0..axes.len]) |*a, *c| c.* = @ptrCast(a);
    classes[axes.len] = &.{ .type = touch_class, .source = 0 };
    var device: DeviceInfo = .{ .id = 12, .name = "Some Pen Eraser (0x1)", .use = slave_pointer, .attachment = 2, .enabled = 1, .num_classes = axes.len, .classes = &classes };
    var p: X11Pens = .{ .count = 2 };
    p.list[0] = penOf(&device, labels).?;
    try expectEqual(event.Pen{ .is_eraser = true, .tilt_y = 12 }, p.list[0].now);
    device.id = 13;
    device.name = "Some Pen";
    p.list[1] = penOf(&device, labels).?;
    // Fingers, a mouse, and what is switched off or no device of its own.
    device.num_classes += 1;
    try expectEqual(null, penOf(&device, labels));
    device.num_classes = 2;
    try expectEqual(null, penOf(&device, labels));
    device.num_classes = axes.len;
    device.enabled = 0;
    try expectEqual(null, penOf(&device, labels));
    device.enabled = 1;
    device.use = 1;
    try expectEqual(null, penOf(&device, labels));

    try expectEqual(null, p.at(0));
    var e: DeviceEvent = std.mem.zeroes(DeviceEvent);
    e.device = 13;
    e.time = 500;
    // The place, the pressure and the second tilt.
    e.valuators = .{ .len = 2, .bits = &.{ 0b111, 0b10 }, .values = &.{ 5, 6, 600, -30 } };
    p.update(&e);
    try expectEqual(event.Pen{ .pressure = 0.25, .tilt_y = -30 }, p.at(500).?);
    // The mouse.
    try expectEqual(null, p.at(501));
    // Only what has changed is there, and nothing is outside of its limits.
    e.time = 510;
    e.valuators = .{ .len = 1, .bits = &.{0b100}, .values = &.{9999} };
    p.update(&e);
    try expectEqual(event.Pen{ .pressure = 1, .tilt_y = -30 }, p.at(510).?);
    e.device = 12;
    e.time = 520;
    p.update(&e);
    try expectEqual(event.Pen{ .pressure = 1, .tilt_y = 12, .is_eraser = true }, p.at(520).?);
    // Another device.
    e.device = 3;
    e.time = 530;
    p.update(&e);
    try expectEqual(null, p.at(530));
}
