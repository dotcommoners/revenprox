const std = @import("std");

/// Simple HTTP server example
pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize server
    var server = std.net.StreamServer.init(.{ .reuse_address = true });
    defer server.close();

    // Listen on localhost port 8081
    const address = try std.net.Address.parseIp("127.0.0.1", 8081);
    try server.listen(address);
    
    std.debug.print("HTTP server listening on {}\n", .{server.listen_address});

    // Handle multiple clients concurrently
    while (true) {
        const client = try server.accept();
        
        // Spawn a thread to handle each client
        const thread = try std.Thread.spawn(.{}, handleClientThread, .{client, allocator});
        thread.detach(); // Let the thread clean up itself
    }
}

fn handleClientThread(
    client: std.net.StreamServer.Connection,
    allocator: std.mem.Allocator,
) void {
    defer client.stream.close();
    
    std.debug.print("Client connected from {}\n", .{client.address});
    
    // Read the HTTP request
    var buffer: [1024]u8 = undefined;
    const bytes_read = client.stream.read(&buffer) catch {
        std.debug.print("Error reading from client\n", .{});
        return;
    };
    
    if (bytes_read == 0) {
        return;
    }
    
    // Parse the request (very basic parsing)
    const request = buffer[0..bytes_read];
    std.debug.print("Received request:\n{s}\n", .{request});
    
    // Simple response
    const response =
        "HTTP/1.1 200 OK\r\n" ++
        "Content-Type: text/plain\r\n" ++
        "Content-Length: 13\r\n" ++
        "Connection: close\r\n" ++
        "\r\n" ++
        "Hello, World!";
    
    _ = client.stream.write(response) catch {
        return;
    };
}