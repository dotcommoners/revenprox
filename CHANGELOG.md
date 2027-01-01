# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added

- Server-Sent Events proxy written in Zig (0.15.1+), with an HTTP server for SSE endpoints.
- JWT authentication through a webhook verifier, with caching.
- Topic-based routing over an NNG publish/subscribe mesh, with no central broker.
- Distributed subscription state shared between proxy instances.
- Connection pool with connection lifecycle management, plus a metrics collector.
- Configuration from YAML/TOML files (`config/`).
- Dockerfile, Docker Compose file and Kubernetes manifest (`deploy/kubernetes`).
- Documentation site (`documentation/`) and design notes (`docs/`).

### Fixed

- `sse-proxy --config PATH` now loads PATH instead of always reading `config/proxy.toml` (#10).

[Unreleased]: https://github.com/dotcommoners/revenprox/commits/main
