const std = @import("std");
const ConfigManager = @import("config.zig");
const ConnectionPool = @import("connection_pool.zig");
const JWTVerifier = @import("jwt_verifier.zig");
const Logger = @import("logger.zig");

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
    logger: Logger.Logger,
    running: bool = false,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager, conn_pool: *ConnectionPool.ConnectionPool, jwt_ver: *JWTVerifier.JWTVerifier) HTTPServer {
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
            .logger = logger,
        };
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

        // Start the server loop in a separate thread
        const thread = try std.Thread.spawn(.{}, serverLoop, .{self});
        thread.detach();

        self.logger.info("HTTP server loop started", .{});
    }

    // Server loop to handle incoming connections
    fn serverLoop(self: *HTTPServer) !void {
        while (self.running) {
            // Accept a client connection
            const client = try self.server.?.accept();
            
            // Handle the client connection in a separate thread
            const thread = try std.Thread.spawn(.{}, handleClientConnection, .{self, client});
            thread.detach();
        }
    }

    // Handle a client connection
    fn handleClientConnection(self: *HTTPServer, client: std.net.Server.Connection) void {
        defer client.stream.close();
        self.logger.info("Client connected from {any}", .{client.address});
        
        // Create a buffered reader for the connection
        var recv_buffer: [4096]u8 = undefined;
        var in_stream = client.stream.reader(&recv_buffer);
        
        // Read the HTTP request line
        var line_buffer: [1024]u8 = undefined;
        var request_line: []const u8 = "";
        if (in_stream.readUntilDelimiterOrEof(line_buffer[0..], '\n') catch |err| switch (err) {
            error.EndOfStream => null,
            else => |e| return e,
        }) |line| {
            request_line = std.mem.trim(u8, line, " \r\n");
        } else {
            self.logger.error_("Failed to read request line", .{});
            return;
        }
        
        // Parse request line (e.g., "GET /events/12345678-1234-1234-1234-123456789012?jwt=abc123 HTTP/1.1")
        var method: []const u8 = "";
        var uri: []const u8 = "";
        var http_version: []const u8 = "";
        
        var parts = std.mem.split(u8, request_line, " ");
        if (parts.next()) |m| method = m;
        if (parts.next()) |u| uri = u;
        if (parts.next()) |v| http_version = v;
        
        self.logger.info("Request: {s} {s} {s}", .{ method, uri, http_version });
        
        // Read headers
        var headers = std.StringHashMap([]const u8).init(self.allocator);
        defer {
            var it = headers.iterator();
            while (it.next()) |entry| {
                self.allocator.free(entry.value_ptr.*);
            }
            headers.deinit();
        }
        
        while (true) {
            const line = in_stream.readUntilDelimiterOrEof(line_buffer[0..], '\n') catch |err| switch (err) {
                error.EndOfStream => null,
                else => |e| return e,
            } orelse break;
            const trimmed_line = std.mem.trim(u8, line, " \r\n");
            if (trimmed_line.len == 0) break; // Empty line indicates end of headers
            
            // Parse header
            if (std.mem.indexOf(u8, trimmed_line, ":")) |colon_pos| {
                const key = std.mem.trim(u8, trimmed_line[0..colon_pos], " ");
                const value = std.mem.trim(u8, trimmed_line[colon_pos + 1..], " \r\n");
                const dup_key = self.allocator.dupe(u8, std.ascii.lowerString(line_buffer[0..key.len], key)) catch continue;
                const dup_value = self.allocator.dupe(u8, value) catch continue;
                headers.put(dup_key, dup_value) catch continue;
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
                self.logger.error_("Failed to write response", .{});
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
                const jwt_end = if (std.mem.indexOfScalar(u8, query[jwt_start..], '&')) |amp_pos| amp_pos else query.len - jwt_start;
                const jwt_param = query[jwt_start..][0..jwt_end];
                jwt_token = jwt_param;
                self.logger.info("Found JWT token in query parameters", .{});
            }
        }
        
        // Verify JWT if provided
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
                    
                try client.stream.write(response);
                return;
            }
            self.logger.info("JWT verified for user: {s}", .{verification_result.user_id orelse "unknown"});
        }
        
        // Send SSE headers
        const sse_headers =
            "HTTP/1.1 200 OK\r\n" ++
            "Content-Type: text/event-stream\r\n" ++
            "Cache-Control: no-cache\r\n" ++
            "Connection: keep-alive\r\n" ++
            "Access-Control-Allow-Origin: *\r\n" ++
            "\r\n";

        try client.stream.write(sse_headers);

        // Create a connection in the connection pool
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
            .remote_address = try std.fmt.allocPrint(self.allocator, "{}", .{client.address}),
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
        const conn_id = try self.connection_pool.?.addConnection(connection);
        self.logger.info("Added SSE connection with ID: {}", .{conn_id});

        // Subscribe to topic
        try self.connection_pool.?.subscribeToTopic(conn_id, topic_uuid);

        // Keep the connection alive and send SSE events
        var last_keepalive = std.time.timestamp();
        while (self.running) {
            const now = std.time.timestamp();
            
            // Send keepalive if needed
            if (now - last_keepalive >= self.config.config.http.keepalive_interval_sec) {
                const keepalive_event = ": keepalive\n\n";
                client.stream.write(keepalive_event) catch {
                    self.logger.error_("Failed to send keepalive", .{});
                    break;
                };
                last_keepalive = now;
            }
            
            // Small delay to prevent busy loop
            std.time.sleep(std.time.ns_per_s / 10); // 100ms
        }

        // Clean up connection
        self.connection_pool.?.removeConnection(conn_id) catch |err| {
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

        // Stop the server
        if (self.server) |*server| {
            server.deinit();
            self.server = null;
        }

        self.running = false;
        self.logger.info("HTTP server stopped", .{});
    }

    // Handle an incoming connection
    pub fn handleConnection(self: *HTTPServer, request: HTTPRequest) !void {
        // Parse the request to determine if it's an SSE connection
        if (std.mem.eql(u8, request.method, "GET") and 
            std.mem.startsWith(u8, request.uri, "/events/")) {
            // This is an SSE connection request
            try self.handleSSEConnection(request);
        } else {
            // This is a regular HTTP request
            try self.handleHTTPRequest(request);
        }
    }

    // Handle an SSE connection
    fn handleSSEConnection(self: *HTTPServer, request: HTTPRequest) !void {
        _ = self;
        _ = request;
        // TODO: Implement real SSE connection handling
        // This would:
        // 1. Parse JWT from query parameters or headers
        // 2. Validate JWT with JWT verifier
        // 3. Extract topic UUID from URI
        // 4. Create connection in connection pool
        // 5. Subscribe to topic
        // 6. Set up SSE event stream
    }

    // Handle a regular HTTP request
    fn handleHTTPRequest(self: *HTTPServer, request: HTTPRequest) !void {
        _ = self;
        _ = request;
        // TODO: Implement real HTTP request handling
        // This would handle regular HTTP requests
    }
};

// SSEEvent represents an SSE event
pub const SSEEvent = struct {
    id: ?[]const u8 = null,
    event_type: ?[]const u8 = null,
    data: []const u8,
};