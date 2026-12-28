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

SEP="-----------------------------------------------------------------"
W() { printf '  '; pad_right "$1" 19; printf ' %s\n' "$2"; }

clean_dmi() {
  local val="${1:-}"
  val="${val#"${val%%[![:space:]]*}"}"
  val="${val%"${val##*[![:space:]]}"}"
  case "${val,,}" in
    ""|"to be filled by o.e.m."|"default string"|"not specified"|"not applicable"|"none"|"system manufacturer"|"system product name"|"system version"|"o.e.m."|"oem"|"invalid"|"n/a"|"00000000"|"xxxxxxxx")
      return 0 ;;
  esac
  printf '%s' "$val"
}

generate_report() {
echo
echo "================================================================="
echo "  Relatório de Diagnóstico de Hardware e Sistema"
echo "================================================================="

OS_NAME=$( (. /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-Linux}") || uname -s )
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
SYS_VEND="$(clean_dmi "$(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || true)")"
PROD_NAME="$(clean_dmi "$(cat /sys/class/dmi/id/product_name 2>/dev/null || true)")"
BOARD_NAME="$(clean_dmi "$(cat /sys/class/dmi/id/board_name 2>/dev/null || true)")"
BIOS_VER="$(clean_dmi "$(cat /sys/class/dmi/id/bios_version 2>/dev/null || true)")"
BIOS_DATE="$(clean_dmi "$(cat /sys/class/dmi/id/bios_date 2>/dev/null || true)")"

[ -n "$SYS_VEND" ] && W "Fabricante:" "$SYS_VEND"
[ -n "$PROD_NAME" ] && W "Modelo do Produto:" "$PROD_NAME"
[ -n "$BOARD_NAME" ] && W "Placa-Mãe:" "$BOARD_NAME"
if [ -n "$BIOS_VER" ]; then
  if [ -n "$BIOS_DATE" ]; then
    W "Versão da BIOS:" "$BIOS_VER ($BIOS_DATE)"
  else
    W "Versão da BIOS:" "$BIOS_VER"
  fi
fi

echo
echo "  PROCESSADOR (CPU)"
LSCPU_OUT="$(LC_ALL=C lscpu 2>/dev/null || true)"
CPU_MODEL=""
CPU_CORES_STR=""
CPU_ARCH=""
CPU_FREQ=""
LSCPU_MAX_MHZ=""

if [ -n "$LSCPU_OUT" ]; then
  CPU_MODEL="$(printf '%s\n' "$LSCPU_OUT" | LC_ALL=C awk -F: '/^Model name:/{sub(/^[ \t]+/, "", $2); print $2; exit}' || true)"
  CPU_CORES_STR="$(printf '%s\n' "$LSCPU_OUT" | LC_ALL=C awk -F: '
    /^Core\(s\) per socket:/  { gsub(/[ \t]/, "", $2); c=$2 }
    /^Socket\(s\):/           { gsub(/[ \t]/, "", $2); s=$2 }
    /^Core\(s\) per cluster:/ { gsub(/[ \t]/, "", $2); cc=$2 }
    /^Cluster\(s\):/          { gsub(/[ \t]/, "", $2); cl=$2 }
    /^CPU\(s\):/              { gsub(/[ \t]/, "", $2); all=$2 }
    END {
      cores = "";
      if (c ~ /^[0-9]+$/ && s ~ /^[0-9]+$/) cores = c * s;
      else if (cc ~ /^[0-9]+$/ && cl ~ /^[0-9]+$/) cores = cc * cl;
      else if (c ~ /^[0-9]+$/) cores = c;
      else if (cc ~ /^[0-9]+$/) cores = cc;
      if (cores == "" && all != "") cores = all;
      if (all != "") printf "%s núcleos (%s threads)", (cores != "" ? cores : "?"), all;
    }' || true)"
  CPU_ARCH="$(printf '%s\n' "$LSCPU_OUT" | LC_ALL=C awk -F: '/^Architecture:/{sub(/^[ \t]+/, "", $2); print $2; exit}' || true)"
  LSCPU_MAX_MHZ="$(printf '%s\n' "$LSCPU_OUT" | LC_ALL=C awk -F: '/^CPU max MHz:/{sub(/^[ \t]+/, "", $2); printf "%.0f", $2; exit}' || true)"
fi

if [ -z "$CPU_MODEL" ] && [ -r /proc/cpuinfo ]; then
  CPU_MODEL="$(LC_ALL=C awk -F: '/^(model name|Hardware|Processor)[ \t]*:/{sub(/^[ \t]+/, "", $2); print $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
fi
if [ -z "$CPU_CORES_STR" ]; then
  N_THREADS="$(nproc 2>/dev/null || grep -c '^processor' /proc/cpuinfo 2>/dev/null || echo "?")"
  N_CORES=""
  if [ -r /proc/cpuinfo ]; then
    N_CORES="$(LC_ALL=C awk -F: '
      /^physical id[ \t]*:/ { gsub(/[ \t]/, "", $2); pid=$2; next }
      /^core id[ \t]*:/     { gsub(/[ \t]/, "", $2); if (pid == "") pid=0; pairs[pid ":" $2]=1; next }
      /^cpu cores[ \t]*:/   { gsub(/[ \t]/, "", $2); if (pid == "") pid=0; sock[pid]=$2; next }
      END {
        n=0; for (k in pairs) n++;
        if (n > 0) { print n; exit }
        s=0; for (p in sock) s += sock[p];
        if (s > 0) { print s; exit }
      }' /proc/cpuinfo 2>/dev/null || true)"
  fi
  CPU_CORES_STR="${N_CORES:-$N_THREADS} núcleos (${N_THREADS} threads)"
fi
[ -z "$CPU_ARCH" ] && CPU_ARCH="$ARCH"

SYS_MAX_MHZ=""
if [ -r /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq ]; then
  KHZ="$(cat /sys/devices/system/cpu/cpu0/cpufreq/cpuinfo_max_freq 2>/dev/null || true)"
  [[ "$KHZ" =~ ^[0-9]+$ ]] && SYS_MAX_MHZ="$(LC_NUMERIC=C awk -v k="$KHZ" 'BEGIN{printf "%.0f", k/1000}')"
fi
BASE_MAX_MHZ=""
if [[ "${LSCPU_MAX_MHZ:-}" =~ ^[0-9]+$ ]] && [[ "${SYS_MAX_MHZ:-}" =~ ^[0-9]+$ ]]; then
  BASE_MAX_MHZ=$(( LSCPU_MAX_MHZ >= SYS_MAX_MHZ ? LSCPU_MAX_MHZ : SYS_MAX_MHZ ))
elif [[ "${LSCPU_MAX_MHZ:-}" =~ ^[0-9]+$ ]]; then
  BASE_MAX_MHZ="$LSCPU_MAX_MHZ"
elif [[ "${SYS_MAX_MHZ:-}" =~ ^[0-9]+$ ]]; then
  BASE_MAX_MHZ="$SYS_MAX_MHZ"
fi

BOOST_MAX_MHZ=""
if [ -r /sys/devices/system/cpu/cpu0/cpufreq/amd_pstate_max_freq ]; then
  BKHZ="$(cat /sys/devices/system/cpu/cpu0/cpufreq/amd_pstate_max_freq 2>/dev/null || true)"
  [[ "$BKHZ" =~ ^[0-9]+$ ]] && BOOST_MAX_MHZ="$(LC_NUMERIC=C awk -v k="$BKHZ" 'BEGIN{printf "%.0f", k/1000}')"
fi

if [ -n "$BASE_MAX_MHZ" ]; then
  if [[ "${BOOST_MAX_MHZ:-}" =~ ^[0-9]+$ ]] && [ "$BOOST_MAX_MHZ" -gt "$(( BASE_MAX_MHZ + 50 ))" ]; then
    CPU_FREQ="${BASE_MAX_MHZ} MHz (boost até ${BOOST_MAX_MHZ} MHz)"
  else
    CPU_FREQ="${BASE_MAX_MHZ} MHz"
  fi
elif [ -n "$LSCPU_OUT" ]; then
  CPU_FREQ="$(printf '%s\n' "$LSCPU_OUT" | LC_ALL=C awk -F: '/^CPU MHz:/{sub(/^[ \t]+/, "", $2); printf "%.0f MHz", $2; exit}' || true)"
fi
if [ -z "$CPU_FREQ" ] && [ -r /proc/cpuinfo ]; then
  CPU_FREQ="$(LC_ALL=C awk -F: '/^cpu MHz[ \t]*:/{sub(/^[ \t]+/, "", $2); printf "%.0f MHz", $2; exit}' /proc/cpuinfo 2>/dev/null || true)"
fi

W "Modelo:" "${CPU_MODEL:-Desconhecido}"
W "Núcleos/Threads:" "$CPU_CORES_STR"
W "Arquitetura:" "$CPU_ARCH"
[ -n "$CPU_FREQ" ] && W "Freq. Máxima:" "$CPU_FREQ"

echo
echo "  MEMÓRIA (RAM)"
RAM_LINE=""
if command -v free >/dev/null 2>&1; then
  RAM_LINE="$(LC_ALL=C free -h 2>/dev/null | LC_ALL=C awk '/^Mem:/{avail=($7!=""?$7:$4); printf "  Total: %s | Em Uso: %s | Disponível: %s\n", $2, $3, avail}' || true)"
fi
if [ -z "$RAM_LINE" ] && [ -r /proc/meminfo ]; then
  RAM_LINE="$(LC_ALL=C awk '
    /^MemTotal:/     { tot=$2 }
    /^MemAvailable:/ { avail=$2 }
    /^MemFree:/      { free=$2 }
    END {
      if (tot > 0) {
        av = (avail > 0 ? avail : free);
        used = tot - av;
        printf "  Total: %.1fGi | Em Uso: %.1fGi | Disponível: %.1fGi\n", tot/1048576, used/1048576, av/1048576;
      }
    }' /proc/meminfo 2>/dev/null || true)"
fi
[ -n "$RAM_LINE" ] && echo "$RAM_LINE" || echo "  Informação de memória indisponível"

DMI_MEM_OUT=""
if command -v dmidecode >/dev/null 2>&1; then
  if [ "$EUID" -eq 0 ]; then
    DMI_MEM_OUT="$(LC_ALL=C dmidecode -t memory 2>/dev/null || true)"
  elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
    DMI_MEM_OUT="$(LC_ALL=C sudo -n dmidecode -t memory 2>/dev/null || true)"
  fi
fi
if [ -n "$DMI_MEM_OUT" ]; then
  printf '%s\n' "$DMI_MEM_OUT" | LC_ALL=C awk -F: '
    function flush_slot() {
      if (in_dev && size ~ /^[0-9]+/) {
        sp = (cfg_speed != "" ? cfg_speed : speed);
        loc_str = (locator != "" ? locator : "Slot");
        tp_str = (mtype != "" ? mtype : "RAM");
        sp_str = (sp != "" ? sp : "N/A");
        printf "  %s: %s, %s, %s\n", loc_str, size, tp_str, sp_str;
      }
      size=""; mtype=""; speed=""; cfg_speed=""; locator="";
    }
    /^Memory Device$/ { flush_slot(); in_dev=1; next }
    /^Handle /        { flush_slot(); in_dev=0; next }
    !in_dev           { next }
    /^[ \t]+Size:[ \t]*[0-9]+/ {
      v=$2; sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); size=v; next
    }
    /^[ \t]+Locator:[ \t]*/ {
      v=$2; sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); locator=v; next
    }
    /^[ \t]+Type:[ \t]*/ {
      v=$2; sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v);
      if (v != "Unknown" && v != "Other" && v != "") mtype=v;
      next
    }
    /^[ \t]+Speed:[ \t]*[0-9]+/ {
      v=$2; sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); speed=v; next
    }
    /^[ \t]+Configured Memory Speed:[ \t]*[0-9]+/ {
      v=$2; sub(/^[ \t]+/, "", v); sub(/[ \t]+$/, "", v); cfg_speed=v; next
    }
    END { flush_slot(); }
  ' || true
