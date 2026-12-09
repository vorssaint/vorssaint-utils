// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import AVFoundation
import Foundation
import NaturalLanguage
import UniformTypeIdentifiers

/// Coordinates standalone drag-and-drop audio transcription, automatic
/// post-meeting transcription, optional on-device summarization with a custom
/// prompt, and system-wide voice dictation using NVIDIA Parakeet Unified
/// English 0.6B on Apple Core ML.
final class AudioTranscriptionService: ObservableObject, @unchecked Sendable {
    static let shared = AudioTranscriptionService()

    struct RecentTranscript: Identifiable, Equatable {
        let id: String
        let title: String
        let sourceURL: URL
        let savedTranscriptURL: URL?
        let text: String
        let summary: String?
        let savedSummaryURL: URL?
        let createdAt: Date
        let durationSeconds: Double
    }

    @Published private(set) var modelReady = false
    @Published private(set) var modelDiskBytes: Int64 = 0
    @Published private(set) var isDownloadingModel = false
    @Published private(set) var downloadProgress: Double = 0
    @Published private(set) var downloadBytesDone: Int64 = 0
    @Published private(set) var downloadBytesTotal: Int64 = AudioTranscriptionSupport.totalExpectedModelBytes

    // Fast Hebrew Parakeet TDT model (dm15/parakeet-tdt-0.6b-hebrew v4 Core ML INT8)
    @Published private(set) var hebrewParakeetModelReady = false
    @Published private(set) var hebrewParakeetModelDiskBytes: Int64 = 0

    // Hebrew specialist model (ivrit.ai Whisper Large v3 Turbo Core ML)
    @Published private(set) var ivritModelReady = false
    @Published private(set) var ivritModelDiskBytes: Int64 = 0
    @Published private(set) var isDownloadingIvritModel = false
    @Published private(set) var ivritDownloadProgress: Double = 0
    @Published private(set) var lastDetectedLanguageCode: String?

    @Published private(set) var isTranscribing = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var currentFileName: String?
    @Published private(set) var transcriptText = ""
    @Published private(set) var segments: [AudioTranscriptionSupport.TranscriptSegment] = []
    @Published private(set) var lastDurationSeconds: Double = 0
    @Published private(set) var lastProcessingSeconds: Double = 0
    @Published private(set) var lastSourceURL: URL?
    @Published private(set) var lastSavedTranscriptURL: URL?
    @Published private(set) var errorMessage: String?
    @Published private(set) var recentTranscripts: [RecentTranscript] = []

    // Summary state
    @Published private(set) var summaryText = ""
    @Published private(set) var isSummarizing = false
    @Published private(set) var summaryUsedOnDeviceLLM = false
    @Published private(set) var summaryProviderName: String?
    @Published private(set) var lastSavedSummaryURL: URL?

    // System-wide dictation state
    @Published private(set) var isDictating = false
    @Published private(set) var dictationLevel: Float = 0
    @Published private(set) var dictationElapsedSeconds = 0
    @Published private(set) var dictationShortcutRegistrationFailed = false

    private let engine = ParakeetCoreMLTranscriber(flavor: .englishUnified)
    private let hebrewParakeetEngine = ParakeetCoreMLTranscriber(flavor: .hebrewTDT)
    private let ivritEngine = WhisperCoreMLTranscriber()
    private let dictationHotkey = QuickToolHotkey(id: 82)
    private let dictationRecorder = AudioDictationRecorder()
    private var downloadTask: Task<Void, Never>?
    private var ivritDownloadTask: Task<Void, Never>?
    private var transcribeTask: Task<Void, Never>?
    private var dictationPreviewTask: Task<Void, Never>?
    private var summaryTask: Task<Void, Never>?
    private struct DictationFocusTarget {
        let appPID: pid_t?
        let focusedElement: AXUIElement?
    }

    private var dictationTimer: Timer?
    private var dictationStartedAt: Date?
    private var dictationGate = AudioTranscriptionSupport.DictationStartGate()
    private var dictationTriggerResolver = AudioTranscriptionSupport.DictationTriggerResolver()
    private var didRequestDictationAccessibility = false
    private var dictationEscapeGlobalMonitor: Any?
    private var dictationEscapeLocalMonitor: Any?
    private var pendingDropURL: URL?

    private init() {
        dictationHotkey.onPress = { [weak self] in
            self?.handleDictationHotkeyPressed()
        }
        dictationHotkey.onRelease = { [weak self] in
            self?.handleDictationHotkeyReleased()
        }
        refreshModelStatus()
    }

    func syncWithPreferences() {
        refreshModelStatus()
        let available = AppFeature.audioTranscription.isAvailable
        let enabled = available
            && UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionDictationEnabled)
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.audioTranscriptionDictationShortcut,
                                            fallback: .voiceDictationDefault)
        dictationShortcutRegistrationFailed = !dictationHotkey.sync(
            enabled: enabled,
            shortcut: shortcut,
            storageKey: DefaultsKey.audioTranscriptionDictationShortcut
        )
        if !available || !enabled {
            dictationGate.invalidatePending()
            dictationTriggerResolver.reset()
        }
        if !available, isDictating {
            cancelDictation(showFeedback: false)
        }
        if !dictationCursorIndicatorEnabled {
            DictationCursorIndicator.shared.hideImmediately()
        }
    }

    var summaryEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionSummaryEnabled)
    }

    var summaryPrompt: String {
        AudioTranscriptionSupport.resolvedSummaryPrompt(
            UserDefaults.standard.string(forKey: DefaultsKey.audioTranscriptionSummaryPrompt)
        )
    }

    var summaryProvider: SummaryInferenceProvider {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.audioTranscriptionSummaryProvider) ?? ""
        return SummaryInferenceProvider(rawValue: raw) ?? .auto
    }

    var summaryModel: String {
        UserDefaults.standard.string(forKey: DefaultsKey.audioTranscriptionSummaryModel) ?? ""
    }

    var dictationTriggerMode: DictationTriggerMode {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.audioTranscriptionDictationMode) ?? ""
        return DictationTriggerMode(rawValue: raw) ?? .toggle
    }

    var dictationCursorIndicatorEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionDictationCursorIndicator)
    }

    var modelDirectory: URL {
        AudioTranscriptionSupport.defaultModelDirectory()
    }

    var hebrewParakeetModelDirectory: URL {
        AudioTranscriptionSupport.defaultHebrewParakeetModelDirectory()
    }

    var ivritModelDirectory: URL {
        AudioTranscriptionSupport.defaultIvritModelDirectory()
    }

    var computeMode: ParakeetComputeMode {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.audioTranscriptionComputeMode) ?? ""
        return ParakeetComputeMode(rawValue: raw) ?? .auto
    }

    var modelChoice: TranscriptionModelChoice {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.audioTranscriptionModelChoice) ?? ""
        return TranscriptionModelChoice(rawValue: raw) ?? .auto
    }

    var activeModelReady: Bool {
        switch modelChoice {
        case .parakeetEnglish: return modelReady
        case .parakeetHebrew: return hebrewParakeetModelReady
        case .ivritHebrew: return ivritModelReady
        case .auto: return modelReady || hebrewParakeetModelReady || ivritModelReady
        }
    }

    var isDownloadingActiveModel: Bool {
        isDownloadingModel || isDownloadingIvritModel
    }

    func refreshModelStatus() {
        let dir = modelDirectory
        modelReady = AudioTranscriptionSupport.isModelDirectoryReady(dir)
        modelDiskBytes = AudioTranscriptionSupport.directorySizeBytes(dir)
        let hebrewDir = hebrewParakeetModelDirectory
        hebrewParakeetModelReady = AudioTranscriptionSupport.isHebrewParakeetModelDirectoryReady(hebrewDir)
        hebrewParakeetModelDiskBytes = AudioTranscriptionSupport.hebrewParakeetDirectorySizeBytes(hebrewDir)
        let ivritDir = ivritModelDirectory
        ivritModelReady = AudioTranscriptionSupport.isIvritModelDirectoryReady(ivritDir)
        ivritModelDiskBytes = AudioTranscriptionSupport.ivritDirectorySizeBytes(ivritDir)
    }

    func deleteHebrewParakeetModel() {
        cancelTranscription()
        dictationPreviewTask?.cancel()
        dictationPreviewTask = nil
        dictationGate.invalidatePending()
        hebrewParakeetEngine.evictCache()
        try? FileManager.default.removeItem(at: hebrewParakeetModelDirectory)
        refreshModelStatus()
    }

    func downloadIvritModel(thenTranscribe url: URL? = nil) {
        if let url { pendingDropURL = url }
        guard !isDownloadingIvritModel else { return }
        errorMessage = nil
        isDownloadingIvritModel = true
        ivritDownloadProgress = 0

        let dir = ivritModelDirectory
        ivritDownloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await WhisperCoreMLTranscriber.downloadModel(to: dir) { frac, _, _ in
                    DispatchQueue.main.async {
                        self.ivritDownloadProgress = frac
                    }
                }
                await MainActor.run {
                    self.isDownloadingIvritModel = false
                    self.ivritDownloadTask = nil
                    self.refreshModelStatus()
                    let mStrings = FeatureStrings.transcriptionModels(L10n.shared.language)
                    QuickToolHUD.show(icon: "checkmark.circle", message: mStrings.ivritModelReadyHUD)
                    if let queued = self.pendingDropURL {
                        self.pendingDropURL = nil
                        self.transcribeFile(queued)
                    } else if let pendingToken = self.dictationGate.pendingToken {
                        self.resumePendingDictation(token: pendingToken)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isDownloadingIvritModel = false
                    self.ivritDownloadTask = nil
                    self.pendingDropURL = nil
                    self.dictationGate.invalidatePending()
                    self.refreshModelStatus()
                }
            } catch WhisperCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isDownloadingIvritModel = false
                    self.ivritDownloadTask = nil
                    self.pendingDropURL = nil
                    self.dictationGate.invalidatePending()
                    self.refreshModelStatus()
                }
            } catch {
                await MainActor.run {
                    self.isDownloadingIvritModel = false
                    self.ivritDownloadTask = nil
                    self.pendingDropURL = nil
                    self.dictationGate.invalidatePending()
                    self.errorMessage = error.localizedDescription
                    self.refreshModelStatus()
                }
            }
        }
    }

    func cancelIvritDownload() {
        ivritDownloadTask?.cancel()
        ivritDownloadTask = nil
        pendingDropURL = nil
        dictationGate.invalidatePending()
        isDownloadingIvritModel = false
        refreshModelStatus()
    }

    func deleteIvritModel() {
        cancelIvritDownload()
        cancelTranscription()
        dictationGate.invalidatePending()
        ivritEngine.evictCache()
        try? FileManager.default.removeItem(at: ivritModelDirectory)
        refreshModelStatus()
    }

    /// Streams an audio file through bounded 15–30 second windows (keeping peak
    /// audio memory under ~2 MB even for multi-hour recordings) and checks for
    /// cancellation during both decoding and inference.
    private func transcribeRoutedFile(_ url: URL,
                                      choice: TranscriptionModelChoice,
                                      computeMode: ParakeetComputeMode,
                                      speaker: String?,
                                      progress: (@Sendable (Double) -> Void)?) async throws
        -> (result: ParakeetCoreMLTranscriber.TranscriptionResult, detectedLanguage: String?) {
        let parakeetDir = modelDirectory
        let hebrewParakeetDir = hebrewParakeetModelDirectory
        let ivritDir = ivritModelDirectory
        let parakeetOK = AudioTranscriptionSupport.isModelDirectoryReady(parakeetDir)
        let hebrewParakeetOK = AudioTranscriptionSupport.isHebrewParakeetModelDirectoryReady(hebrewParakeetDir)
        let ivritOK = AudioTranscriptionSupport.isIvritModelDirectoryReady(ivritDir)

        if choice == .auto, parakeetOK, (hebrewParakeetOK || ivritOK) {
            let wallStart = Date()
            let sr = AudioTranscriptionSupport.sampleRate
            let reader = try await ParakeetCoreMLTranscriber.Streaming16kMonoReader.open(url: url)
            defer { reader.close() }
            let estimatedTotalSamples = max(1, Int(reader.totalDurationSeconds * sr))
            let blockSamples = AudioTranscriptionSupport.whisperWindowSamples // 30 s @ 16 kHz (~1.9 MB)

            var allSegments: [AudioTranscriptionSupport.TranscriptSegment] = []
            var detectedCodes: [String] = []
            var totalSamplesRead = 0
            progress?(0)

            while true {
                try Task.checkCancellation()
                let blockStartSec = Double(totalSamplesRead) / sr
                let slice = try reader.readSamples(upTo: blockSamples)
                if slice.isEmpty { break }
                totalSamplesRead += slice.count

                let denom = max(estimatedTotalSamples, totalSamplesRead)
                let blockStartFrac = Double(totalSamplesRead - slice.count) / Double(max(1, denom))
                let blockSpanFrac = Double(slice.count) / Double(max(1, denom))
                let blockProgress: (@Sendable (Double) -> Void)? = progress.map { cb in
                    { @Sendable frac in cb(min(0.99, blockStartFrac + frac * blockSpanFrac)) }
                }

                let routed = try await transcribeRoutedSamples(
                    slice,
                    choice: .auto,
                    computeMode: computeMode,
                    speaker: speaker,
                    progress: blockProgress
                )
                if !routed.result.segments.isEmpty {
                    let shifted = AudioTranscriptionSupport.shiftSegments(routed.result.segments, by: blockStartSec)
                    allSegments.append(contentsOf: shifted)
                }
                if let lang = routed.detectedLanguage {
                    if lang == "mixed" {
                        detectedCodes.append(contentsOf: ["en", "he"])
                    } else {
                        detectedCodes.append(lang)
                    }
                }
            }

            guard totalSamplesRead > 0 else { throw ParakeetCoreMLTranscriber.TranscriberError.emptyAudio }
            progress?(1.0)
            allSegments.sort { $0.startSeconds < $1.startSeconds }
            return (
                ParakeetCoreMLTranscriber.TranscriptionResult(
                    segments: allSegments,
                    audioDurationSeconds: Double(totalSamplesRead) / sr,
                    elapsedSeconds: Date().timeIntervalSince(wallStart)
                ),
                AudioTranscriptionSupport.summarizeDetectedLanguages(detectedCodes)
            )
        }

        let detectedCode: String? = switch choice {
        case .ivritHebrew, .parakeetHebrew: "he"
        case .parakeetEnglish: "en"
        case .auto: nil
        }
        let resolved = AudioTranscriptionSupport.routeModel(
            choice: choice,
            detectedLanguage: detectedCode,
            confidence: detectedCode == nil ? 0 : 1.0,
            parakeetReady: parakeetOK,
            ivritReady: ivritOK,
            parakeetHebrewReady: hebrewParakeetOK
        )

        switch resolved {
        case .parakeetHebrew:
            let res = try await hebrewParakeetEngine.transcribe(
                audioURL: url,
                modelDirectory: hebrewParakeetDir,
                computeMode: computeMode,
                speaker: speaker,
                progress: progress
            )
            return (res, detectedCode ?? "he")
        case .ivritHebrew:
            let res = try await ivritEngine.transcribe(
                audioURL: url,
                modelDirectory: ivritDir,
                computeMode: computeMode,
                languageTokenID: AudioTranscriptionSupport.whisperHebrewToken,
                speaker: speaker,
                progress: progress
            )
            return (res, detectedCode ?? "he")
        case .parakeetEnglish:
            let res = try await engine.transcribe(
                audioURL: url,
                modelDirectory: parakeetDir,
                computeMode: computeMode,
                speaker: speaker,
                progress: progress
            )
            return (res, detectedCode ?? "en")
        case nil:
            throw choice == .ivritHebrew
                ? WhisperCoreMLTranscriber.TranscriberError.modelNotDownloaded
                : ParakeetCoreMLTranscriber.TranscriberError.modelNotDownloaded
        }
    }

    /// Runs per-segment language detection (when in `.auto` mode with both
    /// English and Hebrew models installed) so bilingual ("Heblish") calls and
    /// dictation switch seamlessly. When Hebrew Parakeet TDT is installed,
    /// runs dual-Parakeet ANE inference directly (~175 ms total) with zero
    /// Whisper overhead and zero re-encoding.
    private func transcribeRoutedSamples(_ samples: [Float],
                                         choice: TranscriptionModelChoice,
                                         computeMode: ParakeetComputeMode,
                                         speaker: String?,
                                         progress: (@Sendable (Double) -> Void)?) async throws
        -> (result: ParakeetCoreMLTranscriber.TranscriptionResult, detectedLanguage: String?) {
        let parakeetDir = modelDirectory
        let hebrewParakeetDir = hebrewParakeetModelDirectory
        let ivritDir = ivritModelDirectory
        let parakeetOK = AudioTranscriptionSupport.isModelDirectoryReady(parakeetDir)
        let hebrewParakeetOK = AudioTranscriptionSupport.isHebrewParakeetModelDirectoryReady(hebrewParakeetDir)
        let ivritOK = AudioTranscriptionSupport.isIvritModelDirectoryReady(ivritDir)

        if choice == .auto, parakeetOK, (hebrewParakeetOK || ivritOK) {
            let wallStart = Date()
            let sr = AudioTranscriptionSupport.sampleRate
            let totalDuration = Double(samples.count) / sr
            let chunks = AudioTranscriptionSupport.languageRoutingChunks(in: samples)
            guard !chunks.isEmpty else {
                return (
                    ParakeetCoreMLTranscriber.TranscriptionResult(
                        segments: [],
                        audioDurationSeconds: totalDuration,
                        elapsedSeconds: Date().timeIntervalSince(wallStart)
                    ),
                    nil
                )
            }

            var allSegments: [AudioTranscriptionSupport.TranscriptSegment] = []
            var detectedCodes: [String] = []

            for (index, chunk) in chunks.enumerated() {
                try Task.checkCancellation()
                let lo = max(0, Int(chunk.startSec * sr))
                let hi = min(samples.count, Int(chunk.endSec * sr))
                guard hi - lo >= Int(sr * 0.2) else { continue }
                let slice = Array(samples[lo..<hi])

                let chunkCount = Double(max(1, chunks.count))
                let baseFrac = Double(index) / chunkCount
                let chunkProgress: (@Sendable (Double) -> Void)? = progress.map { cb in
                    { @Sendable frac in cb(min(1.0, baseFrac + frac / chunkCount)) }
                }

                let chunkResult: ParakeetCoreMLTranscriber.TranscriptionResult
                let usedCode: String

                if hebrewParakeetOK {
                    let dual = try await transcribeDualParakeetChunk(
                        samples: slice,
                        parakeetDir: parakeetDir,
                        hebrewParakeetDir: hebrewParakeetDir,
                        computeMode: computeMode,
                        speaker: speaker,
                        progress: chunkProgress
                    )
                    chunkResult = dual.result
                    usedCode = dual.detectedLanguage
                } else {
                    let probe = await detectSpokenLanguage(
                        samples: slice,
                        parakeetDir: parakeetDir,
                        ivritDir: ivritDir,
                        computeMode: computeMode
                    )
                    let resolved = AudioTranscriptionSupport.routeModel(
                        choice: .auto,
                        detectedLanguage: probe?.code,
                        confidence: probe?.confidence ?? 0,
                        parakeetReady: parakeetOK,
                        ivritReady: ivritOK,
                        parakeetHebrewReady: false
                    )
                    switch resolved {
                    case .ivritHebrew:
                        chunkResult = try await ivritEngine.transcribe(
                            samples: slice,
                            modelDirectory: ivritDir,
                            computeMode: computeMode,
                            languageTokenID: AudioTranscriptionSupport.whisperHebrewToken,
                            speaker: speaker,
                            progress: chunkProgress
                        )
                        usedCode = "he"
                    case .parakeetHebrew:
                        chunkResult = try await hebrewParakeetEngine.transcribe(
                            samples: slice,
                            modelDirectory: hebrewParakeetDir,
                            computeMode: computeMode,
                            speaker: speaker,
                            progress: chunkProgress
                        )
                        usedCode = "he"
                    case .parakeetEnglish, nil:
                        chunkResult = try await engine.transcribe(
                            samples: slice,
                            modelDirectory: parakeetDir,
                            computeMode: computeMode,
                            speaker: speaker,
                            progress: chunkProgress
                        )
                        usedCode = "en"
                    }
                }

                if !chunkResult.segments.isEmpty {
                    let shifted = AudioTranscriptionSupport.shiftSegments(chunkResult.segments, by: chunk.startSec)
                    allSegments.append(contentsOf: shifted)
                    detectedCodes.append(usedCode)
                }
            }

            allSegments.sort { $0.startSeconds < $1.startSeconds }
            let summaryLang = AudioTranscriptionSupport.summarizeDetectedLanguages(detectedCodes)
            return (
                ParakeetCoreMLTranscriber.TranscriptionResult(
                    segments: allSegments,
                    audioDurationSeconds: totalDuration,
                    elapsedSeconds: Date().timeIntervalSince(wallStart)
                ),
                summaryLang
            )
        }

        let detectedCode: String? = switch choice {
        case .ivritHebrew, .parakeetHebrew: "he"
        case .parakeetEnglish: "en"
        case .auto: nil
        }
        let resolved = AudioTranscriptionSupport.routeModel(
            choice: choice,
            detectedLanguage: detectedCode,
            confidence: detectedCode == nil ? 0 : 1.0,
            parakeetReady: parakeetOK,
            ivritReady: ivritOK,
            parakeetHebrewReady: hebrewParakeetOK
        )

        switch resolved {
        case .parakeetHebrew:
            let res = try await hebrewParakeetEngine.transcribe(
                samples: samples,
                modelDirectory: hebrewParakeetDir,
                computeMode: computeMode,
                speaker: speaker,
                progress: progress
            )
            return (res, detectedCode ?? "he")
        case .ivritHebrew:
            let res = try await ivritEngine.transcribe(
                samples: samples,
                modelDirectory: ivritDir,
                computeMode: computeMode,
                languageTokenID: AudioTranscriptionSupport.whisperHebrewToken,
                speaker: speaker,
                progress: progress
            )
            return (res, detectedCode ?? "he")
        case .parakeetEnglish:
            let res = try await engine.transcribe(
                samples: samples,
                modelDirectory: parakeetDir,
                computeMode: computeMode,
                speaker: speaker,
                progress: progress
            )
            return (res, detectedCode ?? "en")
        case nil:
            throw choice == .ivritHebrew
                ? WhisperCoreMLTranscriber.TranscriberError.modelNotDownloaded
                : ParakeetCoreMLTranscriber.TranscriberError.modelNotDownloaded
        }
    }

    private func englishNLConfidence(for text: String) -> Double {
        let words = text.split(whereSeparator: { !$0.isLetter })
        guard !words.isEmpty else { return 0 }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        return recognizer.languageHypotheses(withMaximum: 3)[.english] ?? 0
    }

    /// Runs English Parakeet Unified and Hebrew Parakeet TDT on the same audio
    /// slice and returns whichever transcript scored higher, avoiding any
    /// second-pass re-encoding.
    private func transcribeDualParakeetChunk(
        samples: [Float],
        parakeetDir: URL,
        hebrewParakeetDir: URL,
        computeMode: ParakeetComputeMode,
        speaker: String?,
        progress: (@Sendable (Double) -> Void)?
    ) async throws -> (result: ParakeetCoreMLTranscriber.TranscriptionResult, detectedLanguage: String) {
        let heRes = try await hebrewParakeetEngine.transcribe(
            samples: samples,
            modelDirectory: hebrewParakeetDir,
            computeMode: computeMode,
            speaker: speaker,
            progress: progress.map { cb in { @Sendable f in cb(f * 0.5) } }
        )
        try Task.checkCancellation()
        let enRes = try await engine.transcribe(
            samples: samples,
            modelDirectory: parakeetDir,
            computeMode: computeMode,
            speaker: speaker,
            progress: progress.map { cb in { @Sendable f in cb(0.5 + f * 0.5) } }
        )

        let heText = AudioTranscriptionSupport.formatTranscript(segments: heRes.segments, includeTimestamps: false)
        let enText = AudioTranscriptionSupport.formatTranscript(segments: enRes.segments, includeTimestamps: false)
        let enNL = englishNLConfidence(for: enText)
        let decision = AudioTranscriptionSupport.resolveDualParakeetLanguage(
            englishText: enText,
            englishAvgProb: enRes.averageTokenProbability,
            englishNLConfidence: enNL,
            hebrewText: heText,
            hebrewAvgProb: heRes.averageTokenProbability
        )
        if decision.languageCode == "he" {
            return (heRes, "he")
        }
        return (enRes, "en")
    }

    /// Two-signal on-device language detector for bilingual English/Hebrew
    /// workflows: combines Whisper's acoustic language probability with a fast
    /// Parakeet English plausibility check (protecting against fine-tune head
    /// bias on English clips).
    private func detectSpokenLanguage(samples: [Float],
                                      parakeetDir: URL,
                                      ivritDir: URL,
                                      computeMode: ParakeetComputeMode) async -> (code: String, confidence: Double)? {
        let regions = AudioTranscriptionSupport.speechRegions(in: samples)
        let sr = AudioTranscriptionSupport.sampleRate
        let probeSlice: [Float]
        if let longest = regions.max(by: { ($0.endSec - $0.startSec) < ($1.endSec - $1.startSec) }) {
            let lo = max(0, Int(longest.startSec * sr))
            let hi = min(samples.count, min(lo + Int(15 * sr), Int(longest.endSec * sr)))
            probeSlice = hi > lo ? Array(samples[lo..<hi]) : Array(samples.prefix(Int(15 * sr)))
        } else {
            probeSlice = Array(samples.prefix(Int(15 * sr)))
        }
        guard probeSlice.count >= Int(sr * 0.4) else { return nil }

        let whisperProbe = try? await ivritEngine.detectLanguage(
            samples: probeSlice,
            modelDirectory: ivritDir,
            computeMode: computeMode
        )

        if let whisperProbe, whisperProbe.englishProbability >= 0.55 {
            return ("en", whisperProbe.englishProbability)
        }

        // Because a Hebrew-specialized Whisper fine-tune can lean toward `he`
        // even on clean English speech, verify English plausibility via a fast
        // (~0.09 s) Parakeet probe + NLLanguageRecognizer before routing to `he`.
        if let parakeetRes = try? await engine.transcribe(
            samples: probeSlice,
            modelDirectory: parakeetDir,
            computeMode: computeMode,
            speaker: nil,
            progress: nil
        ) {
            let text = AudioTranscriptionSupport.formatTranscript(
                segments: parakeetRes.segments,
                includeTimestamps: false
            )
            let words = text.split(whereSeparator: { !$0.isLetter })
            if words.count >= 4 {
                let recognizer = NLLanguageRecognizer()
                recognizer.processString(text)
                let enHyp = recognizer.languageHypotheses(withMaximum: 3)[.english] ?? 0
                if enHyp >= 0.85, (whisperProbe?.hebrewProbability ?? 0) < 0.85 {
                    return ("en", enHyp)
                }
            }
        }

        if let whisperProbe {
            return (whisperProbe.topLanguageCode, whisperProbe.topConfidence)
        }
        return nil
    }

    // MARK: - Model Lifecycle

    func downloadModel(thenTranscribe url: URL? = nil) {
        if let url { pendingDropURL = url }
        guard !isDownloadingModel else { return }
        errorMessage = nil
        isDownloadingModel = true
        downloadProgress = 0
        downloadBytesDone = 0
        downloadBytesTotal = AudioTranscriptionSupport.totalExpectedModelBytes

        let dir = modelDirectory
        downloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await ParakeetCoreMLTranscriber.downloadModel(to: dir) { frac, done, total in
                    DispatchQueue.main.async {
                        self.downloadProgress = frac
                        self.downloadBytesDone = done
                        self.downloadBytesTotal = total
                    }
                }
                await MainActor.run {
                    self.isDownloadingModel = false
                    self.downloadTask = nil
                    self.refreshModelStatus()
                    let strings = FeatureStrings.audioTranscription(L10n.shared.language)
                    QuickToolHUD.show(icon: "checkmark.circle", message: strings.modelReadyHUD)
                    if let queued = self.pendingDropURL {
                        self.pendingDropURL = nil
                        self.transcribeFile(queued)
                    } else if let pendingToken = self.dictationGate.pendingToken {
                        self.resumePendingDictation(token: pendingToken)
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isDownloadingModel = false
                    self.downloadTask = nil
                    self.pendingDropURL = nil
                    self.dictationGate.invalidatePending()
                    self.refreshModelStatus()
                }
            } catch ParakeetCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isDownloadingModel = false
                    self.downloadTask = nil
                    self.pendingDropURL = nil
                    self.dictationGate.invalidatePending()
                    self.refreshModelStatus()
                }
            } catch {
                await MainActor.run {
                    self.isDownloadingModel = false
                    self.downloadTask = nil
                    self.pendingDropURL = nil
                    self.dictationGate.invalidatePending()
                    self.errorMessage = error.localizedDescription
                    self.refreshModelStatus()
                }
            }
        }
    }

    func cancelDownload() {
        downloadTask?.cancel()
        downloadTask = nil
        pendingDropURL = nil
        dictationGate.invalidatePending()
        isDownloadingModel = false
        refreshModelStatus()
    }

    func deleteModel() {
        cancelDownload()
        cancelTranscription()
        dictationGate.invalidatePending()
        engine.evictCache()
        try? FileManager.default.removeItem(at: modelDirectory)
        refreshModelStatus()
    }

    // MARK: - Standalone Audio File Transcription

    func transcribeFile(_ url: URL) {
        let strings = FeatureStrings.audioTranscription(L10n.shared.language)
        guard AudioTranscriptionSupport.isSupportedAudioURL(url) else {
            errorMessage = strings.unsupportedFileError
            return
        }
        refreshModelStatus()
        if !activeModelReady {
            if modelChoice == .ivritHebrew {
                downloadIvritModel(thenTranscribe: url)
            } else if modelChoice == .parakeetHebrew {
                errorMessage = ParakeetCoreMLTranscriber.TranscriberError.modelNotDownloaded.localizedDescription
            } else {
                downloadModel(thenTranscribe: url)
            }
            return
        }

        transcribeTask?.cancel()
        summaryTask?.cancel()
        errorMessage = nil
        summaryText = ""
        lastSavedSummaryURL = nil
        lastDetectedLanguageCode = nil
        isTranscribing = true
        progress = 0
        currentFileName = url.lastPathComponent
        lastSourceURL = url
        lastSavedTranscriptURL = nil

        let choice = modelChoice
        let mode = computeMode
        let includeTimestamps = UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionIncludeTimestamps)
        let saveBeside = UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionSaveBesideAudio)

        transcribeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routed = try await self.transcribeRoutedFile(
                    url,
                    choice: choice,
                    computeMode: mode,
                    speaker: nil
                ) { frac in
                    DispatchQueue.main.async {
                        self.progress = frac
                    }
                }
                let result = routed.result
                let formatted = AudioTranscriptionSupport.formatTranscript(
                    segments: result.segments,
                    includeTimestamps: includeTimestamps
                )
                var savedURL: URL?
                if saveBeside, !formatted.isEmpty {
                    let preferred = AudioTranscriptionSupport.transcriptFileURL(forAudioURL: url)
                    savedURL = AudioTranscriptionSupport.writeAutomaticTextFile(formatted, preferredURL: preferred)
                }
                let finalSavedURL = savedURL
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    self.progress = 1
                    self.segments = result.segments
                    self.transcriptText = formatted
                    self.lastDetectedLanguageCode = routed.detectedLanguage
                    self.lastDurationSeconds = result.audioDurationSeconds
                    self.lastProcessingSeconds = result.elapsedSeconds
                    self.lastSavedTranscriptURL = finalSavedURL
                    if formatted.isEmpty {
                        self.errorMessage = strings.noSpeechDetected
                    } else {
                        self.recordRecent(
                            title: url.deletingPathExtension().lastPathComponent,
                            sourceURL: url,
                            savedURL: finalSavedURL,
                            text: formatted,
                            duration: result.audioDurationSeconds
                        )
                        QuickToolHUD.show(icon: "captions.bubble", message: strings.completedHUD)
                        if self.summaryEnabled {
                            let summaryDest = saveBeside ? AudioTranscriptionSupport.summaryFileURL(forAudioURL: url) : nil
                            self.generateSummary(for: formatted, saveDestination: summaryDest)
                        }
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                }
            } catch ParakeetCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                }
            } catch WhisperCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                }
            } catch {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Meeting Auto-Transcription (Dual-Track Merge)

    func transcribeMeeting(stem: String,
                           systemURL: URL?,
                           micURL: URL?,
                           outputDir: URL,
                           showHUD: Bool = true) {
        let strings = FeatureStrings.audioTranscription(L10n.shared.language)
        refreshModelStatus()
        guard activeModelReady else {
            errorMessage = strings.modelRequiredForAutoError
            if showHUD {
                QuickToolHUD.show(icon: "exclamationmark.triangle", message: strings.modelRequiredForAutoError)
            }
            return
        }
        guard systemURL != nil || micURL != nil else { return }

        transcribeTask?.cancel()
        summaryTask?.cancel()
        errorMessage = nil
        summaryText = ""
        lastSavedSummaryURL = nil
        lastDetectedLanguageCode = nil
        isTranscribing = true
        progress = 0
        currentFileName = MeetingRecorderSupport.displayLabel(fromStem: stem)
        lastSourceURL = micURL ?? systemURL
        lastSavedTranscriptURL = nil

        let choice = modelChoice
        let mode = computeMode
        let includeTimestamps = UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionIncludeTimestamps)
        let micLabel = strings.speakerYou
        let systemLabel = strings.speakerOthers

        transcribeTask = Task { [weak self] in
            guard let self else { return }
            let wallStart = Date()
            do {
                let trackCount = (micURL != nil ? 1 : 0) + (systemURL != nil ? 1 : 0)
                var completedTracks = 0
                var micSegments: [AudioTranscriptionSupport.TranscriptSegment] = []
                var sysSegments: [AudioTranscriptionSupport.TranscriptSegment] = []
                var maxDuration: Double = 0
                var detectedCodes: [String] = []

                if let micURL {
                    let baseTracks = completedTracks
                    let routed = try await self.transcribeRoutedFile(
                        micURL,
                        choice: choice,
                        computeMode: mode,
                        speaker: systemURL != nil ? micLabel : nil
                    ) { frac in
                        DispatchQueue.main.async {
                            self.progress = (Double(baseTracks) + frac) / Double(max(1, trackCount))
                        }
                    }
                    micSegments = routed.result.segments
                    maxDuration = max(maxDuration, routed.result.audioDurationSeconds)
                    if let lang = routed.detectedLanguage {
                        if lang == "mixed" {
                            detectedCodes.append(contentsOf: ["en", "he"])
                        } else {
                            detectedCodes.append(lang)
                        }
                    }
                    completedTracks += 1
                }

                if let systemURL {
                    let baseTracks = completedTracks
                    let routed = try await self.transcribeRoutedFile(
                        systemURL,
                        choice: choice,
                        computeMode: mode,
                        speaker: micURL != nil ? systemLabel : nil
                    ) { frac in
                        DispatchQueue.main.async {
                            self.progress = (Double(baseTracks) + frac) / Double(max(1, trackCount))
                        }
                    }
                    sysSegments = routed.result.segments
                    maxDuration = max(maxDuration, routed.result.audioDurationSeconds)
                    if let lang = routed.detectedLanguage {
                        if lang == "mixed" {
                            detectedCodes.append(contentsOf: ["en", "he"])
                        } else {
                            detectedCodes.append(lang)
                        }
                    }
                    completedTracks += 1
                }

                let merged = AudioTranscriptionSupport.mergeSpeakerSegments(
                    systemSegments: sysSegments,
                    micSegments: micSegments
                )
                let formatted = AudioTranscriptionSupport.formatTranscript(
                    segments: merged,
                    includeTimestamps: includeTimestamps
                )

                var savedURL: URL?
                if !formatted.isEmpty {
                    let preferred = AudioTranscriptionSupport.meetingTranscriptFileURL(stem: stem, in: outputDir)
                    savedURL = AudioTranscriptionSupport.writeAutomaticTextFile(formatted, preferredURL: preferred)
                }

                let finalSavedURL = savedURL
                let finalDuration = maxDuration
                let finalDetectedLang = AudioTranscriptionSupport.summarizeDetectedLanguages(detectedCodes)
                let elapsed = Date().timeIntervalSince(wallStart)
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    self.progress = 1
                    self.segments = merged
                    self.transcriptText = formatted
                    self.lastDetectedLanguageCode = finalDetectedLang
                    self.lastDurationSeconds = finalDuration
                    self.lastProcessingSeconds = elapsed
                    self.lastSavedTranscriptURL = finalSavedURL
                    if formatted.isEmpty {
                        self.errorMessage = strings.noSpeechDetected
                    } else {
                        self.recordRecent(
                            title: MeetingRecorderSupport.displayLabel(fromStem: stem),
                            sourceURL: micURL ?? systemURL ?? outputDir,
                            savedURL: finalSavedURL,
                            text: formatted,
                            duration: finalDuration
                        )
                        if showHUD {
                            QuickToolHUD.show(icon: "captions.bubble", message: strings.meetingTranscribedHUD)
                        }
                        if self.summaryEnabled {
                            let summaryDest = AudioTranscriptionSupport.meetingSummaryFileURL(stem: stem, in: outputDir)
                            self.generateSummary(for: formatted, saveDestination: summaryDest)
                        }
                    }
                    MeetingRecorderService.shared.refreshRecordings()
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                }
            } catch ParakeetCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                }
            } catch WhisperCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                }
            } catch {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func cancelTranscription() {
        transcribeTask?.cancel()
        transcribeTask = nil
        isTranscribing = false
    }

    func clearTranscript() {
        summaryTask?.cancel()
        summaryTask = nil
        isSummarizing = false
        transcriptText = ""
        summaryText = ""
        summaryUsedOnDeviceLLM = false
        summaryProviderName = nil
        segments = []
        lastDurationSeconds = 0
        lastProcessingSeconds = 0
        lastSourceURL = nil
        lastSavedTranscriptURL = nil
        lastSavedSummaryURL = nil
        errorMessage = nil
    }

    func selectRecent(_ item: RecentTranscript) {
        summaryTask?.cancel()
        summaryTask = nil
        isSummarizing = false
        transcriptText = item.text
        summaryText = item.summary ?? ""
        lastSourceURL = item.sourceURL
        lastSavedTranscriptURL = item.savedTranscriptURL
        lastSavedSummaryURL = item.savedSummaryURL
        lastDurationSeconds = item.durationSeconds
        currentFileName = item.title
        errorMessage = nil
    }

    // MARK: - Summary Generation

    func summarizeCurrentTranscript() {
        guard !transcriptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let saveBeside = UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionSaveBesideAudio)
        let saveDest: URL?
        if let saved = lastSavedTranscriptURL {
            saveDest = saved.deletingLastPathComponent()
                .appendingPathComponent(
                    saved.deletingPathExtension().lastPathComponent
                        .replacingOccurrences(of: "-transcript", with: "") + "-summary.md"
                )
        } else if saveBeside, let source = lastSourceURL {
            saveDest = AudioTranscriptionSupport.summaryFileURL(forAudioURL: source)
        } else {
            saveDest = nil
        }
        generateSummary(for: transcriptText, saveDestination: saveDest)
    }

    func resetSummaryPrompt() {
        UserDefaults.standard.set(AudioTranscriptionSupport.defaultSummaryPrompt,
                                  forKey: DefaultsKey.audioTranscriptionSummaryPrompt)
    }

    func copySummary() {
        guard !summaryText.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(summaryText, forType: .string)
        let extras = FeatureStrings.audioTranscriptionExtras(L10n.shared.language)
        QuickToolHUD.show(icon: "doc.on.doc", message: extras.summaryCopiedHUD)
    }

    func saveSummaryAs() {
        guard !summaryText.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let defaultName = lastSourceURL.map { "\($0.deletingPathExtension().lastPathComponent)-summary.md" }
            ?? "summary.md"
        panel.nameFieldStringValue = defaultName
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try summaryText.write(to: url, atomically: true, encoding: .utf8)
                lastSavedSummaryURL = url
                let extras = FeatureStrings.audioTranscriptionExtras(L10n.shared.language)
                QuickToolHUD.show(icon: "checkmark.circle", message: extras.summarySavedHUD)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func generateSummary(for text: String, saveDestination: URL?) {
        summaryTask?.cancel()
        let prompt = summaryPrompt
        let provider = summaryProvider
        let model = summaryModel
        isSummarizing = true
        summaryText = ""
        summaryProviderName = nil
        lastSavedSummaryURL = nil

        summaryTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await TranscriptSummarizer.summarize(
                    transcript: text,
                    prompt: prompt,
                    provider: provider,
                    model: model
                )
                var savedSummaryURL: URL?
                if let saveDestination, !result.text.isEmpty {
                    savedSummaryURL = AudioTranscriptionSupport.writeAutomaticTextFile(result.text, preferredURL: saveDestination)
                }
                let finalSavedURL = savedSummaryURL
                await MainActor.run {
                    self.isSummarizing = false
                    self.summaryTask = nil
                    self.summaryText = result.text
                    self.summaryUsedOnDeviceLLM = result.usedOnDeviceLLM
                    self.summaryProviderName = result.providerDisplayName
                    self.lastSavedSummaryURL = finalSavedURL
                    if let idx = self.recentTranscripts.firstIndex(where: { $0.text == text }) {
                        let existing = self.recentTranscripts[idx]
                        self.recentTranscripts[idx] = RecentTranscript(
                            id: existing.id,
                            title: existing.title,
                            sourceURL: existing.sourceURL,
                            savedTranscriptURL: existing.savedTranscriptURL,
                            text: existing.text,
                            summary: result.text,
                            savedSummaryURL: finalSavedURL,
                            createdAt: existing.createdAt,
                            durationSeconds: existing.durationSeconds
                        )
                    }
                    if finalSavedURL != nil {
                        MeetingRecorderService.shared.refreshRecordings()
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isSummarizing = false
                    self.summaryTask = nil
                }
            } catch {
                await MainActor.run {
                    self.isSummarizing = false
                    self.summaryTask = nil
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    // MARK: - System-Wide Voice Dictation

    private func handleDictationHotkeyPressed() {
        let action = dictationTriggerResolver.handlePress(
            mode: dictationTriggerMode,
            isDictating: isDictating,
            now: ProcessInfo.processInfo.systemUptime
        )
        switch action {
        case .start(let holdToTalk):
            startSystemDictation(holdToTalk: holdToTalk, fromHotkey: true)
        case .stop:
            finishDictationAndInsert()
        case .ignore:
            break
        }
    }

    private func handleDictationHotkeyReleased() {
        let wasHolding = dictationGate.holdKeyDown
        dictationGate.noteHoldReleased()
        let action = dictationTriggerResolver.handleRelease(
            mode: dictationTriggerMode,
            isDictating: isDictating,
            wasPendingHold: wasHolding,
            now: ProcessInfo.processInfo.systemUptime
        )
        switch action {
        case .stop:
            finishDictationAndInsert()
        case .cancelPending:
            dictationGate.invalidatePending()
        case .keepListening:
            break
        }
    }

    private func installDictationEscapeMonitors() {
        removeDictationEscapeMonitors()
        dictationEscapeGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { // Escape
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isDictating else { return }
                    self.cancelDictation(showFeedback: true)
                }
            }
        }
        dictationEscapeLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let self, self.isDictating {
                self.cancelDictation(showFeedback: true)
                return nil
            }
            return event
        }
    }

    private func removeDictationEscapeMonitors() {
        if let monitor = dictationEscapeGlobalMonitor {
            NSEvent.removeMonitor(monitor)
            dictationEscapeGlobalMonitor = nil
        }
        if let monitor = dictationEscapeLocalMonitor {
            NSEvent.removeMonitor(monitor)
            dictationEscapeLocalMonitor = nil
        }
    }

    func toggleSystemDictation(fromHotkey: Bool = false) {
        if isDictating {
            finishDictationAndInsert()
        } else {
            startSystemDictation(holdToTalk: false, fromHotkey: fromHotkey)
        }
    }

    func startSystemDictation(holdToTalk: Bool = false, fromHotkey: Bool = false) {
        guard !isDictating, AppFeature.audioTranscription.isAvailable else { return }
        if fromHotkey, !UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionDictationEnabled) {
            return
        }
        let token = dictationGate.beginRequest(holdToTalk: holdToTalk, fromHotkey: fromHotkey)
        let extras = FeatureStrings.audioTranscriptionExtras(L10n.shared.language)
        refreshModelStatus()
        guard activeModelReady else {
            QuickToolHUD.show(icon: "arrow.down.circle", message: extras.dictationModelMissingHUD)
            if modelChoice == .ivritHebrew {
                downloadIvritModel()
            } else if modelChoice == .parakeetHebrew {
                dictationGate.invalidatePending()
                errorMessage = ParakeetCoreMLTranscriber.TranscriberError.modelNotDownloaded.localizedDescription
            } else {
                downloadModel()
            }
            return
        }
        requestMicAndBeginDictation(token: token)
    }

    private func resumePendingDictation(token: UInt64) {
        refreshModelStatus()
        guard canBeginDictation(for: token) else {
            dictationGate.invalidatePending()
            return
        }
        requestMicAndBeginDictation(token: token)
    }

    private func canBeginDictation(for token: UInt64) -> Bool {
        dictationGate.shouldBeginCapture(
            token: token,
            featureAvailable: AppFeature.audioTranscription.isAvailable,
            dictationEnabled: UserDefaults.standard.bool(forKey: DefaultsKey.audioTranscriptionDictationEnabled),
            modelReady: activeModelReady,
            alreadyDictating: isDictating
        )
    }

    private func requestMicAndBeginDictation(token: UInt64) {
        let extras = FeatureStrings.audioTranscriptionExtras(L10n.shared.language)
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startDictationCapture(token: token)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.refreshModelStatus()
                    guard self.canBeginDictation(for: token) else { return }
                    if granted {
                        self.startDictationCapture(token: token)
                    } else {
                        self.dictationGate.invalidatePending()
                        self.errorMessage = extras.dictationMicDeniedError
                        QuickToolHUD.show(icon: "mic.slash", message: extras.dictationMicDeniedError)
                    }
                }
            }
        default:
            dictationGate.invalidatePending()
            errorMessage = extras.dictationMicDeniedError
            QuickToolHUD.show(icon: "mic.slash", message: extras.dictationMicDeniedError)
        }
    }

    private func captureCurrentFocusTarget() -> DictationFocusTarget {
        let appPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var focusedElement: AXUIElement?
        if AXIsProcessTrusted() {
            var value: CFTypeRef?
            let systemWide = AXUIElementCreateSystemWide()
            if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &value) == .success,
               let element = value,
               CFGetTypeID(element) == AXUIElementGetTypeID() {
                focusedElement = (element as! AXUIElement)
            }
        }
        return DictationFocusTarget(appPID: appPID, focusedElement: focusedElement)
    }

    /// Types `text` at the caret of `element` through Accessibility. Returns true only
    /// when the field's value visibly changed, because some apps (Electron, web views)
    /// accept the write but ignore it; callers then fall back to pasting.
    private static func insertAtCaret(_ text: String, in element: AXUIElement) -> Bool {
        func value() -> String? {
            var ref: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &ref) == .success else { return nil }
            return ref as? String
        }
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success,
              settable.boolValue,
              let before = value(),
              AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString) == .success else {
            return false
        }
        return value().map { $0 != before } ?? false
    }

    private func isFocusTargetStillActive(_ captured: DictationFocusTarget?) -> Bool {
        let current = captureCurrentFocusTarget()
        let elementsEqual: Bool
        if let expected = captured?.focusedElement, let actual = current.focusedElement {
            elementsEqual = CFEqual(expected, actual)
        } else {
            elementsEqual = false
        }
        return AudioTranscriptionSupport.shouldInsertAtFocus(
            axTrusted: AXIsProcessTrusted(),
            capturedAppPID: captured?.appPID,
            currentAppPID: current.appPID,
            hasCapturedElement: captured?.focusedElement != nil,
            hasCurrentElement: current.focusedElement != nil,
            elementsEqual: elementsEqual
        )
    }

    private func startDictationCapture(token: UInt64) {
        guard canBeginDictation(for: token) else { return }
        let extras = FeatureStrings.audioTranscriptionExtras(L10n.shared.language)
        errorMessage = nil
        do {
            try dictationRecorder.start { [weak self] level in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.dictationLevel = level
                    if self.dictationCursorIndicatorEnabled {
                        DictationCursorIndicator.shared.updateLevel(level)
                    }
                }
            }
            dictationGate.markCaptureStarted()
            isDictating = true
            dictationStartedAt = Date()
            dictationElapsedSeconds = 0
            installDictationEscapeMonitors()
            dictationTimer?.invalidate()
            let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
                guard let self, let started = self.dictationStartedAt else { return }
                let elapsed = max(0, Int(Date().timeIntervalSince(started).rounded(.down)))
                self.dictationElapsedSeconds = elapsed
                if self.dictationCursorIndicatorEnabled {
                    DictationCursorIndicator.shared.updateElapsed(seconds: elapsed)
                }
            }
            RunLoop.main.add(timer, forMode: .common)
            dictationTimer = timer
            if dictationCursorIndicatorEnabled {
                DictationCursorIndicator.shared.showListening(elapsedSeconds: 0)
                startDictationLivePreview()
            } else {
                let hudMessage: String
                switch dictationTriggerMode {
                case .holdToTalk:
                    hudMessage = FeatureStrings.summaryProviders(L10n.shared.language).dictationHoldListeningHUD
                case .auto:
                    hudMessage = FeatureStrings.dictationOverlay(L10n.shared.language).dictationAutoListeningHUD
                case .toggle:
                    hudMessage = extras.dictationListeningHUD
                }
                QuickToolHUD.show(icon: "mic.fill", message: hudMessage)
            }
        } catch {
            removeDictationEscapeMonitors()
            dictationTriggerResolver.reset()
            isDictating = false
            dictationGate.invalidatePending()
            dictationLevel = 0
            errorMessage = error.localizedDescription
            if dictationCursorIndicatorEnabled {
                let overlayStrings = FeatureStrings.dictationOverlay(L10n.shared.language)
                DictationCursorIndicator.shared.showFeedback(
                    icon: "exclamationmark.triangle.fill",
                    message: overlayStrings.pillError,
                    accent: .error
                )
            }
        }
    }

    /// Streams low-latency live preview snippets (~75–175 ms ANE passes) into
    /// the cursor-following dictation pill while the user is still speaking,
    /// including mid-fly English/Hebrew detection when both Parakeet bundles
    /// are installed.
    private func startDictationLivePreview() {
        dictationPreviewTask?.cancel()
        let choice = modelChoice
        guard choice != .ivritHebrew else { return }
        let parakeetDir = modelDirectory
        let hebrewParakeetDir = hebrewParakeetModelDirectory
        let parakeetOK = AudioTranscriptionSupport.isModelDirectoryReady(parakeetDir)
        let hebrewParakeetOK = AudioTranscriptionSupport.isHebrewParakeetModelDirectoryReady(hebrewParakeetDir)
        guard parakeetOK || hebrewParakeetOK else { return }
        if choice == .parakeetEnglish, !parakeetOK { return }
        if choice == .parakeetHebrew, !hebrewParakeetOK { return }
        let mode = computeMode

        dictationPreviewTask = Task { [weak self] in
            var lastSampleCount = 0
            var lockedLanguage: String? = switch choice {
            case .parakeetEnglish: "en"
            case .parakeetHebrew: "he"
            case .auto:
                if parakeetOK && !hebrewParakeetOK { "en" }
                else if hebrewParakeetOK && !parakeetOK { "he" }
                else { nil }
            case .ivritHebrew: nil
            }
            let minInitialSamples = Int(AudioTranscriptionSupport.sampleRate * 0.75)
            let minDeltaSamples = Int(AudioTranscriptionSupport.sampleRate * 0.45)

            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 850_000_000)
                guard !Task.isCancelled, let self else { break }
                let stillDictating = await MainActor.run { self.isDictating && self.dictationCursorIndicatorEnabled }
                guard stillDictating else { break }

                let snap = self.dictationRecorder.snapshotSamples()
                guard snap.totalSamples >= minInitialSamples,
                      snap.totalSamples - lastSampleCount >= minDeltaSamples,
                      !snap.samples.isEmpty else {
                    continue
                }
                lastSampleCount = snap.totalSamples

                do {
                    let previewText: String
                    let detectedCode: String
                    if let lang = lockedLanguage {
                        let res: ParakeetCoreMLTranscriber.TranscriptionResult
                        if lang == "he", hebrewParakeetOK {
                            res = try await self.hebrewParakeetEngine.transcribe(
                                samples: snap.samples,
                                modelDirectory: hebrewParakeetDir,
                                computeMode: mode,
                                speaker: nil,
                                progress: nil
                            )
                            detectedCode = "he"
                        } else {
                            res = try await self.engine.transcribe(
                                samples: snap.samples,
                                modelDirectory: parakeetDir,
                                computeMode: mode,
                                speaker: nil,
                                progress: nil
                            )
                            detectedCode = "en"
                        }
                        previewText = AudioTranscriptionSupport.formatTranscript(
                            segments: res.segments,
                            includeTimestamps: false
                        )
                    } else {
                        let dual = try await self.transcribeDualParakeetChunk(
                            samples: snap.samples,
                            parakeetDir: parakeetDir,
                            hebrewParakeetDir: hebrewParakeetDir,
                            computeMode: mode,
                            speaker: nil,
                            progress: nil
                        )
                        previewText = AudioTranscriptionSupport.formatTranscript(
                            segments: dual.result.segments,
                            includeTimestamps: false
                        )
                        detectedCode = dual.detectedLanguage
                        if !previewText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                           snap.samples.count >= Int(AudioTranscriptionSupport.sampleRate * 1.4) {
                            lockedLanguage = detectedCode
                        }
                    }

                    guard !Task.isCancelled else { break }
                    let snippet = AudioTranscriptionSupport.livePreviewSnippet(from: previewText)
                    if !snippet.isEmpty {
                        await MainActor.run {
                            guard self.isDictating, self.dictationCursorIndicatorEnabled else { return }
                            DictationCursorIndicator.shared.updateLivePreview(
                                text: snippet,
                                languageCode: detectedCode
                            )
                        }
                    }
                } catch {
                    // Best-effort live preview; ignore transient errors and let final pass handle it.
                }
            }
        }
    }

    func cancelDictation(showFeedback: Bool = false) {
        let wasDictating = isDictating
        dictationPreviewTask?.cancel()
        dictationPreviewTask = nil
        removeDictationEscapeMonitors()
        dictationTimer?.invalidate()
        dictationTimer = nil
        dictationStartedAt = nil
        dictationElapsedSeconds = 0
        dictationLevel = 0
        isDictating = false
        dictationGate.invalidatePending()
        dictationTriggerResolver.reset()
        dictationRecorder.stopAndDiscard()
        if showFeedback, wasDictating, dictationCursorIndicatorEnabled {
            let overlayStrings = FeatureStrings.dictationOverlay(L10n.shared.language)
            DictationCursorIndicator.shared.showFeedback(
                icon: "xmark",
                message: overlayStrings.pillCancelled,
                accent: .neutral,
                duration: 0.85
            )
        } else {
            DictationCursorIndicator.shared.hideImmediately()
        }
    }

    private func finishDictationAndInsert() {
        dictationPreviewTask?.cancel()
        dictationPreviewTask = nil
        removeDictationEscapeMonitors()
        dictationTimer?.invalidate()
        dictationTimer = nil
        dictationStartedAt = nil
        dictationElapsedSeconds = 0
        dictationLevel = 0
        isDictating = false
        dictationTriggerResolver.reset()

        let samples = dictationRecorder.stop()
        let strings = FeatureStrings.audioTranscription(L10n.shared.language)
        let extras = FeatureStrings.audioTranscriptionExtras(L10n.shared.language)
        let overlayStrings = FeatureStrings.dictationOverlay(L10n.shared.language)
        let useCursorPill = dictationCursorIndicatorEnabled
        guard samples.count >= Int(AudioTranscriptionSupport.sampleRate * 0.15) else {
            if useCursorPill {
                DictationCursorIndicator.shared.showFeedback(
                    icon: "waveform",
                    message: overlayStrings.pillNoSpeech,
                    accent: .neutral
                )
            } else {
                QuickToolHUD.show(icon: "waveform", message: strings.noSpeechDetected)
            }
            return
        }

        if useCursorPill {
            DictationCursorIndicator.shared.showTranscribing()
        }

        transcribeTask?.cancel()
        summaryTask?.cancel()
        errorMessage = nil
        summaryText = ""
        lastSavedSummaryURL = nil
        isTranscribing = true
        progress = 0
        currentFileName = extras.dictationTitle
        lastSourceURL = nil
        lastSavedTranscriptURL = nil

        let choice = modelChoice
        let mode = computeMode

        transcribeTask = Task { [weak self] in
            guard let self else { return }
            do {
                let routed = try await self.transcribeRoutedSamples(
                    samples,
                    choice: choice,
                    computeMode: mode,
                    speaker: nil
                ) { frac in
                    DispatchQueue.main.async {
                        self.progress = frac
                    }
                }
                let result = routed.result
                let text = AudioTranscriptionSupport.formatTranscript(
                    segments: result.segments,
                    includeTimestamps: false
                ).trimmingCharacters(in: .whitespacesAndNewlines)

                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    self.progress = 1
                    self.segments = result.segments
                    self.transcriptText = text
                    self.lastDetectedLanguageCode = routed.detectedLanguage
                    self.lastDurationSeconds = result.audioDurationSeconds
                    self.lastProcessingSeconds = result.elapsedSeconds
                    if text.isEmpty {
                        self.errorMessage = strings.noSpeechDetected
                        if useCursorPill {
                            DictationCursorIndicator.shared.showFeedback(
                                icon: "waveform",
                                message: overlayStrings.pillNoSpeech,
                                accent: .neutral
                            )
                        } else {
                            QuickToolHUD.show(icon: "waveform", message: strings.noSpeechDetected)
                        }
                    } else {
                        self.recordRecent(
                            title: extras.dictationTitle,
                            sourceURL: URL(fileURLWithPath: "/dev/null"),
                            savedURL: nil,
                            text: text,
                            duration: result.audioDurationSeconds
                        )
                        let showInserted = {
                            if useCursorPill {
                                DictationCursorIndicator.shared.showFeedback(
                                    icon: "checkmark",
                                    message: overlayStrings.pillInserted,
                                    accent: .success
                                )
                            } else {
                                QuickToolHUD.show(icon: "text.cursor", message: extras.dictationInsertedHUD)
                            }
                        }
                        // No confirmed text field to type into: leave the transcript on the clipboard.
                        let copyToClipboard = {
                            let pb = NSPasteboard.general
                            pb.clearContents()
                            pb.setString(text, forType: .string)
                            if useCursorPill {
                                DictationCursorIndicator.shared.showFeedback(
                                    icon: "doc.on.doc",
                                    message: overlayStrings.pillCopied,
                                    accent: .success
                                )
                            } else {
                                QuickToolHUD.show(icon: "doc.on.doc", message: extras.dictationCopiedHUD)
                            }
                        }
                        if !AXIsProcessTrusted() {
                            // Inserting at the caret needs Accessibility; ask once per launch.
                            copyToClipboard()
                            if !self.didRequestDictationAccessibility {
                                self.didRequestDictationAccessibility = true
                                Permissions.shared.requestAccessibility()
                            }
                        } else if case let pasteFocus = self.captureCurrentFocusTarget(),
                                  self.isFocusTargetStillActive(pasteFocus) {
                            // Insert into whatever field is focused now (the user may have moved
                            // focus while speaking). Prefer typing at the caret directly; fall back
                            // to a transient ⌘V that aborts if focus moves during the paste.
                            if let element = pasteFocus.focusedElement,
                               Self.insertAtCaret(text, in: element) {
                                showInserted()
                            } else if !TransientPaste.shared.paste(
                                text,
                                shouldPostShortcut: { [weak self] in
                                    self?.isFocusTargetStillActive(pasteFocus) ?? false
                                },
                                didPostShortcut: showInserted,
                                didFail: copyToClipboard
                            ) {
                                copyToClipboard()
                            }
                        } else {
                            copyToClipboard()
                        }
                        if self.summaryEnabled {
                            self.generateSummary(for: text, saveDestination: nil)
                        }
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    if useCursorPill { DictationCursorIndicator.shared.hideImmediately() }
                }
            } catch ParakeetCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    if useCursorPill { DictationCursorIndicator.shared.hideImmediately() }
                }
            } catch WhisperCoreMLTranscriber.TranscriberError.cancelled {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    if useCursorPill { DictationCursorIndicator.shared.hideImmediately() }
                }
            } catch {
                await MainActor.run {
                    self.isTranscribing = false
                    self.transcribeTask = nil
                    self.errorMessage = error.localizedDescription
                    if useCursorPill {
                        DictationCursorIndicator.shared.showFeedback(
                            icon: "exclamationmark.triangle.fill",
                            message: overlayStrings.pillError,
                            accent: .error
                        )
                    }
                }
            }
        }
    }

    func copyTranscript() {
        guard !transcriptText.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(transcriptText, forType: .string)
        let strings = FeatureStrings.audioTranscription(L10n.shared.language)
        QuickToolHUD.show(icon: "doc.on.doc", message: strings.copiedHUD)
    }

    func saveTranscriptAs() {
        guard !transcriptText.isEmpty else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        let defaultName = lastSourceURL.map { "\($0.deletingPathExtension().lastPathComponent)-transcript.txt" }
            ?? "transcript.txt"
        panel.nameFieldStringValue = defaultName
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try transcriptText.write(to: url, atomically: true, encoding: .utf8)
                lastSavedTranscriptURL = url
                let strings = FeatureStrings.audioTranscription(L10n.shared.language)
                QuickToolHUD.show(icon: "checkmark.circle", message: strings.savedHUD)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func chooseAudioFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.audio, .movie, .mpeg4Audio, .wav, .mp3, .aiff]
        if panel.runModal() == .OK, let url = panel.url {
            transcribeFile(url)
        }
    }

    func revealSavedTranscript() {
        if let url = lastSavedTranscriptURL, FileManager.default.fileExists(atPath: url.path) {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    private func recordRecent(title: String, sourceURL: URL, savedURL: URL?, text: String, duration: Double) {
        let entry = RecentTranscript(
            id: UUID().uuidString,
            title: title,
            sourceURL: sourceURL,
            savedTranscriptURL: savedURL,
            text: text,
            summary: nil,
            savedSummaryURL: nil,
            createdAt: Date(),
            durationSeconds: duration
        )
        recentTranscripts.insert(entry, at: 0)
        if recentTranscripts.count > 15 {
            recentTranscripts.removeLast(recentTranscripts.count - 15)
        }
    }
}
