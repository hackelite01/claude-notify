#!/bin/sh
# claude-notify — CLI implementation (macOS/Linux; also runs under Git Bash).
# Sourced by bin/claude-notify. All subcommands are dependency-free.

if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ] && [ -d "$CLAUDE_PLUGIN_ROOT/lib/sh" ]; then
    CN_LIB_DIR="$CLAUDE_PLUGIN_ROOT/lib/sh"
else
    CN_LIB_DIR=$(CDPATH= cd -- "$(dirname -- "$0")/../lib/sh" 2>/dev/null && pwd)
    [ -d "$CN_LIB_DIR" ] || CN_LIB_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)
fi
. "$CN_LIB_DIR/common.sh"
. "$CN_LIB_DIR/audio.sh"
. "$CN_LIB_DIR/desktop.sh"
. "$CN_LIB_DIR/tts.sh"
CN_PATHENV_SOURCED=1
. "$CN_LIB_DIR/pathenv.sh"
CN_UPDATE_SOURCED=1
. "$CN_LIB_DIR/update.sh"

cn_init_paths
cn_ensure_dirs

CN_VERSION="1.5.1"

# ---------------------------------------------------------------------------
cn_first_run_if_needed() {
    if [ ! -f "$CONFIG_FILE" ]; then
        cn_load_config          # loads defaults
        cn_save_config
        cn_log INFO "FIRST-RUN created default config at $CONFIG_FILE"
        return 0
    fi
    return 1
}

cn_bool_mark() { [ "$1" = "true" ] && printf '✓' || printf '✗'; }

cn_status() {
    cn_load_config
    printf '\nClaude Notify\n─────────────\n\n'
    printf 'Status:   %s\n' "$([ "$CFG_ENABLED" = true ] && echo Enabled || echo Disabled)"
    printf 'Mode:     %s\n' "$CFG_MODE"
    printf 'Volume:   %s%%\n' "$CFG_VOLUME"
    printf 'Max play: %ss   (fade: %s, overlap: %s)\n' "$CFG_MAXSEC" "$CFG_FADE" "$CFG_OVERLAP"
    printf 'Delay:    %ss\n' "$CFG_DELAY"
    printf 'Speak:    %s\n' "$CFG_SPEAK"
    printf 'Quiet:    %s\n' "${CFG_QUIET_HOURS:-off}"
    printf 'Auto-upd: %s\n' "$CFG_AUTO_UPDATE"
    if [ -f "$UPDATE_AVAIL_FILE" ]; then
        printf 'Update:   v%s available — run: claude-notify update\n' "$(head -n1 "$UPDATE_AVAIL_FILE" 2>/dev/null)"
    fi
    _snz=$(cn_snooze_remaining_ms)
    if [ "${_snz:-0}" -gt 0 ] 2>/dev/null; then
        printf 'Snoozed:  yes (%s min left)\n' "$(( (_snz + 59999) / 60000 ))"
    else
        printf 'Snoozed:  no\n'
    fi
    printf '\n'
    printf 'Task complete:      %s\n' "$CFG_EV_TASK_COMPLETE"
    printf 'Input required:     %s\n' "$CFG_EV_USER_INPUT_REQUIRED"
    printf 'Permission required:%s %s\n' '' "$CFG_EV_PERMISSION_REQUIRED"
    printf 'Error:              %s\n' "$CFG_EV_ERROR"
    _n=$(cn_list_custom | grep -c . 2>/dev/null || echo 0)
    printf '\nCustom sounds: %s\n' "$_n"
    printf 'Config: %s\n\n' "$CONFIG_FILE"
}

cn_cmd_list() {
    cn_load_config
    printf '\nAvailable notification sounds:\n\nBuilt-in:\n'
    cn_list_builtin | sort -u | while IFS= read -r s; do printf '  ✓ %s\n' "$s"; done
    printf '\nCustom:\n'
    if cn_list_custom | grep -q .; then
        cn_list_custom | sort -u | while IFS= read -r s; do printf '  ✓ %s\n' "$s"; done
    else
        printf '  (none — add one with: claude-notify add)\n'
    fi
    printf '\nCurrent configuration:\n\n'
    printf '  Task completed:       %s\n' "$CFG_EV_TASK_COMPLETE"
    printf '  User input required:  %s\n' "$CFG_EV_USER_INPUT_REQUIRED"
    printf '  Permission required:  %s\n' "$CFG_EV_PERMISSION_REQUIRED"
    printf '  Error:                %s\n' "$CFG_EV_ERROR"
    printf '  Volume:               %s%%\n' "$CFG_VOLUME"
    printf '  Mode:                 %s\n' "$CFG_MODE"
    printf '  Enabled:              %s\n\n' "$([ "$CFG_ENABLED" = true ] && echo yes || echo no)"
}

