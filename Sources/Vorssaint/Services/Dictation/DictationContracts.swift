// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Accelerate
import Foundation

// MARK: - Preferences vocabulary

enum DictationEngineKind: String, CaseIterable, Codable, Sendable {
    case apple, whisper
    static let defaultValue: Self = .apple
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }
}

enum DictationActivationMode: String, CaseIterable, Codable, Sendable {
    case holdOrTap, holdOnly, tapOnly
    static let defaultValue: Self = .holdOrTap
    static let holdThreshold: TimeInterval = 0.3
    static func sanitized(_ raw: String?) -> Self { Self(rawValue: raw ?? "") ?? defaultValue }
}

enum DictationRecordingMode: Equatable, Sendable {
    case pending, hold, toggle
}

struct DictationLanguage: Codable, Hashable, Sendable {
    let identifier: String?
    static let automatic = DictationLanguage(identifier: nil)
    static let automaticStorageValue = "auto"

    init(identifier: String?) {
        let trimmed = identifier?.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-") ?? ""
        self.identifier = (trimmed.isEmpty || trimmed.caseInsensitiveCompare(Self.automaticStorageValue) == .orderedSame)
            ? nil : trimmed
    }

    init(storageValue: String?) { self.init(identifier: storageValue) }

    var isAutomatic: Bool { identifier == nil }
    var storageValue: String { identifier ?? Self.automaticStorageValue }
    var languageCode: String? { identifier?.split(separator: "-").first.map { $0.lowercased() } }
    func resolvedLocale(current: Locale = .current) -> Locale { identifier.map(Locale.init(identifier:)) ?? current }
}

// MARK: - Audio

struct DictationAudio: Sendable, Equatable {
    static let targetSampleRate: Double = 16_000
    static let minimumDuration: TimeInterval = 0.3

    var samples: [Float]
    var sampleRate: Double

    init(samples: [Float], sampleRate: Double = DictationAudio.targetSampleRate) {
        self.samples = samples
        self.sampleRate = sampleRate
    }

    var duration: TimeInterval { sampleRate > 0 ? Double(samples.count) / sampleRate : 0 }
    var isTooShort: Bool { duration < Self.minimumDuration }
    var rootMeanSquare: Float { Self.rootMeanSquare(samples) }

    static func rootMeanSquare(_ buffer: UnsafeBufferPointer<Float>) -> Float {
        guard let base = buffer.baseAddress, !buffer.isEmpty else { return 0 }
        var rms: Float = 0
        vDSP_rmsqv(base, 1, &rms, vDSP_Length(buffer.count))
        if rms.isFinite { return rms }
        var sum: Float = 0
        for sample in buffer where sample.isFinite { sum += sample * sample }
        return (sum / Float(buffer.count)).squareRoot()
    }

    static func rootMeanSquare(_ samples: [Float]) -> Float {
        samples.withUnsafeBufferPointer(rootMeanSquare)
    }
}

// MARK: - Engines and correction

enum DictationUnsupportedReason: Equatable, Sendable {
    case operatingSystemTooOld(minimumMajorVersion: Int)
    case onDeviceRecognitionUnavailable
    case languageNotSupported(String)
    case noModelSelected
    case modelMissing
    case architectureNotSupported
    case insufficientMemory
    case assetsUnavailable
}

enum DictationEngineAvailability: Equatable, Sendable {
    case available
    case needsInstall(estimatedBytes: Int64?)
    case installing(progress: Double)
    case unsupported(DictationUnsupportedReason)

    var isAvailable: Bool { self == .available }
}

protocol DictationEngine: AnyObject {
    var kind: DictationEngineKind { get }
    func availability() async -> DictationEngineAvailability
    func prepare() async throws
    func transcribe(_ audio: DictationAudio, language: DictationLanguage) async throws -> String
    func unload()
    func knownAvailability() -> DictationEngineAvailability?
}

extension DictationEngine {
    func knownAvailability() -> DictationEngineAvailability? { nil }
}

enum DictationCorrectorAvailability: Equatable, Sendable {
    case available, appleIntelligenceDisabled, deviceNotEligible, modelNotReady, unsupportedOS, unknown
    var isAvailable: Bool { self == .available }
}

protocol DictationTextCorrector: AnyObject {
    func availability() -> DictationCorrectorAvailability
    func correct(_ text: String, language: DictationLanguage, appName: String?) async throws -> String
    func prewarm(language: DictationLanguage, appName: String?)
}

extension DictationTextCorrector {
    func prewarm(language: DictationLanguage, appName: String?) {}
}

// MARK: - Errors and phases

enum DictationError: Error, Equatable, Sendable {
    case microphonePermissionDenied, speechPermissionDenied, accessibilityPermissionDenied
    case noInputDevice, noModelSelected, modelMissing, speechModelNotInstalled, engineUnavailable
    case audioTooShort, nothingRecognized, secureInputActive, insertionFailed, cancelled
    case underlying(String)
}

enum DictationPhase: Equatable, Sendable {
    case idle
    case recording(DictationRecordingMode)
    case transcribing, correcting, inserting
    case failed(DictationError)

    var isBusy: Bool {
        switch self {
        case .idle, .failed: return false
        case .recording, .transcribing, .correcting, .inserting: return true
        }
    }
}

// MARK: - Whisper catalog types

enum WhisperQuantization: String, CaseIterable, Codable, Sendable {
    case none, q5_0, q5_1, q8_0
}

