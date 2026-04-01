const std = @import("std");
const ConfigManager = @import("config.zig");
const TopicRouter = @import("topic_router.zig");

// SubscriptionEvent represents a subscription event with causal ordering
pub const SubscriptionEvent = struct {
    topic_id: [16]u8,
    proxy_id: []const u8,
    subscriber_count: u32,
    timestamp: i64,
    vector_clock: ?*VectorClock,
    event_type: SubscriptionEventType,

    pub const SubscriptionEventType = enum {
        subscribe,
        unsubscribe,
    };

    pub fn serialize(self: *const SubscriptionEvent, allocator: std.mem.Allocator) ![]u8 {
        var buffer: std.ArrayList(u8) = .empty;
        errdefer buffer.deinit(allocator);

        // Format: topic_id (16) + event_type (1) + subscriber_count (4) + timestamp (8) + proxy_id_len (2) + proxy_id
        try buffer.appendSlice(allocator, &self.topic_id);
        try buffer.append(allocator, @intFromEnum(self.event_type));
        try buffer.writer(allocator).writeInt(u32, self.subscriber_count, .big);
        try buffer.writer(allocator).writeInt(i64, self.timestamp, .big);
        try buffer.writer(allocator).writeInt(u16, @intCast(self.proxy_id.len), .big);
        try buffer.appendSlice(allocator, self.proxy_id);

        return buffer.toOwnedSlice(allocator);
    }
};

// VectorClock represents a vector clock for causal ordering
pub const VectorClock = struct {
    clocks: std.AutoHashMap([]const u8, u64),
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) VectorClock {
        return VectorClock{
            .clocks = std.AutoHashMap([]const u8, u64).init(allocator),
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *VectorClock) void {
        self.clocks.deinit();
    }

    // Increment the clock for a specific proxy
    pub fn increment(self: *VectorClock, proxy_id: []const u8) !void {
        const get_or_put_result = try self.clocks.getOrPut(proxy_id);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.* += 1;
        } else {
            get_or_put_result.value_ptr.* = 1;
        }
    }

    // Merge with another vector clock
    pub fn merge(self: *VectorClock, other: *const VectorClock) !void {
        var it = other.clocks.iterator();
        while (it.next()) |entry| {
            const get_or_put_result = try self.clocks.getOrPut(entry.key_ptr.*);
            if (get_or_put_result.found_existing) {
                get_or_put_result.value_ptr.* = @max(get_or_put_result.value_ptr.*, entry.value_ptr.*);
            } else {
                get_or_put_result.value_ptr.* = entry.value_ptr.*;
            }
        }
    }

    // Check if this clock happened before another
    pub fn happenedBefore(self: *const VectorClock, other: *const VectorClock) bool {
        // For vector clocks, A happened before B if:
        // 1. All timestamps in A are <= corresponding timestamps in B
        // 2. At least one timestamp in A is < corresponding timestamp in B

        var has_strictly_less = false;
        var it = self.clocks.iterator();

        // Check all clocks in self
        while (it.next()) |entry| {
            const self_time = entry.value_ptr.*;
            const other_time = other.clocks.get(entry.key_ptr.*) orelse 0;

            if (self_time > other_time) {
                // This clock is ahead, so self didn't happen before other
                return false;
            }

            if (self_time < other_time) {
                has_strictly_less = true;
            }
        }

        // Check if other has any clocks that self doesn't have
        var other_it = other.clocks.iterator();
        while (other_it.next()) |entry| {
            if (!self.clocks.contains(entry.key_ptr.*)) {
                // other has a clock that self doesn't, and since all self clocks
                // are <= other clocks, this means self happened before other
                // unless self has all zero values
                if (entry.value_ptr.* > 0) {
                    has_strictly_less = true;
                }
            }
        }

        return has_strictly_less;
    }

    // Clone the vector clock
    pub fn clone(self: *const VectorClock) !*VectorClock {
        const new_clock = try self.allocator.create(VectorClock);
        new_clock.* = VectorClock.init(self.allocator);

        var it = self.clocks.iterator();
        while (it.next()) |entry| {
            try new_clock.clocks.put(entry.key_ptr.*, entry.value_ptr.*);
        }

        return new_clock;
    }

    // Compute hash of the vector clock for merkle tree
    pub fn computeHash(self: *const VectorClock) [32]u8 {
        var hasher = std.crypto.hash.sha2.Sha256.init(.{});

        var it = self.clocks.iterator();
        while (it.next()) |entry| {
            hasher.update(entry.key_ptr.*);
            var time_bytes: [8]u8 = undefined;
            std.mem.writeInt(u64, &time_bytes, entry.value_ptr.*, .big);
            hasher.update(&time_bytes);
        }

        var hash: [32]u8 = undefined;
        hasher.final(&hash);
        return hash;
    }
};

