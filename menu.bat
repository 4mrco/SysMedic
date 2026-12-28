@echo off
setlocal DisableDelayedExpansion
title SysMedic - Diagnostico e Manutencao (Windows)

:: Define base directory
set "BASE=%~dp0"
if "%BASE:~-1%"=="\" set "BASE=%BASE:~0,-1%"

:: Effective system architecture (handles WOW64 on x64 and ARM64)
set "SYS_ARCH=%PROCESSOR_ARCHITECTURE%"
if defined PROCESSOR_ARCHITEW6432 set "SYS_ARCH=%PROCESSOR_ARCHITEW6432%"

if not exist "%BASE%\Laudos" mkdir "%BASE%\Laudos"

:MENU
cls
echo =================================================================
echo   SysMedic - Toolkit de Diagnostico Portatil (Windows)
echo =================================================================
echo.
echo   [Ferramentas Portateis Integradas]
echo    1) CPU-Z            - Processador, Placa-mae, RAM e Cache
echo    2) HWMonitor        - Temperaturas, Ventoinhas e Tensoes
echo    3) CrystalDiskInfo  - Saude do SSD/HD e Atributos S.M.A.R.T.
echo    4) CrystalDiskMark  - Teste de Velocidade de Leitura e Gravacao
echo    5) WizTree          - Analise Visual de Espaco em Disco
echo    6) AIDA64 Extreme   - Diagnostico Completo e Stress Test
echo.
echo   [Diagnosticos do Sistema e Hardware - Nativos / 100%% Funcionais]
echo    7) Saude da Bateria - Desgaste, Capacidade e Ciclos (Laptops)
echo    8) Logs de Falhas   - Varredura de Telas Azuis (BSOD) e WHEA
echo    9) Teste de Rede    - Conectividade, Gateway, DNS e Internet
echo   10) Drivers e Disp.  - Detectar Dispositivos com Erro / Sem Driver
echo   11) Teste de Memoria - Teste de Integridade de Memoria RAM
echo   12) Gerar Laudo      - Exportar Laudo Tecnico Completo (Laudos\)
echo.
echo   [Instalacao e Auditoria]
echo   13) Bootstrapper     - Instalar no Sistema / Pendrive / Auditar Ferramentas
echo    0) Sair
echo.
echo =================================================================
set "CHOICE="
set /p "CHOICE=  Escolha uma opcao [0-13] > "

if "%CHOICE%"=="1" goto CPUZ
if "%CHOICE%"=="2" goto HWMON
if "%CHOICE%"=="3" goto DISKINFO
if "%CHOICE%"=="4" goto DISKMARK
if "%CHOICE%"=="5" goto WIZTREE
if "%CHOICE%"=="6" goto AIDA64
if "%CHOICE%"=="7" goto BATTERY
if "%CHOICE%"=="8" goto HWERRORS
if "%CHOICE%"=="9" goto NETDIAG
if "%CHOICE%"=="10" goto DRIVERS
if "%CHOICE%"=="11" goto RAMTEST
if "%CHOICE%"=="12" goto EXPORT
if "%CHOICE%"=="13" goto BOOTSTRAP
if "%CHOICE%"=="0" goto EXIT
if /i "%CHOICE%"=="q" goto EXIT

echo   Opcao invalida.
timeout /t 1 >nul
goto MENU

:LAUNCH_EXE
echo   Iniciando %~1...
start "" /D "%~3" "%~2"
if not errorlevel 1 exit /b 0
echo.
echo   [ERRO] Nao foi possivel iniciar %~1.
echo   Possiveis causas:
echo     - Elevacao UAC recusada ou bloqueada por politica do sistema
echo     - SmartScreen ou antivirus bloqueando o executavel
echo     - SysMedic em unidade de rede mapeada inacessivel ao token elevado
echo.
pause
exit /b 1

:BOOTSTRAP
cls
if not exist "%BASE%\bootstrap.bat" goto BOOTSTRAP_MISSING
call "%BASE%\bootstrap.bat"
goto MENU

:BOOTSTRAP_MISSING
echo   bootstrap.bat nao encontrado na pasta raiz.
pause
goto MENU

