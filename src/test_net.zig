const std = @import("std");

pub fn main() !void {
    std.debug.print("Available net functions:\n", .{});
    std.debug.print("Address: {}\n", .{@hasDecl(std.net, "Address")});
    std.debug.print("Server: {}\n", .{@hasDecl(std.net, "Server")});
    std.debug.print("listen: {}\n", .{@hasDecl(std.net, "listen")});
}