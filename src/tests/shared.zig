// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! What the tests of more than one area need.

const std = @import("std");
const flitz = @import("../root.zig");
const app = flitz.app;
const testing = std.testing;
const expect = testing.expect;
const expectEqual = testing.expectEqual;
const helpers = @import("../test_helpers.zig");
const Setup = helpers.Setup;
const expectNoneCancels = helpers.expectNoneCancels;
const mouse = helpers.mouse;
const moveTo = helpers.moveTo;
const single = helpers.single;
const layout = flitz.layout;
const fixed = layout.fixed;

pub var calls: u32 = 0;
pub fn countCall(_: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
}

pub fn destroyIt(w: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
    w.destroy();
}

pub var ticks: u32 = 0;
pub fn tick(_: ?*anyopaque) void {
    ticks += 1;
    if (ticks < 3) app.repeatTimeout(0.002, .{ .function = tick }) catch unreachable;
}

pub const Typist = struct {
    s: *Setup,
    window: *flitz.Window,

    pub fn text(t: Typist, string: []const u8) !void {
        for (string) |*c| {
            try t.s.headless.post(t.window, .{ .key = .{ .key = .char(c.*), .down = true, .text = c[0..1] } });
            try app.check();
        }
    }
    pub fn key(t: Typist, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try t.s.headless.post(t.window, .{ .key = .{ .key = k, .down = true, .modifiers = modifiers } });
        try app.check();
    }
};

pub fn countDark(window: *flitz.Window, r: flitz.Rectangle) !u32 {
    var n: u32 = 0;
    for (0..@intCast(r.h)) |y| for (0..@intCast(r.w)) |x| {
        const p = window.surface.at(@intCast(r.x + @as(i32, @intCast(x))), @intCast(r.y + @as(i32, @intCast(y))));
        n += @intFromBool(p & 0xff < 0x60);
    };
    return n;
}

pub const MenuTest = struct {
    s: Setup,
    window: *flitz.Window,
    menu: *flitz.Menu,
    open: *flitz.Widget,
    wrap: *flitz.Widget,
    deep: *flitz.Widget,

    pub fn start(m: *MenuTest, look: flitz.Menu.Look) !void {
        try m.s.start();
        m.window = try .create(300, 200, "test");
        m.menu = try .create(look, &m.window.group, .init(0, 0, if (look == .context) 300 else 150, if (look == .context) 200 else 24), "");
        const callback: flitz.Widget.Callback = .{ .function = countCall };
        m.open = try m.menu.add("&File/&Open", .{ .key = .char('o'), .ctrl = true }, callback);
        _ = try m.menu.add("File/&Close", null, null);
        _ = try m.menu.add("&Edit/&Undo", null, null);
        m.wrap = try m.menu.add("Edit/&Wrap", null, callback);
        m.wrap.type = .toggle;
        m.deep = try m.menu.add("Edit/More/&Deep", null, callback);
        calls = 0;
        try m.window.show();
        try m.s.headless.post(m.window, .focus_in);
        try app.check();
    }
    pub fn end(m: *MenuTest) void {
        m.window.destroy();
        flitz.deinit();
    }
    pub fn post(m: *MenuTest, incoming: flitz.platform.Incoming) !void {
        try m.s.headless.post(m.window, incoming);
    }
    pub fn mouse(m: *MenuTest, x: i32, y: i32, down: ?bool) !void {
        const at: flitz.platform.Incoming.Pointer = .{ .x = x, .y = y };
        try m.post(.{ .pointer_move = at });
        if (down) |d| try m.post(.{ .button = .{ .at = at, .button = .left, .down = d, .time_ms = 0 } });
    }
    pub fn key(m: *MenuTest, k: flitz.event.Key, modifiers: flitz.event.Modifiers) !void {
        try m.post(.{ .key = .{ .key = k, .down = true, .modifiers = modifiers } });
    }
};

pub fn closeAll(w: *flitz.Widget, _: ?*anyopaque) void {
    calls += 1;
    w.topWindow().?.group.clear();
}

