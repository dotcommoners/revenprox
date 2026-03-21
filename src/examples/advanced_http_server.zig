const std = @import("std");

/// More complete HTTP server with proper request parsing
pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize server
    var server = std.net.StreamServer.init(.{ .reuse_address = true });
    defer server.close();

    // Listen on localhost port 8082
    const address = try std.net.Address.parseIp("127.0.0.1", 8082);
    try server.listen(address);
    
    std.debug.print("Advanced HTTP server listening on {}
", .{server.listen_address});
    std.debug.print("Try curl http://127.0.0.1:8082/
", .{});

    // Handle multiple clients concurrently
    while (true) {
        const client = try server.accept();
        
        // Spawn a thread to handle each client
        const thread = try std.Thread.spawn(.{}, handleClientThreadAdvanced, .{client, allocator});
        thread.detach(); // Let the thread clean up itself
    }
}

fn handleClientThreadAdvanced(
    client: std.net.StreamServer.Connection,
    allocator: std.mem.Allocator,
) void {
    defer client.stream.close();
    
    std.debug.print("Client connected from {}
", .{client.address});
    
    // Read and parse HTTP request
    handleRequest(client.stream, allocator) catch |err| {
        std.debug.print("Error handling request: {}
", .{err});
        
        // Send error response
        const response = 
            "HTTP/1.1 500 Internal Server Error\r\n" ++
            "Content-Type: text/plain\r\n" ++
            "Content-Length: 21\r\n" ++
            "Connection: close\r\n" ++
            "\r\n" ++
            "Internal Server Error";
            
        _ = client.stream.write(response) catch {};
    };
}

fn handleRequest(stream: std.net.Stream, allocator: std.mem.Allocator) !void {
    // Read request data
    var buffer: [4096]u8 = undefined;
    const bytes_read = try stream.read(&buffer);
    
    if (bytes_read == 0) {
        return;
    }
    
    const request_str = buffer[0..bytes_read];
    
    // Simple parsing to get the method and path
    var lines = std.mem.split(u8, request_str, "\r\n");
    if (lines.next()) |request_line| {
        var parts = std.mem.split(u8, request_line, " ");
        const method = parts.next() orelse return error.InvalidRequest;
        const path = parts.next() orelse return error.InvalidRequest;
        
        std.debug.print("Method: {s}, Path: {s}
", .{method, path});
        
        // Route handling
        if (std.mem.eql(u8, path, "/")) {
            try sendHomePage(stream, allocator);
        } else if (std.mem.eql(u8, path, "/health")) {
            try sendHealthResponse(stream);
        } else {
            try send404Response(stream);
        }
    }
}

fn sendHomePage(stream: std.net.Stream, allocator: std.mem.Allocator) !void {
    const content = 
        "<html><body>" ++
        "<h1>Welcome to Zig HTTP Server</h1>" ++
        "<p>This is a simple HTTP server written in Zig using the standard library.</p>" ++
        "<ul>" ++
        "<li><a href=\"/health\">Health Check</a></li>" ++
        "</ul>" ++
        "</body></html>";
    
    const response = try std.fmt.allocPrint(allocator, 
        "HTTP/1.1 200 OK\r\n" ++
        "Content-Type: text/html\r\n" ++
        "Content-Length: {d}\r\n" ++
        "Connection: close\r\n" ++
        "\r\n" ++
        "{s}", .{content.len, content});
    defer allocator.free(response);
    
    _ = try stream.write(response);
}

fn sendHealthResponse(stream: std.net.Stream) !void {
    const content = "{\"status\":\"healthy\"}";
    
    const response = 
        "HTTP/1.1 200 OK\r\n" ++
        "Content-Type: application/json\r\n" ++
        "Content-Length: " ++ std.fmt.comptimePrint("{}", .{content.len}) ++ "\r\n" ++
        "Connection: close\r\n" ++
        "\r\n" ++
        content;
    
    _ = try stream.write(response);
}

fn send404Response(stream: std.net.Stream) !void {
    const content = "<html><body><h1>404 - Not Found</h1></body></html>";
    
    const response = 
        "HTTP/1.1 404 Not Found\r\n" ++
        "Content-Type: text/html\r\n" ++
        "Content-Length: " ++ std.fmt.comptimePrint("{}", .{content.len}) ++ "\r\n" ++
        "Connection: close\r\n" ++
        "\r\n" ++
        content;
    
    _ = try stream.write(response);
}