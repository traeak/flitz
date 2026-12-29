// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! Appointments for programs that use flitz: a planner, time zones, what happens again, and calendar files. The widgets for
//! only a date or a time are in flitz itself. See README.md.

const flitz = @import("flitz");

/// A date and a time.
pub const Moment = @import("Moment.zig");
/// A time zone.
pub const Zone = @import("Zone.zig");
/// The time zones that a user can choose from, and a field for that.
pub const ZoneList = @import("ZoneList.zig");
pub const ZoneInput = @import("ZoneInput.zig");
/// On which days something happens again.
pub const Repeat = @import("Repeat.zig");
pub const RepeatInput = @import("RepeatInput.zig");
/// Tells a program some time before something begins.
pub const Reminders = @import("Reminders.zig");
/// All about one appointment.
pub const AppointmentForm = @import("AppointmentForm.zig");
/// All about one thing to do.
pub const TaskForm = @import("TaskForm.zig");
/// Days with their hours, and what is to happen in them.
pub const Planner = @import("Planner.zig");
/// Calendar files.
pub const ics = @import("ics.zig");

/// For flitz.Theme.more_styles, so that themes can also change these widgets.
pub const styles = flitz.Theme.stylesOf(&.{
    .{ "AppointmentForm", AppointmentForm },
    .{ "Planner", Planner },
    .{ "RepeatInput", RepeatInput },
    .{ "TaskForm", TaskForm },
    .{ "ZoneInput", ZoneInput },
});

test {
    @import("std").testing.refAllDecls(@This());
    _ = @import("tests.zig");
}
