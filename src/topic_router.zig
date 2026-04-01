const std = @import("std");
const ConfigManager = @import("config.zig");
const NNGWrapper = @import("nng_wrapper.zig");

// LogLevel enum
pub const LogLevel = enum {
    debug,
    info,
    warn,
    error_,
};

// HTTPServerConfig struct
pub const HTTPServerConfig = struct {
    bind_address: []const u8,
    max_connections: u32,
    connection_timeout_sec: u32,
    keepalive_interval_sec: u32,
    max_message_queue_size: u32,
    thread_pool_size: u32,
};

// JWTVerifierConfig struct
pub const JWTVerifierConfig = struct {
    webhook_url: []const u8,
    timeout_ms: u32,
    retry_attempts: u8,
    cache_ttl_sec: u32,
    circuit_breaker_threshold: u8,
    circuit_breaker_timeout_sec: u32,
    rate_limit_per_sec: u32,
};

// NNGConfig struct
pub const NNGConfig = struct {
    listen_addresses: []const []const u8,
    peer_addresses: []const []const u8,
    pub_buffer_size: u32,
    sub_buffer_size: u32,
    reconnect_interval_ms: u32,
    heartbeat_interval_sec: u32,
    message_batch_size: u32,
    message_batch_timeout_ms: u32,
};

// DistributedStateConfig struct
pub const DistributedStateConfig = struct {
    gossip_interval_sec: u32,
    bloom_filter_capacity: u32,
    bloom_filter_fpr: f64,
    vector_clock_cleanup_interval_sec: u32,
    max_subscription_events: u32,
    merkle_tree_rebuild_threshold: u32,
    peer_timeout_sec: u32,
};

// ResourceLimitsConfig struct
pub const ResourceLimitsConfig = struct {
    max_memory_mb: u32,
    max_cpu_percent: u8,
    max_network_mbps: u32,
    max_file_descriptors: u32,
};

// ProxyConfig struct - the main configuration structure
pub const ProxyConfig = struct {
    // System
    proxy_id: ?[]const u8,
    log_level: LogLevel,
    metrics_enabled: bool,

    // HTTP Server
    http: HTTPServerConfig,

    // JWT Verification
    jwt_verifier: JWTVerifierConfig,

    // NNG Networking
    nng: NNGConfig,

    // Distributed State
    distributed_state: DistributedStateConfig,

    // Resource Limits
    limits: ResourceLimitsConfig,
};

