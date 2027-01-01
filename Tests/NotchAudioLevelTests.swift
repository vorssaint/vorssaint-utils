// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import CoreAudio
import Foundation

enum NotchAudioLevelTests {
    static func run(expect: (Bool, String) -> Void) {
        let bands = NotchAudioLevelSupport.bandRanges(sampleRate: 48_000, size: 1024)
        expect(bands.count == 7 && bands.allSatisfy { !$0.isEmpty && $0.lowerBound >= 1 && $0.upperBound <= 512 }
               && zip(bands, bands.dropFirst()).allSatisfy { $0.upperBound <= $1.lowerBound },
               "seven ordered bands cover the usable spectrum without the DC bin")
        let narrow = NotchAudioLevelSupport.bandRanges(sampleRate: 8_000, size: 64)
        expect(narrow.count == 7 && narrow.allSatisfy { !$0.isEmpty && $0.upperBound <= 32 },
               "a narrow spectrum still gives every band at least one bin")
        var magnitudes = [Float](repeating: 0, count: 512)
        expect(NotchAudioLevelSupport.bandLevels(magnitudes: magnitudes, bands: bands).allSatisfy { $0 == 0 },
               "silence is flat")
        magnitudes[Int(700 / (48_000 / 1024.0))] = 0.5
        let levels = NotchAudioLevelSupport.bandLevels(magnitudes: magnitudes, bands: bands)
        expect(levels.count == 7 && levels[3] > 0 && levels.enumerated().allSatisfy { $0.offset == 3 || $0.element == 0 },
               "a 700 Hz tone lights only the band that holds it")
        var smoother = NotchAudioLevelSupport.Smoother()
        let first = smoother.next([0, 0, 0, 1, 0, 0, 0])
        let second = smoother.next([0, 0, 0, 1, 0, 0, 0])
        expect(first[3] > 0.4 && second[3] > first[3] && second[3] <= 1, "bars rise quickly toward their target")
        let released = smoother.next([0, 0, 0, 0, 0, 0, 0])
        expect(released[3] < second[3] && released[3] > second[3] * 0.7, "bars fall more slowly than they rise")
        var quiet = NotchAudioLevelSupport.Smoother()
        var scaled: [Double] = []
        for _ in 0..<12 { scaled = quiet.next([0.1, 0.2, 0.3, 0.3, 0.2, 0.1, 0.05]) }
        expect(scaled.max().map { $0 > 0.8 } == true, "a quiet source still fills the meter")
        expect(NotchAudioLevelSupport.barIndex(0, of: 3, bands: 7) == 1 && NotchAudioLevelSupport.barIndex(1, of: 3, bands: 7) == 3
               && NotchAudioLevelSupport.barIndex(2, of: 3, bands: 7) == 5 && NotchAudioLevelSupport.barIndex(6, of: 7, bands: 7) == 6,
               "fewer bars sample the bands evenly")
        expect(!NotchAudioLevelSupport.fallsBack(heard: false, elapsed: 1) && !NotchAudioLevelSupport.fallsBack(heard: true, elapsed: 10)
               && NotchAudioLevelSupport.fallsBack(heard: false, elapsed: NotchAudioLevelSupport.silenceGrace),
               "a tap that only ever delivers silence hands the bars back to their synthetic motion")
        let domain = "com.vorssaint.tests.audio-levels"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        expect(!NotchAudioLevelSupport.isEnabled(in: defaults),
                "the live equalizer stays off until chosen")
        expect(NotchAudioLevelSupport.silenceGrace >= 5,
               "a tap outlasts a permission prompt being read and a player that buffers before it sounds")
        silenceMemoryContracts(expect: expect)
        tapChangeContracts(expect: expect)
        NotchAudioLevelLifecycleContract.run(expect: expect)
        NotchAudioRingContract.run(expect: expect)
        silenceWatch(expect: expect)
    }