:CPUZ
set "CPUZ_DIR=%BASE%\Tools\CPU-Z"
set "CPUZ_EXE="
if /i "%SYS_ARCH%"=="x86" (
  for %%E in (cpuz.exe cpuz_x32.exe cpuz_x64.exe) do call :FIND_FIRST CPUZ_EXE "%CPUZ_DIR%\%%E"
) else (
  for %%E in (cpuz.exe cpuz_x64.exe cpuz_x32.exe) do call :FIND_FIRST CPUZ_EXE "%CPUZ_DIR%\%%E"
)
if not defined CPUZ_EXE goto CPUZ_MISSING
call :LAUNCH_EXE "CPU-Z" "%CPUZ_EXE%" "%CPUZ_DIR%"
goto MENU

:CPUZ_MISSING
echo.
echo   [AVISO] CPU-Z nao encontrado em: Tools\CPU-Z\cpuz.exe
echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
echo.
pause
goto MENU

:HWMON
set "HWM_DIR=%BASE%\Tools\HWMonitor"
set "HWM_EXE="
if /i "%SYS_ARCH%"=="x86" (
  for %%E in (HWMonitor.exe HWMonitor_x32.exe HWMonitor_x64.exe) do call :FIND_FIRST HWM_EXE "%HWM_DIR%\%%E"
) else (
  for %%E in (HWMonitor.exe HWMonitor_x64.exe HWMonitor_x32.exe) do call :FIND_FIRST HWM_EXE "%HWM_DIR%\%%E"
)
if not defined HWM_EXE goto HWMON_MISSING
call :LAUNCH_EXE "HWMonitor" "%HWM_EXE%" "%HWM_DIR%"
goto MENU

:HWMON_MISSING
echo.
echo   [AVISO] HWMonitor nao encontrado em: Tools\HWMonitor\HWMonitor.exe
echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
echo.
pause
goto MENU

:FIND_FIRST
if defined %~1 exit /b 0
if exist "%~2" set "%~1=%~2"
exit /b 0

:DISKINFO
set "CDI_DIR="
set "CDI_EXE="
set "CDI_INCOMPLETE_DIR="
set "CDI_INCOMPLETE_EXE="
if /i "%SYS_ARCH%"=="ARM64" (
  set "CDI_CANDS=DiskInfoA64.exe DiskInfoA64S.exe DiskInfoA64A.exe DiskInfoA64K.exe DiskInfo64.exe DiskInfo64S.exe DiskInfo64A.exe DiskInfo64K.exe DiskInfo32.exe DiskInfo32S.exe DiskInfo32A.exe DiskInfo32K.exe"
) else if /i "%SYS_ARCH%"=="x86" (
  set "CDI_CANDS=DiskInfo32.exe DiskInfo32S.exe DiskInfo32A.exe DiskInfo32K.exe"
) else (
  set "CDI_CANDS=DiskInfo64.exe DiskInfo64S.exe DiskInfo64A.exe DiskInfo64K.exe DiskInfo32.exe DiskInfo32S.exe DiskInfo32A.exe DiskInfo32K.exe"
)

call :CHECK_CDI_DIR "%BASE%\Tools\CrystalDiskInfo"
if not defined CDI_EXE if exist "%BASE%\Tools\CrystalDiskInfo" (
  for /d %%D in ("%BASE%\Tools\CrystalDiskInfo\CrystalDiskInfo*") do call :CHECK_CDI_DIR "%%~fD"
)
if not defined CDI_EXE (
  for /d %%D in ("%BASE%\Tools\CrystalDiskInfo*") do call :CHECK_CDI_DIR "%%~fD"
)
if not defined CDI_EXE call :CHECK_CDI_DIR "%BASE%\Tools"

if defined CDI_EXE goto CDI_READY
if defined CDI_INCOMPLETE_EXE goto CDI_NO_RESOURCE

echo.
echo   [AVISO] CrystalDiskInfo nao encontrado em: Tools\CrystalDiskInfo\
echo   Consulte Tools\README.txt ou execute o Bootstrapper ^(Opcao 13^).
echo.
pause
goto MENU

:CDI_READY
call :LAUNCH_EXE "CrystalDiskInfo" "%CDI_EXE%" "%CDI_DIR%"
goto MENU

