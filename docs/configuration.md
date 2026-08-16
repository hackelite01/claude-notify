# Configuration Reference

All settings live in one JSON file in your user data directory:

- Windows: `%APPDATA%\claude-notify\config.json`
- macOS: `~/Library/Application Support/claude-notify/config.json`
- Linux: `${XDG_CONFIG_HOME:-~/.config}/claude-notify/config.json`

Run `claude-notify debug` to print the exact path on your machine. Prefer the CLI
over hand-editing so the file stays valid — but hand-editing is supported and
tolerated (a corrupt file falls back to defaults and logs a warning).

## Full schema

```json
{
  "version": 1,
  "enabled": true,
  "mode": "sound",
  "volume": 70,
  "max_play_seconds": 8,
  "fade_out": true,
  "cooldown_ms": 1500,
  "complete_debounce_ms": 300,
  "overlap": "replace",
  "delay_seconds": 1.0,
  "auto_path": true,
  "auto_update": true,
  "quiet_hours": "",
  "speak": false,
  "events": {
    "task_complete": "success",
    "user_input_required": "attention",
    "permission_required": "attention",
    "error": "alert"
  }
}
```

| Key | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `enabled` | bool | `true` | Master switch. `false` = no sounds at all. |
| `mode` | enum | `sound` | `sound`, `sound-and-desktop`, or `silent`. |
| `volume` | int 0–100 | `70` | Playback volume. **Never changes system volume.** |
| `max_play_seconds` | int | `8` | Long sounds/songs are truncated to this. |
| `fade_out` | bool | `true` | Fade the last ~25% of playback (Windows; best-effort elsewhere). |
| `cooldown_ms` | int | `1500` | Suppress a same-or-lower-priority event within this window of the last sound. |
| `complete_debounce_ms` | int | `300` | Delay `task_complete` so a follow-up "needs input" can supersede it. Set `0` to disable. |
| `overlap` | enum | `replace` | What to do if a sound is already playing: `replace`, `queue`, or `ignore`. |
| `delay_seconds` | number | `1.0` | Deliberate wait before the sound plays (`0` = instant). Applied in the detached worker, so it never blocks Claude. |
| `auto_path` | bool | `true` | Auto-add the CLI to the current user's PATH on session start. |
| `auto_update` | bool | `true` | Check GitHub for a newer version once/day and notify. Off = zero network calls. See [security-privacy.md](security-privacy.md). |
| `quiet_hours` | string | `""` | Daily local-time window to auto-silence, `"HH:MM-HH:MM"` (empty = off; may wrap past midnight). |
| `speak` | bool | `false` | Also speak the event aloud via native TTS. |
| `events.*` | string | see above | Sound **name** (built-in or custom) or an absolute file path per event. |

**Snooze** is transient (not stored in `config.json`): `claude-notify snooze [minutes]`
sets a timed mute that auto-expires; `claude-notify unsnooze` cancels it.

### Events

| Event key | Fires when |
| :--- | :--- |
| `task_complete` | Claude finishes a turn / a task completes |
| `user_input_required` | Claude is idle, waiting for you, or asks a question |
| `permission_required` | Claude needs approval to run a tool |
| `error` | The turn ends due to an API error |

## CLI commands

| Command | Effect |
| :--- | :--- |
| `claude-notify` | Show status summary |
| `claude-notify list` | List built-in + custom sounds and current config |
| `claude-notify test [event]` | Play a test sound (default `task_complete`) |
| `claude-notify test-all` | Preview every event's sound in sequence |
| `claude-notify enable` / `disable` | Master on/off |
| `claude-notify snooze [minutes]` | Mute temporarily (default 30 min), then auto-resume |
| `claude-notify unsnooze` | Cancel an active snooze |
| `claude-notify quiet <HH:MM-HH:MM\|off>` | Set/clear quiet hours |
| `claude-notify speak <on\|off>` | Toggle spoken notifications (TTS) |
| `claude-notify say [text]` | Speak a phrase now (test TTS) |
| `claude-notify path [status\|setup\|remove]` | Manage the CLI on your user PATH |
| `claude-notify autoupdate <on\|off>` | Toggle the daily GitHub update-check |
| `claude-notify check-update` | Check for a newer version right now |
| `claude-notify update` | Update the plugin to the latest version |
| `claude-notify volume [0-100]` | Get/set volume |
| `claude-notify mode <m>` | `sound` \| `sound-and-desktop` \| `silent` |
| `claude-notify event <event> <sound>` | Assign a sound to an event |
| `claude-notify add [name] [file]` | Add a custom sound (file picker if no path) |
| `claude-notify remove <name>` | Remove a custom sound |
| `claude-notify max <seconds>` | Set max playback duration |
| `claude-notify overlap <policy>` | `replace` \| `queue` \| `ignore` |
| `claude-notify cooldown <ms>` | Set duplicate-suppression window |
| `claude-notify delay [seconds]` | Wait N seconds before playing (`0` = instant; default `1.0`) |
| `claude-notify setup` | Interactive wizard |
| `claude-notify config` | Print config path + contents |
| `claude-notify logs [n]` | Show last n log lines |
| `claude-notify debug` | Diagnostics + event→sound resolution |
| `claude-notify stop` | Stop any sound currently playing |
| `claude-notify version` / `help` | Version / help |

## Built-in sounds

| Name | Group | Character |
| :--- | :--- | :--- |
| `success` | complete | Rising major arpeggio |
| `victory` | complete | Two-chord fanfare |
| `chill` | complete | Soft pad |
| `attention` | attention | Gentle rising ding |
| `notification` | attention | Single soft bell |
| `alert` | attention | Three quick pulses |
| `error` | error | Descending low two-tone |
| `default` | — | Warm triad (fallback) |

## Custom sounds

```bash
claude-notify add my-song            # opens a native file picker
claude-notify add my-song /path/to/song.mp3
claude-notify event task_complete my-song
```

Supported formats depend on the OS backend (see
[platforms.md](platforms.md)). WAV works everywhere. Custom sounds are copied
into `<data-dir>/sounds/` and resolved by name, ahead of built-ins.

## Sound resolution order

For a configured name (e.g. `success`):

1. An existing file path (if the value is a path).
2. `<data-dir>/sounds/<name>.<ext>` (custom) — `wav, mp3, m4a, ogg, aac, flac, wma`.
3. Bundled `sounds/**/<name>.*`.
4. Bundled `sounds/default.wav` (last-resort fallback — a bad name never goes silent).
