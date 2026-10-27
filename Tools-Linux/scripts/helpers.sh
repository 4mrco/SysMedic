#!/usr/bin/env bash
# helpers.sh — Funções utilitárias compartilhadas para o SysMedic Linux
# Importe com: source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

have_tui() {
  command -v whiptail >/dev/null 2>&1 || command -v dialog >/dev/null 2>&1
}

pause_prompt() {
  echo
  read -rp "  [Pressione Enter para continuar] " _
}

# Executa comando como root usando sudo/pkexec se necessário
run_as_root() {
  if [ "$EUID" -eq 0 ]; then
    "$@"
  elif sudo -n true 2>/dev/null; then
    sudo -n "$@"
  elif [ -t 0 ] && command -v sudo >/dev/null 2>&1; then
    sudo "$@"
  elif [ -t 0 ] && command -v pkexec >/dev/null 2>&1; then
    pkexec "$@"
  else
    "$@"
  fi
}

# Listar discos físicos usando pares chave=valor (suporta espaços em modelos)
# Formato de saída por linha: NAME SIZE MODEL TRAN (separado por tabulação)
list_disks() {
  if command -v lsblk >/dev/null 2>&1; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      local NAME="" SIZE="" MODEL="" TRAN=""
      eval "$line" 2>/dev/null || continue
      [[ "$NAME" =~ ^(loop|zram|ram|fd) ]] && continue
      [ -n "$NAME" ] || continue
      printf '%s\t%s\t%s\t%s\n' "$NAME" "${SIZE:-desconhecido}" "${MODEL:-Dispositivo Genérico}" "${TRAN:-interno}"
    done < <(lsblk -d -P -o NAME,SIZE,MODEL,TRAN 2>/dev/null)
  fi
}

# Exibir discos em tabela formatada
disks_text() {
  printf '  %-12s %-10s %-28s %-10s\n' "DISPOSITIVO" "TAMANHO" "MODELO" "INTERFACE"
  printf '  %-12s %-10s %-28s %-10s\n' "------------" "----------" "----------------------------" "----------"
  while IFS=$'\t' read -r name size model tran; do
    [ -n "$name" ] || continue
    printf '  %-12s %-10s %-28s %-10s\n' "/dev/$name" "$size" "$model" "$tran"
  done < <(list_disks)
}

# Selecionador interativo de discos
# $1 = texto do prompt
# $2 = usar whiptail se disponível (1) ou texto puro (0)
pick_disk() {
  local prompt="${1:-Escolha um disco}"
  local tui="${2:-0}"
  local selected=""

  if [ "$tui" = "1" ] && have_tui; then
    local opts=()
    while IFS=$'\t' read -r name size model tran; do
      [ -n "$name" ] || continue
      opts+=("/dev/$name" "$size | $model ($tran)")
    done < <(list_disks)

    if [ "${#opts[@]}" -eq 0 ]; then
      echo "  Nenhum dispositivo de armazenamento físico encontrado." >&2
      return 1
    fi

    if command -v whiptail >/dev/null 2>&1; then
      selected=$(whiptail --title "Seleção de Disco" --menu "$prompt" 18 70 8 "${opts[@]}" 3>&1 1>&2 2>&3) || return 1
    else
      selected=$(dialog --stdout --title "Seleção de Disco" --menu "$prompt" 18 70 8 "${opts[@]}") || return 1
    fi

    [ -n "$selected" ] || return 1
    echo "$selected"
    return 0
  else
    echo >&2
    disks_text >&2
    echo >&2
    printf '  %s (ex: sda ou nvme0n1, Enter para cancelar) > ' "$prompt" >&2
    read -r sel
    [ -n "$sel" ] || return 1
    case "$sel" in
      /dev/*) printf '%s\n' "$sel" ;;
      *)      printf '/dev/%s\n' "$sel" ;;
    esac
    return 0
  fi
}