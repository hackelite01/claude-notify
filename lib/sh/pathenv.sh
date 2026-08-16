#!/bin/sh
# claude-notify - automatic, per-user PATH setup (POSIX; runs under Git Bash too).
#
# The plugin lives in a VERSIONED cache dir (…/claude-notify/1.1.0/bin), which
# changes on every update. So instead of putting that path on PATH, we create a
# STABLE per-user shim directory in the data dir (…/claude-notify/bin) containing
# a tiny `claude-notify` launcher that forwards to whatever plugin version is
# currently installed (via a pointer file). We add only that stable dir to the
# CURRENT USER's PATH — never the system/admin PATH.
#
# Windows:  writes HKCU\Environment (user), via reg.exe. No PowerShell, no admin.
# macOS/Linux: appends an export line to the user's shell rc files.
#
# Everything here is idempotent, marker-guarded (one-time PATH edit), reversible
# (cn_path_remove), and never fails the caller.

# Requires common.sh to have been sourced and cn_init_paths called.

_cn_shim_dir() { printf '%s\n' "$DATA_DIR/bin"; }

# (Re)write the pointer + shim launchers so they target the current plugin root.
_cn_write_shims() {
    _shim=$(_cn_shim_dir)
    mkdir -p "$_shim" 2>/dev/null || true

    # Pointer to the currently-installed plugin root (refreshed every run so it
    # follows plugin updates automatically). Store a POSIX path on Windows so the
    # shim's path math (dirname/ls) works; the .cmd shim uses plugin_root_win.
    if cn_is_windows && command -v cygpath >/dev/null 2>&1; then
        cygpath -u "$PLUGIN_ROOT" > "$DATA_DIR/plugin_root" 2>/dev/null || printf '%s\n' "$PLUGIN_ROOT" > "$DATA_DIR/plugin_root"
    else
        printf '%s\n' "$PLUGIN_ROOT" > "$DATA_DIR/plugin_root" 2>/dev/null || true
    fi

    # POSIX launcher (Git Bash / macOS / Linux).
    cat > "$_shim/claude-notify" <<'SH'
#!/bin/sh
# claude-notify PATH shim -> forwards to the currently-installed plugin CLI.
_d=$(CDPATH= cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd)
_root=$(head -n1 "$_d/plugin_root" 2>/dev/null)
# Normalize a Windows-style pointer to a POSIX path so dirname/ls work under Git Bash.
case "$_root" in *\\*) command -v cygpath >/dev/null 2>&1 && _root=$(cygpath -u "$_root") ;; esac
if [ -z "$_root" ] || [ ! -f "$_root/bin/claude-notify" ]; then
    # Self-heal: a plugin update may have removed the pinned version dir before
    # the next session refreshed the pointer. Fall back to the newest sibling.
    if [ -n "$_root" ]; then
        _base=$(dirname "$_root")
        for _c in $( (ls -1 "$_base" 2>/dev/null | sort -V 2>/dev/null) || ls -1 "$_base" 2>/dev/null | sort); do
            [ -f "$_base/$_c/bin/claude-notify" ] && _root="$_base/$_c"
        done
    fi
fi
if [ -z "$_root" ] || [ ! -f "$_root/bin/claude-notify" ]; then
    echo "claude-notify: installed plugin not found (try reinstalling the plugin)" >&2
    exit 1
fi
exec sh "$_root/bin/claude-notify" "$@"
SH
    chmod +x "$_shim/claude-notify" 2>/dev/null || true

    # Windows .cmd launcher (for cmd.exe / PowerShell terminals). CRLF required.
    if cn_is_windows; then
        printf '@echo off\r\n' >  "$_shim/claude-notify.cmd"
        printf 'setlocal\r\n'  >> "$_shim/claude-notify.cmd"
        printf 'set /p ROOT=<"%%~dp0plugin_root_win"\r\n'      >> "$_shim/claude-notify.cmd"
        printf 'if not defined ROOT set /p ROOT=<"%%~dp0..\\plugin_root"\r\n' >> "$_shim/claude-notify.cmd"
        printf '"%%ROOT%%\\bin\\claude-notify.cmd" %%*\r\n'    >> "$_shim/claude-notify.cmd"
        # A Windows-form copy of the pointer so the .cmd can read a clean path.
        if command -v cygpath >/dev/null 2>&1; then
            cygpath -w "$PLUGIN_ROOT" > "$_shim/plugin_root_win" 2>/dev/null || true
        else
            printf '%s\n' "$PLUGIN_ROOT" > "$_shim/plugin_root_win" 2>/dev/null || true
        fi
    fi
}

