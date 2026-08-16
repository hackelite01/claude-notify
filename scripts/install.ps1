<#
  claude-notify — post-setup helper for Windows (optional).
  The plugin installs via Claude Code (/plugin install). This just creates the
  default config, optionally adds bin\ to your PATH, and offers a test.
#>
[CmdletBinding()]
param([switch]$AddToPath)

$root = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $root 'bin\claude-notify.ps1'

Write-Host "claude-notify setup helper"
Write-Host "=========================="
Write-Host ""

# Create default config.
& powershell -NoProfile -ExecutionPolicy Bypass -Sta -File $cli status | Out-Null
$data = Join-Path $env:APPDATA 'claude-notify'
Write-Host "- config directory: $data"

if ($AddToPath) {
    $bin = Join-Path $root 'bin'
    $cur = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($cur -notlike "*$bin*") {
        [Environment]::SetEnvironmentVariable('Path', ($cur.TrimEnd(';') + ';' + $bin), 'User')
        Write-Host "- added to your PATH (open a new terminal): $bin"
    } else {
        Write-Host "- already on PATH: $bin"
    }
} else {
    Write-Host ""
    Write-Host "To run 'claude-notify' from any terminal, re-run with -AddToPath, or add:"
    Write-Host ("  " + (Join-Path $root 'bin'))
}

Write-Host ""
Write-Host "Test it now with:"
Write-Host "  powershell -NoProfile -ExecutionPolicy Bypass -Sta -File `"$cli`" test"
Write-Host ""
Write-Host "Done. Notifications are active whenever Claude Code runs with the plugin enabled."
