#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AGENT_DIR="$ROOT_DIR/mac-agent"
WEB_DIR="$ROOT_DIR/web-client"
APP_DIR="$HOME/Applications/MacDeck.app"
PORT="${MACDECK_PORT:-9455}"

echo "=================================================="
echo "  MacDeck — Native macOS App Builder & Installer"
echo "=================================================="

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: install-mac.sh must be run on macOS."
  echo "Tip: On Linux/dev machines, run: node demo-server/server.mjs"
  exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
  echo "Xcode Command Line Tools are required. Installing..."
  xcode-select --install || true
  echo "Re-run this script once Command Line Tools finish installing."
  exit 1
fi

echo "[1/4] Building native Swift MacDeckAgent (release)..."
cd "$AGENT_DIR"
swift build -c release

BIN_PATH="$AGENT_DIR/.build/release/MacDeckAgent"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Build succeeded, locating binary..."
  BIN_PATH="$(find "$AGENT_DIR/.build" -type f -name MacDeckAgent -perm -u+x | head -n 1)"
fi

echo "[2/4] Bundling $APP_DIR..."
pkill -x MacDeckAgent >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  pgrep -x MacDeckAgent >/dev/null 2>&1 || break
  sleep 0.2
done
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/web-client"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/MacDeckAgent"
cp -R "$WEB_DIR/." "$APP_DIR/Contents/Resources/web-client/"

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
  <string>1.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSScreenCaptureUsageDescription</key>
  <string>MacDeck streams your Mac screen and system audio privately to your paired iPhone and Galaxy Z Fold 7.</string>
  <key>NSAppleEventsUsageDescription</key>
  <string>MacDeck uses System Events to adjust volume, dark mode, and power actions when requested from your paired mobile device.</string>
</dict>
</plist>
EOF

# Prefer a stable code-signing identity from Keychain so macOS preserves Screen Recording & Accessibility across rebuilds
SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | grep -E "Apple Development|Developer ID|MacDeck" | head -n 1 | awk -F'"' '{print $2}' || true)"
if [[ -n "$SIGN_ID" ]]; then
  echo "Signing MacDeck.app with stable identity: $SIGN_ID"
  codesign --force --deep --sign "$SIGN_ID" "$APP_DIR" >/dev/null 2>&1 || true
else
  codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true
fi

echo "[3/4] Checking Tailscale HTTPS setup..."
if bash "$ROOT_DIR/scripts/setup-tailscale.sh" "$PORT"; then
  echo "Tailscale HTTPS proxy configured."
else
  echo "Continuing without Tailscale Serve (you can enable it anytime from the MacDeck menu bar)."
fi

echo "[4/4] Launching MacDeck.app..."
sleep 0.5
open -n "$APP_DIR" || open "$APP_DIR"

echo ""
echo "MacDeck is now running in your macOS menu bar!"
echo "Click the Mac + iPhone icon in the top-right menu bar to:"
echo "  1. Grant Screen Recording & Accessibility permissions (first run only)"
echo "  2. Scan the QR code with your iPhone or Galaxy Z Fold 7"
echo "  3. Add to Home Screen for full-screen foldable control"
