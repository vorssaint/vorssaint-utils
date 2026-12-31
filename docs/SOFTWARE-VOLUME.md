# Vorssaint Audio

Vorssaint Audio is an optional virtual output that gives fixed-volume devices native macOS volume controls while keeping the per-app mixer available.

## Use

Build/install the separate development app with `./build.sh --dev --install`. For an optimized local build retaining its separate identity, use `VORSSAINT_DEV_OPTIMIZED=1 ./build.sh --dev --install`. The normal mixer needs no driver. Enabling **Software volume fallback** in Mixer > Options offers the bundled installer when the optional Vorssaint Audio driver is missing or too old. Cancelling the confirmation leaves the option off. Confirming opens Apple Installer and stores the desired On setting; processing starts only when a compatible driver is available. Cancelling Apple Installer leaves this visible pending setting on, so turn it off to cancel that request. A later HAL notification never re-enables a setting the user turned off. The administrator installer adds only `/Library/Audio/Plug-Ins/HAL/VorssaintAudio.driver` and restarts Core Audio, briefly interrupting audio.

With **Software volume fallback** enabled, AirPods and built-in speakers retain their writable Core Audio volume controls. For a physical output without writable Core Audio volume, the app selects **Vorssaint Audio** as the default playback device. Sound effects follow the virtual output when they were using the same device as playback. A separately selected effects output keeps its route. The bridge plays the virtual mix on the selected physical output. The macOS volume and mute controls apply to the virtual mix, and the per-app sliders remain available.

For a call to follow the master, select the system default or **Vorssaint Audio** in the call app. Selecting the physical TV or USB interface directly bypasses the bridge, even when it is the same device that plays the virtual mix. An explicit physical route in a mixer row or in the sound effects picker also bypasses the master. Keep the mixer's call protection enabled when testing screen sharing.

The per-app format watcher distinguishes a new format suspension from a routine refresh queued during validation. A successful validation can resume rendering even when the trailing routine read is throttled; a newer format notification still keeps the old callback silent until its own validation. Regression checks cover initial/repeated validation, unchanged polling, changed formats and stop/invalidation. This fixes a reproduced startup race that otherwise left the callback suspended and exhausted recovery.

An explicit per-app volume choice is remembered even after reset to 100%. While that application's output IO is running, the mixer prepares its existing control path after a restart so the first later slider change can update gain without building a new tap. Applications with no saved volume or route remain untouched. A unity engine can be released when output IO stops; a later resume prepares it again. Anonymous process rows retain this choice only within the current session. Hiding an application, call-audio bypass and disabling the mixer keep their existing authority. First-ever control, startup during existing playback, recovery and device changes may still require a brief audio-path handoff.

At displayed 100%, per-app gain is exactly unity. The per-app boost peak limiter is enabled only for requested gain above unity; native tap compensation alone does not enable it. A preallocated per-frame flag retains boost protection for delayed samples while moving through 100%. Unboosted samples keep the same fixed 256-frame delay without extra peak attenuation. This describes the local DSP stage, not a guarantee of bit-perfect end-to-end device or Bluetooth playback.

Before starting a physical bridge, the app confirms the selected volume curve, then writes the destination’s saved master level and mute once. Playback starts only when the slider position, gain in dB, mute and curve all match in the same check. If Core Audio still reports an earlier value, the app checks again at 10 ms intervals for up to 20 retries per verification step. Matching controls incur no delay. A failed write or persistent mismatch aborts startup. Clearing the last per-app/universal route releases unity processing if no separate saved volume or active edit still requires it; remembered volume control remains prepared.

Select outputs in the mixer or macOS. Returning to a native-volume output removes the virtual path. Returning to a fixed-volume output recreates it. If the bridge fails, the app tries to restore an available physical output. Quitting or disabling normally restores the previous playback and sound effects routes. Audio can then resume at the physical device's own level, even if the virtual output was muted.

The Sound output switcher package and audio output priority use the underlying physical destination while fallback is active. Vorssaint's internal driver and loopback devices are excluded from their choices; other vendors' virtual outputs remain selectable. Existing switcher selections containing Vorssaint Audio migrate to its remembered physical output. Repeated shortcut presses track the latest requested destination and discard superseded queued changes.

