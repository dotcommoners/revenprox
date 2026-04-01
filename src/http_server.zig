const std = @import("std");
const ConfigManager = @import("config.zig");
const ConnectionPool = @import("connection_pool.zig");
const JWTVerifier = @import("jwt_verifier.zig");
const Logger = @import("logger.zig");
const Metrics = @import("metrics.zig");
const NNGWrapper = @import("nng_wrapper.zig");

// ThreadPool provides bounded concurrency for handling connections
pub const ThreadPool = struct {
    workers: []std.Thread,
    work_queue: WorkQueue,
    running: std.atomic.Value(bool),
    allocator: std.mem.Allocator,
    cond: std.Thread.Condition = .{},
    mutex: std.Thread.Mutex = .{},
    server: *HTTPServer,

    const WorkItem = struct {
        client: std.net.Server.Connection,
    };

    const WorkQueue = struct {
        items: []?WorkItem,
        head: usize = 0,
        tail: usize = 0,
        count: usize = 0,
        capacity: usize,

        fn init(allocator: std.mem.Allocator, capacity: usize) !WorkQueue {
            const items = try allocator.alloc(?WorkItem, capacity);
            @memset(items, null);
            return WorkQueue{
                .items = items,
                .capacity = capacity,
            };
        }

        fn deinit(self: *WorkQueue, allocator: std.mem.Allocator) void {
            allocator.free(self.items);
        }

        fn push(self: *WorkQueue, item: WorkItem) bool {
            if (self.count >= self.capacity) {
                return false;
            }
            self.items[self.tail] = item;
            self.tail = (self.tail + 1) % self.capacity;
            self.count += 1;
            return true;
        }

        fn pop(self: *WorkQueue) ?WorkItem {
            if (self.count == 0) {
                return null;
            }
            const item = self.items[self.head];
            self.items[self.head] = null;
            self.head = (self.head + 1) % self.capacity;
            self.count -= 1;
            return item;
        }
    };

    pub fn init(allocator: std.mem.Allocator, num_workers: u32, queue_size: u32, server: *HTTPServer) !*ThreadPool {
        const pool = try allocator.create(ThreadPool);
        pool.* = ThreadPool{
            .workers = try allocator.alloc(std.Thread, num_workers),
            .work_queue = try WorkQueue.init(allocator, queue_size),
            .running = std.atomic.Value(bool).init(true),
            .allocator = allocator,
            .server = server,
        };

        // Start worker threads
        for (pool.workers, 0..) |*worker, i| {
            worker.* = try std.Thread.spawn(.{}, workerLoop, .{pool});
            _ = i;
        }

        return pool;
    }

    pub fn deinit(self: *ThreadPool) void {
        // Signal workers to stop
        self.running.store(false, .seq_cst);

        // Wake all workers
        self.mutex.lock();
        self.cond.broadcast();
        self.mutex.unlock();

        // Wait for workers to finish
        for (self.workers) |worker| {
            worker.join();
        }

        self.work_queue.deinit(self.allocator);
        self.allocator.free(self.workers);
        self.allocator.destroy(self);
    }

    pub fn submit(self: *ThreadPool, work: WorkItem) bool {
        self.mutex.lock();
        defer self.mutex.unlock();

        if (!self.work_queue.push(work)) {
            return false;
        }
        self.cond.signal();
        return true;
    }

    fn workerLoop(self: *ThreadPool) void {
        while (self.running.load(.seq_cst)) {
            var work_item: ?WorkItem = null;

            {
                self.mutex.lock();
                defer self.mutex.unlock();

                // Wait for work or shutdown
                while (self.work_queue.count == 0 and self.running.load(.seq_cst)) {
                    self.cond.wait(&self.mutex);
                }

                if (!self.running.load(.seq_cst)) {
                    break;
                }

                work_item = self.work_queue.pop();
            }

            // Process work item outside of lock
            if (work_item) |item| {
                self.server.handleClientConnectionWrapper(item.client);
            }
        }
    }
};

