const std = @import("std");
const ConfigManager = @import("config.zig");
const nng = @cImport({
    @cInclude("nng/nng.h");
    @cInclude("nng/protocol/pubsub0/pub.h");
    @cInclude("nng/protocol/pubsub0/sub.h");
});

// NNGWrapper is a wrapper around the NNG library
pub const NNGWrapper = struct {
    config: ConfigManager.ConfigManager,
    allocator: std.mem.Allocator,
    pub_socket: nng.nng_socket,
    sub_socket: nng.nng_socket,
    running: bool,
    // Metrics tracking
    connection_count: usize,
    topic_count: usize,
    messages_sent: u64,
    messages_received: u64,
    bytes_sent: u64,
    bytes_received: u64,
    connection_errors: usize,
    message_errors: usize,
    subscription_errors: usize,

    pub fn init(allocator: std.mem.Allocator, config: ConfigManager.ConfigManager) NNGWrapper {
        return NNGWrapper{
            .allocator = allocator,
            .config = config,
            .pub_socket = undefined,
            .sub_socket = undefined,
            .running = false,
            .connection_count = 0,
            .topic_count = 0,
            .messages_sent = 0,
            .messages_received = 0,
            .bytes_sent = 0,
            .bytes_received = 0,
            .connection_errors = 0,
            .message_errors = 0,
            .subscription_errors = 0,
        };
    }

    // Deinitialize the NNG wrapper
    pub fn deinit(self: *NNGWrapper) void {
        // Clean up any allocated resources
        _ = self; // Mark as used
    }

    // Start the NNG wrapper
    pub fn start(self: *NNGWrapper) !void {
        if (self.running) {
            return error.AlreadyRunning;
        }

        std.debug.print("Starting NNG wrapper\n", .{});

        // Initialize NNG library
        const pub_result = nng.nng_pub0_open(&self.pub_socket);
        if (pub_result != 0) {
            std.debug.print("Failed to create PUB socket: {}\n", .{pub_result});
            return error.NNGError;
        }

        const sub_result = nng.nng_sub0_open(&self.sub_socket);
        if (sub_result != 0) {
            std.debug.print("Failed to create SUB socket: {}\n", .{sub_result});
            _ = nng.nng_close(self.pub_socket);
            return error.NNGError;
        }

        // Bind to listen addresses for PUB socket
        for (self.config.config.nng.listen_addresses) |listen_addr| {
            std.debug.print("Binding PUB socket to: {s}\n", .{listen_addr});
            const bind_result = nng.nng_listen(self.pub_socket, listen_addr.ptr, null, 0);
            if (bind_result != 0) {
                std.debug.print("Failed to bind PUB socket to {s}: {}\n", .{ listen_addr, bind_result });
                _ = nng.nng_close(self.pub_socket);
                _ = nng.nng_close(self.sub_socket);
                self.connection_errors += 1;
                return error.NNGError;
            }
            self.connection_count += 1;
        }

        // Connect to peer addresses for SUB socket
        for (self.config.config.nng.peer_addresses) |peer_addr| {
            std.debug.print("Connecting SUB socket to peer: {s}\n", .{peer_addr});
            const dial_result = nng.nng_dial(self.sub_socket, peer_addr.ptr, null, 0);
            if (dial_result != 0) {
                std.debug.print("Failed to connect SUB socket to {s}: {}\n", .{ peer_addr, dial_result });
                _ = nng.nng_close(self.pub_socket);
                _ = nng.nng_close(self.sub_socket);
                self.connection_errors += 1;
                return error.NNGError;
            }
            self.connection_count += 1;
        }

        // Omit global subscribe-all; rely on explicit topic subscriptions

        self.running = true;
        std.debug.print("NNG wrapper started successfully\n", .{});
    }

    // Stop the NNG wrapper
    pub fn stop(self: *NNGWrapper) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Stopping NNG wrapper\n", .{});

        // Close sockets
        _ = nng.nng_close(self.pub_socket);
        _ = nng.nng_close(self.sub_socket);

        self.running = false;
        std.debug.print("NNG wrapper stopped\n", .{});
    }

    // Send a message to a topic
    pub fn sendToTopic(self: *NNGWrapper, topic: [16]u8, message: []const u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Sending message to topic: {any}\n", .{topic});

        // Create NNG message
        var msg: ?*nng.nng_msg = null;
        const alloc_result = nng.nng_msg_alloc(&msg, 0);
        if (alloc_result != 0) {
            std.debug.print("Failed to allocate NNG message: {}\n", .{alloc_result});
            return error.NNGError;
        }

        // Add topic header
        const header_result = nng.nng_msg_header_append(msg.?, &topic, topic.len);
        if (header_result != 0) {
            std.debug.print("Failed to append topic header: {}\n", .{header_result});
            nng.nng_msg_free(msg.?);
            return error.NNGError;
        }

        // Add message payload
        const append_result = nng.nng_msg_append(msg.?, message.ptr, message.len);
        if (append_result != 0) {
            std.debug.print("Failed to append message payload: {}\n", .{append_result});
            nng.nng_msg_free(msg.?);
            return error.NNGError;
        }

        // Send message
        const send_result = nng.nng_sendmsg(self.pub_socket, msg.?, 0);
        if (send_result != 0) {
            std.debug.print("Failed to send NNG message: {}\n", .{send_result});
            self.message_errors += 1;
            return error.NNGError;
        }

        // Update metrics
        self.messages_sent += 1;
        self.bytes_sent += @as(u64, @intCast(message.len));

        std.debug.print("Message sent successfully\n", .{});
    }

    // Receive a message from a topic
    pub fn receiveFromTopic(self: *NNGWrapper, topic: [16]u8) ![]const u8 {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Receiving message from topic: {any}\n", .{topic});

        // Receive message
        var msg: ?*nng.nng_msg = null;
        const recv_result = nng.nng_recvmsg(self.sub_socket, &msg, 0);
        if (recv_result != 0) {
            std.debug.print("Failed to receive NNG message: {}\n", .{recv_result});
            self.message_errors += 1;
            return error.NNGError;
        }

        // Extract topic header
        const header = nng.nng_msg_header(msg.?);
        const header_len = nng.nng_msg_header_len(msg.?);
        if (header_len != topic.len or !std.mem.eql(u8, header[0..header_len], &topic)) {
            std.debug.print("Received message for wrong topic\n", .{});
            nng.nng_msg_free(msg.?);
            return error.WrongTopic;
        }

        // Extract message payload
        const payload = nng.nng_msg_body(msg.?);
        const payload_len = nng.nng_msg_len(msg.?);
        const result = try self.allocator.dupe(u8, payload[0..payload_len]);

        // Update metrics
        self.messages_received += 1;
        self.bytes_received += @as(u64, @intCast(payload_len));

        // Free message
        nng.nng_msg_free(msg.?);

        std.debug.print("Message received successfully\n", .{});

        return result;
    }

    pub const Received = struct {
        topic: [16]u8,
        payload: []const u8,
    };

    // Receive any message and return topic + payload
    pub fn receiveAny(self: *NNGWrapper) !Received {
        if (!self.running) return error.NotRunning;
        var msg: ?*nng.nng_msg = null;
        const recv_result = nng.nng_recvmsg(self.sub_socket, &msg, 0);
        if (recv_result != 0) return error.NNGError;
        const header_any = nng.nng_msg_header(msg.?);
        const header_len = nng.nng_msg_header_len(msg.?);
        if (header_len < 16) {
            nng.nng_msg_free(msg.?);
            return error.InvalidHeader;
        }
        var topic_buf: [16]u8 = undefined;
        const hdr_ptr = @as([*]const u8, @ptrCast(header_any));
        const hdr_slice = hdr_ptr[0..header_len];
        @memcpy(&topic_buf, hdr_slice[0..16]);
        const payload_any = nng.nng_msg_body(msg.?);
        const payload_len = nng.nng_msg_len(msg.?);
        const payload_ptr = @as([*]const u8, @ptrCast(payload_any));
        const payload_slice = payload_ptr[0..payload_len];
        const dup = try self.allocator.dupe(u8, payload_slice);
        self.messages_received += 1;
        self.bytes_received += @as(u64, @intCast(payload_len));
        nng.nng_msg_free(msg.?);
        return Received{ .topic = topic_buf, .payload = dup };
    }

    // Subscribe to a topic
    pub fn subscribeToTopic(self: *NNGWrapper, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Subscribing to topic: {any}\n", .{topic});

        // Set subscription filter on SUB socket
        const sub_result = nng.nng_setopt(self.sub_socket, nng.NNG_OPT_SUB_SUBSCRIBE, &topic, topic.len);
        if (sub_result != 0) {
            std.debug.print("Failed to subscribe to topic: {}\n", .{sub_result});
            self.subscription_errors += 1;
            return error.NNGError;
        }

        // Update metrics
        self.topic_count += 1;

        std.debug.print("Successfully subscribed to topic\n", .{});
    }

    // Unsubscribe from a topic
    pub fn unsubscribeFromTopic(self: *NNGWrapper, topic: [16]u8) !void {
        if (!self.running) {
            return error.NotRunning;
        }

        std.debug.print("Unsubscribing from topic: {any}\n", .{topic});

        // Remove subscription filter from SUB socket
        const unsub_result = nng.nng_setopt(self.sub_socket, nng.NNG_OPT_SUB_UNSUBSCRIBE, &topic, topic.len);
        if (unsub_result != 0) {
            std.debug.print("Failed to unsubscribe from topic: {}\n", .{unsub_result});
            self.subscription_errors += 1;
            return error.NNGError;
        }

        // Update metrics
        if (self.topic_count > 0) {
            self.topic_count -= 1;
        }

        std.debug.print("Successfully unsubscribed from topic\n", .{});
    }

    // Get the count of active connections
    pub fn getConnectionCount(self: *const NNGWrapper) usize {
        if (!self.running) {
            return 0;
        }

        // Return the actual connection count
        return self.connection_count;
    }

    // Get the count of subscribed topics
    pub fn getTopicCount(self: *const NNGWrapper) usize {
        if (!self.running) {
            return 0;
        }

        // Return the actual topic count
        return self.topic_count;
    }

    // Get the count of messages sent
    pub fn getMessagesSent(self: *const NNGWrapper) u64 {
        if (!self.running) {
            return 0;
        }

        // Return the actual message count
        return self.messages_sent;
    }

    // Get the count of messages received
    pub fn getMessagesReceived(self: *const NNGWrapper) u64 {
        if (!self.running) {
            return 0;
        }

        // Return the actual message count
        return self.messages_received;
    }

    // Get the count of bytes sent
    pub fn getBytesSent(self: *const NNGWrapper) u64 {
        if (!self.running) {
            return 0;
        }

        // Return the actual byte count
        return self.bytes_sent;
    }

    // Get the count of bytes received
    pub fn getBytesReceived(self: *const NNGWrapper) u64 {
        if (!self.running) {
            return 0;
        }

        // Return the actual byte count
        return self.bytes_received;
    }

    // Get the count of connection errors
    pub fn getConnectionErrors(self: *const NNGWrapper) usize {
        if (!self.running) {
            return 0;
        }

        // Return the actual error count
        return self.connection_errors;
    }

    // Get the count of message errors
    pub fn getMessageErrors(self: *const NNGWrapper) usize {
        if (!self.running) {
            return 0;
        }

    // Get the count of subscription errors
    }

    // Get the count of subscription errors
    pub fn getSubscriptionErrors(self: *const NNGWrapper) usize {
        if (!self.running) {
            return 0;
        }

        // Return the actual error count
        return self.subscription_errors;
    }
};
