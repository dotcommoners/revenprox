const std = @import("std");

/// Basic TCP server example using std.net.StreamServer
pub fn main() !void {
    // Initialize allocator
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Initialize the server
    var server = std.net.StreamServer.init(.{ .reuse_address = true });
    defer server.close();

    // Define the address to listen on
    const address = try std.net.Address.parseIp("127.0.0.1", 8080);
    
    // Bind and listen
    try server.listen(address);
    std.debug.print("TCP server listening on {}\
", .{server.listen_address});

    // Accept connections in a loop
    while (true) {
        // Accept a client connection
        var client = try server.accept();
        defer client.stream.close();
        
        std.debug.print("Client connected from {}\
", .{client.address});
        
        // Handle the client (echo server in this example)
        var buffer: [256]u8 = undefined;
        while (true) {
            // Read data from the client
            const bytes_read = client.stream.read(&buffer) catch |err| {
                std.debug.print("Error reading from client: {}\
", .{err});
                break;
            };
            
            if (bytes_read == 0) {
                // Client disconnected
                std.debug.print("Client disconnected\
", .{});
                break;
            }
            
            // Echo the data back to the client
            _ = try client.stream.write(buffer[0..bytes_read]);
        }
    }
}