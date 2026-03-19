# Configuration Manager

## Overview

The Configuration Manager is responsible for loading configuration from multiple sources (file, environment, remote), supporting hot reloading of configuration, validating configuration values, and providing type-safe configuration access.

## Responsibilities

- Load configuration from multiple sources (file, environment, remote)
- Support hot reloading of configuration
- Validate configuration values
- Provide type-safe configuration access

## Configuration Sources Priority

1. Command line arguments (highest)
2. Environment variables
3. Configuration file (YAML/JSON)
4. Default values (lowest)

## Master Configuration Structure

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

## Resource Limits

```zig
const ResourceLimitsConfig = struct {
    max_memory_mb: u32,                    // 8192 (8GB)
    max_cpu_percent: u8,                   // 80%
    max_network_mbps: u32,                 // 1000 (1Gbps)
    max_file_descriptors: u32,             // 1_000_000
};
```

## API Methods

```zig
pub const ConfigManager = struct {
    pub fn load(config_file: ?[]const u8) !ProxyConfig;
    pub async fn watchForChanges() !void;
    pub fn validate(config: *const ProxyConfig) !void;
    pub fn get(comptime T: type, key: []const u8) !T;
};
```

## Implementation Details

### Configuration Loading

The Configuration Manager loads settings from multiple sources in a specific priority order:

1. **Command Line Arguments**: Highest priority, typically parsed at startup
2. **Environment Variables**: Medium priority, useful for container deployments
3. **Configuration Files**: Lower priority, supports YAML or JSON formats
4. **Default Values**: Lowest priority, built into the application

### Hot Reloading

The manager supports hot reloading of configuration files:

1. **File Watching**: Monitors configuration files for changes
2. **Validation**: Validates new configuration before applying
3. **Atomic Updates**: Ensures configuration changes are applied atomically
4. **Notification**: Notifies components of configuration changes

### Validation

Configuration validation ensures that all settings are within acceptable ranges:

1. **Type Checking**: Verifies that values are of the correct type
2. **Range Validation**: Ensures numeric values are within acceptable ranges
3. **Format Validation**: Validates string formats (e.g., IP addresses, URLs)
4. **Cross-field Validation**: Checks relationships between related settings

### Type-Safe Access

The manager provides type-safe access to configuration values:

1. **Compile-time Checking**: Uses Zig's comptime features for type safety
2. **Default Values**: Provides appropriate defaults for missing values
3. **Error Handling**: Returns errors for invalid or missing configuration

## Performance Considerations

- Caching of parsed configuration for fast access
- Minimal overhead for configuration lookups
- Efficient file watching with minimal system resource usage
- Atomic updates to prevent inconsistent configuration states

## Error Handling

- Graceful handling of missing or invalid configuration files
- Clear error messages for configuration validation failures
- Fallback to default values when possible
- Proper error logging for monitoring and debugging