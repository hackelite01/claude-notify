<#
  claude-notify — audio player process (Windows).

  Runs as its own hidden process so playback never blocks Claude Code and so a
  later notification can stop it (by killing this process). Uses WPF MediaPlayer
  (mp3/wav/m4a/aac/wma via Media Foundation, present on Windows 10/11) with a
  System.Media.SoundPlayer fallback for WAV. Per-playback volume only — the
  system master volume is never changed.

  This script deliberately swallows all errors: a failed sound must never surface.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [int]$Volume = 70,
    [double]$MaxSeconds = 8,
    [switch]$Fade
)

$ErrorActionPreference = 'Stop'
$vol = [Math]::Max(0, [Math]::Min(100, $Volume)) / 100.0
$maxMs = [Math]::Max(200, $MaxSeconds * 1000)

function Play-WithMediaPlayer {
    Add-Type -AssemblyName PresentationCore -ErrorAction Stop
    $mp = New-Object System.Windows.Media.MediaPlayer
    try {
        $mp.Volume = $vol
        $mp.Open([System.Uri]$Path)
        $mp.Play()

        # Wait (bounded) for the media to open so NaturalDuration is known.
        $waited = 0
        while (-not $mp.NaturalDuration.HasTimeSpan -and $waited -lt 3000) {
            Start-Sleep -Milliseconds 20; $waited += 20
        }
        $clipMs = if ($mp.NaturalDuration.HasTimeSpan) { $mp.NaturalDuration.TimeSpan.TotalMilliseconds } else { $maxMs }
        $playMs = [Math]::Min($clipMs, $maxMs)

        $fadeMs = 0
        if ($Fade) { $fadeMs = [Math]::Min(500, [Math]::Max(0, $playMs * 0.25)) }
        $fadeStart = $playMs - $fadeMs

        $elapsed = 0; $step = 25
        while ($elapsed -lt $playMs) {
            Start-Sleep -Milliseconds $step
            $elapsed += $step
            if ($Fade -and $fadeMs -gt 0 -and $elapsed -ge $fadeStart) {
                $remain = [Math]::Max(0, $playMs - $elapsed)
                $mp.Volume = $vol * ($remain / $fadeMs)
            }
        }
        $mp.Stop(); $mp.Close()
        return $true
    } catch {
        try { $mp.Close() } catch {}
        throw
    }
}

function Play-WithSoundPlayer {
    # WAV only, no volume control — last-resort fallback.
    if ([System.IO.Path]::GetExtension($Path).ToLower() -ne '.wav') { return $false }
    $sp = New-Object System.Media.SoundPlayer $Path
    $sp.Load()
    $sp.Play()   # async
    Start-Sleep -Milliseconds ([int][Math]::Min($maxMs, 4000))
    $sp.Stop()
    return $true
}

try {
    if (-not (Test-Path -LiteralPath $Path)) { exit 0 }
    try {
        [void](Play-WithMediaPlayer)
    } catch {
        try { [void](Play-WithSoundPlayer) } catch {}
    }
} catch {}
exit 0
