const std = @import("std");
const ConfigManager = @import("config.zig");

// ConnectionState represents the state of a client connection
pub const ConnectionState = enum {
    connecting,
    authenticated,
    active,
    closing,
    closed,
};

// Connection represents a client connection
pub const Connection = struct {
    id: u64,
    topic_uuid: [16]u8,
    writer: std.net.Stream.Writer,
    jwt_hash: [32]u8,
    created_at: i64,
    last_activity: i64,
    message_queue: RingBuffer(SSEEvent),
    state: ConnectionState,
    // Additional connection metadata
    user_agent: []const u8,
    remote_address: []const u8,
    // Connection statistics
    messages_sent: u64,
    bytes_sent: u64,
    last_message_timestamp: i64,
    // Connection limits
    max_message_queue_size: u32,
    message_queue_size: u32,
    // Connection timeout settings
    connection_timeout_sec: u32,
    keepalive_interval_sec: u32,
    // Thread pool information
    thread_pool_size: u32,

    pub fn init(
        allocator: std.mem.Allocator,
        id: u64,
        topic_uuid: [16]u8,
        writer: std.net.Stream.Writer,
        jwt_hash: [32]u8,
        user_agent: []const u8,
        remote_address: []const u8,
        max_message_queue_size: u32,
        connection_timeout_sec: u32,
        keepalive_interval_sec: u32,
        thread_pool_size: u32,
    ) Connection {
        const now = std.time.timestamp();
        const message_queue = RingBuffer(SSEEvent).init(allocator, max_message_queue_size);
        
        return Connection{
            .id = id,
            .topic_uuid = topic_uuid,
            .writer = writer,
            .jwt_hash = jwt_hash,
            .created_at = now,
            .last_activity = now,
            .message_queue = message_queue,
            .state = .connecting,
            .user_agent = user_agent,
            .remote_address = remote_address,
            .messages_sent = 0,
            .bytes_sent = 0,
            .last_message_timestamp = now,
            .max_message_queue_size = max_message_queue_size,
            .message_queue_size = 0,
            .connection_timeout_sec = connection_timeout_sec,
            .keepalive_interval_sec = keepalive_interval_sec,
            .thread_pool_size = thread_pool_size,
        };
    }

    pub fn deinit(self: *Connection, allocator: std.mem.Allocator) void {
        self.message_queue.deinit(allocator);
        allocator.free(self.user_agent);
        allocator.free(self.remote_address);
    }
};

