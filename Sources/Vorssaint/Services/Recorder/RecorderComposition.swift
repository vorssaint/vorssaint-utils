// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation

/// The two sound sources a take can carry. Their stable identifiers live in
/// track metadata so new recordings never depend on track order.
enum RecorderAudioSource: String, CaseIterable, Hashable {
    case system
    case microphone

    private var contentIdentifier: String {
        "com.vorssaint.recorder.audio." + rawValue
    }

    var trackMetadata: [AVMetadataItem] {
        let item = AVMutableMetadataItem()
        item.identifier = .quickTimeMetadataContentIdentifier
        item.value = contentIdentifier as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        return [item]
    }

    static func tracks(in asset: AVAsset) async -> [RecorderAudioSource: AVAssetTrack] {
        let tracks = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        var result: [RecorderAudioSource: AVAssetTrack] = [:]
        var unmatched: [AVAssetTrack] = []

        for track in tracks {
            let metadata = (try? await track.load(.metadata)) ?? []
            var source: RecorderAudioSource?
            for item in metadata where item.identifier == .quickTimeMetadataContentIdentifier {
                guard let value = try? await item.load(.stringValue) else { continue }
                source = allCases.first { $0.contentIdentifier == value }
                if source != nil { break }
            }
            if let source, result[source] == nil {
                result[source] = track
            } else {
                unmatched.append(track)
            }
        }

        // Takes from before track metadata existed carried only system sound.
        // The fallback also keeps hand-authored files usable in the editor.
        for source in allCases where result[source] == nil {
            guard !unmatched.isEmpty else { break }
            result[source] = unmatched.removeFirst()
        }
        return result
    }
}

/// The rate a take was captured at, which its video track carries in metadata.
///
/// A recording holds a frame only when the screen changes, so the rate its
/// file reports is an average that sinks while the screen sits still: a
/// recording made at 30 frames a second that rests for half of its length
/// reports 15. Working the capture rate back from that average got it wrong
/// both ways. Such a recording was drawn and saved at 60, twice the frames it
/// holds, which doubled the time it took and the size of the file whenever
/// a pointer, a zoom or anything else was drawn on it. And a recording made
/// at 60 whose average happened to land on 30 was saved at 30, without half
/// of its frames. A file that does not say, an imported video or a take from
/// before the rate was kept, is still read by its average.
enum RecorderCaptureRate {
    private static let prefix = "com.vorssaint.recorder.video.rate."

    static func trackMetadata(frameRate: Int) -> [AVMetadataItem] {
        let item = AVMutableMetadataItem()
        item.identifier = .quickTimeMetadataContentIdentifier
        item.value = (prefix + String(frameRate)) as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        return [item]
    }

    /// The rate a metadata value names, when it is one a recording is made at.
    static func frameRate(named value: String) -> Int? {
        guard value.hasPrefix(prefix), let rate = Int(value.dropFirst(prefix.count)),
              RecorderSupport.frameRates.contains(rate) else { return nil }
        return rate
    }

    static func resolved(stored: Int?, nominal: Float) -> Int {
        if let stored { return stored }
        guard nominal.isFinite else { return RecorderSupport.sanitizedFrameRate(0) }
        return RecorderSupport.sanitizedFrameRate(Int(nominal.rounded()))
    }

    /// The rate a take's video is drawn and saved at.
    static func frameRate(of track: AVAssetTrack) async -> Int {
        var stored: Int?
        let metadata = (try? await track.load(.metadata)) ?? []
        for item in metadata where item.identifier == .quickTimeMetadataContentIdentifier {
            guard let value = try? await item.load(.stringValue) else { continue }
            stored = frameRate(named: value)
            if stored != nil { break }
        }
        let nominal = (try? await track.load(.nominalFrameRate)) ?? 60
        return resolved(stored: stored, nominal: nominal)
    }
}

/// Turns the stretches of a recording that survive the trim and the cuts into
/// one continuous asset.
///
/// Both the editor preview and the export read from this, which is what makes
/// the preview honest: a piece cut out of the middle is genuinely absent while
/// scrubbing, not hidden by a player that skips over it.
enum RecorderComposition {

    private static let timescale: CMTimeScale = 60_000

