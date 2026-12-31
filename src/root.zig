// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! FLTK 2 in Zig. See README.md.

pub const app = @import("app.zig");
pub const init = app.init;
pub const deinit = app.deinit;
pub const run = app.run;
/// What was chosen with -Dbackend.
pub const backend = @import("build_options").backend;

pub const Widget = @import("Widget.zig");
pub const Group = @import("Group.zig");
pub const Window = @import("Window.zig");
pub const Monitor = @import("Monitor.zig");
pub const Button = @import("Button.zig");
pub const Input = @import("Input.zig");
pub const Valuator = @import("Valuator.zig");
pub const Slider = @import("Slider.zig");
/// With two knobs.
pub const RangeSlider = @import("RangeSlider.zig");
pub const Scrollbar = @import("Scrollbar.zig");
pub const ScrollGroup = @import("ScrollGroup.zig");
pub const ScrollArea = @import("ScrollArea.zig");
pub const TabGroup = @import("TabGroup.zig");
/// What people write to each other.
pub const ChatView = @import("ChatView.zig");
pub const SheetView = @import("SheetView.zig");
pub const FlameGraph = @import("FlameGraph.zig");
pub const WaveView = @import("WaveView.zig");
pub const MapView = @import("MapView.zig");
pub const KeyboardView = @import("KeyboardView.zig");
pub const CropView = @import("CropView.zig");
/// Panels that the user arranges.
pub const DockGroup = @import("DockGroup.zig");
pub const TiledGroup = @import("TiledGroup.zig");
pub const ColorChooser = @import("ColorChooser.zig");
/// A field for a color.
pub const ColorInput = @import("ColorInput.zig");
pub const ColorMap = @import("ColorMap.zig");
pub const FontChooser = @import("FontChooser.zig");
pub const Label = @import("Label.zig");
pub const ComboBox = @import("ComboBox.zig");
pub const PackedGroup = @import("PackedGroup.zig");
pub const FlowGroup = @import("FlowGroup.zig");
pub const BarGroup = @import("BarGroup.zig");
/// A button, and a menu beside it.
pub const SplitButton = @import("SplitButton.zig");
/// A field for several short texts.
pub const TagInput = @import("TagInput.zig");
pub const SectionGroup = @import("SectionGroup.zig");
pub const Popover = @import("Popover.zig");
/// Finds and runs the commands of a menu.
pub const CommandFinder = @import("CommandFinder.zig");
/// Buttons beside each other, one of which is chosen.
pub const ChoiceBar = @import("ChoiceBar.zig");
/// Names, and widgets that change what they stand for.
pub const PropertyList = @import("PropertyList.zig");
/// Bars and lines.
pub const Chart = @import("Chart.zig");
/// Many pictures with their names.
pub const IconView = @import("IconView.zig");
/// Can be made larger and smaller, and moved.
pub const PictureView = @import("PictureView.zig");
/// Bytes as numbers and characters.
pub const HexView = @import("HexView.zig");
/// Lines that keep coming, such as the messages of a program.
pub const LogView = @import("LogView.zig");
pub const StatusBar = @import("StatusBar.zig");
pub const TextBuffer = @import("TextBuffer.zig");
/// Also the text editor, see its createEditor().
pub const TextDisplay = @import("TextDisplay.zig");
pub const FileChooser = @import("FileChooser.zig");
pub const FileIcon = @import("FileIcon.zig");
pub const FilePreview = @import("FilePreview.zig");
pub const PathBar = @import("PathBar.zig");
pub const FileInput = @import("FileInput.zig");
pub const AnsiWidget = @import("AnsiWidget.zig");
pub const HelpView = @import("HelpView.zig");
pub const HelpDialog = @import("HelpDialog.zig");
/// Messages and questions.
pub const dialog = @import("dialog.zig");
pub const files = @import("files.zig");
pub const Preferences = @import("Preferences.zig");
pub const Browser = @import("Browser.zig");
pub const Table = @import("Table.zig");
/// Where rows come from that are dragged to another list.
pub const RowList = @import("row_lists.zig").RowList;
pub const walk = @import("walk.zig");
pub const ProgressBar = @import("ProgressBar.zig");
/// For numbers that go up and down, with colored ranges.
pub const Meter = @import("Meter.zig");
/// Boxes as large as what they stand for.
pub const TreeMap = @import("TreeMap.zig");
/// For colors that run into each other.
pub const GradientInput = @import("GradientInput.zig");
/// Cards in columns that the user moves.
pub const BoardView = @import("BoardView.zig");
/// Numbers that are shown as colors.
pub const HeatMap = @import("HeatMap.zig");
/// Rows of bars that begin and end at some time.
pub const Timeline = @import("Timeline.zig");
/// Boxes that are connected with lines.
pub const GraphView = @import("GraphView.zig");
/// A point that sets two numbers.
pub const PointInput = @import("PointInput.zig");
/// A curve through points that can be moved.
pub const CurveInput = @import("CurveInput.zig");
/// A field to draw in by hand.
pub const SketchInput = @import("SketchInput.zig");
/// Two texts beside each other, and how they differ.
pub const DiffView = @import("DiffView.zig");
/// Finds out how two texts differ.
pub const diff = @import("diff.zig");
/// The numbers of pages.
pub const PageBar = @import("PageBar.zig");
/// Stars, for how good something is.
pub const Rating = @import("Rating.zig");
pub const ValueInput = @import("ValueInput.zig");
pub const ValueOutput = @import("ValueOutput.zig");
pub const ValueSlider = @import("ValueSlider.zig");
pub const Dial = @import("Dial.zig");
pub const ThumbWheel = @import("ThumbWheel.zig");
pub const Clock = @import("Clock.zig");
pub const Date = @import("Date.zig");
pub const Calendar = @import("Calendar.zig");
pub const DateInput = @import("DateInput.zig");
/// For making widgets with a text field inside.
pub const fields = @import("fields.zig");
/// For changing names in place.
pub const in_place = @import("in_place.zig");
pub const Time = @import("Time.zig");
pub const TimeInput = @import("TimeInput.zig");
/// A list below an Input that changes while the user types.
pub const Suggestions = @import("Suggestions.zig");
/// For choosing a shortcut by pressing it.
pub const ShortcutInput = @import("ShortcutInput.zig");
/// Buttons, with a menu for those that have no room.
pub const ToolBar = @import("ToolBar.zig");
/// Tells something without stopping the user.
pub const MessageBar = @import("MessageBar.zig");
/// For finding and replacing in a TextDisplay.
pub const FindBar = @import("FindBar.zig");
pub const MovingImage = @import("MovingImage.zig");
/// Also moving ones.
pub const Picture = @import("Picture.zig");
pub const WizardGroup = @import("WizardGroup.zig");
/// Shows which of several steps are done, such as the pages of a WizardGroup.
pub const StepBar = @import("StepBar.zig");
/// For drawing with Vulkan and the like.
pub const GpuView = @import("GpuView.zig");
/// Rows and columns, see Group.setLayout.
pub const layout = @import("Layout.zig");
pub const Menu = @import("Menu.zig");
pub const Popup = @import("Popup.zig");
pub const Tooltip = @import("Tooltip.zig");
pub const Item = @import("items.zig").Item;
pub const Submenu = @import("items.zig").Submenu;
pub const Divider = @import("items.zig").Divider;
pub const drawArrow = @import("items.zig").drawArrow;
pub const drawCheckMark = @import("items.zig").drawCheckMark;

