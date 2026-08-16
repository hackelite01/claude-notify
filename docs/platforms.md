# Supported Platforms & Known Limitations

## Support matrix

| Platform | Audio backend (built-in) | Volume | Max duration | Fade | Desktop notification |
| :--- | :--- | :---: | :---: | :---: | :--- |
| **Windows 10/11** | `cscript`+WMP (PowerShell-free) → PowerShell `MediaPlayer` → `cmd start` → bell | ✅ | ✅ | ⚠️ (PS backend) | ✅ WSH popup / balloon |
| **macOS** | `afplay` | ✅ | ✅ | ⚠️ best-effort | ✅ `osascript` |
| **Linux (PulseAudio/PipeWire)** | `paplay` / `pw-play` | ✅ | ✅ | ⚠️ | ✅ `notify-send` if present |
| **Linux (ALSA only)** | `aplay` | ❌ | ✅ | ❌ | ⚠️ only if `notify-send` present |
| **Linux (mp3 via mpg123)** | `mpg123` | ✅ | ✅ | ❌ | as above |
| **WSL** | as Linux (needs audio bridge to Windows) | varies | ✅ | ⚠️ | varies |

Everything runs the same regardless of the terminal: VS Code integrated
terminal, Windows Terminal, CMD, PowerShell, macOS Terminal, iTerm, GNOME
Terminal, Konsole, Alacritty, etc. The plugin is wired into Claude Code itself,
not the terminal.

## Format support by OS

| Format | Windows | macOS | Linux |
| :--- | :---: | :---: | :---: |
| `.wav` | ✅ | ✅ | ✅ (all backends) |
| `.mp3` | ✅ | ✅ | ✅ only via `mpg123`/`ffplay` |
| `.m4a` / `.aac` | ✅ | ✅ | via `ffplay` |
| `.ogg` | ⚠️ | ⚠️ | ✅ via `paplay`/`pw-play` |
| `.flac` | ⚠️ | ⚠️ | ✅ via `paplay`/`pw-play` |
| `.wma` | ✅ | ❌ | ❌ |

> The **bundled** sounds are all WAV, so they play on every platform with zero
> codec concerns. Use WAV for custom sounds if you want guaranteed portability.

## Known limitations

1. **Linux with no PulseAudio/PipeWire/ALSA player.** If none of
   `paplay`, `pw-play`, `ffplay`, `mpg123`, `aplay`, or `play` is installed,
   dependency-free playback is not possible. The plugin logs a warning
   (`no supported player found`) and stays silent — it never errors. On a
   desktop Linux install at least one of these is almost always present; on a
   minimal/headless box you may need one (e.g. `sudo apt install pulseaudio-utils`
   for `paplay`). This is documented rather than bundled to honor the
   zero-mandatory-dependency requirement.

2. **Per-app volume on ALSA-only Linux.** `aplay` has no volume control, so the
   `volume` setting is ignored there (playback still respects `max_play_seconds`).
   Use a PulseAudio/PipeWire player for volume control.

3. **Fade-out** is implemented precisely on Windows (MediaPlayer volume ramp).
   `afplay` and most Linux players can't ramp volume, so `fade_out` is a no-op
   there — the sound is simply cut at `max_play_seconds`. Keep bundled/short
   sounds and this is unnoticeable.

4. **Linux desktop notifications** require `notify-send` (libnotify), which most
   desktops ship but headless systems don't. Audio still plays; the desktop
   popup is skipped and logged.

5. **WSL audio** depends on your WSL audio setup (WSLg on Windows 11 provides
   PulseAudio; older setups may need PulseAudio bridging). If WSL has no working
   audio server, run Claude Code in native Windows instead.

6. **Headless one-shot `claude -p "…"` (print mode).** The `Stop` hook *fires*,
   but Claude Code exits within milliseconds and tears down its process tree, which
   can kill the detached audio worker before it starts playing. Notifications are
   designed for **interactive** sessions (where Claude Code stays running the whole
   time), and there they work reliably. For scripted/CI `-p` usage you generally
   don't want audio anyway; if you do, keep the terminal session alive or trigger
   `claude-notify test` yourself. This is inherent to one-shot mode, not a bug in
   the plugin — the same teardown would truncate any async hook.

7. **PowerShell is optional on Windows.** In locked-down/AD environments where
   PowerShell is blocked (Constrained Language Mode, AppLocker/WDAC, restrictive
   execution policy), the plugin still works: it plays via `cscript` + Windows
   Media Player (Windows Script Host) with no PowerShell at all. PowerShell is
   only used as one fallback in the chain, where it is available. If **both**
   PowerShell and WSH are disabled, it falls back to `cmd start` (opens the
   default handler) and, failing that, a console bell — it never goes fully
   silent without logging why. Run `claude-notify debug` to see the selected
   backend; the choice is cached in `state/win_backend` (delete it to re-probe).

8. **pwsh (PowerShell 7)** runs MTA by default and can't host WPF MediaPlayer
   reliably. Where the PowerShell backend is used, the plugin prefers Windows
   PowerShell (`powershell.exe`, always present on Windows 10/11) and passes
   `-Sta`. This is automatic; no action needed.

## Requirements

- Claude Code (recent version with plugin + hooks support).
- **Windows:** Windows 10/11 with Git Bash (Claude Code's default hook shell on
  Windows — normally already present) and **any one** of: Windows Script Host
  (`cscript`, default on), Windows PowerShell 5.1, or the `start` command.
  PowerShell is **not** required.
- **macOS:** any supported version (`afplay` is built in).
- **Linux:** a POSIX shell + `awk` (both standard) and one of the audio players
  listed above.
