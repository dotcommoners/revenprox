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

const RingBuffer = struct {
    buffer: []SSEEvent,
    capacity: usize,
    head: usize,
    tail: usize,
    count: usize,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, capacity: usize) !RingBuffer {
        const buf = try allocator.alloc(SSEEvent, capacity);
        @memset(buf, undefined);
        return .{ .buffer = buf, .capacity = capacity, .head = 0, .tail = 0, .count = 0, .allocator = allocator };
    }

    pub fn deinit(self: *RingBuffer) void {
        self.allocator.free(self.buffer);
    }

    pub fn enqueue(self: *RingBuffer, ev: SSEEvent) !void {
        if (self.count == self.capacity) return error.BufferFull;
        self.buffer[self.tail] = ev;
        self.tail = (self.tail + 1) % self.capacity;
        self.count += 1;
    }

    pub fn dequeue(self: *RingBuffer) !SSEEvent {
        if (self.count == 0) return error.BufferEmpty;
        const ev = self.buffer[self.head];
        self.head = (self.head + 1) % self.capacity;
        self.count -= 1;
        return ev;
    }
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
    queue_dropped: u64 = 0,
    queue_overflow_disconnects: u64 = 0,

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
            .queue_dropped = 0,
            .queue_overflow_disconnects = 0,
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
    topic_subscribers: std.AutoHashMap([16]u8, std.ArrayListUnmanaged(u64)),
    // Subscription events for gossip
    subscription_events: std.ArrayListUnmanaged(SubscriptionEvent),
    // Metrics
    metrics: ConnectionMetrics,
    // Running state
    running: bool,
    // Next connection ID
    next_connection_id: u64,
    // Cleanup timer
    cleanup_timer: ?std.Thread = null,
    // Cleanup thread running flag (atomic for thread safety)
    cleanup_thread_running: std.atomic.Value(bool) = std.atomic.Value(bool).init(false),
    // Per-connection event queues
    queues: std.AutoHashMap(u64, RingBuffer),
    // Mutex for concurrent access
    mu: std.Thread.Mutex = .{},
    // Condition variable for event-driven SSE delivery
    event_cond: std.Thread.Condition = .{},
    event_mutex: std.Thread.Mutex = .{},
    // Router callbacks
    callback_ctx: ?*anyopaque = null,
    on_subscribe: ?*const fn(*anyopaque, [16]u8) anyerror!void = null,
    on_unsubscribe: ?*const fn(*anyopaque, [16]u8) anyerror!void = null,
    on_broadcast: ?*const fn(*anyopaque, [16]u8, SSEEvent) anyerror!void = null,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) ConnectionPool {
        return ConnectionPool{
            .allocator = allocator,
            .config = config,
            .connections = std.AutoHashMap(u64, Connection).init(allocator),
            .topic_subscribers = std.AutoHashMap([16]u8, std.ArrayListUnmanaged(u64)).init(allocator),
            .subscription_events = std.ArrayListUnmanaged(SubscriptionEvent){ .items = &[_]SubscriptionEvent{}, .capacity = 0 },
            .metrics = ConnectionMetrics.init(),
            .running = false,
            .next_connection_id = 1,
            .queues = std.AutoHashMap(u64, RingBuffer).init(allocator),
        };
    }

    // Deinitialize the connection pool
    pub fn deinit(self: *ConnectionPool) void {
        // Clean up connections
        var qi = self.queues.iterator();
        while (qi.next()) |entry| {
            var rb = entry.value_ptr.*;
            rb.deinit();
        }
        self.queues.deinit();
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
        self.subscription_events = std.ArrayListUnmanaged(SubscriptionEvent){ .items = &[_]SubscriptionEvent{}, .capacity = 0 };

        // Start connection cleanup timer
        self.cleanup_thread_running.store(true, .seq_cst);
        self.cleanup_timer = try std.Thread.spawn(.{}, cleanupLoop, .{self});
        // Note: Don't detach - we'll join in stop()

        self.running = true;
        std.debug.print("Connection pool started successfully\n", .{});
    }

    // Set router callbacks
    pub fn setRouterCallbacks(
        self: *ConnectionPool,
        ctx: ?*anyopaque,
        on_sub: ?*const fn(*anyopaque, [16]u8) anyerror!void,
        on_unsub: ?*const fn(*anyopaque, [16]u8) anyerror!void,
        on_bcast: ?*const fn(*anyopaque, [16]u8, SSEEvent) anyerror!void,
    ) void {
        self.callback_ctx = ctx;
        self.on_subscribe = on_sub;
        self.on_unsubscribe = on_unsub;
        self.on_broadcast = on_bcast;
    }

    // Stop the connection pool
    pub fn stop(self: *ConnectionPool) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping connection pool\n", .{});

        // Stop connection cleanup timer
        self.cleanup_thread_running.store(false, .seq_cst);

        // Wait for cleanup thread to finish
        if (self.cleanup_timer) |thread| {
            thread.join();
            self.cleanup_timer = null;
        }

        self.running = false;
        std.debug.print("Connection pool stopped\n", .{});
    }

    // Cleanup loop to periodically remove expired connections
    fn cleanupLoop(self: *ConnectionPool) void {
        const cleanup_interval = @min(30, self.config.config.http.connection_timeout_sec);
        var elapsed: u32 = 0;

        while (self.cleanup_thread_running.load(.seq_cst)) {
            // Sleep for 1 second at a time to check stop flag frequently
            std.posix.nanosleep(1, 0);
            elapsed += 1;

            // Run cleanup at configured interval
            if (elapsed >= cleanup_interval) {
                elapsed = 0;
                self.cleanupExpiredConnections() catch |err| {
                    std.debug.print("Error during connection cleanup: {}\n", .{err});
                };
            }
        }
    }

    // Add a new connection to the pool
    pub fn addConnection(self: *ConnectionPool, conn: Connection) !u64 {
        if (!self.running) {
            return error.NotRunning;
        }

        self.mu.lock();
        defer self.mu.unlock();

        // Assign a unique ID to the connection
        const conn_id = self.next_connection_id;
        self.next_connection_id += 1;

        // Add the connection to the pool
        try self.connections.put(conn_id, conn);

        // Initialize queue for this connection
        const rb = try RingBuffer.init(self.allocator, conn.max_message_queue_size);
        try self.queues.put(conn_id, rb);

        // Update metrics
        self.metrics.active_connections += 1;
        self.metrics.total_connections += 1;

        std.debug.print("Added connection with ID: {}\n", .{conn_id});

        return conn_id;
    }

    // Remove a connection from the pool
    pub fn removeConnection(self: *ConnectionPool, conn_id: u64) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Removing connection with ID: {}\n", .{conn_id});

        self.mu.lock();

        // Remove the connection from the pool
        if (self.connections.fetchRemove(conn_id)) |entry| {
            // Clean up the queue for this connection
            if (self.queues.fetchRemove(conn_id)) |qentry| {
                var rb = qentry.value;
                rb.deinit();
            }

            // Remove connection from topic subscribers
            const topic = entry.value.topic_uuid;
            if (self.topic_subscribers.getPtr(topic)) |subscribers| {
                var idx_opt: ?usize = null;
                for (subscribers.items, 0..) |id, i| {
                    if (id == conn_id) {
                        idx_opt = i;
                        break;
                    }
                }
                if (idx_opt) |i| {
                    _ = subscribers.orderedRemove(i);
                }
                // If no more subscribers for this topic, remove the set
                if (subscribers.items.len == 0) {
                    _ = self.topic_subscribers.remove(topic);
                }
            }
            self.metrics.active_connections -= 1;
            self.mu.unlock();
        } else {
            self.mu.unlock();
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

        self.mu.lock();

        // Update local subscription count
        const get_or_put_result = try self.topic_subscribers.getOrPut(topic);
        if (!get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.* = std.ArrayListUnmanaged(u64){ .items = &[_]u64{}, .capacity = 0 };
        }
        try get_or_put_result.value_ptr.append(self.allocator, conn_id);

        // Create subscription event
        const event = SubscriptionEvent{
            .topic_id = topic,
            .proxy_id = self.config.config.proxy_id orelse "unknown",
            .subscriber_count = @as(u32, @intCast(get_or_put_result.value_ptr.items.len)),
            .timestamp = std.time.timestamp(),
        };

        // Add to subscription events
        try self.subscription_events.append(self.allocator, event);

        self.mu.unlock();

        // Notify router (outside of lock to avoid deadlock)
        if (self.on_subscribe) |cb| {
            cb(self.callback_ctx.?, topic) catch |err| {
                std.debug.print("Router subscribe callback error: {}\n", .{err});
            };
        }

        std.debug.print("Successfully subscribed to topic\n", .{});
    }

    // Unsubscribe from a topic
    pub fn unsubscribeFromTopic(self: *ConnectionPool, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Unsubscribing from topic: {any}\n", .{topic});

        self.mu.lock();

        // Update local subscription count
        if (self.topic_subscribers.getPtr(topic)) |subscribers| {
            var idx_opt: ?usize = null;
            for (subscribers.items, 0..) |id, i| {
                if (id == conn_id) {
                    idx_opt = i;
                    break;
                }
            }
            if (idx_opt) |i| {
                _ = subscribers.orderedRemove(i);
            }
            const new_count: usize = subscribers.items.len;
            if (new_count == 0) {
                _ = self.topic_subscribers.remove(topic);
            }

            // Create subscription event
            const event = SubscriptionEvent{
                .topic_id = topic,
                .proxy_id = self.config.config.proxy_id orelse "unknown",
                .subscriber_count = @as(u32, @intCast(new_count)),
                .timestamp = std.time.timestamp(),
            };

            // Add to subscription events
            try self.subscription_events.append(self.allocator, event);

            self.mu.unlock();

            // Notify router (outside of lock to avoid deadlock)
            if (self.on_unsubscribe) |cb| {
                cb(self.callback_ctx.?, topic) catch |err| {
                    std.debug.print("Router unsubscribe callback error: {}\n", .{err});
                };
            }
        } else {
            self.mu.unlock();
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
        var to_disconnect = std.ArrayListUnmanaged(u64){ .items = &[_]u64{}, .capacity = 0 };
        defer to_disconnect.deinit(self.allocator);

        self.mu.lock();
        const subscribers = self.topic_subscribers.get(topic) orelse {
            self.mu.unlock();
            return;
        };

        // Send the event to each subscriber
        for (subscribers.items) |conn_id| {
            if (self.connections.getPtr(conn_id)) |conn| {
                // Add event to connection's message queue
                if (self.queues.getPtr(conn_id)) |q| {
                    if (q.enqueue(event)) | _ | {} else |_| {
                        switch (self.config.config.http.backpressure_policy) {
                            .drop_newest => {
                                self.metrics.queue_dropped += 1;
                                continue;
                            },
                            .drop_oldest => {
                                _ = q.dequeue() catch {};
                                if (q.enqueue(event)) |_| {} else |_| {
                                    self.metrics.queue_dropped += 1;
                                    continue;
                                }
                            },
                            .disconnect => {
                                self.metrics.queue_overflow_disconnects += 1;
                                try to_disconnect.append(self.allocator, conn_id);
                            },
                        }
                    }
                }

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
        self.mu.unlock();

        // Signal waiting SSE delivery threads that events are available
        self.event_cond.broadcast();

        // Disconnect overflowed connections
        for (to_disconnect.items) |cid| {
            self.removeConnection(cid) catch {};
        }

        // Publish event via router if configured
        if (self.on_broadcast) |cb| {
            cb(self.callback_ctx.?, topic, event) catch |err| {
                std.debug.print("Router broadcast callback error: {}\n", .{err});
            };
        }
    }

    // Clean up expired connections
    pub fn cleanupExpiredConnections(self: *ConnectionPool) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Cleaning up expired connections\n", .{});

        // Collect expired connection IDs first (to avoid modifying during iteration)
        var to_remove: std.ArrayList(u64) = .empty;
        defer to_remove.deinit(self.allocator);

        self.mu.lock();
        const now = std.time.timestamp();
        var it = self.connections.iterator();
        while (it.next()) |entry| {
            const conn_id = entry.key_ptr.*;
            const conn = entry.value_ptr.*;

            // Check if connection has expired
            const elapsed = now - conn.last_activity;
            if (elapsed > conn.connection_timeout_sec) {
                std.debug.print("Connection {} has expired, marking for removal\n", .{conn_id});
                to_remove.append(self.allocator, conn_id) catch continue;
            }
        }
        self.mu.unlock();

        // Remove expired connections outside of iteration
        for (to_remove.items) |conn_id| {
            self.removeConnection(conn_id) catch {};
            self.metrics.connection_errors += 1;
        }

        std.debug.print("Expired connection cleanup completed, removed {} connections\n", .{to_remove.items.len});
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

// Convenience free functions for external callers avoiding method-call sugar quirks
pub fn addConnection(pool: *ConnectionPool, conn: Connection) !u64 {
    if (!pool.running) return error.NotRunning;

    // Assign a unique ID to the connection
    pool.mu.lock();
    const conn_id = pool.next_connection_id;
    pool.next_connection_id += 1;

    // Add the connection to the pool
    try pool.connections.put(conn_id, conn);
    // Initialize queue for this connection
    const rb = try RingBuffer.init(pool.allocator, conn.max_message_queue_size);
    try pool.queues.put(conn_id, rb);

    // Update metrics
    pool.metrics.active_connections += 1;
    pool.metrics.total_connections += 1;

    std.debug.print("Added connection with ID: {}\n", .{conn_id});
    pool.mu.unlock();
    return conn_id;
}

pub fn removeConnection(pool: *ConnectionPool, conn_id: u64) !void {
    if (!pool.running) return error.NotRunning;

    std.debug.print("Removing connection with ID: {}\n", .{conn_id});

    pool.mu.lock();
    if (pool.connections.fetchRemove(conn_id)) |entry| {
        const topic = entry.value.topic_uuid;
        if (pool.queues.fetchRemove(conn_id)) |qentry| {
            var rb = qentry.value;
            rb.deinit();
        }
        if (pool.topic_subscribers.getPtr(topic)) |subscribers| {
            var idx: ?usize = null;
            for (subscribers.items, 0..) |id, i| {
                if (id == conn_id) { idx = i; break; }
            }
            if (idx) |i| {
                _ = subscribers.orderedRemove(i);
            }
            if (subscribers.items.len == 0) {
                _ = pool.topic_subscribers.remove(topic);
            }
        }
        pool.metrics.active_connections -= 1;
        pool.mu.unlock();
    } else {
        pool.mu.unlock();
        return error.ConnectionNotFound;
    }

    std.debug.print("Removed connection with ID: {}\n", .{conn_id});
}

pub fn subscribeToTopic(pool: *ConnectionPool, conn_id: u64, topic: [16]u8) !void {
    if (!pool.running) return error.NotRunning;

    std.debug.print("Subscribing to topic: {any}\n", .{topic});

    pool.mu.lock();
    const get_or_put_result = try pool.topic_subscribers.getOrPut(topic);
    if (!get_or_put_result.found_existing) {
        get_or_put_result.value_ptr.* = std.ArrayListUnmanaged(u64){ .items = &[_]u64{}, .capacity = 0 };
    }
    try get_or_put_result.value_ptr.append(pool.allocator, conn_id);

    const event = SubscriptionEvent{
        .topic_id = topic,
        .proxy_id = pool.config.config.proxy_id orelse "unknown",
        .subscriber_count = @as(u32, @intCast(get_or_put_result.value_ptr.items.len)),
        .timestamp = std.time.timestamp(),
    };
    try pool.subscription_events.append(pool.allocator, event);
    pool.mu.unlock();

    std.debug.print("Successfully subscribed to topic\n", .{});
}

pub fn popEvent(pool: *ConnectionPool, conn_id: u64) !?SSEEvent {
    pool.mu.lock();
    defer pool.mu.unlock();
    if (pool.queues.getPtr(conn_id)) |q| {
        const ev = q.dequeue() catch return null;
        return ev;
    }
    return error.ConnectionNotFound;
}
