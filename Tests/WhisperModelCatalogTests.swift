// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The Whisper catalog's integrity and the compatibility rules that decide
/// which models suit a Mac.
enum WhisperModelCatalogTests {
    static func run(_ suite: TestSuite) {
        catalogIntegrity(suite)
        compatibilityBoundaries(suite)
        recommendation(suite)
        capabilitiesProbe(suite)
    }

    private static let gigabyte: Int64 = 1_000_000_000
    private static let gibibyte: Int64 = 1_073_741_824

    private static func mac(memory: Int64 = 16 * 1_073_741_824,
                            disk: Int64? = 500 * 1_000_000_000,
                            architecture: DictationCPUArchitecture = .appleSilicon,
                            os: Int = 15,
                            cores: Int = 8) -> DictationSystemCapabilities {
        DictationSystemCapabilities(physicalMemoryBytes: memory, availableDiskBytes: disk,
                                    architecture: architecture, operatingSystemMajorVersion: os,
                                    activeProcessorCount: cores)
    }

    private static func catalogModel(_ id: String) -> WhisperModelDescriptor {
        WhisperModelCatalog.model(id: id)!
    }

    // MARK: - Catalog

    private static func catalogIntegrity(_ suite: TestSuite) {
        let all = WhisperModelCatalog.all
        suite.expect(Set(all.map(\.id)).count == all.count && Set(all.map(\.fileName)).count == all.count,
                     "every Whisper model has a unique id and file name")
        let required = ["tiny", "tiny.en", "base", "base.en", "small", "small.en", "medium", "medium.en",
                        "large-v3", "large-v3-turbo", "large-v3-turbo-q5_0", "medium-q5_0", "small-q5_1"]
        suite.expect(required.allSatisfy { WhisperModelCatalog.model(id: $0) != nil },
                     "the catalog offers the standard, English-only and quantized models")
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        for model in all {
            suite.expect(model.fileName == "ggml-\(model.id).bin",
                         "\(model.id) is stored under its ggml file name")
            suite.expect(model.downloadURL.scheme == "https" && model.downloadURL.host == "huggingface.co"
                         && model.downloadURL.path == "/ggerganov/whisper.cpp/resolve/main/\(model.fileName)",
                         "\(model.id) downloads over HTTPS from the whisper.cpp repository on Hugging Face")
            suite.expect(model.sizeBytes > 0 && model.requiredMemoryBytes > model.sizeBytes,
                         "\(model.id) has a size and needs more memory than its weights")
            suite.expect(model.sha256.count == 64
                         && model.sha256.unicodeScalars.allSatisfy(hex.contains),
                         "\(model.id) has a lower-case hex SHA-256")
            suite.expect(model.speedRank >= 1 && model.accuracyRank >= 1 && !model.displayName.isEmpty,
                         "\(model.id) has a name and ranks")
            suite.expect(model.isMultilingual == !model.id.contains(".en"),
                         "\(model.id) is English-only exactly when its id says so")
            let suffix = model.id.split(separator: "-").last.map(String.init) ?? ""
            let quantization = WhisperQuantization(rawValue: suffix) ?? .none
            suite.expect(model.quantization == quantization,
                         "\(model.id) declares the quantization its file name carries")
        }
        suite.expect(Set(all.map(\.sha256)).count == all.count,
                     "no two catalog files share a digest")
        suite.expect(catalogModel("large-v3").accuracyRank == all.map(\.accuracyRank).min()
                     && catalogModel("tiny").speedRank == all.map(\.speedRank).min()
                     && catalogModel("tiny").accuracyRank == all.map(\.accuracyRank).max(),
                     "large-v3 ranks most accurate and tiny fastest but least accurate")
        suite.expect(catalogModel("large-v3-turbo-q5_0").sizeBytes < catalogModel("large-v3-turbo").sizeBytes
                     && catalogModel("large-v3-turbo-q5_0").requiredMemoryBytes
                        < catalogModel("large-v3-turbo").requiredMemoryBytes,
                     "a quantized model is smaller and lighter than its full-precision release")
        suite.expect(catalogModel("base").sizeBytes == 147_951_465
                     && catalogModel("base").sha256
                        == "60ed5bc3dd14eea856493d334349b405782ddcaf0028d4b5df4088345fba2efe",
                     "catalog values are the published Hugging Face size and digest")
        suite.expect(catalogModel("large-v3").requiredMemoryBytes == 3_900_000_000
                     && catalogModel("tiny").requiredMemoryBytes == 273_000_000,
                     "full-precision memory follows the whisper.cpp documentation")
        suite.expect(WhisperModelCatalog.model(id: nil) == nil && WhisperModelCatalog.model(id: "") == nil
                     && WhisperModelCatalog.model(id: "large-v9") == nil,
                     "an empty or unknown stored id names no model")
        suite.expect(!WhisperModelCatalog.isHeavy(catalogModel("small"))
                     && WhisperModelCatalog.isHeavy(catalogModel("large-v3-turbo-q5_0"))
                     && WhisperModelCatalog.isHeavy(catalogModel("medium-q5_0")),
                     "models with the medium or large encoder count as heavy")
        for language in [DictationLanguage.automatic, DictationLanguage(identifier: "en-US")] {
            suite.expect(WhisperModelCatalog.recommendationOrder(for: language)
                            .allSatisfy { WhisperModelCatalog.model(id: $0) != nil },
                         "every recommendation candidate is in the catalog")
        }
    }

