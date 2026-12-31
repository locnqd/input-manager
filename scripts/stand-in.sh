#!/bin/sh
# Lets a developer tool stand in for an installed app while a command runs, and
# gives the place back. Afterwards APP is installed.
#
#   scripts/stand-in.sh INSTALLED APP TOOL KEEP COMMAND [ARGUMENT...]
#
# What was installed before is copied into a new folder in KEEP.
#
# All copies are made and compared before anything is replaced. `ditto` says
# that all is well even if the disk was full. From then on things are only
# renamed, which needs no room. If a copy fails or somebody stops the script
# before that, the installed app stays as it is.
set -eu
installed=$1 app=$2 tool=$3 keep=$4
shift 4
beside="$installed.stand-in"
name=$(basename "$installed")
kept=

refuse() { echo "Nothing was replaced: $1" >&2; exit 1; }

# Under its real name, a copy is always complete.
copy() {
  rm -rf "$2.part"
  ditto "$1" "$2.part" || return 1
  diff -r --no-dereference "$1/" "$2.part/" > /dev/null 2>&1 || return 1
  mv "$2.part" "$2"
}

# Right at every moment, also after a run that was killed. The tool is copied
# first, so an app beside the place without a tool means that the tool is in it.
give_back() {
  trap '' INT TERM HUP
  if [ -d "$beside/app" ] && [ ! -d "$beside/tool" ]; then
    if [ -d "$installed" ]; then mv "$installed" "$beside/used"; fi
    mv "$beside/app" "$installed"
  elif there "$beside/before" && ! there "$installed"; then
    mv "$beside/before" "$installed"
  fi
  # The app goes first: alone, it would count as the one to install.
  rm -rf "$beside/app"
  rm -rf "$beside"
  if [ -n "$kept" ] && [ ! -d "$kept/$name" ]; then rm -rf "$kept"; fi
}

# Also true for a link that leads nowhere.
there() { [ -e "$1" ] || [ -L "$1" ]; }

# One run at a time. The lock is gone when the last process that holds it is.
mkdir -p "$(dirname "$installed")"
exec 9< "$(dirname "$installed")"
lockf -s -t 0 9 || refuse "another run is going on."
give_back

trap give_back EXIT
trap 'exit 130' INT TERM HUP
mkdir "$beside"
copy "$tool" "$beside/tool" && copy "$app" "$beside/app" || refuse "the copy failed."
if [ -e "$installed" ]; then
  mkdir -p "$keep"
  kept=$(mktemp -d "$keep/$(date +%Y-%m-%d_%H%M%S).XXXX")
  copy "$installed" "$kept/$name" || refuse "the copy of the installed app failed."
  echo "The app that was there is kept in $kept"
fi
if there "$installed"; then mv "$installed" "$beside/before"; fi
mv "$beside/tool" "$installed"

"$@"
