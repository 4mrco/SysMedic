#!/usr/bin/env bash
# setup.sh — Baixa as ferramentas portáteis Linux para o pendrive ou sistema.
#
# Execute a partir de qualquer máquina Linux com acesso à internet:
#     bash setup.sh
# Opcional: forçar download novamente de tudo:
#     bash setup.sh --force
#
# Ferramentas baixadas (todas portáteis, nada é instalado no sistema hospedeiro):
#   CPU-X        -> Equivalente ao CPU-Z          (AppImage, ~26 MB)
#   KDiskMark    -> Equivalente ao CrystalDiskMark(AppImage, ~47 MB)
#   smartctl     -> Equivalente ao CrystalDiskInfo(smartmontools estático, ~2.2 MB)
#   ncdu         -> Equivalente ao WizTree        (binário estático, ~400 KB)

set -euo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLS="$BASE/tools"
FORCE=0
[ "${1:-}" = "--force" ] && FORCE=1

has() { command -v "$1" >/dev/null 2>&1; }

say()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
note() { printf '\033[1;33m ! \033[0m %s\n' "$*"; }

dl() {
  local url="$1" out="$2"
  if has curl; then
    curl -fsSL --retry 3 -o "$out" "$url"
  elif has wget; then
    wget -q -O "$out" "$url"
  else
    echo "ERRO: curl ou wget é necessário para baixar os arquivos." >&2
    exit 1
  fi
}

fetch() {
  local url="$1"
  if has curl; then curl -fsSL "$url"
  elif has wget; then wget -qO- "$url"
  else echo "ERRO: curl ou wget é necessário." >&2; exit 1; fi
}

latest_asset() {
  local repo="$1" match="$2" api
  api="https://api.github.com/repos/$repo/releases/latest"
  fetch "$api" 2>/dev/null | grep -qE '"browser_download_url"' || api="https://api.github.com/repos/$repo/releases?per_page=1"
  fetch "$api" \
    | grep -oE '"browser_download_url": "[^"]*"' \
    | sed -E 's/.*"([^"]*)"/\1/' \
    | grep -F -- "$match" | grep -v '\.sig$' | head -1
}

mkdir -p "$TOOLS"

get() {
  local name="$1" dest="$2" oname="$3" url="$4"
  mkdir -p "$dest"
  if [ -f "$dest/$oname" ] && [ "$FORCE" = "0" ]; then
    say "$name já está presente, ignorando. (--force para baixar novamente)"
    return 0
  fi
  say "Baixando $name..."
  dl "$url" "$dest/$oname"
  say "  -> $dest/$oname"
}

# ---------------------------------------------------------------- CPU-X
URL=$(latest_asset "TheTumultuousUnicornOfDarkness/CPU-X" "-x86_64.AppImage" || true)
if [ -z "$URL" ]; then
  note "Não foi possível consultar a última versão de CPU-X; usando URL de fallback."
  URL="https://github.com/TheTumultuousUnicornOfDarkness/CPU-X/releases/download/v5.4.0/CPU-X-5.4.0-x86_64.AppImage"
fi
get "CPU-X" "$TOOLS/CPU-X" "CPU-X-x86_64.AppImage" "$URL"

# --------------------------------------------------------------- KDiskMark
URL=$(latest_asset "JonMagon/KDiskMark" "x86_64.AppImage" || true)
if [ -z "$URL" ]; then
  note "Não foi possível consultar a última versão de KDiskMark; usando URL de fallback."
  URL="https://github.com/JonMagon/KDiskMark/releases/download/3.3.0/KDiskMark-3.3.0-fio-3.42-x86_64.AppImage"
fi
get "KDiskMark" "$TOOLS/KDiskMark" "KDiskMark-x86_64.AppImage" "$URL"

# ------------------------------------------------- smartctl (static build)
if [ -x "$TOOLS/SmartCtl/smartctl" ] && [ "$FORCE" = "0" ]; then
  say "smartctl já está presente, ignorando. (--force para baixar novamente)"
else
  URL=$(latest_asset "smartmontools/smartmontools-builds" "smartmontools-linux-x86_64-static-" || true)
  if [ -n "$URL" ]; then
    say "Baixando smartctl (binário estático smartmontools)..."
    TGT="$TOOLS/SmartCtl"
    mkdir -p "$TGT"
    dl "$URL" "$TGT/smartmontools-static.tar.gz"
    # Extrair apenas o executável do smartctl
    tar -xzf "$TGT/smartmontools-static.tar.gz" -C "$TGT" --strip-components=4 usr/local/sbin/smartctl 2>/dev/null || \
      tar -xzf "$TGT/smartmontools-static.tar.gz" -C "$TGT"
    if [ -f "$TGT/usr/local/sbin/smartctl" ]; then
      mv "$TGT/usr/local/sbin/smartctl" "$TGT/smartctl"
      rm -rf "$TGT/usr"
    fi
    strip -s "$TGT/smartctl" 2>/dev/null || true
    rm -f "$TGT/smartmontools-static.tar.gz"
    say "  -> $TGT/smartctl (binário estático otimizado)"
  else
    note "Não foi possível baixar smartctl; verifique sua conexão de rede."
  fi
fi

# -------------------------------------------------------------------- ncdu
if [ -x "$TOOLS/ncdu/ncdu" ] && [ "$FORCE" = "0" ]; then
  say "ncdu já está presente, ignorando. (--force para baixar novamente)"
else
  say "Baixando ncdu..."
  URL="https://dev.yorhel.nl/download/ncdu-linux-x86_64-1.16.tar.gz"
  mkdir -p "$TOOLS/ncdu"
  dl "$URL" "$TOOLS/ncdu/ncdu.tar.gz"
  tar -xzf "$TOOLS/ncdu/ncdu.tar.gz" -C "$TOOLS/ncdu"
  rm -f "$TOOLS/ncdu/ncdu.tar.gz"
  say "  -> $TOOLS/ncdu/ncdu"
fi

# ------------------------------------------------------------ permissions
say "Garantindo permissões de execução..."
find "$BASE" -type f \( -name '*.sh' -o -name 'ncdu' -o -name 'smartctl' -o -name '*.AppImage' \) -exec chmod +x {} + 2>/dev/null || true

say "Configuração concluída. Todas as ferramentas portáteis estão prontas em $TOOLS."