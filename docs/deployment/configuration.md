# Configuration Management

## Overview

The SSE Proxy System supports flexible configuration management through multiple sources with a clear priority order. This allows for environment-specific configurations while maintaining consistency across deployments.

## Configuration Sources Priority

1. **Command line arguments** (highest priority)
2. **Environment variables**
3. **Configuration files** (YAML/JSON)
4. **Default values** (lowest priority)

## Environment Variables

### Required Variables

```bash
# Unique identifier for this proxy instance
PROXY_ID=550e8400-e29b-41d4-a716-446655440000

# JWT verification webhook URL
JWT_WEBHOOK_URL=https://auth.example.com/verify
```

### Optional Variables

```bash
# HTTP server settings
HTTP_BIND_ADDRESS=0.0.0.0:8080
MAX_CONNECTIONS=1000000
CONNECTION_TIMEOUT_SEC=300

# NNG mesh settings
NNG_LISTEN_ADDRESS=tcp://*:5555
NNG_PEERS=tcp://peer1:5555,tcp://peer2:5555
NNG_RECONNECT_INTERVAL_MS=5000

# Logging and metrics
LOG_LEVEL=info
METRICS_ENABLED=true

# Resource limits
MAX_MEMORY_MB=8192
MAX_CPU_PERCENT=80
```

## Configuration Files

### Default Configuration (proxy.yaml)

```yaml
# System settings
proxy_id: null                    # Auto-generated if null
log_level: "info"                # debug, info, warn, error
metrics_enabled: true

# HTTP Server
http:
  bind_address: "0.0.0.0:8080"
  max_connections: 1000000
  connection_timeout_sec: 300
  keepalive_interval_sec: 30
  max_message_queue_size: 1000
  thread_pool_size: 0            # std.Thread.getCpuCount()

# Connection Management
connections:
  # Connection pool specific settings

# JWT Verification
jwt_verifier:
  webhook_url: "https://auth.example.com/verify"
  timeout_ms: 5000
  retry_attempts: 3
  cache_ttl_sec: 300
  circuit_breaker_threshold: 10
  circuit_breaker_timeout_sec: 60
  rate_limit_per_sec: 1000

# NNG Networking
nng:
  listen_addresses: ["tcp://*:5555"]
  peer_addresses: []
  pub_buffer_size: 65536         # 64KB
  sub_buffer_size: 131072        # 128KB
  reconnect_interval_ms: 5000
  heartbeat_interval_sec: 30
  message_batch_size: 100
  message_batch_timeout_ms: 50

# Distributed State
distributed_state:
  gossip_interval_sec: 30
  bloom_filter_capacity: 1000000
  bloom_filter_fpr: 0.01
  vector_clock_cleanup_interval_sec: 3600
  max_subscription_events: 100000
  merkle_tree_rebuild_threshold: 1000
  peer_timeout_sec: 180

# Monitoring
metrics:
  # Metrics specific settings

# Resource Limits
limits:
  max_memory_mb: 8192
  max_cpu_percent: 80
  max_network_mbps: 1000
  max_file_descriptors: 1000000
```

### Docker-Specific Configuration (docker.yaml)

```yaml
http:
  bind_address: "0.0.0.0:8080"
  
nng:
  listen_addresses: ["tcp://*:5555"]
  
limits:
  max_memory_mb: 4096
  max_file_descriptors: 500000
```

## Command Line Arguments

The proxy accepts command line arguments for overriding configuration:

```bash
# Basic usage
sse-proxy

# Specify configuration file
sse-proxy --config /path/to/config.yaml

# Override specific settings
sse-proxy --http.bind_address "0.0.0.0:9090" --log_level debug

# Multiple overrides
sse-proxy --proxy_id "custom-id" --jwt_verifier.webhook_url "https://custom.auth.com/verify"
```

## Configuration Validation

### Type Checking

All configuration values are validated for correct types:
- String values must be valid strings
- Numeric values must be valid numbers
- Boolean values must be true/false
- Array values must be valid arrays

### Range Validation

Numeric values are checked against reasonable ranges:
- Port numbers: 1-65535
- Timeout values: 1-86400 seconds
- Memory limits: 128MB-65536MB
- Connection limits: 1-10000000

### Format Validation

Specific formats are validated:
- IP addresses and ports
- URLs (webhook URLs, etc.)
- UUIDs (proxy IDs, topic IDs)
- Log levels (debug, info, warn, error)

## Hot Reloading

The configuration manager supports hot reloading of configuration files:

1. **File Watching**: Monitors configuration files for changes
2. **Validation**: Validates new configuration before applying
3. **Atomic Updates**: Ensures configuration changes are applied atomically
4. **Notification**: Notifies components of configuration changes

To enable hot reloading:

```bash
sse-proxy --watch-config
```

## Configuration Precedence Examples

### Example 1: Default Values Only

```bash
sse-proxy
```

Uses all default values from the configuration file.

### Example 2: Environment Variables Override

```bash
HTTP_BIND_ADDRESS="127.0.0.1:9090" MAX_CONNECTIONS=500000 sse-proxy
```

Overrides HTTP bind address and max connections from environment variables.

### Example 3: Command Line Override

```bash
sse-proxy --http.bind_address "127.0.0.1:9090" --max_connections 500000
```

Same effect as Example 2 but using command line arguments.

### Example 4: Multiple Sources

```bash
LOG_LEVEL=debug sse-proxy --config /custom/config.yaml --http.bind_address "127.0.0.1:9090"
```

Priority order:
1. Command line: `http.bind_address` = "127.0.0.1:9090"
2. Config file: All other settings from `/custom/config.yaml`
3. Environment: `LOG_LEVEL` = "debug"
4. Defaults: Any settings not specified elsewhere

## Security Considerations

### Secret Management

Sensitive configuration values should be managed through:
- Kubernetes secrets
- HashiCorp Vault
- AWS Secrets Manager
- Environment variables injected by orchestration tools

Never store secrets in configuration files that are committed to version control.

### Configuration Encryption

For highly sensitive environments, consider:
- Encrypted configuration files
- Runtime decryption of configuration values
- Hardware security modules (HSMs) for key management

## Best Practices

### 1. Environment-Specific Configurations

Create separate configuration files for different environments:
- `config/dev.yaml`
- `config/staging.yaml`
- `config/prod.yaml`

### 2. Version Control

Commit configuration templates to version control:
- `config/proxy.yaml.template`
- Include comments explaining each setting
- Use placeholder values that must be replaced

### 3. Documentation

Document all configuration options:
- Default values
- Valid ranges
- Performance implications
- Security considerations

### 4. Testing

Test configuration changes in staging environment before production deployment:
- Validate syntax and values
- Test performance impact
- Verify security settings