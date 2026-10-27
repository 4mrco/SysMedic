#!/usr/bin/env bash
# disk-benchmark.sh — Equivalente CLI ao CrystalDiskMark (Direct I/O, funciona em qualquer lugar)
# Uso:
#   bash disk-benchmark.sh [diretório-alvo]

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

TARGET_DIR="${1:-.}"

if [ ! -d "$TARGET_DIR" ] || [ ! -w "$TARGET_DIR" ]; then
  echo "Destino '$TARGET_DIR' não possui permissão de escrita ou não existe."
  TARGET_DIR="$HOME"
  echo "Executando benchmark na pasta do usuário: $TARGET_DIR"
fi

TEST_FILE="$TARGET_DIR/.pendrive_disk_bench.$$"

cleanup() {
  rm -f "$TEST_FILE" 2>/dev/null || true
}
trap cleanup INT TERM EXIT

echo
echo "================================================================="
echo "  Benchmark de Leitura e Gravação de Disco (Equiv. CrystalDiskMark)"
echo "  Diretório de Teste: $(cd "$TARGET_DIR" && pwd)"
echo "================================================================="
echo

# Se fio estiver disponível no sistema
if command -v fio >/dev/null 2>&1; then
  echo "Executando benchmark com fio..."
  fio --name=seq_write --directory="$TARGET_DIR" --rw=write --bs=1m --size=256m --direct=1 --ioengine=sync --runtime=10 --time_based=0 \
      --name=seq_read  --directory="$TARGET_DIR" --rw=read  --bs=1m --size=256m --direct=1 --ioengine=sync --runtime=10 --time_based=0 \
      --output-format=terse | awk -F';' '
        NR==1 { printf "  Gravação Sequencial (1MiB): %.2f MB/s\n", $48 / 1024 }
        NR==2 { printf "  Leitura Sequencial  (1MiB): %.2f MB/s\n", $7 / 1024 }
      '
  echo
else
  # Benchmark nativo com Direct I/O
  TEST_SIZE_MB=256
  echo "Executando Gravação Sequencial de 256 MB (Direct I/O)..."
  
  # Medir gravação
  START_W=$(date +%s%N)
  dd if=/dev/zero of="$TEST_FILE" bs=1M count="$TEST_SIZE_MB" oflag=dsync conv=fsync status=none
  END_W=$(date +%s%N)
  
  DURATION_W_MS=$(( (END_W - START_W) / 1000000 ))
  [ "$DURATION_W_MS" -le 0 ] && DURATION_W_MS=1
  WRITE_SPEED=$(awk -v sz="$TEST_SIZE_MB" -v ms="$DURATION_W_MS" 'BEGIN{printf "%.2f", (sz * 1000) / ms}')

  echo "Executando Leitura Sequencial de 256 MB (Direct I/O)..."
  
  # Medir leitura
  START_R=$(date +%s%N)
  dd if="$TEST_FILE" of=/dev/null bs=1M iflag=direct status=none 2>/dev/null || dd if="$TEST_FILE" of=/dev/null bs=1M status=none
  END_R=$(date +%s%N)

  DURATION_R_MS=$(( (END_R - START_R) / 1000000 ))
  [ "$DURATION_R_MS" -le 0 ] && DURATION_R_MS=1
  READ_SPEED=$(awk -v sz="$TEST_SIZE_MB" -v ms="$DURATION_R_MS" 'BEGIN{printf "%.2f", (sz * 1000) / ms}')

  echo
  printf '  \033[1;32mGravação Sequencial: %10s MB/s\033[0m\n' "$WRITE_SPEED"
  printf '  \033[1;32mLeitura Sequencial:  %10s MB/s\033[0m\n' "$READ_SPEED"
fi

cleanup
echo
echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi
