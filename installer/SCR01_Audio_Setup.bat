@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0SCR01_Audio_Installer.ps1" %*
pause
