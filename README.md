# 🔔 Claude Notify

**Stop babysitting your terminal.** Claude Notify plays a short sound (and, if you
want, a desktop notification) whenever Claude Code **finishes a task**, **asks you
a question**, or **needs permission** — so you can work on something else and come
back exactly when Claude needs you.

It's a proper Claude Code **plugin** wired into Claude's official lifecycle
events. It works in every terminal — VS Code, Windows Terminal, CMD, PowerShell,
macOS Terminal, Linux terminals, WSL — because it hooks into Claude Code itself,
not the terminal. And it needs **zero extra dependencies**: no Python, Node, npm,
ffmpeg, VLC, mpv, or SoX. It uses the audio your OS already ships.

```text
$ claude
> Analyze this project and fix all failing tests.

Claude starts working…               (you switch to another task)

                    🎵  "Task completed"

Claude:  I've fixed all 17 failing tests. Commit the changes?

You:     yes

                    🔔  "Permission required"    ← you approve it

                    🎵  "Task completed"          ← done
```

> **Philosophy:** Don't make the user watch Claude Code. Let Claude Code tell the
> user when it needs attention.

---

## Quick start

One line, from any terminal (Windows, macOS, Linux):

```bash
claude plugin marketplace add hackelite01/claude-notify && claude plugin install claude-notify@claude-notify-marketplace
```

Then start Claude Code and confirm you hear a chime:

```text
/claude-notify:notify-test
```

<details>
<summary>Prefer to do it inside Claude Code?</summary>

```text
/plugin marketplace add hackelite01/claude-notify
/plugin install claude-notify@claude-notify-marketplace
/claude-notify:notify-test        # you should hear a chime
```

</details>

That's it — notifications are now active. Full details in
[docs/installation.md](docs/installation.md).

> **Windows:** if the `marketplace add` step reports
> `EBUSY: resource busy or locked`, it usually succeeded anyway — restart Claude
> Code and run the `install` step again. See
> [troubleshooting](docs/troubleshooting.md#windows-plugin-marketplace-add-fails-with-ebusy).

---

## Features

- 🎯 **Accurate, event-based triggers** — mapped to Claude Code's real lifecycle
  hooks (`Stop`, `Notification`, `StopFailure`), never to fragile terminal-output
  parsing.
- 🔊 **Native, dependency-free audio** — macOS `afplay`, Linux
  `paplay`/`aplay`/etc., and Windows via Windows Script Host + Windows Media
  Player (**no PowerShell needed** — works in locked-down/AD environments).
- 🖥️ **Terminal-independent** — same behavior in every terminal and editor.
- 🎵 **8 bundled original chimes** (CC0 public domain) + **your own music**.
- 🎚️ **Per-event sounds**, volume control (never touches system volume), and a
  desktop-notification mode.
- ⚡ **Never blocks Claude** — playback is async and detached; a 10-second song
  won't make Claude wait.
- 🧠 **Smart de-duplication** — cooldown + a task-complete debounce so you don't
  get a "done" *and* a "needs input" chime for the same pause.
- 🎛️ **Long-song friendly** — max-duration cap, fade-out, overlap policy
  (replace / queue / ignore).
- 🔒 **Private by design** — no telemetry, no reading of your prompts, code, or
  conversation. The only network use is an optional once-a-day version check
  (off-able) that sends no user data. [Details](docs/security-privacy.md).
- 🔄 **Stays current** — an on-by-default daily update check notifies you of new
  versions; `claude-notify update` applies them.
- 🧪 **Tested** — automated suites for Windows and POSIX shells.

---

## What triggers a sound

| You hear… | When Claude… | Claude Code hook |
| :--- | :--- | :--- |
| **Task completed** | finishes responding / a task completes | `Stop`, `Notification:agent_completed` |
| **Input required** | is idle / waiting / asks a question | `Notification:idle_prompt \| agent_needs_input \| elicitation_*` |
| **Permission required** | needs approval to run a tool | `Notification:permission_prompt` |
| **Error** | ends a turn due to an API error | `StopFailure` |

Each is a separate, configurable sound. See [docs/architecture.md](docs/architecture.md)
for the full flow and the de-duplication logic.

```text
Claude Code ─(hook)─► bin/notify event ─(detached)─► worker ─► native OS audio ─► 🔊
                       returns in ms, never blocks Claude
```

---

## Everyday commands

Inside Claude Code (slash commands):

| Command | Does |
| :--- | :--- |
| `/claude-notify:notify` | Show status & available sounds |
| `/claude-notify:notify-test` | Play a test sound |
| `/claude-notify:notify-config` | Change settings conversationally |
| `/claude-notify:notify-logs` | Show recent activity |

From your own terminal (after adding `bin/` to PATH — see
[installation](docs/installation.md)):

```bash
claude-notify                       # status
claude-notify list                  # sounds + config
claude-notify test                  # play a test sound
claude-notify volume 60             # 0–100 (never touches system volume)
claude-notify event task_complete victory
claude-notify mode sound-and-desktop
claude-notify add my-song ~/Music/win.mp3   # add custom audio
claude-notify max 5                 # cap long songs at 5s
claude-notify overlap replace       # replace | queue | ignore
claude-notify setup                 # interactive wizard
claude-notify debug                 # diagnostics
```

Full reference: [docs/configuration.md](docs/configuration.md).

---

## Configuration

One JSON file in your user data directory (`%APPDATA%\claude-notify` /
`~/Library/Application Support/claude-notify` / `~/.config/claude-notify`):

```json
{
  "enabled": true,
  "mode": "sound",
  "volume": 70,
  "max_play_seconds": 8,
  "fade_out": true,
  "cooldown_ms": 1500,
  "complete_debounce_ms": 300,
  "overlap": "replace",
  "delay_seconds": 1.0,
  "events": {
    "task_complete": "success",
    "user_input_required": "attention",
    "permission_required": "attention",
    "error": "alert"
  }
}
```

Config and custom sounds live **outside** the plugin folder, so they survive
plugin updates.

---

## Bundled sounds

`success`, `victory`, `chill` (completion) · `attention`, `notification`, `alert`
(attention) · `error` · `default`.

All are original works dedicated to the public domain (CC0) — see
[SOUND-LICENSES.md](SOUND-LICENSES.md). They're short WAV/PCM files (universally
playable, no codecs) and regenerable via `tools/generate_sounds.{ps1,sh}`.

