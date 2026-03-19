# Supporting Data Structures

## Overview

The SSE Proxy System relies on several specialized data structures to achieve its performance and scalability goals. These include Bloom Filters for efficient set membership testing, Merkle Trees for state synchronization, Vector Clocks for conflict resolution, and Ring Buffers for efficient message queuing.

## Bloom Filter

### Purpose

A Bloom filter is a space-efficient probabilistic data structure used to test whether an element is a member of a set. It can yield false positives but never false negatives.

### Implementation Details

```zig
// In zig-bloom-filter library
const BloomFilter = struct {
    bit_array: []u8,
    hash_functions: []HashFunction,
    capacity: u32,
    false_positive_rate: f64,
    
    pub fn init(allocator: Allocator, capacity: u32, fpr: f64) !BloomFilter;
    pub fn add(self: *BloomFilter, item: []const u8) void;
    pub fn mightContain(self: *const BloomFilter, item: []const u8) bool;
    pub fn reset(self: *BloomFilter) void;
};
```

### Usage in SSE Proxy

- **Distributed State Manager**: Used to quickly determine if a topic might have subscribers on a proxy
- **Performance**: O(1) lookup time with configurable false positive rate
- **Memory Efficiency**: Significantly reduces memory usage compared to storing all topic IDs

## Merkle Tree

### Purpose

A Merkle tree is a hash-based data structure used to efficiently verify the integrity and consistency of large data sets. It enables efficient comparison of large states between distributed nodes.

### Implementation Details

```zig
// In zig-merkle-tree library
const MerkleTree = struct {
    root: ?Node,
    leaves: ArrayList(Leaf),
    allocator: Allocator,
    
    pub fn init(allocator: Allocator) MerkleTree;
    pub fn insert(self: *MerkleTree, data: []const u8) !void;
    pub fn getRootHash(self: *const MerkleTree) !Hash;
    pub fn verify(self: *const MerkleTree, data: []const u8) bool;
    pub fn compare(self: *const MerkleTree, other: *const MerkleTree) !bool;
};
```

### Usage in SSE Proxy

- **Distributed State Manager**: Used in the gossip protocol to efficiently compare subscription states between proxies
- **State Synchronization**: Enables detection of state differences with O(log n) complexity
- **Integrity Verification**: Ensures consistency of distributed state

## Vector Clock

### Purpose

A vector clock is an algorithm for generating a partial ordering of events in a distributed system and detecting causality violations.

### Implementation Details

```zig
// In zig-vector-clock library
const VectorClock = struct {
    clocks: HashMap(ProxyId, u64),
    allocator: Allocator,
    
    pub fn init(allocator: Allocator) VectorClock;
    pub fn increment(self: *VectorClock, proxy_id: ProxyId) void;
    pub fn merge(self: *VectorClock, other: *const VectorClock) void;
    pub fn compare(self: *const VectorClock, other: *const VectorClock) Ordering;
    pub fn happenedBefore(self: *const VectorClock, other: *const VectorClock) bool;
};
```

### Usage in SSE Proxy

- **Distributed State Manager**: Used to resolve conflicts in subscription state updates
- **Causality Detection**: Determines if events are causally related
- **Conflict Resolution**: Enables deterministic conflict resolution in distributed state

## Ring Buffer

### Purpose

A ring buffer (circular buffer) is a fixed-size data structure that overwrites old data with new data when full. It's used for efficient message queuing with bounded memory usage.

### Implementation Details

```zig
// In zig-ring-buffer library
const RingBuffer = struct {
    buffer: []T,
    head: usize,
    tail: usize,
    capacity: usize,
    count: usize,
    allocator: Allocator,
    
    pub fn init(allocator: Allocator, capacity: usize) !RingBuffer(T);
    pub fn enqueue(self: *RingBuffer(T), item: T) !void;
    pub fn dequeue(self: *RingBuffer(T)) !T;
    pub fn isEmpty(self: *const RingBuffer(T)) bool;
    pub fn isFull(self: *const RingBuffer(T)) bool;
    pub fn size(self: *const RingBuffer(T)) usize;
};
```

### Usage in SSE Proxy

- **Connection Pool Manager**: Used for per-connection message queuing
- **Backpressure Handling**: Provides bounded buffering to handle temporary message bursts
- **Memory Efficiency**: Fixed memory footprint with efficient enqueue/dequeue operations

## Performance Considerations

### Bloom Filter
- **Time Complexity**: O(k) for insertion and lookup, where k is the number of hash functions
- **Space Complexity**: O(m) where m is the size of the bit array
- **Optimization**: Configurable size and hash function count for desired false positive rate

### Merkle Tree
- **Time Complexity**: O(log n) for insertion and verification
- **Space Complexity**: O(n) for storing n leaf nodes
- **Optimization**: Incremental updates to minimize recomputation

### Vector Clock
- **Time Complexity**: O(n) for merge operations, where n is the number of processes
- **Space Complexity**: O(n) for storing clock values
- **Optimization**: Pruning of old clock values to prevent unbounded growth

### Ring Buffer
- **Time Complexity**: O(1) for enqueue and dequeue operations
- **Space Complexity**: O(n) where n is the buffer capacity
- **Optimization**: Pre-allocated fixed-size buffer for allocation-free operations

## Error Handling

- **Bloom Filter**: Graceful handling of hash collisions
- **Merkle Tree**: Proper handling of tree rebalancing during updates
- **Vector Clock**: Validation of clock values to prevent overflow
- **Ring Buffer**: Proper handling of buffer full/empty conditions