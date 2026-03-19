# Connection Pool Manager

## Overview

The Connection Pool Manager is responsible for tracking active client connections, managing topic subscriptions per connection, handling connection cleanup and timeouts, and providing efficient topic-to-connections mapping.

## Responsibilities

- Track active client connections
- Manage topic subscriptions per connection
- Handle connection cleanup and timeouts
- Provide efficient topic-to-connections mapping

## Data Structures

```zig
const Connection = struct {
    id: ConnectionId,               // UUID v4
    topic_uuid: TopicId,           // Client's subscribed topic
    writer: std.net.Stream.Writer,
    jwt_hash: [32]u8,              // For verification caching
    created_at: i64,
    last_activity: i64,
    message_queue: RingBuffer(SSEEvent),
    state: ConnectionState,         // connecting, authenticated, active, closing
};

const ConnectionPool = struct {
    connections: ConcurrentHashMap(ConnectionId, Connection),
    topic_subscribers: ConcurrentHashMap(TopicId, SubscriberSet),
    metrics: ConnectionMetrics,
};
```

## API Methods

```zig
pub const ConnectionPool = struct {
    pub async fn addConnection(conn: Connection) !ConnectionId;
    pub async fn removeConnection(conn_id: ConnectionId) !void;
    pub async fn subscribeToTopic(conn_id: ConnectionId, topic: TopicId) !void;
    pub async fn getSubscribersForTopic(topic: TopicId) ![]ConnectionId;
    pub async fn broadcastToTopic(topic: TopicId, event: SSEEvent) !void;
    pub async fn cleanupExpiredConnections() !void;
};
```

## Implementation Details

### Connection Management

The Connection Pool Manager maintains two primary data structures:

1. **connections**: A concurrent hash map that maps ConnectionId to Connection objects
2. **topic_subscribers**: A concurrent hash map that maps TopicId to sets of ConnectionIds

This dual structure allows for efficient lookup of connections by ID and efficient lookup of all subscribers to a topic.

### Connection Lifecycle

1. **Adding Connections**: When a new connection is established by the HTTP Server, it's added to the pool
2. **Removing Connections**: Connections are removed when they close or time out
3. **Subscription Management**: Connections can subscribe to topics, which updates the topic_subscribers mapping
4. **Cleanup**: A periodic cleanup process removes expired connections

### Message Broadcasting

The `broadcastToTopic` method efficiently sends messages to all connections subscribed to a specific topic by:
1. Looking up the subscriber set for the topic
2. Iterating through the connections and sending the message to each

## Performance Considerations

- Uses concurrent data structures to support high-concurrency access
- Implements efficient lookup patterns for both connection and topic operations
- Uses ring buffers for per-connection message queuing to handle backpressure
- Implements periodic cleanup to prevent memory leaks

## Error Handling

- Gracefully handles connection failures and removes stale connections
- Implements proper error propagation for failed operations
- Logs errors for monitoring and debugging purposes