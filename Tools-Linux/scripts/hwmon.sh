#!/usr/bin/env bash
# hwmon.sh — Monitoramento de temperaturas, ventoinhas e tensões (Equivalente HWMonitor)
# Uso:
#   bash hwmon.sh        (captura instantânea única)
#   bash hwmon.sh -w     (modo contínuo ao vivo a cada 2s, 'q' ou Ctrl+C para sair)

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

LIVE=0
for arg in "$@"; do
  if [ "$arg" = "-w" ] || [ "$arg" = "--watch" ]; then
    LIVE=1
  fi
done

# Read direct from sysfs fallback
show_sysfs() {
  local found=0
  for h in /sys/class/hwmon/hwmon*; do
    [ -d "$h" ] || continue
    local chip_name="unknown"
    if [ -f "$h/name" ]; then
      chip_name="$(cat "$h/name" 2>/dev/null || true)"
      [ -n "$chip_name" ] || chip_name="unknown"
    fi
    printf '\033[1;36m## %s (%s)\033[0m\n' "$chip_name" "${h##*/}"

    for f in "$h"/*_input; do
      [ -e "$f" ] || continue
      local base="${f%_input}"
      local v="" label="" unit=""
      v="$(cat "$f" 2>/dev/null || true)"
      [[ "$v" =~ ^-?[0-9]+$ ]] || continue

      if [ -f "${base}_label" ]; then
        label="$(cat "${base}_label" 2>/dev/null || true)"
      fi
      [ -n "$label" ] || label="$(basename "$base")"

      case "$base" in
        *temp*) unit="°C";  v=$(LC_NUMERIC=C awk -v x="$v" 'BEGIN{printf "%.1f", x/1000}') ;;
        *fan*)  unit="RPM"; v=$(LC_NUMERIC=C awk -v x="$v" 'BEGIN{printf "%.0f", x}') ;;
        *in*)   unit="V";   v=$(LC_NUMERIC=C awk -v x="$v" 'BEGIN{printf "%.3f", x/1000}') ;;
        *power*)unit="W";   v=$(LC_NUMERIC=C awk -v x="$v" 'BEGIN{printf "%.1f", x/1000000}') ;;
        *curr*) unit="A";   v=$(LC_NUMERIC=C awk -v x="$v" 'BEGIN{printf "%.2f", x/1000}') ;;
        *)      unit="" ;;
      esac

      printf '  '
      pad_right "$label" 26
      printf ' %s %s\n' "$v" "$unit"
      found=1
    done
    echo
  done

  if [ "$found" -eq 0 ]; then
    echo "Nenhum sensor hwmon legível encontrado em /sys/class/hwmon."
    echo "Dica: A máquina pode necessitar de módulos de kernel (ex: coretemp, k10temp, nct6775)."
  fi
}

echo
echo "================================================================="
echo "  Sensores de Hardware: Temperaturas, Ventoinhas e Tensões"
echo "================================================================="
echo

# Caminho principal: utilitário 'sensors' (lm-sensors)
if command -v sensors >/dev/null 2>&1; then
  if [ "$LIVE" -eq 1 ]; then
    if command -v watch >/dev/null 2>&1; then
      rc=0
      watch -n 2 -c sensors || rc=$?
      [ "$rc" -eq 130 ] && exit 0
      exit "$rc"
    else
      trap 'exit 0' INT TERM
      while true; do
        clear
        printf 'Sensores em tempo real (Ctrl+C para retornar) — %s\n\n' "$(date '+%H:%M:%S')"
        sensors
        sleep 2
      done
    fi
  else
    sensors
    if [ -t 0 ] && [ -t 1 ]; then
      pause_prompt
    fi
    exit 0
  fi
fi

# Caminho alternativo: sysfs direto do Linux (/sys/class/hwmon)
if [ "$LIVE" -eq 1 ]; then
  trap 'exit 0' INT TERM
  while true; do
    clear
    printf 'Sensores sysfs em tempo real (Ctrl+C para retornar) — %s\n\n' "$(date '+%H:%M:%S')"
    show_sysfs
    sleep 2
  done
else
  show_sysfs
  if [ -t 0 ] && [ -t 1 ]; then
    pause_prompt
  fi
fi