/// Returns the pixels. A theme is used while the window is open, and taken away again without "true". Or the text gets another size.
pub fn checkEveryWidget(change: ?helpers.Change) anyerror![]u32 {
    const window: *flitz.Window = try .create(0, 0, "test");
    defer window.destroy();
    const g = &window.group;
    const down: *flitz.Scrollbar = try .create(.vertical, g, .{});
    const across: *flitz.Scrollbar = try .create(.horizontal, g, .{});
    const slider: *flitz.Slider = try .create(.horizontal, g, .{}, "");
    const upright: *flitz.Slider = try .create(.vertical, g, .{}, "");
    const bar: *flitz.ProgressBar = try .create(.horizontal, g, .{}, "");
    const number: *flitz.ValueInput = try .create(g, .{}, "");
    const meter: *flitz.Meter = try .create(.horizontal, g, .{}, "");
    meter.shows_scale = true;
    try meter.setZones(&.{.{ .from = 80, .color = .red }});
    const upright_meter: *flitz.Meter = try .create(.vertical, g, .{}, "");
    upright_meter.setValue(30);
    const scroll: *flitz.ScrollGroup = try .create(g, .{}, "");
    _ = try flitz.Button.create(scroll.content, .init(0, 0, 80, 500), "tall");
    const check: *flitz.Button = try .createCheck(g, .{}, "Check");
    const radio: *flitz.Button = try .createRadio(g, .{}, "Radio");
    const ok: *flitz.Button = try .createReturn(g, .{}, "OK");
    const combo: *flitz.ComboBox = try .create(g, .{}, "");
    try combo.add("something long to choose from the list");
    const around: *flitz.PackedGroup = try .create(g, .{});
    try around.pack(.left, try flitz.Button.create(&around.group, .{}, "Left"));
    try around.fill(try flitz.Input.create(&around.group, .{}, "Name:"));
    const flow: *flitz.FlowGroup = try .create(g, .{});
    for ([_][]const u8{ "One", "Another one", "The third" }) |name| _ = try flitz.Button.createCheck(&flow.group, .{}, name);
    flow.least_per_line = 2;
    const closing: *flitz.BarGroup = try .create(g, .init(0, 0, 90, 30), "Bar");
    const arrow: *flitz.Button = try .createArrow(g, .{}, "Arrow");
    const section: *flitz.SectionGroup = try .create(g, .{}, "Section");
    _ = try flitz.Button.create(section.inside, .init(0, 0, 80, 25), "Inside");
    const shut: *flitz.SectionGroup = try .create(g, .{}, "Shut");
    _ = try flitz.Button.create(shut.inside, .init(0, 0, 80, 25), "Inside");
    try expect(shut.setOpen(false));
    const popover: *flitz.Popover = try .create(g, .{}, "Popover");
    const opener: *flitz.Button = try .createOpener(g, .{}, "Opens");
    const commands: *flitz.Menu = try .create(.button, g, .{}, "Commands");
    _ = try commands.add("One", null, null);
    const finder: *flitz.CommandFinder = try .create(g, .{}, "Find", commands);
    const status: *flitz.StatusBar = try .create(g, .{});
    const shown: *flitz.TextDisplay = try .create(g, .{}, "");
    shown.rows = 4;
    const edited: *flitz.TextDisplay = try .createEditor(g, .{}, "");
    edited.rows = 4;
    edited.showLineNumbers(true);
    const dial: *flitz.Dial = try .create(.knob, g, .{}, "Dial");
    const roller: *flitz.ThumbWheel = try .create(.vertical, g, .{}, "");
    const flat_roller: *flitz.ThumbWheel = try .create(.horizontal, g, .{}, "");
    const plain_number: *flitz.ValueOutput = try .create(g, .{}, "Number:");
    const both: *flitz.ValueSlider = try .create(.horizontal, g, .{}, "Both:");
    const both_upright: *flitz.ValueSlider = try .create(.vertical, g, .{}, "");
    const clock: *flitz.Clock = try .create(g, .{}, "");
    const gpu: *flitz.GpuView = try .create(g, .{}, "Nothing");
    const picture: *flitz.Picture = try .create(g, .{});
    try picture.setBytes(@embedFile("../testdata/moving.gif"));
    // This compares what it draws at different times.
    picture.pause();
    const light: *flitz.Button = try .createLight(g, .{}, "Light");
    const flat: *flitz.Button = try .createHighlight(g, .{}, "Flat");
    const again: *flitz.Button = try .createRepeat(g, .{}, "Again");
    const cycle: *flitz.Menu = try .create(.cycle, g, .{}, "Cycle:");
    _ = try cycle.add("something", null, null);
    const wizard: *flitz.WizardGroup = try .create(g, .{});
    _ = try flitz.Button.create(&wizard.group, .{}, "Page");
    const digits: *flitz.Input = try .createNumeric(g, .{}, "Digits:");
    const file: *flitz.FileInput = try .create(g, .{}, "File:");
    const terminal: *flitz.AnsiWidget = try .create(g, .{}, "");
    terminal.rows = 3;
    const help: *flitz.HelpView = try .create(g, .{}, "");
    help.rows = 4;
    const colors: *flitz.ColorMap = try .create(g, .{}, "");
    const calendar: *flitz.Calendar = try .create(g, .{}, "");
    const font_list: *flitz.FontChooser = try .create(g, .{}, "");
    const date: *flitz.DateInput = try .create(g, .{}, "Date:");
    const dates: *flitz.DateInput = try .createPeriod(g, .{}, "Dates:");
    const time: *flitz.TimeInput = try .create(g, .{}, "Time:");
    const keys: *flitz.ShortcutInput = try .create(g, .{}, "Keys:");
    keys.setValue(.{ .key = .f5 });
    const range: *flitz.RangeSlider = try .create(.horizontal, g, .{}, "");
    const range_upright: *flitz.RangeSlider = try .create(.vertical, g, .{}, "");
    range.setValues(0.2, 0.6);
    const chosen_color: *flitz.ColorInput = try .create(g, .{}, "Color:");
    try chosen_color.setValue(.red);
    const tools: *flitz.ToolBar = try .create(g, .{});
    _ = try flitz.Button.createHighlight(&tools.group, .{}, "New");
    _ = try flitz.Divider.create(&tools.group);
    _ = try flitz.Button.create(&tools.group, .{}, "Open");
    const telling: *flitz.MessageBar = try .create(g, .{});
    try telling.open("Something has changed", .{ .kind = .warning, .buttons = &.{"Look"} });
    const finding: *flitz.FindBar = try .create(g, .{}, edited);
    try finding.open(true);
    const table: *flitz.Table = try .create(g, .{}, "");
    try table.setColumns(&.{ .{ .label = "One", .width = 50 }, .{ .label = "Two", .width = 60 } });
    table.rows = 3;
    var orders: Orders = .{};
    defer orders.list.deinit(testing.allocator);
    try orders.start(g, .{}, 5);
    orders.table.rows = 2;
    const chart: *flitz.Chart = try .create(g, .{}, "");
    try chart.setNames(&.{ "One", "Two" });
    for ([_][]const u8{ "First", "Second" }) |name| _ = try chart.addSeries(name, &.{ 3, 4.5 });
    const properties: *flitz.PropertyList = try .create(g, .{});
    _ = try properties.addHeading("Heading");
    _ = try properties.add("Name", try flitz.Input.create(&properties.group, .{}, ""));
    const slides: *flitz.Button = try .createSwitch(g, .{}, "Switch");
    const split: *flitz.SplitButton = try .create(g, .{}, "Split");
    _ = try split.menu.add("Other", null, null);
    const tags: *flitz.TagInput = try .create(g, .{}, "");
    for ([_][]const u8{ "one", "two" }) |tag| try expect(try tags.add(tag));
    const periods: *flitz.ChoiceBar = try .create(g, .{}, "");
    for ([_][]const u8{ "Day", "Month" }) |name| _ = try periods.add(name);
    periods.choose(1);
    const viewer: *flitz.PictureView = try .create(g, .{}, "");
    viewer.setImage(.{ .width = 3, .height = 2, .rgba = try testing.allocator.dupe(u8, &@as([24]u8, @splat(200))) });
    const sheet: *flitz.SheetView = try .create(g, .{}, "");
    sheet.setSource(.{ .context = g, .vtable = &.{ .cell = sheetCell } }, 3, 3);
    sheet.wanted_columns = 2;
    sheet.wanted_rows = 2;
    const crop: *flitz.CropView = try .create(g, .{}, "");
    crop.setImage(.{ .width = 3, .height = 2, .rgba = try testing.allocator.dupe(u8, &@as([24]u8, @splat(200))) });
    const icons: *flitz.IconView = try .create(g, .{}, "");
    icons.wanted_rows = 1;
    var things: Things = .{ .count = 9 };
    try icons.setSource(things.source());
    const documents: *flitz.TabGroup = try .create(g, .{});
    documents.keeps_width = true;
    var closer: TabCloser = .{};
    documents.closing = closer.closing();
    for ([_][]const u8{ "One text", "Another text", "And a third one that is long" }) |name| {
        _ = try flitz.Button.create(&documents.group, .{}, name);
    }
    const numbers: *flitz.HexView = try .create(g, .{}, "");
    numbers.wanted_rows = 2;
    numbers.setBytes("Some bytes that are more than two rows of them");
    const steps: *flitz.StepBar = try .create(.horizontal, g, .{});
    const upright_steps: *flitz.StepBar = try .create(.vertical, g, .{});
    for ([_]*flitz.StepBar{ steps, upright_steps }) |b| {
        try b.setSteps(&.{ "First", "Second", "Third" });
        b.setValue(1);
    }
    const log: *flitz.LogView = try .create(g, .{}, "");
    log.wanted_rows = 3;
    for ([_][]const u8{ "One line", "Another line", "And one\twith a tab", "The last one" }) |text| try log.addLine(.{ .text = text });
    const stars: *flitz.Rating = try .create(g, .{}, "Stars:");
    stars.setValue(3.5);
    const texts: *flitz.DiffView = try .create(g, .{}, "");
    texts.wanted_rows = 3;
    try texts.setTexts("Both\nThe old one\n", "Both\nThe new one\nAnd one more\n");
    const numbers_of_pages: *flitz.PageBar = try .create(g, .{}, "Pages:");
    numbers_of_pages.setPages(20);
    numbers_of_pages.setValue(9);
    const sizes: *flitz.TreeMap = try .create(g, .{}, "");
    try sizes.setSource(.{ .context = g, .vtable = &.{ .item = halfOf, .count = twoIn, .child = childOf } }, 1);
    const wave: *flitz.WaveView = try .create(g, .{}, "");
    wave.setSource(.{ .context = g, .vtable = &.{ .peaks = peaksOf }, .count = 500, .channels = 2, .rate = 100 });
    const map: *flitz.MapView = try .create(g, .{}, "");
    map.setSource(.{ .context = g, .vtable = &.{ .load = tileOf }, .credit = "Nobody" });
    try map.addMarker(.{ .place = .{ .latitude = 10, .longitude = 20 }, .name = "Here" });
    try map.addLine(&.{ .{ .latitude = 10, .longitude = 20 }, .{ .latitude = -40, .longitude = 60 } }, .{});
    map.select(0);
    const piano: *flitz.KeyboardView = try .create(g, .{}, "");
    piano.shows_letters = true;
    piano.setMark(64, .rgb(200, 60, 50));
    const flames: *flitz.FlameGraph = try .create(g, .{}, "");
    try flames.setSource(sizes.source, 1);
    flames.wanted_rows = 4;
    const shades: *flitz.GradientInput = try .create(g, .{}, "Colors:");
    const spot: *flitz.PointInput = try .create(g, .{}, "");
    const sketch: *flitz.SketchInput = try .create(g, .{}, "");
    sketch.has_line = true;
    try sketch.add(.{ .points = &.{ .{ .x = 5, .y = 5 }, .{ .x = 30, .y = 20, .pressure = 0.5 }, .{ .x = 60, .y = 5 } } });
    const dock: *flitz.DockGroup = try .create(g, .{});
    for ([_]flitz.DockGroup.Side{ .after, .before, .inside, .below }, [_][]const u8{ "One", "Two", "Three", "Four" }) |side, name| {
        try dock.add(&(try flitz.Button.create(&dock.group, .{}, name)).widget, .{ .side = side });
    }
    const chat: *flitz.ChatView = try .create(g, .{}, "");
    chat.wanted_rows = 5;
    try chat.setSource(.{ .context = g, .vtable = &.{ .count = two, .message = messageOf } });
    const board: *flitz.BoardView = try .create(g, .{}, "");
    board.setSource(.{ .context = g, .vtable = &.{ .columns = twoColumns, .columnName = rowNameOf, .count = cardCount, .card = cardOf } });
    const heat: *flitz.HeatMap = try .create(g, .{}, "");
    heat.setSource(.{ .context = g, .vtable = &.{ .value = sumOf, .rowName = rowNameOf, .columnName = rowNameOf } }, 5, 3);
    const times: *flitz.Timeline = try .create(g, .{}, "");
    times.setSource(.{ .context = g, .vtable = &.{ .rows = two, .rowName = rowNameOf, .count = twoIn, .bar = barOf } });
    const graph: *flitz.GraphView = try .create(g, .{}, "");
    graph.setSource(.{ .context = g, .vtable = &.{ .count = two, .node = nodeOf, .linkCount = one, .link = linkBetween } });
    const curve: *flitz.CurveInput = try .create(g, .{}, "");
    const belongs: *flitz.Label = try .create(g, "Belongs to it", &check.widget);
    const leads: *flitz.Label = try .createLeading(g, "In front:", &check.widget);
    const cells = [_]flitz.layout.Cell{
        fixed(crop),
        fixed(sheet),
        fixed(colors),
        fixed(calendar),
        fixed(dates),
        fixed(font_list),
        fixed(date),
        fixed(time),
        fixed(keys),
        fixed(finding),
        fixed(range),
        fixed(range_upright),
        fixed(chosen_color),
        fixed(table),
        fixed(orders.table),
        fixed(belongs),
        fixed(chart),
        fixed(properties),
        fixed(slides),
        fixed(split),
        fixed(tags),
        fixed(periods),
        fixed(viewer),
        fixed(icons),
        fixed(documents),
        fixed(numbers),
        fixed(steps),
        fixed(upright_steps),
        fixed(log),
        fixed(stars),
        fixed(texts),
        fixed(numbers_of_pages),
        fixed(sizes),
        fixed(flames),
        fixed(wave),
        fixed(map),
        fixed(piano),
        fixed(shades),
        fixed(spot),
        fixed(graph),
        fixed(times),
        fixed(heat),
        fixed(board),
        fixed(sketch),
        fixed(dock),
        fixed(chat),
        fixed(curve),
        fixed(leads),
        fixed(help),
        fixed(digits),
        fixed(file),
        fixed(terminal),
        fixed(dial),
        fixed(roller),
        fixed(flat_roller),
        fixed(plain_number),
        fixed(both),
        fixed(both_upright),
        fixed(clock),
        fixed(tools),
        fixed(telling),
        fixed(gpu),
        fixed(picture),
        fixed(light),
        fixed(flat),
        fixed(again),
        fixed(cycle),
        fixed(wizard),
        fixed(shown),
        fixed(edited),
        fixed(combo),
        fixed(around),
        fixed(flow),
        fixed(closing),
        fixed(arrow),
        fixed(section),
        fixed(shut),
        fixed(popover),
        fixed(opener),
        fixed(commands),
        fixed(meter),
        fixed(upright_meter),
        fixed(finder),
        fixed(status),
        fixed(down),
        fixed(across),
        fixed(slider),
        fixed(upright),
        fixed(bar),
        fixed(number),
        fixed(scroll),
        fixed(check),
        fixed(radio),
        fixed(ok),
    };
    try helpers.checkCells(window, &cells, &ok.widget, change);
    // It shows the chosen one, but where depends on how high the rows were before.
    font_list.list.area.scrollTo(0, 0);
    try app.check();
    try expectEqual(flitz.Scrollbar.thickness, (try across.slider.widget.measure()).h);
    // It shows what time it is.
    const row: usize = @intCast(window.surface.width);
    const top: usize = @intCast(clock.widget.rect.y);
    @memset(window.surface.pixels[top * row ..][0 .. row * @as(usize, @intCast(clock.widget.rect.h))], 0);
    const pixels = try testing.allocator.dupe(u32, window.surface.pixels);
    errdefer testing.allocator.free(pixels);
    try expectNoneCancels(window.widget());
    return pixels;
}

