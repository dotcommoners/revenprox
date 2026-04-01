const std = @import("std");

// LogLevel enum
pub const LogLevel = enum {
    debug,
    info,
    warn,
    error_,
};

// BackpressurePolicy enum
pub const BackpressurePolicy = enum {
    drop_newest,
    drop_oldest,
    disconnect,
};

// HTTPServerConfig struct
pub const HTTPServerConfig = struct {
    bind_address: []const u8,
    max_connections: u32,
    connection_timeout_sec: u32,
    keepalive_interval_sec: u32,
    max_message_queue_size: u32,
    thread_pool_size: u32,
    max_request_line_size: u32,
    max_header_size: u32,
    max_headers: u32,
    rate_limit_per_ip: u32,
    rate_limit_window_sec: u32,
    cors_allowed_origins: []const u8,
    backpressure_policy: BackpressurePolicy,
};

// JWTVerifierConfig struct
pub const JWTVerifierConfig = struct {
    webhook_url: []const u8,
    timeout_ms: u32,
    retry_attempts: u8,
    cache_ttl_sec: u32,
    cache_max_size: u32,
    circuit_breaker_threshold: u8,
    circuit_breaker_timeout_sec: u32,
    rate_limit_per_sec: u32,
    require_authentication: bool,
};

// NNGConfig struct
pub const NNGConfig = struct {
    listen_addresses: []const []const u8,
    peer_addresses: []const []const u8,
    pub_buffer_size: u32,
    sub_buffer_size: u32,
    reconnect_interval_ms: u32,
    heartbeat_interval_sec: u32,
    message_batch_size: u32,
    message_batch_timeout_ms: u32,
};

// DistributedStateConfig struct
pub const DistributedStateConfig = struct {
    gossip_interval_sec: u32,
    bloom_filter_capacity: u32,
    bloom_filter_fpr: f64,
    vector_clock_cleanup_interval_sec: u32,
    max_subscription_events: u32,
    merkle_tree_rebuild_threshold: u32,
    peer_timeout_sec: u32,
};

// ResourceLimitsConfig struct
pub const ResourceLimitsConfig = struct {
    max_memory_mb: u32,
    max_cpu_percent: u8,
    max_network_mbps: u32,
    max_file_descriptors: u32,
};

// ProxyConfig struct - the main configuration structure
pub const ProxyConfig = struct {
    // System
    proxy_id: ?[]const u8,
    log_level: LogLevel,
    metrics_enabled: bool,

    // HTTP Server
    http: HTTPServerConfig,

    // JWT Verification
    jwt_verifier: JWTVerifierConfig,

    // NNG Networking
    nng: NNGConfig,

    // Distributed State
    distributed_state: DistributedStateConfig,

    // Resource Limits
    limits: ResourceLimitsConfig,
};

// ConfigManager struct
pub const ConfigManager = struct {
    config: ProxyConfig,
    allocator: std.mem.Allocator,
    // We need to keep the parsed content alive
    parsed_content: ?[]u8,

    pub fn init(allocator: std.mem.Allocator) ConfigManager {
        return ConfigManager{
            .config = undefined,
            .allocator = allocator,
            .parsed_content = null,
        };
    }

    // Load configuration from file (TOML)
    pub fn loadFromFile(self: *ConfigManager, file_path: []const u8) !void {
        // Read the file content
        const file_content = try std.fs.cwd().readFileAlloc(self.allocator, file_path, 1024 * 1024);
        // Store the content so it stays alive
        self.parsed_content = file_content;

        // Parse TOML content
        try parseToml(self, file_content);
    }

    // Deinitialize and free allocated memory
    pub fn deinit(self: *ConfigManager) void {
        // Free the parsed content
        if (self.parsed_content) |content| {
            self.allocator.free(content);
            self.parsed_content = null;
        }
        
        // Free copied string values only if parsing succeeded
        if (self.parsed_content != null) {
            if (self.config.proxy_id) |proxy_id| {
                self.allocator.free(proxy_id);
            }
            self.allocator.free(self.config.http.bind_address);
            self.allocator.free(self.config.jwt_verifier.webhook_url);
            // free nng arrays (inner strings are borrowed from parsed_content)
            self.allocator.free(self.config.nng.listen_addresses);
            self.allocator.free(self.config.nng.peer_addresses);
        }
        
        // Note: We don't free the array values here because they're static arrays
        // from the default configuration. In a real implementation with dynamic
        // parsing of arrays, we would need to free them.
    }

    // Simple YAML-like parser
    fn parseConfig(self: *ConfigManager, content: []const u8) !void {
        // Initialize with default values
        self.config = ProxyConfig{
            .proxy_id = null,
            .log_level = LogLevel.info,
            .metrics_enabled = true,
            .http = HTTPServerConfig{
                .bind_address = "0.0.0.0:8080",
                .max_connections = 1000000,
                .connection_timeout_sec = 300,
                .keepalive_interval_sec = 30,
                .max_message_queue_size = 1000,
                .thread_pool_size = 0,
                .max_request_line_size = 8192,
                .max_header_size = 8192,
                .max_headers = 100,
                .rate_limit_per_ip = 100,
                .rate_limit_window_sec = 60,
                .cors_allowed_origins = "*",
                .backpressure_policy = .drop_newest,
            },
            .jwt_verifier = JWTVerifierConfig{
                .webhook_url = "https://auth.example.com/verify",
                .timeout_ms = 5000,
                .retry_attempts = 3,
                .cache_ttl_sec = 300,
                .cache_max_size = 10000,
                .circuit_breaker_threshold = 10,
                .circuit_breaker_timeout_sec = 60,
                .rate_limit_per_sec = 1000,
                .require_authentication = true,
            },
            .nng = NNGConfig{
                .listen_addresses = &[_][]const u8{"tcp://*:5555"},
                .peer_addresses = &[_][]const u8{},
                .pub_buffer_size = 65536,
                .sub_buffer_size = 131072,
                .reconnect_interval_ms = 5000,
                .heartbeat_interval_sec = 30,
                .message_batch_size = 100,
                .message_batch_timeout_ms = 50,
            },
            .distributed_state = DistributedStateConfig{
                .gossip_interval_sec = 30,
                .bloom_filter_capacity = 1000000,
                .bloom_filter_fpr = 0.01,
                .vector_clock_cleanup_interval_sec = 3600,
                .max_subscription_events = 100000,
                .merkle_tree_rebuild_threshold = 1000,
                .peer_timeout_sec = 180,
            },
            .limits = ResourceLimitsConfig{
                .max_memory_mb = 8192,
                .max_cpu_percent = 80,
                .max_network_mbps = 1000,
                .max_file_descriptors = 1000000,
            },
        };

        // Parse the actual configuration file
        var lines = std.mem.splitSequence(u8, content, "\n");
        var current_section: ?[]const u8 = null;

        while (lines.next()) |line| {
            // Skip empty lines and comments
            if (line.len == 0 or line[0] == '#') {
                continue;
            }

            // Count leading spaces to determine indentation level
            var indent: usize = 0;
            while (indent < line.len and line[indent] == ' ') {
                indent += 1;
            }

            // Extract the actual content without leading spaces
            const trimmed_line = line[indent..];

            // Skip if line is empty after trimming
            if (trimmed_line.len == 0) {
                continue;
            }

            // Handle section headers (lines ending with ':')
            if (std.mem.endsWith(u8, trimmed_line, ":") and !std.mem.startsWith(u8, trimmed_line, "-")) {
                const section_name = trimmed_line[0 .. trimmed_line.len - 1];
                current_section = section_name;
                continue;
            }

            // Handle key-value pairs
            if (std.mem.indexOf(u8, trimmed_line, ":")) |colon_pos| {
                const key = std.mem.trim(u8, trimmed_line[0..colon_pos], " ");
                const value_str = std.mem.trim(u8, trimmed_line[colon_pos + 1..], " ");

                try self.parseKeyValue(current_section, key, value_str);
            }
        }
    }

    // Parse a key-value pair and update the configuration
    fn parseKeyValue(self: *ConfigManager, section: ?[]const u8, key: []const u8, value_str: []const u8) !void {
        // Handle different sections
        if (section) |sec| {
            if (std.mem.eql(u8, sec, "http")) {
                try self.parseHttpConfig(key, value_str);
            } else if (std.mem.eql(u8, sec, "jwt_verifier")) {
                try self.parseJwtVerifierConfig(key, value_str);
            } else if (std.mem.eql(u8, sec, "nng")) {
                try self.parseNngConfig(key, value_str);
            } else if (std.mem.eql(u8, sec, "distributed_state")) {
                try self.parseDistributedStateConfig(key, value_str);
            } else if (std.mem.eql(u8, sec, "limits")) {
                try self.parseLimitsConfig(key, value_str);
            }
        } else {
            // Handle top-level configuration
            if (std.mem.eql(u8, key, "proxy_id")) {
                if (std.mem.eql(u8, value_str, "null")) {
                    self.config.proxy_id = null;
                } else {
                    // Remove quotes if present
                    var value = value_str;
                    if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') {
                        value = value[1 .. value.len - 1];
                    }
                    // Properly copy the string value
                    const copied_value = try self.allocator.dupe(u8, value);
                    self.config.proxy_id = copied_value;
                }
            } else if (std.mem.eql(u8, key, "log_level")) {
                // Remove quotes if present
                var value = value_str;
                if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') {
                    value = value[1 .. value.len - 1];
                }
                self.config.log_level = std.meta.stringToEnum(LogLevel, value) orelse LogLevel.info;
            } else if (std.mem.eql(u8, key, "metrics_enabled")) {
                self.config.metrics_enabled = std.mem.eql(u8, value_str, "true");
            }
        }
    }

    // Parse HTTP configuration
    fn parseHttpConfig(self: *ConfigManager, key: []const u8, value_str: []const u8) !void {
        if (std.mem.eql(u8, key, "bind_address")) {
            // Remove quotes if present
            var value = value_str;
            if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') {
                value = value[1 .. value.len - 1];
            }
            // Properly copy the string value
            const copied_value = try self.allocator.dupe(u8, value);
            self.config.http.bind_address = copied_value;
        } else if (std.mem.eql(u8, key, "max_connections")) {
            self.config.http.max_connections = std.fmt.parseInt(u32, value_str, 10) catch 1000000;
        } else if (std.mem.eql(u8, key, "connection_timeout_sec")) {
            self.config.http.connection_timeout_sec = std.fmt.parseInt(u32, value_str, 10) catch 300;
        } else if (std.mem.eql(u8, key, "keepalive_interval_sec")) {
            self.config.http.keepalive_interval_sec = std.fmt.parseInt(u32, value_str, 10) catch 30;
        } else if (std.mem.eql(u8, key, "max_message_queue_size")) {
            self.config.http.max_message_queue_size = std.fmt.parseInt(u32, value_str, 10) catch 1000;
        } else if (std.mem.eql(u8, key, "thread_pool_size")) {
            self.config.http.thread_pool_size = std.fmt.parseInt(u32, value_str, 10) catch 0;
        }
    }

    // Parse JWT Verifier configuration
    fn parseJwtVerifierConfig(self: *ConfigManager, key: []const u8, value_str: []const u8) !void {
        if (std.mem.eql(u8, key, "webhook_url")) {
            // Remove quotes if present
            var value = value_str;
            if (value.len >= 2 and value[0] == '"' and value[value.len - 1] == '"') {
                value = value[1 .. value.len - 1];
            }
            // Properly copy the string value
            const copied_value = try self.allocator.dupe(u8, value);
            self.config.jwt_verifier.webhook_url = copied_value;
        } else if (std.mem.eql(u8, key, "timeout_ms")) {
            self.config.jwt_verifier.timeout_ms = std.fmt.parseInt(u32, value_str, 10) catch 5000;
        } else if (std.mem.eql(u8, key, "retry_attempts")) {
            self.config.jwt_verifier.retry_attempts = std.fmt.parseInt(u8, value_str, 10) catch 3;
        } else if (std.mem.eql(u8, key, "cache_ttl_sec")) {
            self.config.jwt_verifier.cache_ttl_sec = std.fmt.parseInt(u32, value_str, 10) catch 300;
        } else if (std.mem.eql(u8, key, "circuit_breaker_threshold")) {
            self.config.jwt_verifier.circuit_breaker_threshold = std.fmt.parseInt(u8, value_str, 10) catch 10;
        } else if (std.mem.eql(u8, key, "circuit_breaker_timeout_sec")) {
            self.config.jwt_verifier.circuit_breaker_timeout_sec = std.fmt.parseInt(u32, value_str, 10) catch 60;
        } else if (std.mem.eql(u8, key, "rate_limit_per_sec")) {
            self.config.jwt_verifier.rate_limit_per_sec = std.fmt.parseInt(u32, value_str, 10) catch 1000;
        }
    }

    // Parse NNG configuration
    fn parseNngConfig(self: *ConfigManager, key: []const u8, value_str: []const u8) !void {
        // For array values, we'll need a more complex parser
        // For now, we'll just handle simple values
        if (std.mem.eql(u8, key, "pub_buffer_size")) {
            self.config.nng.pub_buffer_size = std.fmt.parseInt(u32, value_str, 10) catch 65536;
        } else if (std.mem.eql(u8, key, "sub_buffer_size")) {
            self.config.nng.sub_buffer_size = std.fmt.parseInt(u32, value_str, 10) catch 131072;
        } else if (std.mem.eql(u8, key, "reconnect_interval_ms")) {
            self.config.nng.reconnect_interval_ms = std.fmt.parseInt(u32, value_str, 10) catch 5000;
        } else if (std.mem.eql(u8, key, "heartbeat_interval_sec")) {
            self.config.nng.heartbeat_interval_sec = std.fmt.parseInt(u32, value_str, 10) catch 30;
        } else if (std.mem.eql(u8, key, "message_batch_size")) {
            self.config.nng.message_batch_size = std.fmt.parseInt(u32, value_str, 10) catch 100;
        } else if (std.mem.eql(u8, key, "message_batch_timeout_ms")) {
            self.config.nng.message_batch_timeout_ms = std.fmt.parseInt(u32, value_str, 10) catch 50;
        }
    }

    // Parse Distributed State configuration
    fn parseDistributedStateConfig(self: *ConfigManager, key: []const u8, value_str: []const u8) !void {
        if (std.mem.eql(u8, key, "gossip_interval_sec")) {
            self.config.distributed_state.gossip_interval_sec = std.fmt.parseInt(u32, value_str, 10) catch 30;
        } else if (std.mem.eql(u8, key, "bloom_filter_capacity")) {
            self.config.distributed_state.bloom_filter_capacity = std.fmt.parseInt(u32, value_str, 10) catch 1000000;
        } else if (std.mem.eql(u8, key, "bloom_filter_fpr")) {
            self.config.distributed_state.bloom_filter_fpr = std.fmt.parseFloat(f64, value_str) catch 0.01;
        } else if (std.mem.eql(u8, key, "vector_clock_cleanup_interval_sec")) {
            self.config.distributed_state.vector_clock_cleanup_interval_sec = std.fmt.parseInt(u32, value_str, 10) catch 3600;
        } else if (std.mem.eql(u8, key, "max_subscription_events")) {
            self.config.distributed_state.max_subscription_events = std.fmt.parseInt(u32, value_str, 10) catch 100000;
        } else if (std.mem.eql(u8, key, "merkle_tree_rebuild_threshold")) {
            self.config.distributed_state.merkle_tree_rebuild_threshold = std.fmt.parseInt(u32, value_str, 10) catch 1000;
        } else if (std.mem.eql(u8, key, "peer_timeout_sec")) {
            self.config.distributed_state.peer_timeout_sec = std.fmt.parseInt(u32, value_str, 10) catch 180;
        }
    }

    // Parse Limits configuration
    fn parseLimitsConfig(self: *ConfigManager, key: []const u8, value_str: []const u8) !void {
        if (std.mem.eql(u8, key, "max_memory_mb")) {
            self.config.limits.max_memory_mb = std.fmt.parseInt(u32, value_str, 10) catch 8192;
        } else if (std.mem.eql(u8, key, "max_cpu_percent")) {
            self.config.limits.max_cpu_percent = std.fmt.parseInt(u8, value_str, 10) catch 80;
        } else if (std.mem.eql(u8, key, "max_network_mbps")) {
            self.config.limits.max_network_mbps = std.fmt.parseInt(u32, value_str, 10) catch 1000;
        } else if (std.mem.eql(u8, key, "max_file_descriptors")) {
            self.config.limits.max_file_descriptors = std.fmt.parseInt(u32, value_str, 10) catch 1000000;
        }
    }

    // Get a configuration value by key
    pub fn get(self: *const ConfigManager, comptime T: type, key: []const u8) !T {
        // Parse the key to determine which configuration value to return
        // Format: section.subsection.key or section.key
        
        var parts = std.mem.split(u8, key, ".");
        const first_part = parts.first();
        
        if (parts.next()) |second_part| {
            // Two-level key (section.key)
            if (std.mem.eql(u8, first_part, "http")) {
                if (std.mem.eql(u8, second_part, "bind_address")) {
                    return self.config.http.bind_address;
                } else if (std.mem.eql(u8, second_part, "max_connections")) {
                    return self.config.http.max_connections;
                } else if (std.mem.eql(u8, second_part, "connection_timeout_sec")) {
                    return self.config.http.connection_timeout_sec;
                } else if (std.mem.eql(u8, second_part, "keepalive_interval_sec")) {
                    return self.config.http.keepalive_interval_sec;
                } else if (std.mem.eql(u8, second_part, "max_message_queue_size")) {
                    return self.config.http.max_message_queue_size;
                } else if (std.mem.eql(u8, second_part, "thread_pool_size")) {
                    return self.config.http.thread_pool_size;
                }
            } else if (std.mem.eql(u8, first_part, "jwt_verifier")) {
                if (std.mem.eql(u8, second_part, "webhook_url")) {
                    return self.config.jwt_verifier.webhook_url;
                } else if (std.mem.eql(u8, second_part, "timeout_ms")) {
                    return self.config.jwt_verifier.timeout_ms;
                } else if (std.mem.eql(u8, second_part, "retry_attempts")) {
                    return self.config.jwt_verifier.retry_attempts;
                } else if (std.mem.eql(u8, second_part, "cache_ttl_sec")) {
                    return self.config.jwt_verifier.cache_ttl_sec;
                } else if (std.mem.eql(u8, second_part, "circuit_breaker_threshold")) {
                    return self.config.jwt_verifier.circuit_breaker_threshold;
                } else if (std.mem.eql(u8, second_part, "circuit_breaker_timeout_sec")) {
                    return self.config.jwt_verifier.circuit_breaker_timeout_sec;
                } else if (std.mem.eql(u8, second_part, "rate_limit_per_sec")) {
                    return self.config.jwt_verifier.rate_limit_per_sec;
                }
            } else if (std.mem.eql(u8, first_part, "distributed_state")) {
                if (std.mem.eql(u8, second_part, "gossip_interval_sec")) {
                    return self.config.distributed_state.gossip_interval_sec;
                } else if (std.mem.eql(u8, second_part, "bloom_filter_capacity")) {
                    return self.config.distributed_state.bloom_filter_capacity;
                } else if (std.mem.eql(u8, second_part, "bloom_filter_fpr")) {
                    return self.config.distributed_state.bloom_filter_fpr;
                } else if (std.mem.eql(u8, second_part, "vector_clock_cleanup_interval_sec")) {
                    return self.config.distributed_state.vector_clock_cleanup_interval_sec;
                } else if (std.mem.eql(u8, second_part, "max_subscription_events")) {
                    return self.config.distributed_state.max_subscription_events;
                } else if (std.mem.eql(u8, second_part, "merkle_tree_rebuild_threshold")) {
                    return self.config.distributed_state.merkle_tree_rebuild_threshold;
                } else if (std.mem.eql(u8, second_part, "peer_timeout_sec")) {
                    return self.config.distributed_state.peer_timeout_sec;
                }
            } else if (std.mem.eql(u8, first_part, "limits")) {
                if (std.mem.eql(u8, second_part, "max_memory_mb")) {
                    return self.config.limits.max_memory_mb;
                } else if (std.mem.eql(u8, second_part, "max_cpu_percent")) {
                    return self.config.limits.max_cpu_percent;
                } else if (std.mem.eql(u8, second_part, "max_network_mbps")) {
                    return self.config.limits.max_network_mbps;
                } else if (std.mem.eql(u8, second_part, "max_file_descriptors")) {
                    return self.config.limits.max_file_descriptors;
                }
            }
        } else {
            // Top-level key
            if (std.mem.eql(u8, first_part, "proxy_id")) {
                return self.config.proxy_id;
            } else if (std.mem.eql(u8, first_part, "log_level")) {
                return self.config.log_level;
            } else if (std.mem.eql(u8, first_part, "metrics_enabled")) {
                return self.config.metrics_enabled;
            }
        }
        
        return error.KeyNotFound;
    }

    // Validate configuration
    pub fn validate(self: *const ConfigManager) !void {
        // Basic structural and range checks with sensible defaults
        var mutable_self: *ConfigManager = @constCast(self);

        // proxy_id: generate if null
        if (mutable_self.config.proxy_id == null) {
            var bytes: [16]u8 = undefined;
            std.crypto.random.bytes(&bytes);
            const hex = try mutable_self.allocator.alloc(u8, 32);
            const written = try std.fmt.bufPrint(hex, "{s}", .{std.fmt.bytesToHex(&bytes, .lower)});
            // shrink slice to actual length
            mutable_self.config.proxy_id = written;
        }

        // log_level: nothing to validate beyond enum

        // http.bind_address must be host:port and port valid
        const addr = mutable_self.config.http.bind_address;
        if (std.mem.indexOfScalar(u8, addr, ':') == null) return error.InvalidConfig;
        const colon_pos = std.mem.indexOfScalar(u8, addr, ':').?;
        const port_str = addr[colon_pos + 1 ..];
        const port = std.fmt.parseInt(u16, port_str, 10) catch return error.InvalidConfig;
        // Allow port 0 for ephemeral testing
        if (port > 0 and port < 1024) {
            // warn-level checks could go here
        }

        // http.max_connections
        if (mutable_self.config.http.max_connections == 0) return error.InvalidConfig;

        // timeouts and intervals
        if (mutable_self.config.http.keepalive_interval_sec == 0) {
            mutable_self.config.http.keepalive_interval_sec = 15;
        }
        if (mutable_self.config.http.connection_timeout_sec == 0) {
            mutable_self.config.http.connection_timeout_sec = 300;
        }
        if (mutable_self.config.http.keepalive_interval_sec > mutable_self.config.http.connection_timeout_sec) {
            return error.InvalidConfig;
        }
        if (mutable_self.config.http.thread_pool_size == 0) {
            const cpus = try std.Thread.getCpuCount();
            mutable_self.config.http.thread_pool_size = @intCast(cpus);
        }

        // HTTP request size limits validation
        if (mutable_self.config.http.max_request_line_size == 0) {
            mutable_self.config.http.max_request_line_size = 8192;
        }
        if (mutable_self.config.http.max_header_size == 0) {
            mutable_self.config.http.max_header_size = 8192;
        }
        if (mutable_self.config.http.max_headers == 0) {
            mutable_self.config.http.max_headers = 100;
        }

        // Rate limiting validation
        if (mutable_self.config.http.rate_limit_per_ip == 0) {
            mutable_self.config.http.rate_limit_per_ip = 100;
        }
        if (mutable_self.config.http.rate_limit_window_sec == 0) {
            mutable_self.config.http.rate_limit_window_sec = 60;
        }

        // jwt_verifier.webhook_url: required if authentication is enabled
        if (mutable_self.config.jwt_verifier.require_authentication and
            mutable_self.config.jwt_verifier.webhook_url.len == 0)
        {
            return error.InvalidConfig;
        }

        // jwt_verifier validation
        if (mutable_self.config.jwt_verifier.timeout_ms == 0) {
            mutable_self.config.jwt_verifier.timeout_ms = 5000;
        }
        if (mutable_self.config.jwt_verifier.cache_ttl_sec == 0) {
            mutable_self.config.jwt_verifier.cache_ttl_sec = 300;
        }
        if (mutable_self.config.jwt_verifier.cache_max_size == 0) {
            mutable_self.config.jwt_verifier.cache_max_size = 10000;
        }
        if (mutable_self.config.jwt_verifier.circuit_breaker_threshold == 0) {
            mutable_self.config.jwt_verifier.circuit_breaker_threshold = 10;
        }
        if (mutable_self.config.jwt_verifier.rate_limit_per_sec == 0) {
            mutable_self.config.jwt_verifier.rate_limit_per_sec = 1000;
        }

        // nng.listen_addresses: default if empty
        if (mutable_self.config.nng.listen_addresses.len == 0) {
            const def = try mutable_self.allocator.dupe(u8, "tcp://*:5555");
            const arr = try mutable_self.allocator.alloc([]const u8, 1);
            arr[0] = def;
            mutable_self.config.nng.listen_addresses = arr;
        }

        // NNG buffer sizes validation
        if (mutable_self.config.nng.pub_buffer_size == 0) {
            mutable_self.config.nng.pub_buffer_size = 65536;
        }
        if (mutable_self.config.nng.sub_buffer_size == 0) {
            mutable_self.config.nng.sub_buffer_size = 131072;
        }
        if (mutable_self.config.nng.reconnect_interval_ms == 0) {
            mutable_self.config.nng.reconnect_interval_ms = 5000;
        }
        if (mutable_self.config.nng.heartbeat_interval_sec == 0) {
            mutable_self.config.nng.heartbeat_interval_sec = 30;
        }

        // Distributed state validation
        if (mutable_self.config.distributed_state.gossip_interval_sec == 0) {
            mutable_self.config.distributed_state.gossip_interval_sec = 30;
        }
        if (mutable_self.config.distributed_state.bloom_filter_capacity == 0) {
            mutable_self.config.distributed_state.bloom_filter_capacity = 100000;
        }
        if (mutable_self.config.distributed_state.bloom_filter_fpr <= 0.0 or
            mutable_self.config.distributed_state.bloom_filter_fpr >= 1.0)
        {
            mutable_self.config.distributed_state.bloom_filter_fpr = 0.01;
        }
        if (mutable_self.config.distributed_state.max_subscription_events == 0) {
            mutable_self.config.distributed_state.max_subscription_events = 10000;
        }
        if (mutable_self.config.distributed_state.peer_timeout_sec == 0) {
            mutable_self.config.distributed_state.peer_timeout_sec = 120;
        }

        // resource limits sanity
        if (mutable_self.config.limits.max_cpu_percent == 0 or mutable_self.config.limits.max_cpu_percent > 100) {
            return error.InvalidConfig;
        }
        if (mutable_self.config.limits.max_memory_mb == 0) {
            mutable_self.config.limits.max_memory_mb = 1024;
        }
        if (mutable_self.config.limits.max_file_descriptors == 0) {
            mutable_self.config.limits.max_file_descriptors = 65536;
        }
    }
};

