# claude-notify — common PowerShell library (Windows).
# Paths, config load/save (native JSON), logging, sound resolution.
# Dot-sourced by Notify.ps1 (worker) and bin/claude-notify.ps1 (CLI).
# Windows PowerShell 5.1 is built into Windows 10/11 — no install required.

Set-StrictMode -Version Latest

$script:CnVersion = '1.5.1'
$script:PsLibDir  = $PSScriptRoot

function Cn-PluginRoot {
    if ($env:CLAUDE_PLUGIN_ROOT -and (Test-Path (Join-Path $env:CLAUDE_PLUGIN_ROOT 'sounds'))) {
        return $env:CLAUDE_PLUGIN_ROOT
    }
    # lib/ps -> up two levels.
    return (Split-Path -Parent (Split-Path -Parent $script:PsLibDir))
}

function Cn-DataDir {
    if ($env:CLAUDE_NOTIFY_HOME) { return $env:CLAUDE_NOTIFY_HOME }
    if ($env:APPDATA) { return (Join-Path $env:APPDATA 'claude-notify') }
    return (Join-Path $HOME '.config\claude-notify')
}

function Cn-InitPaths {
    $script:PluginRoot      = Cn-PluginRoot
    $script:DataDir         = Cn-DataDir
    $script:ConfigFile      = Join-Path $script:DataDir 'config.json'
    $script:CustomSoundsDir = Join-Path $script:DataDir 'sounds'
    $script:LogDir          = Join-Path $script:DataDir 'logs'
    $script:LogFile         = Join-Path $script:LogDir  'notify.log'
    $script:StateDir        = Join-Path $script:DataDir 'state'
    $script:StateFile       = Join-Path $script:StateDir 'last.play'
    $script:PidFile         = Join-Path $script:StateDir 'player.pid'
}

function Cn-EnsureDirs {
    foreach ($d in @($script:DataDir, $script:CustomSoundsDir, $script:LogDir, $script:StateDir)) {
        if (-not (Test-Path $d)) { New-Item -ItemType Directory -Force -Path $d | Out-Null }
    }
}

function Cn-Log {
    param([string]$Level, [string]$Message)
    try {
        if (-not (Test-Path $script:LogDir)) { New-Item -ItemType Directory -Force -Path $script:LogDir | Out-Null }
        $ts = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        Add-Content -Path $script:LogFile -Value "[$ts] [$Level] $Message" -Encoding UTF8 -ErrorAction SilentlyContinue
    } catch {}
    if ($env:CLAUDE_NOTIFY_DEBUG) { Write-Host "[$Level] $Message" }
}

function Cn-NowMs { [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }

function Cn-DefaultConfig {
    [pscustomobject]@{
        version              = 1
        enabled              = $true
        mode                 = 'sound'
        volume               = 70
        max_play_seconds     = 8
        fade_out             = $true
        cooldown_ms          = 1500
        complete_debounce_ms = 700
        overlap              = 'replace'
        delay_seconds        = 1.0
        auto_path            = $true
        auto_update          = $true
        quiet_hours          = ''
        speak                = $false
        events               = [pscustomobject]@{
            task_complete       = 'success'
            user_input_required = 'attention'
            permission_required = 'attention'
            error               = 'alert'
        }
    }
}

function Cn-GetProp($obj, $name, $default) {
    if ($obj -and ($obj.PSObject.Properties.Name -contains $name) -and ($null -ne $obj.$name)) { return $obj.$name }
    return $default
}

function Cn-LoadConfig {
    $d = Cn-DefaultConfig
    if (-not (Test-Path $script:ConfigFile)) { return $d }
    try {
        $raw = Get-Content -Raw -Path $script:ConfigFile -ErrorAction Stop
        $j = $raw | ConvertFrom-Json -ErrorAction Stop
    } catch {
        Cn-Log 'WARN' "config parse failed; using defaults ($($_.Exception.Message))"
        return $d
    }
    $ev = Cn-GetProp $j 'events' $null
    [pscustomobject]@{
        version              = Cn-GetProp $j 'version' $d.version
        enabled              = [bool](Cn-GetProp $j 'enabled' $d.enabled)
        mode                 = [string](Cn-GetProp $j 'mode' $d.mode)
        volume               = [int](Cn-GetProp $j 'volume' $d.volume)
        max_play_seconds     = [int](Cn-GetProp $j 'max_play_seconds' $d.max_play_seconds)
        fade_out             = [bool](Cn-GetProp $j 'fade_out' $d.fade_out)
        cooldown_ms          = [int](Cn-GetProp $j 'cooldown_ms' $d.cooldown_ms)
        complete_debounce_ms = [int](Cn-GetProp $j 'complete_debounce_ms' $d.complete_debounce_ms)
        overlap              = [string](Cn-GetProp $j 'overlap' $d.overlap)
        delay_seconds        = [double](Cn-GetProp $j 'delay_seconds' $d.delay_seconds)
        auto_path            = [bool](Cn-GetProp $j 'auto_path' $d.auto_path)
        auto_update          = [bool](Cn-GetProp $j 'auto_update' $d.auto_update)
        quiet_hours          = [string](Cn-GetProp $j 'quiet_hours' $d.quiet_hours)
        speak                = [bool](Cn-GetProp $j 'speak' $d.speak)
        events               = [pscustomobject]@{
            task_complete       = [string](Cn-GetProp $ev 'task_complete'       $d.events.task_complete)
            user_input_required = [string](Cn-GetProp $ev 'user_input_required' $d.events.user_input_required)
            permission_required = [string](Cn-GetProp $ev 'permission_required' $d.events.permission_required)
            error               = [string](Cn-GetProp $ev 'error'               $d.events.error)
        }
    }
}

function Cn-SaveConfig($cfg) {
    Cn-EnsureDirs
    $tmp = "$script:ConfigFile.tmp"
    ($cfg | ConvertTo-Json -Depth 6) | Set-Content -Path $tmp -Encoding UTF8
    Move-Item -Force -Path $tmp -Destination $script:ConfigFile
}

function Cn-EventSoundName($cfg, $event) {
    switch ($event) {
        'task_complete'       { return $cfg.events.task_complete }
        'user_input_required' { return $cfg.events.user_input_required }
        'permission_required' { return $cfg.events.permission_required }
        'error'               { return $cfg.events.error }
        default               { return 'default' }
    }
}

function Cn-EventPriority($event) {
    switch ($event) {
        'permission_required' { return 3 }
        'user_input_required' { return 2 }
        'error'               { return 2 }
        'task_complete'       { return 1 }
        default               { return 1 }
    }
}

function Cn-EventMessage($event) {
    switch ($event) {
        'task_complete'       { return 'Task completed' }
        'user_input_required' { return 'Waiting for your input' }
        'permission_required' { return 'Permission required' }
        'error'               { return 'An error occurred' }
        default               { return 'Notification' }
    }
}

function Cn-ResolveSound($name) {
    if ([string]::IsNullOrWhiteSpace($name)) { $name = 'default' }
    if (Test-Path -LiteralPath $name -PathType Leaf) { return (Resolve-Path -LiteralPath $name).Path }
    foreach ($ext in @('wav','mp3','m4a','ogg','aac','flac','wma','aiff')) {
        $p = Join-Path $script:CustomSoundsDir "$name.$ext"
        if (Test-Path -LiteralPath $p) { return $p }
    }
    $hits = Get-ChildItem -Path $script:PluginRoot\sounds -Recurse -File -Filter "$name.*" -ErrorAction SilentlyContinue
    if ($hits) { return $hits[0].FullName }
    $def = Join-Path $script:PluginRoot 'sounds\default.wav'
    if (Test-Path $def) { return $def }
    return $null
}

function Cn-ListBuiltin {
    Get-ChildItem -Path $script:PluginRoot\sounds -Recurse -File -Filter '*.wav' -ErrorAction SilentlyContinue |
        ForEach-Object { $_.BaseName } | Sort-Object -Unique
}

function Cn-ListCustom {
    if (-not (Test-Path $script:CustomSoundsDir)) { return @() }
    Get-ChildItem -Path $script:CustomSoundsDir -File -ErrorAction SilentlyContinue |
        ForEach-Object { $_.BaseName } | Sort-Object -Unique
}
