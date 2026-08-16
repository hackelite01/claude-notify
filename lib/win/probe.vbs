' claude-notify - capability probe (Windows Script Host).
' Exits 0 if the Windows Media Player COM object can be created (so the VBScript
' player will work), 1 otherwise. Also exits non-zero / errors out if WSH itself
' is disabled by policy, which lets the caller fall back to another backend.
On Error Resume Next
Dim o
Set o = CreateObject("WMPlayer.OCX")
If Err.Number <> 0 Then WScript.Quit 1
Set o = Nothing
WScript.Quit 0