fi

echo
echo "  DISPOSITIVOS DE ARMAZENAMENTO"
if command -v lsblk >/dev/null 2>&1; then
  disks_text || true
fi

echo
echo "  PLACA DE VÍDEO (GPU)"
if command -v lspci >/dev/null 2>&1; then
  lspci 2>/dev/null | awk '/VGA|3D|Display/{sub(/^[0-9a-f:.]* /,""); print "  "$0}' || true
fi

echo
echo "  INTERFACES DE REDE"
if command -v ip >/dev/null 2>&1; then
  if ! ip -br address 2>/dev/null | awk '$1 !~ /^lo/{printf "  %-12s %-10s %s\n", $1, $2, $3}'; then
    ip -o addr show 2>/dev/null | awk '$2 !~ /^lo/ && ($3=="inet" || $3=="inet6"){printf "  %-12s %-10s %s\n", $2, $3, $4}' || true
  fi
fi

echo
echo "  SENSORES DE HARDWARE DETECTADOS"
if [ -d /sys/class/hwmon ]; then
  for d in /sys/class/hwmon/hwmon*; do
    [ -f "$d/name" ] || continue
    printf '  %-20s (%s)\n' "$(cat "$d/name" 2>/dev/null || echo "desconhecido")" "${d##*/}"
  done
fi

echo "$SEP"
[ -n "$OUT" ] && echo "  Relatório salvo em: $OUT"
echo "================================================================="
}

if [ -n "$OUT" ]; then
  generate_report | tee "$OUT"
else
  generate_report
fi

if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi