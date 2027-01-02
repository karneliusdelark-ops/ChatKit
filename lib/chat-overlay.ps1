param(
    [int]$WindowSec = 0,
    [switch]$Test,
    [switch]$Close
)

# chat-overlay.ps1 (ChatKit) — чат VK поверх игры, последние N секунд, без прокрутки.
$ErrorActionPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'chat-overlay.log'
function Log($m) { try { Add-Content -Path $logFile -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

$settings = [IO.File]::ReadAllText((Join-Path $root 'settings.json'), [Text.Encoding]::UTF8)
if ($settings.Length -gt 0 -and $settings[0] -eq [char]0xFEFF) { $settings = $settings.Substring(1) }
$settings = $settings | ConvertFrom-Json
$W = [int]$settings.overlayWidth
$H = [int]$settings.overlayHeight
$API = [string]$settings.chatApi
# Источник чата — виджет общего чата (multichat: VK, Twitch и т.д.), если задан chatWidgetUrl.
# Ссылка вида http://stream.georoot.su/w/<token>; данные берутся с <ссылка>/data.
$WidgetUrl = ''
if ($settings.PSObject.Properties['chatWidgetUrl'] -and $settings.chatWidgetUrl) {
    $WidgetUrl = ([string]$settings.chatWidgetUrl).Trim()
    if ($WidgetUrl -and ($WidgetUrl -notmatch '^https?://')) { $WidgetUrl = 'http://' + $WidgetUrl }
    if ($WidgetUrl -and ($WidgetUrl -notmatch '/data(\?|$)')) { $WidgetUrl = $WidgetUrl.TrimEnd('/') + '/data' }
}
$UseWidget = [bool]$WidgetUrl

$GameNames = @([string]$settings.gameProcess)
if ($settings.gameProcessList) { $GameNames = @($settings.gameProcessList) }
$GameNames = @($GameNames | Where-Object { $_ })
$script:GameNamesLower = @{}
foreach ($n in $GameNames) { $k = ([string]$n).Trim().ToLower() -replace '\.exe$', ''; if ($k) { $script:GameNamesLower[$k] = 1 } }

$OverlayAnchor = 'game'
if ($settings.overlayAnchor -eq 'screen') { $OverlayAnchor = 'screen' }
$OverlayMarginX = 14
$OverlayMarginY = 10
if ($settings.PSObject.Properties['overlayMarginX'] -and $null -ne $settings.overlayMarginX) { $OverlayMarginX = [int]$settings.overlayMarginX }
if ($settings.PSObject.Properties['overlayMarginY'] -and $null -ne $settings.overlayMarginY) { $OverlayMarginY = [int]$settings.overlayMarginY }

$ShowClock = $true
if ($settings.overlayClock -eq $false) { $ShowClock = $false }
$PollMs = 700
if ($settings.overlayPollMs -gt 0) { $PollMs = [int]$settings.overlayPollMs }
$OpName = 'player'
if ($settings.overlayOperatorNick) { $OpName = ([string]$settings.overlayOperatorNick).ToLower() }

# стримеры и администраторы задаются списками через запятую; ник сравниваем без регистра
$script:Streamers = @{}
$script:Admins = @{}
if ($settings.overlayStreamers) {
    foreach ($n in @($settings.overlayStreamers)) {
        $k = ([string]$n).Trim().ToLower()
        if ($k) { $script:Streamers[$k] = 1 }
    }
} elseif ($OpName) {
    $script:Streamers[$OpName] = 1
}
if ($settings.overlayAdmins) {
    foreach ($n in @($settings.overlayAdmins)) {
        $k = ([string]$n).Trim().ToLower()
        if ($k) { $script:Admins[$k] = 1 }
    }
}
Log ('roles: streamers=' + (@($script:Streamers.Keys) -join '|') + ' admins=' + (@($script:Admins.Keys) -join '|'))

$script:afterId = $null
$script:afterMiss = 0
$script:known = @{}
$script:shown = @()
$script:gameRect = $null
$script:tick = 0
$script:lastSig = '#init'
$script:drift = 0
$script:hwnd = [IntPtr]::Zero

if ($Close) {
    Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match 'chat-overlay\.ps1' } |
        ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
    Log 'overlay closed'
    exit 0
}

if ($Test) {
    $WindowSec = 0
} else {
    if ($WindowSec -le 0) { $WindowSec = [int]$settings.overlayWindowSec }
    if ($WindowSec -lt 0) { $WindowSec = 0 }
    $mutex = New-Object System.Threading.Mutex($false, 'ChatKitOverlayMutex')
    if (-not $mutex.WaitOne(0)) { exit }
}
$script:keepMode = ($WindowSec -le 0)

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class KitWin {
    public delegate bool EnumProc(IntPtr h, IntPtr p);
    [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr p);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
    [DllImport("user32.dll")] public static extern int SetWindowLong(IntPtr h, int i, int v);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr a, int x, int y, int cx, int cy, uint f);
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
}
"@