Audio priority retains disconnected hardware in its saved order and marks it unavailable until it returns. Missing last-known names fall back to device UIDs. On upgrade, both input and output priority lists persistently remove the old private `com.vorssaint.utils.software-volume.bridge.*` identities and internal driver UIDs; unavailable hardware and other vendors' virtual devices are retained. These lists are local preferences, not preconfigured devices shipped to other users.

Driver 1.4/build 6 exposes an output-only device with no hidden input. A bounded PCM property transfers playback to the app's background pump; the physical output callback never reads an input. Access requires the main/development app signed by the driver's leaf certificate, in addition to exclusive PID ownership. Native gain/mute are applied once at final playback. Per-app taps retain their System Audio Recording permission. Physical input streams are disabled and read back before IO starts. The local bridge/component does not save or upload audio. See [microphone boundaries and verification](SOFTWARE-VOLUME-PRIVACY.md).

The app requires build 6, the multichannel configuration interface and the loaded volume-curve interface; playback remains output-only. An older installed driver triggers the optional installer when enabling fallback. App and driver must use the same signing certificate; ad-hoc drivers cannot authorize this transport. A local development installation uses the existing stable signing identity.

The app has separate preferences/permissions under `com.vorssaint.utils.dev`; it does not replace the official app and does not auto-update from official releases.

Search Settings or the Command Bar for the localized **Software volume fallback** label. If Volume mixer is not installed/enabled, the result reveals its card in Features; searching does not enable it or install the driver. With Volume mixer available, the result opens its Settings detail with Options expanded, including when returning after manually collapsing that section. The menu-bar panel keeps its usual collapsed Options default.

## Optional perceptual volume curve

The original software master-volume curve remains the default: 50% is −32 dB, within the existing −64...0 dB range. **Perceptual volume curve** is a separate, default-off checkbox under Software volume fallback in both the menu panel and Settings. It affects only the virtual system master control, including the macOS Sound slider; native hardware volume and per-app attenuation/boost keep their existing behavior.

With the checkbox on, 50% is approximately −10 dB and 25% is −20 dB. Above 1/64 of the slider, amplitude follows `position^(log(10)/log(4))`. A smooth quiet tail below that point retains the −64 dB floor; zero remains silent and 100% remains exact unity. This is an approximate loudness-oriented control curve, not acoustic calibration, a guarantee of equal perceived loudness or hearing protection. Actual loudness depends on content, output hardware, listening conditions and the listener.

Switching curves preserves the driver's current linear gain and mute without rebuilding audio IO; the slider position changes instead. The driver notifies clients of the new scalar value and conversion functions. Device-level saves retain the original numeric linear-dB coordinate, `(actualDB + 64) / 64`, independently of the selected UI curve. Restoring them under either curve preserves audible gain, and older app builds can still read their original meaning. Intermediate local dB dictionaries can also be read. Missing/invalid settings retain the previous safe default attenuation (−32 dB); no migration flag or bulk preference rewrite is needed.

While an output is muted, the app saves zero for older builds and keeps the verified gain in a separate local preference for that device. The bridge starts with the output muted and the saved gain ready for unmuting. Older zero-only records contain no previous gain to restore.

The driver resets the curve to the original mapping on genuine owner-session transitions (claim, release or expiration), preserving gain/mute. Same-owner heartbeats keep the selected mode. This protects older app builds that do not know about the new option.

Build 6 exposes read-only `vcrv` (curve interface version 2) and owner-authorized `vper` (perceptual mode). The app verifies the loaded interface, applies and reads back the requested mode before starting physical playback, and saves actual device dB rather than inferring gain from a potentially stale UI mapping. A failed live mode write/readback leaves the current bridge and attenuation active, reports a localized error and keeps the mode retryable; it never restores unattenuated physical playback just because curve verification failed. The existing optional-driver update prompt handles earlier installed builds. The control conversions run outside the real-time callback; PCM transport and single final gain application are unchanged.

## Output channel layouts

Driver build 5 carries 2–32 channels of Float32 LPCM. The app mirrors the physical output’s preferred channel descriptions and stereo channel assignments. The preferred layout can be smaller than the stream capacity; only its channels are rendered and unused physical channels stay silent. Channel order, center, LFE and height roles are retained. Supported physical sample rates are matched by the virtual output, including 48/96/192 kHz. Channel layout, stereo-map and sample-rate changes invalidate the old playback session and rebuild the bridge.

Format changes use a HAL configuration transaction with virtual IO stopped. The PCM protocol checks channel count, rate, size and session generation. Frames queued before a format change cannot be delivered as the new format. Older installed components use the existing driver-update prompt.

The mixer shows an icon and active output-layout badge in both the menu-bar panel and Settings. Stereo/Mono names and help text are localized. Numbered layouts use channel roles, for example 2.1, 5.1, 7.1 and 5.1.2. Unknown/discrete roles display a channel count. The badge describes the selected output configuration; a media file’s own channel layout can differ. Height notation depends on the labels exposed by Core Audio. Real multichannel HDMI and high-rate playback require validation on the target hardware.

## Remove component

Open Settings > Volume mixer > Options and choose **Remove audio driver**. **Audio privacy** is available in the same settings section. These management actions do not appear in the menu-bar or notch quick controls. The app turns fallback off, restores physical playback, requests administrator approval, removes the dedicated HAL bundle and package receipt, and clears its saved fallback device/levels. Cancelling authorization leaves the component installed and fallback off. **Uninstall Vorssaint completely** also removes the component before deleting the app.

For removal without launching the app, quit Vorssaint and run `./Tools/uninstall-software-volume-driver.sh` in Terminal. A copy is also bundled at `Vorssaint.app/Contents/Resources/uninstall-software-volume-driver.sh`. It requests administrator authorization, verifies the exact bundle identity, removes only the dedicated driver and restarts Core Audio. The official application is untouched.

## Verify

- `./Tools/test-software-volume.sh`: driver, bridge/policy and isolated uninstaller filesystem checks.
- `./Tools/build-software-volume-driver.sh`: driver-interface, ownership, native control and qualified PCM, caller authorization and native-control checks.
- `swiftc Sources/Vorssaint/Services/QuickTools/MicMuteSupport.swift Sources/Vorssaint/Services/Audio/VirtualOutputSupport.swift Tests/SoftwareVolume/BridgeTests.swift -o build/software-volume-bridge-tests && build/software-volume-bridge-tests`: hardware-first policy, restore policy, microphone/channel isolation and progress checks.
- `./build.sh --test`, built app `--selftest`, and `codesign --verify --deep --strict` on app/driver.

### Startup diagnostics

The `software-volume` log category records the exact failed setup stage and any available OSStatus, including its printable four-character code. Startup also records output stream format fields. These diagnostics contain no PCM, session capabilities, device names or UIDs, and no logging runs in the rendering callback. GUI errors remain localized.

After reproducing a failed start, collect the recent local entries with:

```sh
/usr/bin/log show --last 10m --style compact --predicate 'subsystem == "com.vorssaint.utils" AND category == "software-volume"'
```

The bridge records whether physical IO actually started. Failed start/privacy preflight destroys only the registered callback; only successfully started IO is stopped. This avoids an invalid stop during failed startup. It does not establish the cause of the LG HDMI failure reported in PR #3656, or prove recovery of that device. The reporter's exact diagnostic and hardware retest remain necessary. The reported SDK27.2 selftest now passes on the reporter's M4 Pro.

Third-party source, pin and modifications are recorded in `ThirdParty/BlackHole/UPSTREAM.md` with its GPL license. This is a local build, not an official release.

## License and release packaging

BlackHole source at the recorded pin is GPLv3; Vorssaint is GPL-3.0-or-later, so this distribution uses the compatible GPLv3 terms. The package contains our own build of the source, uses Vorssaint Audio branding, preserves upstream notices and includes the exact driver Corresponding Source and build script inside the driver bundle. It does not include upstream's proprietary official installer/binaries or artwork. See `ThirdParty/BlackHole/UPSTREAM.md` and `LICENSE` for the applicable notices and redistribution requirements.

The protected release workflow sets `VORSSAINT_AUDIO_DISTRIBUTION=1`. In this mode packaging fails before creating a distribution unless the driver has an Apple Developer ID Application signature, its leaf certificate matches the app's selected identity, and a valid Developer ID Installer identity belongs to the same team. The final product package is signed with a trusted timestamp and its signature is checked before it is embedded. Import both certificates and private keys into the release keychain (the existing signing P12 can contain both); use `VORSSAINT_INSTALLER_SIGN_IDENTITY` to select the Installer identity explicitly when needed. `VORSSAINT_DRIVER_SIGN_IDENTITY` must use the app's certificate. Local development packaging may still be unsigned and is not a public release. Notarization and the installer’s Gatekeeper assessment in the final disk image remain required before public distribution.

