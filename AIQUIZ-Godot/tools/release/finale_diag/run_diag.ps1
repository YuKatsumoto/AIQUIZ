# TESTOPIA 結果発表の自動診断
# 条件を変えながら、ゲームを自動で起動して 2 人プレイを結果発表まで進め、どの条件で落ちるかを記録する。
# 使い方は README_JP.txt。このファイルは 1_run_diag.bat から呼ばれる。
# -Manual（2_manual_play.bat）：テスト版を入れてゲームをふつうに起動し、人が遊んだあとで記録を集める。
param(
    [string]$Game = "",
    [string]$Only = "",
    [string]$UserDir = "",
    [int]$TimeoutSeconds = 600,
    [switch]$NoZip,
    [switch]$Manual
)

$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Say([string]$text) { Write-Host $text }
function Stop-Diag([string]$text) {
    Write-Host ""
    Write-Host "[中止] $text" -ForegroundColor Red
    exit 1
}
function Read-JsonFile([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { return (Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { return $null }
}
function Write-Text([string]$path, [string]$text) { [System.IO.File]::WriteAllText($path, $text, $utf8) }

# ---------------------------------------------------------------- 準備

$kit = Read-JsonFile (Join-Path $here 'kit.json')
if ($null -eq $kit) { Stop-Diag "kit.json が読めません。zip を展開したフォルダの中で実行してください。" }
$pck = Join-Path $here $kit.file
if (-not (Test-Path -LiteralPath $pck)) { Stop-Diag "$($kit.file) が見つかりません。zip を展開したフォルダの中で実行してください。" }
if ((Get-Item -LiteralPath $pck).Length -ne [int64]$kit.size) { Stop-Diag "$($kit.file) の大きさが違います。zip を展開し直してください。" }

if ($UserDir -eq "") { $UserDir = Join-Path $env:APPDATA 'Godot\app_userdata\TESTOPIA' }
if (-not (Test-Path -LiteralPath $UserDir)) { Stop-Diag "ゲームのデータのフォルダがありません（$UserDir）。この PC で一度ゲームを起動してから、もう一度実行してください。" }

function Find-Game {
    $candidates = @()
    if ($Game -ne "") { $candidates += $Game }
    $saved = Join-Path $here 'game_path.txt'
    if (Test-Path -LiteralPath $saved) { $candidates += (Get-Content -LiteralPath $saved -Encoding UTF8 | Select-Object -First 1) }
    $candidates += (Join-Path $env:USERPROFILE "Downloads\TESTOPIA_v$($kit.base)_Windows\TESTOPIA_v$($kit.base)\TESTOPIA.exe")
    $candidates += (Join-Path $env:USERPROFILE "Downloads\TESTOPIA_v$($kit.base)_Windows\TESTOPIA.exe")
    $candidates += (Join-Path $env:USERPROFILE "Downloads\TESTOPIA_v$($kit.base)\TESTOPIA.exe")
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate.Trim('"').Trim())) { return (Resolve-Path -LiteralPath $candidate.Trim('"').Trim()).Path }
    }
    foreach ($root in @('Downloads', 'Desktop', 'Documents')) {
        $dir = Join-Path $env:USERPROFILE $root
        if (Test-Path -LiteralPath $dir) {
            $found = Get-ChildItem -LiteralPath $dir -Filter 'TESTOPIA.exe' -Recurse -Depth 4 -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($found) { return $found.FullName }
        }
    }
    Say ""
    Say "TESTOPIA.exe が見つかりませんでした。"
    $typed = Read-Host "TESTOPIA.exe をこのウィンドウにドラッグ＆ドロップして Enter を押してください"
    $typed = $typed.Trim().Trim('"')
    if ($typed -and (Test-Path -LiteralPath $typed)) { return (Resolve-Path -LiteralPath $typed).Path }
    return ""
}