# Native file picker where available, else empty.
cn_pick_file() {
    _u=$(uname -s 2>/dev/null || echo unknown)
    case "$_u" in
        Darwin)
            osascript -e 'try
                POSIX path of (choose file with prompt "Select notification audio" of type {"mp3","wav","m4a","aac","aiff","caf"})
            end try' 2>/dev/null ;;
        *)
            if command -v zenity >/dev/null 2>&1; then
                zenity --file-selection --title="Select notification audio" 2>/dev/null
            elif command -v kdialog >/dev/null 2>&1; then
                kdialog --getopenfilename "$HOME" 2>/dev/null
            fi ;;
    esac
}

cn_cmd_add() {
    cn_load_config
    _name=$1; _file=$2
    if [ -z "$_file" ]; then
        printf 'Opening file picker (if available)...\n'
        _file=$(cn_pick_file)
    fi
    if [ -z "$_file" ]; then
        printf 'No file selected.\nUsage: claude-notify add [name] <path-to-audio>\n' >&2
        return 1
    fi
    if [ ! -f "$_file" ]; then
        printf 'File not found: %s\n' "$_file" >&2
        return 1
    fi
    _ext=$(printf '%s' "$_file" | sed 's/.*\.//' | tr 'A-Z' 'a-z')
    case "$_ext" in
        mp3|wav|m4a|ogg|aac|flac|wma|aiff|caf) : ;;
        *) printf 'Warning: unusual audio extension ".%s" — adding anyway.\n' "$_ext" ;;
    esac
    if [ -z "$_name" ]; then
        _b=$(basename -- "$_file"); _name=${_b%.*}
    fi
    mkdir -p "$CUSTOM_SOUNDS_DIR"
    cp "$_file" "$CUSTOM_SOUNDS_DIR/$_name.$_ext" || { printf 'Copy failed.\n' >&2; return 1; }
    printf '✓ Added custom sound "%s"  (%s)\n' "$_name" "$CUSTOM_SOUNDS_DIR/$_name.$_ext"
    printf 'Assign it with: claude-notify event <task_complete|user_input_required|permission_required|error> %s\n' "$_name"
    cn_log INFO "ADD custom sound name=$_name"
}

cn_cmd_remove() {
    _name=$1
    [ -n "$_name" ] || { printf 'Usage: claude-notify remove <name>\n' >&2; return 1; }
    _found=0
    for _f in "$CUSTOM_SOUNDS_DIR/$_name".*; do
        [ -f "$_f" ] || continue
        rm -f "$_f" && _found=1
    done
    if [ "$_found" = 1 ]; then
        printf '✓ Removed custom sound "%s"\n' "$_name"
        cn_log INFO "REMOVE custom sound name=$_name"
    else
        printf 'No custom sound named "%s".\n' "$_name" >&2
        return 1
    fi
}

cn_cmd_test() {
    cn_load_config
    _event=${1:-task_complete}
    _sname=$(cn_event_sound_name "$_event")
    _sfile=$(cn_resolve_sound "$_sname") || { printf 'Could not resolve sound "%s".\n' "$_sname" >&2; return 1; }
    printf 'Testing %s → sound "%s" (%s) at %s%% volume...\n' "$_event" "$_sname" "$_sfile" "$CFG_VOLUME"
    if [ "$CFG_FADE" = true ]; then _fade=1; else _fade=0; fi
    _pid=$(cn_play_file "$_sfile" "$CFG_VOLUME" "$CFG_MAXSEC" "$_fade")
    [ -n "$_pid" ] && printf '%s\n' "$_pid" > "$PID_FILE" 2>/dev/null || true
    if [ "$CFG_MODE" = "sound-and-desktop" ]; then
        cn_desktop_notify "Claude Code" "$(cn_event_message "$_event")"
    fi
    printf '✓ Playback dispatched.\n'
}

