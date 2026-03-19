# Monitoring Integration

## Overview

The SSE Proxy System provides comprehensive monitoring capabilities through multiple export formats and health check endpoints. This enables integration with popular monitoring and alerting systems.

## Metrics Endpoints

### Prometheus Metrics

Prometheus metrics are available at:
```
http://proxy:9090/metrics
```

Example metrics:
```
# HELP active_connections Number of active client connections
# TYPE active_connections gauge
active_connections 45000

# HELP messages_sent_total Total number of messages sent
# TYPE messages_sent_total counter
messages_sent_total 1234567

# HELP message_latency_ms Message delivery latency in milliseconds
# TYPE message_latency_ms histogram
message_latency_ms_bucket{le="10"} 8000
message_latency_ms_bucket{le="50"} 9500
message_latency_ms_bucket{le="100"} 9800
message_latency_ms_bucket{le="+Inf"} 10000
message_latency_ms_sum 450000
message_latency_ms_count 10000
```

### JSON Metrics

JSON format metrics are available at:
```
http://proxy:9090/metrics.json
```

Example JSON response:
```json
{
  "active_connections": 45000,
  "messages_sent_total": 1234567,
  "message_latency_ms": {
    "p50": 25,
    "p95": 65,
    "p99": 85
  },
  "active_topics": 12000,
  "nng_connections": 8,
  "memory_usage_mb": 5200,
  "cpu_usage_percent": 65
}
```

### StatsD Export

StatsD metrics can be exported to:
```
udp://statsd-host:8125
```

Metrics are sent in StatsD format:
```
active_connections:45000|g
messages_sent_total:1234567|c
message_latency_ms:25|ms
```

## Health Check Endpoint

### Health Check Response

Health check endpoint is available at:
```
http://proxy:9090/health
```

Example response:
```json
{
  "status": "healthy",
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

### Health Status Values

- `healthy`: All systems operational
- `degraded`: Some non-critical issues
- `unhealthy`: Critical systems failing

## Key Metrics

### Connection Metrics

```
# Active connections
active_connections gauge

# Connection rate
connections_per_second gauge

# Connection duration
connection_duration histogram
```

### Message Metrics

```
# Total messages sent
messages_sent_total counter

# Message rate
messages_per_second gauge

# Message size distribution
message_size_bytes histogram

# Message latency
message_latency_ms histogram
```

### Topic Metrics

```
# Active topics
active_topics gauge

# Subscriber distribution per topic
topic_subscribers histogram

# Message rate per topic
topic_message_rate gauge
```

### Network Metrics

```
# Network bytes sent
network_bytes_sent counter

# Network bytes received
network_bytes_received counter

# Active NNG connections
nng_connections gauge

# NNG message queue depth
nng_message_queue_depth gauge
```

### Distributed State Metrics

```
# Gossip rounds
gossip_rounds_total counter

# Merkle tree size
merkle_tree_size gauge

# Bloom filter false positive rate
bloom_filter_fpr gauge

# Vector clock conflicts
vector_clock_conflicts counter
```

### Resource Metrics

```
# Memory usage
memory_usage_bytes gauge

# CPU usage
cpu_usage_percent gauge

# File descriptors used
file_descriptors_used gauge
```

### Error Metrics

```
# JWT verification failures
jwt_verification_failures counter

# Webhook timeouts
webhook_timeouts counter

# NNG connection failures
nng_connection_failures counter

# Connection errors
connection_errors counter
```

## Key Alerts

### Connection Alerts

```yaml
# High connection error rate
- alert: HighConnectionErrorRate
  expr: rate(connection_errors[5m]) > 0.01
  for: 5m
  labels:
    severity: warning
  annotations:
    summary: "High connection error rate (>1%)"
    
# Connection count approaching limit
- alert: ConnectionLimitApproaching
  expr: active_connections / max_connections > 0.9
  for: 2m
  labels:
    severity: warning
  annotations:
    summary: "Connection limit approaching (90%)"
