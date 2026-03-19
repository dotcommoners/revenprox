# Gossip Protocol

## Overview

The Gossip Protocol is used for distributed state synchronization between SSE proxy instances. It enables efficient detection and resolution of state differences across the mesh network using a two-phase approach.

## Protocol Phases

### Phase 1: Lightweight Exchange

Performed periodically (default: every 30 seconds):

1. Each proxy sends bloom filter + merkle root to random subset of peers
2. Peers compare merkle roots to detect state differences  
3. If roots differ, initiate Phase 2

#### Gossip Message Flow

```
Proxy A                           Proxy B
   |                                 |
   |--- GossipMessage(bloom,root) -->|
   |<-- GossipResponse(bloom,root) ---|
   |                                 |
```

### Phase 2: Detailed Synchronization

Performed on-demand when state differences are detected:

1. Request specific merkle tree branches that differ
2. Exchange subscription events with vector clocks
3. Resolve conflicts using causal ordering
4. Update local state and rebuild merkle tree

#### Sync Message Flow

```
Proxy A                           Proxy B
   |                                 |
   |--- SyncRequest(tree_path) ----->| (if roots differ)
   |<-- SyncResponse(events) --------|
   |                                 |
   |--- ConflictResolution --------->| (if needed)
   |<-- Acknowledgment --------------|
```

## Data Structures

### Gossip Message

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

### Sync Request

```zig
const SyncRequest = struct {
    message_type: MessageType.sync_request,
    source_proxy: ProxyId,
    tree_path: []MerkleTree.NodePath,
    timestamp: i64,
};
```

### Sync Response

```zig
const SyncResponse = struct {
    message_type: MessageType.sync_response,
    source_proxy: ProxyId,
    events: []SubscriptionEvent,
    vector_clock: VectorClock,
    timestamp: i64,
};
```

## Gossip Round Process

### 1. State Preparation

Before initiating a gossip round, each proxy:

1. Updates its bloom filter with current topic subscriptions
2. Rebuilds its merkle tree if threshold of changes is reached
3. Selects a random subset of peers to gossip with

### 2. Message Exchange

Each proxy exchanges gossip messages with selected peers:

1. Sends its current bloom filter and merkle root
2. Receives peer's bloom filter and merkle root
3. Compares merkle roots for differences

### 3. Difference Detection

If merkle roots differ:

1. Identify specific branches that differ
2. Determine if detailed synchronization is needed
3. Initiate Phase 2 if necessary

## Conflict Resolution

When conflicting subscription events are detected:

### 1. Vector Clock Comparison

Use vector clocks to establish causal ordering:

```zig
// If event A happened before event B
if (vectorClockA.happenedBefore(vectorClockB)) {
    // Accept event B, discard A
}

// If event B happened before event A
if (vectorClockB.happenedBefore(vectorClockA)) {
    // Accept event A, discard B
}
```

### 2. Deterministic Tie-breaking

For concurrent events (no causal relationship):

1. Compare subscriber counts (higher count wins)
2. Compare proxy IDs (lexicographically, lower ID wins)

### 3. State Update

After conflict resolution:

1. Update local subscription state
2. Rebuild bloom filter and merkle tree
3. Notify connection pool of subscription changes

## Performance Considerations

### Network Efficiency

- Bloom filters provide O(1) probabilistic set membership testing
- Merkle trees enable O(log n) state comparison
- Random peer selection reduces network load
- Configurable gossip interval balances consistency with overhead

### Memory Management

- Incremental merkle tree updates minimize recomputation
- Bloom filter sizing based on expected topic count
- Vector clock pruning to prevent unbounded growth
- Efficient serialization for message transmission

### Scalability

- Constant overhead per gossip round regardless of network size
- Parallel gossip with multiple peers
- Selective synchronization only for differing state
- Automatic adaptation to network conditions

## Error Handling

### Message Loss

- Automatic retransmission through periodic gossip
- State convergence guaranteed over multiple rounds
- No critical dependency on individual message delivery

### Network Partitions

- Continue operation in isolated partitions
- State divergence tolerated during partition
- Automatic reconciliation when partitions heal

### Proxy Failures

- Detection through heartbeat timeouts
- Removal from peer lists
- Redistribution of subscriptions

## Configuration Parameters

```zig
const DistributedStateConfig = struct {
    gossip_interval_sec: u32,              // 30 seconds
    bloom_filter_capacity: u32,            // 1_000_000 topics
    bloom_filter_fpr: f64,                 // 0.01 (1% false positive rate)
    vector_clock_cleanup_interval_sec: u32, // 3600 (1 hour)
    max_subscription_events: u32,          // 100_000
    merkle_tree_rebuild_threshold: u32,    // 1000 changes
    peer_timeout_sec: u32,                 // 180 seconds
};
```

### Tuning Guidelines

- **Gossip Interval**: Shorter for faster convergence, longer for less overhead
- **Bloom Filter FPR**: Lower for fewer false positives, higher for less memory
- **Merkle Rebuild Threshold**: Lower for more frequent updates, higher for less CPU