//! By convention, root.zig is the root source file when making a library.
const std = @import("std");
pub const ConfigManager = @import("config.zig").ConfigManager;
pub const ConnectionPool = @import("connection_pool.zig").ConnectionPool;
pub const HTTPServer = @import("http_server.zig").HTTPServer;
pub const JWTVerifier = @import("jwt_verifier.zig").JWTVerifier;
pub const Metrics = @import("metrics.zig");
pub const TopicRouter = @import("topic_router.zig").TopicRouter;
pub const Connection = @import("connection_pool.zig").Connection;
pub const SSEEvent = @import("connection_pool.zig").SSEEvent;
pub const addConnection = @import("connection_pool.zig").addConnection;
pub const removeConnection = @import("connection_pool.zig").removeConnection;
pub const subscribeToTopic = @import("connection_pool.zig").subscribeToTopic;

pub fn bufferedPrint() !void {
    // Stdout is for the actual output of your application, for example if you
    // are implementing gzip, then only the compressed bytes should be sent to
    // stdout, not any debugging messages.
    var stdout_buffer: [1024]u8 = undefined;
    var stdout_writer = std.fs.File.stdout().writer(&stdout_buffer);
    const stdout = &stdout_writer.interface;

    try stdout.print("Run `zig build test` to run the tests.\n", .{});

    try stdout.flush(); // Don't forget to flush!
}

pub fn add(a: i32, b: i32) i32 {
    return a + b;
}

test "basic add functionality" {
    try std.testing.expect(add(3, 7) == 10);
}
