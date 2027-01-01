#!/bin/bash
# Automated half of QA.md. Read-only for the user's data; only writes .build/, dist/ and a temp dir.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$1"; }
fail() { printf '\nFAIL: %s\n' "$1" >&2; exit 1; }

# Runs a command, retrying once after clearing .build/out when the CLT TestingMacros plugin
# cache is stale (see README).
run_with_retry() {
    local log rc
    log="$(mktemp -t banish-qa)"
    set +e
    "$@" 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
    set -e
    if [ "$rc" -ne 0 ] && grep -q "plugin for module 'TestingMacros' not found" "$log"; then
        echo "TestingMacros plugin missing from the cache; clearing .build/out and retrying once..."
        rm -rf .build/out
        set +e
        "$@"
        rc=$?
        set -e
    fi
    rm -f "$log"
    return "$rc"
}

if [ "${QA_SKIP_BUILD:-0}" = "1" ]; then
    step "Swift tests"
    run_with_retry swift test || fail "swift test failed"
else
    step "Tests, release build, app, CLI, DMG, sha256 (Scripts/build-app.sh)"
    run_with_retry ./Scripts/build-app.sh || fail "Scripts/build-app.sh failed"
fi

step "App bundle"
APP="dist/Banish.app"
BIN="$APP/Contents/MacOS/Banish"
[ -d "$APP" ] || fail "missing $APP (run without QA_SKIP_BUILD=1 to build it)"
[ -x "$BIN" ] || fail "missing $BIN"
codesign --verify --strict --verbose=2 "$APP" 2>&1 | tail -n 1
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
MINOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"
echo "Banish $VERSION, minimum macOS $MINOS"

if nm -u "$BIN" 2>/dev/null | grep -Eq 'SMJobBless|AuthorizationExecuteWithPrivileges|AuthorizationCreate'; then
    fail "privileged-helper symbols found in the app binary"
fi
echo "No privileged-helper symbols in the app binary."
./Scripts/check-safety.sh || fail "static safety check failed"

step "Localization catalog"
python3 Scripts/check-localization.py || fail "localization catalog check failed"

step "Read-only CLI"
CLI="dist/banish-cli"
[ -x "$CLI" ] || fail "missing $CLI"
HISTORY="$HOME/Library/Application Support/Banish/history.json"
history_hash() { if [ -f "$HISTORY" ]; then shasum -a 256 "$HISTORY" | awk '{print $1}'; else echo missing; fi; }
BEFORE="$(history_hash)"
WORK="$(mktemp -d -t banish-qa-cli)"
trap 'rm -rf "$WORK"' EXIT

"$CLI" list --json > "$WORK/list.json"
python3 - "$WORK/list.json" <<'PY'
import json, sys
apps = json.load(open(sys.argv[1]))
assert isinstance(apps, list), "list --json is not a JSON array"
print(f"list --json: {len(apps)} apps")
PY
"$CLI" leftovers --json > "$WORK/leftovers.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert isinstance(d,(list,dict)); print("leftovers --json: ok")' "$WORK/leftovers.json"
"$CLI" history --json > "$WORK/history.json"
python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert isinstance(d,(list,dict)); print("history --json: ok")' "$WORK/history.json"

SCAN_APP="$(python3 - "$WORK/list.json" <<'PY'
import json, sys
apps = json.load(open(sys.argv[1]))
pick = next((a for a in apps if not a.get("protected")), None) or (apps[0] if apps else None)
print(pick["name"] if pick else "")
PY
)"
if [ -n "$SCAN_APP" ]; then
    "$CLI" scan "$SCAN_APP" --json > "$WORK/scan.json"
    python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); assert isinstance(d,(dict,list)); print("scan --json: ok (" + sys.argv[2] + ")")' "$WORK/scan.json" "$SCAN_APP"
else
    echo "No removable app found to scan; skipped scan check."
fi

AFTER="$(history_hash)"
[ "$BEFORE" = "$AFTER" ] || fail "banish-cli changed history.json"

step "Disk image and checksum"
if [ "${DMG:-1}" = "0" ]; then
    echo "DMG skipped (DMG=0)."
elif ls dist/Banish-*.dmg >/dev/null 2>&1; then
    (cd dist && for f in Banish-*.dmg.sha256; do shasum -a 256 -c "$f"; done)
elif [ "${QA_SKIP_BUILD:-0}" = "1" ]; then
    echo "No DMG in dist; skipped (QA_SKIP_BUILD=1)."
else
    fail "DMG missing from dist"
fi

step "Offscreen render"
RENDER_DIR="$(mktemp -d -t banish-render)"
if BANISH_RENDER="$RENDER_DIR" swift run Banish >/dev/null 2>&1; then
    COUNT="$(find "$RENDER_DIR" -name '*.png' | wc -l | tr -d ' ')"
    [ "$COUNT" -gt 0 ] || fail "offscreen render wrote no PNG files"
    echo "Rendered $COUNT PNGs offscreen."
else
    fail "BANISH_RENDER run failed"
fi
rm -rf "$RENDER_DIR"

printf '\nAll automated checks passed.\n'
printf 'Manual steps in QA.md (Parts 2-10) are NOT verified by this script.\n'
