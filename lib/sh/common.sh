#!/bin/sh
# claude-notify — common shell library (POSIX sh; macOS bash 3.2 / dash / Git Bash safe)
#
# Provides: path resolution, logging, config load/save, sound-name resolution,
# and small portable helpers shared by the hook worker and the CLI.
#
# No external dependencies beyond a POSIX shell + coreutils (date, sed, grep, mkdir).
# jq/python/node are intentionally NOT required.

# ----------------------------------------------------------------------------
# Locate the plugin root (the directory that contains sounds/, lib/, bin/).
# Prefer CLAUDE_PLUGIN_ROOT (set by Claude Code); otherwise derive from this file.
# ----------------------------------------------------------------------------
cn_plugin_root() {
    if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -d "$CLAUDE_PLUGIN_ROOT/sounds" ]; then
        printf '%s\n' "$CLAUDE_PLUGIN_ROOT"
        return 0
    fi
    # lib/sh/common.sh -> plugin root is two levels up.
    _d=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)
    # $0 may be bin/notify or bin/claude-notify; walk up until we find sounds/.
    while [ -n "$_d" ] && [ "$_d" != "/" ]; do
        if [ -d "$_d/sounds" ] && [ -d "$_d/lib/sh" ]; then
            printf '%s\n' "$_d"
            return 0
        fi
        _d=$(dirname -- "$_d")
    done
    # Fall back to the location of this sourced file.
    printf '%s\n' "${CN_LIB_DIR:-.}/../.."
}

# Is this a Windows (Git Bash / MSYS / Cygwin) environment?
# Uses a value cached by cn_init_paths so it never forks `uname` on the hot path.
cn_is_windows() { [ "${_CN_IS_WIN:-0}" = 1 ]; }

# ----------------------------------------------------------------------------
# Platform-appropriate user data directory (config, custom sounds, logs, state).
# Deliberately NOT inside the plugin install dir so it survives plugin updates.
# ----------------------------------------------------------------------------
cn_data_dir() {
    if [ -n "${CLAUDE_NOTIFY_HOME:-}" ]; then
        printf '%s\n' "$CLAUDE_NOTIFY_HOME"
        return 0
    fi
    _uname=${_CN_UNAME:-$(uname -s 2>/dev/null || echo unknown)}
    case "$_uname" in
        Darwin)
            printf '%s\n' "$HOME/Library/Application Support/claude-notify" ;;
        MINGW*|MSYS*|CYGWIN*|Windows_NT)
            # Git Bash on Windows: prefer APPDATA.
            if [ -n "${APPDATA:-}" ]; then
                printf '%s\n' "$APPDATA/claude-notify"
            else
                printf '%s\n' "$HOME/.config/claude-notify"
            fi ;;
        *)
            printf '%s\n' "${XDG_CONFIG_HOME:-$HOME/.config}/claude-notify" ;;
    esac
}

# Populate global path vars. Call once after sourcing.
cn_init_paths() {
    # Compute the OS once here (single fork) and cache it for cn_is_windows/cn_data_dir.
    _CN_UNAME=$(uname -s 2>/dev/null || echo unknown)
    case "$_CN_UNAME" in MINGW*|MSYS*|CYGWIN*|Windows_NT) _CN_IS_WIN=1 ;; *) _CN_IS_WIN=0 ;; esac
    # Detect fork-free timestamp support (bash 4.2+ printf %()T). Numeric result = yes.
    _t=$(printf '%(%s)T' -1 2>/dev/null)
    case "$_t" in ''|*[!0-9]*) _CN_HAS_PRINTF_T=0 ;; *) _CN_HAS_PRINTF_T=1 ;; esac
    export _CN_UNAME _CN_IS_WIN _CN_HAS_PRINTF_T
    # Fast path: the hook/CLI usually set CLAUDE_PLUGIN_ROOT, so avoid a subshell.
    if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -d "$CLAUDE_PLUGIN_ROOT/sounds" ]; then
        PLUGIN_ROOT=$CLAUDE_PLUGIN_ROOT
    else
        PLUGIN_ROOT=$(cn_plugin_root)
    fi
    DATA_DIR=$(cn_data_dir)
    CONFIG_FILE="$DATA_DIR/config.json"
    CUSTOM_SOUNDS_DIR="$DATA_DIR/sounds"
    LOG_DIR="$DATA_DIR/logs"
    LOG_FILE="$LOG_DIR/notify.log"
    STATE_DIR="$DATA_DIR/state"
    STATE_FILE="$STATE_DIR/last.play"
    LOCK_DIR="$STATE_DIR/lock"
    PID_FILE="$STATE_DIR/player.pid"
    SNOOZE_FILE="$STATE_DIR/snooze_until"
    UPDATE_CHECK_FILE="$STATE_DIR/update_check"
    UPDATE_AVAIL_FILE="$STATE_DIR/update_available"
    UPDATE_NOTIFIED_FILE="$STATE_DIR/update_notified"
    export PLUGIN_ROOT DATA_DIR CONFIG_FILE CUSTOM_SOUNDS_DIR LOG_DIR LOG_FILE \
           STATE_DIR STATE_FILE LOCK_DIR PID_FILE SNOOZE_FILE \
           UPDATE_CHECK_FILE UPDATE_AVAIL_FILE UPDATE_NOTIFIED_FILE
}

