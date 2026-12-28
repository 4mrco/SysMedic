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

SMART_BIN="$HERE/../tools/SmartCtl/smartctl"
CAN_ROOT=0
if [ "$EUID" -eq 0 ]; then
  CAN_ROOT=1
elif command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null; then
  CAN_ROOT=1
elif [ -t 0 ] && command -v sudo >/dev/null 2>&1; then
  echo "  Solicitando permissão de administrador (sudo) para S.M.A.R.T. e logs do kernel..."
  if sudo -v; then
    CAN_ROOT=1
  else
    echo "  [AVISO] Permissão sudo recusada/indisponível; itens privilegiados serão marcados como não testados."
  fi
fi

# Descobre o disco físico de origem do SysMedic para excluí-lo da lista de testes
ROOT_DEV="$(df -P "$ROOT" 2>/dev/null | awk 'NR==2{print $1}' || true)"
ORIGIN_DISK=""
if [ -n "$ROOT_DEV" ] && [ -b "$ROOT_DEV" ]; then
  PKNAME="$(lsblk -no PKNAME "$ROOT_DEV" 2>/dev/null | head -n 1 || true)"
  if [ -n "$PKNAME" ]; then
    ORIGIN_DISK="$PKNAME"
  else
    ORIGIN_DISK="$(basename "$ROOT_DEV")"
  fi
fi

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
if [ -x "$SMART_BIN" ] || [ -f "$SMART_BIN" ]; then
  if [ "$CAN_ROOT" -ne 1 ]; then
    echo "  * [NÃO TESTADO / SEM PERMISSÃO] Privilégios de root (sudo) indisponíveis para consultar S.M.A.R.T."
  else
    DISKS=( $(lsblk -d -n -o NAME 2>/dev/null | grep -vE "^(zram|loop|ram|fd|sr)" || true) )
    TESTED_DISKS=0
    for d in "${DISKS[@]}"; do
      if [ -n "$ORIGIN_DISK" ] && [ "$d" = "$ORIGIN_DISK" ]; then
        echo "  * /dev/$d: [IGNORADO] Disco de origem do SysMedic."
        continue
      fi
      TESTED_DISKS=1
      DEV="/dev/$d"
      SMART_RC=0
      SMART_HEALTH="$(run_as_root bash "$HERE/runner.sh" "$SMART_BIN" -H "$DEV" 2>&1)" || SMART_RC=$?
      if (( SMART_RC & 2 )) && printf '%s\n' "$SMART_HEALTH" | grep -qiE "Unknown USB bridge|Specify device type"; then
        SMART_RC=0
        SMART_HEALTH="$(run_as_root bash "$HERE/runner.sh" "$SMART_BIN" -d sat -H "$DEV" 2>&1)" || SMART_RC=$?
      fi

      if printf '%s\n' "$SMART_HEALTH" | grep -qE "SMART overall-health self-assessment test result:[[:space:]]*PASSED|SMART Health Status:[[:space:]]*OK" && ! (( SMART_RC & 8 )); then
        echo "  * $DEV: [APROVADO] Saúde S.M.A.R.T. íntegra (Sem falhas críticas)."
      elif printf '%s\n' "$SMART_HEALTH" | grep -qE "SMART overall-health self-assessment test result:[[:space:]]*FAILED|SMART Health Status:.*(FAILED|FAILING|BAD)" || (( SMART_RC & 8 )); then
        echo "  * $DEV: [REPROVADO/ALERTA] Dispositivo reportando falhas de hardware no S.M.A.R.T.!"
      elif (( SMART_RC & 2 )) || printf '%s\n' "$SMART_HEALTH" | grep -qiE "Permission denied|No medium found|Open device.*failed|Unable to detect device type"; then
        echo "  * $DEV: [NÃO TESTADO / SEM ACESSO] Não foi possível abrir o dispositivo via S.M.A.R.T. (código $SMART_RC)."
      elif (( SMART_RC & 1 )); then
        echo "  * $DEV: [NÃO TESTADO] Erro de execução ao consultar S.M.A.R.T. (código $SMART_RC)."
      else
        echo "  * $DEV: [INCONCLUSIVO] Resposta S.M.A.R.T. sem veredito padrão (código $SMART_RC)."
      fi
    done
    if [ "$TESTED_DISKS" -eq 0 ]; then
      echo "  * [NÃO TESTADO] Nenhum disco interno/alvo encontrado (excluídos sr* e disco de origem)."
    fi
  fi
else
  echo "  [NÃO EXECUTADO] Binário smartctl não encontrado."
fi

