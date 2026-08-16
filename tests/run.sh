#!/bin/sh
# claude-notify — POSIX shell test suite (macOS / Linux / Git Bash).
#
# Exercises the shell engine: config load/defaults/corruption tolerance, event
# handling, cooldown de-duplication, task_complete debounce/supersede, sound
# resolution + fallback, volume validation, and custom-sound add/remove.
# Runs in DRY-RUN mode (no audio) against throwaway data dirs and asserts on the log.
#
# Run:  sh tests/run.sh
# Exit 0 = all passed, 1 = failures.

set -u

ROOT=${CLAUDE_PLUGIN_ROOT:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}
export CLAUDE_PLUGIN_ROOT="$ROOT"
export CLAUDE_NOTIFY_DRYRUN=1

TEST_ROOT="${TMPDIR:-/tmp}/cn-tests-$$"
WORKER="$ROOT/lib/sh/notify_worker.sh"
PASS=0; FAIL=0; CASE=0

new_home() {   # sets globals H and CLAUDE_NOTIFY_HOME (must NOT run in a subshell)
    CASE=$((CASE + 1))
    H="$TEST_ROOT/case$CASE"
    mkdir -p "$H"
    export CLAUDE_NOTIFY_HOME="$H"
}

mkcfg() {  # mkcfg <home> [enabled] [mode] [debounce] [cooldown] [task_complete_sound]
    d=$1; en=${2:-true}; mode=${3:-sound}; deb=${4:-700}; cool=${5:-1500}; tc=${6:-success}
    cat > "$d/config.json" <<EOF
{
  "version": 1,
  "enabled": $en,
  "mode": "$mode",
  "volume": 70,
  "max_play_seconds": 8,
  "fade_out": true,
  "cooldown_ms": $cool,
  "complete_debounce_ms": $deb,
  "overlap": "replace",
  "events": {
    "task_complete": "$tc",
    "user_input_required": "attention",
    "permission_required": "attention",
    "error": "alert"
  }
}
EOF
}

worker() { sh "$WORKER" "$1"; }
getlog() { cat "$CLAUDE_NOTIFY_HOME/logs/notify.log" 2>/dev/null || printf ''; }
cn_cli() { ( . "$ROOT/lib/sh/cli.sh"; cn_main "$@" ) ; }
cfgval() { sed -n 's/.*"'"$1"'"[[:space:]]*:[[:space:]]*"\{0,1\}\([^",}]*\)"\{0,1\}.*/\1/p' "$2" 2>/dev/null | head -n1; }

assert() {  # assert <name> <0|1>
    if [ "$2" = 1 ]; then PASS=$((PASS + 1)); printf '  PASS  %s\n' "$1"
    else FAIL=$((FAIL + 1)); printf '  FAIL  %s\n' "$1"; fi
}
log_has() { getlog | grep -Eq "$1" && echo 1 || echo 0; }

printf 'claude-notify POSIX shell tests\n'
printf '===============================\n'
printf 'plugin root: %s\n' "$ROOT"
printf 'test root:   %s\n\n' "$TEST_ROOT"

# 1. Default config + basic play.
new_home; mkcfg "$H"
worker task_complete
assert 'task_complete plays (DRYRUN)' "$(log_has 'SOUND event=task_complete')"
assert 'playback is dry-run'          "$(log_has 'DRYRUN play')"

# 2. Disabled -> suppressed.
new_home; mkcfg "$H" false
worker task_complete
assert 'disabled suppresses' "$(log_has 'SUPPRESS.*reason=disabled')"

# 3. Silent mode -> suppressed.
new_home; mkcfg "$H" true silent
worker permission_required
assert 'silent mode suppresses' "$(log_has 'SUPPRESS.*reason=silent-mode')"

# 4. Cooldown suppresses immediate duplicate.
new_home; mkcfg "$H" true sound 0 5000
worker task_complete
worker task_complete
assert 'first complete plays'                 "$(log_has 'SOUND event=task_complete')"
assert 'duplicate complete suppressed'        "$(log_has 'SUPPRESS.*reason=cooldown')"

# 5. Higher priority interrupts within cooldown.
new_home; mkcfg "$H" true sound 0 5000
worker task_complete
worker permission_required
assert 'permission plays despite cooldown' "$(log_has 'SOUND event=permission_required')"

# 6. task_complete debounce: permission during debounce supersedes it.
new_home; mkcfg "$H" true sound 500 0
sh "$WORKER" task_complete &
BGPID=$!
sleep 0.12
worker permission_required
wait "$BGPID" 2>/dev/null
assert 'permission plays'                      "$(log_has 'SOUND event=permission_required')"
assert 'task_complete superseded in debounce'  "$(log_has 'SUPPRESS event=task_complete reason=superseded')"

# 7. Unknown sound name falls back to bundled default.
new_home; mkcfg "$H" true sound 0 0 does-not-exist-xyz
worker task_complete
assert 'unknown sound resolves to a file'  "$(log_has 'SOUND event=task_complete')"
assert 'no unresolved error'               "$([ "$(log_has 'SOUND unresolved')" = 0 ] && echo 1 || echo 0)"

# 8. Corrupt config -> defaults, no crash.
new_home; printf 'not valid json {{{\n' > "$H/config.json"
worker task_complete
assert 'corrupt config still plays (defaults)' "$(log_has 'SOUND event=task_complete')"

# 9. Volume validation via CLI.
new_home
cn_cli volume 40 >/dev/null 2>&1
cn_cli volume 150 >/dev/null 2>&1
assert 'volume 150 rejected (stays 40)' "$([ "$(cfgval volume "$H/config.json")" = 40 ] && echo 1 || echo 0)"

