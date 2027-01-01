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

stop() { echo "NOT RUN: $1" >&2; exit 1; }
nothing_runs() {
  ! pgrep -xq TextEdit || stop "TextEdit is open. Close it first."
  ! pgrep -xq InputManager || stop "Input Manager is running. Quit it first."
  # It would answer the same gestures, and share the clipboard.
  ! pgrep -xq MacGesture || stop "MacGesture is running. Quit it first."
}
nothing_runs

# A second run would build into the same folder while this one copies from it.
exec 8< scripts
lockf -s -t 0 8 || stop "another run is going on."

scripts/package-app.sh
scripts/package-app.sh --unattended-run
nothing_runs

# The permission belongs to the app in this place. The tool takes the place for
# the run, and the real app always gets it back.
trap 'rm -rf dist/unattended-run' EXIT
trap 'exit 130' INT TERM HUP
stand_in() {
  scripts/stand-in.sh "$installed" "dist/Input Manager.app" \
    "dist/unattended-run/Input Manager.app" dist/before \
    scripts/guarded-run.sh "$installed" "$@"
}
if [ "$what" = keys ]; then
  stand_in guard live-with-clipboard "$touches"
else
  stand_in guard-scrolling live-scrolling
fi
