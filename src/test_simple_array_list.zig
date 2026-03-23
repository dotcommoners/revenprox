const std = @import("std");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Test ArrayList usage with simple integers
    var list = std.ArrayList(i32).init(allocator);
    defer list.deinit();

    // Add some items
    try list.append(10);
    try list.append(20);

    // Print items
    for (list.items) |item| {
        std.debug.print("Item: {}\n", .{item});
    }
}