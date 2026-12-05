//! The native plugin ABI of Moon-Lander, version 1 (openspec add-service-plugins, ABI-1 and
//! ABI-2). This file is the one source of the ABI: `zig build generate` writes the C header
//! `moonlander_plugin.h` and the MoonBit constants `abi_layout.generated.mbt` from it, and
//! `zig build check` fails when one of them is stale.
//!
//! A plugin gives one entry function that returns its service table. The host gives the
//! plugin a host table with an allocator, a log function and a wake function. Each call takes
//! the request bytes of the host and gives response bytes from the allocator of the host.
//! The layout is for 64-bit targets.

/// The version of the ABI. A change of meaning needs a new version; new fields go at the end
/// of a table and change only its size.
pub const abi_version: u32 = 1;

/// The operations of the contract, in the order of the call functions of `Service`.
pub const Operation = enum(u32) {
    describe = 0,
    start = 1,
    handle = 2,
    tick = 3,
    stop = 4,
};

/// The status of a call. With `rejected` and `failure`, the response is a UTF-8 message.
pub const Status = enum(u32) {
    success = 0,
    rejected = 1,
    failure = 2,
};

/// The level of a log entry.
pub const LogLevel = enum(u32) {
    trace = 0,
    debug = 1,
    info = 2,
    warn = 3,
    @"error" = 4,
};

/// A byte buffer. A response with length 0 can have no data.
pub const Buffer = extern struct {
    data: ?[*]u8,
    length: u64,

    pub const doc = "A byte buffer. A response with length 0 can have no data.";
    pub const field_doc = .{
        .data = "The first byte, or null when the length is 0.",
        .length = "The number of bytes.",
    };
};

/// The table that the host gives to `Service.create`. It is valid until `Service.destroy`
/// returns, or until a failed `create` returns. Use `alloc`, `free` and `log` only during
/// `create` or a call, on the thread of that call. Use `wake` from any thread.
pub const Host = extern struct {
    abi_version: u32,
    struct_size: u32,
    context: ?*anyopaque,
    alloc: *const fn (?*anyopaque, u64) callconv(.c) ?[*]u8,
    free: *const fn (?*anyopaque, ?[*]u8) callconv(.c) void,
    log: *const fn (?*anyopaque, u32, [*]const u8, u64) callconv(.c) void,
    wake: *const fn (?*anyopaque) callconv(.c) void,

    pub const doc = "The table that the host gives to create. It is valid until destroy returns, or until a " ++
        "failed create returns. Use alloc, free and log only during create or a call, on the thread of that call; " ++
        "the host drops log entries of destroy. Use wake from any thread.";
    pub const field_doc = .{
        .abi_version = "The ABI version of the host.",
        .struct_size = "The size of this table in bytes.",
        .context = "The first argument of each function of this table.",
        .alloc = "Gives size bytes for a response, or null. The host releases the response after the call.",
        .free = "Releases bytes of alloc that the plugin does not give as a response.",
        .log = "Writes a log entry: the level, then the UTF-8 text and its length.",
        .wake = "Asks for a tick, from any thread. Requests before the tick give one tick.",
    };
};

/// One call of the contract: the state of `create`, the request bytes and their length, and
/// the response. It returns the status. The request bytes are valid only during the call. The
/// response data comes from `Host.alloc`, and it belongs to the host after the call.
pub const Call = *const fn (?*anyopaque, [*]const u8, u64, *Buffer) callconv(.c) u32;

/// The table that the entry function of a plugin returns. The host refuses a table with
/// another ABI version, a smaller size or a missing function, before it calls a function.
pub const Service = extern struct {
    abi_version: u32,
    struct_size: u32,
    create: ?*const fn (*const Host, *?*anyopaque) callconv(.c) u32,
    describe: ?Call,
    start: ?Call,
    handle: ?Call,
    tick: ?Call,
    stop: ?Call,
    destroy: ?*const fn (?*anyopaque) callconv(.c) void,

    pub const doc = "The table that the entry function of a plugin returns. The host refuses a table " ++
        "with another ABI version, a smaller size or a missing function, before it calls a function.";
    pub const field_doc = .{
        .abi_version = "The ABI version of the plugin: MOONLANDER_ABI_VERSION.",
        .struct_size = "The size of this table in bytes: sizeof(moonlander_service).",
        .create = "Makes the state of one instance and writes it to the second argument. " ++
            "It returns 0, or another value when it fails. A failed create ends each thread that it started, " ++
            "because the host table is not valid after it returns, and the host does not call destroy.",
        .describe = "The operation describe.",
        .start = "The operation start.",
        .handle = "The operation handle.",
        .tick = "The operation tick.",
        .stop = "The operation stop.",
        .destroy = "Releases the state of create. The plugin ends its threads before it returns.",
    };
};

/// The entry function of a plugin. Each plugin selects its own name, so that one program can
/// link more than one plugin.
pub const Entry = *const fn () callconv(.c) *const Service;

/// The header of a frame of a worker process (WRK-2). The body follows it. All integers are
/// little-endian.
pub const FrameHeader = extern struct {
    mark: u32,
    version: u16,
    kind: u16,
    code: u32,
    length: u32,

    pub const doc = "The header of a frame of a worker process. The body of length bytes follows it. " ++
        "All integers are little-endian.";
    pub const field_doc = .{
        .mark = "MOONLANDER_FRAME_MARK.",
        .version = "MOONLANDER_FRAME_VERSION.",
        .kind = "One of the MOONLANDER_FRAME_KIND values.",
        .code = "The operation of a call, the status of a reply or the level of a log entry; 0 for a wake.",
        .length = "The length of the body in bytes.",
    };
};

/// The mark at the start of each frame: the bytes "MLWF".
pub const frame_mark: u32 = 0x46574C4D;

/// The version of the frame format.
pub const frame_version: u16 = 1;

/// The kind of a frame.
pub const FrameKind = enum(u16) {
    call = 1,
    reply = 2,
    log = 3,
    wake = 4,
};

test "layout of the tables on a 64-bit target" {
    const std = @import("std");
    try std.testing.expectEqual(16, @sizeOf(Buffer));
    try std.testing.expectEqual(48, @sizeOf(Host));
    try std.testing.expectEqual(64, @sizeOf(Service));
    try std.testing.expectEqual(16, @sizeOf(FrameHeader));
    try std.testing.expectEqual(8, @offsetOf(Service, "create"));
    try std.testing.expectEqual(56, @offsetOf(Service, "destroy"));
    try std.testing.expectEqual(40, @offsetOf(Host, "wake"));
}