---

## Platforms

| OS | Backend | Volume | Max dur | Fade | Desktop |
| :--- | :--- | :---: | :---: | :---: | :---: |
| Windows 10/11 | cscript+WMP (**no PowerShell**) → PowerShell → cmd start → bell | ✅ | ✅ | ⚠️ | ✅ |
| macOS | afplay | ✅ | ✅ | ⚠️ | ✅ |
| Linux (Pulse/PipeWire) | paplay/pw-play | ✅ | ✅ | ⚠️ | ✅* |
| Linux (ALSA) | aplay | ❌ | ✅ | ❌ | ⚠️ |

\* requires `notify-send`. **PowerShell is not required on Windows** — the plugin
runs through Git Bash and plays via Windows Script Host + Windows Media Player, so
it works in locked-down/AD environments where PowerShell is blocked. Full matrix,
format support, and known limitations:
[docs/platforms.md](docs/platforms.md). Audio failures **never** crash Claude —
they're logged and playback is simply skipped.

---

## Testing

```bash
# macOS / Linux / Git Bash
sh tests/run.sh
# Windows
powershell -NoProfile -ExecutionPolicy Bypass -Sta -File tests\run.ps1
```

The suites cover event handling, cooldown de-duplication, the task-complete
debounce, config defaults/corruption, sound resolution/fallback, volume
validation, and custom-sound add/remove — all in dry-run (no audio) against a
throwaway data dir.

---

## Project structure

```
claude-notify/
├── .claude-plugin/   plugin.json + marketplace.json
├── hooks/            hooks.json (event wiring)
├── commands/         /claude-notify:* slash commands
├── bin/              notify (hook entry) + claude-notify (CLI)
├── lib/sh/           the engine (POSIX shell — macOS, Linux, Windows/Git Bash)
├── lib/win/          PowerShell-free Windows helpers (VBScript/WSH)
├── lib/ps/           optional PowerShell audio backend (+ CLI forwarder)
├── sounds/           bundled CC0 chimes (WAV)
├── tools/            deterministic sound generators
├── tests/            run.ps1 + run.sh
├── scripts/          optional install/uninstall helpers
└── docs/             architecture, installation, config, platforms,
                      troubleshooting, security & privacy
```

---

## Documentation

- [Architecture & event flow](docs/architecture.md)
- [Installation & uninstall](docs/installation.md)
- [Configuration reference](docs/configuration.md)
- [Supported platforms & known limitations](docs/platforms.md)
- [Troubleshooting](docs/troubleshooting.md)
- [Security & privacy](docs/security-privacy.md)
- [Sound licenses](SOUND-LICENSES.md) · [Changelog](CHANGELOG.md)

## License

MIT (code) — see [LICENSE](LICENSE). Bundled audio is CC0 — see
[SOUND-LICENSES.md](SOUND-LICENSES.md).
