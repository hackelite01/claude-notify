# Security & Privacy

claude-notify is designed to be boring on purpose: it makes sound locally and
does nothing else.

## The one network call (and how to turn it off)

There is exactly **one** thing claude-notify can do over the network: an
**update check**. When `auto_update` is on (the default), at most **once per day**
it fetches a single public file from the plugin's GitHub repo
(`.claude-plugin/plugin.json`) to read the latest version number, and tells you if
a newer one exists.

- It is an **outbound GET of a public version string** — it **sends no user data**
  (no identifiers, no config, no telemetry). GitHub sees an ordinary anonymous
  request, like opening the repo in a browser.
- It never downloads or runs code on its own; applying an update is always your
  explicit `claude-notify update` (or Claude Code's own auto-update).
- **Turn it off completely** with `claude-notify autoupdate off` (or
  `"auto_update": false` in config). With it off, the plugin makes **zero**
  network calls.

## What it does NOT do

- ❌ No telemetry or analytics — none, not even opt-out. The update check sends
  nothing about you; it only *reads* a version number.
- ❌ It does not upload audio, configuration, or anything else.
- ❌ It does not read, store, or transmit your prompts, Claude's responses, your
  source code, or conversation content.
- ❌ It does not capture terminal contents, scrape terminal output, or inspect
  other terminal sessions.
- ❌ It does not read the Claude Code transcript file. The hooks provide a
  transcript path; the plugin ignores it and uses only the semantic event name.

## What it stores locally

Everything stays on your machine, in your user data directory:

| File | Contents |
| :--- | :--- |
| `config.json` | Your settings (volume, mode, per-event sound names). |
| `sounds/` | Custom audio **you** added. Copied locally; never sent anywhere. |
| `logs/notify.log` | **Event metadata only**: timestamp, event name, chosen sound name, file path of the sound, volume, and suppression reasons. |
| `state/` | Last-play timestamp/priority, current player PID, lock, snooze expiry, audio-backend cache, and the last update-check time. |

### The log is deliberately minimal

Log lines look like:

```
[2026-08-15 18:20:14] [INFO] EVENT event=task_complete priority=1
[2026-08-15 18:20:14] [INFO] SOUND event=task_complete name=success file=…/success.wav
[2026-08-15 18:20:14] [INFO] PLAYBACK backend=MediaPlayer volume=70% pid=12240 file=…/success.wav
```

There are **no prompts, no code, no credentials, no API keys, and no
conversation text** — by construction, because the plugin never receives or reads
them.

## Permissions & blast radius

- The hooks are **non-blocking and non-controlling**. The `Notification` hook's
  output is ignored by Claude Code by design; the `Stop` hook always exits `0`,
  so it can never prevent Claude from stopping or alter Claude's behavior.
- Audio failures are swallowed and logged — a broken audio device or missing
  player **cannot crash or hang Claude Code**.
- The only files written are inside your user data directory. The plugin never
  writes into the Claude Code installation or your project.

## Custom audio

Audio you add with `claude-notify add` is copied into your local data directory
and played back locally. It is your responsibility to have the right to use any
audio you add. Bundled sounds are original CC0 works (see
[../SOUND-LICENSES.md](../SOUND-LICENSES.md)).

## Supply chain

The plugin is plain shell + PowerShell scripts and WAV files — no compiled
binaries, no package installs, no post-install scripts. You can read every line.
Run `claude plugin validate` to check the manifest, and review `hooks/hooks.json`
to see exactly what runs and when.
