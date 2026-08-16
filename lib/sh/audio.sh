#!/bin/sh
# claude-notify — audio backend for macOS and Linux (POSIX sh).
#
# macOS:  afplay (ships with the OS) — supports volume (-v) and max duration (-t).
# Linux:  first available of paplay / pw-play / ffplay / mpg123 / aplay / play(SoX).
#         Max duration is enforced with `timeout` when the player lacks a time flag.
#
# Design goals:
#   * Never block the caller — the player is always backgrounded.
#   * Never fail the caller — every path returns 0; problems are logged, not raised.
#   * Never touch the system master volume — only per-playback volume is set.
#
# cn_play_file <file> <volume 0-100> <max_seconds> <fade 0|1>
#   Prints the spawned player PID on stdout (or nothing if it could not start).

_cn_winpath() {  # convert a git-bash path to a Windows path when possible
    if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1" 2>/dev/null; else printf '%s' "$1"; fi
}

# Choose the Windows audio backend WITHOUT depending on PowerShell.
# Order: cscript+WMP (Windows Script Host, PowerShell-free) -> PowerShell
#        (only if available/allowed) -> cmd `start` -> console bell.
# The result is cached in state/ so we probe at most once per machine.
cn_win_backend() {
    _cache="$STATE_DIR/win_backend"
    if [ -f "$_cache" ]; then read _cb < "$_cache" 2>/dev/null; printf '%s' "$_cb"; return 0; fi
    _b=bell
    # 1) Windows Script Host + Windows Media Player COM (no PowerShell needed).
    #    Running the probe also fails cleanly if WSH is disabled by policy.
    if command -v cscript.exe >/dev/null 2>&1 && [ -f "$PLUGIN_ROOT/lib/win/probe.vbs" ]; then
        if cscript.exe //nologo //B "$(_cn_winpath "$PLUGIN_ROOT/lib/win/probe.vbs")" >/dev/null 2>&1; then
            _b=cscript
        fi
    fi
    # 2) PowerShell MediaPlayer (used only where PowerShell is allowed).
    if [ "$_b" = bell ] && [ -f "$PLUGIN_ROOT/lib/ps/Player.ps1" ]; then
        if command -v powershell.exe >/dev/null 2>&1 || command -v pwsh.exe >/dev/null 2>&1; then
            _b=powershell
        fi
    fi
    # 3) cmd `start` opens the default handler (no volume/duration control).
    if [ "$_b" = bell ] && command -v cmd.exe >/dev/null 2>&1; then
        _b=start
    fi
    mkdir -p "$STATE_DIR" 2>/dev/null || true
    printf '%s' "$_b" > "$_cache" 2>/dev/null || true
    printf '%s' "$_b"
}

# Detect the best available backend id for this machine.
cn_audio_backend() {
    if cn_is_windows; then printf 'windows(%s)\n' "$(cn_win_backend)"; return 0; fi
    _u=${_CN_UNAME:-$(uname -s 2>/dev/null || echo unknown)}
    case "$_u" in
        Darwin)
            command -v afplay >/dev/null 2>&1 && { printf 'afplay\n'; return 0; }
            ;;
        *)
            for _p in paplay pw-play ffplay mpg123 mpg321 aplay play; do
                command -v "$_p" >/dev/null 2>&1 && { printf '%s\n' "$_p"; return 0; }
            done
            ;;
    esac
    printf 'none\n'
}

# Play on Windows via the selected PowerShell-free-first backend. Prints the PID.
_cn_play_windows() {
    _file=$1; _vol=$2; _max=$3
    _winfile=$(_cn_winpath "$_file")
    _backend=$(cn_win_backend)
    case "$_backend" in
        cscript)
            _vbs=$(_cn_winpath "$PLUGIN_ROOT/lib/win/player.vbs")
            cscript.exe //nologo //B "$_vbs" "$_winfile" "$_vol" "$_max" >/dev/null 2>&1 &
            cn_log INFO "PLAYBACK backend=cscript(WMP) volume=${_vol}% max=${_max}s file=$_file"
            printf '%s\n' "$!" ;;
        powershell)
            _ps=$(command -v powershell.exe 2>/dev/null || command -v pwsh.exe 2>/dev/null)
            _psp=$(_cn_winpath "$PLUGIN_ROOT/lib/ps/Player.ps1")
            case "$_ps" in *powershell.exe) _sta=-Sta ;; *) _sta= ;; esac
            "$_ps" -NoProfile -ExecutionPolicy Bypass $_sta -File "$_psp" -Path "$_winfile" -Volume "$_vol" -MaxSeconds "$_max" >/dev/null 2>&1 &
            cn_log INFO "PLAYBACK backend=powershell(MediaPlayer) volume=${_vol}% max=${_max}s file=$_file"
            printf '%s\n' "$!" ;;
        start)
            cmd.exe //c start "" "$_winfile" >/dev/null 2>&1 &
            cn_log WARN "PLAYBACK backend=cmd-start (no volume/duration control) file=$_file"
            printf '%s\n' "$!" ;;
        *)
            printf '\007' >&2
            cn_log WARN "PLAYBACK backend=bell (no file player available; played console beep)" ;;
    esac
}

