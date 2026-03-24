const std = @import("std");
const ConfigManager = @import("config.zig");

// MetricType represents the type of metric
pub const MetricType = enum {
    counter,
    gauge,
    histogram,
};

// Metric represents a single metric
pub const Metric = struct {
    name: []const u8,
    value: f64,
    metric_type: MetricType,
    tags: std.StringHashMap([]const u8),
    timestamp: i64,

    pub fn init(allocator: std.mem.Allocator, name: []const u8, value: f64, metric_type: MetricType) Metric {
        return Metric{
            .name = name,
            .value = value,
            .metric_type = metric_type,
            .tags = std.StringHashMap([]const u8).init(allocator),
            .timestamp = std.time.timestamp(),
        };
    }

    pub fn deinit(self: *Metric) void {
        // Clean up tags
        var it = self.tags.iterator();
        while (it.next()) |entry| {
            self.tags.allocator.free(entry.key_ptr.*);
            self.tags.allocator.free(entry.value_ptr.*);
        }
        self.tags.deinit();
    }

    // Add a tag to the metric
    pub fn addTag(self: *Metric, key: []const u8, value: []const u8) !void {
        const dup_key = try self.tags.allocator.dupe(u8, key);
        const dup_value = try self.tags.allocator.dupe(u8, value);
        try self.tags.put(dup_key, dup_value);
    }

    // Get the metric as a formatted string
    pub fn toString(self: *const Metric, buffer: []u8) ![]u8 {
        var stream = std.io.fixedBufferStream(buffer);
        const writer = stream.writer();

        try writer.print("{s} ", .{self.name});

        // Add tags
        var it = self.tags.iterator();
        try writer.writeAll("{");
        var first = true;
        while (it.next()) |entry| {
            if (!first) {
                try writer.writeAll(",");
            }
            try writer.print("{s}={s}", .{entry.key_ptr.*, entry.value_ptr.*});
            first = false;
        }
        try writer.writeAll("} ");

        // Add value and timestamp
        try writer.print("{} {}", .{self.value, self.timestamp});

        return stream.getWritten();
    }
};

// HistogramBucket represents a bucket in a histogram
pub const HistogramBucket = struct {
    upper_bound: f64,
    count: u64,
};

// Histogram represents a histogram metric
pub const Histogram = struct {
    buckets: []HistogramBucket,
    count: u64,
    sum: f64,

    pub fn init(allocator: std.mem.Allocator, bucket_bounds: []const f64) Histogram {
        const buckets = allocator.alloc(HistogramBucket, bucket_bounds.len + 1) catch unreachable;
        
        // Initialize buckets
        for (bucket_bounds, 0..) |bound, i| {
            buckets[i] = HistogramBucket{
                .upper_bound = bound,
                .count = 0,
            };
        }
        
        // Add infinity bucket
        buckets[bucket_bounds.len] = HistogramBucket{
            .upper_bound = std.math.inf(f64),
            .count = 0,
        };

        return Histogram{
            .buckets = buckets,
            .count = 0,
            .sum = 0.0,
        };
    }

    pub fn deinit(self: *Histogram, allocator: std.mem.Allocator) void {
        allocator.free(self.buckets);
    }

    // Observe a value
    pub fn observe(self: *Histogram, value: f64) void {
        self.count += 1;
        self.sum += value;

        // Find the appropriate bucket
        for (self.buckets) |*bucket| {
            if (value <= bucket.upper_bound) {
                bucket.count += 1;
                break;
            }
        }
    }

    // Get the count of observations
    pub fn getCount(self: *const Histogram) u64 {
        return self.count;
    }

    // Get the sum of observations
    pub fn getSum(self: *const Histogram) f64 {
        return self.sum;
    }

    // Get a specific bucket count
    pub fn getBucketCount(self: *const Histogram, index: usize) u64 {
        if (index < self.buckets.len) {
            return self.buckets[index].count;
        }
        return 0;
    }
};

// Counter represents a counter metric
pub const Counter = struct {
    value: u64,

    pub fn init() Counter {
        return Counter{
            .value = 0,
        };
    }

    // Increment the counter
    pub fn increment(self: *Counter) void {
        self.value += 1;
    }

    // Add a value to the counter
    pub fn add(self: *Counter, value: u64) void {
        self.value += value;
    }

    // Get the counter value
    pub fn getValue(self: *const Counter) u64 {
        return self.value;
    }

    // Reset the counter
    pub fn reset(self: *Counter) void {
        self.value = 0;
    }
};