$exe = Find-Game
if ($exe -eq "") { Stop-Diag "TESTOPIA.exe の場所が分かりません。" }
if ((Split-Path -Leaf $exe) -ne 'TESTOPIA.exe') { Stop-Diag "TESTOPIA.exe ではないファイルが指定されました（$exe）。" }
if (Get-Process -Name 'TESTOPIA' -ErrorAction SilentlyContinue) { Stop-Diag "ゲームが起動しています。ゲームを終了してから、もう一度実行してください。" }

$updates = Join-Path $UserDir 'updates'
$logs = Join-Path $UserDir 'logs'
$pending = Join-Path $here 'restore_pending.json'

function Restore-UserData([string]$backup) {
    # ゲームのデータを、診断を始める前の状態に戻す。
    $files = Join-Path $backup 'files'
    if (Test-Path -LiteralPath $files) {
        $kept = @{}
        Get-ChildItem -LiteralPath $files -File | ForEach-Object { $kept[$_.Name] = $true }
        Get-ChildItem -LiteralPath $UserDir -File | Where-Object { -not $kept.ContainsKey($_.Name) } | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force }
        Get-ChildItem -LiteralPath $files -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $UserDir $_.Name) -Force }
    }
    $savedUpdates = Join-Path $backup 'updates'
    if (Test-Path -LiteralPath (Join-Path $backup 'updates_saved.txt')) {
        if (Test-Path -LiteralPath $updates) { Get-ChildItem -LiteralPath $updates -File | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force } }
        if (Test-Path -LiteralPath $savedUpdates) {
            New-Item -ItemType Directory -Force -Path $updates | Out-Null
            Get-ChildItem -LiteralPath $savedUpdates -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $updates $_.Name) -Force }
        }
    }
    if (Test-Path -LiteralPath $pending) { Remove-Item -LiteralPath $pending -Force }
}

# 前回、途中で閉じられていたら、先に元へ戻す。
$left = Read-JsonFile $pending
if ($null -ne $left -and $left.backup -and (Test-Path -LiteralPath $left.backup)) {
    Say "前回の診断が途中で終わっていました。ゲームのデータを元に戻します。"
    Restore-UserData $left.backup
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
$results = Join-Path $here "results_$stamp"
$backup = Join-Path $results 'backup'
New-Item -ItemType Directory -Force -Path (Join-Path $backup 'files') | Out-Null
Get-ChildItem -LiteralPath $UserDir -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $backup 'files') -Force }
if (Test-Path -LiteralPath $updates) {
    New-Item -ItemType Directory -Force -Path (Join-Path $backup 'updates') | Out-Null
    Get-ChildItem -LiteralPath $updates -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $backup 'updates') -Force }
}
Write-Text (Join-Path $backup 'updates_saved.txt') 'saved'
Write-Text $pending (@{ backup = $backup; started = $stamp } | ConvertTo-Json)

function Install-Patch {
    New-Item -ItemType Directory -Force -Path $updates | Out-Null
    $target = Join-Path $updates $kit.file
    if (-not (Test-Path -LiteralPath $target) -or (Get-Item -LiteralPath $target).Length -ne [int64]$kit.size) {
        Copy-Item -LiteralPath $pck -Destination $target -Force
    }
    $state = '{"patch":{"version":"' + $kit.version + '","base":"' + $kit.base + '","file":"' + $kit.file + '","size":' + $kit.size + ',"sha256":"' + $kit.sha256 + '","failed_boots":0}}'
    Write-Text (Join-Path $updates 'state.json') $state
}

# 診断のあいだ、画面と PC を眠らせない（画面が消えると、ゲームは描画を止めて読み込みが先へ進まなくなる）。
$awake = $false
try {
    Add-Type -Namespace TestopiaDiag -Name Power -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);' -ErrorAction Stop
    [void][TestopiaDiag.Power]::SetThreadExecutionState([uint32]2147483651)
    $awake = $true
} catch {}
function Stop-KeepAwake {
    if ($awake) { try { [void][TestopiaDiag.Power]::SetThreadExecutionState([uint32]2147483648) } catch {} }
}

function Copy-Logs([string]$dir, [string[]]$names) {
    foreach ($name in $names) {
        $source = Join-Path $logs $name
        if (Test-Path -LiteralPath $source) { Copy-Item -LiteralPath $source -Destination (Join-Path $dir $name) -Force }
    }
}

