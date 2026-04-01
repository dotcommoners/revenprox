const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const ConnectionPool = app.ConnectionPool;
const JWTVerifier = app.JWTVerifier;
const HTTPServer = app.HTTPServer;
const Metrics = app.Metrics;

test "HTTPServer - initialize and start" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.toml");
    // Override bind address to ephemeral port for tests
    config_manager.config.http.bind_address = try allocator.dupe(u8, "127.0.0.1:0");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var metrics = Metrics.MetricsCollector.init(allocator, config_manager);
    defer metrics.deinit();
    try metrics.start();

    const http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier, &metrics);

    // Test that the server was initialized correctly
    try std.testing.expect(!http_server.running);
    try std.testing.expect(http_server.server == null);
}

test "HTTPServer - start and stop" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.toml");
    config_manager.config.http.bind_address = try allocator.dupe(u8, "127.0.0.1:0");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var metrics = Metrics.MetricsCollector.init(allocator, config_manager);
    defer metrics.deinit();
    try metrics.start();
    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier, &metrics);

    // Start the server
    try http_server.start();
    try std.testing.expect(http_server.running);

    // Stop the server
    try http_server.stop();
    try std.testing.expect(!http_server.running);
}

test "HTTPServer - double start should fail" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.toml");
    config_manager.config.http.bind_address = try allocator.dupe(u8, "127.0.0.1:0");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var metrics = Metrics.MetricsCollector.init(allocator, config_manager);
    defer metrics.deinit();
    try metrics.start();
    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier, &metrics);

    // Start the server
    try http_server.start();

    // Try to start again - should fail
    try std.testing.expectError(error.AlreadyRunning, http_server.start());

    // Stop the server
    try http_server.stop();
}

test "HTTPServer - stop when not running should fail" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var metrics2 = Metrics.MetricsCollector.init(allocator, config_manager);
    defer metrics2.deinit();
    try metrics2.start();
    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier, &metrics2);

    // Try to stop when not running - should fail
    try std.testing.expectError(error.NotRunning, http_server.stop());
}
