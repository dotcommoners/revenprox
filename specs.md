# SSE Proxy System - Complete Implementation Specification

## 1. System Overview

### 1.1 Architecture Goals
- **Horizontal Scalability**: Support 10M+ concurrent SSE connections across 100+ proxy instances
- **Brokerless Design**: No central message broker, fully distributed using NNG mesh topology  
- **Topic-Based Routing**: UUID-based topics for efficient message delivery
- **Strong Consistency**: Eventual consistency with conflict resolution for subscription state
- **High Availability**: Fault-tolerant with graceful degradation

### 1.2 Core Components

```
┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
│   HTTP Server   │    │ Connection Pool │    │  JWT Verifier   │
│   (SSE Endpoint)│    │   Management    │    │   (Webhook)     │
└─────────┬───────┘    └─────────┬───────┘    └─────────┬───────┘
          │                      │                      │
          └──────────────────────┼──────────────────────┘
                                 │
                    ┌─────────────┴───────────────┐
                    │    Distributed State       │
                    │  (Bloom + Merkle + Vector)  │
                    └─────────────┬───────────────┘
                                  │
                    ┌─────────────┴───────────────┐
                    │      NNG Topic Router      │
                    │    (PUB/SUB with topics)   │
                    └─────────────────────────────┘
```

## 2. Component Specifications

### 2.1 HTTP Server Component

**Interface**: `HTTPServer`

**Responsibilities**:
- Accept SSE connections on `/events/{uuid}?jwt={token}`
- Extract UUID and JWT from request
- Manage client connection lifecycle
- Send SSE-formatted messages to clients

**Configuration**:
```zig
const HTTPServerConfig = struct {
    bind_address: []const u8,        // "0.0.0.0:8080"
    max_connections: u32,            // 1_000_000
    connection_timeout_sec: u32,     // 300 (5 minutes)
    keepalive_interval_sec: u32,     // 30
    max_message_queue_size: u32,     // 1000 messages
    thread_pool_size: u32,           // std.Thread.getCpuCount()
};
```

**API Methods**:
```zig
pub const HTTPServer = struct {
    pub async fn start(config: HTTPServerConfig) !void;
    pub async fn stop() !void;
    pub async fn handleConnection(request: HTTPRequest) !void;
    pub async fn broadcastToConnection(conn_id: ConnectionId, event: SSEEvent) !void;
};
```

**SSE Event Format**:
```
id: {event_id}
event: {event_type}
data: {json_data}

```

### 2.2 Connection Pool Manager

**Interface**: `ConnectionPool`

**Responsibilities**:
- Track active client connections
- Manage topic subscriptions per connection
- Handle connection cleanup and timeouts
- Provide efficient topic-to-connections mapping

**Data Structures**:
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

**API Methods**:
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

### 2.3 JWT Verification Service

**Interface**: `JWTVerifier`

**Responsibilities**:
- Verify JWT tokens via webhook
- Cache verification results
- Implement circuit breaker for webhook failures
- Rate limit verification requests

**Configuration**:
```zig
const JWTVerifierConfig = struct {
    webhook_url: []const u8,           // "https://auth.example.com/verify"
    timeout_ms: u32,                   // 5000 (5 seconds)
    retry_attempts: u8,                // 3
    cache_ttl_sec: u32,               // 300 (5 minutes)
    circuit_breaker_threshold: u8,     // 10 failures
    circuit_breaker_timeout_sec: u32,  // 60 seconds
    rate_limit_per_sec: u32,          // 1000 requests/sec
};
```

**Webhook Request Format**:
```json
POST /verify
Content-Type: application/json

{
  "jwt": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "uuid": "550e8400-e29b-41d4-a716-446655440000",
  "proxy_id": "proxy-01",
  "timestamp": 1640995200
}
```

**Webhook Response Format**:
```json
{
  "valid": true,
  "user_id": "user123",
  "expires_at": 1640998800,
  "permissions": ["read", "write"]
}
```

**API Methods**:
```zig
pub const JWTVerifier = struct {
    pub async fn verify(jwt: []const u8, topic: TopicId) !VerificationResult;
    pub async fn invalidateCache(jwt_hash: [32]u8) !void;
    pub fn getCircuitBreakerState() CircuitBreakerState;
};

pub const VerificationResult = struct {
    valid: bool,
    user_id: ?[]const u8,
    expires_at: ?i64,
    cached: bool,
};
```

### 2.4 NNG Topic Router

