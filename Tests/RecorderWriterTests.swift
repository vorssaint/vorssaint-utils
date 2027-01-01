// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Darwin

enum RecorderWriterTests {
    static func run(_ suite: TestSuite) {
        checkClock(suite)
        checkAudioNormalization(suite)
        checkPreparation(suite)
        let finished = DispatchSemaphore(value: 0)
        Task.detached {
            do {
                try await checkAudioOnly(suite)
                try await checkFinalFrame(suite)
                try await checkWriteFailure(suite)
                try await check(suite)
                try await check(suite, delayedVideo: true)
                try await check(suite, delayedVideo: true, capturesAudio: false)
                try await check(suite, changingMicrophone: true)
                try await check(suite, delayedVideo: true, changingMicrophone: true)
                try await check(suite, changingMicrophone: true, microphoneChannels: 4)
                try await check(suite, changingMicrophone: true, microphoneChannels: 1,
                                microphoneFormat: .pcmFormatInt16)
                try await check(suite, changingMicrophone: true, microphoneChannels: 1,
                                microphoneFormat: .pcmFormatInt16, malformedMicrophone: true)
                try await check(suite, changingSystemAudio: true)
            }
            catch { suite.expect(false, "recorder writer fixture failed: \(error)") }
            finished.signal()
        }
        suite.expect(finished.wait(timeout: .now() + 90) == .success,
                     "recorder writer scenarios finish within their bounded fixture deadline")
    }

