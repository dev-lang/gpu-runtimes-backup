@echo off
rem ============================================================
rem  Lanza la GUI del backup de plugins del launcher.
rem  Doble click aca para abrirla (evita abrir el .ps1 en Notepad).
rem  Dejar este .bat en la MISMA carpeta que el .ps1.
rem ============================================================
setlocal
set "PS1=%~dp0Backup-LauncherPlugins-GUI.ps1"

if not exist "%PS1%" (
    echo No se encontro "Backup-LauncherPlugins-GUI.ps1" en esta carpeta:
    echo   %~dp0
    echo Deja este .bat junto al .ps1 y volve a intentar.
    echo.
    pause
    exit /b 1
)

rem Usa Windows PowerShell 5.1 (viene con Windows). -STA es necesario para la ventana.
start "" powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%PS1%"
endlocal