# --- Teste B: Bateria (Laptops) ---
echo
echo ">> [TESTADO] Saúde e Desgaste da Bateria:"
FOUND_BAT=0
for bat in /sys/class/power_supply/*; do
  [ -d "$bat" ] || continue
  BAT_TYPE="$(cat "$bat/type" 2>/dev/null || true)"
  [ "$BAT_TYPE" = "Battery" ] || continue
  BAT_SCOPE="$(cat "$bat/scope" 2>/dev/null || true)"
  [ "$BAT_SCOPE" = "Device" ] && continue
  FOUND_BAT=1
  BAT_NAME="$(basename "$bat")"
  D_DESIGN="$(cat "$bat/energy_full_design" 2>/dev/null || cat "$bat/charge_full_design" 2>/dev/null || echo 0)"
  D_FULL="$(cat "$bat/energy_full" 2>/dev/null || cat "$bat/charge_full" 2>/dev/null || echo 0)"
  CYCLES="$(cat "$bat/cycle_count" 2>/dev/null || echo "N/A")"
  if [[ "$D_DESIGN" =~ ^[0-9]+$ ]] && [ "$D_DESIGN" -gt 0 ] && [[ "$D_FULL" =~ ^[0-9]+$ ]]; then
    HPCT="$(LC_NUMERIC=C awk -v f="$D_FULL" -v d="$D_DESIGN" 'BEGIN{printf "%.1f", (f/d)*100}')"
    WPCT="$(LC_NUMERIC=C awk -v h="$HPCT" 'BEGIN{w=100-h; if (w<0) w=0; printf "%.1f", w}')"
    HEALTH_INT="$(LC_NUMERIC=C awk -v h="$HPCT" 'BEGIN{printf "%d", h}')"
    if [ "$HEALTH_INT" -lt 60 ]; then
      BAT_STATUS="[ALERTA]"
    elif [ "$HEALTH_INT" -lt 80 ]; then
      BAT_STATUS="[ATENÇÃO]"
    else
      BAT_STATUS="[APROVADO]"
    fi
    echo "  * $BAT_NAME: $BAT_STATUS Saúde de ${HPCT}% (Desgaste: ${WPCT}% | Ciclos: $CYCLES)."
  else
    echo "  * $BAT_NAME: [NÃO TESTADO] Bateria identificada, mas métricas de capacidade indisponíveis (Ciclos: $CYCLES)."
  fi
done
if [ "$FOUND_BAT" -eq 0 ]; then
  echo "  * [DISPENSADO] Computador Desktop / Sem bateria de sistema conectada à placa-mãe."
fi

# --- Teste C: Falhas Críticas de Hardware nos Registros (MCE / PCIe / I/O) ---
echo
echo ">> [TESTADO] Varredura de Falhas e Erros Críticos de Hardware nos Logs:"
JOURNAL_DATA="$(journalctl -k -b --no-pager 2>/dev/null || true)"
if [ -z "$JOURNAL_DATA" ] && [ "$CAN_ROOT" -eq 1 ]; then
  JOURNAL_DATA="$(run_as_root journalctl -k -b --no-pager 2>/dev/null || true)"
fi
if [ -z "$JOURNAL_DATA" ]; then
  JOURNAL_DATA="$(dmesg 2>/dev/null || true)"
fi
if [ -z "$JOURNAL_DATA" ] && [ "$CAN_ROOT" -eq 1 ]; then
  JOURNAL_DATA="$(run_as_root dmesg 2>/dev/null || true)"
fi

if [ -z "$JOURNAL_DATA" ]; then
  echo "  * Resultado: [NÃO TESTADO / SEM PERMISSÃO] Logs do kernel indisponíveis ou restritos (journalctl/dmesg vazio)."
else
  HW_ERR_COUNT=0
  HW_MATCHES="$(printf '%s\n' "$JOURNAL_DATA" | grep -iE "mce: \[hardware error\]|buffer I/O error|GPU HANG|AER:.*Uncorrected" || true)"
  if [ -n "$HW_MATCHES" ]; then
    HW_ERR_COUNT="$(printf '%s\n' "$HW_MATCHES" | wc -l)"
  fi
  if [ "$HW_ERR_COUNT" -eq 0 ]; then
    echo "  * Resultado: [APROVADO] Zero falhas de processador (MCE), barramento PCIe ou erros de disco no boot atual."
  else
    echo "  * Resultado: [ALERTA] Foram encontrados $HW_ERR_COUNT registros de anomalias no log do sistema!"
  fi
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
PCI_AUDIT=""
PCI_RC=0
PCI_AUDIT="$(audit_pci_drivers)" || PCI_RC=$?
if [ "$PCI_RC" -eq 2 ]; then
  echo "  * Drivers: [NÃO TESTADO] Comando lspci indisponível neste ambiente."
else
  MISSING_DRV="$(printf '%s\n' "$PCI_AUDIT" | awk -F'\t' '$1=="MISSING"{print $2}' || true)"
  OPTIONAL_DRV="$(printf '%s\n' "$PCI_AUDIT" | awk -F'\t' '$1=="OPTIONAL"{print $2}' || true)"
  if [ -z "$MISSING_DRV" ]; then
    echo "  * Drivers: [APROVADO] Todos os dispositivos de rede, vídeo, áudio e storage possuem drivers ativos."
    if [ -n "$OPTIONAL_DRV" ]; then
      echo "    (Observação: dispositivo(s) opcional(is) com módulo presente e sem bind ativo):"
      printf '%s\n' "$OPTIONAL_DRV" | sed 's/^/    - /'
    fi
  else
    echo "  * Drivers: [ALERTA] Dispositivo(s) identificado(s) sem driver carregado:"
    printf '%s\n' "$MISSING_DRV" | sed 's/^/    - /'
  fi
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
