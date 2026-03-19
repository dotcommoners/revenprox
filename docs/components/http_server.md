# HTTP Server Component

## Overview

The HTTP Server component is responsible for accepting SSE connections, managing the client connection lifecycle, and sending SSE-formatted messages to clients. It serves as the primary interface between clients and the SSE proxy system.

## Responsibilities

- Accept SSE connections on `/events/{uuid}?jwt={token}`
- Extract UUID and JWT from request
- Manage client connection lifecycle
- Send SSE-formatted messages to clients

## Configuration

```zig
const HTTPServerConfig = struct {
    bind_address: []const u8,        // "0.0.0.0:8080"
    max_connections: u32,            // 1_000_000
    connection_timeout_sec: u32,     // 300 (5 minutes)
    keepalive_interval_sec: u32,     // 30
    max_message_queue_size: u32,     // 1000 messages
    thread_pool_size: u32,           // std.Thread.getCpuCount()
};
```

## API Methods

```zig
pub const HTTPServer = struct {
    pub async fn start(config: HTTPServerConfig) !void;
    pub async fn stop() !void;
    pub async fn handleConnection(request: HTTPRequest) !void;
    pub async fn broadcastToConnection(conn_id: ConnectionId, event: SSEEvent) !void;
};
```

## SSE Event Format

```
id: {event_id}
event: {event_type}
data: {json_data}

```

## Implementation Details

### Connection Handling

When a client connects to the SSE endpoint, the HTTP server:

1. Parses the request to extract the UUID and JWT token
2. Validates the request format and required headers
3. Passes the connection to the Connection Pool Manager for further processing
4. Maintains the HTTP connection open for SSE streaming

### Message Broadcasting

The server can broadcast messages to specific connections through the `broadcastToConnection` method, which is typically called by other components in the system when a message needs to be delivered to a specific client.

### Connection Lifecycle Management

The server manages the complete lifecycle of client connections:

1. **Connection Establishment**: Validate and accept new connections
2. **Active Connection**: Maintain connection state and handle keep-alive
3. **Connection Termination**: Clean up resources when connections close

## Performance Considerations

- Uses async I/O to handle a large number of concurrent connections efficiently
- Implements connection timeouts to prevent resource exhaustion
- Uses a thread pool to distribute connection handling workload
- Implements message queuing to handle backpressure

## Error Handling

- Connection timeouts are handled gracefully with proper cleanup
- Malformed requests are rejected with appropriate HTTP error codes
- Internal errors are logged and don't affect other connections