# Distributed State Manager

## Overview

The Distributed State Manager maintains subscription state across proxy mesh, implements gossip protocol for state synchronization, resolves conflicts using vector clocks, and provides efficient state queries using bloom filters and merkle trees.

## Responsibilities

- Maintain subscription state across proxy mesh
- Implement gossip protocol for state synchronization
- Resolve conflicts using vector clocks
- Provide efficient state queries using bloom filters and merkle trees

## Data Structures

```zig
const DistributedState = struct {
    proxy_id: ProxyId,
    local_subscriptions: HashMap(TopicId, u32, TopicContext, std.hash_map.default_max_load_percentage),
    subscription_events: ArrayList(SubscriptionEvent),
    topic_bloom: BloomFilter,
    state_tree: MerkleTree,
    peer_states: HashMap(ProxyId, PeerState, ProxyIdContext, std.hash_map.default_max_load_percentage),
    allocator: Allocator,
};
```

## Configuration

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

## API Methods

```zig
pub const DistributedState = struct {
    pub async fn start(config: DistributedStateConfig) !void;
    pub async fn subscribe(topic: TopicId) !void;
    pub async fn unsubscribe(topic: TopicId) !void;
    pub fn mightHaveSubscribers(topic: TopicId) bool;
    pub fn hasLocalSubscribers(topic: TopicId) bool;
    pub async fn gossipRound() !void;
    pub async fn syncWithPeer(peer_id: ProxyId) !void;
    pub fn getActiveTopicCount() u32;
    pub fn getPeerCount() u32;
};
```

## Implementation Details

### State Representation

The Distributed State Manager maintains several data structures to efficiently represent and query the distributed state:

1. **Local Subscriptions**: A hash map tracking topics and subscriber counts on this proxy
2. **Subscription Events**: A log of subscription changes with vector timestamps
3. **Topic Bloom Filter**: A probabilistic data structure for quick negative lookups
4. **State Merkle Tree**: A cryptographic hash tree for efficient state comparison
5. **Peer States**: Information about the state of other proxies in the mesh

### Gossip Protocol

The manager implements a two-phase gossip protocol for state synchronization:

#### Phase 1: Lightweight Exchange (Every 30 seconds)
1. Each proxy sends bloom filter + merkle root to random subset of peers
2. Peers compare merkle roots to detect state differences  
3. If roots differ, initiate Phase 2

#### Phase 2: Detailed Synchronization (On-demand)
1. Request specific merkle tree branches that differ
2. Exchange subscription events with vector clocks
3. Resolve conflicts using causal ordering
4. Update local state and rebuild merkle tree

### Conflict Resolution

When conflicts are detected during state synchronization:

1. **Vector Clock Comparison**: Use vector clocks to establish causal ordering
2. **Deterministic Tie-breaking**: Higher subscriber count wins in case of concurrent updates
3. **Proxy ID Comparison**: Use proxy ID as final tie-breaker
4. **Event Log Reconciliation**: Maintain audit trail of all state changes

### Efficient Queries

The manager provides two methods for efficient state queries:

1. **mightHaveSubscribers()**: Uses the bloom filter for O(1) negative lookups
2. **hasLocalSubscribers()**: Checks the local subscription map for definitive answers

## Performance Considerations

- Bloom filters provide O(1) probabilistic negative lookups
- Merkle trees enable efficient state comparison with O(log n) complexity
- Vector clocks enable conflict detection and resolution
- Periodic cleanup prevents unbounded memory growth
- Configurable thresholds balance accuracy and performance

## Error Handling

- Graceful handling of network partitions
- Conflict resolution during partition healing
- Proper error logging for monitoring and debugging
- Automatic recovery from transient failures