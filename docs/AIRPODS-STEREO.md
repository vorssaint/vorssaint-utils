# AirPods stereo microphone

Install **AirPods stereo microphone** from Features, then open **Settings → Sound → AirPods stereo microphone**. The feature is uninstalled and disabled by default. It requires Apple silicon and macOS 26 or later. It checks the Bluetooth audio device's Stereo HFP support, enablement and writable format property before requesting a change. The expected compatible models are AirPods Pro 2 or later and AirPods 4; firmware and macOS still decide the actual format.

By default it follows the system output. You can instead pin one connected, supported headset. A disconnected pinned headset stays selected without silently taking over another one. Output and microphone priority settings continue to select system devices independently; this feature never changes those selections.

The profile request waits until output playback pauses and an existing microphone session ends, since requesting the format during playback can produce 24 kHz stereo. The settings page shows the device, measured sample rate, waiting/paused state or a degraded-format warning. If a format request is accepted but the short confirmation wait expires, the page explains that Bluetooth confirmation is pending, with playback/retry guidance; it does not keep displaying “Switching…”. A later SCO notification still completes the transition. A low-stereo result receives at most one recovery cycle per enable, after playback pauses.

“Keep microphone ready” is off by default. When enabled with microphone permission, it keeps the paired input transport warm with every input and output stream disabled on its IOProc. It does not read, record or store audio. It can consume additional headset battery and keep the system microphone indicator visible. Permission is requested only from an explicit settings action. Declining permission leaves profile control available.

Idle pause offers Never, 5, 10 (default) or 30 minutes. “Stay active while audio plays” defaults on. Sleep pause defaults on; screen-lock pause defaults off. Disabling or uninstalling stops discovery, observers, idle timer and the input hold, and releases the format request. Quit waits for release before exiting. If another app still owns the input, macOS may keep its call profile until that app releases it.

## Compatibility limits

Stereo HFP is bidirectional call audio, with different tuning from A2DP media playback. Spatial Audio is unavailable in this mode, and bass can sound lighter. AirPods firmware may map a stem squeeze to call mute/unmute rather than media play/pause. Other Bluetooth peripherals can force a lower rate. The implementation uses undocumented `shsp`, `shen`, `btfo` and `avcp` CoreAudio selectors, so future macOS releases may change or remove support; missing capabilities leave the feature inactive.

The transition, silent-input and volume-handling code is adapted from [Airband](https://tangled.org/kaeden.codes/airband), revision `889e28cb261e09a42fa2d8da90e4b289e4b518a1`, by Kaeden Murphy. Its [MIT license](../Resources/Licenses/Airband.txt) is retained and bundled with the app. Vorssaint supplies its own settings, feature lifecycle, preference and permission integration. No Airband app, updater or dependency is installed.

## Validation

`./build.sh --test-suite=airpods-stereo` exercises production code with a scripted Bluetooth pair. The fake models asynchronous SCO/A2DP transitions, input IO stopping late, format writes being ignored while IO runs, and a forced low-stereo result. Tests cover playback gating, rapid disable/enable, in-flight warm-up changes, failure handling, permission denial, capability/platform gating, selection changes, stale discovery, feature removal, disconnect/reconnect, sleep/wake and lock/unlock notifications, shutdown, settings backup and every language's strings.

These simulated transitions do not demonstrate real audio quality, microphone latency, volume safety, headset battery use or firmware behavior. Before marking the PR ready for review, test a supported physical pair with:

1. Playback paused at enable, then music plus a call or dictation; verify the displayed rate and actual stereo channels.
2. Enable/disable microphone warm-up, including permission denial; confirm mic usability and that the input hold is released.
3. Rapid toggles, headset switches, unplug/reconnect, sleep/wake, screen lock/unlock, idle timeout and quit.
4. Different system volumes and stereo balance before and after transitions; confirm no volume jump or unintended balance change.
5. Audio device priority, the volume mixer, Mic Mute and AirPods stem controls, separately and together.
