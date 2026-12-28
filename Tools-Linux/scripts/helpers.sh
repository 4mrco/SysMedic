#!/usr/bin/env bash
# helpers.sh — Funções utilitárias compartilhadas para o SysMedic Linux
# Importe com: source "$(dirname "${BASH_SOURCE[0]}")/helpers.sh"

have_tui() {
  command -v whiptail >/dev/null 2>&1 || command -v dialog >/dev/null 2>&1
}

pause_prompt() {
  [ "${SYSMEDIC_NO_PAUSE:-0}" = "1" ] && return 0
  echo
  read -rp "  [Pressione Enter para continuar] " _
}

# Imprime texto alinhado à direita por largura de caracteres UTF-8 (evita deslocamento por bytes multibyte)
pad_right() {
  local text="${1:-}"
  local width="${2:-0}"
  local char_len=0
  local _probe="á"
  if [ "${#_probe}" -eq 1 ]; then
    char_len=${#text}
  else
    char_len=$(LC_ALL=C.UTF-8 awk -v s="$text" 'BEGIN{print length(s)}' 2>/dev/null || printf '%s' "${#text}")
  fi
  printf '%s' "$text"
  if [ "$width" -gt "$char_len" ]; then
    printf '%*s' "$(( width - char_len ))" ""
  fi
}

# Trunca texto por contagem de caracteres UTF-8
truncate_utf8() {
  local text="${1:-}"
  local max_len="${2:-28}"
  local char_len=0
  local _probe="á"
  if [ "${#_probe}" -eq 1 ]; then
    char_len=${#text}
    if [ "$char_len" -gt "$max_len" ] && [ "$max_len" -gt 3 ]; then
      printf '%s...' "${text:0:$(( max_len - 3 ))}"
    else
      printf '%s' "$text"
    fi
  else
    LC_ALL=C.UTF-8 awk -v s="$text" -v m="$max_len" 'BEGIN{
      if (length(s) > m && m > 3) printf "%s...", substr(s, 1, m - 3);
      else printf "%s", s;
    }'
  fi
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

# Lê logs do kernel (journalctl ou dmesg, com elevação opcional)
# Retorna 0 se houver conteúdo legível, 1 se vazio/restrito.
read_kernel_log() {
  local allow_elevate="${1:-1}"
  local out=""

  if command -v journalctl >/dev/null 2>&1; then
    out="$(journalctl -k -b --no-pager 2>/dev/null || true)"
  fi

  if [ -z "$out" ]; then
    out="$(dmesg 2>/dev/null || true)"
  fi

  if [ -z "$out" ] && [ "$allow_elevate" = "1" ]; then
    if [ "$EUID" -eq 0 ] || (command -v sudo >/dev/null 2>&1 && sudo -n true 2>/dev/null) || [ -t 0 ]; then
      if command -v journalctl >/dev/null 2>&1; then
        out="$(run_as_root journalctl -k -b --no-pager 2>/dev/null || true)"
      fi
      if [ -z "$out" ]; then
        out="$(run_as_root dmesg 2>/dev/null || true)"
      fi
    fi
  fi

  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
  return 0
}

# Audita controladores PCI críticos sem driver ativo via lspci -k.
# Emite linhas "MISSING\t<dev>" ou "OPTIONAL\t<dev>" (quando há módulos no kernel sem bind).
# Retorna 2 se lspci não estiver disponível.
audit_pci_drivers() {
  command -v lspci >/dev/null 2>&1 || return 2
  LC_ALL=C lspci -k 2>/dev/null | LC_ALL=C awk '
    /^[0-9a-fA-F]{2,4}:[0-9a-fA-F]{2}\.[0-9a-fA-F]/ {
      if (act && !drv) {
        printf "%s\t%s\n", (has_mod ? "OPTIONAL" : "MISSING"), dev;
      }
      dev = $0;
      drv = 0;
      has_mod = 0;
      act = (tolower(dev) ~ /network|ethernet|wireless|vga|3d|display|audio|multimedia|sata|raid|non-volatile|bluetooth|communication/) ? 1 : 0;
      next;
    }
    /Kernel driver in use:/ { drv = 1; next; }
    /Kernel modules:/ { has_mod = 1; next; }
    END {
      if (act && !drv) {
        printf "%s\t%s\n", (has_mod ? "OPTIONAL" : "MISSING"), dev;
      }
    }
  '
}

# Extrai campo KEY="VALUE" de uma linha de lsblk -P sem usar eval
_lsblk_field() {
  local line="$1" key="$2"
  if [[ "$line" =~ (^|[[:space:]])${key}=\"([^\"]*)\" ]]; then
    printf '%s' "${BASH_REMATCH[2]}"
  fi
}

# Listar discos físicos usando pares chave=valor (suporta espaços em modelos)
# Formato de saída por linha: NAME SIZE MODEL TRAN (separado por tabulação)
list_disks() {
  if command -v lsblk >/dev/null 2>&1; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      local NAME="" SIZE="" MODEL="" TRAN=""
      NAME="$(_lsblk_field "$line" "NAME")"
      SIZE="$(_lsblk_field "$line" "SIZE")"
      MODEL="$(_lsblk_field "$line" "MODEL")"
      TRAN="$(_lsblk_field "$line" "TRAN")"
      [[ "$NAME" =~ ^(loop|zram|ram|fd|sr) ]] && continue
      [[ "$NAME" =~ ^mmcblk[0-9]+boot[0-9]+$ ]] && continue
      [ -n "$NAME" ] || continue
      printf '%s\t%s\t%s\t%s\n' "$NAME" "${SIZE:-desconhecido}" "${MODEL:-Dispositivo Genérico}" "${TRAN:-interno}"
    done < <(lsblk -d -P -o NAME,SIZE,MODEL,TRAN 2>/dev/null)
  fi
}

# Exibir discos em tabela formatada
disks_text() {
  printf '  '; pad_right "DISPOSITIVO" 12; printf ' '; pad_right "TAMANHO" 10; printf ' '; pad_right "MODELO" 28; printf ' '; pad_right "INTERFACE" 10; printf '\n'
  printf '  %-12s %-10s %-28s %-10s\n' "------------" "----------" "----------------------------" "----------"
  while IFS=$'\t' read -r name size model tran; do
    [ -n "$name" ] || continue
    local disp_model
    disp_model="$(truncate_utf8 "$model" 28)"
    printf '  '
    pad_right "/dev/$name" 12; printf ' '
    pad_right "$size" 10; printf ' '
    pad_right "$disp_model" 28; printf ' '
    pad_right "$tran" 10; printf '\n'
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

# Retorna o ponto de montagem de um caminho existente
path_mountpoint() {
  local p="$1"
  if command -v findmnt >/dev/null 2>&1; then
    findmnt -no TARGET -T "$p" 2>/dev/null || df -P "$p" 2>/dev/null | awk 'NR==2{print $6}'
  else
    df -P "$p" 2>/dev/null | awk 'NR==2{print $6}'
  fi
}

# Seleciona um diretório alvo seguro para testes de escrita em disco (benchmark/estresse),
# evitando gravar silenciosamente no próprio pendrive onde o SysMedic reside.
# Uso: TARGET="$(pick_storage_target "$HERE/../.." "${1:-}")"
pick_storage_target() {
  local sysmedic_root="$1"
  local requested="${2:-}"
  local sys_mount=""
  sys_mount="$(path_mountpoint "$sysmedic_root")"

  # Caminho explícito e diferente de "."
  if [ -n "$requested" ] && [ "$requested" != "." ]; then
    local req_real=""
    local req_mount=""
    if [ -d "$requested" ]; then
      req_real="$(cd "$requested" 2>/dev/null && pwd || echo "$requested")"
      req_mount="$(path_mountpoint "$req_real")"
      if [ -n "$sys_mount" ] && [ "$req_mount" = "$sys_mount" ]; then
        if [ -t 0 ] && [ -t 1 ]; then
          printf '  \033[1;33m[AVISO]\033[0m O diretório "%s" está no mesmo volume do SysMedic (%s).\n' "$req_real" "$sys_mount" >&2
          printf '  Gravar aqui pode desgastar ou medir o pendrive do técnico em vez do disco alvo.\n' >&2
          printf '  Deseja continuar mesmo assim? [s/N] > ' >&2
          read -r confirm
          case "$confirm" in
            s|S|sim|SIM|y|Y|yes|YES) ;;
            *) echo "  Operação cancelada." >&2; return 1 ;;
          esac
        else
          echo "ERRO: Recusando gravar automaticamente no volume do SysMedic ($sys_mount). Informe um diretório de disco local." >&2
          return 1
        fi
      fi
      printf '%s' "$req_real"
      return 0
    fi
    echo "ERRO: Diretório alvo não existe: $requested" >&2
    return 1
  fi

  # Listar partições/montagens locais graváveis (exclui tmpfs, squashfs, boot, etc.)
  local mounts=()
  local labels=()
  if command -v lsblk >/dev/null 2>&1; then
    while IFS= read -r line; do
      [ -n "$line" ] || continue
      local m_name="" m_mp="" m_fs="" m_tran=""
      read -r m_name m_mp m_fs m_tran <<<"$line"
      [ -n "$m_mp" ] || continue
      case "$m_fs" in
        ""|tmpfs|devtmpfs|squashfs|ramfs|proc|sysfs|efivarfs|swap|iso9660) continue ;;
      esac
      case "$m_mp" in
        /boot|/boot/*|/snap/*|/var/lib/snapd/*|/sys/*|/proc/*|/dev/*) continue ;;
      esac
      [ -d "$m_mp" ] && [ -w "$m_mp" ] || continue
      local tag=""
      if [ -n "$sys_mount" ] && [ "$m_mp" = "$sys_mount" ]; then
        tag=" [PENDRIVE SYSMEDIC]"
      fi
      mounts+=("$m_mp")
      labels+=("/dev/$m_name -> $m_mp ($m_fs${m_tran:+, $m_tran})$tag")
    done < <(lsblk -rn -o NAME,MOUNTPOINT,FSTYPE,TRAN 2>/dev/null || true)
  fi

  if [ ! -t 0 ] || [ ! -t 1 ]; then
    echo "ERRO: Nenhum diretório alvo explícito fornecido (recusando gravar em '.' / pendrive do técnico)." >&2
    if [ "${#labels[@]}" -gt 0 ]; then
      echo "  Montagens locais graváveis detectadas:" >&2
      for lbl in "${labels[@]}"; do
        echo "    - $lbl" >&2
      done
    fi
    return 1
  fi

  echo >&2
  echo "  Selecione o volume/diretório alvo para o teste de escrita em disco:" >&2
  if [ "${#mounts[@]}" -gt 0 ]; then
    for i in "${!mounts[@]}"; do
      printf '    %d) %s\n' "$(( i + 1 ))" "${labels[$i]}" >&2
    done
    printf '    0) Digitar outro caminho manualmente\n' >&2
    printf '  Escolha uma opção [1-%d ou 0, Enter para cancelar] > ' "${#mounts[@]}" >&2
    read -r idx
    [ -n "$idx" ] || { echo "  Operação cancelada." >&2; return 1; }
    local chosen=""
    if [ "$idx" = "0" ]; then
      printf '  Digite o caminho do diretório alvo > ' >&2
      read -r chosen
    elif [[ "$idx" =~ ^[0-9]+$ ]] && [ "$idx" -ge 1 ] && [ "$idx" -le "${#mounts[@]}" ]; then
      chosen="${mounts[$(( idx - 1 ))]}"
    else
      echo "  Opção inválida." >&2
      return 1
    fi
    [ -n "$chosen" ] && [ -d "$chosen" ] && [ -w "$chosen" ] || { echo "  Diretório inválido ou sem permissão de escrita." >&2; return 1; }
    local chosen_mount=""
    chosen_mount="$(path_mountpoint "$chosen")"
    if [ -n "$sys_mount" ] && [ "$chosen_mount" = "$sys_mount" ]; then
      printf '  \033[1;33m[AVISO]\033[0m "%s" está no mesmo volume do SysMedic (%s). Confirmar gravação? [s/N] > ' "$chosen" "$sys_mount" >&2
      read -r confirm
      case "$confirm" in
        s|S|sim|SIM|y|Y|yes|YES) ;;
        *) echo "  Operação cancelada." >&2; return 1 ;;
      esac
    fi
    printf '%s' "$chosen"
    return 0
  else
    printf '  Nenhuma montagem local gravável listada automaticamente.\n' >&2
    printf '  Digite o caminho do diretório alvo (Enter para cancelar) > ' >&2
    read -r chosen
    [ -n "$chosen" ] && [ -d "$chosen" ] && [ -w "$chosen" ] || { echo "  Operação cancelada ou diretório sem permissão de escrita." >&2; return 1; }
    local chosen_mount=""
    chosen_mount="$(path_mountpoint "$chosen")"
    if [ -n "$sys_mount" ] && [ "$chosen_mount" = "$sys_mount" ]; then
      printf '  \033[1;33m[AVISO]\033[0m "%s" está no mesmo volume do SysMedic (%s). Confirmar gravação? [s/N] > ' "$chosen" "$sys_mount" >&2
      read -r confirm
      case "$confirm" in
        s|S|sim|SIM|y|Y|yes|YES) ;;
        *) echo "  Operação cancelada." >&2; return 1 ;;
      esac
    fi
    printf '%s' "$chosen"
    return 0
  fi
}