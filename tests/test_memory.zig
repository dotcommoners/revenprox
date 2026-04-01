const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const ConnectionPool = app.ConnectionPool;
const DistributedState = app.DistributedState;
const MerkleTree = app.MerkleTree;
const BloomFilter = app.BloomFilter;
const VectorClock = app.VectorClock;

// Test that ConnectionPool properly frees memory
test "ConnectionPool - memory cleanup" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in ConnectionPool!");
        }
    }
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var connection_pool = ConnectionPool.init(allocator, config_manager);
    defer connection_pool.deinit();

    try connection_pool.start();

    // Add and remove multiple connections
    var i: usize = 0;
    while (i < 100) : (i += 1) {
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
        try connection_pool.subscribeToTopic(conn_id, topic_uuid);
        try connection_pool.unsubscribeFromTopic(conn_id, topic_uuid);
        try connection_pool.removeConnection(conn_id);
    }

    try connection_pool.stop();
}

// Test that MerkleTree properly frees memory
test "MerkleTree - memory cleanup" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in MerkleTree!");
        }
    }
    const allocator = gpa.allocator();

    var tree = MerkleTree.init(allocator);
    defer tree.deinit();

    // Create subscriptions
    var subscriptions = std.AutoHashMap([16]u8, u32).init(allocator);
    defer subscriptions.deinit();

    var i: usize = 0;
    while (i < 50) : (i += 1) {
        var topic: [16]u8 = undefined;
        std.crypto.random.bytes(&topic);
        try subscriptions.put(topic, @intCast(i + 1));
    }

    // Build tree multiple times
    var j: usize = 0;
    while (j < 10) : (j += 1) {
        try tree.buildFromSubscriptions(&subscriptions);
    }
}

// Test that BloomFilter properly frees memory
test "BloomFilter - memory cleanup" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in BloomFilter!");
        }
    }
    const allocator = gpa.allocator();

    var bloom = BloomFilter.init(allocator, 1000, 0.01);
    defer bloom.deinit();

    // Add many items
    var i: usize = 0;
    while (i < 500) : (i += 1) {
        var item: [16]u8 = undefined;
        std.crypto.random.bytes(&item);
        bloom.add(&item);
    }

    // Check items
    var j: usize = 0;
    while (j < 500) : (j += 1) {
        var item: [16]u8 = undefined;
        std.crypto.random.bytes(&item);
        _ = bloom.mightContain(&item);
    }
}

// Test that VectorClock properly frees memory
test "VectorClock - memory cleanup" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in VectorClock!");
        }
    }
    const allocator = gpa.allocator();

    var clock1 = VectorClock.init(allocator);
    defer clock1.deinit();

    var clock2 = VectorClock.init(allocator);
    defer clock2.deinit();

    // Increment and merge
    try clock1.increment("proxy-1");
    try clock1.increment("proxy-1");
    try clock2.increment("proxy-2");
    try clock2.increment("proxy-2");

    try clock1.merge(&clock2);

    // Clone
    const cloned = try clock1.clone();
    defer {
        cloned.deinit();
        allocator.destroy(cloned);
    }
}

// Test RingBuffer memory cleanup
test "RingBuffer - memory cleanup" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in RingBuffer!");
        }
    }
    const allocator = gpa.allocator();

    var buffer = try app.RingBuffer.init(allocator, 100);
    defer buffer.deinit();

    // Enqueue and dequeue
    var i: usize = 0;
    while (i < 200) : (i += 1) {
        const event = app.SSEEvent{
            .id = null,
            .event_type = null,
            .data = "test",
            .timestamp = std.time.timestamp(),
        };

        if (!buffer.isFull()) {
            try buffer.enqueue(event);
        }

        if (!buffer.isEmpty() and i % 2 == 0) {
            _ = try buffer.dequeue();
        }
    }
}

// Test JWT cache memory cleanup
test "JWTVerifier - cache memory cleanup" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in JWTVerifier cache!");
        }
    }
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var verifier = app.JWTVerifier.init(allocator, config_manager);
    defer verifier.deinit();

    // The cache uses fixed-size [32]u8 keys, no dynamic allocation for keys
    // Just verify the verifier can be created and destroyed without leaks
}

// Test that repeated operations don't accumulate memory
test "DistributedState - repeated operations memory" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer {
        const leaked = gpa.deinit();
        if (leaked == .leak) {
            @panic("Memory leak detected in DistributedState!");
        }
    }
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var state = DistributedState.init(allocator, config_manager);
    defer state.deinit();

    try state.start();
    defer state.stop() catch {};

    // Subscribe and unsubscribe repeatedly
    var i: usize = 0;
    while (i < 100) : (i += 1) {
        var topic: [16]u8 = undefined;
        std.crypto.random.bytes(&topic);

        try state.subscribe(topic);
        try state.unsubscribe(topic);
    }
}
