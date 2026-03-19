# Tests

## Overview

The SSE Proxy System includes comprehensive testing strategies covering unit tests, integration tests, and load tests to ensure correctness, reliability, and performance at scale.

## Test Structure

```
tests/
├── unit/
│   ├── http_server_test.zig
│   ├── connection_pool_test.zig
│   ├── jwt_verifier_test.zig
│   ├── topic_router_test.zig
│   ├── distributed_state_test.zig
│   ├── config_manager_test.zig
│   └── utils/
│       ├── bloom_filter_test.zig
│       ├── merkle_tree_test.zig
│       ├── vector_clock_test.zig
│       └── ring_buffer_test.zig
├── integration/
│   ├── sse_protocol_test.zig
│   ├── nng_mesh_test.zig
│   ├── gossip_protocol_test.zig
│   └── end_to_end_test.zig
├── load/
│   ├── connection_scaling_test.zig
│   ├── message_throughput_test.zig
│   └── distributed_state_test.zig
└── fixtures/
    ├── test_config.yaml
    ├── mock_jwt_server.zig
    └── test_data.zig
```

## Unit Tests

Unit tests verify the correctness of individual components in isolation.

### Running Unit Tests

```bash
# Run all unit tests
zig build test

# Run specific test file
zig build test --test-filter "ConnectionPool"

# Run tests with verbose output
zig build test --verbose

# Run tests with coverage
zig build test --cover
```

### HTTP Server Tests

```zig
// http_server_test.zig
const testing = @import("std").testing;
const HTTPServer = @import("../src/http_server.zig").HTTPServer;

test "HTTP server parses connection request correctly" {
    // Test URL parsing
    // Test JWT extraction
    // Test UUID validation
}

test "HTTP server handles connection lifecycle" {
    // Test connection establishment
    // Test keep-alive handling
    // Test connection cleanup
}
```

### Connection Pool Tests

```zig
// connection_pool_test.zig
test "Connection pool adds and removes connections" {
    // Test addConnection
    // Test removeConnection
    // Test connection count tracking
}

test "Connection pool manages topic subscriptions" {
    // Test subscribeToTopic
    // Test getSubscribersForTopic
    // Test broadcastToTopic
}
```

### JWT Verifier Tests

```zig
// jwt_verifier_test.zig
test "JWT verifier validates tokens correctly" {
    // Test valid token verification
    // Test invalid token rejection
    // Test expired token rejection
}

test "JWT verifier handles caching" {
    // Test cache hit
    // Test cache miss
    // Test cache expiration
}

test "JWT verifier implements circuit breaker" {
    // Test normal operation
    // Test failure counting
    // Test circuit opening
    // Test circuit timeout
}
```

### NNG Topic Router Tests

```zig
// topic_router_test.zig
test "Topic router manages subscriptions" {
    // Test subscribeToTopic
    // Test unsubscribeFromTopic
    // Test subscription tracking
}

test "Topic router publishes messages" {
    // Test publishToTopic
    // Test message formatting
    // Test peer delivery
}
```

### Distributed State Tests

```zig
// distributed_state_test.zig
test "Distributed state tracks subscriptions" {
    // Test subscribe
    // Test unsubscribe
    // Test local subscription tracking
}

test "Distributed state uses bloom filters" {
    // Test mightHaveSubscribers
    // Test bloom filter accuracy
    // Test false positive rate
}

test "Distributed state uses merkle trees" {
    // Test state comparison
    // Test merkle root calculation
    // Test tree integrity
}
```

### Utility Tests

```zig
// bloom_filter_test.zig
test "Bloom filter basic operations" {
    // Test add
    // Test mightContain
    // Test false positive rate
}

// merkle_tree_test.zig
test "Merkle tree operations" {
    // Test insert
    // Test getRootHash
    // Test verify
}

// vector_clock_test.zig
test "Vector clock operations" {
    // Test increment
    // Test merge
    // Test compare
}

// ring_buffer_test.zig
test "Ring buffer operations" {
    // Test enqueue
    // Test dequeue
    // Test full/empty conditions
}
```

## Integration Tests

Integration tests verify that components work together correctly.

### SSE Protocol Tests

```zig
// sse_protocol_test.zig
test "SSE client can connect and receive messages" {
    // Start HTTP server
    // Connect SSE client
    // Send test message
    // Verify message receipt
}

test "SSE server handles multiple clients" {
    // Connect multiple clients
    // Send broadcast message
    // Verify all clients receive message
}
```

### NNG Mesh Tests

```zig
// nng_mesh_test.zig
test "Multiple proxies form mesh network" {
    // Start multiple proxy instances
    // Verify mesh formation
    // Test peer discovery
}

test "Messages propagate through mesh" {
    // Send message to one proxy
    // Verify delivery to all proxies
    // Test topic-based routing
}
```

### Gossip Protocol Tests

```zig
// gossip_protocol_test.zig
test "Proxies exchange state via gossip" {
    // Start multiple proxies
    // Modify state on one proxy
    // Verify state propagation
}

test "Conflict resolution works correctly" {
    // Create conflicting states
    // Trigger gossip round
    // Verify conflict resolution
}
```

### End-to-End Tests

```zig
// end_to_end_test.zig
test "Complete system handles realistic workload" {
    // Start full proxy cluster
    // Connect multiple clients
    // Send realistic message load
    // Verify correct behavior
}
```

## Load Tests

Load tests verify performance and scalability under realistic conditions.

### Connection Scaling Tests

```zig
// connection_scaling_test.zig
test "Proxy handles 1M concurrent connections" {
    // Gradually increase connections
    // Monitor resource usage
    // Verify connection handling
    // Check for resource leaks
}
```

### Message Throughput Tests

