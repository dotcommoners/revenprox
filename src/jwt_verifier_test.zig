const std = @import("std");
const jwt_verifier = @import("jwt_verifier.zig");
const ConfigManager = @import("config.zig").ConfigManager;

test "jwt verifier basic functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    
    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    
    // Initialize JWT verifier
    var verifier = jwt_verifier.JWTVerifier.init(allocator, config_manager);
    defer verifier.deinit();
    
    // Test basic initialization
    try std.testing.expect(verifier.circuit_breaker_state == jwt_verifier.CircuitBreakerState.closed);
    try std.testing.expect(verifier.rate_limit_tokens == config_manager.config.jwt_verifier.rate_limit_per_sec);
}

test "jwt verifier circuit breaker" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    
    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();
    
    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");
    
    // Initialize JWT verifier
    var verifier = jwt_verifier.JWTVerifier.init(allocator, config_manager);
    defer verifier.deinit();
    
    // Test initial circuit breaker state
    try std.testing.expect(verifier.getCircuitBreakerState() == jwt_verifier.CircuitBreakerState.closed);
}