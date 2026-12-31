param(
    [string]$ProcessName = ''
)

# game-borderless.ps1 (ChatKit) — растягивает окно игры на весь экран без рамки.
# Если игра запущена в эксклюзивном полноэкранном режиме (WS_POPUP), сам нажимает Alt+Enter,
# чтобы перевести её в оконный режим — иначе прозрачный оверлей не виден поверх игры.
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'game-borderless.log'
function Log($m) { try { Add-Content -Path $logFile -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

Add-Type -AssemblyName System.Windows.Forms
$settings = [IO.File]::ReadAllText((Join-Path $root 'settings.json'), [Text.Encoding]::UTF8)
if ($settings.Length -gt 0 -and $settings[0] -eq [char]0xFEFF) { $settings = $settings.Substring(1) }
$settings = $settings | ConvertFrom-Json
if (-not $ProcessName) { $ProcessName = [string]$settings.gameProcess }
if (-not $ProcessName) { $ProcessName = 'enshrouded' }

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class KitBorderless {
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@
[void][KitBorderless]::SetThreadDpiAwarenessContext([IntPtr]::new(-4))

$GWL_STYLE = -16
$WS_CAPTION = 0x00C00000
$WS_THICKFRAME = 0x00040000
$WS_SYSMENU = 0x00080000
$WS_MINIMIZEBOX = 0x00020000
$WS_MAXIMIZEBOX = 0x00010000
$WS_POPUP = 0x80000000
$SWP_FRAMECHANGED = 0x0020
$SWP_SHOWWINDOW = 0x0040
$SWP_NOACTIVATE = 0x0010

$scr = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$ScreenW = $scr.Width
$ScreenH = $scr.Height

function Send-AltEnter {
    [KitBorderless]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [KitBorderless]::keybd_event(0x0D, 0, 0, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [KitBorderless]::keybd_event(0x0D, 0, 2, [UIntPtr]::Zero)
    Start-Sleep -Milliseconds 80
    [KitBorderless]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
}

Log ('borderless watcher for ' + $ProcessName + ' target ' + $ScreenW + 'x' + $ScreenH)
$last = ''
$toggled = $false
while ($true) {
    $p = Get-Process -Name $ProcessName -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $p) { $toggled = $false; $last = ''; Start-Sleep -Seconds 2; continue }
    $wh = $p.MainWindowHandle
    if (-not $wh -or $wh -eq [IntPtr]::Zero) { Start-Sleep -Seconds 1; continue }

    $style = [KitBorderless]::GetWindowLong($wh, $GWL_STYLE)
    $r = New-Object KitBorderless+RECT
    [void][KitBorderless]::GetWindowRect($wh, [ref]$r)
    $cw = $r.Right - $r.Left
    $ch = $r.Bottom - $r.Top

    # эксклюзивный полный экран (WS_POPUP) — переключаем игру в окно сами
    $isPopup = ($style -band $WS_POPUP) -ne 0
    if ($isPopup -and (-not $toggled) -and ($cw -ge ($ScreenW - 20)) -and ($ch -ge ($ScreenH - 20))) {
        [void][KitBorderless]::SetForegroundWindow($wh)
        Start-Sleep -Milliseconds 300
        Send-AltEnter
        $toggled = $true
        Log 'exclusive fullscreen detected -> sent Alt+Enter (switching to windowed)'
        Start-Sleep -Seconds 2
        continue
    }

    $hasFrame = (($style -band $WS_CAPTION) -ne 0) -or (($style -band $WS_THICKFRAME) -ne 0)
    $wrongRect = ($r.Left -ne 0) -or ($r.Top -ne 0) -or ($cw -ne $ScreenW) -or ($ch -ne $ScreenH)

    if ($hasFrame -or $wrongRect) {
        if ($hasFrame) {
            $newStyle = $style -band (-bnot ($WS_CAPTION -bor $WS_THICKFRAME -bor $WS_SYSMENU -bor $WS_MINIMIZEBOX -bor $WS_MAXIMIZEBOX))
            [void][KitBorderless]::SetWindowLong($wh, $GWL_STYLE, $newStyle)
        }
        [void][KitBorderless]::SetWindowPos($wh, [IntPtr]::Zero, 0, 0, $ScreenW, $ScreenH, $SWP_FRAMECHANGED -bor $SWP_SHOWWINDOW -bor $SWP_NOACTIVATE)
        $state = 'borderless ' + $ScreenW + 'x' + $ScreenH + ($(if ($toggled) { ' (after Alt+Enter)' } else { '' }))
        if ($state -ne $last) { $last = $state; Log $state }
    }
    Start-Sleep -Milliseconds 1500
}
