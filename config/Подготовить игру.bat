@echo off
echo Preparing Enshrouded for windowed mode...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\lib\game-window-fix.ps1" -Setup
echo.
pause
