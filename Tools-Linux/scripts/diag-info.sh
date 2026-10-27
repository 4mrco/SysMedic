#!/usr/bin/env bash
# diag-info.sh — Relatório geral de hardware e sistema (Equivalente AIDA64 Informações)
# Uso:
#   bash diag-info.sh            (relatório na tela)
#   bash diag-info.sh -o out.txt (salvar relatório em arquivo)

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

OUT=""
if [ "${1:-}" = "-o" ] && [ -n "${2:-}" ]; then
  OUT="$2"
  shift 2
fi

[ -n "$OUT" ] && exec > >(tee "$OUT") 2>&1

SEP="-----------------------------------------------------------------"
W() { printf '  %-18s %s\n' "$1" "$2"; }

echo
echo "================================================================="
echo "  Relatório de Diagnóstico de Hardware e Sistema"
echo "================================================================="

OS_NAME=$(. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-Linux}")
KERN=$(uname -r)
ARCH=$(uname -m)
HOST=$(uname -n)
DATE_STR=$(date '+%d/%m/%Y %H:%M:%S')

echo "  Computador: $HOST"
echo "  Sistema:    $OS_NAME"
echo "  Kernel:     $KERN ($ARCH)"
echo "  Data/Hora:  $DATE_STR"
echo "$SEP"

# Placa-mãe e BIOS a partir do DMI sysfs (funciona sem root!)
echo "  SISTEMA E PLACA-MÃE"
SYS_VEND="$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)"
PROD_NAME="$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)"
BOARD_NAME="$(cat /sys/class/dmi/id/board_name 2>/dev/null || true)"
BIOS_VER="$(cat /sys/class/dmi/id/bios_version 2>/dev/null || true)"
BIOS_DATE="$(cat /sys/class/dmi/id/bios_date 2>/dev/null || true)"

[ -n "$SYS_VEND" ] && W "Fabricante:" "$SYS_VEND"
[ -n "$PROD_NAME" ] && W "Modelo do Produto:" "$PROD_NAME"
[ -n "$BOARD_NAME" ] && W "Placa-Mãe:" "$BOARD_NAME"
[ -n "$BIOS_VER" ] && W "Versão da BIOS:" "$BIOS_VER ($BIOS_DATE)"

echo
echo "  PROCESSADOR (CPU)"
if command -v lscpu >/dev/null 2>&1; then
  W "Modelo:" "$(lscpu | awk -F: '/^Model name/{sub(/^[ \t]+/, "", $2); print $2; exit}')"
  W "Núcleos/Threads:" "$(lscpu | awk -F: '/^Core\(s\) per socket/{c=$2} /^Thread\(s\) per core/{t=$2} /^CPU\(s\):/{all=$2} END{gsub(/[ \t]/,"",c); gsub(/[ \t]/,"",t); gsub(/[ \t]/,"",all); printf "%s núcleos (%s threads)", c, all}')"
  W "Arquitetura:" "$(lscpu | awk -F: '/^Architecture/{sub(/^[ \t]+/, "", $2); print $2; exit}')"
  W "Freq. Máxima:" "$(lscpu | awk -F: '/^CPU max MHz/{sub(/^[ \t]+/, "", $2); printf "%.0f MHz\n", $2; exit}')"
else
  W "Modelo:" "$(awk -F: '/^model name/{print $2; exit}' /proc/cpuinfo 2>/dev/null || echo "Desconhecido")"
fi

echo
echo "  MEMÓRIA (RAM)"
if command -v free >/dev/null 2>&1; then
  free -h | awk 'NR==1{next} /^Mem:/{printf "  Total: %s | Em Uso: %s | Disponível: %s\n", $2, $3, $7}'
fi
if [ "$EUID" -eq 0 ] && command -v dmidecode >/dev/null 2>&1; then
  dmidecode -t memory 2>/dev/null | awk -F: '
    /Size: [0-9]+/ { size=$2 }
    /Type: DDR/ { type=$2 }
    /Speed: [0-9]+/ { speed=$2; printf "  Slot: %s, %s, %s\n", size, type, speed }
  ' || true
fi

echo
echo "  DISPOSITIVOS DE ARMAZENAMENTO"
if command -v lsblk >/dev/null 2>&1; then
  disks_text
fi

echo
echo "  PLACA DE VÍDEO (GPU)"
if command -v lspci >/dev/null 2>&1; then
  lspci | awk '/VGA|3D|Display/{sub(/^[0-9a-f:.]* /,""); print "  "$0}'
fi

echo
echo "  INTERFACES DE REDE"
if command -v ip >/dev/null 2>&1; then
  ip -br address 2>/dev/null | awk '$1 !~ /^lo/{printf "  %-12s %-10s %s\n", $1, $2, $3}'
fi

echo
echo "  SENSORES DE HARDWARE DETECTADOS"
if [ -d /sys/class/hwmon ]; then
  for d in /sys/class/hwmon/hwmon*; do
    [ -f "$d/name" ] || continue
    printf '  %-20s (%s)\n' "$(cat "$d/name" 2>/dev/null)" "${d##*/}"
  done
fi

echo "$SEP"
[ -n "$OUT" ] && echo "  Relatório salvo em: $OUT"
echo "================================================================="

if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi