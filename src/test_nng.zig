const std = @import("std");
const nng = @cImport({
    @cInclude("nng/nng.h");
    @cInclude("nng/protocol/pubsub0/pub.h");
    @cInclude("nng/protocol/pubsub0/sub.h");
});

pub fn main() !void {
    // Test NNG library availability
    std.debug.print("Testing NNG library availability\n", .{});
    
    // Initialize NNG
    var socket: nng.nng_socket = undefined;
    
    // Try to create a PUB socket
    const result = nng.nng_pub0_open(&socket);
    if (result != 0) {
        std.debug.print("Failed to create PUB socket: {}\n", .{result});
        return error.NNGError;
    }
    
    std.debug.print("Successfully created PUB socket\n", .{});
    
    // Close the socket
    _ = nng.nng_close(socket);
    
    std.debug.print("NNG library test completed successfully\n", .{});
}