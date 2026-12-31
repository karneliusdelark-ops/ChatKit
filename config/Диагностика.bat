@echo off
echo Running ChatKit diagnostics...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\lib\diagnose.ps1"
echo.
echo Saved to Desktop: ChatKit-diagnostics.txt
pause
