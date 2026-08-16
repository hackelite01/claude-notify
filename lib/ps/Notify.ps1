<#
  claude-notify — notification worker (Windows).

  Launched (detached) by bin/notify with -Event <semantic event>:
    task_complete | user_input_required | permission_required | error

  Mirrors lib/sh/notify_worker.sh: gating, task_complete debounce, cooldown /
  duplicate suppression, overlap policy, sound resolution, non-blocking playback,
  optional desktop notification. ALWAYS exits 0 — audio problems never crash Claude.
#>
[CmdletBinding()]
param([string]$Event = 'task_complete')

try {
    . (Join-Path $PSScriptRoot 'Common.ps1')
    . (Join-Path $PSScriptRoot 'Audio.ps1')
    . (Join-Path $PSScriptRoot 'Desktop.ps1')

    Cn-InitPaths
    Cn-EnsureDirs
    $cfg = Cn-LoadConfig

    if (-not $cfg.enabled)      { Cn-Log 'INFO' "SUPPRESS event=$Event reason=disabled"; exit 0 }
    if ($cfg.mode -eq 'silent') { Cn-Log 'INFO' "SUPPRESS event=$Event reason=silent-mode"; exit 0 }

    $prio  = Cn-EventPriority $Event
    $sched = Cn-NowMs
    Cn-Log 'INFO' "EVENT event=$Event priority=$prio"

    function Read-State {
        if (-not (Test-Path $script:StateFile)) { return $null }
        $line = (Get-Content -Raw $script:StateFile -ErrorAction SilentlyContinue).Trim()
        if (-not $line) { return $null }
        $parts = $line -split '\s+'
        if ($parts.Count -lt 2) { return $null }
        return [pscustomobject]@{ ts = [int64]$parts[0]; prio = [int]$parts[1]; event = $(if ($parts.Count -ge 3) { $parts[2] } else { '' }) }
    }

    # --- task_complete debounce ---
    if ($Event -eq 'task_complete' -and $cfg.complete_debounce_ms -gt 0) {
        Start-Sleep -Milliseconds $cfg.complete_debounce_ms
        $st = Read-State
        if ($st -and $st.ts -ge $sched -and $st.prio -gt 1) {
            Cn-Log 'INFO' "SUPPRESS event=task_complete reason=superseded-by=$($st.event)"
            exit 0
        }
    }

    # --- cross-process lock ---
    $mtx = New-Object System.Threading.Mutex($false, 'Global\claude-notify-lock')
    $haveLock = $false
    try { $haveLock = $mtx.WaitOne(1000) } catch { $haveLock = $false }

    try {
        $now = Cn-NowMs
        $st = Read-State
        if ($st) {
            $delta = $now - $st.ts
            if ($delta -lt $cfg.cooldown_ms -and $prio -le $st.prio) {
                Cn-Log 'INFO' "SUPPRESS event=$Event reason=cooldown delta=${delta}ms window=$($cfg.cooldown_ms)ms prio=$prio<=$($st.prio)"
                exit 0
            }
        }
        "$now $prio $Event" | Set-Content -Path $script:StateFile -Encoding ASCII
    } finally {
        if ($haveLock) { $mtx.ReleaseMutex() }
        $mtx.Dispose()
    }

    # --- optional deliberate pre-play delay (never blocks Claude; detached worker) ---
    if ($cfg.delay_seconds -gt 0) {
        Cn-Log 'INFO' "DELAY waiting=$($cfg.delay_seconds)s event=$Event"
        Start-Sleep -Milliseconds ([int]($cfg.delay_seconds * 1000))
    }

    # --- overlap policy ---
    if (Cn-PlayerAlive) {
        switch ($cfg.overlap) {
            'ignore' { Cn-Log 'INFO' "SUPPRESS event=$Event reason=overlap-ignore"; exit 0 }
            'queue'  {
                $w = 0; $cap = ($cfg.max_play_seconds + 1) * 10
                while ((Cn-PlayerAlive) -and $w -lt $cap) { Start-Sleep -Milliseconds 100; $w++ }
            }
            default  { Cn-StopCurrent }
        }
    }

    # --- resolve + play ---
    $sname = Cn-EventSoundName $cfg $Event
    $sfile = Cn-ResolveSound $sname
    if (-not $sfile) { Cn-Log 'WARN' "SOUND unresolved name=$sname event=$Event"; exit 0 }
    Cn-Log 'INFO' "SOUND event=$Event name=$sname file=$sfile"

    $pid2 = Cn-SpawnPlayer $sfile $cfg.volume $cfg.max_play_seconds $cfg.fade_out
    if ($pid2) { "$pid2" | Set-Content -Path $script:PidFile -Encoding ASCII }

    if ($cfg.mode -eq 'sound-and-desktop') {
        Cn-DesktopNotify 'Claude Code' (Cn-EventMessage $Event)
    }
} catch {
    try { Cn-Log 'WARN' "worker error: $($_.Exception.Message)" } catch {}
}
exit 0
