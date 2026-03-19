# NNG Topic Router

## Overview

The NNG Topic Router is responsible for establishing NNG mesh connectivity with other proxies, subscribing to relevant topics based on local subscribers, publishing messages to topic-based channels, and handling connection failures and reconnections.

## Responsibilities

- Establish NNG mesh connectivity with other proxies
- Subscribe to relevant topics based on local subscribers
- Publish messages to topic-based channels
- Handle connection failures and reconnections

## Configuration

```zig
const NNGConfig = struct {
    proxy_id: ProxyId,                    // Unique identifier for this proxy
    listen_addresses: [][]const u8,       // ["tcp://*:5555", "ipc://proxy1.sock"]
    peer_addresses: [][]const u8,         // ["tcp://proxy2:5555", "tcp://proxy3:5555"]
    pub_buffer_size: u32,                 // 64KB
    sub_buffer_size: u32,                 // 128KB
    reconnect_interval_ms: u32,           // 5000 (5 seconds)
    heartbeat_interval_sec: u32,          // 30
    message_batch_size: u32,              // 100 messages
    message_batch_timeout_ms: u32,        // 50ms
};
```

## Message Format

```zig
const NNGMessage = struct {
    version: u8,                    // Protocol version
    message_type: MessageType,      // data, heartbeat, gossip
    topic_id: TopicId,             // Target topic UUID
    source_proxy: ProxyId,         // Origin proxy
    timestamp: i64,                // Unix timestamp
    payload: []const u8,           // JSON data or gossip payload
    checksum: u32,                 // CRC32 for integrity
};

const MessageType = enum { data, heartbeat, gossip, sync_request, sync_response };
```

## API Methods

```zig
pub const TopicRouter = struct {
    pub async fn start(config: NNGConfig) !void;
    pub async fn stop() !void;
    pub async fn subscribeToTopic(topic: TopicId) !void;
    pub async fn unsubscribeFromTopic(topic: TopicId) !void;
    pub async fn publishToTopic(topic: TopicId, data: []const u8) !void;
    pub async fn broadcastHeartbeat() !void;
    pub fn getConnectedPeers() []ProxyId;
};
```

## Implementation Details

### Mesh Topology

The NNG Topic Router implements a fully connected mesh topology where each proxy maintains connections to all other proxies in the network. This design ensures:

- No single point of failure
- Direct routing between any two proxies
- Efficient message propagation

### Topic Subscription Management

The router dynamically manages topic subscriptions based on local subscriber interest:

1. When local connections subscribe to a topic, the router subscribes to that topic from its NNG connections
2. When all local connections unsubscribe from a topic, the router unsubscribes from that topic
3. This ensures messages are only received for topics with active local subscribers

### Message Publishing

When the system needs to publish a message to a topic:

1. The message is passed to the Topic Router
2. The router publishes the message to all connected peer proxies
3. Peer proxies deliver the message to their local subscribers

### Connection Management

The router handles connection establishment, failure detection, and reconnection:

1. **Initial Connection**: Establishes connections to all configured peer addresses
2. **Failure Detection**: Uses heartbeats to detect connection failures
3. **Reconnection**: Automatically attempts to reconnect to failed peers at configurable intervals
4. **Graceful Degradation**: Continues operating with partial mesh connectivity

## Performance Considerations

- Message batching reduces network overhead
- Configurable buffer sizes optimize memory usage
- Heartbeats maintain connection health
- Efficient topic-based pub/sub reduces unnecessary message processing

## Error Handling

- Automatic reconnection with exponential backoff
- Heartbeat-based failure detection
- Graceful degradation during partial connectivity
- Proper error logging for monitoring and debugging