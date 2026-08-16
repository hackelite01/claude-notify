#!/bin/sh
# claude-notify — remove local config/sounds/logs (macOS/Linux).
# This does NOT uninstall the plugin from Claude Code — use:
#   /plugin uninstall claude-notify@claude-notify-marketplace

set -u
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
DATA=$(sh "$ROOT/bin/claude-notify" debug 2>/dev/null | sed -n 's/^data dir:[[:space:]]*//p')

if [ -z "${DATA:-}" ] || [ ! -d "$DATA" ]; then
    printf 'No claude-notify data directory found. Nothing to remove.\n'
    exit 0
fi

# Remove the CLI from the user PATH first (registry/rc), then the data dir.
sh "$ROOT/bin/claude-notify" path remove >/dev/null 2>&1 || true

printf 'This will delete your claude-notify config, custom sounds, and logs:\n  %s\n\n' "$DATA"
printf 'Continue? [y/N]: '
read ans
case "$ans" in
    y|Y|yes) rm -rf "$DATA" && printf '✓ Removed %s\n' "$DATA" ;;
    *) printf 'Cancelled.\n' ;;
esac

printf '\nReminder: also uninstall the plugin in Claude Code:\n'
printf '  /plugin uninstall claude-notify@claude-notify-marketplace\n'
