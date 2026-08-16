---
description: Show claude-notify status and the available notification sounds
---

Run `claude-notify list` using the Bash tool and show the output to the user verbatim.

If the command is not found, the plugin's `bin/` directory may not be on the Bash tool's PATH yet — in that case run it via its full path instead: `sh "${CLAUDE_PLUGIN_ROOT}/bin/claude-notify" list`. Then briefly summarize the current configuration (which sound plays for each event, the volume, and whether notifications are enabled).
