#!/usr/bin/env bash
# hw-errors.sh — Scanner de Falhas de Hardware e Logs de Crash (MCE, PCIe, I/O, GPU, Throttling)
# Inspeciona dmesg / journalctl do kernel buscando erros críticos de componentes físicos.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

echo
echo "================================================================="
echo "  Varredura de Falhas de Hardware e Registros de Crash"
echo "================================================================="
echo "  Analisando registros do kernel desde a inicialização..."

LOG_SRC=""
if command -v journalctl >/dev/null 2>&1; then
  LOG_SRC="$(journalctl -k -b --no-pager 2>/dev/null || true)"
fi

if [ -z "$LOG_SRC" ] && [ "$EUID" -eq 0 ]; then
  LOG_SRC="$(dmesg 2>/dev/null || true)"
fi

if [ -z "$LOG_SRC" ]; then
  # Try reading with sudo if restricted
  if command -v sudo >/dev/null 2>&1; then
    echo "  (Permissão necessária para ler o buffer dmesg...)"
    LOG_SRC="$(sudo dmesg 2>/dev/null || true)"
  fi
fi

if [ -z "$LOG_SRC" ]; then
  echo "  AVISO: Não foi possível obter os logs do kernel (dmesg restrito e sem permissão)."
  echo "  Execute novamente com: sudo bash $0"
  echo "================================================================="
  if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
  exit 0
fi

TOTAL_ERRORS=0

check_category() {
  local title="$1"
  local pattern="$2"
  local ignore_pattern="${3:-}"

  local matches=""
  if [ -n "$ignore_pattern" ]; then
    matches="$(echo "$LOG_SRC" | grep -iE "$pattern" | grep -viE "$ignore_pattern" || true)"
  else
    matches="$(echo "$LOG_SRC" | grep -iE "$pattern" || true)"
  fi

  local count=0
  if [ -n "$matches" ]; then
    count="$(echo "$matches" | wc -l)"
  fi

  echo
  printf '  [%s] %s\n' "$([ "$count" -eq 0 ] && echo "PASS" || echo "ALERTA")" "$title"
  if [ "$count" -gt 0 ]; then
    TOTAL_ERRORS=$(( TOTAL_ERRORS + count ))
    printf '  \033[1;31m-> %d ocorrência(s) detectada(s):\033[0m\n' "$count"
    echo "$matches" | tail -5 | sed 's/^/     /'
  else
    printf '     \033[1;32mNenhum registro de falha ou anomalia.\033[0m\n'
  fi
}

# 1. CPU & MCE
check_category \
  "Erros de Hardware do Processador (MCE - Machine Check)" \
  "mce: \[hardware error\]|cpu[0-9]+:.*hardware error|machine check exception|fatal exception" \
  "decoding enabled|initialization|supported"

# 2. Armazenamento & I/O
check_category \
  "Falhas de I/O em Discos e Controladoras (SATA/NVMe)" \
  "buffer I/O error|blk_update_request: I/O error|hard resetting link|frozen.*port|nvme.*timed out|I/O error.*dev" \
  ""

# 3. Placa de Vídeo / GPU Hangs
check_category \
  "Congelamentos e Resets de Driver de Vídeo (GPU Hang)" \
  "GPU HANG|ring.*timeout|GPU reset|amdgpu:.*ring.*timeout|i915.*hung|NVRM: Xid" \
  ""

# 4. Barramento PCIe / AER
check_category \
  "Erros de Barramento PCIe (PCIe AER / Bad Packets)" \
  "PCIe Bus Error|AER:.*Uncorrected|AER: Multiple Corrected" \
  ""

# 5. Estrangulamento Térmico (Thermal Throttling)
check_category \
  "Superaquecimento e Throttling Térmico da CPU" \
  "CPU[0-9]+:.*throttled|temperature above threshold|critical temperature reached" \
  ""

# 6. Esgotamento de Memória (OOM Killer)
check_category \
  "Interrupções por Falta de Memória (OOM Killer)" \
  "Out of memory: Kill process|oom-killer" \
  ""

echo
echo "================================================================="
if [ "$TOTAL_ERRORS" -eq 0 ]; then
  printf '  \033[1;32mPARECER: Sistema Estável. Nenhum erro crítico de hardware encontrado nos registros.\033[0m\n'
else
  printf '  \033[1;31mPARECER: Atenção! Foram identificados %d eventos suspeitos no hardware.\033[0m\n' "$TOTAL_ERRORS"
  echo "  Verifique os registros detalhados acima para isolar o componente com defeito."
fi
echo "================================================================="

if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
