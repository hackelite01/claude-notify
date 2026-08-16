# Architecture

## Overview

claude-notify is a Claude Code **plugin**. It hooks into Claude Code's official
lifecycle events and, when one fires, runs a small **detached worker** that plays
a sound (and optionally shows a desktop notification) using **native OS audio**.
Nothing is added to Claude Code's process, and audio never blocks it.

```
Claude Code  (VS Code terminal / Windows Terminal / CMD / PowerShell /
              macOS Terminal / Linux terminal / WSL — any of them)
   │
   │  fires a lifecycle hook (Stop / Notification / StopFailure)
   ▼
hooks/hooks.json  ──►  bin/notify <event>        (returns instantly, async)
                              │
                              │ detaches a worker (never blocks Claude)
                              ▼
          ┌───────────────────────────────────────────┐
          │  Notification worker                        │
          │   • load config                             │
          │   • gate (enabled? mode?)                   │
          │   • debounce task_complete                  │
          │   • cooldown / duplicate suppression        │
          │   • overlap policy (replace/queue/ignore)   │
          │   • resolve event → sound file              │
          └───────────────────┬───────────────────────┘
                              ▼
                    Native OS audio backend
        Windows: cscript+WMP (no PowerShell) → PowerShell → cmd start → bell
        macOS:   afplay
        Linux:   paplay / pw-play / ffplay / mpg123 / aplay / play
                              │
                              ▼
                        🔊  your speakers
```

## Why hooks (not terminal parsing)

Claude Code exposes semantic lifecycle events. claude-notify subscribes to the
ones that mean "the user should look at the terminal" and passes a **semantic
event name** straight to the worker — it never scrapes or pattern-matches
terminal output, terminal titles, focus, or escape sequences. That is what makes
it work identically across every terminal emulator.

### Event mapping

| Plugin event | Claude Code hook | Matcher | Meaning |
| :--- | :--- | :--- | :--- |
| `task_complete` | `Stop` | — | Claude finished responding; your turn |
| `task_complete` | `Notification` | `agent_completed` | An agent/task completed |
| `user_input_required` | `Notification` | `idle_prompt`, `agent_needs_input`, `elicitation_dialog`, `elicitation_url_dialog` | Claude is waiting for you |
| `permission_required` | `Notification` | `permission_prompt` | Claude needs approval to run something |
| `error` | `StopFailure` | — | The turn ended due to an API error |

See `hooks/hooks.json` for the exact wiring. Each hook uses `"async": true` and
`bin/notify` additionally detaches the worker, so the hook returns in
milliseconds — **Claude never waits for a sound to finish**, even a 10-second
song.

## Event flow (including de-duplication)

`Stop` fires at the end of *every* turn. When Claude asks a question, `Stop`
fires **and then** an input/permission `Notification` fires a moment later. To
avoid a double chime, `task_complete` is **debounced**: the worker waits
`complete_debounce_ms` and, if a higher-priority event was played in the
meantime, it stays silent.

```mermaid
flowchart TD
    A[Hook fires: bin/notify event] --> B[Detached worker starts]
    B --> C{enabled and not silent?}
    C -- no --> Z[log SUPPRESS, exit 0]
    C -- yes --> D{event == task_complete?}
    D -- yes --> E[sleep complete_debounce_ms]
    E --> F{higher-priority event<br/>played during debounce?}
    F -- yes --> Z
    F -- no --> G[acquire lock]
    D -- no --> G[acquire lock]
    G --> H{within cooldown AND<br/>priority ≤ last played?}
    H -- yes --> Z
    H -- no --> I[record last-play, release lock]
    I --> J{a sound already playing?}
    J -- yes --> K{overlap policy}
    K -- ignore --> Z
    K -- queue --> L[wait for it to finish]
    K -- replace --> M[stop current]
    J -- no --> N[resolve event → sound file]
    L --> N
    M --> N
    N --> O[spawn detached player<br/>volume + max duration + fade]
    O --> P{mode == sound-and-desktop?}
    P -- yes --> Q[show desktop notification]
    P -- no --> R[exit 0]
    Q --> R
```

**Priorities** (higher can interrupt lower within the cooldown window):

