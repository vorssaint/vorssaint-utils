// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// A language model Dictation can download to correct transcripts on this Mac, run by the
/// bundled llama.cpp helper (`LocalLanguageModelRunner`). Each file is pinned to one
/// Hugging Face revision with its exact size and SHA-256.
struct LocalLanguageModelDescriptor: Identifiable, Hashable, Sendable {
    /// What the model trades: shown as a one-line hint under its name.
    enum Profile: String, Sendable {
        case fastest, fast, balanced, quality
        /// Seven billion parameters or more: slower to answer and never recommended, for Macs
        /// with plenty of memory.
        case large
    }

    let id: String
    let displayName: String
    /// The company that trained it, not who converted it to GGUF.
    let vendor: DictationModelVendor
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
    /// Instruct models that edit text well in many languages and run on Apple silicon, from
    /// companies whose licenses allow any use (no non-commercial ones, like Cohere's Command R7B and
    /// Aya). Sizes and checksums come from `https://huggingface.co/api/models/<repo>/tree/<revision>`;
    /// languages from each model card (none listed when the card doesn't state them).
    static let all: [LocalLanguageModelDescriptor] = [
        LocalLanguageModelDescriptor(
            id: "qwen3.5-0.8b-q4_k_m", displayName: "Qwen3.5 0.8B", vendor: .alibaba,
            repository: "unsloth/Qwen3.5-0.8B-GGUF", revision: "6ab461498e2023f6e3c1baea90a8f0fe38ab64d0",
            fileName: "Qwen3.5-0.8B-Q4_K_M.gguf", sizeBytes: 532_517_120,
            sha256: "bd258782e35f7f458f8aced1adc053e6e92e89bc735ba3be89d38a06121dc517",
            requiredMemoryBytes: 950_000_000, profile: .fastest, qualityRank: 5,
            languageCountText: "201"),
        LocalLanguageModelDescriptor(
            id: "llama-3.2-1b-instruct-q4_k_m", displayName: "Llama 3.2 1B", vendor: .meta,
            repository: "bartowski/Llama-3.2-1B-Instruct-GGUF", revision: "067b946cf014b7c697f3654f621d577a3e3afd1c",
            fileName: "Llama-3.2-1B-Instruct-Q4_K_M.gguf", sizeBytes: 807_694_464,
            sha256: "6f85a640a97cf2bf5b8e764087b1e83da0fdb51d7c9fab7d0fece9385611df83",
            requiredMemoryBytes: 1_300_000_000, profile: .fastest, qualityRank: 8,
            languages: ["en", "de", "fr", "it", "pt", "hi", "es", "th"], languageCountText: "8"),
        LocalLanguageModelDescriptor(
            id: "gemma-3-1b-it-q4_k_m", displayName: "Gemma 3 1B", vendor: .google,
            repository: "ggml-org/gemma-3-1b-it-GGUF", revision: "f9c28bcd85737ffc5aef028638d3341d49869c27",
            fileName: "gemma-3-1b-it-Q4_K_M.gguf", sizeBytes: 806_058_240,
            sha256: "8ccc5cd1f1b3602548715ae25a66ed73fd5dc68a210412eea643eb20eb75a135",
            requiredMemoryBytes: 1_300_000_000, profile: .fastest, qualityRank: 10,
            languageCountText: "140+"),
        LocalLanguageModelDescriptor(
            id: "qwen3.5-2b-q4_k_m", displayName: "Qwen3.5 2B", vendor: .alibaba,
            repository: "unsloth/Qwen3.5-2B-GGUF", revision: "f6d5376be1edb4d416d56da11e5397a961aca8ae",
            fileName: "Qwen3.5-2B-Q4_K_M.gguf", sizeBytes: 1_280_835_840,
            sha256: "aaf42c8b7c3cab2bf3d69c355048d4a0ee9973d48f16c731c0520ee914699223",
            requiredMemoryBytes: 1_900_000_000, profile: .fast, qualityRank: 20,
            languageCountText: "201"),
        LocalLanguageModelDescriptor(
            id: "smollm3-3b-q4_k_m", displayName: "SmolLM3 3B", vendor: .huggingFace,
            repository: "ggml-org/SmolLM3-3B-GGUF", revision: "4965cb60b150737b68a0408c36aeefb65078f894",
            fileName: "SmolLM3-Q4_K_M.gguf", sizeBytes: 1_915_305_312,
            sha256: "8334b850b7bd46238c16b0c550df2138f0889bf433809008cc17a8b05761863e",
            requiredMemoryBytes: 2_600_000_000, profile: .balanced, qualityRank: 22,
            languages: ["en", "fr", "es", "de", "it", "pt"], languageCountText: "6"),
        LocalLanguageModelDescriptor(
            id: "granite-4.0-micro-q4_k_m", displayName: "Granite 4.0 Micro", vendor: .ibm,
            repository: "ibm-granite/granite-4.0-micro-GGUF", revision: "55cded3dcb8ab9f0fdd5373f4e960ffb7fda1c61",
            fileName: "granite-4.0-micro-Q4_K_M.gguf", sizeBytes: 2_099_502_528,
            sha256: "97c417dcc0534b0737c74016fb2af083cb17c3b51eaac621192d23961b7024eb",
            requiredMemoryBytes: 2_800_000_000, profile: .balanced, qualityRank: 24,
            languages: ["en", "de", "es", "fr", "ja", "pt", "ar", "cs", "it", "ko", "nl", "zh"], languageCountText: "12"),
        LocalLanguageModelDescriptor(
            id: "ministral-3-3b-instruct-2512-q4_k_m", displayName: "Ministral 3 3B", vendor: .mistral,
            repository: "mistralai/Ministral-3-3B-Instruct-2512-GGUF", revision: "eb599d408350ea2bb60452cb86be7c7b2fc28227",
            fileName: "Ministral-3-3B-Instruct-2512-Q4_K_M.gguf", sizeBytes: 2_147_023_008,
            sha256: "9ed150d4367e68df0ac8e1540f6ddc65b42d0ee26378329d1ecbca60f93fc5f8",
            requiredMemoryBytes: 2_800_000_000, profile: .balanced, qualityRank: 28,
            languages: ["en", "fr", "es", "de", "it", "pt", "nl", "zh", "ja", "ko", "ar"], languageCountText: "11"),
        LocalLanguageModelDescriptor(
            id: "llama-3.2-3b-instruct-q4_k_m", displayName: "Llama 3.2 3B", vendor: .meta,
            repository: "bartowski/Llama-3.2-3B-Instruct-GGUF", revision: "5ab33fa94d1d04e903623ae72c95d1696f09f9e8",
            fileName: "Llama-3.2-3B-Instruct-Q4_K_M.gguf", sizeBytes: 2_019_377_696,
            sha256: "6c1a2b41161032677be168d354123594c0e6e67d2b9227c84f296ad037c728ff",
            requiredMemoryBytes: 2_800_000_000, profile: .balanced, qualityRank: 30,
            languages: ["en", "de", "fr", "it", "pt", "hi", "es", "th"], languageCountText: "8"),
        LocalLanguageModelDescriptor(
            id: "phi-4-mini-instruct-q4_k_m", displayName: "Phi-4 mini", vendor: .microsoft,
            repository: "bartowski/microsoft_Phi-4-mini-instruct-GGUF", revision: "7ff82c2aaa4dde30121698a973765f39be5288c0",
            fileName: "microsoft_Phi-4-mini-instruct-Q4_K_M.gguf", sizeBytes: 2_491_874_688,
            sha256: "01999f17c39cc3074afae5e9c539bc82d45f2dd7faa3917c66cbef76fce8c0c2",
            requiredMemoryBytes: 3_300_000_000, profile: .balanced, qualityRank: 32,
            languages: ["ar", "zh", "cs", "da", "nl", "en", "fi", "fr", "de", "he", "hu", "it", "ja", "ko", "nb", "pl", "pt", "ru", "es", "sv", "th", "tr", "uk"], languageCountText: "23"),
        LocalLanguageModelDescriptor(
            id: "nemotron-3-nano-4b-q4_k_m", displayName: "Nemotron 3 Nano 4B", vendor: .nvidia,
            repository: "nvidia/NVIDIA-Nemotron-3-Nano-4B-GGUF", revision: "ba223d14e45525f7fae81db77ea8cabeb2fc6c25",
            fileName: "NVIDIA-Nemotron3-Nano-4B-Q4_K_M.gguf", sizeBytes: 2_837_072_864,
            sha256: "be5d9a656a51922f24f1f09a759cebb694e1f5d9728bf0ef9f8c972c5a0b5ef2",
            requiredMemoryBytes: 3_400_000_000, profile: .quality, qualityRank: 34,
            languages: ["en"], languageCountText: "1"),
        LocalLanguageModelDescriptor(
            id: "gemma-4-e2b-it-qat-q4_0", displayName: "Gemma 4 E2B", vendor: .google,
            repository: "google/gemma-4-E2B-it-qat-q4_0-gguf", revision: "675cff42a74c774d6cb76f76d8eacb49b48c9b93",
            fileName: "gemma-4-E2B_q4_0-it.gguf", sizeBytes: 3_349_516_256,
            sha256: "fa401b55b07ee70a54c6dae3903c783a6e65064312529ea57175cb5f8dec6634",
            requiredMemoryBytes: 3_900_000_000, profile: .balanced, qualityRank: 36,
            languageCountText: "35+"),
        LocalLanguageModelDescriptor(
            id: "qwen3-4b-instruct-2507-q4_k_m", displayName: "Qwen3 4B Instruct", vendor: .alibaba,
            repository: "unsloth/Qwen3-4B-Instruct-2507-GGUF", revision: "a06e946bb6b655725eafa393f4a9745d460374c9",
            fileName: "Qwen3-4B-Instruct-2507-Q4_K_M.gguf", sizeBytes: 2_497_281_120,
            sha256: "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597",
            requiredMemoryBytes: 3_400_000_000, profile: .quality, qualityRank: 40,
            languageCountText: "100+"),
        LocalLanguageModelDescriptor(
            id: "qwen3.5-4b-q4_k_m", displayName: "Qwen3.5 4B", vendor: .alibaba,
            repository: "unsloth/Qwen3.5-4B-GGUF", revision: "e87f176479d0855a907a41277aca2f8ee7a09523",
            fileName: "Qwen3.5-4B-Q4_K_M.gguf", sizeBytes: 2_740_937_888,
            sha256: "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4",
            requiredMemoryBytes: 3_400_000_000, profile: .quality, qualityRank: 45,
            languageCountText: "201"),
        LocalLanguageModelDescriptor(
            id: "gemma-4-e4b-it-qat-q4_0", displayName: "Gemma 4 E4B", vendor: .google,
            repository: "google/gemma-4-E4B-it-qat-q4_0-gguf", revision: "4b4a2c1d584be7264f87aac328a1bc739ce81b6c",
            fileName: "gemma-4-E4B_q4_0-it.gguf", sizeBytes: 5_154_941_280,
            sha256: "676c35070db6dbe52f93e9c864ee0fba4eddea94b9c875d9cb10daff453fbaee",
            requiredMemoryBytes: 5_800_000_000, profile: .quality, qualityRank: 48,
            languageCountText: "35+"),
        LocalLanguageModelDescriptor(
            id: "gemma-3-4b-it-qat-q4_0", displayName: "Gemma 3 4B", vendor: .google,
            repository: "ggml-org/gemma-3-4b-it-qat-GGUF", revision: "bbcac0d065076c47042838c0675c602411b0dd4c",
            fileName: "gemma-3-4b-it-qat-Q4_0.gguf", sizeBytes: 2_526_080_992,
            sha256: "ee91c3e7a4ab95d8c95672f9fcb58bf236b257e9f217966bcf53a5a6df4ab49a",
            requiredMemoryBytes: 3_200_000_000, profile: .quality, qualityRank: 50,
            languageCountText: "140+"),
        LocalLanguageModelDescriptor(
            id: "granite-4.0-h-tiny-q4_k_m", displayName: "Granite 4.0 H Tiny", vendor: .ibm,
            repository: "ibm-granite/granite-4.0-h-tiny-GGUF", revision: "240a43d5efe7bdcfa4205b0019bb95e4cc6e5315",
            fileName: "granite-4.0-h-tiny-Q4_K_M.gguf", sizeBytes: 4_230_976_352,
            sha256: "5a38b08c441ae1adbafb1d2b8a7167e0d48734d83af68b268cefea1eec553dcd",
            requiredMemoryBytes: 4_800_000_000, profile: .large, qualityRank: 60,
            languages: ["en", "de", "es", "fr", "ja", "pt", "ar", "cs", "it", "ko", "nl", "zh"], languageCountText: "12"),
        LocalLanguageModelDescriptor(
            id: "llama-3.1-8b-instruct-q4_k_m", displayName: "Llama 3.1 8B", vendor: .meta,
            repository: "bartowski/Meta-Llama-3.1-8B-Instruct-GGUF", revision: "bf5b95e96dac0462e2a09145ec66cae9a3f12067",
            fileName: "Meta-Llama-3.1-8B-Instruct-Q4_K_M.gguf", sizeBytes: 4_920_739_232,
            sha256: "7b064f5842bf9532c91456deda288a1b672397a54fa729aa665952863033557c",
            requiredMemoryBytes: 5_800_000_000, profile: .large, qualityRank: 62,
            languages: ["en", "de", "fr", "it", "pt", "hi", "es", "th"], languageCountText: "8"),
        LocalLanguageModelDescriptor(
            id: "deepseek-r1-0528-qwen3-8b-q4_k_m", displayName: "DeepSeek R1 Qwen3 8B", vendor: .deepSeek,
            repository: "unsloth/DeepSeek-R1-0528-Qwen3-8B-GGUF", revision: "eb48357c179d34dbf515983f798dfb8752a0f261",
            fileName: "DeepSeek-R1-0528-Qwen3-8B-Q4_K_M.gguf", sizeBytes: 5_027_785_216,
            sha256: "a86349a4180c4e6bb43f874c29c404fa2be3f90b15509bd6d86f697dba724ec1",
            requiredMemoryBytes: 5_900_000_000, profile: .large, qualityRank: 64),
        LocalLanguageModelDescriptor(
            id: "ministral-3-8b-instruct-2512-q4_k_m", displayName: "Ministral 3 8B", vendor: .mistral,
            repository: "mistralai/Ministral-3-8B-Instruct-2512-GGUF", revision: "0102285ad796bd99af90f58de616092e5630e970",
            fileName: "Ministral-3-8B-Instruct-2512-Q4_K_M.gguf", sizeBytes: 5_198_911_904,
            sha256: "33e7a72cf5e6e2cfc2f2847075acc013d68bba023e35310cef86b5cf8fdca761",
            requiredMemoryBytes: 6_000_000_000, profile: .large, qualityRank: 66,
            languages: ["en", "fr", "es", "de", "it", "pt", "nl", "zh", "ja", "ko", "ar"], languageCountText: "11"),
        LocalLanguageModelDescriptor(
            id: "qwen3.5-9b-q4_k_m", displayName: "Qwen3.5 9B", vendor: .alibaba,
            repository: "unsloth/Qwen3.5-9B-GGUF", revision: "3885219b6810b007914f3a7950a8d1b469d598a5",
            fileName: "Qwen3.5-9B-Q4_K_M.gguf", sizeBytes: 5_680_522_464,
            sha256: "03b74727a860a56338e042c4420bb3f04b2fec5734175f4cb9fa853daf52b7e8",
            requiredMemoryBytes: 6_400_000_000, profile: .large, qualityRank: 70,
            languageCountText: "201"),
        LocalLanguageModelDescriptor(
            id: "gemma-4-12b-it-qat-q4_0", displayName: "Gemma 4 12B", vendor: .google,
            repository: "google/gemma-4-12B-it-qat-q4_0-gguf", revision: "29d097773436b69ff9feafd636ab4cf873786537",
            fileName: "gemma-4-12b-it-qat-q4_0.gguf", sizeBytes: 6_975_879_296,
            sha256: "93567e57a8fe10b23569b9d9ec38cd005deedf71e29477c421a4b83f418a538b",
            requiredMemoryBytes: 8_000_000_000, profile: .large, qualityRank: 72,
            languageCountText: "35+"),
        LocalLanguageModelDescriptor(
            id: "gpt-oss-20b-mxfp4", displayName: "gpt-oss 20B", vendor: .openAI,
            repository: "ggml-org/gpt-oss-20b-GGUF", revision: "41e8a94d15d62070b36cf4553a0250717ecf46b8",
            fileName: "gpt-oss-20b-MXFP4.gguf", sizeBytes: 12_109_566_624,
            sha256: "27cd6c432c7672cb812a92f611cf3ba7bbc35928262bb1e1253ff4ee6ae35901",
            requiredMemoryBytes: 13_200_000_000, profile: .large, qualityRank: 74),
    ]