# Add the stable shim dir to the current user's PATH (idempotent, user-scope).
cn_path_setup() {
    _force=${1:-}
    _shim=$(_cn_shim_dir)
    _cn_write_shims

    _marker="$DATA_DIR/.path_added"
    if [ -f "$_marker" ] && [ "$_force" != force ]; then
        cn_log INFO "PATH already set up (shim: $_shim)"
        return 0
    fi

    if cn_is_windows; then
        _win=$(cygpath -w "$_shim" 2>/dev/null || printf '%s' "$_shim")
        # Read the CURRENT user PATH (HKCU only) and append if not present.
        _cur=$(reg query "HKCU\\Environment" //v Path 2>/dev/null \
               | grep -iE 'REG_(EXPAND_)?SZ' \
               | sed -E 's/.*REG_(EXPAND_)?SZ[[:space:]]+//I' | tr -d '\r')
        _lc_cur=$(printf '%s' "$_cur" | tr 'A-Z' 'a-z')
        _lc_win=$(printf '%s' "$_win" | tr 'A-Z' 'a-z')
        case ";$_lc_cur;" in
            *";$_lc_win;"*)
                cn_log INFO "PATH already contains shim dir (user): $_win" ;;
            *)
                if [ -n "$_cur" ]; then _new="$_cur;$_win"; else _new="$_win"; fi
                if reg add "HKCU\\Environment" //v Path //t REG_EXPAND_SZ //d "$_new" //f >/dev/null 2>&1; then
                    cn_log INFO "PATH added to current user (HKCU): $_win"
                else
                    cn_log WARN "PATH: could not write HKCU\\Environment (skipped; run 'claude-notify path setup' later)"
                fi ;;
        esac
    else
        _line="export PATH=\"\$PATH:$_shim\"  # added by claude-notify"
        _added=0
        for _rc in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
            [ -f "$_rc" ] || continue
            if ! grep -q 'added by claude-notify' "$_rc" 2>/dev/null; then
                printf '\n%s\n' "$_line" >> "$_rc" && _added=1
            else
                _added=1
            fi
        done
        if [ "$_added" = 0 ]; then
            printf '\n%s\n' "$_line" >> "$HOME/.profile" 2>/dev/null && _added=1
        fi
        [ "$_added" = 1 ] && cn_log INFO "PATH added to current user via shell rc: $_shim" \
                          || cn_log WARN "PATH: could not update any shell rc file"
    fi

    : > "$_marker" 2>/dev/null || true
    return 0
}

# Remove what cn_path_setup added (user-scope only).
cn_path_remove() {
    _shim=$(_cn_shim_dir)
    if cn_is_windows; then
        _win=$(cygpath -w "$_shim" 2>/dev/null || printf '%s' "$_shim")
        _cur=$(reg query "HKCU\\Environment" //v Path 2>/dev/null \
               | grep -iE 'REG_(EXPAND_)?SZ' \
               | sed -E 's/.*REG_(EXPAND_)?SZ[[:space:]]+//I' | tr -d '\r')
        # Rebuild PATH without our entry (case-insensitive match).
        _new=$(printf '%s' "$_cur" | awk -v RS=';' -v d="$_win" 'BEGIN{IGNORECASE=1} { if (tolower($0) != tolower(d) && $0 != "") { out = (out=="") ? $0 : out";"$0 } } END{ print out }')
        reg add "HKCU\\Environment" //v Path //t REG_EXPAND_SZ //d "$_new" //f >/dev/null 2>&1 \
            && cn_log INFO "PATH entry removed (user): $_win"
    else
        for _rc in "$HOME/.zshrc" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.profile"; do
            [ -f "$_rc" ] || continue
            if grep -q 'added by claude-notify' "$_rc" 2>/dev/null; then
                _tmp="$_rc.cn.$$"
                grep -v 'added by claude-notify' "$_rc" > "$_tmp" 2>/dev/null && mv "$_tmp" "$_rc"
                cn_log INFO "PATH entry removed from $_rc"
            fi
        done
    fi
    rm -f "$DATA_DIR/.path_added" 2>/dev/null || true
    rm -rf "$_shim" 2>/dev/null || true
    printf 'Removed claude-notify from your user PATH. Open a new terminal for it to take effect.\n'
}

# When executed directly (not sourced): `pathenv.sh auto` is the SessionStart entry.
if [ "${CN_PATHENV_SOURCED:-}" != 1 ]; then
    case "${1:-}" in
        auto|setup|force)
            CN_LIB_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
            . "$CN_LIB_DIR/common.sh"
            cn_init_paths
            cn_ensure_dirs
            cn_load_config
            if [ "$1" = auto ] && [ "${CFG_AUTO_PATH:-true}" != "true" ]; then
                cn_log INFO "PATH auto-setup disabled (auto_path=false)"
                exit 0
            fi
            [ "$1" = force ] && cn_path_setup force || cn_path_setup
            ;;
    esac
fi