    /// A player can keep reporting that it plays after its sound is gone. The
    /// clock ticks like the analysis does, and the capture counts callbacks
    /// for as long as it runs.
    private static func silenceWatch(expect: (Bool, String) -> Void) {
        struct Player {
            var watch = NotchAudioLevelSupport.SilenceWatch()
            var now = 0.0
            var callbacks: UInt64 = 0
            var capturing = true
            /// Silence streamed by the player wakes a waiting capture at once.
            var streamsSilence = false
            var rests = 0
            var gaveUp = false

            mutating func play(_ seconds: Double, sound: Bool) {
                let end = now + seconds
                if sound { capturing = true }
                while now < end, !gaveUp {
                    now += 0.1
                    if capturing { callbacks += 9 }
                    switch watch.step(hasSound: sound, callbacks: callbacks, now: now) {
                    case .rest:
                        rests += 1
                        callbacks += 1
                        capturing = streamsSilence
                    case .giveUp:
                        gaveUp = true
                        capturing = false
                    case .listen, .resting:
                        break
                    }
                }
            }
        }

        var moved = Player()
        moved.play(60, sound: true)
        moved.play(10, sound: false)
        moved.play(10, sound: true)
        expect(moved.rests == 0 && moved.capturing, "a quiet passage or a gap between tracks keeps the bars listening")
        moved.play(600, sound: false)
        expect(moved.rests == 1 && !moved.capturing && !moved.gaveUp,
               "a player that still says it plays but went silent stops being captured")
        moved.play(5, sound: true)
        expect(moved.watch.step(hasSound: true, callbacks: moved.callbacks, now: moved.now) == .listen,
               "its sound coming back is read again without a new play")
        moved.play(600, sound: false)
        expect(moved.rests == 2 && !moved.capturing && !moved.gaveUp, "and a later silence is let go the same way")

        var streaming = Player()
        streaming.streamsSilence = true
        streaming.play(5, sound: true)
        streaming.play(60, sound: false)
        expect(streaming.gaveUp && streaming.rests == 1,
               "a player streaming silence is given up instead of being stopped and started over and over")
    }

    /// What the player's audio processes moving asks of the tap. A browser
    /// opens and closes the process that makes its sound as tabs come and
    /// go, and the tap is deaf to every one it was not built from.
    private static func tapChangeContracts(expect: (Bool, String) -> Void) {
        let built: Set<Int> = [10, 11]
        expect(NotchAudioLevelSupport.tapChange(tapped: built, current: built) == .none,
               "a process list that stirs around the player leaves its tap alone")
        expect(NotchAudioLevelSupport.tapChange(tapped: built, current: [10, 11, 12]) == .rebuild,
               "a process the player adds is heard by building the tap again around all of them")
        expect(NotchAudioLevelSupport.tapChange(tapped: built, current: [10]) == .restart,
               "a process that leaves takes the tap's ears with it, so the player is read anew")
        expect(NotchAudioLevelSupport.tapChange(tapped: built, current: [10, 12]) == .restart,
               "one leaving while another arrives still counts as leaving")
        expect(NotchAudioLevelSupport.tapChange(tapped: built, current: []) == .restart,
               "a player with no audio process left is read from scratch, not rebuilt around nothing")
        expect(NotchAudioLevelSupport.processSettle > 0 && NotchAudioLevelSupport.processSettle < 1,
               "the player's processes are read once a burst has settled, and within the same play")
    }

    /// Giving up on a silent tap must cost one play, never the session.
    private static func silenceMemoryContracts(expect: (Bool, String) -> Void) {
        func playback(_ title: String, pid: pid_t) -> NotchPlayback {
            let track = RadialNowPlayingSnapshot(title: title, artist: "Artist", album: "Album",
                                                 artworkData: nil, appBundleIdentifier: "org.example.player",
                                                 appPID: pid)
            return NotchPlayback(track: track, isPlaying: true, elapsed: 0, duration: 180, rate: 1,
                                 sampledAt: Date(timeIntervalSinceReferenceDate: 0), canSeek: false,
                                 itemIdentifier: title, canSendCommandsDirectly: true)
        }
        let first = NotchMusicIdentity(playback("First", pid: 42))
        let second = NotchMusicIdentity(playback("Second", pid: 42))
        let other = NotchMusicIdentity(playback("First", pid: 43))
        var memory = NotchAudioLevelSupport.SilenceMemory()
        expect(memory.reads(first), "a player is read before anything is known about it")
        memory.giveUp(on: first)
        expect(!memory.reads(first), "the play a tap stayed silent on keeps the synthetic motion")
        expect(memory.reads(second) && memory.reads(other),
               "another track, or another player, is still read")
        memory.giveUp(on: first)
        memory.rearm()
        expect(memory.reads(first), "pressing play again reads the same track once more")
    }
}

/// The real ring receives memory-backed audio buffers, without a device or
/// an audio thread. Its declaration is extracted on every test build.
enum NotchAudioRingContract {
    static func run(expect: (Bool, String) -> Void) {
        let ring = NotchAudioRing(capacity: 2)
        expect(!ring.hasHeard(gain: 1) && !ring.hasHeard(gain: 4),
               "an empty ring is silent even with multichannel compensation")
        var samples: [Float] = [0.0005, 0.0005]
        samples.withUnsafeMutableBufferPointer { buffer in
            ring.write(AudioBuffer(mNumberChannels: 2,
                                   mDataByteSize: UInt32(buffer.count * MemoryLayout<Float>.size),
                                   mData: buffer.baseAddress))
        }
        expect(!ring.hasHeard(gain: 1), "quiet uncorrected samples stay below the sound threshold")
        expect(ring.takeSound(gain: 4) && !ring.takeSound(gain: 4), "each sound is reported once, at the corrected level")
        expect(ring.hasHeard(gain: 4), "corrected quiet samples prove the tap has sound")
        let heardAfterDrop = ring.hasHeard(gain: 1)
        expect(heardAfterDrop, "a correction drop cannot undo sound the ring already heard")
        expect(!NotchAudioLevelSupport.fallsBack(heard: heardAfterDrop, elapsed: 9),
               "a correction drop after the grace period does not abandon a proven audio reader")
        samples = [0, 0]
        samples.withUnsafeMutableBufferPointer { buffer in
            ring.write(AudioBuffer(mNumberChannels: 2,
                                   mDataByteSize: UInt32(buffer.count * MemoryLayout<Float>.size),
                                   mData: buffer.baseAddress))
        }
        expect(ring.hasHeard(gain: 1), "later silence does not revoke the ring's proof of sound")
        expect(!ring.takeSound(gain: 4), "silence after a sound is still told apart from it")
        expect(!NotchAudioRing(capacity: 2).hasHeard(gain: 4),
               "a new ring still has to prove its own sound")
    }
}


/// The production service is extracted here; only its preference inputs,
/// playback publisher and asynchronous hardware reader are replaced.
typealias NotchAudioTestSilenceMemory = NotchAudioLevelSupport.SilenceMemory

enum NotchAudioLevelLifecycleContract {
    final class NSWorkspace {
        static let shared = NSWorkspace()
        var accessibilityDisplayShouldReduceMotion = false
    }
    enum AppFeature {
        case notchLiveEqualizer
        var isAvailable: Bool { true }
    }
    enum NotchSupport { static func isEnabled() -> Bool { true } }
    enum NotchAudioLevelSupport {
        typealias SilenceMemory = NotchAudioTestSilenceMemory
        static let isSupported = true
        static var enabled = false
        static func isEnabled() -> Bool { enabled }
    }
    final class NotchMusicService {
        static let shared = NotchMusicService()
        @Published var playback: NotchPlayback?
    }
    final class NotchAudioLevelReader {
        static var instances: [NotchAudioLevelReader] = []
        let onLevels: ([Double]) -> Void
        let onSilence: () -> Void
        let onUnavailable: () -> Void
        let onProcessesLeft: () -> Void
        private(set) var stopped = false