// --- Minimal TOML Parser for our config schema ---
const Section = enum { root, http, jwt_verifier, nng, distributed_state, limits };

fn parseToml(self: *ConfigManager, input: []const u8) !void {
    // Initialize defaults
    try initDefaults(self);

    var section: Section = .root;
    var it = std.mem.tokenizeAny(u8, input, "\r\n");
    while (it.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t");
        if (line.len == 0) continue;
        if (line[0] == '#') continue;

        // Section header [section]
        if (line.len >= 3 and line[0] == '[' and line[line.len-1] == ']') {
            const name = std.mem.trim(u8, line[1..line.len-1], " \t");
            if (std.mem.eql(u8, name, "http")) section = .http
            else if (std.mem.eql(u8, name, "jwt_verifier")) section = .jwt_verifier
            else if (std.mem.eql(u8, name, "nng")) section = .nng
            else if (std.mem.eql(u8, name, "distributed_state")) section = .distributed_state
            else if (std.mem.eql(u8, name, "limits")) section = .limits
            else section = .root;
            continue;
        }

        // key = value
        const eq_pos_opt = std.mem.indexOfScalar(u8, line, '=');
        if (eq_pos_opt == null) continue;
        const eq_pos = eq_pos_opt.?;
        const key = std.mem.trim(u8, line[0..eq_pos], " \t");
        var value_str = std.mem.trim(u8, line[eq_pos+1..], " \t");
        // Strip inline comments
        if (std.mem.indexOfScalar(u8, value_str, '#')) |hash_pos| {
            value_str = std.mem.trim(u8, value_str[0..hash_pos], " \t");
        }

        switch (section) {
            .root => try parseRootToml(self, key, value_str),
            .http => try parseHttpToml(self, key, value_str),
            .jwt_verifier => try parseJwtToml(self, key, value_str),
            .nng => try parseNngToml(self, key, value_str),
            .distributed_state => try parseDistributedStateToml(self, key, value_str),
            .limits => try parseLimitsToml(self, key, value_str),
        }
    }
}

