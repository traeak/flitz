// Part of the Zig port of FLTK 2. Derived from FLTK 2.0,
// Copyright 1998-2011 by Bill Spitzak and others.
// Licensed under the FLTK Library License (GNU LGPL v2 with exceptions);
// see COPYING at the top of the repository.

//! A package of its own, as flitz does not need raylib. In this folder:
//!   zig build run
//!   zig build run --fork=PATH    # with a raylib-zig that is already there

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const backend = b.option([]const u8, "backend", "What shows the windows, see flitz: x11 or sdl3");

    const flitz_package = if (backend) |name|
        b.dependency("flitz", .{ .target = target, .optimize = optimize, .backend = name })
    else
        b.dependency("flitz", .{ .target = target, .optimize = optimize });
    const flitz = flitz_package.module("flitz");
    // Raylib draws in memory, which is far too slow without this.
    const raylib = b.dependency("raylib_zig", .{
        .target = target,
        .optimize = @as(std.builtin.OptimizeMode, .fast),
        .platform = .memory,
        .raudio = false,
        // What draws in memory needs C11, and includes itself by a path that starts where the build runs.
        .config = @as([]const u8, "-std=gnu11 -I."),
    }).module("raylib");
    const common = b.createModule(.{
        .root_source_file = flitz_package.path("examples/common.zig"),
        .imports = &.{.{ .name = "flitz", .module = flitz }},
    });
    const exe = b.addExecutable(.{
        .name = "raylib_view",
        .root_module = b.createModule(.{
            .root_source_file = b.path("main.zig"),
            .target = target,
            .optimize = optimize,
            .imports = &.{
                .{ .name = "flitz", .module = flitz },
                .{ .name = "common", .module = common },
                .{ .name = "raylib", .module = raylib },
            },
        }),
    });
    b.installArtifact(exe);
    const run = b.addRunArtifact(exe);
    run.addPassthruArgs();
    b.step("run", "Run the raylib example").dependOn(&run.step);
}
