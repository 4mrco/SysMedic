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

# Mantém o menu vivo caso o usuário pressione Ctrl+C dentro de um diagnóstico filho
# (usa ':' em vez de '' para permitir restaurar SIGINT nos processos filhos)
trap ':' INT

run_item() {
  local rc=0
  ( trap - INT; "$@" ) || rc=$?
  if [ "$rc" -eq 130 ]; then
    echo
    echo "  [AVISO] Operação interrompida pelo usuário (Ctrl+C)."
    pause_prompt || true
  elif [ "$rc" -ne 0 ]; then
    echo
    echo "  [AVISO] O comando encerrou com código de erro ($rc)."
    pause_prompt || true
  fi
  return 0
}

run_item_and_pause() {
  local rc=0
  ( trap - INT; "$@" ) || rc=$?
  if [ "$rc" -eq 130 ]; then
    echo
    echo "  [AVISO] Operação interrompida pelo usuário (Ctrl+C)."
  elif [ "$rc" -ne 0 ]; then
    echo
    echo "  [AVISO] O comando encerrou com código de erro ($rc)."
  fi
  pause_prompt || true
  return 0
}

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
  rc=0
  read -r choice || rc=$?
  if [ "$rc" -ne 0 ]; then
    if [ "$rc" -gt 128 ]; then
      echo
      continue
    fi
    break
  fi

  case "$choice" in
    1)
      run_item bash "$BASE/scripts/diag-info.sh"
      ;;
    2)
      printf '  Monitoramento contínuo em tempo real? (y/n) [n] > '
      read -r live || live="n"
      if [ "$live" = "y" ] || [ "$live" = "Y" ]; then
        run_item bash "$BASE/scripts/hwmon.sh" -w
      else
        run_item bash "$BASE/scripts/hwmon.sh"
      fi
      ;;
    3)
      run_item bash "$BASE/scripts/smartctl-disk.sh"
      ;;
    4)
      run_item_and_pause bash "$BASE/tools/CPU-X/run.sh"
      ;;
    5)
      printf '  1) Benchmark no Terminal (CLI)    2) KDiskMark Gráfico\n  Escolha o modo [1] > '
      read -r bmode || bmode="1"
      if [ "$bmode" = "2" ]; then
        run_item_and_pause bash "$BASE/tools/KDiskMark/run.sh"
      else
        run_item bash "$BASE/scripts/disk-benchmark.sh"
      fi
      ;;
    6)
      printf '  Diretório para escanear [.]: '
      read -r p || p="."
      run_item_and_pause bash "$BASE/tools/ncdu/run.sh" "${p:-.}"
      ;;
    7)
      run_item bash "$BASE/scripts/diag-stress.sh"
      ;;
    8)
      run_item bash "$BASE/scripts/ram-test.sh"
      ;;
    9)
      run_item bash "$BASE/scripts/battery-health.sh"
      ;;
    10)
      run_item bash "$BASE/scripts/hw-errors.sh"
      ;;
    11)
      run_item bash "$BASE/scripts/net-diag.sh"
      ;;
    12)
      run_item bash "$BASE/scripts/driver-check.sh"
      ;;
    13)
      run_item bash "$BASE/scripts/export-report.sh"
      ;;
    14)
      if [ -f "$BASE/../bootstrap.sh" ]; then
        run_item_and_pause bash "$BASE/../bootstrap.sh"
      else
        run_item_and_pause bash "$BASE/setup.sh"
      fi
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
