param(
    [switch]$Test,
    [string]$Voice = '',
    [string]$SampleText = ''
)

# chat-tts.ps1 (ChatKit) — озвучка чата VK через Silero TTS (Proxmox), локально в наушники/колонки.
$ErrorActionPreference = 'SilentlyContinue'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$kitRoot = Split-Path -Parent $root
$logDir = Join-Path $kitRoot 'logs'
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
$logFile = Join-Path $logDir 'chat-tts.log'
function Log($m) { try { Add-Content -Path $logFile -Value ((Get-Date -Format 'HH:mm:ss') + ' ' + $m) -Encoding UTF8 } catch {} }

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.Security
$settings = [IO.File]::ReadAllText((Join-Path $root 'settings.json'), [Text.Encoding]::UTF8)
if ($settings.Length -gt 0 -and $settings[0] -eq [char]0xFEFF) { $settings = $settings.Substring(1) }
$settings = $settings | ConvertFrom-Json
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
$TTS_URL = [string]$settings.ttsUrl
# 0 = без ограничения: читаем все сообщения и целиком
$MAX_QUEUE = 0
if ($settings.PSObject.Properties['ttsMaxQueue'] -and [int]$settings.ttsMaxQueue -gt 0) { $MAX_QUEUE = [int]$settings.ttsMaxQueue }
$MAX_LAG_SEC = 0
if ($settings.PSObject.Properties['ttsMaxLagSec'] -and [int]$settings.ttsMaxLagSec -gt 0) { $MAX_LAG_SEC = [int]$settings.ttsMaxLagSec }
$MAX_CHARS = 0
if ($settings.PSObject.Properties['ttsMaxCharsShort'] -and [int]$settings.ttsMaxCharsShort -gt 0) { $MAX_CHARS = [int]$settings.ttsMaxCharsShort }
$TTS_ON = $true
if ($settings.ttsEnabled -eq $false) { $TTS_ON = $false }
$TTS_TOKEN = [string]$settings.ttsToken
if ($TTS_TOKEN.StartsWith('dpapi:', [System.StringComparison]::Ordinal)) {
    try {
        $rawToken = [Convert]::FromBase64String($TTS_TOKEN.Substring(6))
        $plainToken = [System.Security.Cryptography.ProtectedData]::Unprotect($rawToken, $null,
            [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        $TTS_TOKEN = [System.Text.Encoding]::UTF8.GetString($plainToken)
    } catch {
        Log ('tts token decrypt error: ' + $_.Exception.Message)
        $TTS_TOKEN = ''
    }
}
$RATE = [int]$settings.ttsSampleRate
$MAX_TEXT = [int]$settings.maxChars
$TTS_VOLUME = 100
$TTS_VOLUME_MTIME = [DateTime]::MinValue
if ($settings.PSObject.Properties['ttsVolume']) { $TTS_VOLUME = [int]$settings.ttsVolume }
if ($TTS_VOLUME -lt 0) { $TTS_VOLUME = 0 }
if ($TTS_VOLUME -gt 100) { $TTS_VOLUME = 100 }
if ($MAX_TEXT -lt 0) { $MAX_TEXT = 0 }
$FEMALE = @($settings.femaleVoices)
$MALE = @($settings.maleVoices)
$SKIP_OWNER = $false
$OWNER_IDS = @('39694264', '33728035')

$PAUSE_SPEAKER_MS = [int]$settings.pauseBetweenSpeakersMs
if ($PAUSE_SPEAKER_MS -le 0) { $PAUSE_SPEAKER_MS = 900 }
$PAUSE_SAME_MS = [int]$settings.pauseBetweenSameMs
if ($PAUSE_SAME_MS -lt 0) { $PAUSE_SAME_MS = 150 }

$PRELOAD = $true
if ($settings.ttsPreload -eq $false) { $PRELOAD = $false }
$TTS_HEALTH = [string]$settings.ttsHealthUrl
if (-not $TTS_HEALTH) { $TTS_HEALTH = (New-Object System.Uri (New-Object System.Uri($TTS_URL), '/tts/health')).AbsoluteUri }

$mapFile = Join-Path $root 'voice-map.json'
$assignFile = Join-Path $root 'voice-assign.json'

function LoadMap {
    try { return (Get-Content $mapFile -Raw | ConvertFrom-Json) } catch { return @{} }
}
function HashStr($s) { $h = 0; foreach ($ch in $s.ToCharArray()) { $h = (($h * 31) + [int]$ch) -band 0x7fffffff }; return $h }

function GuessGender($nick) {
    $map = LoadMap
    $key = ([string]$nick).ToLower().Trim()
    if ($map) {
        $p = $map.PSObject.Properties[$key]
        if ($p -and ($p.Value -eq 'f' -or $p.Value -eq 'm')) { return [string]$p.Value }
    }
    $n = $key -replace '[_.\-|].*$', ''
    if ($n -match '[ая]$') { return 'f' }
    if ($n -match '[a]$' -and $n.Length -ge 4) { return 'f' }
    return 'm'
}

function OldNodeTtsAlive {
    # Старый node-бот (tts-service.cjs) тоже озвучивает чат через OBS.
    # Если он запущен, ChatKit молчит: двух голосов на стриме быть не должно.
    try {
        $req = [System.Net.WebRequest]::Create('http://127.0.0.1:8902/health')
        $req.Timeout = 700
        $resp = $req.GetResponse()
        $resp.Close()
        return $true
    } catch { return $false }
}

function LoadAssign {
    try { return ([System.IO.File]::ReadAllText($assignFile, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) } catch { return @{} }
}

function SaveAssign($obj) {
    try {
        $parts = @()
        if ($obj -is [System.Collections.IDictionary]) {
            foreach ($k in $obj.Keys) {
                $key = ([string]$k) -replace '\\', '\\\\' -replace '"', '\"'
                $val = ([string]$obj[$k]) -replace '\\', '\\\\' -replace '"', '\"'
                $parts += ('"' + $key + '":"' + $val + '"')
            }
        } else {
            foreach ($p in $obj.PSObject.Properties) {
                $key = ([string]$p.Name) -replace '\\', '\\\\' -replace '"', '\"'
                $val = ([string]$p.Value) -replace '\\', '\\\\' -replace '"', '\"'
                $parts += ('"' + $key + '":"' + $val + '"')
            }
        }
        $json = '{' + ($parts -join ',') + '}'
        [System.IO.File]::WriteAllText($assignFile, $json, (New-Object System.Text.UTF8Encoding($false)))
    } catch {}
}

function Assign-Voice($nick, $gender) {
    $key = ([string]$nick).ToLower().Trim()
    $m = LoadAssign
    if ($m) {
        $p = $m.PSObject.Properties[$key]
        if ($p) { return [string]$p.Value }
    }
    $list = if ($gender -eq 'f') { $FEMALE } else { $MALE }
    if (-not $list -or $list.Count -eq 0) { return $null }
    $counts = @{}
    foreach ($v in $list) { $counts[[string]$v] = 0 }
    if ($m) {
        foreach ($p in $m.PSObject.Properties) {
            $val = [string]$p.Value
            if ($counts.ContainsKey($val)) { $counts[$val]++ }
        }
    }
    $min = ($counts.Values | Measure-Object -Minimum).Minimum
    $cands = @($list | Where-Object { $counts[[string]$_] -eq $min })
    $voice = [string]$cands[(HashStr ($key + $gender)) % $cands.Count]
    if (-not (Voice-Allowed $voice)) {
        $pick = $null
        foreach ($v in $cands) { if (Voice-Allowed $v) { $pick = [string]$v; break } }
        if (-not $pick) {
            $fb = if ($gender -eq 'f') { 'irina' } else { 'ruslan' }
            if (-not (Voice-Allowed $fb)) { $fb = if ($gender -eq 'f') { 'ruslan' } else { 'irina' } }
            Log ('voice ' + $voice + ' is not available for chat -> ' + $fb)
            $voice = $fb
        } else { $voice = $pick }
    }
    $obj = @{}
    if ($m) {
        foreach ($p in $m.PSObject.Properties) {
            $name = [string]$p.Name
            if ($name -match '^(IsFixedSize|IsSynchronized|IsReadOnly|Count|Keys|Values|SyncRoot)$') { continue }
            $obj[$name] = [string]$p.Value
        }
    }
    $obj[$key] = $voice
    SaveAssign $obj
    Log ('voice assigned: ' + $nick + ' -> ' + $voice)
    return $voice
}

$wcChat = New-Object System.Net.WebClient
$wcChat.Headers.Add('Origin', 'https://widgets.live.vkvideo.ru')
$wcChat.Headers.Add('Referer', 'https://widgets.live.vkvideo.ru/')
$wcTts = New-Object System.Net.WebClient
$wcTts.Headers.Add('X-TTS-Token', $TTS_TOKEN)

function CleanText($t) {
    $s = [string]$t
    $s = [regex]::Replace($s, 'https?://\S+', 'ссылка')
    $s = [regex]::Replace($s, '\s+', ' ')
    $s = $s.Trim()
    if ($MAX_TEXT -gt 0 -and $s.Length -gt $MAX_TEXT) { $s = $s.Substring(0, $MAX_TEXT) }
    return $s
}

$script:voiceMap = @{}
try { $script:voiceMap = (New-Object System.Net.WebClient).DownloadString($TTS_HEALTH) | ConvertFrom-Json } catch {}

$VOICE_KINDS = @{}
if ($settings.voiceKinds) {
    foreach ($p in $settings.voiceKinds.PSObject.Properties) { $VOICE_KINDS[([string]$p.Name).ToLower()] = [string]$p.Value }
}

function Tts-Model($voice) {
    $vm = $script:voiceMap.voice_map
    if ($vm) {
        $p = $vm.PSObject.Properties[[string]$voice]
        if ($p -and $p.Value -and $p.Value.model) { return [string]$p.Value.model }
    }
    return $null
}

$PROBE = @{}
if ($settings.voiceProbe) {
    foreach ($p in $settings.voiceProbe.PSObject.Properties) { $PROBE[([string]$p.Name).ToLower()] = [string]$p.Value }
}

function Voice-Allowed($voice) {
    $key = ([string]$voice).ToLower()
    foreach ($k in $script:VOICE_KINDS.Keys) { if ($k -eq $key -and $script:VOICE_KINDS[$k] -eq 'off') { return $false } }
    foreach ($k in $script:PROBE.Keys) { if ($k -eq $key -and $script:PROBE[$k] -eq 'fail') { return $false } }
    return $true
}

function Tts-Loaded($voice) {
    $model = Tts-Model $voice
    if (-not $model) { return $false }
    $loaded = @($script:voiceMap.loaded)
    return ($loaded -contains ('custom:' + $model)) -or ($loaded -contains ('stock:' + $model))
}

function Post-Tts($text, $voice, $load) {
    $obj = @{ text = $text; voice = $voice; sample_rate = $RATE }
    if ($load) { $obj['load_model'] = $true }
    $body = $obj | ConvertTo-Json -Compress
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($body)
    try {
        return $wcTts.UploadData($TTS_URL, 'POST', $bytes)
    } catch {
        $txt = ''
        $code = 0
        try { $resp = $_.Exception.Response; if ($resp) { $code = [int]$resp.StatusCode; $sr = New-Object System.IO.StreamReader($resp.GetResponseStream()); $txt = $sr.ReadToEnd() } } catch {}
        Log ('tts http error: ' + $_.Exception.Message + ' | code=' + $code + ' | body=' + $txt)
        throw [pscustomobject]@{ code = $code; body = $txt; message = $_.Exception.Message }
    }
}

function Synthesize($text, $voice) {
    $v = [string]$voice
    if (-not (Voice-Allowed $v)) {
        $fb = 'irina'
        if (-not (Voice-Allowed $fb)) { $fb = 'ruslan' }
        Log ('voice ' + $v + ' skipped (unavailable for chat) -> ' + $fb)
        $v = $fb
    }
    $load = ($PRELOAD -and -not (Tts-Loaded $v))
    Log ('tts request: voice=' + $v + ' load=' + $load + ' text=' + $text)
    try {
        return (Post-Tts $text $v $load)
    } catch {
        $err = $_.TargetObject
        if (-not ($err -is [pscustomobject]) -or -not $err.code) { throw }
        # сервер хранит ограниченное число кастомных моделей; если места нет — читаем сообщение обычным голосом
        $busy = ($err.code -eq 409) -or ($err.code -eq 503) -or ((($err.code -eq 500) -or ($err.code -eq 400)) -and ($err.body -match 'max|limit|load'))
        if (-not $busy) { throw }
        $fallback = @('irina', 'ruslan', 'denis', 'dmitri')
        foreach ($fb in $fallback) {
            if ($fb -eq $v) { continue }
            try {
                Log ('tts busy, fallback voice=' + $fb + ' for ' + $v)
                return (Post-Tts $text $fb $false)
            } catch { if (-not ($_.TargetObject -is [pscustomobject])) { throw } }
        }
        throw
    }
}

$script:seen = @{}
$script:started = $false
$queue = New-Object System.Collections.Generic.List[object]
$tmpDir = Join-Path $logDir 'queue'
if (-not (Test-Path $tmpDir)) { New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null }

if (-not $Test -and -not $Voice) {
    $mutex = New-Object System.Threading.Mutex($false, 'ChatKitTtsMutex')
    if (-not $mutex.WaitOne(0)) { exit }
}

function Get-ChatMessages($url) {
    # отдаёт свежие сообщения. Экспериментально опрашиваем with after=<lastId>; иначе — обычный запас
    $r = [System.Net.HttpWebRequest]::Create($url)
    try { $r.Headers.Add('Origin', 'https://widgets.live.vkvideo.ru') } catch {}
    $r.Referer = 'https://widgets.live.vkvideo.ru/'
    $r.Timeout = 8000
    $resp = $r.GetResponse()
    $ms = New-Object System.IO.MemoryStream
    $resp.GetResponseStream().CopyTo($ms)
    $resp.Close()
    return ([System.Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json)
}

$script:afterId = $null
$script:afterMiss = 0

function Get-WidgetMessageId($m) {
    $key = [string]$m.at + '|' + [string]$m.nick + '|' + [string]$m.text + '|' + [string]$m.platform
    $md5 = [System.Security.Cryptography.MD5]::Create()
    try {
        $h = $md5.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($key))
        return 'w' + ([BitConverter]::ToString($h) -replace '-', '').Substring(0, 16)
    } finally { $md5.Dispose() }
}

function Poll {
    try {
        $users = @{}
        $msgs = @()
        if ($UseWidget) {
            $json = Get-ChatMessages $WidgetUrl
            $list = @()
            foreach ($m in @($json.chat)) {
                if (-not $m) { continue }
                $id = Get-WidgetMessageId $m
                $nick = [string]$m.nick
                if (-not $nick) { $nick = 'user' }
                $users[$id] = [pscustomobject]@{ nick = $nick; nickColor = 0; badgeIds = @() }
                $list += [pscustomobject]@{
                    id = $id
                    createdAt = [long]$m.at
                    text = [string]$m.text
                    authorId = $id
                }
            }
            $msgs = @($list | Sort-Object createdAt)
        } else {
            $json = $null
            $url = $API
            if ($script:afterId) { $url = $API + '&after=' + $script:afterId }
            if ($script:afterId) {
                try { $json = Get-ChatMessages $url } catch { $json = $null }
                if (-not $json -or -not $json.data -or -not $json.data.chatMessages) {
                    $script:afterMiss++
                    if ($script:afterMiss -ge 3) { $script:afterId = $null; $script:afterMiss = 0 }
                    $json = Get-ChatMessages $API
                }
            } else {
                $json = Get-ChatMessages $API
            }
            if ($json.refs -and $json.refs.users) { foreach ($p in $json.refs.users.PSObject.Properties) { $users[$p.Name] = $p.Value } }
            $msgs = @($json.data.chatMessages) | Sort-Object ({ [long]$_.id }) -ErrorAction SilentlyContinue | Sort-Object createdAt
        }
        if (-not $script:started) {
            $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            foreach ($m in $msgs) { if ([long]$m.createdAt -lt ($now - 3)) { $script:seen[[string]$m.id] = $true } }
            if ($script:seen.Count -gt 5000) { $script:seen = @{} }
            $script:started = $true
            Log ('initialized, seen=' + $script:seen.Count)
        }
        if (-not $UseWidget -and $msgs.Count -gt 0) {
            $lastId = [string]$msgs[$msgs.Count - 1].id
            if ($lastId -match '^\d+$' -and $lastId.Length -le 18) { $script:afterId = $lastId } else { $script:afterId = $null }
        }
        foreach ($m in $msgs) {
            $id = [string]$m.id
            if ($script:seen.ContainsKey($id)) { continue }
            $script:seen[$id] = $true
            if ($script:seen.Count -gt 5000) { $script:seen = @{} }
            $text = CleanText $m.text
            if (-not $text) { continue }
            if ($text.StartsWith('!')) { continue }
            $authorId = [string]$m.authorId
            if ($SKIP_OWNER -and ($OWNER_IDS -contains $authorId)) { continue }
            $u = $users[$m.authorId]
            $nick = if ($u -and $u.nick) { [string]$u.nick } else { 'user' + $authorId }
            if (-not $TTS_ON) { continue }
            $gender = GuessGender $nick
            $voice = Assign-Voice $nick $gender
            if (-not $voice) { continue }
            Log ('message ' + $nick + ' (' + $gender + '/' + $voice + '): ' + $text.Substring(0, [Math]::Min(60, $text.Length)))
            if (OldNodeTtsAlive) {
                Log ('old node tts is running -> skip synthesis to avoid double voice: ' + $text.Substring(0, [Math]::Min(40, $text.Length)))
                continue
            }
            $age = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$m.createdAt
            if ($MAX_LAG_SEC -gt 0 -and $age -gt $MAX_LAG_SEC) {
                Log ('skip stale (' + $age + 's): ' + $text.Substring(0, [Math]::Min(40, $text.Length)))
                continue
            }
            if ($MAX_CHARS -gt 0 -and $text.Length -gt $MAX_CHARS) { $text = $text.Substring(0, $MAX_CHARS) + '…' }
            while ($MAX_QUEUE -gt 0 -and $script:queue.Count -ge $MAX_QUEUE) {
                $drop = $script:queue[0]
                $script:queue.RemoveAt(0)
                try { Remove-Item $drop.file -Force } catch {}
                Log ('queue full -> dropped older message of ' + $drop.nick)
            }
            try {
                $wav = Synthesize $text $voice
                $file = Join-Path $tmpDir ($id + '.wav')
                [System.IO.File]::WriteAllBytes($file, $wav)
                $script:queue.Add([pscustomobject]@{ file = $file; text = $text; nick = $nick })
            } catch { Log ('synth error: ' + $_.Exception.Message) }
        }
    } catch { Log ('poll error: ' + $_.Exception.Message + ' @ ' + $_.InvocationInfo.ScriptLineNumber + ': ' + $_.InvocationInfo.Line.Trim()) }
}

function Get-TtsVolume {
    # громкость читаем из settings.json на ходу: менять можно без перезапуска сервиса
    try {
        $file = Join-Path $root 'settings.json'
        if (Test-Path $file) {
            $m = (Get-Item $file).LastWriteTime
            if ($m -ne $script:TTS_VOLUME_MTIME) {
                $script:TTS_VOLUME_MTIME = $m
                $jText = [IO.File]::ReadAllText($file, [Text.Encoding]::UTF8)
                if ($jText.Length -gt 0 -and $jText[0] -eq [char]0xFEFF) { $jText = $jText.Substring(1) }
                $j = $jText | ConvertFrom-Json
                if ($j.PSObject.Properties['ttsVolume']) {
                    $v = [int]$j.ttsVolume
                    if ($v -lt 0) { $v = 0 }
                    if ($v -gt 100) { $v = 100 }
                    $script:TTS_VOLUME = $v
                }
            }
        }
    } catch {}
    return $script:TTS_VOLUME
}
function Play-Wav($file, [int]$Level = -1) {
    # WAV играем как есть (16 бит, 24 кГц).
    # Громкость 0–100%: линейное масштабирование сэмплов, без пересэмплирования
    # (оно давало шипение). Ветка tanh осталась для совместимости, при ползунке
    # 0–100 она не срабатывает.
    if ($Level -lt 0) { $Level = Get-TtsVolume }
    $bytes = [System.IO.File]::ReadAllBytes($file)
    if ($bytes.Length -lt 44) { return }

    if ($Level -ne 100) {
        $dataOff = 44
        for ($k = 12; $k -lt $bytes.Length - 8; $k++) {
            if ($bytes[$k] -eq 100 -and $bytes[$k+1] -eq 97 -and $bytes[$k+2] -eq 116 -and $bytes[$k+3] -eq 97) { $dataOff = $k + 8; break }
        }
        $bits = [BitConverter]::ToInt16($bytes, 34)
        $coef = [double]$Level / 100.0
        if ($bits -eq 16) {
            for ($p = $dataOff; $p + 1 -lt $bytes.Length; $p += 2) {
                $s = [BitConverter]::ToInt16($bytes, $p)
                if ($s -ne 0) {
                    $x = $s * $coef
                    if ($coef -gt 1.0) { $x = 32767.0 * [Math]::Tanh($x / 32767.0) }
                    $v = [int][Math]::Round($x)
                    if ($v -gt 32767) { $v = 32767 }
                    if ($v -lt -32768) { $v = -32768 }
                    $bytes[$p] = [byte]($v -band 0xFF)
                    $bytes[$p + 1] = [byte](($v -shr 8) -band 0xFF)
                }
            }
        } elseif ($bits -eq 8) {
            for ($p = $dataOff; $p -lt $bytes.Length; $p++) {
                $x = ([int]$bytes[$p] - 128) * $coef
                if ($coef -gt 1.0) { $x = 127.0 * [Math]::Tanh($x / 127.0) }
                $v = [int][Math]::Round($x) + 128
                if ($v -gt 255) { $v = 255 }
                if ($v -lt 0) { $v = 0 }
                $bytes[$p] = [byte]$v
            }
        }
    }

    $ms = New-Object System.IO.MemoryStream(,$bytes)
    $sp = New-Object System.Media.SoundPlayer $ms
    $sp.PlaySync()
    $sp.Dispose()
    $ms.Dispose()
}
function PlayQueue {
    while ($script:queue.Count -gt 0) {
        $item = $script:queue[0]
        $script:queue.RemoveAt(0)
        try {
            if ($script:lastNick) {
                if ($script:lastNick -ne $item.nick) { Start-Sleep -Milliseconds $PAUSE_SPEAKER_MS; Log ('play ' + $item.nick + ' pause=' + $PAUSE_SPEAKER_MS + 'ms') }
                else { Start-Sleep -Milliseconds $PAUSE_SAME_MS; Log ('play ' + $item.nick + ' pause=' + $PAUSE_SAME_MS + 'ms') }
            } else { Log ('play ' + $item.nick + ' pause=0ms') }
            Play-Wav $item.file
            $script:lastNick = [string]$item.nick
        } catch { Log ('play error: ' + $_.Exception.Message) }
        try { Remove-Item $item.file -Force } catch {}
    }
}

# ---------- прослушать конкретный голос ----------
if ($Voice) {
    $v = [string]$Voice
    $say = $SampleText
    if (-not $say) { $say = 'Привет! Так звучит этот голос в чате.' }
    $file = Join-Path $tmpDir ('voice-' + $PID + '.wav')
    try {
        [System.IO.File]::WriteAllBytes($file, (Synthesize $say $v))
        Log ('preview voice=' + $v + ' volume=' + $TTS_VOLUME)
        Play-Wav $file
        Log 'preview ok'
    } catch { Log ('preview failed: ' + $_.Exception.Message) }
    Remove-Item $file -Force -ErrorAction SilentlyContinue
    exit 0
}
# ---------- тест голоса ----------
if ($Test) {
    $v = 'irina'
    try { $v = Assign-Voice 'Настя' 'f' } catch {}
    $file = Join-Path $tmpDir ('test-' + $PID + '.wav')
    try {
        [System.IO.File]::WriteAllBytes($file, (Synthesize 'Проверка озвучки чата: раз, два, три' $v))
        Log ('test voice=' + $v)
        Play-Wav $file
        Log 'test ok'
    } catch { Log ('test failed: ' + $_.Exception.Message) }
    Remove-Item $file -Force -ErrorAction SilentlyContinue
    exit 0
}

Log ('chat-tts started, volume=' + $TTS_VOLUME)
if (OldNodeTtsAlive) { Log 'WARNING: old node tts (127.0.0.1:8902) is running; chatkit synthesis will be skipped to avoid double voice' }
while ($true) {
    Poll
    PlayQueue
    Start-Sleep -Milliseconds 1000
}
