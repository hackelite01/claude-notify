#!/bin/sh
# claude-notify - update checker/notifier. Sourced after common.sh + desktop.sh,
# and also run directly by the SessionStart hook as: update.sh auto
#
# When `auto_update` is on, this checks GitHub (at most once/day, best-effort) for a
# newer plugin version and NOTIFIES you (desktop + log). It deliberately does NOT
# silently replace the running plugin — applying an update is one command
# (`claude-notify update`) or Claude Code's own per-marketplace auto-update.
#
# The only network call in the whole plugin lives here, is off-able (auto_update
# false), sends no user data, and only fetches a public version string.

# Installed version, from the plugin's own manifest.
cn_installed_version() {
    _f="$PLUGIN_ROOT/.claude-plugin/plugin.json"
    [ -f "$_f" ] || { printf '0.0.0'; return 0; }
    _v=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9][0-9.]*\)".*/\1/p' "$_f" | head -n1)
    printf '%s' "${_v:-0.0.0}"
}

# Derive the raw.githubusercontent base from the manifest's repository URL.
cn_repo_raw_base() {
    _f="$PLUGIN_ROOT/.claude-plugin/plugin.json"
    [ -f "$_f" ] || return 1
    _repo=$(sed -n 's/.*"repository"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$_f" | head -n1)
    _slug=$(printf '%s' "$_repo" | sed -e 's#https\{0,1\}://github.com/##' -e 's#\.git$##' -e 's#/$##')
    case "$_slug" in */*) printf 'https://raw.githubusercontent.com/%s' "$_slug" ;; *) return 1 ;; esac
}

# Best-effort HTTP GET (curl -> wget). Short timeout; prints body or fails.
cn_fetch_url() {
    if command -v curl >/dev/null 2>&1; then curl -fsSL --max-time 6 "$1" 2>/dev/null && return 0; fi
    if command -v wget >/dev/null 2>&1; then wget -qO- --timeout=6 "$1" 2>/dev/null && return 0; fi
    return 1
}

# Latest published version (or the test override CLAUDE_NOTIFY_FAKE_LATEST).
cn_remote_version() {
    if [ -n "${CLAUDE_NOTIFY_FAKE_LATEST:-}" ]; then printf '%s' "$CLAUDE_NOTIFY_FAKE_LATEST"; return 0; fi
    _base=$(cn_repo_raw_base) || return 1
    for _br in main master; do
        _json=$(cn_fetch_url "$_base/$_br/.claude-plugin/plugin.json") || continue
        [ -n "$_json" ] || continue
        _v=$(printf '%s' "$_json" | sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9][0-9.]*\)".*/\1/p' | head -n1)
        [ -n "$_v" ] && { printf '%s' "$_v"; return 0; }
    done
    return 1
}

# cn_ver_gt A B  -> success (0) if semver A is strictly greater than B.
cn_ver_gt() {
    awk -v a="$1" -v b="$2" 'BEGIN{
        na=split(a,A,"."); nb=split(b,B,".")
        for (i=1;i<=3;i++){ x=(i<=na)?A[i]+0:0; y=(i<=nb)?B[i]+0:0; if(x>y)exit 0; if(x<y)exit 1 }
        exit 1
    }'
}

# Check for an update (rate-limited to once/24h unless "force"), notify once per version.
cn_update_check() {
    _force=${1:-}
    if [ "$_force" != force ] && [ -f "$UPDATE_CHECK_FILE" ]; then
        _last=$(head -n1 "$UPDATE_CHECK_FILE" 2>/dev/null)
        case "$_last" in ''|*[!0-9]*) _last=0 ;; esac
        if [ "$(( $(cn_now_ms) - _last ))" -lt 86400000 ] 2>/dev/null; then
            cn_log INFO "UPDATE check skipped (checked <24h ago)"; return 0
        fi
    fi
    printf '%s\n' "$(cn_now_ms)" > "$UPDATE_CHECK_FILE" 2>/dev/null || true

    _inst=$(cn_installed_version)
    _rem=$(cn_remote_version) || { cn_log INFO "UPDATE check: GitHub unreachable (skipped)"; return 0; }
    cn_log INFO "UPDATE check installed=$_inst latest=$_rem"

    if cn_ver_gt "$_rem" "$_inst"; then
        printf '%s\n' "$_rem" > "$UPDATE_AVAIL_FILE" 2>/dev/null || true
        cn_log INFO "UPDATE available version=$_rem installed=$_inst"
        _notified=$(head -n1 "$UPDATE_NOTIFIED_FILE" 2>/dev/null)
        if [ "$_notified" != "$_rem" ]; then
            cn_desktop_notify "claude-notify update" "v$_rem is available (you have $_inst). Run: claude-notify update"
            printf '%s\n' "$_rem" > "$UPDATE_NOTIFIED_FILE" 2>/dev/null || true
        fi
    else
        rm -f "$UPDATE_AVAIL_FILE" 2>/dev/null || true
        cn_log INFO "UPDATE none (up to date)"
    fi
}

# Apply the update via the Claude CLI (user-initiated). Falls back to printing the
# in-app commands when the `claude` binary isn't on PATH here.
cn_update_apply() {
    _mp="claude-notify-marketplace"; _pl="claude-notify@$_mp"
    if command -v claude >/dev/null 2>&1; then
        printf 'Checking for updates and applying...\n'
        claude plugin marketplace update "$_mp" >/dev/null 2>&1 || true
        if claude plugin update "$_pl" 2>&1; then
            printf '✓ Done. Run /reload-plugins (or restart Claude Code) to load the new version.\n'
            rm -f "$UPDATE_AVAIL_FILE" "$UPDATE_NOTIFIED_FILE" 2>/dev/null || true
        else
            printf 'Update finished with warnings — check: claude plugin list\n'
        fi
    else
        printf 'The `claude` CLI is not on PATH here. In Claude Code, run:\n'
        printf '  /plugin marketplace update claude-notify-marketplace\n'
        printf '  /plugin update claude-notify@claude-notify-marketplace\n'
        printf 'Then /reload-plugins to apply.\n'
    fi
}

# Direct invocation (SessionStart hook / CLI passthrough): auto | check | apply
if [ "${CN_UPDATE_SOURCED:-}" != 1 ]; then
    case "${1:-}" in
        auto|check|apply)
            CN_LIB_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
            . "$CN_LIB_DIR/common.sh"
            . "$CN_LIB_DIR/desktop.sh"
            cn_init_paths; cn_ensure_dirs; cn_load_config
            case "$1" in
                auto)  [ "${CFG_AUTO_UPDATE:-true}" = "true" ] && cn_update_check || cn_log INFO "UPDATE auto-check disabled (auto_update=false)" ;;
                check) cn_update_check force ;;
                apply) cn_update_apply ;;
            esac ;;
    esac
fi
