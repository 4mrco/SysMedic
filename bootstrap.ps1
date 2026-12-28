# bootstrap.ps1 — Instalador universal e bootstrapper para o SysMedic (Windows)
# Uso:
#   powershell -ExecutionPolicy Bypass -File bootstrap.ps1 [-Local] [-TargetDir <caminho>] [-AllowUnverifiedMain]
# Ou diretamente do GitHub:
#   irm https://raw.githubusercontent.com/4mrco/SysMedic/main/bootstrap.ps1 | iex
#
# Quando executado remotamente, baixa a release mais recente (releases/latest)
# e verifica o SHA-256 em SHA256SUMS.txt; fallback para o branch main exige
# confirmacao explicita ou -AllowUnverifiedMain.
# Atualizacoes preservam Tools/ (ferramentas Windows) e Laudos/ (relatorios).

param(
    [switch]$AllowUnverifiedMain,
    [string]$TargetDir = "",
    [switch]$Local
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$ErrorActionPreference = "Stop"

# Habilitar TLS 1.2 para compatibilidade com PowerShell 5.1 (Win7/8.1/10 antigos)
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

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

function Normalize-ComparePath {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { return "" }
    try {
        return [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
    } catch {
        return $Path.TrimEnd('\', '/')
    }
}

function Get-UsbLogicalDrives {
    $seen = @{}
    $results = New-Object System.Collections.ArrayList

    # 1) USB HDDs/SSDs/NVMe-USB e pendrives via Storage API (Win8+)
    try {
        $usbDisks = Get-Disk -ErrorAction Stop | Where-Object { $_.BusType -eq 'USB' }
        foreach ($disk in $usbDisks) {
            $parts = Get-Partition -DiskNumber $disk.Number -ErrorAction SilentlyContinue
            foreach ($part in $parts) {
                $vol = Get-Volume -Partition $part -ErrorAction SilentlyContinue
                if ($vol -and $vol.DriveLetter) {
                    $devId = ($vol.DriveLetter.ToString().ToUpperInvariant() + ":")
                    if (-not $seen.ContainsKey($devId)) {
                        $seen[$devId] = $true
                        $ld = Get-CimInstance Win32_LogicalDisk -Filter ("DeviceID='" + $devId + "'") -ErrorAction SilentlyContinue
                        $vName = if ($ld -and $ld.VolumeName) { $ld.VolumeName } elseif ($vol.FileSystemLabel) { $vol.FileSystemLabel } else { "Sem Nome" }
                        $freeBytes = if ($ld) { $ld.FreeSpace } else { $vol.SizeRemaining }
                        [void]$results.Add([PSCustomObject]@{
                            DeviceID   = $devId
                            VolumeName = $vName
                            FreeSpace  = [double]$freeBytes
                        })
                    }
                }
            }
        }
    } catch {}

    # 2) Fallback WMI para unidades removiveis (DriveType=2)
    try {
        $rem = Get-CimInstance Win32_LogicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DriveType -eq 2 }
        foreach ($d in $rem) {
            if (-not $seen.ContainsKey($d.DeviceID)) {
                $seen[$d.DeviceID] = $true
                [void]$results.Add([PSCustomObject]@{
                    DeviceID   = $d.DeviceID
                    VolumeName = if ($d.VolumeName) { $d.VolumeName } else { "Sem Nome" }
                    FreeSpace  = [double]$d.FreeSpace
                })
            }
        }
    } catch {}

    return $results
}

function Copy-TreeContents {
    param(
        [string]$Source,
        [string]$Destination,
        [string[]]$ExcludeNames = @("__pycache__")
    )
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Get-ChildItem -Path $Source -Force | ForEach-Object {
        if ($ExcludeNames -contains $_.Name) { return }
        $target = Join-Path $Destination $_.Name
        if ($_.PSIsContainer) {
            Copy-TreeContents -Source $_.FullName -Destination $target -ExcludeNames $ExcludeNames
        } else {
            Copy-Item -Path $_.FullName -Destination $target -Force
        }
    }
}

# Copia arquivos/pastas faltantes de Tools/ sem sobrescrever existentes,
# garantindo autorreparo de CdiResource e omitindo desinstaladores/licencas locais.
function Copy-ToolsMissing {
    param(
        [string]$Source,
        [string]$Destination,
        [bool]$IsRoot = $true
    )
    if (-not (Test-Path -LiteralPath $Source)) { return }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    Get-ChildItem -LiteralPath $Source -Force | ForEach-Object {
        $nameLower = $_.Name.ToLowerInvariant()
        if ($IsRoot -and $nameLower -eq "readme.txt") { return }
        if ($nameLower -like "unins000.*" -or $nameLower -eq "pkey.txt" -or $nameLower -eq "aida64.ini") { return }

        $dstItem = Join-Path $Destination $_.Name
        if ($_.PSIsContainer) {
            Copy-ToolsMissing -Source $_.FullName -Destination $dstItem -IsRoot $false
        } else {
            if (-not (Test-Path -LiteralPath $dstItem)) {
                Copy-Item -LiteralPath $_.FullName -Destination $dstItem -Force
            }
        }
    }
}

function Sync-Payload {
    param(
        [string]$Source,
        [string]$Destination
    )
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $excluded = @("Tools", "Laudos", ".git", ".github", "PROJECT_STATE.md", "__pycache__")
    Get-ChildItem -Path $Source -Force | Where-Object { $excluded -notcontains $_.Name } | ForEach-Object {
        $target = Join-Path $Destination $_.Name
        if ($_.PSIsContainer) {
            Copy-TreeContents -Source $_.FullName -Destination $target
        } else {
            Copy-Item -Path $_.FullName -Destination $target -Force
        }
    }

    # Preserva Tools/ e Laudos/ existentes; só cria diretórios/READMEs ausentes
    foreach ($dir in @("Tools", "Laudos")) {
        New-Item -ItemType Directory -Force -Path (Join-Path $Destination $dir) | Out-Null
    }
    $readmes = @(
        @{ Src = "Tools\README.txt"; Dst = "Tools\README.txt" },
        @{ Src = "Laudos\README.md"; Dst = "Laudos\README.md" }
    )
    foreach ($item in $readmes) {
        $srcFile = Join-Path $Source $item.Src
        $dstFile = Join-Path $Destination $item.Dst
        if ((Test-Path $srcFile) -and -not (Test-Path $dstFile)) {
            Copy-Item -Path $srcFile -Destination $dstFile -Force
        }
    }
}

function Find-CrystalDiskInfoStatus {
    param([string]$RootDir)
    $dirs = New-Object System.Collections.ArrayList
    [void]$dirs.Add((Join-Path $RootDir "Tools\CrystalDiskInfo"))
    $cdiRoot = Join-Path $RootDir "Tools\CrystalDiskInfo"
    if (Test-Path -LiteralPath $cdiRoot) {
        Get-ChildItem -LiteralPath $cdiRoot -Directory -Filter "CrystalDiskInfo*" -ErrorAction SilentlyContinue | ForEach-Object {
            [void]$dirs.Add($_.FullName)
        }
    }
    $toolsRoot = Join-Path $RootDir "Tools"
    if (Test-Path -LiteralPath $toolsRoot) {
        Get-ChildItem -LiteralPath $toolsRoot -Directory -Filter "CrystalDiskInfo*" -ErrorAction SilentlyContinue | ForEach-Object {
            [void]$dirs.Add($_.FullName)
        }
    }
    [void]$dirs.Add($toolsRoot)

    $incomplete = $false
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $exes = Get-ChildItem -LiteralPath $d -File -Filter "DiskInfo*.exe" -ErrorAction SilentlyContinue
        if ($exes) {
            if (Test-Path -LiteralPath (Join-Path $d "CdiResource")) {
                return "present"
            }
            $incomplete = $true
        }
    }
    if ($incomplete) { return "incomplete" }
    return "missing"
}

function Find-CrystalDiskMarkPresent {
    param([string]$RootDir)
    $dirs = New-Object System.Collections.ArrayList
    [void]$dirs.Add((Join-Path $RootDir "Tools\CrystalDiskMark"))
    $toolsRoot = Join-Path $RootDir "Tools"
    if (Test-Path -LiteralPath $toolsRoot) {
        Get-ChildItem -LiteralPath $toolsRoot -Directory -Filter "CrystalDiskMark*" -ErrorAction SilentlyContinue | ForEach-Object {
            [void]$dirs.Add($_.FullName)
            Get-ChildItem -LiteralPath $_.FullName -Directory -Filter "CrystalDiskMark*" -ErrorAction SilentlyContinue | ForEach-Object {
                [void]$dirs.Add($_.FullName)
            }
        }
    }
    foreach ($d in $dirs) {
        if (-not (Test-Path -LiteralPath $d)) { continue }
        $exes = Get-ChildItem -LiteralPath $d -File -Filter "DiskMark*.exe" -ErrorAction SilentlyContinue
        if ($exes) { return $true }
    }
    return $false
}

$IsRemoteExecution = [string]::IsNullOrEmpty($PSCommandPath)
$CurrentDir = (Get-Location).Path
$SourceDir = if (-not $IsRemoteExecution -and $PSScriptRoot) { $PSScriptRoot } else { "" }

Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host "  SysMedic — Instalador & Bootstrapper Multiplataforma (Windows)" -ForegroundColor Green
Write-Host "=================================================================" -ForegroundColor Cyan
Write-Host ""

$destChoice = ""
$SelectedDrive = ""

if ($TargetDir) {
    $destChoice = "3"
    Say-Info "Destino selecionado via parametro: $TargetDir"
} elseif ($Local) {
    $destChoice = "1"
    $TargetDir = Join-Path $env:USERPROFILE "SysMedic"
    Say-Info "Instalação local selecionada (-Local): $TargetDir"
} else {
    # 1. Destino da instalação
    Write-Host "  Escolha onde deseja instalar o SysMedic:"
    Write-Host "    1) No sistema atual (Local: $env:USERPROFILE\SysMedic)"
    Write-Host "    2) Em um Pendrive / Armazenamento Removivel"
    Write-Host "    3) Configurar nesta pasta atual ($CurrentDir)"
    Write-Host ""
    $destChoice = Read-Host "  Selecione uma opcao [1-3]"
    if (-not $destChoice) { $destChoice = "1" }

    switch ($destChoice) {
        "1" {
            $TargetDir = Join-Path $env:USERPROFILE "SysMedic"
            Say-Info "Instalação local selecionada: $TargetDir"
        }
        "2" {
            Write-Host ""
            Write-Host "  Procurando armazenamentos removíveis / USB (pendrives e SSDs USB)..." -ForegroundColor Yellow
            $drives = Get-UsbLogicalDrives

            if ($drives -and $drives.Count -gt 0) {
                Write-Host "  Dispositivos USB/removíveis encontrados:"
                for ($i = 0; $i -lt $drives.Count; $i++) {
                    $d = $drives[$i]
                    $freeGb = [math]::Round($d.FreeSpace / 1GB, 1)
                    Write-Host ("    " + ($i + 1) + ") " + $d.DeviceID + "\ [" + $d.VolumeName + "] (" + $freeGb + " GB livres)")
                }
                Write-Host "    0) Digitar letra da unidade manualmente"
                $dIdx = Read-Host ("  Escolha a unidade [1-" + $drives.Count + "]")
                if ($dIdx -match "^\d+$" -and [int]$dIdx -ge 1 -and [int]$dIdx -le $drives.Count) {
                    $SelectedDrive = $drives[[int]$dIdx - 1].DeviceID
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
            $TargetDir = $CurrentDir
            Say-Info "Configurando no diretório atual: $TargetDir"
        }
        Default {
            Say-Error "Opção inválida. Cancelando."
            exit 1
        }
    }
}

New-Item -ItemType Directory -Force -Path $TargetDir | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Laudos") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools-Linux\scripts") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools-Linux\tools") | Out-Null
New-Item -ItemType Directory -Force -Path (Join-Path $TargetDir "Tools-Linux\tui") | Out-Null

$NormSource = Normalize-ComparePath $SourceDir
$NormTarget = Normalize-ComparePath $TargetDir

# 2. Copiar ou baixar os arquivos base do repositório
Say-Info "Configurando arquivos principais do SysMedic..."

$hasLocalRepo = (-not $IsRemoteExecution) -and $SourceDir -and (Test-Path (Join-Path $SourceDir "menu.bat"))
if ($hasLocalRepo) {
    if ($NormSource -ine $NormTarget) {
        Say-Info "Copiando arquivos a partir da origem local: $SourceDir"
        $filesToCopy = @("menu.bat", "menu.sh", "Diagnostico.desktop", "README.md", "bootstrap.bat", "bootstrap.ps1", "bootstrap.sh", ".gitignore")
        foreach ($f in $filesToCopy) {
            $srcFile = Join-Path $SourceDir $f
            if (Test-Path $srcFile) {
                Copy-Item -Path $srcFile -Destination (Join-Path $TargetDir $f) -Force
            }
        }

        # Copiar Tools-Linux (excluindo __pycache__)
        $srcLinux = Join-Path $SourceDir "Tools-Linux"
        if (Test-Path $srcLinux) {
            Copy-TreeContents -Source $srcLinux -Destination (Join-Path $TargetDir "Tools-Linux")
        }

        # Copiar READMEs padrao sem sobrescrever os existentes
        $srcToolsReadme = Join-Path $SourceDir "Tools\README.txt"
        $dstToolsReadme = Join-Path $TargetDir "Tools\README.txt"
        if ((Test-Path $srcToolsReadme) -and -not (Test-Path $dstToolsReadme)) {
            Copy-Item -Path $srcToolsReadme -Destination $dstToolsReadme -Force
        }
        $srcLaudosReadme = Join-Path $SourceDir "Laudos\README.md"
        $dstLaudosReadme = Join-Path $TargetDir "Laudos\README.md"
        if ((Test-Path $srcLaudosReadme) -and -not (Test-Path $dstLaudosReadme)) {
            Copy-Item -Path $srcLaudosReadme -Destination $dstLaudosReadme -Force
        }

        # Reaproveitar ferramentas locais existentes em Tools (com autorreparo de CdiResource)
        $srcTools = Join-Path $SourceDir "Tools"
        if (Test-Path $srcTools) {
            Say-Info "Verificando ferramentas Windows na pasta de origem..."
            Copy-ToolsMissing -Source $srcTools -Destination (Join-Path $TargetDir "Tools") -IsRoot $true
        }
    } else {
        Say-Info "Configurando diretamente na pasta do repositório: $TargetDir"
    }
} else {
    Say-Info "Baixando o SysMedic diretamente do GitHub..."
    $repo = "4mrco/SysMedic"
    $latestBase = "https://github.com/$repo/releases/latest/download"
    $tmpRoot = Join-Path $env:TEMP ("sysmedic_install_" + [Guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tmpRoot | Out-Null

    try {
        $payloadDir = $null

        # 1) Tenta a release mais recente com verificacao SHA-256
        $sumsPath = Join-Path $tmpRoot "SHA256SUMS.txt"
        $zipName = $null
        $expectedHash = $null
        $zipPath = $null
        $releaseDownloaded = $false
        try {
            Say-Info "Consultando a release mais recente no GitHub..."
            Invoke-WebRequest -Uri "$latestBase/SHA256SUMS.txt" -OutFile $sumsPath -UseBasicParsing
            $sumLine = Get-Content -Path $sumsPath | Where-Object { $_ -match '\s+SysMedic-v[^\s]+\.zip$' } | Select-Object -Last 1
            if (-not $sumLine) { throw "SHA256SUMS.txt nao contem um pacote SysMedic-v*.zip" }
            $parts = ($sumLine.Trim() -split '\s+')
            $expectedHash = $parts[0].ToLowerInvariant()
            $zipName = $parts[$parts.Length - 1]
            if ($zipName -notmatch '^SysMedic-v[^\s]+\.zip$') {
                throw "Pacote inesperado em SHA256SUMS.txt: $zipName"
            }
            $zipPath = Join-Path $tmpRoot $zipName
            Say-Info "Baixando $zipName da release mais recente..."
            Invoke-WebRequest -Uri "$latestBase/$zipName" -OutFile $zipPath -UseBasicParsing
            $releaseDownloaded = $true
        } catch {
            Say-Warn ("Nao foi possivel obter a release mais recente: " + $_.Exception.Message)
        }

        if ($releaseDownloaded) {
            $actualHash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($actualHash -ne $expectedHash) {
                Say-Error "Falha na verificacao SHA-256 de $zipName!"
                Say-Error ("  Esperado: " + $expectedHash)
                Say-Error ("  Obtido:   " + $actualHash)
                exit 1
            }
            Say-Info "SHA-256 verificado com sucesso: $zipName"
            $releaseExtract = Join-Path $tmpRoot "release_extract"
            Expand-Archive -Path $zipPath -DestinationPath $releaseExtract -Force
            $releaseFolder = Join-Path $releaseExtract "SysMedic"
            if (Test-Path $releaseFolder) {
                $payloadDir = $releaseFolder
            } else {
                $payloadDir = $releaseExtract
            }
        } else {
            # 2) Fallback para o archive do branch main apenas com autorizacao explicita
            $useMain = $AllowUnverifiedMain -or ($env:SYSMEDIC_ALLOW_UNVERIFIED_MAIN -eq "1")
            if (-not $useMain) {
                $ans = Read-Host "  Release verificada indisponivel. Baixar branch main SEM verificacao SHA-256? [s/N]"
                if ($ans -match '^(s|sim|y|yes)$') {
                    $useMain = $true
                }
            }
            if (-not $useMain) {
                Say-Error "Instalacao abortada: release verificada indisponivel. Use -AllowUnverifiedMain para prosseguir sem SHA-256."
                exit 1
            }

            Say-Warn "Baixando branch main (sem verificacao SHA-256)."
            $mainZip = Join-Path $tmpRoot "sysmedic_main.zip"
            $mainExtract = Join-Path $tmpRoot "sysmedic_extract"
            $repoZipUrl = "https://github.com/$repo/archive/refs/heads/main.zip"
            Invoke-WebRequest -Uri $repoZipUrl -OutFile $mainZip -UseBasicParsing
            Expand-Archive -Path $mainZip -DestinationPath $mainExtract -Force
            $mainFolder = Join-Path $mainExtract "SysMedic-main"
            if (Test-Path $mainFolder) {
                $payloadDir = $mainFolder
            } else {
                $payloadDir = $mainExtract
            }
        }

        Sync-Payload -Source $payloadDir -Destination $TargetDir
    } finally {
        Remove-Item -Path $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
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

$cpuzPresent = (Test-Path (Join-Path $TargetDir "Tools\CPU-Z\cpuz.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\CPU-Z\cpuz_x64.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\CPU-Z\cpuz_x32.exe"))
Write-Host ("      - " + "CPU-Z (Processador e Placa-mãe)".PadRight(46) + ": ") -NoNewline
if ($cpuzPresent) { Write-Host "[PRESENTE]" -ForegroundColor Green } else { Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow }

$hwmPresent = (Test-Path (Join-Path $TargetDir "Tools\HWMonitor\HWMonitor.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\HWMonitor\HWMonitor_x64.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\HWMonitor\HWMonitor_x32.exe"))
Write-Host ("      - " + "HWMonitor (Temperaturas e Voltagens)".PadRight(46) + ": ") -NoNewline
if ($hwmPresent) { Write-Host "[PRESENTE]" -ForegroundColor Green } else { Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow }

$cdiStatus = Find-CrystalDiskInfoStatus -RootDir $TargetDir
Write-Host ("      - " + "CrystalDiskInfo (Saúde S.M.A.R.T. de Discos)".PadRight(46) + ": ") -NoNewline
if ($cdiStatus -eq "present") {
    Write-Host "[PRESENTE]" -ForegroundColor Green
} elseif ($cdiStatus -eq "incomplete") {
    Write-Host "[INCOMPLETO: FALTA CdiResource]" -ForegroundColor Yellow
} else {
    Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow
}

$cdmPresent = Find-CrystalDiskMarkPresent -RootDir $TargetDir
Write-Host ("      - " + "CrystalDiskMark (Benchmark de Armazenamento)".PadRight(46) + ": ") -NoNewline
if ($cdmPresent) { Write-Host "[PRESENTE]" -ForegroundColor Green } else { Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow }

$wizPresent = (Test-Path (Join-Path $TargetDir "Tools\WizTree64.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\WizTree.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\WizTree\WizTree64.exe"))
Write-Host ("      - " + "WizTree (Análise de Espaço em Disco MFT)".PadRight(46) + ": ") -NoNewline
if ($wizPresent) { Write-Host "[PRESENTE]" -ForegroundColor Green } else { Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow }

$aidaPresent = (Test-Path (Join-Path $TargetDir "Tools\AIDA64 Extreme\aida64.exe")) -or (Test-Path (Join-Path $TargetDir "Tools\AIDA64\aida64.exe"))
Write-Host ("      - " + "AIDA64 Extreme (Diagnóstico e Stress)".PadRight(46) + ": ") -NoNewline
if ($aidaPresent) { Write-Host "[PRESENTE]" -ForegroundColor Green } else { Write-Host "[OPCIONAL / CONSULTE Tools\README.txt]" -ForegroundColor Yellow }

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
