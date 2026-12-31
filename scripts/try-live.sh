#!/bin/sh
# Tries the app for real, in one empty TextEdit window: made-up touches press
# keys, or made-up scroll events go through the gate for scrolling. Each takes
# about a minute. Hands off meanwhile.
#
#   SIGNING_IDENTITY="NAME OR HASH" scripts/try-live.sh [keys|scrolling]
#
# docs/dev/how-to/run-unattended.md says what you need and what it does.
set -eu
cd "$(dirname "$0")/.."

what=${1:-keys}
case "$what" in
  keys | scrolling) ;;
  *) echo "usage: scripts/try-live.sh [keys|scrolling]" >&2; exit 1 ;;
esac
: "${SIGNING_IDENTITY:?set it to the identity that the permission was granted to}"
installed="$HOME/Applications/Input Manager.app"
touches="$PWD/mac/Developer/UnattendedRun/touches.jsonl"
log=$(mktemp -d)

stop() { echo "NOT RUN: $1" >&2; exit 1; }
nothing_runs() {
  ! pgrep -xq TextEdit || stop "TextEdit is open. Close it first."
  ! pgrep -xq InputManager || stop "Input Manager is running. Quit it first."
  # It would answer the same gestures, and share the clipboard.
  ! pgrep -xq MacGesture || stop "MacGesture is running. Quit it first."
}
nothing_runs

scripts/package-app.sh
scripts/package-app.sh --unattended-run
nothing_runs

# The permission belongs to the app in this place. The tool takes the place for
# the run, and the real app always gets it back.
if [ -e "$installed" ]; then
  mkdir -p dist/before
  kept="dist/before/$(date +%Y-%m-%d_%H%M%S)"
  mkdir "$kept"
  ditto "$installed" "$kept/Input Manager.app"
  echo "The app that was there is kept in $kept"
fi
mkdir -p "$HOME/Applications"
clean_up() {
  scripts/stand-in.sh out "$installed"
  rm -rf dist/unattended-run
}
trap clean_up EXIT
trap 'exit 130' INT TERM HUP
scripts/stand-in.sh in "$installed" "dist/Input Manager.app" \
  "dist/unattended-run/Input Manager.app"

# Through `open`, so that macOS asks for the permission of the app and not for
# that of the terminal.
run() {
  open -n -W --stdout "$log/$1" --stderr "$log/$1" "$installed" --args "$@"
  echo "== $1"
  cat "$log/$1"
  grep -q '^RESULT: passed$' "$log/$1"
}

guard_failed="the guard did not hold. No other part was tried."
if [ "$what" = keys ]; then
  run guard "$touches" || stop "$guard_failed"
  run live-with-clipboard "$touches" || exit 1
else
  run guard-scrolling || stop "$guard_failed"
  run live-scrolling || exit 1
fi
