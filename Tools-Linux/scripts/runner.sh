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

is_noexec_mount() {
  local path="$1"
  local opts=""
  if command -v findmnt >/dev/null 2>&1; then
    opts="$(findmnt -no OPTIONS -T "$path" 2>/dev/null || true)"
    if [ -n "$opts" ]; then
      printf '%s\n' "$opts" | tr ',' '\n' | grep -qx "noexec"
      return $?
    fi
  fi
  return 1
}

prepare_cache_dir() {
  local candidates=()
  if [ -n "${XDG_RUNTIME_DIR:-}" ] && [ -d "$XDG_RUNTIME_DIR" ]; then
    candidates+=("$XDG_RUNTIME_DIR/sysmedic-cache-$EUID")
  fi
  candidates+=("/tmp/sysmedic-cache-$EUID")
  if [ -n "${HOME:-}" ]; then
    candidates+=("$HOME/.cache/sysmedic-$EUID")
  fi

  local dir
  for dir in "${candidates[@]}"; do
    [ ! -L "$dir" ] || continue
    mkdir -p -m 700 "$dir" 2>/dev/null || continue
    [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] || continue
    chmod 700 "$dir" 2>/dev/null || continue
    if is_noexec_mount "$dir"; then
      continue
    fi
    printf '%s' "$dir"
    return 0
  done

  echo "ERRO: Não foi possível criar um diretório de cache executável e seguro para o UID $EUID." >&2
  return 1
}

stage_binary() {
  local src="$1"
  local cachedir
  cachedir="$(prepare_cache_dir)"
  local bname
  bname="$(basename "$src")"
  local dst="$cachedir/$bname"

  # Fast copy only if dst missing, symlink, not owned by us, or src newer/different size
  local need_copy=0
  if [ ! -f "$dst" ] || [ -L "$dst" ] || [ ! -O "$dst" ] || [ "$src" -nt "$dst" ]; then
    need_copy=1
  else
    local src_sz dst_sz
    src_sz="$(stat -c '%s' "$src" 2>/dev/null || echo -1)"
    dst_sz="$(stat -c '%s' "$dst" 2>/dev/null || echo -2)"
    [ "$src_sz" != "$dst_sz" ] && need_copy=1
  fi

  if [ "$need_copy" -eq 1 ]; then
    local tmp
    tmp="$(mktemp "$cachedir/.tmp.XXXXXX")"
    cp -f "$src" "$tmp"
    chmod 700 "$tmp"
    mv -f "$tmp" "$dst"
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
  if [ ! -x "$target" ] || is_noexec_mount "$target"; then
    bin_to_run="$(stage_binary "$target")"
  elif ! command -v findmnt >/dev/null 2>&1; then
    # Fallback probe when findmnt is unavailable
    local rc=0
    "$target" --version >/dev/null 2>&1 || rc=$?
    if [ "$rc" -eq 126 ]; then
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
