#!/bin/bash

# SSE Proxy Build Script

set -e

echo "Building SSE Proxy System..."

# Check if Zig is installed
if ! command -v zig &> /dev/null
then
    echo "Error: Zig is not installed. Please install Zig 0.15.1 or later."
    exit 1
fi

# Get Zig version
ZIG_VERSION=$(zig version)
echo "Using Zig version: $ZIG_VERSION"

# Build the project
echo "Building project..."
zig build

# Run tests
echo "Running tests..."
zig build test

# Check if Docker is available
if command -v docker &> /dev/null
then
    echo "Building Docker image..."
    docker build -t sse-proxy:latest .
    echo "Docker image built successfully."
else
    echo "Docker not found. Skipping Docker image build."
fi

echo "Build completed successfully!"
echo "Binary location: zig-out/bin/sse-proxy"
echo "To run: zig build run"
echo "To test: zig build test"