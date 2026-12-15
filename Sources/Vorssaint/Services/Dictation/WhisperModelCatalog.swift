// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The ggml Whisper models Dictation offers to download. None ships with the
/// app and none is installed by default: the user picks one in Settings.
///
/// Every file comes from the whisper.cpp model repository on Hugging Face.
/// Sizes and SHA-256 digests were read from
/// `https://huggingface.co/api/models/ggerganov/whisper.cpp/tree/main`
/// (`size` and `lfs.oid` of each `ggml-*.bin`), so a download is accepted only
/// when it is byte-for-byte the published file.
///
/// Memory is what whisper.cpp needs while transcribing. The full-precision
/// tiny, base, small, medium and large figures are the ones the whisper.cpp
/// README documents (~273 MB, ~388 MB, ~852 MB, ~2.1 GB, ~3.9 GB). The README
/// has no figure for quantized or Turbo files, so theirs keep the same working
/// memory on top of the weights as the full model of the same family: the
/// documented figure minus the bytes the smaller file saves.
enum WhisperModelCatalog {
    /// Where every catalog file is downloaded from.
    static let repositoryURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/")!

    /// Models at or beyond this speed rank run the medium or the large
    /// encoder: fine on Apple Silicon, slow on an Intel CPU or with few cores.
    static let heavySpeedRank = 5

    /// The catalog in display order, fastest first.
    static let all: [WhisperModelDescriptor] = [
        model("tiny", "Tiny", size: 77_691_713,
              sha256: "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21",
              memoryMB: 273, multilingual: true, speed: 1, accuracy: 10),
        model("tiny.en", "Tiny.en", size: 77_704_715,
              sha256: "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f",
              memoryMB: 273, multilingual: false, speed: 1, accuracy: 10),
        model("base", "Base", size: 147_951_465,
              sha256: "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe",
              memoryMB: 388, multilingual: true, speed: 2, accuracy: 9),
        model("base.en", "Base.en", size: 147_964_211,
              sha256: "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002",
              memoryMB: 388, multilingual: false, speed: 2, accuracy: 9),
        // 852 MB documented for small, less the 297.5 MB the Q5_1 file saves.
        model("small-q5_1", "Small Q5_1", size: 190_085_487,
              sha256: "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb",
              memoryMB: 554, multilingual: true, quantization: .q5_1, speed: 3, accuracy: 8),
        model("small", "Small", size: 487_601_967,
              sha256: "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b",
              memoryMB: 852, multilingual: true, speed: 4, accuracy: 7),
        model("small.en", "Small.en", size: 487_614_201,
              sha256: "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d",
              memoryMB: 852, multilingual: false, speed: 4, accuracy: 7),
        // Turbo keeps the large-v3 encoder and has 4 decoder layers instead
        // of 32: close to large-v3 accuracy at a fraction of the decode time.
        // 3.9 GB documented for large, less the bytes each Turbo file saves.
        model("large-v3-turbo-q5_0", "Large v3 Turbo Q5_0", size: 574_041_195,
              sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
              memoryMB: 1_379, multilingual: true, quantization: .q5_0, speed: 5, accuracy: 4),
        model("large-v3-turbo-q8_0", "Large v3 Turbo Q8_0", size: 874_188_075,
              sha256: "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1",
              memoryMB: 1_679, multilingual: true, quantization: .q8_0, speed: 6, accuracy: 3),
        model("large-v3-turbo", "Large v3 Turbo", size: 1_624_555_275,
              sha256: "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69",
              memoryMB: 2_430, multilingual: true, speed: 6, accuracy: 3),
        // 2.1 GB documented for medium, less the 994.6 MB the Q5_0 file saves.
        model("medium-q5_0", "Medium Q5_0", size: 539_212_467,
              sha256: "19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f",
              memoryMB: 1_105, multilingual: true, quantization: .q5_0, speed: 7, accuracy: 6),
        model("medium", "Medium", size: 1_533_763_059,
              sha256: "6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208",
              memoryMB: 2_100, multilingual: true, speed: 8, accuracy: 5),
        model("medium.en", "Medium.en", size: 1_533_774_781,
              sha256: "cc37e93478338ec7700281a7ac30a10128929eb8f427dda2e865faa8f6da4356",
              memoryMB: 2_100, multilingual: false, speed: 8, accuracy: 5),
        // 3.9 GB documented for large, less the 2.01 GB the Q5_0 file saves.
        model("large-v3-q5_0", "Large v3 Q5_0", size: 1_081_140_203,
              sha256: "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1",
              memoryMB: 1_886, multilingual: true, quantization: .q5_0, speed: 9, accuracy: 2),
        model("large-v3", "Large v3", size: 3_095_033_483,
              sha256: "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2",
              memoryMB: 3_900, multilingual: true, speed: 10, accuracy: 1),
    ]

    /// The catalog entry for a stored model id, nil for an unknown or empty one.
    static func model(id: String?) -> WhisperModelDescriptor? {
        guard let id, !id.isEmpty else { return nil }
        return all.first { $0.id == id }
    }

    /// Whether a model runs the medium or the large encoder.
    static func isHeavy(_ model: WhisperModelDescriptor) -> Bool {
        model.speedRank >= heavySpeedRank
    }

    /// The models most worth suggesting first, best first. `WhisperModelCompatibilityEvaluator`
    /// recommends the first one this Mac runs without a caveat. An English
    /// dictation gets the English-only small and base models, which are more
    /// accurate in English than their multilingual twins.
    static func recommendationOrder(for language: DictationLanguage) -> [String] {
        language.languageCode == "en"
            ? ["large-v3-turbo-q5_0", "small.en", "base.en", "tiny.en"]
            : ["large-v3-turbo-q5_0", "small-q5_1", "base", "tiny"]
    }

    private static func model(_ id: String, _ displayName: String, size: Int64, sha256: String,
                              memoryMB: Int64, multilingual: Bool,
                              quantization: WhisperQuantization = .none,
                              speed: Int, accuracy: Int) -> WhisperModelDescriptor {
        let fileName = "ggml-\(id).bin"
        return WhisperModelDescriptor(
            id: id,
            displayName: displayName,
            fileName: fileName,
            downloadURL: repositoryURL.appendingPathComponent(fileName),
            sizeBytes: size,
            sha256: sha256,
            requiredMemoryBytes: memoryMB * 1_000_000,
            isMultilingual: multilingual,
            quantization: quantization,
            speedRank: speed,
            accuracyRank: accuracy)
    }
}
