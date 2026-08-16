' claude-notify - PowerShell-free text-to-speech for Windows (SAPI via WSH).
' Usage: cscript //nologo //B speak.vbs "text to speak" [volume 0-100]
On Error Resume Next
Dim v, txt, vol
If WScript.Arguments.Count < 1 Then WScript.Quit 0
txt = WScript.Arguments(0)
Set v = CreateObject("SAPI.SpVoice")
If Err.Number <> 0 Then WScript.Quit 0     ' SAPI unavailable -> silently skip
If WScript.Arguments.Count >= 2 Then
    vol = CInt(WScript.Arguments(1))
    If vol < 0 Then vol = 0
    If vol > 100 Then vol = 100
    v.Volume = vol
End If
v.Speak txt          ' synchronous; the caller runs this via //B in the background
WScript.Quit 0
