#!/usr/bin/env bash
# menu.sh — Portable diagnostic toolkit menu (Linux)
# Usage: bash menu.sh

set -euo pipefail

BASE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$BASE/scripts/helpers.sh"

# If real interactive terminal and python3 exists, launch modern TUI
if [ -t 0 ] && [ -t 1 ] && command -v python3 >/dev/null 2>&1; then
  exec python3 "$BASE/tui/modern_menu.py" "$BASE"
fi

# Fallback: Plain text menu (for minimal shells, no Python, or non-TTY)
while true; do
  clear 2>/dev/null || true
  cat <<'EOF'
=================================================================
  SysMedic — Toolkit de Diagnóstico de Hardware (Linux)
=================================================================

   1) Inventário Geral de Hardware (CPU, RAM, Disks, Board, GPU)
   2) Sensores em Tempo Real (Temperaturas, Ventoinhas, Volts)
   3) Saúde S.M.A.R.T. dos Discos (CrystalDiskInfo)
   4) Informações Avançadas de CPU — CPU-X (CPU-Z)
   5) Teste de Velocidade de Disco (CrystalDiskMark)
   6) Analisador Visual de Espaço em Disco — ncdu (WizTree)
   7) Teste de Estresse Térmico & Estabilidade do Sistema
   8) Teste de Integridade de Bits da Memória RAM (MemTest em OS)
   9) Diagnóstico de Saúde e Desgaste da Bateria (Laptops)
  10) Varredura de Falhas de Hardware e Registros de Crash
  11) Diagnóstico Rápido de Conectividade e Rede (Wi-Fi, DNS, Ping)
  12) Verificação de Drivers Faltando ou em Conflito
  13) Gerar Laudo Técnico Completo em 1 Clique (Salvar Laudo)
  14) Bootstrapper — Instalar no Sistema / Pendrive / Auditar Ferramentas
   0) Sair

=================================================================
EOF
  printf '  Escolha uma opção [0-14] > '
  read -r choice || break

  case "$choice" in
    1)
      bash "$BASE/scripts/diag-info.sh"
      ;;
    2)
      printf '  Monitoramento contínuo em tempo real? (y/n) [n] > '
      read -r live
      if [ "$live" = "y" ] || [ "$live" = "Y" ]; then
        bash "$BASE/scripts/hwmon.sh" -w
      else
        bash "$BASE/scripts/hwmon.sh"
      fi
      ;;
    3)
      bash "$BASE/scripts/smartctl-disk.sh"
      ;;
    4)
      bash "$BASE/tools/CPU-X/run.sh"
      pause_prompt
      ;;
    5)
      printf '  1) Benchmark no Terminal (CLI)    2) KDiskMark Gráfico\n  Escolha o modo [1] > '
      read -r bmode
      if [ "$bmode" = "2" ]; then
        bash "$BASE/tools/KDiskMark/run.sh" || true
      else
        bash "$BASE/scripts/disk-benchmark.sh" "."
      fi
      ;;
    6)
      printf '  Diretório para escanear [.]: '
      read -r p
      bash "$BASE/tools/ncdu/run.sh" "${p:-.}"
      ;;
    7)
      bash "$BASE/scripts/diag-stress.sh"
      ;;
    8)
      bash "$BASE/scripts/ram-test.sh"
      ;;
    9)
      bash "$BASE/scripts/battery-health.sh"
      ;;
    10)
      bash "$BASE/scripts/hw-errors.sh"
      ;;
    11)
      bash "$BASE/scripts/net-diag.sh"
      ;;
    12)
      bash "$BASE/scripts/driver-check.sh"
      ;;
    13)
      bash "$BASE/scripts/export-report.sh"
      ;;
    14)
      if [ -f "$BASE/../bootstrap.sh" ]; then
        bash "$BASE/../bootstrap.sh"
      else
        bash "$BASE/setup.sh"
      fi
      pause_prompt
      ;;
    0|q|Q|exit)
      echo "Encerrando SysMedic."
      break
      ;;
    *)
      echo "  Opção inválida."
      sleep 1
      ;;
  esac
done
