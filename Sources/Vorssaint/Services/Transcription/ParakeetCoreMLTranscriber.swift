// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CoreML
import Foundation

/// Native Core ML inference engine and Hugging Face downloader for NVIDIA
/// Parakeet Unified English 0.6B (`FluidInference/parakeet-unified-en-0.6b-coreml`).
/// Zero external binaries or SwiftPM dependencies: runs purely on Apple Core ML
/// and AVFoundation, keeping all audio 100% local on the Mac.
final class ParakeetCoreMLTranscriber: @unchecked Sendable {
    enum TranscriberError: LocalizedError {
        case modelNotDownloaded
        case downloadFailed(String)
        case unreadableAudio(String)
        case emptyAudio
        case inferenceFailed(String)
        case cancelled

        var errorDescription: String? {
            switch self {
            case .modelNotDownloaded:
                return "Parakeet Unified English 0.6B model is not downloaded yet."
            case .downloadFailed(let detail):
                return "Model download failed: \(detail)"
            case .unreadableAudio(let detail):
                return "Could not read audio file: \(detail)"
            case .emptyAudio:
                return "Audio file contains no audio samples."
            case .inferenceFailed(let detail):
                return "Transcription inference failed: \(detail)"
            case .cancelled:
                return "Transcription was cancelled."
            }
        }
    }

    struct TranscriptionResult: Sendable {
        let segments: [AudioTranscriptionSupport.TranscriptSegment]
        let audioDurationSeconds: Double
        let elapsedSeconds: Double
        let averageTokenProbability: Double

        init(segments: [AudioTranscriptionSupport.TranscriptSegment],
             audioDurationSeconds: Double,
             elapsedSeconds: Double,
             averageTokenProbability: Double = 0) {
            self.segments = segments
            self.audioDurationSeconds = audioDurationSeconds
            self.elapsedSeconds = elapsedSeconds
            self.averageTokenProbability = averageTokenProbability
        }
    }

    let flavor: AudioTranscriptionSupport.ParakeetFlavor

    init(flavor: AudioTranscriptionSupport.ParakeetFlavor = .englishUnified) {
        self.flavor = flavor
    }

    // MARK: - Model Download

