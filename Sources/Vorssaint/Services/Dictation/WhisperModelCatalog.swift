// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

// MARK: - Catalog

enum WhisperModelCatalog {
    static let repositoryURL = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/main/")!
    static let heavySpeedRank = 5

    static let all: [WhisperModelDescriptor] = [
        model("tiny", "Tiny", 77_691_713, "be07e048e1e599ad46341c8d2a135645097a538221678b7acdd1b1919c6e1b21", 273, true, .none, 1, 10),
        model("tiny.en", "Tiny.en", 77_704_715, "921e4cf8686fdd993dcd081a5da5b6c365bfde1162e72b08d75ac75289920b1f", 273, false, .none, 1, 10),
        model("base", "Base", 147_951_465, "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe", 388, true, .none, 2, 9),
        model("base.en", "Base.en", 147_964_211, "a03779c86df3323075f5e796cb2ce5029f00ec8869eee3fdfb897afe36c6d002", 388, false, .none, 2, 9),
        model("small-q5_1", "Small Q5_1", 190_085_487, "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb", 554, true, .q5_1, 3, 8),
        model("small", "Small", 487_601_967, "1be3a9b2063867b937e64e2ec7483364a79917e157fa98c5d94b5c1fffea987b", 852, true, .none, 4, 7),
        model("small.en", "Small.en", 487_614_201, "c6138d6d58ecc8322097e0f987c32f1be8bb0a18532a3f88f734d1bbf9c41e5d", 852, false, .none, 4, 7),
        model("large-v3-turbo-q5_0", "Large v3 Turbo Q5_0", 574_041_195, "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2", 1_379, true, .q5_0, 5, 4),
        model("large-v3-turbo-q8_0", "Large v3 Turbo Q8_0", 874_188_075, "317eb69c11673c9de1e1f0d459b253999804ec71ac4c23c17ecf5fbe24e259a1", 1_679, true, .q8_0, 6, 3),
        model("large-v3-turbo", "Large v3 Turbo", 1_624_555_275, "1fc70f774d38eb169993ac391eea357ef47c88757ef72ee5943879b7e8e2bc69", 2_430, true, .none, 6, 3),
        model("medium-q5_0", "Medium Q5_0", 539_212_467, "19fea4b380c3a618ec4723c3eef2eb785ffba0d0538cf43f8f235e7b3b34220f", 1_105, true, .q5_0, 7, 6),
        model("medium", "Medium", 1_533_763_059, "6c14d5adee5f86394037b4e4e8b59f1673b6cee10e3cf0b11bbdbee79c156208", 2_100, true, .none, 8, 5),
        model("medium.en", "Medium.en", 1_533_774_781, "cc37e93478338ec7700281a7ac30a10128929eb8f427dda2e865faa8f6da4356", 2_100, false, .none, 8, 5),
        model("large-v3-q5_0", "Large v3 Q5_0", 1_081_140_203, "d75795ecff3f83b5faa89d1900604ad8c780abd5739fae406de19f23ecd98ad1", 1_886, true, .q5_0, 9, 2),
        model("large-v3", "Large v3", 3_095_033_483, "64d182b440b98d5203c4f9bd541544d84c605196c4f7b845dfa11fb23594d1e2", 3_900, true, .none, 10, 1),
    ]

    static func model(id: String?) -> WhisperModelDescriptor? {
        guard let id, !id.isEmpty else { return nil }
        return all.first { $0.id == id }
    }

    static func isHeavy(_ model: WhisperModelDescriptor) -> Bool { model.speedRank >= heavySpeedRank }

    static func recommendationOrder(for language: DictationLanguage) -> [String] {
        language.languageCode == "en"
            ? ["large-v3-turbo-q5_0", "small.en", "base.en", "tiny.en"]
            : ["large-v3-turbo-q5_0", "small-q5_1", "base", "tiny"]
    }

    private static func model(_ id: String, _ name: String, _ size: Int64, _ sha256: String,
                              _ memoryMB: Int64, _ multilingual: Bool, _ quantization: WhisperQuantization,
                              _ speed: Int, _ accuracy: Int) -> WhisperModelDescriptor {
        let fileName = "ggml-\(id).bin"
        return WhisperModelDescriptor(
            id: id, displayName: name, fileName: fileName,
            downloadURL: repositoryURL.appendingPathComponent(fileName),
            sizeBytes: size, sha256: sha256, requiredMemoryBytes: memoryMB * 1_000_000,
            isMultilingual: multilingual, quantization: quantization, speedRank: speed, accuracyRank: accuracy)
    }
}

// MARK: - System capabilities & compatibility

enum DictationCPUArchitecture: String, Equatable, Sendable {
    case appleSilicon, intel, unknown

    static func current() -> Self {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0, value == 1 { return .appleSilicon }
        #if arch(x86_64)
        return .intel
        #elseif arch(arm64)
        return .appleSilicon
        #else
        return .unknown
        #endif
    }
}

struct DictationSystemCapabilities: Equatable, Sendable {
    var physicalMemoryBytes: Int64
    var availableDiskBytes: Int64?
    var architecture: DictationCPUArchitecture
    var operatingSystemMajorVersion: Int
    var activeProcessorCount: Int

    static func current(modelsDirectory: URL?) -> Self {
        let info = ProcessInfo.processInfo
        return Self(
            physicalMemoryBytes: Int64(clamping: info.physicalMemory),
            availableDiskBytes: modelsDirectory.flatMap(availableDiskBytes(at:)),
            architecture: .current(),
            operatingSystemMajorVersion: info.operatingSystemVersion.majorVersion,
            activeProcessorCount: info.activeProcessorCount)
    }

    static func availableDiskBytes(at url: URL) -> Int64? {
        var probe = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            guard parent.path != probe.path else { return nil }
            probe = parent
        }
        guard let capacity = (try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage, capacity >= 0
        else { return nil }
        return capacity
    }
}

enum WhisperModelCompatibilityEvaluator {
    static let minimumOperatingSystemMajorVersion = 14
    static let downloadHeadroomBytes: Int64 = 256 * 1_024 * 1_024
    static let minimumProcessorsForHeavyModels = 4

    static func requiredDiskBytes(for model: WhisperModelDescriptor) -> Int64 {
        model.sizeBytes + downloadHeadroomBytes
    }

    static func evaluate(_ model: WhisperModelDescriptor,
                         on capabilities: DictationSystemCapabilities,
                         isInstalled: Bool = false) -> WhisperModelCompatibility {
        if capabilities.architecture == .unknown { return .incompatible(.unsupportedArchitecture) }
        if capabilities.operatingSystemMajorVersion < minimumOperatingSystemMajorVersion {
            return .incompatible(.operatingSystemTooOld(minimumMajorVersion: minimumOperatingSystemMajorVersion))
        }
        let required = model.requiredMemoryBytes, physical = capabilities.physicalMemoryBytes
        if required > physical / 2 || physical <= 0 {
            return .incompatible(.insufficientMemory(requiredBytes: required, physicalBytes: physical))
        }
        if !isInstalled, let available = capabilities.availableDiskBytes {
            let needed = requiredDiskBytes(for: model)
            if available < needed {
                return .incompatible(.insufficientDiskSpace(requiredBytes: needed, availableBytes: available))
            }
        }
        if required > physical / 4 { return .slow(.limitedMemory(requiredBytes: required, physicalBytes: physical)) }
        if WhisperModelCatalog.isHeavy(model),
           capabilities.architecture == .intel || capabilities.activeProcessorCount < minimumProcessorsForHeavyModels {
            return .slow(.limitedProcessor)
        }
        return .compatible
    }

    static func recommendedModel(in models: [WhisperModelDescriptor],
                                 on capabilities: DictationSystemCapabilities,
                                 installedIDs: Set<String> = [],
                                 language: DictationLanguage = .automatic) -> WhisperModelDescriptor? {
        let verdicts = WhisperModelCatalog.recommendationOrder(for: language)
            .compactMap { id in models.first { $0.id == id } }
            .map { ($0, evaluate($0, on: capabilities, isInstalled: installedIDs.contains($0.id))) }
        return verdicts.first { $0.1 == .compatible }?.0 ?? verdicts.first { $0.1.canRun }?.0
    }

    static func compatibilities(of models: [WhisperModelDescriptor],
                                on capabilities: DictationSystemCapabilities,
                                installedIDs: Set<String> = [],
                                language: DictationLanguage = .automatic) -> [String: WhisperModelCompatibility] {
        var result = Dictionary(uniqueKeysWithValues: models.map {
            ($0.id, evaluate($0, on: capabilities, isInstalled: installedIDs.contains($0.id)))
        })
        if let rec = recommendedModel(in: models, on: capabilities, installedIDs: installedIDs, language: language),
           result[rec.id] == .compatible {
            result[rec.id] = .recommended
        }
        return result
    }
}