fn initDefaults(self: *ConfigManager) !void {
    self.config = ProxyConfig{
        .proxy_id = null,
        .log_level = .info,
        .metrics_enabled = true,
        .http = HTTPServerConfig{
            .bind_address = try self.allocator.dupe(u8, "0.0.0.0:8080"),
            .max_connections = 1_000_000,
            .connection_timeout_sec = 300,
            .keepalive_interval_sec = 30,
            .max_message_queue_size = 1000,
            .thread_pool_size = 0,
            .max_request_line_size = 8192,
            .max_header_size = 8192,
            .max_headers = 100,
            .rate_limit_per_ip = 100,
            .rate_limit_window_sec = 60,
            .cors_allowed_origins = try self.allocator.dupe(u8, "*"),
            .backpressure_policy = .drop_newest,
        },
        .jwt_verifier = JWTVerifierConfig{
            .webhook_url = try self.allocator.dupe(u8, ""),
            .timeout_ms = 5000,
            .retry_attempts = 3,
            .cache_ttl_sec = 300,
            .cache_max_size = 10000,
            .circuit_breaker_threshold = 10,
            .circuit_breaker_timeout_sec = 60,
            .rate_limit_per_sec = 1000,
            .require_authentication = true,
        },
        .nng = NNGConfig{
            .listen_addresses = &[_][]const u8{},
            .peer_addresses = &[_][]const u8{},
            .pub_buffer_size = 65536,
            .sub_buffer_size = 131072,
            .reconnect_interval_ms = 5000,
            .heartbeat_interval_sec = 30,
            .message_batch_size = 100,
            .message_batch_timeout_ms = 50,
        },
        .distributed_state = DistributedStateConfig{
            .gossip_interval_sec = 30,
            .bloom_filter_capacity = 1_000_000,
            .bloom_filter_fpr = 0.01,
            .vector_clock_cleanup_interval_sec = 3600,
            .max_subscription_events = 100_000,
            .merkle_tree_rebuild_threshold = 1000,
            .peer_timeout_sec = 180,
        },
        .limits = ResourceLimitsConfig{
            .max_memory_mb = 8192,
            .max_cpu_percent = 80,
            .max_network_mbps = 1000,
            .max_file_descriptors = 1_000_000,
        },
    };
}

