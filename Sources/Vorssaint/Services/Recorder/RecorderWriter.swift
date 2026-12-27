// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import AppKit
import CoreMedia
import os.log
import VideoToolbox

/// Writes the master file a recording produces: the pixels exactly as they
/// were on screen, plus one track per sound source. Nothing is composited
/// here and nothing is paced here, so a screen that sits still costs almost
/// nothing and every decision about how the recording finally looks stays
/// open until the editor makes it.
///
/// Everything except `start()` and `finish()` runs on the session's serial
/// writer queue. `finish()` is only called once every source has been stopped
/// and awaited, so no buffer can still be in flight.
final class RecorderWriter {

    private static let preparationQueue = DispatchQueue(label: "com.vorssaint.recorder.prepare",
                                                         qos: .userInitiated)
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint",
                                    category: "recorder")

    /// Encoder discovery can wait for VideoToolbox. Keep it off the UI thread
    /// and return a fully prepared writer before any capture starts.
    static func prepare(url: URL,
                        pixelSize: CGSize,
                        audioOnly: Bool = false,
                        frameRate: Int,
                        capturesSystemAudio: Bool,
                        capturesMicrophone: Bool,
                        pauseClock: RecorderPauseClock,
                        completion: @escaping (RecorderWriter?) -> Void) {
        preparationQueue.async {
            let writer = RecorderWriter(url: url, pixelSize: pixelSize, audioOnly: audioOnly, frameRate: frameRate,
                                        capturesSystemAudio: capturesSystemAudio,
                                        capturesMicrophone: capturesMicrophone, pauseClock: pauseClock)
            if audioOnly {
                onMainRunLoop { completion(writer) }
            } else {
                DispatchQueue.main.async { completion(writer) }
            }
        }
    }

    /// Audio preparation and finalization must still reach the main thread
    /// while AppKit is waiting for a deferred termination reply.
    static func onMainRunLoop(_ work: @escaping () -> Void) {
        RunLoop.main.perform(inModes: [.default, .modalPanel]) { work() }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    enum AppendOutcome {
        case appended
        case notReady
        case dropped
    }

    private let writer: AVAssetWriter
    private let videoInput: AVAssetWriterInput?
    private let systemAudioInput: AVAssetWriterInput?
    private let microphoneInput: AVAssetWriterInput?
    private let pauseClock: RecorderPauseClock
    private var systemAudioConverter: AVAudioConverter?
    private var microphoneConverter: AVAudioConverter?
    private let writesM4A: Bool
    private var m4aAudioEnd: CMTime = .zero

    private var lastVideoSample: CMSampleBuffer?
    private var lastVideoTime: CMTime = .zero
    private var started = false
    private var failed = false
    private var reportedFailure = false
    private var loggedInvalidAudio = false

    /// Frames actually written, so a recording that produced nothing can be
    /// reported as a failure instead of leaving an unplayable file behind.
    private(set) var videoFrameCount = 0

    private(set) var systemAudioBufferCount = 0
    private(set) var microphoneBufferCount = 0

    var didFail: Bool { failed || loggedInvalidAudio || writer.status == .failed }

    /// Called once, on the writer queue, when the file stops accepting media.
    /// Nothing captured after that reaches the disk. Set before `start()`.
    var onFailure: ((RecorderFailure) -> Void)?

    var failure: RecorderFailure? {
        guard failed || writer.status == .failed else { return nil }
        return Self.isOutOfSpace(writer.error) ? .diskFull : .writerFailed
    }

    /// AVFoundation names a full disk itself or wraps the system's own error.
    static func isOutOfSpace(_ error: Error?) -> Bool {
        var next = error as NSError?
        while let error = next {
            if error.domain == AVFoundationErrorDomain, error.code == AVError.Code.diskFull.rawValue { return true }
            if error.domain == NSPOSIXErrorDomain, error.code == Int(ENOSPC) { return true }
            if error.domain == NSOSStatusErrorDomain, error.code == Int(ENOSPC) || error.code == Int(dskFulErr) {
                return true
            }
            next = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    var hasRequiredMedia: Bool {
        if videoInput != nil { return videoFrameCount > 0 }
        return (systemAudioInput == nil || systemAudioBufferCount > 0)
            && (microphoneInput == nil || microphoneBufferCount > 0)
            && (systemAudioInput != nil || microphoneInput != nil)
    }

    var hasAnyMedia: Bool {
        if videoInput != nil { return videoFrameCount > 0 }
        return systemAudioBufferCount > 0 || microphoneBufferCount > 0
    }

    var url: URL { writer.outputURL }

    init?(url: URL,
          pixelSize: CGSize,
          audioOnly: Bool = false,
          frameRate: Int,
          capturesSystemAudio: Bool,
          capturesMicrophone: Bool,
          pauseClock: RecorderPauseClock) {
        guard !audioOnly || capturesSystemAudio || capturesMicrophone else { return nil }
        let container = RecorderTakeStore.AudioContainer(systemAudio: capturesSystemAudio,
                                                         microphone: capturesMicrophone)
        let writesM4A = audioOnly && container == .m4a
        guard let writer = try? AVAssetWriter(outputURL: url,
                                              fileType: writesM4A ? .m4a : .mov) else { return nil }
        // Fragmented MOV preserves recoverable media if the app is interrupted.
        // Plain M4A uses its standard AAC container metadata and finalization.
        if !writesM4A {
            writer.movieFragmentInterval = CMTime(seconds: 10, preferredTimescale: 600)
        }

        var videoInput: AVAssetWriterInput?
        if !audioOnly {
            let width = Int(pixelSize.width)
            let height = Int(pixelSize.height)
            let settings = Self.videoSettings(width: width,
                                              height: height,
                                              frameRate: frameRate,
                                              codec: .hevc)
            let resolved = writer.canApply(outputSettings: settings, forMediaType: .video)
                && Self.hevcEncodes(width: width, height: height)
                ? settings
                : Self.videoSettings(width: width,
                                     height: height,
                                     frameRate: frameRate,
                                     codec: .h264)
            guard writer.canApply(outputSettings: resolved, forMediaType: .video) else { return nil }

            let input = AVAssetWriterInput(mediaType: .video, outputSettings: resolved)
            videoInput = input
            input.expectsMediaDataInRealTime = true
            input.metadata = RecorderCaptureRate.trackMetadata(frameRate: frameRate)
            guard writer.canAdd(input) else { return nil }
            writer.add(input)
        }

        var systemAudioInput: AVAssetWriterInput?
        if capturesSystemAudio {
            let input = AVAssetWriterInput(mediaType: .audio,
                                           outputSettings: Self.audioSettings)
            input.expectsMediaDataInRealTime = true
            if !writesM4A { input.metadata = RecorderAudioSource.system.trackMetadata }
            if writer.canAdd(input) {
                writer.add(input)
                systemAudioInput = input
            }
        }

        var microphoneInput: AVAssetWriterInput?
        if capturesMicrophone {
            let input = AVAssetWriterInput(mediaType: .audio,
                                           outputSettings: Self.audioSettings)
            input.expectsMediaDataInRealTime = true
            if !writesM4A { input.metadata = RecorderAudioSource.microphone.trackMetadata }
            if writer.canAdd(input) {
                writer.add(input)
                microphoneInput = input
            }
        }

        if audioOnly {
            guard !capturesSystemAudio || systemAudioInput != nil,
                  !capturesMicrophone || microphoneInput != nil else { return nil }
        }
        self.writer = writer
        self.writesM4A = writesM4A
        self.videoInput = videoInput
        self.systemAudioInput = systemAudioInput
        self.microphoneInput = microphoneInput
        self.pauseClock = pauseClock
    }

    // MARK: - Settings

    /// `canApply` accepts HEVC for sizes the machine's encoder then rejects on
    /// the first frame (-12902 on some Intel Macs for small frames), which
    /// fails the whole file. Encoding one blank frame is the only reliable test.
    /// `properties` are set on the encoder first, and one it does not take is
    /// a refusal too, so a writer is never handed a setting its encoder lacks.
    static func hevcEncodes(width: Int, height: Int, properties: [CFString: Any] = [:]) -> Bool {
        var session: VTCompressionSession?
        guard VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                         codecType: kCMVideoCodecType_HEVC, encoderSpecification: nil,
                                         imageBufferAttributes: nil, compressedDataAllocator: nil,
                                         outputCallback: nil, refcon: nil,
                                         compressionSessionOut: &session) == noErr,
              let session else { return false }
        defer { VTCompressionSessionInvalidate(session) }
        for (key, value) in properties {
            guard VTSessionSetProperty(session, key: key, value: value as CFTypeRef) == noErr
            else { return false }
        }
        var frame: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &frame) == noErr,
              let frame else { return false }
        let produced = Locked(false)
        var flags = VTEncodeInfoFlags()
        guard VTCompressionSessionEncodeFrame(session, imageBuffer: frame, presentationTimeStamp: .zero,
                                              duration: .invalid, frameProperties: nil,
                                              infoFlagsOut: &flags, outputHandler: { status, _, sample in
            produced.set(status == noErr && sample != nil)
        }) == noErr else { return false }
        guard VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) == noErr
        else { return false }
        return produced.value
    }

    private final class Locked: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: Bool
        init(_ value: Bool) { stored = value }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return stored }
        func set(_ value: Bool) { lock.lock(); stored = value; lock.unlock() }
    }

    private static func videoSettings(width: Int,
                                      height: Int,
                                      frameRate: Int,
                                      codec: AVVideoCodecType) -> [String: Any] {
        let bitRate = RecorderSupport.averageBitRate(width: width,
                                                     height: height,
                                                     fps: frameRate,
                                                     quality: RecorderSupport.takeQuality)
        var compression: [String: Any] = [
            AVVideoAverageBitRateKey: bitRate,
            AVVideoExpectedSourceFrameRateKey: frameRate,
            AVVideoMaxKeyFrameIntervalDurationKey: RecorderSupport.takeQuality.keyframeSeconds,
            // No reordering: screen content gains little from it and the
            // editor scrubs a file without B-frames far more smoothly.
            AVVideoAllowFrameReorderingKey: false,
        ]
        if codec == .h264 {
            compression[AVVideoProfileLevelKey] = AVVideoProfileLevelH264HighAutoLevel
        }
        return [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: compression,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ]
    }

    private static let audioSettings: [String: Any] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: 48_000,
        AVNumberOfChannelsKey: 2,
        AVEncoderBitRateKey: 160_000,
    ]

    // MARK: - Writing

    func start() -> Bool {
        guard writer.startWriting() else { return false }
        return true
    }

    func beginSession(at time: CMTime) {
        guard !started, time.isNumeric, pauseClock.begin(at: time.seconds) else { return }
        writer.startSession(atSourceTime: .zero)
        started = true
    }

    @discardableResult
    func append(_ sampleBuffer: CMSampleBuffer,
                kind: RecorderCaptureEngine.Kind) -> AppendOutcome {
        let outcome = write(sampleBuffer, kind: kind)
        reportFailure()
        return outcome
    }

    /// The file can also fail between two samples, and a still, silent screen
    /// brings no next one, so the session asks once a second as well.
    func reportFailure() {
        guard !reportedFailure, let failure else { return }
        reportedFailure = true
        Self.log.error("Recording file failed: \(String(describing: self.writer.error), privacy: .public)")
        onFailure?(failure)
    }

    private func write(_ sampleBuffer: CMSampleBuffer,
                       kind: RecorderCaptureEngine.Kind) -> AppendOutcome {
        guard !failed else { return .dropped }
        let presentation = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard presentation.isValid else { return .dropped }

        guard started else { return .dropped }
        let duration = CMSampleBufferGetDuration(sampleBuffer)
        let seconds = duration.isValid && !duration.isIndefinite ? max(0, duration.seconds) : 0
        guard let mapped = pauseClock.sampleTime(start: presentation.seconds,
                                                 duration: seconds) else { return .dropped }
        let shifted = CMTime(seconds: mapped, preferredTimescale: 600_000_000)

        switch kind {
        case .video:
            // Hold the first captured image over startup latency. Keep the
            // shared origin and every later timestamp so audio stays aligned.
            let videoTime: CMTime = videoFrameCount == 0 ? .zero : shifted
            guard let videoInput else { return .dropped }
            guard videoInput.isReadyForMoreMediaData else { return .notReady }
            guard let retimed = RecorderSampleTiming.retimed(sampleBuffer, to: videoTime)
            else { return .dropped }
            if videoInput.append(retimed) {
                videoFrameCount += 1
                lastVideoSample = sampleBuffer
                lastVideoTime = videoTime
                return .appended
            } else {
                failed = true
                return .dropped
            }
        case .systemAudio:
            guard let systemAudioInput else { return .dropped }
            guard systemAudioInput.isReadyForMoreMediaData else { return .notReady }
            guard
                  let interleaved = Self.interleavedAudioSample(sampleBuffer, converter: &systemAudioConverter),
                  let retimed = audioSample(interleaved, at: shifted)
            else {
                reportInvalidAudio(kind)
                return .dropped
            }
            guard systemAudioInput.append(retimed) else {
                failed = true
                return .dropped
            }
            if writesM4A { m4aAudioEnd = shifted + CMSampleBufferGetDuration(interleaved) }
            systemAudioBufferCount += 1
            return .appended
        case .microphone:
            guard let microphoneInput else { return .dropped }
            guard microphoneInput.isReadyForMoreMediaData else { return .notReady }
            guard
                  let interleaved = Self.interleavedAudioSample(sampleBuffer, converter: &microphoneConverter),
                  let retimed = audioSample(interleaved, at: shifted)
            else {
                reportInvalidAudio(kind)
                return .dropped
            }
            guard microphoneInput.append(retimed) else {
                failed = true
                return .dropped
            }
            if writesM4A { m4aAudioEnd = shifted + CMSampleBufferGetDuration(interleaved) }
            microphoneBufferCount += 1
            return .appended
        }
    }

    /// AVFoundation's M4A writer joins AAC samples across timestamp gaps.
    /// Supply the missing frames explicitly. The pause clock has already
    /// removed paused time before this method runs.
    private func audioSample(_ sample: CMSampleBuffer, at time: CMTime) -> CMSampleBuffer? {
        guard writesM4A, time > m4aAudioEnd else {
            return RecorderSampleTiming.retimed(sample, to: time)
        }
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee,
              let sampleRate = CMTimeScale(exactly: asbd.mSampleRate), sampleRate > 0 else { return nil }
        let gap = CMTimeConvertScale(time - m4aAudioEnd, timescale: sampleRate, method: .roundTowardZero)
        guard gap.value > 0 else { return RecorderSampleTiming.retimed(sample, to: time) }
        guard let source = CMSampleBufferGetDataBuffer(sample), let frames = Int(exactly: gap.value)
        else { return nil }
        let bytesPerFrame = Int(asbd.mBytesPerFrame)
        let sampleCount = CMSampleBufferGetNumSamples(sample)
        let (sourceBytes, sourceOverflow) = sampleCount.multipliedReportingOverflow(by: bytesPerFrame)
        let (frameCount, countOverflow) = frames.addingReportingOverflow(sampleCount)
        guard !sourceOverflow, !countOverflow, sourceBytes == CMBlockBufferGetDataLength(source)
        else { return nil }

        // Reuse a one-second zero block across the prefix so a late source
        // does not require a separate allocation for every silent frame.
        let (silenceBytes, silenceOverflow) = min(frames, Int(sampleRate)).multipliedReportingOverflow(by: bytesPerFrame)
        guard !silenceOverflow, silenceBytes > 0 else { return nil }
        var silence: CMBlockBuffer?
        var joined: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(allocator: kCFAllocatorDefault,
            memoryBlock: nil, blockLength: silenceBytes, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: silenceBytes, flags: 0,
            blockBufferOut: &silence) == noErr, let silence,
            CMBlockBufferFillDataBytes(with: 0, blockBuffer: silence,
                offsetIntoDestination: 0, dataLength: silenceBytes) == noErr,
            CMBlockBufferCreateEmpty(allocator: kCFAllocatorDefault, capacity: 0,
                flags: 0, blockBufferOut: &joined) == noErr, let joined else { return nil }

        var remaining = frames
        while remaining > 0 {
            let count = min(remaining, Int(sampleRate))
            guard CMBlockBufferAppendBufferReference(joined, targetBBuf: silence,
                offsetToData: 0, dataLength: count * bytesPerFrame, flags: 0) == noErr else { return nil }
            remaining -= count
        }
        guard CMBlockBufferAppendBufferReference(joined, targetBBuf: source,
            offsetToData: 0, dataLength: sourceBytes, flags: 0) == noErr else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: sampleRate),
            presentationTimeStamp: time - gap, decodeTimeStamp: .invalid)
        var frameSize = bytesPerFrame
        var result: CMSampleBuffer?
        guard CMSampleBufferCreateReady(allocator: kCFAllocatorDefault, dataBuffer: joined,
            formatDescription: format, sampleCount: frameCount, sampleTimingEntryCount: 1,
            sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &frameSize,
            sampleBufferOut: &result) == noErr else { return nil }
        return result
    }

    private func reportInvalidAudio(_ kind: RecorderCaptureEngine.Kind) {
        guard !loggedInvalidAudio else { return }
        loggedInvalidAudio = true
        Self.log.error("Dropping invalid or unsupported recorder audio from \(String(describing: kind), privacy: .public)")
    }

    /// Give the encoder consistent Float32 PCM, including integer and mono
    /// inputs. Preserve the device's timing, sample rate and channel layout.
    static func interleavedAudioSample(_ sample: CMSampleBuffer,
                                       converter: inout AVAudioConverter?) -> CMSampleBuffer? {
        let sampleCount = CMSampleBufferGetNumSamples(sample)
        guard CMSampleBufferDataIsReady(sample),
              let description = CMSampleBufferGetFormatDescription(sample),
              var asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
              asbd.mFormatID == kAudioFormatLinearPCM,
              asbd.mSampleRate.isFinite, asbd.mSampleRate > 0,
              asbd.mChannelsPerFrame > 0, asbd.mBytesPerFrame > 0,
              let count = AVAudioFrameCount(exactly: sampleCount), count > 0,
              let frameCount = Int32(exactly: sampleCount) else { return nil }
        let (byteCount, overflow) = count.multipliedReportingOverflow(by: asbd.mBytesPerFrame)
        guard !overflow else { return nil }
        let planar = asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        // A CMBlockBuffer may include alignment padding between channels.
        // Check the actual audio buffers, not the allocation's total length.
        let valid = try? sample.withAudioBufferList(blockBufferMemoryAllocator: nil, flags: []) { list, _ in
            list.count == (planar ? Int(asbd.mChannelsPerFrame) : 1)
                && list.allSatisfy {
                    $0.mNumberChannels == (planar ? 1 : asbd.mChannelsPerFrame)
                        && $0.mData != nil && $0.mDataByteSize == byteCount
                }
        }
        guard valid == true else { return nil }
        // Some devices omit speaker labels for their discrete input channels.
        // AVAudioFormat requires a layout above stereo; preserve their order.
        let sourceLayout = CMAudioFormatDescriptionGetChannelLayout(description, sizeOut: nil)
            .map { AVAudioChannelLayout(layout: $0) }
            ?? AVAudioChannelLayout(layoutTag: asbd.mChannelsPerFrame == 1
                ? kAudioChannelLayoutTag_Mono
                : asbd.mChannelsPerFrame == 2 ? kAudioChannelLayoutTag_Stereo
                    : kAudioChannelLayoutTag_DiscreteInOrder | asbd.mChannelsPerFrame)
        guard let sourceLayout,
              let sourceFormat = AVAudioFormat(streamDescription: &asbd, channelLayout: sourceLayout)
        else { return nil }
        if sourceFormat.commonFormat == .pcmFormatFloat32, !planar { return sample }
        if converter?.inputFormat != sourceFormat {
            let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                sampleRate: asbd.mSampleRate, interleaved: true, channelLayout: sourceLayout)
            converter = AVAudioConverter(from: sourceFormat, to: outputFormat)
        }
        guard let converter,
              let input = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: count),
              let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: count)
        else { return nil }
        input.frameLength = count
        guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: frameCount,
            into: input.mutableAudioBufferList) == noErr else { return nil }
        do { try converter.convert(to: output, from: input) }
        catch { return nil }
        guard output.frameLength == count else { return nil }

        var timingCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: 0,
            arrayToFill: nil, entriesNeededOut: &timingCount) == noErr, timingCount > 0 else { return nil }
        var timing = Array(repeating: CMSampleTimingInfo(), count: timingCount)
        guard CMSampleBufferGetSampleTimingInfoArray(sample, entryCount: timingCount,
            arrayToFill: &timing, entriesNeededOut: nil) == noErr else { return nil }
        var result: CMSampleBuffer?
        guard CMSampleBufferCreate(allocator: kCFAllocatorDefault, dataBuffer: nil, dataReady: false,
            makeDataReadyCallback: nil, refcon: nil, formatDescription: output.format.formatDescription,
            sampleCount: Int(output.frameLength), sampleTimingEntryCount: timingCount, sampleTimingArray: &timing,
            sampleSizeEntryCount: 0, sampleSizeArray: nil, sampleBufferOut: &result) == noErr,
            let result,
            CMSampleBufferSetDataBufferFromAudioBufferList(result, blockBufferAllocator: kCFAllocatorDefault,
                blockBufferMemoryAllocator: kCFAllocatorDefault, flags: 0, bufferList: output.audioBufferList) == noErr,
            CMSampleBufferSetDataReady(result) == noErr else { return nil }
        return result
    }

    /// Closes the file. The last frame is written once more at the moment the
    /// person pressed stop, otherwise a recording that ended on a still screen
    /// would be as short as its last change instead of as long as it felt.
    func finish(at wallClockEnd: CMTime,
                appendFinalFrameIfReady: (AVAssetWriterInput, CMSampleBuffer) -> AppendOutcome = {
                    guard $0.isReadyForMoreMediaData else { return .notReady }
                    return $0.append($1) ? .appended : .dropped
                }) async -> Bool {
        guard writer.status == .writing else { return false }
        guard started, hasAnyMedia else {
            writer.cancelWriting()
            return false
        }
        guard !failed else {
            // A refused sample can precede the writer's own failure. Cancelling
            // here would delete what was recorded before it.
            for input in [videoInput, systemAudioInput, microphoneInput] { input?.markAsFinished() }
            await writer.finishWriting()
            return false
        }
        // All sources have drained. Let the writer interleave the remaining
        // video without waiting for more audio.
        systemAudioInput?.markAsFinished()
        microphoneInput?.markAsFinished()
        if let lastVideoSample, let videoInput {
            self.lastVideoSample = nil
            let end = CMTime(
                seconds: pauseClock.elapsed(at: wallClockEnd.seconds),
                preferredTimescale: 600_000_000)
            if end > lastVideoTime, let tail = RecorderSampleTiming.retimed(lastVideoSample, to: end) {
                // The encoder can still be processing the last burst. Give it
                // time to accept the closing frame, but keep the recorded media
                // even if the wait expires or the task is cancelled.
                let deadline = ContinuousClock.now + .milliseconds(250)
                while writer.status == .writing, ContinuousClock.now < deadline {
                    // Only backpressure is retryable. An append failure
                    // can precede a change in the writer's status.
                    if appendFinalFrameIfReady(videoInput, tail) != .notReady { break }
                    do { try await Task.sleep(for: .milliseconds(5)) }
                    catch { break }
                }
            }
            guard writer.status == .writing else { return false }
            writer.endSession(atSourceTime: end)
        }
        videoInput?.markAsFinished()
        guard writer.status == .writing else { return false }
        await writer.finishWriting()
        return writer.status == .completed
    }

    func cancel() {
        lastVideoSample = nil
        guard writer.status == .writing else { return }
        writer.cancelWriting()
    }
}
