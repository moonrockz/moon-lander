//! The heartbeat service as a native plugin in Zig. It counts one beat at each tick, and the
//! event `heartbeat.count` gives the count as decimal text.

const std = @import("std");
const abi = @import("moonlander_plugin");

const Heartbeat = struct {
    host: *const abi.Host,
    interval: u32 = 0,
    count: u32 = 0,
};

/// Give `bytes` as the response, in memory of the host.
fn respond(host: *const abi.Host, response: *abi.Buffer, status: abi.Status, bytes: []const u8) u32 {
    response.* = .{ .data = null, .length = 0 };
    if (bytes.len > 0) {
        const data = host.alloc(host.context, bytes.len) orelse return @intFromEnum(abi.Status.failure);
        @memcpy(data[0..bytes.len], bytes);
        response.* = .{ .data = data, .length = bytes.len };
    }
    return @intFromEnum(status);
}

/// The next step "wake after the interval", then `reply`.
fn wakeAfter(self: *Heartbeat, response: *abi.Buffer, reply: []const u8) u32 {
    var bytes: [32]u8 = undefined;
    std.mem.writeInt(u32, bytes[0..4], 1, .little);
    std.mem.writeInt(u32, bytes[4..8], self.interval, .little);
    @memcpy(bytes[8..][0..reply.len], reply);
    return respond(self.host, response, .success, bytes[0 .. 8 + reply.len]);
}

fn create(host: *const abi.Host, state: *?*anyopaque) callconv(.c) u32 {
    const self = std.heap.smp_allocator.create(Heartbeat) catch return 1;
    self.* = .{ .host = host };
    state.* = self;
    return 0;
}

fn describe(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Heartbeat = @ptrCast(@alignCast(state));
    return respond(self.host, response, .success,
        \\{"contract":1,"name":"heartbeat","version":"0.1.0","events":["heartbeat.count"]}
    );
}

fn start(state: ?*anyopaque, request: [*]const u8, length: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Heartbeat = @ptrCast(@alignCast(state));
    const interval = if (length == 4) std.mem.readInt(u32, request[0..4], .little) else 0;
    if (interval == 0 or interval > std.math.maxInt(i32)) {
        return respond(self.host, response, .failure, "no interval");
    }
    self.interval = interval;
    return wakeAfter(self, response, "");
}

fn tick(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Heartbeat = @ptrCast(@alignCast(state));
    self.count += 1;
    return wakeAfter(self, response, "");
}

fn handle(state: ?*anyopaque, request: [*]const u8, length: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Heartbeat = @ptrCast(@alignCast(state));
    const bytes = request[0..length];
    const name_length = std.mem.readInt(u32, bytes[0..4], .little);
    const payload = bytes[4 + name_length ..];
    if (payload.len != 0) {
        const text = "bad payload";
        self.host.log(self.host.context, @intFromEnum(abi.LogLevel.warn), text, text.len);
        return respond(self.host, response, .rejected, text);
    }
    var digits: [16]u8 = undefined;
    return wakeAfter(self, response, std.fmt.bufPrint(&digits, "{d}", .{self.count}) catch unreachable);
}

fn stop(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Heartbeat = @ptrCast(@alignCast(state));
    var text: [64]u8 = undefined;
    const line = std.fmt.bufPrint(&text, "stopped after {d} beats", .{self.count}) catch unreachable;
    self.host.log(self.host.context, @intFromEnum(abi.LogLevel.info), line.ptr, line.len);
    return respond(self.host, response, .success, "");
}

fn destroy(state: ?*anyopaque) callconv(.c) void {
    const self: *Heartbeat = @ptrCast(@alignCast(state));
    std.heap.smp_allocator.destroy(self);
}

const service: abi.Service = .{
    .abi_version = abi.abi_version,
    .struct_size = @sizeOf(abi.Service),
    .create = create,
    .describe = describe,
    .start = start,
    .handle = handle,
    .tick = tick,
    .stop = stop,
    .destroy = destroy,
};

/// The entry function. The application declares it with the same name.
export fn zig_heartbeat() *const abi.Service {
    return &service;
}
