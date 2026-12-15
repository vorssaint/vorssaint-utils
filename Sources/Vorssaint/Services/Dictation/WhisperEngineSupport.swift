// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

// The decisions around a whisper.cpp transcription that need no model: which
// file to load, which language to ask for, how many threads to use and how
// to clean what comes back. Kept apart from `WhisperEngine` so they are
// tested without the native library.

/// Where the selected Whisper model stands, as the model store sees it.
enum WhisperModelLookup: Equatable, Sendable {
    case noModelSelected
    /// A model is selected but its verified file is not on disk.
    case missing(modelID: String)
    case installed(modelID: String, fileURL: URL)

    /// Resolves the selected id through the store. `installedFileURL`
    /// returns the file of a downloaded, verified model, or nil.
    static func resolve(modelID: String?,
                        installedFileURL: (String) -> URL?) -> WhisperModelLookup {
        let id = modelID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !id.isEmpty else { return .noModelSelected }
        guard let url = installedFileURL(id) else { return .missing(modelID: id) }
        return .installed(modelID: id, fileURL: url)
    }
}

enum WhisperEngineSupport {
    /// What the Whisper engine reports for the selected model. The vendored
    /// library is built for Apple Silicon only.
    static func availability(
        for lookup: WhisperModelLookup,
        fileExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> DictationEngineAvailability {
        #if arch(arm64)
        switch lookup {
        case .noModelSelected:
            return .unsupported(.noModelSelected)
        case .missing:
            return .unsupported(.modelMissing)
        case let .installed(_, fileURL):
            return fileExists(fileURL) ? .available : .unsupported(.modelMissing)
        }
        #else
        return .unsupported(.architectureNotSupported)
        #endif
    }

    /// Whisper's own codes where they differ from the BCP-47 primary subtag.
    private static let whisperCodeAliases: [String: String] = [
        "nb": "no",  // Norwegian Bokmål
        "iw": "he",  // legacy Hebrew
        "jv": "jw",  // Javanese
        "fil": "tl", // Filipino → Tagalog
        "in": "id",  // legacy Indonesian
        "ji": "yi",  // legacy Yiddish
    ]

    /// The whisper language code for a dictation language, or nil for
    /// detection. Whether whisper knows the code is checked natively.
    static func whisperLanguageCode(for language: DictationLanguage) -> String? {
        guard let identifier = language.identifier else { return nil }
        let subtags = identifier.lowercased().split(separator: "-").map(String.init)
        guard let primary = subtags.first, !primary.isEmpty else { return nil }
        // Cantonese has its own Whisper code; written Chinese locales of
        // Hong Kong stay Chinese unless the speech language says Cantonese.
        if primary == "yue" { return "yue" }
        return whisperCodeAliases[primary] ?? primary
    }

    /// Decoding threads: the performance cores, which whisper.cpp keeps
    /// busy, capped where more threads stop helping.
    static func threadCount(performanceCores: Int?, activeProcessors: Int) -> Int32 {
        let cores: Int
        if let performanceCores, performanceCores > 0 {
            cores = performanceCores
        } else {
            cores = activeProcessors / 2
        }
        return Int32(min(max(cores, 1), 8))
    }

    /// The number of performance cores, from sysctl, or nil when unknown.
    static func performanceCoreCount() -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0,
              value > 0 else { return nil }
        return Int(value)
    }

    /// Below this root mean square level (about -60 dBFS) a recording is
    /// silence. Whisper tends to invent a sentence for silence, so it never
    /// reaches the model.
    static let silenceRootMeanSquare: Float = 0.001

    /// Linear resampling to 16 kHz for audio that arrives at another rate.
    static func resampled(_ samples: [Float], from sampleRate: Double) -> [Float] {
        let target = DictationAudio.targetSampleRate
        guard sampleRate > 0, sampleRate != target, samples.count > 1 else { return samples }
        let ratio = sampleRate / target
        let count = Int((Double(samples.count) / ratio).rounded(.down))
        guard count > 0 else { return [] }
        var output = [Float](repeating: 0, count: count)
        let last = samples.count - 1
        for index in 0..<count {
            let position = Double(index) * ratio
            let lower = min(Int(position), last)
            let upper = min(lower + 1, last)
            let fraction = Float(position - Double(lower))
            output[index] = samples[lower] + (samples[upper] - samples[lower]) * fraction
        }
        return output
    }

    /// Whisper's transcript made ready to paste: non-speech annotations such
    /// as "[BLANK_AUDIO]" or "[Music]" removed, a transcript that is only a
    /// sound description such as "(wind blowing)" or "♪" dropped, runs of
    /// white space collapsed and the ends trimmed. An empty result means
    /// nothing was said.
    static func cleanedTranscript(_ raw: String) -> String {
        // The space before an annotation goes with it, so "Hello [Music]."
        // reads "Hello." and spacing such as French "Ça va ?" is kept.
        let text = raw.replacingOccurrences(of: #"\s*\[[^\]\n]*\]"#, with: "",
                                            options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let soundOnly = #"^(\([^()]*\)|\*[^*]*\*|[♪♫\s]+)$"#
        return text.range(of: soundOnly, options: .regularExpression) == nil ? text : ""
    }
}