```zig
// message_throughput_test.zig
test "Proxy handles 500K messages/second" {
    // Send high message rate
    // Measure throughput
    // Verify message delivery
    // Check latency distribution
}
```

### Distributed State Tests

```zig
// distributed_state_test.zig
test "Gossip protocol scales with network size" {
    // Test with 10, 50, 100 proxies
    // Measure gossip round time
    // Verify state convergence
}
```

## Test Fixtures

### Test Configuration

```yaml
# tests/fixtures/test_config.yaml
proxy_id: "test-proxy-01"
log_level: "debug"
http:
  bind_address: "127.0.0.1:0"  # Use port 0 for automatic assignment
  max_connections: 1000
jwt_verifier:
  webhook_url: "http://127.0.0.1:8081/verify"
  timeout_ms: 1000
nng:
  listen_addresses: ["tcp://127.0.0.1:0"]
  peer_addresses: []
```

### Mock JWT Server

```zig
// tests/fixtures/mock_jwt_server.zig
const std = @import("std");
const http = std.http;

pub const MockJWTServer = struct {
    server: http.Server,
    thread: std.Thread,
    
    pub fn start(port: u16) !MockJWTServer {
        var server = http.Server.init(port);
        const thread = try std.Thread.spawn(server, serve);
        return MockJWTServer{
            .server = server,
            .thread = thread,
        };
    }
    
    fn serve(server: *http.Server) !void {
        // Mock JWT verification responses
    }
};
```

### Test Data

```zig
// tests/fixtures/test_data.zig
pub const test_jwt_token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...";
pub const test_topic_uuid = "550e8400-e29b-41d4-a716-446655440000";
pub const test_message_payload = "{\"type\":\"test\",\"content\":\"Hello World\"}";
```

## Performance Testing

### Benchmark Framework

```zig
// benchmark_test.zig
const std = @import("std");
const testing = std.testing;

fn benchmark(comptime name: []const u8, comptime func: anytype) !void {
    const start = std.time.nanoTimestamp();
    try func();
    const end = std.time.nanoTimestamp();
    const duration = end - start;
    std.debug.print("{s}: {}ns\n", .{name, duration});
}
```

### Memory Leak Detection

```bash
# Run tests with memory tracking
zig build test --track-memory
```

## Continuous Integration Testing

### GitHub Actions Workflow

```yaml
name: Tests

on: [push, pull_request]

jobs:
  unit-tests:
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v3
    - name: Install dependencies
      run: |
        sudo apt update
        sudo apt install libnng-dev
    - name: Install Zig
      run: |
        wget https://ziglang.org/download/0.11.0/zig-linux-x86_64-0.11.0.tar.xz
        tar -xf zig-linux-x86_64-0.11.0.tar.xz
        sudo cp zig-linux-x86_64-0.11.0/zig /usr/local/bin/
    - name: Run unit tests
      run: zig build test

  integration-tests:
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v3
    - name: Install dependencies
      run: |
        sudo apt update
        sudo apt install libnng-dev
    - name: Install Zig
      run: |
        wget https://ziglang.org/download/0.11.0/zig-linux-x86_64-0.11.0.tar.xz
        tar -xf zig-linux-x86_64-0.11.0.tar.xz
        sudo cp zig-linux-x86_64-0.11.0/zig /usr/local/bin/
    - name: Run integration tests
      run: zig build test-integration

  load-tests:
    runs-on: self-hosted  # Requires powerful hardware
    steps:
    - uses: actions/checkout@v3
    - name: Install dependencies
      run: |
        sudo apt update
        sudo apt install libnng-dev
    - name: Install Zig
      run: |
        wget https://ziglang.org/download/0.11.0/zig-linux-x86_64-0.11.0.tar.xz
        tar -xf zig-linux-x86_64-0.11.0.tar.xz
        sudo cp zig-linux-x86_64-0.11.0/zig /usr/local/bin/
    - name: Run load tests
      run: zig build test-load
```

## Test Coverage

### Coverage Analysis

```bash
# Generate coverage report
zig build test --cover

# Generate HTML coverage report
zig build test --cover --cover-format=html
```

### Coverage Goals

- **Unit Tests**: 90%+ code coverage
- **Integration Tests**: 80%+ scenario coverage
- **Load Tests**: 100% of performance requirements validated

## Test Data Management

### Test Data Generation

```zig
// test_data_generator.zig
pub fn generateRandomTopicId() TopicId {
    // Generate random UUID v4
}

pub fn generateRandomJWT() []const u8 {
    // Generate valid JWT token for testing
}

pub fn generateTestMessages(count: usize) []Message {
    // Generate test messages with realistic payloads
}
```

### Test Data Cleanup

```zig
// test_cleanup.zig
pub fn cleanupTestResources() void {
    // Close open connections
    // Clean up temporary files
    // Reset global state
}
```

## Best Practices

### 1. Test Isolation

Each test should be independent and not rely on state from other tests.

### 2. Realistic Test Data

Use realistic data that matches production scenarios.

### 3. Performance Testing

Regularly run performance tests to catch regressions.

### 4. Continuous Testing

Run tests automatically on every commit.

### 5. Test Documentation

Document test scenarios and expected outcomes.

## Troubleshooting

### Common Test Issues

1. **Flaky Tests**:
   ```bash
   # Run specific test multiple times
   for i in {1..10}; do zig build test --test-filter "FlakyTest"; done
   ```

2. **Timeout Issues**:
   ```bash
   # Increase test timeout
   zig build test --test-timeout 60000
   ```

3. **Memory Issues**:
   ```bash
   # Run with memory tracking
   zig build test --track-memory
   ```

### Debugging Tests

```bash
# Run single test with debug output
zig build test --test-filter "SpecificTest" --verbose

# Run with debugger
gdb --args zig build test --test-filter "SpecificTest"
```