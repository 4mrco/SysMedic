#!/usr/bin/env bash
# disk-benchmark.sh — Equivalente CLI ao CrystalDiskMark (Direct I/O, funciona em qualquer lugar)
# Uso:
#   bash disk-benchmark.sh [diretório-alvo]

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

TARGET_DIR="$(pick_storage_target "$HERE/../.." "${1:-}")" || exit 1

TEST_FILE="$TARGET_DIR/.pendrive_disk_bench.$$"

cleanup() {
  rm -f "$TEST_FILE" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

now_ms() {
  local ns
  ns="$(date +%s%N 2>/dev/null || true)"
  if [[ "$ns" =~ ^[0-9]+$ ]] && [ "${#ns}" -gt 12 ]; then
    printf '%s\n' "$(( ns / 1000000 ))"
    return 0
  fi
  if command -v python3 >/dev/null 2>&1; then
    python3 -c 'import time; print(int(time.monotonic() * 1000))'
    return 0
  fi
  if [ -r /proc/uptime ]; then
    LC_NUMERIC=C awk '{printf "%.0f\n", $1 * 1000}' /proc/uptime
    return 0
  fi
  printf '%s\n' "$(( $(date +%s) * 1000 ))"
}

drop_file_cache() {
  local f="$1"
  if command -v python3 >/dev/null 2>&1 && [ -f "$f" ]; then
    python3 -c '
import os, sys
p = sys.argv[1]
try:
    fd = os.open(p, os.O_RDONLY)
    try:
        os.posix_fadvise(fd, 0, 0, os.POSIX_FADV_DONTNEED)
    finally:
        os.close(fd)
except Exception:
    pass
' "$f" 2>/dev/null || true
  fi
}

echo
echo "================================================================="
echo "  Benchmark de Leitura e Gravação de Disco (Equiv. CrystalDiskMark)"
echo "  Diretório de Teste: $(cd "$TARGET_DIR" && pwd)"
echo "================================================================="
echo

# Se fio estiver disponível no sistema
if command -v fio >/dev/null 2>&1; then
  echo "Executando benchmark com fio (Direct I/O)..."
  FIO_OUT=""
  FIO_RC=0
  FIO_OUT="$(fio --filename="$TEST_FILE" --stonewall \
      --name=seq_write --rw=write --bs=1m --size=256m --direct=1 --ioengine=sync --runtime=10 --time_based=0 \
      --name=seq_read  --rw=read  --bs=1m --size=256m --direct=1 --ioengine=sync --runtime=10 --time_based=0 \
      --output-format=terse 2>&1)" || FIO_RC=$?

  if [ "$FIO_RC" -ne 0 ] || [ "$(printf '%s\n' "$FIO_OUT" | grep -c ';')" -lt 2 ]; then
    printf '  \033[1;33m[AVISO]\033[0m O_DIRECT não suportado neste filesystem; repetindo fio com --direct=0 e fsync...\n'
    rm -f "$TEST_FILE" 2>/dev/null || true
    FIO_OUT="$(fio --filename="$TEST_FILE" --stonewall \
        --name=seq_write --rw=write --bs=1m --size=256m --direct=0 --fsync_on_close=1 --ioengine=sync --runtime=10 --time_based=0 \
        --name=seq_read  --rw=read  --bs=1m --size=256m --direct=0 --invalidate=1 --ioengine=sync --runtime=10 --time_based=0 \
        --output-format=terse)"
  fi

  printf '%s\n' "$FIO_OUT" | LC_NUMERIC=C awk -F';' '
    NF >= 48 {
      idx++;
      if (idx == 1) printf "  Gravação Sequencial (1MiB): %.2f MB/s\n", $48 / 1024;
      if (idx == 2) printf "  Leitura Sequencial  (1MiB): %.2f MB/s\n", $7 / 1024;
    }
  '
  echo
else
  # Benchmark nativo com Direct I/O e fallback consciente de cache
  TEST_SIZE_MB=256
  echo "Executando Gravação Sequencial de 256 MB..."

  START_W=$(now_ms)
  if ! dd if=/dev/zero of="$TEST_FILE" bs=1M count="$TEST_SIZE_MB" oflag=direct conv=fsync status=none 2>/dev/null; then
    dd if=/dev/zero of="$TEST_FILE" bs=1M count="$TEST_SIZE_MB" oflag=dsync conv=fsync status=none
  fi
  END_W=$(now_ms)

  DURATION_W_MS=$(( END_W - START_W ))
  [ "$DURATION_W_MS" -le 0 ] && DURATION_W_MS=1
  WRITE_SPEED=$(LC_NUMERIC=C awk -v sz="$TEST_SIZE_MB" -v ms="$DURATION_W_MS" 'BEGIN{printf "%.2f", (sz * 1000) / ms}')

  drop_file_cache "$TEST_FILE"
  echo "Executando Leitura Sequencial de 256 MB..."

  READ_CACHED=0
  START_R=$(now_ms)
  if ! dd if="$TEST_FILE" of=/dev/null bs=1M iflag=direct status=none 2>/dev/null; then
    if ! dd if="$TEST_FILE" of=/dev/null bs=1M iflag=nocache status=none 2>/dev/null; then
      READ_CACHED=1
      dd if="$TEST_FILE" of=/dev/null bs=1M status=none
    fi
  fi
  END_R=$(now_ms)

  DURATION_R_MS=$(( END_R - START_R ))
  [ "$DURATION_R_MS" -le 0 ] && DURATION_R_MS=1
  READ_SPEED=$(LC_NUMERIC=C awk -v sz="$TEST_SIZE_MB" -v ms="$DURATION_R_MS" 'BEGIN{printf "%.2f", (sz * 1000) / ms}')

  echo
  printf '  \033[1;32mGravação Sequencial: %10s MB/s\033[0m\n' "$WRITE_SPEED"
  printf '  \033[1;32mLeitura Sequencial:  %10s MB/s\033[0m\n' "$READ_SPEED"
  if [ "$READ_CACHED" -eq 1 ]; then
    printf '  \033[1;33m[AVISO]\033[0m O_DIRECT/nocache indisponível neste filesystem; a leitura pode refletir cache de página da RAM.\n'
  fi
fi

cleanup
echo
echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi
