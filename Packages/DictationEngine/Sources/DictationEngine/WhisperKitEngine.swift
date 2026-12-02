// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import WhisperKit

/// WhisperKit-backed speech engine. Owns model download/load and a live
/// `AudioStreamTranscriber` for push-to-talk sessions.
public final class WhisperKitEngine: SpeechTranscriber, @unchecked Sendable {
    public private(set) var modelState: SpeechModelState = .unloaded {
        didSet { onModelStateChange?(modelState) }
    }
    public var onModelStateChange: (@Sendable (SpeechModelState) -> Void)?
    public var onPartialText: (@Sendable (String) -> Void)?

    private var pipe: WhisperKit?
    private var stream: AudioStreamTranscriber?
    private var streamTask: Task<Void, Never>?
    private let textBox = TextBox()

    public init() {}

    public func prepare(variant: SpeechModelVariant, downloadBase: URL, download: Bool) async throws {
        await unload()

        try FileManager.default.createDirectory(at: downloadBase, withIntermediateDirectories: true)

        var modelFolder: URL?
        if download {
            modelState = .downloading(progress: 0)
            do {
                // WhisperKit fires progress extremely often; only forward coarse
                // updates so the parent app is not flooded over the JSON pipe.
                let progressGate = ProgressGate(step: 0.01)
                modelFolder = try await WhisperKit.download(
                    variant: variant.whisperKitName,
                    downloadBase: downloadBase,
                    useBackgroundSession: false
                ) { [weak self] progress in
                    let fraction = progress.fractionCompleted
                    guard progressGate.shouldEmit(fraction) else { return }
                    self?.modelState = .downloading(progress: fraction)
                }
                modelState = .downloaded
            } catch {
                modelState = .failed(error.localizedDescription)
                throw SpeechTranscriberError.engine(error.localizedDescription)
            }
        } else if let existing = Self.findLocalModel(variant: variant, under: downloadBase) {
            modelFolder = existing
        } else {
            modelState = .failed(SpeechTranscriberError.modelMissing.localizedDescription)
            throw SpeechTranscriberError.modelMissing
        }

        guard let modelFolder else {
            modelState = .failed(SpeechTranscriberError.modelMissing.localizedDescription)
            throw SpeechTranscriberError.modelMissing
        }

        modelState = .loading
        do {
            // Skip WhisperKit's compile-time prewarm here — it pegs ANE/Metal
            // right after a download and makes the whole Mac feel stuck. The
            // first dictation session pays a short warm-up instead.
            let config = WhisperKitConfig(
                downloadBase: downloadBase,
                modelFolder: modelFolder.path,
                computeOptions: ModelComputeOptions(),
                verbose: false,
                logLevel: .none,
                prewarm: false,
                load: true,
                download: false
            )
            let kit = try await WhisperKit(config)
            pipe = kit
            modelState = .ready
        } catch {
            modelState = .failed(error.localizedDescription)
            throw SpeechTranscriberError.engine(error.localizedDescription)
        }
    }

    public func startStreaming(language: SpeechLanguagePreference) async throws {
        guard case .ready = modelState, let pipe else {
            throw SpeechTranscriberError.notReady
        }
        guard stream == nil else { throw SpeechTranscriberError.alreadyStreaming }

        guard let tokenizer = pipe.tokenizer else {
            throw SpeechTranscriberError.engine("Tokenizer is not loaded.")
        }

        var options = DecodingOptions()
        options.task = .transcribe
        options.usePrefillPrompt = true
        options.withoutTimestamps = true
        options.skipSpecialTokens = true
        if language.detectLanguage || language.code == nil {
            options.language = nil
            options.detectLanguage = true
        } else {
            options.language = language.code
            options.detectLanguage = false
        }

        let box = textBox
        let partial = onPartialText
        let transcriber = AudioStreamTranscriber(
            audioEncoder: pipe.audioEncoder,
            featureExtractor: pipe.featureExtractor,
            segmentSeeker: pipe.segmentSeeker,
            textDecoder: pipe.textDecoder,
            tokenizer: tokenizer,
            audioProcessor: pipe.audioProcessor,
            decodingOptions: options,
            requiredSegmentsForConfirmation: 2,
            useVAD: true,
            stateChangeCallback: { _, newState in
                let text = Self.displayText(from: newState)
                Task { await box.set(text) }
                partial?(text)
            }
        )
        stream = transcriber
        await textBox.set("")

        streamTask = Task {
            do {
                try await transcriber.startStreamTranscription()
            } catch {
                // Permission denial returns without throwing; other failures stop the stream.
            }
        }
    }