:CDI_NO_RESOURCE
echo.
echo   [ERRO] Pasta CdiResource nao encontrada junto ao CrystalDiskInfo.
echo   Pasta verificada: "%CDI_INCOMPLETE_DIR%"
echo   O CrystalDiskInfo exige a pasta CdiResource ^(HTML/temas/idiomas^) junto ao executavel.
echo   Extraia o ZIP portatil completo do CrystalDiskInfo em: Tools\CrystalDiskInfo\
echo.
pause
goto MENU

:CHECK_CDI_DIR
if defined CDI_EXE exit /b 0
if not exist "%~1" exit /b 0
for %%E in (%CDI_CANDS%) do call :TRY_CDI_EXE "%~1" "%%E"
exit /b 0

:TRY_CDI_EXE
if defined CDI_EXE exit /b 0
if not exist "%~1\%~2" exit /b 0
if exist "%~1\CdiResource" (
  set "CDI_DIR=%~1"
  set "CDI_EXE=%~1\%~2"
  exit /b 0
)
if not defined CDI_INCOMPLETE_EXE (
  set "CDI_INCOMPLETE_DIR=%~1"
  set "CDI_INCOMPLETE_EXE=%~1\%~2"
)
exit /b 0

:DISKMARK
set "CDM_DIR="
set "CDM_EXE="
if /i "%SYS_ARCH%"=="ARM64" (
  set "CDM_CANDS=DiskMarkA64.exe DiskMarkA64S.exe DiskMarkA64A.exe DiskMarkA64K.exe DiskMark64.exe DiskMark64S.exe DiskMark64A.exe DiskMark64K.exe DiskMark32.exe DiskMark32S.exe DiskMark32A.exe DiskMark32K.exe"
) else if /i "%SYS_ARCH%"=="x86" (
  set "CDM_CANDS=DiskMark32.exe DiskMark32S.exe DiskMark32A.exe DiskMark32K.exe"
) else (
  set "CDM_CANDS=DiskMark64.exe DiskMark64S.exe DiskMark64A.exe DiskMark64K.exe DiskMark32.exe DiskMark32S.exe DiskMark32A.exe DiskMark32K.exe"
)

call :CHECK_CDM_DIR "%BASE%\Tools\CrystalDiskMark"
if not defined CDM_EXE (
  for /d %%D in ("%BASE%\Tools\CrystalDiskMark*") do call :CHECK_CDM_DIR "%%~fD"
)
if not defined CDM_EXE (
  for /d %%D in ("%BASE%\Tools\CrystalDiskMark*") do (
    for /d %%S in ("%%~fD\CrystalDiskMark*") do call :CHECK_CDM_DIR "%%~fS"
  )
)
if not defined CDM_EXE goto DISKMARK_MISSING
call :LAUNCH_EXE "CrystalDiskMark" "%CDM_EXE%" "%CDM_DIR%"
goto MENU

:DISKMARK_MISSING
echo.
echo   [AVISO] CrystalDiskMark nao encontrado em: Tools\CrystalDiskMark8\ ou Tools\CrystalDiskMark*\
echo   Consulte Tools\README.txt ou execute o Bootstrapper ^(Opcao 13^).
echo.
pause
goto MENU

:CHECK_CDM_DIR
if defined CDM_EXE exit /b 0
if not exist "%~1" exit /b 0
for %%E in (%CDM_CANDS%) do call :TRY_CDM_EXE "%~1" "%%E"
exit /b 0

:TRY_CDM_EXE
if defined CDM_EXE exit /b 0
if not exist "%~1\%~2" exit /b 0
set "CDM_DIR=%~1"
set "CDM_EXE=%~1\%~2"
exit /b 0

:WIZTREE
set "WIZ_DIR="
set "WIZ_EXE="
if /i "%SYS_ARCH%"=="x86" (
  set "WIZ_CANDS=WizTree.exe WizTree64.exe"
) else (
  set "WIZ_CANDS=WizTree64.exe WizTree.exe"
)
for %%E in (%WIZ_CANDS%) do call :TRY_WIZ_EXE "%BASE%\Tools" "%%E"
for %%E in (%WIZ_CANDS%) do call :TRY_WIZ_EXE "%BASE%\Tools\WizTree" "%%E"
if not defined WIZ_EXE goto WIZTREE_MISSING
call :LAUNCH_EXE "WizTree" "%WIZ_EXE%" "%WIZ_DIR%"
goto MENU

