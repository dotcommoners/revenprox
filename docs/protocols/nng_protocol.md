# NNG Mesh Protocol

## Overview

The NNG Mesh Protocol defines how SSE proxy instances communicate with each other to form a distributed mesh network. It uses the NNG (Nano Message Next Generation) library for reliable, high-performance messaging.

## Message Types

The protocol defines several message types for different purposes:

```zig
const MessageType = enum { 
    data, 
    heartbeat, 
    gossip, 
    sync_request, 
    sync_response 
};
```

## Message Format

All messages follow a standardized format:

```zig
const NNGMessage = struct {
    version: u8,                    // Protocol version
    message_type: MessageType,      // Type of message
    topic_id: TopicId,             // Target topic UUID
    source_proxy: ProxyId,         // Origin proxy
    timestamp: i64,                // Unix timestamp
    payload: []const u8,           // JSON data or gossip payload
    checksum: u32,                 // CRC32 for integrity
};
```

## Topic Subscription Message

Used to inform peers about topic subscription changes:

```zig
const TopicSubscription = struct {
    message_type: MessageType.subscribe,
    topic_id: TopicId,
    proxy_id: ProxyId,
    subscriber_count: u32,
    timestamp: i64,
};
```

## Data Message

Used to propagate events to subscribed topics:

```zig
const DataMessage = struct {
    message_type: MessageType.data,
    topic_id: TopicId,
    source_proxy: ProxyId,
    event_id: u64,
    timestamp: i64,
    payload: []const u8, // JSON data
};
```

## Gossip Message

Used for periodic state synchronization:

```zig
const GossipMessage = struct {
    message_type: MessageType.gossip,
    source_proxy: ProxyId,
    bloom_filter: BloomFilter,
    merkle_root: ?MerkleTree.Hash,
    peer_count: u32,
    timestamp: i64,
};
```

## Connection Establishment

### Listening

Each proxy listens on configured addresses:

```
tcp://*:5555
ipc://proxy1.sock
```

### Peer Discovery

Peers are discovered through configuration:

```
NNG_PEERS=tcp://proxy1:5555,tcp://proxy2:5555,tcp://proxy3:5555
```

## Message Exchange Patterns

### Publish/Subscribe

The primary pattern for event distribution:

1. Proxies subscribe to topics based on local subscriber interest
2. Events are published to topics
3. NNG automatically routes messages to interested peers

### Request/Reply

Used for synchronization operations:

1. Sync requests for detailed state information
2. Sync responses with state data

## Heartbeat Mechanism

Proxies periodically exchange heartbeat messages to maintain connection health:

```
Proxy A -> Proxy B: Heartbeat(timestamp=T1)
Proxy B -> Proxy A: Heartbeat(timestamp=T2)
```

Heartbeats help detect:
- Network connectivity issues
- Proxy failures
- Latency measurements

## Error Handling

### Message Validation

All received messages are validated:

1. Checksum verification for message integrity
2. Protocol version compatibility
3. Timestamp validation to prevent replay attacks
4. Payload format validation

### Connection Recovery

When connections are lost:

1. Automatic reconnection attempts with exponential backoff
2. Message buffering during reconnection
3. State resynchronization after reconnection

### Failure Detection

The protocol detects various failure modes:

1. **Network Partitions**: Detected through heartbeat timeouts
2. **Proxy Crashes**: Detected through heartbeat timeouts
3. **Network Latency**: Monitored through heartbeat intervals

## Performance Considerations

### Message Batching

Messages are batched to reduce network overhead:

- Configurable batch size (default: 100 messages)
- Configurable batch timeout (default: 50ms)
- Automatic flushing when batch is full

### Buffer Management

Configurable buffer sizes optimize memory usage:

- PUB buffer size (default: 64KB)
- SUB buffer size (default: 128KB)

### Connection Reuse

- Persistent connections between peers
- Multiplexing of multiple topics over single connections
- Efficient connection pooling

## Security Considerations

### Transport Security

- TLS encryption for network traffic
- Certificate-based authentication between proxies
- Secure key exchange for session encryption

### Message Security

- Message integrity through checksums
- Timestamp validation to prevent replay attacks
- Access control for topic subscriptions