cn_ensure_dirs() {
    # Fast path: skip the mkdir fork entirely once the dirs already exist.
    [ -d "$STATE_DIR" ] && [ -d "$LOG_DIR" ] && [ -d "$CUSTOM_SOUNDS_DIR" ] && return 0
    mkdir -p "$DATA_DIR" "$CUSTOM_SOUNDS_DIR" "$LOG_DIR" "$STATE_DIR" 2>/dev/null || true
}

# ----------------------------------------------------------------------------
# Logging. Never writes prompt/source/conversation content — only event metadata.
# ----------------------------------------------------------------------------
cn_log() {
    _lvl=$1; shift
    _msg=$*
    # Timestamp WITHOUT forking `date` on Git Bash/modern bash (printf %()T is a
    # builtin). Falls back to `date` only where the builtin is unsupported.
    # No per-call mkdir — cn_ensure_dirs already created LOG_DIR at startup.
    if [ "${_CN_HAS_PRINTF_T:-0}" = 1 ]; then
        printf -v _ts '%(%Y-%m-%d %H:%M:%S)T' -1 2>/dev/null
    else
        _ts=$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '----')
    fi
    printf '[%s] [%s] %s\n' "$_ts" "$_lvl" "$_msg" >> "$LOG_FILE" 2>/dev/null || true
    if [ -n "${CLAUDE_NOTIFY_DEBUG:-}" ]; then
        printf '[%s] [%s] %s\n' "$_ts" "$_lvl" "$_msg" >&2
    fi
}

# Milliseconds since epoch, portable across GNU date, BSD date (macOS), Git Bash.
cn_now_ms() {
    _ms=$(date +%s%3N 2>/dev/null)
    case "$_ms" in
        *N*|'' )
            if command -v perl >/dev/null 2>&1; then
                perl -MTime::HiRes=time -e 'printf("%d\n", time()*1000)'
            else
                printf '%s\n' "$(( $(date +%s 2>/dev/null || echo 0) * 1000 ))"
            fi ;;
        * ) printf '%s\n' "$_ms" ;;
    esac
}

# ----------------------------------------------------------------------------
# Config defaults (single source of truth for the shell side).
# ----------------------------------------------------------------------------
cn_set_defaults() {
    CFG_VERSION=1
    CFG_ENABLED=true
    CFG_MODE=sound                 # sound | sound-and-desktop | silent
    CFG_VOLUME=70                  # 0..100
    CFG_MAXSEC=8                   # max playback seconds
    CFG_FADE=true                  # fade out near the end (backends that support it)
    CFG_COOLDOWN=1500              # ms; duplicate suppression window
    CFG_DEBOUNCE=300               # ms; task_complete debounce vs input/permission
    CFG_OVERLAP=replace            # replace | queue | ignore
    CFG_DELAY=1.0                  # seconds to wait before playing (0 = instant)
    CFG_AUTO_PATH=true             # auto-add the CLI shim dir to the current user's PATH
    CFG_AUTO_UPDATE=true           # check GitHub for a newer version and notify (once/day)
    CFG_QUIET_HOURS=""             # "HH:MM-HH:MM" local time; empty = off
    CFG_SPEAK=false                # also speak the event aloud via native TTS
    CFG_EV_TASK_COMPLETE=success
    CFG_EV_USER_INPUT_REQUIRED=attention
    CFG_EV_PERMISSION_REQUIRED=attention
    CFG_EV_ERROR=alert
}

# Extract a scalar value for a unique key from our canonical config.json.
# Works without jq: all config keys are globally unique, so a line match is safe.
cn_json_scalar() {
    _key=$1; _file=$2
    [ -f "$_file" ] || return 1
    sed -n 's/.*"'"$_key"'"[[:space:]]*:[[:space:]]*"\{0,1\}\([^",}]*\)"\{0,1\}.*/\1/p' "$_file" \
        | head -n 1 | sed 's/[[:space:]]*$//'
}