// BloomFilter represents a bloom filter for efficient set membership testing
pub const BloomFilter = struct {
    bits: []u8,
    bit_count: usize,
    hash_functions: u8,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, capacity: u32, fpr: f64) !BloomFilter {
        // m = -(n * ln(p)) / (ln(2)^2)
        const ln2_squared = 0.4804530139182014; // ln(2)^2
        const n = @as(f64, @floatFromInt(capacity));
        const ln_p = std.math.log2(fpr) * 0.6931471805599453; // ln(p) = log2(p) * ln(2)
        const bit_count_f = -(n * ln_p) / ln2_squared;
        const bit_count = @as(usize, @intFromFloat(bit_count_f));

        // Calculate hash function count
        // k = (m/n) * ln(2)
        const k_f = (@as(f64, @floatFromInt(bit_count)) / n) * 0.6931471805599453; // ln(2)
        const hash_functions = @as(u8, @intFromFloat(k_f));

        const bits = try allocator.alloc(u8, (bit_count + 7) / 8);
        @memset(bits, 0);

        return BloomFilter{
            .bits = bits,
            .bit_count = bit_count,
            .hash_functions = hash_functions,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *BloomFilter) void {
        self.allocator.free(self.bits);
    }

    // Add an item to the bloom filter
    pub fn add(self: *BloomFilter, item: []const u8) void {
        var hasher = std.hash.Wyhash.init(0);
        hasher.update(item);
        
        // Use multiple hash functions by rehashing the result
        const hash1 = hasher.final();
        const hash2 = std.hash.Wyhash.init(hash1).final();
        
        var i: u8 = 0;
        while (i < self.hash_functions) : (i += 1) {
            // Combine two hashes to generate k different hash values
            const combined_hash = hash1 +% @as(u64, @intCast(i)) *% hash2;
            const bit_index = @mod(combined_hash, @as(u64, @intCast(self.bit_count)));
            
            // Set the bit at bit_index
            const byte_index = @divTrunc(bit_index, 8);
            const bit_offset = @mod(bit_index, 8);
            self.bits[byte_index] |= @as(u8, 1) << @as(u3, @intCast(bit_offset));
        }
    }

    // Check if an item might be in the set
    pub fn mightContain(self: *const BloomFilter, item: []const u8) bool {
        var hasher = std.hash.Wyhash.init(0);
        hasher.update(item);

        // Use multiple hash functions by rehashing the result
        const hash1 = hasher.final();
        const hash2 = std.hash.Wyhash.init(hash1).final();

        var i: u8 = 0;
        while (i < self.hash_functions) : (i += 1) {
            // Combine two hashes to generate k different hash values
            const combined_hash = hash1 +% @as(u64, @intCast(i)) *% hash2;
            const bit_index = @mod(combined_hash, @as(u64, @intCast(self.bit_count)));

            // Check the bit at bit_index
            const byte_index = @divTrunc(bit_index, 8);
            const bit_offset = @mod(bit_index, 8);

            // If any bit is not set, the item is definitely not in the set
            if ((self.bits[byte_index] & (@as(u8, 1) << @as(u3, @intCast(bit_offset)))) == 0) {
                return false;
            }
        }

        // All bits are set, so the item might be in the set
        return true;
    }

    // Merge another bloom filter (union operation for gossip)
    pub fn merge(self: *BloomFilter, other: *const BloomFilter) void {
        // Only merge if same size
        if (self.bits.len != other.bits.len) {
            return;
        }

        // OR each byte to combine the filters
        for (self.bits, 0..) |*byte, i| {
            byte.* |= other.bits[i];
        }
    }

    // Compute hash of the bloom filter for comparison
    pub fn computeHash(self: *const BloomFilter) [32]u8 {
        var hasher = std.crypto.hash.sha2.Sha256.init(.{});
        hasher.update(self.bits);

        var hash: [32]u8 = undefined;
        hasher.final(&hash);
        return hash;
    }

    // Reset the bloom filter (clear all bits)
    pub fn reset(self: *BloomFilter) void {
        @memset(self.bits, 0);
    }
};

