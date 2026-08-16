#!/bin/sh
# claude-notify — notification worker (macOS/Linux; also runs under Git Bash).
#
# Invoked (detached) by bin/notify with a single semantic event argument:
#   task_complete | user_input_required | permission_required | error
#
# Responsibilities: enabled/mode gating, task_complete debounce (so a follow-up
# "needs input" notification wins instead of double-firing), cooldown/duplicate
# suppression, overlap policy (replace|queue|ignore), sound resolution, non-blocking
# playback, and optional desktop notification. It ALWAYS exits 0.

CN_LIB_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
. "$CN_LIB_DIR/common.sh"
. "$CN_LIB_DIR/audio.sh"
. "$CN_LIB_DIR/desktop.sh"
. "$CN_LIB_DIR/tts.sh"

cn_init_paths
cn_ensure_dirs

event=${1:-task_complete}
cn_load_config

# Inline the tiny lookups (avoid a subshell fork per `$(func)` on the hot path).
case "$event" in
    permission_required) prio=3 ;;
    user_input_required) prio=2 ;;
    error)               prio=2 ;;
    *)                   prio=1 ;;
esac
case "$event" in
    task_complete)       sname=$CFG_EV_TASK_COMPLETE ;;
    user_input_required) sname=$CFG_EV_USER_INPUT_REQUIRED ;;
    permission_required) sname=$CFG_EV_PERMISSION_REQUIRED ;;
    error)               sname=$CFG_EV_ERROR ;;
    *)                   sname=default ;;
esac

# --- gates ------------------------------------------------------------------
if [ "$CFG_ENABLED" != "true" ]; then
    cn_log INFO "SUPPRESS event=$event reason=disabled"
    exit 0
fi
if [ "$CFG_MODE" = "silent" ]; then
    cn_log INFO "SUPPRESS event=$event reason=silent-mode"
    exit 0
fi

# Snooze (timed Do-Not-Disturb). Only pay the subshell cost if a snooze exists.
if [ -f "$SNOOZE_FILE" ]; then
    _snz=$(cn_snooze_remaining_ms)
    if [ "${_snz:-0}" -gt 0 ] 2>/dev/null; then
        cn_log INFO "SUPPRESS event=$event reason=snoozed remaining=$(( _snz / 1000 ))s"
        exit 0
    fi
fi

# Quiet hours.
if cn_in_quiet_hours; then
    cn_log INFO "SUPPRESS event=$event reason=quiet-hours window=$CFG_QUIET_HOURS"
    exit 0
fi

cn_log INFO "EVENT event=$event priority=$prio"

# --- task_complete debounce -------------------------------------------------
# Wait briefly; if a higher-priority notification (input/permission) got played
# after we were scheduled, drop the completion sound to avoid a double chime.
if [ "$event" = "task_complete" ] && [ "${CFG_DEBOUNCE:-0}" -gt 0 ] 2>/dev/null; then
    sched=$(cn_now_ms)
    _s=$(awk "BEGIN{printf \"%.3f\", $CFG_DEBOUNCE/1000}")
    sleep "$_s" 2>/dev/null || true
    if [ -f "$STATE_FILE" ]; then
        read _lts _lprio _levent < "$STATE_FILE" 2>/dev/null || true
        if [ -n "${_lts:-}" ] && [ "$_lts" -ge "$sched" ] 2>/dev/null && [ "${_lprio:-0}" -gt 1 ] 2>/dev/null; then
            cn_log INFO "SUPPRESS event=task_complete reason=superseded-by=${_levent:-?}"
            exit 0
        fi
    fi
fi

# --- lock (atomic mkdir) ----------------------------------------------------
# Clear an obviously stale lock (older than ~1 min) so a crashed worker can't wedge us.
if [ -d "$LOCK_DIR" ]; then
    find "$LOCK_DIR" -maxdepth 0 -mmin +1 -exec rmdir {} \; 2>/dev/null || true
fi
_haslock=0; _tries=0
while :; do
    if mkdir "$LOCK_DIR" 2>/dev/null; then _haslock=1; break; fi
    _tries=$((_tries + 1))
    [ "$_tries" -ge 50 ] && break        # ~1s ceiling; proceed rather than deadlock
    sleep 0.02 2>/dev/null || true
done
[ "$_haslock" = 1 ] && trap 'rmdir "$LOCK_DIR" 2>/dev/null || true' EXIT INT TERM

# --- cooldown / duplicate suppression ---------------------------------------
now=$(cn_now_ms)
if [ -f "$STATE_FILE" ]; then
    read _lts _lprio _levent < "$STATE_FILE" 2>/dev/null || true
    if [ -n "${_lts:-}" ]; then
        _delta=$(( now - _lts ))
        if [ "$_delta" -lt "${CFG_COOLDOWN:-0}" ] 2>/dev/null && [ "$prio" -le "${_lprio:-0}" ] 2>/dev/null; then
            cn_log INFO "SUPPRESS event=$event reason=cooldown delta=${_delta}ms window=${CFG_COOLDOWN}ms prio=${prio}<=${_lprio}"
            [ "$_haslock" = 1 ] && { rmdir "$LOCK_DIR" 2>/dev/null || true; trap - EXIT INT TERM; }
            exit 0
        fi
    fi
fi

# Record this play as the new "last".
printf '%s %s %s\n' "$now" "$prio" "$event" > "$STATE_FILE" 2>/dev/null || true

# Release the lock before the (potentially long) playback.
[ "$_haslock" = 1 ] && { rmdir "$LOCK_DIR" 2>/dev/null || true; trap - EXIT INT TERM; }

# --- optional deliberate pre-play delay -------------------------------------
# Runs in this detached worker, so it never blocks Claude — it just holds the
# sound. Set delay_seconds to 0 for instant playback.
case "${CFG_DELAY:-0}" in
    ''|0|0.0|0.00) : ;;
    *) cn_log INFO "DELAY waiting=${CFG_DELAY}s event=$event"; sleep "$CFG_DELAY" 2>/dev/null || true ;;
esac

# --- overlap policy ---------------------------------------------------------
if cn_player_alive; then
    case "$CFG_OVERLAP" in
        ignore)
            cn_log INFO "SUPPRESS event=$event reason=overlap-ignore"
            exit 0 ;;
        queue)
            _w=0; _cap=$(( (CFG_MAXSEC + 1) * 10 ))
            while cn_player_alive; do
                sleep 0.1 2>/dev/null || true
                _w=$((_w + 1)); [ "$_w" -ge "$_cap" ] && break
            done ;;
        replace|*)
            cn_stop_current ;;
    esac
fi

# --- resolve + play ---------------------------------------------------------
sfile=$(cn_resolve_sound "$sname") || {
    cn_log WARN "SOUND unresolved name=$sname event=$event (check custom sounds or config)"
    exit 0
}
cn_log INFO "SOUND event=$event name=$sname file=$sfile"

if [ "$CFG_FADE" = "true" ]; then _fade=1; else _fade=0; fi
pid=$(cn_play_file "$sfile" "$CFG_VOLUME" "$CFG_MAXSEC" "$_fade")
if [ -n "$pid" ]; then
    printf '%s\n' "$pid" > "$PID_FILE" 2>/dev/null || true
fi

# --- optional desktop notification ------------------------------------------
if [ "$CFG_MODE" = "sound-and-desktop" ]; then
    cn_desktop_notify "Claude Code" "$(cn_event_message "$event")"
fi

# --- optional spoken notification -------------------------------------------
if [ "$CFG_SPEAK" = "true" ]; then
    cn_speak "$(cn_event_message "$event")" "$CFG_VOLUME"
fi

exit 0
