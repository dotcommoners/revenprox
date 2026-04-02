#!/bin/bash

# SSE Proxy Installation Script

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Default install prefix
PREFIX="${PREFIX:-/usr/local}"
CONFIG_DIR="${CONFIG_DIR:-/etc/sse-proxy}"

echo "SSE Proxy Installation Script"
echo "=============================="

# Detect OS
detect_os() {
    if [[ "$OSTYPE" == "linux-gnu"* ]]; then
        if command -v apt-get &> /dev/null; then
            OS="debian"
        elif command -v dnf &> /dev/null; then
            OS="fedora"
        elif command -v pacman &> /dev/null; then
            OS="arch"
        elif command -v apk &> /dev/null; then
            OS="alpine"
        else
            OS="linux"
        fi
    elif [[ "$OSTYPE" == "darwin"* ]]; then
        OS="macos"
    else
        echo -e "${RED}Unsupported OS: $OSTYPE${NC}"
        exit 1
    fi
    echo -e "${GREEN}Detected OS: $OS${NC}"
}

# Check if running as root for system install
check_permissions() {
    if [[ "$PREFIX" == "/usr/local" || "$PREFIX" == "/usr" ]] && [[ $EUID -ne 0 ]]; then
        echo -e "${YELLOW}Warning: Installing to $PREFIX requires root privileges.${NC}"
        echo "You can either:"
        echo "  1. Run with sudo: sudo ./install.sh"
        echo "  2. Install to a local directory: PREFIX=\$HOME/.local ./install.sh"
        exit 1
    fi
}

# Install Zig if not present
install_zig() {
    if command -v zig &> /dev/null; then
        ZIG_VERSION=$(zig version)
        echo -e "${GREEN}Zig is already installed: $ZIG_VERSION${NC}"
        return 0
    fi

    echo -e "${YELLOW}Zig not found. Installing...${NC}"

    case $OS in
        debian)
            echo "Installing Zig via snap or manual download..."
            if command -v snap &> /dev/null; then
                sudo snap install zig --classic --beta
            else
                echo -e "${RED}Please install Zig manually from https://ziglang.org/download/${NC}"
                exit 1
            fi
            ;;
        fedora)
            sudo dnf install -y zig || {
                echo -e "${RED}Please install Zig manually from https://ziglang.org/download/${NC}"
                exit 1
            }
            ;;
        arch)
            sudo pacman -S --noconfirm zig
            ;;
        alpine)
            sudo apk add zig
            ;;
        macos)
            if command -v brew &> /dev/null; then
                brew install zig
            else
                echo -e "${RED}Please install Homebrew first or install Zig manually${NC}"
                exit 1
            fi
            ;;
        *)
            echo -e "${RED}Please install Zig manually from https://ziglang.org/download/${NC}"
            exit 1
            ;;
    esac
}

# Install NNG library if not present
install_nng() {
    if ldconfig -p 2>/dev/null | grep -q libnng || pkg-config --exists nng 2>/dev/null; then
        echo -e "${GREEN}NNG library is already installed${NC}"
        return 0
    fi

    echo -e "${YELLOW}NNG library not found. Installing...${NC}"

    case $OS in
        debian)
            sudo apt-get update
            sudo apt-get install -y libnng-dev || install_nng_from_source
            ;;
        fedora)
            sudo dnf install -y nng-devel || install_nng_from_source
            ;;
        arch)
            sudo pacman -S --noconfirm nng
            ;;
        alpine)
            sudo apk add nng-dev
            ;;
        macos)
            if command -v brew &> /dev/null; then
                brew install nng
            else
                install_nng_from_source
            fi
            ;;
        *)
            install_nng_from_source
            ;;
    esac
}

