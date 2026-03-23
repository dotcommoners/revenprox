const std = @import("std");
const ConfigManager = @import("config.zig");

// MessageType represents the type of NNG message
pub const MessageType = enum {
    data,
    heartbeat,
    gossip,
    sync_request,
    sync_response,
};

// NNGMessage represents an NNG message
pub const NNGMessage = struct {
    version: u8,
    message_type: MessageType,
    topic_id: [16]u8,
    source_proxy: []const u8,
    timestamp: i64,
    payload: []const u8,
    checksum: u32,
};

// TopicSubscription represents a topic subscription message
pub const TopicSubscription = struct {
    message_type: MessageType,
    topic_id: [16]u8,
    proxy_id: []const u8,
    subscriber_count: u32,
    timestamp: i64,
};

// DataMessage represents a data message
pub const DataMessage = struct {
    message_type: MessageType,
    topic_id: [16]u8,
    source_proxy: []const u8,
    event_id: u64,
    timestamp: i64,
    payload: []const u8,
};

// GossipMessage represents a gossip message
pub const GossipMessage = struct {
    message_type: MessageType,
    source_proxy: []const u8,
    // bloom_filter: BloomFilter, // We'll implement this later
    // merkle_root: ?[32]u8, // Merkle tree root hash
    peer_count: u32,
    timestamp: i64,
};

// TopicRouter is responsible for NNG topic routing
pub const TopicRouter = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    // Connected peers
    peers: std.ArrayList([]const u8),
    // Subscribed topics
    subscribed_topics: std.AutoHashMap([16]u8, u32),
    // Running state
    running: bool,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) TopicRouter {
        return TopicRouter{
            .allocator = allocator,
            .config = config,
            .peers = std.ArrayList([]const u8){},
            .subscribed_topics = std.AutoHashMap([16]u8, u32).init(allocator),
            .running = false,
        };
    }

    // Deinitialize the topic router
    pub fn deinit(self: *TopicRouter) void {
        // Clean up peers
        for (self.peers.items) |peer| {
            self.allocator.free(peer);
        }
        self.peers.deinit(self.allocator);

        // Clean up subscribed topics
        self.subscribed_topics.deinit();
    }

    // Start the topic router
    pub fn start(self: *TopicRouter) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting NNG topic router\n", .{});

        // Establish connections to peer addresses
        for (self.config.config.nng.peer_addresses) |peer_addr| {
            std.debug.print("Connecting to peer: {s}\n", .{peer_addr});
            // TODO: Implement actual NNG connection
            // This would:
            // 1. Establish NNG connection to peer
            // 2. Add peer to peer list
            // 3. Start heartbeat mechanism
        }

        // Start listening on listen addresses
        for (self.config.config.nng.listen_addresses) |listen_addr| {
            std.debug.print("Listening on: {s}\n", .{listen_addr});
            // TODO: Implement actual NNG listening
            // This would:
            // 1. Start listening for incoming connections
            // 2. Accept incoming connections
            // 3. Add peers to peer list
        }

        self.running = true;
        std.debug.print("NNG topic router started successfully\n", .{});
    }

    // Stop the topic router
    pub fn stop(self: *TopicRouter) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping NNG topic router\n", .{});

        // Disconnect from all peers
        for (self.peers.items) |peer| {
            std.debug.print("Disconnecting from peer: {s}\n", .{peer});
            // TODO: Implement actual NNG disconnection
        }

        self.running = false;
        std.debug.print("NNG topic router stopped\n", .{});
    }

    // Subscribe to a topic
    pub fn subscribeToTopic(self: *TopicRouter, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Subscribing to topic: {any}\n", .{topic});

        // Update local subscription count
        const get_or_put_result = try self.subscribed_topics.getOrPut(topic);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.* += 1;
        } else {
            get_or_put_result.value_ptr.* = 1;
        }

        // Notify peers about subscription
        try self.broadcastSubscription(topic, 1);

        std.debug.print("Successfully subscribed to topic\n", .{});
    }

    // Unsubscribe from a topic
    pub fn unsubscribeFromTopic(self: *TopicRouter, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Unsubscribing from topic: {any}\n", .{topic});

        // Update local subscription count
        if (self.subscribed_topics.getPtr(topic)) |count_ptr| {
            count_ptr.* -= 1;
            if (count_ptr.* == 0) {
                _ = self.subscribed_topics.remove(topic);
            }

            // Notify peers about unsubscription
            try self.broadcastSubscription(topic, 0);
        } else {
            return error.NotSubscribed;
        }

        std.debug.print("Successfully unsubscribed from topic\n", .{});
    }

    // Publish a message to a topic
    pub fn publishToTopic(self: *TopicRouter, topic: [16]u8, data: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Publishing message to topic: {any}\n", .{topic});

        // Create data message
        const message = DataMessage{
            .message_type = MessageType.data,
            .topic_id = topic,
            .source_proxy = self.config.config.proxy_id orelse "unknown",
            .event_id = @as(u64, @intCast(std.time.timestamp())),
            .timestamp = std.time.timestamp(),
            .payload = data,
        };

        // Send message to all peers
        try self.sendMessageToPeers(message);

        std.debug.print("Message published successfully\n", .{});
    }

    // Broadcast heartbeat to all peers
    pub fn broadcastHeartbeat(self: *TopicRouter) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Broadcasting heartbeat\n", .{});

        // Create heartbeat message
        const message = GossipMessage{
            .message_type = MessageType.heartbeat,
            .source_proxy = self.config.config.proxy_id orelse "unknown",
            .peer_count = @as(u32, @intCast(self.peers.items.len)),
            .timestamp = std.time.timestamp(),
        };

        // Send heartbeat to all peers
        try self.sendMessageToPeers(message);

        std.debug.print("Heartbeat broadcasted\n", .{});
    }

    // Get connected peers
    pub fn getConnectedPeers(self: *const TopicRouter) []const []const u8 {
        return self.peers.items;
    }

    // Broadcast subscription change to peers
    fn broadcastSubscription(self: *TopicRouter, topic: [16]u8, count: u32) !void {
        // Create subscription message
        const message = TopicSubscription{
            .message_type = MessageType.gossip,
            .topic_id = topic,
            .proxy_id = self.config.config.proxy_id orelse "unknown",
            .subscriber_count = count,
            .timestamp = std.time.timestamp(),
        };

        // Send message to all peers
        try self.sendMessageToPeers(message);
    }

    // Send message to all peers
    fn sendMessageToPeers(self: *TopicRouter, message: anytype) !void {
        _ = self;
        _ = message;
        // TODO: Implement actual NNG message sending
        // This would:
        // 1. Serialize the message
        // 2. Send to all connected peers
        // 3. Handle any errors during sending

        std.debug.print("Sending message to peers\n", .{});
    }
};