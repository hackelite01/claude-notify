---
description: Play a claude-notify test sound. Optional arg — an event name (task_complete | user_input_required | permission_required | error)
---

Play a test notification sound so the user can confirm audio works.

Run `claude-notify test $ARGUMENTS` using the Bash tool (if `$ARGUMENTS` is empty it tests `task_complete`). If `claude-notify` is not on PATH, use `sh "${CLAUDE_PLUGIN_ROOT}/bin/claude-notify" test $ARGUMENTS`.

Tell the user a short chime should have played, and which event/sound was tested. If they heard nothing, suggest `claude-notify debug` (to check the resolved sound file and audio backend) and point them to `docs/troubleshooting.md`.
