const std = @import("std");

pub fn main() !void {
    // Create a simple test to see what methods are available
    var buffer: [1024]u8 = undefined;
    var fake_stream = std.io.fixedBufferStream(buffer[0..0]);
    const reader = fake_stream.reader();
    
    std.debug.print("Has read: {}\n", .{@hasDecl(@TypeOf(reader), "read")});
    std.debug.print("Has readByte: {}\n", .{@hasDecl(@TypeOf(reader), "readByte")});
    std.debug.print("Has readUntilEndOfLine: {}\n", .{@hasDecl(@TypeOf(reader), "readUntilEndOfLine")});
}