function Get-GpuEventCount([datetime]$since) {
    try { return @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'nvlddmkm'; StartTime = $since } -ErrorAction Stop).Count } catch { return 0 }
}

function Get-Seen($head) {
    # 足あとの 1 行目から、その結果発表がどんな条件だったか（幽霊・ウィンドウ・脱落で終わったか）。
    if ($null -eq $head) { return '' }
    $ghosts = '幽霊なし'
    if ($head.ghosts -eq 3) { $ghosts = '2 人とも幽霊' } elseif ($head.ghosts -eq 1) { $ghosts = 'P1 が幽霊' } elseif ($head.ghosts -eq 2) { $ghosts = 'P2 が幽霊' }
    $ending = 'ゴールで終了'
    if ($head.from_elimination) { $ending = '2 人とも脱落で終了' }
    return ("{0}・{1}・ウィンドウ {2}・レベル {3}・花火 {4}" -f $ending, $ghosts, $head.window, $head.level, $head.firework)
}

# ---------------------------------------------------------------- 1 回ぶん

function Read-Trace([string]$path) {
    # 足あと（finale_trace.log）から、どこまで進んだかを読む。
    $info = [ordered]@{ exists = $false; ended = $false; last_beat = ""; last_elapsed = $null; beats = @(); head = $null; pipes = @() }
    if (-not (Test-Path -LiteralPath $path)) { return $info }
    $info.exists = $true
    foreach ($line in (Get-Content -LiteralPath $path -Encoding UTF8)) {
        if (-not $line.Trim()) { continue }
        try { $entry = $line | ConvertFrom-Json } catch { continue }
        $names = $entry.PSObject.Properties.Name
        if ($names -contains 'begin') { $info.head = $entry; continue }
        if ($names -contains 'beat') {
            if ($entry.beat -eq 'end') { $info.ended = $true } else { $info.last_beat = $entry.beat; $info.beats += $entry.beat }
        }
        if ($names -contains 'e') { $info.last_elapsed = $entry.e }
        if ($names -contains 'pipes') { $info.pipes += ("e=" + $entry.e + " " + ($entry.pipes | ConvertTo-Json -Compress)) }
    }
    return $info
}

