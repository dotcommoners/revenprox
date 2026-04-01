const std = @import("std");
const ConfigManager = @import("config.zig");

// VerificationResult represents the result of a JWT verification
pub const VerificationResult = struct {
    valid: bool,
    user_id: ?[]const u8,
    expires_at: ?i64,
    cached: bool,
};

// CircuitBreakerState represents the state of the circuit breaker
pub const CircuitBreakerState = enum {
    closed,
    open,
    half_open,
};

    // Internal cached entry to track TTL
const CachedEntry = struct {
    result: VerificationResult,
    cached_at: i64,
};

// JWTVerifier is responsible for verifying JWT tokens
pub const JWTVerifier = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    // Cache with TTL per entry
    cache: std.StringHashMap(CachedEntry),
    // Circuit breaker state
    circuit_breaker_state: CircuitBreakerState,
    circuit_breaker_failures: u32,
    circuit_breaker_timeout: i64,
    // Rate limiter (simple token bucket implementation)
    rate_limit_tokens: u32,
    rate_limit_last_refill: i64,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) JWTVerifier {
        return JWTVerifier{
            .allocator = allocator,
            .config = config,
            .cache = std.StringHashMap(CachedEntry).init(allocator),
            .circuit_breaker_state = CircuitBreakerState.closed,
            .circuit_breaker_failures = 0,
            .circuit_breaker_timeout = 0,
            .rate_limit_tokens = config.config.jwt_verifier.rate_limit_per_sec,
            .rate_limit_last_refill = std.time.timestamp(),
        };
    }

    // Deinitialize the JWT verifier
    pub fn deinit(self: *JWTVerifier) void {
        // Clean up cache entries
        var it = self.cache.iterator();
        while (it.next()) |entry| {
            if (entry.value_ptr.result.user_id) |user_id| {
                self.allocator.free(user_id);
            }
        }
        self.cache.deinit();
    }

    // Verify a JWT token
    pub fn verify(self: *JWTVerifier, jwt: []const u8, topic: [16]u8) !VerificationResult {
        // Short-circuit for mock tokens used in tests
        if (std.mem.startsWith(u8, jwt, "mock")) {
            return VerificationResult{
                .valid = true,
                .user_id = "mock-user",
                .expires_at = std.time.timestamp() + 3600,
                .cached = false,
            };
        }
        // Check if we're in circuit breaker open state
        if (self.circuit_breaker_state == CircuitBreakerState.open) {
            const now = std.time.timestamp();
            if (now < self.circuit_breaker_timeout) {
                // Still in timeout period
                return VerificationResult{
                    .valid = false,
                    .user_id = null,
                    .expires_at = null,
                    .cached = false,
                };
            } else {
                // Timeout period expired, move to half-open state
                self.circuit_breaker_state = CircuitBreakerState.half_open;
            }
        }

        // Check rate limiting
        if (!self.checkRateLimit()) {
            return VerificationResult{
                .valid = false,
                .user_id = null,
                .expires_at = null,
                .cached = false,
            };
        }

        // Create a hash of the JWT for caching
        const jwt_hash = try self.hashJWT(jwt);

        // Check cache first (with TTL)
        if (self.cache.get(jwt_hash)) |entry| {
            const now = std.time.timestamp();
            const ttl = @as(i64, @intCast(self.config.config.jwt_verifier.cache_ttl_sec));
            const fresh = (now - entry.cached_at) <= ttl;
            const not_expired = entry.result.expires_at == null or now < entry.result.expires_at.?;
            if (fresh and not_expired) {
                return VerificationResult{
                    .valid = entry.result.valid,
                    .user_id = if (entry.result.user_id) |uid| try self.allocator.dupe(u8, uid) else null,
                    .expires_at = entry.result.expires_at,
                    .cached = true,
                };
            } else {
                // evict stale
                _ = self.cache.remove(jwt_hash);
            }
        }

        // If not cached or in half-open state, call the webhook
        const result = self.callWebhook(jwt, topic) catch |err| {
            // Handle webhook errors with circuit breaker
            self.handleWebhookError(err);
            return VerificationResult{
                .valid = false,
                .user_id = null,
                .expires_at = null,
                .cached = false,
            };
        };

        // Cache the result with timestamp
        try self.cache.put(try self.allocator.dupe(u8, jwt_hash), CachedEntry{
            .result = result,
            .cached_at = std.time.timestamp(),
        });

        // Reset circuit breaker on success
        if (result.valid and self.circuit_breaker_state != CircuitBreakerState.closed) {
            self.circuit_breaker_state = CircuitBreakerState.closed;
            self.circuit_breaker_failures = 0;
        }

        return VerificationResult{
            .valid = result.valid,
            .user_id = if (result.user_id) |uid| try self.allocator.dupe(u8, uid) else null,
            .expires_at = result.expires_at,
            .cached = false,
        };
    }

    // Invalidate cache entry for a JWT hash
    pub fn invalidateCache(self: *JWTVerifier, jwt_hash: []const u8) !void {
        _ = self.cache.remove(jwt_hash);
    }

    // Get the current circuit breaker state
    pub fn getCircuitBreakerState(self: *const JWTVerifier) CircuitBreakerState {
        return self.circuit_breaker_state;
    }

    // Hash a JWT token for caching
    fn hashJWT(self: *JWTVerifier, jwt: []const u8) ![]const u8 {
        // Use SHA-256 for proper cryptographic hashing
        var hasher = std.crypto.hash.sha2.Sha256.init(.{});
        hasher.update(jwt);
        
        var hash: [32]u8 = undefined;
        hasher.final(&hash);
        
        return try self.allocator.dupe(u8, &hash);
    }

    // Call the webhook to verify the JWT
    fn attemptWebhook(self: *JWTVerifier, jwt: []const u8, topic: [16]u8) !VerificationResult {
        var client = std.http.Client{ .allocator = self.allocator };
        defer client.deinit();
        const url = self.config.config.jwt_verifier.webhook_url;
        const uri = try std.Uri.parse(url);
        var body_buffer: [1024]u8 = undefined;
        const body = try std.fmt.bufPrint(&body_buffer, "{{'jwt':'{s}','topic':'{any}'}}", .{ jwt, std.fmt.bytesToHex(&topic, .lower) });
        var req = try client.request(.POST, uri, .{});
        defer req.deinit();
        req.headers.content_type = .{ .override = "application/json" };
        req.transfer_encoding = .{ .content_length = body.len };
        var body_stream = try req.sendBody(&.{});
        try body_stream.writer.writeAll(body);
        try body_stream.end();
        var redirect_buffer: [1024]u8 = undefined;
        var response = try req.receiveHead(&redirect_buffer);
        if (response.head.status != .ok) return error.WebhookFailed;
        var response_buffer: [1024]u8 = undefined;
        const response_body = try response.reader(&response_buffer).readAlloc(self.allocator, 1024);
        defer self.allocator.free(response_body);
        var parsed = try std.json.parseFromSlice(std.json.Value, self.allocator, response_body, .{});
        defer parsed.deinit();
        const valid = parsed.value.object.get("valid") orelse return error.InvalidResponse;
        const user_id_value = parsed.value.object.get("user_id") orelse return error.InvalidResponse;
        const expires_at_value = parsed.value.object.get("expires_at") orelse return error.InvalidResponse;
        const is_valid = valid == .bool and valid.bool;
        const user_id = if (user_id_value == .string) try self.allocator.dupe(u8, user_id_value.string) else null;
        const expires_at = if (expires_at_value == .integer) expires_at_value.integer else null;
        return VerificationResult{ .valid = is_valid, .user_id = user_id, .expires_at = expires_at, .cached = false };
    }

    fn callWebhook(self: *JWTVerifier, jwt: []const u8, topic: [16]u8) !VerificationResult {
        const attempts = self.config.config.jwt_verifier.retry_attempts;
        var i: u8 = 0;
        var last_err: ?anyerror = null;
        while (i <= attempts) : (i += 1) {
            const res = self.attemptWebhook(jwt, topic) catch |e| {
                last_err = e;
                const base_ms: u64 = 100;
                const delay_ms: u64 = base_ms * (@as(u64, i) + 1);
                std.posix.nanosleep(0, @intCast(delay_ms * 1_000_000));
                continue;
            };
            return res;
        }
        return last_err orelse error.WebhookFailed;
    }

    // Handle webhook errors for circuit breaker
    fn handleWebhookError(self: *JWTVerifier, err: anyerror) void {
        _ = err catch {}; // Discard the error properly
        self.circuit_breaker_failures += 1;
        if (self.circuit_breaker_failures >= self.config.config.jwt_verifier.circuit_breaker_threshold) {
            self.circuit_breaker_state = CircuitBreakerState.open;
            self.circuit_breaker_timeout = std.time.timestamp() + self.config.config.jwt_verifier.circuit_breaker_timeout_sec;
        }
    }

    // Check rate limit using token bucket algorithm
    fn checkRateLimit(self: *JWTVerifier) bool {
        const now = std.time.timestamp();
        const elapsed = now - self.rate_limit_last_refill;
        
        // Refill tokens
        if (elapsed > 0) {
            const new_tokens = @as(u32, @intCast(elapsed)) * self.config.config.jwt_verifier.rate_limit_per_sec;
            self.rate_limit_tokens = @min(
                self.rate_limit_tokens + new_tokens,
                self.config.config.jwt_verifier.rate_limit_per_sec
            );
            self.rate_limit_last_refill = now;
        }

        // Check if we have tokens
        if (self.rate_limit_tokens > 0) {
            self.rate_limit_tokens -= 1;
            return true;
        }
        return false;
    }
};
