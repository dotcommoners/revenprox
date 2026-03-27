const std = @import("std");

// LogLevel enum
pub const LogLevel = enum {
    debug,
    info,
    warn,
    error_,
};

// HTTPServerConfig struct
pub const HTTPServerConfig = struct {
    bind_address: []const u8,
    max_connections: u32,
    connection_timeout_sec: u32,
    keepalive_interval_sec: u32,
    max_message_queue_size: u32,
    thread_pool_size: u32,
};

// JWTVerifierConfig struct
pub const JWTVerifierConfig = struct {
    webhook_url: []const u8,
    timeout_ms: u32,
    retry_attempts: u8,
    cache_ttl_sec: u32,
    circuit_breaker_threshold: u8,
    circuit_breaker_timeout_sec: u32,
    rate_limit_per_sec: u32,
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

    // Load configuration from file
    pub fn loadFromFile(self: *ConfigManager, file_path: []const u8) !void {
        // Read the file content
        const file_content = try std.fs.cwd().readFileAlloc(self.allocator, file_path, 1024 * 1024);
        // Store the content so it stays alive
        self.parsed_content = file_content;

        // Parse the YAML-like content
        try self.parseConfig(file_content);
    }

    // Deinitialize and free allocated memory
    pub fn deinit(self: *ConfigManager) void {
        // Free the parsed content
        if (self.parsed_content) |content| {
            self.allocator.free(content);
            self.parsed_content = null;
        }
        
        // Free copied string values
        if (self.config.proxy_id) |proxy_id| {
            self.allocator.free(proxy_id);
        }
        self.allocator.free(self.config.http.bind_address);
        self.allocator.free(self.config.jwt_verifier.webhook_url);
        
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
            },
            .jwt_verifier = JWTVerifierConfig{
                .webhook_url = "https://auth.example.com/verify",
                .timeout_ms = 5000,
                .retry_attempts = 3,
                .cache_ttl_sec = 300,
                .circuit_breaker_threshold = 10,
                .circuit_breaker_timeout_sec = 60,
                .rate_limit_per_sec = 1000,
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
        // TODO: Implement validation logic
        _ = self; // Mark as used
    }
};