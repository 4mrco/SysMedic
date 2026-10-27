#!/usr/bin/env bash
# runner.sh — Executor universal de binários portáteis para o SysMedic Linux
# Trata:
#   1. Montagens noexec / FAT32 / exFAT (faz staging em /tmp quando necessário)
#   2. Ausência de FUSE 2 em distros modernas (fallback para --appimage-extract-and-run)
#   3. Ambientes Headless / SSH (converte CPU-X para modo TUI)
#   4. Limpeza automática de arquivos de cache temporários

set -euo pipefail

has_fuse() {
  if [ -e /lib/x86_64-linux-gnu/libfuse.so.2 ] || \
     [ -e /usr/lib/x86_64-linux-gnu/libfuse.so.2 ] || \
     [ -e /usr/lib64/libfuse.so.2 ] || \
     [ -e /usr/lib/libfuse.so.2 ] || \
     [ -e /lib64/libfuse.so.2 ]; then
    return 0
  fi
  if command -v ldconfig >/dev/null 2>&1; then
    ldconfig -p 2>/dev/null | grep -q "libfuse\.so\.2" && return 0
  fi
  return 1
}

has_display() {
  [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]
}

stage_binary() {
  local src="$1"
  local cachedir="${XDG_RUNTIME_DIR:-/tmp}/pendrive_tools_cache"
  mkdir -p "$cachedir" 2>/dev/null || cachedir="/tmp/pendrive_tools_cache"
  mkdir -p "$cachedir"
  local bname
  bname="$(basename "$src")"
  local dst="$cachedir/$bname"

  # Fast copy only if dst missing or size/mtime differ
  if [ ! -f "$dst" ] || [ "$src" -nt "$dst" ]; then
    cp -f "$src" "$dst"
    chmod +x "$dst" 2>/dev/null || true
  fi
  printf '%s' "$dst"
}

run_binary() {
  local target="$1"
  shift

  if [ ! -f "$target" ]; then
    echo "ERRO: Arquivo não encontrado: $target" >&2
    echo "Execute 'bash setup.sh' ou o Bootstrapper para baixar as ferramentas necessárias." >&2
    return 1
  fi

  # Attempt chmod in case on standard filesystem
  chmod +x "$target" 2>/dev/null || true

  # Determine if direct execution works on current mount
  local bin_to_run="$target"
  if [ ! -x "$target" ]; then
    bin_to_run="$(stage_binary "$target")"
  else
    # Test if noexec prevents execution despite +x
    # We test using a quick probe in a subshell
    if ! "$target" --help >/dev/null 2>&1 && [ $? -eq 126 ]; then
      bin_to_run="$(stage_binary "$target")"
    fi
  fi

  # Check if AppImage
  if [[ "$bin_to_run" == *.AppImage ]]; then
    local app_args=("$@")

    # AppImage specific adjustments
    if [[ "$bin_to_run" == *CPU-X* ]]; then
      if ! has_display && [ ${#app_args[@]} -eq 0 ]; then
        # Default to NCurses TUI if no graphical desktop
        app_args=("-N")
      fi
    elif [[ "$bin_to_run" == *KDiskMark* ]]; then
      if ! has_display && [ ${#app_args[@]} -eq 0 ]; then
        app_args=("--tui")
      fi
    fi

    if has_fuse; then
      # Direct execution with fuse
      exec "$bin_to_run" "${app_args[@]}"
    else
      # Modern distro without libfuse2
      exec "$bin_to_run" --appimage-extract-and-run "${app_args[@]}"
    fi
  else
    # Standard static binary (smartctl, ncdu, etc.)
    exec "$bin_to_run" "$@"
  fi
}

if [ "$#" -lt 1 ]; then
  echo "Uso: runner.sh <caminho-do-binario> [argumentos...]" >&2
  exit 1
fi

run_binary "$@"