# 10. Add / remove custom sound via CLI.
new_home
cn_cli add my-song "$ROOT/sounds/default.wav" >/dev/null 2>&1
assert 'custom sound added'   "$([ -f "$H/sounds/my-song.wav" ] && echo 1 || echo 0)"
cn_cli remove my-song >/dev/null 2>&1
assert 'custom sound removed' "$([ ! -f "$H/sounds/my-song.wav" ] && echo 1 || echo 0)"

# 11. Snooze suppresses, and unsnooze restores.
new_home; mkcfg "$H"
cn_cli snooze 5 >/dev/null 2>&1
worker task_complete
assert 'snooze suppresses'          "$(log_has 'SUPPRESS.*reason=snoozed')"
cn_cli unsnooze >/dev/null 2>&1
worker task_complete
assert 'unsnooze restores playback' "$(log_has 'SOUND event=task_complete')"

# 12. Quiet hours suppress (window covering essentially all day).
new_home; mkcfg "$H"
cn_cli quiet 00:00-23:59 >/dev/null 2>&1
worker task_complete
assert 'quiet hours suppress' "$(log_has 'SUPPRESS.*reason=quiet-hours')"

# 13. Spoken notifications fire when speak=on (dry-run).
new_home; mkcfg "$H"
cn_cli speak on >/dev/null 2>&1
worker task_complete
assert 'speak invoked when enabled' "$(log_has 'DRYRUN speak')"

# 14. test-all previews every event sound.
new_home; mkcfg "$H"
cn_cli test-all >/dev/null 2>&1
assert 'test-all previews 4 events' "$([ "$(getlog | grep -c 'DRYRUN play')" -ge 4 ] && echo 1 || echo 0)"

# 15. Compact / minified config (all keys on one line) parses correctly.
new_home
printf '{ "enabled":true,"mode":"sound","volume":40,"complete_debounce_ms":0,"cooldown_ms":0,"overlap":"replace","events":{"task_complete":"victory","user_input_required":"attention","permission_required":"attention","error":"alert"} }\n' > "$H/config.json"
worker task_complete
assert 'compact one-line config parses (task_complete=victory)' "$(log_has 'SOUND event=task_complete name=victory')"

# 16. Configurable pre-play delay: logs a wait when >0, skips when 0.
new_home; mkcfg "$H"
cn_cli delay 0.1 >/dev/null 2>&1
worker task_complete
assert 'delay>0 logs a DELAY wait' "$(log_has 'DELAY waiting=0.1s')"
new_home; mkcfg "$H"
cn_cli delay 0 >/dev/null 2>&1
worker user_input_required
assert 'delay=0 skips the wait' "$([ "$(log_has 'DELAY waiting')" = 0 ] && echo 1 || echo 0)"

# 17. Update check flags a newer version (network stubbed via FAKE_LATEST).
new_home; mkcfg "$H"
CLAUDE_NOTIFY_FAKE_LATEST=99.0.0 sh "$ROOT/lib/sh/update.sh" check >/dev/null 2>&1
assert 'update-check flags newer version' "$(log_has 'UPDATE available version=99.0.0')"
assert 'update marker written'            "$([ -f "$H/state/update_available" ] && echo 1 || echo 0)"

# 18. Update check: same version -> up to date.
new_home; mkcfg "$H"
INST=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9.]*\)".*/\1/p' "$ROOT/.claude-plugin/plugin.json" | head -n1)
CLAUDE_NOTIFY_FAKE_LATEST="$INST" sh "$ROOT/lib/sh/update.sh" check >/dev/null 2>&1
assert 'update-check reports up to date' "$(log_has 'UPDATE none')"

# 19. auto_update=off disables the session-start check.
new_home; mkcfg "$H"
cn_cli autoupdate off >/dev/null 2>&1
CLAUDE_NOTIFY_FAKE_LATEST=99.0.0 sh "$ROOT/lib/sh/update.sh" auto >/dev/null 2>&1
assert 'auto_update off disables check' "$(log_has 'auto-check disabled')"

# 20. semver comparison.
( . "$ROOT/lib/sh/common.sh"; CN_UPDATE_SOURCED=1; . "$ROOT/lib/sh/update.sh"; cn_ver_gt 1.5.0 1.4.9 ) && _g=1 || _g=0
assert 'ver_gt 1.5.0 > 1.4.9' "$_g"
( . "$ROOT/lib/sh/common.sh"; CN_UPDATE_SOURCED=1; . "$ROOT/lib/sh/update.sh"; cn_ver_gt 1.4.0 1.4.0 ) && _g=1 || _g=0
assert 'ver_gt 1.4.0 not > 1.4.0' "$([ "$_g" = 0 ] && echo 1 || echo 0)"

# 21. (Windows/Git Bash only) a real, PowerShell-free audio backend is available.
if uname -s 2>/dev/null | grep -Eq 'MINGW|MSYS|CYGWIN'; then
    new_home
    bk=$( . "$ROOT/lib/sh/common.sh"; . "$ROOT/lib/sh/audio.sh"; cn_init_paths; cn_ensure_dirs; cn_audio_backend )
    assert "windows backend detected: ${bk}" "$(printf '%s' "$bk" | grep -Eq 'windows\((cscript|powershell|start)\)' && echo 1 || echo 0)"
fi

printf '\n-------------------------------\n'
printf 'Passed: %s  Failed: %s\n' "$PASS" "$FAIL"
[ "$FAIL" -gt 0 ] && exit 1
printf 'ALL TESTS PASSED\n'
exit 0
