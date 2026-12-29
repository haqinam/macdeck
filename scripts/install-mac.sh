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

# macOS ties Screen Recording and Accessibility to who signed the app, so sign as before when possible.
PREVIOUS_SIGNER="$(codesign -dvv "$APP_DIR" 2>&1 | sed -n 's/^Authority=//p' | head -n 1 || true)"

echo "[2/4] Bundling $APP_DIR..."
# Put together next to the old app, which keeps running until the new one is complete.
INSTALLED_APP="$APP_DIR"
APP_DIR="$HOME/Applications/.MacDeck-new.app"
rm -rf "$APP_DIR"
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

# Prefer a stable code-signing identity from Keychain so macOS preserves Screen Recording & Accessibility across rebuilds
SIGN_ID="${MACDECK_SIGN_ID:-}"
IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID|MacDeck/ {print $2}' || true)"
if [[ -z "$SIGN_ID" && -n "$PREVIOUS_SIGNER" ]] && grep -Fxq "$PREVIOUS_SIGNER" <<< "$IDENTITIES"; then
  SIGN_ID="$PREVIOUS_SIGNER"
elif [[ -z "$SIGN_ID" && -n "$PREVIOUS_SIGNER" ]]; then
  rm -rf "$APP_DIR"
  echo "Error: MacDeck was signed by \"$PREVIOUS_SIGNER\", which isn't in your Keychain now. Another signature would make macOS ask for its permissions again." >&2
  echo "To go ahead anyway, set MACDECK_SIGN_ID to the signature to use." >&2
  exit 1
fi
SIGN_ID="${SIGN_ID:-$(head -n 1 <<< "$IDENTITIES")}"
if [[ -n "$SIGN_ID" ]] && codesign --force --deep --sign "$SIGN_ID" "$APP_DIR"; then
  echo "Signed MacDeck.app with stable identity: $SIGN_ID"
elif [[ -n "$PREVIOUS_SIGNER" ]]; then
  # Installing it unsigned would throw away the permissions the person already gave.
  rm -rf "$APP_DIR"
  echo "Error: couldn't sign as \"$SIGN_ID\". The MacDeck you have is unchanged and still running." >&2
  exit 1
else
  codesign --force --deep --sign - "$APP_DIR"
  echo "Signed without an identity. macOS may ask for Screen Recording and Accessibility again."
fi

echo "[3/4] Launching MacDeck.app..."
# MacDeck lets go of held keys when asked to stop. Insist only if it doesn't answer.
pkill -x MacDeckAgent >/dev/null 2>&1 || true
for _ in {1..20}; do
  pgrep -x MacDeckAgent >/dev/null 2>&1 || break
  sleep 0.2
done
pkill -9 -x MacDeckAgent >/dev/null 2>&1 || true
NEW_SIGNER="$(codesign -dvv "$APP_DIR" 2>&1 | sed -n 's/^Authority=//p' | head -n 1 || true)"
if [[ -d "$INSTALLED_APP" && ( -z "$NEW_SIGNER" || "$NEW_SIGNER" != "$PREVIOUS_SIGNER" ) ]]; then
  # The old switches stay on in System Settings but don't count for the new signature. Clear them so macOS asks again.
  tccutil reset ScreenCapture com.macdeck.host >/dev/null 2>&1 || true
  tccutil reset Accessibility com.macdeck.host >/dev/null 2>&1 || true
  echo "The signature changed, so macOS asks for Screen Recording and Accessibility once more."
fi
rm -rf "$INSTALLED_APP"
mv "$APP_DIR" "$INSTALLED_APP"
sleep 0.5
open -n "$INSTALLED_APP" || open "$INSTALLED_APP"

# Last, because Tailscale can wait here for someone to allow HTTPS in their account.
echo "[4/4] Checking Tailscale HTTPS setup..."
if bash "$ROOT_DIR/scripts/setup-tailscale.sh" "$PORT"; then
  echo "Tailscale HTTPS proxy configured."
else
  echo "Continuing without Tailscale Serve (you can enable it anytime from the MacDeck menu bar)."
fi

echo ""
echo "MacDeck is now running in your macOS menu bar!"
echo "Click the MacDeck icon in the top-right menu bar to:"
echo "  1. Grant Screen Recording & Accessibility permissions (first run only)"
echo "  2. Scan the QR code with MacDeck on your phone or tablet"
echo "  3. Add to Home Screen for full-screen foldable control"