fn unquoteBorrow(s: []const u8) []const u8 {
    var v = s;
    if (v.len >= 2 and ((v[0] == '"' and v[v.len-1] == '"') or (v[0] == '\'' and v[v.len-1] == '\''))) {
        v = v[1..v.len-1];
    }
    return v;
}

fn unescapeDup(self: *ConfigManager, s: []const u8) ![]const u8 {
    // Process common escapes: \n, \r, \t, \\ and \"
    var out = try self.allocator.alloc(u8, s.len);
    var j: usize = 0;
    var i: usize = 0;
    while (i < s.len) : (i += 1) {
        const c = s[i];
        if (c == '\\' and i + 1 < s.len) {
            const n = s[i + 1];
            switch (n) {
                'n' => out[j] = '\n',
                'r' => out[j] = '\r',
                't' => out[j] = '\t',
                '"' => out[j] = '"',
                '\\' => out[j] = '\\',
                else => out[j] = n,
            }
            j += 1;
            i += 1; // skip escape char
        } else {
            out[j] = c;
            j += 1;
        }
    }
    return out[0..j];
}

fn unquoteDup(self: *ConfigManager, s: []const u8) ![]const u8 {
    const uq = unquoteBorrow(s);
    // If there are no escapes, just dupe; otherwise unescape
    if (std.mem.indexOfScalar(u8, uq, '\\') == null) {
        return try self.allocator.dupe(u8, uq);
    }
    return try unescapeDup(self, uq);
}

