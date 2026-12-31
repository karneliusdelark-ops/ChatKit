param(
    [switch]$Force,
    [string]$SourceRepo = 'F:\stream\Scripts',
    [string]$TargetDir = 'F:\stream\Dist\ChatKit',
    [string]$VersionUrl = 'https://raw.githubusercontent.com/karneliusdelark-ops/ChatKit/main/version.txt'
)

# auto-update.ps1 (ChatKit) — проверка обновлений на GitHub по версии.
# Запускается только при запуске кита (launch-all.ps1); по таймеру не работает.
# Версия хранится в version.txt (SemVer: MAJOR.MINOR.PATCH). Если версия на GitHub
# новее локальной — делает git pull в SourceRepo и раскладывает файлы в TargetDir.
# settings.json, логи, backups, game-path.txt, tts/queue, tts/voice-assign.json
# и существующий tts/voice-map.json не перезаписываются.
$ErrorActionPreference = 'Stop'
$git = 'F:\Git\cmd\git.exe'
$logDir = Join-Path $TargetDir 'logs'
$logFile = Join-Path $logDir 'auto-update.log'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
function Write-UpdateLog($m) {
    try { Add-Content -Path $logFile -Value ((Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {}
}

function Read-VersionText([string]$text) {
    if ($null -eq $text) { return '' }
    $v = ([string]$text).Trim().TrimStart([char]0xFEFF).Trim() -replace '^v', ''
    if ($v -match '^\d+\.\d+\.\d+$') { return $v }
    return ''
}

function Read-LocalVersion([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    $raw = [IO.File]::ReadAllText($path, [Text.Encoding]::UTF8)
    return (Read-VersionText $raw)
}

function ConvertTo-VersionParts([string]$v) {
    return @($v -split '\.' | ForEach-Object { [int]$_ })
}

function Compare-VersionStrings([string]$a, [string]$b) {
    # -1: a < b, 0: равны, 1: a > b
    $pa = ConvertTo-VersionParts $a
    $pb = ConvertTo-VersionParts $b
    for ($i = 0; $i -lt 3; $i++) {
        if ($pa[$i] -lt $pb[$i]) { return -1 }
        if ($pa[$i] -gt $pb[$i]) { return 1 }
    }
    return 0
}

$mutex = New-Object System.Threading.Mutex($false, 'Global\ChatKitAutoUpdate')
$haveMutex = $false
try {
    try { $haveMutex = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $haveMutex = $true }
    if (-not $haveMutex) { return }

    if (-not (Test-Path -LiteralPath $TargetDir)) { throw ('ChatKit runtime not found: ' + $TargetDir) }
    $localVersion = Read-LocalVersion (Join-Path $TargetDir 'version.txt')
    if (-not $localVersion) { $localVersion = '0.0.0' }

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $url = $VersionUrl + '?t=' + [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $remoteVersion = ''
    try {
        $resp = Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 8
        $content = $resp.Content
        if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
        $remoteVersion = Read-VersionText ([string]$content)
    } catch {
        Write-UpdateLog ('update check failed (offline?): ' + $_.Exception.Message)
        return
    }
    if (-not $remoteVersion) {
        Write-UpdateLog 'update check failed: invalid remote version'
        return
    }

    if (-not $Force) {
        $cmp = Compare-VersionStrings $localVersion $remoteVersion
        if ($cmp -ge 0) {
            Write-UpdateLog ('up to date: local=' + $localVersion + ' github=' + $remoteVersion)
            return
        }
        Write-UpdateLog ('new version on github: local=' + $localVersion + ' -> ' + $remoteVersion)
    } else {
        Write-UpdateLog ('force check: local=' + $localVersion + ' github=' + $remoteVersion)
    }

    if (-not (Test-Path (Join-Path $SourceRepo '.git'))) { throw ('Git repo not found: ' + $SourceRepo) }
    if (-not (Test-Path -LiteralPath $git)) { throw ('git not found: ' + $git) }

    function Run-Git {
        param([Parameter(ValueFromRemainingArguments = $true)][string[]]$GitArgs)
        # git пишет прогресс/инфо в stderr; при ErrorActionPreference=Stop это давало ложное исключение
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $out = & $git -C $SourceRepo @GitArgs 2>&1
            $gitCode = $LASTEXITCODE
        } finally {
            $ErrorActionPreference = $prevEap
        }
        if ($gitCode -ne 0) {
            throw ('git ' + ($GitArgs -join ' ') + ': ' + (($out | Out-String).Trim()))
        }
        return @($out)
    }

    Run-Git fetch --prune origin | Out-Null
    $localHead = [string](@(Run-Git rev-parse HEAD)[0])
    $remoteHead = [string](@(Run-Git rev-parse origin/main)[0])
    if ($localHead -ne $remoteHead) {
        $dirty = @(Run-Git status --porcelain --untracked-files=no)
        if ($dirty.Count -gt 0) {
            Write-UpdateLog 'local changes in source repo; update skipped'
            return
        }
        Run-Git pull --ff-only origin main | Out-Null
        Write-UpdateLog ('pulled: ' + $localHead + ' -> ' + $remoteHead)
    } else {
        Write-UpdateLog ('source repo already at origin/main (' + $localHead + ')')
    }

    $tracked = @(Run-Git -c core.quotepath=false ls-files)
    $changed = @()
    foreach ($rel in $tracked) {
        if ($rel -eq '.gitignore') { continue }
        $src = Join-Path $SourceRepo $rel
        $dst = Join-Path $TargetDir $rel
        # Пользовательскую карту голосов не затираем обновлением.
        if ($rel -eq 'tts/voice-map.json' -and (Test-Path -LiteralPath $dst)) { continue }
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $dir = Split-Path -Parent $dst
        if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath $src -Destination $dst -Force
        try { Unblock-File -LiteralPath $dst } catch {}
        $changed += $rel
    }
    $newVersion = Read-LocalVersion (Join-Path $TargetDir 'version.txt')
    Write-UpdateLog ('deployed files: ' + $changed.Count + '; version now: ' + $newVersion + '; restart kit via launch-all')
} catch {
    Write-UpdateLog ('ERROR: ' + $_.Exception.Message)
} finally {
    if ($haveMutex) { try { $mutex.ReleaseMutex() } catch {} }
    try { $mutex.Dispose() } catch {}
}
