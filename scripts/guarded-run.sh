#!/bin/sh
# The part of try-live.sh that acts for real: runs the developer tool that stands
# in for the app, first for its guard and then for LIVE.
#
#   scripts/guarded-run.sh TOOL GUARD LIVE [ARGUMENT...]
set -eu
tool=$1 guard=$2 live=$3
shift 3
log=$(mktemp -d)

# Through `open`, so that macOS asks for the permission of the app and not for
# that of the terminal.
run() {
  open -n -W --stdout "$log/$1" --stderr "$log/$1" "$tool" --args "$@"
  echo "== $1"
  cat "$log/$1"
  grep -q '^RESULT: passed$' "$log/$1"
}

run "$guard" "$@" || {
  echo "NOT RUN: the guard did not hold. No other part was tried." >&2
  exit 1
}
run "$live" "$@"
