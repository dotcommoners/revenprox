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
        // Use self to avoid unused parameter warning
        _ = self;
        defer client.stream.close();
        // self.logger.info("Client connected from {any}", .{client.address});
        std.debug.print("Client connected from {any}\n", .{client.address});
        
        // For now, just send a simple response
        const response =
            "HTTP/1.1 200 OK\r\n" ++
            "Content-Type: text/plain\r\n" ++
            "Content-Length: 13\r\n" ++
            "Connection: close\r\n" ++
            "\r\n" ++
            "Hello, World!";
            
        _ = client.stream.write(response) catch {
            // self.logger.error_("Failed to write response to client", .{});
            std.debug.print("Failed to write response to client\n", .{});
            return;
        };
        
        // self.logger.info("Client connection handled", .{});
        std.debug.print("Client connection handled\n", .{});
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
        _ = self;
        _ = request;
        // TODO: Implement connection handling
        // This would parse the request, validate JWT, and manage SSE connections
    }

    // Broadcast a message to a specific connection
    pub fn broadcastToConnection(self: *HTTPServer, conn_id: ConnectionPool.ConnectionId, event: SSEEvent) !void {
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
};