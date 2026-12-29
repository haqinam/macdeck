#!/usr/bin/env bash
# Installs MacDeck on a spare Mac, breaks it in several ways, and checks that it comes back.
# It replaces any MacDeck that is there, so it only runs on a test machine.
set -uo pipefail
[[ "${CI:-}" == "true" ]] || { echo "This replaces the MacDeck on this Mac. Run it on a test machine with CI=true."; exit 1; }

cd "$(dirname "${BASH_SOURCE[0]}")/.."
APP="$HOME/Applications/MacDeck.app"
LABEL="gui/$(id -u)/com.macdeck.host.keeper"
FAILED=0

pass() { echo "::notice::$1"; }
fail() { echo "::error::$1"; FAILED=1; }
# The app itself, not the short-lived check.
app_pid() { pgrep -f "MacDeck.app/Contents/MacOS/MacDeckAgent" | while read -r p; do ps -o command= -p "$p" | grep -q -- --check || echo "$p"; done | head -1; }
answers() { curl -sf --noproxy 127.0.0.1 -m 5 http://127.0.0.1:9455/api/health >/dev/null; }

# Waits up to $2 seconds for a MacDeck other than $1 that answers.
wait_for_new() {
  local start=$SECONDS pid
  while (( SECONDS - start < $2 )); do
    pid="$(app_pid)"
    if [[ -n "$pid" && "$pid" != "$1" ]] && answers; then echo $((SECONDS - start)); return 0; fi
    sleep 1
  done
  return 1
}

show_job() {
  launchctl print "$LABEL" 2>&1 | grep -E "state|runs|last exit|program|interval" | head -9
  defaults read com.macdeck.host 2>&1 | head -30
  ps -axo pid,etime,command | grep "[M]acDeckAgent"
}

bash scripts/install-mac.sh || { fail "The installer failed"; exit 1; }
wait_for_new none 60 >/dev/null || { fail "MacDeck didn't start"; show_job; exit 1; }
sleep 3
launchctl print "$LABEL" >/dev/null 2>&1 && pass "The keeper is registered" || { fail "The keeper isn't registered"; show_job; }

old="$(app_pid)"; kill -9 "$old"
took="$(wait_for_new "$old" 120)" && pass "Crash: back after ${took}s" || { fail "Crash: never came back"; show_job; }

old="$(app_pid)"; kill -STOP "$old"
took="$(wait_for_new "$old" 420)" && pass "Freeze: back after ${took}s" || { fail "Freeze: never came back"; show_job; }

bash scripts/install-mac.sh >/tmp/reinstall.log 2>&1 || { fail "Updating failed"; tail -20 /tmp/reinstall.log; }
sleep 20
count="$(pgrep -f "MacDeck.app/Contents/MacOS/MacDeckAgent" | while read -r p; do ps -o command= -p "$p" | grep -v -- --check; done | wc -l | tr -d ' ')"
[[ "$count" == 1 ]] && pass "Update: one copy runs" || { fail "Update: $count copies run"; show_job; }
old="$(app_pid)"; kill -9 "$old"
took="$(wait_for_new "$old" 120)" && pass "Crash after an update: back after ${took}s" || { fail "Crash after an update: never came back"; show_job; }

# What the Quit button does.
defaults write com.macdeck.host wasQuit -bool true
old="$(app_pid)"; kill "$old"
if wait_for_new "$old" 75 >/dev/null; then fail "Quit: it came back anyway"; show_job; else pass "Quit: stays closed"; fi
open "$APP"
wait_for_new none 60 >/dev/null && sleep 3 && [[ "$(defaults read com.macdeck.host wasQuit 2>/dev/null)" != 1 ]] && pass "Opening it again clears that" || { fail "Reopening after Quit"; show_job; }

exit $FAILED
