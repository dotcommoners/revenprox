const std = @import("std");
const ConfigManager = @import("config.zig").ConfigManager;
const HTTPServer = @import("http_server.zig").HTTPServer;
const ConnectionPool = @import("connection_pool.zig").ConnectionPool;
const JWTVerifier = @import("jwt_verifier.zig").JWTVerifier;
const TopicRouter = @import("topic_router.zig").TopicRouter;
const DistributedState = @import("distributed_state.zig").DistributedState;
const MetricsCollector = @import("metrics.zig").MetricsCollector;

// Main application entry point
pub fn main() anyerror!void {
    // Initialize allocator
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize configuration manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    
    // Validate configuration
    try config_manager.validate();
    
    // Print a message to verify our configuration system works
    std.debug.print("SSE Proxy System - Configuration loaded successfully\n", .{});
    std.debug.print("Log level: {s}\n", .{@tagName(config_manager.config.log_level)});
    std.debug.print("HTTP bind address: {s}\n", .{config_manager.config.http.bind_address});
    
    // Initialize connection pool
    var connection_pool = ConnectionPool.init(allocator);
    defer connection_pool.deinit();
    
    // Initialize JWT verifier
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();
    
    // Initialize topic router
    var topic_router = TopicRouter.init(allocator, config_manager);
    defer topic_router.deinit();
    
    // Initialize distributed state manager
    var distributed_state = DistributedState.init(allocator, config_manager);
    defer distributed_state.deinit();
    
    // Initialize metrics collector
    var metrics_collector = MetricsCollector.init(allocator, config_manager);
    defer metrics_collector.deinit();
    
    // Initialize HTTP server
    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool);
    
    // Start the metrics collector
    try metrics_collector.start();
    
    // Start the distributed state manager
    try distributed_state.start();
    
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
    
    // Stop the distributed state manager
    try distributed_state.stop();
    
    // Stop the metrics collector
    try metrics_collector.stop();
    
    // TODO: Initialize all other components
    // TODO: Start main event loop
}

// Simple test to verify our testing framework works
test "basic functionality" {
    try std.testing.expect(true);
}

// Test for configuration manager
test "config manager initialization" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    try config_manager.loadFromFile("config/proxy.yaml");
    try config_manager.validate();
    
    try std.testing.expect(config_manager.config.log_level == .info);
    try std.testing.expect(std.mem.eql(u8, config_manager.config.http.bind_address, "0.0.0.0:8080"));
}