**Interface**: `TopicRouter`

**Responsibilities**:
- Establish NNG mesh connectivity with other proxies
- Subscribe to relevant topics based on local subscribers
- Publish messages to topic-based channels
- Handle connection failures and reconnections

**Configuration**:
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

**Message Format**:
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

**API Methods**:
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

### 2.5 Distributed State Manager

**Interface**: `DistributedState`

**Responsibilities**:
- Maintain subscription state across proxy mesh
- Implement gossip protocol for state synchronization
- Resolve conflicts using vector clocks
- Provide efficient state queries using bloom filters and merkle trees

**Data Structures** (from previous implementation):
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

**Configuration**:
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

**API Methods**:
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

### 2.6 Configuration Manager

**Interface**: `ConfigManager`

**Responsibilities**:
- Load configuration from multiple sources (file, environment, remote)
- Support hot reloading of configuration
- Validate configuration values
- Provide type-safe configuration access

**Configuration Sources Priority**:
1. Command line arguments (highest)
2. Environment variables
3. Configuration file (YAML/JSON)
4. Default values (lowest)

**Master Configuration Structure**:
```zig
const ProxyConfig = struct {
    // System
    proxy_id: ?ProxyId,                    // Auto-generated if null
    log_level: LogLevel,                   // debug, info, warn, error
    metrics_enabled: bool,                 // true
    
    // HTTP Server
    http: HTTPServerConfig,
    
    // Connection Management
    connections: ConnectionPoolConfig,
    
    // JWT Verification
    jwt_verifier: JWTVerifierConfig,
    
    // NNG Networking
    nng: NNGConfig,
    
    // Distributed State
    distributed_state: DistributedStateConfig,
    
    // Monitoring
    metrics: MetricsConfig,
    
    // Resource Limits
    limits: ResourceLimitsConfig,
};
```

**Resource Limits**:
```zig
const ResourceLimitsConfig = struct {
    max_memory_mb: u32,                    // 8192 (8GB)
    max_cpu_percent: u8,                   // 80%
    max_network_mbps: u32,                 // 1000 (1Gbps)
    max_file_descriptors: u32,             // 1_000_000
};
```

**API Methods**:
```zig
pub const ConfigManager = struct {
    pub fn load(config_file: ?[]const u8) !ProxyConfig;
    pub async fn watchForChanges() !void;
    pub fn validate(config: *const ProxyConfig) !void;
    pub fn get(comptime T: type, key: []const u8) !T;
};
```

### 2.7 Observability & Metrics

**Interface**: `MetricsCollector`

**Responsibilities**:
- Collect system performance metrics
- Export metrics in multiple formats (Prometheus, StatsD, JSON)
- Provide health check endpoints
- Monitor resource usage and alert on thresholds

**Metrics Categories**:
```zig
const SystemMetrics = struct {
    // Connection metrics
    active_connections: Counter,
    connections_per_second: Gauge,
    connection_duration: Histogram,
    
    // Message metrics
    messages_sent_total: Counter,
    messages_per_second: Gauge,
    message_size_bytes: Histogram,
    message_latency_ms: Histogram,
    
    // Topic metrics
    active_topics: Gauge,
    topic_subscribers: Histogram,
    topic_message_rate: Gauge,
    
    // Network metrics
    network_bytes_sent: Counter,
    network_bytes_received: Counter,
    nng_connections: Gauge,
    nng_message_queue_depth: Gauge,
    
    // Distributed state metrics
    gossip_rounds_total: Counter,
    merkle_tree_size: Gauge,
    bloom_filter_fpr: Gauge,
    vector_clock_conflicts: Counter,
    
    // Resource metrics
    memory_usage_bytes: Gauge,
    cpu_usage_percent: Gauge,
    file_descriptors_used: Gauge,
    
    // Error metrics
    jwt_verification_failures: Counter,
    webhook_timeouts: Counter,
    nng_connection_failures: Counter,
    connection_errors: Counter,
};
```

**Health Check Response**:
```json
{
  "status": "healthy|degraded|unhealthy",
  "proxy_id": "550e8400-e29b-41d4-a716-446655440000",
  "uptime_seconds": 86400,
  "version": "1.0.0",
  "checks": {
    "jwt_verifier": {"status": "healthy", "latency_ms": 45},
    "nng_mesh": {"status": "healthy", "connected_peers": 5},
    "distributed_state": {"status": "healthy", "sync_lag_sec": 2},
    "memory_usage": {"status": "healthy", "usage_percent": 65}
  },
  "metrics": {
    "active_connections": 45000,
    "active_topics": 12000,
    "messages_per_second": 8500,
    "memory_usage_mb": 5200
  }
}
```

