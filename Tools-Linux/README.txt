Tools-Linux — Toolkit Portátil de Manutenção e Diagnóstico (Linux)
====================================================================

Ferramentas portáteis de diagnóstico de hardware para uso direto em pendrives
(FAT32, exFAT, ext4, NTFS) ou instalação local. Projetado para diagnosticar e
testar máquinas recentes e legadas com Linux (Debian, Ubuntu, Mint, Fedora,
Nobara, Arch, openSUSE, etc.) tanto em ambiente gráfico quanto em modo texto / SSH.

MAPEAMENTO DAS FERRAMENTAS
  tools/CPU-X            = CPU-Z              (AppImage: Interface gráfica + NCurses TUI)
  tools/KDiskMark        = CrystalDiskMark    (AppImage: Interface gráfica)
  scripts/disk-benchmark = CrystalDiskMark    (CLI: teste rápido com Direct I/O)
  tools/SmartCtl         = CrystalDiskInfo    (Binário estático, zero dependências)
  tools/ncdu             = WizTree            (Binário estático, análise visual de espaço)
  scripts/diag-info.sh   = AIDA64 info        (Inventário completo DMI sysfs + kernel)
  scripts/diag-stress.sh = AIDA64 estabilidade(Carga em CPU/RAM/Disco + monitor térmico)
  scripts/hwmon.sh       = HWMonitor          (Sensores lm-sensors + hwmon sysfs)
  scripts/battery-health = Bateria (Laptop)   (Desgaste %, capacidade e ciclos)
  scripts/hw-errors.sh   = Logs de Erro       (Varredura de MCE, PCIe AER, I/O e GPU)
  scripts/ram-test.sh    = Teste de RAM       (Padrões de bits em memória sem reboot)
  scripts/net-diag.sh    = Diagnóstico de Rede(Adaptadores, Wi-Fi, DNS e perda de ping)
  scripts/driver-check.sh= Drivers Ausentes   (Identificador de dispositivos sem driver)
  scripts/export-report  = Laudo Técnico      (Gerador de laudo formal em Laudos/)

EXECUÇÃO E COMPATIBILIDADE
  Entrada principal:     bash menu.sh (ou duplo clique em Diagnostico.desktop)
  Entrada direta Linux:  bash Tools-Linux/menu.sh

  Universal Runner (scripts/runner.sh):
    * Montagens USB com noexec: Se o pendrive for montado com a opção 'noexec'
      ou sem permissão de execução em exFAT/FAT32, o runner move o executável
      de forma transparente para /tmp/pendrive_tools_cache e o executa.
    * Ausência de FUSE 2: Distros modernas (Ubuntu 22.04+, Debian 12+, Fedora)
      não trazem mais libfuse2. Os AppImages utilizam fallback automático
      com --appimage-extract-and-run sem requerer instalação.
    * Sessões Headless / SSH: Se nenhuma interface gráfica estiver ativa ($DISPLAY
      desconhecido), o CPU-X abre no modo interativo NCurses (-N).
    * Elevação de privilégios: Consultas S.M.A.R.T. e operações de disco elevam
      automaticamente via sudo quando executadas por usuário comum.

DOWNLOAD E ATUALIZAÇÕES
  Para baixar ou atualizar os binários open-source a partir do GitHub:
    bash Tools-Linux/setup.sh
    (ou: bash Tools-Linux/setup.sh --force)
