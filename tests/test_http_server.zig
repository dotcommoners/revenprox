const std = @import("std");
const ConfigManager = @import("../src/config.zig").ConfigManager;
const ConnectionPool = @import("../src/connection_pool.zig").ConnectionPool;
const JWTVerifier = @import("../src/jwt_verifier.zig").JWTVerifier;
const HTTPServer = @import("../src/http_server.zig").HTTPServer;

test "HTTPServer - initialize and start" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier);

    // Test that the server was initialized correctly
    try std.testing.expect(!http_server.running);
    try std.testing.expect(http_server.server == null);
}

test "HTTPServer - start and stop" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier);

    // Start the server
    try http_server.start();
    try std.testing.expect(http_server.running);

    // Stop the server
    try http_server.stop();
    try std.testing.expect(!http_server.running);
}

test "HTTPServer - double start should fail" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier);

    // Start the server
    try http_server.start();

    // Try to start again - should fail
    try std.testing.expectError(error.AlreadyRunning, http_server.start());

    // Stop the server
    try http_server.stop();
}

test "HTTPServer - stop when not running should fail" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();
    
    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    var http_server = HTTPServer.init(allocator, config_manager, &connection_pool, &jwt_verifier);

    // Try to stop when not running - should fail
    try std.testing.expectError(error.NotRunning, http_server.stop());
}