$WS_EX_LAYERED = 0x00080000
$WS_EX_TRANSPARENT = 0x00000020
$WS_EX_TOOLWINDOW = 0x00000080
$WS_EX_NOACTIVATE = 0x08000000
$HWND_TOPMOST = [IntPtr]::new(-1)
$SWP_NOACTIVATE = 0x0010
$SWP_NOMOVE = 0x0002
$SWP_NOSIZE = 0x0001

$COLORS = @(
    '#ffffff', '#ff8a80', '#ffd180', '#ffff8d', '#ccff90',
    '#a7ffeb', '#80d8ff', '#82b1ff', '#b388ff', '#f8bbd0',
    '#ff9e80', '#e0e0e0', '#c5e1a5', '#90caf9', '#ce93d8', '#ffcc80'
)

# ---------- окно ----------
$win = New-Object System.Windows.Window
$win.WindowStyle = 'None'
$win.AllowsTransparency = $true
$win.Background = [System.Windows.Media.Brushes]::Transparent
$win.Topmost = $true
$win.ShowInTaskbar = $false
$win.ResizeMode = 'NoResize'
$win.Width = $W
$win.Height = $H
if ($Test) {
    $wa0 = [System.Windows.SystemParameters]::WorkArea
    $win.Left = $wa0.Right - $W - 24
    $win.Top = $wa0.Bottom - $H - 24
} else {
    $win.Left = -6000
    $win.Top = -6000
}

$border = New-Object System.Windows.Controls.Border
$border.CornerRadius = New-Object System.Windows.CornerRadius 14
$border.Background = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(190, 4, 6, 10))
$border.BorderBrush = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(40, 255, 255, 255))
$border.BorderThickness = New-Object System.Windows.Thickness 1
$border.Padding = New-Object System.Windows.Thickness 16, 12, 16, 12
$border.VerticalAlignment = 'Bottom'
$border.HorizontalAlignment = 'Stretch'
$border.Visibility = 'Collapsed'

$grid = New-Object System.Windows.Controls.Grid
$panel = New-Object System.Windows.Controls.StackPanel
$panel.VerticalAlignment = 'Bottom'

$clock = New-Object System.Windows.Controls.TextBlock
$clock.FontFamily = New-Object System.Windows.Media.FontFamily 'Segoe UI'
$clock.FontSize = 14
$clock.HorizontalAlignment = 'Right'
$clock.Margin = New-Object System.Windows.Thickness 0, 0, 16, 6
$clock.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(220, 255, 255, 255))
$clock.Effect = New-Object System.Windows.Media.Effects.DropShadowEffect
$clock.Text = (Get-Date).ToString('HH:mm:ss')
$clock.Visibility = 'Collapsed'

$stack = New-Object System.Windows.Controls.StackPanel
$stack.VerticalAlignment = 'Bottom'
[void]$stack.Children.Add($panel)
[void]$stack.Children.Add($clock)

# панель: строка 0 — крестик тестового окна, строка 1 — сообщения и часы
[void]$grid.RowDefinitions.Add((New-Object System.Windows.Controls.RowDefinition))
$rd = New-Object System.Windows.Controls.RowDefinition
$rd.Height = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
[void]$grid.RowDefinitions.Add($rd)
[System.Windows.Controls.Grid]::SetRow($stack, 1)
[void]$grid.Children.Add($stack)

