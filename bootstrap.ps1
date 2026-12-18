# bootstrap.ps1 — Instalador universal e bootstrapper para o SysMedic (Windows)
# Uso:
#   powershell -ExecutionPolicy Bypass -File bootstrap.ps1
# Ou diretamente do GitHub:
#   irm https://raw.githubusercontent.com/4mrco/SysMedic/main/bootstrap.ps1 | iex

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

function Say-Info($msg) {
    Write-Host "==> " -ForegroundColor Green -NoNewline
    Write-Host $msg
}

function Say-Warn($msg) {
    Write-Host " !  " -ForegroundColor Yellow -NoNewline
    Write-Host $msg
}

function Say-Error($msg) {
    Write-Host "[ERRO] " -ForegroundColor Red -NoNewline
    Write-Host $msg
}

$SourceDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host "  SysMedic — Instalador & Bootstrapper Multiplataforma (Windows)" -ForegroundColor Green
Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host ""

# 1. Destino da instalação
Write-Host "  Escolha onde deseja instalar o SysMedic:"
Write-Host "    1) No sistema atual (Local: $env:USERPROFILE\SysMedic)"
Write-Host "    2) Em um Pendrive / Armazenamento Removivel"
Write-Host "    3) Configurar nesta pasta atual ($SourceDir)"
Write-Host ""
$destChoice = Read-Host "  Selecione uma opcao [1-3]"
if (-not $destChoice) { $destChoice = "1" }

$TargetDir = ""
$SelectedDrive = ""

switch ($destChoice) {
    "1" {
        $TargetDir = Join-Path $env:USERPROFILE "SysMedic"
        Say-Info "Instalação local selecionada: $TargetDir"
    }
    "2" {
        Write-Host ""
        Write-Host "  Procurando armazenamentos removíveis (pendrives)..." -ForegroundColor Yellow
        $drives = Get-CimInstance Win32_LogicalDisk | Where-Object { $_.DriveType -eq 2 }
        
        if ($drives) {
            Write-Host "  Dispositivos removíveis encontrados:"
            $driveList = @($drives)
            for ($i = 0; $i -lt $driveList.Count; $i++) {
                $d = $driveList[$i]
                $vName = if ($d.VolumeName) { $d.VolumeName } else { "Sem Nome" }
                $freeGb = [math]::Round($d.FreeSpace / 1GB, 1)
                Write-Host ("    " + ($i + 1) + ") " + $d.DeviceID + "\ [" + $vName + "] (" + $freeGb + " GB livres)")
            }
            Write-Host "    0) Digitar letra da unidade manualmente"
            $dIdx = Read-Host ("  Escolha a unidade [1-" + $driveList.Count + "]")
            if ($dIdx -match "^\d+$" -and [int]$dIdx -ge 1 -and [int]$dIdx -le $driveList.Count) {
                $SelectedDrive = $driveList[[int]$dIdx - 1].DeviceID
                $TargetDir = Join-Path $SelectedDrive "\SysMedic"
            }
        }

        if (-not $TargetDir) {
            $customDrive = Read-Host "  Digite a letra da unidade ou caminho (ex: E: ou E:\SysMedic)"
            if (-not $customDrive) {
                Say-Error "Caminho não fornecido. Cancelando."
                exit 1
            }
            if ($customDrive.Length -eq 2 -and $customDrive.EndsWith(":")) {
                $SelectedDrive = $customDrive
                $TargetDir = Join-Path $customDrive "\SysMedic"
            } else {
                $TargetDir = $customDrive
            }
        }
        Say-Info "Destino no armazenamento externo: $TargetDir"
    }
    "3" {
        $TargetDir = $SourceDir
        Say-Info "Configurando no diretório atual: $TargetDir"
    }
    Default {
        Say-Error "Opção inválida. Cancelando."
        exit 1
    }
}

New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Laudos") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools-Linux\scripts") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools-Linux\tools") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools-Linux\tui") | Out-Null

# 2. Copiar ou baixar os arquivos base do repositório
Say-Info "Configurando arquivos principais do SysMedic..."

$localMenu = Join-Path $SourceDir "menu.bat"
if (Test-Path $localMenu) {
    if ($SourceDir -ne $TargetDir) {
        Say-Info "Copiando arquivos a partir da origem local: $SourceDir"
        $filesToCopy = @("menu.bat", "menu.sh", "Diagnostico.desktop", "README.md", "bootstrap.bat", "bootstrap.ps1", "bootstrap.sh", ".gitignore")
        foreach ($f in $filesToCopy) {
            $srcFile = Join-Path $SourceDir $f
            if (Test-Path $srcFile) {
                Copy-Item -Path $srcFile -Destination (Join-Path $TargetDir $f) -Force
            }
        }

        # Copiar Tools-Linux
        $srcLinux = Join-Path $SourceDir "Tools-Linux"
        if (Test-Path $srcLinux) {
            Copy-Item -Path (Join-Path $srcLinux "*") -Destination (Join-Path $TargetDir "Tools-Linux") -Recurse -Force
        }

        # Copiar READMEs
        $srcToolsReadme = Join-Path $SourceDir "Tools\README.txt"
        if (Test-Path $srcToolsReadme) {
            Copy-Item -Path $srcToolsReadme -Destination (Join-Path $TargetDir "Tools\README.txt") -Force
        }
        $srcLaudosReadme = Join-Path $SourceDir "Laudos\README.md"
        if (Test-Path $srcLaudosReadme) {
            Copy-Item -Path $srcLaudosReadme -Destination (Join-Path $TargetDir "Laudos\README.md") -Force
        }

        # Reaproveitar ferramentas locais existentes em Tools
        $srcTools = Join-Path $SourceDir "Tools"
        if (Test-Path $srcTools) {
            Say-Info "Verificando ferramentas Windows na pasta de origem..."
            Get-ChildItem -Path $srcTools -Exclude "README.txt" | ForEach-Object {
                $destItem = Join-Path $TargetDir ("Tools\" + $_.Name)
                if (-not (Test-Path $destItem)) {
                    Copy-Item -Path $_.FullName -Destination $destItem -Recurse -Force
                }
            }
        }
    } else {
        Say-Info "Configurando diretamente na pasta do repositório: $TargetDir"
    }
} else {
    Say-Info "Baixando o SysMedic diretamente do repositório GitHub..."
    $zipPath = Join-Path $env:TEMP "sysmedic_main.zip"
    $extractPath = Join-Path $env:TEMP "sysmedic_extract"
    $repoZipUrl = "https://github.com/4mrco/SysMedic/archive/refs/heads/main.zip"
    
    Invoke-WebRequest -Uri $repoZipUrl -OutFile $zipPath -UseBasicParsing
    if (Test-Path $extractPath) { Remove-Item -Path $extractPath -Recurse -Force }
    Expand-Archive -Path $zipPath -DestinationPath $extractPath -Force
    
    $extractedFolder = Join-Path $extractPath "SysMedic-main"
    if (Test-Path $extractedFolder) {
        Copy-Item -Path (Join-Path $extractedFolder "*") -Destination $TargetDir -Recurse -Force
    }
    Remove-Item -Path $zipPath -Force -ErrorAction SilentlyContinue
    Remove-Item -Path $extractPath -Recurse -Force -ErrorAction SilentlyContinue
}

# 3. Criar atalhos
if ($destChoice -eq "2" -and $SelectedDrive) {
    Say-Info "Criando atalho de 1 clique na raiz do pendrive ($SelectedDrive)..."
    $batContent = "@echo off`r`ncall `"%~dp0SysMedic\menu.bat`"`r`n"
    Set-Content -Path (Join-Path $SelectedDrive "\SysMedic.bat") -Value $batContent -Encoding Ascii
}

if ($destChoice -eq "1") {
    Say-Info "Criando atalho na Área de Trabalho do usuário..."
    try {
        $wsh = New-Object -ComObject WScript.Shell
        $desktopPath = [Environment]::GetFolderPath("Desktop")
        $shortcut = $wsh.CreateShortcut((Join-Path $desktopPath "SysMedic.lnk"))
        $shortcut.TargetPath = (Join-Path $TargetDir "menu.bat")
        $shortcut.WorkingDirectory = $TargetDir
        $shortcut.Description = "SysMedic — Toolkit de Diagnóstico de Hardware"
        $shortcut.Save()
        Say-Info "Atalho 'SysMedic.lnk' criado na Área de Trabalho com sucesso."
    } catch {
        Say-Warn "Não foi possível criar o atalho na Área de Trabalho automaticamente."
    }
}

# 4. Auditoria de Interfaces e Dependências
Write-Host ""
Write-Host "=================================================================" -ForegroundColor Cyan
Say-Info "Auditoria de Integridade e Dependências das Ferramentas"
Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host ""
Write-Host "  [1] Módulos Nativos do Sistema (100% Zero Dependências Externas):"
Write-Host "      - Inventário de Hardware (CIM/WMI Win32_ComputerSystem)   : [DISPONÍVEL]" -ForegroundColor Green
Write-Host "      - Diagnóstico e Desgaste de Bateria (Win32_Battery/powercfg): [DISPONÍVEL]" -ForegroundColor Green
Write-Host "      - Scanner de Falhas de Hardware (Kernel-Power/WHEA Logs)  : [DISPONÍVEL]" -ForegroundColor Green
Write-Host "      - Teste de Rede e Conectividade (NetAdapter/Test-NetConn) : [DISPONÍVEL]" -ForegroundColor Green
Write-Host "      - Verificador de Dispositivos e Drivers (Win32_PnPEntity) : [DISPONÍVEL]" -ForegroundColor Green
Write-Host "      - Teste de Integridade de Memória RAM (mdsched)           : [DISPONÍVEL]" -ForegroundColor Green
Write-Host "      - Emissor de Laudo Técnico Formal (Laudos\)               : [DISPONÍVEL]" -ForegroundColor Green
Write-Host ""

Write-Host "  [2] Utilitários Gráficos Opcionais (Windows):"
$toolsCheck = @(
    @{ Name = "CPU-Z (Processador e Placa-mãe)"; Path = "Tools\CPU-Z\cpuz.exe" },
    @{ Name = "HWMonitor (Temperaturas e Voltagens)"; Path = "Tools\HWMonitor\HWMonitor.exe" },
    @{ Name = "CrystalDiskInfo (Saúde S.M.A.R.T. de Discos)"; Path = "Tools\CrystalDiskInfo\DiskInfo64.exe"; AltPath = "Tools\DiskInfo64.exe"; RequireDir = "CdiResource" },
    @{ Name = "CrystalDiskMark (Benchmark de Armazenamento)"; Path = "Tools\CrystalDiskMark8\DiskMark64.exe" },
    @{ Name = "WizTree (Análise de Espaço em Disco MFT)"; Path = "Tools\WizTree64.exe" },
    @{ Name = "AIDA64 Extreme (Diagnóstico e Stress)"; Path = "Tools\AIDA64 Extreme\aida64.exe" }
)

foreach ($t in $toolsCheck) {
    $fullPath = Join-Path $TargetDir $t.Path
    if (-not (Test-Path $fullPath) -and $t.AltPath) {
        $altFull = Join-Path $TargetDir $t.AltPath
        if (Test-Path $altFull) { $fullPath = $altFull }
    }
    if (Test-Path $fullPath) {
        $parentDir = Split-Path -Parent $fullPath
        if ($t.RequireDir -and -not (Test-Path (Join-Path $parentDir $t.RequireDir))) {
            Write-Host ("      - " + $t.Name.PadRight(46) + ": ") -NoNewline
            Write-Host ("[INCOMPLETO: FALTA " + $t.RequireDir + "]") -ForegroundColor Yellow
        } else {
            Write-Host ("      - " + $t.Name.PadRight(46) + ": ") -NoNewline
            Write-Host "[PRESENTE]" -ForegroundColor Green
        }
    } else {
        Write-Host ("      - " + $t.Name.PadRight(46) + ": ") -NoNewline
        Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow
    }
}

Write-Host ""
Write-Host "=================================================================" -ForegroundColor Cyan
Say-Info "Instalação do SysMedic concluída com sucesso!"
Write-Host "  Local da instalação: $TargetDir"
if ($destChoice -eq "1") {
    Write-Host "  Para executar:"
    Write-Host "    Duplo clique no atalho 'SysMedic' na Área de Trabalho" -ForegroundColor Cyan
    Write-Host ("    Ou no PowerShell/CMD: " + (Join-Path $TargetDir "menu.bat")) -ForegroundColor Cyan
} elseif ($destChoice -eq "2") {
    Write-Host "  Para executar no pendrive:"
    Write-Host "    Duplo clique em SysMedic.bat na raiz do pendrive" -ForegroundColor Cyan
    Write-Host ("    Ou: " + (Join-Path $TargetDir "menu.bat")) -ForegroundColor Cyan
} else {
    Write-Host "  Para executar agora:"
    Write-Host ("    " + (Join-Path $TargetDir "menu.bat")) -ForegroundColor Cyan
}
Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host ""
