const std = @import("std");
const connection_manager = @import("connection_manager.zig");
const ConfigManager = @import("config.zig").ConfigManager;

test "connection manager basic functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize connection manager
    var manager = connection_manager.ConnectionPool.init(allocator, config_manager);
    defer manager.deinit();

    // Test basic initialization
    try std.testing.expect(manager.running == false);
}

test "connection manager start and stop" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize connection manager
    var manager = connection_manager.ConnectionPool.init(allocator, config_manager);
    defer manager.deinit();

    // Test start
    try manager.start();
    try std.testing.expect(manager.running == true);

    // Test stop
    try manager.stop();
    try std.testing.expect(manager.running == false);
}

test "connection manager add and remove connection" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize connection manager
    var manager = connection_manager.ConnectionPool.init(allocator, config_manager);
    defer manager.deinit();

    // Start the manager
    try manager.start();

    // Create a mock connection
    const test_conn = connection_manager.Connection{
        .id = 1,
        .topic_uuid = [_]u8{0} ** 16,
        .jwt_hash = [_]u8{0} ** 32,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = connection_manager.ConnectionState.connecting,
        .user_agent = try allocator.dupe(u8, "test-agent"),
        .remote_address = try allocator.dupe(u8, "127.0.0.1"),
        .messages_sent = 0,
        .bytes_sent = 0,
        .last_message_timestamp = std.time.timestamp(),
        .max_message_queue_size = 1000,
        .message_queue_size = 0,
        .connection_timeout_sec = 300,
        .keepalive_interval_sec = 30,
        .thread_pool_size = 4,
    };

    // Add the connection
    const conn_id = try manager.addConnection(test_conn);
    try std.testing.expect(conn_id == 1);
    try std.testing.expect(manager.getActiveConnectionCount() == 1);

    // Get the connection
    const conn = manager.getConnection(conn_id);
    try std.testing.expect(conn != null);
    try std.testing.expect(conn.?.id == 1);

    // Remove the connection
    try manager.removeConnection(conn_id);
    try std.testing.expect(manager.getActiveConnectionCount() == 0);

    // Stop the manager
    try manager.stop();
}

test "connection manager subscribe and unsubscribe to topic" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize connection manager
    var manager = connection_manager.ConnectionPool.init(allocator, config_manager);
    defer manager.deinit();

    // Start the manager
    try manager.start();

    // Create a mock connection
    const test_conn = connection_manager.Connection{
        .id = 1,
        .topic_uuid = [_]u8{0} ** 16,
        .jwt_hash = [_]u8{0} ** 32,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = connection_manager.ConnectionState.connecting,
        .user_agent = try allocator.dupe(u8, "test-agent"),
        .remote_address = try allocator.dupe(u8, "127.0.0.1"),
        .messages_sent = 0,
        .bytes_sent = 0,
        .last_message_timestamp = std.time.timestamp(),
        .max_message_queue_size = 1000,
        .message_queue_size = 0,
        .connection_timeout_sec = 300,
        .keepalive_interval_sec = 30,
        .thread_pool_size = 4,
    };

    // Add the connection
    const conn_id = try manager.addConnection(test_conn);

    // Subscribe to a topic
    var test_topic: [16]u8 = [_]u8{0} ** 16;
    test_topic[0] = 1; // Make it a unique topic

    try manager.subscribeToTopic(conn_id, test_topic);
    try std.testing.expect(manager.getSubscriberCountForTopic(test_topic) == 1);

    // Unsubscribe from the topic
    try manager.unsubscribeFromTopic(conn_id, test_topic);
    try std.testing.expect(manager.getSubscriberCountForTopic(test_topic) == 0);

    // Remove the connection
    try manager.removeConnection(conn_id);

    // Stop the manager
    try manager.stop();
}

