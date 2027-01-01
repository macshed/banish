#!/bin/bash
# Static safety checks for Banish sources. Read-only; says nothing about the UI.
# Fails when code could delete permanently, escalate privileges, or move items
# outside the Trash path. Run by Scripts/qa.sh and on its own.
set -euo pipefail
cd "$(dirname "$0")/.."

FAIL=0

report() { printf 'FAIL: %s: %s\n' "$1" "$2" >&2; FAIL=1; }

# check <description> <allowed-file-regex> <allowed-line-regex> <grep ERE>
# A matching line passes only when both the file and "<line>:<text>" are allowed.
check() {
    local description="$1" allow_file="$2" allow_line="$3" pattern="$4"
    local line file rest
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        file="${line%%:*}"
        rest="${line#*:}"
        if [[ "$file" =~ $allow_file ]] && [[ "$rest" =~ $allow_line ]]; then
            continue
        fi
        report "$description" "$line"
    done < <(grep -rnE --include='*.swift' "$pattern" Sources/BanishCore Sources/Banish || true)
}

# Only Render.swift may remove the temp home it just created for fake screenshots.
check "permanent deletion is only allowed for Render's temp home" \
    '^Sources/Banish/Render\.swift$' \
    '^[0-9]+:[[:space:]]*defer \{ try\? fm\.removeItem\(at: home\) \}$' \
    'removeItem[[:space:]]*\(|unlink[[:space:]]*\(|rmdir[[:space:]]*\(|recycleItem'

# Every move to the Trash goes through SystemTrash.trashItem.
check "only SystemTrash may call trashItem" \
    '^Sources/BanishCore/Operations\.swift$' \
    '.' \
    'trashItem[[:space:]]*\('

# The only external processes are /bin/launchctl in SystemLaunchControl and the
# read-only `launchctl list` in BackgroundItems.
check "Process is only allowed in Operations.swift and BackgroundItems.swift (launchctl)" \
    '^Sources/BanishCore/(Operations|BackgroundItems)\.swift$' \
    '.' \
    '\bProcess[[:space:]]*\(|NSTask|OSAScript'

# BackgroundItems may only read `launchctl list`; never change a service.
if grep -nE 'bootout|bootstrap|"disable"|"enable"|"unload"|"load"|"kickstart"|"remove"' Sources/BanishCore/BackgroundItems.swift >/dev/null 2>&1; then
    report "BackgroundItems never changes launch services" "mutating launchctl command in BackgroundItems.swift"
fi

check "privilege escalation and raw shell removal are forbidden" \
    '^$' \
    '.' \
    'sudo|/bin/rm|/usr/bin/rm|"rm"|osascript'

# Sanity check: the one allowed trashItem call must still exist, so a refactor
# cannot silently turn this script into a no-op.
trash_calls="$(grep -rnE --include='*.swift' 'trashItem[[:space:]]*\(' Sources/BanishCore Sources/Banish || true)"
if [ "$(printf '%s\n' "$trash_calls" | grep -c .)" != "1" ]; then
    report "expected exactly one trashItem call in Sources" "${trash_calls:-none}"
fi

if [ "$FAIL" -ne 0 ]; then
    echo "Static safety check failed." >&2
    exit 1
fi
echo "Static safety checks passed (only SystemTrash calls trashItem; no rm/unlink/sudo/Process outside the allowlist)."
