#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 Vorssaint

# Exercise the real override cleanup in a scratch folder. Never run the
# surrounding uninstall script or touch /Library.
set -euo pipefail
cd "$(dirname "$0")/.."
for helper in display_overrides_managed display_overrides_removal; do
    source <(sed -n "/^${helper}() {$/,/^}$/p" Tools/uninstall.sh)
    (( $+functions[$helper] ))
done
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
failures=0
expect() {
    [[ "$2" == "$3" ]] && return 0
    print -u2 -r -- "$1: wanted '$2', found '$3'"
    failures=$((failures + 1))
}
plist() {
    mkdir -p "${1:h}"
    print -r -- "<plist version=\"1.0\"><dict><key>$2</key><true/></dict></plist>" > "$1"
}

expect 'no overrides folder' '' "$(display_overrides_managed "$root/missing")"

alone="$root/DisplayVendorID-4c2d/DisplayProductID-7232"
replaced="$root/DisplayVendorID-10ac/DisplayProductID-a1e3"
orphan="$root/DisplayVendorID-5a63/DisplayProductID-ae03"
foreign="$root/DisplayVendorID-10ac/DisplayProductID-beef"
strange="$root/DisplayVendorID-1/DisplayProductID-2'; touch pwned; '"
plist "$alone" VorssaintManaged
plist "$replaced" VorssaintManaged
plist "$replaced.vorssaint-original" Original
plist "$orphan.vorssaint-original" Original
plist "$foreign" Other
plist "$foreign.vorssaint-original" Original
plist "$strange" VorssaintManaged

found="$(display_overrides_managed "$root" | sort)"
expect "only Vorssaint's own files and a waiting one with nothing in its place" \
    "$replaced"$'\n'"$alone"$'\n'"$orphan" "$found"

command="$(display_overrides_removal "${(@f)found}")"
expect 'the command fits inside the AppleScript string' 0 "${#${command//[^\"\\]/}}"
/bin/sh -c "$command"
expect 'nothing of ours is left' '' "$(display_overrides_managed "$root")"
expect 'a replaced file is back in place' Original "$(sed -n 's/.*<key>\(.*\)<.key>.*/\1/p' "$replaced")"
[[ ! -e "$replaced.vorssaint-original" ]] || expect 'the backup moved back' absent present
[[ -f "$orphan" && ! -e "$orphan.vorssaint-original" ]] || expect 'the waiting file moved back' present absent
[[ -f "$foreign.vorssaint-original" ]] || expect "a file waiting next to another app's stays" present absent
[[ -f "$foreign" ]] || expect "another app's file stays" present absent
[[ -f "$strange" ]] || expect 'an unexpected name is left alone' present absent
[[ ! -e "${alone:h}" ]] || expect 'an empty vendor folder goes' absent present

(( failures == 0 )) || exit 1
print 'DISPLAY OVERRIDE UNINSTALL TESTS OK'
