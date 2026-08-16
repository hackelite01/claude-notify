<#
  claude-notify — Windows CLI entry (fallback).

  The authoritative, full-featured CLI is the POSIX shell implementation
  (lib/sh/cli.sh), which runs under Git Bash on Windows too. To avoid two CLIs
  drifting out of sync, this script simply forwards to it via Git Bash.

  This path is only reached when someone runs the .ps1 directly or when
  bin/claude-notify.cmd can't find Git Bash. Git Bash is required anyway, because
  the plugin's hooks invoke `sh`.
#>
[CmdletBinding()]
param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Args)

$root = Split-Path -Parent $PSScriptRoot

# Locate Git Bash (NOT WSL's bash, which can't see Windows drive paths).
$bash = $null
foreach ($p in @(
        "$env:ProgramFiles\Git\bin\bash.exe",
        "${env:ProgramFiles(x86)}\Git\bin\bash.exe",
        "$env:LOCALAPPDATA\Programs\Git\bin\bash.exe")) {
    if ($p -and (Test-Path $p)) { $bash = $p; break }
}
if (-not $bash) {
    $c = Get-Command bash -ErrorAction SilentlyContinue
    if ($c -and $c.Source -notmatch '\\System32\\') { $bash = $c.Source }
}

if ($bash) {
    $shcli = ($root -replace '\\', '/') + '/bin/claude-notify'
    if ($Args) { & $bash $shcli @Args } else { & $bash $shcli }
    exit $LASTEXITCODE
}

Write-Host 'claude-notify: Git Bash is required to run the CLI on Windows.'
Write-Host '(Claude Code also needs Git Bash for this plugin''s hooks.)'
Write-Host 'Install Git for Windows: https://git-scm.com/download/win'
exit 1
