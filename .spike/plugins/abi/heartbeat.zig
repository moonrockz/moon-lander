const std = @import("std");
const abi = @import("abi.zig");

const Heartbeat = struct { host: *const abi.Host, interval: u32 = 0, count: u32 = 0 };

fn self(p: ?*anyopaque) *Heartbeat {
    return @ptrCast(@alignCast(p.?));
}

fn create(host: *const abi.Host, out: *?*anyopaque) callconv(.c) u32 {
    if (host.abi_version != abi.abi_version) return 2;
    const raw = host.alloc(host.context, @sizeOf(Heartbeat)) orelse return 2;
    const h: *Heartbeat = @ptrCast(@alignCast(raw));
    h.* = .{ .host = host };
    out.* = h;
    return 0;
}

fn destroy(p: ?*anyopaque) callconv(.c) void {
    const h = self(p);
    const host = h.host;
    host.free(host.context, @ptrCast(h));
}

fn reply(h: *Heartbeat, out: *abi.Buffer, status: u32, parts: []const []const u8) u32 {
    var n: usize = 0;
    for (parts) |p| n += p.len;
    const d = h.host.alloc(h.host.context, n) orelse return 2;
    var at: usize = 0;
    for (parts) |p| {
        @memcpy(d[at..][0..p.len], p);
        at += p.len;
    }
    out.* = .{ .data = d, .length = n };
    return status;
}

fn step(h: *Heartbeat, out: *abi.Buffer, payload: []const u8) u32 {
    var b: [8]u8 = undefined;
    std.mem.writeInt(u32, b[0..4], 1, .little);
    std.mem.writeInt(u32, b[4..8], h.interval, .little);
    return reply(h, out, 0, &.{ &b, payload });
}

fn describe(p: ?*anyopaque, _: [*]const u8, _: u64, out: *abi.Buffer) callconv(.c) u32 {
    return reply(self(p), out, 0, &.{"{\"contract\":1,\"name\":\"heartbeat\",\"version\":\"0.1.0\",\"events\":[\"heartbeat.count\"]}"});
}

fn start(p: ?*anyopaque, req: [*]const u8, len: u64, out: *abi.Buffer) callconv(.c) u32 {
    const h = self(p);
    if (len != 4) return reply(h, out, 2, &.{"no interval"});
    h.interval = std.mem.readInt(u32, req[0..4], .little);
    const m = "started";
    h.host.log(h.host.context, 2, m, m.len);
    return step(h, out, "");
}

fn tick(p: ?*anyopaque, _: [*]const u8, _: u64, out: *abi.Buffer) callconv(.c) u32 {
    const h = self(p);
    h.count += 1;
    return step(h, out, "");
}

fn waker(host: *const abi.Host) void {
    host.wake(host.context);
}

fn handle(p: ?*anyopaque, req: [*]const u8, len: u64, out: *abi.Buffer) callconv(.c) u32 {
    const h = self(p);
    const n = std.mem.readInt(u32, req[0..4], .little);
    const name = req[4..@intCast(len)][0..n];
    if (std.mem.eql(u8, name, "heartbeat.count")) {
        var b: [16]u8 = undefined;
        return step(h, out, std.fmt.bufPrint(&b, "{d}", .{h.count}) catch unreachable);
    }
    if (std.mem.eql(u8, name, "heartbeat.wake")) {
        const t = std.Thread.spawn(.{}, waker, .{h.host}) catch return reply(h, out, 2, &.{"no thread"});
        t.join();
        return step(h, out, "");
    }
    if (std.mem.eql(u8, name, "heartbeat.spin")) {
        var x: u32 = 0;
        const v: *volatile u32 = &x;
        while (true) v.* += 0;
    }
    if (std.mem.eql(u8, name, "heartbeat.crash")) @panic("crash");
    return reply(h, out, 1, &.{"bad event"});
}

fn stop(p: ?*anyopaque, _: [*]const u8, _: u64, out: *abi.Buffer) callconv(.c) u32 {
    _ = p;
    out.* = .{ .data = null, .length = 0 };
    return 0;
}

const table: abi.Service = .{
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

export fn heartbeat_plugin() callconv(.c) *const abi.Service {
    return &table;
}
