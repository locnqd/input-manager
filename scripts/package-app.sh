#!/bin/sh
# Builds "Input Manager.app" into dist/ and signs it.
#
#   scripts/package-app.sh
#   SIGNING_IDENTITY="NAME OR HASH" scripts/package-app.sh
#
# With --unattended-run, the bundle holds the developer tool of that name in
# place of the app: see docs/dev/how-to/run-unattended.md.
set -eu
cd "$(dirname "$0")/.."

product=InputManager
folder=dist
case "${1:-}" in
  "") ;;
  --unattended-run) product=unattended-run folder=dist/unattended-run ;;
  *) echo "usage: scripts/package-app.sh [--unattended-run]" >&2 && exit 1 ;;
esac
app="$folder/Input Manager.app"
version=$(sed -n 's/^version = "\(.*\)"$/\1/p' core/Cargo.toml)

# macOS rounds the corners itself, and puts a drawing with round corners of its
# own on a grey tile. With files for 16x16 and 32x32 without "@2x", it leaves the
# small sizes square, so those two are missing (macOS 27.3).
make_icon() {
  sizes=$(mktemp -d)
  mkdir "$sizes/AppIcon.iconset"
  draw_icon AppIcon-small 32 16x16@2x
  draw_icon AppIcon 64 32x32@2x
  for size in 128 256 512; do
    draw_icon AppIcon "$size" "${size}x${size}"
    draw_icon AppIcon $((size * 2)) "${size}x${size}@2x"
  done
  iconutil --convert icns --output "$1" "$sizes/AppIcon.iconset"
  rm -r "$sizes"
}

draw_icon() {
  sips --setProperty format png --resampleHeightWidth "$2" "$2" "mac/Resources/$1.svg" \
    --out "$sizes/AppIcon.iconset/icon_$3.png" > /dev/null
}

# Whatever fails below leaves no app: an older or an unfinished one would look
# like the new one.
trap 'rm -rf "$app"' EXIT
rm -rf "$app"

if ! command -v cargo > /dev/null; then
  echo "cargo is missing. Install Rust from https://rustup.rs, then open a new terminal." >&2
  echo "Is it installed already? Then run: . \"\$HOME/.cargo/env\"" >&2
  exit 1
fi

cargo build --release --manifest-path core/Cargo.toml
swift build --package-path mac --configuration release --product "$product"
binary="$(swift build --package-path mac --configuration release --show-bin-path)/$product"

mkdir -p "$app/Contents/MacOS"
cp "$binary" "$app/Contents/MacOS/InputManager"
mkdir "$app/Contents/Resources"
make_icon "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.github.locnqd.input-manager</string>
  <key>CFBundleName</key><string>Input Manager</string>
  <key>CFBundleExecutable</key><string>InputManager</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
</dict>
</plist>
END
plutil -lint -s "$app/Contents/Info.plist"

if [ -z "${SIGNING_IDENTITY:-}" ]; then
  echo "SIGNING_IDENTITY is not set, so the app is signed ad hoc."
  echo "macOS then takes every build for another app: grant the permission again each time."
fi
codesign --force --options runtime --timestamp=none --sign "${SIGNING_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
case "$(codesign --display --verbose "$app" 2>&1)" in
  *flags=*runtime*) ;;
  *) echo "The app is not signed with the hardened runtime." >&2 && exit 1 ;;
esac
trap - EXIT
echo "Built $app"