| Event | Priority |
| :--- | :--- |
| `permission_required` | 3 |
| `user_input_required` | 2 |
| `error` | 2 |
| `task_complete` | 1 |

## Process model

| Concern | How it's handled |
| :--- | :--- |
| Non-blocking | `async: true` hook **and** a detached worker (`nohup … &` on Unix; `powershell … &` / `Start-Process -WindowStyle Hidden` on Windows). |
| Cross-invocation "replace" | The player runs as its own process; its PID is written to `state/player.pid`, so a later notification can stop it. |
| Concurrency | An atomic lock (`mkdir` on Unix; a named `Mutex` on Windows) guards the cooldown check + last-play record. |
| Failure isolation | Every code path exits 0 and logs a warning on error. The `Stop` hook **must** exit 0 (exit 2 would keep Claude from stopping) — the worker guarantees this. |

## One engine everywhere; PowerShell optional

The engine (config, de-duplication, debounce, overlap, resolution) is a single
POSIX-shell implementation that runs on macOS, Linux, WSL, **and Windows via Git
Bash** (Claude Code's default hook shell on Windows). `bin/notify` and
`bin/claude-notify` are POSIX entry points used on every platform.

- **`lib/sh/`** — the engine: `common.sh`, `audio.sh`, `desktop.sh`,
  `notify_worker.sh`, `cli.sh`.
- **`lib/win/`** — PowerShell-free Windows helpers: `player.vbs` (Windows Media
  Player via Windows Script Host), `probe.vbs` (capability probe), `notify.vbs`
  (desktop popup).
- **`lib/ps/`** — **optional** PowerShell path: `Player.ps1` is one audio backend
  in the chain below (used only where PowerShell is available). `bin/claude-notify.ps1`
  is a thin **forwarder** to the shell CLI (not a separate implementation), so the
  CLI never drifts. The single source of truth for the CLI and engine is `lib/sh/`.

**Windows audio backend chain** (first that works wins), so it runs even where
PowerShell is locked down by policy:

1. `cscript` + Windows Media Player COM — **no PowerShell** (Windows Script Host).
2. PowerShell `MediaPlayer` — only where PowerShell is available/allowed.
3. `cmd start` — opens the default handler (no volume/duration control).
4. Console bell — guaranteed audible ding.

The choice is probed once and cached in `state/win_backend`. This also covers WSH
being disabled by policy (the probe fails and the next backend is used).

## Directory layout

```
claude-notify/
├── .claude-plugin/
│   ├── plugin.json          # plugin manifest
│   └── marketplace.json     # marketplace catalog (source ".")
├── hooks/
│   └── hooks.json           # event → bin/notify wiring
├── commands/                # in-Claude slash commands (/claude-notify:*)
├── bin/
│   ├── notify               # hook entry point (POSIX; runs the shell worker everywhere)
│   ├── claude-notify        # CLI launcher (POSIX; runs cli.sh everywhere)
│   ├── claude-notify.ps1    # Windows CLI fallback → forwards to the shell CLI
│   └── claude-notify.cmd    # Windows CLI shim for cmd.exe/PowerShell/PATH
├── lib/
│   ├── sh/                  # the engine (macOS, Linux, WSL, Windows/Git Bash)
│   ├── win/                 # PowerShell-free Windows helpers (VBScript/WSH)
│   └── ps/                  # optional PowerShell audio backend + CLI forwarder
├── sounds/                  # bundled CC0 chimes (WAV)
├── tools/                   # deterministic sound generators
├── tests/                   # run.ps1 (Windows) + run.sh (POSIX)
└── docs/
```

## Storage (survives plugin updates)

Config and custom sounds live in the **platform user data directory**, never in
the plugin folder:

| OS | Path |
| :--- | :--- |
| Windows | `%APPDATA%\claude-notify\` |
| macOS | `~/Library/Application Support/claude-notify/` |
| Linux | `${XDG_CONFIG_HOME:-~/.config}/claude-notify/` |

```
claude-notify/               (user data dir)
├── config.json              # the single source of truth
├── sounds/                  # your custom audio
├── logs/notify.log          # event metadata only — never prompts/code/secrets
└── state/                   # last-play record + player PID + lock
```