fn sheetCell(_: *anyopaque, p: flitz.SheetView.Place) flitz.Widget.Error!flitz.SheetView.Cell {
    return .{ .text = if (p.row == 0) "Some text" else "12.5" };
}

fn tileOf(_: *anyopaque, v: *flitz.MapView, tile: flitz.MapView.Tile) flitz.Widget.Error!void {
    const rgba = try flitz.app.gpa.dupe(u8, &.{ 180, @truncate(tile.x * 40), 220, 255, 90, 160, 90, 255 });
    try v.setTile(tile, .{ .width = 2, .height = 1, .rgba = rgba });
}

fn peaksOf(_: *anyopaque, _: u8, _: flitz.WaveView.Range) flitz.Widget.Error!flitz.WaveView.Peaks {
    return .{ .low = -0.5, .high = 0.7 };
}

/// For a TreeMap and a FlameGraph: every item is half as large as the one that it is in, and has two others down to number 15.
fn halfOf(_: *anyopaque, i: usize) flitz.Widget.Error!flitz.TreeMap.Item {
    return .{ .name = "An item", .size = 1 / @as(f64, @floatFromInt(i)) };
}
fn twoIn(_: *anyopaque, i: usize) usize {
    return if (i < 8) 2 else 0;
}
fn childOf(_: *anyopaque, i: usize, n: usize) usize {
    return 2 * i + n;
}

