#!/usr/bin/env bash
set -euo pipefail

PORT="${1:-9455}"

find_tailscale() {
  for p in \
    "/Applications/Tailscale.app/Contents/MacOS/Tailscale" \
    "/opt/homebrew/bin/tailscale" \
    "/usr/local/bin/tailscale" \
    "$(command -v tailscale 2>/dev/null || true)"; do
    if [[ -n "$p" && -x "$p" ]]; then
      echo "$p"
      return 0
    fi
  done
  return 1
}

TS_BIN="$(find_tailscale || true)"
if [[ -z "$TS_BIN" ]]; then
  echo "Tailscale CLI not found. Install Tailscale on your Mac and sign in first."
  exit 1
fi

echo "Using Tailscale: $TS_BIN"
echo "Configuring Tailscale Serve HTTPS (443 -> http://127.0.0.1:${PORT})..."
"$TS_BIN" serve --bg --https=443 "http://127.0.0.1:${PORT}"

DNS_NAME="$("$TS_BIN" status --json | python3 -c 'import json,sys; d=json.load(sys.stdin); print(d.get("Self",{}).get("DNSName","").rstrip("."))' 2>/dev/null || true)"
TS_IP="$("$TS_BIN" ip -4 2>/dev/null | head -n 1 || true)"

echo ""
echo "Tailscale HTTPS ready (private to your Tailnet only — never exposed publicly!):"
if [[ -n "$DNS_NAME" ]]; then
  echo "  PWA URL : https://${DNS_NAME}"
fi
if [[ -n "$TS_IP" ]]; then
  echo "  Direct  : http://${TS_IP}:${PORT}"
fi
echo ""
echo "To disable Tailscale Serve later, run: \"$TS_BIN\" serve --https=443 off"
