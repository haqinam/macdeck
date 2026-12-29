#!/usr/bin/env bash
# Builds the iPhone and iPad app and uploads it to TestFlight.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
IOS_DIR="$ROOT_DIR/apps/ios"
OPTIONS="$IOS_DIR/ExportOptions.plist"
BUNDLE_ID="com.roamresilient.macdeck"
NEEDED_SDK="27.1" # StageView.swift uses iPhone Duo API from this SDK.

usage() {
  cat <<'EOF'
Usage: scripts/testflight.sh [--archive-only] [--app-store]

  --archive-only  Build and sign, but don't upload. The first run also
                  registers the app's bundle ID with Apple.
  --app-store     Sell the unlock. Without this, everything is included, for
                  testers only. Submit only --app-store builds for review.

Signs in with the account in Xcode > Settings > Accounts. To use an App Store
Connect team API key instead, set all three of these:

  ASC_KEY_PATH    Full path to AuthKey_XXXXXXXXXX.p8, kept outside this repo
  ASC_KEY_ID      The key's ID
  ASC_ISSUER_ID   The issuer ID shown above the list of keys

Optional:
  BUILD_NUMBER    One to three numbers with dots between. It must be higher than
                  the last upload. The default is the UTC date and second of the day.
  VERSION         The version people see, such as 1.1. TestFlight gives testers the
                  highest version, so a tester build stays ahead of a store build
                  with a lower one. The default comes from the project.
EOF
}

fail() { echo "Error: $*" >&2; exit 1; }

UPLOAD=1
INCLUDES_EVERYTHING=YES
while [[ $# -gt 0 ]]; do
  case "$1" in
    --archive-only) UPLOAD=0 ;;
    --app-store) INCLUDES_EVERYTHING=NO ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; exit 2 ;;
  esac
  shift
done

# --- Tools ---------------------------------------------------------------

[[ "$(uname -s)" == "Darwin" ]] || fail "this needs a Mac with Xcode."
XCODE="$(xcodebuild -version 2>/dev/null)" ||
  fail "Xcode isn't selected. Install it, open it once, then run: sudo xcode-select -s /Applications/Xcode.app"
SDK="$(xcrun --sdk iphoneos --show-sdk-version 2>/dev/null)" ||
  fail "the iOS SDK is missing. Add iOS in Xcode > Settings > Components."

at_least() { # at_least 27.1 26.0
  local a_major="${1%%.*}" b_major="${2%%.*}" a_minor=0 b_minor=0 rest
  if [[ "$1" == *.* ]]; then rest="${1#*.}"; a_minor="${rest%%.*}"; fi
  if [[ "$2" == *.* ]]; then rest="${2#*.}"; b_minor="${rest%%.*}"; fi
  (( a_major > b_major || (a_major == b_major && a_minor >= b_minor) ))
}
at_least "$SDK" "$NEEDED_SDK" || fail "found the iOS $SDK SDK, but MacDeck needs $NEEDED_SDK. Install Xcode $NEEDED_SDK or later."

# --- Sign-in -------------------------------------------------------------

