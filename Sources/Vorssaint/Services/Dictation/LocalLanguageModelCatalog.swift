// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A language model Dictation can download to correct transcripts on this Mac, run by the
/// bundled llama.cpp helper (`LocalLanguageModelRunner`). Each file is pinned to one
/// Hugging Face revision with its exact size and SHA-256.
struct LocalLanguageModelDescriptor: Identifiable, Hashable, Sendable {
    /// What the model trades: shown as a one-line hint under its name.
    enum Profile: String, Sendable { case fastest, fast, balanced, quality }

    let id: String
    let displayName: String
    let repository: String
    let revision: String
    let fileName: String
    let sizeBytes: Int64
    let sha256: String
    /// About how much memory the loaded model takes with Dictation's context.
    let requiredMemoryBytes: Int64
    let profile: Profile
    /// Higher corrects better; picks the recommendation among those that fit.
    let qualityRank: Int
    /// The languages its makers support officially; nil when it covers too many to list.
    var languages: [String]? = nil
    /// How many languages it covers, as its makers state it: "140+".
    var languageCountText: String = ""

    var downloadURL: URL {
        URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(fileName)")!
    }
}

enum LocalLanguageModelCatalog {
    private static let gigabyte: Int64 = 1_000_000_000

    /// Instruct models that edit text well in many languages and run on Apple silicon.
    /// Sizes and checksums come from `https://huggingface.co/api/models/<repo>/tree/<revision>`.
    static let all: [LocalLanguageModelDescriptor] = [
        LocalLanguageModelDescriptor(
            id: "gemma-3-1b-it-q4_k_m", displayName: "Gemma 3 1B",
            repository: "ggml-org/gemma-3-1b-it-GGUF", revision: "f9c28bcd85737ffc5aef028638d3341d49869c27",
            fileName: "gemma-3-1b-it-Q4_K_M.gguf", sizeBytes: 806_058_240,
            sha256: "8ccc5cd1f1b3602548715ae25a66ed73fd5dc68a210412eea643eb20eb75a135",
            requiredMemoryBytes: 1_300_000_000, profile: .fastest, qualityRank: 1,
            languageCountText: "140+"),
        LocalLanguageModelDescriptor(
            id: "qwen3.5-2b-q4_k_m", displayName: "Qwen3.5 2B",
            repository: "unsloth/Qwen3.5-2B-GGUF", revision: "f6d5376be1edb4d416d56da11e5397a961aca8ae",
            fileName: "Qwen3.5-2B-Q4_K_M.gguf", sizeBytes: 1_280_835_840,
            sha256: "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223",
            requiredMemoryBytes: 1_900_000_000, profile: .fast, qualityRank: 2,
            languageCountText: "201"),
        LocalLanguageModelDescriptor(
            id: "llama-3.2-3b-instruct-q4_k_m", displayName: "Llama 3.2 3B",
            repository: "bartowski/Llama-3.2-3B-Instruct-GGUF", revision: "5ab33fa94d1d04e903623ae72c95d1696f09f9e8",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf", sizeBytes: 2_019_377_696,
            sha256: "6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff",
            requiredMemoryBytes: 2_800_000_000, profile: .balanced, qualityRank: 3,
            languages: ["en", "de", "fr", "it", "pt", "hi", "es", "th"], languageCountText: "8"),
        LocalLanguageModelDescriptor(
            id: "gemma-3-4b-it-qat-q4_0", displayName: "Gemma 3 4B",
            repository: "ggml-org/gemma-3-4b-it-qat-GGUF", revision: "bbcac0d065076c47042838c0675c602411b0dd4c",
            fileName: "gemma-3-4b-it-qat-Q4_0.gguf", sizeBytes: 2_526_080_992,
            sha256: "ee91c3e7a4ab95d8c95672f9fcb58bf236b257e9f217966bcf53a5a6df4ab49a",
            requiredMemoryBytes: 3_200_000_000, profile: .quality, qualityRank: 5,
            languageCountText: "140+"),
        LocalLanguageModelDescriptor(
            id: "qwen3-4b-instruct-2507-q4_k_m", displayName: "Qwen3 4B Instruct",
            repository: "unsloth/Qwen3-4B-Instruct-2507-GGUF", revision: "a06e946bb6b655725eafa393f4a9745d460374c9",
            fileName: "Qwen3-4B-Instruct-2507-Q4_K_M.gguf", sizeBytes: 2_497_281_120,
            sha256: "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597",
            requiredMemoryBytes: 3_400_000_000, profile: .quality, qualityRank: 4,
            languageCountText: "100+"),
    ]

