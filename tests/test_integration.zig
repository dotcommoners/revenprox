const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const ConnectionPool = app.ConnectionPool;
const DistributedState = app.DistributedState;
const HTTPServer = app.HTTPServer;
const JWTVerifier = app.JWTVerifier;

// Test full server lifecycle
test "Integration - server lifecycle" {
    const allocator = std.testing.allocator;

    // Initialize config
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    // Initialize connection pool
    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    // Start connection pool
    try connection_pool.start();

    // Verify running state
    try std.testing.expect(connection_pool.running == true);

    // Stop connection pool
    try connection_pool.stop();

    // Verify stopped state
    try std.testing.expect(connection_pool.running == false);
}

// Test connection lifecycle
test "Integration - connection lifecycle" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();
    defer connection_pool.stop() catch {};

    // Create connection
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
        .state = .connecting,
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

    // Add connection
    const conn_id = try app.addConnection(&connection_pool, connection);
    try std.testing.expect(conn_id > 0);

    // Get connection
    const retrieved = connection_pool.getConnection(conn_id);
    try std.testing.expect(retrieved != null);
    try std.testing.expectEqual(conn_id, retrieved.?.id);

    // Subscribe to topic
    try connection_pool.subscribeToTopic(conn_id, topic_uuid);
    try std.testing.expectEqual(@as(usize, 1), connection_pool.getSubscriberCountForTopic(topic_uuid));

    // Unsubscribe
    try connection_pool.unsubscribeFromTopic(conn_id, topic_uuid);
    try std.testing.expectEqual(@as(usize, 0), connection_pool.getSubscriberCountForTopic(topic_uuid));

    // Remove connection
    try connection_pool.removeConnection(conn_id);
    try std.testing.expect(connection_pool.getConnection(conn_id) == null);
}

// Test distributed state integration
test "Integration - distributed state with connection pool" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    // Initialize both systems
    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    var distributed_state = DistributedState.init(allocator, config_manager);
    defer distributed_state.deinit();

    // Start both
    try connection_pool.start();
    defer connection_pool.stop() catch {};

    try distributed_state.start();
    defer distributed_state.stop() catch {};

    // Add connection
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

    const conn_id = try app.addConnection(&connection_pool, connection);

    // Subscribe in connection pool
    try connection_pool.subscribeToTopic(conn_id, topic_uuid);

    // Subscribe in distributed state
    try distributed_state.subscribe(topic_uuid);

    // Verify both have the subscription
    try std.testing.expect(connection_pool.getSubscriberCountForTopic(topic_uuid) > 0);
    try std.testing.expect(distributed_state.hasLocalSubscribers(topic_uuid));

    // Cleanup
    try connection_pool.removeConnection(conn_id);
    try distributed_state.unsubscribe(topic_uuid);
}

// Test multiple connections on same topic
test "Integration - multiple connections same topic" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();
    defer connection_pool.stop() catch {};

    // Shared topic
    var topic_uuid: [16]u8 = undefined;
    std.crypto.random.bytes(&topic_uuid);

    // Add multiple connections
    var conn_ids: [5]u64 = undefined;
    for (&conn_ids) |*conn_id| {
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

        conn_id.* = try app.addConnection(&connection_pool, connection);
        try connection_pool.subscribeToTopic(conn_id.*, topic_uuid);
    }

    // All should be subscribed
    try std.testing.expectEqual(@as(usize, 5), connection_pool.getSubscriberCountForTopic(topic_uuid));

    // Remove one
    try connection_pool.removeConnection(conn_ids[0]);
    try std.testing.expectEqual(@as(usize, 4), connection_pool.getSubscriberCountForTopic(topic_uuid));

    // Cleanup rest
    for (conn_ids[1..]) |conn_id| {
        try connection_pool.removeConnection(conn_id);
    }

    try std.testing.expectEqual(@as(usize, 0), connection_pool.getSubscriberCountForTopic(topic_uuid));
}

// Test broadcast to topic
test "Integration - broadcast to topic" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();
    defer connection_pool.stop() catch {};

    // Create topic
    var topic_uuid: [16]u8 = undefined;
    std.crypto.random.bytes(&topic_uuid);

    // Add connection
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

    const conn_id = try app.addConnection(&connection_pool, connection);
    try connection_pool.subscribeToTopic(conn_id, topic_uuid);

    // Create event
    const event = app.SSEEvent{
        .id = "test-event-1",
        .event_type = "message",
        .data = "Test broadcast message",
        .timestamp = std.time.timestamp(),
    };

    // Broadcast
    try connection_pool.broadcastToTopic(topic_uuid, event);

    // Verify metrics updated
    const metrics = connection_pool.getMetrics();
    try std.testing.expect(metrics.messages_sent > 0);

    // Cleanup
    try connection_pool.removeConnection(conn_id);
}

// Test graceful shutdown
test "Integration - graceful shutdown" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    // Start
    try connection_pool.start();

    // Add connections
    var i: usize = 0;
    while (i < 10) : (i += 1) {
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

        _ = app.addConnection(&connection_pool, connection) catch {};
    }

    try std.testing.expect(connection_pool.getActiveConnectionCount() > 0);

    // Graceful stop (should handle all connections)
    try connection_pool.stop();

    try std.testing.expect(connection_pool.running == false);
}

// Test JWT verifier integration
test "Integration - JWT verifier" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var verifier = JWTVerifier.init(allocator, config_manager);
    defer verifier.deinit();

    // Circuit breaker should start closed
    try std.testing.expectEqual(app.CircuitBreakerState.closed, verifier.getCircuitBreakerState());

    // Rate limiter should have tokens
    try std.testing.expect(verifier.rate_limit_tokens > 0);
}

// Test metrics collection
test "Integration - metrics collection" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();
    defer connection_pool.stop() catch {};

    // Initial metrics
    var metrics = connection_pool.getMetrics();
    try std.testing.expectEqual(@as(usize, 0), metrics.active_connections);
    try std.testing.expectEqual(@as(usize, 0), metrics.total_connections);

    // Add connection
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

    const conn_id = try app.addConnection(&connection_pool, connection);

    // Check metrics updated
    metrics = connection_pool.getMetrics();
    try std.testing.expectEqual(@as(usize, 1), metrics.active_connections);
    try std.testing.expectEqual(@as(usize, 1), metrics.total_connections);

    // Remove connection
    try connection_pool.removeConnection(conn_id);

    metrics = connection_pool.getMetrics();
    try std.testing.expectEqual(@as(usize, 0), metrics.active_connections);
    try std.testing.expectEqual(@as(usize, 1), metrics.total_connections); // Total stays
}
