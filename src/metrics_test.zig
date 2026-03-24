const std = @import("std");
const metrics = @import("metrics.zig");
const ConfigManager = @import("config.zig").ConfigManager;

test "metrics collector basic functionality" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize metrics collector
    var collector = metrics.MetricsCollector.init(allocator, config_manager);
    defer collector.deinit();

    // Test basic initialization
    try std.testing.expect(collector.running == false);
}

test "metrics collector start and stop" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize metrics collector
    var collector = metrics.MetricsCollector.init(allocator, config_manager);
    defer collector.deinit();

    // Test start
    try collector.start();
    try std.testing.expect(collector.running == true);

    // Test stop
    try collector.stop();
    try std.testing.expect(collector.running == false);
}

test "metrics collector counter operations" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize metrics collector
    var collector = metrics.MetricsCollector.init(allocator, config_manager);
    defer collector.deinit();

    // Start the collector
    try collector.start();

    // Test incrementing a counter
    try collector.incrementCounter("test_counter");
    
    // Test getting counter value
    const value = collector.getCounterValue("test_counter");
    try std.testing.expect(value != null);
    try std.testing.expect(value.? == 1);

    // Test adding to a counter
    try collector.addToCounter("test_counter", 5);
    
    // Test getting updated counter value
    const updated_value = collector.getCounterValue("test_counter");
    try std.testing.expect(updated_value != null);
    try std.testing.expect(updated_value.? == 6);

    // Stop the collector
    try collector.stop();
}

test "metrics collector gauge operations" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize metrics collector
    var collector = metrics.MetricsCollector.init(allocator, config_manager);
    defer collector.deinit();

    // Start the collector
    try collector.start();

    // Test setting a gauge
    try collector.setGauge("test_gauge", 10.5);
    
    // Test getting gauge value
    const value = collector.getGaugeValue("test_gauge");
    try std.testing.expect(value != null);
    try std.testing.expect(value.? == 10.5);

    // Test incrementing a gauge
    try collector.incrementGauge("test_gauge");
    
    // Test getting updated gauge value
    const updated_value = collector.getGaugeValue("test_gauge");
    try std.testing.expect(updated_value != null);
    try std.testing.expect(updated_value.? == 11.5);

    // Stop the collector
    try collector.stop();
}

test "metrics collector histogram operations" {
    var gpa = std.heap.GeneralPurposeAllocator(.{}){};
    defer _ = gpa.deinit();
    const allocator = gpa.allocator();

    // Create a mock config manager
    var config_manager = ConfigManager.init(allocator);
    defer config_manager.deinit();

    // Load default configuration
    try config_manager.loadFromFile("config/proxy.yaml");

    // Initialize metrics collector
    var collector = metrics.MetricsCollector.init(allocator, config_manager);
    defer collector.deinit();

    // Start the collector
    try collector.start();

    // Test observing histogram values
    try collector.observeHistogram("test_histogram", 0.5);
    try collector.observeHistogram("test_histogram", 1.2);
    try collector.observeHistogram("test_histogram", 2.8);
    
    // Stop the collector
    try collector.stop();
}