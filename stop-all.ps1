# stop-all.ps1 — останавливает сервисы и оверлеи (OBS не закрывает).
$ErrorActionPreference = 'SilentlyContinue'
$log = 'F:\stream\Scripts\start-all.log'
function Log($m) { try { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

Log '--- stop-all ---'
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -match 'tts-service\.cjs' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force; Log ('stopped node ' + $_.ProcessId) }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'F:\\stream\\Scripts\\(chat-overlay|game-borderless|fix-game-window)\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force; Log ('stopped ps ' + $_.ProcessId) }
Log 'all stopped (OBS left running)'
