const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const ConnectionPool = app.ConnectionPool;

test "ConnectionPool - initialize and deinitialize" {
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

    // Test that the pool was initialized correctly
    try std.testing.expect(connection_pool.getActiveConnectionCount() == 0);
    try std.testing.expect(connection_pool.next_connection_id == 1);
}

test "ConnectionPool - add and remove connections" {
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

    // Start the connection pool
    try connection_pool.start();

    // Create a mock connection
    var topic_uuid: [16]u8 = undefined;
    std.crypto.random.bytes(&topic_uuid);
    
    var jwt_hash: [32]u8 = undefined;
    std.crypto.random.bytes(&jwt_hash);

    const connection = app.Connection{
        .id = 0,
        .topic_uuid = topic_uuid,
        .jwt_hash = jwt_hash,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = .active,
        .user_agent = "test-agent",
        .remote_address = "127.0.0.1:12345",
        .messages_sent = 0,
        .bytes_sent = 0,
        .last_message_timestamp = std.time.timestamp(),
        .max_message_queue_size = 1000,
        .message_queue_size = 0,
        .connection_timeout_sec = 300,
        .keepalive_interval_sec = 30,
        .thread_pool_size = 0,
    };

    // Add the connection
    const conn_id = try app.addConnection(&connection_pool, connection);
    try std.testing.expect(conn_id == 1);
    try std.testing.expect(connection_pool.getActiveConnectionCount() == 1);

    // Remove the connection
    try connection_pool.removeConnection(conn_id);
    try std.testing.expect(connection_pool.getActiveConnectionCount() == 0);

    // Stop the connection pool
    try connection_pool.stop();
}

test "ConnectionPool - subscribe and unsubscribe from topics" {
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

    // Start the connection pool
    try connection_pool.start();

    // Create a mock connection
    var topic_uuid: [16]u8 = undefined;
    std.crypto.random.bytes(&topic_uuid);
    
    var jwt_hash: [32]u8 = undefined;
    std.crypto.random.bytes(&jwt_hash);

    const connection = app.Connection{
        .id = 0,
        .topic_uuid = topic_uuid,
        .jwt_hash = jwt_hash,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = .active,
        .user_agent = "test-agent",
        .remote_address = "127.0.0.1:12345",
        .messages_sent = 0,
        .bytes_sent = 0,
        .last_message_timestamp = std.time.timestamp(),
        .max_message_queue_size = 1000,
        .message_queue_size = 0,
        .connection_timeout_sec = 300,
        .keepalive_interval_sec = 30,
        .thread_pool_size = 0,
    };

    // Add the connection
    const conn_id = try app.addConnection(&connection_pool, connection);

    // Subscribe to the topic
    try connection_pool.subscribeToTopic(conn_id, topic_uuid);
    try std.testing.expect(connection_pool.getSubscriberCountForTopic(topic_uuid) == 1);

    // Unsubscribe from the topic
    try connection_pool.unsubscribeFromTopic(conn_id, topic_uuid);
    try std.testing.expect(connection_pool.getSubscriberCountForTopic(topic_uuid) == 0);

    // Remove the connection
    try connection_pool.removeConnection(conn_id);

    // Stop the connection pool
    try connection_pool.stop();
}
