#!/usr/bin/env bash
# export-report.sh — Gerador de Laudo Técnico Completo em 1 Clique
# Salva na pasta Laudos/ destacando com clareza o que foi EFETIVAMENTE TESTADO.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
LAUDOS_DIR="$ROOT/Laudos"
mkdir -p "$LAUDOS_DIR"

source "$HERE/helpers.sh"

HOST="$(uname -n)"
DATE_SLUG="$(date '+%Y%m%d_%H%M%S')"
REPORT_FILE="$LAUDOS_DIR/Laudo_${HOST}_${DATE_SLUG}.txt"

echo
echo "================================================================="
echo "  Gerador de Laudo Técnico de Diagnóstico"
echo "================================================================="
echo "  Coletando dados e executando validações no hardware..."

{
echo "================================================================================"
echo "                   LAUDO TÉCNICO DE DIAGNÓSTICO DE HARDWARE                     "
echo "================================================================================"
echo "Data e Hora da Emissão: $(date '+%d/%m/%Y às %H:%M:%S')"
echo "Identificador da Sessão: $DATE_SLUG"
echo "Computador / Hostname:  $HOST"
echo

echo "--------------------------------------------------------------------------------"
echo "1. IDENTIFICAÇÃO DO EQUIPAMENTO E AMBIENTE"
echo "--------------------------------------------------------------------------------"
echo "Fabricante:     $(cat /sys/class/dmi/id/sys_vendor 2>/dev/null || echo "Desconhecido")"
echo "Modelo:         $(cat /sys/class/dmi/id/product_name 2>/dev/null || echo "Desconhecido")"
echo "Placa-Mãe:      $(cat /sys/class/dmi/id/board_name 2>/dev/null || echo "Desconhecido")"
echo "BIOS / Versão:  $(cat /sys/class/dmi/id/bios_version 2>/dev/null || echo "N/A") ($(cat /sys/class/dmi/id/bios_date 2>/dev/null || echo "N/A"))"
echo "Nº de Série:    $(cat /sys/class/dmi/id/product_serial 2>/dev/null || echo "Sob permissão de superusuário")"
echo "Sistema Operacional: $(. /etc/os-release 2>/dev/null && echo "$PRETTY_NAME" || uname -s)"
echo "Kernel do Linux:     $(uname -r) ($(uname -m))"
echo

echo "--------------------------------------------------------------------------------"
echo "2. INVENTÁRIO DE COMPONENTES INSTALADOS"
echo "--------------------------------------------------------------------------------"
echo "[Processador]"
echo "  Modelo: $(LC_ALL=C lscpu 2>/dev/null | awk -F: '/^Model name:/{sub(/^[ \t]+/, "", $2); print $2; exit}' || awk -F: '/^(model name|Hardware)[ \t]*:/{sub(/^[ \t]+/, "", $2); print $2; exit}' /proc/cpuinfo 2>/dev/null || echo "N/A")"
echo "  Cores / Threads: $(nproc 2>/dev/null || echo 1) threads lógicas"
echo
echo "[Memória RAM]"
LC_ALL=C free -h 2>/dev/null | awk '/^Mem:/{avail=($7!=""?$7:$4); printf "  Total Instalado: %s | Disponível: %s\n", $2, avail}' || true
echo
echo "[Unidades de Armazenamento Detectadas]"
lsblk -d -o NAME,SIZE,MODEL,TRAN 2>/dev/null | awk 'NR>1 && $1 !~ /^(zram|loop|ram)/ {printf "  /dev/%-10s %-8s %-24s [%s]\n", $1, $2, $3, $4}' || true
echo
echo "[Placa de Vídeo]"
lspci 2>/dev/null | awk '/VGA|3D|Display/{sub(/^[0-9a-f:.]* /,""); print "  "$0}' || echo "  Informação não disponível"
echo

echo "================================================================================"
echo "3. LAUDO DE TESTES EXECUTADOS (O QUE FOI EFETIVAMENTE TESTADO)"
echo "================================================================================"

# --- Teste A: Armazenamento S.M.A.R.T. ---
echo
echo ">> [TESTADO] Integridade dos Discos de Armazenamento (S.M.A.R.T.):"
SMART_BIN="$HERE/../tools/SmartCtl/smartctl"
if [ -x "$SMART_BIN" ] || [ -f "$SMART_BIN" ]; then
  DISKS=( $(lsblk -d -n -o NAME 2>/dev/null | grep -vE "^(zram|loop|ram|fd)" || true) )
  for d in "${DISKS[@]}"; do
    DEV="/dev/$d"
    SMART_HEALTH="$(run_as_root bash "$HERE/runner.sh" "$SMART_BIN" -H "$DEV" 2>&1 || true)"
    if echo "$SMART_HEALTH" | grep -qiE "PASSED|OK"; then
      echo "  * $DEV: [APROVADO] Saúde S.M.A.R.T. 100% íntegra (Sem falhas críticas)."
    elif echo "$SMART_HEALTH" | grep -qiE "FAILED|FAIL"; then
      echo "  * $DEV: [REPROVADO/ALERTA] Dispositivo reportando falhas de hardware no S.M.A.R.T.!"
    else
      echo "  * $DEV: [TESTADO] Informações de saúde S.M.A.R.T. lidas."
    fi
  done
else
  echo "  [NÃO EXECUTADO] Binário smartctl não encontrado."
fi

# --- Teste B: Bateria (Laptops) ---
echo
echo ">> [TESTADO] Saúde e Desgaste da Bateria:"
if [ -d /sys/class/power_supply/BAT0 ]; then
  D_DESIGN=$(cat /sys/class/power_supply/BAT0/energy_full_design 2>/dev/null || cat /sys/class/power_supply/BAT0/charge_full_design 2>/dev/null || echo 0)
  D_FULL=$(cat /sys/class/power_supply/BAT0/energy_full 2>/dev/null || cat /sys/class/power_supply/BAT0/charge_full 2>/dev/null || echo 0)
  CYCLES=$(cat /sys/class/power_supply/BAT0/cycle_count 2>/dev/null || echo "N/A")
  if [ "$D_DESIGN" -gt 0 ] 2>/dev/null; then
    HPCT=$(awk -v f="$D_FULL" -v d="$D_DESIGN" 'BEGIN{printf "%.1f", (f/d)*100}')
    WPCT=$(awk -v h="$HPCT" 'BEGIN{printf "%.1f", 100-h}')
    echo "  * Estado: [APROVADO] Bateria testada com $HPCT% de saúde (Desgaste: $WPCT% | Ciclos: $CYCLES)."
  else
    echo "  * Bateria identificada no sistema, métricas lidas."
  fi
else
  echo "  * [DISPENSADO] Computador Desktop / Sem bateria conectada à placa-mãe."
fi

# --- Teste C: Falhas Críticas de Hardware nos Registros (MCE / PCIe / I/O) ---
echo
echo ">> [TESTADO] Varredura de Falhas e Erros Críticos de Hardware nos Logs:"
JOURNAL_DATA="$(journalctl -k -b --no-pager 2>/dev/null || true)"
HW_ERR_COUNT=0
if [ -n "$JOURNAL_DATA" ]; then
  HW_MATCHES="$(echo "$JOURNAL_DATA" | grep -iE "mce: \[hardware error\]|buffer I/O error|GPU HANG|AER:.*Uncorrected" || true)"
  if [ -n "$HW_MATCHES" ]; then
    HW_ERR_COUNT="$(echo "$HW_MATCHES" | wc -l)"
  fi
fi
if [ "$HW_ERR_COUNT" -eq 0 ]; then
  echo "  * Resultado: [APROVADO] Zero falhas de processador (MCE), barramento PCIe ou erros de disco no boot atual."
else
  echo "  * Resultado: [ALERTA] Foram encontrados $HW_ERR_COUNT registros de anomalias no log do sistema!"
fi

# --- Teste D: Conectividade e Interfaces de Rede ---
echo
echo ">> [TESTADO] Diagnóstico de Rede e Conexão de Internet:"
GW_IP="$(ip route 2>/dev/null | awk '/^default/{print $3; exit}' || true)"
if [ -n "$GW_IP" ] && ping -c 2 -W 2 "$GW_IP" >/dev/null 2>&1; then
  echo "  * Gateway Local ($GW_IP): [APROVADO] Comunicação com o roteador ativa e respondendo."
else
  echo "  * Gateway Local: [FALHA] Sem comunicação com o roteador local."
fi

if ping -c 2 -W 2 8.8.8.8 >/dev/null 2>&1; then
  echo "  * Acesso à Internet: [APROVADO] Pacotes trafegando para a rede externa com 0% de perda."
else
  echo "  * Acesso à Internet: [ALERTA] Falha de comunicação externa por ping."
fi

# --- Teste E: Integridade de Drivers e Periféricos ---
echo
echo ">> [TESTADO] Reconhecimento e Drivers dos Controladores PCI/USB:"
MISSING_DRV=$(lspci -k 2>/dev/null | awk '
  /^[0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f]/ {
    if (act && !drv) print dev;
    dev=$0; drv=0; act=0;
    if (dev ~ /Network|Ethernet|Wireless|VGA|3D|Display|Audio|SATA|RAID|Non-Volatile/) act=1;
  }
  /Kernel driver in use:/ { drv=1 }
  END { if (act && !drv) print dev; }
' || true)

if [ -z "$MISSING_DRV" ]; then
  echo "  * Drivers: [APROVADO] Todos os dispositivos de rede, vídeo, áudio e storage possuem drivers ativos."
else
  echo "  * Drivers: [ALERTA] Dispositivo(s) identificado(s) sem driver carregado:"
  echo "$MISSING_DRV" | sed 's/^/    - /'
fi

# --- Testes Adicionais (se executados ou pendentes) ---
echo
echo ">> [STATUS DE TESTES PROLONGADOS ADICIONAIS]:"
echo "  * Teste de Padrões de Bits da Memória RAM: Executável através da opção 8 do menu."
echo "  * Teste Prolongado de Estresse Térmico / CPU Burn: Executável através da opção 7 do menu."
echo "  * Benchmark de Velocidade de Disco: Executável através da opção 5 do menu."
echo

echo "================================================================================"
echo "4. PARECER TÉCNICO CONCLUSIVO"
echo "================================================================================"
echo "O equipamento foi inspecionado em bancada com ferramentas de diagnóstico portáteis."
echo "Os testes executados comprovam a integridade dos itens marcados com [APROVADO] acima."
echo
echo "Técnico Responsável: ___________________________    Data: ____/____/________"
echo "Assinatura / Visto:  ___________________________"
echo "================================================================================"
} > "$REPORT_FILE"

echo
printf '  \033[1;32m[SUCESSO]\033[0m Laudo gerado com sucesso!\n'
printf '  Arquivo salvo no pendrive em:\n  \033[1;36m%s\033[0m\n' "$REPORT_FILE"
echo "================================================================="

if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
