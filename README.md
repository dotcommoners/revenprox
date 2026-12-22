# RevenProx

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Zig](https://img.shields.io/badge/Zig-0.15.1+-orange.svg)](https://ziglang.org/)
[![Build Status](https://img.shields.io/badge/build-passing-brightgreen.svg)]()
[![Docker](https://img.shields.io/badge/docker-ready-2496ED.svg?logo=docker)](Dockerfile)
[![Website](https://img.shields.io/badge/website-revenprox-f7a41d.svg)](https://docs.dotcommoners.com/revenprox/)
[![Documentation](https://img.shields.io/badge/docs-online-brightgreen.svg)](https://docs.dotcommoners.com/revenprox/)

**A high-performance, horizontally scalable Server-Sent Events (SSE) proxy built in Zig for real-time event streaming at scale.**

> Website: **[docs.dotcommoners.com/revenprox](https://docs.dotcommoners.com/revenprox/)** · Part of **[dotcommoners](https://www.dotcommoners.com)** — open-source infrastructure for the commons.

RevenProx delivers SSE connections to millions of concurrent clients with JWT authentication, distributed state synchronization via NNG mesh topology, and topic-based message routing.

## Features

- **Massive Scale** - Designed for 10M+ concurrent connections across 100+ proxy instances
- **Brokerless Architecture** - No central message broker; fully distributed using NNG mesh
- **Topic-Based Routing** - UUID-based topics for efficient, targeted event delivery
- **JWT Authentication** - Secure webhook-based token verification with caching and circuit breaker
- **Built in Zig** - Maximum performance with minimal memory footprint
- **Production Ready** - Rate limiting, connection pooling, graceful shutdown, observability

## Quick Start

### Prerequisites

- Linux (kernel 4.x+)
- Zig 0.15.1+
- NNG library (libnng-dev)

### Installation

```bash
# Clone the repository
git clone https://github.com/dotcommoners/revenprox.git
cd revenprox

# Install dependencies and build
./install.sh

# Or build manually
zig build -Doptimize=ReleaseSafe
```

### Run the Proxy

```bash
# Start with default configuration
./zig-out/bin/sse-proxy --config config/proxy.toml
```

### Connect a Client

```bash
# Subscribe to events on a topic
curl -N "http://localhost:8080/events/my-topic" \
  -H "Authorization: Bearer <jwt-token>"
```

## Architecture

```
┌─────────────────┐    ┌─────────────────┐    ┌─────────────────┐
│   HTTP Server   │    │ Connection Pool │    │  JWT Verifier   │
│   (SSE Endpoint)│    │   Management    │    │   (Webhook)     │
└─────────┬───────┘    └─────────┬───────┘    └─────────┬───────┘
          │                      │                      │
          └──────────────────────┼──────────────────────┘
                                 │
                    ┌────────────┴────────────┐
                    │   Distributed State     │
                    │ (Bloom + Merkle + Vector)│
                    └────────────┬────────────┘
                                 │
                    ┌────────────┴────────────┐
                    │    NNG Topic Router     │
                    │   (PUB/SUB with topics) │
                    └─────────────────────────┘
```

## Documentation

RevenProx has two documentation sets for different audiences:

| Documentation | Location | Audience | Description |
|---------------|----------|----------|-------------|
| **User Guide** | [`documentation/`](documentation/) | Operators & Developers | Installation, configuration, API reference, deployment guides |
| **Technical Specs** | [`docs/`](docs/) | Contributors | Internal architecture, protocols, component specifications |

### User Guide

The user-facing documentation covers everything needed to deploy and operate RevenProx:

- [Installation](documentation/docs/getting-started/installation.md)
- [Quick Start](documentation/docs/getting-started/quickstart.md)
- [Configuration](documentation/docs/configuration/overview.md)
- [API Reference](documentation/docs/api/sse-endpoints.md)
- [Deployment](documentation/docs/operations/deployment.md)
- [Monitoring](documentation/docs/operations/monitoring.md)

To serve the documentation locally:

```bash
cd documentation && mkdocs serve
```

### Technical Specifications

The internal documentation provides deep technical details for contributors:

- [Component Specifications](docs/components/) - HTTP server, connection pool, JWT verifier, etc.
- [Protocol Specifications](docs/protocols/) - SSE, NNG mesh, gossip protocols
- [Deployment Specifications](docs/deployment/) - Container, Kubernetes, monitoring

## Configuration

RevenProx uses TOML configuration:

```toml
proxy_id = "proxy-1"
log_level = "info"

[http]
bind_address = "0.0.0.0:8080"
max_connections = 10000

[jwt_verifier]
webhook_url = "http://auth-server/verify"
require_authentication = true

[limits]
max_memory_mb = 1024
```

See [Configuration Overview](documentation/docs/configuration/overview.md) for all options.

## Docker

```bash
# Build the image
docker build -t revenprox:latest .

# Run with Docker Compose
docker-compose up
```

## Development Status

RevenProx is under active development. Core infrastructure is implemented and functional. See the [documentation](documentation/) for current capabilities and roadmap.

## Contributing

Contributions are welcome. Please review the [technical specifications](docs/) before submitting changes.

### Releasing

1. Add a `## [X.Y.Z] - YYYY-MM-DD` section to [CHANGELOG.md](CHANGELOG.md), moving the entries from `[Unreleased]`.
2. Tag the commit `vX.Y.Z` and push the tag (`git tag vX.Y.Z && git push origin vX.Y.Z`).
3. The release workflow creates the GitHub Release with that changelog section as its notes. It fails if the section is missing.

## About dotcommoners

RevenProx is built by **[dotcommoners](https://www.dotcommoners.com)** — open-source, self-hostable infrastructure for the commons. Explore the rest of the stack:

- **[Machineuse](https://github.com/dotcommoners/machineuse)** — distributed container management for browser automation at scale.
- **[All projects &amp; docs](https://www.dotcommoners.com)** · **[Documentation](https://docs.dotcommoners.com/revenprox/)**

Questions or ideas? Reach us at **contact@dotcommoners.com**.

## License

MIT License — see [LICENSE](LICENSE) for details.

---

<p align="center">
  <a href="https://docs.dotcommoners.com/revenprox/">Website</a> •
  <a href="https://docs.dotcommoners.com/revenprox/">Documentation</a> •
  <a href="https://github.com/dotcommoners/revenprox">GitHub</a> •
  <a href="https://github.com/dotcommoners/revenprox/issues">Issues</a> •
  <a href="https://www.dotcommoners.com">dotcommoners</a>
</p>
