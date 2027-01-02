$ErrorActionPreference = 'Continue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$lines = New-Object System.Collections.Generic.List[string]
function Add-Line([string]$s) { $lines.Add($s) }

Add-Line '=== ChatKit diagnostics ==='
Add-Line ('time: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
Add-Line ('computer: ' + $env:COMPUTERNAME + ' / user: ' + $env:USERNAME)
Add-Line ('powershell: ' + $PSVersionTable.PSVersion.ToString())
$kitVersion = ''
try {
    $verFile = Join-Path $root 'version.txt'
    if (Test-Path -LiteralPath $verFile) { $kitVersion = ([IO.File]::ReadAllText($verFile, [Text.Encoding]::UTF8)).Trim() -replace '^v', '' }
} catch {}
Add-Line ('chatkit version: ' + $(if ($kitVersion) { $kitVersion } else { 'unknown' }))
Add-Line ''

Add-Line '--- scripts running ---'
$patterns = @('chat-overlay.ps1', 'chat-tts.ps1', 'game-borderless.ps1', 'game-window-fix.ps1')
foreach ($name in $patterns) {
    $found = $false
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.CommandLine -and $_.CommandLine.IndexOf($name, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $found = $true }
    }
    Add-Line ($name + ': ' + $(if ($found) { 'RUNNING' } else { 'NOT RUNNING' }))
}
Add-Line ''

Add-Line '--- overlay window ---'
$ovProc = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine.IndexOf('chat-overlay.ps1', [System.StringComparison]::OrdinalIgnoreCase) -ge 0 } | Select-Object -First 1
if ($ovProc) {
    Add-Type @"
using System; using System.Text; using System.Runtime.InteropServices;
public class DiagOverlay {
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  public delegate bool EnumProc(IntPtr h, IntPtr p);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
    $ovPid = [uint32]$ovProc.ProcessId
    $script:foundWin = 0
    $script:ovHwnd = [IntPtr]::Zero
    $cb = [DiagOverlay+EnumProc]{
        param($h, $p)
        $wp = [uint32]0; [void][DiagOverlay]::GetWindowThreadProcessId($h, [ref]$wp)
        if ($wp -eq $ovPid -and [DiagOverlay]::IsWindowVisible($h)) {
            $r = New-Object DiagOverlay+RECT; [void][DiagOverlay]::GetWindowRect($h, [ref]$r)
            $ex = [DiagOverlay]::GetWindowLong($h, -20)
            $script:ovHwnd = $h
            Add-Line ('overlay pid=' + $ovPid + ' rect=' + $r.Left + ',' + $r.Top + ' ' + ($r.Right - $r.Left) + 'x' + ($r.Bottom - $r.Top) + ' layered=' + (($ex -band 0x80000) -ne 0) + ' transparent=' + (($ex -band 0x20) -ne 0) + ' topmost=' + (($ex -band 0x8) -ne 0))
            $script:foundWin++
        }
        return $true
    }
    [void][DiagOverlay]::EnumWindows($cb, [IntPtr]::Zero)
    if ($script:foundWin -eq 0) { Add-Line ('overlay pid=' + $ovPid + ' window: NOT FOUND') }
    if ($script:ovHwnd -and $script:ovHwnd -ne [IntPtr]::Zero) {
        try {
            Add-Type -AssemblyName System.Drawing
            Add-Type @"
using System; using System.Runtime.InteropServices;
public class DiagShot {
  [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint f);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
            $rr = New-Object DiagShot+RECT; [void][DiagShot]::GetWindowRect($script:ovHwnd, [ref]$rr)
            $bw = $rr.Right - $rr.Left; $bh = $rr.Bottom - $rr.Top
            if ($bw -gt 0 -and $bh -gt 0) {
                $bmp = New-Object System.Drawing.Bitmap $bw, $bh
                $g = [System.Drawing.Graphics]::FromImage($bmp); $hdc = $g.GetHdc()
                [void][DiagShot]::PrintWindow($script:ovHwnd, $hdc, 2)
                $g.ReleaseHdc($hdc); $g.Dispose()
                $shotPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ChatKit-overlay.png'
                $bmp.Save($shotPath, [System.Drawing.Imaging.ImageFormat]::Png)
                $nonEmpty = 0
                for ($y = 0; $y -lt $bh; $y += 6) { for ($x = 0; $x -lt $bw; $x += 6) { $c = $bmp.GetPixel($x, $y); if (($c.R + $c.G + $c.B) -gt 30) { $nonEmpty++ } } }
                $bmp.Dispose()
                Add-Line ('overlay bitmap saved: ' + $shotPath + ' size=' + $bw + 'x' + $bh + ' nonEmptyPixels=' + $nonEmpty)
            }
        } catch { Add-Line ('overlay bitmap error: ' + $_.Exception.Message) }
    }
} else { Add-Line 'overlay process: NOT RUNNING' }
Add-Line ''

Add-Line '--- game window ---'
Add-Type -AssemblyName System.Windows.Forms
$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
Add-Line ('screen: ' + $scr.Width + 'x' + $scr.Height)
$g = Get-Process enshrouded -ErrorAction SilentlyContinue | Select-Object -First 1
if ($g) {
    Add-Type @"
using System; using System.Runtime.InteropServices;
public class DiagGame {
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
    $wh = $g.MainWindowHandle
    $st = [DiagGame]::GetWindowLong($wh, -16)
    $ex = [DiagGame]::GetWindowLong($wh, -20)
    $r = New-Object DiagGame+RECT; [void][DiagGame]::GetWindowRect($wh, [ref]$r)
    Add-Line ('enshrouded pid=' + $g.Id + ' path=' + $g.Path)
    Add-Line ('style=0x' + $st.ToString('X8') + ' caption=' + (($st -band 0x00C00000) -ne 0))
    Add-Line ('exstyle=0x' + $ex.ToString('X8') + ' topmost=' + (($ex -band 0x8) -ne 0))
    Add-Line ('rect=' + $r.Left + ',' + $r.Top + ' ' + ($r.Right - $r.Left) + 'x' + ($r.Bottom - $r.Top))
} else { Add-Line 'enshrouded: NOT RUNNING' }
Add-Line ''

Add-Line '--- game setup ---'
$gp = Join-Path $root 'game-path.txt'
if (Test-Path $gp) {
    $exe = (Get-Content $gp -Raw).Trim()
    Add-Line ('game path: ' + $exe)
    $flag = (Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers' -Name $exe -ErrorAction SilentlyContinue).$exe
    Add-Line ('FSO flag: ' + $(if ($flag) { $flag } else { 'NOT SET' }))
    $cfg = Join-Path (Split-Path $exe -Parent) 'enshrouded_local.json'
    if (Test-Path $cfg) {
        try { $j = Get-Content $cfg -Raw | ConvertFrom-Json; Add-Line ('config windowMode: ' + $j.graphics.windowMode) } catch { Add-Line 'config read error' }
    } else { Add-Line 'config not found next to exe' }
} else { Add-Line 'game-path.txt: NOT FOUND' }
Add-Line ''

Add-Line '--- logs ---'
foreach ($f in @('chat-overlay.log', 'chat-tts.log', 'game-borderless.log', 'game-window-fix.log', 'launcher.log')) {
    $fp = Join-Path $logDir $f
    Add-Line ('[' + $f + ']')
    if (Test-Path $fp) { Get-Content $fp -Tail 15 | ForEach-Object { Add-Line $_ } } else { Add-Line '(no file)' }
    Add-Line ''
}

Add-Line '--- TTS health ---'
try {
    $wc = New-Object System.Net.WebClient
$stg = [IO.File]::ReadAllText((Join-Path $root 'settings.json'), [Text.Encoding]::UTF8)
if ($stg.Length -gt 0 -and $stg[0] -eq [char]0xFEFF) { $stg = $stg.Substring(1) }
$stg = $stg | ConvertFrom-Json
$hp = [string]$stg.ttsHealthUrl
if (-not $hp) { $hp = (New-Object System.Uri((New-Object System.Uri([string]$stg.ttsUrl)), '/tts/health')).AbsoluteUri }
$s = $wc.DownloadString($hp)
    Add-Line ('OK: ' + $s)
} catch { Add-Line ('ERROR: ' + $_.Exception.Message) }
Add-Line ''

Add-Line '--- chat source ---'
try {
    $wc2 = New-Object System.Net.WebClient
    $widget = ''
    if ($stg.PSObject.Properties['chatWidgetUrl'] -and $stg.chatWidgetUrl) { $widget = ([string]$stg.chatWidgetUrl).Trim() }
    if ($widget) {
        if ($widget -notmatch '^https?://') { $widget = 'http://' + $widget }
        if ($widget -notmatch '/data(\?|$)') { $widget = $widget.TrimEnd('/') + '/data' }
        $bytes = $wc2.DownloadData($widget)
        $j = [System.Text.Encoding]::UTF8.GetString($bytes)
        $kj = $j | ConvertFrom-Json
        Add-Line ('widget: ' + $widget)
        Add-Line ('OK, length=' + $j.Length + ', kind=' + [string]$kj.kind + ', chat messages=' + @($kj.chat).Count)
    } else {
        try { $wc2.Headers.Add('Origin', 'https://widgets.live.vkvideo.ru') } catch {}
        $wc2.Headers.Add('Referer', 'https://widgets.live.vkvideo.ru/')
        $cap = [string]$stg.chatApi
        if (-not $cap) { $cap = 'https://api.live.vkvideo.ru/v8/channel/kriss-i-fafnir/slot/default/chat/messages?limit=3&order=desc' }
        $bytes = $wc2.DownloadData($cap)
        $j = [System.Text.Encoding]::UTF8.GetString($bytes)
        Add-Line ('OK, length=' + $j.Length)
        Add-Line $j.Substring(0, [Math]::Min(400, $j.Length))
    }
} catch { Add-Line ('ERROR: ' + $_.Exception.Message) }

try {
    Add-Type -AssemblyName System.Drawing
    $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object System.Drawing.Bitmap $b.Width, $b.Height
    $gr = [System.Drawing.Graphics]::FromImage($bmp)
    $gr.CopyFromScreen($b.Location, [System.Drawing.Point]::Empty, $b.Size)
    $gr.Dispose()
    $screenPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ChatKit-screen.png'
    $bmp.Save($screenPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    Add-Line ('desktop screenshot: ' + $screenPath)
} catch { Add-Line ('desktop screenshot error: ' + $_.Exception.Message) }
$text = $lines -join "`r`n"
$outKit = Join-Path $logDir 'diagnostics.txt'
$outDesk = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ChatKit-diagnostics.txt'
try { [System.IO.File]::WriteAllText($outKit, $text, (New-Object System.Text.UTF8Encoding($true))) } catch {}
try { [System.IO.File]::WriteAllText($outDesk, $text, (New-Object System.Text.UTF8Encoding($true))) } catch {}
try { Start-Process notepad.exe $outDesk } catch {}
Write-Host ('Diagnostics saved: ' + $outDesk)
