#!/bin/sh
# Snapshot GitHub traffic (clones + views) into a CSV so the data outlives
# GitHub's 14-day rolling window.
#
# Clones are the useful signal here: `/plugin marketplace add` performs a
# `git clone`, so clone counts track installs. Views come from the repo page.
#
# Run locally:   sh scripts/collect-traffic.sh
# In CI:         .github/workflows/traffic.yml (daily)
#
# Requires the `gh` CLI authenticated as a *user* with admin access to the repo.
# The traffic API is owner-only and rejects Actions' built-in GITHUB_TOKEN with
# 403, so CI needs a PAT in the TRAFFIC_TOKEN secret. Reads REPO/OUT from env.
set -eu

fail() {
    echo "collect-traffic: $1 traffic fetch failed for $REPO." >&2
    echo "  The traffic API needs a user token with repo admin access." >&2
    echo "  In CI: add a PAT as the TRAFFIC_TOKEN secret (fine-grained tokens" >&2
    echo "  need Administration: Read and Contents: Read and write)." >&2
    echo "  Locally: gh auth login, as a user who owns the repo." >&2
    exit 1
}

REPO=${REPO:-hackelite01/claude-notify}
OUT=${OUT:-metrics/traffic.csv}
HEADER='date,clones,unique_clones,views,unique_views'

mkdir -p "$(dirname "$OUT")"
[ -f "$OUT" ] || printf '%s\n' "$HEADER" > "$OUT"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

# Both endpoints return the last 14 days, one entry per UTC day.
gh api "repos/$REPO/traffic/clones" \
    --jq '.clones[] | [(.timestamp[0:10]), .count, .uniques] | @tsv' > "$tmp/clones" || fail clone
gh api "repos/$REPO/traffic/views" \
    --jq '.views[] | [(.timestamp[0:10]), .count, .uniques] | @tsv' > "$tmp/views" || fail view

# Merge: existing rows first, then let fresh API data win for any date it covers.
# Today's numbers are partial until the day closes, so re-writing them daily is
# what keeps the history accurate rather than frozen at first sight.
awk -v out="$OUT" -v header="$HEADER" '
    FILENAME ~ /traffic\.csv$/ && FNR > 1 {
        split($0, f, ",")
        c[f[1]] = f[2]; uc[f[1]] = f[3]; v[f[1]] = f[4]; uv[f[1]] = f[5]
        next
    }
    FILENAME ~ /clones$/ { c[$1] = $2; uc[$1] = $3; seen[$1]; next }
    FILENAME ~ /views$/  { v[$1] = $2; uv[$1] = $3; seen[$1]; next }
    END {
        for (d in c) seen[d]
        for (d in v) seen[d]
        n = 0
        for (d in seen) dates[++n] = d
        # Dates are ISO-8601, so a plain string sort is chronological.
        for (i = 1; i < n; i++)
            for (j = i + 1; j <= n; j++)
                if (dates[i] > dates[j]) { t = dates[i]; dates[i] = dates[j]; dates[j] = t }
        print header > out
        for (i = 1; i <= n; i++) {
            d = dates[i]
            printf "%s,%d,%d,%d,%d\n", d, c[d] + 0, uc[d] + 0, v[d] + 0, uv[d] + 0 >> out
        }
    }
' "$OUT" "$tmp/clones" "$tmp/views"

rows=$(($(wc -l < "$OUT") - 1))
printf 'collect-traffic: %s now holds %s day(s)\n' "$OUT" "$rows"
