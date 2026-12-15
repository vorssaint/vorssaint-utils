// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the Dictation HUD shows for a phase, decided outside the view so it
/// can be tested. Nil means the HUD is hidden.
struct DictationHUDContent: Equatable {
    enum Indicator: Equatable {
        /// The live microphone level.
        case level
        /// Work without a known length.
        case progress
        /// An error message, with no indicator.
        case none
    }

    enum Tone: Equatable {
        case recording
        case working
        case failure
    }

    let symbolName: String
    let title: String
    let detail: String?
    let indicator: Indicator
    let tone: Tone

    static func make(for phase: DictationPhase, strings: DictationControlStrings) -> DictationHUDContent? {
        switch phase {
        case .idle, .failed(.cancelled):
            return nil
        case .recording(let mode):
            let finish: String?
            switch mode {
            case .pending: finish = nil
            case .hold: finish = strings.hudReleaseToFinish
            case .toggle: finish = strings.hudPressAgainToFinish
            }
            let detail = [finish, strings.hudEscapeToCancel].compactMap { $0 }.joined(separator: " · ")
            return DictationHUDContent(symbolName: "mic.fill", title: strings.hudListening,
                                       detail: detail, indicator: .level, tone: .recording)
        case .transcribing:
            return DictationHUDContent(symbolName: "waveform", title: strings.hudTranscribing,
                                       detail: strings.hudEscapeToCancel, indicator: .progress, tone: .working)
        case .correcting:
            return DictationHUDContent(symbolName: "wand.and.stars", title: strings.hudCorrecting,
                                       detail: strings.hudEscapeToCancel, indicator: .progress, tone: .working)
        case .inserting:
            return DictationHUDContent(symbolName: "keyboard", title: strings.hudInserting,
                                       detail: nil, indicator: .progress, tone: .working)
        case .failed(let error):
            return DictationHUDContent(symbolName: "exclamationmark.triangle.fill",
                                       title: strings.message(for: error),
                                       detail: nil, indicator: .none, tone: .failure)
        }
    }
}

extension DictationControlStrings {
    /// A short sentence for why a dictation ended without text. Diagnostic
    /// details of `.underlying` are for logs, never shown.
    func message(for error: DictationError) -> String {
        switch error {
        case .microphonePermissionDenied: return errorMicrophoneDenied
        case .speechPermissionDenied: return errorSpeechDenied
        case .accessibilityPermissionDenied: return errorAccessibilityDenied
        case .noInputDevice: return errorNoInputDevice
        case .noModelSelected: return errorNoModelSelected
        case .modelMissing: return errorModelMissing
        case .speechModelNotInstalled: return errorSpeechModelNotInstalled
        case .engineUnavailable: return errorEngineUnavailable
        case .audioTooShort: return errorAudioTooShort
        case .nothingRecognized: return errorNothingRecognized
        case .secureInputActive: return errorSecureInput
        case .insertionFailed: return errorInsertionFailed
        case .cancelled, .underlying: return errorGeneric
        }
    }
}

/// The recent meter levels the HUD draws as bars, oldest first. The
/// recorder already scales and smooths its level for display, so this only
/// keeps the history and guards against values outside 0...1.
struct DictationLevelHistory: Equatable {
    static let barCount = 9

    /// Oldest first, each in 0...1.
    private(set) var bars: [Float]

    init(count: Int = DictationLevelHistory.barCount) {
        bars = Array(repeating: 0, count: max(count, 1))
    }

    /// Adds the latest level as the newest bar, dropping the oldest.
    mutating func append(_ level: Float) {
        let clamped = level.isFinite ? min(max(level, 0), 1) : 0
        bars.removeFirst()
        bars.append(clamped)
    }

    mutating func reset() {
        bars = Array(repeating: 0, count: bars.count)
    }
}
