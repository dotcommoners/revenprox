# Use Zig's official image as base
FROM ghcr.io/ziglang/zig:0.15.1 AS builder

# Set working directory
WORKDIR /app

# Copy source code
COPY . .

# Build the application
RUN zig build -Doptimize=ReleaseSafe

# Use a minimal base image for runtime
FROM alpine:latest

# Install required runtime dependencies
RUN apk add --no-cache libc6-compat

# Create a non-root user
RUN adduser -D sseproxy

# Set working directory
WORKDIR /app

# Copy the built binary from the builder stage
COPY --from=builder /app/zig-out/bin/sse-proxy ./sse-proxy

# Copy configuration
COPY --from=builder /app/config/proxy.toml ./config/proxy.toml

# Change ownership to non-root user
RUN chown -R sseproxy:sseproxy /app

# Switch to non-root user
USER sseproxy

# Expose the default HTTP port
EXPOSE 8080

# Expose the default NNG port
EXPOSE 5555

# Set the entrypoint
ENTRYPOINT ["./sse-proxy"]
