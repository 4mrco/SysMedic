# SysMedic — Toolkit Portátil de Diagnóstico e Manutenção de Hardware

**SysMedic** é uma suíte unificada, portátil e multiplataforma projetada para técnicos de informática e entusiastas de hardware. Feito para rodar diretamente de um pendrive (exFAT, FAT32 ou NTFS) ou instalado localmente no sistema, capaz de diagnosticar qualquer computador com **Linux** ou **Windows**.

---

## ⚡ Instalação Rápida (1 Comando)

### 🐧 No Linux (Terminal)
Instale localmente ou configure seu pendrive com um único comando:
```bash
curl -fsSL https://raw.githubusercontent.com/4mrco/SysMedic/main/bootstrap.sh | bash
```
*Ou se você já clonou o repositório:*
```bash
bash bootstrap.sh
```

### 🪟 No Windows (PowerShell)
Execute no PowerShell como Administrador ou usuário comum:
```powershell
irm https://raw.githubusercontent.com/4mrco/SysMedic/main/bootstrap.ps1 | iex
```
*Ou se você já clonou o repositório, dê duplo clique em:*
```text
bootstrap.bat
```

---

## 🚀 Como Usar no Dia a Dia

### No Windows
Conecte o pendrive e dê duplo clique em:
* **`menu.bat`** (ou `SysMedic.bat` na raiz do pendrive)

### No Linux
* **Interface Gráfica (Desktop):** Dê duplo clique em **`Diagnostico.desktop`** (ou `SysMedic.desktop`).
* **Terminal / SSH / Headless:**
  ```bash
  bash menu.sh
  ```
  *(Se instalado no sistema via bootstrapper, basta digitar `sysmedic` em qualquer terminal!)*

---

## 📊 Matriz de Ferramentas e Diagnósticos

O SysMedic combina **módulos 100% nativos (Zero Dependências)** com **ferramentas portáteis gráficas e de terminal**:

| Categoria de Diagnóstico | Windows (`menu.bat` / PowerShell) | Linux (`menu.sh` / TUI & CLI) | Tipo |
| :--- | :--- | :--- | :--- |
| **Inventário Geral de Hardware** | Win32_ComputerSystem / CIM | `scripts/diag-info.sh` (DMI/Sysfs) | **100% Nativo** |
| **Sensores e Temperaturas** | HWMonitor (`Tools/HWMonitor/`) | `scripts/hwmon.sh` (sysfs/hwmon) | **Nativo / Portátil** |
| **Saúde de Discos e S.M.A.R.T.**| CrystalDiskInfo (`DiskInfo64.exe`) | `scripts/smartctl-disk.sh` (SmartCtl) | **Portátil** |
| **Informações de CPU e Placa** | CPU-Z (`Tools/CPU-Z/`) | CPU-X (AppImage: GUI e NCurses) | **Portátil** |
| **Benchmark de Disco (I/O)** | CrystalDiskMark (`DiskMark64.exe`)| `scripts/disk-benchmark.sh` / KDiskMark | **Nativo / Portátil** |
| **Análise de Espaço em Disco** | WizTree (`Tools/WizTree64.exe`) | ncdu (Binário estático stripped) | **Portátil** |
| **Teste de Estresse do Sistema**| AIDA64 Extreme (`Tools/AIDA64 Extreme/`) | `scripts/diag-stress.sh` (CPU/RAM/I/O) | **Nativo / Portátil** |
| **Saúde e Desgaste da Bateria** | `powercfg /batteryreport` (HTML/CIM)| `scripts/battery-health.sh` (wear %) | **100% Nativo** |
| **Scanner de Falhas e Crashes** | Event Log (WHEA, Kernel-Power, BSOD) | `scripts/hw-errors.sh` (MCE, AER, PCIe) | **100% Nativo** |
| **Integridade de Memória RAM** | Diagnóstico de Memória (mdsched) | `scripts/ram-test.sh` (In-OS bit churn) | **100% Nativo** |
| **Diagnóstico de Rede e DNS** | `Test-NetConnection` / NetAdapter | `scripts/net-diag.sh` (Wi-Fi, Ping, DNS) | **100% Nativo** |
| **Conflito e Falta de Drivers** | Gerenciador de Dispositivos (CIM) | `scripts/driver-check.sh` (PCI/USB sysfs) | **100% Nativo** |
| **Laudo Técnico em 1 Clique** | Exporta laudo formal em `Laudos\` | `scripts/export-report.sh` (em `Laudos/`) | **100% Nativo** |

---

## 🛠️ Recursos de Portabilidade no Linux

1. **Bypass Automático de `noexec` em Pendrives:**
   Pendrives formatados em exFAT/FAT32 frequentemente são montados com a flag `noexec` ou sem permissões de execução POSIX. O `runner.sh` do SysMedic detecta a restrição e transparentemente faz o staging dos executáveis em `/tmp/pendrive_tools_cache`.
2. **Execução de AppImages sem FUSE 2:**
   Distribuições modernas (Ubuntu 22.04+, Debian 12+, Fedora, Arch) não incluem mais o pacote `libfuse2`. O SysMedic detecta a ausência da biblioteca e utiliza o fallback `--appimage-extract-and-run` sem quebrar.
3. **Compatível com Servidores e Ambientes Headless (SSH):**
   Caso nenhuma interface gráfica (`$DISPLAY` / `$WAYLAND_DISPLAY`) esteja ativa, o CPU-X é iniciado automaticamente no modo terminal NCurses (`-N`), e o benchmark de disco utiliza o motor CLI nativo de Direct I/O.
4. **Retenção de Resultados e Restauração de Terminal:**
   A TUI em Python (`tui/modern_menu.py`) e o menu Bash sempre aguardam a confirmação do usuário antes de limpar a tela após a exibição de resultados de testes e diagnósticos. Modos de terminal (raw mode, cursor) são restaurados com segurança através de `atexit` e `try...finally`.

---

## 📁 Estrutura de Diretórios

```text
SysMedic/
├── bootstrap.sh          # Bootstrapper universal e instalador Linux
├── bootstrap.bat         # Bootstrapper universal Windows (duplo clique)
├── bootstrap.ps1         # Instalador PowerShell e auditor de dependências
├── menu.sh               # Lançador universal Linux
├── menu.bat              # Lançador universal Windows
├── Diagnostico.desktop   # Atalho gráfico para gerenciadores de arquivos no Linux
├── README.md             # Documentação do projeto
├── PROJECT_STATE.md      # Registro Single Source of Truth (SSoT) da arquitetura
├── Laudos/               # Pasta de relatórios e laudos gerados
│   └── README.md
├── Tools/                # Ferramentas portáteis Windows
│   └── README.txt        # Instruções de download de utilitários de terceiros
└── Tools-Linux/          # Ferramentas e scripts para Linux
    ├── menu.sh           # Menu Bash fallback
    ├── setup.sh          # Script de download automatizado de binários Linux
    ├── scripts/          # Módulos de teste de hardware e laudos
    │   ├── battery-health.sh
    │   ├── diag-info.sh
    │   ├── diag-stress.sh
    │   ├── disk-benchmark.sh
    │   ├── driver-check.sh
    │   ├── export-report.sh
    │   ├── helpers.sh
    │   ├── hw-errors.sh
    │   ├── hwmon.sh
    │   ├── net-diag.sh
    │   ├── ram-test.sh
    │   ├── runner.sh
    │   └── smartctl-disk.sh
    ├── tools/            # Wrappers das ferramentas externas Linux
    │   ├── CPU-X/
    │   ├── KDiskMark/
    │   ├── SmartCtl/
    │   └── ncdu/
    └── tui/              # Interface TUI moderna em Python 3
        └── modern_menu.py
```

---

## ⚖️ Aviso Legal & Utilitários de Terceiros
* O repositório **SysMedic** não hospeda nem distribui binários proprietários de terceiros.
* Todos os utilitários de terceiros opcionais (como CPU-Z, HWMonitor, CrystalDiskInfo, WizTree e AIDA64) pertencem aos seus respectivos autores.
* O instalador `bootstrap` e os scripts do SysMedic utilizam ferramentas de código aberto (Open Source) para Linux baixadas diretamente de suas fontes oficiais no GitHub e SourceForge.
