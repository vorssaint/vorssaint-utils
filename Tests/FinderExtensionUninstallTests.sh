#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Exercise the real CLI pre-removal guard with a fake PlugInKit. Never run the
# surrounding uninstall script or change the machine's extension elections.
set -euo pipefail
cd "$(dirname "$0")/.."
for helper in finder_extension_is_ignored finder_extension_ready_for_removal; do
    source <(sed -n "/^${helper}() {$/,/^}$/p" Tools/uninstall.sh)
    (( $+functions[$helper] ))
done
preflight="$(sed -n '/^finder_extension_id=/,/^defaults delete "\$BUNDLE.finder-new-file-menu"/{ /^defaults delete/d; p; }' Tools/uninstall.sh)"
[[ -n "$preflight" && "$preflight" == *finder_extension_ready_for_removal* ]] || exit 1
BUNDLE=com.vorssaint.utils
id="$BUNDLE.finder-new-file"
failures=0

finder_plugin_tool() {
    if [[ "$#" == 4 && "$1" == -m && "$2" == -Av && "$3" == -i && "$4" == "$id" ]]; then
        if (( changed )); then
            print -r -- "$after"
            return "$after_status"
        fi
        print -r -- "$before"
        return "$before_status"
    elif [[ "$#" == 4 && "$1" == -e && "$2" == ignore && "$3" == -i && "$4" == "$id" ]]; then
        changed=1
        return "$change_status"
    fi
    return 99
}

expect() {
    local label=$1 wanted=$2 before=$3 after=$4 before_status=$5 change_status=$6 after_status=$7 expected_change=$8
    local changed=0 actual=0
    if finder_extension_ready_for_removal "$id"; then actual=1; fi
    if [[ "$actual" != "$wanted" || "$changed" != "$expected_change" ]]; then
        print -u2 "$label: wanted ready=$wanted/change=$expected_change, found ready=$actual/change=$changed"
        failures=$((failures + 1))
    fi
    # Run the actual pre-removal guard in a subshell, stopping before the
    # defaults cleanup or bundle deletion. Its exit must match the decision.
    changed=0
    actual=0
    if (source /dev/stdin <<< "$preflight") >/dev/null 2>&1; then actual=1; fi
    if [[ "$actual" != "$wanted" ]]; then
        print -u2 "$label: pre-removal guard did not match its expected exit"
        failures=$((failures + 1))
    fi
}

enabled="+    $id(1.0)"
disabled="-    $id(1.0)"
superseded="=    $id(0.9)"
wrong="-    $BUNDLE.dev.finder-new-file(1.0)"
expect 'absent' 1 ' (0 plug-ins)' '' 0 0 0 0
expect 'no matches' 1 '  (no matches)' '' 0 1 0 0
expect 'failed query reporting no matches' 0 '  (no matches)' '' 1 0 0 0
expect 'empty successful query' 1 '' '' 0 0 0 0
expect 'already disabled' 1 "$disabled" '' 0 0 0 0
expect 'disabled with superseded copy' 1 "$disabled"$'\n'"$superseded" '' 0 0 0 0
expect 'enabled then disabled' 1 "$enabled" "$disabled" 0 0 0 1
expect 'enabled then absent' 1 "$enabled" ' (0 plug-ins)' 0 0 0 1
expect 'initial query failed' 0 '' '' 1 0 0 0
expect 'initial query failed despite disabled output' 0 "$disabled" '' 1 0 0 0
expect 'change failed' 0 "$enabled" "$disabled" 0 1 0 1
expect 'verification query failed' 0 "$enabled" "$disabled" 0 0 1 1
expect 'still enabled' 0 "$enabled" "$enabled" 0 0 0 1
expect 'another active copy' 0 "$enabled" "$disabled"$'\n'"$enabled" 0 0 0 1
expect 'wrong exact identifier' 0 "$enabled" "$wrong" 0 0 0 1
expect 'prefix is not exact identifier' 0 "$enabled" "-    $id.other(1.0)" 0 0 0 1
expect 'only superseded' 0 "$enabled" "$superseded" 0 0 0 1
expect 'unknown election' 0 "$enabled" "?    $id(1.0)" 0 0 0 1
expect 'unmarked election' 0 "$enabled" "     $id(1.0)" 0 0 0 1
expect 'unexpected output' 0 "$enabled" 'unexpected response' 0 0 0 1

(( failures == 0 )) || exit 1
print 'FINDER EXTENSION UNINSTALL TESTS OK'
