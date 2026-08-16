#!/bin/sh
# claude-notify — native desktop notifications for macOS and Linux (POSIX sh).
#
# macOS: osascript (built in).
# Linux: notify-send (libnotify) if present; otherwise silently skipped and logged.
# Never fails the caller.

# cn_desktop_notify <title> <message>
cn_desktop_notify() {
    _title=$1; _msg=$2

    if [ -n "${CLAUDE_NOTIFY_DRYRUN:-}" ]; then
        cn_log INFO "DRYRUN desktop-notify title=\"$_title\" msg=\"$_msg\""
        return 0
    fi

    _u=$(uname -s 2>/dev/null || echo unknown)
    case "$_u" in
        MINGW*|MSYS*|CYGWIN*|Windows_NT)
            # PowerShell-free first: a WSH popup (works on all editions incl. Home).
            if command -v wscript.exe >/dev/null 2>&1 && [ -f "$PLUGIN_ROOT/lib/win/notify.vbs" ]; then
                if command -v cygpath >/dev/null 2>&1; then _nvbs=$(cygpath -w "$PLUGIN_ROOT/lib/win/notify.vbs"); else _nvbs="$PLUGIN_ROOT/lib/win/notify.vbs"; fi
                wscript.exe //B "$_nvbs" "$_title" "$_msg" >/dev/null 2>&1 &
                cn_log INFO "DESKTOP shown (WSH popup)"
            elif command -v msg.exe >/dev/null 2>&1; then
                msg.exe "*" //TIME:5 "$_title: $_msg" >/dev/null 2>&1 || true
                cn_log INFO "DESKTOP shown (msg.exe)"
            else
                cn_log WARN "desktop: no WSH/msg available; skipping popup (audio still played)"
            fi
            ;;
        Darwin)
            if command -v osascript >/dev/null 2>&1; then
                # Escape double quotes for AppleScript.
                _t=$(printf '%s' "$_title" | sed 's/"/\\"/g')
                _m=$(printf '%s' "$_msg"   | sed 's/"/\\"/g')
                osascript -e "display notification \"$_m\" with title \"$_t\"" >/dev/null 2>&1 || true
                cn_log INFO "DESKTOP shown (osascript)"
            else
                cn_log WARN "desktop: osascript not available"
            fi
            ;;
        *)
            if command -v notify-send >/dev/null 2>&1; then
                notify-send -a "Claude Code" "$_title" "$_msg" >/dev/null 2>&1 || true
                cn_log INFO "DESKTOP shown (notify-send)"
            else
                cn_log WARN "desktop: notify-send not found; skipping desktop popup (audio still played)"
            fi
            ;;
    esac
    return 0
}

# Human-readable message for each event.
cn_event_message() {
    case "$1" in
        task_complete)        printf 'Task completed\n' ;;
        user_input_required)  printf 'Waiting for your input\n' ;;
        permission_required)  printf 'Permission required\n' ;;
        error)                printf 'An error occurred\n' ;;
        *)                    printf 'Notification\n' ;;
    esac
}