:WIZTREE_MISSING
echo.
echo   [AVISO] WizTree nao encontrado em: Tools\WizTree64.exe
echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
echo.
pause
goto MENU

:TRY_WIZ_EXE
if defined WIZ_EXE exit /b 0
if not exist "%~1\%~2" exit /b 0
set "WIZ_DIR=%~1"
set "WIZ_EXE=%~1\%~2"
exit /b 0

:AIDA64
set "AIDA_DIR="
set "AIDA_EXE="
if exist "%BASE%\Tools\AIDA64 Extreme\aida64.exe" (
  set "AIDA_DIR=%BASE%\Tools\AIDA64 Extreme"
  set "AIDA_EXE=%BASE%\Tools\AIDA64 Extreme\aida64.exe"
) else if exist "%BASE%\Tools\AIDA64\aida64.exe" (
  set "AIDA_DIR=%BASE%\Tools\AIDA64"
  set "AIDA_EXE=%BASE%\Tools\AIDA64\aida64.exe"
)
if not defined AIDA_EXE goto AIDA64_MISSING
call :LAUNCH_EXE "AIDA64 Extreme" "%AIDA_EXE%" "%AIDA_DIR%"
goto MENU

:AIDA64_MISSING
echo.
echo   [AVISO] AIDA64 Extreme nao encontrado em: Tools\AIDA64 Extreme\aida64.exe
echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
echo.
pause
goto MENU

:BATTERY
cls
echo =================================================================
echo   Diagnostico de Saude e Desgaste da Bateria (Windows)
echo =================================================================
echo.
powershell -NoProfile -Command ^
  "$b = Get-CimInstance Win32_Battery; if ($b) { $b | Select-Object Name, DeviceID, EstimatedChargeRemaining, BatteryStatus | Format-List; $out = Join-Path $env:BASE 'Laudos\battery_report.html'; & powercfg /batteryreport /output $out; if ($LASTEXITCODE -eq 0) { Write-Host ('Relatorio HTML completo gerado em: ' + $out) -ForegroundColor Green } else { Write-Host ('[AVISO] powercfg retornou codigo ' + $LASTEXITCODE + '. Tente executar como Administrador.') -ForegroundColor Yellow } } else { Write-Host 'Nenhuma bateria encontrada (Computador Desktop).' -ForegroundColor Yellow }"
echo =================================================================
echo.
pause
goto MENU

:HWERRORS
cls
echo =================================================================
echo   Varredura de Telas Azuis (BSOD), WHEA e Reboots Inesperados
echo =================================================================
echo.
powershell -NoProfile -Command ^
  "Write-Host 'Buscando falhas criticas (Kernel-Power ID 41 / EventLog 6008 / WHEA Level 1-2) nos ultimos 30 dias...' -ForegroundColor Cyan; $since = (Get-Date).AddDays(-30); $kp = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-Kernel-Power'; Id=41; StartTime=$since} -ErrorAction SilentlyContinue; $el = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='EventLog'; Id=6008; StartTime=$since} -ErrorAction SilentlyContinue; $whea = Get-WinEvent -FilterHashtable @{LogName='System'; ProviderName='Microsoft-Windows-WHEA-Logger'; Level=@(1,2); StartTime=$since} -ErrorAction SilentlyContinue; $events = @($kp) + @($el) + @($whea) | Where-Object { $_ -ne $null } | Sort-Object TimeCreated -Descending; if ($events.Count -gt 0) { Write-Host ('Detectados ' + $events.Count + ' eventos criticos:') -ForegroundColor Red; $events | Select-Object TimeCreated, ProviderName, Id, Message -First 10 | Format-Table -Wrap } else { Write-Host '[OK] Zero registros criticos (Kernel-Power 41, desligamento inesperado 6008 ou WHEA 1/2) nos ultimos 30 dias.' -ForegroundColor Green }"
echo =================================================================
echo.
pause
goto MENU