$closeHolder = New-Object System.Windows.Controls.StackPanel
$closeHolder.Orientation = "Horizontal"
$closeHolder.HorizontalAlignment = "Right"
$closeHolder.VerticalAlignment = "Top"
$closeHolder.Margin = New-Object System.Windows.Thickness 0, 0, 0, 4

$closeBtn = New-Object System.Windows.Controls.Button
$closeBtn.Content = '×'
$closeBtn.FontSize = 22
$closeBtn.Width = 30
$closeBtn.Height = 30
$closeBtn.Padding = New-Object System.Windows.Thickness 0
$closeBtn.HorizontalAlignment = 'Right'
$closeBtn.VerticalAlignment = 'Top'
$closeBtn.Margin = New-Object System.Windows.Thickness 0, 6, 8, 0
$closeBtn.Background = [System.Windows.Media.Brushes]::Transparent
$closeBtn.Foreground = [System.Windows.Media.Brushes]::White
$closeBtn.BorderThickness = New-Object System.Windows.Thickness 0
$closeBtn.ToolTip = 'Закрыть тестовое окно'
$closeBtn.Cursor = [System.Windows.Input.Cursors]::Hand
$closeTemplateXaml = '<ControlTemplate TargetType="Button" xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation">' +
    '<Border x:Name="bd" CornerRadius="15" Background="#99000000" BorderBrush="#80FFFFFF" BorderThickness="1">' +
    '<ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>' +
    '<ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True">' +
    '<Setter TargetName="bd" Property="Background" Value="#E6303038"/>' +
    '<Setter TargetName="bd" Property="BorderBrush" Value="#FFFFFFFF"/>' +
    '</Trigger></ControlTemplate.Triggers></ControlTemplate>'
$closeBtn.Template = [System.Windows.Markup.XamlReader]::Parse($closeTemplateXaml)
$closeBtn.Visibility = $(if ($Test) { 'Visible' } else { 'Collapsed' })
$closeBtn.Add_Click({ $win.Close() })
[void]$closeHolder.Children.Add($closeBtn)
[System.Windows.Controls.Grid]::SetRow($closeHolder, 0)
[void]$grid.Children.Add($closeHolder)
$script:closeBtn = $closeBtn

$border.Child = $grid
$win.Content = $border

$script:panel = $panel
$script:border = $border
$script:clock = $clock
$script:window = $win

$shadow = New-Object System.Windows.Media.Effects.DropShadowEffect
$shadow.BlurRadius = 4; $shadow.ShadowDepth = 1; $shadow.Opacity = 0.95; $shadow.Color = [System.Windows.Media.Colors]::Black
$ff = New-Object System.Windows.Media.FontFamily 'Segoe UI'

# ---------- отрисовка ----------
function New-Row($m) {
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.FontFamily = $ff
    $tb.FontSize = 20
    $tb.TextWrapping = 'Wrap'
    $tb.Foreground = [System.Windows.Media.Brushes]::White
    $tb.Effect = $shadow
    $tb.Margin = New-Object System.Windows.Thickness 0, 1, 0, 1

    $dt = [DateTimeOffset]::FromUnixTimeSeconds([long]$m.ts).ToLocalTime()
    $t = New-Object System.Windows.Documents.Run ($dt.ToString('HH:mm') + '  ')
    $t.FontSize = 15
    $t.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(255, 154, 166, 180))
    [void]$tb.Inlines.Add($t)

    if ($m.badge) {
        $bd = New-Object System.Windows.Documents.Run ('[' + $m.badge + '] ')
        $bd.FontSize = 13
        $bd.FontWeight = 'Bold'
        $bd.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(255, 255, 149, 0))
        [void]$tb.Inlines.Add($bd)
    }

    if ($m.role) {
        $rl = New-Object System.Windows.Documents.Run ($m.role + ' ')
        $rl.FontSize = 12
        $rl.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(200, 158, 246, 180))
        [void]$tb.Inlines.Add($rl)
    }

    $n = New-Object System.Windows.Documents.Run ($m.author + ': ')
    $n.FontWeight = 'Bold'
    $c = $COLORS[[Math]::Abs([int]$m.color) % $COLORS.Length]
    $n.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($c))
    [void]$tb.Inlines.Add($n)

    if ($m.giftRest) {
        $gi = New-Object System.Windows.Documents.Run ('★ подарок: ' + $m.giftRest)
        $gi.FontWeight = 'Bold'
        $gi.Foreground = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(255, 255, 214, 102))
        [void]$tb.Inlines.Add($gi)
    } else {
        [void]$tb.Inlines.Add((New-Object System.Windows.Documents.Run $m.text))
    }
    return $tb
}