    /// The file size limit makes the system refuse a write in the middle of a
    /// recording, the way a full disk does, without filling one.
    private static func checkWriteFailure(_ suite: TestSuite) async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("recorder-fail-\(UUID())", isDirectory: true)
            .appendingPathComponent("Recordings", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        let store = RecorderTakeStore(root: root)
        guard let take = store.makeTake(),
              let writer = RecorderWriter(url: take.videoURL,
                  pixelSize: CGSize(width: RecorderCaptureRateTests.width, height: RecorderCaptureRateTests.height),
                  frameRate: 30, capturesSystemAudio: true, capturesMicrophone: false,
                  pauseClock: RecorderPauseClock())
        else { throw RecorderCaptureRateTests.FixtureFailure.writerFailed }
        var failures: [RecorderFailure] = []
        writer.onFailure = { failures.append($0) }
        guard writer.start() else { throw RecorderCaptureRateTests.FixtureFailure.writerFailed }
        writer.beginSession(at: time(100))

        var original = rlimit()
        precondition(getrlimit(RLIMIT_FSIZE, &original) == 0)
        let handler = signal(SIGXFSZ, SIG_IGN)
        defer {
            setrlimit(RLIMIT_FSIZE, &original)
            signal(SIGXFSZ, handler)
        }
        func second(_ index: Int) async throws {
            let at = time(100 + Double(index))
            for (sample, kind) in [
                (try RecorderCaptureRateTests.frame(index: index % 12, at: at), RecorderCaptureEngine.Kind.video),
                (RecorderSampleTimingTests.audio(count: 48_000, time: at), .systemAudio),
            ] {
                var attempts = 0
                while writer.append(sample, kind: kind) == .notReady, writer.failure == nil {
                    attempts += 1
                    guard attempts < 4_000 else { throw RecorderCaptureRateTests.FixtureFailure.dropped }
                    try await Task.sleep(nanoseconds: 1_000_000)
                }
            }
        }
        var index = 0
        while index < 25 { try await second(index); index += 1 }
        try await Task.sleep(nanoseconds: 300_000_000)
        suite.expect(failures.isEmpty && writer.failure == nil, "a healthy recording reports no failure")
        let size = try take.videoURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        var limit = original
        limit.rlim_cur = rlim_t(size + 1)
        precondition(setrlimit(RLIMIT_FSIZE, &limit) == 0)
        while index < 120, writer.failure == nil { try await second(index); index += 1 }
        try await second(index)
        try await second(index + 1)
        setrlimit(RLIMIT_FSIZE, &original)

        suite.expect(failures == [.writerFailed], "a file that stops accepting media is reported once, while recording")
        let finished = await writer.finish(at: time(Double(102 + index)))
        suite.expect(!finished, "a failed file is never presented as complete")
        let readable = await store.holdsReadableVideo(take)
        let kept = try await AVURLAsset(url: take.videoURL).loadTracks(withMediaType: .video).first?
            .load(.timeRange).end.seconds ?? 0
        suite.expect(readable && kept >= 10,
                     "what was recorded before the failure is still there to deliver (\(kept) of \(index) seconds)")
        try Data("not a movie".utf8).write(to: take.videoURL)
        let broken = await store.holdsReadableVideo(take)
        suite.expect(!broken, "a file without readable picture is not delivered")

        func wrapped(_ domain: String, _ code: Int) -> NSError {
            NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue,
                    userInfo: [NSUnderlyingErrorKey: NSError(domain: domain, code: code)])
        }
        suite.expect(RecorderWriter.isOutOfSpace(AVError(.diskFull))
                     && RecorderWriter.isOutOfSpace(wrapped(NSPOSIXErrorDomain, Int(ENOSPC)))
                     && RecorderWriter.isOutOfSpace(wrapped(NSOSStatusErrorDomain, Int(ENOSPC)))
                     && !RecorderWriter.isOutOfSpace(wrapped(NSPOSIXErrorDomain, Int(EFBIG)))
                     && !RecorderWriter.isOutOfSpace(nil),
                     "only a full disk is described as one")
    }

    private static func checkFinalFrame(_ suite: TestSuite) async throws {
        enum Pressure { case transient, sustained, rejected }
        for pressure in [Pressure.transient, .sustained, .rejected] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("recorder-end-\(UUID()).mov")
            defer { try? FileManager.default.removeItem(at: url) }
            let clock = RecorderPauseClock()
            let size = CGSize(width: RecorderCaptureRateTests.width, height: RecorderCaptureRateTests.height)
            guard let writer = RecorderWriter(url: url, pixelSize: size, frameRate: 30,
                capturesSystemAudio: true, capturesMicrophone: false, pauseClock: clock),
                  writer.start() else { throw RecorderCaptureRateTests.FixtureFailure.writerFailed }
            writer.beginSession(at: time(100))
            for index in 0..<12 {
                let source = time(100) + CMTime(value: Int64(index), timescale: 30)
                try await feed(RecorderCaptureRateTests.frame(index: index, at: source), kind: .video, to: writer)
            }
            try await feed(RecorderSampleTimingTests.audio(count: 48_000, time: time(100)),
                           kind: .systemAudio, to: writer)
            clock.pause(at: 101)

            // Force backpressure even on a machine that has already encoded the burst.
            var attempts: [CMTime] = []
            var accepted = 0
            let finished = await writer.finish(at: time(103)) { input, sample in
                attempts.append(CMSampleBufferGetPresentationTimeStamp(sample))
                if pressure == .rejected { return .dropped }
                guard pressure == .transient, attempts.count > 2, input.isReadyForMoreMediaData
                else { return .notReady }
                guard input.append(sample) else { return .dropped }
                accepted += 1
                return .appended
            }
            suite.expect(!attempts.isEmpty && attempts.allSatisfy { $0 == time(1) },
                         "each attempt uses the same stop time with the pause removed")
            suite.expect(finished && !writer.didFail && writer.videoFrameCount == 12,
                         "a busy encoder never costs the take its captured frames")
            guard finished else { continue }
            let levels = try await RecorderExportEncoderTests.shownLevels(url)
            suite.expect(levels.count >= 12 && abs((levels.last ?? 0) - RecorderExportEncoderTests.level(11)) <= 7,
                         "the last captured image is still readable under \(pressure) pressure")
            let tracks = try await AVURLAsset(url: url).load(.tracks)
            suite.expect(tracks.count == 2, "the take keeps both tracks under \(pressure) pressure")
            for track in tracks {
                if pressure == .transient || track.mediaType == .audio {
                    let range = try await track.load(.timeRange)
                    suite.expect(abs(range.end.seconds - 1) < 0.03, "\(track.mediaType.rawValue) lasts until the pause")
                }
            }
            switch pressure {
            case .transient:
                suite.expect(accepted == 1 && attempts.count >= 3, "the closing frame is accepted exactly once")
            case .sustained:
                suite.expect(accepted == 0, "a timeout still closes the original recording")
            case .rejected:
                suite.expect(attempts.count == 1, "a rejected closing frame is never submitted again")
            }
        }
    }

    private static func checkAudioOnly(_ suite: TestSuite) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let recordings = root.appendingPathComponent("Recordings", isDirectory: true)
        for sources in [(true, false, 0.0), (false, true, 0.0), (true, true, 0.0),
                        (true, false, 0.5), (false, true, 0.5), (true, true, 0.5)] {
            let dual = sources.0 && sources.1
            let expectedExtension = dual ? "mov" : "m4a"
            let mode = RecorderTakeStore.AudioContainer(systemAudio: sources.0, microphone: sources.1)
            var recordingStore: RecorderTakeStore? = RecorderTakeStore(root: recordings)
            guard let take = recordingStore?.makeTake(audioContainer: mode) else {
                suite.expect(false, "audio-only take can be allocated")
                continue
            }
            let clock = RecorderPauseClock()
            guard let writer = RecorderWriter(url: take.videoURL, pixelSize: .zero, audioOnly: true,
                frameRate: 60, capturesSystemAudio: sources.0, capturesMicrophone: sources.1,
                pauseClock: clock) else {
                suite.expect(false, "audio-only writer prepares without video dimensions")
                continue
            }
            suite.expect(writer.start(), "audio-only writer starts")
            writer.beginSession(at: time(100))
            suite.expect(!writer.hasRequiredMedia, "an empty writer cannot succeed")
            for index in 0..<100 {
                if index == 40 {
                    _ = clock.pause(at: 100.4 + sources.2)
                    _ = clock.resume(at: 100.9 + sources.2)
                }
                let source = 100 + sources.2 + Double(index) / 100 + (index >= 40 ? 0.5 : 0)
                let sample = RecorderSampleTimingTests.audio(count: 480, time: time(source))
                // Silent samples are still real media. No video samples are supplied.
                if sources.0 { try await feed(sample, kind: .systemAudio, to: writer) }
                if sources.1 { try await feed(sample, kind: .microphone, to: writer) }
            }
            let finished = await writer.finish(at: time(101.5 + sources.2))
            suite.expect(finished, "silent audio-only recording finalizes")
            suite.expect(writer.videoFrameCount == 0, "audio-only does not encode video")
            guard finished else { continue }

            if sources.2 > 0 {
                let otherProcess = RecorderTakeStore(root: recordings)
                await otherProcess.sweep(now: Date().addingTimeInterval(25 * 3600))
                let whileLeased = await otherProcess.recoverableAudioTakes()
                suite.expect(!whileLeased.contains(take) && otherProcess.owns(take),
                             "another store cannot sweep or offer a recording still owned by a session")
                do {
                    try await otherProcess.discardAudio(take)
                    suite.expect(false, "discard may not race a live recording")
                } catch {
                    suite.expect(otherProcess.owns(take), "busy discard leaves the media intact")
                }
            }
            let destination = root.appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(take.videoURL.pathExtension)
            suite.expect(destination.pathExtension == expectedExtension, "take sets the final audio extension")

            // Simulate a quit immediately after the writer finalized and before
            // any in-process finalization or save bookkeeping could run.
            recordingStore = nil
            let relaunched = RecorderTakeStore(root: recordings)
            let recovered = await relaunched.recoverableAudioTakes()
            suite.expect(recovered.contains(take), "a finalized audio take survives relaunch")

            if sources.2 > 0 {
                try Data("existing".utf8).write(to: destination)
                for _ in 0..<2 {
                    do {
                        try await relaunched.saveAudio(take, to: destination)
                        suite.expect(false, "an existing destination must not be overwritten")
                    } catch {
                        let original = try Data(contentsOf: destination)
                        suite.expect(original == Data("existing".utf8), "failed save preserves the existing destination")
                    }
                }
                await relaunched.sweep(now: Date().addingTimeInterval(25 * 3600))
                let retained = await RecorderTakeStore(root: recordings).recoverableAudioTakes()
                suite.expect(retained.contains(take), "recoverable audio outlives the ordinary orphan threshold")
                try FileManager.default.removeItem(at: destination)
            }

            try await relaunched.saveAudio(take, to: destination)
            let savedRecovery = await relaunched.recoverableAudioTakes()
            suite.expect(!savedRecovery.contains(take) && !FileManager.default.fileExists(atPath: take.folder.path),
                         "successful save clears recovery and removes the private take")
            let file = try FileHandle(forReadingFrom: destination)
            let header = try file.read(upToCount: 12)
            try file.close()
            let actualBrand = header.flatMap { String(bytes: $0.dropFirst(8), encoding: .ascii) }
            suite.expect(actualBrand == (dual ? "qt  " : "M4A "), "saved container brand is independent of the extension")

            let asset = AVURLAsset(url: destination)
            let tracks = try await asset.load(.tracks)
            if dual {
                let named = await RecorderAudioSource.tracks(in: asset)
                suite.expect(Set(named.keys) == [.system, .microphone], "dual-source MOV identifies both tracks")
                for track in tracks {
                    let metadata = try await track.load(.metadata)
                    suite.expect(metadata.contains { $0.identifier == .quickTimeMetadataContentIdentifier },
                                 "source identification uses stored metadata")
                }
            }
            suite.expect(tracks.count == (sources.0 && sources.1 ? 2 : 1)
                && tracks.allSatisfy { $0.mediaType == .audio }, "output has only the selected audio tracks")
            for track in tracks {
                let range = try await track.load(.timeRange)
                suite.expect(abs(range.end.seconds - (1 + sources.2)) < 0.05,
                             "audio duration excludes pause and preserves delayed source timing")
                let reader = try AVAssetReader(asset: asset)
                let output = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                reader.add(output)
                suite.expect(reader.startReading(), "each audio track can be opened independently")
                var count = 0
                while output.copyNextSampleBuffer() != nil { count += 1 }
                suite.expect(count > 0 && reader.status == .completed, "each audio track decodes independently")
            }
            if sources.0 && !sources.1 && sources.2 > 0 {
                try await checkRecoveryCleanup(suite, root: root, recordings: recordings, audio: destination)
            }
            if dual && sources.2 > 0 {
                try await checkUnreadableLegacyAudio(suite, recordings: recordings, audio: destination)
            }
        }
        let invalid = RecorderWriter(url: root.appendingPathComponent("missing/out.m4a"),
            pixelSize: .zero, audioOnly: true, frameRate: 1, capturesSystemAudio: true,
            capturesMicrophone: false, pauseClock: RecorderPauseClock())
        suite.expect(invalid?.start() != true, "an unwritable output cannot start successfully")
        suite.expect(invalid == nil || invalid?.didFail == true,
                     "write failure remains distinct from a source delivering no media")
        suite.expect(RecorderWriter(url: root.appendingPathComponent("none.m4a"), pixelSize: .zero,
            audioOnly: true, frameRate: 1, capturesSystemAudio: false, capturesMicrophone: false,
            pauseClock: RecorderPauseClock()) == nil, "audio-only writer rejects a take without sources")
        for missingMicrophone in [false, true] {
            let url = root.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
            let writer = RecorderWriter(url: url, pixelSize: .zero, audioOnly: true, frameRate: 60,
                capturesSystemAudio: true, capturesMicrophone: missingMicrophone, pauseClock: RecorderPauseClock())!
            suite.expect(writer.start(), "empty-source fixture starts")
            writer.beginSession(at: time(100))
            if missingMicrophone {
                try await feed(RecorderSampleTimingTests.audio(count: 480, time: time(100)), kind: .systemAudio, to: writer)
            }
            suite.expect(!writer.hasRequiredMedia, "a missing selected source remains observable")
            let finished = await writer.finish(at: time(101))
            suite.expect(finished == missingMicrophone,
                         "available partial audio is preserved while a completely empty take fails")
            if finished {
                let asset = AVURLAsset(url: url)
                let tracks = try await asset.loadTracks(withMediaType: .audio)
                let named = await RecorderAudioSource.tracks(in: asset)
                suite.expect(tracks.count == 1 && Set(named.keys) == [.system],
                             "partial audio keeps the available source identity without an empty track")
                let reader = try AVAssetReader(asset: asset)
                let output = AVAssetReaderTrackOutput(track: tracks[0],
                    outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])
                reader.add(output)
                suite.expect(reader.startReading(), "partial audio can be opened")
                var buffers = 0
                while output.copyNextSampleBuffer() != nil { buffers += 1 }
                suite.expect(buffers > 0 && reader.status == .completed, "partial audio decodes")
            }
        }
    }

    private static func checkRecoveryCleanup(_ suite: TestSuite, root: URL,
                                             recordings: URL, audio: URL) async throws {
        let manager = FileManager.default
        let store = RecorderTakeStore(root: recordings)
        let aged = Date().addingTimeInterval(25 * 3600)
        let early = Date()
        guard let finished = store.makeTake(audioContainer: .m4a),
              let incomplete = store.makeTake(audioContainer: .m4a),
              let abandoned = store.makeTake(),
              let unsafe = store.makeTake(audioContainer: .m4a) else {
            suite.expect(false, "allocate recovery cleanup fixtures")
            return
        }
        try manager.copyItem(at: audio, to: finished.videoURL)
        store.finishAudioCapture(finished, written: true)
        store.finishAudioCapture(incomplete, written: false)
        try manager.createSymbolicLink(at: unsafe.videoURL, withDestinationURL: audio)
        store.finishAudioCapture(unsafe, written: false)

        let relaunched = RecorderTakeStore(root: recordings)
        await relaunched.sweep(now: early)
        suite.expect([finished, incomplete, abandoned, unsafe].allSatisfy {
            manager.fileExists(atPath: $0.folder.path)
        }, "normal grace periods remain in effect")
        await relaunched.sweep(now: aged)
        let discovered = await relaunched.recoverableAudioTakes()
        suite.expect(discovered == [finished], "only the recoverable recording is listed")
        suite.expect([incomplete, abandoned, unsafe].allSatisfy {
            !manager.fileExists(atPath: $0.folder.path)
        }, "missing media, abandoned takes and unsafe entries expire")
        suite.expect(manager.fileExists(atPath: audio.path), "cleanup never follows a media symlink")

        let destination = root.appendingPathComponent("discard-race.m4a")
        let descriptor = open(finished.folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
        guard descriptor >= 0 else {
            suite.expect(false, "can open the private take to simulate a concurrent owner")
            return
        }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else {
            close(descriptor)
            suite.expect(false, "can hold a competing take lease")
            return
        }
        do {
            try await relaunched.saveAudio(finished, to: destination)
            suite.expect(false, "a concurrent exclusive owner prevents saving")
        } catch {
            suite.expect(relaunched.owns(finished) && !manager.fileExists(atPath: destination.path),
                         "a blocked save leaves both paths unchanged")
        }
        close(descriptor)

        try await relaunched.discardAudio(finished)
        let remaining = await relaunched.recoverableAudioTakes()
        suite.expect(remaining.isEmpty && !manager.fileExists(atPath: finished.folder.path),
                     "explicit discard clears the recovery record")
        suite.expect(manager.fileExists(atPath: audio.path), "discard cannot remove an independent saved copy")
    }

    private static func checkUnreadableLegacyAudio(_ suite: TestSuite,
                                                    recordings: URL, audio: URL) async throws {
        let manager = FileManager.default
        let store = RecorderTakeStore(root: recordings)
        guard let take = store.makeTake() else {
            suite.expect(false, "allocate legacy audio recovery fixture")
            return
        }
        try manager.copyItem(at: audio, to: take.videoURL)
        try manager.setAttributes([.posixPermissions: 0], ofItemAtPath: take.videoURL.path)
        defer { try? manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: take.videoURL.path) }
        await store.sweep(now: Date().addingTimeInterval(25 * 3600))
        let preserved = manager.fileExists(atPath: take.videoURL.path)
        suite.expect(preserved, "an inaccessible legacy recording survives the orphan sweep")
        guard preserved else { return }
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: take.videoURL.path)
        let recovered = await store.recoverableAudioTakes()
        suite.expect(recovered.contains(take), "legacy MOV is discoverable once access is restored")
        try await store.discardAudio(take)
    }

    private static func checkAudioNormalization(_ suite: TestSuite) {
        var converter: AVAudioConverter?
        let levels: [Int16] = [-24_576, -8_192, 0, 8_192, 24_576]
        for rate: CMTimeScale in [44_100, 48_000] {
            for count in [3, 512] {
                let source = RecorderSampleTimingTests.audio(count: count, rate: rate, time: time(100))
                let values = (0..<(count * 2)).map { levels[$0 % levels.count] }
                precondition(CMBlockBufferReplaceDataBytes(with: values, blockBuffer: CMSampleBufferGetDataBuffer(source)!,
                    offsetIntoDestination: 0, dataLength: values.count * 2) == noErr)
                for channels: AVAudioChannelCount in [1, 2, 4] {
                    for format: AVAudioCommonFormat in [.pcmFormatInt16, .pcmFormatFloat32] {
                        for interleaved in [false, true] {
                            let sample = audioSample(source, interleaved: interleaved, channels: channels, format: format)
                            guard let normalized = RecorderWriter.interleavedAudioSample(sample, converter: &converter) else {
                                suite.expect(false, "valid mono, stereo and multichannel PCM can be normalized")
                                continue
                            }
                            let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(
                                CMSampleBufferGetFormatDescription(normalized)!)!.pointee
                            let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
                                && asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0
                                && asbd.mBitsPerChannel == 32 && asbd.mBytesPerFrame == channels * 4
                            suite.expect(isFloat, "both integer and float PCM reach the encoder as interleaved Float32")
                            suite.expect(asbd.mSampleRate == Double(rate) && asbd.mChannelsPerFrame == channels
                                && CMSampleBufferGetNumSamples(normalized) == count
                                && CMSampleBufferGetDuration(normalized) == CMSampleBufferGetDuration(sample)
                                && CMSampleBufferGetPresentationTimeStamp(normalized) == CMSampleBufferGetPresentationTimeStamp(sample),
                                "normalization preserves channels, sample rate, frame count and timing")
                            guard isFloat else { continue }
                            var decoded = [Float](repeating: 0, count: count * Int(channels))
                            let status = CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(normalized)!, atOffset: 0,
                                dataLength: decoded.count * 4, destination: &decoded)
                            suite.expect(status == noErr && decoded.enumerated().allSatisfy { index, value in
                                let frame = index / Int(channels), channel = index % Int(channels)
                                return abs(value - Float(values[frame * 2 + channel % 2]) / 32_768) < 0.00001
                            }, "normalization preserves signed sample amplitudes and channel order without noise")
                        }
                    }
                }
            }
        }
        for length in [512, 2_048] {
            suite.expect(RecorderWriter.interleavedAudioSample(malformedAudio(byteCount: length), converter: &converter) == nil,
                "Int16 mono buffers with fewer or more bytes than their 512 declared frames are rejected")
        }
    }

    /// Reproduce the issue's 512 Int16 mono frames carrying 2,048 bytes,
    /// plus a truncated packet. Core Media accepts both inconsistent buffers.
    private static func malformedAudio(byteCount: Int) -> CMSampleBuffer {
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 1, interleaved: true)!
        var block: CMBlockBuffer?
        precondition(CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
            memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: 0,
            blockBufferOut: &block) == noErr)
        precondition(CMBlockBufferFillDataBytes(with: 0x30, blockBuffer: block!, offsetIntoDestination: 0,
            dataLength: byteCount) == noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 48_000),
            presentationTimeStamp: time(100), decodeTimeStamp: .invalid)
        var size = 2
        var sample: CMSampleBuffer?
        precondition(CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: block,
            formatDescription: format.formatDescription, sampleCount: 512, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size,
            sampleBufferOut: &sample) == noErr)
        return sample!
    }

    private static func checkPreparation(_ suite: TestSuite) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("recorder-prepare-\(UUID()).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        var returned = false
        var completed = false
        RecorderWriter.prepare(url: url, pixelSize: CGSize(width: 64, height: 64), frameRate: 30,
                               capturesSystemAudio: false, capturesMicrophone: false,
                               pauseClock: RecorderPauseClock()) { writer in
            suite.expect(returned && Thread.isMainThread && writer != nil,
                         "writer preparation returns asynchronously to the main thread with a usable encoder")
            writer?.cancel()
            completed = true
        }
        returned = true
        let deadline = Date(timeIntervalSinceNow: 30)
        while !completed, Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        suite.expect(completed, "writer preparation finishes within its fixture deadline")
    }

    private static func checkClock(_ suite: TestSuite) {
        let clock = RecorderPauseClock()
        suite.expect(clock.eventTime(100) == nil && clock.sampleTime(start: 100, duration: 0.01) == nil
            && clock.elapsed(at: 100) == 0 && !clock.pause(at: 100),
               "a session that has not begun admits no capture events or pauses")
        suite.expect(!clock.begin(at: .nan) && !clock.begin(at: .infinity) && clock.begin(at: 100),
               "the shared origin requires a finite timestamp")
        suite.expect(!clock.begin(at: 100.3) && abs(clock.elapsed(at: 100.3) - 0.3) < 0.0001,
               "starting a later source cannot reset the recording origin or elapsed display")
        suite.expect(clock.eventTime(99.9) == nil && clock.sampleTime(start: 99.9, duration: 0.01) == nil,
               "events and samples preceding the recording are rejected")
        suite.expect(clock.pause(at: 110) && clock.elapsed(at: 115) == 10 && clock.eventTime(115) == nil,
               "pausing freezes the shared elapsed display and discards events")
        suite.expect(clock.resume(at: 120) && clock.sampleTime(start: 121, duration: 0.01) == 11
            && clock.eventTime(121) == 11 && clock.elapsed(at: 121) == 11,
               "samples, events and elapsed display remove the same pause")
    }

    private static func check(_ suite: TestSuite,
                              delayedVideo: Bool = false, capturesAudio: Bool = true,
                              changingMicrophone: Bool = false,
                              microphoneChannels: AVAudioChannelCount = 2,
                              microphoneFormat: AVAudioCommonFormat = .pcmFormatFloat32,
                              malformedMicrophone: Bool = false,
                              changingSystemAudio: Bool = false) async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("recorder-sync-\(UUID()).mov")
        defer { try? FileManager.default.removeItem(at: url) }
        let pause = RecorderPauseClock()
        let origin = CMTime(value: 100, timescale: 1)
        let microphoneClock = RecorderSampleTimingTests.offsetClock()
        let writer = RecorderWriter(url: url, pixelSize: CGSize(width: 64, height: 64), frameRate: 30,
            capturesSystemAudio: capturesAudio, capturesMicrophone: capturesAudio, pauseClock: pause)!
        precondition(writer.start())
        writer.beginSession(at: origin)
        if malformedMicrophone {
            suite.expect(writer.append(malformedAudio(byteCount: 2_048), kind: .microphone) == .dropped,
                         "inconsistent microphone PCM is dropped before it can corrupt the AAC track")
        }
        var pointer = RecorderPointerTrack()
        var typing = RecorderTypingTrack()

        // The microphone callback arrives first but its capture starts later.
        // Video and system audio must retain their earlier timestamps.
        let firstAudio = RecorderSampleTimingTests.audio(count: 480, time: origin + time(0.1))
        let firstMicrophone = changingMicrophone
            ? audioSample(firstAudio, interleaved: false, channels: microphoneChannels, format: microphoneFormat)
            : firstAudio
        try await feed(firstMicrophone, kind: .microphone, to: writer, required: capturesAudio)
        for index in 0..<100 {
            if index == 50 {
                pause.pause(at: 100.5)
                suite.expect(pause.eventTime(100.75) == nil && pause.elapsed(at: 100.75) == 0.5,
                       "events during a pause do not reach either metadata track")
                pause.resume(at: 101)
            }
            let source = origin + time(Double(index) / 100 + (index >= 50 ? 0.5 : 0))
            if [delayedVideo ? 20 : 0, 40, 80].contains(index) {
                try await feed(video(at: source), kind: .video, to: writer)
            }
            let audio = RecorderSampleTimingTests.audio(count: 480, time: source)
            if index == 40 || index == 80 {
                let block = CMSampleBufferGetDataBuffer(audio)!
                precondition(CMBlockBufferFillDataBytes(with: 0x30, blockBuffer: block,
                    offsetIntoDestination: 0, dataLength: 480 * 4) == noErr)
                // The event sources first contribute after video startup. Their
                // later start must not shift these markers ahead of the pixels.
                if let eventTime = pause.eventTime(source.seconds) {
                    pointer.samples.append(.init(time: eventTime, point: CGPoint(x: 0.5, y: 0.5)))
                    pointer.clicks.append(.init(time: eventTime, isDown: true))
                    typing.times.append(eventTime)
                }
            }
            let systemAudio = changingSystemAudio
                ? audioSample(audio, interleaved: index < 50, channels: 2)
                : audio
            try await feed(systemAudio, kind: .systemAudio, to: writer, required: capturesAudio)
            if index > 10 {
                let captured = changingMicrophone
                    ? audioSample(audio, interleaved: index >= 50, channels: microphoneChannels, format: microphoneFormat)
                    : audio
                // Exercise the additional clock-conversion pass the microphone uses.
                let microphone = RecorderSampleTiming.retimed(captured, to: source + time(400))!
                let converted = RecorderSampleTiming.converted(microphone,
                    from: microphoneClock, to: CMClockGetHostTimeClock())!
                try await feed(converted, kind: .microphone, to: writer, required: capturesAudio)
            }
        }
        let finished = await writer.finish(at: origin + time(1.5))
        suite.expect(finished, changingMicrophone || changingSystemAudio
            ? "the multitrack MOV survives an audio buffer-layout change across a pause"
            : "the raw multitrack MOV finishes")
        suite.expect(writer.videoFrameCount == 3, "all three captured video frames are retained")
        guard finished else { return }
        // Use the same stored formats read by the editor, including their
        // timestamp precision, alongside the MOV's decoded timestamps below.
        let savedPointer = RecorderPointerTrack.decoded(pointer.encoded())
        let savedTyping = RecorderTypingTrack.decoded(typing.encoded())
        let eventTimes = savedPointer.samples.map(\.time) + savedPointer.clicks.map(\.time) + savedTyping.times
        suite.expect(eventTimes.count == 6, "both metadata tracks retain markers before and after pause/resume")
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.load(.tracks)
        suite.expect(tracks.count == (capturesAudio ? 3 : 1), "the raw MOV contains exactly the enabled tracks")
        for track in tracks {
            let type = track.mediaType
            let range = try await track.load(.timeRange)
            suite.expect(abs(range.end.seconds - 1) < 0.05, "\(type.rawValue) ends on the shared timeline after the pause")
            suite.expect(abs(range.end.seconds - pause.elapsed(at: 101.5)) < 0.05,
                   "the elapsed display ends with every recorded track")
            if type == .video {
                let segments = try await track.load(.segments)
                suite.expect(!segments.contains { $0.isEmpty && $0.timeMapping.target.start.seconds < 0.001 },
                       "video has no empty opening edit when the first capture is delayed")
                suite.expect(abs(range.start.seconds) < 0.001, "video begins at the explicit recording origin")
                let reader = try AVAssetReader(asset: asset)
                let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                ])
                reader.add(output)
                precondition(reader.startReading())
                var timestamps: [Double] = []
                while let sample = output.copyNextSampleBuffer() {
                    timestamps.append(CMSampleBufferGetPresentationTimeStamp(sample).seconds)
                }
                suite.expect(timestamps.first.map { abs($0) < 0.001 } ?? false,
                       "the first decoded image starts at zero, including delayed capture with sound off")
                suite.expect(reader.status == .completed, "the saved video decodes fully")
                suite.expect([0.4, 0.8].allSatisfy { expected in timestamps.contains { abs($0 - expected) < 0.001 } },
                       "the raw MOV preserves video marker timestamps across pause/resume")
                suite.expect(eventTimes.allSatisfy { event in timestamps.contains { abs($0 - event) < 0.001 } },
                       "stored pointer, click and typing markers align with decoded video after delayed startup and pauses")
                continue
            }
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true, AVLinearPCMIsNonInterleaved: false,
            ])
            reader.add(output)
            precondition(reader.startReading())
            var markers: [Double] = []
            var quietPeak: Float = 0
            while let sample = output.copyNextSampleBuffer() {
                let block = CMSampleBufferGetDataBuffer(sample)!
                let frames = CMSampleBufferGetNumSamples(sample)
                var values = [Float](repeating: 0, count: frames * 2)
                precondition(CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: values.count * 4,
                    destination: &values) == noErr)
                let start = CMSampleBufferGetPresentationTimeStamp(sample).seconds
                for frame in 0..<frames {
                    let position = start + Double(frame) / 48_000
                    if (0.15..<0.35).contains(position) || (0.55..<0.75).contains(position) {
                        quietPeak = max(quietPeak, abs(values[frame * 2]), abs(values[frame * 2 + 1]))
                    }
                }
                for frame in 0..<frames where abs(values[frame * 2]) > 0.1 {
                    let marker = start + Double(frame) / 48_000
                    if markers.last.map({ marker - $0 > 0.1 }) ?? true { markers.append(marker) }
                }
            }
            suite.expect(reader.status == .completed, "the saved audio decodes fully")
            suite.expect(quietPeak < 0.001, "silent sections remain quiet after AAC encoding and decoding")
            suite.expect(markers.count == 2 && abs(markers[0] - 0.4) < 0.025 && abs(markers[1] - 0.8) < 0.025,
                   "audio markers align with video before and after the pause")
            suite.expect(eventTimes.allSatisfy { event in markers.contains { abs($0 - event) < 0.025 } },
                   "stored pointer, click and typing markers align with decoded audio")
        }
    }

    private static func time(_ seconds: Double) -> CMTime {
        CMTime(seconds: seconds, preferredTimescale: 48_000)
    }

    private static func feed(_ sample: CMSampleBuffer,
                             kind: RecorderCaptureEngine.Kind,
                             to writer: RecorderWriter,
                             required: Bool = true) async throws {
        let deadline = ProcessInfo.processInfo.systemUptime + 2
        var attempts = 0
        while attempts < 2_000 && ProcessInfo.processInfo.systemUptime < deadline {
            switch writer.append(sample, kind: kind) {
            case .appended:
                return
            case .dropped:
                if required { throw FixtureError.dropped(kind) }
                return
            case .notReady:
                attempts += 1
                try await Task.sleep(nanoseconds: 1_000_000)
            }
        }
        throw FixtureError.timedOut(kind)
    }

    private enum FixtureError: Error, CustomStringConvertible {
        case dropped(RecorderCaptureEngine.Kind)
        case timedOut(RecorderCaptureEngine.Kind)

        var description: String {
            switch self {
            case .dropped(let kind): "writer dropped required \(kind) fixture sample"
            case .timedOut(let kind): "writer stayed backpressured for required \(kind) fixture sample"
            }
        }
    }

    /// Emulate a device switching between planar and interleaved PCM. The
    /// production writer must keep both representations in the same movie.
    private static func audioSample(_ sample: CMSampleBuffer,
                                    interleaved: Bool,
                                    channels: AVAudioChannelCount,
                                    format: AVAudioCommonFormat = .pcmFormatFloat32) -> CMSampleBuffer {
        let count = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        var source = [Int16](repeating: 0, count: Int(count) * 2)
        precondition(CMBlockBufferCopyDataBytes(CMSampleBufferGetDataBuffer(sample)!, atOffset: 0,
            dataLength: source.count * 2, destination: &source) == noErr)
        let rate = CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample)!)!.pointee.mSampleRate
        let deviceFormat = AVAudioFormat(commonFormat: format, sampleRate: rate,
            interleaved: interleaved, channelLayout: AVAudioChannelLayout(
                layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels)!)
        let device = AVAudioPCMBuffer(pcmFormat: deviceFormat, frameCapacity: count)!
        device.frameLength = count
        for frame in 0..<Int(count) {
            for channel in 0..<Int(channels) {
                let buffer = interleaved ? 0 : channel
                let index = interleaved ? frame * Int(channels) + channel : frame
                let value = source[frame * 2 + channel % 2]
                if format == .pcmFormatInt16 {
                    device.int16ChannelData![buffer][index] = value
                } else {
                    device.floatChannelData![buffer][index] = Float(value) / 32_768
                }
            }
        }
        // A multichannel device need not provide speaker labels.
        var description: CMAudioFormatDescription?
        precondition(CMAudioFormatDescriptionCreate(allocator: kCFAllocatorDefault,
            asbd: deviceFormat.streamDescription, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &description) == noErr)
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: CMTimeScale(rate)),
            presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sample), decodeTimeStamp: .invalid)
        var result: CMSampleBuffer?
        precondition(CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: description,
            sampleCount: Int(device.frameLength), sampleTimingEntryCount: 1, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &result) == noErr)
        precondition(CMSampleBufferSetDataBufferFromAudioBufferList(result!,
            blockBufferAllocator: kCFAllocatorDefault, blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: 0, bufferList: device.audioBufferList) == noErr)
        precondition(CMSampleBufferSetDataReady(result!) == noErr)
        return result!
    }

    private static func video(at time: CMTime) -> CMSampleBuffer {
        var pixels: CVPixelBuffer?
        precondition(CVPixelBufferCreate(kCFAllocatorDefault, 64, 64, kCVPixelFormatType_32BGRA,
            nil, &pixels) == kCVReturnSuccess)
        CVPixelBufferLockBaseAddress(pixels!, [])
        memset(CVPixelBufferGetBaseAddress(pixels!), 0, CVPixelBufferGetDataSize(pixels!))
        CVPixelBufferUnlockBaseAddress(pixels!, [])
        var format: CMVideoFormatDescription?
        precondition(CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault,
            imageBuffer: pixels!, formatDescriptionOut: &format) == noErr)
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        precondition(CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixels!,
            formatDescription: format!, sampleTiming: &timing, sampleBufferOut: &sample) == noErr)
        return sample!
    }
}