cn_load_config() {
    cn_set_defaults
    [ -f "$CONFIG_FILE" ] || return 0
    # Parse the WHOLE config in a SINGLE awk pass (one process) instead of dozens of
    # sed/head pipelines — Git Bash process creation is slow, and this is the hot path.
    # Emits `key=value` for each scalar (one key per line, as both writers produce).
    _kv=$(awk '
    {
      line = $0
      # Scan EVERY "key": value pair on the line (works for pretty one-per-line
      # AND compact/minified JSON where many keys share a line).
      while (match(line, /"[A-Za-z_]+"[ \t]*:/)) {
        kseg = substr(line, RSTART + 1)
        key  = substr(kseg, 1, index(kseg, "\"") - 1)
        rest = substr(line, RSTART + RLENGTH)     # everything after the colon
        sub(/^[ \t]+/, "", rest)
        c1 = substr(rest, 1, 1)
        if (c1 == "{") {                          # object open: descend, keep scanning
          line = substr(rest, 2)
          continue
        } else if (c1 == "\"") {                  # quoted string value
          rest = substr(rest, 2)
          vend = index(rest, "\"")
          val  = (vend > 0) ? substr(rest, 1, vend - 1) : rest
          line = (vend > 0) ? substr(rest, vend + 1) : ""
        } else {                                   # bare value (number/bool)
          m2 = match(rest, /[,}]/)
          if (m2 > 0) { val = substr(rest, 1, m2 - 1); line = substr(rest, m2) }
          else        { val = rest;                   line = "" }
          sub(/[ \t\r]+$/, "", val)
        }
        if (val != "") print key "=" val
      }
    }' "$CONFIG_FILE")
    # Assign with shell builtins only (no forks in this loop).
    while IFS= read -r _line; do
        [ -n "$_line" ] || continue
        _k=${_line%%=*}; _v=${_line#*=}
        case "$_k" in
            enabled)              CFG_ENABLED=$_v ;;
            mode)                 CFG_MODE=$_v ;;
            volume)               CFG_VOLUME=$_v ;;
            max_play_seconds)     CFG_MAXSEC=$_v ;;
            fade_out)             CFG_FADE=$_v ;;
            cooldown_ms)          CFG_COOLDOWN=$_v ;;
            complete_debounce_ms) CFG_DEBOUNCE=$_v ;;
            overlap)              CFG_OVERLAP=$_v ;;
            delay_seconds)        CFG_DELAY=$_v ;;
            auto_path)            CFG_AUTO_PATH=$_v ;;
            auto_update)          CFG_AUTO_UPDATE=$_v ;;
            quiet_hours)          CFG_QUIET_HOURS=$_v ;;
            speak)                CFG_SPEAK=$_v ;;
            task_complete)        CFG_EV_TASK_COMPLETE=$_v ;;
            user_input_required)  CFG_EV_USER_INPUT_REQUIRED=$_v ;;
            permission_required)  CFG_EV_PERMISSION_REQUIRED=$_v ;;
            error)                CFG_EV_ERROR=$_v ;;
        esac
    done <<EOF
$_kv
EOF
    return 0
}

# Write the whole config.json from the current CFG_* variables (canonical form).
cn_save_config() {
    cn_ensure_dirs
    _tmp="$CONFIG_FILE.tmp.$$"
    cat > "$_tmp" <<EOF
{
  "version": $CFG_VERSION,
  "enabled": $CFG_ENABLED,
  "mode": "$CFG_MODE",
  "volume": $CFG_VOLUME,
  "max_play_seconds": $CFG_MAXSEC,
  "fade_out": $CFG_FADE,
  "cooldown_ms": $CFG_COOLDOWN,
  "complete_debounce_ms": $CFG_DEBOUNCE,
  "overlap": "$CFG_OVERLAP",
  "delay_seconds": $CFG_DELAY,
  "auto_path": $CFG_AUTO_PATH,
  "auto_update": $CFG_AUTO_UPDATE,
  "quiet_hours": "$CFG_QUIET_HOURS",
  "speak": $CFG_SPEAK,
  "events": {
    "task_complete": "$CFG_EV_TASK_COMPLETE",
    "user_input_required": "$CFG_EV_USER_INPUT_REQUIRED",
    "permission_required": "$CFG_EV_PERMISSION_REQUIRED",
    "error": "$CFG_EV_ERROR"
  }
}
EOF
    mv "$_tmp" "$CONFIG_FILE" 2>/dev/null || { cp "$_tmp" "$CONFIG_FILE"; rm -f "$_tmp"; }
}

# Map an event name to the configured sound name.
cn_event_sound_name() {
    case "$1" in
        task_complete)        printf '%s\n' "$CFG_EV_TASK_COMPLETE" ;;
        user_input_required)  printf '%s\n' "$CFG_EV_USER_INPUT_REQUIRED" ;;
        permission_required)  printf '%s\n' "$CFG_EV_PERMISSION_REQUIRED" ;;
        error)                printf '%s\n' "$CFG_EV_ERROR" ;;
        *)                    printf '%s\n' "default" ;;
    esac
}

