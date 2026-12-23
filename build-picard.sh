#!/bin/bash
# Builds Picard.app from the files in Sources, installs it in ~/Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")"

if ! xcode-select -p >/dev/null 2>&1; then
  echo "Apple's command line tools are needed. Finish the installer, then run this again."
  xcode-select --install
  exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/Picard.app"
DEST="$HOME/Applications/Picard.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$HOME/Applications"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Picard</string>
  <key>CFBundleDisplayName</key><string>Picard</string>
  <key>CFBundleIdentifier</key><string>local.picard.launcher</string>
  <key>CFBundleExecutable</key><string>Picard</string>
  <key>CFBundleIconFile</key><string>Picard</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

echo "Building..."
if ! xcrun swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos13.0" \
  -wmo Sources/*.swift Sources/*/*.swift -o "$APP/Contents/MacOS/Picard"; then
  echo
  echo "BUILD FAILED: Picard was not updated, so any older version is still in place."
  echo "Copy the lines above that say 'error:' to get them fixed."
  exit 1
fi

# The app draws its own icon: a cup and saucer.
ICONS="$WORK/Picard.iconset"
mkdir "$ICONS"
"$APP/Contents/MacOS/Picard" --make-icon "$WORK/icon.png"
for size in 16 32 128 256 512; do
  sips -z $size $size "$WORK/icon.png" --out "$ICONS/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$WORK/icon.png" --out "$ICONS/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONS" -o "$APP/Contents/Resources/Picard.icns"

codesign --force --sign - "$APP"

pkill -x Picard 2>/dev/null && sleep 1 || true
rm -rf "$DEST"
cp -R "$APP" "$DEST"
touch "$DEST" # helps Finder notice a new icon
open "$DEST"
echo "Done. Tap Command twice to open Picard."