// MerkleNode represents a node in the merkle tree
pub const MerkleNode = struct {
    hash: [32]u8,
    left: ?*MerkleNode = null,
    right: ?*MerkleNode = null,
    is_leaf: bool,
    topic_id: ?[16]u8 = null, // Only set for leaf nodes
    subscriber_count: u32 = 0, // Only set for leaf nodes
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, is_leaf: bool) MerkleNode {
        var hash: [32]u8 = undefined;
        @memset(&hash, 0);

        return MerkleNode{
            .hash = hash,
            .left = null,
            .right = null,
            .is_leaf = is_leaf,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *MerkleNode) void {
        if (self.left) |left| {
            left.deinit();
            self.allocator.destroy(left);
        }
        if (self.right) |right| {
            right.deinit();
            self.allocator.destroy(right);
        }
    }

    // Compute hash from leaf data or children
    pub fn computeHash(self: *MerkleNode) void {
        var hasher = std.crypto.hash.sha2.Sha256.init(.{});

        if (self.is_leaf) {
            // Hash the topic_id and subscriber_count for leaf nodes
            if (self.topic_id) |tid| {
                hasher.update(&tid);
            }
            var count_bytes: [4]u8 = undefined;
            std.mem.writeInt(u32, &count_bytes, self.subscriber_count, .big);
            hasher.update(&count_bytes);
        } else {
            // Hash the concatenation of child hashes for internal nodes
            if (self.left) |left| {
                hasher.update(&left.hash);
            }
            if (self.right) |right| {
                hasher.update(&right.hash);
            }
        }

        hasher.final(&self.hash);
    }

    // Create a leaf node from topic subscription
    pub fn createLeaf(allocator: std.mem.Allocator, topic_id: [16]u8, subscriber_count: u32) !*MerkleNode {
        const node = try allocator.create(MerkleNode);
        node.* = MerkleNode{
            .hash = undefined,
            .left = null,
            .right = null,
            .is_leaf = true,
            .topic_id = topic_id,
            .subscriber_count = subscriber_count,
            .allocator = allocator,
        };
        node.computeHash();
        return node;
    }

    // Create an internal node from two children
    pub fn createInternal(allocator: std.mem.Allocator, left: ?*MerkleNode, right: ?*MerkleNode) !*MerkleNode {
        const node = try allocator.create(MerkleNode);
        node.* = MerkleNode{
            .hash = undefined,
            .left = left,
            .right = right,
            .is_leaf = false,
            .allocator = allocator,
        };
        node.computeHash();
        return node;
    }
};

