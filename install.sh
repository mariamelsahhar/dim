#!/bin/bash
# Builds dim (app + screen saver + background helper) and installs it for the current user.
set -euo pipefail
cd "$(dirname "$0")"

ARCH="$(uname -m)"
if [ "$(sw_vers -productVersion | cut -d. -f1)" -lt 15 ]; then
  echo "dim needs macOS 15 or newer."; exit 1
fi
TARGET="${ARCH}-apple-macos13.0"
LABEL="com.mariam.dim.helper"
APP_SUPPORT="$HOME/Library/Application Support"
SUPPORT="$APP_SUPPORT/dim"
AGENT="$HOME/Library/LaunchAgents/$LABEL.plist"
SAVER="dim saver.saver"

echo "==> Building screen saver"
rm -rf build
mkdir -p "build/$SAVER/Contents/MacOS"
cp Info.plist "build/$SAVER/Contents/Info.plist"
swiftc -O -target "$TARGET" -module-name DimSaver \
  -Xlinker -bundle \
  -framework ScreenSaver -framework AppKit \
  Sources/DimSaverView.swift Sources/ConfigSheet.swift \
  -o "build/$SAVER/Contents/MacOS/DimSaver"
codesign --force --sign - "build/$SAVER"

echo "==> Building background helper (Spotify + wallpaper)"
swiftc -O -target "$TARGET" -framework QuickLookThumbnailing Helper/NowPlayingHelper.swift -o build/dim-helper
codesign --force --sign - --identifier "$LABEL" build/dim-helper

echo "==> Building dim app"
mkdir -p build/dim.app/Contents/MacOS build/dim.app/Contents/Resources
cp App/Info.plist build/dim.app/Contents/Info.plist
swiftc -O -parse-as-library -target "${ARCH}-apple-macos15.0" -module-name Dim \
  App/*.swift -o build/dim.app/Contents/MacOS/dim

echo "==> Making app icon"
if swiftc -O Tools/MakeIcon.swift -o build/make-icon && build/make-icon build/icon_1024.png; then
  ICONSET=build/AppIcon.iconset
  mkdir -p "$ICONSET"
  for sz in 16 32 128 256 512; do
    sips -z $sz $sz build/icon_1024.png --out "$ICONSET/icon_${sz}x${sz}.png" >/dev/null
    sips -z $((sz*2)) $((sz*2)) build/icon_1024.png --out "$ICONSET/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o build/dim.app/Contents/Resources/AppIcon.icns || echo "(icon skipped)"
else
  echo "(icon skipped)"
fi
codesign --force --sign - build/dim.app

echo "==> Removing the old PomoFlow / PomoSaver install (if any)"
pkill -x PomoFlow 2>/dev/null || true
launchctl bootout "gui/$(id -u)/com.mariam.pomosaver.nowplaying" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/com.mariam.pomosaver.nowplaying.plist"
rm -rf "$HOME/Applications/PomoFlow.app" "$HOME/Library/Screen Savers/PomoSaver.saver" "$APP_SUPPORT/PomoSaver"
# Keep your history, photo and settings from the old name.
if [ -d "$APP_SUPPORT/PomoFlow" ] && [ ! -d "$SUPPORT" ]; then
  mv "$APP_SUPPORT/PomoFlow" "$SUPPORT"
fi
if defaults read com.mariam.PomoFlow >/dev/null 2>&1 && ! defaults read com.mariam.dim >/dev/null 2>&1; then
  defaults export com.mariam.PomoFlow - | defaults import com.mariam.dim -
fi

echo "==> Installing"
pkill -x dim 2>/dev/null || true
mkdir -p "$HOME/Applications" "$HOME/Library/Screen Savers" "$SUPPORT" "$HOME/Library/LaunchAgents"
rm -rf "$HOME/Applications/dim.app"
cp -R build/dim.app "$HOME/Applications/"
rm -rf "$HOME/Library/Screen Savers/$SAVER"
cp -R "build/$SAVER" "$HOME/Library/Screen Savers/"
cp build/dim-helper "$SUPPORT/dim-helper"

cat > "$AGENT" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$LABEL</string>
    <key>ProgramArguments</key>
    <array><string>$SUPPORT/dim-helper</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>ProcessType</key><string>Background</string>
</dict>
</plist>
EOF

launchctl bootout "gui/$(id -u)/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$(id -u)" "$AGENT"

# Make the screen saver host reload the new version.
killall legacyScreenSaver 2>/dev/null || true

echo "==> Asking Spotify once (macOS may ask you to allow this)"
"$SUPPORT/dim-helper" --once || true

echo "==> Background check"
"$SUPPORT/dim-helper" --wallpaper-info || true

echo
open "$HOME/Applications/dim.app"
echo "Done. dim is open (Dock + menu bar). It lives in ~/Applications; drag it to your Dock to keep it."
echo "Screen saver: pick 'dim saver' in System Settings > Screen Saver (or Wallpaper > Screen Saver)."