Installation is restricted to the running startup system in the distribution's allowed domains. Both `preinstall` and `postinstall` reject a non-root target volume: the former runs before payload installation, and the latter guards legacy migration and the audio-service restart. This package does not support offline-volume installation.

Deactivation verifies both playback and system-alert defaults before stopping the bridge or releasing ownership and recovery state. A refused write, unchanged/read-failing default or missing destination leaves recovery active with a localized error and a periodic retry. Independently selected outputs are preserved. Removal aborts before the administrator prompt if this restoration fails. If authorization is cancelled or removal fails non-destructively, a previously enabled fallback resumes only while the same installed driver build remains present and ready; successful removal leaves it disabled and clears saved driver levels.

## Driver updates

Each app bundle records the exact driver build it ships in `VorssaintAudioDriverBuild`; the build script derives it from the driver's `CFBundleVersion`. The app requires at least that build and the output-only protocol floor. With fallback already enabled, an older or invalid installed build causes one update offer per app launch. Unused optional components do not trigger an update offer. Declining does not repeat the offer on each audio-device notification; the update action remains available in Options.

The installed version is checked again when opening Installer, so a stale alert cannot launch a downgrade after another update completed. Package metadata also enables version and strict-identifier checks, treats Corresponding Source as data rather than another installable bundle, and preserves a newer legacy component. Installation uses the bundled package and standard macOS administrator approval. No driver binary is downloaded silently. Readiness requires the loaded HAL to expose the owner, session-key and output-PCM interfaces, rather than accepting only a newly copied plist.

Increment the driver build whenever a new driver/protocol or signing-certificate change requires users to reinstall it. Release app and driver signing identities must satisfy the same certificate requirement. The current local development package is unsigned and must not be represented as a notarized public release.

## Multichannel validation, 2026-11-07

Driver 1.3.0/build 5 was installed and tested on Mac Studio with a Samsung Odyssey G85SB DisplayPort output and on MacBook Pro with a Samsung QCQ90S TV connected directly over HDMI. The DisplayPort route retained stereo. The successful HDMI retest reported six-channel, 48 kHz PCM transport, with Vorssaint Audio selected for normal and system sounds and a 5.1 badge in the mixer. The user confirmed playback, native system volume/OSD/mute, and smooth per-app 50% → reset 100% → wait → 110% without the orange microphone indicator. Individual physical surround/LFE speakers and higher hardware sample rates were not independently tested.

The latest optimized builds use macOS SDK 27.2 and Swift 6.4.2. Automated multichannel tests cover every channel count from 2–32 at 48/96/192 kHz, planar/interleaved output and physical channel mapping. Packet/session validation, bounded queues, concurrent PCM, buffered mute and playback drift checks pass. The complete suite including the diagnostic logging follow-up passed 121934/121935 checks; the sole failure remains the baseline `Tests/NotchCompactTests.swift:339` case. The follow-up build, app selftest, driver183, bridge51, uninstall10 and PCM/playback/multichannel suites passed.

PCM polling logs the first distinct failure and subsequent recovery, including OSStatus or non-audio packet-format mismatch details. Owner-renewal failures and stalled playback health are logged separately. No PCM samples, session keys, nonces, device names or UIDs are logged, and logging remains outside the rendering callback.

App/driver signatures passed local packaging and ZIP extraction checks. On the MacBook, strict static app verification also reported added `com.apple.FinderInfo` metadata during successful playback; the installed driver passed verification and the signing certificates matched. A controlled metadata reproduction still passed dynamic caller validation. This does not establish a general explanation for startup failures.

Sleep/wake, HDMI reconnect, physical surround-channel identity and high-rate hardware coverage remain to be repeated with the multichannel revision. The older validation records below describe earlier revisions. Current Stereo, HDMI 5.1 and expanded-Options screenshots are in [the multichannel capture set](pr-assets/software-volume-multichannel/README.md).

## Local validation, 2026-10-31

On macOS 27.2, the tester confirmed Samsung playback, native volume keys/mute/system slider/OSD, per-app 50%/110% and continuous slider changes without the orange microphone indicator. Retaining an existing per-app engine while output IO continues also eliminated the confirmed reset 100% / wait / adjust dropout. The tester subsequently confirmed AirPods playback no longer stutters; an earlier transient disappeared after restart, so its exact cause is not established. No PR3538 gain-ramp code was merged.