    static func model(id: String?, in catalog: [LocalLanguageModelDescriptor] = all) -> LocalLanguageModelDescriptor? {
        id.flatMap { id in catalog.first { $0.id == id } }
    }

    /// The best model that leaves this Mac three quarters of its memory; the lightest when none does.
    static func recommendedID(physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
                              in catalog: [LocalLanguageModelDescriptor] = all) -> String? {
        let budget = Int64(clamping: physicalMemory / 4)
        return catalog.filter { $0.requiredMemoryBytes <= budget }.max { $0.qualityRank < $1.qualityRank }?.id
            ?? catalog.min { $0.requiredMemoryBytes < $1.requiredMemoryBytes }?.id
    }

    /// More than half of this Mac's memory: other apps may slow down while it runs.
    static func isHeavy(_ model: LocalLanguageModelDescriptor,
                        physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> Bool {
        UInt64(max(model.requiredMemoryBytes, 0)) > physicalMemory / 2
    }

    /// Whether the model officially covers every one of `languages` (codes like "es").
    static func supports(_ model: LocalLanguageModelDescriptor, languages: [String]) -> Bool {
        guard let supported = model.languages else { return true }
        return languages.allSatisfy(supported.contains)
    }

    /// Filters and sorts the list like the speech models': the active model first, then the
    /// downloaded ones, by the chosen order. `matches` decides the search.
    static func filterAndSort(_ catalog: [LocalLanguageModelDescriptor] = all,
                              filterLanguages: [String], downloadedOnly: Bool, sort: WhisperModelSort,
                              recommendedID: String?, selectedID: String?, installed: Set<String>,
                              busy: Set<String> = [],
                              physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
                              matches: (LocalLanguageModelDescriptor) -> Bool = { _ in true }) -> [LocalLanguageModelDescriptor] {
        func stateRank(_ model: LocalLanguageModelDescriptor) -> Int {
            if installed.contains(model.id) { return model.id == selectedID ? 0 : 1 }
            return busy.contains(model.id) ? 2 : 3
        }
        func speedRank(_ profile: LocalLanguageModelDescriptor.Profile) -> Int {
            switch profile { case .fastest: 0; case .fast: 1; case .balanced: 2; case .quality: 3 }
        }
        let filtered = catalog.enumerated().filter { _, model in
            supports(model, languages: filterLanguages)
                && (!downloadedOnly || installed.contains(model.id)) && matches(model)
        }
        return filtered.sorted { lhs, rhs in
            let (a, b) = (lhs.element, rhs.element)
            let keys: ([Int], [Int])
            switch sort {
            case .recommended:
                keys = ([stateRank(a), a.id == recommendedID ? 0 : 1, isHeavy(a, physicalMemory: physicalMemory) ? 1 : 0, -a.qualityRank],
                        [stateRank(b), b.id == recommendedID ? 0 : 1, isHeavy(b, physicalMemory: physicalMemory) ? 1 : 0, -b.qualityRank])
            case .size: keys = ([Int(clamping: a.sizeBytes)], [Int(clamping: b.sizeBytes)])
            case .accuracy: keys = ([-a.qualityRank, Int(clamping: a.sizeBytes)], [-b.qualityRank, Int(clamping: b.sizeBytes)])
            case .speed: keys = ([speedRank(a.profile), Int(clamping: a.sizeBytes)], [speedRank(b.profile), Int(clamping: b.sizeBytes)])
            }
            return keys.0 != keys.1 ? keys.0.lexicographicallyPrecedes(keys.1) : lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Installed first, then by size, as the speech models are.
    static func ordered(_ catalog: [LocalLanguageModelDescriptor] = all, installed: Set<String>) -> [LocalLanguageModelDescriptor] {
        catalog.enumerated().sorted { lhs, rhs in
            let (a, b) = (installed.contains(lhs.element.id), installed.contains(rhs.element.id))
            if a != b { return a }
            if lhs.element.sizeBytes != rhs.element.sizeBytes { return lhs.element.sizeBytes < rhs.element.sizeBytes }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }
}
