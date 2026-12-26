#!/usr/bin/env bash
# Keeps NVIDIA's NOCA running for Ask Your Mac, so nothing has to be restarted by hand after a reboot.
set -euo pipefail

KEY_ITEM="macdeck-noca-nvidia"
LABEL="com.macdeck.ask-your-mac"
SUPPORT="$HOME/Library/Application Support/MacDeck"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
LOG="$HOME/Library/Logs/MacDeck-ask-your-mac.log"
TARGET="${MACDECK_NOCA_TARGET:-local}"
export PATH="$HOME/.local/bin:$HOME/.docker/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
if [[ -z "${NOCA_COSIGN_BIN:-}" && -x "$HOME/.local/bin/cosign" ]]; then export NOCA_COSIGN_BIN="$HOME/.local/bin/cosign"; fi

usage() {
  cat <<'EOF'
Usage: scripts/ask-your-mac.sh <command>

  key        Ask for your NVIDIA API key, keep it in your Mac's Keychain, and start NOCA
  start      Start everything Ask Your Mac needs
  status     Show what is running
  login on   Start it each time you log in
  login off  Stop doing that
  forget     Remove the key from the Keychain
EOF
}

fail() { echo "Error: $*" >&2; exit 1; }
has_key() { security find-generic-password -a "$USER" -s "$KEY_ITEM" >/dev/null 2>&1; }

# Docker Desktop or Colima, whichever is there.
start_docker() {
  local colima_socket="$HOME/.colima/default/docker.sock" desktop_socket="$HOME/.docker/run/docker.sock"
  if [[ -d /Applications/Docker.app ]]; then
    export DOCKER_HOST="unix://$desktop_socket"
    PATH="$PATH:/Applications/Docker.app/Contents/Resources/bin"
    docker info >/dev/null 2>&1 || open -gja Docker
  elif command -v colima >/dev/null; then
    export DOCKER_HOST="unix://$colima_socket"
    colima status >/dev/null 2>&1 || colima start
  else
    fail "NOCA needs Docker Desktop or Colima."
  fi
  for _ in {1..90}; do
    docker info >/dev/null 2>&1 && return
    sleep 2
  done
  fail "Docker didn't start."
}

start() {
  command -v noca >/dev/null || fail "NOCA isn't installed. See docs/ASK_YOUR_MAC.md."
  has_key || fail "there's no key yet. Run: scripts/ask-your-mac.sh key"
  start_docker
  noca gateway start
  # A restart, because the helpers only notice newly allowed permissions when they start.
  noca vm services restart "$TARGET"
  # The router only reads its key from the environment it starts in.
  noca router stop >/dev/null 2>&1 || true
  NVIDIA_API_KEY="$(security find-generic-password -a "$USER" -s "$KEY_ITEM" -w)" noca router start
  noca router status
}

login_on() {
  # A copy, so moving or deleting the source folder doesn't break it.
  mkdir -p "$SUPPORT" "$(dirname "$PLIST")" "$(dirname "$LOG")"
  if [[ ! "$0" -ef "$SUPPORT/ask-your-mac.sh" ]]; then install -m 700 "$0" "$SUPPORT/ask-your-mac.sh"; fi
  rm -f "$PLIST"
  plutil -create xml1 "$PLIST"
  plutil -insert Label -string "$LABEL" "$PLIST"
  plutil -insert ProgramArguments -json '[]' "$PLIST"
  plutil -insert ProgramArguments.0 -string /bin/bash "$PLIST"
  plutil -insert ProgramArguments.1 -string "$SUPPORT/ask-your-mac.sh" "$PLIST"
  plutil -insert ProgramArguments.2 -string start "$PLIST"
  plutil -insert EnvironmentVariables -json '{}' "$PLIST"
  plutil -insert EnvironmentVariables.MACDECK_NOCA_TARGET -string "$TARGET" "$PLIST"
  plutil -insert RunAtLoad -bool true "$PLIST"
  # NOCA's router and Docker keep running after this script is done.
  plutil -insert AbandonProcessGroup -bool true "$PLIST"
  plutil -insert StandardOutPath -string "$LOG" "$PLIST"
  plutil -insert StandardErrorPath -string "$LOG" "$PLIST"
  launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
  launchctl bootstrap "gui/$UID" "$PLIST"
  echo "Ask Your Mac now starts when you log in."
}

case "${1:-}" in
  key)
    echo "Paste your NVIDIA API key and press Return, then do it once more to confirm. Nothing shows as you type."
    # With -w last, macOS asks for the key itself, so it never appears in a command or a file.
    security add-generic-password -U -a "$USER" -s "$KEY_ITEM" -l "MacDeck: NVIDIA API key" -w
    start
    ;;
  start) start ;;
  status)
    if has_key; then echo "Key: saved in your Keychain"; else echo "Key: not added yet"; fi
    noca gateway status || true
    noca vm services status "$TARGET" || true
    noca router status || true
    ;;
  login)
    case "${2:-}" in
      on) login_on ;;
      off)
        launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
        rm -f "$PLIST"
        echo "Ask Your Mac no longer starts when you log in."
        ;;
      *) usage >&2; exit 2 ;;
    esac
    ;;
  forget) security delete-generic-password -a "$USER" -s "$KEY_ITEM" >/dev/null && echo "Key removed." ;;
  -h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac
