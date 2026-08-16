<#
  claude-notify — remove local config/sounds/logs (Windows).
  Does NOT uninstall the plugin from Claude Code — use:
    /plugin uninstall claude-notify@claude-notify-marketplace
#>
[CmdletBinding()]
param([switch]$Force)

$data = Join-Path $env:APPDATA 'claude-notify'
if (-not (Test-Path $data)) {
    Write-Host "No claude-notify data directory found. Nothing to remove."
    return
}

# Remove our per-user PATH entry (HKCU) if present.
try {
    $shim = Join-Path $data 'bin'
    $cur = [Environment]::GetEnvironmentVariable('Path', 'User')
    if ($cur) {
        $kept = ($cur -split ';' | Where-Object { $_ -and ($_.TrimEnd('\') -ne $shim.TrimEnd('\')) }) -join ';'
        if ($kept -ne $cur) {
            [Environment]::SetEnvironmentVariable('Path', $kept, 'User')
            Write-Host "Removed claude-notify from your user PATH."
        }
    }
} catch {}

Write-Host "This will delete your claude-notify config, custom sounds, and logs:"
Write-Host "  $data"
Write-Host ""
$ok = $Force
if (-not $ok) {
    $ans = Read-Host "Continue? [y/N]"
    $ok = ($ans -match '^(y|yes)$')
}
if ($ok) {
    Remove-Item -Recurse -Force $data
    Write-Host "[x] Removed $data"
} else {
    Write-Host "Cancelled."
}

Write-Host ""
Write-Host "Reminder: also uninstall the plugin in Claude Code:"
Write-Host "  /plugin uninstall claude-notify@claude-notify-marketplace"
