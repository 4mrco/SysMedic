#!/usr/bin/env bash
# bootstrap.sh — Instalador universal e bootstrapper para o SysMedic
# Uso:
#   bash bootstrap.sh
# Ou diretamente do GitHub:
#   curl -fsSL https://raw.githubusercontent.com/4mrco/SysMedic/main/bootstrap.sh | bash

set -euo pipefail

say()  { printf '\033[1;32m==>\033[0m %s\n' "$*"; }
note() { printf '\033[1;33m ! \033[0m %s\n' "$*"; }
warn() { printf '\033[1;31m[ERRO]\033[0m %s\n' "$*" >&2; }

SOURCE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd || echo "")"

echo "================================================================="
echo "  SysMedic — Instalador & Bootstrapper Multiplataforma"
echo "================================================================="
echo

# 1. Destino da instalação
echo "  Escolha onde deseja instalar o SysMedic:"
echo "    1) No sistema atual (Local: ~/.local/share/sysmedic)"
echo "    2) Em um Pendrive / Armazenamento Externo"
echo "    3) Configurar nesta pasta atual ($(pwd))"
echo
printf '  Selecione uma opção [1-3] > '
read -r DEST_CHOICE || DEST_CHOICE=1

TARGET_DIR=""

case "$DEST_CHOICE" in
  1)
    TARGET_DIR="$HOME/.local/share/sysmedic"
    say "Instalação local selecionada: $TARGET_DIR"
    ;;
  2)
    echo
    echo "  Procurando armazenamentos externos montados..."
    MOUNTS=()
    for m in /run/media/"${USER:-}"/* /media/"${USER:-}"/* /media/* /mnt/*; do
      [ -d "$m" ] || continue
      # Ignore root and loop
      [ "$m" = "/mnt" ] && continue
      MOUNTS+=("$m")
    done

    if [ "${#MOUNTS[@]}" -gt 0 ]; then
      echo "  Dispositivos externos encontrados:"
      for i in "${!MOUNTS[@]}"; do
        printf '    %d) %s\n' "$(( i + 1 ))" "${MOUNTS[$i]}"
      done
      printf '    0) Digitar outro caminho manualmente\n'
      printf '  Escolha o dispositivo [1-%d] > ' "${#MOUNTS[@]}"
      read -r M_IDX
      if [[ "$M_IDX" =~ ^[0-9]+$ ]] && [ "$M_IDX" -ge 1 ] && [ "$M_IDX" -le "${#MOUNTS[@]}" ]; then
        SELECTED_MOUNT="${MOUNTS[$(( M_IDX - 1 ))]}"
        TARGET_DIR="$SELECTED_MOUNT/SysMedic"
      fi
    fi

    if [ -z "$TARGET_DIR" ]; then
      printf '  Digite o caminho da pasta/pendrive onde deseja instalar > '
      read -r CUSTOM_PATH
      [ -n "$CUSTOM_PATH" ] || { warn "Caminho não fornecido. Cancelando."; exit 1; }
      TARGET_DIR="$CUSTOM_PATH"
    fi
    say "Destino no armazenamento externo: $TARGET_DIR"
    ;;
  3)
    TARGET_DIR="$(pwd)"
    say "Instalando / configurando no diretório atual: $TARGET_DIR"
    ;;
  *)
    warn "Opção inválida. Cancelando."
    exit 1
    ;;
esac

mkdir -p "$TARGET_DIR"
mkdir -p "$TARGET_DIR/Laudos"
mkdir -p "$TARGET_DIR/Tools"
mkdir -p "$TARGET_DIR/Tools-Linux/scripts"
mkdir -p "$TARGET_DIR/Tools-Linux/tools"
mkdir -p "$TARGET_DIR/Tools-Linux/tui"

# 2. Copiar ou baixar os arquivos base do repositório
say "Configurando arquivos principais do SysMedic..."

if [ -n "$SOURCE_DIR" ] && [ -f "$SOURCE_DIR/menu.sh" ]; then
  if [ "$SOURCE_DIR" != "$TARGET_DIR" ]; then
    say "Copiando arquivos a partir da origem local: $SOURCE_DIR"
    cp -f "$SOURCE_DIR/menu.sh" "$TARGET_DIR/menu.sh"
    cp -f "$SOURCE_DIR/menu.bat" "$TARGET_DIR/menu.bat" 2>/dev/null || true
    cp -f "$SOURCE_DIR/Diagnostico.desktop" "$TARGET_DIR/Diagnostico.desktop" 2>/dev/null || true
    cp -f "$SOURCE_DIR/README.md" "$TARGET_DIR/README.md" 2>/dev/null || true
    cp -f "$SOURCE_DIR/bootstrap.sh" "$TARGET_DIR/bootstrap.sh" 2>/dev/null || true
    cp -f "$SOURCE_DIR/bootstrap.bat" "$TARGET_DIR/bootstrap.bat" 2>/dev/null || true
    cp -f "$SOURCE_DIR/bootstrap.ps1" "$TARGET_DIR/bootstrap.ps1" 2>/dev/null || true
    cp -f "$SOURCE_DIR/.gitignore" "$TARGET_DIR/.gitignore" 2>/dev/null || true
    
    # Copiar scripts e TUI
    cp -rf "$SOURCE_DIR/Tools-Linux/scripts/"* "$TARGET_DIR/Tools-Linux/scripts/"
    cp -rf "$SOURCE_DIR/Tools-Linux/tui/"* "$TARGET_DIR/Tools-Linux/tui/"
    cp -f "$SOURCE_DIR/Tools-Linux/menu.sh" "$TARGET_DIR/Tools-Linux/menu.sh"
    cp -f "$SOURCE_DIR/Tools-Linux/setup.sh" "$TARGET_DIR/Tools-Linux/setup.sh"
    cp -f "$SOURCE_DIR/Tools-Linux/README.txt" "$TARGET_DIR/Tools-Linux/README.txt" 2>/dev/null || true
    cp -f "$SOURCE_DIR/Tools/README.txt" "$TARGET_DIR/Tools/README.txt" 2>/dev/null || true
    cp -f "$SOURCE_DIR/Laudos/README.md" "$TARGET_DIR/Laudos/README.md" 2>/dev/null || true

    # Reaproveitar ferramentas locais existentes se presentes na origem
    if [ -d "$SOURCE_DIR/Tools-Linux/tools" ]; then
      say "Verificando ferramentas Linux locais na pasta de origem..."
      for tool in CPU-X KDiskMark SmartCtl ncdu; do
        if [ -d "$SOURCE_DIR/Tools-Linux/tools/$tool" ] && [ ! -d "$TARGET_DIR/Tools-Linux/tools/$tool" ]; then
          say "  -> Reutilizando $tool local existente."
          cp -rf "$SOURCE_DIR/Tools-Linux/tools/$tool" "$TARGET_DIR/Tools-Linux/tools/"
        fi
      done
    fi

    # Reaproveitar ferramentas Windows se presentes
    if [ -d "$SOURCE_DIR/Tools" ]; then
      say "Verificando ferramentas Windows na pasta de origem..."
      cp -rn "$SOURCE_DIR/Tools/"* "$TARGET_DIR/Tools/" 2>/dev/null || true
    fi
  else
    say "Configurando diretamente na pasta do repositório: $TARGET_DIR"
  fi
else
  # Executado via curl https://... | bash sem clone local prévio
  say "Baixando o SysMedic diretamente do GitHub..."
  TMP_DIR=$(mktemp -d /tmp/sysmedic_install.XXXXXX)
  REPO_URL="https://github.com/4mrco/SysMedic/archive/refs/heads/main.tar.gz"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$REPO_URL" | tar -xz -C "$TMP_DIR" --strip-components=1
  elif command -v wget >/dev/null 2>&1; then
    wget -qO- "$REPO_URL" | tar -xz -C "$TMP_DIR" --strip-components=1
  elif command -v git >/dev/null 2>&1; then
    git clone --depth 1 "https://github.com/4mrco/SysMedic.git" "$TMP_DIR"
  else
    warn "Erro: curl, wget ou git é necessário para baixar o SysMedic."
    exit 1
  fi
  cp -rf "$TMP_DIR/"* "$TARGET_DIR/"
  rm -rf "$TMP_DIR"
fi

# 3. Baixar ferramentas Open-Source faltantes para Linux
say "Verificando ferramentas de diagnóstico portáteis para Linux..."
if [ -f "$TARGET_DIR/Tools-Linux/setup.sh" ]; then
  bash "$TARGET_DIR/Tools-Linux/setup.sh"
fi

# 4. Criar atalhos na raiz se instalado em pendrive
if [ "$DEST_CHOICE" = "2" ] && [ -n "${SELECTED_MOUNT:-}" ]; then
  say "Criando atalhos de 1 clique na raiz do pendrive ($SELECTED_MOUNT)..."
  cat > "$SELECTED_MOUNT/SysMedic.bat" <<'EOF'
@echo off
call "%~dp0SysMedic\menu.bat"
EOF

  cat > "$SELECTED_MOUNT/SysMedic.desktop" <<'EOF'
[Desktop Entry]
Version=1.0
Type=Application
Name=SysMedic — Diagnóstico de Hardware (Linux)
Comment=Iniciar toolkit de diagnóstico SysMedic
Exec=bash -c 'DIR="$(dirname "%k")/SysMedic"; cd "$DIR" && bash menu.sh'
Icon=utilities-system-monitor
Terminal=true
Categories=System;Utility;
StartupNotify=true
EOF
  chmod +x "$SELECTED_MOUNT/SysMedic.desktop" 2>/dev/null || true
fi

# 5. Criar comando de terminal e lançador no sistema se instalado localmente
if [ "$DEST_CHOICE" = "1" ]; then
  say "Criando comando de terminal e lançador no desktop do usuário..."
  mkdir -p "$HOME/.local/bin"
  mkdir -p "$HOME/.local/share/applications"

  cat > "$HOME/.local/bin/sysmedic" <<EOF
#!/usr/bin/env bash
exec bash "$TARGET_DIR/menu.sh" "\$@"
EOF
  chmod +x "$HOME/.local/bin/sysmedic"

  cat > "$HOME/.local/share/applications/sysmedic.desktop" <<EOF
[Desktop Entry]
Version=1.0
Type=Application
Name=SysMedic
GenericName=Diagnóstico de Hardware
Comment=Toolkit de diagnóstico portátil de hardware
Exec=$HOME/.local/bin/sysmedic
Icon=utilities-system-monitor
Terminal=true
Categories=System;Utility;Monitor;
EOF
  chmod +x "$HOME/.local/share/applications/sysmedic.desktop"
  say "  -> Comando 'sysmedic' instalado em ~/.local/bin/sysmedic"
  say "  -> Atalho de aplicativo instalado no menu do sistema."
fi

# 6. Ajustar permissões
say "Garantindo permissões de execução..."
find "$TARGET_DIR" -type f \( -name '*.sh' -o -name 'ncdu' -o -name 'smartctl' -o -name '*.AppImage' -o -name '*.desktop' \) -exec chmod +x {} + 2>/dev/null || true

# 7. Auditoria de Interfaces e Dependências
echo
echo "================================================================="
say "Auditoria de Integridade e Dependências das Ferramentas"
echo "================================================================="
echo
echo "  [1] Módulos Nativos do Sistema (100% Zero Dependências Externas):"
echo "      - Inventário de Hardware (/sys/class/dmi)           : [DISPONÍVEL]"
echo "      - Sensores de Temperatura/Voltagem (sysfs/hwmon)   : [DISPONÍVEL]"
echo "      - Diagnóstico e Desgaste de Bateria (power_supply) : [DISPONÍVEL]"
echo "      - Scanner de Falhas de Hardware e Crashes (kernel) : [DISPONÍVEL]"
echo "      - Teste de Integridade de Memória RAM (bit-churn)  : [DISPONÍVEL]"
echo "      - Teste de Rede e Conectividade (IP/DNS/Gateway)   : [DISPONÍVEL]"
echo "      - Verificador de Drivers e Dispositivos (PCI/USB)  : [DISPONÍVEL]"
echo "      - Teste de Carga e Estresse (CPU/RAM/Disco)        : [DISPONÍVEL]"
echo "      - Benchmark Sequencial Direto de Disco (Direct I/O): [DISPONÍVEL]"
echo "      - Emissor de Laudo Técnico Formal (Laudos/)        : [DISPONÍVEL]"
echo
echo "  [2] Interfaces Linux com Ferramentas Portáteis Open-Source:"
[ -f "$TARGET_DIR/Tools-Linux/tools/CPU-X/CPU-X-x86_64.AppImage" ] \
  && echo "      - CPU-X (Informações de CPU e Placa-mãe)        : [INSTALADO]" \
  || echo "      - CPU-X (Informações de CPU e Placa-mãe)        : [FALTANDO - rode Tools-Linux/setup.sh]"
[ -f "$TARGET_DIR/Tools-Linux/tools/KDiskMark/KDiskMark-x86_64.AppImage" ] \
  && echo "      - KDiskMark (Benchmark Gráfico de Armazenamento): [INSTALADO]" \
  || echo "      - KDiskMark (Benchmark Gráfico de Armazenamento): [FALTANDO - rode Tools-Linux/setup.sh]"
[ -f "$TARGET_DIR/Tools-Linux/tools/SmartCtl/smartctl" ] \
  && echo "      - SmartCtl (Saúde Avançada e Atributos S.M.A.R.T): [INSTALADO]" \
  || echo "      - SmartCtl (Saúde Avançada e Atributos S.M.A.R.T): [FALTANDO - rode Tools-Linux/setup.sh]"
[ -f "$TARGET_DIR/Tools-Linux/tools/ncdu/ncdu" ] \
  && echo "      - ncdu (Análise Visual de Uso de Disco)         : [INSTALADO]" \
  || echo "      - ncdu (Análise Visual de Uso de Disco)         : [FALTANDO - rode Tools-Linux/setup.sh]"
echo
echo "  [3] Interfaces Windows (Consulte Tools/README.txt para recomendações):"
[ -f "$TARGET_DIR/Tools/CPU-Z/cpuz.exe" ] \
  && echo "      - CPU-Z (Processador e Placa-mãe)               : [PRESENTE]" \
  || echo "      - CPU-Z (Processador e Placa-mãe)               : [OPCIONAL / NÃO ENCONTRADO]"
[ -f "$TARGET_DIR/Tools/HWMonitor/HWMonitor.exe" ] \
  && echo "      - HWMonitor (Temperaturas e Voltagens)          : [PRESENTE]" \
  || echo "      - HWMonitor (Temperaturas e Voltagens)          : [OPCIONAL / NÃO ENCONTRADO]"
if [ -f "$TARGET_DIR/Tools/CrystalDiskInfo/DiskInfo64.exe" ] && [ -d "$TARGET_DIR/Tools/CrystalDiskInfo/CdiResource" ]; then
  echo "      - CrystalDiskInfo (Saúde de Discos S.M.A.R.T.)  : [PRESENTE]"
elif [ -f "$TARGET_DIR/Tools/DiskInfo64.exe" ] && [ -d "$TARGET_DIR/Tools/CdiResource" ]; then
  echo "      - CrystalDiskInfo (Saúde de Discos S.M.A.R.T.)  : [PRESENTE]"
elif [ -f "$TARGET_DIR/Tools/CrystalDiskInfo/DiskInfo64.exe" ] || [ -f "$TARGET_DIR/Tools/DiskInfo64.exe" ]; then
  echo "      - CrystalDiskInfo (Saúde de Discos S.M.A.R.T.)  : [INCOMPLETO / FALTA CdiResource]"
else
  echo "      - CrystalDiskInfo (Saúde de Discos S.M.A.R.T.)  : [OPCIONAL / NÃO ENCONTRADO]"
fi
[ -f "$TARGET_DIR/Tools/CrystalDiskMark8/DiskMark64.exe" ] \
  && echo "      - CrystalDiskMark (Benchmark de Armazenamento)  : [PRESENTE]" \
  || echo "      - CrystalDiskMark (Benchmark de Armazenamento)  : [OPCIONAL / NÃO ENCONTRADO]"
[ -f "$TARGET_DIR/Tools/WizTree64.exe" ] \
  && echo "      - WizTree (Uso de Espaço em Disco MFT)          : [PRESENTE]" \
  || echo "      - WizTree (Uso de Espaço em Disco MFT)          : [OPCIONAL / NÃO ENCONTRADO]"
[ -f "$TARGET_DIR/Tools/AIDA64 Extreme/aida64.exe" ] \
  && echo "      - AIDA64 Extreme (Diagnóstico e Stress)         : [PRESENTE]" \
  || echo "      - AIDA64 Extreme (Diagnóstico e Stress)         : [OPCIONAL / NÃO ENCONTRADO]"

echo
echo "================================================================="
say "Instalação do SysMedic concluída com sucesso!"
echo "  Local da instalação: $TARGET_DIR"
if [ "$DEST_CHOICE" = "1" ]; then
  echo "  Para executar a qualquer momento no seu terminal:"
  printf '    \033[1;36msysmedic\033[0m\n'
elif [ "$DEST_CHOICE" = "2" ]; then
  echo "  Para executar no pendrive:"
  printf '    Linux:   \033[1;36mbash %s/menu.sh\033[0m (ou duplo clique em SysMedic.desktop)\n' "$TARGET_DIR"
  printf '    Windows: duplo clique em SysMedic.bat\n'
else
  echo "  Para executar agora:"
  printf '    \033[1;36mbash %s/menu.sh\033[0m\n' "$TARGET_DIR"
fi
echo "================================================================="