// MerkleTree represents a merkle tree for efficient state comparison
pub const MerkleTree = struct {
    root: ?*MerkleNode,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator) MerkleTree {
        return MerkleTree{
            .allocator = allocator,
            .root = null,
        };
    }

    pub fn deinit(self: *MerkleTree) void {
        if (self.root) |root| {
            root.deinit();
            self.allocator.destroy(root);
            self.root = null;
        }
    }

    // Get the root hash of the tree
    pub fn getRootHash(self: *const MerkleTree) [32]u8 {
        if (self.root) |root| {
            return root.hash;
        } else {
            // Return hash of empty tree
            var hash: [32]u8 = undefined;
            @memset(&hash, 0);
            return hash;
        }
    }

    // Build merkle tree from subscription data
    pub fn buildFromSubscriptions(self: *MerkleTree, subscriptions: *const std.AutoHashMap([16]u8, u32)) !void {
        // Clear existing tree
        if (self.root) |root| {
            root.deinit();
            self.allocator.destroy(root);
            self.root = null;
        }

        // Collect all subscriptions into a list of leaf nodes
        var leaves: std.ArrayList(*MerkleNode) = .empty;
        defer leaves.deinit(self.allocator);

        var it = subscriptions.iterator();
        while (it.next()) |entry| {
            const leaf = try MerkleNode.createLeaf(self.allocator, entry.key_ptr.*, entry.value_ptr.*);
            try leaves.append(self.allocator, leaf);
        }

        if (leaves.items.len == 0) {
            return; // Empty tree
        }

        // Build tree bottom-up
        var current_level = leaves.items;

        while (current_level.len > 1) {
            var next_level: std.ArrayList(*MerkleNode) = .empty;
            errdefer next_level.deinit(self.allocator);

            var i: usize = 0;
            while (i < current_level.len) : (i += 2) {
                const left = current_level[i];
                const right = if (i + 1 < current_level.len) current_level[i + 1] else null;
                const parent = try MerkleNode.createInternal(self.allocator, left, right);
                try next_level.append(self.allocator, parent);
            }

            // Move to next level
            if (current_level.ptr != leaves.items.ptr) {
                self.allocator.free(current_level);
            }
            current_level = try next_level.toOwnedSlice(self.allocator);
        }

        self.root = current_level[0];

        // Clean up the final level array
        if (current_level.ptr != leaves.items.ptr) {
            self.allocator.free(current_level);
        }
    }

    // Find differences between this tree and another (returns list of differing topic IDs)
    pub fn findDifferences(self: *const MerkleTree, other: *const MerkleTree) !std.ArrayList([16]u8) {
        var differences: std.ArrayList([16]u8) = .empty;
        errdefer differences.deinit(self.allocator);

        try findDifferencesRecursive(self.allocator, self.root, other.root, &differences);

        return differences;
    }

    fn findDifferencesRecursive(allocator: std.mem.Allocator, node1: ?*MerkleNode, node2: ?*MerkleNode, differences: *std.ArrayList([16]u8)) !void {
        // If both are null, no differences
        if (node1 == null and node2 == null) {
            return;
        }

        // If only one is null, all topics in the other are different
        if (node1 == null) {
            try collectAllTopics(allocator, node2, differences);
            return;
        }

        if (node2 == null) {
            try collectAllTopics(allocator, node1, differences);
            return;
        }

        const n1 = node1.?;
        const n2 = node2.?;

        // If hashes match, subtrees are identical
        if (std.mem.eql(u8, &n1.hash, &n2.hash)) {
            return;
        }

        // Hashes differ - if both are leaves, record the difference
        if (n1.is_leaf and n2.is_leaf) {
            if (n1.topic_id) |tid| {
                try differences.append(allocator, tid);
            }
            return;
        }

        // If one is leaf and other isn't, collect all from the leaf
        if (n1.is_leaf) {
            if (n1.topic_id) |tid| {
                try differences.append(allocator, tid);
            }
            try collectAllTopics(allocator, n2, differences);
            return;
        }

        if (n2.is_leaf) {
            if (n2.topic_id) |tid| {
                try differences.append(allocator, tid);
            }
            try collectAllTopics(allocator, n1, differences);
            return;
        }

        // Both are internal nodes - recurse on children
        try findDifferencesRecursive(allocator, n1.left, n2.left, differences);
        try findDifferencesRecursive(allocator, n1.right, n2.right, differences);
    }

    fn collectAllTopics(allocator: std.mem.Allocator, node: ?*MerkleNode, topics: *std.ArrayList([16]u8)) !void {
        if (node == null) return;

        const n = node.?;
        if (n.is_leaf) {
            if (n.topic_id) |tid| {
                try topics.append(allocator, tid);
            }
        } else {
            try collectAllTopics(allocator, n.left, topics);
            try collectAllTopics(allocator, n.right, topics);
        }
    }
};

