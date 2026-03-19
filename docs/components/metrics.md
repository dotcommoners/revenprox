# Observability & Metrics

## Overview

The Observability & Metrics component is responsible for collecting system performance metrics, exporting metrics in multiple formats (Prometheus, StatsD, JSON), providing health check endpoints, and monitoring resource usage and alerting on thresholds.

## Responsibilities

- Collect system performance metrics
- Export metrics in multiple formats (Prometheus, StatsD, JSON)
- Provide health check endpoints
- Monitor resource usage and alert on thresholds

## Metrics Categories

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

## Health Check Response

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

## API Methods

```zig
pub const MetricsCollector = struct {
    pub fn increment(metric: []const u8, tags: ?[]Tag) void;
    pub fn gauge(metric: []const u8, value: f64, tags: ?[]Tag) void;
    pub fn histogram(metric: []const u8, value: f64, tags: ?[]Tag) void;
    pub fn getHealthCheck() HealthCheckResponse;
    pub async fn startExporter(format: ExportFormat, endpoint: []const u8) !void;
};
```

## Implementation Details

### Metric Types

The system supports three primary metric types:

1. **Counters**: Monotonically increasing values (e.g., total requests)
2. **Gauges**: Instantaneous values that can go up and down (e.g., active connections)
3. **Histograms**: Distribution of values (e.g., request latency)

### Metric Exporters

Metrics can be exported in multiple formats:

1. **Prometheus**: HTTP endpoint for Prometheus scraping
2. **StatsD**: UDP protocol for StatsD-compatible collectors
3. **JSON**: HTTP endpoint for custom monitoring solutions

### Health Checks

The system provides comprehensive health checks:

1. **Component Health**: Individual component status (JWT verifier, NNG mesh, etc.)
2. **Resource Health**: System resource usage (memory, CPU, file descriptors)
3. **Aggregate Health**: Overall system status based on component and resource health

### Alerting

The system monitors key metrics and can trigger alerts:

1. **Threshold-based Alerts**: Trigger when metrics exceed configured thresholds
2. **Rate-based Alerts**: Trigger when error rates exceed acceptable levels
3. **Resource Alerts**: Trigger when resource usage approaches limits

## Performance Considerations

- Lock-free metric collection for minimal performance impact
- Efficient serialization for metric export
- Configurable sampling for high-frequency metrics
- Memory-efficient data structures for metric storage

## Error Handling

- Graceful degradation when metric collection fails
- Proper error logging for monitoring and debugging
- Fallback to default values when metrics are unavailable
- Clear error messages for failed health checks