const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Create the root module with target and optimize settings
    const root_module = b.createModule(.{
        .root_source_file = .{ .src_path = .{ .owner = b, .sub_path = "src/main.zig" } },
        .target = target,
        .optimize = optimize,
    });

    const exe = b.addExecutable(.{
        .name = "sse-proxy",
        .root_module = root_module,
    });
    exe.linkLibC();
    exe.linkSystemLibrary("nng"); // Link with NNG library
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    // Tests
    const unit_tests = b.addTest(.{ .root_module = root_module });
    unit_tests.linkLibC();
    unit_tests.linkSystemLibrary("nng");
    const run_unit_tests = b.addRunArtifact(unit_tests);

    // Tests step
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_unit_tests.step);

    // A missing path must fail even with config/proxy.toml in the working directory.
    const missing_path = b.addRunArtifact(exe);
    missing_path.setCwd(b.path("."));
    missing_path.addArg("--config");
    missing_path.addCheck(.{ .expect_stderr_match = "Usage: sse-proxy" });
    missing_path.expectExitCode(2);
    test_step.dependOn(&missing_path.step);

    // Optional extended tests from tests/ directory (enable with -Dext_tests=true)
    const ext_tests = b.option(bool, "ext_tests", "Run extended tests in tests/ directory") orelse false;
    if (ext_tests) {
        const app_mod = b.createModule(.{
            .root_source_file = .{ .src_path = .{ .owner = b, .sub_path = "src/root.zig" } },
            .target = target,
            .optimize = optimize,
        });
        const test_files = [_][]const u8{
            "tests/test_config.zig",
            "tests/test_connection_pool.zig",
            "tests/test_http_server.zig",
            "tests/test_jwt_verifier.zig",
        };
        inline for (test_files) |tf| {
            const mod = b.createModule(.{ .root_source_file = .{ .src_path = .{ .owner = b, .sub_path = tf } }, .target = target, .optimize = optimize });
            mod.addImport("app", app_mod);
            const t = b.addTest(.{ .root_module = mod });
            t.linkLibC();
            t.linkSystemLibrary("nng");
            const run_t = b.addRunArtifact(t);
            test_step.dependOn(&run_t.step);
        }
    }
}
