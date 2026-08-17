# Troubleshooting

Start here:

```bash
claude-notify debug     # shows data dir, audio backend, and event→sound resolution
claude-notify test      # plays a sound right now
claude-notify logs      # shows recent events (and why any were suppressed)
```

The log lives at `<data-dir>/logs/notify.log`. It records **event metadata only**
— never prompts, code, or conversation content.

---

## Windows: `/plugin marketplace add` fails with `EBUSY`

```text
Error: Failed to finalize marketplace cache. Please manually delete the directory
at ...\.claude\plugins\marketplaces\... if it exists and try again.

Technical details: EBUSY: resource busy or locked, rename ...
```

This is Claude Code's installer, not the plugin. It clones the repo to
`.claude\plugins\marketplaces\hackelite01-claude-notify` and then renames that
folder to `claude-notify-marketplace`; on Windows the rename fails if either path
has an open handle — a shell sitting in the folder, an editor, antivirus, or
Search indexer. It shows up mostly when re-adding or updating a marketplace that
is already cached, so a first-time install rarely hits it.

**The add often succeeded anyway** — the rename completes a moment after the
error is reported. Check before deleting anything:

```bash
ls ~/.claude/plugins/marketplaces/          # is claude-notify-marketplace there?
```

If it is, **restart Claude Code** — the running session cached the old
marketplace list, which is why `/plugin install` then says
`Marketplace ... not found` — and run:

```text
/plugin install claude-notify@claude-notify-marketplace
```

If the folder is missing or the install still fails, clear and retry. First close
any terminal or editor whose current directory is inside
`.claude\plugins\marketplaces\`:

```text
/plugin marketplace remove claude-notify-marketplace
/plugin marketplace add hackelite01/claude-notify
```

If `remove` won't run, delete
`%USERPROFILE%\.claude\plugins\marketplaces\claude-notify-marketplace` and the
leftover `hackelite01-claude-notify` folder by hand, then add again. Your config
and custom sounds live outside the plugin folder and are untouched by any of
this.

---

## I hear nothing

1. **Is it enabled and audible?**
   ```bash
   claude-notify list        # Enabled: yes?  Mode: not "silent"?  Volume > 0?
   ```
   Fix: `claude-notify enable`, `claude-notify mode sound`, `claude-notify volume 70`.

2. **Does a direct test play?**
   ```bash
   claude-notify test
   ```
   - Plays here but not during Claude runs → the hooks may not be active. Run
     `/reload-plugins` in Claude Code, confirm the plugin is enabled in `/plugin`,
     and check the hooks debug log (`claude --debug`).
   - Doesn't play here either → continue below.

3. **Check the backend** (`claude-notify debug`):
   - **Linux** shows `audio backend: none` → no supported player installed.
     Install one, e.g. `sudo apt install pulseaudio-utils` (`paplay`) or
     `sudo apt install alsa-utils` (`aplay`). See [platforms.md](platforms.md).
   - **Windows** → make sure you're not muted per-app in the Volume Mixer; the
     player is a short-lived `powershell.exe`.

4. **Look at the log** (`claude-notify logs`):
   - `SUPPRESS … reason=cooldown` / `superseded` / `overlap-ignore` → working as
     designed (de-duplication). Not an error.
   - `SOUND unresolved` → the configured sound name doesn't exist. Fix with
     `claude-notify event <event> <valid-name>` (see `claude-notify list`).
   - `no supported player found` → see step 3.

---

## Sounds fire twice / too often

- A completion **and** an input chime for the same pause: increase the debounce
  so the input notification reliably supersedes completion:
  ```bash
  claude-notify cooldown 2000
  claude-notify config    # confirm complete_debounce_ms (default 300); raise to 800-1000 if needed
  ```
- General duplicates: raise `cooldown_ms`:
  ```bash
  claude-notify cooldown 3000
  ```

## A long song plays for too long

```bash
claude-notify max 5          # cap playback at 5 seconds
```
`fade_out` (on by default) smooths the cut on Windows.

## Two sounds overlap

```bash
claude-notify overlap replace   # default: stop the old sound, play the new (recommended)
claude-notify overlap ignore    # keep the current sound, skip the new one
claude-notify overlap queue     # wait for the current to finish, then play
```

## Desktop notifications don't show (`sound-and-desktop`)

- **Linux:** install libnotify (`sudo apt install libnotify-bin`) for `notify-send`.
  Audio still plays without it.
- **Windows:** balloon tips can be hidden if "Get notifications from apps" is off
  in Windows Settings → System → Notifications. Audio is unaffected.
- **macOS:** allow notifications for the terminal app in System Settings →
  Notifications.

## Windows: PowerShell is blocked / restricted (AD, AppLocker, execution policy)

You don't need PowerShell. By default the plugin plays through **Windows Script
Host + Windows Media Player** (`cscript`), which is unrelated to PowerShell. Check
what it picked:

```bash
claude-notify debug        # "audio backend: windows(cscript|powershell|start|bell)"
```

- `windows(cscript)` → PowerShell-free, ideal.
- `windows(powershell)` → WSH/WMP unavailable, using PowerShell instead.
- `windows(start)` → both blocked; opens the default audio app (no volume/duration).
- `windows(bell)` → nothing available; you'll get a console beep only.

The backend is cached in `<data-dir>\state\win_backend`. If your environment
changed (e.g. WMP was installed), delete that file to re-probe. If you *do* use
the PowerShell backend and hit "running scripts is disabled", note the plugin
already passes `-ExecutionPolicy Bypass`.

## Windows: nothing happens from hooks

Claude Code runs hooks under **Git Bash** on Windows. Confirm Git Bash is present
(`where bash` / it ships with Git for Windows). Without it, Claude Code may fall
back to PowerShell for hooks; the plugin's hook entry is a POSIX script, so Git
Bash is the supported path.

## Reset to defaults

Delete the config file (custom sounds are kept):

- Windows: delete `%APPDATA%\claude-notify\config.json`
- macOS: delete `~/Library/Application Support/claude-notify/config.json`
- Linux: delete `~/.config/claude-notify/config.json`

The next run recreates it with defaults. Or reconfigure with `claude-notify setup`.

## Still stuck?

Run the test suite to confirm the engine itself is healthy:

```bash
# macOS / Linux / Git Bash
sh tests/run.sh
# Windows
powershell -NoProfile -ExecutionPolicy Bypass -Sta -File tests\run.ps1
```

All-pass means the logic is fine and the issue is environmental (audio device,
player availability, or hook activation).
