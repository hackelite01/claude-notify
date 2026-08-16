#!/bin/sh
# claude-notify - text-to-speech (spoken notifications). Sourced after common.sh + audio.sh.
#
# Windows: SAPI via cscript (Windows Script Host) - no PowerShell.
# macOS:   `say` (built in).
# Linux:   spd-say (speech-dispatcher) or espeak / espeak-ng if present.
# Always backgrounded (non-blocking) and best-effort (never fails the caller).

# cn_speak <text> [volume 0-100]
cn_speak() {
    _text=$1; _svol=${2:-100}
    [ -n "$_text" ] || return 0

    if [ -n "${CLAUDE_NOTIFY_DRYRUN:-}" ]; then
        cn_log INFO "DRYRUN speak text=\"$_text\" volume=$_svol"
        return 0
    fi

    if cn_is_windows; then
        if command -v cscript.exe >/dev/null 2>&1 && [ -f "$PLUGIN_ROOT/lib/win/speak.vbs" ]; then
            _vbs=$(_cn_winpath "$PLUGIN_ROOT/lib/win/speak.vbs")
            cscript.exe //nologo //B "$_vbs" "$_text" "$_svol" >/dev/null 2>&1 &
            cn_log INFO "SPEAK backend=sapi text=\"$_text\""
        else
            cn_log WARN "speak: cscript/SAPI unavailable"
        fi
        return 0
    fi

    case "${_CN_UNAME:-$(uname -s 2>/dev/null || echo unknown)}" in
        Darwin)
            if command -v say >/dev/null 2>&1; then
                say "$_text" >/dev/null 2>&1 &
                cn_log INFO "SPEAK backend=say text=\"$_text\""
            else
                cn_log WARN "speak: 'say' not found"
            fi ;;
        *)
            if command -v spd-say >/dev/null 2>&1; then
                spd-say -- "$_text" >/dev/null 2>&1 &
                cn_log INFO "SPEAK backend=spd-say"
            elif command -v espeak >/dev/null 2>&1; then
                espeak "$_text" >/dev/null 2>&1 &
                cn_log INFO "SPEAK backend=espeak"
            elif command -v espeak-ng >/dev/null 2>&1; then
                espeak-ng "$_text" >/dev/null 2>&1 &
                cn_log INFO "SPEAK backend=espeak-ng"
            else
                cn_log WARN "speak: no TTS engine (install speech-dispatcher or espeak)"
            fi ;;
    esac
    return 0
}
