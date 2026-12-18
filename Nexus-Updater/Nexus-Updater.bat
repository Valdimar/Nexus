@echo off
rem Double-click to install or update your addons. Options go after the name, e.g. Nexus-Updater.bat -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Nexus-Updater.ps1" %*
echo.
pause
