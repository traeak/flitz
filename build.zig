// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

const std = @import("std");

const Backend = enum {
    x11,
    sdl3,
    /// Programs have to pass one to flitz.init.
    none,
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const backend = b.option(Backend, "backend", "What shows the windows (default: x11 on Linux and BSD, sdl3 on Windows and macOS, or else none)") orelse
        switch (target.result.os.tag) {
            .linux, .freebsd, .openbsd, .netbsd, .dragonfly, .illumos => Backend.x11,
            .windows, .macos => .sdl3,
            else => .none,
        };
    // On Windows it is rarely there, and if this is built elsewhere it tells about the wrong SDL.
    const sdl_pkg_config: std.Build.Module.SystemLib.UsePkgConfig = switch (target.result.os.tag) {
        .linux, .windows => .no,
        else => .yes,
    };
    const options = b.addOptions();
    options.addOption(Backend, "backend", backend);
    const flitz = b.addModule("flitz", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = if (backend != .none) true else null,
    });
    flitz.addOptions("build_options", options);
    switch (backend) {
        .x11 => flitz.linkSystemLibrary("X11", .{ .use_pkg_config = .no }),
        .sdl3 => flitz.linkSystemLibrary("SDL3", .{
            .use_pkg_config = sdl_pkg_config,
        }),
        .none => {},
    }

    // Only for programs that have appointments. See calendar/root.zig.
    const calendar = b.addModule("flitz_calendar", .{
        .root_source_file = b.path("calendar/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "flitz", .module = flitz }},
    });

    for ([_][]const u8{ "hello", "button", "nine_patch", "theme", "widgets", "controls", "browser", "table", "tiles", "choosers", "bars", "editor", "dials", "help", "terminal", "shape", "window", "settings", "loop", "pictures", "moving", "drop", "right_to_left", "gpu", "two_lists", "dates", "sections", "lines", "monitors", "keys", "pointer", "pen", "suggest", "metrics", "chart", "tags", "viewer", "icons", "documents", "filter", "commands", "meters", "flow", "scale", "planner", "hex", "log", "compare", "sizes", "gradient", "curve", "graph", "timeline", "heat", "board", "sketch", "dock", "chat", "crop", "sheet", "flame", "wave", "map", "piano" }) |name| {
        const exe = b.addExecutable(.{
            .name = name,
            .root_module = b.createModule(.{
                .root_source_file = b.path(b.fmt("examples/{s}.zig", .{name})),
                .target = target,
                .optimize = optimize,
                .imports = &.{ .{ .name = "flitz", .module = flitz }, .{ .name = "flitz_calendar", .module = calendar } },
            }),
        });
        b.installArtifact(exe);
        const run = b.addRunArtifact(exe);
        run.addPassthruArgs();
        b.step(b.fmt("run-{s}", .{name}), b.fmt("Run the {s} example", .{name})).dependOn(&run.step);
    }

    // Needs headers that the others do not, so it is only built when asked for.
    if (backend != .none) {
        const headers = b.addTranslateC(.{
            .root_source_file = b.path(if (backend == .x11) "examples/cube/vulkan.h" else "examples/cube/sdl.h"),
            .target = target,
            .optimize = optimize,
        });
        if (target.result.os.tag == .windows) {
            // The library itself comes with flitz.
            for (b.graph.search_prefixes.items) |prefix| headers.addIncludePath(.{ .cwd_relative = b.pathJoin(&.{ prefix, "include" }) });
        } else headers.linkSystemLibrary(if (backend == .x11) "vulkan" else "SDL3", .{
            .use_pkg_config = sdl_pkg_config,
        });
        const cube = b.addExecutable(.{
            .name = "cube",
            .root_module = b.createModule(.{
                .root_source_file = b.path("examples/cube.zig"),
                .target = target,
                .optimize = optimize,
                .imports = &.{ .{ .name = "flitz", .module = flitz }, .{ .name = "c", .module = headers.createModule() } },
            }),
        });
        b.step("cube", "Build the cube example, which needs the headers of Vulkan or SDL 3").dependOn(&b.addInstallArtifact(cube, .{}).step);
        const run = b.addRunArtifact(cube);
        run.addPassthruArgs();
        b.step("run-cube", "Run the cube example").dependOn(&run.step);
    }

    const tests = b.step("test", "Run the tests; they need no display");
    for ([_]*std.Build.Module{ flitz, calendar }) |module| tests.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = module })).step);
}
