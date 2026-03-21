# HTTP Server Examples in Zig 0.15.1

This directory contains examples of creating TCP and HTTP servers in Zig 0.15.1 using only the standard library.

## Examples Included

1. **TCP Server** (`tcp_server.zig`) - A basic TCP echo server
2. **HTTP Server** (`http_server.zig`) - A simple HTTP server that responds to all requests with "Hello, World!"
3. **Advanced HTTP Server** (`advanced_http_server.zig`) - A more complete HTTP server with routing

## How to Build and Run

To build and run these examples, you can use the following commands:

```bash
# Build all examples
zig build examples

# Run the TCP server example
zig build run-tcp

# Run the basic HTTP server example
zig build run-http

# Run the advanced HTTP server example
zig build run-advanced-http
```

Alternatively, you can compile and run each example directly:

```bash
# Compile and run TCP server
zig run src/examples/tcp_server.zig

# Compile and run HTTP server
zig run src/examples/http_server.zig

# Compile and run advanced HTTP server
zig run src/examples/advanced_http_server.zig
```

## Testing the Servers

Once running, you can test the servers with various tools:

### TCP Server (port 8080)
```bash
# Using telnet
telnet 127.0.0.1 8080

# Using netcat
nc 127.0.0.1 8080
```

### HTTP Servers
```bash
# Using curl
curl http://127.0.0.1:8081/
curl http://127.0.0.1:8082/
curl http://127.0.0.1:8082/health
```

## Key Concepts Demonstrated

1. **TCP Server Creation**:
   - Using `std.net.StreamServer.init()` to create a server
   - Binding to an address with `std.net.Address.parseIp()`
   - Listening for connections with `server.listen()`
   - Accepting connections with `server.accept()`

2. **HTTP Request Handling**:
   - Reading data from client connections
   - Basic HTTP request parsing
   - Constructing proper HTTP responses
   - Handling different routes/endpoints

3. **Concurrent Connection Handling**:
   - Using `std.Thread.spawn()` to handle multiple clients
   - Proper resource cleanup with `defer`

4. **Error Handling**:
   - Proper error handling with Zig's error system
   - Graceful degradation when errors occur

These examples demonstrate the core concepts needed to build TCP and HTTP servers in Zig 0.15.1 using only the standard library.