function Invoke-Run($run, [int]$number, [int]$total, [int]$attempt) {
    $label = $run.label
    $suffix = ''
    if ($attempt -eq 2) { $suffix = '_retry' } elseif ($attempt -gt 2) { $suffix = "_retry$($attempt - 1)" }
    $dir = Join-Path $results ("{0:d2}_{1}{2}" -f $number, $label, $suffix)
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Install-Patch
    foreach ($name in @('finale_trace.log', 'selftest_status.json')) {
        $old = Join-Path $logs $name
        if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
    }
    $arguments = @()
    if ($run.driver) { $arguments += @('--rendering-driver', $run.driver) }
    $arguments += @('--', "--finale_selftest=$label")
    $arguments += @($run.args)
    Say ""
    Say ("[{0}/{1}] {2} … {3}" -f $number, $total, $label, $run.title)
    $limit = $TimeoutSeconds
    if ($run.timeout) { $limit = [int]$run.timeout }
    $started = Get-Date
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $exe
    $info.Arguments = ($arguments -join ' ')
    $info.WorkingDirectory = (Split-Path -Parent $exe)
    $info.UseShellExecute = $false
    # ゲームの出力でこのウィンドウが埋まらないよう、受け取って捨てる（記録は logs\godot.log に残る）。
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $info
    [void]$process.Start()
    $process.BeginOutputReadLine()
    $process.BeginErrorReadLine()
    $hung = $false
    $statusFile = Join-Path $logs 'selftest_status.json'
    while (-not $process.WaitForExit(2000)) {
        $stale = $false
        if (Test-Path -LiteralPath $statusFile) {
            # 結果発表に入ってから 150 秒たっても終わらないのは、固まったまま動いていない。
            $current = Read-JsonFile $statusFile
            $age = ((Get-Date) - (Get-Item -LiteralPath $statusFile).LastWriteTime).TotalSeconds
            if ($null -ne $current -and ($current.phase -eq 'ceremony' -or $current.phase -eq 'after_ceremony' -or $current.phase -eq 'done') -and $age -gt 150) { $stale = $true }
        }
        if ($stale -or ((Get-Date) - $started).TotalSeconds -gt $limit) {
            $hung = $true
            try { $process.Kill() } catch {}
            $process.WaitForExit(15000) | Out-Null
            break
        }
    }
    $process.WaitForExit()
    $code = $process.ExitCode
    $seconds = [int]((Get-Date) - $started).TotalSeconds
    Start-Sleep -Seconds 2

    Copy-Logs $dir @('finale_trace.log', 'selftest_status.json', 'godot.log')
    $hitches = Join-Path $logs 'hitches.log'
    if (Test-Path -LiteralPath $hitches) { Get-Content -LiteralPath $hitches -Tail 12 -Encoding UTF8 | Set-Content -LiteralPath (Join-Path $dir 'hitches_tail.log') -Encoding UTF8 }

    $status = Read-JsonFile (Join-Path $dir 'selftest_status.json')
    $trace = Read-Trace (Join-Path $dir 'finale_trace.log')
    $gpuEvents = Get-GpuEventCount $started
    $seen = Get-Seen $trace.head

    $outcome = 'CRASH'
    $detail = ''
    $phase = ''
    if ($null -ne $status) { $phase = [string]$status.phase }
    if ($hung) {
        $outcome = 'HANG'
        $detail = "動かなくなったので止めました。段階: $phase"
        if ($trace.exists -and -not $trace.ended) { $detail += "、結果発表の $($trace.last_elapsed) 秒あたり（最後の合図: $($trace.last_beat)）" }
    } elseif ($null -ne $status -and $status.result -eq 'ok') {
        # 自己診断が「最後まで動いた」と書いてから終了した。終了コードが 0 でないのは、終了の処理での異常。
        $outcome = 'PASS'
        $detail = '結果発表が最後まで動きました'
        if ($code -ne 0) { $detail += ("（ゲームを閉じるときに異常終了: 0x{0:X8}）" -f ($code -band 0xFFFFFFFF)) }
    } elseif ($code -eq 3 -or ($null -ne $status -and $status.phase -eq 'done')) {
        $outcome = 'STUCK'
        $detail = "途中で進まなくなりました: $($status.result)"
    } else {
        $where = "段階: $phase"
        if ($trace.exists -and -not $trace.ended) { $where = "結果発表の $($trace.last_elapsed) 秒あたり（最後の合図: $($trace.last_beat)）" }
        $detail = ("終了コード 0x{0:X8}、{1}" -f ($code -band 0xFFFFFFFF), $where)
    }
    if ($gpuEvents -gt 0) { $detail += "、グラフィックドライバーのエラー記録 $gpuEvents 件" }

    $color = 'Yellow'
    if ($outcome -eq 'PASS') { $color = 'Green' } elseif ($outcome -eq 'CRASH' -or $outcome -eq 'HANG') { $color = 'Red' }
    Write-Host ("      → {0}（{1} 秒） {2}" -f $outcome, $seconds, $detail) -ForegroundColor $color
    if ($seen) { Write-Host ("        結果発表の条件: {0}" -f $seen) -ForegroundColor DarkGray }

    # 起動（読み込み画面）の途中で進まなくなった回は、1 回だけやり直す。
    $startupStuck = ($outcome -eq 'STUCK' -and $null -ne $status -and ([string]$status.result) -match '^(startup_stalled|menu_not_ready|startup_failed)')
    # 筋書き（どちらが勝つか）が指定された回：結果発表まで行ったのに勝者が違えば、調べたい条件になっていない。
    $offScript = $false
    if ($null -ne $run.expect_winner -and $null -ne $trace.head -and "$($trace.head.winner)" -ne "$($run.expect_winner)") {
        $offScript = $true
        Write-Host ("        筋書きどおりに進みませんでした（勝者 {0}、ねらいは {1}）。" -f $trace.head.winner, $run.expect_winner) -ForegroundColor Yellow
    }
    # 期待（kit.json の expect）：pass＝落ちないはず、crash＝落ちるはず（直す前の描き方に戻した対照実験）。
    $verdict = ''
    if ($run.expect -and -not $offScript) {
        $failed = ($outcome -eq 'CRASH' -or $outcome -eq 'HANG')
        if ($run.expect -eq 'pass') {
            if ($outcome -eq 'PASS') { $verdict = '期待どおり（落ちない）' } elseif ($failed) { $verdict = '期待と違う（落ちた）' } else { $verdict = '判定できず' }
        } elseif ($run.expect -eq 'crash') {
            if ($failed) { $verdict = '期待どおり（直す前の描き方では落ちる）' } elseif ($outcome -eq 'PASS') { $verdict = '期待と違う（直す前の描き方でも落ちなかった）' } else { $verdict = '判定できず' }
        }
        if ($verdict) { Write-Host ("        判定: {0}" -f $verdict) -ForegroundColor Cyan }
    }
    $record = [ordered]@{
        number = $number; label = $label; title = $run.title; driver = [string]$run.driver; arguments = ($arguments -join ' ')
        outcome = $outcome; exit_code = $code; seconds = $seconds; detail = $detail; phase = $phase
        attempt = $attempt; startup_stuck = $startupStuck; seen = $seen
        expect = [string]$run.expect; verdict = $verdict; off_script = $offScript
        gpu_error_events = $gpuEvents
        trace_exists = $trace.exists; trace_ended = $trace.ended; last_beat = $trace.last_beat; last_elapsed = $trace.last_elapsed
        beats = ($trace.beats -join ','); pipes = $trace.pipes; head = $trace.head; status = $status
    }
    Write-Text (Join-Path $dir 'result.json') ($record | ConvertTo-Json -Depth 6)
    if ($outcome -eq 'CRASH' -or $outcome -eq 'HANG') { Start-Sleep -Seconds 12 } else { Start-Sleep -Seconds 4 }
    return $record
}

