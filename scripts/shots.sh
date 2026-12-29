#!/usr/bin/env bash
# Runs one part, so parts can run side by side: `tests` for the app's tests, or `phone`, `duo` or `pad` to walk
# through the sample Mac on that screen and keep the pictures.
set -uo pipefail
OUT="${1:?Usage: scripts/shots.sh <folder> <tests|phone|duo|pad>}"
PART="${2:?Which part?}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d)"
DEVICE=""
# Builds and simulators are big, so leave none behind.
trap '[[ -z "$DEVICE" ]] || xcrun simctl delete "$DEVICE" 2>/dev/null; rm -rf "$WORK"' EXIT
mkdir -p "$OUT"
cd "$ROOT_DIR/apps/ios"
STATUS=0

pick() { # pick <name pattern>: the newest iOS, and the newest devices of that name it supports
  xcrun simctl list runtimes -j | python3 -c '
import json, re, subprocess, sys
ready = [r for r in json.load(sys.stdin)["runtimes"] if r["isAvailable"] and r["name"].startswith("iOS")]
newest = max(ready, key=lambda r: [int(n) for n in r["version"].split(".")])
# A fresh Mac sometimes lists no devices for a runtime that works.
known = newest["supportedDeviceTypes"] or json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devicetypes", "-j"]))["devicetypes"]
kinds = [t for t in known if re.search(sys.argv[1], t["name"])]
kinds.sort(key=lambda t: [int(n) for n in re.findall(r"\d+", t["name"])])
print(newest["identifier"], *(k["identifier"] for k in reversed(kinds[-3:])))' "$1"
}
make_device() { # make_device <name> <name pattern>. The simulator service can take a while on a fresh Mac.
  local runtime types type
  DEVICE=""
  for _ in {1..30}; do
    read -r runtime types < <(pick "$2")
    for type in $types; do
      DEVICE="$(xcrun simctl create "$1" "$type" "$runtime")" && return
    done
    sleep 10
  done
  echo "::error::no simulator for $2, ${runtime:-no iOS}"
  exit 1
}
errors() { grep -E "error:|XCTAssert|failed -|Executed .* tests|PICTURE" "$1" | sort -u | head -20 | while read -r line; do echo "::notice::$line"; done; }

xcodebuild -version | tr '\n' ' '
xcrun simctl list devicetypes | grep -E "Duo|Max|13-inch" | tail -8

if [[ $PART == tests ]]; then
  make_device Tests "iPhone.*Pro$"
  xcodebuild test -project MacDeck.xcodeproj -scheme MacDeck -destination "id=$DEVICE" -derivedDataPath "$WORK/dd" > "$OUT/tests.log" 2>&1 || STATUS=1
  errors "$OUT/tests.log"
  exit $STATUS
fi

# App Store Connect takes the 6.3-inch size, 1206 x 2622, and scales it for the other iPhones.
for kind in "phone:iPhone.*Pro$" "duo:iPhone Duo" "pad:iPad Pro.*13-inch"; do
  name="${kind%%:*}"
  [[ $name == "$PART" ]] || continue
  make_device "$name" "${kind#*:}"
  xcrun simctl boot "$DEVICE"
  xcrun simctl bootstatus "$DEVICE" > /dev/null
  xcrun simctl status_bar "$DEVICE" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3
  xcodebuild test -project MacDeck.xcodeproj -scheme MacDeckUITests -only-testing:MacDeckUITests/SampleTourTests -destination "id=$DEVICE" \
    -derivedDataPath "$WORK/dd" -resultBundlePath "$WORK/$name.xcresult" > "$OUT/$name.log" 2>&1 || STATUS=1
  errors "$OUT/$name.log"
  mkdir -p "$WORK/$name"
  xcrun xcresulttool export attachments --path "$WORK/$name.xcresult" --output-path "$WORK/$name" > /dev/null 2>&1
  python3 - "$WORK/$name" "$OUT" "$name" <<'PY'
import json, shutil, sys
folder, out, kind = sys.argv[1:]
for test in json.load(open(f"{folder}/manifest.json")):
    for item in test["attachments"]:
        name = item["suggestedHumanReadableName"].split("_")[0]
        if item["exportedFileName"].endswith(("png", "jpeg", "heic")):
            shutil.copy(f'{folder}/{item["exportedFileName"]}', f'{out}/{kind}-{name}.{item["exportedFileName"].rsplit(".")[-1]}')
PY
done
ls -la "$OUT"
exit $STATUS
