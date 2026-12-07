// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The decisions behind a global microphone mute, kept apart from the audio
/// calls so they can be pinned down by tests: which devices the mute has to
/// reach, which ones it must never touch, and how a device gets its level back.
enum MicMuteSupport {
    /// The app's own private aggregate devices: the mixer's, the island's
    /// level reader's and the recorder's. Each carries a tapped app's audio,
    /// not a microphone, and muting one would silence the very thing it is
    /// rendering or reading; a private aggregate is still listed to the
    /// process that created it, so every device list skips them by name.
    static let ownDeviceNames: Set<String> = ["Vorssaint Mixer", "Vorssaint AirPlay", "Vorssaint Island Levels",
                                              "Vorssaint Recorder"]

    /// The level a device falls back to when nothing was ever saved for it:
    /// loud enough to be usable, quiet enough not to startle.
    static let fallbackVolume: Float = 0.75
    /// Below this, a level is treated as silence. Matching the older volume
    /// save check keeps unmute from restoring a zero it never meant to keep.
    static let silenceThreshold: Float = 0.01
    /// Drivers often nudge a restored master a hair off the saved scalar.
    /// Mute switches stay exact; only gain uses this slack.
    static let volumeMatchTolerance: Double = 0.05
    /// Devices without a readable stream layout still get the stereo pair
    /// tried, the way the mute used to.
    static let minimumChannelCount = 2
    /// CoreAudio's master element. Kept as a number so this file stays
    /// free of the HAL import the tests do not need.
    static let masterElement: UInt32 = 0
    /// `kAudioDeviceTransportTypeBuiltIn` ('bltn'). Built-in mics honor mute
    /// and input volume; many USB camera mics report those controls at zero
    /// while still delivering live samples to every app.
    static let builtInTransport: UInt32 = 0x626C746E

    static func isOwnDevice(name: String) -> Bool {
        ownDeviceNames.contains(name)
    }

    /// Whether device-level mute/volume can be trusted to silence capture.
    static func honorsDeviceMute(transport: UInt32?) -> Bool {
        transport == builtInTransport
    }

    /// USB camera mics often ignore mute/volume writes and omit usable
    /// notifications. Those need a timed poll; built-in inputs with working
    /// listeners do not.
    static func needsMuteEnforcementPoll(transport: UInt32?) -> Bool {
        !honorsDeviceMute(transport: transport)
    }

    /// Verified system-default swap while mute is on: only recorded after the
    /// replacement write succeeds, and only restored while that replacement is
    /// still selected.
    struct DefaultInputRecovery: Equatable {
        let original: String
        let replacement: String

        var storage: [String: String] {
            ["original": original, "replacement": replacement]
        }
    }

    /// What unmute should do with a saved default-input recovery.
    enum DefaultInputRecoveryDisposition: Equatable {
        /// Still on the mic this app chose; put the original back.
        case restore(original: String)
        /// Already original, or the user picked something else — drop the record.
        case clear
        /// No current default to judge; keep the record for a later attempt.
        case retain
    }

    /// Accept only a complete original/replacement pair. A bare UID from an
    /// older build is incomplete and must not drive a restore.
    static func defaultInputRecovery(from stored: Any?) -> DefaultInputRecovery? {
        let values: [String: String]?
        if let typed = stored as? [String: String] {
            values = typed
        } else if let any = stored as? [String: Any] {
            var parsed: [String: String] = [:]
            for (key, value) in any {
                guard let string = value as? String else { continue }
                parsed[key] = string
            }
            values = parsed
        } else {
            values = nil
        }
        guard let values,
              let original = values["original"], !original.isEmpty,
              let replacement = values["replacement"], !replacement.isEmpty,
              original != replacement else { return nil }
        return DefaultInputRecovery(original: original, replacement: replacement)
    }

    static func defaultInputRecoveryDisposition(recovery: DefaultInputRecovery,
                                                currentUID: String?) -> DefaultInputRecoveryDisposition {
        guard let currentUID else { return .retain }
        if currentUID == recovery.original { return .clear }
        if currentUID == recovery.replacement { return .restore(original: recovery.original) }
        return .clear
    }

    /// A level worth remembering. Saving a zero would make the unmute restore
    /// silence, which is how a re-applied mute could strand a microphone.
    static func shouldSaveVolume(_ volume: Float?) -> Bool {
        guard let volume else { return false }
        return volume > silenceThreshold
    }

    /// The first real level is the one unmute should put back. A later
    /// re-apply, from an app raising gain while we are muted, must not
    /// replace it or the user would get that app's level instead of their own.
    static func shouldReplaceSavedVolume(existing: Double?, current: Float?) -> Bool {
        if let existing, existing > Double(silenceThreshold) { return false }
        return shouldSaveVolume(current)
    }

    /// Capture is silent only when the input volume is down, because that is
    /// the control recording apps actually hear. A mute switch that reads
    /// engaged while the level is still live is not silence; a device with
    /// no volume control at all still counts the switch.
    static func isCaptureSilenced(muteSwitch: UInt32?, volume: Float?) -> Bool {
        if let volume { return volume <= silenceThreshold }
        return muteSwitch == 1
    }

