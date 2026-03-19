# Binary Structure

## Overview

The SSE Proxy System follows a modular directory structure that separates source code, configuration, deployment assets, and build scripts.

## Directory Structure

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

## Source Code Organization

### Main Application

- `main.zig`: Entry point that initializes all components and manages their lifecycle
- Contains the main event loop and signal handling

### Core Components

Each major component has its own source file:
- `http_server.zig`: Implements the HTTP/SSE server
- `connection_pool.zig`: Manages client connections and subscriptions
- `jwt_verifier.zig`: Handles JWT token verification
- `topic_router.zig`: Manages NNG topic routing
- `distributed_state.zig`: Implements distributed state management
- `config.zig`: Handles configuration loading and validation
- `metrics.zig`: Implements observability and metrics collection

### Utility Libraries

The `utils/` directory contains reusable data structures:
- `bloom_filter.zig`: Probabilistic set membership testing
- `merkle_tree.zig`: Cryptographic hash tree for state synchronization
- `vector_clock.zig`: Causal ordering for distributed systems
- `ring_buffer.zig`: Efficient circular buffer for message queuing

## Configuration Files

### Default Configuration

`config/proxy.yaml` contains the default configuration values:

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

### Docker Configuration

`config/docker.yaml` contains Docker-specific overrides:

```yaml
http:
  bind_address: "0.0.0.0:8080"
  
nng:
  listen_addresses: ["tcp://*:5555"]
  
limits:
  max_memory_mb: 4096
  max_file_descriptors: 500000
```

## Build System

The `build.zig` file defines how the project is compiled and linked, including dependencies on the NNG library and other system libraries.

## Deployment Assets

### Dockerfile

`deploy/Dockerfile` defines the container image build process.

### Kubernetes Deployment

`deploy/k8s-deployment.yaml` defines how to deploy the proxy in a Kubernetes cluster.

### Docker Compose

`deploy/docker-compose.yaml` provides a development environment with multiple proxy instances.