#!/usr/bin/env bash
# The whole way: a real macOS question, MacDeck for Mac, a notification in an iPhone simulator, and its Allow button.
# Only Apple's delivery is left out: `simctl push` hands over what the Mac would have sent.
# For throwaway Macs only, like test-dialogs.sh, which has to run first to grant Accessibility.
set -uo pipefail
[[ "${GITHUB_ACTIONS:-}" == true ]] || { echo "This is only for GitHub's test Macs." >&2; exit 1; }

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
AGENT="$ROOT_DIR/mac-agent/.build/debug/MacDeckAgent"
say() { echo "::notice::$(tr '\n' ' ' <<< "$*" | cut -c1-900)"; }
fail() {
  say "agent: $(tail -5 "$WORK/agent.log" 2>/dev/null)"
  grep -E "error:|XCTAssert|Failing|failed" "$WORK/ui.log" | sort -u | head -5 | while read -r line; do echo "::error::$line"; done
  grep -A60 "SCREEN" "$WORK/ui.log" | grep -oE "(Alert|StaticText|Button|SCREEN)[^{]*(label|identifier): '[^']*'|SCREEN.*" | head -40 | cut -c1-120 | tr '\n' ';' | sed 's/^/::notice::/'
  echo
  echo "::error::$*"
  exit 1
}

# A key that signs but that Apple doesn't know, so MacDeck thinks it can send.
FOLDER="$HOME/Library/Application Support/MacDeck"
mkdir -p "$FOLDER"
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$WORK/key.p8" 2>/dev/null
bash "$ROOT_DIR/scripts/set-up-alerts.sh" "$WORK/key.p8" ABCDE12345
"$AGENT" --headless --pin 424242 > "$WORK/agent.log" 2>&1 &
trap 'kill %1 2>/dev/null' EXIT

# The simulator service can take a while on a fresh Mac, and a runtime only takes the phones it lists itself.
for _ in {1..6}; do
  read -r RUNTIME TYPE < <(xcrun simctl list runtimes -j 2>> "$WORK/sim.log" | python3 -c '
import json, sys
ready = [r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["name"].startswith("iOS")]
number = lambda t: int("".join(c for c in t["name"].split()[1] if c.isdigit()) or 0)
# Some runtimes are for one new phone only.
pairs = [([int(n) for n in r["version"].split(".")], number(t), r["identifier"], t["identifier"])
         for r in ready for t in r["supportedDeviceTypes"] if t["name"].startswith("iPhone") and t["name"].endswith("Pro")]
print(*max(pairs)[2:])' 2>> "$WORK/sim.log")
  PHONE="$(xcrun simctl create Answering "$TYPE" "$RUNTIME" 2>> "$WORK/sim.log")" && break
  sleep 10
done
[[ -n "$PHONE" ]] || fail "no simulator: ${RUNTIME:-no runtime} ${TYPE:-no phone} $(tail -3 "$WORK/sim.log" | tr '\n' ' ') $(xcrun simctl list runtimes | tr '\n' ' ' | cut -c1-400)"
say "$RUNTIME $TYPE"
xcrun simctl bootstatus "$PHONE" -b > /dev/null
cd "$ROOT_DIR/apps/ios"
xcodebuild build-for-testing -project MacDeck.xcodeproj -scheme MacDeckUITests -destination "id=$PHONE" -derivedDataPath "$WORK/dd" > "$WORK/ui.log" 2>&1 || fail "the app didn't build"
TEST_RUNNER_MACDECK_ADDRESS=localhost:9455 xcodebuild test-without-building -project MacDeck.xcodeproj -scheme MacDeckUITests -destination "id=$PHONE" -derivedDataPath "$WORK/dd" > "$WORK/ui.log" 2>&1 &
TEST=$!

for _ in {1..240}; do grep -q '"token"' "$FOLDER/sessions.json" 2>/dev/null && break; sleep 1; kill -0 $TEST 2>/dev/null || break; done
TOKEN="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))[-1]["token"])' "$FOLDER/sessions.json")" || fail "it didn't pair"
for _ in {1..340}; do grep -q "READY FOR A NOTIFICATION" "$WORK/ui.log" && break; sleep 1; kill -0 $TEST 2>/dev/null || break; done
kill -0 $TEST 2>/dev/null || fail "the iPhone side stopped early"

# Something on this Mac wants the microphone.
cat > "$WORK/Voice.swift" <<'SWIFT'
import AVFoundation
let done = DispatchSemaphore(value: 0)
AVCaptureDevice.requestAccess(for: .audio) { ok in
    try! (ok ? "allowed" : "denied").write(toFile: CommandLine.arguments[1], atomically: true, encoding: .utf8)
    done.signal()
}
done.wait()
SWIFT
APP="$WORK/Voice.app"
mkdir -p "$APP/Contents/MacOS"
plutil -create xml1 "$APP/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string com.macdeck.test.Voice "$APP/Contents/Info.plist"
plutil -insert CFBundleExecutable -string Voice "$APP/Contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$APP/Contents/Info.plist"
plutil -insert NSMicrophoneUsageDescription -string Testing. "$APP/Contents/Info.plist"
swiftc "$WORK/Voice.swift" -o "$APP/Contents/MacOS/Voice" && codesign --force --sign - "$APP"
open -n "$APP" --args "$WORK/result.txt"

NEWS="$(curl -s -m 40 -H "Authorization: Bearer $TOKEN" 'http://127.0.0.1:9455/api/dialogs?known=&wait=30')"
say "the Mac asks: $NEWS"
python3 - "$NEWS" > "$WORK/push.json" <<'PY' || fail "nothing to notify about"
import json, sys
news = json.loads(sys.argv[1])
asked = next(d for d in news["dialogs"] if d["id"] in news["alerts"])
print(json.dumps({"aps": {"alert": {"title": "Mac", "body": asked["title"]}, "sound": "default", "category": "dialog.yesno",
                          "interruption-level": "time-sensitive"}, "dialog": asked["id"]}))
PY
xcrun simctl push "$PHONE" com.roamresilient.macdeck "$WORK/push.json" || fail "the notification wasn't delivered"
wait $TEST || fail "the iPhone side failed"
say "$(grep -h "AFTER ALLOW" "$WORK/ui.log" | head -1)"
say "still asked on the Mac: $(curl -s -m 10 -H "Authorization: Bearer $TOKEN" 'http://127.0.0.1:9455/api/dialogs' | cut -c1-300)"
say "answered from the iPhone's notification: $(cat "$WORK/result.txt" 2>/dev/null || echo nothing)"
[[ "$(cat "$WORK/result.txt" 2>/dev/null)" == allowed ]] || fail "the answer didn't arrive"
