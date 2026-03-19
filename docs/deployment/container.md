# Container Image

## Overview

The SSE Proxy System provides a Docker container image for easy deployment and scaling. The image is designed to be lightweight while including all necessary dependencies.

## Dockerfile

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

## Multi-Stage Build

The Dockerfile uses a multi-stage build process:

### Builder Stage

1. Uses Alpine Linux as the base image
2. Installs Zig compiler and NNG development libraries
3. Copies source code into the container
4. Builds the application with release optimizations

### Runtime Stage

1. Uses a clean Alpine Linux base
2. Installs only runtime dependencies (NNG and CA certificates)
3. Copies the compiled binary from the builder stage
4. Exposes necessary ports
5. Sets the entrypoint

## Runtime Dependencies

### NNG Library

The NNG (Nano Message Next Generation) library is required for the mesh networking functionality. It provides:
- High-performance messaging
- Multiple transport options (TCP, IPC, etc.)
- Pub/sub pattern implementation

### CA Certificates

Required for:
- HTTPS connections to the JWT verification webhook
- Secure communication with other proxies (when TLS is enabled)

## Exposed Ports

- **8080**: HTTP/SSE endpoint for client connections
- **5555**: NNG mesh endpoint for inter-proxy communication
- **9090**: Metrics endpoint (Prometheus, etc.)

## Configuration

The container can be configured through environment variables:

```bash
# Required
PROXY_ID=550e8400-e29b-41d4-a716-446655440000
JWT_WEBHOOK_URL=https://auth.example.com/verify

# Optional (with defaults)
HTTP_BIND_ADDRESS=0.0.0.0:8080
NNG_LISTEN_ADDRESS=tcp://*:5555
NNG_PEERS=tcp://peer1:5555,tcp://peer2:5555
MAX_CONNECTIONS=1000000
LOG_LEVEL=info
METRICS_ENABLED=true
```

## Resource Requirements

### CPU

- **Minimum**: 2 cores for basic operation
- **Recommended**: 4+ cores for production workloads
- **Scaling**: Additional cores improve connection handling

### Memory

- **Minimum**: 2GB RAM
- **Recommended**: 8GB RAM for 1M connections
- **Per Connection**: ~8KB RAM (configured maximum)

### Disk

- **Minimum**: 100MB for container image
- **Logging**: Additional space for logs (configurable)

## Security Considerations

### Non-Root User

The container should run as a non-root user:

```dockerfile
RUN addgroup -g 1001 -S sseproxy && \
    adduser -u 1001 -S sseproxy -G sseproxy
USER sseproxy
```

### Read-Only Filesystem

Where possible, run with read-only filesystem:

```bash
docker run --read-only ...
```

### Network Security

- Use Docker networks to isolate proxy mesh traffic
- Implement network policies to restrict access
- Use TLS for inter-proxy communication in production

## Health Checks

Docker health checks should verify:

1. HTTP server is listening on port 8080
2. NNG mesh connections are established
3. JWT verification service is responsive
4. No critical errors in logs

Example health check:

```dockerfile
HEALTHCHECK --interval=30s --timeout=3s --start-period=5s --retries=3 \
  CMD wget --no-verbose --tries=1 --spider http://localhost:9090/health || exit 1
```

## Image Size Optimization

The multi-stage build keeps the final image small:
- Base Alpine image: ~5MB
- NNG library: ~1MB
- Compiled binary: ~5-10MB
- **Total**: ~15-20MB

## Versioning

Use semantic versioning for container tags:
- `latest`: Latest stable release
- `v1.0.0`: Specific version
- `v1.0`: Latest patch release in 1.0 series
- `develop`: Latest development build

## Building the Image

To build the container image locally:

```bash
docker build -t sse-proxy:latest .
```

To build a specific version:

```bash
docker build -t sse-proxy:v1.0.0 .
```