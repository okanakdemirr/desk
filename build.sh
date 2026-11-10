#!/bin/bash
# Builds Desk.app, signs it with the local "Desk Local Signing" identity (a stable signature, so
# Accessibility stays granted across rebuilds) and installs it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --arch arm64
APP=build/Desk.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/arm64-apple-macosx/release/Desk "$APP/Contents/MacOS/Desk"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>com.okan.desk</string>
  <key>CFBundleName</key><string>Desk</string>
  <key>CFBundleExecutable</key><string>Desk</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$(git rev-list --count HEAD 2>/dev/null || echo 1)</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>Desk mutes and unmutes the microphone.</string>
</dict></plist>
PLIST
codesign -f -s "${DESK_SIGN:-Desk Local Signing}" -o runtime --timestamp=none "$APP"
mkdir -p ~/Applications
if pgrep -x Desk >/dev/null; then pkill -x Desk; sleep 0.5; fi
rm -rf ~/Applications/Desk.app && cp -R "$APP" ~/Applications/Desk.app
echo "installed ~/Applications/Desk.app"
