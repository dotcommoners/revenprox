const std = @import("std");
const app = @import("app");
const ConfigManager = app.ConfigManager;

test "ConfigManager - load and validate config" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    try config_manager.loadFromFile("config/proxy.toml");
    try config_manager.validate();

    try std.testing.expect(config_manager.config.log_level == .info);
    try std.testing.expect(std.mem.eql(u8, config_manager.config.http.bind_address, "0.0.0.0:8080"));
}

test "ConfigManager - invalid config file" {
    var arena = std.heap.ArenaAllocator.init(std.heap.page_allocator);
    defer arena.deinit();
    const allocator = arena.allocator();

    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Try to load a non-existent file
    try std.testing.expectError(error.FileNotFound, config_manager.loadFromFile("nonexistent.yaml"));
}
