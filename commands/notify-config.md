---
description: Configure claude-notify conversationally — volume, per-event sounds, mode, enable/disable, custom music
---

Help the user configure claude-notify. Use the Bash tool for every step. If `claude-notify` is not on PATH, call it as `sh "${CLAUDE_PLUGIN_ROOT}/bin/claude-notify" <args>`.

1. Run `claude-notify list` and `claude-notify debug` and show the current settings and available sounds.
2. Based on the user's request (`$ARGUMENTS` may contain it), apply changes with these NON-interactive subcommands:
   - `claude-notify volume <0-100>`
   - `claude-notify event <task_complete|user_input_required|permission_required|error> <sound-name>`
   - `claude-notify mode <sound|sound-and-desktop|silent>`
   - `claude-notify enable` / `claude-notify disable`
   - `claude-notify max <seconds>`
   - `claude-notify overlap <replace|queue|ignore>`
   - `claude-notify cooldown <ms>`
   - `claude-notify add <name> <path-to-audio-file>` (add a custom sound; the user must give a local path)
   - `claude-notify remove <name>`
3. After applying changes, run `claude-notify list` again and show the updated configuration.

Never hand-edit `config.json` — always go through the CLI so the settings stay valid and consistent. Do not run `claude-notify setup` (it is interactive and will hang in this non-interactive context); ask the questions yourself and apply the individual commands instead.

$ARGUMENTS