function Get-BadgeName($u, $badges) {
    if (-not $u -or -not $badges) { return '' }
    foreach ($bid in @($u.badgeIds)) {
        if (-not $bid) { continue }
        $bp = $badges.PSObject.Properties[[string]$bid]
        if ($bp -and $bp.Value -and $bp.Value.name) { return [string]$bp.Value.name }
    }
    return ''
}

function Split-Gift($text) {
    $s = [string]$text
    $mark = ' получает награду: '
    $i = $s.IndexOf($mark, [System.StringComparison]::OrdinalIgnoreCase)
    if ($i -le 0) { return $null }
    return @{ name = $s.Substring(0, $i).Trim(); rest = $s.Substring($i + $mark.Length).Trim() }
}

function Show-Rows {
    $script:panel.Children.Clear()
    $shown = @($script:shown)
    if ($shown.Count -gt 8) { $shown = $shown[($shown.Count - 8)..($shown.Count - 1)] }
    foreach ($m in $shown) { [void]$script:panel.Children.Add((New-Row $m)) }
    $hasMsgs = $shown.Count -gt 0
    if ($hasMsgs) { $script:border.Visibility = 'Visible' } else { $script:border.Visibility = 'Collapsed' }
    $clock.Visibility = $(if ($ShowClock -and $hasMsgs) { 'Visible' } else { 'Collapsed' })
    Log ('render ' + $shown.Count + ' msgs drift=' + $script:drift)
}

function Get-ChatJson($url) {
    $req = [System.Net.HttpWebRequest]::Create($url)
    try { $req.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) ChatKit' } catch {}
    try { $req.Headers.Add('Origin', 'https://widgets.live.vkvideo.ru') } catch {}
    $req.Referer = 'https://widgets.live.vkvideo.ru/'
    $req.Timeout = 8000
    $resp = $req.GetResponse()
    try {
        $dateStr = $resp.Headers['Date']
        if ($dateStr) {
            $serverUtc = ([DateTime]::Parse($dateStr)).ToUniversalTime()
            $script:drift = [int][Math]::Round(($serverUtc - [DateTime]::UtcNow).TotalSeconds)
        }
    } catch {}
    $ms = New-Object System.IO.MemoryStream
    $resp.GetResponseStream().CopyTo($ms)
    $bytes = $ms.ToArray()
    $resp.Close()
    return ([System.Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json)
}

function Get-WidgetMessageId($m) {
    $key = [string]$m.at + '|' + [string]$m.nick + '|' + [string]$m.text + '|' + [string]$m.platform
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try {
        $h = $md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($key))
        return 'w' + ([BitConverter]::ToString($h) -replace '-', '').Substring(0, 16)
    } finally { $md5.Dispose() }
}

