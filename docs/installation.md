# Installation

claude-notify installs like any Claude Code plugin. Nothing else to install — no
Python, Node, npm, ffmpeg, VLC, mpv, SoX, or audio utilities. It uses what your
OS already ships.

## Option A — From GitHub (recommended)

Start Claude Code and run:

```text
/plugin marketplace add hackelite01/claude-notify
/plugin install claude-notify@claude-notify-marketplace
```

If the install summary says `Run /reload-plugins to activate.`, run:

```text
/reload-plugins
```

To update later, after new commits are pushed:

```text
/plugin marketplace update claude-notify-marketplace
/plugin update claude-notify@claude-notify-marketplace
```

On Windows, `marketplace add` / `marketplace update` can report
`EBUSY: resource busy or locked` while Claude Code renames the cache folder. The
operation has usually completed regardless — restart Claude Code and continue.
See
[troubleshooting](troubleshooting.md#windows-plugin-marketplace-add-fails-with-ebusy).

## Option B — Local marketplace (from a cloned copy)

From the directory that contains the cloned `claude-notify` folder:

```text
/plugin marketplace add ./claude-notify
/plugin install claude-notify@claude-notify-marketplace
```

## Option C — Development / try without installing

```bash
claude --plugin-dir /path/to/claude-notify
```

This loads the plugin for one session — handy for testing.

## First run

On first activation the plugin is ready with sensible defaults (enabled, 70%
volume, `success` for completion, `attention` for input/permission, `alert` for
errors). A `config.json` is created in your user data directory the first time
you run the CLI or the first notification fires.

Verify audio works:

```text
/claude-notify:notify-test
```

You should hear a short chime. If not, see [troubleshooting.md](troubleshooting.md).

## Using the `claude-notify` CLI from your own terminal

**This is set up automatically.** The first time Claude Code starts a session with
the plugin enabled, a `SessionStart` hook adds `claude-notify` to your
**current user's** PATH (never the system/admin PATH). **Open a new terminal**
after installing and you can just run:

```bash
claude-notify
```

from CMD, PowerShell, Windows Terminal, Git Bash, macOS Terminal, or any Linux
shell — no manual setup.

### How it works (and why it survives updates)

The plugin lives in a versioned cache directory that changes on every update, so
PATH does **not** point there. Instead it points at a **stable per-user shim
directory** — `<data-dir>/bin` (e.g. `%APPDATA%\claude-notify\bin`) — containing a
tiny launcher that forwards to whatever plugin version is currently installed.
Updates need no PATH changes. The launcher is **self-healing**: if an update
removes the old version directory before the next session refreshes the pointer,
it automatically falls back to the newest installed version.

- **Windows:** written to `HKCU\Environment` via `reg.exe` — current user only, no
  admin, no PowerShell required.
- **macOS/Linux:** an `export PATH=…` line is appended to your shell rc
  (`~/.zshrc` / `~/.bashrc` / `~/.profile`).

### Manage it

```bash
claude-notify path status     # show the shim dir and whether it's on PATH
claude-notify path setup      # (re)add it, e.g. after moving things
claude-notify path remove     # remove it from your user PATH
```

To opt out entirely, set `"auto_path": false` in your config (or run
`claude-notify path remove`). The PATH edit is idempotent, one-time, and
user-scope.

> Until the CLI is on PATH (before you open a new terminal), you can always call
> it by full path: `sh "${CLAUDE_PLUGIN_ROOT}/bin/claude-notify"`, or use the
> `/claude-notify:*` slash commands inside Claude Code.

## Uninstall

```text
/plugin uninstall claude-notify@claude-notify-marketplace
```

Removing the plugin stops all notifications immediately. Your config and custom
sounds remain in the user data directory in case you reinstall. To remove them
too:

- Windows: delete `%APPDATA%\claude-notify`
- macOS: delete `~/Library/Application Support/claude-notify`
- Linux: delete `~/.config/claude-notify`

(Or run the helper: `sh scripts/uninstall.sh` / `powershell -File scripts/uninstall.ps1`.)

And remove the `bin/` PATH entry you added, if any.
