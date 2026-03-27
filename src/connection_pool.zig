const std = @import("std");
const ConfigManager = @import("config.zig");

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

// Connection represents a client connection
pub const Connection = struct {
    id: u64,
    topic_uuid: [16]u8,
    jwt_hash: [32]u8,
    created_at: i64,
    last_activity: i64,
    state: ConnectionState,
    user_agent: []const u8,
    remote_address: []const u8,
    messages_sent: u64,
    bytes_sent: u64,
    last_message_timestamp: i64,
    max_message_queue_size: u32,
    message_queue_size: u32,
    connection_timeout_sec: u32,
    keepalive_interval_sec: u32,
    thread_pool_size: u32,
};

// ConnectionState represents the state of a connection
pub const ConnectionState = enum {
    connecting,
    authenticated,
    active,
    closing,
    closed,
};

// SubscriptionEvent represents a subscription event
pub const SubscriptionEvent = struct {
    topic_id: [16]u8,
    proxy_id: []const u8,
    subscriber_count: u32,
    timestamp: i64,
};

// SSEEvent represents an SSE event
pub const SSEEvent = struct {
    id: ?[]const u8 = null,
    event_type: ?[]const u8 = null,
    data: []const u8,
    timestamp: i64,
};

// ConnectionMetrics represents connection-related metrics
pub const ConnectionMetrics = struct {
    active_connections: usize = 0,
    total_connections: usize = 0,
    connection_errors: usize = 0,
    messages_sent: u64 = 0,
    bytes_sent: u64 = 0,
    avg_message_size: f64 = 0.0,
    connection_duration: f64 = 0.0,
    authentication_failures: usize = 0,
    rate_limit_exceeded: usize = 0,

    pub fn init() ConnectionMetrics {
        return ConnectionMetrics{
            .active_connections = 0,
            .total_connections = 0,
            .connection_errors = 0,
            .messages_sent = 0,
            .bytes_sent = 0,
            .avg_message_size = 0.0,
            .connection_duration = 0.0,
            .authentication_failures = 0,
            .rate_limit_exceeded = 0,
        };
    }
};