pub const Style = @import("Style.zig");
pub const Theme = @import("Theme.zig");
pub const Symbol = @import("Symbol.zig");
pub const boxes = @import("boxes.zig");
pub const NinePatch = @import("nine_patch.zig").NinePatch;
pub const NinePatchBox = @import("nine_patch.zig").NinePatchBox;
pub const ImageSymbol = @import("ImageSymbol.zig");
/// Pictures by name, each of them read only once.
pub const SharedImage = @import("SharedImage.zig");
pub const StateImage = @import("StateImage.zig");
pub const TiledImage = @import("TiledImage.zig");
pub const bidi = @import("bidi.zig");
pub const label = @import("label_text.zig");
pub const LabelType = label.LabelType;

pub const Rectangle = @import("geometry.zig").Rectangle;
pub const Insets = @import("geometry.zig").Insets;
pub const Color = @import("color.zig").Color;
pub const setBackground = @import("color.zig").setBackground;
pub const Flags = @import("flags.zig").Flags;
pub const Font = @import("fonts.zig").Font;
pub const Canvas = @import("Canvas.zig");
pub const Line = Canvas.Line;
pub const Surface = @import("Surface.zig");
pub const png = @import("png.zig");
/// For the frames of a GIF.
pub const gif = @import("gif.zig");
/// Reads PNG, GIF, JPEG, BMP, PNM, XPM and XBM.
pub const image = @import("image.zig");

pub const event = @import("event.zig");
pub const Event = event.Event;
pub const platform = @import("platform.zig");
pub const Cursor = platform.Cursor;
/// For a mouse pointer of the program's own.
pub const CursorPicture = platform.CursorPicture;
pub const Headless = @import("Headless.zig");
/// Only in tests, also those of modules that use flitz.
pub const testing = if (@import("builtin").is_test) @import("test_helpers.zig") else struct {};

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("color.zig");
    _ = @import("fonts.zig");
    _ = @import("diff.zig");
    _ = @import("digits.zig");
    _ = @import("html.zig");
    _ = @import("line_break.zig");
    _ = bidi;
    _ = @import("shape.zig");
    _ = @import("complex.zig");
    _ = @import("syllables.zig");
    _ = @import("OpenType.zig");
    _ = @import("ColorFont.zig");
    _ = @import("bmp.zig");
    _ = @import("pnm.zig");
    _ = @import("xpm.zig");
    _ = @import("web_colors.zig");
    _ = @import("x11_colors.zig");
    _ = @import("gif.zig");
    _ = @import("jpeg.zig");
    _ = @import("nine_patch.zig");
    _ = @import("nine_patch_scale.zig");
    // Only what needs no SDL or Xlib.
    _ = @import("Sdl3.zig");
    _ = @import("X11.zig");
    _ = @import("X11Pens.zig");
    _ = @import("Portal.zig");
    _ = ColorInput;
    _ = @import("tests.zig");
}
