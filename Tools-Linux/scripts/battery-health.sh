#!/usr/bin/env bash
# battery-health.sh — Diagnóstico de saúde, desgaste e ciclos da bateria (Laptops)
# Zero dependências: leitura direta da interface sysfs power_supply do kernel.

set -euo pipefail
export LC_NUMERIC=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

echo
echo "================================================================="
echo "  Diagnóstico de Saúde e Desgaste da Bateria (Laptops)"
echo "================================================================="

POWER_SUPPLY_DIR="${SYSMEDIC_POWER_SUPPLY_DIR:-/sys/class/power_supply}"
BATTERIES=()
for ps in "$POWER_SUPPLY_DIR"/*; do
  [ -d "$ps" ] || continue
  ps_type="$(cat "$ps/type" 2>/dev/null || true)"
  [ "$ps_type" = "Battery" ] || continue
  ps_scope="$(cat "$ps/scope" 2>/dev/null || true)"
  [ "$ps_scope" = "Device" ] && continue
  BATTERIES+=("$ps")
done

if [ "${#BATTERIES[@]}" -eq 0 ]; then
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
  [[ "$VOLTAGE_UV" =~ ^[0-9]+$ ]] || VOLTAGE_UV=0
  [[ "$POWER_UW" =~ ^[0-9]+$ ]] || POWER_UW=0

  VOLTAGE_V="$(awk -v v="$VOLTAGE_UV" 'BEGIN{printf "%.2f", v / 1000000}')"
  if [ "$POWER_UW" -gt 0 ]; then
    POWER_W="$(awk -v p="$POWER_UW" 'BEGIN{printf "%.2f", p / 1000000}')"
  else
    CURRENT_UA="$(cat "$b/current_now" 2>/dev/null || echo 0)"
    [[ "$CURRENT_UA" =~ ^-?[0-9]+$ ]] || CURRENT_UA=0
    if [ "$VOLTAGE_UV" -gt 0 ] && [ "$CURRENT_UA" -ne 0 ]; then
      POWER_W="$(awk -v v="$VOLTAGE_UV" -v c="$CURRENT_UA" 'BEGIN{if (c<0) c=-c; printf "%.2f", (v * c) / 1000000000000}')"
    else
      POWER_W="0.00"
    fi
  fi

  DESIGN_VAL=$(awk -v x="$DESIGN" 'BEGIN{printf "%.1f", x / 1000}')
  FULL_VAL=$(awk -v x="$FULL" 'BEGIN{printf "%.1f", x / 1000}')
  NOW_VAL=$(awk -v x="$NOW" 'BEGIN{printf "%.1f", x / 1000}')

  HEALTH_PCT="0"
  WEAR_PCT="0"
  HAS_HEALTH=0
  if [[ "$DESIGN" =~ ^[0-9]+$ ]] && [ "$DESIGN" -gt 0 ] && [[ "$FULL" =~ ^[0-9]+$ ]]; then
    HAS_HEALTH=1
    HEALTH_PCT=$(awk -v f="$FULL" -v d="$DESIGN" 'BEGIN{printf "%.1f", (f / d) * 100}')
    WEAR_PCT=$(awk -v h="$HEALTH_PCT" 'BEGIN{w=100-h; if (w<0) w=0; printf "%.1f", w}')
  fi

  CHARGE_PCT="0"
  if [[ "$FULL" =~ ^[0-9]+$ ]] && [ "$FULL" -gt 0 ] && [[ "$NOW" =~ ^[0-9]+$ ]]; then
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
  if [ "$HAS_HEALTH" -eq 0 ]; then
    printf '  \033[1;33mSaúde da Bateria:        Indisponível (capacidade de fábrica não reportada)\033[0m\n'
  else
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
  fi
done

echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
