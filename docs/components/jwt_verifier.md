# JWT Verification Service

## Overview

The JWT Verification Service is responsible for verifying JWT tokens via webhook, caching verification results, implementing circuit breaker for webhook failures, and rate limiting verification requests.

## Responsibilities

- Verify JWT tokens via webhook
- Cache verification results
- Implement circuit breaker for webhook failures
- Rate limit verification requests

## Configuration

```zig
const JWTVerifierConfig = struct {
    webhook_url: []const u8,           // "https://auth.example.com/verify"
    timeout_ms: u32,                   // 5000 (5 seconds)
    retry_attempts: u8,                // 3
    cache_ttl_sec: u32,               // 300 (5 minutes)
    circuit_breaker_threshold: u8,     // 10 failures
    circuit_breaker_timeout_sec: u32,  // 60 seconds
    rate_limit_per_sec: u32,          // 1000 requests/sec
};
```

## Webhook Request Format

```json
POST /verify
Content-Type: application/json

{
  "jwt": "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9...",
  "uuid": "550e8400-e29b-41d4-a716-446655440000",
  "proxy_id": "proxy-01",
  "timestamp": 1640995200
}
```

## Webhook Response Format

```json
{
  "valid": true,
  "user_id": "user123",
  "expires_at": 1640998800,
  "permissions": ["read", "write"]
}
```

## API Methods

```zig
pub const JWTVerifier = struct {
    pub async fn verify(jwt: []const u8, topic: TopicId) !VerificationResult;
    pub async fn invalidateCache(jwt_hash: [32]u8) !void;
    pub fn getCircuitBreakerState() CircuitBreakerState;
};

pub const VerificationResult = struct {
    valid: bool,
    user_id: ?[]const u8,
    expires_at: ?i64,
    cached: bool,
};
```

## Implementation Details

### Token Verification Process

1. **Hash Calculation**: Calculate a hash of the JWT token for caching purposes
2. **Cache Check**: Check if a valid verification result exists in the cache
3. **Webhook Call**: If not cached, call the verification webhook
4. **Result Caching**: Cache successful verification results
5. **Response**: Return the verification result

### Caching Mechanism

The service implements a time-based caching mechanism to reduce the number of webhook calls:
- Verification results are cached for a configurable TTL (default 5 minutes)
- Cache keys are computed using a secure hash of the JWT token
- Cache invalidation is supported for security purposes

### Circuit Breaker Pattern

To handle webhook service failures gracefully:
- Tracks consecutive failures
- Opens circuit after a threshold is reached (default 10 failures)
- Prevents further calls while circuit is open for a timeout period (default 60 seconds)
- Automatically resets after the timeout period

### Rate Limiting

To prevent overwhelming the webhook service:
- Implements a token bucket rate limiter
- Configurable requests per second limit (default 1000)
- Blocks excess requests until capacity is available

## Performance Considerations

- Caching reduces webhook calls and improves response times
- Circuit breaker prevents cascading failures
- Rate limiting protects both the proxy and the webhook service
- Async operations prevent blocking the main execution thread

## Error Handling

- Webhook timeouts are handled gracefully with retries
- Failed verifications are not cached to prevent security issues
- Circuit breaker prevents repeated failed calls during outages
- Proper error logging for monitoring and debugging