AUTH=(-allowProvisioningUpdates)
if [[ -n "${ASC_KEY_PATH:-}${ASC_KEY_ID:-}${ASC_ISSUER_ID:-}" ]]; then
  [[ -n "${ASC_KEY_PATH:-}" && -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]] ||
    fail "set ASC_KEY_PATH, ASC_KEY_ID and ASC_ISSUER_ID together, or none of them."
  [[ "$ASC_KEY_PATH" == /* ]] || fail "ASC_KEY_PATH must be a full path."
  [[ -r "$ASC_KEY_PATH" ]] || fail "can't read the API key at $ASC_KEY_PATH"
  KEY_DIR="$(cd "$(dirname "$ASC_KEY_PATH")" && pwd -P)"
  case "$KEY_DIR/" in
    "$(cd "$ROOT_DIR" && pwd -P)"/*) fail "the API key is inside this repo. Move it somewhere private first." ;;
  esac
  AUTH+=(-authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")
  echo "Signing in with API key $ASC_KEY_ID"
else
  echo "Signing in with the account in Xcode"
fi

# --- Build number --------------------------------------------------------

if [[ -z "${BUILD_NUMBER:-}" ]]; then
  read -r DAY HOUR MINUTE SECOND <<< "$(date -u '+%Y%m%d %H %M %S')"
  # 10# because 08 and 09 would otherwise be read as bad octal.
  BUILD_NUMBER="$DAY.$(( 10#$HOUR * 3600 + 10#$MINUTE * 60 + 10#$SECOND ))"
fi
[[ "$BUILD_NUMBER" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "BUILD_NUMBER must be one to three numbers with dots between."

SETTINGS=(CURRENT_PROJECT_VERSION="$BUILD_NUMBER" MACDECK_INCLUDES_EVERYTHING="$INCLUDES_EVERYTHING")
if [[ -n "${VERSION:-}" ]]; then
  [[ "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]] || fail "VERSION must be one to three numbers with dots between."
  SETTINGS+=(MARKETING_VERSION="$VERSION")
fi

if [[ -n "$(git -C "$ROOT_DIR" status --porcelain 2>/dev/null)" ]]; then
  echo "Note: this build includes changes that aren't committed."
fi

OUT="$IOS_DIR/build/testflight/$BUILD_NUMBER"
ARCHIVE="$OUT/MacDeck.xcarchive"
[[ ! -e "$OUT" ]] || fail "$OUT already exists. Use a new BUILD_NUMBER."
mkdir -p "$OUT"

# --- Running xcodebuild --------------------------------------------------

explain() {
  local log="$1"
  echo >&2
  grep -E 'error:|ITMS-|ERROR' "$log" | sort -u | head -n 20 >&2 || tail -n 30 "$log" >&2
  echo >&2
  if grep -qiE 'no devices|has no registered devices|register a device' "$log"; then
    echo "Your team has no registered devices. Connect an iPhone or iPad, pick it in Xcode as the run destination, then try again." >&2
  fi
  if grep -qiE 'no accounts?|unable to log in|session has expired|authentication (failed|credentials)' "$log"; then
    echo "Sign in again in Xcode > Settings > Accounts, or check the ASC_ values." >&2
  fi
  if grep -qiE 'cloud signing permission' "$log"; then
    echo "The account or API key can't sign for distribution. Use an Admin, or a team API key with Admin access." >&2
  fi
  if grep -qiE 'app record|application record|app information|not registered with App Store Connect' "$log"; then
    echo "Check that App Store Connect has an app with the bundle ID $BUNDLE_ID. See docs/TESTFLIGHT.md." >&2
  fi
  if grep -qiE 'bundle version.*higher|redundant binary' "$log"; then
    echo "Apple already has this build number or a higher one. Set a higher BUILD_NUMBER." >&2
  fi
  if grep -qiE 'agreement' "$log"; then
    echo "The Account Holder may need to accept a new agreement at developer.apple.com/account or in App Store Connect." >&2
  fi
  echo "Full log: $log" >&2
}

run() { # run <what> <log> <command...>
  local what="$1" log="$2"
  shift 2
  echo "$what..."
  if ! "$@" > "$log" 2>&1; then
    explain "$log"
    fail "$what failed."
  fi
}

echo "${XCODE//$'\n'/, }, iOS $SDK SDK"
run "Archiving build $BUILD_NUMBER" "$OUT/archive.log" \
  xcodebuild archive \
  -project "$IOS_DIR/MacDeck.xcodeproj" -scheme MacDeck -configuration Release \
  -destination 'generic/platform=iOS' -archivePath "$ARCHIVE" \
  "${AUTH[@]}" "${SETTINGS[@]}"

# --- Checks Apple would otherwise make after the upload -------------------

APP="$ARCHIVE/Products/Applications/MacDeck.app"
value() { plutil -extract "$1" raw -o - "$APP/Info.plist" 2>/dev/null || true; }
[[ -d "$APP" ]] || fail "the archive has no app in it: $ARCHIVE"
[[ "$(value CFBundleIdentifier)" == "$BUNDLE_ID" ]] || fail "the archive has the wrong bundle ID: $(value CFBundleIdentifier)"
[[ "$(value CFBundleVersion)" == "$BUILD_NUMBER" ]] || fail "the archive has the wrong build number: $(value CFBundleVersion)"
[[ "$(value MacDeckIncludesEverything)" == "$INCLUDES_EVERYTHING" ]] || fail "the archive has the wrong setting for the unlock."
[[ -n "$(value CFBundleIcons.CFBundlePrimaryIcon.CFBundleIconName)" ]] || fail "the archive has no app icon. Check AppIcon.icon in Xcode."
[[ -f "$APP/PrivacyInfo.xcprivacy" ]] || fail "the archive has no privacy manifest."
[[ -d "$ARCHIVE/dSYMs/MacDeck.app.dSYM" ]] || fail "the archive has no dSYM, so crash reports couldn't be read."
VERSION="$(value CFBundleShortVersionString)"
if [[ "$INCLUDES_EVERYTHING" == YES ]]; then
  echo "This build includes everything without paying. Don't submit it to the App Store."
else
  echo "This build sells the unlock."
fi

if [[ "$UPLOAD" == 0 ]]; then
  echo "Archived MacDeck $VERSION ($BUILD_NUMBER). Nothing was uploaded."
  echo "  $ARCHIVE"
  exit 0
fi

run "Uploading MacDeck $VERSION ($BUILD_NUMBER)" "$OUT/upload.log" \
  xcodebuild -exportArchive \
  -archivePath "$ARCHIVE" -exportPath "$OUT/export" -exportOptionsPlist "$OPTIONS" \
  "${AUTH[@]}"

echo "Uploaded MacDeck $VERSION ($BUILD_NUMBER)."
echo "Apple emails you when it's processed. Then it's under TestFlight at https://appstoreconnect.apple.com"
echo "Keep this archive to read crash reports: $ARCHIVE"