fn parseBool(s: []const u8) bool {
    var buf: [16]u8 = undefined;
    const lower = std.ascii.lowerString(&buf, s[0..@min(s.len, buf.len)]);
    return std.mem.startsWith(u8, lower, "true");
}

fn parseArrayBorrow(self: *ConfigManager, s: []const u8) ![]const []const u8 {
    const inner_all = std.mem.trim(u8, s, " []");
    if (inner_all.len == 0) return &[_][]const u8{};
    var items = std.ArrayListUnmanaged([]const u8){};
    var start: usize = 0;
    var i: usize = 0;
    while (i <= inner_all.len) : (i += 1) {
        if (i == inner_all.len or inner_all[i] == ',') {
            const part = std.mem.trim(u8, inner_all[start..i], " \t");
            if (part.len != 0) {
                const val = unquoteBorrow(part);
                try items.append(self.allocator, val);
            }
            start = i + 1;
        }
    }
    return items.toOwnedSlice(self.allocator);
}

fn parseRootToml(self: *ConfigManager, key: []const u8, value: []const u8) !void {
    if (std.mem.eql(u8, key, "proxy_id")) {
        if (!std.mem.eql(u8, value, "null")) self.config.proxy_id = try unquoteDup(self, value);
    } else if (std.mem.eql(u8, key, "log_level")) {
        const v = std.mem.trim(u8, value, " \t");
        const lv = unquoteBorrow(v);
        if (std.mem.eql(u8, lv, "debug")) self.config.log_level = .debug
        else if (std.mem.eql(u8, lv, "info")) self.config.log_level = .info
        else if (std.mem.eql(u8, lv, "warn")) self.config.log_level = .warn
        else self.config.log_level = .error_;
    } else if (std.mem.eql(u8, key, "metrics_enabled")) {
        self.config.metrics_enabled = parseBool(value);
    }
}

