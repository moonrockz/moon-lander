const std = @import("std");
const moonlander_plugin = @import("moonlander_plugin");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const heartbeat = moonlander_plugin.addPlugin(b, .{
        .name = "heartbeat",
        .root = b.path("heartbeat.zig"),
        .target = target.query,
    });
    b.installArtifact(heartbeat);
    const pulse = moonlander_plugin.addPlugin(b, .{
        .name = "pulse",
        .root = b.path("pulse.zig"),
        .target = target.query,
    });
    b.installArtifact(pulse);
}