cn_cmd_enable()  { cn_load_config; CFG_ENABLED=true;  cn_save_config; printf '✓ Notifications enabled.\n'; }
cn_cmd_disable() { cn_load_config; CFG_ENABLED=false; cn_save_config; printf '✓ Notifications disabled.\n'; }

cn_cmd_volume() {
    cn_load_config
    if [ -z "$1" ]; then printf 'Volume: %s%%\n' "$CFG_VOLUME"; return 0; fi
    case "$1" in
        ''|*[!0-9]*) printf 'Volume must be an integer 0-100.\n' >&2; return 1 ;;
    esac
    if [ "$1" -lt 0 ] || [ "$1" -gt 100 ]; then printf 'Volume must be 0-100.\n' >&2; return 1; fi
    CFG_VOLUME=$1; cn_save_config; printf '✓ Volume set to %s%%.\n' "$1"
}

cn_cmd_mode() {
    cn_load_config
    case "$1" in
        sound|sound-and-desktop|silent) CFG_MODE=$1; cn_save_config; printf '✓ Mode set to %s.\n' "$1" ;;
        '') printf 'Mode: %s\n' "$CFG_MODE" ;;
        *) printf 'Mode must be one of: sound | sound-and-desktop | silent\n' >&2; return 1 ;;
    esac
}

cn_cmd_event() {
    cn_load_config
    _ev=$1; _sound=$2
    [ -n "$_ev" ] && [ -n "$_sound" ] || { printf 'Usage: claude-notify event <event> <sound-name>\n' >&2; return 1; }
    if ! cn_resolve_sound "$_sound" >/dev/null; then
        printf 'Warning: sound "%s" not found among built-in/custom sounds.\n' "$_sound" >&2
    fi
    case "$_ev" in
        task_complete)       CFG_EV_TASK_COMPLETE=$_sound ;;
        user_input_required) CFG_EV_USER_INPUT_REQUIRED=$_sound ;;
        permission_required) CFG_EV_PERMISSION_REQUIRED=$_sound ;;
        error)               CFG_EV_ERROR=$_sound ;;
        *) printf 'Unknown event "%s". Valid: task_complete, user_input_required, permission_required, error\n' "$_ev" >&2; return 1 ;;
    esac
    cn_save_config
    printf '✓ %s → %s\n' "$_ev" "$_sound"
}

cn_cmd_max() {
    cn_load_config
    case "$1" in ''|*[!0-9]*) printf 'Usage: claude-notify max <seconds>\n' >&2; return 1 ;; esac
    CFG_MAXSEC=$1; cn_save_config; printf '✓ Max playback set to %ss.\n' "$1"
}
cn_cmd_overlap() {
    cn_load_config
    case "$1" in replace|queue|ignore) CFG_OVERLAP=$1; cn_save_config; printf '✓ Overlap set to %s.\n' "$1" ;;
        *) printf 'Usage: claude-notify overlap <replace|queue|ignore>\n' >&2; return 1 ;; esac
}
cn_cmd_cooldown() {
    cn_load_config
    case "$1" in ''|*[!0-9]*) printf 'Usage: claude-notify cooldown <ms>\n' >&2; return 1 ;; esac
    CFG_COOLDOWN=$1; cn_save_config; printf '✓ Cooldown set to %sms.\n' "$1"
}

cn_cmd_delay() {
    cn_load_config
    if [ -z "$1" ] || [ "$1" = status ]; then printf 'Pre-play delay: %ss\n' "$CFG_DELAY"; return 0; fi
    _ok=1
    case "$1" in ''|.) _ok=0 ;; *[!0-9.]*) _ok=0 ;; *.*.*) _ok=0 ;; esac
    [ "$_ok" = 1 ] || { printf 'Usage: claude-notify delay <seconds>   (e.g. 0, 0.5, 1.0, 2)\n' >&2; return 1; }
    CFG_DELAY=$1; cn_save_config; printf '✓ Pre-play delay set to %ss (0 = instant).\n' "$1"
}

cn_cmd_config() {
    cn_load_config
    printf 'Config file: %s\n\n' "$CONFIG_FILE"
    if [ -f "$CONFIG_FILE" ]; then cat "$CONFIG_FILE"; else printf '(no config yet — run: claude-notify setup)\n'; fi
    printf '\n'
}