    // MARK: - Compatibility

    private static func compatibilityBoundaries(_ suite: TestSuite) {
        typealias Evaluator = WhisperModelCompatibilityEvaluator
        let model = catalogModel("medium")
        let required = model.requiredMemoryBytes

        suite.expect(Evaluator.evaluate(model, on: mac()) == .compatible,
                     "a medium model is compatible with a 16 GB Apple Silicon Mac")

        // Memory: more than half is incompatible, more than a quarter is slow.
        suite.expect(Evaluator.evaluate(model, on: mac(memory: required * 2)) == .slow(
                        .limitedMemory(requiredBytes: required, physicalBytes: required * 2)),
                     "exactly half the memory still runs, slowly")
        suite.expect(Evaluator.evaluate(model, on: mac(memory: required * 2 - 2)) == .incompatible(
                        .insufficientMemory(requiredBytes: required, physicalBytes: required * 2 - 2)),
                     "just over half the memory cannot run")
        suite.expect(Evaluator.evaluate(model, on: mac(memory: required * 4)) == .compatible,
                     "exactly a quarter of the memory runs without a caveat")
        suite.expect(Evaluator.evaluate(model, on: mac(memory: required * 4 - 4)) == .slow(
                        .limitedMemory(requiredBytes: required, physicalBytes: required * 4 - 4)),
                     "just over a quarter of the memory is slow")
        suite.expect(Evaluator.evaluate(model, on: mac(memory: 0))
                        == .incompatible(.insufficientMemory(requiredBytes: required, physicalBytes: 0)),
                     "an unreadable memory size never passes")
        suite.expect(Evaluator.evaluate(catalogModel("large-v3"), on: mac(memory: 8 * gibibyte))
                        == .slow(.limitedMemory(requiredBytes: 3_900_000_000, physicalBytes: 8 * gibibyte))
                     && Evaluator.evaluate(catalogModel("large-v3"), on: mac(memory: 4 * gibibyte)).canRun == false,
                     "large-v3 is slow on 8 GB and cannot run on 4 GB")

        // Disk: the model plus headroom, unless it is already installed.
        let needed = Evaluator.requiredDiskBytes(for: model)
        suite.expect(needed == model.sizeBytes + Evaluator.downloadHeadroomBytes,
                     "a download needs the model plus headroom")
        suite.expect(Evaluator.evaluate(model, on: mac(disk: needed)) == .compatible,
                     "exactly enough free space is enough")
        suite.expect(Evaluator.evaluate(model, on: mac(disk: needed - 1)) == .incompatible(
                        .insufficientDiskSpace(requiredBytes: needed, availableBytes: needed - 1)),
                     "one byte short of the space cannot download")
        suite.expect(Evaluator.evaluate(model, on: mac(disk: 0), isInstalled: true) == .compatible,
                     "an installed model needs no free space")
        suite.expect(Evaluator.evaluate(model, on: mac(disk: nil)) == .compatible,
                     "unknown free space is not held against a model")

        // Processor and system.
        suite.expect(Evaluator.evaluate(model, on: mac(architecture: .intel)) == .slow(.limitedProcessor)
                     && Evaluator.evaluate(catalogModel("large-v3-turbo-q5_0"), on: mac(architecture: .intel))
                        == .slow(.limitedProcessor)
                     && Evaluator.evaluate(catalogModel("small"), on: mac(architecture: .intel)) == .compatible,
                     "an Intel Mac runs heavy models slowly and small ones normally")
        suite.expect(Evaluator.evaluate(model, on: mac(cores: Evaluator.minimumProcessorsForHeavyModels - 1))
                        == .slow(.limitedProcessor)
                     && Evaluator.evaluate(model, on: mac(cores: Evaluator.minimumProcessorsForHeavyModels))
                        == .compatible,
                     "heavy models need the minimum core count to run without a caveat")
        suite.expect(Evaluator.evaluate(model, on: mac(architecture: .unknown))
                        == .incompatible(.unsupportedArchitecture),
                     "an unknown processor cannot run whisper.cpp")
        let minimum = Evaluator.minimumOperatingSystemMajorVersion
        suite.expect(Evaluator.evaluate(model, on: mac(os: minimum - 1))
                        == .incompatible(.operatingSystemTooOld(minimumMajorVersion: minimum))
                     && Evaluator.evaluate(model, on: mac(os: minimum)) == .compatible,
                     "the minimum macOS runs and the one before it does not")

        // Precedence: the most fundamental reason wins.
        suite.expect(Evaluator.evaluate(model, on: mac(memory: 1, disk: 0, architecture: .unknown, os: 1))
                        == .incompatible(.unsupportedArchitecture),
                     "architecture is reported before every other reason")
        suite.expect(Evaluator.evaluate(model, on: mac(memory: 1, disk: 0))
                        == .incompatible(.insufficientMemory(requiredBytes: required, physicalBytes: 1)),
                     "missing memory is reported before missing disk space")
        suite.expect(Evaluator.evaluate(model, on: mac(memory: required * 3, architecture: .intel))
                        == .slow(.limitedMemory(requiredBytes: required, physicalBytes: required * 3)),
                     "limited memory is reported before a slow processor")
        suite.expect(Evaluator.evaluate(model, on: mac()) != .recommended,
                     "a single evaluation never claims to be the recommendation")
    }

