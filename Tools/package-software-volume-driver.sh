#!/bin/zsh
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$(dirname "$0")/.."
bundle="$PWD/build/VorssaintAudio.driver"
codesign --verify --deep --strict "$bundle"
root_dir="$(mktemp -d)"
trap 'rm -rf "$root_dir"' EXIT
distribution="${VORSSAINT_AUDIO_DISTRIBUTION:-0}"
[[ "$distribution" == 0 || "$distribution" == 1 ]] || { echo 'VORSSAINT_AUDIO_DISTRIBUTION must be 0 or 1' >&2; exit 1; }
installer_identity="${VORSSAINT_INSTALLER_SIGN_IDENTITY:-}"
if [[ "$distribution" == 1 ]]; then
    # Local/self-signed binaries are useful to contributors but must never
    # silently enter the official distribution path.
    codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists' "$bundle"
    security find-identity -v > "$root_dir/identities"
    codesign --display --extract-certificates "$root_dir/driver-cert-" "$bundle"
    codesign --display --verbose=4 "$bundle" 2> "$root_dir/driver-signature"
    installer_identity="$(python3 - "$root_dir" "${VORSSAINT_APP_SIGN_IDENTITY:-}" "$installer_identity" <<'PYSIGNING'
import hashlib, pathlib, re, sys
root, app, installer = pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3]
identities = re.findall(r'[0-9]+\)\s+([A-Fa-f0-9]{40})\s+"([^"]+)"', (root / 'identities').read_text())
def find(requested, prefix):
    matches = [(sha.upper(), name) for sha, name in identities if name.startswith(prefix)
               and (not requested or requested == name or requested.upper() == sha.upper())]
    if len(matches) != 1:
        raise SystemExit('Distribution requires one valid ' + prefix + ' identity; import its certificate and private key, or select it explicitly.')
    return matches[0]
app_sha, app_name = find(app, 'Developer ID Application:')
driver_sha = hashlib.sha1((root / 'driver-cert-0').read_bytes()).hexdigest().upper()
if driver_sha != app_sha:
    raise SystemExit('Distribution app and audio driver must use the same Developer ID Application certificate.')
_, installer_name = find(installer, 'Developer ID Installer:')
team = re.search(r'^TeamIdentifier=([A-Z0-9]{10})$', (root / 'driver-signature').read_text(), re.M)
if not team or not app_name.endswith('(' + team[1] + ')') or not installer_name.endswith('(' + team[1] + ')'):
    raise SystemExit('Distribution app, driver and Installer identities must belong to the same team.')
print(installer_name)
PYSIGNING
)"
fi
mkdir -p "$root_dir/payload/Library/Audio/Plug-Ins/HAL" "$root_dir/scripts"
ditto --noextattr --noqtn "$bundle" "$root_dir/payload/Library/Audio/Plug-Ins/HAL/VorssaintAudio.driver"
# Guard before payload writes as well as before any migration/service action.
cat > "$root_dir/scripts/preinstall" <<'PREINSTALL'
#!/bin/zsh
set -euo pipefail
if [[ "${3:-}" != / ]]; then
    echo 'Vorssaint Audio can only be installed on the running startup volume.' >&2
    exit 1
fi
PREINSTALL
cat > "$root_dir/scripts/postinstall" <<'POSTINSTALL'
#!/bin/zsh
set -euo pipefail
if [[ "${3:-}" != / ]]; then
    echo 'Vorssaint Audio can only be installed on the running startup volume.' >&2
    exit 1
fi
legacy='/Library/Audio/Plug-Ins/HAL/VorssaintAudioFork.driver'
legacy_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$legacy/Contents/Info.plist" 2>/dev/null || true)"
current_build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' /Library/Audio/Plug-Ins/HAL/VorssaintAudio.driver/Contents/Info.plist 2>/dev/null || true)"
if [[ ! -L "$legacy" && -d "$legacy" && "$legacy_build" == <-> && "$current_build" == <-> ]] \
    && (( legacy_build <= current_build )) \
    && [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$legacy/Contents/Info.plist" 2>/dev/null)" == com.vorssaint.audiofork.driver ]]; then
    /bin/rm -rf "$legacy"
    /usr/sbin/pkgutil --forget com.vorssaint.audiofork.driver.pkg 2>/dev/null || true
