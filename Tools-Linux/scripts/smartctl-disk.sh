#!/usr/bin/env bash
# smartctl-disk.sh — Executa diagnóstico de integridade S.M.A.R.T. em um disco
# Uso:
#   bash smartctl-disk.sh              (selecionador interativo)
#   bash smartctl-disk.sh /dev/sda
#   bash smartctl-disk.sh sda

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BIN="$ROOT/tools/SmartCtl/smartctl"

source "$HERE/helpers.sh"

DEV="${1:-}"

if [ -z "$DEV" ]; then
  DEV=$(pick_disk "Selecione o disco para verificar a saúde S.M.A.R.T." 0) || { echo "Operação cancelada."; exit 0; }
fi

case "$DEV" in
  /dev/*) : ;;
  *) DEV="/dev/$DEV" ;;
esac

if [ ! -b "$DEV" ]; then
  echo "ERRO: O dispositivo '$DEV' não existe ou não é um dispositivo de bloco." >&2
  exit 1
fi

SMART_RUN() {
  run_as_root bash "$ROOT/scripts/runner.sh" "$BIN" "$@"
}

echo
echo "================================================================="
echo "  Diagnóstico de Saúde S.M.A.R.T.: $DEV"
echo "================================================================="

# Sondar dispositivo e verificar se -d sat é necessário para bridges USB
EXTRA_ARGS=()
PROBE_OUT=$(SMART_RUN -i "$DEV" 2>&1 || true)
if echo "$PROBE_OUT" | grep -qE "Unknown USB bridge|Please specify device type"; then
  echo "  (Controlador de bridge USB detectado. Utilizando modo de tradução SAT: -d sat)"
  EXTRA_ARGS=("-d" "sat")
  PROBE_OUT=$(SMART_RUN "${EXTRA_ARGS[@]}" -i "$DEV" 2>&1 || true)
fi

echo
echo "--- Identificação do Dispositivo ---"
echo "$PROBE_OUT" | grep -E 'Model Family|Device Model|Model Number|Serial Number|LU WWN|Firmware Version|User Capacity|Rotation Rate|Form Factor|Transport protocol' || echo "$PROBE_OUT" | head -15

echo
echo "--- Avaliação Geral de Saúde ---"
HEALTH_OUT=$(SMART_RUN "${EXTRA_ARGS[@]}" -H "$DEV" 2>&1 || true)
if echo "$HEALTH_OUT" | grep -qE "PASSED|OK"; then
  printf '\033[1;32m  >>> RESULTADO: SAUDÁVEL / APROVADO <<<\033[0m\n'
elif echo "$HEALTH_OUT" | grep -qE "FAILED|FAIL"; then
  printf '\033[1;31m  >>> RESULTADO: ALERTA / DISCO REPORTANDO FALHA <<<\033[0m\n'
else
  printf '  >>> Avaliação: <<<\n'
fi
echo "$HEALTH_OUT" | grep -E 'SMART overall-health|SMART Health Status|result:' || echo "$HEALTH_OUT"

echo
echo "--- Métricas Principais de Saúde e Vida Útil ---"
ATTR_OUT=$(SMART_RUN "${EXTRA_ARGS[@]}" -A "$DEV" 2>&1 || true)

# If NVMe drive
if echo "$DEV" | grep -q "nvme"; then
  echo "$ATTR_OUT" | grep -E 'Temperature|Available Spare|Percentage Used|Data Units Read|Data Units Written|Host Read|Host Write|Power Cycles|Power On Hours|Unsafe Shutdowns|Media and Data Integrity Errors|Error Information' || echo "$ATTR_OUT"
else
  # ATA / SATA drive attributes table
  if echo "$ATTR_OUT" | grep -q "ATTRIBUTE_NAME"; then
    echo "$ATTR_OUT" | awk '
      /ID# ATTRIBUTE_NAME/ { print "  "$0; next }
      /Raw_Read_Error_Rate|Reallocated_Sector_Ct|Power_On_Hours|Power_Cycle_Count|Wear_Leveling_Count|Temperature_Celsius|Current_Pending_Sector|Offline_Uncorrectable|CRC_Error_Count|Total_LBAs_Written/ {
        print "  "$0
      }
    '
  else
    echo "$ATTR_OUT" | head -30
  fi
fi

echo
echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi
