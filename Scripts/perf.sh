#!/bin/bash
# Records simple, honest performance numbers on this machine: sizes, test time,
# CLI time and peak RSS. Read-only for user data (banish-cli is read-only).
# Idle memory/CPU, GPU use and launch-to-interactive UI timing need a person
# with Activity Monitor/Instruments and are NOT measured or estimated here.
#   PERF_SKIP_BUILD=1  skip the cold release build
#   PERF_SKIP_TESTS=1  skip the swift test timing
set -euo pipefail
cd "$(dirname "$0")/.."

row() { printf '%-36s %s\n' "$1" "$2"; }
section() { printf '\n== %s\n' "$1"; }

row "Metric" "Value"
row "------------------------------------" "-----"

now() { date +%s; }
human_size() { if [ -e "$1" ]; then du -sh "$1" | awk '{print $1}'; else echo "missing"; fi; }

if [ "${PERF_SKIP_BUILD:-0}" = "1" ]; then
    row "cold swift build -c release" "skipped (PERF_SKIP_BUILD=1)"
else
    swift package clean >/dev/null
    start="$(now)"
    swift build -c release >/dev/null
    row "cold swift build -c release" "$(( $(now) - start )) s"
fi

row "dist/Banish.app size (du -sh)" "$(human_size dist/Banish.app)"
DMG="$(ls dist/Banish-*.dmg 2>/dev/null | head -n 1 || true)"
if [ -n "$DMG" ]; then
    row "$(basename "$DMG") size" "$(human_size "$DMG")"
else
    row "DMG size" "missing (run Scripts/build-app.sh)"
fi

if [ "${PERF_SKIP_TESTS:-0}" = "1" ]; then
    row "swift test duration" "skipped (PERF_SKIP_TESTS=1)"
else
    log="$(mktemp -t banish-perf-test)"
    start="$(now)"
    swift test >"$log" 2>&1 || { tail -n 20 "$log" >&2; rm -f "$log"; exit 1; }
    elapsed="$(( $(now) - start ))"
    summary="$(grep -E 'Test run with|Executed [0-9]+ tests' "$log" | tail -n 1 || true)"
    rm -f "$log"
    row "swift test duration" "$elapsed s"
    row "swift test summary" "${summary:-see swift test output}"
fi

# The release build above builds banish-cli too; fall back to dist/ or a build.
CLI=""
for candidate in dist/banish-cli "$(swift build -c release --show-bin-path 2>/dev/null)/banish-cli"; do
    if [ -x "$candidate" ]; then CLI="$candidate"; break; fi
done
if [ -z "$CLI" ] && swift build -c release --product banish-cli >/dev/null 2>&1; then
    candidate="$(swift build -c release --show-bin-path 2>/dev/null)/banish-cli"
    if [ -x "$candidate" ]; then CLI="$candidate"; fi
fi

if [ -z "$CLI" ]; then
    row "banish-cli" "missing (build release or run Scripts/build-app.sh)"
else
    work="$(mktemp -d -t banish-perf)"
    trap 'rm -rf "$work"' EXIT

    # time_cli <label> <output-file> <arguments...>
    time_cli() {
        local label="$1" out="$2"; shift 2
        local err="$work/time.err"
        /usr/bin/time -l "$CLI" "$@" >"$out" 2>"$err" || true
        local real rss
        real="$(awk '$2 == "real" {print $1; exit}' "$err")"
        rss="$(awk '/maximum resident set size/ {print $1; exit}' "$err")"
        if [ -n "$rss" ]; then
            rss="$(awk -v bytes="$rss" 'BEGIN { printf "%.1f MB", bytes / 1048576 }')"
        fi
        row "$label" "$(printf 'wall %ss, peak RSS %s' "${real:-?}" "${rss:-?}")"
    }

    time_cli "banish-cli list --json" "$work/list.json" list --json
    APPS="$(python3 - "$work/list.json" <<'PY'
import json, sys
try:
    apps = json.load(open(sys.argv[1]))
except Exception:
    apps = []
pick = next((a for a in apps if not a.get("protected")), None)
print(pick.get("name", "") if pick else "")
PY
)"
    if [ -n "$APPS" ]; then
        time_cli "banish-cli scan <app> --json" "$work/scan.json" scan "$APPS" --json
    else
        row "banish-cli scan <app> --json" "skipped (no removable app reported)"
    fi
fi

section "Not measured here (manual only, not estimated)"
cat <<'EOF'
- Idle memory/CPU and GPU use of the running app: measure with Activity Monitor or Instruments.
- Launch-to-interactive time and first-scan UI timing: stopwatch/manual on a real Mac.
- Real Trash/APFS removal speed for large apps: run the manual QA in QA.md.
EOF
