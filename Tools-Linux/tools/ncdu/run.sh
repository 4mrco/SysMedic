#!/usr/bin/env bash
# ncdu — disk usage analyzer (WizTree equivalent)
# Usage: bash run.sh [path]

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$BASE/../.." && pwd)"
BIN="$BASE/ncdu"

if [ ! -f "$BIN" ]; then
  echo "ncdu not found at $BIN. Run 'bash setup.sh' first." >&2
  exit 1
fi

exec bash "$ROOT/scripts/runner.sh" "$BIN" "${@:-.}"