cn_cmd_logs() {
    if [ -f "$LOG_FILE" ]; then
        tail -n "${1:-40}" "$LOG_FILE"
    else
        printf 'No log file yet at %s\n' "$LOG_FILE"
    fi
}

cn_cmd_debug() {
    cn_load_config
    printf 'claude-notify debug\n-------------------\n'
    printf 'version:      %s\n' "$CN_VERSION"
    printf 'plugin root:  %s\n' "$PLUGIN_ROOT"
    printf 'data dir:     %s\n' "$DATA_DIR"
    printf 'config file:  %s\n' "$CONFIG_FILE"
    printf 'log file:     %s\n' "$LOG_FILE"
    printf 'os:           %s\n' "$(uname -s 2>/dev/null)"
    printf 'audio backend:%s %s\n' '' "$(cn_audio_backend)"
    printf 'desktop:      %s\n' "$(command -v notify-send >/dev/null 2>&1 && echo notify-send || (command -v osascript >/dev/null 2>&1 && echo osascript || echo none))"
    printf '\nRunning a DRY-RUN of each event (no audio):\n'
    for _e in task_complete user_input_required permission_required error; do
        _sn=$(cn_event_sound_name "$_e"); _sf=$(cn_resolve_sound "$_sn" 2>/dev/null || echo "UNRESOLVED")
        printf '  %-22s sound=%-12s file=%s\n' "$_e" "$_sn" "$_sf"
    done
    printf '\n'
}

cn_cmd_stop() { cn_stop_current; printf '✓ Stopped any current playback.\n'; }

cn_cmd_snooze() {
    _min=${1:-30}
    case "$_min" in ''|*[!0-9]*) printf 'Usage: claude-notify snooze <minutes>\n' >&2; return 1 ;; esac
    mkdir -p "$STATE_DIR" 2>/dev/null || true
    printf '%s\n' "$(( $(cn_now_ms) + _min * 60000 ))" > "$SNOOZE_FILE"
    printf '✓ Snoozed for %s min. Notifications resume automatically (or run: claude-notify unsnooze).\n' "$_min"
    cn_log INFO "SNOOZE set minutes=$_min"
}
cn_cmd_unsnooze() { rm -f "$SNOOZE_FILE" 2>/dev/null; printf '✓ Snooze cleared — notifications are active.\n'; }

cn_cmd_quiet() {
    cn_load_config
    case "${1:-status}" in
        status|'') printf 'Quiet hours: %s\n' "${CFG_QUIET_HOURS:-off}" ;;
        off|none|clear) CFG_QUIET_HOURS=""; cn_save_config; printf '✓ Quiet hours disabled.\n' ;;
        *)
            case "$1" in *-*) : ;; *) printf 'Usage: claude-notify quiet <HH:MM-HH:MM|off>\n' >&2; return 1 ;; esac
            if [ -z "$(cn_hm_to_min "${1%-*}" 2>/dev/null)" ] || [ -z "$(cn_hm_to_min "${1#*-}" 2>/dev/null)" ]; then
                printf 'Invalid time. Example: claude-notify quiet 22:00-08:00\n' >&2; return 1
            fi
            CFG_QUIET_HOURS=$1; cn_save_config; printf '✓ Quiet hours set to %s (local time).\n' "$1" ;;
    esac
}

cn_cmd_speak() {
    cn_load_config
    case "${1:-status}" in
        on|true|enable)  CFG_SPEAK=true;  cn_save_config; printf '✓ Spoken notifications enabled.\n' ;;
        off|false|disable) CFG_SPEAK=false; cn_save_config; printf '✓ Spoken notifications disabled.\n' ;;
        status|'') printf 'Spoken notifications: %s\n' "$CFG_SPEAK" ;;
        *) printf 'Usage: claude-notify speak <on|off>\n' >&2; return 1 ;;
    esac
}
cn_cmd_say() { cn_load_config; _t=${1:-Task completed}; cn_speak "$_t" "$CFG_VOLUME"; printf '✓ Spoke: "%s"\n' "$_t"; }

cn_cmd_test_all() {
    cn_load_config
    printf 'Previewing every event sound (at %s%% volume)...\n\n' "$CFG_VOLUME"
    for _e in task_complete user_input_required permission_required error; do
        _sn=$(cn_event_sound_name "$_e")
        _sf=$(cn_resolve_sound "$_sn" 2>/dev/null)
        printf '  > %-22s sound=%s\n' "$_e" "$_sn"
        if [ -n "$_sf" ]; then
            _pid=$(cn_play_file "$_sf" "$CFG_VOLUME" 3 0)
            [ -n "$_pid" ] && printf '%s\n' "$_pid" > "$PID_FILE" 2>/dev/null
        fi
        [ "$CFG_SPEAK" = true ] && cn_speak "$(cn_event_message "$_e")" "$CFG_VOLUME"
        [ -z "${CLAUDE_NOTIFY_DRYRUN:-}" ] && sleep 2
    done
    printf '\n✓ Previewed all event sounds.\n'
}

cn_cmd_autoupdate() {
    cn_load_config
    case "${1:-status}" in
        on|true|enable)  CFG_AUTO_UPDATE=true;  cn_save_config; printf '✓ Auto update-check enabled (checks GitHub ~once/day and notifies).\n' ;;
        off|false|disable) CFG_AUTO_UPDATE=false; cn_save_config; printf '✓ Auto update-check disabled (no network calls).\n' ;;
        status|'') printf 'Auto update-check: %s\n' "$CFG_AUTO_UPDATE" ;;
        *) printf 'Usage: claude-notify autoupdate <on|off>\n' >&2; return 1 ;;
    esac
}

cn_cmd_path() {
    cn_load_config
    case "${1:-status}" in
        setup|--setup|add|on)
            CFG_AUTO_PATH=true; cn_save_config
            cn_path_setup force
            printf '✓ Added claude-notify to your user PATH (current user only).\n'
            printf '  Open a NEW terminal, then just run: claude-notify\n' ;;
        remove|--remove|off)
            CFG_AUTO_PATH=false; cn_save_config
            cn_path_remove ;;
        status|'')
            _shim=$(_cn_shim_dir)
            printf 'Shim dir:  %s\n' "$_shim"
            printf 'auto_path: %s\n' "$CFG_AUTO_PATH"
            printf 'forwards → %s\n' "$(head -n1 "$DATA_DIR/plugin_root" 2>/dev/null || echo '(not set yet — starts a session first)')"
            if command -v claude-notify >/dev/null 2>&1; then
                printf 'On PATH:   yes\n'
            else
                printf 'On PATH:   not in THIS shell yet (open a new terminal, or run: claude-notify path setup)\n'
            fi ;;
        *) printf 'Usage: claude-notify path [status|setup|remove]\n' >&2; return 1 ;;
    esac
}

cn_prompt() {  # cn_prompt "Question" "default" -> echoes answer
    printf '%s [%s]: ' "$1" "$2" >&2
    read _ans
    [ -n "$_ans" ] && printf '%s\n' "$_ans" || printf '%s\n' "$2"
}

cn_cmd_setup() {
    cn_load_config
    printf '\nClaude Notify — setup wizard\n============================\n\n'
    _en=$(cn_prompt "1. Enable notifications? (true/false)" "$CFG_ENABLED"); CFG_ENABLED=$_en
    printf '\nAvailable sounds: '; cn_list_builtin | sort -u | tr '\n' ' '; cn_list_custom | sort -u | tr '\n' ' '; printf '\n\n'
    CFG_EV_TASK_COMPLETE=$(cn_prompt "2. Task-completed sound" "$CFG_EV_TASK_COMPLETE")
    CFG_EV_USER_INPUT_REQUIRED=$(cn_prompt "3. Input-required sound" "$CFG_EV_USER_INPUT_REQUIRED")
    CFG_EV_PERMISSION_REQUIRED=$(cn_prompt "4. Permission sound" "$CFG_EV_PERMISSION_REQUIRED")
    CFG_EV_ERROR=$(cn_prompt "5. Error sound" "$CFG_EV_ERROR")
    CFG_VOLUME=$(cn_prompt "6. Volume (0-100)" "$CFG_VOLUME")
    CFG_MAXSEC=$(cn_prompt "7. Max playback seconds" "$CFG_MAXSEC")
    _dt=$(cn_prompt "8. Enable desktop notifications too? (y/n)" "n")
    case "$_dt" in y|Y|yes) CFG_MODE=sound-and-desktop ;; *) [ "$CFG_MODE" = silent ] || CFG_MODE=sound ;; esac
    cn_save_config
    printf '\n✓ Saved to %s\n\n' "$CONFIG_FILE"
    _t=$(cn_prompt "9. Play a test sound now? (y/n)" "y")
    case "$_t" in y|Y|yes) cn_cmd_test task_complete ;; esac
}