Two separate 120-second samples (13 readings, 10 seconds apart) recorded native AirPods app memory 83 MB and driver 5.1 MB, both stable. Active Samsung fallback recorded app 75–76 MB and driver 5.4–7.7 MB, ending 75 MB/5.4 MB. Median driver CPU was 0% on the native route and 7.6% of one CPU core with fallback; the app median was 2%/5.5%. These are short-run observations, not a long-term leak proof or a controlled benchmark of every app feature.

Latest SDK27.2 automated suite including priority migration and remembered control: 119959/119960 checks passed; the sole failure is the previously observed `Tests/NotchCompactTests.swift:339` history-selection test. Mixer 1240, audio priority 24, localization 8651, driver 49, bridge/update 39, uninstall 10, concurrent PCM and playback suites passed. Priority migration tests exercise the production preference loader, persistent removal of retired internal devices, preservation of disconnected hardware/third-party virtual devices, and repeated loading. Driver upgrade policy was tested for missing/older/current/newer/invalid builds, stale offers, cancellation and explicit Off. A temporary signed app requiring build 5 against installed build 4 showed the real update alert and opened its bundled installer; installation was cancelled, leaving the actual driver unchanged.

Selected screenshots and their capture conditions are in [pr-assets/software-volume-output-only](pr-assets/software-volume-output-only/README.md). Final-build Samsung sleep/wake and iPhone microphone recording with concurrent playback are now verified below.

A final owner-death test used SIGKILL with Music paused and fallback active: macOS restored the built-in physical output by the first metadata sample, and remained there throughout a six-second observation. This verifies route restoration with the new transport; it is not a claim of uninterrupted sound during a crash.

The latest optimized SDK27.2 app was checked after the validation-race fix: two clean restarts prepared remembered Music at 100% without interaction. The user confirmed smooth first 100→50%, reset/wait/boost on native AirPods and smooth per-app/system controls on Samsung fallback, without the orange microphone indicator. Reconnected AirPods returned to native output through Audio priority. The latest bundled selftest and strict app/driver signatures passed.

A later controlled native AirPods comparison reproduced a quieter/different sound at per-app 100% with equal hardware volume and mute. The per-app renderer was applying boost peak protection at unity. The corrected unboosted production DSP preserves tested sample values after its fixed delay, including overrange samples; protection remains attached to delayed boosted frames. A synthetic 0.999-amplitude probe previously lost about 0.492 dB; no exact attenuation of the played song was measured. After the fix, the user repeated the comparison and reported no audible difference. Production-callback regressions cover these boundaries, compensation and fallback layouts. Install/update action labels also omit trailing ellipses in all 15 languages.

After the final limiter/unity correction, the user confirmed smooth AirPods per-app 50% → reset 100% → wait → 110%, without the orange microphone indicator.

Final review fixes have deterministic production-method regressions: target controls precede the bridge’s first callback, initialization fails closed on failed/mismatching controls, and clearing a same-device route releases otherwise unnecessary unity processing. The tests failed before their respective fixes (13 startup assertions, 2 route-cleanup assertions) and pass afterwards. No audible two-fixed-output A→B switch was performed on this host.

After installing both final-review fixes, the user confirmed responsive AirPods and Samsung playback/controls without interruptions or the orange microphone indicator. The latest full SDK27.2 suite passed 119959/119960 checks, with only the accepted NotchCompactTests.swift:339 baseline failure; mixer1240, driver49, bridge39, uninstall10, PCM/playback and installer/SDK checks passed. Optimized app selftest and strict app/driver signatures passed. Driver build4 is unchanged.

Final-build Samsung sleep/wake passed. The macOS power log confirmed actual sleep/wake; the same app process resumed Music and the output-only fallback after device re-enumeration, preserving master volume/mute. The user confirmed volume keys, mute/unmute, native icon/OSD, system slider and per-app50/reset100/wait110 after wake, without interruptions or the orange microphone indicator.

Final-build iPhone input coexistence passed with Music playing through Samsung fallback. QuickTime explicitly selected the iPhone microphone; Core Audio associated its active input with that device. The user recorded and listened locally, confirming correct microphone recording and uninterrupted Music. After closing the recording window/quitting QuickTime, the physical input was stopped while Music/fallback continued, and the user confirmed the orange indicator cleared. The voice recording is excluded from publication. This does not certify every duplex USB interface.
