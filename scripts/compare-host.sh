#!/bin/sh
# Checks that touches sent through the Host lead to the same actions as in the
# core alone. No action is run. Build with scripts/test-mac.sh first.
#
#   scripts/compare-host.sh [RECORDING.jsonl [SETTINGS.json]]
set -eu
top="$(cd "$(dirname "$0")/.." && pwd)"
[ $# -gt 0 ] || set -- "$top/mac/Developer/UnattendedRun/touches.jsonl"
lists=$(mktemp -d)
trap 'rm -r "$lists"' EXIT

cargo run --quiet --release --manifest-path "$top/core/Cargo.toml" --example list-actions -- "$@" \
  > "$lists/core.txt"
swift run --quiet --package-path "$top/mac" list-actions-through-host "$@" > "$lists/host.txt"
test -s "$lists/core.txt"
diff "$lists/core.txt" "$lists/host.txt"
echo "The same $(wc -l < "$lists/core.txt" | tr -d ' ') lines"