/// For a GraphView: two nodes with a link between them.
fn two(_: *anyopaque) usize {
    return 2;
}
fn one(_: *anyopaque) usize {
    return 1;
}
fn messageOf(_: *anyopaque, i: usize) flitz.Widget.Error!flitz.ChatView.Message {
    return if (i == 0) .{ .text = "Do you come?", .author = "Kim", .note = "9:10" } else .{ .text = "Yes, but a bit later than the others", .kind = .own };
}
fn twoColumns(_: *anyopaque) usize {
    return 2;
}
fn cardCount(_: *anyopaque, column: usize) usize {
    return 1 + column;
}
fn cardOf(_: *anyopaque, _: flitz.BoardView.Id) flitz.Widget.Error!flitz.BoardView.Card {
    return .{ .name = "A card", .note = "for you", .color = .red };
}
fn sumOf(_: *anyopaque, column: usize, row: usize) ?f64 {
    return @floatFromInt(column + row);
}
fn rowNameOf(_: *anyopaque, _: usize) flitz.Widget.Error![]const u8 {
    return "A row";
}
fn barOf(_: *anyopaque, id: flitz.Timeline.Id) flitz.Widget.Error!flitz.Timeline.Bar {
    const start: f64 = @floatFromInt(5 * id.row + 20 * id.index);
    return .{ .start = start, .end = start + 15, .name = "A bar" };
}
fn nodeOf(_: *anyopaque, i: usize) flitz.Widget.Error!flitz.GraphView.Node {
    return .{ .name = "A node", .x = @intCast(10 + 120 * i), .y = 10, .inputs = &.{"in"}, .outputs = &.{"out"} };
}
fn linkBetween(_: *anyopaque, _: usize) flitz.GraphView.Link {
    return .{ .from = 0, .to = 1 };
}

pub fn currentLabel(b: *flitz.Browser) ![]const u8 {
    return if (try b.currentItem()) |w| w.label else "";
}

/// What the user wanted to close, for a TabGroup.
pub const TabCloser = struct {
    does: enum { nothing, card, card_and_focus, group, before } = .card,
    asked: usize = 0,
    last: ?*flitz.Widget = null,
    fixed_card: ?*flitz.Widget = null,

    pub fn closing(k: *TabCloser) flitz.TabGroup.Closing {
        return .{ .context = k, .close = close, .accepts = accepts };
    }
    pub fn close(context: *anyopaque, t: *flitz.TabGroup, card: *flitz.Widget) app.Error!void {
        const k: *TabCloser = @ptrCast(@alignCast(context));
        k.asked += 1;
        k.last = card;
        switch (k.does) {
            .nothing => {},
            .card => card.destroy(),
            // As if the window gets the focus back after a question.
            .card_and_focus => {
                card.destroy();
                app.setFocus(&t.group.widget);
            },
            .group => t.group.widget.destroy(),
            // All in front of it, too.
            .before => while (true) {
                const first = t.group.children.items[0];
                first.destroy();
                if (first == card) break;
            },
        }
    }
    pub fn accepts(context: *anyopaque, card: *flitz.Widget) bool {
        const k: *TabCloser = @ptrCast(@alignCast(context));
        return card != k.fixed_card;
    }
};

