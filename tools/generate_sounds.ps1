<#
.SYNOPSIS
    Generates the bundled notification chimes for claude-notify as 16-bit PCM WAV files.

.DESCRIPTION
    Every bundled sound is an ORIGINAL work synthesized from pure sine partials with a
    short attack + exponential decay envelope. No third-party or copyrighted audio is used,
    so the output can be released into the public domain (CC0). WAV/PCM is chosen because it
    plays on every supported backend (PowerShell SoundPlayer/MediaPlayer, macOS afplay,
    Linux aplay/paplay) with no codec dependency.

    Re-run this any time to regenerate the sounds/ tree. It is deterministic.

.NOTES
    Output: <repo>/sounds/**.wav
#>

[CmdletBinding()]
param(
    [string]$OutRoot = (Join-Path (Split-Path -Parent $PSScriptRoot) 'sounds')
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$SampleRate = 44100
$BitsPerSample = 16
$Channels = 1

# Equal-tempered note frequencies (Hz)
$Note = @{
    'C4' = 261.63; 'E4' = 329.63; 'G4' = 392.00; 'B4' = 493.88
    'C5' = 523.25; 'D5' = 587.33; 'E5' = 659.25; 'G5' = 783.99; 'A5' = 880.00
    'C6' = 1046.50; 'E6' = 1318.51; 'G6' = 1567.98
}

function New-Buffer([double]$Seconds) {
    # ,(...) wraps the array so the function returns it intact instead of unrolling it.
    return , (New-Object 'double[]' ([int]($SampleRate * $Seconds)))
}

# Add a single enveloped sine partial into the float buffer.
#   onset   - start time in seconds
#   freq    - frequency in Hz
#   dur     - note duration in seconds
#   amp     - peak amplitude (0..1)
#   attack  - linear fade-in seconds (prevents clicks)
#   tau     - exponential decay time-constant seconds
function Add-Tone([double[]]$Buf, [double]$Onset, [double]$Freq, [double]$Dur, [double]$Amp, [double]$Attack, [double]$Tau) {
    $start = [int]($Onset * $SampleRate)
    $len = [int]($Dur * $SampleRate)
    $twoPiF = 2.0 * [Math]::PI * $Freq
    for ($i = 0; $i -lt $len; $i++) {
        $idx = $start + $i
        if ($idx -lt 0 -or $idx -ge $Buf.Length) { continue }
        $t = $i / [double]$SampleRate
        $env = if ($t -lt $Attack) { $t / $Attack } else { [Math]::Exp(-($t - $Attack) / $Tau) }
        $Buf[$idx] += $Amp * $env * [Math]::Sin($twoPiF * $t)
    }
}

# Normalize to a safe peak and write a mono 16-bit PCM WAV.
function Write-Wav([double[]]$Buf, [string]$Path, [double]$Peak = 0.72) {
    $max = 0.0
    foreach ($s in $Buf) { $a = [Math]::Abs($s); if ($a -gt $max) { $max = $a } }
    $scale = if ($max -gt 0) { ($Peak * 32767.0) / $max } else { 0.0 }

    $dir = Split-Path -Parent $Path
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }

    $dataBytes = $Buf.Length * 2
    $fs = [System.IO.File]::Create($Path)
    $bw = New-Object System.IO.BinaryWriter($fs)
    try {
        $byteRate = $SampleRate * $Channels * ($BitsPerSample / 8)
        $blockAlign = $Channels * ($BitsPerSample / 8)
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('RIFF'))
        $bw.Write([int32](36 + $dataBytes))
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('WAVE'))
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('fmt '))
        $bw.Write([int32]16)                 # PCM header size
        $bw.Write([int16]1)                  # audio format = PCM
        $bw.Write([int16]$Channels)
        $bw.Write([int32]$SampleRate)
        $bw.Write([int32]$byteRate)
        $bw.Write([int16]$blockAlign)
        $bw.Write([int16]$BitsPerSample)
        $bw.Write([System.Text.Encoding]::ASCII.GetBytes('data'))
        $bw.Write([int32]$dataBytes)
        foreach ($s in $Buf) {
            $v = [int]([Math]::Round($s * $scale))
            if ($v -gt 32767) { $v = 32767 } elseif ($v -lt -32768) { $v = -32768 }
            $bw.Write([int16]$v)
        }
    } finally {
        $bw.Flush(); $bw.Dispose(); $fs.Dispose()
    }
    Write-Host ("  wrote {0} ({1:N1} KB)" -f $Path, ((Get-Item $Path).Length / 1KB))
}

Write-Host "Generating claude-notify chimes into $OutRoot"

# --- default: warm C-major triad -------------------------------------------------
$b = (New-Buffer 0.65)
Add-Tone $b 0.0 $Note.C5 0.65 0.9 0.006 0.28
Add-Tone $b 0.0 $Note.E5 0.65 0.7 0.006 0.28
Add-Tone $b 0.0 $Note.G5 0.65 0.7 0.006 0.28
Write-Wav $b (Join-Path $OutRoot 'default.wav')

# --- complete/success: rising major arpeggio ------------------------------------
$b = (New-Buffer 0.8)
Add-Tone $b 0.00 $Note.C5 0.7 0.9 0.005 0.30
Add-Tone $b 0.09 $Note.E5 0.6 0.9 0.005 0.30
Add-Tone $b 0.18 $Note.G5 0.5 0.9 0.005 0.30
Add-Tone $b 0.27 $Note.C6 0.5 1.0 0.005 0.35
Write-Wav $b (Join-Path $OutRoot 'complete/success.wav')

# --- complete/victory: two-chord fanfare ----------------------------------------
$b = (New-Buffer 1.0)
Add-Tone $b 0.00 $Note.C5 0.5 0.8 0.005 0.22
Add-Tone $b 0.00 $Note.E5 0.5 0.7 0.005 0.22
Add-Tone $b 0.00 $Note.G5 0.5 0.7 0.005 0.22
Add-Tone $b 0.20 $Note.C6 0.8 0.9 0.005 0.40
Add-Tone $b 0.20 $Note.E6 0.8 0.7 0.005 0.40
Add-Tone $b 0.20 $Note.G6 0.8 0.6 0.005 0.40
Write-Wav $b (Join-Path $OutRoot 'complete/victory.wav')

# --- complete/chill: soft Cmaj7 pad ---------------------------------------------
$b = (New-Buffer 1.3)
Add-Tone $b 0.0 $Note.C4 1.3 0.8 0.05 0.65
Add-Tone $b 0.0 $Note.E4 1.3 0.6 0.06 0.65
Add-Tone $b 0.0 $Note.G4 1.3 0.6 0.07 0.65
Add-Tone $b 0.0 $Note.B4 1.3 0.5 0.08 0.65
Write-Wav $b (Join-Path $OutRoot 'complete/chill.wav')

# --- attention/attention: gentle two-tone rising ding ---------------------------
$b = (New-Buffer 0.55)
Add-Tone $b 0.00 $Note.E6 0.35 0.85 0.005 0.16
Add-Tone $b 0.14 $Note.G6 0.40 0.90 0.005 0.18
Write-Wav $b (Join-Path $OutRoot 'attention/attention.wav')

# --- attention/notification: single soft bell -----------------------------------
$b = (New-Buffer 0.55)
Add-Tone $b 0.0 $Note.A5 0.55 0.9 0.005 0.22
Add-Tone $b 0.0 ($Note.A5 * 2.0) 0.55 0.25 0.005 0.14
Write-Wav $b (Join-Path $OutRoot 'attention/notification.wav')

# --- attention/alert: three quick pulses ----------------------------------------
$b = (New-Buffer 0.5)
Add-Tone $b 0.00 $Note.A5 0.10 0.9 0.004 0.05
Add-Tone $b 0.13 $Note.A5 0.10 0.9 0.004 0.05
Add-Tone $b 0.26 $Note.A5 0.12 0.9 0.004 0.06
Write-Wav $b (Join-Path $OutRoot 'attention/alert.wav')

# --- error: descending low two-tone ---------------------------------------------
$b = (New-Buffer 0.65)
Add-Tone $b 0.00 $Note.G5 0.35 0.85 0.005 0.16
Add-Tone $b 0.16 $Note.D5 0.45 0.90 0.005 0.22
Write-Wav $b (Join-Path $OutRoot 'error/error.wav')

Write-Host "Done."
