const std = @import("std");
const nng = @cImport({
    @cInclude("nng/nng.h");
    @cInclude("nng/protocol/pubsub0/pub.h");
    @cInclude("nng/protocol/pubsub0/sub.h");
});

pub fn main() !void {
    // Test NNG library availability
    std.debug.print("Testing NNG library availability\n", .{});
    
    // Initialize NNG
    var pub_socket: nng.nng_socket = undefined;
    var sub_socket: nng.nng_socket = undefined;
    
    // Try to create a PUB socket
    const pub_result = nng.nng_pub0_open(&pub_socket);
    if (pub_result != 0) {
        std.debug.print("Failed to create PUB socket: {}\n", .{pub_result});
        return error.NNGError;
    }
    
    std.debug.print("Successfully created PUB socket\n", .{});
    
    // Try to create a SUB socket
    const sub_result = nng.nng_sub0_open(&sub_socket);
    if (sub_result != 0) {
        std.debug.print("Failed to create SUB socket: {}\n", .{sub_result});
        _ = nng.nng_close(pub_socket);
        return error.NNGError;
    }
    
    std.debug.print("Successfully created SUB socket\n", .{});
    
    // Bind PUB socket to address
    const bind_result = nng.nng_listen(pub_socket, "tcp://127.0.0.1:5555", null, 0);
    if (bind_result != 0) {
        std.debug.print("Failed to bind PUB socket: {}\n", .{bind_result});
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    std.debug.print("Successfully bound PUB socket to tcp://127.0.0.1:5555\n", .{});
    
    // Connect SUB socket to address
    const connect_result = nng.nng_dial(sub_socket, "tcp://127.0.0.1:5555", null, 0);
    if (connect_result != 0) {
        std.debug.print("Failed to connect SUB socket: {}\n", .{connect_result});
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    std.debug.print("Successfully connected SUB socket to tcp://127.0.0.1:5555\n", .{});
    
    // Subscribe to all topics
    const subscribe_result = nng.nng_setopt(sub_socket, nng.NNG_OPT_SUB_SUBSCRIBE, "", 0);
    if (subscribe_result != 0) {
        std.debug.print("Failed to subscribe to topics: {}\n", .{subscribe_result});
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    std.debug.print("Successfully subscribed to all topics\n", .{});
    
    // Send a test message
    var msg: ?*nng.nng_msg = null;
    const alloc_result = nng.nng_msg_alloc(&msg, 0);
    if (alloc_result != 0) {
        std.debug.print("Failed to allocate message: {}\n", .{alloc_result});
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    const test_data = "Hello, NNG!";
    const append_result = nng.nng_msg_append(msg.?, test_data.ptr, test_data.len);
    if (append_result != 0) {
        std.debug.print("Failed to append message data: {}\n", .{append_result});
        nng.nng_msg_free(msg.?);
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    const send_result = nng.nng_sendmsg(pub_socket, msg.?, 0);
    if (send_result != 0) {
        std.debug.print("Failed to send message: {}\n", .{send_result});
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    std.debug.print("Successfully sent test message\n", .{});
    
    // Receive the test message
    var recv_msg: ?*nng.nng_msg = null;
    const recv_result = nng.nng_recvmsg(sub_socket, &recv_msg, 0);
    if (recv_result != 0) {
        std.debug.print("Failed to receive message: {}\n", .{recv_result});
        _ = nng.nng_close(pub_socket);
        _ = nng.nng_close(sub_socket);
        return error.NNGError;
    }
    
    const recv_data = nng.nng_msg_body(recv_msg.?);
    const recv_len = nng.nng_msg_len(recv_msg.?);
    const received = @as([*]u8, @ptrCast(recv_data))[0..recv_len];
    
    std.debug.print("Received message: {s}\n", .{received});
    
    // Free received message
    nng.nng_msg_free(recv_msg.?);
    
    // Close sockets
    _ = nng.nng_close(pub_socket);
    _ = nng.nng_close(sub_socket);
    
    std.debug.print("NNG library test completed successfully\n", .{});
}