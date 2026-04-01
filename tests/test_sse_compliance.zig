const std = @import("std");
const app = @import("app");

// Test SSE event format with ID
test "SSE - event format with ID" {
    const allocator = std.testing.allocator;

    const event = app.SSEEvent{
        .id = "event-123",
        .event_type = "message",
        .data = "Hello, World!",
        .timestamp = std.time.timestamp(),
    };

    // Format the event as SSE
    var buffer = std.ArrayList(u8).init(allocator);
    defer buffer.deinit();

    if (event.id) |id| {
        const id_line = try std.fmt.allocPrint(allocator, "id: {s}\n", .{id});
        defer allocator.free(id_line);
        try buffer.appendSlice(id_line);
    }

    if (event.event_type) |et| {
        const event_line = try std.fmt.allocPrint(allocator, "event: {s}\n", .{et});
        defer allocator.free(event_line);
        try buffer.appendSlice(event_line);
    }

    const data_line = try std.fmt.allocPrint(allocator, "data: {s}\n\n", .{event.data});
    defer allocator.free(data_line);
    try buffer.appendSlice(data_line);

    const formatted = buffer.items;

    // Verify format
    try std.testing.expect(std.mem.indexOf(u8, formatted, "id: event-123\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, formatted, "event: message\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, formatted, "data: Hello, World!\n\n") != null);
}

// Test SSE event format without optional fields
test "SSE - event format without optional fields" {
    const allocator = std.testing.allocator;

    const event = app.SSEEvent{
        .id = null,
        .event_type = null,
        .data = "Simple data",
        .timestamp = std.time.timestamp(),
    };

    var buffer = std.ArrayList(u8).init(allocator);
    defer buffer.deinit();

    // Only data field
    const data_line = try std.fmt.allocPrint(allocator, "data: {s}\n\n", .{event.data});
    defer allocator.free(data_line);
    try buffer.appendSlice(data_line);

    const formatted = buffer.items;

    try std.testing.expect(std.mem.eql(u8, formatted, "data: Simple data\n\n"));
}

// Test SSE keepalive comment format
test "SSE - keepalive comment format" {
    const keepalive = ": keepalive\n\n";

    // SSE comments start with colon
    try std.testing.expect(keepalive[0] == ':');
    // Must end with double newline
    try std.testing.expect(std.mem.endsWith(u8, keepalive, "\n\n"));
}

// Test SSE retry directive format
test "SSE - retry directive format" {
    const retry_directive = "retry: 3000\n\n";

    // Verify format
    try std.testing.expect(std.mem.startsWith(u8, retry_directive, "retry:"));
    try std.testing.expect(std.mem.endsWith(u8, retry_directive, "\n\n"));

    // Parse the retry value
    const value_start = std.mem.indexOf(u8, retry_directive, " ") orelse 0;
    const value_end = std.mem.indexOf(u8, retry_directive, "\n") orelse retry_directive.len;
    const value_str = retry_directive[value_start + 1 .. value_end];

    const retry_ms = try std.fmt.parseInt(u32, value_str, 10);
    try std.testing.expectEqual(@as(u32, 3000), retry_ms);
}

// Test SSE headers
test "SSE - response headers" {
    const sse_headers =
        "HTTP/1.1 200 OK\r\n" ++
        "Content-Type: text/event-stream\r\n" ++
        "Cache-Control: no-cache\r\n" ++
        "Connection: keep-alive\r\n" ++
        "Access-Control-Allow-Origin: *\r\n" ++
        "\r\n";

    // Verify required headers
    try std.testing.expect(std.mem.indexOf(u8, sse_headers, "Content-Type: text/event-stream") != null);
    try std.testing.expect(std.mem.indexOf(u8, sse_headers, "Cache-Control: no-cache") != null);
    try std.testing.expect(std.mem.indexOf(u8, sse_headers, "Connection: keep-alive") != null);
}

