const std = @import("std");

pub fn main() !void {
    std.debug.print("Checking std.net API\n", .{});
    std.debug.print("Has Server: {}\n", .{@hasDecl(std.net, "Server")});
    std.debug.print("Has StreamServer: {}\n", .{@hasDecl(std.net, "StreamServer")});
}