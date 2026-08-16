---
description: Show recent claude-notify activity logs (events, suppressions, playback)
---

Run `claude-notify logs $ARGUMENTS` using the Bash tool (pass a number to control how many lines, default 40). If `claude-notify` is not on PATH, use `sh "${CLAUDE_PLUGIN_ROOT}/bin/claude-notify" logs $ARGUMENTS`.

Show the output and briefly explain any `SUPPRESS` lines (cooldown / debounce / overlap deduplication is normal and expected). The logs contain only event metadata — never prompts, code, or conversation content.
