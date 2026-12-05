//! A native plugin with a thread. Its start starts a thread that asks for a tick, and each tick
//! adds one to the count of the event `pulse.count`. The thread ends before destroy returns.

const std = @import("std");
const abi = @import("moonlander_plugin");

const Pulse = struct {
    host: *const abi.Host,
    thread: ?std.Thread = null,
    ticks: u32 = 0,
};

fn respond(host: *const abi.Host, response: *abi.Buffer, bytes: []const u8) u32 {
    response.* = .{ .data = null, .length = 0 };
    if (bytes.len > 0) {
        const data = host.alloc(host.context, bytes.len) orelse return @intFromEnum(abi.Status.failure);
        @memcpy(data[0..bytes.len], bytes);
        response.* = .{ .data = data, .length = bytes.len };
    }
    return @intFromEnum(abi.Status.success);
}

/// The next step "idle", then `reply`.
fn idle(self: *Pulse, response: *abi.Buffer, reply: []const u8) u32 {
    var bytes: [24]u8 = @splat(0);
    @memcpy(bytes[8..][0..reply.len], reply);
    return respond(self.host, response, bytes[0 .. 8 + reply.len]);
}

/// The thread: `wake` is the one host function that any thread can call.
fn askForTick(host: *const abi.Host) void {
    host.wake(host.context);
}

fn create(host: *const abi.Host, state: *?*anyopaque) callconv(.c) u32 {
    const self = std.heap.smp_allocator.create(Pulse) catch return 1;
    self.* = .{ .host = host };
    state.* = self;
    return 0;
}

fn describe(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Pulse = @ptrCast(@alignCast(state));
    return respond(self.host, response,
        \\{"contract":1,"name":"pulse","version":"0.1.0","events":["pulse.count"]}
    );
}

fn start(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Pulse = @ptrCast(@alignCast(state));
    self.thread = std.Thread.spawn(.{}, askForTick, .{self.host}) catch null;
    return idle(self, response, "");
}

fn tick(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Pulse = @ptrCast(@alignCast(state));
    self.ticks += 1;
    return idle(self, response, "");
}

fn handle(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Pulse = @ptrCast(@alignCast(state));
    var digits: [16]u8 = undefined;
    return idle(self, response, std.fmt.bufPrint(&digits, "{d}", .{self.ticks}) catch unreachable);
}

fn stop(state: ?*anyopaque, _: [*]const u8, _: u64, response: *abi.Buffer) callconv(.c) u32 {
    const self: *Pulse = @ptrCast(@alignCast(state));
    return respond(self.host, response, "");
}

fn destroy(state: ?*anyopaque) callconv(.c) void {
    const self: *Pulse = @ptrCast(@alignCast(state));
    if (self.thread) |thread| thread.join();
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

export fn zig_pulse() *const abi.Service {
    return &service;
}
