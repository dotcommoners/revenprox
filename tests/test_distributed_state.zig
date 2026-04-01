const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;
const DistributedState = app.DistributedState;
const VectorClock = app.VectorClock;
const BloomFilter = app.BloomFilter;
const MerkleTree = app.MerkleTree;
const MerkleNode = app.MerkleNode;
const GossipMessage = app.GossipMessage;

// Test VectorClock basic operations
test "VectorClock - increment and get" {
    const allocator = std.testing.allocator;

    var clock = VectorClock.init(allocator);
    defer clock.deinit();

    try clock.increment("proxy-1");
    try clock.increment("proxy-1");
    try clock.increment("proxy-2");

    const val1 = clock.clocks.get("proxy-1") orelse 0;
    const val2 = clock.clocks.get("proxy-2") orelse 0;

    try std.testing.expectEqual(@as(u64, 2), val1);
    try std.testing.expectEqual(@as(u64, 1), val2);
}

// Test VectorClock merge
test "VectorClock - merge" {
    const allocator = std.testing.allocator;

    var clock1 = VectorClock.init(allocator);
    defer clock1.deinit();

    var clock2 = VectorClock.init(allocator);
    defer clock2.deinit();

    try clock1.increment("proxy-1");
    try clock1.increment("proxy-1");
    try clock2.increment("proxy-2");
    try clock2.increment("proxy-2");
    try clock2.increment("proxy-2");

    try clock1.merge(&clock2);

    const val1 = clock1.clocks.get("proxy-1") orelse 0;
    const val2 = clock1.clocks.get("proxy-2") orelse 0;

    try std.testing.expectEqual(@as(u64, 2), val1);
    try std.testing.expectEqual(@as(u64, 3), val2);
}

// Test VectorClock happened-before relationship
test "VectorClock - happened before" {
    const allocator = std.testing.allocator;

    var clock1 = VectorClock.init(allocator);
    defer clock1.deinit();

    var clock2 = VectorClock.init(allocator);
    defer clock2.deinit();

    try clock1.increment("proxy-1");
    try clock2.increment("proxy-1");
    try clock2.increment("proxy-1");
    try clock2.increment("proxy-2");

    // clock1 should have happened before clock2
    try std.testing.expect(clock1.happenedBefore(&clock2));
    try std.testing.expect(!clock2.happenedBefore(&clock1));
}

// Test VectorClock clone
test "VectorClock - clone" {
    const allocator = std.testing.allocator;

    var clock = VectorClock.init(allocator);
    defer clock.deinit();

    try clock.increment("proxy-1");
    try clock.increment("proxy-2");

    const cloned = try clock.clone();
    defer {
        cloned.deinit();
        allocator.destroy(cloned);
    }

    const val1 = cloned.clocks.get("proxy-1") orelse 0;
    const val2 = cloned.clocks.get("proxy-2") orelse 0;

    try std.testing.expectEqual(@as(u64, 1), val1);
    try std.testing.expectEqual(@as(u64, 1), val2);
}

// Test BloomFilter basic operations
test "BloomFilter - add and check" {
    const allocator = std.testing.allocator;

    var bloom = BloomFilter.init(allocator, 1000, 0.01);
    defer bloom.deinit();

    const item1 = "topic-uuid-1";
    const item2 = "topic-uuid-2";
    const item3 = "topic-uuid-3";

    bloom.add(item1);
    bloom.add(item2);

    // Items we added should be found (possibly with false positives)
    try std.testing.expect(bloom.mightContain(item1));
    try std.testing.expect(bloom.mightContain(item2));

    // Item we didn't add might or might not be found (probabilistic)
    _ = bloom.mightContain(item3);
}

// Test BloomFilter merge
test "BloomFilter - merge" {
    const allocator = std.testing.allocator;

    var bloom1 = BloomFilter.init(allocator, 1000, 0.01);
    defer bloom1.deinit();

    var bloom2 = BloomFilter.init(allocator, 1000, 0.01);
    defer bloom2.deinit();

    const item1 = "topic-1";
    const item2 = "topic-2";

    bloom1.add(item1);
    bloom2.add(item2);

    bloom1.merge(&bloom2);

    // Both items should be found after merge
    try std.testing.expect(bloom1.mightContain(item1));
    try std.testing.expect(bloom1.mightContain(item2));
}

// Test BloomFilter reset
test "BloomFilter - reset" {
    const allocator = std.testing.allocator;

    var bloom = BloomFilter.init(allocator, 100, 0.1);
    defer bloom.deinit();

    bloom.add("item1");
    bloom.add("item2");

    bloom.reset();

    // After reset, items should not be found
    try std.testing.expect(!bloom.mightContain("item1"));
    try std.testing.expect(!bloom.mightContain("item2"));
}

// Test MerkleNode hash computation
test "MerkleNode - leaf hash computation" {
    const allocator = std.testing.allocator;

    var topic: [16]u8 = undefined;
    std.crypto.random.bytes(&topic);

    const leaf = try MerkleNode.createLeaf(allocator, topic, 5);
    defer {
        leaf.deinit();
        allocator.destroy(leaf);
    }

    // Hash should be non-zero
    var all_zero = true;
    for (leaf.hash) |byte| {
        if (byte != 0) {
            all_zero = false;
            break;
        }
    }
    try std.testing.expect(!all_zero);
}

