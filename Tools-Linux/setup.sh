#!/usr/bin/env bash
# setup.sh — Baixa as ferramentas portáteis Linux para o pendrive ou sistema.
#
# Execute a partir de qualquer máquina Linux com acesso à internet:
#     bash setup.sh
# Opções:
#     --force             Forçar download novamente de todas as ferramentas
#     --allow-unverified  Permitir download sem hash SHA-256 conhecido (não recomendado)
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
ALLOW_UNVERIFIED=0

for arg in "$@"; do
  case "$arg" in
    --force) FORCE=1 ;;
    --allow-unverified) ALLOW_UNVERIFIED=1 ;;
    -h|--help)
      echo "Uso: bash setup.sh [--force] [--allow-unverified]"
      exit 0
      ;;
    *)
      echo "ERRO: opção desconhecida: $arg" >&2
      exit 1
      ;;
  esac
done

has() { command -v "$1" >/dev/null 2>&1; }

say()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
note() { printf '\033[1;33m ! \033[0m %s\n' "$*"; }
err()  { printf '\033[1;31m[ERRO]\033[0m %s\n' "$*" >&2; }

ARCH="$(uname -m)"
if [ "$ARCH" != "x86_64" ]; then
  note "Arquitetura '$ARCH' detectada: os binários portáteis pré-compilados são x86_64-only."
  note "Os módulos nativos do SysMedic (diagnóstico, sensores, rede, bateria, laudos) funcionam normalmente em $ARCH."
  exit 0
fi

TMP_PATHS=()
cleanup_tmp() {
  local p
  for p in "${TMP_PATHS[@]:-}"; do
    [ -n "$p" ] && rm -rf "$p" 2>/dev/null || true
  done
}
trap cleanup_tmp EXIT INT TERM

register_tmp() {
  TMP_PATHS+=("$1")
}

dl() {
  local url="$1" out="$2"
  if has curl; then
    curl -fsSL --retry 3 -o "$out" "$url"
  elif has wget; then
    wget -q -O "$out" "$url"
  else
    err "curl ou wget é necessário para baixar os arquivos."
    return 1
  fi
}

fetch() {
  local url="$1"
  if has curl; then
    curl -fsSL "$url"
  elif has wget; then
    wget -qO- "$url"
  else
    err "curl ou wget é necessário."
    return 1
  fi
}

verify_elf() {
  local file="$1"
  [ -s "$file" ] || return 1
  local magic=""
  if has od; then
    magic="$(od -An -tx1 -N4 "$file" 2>/dev/null | tr -d ' \t\r\n')"
  elif has head; then
    local b=""
    b="$(head -c 4 "$file" 2>/dev/null | tr -d '\0')" || true
    [ "$b" = $'\x7fELF' ] && magic="7f454c46"
  fi
  [ "$magic" = "7f454c46" ]
}

compute_sha256() {
  local file="$1"
  if has sha256sum; then
    sha256sum "$file" | awk '{print tolower($1)}'
  elif has shasum; then
    shasum -a 256 "$file" | awk '{print tolower($1)}'
  else
    return 1
  fi
}

verify_sha256() {
  local file="$1" expected="${2,,}"
  expected="${expected#sha256:}"
  if [ -z "$expected" ]; then
    if [ "$ALLOW_UNVERIFIED" = "1" ]; then
      note "SHA-256 indisponível; prosseguindo por --allow-unverified."
      return 0
    fi
    err "SHA-256 esperado ausente para $(basename "$file"). Use --allow-unverified para ignorar."
    return 1
  fi
  local actual=""
  if ! actual="$(compute_sha256 "$file")"; then
    err "sha256sum ou shasum é necessário para verificar integridade."
    return 1
  fi
  if [ "$actual" != "$expected" ]; then
    err "Falha na verificação SHA-256 de $(basename "$file")!"
    err "  Esperado: $expected"
    err "  Obtido:   $actual"
    return 1
  fi
  return 0
}

