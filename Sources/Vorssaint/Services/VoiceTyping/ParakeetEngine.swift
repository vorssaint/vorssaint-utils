// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Combine
#if canImport(FluidAudio)
import FluidAudio
#endif

/// Voice Typing's speech recognizer: NVIDIA Parakeet TDT 0.6B v2 (CC-BY-4.0), run on the
/// Neural Engine by FluidAudio. The model (about 450 MB) downloads only when the person asks,
/// into Vorssaint's own folder, and stays loaded only while Voice Typing can use it.
@MainActor
final class ParakeetEngine: ObservableObject {
    static let shared = ParakeetEngine()

    enum State: Equatable {
        case unsupported        // a build without FluidAudio
        case notDownloaded
        case downloading(Double)
        case downloaded         // on disk, not in memory
        case loading
        case ready
        case failed
    }

    @Published private(set) var state: State = .unsupported

    #if canImport(FluidAudio)
    private var manager: AsrManager?
    /// Silero voice detector (a few MB), which tells when speech starts and ends.
    private(set) var detector: VadManager?
    private var work: Task<Void, Never>?
    #endif

    private init() {
        #if canImport(FluidAudio)
        state = isDownloaded ? .downloaded : .notDownloaded
        #endif
    }

    #if canImport(FluidAudio)
    /// `~/Library/Application Support/<bundle id>/Models/parakeet-tdt-0.6b-v2-coreml`.
    private var modelDirectory: URL? {
        PrivateFileStore.containerURL?
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(AsrModels.defaultCacheDirectory(for: .v2).lastPathComponent, isDirectory: true)
    }

    /// The voice detector adds its own "Models" folder, so it gets the folder above ours.
    private static func detectorBase(for directory: URL) -> URL {
        directory.deletingLastPathComponent().deletingLastPathComponent()
    }

    private var isDownloaded: Bool {
        modelDirectory.map { AsrModels.modelsExist(at: $0, version: .v2) } ?? false
    }
    #endif

    /// Downloads the model, then loads it. Asked for by the person in Settings.
    func download() {
        #if canImport(FluidAudio)
        guard work == nil, manager == nil, let directory = modelDirectory else { return }
        PrivateFileStore.createDirectory(at: directory.deletingLastPathComponent())
        state = .downloading(0)
        work = Task { [weak self] in
            do {
                _ = try await VadManager(modelDirectory: Self.detectorBase(for: directory))
                _ = try await AsrModels.download(to: directory, version: .v2) { progress in
                    let fraction = progress.fractionCompleted
                    Task { @MainActor in
                        guard let self, case .downloading = self.state else { return }
                        self.state = .downloading(fraction)
                    }
                }
                guard let self else { return }
                self.work = nil
                self.state = .downloaded
                self.load()
            } catch {
                self?.work = nil
                self?.state = .failed
            }
        }
        #endif
    }

    /// Loads a downloaded model into memory. The first load prepares it for the Neural Engine,
    /// which can take about 20 seconds; later loads are quick.
    func load() {
        #if canImport(FluidAudio)
        guard work == nil, manager == nil, isDownloaded, let directory = modelDirectory else { return }
        state = .loading
        work = Task { [weak self] in
            do {
                let models = try await AsrModels.load(from: directory, version: .v2)
                let manager = AsrManager(config: .default)
                try await manager.loadModels(models)
                let detector = try await VadManager(modelDirectory: Self.detectorBase(for: directory))
                guard let self, !Task.isCancelled else { return }
                self.manager = manager
                self.detector = detector
                self.work = nil
                self.state = .ready
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.work = nil
                self.state = .failed
            }
        }
        #endif
    }

    /// Frees the memory (about 800 MB at peak) when Voice Typing no longer needs it.
    func unload() {
        #if canImport(FluidAudio)
        if case .downloading = state { return }  // a download the person started finishes
        work?.cancel()
        work = nil
        manager = nil
        detector = nil
        state = isDownloaded ? .downloaded : .notDownloaded
        #endif
    }

    func deleteModel() {
        #if canImport(FluidAudio)
        work?.cancel()
        work = nil
        manager = nil
        detector = nil
        // Both models live in the Models folder: Parakeet and the voice detector.
        if let directory = modelDirectory { try? FileManager.default.removeItem(at: directory.deletingLastPathComponent()) }
        state = .notDownloaded
        #endif
    }

    /// The utterance's recorded audio as text, or nil when the model is not ready (the caller
    /// then uses Apple's recognizer).
    func transcribe(_ buffers: [AVAudioPCMBuffer]) async -> String? {
        #if canImport(FluidAudio)
        guard let manager, !buffers.isEmpty else { return nil }
        let converter = AudioConverter()
        var samples: [Float] = []
        for buffer in buffers {
            guard let converted = try? converter.resampleBuffer(buffer) else { return nil }
            samples += converted
        }
        // Parakeet refuses very short audio; a short utterance ("send it") is padded with silence.
        let minimum = ASRConstants.minimumRequiredSamples(forSampleRate: 16_000)
        if samples.count < minimum { samples += [Float](repeating: 0, count: minimum - samples.count) }
        var decoder = TdtDecoderState.make()
        guard let result = try? await manager.transcribe(samples, decoderState: &decoder) else { return nil }
        return result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        #else
        return nil
        #endif
    }
}

#if canImport(FluidAudio)
/// One listening session's voice detection: microphone audio in (on the tap's thread),
/// "speech started" (true) and "speech ended" (false) out, on the main actor.
final class SpeechDetectorSession: @unchecked Sendable {
    private let feed: AsyncStream<[Float]>.Continuation
    private let task: Task<Void, Never>
    private let converter = AudioConverter()

    init(detector: VadManager, silence: TimeInterval, onSpeech: @escaping @MainActor (Bool) -> Void) {
        let (stream, feed) = AsyncStream.makeStream(of: [Float].self)
        self.feed = feed
        task = Task.detached {
            var state = await detector.makeStreamState()
            var pending: [Float] = []
            let config = VadSegmentationConfig(minSilenceDuration: silence)
            for await samples in stream {
                pending += samples
                while pending.count >= VadManager.chunkSize {
                    let chunk = Array(pending.prefix(VadManager.chunkSize))
                    pending.removeFirst(VadManager.chunkSize)
                    guard let result = try? await detector.processStreamingChunk(chunk, state: state, config: config)
                    else { continue }
                    state = result.state
                    if let event = result.event { await onSpeech(event.kind == .speechStart) }
                }
            }
        }
    }

    /// Called from the audio tap's thread.
    func append(_ buffer: AVAudioPCMBuffer) {
        if let samples = try? converter.resampleBuffer(buffer) { feed.yield(samples) }
    }

    func stop() {
        feed.finish()
        task.cancel()
    }
}
#endif