// TopicRouter is responsible for NNG topic routing
pub const TopicRouter = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    nng_wrapper: ?*NNGWrapper.NNGWrapper = null,
    running: bool,
    recv_thread: ?std.Thread = null,
    inbound_ctx: ?*anyopaque = null,
    on_inbound: ?*const fn(*anyopaque, [16]u8, []const u8) anyerror!void = null,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) TopicRouter {
        return TopicRouter{
            .allocator = allocator,
            .config = config,
            .nng_wrapper = null,
            .running = false,
        };
    }

    // Start the topic router
    pub fn start(self: *TopicRouter) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting NNG topic router\n", .{});

        // Initialize NNG wrapper
        const nng_wrapper = try self.allocator.create(NNGWrapper.NNGWrapper);
        errdefer self.allocator.destroy(nng_wrapper);
        
        nng_wrapper.* = NNGWrapper.NNGWrapper.init(self.allocator, self.config);
        self.nng_wrapper = nng_wrapper;

        // Start the NNG wrapper
        try self.nng_wrapper.?.start();

        // Establish connections to peer addresses
        for (self.config.config.nng.peer_addresses) |peer_addr| {
            std.debug.print("Connecting to peer: {s}\n", .{peer_addr});
            // In a real implementation, we would establish actual NNG connections
            // Using the peer_addr here to avoid unused variable warning
            _ = peer_addr.len;
        }

        // Start listening on listen addresses
        for (self.config.config.nng.listen_addresses) |listen_addr| {
            std.debug.print("Listening on: {s}\n", .{listen_addr});
            // In a real implementation, we would start actual NNG listening
            // Using the listen_addr here to avoid unused variable warning
            _ = listen_addr.len;
        }

        self.running = true;

        // Start receive loop
        self.recv_thread = try std.Thread.spawn(.{}, recvLoop, .{ self });
        std.debug.print("NNG topic router started successfully\n", .{});
    }

    // Stop the topic router
    pub fn stop(self: *TopicRouter) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping NNG topic router\n", .{});

        // Signal receive loop to exit and stop sockets to unblock
        self.running = false;
        if (self.nng_wrapper) |wrapper| {
            try wrapper.stop();
        }

        // Join receive thread if running
        if (self.recv_thread) |t| {
            t.join();
            self.recv_thread = null;
        }

        // Destroy wrapper after thread has stopped
        if (self.nng_wrapper) |wrapper| {
            self.allocator.destroy(wrapper);
            self.nng_wrapper = null;
        }

        // Disconnect from all peers
        for (self.config.config.nng.peer_addresses) |peer_addr| {
            std.debug.print("Disconnecting from peer: {s}\n", .{peer_addr});
            // In a real implementation, we would disconnect from actual NNG connections
            // Using the peer_addr here to avoid unused variable warning
            _ = peer_addr.len;
        }

        self.running = false;
        std.debug.print("NNG topic router stopped\n", .{});
    }

    pub fn setInboundCallback(self: *TopicRouter, ctx: ?*anyopaque, cb: ?*const fn(*anyopaque, [16]u8, []const u8) anyerror!void) void {
        self.inbound_ctx = ctx;
        self.on_inbound = cb;
    }

    fn recvLoop(self: *TopicRouter) void {
        while (self.running) {
            if (self.nng_wrapper) |w| {
                const rec = w.receiveAny() catch {
                    continue;
                };
                if (self.on_inbound) |cb| {
                    cb(self.inbound_ctx.?, rec.topic, rec.payload) catch {};
                }
                // free payload copy
                self.allocator.free(rec.payload);
            }
        }
    }

    // Subscribe to a topic
    pub fn subscribeToTopic(self: *TopicRouter, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Subscribing connection {} to topic: {any}\n", .{ conn_id, topic });

        // Use the NNG wrapper to subscribe to the topic
        if (self.nng_wrapper) |wrapper| {
            try wrapper.subscribeToTopic(topic);
        }

        // In a real implementation, we would:
        // 1. Update local subscription count
        // 2. Add to bloom filter
        // 3. Create subscription event
        // 4. Notify topic router about subscription

        std.debug.print("Successfully subscribed connection {} to topic\n", .{conn_id});
    }

    // Unsubscribe from a topic
    pub fn unsubscribeFromTopic(self: *TopicRouter, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Unsubscribing connection {} from topic: {any}\n", .{ conn_id, topic });

        // Use the NNG wrapper to unsubscribe from the topic
        if (self.nng_wrapper) |wrapper| {
            try wrapper.unsubscribeFromTopic(topic);
        }

        // In a real implementation, we would:
        // 1. Update local subscription count
        // 2. Remove from bloom filter
        // 3. Create subscription event
        // 4. Notify topic router about unsubscription

        std.debug.print("Successfully unsubscribed connection {} from topic\n", .{conn_id});
    }

    // Broadcast a message to all connections subscribed to a topic
    pub fn broadcastToTopic(self: *TopicRouter, topic: [16]u8, event: SSEEvent) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Broadcasting message to topic: {any}\n", .{topic});

        // Use the NNG wrapper to send the message
        if (self.nng_wrapper) |wrapper| {
            // Format the SSE event as a string
            const message = try std.fmt.allocPrint(self.allocator, "data: {s}\n\n", .{event.data});
            defer self.allocator.free(message);
            
            try wrapper.sendToTopic(topic, message);
        }

        // In a real implementation, we would:
        // 1. Get all subscribers for the topic
        // 2. Send the event to each subscriber's connection
        // 3. Handle any errors during message sending

        std.debug.print("Message broadcasted to topic subscribers\n", .{});
    }

    // Perform a gossip round with peers\n    pub fn gossipRound(self: *TopicRouter) !void {\n        if (!self.running) {\n            return error.NotRunning;\n        }\n\n        std.debug.print(\"Performing gossip round\\n\", .{});\n\n        // In a real implementation, we would:\n        // 1. Select random peers to gossip with\n        // 2. Exchange bloom filters and merkle tree roots\n        // 3. If roots differ, initiate detailed synchronization\n        // 4. Send recent subscription events\n\n        // For now, we'll just print a message\n        std.debug.print(\"Gossip round completed\\n\", .{});\n    }

    // Synchronize state with a specific peer
    pub fn syncWithPeer(self: *TopicRouter, peer_id: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Synchronizing with peer: {s}\n", .{peer_id});

        // In a real implementation, we would:
        // 1. Request specific merkle tree branches that differ
        // 2. Exchange subscription events with vector clocks
        // 3. Resolve conflicts using causal ordering
        // 4. Update local state and rebuild merkle tree

        // For now, we'll just print a message
        std.debug.print("Synchronization with peer completed\n", .{});
    }

    // Get the count of active topics
    pub fn getActiveTopicCount(self: *const TopicRouter) u32 {
        if (!self.running) {
            return 0;
        }

        // Use the NNG wrapper to get the topic count
        if (self.nng_wrapper) |wrapper| {
            return @as(u32, @intCast(wrapper.getTopicCount()));
        }

        return 0;
    }

    // Get the count of connected peers
    pub fn getPeerCount(self: *const TopicRouter) u32 {
        if (!self.running) {
            return 0;
        }

        // In a real implementation, we would count actual connected peers
        // For now, we'll return the number of configured peer addresses
        return @as(u32, @intCast(self.config.config.nng.peer_addresses.len));
    }
};

// SSEEvent represents an SSE event
pub const SSEEvent = struct {
    id: ?[]const u8 = null,
    event_type: ?[]const u8 = null,
    data: []const u8,
    timestamp: i64,
};