struct WhisperModelDescriptor: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let displayName: String
    let fileName: String
    let downloadURL: URL
    let sizeBytes: Int64
    let sha256: String
    let requiredMemoryBytes: Int64
    let isMultilingual: Bool
    let quantization: WhisperQuantization
    let speedRank: Int
    let accuracyRank: Int
}

enum WhisperModelCompatibilityReason: Equatable, Sendable {
    case insufficientMemory(requiredBytes: Int64, physicalBytes: Int64)
    case limitedMemory(requiredBytes: Int64, physicalBytes: Int64)
    case insufficientDiskSpace(requiredBytes: Int64, availableBytes: Int64)
    case unsupportedArchitecture
    case operatingSystemTooOld(minimumMajorVersion: Int)
    case limitedProcessor
}

enum WhisperModelCompatibility: Equatable, Sendable {
    case recommended, compatible
    case slow(WhisperModelCompatibilityReason)
    case incompatible(WhisperModelCompatibilityReason)

    var canRun: Bool {
        if case .incompatible = self { return false }
        return true
    }
}

// MARK: - Preferences snapshot

struct DictationPreferences: Equatable, Sendable {
    static let defaultMaxRecordingSeconds = 120
    static let maxRecordingSecondsRange: ClosedRange<Int> = 10...600

    var isEnabled: Bool
    var engine: DictationEngineKind
    var whisperModelID: String?
    var language: DictationLanguage
    var correctionEnabled: Bool
    var activationMode: DictationActivationMode
    var playsSounds: Bool
    var maxRecordingDuration: TimeInterval

    static func sanitizedMaxRecordingSeconds(_ seconds: Int) -> Int {
        seconds <= 0 ? defaultMaxRecordingSeconds
            : min(max(seconds, maxRecordingSecondsRange.lowerBound), maxRecordingSecondsRange.upperBound)
    }

    static func load(boolFor: (String) -> Bool,
                     stringFor: (String) -> String?,
                     integerFor: (String) -> Int) -> DictationPreferences {
        let model = stringFor(DefaultsKey.dictationWhisperModel)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return DictationPreferences(
            isEnabled: boolFor(DefaultsKey.dictationEnabled),
            engine: .sanitized(stringFor(DefaultsKey.dictationEngine)),
            whisperModelID: model.isEmpty ? nil : model,
            language: DictationLanguage(storageValue: stringFor(DefaultsKey.dictationLanguage)),
            correctionEnabled: boolFor(DefaultsKey.dictationCorrectionEnabled),
            activationMode: .sanitized(stringFor(DefaultsKey.dictationActivationMode)),
            playsSounds: boolFor(DefaultsKey.dictationPlaySounds),
            maxRecordingDuration: TimeInterval(sanitizedMaxRecordingSeconds(integerFor(DefaultsKey.dictationMaxRecordingSeconds))))
    }

    static func load(from defaults: UserDefaults = .standard) -> DictationPreferences {
        load(boolFor: defaults.bool(forKey:), stringFor: defaults.string(forKey:), integerFor: defaults.integer(forKey:))
    }
}

// MARK: - Shared utilities

extension Character {
    var isUnspacedScript: Bool {
        unicodeScalars.contains {
            switch $0.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x0E00...0x0E7F: return true
            default: return false
            }
        }
    }

    var isUnspacedOrFullWidth: Bool {
        isUnspacedScript || unicodeScalars.contains { (0x3000...0x303F).contains($0.value) || (0xFF00...0xFFEF).contains($0.value) }
    }
}

/// Thread-safe one-shot bridge between callbacks/races and a `CheckedContinuation`.
final class DictationOneShot<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Error>?
    private var outcome: Result<T, Error>?
    private var cleanup: (() -> Void)?

    func install(_ continuation: CheckedContinuation<T, Error>) {
        let early = lock.withLock { () -> Result<T, Error>? in
            if let outcome { return outcome }
            self.continuation = continuation
            return nil
        }
        if let early { continuation.resume(with: early) }
    }

    func onFinish(_ cleanup: @escaping () -> Void) {
        let done = lock.withLock { () -> Bool in
            self.cleanup = cleanup
            return outcome != nil
        }
        if done { cleanup() }
    }

    func finish(_ result: Result<T, Error>) {
        let (continuation, cleanup) = lock.withLock { () -> (CheckedContinuation<T, Error>?, (() -> Void)?) in
            guard outcome == nil else { return (nil, nil) }
            outcome = result
            defer { self.continuation = nil; self.cleanup = nil }
            return (self.continuation, self.cleanup)
        }
        cleanup?()
        continuation?.resume(with: result)
    }
}

enum DictationDeadline {
    static func run<T>(seconds: TimeInterval,
                       operation: @escaping @Sendable () async throws -> T) async throws -> T? {
        let gate = DictationOneShot<T?>()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                gate.install(continuation)
                let work = Task {
                    do { gate.finish(.success(try await operation())) } catch { gate.finish(.failure(error)) }
                }
                let timer = Task {
                    try? await Task.sleep(nanoseconds: UInt64(max(seconds, 0) * 1_000_000_000))
                    gate.finish(.success(nil))
                }
                gate.onFinish { work.cancel(); timer.cancel() }
            }
        } onCancel: {
            gate.finish(.failure(CancellationError()))
        }
    }
}