**API Methods**:
```zig
pub const MetricsCollector = struct {
    pub fn increment(metric: []const u8, tags: ?[]Tag) void;
    pub fn gauge(metric: []const u8, value: f64, tags: ?[]Tag) void;
    pub fn histogram(metric: []const u8, value: f64, tags: ?[]Tag) void;
    pub fn getHealthCheck() HealthCheckResponse;
    pub async fn startExporter(format: ExportFormat, endpoint: []const u8) !void;
};
```

## 3. Protocol Specifications

### 3.1 SSE Client Protocol

**Connection Establishment**:
```
GET /events/{uuid}?jwt={token} HTTP/1.1
Host: proxy.example.com
Accept: text/event-stream
Cache-Control: no-cache
Connection: keep-alive
```

**Server Response**:
```
HTTP/1.1 200 OK
Content-Type: text/event-stream
Cache-Control: no-cache
Connection: keep-alive
Access-Control-Allow-Origin: *

```

**Event Stream Format**:
```
id: 1
event: message
data: {"type": "user_message", "content": "Hello World", "timestamp": 1640995200}

id: 2  
event: heartbeat
data: {"timestamp": 1640995230}

```

### 3.2 NNG Mesh Protocol

**Topic Subscription Message**:
```zig
const TopicSubscription = struct {
    message_type: MessageType.subscribe,
    topic_id: TopicId,
    proxy_id: ProxyId,
    subscriber_count: u32,
    timestamp: i64,
};
```

**Data Message**:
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

**Gossip Message**:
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

### 3.3 Gossip Protocol Specification

**Phase 1: Lightweight Exchange** (Every 30 seconds)
1. Each proxy sends bloom filter + merkle root to random subset of peers
2. Peers compare merkle roots to detect state differences  
3. If roots differ, initiate Phase 2

**Phase 2: Detailed Synchronization** (On-demand)
1. Request specific merkle tree branches that differ
2. Exchange subscription events with vector clocks
3. Resolve conflicts using causal ordering
4. Update local state and rebuild merkle tree

**Gossip Message Flow**:
```
Proxy A                           Proxy B
   |                                 |
   |--- GossipMessage(bloom,root) -->|
   |<-- GossipResponse(bloom,root) ---|
   |                                 |
   |--- SyncRequest(tree_path) ----->| (if roots differ)
   |<-- SyncResponse(events) --------|
   |                                 |
   |--- ConflictResolution --------->| (if needed)
   |<-- Acknowledgment --------------|
```

## 4. Error Handling & Fault Tolerance

### 4.1 Connection Failure Handling

**Client Connection Failures**:
- Automatic cleanup of subscription state
- Graceful degradation when client becomes unresponsive
- Connection pooling to handle reconnections efficiently

**NNG Mesh Failures**:
- Automatic reconnection with exponential backoff
- Continue operation with partial mesh connectivity  
- Detect and route around failed proxy nodes

**JWT Verification Failures**:
- Circuit breaker pattern for webhook unavailability
- Cached verification results for resilience
- Fallback to connection rejection on persistent failures

### 4.2 Split-Brain Scenarios

**Network Partition Handling**:
- Continue accepting new connections in isolated partitions
- Use vector clocks to resolve conflicts when partitions heal
- Merkle tree comparison to efficiently identify divergent state

**Conflict Resolution Strategy**:
1. Vector clock comparison for causal ordering
2. Deterministic tie-breaking (higher subscriber count wins)
3. Proxy ID comparison as final tie-breaker
4. Event log reconciliation for audit trail

## 5. Performance Requirements

### 5.1 Scalability Targets

**Single Proxy Instance**:
- **Connections**: 1M concurrent SSE connections
- **Throughput**: 500K messages/second  
- **Topics**: 100K active topics
- **Latency**: <50ms message delivery (95th percentile)
- **Memory**: <8GB RAM usage
- **CPU**: <80% utilization under load

**Cluster Performance**:
- **Total Connections**: 100M+ across cluster
- **Gossip Overhead**: <5% of total network bandwidth
- **State Sync**: <10 seconds to convergence after changes
- **Availability**: 99.9% uptime with proper redundancy

### 5.2 Resource Limits

