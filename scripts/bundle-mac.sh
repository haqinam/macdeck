#!/usr/bin/env bash
# Puts the Mac app together around a built program. Doesn't sign it.
set -euo pipefail

BIN_PATH="${1:?Usage: scripts/bundle-mac.sh <program> <MacDeck.app>}"
APP_DIR="${2:?Usage: scripts/bundle-mac.sh <program> <MacDeck.app>}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENT_DIR="$ROOT_DIR/mac-agent"
WEB_DIR="$ROOT_DIR/web-client"

mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/web-client" "$APP_DIR/Contents/Library/LaunchAgents"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/MacDeckAgent"
cp -R "$WEB_DIR/." "$APP_DIR/Contents/Resources/web-client/"
cp "$AGENT_DIR/MacDeck.icns" "$APP_DIR/Contents/Resources/MacDeck.icns"

cat > "$APP_DIR/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>MacDeckAgent</string>
  <key>CFBundleIdentifier</key>
  <string>com.macdeck.host</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>MacDeck</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>2.0.0</string>
  <key>CFBundleVersion</key>
  <string>2</string>
  <key>CFBundleIconFile</key>
  <string>MacDeck</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>MacDeck streams your Mac screen and system audio privately to the devices you pair.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>MacDeck uses System Events to adjust volume, dark mode, and power actions when requested from your paired mobile device.</string>
</dict>
</plist>
EOF

# The Update button needs this to tell a newer version from an older one.
if COMMIT="$(git -C "$ROOT_DIR" rev-parse HEAD 2>/dev/null)"; then
  plutil -insert MacDeckCommit -string "$COMMIT" "$APP_DIR/Contents/Info.plist"
fi

# Opens MacDeck again after a crash. The app turns this on together with "Open at login".
cat > "$APP_DIR/Contents/Library/LaunchAgents/com.macdeck.host.keeper.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>com.macdeck.host.keeper</string>
  <key>BundleProgram</key>
  <string>Contents/MacOS/MacDeckAgent</string>
  <key>ProgramArguments</key>
  <array>
    <string>MacDeckAgent</string>
    <string>--check</string>
  </array>
  <key>StartInterval</key>
  <integer>15</integer>
  <key>ProcessType</key>
  <string>Background</string>
</dict>
</plist>
EOF
