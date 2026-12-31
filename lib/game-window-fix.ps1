param(
    [string]$ProcessName = '',
    [switch]$Setup
)

# game-window-fix.ps1 (ChatKit) — делает так, чтобы Enshrouded запускался в оконном режиме
# и без «оптимизаций полного экрана» (иначе оверлей не виден поверх активной игры).
# -Setup: разовая подготовка (когда игра закрыта) — сразу правит конфиг и ставит FSO-флаг.
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'game-window-fix.log'
function Log($m) { try { Add-Content -Path $logFile -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

$settings = [IO.File]::ReadAllText((Join-Path $root 'settings.json'), [Text.Encoding]::UTF8)
if ($settings.Length -gt 0 -and $settings[0] -eq [char]0xFEFF) { $settings = $settings.Substring(1) }
$settings = $settings | ConvertFrom-Json
if (-not $ProcessName) { $ProcessName = [string]$settings.gameProcess }
if (-not $ProcessName) { $ProcessName = 'enshrouded' }

Add-Type -AssemblyName System.Windows.Forms
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds

$pathFile = Join-Path $root 'game-path.txt'
$layersKey = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'

function Get-GameProc { return (Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1) }

function Set-FsoFlag($exe) {
    if (-not $exe) { return }
    if (-not (Test-Path $layersKey)) { New-Item -Path $layersKey -Force | Out-Null }
    $cur = (Get-ItemProperty -Path $layersKey -Name $exe -ErrorAction SilentlyContinue).$exe
    if ($cur -ne '~ DISABLEDXMAXIMIZEDWINDOWEDMODE') {
        Set-ItemProperty -Path $layersKey -Name $exe -Value '~ DISABLEDXMAXIMIZEDWINDOWEDMODE' -Type String
        Log ('FSO flag set: ' + $exe)
    }
}

function Find-GamePath {
    $p = Get-GameProc
    if ($p -and $p.Path) { return $p.Path }
    if (Test-Path $pathFile) {
        $x = (Get-Content $pathFile -Raw).Trim()
        if ($x -and (Test-Path $x)) { return $x }
    }
    # Steam: путь из реестра + библиотеки из libraryfolders.vdf
    $libs = @()
    $steam = (Get-ItemProperty -Path 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
    if ($steam) {
        $libs += $steam
        $vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
        if (Test-Path $vdf) {
            Get-Content $vdf | ForEach-Object {
                if ($_ -match '"path"\s+"([^"]+)"') { $libs += ($matches[1] -replace '\\\\', '\') }
            }
        }
    }
    foreach ($lib in $libs) {
        $cand = Join-Path $lib 'steamapps\common\Enshrouded\enshrouded.exe'
        if (Test-Path $cand) { return $cand }
    }
    return ''
}

function Find-GameConfig($exe) {
    $cands = New-Object System.Collections.Generic.List[string]
    if ($exe) { $cands.Add((Join-Path (Split-Path $exe -Parent) 'enshrouded_local.json')) }
    $savedDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Saved Games\Enshrouded'
    if (-not (Test-Path $savedDir)) { $savedDir = Join-Path ([Environment]::GetFolderPath('MyDocuments')) '..\Saved Games\Enshrouded' }
    $saved = (Resolve-Path $savedDir -ErrorAction SilentlyContinue)
    if ($saved) {
        foreach ($p in @((Join-Path $saved 'enshrouded_local.json'), (Join-Path $saved 'migrated\enshrouded_local.json'))) { $cands.Add($p) }
    }
    $app = Join-Path $env:LOCALAPPDATA 'Enshrouded'
    $cands.Add((Join-Path $app 'Saved\Config\Windows\enshrouded_local.json'))
    $cands.Add((Join-Path $app 'Saved\Config\WindowsClient\enshrouded_local.json'))
    foreach ($c in $cands) { if (Test-Path $c) { return $c } }
    return ''
}

function Patch-Config($exe, [int]$delay = 0) {
    $cfg = Find-GameConfig $exe
    if (-not $cfg) { Log 'config not found (game does not save it yet - it will be patched after the first exit from the game)'; return }
    if ($delay -gt 0) { Start-Sleep -Seconds $delay }
    try {
        $raw = Get-Content $cfg -Raw -Encoding UTF8
        $j = $raw | ConvertFrom-Json
        if (-not $j.graphics) { $j | Add-Member -NotePropertyName graphics -NotePropertyValue ([pscustomobject]@{}) -Force }
        $mode = $j.graphics.windowMode
        if ($mode -ne 'Windowed') {
            Copy-Item $cfg (Join-Path $logDir ('enshrouded_local_' + (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss') + '.json')) -Force
            $j.graphics | Add-Member -NotePropertyName windowMode -NotePropertyValue 'Windowed' -Force
            $j.graphics | Add-Member -NotePropertyName windowSize -NotePropertyValue ([pscustomobject]@{ x = $scr.Width; y = $scr.Height }) -Force
            $j.graphics | Add-Member -NotePropertyName windowPosition -NotePropertyValue ([pscustomobject]@{ x = 0; y = 0 }) -Force
            $out = $j | ConvertTo-Json -Depth 12
            [System.IO.File]::WriteAllText($cfg, $out, (New-Object System.Text.UTF8Encoding($false)))
            Log ('config patched: windowMode ' + $mode + ' -> Windowed ' + $scr.Width + 'x' + $scr.Height)
        } else {
            Log 'config already Windowed'
        }
    } catch { Log ('config patch error: ' + $_.Exception.Message) }
}

$exe = Find-GamePath
if ($exe) {
    try { [System.IO.File]::WriteAllText($pathFile, $exe, (New-Object System.Text.UTF8Encoding($false))) } catch {}
    Set-FsoFlag $exe
}

if ($Setup) {
    $p = Get-GameProc
    if ($p) {
        Log 'setup: game is running'
        Write-Host 'Enshrouded is running. Close it completely, then run this again.'
        exit 0
    }
    if (-not $exe) {
        Log 'setup: game path not found'
        Write-Host 'Game path not found. Start Enshrouded once (kit will remember the path), close it, then run again.'
        exit 1
    }
    Patch-Config $exe 0
    Log 'setup complete'
    Write-Host 'Done: Enshrouded will start in Windowed mode.'
    exit 0
}

# обычный режим: если игра закрыта и путь известен — сразу готовим конфиг
if ($exe -and -not (Get-GameProc)) { Patch-Config $exe 0 }

Log ('game-window-fix started for ' + $ProcessName)
$lastExe = $exe
$wasRunning = $false

while ($true) {
    $p = Get-GameProc
    if ($p) {
        if (-not $wasRunning) {
            $wasRunning = $true
            $exe = $p.Path
            if ($exe) {
                $lastExe = $exe
                try { [System.IO.File]::WriteAllText($pathFile, $exe, (New-Object System.Text.UTF8Encoding($false))) } catch {}
                Set-FsoFlag $exe
                Log 'NOTE: game was already running when kit started - FSO flag will apply only after game restart'
            }
        }
        Start-Sleep -Seconds 2
        continue
    }
    if ($wasRunning) {
        $wasRunning = $false
        if ($lastExe) { Patch-Config $lastExe 4 }
    }
    Start-Sleep -Seconds 4
}
