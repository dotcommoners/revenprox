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

// JWTVerifier is responsible for verifying JWT tokens
pub const JWTVerifier = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    // Simple cache implementation using a HashMap
    cache: std.StringHashMap(VerificationResult),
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
            .cache = std.StringHashMap(VerificationResult).init(allocator),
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
            if (entry.value_ptr.user_id) |user_id| {
                self.allocator.free(user_id);
            }
        }
        self.cache.deinit();
    }

    // Verify a JWT token
    pub fn verify(self: *JWTVerifier, jwt: []const u8, topic: [16]u8) !VerificationResult {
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

        // Check cache first
        if (self.cache.get(jwt_hash)) |cached_result| {
            return VerificationResult{
                .valid = cached_result.valid,
                .user_id = if (cached_result.user_id) |uid| try self.allocator.dupe(u8, uid) else null,
                .expires_at = cached_result.expires_at,
                .cached = true,
            };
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

        // Cache the result
        try self.cache.put(try self.allocator.dupe(u8, jwt_hash), result);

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
        // Simple hash implementation - in a real system, you'd use a proper cryptographic hash
        var hash: [32]u8 = undefined;
        var i: usize = 0;
        while (i < jwt.len and i < 32) : (i += 1) {
            hash[i] = jwt[i];
        }
        // Pad with zeros if needed
        while (i < 32) : (i += 1) {
            hash[i] = 0;
        }
        return try self.allocator.dupe(u8, &hash);
    }

    // Call the webhook to verify the JWT
    fn callWebhook(self: *JWTVerifier, jwt: []const u8, topic: [16]u8) !VerificationResult {
        // Create HTTP client
        var client = std.http.Client{ .allocator = self.allocator };
        defer client.deinit();
        
        // Parse the webhook URL
        const url = self.config.config.jwt_verifier.webhook_url;
        const uri = try std.Uri.parse(url);
        
        // Create request body
        var body_buffer: [1024]u8 = undefined;
        const body = try std.fmt.bufPrint(&body_buffer, "{{\"jwt\":\"{s}\",\"topic\":\"{}\"}}", .{ jwt, std.fmt.fmtSliceHexLower(&topic) });
        
        // Make HTTP POST request
        var req = try client.open(.POST, uri, .{});
        defer req.close();
        
        // Set headers
        req.headers.content_type = .{ .utf8 = "application/json" };
        req.headers.content_length = body.len;
        
        // Set timeout
        req.timeout = self.config.config.jwt_verifier.timeout_ms * std.time.ns_per_ms;
        
        // Send request
        try req.send();
        try req.writeAll(body);
        try req.finish();
        try req.wait();
        
        // Check response status
        if (req.status != .ok) {
            std.debug.print("Webhook returned status: {s}\n", .{@tagName(req.status)});
            return error.WebhookFailed;
        }
        
        // Read response body
        var response_buffer: [1024]u8 = undefined;
        const response_body = try req.readAll(response_buffer[0..]);
        
        // Parse JSON response
        var parsed = try std.json.parseFromSlice(std.json.Value, response_body, .{});
        defer parsed.deinit();
        
        // Extract fields from response
        const valid = parsed.value.object.get("valid") orelse return error.InvalidResponse;
        const user_id_value = parsed.value.object.get("user_id") orelse return error.InvalidResponse;
        const expires_at_value = parsed.value.object.get("expires_at") orelse return error.InvalidResponse;
        
        // Convert to appropriate types
        const is_valid = valid == .bool and valid.bool;
        const user_id = if (user_id_value == .string) try self.allocator.dupe(u8, user_id_value.string) else null;
        const expires_at = if (expires_at_value == .integer) expires_at_value.integer else null;
        
        std.debug.print("Webhook verification result - valid: {}, user_id: {s}, expires_at: {}\n", .{ 
            is_valid, 
            user_id orelse "null", 
            expires_at orelse 0 
        });
        
        return VerificationResult{
            .valid = is_valid,
            .user_id = user_id,
            .expires_at = expires_at,
            .cached = false,
        };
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