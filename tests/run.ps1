<#
  claude-notify — Windows test suite.

  Exercises event handling, deduplication (cooldown), the task_complete debounce,
  config load/corruption/defaults, sound resolution, volume validation, and custom
  sound add/remove. Runs entirely in DRY-RUN mode (no audio) against a throwaway
  data dir, and asserts on the structured log.

  Run:  powershell -NoProfile -ExecutionPolicy Bypass -Sta -File tests\run.ps1
  Exit code 0 = all passed, 1 = failures.
#>
[CmdletBinding()]
param(
    [string]$PluginRoot,
    [string]$TestRoot
)

$ErrorActionPreference = 'Stop'
if (-not $PluginRoot) {
    $here = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $PSCommandPath }
    $PluginRoot = Split-Path -Parent $here
}
if (-not $TestRoot) { $TestRoot = Join-Path $env:TEMP ("cn-tests-" + $PID) }
$env:CLAUDE_PLUGIN_ROOT = $PluginRoot
$env:CLAUDE_NOTIFY_DRYRUN = '1'
$Notify = Join-Path $PluginRoot 'lib\ps\Notify.ps1'
$cli = Join-Path $PluginRoot 'bin\claude-notify.ps1'

$script:Pass = 0; $script:Fail = 0; $script:CaseNo = 0

function New-Home {
    $script:CaseNo++
    $h = Join-Path $TestRoot ("case{0:D2}" -f $script:CaseNo)
    New-Item -ItemType Directory -Force -Path $h | Out-Null
    $env:CLAUDE_NOTIFY_HOME = $h
    return $h
}

function Write-Config($HomeDir, $overrides) {
    $cfg = [ordered]@{
        version = 1; enabled = $true; mode = 'sound'; volume = 70; max_play_seconds = 8
        fade_out = $true; cooldown_ms = 1500; complete_debounce_ms = 700; overlap = 'replace'
        events = [ordered]@{ task_complete = 'success'; user_input_required = 'attention'; permission_required = 'attention'; error = 'alert' }
    }
    foreach ($k in $overrides.Keys) {
        if ($k -eq 'events') { foreach ($ek in $overrides.events.Keys) { $cfg.events[$ek] = $overrides.events[$ek] } }
        else { $cfg[$k] = $overrides[$k] }
    }
    ($cfg | ConvertTo-Json -Depth 6) | Set-Content -Path (Join-Path $HomeDir 'config.json') -Encoding UTF8
}

function Invoke-Worker($event) {
    & powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $Notify -Event $event | Out-Null
}

function Get-Log($HomeDir) {
    $f = Join-Path $HomeDir 'logs\notify.log'
    if (Test-Path $f) { return (Get-Content -Raw $f) } else { return '' }
}

function Assert($name, $cond) {
    if ($cond) { $script:Pass++; Write-Host ("  PASS  " + $name) -ForegroundColor Green }
    else { $script:Fail++; Write-Host ("  FAIL  " + $name) -ForegroundColor Red }
}

Write-Host "claude-notify Windows tests"
Write-Host "==========================="
Write-Host "plugin root: $PluginRoot"
Write-Host "test root:   $TestRoot`n"

# 1. First-run creates default config (CLI), and the worker plays task_complete.
$h = New-Home
& powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $cli status | Out-Null
Assert 'first-run creates default config' (Test-Path (Join-Path $h 'config.json'))
Invoke-Worker 'task_complete'
Assert 'task_complete plays (DRYRUN)' ((Get-Log $h) -match 'SOUND event=task_complete')
Assert 'playback is dry-run' ((Get-Log $h) -match 'DRYRUN play')

# 2. Disabled -> suppressed.
$h = New-Home; Write-Config $h @{ enabled = $false }
Invoke-Worker 'task_complete'
Assert 'disabled suppresses' ((Get-Log $h) -match 'SUPPRESS.*reason=disabled')

# 3. Silent mode -> suppressed.
$h = New-Home; Write-Config $h @{ mode = 'silent' }
Invoke-Worker 'permission_required'
Assert 'silent mode suppresses' ((Get-Log $h) -match 'SUPPRESS.*reason=silent-mode')

# 4. Cooldown suppresses an immediate duplicate (same priority).
$h = New-Home; Write-Config $h @{ complete_debounce_ms = 0; cooldown_ms = 5000 }
Invoke-Worker 'task_complete'
Invoke-Worker 'task_complete'
$log = Get-Log $h
Assert 'first complete plays' ($log -match 'SOUND event=task_complete')
Assert 'duplicate complete suppressed by cooldown' ($log -match 'SUPPRESS.*reason=cooldown')

# 5. Higher priority interrupts within cooldown (permission after complete).
$h = New-Home; Write-Config $h @{ complete_debounce_ms = 0; cooldown_ms = 5000 }
Invoke-Worker 'task_complete'
Invoke-Worker 'permission_required'
$log = Get-Log $h
Assert 'permission plays despite cooldown (higher priority)' ($log -match 'SOUND event=permission_required')

# 6. task_complete debounce: a permission that arrives during the debounce supersedes it.
$h = New-Home; Write-Config $h @{ complete_debounce_ms = 500; cooldown_ms = 0 }
$job = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Sta', '-File', $Notify, '-Event', 'task_complete')
Start-Sleep -Milliseconds 120
Invoke-Worker 'permission_required'
$job.WaitForExit(5000) | Out-Null
$log = Get-Log $h
Assert 'permission plays' ($log -match 'SOUND event=permission_required')
Assert 'task_complete superseded during debounce' ($log -match 'SUPPRESS event=task_complete reason=superseded')

# 7. Missing/invalid sound name falls back to bundled default (never null).
$h = New-Home; Write-Config $h @{ events = @{ task_complete = 'does-not-exist-xyz' } }
Invoke-Worker 'task_complete'
$log = Get-Log $h
Assert 'unknown sound resolves to fallback file' (($log -match 'file=.*default\.wav') -or ($log -match 'SOUND event=task_complete'))
Assert 'no unresolved error for missing name' (-not ($log -match 'SOUND unresolved'))

# 8. Corrupted config -> defaults, no crash.
$h = New-Home
'this is not valid json {{{' | Set-Content -Path (Join-Path $h 'config.json') -Encoding UTF8
Invoke-Worker 'task_complete'
$log = Get-Log $h
Assert 'corrupt config does not crash (still plays)' ($log -match 'SOUND event=task_complete')
Assert 'corrupt config logs a warning' ($log -match 'config parse failed')

# 9. Volume validation via CLI.
$h = New-Home
$cli = Join-Path $PluginRoot 'bin\claude-notify.ps1'
& powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $cli volume 150 | Out-Null
$cfg = Get-Content -Raw (Join-Path $h 'config.json') | ConvertFrom-Json
Assert 'volume 150 rejected (stays default 70)' ($cfg.volume -eq 70)
& powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $cli volume 40 | Out-Null
$cfg = Get-Content -Raw (Join-Path $h 'config.json') | ConvertFrom-Json
Assert 'volume 40 accepted' ($cfg.volume -eq 40)

# 10. Add / remove custom sound via CLI.
$h = New-Home
$src = Join-Path $PluginRoot 'sounds\default.wav'
& powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $cli add my-song $src | Out-Null
Assert 'custom sound added' (Test-Path (Join-Path $h 'sounds\my-song.wav'))
& powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $cli remove my-song | Out-Null
Assert 'custom sound removed' (-not (Test-Path (Join-Path $h 'sounds\my-song.wav')))

Write-Host "`n---------------------------"
Write-Host ("Passed: {0}  Failed: {1}" -f $script:Pass, $script:Fail)
if ($script:Fail -gt 0) { exit 1 } else { Write-Host 'ALL TESTS PASSED' -ForegroundColor Green; exit 0 }
