#!/usr/bin/env bash
# CPU-X — CPU/motherboard/RAM/GPU info (CPU-Z equivalent)
# Usage: bash run.sh [options]

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$BASE/../.." && pwd)"
APP="$BASE/CPU-X-x86_64.AppImage"

if [ ! -f "$APP" ]; then
  echo "CPU-X AppImage not found at $APP. Run 'bash setup.sh' first." >&2
  exit 1
fi

exec bash "$ROOT/scripts/runner.sh" "$APP" "$@"