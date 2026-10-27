#!/usr/bin/env bash
# KDiskMark — disk read/write benchmark (CrystalDiskMark equivalent)
# Usage: bash run.sh

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$BASE/../.." && pwd)"
APP="$BASE/KDiskMark-x86_64.AppImage"

if [ ! -f "$APP" ]; then
  echo "KDiskMark AppImage not found at $APP. Run 'bash setup.sh' first." >&2
  exit 1
fi

exec bash "$ROOT/scripts/runner.sh" "$APP" "$@"