// PeerState represents the state of a peer proxy
pub const PeerState = struct {
    proxy_id: []const u8,
    vector_clock: ?*VectorClock,
    last_heartbeat: i64,
    connected: bool,
    merkle_root: [32]u8,
    bloom_hash: [32]u8,
};

// GossipMessage represents a message exchanged during gossip
pub const GossipMessage = struct {
    message_type: GossipMessageType,
    sender_id: []const u8,
    merkle_root: [32]u8,
    bloom_filter_hash: [32]u8,
    bloom_filter_data: ?[]const u8 = null,
    subscription_events: ?[]const SubscriptionEvent = null,
    vector_clock: ?*VectorClock = null,

    pub const GossipMessageType = enum(u8) {
        heartbeat = 0,
        state_request = 1,
        state_response = 2,
        sync_request = 3,
        sync_response = 4,
        subscription_update = 5,
    };

    pub fn serialize(self: *const GossipMessage, allocator: std.mem.Allocator) ![]u8 {
        var buffer: std.ArrayList(u8) = .empty;
        errdefer buffer.deinit(allocator);

        // Message type (1 byte)
        try buffer.append(allocator, @intFromEnum(self.message_type));

        // Sender ID length (2 bytes) + sender ID
        try buffer.writer(allocator).writeInt(u16, @intCast(self.sender_id.len), .big);
        try buffer.appendSlice(allocator, self.sender_id);

        // Merkle root (32 bytes)
        try buffer.appendSlice(allocator, &self.merkle_root);

        // Bloom filter hash (32 bytes)
        try buffer.appendSlice(allocator, &self.bloom_filter_hash);

        // Bloom filter data (optional)
        if (self.bloom_filter_data) |data| {
            try buffer.writer(allocator).writeInt(u32, @intCast(data.len), .big);
            try buffer.appendSlice(allocator, data);
        } else {
            try buffer.writer(allocator).writeInt(u32, 0, .big);
        }

        return buffer.toOwnedSlice(allocator);
    }
};

