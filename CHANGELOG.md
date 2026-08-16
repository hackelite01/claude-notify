# Changelog

All notable changes to claude-notify are documented here.
This project adheres to [Semantic Versioning](https://semver.org/).

## [1.5.1] - 2026-08-16

### Fixed
- **Windows PowerShell CLI (`bin/claude-notify.ps1`) was stale** — it lagged behind
  the shell CLI and was missing newer commands (`test-all`, `snooze`, `quiet`,
  `speak`, `say`, `path`, `delay`, `autoupdate`, `update`). It's now a thin
  **forwarder to the shell CLI** via Git Bash, so the two never drift again. The
  shell CLI (`lib/sh/cli.sh`) is the single source of truth.
- **PATH shim is now self-healing.** If a plugin update removes the pinned version
  directory before the next session refreshes the pointer, the `claude-notify`
  shim falls back to the newest installed version instead of erroring. The pointer
  is also stored as a POSIX path on Windows so the shim's fallback logic works
  under Git Bash.

## [1.5.0] - 2026-08-16

### Added
- **Auto update-check (on by default).** A `SessionStart` hook checks GitHub for a
  newer plugin version at most once per day and notifies you (desktop + `status` +
  log) when one is available. New config `auto_update` (default `true`).
  - Manage: `claude-notify autoupdate <on|off>`, `claude-notify check-update`
    (check now), `claude-notify update` (apply the update in one command).
  - This is the plugin's **only** network call: an anonymous, once-a-day GET of a
    public version string — **no user data is sent**, and it never self-installs
    code. Turn it off with `claude-notify autoupdate off` for zero network calls.
  - For fully hands-off updating, also enable Claude Code's native per-marketplace
    auto-update (`/plugin` → Marketplaces → Enable auto-update).

### Docs
- `security-privacy.md` updated to disclose the update check precisely and how to
  disable it.

## [1.4.0] - 2026-08-16

### Added
- **Configurable pre-play delay.** New `delay_seconds` config (default `1.0`)
  waits a deliberate amount before the sound plays; set `0` for instant. Applied
  in the detached worker, so it never blocks Claude — it only holds the sound.
  Manage with `claude-notify delay [seconds]` (accepts decimals, e.g. `0.5`).
  Shown in `status`.

## [1.3.1] - 2026-08-16

### Performance
- **Much faster notifications on Windows/Git Bash.** The notification worker was
  spending most of its time forking processes (Git Bash `fork` is slow). Fixed:
  - config is now parsed in a **single `awk` pass** instead of ~40 `sed`/`head`
    forks;
  - `cn_log` no longer forks `date` **and** `mkdir` on every line — it uses the
    fork-free `printf '%()T'` builtin where available and relies on startup dir
    creation;
  - `uname` is detected once and cached; the plugin root and a few hot lookups
    avoid subshells; `ensure_dirs` skips the `mkdir` once dirs exist.
  - Net: the shell worker's own time dropped ~3× (≈2.9s → ≈1.0s on a loaded
    Windows box; proportionally faster when the machine is idle).
- Default `complete_debounce_ms` lowered `700 → 300` for a snappier completion
  chime (still enough to let a follow-up "needs input" supersede it).

### Fixed
- Config parser now handles **compact/minified JSON** (multiple keys per line),
  not just pretty-printed configs — matching the previous `sed` reader's behavior.

## [1.3.0] - 2026-08-15

### Added
- **Snooze / Do-Not-Disturb.** `claude-notify snooze [minutes]` (default 30) mutes
  notifications temporarily and auto-resumes when the timer expires;
  `claude-notify unsnooze` cancels it. Snooze state is shown in `status`.
- **Quiet hours.** `claude-notify quiet <HH:MM-HH:MM|off>` auto-silences sounds
  during a daily local-time window (handles windows that wrap past midnight).
  New config field `quiet_hours` (default off).
- **Preview all.** `claude-notify test-all` plays every event's sound in sequence
  so you can audition and choose quickly.
- **Spoken notifications (TTS).** `claude-notify speak on` also says the event
  aloud ("Task completed", "Permission required", …) using native TTS — SAPI via
  `cscript` on Windows (no PowerShell), `say` on macOS, `spd-say`/`espeak` on
  Linux. `claude-notify say [text]` tests it. New config field `speak` (default
  false).

