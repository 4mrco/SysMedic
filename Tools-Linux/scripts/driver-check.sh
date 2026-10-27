#!/usr/bin/env bash
# driver-check.sh — Verificador de Drivers Faltando ou em Conflito (Driver & Hardware Status)
# Identifica dispositivos PCI/USB sem driver ativo no kernel ou falhas de carregamento de módulos.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

echo
echo "================================================================="
echo "  Verificação de Drivers e Dispositivos de Hardware"
echo "================================================================="
echo "  Escaneando barramentos PCI, PCIe e USB em busca de dispositivos sem driver..."

MISSING_COUNT=0

echo
echo "--- 1. Dispositivos PCI/PCIe Críticos (Rede, Vídeo, Áudio, Storage) ---"
if command -v lspci >/dev/null 2>&1; then
  # Parse blocks in lspci -k
  CURRENT_DEV=""
  HAS_DRIVER=0
  IS_ACTIONABLE=0

  while IFS= read -r line || [ -n "$line" ]; do
    if [[ "$line" =~ ^[0-9a-f]{2}:[0-9a-f]{2}\.[0-9a-f] ]]; then
      # Print previous device if it was actionable and lacked driver
      if [ -n "$CURRENT_DEV" ] && [ "$IS_ACTIONABLE" -eq 1 ] && [ "$HAS_DRIVER" -eq 0 ]; then
        printf '  \033[1;31m[SEM DRIVER]\033[0m %s\n' "$CURRENT_DEV"
        MISSING_COUNT=$(( MISSING_COUNT + 1 ))
      fi

      CURRENT_DEV="$line"
      HAS_DRIVER=0
      IS_ACTIONABLE=0

      # Check if this is an actionable device class
      if echo "$line" | grep -qiE "Network|Ethernet|Wireless|VGA|3D|Display|Audio|SATA|RAID|Non-Volatile|Bluetooth|Communication"; then
        IS_ACTIONABLE=1
      fi
    elif [[ "$line" =~ "Kernel driver in use:" ]]; then
      HAS_DRIVER=1
    fi
  done < <(lspci -k 2>/dev/null)

  # Check last device
  if [ -n "$CURRENT_DEV" ] && [ "$IS_ACTIONABLE" -eq 1 ] && [ "$HAS_DRIVER" -eq 0 ]; then
    printf '  \033[1;31m[SEM DRIVER]\033[0m %s\n' "$CURRENT_DEV"
    MISSING_COUNT=$(( MISSING_COUNT + 1 ))
  fi

  if [ "$MISSING_COUNT" -eq 0 ]; then
    printf '  \033[1;32m[OK]\033[0m Todos os controladores PCI essenciais possuem drivers de kernel ativos.\n'
  fi
else
  echo "  (Comando lspci não disponível)"
fi

echo
echo "--- 2. Dispositivos USB Conectados ---"
USB_COUNT=0
USB_NO_DRIVER=0
for dev in /sys/bus/usb/devices/*; do
  [ -d "$dev" ] || continue
  [ -f "$dev/bInterfaceClass" ] || continue
  
  # Ignore root hubs and standard HID interfaces
  CLASS="$(cat "$dev/bInterfaceClass" 2>/dev/null || echo "")"
  [ "$CLASS" = "09" ] && continue # Hub

  USB_COUNT=$(( USB_COUNT + 1 ))
  if [ ! -e "$dev/driver" ]; then
    PARENT="$(dirname "$dev")"
    PRODUCT="$(cat "$PARENT/product" 2>/dev/null || echo "Dispositivo USB")"
    ID_VEND="$(cat "$PARENT/idVendor" 2>/dev/null || echo "N/A")"
    ID_PROD="$(cat "$PARENT/idProduct" 2>/dev/null || echo "N/A")"
    printf '  \033[1;33m[USB SEM DRIVER]\033[0m %s (ID: %s:%s)\n' "$PRODUCT" "$ID_VEND" "$ID_PROD"
    USB_NO_DRIVER=$(( USB_NO_DRIVER + 1 ))
  fi
done

if [ "$USB_NO_DRIVER" -eq 0 ]; then
  printf '  \033[1;32m[OK]\033[0m Todos os dispositivos USB periféricos possuem drivers associados.\n'
fi

echo
echo "--- 3. Falhas de Carregamento de Firmware ou Módulos ---"
FIRMWARE_ERRS="$(dmesg 2>/dev/null | grep -iE "Direct firmware load.*failed|failed to load firmware|module.*not found" | tail -5 || true)"
if [ -n "$FIRMWARE_ERRS" ]; then
  printf '  \033[1;33m[AVISO DE FIRMWARE]\033[0m Foram encontradas solicitações de firmware não atendidas:\n'
  echo "$FIRMWARE_ERRS" | sed 's/^/     /'
  MISSING_COUNT=$(( MISSING_COUNT + 1 ))
else
  printf '  \033[1;32m[OK]\033[0m Nenhuma falha crítica de carregamento de firmware detectada.\n'
fi

echo
echo "================================================================="
if [ "$MISSING_COUNT" -eq 0 ] && [ "$USB_NO_DRIVER" -eq 0 ]; then
  printf '  \033[1;32mPARECER: Todos os drivers e periféricos estão devidamente reconhecidos e funcionais.\033[0m\n'
else
  printf '  \033[1;31mPARECER: Atenção! Há dispositivos que requerem instalação de drivers ou firmware.\033[0m\n'
fi
echo "================================================================="

if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