function Test-When($run, $done) {
    # "when": "" なら必ず走らせる。条件を ";" で並べると、全部が成り立つときだけ走らせる。
    #   crash:<label>,<label>   … そのどれかが落ちた（CRASH / HANG）
    #   nocrash:<label>,<label> … そのどれも落ちなかった（1 つも走っていなければ成り立たない）
    if (-not $run.when) { return $true }
    foreach ($condition in ([string]$run.when).Split(';')) {
        $parts = $condition.Split(':')
        if ($parts.Count -lt 2) { continue }
        $labels = $parts[1].Split(',')
        $earlier = @($done | Where-Object { $labels -contains $_.label })
        $failed = @($earlier | Where-Object { $_.outcome -eq 'CRASH' -or $_.outcome -eq 'HANG' })
        if ($parts[0] -eq 'crash' -and $failed.Count -eq 0) { return $false }
        if ($parts[0] -eq 'nocrash' -and ($earlier.Count -eq 0 -or $failed.Count -gt 0)) { return $false }
    }
    return $true
}

# ---------------------------------------------------------------- 手動の試験プレイ（-Manual）

function Invoke-Manual {
    $dir = Join-Path $results 'manual'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Install-Patch
    $old = Join-Path $logs 'finale_trace.log'
    if (Test-Path -LiteralPath $old) { Remove-Item -LiteralPath $old -Force }
    $arguments = @('--') + @($kit.manual_args)
    $started = Get-Date
    $info = New-Object System.Diagnostics.ProcessStartInfo
    $info.FileName = $exe
    $info.Arguments = ($arguments -join ' ')
    $info.WorkingDirectory = (Split-Path -Parent $exe)
    $info.UseShellExecute = $false
    # 異常終了の見張りは止める：落ちても、画質と安全レベルを変えさせない（調べたい条件のまま遊べる）。
    $info.EnvironmentVariables['TESTOPIA_CRASH_SENTINEL'] = '0'
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $info
    [void]$process.Start()
    $process.BeginOutputReadLine()
    $process.BeginErrorReadLine()
    $process.WaitForExit()
    $code = $process.ExitCode
    $seconds = [int]((Get-Date) - $started).TotalSeconds
    Start-Sleep -Seconds 2

    Copy-Logs $dir @('finale_trace.log', 'godot.log', 'hitches.log')
    $trace = Read-Trace (Join-Path $dir 'finale_trace.log')
    $gpuEvents = Get-GpuEventCount $started
    $seen = Get-Seen $trace.head
    $outcome = 'NO_CEREMONY'
    $detail = '結果発表まで進んでいません（結果発表の足あとがありません）'
    if ($trace.exists -and $trace.ended) {
        $outcome = 'PASS'
        $detail = '最後の結果発表は、最後まで動きました'
    } elseif ($trace.exists) {
        $outcome = 'CRASH'
        $detail = "結果発表の $($trace.last_elapsed) 秒あたりで止まりました（最後の合図: $($trace.last_beat)）"
    }
    if ($gpuEvents -gt 0) { $detail += "、グラフィックドライバーのエラー記録 $gpuEvents 件" }
    $color = 'Yellow'
    if ($outcome -eq 'PASS') { $color = 'Green' } elseif ($outcome -eq 'CRASH') { $color = 'Red' }
    Write-Host ("      → {0}（{1} 秒） {2}" -f $outcome, $seconds, $detail) -ForegroundColor $color
    if ($seen) { Write-Host ("        結果発表の条件: {0}" -f $seen) -ForegroundColor DarkGray }
    $record = [ordered]@{
        number = 1; label = 'manual'; title = '手動の試験プレイ'; driver = ''; arguments = ($arguments -join ' ')
        outcome = $outcome; exit_code = $code; seconds = $seconds; detail = $detail; phase = 'manual'
        attempt = 1; startup_stuck = $false; seen = $seen
        gpu_error_events = $gpuEvents
        trace_exists = $trace.exists; trace_ended = $trace.ended; last_beat = $trace.last_beat; last_elapsed = $trace.last_elapsed
        beats = ($trace.beats -join ','); pipes = $trace.pipes; head = $trace.head; status = $null
    }
    Write-Text (Join-Path $dir 'result.json') ($record | ConvertTo-Json -Depth 6)
    return $record
}