        init(pid: pid_t, onLevels: @escaping ([Double]) -> Void,
             onSilence: @escaping () -> Void, onUnavailable: @escaping () -> Void,
             onProcessesLeft: @escaping () -> Void) {
            self.onLevels = onLevels
            self.onSilence = onSilence
            self.onUnavailable = onUnavailable
            self.onProcessesLeft = onProcessesLeft
            Self.instances.append(self)
        }
        func start() {}
        func stop() { stopped = true }
    }

    static func run(expect: (Bool, String) -> Void) {
        typealias Reader = NotchAudioLevelReader
        let service = NotchAudioLevelService.shared
        let music = NotchMusicService.shared
        func playback(playing: Bool = true) -> NotchPlayback {
            let track = RadialNowPlayingSnapshot(title: "Track", artist: "Artist", album: "Album",
                                                artworkData: nil, appBundleIdentifier: "org.example.player",
                                                appPID: 42)
            return NotchPlayback(track: track, isPlaying: playing, elapsed: 0, duration: 180, rate: 1,
                                 sampledAt: Date(timeIntervalSinceReferenceDate: 0), canSeek: false,
                                 itemIdentifier: "track", canSendCommandsDirectly: true)
        }
        // A barrier behind the service's callbacks drains only the main queue;
        // it neither creates a device nor depends on a player's timing.
        func drain() {
            var reached = false
            DispatchQueue.main.async { reached = true }
            let deadline = Date().addingTimeInterval(1)
            while !reached && Date() < deadline {
                RunLoop.current.run(until: Date().addingTimeInterval(0.001))
            }
            expect(reached, "the audio lifecycle fixture drains its callback queue")
        }
        func enable(_ value: Bool) {
            NotchAudioLevelSupport.enabled = value
            service.syncWithPreferences()
            drain()
        }
        defer {
            enable(false)
            NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
            music.playback = nil
            Reader.instances.removeAll()
            drain()
        }
        music.playback = playback()
        enable(true)
        guard let first = Reader.instances.last else {
            expect(false, "playing starts an audio reader")
            return
        }
        var publications: [[Double]?] = []
        let observation = service.$levels.dropFirst().sink { publications.append($0) }
        first.onLevels([0, 0, 0, 0, 0, 0, 0])
        drain()
        for _ in 0..<10 { first.onLevels([0, 0, 0, 0, 0, 0, 0]) }
        drain()
        expect(publications.count == 1 && service.levels == [0, 0, 0, 0, 0, 0, 0],
               "identical audio samples do not invalidate the island again")
        first.onLevels([0, 0, 0.25, 0, 0, 0, 0])
        drain()
        first.onLevels([0, 0, 0, 0, 0, 0, 0])
        drain()
        expect(publications.count == 3,
               "a changed spectrum and its return to silence are both published")
        enable(false)
        expect(publications.count == 4 && publications.last! == nil,
               "stopping still publishes the transition from silent levels to no reader")
        observation.cancel()
        enable(true)
        guard let active = Reader.instances.last else { return }
        var current = active
        let lateCallbacks: [(String, (Reader) -> Void)] = [
            ("levels", { $0.onLevels([0.1]) }),
            ("silence", { $0.onSilence() }),
            ("unavailable", { $0.onUnavailable() }),
            ("departing processes", { $0.onProcessesLeft() })
        ]
        for (name, callback) in lateCallbacks {
            let previous = current
            enable(false)
            enable(true)
            guard let replacement = Reader.instances.last else { return }
            current = replacement
            expect(previous.stopped && previous !== current && !current.stopped,
                   "reenabling the equalizer replaces the reader for the same player")
            let count = Reader.instances.count
            current.onLevels([0.75])
            drain()
            callback(previous)
            drain()
            expect(!current.stopped && Reader.instances.count == count && service.levels == [0.75],
                   "late \(name) from a stopped reader cannot change its replacement")
        }
        let previous = current
        let beforeRestart = Reader.instances.count
        current.onProcessesLeft()
        drain()
        expect(previous.stopped && Reader.instances.count == beforeRestart + 1 && service.levels == nil,
               "the current reader's departing processes still restart its tap")
        guard let restarted = Reader.instances.last else { return }
        current = restarted
        current.onLevels([0.6])
        drain()
        previous.onUnavailable()
        drain()
        expect(!current.stopped && service.levels == [0.6],
               "an old route failure cannot stop a reader created by process recovery")
        current.onSilence()
        drain()
        let afterSilence = Reader.instances.count
        music.playback = playback()
        drain()
        expect(current.stopped && service.levels == nil && Reader.instances.count == afterSilence,
               "a silent current reader falls back for this play without immediately retrying")
        music.playback = playback(playing: false)
        drain()
        music.playback = playback()
        drain()
        expect(Reader.instances.count == afterSilence + 1,
               "pausing and playing rearms the same track after silence")
        guard let resumed = Reader.instances.last else { return }
        music.playback = playback(playing: false)
        drain()
        resumed.onSilence()
        drain()
        let afterPausedSilence = Reader.instances.count
        music.playback = playback()
        drain()
        expect(resumed.stopped && Reader.instances.count == afterPausedSilence + 1,
               "silence heard during the pause grace does not write the next play off")
        guard let replayed = Reader.instances.last else { return }
        replayed.onUnavailable()
        drain()
        let afterFailure = Reader.instances.count
        music.playback = playback()
        drain()
        expect(replayed.stopped && Reader.instances.count == afterFailure + 1,
               "a current device failure releases the reader but permits the next playback update to retry")

        guard let waiting = Reader.instances.last else { return }
        music.playback = playback(playing: false)
        drain()
        music.playback = playback()
        drain()
        guard let fresh = Reader.instances.last else { return }
        let afterResume = Reader.instances.count
        expect(waiting.stopped && fresh !== waiting && !fresh.stopped,
               "resuming before any sound gives the new play a fresh reader")
        waiting.onSilence()
        waiting.onUnavailable()
        waiting.onProcessesLeft()
        waiting.onLevels([0.1])
        drain()
        expect(!fresh.stopped && Reader.instances.count == afterResume && service.levels == nil,
               "a delayed silence report from the pause cannot write off the resumed play")
        fresh.onSilence()
        drain()
        music.playback = playback()
        drain()
        expect(fresh.stopped && Reader.instances.count == afterResume,
               "the resumed play can still give up once if its fresh reader also stays silent")

        music.playback = playback(playing: false)
        drain()
        music.playback = playback()
        drain()
        guard let audible = Reader.instances.last else { return }
        audible.onLevels([0.8])
        drain()
        let beforeAudiblePause = Reader.instances.count
        music.playback = playback(playing: false)
        drain()
        music.playback = playback()
        drain()
        expect(!audible.stopped && Reader.instances.count == beforeAudiblePause && service.levels == [0.8],
               "a short pause preserves a reader that already delivered sound")

        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = true
        service.syncWithPreferences()
        drain()
        expect(audible.stopped && service.levels == nil,
               "Reduce Motion stops audio analysis because the bars cannot use its levels")
        music.playback = playback()
        drain()
        expect(Reader.instances.count == beforeAudiblePause,
               "playback updates do not restart the live equalizer while motion is reduced")
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion = false
        service.syncWithPreferences()
        drain()
        expect(Reader.instances.count == beforeAudiblePause + 1 && Reader.instances.last?.stopped == false,
               "restoring motion resumes the chosen live equalizer on the current player")
    }
}
