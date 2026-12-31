#!/bin/sh
# Tests stand-in.sh with made-up apps in a folder of its own.
set -eu
script="$(cd "$(dirname "$0")" && pwd)/stand-in.sh"
room=$(mktemp -d)
trap 'rm -rf "$room"' EXIT
cd "$room"

installed="$room/Applications/Some.app"
mkdir -p "$installed" App.app Tool.app
echo old > "$installed/who"
echo new > App.app/who
echo tool > Tool.app/who

expect() {
  who=$(cat "$installed/who" 2>&1) || true
  [ "$who" = "$1" ] || { echo "FAILED: $2: found '$who' instead of '$1'" >&2; exit 1; }
}

# A copy that breaks off, first for the app, then for the tool.
mkdir full
for breaks in App.app Tool.app; do
  cat > full/ditto <<END
#!/bin/sh
[ "\$1" != $breaks ] || { mkdir -p "\$2"; exit 1; }
exec /usr/bin/ditto "\$@"
END
  chmod +x full/ditto
  ! PATH="$room/full:$PATH" "$script" in "$installed" App.app Tool.app 2> /dev/null ||
    { echo "FAILED: a full disk went unnoticed" >&2; exit 1; }
  "$script" out "$installed"
  expect old "a full disk"
done

"$script" in "$installed" App.app Tool.app
expect tool "the tool stands in"
# Even if no more copy can be made by now.
echo 'exit 1' > full/ditto
PATH="$room/full:$PATH" "$script" out "$installed"
expect new "the app is back"
[ "$(ls Applications)" = Some.app ] || { echo "FAILED: something is left over" >&2; exit 1; }

rm -r "$installed"
"$script" in "$installed" App.app Tool.app
"$script" out "$installed"
expect new "nothing was installed before"
echo "stand-in.sh works"
