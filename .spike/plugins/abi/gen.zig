const std = @import("std");
const abi = @import("abi.zig");

const structs = .{ .{ "moonlander_buffer", abi.Buffer }, .{ "moonlander_host", abi.Host }, .{ "moonlander_service", abi.Service } };

fn cType(comptime T: type) []const u8 {
    comptime {
        if (T == u32) return "uint32_t";
        if (T == u64) return "uint64_t";
        if (T == u8) return "uint8_t";
        if (T == void) return "void";
        if (T == anyopaque) return "void";
        for (structs) |s| if (T == s[1]) return s[0];
        switch (@typeInfo(T)) {
            .optional => |o| return cType(o.child),
            .pointer => |p| return (if (@typeInfo(p.child) != .@"fn" and isConst(T)) "const " else "") ++ cType(p.child) ++ " *",
            else => @compileError("no C type for " ++ @typeName(T)),
        }
    }
}

fn isConst(comptime T: type) bool {
    const i = @typeInfo(T).pointer;
    return if (@hasField(@TypeOf(i), "is_const")) i.is_const else i.attrs.@"const";
}

fn fnOf(comptime T: type) ?type {
    return switch (@typeInfo(T)) {
        .optional => |o| fnOf(o.child),
        .pointer => |p| if (@typeInfo(p.child) == .@"fn") p.child else null,
        else => null,
    };
}

fn field(comptime name: []const u8, comptime T: type) []const u8 {
    comptime {
        if (fnOf(T)) |F| {
            const f = @typeInfo(F).@"fn";
            var s: []const u8 = cType(f.return_type.?) ++ " (*" ++ name ++ ")(";
            for (f.param_types, 0..) |p, i| s = s ++ (if (i == 0) "" else ", ") ++ cType(p.?);
            return s ++ ")";
        }
        return cType(T) ++ " " ++ name;
    }
}

const header = blk: {
    @setEvalBranchQuota(100000);
    var s: []const u8 = "/* Generated from abi.zig. Do not edit. */\n#ifndef MOONLANDER_PLUGIN_H\n#define MOONLANDER_PLUGIN_H\n#include <stddef.h>\n#include <stdint.h>\n\n";
    s = s ++ std.fmt.comptimePrint("#define MOONLANDER_ABI_VERSION {d}u\n", .{abi.abi_version});
    for (structs) |d| {
        s = s ++ "\ntypedef struct " ++ d[0] ++ " {\n";
        for (std.meta.fieldNames(d[1])) |n| s = s ++ "  " ++ field(n, @FieldType(d[1], n)) ++ ";\n";
        s = s ++ "} " ++ d[0] ++ ";\n";
        s = s ++ std.fmt.comptimePrint("typedef char {s}_size[(sizeof({s}) == {d}) ? 1 : -1];\n", .{ d[0], d[0], @sizeOf(d[1]) });
        for (std.meta.fieldNames(d[1])) |n|
            s = s ++ std.fmt.comptimePrint("typedef char {s}_{s}_at[(offsetof({s}, {s}) == {d}) ? 1 : -1];\n", .{ d[0], n, d[0], n, @offsetOf(d[1], n) });
    }
    break :blk s ++ "\n#endif\n";
};

const moonbit = blk: {
    var s: []const u8 = "// Generated from abi.zig. Do not edit.\n\n///|\n" ++ std.fmt.comptimePrint("const ABI_VERSION : UInt = {d}\n", .{abi.abi_version});
    for (std.meta.fieldNames(abi.Status)) |n| {
        var up: [n.len]u8 = undefined;
        _ = std.ascii.upperString(&up, n);
        s = s ++ std.fmt.comptimePrint("\n///|\nconst STATUS_{s} : UInt = {d}\n", .{ &up, @intFromEnum(@field(abi.Status, n)) });
    }
    break :blk s ++ std.fmt.comptimePrint("\n///|\nconst SERVICE_SIZE : Int = {d}\n", .{@sizeOf(abi.Service)});
};

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const text = if (args.len > 1 and std.mem.eql(u8, args[1], "c")) header else moonbit;
    try std.Io.File.stdout().writeStreamingAll(init.io, text);
}