    public func stopAndFinalize() async -> String {
        if let stream {
            await stream.stopStreamTranscription()
        }
        streamTask?.cancel()
        streamTask = nil
        stream = nil

        let text = await textBox.take()
        return Self.cleanedTranscript(text)
    }

    public func unload() async {
        _ = await stopAndFinalize()
        pipe = nil
        if modelState != .unloaded {
            modelState = .unloaded
        }
    }

    // MARK: - Helpers

    private static func displayText(from state: AudioStreamTranscriber.State) -> String {
        let confirmed = state.confirmedSegments.map(\.text).joined(separator: " ")
        let unconfirmed = state.unconfirmedSegments.map(\.text).joined(separator: " ")
        let current = state.currentText
        let parts = [confirmed, unconfirmed, current]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "Waiting for speech..." }
        return parts.joined(separator: " ")
    }

    private static func cleanedTranscript(_ text: String) -> String {
        text
            .replacingOccurrences(of: "Waiting for speech...", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Locates a previously downloaded variant folder under the Hugging Face
    /// hub layout WhisperKit uses (`models/argmaxinc/whisperkit-coreml/...`).
    public static func findLocalModel(variant: SpeechModelVariant, under downloadBase: URL) -> URL? {
        let fm = FileManager.default
        let token = variant.whisperKitName.lowercased()
        let candidates = [
            downloadBase
                .appendingPathComponent("models")
                .appendingPathComponent("argmaxinc")
                .appendingPathComponent("whisperkit-coreml"),
            downloadBase,
        ]
        for root in candidates {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) else { continue }
            for case let url as URL in enumerator {
                let name = url.lastPathComponent.lowercased()
                if name.hasSuffix(".mlmodelc") || name == "tokenizer" {
                    enumerator.skipDescendants()
                    continue
                }
                guard Self.folder(name, matches: token) else { continue }
                let config = url.appendingPathComponent("config.json")
                if fm.fileExists(atPath: config.path) {
                    return url
                }
                enumerator.skipDescendants()
            }
        }
        return nil
    }

    public static func isModelDownloaded(variant: SpeechModelVariant, under downloadBase: URL) -> Bool {
        findLocalModel(variant: variant, under: downloadBase) != nil
    }

    /// Matches WhisperKit download folder names without confusing `tiny` with
    /// `tiny.en`, or short names with longer large-v3 builds.
    static func folder(_ name: String, matches token: String) -> Bool {
        guard name.contains(token) else { return false }
        if token.hasSuffix(".en") {
            return name.contains("whisper-\(token)")
                || name.hasSuffix("-\(token)")
                || name.hasSuffix(token)
        }
        if token.contains("-") || token.contains("_") {
            return true
        }
        if name.contains("\(token).en") { return false }
        return name.contains("whisper-\(token)") || name.hasSuffix("-\(token)")
    }
}

private actor TextBox {
    private var value = ""

    func set(_ text: String) { value = text }

    func take() -> String {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        value = ""
        return text
    }
}

/// Thread-safe gate so download progress only emits when it moves enough.
private final class ProgressGate: @unchecked Sendable {
    private let lock = NSLock()
    private let step: Double
    private var last: Double = -1

    init(step: Double) {
        self.step = step
    }

    func shouldEmit(_ value: Double) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if last < 0 || value >= 1 || abs(value - last) >= step {
            last = value
            return true
        }
        return false
    }
}
