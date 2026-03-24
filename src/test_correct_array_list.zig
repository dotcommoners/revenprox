const std = @import("std");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Test correct ArrayList initialization using .empty
    var list: std.ArrayList(i32) = .empty;
    defer list.deinit(allocator);

    // Add some items
    try list.append(allocator, 10);
    try list.append(allocator, 20);

    // Print items
    for (list.items) |item| {
        std.debug.print("Item: {}\n", .{item});
    }
}