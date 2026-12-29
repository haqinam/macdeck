#!/usr/bin/env bash
# Makes the Mac app that people download: for Apple silicon and Intel, signed with Developer ID and checked by Apple.
# It never installs or opens anything on this Mac.
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/package-mac.sh <output folder> [--test-only]

  --test-only  Signs for this Mac only and doesn't send anything to Apple.

Uses the account in Xcode > Settings > Accounts, which must belong to the team's
Account Holder or an Admin. The result is MacDeck.zip.
EOF
}
fail() { echo "Error: $*" >&2; exit 1; }

OUT="${1:-}"
[[ -n "$OUT" && "$OUT" != -* ]] || { usage >&2; exit 2; }
[[ "${2:-}" == "" || "${2:-}" == --test-only ]] || { usage >&2; exit 2; }
[[ ! -e "$OUT" ]] || fail "$OUT already exists."
mkdir -p "$OUT"
OUT="$(cd "$OUT" && pwd)"
# Keep only the zip and the logs. Finder and Spotlight would list every other copy of the app as another MacDeck.
trap 'rm -rf "$OUT/build" "$OUT/MacDeck.xcarchive" "$OUT/export" "$OUT/checked"' EXIT
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TEAM="446XQ84FJC"

echo "Building for Apple silicon and Intel..."
cd "$ROOT_DIR/mac-agent"
swift build -c release --arch arm64 --arch x86_64 --scratch-path "$OUT/build" > "$OUT/build.log" 2>&1 ||
  { tail -n 30 "$OUT/build.log" >&2; fail "the build failed."; }
PROGRAM="$(swift build -c release --arch arm64 --arch x86_64 --scratch-path "$OUT/build" --show-bin-path)/MacDeckAgent"
# One at a time: some versions of lipo take only one.
lipo "$PROGRAM" -verify_arch arm64 && lipo "$PROGRAM" -verify_arch x86_64 || fail "the program isn't for both kinds of Mac."

ARCHIVE="$OUT/MacDeck.xcarchive"
APP="$ARCHIVE/Products/Applications/MacDeck.app"
mkdir -p "$(dirname "$APP")"
bash "$ROOT_DIR/scripts/bundle-mac.sh" "$PROGRAM" "$APP"
BUILD_NUMBER="$(date -u +%Y%m%d.%H%M)"
plutil -replace CFBundleVersion -string "$BUILD_NUMBER" "$APP/Contents/Info.plist"
# Tells the app to offer the download page for updates, instead of building one itself.
plutil -insert MacDeckDownload -bool true "$APP/Contents/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")"
if find "$APP" -name '*.p8' | grep -q .; then fail "there is a private key in the app."; fi

cat > "$OUT/entitlements.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.automation.apple-events</key><true/></dict></plist>
EOF
codesign --force --options runtime --entitlements "$OUT/entitlements.plist" --sign - "$APP"

if [[ "${2:-}" == --test-only ]]; then
  ditto -c -k --norsrc --noextattr --keepParent "$APP" "$OUT/MacDeck.zip"
  echo "Made $OUT/MacDeck.zip for testing. Don't give it to anyone."
  exit 0
fi

cat > "$ARCHIVE/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>ApplicationProperties</key><dict>
    <key>ApplicationPath</key><string>Applications/MacDeck.app</string>
    <key>Architectures</key><array><string>arm64</string><string>x86_64</string></array>
    <key>CFBundleIdentifier</key><string>com.macdeck.host</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>SigningIdentity</key><string>-</string>
    <key>Team</key><string>$TEAM</string>
  </dict>
  <key>ArchiveVersion</key><integer>2</integer>
  <key>CreationDate</key><date>$(date -u +%Y-%m-%dT%H:%M:%SZ)</date>
  <key>Name</key><string>MacDeck</string>
  <key>SchemeName</key><string>MacDeck</string>
</dict></plist>
EOF
cat > "$OUT/options.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>developer-id</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingStyle</key><string>automatic</string>
</dict></plist>
EOF

echo "Signing and sending it to Apple to check..."
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$OUT/options.plist" -exportPath "$OUT/export" \
  -allowProvisioningUpdates > "$OUT/export.log" 2>&1 ||
  { grep -E 'error:' "$OUT/export.log" | sort -u >&2 || tail -n 30 "$OUT/export.log" >&2; fail "Apple didn't take it. Full log: $OUT/export.log"; }

echo "Waiting for Apple..."
CHECKED="$OUT/checked"
for _ in {1..40}; do
  if xcodebuild -exportNotarizedApp -archivePath "$ARCHIVE" -exportPath "$CHECKED" > "$OUT/checked.log" 2>&1; then break; fi
  rm -rf "$CHECKED"
  grep -qiE 'invalid|rejected' "$OUT/checked.log" && { cat "$OUT/checked.log" >&2; fail "Apple refused it."; }
  sleep 15
done
APP="$CHECKED/MacDeck.app"
[[ -d "$APP" ]] || fail "Apple hasn't finished. See $OUT/checked.log"

codesign --verify --strict --deep "$APP"
codesign -dvv "$APP" 2>&1 | grep -E 'Authority=Developer ID Application' || fail "it isn't signed with Developer ID."
xcrun stapler validate "$APP"
spctl --assess --type execute -vv "$APP"
# Without the notes macOS keeps about each file, which Terminal's unzip would leave inside the app.
ditto -c -k --norsrc --noextattr --keepParent "$APP" "$OUT/MacDeck.zip"
echo "MacDeck $VERSION ($BUILD_NUMBER) is ready: $OUT/MacDeck.zip"
shasum -a 256 "$OUT/MacDeck.zip"
