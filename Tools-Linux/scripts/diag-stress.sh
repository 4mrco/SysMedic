#!/usr/bin/env bash
# diag-stress.sh — Teste de estresse e estabilidade térmica (Equivalente AIDA64 Estabilidade)
# Uso:
#   bash diag-stress.sh                 (modo interativo)
#   bash diag-stress.sh cpu 30
#   bash diag-stress.sh mem 30
#   bash diag-stress.sh disk 30 [dir]
#   bash diag-stress.sh all 60

set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

COMPONENT="${1:-}"
DUR="${2:-}"
DISK_DIR="${3:-}"

if [ -z "$COMPONENT" ]; then
  echo "================================================================="
  echo "  Teste de Estresse e Estabilidade Térmica"
  echo "================================================================="
  echo "  1) CPU (Carga máxima em todos os núcleos)"
  echo "  2) Memória RAM (Alocação e largura de banda)"
  echo "  3) Disco / Armazenamento (Gravação e leitura física)"
  echo "  4) Estresse Completo (CPU + RAM + Disco)"
  printf '  Selecione o teste [1-4] > '
  read -r c
  case "$c" in
    1) COMPONENT="cpu" ;;
    2) COMPONENT="mem" ;;
    3) COMPONENT="disk" ;;
    4) COMPONENT="all" ;;
    *) echo "Cancelado."; exit 0 ;;
  esac
fi

case "$COMPONENT" in
  cpu|mem|disk|all) ;;
  *) echo "ERRO: Componente inválido '$COMPONENT'. Use: cpu, mem, disk ou all." >&2; exit 1 ;;
esac

if [ -z "$DUR" ]; then
  printf '  Duração em segundos [30] > '
  read -r s
  DUR="${s:-30}"
fi

if ! [[ "$DUR" =~ ^[0-9]+$ ]] || [ "$DUR" -le 0 ]; then
  echo "ERRO: Duração inválida '$DUR'. Especifique um número positivo de segundos." >&2
  exit 1
fi

CORES=$(nproc 2>/dev/null || echo 1)
LOGF="$(mktemp /tmp/diag_stress.XXXXXX)"
DISK_TEST_FILE=""
PIDS=()

kill_tree() {
  local pid="$1" sig="${2:-TERM}"
  local children="" child=""
  if command -v pgrep >/dev/null 2>&1; then
    children="$(pgrep -P "$pid" 2>/dev/null || true)"
  elif command -v ps >/dev/null 2>&1; then
    children="$(ps -o pid= --ppid "$pid" 2>/dev/null || true)"
  fi
  for child in $children; do
    [ -n "$child" ] && kill_tree "$child" "$sig"
  done
  kill "-$sig" "$pid" 2>/dev/null || true
}

cleanup() {
  trap - INT TERM EXIT
  echo
  echo "  Finalizando processos de estresse em segundo plano..."
  local any_alive=0 pid=""
  for pid in "${PIDS[@]:-}"; do
    if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
      kill_tree "$pid" TERM
      any_alive=1
    fi
  done
  pkill -TERM -P $$ 2>/dev/null || true
  if [ "$any_alive" -eq 1 ]; then
    sleep 0.2
    for pid in "${PIDS[@]:-}"; do
      if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
        kill_tree "$pid" KILL
      fi
    done
  fi
  pkill -KILL -P $$ 2>/dev/null || true
  wait 2>/dev/null || true
  if [ -n "$DISK_TEST_FILE" ] && [ -f "$DISK_TEST_FILE" ]; then
    rm -f "$DISK_TEST_FILE" 2>/dev/null || true
  fi
  if [ -f "$LOGF" ]; then
    rm -f "$LOGF" 2>/dev/null || true
  fi
}

trap cleanup INT TERM EXIT