// Gauge represents a gauge metric
pub const Gauge = struct {
    value: f64,

    pub fn init(initial_value: f64) Gauge {
        return Gauge{
            .value = initial_value,
        };
    }

    // Set the gauge value
    pub fn set(self: *Gauge, value: f64) void {
        self.value = value;
    }

    // Increment the gauge value
    pub fn increment(self: *Gauge) void {
        self.value += 1.0;
    }

    // Decrement the gauge value
    pub fn decrement(self: *Gauge) void {
        self.value -= 1.0;
    }

    // Add a value to the gauge
    pub fn add(self: *Gauge, value: f64) void {
        self.value += value;
    }

    // Subtract a value from the gauge
    pub fn subtract(self: *Gauge, value: f64) void {
        self.value -= value;
    }

    // Get the gauge value
    pub fn getValue(self: *const Gauge) f64 {
        return self.value;
    }
};

// MetricsCollector is responsible for collecting and exporting system performance metrics
pub const MetricsCollector = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    // Metrics storage
    counters: std.StringHashMap(Counter),
    gauges: std.StringHashMap(Gauge),
    histograms: std.StringHashMap(Histogram),
    // Exporter (we'll implement different exporters later)
    // exporter: ?Exporter,
    // Running state
    running: bool,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) MetricsCollector {
        return MetricsCollector{
            .allocator = allocator,
            .config = config,
            .counters = std.StringHashMap(Counter).init(allocator),
            .gauges = std.StringHashMap(Gauge).init(allocator),
            .histograms = std.StringHashMap(Histogram).init(allocator),
            .running = false,
        };
    }

    // Deinitialize the metrics collector
    pub fn deinit(self: *MetricsCollector) void {
        // Clean up counters
        self.counters.deinit();

        // Clean up gauges
        self.gauges.deinit();

        // Clean up histograms
        var hist_it = self.histograms.iterator();
        while (hist_it.next()) |entry| {
            entry.value_ptr.deinit(self.allocator);
        }
        self.histograms.deinit();
    }

    // Start the metrics collector
    pub fn start(self: *MetricsCollector) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting metrics collector\n", .{});

        // Initialize metrics exporter
        // This would start the appropriate exporter based on configuration

        self.running = true;
        std.debug.print("Metrics collector started successfully\n", .{});
    }

    // Stop the metrics collector
    pub fn stop(self: *MetricsCollector) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping metrics collector\n", .{});

        // Stop metrics exporter

        self.running = false;
        std.debug.print("Metrics collector stopped\n", .{});
    }

    // Increment a counter
    pub fn incrementCounter(self: *MetricsCollector, name: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        const get_or_put_result = try self.counters.getOrPut(name);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.increment();
        } else {
            get_or_put_result.value_ptr.* = Counter.init();
            get_or_put_result.value_ptr.increment();
        }

        std.debug.print("Incremented counter: {s}\n", .{name});
    }

    // Add to a counter
    pub fn addToCounter(self: *MetricsCollector, name: []const u8, value: u64) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        const get_or_put_result = try self.counters.getOrPut(name);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.add(value);
        } else {
            get_or_put_result.value_ptr.* = Counter.init();
            get_or_put_result.value_ptr.add(value);
        }

        std.debug.print("Added {} to counter: {s}\n", .{value, name});
    }

    // Set a gauge value
    pub fn setGauge(self: *MetricsCollector, name: []const u8, value: f64) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        const get_or_put_result = try self.gauges.getOrPut(name);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.set(value);
        } else {
            get_or_put_result.value_ptr.* = Gauge.init(value);
        }

        std.debug.print("Set gauge {s} to {}\n", .{name, value});
    }

    // Increment a gauge
    pub fn incrementGauge(self: *MetricsCollector, name: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        const get_or_put_result = try self.gauges.getOrPut(name);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.increment();
        } else {
            get_or_put_result.value_ptr.* = Gauge.init(1.0);
        }

        std.debug.print("Incremented gauge: {s}\n", .{name});
    }

    // Decrement a gauge
    pub fn decrementGauge(self: *MetricsCollector, name: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        const get_or_put_result = try self.gauges.getOrPut(name);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.decrement();
        } else {
            get_or_put_result.value_ptr.* = Gauge.init(-1.0);
        }

        std.debug.print("Decremented gauge: {s}\n", .{name});
    }

    // Observe a histogram value
    pub fn observeHistogram(self: *MetricsCollector, name: []const u8, value: f64) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        const get_or_put_result = try self.histograms.getOrPut(name);
        if (get_or_put_result.found_existing) {
            get_or_put_result.value_ptr.observe(value);
        } else {
            // Create default histogram with common bucket boundaries
            const bucket_bounds = [_]f64{ 0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0, 10.0 };
            get_or_put_result.value_ptr.* = Histogram.init(self.allocator, &bucket_bounds);
            get_or_put_result.value_ptr.observe(value);
        }

        std.debug.print("Observed {} in histogram: {s}\n", .{value, name});
    }

    // Get a counter value
    pub fn getCounterValue(self: *const MetricsCollector, name: []const u8) ?u64 {
        if (!self.running) {
            return null;
        }

        if (self.counters.get(name)) |counter| {
            return counter.getValue();
        }
        return null;
    }

    // Get a gauge value
    pub fn getGaugeValue(self: *const MetricsCollector, name: []const u8) ?f64 {
        if (!self.running) {
            return null;
        }

        if (self.gauges.get(name)) |gauge| {
            return gauge.getValue();
        }
        return null;
    }

    // Export metrics in Prometheus format
    pub fn exportPrometheus(self: *const MetricsCollector, buffer: []u8) ![]u8 {
        if (!self.running) {
            return error.NotRunning;
        }

        var stream = std.io.fixedBufferStream(buffer);
        const writer = stream.writer();

        // Export counters
        var counter_it = self.counters.iterator();
        while (counter_it.next()) |entry| {
            try writer.print("# TYPE {s} counter\n", .{entry.key_ptr.*});
            try writer.print("{s} {}\n", .{entry.key_ptr.*, entry.value_ptr.getValue()});
        }

        // Export gauges
        var gauge_it = self.gauges.iterator();
        while (gauge_it.next()) |entry| {
            try writer.print("# TYPE {s} gauge\n", .{entry.key_ptr.*});
            try writer.print("{s} {}\n", .{entry.key_ptr.*, entry.value_ptr.getValue()});
        }

        // Export histograms
        var hist_it = self.histograms.iterator();
        while (hist_it.next()) |entry| {
            try writer.print("# TYPE {s} histogram\n", .{entry.key_ptr.*});
            
            // Export bucket counts
            for (entry.value_ptr.buckets, 0..) |bucket, i| {
                if (bucket.upper_bound == std.math.inf(f64)) {
                    try writer.print("{s}_bucket{{le=\"+Inf\"}} {}\n", .{entry.key_ptr.*, bucket.count});
                } else {
                    try writer.print("{s}_bucket{{le=\"{}\"}} {}\n", .{entry.key_ptr.*, bucket.upper_bound, bucket.count});
                }
                
                // Also export cumulative counts
                if (i > 0) {
                    const prev_bucket = entry.value_ptr.buckets[i - 1];
                    try writer.print("{s}_bucket{{le=\"{}\"}} {}\n", .{entry.key_ptr.*, bucket.upper_bound, bucket.count + prev_bucket.count});
                }
            }
            
            // Export count and sum
            try writer.print("{s}_count {}\n", .{entry.key_ptr.*, entry.value_ptr.getCount()});
            try writer.print("{s}_sum {}\n", .{entry.key_ptr.*, entry.value_ptr.getSum()});
        }

        return stream.getWritten();
    }

    // Get health check response
    pub fn getHealthCheck(self: *const MetricsCollector) ![]u8 {
        if (!self.running) {
            return error.NotRunning;
        }

        // Allocate buffer for health check response
        const buffer = try self.allocator.alloc(u8, 1024);
        errdefer self.allocator.free(buffer);

        var stream = std.io.fixedBufferStream(buffer);
        const writer = stream.writer();

        try writer.writeAll("{\n");
        try writer.print("  \"status\": \"healthy\",\n", .{});
        try writer.print("  \"proxy_id\": \"{s}\",\n", .{self.config.config.proxy_id orelse "unknown"});
        try writer.print("  \"uptime_seconds\": {},\n", .{std.time.timestamp()});
        try writer.print("  \"version\": \"1.0.0\",\n", .{});
        
        // Add checks
        try writer.writeAll("  \"checks\": {\n");
        try writer.print("    \"metrics_collector\": {{\"status\": \"healthy\", \"timestamp\": {}}}\n", .{std.time.timestamp()});
        try writer.writeAll("  },\n");
        
        // Add metrics
        try writer.writeAll("  \"metrics\": {\n");
        
        // Add some sample metrics
        if (self.getCounterValue("active_connections")) |value| {
            try writer.print("    \"active_connections\": {},\n", .{value});
        }
        
        if (self.getGaugeValue("memory_usage_mb")) |value| {
            try writer.print("    \"memory_usage_mb\": {},\n", .{@as(u64, @intFromFloat(value))});
        }
        
        try writer.writeAll("  }\n");
        try writer.writeAll("}\n");

        const written = stream.getWritten();
        const result = try self.allocator.dupe(u8, written);
        self.allocator.free(buffer);
        return result;
    }
};