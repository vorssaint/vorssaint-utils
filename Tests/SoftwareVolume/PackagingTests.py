# SPDX-License-Identifier: GPL-3.0-or-later
"""Execute the real packager with isolated Apple-tool boundaries.

No keychain, installed HAL bundle or system service is touched. Assert package
policy and installer-script effects, not source text. Real Developer ID signing
still requires the maintainer's distribution credentials.
"""
import hashlib
import json
import os
import pathlib
import plistlib
import subprocess
import tempfile
import xml.etree.ElementTree as ET

checks, failures = 0, []


def expect(condition, message):
    global checks
    checks += 1
    if not condition:
        failures.append(message)


with tempfile.TemporaryDirectory(prefix='vorssaint-package-tests-') as directory:
    root = pathlib.Path(directory)
    tools = root / 'Tools'
    tools.mkdir()
    commands = root / 'commands'
    commands.mkdir()
    (root / 'build/VorssaintAudio.driver/Contents').mkdir(parents=True)
    (root / 'Sources/SoftwareVolumeDriver').mkdir(parents=True)
    plist = {'CFBundleVersion': '6', 'CFBundleShortVersionString': '1.4.0'}
    for relative in ['build/VorssaintAudio.driver/Contents/Info.plist', 'Sources/SoftwareVolumeDriver/Info.plist']:
        (root / relative).write_bytes(plistlib.dumps(plist))
    certificate = b'fixture-driver-certificate'
    fingerprint = hashlib.sha1(certificate).hexdigest().upper()
    boundary = commands / 'boundary.py'
    boundary.write_text('''#!/usr/bin/python3
import os, sys, pathlib, plistlib, shutil, json
root = pathlib.Path(os.environ['FIXTURE_ROOT'])
name, args = pathlib.Path(sys.argv[0]).name, sys.argv[1:]
with (root/'calls').open('a') as f: f.write(json.dumps([name,*args])+'\\n')
if name == 'security':
    print('  1) '+os.environ['FIXTURE_APP_FP']+' "Developer ID Application: Vorssaint (TEAM123456)"')
    if not os.environ.get('FIXTURE_NO_INSTALLER'):
        team = 'WRONG12345' if os.environ.get('FIXTURE_WRONG_TEAM') else 'TEAM123456'
        print('  2) '+'B'*40+' "Developer ID Installer: Vorssaint ('+team+')"')
elif name == 'codesign':
    if '--extract-certificates' in args:
        pathlib.Path(args[args.index('--extract-certificates')+1]+'0').write_bytes(b'fixture-driver-certificate')
    elif '--display' in args or '-dv' in args: print('TeamIdentifier=TEAM123456', file=sys.stderr)
    if any(a.startswith('-R') for a in args) and os.environ.get('FIXTURE_INVALID_DRIVER'): sys.exit(1)
elif name == 'ditto': shutil.copytree(args[-2], args[-1], dirs_exist_ok=True)
elif name == 'PlistBuddy': print('6' if 'CFBundleVersion' in args[1] else '1.4.0')
elif name == 'pkgbuild':
    if '--analyze' in args:
        pathlib.Path(args[-1]).write_bytes(plistlib.dumps([{'RootRelativeBundlePath':'Library/Audio/Plug-Ins/HAL/VorssaintAudio.driver'}]))
    else:
        shutil.copytree(args[args.index('--scripts')+1], root/'scripts', dirs_exist_ok=True)
        pathlib.Path(args[-1]).write_bytes(b'component')
elif name == 'productbuild':
    shutil.copyfile(args[args.index('--distribution')+1], root/'distribution.xml')
    pathlib.Path(args[-1]).write_bytes(b'product')
elif name == 'pkgutil' and '--check-signature' in args:
    if os.environ.get('FIXTURE_BAD_PACKAGE'): sys.exit(1)
    print('Status: signed by a certificate trusted by macOS')
    print('Signed with a trusted timestamp')
    print('1. Developer ID Installer: Vorssaint (TEAM123456)')
''')
    boundary.chmod(0o755)
    for name in ['security', 'codesign', 'ditto', 'PlistBuddy', 'pkgbuild', 'productbuild', 'pkgutil', 'xattr', 'killall']:
        (commands / name).symlink_to(boundary)
    source = pathlib.Path('Tools/package-software-volume-driver.sh').read_text()
    for prefix in ['/usr/bin/', '/usr/sbin/', '/usr/libexec/']:
        for name in ['security', 'codesign', 'ditto', 'PlistBuddy', 'pkgbuild', 'productbuild', 'pkgutil', 'xattr', 'killall']:
            source = source.replace(prefix + name, str(commands / name))
    script = tools / 'package-software-volume-driver.sh'
    script.write_text(source)

    def run(distribution=True, **extra):
        for name in ['VorssaintAudio.pkg']:
            (root / 'build' / name).unlink(missing_ok=True)
        (root / 'calls').write_text('')
        env = {k: v for k, v in os.environ.items() if not k.startswith('VORSSAINT_')}
        env.update(PATH=str(commands) + ':' + os.environ['PATH'], FIXTURE_ROOT=str(root), FIXTURE_APP_FP=fingerprint,
                   VORSSAINT_AUDIO_DISTRIBUTION='1' if distribution else '0', **extra)
        result = subprocess.run(['/bin/zsh', str(script)], capture_output=True, text=True, env=env)
        calls = [json.loads(line) for line in (root / 'calls').read_text().splitlines()]
        return result, calls

    for extra, reason in [
        ({'FIXTURE_NO_INSTALLER': '1'}, 'missing Installer identity'),
        ({'FIXTURE_INVALID_DRIVER': '1'}, 'non-Developer-ID driver'),
        ({'FIXTURE_WRONG_TEAM': '1'}, 'different Installer team'),
        ({'VORSSAINT_APP_SIGN_IDENTITY': 'A' * 40}, 'app/driver certificate mismatch'),
    ]:
        result, calls = run(**extra)
        expect(result.returncode != 0, 'distribution rejects ' + reason)
        expect(not any(c[0] in ['pkgbuild', 'productbuild'] for c in calls), 'reject ' + reason + ' before packaging')
    result, calls = run()
    expect(result.returncode == 0, 'matching valid distribution identities can package: ' + result.stderr[-200:])
    expect(any(c[0] == 'productbuild' and '--sign' in c and '--timestamp' in c for c in calls),
           'distribution signs the final product with a timestamp')
    expect(any(c[0] == 'pkgutil' and '--check-signature' in c for c in calls), 'verify the final installer signature')
    result, _ = run(FIXTURE_BAD_PACKAGE='1')
    expect(result.returncode != 0, 'a rejected final package signature cannot pass distribution')
    result, _ = run(distribution=False, FIXTURE_NO_INSTALLER='1', FIXTURE_INVALID_DRIVER='1')
    expect(result.returncode == 0, 'local development still allows an unsigned installer')

    distribution = root / 'distribution.xml'
    if distribution.exists():
        domains = ET.parse(distribution).find('domains')
        expect(domains is not None and domains.attrib.get('enable_localSystem') == 'true'
               and domains.attrib.get('enable_anywhere') == 'false' and domains.attrib.get('enable_currentUserHome') == 'false',
               'installer offers only the running system domain')
    else:
        expect(False, 'installer must include a startup-volume distribution policy')
    scripts = root / 'scripts'
    for name in ['preinstall', 'postinstall']:
        path = scripts / name
        if not path.exists():
            expect(False, name + ' must validate the target volume')
            continue
        # Rewrite all mutating paths/commands in a disposable script copy.
        safe = root / ('safe-' + name)
        safe.write_text(path.read_text().replace('/Library/Audio/Plug-Ins/HAL', str(root / 'HAL')))
        (root / 'calls').write_text('')
        other = subprocess.run(['/bin/zsh', str(safe), '/fixture.pkg', '/', str(root / 'OtherVolume')], capture_output=True)
        expect(other.returncode != 0 and (root / 'calls').read_text() == '',
               name + ' rejects a non-startup target before migration or service actions')
        startup = subprocess.run(['/bin/zsh', str(safe), '/fixture.pkg', '/', '/'], capture_output=True,
                                 env={**os.environ, 'FIXTURE_ROOT': str(root), 'FIXTURE_APP_FP': fingerprint})
        expect(startup.returncode == 0, name + ' accepts the startup volume')

print(f'VORSSAINT AUDIO PACKAGING: {checks} checks, {len(failures)} failures')
for failure in failures:
    print('  - ' + failure)
raise SystemExit(bool(failures))