# --- CPU Stress ---
start_cpu() {
  if command -v stress-ng >/dev/null 2>&1; then
    stress-ng --cpu "$CORES" --timeout "${DUR}s" >/dev/null 2>&1 &
    PIDS+=($!)
  elif command -v stress >/dev/null 2>&1; then
    stress -c "$CORES" -t "$DUR" >/dev/null 2>&1 &
    PIDS+=($!)
  else
    for ((i=1; i<=CORES; i++)); do
      (
        local end=$(( $(date +%s) + DUR ))
        while [ "$(date +%s)" -lt "$end" ]; do
          :
        done
      ) &
      PIDS+=($!)
    done
  fi
}

# --- Memory Stress ---
start_mem() {
  local free_mb
  free_mb=$(free -m 2>/dev/null | awk '/^Mem:/{printf "%.0f", ($7 ? $7 : $4) * 0.70}' || echo 512)
  [ -n "$free_mb" ] && [ "$free_mb" -gt 64 ] 2>/dev/null || free_mb=256

  if command -v stress-ng >/dev/null 2>&1; then
    stress-ng --vm "$CORES" --vm-bytes 70% --timeout "${DUR}s" >/dev/null 2>&1 &
    PIDS+=($!)
  elif command -v python3 >/dev/null 2>&1; then
    python3 -c "
import sys, time, signal, multiprocessing

def mem_worker(mb, dur):
    signal.signal(signal.SIGTERM, lambda _s, _f: sys.exit(0))
    signal.signal(signal.SIGINT, lambda _s, _f: sys.exit(0))
    try:
        chunk = bytearray(mb * 1024 * 1024)
        end = time.time() + dur
        step = 4096
        while time.time() < end:
            for i in range(0, len(chunk), step):
                chunk[i] = (chunk[i] + 1) % 256
    except Exception:
        pass

if __name__ == '__main__':
    total_mb = int(sys.argv[1])
    dur = float(sys.argv[2])
    workers = max(1, min(multiprocessing.cpu_count(), 4))
    per_worker = max(32, total_mb // workers)
    procs = [multiprocessing.Process(target=mem_worker, args=(per_worker, dur)) for _ in range(workers)]

    def stop_workers(_sig, _fr):
        for p in procs:
            if p.is_alive():
                p.terminate()
        for p in procs:
            p.join(timeout=0.3)
        sys.exit(0)

    signal.signal(signal.SIGTERM, stop_workers)
    signal.signal(signal.SIGINT, stop_workers)

    for p in procs: p.start()
    for p in procs: p.join()
" "$free_mb" "$DUR" 2>/dev/null &
    PIDS+=($!)
  else
    start_cpu
  fi
}

# --- Disk Stress ---
start_disk() {
  local target_dir="$DISK_DIR"
  if [ -z "$target_dir" ] || [ ! -w "$target_dir" ]; then
    echo "ERRO: Diretório de teste de disco não selecionado ou sem permissão de escrita." >&2
    exit 1
  fi
  DISK_TEST_FILE="$target_dir/.diag_stress_io.$$"

  (
    trap 'kill $(jobs -p) 2>/dev/null || true; rm -f "$DISK_TEST_FILE" 2>/dev/null || true; exit 0' TERM INT
    local end=$(( $(date +%s) + DUR ))
    while [ "$(date +%s)" -lt "$end" ]; do
      dd if=/dev/zero of="$DISK_TEST_FILE" bs=1M count=128 oflag=dsync conv=fsync 2>/dev/null &
      wait $! || break
      dd if="$DISK_TEST_FILE" of=/dev/null bs=1M 2>/dev/null &
      wait $! || break
      rm -f "$DISK_TEST_FILE" 2>/dev/null || true
    done
  ) &
  PIDS+=($!)
}

# Helper to find CPU temperature
get_cpu_temp() {
  local temp=0
  # Search for known CPU sensor chips first
  for h in /sys/class/hwmon/hwmon*; do
    [ -d "$h" ] || continue
    local name=""
    [ -f "$h/name" ] && name=$(cat "$h/name" 2>/dev/null || true)
    case "$name" in
      coretemp|k10temp|zenpower|cpu*)
        for f in "$h"/temp*_input; do
          [ -f "$f" ] || continue
          local v
          v=$(cat "$f" 2>/dev/null || true)
          if [ -n "$v" ] && [ "$v" -gt "$temp" ] 2>/dev/null; then
            temp="$v"
          fi
        done
        ;;
    esac
  done

  # Fallback to thermal zones if no hwmon coretemp/k10temp
  if [ "$temp" -eq 0 ]; then
    for tz in /sys/class/thermal/thermal_zone*; do
      [ -d "$tz" ] || continue
      local type=""
      [ -f "$tz/type" ] && type=$(cat "$tz/type" 2>/dev/null || true)
      case "$type" in
        *cpu*|*pkg*|*x86*)
          if [ -f "$tz/temp" ]; then
            local v
            v=$(cat "$tz/temp" 2>/dev/null || true)
            if [ -n "$v" ] && [ "$v" -gt "$temp" ] 2>/dev/null; then
              temp="$v"
            fi
          fi
          ;;
      esac
    done
  fi

  # Final fallback: any hwmon temp sensor
  if [ "$temp" -eq 0 ]; then
    for f in /sys/class/hwmon/hwmon*/temp*_input; do
      [ -f "$f" ] || continue
      local v
      v=$(cat "$f" 2>/dev/null || true)
      if [ -n "$v" ] && [ "$v" -gt "$temp" ] 2>/dev/null; then
        temp="$v"
      fi
    done
  fi

  if [ "$temp" -gt 0 ] 2>/dev/null; then
    LC_NUMERIC=C awk -v x="$temp" 'BEGIN{printf "%.1f", x/1000}'
  else
    echo "N/A"
  fi
}