:NETDIAG
cls
echo =================================================================
echo   Diagnostico de Rede e Conectividade
echo =================================================================
echo.
powershell -NoProfile -Command ^
  "Write-Host '--- 1. Adaptadores de Rede ---' -ForegroundColor Cyan; Get-NetAdapter | Select-Object Name, Status, LinkSpeed, MacAddress | Format-Table; Write-Host '--- 2. Teste de Gateway Local ---' -ForegroundColor Cyan; $gw = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric, InterfaceMetric | Select-Object -First 1 -ExpandProperty NextHop; if ($gw) { Write-Host ('Gateway selecionado (menor metrica): ' + $gw); Test-NetConnection -ComputerName $gw } else { Write-Host 'Sem gateway configurado' -ForegroundColor Red }; Write-Host '--- 3. Resolucao DNS e Internet Externa ---' -ForegroundColor Cyan; Test-NetConnection -ComputerName '8.8.8.8'; Resolve-DnsName 'google.com' -ErrorAction SilentlyContinue | Select-Object Name, IPAddress | Format-Table"
echo =================================================================
echo.
pause
goto MENU

:DRIVERS
cls
echo =================================================================
echo   Verificacao de Dispositivos sem Driver ou com Erro
echo =================================================================
echo.
powershell -NoProfile -Command ^
  "$errs = Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 }; if ($errs) { Write-Host 'Dispositivos com erro ou driver ausente:' -ForegroundColor Red; $errs | Select-Object Name, DeviceID, ConfigManagerErrorCode | Format-Table -Wrap } else { Write-Host '[OK] Todos os dispositivos de hardware estao operacionais sem erros no Gerenciador.' -ForegroundColor Green }"
echo =================================================================
echo.
pause
goto MENU

:RAMTEST
cls
echo =================================================================
echo   Diagnostico de Memoria RAM
echo =================================================================
echo.
echo   1) Iniciar Diagnostico de Memoria do Windows (Reinicia o PC)
echo   2) Voltar
echo.
set "RAM_OPT="
set /p "RAM_OPT=  Escolha [1-2] > "
if "%RAM_OPT%"=="1" (
  echo   Iniciando agendamento do Diagnostico de Memoria...
  mdsched.exe
)
goto MENU

:EXPORT
cls
echo =================================================================
echo   Gerador de Laudo Tecnico (Windows)
echo =================================================================
echo   Coletando dados e compilando diagnostico...
powershell -NoProfile -Command ^
  "$dateSlug = (Get-Date).ToString('yyyyMMdd_HHmmss'); $safeHost = ($env:COMPUTERNAME -replace '[^A-Za-z0-9._-]', '_'); $out = Join-Path $env:BASE ('Laudos\Laudo_' + $safeHost + '_' + $dateSlug + '.txt'); try { & { Write-Output '================================================================================'; Write-Output '                   LAUDO TECNICO DE DIAGNOSTICO DE HARDWARE'; Write-Output '================================================================================'; Write-Output ('Data/Hora: ' + (Get-Date).ToString('dd/MM/yyyy HH:mm:ss')); Write-Output ('Computador: ' + $env:COMPUTERNAME); Write-Output ''; Write-Output '--------------------------------------------------------------------------------'; Write-Output '1. INVENTARIO DO SISTEMA'; Write-Output '--------------------------------------------------------------------------------'; Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model | Format-List | Out-String; Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, MaxClockSpeed | Format-List | Out-String; Get-CimInstance Win32_DiskDrive | Select-Object Model, Size, Status | Format-List | Out-String; Write-Output '--------------------------------------------------------------------------------'; Write-Output '2. O QUE FOI EFETIVAMENTE TESTADO'; Write-Output '--------------------------------------------------------------------------------'; $errs = Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 }; if ($errs) { Write-Output '[ALERTA] Dispositivos com erro de driver identificados.' } else { Write-Output '[APROVADO] Gerenciador de dispositivos 100%% operacional sem erros.' }; Write-Output '================================================================================'; Write-Output 'Assinatura do Tecnico: ___________________________'; } | Out-File -FilePath $out -Encoding utf8; Write-Host ('Laudo gerado com sucesso em: ' + $out) -ForegroundColor Green } catch { Write-Host ('[ERRO] Falha ao gerar laudo: ' + $_.Exception.Message) -ForegroundColor Red }"
echo =================================================================
echo.
pause
goto MENU

:EXIT
echo   Saindo do SysMedic.
exit /b 0