// DistributedState is responsible for maintaining subscription state across the proxy mesh
pub const DistributedState = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    // Local subscription state
    local_subscriptions: std.AutoHashMap([16]u8, u32),
    // Subscription events for gossip
    subscription_events: std.ArrayList(SubscriptionEvent),
    // Bloom filter for efficient topic queries
    topic_bloom: BloomFilter,
    // Merkle tree for state synchronization
    state_tree: MerkleTree,
    // Peer states
    peer_states: std.StringHashMap(PeerState),
    // Running state
    running: bool,
    // Local vector clock for causal ordering
    local_vector_clock: VectorClock,
    // Gossip thread
    gossip_thread: ?std.Thread = null,
    // Random number generator for peer selection
    random: std.Random.DefaultPrng,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) !DistributedState {
        const topic_bloom = try BloomFilter.init(allocator, config.config.distributed_state.bloom_filter_capacity, config.config.distributed_state.bloom_filter_fpr);
        return DistributedState{
            .allocator = allocator,
            .config = config,
            .local_subscriptions = std.AutoHashMap([16]u8, u32).init(allocator),
            .subscription_events = .empty,
            .topic_bloom = topic_bloom,
            .state_tree = MerkleTree.init(allocator),
            .peer_states = std.StringHashMap(PeerState).init(allocator),
            .running = false,
            .local_vector_clock = VectorClock.init(allocator),
            .random = std.Random.DefaultPrng.init(@intCast(std.time.timestamp())),
        };
    }

    // Deinitialize the distributed state manager
    pub fn deinit(self: *DistributedState) void {
        // Clean up local subscriptions
        self.local_subscriptions.deinit();

        // Clean up subscription events
        self.subscription_events.deinit(self.allocator);

        // Clean up bloom filter
        self.topic_bloom.deinit();

        // Clean up state tree
        self.state_tree.deinit();

        // Clean up peer states
        var it = self.peer_states.iterator();
        while (it.next()) |entry| {
            if (entry.value_ptr.vector_clock) |vc| {
                vc.deinit();
                self.allocator.destroy(vc);
            }
        }
        self.peer_states.deinit();

        // Clean up local vector clock
        self.local_vector_clock.deinit();
    }

    // Start the distributed state manager
    pub fn start(self: *DistributedState) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting distributed state manager\n", .{});

        self.running = true;

        // Start gossip thread
        self.gossip_thread = try std.Thread.spawn(.{}, gossipLoop, .{self});

        std.debug.print("Distributed state manager started successfully\n", .{});
    }

    // Gossip loop - runs in background thread
    fn gossipLoop(self: *DistributedState) void {
        const interval_sec = self.config.config.distributed_state.gossip_interval_sec;
        const interval_ns: u64 = @as(u64, interval_sec) * std.time.ns_per_s;

        while (self.running) {
            // Perform gossip round
            self.gossipRound() catch |err| {
                std.debug.print("Gossip round failed: {}\n", .{err});
            };

            // Sleep until next gossip interval
            std.Thread.sleep(interval_ns);
        }
    }

    // Stop the distributed state manager
    pub fn stop(self: *DistributedState) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping distributed state manager\n", .{});

        // Signal stop
        self.running = false;

        // Wait for gossip thread to finish
        if (self.gossip_thread) |thread| {
            thread.join();
            self.gossip_thread = null;
        }

        std.debug.print("Distributed state manager stopped\n", .{});
    }

    // Subscribe to a topic
    pub fn subscribe(self: *DistributedState, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Subscribing to topic: {any}\n", .{topic});

        // Increment local vector clock
        const proxy_id = self.config.config.proxy_id orelse "unknown";
        try self.local_vector_clock.increment(proxy_id);

        // Update local subscription count
        const get_or_put_result = try self.local_subscriptions.getOrPut(topic);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.* += 1;
        } else {
            get_or_put_result.value_ptr.* = 1;
        }

        // Add to bloom filter
        var topic_bytes: [16]u8 = topic;
        self.topic_bloom.add(&topic_bytes);

        // Create subscription event with vector clock
        const event = SubscriptionEvent{
            .topic_id = topic,
            .proxy_id = proxy_id,
            .subscriber_count = get_or_put_result.value_ptr.*,
            .timestamp = std.time.timestamp(),
            .vector_clock = try self.local_vector_clock.clone(),
            .event_type = .subscribe,
        };

        // Add to subscription events (limit to max events)
        if (self.subscription_events.items.len >= self.config.config.distributed_state.max_subscription_events) {
            // Remove oldest event
            _ = self.subscription_events.orderedRemove(0);
        }
        try self.subscription_events.append(self.allocator, event);

        // Rebuild merkle tree if threshold reached
        if (self.local_subscriptions.count() % self.config.config.distributed_state.merkle_tree_rebuild_threshold == 0) {
            try self.state_tree.buildFromSubscriptions(&self.local_subscriptions);
        }

        std.debug.print("Successfully subscribed to topic\n", .{});
    }

    // Unsubscribe from a topic
    pub fn unsubscribe(self: *DistributedState, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Unsubscribing from topic: {any}\n", .{topic});

        // Increment local vector clock
        const proxy_id = self.config.config.proxy_id orelse "unknown";
        try self.local_vector_clock.increment(proxy_id);

        // Update local subscription count
        if (self.local_subscriptions.getPtr(topic)) |count_ptr| {
            const new_count = count_ptr.* - 1;
            if (new_count == 0) {
                _ = self.local_subscriptions.remove(topic);
            } else {
                count_ptr.* = new_count;
            }

            // Create subscription event with vector clock
            const event = SubscriptionEvent{
                .topic_id = topic,
                .proxy_id = proxy_id,
                .subscriber_count = new_count,
                .timestamp = std.time.timestamp(),
                .vector_clock = try self.local_vector_clock.clone(),
                .event_type = .unsubscribe,
            };

            // Add to subscription events (limit to max events)
            if (self.subscription_events.items.len >= self.config.config.distributed_state.max_subscription_events) {
                _ = self.subscription_events.orderedRemove(0);
            }
            try self.subscription_events.append(self.allocator, event);

            // Rebuild merkle tree if threshold reached
            if (self.local_subscriptions.count() % self.config.config.distributed_state.merkle_tree_rebuild_threshold == 0) {
                try self.state_tree.buildFromSubscriptions(&self.local_subscriptions);
            }
        } else {
            return error.NotSubscribed;
        }

        std.debug.print("Successfully unsubscribed from topic\n", .{});
    }

    // Check if a topic might have subscribers (using bloom filter)
    pub fn mightHaveSubscribers(self: *const DistributedState, topic: [16]u8) bool {
        if (!self.running) {
            return false;
        }

        // Convert topic to bytes for bloom filter check
        var topic_bytes: [16]u8 = topic;
        return self.topic_bloom.mightContain(&topic_bytes);
    }

    // Check if we have local subscribers for a topic
    pub fn hasLocalSubscribers(self: *const DistributedState, topic: [16]u8) bool {
        if (!self.running) {
            return false;
        }

        return self.local_subscriptions.contains(topic);
    }

    // Perform a gossip round with peers
    pub fn gossipRound(self: *DistributedState) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Performing gossip round\n", .{});

        const peer_count = self.peer_states.count();
        if (peer_count == 0) {
            std.debug.print("No peers to gossip with\n", .{});
            return;
        }

        // Select random peers to gossip with (fan-out of 3 or all peers if fewer)
        const fan_out = @min(3, peer_count);

        // Collect peer IDs
        var peer_ids: std.ArrayList([]const u8) = .empty;
        defer peer_ids.deinit(self.allocator);

        var it = self.peer_states.iterator();
        while (it.next()) |entry| {
            if (entry.value_ptr.connected) {
                try peer_ids.append(self.allocator, entry.key_ptr.*);
            }
        }

        if (peer_ids.items.len == 0) {
            std.debug.print("No connected peers to gossip with\n", .{});
            return;
        }

        // Shuffle and select first fan_out peers
        var random = self.random.random();
        random.shuffle([]const u8, peer_ids.items);

        const merkle_root = self.state_tree.getRootHash();
        const bloom_hash = self.topic_bloom.computeHash();

        // Create gossip message
        const message = GossipMessage{
            .message_type = .heartbeat,
            .sender_id = self.config.config.proxy_id orelse "unknown",
            .merkle_root = merkle_root,
            .bloom_filter_hash = bloom_hash,
            .bloom_filter_data = self.topic_bloom.bits,
        };

        // Send to selected peers
        var selected: usize = 0;
        for (peer_ids.items) |peer_id| {
            if (selected >= fan_out) break;

            // Check if peer's merkle root differs
            if (self.peer_states.get(peer_id)) |peer_state| {
                if (!std.mem.eql(u8, &peer_state.merkle_root, &merkle_root)) {
                    // Roots differ - initiate sync
                    std.debug.print("Merkle roots differ with peer {s}, initiating sync\n", .{peer_id});
                    try self.syncWithPeer(peer_id);
                }

                // Merge remote bloom filter if available
                if (!std.mem.eql(u8, &peer_state.bloom_hash, &bloom_hash)) {
                    std.debug.print("Bloom filter differs with peer {s}\n", .{peer_id});
                    // In a real implementation, we would request the bloom filter
                    // and merge it here
                }
            }

            // In a real implementation, we would send the message via NNG
            _ = message;
            std.debug.print("Sent gossip to peer: {s}\n", .{peer_id});
            selected += 1;
        }

        // Prune old subscription events
        const max_events = self.config.config.distributed_state.max_subscription_events;
        while (self.subscription_events.items.len > max_events) {
            _ = self.subscription_events.orderedRemove(0);
        }

        std.debug.print("Gossip round completed, contacted {} peers\n", .{selected});
    }

    // Synchronize state with a specific peer
    pub fn syncWithPeer(self: *DistributedState, peer_id: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Synchronizing with peer: {s}\n", .{peer_id});

        // Get peer state
        const peer_state = self.peer_states.get(peer_id) orelse {
            std.debug.print("Peer not found: {s}\n", .{peer_id});
            return error.PeerNotFound;
        };

        // In a real implementation, we would:
        // 1. Request the peer's merkle tree
        // 2. Find differences between trees
        // 3. Exchange subscription events for differing topics
        // 4. Use vector clocks to resolve conflicts

        // For now, merge the peer's vector clock if available
        if (peer_state.vector_clock) |peer_vc| {
            try self.local_vector_clock.merge(peer_vc);
            std.debug.print("Merged vector clock from peer {s}\n", .{peer_id});
        }

        // Rebuild local merkle tree after sync
        try self.state_tree.buildFromSubscriptions(&self.local_subscriptions);

        std.debug.print("Synchronization with peer {s} completed\n", .{peer_id});
    }

    // Handle incoming gossip message from peer
    pub fn handleGossipMessage(self: *DistributedState, message: *const GossipMessage) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Handling gossip message from {s}\n", .{message.sender_id});

        // Update peer state
        const peer_entry = try self.peer_states.getOrPut(message.sender_id);
        if (!peer_entry.found_existing) {
            peer_entry.value_ptr.* = PeerState{
                .proxy_id = message.sender_id,
                .vector_clock = null,
                .last_heartbeat = std.time.timestamp(),
                .connected = true,
                .merkle_root = message.merkle_root,
                .bloom_hash = message.bloom_filter_hash,
            };
        } else {
            peer_entry.value_ptr.last_heartbeat = std.time.timestamp();
            peer_entry.value_ptr.merkle_root = message.merkle_root;
            peer_entry.value_ptr.bloom_hash = message.bloom_filter_hash;
            peer_entry.value_ptr.connected = true;
        }

        // Merge vector clock if provided
        if (message.vector_clock) |remote_vc| {
            try self.local_vector_clock.merge(remote_vc);
        }

        // Check if we need to sync
        const local_root = self.state_tree.getRootHash();
        if (!std.mem.eql(u8, &local_root, &message.merkle_root)) {
            std.debug.print("Merkle roots differ, sync needed with {s}\n", .{message.sender_id});
        }

        std.debug.print("Gossip message handled from {s}\n", .{message.sender_id});
    }

    // Add a peer to the peer list
    pub fn addPeer(self: *DistributedState, peer_id: []const u8) !void {
        const peer_entry = try self.peer_states.getOrPut(peer_id);
        if (!peer_entry.found_existing) {
            var empty_hash: [32]u8 = undefined;
            @memset(&empty_hash, 0);

            peer_entry.value_ptr.* = PeerState{
                .proxy_id = peer_id,
                .vector_clock = null,
                .last_heartbeat = 0,
                .connected = false,
                .merkle_root = empty_hash,
                .bloom_hash = empty_hash,
            };
        }
    }

    // Mark a peer as connected
    pub fn markPeerConnected(self: *DistributedState, peer_id: []const u8) void {
        if (self.peer_states.getPtr(peer_id)) |peer_state| {
            peer_state.connected = true;
            peer_state.last_heartbeat = std.time.timestamp();
        }
    }

    // Mark a peer as disconnected
    pub fn markPeerDisconnected(self: *DistributedState, peer_id: []const u8) void {
        if (self.peer_states.getPtr(peer_id)) |peer_state| {
            peer_state.connected = false;
        }
    }

    // Check for timed out peers
    pub fn checkPeerTimeouts(self: *DistributedState) void {
        const now = std.time.timestamp();
        const timeout_sec: i64 = @intCast(self.config.config.distributed_state.peer_timeout_sec);

        var it = self.peer_states.iterator();
        while (it.next()) |entry| {
            if (entry.value_ptr.connected and (now - entry.value_ptr.last_heartbeat) > timeout_sec) {
                std.debug.print("Peer {s} timed out\n", .{entry.key_ptr.*});
                entry.value_ptr.connected = false;
            }
        }
    }

    // Get the count of active topics
    pub fn getActiveTopicCount(self: *const DistributedState) u32 {
        if (!self.running) {
            return 0;
        }

        return @as(u32, @intCast(self.local_subscriptions.count()));
    }

    // Get the count of connected peers
    pub fn getPeerCount(self: *const DistributedState) u32 {
        if (!self.running) {
            return 0;
        }

        return @as(u32, @intCast(self.peer_states.count()));
    }
};