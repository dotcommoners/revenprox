const std = @import("std");
const topic_router = @import("topic_router.zig");
const ConfigManager = @import("config.zig").ConfigManager;

test "topic router basic functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize topic router
    var router = topic_router.TopicRouter.init(allocator, config_manager);
    defer router.deinit();

    // Test basic initialization
    try std.testing.expect(router.running == false);
}

test "topic router start and stop" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize topic router
    var router = topic_router.TopicRouter.init(allocator, config_manager);
    defer router.deinit();

    // Test start
    try router.start();
    try std.testing.expect(router.running == true);

    // Test stop
    try router.stop();
    try std.testing.expect(router.running == false);
}

test "topic router subscribe and unsubscribe" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize topic router
    var router = topic_router.TopicRouter.init(allocator, config_manager);
    defer router.deinit();

    // Start the router
    try router.start();

    // Test subscription to a topic
    var test_topic: [16]u8 = [_]u8{0} ** 16;
    test_topic[0] = 1; // Make it a unique topic

    try router.subscribeToTopic(test_topic);
    // Note: We can't easily test the subscription count without exposing internals

    // Test unsubscription from a topic
    try router.unsubscribeFromTopic(test_topic);
    // Note: We can't easily test the subscription removal without exposing internals

    // Stop the router
    try router.stop();
}