    /// The unscaled video segments actually inserted into the player item. Keep the
    /// editor's original edges to distinguish the two sides of each physical join.
    struct Timeline {
        private struct Segment {
            let kept: ClosedRange<Double>
            let source: CMTimeRange
            let output: CMTimeRange
        }

        private var segments: [Segment] = []
        var duration: CMTime { segments.last?.output.end ?? .zero }

        init(ranges: [ClosedRange<Double>] = []) {
            for range in ranges {
                let source = RecorderComposition.sourceWindow(for: range)
                if source.duration > .zero { append(range, source: source) }
            }
        }

        mutating func append(_ kept: ClosedRange<Double>, source: CMTimeRange) {
            let output = CMTimeRange(start: duration, duration: source.duration)
            segments.append(Segment(kept: kept, source: source, output: output))
        }

        func outputTime(forSource source: Double, preview: Bool = false) -> CMTime? {
            guard let segment = segments.first(where: { $0.kept.contains(source) }) else { return nil }
            let output = segment.output
            let end = preview ? RecorderComposition.lastInstant(in: output) : output.end
            if source == segment.kept.upperBound { return end }
            if source == segment.kept.lowerBound { return output.start }
            let offset = CMTime(seconds: source, preferredTimescale: timescale) - segment.source.start
            return min(end, max(output.start, output.start + offset))
        }

        func sourceTime(forOutput time: CMTime) -> Double? {
            guard time.isNumeric else { return nil }
            guard let segment = segments.first(where: { time < $0.output.end }) else {
                return segments.last?.kept.upperBound
            }
            if time <= segment.output.start { return segment.kept.lowerBound }
            let source = segment.source.start + (time - segment.output.start)
            return min(segment.kept.upperBound, max(segment.kept.lowerBound, source.seconds))
        }
    }

    static func sourceWindow(for range: ClosedRange<Double>) -> CMTimeRange {
        CMTimeRange(start: CMTime(seconds: range.lowerBound, preferredTimescale: timescale),
                    end: CMTime(seconds: range.upperBound, preferredTimescale: timescale))
    }

    // The instant immediately before the exclusive end still displays the last
    // retained sample, including a partial frame at a fractional cut.
    static func lastInstant(in range: CMTimeRange) -> CMTime {
        max(range.start, range.end - CMTime(value: 1, timescale: timescale))
    }

    struct Result {
        let asset: AVMutableComposition
        let timeline: Timeline
        let audioTrackIDs: [RecorderAudioSource: CMPersistentTrackID]
        let duration: CMTime
    }

    static func audioMix(trackIDs: [RecorderAudioSource: CMPersistentTrackID],
                         document: RecorderEditDocument) -> AVAudioMix? {
        guard !trackIDs.isEmpty else { return nil }
        let mix = AVMutableAudioMix()
        mix.inputParameters = RecorderAudioSource.allCases.compactMap { source in
            guard let trackID = trackIDs[source] else { return nil }
            let parameters = AVMutableAudioMixInputParameters()
            parameters.trackID = trackID
            let kept: Bool
            let gain: Double
            switch source {
            case .system:
                kept = document.keepsSystemAudio
                gain = document.systemAudioGain
            case .microphone:
                kept = document.keepsMicrophone
                gain = document.microphoneGain
            }
            parameters.setVolume(kept ? Float(RecorderSupport.sanitizedAudioGain(gain)) : 0,
                                 at: .zero)
            return parameters
        }
        return mix
    }

