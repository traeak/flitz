# flitz

A Zig library for graphical user interfaces, with the widget model and the look of FLTK 2. It began as a port of
[FLTK 2.0](https://github.com/traeak/fltk-2.0), whose C++ sources are there, and has since got layouts, tables, themes
from nine patch images, right-to-left text and more. It is not a part of the FLTK project.

    zig build                 # examples, in zig-out/bin
    zig build run-hello       # also run-button, run-nine_patch, run-theme, run-widgets, run-controls, run-table, run-two_lists, run-dates, run-sections, run-lines, run-monitors, run-keys, run-pointer, run-pen, run-metrics, run-chart, run-tags, run-viewer, run-icons, run-documents, run-filter, run-commands, run-meters, run-flow, run-scale, run-planner, run-hex, run-log, run-compare, run-sizes, run-gradient, run-curve, run-graph, run-timeline, run-heat, run-board, run-sketch, run-dock, run-chat, run-crop, run-sheet, run-flame, run-wave, run-map, run-piano
    zig build -l              # lists all of them
    zig build test            # needs no display

Windows are shown with Xlib on Linux and BSD, or with SDL 3 on any system:

    zig build -Dbackend=sdl3  # also for run-... and test; not needed on Windows and macOS

Needs Zig 0.17.1, and libX11 or SDL 3.2 or newer. At run time it needs the
Liberation or DejaVu fonts, see [Fonts](#fonts); `font_dirs` in the options of `flitz.init` adds
places to look for them. A smallest program:

```zig
const std = @import("std");
const flitz = @import("flitz");

pub fn main(process: std.process.Init) !void {
    try flitz.init(process.gpa, process.io, .{});
    defer flitz.deinit();
    const window: *flitz.Window = try .create(0, 0, "example"); // as large as its contents
    defer window.destroy();
    const button: *flitz.Button = try .create(&window.group, .{}, "&Close");
    button.widget.setCallback(close, null);
    try window.group.setLayout(flitz.layout.column(&.{flitz.layout.fixed(button)}), .{ .border = 20 });
    try window.show();
    try flitz.run();
}

fn close(w: *flitz.Widget, _: ?*anyopaque) void {
    w.topWindow().?.hide();
}
```

## Differences from the C++ version

- A `Widget` has a `rect`; it is not one. `Group` embeds a `Widget`, and
  `Window` a `Group`. A custom widget embeds one of them and has a `VTable`.
  `flitz.fields` helps with those that have a text field and something beside it, as `DateInput` does,
  and `flitz.in_place` with those that open a field over a name to change it, as `IconView` does.
- The parent is an argument of `create`; there is no begin() and end().
  Groups own their children.
- Styles have optional fields and a parent. `widget.setStyle(.color, .red)`
  changes one widget, `Button.default_style` all buttons.
- Drawing goes through a `Canvas` that is passed to `draw`. It renders into
  memory with its own rasterizer and TrueType reader, so that a window looks
  the same on every backend.

## Sizes and layouts

Every widget has `measure`, which tells how big it should be for its contents;
`fit` makes it that big, and `wanted` overrides it. Groups and windows can place
their children by that, with rows and columns in the manner of fltkl:

```zig
try window.group.setLayout(column(&.{
    fixed(name),
    grow(notes),
    fixed(row(&.{ grow(space), fixed(ok), fixed(cancel) })),
}), .{});
```

A window that is created with size 0, 0 gets the size of its contents, and cannot
be made smaller. The layout follows when labels change or widgets are hidden.
Labels to the left of the widgets in a column line up, also if such a widget is the first one of a row. Compared to fltkl:
`presize` is `measure` and `fit`, `GroupStack` is `stack`, `presizeToMaxWide` is
`sameWidth`, and brackets in a `LayoutAdder` are `grow`. See src/Layout.zig.

Sizes that depend on text come from the font, and not from numbers of pixels:

```zig
const m = try flitz.app.fonts.metrics(font, size); // ascent and descent
const wide = try flitz.app.fonts.width(font, size, "00000.00");
total.wanted = .{ .w = @intFromFloat(@ceil(wide)), .h = @intFromFloat(@ceil(2 * (m.ascent + m.descent))) };
```

A widget that draws text itself does the same in its `measure`, and calls `relayout` when the font changes. All of these are in
units, see [High resolution screens](#high-resolution-screens). The `spacing` and `border` of a layout, 5 if nothing else is said, are for labels
of the normal size, 12. They follow the `label_size` in the style of the group: with 24 they are twice as large, also those that a program sets.
Those of a `PackedGroup` and a `ToolBar` do the same, and `Widget.scaled` does it for other widgets. A `gap` stays as large as it is.
On macOS the `border` of a whole window is 12 if nothing else is said, as the corners of windows are very round there.
examples/metrics.zig has two such widgets and lets the font change; most other examples have layouts, too.

In a `TiledGroup` the user can drag the edges between the children. `setTiles`
takes the same rows and columns; what was dragged is kept when the window changes
size or a tile is hidden for a while. As in FLTK 2 it also works with rectangles
that cover the group. See examples/tiles.zig.

## Properties and charts

A `PropertyList` has names at the left, and at the right a widget to change each of them, which can be any. FLTK 2 has neither this nor charts:

```zig
const list: *flitz.PropertyList = try .create(&window.group, .{});
_ = try list.addHeading("&Text"); // Closes and opens what follows.
const size: *flitz.ValueInput = try .create(&list.group, .{}, "");
_ = try list.add("&Size", size);
```

- The names are as wide as the widest one needs. The user can drag the edge behind them, and a double click there undoes that.
- A row is hidden, shown and destroyed along with its widget. The callbacks are those of the widgets.
- It is as high as its rows. Put it into a `ScrollGroup` if there are many. For thousands there is the `Table`.

A `Chart` shows numbers as bars, as bars on top of each other, or as lines:

```zig
const chart: *flitz.Chart = try .create(&window.group, .{}, "Rain");
try chart.setNames(&.{ "Jan", "Feb", "Mar" });
const north = try chart.addSeries("North", &.{ 82, 61, 58 });
try chart.setValues(north, &.{ 80, 65, 58 }); // It copies them.
chart.setKind(.lines);
```

- The scale has round numbers with room for everything, and begins at zero for bars. `minimum` and `maximum` set its ends, and `format` writes the numbers.
- The mouse and the arrow keys choose a group (`current`), and all its numbers are shown beside it. A click or the enter key calls back.
- What is no finite number is a gap.
- All sizes come from the `text_size` of its style. `rows` is how many lines of text high it wants to be.
- There are eight colors, in an order in which neighbors also differ for people who see fewer of them, and other ones for a dark
  background. Further series are gray. There is only one scale, as two of them suggest what is not there.
- From right to left the first group and the numbers of the scale are at the right.
- There are no pies, no dots without lines, no scale for time or logarithms, and no zooming.

See examples/chart.zig.

## Messages and choosers

```zig
if (!try flitz.dialog.ask("Delete {s}?", .{name})) return;

const result = try flitz.FileChooser.ask("Open", .{
    .kind = .open_many,
    .filters = &.{.{ .label = "Pictures", .pattern = "*.{png,jpg}" }},
}) orelse return; // canceled
defer result.deinit();
for (result.paths) |path| try open(path);

const choice = try flitz.ColorChooser.ask("Color", .{ .color = old }, .{ .alpha = true }) orelse return;
const font = try flitz.FontChooser.ask("Font", .{ .font = .helvetica, .size = 12 }) orelse return;
```

`dialog` has `message`, `alert`, `ask`, `choice`, `input` and `password`. All of
these wait for the user. `FileChooser`, `ColorChooser` and `FontChooser` are also widgets that can
be placed in any window.

The file chooser looks like the rest but works differently from the one in FLTK 2.
The directory is a row of buttons, and there is a list of places. The columns with
size and date sort the files. The name field completes names (except for saving),
and takes paths, `~` and patterns such as `*.zig`. Saving asks before it replaces a
file. Paths in the result are always absolute. See examples/choosers.zig.

With `FileChooser.use_system = true` it asks with the dialog of the system instead. On Linux and BSD that is the one of
the desktop, such as GNOME or KDE, which programs reach through D-Bus and xdg-desktop-portal; the library for D-Bus is
only loaded then. On Windows and macOS SDL opens it, so that needs the SDL3 backend. Where there is no such dialog
the chooser of flitz opens as before. The result is the same, but the system decides about places and previews, and always asks
before it replaces a file. Filters on Windows and macOS are for the ends of names only, such as `*.{png,jpg}`; with others it
is the chooser of flitz there. A program can only close the dialog early on Linux and BSD.

With `FileChooser.favorites = &prefs` the user can add directories to the places, and
the Preferences (see below) remember them. Without that there is no check button for it.

`FileIcon` has the small pictures for kinds of files. They go by the name, and a program
can put its own first:

```zig
flitz.FileIcon.own = &.{.{ .pattern = "*.blend", .symbol = &cube.symbol }};
```

The icon files of the system, which FLTK 2 could load, are not used.

`ColorInput` is a field for a color, with a sample that opens the chooser. FLTK 2 has nothing like it:

```zig
const i: *flitz.ColorInput = try .create(&window.group, .{}, "&Background:");
try i.setValue(.white);
if (i.value()) |color| ...; // Null while the field is empty, or the text is no color. isEmpty() tells which.
```

The user can type #ff8000, with or without the #, or one of the names that the web has for colors, such as steelblue. Alt and the
down key open the chooser, too. With `allows_none` it has a cell for no color. There is no alpha in it.

`ColorMap` shows the 256 colors that have an index, and `ColorMap.ask` opens them at the
mouse, as `show_colormap` did. The label of a context menu is a title above its items.

## Bars

```zig
const work: *flitz.PackedGroup = try .create(&window.group, .{});
try work.pack(.top, menu_bar);
try work.pack(.left, tools); // a BarGroup, which the user can close
try work.pack(.bottom, status);
try work.fill(text);
```

A `PackedGroup` puts its children against its sides in their order; `Widget.side`
says which one. In FLTK 2 that depended on the order around the resizable child.
Shortcuts for what is in a closed `BarGroup` still work. A `StatusBar` shows three
texts, and is placed like any other widget. `ComboBox` stands for the ComboBox and
the InputBrowser of FLTK 2; its list is a menu. See examples/bars.zig.

Pressing and releasing alt opens the first menu of a menu bar, and doing it again closes
it. FLTK 2 only selected the title. The items of an open menu show their `tooltip`.

Holding alt and dragging moves the content of a `ScrollGroup`, unless the click is on
something that uses it itself. Many window managers on X11 take alt and the mouse for
moving windows, so there it never gets to the program. `drag_scrolls` turns it off. As in
FLTK 2 a ScrollGroup does not follow the focus; `reveal` scrolls to a widget.

### Tools without room, and messages

```zig
const tools: *flitz.ToolBar = try .create(&work.group, .{});
const cut: *flitz.Button = try .createHighlight(&tools.group, .{}, "Cu&t");
_ = try flitz.Divider.create(&tools.group);

const telling: *flitz.MessageBar = try .create(&work.group, .{}); // Hidden until open() or tell().
telling.group.widget.setCallback(told, null); // telling.chosen is the button, or null.
try telling.open("The text is gone.", .{ .buttons = &.{"&Undo"}, .seconds = 10 });
try telling.tell(.failure, "Cannot read {s}", .{name});
```

- What has no room in a `ToolBar` is in a menu, which an arrow at the end opens. Shortcuts work there, too. A button without
  a label has its tooltip as text in the menu.
- Only buttons and dividers can be in that menu. A field or a `ComboBox` that has no room cannot be used until there is some,
  so put these first.
- A `ToolBar` only measures as long as its arrow, so that a window can become smaller than all the buttons. What else is in the
  window has to make it wide enough at the start, or `wanted.w` of the bar, which is then the least width, too.
- A `MessageBar` does not take the focus and does not make the window wider, but higher if there is no room for it. If a
  line is too long the tooltip has all of it. The escape key closes the bar only while the focus is in it.
- With `seconds` it closes by itself, but not while the mouse is on it or the focus is in it. A new message replaces the old
  one, which does not call back.
- `Menu.fills` is called before a menu opens, for items that are only known then, such as the files that were open last.

FLTK 2 has neither. See examples/bars.zig.

### As many beside each other as there is room for

A `FlowGroup` places its children as words in a text: beside each other, and in the next line when there is no more room. It
is for many buttons or checks, and has no counterpart in FLTK 2:

```zig
const topics: *flitz.FlowGroup = try .create(&window.group, .{});
for (names) |name| _ = try flitz.Button.createCheck(&topics.group, .{}, name);
topics.equal = true; // As wide as the widest, so that they are below each other, too.
topics.alignment = .fill; // Or .start, .center and .end, for the room that is left in a line.
topics.least_per_line = 3;
```

- Each child is as wide as it measures, with its label, and all in a line are as high as the highest. Their order is the one of the
  tab key. Hidden ones take no room.
- Its height follows from its width. In a layout it gets that height by itself before anything is drawn, what is below moves, and a
  window becomes higher if there is no room. Other widgets can do that with `flitz.layout.LateHeight`. Making it wider does not make the window lower again, but then the user can do that.
- It asks for the width of the widest child, or of `least_per_line` of them, and a window with a layout cannot get narrower than that.
  So something else in the window, or `wanted.w`, which is then the least width, has to make it wide enough at the start.
- If there may be more than fit in the window put it into a `ScrollGroup` that has `area.horizontal = .never`.
- `spacing`, `line_spacing` and `border` follow the `label_size` of the group, as those of a layout.
- For thousands of things there is the `IconView`, which only asks for those that can be seen.

See examples/flow.zig.

## Sections

A `SectionGroup` has a heading that opens and closes what is below it:

```zig
const s: *flitz.SectionGroup = try .create(scroll.content, .{}, "&Sound");
const volume: *flitz.ValueSlider = try .create(.horizontal, s.inside, .{}, "Volume:");
try s.inside.setLayout(column(&.{fixed(volume)}), .{});
_ = s.setOpen(false); // Does not call back.
```

- What is below it in a column moves. A window with a layout grows if there is no room, but does not become smaller again, so a
  `ScrollGroup` is a good place for sections.
- The left and right keys close and open it while its heading has the focus, and so do the space and enter keys. If the focus
  is inside when it closes, the heading gets it.
- Shortcuts for what is inside do nothing while it is closed, unlike those in a `BarGroup`.
- `Button.createArrow` is the heading alone, for showing something in another place.

FLTK 2 has none of this. See examples/sections.zig.

### A panel that a button opens

A `Popover` is for what is needed only now and then, such as a filter or a few settings:

```zig
const filter: *flitz.Popover = try .create(&window.group, .{}, "&Filter");
const name: *flitz.Input = try .create(filter.inside, .{}, "&Name:");
try filter.inside.setLayout(column(&.{fixed(name)}), .{ .border = 8 });
```

- It opens below the button, or above it if there is only room there, and is as large as its contents need. It follows them
  if they change.
- It stays open while its widgets are used, with their lists, menus and dialogs. Meanwhile the rest of the program goes on, but
  gets no events from the user.
- A click elsewhere in the program closes it and does nothing else, also one on the button. The escape key closes it, too, but in
  a field that first takes back what was typed there, as always, also if that was before the panel was opened again. It also closes when the window moves or loses the focus. Each time it
  calls back, which is not so for `close`; `open` opens it.
- Its first widget gets the focus, or the one that had it when the panel was open before. After that, what had it outside gets
  it back.
- `fills` is called each time before it opens, to show what is current.
- With X11 a click on something that does not take the focus from the window, as the background of some desktops, does not
  close it.
- With X11, other programs cannot drop anything into it, but widgets of the same program can.
- `Button.createOpener` is the button alone, for opening something else.

FLTK 2 has none of this. See examples/filter.zig.

### Finding a command

A `CommandFinder` is for programs with so many menu items that nobody knows where all of them are. The user types a part of
the name, and the enter key or a click does it:

```zig
const finder: *flitz.CommandFinder = try .create(&window.group, .{}, "Find a &command", menu);
_ = try menu.add("&Help/&Find a command...", .parse("Ctrl+Shift+P"), .{ .function = find }); // Calls finder.open().
```

- It shows all that can be chosen in the `Menu` right now, with the menu each command is in, its shortcut, and whether it is
  checked. It looks again each time it opens, so there is nothing to register.
- Several words may be in any order, and each may be in the name or in the menus around it. Names that begin with the text
  are first, then those in which a word begins with it. Large and small letters are the same if they are ASCII.
- The up, down and page keys go through the list while the field keeps the keyboard. The escape key closes it.
- A command is done as if it was chosen in the menu, after the focus is back where it was. So it may work on what is
  selected there. `Menu.choose` does the same for a program.
- It is a `Popover`, so what is said above is also true for this.

FLTK 2 has none of this. See examples/commands.zig.

## Text display and editor

```zig
const editor: *flitz.TextDisplay = try .createEditor(&window.group, .{}, "");
try editor.setBuffer(&buffer); // optional, to share a TextBuffer
editor.setHighlighter(.{ .function = colorLine }, &styles);
editor.setWrap(true, 0);
```

`TextDisplay.create` makes one that only shows the text. Unless lines are wrapped only
those that can be seen are measured. The highlighter gets one line at a time and a
state from the line before. After a change it runs again until the states are the
same as before. `TextBuffer` has undo and redo, searching, loading and saving. A
`key_hook` stands for the key binding table of FLTK 2. Left out are rectangular and
secondary selections, several of the cursor shapes, and styles in a second
buffer.

`FindBar` finds and replaces in one. FLTK 2 has nothing like it:

```zig
const finding: *flitz.FindBar = try .create(&window.group, .{}, editor); // Hidden until open().
_ = try menu.add("&Edit/&Find...", .{ .key = .char('f'), .ctrl = true }, .{ .function = find });
try finding.open(false); // In find(). With true also for replacing.
```

- It finds while the user types and tells how many there are, such as "3 of 17", but does not count further than 1000. What is
  selected when it opens is what to find.
- Enter and F3 go to the next one, and with shift to the one before. Escape closes the bar. F3 works in the text, too, while
  the bar is there. The number is not counted again while the user types in the text.
- Replacing all of them is one step for undo.
- `setDisplay` is for another text, such as in another tab. Give it null before the display is destroyed.
- Small and large letters are only the same if they are ASCII, and it finds no patterns.
- `FindBar.texts` is for other languages.

See examples/editor.zig.

## Dials, clocks and pages

`Dial` has three looks, and like `Clock` stays round if there is more room to one
side; in FLTK 2 they became ellipses. A `ThumbWheel` is for numbers without an end:
set its range to infinity. A `Clock` only wakes the program while it can be seen. Without
a C library it shows UTC. `WizardGroup` has room
for the largest of its pages. A CycleButton is a `Menu` with the look `.cycle`. See
examples/dials.zig.

`RangeSlider` has two knobs, which FLTK 2 has not:

```zig
const price: *flitz.RangeSlider = try .create(.horizontal, &window.group, .{}, "");
price.setRange(0, 200, 5);
price.setValues(40, 120);
price.widget().setCallback(changed, null); // Uses price.low() and price.high().
```

- The part between the knobs can be dragged, too, which moves both. `least` is how near they can come to each other.
- The tab key goes from one knob to the other before it leaves the slider. The wheel moves the one that is nearer.
- The numbers are at the edges between the knobs, so that these never cover each other.
- The scale and the direction are those of its `slider`, such as `price.slider.ticks`. See examples/controls.zig.

`ProgressBar.setBusy` is for work of which nobody knows how long it takes: a part of the bar moves to and fro, without a
number. The event loop has to run for that, and it only wakes the program while the bar can be seen.

A `Meter` is for numbers that go up and down, such as how loud something is or how full a disk is:

```zig
const level: *flitz.Meter = try .create(.horizontal, &window.group, .{}, "Level:");
level.setRange(-60, 6);
try level.setZones(&.{ .{ .from = -12, .color = yellow }, .{ .from = 0, .color = red } }); // Copies them.
level.hold = 1.5; // For so many seconds a mark stays at the highest place.
level.shows_scale = true;
level.setValue(-20);
```

- Each zone goes on to the next one. Below the first one the bar has the `selection_color`. The part that is not filled
  shows the same colors, but lighter, so that everybody can see where they begin.
- The scale has round numbers, as many as there is room for. `format` writes them in another way, such as "-20 dB".
- `highest` is where the mark is. `blocks` divides the bar.
- Like a ProgressBar it is not mirrored in programs that are read from right to left.

FLTK 2 has none of this. See examples/meters.zig.

`GradientInput` is for colors that run into each other:

```zig
const gradient: *flitz.GradientInput = try .create(&window.group, .{}, "Colors:");
try gradient.setStops(&.{ .{ .at = 0, .color = .yellow }, .{ .at = 0.4, .color = .red }, .{ .at = 1, .color = .black } }); // Copies them.
const half_way = gradient.value(0.5); // Or flitz.GradientInput.colorAt() for stops of one's own.
```

- A click on the bar adds a color, and a double click there or on a pin opens a window to choose another one. Pins can be dragged past
  each other, and are gone if they are dragged far away. The escape key undoes that until the button is released. Two always
  stay.
- With the keyboard: left and right move the pin, with shift ten times as far, up and down go to the others, insert and delete
  add and remove one, and enter chooses its color.
- `current` is the pin that the user chose last. `setColor` and `moveTo` change it, such as from fields beside the bar.
- Like a slider it is not mirrored in programs that are read from right to left.

FLTK 2 has no such thing. See examples/gradient.zig.

`PointInput` sets two numbers at once with a point in a field, like the positioner of FLTK 1, and `CurveInput` has a curve through
points, such as for the brightness of a picture:

```zig
const light: *flitz.PointInput = try .create(&window.group, .{}, "Light");
light.setRange(.across, -100, 100, 1); // At the left, at the right, and only multiples of this.
light.setRange(.up, -100, 100, 1); // At the bottom and at the top.
light.setValues(-40, 60); // light.across.value and light.up.value are what the user has chosen.

const curve: *flitz.CurveInput = try .create(&window.group, .{}, "Brightness");
try curve.setPoints(&.{ .{ .x = 0, .y = 0.1 }, .{ .x = 0.4, .y = 0.3 }, .{ .x = 1, .y = 1 } }); // All from 0 to 1. Copies them.
const y = curve.value(0.5); // Or flitz.CurveInput.valueAt() for points of one's own.
```

- The arrow keys move the point, with shift ten times as far. The escape key undoes what the mouse does until the button is
  released.
- In a curve a click adds a point, and dragging one out of the field removes it. Two always stay, and they cannot go past each
  other. With the keyboard: page up, page down, home and end choose a point, and insert and delete add and remove one.
- The curve never goes above or below both of the points around it. With `smooth = false` it has straight lines.
- `current` is the point that the user chose last, and `moveTo` moves it. `divisions` is for the lines behind the curve.
- Neither is mirrored in programs that are read from right to left.

See examples/curve.zig.

`PageBar` has numbers for pages, such as those of a long list of results: 1 … 4 5 6 … 20.

```zig
const numbers: *flitz.PageBar = try .create(&window.group, .{}, "Page:");
numbers.setPages(20);
numbers.widget.setCallback(show, null); // Uses numbers.value, which is 0 for the first one.
```

- It shows as many numbers as there is room for, and with five or more always the first and the last. A click on "…" goes to the
  middle of what is left out there.
- The arrow keys go to the next page, page up and page down ten further, and home and end to the first and last one.

FLTK 2 has no such thing. See examples/compare.zig.

`Rating` is a row of stars, for how good something is:

```zig
const stars: *flitz.Rating = try .create(&window.group, .{}, "Rating:");
stars.step = 0.5; // Half stars count, too.
stars.setValue(3.5);
```

- The user clicks on a star, or drags over them; the escape key ends that. The arrow keys and the digits work, too.
- A click on the value that it has already goes back to 0, unless `can_clear` is false. `stars` is how many there are.
- With `read_only` it only shows something, such as an average of 4.3, with a part of a star.

FLTK 2 has no such thing. See examples/controls.zig.

`StepBar` shows the steps of something that is done one after the other, such as the pages of a `WizardGroup`: a number and a
name for each, and a check mark once it is done.

```zig
const steps: *flitz.StepBar = try .create(.horizontal, g, .{});
try steps.setSteps(&.{ "Place", "Parts", "Ready" });
steps.widget.setCallback(goTo, null); // pages.setCurrent(pages.group.children.items[steps.value]);
steps.setValue(1); // The first one is done.
```

- The user can click on the steps where they were already, or go there with the arrow keys. `reach` is the last one of these;
  set it to a lower one if later steps have to be done again. With `can_choose = false` it only shows something.
- If there is not enough room for all names only the current step has one. A `.vertical` one always has all of them.

FLTK 2 has none of this either. See examples/dials.zig.

`Label` is text that belongs to another widget, from fltkl: a click on it, or the letter
after its `&`, works like one on the button, or moves the focus there. It has the
tooltip of the widget and is gray while that is inactive. `createLeading` puts it at the
right of its room, for in front of a field.

There is no AlignGroup, as labels line up in a `column`; no InvisibleBox, as a plain
`Widget` or `layout.space` does the same; and no Adjuster, which FLTK 2 calls
deprecated.

### Tabs for documents

A `TabGroup` can do more than in FLTK 2 if it is told to:

```zig
tabs.keeps_width = true;
tabs.moving = true;
tabs.closing = .{ .context = &data, .close = close };

fn close(context: *anyopaque, t: *flitz.TabGroup, card: *flitz.Widget) flitz.app.Error!void {
    if (isSaved(card) or try flitz.dialog.ask("Close {s} without saving?", .{card.label})) card.destroy();
}
```

- The tab in front has the color of the `TabGroup`, as the edge around its card, with a line in the selection color. The others are a little darker.
- With `keeps_width` the tabs do not get narrower when there are many. The mouse wheel scrolls them, and an arrow at the end
  opens a menu with all of them. The one that comes to the front is scrolled to where it is seen.
- With `closing` each tab has a cross. A click with the middle mouse button does the same, and so does the delete key while the tabs
  have the focus. Nothing is closed until the program destroys the card. `accepts` tells which cards have a cross.
- When the card in front is destroyed the next one takes its place, or the one before if it was the last.
- With `moving` the user can drag a tab to another place, and escape puts it back. Alt with the left and right keys does the same while
  the tabs have the focus. The order of the children changes with it, and `move` does that from the program.
- With `receiving` a `TabGroup` takes tabs that the user drags out of another one, if that has `moving`. A line
  shows where. The other one can be in another window, which is raised then and asks the system for the focus. `tabs.receiving = .{}` takes all, and `accepts` can refuse some, such as in a program with several kinds of cards.
  Alt and shift with the left and right keys sends the card in front to the next group, those in other windows last. The card is the same widget as before,
  with all that is in it, and a group that has given away its last card is empty.
- With `leaving` a tab that is dropped outside of all windows of the program gets a new one. The pointer changes where that would happen. The program creates the window,
  and `TabGroup` puts the card into it, and shows it with the tab below the mouse. Alt and shift with the up key does the same:

  ```zig
  tabs.leaving = .{ .context = &data, .open = open };

  fn open(context: *anyopaque, from: *flitz.TabGroup, card: *flitz.Widget) flitz.app.Error!?*flitz.TabGroup {
      const window: *flitz.Window = try .create(0, 0, "Documents"); // Without show().
      ...
      return tabs; // The TabGroup in it, or null if the card should stay where it is.
  }
  ```

- The callback can look at `reason`, which is `.chosen`, `.moved`, or `.gave` and `.received` for the two groups of a card that
  has changed its group.
- With Wayland tabs cannot be dragged to other windows, as programs do not know there where their windows are. The keys do
  go to other windows. For the same reason a tab only gets a new window by dragging while there is no other one, and the system chooses its place.
- If the tabs do get narrower the cross goes away when there is no room for it.

See examples/documents.zig.

### Panels that the user arranges

A `DockGroup` has panels around the main part of a window, such as those of an editor. FLTK 2 has nothing like it. The user puts them
beside each other or together, with a tab for each, drags the edges between them, takes some out into windows
of their own, and closes those that are not needed:

```zig
const dock: *flitz.DockGroup = try .create(&window.group, .{});
const text: *flitz.TextDisplay = try .createEditor(&dock.group, .{}, "Text"); // The label is on the tab.
const files: *flitz.Browser = try .create(&dock.group, .{}, "Files");
const messages: *flitz.LogView = try .create(&dock.group, .{}, "Messages");
try dock.add(&text.group.widget, .{ .can_close = false });
try dock.add(&files.group.widget, .{ .side = .before }); // At the left of all that is there.
try dock.add(&messages.group.widget, .{ .near = &text.group.widget, .side = .below });
dock.main = &text.group.widget; // Gets the room that is left over.
```

- Panels begin with the size that they measure. After the user has arranged something the group keeps the size that it wants, so the window
  does not grow.
- A tab that is dragged to a side of a panel gets a place of its own there, and one in the middle or on the tabs goes with the
  others. At the edges of the whole group it gets all of that side. A frame shows where it would go, and the escape key ends it.
- A tab that is dropped outside of all windows of the program gets a window of its own, which can take others, too. From there it can be
  dragged back. Closing the window closes its panels, and they open together again. It goes away with the window of the group, and
  stays above that. The main panel always stays in the group, and with `has_windows = false` all do.
- With the keyboard, while the tabs have the focus: ctrl and shift with an arrow key takes a panel away from the others at its place, or to a
  side of the whole group if it is alone. Alt and shift with the left and right keys sends it to the next place, and with
  the up key to a window of its own. There ctrl and shift with an arrow key brings it back.
- `takeOut` puts a panel into a window from the program, and `windowOf` tells which one it has.
- `close` and `open` do what the cross on a tab does, and the opposite, such as for a menu. A panel is only hidden meanwhile, and goes to
  where it was, with the size that it had. `isOpen` tells which it is.
- `save` describes the arrangement as text, such as for [Preferences](#preferences), and `restore` reads that. Give the panels names in
  `add` that stay the same in all languages. If the text is something else `restore` returns false and changes nothing.
- After a callback `reason` is `.chosen`, `.moved`, `.closed` or `.resized`, and `current` the panel.
- Panels cannot go to another `DockGroup`. The edges can only be moved with the mouse, and there are none in the windows, where all panels
  are tabs beside each other.
- With Wayland dragging works as with [other tabs](#tabs-for-documents): not between windows, but the keys do that.

See examples/dock.zig.

## Dates

`Calendar` shows a month, and `DateInput` is a field with an arrow that opens one. FLTK 2 has neither:

```zig
const d: *flitz.DateInput = try .create(&window.group, .{}, "&From:");
try d.setValue(.today());
d.limits = .{ .minimum = .today(), .accepts = isWorkday }; // Others are gray, and cannot be chosen.
if (d.value()) |date| ...; // Null while the text is no date, or not within the limits.
```

If the field may be left empty set `allows_none`, and ask `isEmpty()`, which tells an empty field from a text that is no date.

`DateInput.createPeriod` is for all from one date to another:

```zig
const stay: *flitz.DateInput = try .createPeriod(&window.group, .{}, "&Stay:");
if (stay.period()) |p| ...; // p.first, p.last and p.days()
```

- The text is that of two dates, as in 2026-12-24 - 2026-12-31. Only one date is a period of one day. The calendar stays open until
  both ends are chosen. `setPeriod`, `limits` and `crosses` are as in the calendar, see below. `Date.Period` can also read and write
  the text without a field.
- The arrow keys go to other days, home and end to the ends of the month, page up and down to other months, and with shift to
  other years. The wheel also turns the pages, and a click on the name of the month goes back to today.
- With `picks_period` a calendar is for all from one day to another. The user drags over them, or clicks on both ends, also in
  different months. Shift with a click or with the keys moves the end, and ctrl with page up and down goes to other years.
  `setPeriod` sets it, and `period()` has the first and the last day, and how many there are. The callback already comes for the
  first click, when it is one day and `awaits_end` is set. The ends are always days that can be chosen, but there may be others
  between them, such as weekends; with `crosses = false` it stops before those.
- The escape key brings back what was chosen before, while the mouse button is still down.
- With `receiving` things from other widgets can be dropped on a day, such as an entry of a planner. Its `accepts` says for which days,
  and the one below the mouse is marked. For an arrow it is asked with null; if that is true, holding something there turns the page after
  `Calendar.turn_delay` (0.8 seconds), and so on. This does not change what is chosen. See [Drag and drop](#drag-and-drop).
- `Date.format` is for all fields: 2026-12-24, 24.12.2026 or 12/24/2026. The first one can always be typed, too.
- `Calendar.first_day`, `month_names` and `day_names` are for other countries and languages. The language of the system is not
  asked. `shows_weeks` adds the numbers of the weeks, by the rules of ISO.
- `Calendar.ask` opens one at any widget and waits, and `Calendar.askPeriod` is the same for a period.
- `Date` can count days and months, for the years from 1 to 9999. Like the clock, `Date.today` is in UTC
  without a C library.

`TimeInput` is a field for a time of the day, with two buttons like those of `ValueInput`:

```zig
const t: *flitz.TimeInput = try .create(&window.group, .{}, "&At:");
try t.setValue(.init(9, 30, 0));
t.minutes = 15; // One step.
t.minimum = .init(8, 0, 0);
if (t.value()) |time| ...; // Null while the text is no time, or not within the limits.
```

- The buttons, the up and down keys and the wheel change the part with the cursor: the hours, minutes, seconds, or am and pm.
  With the cursor at the end that is the minutes. They go around midnight, unless there is a limit.
- `Time.format` is for all fields: 18:30 or 6:30 pm. Both can always be typed, and also 1830. `shows_seconds` adds the
  seconds.
- `Time.now` is in UTC in the same places as `Date.today`.

See examples/dates.zig.

## Appointments

These widgets are in a module of their own, `flitz_calendar`, which is in the directory `calendar`. A program that has appointments adds it in its build.zig
beside flitz, and all others do not need to know about it:

```zig
const flitz = b.dependency("flitz", .{ .target = target, .optimize = optimize });
exe.root_module.addImport("flitz", flitz.module("flitz"));
exe.root_module.addImport("flitz_calendar", flitz.module("flitz_calendar"));
```

```zig
const calendar = @import("flitz_calendar");
flitz.Theme.more_styles = calendar.styles; // Only if there are themes with sections for these widgets.
```

A `Planner` shows one or more days beside each other with the hours down the side, a month, or a list, and what is to happen in them. FLTK 2 has
nothing like it. The program keeps the entries, in any order, and the planner asks for them:

```zig
fn count(context: *anyopaque) usize { ... }
fn entry(context: *anyopaque, i: usize) error{OutOfMemory}!calendar.Planner.Entry {
    return .{ .start = list[i].start, .end = list[i].end, .all_day = list[i].all_day, .name = list[i].name, .color = list[i].color };
}
fn change(context: *anyopaque, i: usize, when: calendar.Planner.When) error{OutOfMemory}!?usize {
    list[i].start = when.start;
    list[i].end = when.end;
    list[i].all_day = when.all_day;
    return i; // Its number now, or null if it has to stay where it was.
}
...
const p: *calendar.Planner = try .create(&window.group, .{}, "");
p.setSource(.{ .context = &data, .vtable = &.{ .count = count, .entry = entry, .change = change } });
```

- A `Moment` is a `Date` with a `Time`. An entry can go over midnight, and is then seen in both days. Those at the same time are
  beside each other.
- With `change` the user can drag an entry elsewhere, also to another day, and drag its upper or lower edge. With `add` they can
  drag over an empty place or double click there, with `remove` the Delete key works, after which the next entry is the current one, and with `rename` F2, or typing the name
  of a new one. What the source does not have the user cannot do, and an entry can be `read_only`.
- The program hears of a change once, when the mouse button goes up. The escape key ends the dragging before that. Times go
  to multiples of `step`, which is 15 minutes. Near the upper and lower edge it scrolls.
- Holding what is dragged at the left or right side, or beside the days, shows the next ones after `Planner.turn_delay` (0.8 seconds), and so on
  until the mouse goes back. In a month above and below are for that, too. The wheel (in a month) and page up and down do the same at once. The
  planner calls back with `.turned` then, and a program that only has the entries of these days can get the others and call
  `entriesChanged`. It has to keep the one that is dragged, and set `current` if that has another number now.
- The arrow keys go to other entries. With alt they move the current one by a step or a day, and with alt and shift they
  move its end. Insert adds one behind it, and page up and down show other days.
- An entry with `all_day` is above the hours, over all of its days, such as a holiday. With `all_day_row` the user can add some
  there, and drag others there and back to the hours, where they get a time again. `add` and `change` are told so. More than
  `most_rows` of them above each other are only counted, until the user clicks there.
- An entry with a `repeat` is seen on all days on which it happens again. A `Repeat` is for every so many days, weeks, months or
  years, for some days of the week (`Repeat.workdays`), for the second Tuesday of a month, or with `last` for its last Friday or its
  last day. It ends with
  `until` or after so many `times`, or never, and `except` has the days that are left out. `next` and `includes` also work
  without a planner.
- If the user moves or removes one of those that repeat, then `change` and `remove` get the day on which it began before, as
  `occurrence`. The program decides what this means: for all of them it moves the first one by as many days, with
  `Repeat.moved`, which knows about the days of the week and "except", and for only this one it adds the day to `except` and makes a new entry. The example
  asks the user. A new name is for all of them.
- An entry with a `check`, true or false, is a task: it has a box in front of its name. A click there or the space key calls the `check` of the source, also if
  the entry is `read_only`, and then back with `.checked`. If it repeats only the box of the first one works, as the later ones come after it.
  If something has no length, such as when a task is due, only one time is written. An entry that is `hidden` is not shown, but the others keep their
  numbers. The user can move a task, but not make it longer.
- With `dragged` in the source, things from other widgets can be dropped in the planner, such as tasks from a list. If
  `app.current.dragged_from` is that list it returns the number of the entry that the user drags, which can be a `hidden` one without a date. The planner
  shows where it would be, and calls `change` when it is dropped. In a month it keeps its time, and is for the whole day if it has none. The list
  needs a `dragging`, see [Drag and drop](#drag-and-drop). In an agenda, too,
  and there it can be dropped on the name or the entries of a day.
- With the `dragging` of the planner an entry can be dragged to other widgets, such as a task back to its list. The function in it is called when the
  mouse leaves the planner, and calls `app.startDrag`, or returns false for an entry that stays. If the user comes back with it, it is moved as if it had not
  been outside. Then it is only the sides inside of the planner that show other days, as beside it are the other widgets.
- `moveToDay` moves an entry to another day as if the user had dragged it there, and shows it: it keeps its time, and `change` is called. The example does
  this for what is dropped on a day of its small `Calendar`.
- With `kind = .month` it shows a month instead, with the weeks below each other and every entry as a line. Those that are in several days
  go through all of these. The user drags them to other days, where they keep their time. If a day has more than there is room
  for they are counted, and the tooltip has their names. A click there or on the number of the day calls back with `.day`, so that
  the program can show only the `chosen_day`, as the example does. The wheel and page up and down go to other months.
  `shownMonth` tells which one it is. `shows_weeks` adds the numbers of the weeks at the side, as in a `Calendar`.
- With `kind = .agenda` it is a list of what is to happen in the next `agenda_days`, which are 90, from the day of `showDay` on.
  Days without entries are left out, unless `shows_empty_days` is set. A click on the name of a day calls back with `.day`, too, and a double click
  beside it in the same line adds an entry to that day, as in a month. The user drags entries
  to other days, where they keep their time, and which have a frame then. With `shows_empty_days` the days without entries are there, too,
  in a paler color, so that something can be dropped on every day. The arrow keys stop there as well, where the insert key adds an entry, and
  `current_day` tells which day it is. The keys work as elsewhere, so they also move, add, rename and remove. It asks once for all entries, and then for those that
  it draws.
- Call `entriesChanged` and `showDay` after changing `kind`, and `entriesChanged` after `shows_empty_days`.
- An entry with a `zone` is meant at that time there, and shown at the time that it is in the `zone` of the planner, or where the
  user is if that is null. `change` and `remove` get the times and days of the zone of the entry. If it repeats, then on the days
  there, also when only one of the two places has put its clocks forward. The tooltip has both times. Without a zone it is at the
  same time everywhere, as are those for whole days.
- `Zone.load(gpa, io, "Europe/Berlin")` reads one from the files of the system. Windows has none, so there use `Zone.parse` with such
  a file that is a part of the program, or `Zone.fromRule("Berlin", "CET-1CEST,M3.5.0,M10.5.0/3")`. `Zone.user` is where the user
  is, on all systems. `convert` also works without a planner.
- `days` is how many are shown. With 7 it is a week that begins with `Calendar.first_day`. `showDay`, `turn`, `showTime` and `show`
  go to a day, a time or an entry.
- `work_start` and `work_end` are for the lighter part of the day, where it begins. `hour_height` follows the font, unless it is
  set.
- Call `entriesChanged` when the program has changed them. It then asks for all entries once. After that it only asks for those
  that it draws, so scrolling costs the same however many there are.
- The `place` and the text (`about`) of an entry are in its tooltip, below the name and the times. Of a long text it is the beginning.
- The callback comes for each of these, see `reason`. The names of the days are those of the `Calendar`.

Calendar files, such as those that other programs export and send with invitations (.ics, RFC 5545), are read and written by `calendar.ics`:

```zig
var file = try calendar.ics.parse(gpa, bytes, &zones); // A calendar.ZoneList, which gets the zones that are in the file.
defer file.deinit();
for (file.events) |e| ...; // start, end, all_day, zone, repeat and name are as in an entry of a planner.
try calendar.ics.write(gpa, io, writer, events, .{ .name = "Work" });
```

- An event also has a text (`about`), a `place` and a `uid`, by which another program knows it again. Keep that, and get one from
  `newUid` for a new event.
- `reminders` has the minutes before the start at which an alarm shows or plays something. Change the list, and `write` adds and leaves out
  alarms for that. All others, such as those that send a mail, stay.
- `color` is null for an event without one. Then it may be that of the whole calendar, `file.color`, as many programs only have colors for
  those. When writing, that one is in the options. The format only has names such as "steelblue", so `write` takes the one that is most like
  it, and adds the exact color for flitz.
- What has no field, such as guests, is in `other` as it was, and is written again. So a program that keeps the whole
  event loses nothing when it saves a file of another one.
- `file.skipped` is how many could not be read, and `file.without_end` how many are there without their end, as that is no time.
- `file.tasks` has the things to do. A `Task` may have a `start` and a time when it is `due`, both can be null, and with `all_day` they are
  days. `state`, `percent` and `priority` say how far and how important it is, and `setDone` changes what belongs to that. The `reminders` are
  relative to when it is due. When writing they are in the options:
  `.{ .tasks = file.tasks }`.
- A task can have a `repeat`, too, which counts from its start, or from when it is due if it has none. `task.finish(io, today)` is for one that is done:
  if it repeats it gets the dates of the next time, not before today, and stays open, and else it is done. `next` only tells what that would be.
  Single days of such a task that another program has changed are tasks of their own, and are not looked at for that.
- A rule that a `Repeat` cannot say exactly, such as "on the 1st and the 15th", is not made into something similar. Then
  `repeats_more` is set, the event has its first time only, and the rule is in `other`. This is also set if there are single
  days besides a rule.
- One of those that repeat may have been moved in the other program. It is an event of its own with the same `uid` and an
  `occurrence`, and its day is in the `except` of the other one. Those that were canceled are only counted. With `and_later` the other
  program means all later ones, too. This is written again, but here only that one day is another one.
- The zones are those of the system if it knows their names, and else what the file says about them, as for those of Outlook. If
  that does not help either, `zone_name` has the name, and `zone` is null. When writing, all zones that are used are described
  in the file.
- An event without a zone, or with `Zone.user`, is written as one that is at this time wherever somebody is. Give those a
  zone that others elsewhere should see at the right time.
- Free times and journals are not read. It needs no window, so it also works in programs without one.

`ZoneInput` is a field for a time zone. The user types a part of a city or a country, and a list shows what fits, with the time there:

```zig
var zones: calendar.ZoneList = .init(gpa, io); // It has to stay longer than the window. Several fields can have the same.
defer zones.deinit();
if (!try zones.addSystem()) try zones.add("Europe/Berlin", "Germany", "CET-1CEST,M3.5.0,M10.5.0/3");
const zone: *calendar.ZoneInput = try .create(&window.group, .{}, "&Zone:", &zones);
try zone.setValue("Europe/Berlin");
if (zone.value()) |z| ...; // A *const calendar.Zone, such as for a Planner. Store its name.
```

- `addSystem` takes the list of the system, with more than 400 places, and returns false where there is none, as on Windows. There,
  `add` those that the program needs. A zone is only read when it is shown or chosen.
- All words have to fit, so "us pacific" finds Los Angeles. Accents, as in "São Paulo", and large and small letters make no difference. As with other
  `Suggestions` the user can scroll if there are more than ten.
- The field shows the city, and behind it what time it is there, with the day if that is not the one of the user. `shows_time`
  turns this off.
- If nothing is typed yet, or a zone is complete, the down key shows places with the same clocks as those of the user, now and in half a year.
- `value()` is null for an empty field, too. `isEmpty` tells it from a text that is no zone.
- `setValue` also takes names that are not in the list but that the system knows, such as "US/Eastern", and adds them to it.
- The names of the countries are in English, as the system has them.

`RepeatInput` is for choosing how something repeats, for a `Repeat`:

```zig
const again: *calendar.RepeatInput = try .create(&window.group, .{}, "");
try again.setFirst(start); // The first day, as the days of the week and the month depend on it.
try again.setValue(entry.repeat); // Null for what happens only once.
entry.repeat = again.value(); // In its callback.
```

- The user chooses every how many days, weeks, months or years, on which days of the week or if a month has "day 23" or "the
  fourth Wednesday", or on the last one or the last day of the month if the first day is that, and an end: a last day, a number of times, or both. Below it are the first three dates.
- It only changes what the user changes. The days in `except` are not shown, but they stay, and the dates leave them out.
- It is as high as what it shows, so put it in a layout. The window becomes higher if there is no room. If it should keep its size,
  `resize` it before it opens to what `measureIn(window.widget())` returns, as the planner example does. That has room for all that can be chosen, and something
  else in the layout can have it until then. The windows of the forms below do this, and as widgets they have a `measureIn`, too.
- While the last day is no date yet, `value()` has the one before, and `isComplete()` is false. It calls back for that, too.
- `RepeatInput.texts` has the words for other languages. The names of the months and the first day of the week are those of the `Calendar`.

`AppointmentForm` has fields for all about one appointment: name, place, start and end, time zone, repeat, reminder, color and a text. In a window of
its own:

```zig
switch (try calendar.AppointmentForm.ask(gpa, "Appointment", event, &zones, .{ .can_remove = true })) {
    .canceled => {},
    .remove => ..., // The user wants to delete it.
    .done => |new| ..., // The new event. Its name, place and about are from gpa, and all else is as it was given.
}
```

- It is for a `calendar.ics.Event`, and changes only what the user changes, so alarms and guests from a calendar file stay.
- The end moves with the start, so that it is as long as before. For whole days the end is the last day. If the user turns
  "All day" off again the times are back.
- The user chooses one reminder from a list, which is another one for whole days. If the event has several, or another one, these are in the
  list, too, and stay unless the user chooses something else.
- The color can be left empty. Then `color` is null, for that of the calendar or whatever the program takes.
- If something is not complete, or it ends before it begins, a line below says so, and OK is gray.
- As a widget among others, use `create`, `setEvent` and `event`. It calls back for each change, and `problem` tells what is wrong.
- If only one of those that repeat should be changed, give it one with an `occurrence`, without the `repeat`. See `edit` in the example.
- `AppointmentForm.texts` has the words for other languages.

`TaskForm` is the same for a `calendar.ics.Task`, with `create`, `setTask`, `task` and `ask`:

```zig
switch (try calendar.TaskForm.ask(gpa, "Task", file.tasks[i], &zones, .{ .can_remove = true })) {
    .canceled => {}, // The user has changed nothing. A task that will not be done has the state .canceled.
    .remove => ...,
    .done => |new| ...,
}
```

- Both dates can be left empty. A new date is a whole day, until the user turns "All day" off. A date that is typed only in part, or a task that is
  due before it can begin, is a problem, which a line below shows.
- The state and how much is done go together: 100 percent is done, and less is started. A task that was done keeps its `done_at` if the user sets it to done
  again.
- The priority is none, high, medium or low, as most programs show it. The exact number stays unless the user chooses another one.
- The reminder is before the time when it is due, or before the start if there is only that.
- The repeat is only there if the task has a date. If the user sets one that repeats to done, that is for all of its days, and the form says so. For only one
  of them there is `task.finish`.
- `TaskForm.texts` has the words for other languages.

`Reminders` tells the program some time before something begins. It takes the same source as a planner, and looks at the `reminders` of its
entries, which are minutes before the start:

```zig
var reminders: calendar.Reminders = .init(tell, null); // It must not move afterwards.
defer reminders.deinit();
try reminders.setSource(source);

fn tell(_: ?*anyopaque, due: []const calendar.Reminders.Due) void {
    for (due) |d| ...; // d.entry is its number, and d.start is by the clocks of the user.
}
```

- Call `entriesChanged` when the entries are others. It asks for all of them then and when something was due, and otherwise only looks at the clock,
  once a minute. If nothing is left to tell it does not wake up at all.
- Tasks can be in the source, too: return `task.entry(again)` for them, with null or what the user has put off. It is told before the task is due, or
  before it can begin if it has only that, and not when it is done or canceled. The same entry is for a planner: it is on the day when the task is due, with a box, or `hidden` if there is no date or the task is
  canceled. In the `change` of the source `task.moveTo(arena, when)` does
  what the user has dragged: the start keeps its distance, and if it repeats all of them move. One without a date is due then, and `task.removeDate()` takes it away again. For only one of them there is `task.without(arena, day)`,
  which is the rest of them. With `read_only` in the entry they cannot be dragged, renamed or removed. If it repeats
  the later ones are shown and told, too, but if it begins on another day than it is due only after `finish`.
- What is shown is up to the program, such as a `MessageBar` as in the example. It needs no window.
- It knows the zones and what repeats. Whole days begin at midnight, so -540 is at 9 o'clock on the first one. "1 day before" is at the same
  time by the clocks, also if they are put forward or back in between.
- If the user wants to be told again, put `reminders.again(d, 5)` into the `again` of the entry and call `entriesChanged`. It is told once more after
  five minutes, with null for `d.minutes`. The entry may have another number by then, so find it by something of your own. It is not in
  calendar files, so store it yourself if it should be there after the next start.
- After the computer was asleep it tells what was due meanwhile, but only the last one for each entry.
- It does not work while the program does not run. For catching up, store what `toldUntil` returns, and set `told` to it the next time.
  What is more than a month old is left out.
- `Reminders.describe` writes "10 minutes before", and `Reminders.texts` has the words for that.

See examples/planner.zig.

## Nine patch images

`NinePatch.initPng` reads an image with a border of one pixel that marks which
parts are fixed, stretched or repeated, and `NinePatchBox` makes a box of up to
five of them (normal, pushed, highlight, inactive, focus). If the image is drawn for
a scale of 2, call `patch.setDensity(2)` before making the box. Such a box can be
used in any style, and `Popup.box` for menus. The scaling is
src/nine_patch_scale.zig, a copy from the zninepatch project with its own
license, plus repeating tiles. Border pixels with the color of the top left corner
mark fixed parts, those with the color of the top right corner one repeat of a
tile, and all others stretch. Tiles only repeat in directions where nothing
stretches.

## Themes

A `Theme` gives all widgets another look, made of nine-patch images, colors, fonts and sizes. It is a
directory with a file `theme.txt` and the images next to it:

    # Names and sizes are those of the fields of Style.
    background = #dde6f3
    density = 2

    [default]
    box = field.png
    button_box = button.png
    selection_color = #3f74c8

    [Button.check]
    button_box = none

    [Popup]
    box = menu.png

`Theme.load("path", &problem)` reads it, or `Theme.parse(text, files, &problem)` if text and images are
part of the program, as from `@embedFile`. `apply()` uses it, and can be called at any time to change
between themes: open windows are measured and drawn again. `remove()` and `deinit()` go back to the look
from before. A theme with a mistake changes nothing, and `problem` tells the line. Call `deinit()` before
`flitz.deinit()`.

- The sections are `default`, which is for everything that has nothing of its own, and the kinds of widgets:
  `Button` is `Button.default_style`, `Button.check` is `Button.check_style`, and `Item` is what is in
  menus. `Theme.styles` has all of them. A program adds those of other widgets with `Theme.more_styles`,
  for which `Theme.stylesOf` makes a list. Many kinds set a box or color of their own, which has to
  be changed in their section.
- A box is an image or the name of one in `boxes`, such as `flat` or `none`. For `button.png` the files
  `button-pushed.png`, `button-highlight.png`, `button-inactive.png` and `button-focus.png` are used, too, if
  they are there.
- A color is `#rgb`, `#rrggbb`, a name such as `navy`, a gray such as `gray75` that follows the background,
  or `none`.
- Before the first section: `background`, the `density` of the images (first, see `setDensity` above),
  and `fade_inactive = no` to draw the boxes of inactive widgets as usual.

A style that a program gives to one widget stays as it is, and so does text that an AnsiWidget has
already printed. Windows grow if the new look needs more room, but do not shrink. Themes do not change the marks of items in menus,
the samples in ColorChooser and the boxes of StatusBar. `run-theme` shows two
themes, which are in examples/themes; `zig build run-theme -- path` shows another one.

## Help

`HelpDialog` is a window with a `HelpView`, back and forward buttons, two for the size
of the text, and a field to find something:

```zig
const help: *flitz.HelpDialog = try .create();
defer help.destroy();
try help.load("doc/index.html#start"); // or help.setText(html)
try help.show();
```

HelpView shows simple HTML: headings, paragraphs, lists, tables, `pre`, fonts, colors,
links and images. It reads the page once into blocks and only breaks the lines again
when the width or the text size changes. There are no style sheets, no forms and no
`rowspan`, percentages only count for the width of tables, and images other than
those below are shown as a frame with their `alt` text or name. `follow` gets every page before it
is loaded, to fetch it from elsewhere or to open a web browser. See examples/help.zig.

## Terminal text, files and digits

`AnsiWidget.print` takes text with the escape sequences of terminals: colors (also 256
and all), bold, italic, underlined and inverse text, moving the cursor and erasing. A
sequence may be split between two calls. It keeps a picture and no text, so `canvas`
lets one draw on it, but nothing scrolls back. Unlike in FLTK 2, `\r` only erases the
line when something is written after it, so that lines may end with `\r\n`; `G` counts
characters, not pixels; and there is no beep.

`FileInput` has a button above the field for each directory in the name. A click goes
there and keeps the last part, unless that is a directory.

`Input.createNumeric` makes a field where the up and down keys, the wheel, or dragging
with alt change the digit at the cursor. The text may be more than a number. This user
interface is by Digital Domain, who allow it for GPL, LGPL and FLTK licensed code only;
so src/digits.zig must stay under this license. See examples/terminal.zig.

## Pictures

`flitz.image.decode` reads PNG, GIF, JPEG (baseline and progressive, also CMYK), BMP, the PBM, PGM and PPM of Netpbm, XPM and XBM, as
do `ImageSymbol.init`, HelpView and the preview of the file chooser. What a file is
follows from its content and not from its name. Photos are turned upright as their Exif
data says. Files other than PNG that are damaged or cut off show as much as could be read. An XBM is black where its bits are
set, and transparent elsewhere.
Pictures with more than 40 million pixels are refused. Nine-patches are PNG only.

`Picture` is a widget that shows such a file, smaller if there is less room, and plays a GIF that moves:

```zig
const picture: *flitz.Picture = try .create(&window.group, .{});
try picture.setBytes(@embedFile("moving.gif"));
```

`pause`, `play`, `step` and `restart` control it, and `moving.repeats` says how often if not as the file does. It calls back
at the end. It reads one frame at a time, so long ones need no more memory, and it only wakes the program while it
can be seen. HelpView and the preview of the file chooser play them, too. For widgets of your own `flitz.MovingImage` knows the
frames and when they are due. See examples/moving.zig.

Any other widget can have a moving picture as its `image` or box. `ImageSymbol.init` stays at the first frame, and
`ImageSymbol.initMoving` moves, also inside of a `StateImage` or `TiledImage` and in the rows of a `Browser`. All places that
show the same symbol show the same frame. Symbols of your own that change with time call `Canvas.drawAgain` when they are drawn.

For looking at large ones there is `PictureView`, which FLTK 2 does not have:

```zig
const view: *flitz.PictureView = try .create(&window.group, .{}, "");
try view.setBytes(photo); // Or setImage, with pixels that the program has made.
view.group.widget.setCallback(showSize, null); // Look at view.zoom and view.fits there.
try view.setZoom(2); // view.fit() shows all of it again.
```

- At first all of the picture is seen, also when the window gets another size, but no larger than it is.
- The mouse wheel with ctrl changes the size around the mouse pointer. Without ctrl it scrolls, and dragging moves the picture.
  A double click goes from all of it to its own size and back.
- The keys are `+`, `-`, `1` for its own size, `0` for all of it, and the arrow keys.
- From `blocks_from` on, which is three times its size, its pixels are seen as blocks. `most_zoom` is 32.
- It calls back when the user has changed the size, but not when `zoom` changes along with the window.
- `R` turns it clockwise and shift+`R` back. `turn` does the same, and can also mirror it. The pixels are turned, so `image` has them as
  they are seen.
- `reason` tells what the user has changed. See examples/viewer.zig.

With `marking` the user can mark a part of the picture with the left mouse button, such as for cropping a photo:

```zig
view.marking = true;
view.proportion = 3.0 / 2.0; // Or null for any.
...
if (try view.cropped(gpa)) |part| view.setImage(part); // With flitz.app.gpa, as it belongs to the view then.
...
const part = try view.cropped(gpa) orelse return; // As it is turned now, and all of it if nothing is marked.
defer part.deinit(gpa);
const bytes = try flitz.png.encodeImage(gpa, part); // The contents of a PNG file.
```

- What is marked can be moved, and changed at its edges and corners. A click beside it marks nothing. The escape key ends dragging and
  puts back what was marked before. The view scrolls when the mouse is dragged past its edges.
- The middle mouse button moves the picture then, and there are no double clicks.
- With ctrl the arrow keys move it by one pixel, and with ctrl and shift they move its right and lower edges. Ctrl+A marks all, and the
  delete key nothing.
- `marked` is in pixels of the picture. `mark` sets it, also without `marking`; then the user only sees it.
- It calls back when the mouse button goes up, or with `when.changed` for each change.

If the result must have a certain shape, such as a picture of a person, there is `CropView`. Its frame stays where it is, and the user
moves the picture behind it, makes it larger and puts it straight:

```zig
const view: *flitz.CropView = try .create(&window.group, .{}, "");
try view.setBytes(photo);
view.setProportion(16.0 / 9.0); // It is a square without this.
...
const cover = try view.cropped(gpa, .{ .width = 1280, .height = 720 }) orelse return;
defer cover.deinit(gpa);
```

- Dragging moves the picture, and the mouse wheel makes it larger around the mouse. Dragging beside the frame turns it up to 45 degrees
  to each side, if `can_tilt` is not turned off. The escape key puts back what was there before.
- The frame is always full: the picture stops at its edge, and gets larger if it is turned.
- The keys are the arrow keys, with shift for larger steps, `+` and `-`, ctrl with the left and right keys to turn it a little, `R` for
  quarters, and `0` for the beginning.
- `place` has what is in the middle, the zoom and the tilt. It does not depend on the size of the picture, so a program can keep it
  with the whole picture and give it to `setPlace` later. `turned` tells the quarters, for `turn`, which comes before that.
- `cropped` without a size gives as many pixels as the picture has there, which `pixelSize` tells before.
- `is_round` shows a round frame. The result has its corners all the same, as most that show round pictures cut them themselves.
- A slider for the size or the tilt can call `setZoom` and `setTilt`. See examples/crop.zig.

`SharedImage` has pictures by name, so that a file is read once however many widgets show it:

```zig
flitz.SharedImage.directory = "/usr/share/myprogram"; // For names that do not begin at the root.
const logo: *flitz.SharedImage = try .get("logo.png");
button.widget.image = &logo.symbol.symbol;
...
logo.release(); // After the button is gone.
```

`getBytes` gives a picture from `@embedFile` a name. `reload` reads a file again for all who show it. Those that nobody
uses are kept up to 32 MB (`most_unused`). Unlike in FLTK 2 a picture that is in use is never dropped to save memory.
HelpView and the choosers read their pictures by themselves.

The mouse pointer can be a picture, too. `x` and `y` are the pixel that points, and `density` is as in `ImageSymbol`:

```zig
const brush: flitz.CursorPicture = .{ .image = image, .x = 3, .y = 28 };
canvas.setCursor(.{ .picture = &brush });
```

The X11 backend needs libXcursor for that, and shows the default one without it. Pointers do not move by themselves.

`StateImage` (MultiImage in FLTK 2) shows another symbol while a widget is on, pushed,
inactive and so on, and `TiledImage` repeats one, as a background for example. Both take
any symbol, and can be used for `Widget.image` and as a box. See examples/pictures.zig.

## Drawing with the graphics card

A `GpuView` is a widget whose picture the program draws itself, for instance in 3D. It takes part in layouts like any
other, and `natural` is the size that it asks for:

```zig
const view: *flitz.GpuView = try .create(&window.group, .{}, "No graphics card");
view.setProgram(.{ .context = &scene, .draw = draw, .close = close });

fn draw(context: *anyopaque, _: *flitz.GpuView, target: flitz.GpuView.Target) flitz.app.Error!void {
    switch (target.on) {
        // SDL 3: SDL_BeginGPURenderPass(t.commands, ... t.texture ...) and so on.
        .texture => |t| ...,
        // X11: vkCreateXlibSurfaceKHR() with w.display and w.id the first time, or glXMakeCurrent().
        .window => |w| ...,
    }
}
```

- `draw` is called when the view is first seen, when its size changes and after `view.redraw()`. With `every` it is
  called again after so many seconds, but only while the view can be seen.
- `draw` should not wait for the screen, as the program does not react meanwhile. If there is no free image yet it calls
  `view.redrawAfter(0.005)` and returns. With Vulkan, the present mode MAILBOX is the best one for this.
- `close` has to release what was made with the target. After it the window is gone. `handle` gets the events.
- With SDL 3 the program uses SDL's GPU functions, which work with Vulkan, Direct3D 12 and Metal. The picture is
  copied into the window, as SDL can only show a whole window from the graphics card. That takes time for each picture, and
  the program waits until it is drawn. The view can be cut off and covered like any widget.
- With X11 the program gets a window of its own, without any copies. Other widgets cannot be on top of it, but
  menus and tooltips can. It is cut off by a `ScrollGroup`, but not by the header of a `Table` or `Browser` that it is in.
- The toolkit does not need Vulkan or OpenGL, and has no declarations for them. `flitz.backend` tells which backend was built.
- If there is nothing to draw with, `is_unavailable` is set and the view shows its label.

`zig build run-gpu` only fills the view with a color. `zig build run-cube` has a cube that spins and can be turned with the mouse:
examples/cube/sdl.zig draws it with SDL's GPU functions, and examples/cube/vulkan.zig with Vulkan on X11. It needs the headers of
SDL 3 or Vulkan, so it is not built with the others. Its shaders are for Vulkan and Metal; there are none for Direct3D, and
those for Metal have not been tried yet.

### Raylib

[raylib-zig](https://github.com/raylib-zig/raylib-zig) can draw in a widget, too. examples/raylib is a package of its own for that, so
flitz does not need raylib:

    cd examples/raylib
    zig build run                 # -Dbackend=sdl3 as usual
    zig build run --fork=PATH     # with a raylib-zig that is already there

Its RaylibView.zig can be copied into a program. Raylib draws in memory there, without a window or the graphics card, so
it works with all backends, but it is slower than a `GpuView` and only has what raylib's software renderer can do. Raylib has one
state for the whole program, so there can only be one such view at a time. The mouse and the keys come from flitz, not from
raylib's own functions, and `BeginDrawing` and `EndDrawing` must not be called.

## Lists and trees

A `Browser` shows rows of text, also with columns and a header (`setColumns`), or
asks a `source` for them. Other widgets in its `items` work as they do elsewhere, and a
Group with a layout puts several of them into one row:

```zig
const line: *flitz.Group = try .create(browser.items, .{}, "");
const done: *flitz.Button = try .createCheck(line, .{}, "Water the plants");
const remove: *flitz.Button = try .create(line, .{}, "Remove");
try line.setLayout(row(&.{ grow(done), fixed(remove) }), .{});
```

The up and down keys go from row to row and stay with the same widget in it.
`browser.find(widget)` tells which row a widget is in. A callback must not destroy its own
row at once; see examples/browser.zig.

Rows from a source can have widgets, too. Set `widgets` in the `VTable` of the source to two functions: `create`
makes the widgets of a row, and `fill` sets them to what is in a certain row. The browser only makes
as many as can be seen, and fills them again for other rows when the user scrolls, so that 100000 rows need no more
than 10. What the user is busy with stays in its row until that is done:

```zig
fn create(_: *anyopaque, group: *flitz.Group) error{OutOfMemory}!*flitz.Widget {
    const done: *flitz.Button = try .createCheck(group, .{}, "");
    done.widget.setCallback(changed, null); // Uses browser.find(widget).
    return &done.widget;
}
fn fill(_: *anyopaque, path: []const u32, w: *flitz.Widget) error{OutOfMemory}!void {
    w.setLabel(tasks[path[0]].name);
    _ = w.setState(tasks[path[0]].done);
}
```

These rows all have the same height, unless there is a `height` that tells it for each. With `measures_each` every row is as
high as its own widget measures, and follows when that changes, such as when a part of it is shown or hidden. Then one
widget is filled for every row when the rows changed, so that is for thousands of rows, not for millions. A text that is
wrapped does not make its row higher by itself, as `measure` does not know the width.

`has` tells which rows have widgets if not all of them do. Here a callback may remove its own row and call `rowsChanged()`.

## Tables

A `Table` asks the program for the number of rows, and for the text and look of a
cell only when that has to be drawn, so a million rows cost no more to draw than those in view:

```zig
fn rows(context: *anyopaque) usize { ... }
fn cell(context: *anyopaque, row: usize, column: usize) error{OutOfMemory}!flitz.Table.Cell {
    return .{ .text = ..., .text_color = if (is_late) .red else null };
}
...
try table.setColumns(&.{
    .{ .label = "Name", .width = 90, .grow = 1 },
    .{ .label = "Price", .width = 70, .alignment = .right, .color = .rgb(230, 245, 230) },
});
try table.setSource(.{ .context = &data, .vtable = &.{ .rows = rows, .cell = cell } });
```

- A column can have its own text and background color. Those that the program gives for a cell go before
  them, and the colors of the table and its stripes (`stripe_color`) come last. Selected rows have the
  selection colors.
- All rows have one height, or the source has a `height` for each; 0 hides a row. Then the table asks for all
  heights when the rows changed. For rows with widgets see also `measures_each` below. It shows up to 2^30 pixels, which is 67 million rows of 16 pixels.
- The edges in the header can be dragged.
- A column with a `sort` is sorted by a click on its header, and the other way round by a second one: by `.text`, with
  "a2" before "a10", by the `.number` in it, such as 1.5 in "1.5 km", or with the `compare` of the source.
  `setSorted` does it from the program, and with null brings back the order of the source.
- The table sorts only what it shows. All rows keep their numbers, so `cell`, `edit` and the selection need not know
  about it. `rowAt` and `placeOfRow` tell where a row is. A change to a cell is only sorted in after `rowsChanged`.
- Sorting asks for one cell of every row. If the program can do better, such as with a database, set `sorts`:
  then a click only sets `sorted` and shows the arrow, and the program sorts its rows in the callback for
  the reason `.column`.
- One row can be selected, or several with `multiple`: with shift, ctrl, ctrl+A and the paging keys. Ctrl+C copies
  them, with tabs between the cells. `nextSelected` goes through them.
- With `dragging` the selected rows can be dragged to other widgets and programs, see [Drag and drop](#drag-and-drop).
- The table knows selected rows by their numbers. So call `rowsInserted` or `rowsRemoved` when some
  come or go, and `rowsChanged` for all else.
- Text that is too wide for its column is cut at the end, also if it is at the right, and has "…" there. Hebrew and Arabic are cut at the left.
- `measure` goes by the widths of the columns and `rows`, and asks for no cells.

Cells can be edited in place. Set `editable` for their columns, and give the source an `edit`, which keeps the
new text or returns false if it cannot be used:

```zig
fn edit(context: *anyopaque, row: usize, column: usize, text: []const u8) error{OutOfMemory}!bool {
    prices[row] = std.fmt.parseInt(u32, text, 10) catch return false;
    return true;
}
```

- A double click or F2 opens a field in the cell, and so does `startEdit`. Enter keeps the text and escape does not.
  Tab goes on to the next cell that can be edited, and the up and down keys to the next row.
- After a click somewhere else the text is kept, too, but is lost if `edit` returns false. If the user goes to another
  program the field stays open.
- `accepts` in the column only lets numbers be typed. In a cell, `edit_text` is what to edit if that is not
  the text that is shown, such as "15" for "15 km", and `read_only` makes an exception.
- A text with several lines is edited with all of them; there ctrl+enter makes a new line.
- `edit` may sort, add or remove rows.

Cells can also have widgets that work all the time, such as check buttons, choices and bars. Set `widgets` for their
columns and in the `VTable` of the source, where `create` makes the widget for a cell of a column, and `fill` sets it to
what is in a certain row. As in a `Browser` there are only as many as can be seen, and what the user is busy with
stays in its row:

```zig
fn create(_: *anyopaque, group: *flitz.Group, column: usize) error{OutOfMemory}!*flitz.Widget {
    const paid: *flitz.Button = try .createCheck(group, .{}, "");
    paid.widget.setCallback(changed, null); // Uses table.placeOf(widget).
    return &paid.widget;
}
fn fill(_: *anyopaque, row: usize, column: usize, w: *flitz.Widget) error{OutOfMemory}!void {
    _ = w.setState(orders[row].paid);
}
```

- A column without a `width` is as wide as its widget measures, and rows without a `row_height` are as high as the
  highest one. Both go by the first row. With `measures_each` each row is as high as its own widgets need, as in a `Browser`.
  After `rowsInserted` and `rowsRemoved` the others keep their heights.
- A widget fills its cell, unless the column has `.alignment` `.center` or `.right`. Then it keeps its own width.
- `has` tells which cells have a widget if not all of them do. The others show their text.
- `cell` is still asked for the color behind a widget, and for the text that ctrl+C copies.
- Space moves the focus into the current row. Then tab and the left and right keys go to the next widget there,
  the up and down keys to the same one in the next row, and escape goes back to the table. A choice uses the up and
  down keys for itself.
- A callback may add, remove and sort rows, also its own. Call `rowsChanged` when a widget has to show
  something else.

See examples/table.zig.

### Sheets of cells

A `SheetView` is for cells that do not belong to rows of a list, as in a spreadsheet. It has any number of columns, too, and only asks for
the cells in view. The user selects blocks of them, types into them at once, and copies and pastes blocks:

```zig
fn cell(context: *anyopaque, p: flitz.SheetView.Place) error{OutOfMemory}!flitz.SheetView.Cell {
    return .{ .text = ..., .edit_text = formula }; // p.column and p.row
}
fn edit(context: *anyopaque, p: flitz.SheetView.Place, text: []const u8) error{OutOfMemory}!bool { ... }
...
const sheet: *flitz.SheetView = try .create(&window.group, .{}, "");
sheet.setSource(.{ .context = &data, .vtable = &.{ .cell = cell, .edit = edit } }, 100, 1000);
sheet.frozen = .{ .column = 1, .row = 1 }; // These stay in view.
```

- What is in the cells is up to the program, also formulas. `edit_text` is what the user edits, and `copy_text` what is copied, if these are
  not the text. Numbers are at the right if `alignment` does not say anything else.
- Typing replaces a cell, and F2 or a double click changes it. Enter goes down and tab to the next column, around in the block if one is
  selected; with shift they go back. After typing the arrow keys go on, too, but after F2 they move the cursor.
- Tab leaves the sheet in the last column, and with shift in the first one. With `tab_moves = false` it always does.
- Dragging and shift select a block, a click on a heading a column or row, and the corner between the headings all, as ctrl+A does. Ctrl+space is
  for the columns and ctrl+shift+space for the rows of the block. Ctrl with the arrow keys goes to the end of what `filled` tells, and then
  to that of the sheet.
- Ctrl+C, ctrl+X, ctrl+V and delete work with blocks. The text for that has tabs and lines, as other spreadsheets take and give it. A block is
  repeated if the selected one is so many times larger. `textOf` and `insertText` do the same from the program.
- `begin` and `end` in the source are called around all changes that belong together. With that a program can undo them, as the example does.
- The edges between the headings can be dragged, and a double click there makes a column as wide as what is seen of it. `setColumnWidth` does
  it from the program. All rows have one height.
- `selected` is the block, `selection.current` the cell for typing, and `select` sets them. It calls back when the user has selected
  something else, but not for changes, which the source knows already.
- There are at most a million columns and 16 million rows.

See examples/sheet.zig.

## Pictures with names

An `IconView` shows many pictures with their names below them, in as many columns as there is room for: photos, files, or
things to choose from. It has no counterpart in FLTK 2. As a `Table` it only asks for what can be seen:

```zig
fn count(context: *anyopaque) usize { ... }
fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.IconView.Item {
    return .{ .name = photos[i].name };
}
fn picture(context: *anyopaque, i: usize) error{OutOfMemory}!?flitz.image.Image {
    return photos[i].image; // Or null, and view.setPicture(i, image) when it has been read.
}
...
view.multiple = true;
try view.setSource(.{ .context = &data, .vtable = &.{ .count = count, .item = item, .picture = picture } });
```

- A picture is asked for once while it is in view or near it. The view keeps a small copy, so the program can free a large
  one. An item can also have a `symbol`, such as one that all directories share.
- `picture_size` and `name_length` set how large an item is, or else the font does. `names = false` leaves the names out. One
  that is too long ends with "…", and all of it is in the tooltip.
- Clicks, shift, ctrl, ctrl+A, ctrl+C and the paging keys work as in a `Table`, and so do `selectOnly`, `nextSelected` and
  `reason`. The up and down keys go to the next row, and typing the start of a name goes to it. That may
  ask for the names of all items.
- With `multiple` a rectangle can be drawn with the mouse, beginning between the items. It selects what it touches, or changes
  it with ctrl.
- With `dragging` the selected items can be dragged to other widgets and programs, see [Drag and drop](#drag-and-drop).
- Call `itemsInserted`, `itemsRemoved` or `itemsChanged` when there are other items. When the size of the view changes, what was
  seen stays in view.

With `moving` the user can put the selected items in another order, as the rows of a `Table`. A line between two items
shows where they would go:

```zig
view.moving = .{ .context = &data, .move = move };
fn move(_: *anyopaque, v: *flitz.IconView, to: usize) flitz.app.Error!void {
    try v.moveSelected(Photo, &photos, to);
}
```

- The view scrolls near its edges, and the escape key ends it. Alt with the arrow keys moves the items, too.
- `moveSelected` changes the list. The same items stay selected, and no picture is asked for again. A program whose items are not
  in a list puts them in front of the item `to` by itself, and then calls `itemsMoved(to)`.
- `accepts` can refuse places. With both `moving` and `dragging`, the items are dragged when the mouse leaves the view.
- With `receiving` items of another view can come here, see [Rows from one list to another](#rows-from-one-list-to-another).
- Items have other numbers afterwards. A program that reads its pictures later must find the right one for `setPicture`.

The user can rename the items if the source has a `rename`, which keeps the new name or returns false if it cannot be used:

```zig
fn rename(context: *anyopaque, i: usize, name: []const u8) error{OutOfMemory}!bool { ... }
```

- F2 opens a field over the name of the current item, and so does `startRename`. Enter keeps the name and escape does not. Tab
  goes on to the next item, and with shift to the one before.
- After a click somewhere else the name is kept, too, but is lost if `rename` returns false. If the user goes to another
  program the field stays open.
- With `stem` only a part of the name is selected at first, such as what is before the ".jpg" of a file. An item that is
  `read_only` keeps its name.
- `rename` may add, remove or sort items. After sorting call `itemsChanged`, and `selectOnly` with the new place.

See examples/icons.zig, which can also show the pictures in a directory.

## Bytes

`HexView` shows bytes as hexadecimal numbers and as characters beside them. It asks a `Source` only for the bytes that can be
seen, so it does not matter how large a file or a disk is. FLTK 2 has nothing like it.

```zig
const view: *flitz.HexView = try .create(&window.group, .{}, "");
view.setSource(.{ .context = file, .vtable = &.{ .size = size, .read = read, .write = write } });

fn read(context: *anyopaque, at: u64, to: []u8) error{OutOfMemory}!usize { ... }
fn write(context: *anyopaque, at: u64, bytes: []const u8) error{OutOfMemory}!bool { ... }
```

- `setBytes` shows bytes that are in memory, without a source of one's own. The user cannot change these.
- `read` returns how many bytes it could read. The next one is shown as "??", and so is the rest of that row.
- With `write` the user can type and paste over the bytes, but never insert or remove any. There is no undo; a program that
  wants it can keep the old bytes in `write`.
- `color` in the source gives bytes a color behind them, such as for the parts of a file.
- A row has as many bytes as there is room for, which are 1, 2, 4, 8 and so on, or always `bytes_per_row`. With
  `shows_text = false` there are only the numbers.
- The arrow, page, home and end keys go through the bytes and select them with shift; F6 goes from the numbers to the characters
  and back. Ctrl+C copies what is selected as numbers or as characters, whichever the user is in, up to `max_copied` bytes.
- `selected`, `select` and `setCursor` are for the program, and `find` looks for bytes. It reads all of them up to there before it
  returns. After a callback `reason` tells if the user moved or changed something.
- If the program changes the bytes, or how many there are, it has to call `changed`.

See examples/hex.zig, which shows any file.

## Lines that keep coming

`LogView` is for what a program or a server tells about its work. The newest lines stay in view until the user scrolls up. Then
the lines that are being read stay where they are, also while new ones come and old ones are removed, until the user goes back
to the end. FLTK 2 only has a Browser or a text display for this.

```zig
const log: *flitz.LogView = try .create(&window.group, .{}, "");
try log.addLine(.{ .text = "The disk is nearly full", .color = .red });
```

- `addLine` copies the text. If there are more than `max_lines`, which are 10000 at first, the oldest are removed. Like
  everything else it is only for the thread of the event loop.
- For lines that the program has already, `setSource` takes a `Source` with `count` and `line`, which is only asked for the lines
  that can be seen. Call `changed` when there are more at the end, and `linesRemoved` when the oldest are gone. If there are
  several ten million lines, those at the end cannot be reached any more.
- The user selects whole lines with the mouse or the keys, and Ctrl+C copies them. `selected` and `select` are for the program.
  While the mouse button is held no line moves.
- After a callback `reason` tells if other lines are selected, or if there was a double click on the line `cursor`, such as to
  open the file that it is about. With `when.enter_key` the enter key does the same.
- `find` looks for a text, forward or backward, and `show` scrolls to a line.
- Lines are not wrapped. Of very long ones only the first 4096 bytes are shown, but all of it is copied.
- `follow = false` stays where it is when new lines come.

See examples/log.zig, which also shows any text file.

## Messages in bubbles

A `ChatView` shows what people write to each other, with the own messages at the other side. FLTK 2 has nothing like it. The program
keeps them, and is asked only for those in view:

```zig
const chat: *flitz.ChatView = try .create(&window.group, .{}, "");
try chat.setSource(.{ .context = &talk, .vtable = &.{ .count = count, .message = message } });

fn count(context: *anyopaque) usize { ... }
fn message(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.ChatView.Message {
    ...
    return .{ .text = "Good to hear that.", .author = "Robin", .note = "8:55" }; // Or .kind = .own or .notice.
}
```

- Call `added` when there are new ones at the end. They are shown if the end was in view. Else a button tells how many have
  come, and goes there; `new_text` is what is on it. An own message is always shown.
- When the user gets to the first message it calls back with the `reason` `.at_start`. The program can then put older ones in front of it
  and call `addedBefore`. What was in view stays where it is.
- `messageChanged` is for one that is different now, such as if it was read, and `changed` if that may be so for all of them.
- The name of an author is only above the first of several messages in a row. A `.notice` is in the middle, such as another day.
- Messages that were not in view yet are counted as high as the others on average, so the scrollbar is not exact at first.
- The mouse and the arrow keys select messages, with shift several, and ctrl+C copies their texts. A part of a message cannot be selected.
  `cursor` is the one where the user is, and a double click has the `reason` `.activated`.

See examples/chat.zig.

## Boxes for sizes

A `TreeMap` shows what something is full of, such as a disk: every item is a box, as large as the item is, and what is in it are
boxes inside of that one. FLTK 2 has nothing like it.

```zig
const map: *flitz.TreeMap = try .create(&window.group, .{}, "");
try map.setSource(.{ .context = &disk, .vtable = &.{ .item = item, .count = count, .child = child } }, root);

fn item(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.TreeMap.Item { ... } // Its name and size.
fn count(context: *anyopaque, i: usize) usize { ... } // How many are in it.
fn child(context: *anyopaque, i: usize, n: usize) usize { ... } // The number of one of them.
```

- The program chooses the numbers of the items. It is only asked for what is in boxes that are large enough to be seen, and
  again when the widget gets another size. If a size changes call `itemsChanged`.
- A double click, or the enter key, goes into an item that has others, which then gets all the room, and backspace goes back.
  `enter` and `leave` do that for the program.
- After a callback `reason` tells if the user selected another item, went into one or out of it, or made a double click on one
  that has nothing in it. `current` is the selected item and `top` the one with all the room.
- The arrow keys go to the next box in that direction. Ctrl with the up key goes to the box around it, and with the down key
  into it.
- The outermost boxes that have others in them get the colors of a `Chart`, and the rest is gray, unless the items have their own
  colors.

See examples/sizes.zig, which shows any directory.

## Where the time goes

A `FlameGraph` shows what a program spends its time with: every function is a bar, as wide as the time it took, and what it has called are the
bars in the next row. FLTK 2 has nothing like it. It takes the same source as a `TreeMap`, so a program can show the same things in both: there one
sees the largest ones, and here what they are in.

```zig
const flames: *flitz.FlameGraph = try .create(&window.group, .{}, "");
try flames.setSource(.{ .context = &profile, .vtable = &.{ .item = item, .count = count, .child = child } }, root);
flames.grows_up = true; // The root is at the bottom, as flames are.
try flames.setSearch("alloc"); // The others fade.
```

- The bars are in the order of the program. What is left over at the end of a row is what the item above it has taken itself. If items do
  not have their own colors the same names have the same one.
- A double click, or the enter key, gives a bar all the width. Those that it is in stay and lead back the same way. Backspace goes to where
  it was before, and the home key to the root. `enter`, `enterPath` and `leave` do that for the program.
- The arrow keys go to the bars beside the selected one, to the one that it is in, and to the largest one in it.
- After a callback `reason` tells what the user did, `current` is the selected item and `top` the one with all the width.
- Bars that are too narrow to be seen are left out with all that is in them. Call `itemsChanged` when there are other items or sizes.

See examples/flame.zig, which reads what `perf` and others have measured, after a tool has "folded" it into lines such as `main;draw;text 120`.

## Drawing by hand

A `SketchInput` is a field to draw in with the mouse or a pen, such as for a signature. FLTK 2 has nothing like it:

```zig
const sketch: *flitz.SketchInput = try .create(&window.group, .{}, "&Signature:");
sketch.width = 3; // Of new lines, where the pen is pressed as hard as possible.
sketch.color = .rgb(32, 48, 96); // Null for the text color.
sketch.has_line = true; // To sign on.

var lines = sketch.lines(); // To save them. `add` takes them back.
while (lines.next()) |line| try save(line.points, line.width, line.color);
```

- It keeps the lines and not a picture. `drawIn` draws them at another place, and smaller if they have to be.
- With a pen the lines are thinner where it is pressed less. The mouse has only one width.
- With `tool = .erase`, or the other end of the pen, it erases whole lines.
- `undo` and `redo` go through all steps, also for the user with ctrl+Z and ctrl+Y. The delete key clears it, and that can be undone.
  The escape key takes back what is being drawn.
- Where the mouse leaves the field the line ends, and another one begins where it comes back.
- It calls back after each line. Writing it into a picture file is not there yet.

See examples/sketch.zig, and examples/pen.zig for a widget of your own that uses a pen.

## Cards in columns

A `BoardView` has cards in columns, such as what is to be done and what is done. FLTK 2 has nothing like it. The program keeps all
of them, and is asked only for the ones in view:

```zig
const board: *flitz.BoardView = try .create(&window.group, .{}, "");
board.setSource(.{ .context = &chores, .vtable = &.{
    .columns = columns, .columnName = columnName, .count = count, .card = card,
    .move = move, .allows = allows, .remove = remove, // What the user may do.
} });

fn card(context: *anyopaque, id: flitz.BoardView.Id) error{OutOfMemory}!flitz.BoardView.Card { ... } // Its name, note and color.
/// Called when the mouse button goes up. "to" is where the card is afterwards.
fn move(context: *anyopaque, id: flitz.BoardView.Id, to: flitz.BoardView.Id) error{OutOfMemory}!void { ... }
fn allows(context: *anyopaque, id: flitz.BoardView.Id, column: usize) bool { ... } // If it may go to that column.
```

- While a card is dragged the others make room where it would go. Near an edge the board scrolls, and the escape key puts the card
  back until the button is released.
- The arrow keys select other cards, and with ctrl they move the card, as do home and end. Delete removes it.
- The name has `name_lines` lines, 2 at first, and is divided at its spaces. If that is not enough the hint at the mouse has all of
  it. Without `has_notes` there is no line for a note.
- After a callback `reason` tells what the user has done, and `selected` is a card or null. Call `itemsChanged` if the program
  changes something.
- The columns fill the widget. If they would get too narrow it scrolls.
- Cards can only be dragged inside of one board.

See examples/board.zig.

## Numbers as colors

A `HeatMap` shows numbers in columns and rows as colors, such as how much happens at each hour of each day. FLTK 2 has nothing like
it. It asks only for the numbers that are in view:

```zig
const map: *flitz.HeatMap = try .create(&window.group, .{}, "");
map.setSource(.{ .context = &data, .vtable = &.{ .value = value, .columnName = hourName, .rowName = dayName } }, 24, 7);
map.setRange(0, 80); // For the first and the last color.
map.shows_numbers = true; // Also as text, in cells that have room for it.

fn value(context: *anyopaque, column: usize, row: usize) ?f64 { ... } // Null if there is none.
```

- The cells fill the widget, and it scrolls if there are too many of them for that. With `square` they are as wide as they are high.
- The colors are blue at first, and darker for more. `setStops` takes others, such as those of a `GradientInput`.
- Names are left out where there is no room for all of them. The hint at the mouse always has them and the number. `describe` gives
  a program the same text.
- A click or the arrow keys select a cell. After a callback `reason` tells if it was that or a double click.
- What the colors mean is below the cells. `has_legend = false` removes it.

See examples/heat.zig.

## Bars that begin and end

A `Timeline` has rows of bars, such as the clips of a film or the tasks of a project. FLTK 2 has nothing like it. The program keeps
all of it:

```zig
const line: *flitz.Timeline = try .create(&window.group, .{}, "");
line.setSource(.{ .context = &film, .vtable = &.{
    .rows = rows, .rowName = rowName, .count = count, .bar = bar,
    .move = move, .allows = allows, .remove = remove, // What the user may do.
} });
line.setRange(0, 90);
line.unit = .seconds; // Shown as 1:05. Else these are plain numbers.
line.step = 0.5; // The user only gets multiples of this.
line.setMarker(30); // Such as what is played now. The user moves it at the top.

fn bar(context: *anyopaque, id: flitz.Timeline.Id) error{OutOfMemory}!flitz.Timeline.Bar { ... } // Its start, end, name and color.
/// Called when the mouse button goes up. The result is the index that the bar has in its row now.
fn move(context: *anyopaque, id: flitz.Timeline.Id, to: flitz.Timeline.Place) error{OutOfMemory}!usize { ... }
fn allows(context: *anyopaque, id: flitz.Timeline.Id, to: flitz.Timeline.Place) bool { ... } // Such as not on top of others.
```

- Bars are dragged to other times and rows, and longer or shorter at their ends. At the edge of the view that goes on by itself, and
  the escape key undoes it until the button is released.
- At first all of it is seen, whatever the size of the widget is. The wheel with ctrl zooms, and so do the plus and minus keys and
  `setZoom`. `showAll` goes back to that. The background moves everything, and so does
  the middle button anywhere.
- After a callback `reason` tells what the user has done, and `selected` is a bar or null. Call `itemsChanged` if the program changes
  something.
- With the keyboard: the arrow keys select other bars, with ctrl they move the bar, and with ctrl and shift its end. Delete removes
  it. The marker needs the mouse.
- Only bars in the rows that are in view are asked for, but all of those.
- Time goes from left to right also in programs that are read from right to left. The names of the rows are at the right there.

See examples/timeline.zig.

## Sound recordings

A `WaveView` shows a recording as a wave, of which the user selects a part. FLTK 2 has nothing like it. flitz has no sound itself, so
reading, playing and changing the recording is up to the program:

```zig
var samples: flitz.WaveView.Samples = try .init(gpa, data, 2); // From -1 to 1, left and right after each other.
const wave: *flitz.WaveView = try .create(&window.group, .{}, "");
wave.setSource(samples.source(44100));
wave.setMarker(0); // What is played now. The user moves it at the top.

const part = wave.selected(); // The numbers of the first sample, and of the one after the last.
```

- `Samples` is for recordings that are in memory, and also draws long ones at once. For others, such as those in a file, write a `Source`: its
  `peaks` tells the lowest and the highest sample in a range. It is only asked for what is in view.
- Dragging selects a part, and its ends can be moved. A click is a place between two samples. Shift goes on from what is selected, and the
  escape key undoes it until the button is released.
- The wheel scrolls, and with ctrl it zooms, down to single samples. So do the plus and minus keys and `setZoom`. `show` zooms to a part
  and `showAll` to all of it. The middle button moves everything.
- The arrow keys go one pixel or sample further, with ctrl a tenth of what is seen. Home and end go to the ends, all with shift to select. Ctrl+A
  selects everything. The marker needs the mouse.
- After a callback `reason` tells if another part is selected or the marker was moved.
- `setCount` is for a recording that goes on, and `reveal` scrolls to what is played. `gain` makes quiet ones larger.
- Time goes from left to right also in programs that are read from right to left.

See examples/wave.zig, which reads .wav files.

## Maps

A `MapView` shows a map that the user moves and zooms, with markers and lines on it. FLTK 2 has nothing like it. Such maps are made of
tiles, small pictures of which there are more at each level. The view only asks for those that are in view, and gets them from the program:

```zig
const map: *flitz.MapView = try .create(&window.group, .{}, "");
map.setSource(.{ .context = &server, .vtable = &.{ .load = load }, .last_level = 17, .credit = "\u{a9} who has made it" });
map.setView(.{ .latitude = 48.8584, .longitude = 2.2945 }, 15);
try map.addMarker(.{ .place = .{ .latitude = 48.8584, .longitude = 2.2945 }, .name = "Eiffel Tower" });
try map.addLine(&way, .{ .color = .rgb(60, 90, 200) }); // Such as a track of places.

fn load(context: *anyopaque, map: *flitz.MapView, tile: flitz.MapView.Tile) error{OutOfMemory}!void {
    // Begin to get tile.level, tile.x and tile.y, and call this when it is there:
    try map.setTile(tile, try flitz.image.decode(flitz.app.gpa, bytes));
}
```

- flitz loads nothing from the network. Tiles may come from a server, from files or from a function, at once or later. They are numbered as
  usual for maps on web pages, with y going down. Look at the rules of a server before you use it, and name who has made the map in `credit`.
- Only call `setTile` from the thread that has the widgets. Others can wake it with `app.awake`. What is not `isWanted` anymore can be left
  out. With null there is no such tile, and `reload` asks for all of them again.
- Until a tile is there the same part of a larger or smaller one is shown. `most_tiles` says how many are kept.
- Dragging moves the map, and the wheel zooms, without ctrl as there is nothing to scroll. So does a double click, and with the keyboard the arrow
  keys and plus and minus. Page up and page down go from one marker to the next.
- After a callback `reason` tells if the map was moved, a marker is selected or activated, or the user has clicked beside the markers. Then
  `clicked` is where. The first click of a double click counts, too.
- `show` zooms such that some places are seen, and `showAll` does that for all markers and lines. `placeAt` and `onScreen` translate between the
  widget and the earth, and `metersTo` tells how far two places are from each other.
- The map goes on to the east and west, but not nearer to the poles than 85 degrees, and is not mirrored in programs that are read from right to left.

See examples/map.zig, which has a made up world and also shows folders with tiles.

## Piano keys

A `KeyboardView` has the keys of a piano. FLTK 2 has nothing like it. It has no sound, but tells the program what is played:

```zig
const piano: *flitz.KeyboardView = try .create(&window.group, .{}, "");
piano.setRange(21, 108); // Counted as in MIDI, where 60 is the C in the middle. These are all keys of a large piano.
piano.widget.setCallback(played, piano);
piano.setMark(64, .rgb(230, 140, 40)); // Such as what the program plays, or a chord to learn.

fn played(_: *flitz.Widget, data: ?*anyopaque) void {
    const piano: *flitz.KeyboardView = @ptrCast(@alignCast(data.?));
    for (piano.released()) |note| synthesizer.stop(note);
    if (piano.pressed) |note| synthesizer.start(note, piano.loudness);
}
```

- With the mouse the user can slide over the keys. Farther down on a key is louder, and with a pen it is how hard that is pressed.
- The letters of the computer's keyboard play, too, several at once: A is the C at `letters_from`, and W the black key after it. Page up and page down
  go to another octave. `letters` is for keyboards on which other letters are there, and `shows_letters` writes them on the keys. How many
  can be held at once depends on the keyboard.
- The arrow keys go from one key to the next, and space or enter plays it.
- When the piano loses the focus all keys are released, and the program is told.
- `names` says which keys have their names on them. `KeyboardView.write` makes names such as C#4, and `frequency` tells how high a note is.
- With `read_only` it only shows the marks. The lowest key is at the left also in programs that are read from right to left.

See examples/piano.zig, which tells which chord is played.

## Boxes with lines between them

A `GraphView` has boxes with inputs and outputs that the user connects, such as filters that work on a picture one after the other.
FLTK 2 has nothing like it. The program keeps the nodes and links, and tells about them by number:

```zig
const view: *flitz.GraphView = try .create(&window.group, .{}, "");
view.setSource(.{ .context = &graph, .vtable = &.{
    .count = count, .node = node, .linkCount = linkCount, .link = link,
    .move = move, .allows = allows, .connect = connect, .disconnect = disconnect, .remove = remove, // What the user may do.
} });

fn node(context: *anyopaque, i: usize) error{OutOfMemory}!flitz.GraphView.Node { // Its place, and what it has at both sides.
    return .{ .name = "Blur", .x = 20, .y = 40, .inputs = &.{ "picture", "radius" }, .outputs = &.{"picture"} };
}
fn link(context: *anyopaque, i: usize) flitz.GraphView.Link { ... } // .{ .from = 0, .output = 0, .to = 2, .input = 1 }
fn allows(context: *anyopaque, new: flitz.GraphView.Link) bool { ... } // Such as no circles.
```

- The user drags from an output to an input or the other way. The link of an input can be dragged to another one, or away from it,
  which removes it. The escape key undoes what the mouse does until the button is released.
- The background moves everything, and so does the middle button anywhere. At the edge of the view dragging goes on by itself.
- After a callback `reason` tells what the user has done, and `selected` is a node, a link or null. A node calls back when it has been
  moved, and `move` is called all the time.
- Call `itemsChanged` if the program changes something. What the functions above do needs no call.
- Places are pixels for text of the normal size. With larger text the nodes are farther apart.
- With the keyboard: the arrow keys select the next node in that direction, with ctrl they move it, and delete removes what is
  selected. Connecting needs the mouse.
- Names of nodes and of what is at their sides are asked for again when they are drawn, and only of those in view. If they get longer
  call `itemsChanged`.
- It is not mirrored in programs that are read from right to left, as the places are those of the program.

See examples/graph.zig, which calculates.

## Comparing texts

`DiffView` shows two texts beside each other, such as a file before and after a change. Lines that belong together are at the same
height, and what differs has a color and a sign. If only a part of a line was changed that part is stronger. FLTK 2 has nothing
like it.

```zig
const view: *flitz.DiffView = try .create(&window.group, .{}, "");
try view.setTexts(before, after); // Copies them.
```

- N and P, or Ctrl with the down and up keys, go to the next difference and the one before. `next`, `previous`, `goTo` and
  `current` do that for the program, and `parts` are all of them.
- `setContext(3)` only leaves three equal lines around each difference. The others become one row, which a click or the enter key
  opens.
- The user selects lines on one side, and Ctrl+C copies them. F6 goes to the other side.
- `old_color` and `new_color` can be changed.
- It is only for looking; the texts cannot be edited.
- Lines are compared as they are, so another space makes a difference, but "\r\n" at the end is the same as "\n".

`flitz.diff.compare` does the same for the lines of a program, without a widget. It finds the shortest list of changes, unless there
are more than about two thousand in one piece; then it takes a good one.

See examples/compare.zig, which compares any two files.

## Windows

`window.setState` makes a window minimized, maximized, fullscreen or normal again, and
`window.state` is what it is now, also if the user did that. `has_frame = false` leaves out the
title bar and the edges. `Window.default_icon` is the icon of all windows and `window.setIcon` that
of one. The `class` in the options of `flitz.init` should be the name of the program's
.desktop file, or else some desktops show another icon and do not group its windows. See
examples/window.zig.

### Monitors

```zig
var buffer: flitz.Monitor.Buffer = undefined;
for (flitz.Monitor.list(&buffer)) |m| std.debug.print("{any}\n", .{m.rect}); // The main one is the first.
const here = flitz.Monitor.of(window);
try window.setFullscreenOn(flitz.Monitor.main());
try window.centerOn(here);
```

`rect` is where a monitor is, in the same places as windows, `work` leaves out the panels of the desktop, and `scale` is how many
pixels a unit has there. `Monitor.at` finds one from a point and `Monitor.all` is the rectangle around all of them.

- They are looked up each time, as the user may change them. There is no event for that.
- The density in dots per inch and the depth, which FLTK 2 had, are left out.
- With X11 the desktop only tells the work area of all monitors together, so `work` can be too large for some.
- With Wayland the system decides where windows go. Filling a chosen monitor was not tested there.

See examples/monitors.zig.

### The mouse

```zig
if (flitz.app.mousePlace()) |p| {
    if (button_was.contains(p.x, p.y)) _ = flitz.app.moveMouse(p.x, p.y + 50);
}
```

These are `get_mouse()` and `warp_mouse()` of FLTK 2. Places are on the screen, as those of windows. Moving the mouse is for
when something moves away below it, such as a button of a window that changes its size; most users do not like it for
other things. A button can also be pressed with a key, so look first if the mouse is there. The widgets are told as if the
user did it.

With Wayland neither works: the place is null, and `moveMouse` returns false. A program does not know there where its windows
are. The X11 backend on a Wayland desktop cannot tell if the desktop follows it: `moveMouse` may do nothing and still return true.

See examples/pointer.zig.

### Pens

The pen of a tablet does all that the mouse does. A widget that draws can ask how it is held:

```zig
.push, .drag => {
    const width = 1 + 10 * flitz.app.current.pressure();
    if (flitz.app.current.pen) |pen| if (pen.is_eraser) return erase();
```

`pressure()` is from 0 to 1, and always 1 while a button of the mouse is held. `pen` is null for the mouse; it also has the
tilt.

- Nothing has to be switched on, as with `enable_tablet_events()` of FLTK 2. A pen can be plugged in at any time.
- The tilt is in degrees from -90 to 90, and not a part of the most that the tablet knows, as in FLTK 2.
- When the pen only presses harder and does not move, SDL sends that as another `drag`. With X11 that depends on the driver.
- The X11 backend needs libXi for it. Without that the pen is a mouse.
- It was tested with events made by hand, but not yet with a real tablet.

See examples/pen.zig.

## Preferences

What a program remembers from one time to the next:

```zig
var prefs: flitz.Preferences = try .openUser(gpa, io, "example.org", "painter");
defer prefs.deinit();
const brush = try prefs.root.group("tools/brush");
const size = brush.get(i32, "size") orelse 5;
try brush.set("size", size + 1);
try prefs.save();
```

There are `get` and `set` for numbers, bool and enums, `text` and `setText`, and `data` and
`setData` for bytes. The files have the place and the format of those of FLTK 2, and both can
read each other's. Different from there:

- It only saves when told to, not when it ends. A new file replaces the old one as a whole.
- `get` gives null if there is no such entry or if it is something else.
- Groups and entries keep their order, and so do lines that begin with `;` or `#`.
- If two programs have the same file open, the last one to save wins.

See examples/settings.zig.

## Lines and curves

In the `draw` of a widget, a path is made of points and then filled or stroked, or both:

```zig
const saved = c.line;
defer c.line = saved; // Other widgets are drawn with the same canvas.
c.line = .{ .width = 5, .cap = .round, .join = .round, .dashes = .dash_dot };
try c.addVertex(10, 10);
try c.addCurve(.{ .{ 50, 10 }, .{ 90, 10 }, .{ 90, 50 }, .{ 90, 90 } });
try c.strokePath();
```

- `line` stands for `line_style` of FLTK 2. `dashes` can also be `.{ .lengths = &.{ 20, 5, 5, 5 } }`: how long to draw and not to
  draw, by turns.
- `addArc`, `addPie`, `addChord` and `addCurve` add to the path. The last one is a Bézier curve, and like `addArc` it goes on
  from the point before. `closePath` joins the end to the start, and `endPart` begins another line without that.
- The width and the dashes are in units, whatever `scale` has been called, and get larger on high resolution screens. With the
  width 0 lines are one unit wide and stay sharp, but have no corners or ends of their own.
- `drawLine` and `strokeRect` are for simple lines, which are always solid and one unit wide.

See examples/lines.zig.

## The event loop

Besides timeouts and checks there are:

- `app.addIdle` for work while nothing else is to be done, in small pieces.
- `app.addFile` for pipes, sockets and the like: it calls back when there is something to
  read, or room to write. With SDL 3 it looks every 10 ms, as SDL cannot wait for them;
  X11 waits for all of them at once. On Windows it takes the handles of pipes, sockets, files and
  consoles; what a user types there comes, and is shown, after the enter key. For writing to another program use a thread
  there, as a pipe may seem full while that program waits for something to read.
- `app.awake` ends the waiting from another thread.

See examples/loop.zig.

## Fonts

Fonts are read without other libraries: TrueType and PostScript outlines (.ttf, .otf) and collections of
them (.ttc), as they are, without hinting. A font that has all its weights in one file is listed as if each had
its own: "Roboto" with a bold style, and "Roboto Light" and the others that it has a name for. The italic one is taken from
the same file if it is there. Other widths are not listed, kerning is that of the usual weight, and those with
PostScript outlines (CFF2) are not read.

Styles use the twelve fonts in `flitz.Font`, or any other that is installed:

```zig
const fonts = &flitz.app.fonts;
const font = try fonts.get("DejaVu Serif") orelse .times; // Also "DejaVu Serif Bold".
try input.widget.setStyle(.text_font, font.italic());
for (try fonts.families()) |family| std.debug.print("{s}\n", .{family.name});
```

This is `font()` and `list_fonts()` of FLTK 2. `fonts.nameOf` gives the name for keeping it in a file, and themes can have
such names, too. A family has up to four styles, so there is "Some Light" besides "Some". If a style is not installed, the
nearest one is drawn; it is not made up. The names are read from the files the first time that they are needed. A font can be
used until `flitz.deinit`. `FontChooser` lets the user pick one. Type 1 fonts and those of pixels are not in the list.

If a font lacks a character, it comes from another one: first DejaVu Sans, and then any other font
that is installed for the system or the user. Well known ones such as Noto and those of Windows
and macOS go first (src/Fallback.zig has the list). Chinese, Japanese and Korean share characters that look
a bit different in each; the language in LC_ALL, LC_CTYPE or LANG decides, except on Windows.
Bold and italic text takes the bold or italic font of the same family, if that is installed and has the character. If not,
the regular one is drawn, as for all styles that are missing; many Chinese and Japanese fonts have no italic one.
The files are only looked at when such a character is first needed. Those that are used are then
kept in memory, and the large ones have 10 to 20 MB.

Lines of Chinese and Japanese are divided between any two characters, but not before a full stop, a closing
bracket or a small kana, nor after an opening bracket. This is so in text fields, the text display, the help
view and labels. Korean is divided at spaces.

### Emoji

Emoji are drawn in colors if a font for them is installed, such as Noto Color Emoji. Three kinds of fonts are read
(src/ColorFont.zig): those with layers of outlines, plain or with gradients (COLR, both versions), and those with PNG
pictures (CBDT, and sbix as on macOS). Fonts that only have SVG pictures are not. Without any such font emoji look like letters, as before.

Several characters that make up one emoji are drawn as one, such as families, flags, keycaps and hands with a color of skin. The
cursor moves over all of it, and Backspace deletes it at once. If the font does not know a combination, its parts are
shown. Some characters are only sometimes emoji: ❤ and © are drawn like letters, unless U+FE0F comes after them, and U+FE0E
makes text of any emoji.

With the two kinds of Noto Color Emoji every one of the 3,781 emoji of Unicode 16 is one picture, from the same glyph that
HarfBuzz finds. The gradients were compared by eye with those of Chromium, with a font made for testing them. In two ways it is as in
browsers and not as the format says: colors between two others are mixed without regard to gamma, and fonts that can vary are only drawn in their default form.

## Hebrew and Arabic

Text is stored in the order in which it is read, and shown with the Unicode bidirectional
algorithm (src/bidi.zig passes all of Unicode's own tests for it). This is so in labels, the help view,
text fields and the text display. Arabic letters join, and marks such as Hebrew points and Arabic vowels go
where the font wants them, see "Letters that change with their neighbors".

- The first letter of a paragraph decides its direction. In pages for the help view `dir="rtl"` and
  `dir="ltr"` do.
- Paragraphs from right to left are at the right in the help view, in text fields, and in a text display that
  wraps. Labels stay where their flags say.
- The left and right keys go to the left and right on the screen. With control they go by words.
- In a widget of your own, `Canvas.drawTextLine` draws such text in its order and `Canvas.textWidth`
  measures it. `Canvas.drawText` does not change the order.

## Widgets from right to left

`flitz.init(gpa, io, .{ .right_to_left = true })` or `flitz.app.setRightToLeft(true)` is for programs in Hebrew,
Arabic and other languages that are read that way. It is for the whole program and all its windows, and can be
changed at any time. The example `right_to_left` has a button for it, and all others take `--rtl`.

- "Left" in flags, alignments and the sides of a PackedGroup is then where things begin, which is at the right,
  and "right" is where they end. A program does not have to change anything else.
- What is placed by a layout, a PackedGroup or tiles is mirrored: rows begin at the right, and labels are at the
  right of their fields. Every widget measures the same as before. Children that are placed by coordinates stay there.
- Mirrored are also the marks of check and radio buttons, menus and their submenus, tabs, the columns of tables and
  browsers, trees, bars, the path above the files in a chooser, combo boxes, the buttons of a ValueInput, and tooltips.
  Vertical scrollbars are at the left. Tables, browsers and scroll groups with a layout begin at the right.
- The left and right arrow keys go where they point. In a tree and in a menu the left one opens.
- Tiles that the user moved stay with their neighbors when the direction changes.
- The direction of a text depends on its letters, see above, and not on this.
- Not mirrored are sliders, horizontal scrollbars, dials, thumb wheels, progress bars, pictures and symbols such as
  `@->` in labels, except for the arrows of a HelpDialog, and what is inside of a text display, a help view and AnsiWidget.
- Code that draws by itself can use `Widget.placed`, `Widget.placedIn` and `Widget.onScreen`, and
  `app.readingKey` for the arrow keys. The canvas knows nothing of all this. Flags for `label.drawText` are those of the screen,
  but `@l;`, `@r;` and columns in its text follow the direction.

## Letters that change with their neighbors

In some scripts letters join, change places or carry marks. What that looks like is in the tables GSUB, GPOS and
GDEF of a font, which src/OpenType.zig applies. src/complex.zig has the rules of the scripts: Arabic, N'Ko,
Hebrew, Thai, Lao, Devanagari, Bengali, Gurmukhi, Gujarati, Oriya, Tamil, Telugu, Kannada and Malayalam.
src/syllables.zig has those of Sinhala, Tibetan, Burmese and Khmer. This needs no other library.

- The text is taken in small pieces: a syllable, a letter with its marks, or Arabic letters that join. All
  of a piece comes from one font. If the chosen one cannot do it then others are searched, as for
  single characters.
- The cursor goes from syllable to syllable. Backspace takes away one character of it, though.
- An Arabic font without these tables is used with the ready-made joined characters in U+FB50 to U+FEFF, if it
  has them, and its marks go to the middle of the letter.
- A font can change syllables of Tibetan, Burmese, Khmer and Sinhala because of those next to them, and the distance
  between them: up to four on each side in Tibetan, where the dots between syllables count too, and one in the others.
  In the other scripts pieces do not know of each other, except for the kerning of Latin, Greek and Cyrillic letters.
- Tibetan lines are divided after the dot between syllables. Khmer, Burmese and Thai have no spaces between words, and
  finding the words needs a dictionary. A line of them is divided at U+200B, which many texts have, or else where it is full.

The results were compared with those of HarfBuzz for 7,000 to 53,000 words in each script, taken from the
translations of programs, in one to seven fonts; for N'Ko only with random letters. For Sinhala, Tibetan, Burmese and
Khmer it was 4,900 to 17,900 pieces of text without spaces, and random letters. They only differ for spellings that make
no sense, and where a font puts several marks on a hamza that is a mark itself. src/testdata/shaping.py makes a small
font with all kinds of tables, for the tests.

Latin, Greek and Cyrillic letters are drawn closer together or farther apart where the font says so (kerning, from GPOS
or the older table "kern"), and as ligatures such as "fi" if it has them. Liberation, the usual
font, only has kerning. This needs nothing from a program, but:

- The width of a text can be less than that of its parts. `Canvas.drawPart` and
  `Fonts.widthAt` take the whole text, and a place in it, so that parts fit together.
- The cursor also goes between the letters of a ligature, and a selection can end there.
- The Courier fonts have neither, so that columns stay below each other, and neither has AnsiWidget.
- Digits keep their distance from each other, and from points, commas and signs, so that numbers do not move when they change.
- Nothing changes across spaces, between characters from different fonts, or because of accents that are characters of their own.

The widths of 84,000 words are the same as with HarfBuzz in Liberation and DejaVu Serif, apart from such
numbers. In fonts that treat alphabets differently a few that mix two alphabets are not, as
punctuation between them counts for the other one.

`src/unicode_tables.py` makes src/unicode_tables.zig from the files of the Unicode Character Database.

## Keys and shortcuts

```zig
const Shortcut = flitz.event.Shortcut;
var buffer: [64]u8 = undefined;
const name = (Shortcut{ .key = .page_up, .ctrl = true }).write(&buffer); // "Ctrl+Page up"
const save = Shortcut.parse("Ctrl+S") orelse return error.NoKey;
_ = try menu.add("&File/&Save", save, .{ .function = saveFile });
```

This is what FLTK 2 has `key_name()` and `key()` for, but `parse` reads everything that `write` gives, so shortcuts can be
kept in the [preferences](#preferences). `flitz.event.Key` has the same two for a key alone. While a widget handles a key,
`app.current.shortcut()` is what the user holds.

`ShortcutInput` is a field for choosing one by pressing it:

```zig
const s: *flitz.ShortcutInput = try .create(&window.group, .{}, "&Save:");
s.setValue(save);
s.allows = isFree; // Others are shown in red.
if (s.value) |shortcut| ...; // Null for none.
```

- A click, enter or space makes it wait for the keys. Until then the tab key and the shortcuts of the program work as usual.
  Escape leaves it as it was, and backspace or the cross remove the shortcut.
- Unless `allows` says something else, keys that type something or move the cursor need ctrl, alt or meta.
- Keys that the desktop or an input method takes for itself do not get there.

- Upper and lower case are the same, also for Latin, Greek and Cyrillic letters: "Ctrl+S" is without shift, and "Ctrl+Shift+S" with it.
- "PageUp", "page_up" and "PgUp" are read, too, and "ctrl-s" and "Control + S". But not "#", "+" and "^" for alt, shift and
  ctrl, as in FLTK 2.
- Keys on the keypad are "Keypad 7" and "Keypad +". Those without a name are a number, such as "0x1008ff13".
- With a keyboard layout that has no Latin letters, such as the Russian one, X11 gives the letter of the key, such as
  "Ctrl+Ф". SDL on X11 gives the Latin letter in that place, "Ctrl+A".
- "Cmd+S" is ctrl where there is no such key. On macOS the meta key is written as "Cmd".
- What widgets do with ctrl and a letter, such as ctrl+A, ctrl+C and ctrl+Z, is with Cmd on macOS. So are the keys for the scale, and clicks that
  select one more row. Widgets of a program ask `app.current.commandLetter()`, which is 'c' for ctrl+C or Cmd+C, or `modifiers.command()`.

See examples/keys.zig.

## Suggestions

An `Input` can show below it what the user may want to type. FLTK 2 has nothing like it:

```zig
const city: *flitz.Input = try .create(&window.group, .{}, "&City:");
_ = try flitz.Suggestions.create(city, &cities); // []const []const u8, which has to stay.
_ = try flitz.Suggestions.createFrom(mail, find, null); // find() calls add() for each one, or addWith().
```

- Words that begin with the text come first, then those that contain it. Large and small letters are the same if they are
  ASCII. Ten are seen at once, see `rows`, or fewer on a small screen, and the user can scroll to the others. After `most` (1000) the rest
  is left out. A function with more should stop when `isFull` says so.
- The keyboard stays with the field. The up, down and page keys go to one of the list, and enter or a click takes it. Without one
  selected enter does what it always does. Escape closes the list, and alt with the down key opens it.
- Taking one replaces the whole text, as if the user had typed it: the field calls back and it can be undone.
- A function that finds something only later can call `open` then, which asks it again. `addWith` has a second text for the other
  side of the list, such as a price, which does not go into the field.
- It also works for the `input` of a `ComboBox`, but not for fields with several lines or for passwords. The field destroys it.

See examples/suggest.zig.

## Tags, switches, choices and a button with a menu

```zig
const tags: *flitz.TagInput = try .create(&window.group, .{}, "&Tags:");
_ = try tags.add("summer"); // Copies it. False if it is there already.
_ = try flitz.Suggestions.create(tags.input, &words);
tags.group.widget.setCallback(changed, null); // Look at tags.tags.items there.

const light: *flitz.Button = try .createSwitch(&window.group, .{}, "&Light");

const save: *flitz.SplitButton = try .create(&window.group, .{}, "&Save");
save.group.widget.setCallback(doSave, null);
_ = try save.menu.add("Save a &copy", null, .{ .function = saveCopy });

const period: *flitz.ChoiceBar = try .create(&window.group, .{}, "Show:");
for ([_][]const u8{ "&Day", "&Week", "&Month" }) |name| _ = try period.add(name);
period.choose(0);
period.group.widget.setCallback(showPeriod, null); // Look at period.value() there.
```

FLTK 2 has none of these.

- A `TagInput` holds several short texts, each in a box with a cross that removes it. Enter, a comma or a semicolon ends one
  (`separators`, which can be any characters), and so do leaving the field and closing the window. Pasting a list adds all of it.
- A button does not take the focus when it is clicked. Call `finish` in its callback, or what was typed last is missing.
- With `accepts` the program says which texts it wants, and `most` is how many there can be. What is not accepted stays in the
  field, and `finish` returns false.
- At the beginning of the field the backspace key chooses the last tag, and pressing it again removes that. The arrow keys go to
  the others.
- It is as high as its lines, which depends on its width. In a layout it gets that height by itself, and the window becomes
  higher if there is no room.
- A switch is a button that stays on or off, like a check. Use it for what happens at once.
- A `SplitButton` does the usual thing when it is clicked. The arrow beside it, or the down key, opens its `menu`, in which each
  item has its own callback.
- A `ChoiceBar` has a few buttons beside each other, all as wide as the widest one needs, and one of them is chosen. For more
  than about five a `Menu` as a `.choice` takes less room. The tab key stops there once, and the left and right keys choose. `add`
  returns the button, to give it a tooltip or a picture, or to deactivate it.

See examples/tags.zig, and examples/viewer.zig for the `ChoiceBar`.

## Input methods

Accents with dead keys, the compose key and input methods such as ibus and fcitx work in all text
fields, with both backends. What is being composed is shown in the field, at the cursor and with a
line below it; the part that the user is choosing characters for has a thicker one. It is not a part of
the text of the widget until it is done, and `undo` and callbacks know nothing about it. But an editor removes what is
selected as soon as composing starts, and that is an ordinary change. A click, or
another widget that gets the keyboard, ends it, and the input method decides if it is typed or lost.

A widget of your own that takes text has to do two things. It calls `app.setTextSpot` when it draws its
cursor, so that the input method can show its window there. And it handles `Event.composing`: draw it again
with what `app.composedIn` returns, and return true. Without that nobody sees what is composed until it is typed.

What to know about the X11 backend:

- It uses the input method in XMODIFIERS. If that is not running there are still dead keys and the
  compose key, and it looks again each time a window gets the keyboard.
- They depend on the locale of the user. If there is none it takes C.UTF-8 or en_US.UTF-8.
  The locale of the program itself does not change.
- It tells the input method where the cursor is when typing pauses for 0.1 seconds, because
  Xlib mixes up the keys if that happens while they arrive.
- While a menu is open the keys go to the menu and not to the input method.
- What is composed is in a window next to the cursor, or wherever the input method likes, if that or an
  older Xlib cannot do it in the field, or if the locale of the user is not one with UTF-8.

With SDL3, what is being composed is lost with a click, whatever the input method wants. And if one that uses XIM
sends only the characters that are new, SDL 3.4 puts them in the wrong order until the text is typed.

## Windows with a shape

`window.setShape(.{ .draw = circle })` before `show` makes a window without a frame that
is only there where the function draws; `Shape.fromImage` takes the shape from the
transparency of a picture. It is drawn again when the size changes. The X11 backend
loads libXext when the first shape is needed; without it the window is a
rectangle. See examples/shape.zig.

## Drag and drop

Selected text can be dragged from an Input or a TextDisplay to others, and to and from
other programs. Within one widget it moves, or is copied while ctrl is held; everywhere
else it is copied. The escape key ends it, before it does anything else in a field or window. A FileInput and the file
chooser take files from a file manager, and other fields their names.

A widget of your own in which the mouse moves something gets `.cancel` for the escape key while the button is down. If it returns true
nothing else gets the key.

A widget takes things by returning true for `.dnd_drag`, which it gets each time the mouse
moves. After that comes either `.dnd_leave` or `.dnd_drop`, with the text in
`app.current.text` and the paths in `app.current.files`. There is no separate paste, as in
FLTK 2. To drag something else out, call `app.startDrag(widget, text)` for `.drag`; unlike
`fltk::dnd()` it returns at once. See examples/drop.zig.

`app.startDragFiles(widget, paths)` does the same for files and directories. Other programs
get their addresses, and are only asked to copy them; those that want text get the paths.
A `FilePreview` does this with its file, also the one in the file chooser, and so do the rows
of the chooser. Where several files can be selected, those are dragged together.

For the rows of a program's own `Browser` or `Table` set its `dragging`. The function in it calls one of the
two above for what is selected; a table has `selectedText` for that. With `multiple` a row must be selected before
it can be dragged, as dragging over others selects them.

Any widget takes what is dragged there if its `dropping` is set. It gets a frame while something is over it that `accepts` returns true for. What the
widget or a field in it takes by itself, as above, does not get to these:

```zig
list.group.widget.dropping = .{ .context = &data, .accepts = accepts, .drop = drop };
fn accepts(_: ?*anyopaque, _: *flitz.Widget) bool {
    return app.current.dragged_from == &planner.group.widget;
}
fn drop(_: ?*anyopaque, w: *flitz.Widget) flitz.app.Error!void {
    // app.current.text, app.current.files
}
```

### Rows in another order

The user can put rows elsewhere in a `Browser` or `Table` if its `moving` is set. A line shows where they
would go, the rows scroll near the edges, and the escape key ends it. This works with all backends:

```zig
browser.moving = .own_rows; // The rows in browser.items, also from one parent into another.

table.moving = .{ .context = &data, .move = move };
fn move(_: *anyopaque, table: *flitz.Table, to: usize) flitz.app.Error!void {
    try table.moveSelected(Order, orders.items, to);
}
```

- `moveSelected` changes the list and keeps the same rows selected. A program whose rows are not in a list puts them
  in front of the row `to` by itself, and then calls `table.rowsMoved(to)`.
- A browser with a source needs a `move` that does all of that. The mark has the path that the first row gets, as if
  the others were still there. Then call `rowsChanged` and `setCurrent`. `accepts` can refuse places, also in a table.
- In a tree the middle of a parent puts rows into it, and a frame shows that. Below the last row of a parent, the mouse farther
  to the outside puts them after the parent.
- Alt with the up and down keys moves the selected rows, too. In a tree, alt with the left key takes them out of their parent,
  and with the right key puts them into the one before them.
- With `multiple` a row must be selected before it can be moved.
- Rows of a table stay where they are while `sorted` is set.
- With both `moving` and `dragging`, the rows are dragged when the mouse leaves the widget, or the window if another
  list in there receives rows.

### Rows from one list to another

A `Browser`, `Table` or `IconView` with `receiving` takes rows that the user drags out of another one, also in another window, if that has
`moving`. For an `IconView` these are its items. The line then shows in the other list, which also scrolls near its edges:

```zig
one.moving = .own_rows; // Browsers, with rows in `items`.
other.receiving = .own_rows;

table.receiving = .{ .context = &data, .receive = receive, .accepts = accepts };
fn accepts(_: *anyopaque, _: *flitz.Table, other: flitz.RowList, _: usize) bool {
    return other == .table; // Not from browsers, which have no `other.table`.
}
fn receive(_: *anyopaque, table: *flitz.Table, other: flitz.RowList, to: usize) flitz.app.Error!void {
    try table.takeSelected(Order, gpa, &paid, other.table, &open, to);
}
```

- `takeSelected` moves them from one list to the other, and selects them there. For anything else, such as from a table into a
  browser, `receive` has to do all that itself; `other` tells what kind it is, `.table`, `.browser` or `.icons`.
- The items of an `IconView` keep their pictures if these have the same size in both.
- `accepts` can refuse lists or places. A program that has several kinds of rows needs it.
- Both lists call back with the reason `selected`, first the one that has lost the rows. There is no call to `move`.
- Rows can be dragged out of a sorted table, in the order in which it shows them, but not into one.
- With the keyboard, ctrl+X takes the selected rows, which then have frames, and ctrl+V in the other list moves them there.
  While that list has the focus the line shows where: behind the current row, in front of what is in it if that is open,
  or in front of the row if `accepts` refuses that. Ctrl+shift+V puts them in front of the current row, such as to the top.
  The escape key ends it, as does hiding or deactivating the list with the rows. The rows that move are those that are
  selected at ctrl+V. Nothing goes to the clipboard.
- `accepts` is also called while drawing, so it must not change anything.
- With Wayland the rows can only be dragged within a window, as programs do not know there where their windows are. The keys do
  work between windows.
- A list that also has `dragging` gives its rows to other programs as soon as the mouse is outside of the windows that have a
  list for them. So another window of the program must not be apart from the first one then, or the keys have to be used.

See examples/two_lists.zig.

With SDL 3 nothing can be dragged out of the program, as SDL has no way to do that, and:

- What is dragged is only known when it is dropped, and other programs are told that it is
  taken even where it is not.
- Empty lines in dropped text get lost.
- Very large texts of other programs do not arrive (3 MB did not, 80 kB did).
- With Wayland, things can only be dragged within one window.

## High resolution screens

All places and sizes are in units, and a window has `scaleOf` pixels per unit. Programs
need nothing special: text and shapes are drawn with all pixels, also at scales
like 1.25. What comes in pixels is stretched, unless it says that it has more of them:

```zig
var symbol: flitz.ImageSymbol = .{ .image = image, .density = 2 }; // 64 pixels fill 32 units
patch.setDensity(2); // a NinePatch
```

The scale comes from the system: with X11 from the resource Xft.dpi, where 96 is 1,
in steps of a quarter; with SDL 3 from the display of each window, also when it
changes. `Options.scale` sets another one, and FLTK_SCALING_FACTOR in the environment
goes before both. It is never less than 1.

Both can change while the program runs:

```zig
app.setScale(1.5); // Everything: 1.5 pixels are one unit. Null goes back to how it was at the start.
app.setTextScale(1.25); // Only text, and what is measured with it.
app.scale_keys = .everything; // Or .text, or in the options: ctrl with plus, minus and 0.
app.scale_callback = .{ .function = keepIt }; // Look at app.forced_scale and flitz.Style.text_scale there.
```

- `setScale` leaves all sizes in units alone, and so all layouts. Windows get more pixels, but do not become larger than their
  monitor unless their contents need that. Maximized ones keep their pixels and are laid out again. Going back makes windows as
  large as they were, unless the user has changed that meanwhile. One that stops being maximized gets the pixels that it had
  before, whatever the scale was then.
- `setTextScale` multiplies all sizes of text, also those that a style of a widget sets. Layouts, fields, rows and gaps follow, as
  they are measured with the font. Widgets at fixed places do not, and neither do pictures and the widths of columns.
- `Style.get` has the size that is used, and `plain` the one that was set.
- The keys only work if no widget has another use for them. A `PictureView` with the focus makes its picture larger.

See examples/scale.zig. All examples have the keys.

- The X11 backend reads the scale of the system when it starts, and has one for all monitors.
- At scales between whole numbers, lines of one unit are not all equally thick.
- With Wayland and such a scale, a window whose size gives no whole number of pixels
  may look a bit soft, as the compositor stretches it.
- A Surface of your own needs the `scale` of the window, or it is stretched.

## Backends

src/platform.zig is all that a backend has to implement: fifteen functions, some optional
ones for the scale, shapes, states such as fullscreen, icons, input methods, dragging to other programs and the graphics card, plus a call to `app.dispatch` for each
event, to `app.pasted` with the text that `requestClipboard` was called for, and to `app.dragOver`, `app.dragLeave` and `app.dropped`
for what is dragged here from other programs. Text that is pasted or dropped need not be UTF-8. There are X11 (src/X11.zig), SDL 3
(src/Sdl3.zig) and one without a screen (src/Headless.zig) for tests and
pictures. Others can be passed to `flitz.init` without changing the library. One that can wait for
files too sets `waits_for_files`, takes them from `app.listFiles` and calls `app.filesReady`.

`zig build -Dbackend=x11|sdl3|none` chooses. The default is x11 on Linux and BSD,
sdl3 on Windows and macOS, and none elsewhere. What to know about SDL 3:

- It was tested on Linux, with X11 and Wayland, and on Windows 11 in a virtual machine. The examples run on macOS, too, but not everything was tried there yet.
  [TESTING.md](TESTING.md) says what to try there.
- With Wayland, menus that are taller than the screen cannot be scrolled, and a
  click on the empty desktop may not close a menu.
- With SDL on X11, a window with a shape needs a compositor. Without one the rest of
  its rectangle is black. The X11 backend does not need one.
- While a window is dragged or its size is changed on Windows and macOS, its contents follow, but timeouts and
  everything else wait until the mouse is released.
- A key that is held while the program starts counts as pressed.
- On X11 this turns off SDL's use of XInput2, which reported some clicks twice.
  Set SDL_VIDEO_X11_XINPUT2=1 in the environment to get it back.

For Windows, also from another system, get the SDL3-devel package for MinGW and unpack it. In its
x86_64-w64-mingw32/lib copy libSDL3.dll.a to libSDL3.a, the name that Zig looks for. Then:

    zig build -Dtarget=x86_64-windows-gnu --search-prefix path/to/x86_64-w64-mingw32

SDL3.dll from its bin has to be next to the programs.

The X11 backend knows separate monitors if libXinerama is there, and otherwise takes them as one.
It ignores X errors in the whole process, as they are normal when
other programs go away. Set your own handler after `flitz.init` to see them.

## Not there yet

- There are Widget, Group, ScrollGroup, TabGroup, TiledGroup, DockGroup,
  WizardGroup, StepBar, PageBar, FlowGroup, Window, Button (also as a check, radio, switch, light, highlight, arrow, repeat or
  return button), SplitButton, ChoiceBar, Input (also as an output field or for digits), TagInput, ValueInput, ValueOutput,
  ValueSlider, Slider, RangeSlider, Scrollbar, Dial, ThumbWheel, Clock, Picture, PictureView, CropView, IconView, HexView, LogView, ChatView, DiffView, TreeMap, FlameGraph, GraphView, Timeline, WaveView, MapView, KeyboardView, HeatMap, BoardView, GpuView, ProgressBar, Meter, Rating, ComboBox,
  PackedGroup, BarGroup, SectionGroup, PropertyList, Chart, Popover, CommandFinder, ToolBar, MessageBar, StatusBar, Browser, Table, SheetView, TextDisplay (also as an editor), Menu,
  which is a menu bar, a choice, a menu button, a cycle button or a context menu,
  HelpView, FileInput, AnsiWidget, ColorMap, ColorInput, GradientInput, PointInput, CurveInput, SketchInput, FontChooser, Calendar, DateInput, TimeInput, ShortcutInput, FindBar, Suggestions, Label, and the choosers above. In `flitz_calendar` there are
  Planner, AppointmentForm, TaskForm, ZoneInput and RepeatInput.
- Images in other formats, such as WebP, TIFF and SVG.
- The choosers of the system for colors and fonts. The one for files is there.
- With the X11 backend, copying or dragging more than the X server takes in one request (it depends on the server,
  often 16 MB) to other programs. Pasting and dropping has no such limit.
- Dragging pictures out that are not files, and dragging to windows
  that only have an XdndProxy, such as some desktops.
- Letters that change with their neighbors in the scripts that are not in the list above, such as Javanese and Balinese,
  whose characters are drawn one by one; forms that a font has for one language only;
  and in AnsiWidget, which draws every character by itself.
- AnsiWidget shows Hebrew and Arabic in the order in which they are stored.
- Dividing lines in Thai and other languages that have no spaces and need a dictionary for that, and hyphens.
  A double click on Chinese or Japanese text selects all of it up to the next space.
- Fonts that can vary and have PostScript outlines (CFF2), and the other widths of those that are read.
- Emoji that consist of several characters in AnsiWidget, and fonts that have emoji as SVG pictures.

Left out on purpose: SystemMenuBar, which only does something on macOS and is
called a proof of concept in its own source; forms and GLUT compatibility, the OpenGL widgets (see
[GpuView](#drawing-with-the-graphics-card) instead), old X11 features,
plugins, and the themes of FLTK 2, which are compiled code or .scheme files; [Themes](#themes) are something else.

## License

The FLTK License, which is the GNU LGPL version 2 with exceptions, for instance for static linking: see [COPYING](COPYING).
Much of this is derived from FLTK 2.0, copyright 1998-2011 by Bill Spitzak and others.
src/nine_patch_scale.zig is under the MIT license, see src/nine_patch_scale.LICENSE.