# Build NNG from source as fallback
install_nng_from_source() {
    echo "Installing NNG from source..."

    # Check for cmake
    if ! command -v cmake &> /dev/null; then
        echo -e "${RED}CMake is required to build NNG. Please install cmake first.${NC}"
        exit 1
    fi

    TEMP_DIR=$(mktemp -d)
    cd "$TEMP_DIR"

    git clone https://github.com/nanomsg/nng.git
    cd nng
    mkdir build && cd build
    cmake -DCMAKE_INSTALL_PREFIX="$PREFIX" ..
    make -j$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)
    sudo make install
    sudo ldconfig 2>/dev/null || true

    cd /
    rm -rf "$TEMP_DIR"

    echo -e "${GREEN}NNG installed from source${NC}"
}

# Build the project
build_project() {
    echo "Building SSE Proxy..."

    # Get script directory
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    cd "$SCRIPT_DIR"

    zig build -Doptimize=ReleaseSafe

    if [[ ! -f "zig-out/bin/sse-proxy" ]]; then
        echo -e "${RED}Build failed: binary not found${NC}"
        exit 1
    fi

    echo -e "${GREEN}Build successful${NC}"
}

# Install the binary and config
install_files() {
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    cd "$SCRIPT_DIR"

    echo "Installing binary to $PREFIX/bin..."
    mkdir -p "$PREFIX/bin"
    cp zig-out/bin/sse-proxy "$PREFIX/bin/"
    chmod +x "$PREFIX/bin/sse-proxy"

    echo "Installing configuration to $CONFIG_DIR..."
    mkdir -p "$CONFIG_DIR"
    if [[ -f "config/proxy.toml" ]]; then
        cp config/proxy.toml "$CONFIG_DIR/"
    fi
    if [[ -f "config/proxy.yaml" ]]; then
        cp config/proxy.yaml "$CONFIG_DIR/"
    fi

    echo -e "${GREEN}Installation complete!${NC}"
    echo ""
    echo "Binary installed to: $PREFIX/bin/sse-proxy"
    echo "Configuration installed to: $CONFIG_DIR/"
    echo ""
    echo "To run: sse-proxy --config $CONFIG_DIR/proxy.toml"
}

# Show usage
usage() {
    echo "Usage: ./install.sh [OPTIONS]"
    echo ""
    echo "Options:"
    echo "  --deps-only    Only install dependencies (Zig, NNG)"
    echo "  --build-only   Only build the project (skip dependency check)"
    echo "  --no-install   Build but don't install to system"
    echo "  --help         Show this help message"
    echo ""
    echo "Environment variables:"
    echo "  PREFIX         Installation prefix (default: /usr/local)"
    echo "  CONFIG_DIR     Configuration directory (default: /etc/sse-proxy)"
    echo ""
    echo "Examples:"
    echo "  sudo ./install.sh                    # Full install to /usr/local"
    echo "  PREFIX=\$HOME/.local ./install.sh    # Install to ~/.local"
    echo "  ./install.sh --deps-only             # Only install dependencies"
}

# Main
main() {
    DEPS_ONLY=false
    BUILD_ONLY=false
    NO_INSTALL=false

    while [[ $# -gt 0 ]]; do
        case $1 in
            --deps-only)
                DEPS_ONLY=true
                shift
                ;;
            --build-only)
                BUILD_ONLY=true
                shift
                ;;
            --no-install)
                NO_INSTALL=true
                shift
                ;;
            --help|-h)
                usage
                exit 0
                ;;
            *)
                echo -e "${RED}Unknown option: $1${NC}"
                usage
                exit 1
                ;;
        esac
    done

    detect_os

    if [[ "$BUILD_ONLY" == false ]]; then
        install_zig
        install_nng
    fi

    if [[ "$DEPS_ONLY" == true ]]; then
        echo -e "${GREEN}Dependencies installed successfully${NC}"
        exit 0
    fi

    build_project

    if [[ "$NO_INSTALL" == true ]]; then
        echo -e "${GREEN}Build complete. Binary at: zig-out/bin/sse-proxy${NC}"
        exit 0
    fi

    check_permissions
    install_files
}

main "$@"
