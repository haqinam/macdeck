#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "Pulling latest MacDeck updates..."
git pull --ff-only origin main
bash "$ROOT_DIR/scripts/install-mac.sh"