    static func build(from asset: AVAsset,
                      ranges: [ClosedRange<Double>],
                      includesAudio: Bool,
                      playbackSpeed: Double = 1) async -> Result? {
        guard !ranges.isEmpty else { return nil }
        let composition = AVMutableComposition()
        guard let sourceVideo = try? await asset.loadTracks(withMediaType: .video).first,
              let video = composition.addMutableTrack(withMediaType: .video,
                                                      preferredTrackID: kCMPersistentTrackID_Invalid)
        else { return nil }
        video.naturalTimeScale = timescale
        video.preferredTransform = (try? await sourceVideo.load(.preferredTransform)) ?? .identity

        let sourceAudio = includesAudio ? await RecorderAudioSource.tracks(in: asset) : [:]
        var audio: [(source: RecorderAudioSource, from: AVAssetTrack,
                     sourceRange: CMTimeRange, to: AVMutableCompositionTrack)] = []
        for source in RecorderAudioSource.allCases {
            guard let from = sourceAudio[source] else { continue }
            guard let track = composition.addMutableTrack(
                withMediaType: .audio,
                preferredTrackID: kCMPersistentTrackID_Invalid) else { continue }
            let sourceRange = (try? await from.load(.timeRange)) ?? .invalid
            audio.append((source, from, sourceRange, track))
        }

        var timeline = Timeline()
        for range in ranges {
            let window = sourceWindow(for: range)
            guard window.duration > .zero else { continue }
            let cursor = timeline.duration
            do {
                try video.insertTimeRange(window, of: sourceVideo, at: cursor)
            } catch {
                // A range the source cannot serve is skipped rather than
                // failing the whole export; the rest of the recording is still
                // worth having.
                continue
            }
            for pair in audio {
                let overlap = CMTimeRangeGetIntersection(window,
                                                         otherRange: pair.sourceRange)
                guard overlap.isValid, !overlap.isEmpty else { continue }
                let offset = CMTimeSubtract(overlap.start, window.start)
                try? pair.to.insertTimeRange(overlap,
                                             of: pair.from,
                                             at: CMTimeAdd(cursor, offset))
            }
            timeline.append(range, source: window)
        }
        var cursor = timeline.duration
        guard cursor > .zero else { return nil }
        let timing = RecorderExportTiming(speed: playbackSpeed)
        if timing.speed != 1 {
            // Scale the whole edited timeline once, including audio gaps and
            // offsets. Retiming only video timestamps would leave PCM audio
            // at its old duration. The default preview path stays untouched.
            let outputDuration = CMTime(
                seconds: timing.outputTime(forSourceTime: cursor.seconds),
                preferredTimescale: 60_000)
            composition.scaleTimeRange(CMTimeRange(start: .zero, duration: cursor),
                                       toDuration: outputDuration)
            cursor = outputDuration
        }
        return Result(asset: composition, timeline: timeline,
                      audioTrackIDs: Dictionary(uniqueKeysWithValues: audio.map {
                          ($0.source, $0.to.trackID)
                      }),
                      duration: cursor)
    }
}

/// A small, fixed summary of an audio track for the editor timeline. Reading
/// happens once off the main thread and keeps no decoded audio afterwards.
enum RecorderAudioWaveform {
    static func load(asset: AVAsset,
                     track: AVAssetTrack,
                     duration: Double,
                     count: Int) -> [Float] {
        guard duration > 0, count > 0,
              let reader = try? AVAssetReader(asset: asset) else { return [] }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { return [] }

        var peaks = Array(repeating: Float.zero, count: count)
        while let sample = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                return []
            }
            guard let block = CMSampleBufferGetDataBuffer(sample),
                  let format = CMSampleBufferGetFormatDescription(sample),
                  let description = CMAudioFormatDescriptionGetStreamBasicDescription(format)
            else { continue }
            var lengthAtOffset = 0
            var totalLength = 0
            var bytes: UnsafeMutablePointer<Int8>?
            guard CMBlockBufferGetDataPointer(block,
                                              atOffset: 0,
                                              lengthAtOffsetOut: &lengthAtOffset,
                                              totalLengthOut: &totalLength,
                                              dataPointerOut: &bytes) == kCMBlockBufferNoErr,
                  let bytes else { continue }
            let channels = max(1, Int(description.pointee.mChannelsPerFrame))
            let frames = min(CMSampleBufferGetNumSamples(sample), totalLength / (4 * channels))
            let sampleRate = max(1, description.pointee.mSampleRate)
            let start = max(0, CMSampleBufferGetPresentationTimeStamp(sample).seconds)
            bytes.withMemoryRebound(to: Float.self, capacity: frames * channels) { values in
                for frame in 0..<frames {
                    let time = start + Double(frame) / sampleRate
                    let index = min(count - 1, max(0, Int(time / duration * Double(count))))
                    var peak = peaks[index]
                    for channel in 0..<channels {
                        peak = max(peak, abs(values[frame * channels + channel]))
                    }
                    peaks[index] = min(1, peak)
                }
            }
        }
        return peaks
    }
}
