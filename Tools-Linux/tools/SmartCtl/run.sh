#!/usr/bin/env bash
# smartctl — disk health and SMART attributes (CrystalDiskInfo equivalent)
# Usage: bash run.sh --scan | bash run.sh -a /dev/sdX

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$BASE/../.." && pwd)"
BIN="$BASE/smartctl"

if [ ! -f "$BIN" ]; then
  echo "smartctl not found at $BIN. Run 'bash setup.sh' first." >&2
  exit 1
fi

exec bash "$ROOT/scripts/runner.sh" "$BIN" "$@"