**Memory Management**:
- Connection pooling to minimize allocation churn
- Arena allocators for request-scoped memory
- Configurable message queue depths per connection
- Bloom filter size optimization based on topic count

**Network Optimization**:
- Message batching to reduce network overhead
- Compression for large message payloads
- TCP keep-alive and connection reuse
- Rate limiting to prevent abuse

## 6. Deployment Specification

### 6.1 Binary Structure

```
sse-proxy/
├── src/
│   ├── main.zig                 # Application entry point
│   ├── http_server.zig          # HTTP/SSE server implementation  
│   ├── connection_pool.zig      # Connection management
│   ├── jwt_verifier.zig         # JWT verification service
│   ├── topic_router.zig         # NNG topic routing
│   ├── distributed_state.zig    # State management with bloom/merkle/vector
│   ├── config.zig              # Configuration management
│   ├── metrics.zig             # Observability and monitoring
│   └── utils/
│       ├── bloom_filter.zig    # Bloom filter implementation
│       ├── merkle_tree.zig     # Merkle tree implementation
│       ├── vector_clock.zig    # Vector clock implementation
│       └── ring_buffer.zig     # Efficient circular buffer
├── config/
│   ├── proxy.yaml              # Default configuration
│   └── docker.yaml             # Docker-specific config
├── deploy/
│   ├── Dockerfile              # Container image
│   ├── k8s-deployment.yaml     # Kubernetes deployment
│   └── docker-compose.yaml     # Development setup
└── build.zig                   # Zig build configuration
```

### 6.2 Container Image

**Dockerfile**:
```dockerfile
FROM alpine:latest as builder
RUN apk add --no-cache zig nng-dev
COPY . /app
WORKDIR /app
RUN zig build -Doptimize=ReleaseFast

FROM alpine:latest
RUN apk add --no-cache nng ca-certificates
COPY --from=builder /app/zig-out/bin/sse-proxy /usr/local/bin/
EXPOSE 8080 5555
ENTRYPOINT ["/usr/local/bin/sse-proxy"]
```

### 6.3 Kubernetes Deployment

**Key Configuration**:
```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: sse-proxy
spec:
  replicas: 10
  template:
    spec:
      containers:
      - name: sse-proxy
        image: sse-proxy:latest
        env:
        - name: PROXY_ID
          valueFrom:
            fieldRef:
              fieldPath: metadata.name
        - name: NNG_PEERS
          value: "sse-proxy-0.sse-proxy:5555,sse-proxy-1.sse-proxy:5555"
        resources:
          requests:
            memory: "4Gi"
            cpu: "2"
          limits:
            memory: "8Gi" 
            cpu: "4"
        ports:
        - containerPort: 8080  # HTTP/SSE
        - containerPort: 5555  # NNG mesh
        - containerPort: 9090  # Metrics
```

### 6.4 Configuration Management

**Environment Variables**:
```bash
# Required
PROXY_ID=550e8400-e29b-41d4-a716-446655440000
JWT_WEBHOOK_URL=https://auth.example.com/verify

# Optional (with defaults)
HTTP_BIND_ADDRESS=0.0.0.0:8080
NNG_LISTEN_ADDRESS=tcp://*:5555
NNG_PEERS=tcp://peer1:5555,tcp://peer2:5555
MAX_CONNECTIONS=1000000
LOG_LEVEL=info
METRICS_ENABLED=true
```

### 6.5 Monitoring Integration

**Prometheus Metrics Endpoint**: `http://proxy:9090/metrics`

**Key Alerts**:
- High connection error rate (>1% for 5 minutes)
- JWT verification failures (>5% for 2 minutes)  
- NNG mesh connectivity loss (disconnected from >50% of peers)
- Memory usage approaching limits (>90% for 10 minutes)
- Message delivery latency exceeding SLA (>100ms p95 for 5 minutes)

This specification provides a complete blueprint for implementing the horizontally scalable SSE proxy system with all discussed optimizations and distributed state management capabilities.


Key Implementation Notes:

Zig Libraries: The reusable components (zig-jwt-webhook, zig-sse-stream, zig-nng-topics, etc.) should be developed as separate packages for modularity and testing.
NNG Integration: Use the official NNG C library with Zig bindings for maximum performance and reliability.
Memory Management: Leverage Zig's explicit memory management with arena allocators for connection-scoped allocations and careful lifetime management.
Testing Strategy: Unit tests for individual components, integration tests for protocol interactions, and load tests for scale validation.
