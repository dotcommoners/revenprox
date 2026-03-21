const std = @import("std");

pub fn main() !void {
    std.debug.print("Available Server functions:\n", .{});
    std.debug.print("listen: {}\n", .{@hasDecl(std.net.Server, "listen")});
    std.debug.print("accept: {}\n", .{@hasDecl(std.net.Server, "accept")});
    std.debug.print("deinit: {}\n", .{@hasDecl(std.net.Server, "deinit")});
}