function Fetch {
    try {
        $nowSrv = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + $script:drift
        $cutoff = $nowSrv - $WindowSec
        $fresh = @()

        if ($UseWidget) {
            $json = Get-ChatJson $WidgetUrl
            foreach ($m in @($json.chat)) {
                if (-not $m) { continue }
                $id = Get-WidgetMessageId $m
                if ($script:known.ContainsKey($id)) { continue }
                $script:known[$id] = $true
                $ts = [long]$m.at
                if ((-not $script:keepMode) -and ($ts -lt $cutoff)) { continue }
                $nick = [string]$m.nick
                if (-not $nick) { $nick = 'user' }
                $text = [string]$m.text
                $giftRest = ''
                $g = Split-Gift $text
                if ($g) { $nick = $g.name; $giftRest = $g.rest; $text = '' }
                $role = ''
                $badge = ''
                if ($m.mod -eq $true) { $badge = 'модератор' }
                $nickKey = $nick.ToLower()
                if ($script:Admins.ContainsKey($nickKey)) { $badge = 'Администратор' }
                elseif ($script:Streamers.ContainsKey($nickKey)) { $badge = 'стример' }
                $fresh = $fresh + [pscustomobject]@{
                    id = $id
                    ts = $ts
                    author = $nick
                    color = 0
                    text = $text
                    badge = $badge
                    role = $role
                    giftRest = $giftRest
                }
            }
        } else {
            $json = $null
            if ($script:afterId) {
                try { $json = Get-ChatJson ($API + '&after=' + $script:afterId) } catch { $json = $null }
                if (-not $json -or -not $json.data -or -not $json.data.chatMessages) {
                    $script:afterMiss++
                    if ($script:afterMiss -ge 3) { $script:afterId = $null; $script:afterMiss = 0 }
                    $json = Get-ChatJson $API
                }
            } else {
                $json = Get-ChatJson $API
            }

            $users = @{}
            if ($json.refs -and $json.refs.users) { foreach ($p in $json.refs.users.PSObject.Properties) { $users[$p.Name] = $p.Value } }
            $badges = $null
            if ($json.refs -and $json.refs.badges) { $badges = $json.refs.badges }

            $newMsgs = New-Object System.Collections.ArrayList
            foreach ($m in @($json.data.chatMessages)) {
                $id = [string]$m.id
                if ($script:known.ContainsKey($id)) { continue }
                $script:known[$id] = $true
                [void]$newMsgs.Add($m)
                if ((-not $script:keepMode) -and ([long]$m.createdAt -lt $cutoff)) { continue }

                $u = $users[$m.authorId]
                $nick = if ($u -and $u.nick) { [string]$u.nick } else { 'user' + $m.authorId }
                $text = [string]$m.text
                $giftRest = ''
                $g = Split-Gift $text
                if ($g) { $nick = $g.name; $giftRest = $g.rest; $text = '' }
                $role = ''
                if ($m.flags -and $m.flags.isFirstMessage -eq $true) { $role = 'новичок' }
                $badge = Get-BadgeName $u $badges
                $nickKey = $nick.ToLower()
                if ($script:Admins.ContainsKey($nickKey)) { $badge = 'Администратор' }
                elseif ($script:Streamers.ContainsKey($nickKey)) { $badge = 'стример' }

                $fresh = $fresh + [pscustomobject]@{
                    id = $id
                    ts = [long]$m.createdAt
                    author = $nick
                    color = if ($u -and $u.nickColor) { [int]$u.nickColor } else { 0 }
                    text = $text
                    badge = $badge
                    role = $role
                    giftRest = $giftRest
                }
            }

            if ($newMsgs.Count -gt 0) {
                $lastId = [string]($newMsgs[$newMsgs.Count - 1].id)
                if ($lastId -match '^\d+$' -and $lastId.Length -le 18) { $script:afterId = $lastId } else { $script:afterId = $null }
            }
        }

        $merged = @()
        foreach ($x in @($script:shown)) {
            if ($script:keepMode -or ([long]$x.ts -ge $cutoff)) { $merged = $merged + $x }
        }
        foreach ($x in @($fresh)) { $merged = $merged + $x }
        $script:shown = $merged

        $sig = (@($script:shown) | ForEach-Object { $_.id }) -join ','
        if ($sig -eq $script:lastSig) { return }
        $script:lastSig = $sig
        Show-Rows
    } catch {
        Log ('fetch error: ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptLineNumber + ': ' + $_.InvocationInfo.Line.Trim())
    }
}

# ---------- положение ----------
# Привязка к окну любой игры: берём активное (foreground) большое окно,
# а если его нет — самое большое подходящее видимое окно среди процессов.
# Системные окна, проводник, OBS, консоли и сам ChatKit пропускаем.
$script:winProcCache = @{}
$script:GameExclude = @{}
foreach ($n in @('explorer', 'shellexperiencehost', 'searchhost', 'searchapp', 'startmenuexperiencehost', 'textinputhost', 'lockapp', 'dwm', 'sihost', 'widgets', 'widgetservice', 'systemsettings', 'taskmgr', 'obs64', 'obs32', 'powershell', 'pwsh', 'windowsterminal', 'openconsole', 'conhost')) { $script:GameExclude[$n] = 1 }
$script:ownPid = [uint32]$PID

function Get-ProcessNameById([uint32]$procId) {
    $k = [string]$procId
    if ($script:winProcCache.ContainsKey($k)) { return $script:winProcCache[$k] }
    $pn = ''
    try {
        $p = Get-Process -Id ([int]$procId) -ErrorAction Stop
        $pn = [string]$p.ProcessName
    } catch {}
    $pn = $pn.ToLower()
    $script:winProcCache[$k] = $pn
    return $pn
}

function Test-GameWindow($h) {
    if (-not [KitWin]::IsWindowVisible($h)) { return $null }
    if ([KitWin]::IsIconic($h)) { return $null }
    $wp = [uint32]0
    [void][KitWin]::GetWindowThreadProcessId($h, [ref]$wp)
    if ($wp -eq 0 -or $wp -eq $script:ownPid) { return $null }
    $ex = [KitWin]::GetWindowLong($h, -20)
    if (($ex -band $WS_EX_TOOLWINDOW) -ne 0) { return $null }
    if (($ex -band $WS_EX_NOACTIVATE) -ne 0) { return $null }
    $pn = Get-ProcessNameById $wp
    if (-not $pn) { return $null }
    if ($script:GameExclude.ContainsKey($pn)) { return $null }
    $r = New-Object KitWin+RECT
    [void][KitWin]::GetWindowRect($h, [ref]$r)
    $w = $r.Right - $r.Left
    $hgt = $r.Bottom - $r.Top
    # процесс из настроек (gameProcess/gameProcessList) — подходит почти любое его окно
    if ($script:GameNamesLower.ContainsKey($pn)) {
        if ($w -ge 320 -and $hgt -ge 200) { return $r }
        return $null
    }
    # любая другая игра: окно должно быть видимым, не свёрнутым и заметным на экране
    if ($w -lt 640 -or $hgt -lt 360) { return $null }
    $sw = [System.Windows.SystemParameters]::PrimaryScreenWidth
    $sh = [System.Windows.SystemParameters]::PrimaryScreenHeight
    if (($w * $hgt) -lt (0.25 * $sw * $sh)) { return $null }
    return $r
}

function Find-GameWindow {
    if ($script:winProcCache.Count -gt 300) { $script:winProcCache.Clear() }
    $fg = [KitWin]::GetForegroundWindow()
    if ($fg -ne [IntPtr]::Zero) {
        $fr = Test-GameWindow $fg
        if ($fr) { return $fr }
    }
    $script:gameRect = $null
    $script:gameArea = 0
    $cb = [KitWin+EnumProc]{
        param($h, $ptr)
        $rr = Test-GameWindow $h
        if ($rr) {
            $a = ($rr.Right - $rr.Left) * ($rr.Bottom - $rr.Top)
            if ($a -gt $script:gameArea) { $script:gameArea = $a; $script:gameRect = $rr }
        }
        return $true
    }
    [void][KitWin]::EnumWindows($cb, [IntPtr]::Zero)
    return $script:gameRect
}

$script:lastMove = [DateTime]::MinValue
function Move-Overlay {
    if ($script:hwnd -eq [IntPtr]::Zero) { return }
    $pos = $null
    if (-not $Test) {
        $wa = [System.Windows.SystemParameters]::WorkArea
        $gr = $null
        if ($OverlayAnchor -eq 'game') { $gr = Find-GameWindow }
        $r = New-Object KitWin+RECT
        [void][KitWin]::GetWindowRect($script:hwnd, [ref]$r)
        if ($gr) {
            $x = $gr.Right - ($r.Right - $r.Left) - $OverlayMarginX
            $y = $gr.Bottom - ($r.Bottom - $r.Top) - $OverlayMarginY
            if (($gr.Right - $gr.Left) -lt 1000) { $x = $gr.Left + 8; $y = $gr.Top + 8 }
            if ([Math]::Abs($r.Left - $x) -gt 1 -or [Math]::Abs($r.Top - $y) -gt 1) { $pos = @($x, $y) }
        } else {
            $x = $wa.Right - ($r.Right - $r.Left) - $OverlayMarginX
            $y = $wa.Bottom - ($r.Bottom - $r.Top) - $OverlayMarginY
            if ([Math]::Abs($r.Left - $x) -gt 1 -or [Math]::Abs($r.Top - $y) -gt 1) { $pos = @($x, $y) }
        }
    }
    if ($pos) {
        [void][KitWin]::SetWindowPos($script:hwnd, $HWND_TOPMOST, [int]$pos[0], [int]$pos[1], 0, 0, $SWP_NOSIZE -bor $SWP_NOACTIVATE)
    } else {
        [void][KitWin]::SetWindowPos($script:hwnd, $HWND_TOPMOST, 0, 0, 0, 0, $SWP_NOMOVE -bor $SWP_NOSIZE -bor $SWP_NOACTIVATE)
    }
    $exNow = [KitWin]::GetWindowLong($script:hwnd, -20)
    $need = $WS_EX_LAYERED -bor $WS_EX_TOOLWINDOW -bor $WS_EX_NOACTIVATE
    if (-not $Test) { $need = $need -bor $WS_EX_TRANSPARENT }
    if (($exNow -band $need) -ne $need) {
        [void][KitWin]::SetWindowLong($script:hwnd, -20, ($exNow -bor $need))
    }
}

function Move-Clock {
    if ($ShowClock) { $clock.Text = (Get-Date).ToString('HH:mm:ss') }
}

# ---------- запуск ----------
$win.Add_Loaded({
    $helper = New-Object System.Windows.Interop.WindowInteropHelper($win)
    $script:hwnd = $helper.Handle
    $ex = [KitWin]::GetWindowLong($script:hwnd, -20)
    $ex = $ex -bor $WS_EX_LAYERED -bor $WS_EX_TOOLWINDOW -bor $WS_EX_NOACTIVATE
    if (-not $Test) { $ex = $ex -bor $WS_EX_TRANSPARENT }
    [void][KitWin]::SetWindowLong($script:hwnd, -20, $ex)
    [void][KitWin]::SetWindowPos($script:hwnd, $HWND_TOPMOST, 0, 0, 0, 0, $SWP_NOMOVE -bor $SWP_NOSIZE -bor $SWP_NOACTIVATE)
    Log ('overlay ready ' + $W + 'x' + $H + ' windowSec=' + $WindowSec)
    Move-Overlay
})

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds($PollMs)
$timer.Add_Tick({
    $script:tick++
    Move-Overlay
    if (-not $Test) { Fetch }
})

$win.Add_ContentRendered({
    if ($Test) {
        $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        $dummy = @(
            [pscustomobject]@{ id = 't1'; ts = $now; author = 'ChatKit'; color = 7; text = 'ТЕСТ: окно чата работает'; badge = ''; role = ''; giftRest = '' },
            [pscustomobject]@{ id = 't2'; ts = $now; author = 'Non-De Hoc-Mundo'; color = 2; text = ''; badge = ''; role = 'новичок'; giftRest = 'Строительные блоки 50шт за 500' }
        )
        $n = 3
        foreach ($s in @($settings.overlayStreamers)) {
            if (-not $s) { continue }
            $n++
            $sk = ([string]$s).Trim().ToLower()
            $sBadge = $(if ($script:Admins.ContainsKey($sk)) { 'Администратор' } else { 'стример' })
            $dummy += [pscustomobject]@{ id = 'ts' + $n; ts = $now; author = [string]$s; color = 3; text = 'стример в чате (из настроек)'; badge = $sBadge; role = ''; giftRest = '' }
        }
        foreach ($a in @($settings.overlayAdmins)) {
            if (-not $a) { continue }
            $n++
            $ak = ([string]$a).Trim().ToLower()
            if ($script:Streamers.ContainsKey($ak)) { continue }
            $dummy += [pscustomobject]@{ id = 'ta' + $n; ts = $now; author = [string]$a; color = 3; text = 'администратор в чате (из настроек)'; badge = 'Администратор'; role = ''; giftRest = '' }
        }
        $script:shown = @($dummy)
        Show-Rows
        Log ('TEST MODE: dummy messages shown, streamers=' + (@($settings.overlayStreamers).Count) + ' admins=' + (@($settings.overlayAdmins).Count))
    } else { Fetch }
    $timer.Start()
})

Log ('starting overlay, WindowSec=' + $WindowSec + ' anchor=' + $OverlayAnchor + ' clock=' + $ShowClock)
$app = New-Object System.Windows.Application
$app.ShutdownMode = 'OnMainWindowClose'
[void]$app.Run($win)
