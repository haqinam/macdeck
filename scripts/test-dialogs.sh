#!/usr/bin/env bash
# Makes macOS ask real permission questions and answers them with MacDeck's dialog watcher.
# For throwaway Macs only: it edits the permission database and puts dialogs on the screen.
set -uo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "This is only for GitHub's test Macs." >&2; exit 1; }

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
say() { echo "::notice::$(tr '\n' ' ' <<< "$*" | cut -c1-900)"; }
WORK="$(mktemp -d)"
FAILED=0

(cd "$ROOT_DIR/mac-agent" && swift build) || exit 1
AGENT="$ROOT_DIR/mac-agent/.build/debug/MacDeckAgent"
say "macOS $(sw_vers -productVersion), $(csrutil status)"

# Lets the watcher read and press, as a person does once for MacDeck in System Settings.
SYSTEM_DB="/Library/Application Support/com.apple.TCC/TCC.db"
sudo sqlite3 "$SYSTEM_DB" "INSERT OR REPLACE INTO access (service,client,client_type,auth_value,auth_reason,auth_version,indirect_object_identifier,flags) VALUES('kTCCServiceAccessibility','$AGENT',1,2,4,1,'UNUSED',0);" || say "couldn't grant accessibility"

# A small app with its own identity, so macOS asks about it rather than about the shell.
make_app() { # make_app <name> <swift source>
  local app="$WORK/$1.app"
  mkdir -p "$app/Contents/MacOS"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.macdeck.test.$1</string>
<key>CFBundleExecutable</key><string>$1</string><key>CFBundleName</key><string>$1</string>
<key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>Testing.</string>
<key>NSContactsUsageDescription</key><string>Testing.</string>
<key>NSMicrophoneUsageDescription</key><string>Testing.</string>
</dict></plist>
PLIST
  echo "$2" > "$WORK/$1.swift"
  swiftc "$WORK/$1.swift" -o "$app/Contents/MacOS/$1" && codesign --force --sign - "$app"
}

try() { # try <name> <button> <expected result> <swift source writing its result to $1>
  local name="$1" button="$2" expected="$3" result="$WORK/$1.txt" seen
  make_app "$name" "$4" || { say "$name didn't build"; FAILED=1; return; }
  open -n "$WORK/$name.app" --args "$result"
  seen="$("$AGENT" --dialogs "$button" 2>&1)"
  for _ in {1..50}; do [[ -s "$result" ]] && break; sleep 0.2; done
  say "$name: $seen -> $(cat "$result" 2>/dev/null || echo nothing)"
  screencapture -x "$WORK/$name.png" 2>/dev/null || true
  [[ "$(cat "$result" 2>/dev/null)" == "$expected" ]] || FAILED=1
  pkill -x "$name" || true
}

try Contacts "Don’t Allow" denied 'import Contacts
let done = DispatchSemaphore(value: 0)
CNContactStore().requestAccess(for: .contacts) { ok, _ in
    try! (ok ? "allowed" : "denied").write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
    done.signal()
}
done.wait()'
try Automation "Allow" allowed 'import Foundation
var error: NSDictionary?
NSAppleScript(source: "tell application \"Finder\" to get name of startup disk")!.executeAndReturnError(&error)
try! (error == nil ? "allowed" : "denied").write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)'
try Microphone "Allow" allowed 'import AVFoundation
let done = DispatchSemaphore(value: 0)
AVCaptureDevice.requestAccess(for: .audio) { ok in
    try! (ok ? "allowed" : "denied").write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
    done.signal()
}
done.wait()'

# These have no yes to press. They must be noticed, and never offered as a plain question.
look() { # look <name>
  local seen
  seen="$("$AGENT" --dialogs 2>&1)"
  say "$1: $seen"
  grep -q '"title"' <<< "$seen" || FAILED=1
  ! grep -q '"allow":' <<< "$seen" || FAILED=1
}
make_app Control 'import AppKit
_ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
sleep(40)'
open -n "$WORK/Control.app"
look Control
ps -axo comm | grep -i "accessAuthWarn" | head -1 | while read -r line; do say "shown by $line"; done
pkill -x Control; pkill -x universalAccessAuthWarn; sleep 2
osascript -e 'do shell script "true" with administrator privileges' >/dev/null 2>&1 &
look Password
ps -axo comm | grep -i SecurityAgent | while read -r line; do say "shown by $line"; done
kill %1 2>/dev/null
exit $FAILED