// Test MerkleNode internal node hash
test "MerkleNode - internal node hash" {
    const allocator = std.testing.allocator;

    var topic1: [16]u8 = undefined;
    var topic2: [16]u8 = undefined;
    std.crypto.random.bytes(&topic1);
    std.crypto.random.bytes(&topic2);

    const left = try MerkleNode.createLeaf(allocator, topic1, 1);
    const right = try MerkleNode.createLeaf(allocator, topic2, 2);

    const parent = try MerkleNode.createInternal(allocator, left, right);
    defer {
        parent.deinit();
        allocator.destroy(parent);
    }

    // Parent hash should be derived from children
    try std.testing.expect(!std.mem.eql(u8, &parent.hash, &left.hash));
    try std.testing.expect(!std.mem.eql(u8, &parent.hash, &right.hash));
}

// Test MerkleTree build from subscriptions
test "MerkleTree - build from subscriptions" {
    const allocator = std.testing.allocator;

    var tree = MerkleTree.init(allocator);
    defer tree.deinit();

    var subscriptions = std.AutoHashMap([16]u8, u32).init(allocator);
    defer subscriptions.deinit();

    // Add some subscriptions
    var i: usize = 0;
    while (i < 10) : (i += 1) {
        var topic: [16]u8 = undefined;
        std.crypto.random.bytes(&topic);
        try subscriptions.put(topic, @intCast(i + 1));
    }

    try tree.buildFromSubscriptions(&subscriptions);

    // Tree should have a root
    try std.testing.expect(tree.root != null);

    // Root hash should be non-zero
    const hash = tree.getRootHash();
    var all_zero = true;
    for (hash) |byte| {
        if (byte != 0) {
            all_zero = false;
            break;
        }
    }
    try std.testing.expect(!all_zero);
}

// Test MerkleTree find differences
test "MerkleTree - find differences" {
    const allocator = std.testing.allocator;

    var tree1 = MerkleTree.init(allocator);
    defer tree1.deinit();

    var tree2 = MerkleTree.init(allocator);
    defer tree2.deinit();

    var subscriptions1 = std.AutoHashMap([16]u8, u32).init(allocator);
    defer subscriptions1.deinit();

    var subscriptions2 = std.AutoHashMap([16]u8, u32).init(allocator);
    defer subscriptions2.deinit();

    // Same topics in both
    var common_topic: [16]u8 = undefined;
    std.crypto.random.bytes(&common_topic);
    try subscriptions1.put(common_topic, 1);
    try subscriptions2.put(common_topic, 1);

    // Different topic only in tree2
    var different_topic: [16]u8 = undefined;
    std.crypto.random.bytes(&different_topic);
    try subscriptions2.put(different_topic, 2);

    try tree1.buildFromSubscriptions(&subscriptions1);
    try tree2.buildFromSubscriptions(&subscriptions2);

    // Find differences
    var differences = try tree1.findDifferences(&tree2);
    defer differences.deinit();

    // There should be at least one difference
    try std.testing.expect(differences.items.len > 0);
}

// Test GossipMessage serialization
test "GossipMessage - serialize" {
    const allocator = std.testing.allocator;

    var merkle_root: [32]u8 = undefined;
    std.crypto.random.bytes(&merkle_root);

    var bloom_hash: [32]u8 = undefined;
    std.crypto.random.bytes(&bloom_hash);

    const message = GossipMessage{
        .message_type = .heartbeat,
        .sender_id = "proxy-1",
        .merkle_root = merkle_root,
        .bloom_filter_hash = bloom_hash,
        .bloom_filter_data = null,
    };

    const serialized = try message.serialize(allocator);
    defer allocator.free(serialized);

    // Should have content
    try std.testing.expect(serialized.len > 0);

    // First byte should be message type
    try std.testing.expectEqual(@as(u8, 0), serialized[0]); // heartbeat = 0
}

// Test DistributedState subscribe/unsubscribe
test "DistributedState - subscribe and unsubscribe" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var state = DistributedState.init(allocator, config_manager);
    defer state.deinit();

    try state.start();
    defer state.stop() catch {};

    var topic: [16]u8 = undefined;
    std.crypto.random.bytes(&topic);

    // Subscribe
    try state.subscribe(topic);
    try std.testing.expect(state.hasLocalSubscribers(topic));
    try std.testing.expect(state.mightHaveSubscribers(topic));
    try std.testing.expectEqual(@as(u32, 1), state.getActiveTopicCount());

    // Unsubscribe
    try state.unsubscribe(topic);
    try std.testing.expect(!state.hasLocalSubscribers(topic));
    try std.testing.expectEqual(@as(u32, 0), state.getActiveTopicCount());
}

// Test DistributedState peer management
test "DistributedState - peer management" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var state = DistributedState.init(allocator, config_manager);
    defer state.deinit();

    try state.start();
    defer state.stop() catch {};

    // Add peer
    try state.addPeer("peer-1");
    try std.testing.expectEqual(@as(u32, 1), state.getPeerCount());

    // Mark connected
    state.markPeerConnected("peer-1");

    // Mark disconnected
    state.markPeerDisconnected("peer-1");
}

// Test DistributedState vector clock updates on events
test "DistributedState - vector clock updates" {
    const allocator = std.testing.allocator;

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    var state = DistributedState.init(allocator, config_manager);
    defer state.deinit();

    try state.start();
    defer state.stop() catch {};

    var topic: [16]u8 = undefined;
    std.crypto.random.bytes(&topic);

    // Subscribe should increment vector clock
    try state.subscribe(topic);

    const proxy_id = config_manager.config.proxy_id orelse "unknown";
    const clock_val = state.local_vector_clock.clocks.get(proxy_id) orelse 0;
    try std.testing.expect(clock_val > 0);

    // Unsubscribe should increment again
    try state.unsubscribe(topic);
    const clock_val2 = state.local_vector_clock.clocks.get(proxy_id) orelse 0;
    try std.testing.expect(clock_val2 > clock_val);
}
