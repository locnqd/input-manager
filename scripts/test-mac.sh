#!/bin/sh
# Builds the Rust core, then builds and tests the Swift side with it.
# Swift packages cannot run Cargo themselves, so the order matters.
set -eu
cd "$(dirname "$0")/.."
cargo build --release --manifest-path core/Cargo.toml
swift test --package-path mac "$@"