```

### JWT Verification Alerts

```yaml
# JWT verification failures
- alert: HighJWTVerificationFailures
  expr: rate(jwt_verification_failures[2m]) > 0.05
  for: 2m
  labels:
    severity: warning
  annotations:
    summary: "High JWT verification failure rate (>5%)"
    
# Circuit breaker open
- alert: JWTCircuitBreakerOpen
  expr: jwt_verifier_circuit_breaker_open == 1
  for: 1m
  labels:
    severity: critical
  annotations:
    summary: "JWT verifier circuit breaker is open"
```

### NNG Mesh Alerts

```yaml
# Mesh connectivity loss
- alert: NNGMeshConnectivityLoss
  expr: count(nng_connections) < count(nng_connections offset 10m) * 0.5
  for: 5m
  labels:
    severity: critical
  annotations:
    summary: "Lost connectivity to >50% of NNG peers"
```

### Resource Alerts

```yaml
# High memory usage
- alert: HighMemoryUsage
  expr: memory_usage_bytes / 1024 / 1024 / max_memory_mb > 0.9
  for: 10m
  labels:
    severity: warning
  annotations:
    summary: "Memory usage >90% for 10 minutes"
    
# High CPU usage
- alert: HighCPUUsage
  expr: cpu_usage_percent > 80
  for: 5m
  labels:
    severity: warning
  annotations:
    summary: "CPU usage >80% for 5 minutes"
```

### Performance Alerts

```yaml
# High message latency
- alert: HighMessageLatency
  expr: histogram_quantile(0.95, rate(message_latency_ms_bucket[5m])) > 100
  for: 5m
  labels:
    severity: warning
  annotations:
    summary: "Message delivery latency >100ms p95 for 5 minutes"
```

## Integration Examples

### Prometheus Configuration

```yaml
scrape_configs:
  - job_name: 'sse-proxy'
    static_configs:
      - targets: ['proxy1:9090', 'proxy2:9090', 'proxy3:9090']
    scrape_interval: 30s
    scrape_timeout: 10s
```

### Grafana Dashboard

Key panels for a Grafana dashboard:

1. **Overview Panel**
   - Active connections
   - Messages per second
   - CPU and memory usage
   - NNG mesh status

2. **Connection Details**
   - Connection rate over time
   - Connection duration histogram
   - Error rates

3. **Message Flow**
   - Message rate per topic
   - Message size distribution
   - Latency percentiles

4. **Distributed State**
   - Gossip round frequency
   - Merkle tree size
   - Conflict resolution rate

5. **Resource Usage**
   - Memory usage over time
   - CPU utilization
   - File descriptor usage

### Alertmanager Configuration

```yaml
route:
  group_by: ['alertname']
  group_wait: 30s
  group_interval: 5m
  repeat_interval: 3h
  receiver: 'slack-notifications'

receivers:
- name: 'slack-notifications'
  slack_configs:
  - api_url: 'https://hooks.slack.com/services/YOUR/SLACK/WEBHOOK'
    channel: '#alerts'
    send_resolved: true
```

## Custom Metrics

The system supports custom metrics for application-specific monitoring:

```zig
// Increment a custom counter
metrics.increment("custom_events_total", &[_]Tag{
    Tag{.key = "event_type", .value = "user_login"},
    Tag{.key = "region", .value = "us-west"}
});

// Set a custom gauge
metrics.gauge("custom_queue_depth", 42.0, &[_]Tag{
    Tag{.key = "queue_name", .value = "notification_queue"}
});

// Record a custom histogram value
metrics.histogram("custom_processing_time_ms", 125.0, &[_]Tag{
    Tag{.key = "operation", .value = "data_transform"}
});
```

## Performance Considerations

### Metric Collection Overhead

- Lock-free metric collection for minimal performance impact
- Configurable sampling for high-frequency metrics
- Memory-efficient data structures for metric storage

### Export Efficiency

- Batched metric exports to reduce network overhead
- Configurable export intervals
- Efficient serialization for different export formats

### Resource Usage

- Bounded memory usage for metric storage
- Configurable retention periods for histogram data
- Automatic cleanup of old metric data