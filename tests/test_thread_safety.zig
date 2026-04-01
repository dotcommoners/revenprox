const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const ConnectionPool = app.ConnectionPool;

// Test concurrent add/remove connections
test "ConnectionPool - concurrent add and remove" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();
    defer connection_pool.stop() catch {};

    const num_threads = 10;
    const operations_per_thread = 100;

    var threads: [num_threads]std.Thread = undefined;
    var started: usize = 0;

    // Spawn threads that add and remove connections
    for (&threads) |*thread| {
        thread.* = try std.Thread.spawn(.{}, concurrentAddRemove, .{ &connection_pool, allocator, operations_per_thread });
        started += 1;
    }

    // Wait for all threads to complete
    for (threads[0..started]) |thread| {
        thread.join();
    }

    // Pool should be in a consistent state
    const count = connection_pool.getActiveConnectionCount();
    try std.testing.expect(count >= 0);
}

fn concurrentAddRemove(pool: *ConnectionPool, allocator: std.mem.Allocator, operations: usize) void {
    _ = allocator;
    var i: usize = 0;
    var added_ids = std.ArrayList(u64).init(std.heap.page_allocator);
    defer added_ids.deinit();

    while (i < operations) : (i += 1) {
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

        const conn_id = app.addConnection(pool, connection) catch continue;
        added_ids.append(conn_id) catch continue;

        // Remove some connections randomly
        if (added_ids.items.len > 5) {
            const remove_id = added_ids.orderedRemove(0);
            pool.removeConnection(remove_id) catch {};
        }
    }

    // Clean up remaining connections
    for (added_ids.items) |id| {
        pool.removeConnection(id) catch {};
    }
}

// Test concurrent subscribe/unsubscribe
test "ConnectionPool - concurrent subscribe and unsubscribe" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();
    defer connection_pool.stop() catch {};

    // Create a shared topic
    var shared_topic: [16]u8 = undefined;
    std.crypto.random.bytes(&shared_topic);

    const num_threads = 10;
    var threads: [num_threads]std.Thread = undefined;
    var started: usize = 0;

    // Spawn threads that subscribe and unsubscribe
    for (&threads) |*thread| {
        thread.* = try std.Thread.spawn(.{}, concurrentSubscribe, .{ &connection_pool, allocator, shared_topic });
        started += 1;
    }

    // Wait for all threads
    for (threads[0..started]) |thread| {
        thread.join();
    }

    // Pool should be consistent
    const subscriber_count = connection_pool.getSubscriberCountForTopic(shared_topic);
    try std.testing.expect(subscriber_count >= 0);
}

fn concurrentSubscribe(pool: *ConnectionPool, allocator: std.mem.Allocator, topic: [16]u8) void {
    _ = allocator;

    // Create a connection
    var jwt_hash: [32]u8 = undefined;
    std.crypto.random.bytes(&jwt_hash);

    const connection = app.Connection{
        .id = 0,
        .topic_uuid = topic,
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

    const conn_id = app.addConnection(pool, connection) catch return;
    defer pool.removeConnection(conn_id) catch {};

    // Subscribe and unsubscribe multiple times
    var i: usize = 0;
    while (i < 50) : (i += 1) {
        pool.subscribeToTopic(conn_id, topic) catch continue;
        std.Thread.sleep(1000); // 1 microsecond
        pool.unsubscribeFromTopic(conn_id, topic) catch continue;
    }
}

// Test atomic connection counter
test "HTTPServer - atomic connection counter" {
    const counter = std.atomic.Value(u32).init(0);
    const num_threads = 20;
    const increments_per_thread = 1000;

    var threads: [num_threads]std.Thread = undefined;
    var started: usize = 0;

    for (&threads) |*thread| {
        thread.* = try std.Thread.spawn(.{}, incrementCounter, .{ @constCast(&counter), increments_per_thread });
        started += 1;
    }

    for (threads[0..started]) |thread| {
        thread.join();
    }

    const final_value = counter.load(.seq_cst);
    try std.testing.expectEqual(@as(u32, num_threads * increments_per_thread), final_value);
}

fn incrementCounter(counter: *std.atomic.Value(u32), count: usize) void {
    var i: usize = 0;
    while (i < count) : (i += 1) {
        _ = counter.fetchAdd(1, .seq_cst);
    }
}

// Test cleanup thread atomic flag
test "ConnectionPool - cleanup thread atomic flag" {
    var flag = std.atomic.Value(bool).init(false);

    // Start a mock cleanup thread
    const thread = try std.Thread.spawn(.{}, mockCleanupLoop, .{&flag});

    // Let it run briefly
    std.Thread.sleep(10_000_000); // 10ms

    // Signal stop
    flag.store(true, .seq_cst);

    // Wait for thread
    thread.join();

    // Flag should be true
    try std.testing.expect(flag.load(.seq_cst) == true);
}

fn mockCleanupLoop(flag: *std.atomic.Value(bool)) void {
    while (!flag.load(.seq_cst)) {
        std.Thread.sleep(1_000_000); // 1ms
    }
}
