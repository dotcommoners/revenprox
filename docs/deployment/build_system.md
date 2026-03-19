# Build System

## Overview

The SSE Proxy System uses Zig's built-in build system for compiling and packaging the application. The build system handles dependencies, compilation flags, and packaging for different targets.

## Build Configuration (build.zig)

```zig
const std = @import("std");
const Build = std.Build;

pub fn build(b: *Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    // Main executable
    const exe = b.addExecutable(.{
        .name = "sse-proxy",
        .root_source_file = .{ .path = "src/main.zig" },
        .target = target,
        .optimize = optimize,
    });

    // Link dependencies
    exe.linkLibC();
    exe.linkSystemLibrary("nng");
    
    // Add include paths
    exe.addSystemIncludePath(.{ .path = "/usr/local/include" });
    exe.addLibraryPath(.{ .path = "/usr/local/lib" });

    // Install executable
    b.installArtifact(exe);

    // Run step
    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    if (b.args) |args| {
        run_cmd.addArgs(args);
    }

    const run_step = b.step("run", "Run the app");
    run_step.dependOn(&run_cmd.step);

    // Unit tests
    const unit_tests = b.addTest(.{
        .root_source_file = .{ .path = "src/main.zig" },
        .target = target,
        .optimize = optimize,
    });

    unit_tests.linkLibC();
    unit_tests.linkSystemLibrary("nng");

    const run_unit_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run unit tests");
    test_step.dependOn(&run_unit_tests.step);
}
```

## Build Commands

### Development Build

```bash
# Build with debug information
zig build

# Build and run
zig build run

# Build and run with arguments
zig build run -- --config config/dev.yaml
```

### Release Builds

```bash
# Release build with optimizations
zig build -Doptimize=ReleaseFast

# Release build with size optimizations
zig build -Doptimize=ReleaseSmall

# Release build with safety checks
zig build -Doptimize=ReleaseSafe
```

### Target-Specific Builds

```bash
# Build for specific target
zig build -Dtarget=x86_64-linux-gnu

# Build for ARM64
zig build -Dtarget=aarch64-linux-gnu

# Build for macOS
zig build -Dtarget=x86_64-macos-gnu
```

## Dependencies

### System Dependencies

- **Zig**: The compiler and build system
- **NNG**: Nano Message Next Generation library
- **Libc**: Standard C library for system calls

### Installing Dependencies

#### Ubuntu/Debian

```bash
# Install Zig
wget https://ziglang.org/download/0.11.0/zig-linux-x86_64-0.11.0.tar.xz
tar -xf zig-linux-x86_64-0.11.0.tar.xz
sudo cp zig-linux-x86_64-0.11.0/zig /usr/local/bin/

# Install NNG
sudo apt update
sudo apt install libnng-dev
```

#### macOS

```bash
# Install Zig
brew install zig

# Install NNG
brew install nng
```

#### Alpine Linux (Docker)

```dockerfile
RUN apk add --no-cache zig nng-dev
```

## Build Options

### Optimization Levels

- **Debug**: Default for development, includes debug info and safety checks
- **ReleaseFast**: Optimized for performance, disables most safety checks
- **ReleaseSafe**: Optimized for performance but keeps safety checks
- **ReleaseSmall**: Optimized for binary size

### Custom Build Options

```zig
// In build.zig
const enable_metrics = b.option(bool, "enable-metrics", "Enable metrics collection") orelse true;
const max_connections = b.option(u32, "max-connections", "Maximum connections") orelse 1000000;

// Use in compilation
if (enable_metrics) {
    exe.defineCMacro("ENABLE_METRICS", "1");
}
exe.defineCMacro("MAX_CONNECTIONS", max_connections);
```

Usage:
```bash
zig build -Denable-metrics=true -Dmax-connections=500000
```

## Cross-Compilation

Zig's build system makes cross-compilation straightforward:

```bash
# Build for Linux ARM64 on x86_64 machine
zig build -Dtarget=aarch64-linux-gnu

# Build for Windows x64
zig build -Dtarget=x86_64-windows-gnu

# Build for macOS ARM64
zig build -Dtarget=aarch64-macos-gnu
```

