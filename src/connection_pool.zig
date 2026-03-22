const std = @import("std");
const HTTPServer = @import("http_server.zig");

// ConnectionId uniquely identifies a client connection
pub const ConnectionId = u64;

// TopicId represents a UUID-based topic
pub const TopicId = [16]u8;

// ConnectionState represents the state of a connection
pub const ConnectionState = enum {
    connecting,
    authenticated,
    active,
    closing,
};

// Connection represents a client connection
pub const Connection = struct {
    id: ConnectionId,
    topic_uuid: TopicId,
    // writer: std.net.Stream.Writer, // We'll implement this later
    jwt_hash: [32]u8,
    created_at: i64,
    last_activity: i64,
    // message_queue: RingBuffer(SSEEvent), // We'll implement this later
    state: ConnectionState,
};

// SubscriberSet represents a set of connection IDs
pub const SubscriberSet = std.AutoHashMap(ConnectionId, void);

// ConnectionMetrics tracks connection-related metrics
pub const ConnectionMetrics = struct {
    active_connections: usize = 0,
    total_connections: usize = 0,
    connection_errors: usize = 0,

    pub fn init() ConnectionMetrics {
        return ConnectionMetrics{
            .active_connections = 0,
            .total_connections = 0,
            .connection_errors = 0,
        };
    }
};

// ConnectionPool manages active client connections
pub const ConnectionPool = struct {
    allocator: std.mem.Allocator,
    connections: std.AutoHashMap(ConnectionId, Connection),
    topic_subscribers: std.AutoHashMap(TopicId, SubscriberSet),
    metrics: ConnectionMetrics,

    pub fn init(allocator: std.mem.Allocator) ConnectionPool {
        return ConnectionPool{
            .allocator = allocator,
            .connections = std.AutoHashMap(ConnectionId, Connection).init(allocator),
            .topic_subscribers = std.AutoHashMap(TopicId, SubscriberSet).init(allocator),
            .metrics = ConnectionMetrics.init(),
        };
    }

    // Deinitialize the connection pool
    pub fn deinit(self: *ConnectionPool) void {
        // Clean up topic subscribers
        var topic_it = self.topic_subscribers.iterator();
        while (topic_it.next()) |entry| {
            entry.value_ptr.deinit();
        }
        self.topic_subscribers.deinit();
        
        // Clean up connections
        self.connections.deinit();
    }

    // Add a new connection to the pool
    pub fn addConnection(self: *ConnectionPool, conn: Connection) !ConnectionId {
        try self.connections.put(conn.id, conn);
        self.metrics.active_connections += 1;
        return conn.id;
    }

    // Remove a connection from the pool
    pub fn removeConnection(self: *ConnectionPool, conn_id: ConnectionId) !void {
        if (self.connections.fetchRemove(conn_id)) |entry| {
            // Remove connection from topic subscribers
            const topic = entry.value.topic_uuid;
            if (self.topic_subscribers.getPtr(topic)) |subscribers| {
                _ = subscribers.remove(conn_id);
                // If no more subscribers for this topic, remove the set
                if (subscribers.count() == 0) {
                    _ = self.topic_subscribers.remove(topic);
                }
            }
            self.metrics.active_connections -= 1;
        } else {
            return error.ConnectionNotFound;
        }
    }

    // Subscribe a connection to a topic
    pub fn subscribeToTopic(self: *ConnectionPool, conn_id: ConnectionId, topic: TopicId) !void {
        // Verify connection exists
        const conn = self.connections.getPtr(conn_id) orelse return error.ConnectionNotFound;
        
        // Update connection's topic
        const old_topic = conn.topic_uuid;
        conn.topic_uuid = topic;
        
        // Remove from old topic subscribers if different
        if (!std.mem.eql(u8, &old_topic, &topic)) {
            if (self.topic_subscribers.getPtr(old_topic)) |old_subscribers| {
                _ = old_subscribers.remove(conn_id);
                // If no more subscribers for old topic, remove the set
                if (old_subscribers.count() == 0) {
                    _ = self.topic_subscribers.remove(old_topic);
                }
            }
        }
        
        // Add to new topic subscribers
        const get_or_put_result = try self.topic_subscribers.getOrPut(topic);
        if (!get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.* = SubscriberSet.init(self.allocator);
        }
        try get_or_put_result.value_ptr.put(conn_id, {});
    }

    // Get all subscribers for a topic
    pub fn getSubscribersForTopic(self: *ConnectionPool, topic: TopicId) ![]ConnectionId {
        const subscribers = self.topic_subscribers.get(topic) orelse return &[_]ConnectionId{};
        
        // Allocate array for subscriber IDs
        const count = subscribers.count();
        const result = try self.allocator.alloc(ConnectionId, count);
        
        // Copy subscriber IDs
        var i: usize = 0;
        var it = subscribers.keyIterator();
        while (it.next()) |conn_id| {
            result[i] = conn_id.*;
            i += 1;
        }
        
        return result;
    }

    // Broadcast a message to all connections subscribed to a topic
    pub fn broadcastToTopic(self: *ConnectionPool, topic: TopicId, event: HTTPServer.SSEEvent) !void {
        _ = self;
        _ = topic;
        _ = event;
        // TODO: Implement message broadcasting to topic subscribers
        // This would involve:
        // 1. Getting all subscribers for the topic
        // 2. Sending the event to each subscriber's connection
        // 3. Handling any errors during message sending
    }

    // Clean up expired connections
    pub fn cleanupExpiredConnections(self: *ConnectionPool) !void {
        _ = self;
        // TODO: Implement connection cleanup logic
        // This would involve:
        // 1. Iterating through connections
        // 2. Checking if any have expired based on last_activity
        // 3. Removing expired connections
    }
};