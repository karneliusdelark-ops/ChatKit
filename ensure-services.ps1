# ensure-services.ps1 — сторож: поднимает сервисы и оверлеи, если они упали.
$ErrorActionPreference = 'SilentlyContinue'
$log = 'F:\stream\Scripts\ensure-services.log'
function Log($m) { try { Add-Content -Path $log -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

function PortOpen([int]$p) {
    try {
        $c = New-Object System.Net.Sockets.TcpClient
        $ok = $c.ConnectAsync('127.0.0.1', $p).Wait(1500)
        $c.Close()
        return $ok
    } catch { return $false }
}

function NodeRunning([string]$pattern) {
    $procs = Get-CimInstance Win32_Process -Filter "Name='node.exe'" -ErrorAction SilentlyContinue
    foreach ($p in $procs) { if ($p.CommandLine -and $p.CommandLine -match $pattern) { return $true } }
    return $false
}

function PsRunning([string]$pattern) {
    $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue
    foreach ($p in $procs) { if ($p.CommandLine -and $p.CommandLine -match $pattern) { return $true } }
    return $false
}

if (-not (NodeRunning 'scene-service\.cjs')) {
    Start-Process -FilePath 'C:\Program Files\nodejs\node.exe' -ArgumentList 'F:\stream\Scripts\scene-service.cjs' -WindowStyle Hidden
    Log 'started scene-service'
}
if (-not (NodeRunning 'tts-service\.cjs')) {
    Start-Process -FilePath 'C:\Program Files\nodejs\node.exe' -ArgumentList 'F:\stream\Scripts\tts\tts-service.cjs' -WindowStyle Hidden
    Log 'started tts-service'
}
if (-not (PsRunning 'F:\\stream\\Scripts\\chat-overlay\.ps1')) {
    Start-Process -FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','F:\stream\Scripts\chat-overlay.ps1' -WindowStyle Hidden
    Log 'started chat-overlay'
}
if (-not (PsRunning 'F:\\stream\\Scripts\\game-borderless\.ps1')) {
    Start-Process -FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','F:\stream\Scripts\game-borderless.ps1' -WindowStyle Hidden
    Log 'started game-borderless'
}
if (-not (PsRunning 'fix-game-window\.ps1')) {
    Start-Process -FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList '-NoProfile','-ExecutionPolicy','Bypass','-WindowStyle','Hidden','-File','F:\stream\Scripts\fix-game-window.ps1' -WindowStyle Hidden
    Log 'started fix-game-window'
}
