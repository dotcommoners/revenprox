const std = @import("std");
const distributed_state = @import("distributed_state.zig");
const ConfigManager = @import("config.zig").ConfigManager;

test "distributed state basic functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize distributed state
    var state = try distributed_state.DistributedState.init(allocator, config_manager);
    defer state.deinit();

    // Test basic initialization
    try std.testing.expect(state.running == false);
}

test "distributed state init and deinit" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize distributed state
    var state = try distributed_state.DistributedState.init(allocator, config_manager);
    defer state.deinit();

    // Test that initialization worked
    try std.testing.expect(state.local_subscriptions.count() == 0);
    try std.testing.expect(state.subscription_events.items.len == 0);
    try std.testing.expect(state.peer_states.count() == 0);
}