# ---------------------------------------------------------------- 実行

$runs = @($kit.runs)
if ($Only -ne "") {
    $wanted = $Only.Split(',')
    $runs = @($runs | Where-Object { $wanted -contains $_.label })
    foreach ($run in $runs) { $run.when = "" }
}
$done = @()
try {
    if ($Manual) {
        Say "TESTOPIA 手動の試験プレイ（テスト版 $($kit.version)）"
        Say "ゲーム: $exe"
        foreach ($line in @($kit.manual_intro)) { Say $line }
        Say "ゲームが落ちても、自分で閉じても、そのあとでこのウィンドウが記録をまとめます。このウィンドウは閉じないでください。"
        Say "（この試験プレイの戦績や設定の変更は残りません）"
        $done += (Invoke-Manual)
    } else {
        Say "TESTOPIA 結果発表の自動診断（テスト版 $($kit.version)）"
        Say "ゲーム: $exe"
        Say "最大 $($runs.Count) 回、ゲームが自動で起動して 2 人プレイを進めます（1 回 2～3 分）。"
        Say "終わるまで、この PC のマウスとキーボードには触らないでください。途中でやめるときは、このウィンドウで Ctrl+C を押します。"
        $number = 0
        foreach ($run in $runs) {
            if (-not (Test-When $run $done)) { continue }
            $number += 1
            $attempt = 1
            $record = Invoke-Run $run $number $runs.Count $attempt
            $done += $record
            if ($record.startup_stuck) {
                Say "      起動の途中で進まなくなったので、同じ条件をもう一度だけ試します。"
                $attempt += 1
                $record = Invoke-Run $run $number $runs.Count $attempt
                $done += $record
            }
            # 筋書きどおりに進まなかった回（勝者が違う）は、調べたい条件になっていないので、2 回までやり直す。
            $again = 0
            while ($record.off_script -and $again -lt 2) {
                Say "      筋書きどおりに進まなかったので、同じ条件をもう一度試します。"
                $again += 1
                $attempt += 1
                $record = Invoke-Run $run $number $runs.Count $attempt
                $done += $record
            }
        }
    }
} finally {
    Say ""
    Say "ゲームのデータを、診断の前の状態に戻しています…"
    Get-Process -Name 'TESTOPIA' -ErrorAction SilentlyContinue | ForEach-Object { try { $_.Kill() } catch {} }
    Start-Sleep -Seconds 1
    Restore-UserData $backup
    Stop-KeepAwake
}

