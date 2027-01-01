const std = @import("std");
const ConfigManager = @import("config.zig").ConfigManager;
const HTTPServer = @import("http_server.zig").HTTPServer;
const ConnectionPool = @import("connection_pool.zig").ConnectionPool;
const PoolSSEEvent = @import("connection_pool.zig").SSEEvent;
const JWTVerifier = @import("jwt_verifier.zig").JWTVerifier;
const TopicRouter = @import("topic_router.zig").TopicRouter;
const MetricsCollector = @import("metrics.zig").MetricsCollector;
const NNGWrapper = @import("nng_wrapper.zig").NNGWrapper;
const DistributedState = @import("distributed_state.zig").DistributedState;

const usage = "Usage: sse-proxy [--config PATH] [--help]\n";

const Args = struct {
    config_path: []const u8,
    help: bool,
};

fn parseArgs(args: []const []const u8) !Args {
    var config_path: ?[]const u8 = null;
    var help = false;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const arg = args[i];
        if (std.mem.eql(u8, arg, "--help")) {
            help = true;
        } else if (std.mem.eql(u8, arg, "--config")) {
            i += 1;
            if (config_path != null or i == args.len) return error.InvalidArguments;
            const path = args[i];
            if (path.len == 0 or path[0] == '-') return error.InvalidArguments;
            config_path = path;
        } else {
            return error.InvalidArguments;
        }
    }

    return .{ .config_path = config_path orelse "config/proxy.toml", .help = help };
}

// Main application entry point
pub fn main() !u8 {
    // Initialize allocator
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    const argv = try std.process.argsAlloc(allocator);
    defer std.process.argsFree(allocator, argv);
    const args = parseArgs(argv[1..]) catch {
        try std.fs.File.stderr().writeAll(usage);
        return 2;
    };
    if (args.help) {
        try std.fs.File.stdout().writeAll(usage);
        return 0;
    }

    // Initialize configuration manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile(args.config_path);
    
    // Validate configuration
    try config_manager.validate();
    
    // Print a message to verify our configuration system works
    std.debug.print("SSE Proxy System - Configuration loaded successfully\n", .{});
    std.debug.print("Log level: {s}\n", .{@tagName(config_manager.config.log_level)});
    std.debug.print("HTTP bind address: {s}\n", .{config_manager.config.http.bind_address});
    
    // Initialize metrics collector
    var metrics = MetricsCollector.init(allocator, config_manager);
    defer metrics.deinit();
    try metrics.start();

    // Initialize connection pool
    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    // Start connection pool so it can accept connections
    try connection_pool.start();
    
    // Initialize JWT verifier
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();
    
    // Initialize topic router
    var topic_router = TopicRouter.init(allocator, config_manager);
    // No need to deinit TopicRouter as it doesn't allocate any memory that needs cleanup
    
    // Wire connection pool to topic router via callbacks
    const Ctx = struct {
        router: *TopicRouter,
    };
    var ctx = Ctx{ .router = &topic_router };
    const on_sub: *const fn(*anyopaque, [16]u8) anyerror!void = struct {
        fn f(pctx: *anyopaque, topic: [16]u8) !void {
            const c: *Ctx = @ptrCast(@alignCast(pctx));
            try c.router.subscribeToTopic(0, topic);
        }
    }.f;
    const on_unsub: *const fn(*anyopaque, [16]u8) anyerror!void = struct {
        fn f(pctx: *anyopaque, topic: [16]u8) !void {
            const c: *Ctx = @ptrCast(@alignCast(pctx));
            try c.router.unsubscribeFromTopic(0, topic);
        }
    }.f;
    const on_bcast: *const fn(*anyopaque, [16]u8, PoolSSEEvent) anyerror!void = struct {
        fn f(pctx: *anyopaque, topic: [16]u8, event: PoolSSEEvent) !void {
            const c: *Ctx = @ptrCast(@alignCast(pctx));
            // Convert event to router SSEEvent
            const r_event = @import("topic_router.zig").SSEEvent{
                .id = event.id,
                .event_type = event.event_type,
                .data = event.data,
                .timestamp = event.timestamp,
            };
            try c.router.broadcastToTopic(topic, r_event);
        }
    }.f;
    connection_pool.setRouterCallbacks(@ptrCast(&ctx), on_sub, on_unsub, on_bcast);

    // Router inbound -> pool broadcast
    const RCtx = struct { pool: *ConnectionPool };
    var rctx = RCtx{ .pool = &connection_pool };
    const inbound_cb: *const fn(*anyopaque, [16]u8, []const u8) anyerror!void = struct {
        fn f(p: *anyopaque, topic: [16]u8, payload: []const u8) !void {
            const c: *RCtx = @ptrCast(@alignCast(p));
            const ev = PoolSSEEvent{ .id = null, .event_type = null, .data = payload, .timestamp = std.time.timestamp() };
            try c.pool.broadcastToTopic(topic, ev);
        }
    }.f;
    topic_router.setInboundCallback(@ptrCast(&rctx), inbound_cb);

    // Initialize HTTP server
    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier, &metrics);
    
    // Start the topic router
    try topic_router.start();
    
    // Start the HTTP server
    try http_server.start();
    
    // Keep the server running for a short time to test
    std.posix.nanosleep(5, 0); // 5 seconds
    
    // Stop the HTTP server
    try http_server.stop();
    
    // Stop the topic router
    try topic_router.stop();

    // Stop the connection pool
    try connection_pool.stop();

    // Stop metrics
    try metrics.stop();
    
    // TODO: Initialize all other components
    // TODO: Start main event loop
    return 0;
}

test "parseArgs defaults to config/proxy.toml" {
    const args = try parseArgs(&.{});
    try std.testing.expectEqualStrings("config/proxy.toml", args.config_path);
    try std.testing.expect(!args.help);
}

test "parseArgs uses the supplied config path" {
    const args = try parseArgs(&.{ "--config", "x.toml" });
    try std.testing.expectEqualStrings("x.toml", args.config_path);
}

test "parseArgs recognizes help" {
    try std.testing.expect((try parseArgs(&.{"--help"})).help);
    try std.testing.expect((try parseArgs(&.{ "--config", "x.toml", "--help" })).help);
}

test "parseArgs rejects missing paths and invalid arguments" {
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{"--config"}));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "--config", "" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "--config", "--help" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "--config", "-x" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{"--unknown"}));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{"x.toml"}));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "--config", "x.toml", "--unknown" }));
    try std.testing.expectError(error.InvalidArguments, parseArgs(&.{ "--config", "x.toml", "--config", "y.toml" }));
}

// Simple test to verify our testing framework works
test "basic functionality" {
    try std.testing.expect(true);
}

// Test for configuration manager
test "config manager initialization" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    try std.testing.expect(config_manager.config.log_level == .info);
    try std.testing.expect(std.mem.eql(u8, config_manager.config.http.bind_address, "0.0.0.0:8080"));
}