    static func downloadModel(to directory: URL,
                              progress: @escaping @Sendable (Double, Int64, Int64) -> Void) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)

        let specs = AudioTranscriptionSupport.requiredModelFiles
        let totalExpected = AudioTranscriptionSupport.totalExpectedModelBytes
        var completedBytes: Int64 = 0

        // Count already-complete files first so resumed downloads report accurate progress.
        for spec in specs {
            let dest = directory.appendingPathComponent(spec.relativePath)
            if let attrs = try? fm.attributesOfItem(atPath: dest.path),
               let size = attrs[.size] as? NSNumber,
               size.int64Value >= max(1, spec.expectedBytes * 9 / 10) {
                completedBytes += spec.expectedBytes
            }
        }
        progress(Double(completedBytes) / Double(max(1, totalExpected)), completedBytes, totalExpected)

        for spec in specs {
            try Task.checkCancellation()
            let dest = directory.appendingPathComponent(spec.relativePath)
            let minSize = max(1, spec.expectedBytes * 9 / 10)
            if let attrs = try? fm.attributesOfItem(atPath: dest.path),
               let size = attrs[.size] as? NSNumber,
               size.int64Value >= minSize {
                continue
            }

            let baseDone = completedBytes
            let url = AudioTranscriptionSupport.downloadURL(for: spec.relativePath)
            do {
                _ = try await ModelFileDownloader.download(
                    from: url,
                    to: dest,
                    label: spec.relativePath,
                    minExpectedBytes: minSize
                ) { fileBytes in
                    let aggregate = min(totalExpected, baseDone + min(fileBytes, spec.expectedBytes))
                    let frac = min(0.999, Double(aggregate) / Double(max(1, totalExpected)))
                    progress(frac, aggregate, totalExpected)
                }
            } catch is CancellationError {
                throw TranscriberError.cancelled
            } catch {
                throw TranscriberError.downloadFailed(error.localizedDescription)
            }

            completedBytes = min(totalExpected, completedBytes + spec.expectedBytes)
            progress(Double(completedBytes) / Double(max(1, totalExpected)), completedBytes, totalExpected)
        }
    }

    // MARK: - Loaded Core ML Bundle Cache

    private struct LoadedModels {
        let modelDirectory: URL
        let computeMode: ParakeetComputeMode
        let preprocessor: MLModel
        let encoder: MLModel
        let decoder: MLModel
        let jointDecision: MLModel
        let vocabulary: [Int: String]
    }

    private let lock = NSLock()
    private var cached: LoadedModels?
    private var cacheGeneration = 0

    func evictCache() {
        lock.lock()
        cached = nil
        cacheGeneration += 1
        lock.unlock()
    }

    private func loadModelsIfNeeded(directory: URL, computeMode: ParakeetComputeMode) throws -> LoadedModels {
        lock.lock()
        if let existing = cached,
           existing.modelDirectory == directory,
           existing.computeMode == computeMode {
            cacheGeneration += 1
            let gen = cacheGeneration
            lock.unlock()
            scheduleIdleEviction(generation: gen)
            return existing
        }
        lock.unlock()

        let isReady: Bool
        switch flavor {
        case .englishUnified:
            isReady = AudioTranscriptionSupport.isModelDirectoryReady(directory)
        case .hebrewTDT:
            isReady = AudioTranscriptionSupport.isHebrewParakeetModelDirectoryReady(directory)
        }
        guard isReady else {
            throw TranscriberError.modelNotDownloaded
        }

        let vocabData = try Data(contentsOf: directory.appendingPathComponent("vocab.json"))
        let vocab = try AudioTranscriptionSupport.parseVocabulary(data: vocabData)

        let encoderConfig = MLModelConfiguration()
        switch computeMode {
        case .auto:
            encoderConfig.computeUnits = .cpuAndNeuralEngine
        case .cpuAndGPU:
            encoderConfig.computeUnits = .cpuAndGPU
        case .cpuOnly:
            encoderConfig.computeUnits = .cpuOnly
        }

        // Preprocessor and tiny single-step RNNT/TDT decoder/joint run fastest with
        // minimal dispatch overhead on CPU.
        let cpuConfig = MLModelConfiguration()
        cpuConfig.computeUnits = .cpuOnly

        let prefix = flavor.filePrefix
        let preprocessor = try MLModel(
            contentsOf: directory.appendingPathComponent("\(prefix)preprocessor.mlmodelc"),
            configuration: cpuConfig
        )
        let encoder = try MLModel(
            contentsOf: directory.appendingPathComponent("\(prefix)encoder_int8.mlmodelc"),
            configuration: encoderConfig
        )
        let decoder = try MLModel(
            contentsOf: directory.appendingPathComponent("\(prefix)decoder.mlmodelc"),
            configuration: cpuConfig
        )
        let jointDecision = try MLModel(
            contentsOf: directory.appendingPathComponent("\(prefix)joint_decision_single_step.mlmodelc"),
            configuration: cpuConfig
        )

        let loaded = LoadedModels(
            modelDirectory: directory,
            computeMode: computeMode,
            preprocessor: preprocessor,
            encoder: encoder,
            decoder: decoder,
            jointDecision: jointDecision,
            vocabulary: vocab
        )
        lock.lock()
        cached = loaded
        cacheGeneration += 1
        let gen = cacheGeneration
        lock.unlock()
        scheduleIdleEviction(generation: gen)
        return loaded
    }

    private func scheduleIdleEviction(generation: Int) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 180) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if self.cacheGeneration == generation {
                self.cached = nil
            }
            self.lock.unlock()
        }
    }

    // MARK: - Transcription

    /// Streams audio from `audioURL` in bounded 15-second sliding windows
    /// (retaining only the 2-second seam overlap between windows) so multi-hour
    /// files use < 2 MB of audio buffer memory and cancel promptly during decoding.
    func transcribe(audioURL: URL,
                    modelDirectory: URL = AudioTranscriptionSupport.defaultModelDirectory(),
                    computeMode: ParakeetComputeMode = .auto,
                    speaker: String? = nil,
                    progress: (@Sendable (Double) -> Void)? = nil) async throws -> TranscriptionResult {
        try Task.checkCancellation()
        let startTime = Date()
        let models = try loadModelsIfNeeded(directory: modelDirectory, computeMode: computeMode)
        try Task.checkCancellation()

        let reader = try await Streaming16kMonoReader.open(url: audioURL)
        defer { reader.close() }
        let estimatedTotalSamples = max(1, Int(reader.totalDurationSeconds * AudioTranscriptionSupport.sampleRate))

        let isTDT = flavor.isTDT
        let (resultTokens, totalSamples): ([AudioTranscriptionSupport.EmittedToken], Int) = try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let result = try Self.runStreamingSlidingWindows(
                        reader: reader,
                        estimatedTotalSamples: estimatedTotalSamples,
                        models: models,
                        isTDT: isTDT,
                        progress: progress
                    )
                    cont.resume(returning: result)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }

        guard totalSamples > 0 else { throw TranscriberError.emptyAudio }
        let duration = Double(totalSamples) / AudioTranscriptionSupport.sampleRate
        let segments = AudioTranscriptionSupport.segments(
            from: resultTokens,
            vocabulary: models.vocabulary,
            speaker: speaker
        )
        let avgProb = Self.meanTokenProbability(resultTokens)
        return TranscriptionResult(
            segments: segments,
            audioDurationSeconds: duration,
            elapsedSeconds: Date().timeIntervalSince(startTime),
            averageTokenProbability: avgProb
        )
    }

    func transcribe(samples: [Float],
                    modelDirectory: URL = AudioTranscriptionSupport.defaultModelDirectory(),
                    computeMode: ParakeetComputeMode = .auto,
                    speaker: String? = nil,
                    progress: (@Sendable (Double) -> Void)? = nil) async throws -> TranscriptionResult {
        try Task.checkCancellation()
        let startTime = Date()
        guard !samples.isEmpty else { throw TranscriberError.emptyAudio }
        let duration = Double(samples.count) / AudioTranscriptionSupport.sampleRate
        try Task.checkCancellation()

        let models = try loadModelsIfNeeded(directory: modelDirectory, computeMode: computeMode)
        try Task.checkCancellation()

        let isTDT = flavor.isTDT
        let resultTokens: [AudioTranscriptionSupport.EmittedToken] = try await withCheckedThrowingContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    let tokens = try Self.runSlidingWindows(
                        samples: samples,
                        models: models,
                        isTDT: isTDT,
                        progress: progress
                    )
                    cont.resume(returning: tokens)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }

        let segments = AudioTranscriptionSupport.segments(
            from: resultTokens,
            vocabulary: models.vocabulary,
            speaker: speaker
        )
        let avgProb = Self.meanTokenProbability(resultTokens)
        return TranscriptionResult(
            segments: segments,
            audioDurationSeconds: duration,
            elapsedSeconds: Date().timeIntervalSince(startTime),
            averageTokenProbability: avgProb
        )
    }

    private static func meanTokenProbability(_ tokens: [AudioTranscriptionSupport.EmittedToken]) -> Double {
        guard !tokens.isEmpty else { return 0 }
        let sum = tokens.reduce(0.0) { $0 + Double($1.probability) }
        return sum / Double(tokens.count)
    }

    private static func runSlidingWindows(samples: [Float],
                                          models: LoadedModels,
                                          isTDT: Bool,
                                          progress: (@Sendable (Double) -> Void)?) throws -> [AudioTranscriptionSupport.EmittedToken] {
        let winSize = AudioTranscriptionSupport.windowSamples
        let hop = AudioTranscriptionSupport.hopSamples
        let overlapFrames = AudioTranscriptionSupport.overlapSamples / AudioTranscriptionSupport.frameSamples

        var starts: [Int] = []
        var pos = 0
        while pos < samples.count {
            starts.append(pos)
            if pos + winSize >= samples.count { break }
            pos += hop
        }

        let decoderRunner = try RNNTDecoderRunner(
            decoderModel: models.decoder,
            jointModel: models.jointDecision
        )
        let audioArray = try MLMultiArray(shape: [1, NSNumber(value: winSize)], dataType: .float32)
        let audioLenArray = try MLMultiArray(shape: [1], dataType: .int32)
        let melPadded = try MLMultiArray(
            shape: [1, NSNumber(value: AudioTranscriptionSupport.melBins), NSNumber(value: AudioTranscriptionSupport.melFrames)],
            dataType: .float32
        )
        let melLenArray = try MLMultiArray(shape: [1], dataType: .int32)

        var merged: [AudioTranscriptionSupport.EmittedToken] = []
        progress?(0)

        for (index, chunkStart) in starts.enumerated() {
            if Task.isCancelled { throw TranscriberError.cancelled }

            let chunkEnd = min(chunkStart + winSize, samples.count)
            let validCount = chunkEnd - chunkStart
            guard validCount > 0 else { continue }

            // Fill 15s input buffer (zero-padded for tail window).
            let audioPtr = audioArray.dataPointer.bindMemory(to: Float.self, capacity: winSize)
            samples.withUnsafeBufferPointer { src in
                audioPtr.update(from: src.baseAddress! + chunkStart, count: validCount)
            }
            if validCount < winSize {
                memset(audioPtr + validCount, 0, (winSize - validCount) * MemoryLayout<Float>.size)
            }
            audioLenArray.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(validCount)

            let preInput = try MLDictionaryFeatureProvider(dictionary: [
                "audio_signal": MLFeatureValue(multiArray: audioArray),
                "audio_length": MLFeatureValue(multiArray: audioLenArray),
            ])
            let preOut = try models.preprocessor.prediction(from: preInput)
            guard let rawMel = preOut.featureValue(for: "mel")?.multiArrayValue,
                  let rawMelLen = preOut.featureValue(for: "mel_length")?.multiArrayValue else {
                throw TranscriberError.inferenceFailed("Preprocessor returned no mel spectrogram.")
            }

            let melForEncoder: MLMultiArray
            let targetFrames = AudioTranscriptionSupport.melFrames
            let rawFrames = rawMel.shape[2].intValue
            if rawFrames == targetFrames {
                melForEncoder = rawMel
            } else {
                try Self.copyMel(rawMel, intoFixedWidth: melPadded, maxFrames: targetFrames)
                melForEncoder = melPadded
            }
            let clampedMelLen = min(rawMelLen[0].intValue, targetFrames)
            melLenArray.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(clampedMelLen)

            let encInput = try MLDictionaryFeatureProvider(dictionary: [
                "mel": MLFeatureValue(multiArray: melForEncoder),
                "mel_length": MLFeatureValue(multiArray: melLenArray),
            ])
            let encOut = try models.encoder.prediction(from: encInput)
            guard let encoded = encOut.featureValue(for: "encoder")?.multiArrayValue,
                  let encodedLen = encOut.featureValue(for: "encoder_length")?.multiArrayValue else {
                throw TranscriberError.inferenceFailed("Encoder returned no hidden states.")
            }

            let validEncoderFrames = min(encodedLen[0].intValue, encoded.shape[2].intValue)
            let globalFrameOffset = chunkStart / AudioTranscriptionSupport.frameSamples
            let windowTokens = try decoderRunner.decodeWindow(
                encoded: encoded,
                frameCount: validEncoderFrames,
                globalFrameOffset: globalFrameOffset,
                isTDT: isTDT
            )

            if merged.isEmpty {
                merged = windowTokens
            } else {
                merged = AudioTranscriptionSupport.mergeWindowTokens(
                    existing: merged,
                    incoming: windowTokens,
                    overlapStartFrame: globalFrameOffset,
                    overlapEndFrame: globalFrameOffset + overlapFrames
                )
            }

            progress?(Double(index + 1) / Double(max(1, starts.count)))
        }

        return merged
    }

    private static func runStreamingSlidingWindows(reader: Streaming16kMonoReader,
                                                   estimatedTotalSamples: Int,
                                                   models: LoadedModels,
                                                   isTDT: Bool,
                                                   progress: (@Sendable (Double) -> Void)?) throws
        -> (tokens: [AudioTranscriptionSupport.EmittedToken], totalSamples: Int) {
        let winSize = AudioTranscriptionSupport.windowSamples
        let hop = AudioTranscriptionSupport.hopSamples
        let overlapSamples = AudioTranscriptionSupport.overlapSamples
        let overlapFrames = overlapSamples / AudioTranscriptionSupport.frameSamples

        let decoderRunner = try RNNTDecoderRunner(
            decoderModel: models.decoder,
            jointModel: models.jointDecision
        )
        let audioArray = try MLMultiArray(shape: [1, NSNumber(value: winSize)], dataType: .float32)
        let audioLenArray = try MLMultiArray(shape: [1], dataType: .int32)
        let melPadded = try MLMultiArray(
            shape: [1, NSNumber(value: AudioTranscriptionSupport.melBins), NSNumber(value: AudioTranscriptionSupport.melFrames)],
            dataType: .float32
        )
        let melLenArray = try MLMultiArray(shape: [1], dataType: .int32)

        var merged: [AudioTranscriptionSupport.EmittedToken] = []
        var carry: [Float] = []
        carry.reserveCapacity(winSize)
        var chunkStartSample = 0
        var totalSamplesRead = 0
        var windowIndex = 0
        progress?(0)

        while true {
            if Task.isCancelled { throw TranscriberError.cancelled }
            let needed = winSize - carry.count
            if needed > 0 {
                let incoming = try reader.readSamples(upTo: needed)
                totalSamplesRead += incoming.count
                if !incoming.isEmpty {
                    carry.append(contentsOf: incoming)
                }
            }
            if carry.isEmpty { break }

            let validCount = min(carry.count, winSize)
            let audioPtr = audioArray.dataPointer.bindMemory(to: Float.self, capacity: winSize)
            carry.withUnsafeBufferPointer { src in
                if let base = src.baseAddress {
                    audioPtr.update(from: base, count: validCount)
                }
            }
            if validCount < winSize {
                memset(audioPtr + validCount, 0, (winSize - validCount) * MemoryLayout<Float>.size)
            }
            audioLenArray.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(validCount)

            let preInput = try MLDictionaryFeatureProvider(dictionary: [
                "audio_signal": MLFeatureValue(multiArray: audioArray),
                "audio_length": MLFeatureValue(multiArray: audioLenArray),
            ])
            let preOut = try models.preprocessor.prediction(from: preInput)
            guard let rawMel = preOut.featureValue(for: "mel")?.multiArrayValue,
                  let rawMelLen = preOut.featureValue(for: "mel_length")?.multiArrayValue else {
                throw TranscriberError.inferenceFailed("Preprocessor returned no mel spectrogram.")
            }

            let melForEncoder: MLMultiArray
            let targetFrames = AudioTranscriptionSupport.melFrames
            let rawFrames = rawMel.shape[2].intValue
            if rawFrames == targetFrames {
                melForEncoder = rawMel
            } else {
                try Self.copyMel(rawMel, intoFixedWidth: melPadded, maxFrames: targetFrames)
                melForEncoder = melPadded
            }
            let clampedMelLen = min(rawMelLen[0].intValue, targetFrames)
            melLenArray.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = Int32(clampedMelLen)

            let encInput = try MLDictionaryFeatureProvider(dictionary: [
                "mel": MLFeatureValue(multiArray: melForEncoder),
                "mel_length": MLFeatureValue(multiArray: melLenArray),
            ])
            let encOut = try models.encoder.prediction(from: encInput)
            guard let encoded = encOut.featureValue(for: "encoder")?.multiArrayValue,
                  let encodedLen = encOut.featureValue(for: "encoder_length")?.multiArrayValue else {
                throw TranscriberError.inferenceFailed("Encoder returned no hidden states.")
            }
            let validEncoderFrames = min(encodedLen[0].intValue, encoded.shape[2].intValue)
            let frameOffset = chunkStartSample / AudioTranscriptionSupport.frameSamples

            let chunkTokens = try decoderRunner.decodeWindow(
                encoded: encoded,
                frameCount: validEncoderFrames,
                globalFrameOffset: frameOffset,
                isTDT: isTDT
            )

            if windowIndex == 0 {
                merged = chunkTokens
            } else {
                merged = AudioTranscriptionSupport.mergeWindowTokens(
                    existing: merged,
                    incoming: chunkTokens,
                    overlapStartFrame: frameOffset,
                    overlapEndFrame: frameOffset + overlapFrames
                )
            }

            windowIndex += 1
            let denom = max(estimatedTotalSamples, totalSamplesRead)
            progress?(min(0.99, Double(chunkStartSample + validCount) / Double(max(1, denom))))

            if validCount < winSize {
                // Reached end of stream on this tail window.
                break
            }
            carry.removeFirst(hop)
            chunkStartSample += hop
        }

        progress?(1.0)
        return (merged, totalSamplesRead)
    }

    private static func copyMel(_ src: MLMultiArray, intoFixedWidth dst: MLMultiArray, maxFrames: Int) throws {
        let bins = AudioTranscriptionSupport.melBins
        let srcFrames = min(src.shape[2].intValue, maxFrames)
        let dstPtr = dst.dataPointer.bindMemory(to: Float.self, capacity: dst.count)
        memset(dstPtr, 0, dst.count * MemoryLayout<Float>.size)

        let srcPtr = src.dataPointer.bindMemory(to: Float.self, capacity: src.count)
        let s1 = src.strides[1].intValue
        let s2 = src.strides[2].intValue
        let d1 = dst.strides[1].intValue
        let d2 = dst.strides[2].intValue

        for b in 0..<bins {
            let srcRow = b * s1
            let dstRow = b * d1
            for t in 0..<srcFrames {
                dstPtr[dstRow + t * d2] = srcPtr[srcRow + t * s2]
            }
        }
    }

    // MARK: - Greedy RNN-T Decoder

    private final class RNNTDecoderRunner {
        private let decoderModel: MLModel
        private let jointModel: MLModel
        private let blankID = Int32(AudioTranscriptionSupport.blankTokenID)
        private let hiddenDim = AudioTranscriptionSupport.decoderHiddenSize
        private let layers = AudioTranscriptionSupport.decoderLayers
        private let encoderDim = AudioTranscriptionSupport.encoderHiddenSize

        private let targets: MLMultiArray
        private let targetLength: MLMultiArray
        private let hIn: MLMultiArray
        private let cIn: MLMultiArray
        private let encoderStep: MLMultiArray

        init(decoderModel: MLModel, jointModel: MLModel) throws {
            self.decoderModel = decoderModel
            self.jointModel = jointModel
            targets = try MLMultiArray(shape: [1, 1], dataType: .int32)
            targetLength = try MLMultiArray(shape: [1], dataType: .int32)
            targetLength.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = 1
            hIn = try MLMultiArray(shape: [NSNumber(value: layers), 1, NSNumber(value: hiddenDim)], dataType: .float32)
            cIn = try MLMultiArray(shape: [NSNumber(value: layers), 1, NSNumber(value: hiddenDim)], dataType: .float32)
            encoderStep = try MLMultiArray(shape: [1, NSNumber(value: encoderDim), 1], dataType: .float32)
        }

        func decodeWindow(encoded: MLMultiArray,
                          frameCount: Int,
                          globalFrameOffset: Int,
                          isTDT: Bool = false,
                          maxSymbolsPerStep: Int = 10) throws -> [AudioTranscriptionSupport.EmittedToken] {
            guard frameCount > 0 else { return [] }
            zero(hIn)
            zero(cIn)

            var currentToken = blankID
            var dec = try runDecoder(token: currentToken)
            var emissions: [AudioTranscriptionSupport.EmittedToken] = []

            let encPtr = encoded.dataPointer.bindMemory(to: Float.self, capacity: encoded.count)
            let encStride1 = encoded.strides[1].intValue
            let encStride2 = encoded.strides[2].intValue
            let stepPtr = encoderStep.dataPointer.bindMemory(to: Float.self, capacity: encoderDim)

            var t = 0
            while t < frameCount {
                for c in 0..<encoderDim {
                    stepPtr[c] = encPtr[c * encStride1 + t * encStride2]
                }

                var emittedThisFrame = 0
                var advanced = false
                while emittedThisFrame < maxSymbolsPerStep {
                    let jointInput = try MLDictionaryFeatureProvider(dictionary: [
                        "encoder_step": MLFeatureValue(multiArray: encoderStep),
                        "decoder_step": MLFeatureValue(multiArray: dec.output),
                    ])
                    let jointOut = try jointModel.prediction(from: jointInput)
                    guard let tokenArray = jointOut.featureValue(for: "token_id")?.multiArrayValue,
                          let probArray = jointOut.featureValue(for: "token_prob")?.multiArrayValue else {
                        throw TranscriberError.inferenceFailed("Joint decision returned no token.")
                    }
                    let tokenID = tokenArray.dataType == .int32
                        ? tokenArray.dataPointer.load(as: Int32.self)
                        : tokenArray[0].int32Value
                    let durationSkip: Int
                    if isTDT, let durArray = jointOut.featureValue(for: "duration")?.multiArrayValue {
                        let rawSkip = durArray.dataType == .int32
                            ? durArray.dataPointer.load(as: Int32.self)
                            : durArray[0].int32Value
                        durationSkip = max(0, Int(rawSkip))
                    } else {
                        durationSkip = 0
                    }
                    if tokenID == blankID {
                        t += isTDT ? max(1, durationSkip) : 1
                        advanced = true
                        break
                    }
                    let prob = probArray.dataType == .float32
                        ? probArray.dataPointer.load(as: Float.self)
                        : probArray[0].floatValue
                    emissions.append(AudioTranscriptionSupport.EmittedToken(
                        id: Int(tokenID),
                        frame: globalFrameOffset + t,
                        probability: prob
                    ))
                    // Accept LSTM state only when a non-blank token is emitted.
                    copyFloat32(from: dec.h, to: hIn)
                    copyFloat32(from: dec.c, to: cIn)
                    currentToken = tokenID
                    dec = try runDecoder(token: currentToken)
                    emittedThisFrame += 1
                    if isTDT, durationSkip > 0 {
                        t += durationSkip
                        advanced = true
                        break
                    }
                }
                if !advanced {
                    t += 1
                }
            }
            return emissions
        }

        private func runDecoder(token: Int32) throws -> (output: MLMultiArray, h: MLMultiArray, c: MLMultiArray) {
            targets.dataPointer.bindMemory(to: Int32.self, capacity: 1)[0] = token
            let input = try MLDictionaryFeatureProvider(dictionary: [
                "targets": MLFeatureValue(multiArray: targets),
                "target_length": MLFeatureValue(multiArray: targetLength),
                "h_in": MLFeatureValue(multiArray: hIn),
                "c_in": MLFeatureValue(multiArray: cIn),
            ])
            let out = try decoderModel.prediction(from: input)
            guard let decOut = out.featureValue(for: "decoder")?.multiArrayValue,
                  let hOut = out.featureValue(for: "h_out")?.multiArrayValue,
                  let cOut = out.featureValue(for: "c_out")?.multiArrayValue else {
                throw TranscriberError.inferenceFailed("Decoder returned invalid state.")
            }
            return (decOut, hOut, cOut)
        }

        private func zero(_ array: MLMultiArray) {
            memset(array.dataPointer, 0, array.count * MemoryLayout<Float>.size)
        }

        private func copyFloat32(from src: MLMultiArray, to dst: MLMultiArray) {
            let count = min(src.count, dst.count)
            let srcStrides = src.strides.map(\.intValue)
            let dstStrides = dst.strides.map(\.intValue)
            let shape = src.shape.map(\.intValue)
            var expected = 1
            var contiguous = true
            for axis in (0..<shape.count).reversed() {
                if shape[axis] > 1 && (srcStrides[axis] != expected || dstStrides[axis] != expected) {
                    contiguous = false
                    break
                }
                expected *= shape[axis]
            }
            let srcPtr = src.dataPointer.bindMemory(to: Float.self, capacity: src.count)
            let dstPtr = dst.dataPointer.bindMemory(to: Float.self, capacity: dst.count)
            if contiguous {
                dstPtr.update(from: srcPtr, count: count)
                return
            }
            var idx = [Int](repeating: 0, count: shape.count)
            for _ in 0..<count {
                var sOff = 0
                var dOff = 0
                for a in 0..<shape.count {
                    sOff += idx[a] * srcStrides[a]
                    dOff += idx[a] * dstStrides[a]
                }
                dstPtr[dOff] = srcPtr[sOff]
                var a = shape.count - 1
                while a >= 0 {
                    idx[a] += 1
                    if idx[a] < shape[a] { break }
                    idx[a] = 0
                    a -= 1
                }
            }
        }
    }

    // MARK: - Streaming & Bounded 16 kHz Mono Audio Loading

    /// Bounded streaming 16 kHz mono Float32 reader supporting both `AVAudioFile`
    /// and `AVAssetReader` containers. Decodes incrementally in small chunks and
    /// checks `Task.isCancelled` throughout so long recordings stay O(windowSize)
    /// in RAM and abort promptly on cancellation.
    final class Streaming16kMonoReader: @unchecked Sendable {
        let totalDurationSeconds: Double

        private enum Backend {
            case audioFile(file: AVAudioFile,
                           converter: AVAudioConverter?,
                           readBuf: AVAudioPCMBuffer,
                           outBuf: AVAudioPCMBuffer?)
            case assetReader(reader: AVAssetReader, output: AVAssetReaderTrackOutput)
        }

        private let backend: Backend
        private var eof = false
        private var pending: [Float] = []
        private var pendingOffset = 0

        private init(backend: Backend, totalDurationSeconds: Double) {
            self.backend = backend
            self.totalDurationSeconds = totalDurationSeconds
        }

        static func open(url: URL) async throws -> Streaming16kMonoReader {
            try Task.checkCancellation()
            guard FileManager.default.fileExists(atPath: url.path) else {
                throw TranscriberError.unreadableAudio("File not found.")
            }
            if let fileReader = try? openAudioFile(url) {
                return fileReader
            }
            return try await openAssetReader(url)
        }

        private static func openAudioFile(_ url: URL) throws -> Streaming16kMonoReader {
            let file = try AVAudioFile(forReading: url)
            let srcFormat = file.processingFormat
            guard let targetFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: AudioTranscriptionSupport.sampleRate,
                channels: 1,
                interleaved: false
            ) else {
                throw TranscriberError.unreadableAudio("Could not create 16 kHz target format.")
            }
            let chunkFrames: AVAudioFrameCount = 16_384
            guard let readBuf = AVAudioPCMBuffer(pcmFormat: srcFormat, frameCapacity: chunkFrames) else {
                throw TranscriberError.unreadableAudio("Buffer allocation failed.")
            }
            let duration = srcFormat.sampleRate > 0 ? Double(file.length) / srcFormat.sampleRate : 0

            if srcFormat.sampleRate == targetFormat.sampleRate,
               srcFormat.channelCount == 1,
               !srcFormat.isInterleaved {
                return Streaming16kMonoReader(
                    backend: .audioFile(file: file, converter: nil, readBuf: readBuf, outBuf: nil),
                    totalDurationSeconds: duration
                )
            }
            guard let converter = AVAudioConverter(from: srcFormat, to: targetFormat) else {
                throw TranscriberError.unreadableAudio("Unsupported audio format.")
            }
            let ratio = targetFormat.sampleRate / max(1, srcFormat.sampleRate)
            let outCap = AVAudioFrameCount(Double(chunkFrames) * ratio) + 256
            guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCap) else {
                throw TranscriberError.unreadableAudio("Output buffer allocation failed.")
            }
            return Streaming16kMonoReader(
                backend: .audioFile(file: file, converter: converter, readBuf: readBuf, outBuf: outBuf),
                totalDurationSeconds: duration
            )
        }

        private static func openAssetReader(_ url: URL) async throws -> Streaming16kMonoReader {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            guard let track = tracks.first else {
                throw TranscriberError.unreadableAudio("No audio track found in file.")
            }
            let durationCM = (try? await asset.load(.duration)) ?? .zero
            let duration = durationCM.isNumeric && durationCM.seconds.isFinite ? max(0, durationCM.seconds) : 0

            let reader = try AVAssetReader(asset: asset)
            let settings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: AudioTranscriptionSupport.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: settings)
            output.alwaysCopiesSampleData = false
            guard reader.canAdd(output) else {
                throw TranscriberError.unreadableAudio("Could not configure audio reader.")
            }
            reader.add(output)
            guard reader.startReading() else {
                throw TranscriberError.unreadableAudio(reader.error?.localizedDescription ?? "Reader failed to start.")
            }
            return Streaming16kMonoReader(
                backend: .assetReader(reader: reader, output: output),
                totalDurationSeconds: duration
            )
        }

        func readSamples(upTo maxSamples: Int) throws -> [Float] {
            guard maxSamples > 0 else { return [] }
            var result: [Float] = []
            result.reserveCapacity(min(maxSamples, 65_536))

            while result.count < maxSamples {
                if Task.isCancelled {
                    close()
                    throw TranscriberError.cancelled
                }
                if pendingOffset < pending.count {
                    let available = pending.count - pendingOffset
                    let take = min(available, maxSamples - result.count)
                    result.append(contentsOf: pending[pendingOffset..<(pendingOffset + take)])
                    pendingOffset += take
                    if pendingOffset >= pending.count {
                        pending.removeAll(keepingCapacity: true)
                        pendingOffset = 0
                    }
                    continue
                }
                if eof { break }
                try fillNextChunk()
            }
            return result
        }

        func close() {
            eof = true
            pending.removeAll(keepingCapacity: false)
            pendingOffset = 0
            if case .assetReader(let reader, _) = backend, reader.status == .reading {
                reader.cancelReading()
            }
        }

        private func fillNextChunk() throws {
            switch backend {
            case .audioFile(let file, let converter, let readBuf, let outBuf):
                let chunkFrames = readBuf.frameCapacity
                if converter == nil {
                    guard file.framePosition < file.length else {
                        eof = true
                        return
                    }
                    try file.read(into: readBuf, frameCount: chunkFrames)
                    if readBuf.frameLength == 0 {
                        eof = true
                        return
                    }
                    if let ptr = readBuf.floatChannelData?[0] {
                        pending.append(contentsOf: UnsafeBufferPointer(start: ptr, count: Int(readBuf.frameLength)))
                    }
                    return
                }
                guard let converter, let outBuf else {
                    eof = true
                    return
                }
                var convError: NSError?
                var hitEOF = false
                let status = converter.convert(to: outBuf, error: &convError) { _, outStatus in
                    if file.framePosition >= file.length {
                        hitEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                    do {
                        try file.read(into: readBuf, frameCount: chunkFrames)
                        if readBuf.frameLength == 0 {
                            hitEOF = true
                            outStatus.pointee = .endOfStream
                            return nil
                        }
                        outStatus.pointee = .haveData
                        return readBuf
                    } catch {
                        hitEOF = true
                        outStatus.pointee = .endOfStream
                        return nil
                    }
                }
                if status == .error {
                    throw TranscriberError.unreadableAudio(convError?.localizedDescription ?? "Conversion error.")
                }
                if outBuf.frameLength > 0, let ptr = outBuf.floatChannelData?[0] {
                    pending.append(contentsOf: UnsafeBufferPointer(start: ptr, count: Int(outBuf.frameLength)))
                }
                if hitEOF || status == .endOfStream || outBuf.frameLength == 0 {
                    eof = true
                }

            case .assetReader(let reader, let output):
                guard let sampleBuffer = output.copyNextSampleBuffer() else {
                    eof = true
                    if reader.status == .failed {
                        throw TranscriberError.unreadableAudio(reader.error?.localizedDescription ?? "Reader failed.")
                    }
                    return
                }
                guard let block = CMSampleBufferGetDataBuffer(sampleBuffer) else { return }
                var length = 0
                var dataPtr: UnsafeMutablePointer<CChar>?
                guard CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil,
                                                  totalLengthOut: &length, dataPointerOut: &dataPtr) == kCMBlockBufferNoErr,
                      let dataPtr, length >= MemoryLayout<Float>.size else { return }
                let count = length / MemoryLayout<Float>.size
                dataPtr.withMemoryRebound(to: Float.self, capacity: count) { floatPtr in
                    pending.append(contentsOf: UnsafeBufferPointer(start: floatPtr, count: count))
                }
            }
        }
    }

    /// Loads any macOS-supported audio or video container as 16 kHz mono Float32
    /// samples via `Streaming16kMonoReader`, checking cancellation on every chunk.
    static func load16kMonoSamples(from url: URL) async throws -> [Float] {
        let reader = try await Streaming16kMonoReader.open(url: url)
        defer { reader.close() }
        var output: [Float] = []
        let chunkSize = 16_000 * 15
        while true {
            try Task.checkCancellation()
            let chunk = try reader.readSamples(upTo: chunkSize)
            if chunk.isEmpty { break }
            output.append(contentsOf: chunk)
        }
        return output
    }
}

