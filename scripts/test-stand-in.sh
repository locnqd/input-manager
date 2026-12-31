#!/bin/sh
# Tests stand-in.sh with made-up apps in a folder of its own.
set -eu
script="$(cd "$(dirname "$0")" && pwd)/stand-in.sh"
room=$(mktemp -d)
trap 'rm -rf "$room"' EXIT
cd "$room"

installed="$room/Applications/Some.app"
mkdir -p Applications App.app Tool.app bin
echo new > App.app/who
echo tool > Tool.app/who
echo more | tee App.app/more > Tool.app/more

fail() { echo "FAILED: $1" >&2; exit 1; }
# What is installed, and that nothing else is left beside it.
expect() {
  who=$(cat "$installed/who" 2>&1) || true
  [ "$who" = "$1" ] || fail "$2: found '$who' instead of '$1'"
  [ "$(ls -A Applications)" = Some.app ] || fail "$2: something is left over"
}
install_old() {
  rm -rf "$installed" kept
  mkdir "$installed"
  echo old > "$installed/who"
  echo more > "$installed/more"
}
stand_in() { "$script" "$installed" App.app Tool.app kept "$@"; }
with_broken_ditto() { (PATH="$room/bin:$PATH" && export PATH && stand_in "$@"); }
# In place of ditto: $1 is the app whose copy goes wrong, $2 what happens after
# half of it.
broken_ditto() {
  cat > bin/ditto <<END
#!/bin/sh
[ "\$1" = "$1" ] || exec /usr/bin/ditto "\$@"
mkdir "\$2" && cp "\$1/who" "\$2/who"
$2
END
  chmod +x bin/ditto
}

# On a full disk, the real one prints an error and exits with 0.
for breaks in App.app Tool.app "$installed"; do
  for how in "exit 0" "exit 1" 'kill -INT $PPID' 'kill -TERM $PPID'; do
    install_old
    broken_ditto "$breaks" "$how"
    ! with_broken_ditto touch ran 2> /dev/null ||
      fail "a bad copy of $breaks went unnoticed ($how)"
    [ ! -e ran ] || fail "the command ran after a bad copy of $breaks ($how)"
    expect old "a bad copy of $breaks ($how)"
    [ -z "$(ls -A kept 2> /dev/null)" ] || fail "a bad copy of $breaks was kept ($how)"
  done
done

install_old
stand_in cp "$installed/who" seen > /dev/null
[ "$(cat seen)" = tool ] || fail "the tool did not stand in"
expect new "the app is back"
[ "$(cat kept/*/Some.app/who)" = old ] || fail "the app from before was not kept"

install_old
status=0
stand_in sh -c "exit 7" > /dev/null || status=$?
[ "$status" = 7 ] || fail "the command ended with 7, the script with $status"
expect new "the command failed"

# The second one starts while the first one runs, and must not disturb it.
install_old
status=0
stand_in "$script" "$installed" App.app Tool.app kept touch ran > /dev/null 2>&1 || status=$?
[ "$status" = 1 ] && [ ! -e ran ] || fail "two runs at once"
expect new "two runs at once"

# Killed, it cannot put anything right. The next one does.
install_old
stand_in sh -c 'kill -KILL $PPID' > /dev/null 2>&1 || true
[ "$(cat "$installed/who")" = tool ] || fail "nothing was left to put right"
broken_ditto Tool.app "exit 1"
! with_broken_ditto true 2> /dev/null || fail "a bad copy went unnoticed"
expect new "after a run that was killed"
stand_in sh -c 'kill -KILL $PPID' > /dev/null 2>&1 || true
stand_in true > /dev/null || fail "after a run that was killed no other one works"
expect new "a whole run after one that was killed"

# Within the same second, too, each run keeps its own copy.
install_old
for run in 1 2 3; do stand_in true > /dev/null || fail "run $run right after another one"; done
[ "$(cat kept/*/Some.app/who | sort | tr '\n' ' ')" = "new new old " ] || fail "a kept copy is gone"

rm -r "$installed"
stand_in true
expect new "nothing was installed before"

rm -r "$installed"
ln -s nowhere "$installed"
stand_in true
expect new "a link that leads nowhere was installed before"
echo "stand-in.sh works"
