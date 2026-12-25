// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! The file dialog of the desktop, which programs ask for with D-Bus: org.freedesktop.portal.FileChooser. GNOME, KDE and
//! others show their own. For backends on Linux and BSD.
//!
//! The library for D-Bus is only loaded when the user is asked, and nothing here waits for an answer.

const std = @import("std");
const app = @import("app.zig");
const files = @import("files.zig");
const platform = @import("platform.zig");
const FileChooser = @import("FileChooser.zig");
const Portal = @This();

const Error = platform.Error;

const service = "org.freedesktop.portal.Desktop";
/// Until the portal says that it is going to ask. It may have to be started for that.
const patience = 15;

gpa: std.mem.Allocator,
dbus: Dbus,
/// Only for this question: the portal closes the dialog when the connection ends.
connection: *Dbus.Connection,
fd: c_int,
/// Of the question.
serial: u32 = 0,
/// Null until the portal has told how it calls this.
request: ?[]u8 = null,
answered: bool = false,
/// To find the one that was chosen.
filters: []const FileChooser.Filter,

/// The window is what the portal calls "parent_window". Null if there is no portal. close() it later.
pub fn open(gpa: std.mem.Allocator, question: *const platform.FileQuestion, window: []const u8) Error!?*Portal {
    if (!hasBus()) return null;
    const dbus = Dbus.load() orelse return null;
    const connection = dbus.dbus_bus_get_private(Dbus.BUS_SESSION, null) orelse return null;
    // Or else the program ends together with the bus.
    dbus.dbus_connection_set_exit_on_disconnect(connection, 0);
    var fd: c_int = -1;
    if (dbus.dbus_connection_get_unix_fd(connection, &fd) == 0) {
        dbus.dbus_connection_close(connection);
        dbus.dbus_connection_unref(connection);
        return null;
    }
    const p = gpa.create(Portal) catch |err| {
        dbus.dbus_connection_close(connection);
        dbus.dbus_connection_unref(connection);
        return err;
    };
    p.* = .{ .gpa = gpa, .dbus = dbus, .connection = connection, .fd = fd, .filters = question.filters };
    errdefer p.close();
    // Before the question, so that no answer is missed.
    dbus.dbus_bus_add_match(connection, "type='signal',sender='" ++ service ++ "',interface='org.freedesktop.portal.Request',member='Response'", null);
    dbus.dbus_bus_add_match(connection, "type='signal',sender='org.freedesktop.DBus',interface='org.freedesktop.DBus',member='NameOwnerChanged',arg0='" ++ service ++ "'", null);
    try p.send(question, window);
    dbus.dbus_connection_flush(connection);
    try app.addFile(fd, .{ .read = true }, .{ .function = readable, .data = p });
    // Something may have been read already.
    try app.addTimeout(0, .{ .function = look, .data = p });
    try app.addTimeout(patience, .{ .function = giveUp, .data = p });
    return p;
}

pub fn close(p: *Portal) void {
    p.stop();
    if (p.request) |r| p.gpa.free(r);
    p.dbus.dbus_connection_close(p.connection);
    p.dbus.dbus_connection_unref(p.connection);
    p.gpa.destroy(p);
}

fn stop(p: *Portal) void {
    app.removeFile(p.fd, .{ .read = true });
    app.removeTimeout(.{ .function = look, .data = p });
    app.removeTimeout(.{ .function = giveUp, .data = p });
}

fn finish(p: *Portal, answer: platform.FileAnswer) void {
    if (p.answered) return;
    p.answered = true;
    p.stop();
    FileChooser.answer(answer);
}

/// Without one the library would start its own, where nothing is going to answer.
fn hasBus() bool {
    if (std.c.getenv("DBUS_SESSION_BUS_ADDRESS")) |address| return address[0] != 0;
    const directory = std.c.getenv("XDG_RUNTIME_DIR") orelse return false;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    const path = std.fmt.bufPrint(&buffer, "{s}/bus", .{std.mem.span(directory)}) catch return false;
    return files.kindOf(app.io, path) == .other;
}

// What arrives

fn readable(_: std.posix.fd_t, data: ?*anyopaque) void {
    look(data);
}

fn giveUp(data: ?*anyopaque) void {
    const p: *Portal = @ptrCast(@alignCast(data.?));
    p.finish(.failed);
}

fn look(data: ?*anyopaque) void {
    const p: *Portal = @ptrCast(@alignCast(data.?));
    const d = &p.dbus;
    _ = d.dbus_connection_read_write(p.connection, 0);
    while (!p.answered) {
        const m = d.dbus_connection_pop_message(p.connection) orelse break;
        defer d.dbus_message_unref(m);
        p.take(m) catch |err| {
            app.fail(err);
            p.finish(.canceled);
        };
    }
    if (d.dbus_connection_get_is_connected(p.connection) == 0) p.finish(.failed);
}

fn take(p: *Portal, m: *Dbus.Message) error{OutOfMemory}!void {
    const d = &p.dbus;
    switch (d.dbus_message_get_type(m)) {
        Dbus.MESSAGE_ERROR => if (d.dbus_message_get_reply_serial(m) == p.serial) p.finish(.failed),
        Dbus.MESSAGE_METHOD_RETURN => {
            if (d.dbus_message_get_reply_serial(m) != p.serial) return;
            var i: Dbus.Iter = undefined;
            if (d.dbus_message_iter_init(m, &i) == 0) return p.finish(.failed);
            const path = d.text(&i) orelse return p.finish(.failed);
            p.request = try p.gpa.dupe(u8, path);
            // From here on it is up to the user.
            app.removeTimeout(.{ .function = giveUp, .data = p });
        },
        Dbus.MESSAGE_SIGNAL => if (d.dbus_message_is_signal(m, "org.freedesktop.portal.Request", "Response") != 0) {
            const path = std.mem.span(d.dbus_message_get_path(m) orelse return);
            // The portal answers the call before it asks the user.
            if (!std.mem.eql(u8, path, p.request orelse return)) return;
            try p.takeResponse(m);
        } else if (d.dbus_message_is_signal(m, "org.freedesktop.DBus", "NameOwnerChanged") != 0) {
            var i: Dbus.Iter = undefined;
            if (d.dbus_message_iter_init(m, &i) == 0) return;
            _ = d.dbus_message_iter_next(&i);
            // Whom it had before. It is gone, and the dialog with it.
            if (d.text(&i)) |old| if (0 < old.len) p.finish(.failed);
        },
        else => {},
    }
}

/// A number, and then a list of names with values.
fn takeResponse(p: *Portal, m: *Dbus.Message) error{OutOfMemory}!void {
    const d = &p.dbus;
    var i: Dbus.Iter = undefined;
    if (d.dbus_message_iter_init(m, &i) == 0 or d.dbus_message_iter_get_arg_type(&i) != 'u') return p.finish(.failed);
    var response: u32 = 0;
    d.dbus_message_iter_get_basic(&i, &response);
    // 1 is for the button, and 2 for all else, such as a dialog that was closed.
    if (response != 0) return p.finish(.canceled);
    if (d.dbus_message_iter_next(&i) == 0 or d.dbus_message_iter_get_arg_type(&i) != 'a') return p.finish(.failed);

    var arena: std.heap.ArenaAllocator = .init(p.gpa);
    defer arena.deinit();
    var addresses: std.ArrayList(u8) = .empty;
    var filter: ?usize = null;
    var entries = d.inside(&i);
    while (d.dbus_message_iter_get_arg_type(&entries) == 'e') : (_ = d.dbus_message_iter_next(&entries)) {
        var entry = d.inside(&entries);
        const key = d.text(&entry) orelse continue;
        if (d.dbus_message_iter_next(&entry) == 0 or d.dbus_message_iter_get_arg_type(&entry) != 'v') continue;
        var value = d.inside(&entry);
        if (std.mem.eql(u8, key, "uris") and d.dbus_message_iter_get_arg_type(&value) == 'a') {
            var list = d.inside(&value);
            while (d.text(&list)) |address| : (_ = d.dbus_message_iter_next(&list)) {
                try addresses.appendSlice(arena.allocator(), address);
                try addresses.append(arena.allocator(), '\n');
            }
        } else if (std.mem.eql(u8, key, "current_filter") and d.dbus_message_iter_get_arg_type(&value) == 'r') {
            var parts = d.inside(&value);
            const label = d.text(&parts) orelse continue;
            for (p.filters, 0..) |f, index| {
                if (std.mem.eql(u8, label, try clean(arena.allocator(), f.label))) {
                    filter = index;
                    break;
                }
            }
        }
    }
    const paths = try files.fromAddresses(arena.allocator(), addresses.items) orelse return p.finish(.failed);
    p.finish(.{ .chosen = .{ .paths = paths, .filter = filter } });
}

// The question

fn send(p: *Portal, q: *const platform.FileQuestion, window: []const u8) error{OutOfMemory}!void {
    const d = &p.dbus;
    var arena: std.heap.ArenaAllocator = .init(p.gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const method = if (q.kind == .save) "SaveFile" else "OpenFile";
    const m = d.dbus_message_new_method_call(service, "/org/freedesktop/portal/desktop", "org.freedesktop.portal.FileChooser", method) orelse return error.OutOfMemory;
    defer d.dbus_message_unref(m);
    var i: Dbus.Iter = undefined;
    d.dbus_message_iter_init_append(m, &i);
    const w: Writer = .{ .d = d, .a = a };
    try w.text(&i, window);
    try w.text(&i, q.title);
    var options = try w.open(&i, 'a', "{sv}");

    if (q.accept_label) |label| {
        var o = try w.option(&options, "accept_label", "s");
        try w.text(&o.value, try mnemonic(a, label));
        try w.end(&options, &o);
    }
    if (q.kind == .directory) try w.flag(&options, "directory");
    if (q.kind == .open_many) try w.flag(&options, "multiple");
    if (q.kind == .save and 0 < q.name.len) {
        var o = try w.option(&options, "current_name", "s");
        try w.text(&o.value, q.name);
        try w.end(&options, &o);
    }
    {
        // Bytes, as names of files need not be UTF-8.
        const path = try a.dupeSentinel(u8, q.directory, 0);
        var o = try w.option(&options, "current_folder", "ay");
        var bytes = try w.open(&o.value, 'a', "y");
        if (d.dbus_message_iter_append_fixed_array(&bytes, 'y', @ptrCast(&path.ptr), @intCast(path.len + 1)) == 0) return error.OutOfMemory;
        try w.close(&o.value, &bytes);
        try w.end(&options, &o);
    }
    if (0 < q.filters.len) {
        var o = try w.option(&options, "filters", "a(sa(us))");
        var list = try w.open(&o.value, 'a', "(sa(us))");
        for (q.filters) |f| try w.filter(&list, f);
        try w.close(&o.value, &list);
        try w.end(&options, &o);
        var c = try w.option(&options, "current_filter", "(sa(us))");
        try w.filter(&c.value, q.filters[q.filter]);
        try w.end(&options, &c);
    }
    try w.close(&i, &options);
    if (d.dbus_connection_send(p.connection, m, &p.serial) == 0) return error.OutOfMemory;
}

const Writer = struct {
    d: *const Dbus,
    a: std.mem.Allocator,

    const Option = struct { entry: Dbus.Iter, value: Dbus.Iter };

    fn text(w: Writer, i: *Dbus.Iter, s: []const u8) error{OutOfMemory}!void {
        const kept = try w.a.dupeSentinel(u8, try clean(w.a, s), 0);
        if (w.d.dbus_message_iter_append_basic(i, 's', @ptrCast(&kept.ptr)) == 0) return error.OutOfMemory;
    }
    fn number(w: Writer, i: *Dbus.Iter, kind: u8, v: u32) error{OutOfMemory}!void {
        if (w.d.dbus_message_iter_append_basic(i, kind, &v) == 0) return error.OutOfMemory;
    }
    fn open(w: Writer, i: *Dbus.Iter, kind: u8, signature: ?[*:0]const u8) error{OutOfMemory}!Dbus.Iter {
        var sub: Dbus.Iter = undefined;
        if (w.d.dbus_message_iter_open_container(i, kind, signature, &sub) == 0) return error.OutOfMemory;
        return sub;
    }
    fn close(w: Writer, i: *Dbus.Iter, sub: *Dbus.Iter) error{OutOfMemory}!void {
        if (w.d.dbus_message_iter_close_container(i, sub) == 0) return error.OutOfMemory;
    }
    fn option(w: Writer, options: *Dbus.Iter, name: []const u8, signature: [*:0]const u8) error{OutOfMemory}!Option {
        var entry = try w.open(options, 'e', null);
        try w.text(&entry, name);
        const value = try w.open(&entry, 'v', signature);
        return .{ .entry = entry, .value = value };
    }
    fn end(w: Writer, options: *Dbus.Iter, o: *Option) error{OutOfMemory}!void {
        try w.close(&o.entry, &o.value);
        try w.close(options, &o.entry);
    }
    fn flag(w: Writer, options: *Dbus.Iter, name: []const u8) error{OutOfMemory}!void {
        var o = try w.option(options, name, "b");
        try w.number(&o.value, 'b', 1);
        try w.end(options, &o);
    }
    fn filter(w: Writer, i: *Dbus.Iter, f: FileChooser.Filter) error{OutOfMemory}!void {
        var both = try w.open(i, 'r', null);
        try w.text(&both, f.label);
        var list = try w.open(&both, 'a', "(us)");
        // With too many of them all files are better than none.
        for (try files.expand(w.a, f.pattern) orelse @as([]const []const u8, &.{"*"})) |pattern| {
            var one = try w.open(&list, 'r', null);
            try w.number(&one, 'u', 0);
            try w.text(&one, try glob(w.a, pattern));
            try w.close(&list, &one);
        }
        try w.close(&both, &list);
        try w.close(i, &both);
    }
};

/// The library ends the program if a text is not UTF-8.
fn clean(a: std.mem.Allocator, s: []const u8) error{OutOfMemory}![]const u8 {
    if (std.unicode.utf8ValidateSlice(s) and std.mem.indexOfScalar(u8, s, 0) == null) return s;
    const copy = try a.dupe(u8, s);
    for (copy) |*c| if (c.* == 0 or 127 < @as(u32, c.*)) {
        c.* = '?';
    };
    return copy;
}

/// The portal has "_" where labels have "&".
fn mnemonic(a: std.mem.Allocator, label: []const u8) error{OutOfMemory}![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < label.len) : (i += 1) switch (label[i]) {
        '&' => if (i + 1 < label.len and label[i + 1] == '&') {
            try out.append(a, '&');
            i += 1;
        } else try out.append(a, '_'),
        '_' => try out.appendSlice(a, "__"),
        else => |c| try out.append(a, c),
    };
    return out.items;
}

/// Small letters also stand for the large ones, which the portal does not know. The pattern has no braces.
fn glob(a: std.mem.Allocator, pattern: []const u8) error{OutOfMemory}![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < pattern.len) : (i += 1) switch (pattern[i]) {
        '*', '?' => |c| try out.append(a, c),
        '[' => {
            const end = std.mem.indexOfScalarPos(u8, pattern, @min(pattern.len, i + 2), ']') orelse {
                try out.appendSlice(a, "[[]");
                continue;
            };
            try out.append(a, '[');
            const set = pattern[i + 1 .. end];
            const reverse = 1 < set.len and set[0] == '^';
            if (reverse) try out.append(a, '!');
            try out.appendSlice(a, set[@intFromBool(reverse)..]);
            try out.append(a, ']');
            i = end;
        },
        else => |first| {
            var c = first;
            if (c == '\\' and i + 1 < pattern.len) {
                i += 1;
                c = pattern[i];
            }
            switch (c) {
                '*', '?', '[' => try out.appendSlice(a, &.{ '[', c, ']' }),
                '\\' => try out.append(a, '?'),
                'a'...'z' => try out.appendSlice(a, &.{ '[', c, std.ascii.toUpper(c), ']' }),
                else => try out.append(a, c),
            }
        },
    };
    return out.items;
}

test glob {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][2][]const u8{
        .{ "*.c", "*.[cC]" },
        .{ "A?[a-z][^0-9]", "A?[a-z][!0-9]" },
        .{ "\\*\\a\\\\", "[*][aA]?" },
        .{ "[1", "[[]1" },
        .{ "\u{e4}[", "\u{e4}[[]" },
        .{ "", "" },
    }) |v| try std.testing.expectEqualStrings(v[1], try glob(a, v[0]));
    try std.testing.expectEqualStrings("_Save & a__b", try mnemonic(a, "&Save && a_b"));
    try std.testing.expectEqualStrings("\u{e4}", try clean(a, "\u{e4}"));
    try std.testing.expectEqualStrings("a?b?", try clean(a, "a\xffb\x00"));
}

/// The few parts of libdbus that are used.
const Dbus = struct {
    dbus_bus_get_private: *const fn (c_uint, ?*anyopaque) callconv(.c) ?*Connection,
    dbus_bus_add_match: *const fn (*Connection, [*:0]const u8, ?*anyopaque) callconv(.c) void,
    dbus_connection_set_exit_on_disconnect: *const fn (*Connection, u32) callconv(.c) void,
    dbus_connection_get_unix_fd: *const fn (*Connection, *c_int) callconv(.c) u32,
    dbus_connection_get_is_connected: *const fn (*Connection) callconv(.c) u32,
    dbus_connection_send: *const fn (*Connection, *Message, *u32) callconv(.c) u32,
    dbus_connection_flush: *const fn (*Connection) callconv(.c) void,
    dbus_connection_read_write: *const fn (*Connection, c_int) callconv(.c) u32,
    dbus_connection_pop_message: *const fn (*Connection) callconv(.c) ?*Message,
    dbus_connection_close: *const fn (*Connection) callconv(.c) void,
    dbus_connection_unref: *const fn (*Connection) callconv(.c) void,
    dbus_message_new_method_call: *const fn ([*:0]const u8, [*:0]const u8, [*:0]const u8, [*:0]const u8) callconv(.c) ?*Message,
    dbus_message_unref: *const fn (*Message) callconv(.c) void,
    dbus_message_get_type: *const fn (*Message) callconv(.c) c_int,
    dbus_message_get_reply_serial: *const fn (*Message) callconv(.c) u32,
    dbus_message_get_path: *const fn (*Message) callconv(.c) ?[*:0]const u8,
    dbus_message_is_signal: *const fn (*Message, [*:0]const u8, [*:0]const u8) callconv(.c) u32,
    dbus_message_iter_init: *const fn (*Message, *Iter) callconv(.c) u32,
    dbus_message_iter_next: *const fn (*Iter) callconv(.c) u32,
    dbus_message_iter_get_arg_type: *const fn (*Iter) callconv(.c) c_int,
    dbus_message_iter_recurse: *const fn (*Iter, *Iter) callconv(.c) void,
    dbus_message_iter_get_basic: *const fn (*Iter, *anyopaque) callconv(.c) void,
    dbus_message_iter_init_append: *const fn (*Message, *Iter) callconv(.c) void,
    dbus_message_iter_append_basic: *const fn (*Iter, c_int, *const anyopaque) callconv(.c) u32,
    dbus_message_iter_append_fixed_array: *const fn (*Iter, c_int, *const anyopaque, c_int) callconv(.c) u32,
    dbus_message_iter_open_container: *const fn (*Iter, c_int, ?[*:0]const u8, *Iter) callconv(.c) u32,
    dbus_message_iter_close_container: *const fn (*Iter, *Iter) callconv(.c) u32,

    const Connection = opaque {};
    const Message = opaque {};
    const Iter = extern struct { pointers: [2]?*anyopaque, numbers: [10]c_int, more: [2]?*anyopaque };

    const BUS_SESSION: c_uint = 0;
    const MESSAGE_METHOD_RETURN = 2;
    const MESSAGE_ERROR = 3;
    const MESSAGE_SIGNAL = 4;

    var loaded: ?Dbus = null;

    /// It stays loaded.
    fn load() ?Dbus {
        if (loaded) |d| return d;
        var library = for ([_][]const u8{ "libdbus-1.so.3", "libdbus-1.so" }) |name| {
            break std.DynLib.open(name) catch continue;
        } else return null;
        var d: Dbus = undefined;
        inline for (comptime std.meta.fieldNames(Dbus)) |name| {
            @field(d, name) = library.lookup(@FieldType(Dbus, name), name) orelse return null;
        }
        loaded = d;
        return d;
    }

    fn inside(d: *const Dbus, i: *Iter) Iter {
        var sub: Iter = undefined;
        d.dbus_message_iter_recurse(i, &sub);
        return sub;
    }
    /// Valid as long as the message is. Null if it is something else.
    fn text(d: *const Dbus, i: *Iter) ?[]const u8 {
        switch (d.dbus_message_iter_get_arg_type(i)) {
            's', 'o' => {},
            else => return null,
        }
        var s: [*:0]const u8 = "";
        d.dbus_message_iter_get_basic(i, @ptrCast(&s));
        return std.mem.span(s);
    }
};