/// Streams a remote Core ML model artifact straight to disk via
/// `URLSessionDownloadTask` (full network throughput, ~0% CPU, automatic
/// Hugging Face 302/307 CDN redirect handling, and immediate cancellation).
final class ModelFileDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    enum DownloadError: LocalizedError {
        case httpStatus(Int, String)
        case incomplete(String)

        var errorDescription: String? {
            switch self {
            case .httpStatus(let code, let path):
                return "HTTP \(code) for \(path)"
            case .incomplete(let path):
                return "Incomplete transfer for \(path)"
            }
        }
    }

    private let destination: URL
    private let label: String
    private let minExpectedBytes: Int64
    private let onBytes: @Sendable (Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Int64, Error>?
    private var movedBytes: Int64?
    private var moveError: Error?
    private var activeTask: URLSessionDownloadTask?
    private var session: URLSession?
    private var cancelled = false
    private var lastProgressReport = Date.distantPast

    private init(destination: URL,
                 label: String,
                 minExpectedBytes: Int64,
                 onBytes: @escaping @Sendable (Int64) -> Void) {
        self.destination = destination
        self.label = label
        self.minExpectedBytes = minExpectedBytes
        self.onBytes = onBytes
    }

    static func download(from url: URL,
                         to destination: URL,
                         label: String,
                         minExpectedBytes: Int64,
                         onBytes: @escaping @Sendable (Int64) -> Void) async throws -> Int64 {
        try Task.checkCancellation()
        let downloader = ModelFileDownloader(
            destination: destination,
            label: label,
            minExpectedBytes: minExpectedBytes,
            onBytes: onBytes
        )
        return try await withTaskCancellationHandler {
            try await downloader.run(url: url)
        } onCancel: {
            downloader.cancel()
        }
    }

    private func run(url: URL) async throws -> Int64 {
        try await withCheckedThrowingContinuation { cont in
            lock.lock()
            if cancelled {
                lock.unlock()
                cont.resume(throwing: CancellationError())
                return
            }
            continuation = cont
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 60
            config.timeoutIntervalForResource = 3600
            let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            self.session = session
            var request = URLRequest(url: url)
            request.setValue("Vorssaint/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
            let task = session.downloadTask(with: request)
            self.activeTask = task
            lock.unlock()
            task.resume()
        }
    }

    private func cancel() {
        lock.lock()
        cancelled = true
        let task = activeTask
        let session = self.session
        lock.unlock()
        task?.cancel()
        session?.invalidateAndCancel()
    }

    private func finish(_ result: Result<Int64, Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        let session = self.session
        self.session = nil
        self.activeTask = nil
        lock.unlock()
        session?.finishTasksAndInvalidate()
        cont?.resume(with: result)
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        let now = Date()
        lock.lock()
        let shouldReport = now.timeIntervalSince(lastProgressReport) >= 0.12
        if shouldReport { lastProgressReport = now }
        lock.unlock()
        if shouldReport {
            onBytes(totalBytesWritten)
        }
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            lock.lock()
            moveError = DownloadError.httpStatus(http.statusCode, label)
            lock.unlock()
            return
        }
        let fm = FileManager.default
        do {
            let attrs = try fm.attributesOfItem(atPath: location.path)
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard size >= minExpectedBytes else {
                throw DownloadError.incomplete(label)
            }
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            let staging = destination.appendingPathExtension("download-\(UUID().uuidString)")
            try? fm.removeItem(at: staging)
            try fm.moveItem(at: location, to: staging)
            if fm.fileExists(atPath: destination.path) {
                _ = try fm.replaceItemAt(destination, withItemAt: staging)
            } else {
                try fm.moveItem(at: staging, to: destination)
            }
            lock.lock()
            movedBytes = size
            lock.unlock()
        } catch {
            lock.lock()
            moveError = error
            lock.unlock()
        }
    }

    func urlSession(_ session: URLSession,
                    task: URLSessionTask,
                    didCompleteWithError error: Error?) {
        lock.lock()
        let wasCancelled = cancelled
        let err = moveError
        let bytes = movedBytes
        lock.unlock()

        if wasCancelled {
            finish(.failure(CancellationError()))
            return
        }
        if let error {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled {
                finish(.failure(CancellationError()))
            } else {
                finish(.failure(error))
            }
            return
        }
        if let err {
            finish(.failure(err))
            return
        }
        if let bytes {
            finish(.success(bytes))
        } else {
            finish(.failure(DownloadError.incomplete(label)))
        }
    }
}