# ---------------------------------------------------------------- まとめ

$system = Join-Path $results 'system'
New-Item -ItemType Directory -Force -Path $system | Out-Null
try { Get-CimInstance Win32_VideoController | Select-Object Name, DriverVersion, DriverDate, AdapterRAM, VideoProcessor, CurrentHorizontalResolution, CurrentVerticalResolution, CurrentRefreshRate | Format-List | Out-File (Join-Path $system 'gpu.txt') -Encoding utf8 } catch {}
try { & nvidia-smi 2>&1 | Out-File (Join-Path $system 'nvidia_smi.txt') -Encoding utf8 } catch {}
try {
    Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'nvlddmkm' } -MaxEvents 40 -ErrorAction Stop | ForEach-Object {
        "{0:yyyy-MM-dd HH:mm:ss}  Id {1}  {2}" -f $_.TimeCreated, $_.Id, (($_.Properties | ForEach-Object { "$($_.Value)" }) -join ' | ')
    } | Out-File (Join-Path $system 'gpu_driver_events.txt') -Encoding utf8
} catch {}
try {
    Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Application Error', 'Application Hang', 'Windows Error Reporting' } -MaxEvents 200 -ErrorAction Stop |
        Where-Object { $_.Message -match 'TESTOPIA' } | Select-Object -First 30 | ForEach-Object {
            "{0:yyyy-MM-dd HH:mm:ss}  {1} Id {2}`r`n{3}`r`n" -f $_.TimeCreated, $_.ProviderName, $_.Id, $_.Message
        } | Out-File (Join-Path $system 'app_events.txt') -Encoding utf8
} catch {}
$safety = Join-Path $logs 'finale_safety.json'
if (Test-Path -LiteralPath $safety) { Copy-Item -LiteralPath $safety -Destination (Join-Path $system 'finale_safety.json') -Force }
Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction SilentlyContinue

# やり直した条件は、最後の回だけを数える（前の回には superseded の印をつける）。
$lastOf = @{}
for ($i = 0; $i -lt $done.Count; $i++) { $lastOf[[string]$done[$i].label] = $i }
for ($i = 0; $i -lt $done.Count; $i++) { $done[$i]['superseded'] = ($lastOf[[string]$done[$i].label] -ne $i) }
$final = @($done | Where-Object { -not $_.superseded })