fn parseHttpToml(self: *ConfigManager, key: []const u8, value: []const u8) !void {
    if (std.mem.eql(u8, key, "bind_address")) {
        self.allocator.free(self.config.http.bind_address);
        self.config.http.bind_address = try unquoteDup(self, value);
    }
    else if (std.mem.eql(u8, key, "max_connections")) {
        self.config.http.max_connections = std.fmt.parseInt(u32, value, 10) catch self.config.http.max_connections;
    } else if (std.mem.eql(u8, key, "connection_timeout_sec")) {
        self.config.http.connection_timeout_sec = std.fmt.parseInt(u32, value, 10) catch self.config.http.connection_timeout_sec;
    } else if (std.mem.eql(u8, key, "keepalive_interval_sec")) {
        self.config.http.keepalive_interval_sec = std.fmt.parseInt(u32, value, 10) catch self.config.http.keepalive_interval_sec;
    } else if (std.mem.eql(u8, key, "max_message_queue_size")) {
        self.config.http.max_message_queue_size = std.fmt.parseInt(u32, value, 10) catch self.config.http.max_message_queue_size;
    } else if (std.mem.eql(u8, key, "thread_pool_size")) {
        self.config.http.thread_pool_size = std.fmt.parseInt(u32, value, 10) catch self.config.http.thread_pool_size;
    } else if (std.mem.eql(u8, key, "max_request_line_size")) {
        self.config.http.max_request_line_size = std.fmt.parseInt(u32, value, 10) catch self.config.http.max_request_line_size;
    } else if (std.mem.eql(u8, key, "max_header_size")) {
        self.config.http.max_header_size = std.fmt.parseInt(u32, value, 10) catch self.config.http.max_header_size;
    } else if (std.mem.eql(u8, key, "max_headers")) {
        self.config.http.max_headers = std.fmt.parseInt(u32, value, 10) catch self.config.http.max_headers;
    } else if (std.mem.eql(u8, key, "rate_limit_per_ip")) {
        self.config.http.rate_limit_per_ip = std.fmt.parseInt(u32, value, 10) catch self.config.http.rate_limit_per_ip;
    } else if (std.mem.eql(u8, key, "rate_limit_window_sec")) {
        self.config.http.rate_limit_window_sec = std.fmt.parseInt(u32, value, 10) catch self.config.http.rate_limit_window_sec;
    } else if (std.mem.eql(u8, key, "cors_allowed_origins")) {
        self.allocator.free(self.config.http.cors_allowed_origins);
        self.config.http.cors_allowed_origins = try unquoteDup(self, value);
    } else if (std.mem.eql(u8, key, "backpressure_policy")) {
        const pol = unquoteBorrow(value);
        if (std.mem.eql(u8, pol, "drop_newest")) {
            self.config.http.backpressure_policy = .drop_newest;
        } else if (std.mem.eql(u8, pol, "drop_oldest")) {
            self.config.http.backpressure_policy = .drop_oldest;
        } else if (std.mem.eql(u8, pol, "disconnect")) {
            self.config.http.backpressure_policy = .disconnect;
        } else {
            self.config.http.backpressure_policy = .drop_newest;
        }
    }
}

fn parseJwtToml(self: *ConfigManager, key: []const u8, value: []const u8) !void {
    if (std.mem.eql(u8, key, "webhook_url")) {
        self.allocator.free(self.config.jwt_verifier.webhook_url);
        self.config.jwt_verifier.webhook_url = try unquoteDup(self, value);
    }
    else if (std.mem.eql(u8, key, "timeout_ms")) {
        self.config.jwt_verifier.timeout_ms = std.fmt.parseInt(u32, value, 10) catch self.config.jwt_verifier.timeout_ms;
    } else if (std.mem.eql(u8, key, "retry_attempts")) {
        self.config.jwt_verifier.retry_attempts = std.fmt.parseInt(u8, value, 10) catch self.config.jwt_verifier.retry_attempts;
    } else if (std.mem.eql(u8, key, "cache_ttl_sec")) {
        self.config.jwt_verifier.cache_ttl_sec = std.fmt.parseInt(u32, value, 10) catch self.config.jwt_verifier.cache_ttl_sec;
    } else if (std.mem.eql(u8, key, "cache_max_size")) {
        self.config.jwt_verifier.cache_max_size = std.fmt.parseInt(u32, value, 10) catch self.config.jwt_verifier.cache_max_size;
    } else if (std.mem.eql(u8, key, "circuit_breaker_threshold")) {
        self.config.jwt_verifier.circuit_breaker_threshold = std.fmt.parseInt(u8, value, 10) catch self.config.jwt_verifier.circuit_breaker_threshold;
    } else if (std.mem.eql(u8, key, "circuit_breaker_timeout_sec")) {
        self.config.jwt_verifier.circuit_breaker_timeout_sec = std.fmt.parseInt(u32, value, 10) catch self.config.jwt_verifier.circuit_breaker_timeout_sec;
    } else if (std.mem.eql(u8, key, "rate_limit_per_sec")) {
        self.config.jwt_verifier.rate_limit_per_sec = std.fmt.parseInt(u32, value, 10) catch self.config.jwt_verifier.rate_limit_per_sec;
    } else if (std.mem.eql(u8, key, "require_authentication")) {
        self.config.jwt_verifier.require_authentication = std.mem.eql(u8, value, "true");
    }
}

