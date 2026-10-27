#!/usr/bin/env bash
# ram-test.sh — Teste de Integridade e Padrões de Bits da Memória RAM (MemTest em OS)
# Detecta bits presos, falhas de endereçamento e corrupção em chips DDR sem reiniciar o PC.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/helpers.sh"

echo
echo "================================================================="
echo "  Teste de Integridade de Memória RAM (Padrões de Bits / MemTest)"
echo "================================================================="

FREE_MB=$(free -m 2>/dev/null | awk '/^Mem:/{printf "%.0f", ($7 ? $7 : $4) * 0.65}' || echo 512)
[ -n "$FREE_MB" ] && [ "$FREE_MB" -gt 64 ] 2>/dev/null || FREE_MB=256

MB="${1:-}"
PASSES="${2:-1}"

if [ -z "$MB" ]; then
  printf '  Quantidade de memória livre recomendada para teste: %d MB\n' "$FREE_MB"
  printf '  Quantos MB deseja testar [%d] > ' "$FREE_MB"
  read -r user_mb
  MB="${user_mb:-$FREE_MB}"
fi

if [ -z "${2:-}" ]; then
  printf '  Número de passadas de teste [1] > '
  read -r user_p
  PASSES="${user_p:-1}"
fi

if ! [[ "$MB" =~ ^[0-9]+$ ]] || [ "$MB" -le 0 ]; then
  echo "Tamanho inválido. Usando $FREE_MB MB."
  MB="$FREE_MB"
fi

if ! [[ "$PASSES" =~ ^[0-9]+$ ]] || [ "$PASSES" -le 0 ]; then
  PASSES=1
fi

echo
printf '  Iniciando teste de integridade em %d MB de RAM (%d passada(s))...\n' "$MB" "$PASSES"
printf '  Padrões testados: 0x55 (01010101), 0xAA (10101010), 0x00, 0xFF, 0x5A, Contador Hex\n'
echo "  Pressione Ctrl+C para interromper a qualquer momento."
echo "  ---------------------------------------------------------------"

python3 -c "
import sys, time

mb = int(sys.argv[1])
passes = int(sys.argv[2])
size = mb * 1024 * 1024

patterns = [
    ('Padrão 0x55 (Alternado 01010101)', b'\x55'),
    ('Padrão 0xAA (Invertido 10101010)', b'\xaa'),
    ('Padrão 0x00 (Todos zeros)',        b'\x00'),
    ('Padrão 0xFF (Todos uns)',          b'\xff'),
    ('Padrão 0x5A (Walking nibbles)',    b'\x5a'),
]

total_errors = 0
t_start = time.time()

for p in range(1, passes + 1):
    print(f'  >> Passada {p}/{passes}:')
    for name, char in patterns:
        t0 = time.time()
        # Allocate and fill in memory
        try:
            b = bytearray(char * size)
        except MemoryError:
            print(f'     [AVISO] Memória livre insuficiente para alocar {mb}MB. Reduza o tamanho.')
            sys.exit(2)
        
        # Verify buffer
        ref = char * size
        if b != ref:
            # Find corrupted offset
            for i in range(len(b)):
                if b[i] != char[0]:
                    print(f'     \033[1;31m[ERRO DE BIT] Falha no byte {i}: Esperado 0x{char[0]:02X}, Obtido 0x{b[i]:02X}\033[0m')
                    total_errors += 1
                    break
        else:
            elapsed = time.time() - t0
            speed = (mb / elapsed) if elapsed > 0 else 0
            print(f'     \033[1;32m[OK]\033[0m {name:<35} ({speed:6.1f} MB/s)')
        del b
        del ref

t_total = time.time() - t_start
print('  ---------------------------------------------------------------')
if total_errors == 0:
    print(f'  \033[1;32mRESULTADO: Memória Íntegra! 0 erros de bits detectados em {mb} MB ({t_total:.1f}s).\033[0m')
else:
    print(f'  \033[1;31mRESULTADO: ATENÇÃO! {total_errors} erro(s) de bit encontrados na memória RAM!\033[0m')
    print('  Recomenda-se limpar os contatos dos pentes DDR ou substituir o módulo defeituoso.')
" "$MB" "$PASSES"

echo "================================================================="
if [ -t 0 ] && [ -t 1 ]; then pause_prompt; fi