$kind = '自動診断'
if ($Manual) { $kind = '手動の試験プレイ' }
Write-Text (Join-Path $results 'summary.json') (@{ kit = $kit.version; game = $exe; manual = [bool]$Manual; runs = $done } | ConvertTo-Json -Depth 8)
$lines = @("TESTOPIA 結果発表の$kind（テスト版 $($kit.version)）  $stamp", "")
foreach ($record in $done) {
    $lines += ("{0,-6} {1,-22} {2,4} 秒  {3}  [{4}]" -f $record.outcome, $record.label, $record.seconds, $record.title, $record.detail)
    if ($record.seen) { $lines += ("       結果発表の条件: {0}" -f $record.seen) }
    if ($record.off_script) {
        $lines += "       筋書きどおりに進まなかった回（この回は数えません）"
    } elseif ($record.superseded) {
        $lines += "       やり直した回（この回は数えません）"
    } elseif ($record.verdict) {
        $lines += ("       判定: {0}" -f $record.verdict)
    }
}
# 期待のある条件だけで、全体の結論を出す。条件ごとに最後の回だけを見て、判定できなかった条件は別に数える。
$expected = @($final | Where-Object { $_.expect })
$judged = @($expected | Where-Object { $_.verdict -like '期待*' })
$unjudged = @($expected | Where-Object { -not ($_.verdict -like '期待*') })
$asExpected = @($judged | Where-Object { $_.verdict -like '期待どおり*' })
$fixedBroken = @($judged | Where-Object { $_.expect -eq 'pass' -and $_.verdict -like '期待と違う*' })
$controlQuiet = @($judged | Where-Object { $_.expect -eq 'crash' -and $_.verdict -like '期待と違う*' })
$controlCrashed = @($judged | Where-Object { $_.expect -eq 'crash' -and $_.verdict -like '期待どおり*' })
$conclusion = @()
if ($expected.Count -gt 0) {
    $conclusion += ("判定できた {0} 条件のうち、期待どおりが {1} 条件。" -f $judged.Count, $asExpected.Count)
    if ($fixedBroken.Count -gt 0) {
        $conclusion += ("直した版でも落ちた条件があります（{0}）。まだ直っていません。" -f (($fixedBroken | ForEach-Object { $_.label }) -join ', '))
    } elseif ($controlQuiet.Count -gt 0) {
        $conclusion += ("直した版は落ちませんでしたが、直す前の描き方に戻した条件（{0}）もこの PC では落ちませんでした。原因がこの PC でも同じかは、まだ言い切れません。" -f (($controlQuiet | ForEach-Object { $_.label }) -join ', '))
    } elseif ($judged.Count -gt 0 -and $controlCrashed.Count -gt 0) {
        $conclusion += "直した版は落ちず、直す前の描き方に戻した条件だけが落ちました。この PC でも原因は同じで、直っています。"
    } elseif ($judged.Count -gt 0) {
        $conclusion += "直した版は落ちませんでした。"
    }
    if ($unjudged.Count -gt 0) {
        $conclusion += ("判定できなかった条件があります（{0}）。" -f (($unjudged | ForEach-Object { $_.label }) -join ', '))
    }
    $lines += ""
    $lines += $conclusion
}
$crashed = @($done | Where-Object { $_.outcome -eq 'CRASH' -or $_.outcome -eq 'HANG' })
Write-Text (Join-Path $results 'summary.txt') ($lines -join "`r`n")

Say ""
Say "==================== 結果 ===================="
foreach ($record in $done) {
    $color = 'Yellow'
    if ($record.outcome -eq 'PASS') { $color = 'Green' } elseif ($record.outcome -eq 'CRASH' -or $record.outcome -eq 'HANG') { $color = 'Red' }
    Write-Host ("{0,-6} {1,-22} {2}" -f $record.outcome, $record.label, $record.title) -ForegroundColor $color
    if ($record.off_script) {
        Write-Host "       筋書きどおりに進まなかった回（数えません）" -ForegroundColor DarkGray
    } elseif ($record.superseded) {
        Write-Host "       やり直した回（数えません）" -ForegroundColor DarkGray
    } elseif ($record.verdict) {
        Write-Host ("       判定: {0}" -f $record.verdict) -ForegroundColor Cyan
    }
}
if ($conclusion.Count -gt 0) {
    Say ""
    foreach ($line in $conclusion) { Say $line }
}
if (-not $Manual -and $Only -eq "") {
    Say ""
    Say "記録を送ったあと、同じフォルダの「2_manual_play.bat」で、いつものように手で遊んで試してください（README_JP.txt の「手動の試験プレイ」）。"
}
if (-not $NoZip) {
    $zipName = 'testopia_diag_results.zip'
    if ($Manual) { $zipName = 'testopia_manual_results.zip' }
    $zip = Join-Path $here $zipName
    if (Test-Path -LiteralPath $zip) { Remove-Item -LiteralPath $zip -Force }
    Compress-Archive -Path (Join-Path $results '*') -DestinationPath $zip
    Say ""
    Say "記録をまとめました: $zip"
    Say "このファイルを送ってください。"
}
exit 0
