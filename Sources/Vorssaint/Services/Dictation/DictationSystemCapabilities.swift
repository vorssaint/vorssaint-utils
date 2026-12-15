// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

/// The processor family whisper.cpp is running on. Read from the hardware,
/// not from the binary, so a translated process still reports Apple Silicon.
enum DictationCPUArchitecture: String, Equatable, Sendable {
    case appleSilicon
    case intel
    case unknown

    static func current() -> DictationCPUArchitecture {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0, value == 1 {
            return .appleSilicon
        }
        #if arch(x86_64)
        return .intel
        #elseif arch(arm64)
        return .appleSilicon
        #else
        return .unknown
        #endif
    }
}

/// What this Mac offers a Whisper model: memory, disk, processor and system.
/// A plain value so compatibility can be decided, and tested, without the Mac
/// it describes.
struct DictationSystemCapabilities: Equatable, Sendable {
    var physicalMemoryBytes: Int64
    /// Free space for important data on the models volume, nil when unknown.
    var availableDiskBytes: Int64?
    var architecture: DictationCPUArchitecture
    var operatingSystemMajorVersion: Int
    var activeProcessorCount: Int

    /// Reads this Mac. `modelsDirectory` names the volume the models live on;
    /// it does not have to exist yet.
    static func current(modelsDirectory: URL?) -> DictationSystemCapabilities {
        let info = ProcessInfo.processInfo
        return DictationSystemCapabilities(
            physicalMemoryBytes: Int64(clamping: info.physicalMemory),
            availableDiskBytes: modelsDirectory.flatMap(availableDiskBytes(at:)),
            architecture: .current(),
            operatingSystemMajorVersion: info.operatingSystemVersion.majorVersion,
            activeProcessorCount: info.activeProcessorCount)
    }

    /// The space macOS would free up for a download the user asked for
    /// (`volumeAvailableCapacityForImportantUsage`), measured at `url` or at
    /// its nearest existing ancestor.
    static func availableDiskBytes(at url: URL) -> Int64? {
        var probe = url.standardizedFileURL
        while !FileManager.default.fileExists(atPath: probe.path) {
            let parent = probe.deletingLastPathComponent()
            guard parent.path != probe.path else { return nil }
            probe = parent
        }
        guard let values = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let capacity = values.volumeAvailableCapacityForImportantUsage,
              capacity >= 0
        else { return nil }
        return capacity
    }
}

/// Decides whether a Whisper model suits a Mac. Pure: the same model and
/// capabilities always give the same answer.
enum WhisperModelCompatibilityEvaluator {
    /// whisper.cpp with Metal, as built into the app.
    static let minimumOperatingSystemMajorVersion = 14

    /// Free space kept beyond the model itself, so a download never fills
    /// the disk to the last byte.
    static let downloadHeadroomBytes: Int64 = 256 * 1_024 * 1_024

    /// Fewer active cores than this make the heavy models slow.
    static let minimumProcessorsForHeavyModels = 4

    /// Space a download of `model` needs.
    static func requiredDiskBytes(for model: WhisperModelDescriptor) -> Int64 {
        model.sizeBytes + downloadHeadroomBytes
    }

    /// The model on this Mac, never `.recommended`: that one is chosen across
    /// the catalog by `compatibilities`.
    ///
    /// - A model needing more than half the physical memory cannot run: the
    ///   rest of the Mac would be pushed into swap mid-sentence.
    /// - More than a quarter runs, but slowly, and is marked so.
    /// - An installed model needs no disk space; any other needs its size
    ///   plus `downloadHeadroomBytes`. Unknown free space is not held against it.
    /// - Heavy models are slow on Intel or with few cores.
    static func evaluate(_ model: WhisperModelDescriptor,
                         on capabilities: DictationSystemCapabilities,
                         isInstalled: Bool = false) -> WhisperModelCompatibility {
        if capabilities.architecture == .unknown {
            return .incompatible(.unsupportedArchitecture)
        }
        if capabilities.operatingSystemMajorVersion < minimumOperatingSystemMajorVersion {
            return .incompatible(.operatingSystemTooOld(minimumMajorVersion: minimumOperatingSystemMajorVersion))
        }
        let required = model.requiredMemoryBytes
        let physical = capabilities.physicalMemoryBytes
        if required > physical / 2 || physical <= 0 {
            return .incompatible(.insufficientMemory(requiredBytes: required, physicalBytes: physical))
        }
        if !isInstalled, let available = capabilities.availableDiskBytes {
            let needed = requiredDiskBytes(for: model)
            if available < needed {
                return .incompatible(.insufficientDiskSpace(requiredBytes: needed, availableBytes: available))
            }
        }
        if required > physical / 4 {
            return .slow(.limitedMemory(requiredBytes: required, physicalBytes: physical))
        }
        if WhisperModelCatalog.isHeavy(model),
           capabilities.architecture == .intel
            || capabilities.activeProcessorCount < minimumProcessorsForHeavyModels {
            return .slow(.limitedProcessor)
        }
        return .compatible
    }

    /// The model to suggest: the first of `WhisperModelCatalog.recommendationOrder`
    /// that runs here without a caveat, else the first that runs at all.
    static func recommendedModel(in models: [WhisperModelDescriptor],
                                 on capabilities: DictationSystemCapabilities,
                                 installedIDs: Set<String> = [],
                                 language: DictationLanguage = .automatic) -> WhisperModelDescriptor? {
        let candidates = WhisperModelCatalog.recommendationOrder(for: language)
            .compactMap { id in models.first { $0.id == id } }
        let verdicts = candidates.map {
            ($0, evaluate($0, on: capabilities, isInstalled: installedIDs.contains($0.id)))
        }
        return verdicts.first { $0.1 == .compatible }?.0
            ?? verdicts.first { $0.1.canRun }?.0
    }

    /// Every model's verdict, keyed by id, with the recommended one marked.
    static func compatibilities(of models: [WhisperModelDescriptor],
                                on capabilities: DictationSystemCapabilities,
                                installedIDs: Set<String> = [],
                                language: DictationLanguage = .automatic) -> [String: WhisperModelCompatibility] {
        var result: [String: WhisperModelCompatibility] = [:]
        for model in models {
            result[model.id] = evaluate(model, on: capabilities, isInstalled: installedIDs.contains(model.id))
        }
        if let recommended = recommendedModel(in: models, on: capabilities,
                                              installedIDs: installedIDs, language: language),
           result[recommended.id] == .compatible {
            result[recommended.id] = .recommended
        }
        return result
    }
}