/// The tabs in a window of their own, each with a field.
pub fn manyTabs(window: *flitz.Window, n: usize) !*flitz.TabGroup {
    const t: *flitz.TabGroup = try .create(&window.group, .init(0, 0, 300, 120));
    for (0..n) |i| {
        const card: *flitz.Group = try .create(&t.group, .{}, "");
        // Of different widths.
        const name = "Tab number one of them all"[0 .. 3 + i * 7 % 17];
        card.widget.label = name;
        const field: *flitz.Input = try .create(card, .{}, "");
        try card.setLayout(flitz.layout.column(&.{fixed(field)}), .{});
    }
    return t;
}

pub fn plainTile(t: *flitz.TiledGroup, r: flitz.Rectangle) !*flitz.Widget {
    return .create(&t.group, r, "");
}

pub fn dragTo(s: *Setup, window: *flitz.Window, x: i32, y: i32, to_x: i32, to_y: i32) !void {
    try mouse(s, window, x, y, true);
    try moveTo(s, window, to_x, to_y);
    try mouse(s, window, to_x, to_y, false);
}

/// A directory with some files in it.
pub const Fixture = struct {
    tmp: testing.TmpDir,
    path: [:0]u8,

    pub fn init() !Fixture {
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        const io = testing.io;
        for ([_][]const u8{ "sub", "sub/deep", "other", ".hidden" }) |name| try tmp.dir.createDir(io, name, .default_dir);
        for ([_]struct { []const u8, usize }{
            .{ "a10.txt", 5 }, .{ "a2.txt", 3000 }, .{ "b & @c.zig", 10 }, .{ ".secret", 1 }, .{ "sub/in.txt", 1 }, .{ "x\u{fc}1", 1 }, .{ "x\u{f6}2", 1 },
        }) |v| {
            const data = try testing.allocator.alloc(u8, v[1]);
            defer testing.allocator.free(data);
            @memset(data, 'x');
            try tmp.dir.writeFile(io, .{ .sub_path = v[0], .data = data });
        }
        return .{ .tmp = tmp, .path = try tmp.dir.realPathFileAlloc(io, ".", testing.allocator) };
    }
    pub fn deinit(f: *Fixture) void {
        testing.allocator.free(f.path);
        f.tmp.cleanup();
    }
};

pub fn chooserWindow(s: *Setup, options: flitz.FileChooser.Options) !struct { *flitz.Window, *flitz.FileChooser } {
    const window: *flitz.Window = try .create(0, 0, "test");
    errdefer window.destroy();
    const f: *flitz.FileChooser = try .create(&window.group, .{}, options);
    f.group.widget.setCallback(countCall, null);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.grow(f)}), .{ .border = 0 });
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    try expect(f.name.widget.isFocused());
    return .{ window, f };
}

/// Where a row is in the window.
pub fn rowPlace(f: *const flitz.FileChooser, index: usize) struct { i32, i32 } {
    var x: i32 = 40;
    var y = f.list.area.view.y - f.list.area.y + f.list.row_height.? * @as(i32, @intCast(index)) + 5;
    var w: ?*const flitz.Widget = &f.list.group.widget;
    while (w) |v| : (w = if (v.parent) |g| &g.widget else null) if (v.parent != null) {
        x += v.rect.x;
        y += v.rect.y;
    };
    return .{ x, y };
}

pub fn clickRow(s: *Setup, window: *flitz.Window, f: *const flitz.FileChooser, index: usize, modifiers: flitz.event.Modifiers) !void {
    const x, const y = rowPlace(f, index);
    try single(s, window, x, y, modifiers);
}

pub fn selectedRows(f: *const flitz.FileChooser) usize {
    var n: usize = 0;
    for (f.rows) |r| n += @intFromBool(r.selected);
    return n;
}

pub fn expectRect(x: i32, y: i32, w: i32, h: i32, widget: *const flitz.Widget) !void {
    const r = widget.rect;
    try testing.expectEqualSlices(i32, &.{ x, y, w, h }, &.{ r.x, r.y, r.w, r.h });
}

pub fn sizedWidget(g: *flitz.Group, w: i32, h: i32) !*flitz.Widget {
    const new: *flitz.Widget = try .create(g, .{}, "");
    new.wanted = .{ .w = w, .h = h };
    return new;
}

/// How many pixels have this color in a part of the window.
pub fn pixelsOf(window: *flitz.Window, r: flitz.Rectangle, color: flitz.Color) usize {
    var n: usize = 0;
    var y = r.y;
    while (y < r.bottom()) : (y += 1) for (window.surface.row(r.x, y, r.w)) |pixel| {
        n += @intFromBool(pixel == color.pixel());
    };
    return n;
}

pub fn textWindow(s: *Setup, w: i32, h: i32) !struct { *flitz.Window, *flitz.TextDisplay } {
    const window: *flitz.Window = try .create(w, h, "test");
    errdefer window.destroy();
    const d: *flitz.TextDisplay = try .createEditor(&window.group, .init(0, 0, w, h), "");
    d.group.widget.setCallback(countCall, null);
    d.group.widget.when = .{ .changed = true };
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, d };
}

pub fn ansiWindow(w: i32, h: i32) !struct { *flitz.Window, *flitz.AnsiWidget } {
    const window: *flitz.Window = try .create(w, h, "test");
    errdefer window.destroy();
    window.group.resizable = .all;
    const a: *flitz.AnsiWidget = try .create(&window.group, .init(0, 0, w, h), "");
    try window.show();
    try app.check();
    return .{ window, a };
}