    static func model(id: String?, in catalog: [LocalLanguageModelDescriptor] = all) -> LocalLanguageModelDescriptor? {
        id.flatMap { id in catalog.first { $0.id == id } }
    }

    /// The best model short of the large ones that leaves this Mac three quarters of its memory;
    /// the lightest when none does.
    static func recommendedID(physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
                              in catalog: [LocalLanguageModelDescriptor] = all) -> String? {
        let budget = Int64(clamping: physicalMemory / 4)
        return catalog.filter { $0.profile != .large && $0.requiredMemoryBytes <= budget }
            .max { $0.qualityRank < $1.qualityRank }?.id
            ?? catalog.min { $0.requiredMemoryBytes < $1.requiredMemoryBytes }?.id
    }

    /// More than this Mac's memory: it can't load without swapping, so it isn't offered for download.
    static func exceedsMemory(_ model: LocalLanguageModelDescriptor,
                              physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory) -> Bool {
        UInt64(max(model.requiredMemoryBytes, 0)) > physicalMemory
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
                              filterLanguages: [String], vendor: DictationModelVendor? = nil,
                              downloadedOnly: Bool, sort: WhisperModelSort,
                              recommendedID: String?, selectedID: String?, installed: Set<String>,
                              busy: Set<String> = [],
                              physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
                              matches: (LocalLanguageModelDescriptor) -> Bool = { _ in true }) -> [LocalLanguageModelDescriptor] {
        func stateRank(_ model: LocalLanguageModelDescriptor) -> Int {
            if installed.contains(model.id) { return model.id == selectedID ? 0 : 1 }
            return busy.contains(model.id) ? 2 : 3
        }
        func speedRank(_ profile: LocalLanguageModelDescriptor.Profile) -> Int {
            switch profile { case .fastest: 0; case .fast: 1; case .balanced: 2; case .quality: 3; case .large: 4 }
        }
        let filtered = catalog.enumerated().filter { _, model in
            supports(model, languages: filterLanguages)
                && (vendor == nil || model.vendor == vendor)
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
