param(
    [string]$ProcessName = ''
)

# game-window-fix.ps1 (ChatKit) — делает так, чтобы Enshrouded запускался в оконном режиме
# и без «оптимизаций полного экрана» (иначе оверлей не виден поверх активной игры).
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$logDir = Join-Path $root 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'game-window-fix.log'
function Log($m) { try { Add-Content -Path $logFile -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

$settings = Get-Content (Join-Path $root 'settings.json') -Raw | ConvertFrom-Json
if (-not $ProcessName) { $ProcessName = [string]$settings.gameProcess }
if (-not $ProcessName) { $ProcessName = 'enshrouded' }

Add-Type -AssemblyName System.Windows.Forms
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

$pathFile = Join-Path $root 'game-path.txt'
$layersKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'

function Set-FsoFlag($exe) {
    if (-not $exe) { return }
    if (-not (Test-Path $layersKey)) { New-Item -Path $layersKey -Force | Out-Null }
    $cur = (Get-ItemProperty -Path $layersKey -Name $exe -ErrorAction SilentlyContinue).$exe
    if ($cur -ne '~ DISABLEDXMAXIMIZEDWINDOWEDMODE') {
        Set-ItemProperty -Path $layersKey -Name $exe -Value '~ DISABLEDXMAXIMIZEDWINDOWEDMODE' -Type String
        Log ('FSO flag set: ' + $exe)
    }
}

function Patch-Config($exe) {
    if (-not $exe) { return }
    $dir = Split-Path $exe -Parent
    $cfg = Join-Path $dir 'enshrouded_local.json'
    if (-not (Test-Path $cfg)) { Log ('config not found: ' + $cfg); return }
    Start-Sleep -Seconds 4   # дать игре дописать конфиг после выхода
    try {
        $raw = Get-Content $cfg -Raw -Encoding UTF8
        $j = $raw | ConvertFrom-Json
        $mode = $j.graphics.windowMode
        if ($mode -ne 'Windowed') {
            Copy-Item $cfg (Join-Path $logDir ('enshrouded_local_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + '.json')) -Force
            $j.graphics.windowMode = 'Windowed'
            $j.graphics.windowSize = [pscustomobject]@{ x = $scr.Width; y = $scr.Height }
            $j.graphics.windowPosition = [pscustomobject]@{ x = 0; y = 0 }
            $out = $j | ConvertTo-Json -Depth 12
            [System.IO.File]::WriteAllText($cfg, $out, (New-Object System.Text.UTF8Encoding($false)))
            Log ('config patched: windowMode ' + $mode + ' -> Windowed ' + $scr.Width + 'x' + $scr.Height)
        } else {
            Log 'config already Windowed'
        }
    } catch { Log ('config patch error: ' + $_.Exception.Message) }
}

# известный путь из прошлого запуска
$knownExe = ''
if (Test-Path $pathFile) { $knownExe = (Get-Content $pathFile -Raw).Trim() }
if ($knownExe) { Set-FsoFlag $knownExe }

Log ('game-window-fix started for ' + $ProcessName)
$lastExe = $knownExe
$wasRunning = $false

while ($true) {
    $p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($p) {
        if (-not $wasRunning) {
            $wasRunning = $true
            $exe = $p.Path
            if ($exe) {
                $lastExe = $exe
                try { [System.IO.File]::WriteAllText($pathFile, $exe, (New-Object System.Text.UTF8Encoding($false))) } catch {}
                Set-FsoFlag $exe
            }
        }
        Start-Sleep -Seconds 2
        continue
    }

    if ($wasRunning -or $lastExe) {
        $wasRunning = $false
        if ($lastExe) { Patch-Config $lastExe }
    }
    Start-Sleep -Seconds 4
}
