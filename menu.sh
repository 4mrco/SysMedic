#!/usr/bin/env bash
# menu.sh — Root entry point for Linux diagnostic tools
# Usage:
#   bash menu.sh

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec bash "$ROOT/Tools-Linux/menu.sh" "$@"
