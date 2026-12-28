#!/usr/bin/env bash
# Gives MacDeck on this Mac the key it needs to send notifications to iPhone. See docs/ALERTS.md.
set -euo pipefail

[[ $# == 2 ]] || { echo "Usage: scripts/set-up-alerts.sh <AuthKey_XXXXXXXXXX.p8> <key ID>" >&2; exit 2; }
KEY="$1"
KEY_ID="$2"
FOLDER="$HOME/Library/Application Support/MacDeck"

[[ "$KEY_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "Error: a key ID is ten capital letters and digits." >&2; exit 1; }
grep -q "BEGIN PRIVATE KEY" "$KEY" || { echo "Error: $KEY isn't a push key." >&2; exit 1; }

mkdir -p "$FOLDER"
umask 077
install -m 600 "$KEY" "$FOLDER/push.p8"
cat > "$FOLDER/push.json" <<EOF
{ "keyFile": "push.p8", "keyID": "$KEY_ID", "teamID": "446XQ84FJC", "topic": "com.roamresilient.macdeck" }
EOF
echo "Done. MacDeck reads this the next time it opens."
