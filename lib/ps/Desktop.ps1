# claude-notify — native desktop notification (Windows). Dot-sourced after Common.ps1.
#
# Uses a NotifyIcon balloon tip (System.Windows.Forms), which is built into the .NET
# Framework shipped with Windows 10/11 — no BurntToast or other module required.
# Runs in a short-lived hidden helper process so the worker is never blocked.

function Cn-DesktopNotify($title, $message) {
    if ($env:CLAUDE_NOTIFY_DRYRUN) {
        Cn-Log 'INFO' "DRYRUN desktop-notify title=`"$title`" msg=`"$message`""
        return
    }
    $script = @"
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
`$ni = New-Object System.Windows.Forms.NotifyIcon
`$ni.Icon = [System.Drawing.SystemIcons]::Information
`$ni.Visible = `$true
`$ni.BalloonTipTitle = '$($title -replace "'","''")'
`$ni.BalloonTipText  = '$($message -replace "'","''")'
`$ni.ShowBalloonTip(5000)
Start-Sleep -Seconds 5
`$ni.Dispose()
"@
    try {
        $bytes = [System.Text.Encoding]::Unicode.GetBytes($script)
        $enc = [Convert]::ToBase64String($bytes)
        Start-Process -FilePath 'powershell.exe' `
            -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-EncodedCommand', $enc) `
            -WindowStyle Hidden | Out-Null
        Cn-Log 'INFO' 'DESKTOP shown (NotifyIcon balloon)'
    } catch {
        Cn-Log 'WARN' "desktop: failed to show notification ($($_.Exception.Message))"
    }
}
