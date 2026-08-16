' claude-notify - PowerShell-FREE audio player for Windows (Windows Script Host).
'
' Plays an audio file using the Windows Media Player COM object (WMPlayer.OCX),
' which is present on typical Windows installs and does NOT require PowerShell.
' Supports per-playback volume (0-100, never touches system volume) and a maximum
' duration. Runs via:  cscript //nologo //B player.vbs <file> <volume> <maxSeconds>
'
' All errors are swallowed so a failed sound can never surface an error.

Option Explicit
On Error Resume Next

Dim args, f, vol, maxs
Set args = WScript.Arguments
If args.Count < 1 Then WScript.Quit 0
f = args(0)
vol = 70
maxs = 8
If args.Count >= 2 Then vol = CInt(args(1))
If args.Count >= 3 Then maxs = CDbl(args(2))
If vol < 0 Then vol = 0
If vol > 100 Then vol = 100

Dim wmp
Set wmp = CreateObject("WMPlayer.OCX")
If Err.Number <> 0 Then WScript.Quit 0   ' WMP COM unavailable -> caller falls back

wmp.settings.autoStart = True
wmp.settings.volume = vol
wmp.URL = f

' Wait (bounded) for playback to actually begin. playState 3 = Playing.
Dim waited
waited = 0
Do While wmp.playState <> 3 And waited < 3000
    WScript.Sleep 50
    waited = waited + 50
Loop

' Determine how long to play: min(clip length, maxSeconds).
Dim playMs, dur
playMs = maxs * 1000
dur = 0
dur = wmp.currentMedia.duration      ' seconds (may be 0 if unknown)
If dur > 0 And (dur * 1000) < playMs Then playMs = dur * 1000

Dim elapsed
elapsed = 0
Do While elapsed < playMs
    If wmp.playState <> 3 And wmp.playState <> 9 And elapsed > 200 Then Exit Do  ' stopped/ended
    WScript.Sleep 50
    elapsed = elapsed + 50
Loop

wmp.controls.stop
Set wmp = Nothing
WScript.Quit 0
