const std = @import("std");

pub fn main() !void {
    // Try to create a server
    var server = std.net.Server.init(.{ .reuse_address = true });
    defer server.close();
    
    const address = try std.net.Address.parseIp("127.0.0.1", 8080);
    try server.listen(address);
    
    std.debug.print("Server created successfully\n", .{});
}