## [1.2.0] - 2026-08-15

### Added
- **Automatic per-user PATH setup.** A `SessionStart` hook adds the `claude-notify`
  CLI to the **current user's** PATH automatically (never the system/admin PATH),
  so you can run `claude-notify` from any terminal without manual setup. It writes
  only to `HKCU\Environment` on Windows (via `reg.exe`, no PowerShell, no admin)
  or the user's shell rc files on macOS/Linux.
- Because the plugin lives in a versioned cache dir, PATH points at a **stable
  per-user shim directory** (`<data-dir>/bin`) containing a launcher that forwards
  to whatever plugin version is currently installed (via a pointer file). Plugin
  updates need no PATH changes.
- New config flag `auto_path` (default `true`) and CLI command
  `claude-notify path [status|setup|remove]` to inspect, force, or undo it.
- Uninstall helpers now remove the PATH entry and shim directory.

### Notes
- The PATH edit is idempotent, one-time (marker-guarded), and user-scope only.
  Set `auto_path` to `false` (or run `claude-notify path remove`) to opt out.
  Open a new terminal after install for the PATH change to take effect.

## [1.1.0] - 2026-08-15

### Changed
- **Windows no longer requires PowerShell.** The hook and CLI now run through the
  single POSIX shell engine under Git Bash (Claude Code's default hook shell on
  Windows), and audio uses a PowerShell-free-first backend chain:
  `cscript` + Windows Media Player COM (Windows Script Host) → PowerShell
  `MediaPlayer` (only where allowed) → `cmd start` → console bell. A cached
  capability probe also handles WSH being disabled by policy. This keeps the
  plugin working in locked-down/AD environments where PowerShell is blocked
  (Constrained Language Mode, AppLocker/WDAC, execution policy).
- Windows desktop notifications now use a PowerShell-free WSH popup (works on
  Home editions too), falling back to `msg.exe` where present.
- `claude-notify.cmd` prefers Git Bash (PowerShell-free) and only falls back to
  PowerShell if `bash` is not on PATH.

### Notes
- The PowerShell implementation (`lib/ps/`, `bin/claude-notify.ps1`) remains as an
  optional native path/backend for setups where PowerShell is allowed.

## [1.0.0] - 2026-08-15

Initial release.

### Added
- Claude Code plugin that plays a notification sound when Claude **finishes a
  task**, **needs your input**, **needs permission**, or **errors** — mapped to
  the official `Stop`, `Notification` (`permission_prompt` / `idle_prompt` /
  `agent_needs_input` / `elicitation_*` / `agent_completed`), and `StopFailure`
  hook events. No terminal-output parsing.
- Zero extra runtime dependencies: Windows uses built-in PowerShell + WPF
  MediaPlayer; macOS uses `afplay`; Linux uses the first available of
  `paplay`/`pw-play`/`ffplay`/`mpg123`/`aplay`/`play`.
- Eight bundled original CC0 chimes (WAV/PCM, universally playable).
- Custom sounds via `claude-notify add` (native file picker where supported).
- Full CLI: `list`, `add`, `remove`, `test`, `enable`, `disable`, `volume`,
  `mode`, `event`, `max`, `overlap`, `cooldown`, `setup`, `config`, `logs`,
  `debug`, `stop`, plus in-Claude slash commands (`/claude-notify:notify`,
  `notify-test`, `notify-config`, `notify-logs`).
- Per-event sound configuration, volume control (does not touch system volume),
  three notification modes (sound / sound-and-desktop / silent).
- Non-blocking playback (async + detached worker), duplicate suppression via
  cooldown, task-complete debounce to avoid double-chiming when Claude asks a
  question, configurable overlap policy (replace / queue / ignore), and a
  configurable maximum playback duration with optional fade-out for long songs.
- Config and custom sounds stored in the platform user data directory
  (`%APPDATA%` / `~/Library/Application Support` / `~/.config`), so they survive
  plugin updates.
- Automated test suites for Windows (`tests/run.ps1`) and POSIX shells
  (`tests/run.sh`).
- Documentation: architecture, installation, configuration reference,
  troubleshooting, security/privacy, and platform support.
