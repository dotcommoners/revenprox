const std = @import("std");

pub fn main() !void {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Test ArrayList usage - correct way
    var list = std.ArrayList([]const u8).init(allocator);
    defer {
        // Free each string and then the list itself
        for (list.items) |str| {
            allocator.free(str);
        }
        list.deinit();
    }

    // Add some items
    const item1 = try allocator.dupe(u8, "item1");
    const item2 = try allocator.dupe(u8, "item2");
    try list.append(item1);
    try list.append(item2);

    // Print items
    for (list.items) |item| {
        std.debug.print("Item: {s}\n", .{item});
    }
}