fn parseNngToml(self: *ConfigManager, key: []const u8, value: []const u8) !void {
    if (std.mem.eql(u8, key, "listen_addresses")) {
        self.allocator.free(self.config.nng.listen_addresses);
        self.config.nng.listen_addresses = try parseArrayBorrow(self, value);
    } else if (std.mem.eql(u8, key, "peer_addresses")) {
        self.allocator.free(self.config.nng.peer_addresses);
        self.config.nng.peer_addresses = try parseArrayBorrow(self, value);
    } else if (std.mem.eql(u8, key, "pub_buffer_size")) {
        self.config.nng.pub_buffer_size = std.fmt.parseInt(u32, value, 10) catch self.config.nng.pub_buffer_size;
    } else if (std.mem.eql(u8, key, "sub_buffer_size")) {
        self.config.nng.sub_buffer_size = std.fmt.parseInt(u32, value, 10) catch self.config.nng.sub_buffer_size;
    } else if (std.mem.eql(u8, key, "reconnect_interval_ms")) {
        self.config.nng.reconnect_interval_ms = std.fmt.parseInt(u32, value, 10) catch self.config.nng.reconnect_interval_ms;
    } else if (std.mem.eql(u8, key, "heartbeat_interval_sec")) {
        self.config.nng.heartbeat_interval_sec = std.fmt.parseInt(u32, value, 10) catch self.config.nng.heartbeat_interval_sec;
    } else if (std.mem.eql(u8, key, "message_batch_size")) {
        self.config.nng.message_batch_size = std.fmt.parseInt(u32, value, 10) catch self.config.nng.message_batch_size;
    } else if (std.mem.eql(u8, key, "message_batch_timeout_ms")) {
        self.config.nng.message_batch_timeout_ms = std.fmt.parseInt(u32, value, 10) catch self.config.nng.message_batch_timeout_ms;
    }
}

fn parseDistributedStateToml(self: *ConfigManager, key: []const u8, value: []const u8) !void {
    if (std.mem.eql(u8, key, "gossip_interval_sec")) {
        self.config.distributed_state.gossip_interval_sec = std.fmt.parseInt(u32, value, 10) catch self.config.distributed_state.gossip_interval_sec;
    } else if (std.mem.eql(u8, key, "bloom_filter_capacity")) {
        self.config.distributed_state.bloom_filter_capacity = std.fmt.parseInt(u32, value, 10) catch self.config.distributed_state.bloom_filter_capacity;
    } else if (std.mem.eql(u8, key, "bloom_filter_fpr")) {
        self.config.distributed_state.bloom_filter_fpr = std.fmt.parseFloat(f64, value) catch self.config.distributed_state.bloom_filter_fpr;
    } else if (std.mem.eql(u8, key, "vector_clock_cleanup_interval_sec")) {
        self.config.distributed_state.vector_clock_cleanup_interval_sec = std.fmt.parseInt(u32, value, 10) catch self.config.distributed_state.vector_clock_cleanup_interval_sec;
    } else if (std.mem.eql(u8, key, "max_subscription_events")) {
        self.config.distributed_state.max_subscription_events = std.fmt.parseInt(u32, value, 10) catch self.config.distributed_state.max_subscription_events;
    } else if (std.mem.eql(u8, key, "merkle_tree_rebuild_threshold")) {
        self.config.distributed_state.merkle_tree_rebuild_threshold = std.fmt.parseInt(u32, value, 10) catch self.config.distributed_state.merkle_tree_rebuild_threshold;
    } else if (std.mem.eql(u8, key, "peer_timeout_sec")) {
        self.config.distributed_state.peer_timeout_sec = std.fmt.parseInt(u32, value, 10) catch self.config.distributed_state.peer_timeout_sec;
    }
}

fn parseLimitsToml(self: *ConfigManager, key: []const u8, value: []const u8) !void {
    if (std.mem.eql(u8, key, "max_memory_mb")) {
        self.config.limits.max_memory_mb = std.fmt.parseInt(u32, value, 10) catch self.config.limits.max_memory_mb;
    } else if (std.mem.eql(u8, key, "max_cpu_percent")) {
        self.config.limits.max_cpu_percent = std.fmt.parseInt(u8, value, 10) catch self.config.limits.max_cpu_percent;
    } else if (std.mem.eql(u8, key, "max_network_mbps")) {
        self.config.limits.max_network_mbps = std.fmt.parseInt(u32, value, 10) catch self.config.limits.max_network_mbps;
    } else if (std.mem.eql(u8, key, "max_file_descriptors")) {
        self.config.limits.max_file_descriptors = std.fmt.parseInt(u32, value, 10) catch self.config.limits.max_file_descriptors;
    }
}
