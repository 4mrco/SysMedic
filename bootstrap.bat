@echo off
setlocal
title SysMedic — Bootstrapper e Instalador (Windows)
cd /d "%~dp0"

echo =================================================================
echo   SysMedic — Instalador e Bootstrapper (Windows)
echo =================================================================
echo.

powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0bootstrap.ps1" %*
if %ERRORLEVEL% NEQ 0 (
    echo.
    echo [AVISO] O processo finalizou com codigo: %ERRORLEVEL%
    pause
)
