#!/bin/sh
# claude-notify — post-setup helper for macOS/Linux (optional).
# The plugin itself installs via Claude Code (/plugin install). This script just
# makes the scripts executable, creates a default config, and offers a test.

set -u
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)

printf 'claude-notify setup helper\n==========================\n\n'

chmod +x "$ROOT"/bin/notify "$ROOT"/bin/claude-notify "$ROOT"/lib/sh/*.sh 2>/dev/null || true
printf '• made bin/ and lib/sh/ scripts executable\n'

# Create the default config in the user data dir.
sh "$ROOT/bin/claude-notify" status >/dev/null 2>&1 || true
DATA=$(sh "$ROOT/bin/claude-notify" debug 2>/dev/null | sed -n 's/^data dir:[[:space:]]*//p')
printf '• config directory: %s\n\n' "${DATA:-<user data dir>}"

printf 'To use the CLI from any terminal, add this to your PATH:\n'
printf '  export PATH="$PATH:%s/bin"\n\n' "$ROOT"

printf 'Test it now with:\n  sh "%s/bin/claude-notify" test\n\n' "$ROOT"
printf 'Done. Notifications are active whenever Claude Code runs with the plugin enabled.\n'
