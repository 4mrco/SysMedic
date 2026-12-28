#!/usr/bin/env bash
# net-diag.sh — Diagnóstico Rápido de Conectividade e Rede (Network & Internet Diagnostic)
# Testa adaptadores, link físico, sinal Wi-Fi, gateway local, resolução DNS e perda de pacotes.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

echo
echo "================================================================="
echo "  Diagnóstico Rápido de Conectividade e Rede"
echo "================================================================="

# 1. Adaptadores e Interfaces
echo
echo "--- 1. Adaptadores de Rede Ativos ---"
if command -v ip >/dev/null 2>&1; then
  while read -r iface state ip4; do
    [ "$iface" = "lo" ] && continue
    MAC="$(cat "/sys/class/net/$iface/address" 2>/dev/null || echo "N/A")"
    SPEED="$(cat "/sys/class/net/$iface/speed" 2>/dev/null || echo "N/A")"
    OPERSTATE="$(cat "/sys/class/net/$iface/operstate" 2>/dev/null || echo "$state")"

    if [ -d "/sys/class/net/$iface/wireless" ] && command -v iw >/dev/null 2>&1; then
      WIFI_RATE="$(LC_ALL=C iw dev "$iface" link 2>/dev/null | awk -F: '/tx bitrate:/{sub(/^[ \t]+/, "", $2); print $2; exit}' || true)"
      LINK_STR="${WIFI_RATE:+Wi-Fi $WIFI_RATE}"
      LINK_STR="${LINK_STR:-Wi-Fi (bitrate indisponível)}"
    elif [ "$SPEED" != "N/A" ]; then
      LINK_STR="${SPEED} Mbps"
    else
      LINK_STR="Sem cabo / Desconhecido"
    fi

    printf '  Interface: \033[1;36m%-10s\033[0m | Estado: %-6s | IP: %-18s\n' "$iface" "$OPERSTATE" "${ip4:-Sem IP}"
    printf '     MAC: %-17s | Velocidade Link Físico: %s\n' "$MAC" "$LINK_STR"
  done < <(ip -br -4 address show 2>/dev/null || ip -br address show 2>/dev/null)
fi

# Informações de Wi-Fi se disponível
if command -v iw >/dev/null 2>&1; then
  WIFI_OUT="$(iw dev 2>/dev/null || true)"
  if echo "$WIFI_OUT" | grep -q "ssid"; then
    SSID="$(echo "$WIFI_OUT" | awk '/ssid/{$1=""; sub(/^[ \t]+/, ""); print; exit}')"
    CHAN="$(echo "$WIFI_OUT" | awk '/channel/{print $2; exit}')"
    FREQ="$(echo "$WIFI_OUT" | awk -F'[(|)]' '/channel.*MHz/{print $2; exit}')"
    echo
    printf '  Wi-Fi Conectado: \033[1;32m%s\033[0m | Canal: %s (%s)\n' "$SSID" "$CHAN" "${FREQ:-Wi-Fi}"
  fi
fi

# 2. Gateway / Roteador Local
echo
echo "--- 2. Roteador / Gateway Local ---"
GATEWAY="$(ip route 2>/dev/null | awk '/^default/{print $3; exit}' || true)"
GW_OK=0
if [ -n "$GATEWAY" ]; then
  printf '  Gateway padrão detectado: %s\n' "$GATEWAY"
  printf '  Testando comunicação com o roteador local... '
  GW_PING_OUT="$(LC_ALL=C ping -c 3 -W 2 "$GATEWAY" 2>&1)" && GW_RC=0 || GW_RC=$?
  if [ "$GW_RC" -eq 0 ]; then
    GW_PING="$(printf '%s\n' "$GW_PING_OUT" | LC_ALL=C awk -F'/' '/^rtt|^round-trip/{printf "%.1f ms", $5}')"
    printf '\033[1;32m[OK]\033[0m (Latência média: %s)\n' "${GW_PING:-<1ms}"
    GW_OK=1
  else
    printf '\033[1;31m[FALHA]\033[0m\n'
    echo "  -> O computador não conseguiu resposta do roteador local ($GATEWAY)."
    echo "     Verifique se o cabo está conectado ou se o Wi-Fi está autenticado."
  fi
else
  printf '  \033[1;31m[FALHA]\033[0m Nenhum gateway padrão configurado (computador sem rota de rede).\n'
fi

# 3. Servidores DNS e Resolução de Nomes
echo
echo "--- 3. Servidor DNS e Resolução de Nomes ---"
DNS_SERVERS="$(awk '/^nameserver/{print $2}' /etc/resolv.conf 2>/dev/null | paste -sd, - || echo "Nenhum")"
printf '  Servidores DNS configurados: %s\n' "$DNS_SERVERS"
printf '  Testando resolução de nomes (google.com / cloudflare.com)... '

DNS_OK=0
if command -v getent >/dev/null 2>&1; then
  getent hosts google.com >/dev/null 2>&1 && DNS_OK=1
elif command -v host >/dev/null 2>&1; then
  host google.com >/dev/null 2>&1 && DNS_OK=1
else
  ping -c 1 -W 2 google.com >/dev/null 2>&1 && DNS_OK=1
fi

if [ "$DNS_OK" -eq 1 ]; then
  printf '\033[1;32m[OK]\033[0m (Nomes resolvidos com sucesso)\n'
else
  printf '\033[1;31m[FALHA]\033[0m\n'
  echo "  -> O computador não consegue traduzir nomes de sites em IPs."
  echo "     Provável falha no servidor DNS do provedor ou na configuração de rede."
fi

# 4. Conectividade com a Internet & Perda de Pacotes
echo
echo "--- 4. Conexão Externa com a Internet e Latência ---"
TARGET_IP="8.8.8.8"
printf '  Enviando 4 pacotes para servidor público (%s)... ' "$TARGET_IP"
PING_RES="$(LC_ALL=C ping -c 4 -W 3 "$TARGET_IP" 2>&1 || true)"
LOSS="100"
LOSS_RAW="100"
PING_PARSED=0

if printf '%s\n' "$PING_RES" | grep -q "packets transmitted"; then
  PING_PARSED=1
  LOSS_RAW="$(printf '%s\n' "$PING_RES" | LC_ALL=C awk -F',' '/packet loss/{for(i=1;i<=NF;i++) if($i ~ /packet loss/) {if (match($i, /[0-9]+(\.[0-9]+)?/)) print substr($i, RSTART, RLENGTH)}}')"
  [ -n "$LOSS_RAW" ] || LOSS_RAW="100"
  LOSS="$(LC_NUMERIC=C awk -v l="$LOSS_RAW" 'BEGIN{printf "%.0f", l}')"
  STATS="$(printf '%s\n' "$PING_RES" | LC_ALL=C awk -F'/' '/^rtt|^round-trip/{printf "Mín: %.1f ms | Méd: %.1f ms | Máx: %.1f ms", $4, $5, $6}')"

  if LC_NUMERIC=C awk -v l="$LOSS_RAW" 'BEGIN{exit !(l == 0)}'; then
    printf '\033[1;32m[OK - 0%% de Perda]\033[0m\n'
    printf '  Qualidade da Conexão: %s\n' "$STATS"
  elif LC_NUMERIC=C awk -v l="$LOSS_RAW" 'BEGIN{exit !(l > 0 && l < 100)}'; then
    printf '\033[1;33m[INSTÁVEL - %s%% de Perda de Pacotes]\033[0m\n' "$LOSS_RAW"
    printf '  Qualidade da Conexão: %s\n' "$STATS"
  else
    printf '\033[1;31m[FALHA NO PING - 100%% de Perda]\033[0m\n'
  fi
else
  printf '\033[1;31m[ERRO AO EXECUTAR PING]\033[0m\n'
fi

# Teste HTTP web adicional (não mascara perda parcial do ICMP)
HTTPS_OK=0
printf '  Testando navegação Web (HTTPS)... '
if command -v curl >/dev/null 2>&1; then
  if curl -sI -m 4 https://www.google.com >/dev/null 2>&1; then
    printf '\033[1;32m[OK]\033[0m (Tráfego Web HTTPS respondendo)\n'
    HTTPS_OK=1
  else
    printf '\033[1;31m[FALHA]\033[0m\n'
  fi
elif command -v wget >/dev/null 2>&1; then
  if wget -q --spider --timeout=4 https://www.google.com; then
    printf '\033[1;32m[OK]\033[0m (Tráfego Web HTTPS respondendo)\n'
    HTTPS_OK=1
  else
    printf '\033[1;31m[FALHA]\033[0m\n'
  fi
else
  echo "curl/wget não disponível para teste web."
fi

# 5. Parecer Técnico
echo
echo "================================================================="
if [ "$GW_OK" -eq 1 ] && [ "$DNS_OK" -eq 1 ] && [ "$PING_PARSED" -eq 1 ] && LC_NUMERIC=C awk -v l="$LOSS_RAW" 'BEGIN{exit !(l == 0)}'; then
  printf '  \033[1;32mPARECER: Rede e Internet 100%% operacionais (sem perda de pacotes).\033[0m\n'
elif [ "$GW_OK" -eq 1 ] && [ "$DNS_OK" -eq 0 ]; then
  printf '  \033[1;31mPARECER: Falha de DNS. Conectado ao roteador, mas sem resolução de nomes.\033[0m\n'
elif [ "$PING_PARSED" -eq 1 ] && LC_NUMERIC=C awk -v l="$LOSS_RAW" 'BEGIN{exit !(l > 0 && l < 100)}'; then
  printf '  \033[1;33mPARECER: Conexão instável com %s%% de perda de pacotes na internet.\033[0m\n' "$LOSS_RAW"
elif [ "$GW_OK" -eq 1 ] && [ "$DNS_OK" -eq 1 ] && [ "$HTTPS_OK" -eq 1 ] && [ "$LOSS" -eq 100 ]; then
  printf '  \033[1;33mPARECER: Navegação HTTPS ativa, mas ICMP (ping) bloqueado/100%% perdido.\033[0m\n'
elif [ "$GW_OK" -eq 0 ]; then
  printf '  \033[1;31mPARECER: Computador desconectado ou sem rota para o roteador local.\033[0m\n'
else
  printf '  \033[1;31mPARECER: Sem acesso à internet.\033[0m\n'
fi
echo "================================================================="

if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
