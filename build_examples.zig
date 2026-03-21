// Build configuration for the HTTP server examples
const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // TCP Server Example
    const tcp_server = b.addExecutable(.{
        .name = "tcp-server",
        .root_source_file = .{ .path = "src/examples/tcp_server.zig" },
        .target = target,
        .optimize = optimize,
    });
    b.installArtifact(tcp_server);

    const tcp_server_run_cmd = b.addRunArtifact(tcp_server);
    const tcp_server_run_step = b.step("run-tcp", "Run the TCP server example");
    tcp_server_run_step.dependOn(&tcp_server_run_cmd.step);

    // Basic HTTP Server Example
    const http_server = b.addExecutable(.{
        .name = "http-server",
        .root_source_file = .{ .path = "src/examples/http_server.zig" },
        .target = target,
        .optimize = optimize,
    });
    b.installArtifact(http_server);

    const http_server_run_cmd = b.addRunArtifact(http_server);
    const http_server_run_step = b.step("run-http", "Run the basic HTTP server example");
    http_server_run_step.dependOn(&http_server_run_cmd.step);

    // Advanced HTTP Server Example
    const advanced_http_server = b.addExecutable(.{
        .name = "advanced-http-server",
        .root_source_file = .{ .path = "src/examples/advanced_http_server.zig" },
        .target = target,
        .optimize = optimize,
    });
    b.installArtifact(advanced_http_server);

    const advanced_http_server_run_cmd = b.addRunArtifact(advanced_http_server);
    const advanced_http_server_run_step = b.step("run-advanced-http", "Run the advanced HTTP server example");
    advanced_http_server_run_step.dependOn(&advanced_http_server_run_cmd.step);
}