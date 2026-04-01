const std = @import("std");

pub fn main() !void {
    const Request = std.http.Server.Request;
    std.debug.print("Request type: {any}\n", .{@TypeOf(Request)});
}