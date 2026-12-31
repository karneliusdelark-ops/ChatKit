param(
    [switch]$Stop
)

# launch-all.ps1 (ChatKit) — запускает чат, озвучку и режим без рамки одной командой.
# При запуске всегда перезапускает старые процессы кита (чтобы обновления применялись).
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'launcher.log'
function Log($m) { try { Add-Content -Path $logFile -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

function Show-Message($text, $icon) {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        [void][System.Windows.Forms.MessageBox]::Show($text, 'ChatKit', 'OK', $icon)
    } catch {}
}

# файлы из интернет-архива помечаются «из недоверенной зоны» — снимаем пометку, чтобы всё запускалось
try {
    Get-ChildItem -LiteralPath $kitRoot -Recurse -File -Force | ForEach-Object { try { Unblock-File -LiteralPath $_.FullName } catch {} }
    Log 'unblock done'
} catch {}

$settingsPath = Join-Path $root 'settings.json'
if (-not (Test-Path $settingsPath)) {
    Log 'settings.json not found'
    Show-Message ('Не найден файл настроек:' + "`n" + $settingsPath + "`n`nСкачайте архив ChatKit заново или создайте настройки через «Настройки ChatKit.bat».") 'Error'
    exit 1
}

# Проверка обновлений на GitHub по версии — только при запуске кита (не по таймеру).
# Нет сети или GitHub недоступен — не мешаем запуску (внутри auto-update таймаут 8 с).
try {
    $updScript = Join-Path $root 'auto-update.ps1'
    if (Test-Path -LiteralPath $updScript) {
        $psExe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Log 'checking updates on github...'
        & $psExe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File $updScript 2>&1 | Out-Null
    }
} catch { Log ('update check error: ' + $_.Exception.Message) }

$scripts = @('chat-overlay.ps1', 'chat-tts.ps1', 'game-borderless.ps1', 'game-window-fix.ps1')

function Stop-Kit {
    $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue
    foreach ($p in $procs) {
        if (-not $p.CommandLine) { continue }
        if ($p.ProcessId -eq $PID) { continue }
        foreach ($name in $scripts) {
            if ($p.CommandLine.IndexOf($name, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) {
                Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
                Log ('stopped old ' + $name + ' pid=' + $p.ProcessId)
                break
            }
        }
    }
}

Stop-Kit
if ($Stop) { Log 'all stopped'; exit 0 }

Start-Sleep -Milliseconds 800
$failed = @()
foreach ($name in $scripts) {
    $path = Join-Path $root $name
    if (-not (Test-Path -LiteralPath $path)) { Log ('missing: ' + $path); $failed += $name; continue }
    $argLine = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $path + '"'
    $proc = Start-Process -FilePath 'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe' -ArgumentList $argLine -WindowStyle Hidden -PassThru
    Start-Sleep -Milliseconds 700
    if ($proc -and -not $proc.HasExited) { Log ('started ' + $name + ' pid=' + $proc.Id) }
    else {
        $code = ''
        try { $code = [string]$proc.ExitCode } catch {}
        Log ('FAILED to start ' + $name + ' (exit=' + $code + ')')
        $failed += $name
    }
}

if ($failed.Count -gt 0) {
    $txt = 'Не запустились: ' + ($failed -join ', ') + "`n`n" +
           'Что проверить:' + "`n" +
           '1) Папка ChatKit лежит в доступном для записи месте (Рабочий стол, Документы), а не в Program Files.' + "`n" +
           '2) Файлы не заблокированы Windows: свойства файлов → «Разблокировать».' + "`n" +
           '3) Запустите «config\Диагностика.bat» — отчёт появится на рабочем столе (ChatKit-diagnostics.txt).'
    Show-Message $txt 'Warning'
} else {
    Log 'all started'
}