fi
/usr/bin/killall coreaudiod 2>/dev/null || true
exit 0
POSTINSTALL
chmod 755 "$root_dir/scripts/preinstall" "$root_dir/scripts/postinstall"
/usr/bin/pkgbuild --analyze --root "$root_dir/payload" "$root_dir/components.plist"
python3 - "$root_dir/components.plist" <<'PYCOMPONENTS'
import plistlib, sys
path = sys.argv[1]
with open(path, 'rb') as file:
    components = plistlib.load(file)
# Corresponding Source contains the original Info.plist for reproducibility;
# it is data, not a second installable bundle with the driver's identifier.
components = [item for item in components
              if item['RootRelativeBundlePath'].lstrip('./') == 'Library/Audio/Plug-Ins/HAL/VorssaintAudio.driver']
if len(components) != 1:
    raise SystemExit('Expected exactly one installable audio driver bundle')
for component in components:
    component.pop('ChildBundles', None)
    component['BundleOverwriteAction'] = 'upgrade'
    component['BundleIsRelocatable'] = False
    component['BundleIsVersionChecked'] = True
    component['BundleHasStrictIdentifier'] = True
with open(path, 'wb') as file:
    plistlib.dump(components, file)
PYCOMPONENTS
xattr -cr "$root_dir/payload"
codesign --verify --deep --strict "$root_dir/payload/Library/Audio/Plug-Ins/HAL/VorssaintAudio.driver"
signing=()
if [[ -n "$installer_identity" ]]; then
    signing=(--sign "$installer_identity" --timestamp)
fi
COPYFILE_DISABLE=1 /usr/bin/pkgbuild --component-plist "$root_dir/components.plist" --root "$root_dir/payload" --scripts "$root_dir/scripts" --identifier com.vorssaint.utils.software-volume.driver.pkg --version "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Sources/SoftwareVolumeDriver/Info.plist)" --install-location / --ownership recommended "$root_dir/VorssaintAudio-component.pkg"
cat > "$root_dir/distribution.xml" <<'DISTRIBUTION'
<?xml version="1.0" encoding="utf-8"?>
<installer-gui-script minSpecVersion="2">
    <title>Vorssaint Audio</title>
    <options customize="never" require-scripts="false"/>
    <domains enable_localSystem="true" enable_anywhere="false" enable_currentUserHome="false"/>
    <choices-outline><line choice="driver"/></choices-outline>
    <choice id="driver" visible="false"><pkg-ref id="com.vorssaint.utils.software-volume.driver.pkg"/></choice>
    <pkg-ref id="com.vorssaint.utils.software-volume.driver.pkg">VorssaintAudio-component.pkg</pkg-ref>
</installer-gui-script>
DISTRIBUTION
COPYFILE_DISABLE=1 /usr/bin/productbuild --distribution "$root_dir/distribution.xml" --package-path "$root_dir" "${signing[@]}" "$root_dir/VorssaintAudio.pkg"
if [[ "$distribution" == 1 ]]; then
    LC_ALL=C /usr/sbin/pkgutil --check-signature "$root_dir/VorssaintAudio.pkg" > "$root_dir/installer-signature"
    python3 - "$root_dir/installer-signature" "$installer_identity" <<'PYVERIFY'
import pathlib, re, sys
signature = pathlib.Path(sys.argv[1]).read_text()
leaf = re.search(r'^\s*1\.\s+(.+)\s*$', signature, re.M)
if not leaf or leaf[1].strip() != sys.argv[2] or 'trusted timestamp' not in signature.lower():
    raise SystemExit('The final installer must have the selected Developer ID Installer signature and a trusted timestamp.')
PYVERIFY
fi
mv "$root_dir/VorssaintAudio.pkg" "$PWD/build/VorssaintAudio.pkg"
echo "INSTALLER READY: $PWD/build/VorssaintAudio.pkg"
