#!/bin/sh
# The part of try-live.sh that presses the keys: runs the developer tool that
# stands in for the app, first for its guard and then for real.
#
#   scripts/play-touches.sh TOOL TOUCHES
set -eu
tool=$1 touches=$2
log=$(mktemp -d)

# Through `open`, so that macOS asks for the permission of the app and not for
# that of the terminal.
run() {
  open -n -W --stdout "$log/$1" --stderr "$log/$1" "$tool" --args "$1" "$touches"
  echo "== $1"
  cat "$log/$1"
  grep -q '^RESULT: passed$' "$log/$1"
}

run guard || { echo "NOT RUN: the guard did not hold. No other part was tried." >&2; exit 1; }
run live-with-clipboard
