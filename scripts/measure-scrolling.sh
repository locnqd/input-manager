#!/bin/sh
# Measures how long scroll events are in the gate, with the build that ships.
# Uses made-up events only: the scrolling of this Mac is not touched.
set -eu
cd "$(dirname "$0")/.."
cargo build --quiet --release --manifest-path core/Cargo.toml
swift run --quiet --package-path mac --configuration release measure-scrolling