# Consulta única à API do GitHub e extrai "url<TAB>sha256" do asset cujo nome casa com $regex.
latest_asset_info() {
  local repo="$1" regex="$2"
  local json=""
  json="$(fetch "https://api.github.com/repos/$repo/releases/latest" 2>/dev/null || true)"
  if ! printf '%s' "$json" | grep -q '"browser_download_url"'; then
    json="$(fetch "https://api.github.com/repos/$repo/releases?per_page=1" 2>/dev/null || true)"
  fi
  [ -n "$json" ] || return 1

  if has python3; then
    python3 - "$regex" "$json" <<'PY'
import json, re, sys
pat = re.compile(sys.argv[1])
try:
    data = json.loads(sys.argv[2])
except Exception:
    sys.exit(1)
if isinstance(data, list):
    data = data[0] if data else {}
for asset in data.get("assets", []):
    name = asset.get("name", "")
    if pat.search(name):
        url = asset.get("browser_download_url", "")
        digest = asset.get("digest") or ""
        if digest.startswith("sha256:"):
            digest = digest.split(":", 1)[1]
        if url:
            print(f"{url}\t{digest}")
            sys.exit(0)
sys.exit(1)
PY
    return $?
  fi

  # Fallback awk puro (sem python3): suporta JSON indentado ou minificado
  printf '%s' "$json" | awk -v re="$regex" '
    BEGIN { RS="\\{"; url=""; digest=""; matched=0 }
    {
      u=""; d=""; n=""
      if (match($0, /"name"[[:space:]]*:[[:space:]]*"[^"]+"/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^"name"[[:space:]]*:[[:space:]]*"/, "", s)
        sub(/"$/, "", s)
        n = s
      }
      if (match($0, /"browser_download_url"[[:space:]]*:[[:space:]]*"[^"]+"/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^"browser_download_url"[[:space:]]*:[[:space:]]*"/, "", s)
        sub(/"$/, "", s)
        u = s
      }
      if (match($0, /"digest"[[:space:]]*:[[:space:]]*"sha256:[0-9a-fA-F]+"/)) {
        s = substr($0, RSTART, RLENGTH)
        sub(/^"digest"[[:space:]]*:[[:space:]]*"sha256:/, "", s)
        sub(/"$/, "", s)
        d = s
      }
      if (n != "" && u != "" && n ~ re) {
        print u "\t" d
        matched=1
        exit 0
      }
    }
    END { if (!matched) exit 1 }
  '
}

mkdir -p "$TOOLS"
FAILURES=0

get_appimage() {
  local name="$1" dest="$2" oname="$3" url="$4" expected_sha="$5"
  mkdir -p "$dest"
  local final="$dest/$oname"
  if [ -f "$final" ] && [ "$FORCE" = "0" ]; then
    if verify_elf "$final"; then
      say "$name já está presente, ignorando. (--force para baixar novamente)"
      return 0
    fi
    note "$name existente está corrompido ou incompleto; baixando novamente..."
  fi

  local tmp="$dest/.${oname}.tmp.$$"
  register_tmp "$tmp"
  say "Baixando $name..."
  if ! dl "$url" "$tmp"; then
    err "Falha ao baixar $name ($url)"
    rm -f "$tmp"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  if ! verify_sha256 "$tmp" "$expected_sha"; then
    rm -f "$tmp"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  if ! verify_elf "$tmp"; then
    err "$name baixado não é um executável ELF válido."
    rm -f "$tmp"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  chmod +x "$tmp" 2>/dev/null || true
  mv -f "$tmp" "$final"
  say "  -> $final (verificado)"
  return 0
}

# ---------------------------------------------------------------- CPU-X
CPUX_FB_URL="https://github.com/TheTumultuousUnicornOfDarkness/CPU-X/releases/download/v5.4.1/CPU-X-5.4.1-x86_64.AppImage"
CPUX_FB_SHA="a05e4a7e3bd62afb900c9d3b5d6db8abb3e692e817465730773ed831d02118b2"
URL=""; SHA=""
if INFO="$(latest_asset_info "TheTumultuousUnicornOfDarkness/CPU-X" 'x86_64\.AppImage$' || true)" && [ -n "$INFO" ]; then
  URL="${INFO%%$'\t'*}"
  SHA="${INFO#*$'\t'}"
  [ "$SHA" = "$URL" ] && SHA=""
fi
if [ -z "$URL" ]; then
  note "Não foi possível consultar a última versão de CPU-X; usando release pinada verificada."
  URL="$CPUX_FB_URL"
  SHA="$CPUX_FB_SHA"
fi
get_appimage "CPU-X" "$TOOLS/CPU-X" "CPU-X-x86_64.AppImage" "$URL" "$SHA" || true

# --------------------------------------------------------------- KDiskMark
KDM_FB_URL="https://github.com/JonMagon/KDiskMark/releases/download/3.3.0/KDiskMark-3.3.0-fio-3.42-x86_64.AppImage"
KDM_FB_SHA="d543931239fcaef6deb0edd3b6415a844898875d58ea6632a21f8d1cbaa2d2f9"
URL=""; SHA=""
if INFO="$(latest_asset_info "JonMagon/KDiskMark" 'x86_64\.AppImage$' || true)" && [ -n "$INFO" ]; then
  URL="${INFO%%$'\t'*}"
  SHA="${INFO#*$'\t'}"
  [ "$SHA" = "$URL" ] && SHA=""
fi
if [ -z "$URL" ]; then
  note "Não foi possível consultar a última versão de KDiskMark; usando release pinada verificada."
  URL="$KDM_FB_URL"
  SHA="$KDM_FB_SHA"
fi
get_appimage "KDiskMark" "$TOOLS/KDiskMark" "KDiskMark-x86_64.AppImage" "$URL" "$SHA" || true

# ------------------------------------------------- smartctl (static build)
install_smartctl() {
  local tgt="$TOOLS/SmartCtl"
  local final="$tgt/smartctl"
  mkdir -p "$tgt"
  if [ -f "$final" ] && [ "$FORCE" = "0" ] && verify_elf "$final"; then
    say "smartctl já está presente, ignorando. (--force para baixar novamente)"
    return 0
  fi

  local fb_url="https://github.com/smartmontools/smartmontools-builds/releases/download/smartmontools-8.0-674-g6771be608a56/smartmontools-ubuntu-x86_64-static-8.0-674-g6771be608a56.tar.gz"
  local fb_sha="252b35f94c5d2ebe33bf2caaa4ce9fefd63d9bbe39b2624d2d6678cd59b31796"
  local url="" sha="" info=""
  if info="$(latest_asset_info "smartmontools/smartmontools-builds" 'smartmontools-(linux|ubuntu)-x86_64-static-.*\.tar\.gz$' || true)" && [ -n "$info" ]; then
    url="${info%%$'\t'*}"
    sha="${info#*$'\t'}"
    [ "$sha" = "$url" ] && sha=""
  fi
  if [ -z "$url" ]; then
    note "Não foi possível consultar a última versão de smartctl; usando release pinada verificada."
    url="$fb_url"
    sha="$fb_sha"
  fi

  local tdir
  tdir="$(mktemp -d "$tgt/.tmp.XXXXXX")"
  register_tmp "$tdir"
  local tgz="$tdir/smartmontools-static.tar.gz"

  say "Baixando smartctl (binário estático smartmontools)..."
  if ! dl "$url" "$tgz"; then
    err "Falha ao baixar smartctl ($url)"
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  if ! verify_sha256 "$tgz" "$sha"; then
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi

  mkdir -p "$tdir/extract"
  if ! tar -xzf "$tgz" -C "$tdir/extract"; then
    err "Falha ao extrair arquivo do smartctl."
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi

  local found=""
  found="$(find "$tdir/extract" -type f -name smartctl | head -n 1 || true)"
  if [ -z "$found" ] || ! verify_elf "$found"; then
    err "Binário smartctl válido não encontrado no pacote extraído."
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  strip -s "$found" 2>/dev/null || true
  chmod +x "$found" 2>/dev/null || true
  mv -f "$found" "$final"
  rm -rf "$tdir"
  say "  -> $final (binário estático verificado)"
  return 0
}
install_smartctl || true

# -------------------------------------------------------------------- ncdu
install_ncdu() {
  local tgt="$TOOLS/ncdu"
  local final="$tgt/ncdu"
  mkdir -p "$tgt"
  if [ -f "$final" ] && [ "$FORCE" = "0" ] && verify_elf "$final"; then
    say "ncdu já está presente, ignorando. (--force para baixar novamente)"
    return 0
  fi

  local url="https://dev.yorhel.nl/download/ncdu-linux-x86_64-1.16.tar.gz"
  local sha="20f041000f2f4909d3559ad76a769ab74b6849dd8093c8f29e037ebfc5a96c5d"
  local tdir
  tdir="$(mktemp -d "$tgt/.tmp.XXXXXX")"
  register_tmp "$tdir"
  local tgz="$tdir/ncdu.tar.gz"

  say "Baixando ncdu..."
  if ! dl "$url" "$tgz"; then
    err "Falha ao baixar ncdu ($url)"
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  if ! verify_sha256 "$tgz" "$sha"; then
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi

  mkdir -p "$tdir/extract"
  if ! tar -xzf "$tgz" -C "$tdir/extract"; then
    err "Falha ao extrair arquivo do ncdu."
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi

  local found=""
  found="$(find "$tdir/extract" -type f -name ncdu | head -n 1 || true)"
  if [ -z "$found" ] || ! verify_elf "$found"; then
    err "Binário ncdu válido não encontrado no pacote extraído."
    rm -rf "$tdir"
    FAILURES=$(( FAILURES + 1 ))
    return 1
  fi
  chmod +x "$found" 2>/dev/null || true
  mv -f "$found" "$final"
  rm -rf "$tdir"
  say "  -> $final (verificado)"
  return 0
}
install_ncdu || true

# ------------------------------------------------------------ permissions
say "Garantindo permissões de execução..."
find "$BASE" -type f \( -name '*.sh' -o -name 'ncdu' -o -name 'smartctl' -o -name '*.AppImage' \) -exec chmod +x {} + 2>/dev/null || true

if [ "$FAILURES" -gt 0 ]; then
  err "Concluído com $FAILURES falha(s) no download/verificação de ferramentas."
  exit 1
fi

say "Configuração concluída. Todas as ferramentas portáteis estão prontas em $TOOLS."
