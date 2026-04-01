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

test "JWTVerifier - circuit breaker state" {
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

    // Test circuit breaker starts closed
    try std.testing.expect(jwt_verifier.getCircuitBreakerState() == .closed);

    // Test rate limit tokens are initialized
    try std.testing.expect(jwt_verifier.rate_limit_tokens > 0);
}

test "JWTVerifier - cache invalidation" {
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

    // Test cache invalidation (should not crash on non-existent key)
    var hash: [32]u8 = undefined;
    std.crypto.random.bytes(&hash);
    jwt_verifier.invalidateCache(hash);

    // Verify cache is still functional
    try std.testing.expect(jwt_verifier.cache.count() == 0);
}
