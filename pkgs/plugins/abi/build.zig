//! The Zig package `moonlander_plugin` of the native plugin ABI (openspec add-service-plugins,
//! ABI-1 and ABI-3). It gives the module `moonlander_plugin` (abi.zig), the build helper
//! `addPlugin`, and the steps `generate`, `check` and `test` of this repository.

const std = @import("std");
const builtin = @import("builtin");

/// The oldest Zig that this package supports, from build.zig.zon.
pub const minimum_zig_version: []const u8 = @as(struct {
    name: @EnumLiteral(),
    version: []const u8,
    fingerprint: u64,
    minimum_zig_version: []const u8,
    paths: []const []const u8,
}, @import("build.zig.zon")).minimum_zig_version;

comptime {
    const minimum = std.SemanticVersion.parse(minimum_zig_version) catch unreachable;
    if (builtin.zig_version.order(minimum) == .lt) {
        @compileError("moonlander_plugin needs Zig " ++ minimum_zig_version ++ " or newer, not " ++ builtin.zig_version_string);
    }
}

/// The options of `addPlugin`.
pub const PluginOptions = struct {
    /// The name of the library: `lib<name>.a`, or `<name>.lib` on Windows.
    name: []const u8,
    /// The root source file of the plugin. It can import the module `moonlander_plugin`.
    root: std.Build.LazyPath,
    /// The target. The helper adds the MSVC ABI on Windows and the deployment target 14.0 on
    /// macOS when the query does not name them.
    target: std.Target.Query = .{},
    optimize: std.builtin.Optimize = .ReleaseSafe,
};

/// A static library of a plugin that links into a MoonBit native executable: it holds the
/// runtime functions of the compiler, it has position-independent code, it uses libc on Linux
/// and macOS, and it has the MSVC ABI on Windows. The application links it with the flags of
/// the native plugin guide, and adds `ntdll.lib` on Windows.
pub fn addPlugin(b: *std.Build, options: PluginOptions) *std.Build.Step.Compile {
    var query = options.target;
    const os = b.resolveTargetQuery(query).result.os.tag;
    if (os == .windows and query.abi == null) query.abi = .msvc;
    if (os == .macos and query.os_version_min == null) {
        query.os_version_min = .{ .semver = .{ .major = 14, .minor = 0, .patch = 0 } };
    }
    const target = b.resolveTargetQuery(query);
    const abi_module = b.dependencyFromBuildZig(@This(), .{}).module("moonlander_plugin");
    const module = b.createModule(.{
        .root_source_file = options.root,
        .target = target,
        .optimize = options.optimize,
        .link_libc = os != .windows,
        .pic = true,
        .imports = &.{.{ .name = "moonlander_plugin", .module = abi_module }},
    });
    const library = b.addLibrary(.{ .linkage = .static, .name = options.name, .root_module = module });
    library.bundle_compiler_rt = true;
    return library;
}

pub fn build(b: *std.Build) void {
    const abi_module = b.addModule("moonlander_plugin", .{ .root_source_file = b.path("abi.zig") });

    const generator = b.addExecutable(.{
        .name = "generate",
        .root_module = b.createModule(.{
            .root_source_file = b.path("generate.zig"),
            .target = b.graph.host,
            .imports = &.{.{ .name = "abi", .module = abi_module }},
        }),
    });

    const generate = b.addRunArtifact(generator);
    generate.addArg("generate");
    generate.addDirectoryArg(b.path("."));
    generate.has_side_effects = true;
    b.step("generate", "Write moonlander_plugin.h and abi_layout.generated.mbt from abi.zig").dependOn(&generate.step);

    const check = b.addRunArtifact(generator);
    check.addArg("check");
    check.addDirectoryArg(b.path("."));
    check.has_side_effects = true;
    b.step("check", "Fail when a generated file differs from a new generation").dependOn(&check.step);

    const tests = b.addTest(.{ .root_module = b.createModule(.{
        .root_source_file = b.path("abi.zig"),
        .target = b.graph.host,
    }) });
    b.step("test", "Run the layout tests of abi.zig").dependOn(&b.addRunArtifact(tests).step);
}