cn_help() {
    cat <<'EOF'
claude-notify — audio notifications for Claude Code

USAGE
  claude-notify [command] [args]

COMMANDS
  (no command)              Show status summary
  list                      List built-in + custom sounds and current config
  add [name] [file]         Add a custom sound (native file picker if no path given)
  remove <name>             Remove a custom sound
  test [event]              Play a test sound (default: task_complete)
  test-all                  Preview every event's sound in sequence
  enable | disable          Turn notifications on/off
  snooze [minutes]          Mute temporarily (default 30 min), then auto-resume
  unsnooze                  Cancel an active snooze
  quiet <HH:MM-HH:MM|off>   Quiet hours — auto-silence during a daily window
  speak <on|off>            Spoken notifications (says the event aloud via TTS)
  say [text]                Speak a phrase now (test TTS)
  volume [0-100]            Get or set playback volume (does not touch system volume)
  mode <m>                  sound | sound-and-desktop | silent
  event <event> <sound>     Assign a sound to an event
  max <seconds>             Max playback duration (long songs are truncated)
  overlap <policy>          replace | queue | ignore  (when a sound is already playing)
  cooldown <ms>             Duplicate-suppression window
  delay [seconds]           Wait N seconds before playing (0 = instant; default 1.0)
  setup                     Interactive configuration wizard
  config                    Show the config file path and contents
  logs [n]                  Show the last n log lines (default 40)
  debug                     Print diagnostics + dry-run of each event
  stop                      Stop any sound currently playing
  path [status|setup|remove] Manage the CLI on your user PATH (auto on install)
  autoupdate <on|off>       Toggle the daily GitHub update-check (default on)
  check-update              Check GitHub for a newer version right now
  update                    Update the plugin to the latest version
  version | --version       Print version
  help    | --help          Show this help

EVENTS
  task_complete  user_input_required  permission_required  error

Config & custom sounds live in your user data dir (see: claude-notify debug),
never inside the plugin folder, so they survive plugin updates.
EOF
}

cn_main() {
    cn_first_run_if_needed >/dev/null 2>&1 || true
    _cmd=${1:-status}; shift 2>/dev/null || true
    case "$_cmd" in
        status|'')                 cn_status ;;
        list|ls)                   cn_cmd_list ;;
        add|add-music)             cn_cmd_add "$@" ;;
        remove|rm)                 cn_cmd_remove "$@" ;;
        test)                      cn_cmd_test "$@" ;;
        enable|on)                 cn_cmd_enable ;;
        disable|off)               cn_cmd_disable ;;
        volume|vol)                cn_cmd_volume "$@" ;;
        mode)                      cn_cmd_mode "$@" ;;
        event)                     cn_cmd_event "$@" ;;
        max|max-seconds)           cn_cmd_max "$@" ;;
        overlap)                   cn_cmd_overlap "$@" ;;
        cooldown)                  cn_cmd_cooldown "$@" ;;
        delay)                     cn_cmd_delay "$@" ;;
        setup|wizard)              cn_cmd_setup ;;
        config)                    cn_cmd_config ;;
        logs|log)                  cn_cmd_logs "$@" ;;
        debug|doctor)              cn_cmd_debug ;;
        stop)                      cn_cmd_stop ;;
        path)                      cn_cmd_path "$@" ;;
        autoupdate|auto-update)    cn_cmd_autoupdate "$@" ;;
        update|upgrade)            cn_update_apply ;;
        check-update|check-updates) cn_update_check force ;;
        snooze|dnd)                cn_cmd_snooze "$@" ;;
        unsnooze|resume)           cn_cmd_unsnooze ;;
        quiet|quiet-hours)         cn_cmd_quiet "$@" ;;
        speak|voice)               cn_cmd_speak "$@" ;;
        say)                       cn_cmd_say "$@" ;;
        test-all|preview)          cn_cmd_test_all ;;
        version|--version|-v)      printf 'claude-notify %s\n' "$CN_VERSION" ;;
        help|--help|-h)            cn_help ;;
        *) printf 'Unknown command: %s\n\n' "$_cmd" >&2; cn_help; return 1 ;;
    esac
}