# Run "$@" in the background, enforcing a max duration, printing the PID.
_cn_bg_timeout() {
    _max=$1; shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$_max" "$@" >/dev/null 2>&1 &
        printf '%s\n' "$!"
    else
        # No `timeout`: run detached and schedule a kill.
        "$@" >/dev/null 2>&1 &
        _pid=$!
        ( sleep "$_max" 2>/dev/null; kill "$_pid" 2>/dev/null ) >/dev/null 2>&1 &
        printf '%s\n' "$_pid"
    fi
}

cn_play_file() {
    _file=$1; _vol=$2; _max=$3; _fade=$4
    [ -n "$_max" ] || _max=8

    if [ ! -f "$_file" ]; then
        cn_log WARN "audio: file not found: $_file"
        return 0
    fi

    if [ -n "${CLAUDE_NOTIFY_DRYRUN:-}" ]; then
        cn_log INFO "DRYRUN play file=$_file volume=$_vol max=${_max}s fade=$_fade"
        printf '%s\n' "$$"
        return 0
    fi

    # Windows: use the PowerShell-free-first backend chain.
    if cn_is_windows; then
        _cn_play_windows "$_file" "$_vol" "$_max"
        return 0
    fi

    _backend=$(cn_audio_backend)
    cn_log INFO "PLAYBACK backend=$_backend volume=${_vol}% max=${_max}s file=$_file"

    case "$_backend" in
        afplay)
            _v=$(awk "BEGIN{printf \"%.3f\", $_vol/100}")
            afplay -v "$_v" -t "$_max" "$_file" >/dev/null 2>&1 &
            printf '%s\n' "$!"
            ;;
        paplay)
            _pv=$(awk "BEGIN{printf \"%d\", ($_vol/100)*65536}")
            _cn_bg_timeout "$_max" paplay "--volume=$_pv" "$_file"
            ;;
        pw-play)
            _pv=$(awk "BEGIN{printf \"%.3f\", $_vol/100}")
            _cn_bg_timeout "$_max" pw-play "--volume=$_pv" "$_file"
            ;;
        ffplay)
            ffplay -nodisp -autoexit -loglevel quiet -volume "$_vol" -t "$_max" "$_file" >/dev/null 2>&1 &
            printf '%s\n' "$!"
            ;;
        mpg123|mpg321)
            _f=$(awk "BEGIN{printf \"%d\", ($_vol/100)*32768}")
            _cn_bg_timeout "$_max" "$_backend" -q -f "$_f" "$_file"
            ;;
        aplay)
            # ALSA: WAV only, no per-playback volume control.
            _cn_bg_timeout "$_max" aplay -q "$_file"
            ;;
        play)
            # SoX
            _v=$(awk "BEGIN{printf \"%.3f\", $_vol/100}")
            _cn_bg_timeout "$_max" play -q "$_file" vol "$_v"
            ;;
        none|*)
            cn_log WARN "audio: no supported player found (install pulseaudio/pipewire, or see docs/troubleshooting.md)"
            return 0
            ;;
    esac
    return 0
}

# Stop whatever is currently playing (best effort), using the recorded PID file.
cn_stop_current() {
    [ -f "$PID_FILE" ] || return 0
    _p=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$_p" ] || return 0
    kill "$_p" 2>/dev/null || true
    if cn_is_windows && command -v taskkill >/dev/null 2>&1; then
        taskkill //F //T //PID "$_p" >/dev/null 2>&1 || true
    fi
    cn_log INFO "PLAYBACK stopped pid=$_p"
    rm -f "$PID_FILE" 2>/dev/null || true
}

# Is a player currently alive (per the PID file)?
cn_player_alive() {
    [ -f "$PID_FILE" ] || return 1
    _p=$(cat "$PID_FILE" 2>/dev/null)
    [ -n "$_p" ] || return 1
    kill -0 "$_p" 2>/dev/null
}
