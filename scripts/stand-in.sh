#!/bin/sh
# Lets a developer tool stand in for an installed app, and gives the place back.
#
#   scripts/stand-in.sh in  INSTALLED APP TOOL
#   scripts/stand-in.sh out INSTALLED
#
# Both copies are made beside the installed app before anything is replaced. If
# one fails, such as on a full disk, the installed app stays as it is. From then
# on things are only renamed, which needs no room.
set -eu
installed=$2
beside="$installed.stand-in"

case "$1" in
  in)
    rm -rf "$beside"
    mkdir -p "$beside"
    if ! ditto "$3" "$beside/app" || ! ditto "$4" "$beside/tool"; then
      rm -rf "$beside"
      echo "Nothing was replaced: the copy failed." >&2
      exit 1
    fi
    if [ -e "$installed" ]; then mv "$installed" "$beside/before"; fi
    mv "$beside/tool" "$installed"
    ;;
  out)
    [ -e "$beside/app" ] || exit 0
    if [ -e "$installed" ]; then mv "$installed" "$beside/tool"; fi
    mv "$beside/app" "$installed"
    rm -rf "$beside"
    ;;
esac