pub fn helpWindow(s: *Setup, w: i32, h: i32) !struct { *flitz.Window, *flitz.HelpView } {
    const window: *flitz.Window = try .create(w, h, "test");
    errdefer window.destroy();
    window.group.resizable = .all;
    const v: *flitz.HelpView = try .create(&window.group, .init(0, 0, w, h), "");
    v.group.widget.setCallback(countCall, null);
    try window.show();
    try s.headless.post(window, .focus_in);
    try app.check();
    calls = 0;
    return .{ window, v };
}

pub fn carry(s: *Setup, window: *flitz.Window, from: [2]i32, to: [2]i32, modifiers: flitz.event.Modifiers) !void {
    try mouse(s, window, from[0], from[1], true);
    try moveTo(s, window, from[0] + 9, from[1]);
    try s.headless.post(window, .{ .pointer_move = .{ .x = to[0], .y = to[1], .modifiers = modifiers } });
    try s.headless.post(window, .{ .button = .{
        .at = .{ .x = to[0], .y = to[1], .modifiers = modifiers },
        .button = .left,
        .down = false,
        .time_ms = 0,
    } });
    try app.check();
    // Such that the next push is no double click.
    app.current.is_click = false;
}

pub fn composeText(s: *Setup, window: *flitz.Window, text: []const u8, caret: usize, chosen: [2]usize) !void {
    try s.headless.post(window, .{ .composing = .{ .text = text, .caret = caret, .chosen = chosen } });
    try app.check();
}

/// Uses the one with boxes, which is the same everywhere, as the first font.
pub fn useTestFont() !void {
    const f = &app.fonts;
    const bytes = try f.gpa.dupe(u8, @embedFile("../testdata/shaping.ttf"));
    errdefer f.gpa.free(bytes);
    const face: @import("../TrueType.zig") = try .init(bytes, 0);
    if (f.faces[0]) |old| f.gpa.free(old.bytes);
    f.faces[0] = .{ .bytes = bytes, .font = face };
}

/// Fonts of our own, with other names, styles and widths.
pub const FontDir = struct {
    tmp: testing.TmpDir,
    path: [:0]u8,

    pub fn init() !FontDir {
        var tmp = testing.tmpDir(.{});
        errdefer tmp.cleanup();
        return .{ .tmp = tmp, .path = try tmp.dir.realPathFileAlloc(testing.io, ".", testing.allocator) };
    }
    pub fn deinit(d: *FontDir) void {
        testing.allocator.free(d.path);
        d.tmp.cleanup();
    }

    /// The name has as many letters as "Outline Test".
    pub fn put(d: *FontDir, sub_path: []const u8, name: *const [12]u8, style: u2, is_fixed: bool, width: u16) !void {
        const data = try testing.allocator.dupe(u8, @embedFile("../testdata/outline.otf"));
        defer testing.allocator.free(data);
        for (0..std.mem.readInt(u16, data[4..6], .big)) |i| {
            const record = data[12 + 16 * i ..][0..16];
            const table = data[std.mem.readInt(u32, record[8..12], .big)..][0..std.mem.readInt(u32, record[12..16], .big)];
            if (std.mem.eql(u8, record[0..4], "head")) std.mem.writeInt(u16, table[44..46], style, .big);
            if (std.mem.eql(u8, record[0..4], "OS/2")) std.mem.writeInt(u16, table[62..64], 0, .big);
            if (std.mem.eql(u8, record[0..4], "post")) std.mem.writeInt(u32, table[12..16], @intFromBool(is_fixed), .big);
            if (std.mem.eql(u8, record[0..4], "hmtx")) for (0..table.len / 4) |n| std.mem.writeInt(u16, table[4 * n ..][0..2], width, .big);
            if (std.mem.eql(u8, record[0..4], "name")) {
                var from: [24]u8 = undefined;
                var to: [24]u8 = undefined;
                for ("Outline Test", name, 0..) |a, b, n| {
                    from[2 * n ..][0..2].* = .{ 0, a };
                    to[2 * n ..][0..2].* = .{ 0, b };
                }
                try expect(0 < std.mem.replace(u8, table, &from, &to, table));
                _ = std.mem.replace(u8, table, "Outline Test", name, table);
            }
        }
        try d.tmp.dir.writeFile(testing.io, .{ .sub_path = sub_path, .data = data });
    }

    pub fn file(d: *const FontDir, sub_path: []const u8) ![]u8 {
        return std.fs.path.join(testing.allocator, &.{ d.path, sub_path });
    }

    pub fn start(d: *const FontDir, headless: *flitz.Headless) !void {
        headless.* = .init(testing.allocator, testing.io);
        flitz.init(testing.allocator, testing.io, .{ .backend = headless.backend(), .font_dirs = &.{d.path} }) catch |err| switch (err) {
            error.NoFontFound => return error.SkipZigTest,
            else => return err,
        };
        app.forced_scale = null;
    }
};

/// A table with a name that can be edited, a number that must be even, and one that cannot be edited.
pub const EditTable = struct {
    pub const Row = struct { name: [12]u8 = @splat(0), number: u32, is_fixed: bool = false };

    list: std.ArrayList(Row) = .empty,
    edits: u32 = 0,
    last: flitz.Table.Place = .{ .row = 0, .column = 0 },
    table: *flitz.Table = undefined,
    text: [40]u8 = undefined,
    then: enum { nothing, sort, remove } = .nothing,

    pub fn from(context: *anyopaque) *EditTable {
        return @ptrCast(@alignCast(context));
    }
    pub fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    pub fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const m = from(context);
        const r = &m.list.items[row];
        return switch (column) {
            0 => .{ .text = std.mem.sliceTo(&r.name, 0), .read_only = r.is_fixed },
            1 => .{ .text = "always" },
            else => .{
                .text = std.fmt.bufPrint(m.text[0..20], "{d} km", .{r.number}) catch unreachable,
                .edit_text = std.fmt.bufPrint(m.text[20..], "{d}", .{r.number}) catch unreachable,
            },
        };
    }
    pub fn edit(context: *anyopaque, row: usize, column: usize, text: []const u8) error{OutOfMemory}!bool {
        const m = from(context);
        m.edits += 1;
        m.last = .{ .row = row, .column = column };
        const r = &m.list.items[row];
        if (column == 0) {
            if (r.name.len < text.len) return false;
            r.name = @splat(0);
            @memcpy(r.name[0..text.len], text);
        } else {
            const number = std.fmt.parseInt(u32, text, 10) catch return false;
            if (number % 2 != 0) return false;
            r.number = number;
        }
        switch (m.then) {
            .nothing => {},
            .sort => {
                std.mem.reverse(Row, m.list.items);
                try m.table.rowsChanged();
            },
            .remove => {
                _ = m.list.orderedRemove(row);
                try m.table.rowsRemoved(row, 1);
            },
        }
        return true;
    }
    pub fn callback(_: *flitz.Widget, data: ?*anyopaque) void {
        const m = from(data.?);
        calls += 1;
        if (m.table.reason == .column) std.mem.reverse(Row, m.list.items);
    }
    pub fn name(m: *const EditTable, row: usize) []const u8 {
        return std.mem.sliceTo(&m.list.items[row].name, 0);
    }
};