if [ "$COMPONENT" = "disk" ] || [ "$COMPONENT" = "all" ]; then
  DISK_DIR="$(pick_storage_target "$HERE/../.." "$DISK_DIR")" || exit 1
fi

echo
echo "================================================================="
echo "  Iniciando Teste de Estresse: $COMPONENT ($CORES núcleo(s), ${DUR}s)"
[ -n "$DISK_DIR" ] && echo "  Volume de teste de disco: $DISK_DIR"
echo "  Pressione Ctrl+C para interromper a qualquer momento."
echo "================================================================="

case "$COMPONENT" in
  cpu)  start_cpu ;;
  mem)  start_mem ;;
  disk) start_disk ;;
  all)  start_cpu; start_mem; start_disk ;;
  *)    echo "ERRO: Componente inválido '$COMPONENT'. Use: cpu, mem, disk ou all." >&2; exit 1 ;;
esac

START_TIME=$(date +%s)
END_TIME=$(( START_TIME + DUR ))

while [ "$(date +%s)" -lt "$END_TIME" ]; do
  ELAPSED=$(( $(date +%s) - START_TIME ))
  REMAIN=$(( DUR - ELAPSED ))
  [ "$REMAIN" -lt 0 ] && REMAIN=0
  TEMP="$(get_cpu_temp)"
  MSG="[$(date +%T)] Restante: ${REMAIN}s | Temp CPU: ${TEMP}°C"
  printf '  %s\n' "$MSG"
  echo "$TEMP" >> "$LOGF"
  sleep 2
done

echo
echo "--- Teste de Estresse Concluído ---"
if [ -s "$LOGF" ]; then
  MAX_TEMP=$(grep -v "N/A" "$LOGF" | sort -n | tail -1 || echo "N/A")
  MIN_TEMP=$(grep -v "N/A" "$LOGF" | sort -n | head -1 || echo "N/A")
  echo "  Temperatura Mínima da CPU: ${MIN_TEMP}°C"
  echo "  Temperatura Máxima (Pico):  ${MAX_TEMP}°C"
fi

if [ -t 0 ] && [ -t 1 ]; then
  pause_prompt
fi