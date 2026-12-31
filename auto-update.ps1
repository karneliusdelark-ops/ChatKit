param(
    [switch]$Force
)

# auto-update.ps1 (ChatKit) — забирает обновления из GitHub и раскладывает их в Dist\ChatKit.
# Запускается планировщиком Windows каждые 10 минут. Не трогает settings.json, логи,
# backups, game-path.txt, tts/queue, tts/voice-assign.json и tts/voice-map.json.
$ErrorActionPreference = 'Stop'
$git = 'F:\Git\cmd\git.exe'
$source = 'F:\stream\Scripts'
$target = 'F:\stream\Dist\ChatKit'
$logDir = Join-Path $target 'logs'
$logFile = Join-Path $logDir 'auto-update.log'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
function Write-UpdateLog($m) {
    try { Add-Content -Path $logFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {}
}
function Run-Git {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$GitArgs)
    $out = & $git -C $source @GitArgs 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw ('git ' + ($GitArgs -join ' ') + ': ' + (($out | Out-String).Trim()))
    }
    return @($out)
}

$mutex = New-Object System.Threading.Mutex($false, 'Global\ChatKitAutoUpdate')
$haveMutex = $false
try {
    try { $haveMutex = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $haveMutex = $true }
    if (-not $haveMutex) { return }

    if (-not (Test-Path (Join-Path $source '.git'))) { throw ('Git repo not found: ' + $source) }
    if (-not (Test-Path $target)) { throw ('ChatKit runtime not found: ' + $target) }

    Run-Git fetch --prune origin | Out-Null
    $local = [string](@(Run-Git rev-parse HEAD)[0])
    $remote = [string](@(Run-Git rev-parse origin/main)[0])
    if ($local -eq $remote -and -not $Force) {
        Write-UpdateLog ('up to date: ' + $local)
        return
    }

    if ($local -ne $remote) {
        $dirty = @(Run-Git status --porcelain --untracked-files=no)
        if ($dirty.Count -gt 0) {
            Write-UpdateLog 'local changes in source repo; update skipped'
            return
        }
        Run-Git pull --ff-only origin main | Out-Null
        Write-UpdateLog ('pulled: ' + $local + ' -> ' + $remote)
    } else {
        Write-UpdateLog ('force deploy: ' + $local)
    }

    $tracked = @(Run-Git -c core.quotepath=false ls-files)
    $changed = @()
    foreach ($rel in $tracked) {
        if ($rel -eq '.gitignore') { continue }
        $src = Join-Path $source $rel
        $dst = Join-Path $target $rel
        # Пользовательскую карту голосов не затираем обновлением.
        if ($rel -eq 'tts/voice-map.json' -and (Test-Path -LiteralPath $dst)) { continue }
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $dir = Split-Path -Parent $dst
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
        try { Unblock-File -LiteralPath $dst } catch {}
        $changed += $rel
    }
    Write-UpdateLog ('deployed files: ' + $changed.Count)

    $running = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -match 'F:\\stream\\Dist\\ChatKit\\(chat-overlay|chat-tts|game-borderless|game-window-fix)\.ps1' })
    if ($running.Count -gt 0) {
        $launcher = Join-Path $target 'launch-all.ps1'
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        & $ps -NoProfile -ExecutionPolicy Bypass -File $launcher *>> $logFile
        Write-UpdateLog 'services restarted'
    } else {
        Write-UpdateLog 'services not running; update staged'
    }
} catch {
    Write-UpdateLog ('ERROR: ' + $_.Exception.Message)
} finally {
    if ($haveMutex) { try { $mutex.ReleaseMutex() } catch {} }
    try { $mutex.Dispose() } catch {}
}