/// A table with an input field, a check, a choice, a bar and a button in each row.
pub const Orders = struct {
    pub const Order = struct { number: u32, text: u8 = 0, is_paid: bool = false, way: u8 = 0, name: u8 = 'n' };

    list: std.ArrayList(Order) = .empty,
    table: *flitz.Table = undefined,
    made: u32 = 0,
    filled: u32 = 0,
    reports: u32 = 0,
    replaces: bool = false,

    pub fn from(context: ?*anyopaque) *Orders {
        return @ptrCast(@alignCast(context.?));
    }
    pub fn rows(context: *anyopaque) usize {
        return from(context).list.items.len;
    }
    pub fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
        const order = &from(context).list.items[row];
        return switch (column) {
            0 => .{ .text = (&order.name)[0..1] },
            2 => .{ .text = if (order.is_paid) "paid" else "open", .color = .rgb(220, 240, 220) },
            else => .{ .text = "-" },
        };
    }
    pub fn edit(context: *anyopaque, row: usize, _: usize, text: []const u8) error{OutOfMemory}!bool {
        const o = from(context);
        o.list.items[row].name = if (text.len == 1) text[0] else return false;
        if (o.replaces) {
            std.mem.reverse(Order, o.list.items);
            try o.table.rowsChanged();
        }
        return true;
    }
    pub fn has(context: *anyopaque, row: usize, column: usize) bool {
        return column != 5 or from(context).list.items[row].number != 3;
    }
    pub fn create(context: *anyopaque, g: *flitz.Group, column: usize) error{OutOfMemory}!*flitz.Widget {
        from(context).made += 1;
        const w = switch (column) {
            1 => input: {
                const input: *flitz.Input = try .create(g, .{}, "");
                input.widget.when = .{ .release = true };
                break :input &input.widget;
            },
            2 => &(try flitz.Button.createCheck(g, .{}, "")).widget,
            3 => choice: {
                const menu: *flitz.Menu = try .create(.choice, g, .{}, "");
                for ([_][]const u8{ "train", "ship", "bicycle" }) |name| _ = try menu.add(name, null, null);
                break :choice &menu.group.widget;
            },
            4 => &(try flitz.ProgressBar.create(.horizontal, g, .{}, "")).widget,
            else => &(try flitz.Button.create(g, .{}, "Remove")).widget,
        };
        w.setCallback(used, context);
        return w;
    }
    pub fn fill(context: *anyopaque, row: usize, column: usize, w: *flitz.Widget) error{OutOfMemory}!void {
        const o = from(context);
        o.filled += 1;
        const order = &o.list.items[row];
        switch (column) {
            1 => {
                const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
                const text: []const u8 = if (order.text == 0) "" else (&order.text)[0..1];
                if (!std.mem.eql(u8, text, input.text())) try input.setText(text);
            },
            2 => _ = w.setState(order.is_paid),
            else => {},
        }
    }
    pub fn used(w: *flitz.Widget, data: ?*anyopaque) void {
        const o = from(data);
        const place = o.table.placeOf(w) orelse return;
        const order = &o.list.items[place.row];
        o.reports += 1;
        switch (place.column) {
            1 => {
                const input: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
                order.text = if (input.text().len == 0) 0 else input.text()[0];
            },
            2 => order.is_paid = w.flags.state,
            5 => {
                _ = o.list.orderedRemove(place.row);
                o.table.rowsRemoved(place.row, 1) catch unreachable;
            },
            else => {},
        }
    }
    pub const kit: flitz.Table.Source.Widgets = .{ .create = create, .fill = fill, .has = has };
    pub const vtable: flitz.Table.Source.VTable = .{ .rows = rows, .cell = cell, .edit = edit, .widgets = &kit };
    pub const columns = [_]flitz.Table.Column{
        .{ .label = "Name", .width = 40, .editable = true },
        .{ .label = "Note", .width = 60, .widgets = true },
        .{ .label = "Paid", .widgets = true, .alignment = .center },
        .{ .label = "By", .widgets = true },
        .{ .label = "Done", .width = 50, .widgets = true, .editable = true },
        .{ .widgets = true },
    };

    pub fn start(o: *Orders, parent: *flitz.Group, rect: flitz.Rectangle, count: usize) !void {
        for (0..count) |i| try o.list.append(testing.allocator, .{ .number = @intCast(i) });
        o.table = try .create(parent, rect, "");
        try o.table.setColumns(&columns);
        try o.table.setSource(.{ .context = o, .vtable = &vtable });
    }
    pub fn part(o: *Orders, number: u32, column: usize) ?*flitz.Widget {
        for (o.list.items, 0..) |order, row| if (order.number == number) return o.table.widgetAt(row, column);
        return null;
    }
    pub fn click(o: *Orders, s: *Setup, w: *const flitz.Widget) !void {
        const at = o.table.group.widget.rect;
        try s.headless.click(o.table.group.widget.topWindow().?, at.x + w.rect.x + @divTrunc(w.rect.w, 2), at.y + w.rect.y + @divTrunc(w.rect.h, 2));
        try app.check();
    }
};