# Map an event name to a priority (higher = more important / can interrupt).
cn_event_priority() {
    case "$1" in
        permission_required) printf '3\n' ;;
        user_input_required) printf '2\n' ;;
        error)               printf '2\n' ;;
        task_complete)       printf '1\n' ;;
        *)                   printf '1\n' ;;
    esac
}

# Resolve a sound *name* (or explicit path) to an actual file path.
# Search order: explicit path -> user custom dir -> bundled sounds -> bundled default.
cn_resolve_sound() {
    _name=$1
    if [ -f "$_name" ]; then printf '%s\n' "$_name"; return 0; fi
    for _ext in wav mp3 m4a ogg aac flac wma; do
        if [ -f "$CUSTOM_SOUNDS_DIR/$_name.$_ext" ]; then
            printf '%s\n' "$CUSTOM_SOUNDS_DIR/$_name.$_ext"; return 0
        fi
    done
    for _f in "$PLUGIN_ROOT/sounds/$_name".* "$PLUGIN_ROOT/sounds"/*/"$_name".*; do
        [ -f "$_f" ] && { printf '%s\n' "$_f"; return 0; }
    done
    # Fall back to bundled default.
    if [ -f "$PLUGIN_ROOT/sounds/default.wav" ]; then
        printf '%s\n' "$PLUGIN_ROOT/sounds/default.wav"; return 0
    fi
    return 1
}

# List built-in sound names (one per line).
cn_list_builtin() {
    for _f in "$PLUGIN_ROOT/sounds"/*.wav "$PLUGIN_ROOT/sounds"/*/*.wav; do
        [ -f "$_f" ] || continue
        _b=$(basename -- "$_f"); printf '%s\n' "${_b%.*}"
    done
}

# ----------------------------------------------------------------------------
# Snooze (timed Do-Not-Disturb) and Quiet hours.
# ----------------------------------------------------------------------------

# Milliseconds remaining on an active snooze (0 if none/expired). Auto-cleans.
cn_snooze_remaining_ms() {
    [ -f "$SNOOZE_FILE" ] || { printf '0\n'; return 0; }
    _until=$(head -n1 "$SNOOZE_FILE" 2>/dev/null)
    case "$_until" in ''|*[!0-9]*) rm -f "$SNOOZE_FILE" 2>/dev/null; printf '0\n'; return 0 ;; esac
    _now=$(cn_now_ms)
    if [ "$_now" -lt "$_until" ] 2>/dev/null; then
        printf '%s\n' "$(( _until - _now ))"
    else
        rm -f "$SNOOZE_FILE" 2>/dev/null
        printf '0\n'
    fi
}

# "HH:MM" -> minutes since midnight (empty on invalid). Avoids octal on 08/09.
cn_hm_to_min() {
    case "$1" in *:*) : ;; *) return 1 ;; esac
    _h=${1%%:*}; _m=${1##*:}
    case "$_h$_m" in ''|*[!0-9]*) return 1 ;; esac
    case "$_h" in 0?) _h=${_h#0} ;; esac
    case "$_m" in 0?) _m=${_m#0} ;; esac
    printf '%s\n' "$(( _h * 60 + _m ))"
}

# Returns 0 if the current local time is inside CFG_QUIET_HOURS ("HH:MM-HH:MM").
cn_in_quiet_hours() {
    [ -n "$CFG_QUIET_HOURS" ] || return 1
    case "$CFG_QUIET_HOURS" in *-*) : ;; *) return 1 ;; esac
    _sm=$(cn_hm_to_min "${CFG_QUIET_HOURS%-*}") || return 1
    _em=$(cn_hm_to_min "${CFG_QUIET_HOURS#*-}") || return 1
    [ -n "$_sm" ] && [ -n "$_em" ] || return 1
    _nm=$(cn_hm_to_min "$(date +%H:%M 2>/dev/null)") || return 1
    if [ "$_sm" -le "$_em" ]; then
        [ "$_nm" -ge "$_sm" ] && [ "$_nm" -lt "$_em" ]
    else
        # Window wraps past midnight (e.g. 22:00-08:00).
        [ "$_nm" -ge "$_sm" ] || [ "$_nm" -lt "$_em" ]
    fi
}

# List custom sound names (one per line).
cn_list_custom() {
    [ -d "$CUSTOM_SOUNDS_DIR" ] || return 0
    for _f in "$CUSTOM_SOUNDS_DIR"/*; do
        [ -f "$_f" ] || continue
        _b=$(basename -- "$_f"); printf '%s\n' "${_b%.*}"
    done
}
