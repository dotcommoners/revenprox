const std = @import("std");
const ConfigManager = @import("../src/config.zig").ConfigManager;

test "ConfigManager - load and validate config" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.yaml");
    try config_manager.validate();

    try std.testing.expect(config_manager.config.log_level == .info);
    try std.testing.expect(std.mem.eql(u8, config_manager.config.http.bind_address, "0.0.0.0:8080"));
}

test "ConfigManager - invalid config file" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Try to load a non-existent file
    try std.testing.expectError(error.FileNotFound, config_manager.loadFromFile("nonexistent.yaml"));
}