// ConnectionPool represents a pool of client connections
pub const ConnectionPool = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    // Active connections
    connections: std.AutoHashMap(u64, Connection),
    // Topic subscribers
    topic_subscribers: std.AutoHashMap([16]u8, std.ArrayList(u64)),
    // Subscription events for gossip
    subscription_events: std.ArrayList(SubscriptionEvent),
    // Metrics
    metrics: ConnectionMetrics,
    // Running state
    running: bool,
    // Next connection ID
    next_connection_id: u64,
    // Cleanup timer
    cleanup_timer: ?std.Thread = null,
    // Cleanup thread running flag
    cleanup_thread_running: bool = false,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) ConnectionPool {
        return ConnectionPool{
            .allocator = allocator,
            .config = config,
            .connections = std.AutoHashMap(u64, Connection).init(allocator),
            .topic_subscribers = std.AutoHashMap([16]u8, std.ArrayList(u64)).init(allocator),
            .subscription_events = std.ArrayList(SubscriptionEvent).empty,
            .metrics = ConnectionMetrics.init(),
            .running = false,
            .next_connection_id = 1,
        };
    }

    // Deinitialize the connection pool
    pub fn deinit(self: *ConnectionPool) void {
        // Clean up connections
        self.connections.deinit();

        // Clean up topic subscribers
        var topic_it = self.topic_subscribers.iterator();
        while (topic_it.next()) |entry| {
            entry.value_ptr.deinit(self.allocator);
        }
        self.topic_subscribers.deinit();

        // Clean up subscription events
        self.subscription_events.deinit(self.allocator);
    }

    // Start the connection pool
    pub fn start(self: *ConnectionPool) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting connection pool\n", .{});

        // Initialize subscription events
        self.subscription_events = std.ArrayList(SubscriptionEvent).empty;

        // Start connection cleanup timer
        self.cleanup_thread_running = true;
        self.cleanup_timer = try std.Thread.spawn(.{}, cleanupLoop, .{self});
        self.cleanup_timer.?.detach();

        self.running = true;
        std.debug.print("Connection pool started successfully\n", .{});
    }

    // Stop the connection pool
    pub fn stop(self: *ConnectionPool) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping connection pool\n", .{});

        // Stop connection cleanup timer
        self.cleanup_thread_running = false;

        self.running = false;
        std.debug.print("Connection pool stopped\n", .{});
    }

    // Cleanup loop to periodically remove expired connections
    fn cleanupLoop(self: *ConnectionPool) void {
        while (self.cleanup_thread_running) {
            // Sleep for the cleanup interval
            std.time.sleep(self.config.config.http.connection_timeout_sec * std.time.ns_per_s);
            
            // Clean up expired connections
            self.cleanupExpiredConnections() catch |err| {
                std.debug.print("Error during connection cleanup: {}\n", .{err});
            };
        }
    }

    // Add a new connection to the pool\n    pub fn addConnection(self: *ConnectionPool, conn: Connection) !u64 {\n        if (!self.running) {\n            return error.NotRunning;\n        }\n\n        // Assign a unique ID to the connection\n        const conn_id = self.next_connection_id;\n        self.next_connection_id += 1;\n\n        // Add the connection to the pool\n        try self.connections.put(conn_id, conn);\n\n        // Update metrics\n        self.metrics.active_connections += 1;\n        self.metrics.total_connections += 1;\n\n        std.debug.print(\"Added connection with ID: {}\\n\", .{conn_id});\n\n        return conn_id;\n    }

    // Remove a connection from the pool
    pub fn removeConnection(self: *ConnectionPool, conn_id: u64) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Removing connection with ID: {}\n", .{conn_id});

        // Remove the connection from the pool
        if (self.connections.fetchRemove(conn_id)) |entry| {
            // Remove connection from topic subscribers
            const topic = entry.value_ptr.topic_uuid;
            if (self.topic_subscribers.getPtr(topic)) |subscribers| {
                _ = subscribers.remove(conn_id);
                // If no more subscribers for this topic, remove the set
                if (subscribers.items.len == 0) {
                    _ = self.topic_subscribers.remove(topic);
                }
            }
            self.metrics.active_connections -= 1;
        } else {
            return error.ConnectionNotFound;
        }

        std.debug.print("Removed connection with ID: {}\n", .{conn_id});
    }

    // Subscribe to a topic
    pub fn subscribeToTopic(self: *ConnectionPool, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Subscribing to topic: {any}\n", .{topic});

        // Update local subscription count
        const get_or_put_result = try self.topic_subscribers.getOrPut(topic);
        if (get_or_put_result.found_existing) {
            try get_or_put_result.value_ptr.append(self.allocator, conn_id);
        } else {
            get_or_put_result.value_ptr.* = std.ArrayList(u64).init(self.allocator);
            try get_or_put_result.value_ptr.append(self.allocator, conn_id);
        }

        // Create subscription event
        const event = SubscriptionEvent{
            .topic_id = topic,
            .proxy_id = self.config.config.proxy_id orelse "unknown",
            .subscriber_count = @as(u32, @intCast(get_or_put_result.value_ptr.items.len)),
            .timestamp = std.time.timestamp(),
        };

        // Add to subscription events
        try self.subscription_events.append(self.allocator, event);

        std.debug.print("Successfully subscribed to topic\n", .{});
    }

    // Unsubscribe from a topic
    pub fn unsubscribeFromTopic(self: *ConnectionPool, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Unsubscribing from topic: {any}\n", .{topic});

        // Update local subscription count
        if (self.topic_subscribers.getPtr(topic)) |subscribers| {
            _ = subscribers.remove(conn_id);
            if (subscribers.items.len == 0) {
                _ = self.topic_subscribers.remove(topic);
            }

            // Create subscription event
            const event = SubscriptionEvent{
                .topic_id = topic,
                .proxy_id = self.config.config.proxy_id orelse "unknown",
                .subscriber_count = @as(u32, @intCast(subscribers.items.len)),
                .timestamp = std.time.timestamp(),
            };

            // Add to subscription events
            try self.subscription_events.append(self.allocator, event);
        } else {
            return error.NotSubscribed;
        }

        std.debug.print("Successfully unsubscribed from topic\n", .{});
    }

    // Broadcast a message to all connections subscribed to a topic
    pub fn broadcastToTopic(self: *ConnectionPool, topic: [16]u8, event: SSEEvent) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Broadcasting message to topic: {any}\n", .{topic});

        // Get all subscribers for the topic
        const subscribers = self.topic_subscribers.get(topic) orelse return;

        // Send the event to each subscriber
        for (subscribers.items) |conn_id| {
            if (self.connections.getPtr(conn_id)) |conn| {
                // Add event to connection's message queue
                // conn.message_queue.enqueue(event) catch |err| {
                //     std.debug.print("Error enqueueing message for connection {}: {}\n", .{ conn_id, err });
                //     continue;
                // };

                // Update connection statistics
                conn.messages_sent += 1;
                conn.bytes_sent += @as(u64, @intCast(event.data.len));
                conn.last_message_timestamp = std.time.timestamp();

                // Update global metrics
                self.metrics.messages_sent += 1;
                self.metrics.bytes_sent += @as(u64, @intCast(event.data.len));

                std.debug.print("Message sent to connection: {}\n", .{conn_id});
            }
        }

        std.debug.print("Message broadcasted to {} subscribers\n", .{subscribers.items.len});
    }

    // Clean up expired connections
    pub fn cleanupExpiredConnections(self: *ConnectionPool) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Cleaning up expired connections\n", .{});

        // Iterate through connections and remove expired ones
        var it = self.connections.iterator();
        while (it.next()) |entry| {
            const conn_id = entry.key_ptr.*;
            const conn = entry.value_ptr.*;

            // Check if connection has expired
            const now = std.time.timestamp();
            const elapsed = now - conn.last_activity;
            if (elapsed > conn.connection_timeout_sec) {
                std.debug.print("Connection {} has expired, removing\n", .{conn_id});
                try self.removeConnection(conn_id);
                self.metrics.connection_errors += 1;
            }
        }

        std.debug.print("Expired connection cleanup completed\n", .{});
    }

    // Get a connection by ID
    pub fn getConnection(self: *const ConnectionPool, conn_id: u64) ?*const Connection {
        if (!self.running) {
            return null;
        }

        return self.connections.get(conn_id);
    }

    // Get all subscribers for a topic
    pub fn getSubscribersForTopic(self: *const ConnectionPool, topic: [16]u8) ![]u64 {
        if (!self.running) {
            return error.NotRunning;
        }

        const subscribers = self.topic_subscribers.get(topic) orelse return &[_]u64{};

        // Allocate array for subscriber IDs
        const count = subscribers.items.len;
        const result = try self.allocator.alloc(u64, count);

        // Copy subscriber IDs
        @memcpy(result, subscribers.items);

        return result;
    }

    // Get the count of active connections
    pub fn getActiveConnectionCount(self: *const ConnectionPool) usize {
        if (!self.running) {
            return 0;
        }

        return self.connections.count();
    }

    // Get the count of subscribers for a topic
    pub fn getSubscriberCountForTopic(self: *const ConnectionPool, topic: [16]u8) usize {
        if (!self.running) {
            return 0;
        }

        const subscribers = self.topic_subscribers.get(topic) orelse return 0;
        return subscribers.items.len;
    }
};