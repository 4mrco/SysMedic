#!/usr/bin/env bash
# battery-health.sh — Diagnóstico de saúde, desgaste e ciclos da bateria (Laptops)
# Zero dependências: leitura direta da interface sysfs power_supply do kernel.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

echo
echo "================================================================="
echo "  Diagnóstico de Saúde e Desgaste da Bateria (Laptops)"
echo "================================================================="

BATTERIES=( /sys/class/power_supply/BAT* )

if [ ! -e "${BATTERIES[0]:-}" ]; then
  echo
  echo "  Nenhuma bateria encontrada no sistema."
  echo "  Este computador aparenta ser um Desktop ou dispositivo ligado exclusivamente à tomada (AC)."
  echo
  echo "================================================================="
  if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
  exit 0
fi

for b in "${BATTERIES[@]}"; do
  [ -d "$b" ] || continue
  BAT_NAME="$(basename "$b")"

  STATUS="$(cat "$b/status" 2>/dev/null || echo "Desconhecido")"
  MANUFACTURER="$(cat "$b/manufacturer" 2>/dev/null || echo "Desconhecido")"
  MODEL="$(cat "$b/model_name" 2>/dev/null || echo "Genérico")"
  TECH="$(cat "$b/technology" 2>/dev/null || echo "Li-ion")"
  CYCLES="$(cat "$b/cycle_count" 2>/dev/null || echo "Não informado")"

  # Capacity unit (energy in µWh or charge in µAh)
  DESIGN=0
  FULL=0
  NOW=0
  UNIT="mWh"

  if [ -f "$b/energy_full_design" ]; then
    DESIGN=$(cat "$b/energy_full_design" 2>/dev/null || echo 0)
    FULL=$(cat "$b/energy_full" 2>/dev/null || echo 0)
    NOW=$(cat "$b/energy_now" 2>/dev/null || echo 0)
    UNIT="mWh"
  elif [ -f "$b/charge_full_design" ]; then
    DESIGN=$(cat "$b/charge_full_design" 2>/dev/null || echo 0)
    FULL=$(cat "$b/charge_full" 2>/dev/null || echo 0)
    NOW=$(cat "$b/charge_now" 2>/dev/null || echo 0)
    UNIT="mAh"
  fi

  # Voltage & Power
  VOLTAGE_UV="$(cat "$b/voltage_now" 2>/dev/null || echo 0)"
  POWER_UW="$(cat "$b/power_now" 2>/dev/null || echo 0)"

  VOLTAGE_V="$(awk -v v="$VOLTAGE_UV" 'BEGIN{printf "%.2f", v / 1000000}')"
  POWER_W="$(awk -v p="$POWER_UW" 'BEGIN{printf "%.2f", p / 1000000}')"

  DESIGN_VAL=$(awk -v x="$DESIGN" 'BEGIN{printf "%.1f", x / 1000}')
  FULL_VAL=$(awk -v x="$FULL" 'BEGIN{printf "%.1f", x / 1000}')
  NOW_VAL=$(awk -v x="$NOW" 'BEGIN{printf "%.1f", x / 1000}')

  HEALTH_PCT="0"
  WEAR_PCT="0"
  if [ "$DESIGN" -gt 0 ] 2>/dev/null; then
    HEALTH_PCT=$(awk -v f="$FULL" -v d="$DESIGN" 'BEGIN{printf "%.1f", (f / d) * 100}')
    WEAR_PCT=$(awk -v h="$HEALTH_PCT" 'BEGIN{printf "%.1f", 100 - h}')
  fi

  CHARGE_PCT="0"
  if [ "$FULL" -gt 0 ] 2>/dev/null; then
    CHARGE_PCT=$(awk -v n="$NOW" -v f="$FULL" 'BEGIN{printf "%.0f", (n / f) * 100}')
  fi

  echo
  printf '  Dispositivo:             %s\n' "$BAT_NAME"
  printf '  Fabricante / Modelo:     %s (%s)\n' "$MANUFACTURER" "$MODEL"
  printf '  Tecnologia:              %s\n' "$TECH"
  printf '  Status Atual:            %s (%s%% carregado)\n' "$STATUS" "$CHARGE_PCT"
  printf '  Ciclos de Carga:         %s\n' "$CYCLES"
  printf '  Tensão / Consumo Atual:  %s V | %s W\n' "$VOLTAGE_V" "$POWER_W"
  echo "  ---------------------------------------------------------------"
  printf '  Capacidade de Fábrica:   %s %s\n' "$DESIGN_VAL" "$UNIT"
  printf '  Capacidade Máx. Atual:   %s %s\n' "$FULL_VAL" "$UNIT"
  printf '  Carga Atual Restante:    %s %s\n' "$NOW_VAL" "$UNIT"
  echo "  ---------------------------------------------------------------"

  # Colored health rating
  HEALTH_NUM=$(awk -v h="$HEALTH_PCT" 'BEGIN{printf "%.0f", h}')
  if [ "$HEALTH_NUM" -ge 85 ]; then
    printf '  \033[1;32mSaúde da Bateria:        %s%% (Excelente / Desgaste: %s%%)\033[0m\n' "$HEALTH_PCT" "$WEAR_PCT"
  elif [ "$HEALTH_NUM" -ge 70 ]; then
    printf '  \033[1;33mSaúde da Bateria:        %s%% (Boa / Desgaste: %s%%)\033[0m\n' "$HEALTH_PCT" "$WEAR_PCT"
  elif [ "$HEALTH_NUM" -ge 50 ]; then
    printf '  \033[1;33mSaúde da Bateria:        %s%% (Desgaste Moderado: %s%%)\033[0m\n' "$HEALTH_PCT" "$WEAR_PCT"
  else
    printf '  \033[1;31mSaúde da Bateria:        %s%% (CRÍTICO / Recomenda-se Troca: %s%% desgaste)\033[0m\n' "$HEALTH_PCT" "$WEAR_PCT"
  fi
done

echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
