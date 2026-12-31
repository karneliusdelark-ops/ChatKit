# start-all.ps1 — запускает всё для стрима: OBS (если закрыт), сервисы сцен/TTS, чат-оверлей, безрамочный режим.
$ErrorActionPreference = 'SilentlyContinue'
$log = 'F:\stream\Scripts\start-all.log'
function Log($m) { try { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

Log '--- start-all ---'

# 1) остановить старые процессы сервисов и оверлеев
Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -match 'tts-service\.cjs' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -match 'F:\\stream\\Scripts\\(chat-overlay|game-borderless|fix-game-window)\.ps1' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep -Seconds 2

# 2) OBS
$obsExe = 'C:\Program Files\obs-studio\bin\64bit\obs64.exe'
if (-not (Get-Process obs64 -ErrorAction SilentlyContinue)) {
    if (Test-Path $obsExe) {
        Start-Process -FilePath $obsExe -WorkingDirectory (Split-Path $obsExe -Parent)
        Log 'started OBS'
        Start-Sleep -Seconds 10
    } else { Log 'OBS exe not found' }
} else { Log 'OBS already running' }

# 3) node-сервисы
Start-Process -FilePath 'C:\Program Files\nodejs\node.exe' -ArgumentList 'F:\stream\Scripts\tts\tts-service.cjs' -WindowStyle Hidden
Log 'started tts service'
Start-Sleep -Seconds 3

# 4) оверлеи
$ps = 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe'
Start-Process -FilePath $ps -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','F:\stream\Scripts\chat-overlay.ps1' -WindowStyle Hidden
Start-Process -FilePath $ps -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','F:\stream\Scripts\game-borderless.ps1' -WindowStyle Hidden
Start-Process -FilePath $ps -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','F:\stream\Scripts\fix-game-window.ps1' -WindowStyle Hidden
Log 'started overlays'
Log 'all started'
