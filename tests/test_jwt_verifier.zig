const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const JWTVerifier = app.JWTVerifier;

test "JWTVerifier - initialize and deinitialize" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    // Test that the verifier was initialized correctly
    try std.testing.expect(jwt_verifier.circuit_breaker_state == .closed);
    try std.testing.expect(jwt_verifier.rate_limit_tokens == config_manager.config.jwt_verifier.rate_limit_per_sec);
}

test "JWTVerifier - verify valid token" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load configuration
    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var jwt_verifier = JWTVerifier.init(allocator, config_manager);
    defer jwt_verifier.deinit();

    // Test verification with a mock JWT
    var topic: [16]u8 = undefined;
    std.crypto.random.bytes(&topic);
    
    const result = try jwt_verifier.verify("mock.jwt.token", topic);
    
    // Since we're using a mock implementation, we expect it to be valid
    try std.testing.expect(result.valid);
    try std.testing.expect(result.user_id != null);
    try std.testing.expect(result.expires_at != null);
}