    // MARK: - Recommendation

    private static func recommendation(_ suite: TestSuite) {
        typealias Evaluator = WhisperModelCompatibilityEvaluator
        let all = WhisperModelCatalog.all
        let english = DictationLanguage(identifier: "en-GB")

        suite.expect(Evaluator.recommendedModel(in: all, on: mac())?.id == "large-v3-turbo-q5_0"
                     && Evaluator.recommendedModel(in: all, on: mac(memory: 8 * gibibyte))?.id
                        == "large-v3-turbo-q5_0",
                     "Apple Silicon Macs with 8 GB or more get Large v3 Turbo Q5_0")
        suite.expect(Evaluator.recommendedModel(in: all, on: mac(architecture: .intel))?.id == "small-q5_1"
                     && Evaluator.recommendedModel(in: all, on: mac(architecture: .intel),
                                                   language: english)?.id == "small.en",
                     "an Intel Mac gets a small model, English-only when dictating English")
        suite.expect(Evaluator.recommendedModel(in: all, on: mac(memory: 2 * gibibyte))?.id == "base",
                     "a Mac with very little memory gets the largest model it runs without a caveat")
        let turbo = catalogModel("large-v3-turbo-q5_0")
        let lowDisk = mac(disk: Evaluator.requiredDiskBytes(for: turbo) - 1)
        suite.expect(Evaluator.recommendedModel(in: all, on: lowDisk)?.id == "small-q5_1"
                     && Evaluator.recommendedModel(in: all, on: lowDisk, installedIDs: [turbo.id])?.id == turbo.id,
                     "a model that no longer fits is passed over unless it is already installed")
        suite.expect(Evaluator.recommendedModel(in: all, on: mac(memory: 600_000_000))?.id == "tiny",
                     "when every candidate has a caveat the first that runs is suggested")
        suite.expect(Evaluator.recommendedModel(in: all, on: mac(architecture: .unknown)) == nil
                     && Evaluator.recommendedModel(in: [], on: mac()) == nil,
                     "nothing is suggested when nothing runs")

        let verdicts = Evaluator.compatibilities(of: all, on: mac())
        suite.expect(verdicts.count == all.count
                     && verdicts.values.filter { $0 == .recommended }.count == 1
                     && verdicts["large-v3-turbo-q5_0"] == .recommended,
                     "exactly one model is marked recommended")
        let slowOnly = Evaluator.compatibilities(of: all, on: mac(memory: 600_000_000))
        suite.expect(!slowOnly.values.contains(.recommended) && slowOnly["tiny"]?.canRun == true,
                     "a model with a caveat is never presented as recommended")
    }

    // MARK: - This Mac

    private static func capabilitiesProbe(_ suite: TestSuite) {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("WhisperCapabilities-\(UUID().uuidString)/Models", isDirectory: true)
        let current = DictationSystemCapabilities.current(modelsDirectory: missing)
        suite.expect(current.physicalMemoryBytes > gigabyte && current.activeProcessorCount > 0
                     && current.operatingSystemMajorVersion >= 14 && current.architecture != .unknown,
                     "this Mac's memory, cores, system and processor read back")
        suite.expect((current.availableDiskBytes ?? -1) >= 0,
                     "free space is measured at the nearest existing folder of a missing models folder")
        suite.expect(DictationSystemCapabilities.current(modelsDirectory: nil).availableDiskBytes == nil,
                     "no folder means unknown free space")
    }
}