    /// A microphone the user silenced themselves is left alone, so unmuting
    /// later never opens something this app did not close. One this app
    /// already muted is still ours even when it is already quiet.
    static func shouldLeaveUntouched(owned: Bool, captureSilenced: Bool) -> Bool {
        !owned && captureSilenced
    }

    struct InputControls {
        enum Gain { case unavailable, unreadable, silent, audible }
        let gain: Gain
        let muteSwitch: UInt32?
        /// Gain addresses actually read at or below the silence threshold.
        var silentGains: Set<String> = []
        /// Mute elements actually observed engaged: the main switch or all channels.
        var mutedElements: ClosedRange<UInt32>?

        var isSilenced: Bool {
            gain == .silent || (gain == .unavailable && muteSwitch == 1)
        }

        /// A driver losing a readable gain control does not establish that it opened.
        func opened(since previous: InputControls) -> Bool {
            previous.isSilenced && ((previous.gain == .silent && gain == .audible)
                || (previous.muteSwitch == 1 && muteSwitch == 0))
        }
    }

    /// What an unmute has to do to a device this app muted. The mute switch
    /// and the volume are separate controls: clearing one must not skip the
    /// other, or a mute that zeroed the level would leave the microphone dead.
    enum RestoreNeed: Equatable {
        case alreadyAudible
        case unreadable
        case restore(clearMute: Bool, restoreVolume: Bool)
    }

    static func restoreNeed(muteSwitch: UInt32?, volume: Float?, hasSavedVolume: Bool = false) -> RestoreNeed {
        let muteOn = muteSwitch == 1
        guard let volume else {
            if hasSavedVolume { return .unreadable }
            return muteOn ? .restore(clearMute: true, restoreVolume: false) : .unreadable
        }
        let quiet = volume <= silenceThreshold
        if !muteOn && !quiet { return .alreadyAudible }
        return .restore(clearMute: muteOn, restoreVolume: quiet)
    }

    static func volumeToRestore(uid: String,
                                saved: [String: Double],
                                legacy: Double) -> Float {
        if let value = saved[uid], value > Double(silenceThreshold) { return Float(value) }
        if legacy > Double(silenceThreshold) { return Float(legacy) }
        return fallbackVolume
    }

    /// Mute is on or off; gain may settle a little away from the saved value
    /// after a master/channel write. Slack only applies between audible
    /// levels — a near-zero residual must still be written down to mute.
    static func controlValuesMatch(_ left: Double, _ right: Double, isMute: Bool) -> Bool {
        guard left.isFinite && right.isFinite else { return false }
        if isMute { return abs(left - right) <= 0.0001 }
        let delta = abs(left - right)
        if delta <= 0.0001 { return true }
        let audible = Double(silenceThreshold)
        guard left > audible, right > audible else { return false }
        return delta <= volumeMatchTolerance
    }

    /// Master first, then every channel the stream layout named, never fewer
    /// than a stereo pair so a device that hides its count still gets 1 and 2.
    static func inputChannelElements(channelCount: Int) -> [UInt32] {
        let channels = max(channelCount, minimumChannelCount)
        return [masterElement] + (1...channels).map { UInt32($0) }
    }

    /// Which devices an unmute has to touch. Normally only the ones this app
    /// muted, so a microphone the user silenced in System Settings stays
    /// silenced. With no record at all (settings restored onto another Mac, or
    /// a state from before this was tracked) every present device is restored:
    /// leaving someone muted with no way back is the worse failure. An empty
    /// record is different from a missing one: it means the sweep ran and
    /// every device was already silent by the user's own hand, so there is
    /// nothing this app is allowed to open.
    static func restoreTargets(recorded: [String]?, present: [String]) -> [String] {
        guard let recorded else { return present }
        let wanted = Set(recorded)
        return present.filter { wanted.contains($0) }
    }

    /// The claims a sweep carries forward untouched: the devices this app
    /// silenced that are not here right now. A headset unplugged while muted
    /// comes back still silenced, and it is still this app's to release;
    /// dropping the claim would leave it muted with nothing left to unmute it.
    static func absentClaims(recorded: [String]?, present: [String]) -> [String] {
        let here = Set(present)
        return (recorded ?? []).filter { !here.contains($0) }
    }

    /// Only consecutive attempts to silence an input accumulate. A quiet
    /// sweep or a new device ID starts over; persistent failures back off
    /// from a quarter second to half a minute.
    struct Retry {
        let deviceID: UInt32
        let onlyWhileIdle: Bool
        let attempts: Int
        let lastAttempt: TimeInterval
        let deadline: TimeInterval?

        init(deviceID: UInt32, onlyWhileIdle: Bool, previous: Retry?, now: TimeInterval) {
            self.deviceID = deviceID
            self.onlyWhileIdle = onlyWhileIdle
            lastAttempt = now
            if let previous, previous.deviceID == deviceID, previous.onlyWhileIdle == onlyWhileIdle,
               !onlyWhileIdle || previous.deadline != nil || now - previous.lastAttempt < 0.25 {
                attempts = min(previous.attempts + 1, 10)
            } else {
                attempts = 1
            }
            deadline = attempts < 3 ? nil : now + min(30, 0.25 * Double(1 << (attempts - 3)))
        }
    }
}