/// Fields with as many lines as the number of their row says.
pub const Lines = struct {
    lines: [60]u16,
    /// Of the table.
    count: usize = 60,
    stamp: *flitz.Widget = undefined,
    is_open: bool = true,
    filled: usize = 0,
    others_filled: usize = 0,

    pub fn from(context: *anyopaque) *Lines {
        return @ptrCast(@alignCast(context));
    }
    pub fn start() Lines {
        var l: Lines = .{ .lines = undefined };
        for (&l.lines, 0..) |*n, i| n.* = @intCast(1 + i % 5);
        return l;
    }
    pub fn heightOf(l: *const Lines, row: usize, least: i32) !i32 {
        const window: *flitz.Window = try .create(10, 10, "");
        defer window.destroy();
        const i: *flitz.Input = try .create(&window.group, .{}, "");
        i.rows = l.lines[row];
        return @max(least, (try i.widget.measure()).h);
    }
    pub fn fillInput(l: *Lines, row: usize, w: *flitz.Widget) void {
        l.filled += 1;
        const i: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        i.rows = l.lines[row];
    }

    // In a browser there is a row 0 with rows 0 to 9 in it, and then the others.
    pub fn index(path: []const u32) usize {
        return if (path.len == 2) path[1] else 9 + path[0];
    }
    pub fn children(_: *anyopaque, path: []const u32) ?usize {
        return if (path.len == 0) 51 else if (path.len == 1 and path[0] == 0) 10 else null;
    }
    pub fn item(context: *anyopaque, path: []const u32) error{OutOfMemory}!*flitz.Widget {
        const l = from(context);
        l.stamp.flags.state = path.len == 1 and path[0] == 0 and l.is_open;
        return l.stamp;
    }
    pub fn flagsChanged(context: *anyopaque, path: []const u32, w: *flitz.Widget) void {
        if (path.len == 1 and path[0] == 0) from(context).is_open = w.flags.state;
    }
    pub fn has(_: *anyopaque, path: []const u32) bool {
        return path.len == 2 or path[0] != 0;
    }
    pub fn create(_: *anyopaque, g: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Input.create(g, .{}, "")).widget;
    }
    pub fn fill(context: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
        // The same one is used for all rows, and this may do that, too.
        _ = try item(context, &.{5});
        from(context).fillInput(index(path), w);
    }

    pub fn rows(context: *anyopaque) usize {
        return from(context).count;
    }
    pub fn cell(context: *anyopaque, row: usize, _: usize) error{OutOfMemory}!flitz.Table.Cell {
        return .{ .text = if (from(context).lines[row] == 1) "a" else "b" };
    }
    pub fn hasCell(context: *anyopaque, row: usize, column: usize) bool {
        return column != 2 or from(context).lines[row] == 2;
    }
    pub fn createCell(_: *anyopaque, g: *flitz.Group, _: usize) error{OutOfMemory}!*flitz.Widget {
        return &(try flitz.Input.create(g, .{}, "")).widget;
    }
    pub fn fillCell(context: *anyopaque, row: usize, column: usize, w: *flitz.Widget) error{OutOfMemory}!void {
        const l = from(context);
        if (column == 1) return l.fillInput(row, w);
        l.others_filled += 1;
        const i: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
        i.rows = 3;
    }
};

pub fn rowWidget(b: *flitz.Browser, path: []const u32) ?*flitz.Widget {
    for (b.items.children.items) |w| if (w.visible()) if (b.find(w)) |m| if (std.mem.eql(u32, m.path(), path)) return w;
    return null;
}

pub fn setRows(w: *flitz.Widget, n: u16) void {
    const i: *flitz.Input = @alignCast(@fieldParentPtr("widget", w));
    i.rows = n;
    w.relayout();
}

/// Items for an IconView. The pictures have the color of their number.
pub const Things = struct {
    count: usize,
    asked: usize = 0,
    named: usize = 0,
    /// Gives no pictures at first.
    is_slow: bool = false,
    side: u32 = 8,
    first: usize = 0,
    names: []const []const u8 = &.{},
    drags: usize = 0,
    rgba: [4 * 64 * 64]u8 = undefined,

    pub fn source(t: *Things) flitz.IconView.Source {
        return .{ .context = t, .vtable = &.{ .count = number, .item = item, .picture = picture } };
    }
    pub fn number(context: *anyopaque) usize {
        const t: *Things = @ptrCast(@alignCast(context));
        return t.count;
    }
    pub fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
        const t: *Things = @ptrCast(@alignCast(context));
        t.named += 1;
        std.debug.assert(i < t.count);
        return .{ .name = if (i < t.names.len) t.names[i] else "Thing" };
    }
    pub fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
        const t: *Things = @ptrCast(@alignCast(context));
        t.asked += 1;
        return if (t.is_slow) null else t.imageOf(i + t.first);
    }
    pub fn imageOf(t: *Things, i: usize) flitz.image.Image {
        const n = 4 * t.side * t.side;
        for (0..n / 4) |k| t.rgba[4 * k ..][0..4].* = colorOf(i);
        return .{ .width = t.side, .height = t.side, .rgba = t.rgba[0..n] };
    }
    pub fn colorOf(i: usize) [4]u8 {
        return .{ @intCast(i % 200), @intCast(i / 200 % 200), 99, 255 };
    }
    pub fn pixelOf(i: usize) u32 {
        const c = colorOf(i);
        return flitz.Color.rgb(c[0], c[1], c[2]).pixel();
    }
    pub fn startDrag(context: *anyopaque, v: *flitz.IconView) app.Error!bool {
        const t: *Things = @ptrCast(@alignCast(context));
        t.drags += 1;
        const text = try v.selectedText(testing.allocator);
        defer testing.allocator.free(text);
        try app.startDrag(&v.group.widget, text);
        return true;
    }
};

/// Another window, at the right of the first one. That is where the mouse is then, in the first one.
pub fn windowBeside(s: *Setup, first: *flitz.Window, w: i32, h: i32) !struct { *flitz.Window, i32 } {
    const window: *flitz.Window = try .create(w, h, "beside");
    try window.show();
    const x = first.widget().rect.right() + 20;
    try s.headless.post(window, .{ .rect = .init(x, first.widget().rect.y, w, h) });
    try s.headless.post(window, .focus_in);
    try s.headless.post(window, .focus_out);
    try s.headless.post(first, .focus_in);
    try app.check();
    return .{ window, x };
}