// HTTPRequest represents an incoming HTTP request
pub const HTTPRequest = struct {
    method: []const u8,
    uri: []const u8,
    headers: std.StringHashMap([]const u8),
    body: []const u8,
};

// HTTPResponse represents an HTTP response
pub const HTTPResponse = struct {
    status_code: u16,
    headers: std.StringHashMap([]const u8),
    body: []const u8,
};

// HTTPServer represents the HTTP server component
pub const HTTPServer = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    server: ?std.net.Server = null,
    connection_pool: ?*ConnectionPool.ConnectionPool = null,
    jwt_verifier: ?*JWTVerifier.JWTVerifier = null,
    metrics: ?*Metrics.MetricsCollector = null,
    logger: Logger.Logger,
    running: bool = false,
    // Atomic counter for active connections (thread-safe)
    active_connection_count: std.atomic.Value(u32) = std.atomic.Value(u32).init(0),
    // Thread pool for bounded concurrency
    thread_pool: ?*ThreadPool = null,
    // Server loop thread handle
    server_thread: ?std.Thread = null,
    // Rate limiting: track connection counts per IP
    rate_limit_map: std.StringHashMap(RateLimitEntry) = undefined,
    rate_limit_mutex: std.Thread.Mutex = .{},

    const RateLimitEntry = struct {
        count: u32,
        window_start: i64,
    };

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager, conn_pool: *ConnectionPool.ConnectionPool, jwt_ver: *JWTVerifier.JWTVerifier, metrics: ?*Metrics.MetricsCollector) HTTPServer {
        const log_level: Logger.LogLevel = switch (config.config.log_level) {
            .debug => Logger.LogLevel.debug,
            .info => Logger.LogLevel.info,
            .warn => Logger.LogLevel.warn,
            .error_ => Logger.LogLevel.error_,
        };
        
        const logger = Logger.Logger.init(allocator, log_level);
        
        return HTTPServer{
            .allocator = allocator,
            .config = config,
            .connection_pool = conn_pool,
            .jwt_verifier = jwt_ver,
            .metrics = metrics,
            .logger = logger,
            .rate_limit_map = std.StringHashMap(RateLimitEntry).init(allocator),
        };
    }

    // Check if an IP is rate limited
    fn isRateLimited(self: *HTTPServer, ip: []const u8) bool {
        const limit = self.config.config.http.rate_limit_per_ip;
        const window = self.config.config.http.rate_limit_window_sec;
        const now = std.time.timestamp();

        self.rate_limit_mutex.lock();
        defer self.rate_limit_mutex.unlock();

        if (self.rate_limit_map.getPtr(ip)) |entry| {
            // Check if we're in the same window
            if (now - entry.window_start < window) {
                if (entry.count >= limit) {
                    return true; // Rate limited
                }
                entry.count += 1;
            } else {
                // New window
                entry.count = 1;
                entry.window_start = now;
            }
        } else {
            // New IP - add to map
            const ip_copy = self.allocator.dupe(u8, ip) catch return false;
            self.rate_limit_map.put(ip_copy, RateLimitEntry{
                .count = 1,
                .window_start = now,
            }) catch {
                self.allocator.free(ip_copy);
                return false;
            };
        }
        return false;
    }

    // Start the HTTP server
    pub fn start(self: *HTTPServer) !void {
        if (self.running) {
            self.logger.warn("HTTP server is already running", .{});
            return error.AlreadyRunning;
        }

        const address = self.config.config.http.bind_address;
        self.logger.info("Starting HTTP server on {s}", .{address});

        // Parse the address to get host and port
        const colon_pos = std.mem.indexOf(u8, address, ":") orelse {
            self.logger.error_("Invalid address format: missing colon", .{});
            return error.InvalidAddress;
        };
        const host = address[0..colon_pos];
        const port_str = address[colon_pos + 1..];
        const port = std.fmt.parseInt(u16, port_str, 10) catch |err| {
            self.logger.errorWithContext("Failed to parse port number", @errorName(err), .{});
            return err;
        };

        const server_address = std.net.Address.parseIp(host, port) catch |err| {
            self.logger.errorWithContext("Failed to parse server address", @errorName(err), .{});
            return err;
        };

        // Create the server
        self.server = server_address.listen(.{ .reuse_address = true }) catch |err| {
            self.logger.errorWithContext("Failed to create HTTP server", @errorName(err), .{});
            return err;
        };

        self.running = true;
        self.logger.info("HTTP server started successfully on {s}:{d}", .{ host, port });

        // Initialize thread pool for bounded concurrency
        const pool_size = self.config.config.http.thread_pool_size;
        const queue_size = self.config.config.http.max_connections;
        self.thread_pool = try ThreadPool.init(self.allocator, pool_size, queue_size, self);
        self.logger.info("Thread pool initialized with {} workers", .{pool_size});

        // Start the server loop in a separate thread
        self.server_thread = try std.Thread.spawn(.{}, serverLoop, .{self});
        // Note: Don't detach - we'll join in stop()

        self.logger.info("HTTP server loop started", .{});
    }

    // Server loop to handle incoming connections
    fn serverLoop(self: *HTTPServer) !void {
        while (self.running) {
            // Accept a client connection
            const client = self.server.?.accept() catch {
                // Likely server closed; exit loop
                return;
            };

            // Check connection limit before submitting to pool
            const current_connections = self.active_connection_count.load(.seq_cst);
            if (current_connections >= self.config.config.http.max_connections) {
                // Send 503 Service Unavailable and close
                const response =
                    "HTTP/1.1 503 Service Unavailable\r\n" ++
                    "Content-Type: text/plain\r\n" ++
                    "Content-Length: 19\r\n" ++
                    "Retry-After: 60\r\n" ++
                    "Connection: close\r\n" ++
                    "\r\n" ++
                    "Too many connections";
                _ = client.stream.write(response) catch {};
                client.stream.close();
                self.logger.warn("Connection limit exceeded, rejecting connection", .{});
                continue;
            }

            // Increment connection count
            _ = self.active_connection_count.fetchAdd(1, .seq_cst);

            // Submit work to thread pool instead of spawning new thread
            if (self.thread_pool) |pool| {
                if (!pool.submit(.{ .client = client })) {
                    // Queue is full, reject connection
                    _ = self.active_connection_count.fetchSub(1, .seq_cst);
                    const response =
                        "HTTP/1.1 503 Service Unavailable\r\n" ++
                        "Content-Type: text/plain\r\n" ++
                        "Content-Length: 14\r\n" ++
                        "Retry-After: 5\r\n" ++
                        "Connection: close\r\n" ++
                        "\r\n" ++
                        "Queue overflow";
                    _ = client.stream.write(response) catch {};
                    client.stream.close();
                    self.logger.warn("Work queue full, rejecting connection", .{});
                    continue;
                }
            } else {
                // Fallback to thread-per-connection if pool not initialized
                _ = self.active_connection_count.fetchSub(1, .seq_cst);
                self.logger.error_("Thread pool not initialized", .{});
                client.stream.close();
            }
        }
    }

    // Wrapper function to handle client connection errors
    fn handleClientConnectionWrapper(self: *HTTPServer, client: std.net.Server.Connection) void {
        defer {
            // Decrement connection count when handler exits
            _ = self.active_connection_count.fetchSub(1, .seq_cst);
        }

        handleClientConnection(self, client) catch |err| {
            self.logger.errorWithContext("Error handling client connection", @errorName(err), .{});
        };
    }

    // Handle a client connection
    fn handleClientConnection(self: *HTTPServer, client: std.net.Server.Connection) !void {
        defer client.stream.close();
        self.logger.info("Client connected from {any}\n", .{client.address});

        // Check rate limiting by IP
        var ip_buf: [64]u8 = undefined;
        const ip_str = std.fmt.bufPrint(&ip_buf, "{any}", .{client.address}) catch "unknown";
        if (self.isRateLimited(ip_str)) {
            self.logger.warn("Rate limit exceeded for IP: {s}", .{ip_str});
            const response = "HTTP/1.1 429 Too Many Requests\r\nRetry-After: 60\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            _ = client.stream.write(response) catch {};
            return;
        }

        // Create a buffered reader for the connection
        var recv_buffer: [4096]u8 = undefined;
        var in_stream = client.stream.reader(&recv_buffer);
        
        // Read the HTTP request line
        var request_line_buffer: [1024]u8 = undefined;
        var request_line: []const u8 = "";
        if (in_stream.interface().takeDelimiterInclusive('\n') catch |err| switch (err) {
            error.EndOfStream => null,
            else => |e| return e,
        }) |line| {
            request_line = std.mem.trim(u8, line, " \r\n");
        } else {
            self.logger.error_("Failed to read request line", .{});
            return;
        }

        // Check request line size limit
        const max_request_line_size = self.config.config.http.max_request_line_size;
        if (request_line.len > max_request_line_size) {
            self.logger.warn("Request line exceeds maximum size limit", .{});
            const response = "HTTP/1.1 414 URI Too Long\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            _ = client.stream.write(response) catch {};
            return;
        }

        // Parse request line (e.g., "GET /events/12345678-1234-1234-1234-123456789012?jwt=abc123 HTTP/1.1")
        var method: []const u8 = "";
        var uri: []const u8 = "";
        var http_version: []const u8 = "";
        
        var parts = std.mem.splitSequence(u8, request_line, " ");
        if (parts.next()) |m| method = m;
        if (parts.next()) |u| uri = u;
        if (parts.next()) |v| http_version = v;
        
            self.logger.info("Request: {s} {s} {s}\n", .{ method, uri, http_version });

        // Minimal health endpoint
        if (std.mem.eql(u8, method, "GET") and std.mem.eql(u8, uri, "/health")) {
            const response =
                "HTTP/1.1 200 OK\r\n" ++
                "Content-Type: text/plain\r\n" ++
                "Content-Length: 2\r\n" ++
                "Connection: close\r\n" ++
                "\r\n" ++
                "OK";
            _ = client.stream.write(response) catch {
                self.logger.error_("Failed to write health response", .{});
                return;
            };
            self.logger.info("Health check served", .{});
            return;
        }

        // Metrics endpoint (Prometheus format)
        if (std.mem.eql(u8, method, "GET") and std.mem.eql(u8, uri, "/metrics")) {
            if (self.metrics) |mc| {
                // Update some basic gauges before export
                mc.setGauge("active_connections", @floatFromInt(self.connection_pool.?.getActiveConnectionCount())) catch {};
                var buf: [65536]u8 = undefined;
                const out = mc.exportPrometheus(&buf) catch {
                    const fail =
                        "HTTP/1.1 500 Internal Server Error\r\n\r\n";
                    _ = client.stream.write(fail) catch {};
                    return;
                };
                const header = "HTTP/1.1 200 OK\r\nContent-Type: text/plain; version=0.0.4\r\nContent-Length: ";
                var lenbuf: [32]u8 = undefined;
                const lenstr = try std.fmt.bufPrint(&lenbuf, "{}", .{out.len});
                const tail = "\r\n\r\n";
                _ = client.stream.write(header) catch {};
                _ = client.stream.write(lenstr) catch {};
                _ = client.stream.write(tail) catch {};
                _ = client.stream.write(out) catch {};
                return;
            } else {
                const response =
                    "HTTP/1.1 503 Service Unavailable\r\n\r\n";
                _ = client.stream.write(response) catch {};
                return;
            }
        }
        
        // Read headers
        var headers = std.StringHashMap([]const u8).init(self.allocator);
        defer {
            var it = headers.iterator();
            while (it.next()) |entry| {
                self.allocator.free(@constCast(entry.key_ptr.*));
                self.allocator.free(entry.value_ptr.*);
            }
            headers.deinit();
        }

        const max_header_size = self.config.config.http.max_header_size;
        const max_headers = self.config.config.http.max_headers;
        var header_count: u32 = 0;

        while (true) {
            const line = in_stream.interface().takeDelimiterInclusive('\n') catch |err| switch (err) {
                error.EndOfStream => null,
                else => |e| return e,
            } orelse break;
            const trimmed_line = std.mem.trim(u8, line, " \n");
            if (trimmed_line.len <= 2) break; // Empty line indicates end of headers

            // Check header size limit
            if (trimmed_line.len > max_header_size) {
                self.logger.warn("Header line exceeds maximum size limit", .{});
                const response = "HTTP/1.1 431 Request Header Fields Too Large\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                _ = client.stream.write(response) catch {};
                return;
            }

            // Check header count limit
            header_count += 1;
            if (header_count > max_headers) {
                self.logger.warn("Too many headers in request", .{});
                const response = "HTTP/1.1 431 Request Header Fields Too Large\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                _ = client.stream.write(response) catch {};
                return;
            }

            // Parse header
            if (std.mem.indexOf(u8, trimmed_line, ":")) |colon_pos| {
                const key = std.mem.trim(u8, trimmed_line[0..colon_pos], " ");
                const value = std.mem.trim(u8, trimmed_line[colon_pos + 1..], " \n");

                const dup_key = self.allocator.dupe(u8, std.ascii.lowerString(request_line_buffer[0..key.len], key)) catch continue;
                const dup_value = self.allocator.dupe(u8, value) catch {
                    self.allocator.free(dup_key);
                    continue;
                };
                headers.put(dup_key, dup_value) catch {
                    self.allocator.free(dup_key);
                    self.allocator.free(dup_value);
                    continue;
                };
            }
        }
        
        // Check if it's an SSE request
        if (std.mem.eql(u8, method, "GET") and 
            std.mem.startsWith(u8, uri, "/events/") and
            (headers.get("accept")) != null and
            std.mem.indexOf(u8, (headers.get("accept") orelse ""), "text/event-stream") != null) {
            self.logger.info("Handling SSE request for URI: {s}", .{uri});
            self.handleSSEConnectionReal(client, uri, headers) catch |err| {
                self.logger.errorWithContext("Error handling SSE connection", @errorName(err), .{});
                return;
            };
        } else {
            // Send a simple HTTP response
            const response =
                "HTTP/1.1 200 OK\r\n" ++
                "Content-Type: text/plain\r\n" ++
                "Content-Length: 13\r\n" ++
                "Connection: close\r\n" ++
                "\r\n" ++
                "Hello, World!";

            _ = client.stream.write(response) catch {
                self.logger.error_("Failed to write response to client", .{});
                return;
            };
        }

        self.logger.info("Client connection handled", .{});
    }

    // Handle a real SSE connection
    fn handleSSEConnectionReal(self: *HTTPServer, client: std.net.Server.Connection, uri: []const u8, headers: std.StringHashMap([]const u8)) !void {
        // Parse the URI to extract topic and JWT
        // Expected format: /events/{topic_uuid}?jwt={token}
        var topic_uuid: [16]u8 = undefined;
        var jwt_token: []const u8 = "";
        
        // Extract path and query parts
        const path_end = if (std.mem.indexOf(u8, uri, "?")) |pos| pos else uri.len;
        const path = uri[0..path_end];
        const query = if (path_end < uri.len) uri[path_end + 1..] else "";
        
        // Extract topic UUID from path
        if (path.len > 8) { // "/events/" is 8 characters
            const topic_str = path[8..]; // Skip "/events/"
            // For now, we'll generate a random UUID for testing
            std.crypto.random.bytes(&topic_uuid);
            self.logger.info("Parsed topic from URI: {s}", .{topic_str});
        } else {
            std.crypto.random.bytes(&topic_uuid);
        }
        
        // Extract JWT from query parameters
        if (query.len > 0) {
            // Look for jwt parameter
            if (std.mem.indexOf(u8, query, "jwt=")) |jwt_pos| {
                const jwt_start = jwt_pos + 4; // "jwt=" is 4 characters
                const jwt_end = std.mem.indexOfScalar(u8, query[jwt_start..], '&') orelse query.len - jwt_start;
                const jwt_param = query[jwt_start..][0..jwt_end];
                jwt_token = jwt_param;
                self.logger.info("Found JWT token in query parameters", .{});
            }
        }
        
        // Check if authentication is required
        const require_auth = self.config.config.jwt_verifier.require_authentication;

        // Verify JWT if provided or required
        if (jwt_token.len > 0) {
            const verification_result = try self.jwt_verifier.?.verify(jwt_token, topic_uuid);
            if (!verification_result.valid) {
                // Send 401 Unauthorized
                const response =
                    "HTTP/1.1 401 Unauthorized\r\n" ++
                    "Content-Type: text/plain\r\n" ++
                    "Content-Length: 12\r\n" ++
                    "Connection: close\r\n" ++
                    "\r\n" ++
                    "Unauthorized";

                _ = try client.stream.write(response);
                return;
            }
            self.logger.info("JWT verified for user: {s}", .{verification_result.user_id orelse "unknown"});
        } else if (require_auth) {
            // No JWT provided but authentication is required
            self.logger.warn("Authentication required but no JWT provided", .{});
            const response =
                "HTTP/1.1 401 Unauthorized\r\n" ++
                "Content-Type: text/plain\r\n" ++
                "Content-Length: 25\r\n" ++
                "Connection: close\r\n" ++
                "\r\n" ++
                "Authentication required\r\n";

            _ = try client.stream.write(response);
            return;
        }
        
        // Send SSE headers with retry directive
        const cors_origins = self.config.config.http.cors_allowed_origins;
        var header_buf: [512]u8 = undefined;
        const sse_headers = std.fmt.bufPrint(&header_buf,
            "HTTP/1.1 200 OK\r\n" ++
            "Content-Type: text/event-stream\r\n" ++
            "Cache-Control: no-cache\r\n" ++
            "Connection: keep-alive\r\n" ++
            "Access-Control-Allow-Origin: {s}\r\n" ++
            "\r\n" ++
            "retry: 3000\n\n", .{cors_origins}) catch {
            self.logger.error_("Failed to format SSE headers", .{});
            return;
        };

        _ = try client.stream.write(sse_headers);

        // Create a simple connection object for now
        var jwt_hash: [32]u8 = undefined;
        std.crypto.random.bytes(&jwt_hash);

        const connection = ConnectionPool.Connection{
            .id = 0, // Will be assigned by connection pool
            .topic_uuid = topic_uuid,
            .jwt_hash = jwt_hash,
            .created_at = std.time.timestamp(),
            .last_activity = std.time.timestamp(),
            .state = .active,
            .user_agent = headers.get("user-agent") orelse "unknown",
            .remote_address = try std.fmt.allocPrint(self.allocator, "{any}", .{client.address}),
            .messages_sent = 0,
            .bytes_sent = 0,
            .last_message_timestamp = std.time.timestamp(),
            .max_message_queue_size = self.config.config.http.max_message_queue_size,
            .message_queue_size = 0,
            .connection_timeout_sec = self.config.config.http.connection_timeout_sec,
            .keepalive_interval_sec = self.config.config.http.keepalive_interval_sec,
            .thread_pool_size = self.config.config.http.thread_pool_size,
        };
        defer self.allocator.free(connection.remote_address);

        // Add connection to pool
        const pool_ptr = self.connection_pool.?; // *ConnectionPool.ConnectionPool
        const conn_id = try ConnectionPool.addConnection(pool_ptr, connection);
        self.logger.info("Added SSE connection with ID: {}", .{conn_id});

        // Subscribe to topic
        try ConnectionPool.subscribeToTopic(pool_ptr, conn_id, topic_uuid);

        // Keep the connection alive and send SSE events (event-driven)
        var last_keepalive = std.time.timestamp();
        const keepalive_ns: u64 = @as(u64, self.config.config.http.keepalive_interval_sec) * std.time.ns_per_s;

        while (self.running) {
            // Drain any queued SSE events for this connection
            var has_events = false;
            while (true) {
                const maybe = ConnectionPool.popEvent(pool_ptr, conn_id) catch {
                    break;
                };
                if (maybe) |ev| {
                    has_events = true;

                    // Format SSE event with id, event, and data fields
                    // SSE spec: id, event, data fields followed by blank line

                    // Send id field if present
                    if (ev.id) |id| {
                        const id_line = try std.fmt.allocPrint(self.allocator, "id: {s}\n", .{id});
                        _ = client.stream.write(id_line) catch {
                            self.allocator.free(id_line);
                            break;
                        };
                        self.allocator.free(id_line);
                    }

                    // Send event type if present
                    if (ev.event_type) |et| {
                        const event_line = try std.fmt.allocPrint(self.allocator, "event: {s}\n", .{et});
                        _ = client.stream.write(event_line) catch {
                            self.allocator.free(event_line);
                            break;
                        };
                        self.allocator.free(event_line);
                    }

                    // Send data field (required)
                    const data_line = try std.fmt.allocPrint(self.allocator, "data: {s}\n\n", .{ev.data});
                    _ = client.stream.write(data_line) catch {
                        self.allocator.free(data_line);
                        break;
                    };
                    self.allocator.free(data_line);
                } else {
                    break;
                }
            }

            // Send keepalive if needed
            const now = std.time.timestamp();
            if (now - last_keepalive >= self.config.config.http.keepalive_interval_sec) {
                const keepalive_event = ": keepalive\n\n";
                _ = client.stream.write(keepalive_event) catch {
                    self.logger.error_("Failed to send keepalive", .{});
                    break;
                };
                last_keepalive = now;
            }

            // Wait for new events or keepalive timeout (event-driven instead of polling)
            if (!has_events) {
                pool_ptr.event_mutex.lock();
                // Wait with timeout (use keepalive interval as timeout)
                pool_ptr.event_cond.timedWait(&pool_ptr.event_mutex, keepalive_ns) catch {};
                pool_ptr.event_mutex.unlock();
            }
        }

        // Clean up connection
        ConnectionPool.removeConnection(pool_ptr, conn_id) catch |err| {
            self.logger.errorWithContext("Error removing connection", @errorName(err), .{});
        };
    }

    // Stop the HTTP server
    pub fn stop(self: *HTTPServer) !void {
        if (!self.running) {
            self.logger.warn("HTTP server is not running", .{});
            return error.NotRunning;
        }

        self.logger.info("Stopping HTTP server", .{});

        // Set running to false first to signal loops to stop
        self.running = false;

        // Stop the server (this will cause accept() to fail and break the server loop)
        if (self.server) |*server| {
            server.deinit();
            self.server = null;
        }

        // Wait for server loop thread to finish
        if (self.server_thread) |thread| {
            self.logger.info("Waiting for server loop to finish", .{});
            thread.join();
            self.server_thread = null;
        }

        // Stop the thread pool (waits for workers to finish)
        if (self.thread_pool) |pool| {
            self.logger.info("Shutting down thread pool", .{});
            pool.deinit();
            self.thread_pool = null;
        }

        self.logger.info("HTTP server stopped", .{});
    }

    // Handle an incoming connection
    pub fn handleConnection(self: *HTTPServer, request: HTTPRequest) !void {
        _ = self;
        _ = request;
        // TODO: Implement connection handling
        // This would parse the request, validate JWT, and manage SSE connections
    }

    // Broadcast a message to a specific connection
    pub fn broadcastToConnection(self: *HTTPServer, conn_id: u64, event: SSEEvent) !void {
        _ = self;
        _ = conn_id;
        _ = event;
        // TODO: Implement message broadcasting to connections
    }
};

// SSEEvent represents an SSE event
pub const SSEEvent = struct {
    id: ?[]const u8 = null,
    event_type: ?[]const u8 = null,
    data: []const u8,
    timestamp: i64,
};