// RingBuffer represents a ring buffer for message queuing
pub const RingBuffer = struct {
    buffer: []SSEEvent,
    capacity: usize,
    head: usize,
    tail: usize,
    count: usize,
    allocator: std.mem.Allocator,

    pub fn init(allocator: std.mem.Allocator, capacity: usize) RingBuffer {
        const buffer = allocator.alloc(SSEEvent, capacity) catch unreachable;
        @memset(buffer, undefined);
        
        return RingBuffer{
            .buffer = buffer,
            .capacity = capacity,
            .head = 0,
            .tail = 0,
            .count = 0,
            .allocator = allocator,
        };
    }

    pub fn deinit(self: *RingBuffer) void {
        self.allocator.free(self.buffer);
    }

    // Enqueue an item
    pub fn enqueue(self: *RingBuffer, item: SSEEvent) !void {
        if (self.count == self.capacity) {
            return error.BufferFull;
        }

        self.buffer[self.tail] = item;
        self.tail = (self.tail + 1) % self.capacity;
        self.count += 1;
    }

    // Dequeue an item
    pub fn dequeue(self: *RingBuffer) !SSEEvent {
        if (self.count == 0) {
            return error.BufferEmpty;
        }

        const item = self.buffer[self.head];
        self.head = (self.head + 1) % self.capacity;
        self.count -= 1;
        return item;
    }

    // Check if the buffer is empty
    pub fn isEmpty(self: *const RingBuffer) bool {
        return self.count == 0;
    }

    // Check if the buffer is full
    pub fn isFull(self: *const RingBuffer) bool {
        return self.count == self.capacity;
    }

    // Get the current size of the buffer
    pub fn size(self: *const RingBuffer) usize {
        return self.count;
    }

    // Get the capacity of the buffer
    pub fn getCapacity(self: *const RingBuffer) usize {
        return self.capacity;
    }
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
    // Connection metrics
    metrics: ConnectionMetrics,
    // Running state
    running: bool,
    // Next connection ID
    next_connection_id: u64,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) ConnectionPool {
        return ConnectionPool{
            .allocator = allocator,
            .config = config,
            .connections = std.AutoHashMap(u64, Connection).init(allocator),
            .topic_subscribers = std.AutoHashMap([16]u8, std.ArrayList(u64)).init(allocator),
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
    }

    // Start the connection pool
    pub fn start(self: *ConnectionPool) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting connection pool\n", .{});

        // Initialize connection cleanup timer
        // This would start a timer to periodically clean up expired connections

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

        self.running = false;
        std.debug.print("Connection pool stopped\n", .{});
    }

    // Add a new connection to the pool
    pub fn addConnection(self: *ConnectionPool, conn: Connection) !u64 {
        if (!self.running) {
            return error.NotRunning;
        }

        // Assign a unique ID to the connection
        const conn_id = self.next_connection_id;
        self.next_connection_id += 1;

        // Add the connection to the pool
        try self.connections.put(conn_id, conn);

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

        // Remove the connection from the pool
        if (self.connections.fetchRemove(conn_id)) |entry| {
            // Remove connection from topic subscribers
            const topic = entry.value.topic_uuid;
            if (self.topic_subscribers.getPtr(topic)) |subscribers| {
                // Remove conn_id from subscribers list
                var i: usize = 0;
                while (i < subscribers.items.len) : (i += 1) {
                    if (subscribers.items[i] == conn_id) {
                        _ = subscribers.orderedRemove(i);
                        break;
                    }
                }
                // If no more subscribers for this topic, remove the set
                if (subscribers.items.len == 0) {
                    _ = self.topic_subscribers.remove(topic);
                }
            }

            // Update metrics
            self.metrics.active_connections -= 1;

            std.debug.print("Removed connection with ID: {}\n", .{conn_id});
        } else {
            return error.ConnectionNotFound;
        }
    }

    // Get a connection by ID
    pub fn getConnection(self: *const ConnectionPool, conn_id: u64) ?*const Connection {
        if (!self.running) {
            return null;
        }

        return self.connections.get(conn_id);
    }

    // Get a mutable connection by ID
    pub fn getConnectionMut(self: *ConnectionPool, conn_id: u64) ?*Connection {
        if (!self.running) {
            return null;
        }

        return self.connections.getPtr(conn_id);
    }

    // Subscribe a connection to a topic
    pub fn subscribeToTopic(self: *ConnectionPool, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        // Verify connection exists
        const conn = self.connections.getPtr(conn_id) orelse return error.ConnectionNotFound;

        // Update connection's topic
        const old_topic = conn.topic_uuid;
        conn.topic_uuid = topic;

        // Remove from old topic subscribers if different
        if (!std.mem.eql(u8, &old_topic, &topic)) {
            if (self.topic_subscribers.getPtr(old_topic)) |old_subscribers| {
                // Remove conn_id from old subscribers list
                var i: usize = 0;
                while (i < old_subscribers.items.len) : (i += 1) {
                    if (old_subscribers.items[i] == conn_id) {
                        _ = old_subscribers.orderedRemove(i);
                        break;
                    }
                }
                // If no more subscribers for old topic, remove the set
                if (old_subscribers.items.len == 0) {
                    _ = self.topic_subscribers.remove(old_topic);
                }
            }
        }

        // Add to new topic subscribers
        const subscribers = try self.topic_subscribers.getOrPutValue(topic, std.ArrayList(u64).init(self.allocator));
        if (!subscribers.found_existing) {
            subscribers.value_ptr.* = std.ArrayList(u64).init(self.allocator);
        }
        try subscribers.value_ptr.append(conn_id);

        std.debug.print("Connection {} subscribed to topic: {any}\n", .{ conn_id, topic });
    }

    // Unsubscribe a connection from a topic
    pub fn unsubscribeFromTopic(self: *ConnectionPool, conn_id: u64, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        // Verify connection exists
        const conn = self.connections.getPtr(conn_id) orelse return error.ConnectionNotFound;

        // Update connection's topic
        conn.topic_uuid = [_]u8{0} ** 16; // Zero out topic

        // Remove from topic subscribers
        if (self.topic_subscribers.getPtr(topic)) |subscribers| {
            // Remove conn_id from subscribers list
            var i: usize = 0;
            while (i < subscribers.items.len) : (i += 1) {
                if (subscribers.items[i] == conn_id) {
                    _ = subscribers.orderedRemove(i);
                    break;
                }
            }
            // If no more subscribers for this topic, remove the set
            if (subscribers.items.len == 0) {
                _ = self.topic_subscribers.remove(topic);
            }
        }

        std.debug.print("Connection {} unsubscribed from topic: {any}\n", .{ conn_id, topic });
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

    // Broadcast a message to all connections subscribed to a topic
    pub fn broadcastToTopic(self: *ConnectionPool, topic: [16]u8, event: SSEEvent) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Broadcasting message to topic: {any}\n", .{topic});

        // Get all subscribers for the topic
        const subscribers = try self.getSubscribersForTopic(topic);
        defer self.allocator.free(subscribers);

        // Send the event to each subscriber
        for (subscribers) |conn_id| {
            if (self.connections.getPtr(conn_id)) |conn| {
                // Add event to connection's message queue
                conn.message_queue.enqueue(event) catch |err| {
                    std.debug.print("Error enqueueing message for connection {}: {}\n", .{ conn_id, err });
                    continue;
                };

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

        std.debug.print("Message broadcasted to {} subscribers\n", .{subscribers.len});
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

    // Get connection metrics
    pub fn getMetrics(self: *const ConnectionPool) ConnectionMetrics {
        if (!self.running) {
            return ConnectionMetrics.init();
        }

        return self.metrics;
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