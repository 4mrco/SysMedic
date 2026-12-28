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
OPTIONAL_COUNT=0
UNVERIFIED_COUNT=0

echo
echo "--- 1. Dispositivos PCI/PCIe Críticos (Rede, Vídeo, Áudio, Storage) ---"
PCI_AUDIT=""
PCI_RC=0
PCI_AUDIT="$(audit_pci_drivers)" || PCI_RC=$?
if [ "$PCI_RC" -eq 2 ]; then
  printf '  \033[1;33m[NÃO TESTADO]\033[0m Comando lspci não disponível.\n'
  UNVERIFIED_COUNT=$(( UNVERIFIED_COUNT + 1 ))
else
  if [ -n "$PCI_AUDIT" ]; then
    while IFS=$'\t' read -r status dev; do
      [ -n "$status" ] || continue
      if [ "$status" = "MISSING" ]; then
        printf '  \033[1;31m[SEM DRIVER]\033[0m %s\n' "$dev"
        MISSING_COUNT=$(( MISSING_COUNT + 1 ))
      elif [ "$status" = "OPTIONAL" ]; then
        printf '  \033[1;33m[INATIVO / OPCIONAL]\033[0m %s (módulo presente no kernel, sem bind ativo)\n' "$dev"
        OPTIONAL_COUNT=$(( OPTIONAL_COUNT + 1 ))
      fi
    done <<< "$PCI_AUDIT"
  fi

  if [ "$MISSING_COUNT" -eq 0 ] && [ "$OPTIONAL_COUNT" -eq 0 ]; then
    printf '  \033[1;32m[OK]\033[0m Todos os controladores PCI essenciais possuem drivers de kernel ativos.\n'
  elif [ "$MISSING_COUNT" -eq 0 ]; then
    printf '  \033[1;32m[OK]\033[0m Nenhum controlador PCI sem módulo de kernel; %d dispositivo(s) opcional(is)/inativo(s).\n' "$OPTIONAL_COUNT"
  fi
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
KLOG=""
if KLOG="$(read_kernel_log 1)"; then
  FIRMWARE_RAW="$(printf '%s\n' "$KLOG" | grep -iE "Direct firmware load.*failed|failed to load firmware|module.*not found" | grep -viE "falling back to|fallback|optional|regulatory\.db" || true)"
  if [ -n "$FIRMWARE_RAW" ] && printf '%s\n' "$KLOG" | grep -qiE "iwlwifi.*loaded firmware version"; then
    FIRMWARE_RAW="$(printf '%s\n' "$FIRMWARE_RAW" | grep -viE "Direct firmware load for iwlwifi-.* failed with error -2" || true)"
  fi
  FIRMWARE_ERRS="$(printf '%s\n' "$FIRMWARE_RAW" | tail -5 || true)"
  if [ -n "$FIRMWARE_ERRS" ]; then
    printf '  \033[1;33m[AVISO DE FIRMWARE]\033[0m Foram encontradas solicitações de firmware não atendidas:\n'
    printf '%s\n' "$FIRMWARE_ERRS" | sed 's/^/     /'
    MISSING_COUNT=$(( MISSING_COUNT + 1 ))
  else
    printf '  \033[1;32m[OK]\033[0m Nenhuma falha crítica de carregamento de firmware detectada.\n'
  fi
else
  printf '  \033[1;33m[NÃO TESTADO / SEM PERMISSÃO]\033[0m Logs do kernel indisponíveis ou restritos (dmesg_restrict).\n'
  UNVERIFIED_COUNT=$(( UNVERIFIED_COUNT + 1 ))
fi

echo
echo "================================================================="
EXIT_CODE=0
if [ "$MISSING_COUNT" -gt 0 ] || [ "$USB_NO_DRIVER" -gt 0 ]; then
  printf '  \033[1;31mPARECER: Atenção! Há dispositivos que requerem instalação de drivers ou firmware.\033[0m\n'
elif [ "$UNVERIFIED_COUNT" -gt 0 ]; then
  printf '  \033[1;33mPARECER PARCIAL: Sem falhas visíveis, mas itens não puderam ser verificados (execute com sudo).\033[0m\n'
  EXIT_CODE=2
else
  printf '  \033[1;32mPARECER: Todos os drivers e periféricos estão devidamente reconhecidos e funcionais.\033[0m\n'
fi
echo "================================================================="

if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
exit "$EXIT_CODE"
