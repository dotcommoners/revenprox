const std = @import("std");
const connection_pool = @import("connection_pool.zig");

test "connection pool basic functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    
    var connection_pool_instance = connection_pool.ConnectionPool.init(allocator);
    defer connection_pool_instance.deinit();
    
    // Test that the pool is initialized correctly
    try std.testing.expect(connection_pool_instance.connections.count() == 0);
    try std.testing.expect(connection_pool_instance.topic_subscribers.count() == 0);
    try std.testing.expect(connection_pool_instance.metrics.active_connections == 0);
}

test "connection pool add and remove connection" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    
    var connection_pool_instance = connection_pool.ConnectionPool.init(allocator);
    defer connection_pool_instance.deinit();
    
    // Create a test connection
    const test_conn = connection_pool.Connection{
        .id = 1,
        .topic_uuid = [_]u8{0} ** 16,
        .jwt_hash = [_]u8{0} ** 32,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = .active,
    };
    
    // Add the connection
    const conn_id = try connection_pool_instance.addConnection(test_conn);
    try std.testing.expect(conn_id == 1);
    try std.testing.expect(connection_pool_instance.connections.count() == 1);
    try std.testing.expect(connection_pool_instance.metrics.active_connections == 1);
    
    // Remove the connection
    try connection_pool_instance.removeConnection(conn_id);
    try std.testing.expect(connection_pool_instance.connections.count() == 0);
    try std.testing.expect(connection_pool_instance.metrics.active_connections == 0);
}

test "connection pool subscribe to topic" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();
    
    var connection_pool_instance = connection_pool.ConnectionPool.init(allocator);
    defer connection_pool_instance.deinit();
    
    // Create a test connection
    const test_conn = connection_pool.Connection{
        .id = 1,
        .topic_uuid = [_]u8{0} ** 16,
        .jwt_hash = [_]u8{0} ** 32,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = .active,
    };
    
    // Add the connection
    _ = try connection_pool_instance.addConnection(test_conn);
    
    // Subscribe to a topic
    var topic: connection_pool.TopicId = [_]u8{0} ** 16;
    topic[0] = 1; // Make it a unique topic
    
    try connection_pool_instance.subscribeToTopic(1, topic);
    
    // Check that the subscription was added
    const subscribers = try connection_pool_instance.getSubscribersForTopic(topic);
    defer allocator.free(subscribers);
    try std.testing.expect(subscribers.len == 1);
    try std.testing.expect(subscribers[0] == 1);
}