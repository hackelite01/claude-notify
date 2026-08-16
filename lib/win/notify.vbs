' claude-notify - PowerShell-FREE desktop notification for Windows (WSH).
' Shows an auto-dismissing information popup. Works on all editions (including
' Home) without PowerShell. Usage: wscript //B notify.vbs "Title" "Message"
On Error Resume Next
Dim sh, title, msg
Set sh = CreateObject("WScript.Shell")
title = "Claude Code"
msg = "Notification"
If WScript.Arguments.Count >= 1 Then title = WScript.Arguments(0)
If WScript.Arguments.Count >= 2 Then msg = WScript.Arguments(1)
' Popup(text, secondsToWait, title, type). 64 = Information icon. Auto-closes.
sh.Popup msg, 5, title, 64
WScript.Quit 0