test "connection manager broadcast to topic" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize connection manager
    var manager = connection_manager.ConnectionPool.init(allocator, config_manager);
    defer manager.deinit();

    // Start the manager
    try manager.start();

    // Create a mock connection
    const test_conn = connection_manager.Connection{
        .id = 1,
        .topic_uuid = [_]u8{0} ** 16,
        .jwt_hash = [_]u8{0} ** 32,
        .created_at = std.time.timestamp(),
        .last_activity = std.time.timestamp(),
        .state = connection_manager.ConnectionState.connecting,
        .user_agent = try allocator.dupe(u8, "test-agent"),
        .remote_address = try allocator.dupe(u8, "127.0.0.1"),
        .messages_sent = 0,
        .bytes_sent = 0,
        .last_message_timestamp = std.time.timestamp(),
        .max_message_queue_size = 1000,
        .message_queue_size = 0,
        .connection_timeout_sec = 300,
        .keepalive_interval_sec = 30,
        .thread_pool_size = 4,
    };

    // Add the connection
    const conn_id = try manager.addConnection(test_conn);

    // Subscribe to a topic
    var test_topic: [16]u8 = [_]u8{0} ** 16;
    test_topic[0] = 1; // Make it a unique topic

    try manager.subscribeToTopic(conn_id, test_topic);

    // Create a mock SSE event
    const test_event = connection_manager.SSEEvent{
        .id = null,
        .event_type = null,
        .data = try allocator.dupe(u8, "test data"),
        .timestamp = std.time.timestamp(),
    };

    // Broadcast the event to the topic
    try manager.broadcastToTopic(test_topic, test_event);

    // Remove the connection
    try manager.removeConnection(conn_id);

    // Stop the manager
    try manager.stop();
}

test "connection manager ring buffer functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize ring buffer
    var ring_buffer = try connection_manager.RingBuffer.init(allocator, 5);
    defer ring_buffer.deinit();

    // Test that the buffer is initially empty
    try std.testing.expect(ring_buffer.isEmpty());
    try std.testing.expect(!ring_buffer.isFull());
    try std.testing.expect(ring_buffer.size() == 0);

    // Create mock SSE events
    const event1 = connection_manager.SSEEvent{
        .id = null,
        .event_type = null,
        .data = try allocator.dupe(u8, "event1"),
        .timestamp = std.time.timestamp(),
    };

    const event2 = connection_manager.SSEEvent{
        .id = null,
        .event_type = null,
        .data = try allocator.dupe(u8, "event2"),
        .timestamp = std.time.timestamp(),
    };

    const event3 = connection_manager.SSEEvent{
        .id = null,
        .event_type = null,
        .data = try allocator.dupe(u8, "event3"),
        .timestamp = std.time.timestamp(),
    };

    // Enqueue events
    try ring_buffer.enqueue(event1);
    try std.testing.expect(!ring_buffer.isEmpty());
    try std.testing.expect(ring_buffer.size() == 1);

    try ring_buffer.enqueue(event2);
    try std.testing.expect(ring_buffer.size() == 2);

    try ring_buffer.enqueue(event3);
    try std.testing.expect(ring_buffer.size() == 3);

    // Dequeue events
    const dequeued_event1 = try ring_buffer.dequeue();
    try std.testing.expect(std.mem.eql(u8, dequeued_event1.data, "event1"));
    try std.testing.expect(ring_buffer.size() == 2);

    const dequeued_event2 = try ring_buffer.dequeue();
    try std.testing.expect(std.mem.eql(u8, dequeued_event2.data, "event2"));
    try std.testing.expect(ring_buffer.size() == 1);

    const dequeued_event3 = try ring_buffer.dequeue();
    try std.testing.expect(std.mem.eql(u8, dequeued_event3.data, "event3"));
    try std.testing.expect(ring_buffer.isEmpty());
    try std.testing.expect(ring_buffer.size() == 0);

    // Test buffer full condition
    try ring_buffer.enqueue(event1);
    try ring_buffer.enqueue(event2);
    try ring_buffer.enqueue(event3);
    try ring_buffer.enqueue(event1); // Reuse event1
    try ring_buffer.enqueue(event2); // Reuse event2

    try std.testing.expect(ring_buffer.isFull());
    try std.testing.expect(ring_buffer.size() == 5);

    // Trying to enqueue when full should fail
    try std.testing.expectError(error.BufferFull, ring_buffer.enqueue(event3));

    // Test buffer empty condition
    _ = try ring_buffer.dequeue();
    _ = try ring_buffer.dequeue();
    _ = try ring_buffer.dequeue();
    _ = try ring_buffer.dequeue();
    _ = try ring_buffer.dequeue();

    try std.testing.expect(ring_buffer.isEmpty());
    try std.testing.expect(ring_buffer.size() == 0);

    // Trying to dequeue when empty should fail
    try std.testing.expectError(error.BufferEmpty, ring_buffer.dequeue());
}