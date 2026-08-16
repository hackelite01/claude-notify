# claude-notify — audio spawn/stop helpers (Windows). Dot-sourced after Common.ps1.

# Spawn the player as a detached hidden process. Returns its PID (or $null).
function Cn-SpawnPlayer($path, $volume, $maxSeconds, $fade) {
    if ($env:CLAUDE_NOTIFY_DRYRUN) {
        Cn-Log 'INFO' "DRYRUN play file=$path volume=$volume max=${maxSeconds}s fade=$fade"
        return $null
    }
    if (-not (Test-Path -LiteralPath $path)) {
        Cn-Log 'WARN' "audio: file not found: $path"
        return $null
    }
    $player = Join-Path $script:PsLibDir 'Player.ps1'
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-Sta', '-WindowStyle', 'Hidden',
        '-File', $player, '-Path', $path, '-Volume', $volume, '-MaxSeconds', $maxSeconds)
    if ($fade) { $argList += '-Fade' }
    try {
        $p = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden -PassThru
        Cn-Log 'INFO' "PLAYBACK backend=MediaPlayer volume=${volume}% max=${maxSeconds}s pid=$($p.Id) file=$path"
        return $p.Id
    } catch {
        Cn-Log 'WARN' "audio: failed to start player ($($_.Exception.Message))"
        return $null
    }
}

function Cn-PlayerAlive {
    if (-not (Test-Path $script:PidFile)) { return $false }
    $id = (Get-Content -Raw $script:PidFile -ErrorAction SilentlyContinue).Trim()
    if (-not $id) { return $false }
    return [bool](Get-Process -Id ([int]$id) -ErrorAction SilentlyContinue)
}

function Cn-StopCurrent {
    if (-not (Test-Path $script:PidFile)) { return }
    $id = (Get-Content -Raw $script:PidFile -ErrorAction SilentlyContinue).Trim()
    if ($id) {
        try { Stop-Process -Id ([int]$id) -Force -ErrorAction SilentlyContinue; Cn-Log 'INFO' "PLAYBACK stopped pid=$id" } catch {}
    }
    Remove-Item -Force $script:PidFile -ErrorAction SilentlyContinue
}
