// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What reading or writing would do on Windows, where poll() is only for the sockets of Winsock. Those of Zig are made without it.
//! For app.addFile().

const std = @import("std");
const windows = std.os.windows;
const app = @import("app.zig");
const FileEvents = app.FileEvents;
const HANDLE = windows.HANDLE;
const ntdll = windows.ntdll;

/// Which of them would not have to wait. Null if the handle was closed. Never waits itself.
pub fn look(file: HANDLE, wanted: FileEvents) ?FileEvents {
    var block: windows.IO_STATUS_BLOCK = undefined;
    var device: windows.FILE.FS_DEVICE_INFORMATION = undefined;
    switch (ntdll.NtQueryVolumeInformationFile(file, &block, &device, @sizeOf(@TypeOf(device)), .Device)) {
        .SUCCESS => switch (device.DeviceType.FileDevice) {
            .DISK, .DISK_FILE_SYSTEM, .CD_ROM, .CD_ROM_FILE_SYSTEM, .NETWORK_FILE_SYSTEM, .NULL => return wanted,
            else => {},
        },
        .INVALID_HANDLE, .OBJECT_TYPE_MISMATCH => return null,
        // Some drivers do not know this.
        else => {},
    }
    const ready = lookAtConsole(file) orelse lookAtPipe(file) orelse lookAtSocket(file, wanted) orelse
        // Such as a serial port. Trying is all that can be done.
        FileEvents{ .read = true, .write = true };
    return .{ .read = wanted.read and ready.read, .write = wanted.write and ready.write };
}

// Consoles

const Input = extern struct {
    type: u16,
    what: extern union {
        key: extern struct { down: i32 align(4), repeat: u16, key: u16, scan: u16, char: u16, state: u32 },
        other: [4]u32,
    },

    const key_event = 1;
};

const line_input = 2;

extern "kernel32" fn GetConsoleMode(console: HANDLE, mode: *u32) callconv(.winapi) i32;
extern "kernel32" fn GetNumberOfConsoleInputEvents(console: HANDLE, count: *u32) callconv(.winapi) i32;
extern "kernel32" fn PeekConsoleInputW(console: HANDLE, buffer: [*]Input, length: u32, count: *u32) callconv(.winapi) i32;

/// Null if it is none.
fn lookAtConsole(file: HANDLE) ?FileEvents {
    var mode: u32 = 0;
    if (GetConsoleMode(file, &mode) == 0) return null;
    var count: u32 = 0;
    // One for writing has no input.
    if (GetNumberOfConsoleInputEvents(file, &count) == 0) return .{ .write = true };
    if (count == 0) return .{};
    const all = app.gpa.alloc(Input, count) catch return .{};
    defer app.gpa.free(all);
    if (PeekConsoleInputW(file, all.ptr, count, &count) == 0) return .{};
    for (all[0..count]) |e| {
        if (e.type != Input.key_event or e.what.key.down == 0) continue;
        // Reading waits for the whole line, unless that was turned off.
        const char = e.what.key.char;
        if (char == '\r' or (char != 0 and mode & line_input == 0)) return .{ .read = true };
    }
    return .{};
}

// Pipes

const PipeInformation = extern struct {
    type: u32,
    configuration: u32,
    most_instances: u32,
    instances: u32,
    in_quota: u32,
    readable: u32,
    out_quota: u32,
    writable: u32,
    state: enum(u32) { disconnected = 1, listening = 2, connected = 3, closing = 4, _ },
    end: u32,
};

/// Null if it is none.
fn lookAtPipe(file: HANDLE) ?FileEvents {
    var block: windows.IO_STATUS_BLOCK = undefined;
    var pipe: PipeInformation = undefined;
    if (ntdll.NtQueryInformationFile(file, &block, &pipe, @sizeOf(PipeInformation), .PipeLocal) != .SUCCESS) return null;
    return switch (pipe.state) {
        .listening => .{},
        .connected => .{ .read = 0 < pipe.readable, .write = 0 < pipe.writable },
        // Both tell about it at once.
        else => .{ .read = true, .write = true },
    };
}

// Sockets

const Poll = extern struct {
    /// Not at all.
    timeout: i64 = 0,
    count: u32 = 1,
    exclusive: u32 = 0,
    socket: HANDLE,
    events: Events,
    status: i32 = 0,

    const Events = packed struct(u32) {
        receive: bool = false,
        urgent: bool = false,
        send: bool = false,
        disconnect: bool = false,
        abort: bool = false,
        close: bool = false,
        connect: bool = false,
        accept: bool = false,
        connect_failed: bool = false,
        unused: u23 = 0,
    };
};

/// Null if it is none.
fn lookAtSocket(file: HANDLE, wanted: FileEvents) ?FileEvents {
    var poll: Poll = .{ .socket = file, .events = .{
        .receive = wanted.read,
        .accept = wanted.read,
        .disconnect = wanted.read,
        .send = wanted.write,
        .abort = true,
        .close = true,
        .connect_failed = true,
    } };
    // What is asked for is only valid as long as this function runs.
    var done: HANDLE = undefined;
    if (ntdll.NtCreateEvent(&done, .{ .STANDARD = .{ .SYNCHRONIZE = true }, .SPECIFIC = .{ .bits = 3 } }, null, .Notification, .FALSE) != .SUCCESS) return .{};
    defer windows.CloseHandle(done);
    var block: windows.IO_STATUS_BLOCK = undefined;
    var status = ntdll.NtDeviceIoControlFile(file, done, null, null, &block, windows.IOCTL.AFD.POLL, &poll, @sizeOf(Poll), &poll, @sizeOf(Poll));
    if (status == .PENDING) {
        while (ntdll.NtWaitForSingleObject(done, .FALSE, null) != .SUCCESS) {}
        status = block.u.Status;
    }
    switch (status) {
        .SUCCESS => {},
        .TIMEOUT => return .{},
        else => return null,
    }
    if (poll.count == 0) return .{};
    const e = poll.events;
    const failed = e.abort or e.close or e.connect_failed;
    return .{ .read = failed or e.receive or e.accept or e.disconnect, .write = failed or e.send };
}
