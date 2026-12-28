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

# Executa coleta única (-i -H -A) em uma única elevação de privilégio (evita múltiplos prompts pkexec)
SMART_RC=0
SMART_RAW="$(run_as_root bash -c '
  runner="$1"; bin="$2"; dev="$3"
  rc=0
  out="$(bash "$runner" "$bin" -i -H -A "$dev" 2>&1)" || rc=$?
  if printf "%s\n" "$out" | grep -qiE "Unknown USB bridge|Please specify device type|Unable to detect device type"; then
    for dtype in sat sntjmicron sntrealtek sntasmedia; do
      rc2=0
      out2="$(bash "$runner" "$bin" -d "$dtype" -i -H -A "$dev" 2>&1)" || rc2=$?
      if ! printf "%s\n" "$out2" | grep -qiE "Unknown USB bridge|Please specify device type|Unable to detect device type|Open device.*failed"; then
        printf "__SYSMEDIC_DTYPE__=%s\n%s\n" "$dtype" "$out2"
        exit "$rc2"
      fi
    done
  fi
  printf "%s\n" "$out"
  exit "$rc"
' _ "$ROOT/scripts/runner.sh" "$BIN" "$DEV" 2>&1)" || SMART_RC=$?

DETECTED_DTYPE=""
SMART_OUT="$SMART_RAW"
case "$SMART_RAW" in
  __SYSMEDIC_DTYPE__=*)
    DETECTED_DTYPE="${SMART_RAW%%$'\n'*}"
    DETECTED_DTYPE="${DETECTED_DTYPE#__SYSMEDIC_DTYPE__=}"
    SMART_OUT="${SMART_RAW#*$'\n'}"
    echo "  (Bridge USB detectada. Modo de tradução utilizado: -d $DETECTED_DTYPE)"
    ;;
esac

echo
echo "--- Identificação do Dispositivo ---"
printf '%s\n' "$SMART_OUT" | grep -E 'Model Family|Device Model|Model Number|Serial Number|LU WWN|Firmware Version|User Capacity|Rotation Rate|Form Factor|Transport protocol|NVMe Version' || printf '%s\n' "$SMART_OUT" | head -15

echo
echo "--- Avaliação Geral de Saúde ---"
if printf '%s\n' "$SMART_OUT" | grep -qiE "Permission denied|No medium found|Open device.*failed|Unknown USB bridge|Unable to detect device type|Please specify device type"; then
  printf '\033[1;33m  >>> RESULTADO: NÃO TESTADO / SEM ACESSO AO DISPOSITIVO (código %d) <<<\033[0m\n' "$SMART_RC"
elif printf '%s\n' "$SMART_OUT" | grep -qE "SMART overall-health self-assessment test result:[[:space:]]*PASSED|SMART Health Status:[[:space:]]*OK" && ! (( SMART_RC & 8 )); then
  printf '\033[1;32m  >>> RESULTADO: SAUDÁVEL / APROVADO <<<\033[0m\n'
elif printf '%s\n' "$SMART_OUT" | grep -qE "SMART overall-health self-assessment test result:[[:space:]]*FAILED|SMART Health Status:.*(FAILED|FAILING|BAD)" || (( SMART_RC & 8 )); then
  printf '\033[1;31m  >>> RESULTADO: ALERTA / DISCO REPORTANDO FALHA <<<\033[0m\n'
else
  printf '  >>> Avaliação (código %d): <<<\n' "$SMART_RC"
fi
printf '%s\n' "$SMART_OUT" | grep -E 'SMART overall-health|SMART Health Status|result:' || printf '%s\n' "$SMART_OUT" | tail -10

echo
echo "--- Métricas Principais de Saúde e Vida Útil ---"
if printf '%s\n' "$SMART_OUT" | grep -qiE "NVMe Version:|Transport protocol:[[:space:]]*NVMe|SMART/Health Information \(NVMe" || [[ "$DEV" == *nvme* ]]; then
  printf '%s\n' "$SMART_OUT" | grep -E 'Temperature|Available Spare|Percentage Used|Data Units Read|Data Units Written|Host Read|Host Write|Power Cycles|Power On Hours|Unsafe Shutdowns|Media and Data Integrity Errors|Error Information' || printf '%s\n' "$SMART_OUT"
else
  if printf '%s\n' "$SMART_OUT" | grep -q "ATTRIBUTE_NAME"; then
    printf '%s\n' "$SMART_OUT" | awk '
      /ID# ATTRIBUTE_NAME/ { print "  "$0; next }
      /Raw_Read_Error_Rate|Reallocated_Sector_Ct|Power_On_Hours|Power_Cycle_Count|Wear_Leveling_Count|Percent_Lifetime_Remain|Media_Wearout_Indicator|SSD_Life_Left|Available_Reservd_Space|Program_Fail_Cnt_Total|Erase_Fail_Count_Total|Reported_Uncorrect|Temperature_Celsius|Airflow_Temperature_Cel|Current_Pending_Sector|Offline_Uncorrectable|CRC_Error_Count|UDMA_CRC_Error_Count|Total_LBAs_Written|Host_Writes_32MiB/ {
        print "  "$0
      }
    '
  else
    printf '%s\n' "$SMART_OUT" | head -30
  fi
fi

echo
echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi
