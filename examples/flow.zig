// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Many topics to choose from, beside each other as long as there is room, and then below. Make the window wider or narrower,
//! or the letters larger. All sizes come from the font.

const std = @import("std");
const flitz = @import("flitz");
const common = @import("common.zig");
const row = flitz.layout.row;
const column = flitz.layout.column;
const fixed = flitz.layout.fixed;
const grow = flitz.layout.grow;
const space = flitz.layout.space;

const topics = [_][]const u8{
    "Architecture", "Art",     "Astronomy", "Biology",    "Chemistry", "Cooking",  "Design",   "Economics",
    "Education",    "Film",    "Gardening", "Geography",  "Health",    "History",  "Law",      "Literature",
    "Mathematics",  "Music",   "Nature",    "Philosophy", "Physics",   "Politics", "Railways", "Sailing",
    "Sports",       "Theater", "Travel",    "Weather",
};

const Page = struct {
    flow: *flitz.FlowGroup,
    alignment: *flitz.Menu,
    equal: *flitz.Button,
    size: *flitz.ValueSlider,
    status: *flitz.StatusBar,

    fn from(data: ?*anyopaque) *Page {
        return @ptrCast(@alignCast(data.?));
    }

    fn arranged(_: *flitz.Widget, data: ?*anyopaque) void {
        const page = from(data);
        page.flow.alignment = @fromBackingInt(@intCast(page.alignment.value() orelse 0));
        page.flow.equal = page.equal.widget.flags.state;
        page.flow.group.widget.relayout();
    }

    fn resized(_: *flitz.Widget, data: ?*anyopaque) void {
        const page = from(data);
        page.setSize() catch |err| flitz.app.fail(err);
    }

    /// The room between the topics follows, as it goes by the letters of the group.
    fn setSize(page: *Page) !void {
        // What is typed may be out of the range.
        const range = page.size.slider.number;
        const size: f32 = @floatCast(std.math.clamp(page.size.value(), range.minimum, range.maximum));
        try page.flow.group.widget.setStyle(.label_size, size);
        for (page.flow.group.children.items) |w| {
            try w.setStyle(.label_size, size);
            w.relayout();
        }
        page.flow.group.widget.relayout();
    }

    fn chosen(_: *flitz.Widget, data: ?*anyopaque) void {
        from(data).count() catch |err| flitz.app.fail(err);
    }

    fn count(page: *Page) !void {
        var n: usize = 0;
        for (page.flow.group.children.items) |w| n += @intFromBool(w.flags.state);
        try page.status.set(.left, "{d} of {d} topics", .{ n, topics.len });
    }
};

pub fn main(process: std.process.Init) !void {
    try common.init(process);
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "flow");
    defer window.destroy();
    const g = &window.group;
    const scroll: *flitz.ScrollGroup = try .create(g, .{}, "");
    var page: Page = .{
        .alignment = try .create(.choice, g, .{}, "&Room that is left:"),
        .equal = try .createCheck(g, .{}, "All as &wide as the widest"),
        .size = try .create(.horizontal, g, .{}, "&Size of the letters:"),
        .flow = try .create(scroll.content, .{}),
        .status = try .create(g, .{}),
    };
    for (topics, 0..) |topic, i| {
        const check: *flitz.Button = try .createCheck(&page.flow.group, .{}, topic);
        _ = check.widget.setState(i % 9 == 1);
        check.widget.setCallback(Page.chosen, &page);
    }
    for ([_][]const u8{ "At the end of the lines", "On both sides", "In front of the lines", "For the topics" }) |name| _ = try page.alignment.add(name, null, null);
    page.alignment.setValue(0);
    page.alignment.widget().setCallback(Page.arranged, &page);
    page.equal.widget.setCallback(Page.arranged, &page);
    try page.size.setRange(8, 36, 1);
    try page.size.setValue(12);
    page.size.group.widget.setCallback(Page.resized, &page);

    // The lines are as long as the view is wide, and what does not fit below can be scrolled to.
    scroll.area.horizontal = .never;
    try scroll.content.setLayout(column(&.{fixed(page.flow)}), .{ .border = 8 });
    const w = &scroll.group.widget;
    const room = w.withPadding(try common.textRoom(w, "Astronomy, biology, chemistry, cooking, economics and philosophy", 14), w.style.get(.box));
    w.wanted = .{ .w = room.w, .h = room.h };

    try g.setLayout(column(&.{
        fixed(row(&.{ fixed(page.alignment), fixed(page.equal), grow(space) })),
        fixed(page.size),
        grow(scroll),
        fixed(page.status),
    }), .{});
    try page.count();
    try common.run(window);
}
