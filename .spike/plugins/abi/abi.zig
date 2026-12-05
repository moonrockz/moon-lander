pub const abi_version: u32 = 1;
pub const Status = enum(u32) { success = 0, rejected = 1, failure = 2, _ };
pub const Buffer = extern struct { data: ?[*]u8, length: u64 };
pub const Host = extern struct {
    abi_version: u32,
    struct_size: u32,
    context: ?*anyopaque,
    alloc: *const fn (?*anyopaque, u64) callconv(.c) ?[*]u8,
    free: *const fn (?*anyopaque, ?[*]u8) callconv(.c) void,
    log: *const fn (?*anyopaque, u32, [*]const u8, u64) callconv(.c) void,
    wake: *const fn (?*anyopaque) callconv(.c) void,
};
pub const Call = *const fn (?*anyopaque, [*]const u8, u64, *Buffer) callconv(.c) u32;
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
};