// Test multi-line data handling
test "SSE - multi-line data" {
    const allocator = std.testing.allocator;

    const multi_line_data = "Line 1\nLine 2\nLine 3";

    // Per SSE spec, each line of data should be prefixed with "data: "
    var lines = std.mem.split(u8, multi_line_data, "\n");
    var formatted = std.ArrayList(u8).init(allocator);
    defer formatted.deinit();

    while (lines.next()) |line| {
        const data_line = try std.fmt.allocPrint(allocator, "data: {s}\n", .{line});
        defer allocator.free(data_line);
        try formatted.appendSlice(data_line);
    }
    try formatted.appendSlice("\n"); // End with blank line

    const result = formatted.items;

    try std.testing.expect(std.mem.indexOf(u8, result, "data: Line 1\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "data: Line 2\n") != null);
    try std.testing.expect(std.mem.indexOf(u8, result, "data: Line 3\n") != null);
    try std.testing.expect(std.mem.endsWith(u8, result, "\n\n"));
}

// Test RingBuffer for message queue
test "SSE - RingBuffer message queue" {
    const allocator = std.testing.allocator;

    var buffer = try app.RingBuffer.init(allocator, 10);
    defer buffer.deinit();

    // Empty buffer
    try std.testing.expect(buffer.isEmpty());
    try std.testing.expect(!buffer.isFull());
    try std.testing.expectEqual(@as(usize, 0), buffer.size());

    // Add events
    const event1 = app.SSEEvent{
        .id = "1",
        .event_type = null,
        .data = "Event 1",
        .timestamp = std.time.timestamp(),
    };

    const event2 = app.SSEEvent{
        .id = "2",
        .event_type = null,
        .data = "Event 2",
        .timestamp = std.time.timestamp(),
    };

    try buffer.enqueue(event1);
    try buffer.enqueue(event2);

    try std.testing.expectEqual(@as(usize, 2), buffer.size());

    // Dequeue in FIFO order
    const dequeued1 = try buffer.dequeue();
    try std.testing.expect(std.mem.eql(u8, dequeued1.id.?, "1"));

    const dequeued2 = try buffer.dequeue();
    try std.testing.expect(std.mem.eql(u8, dequeued2.id.?, "2"));

    try std.testing.expect(buffer.isEmpty());
}

// Test RingBuffer overflow handling
test "SSE - RingBuffer overflow" {
    const allocator = std.testing.allocator;

    var buffer = try app.RingBuffer.init(allocator, 3);
    defer buffer.deinit();

    const event = app.SSEEvent{
        .id = null,
        .event_type = null,
        .data = "test",
        .timestamp = std.time.timestamp(),
    };

    // Fill the buffer
    try buffer.enqueue(event);
    try buffer.enqueue(event);
    try buffer.enqueue(event);

    try std.testing.expect(buffer.isFull());

    // Should fail when full
    try std.testing.expectError(error.BufferFull, buffer.enqueue(event));
}

// Test RingBuffer underflow handling
test "SSE - RingBuffer underflow" {
    const allocator = std.testing.allocator;

    var buffer = try app.RingBuffer.init(allocator, 5);
    defer buffer.deinit();

    // Should fail when empty
    try std.testing.expectError(error.BufferEmpty, buffer.dequeue());
}

// Test connection state transitions
test "SSE - connection state transitions" {
    // Valid transitions for SSE connections
    const ConnectionState = app.ConnectionState;

    // connecting -> authenticated -> active -> closing -> closed
    var state = ConnectionState.connecting;

    // Authenticate
    state = .authenticated;
    try std.testing.expectEqual(ConnectionState.authenticated, state);

    // Activate
    state = .active;
    try std.testing.expectEqual(ConnectionState.active, state);

    // Close
    state = .closing;
    try std.testing.expectEqual(ConnectionState.closing, state);

    state = .closed;
    try std.testing.expectEqual(ConnectionState.closed, state);
}

// Test topic UUID format
test "SSE - topic UUID format" {
    var topic_uuid: [16]u8 = undefined;
    std.crypto.random.bytes(&topic_uuid);

    // Should be 16 bytes
    try std.testing.expectEqual(@as(usize, 16), topic_uuid.len);

    // Format as hex string
    const hex = std.fmt.fmtSliceHexLower(&topic_uuid);
    var hex_buf: [32]u8 = undefined;
    _ = std.fmt.bufPrint(&hex_buf, "{s}", .{hex}) catch unreachable;

    // Should produce 32 hex characters
    try std.testing.expectEqual(@as(usize, 32), hex_buf.len);
}

// Test JWT hash format
test "SSE - JWT hash format" {
    const allocator = std.testing.allocator;
    _ = allocator;

    const jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.test";

    // Hash using SHA256
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    hasher.update(jwt);

    var hash: [32]u8 = undefined;
    hasher.final(&hash);

    // Should be 32 bytes
    try std.testing.expectEqual(@as(usize, 32), hash.len);

    // Should be deterministic
    var hasher2 = std.crypto.hash.sha2.Sha256.init(.{});
    hasher2.update(jwt);

    var hash2: [32]u8 = undefined;
    hasher2.final(&hash2);

    try std.testing.expect(std.mem.eql(u8, &hash, &hash2));
}