## Testing Integration

The build system includes testing capabilities:

```bash
# Run all unit tests
zig build test

# Run tests with verbose output
zig build test --verbose

# Run tests with specific filter
zig build test --test-filter "ConnectionPool"
```

## Packaging

### Creating Distribution Packages

```bash
# Build release version
zig build -Doptimize=ReleaseFast

# Create tarball
tar -czf sse-proxy-$(git describe --tags).tar.gz zig-out/bin/sse-proxy
```

### Docker Image Build

```dockerfile
FROM alpine:latest as builder
RUN apk add --no-cache zig nng-dev
COPY . /app
WORKDIR /app
RUN zig build -Doptimize=ReleaseFast

FROM alpine:latest
RUN apk add --no-cache nng ca-certificates
COPY --from=builder /app/zig-out/bin/sse-proxy /usr/local/bin/
EXPOSE 8080 5555
ENTRYPOINT ["/usr/local/bin/sse-proxy"]
```

## Continuous Integration

### GitHub Actions Example

```yaml
name: CI

on: [push, pull_request]

jobs:
  build:
    runs-on: ubuntu-latest
    steps:
    - uses: actions/checkout@v3
    - name: Install dependencies
      run: |
        sudo apt update
        sudo apt install libnng-dev
    - name: Install Zig
      run: |
        wget https://ziglang.org/download/0.11.0/zig-linux-x86_64-0.11.0.tar.xz
        tar -xf zig-linux-x86_64-0.11.0.tar.xz
        sudo cp zig-linux-x86_64-0.11.0/zig /usr/local/bin/
    - name: Build
      run: zig build
    - name: Test
      run: zig build test
```

## Debugging Builds

### Verbose Build Output

```bash
# Show detailed build steps
zig build --verbose

# Show linker commands
zig build --verbose-link

# Show compilation commands
zig build --verbose-cc
```

### Build Artifacts

Build artifacts are placed in the `zig-out` directory:

```
zig-out/
├── bin/
│   └── sse-proxy          # Compiled executable
└── lib/
    └── (shared libraries)  # If any
```

## Performance Considerations

### Compilation Speed

- Incremental compilation for faster development cycles
- Caching of compiled modules
- Parallel compilation of independent modules

### Binary Size

- Strip debug symbols for production builds
- Use `ReleaseSmall` optimization for minimal size
- Consider using UPX for additional compression

```bash
# Strip symbols
zig build -Doptimize=ReleaseFast
strip zig-out/bin/sse-proxy

# Use UPX compression
upx --best zig-out/bin/sse-proxy
```

## Troubleshooting

### Common Build Issues

1. **Missing dependencies**:
   ```bash
   # Error: unable to find library 'nng'
   # Solution: Install libnng-dev package
   ```

2. **Linker errors**:
   ```bash
   # Error: undefined reference to nng_* functions
   # Solution: Ensure NNG is properly linked in build.zig
   ```

3. **Cross-compilation issues**:
   ```bash
   # Error: missing system libraries for target
   # Solution: Use appropriate sysroot or static linking
   ```

### Build Diagnostics

```bash
# Show build configuration
zig build --help

# Show available build options
zig build -Dhelp

# Show system information
zig env
```

## Extending the Build System

### Custom Build Steps

```zig
// Add custom post-build step
const post_build = b.addSystemCommand(&.{"scripts/post-build.sh"});
post_build.step.dependOn(&exe.step);
b.getInstallStep().dependOn(&post_build.step);
```

### Multiple Executables

```zig
// Main proxy
const proxy_exe = b.addExecutable(.{
    .name = "sse-proxy",
    .root_source_file = .{ .path = "src/main.zig" },
    .target = target,
    .optimize = optimize,
});

// CLI tool
const cli_exe = b.addExecutable(.{
    .name = "sse-cli",
    .root_source_file = .{ .path = "src/cli.zig" },
    .target = target,
    .optimize = optimize,
});
```