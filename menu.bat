@echo off
setlocal EnableDelayedExpansion
title SysMedic - Diagnostico e Manutencao (Windows)

:: Define base directory
set "BASE=%~dp0"
if "%BASE:~-1%"=="\" set "BASE=%BASE:~0,-1%"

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

:BOOTSTRAP
cls
if exist "%BASE%\bootstrap.bat" (
  call "%BASE%\bootstrap.bat"
) else (
  echo   bootstrap.bat nao encontrado na pasta raiz.
  pause
)
goto MENU

:CPUZ
if not exist "%BASE%\Tools\CPU-Z\cpuz.exe" (
  echo.
  echo   [AVISO] CPU-Z nao encontrado em: Tools\CPU-Z\cpuz.exe
  echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
  echo.
  pause
  goto MENU
)
echo   Iniciando CPU-Z...
start "" "%BASE%\Tools\CPU-Z\cpuz.exe"
goto MENU

:HWMON
if not exist "%BASE%\Tools\HWMonitor\HWMonitor.exe" (
  echo.
  echo   [AVISO] HWMonitor nao encontrado em: Tools\HWMonitor\HWMonitor.exe
  echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
  echo.
  pause
  goto MENU
)
echo   Iniciando HWMonitor...
start "" "%BASE%\Tools\HWMonitor\HWMonitor.exe"
goto MENU

:DISKINFO
set "CDI_DIR="
set "CDI_EXE="
if exist "%BASE%\Tools\CrystalDiskInfo\DiskInfo64.exe" (
  set "CDI_DIR=%BASE%\Tools\CrystalDiskInfo"
  set "CDI_EXE=%BASE%\Tools\CrystalDiskInfo\DiskInfo64.exe"
) else if exist "%BASE%\Tools\DiskInfo64.exe" (
  set "CDI_DIR=%BASE%\Tools"
  set "CDI_EXE=%BASE%\Tools\DiskInfo64.exe"
)
if not defined CDI_EXE (
  echo.
  echo   [AVISO] CrystalDiskInfo nao encontrado em: Tools\CrystalDiskInfo\DiskInfo64.exe
  echo   Consulte Tools\README.txt ou execute o Bootstrapper ^(Opcao 13^).
  echo.
  pause
  goto MENU
)
if not exist "%CDI_DIR%\CdiResource" (
  echo.
  echo   [ERRO] Pasta CdiResource nao encontrada em: %CDI_DIR%\CdiResource
  echo   O CrystalDiskInfo exige a pasta CdiResource ^(HTML/temas/idiomas^) junto ao DiskInfo64.exe.
  echo   Extraia o ZIP portatil completo do CrystalDiskInfo em: Tools\CrystalDiskInfo\
  echo.
  pause
  goto MENU
)
echo   Iniciando CrystalDiskInfo...
start "" /D "%CDI_DIR%" "%CDI_EXE%"
goto MENU

:DISKMARK
if not exist "%BASE%\Tools\CrystalDiskMark8\DiskMark64.exe" (
  echo.
  echo   [AVISO] CrystalDiskMark nao encontrado em: Tools\CrystalDiskMark8\DiskMark64.exe
  echo   Consulte Tools\README.txt ou execute o Bootstrapper (Opcao 13).
  echo.
  pause
  goto MENU
)
echo   Iniciando CrystalDiskMark...
start "" "%BASE%\Tools\CrystalDiskMark8\DiskMark64.exe"
goto MENU

:WIZTREE
if not exist "%BASE%\Tools\WizTree64.exe" (
  echo.
  echo   [AVISO] WizTree nao encontrado em: Tools\WizTree64.exe
  echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
  echo.
  pause
  goto MENU
)
echo   Iniciando WizTree...
start "" "%BASE%\Tools\WizTree64.exe"
goto MENU

:AIDA64
if not exist "%BASE%\Tools\AIDA64 Extreme\aida64.exe" (
  echo.
  echo   [AVISO] AIDA64 Extreme nao encontrado em: Tools\AIDA64 Extreme\aida64.exe
  echo   Consulte Tools\README.txt para orientacoes de como adicionar a ferramenta.
  echo.
  pause
  goto MENU
)
echo   Iniciando AIDA64 Extreme...
start "" "%BASE%\Tools\AIDA64 Extreme\aida64.exe"
goto MENU

:BATTERY
cls
echo =================================================================
echo   Diagnostico de Saude e Desgaste da Bateria (Windows)
echo =================================================================
echo.
powershell -NoProfile -Command ^
  "$b = Get-CimInstance Win32_Battery; if ($b) { $b | Select-Object Name, DeviceID, EstimatedChargeRemaining, BatteryStatus | Format-List; powercfg /batteryreport /output '%BASE%\Laudos\battery_report.html'; Write-Host 'Relatorio HTML completo gerado em Laudos\battery_report.html' -ForegroundColor Green } else { Write-Host 'Nenhuma bateria encontrada (Computador Desktop).' -ForegroundColor Yellow }"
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
  "$dateSlug = (Get-Date).ToString('yyyyMMdd_HHmmss'); $out = '%BASE%\Laudos\Laudo_' + $env:COMPUTERNAME + '_' + $dateSlug + '.txt'; & { Write-Output '================================================================================'; Write-Output '                   LAUDO TECNICO DE DIAGNOSTICO DE HARDWARE'; Write-Output '================================================================================'; Write-Output ('Data/Hora: ' + (Get-Date).ToString('dd/MM/yyyy HH:mm:ss')); Write-Output ('Computador: ' + $env:COMPUTERNAME); Write-Output ''; Write-Output '--------------------------------------------------------------------------------'; Write-Output '1. INVENTARIO DO SISTEMA'; Write-Output '--------------------------------------------------------------------------------'; Get-CimInstance Win32_ComputerSystem | Select-Object Manufacturer, Model | Format-List | Out-String; Get-CimInstance Win32_Processor | Select-Object Name, NumberOfCores, MaxClockSpeed | Format-List | Out-String; Get-CimInstance Win32_DiskDrive | Select-Object Model, Size, Status | Format-List | Out-String; Write-Output '--------------------------------------------------------------------------------'; Write-Output '2. O QUE FOI EFETIVAMENTE TESTADO'; Write-Output '--------------------------------------------------------------------------------'; $errs = Get-CimInstance Win32_PnPEntity | Where-Object { $_.ConfigManagerErrorCode -ne 0 }; if ($errs) { Write-Output '[ALERTA] Dispositivos com erro de driver identificados.' } else { Write-Output '[APROVADO] Gerenciador de dispositivos 100%% operacional sem erros.' }; Write-Output '================================================================================'; Write-Output 'Assinatura do Tecnico: ___________________________'; } | Out-File -FilePath $out -Encoding utf8; Write-Host ('Laudo gerado com sucesso em: ' + $out) -ForegroundColor Green"
echo =================================================================
echo.
pause
goto MENU

:EXIT
echo   Saindo do SysMedic.
exit /b 0
