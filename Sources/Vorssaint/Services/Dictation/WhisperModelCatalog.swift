// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation

// MARK: - Catalog

/// The speech models transcribe.cpp runs, from the open `@handy-computer/models` catalog that Handy
/// and T3 Code also use: a snapshot bundled with the app (`WhisperModelCatalogSnapshot`, so the
/// list is there offline), refreshed from the live catalog. Each model is one GGUF file pinned to a
/// Hugging Face revision and checked by size and SHA-256.
enum WhisperModelCatalog {
    /// The vendored transcribe.cpp; models that need a newer engine are left out.
    static let engineVersion = "0.6.0"
    static let catalogURL = URL(string: "https://cdn.jsdelivr.net/npm/@handy-computer/models@0/catalog.json")!
    static let cacheFileName = "catalog.json"
    static let heavyModelBytes: Int64 = 1_500_000_000

    struct Contents: Equatable, Sendable {
        var models: [WhisperModelDescriptor]
        var benchmarks: [String: WhisperBenchmark]
    }

    static let bundled = parse(Data(WhisperModelCatalogSnapshot.json.utf8)) ?? Contents(models: [], benchmarks: [:])
    private static let lock = NSLock()
    private static var live: Contents?
    private static var cachesRead: Set<String> = []

    /// Every model, the bundled ones plus any the live catalog added.
    static var all: [WhisperModelDescriptor] { lock.withLock { (live ?? bundled).models } }
    static var benchmarks: [String: WhisperBenchmark] { lock.withLock { (live ?? bundled).benchmarks } }

    static func model(id: String?) -> WhisperModelDescriptor? {
        guard let id, !id.isEmpty else { return nil }
        return all.first { $0.id == id }
    }

    /// Takes in a fetched catalog; false when it isn't one.
    @discardableResult
    static func update(with data: Data) -> Bool {
        guard let fetched = parse(data), !fetched.models.isEmpty else { return false }
        lock.withLock { live = merged(bundled, fetched) }
        return true
    }

    /// Reads the last fetched catalog saved in `directory`, once per directory.
    static func loadCache(in directory: URL) {
        let url = directory.appendingPathComponent(cacheFileName)
        guard lock.withLock({ cachesRead.insert(url.path).inserted }), let data = try? Data(contentsOf: url) else { return }
        update(with: data)
    }

    /// Saves a valid fetched catalog into `directory` so future launches see it offline.
    static func saveCache(_ data: Data, in directory: URL) {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let url = directory.appendingPathComponent(cacheFileName)
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    /// The fetched catalog's models and measurements, plus bundled models it no longer lists. A model
    /// the app already knows keeps its bundled file, so a file downloaded against it stays installed.
    static func merged(_ base: Contents, _ fetched: Contents) -> Contents {
        let known = Dictionary(base.models.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let fetchedIDs = Set(fetched.models.map(\.id))
        // Two ids sharing a path can make the size check for one delete the other's model.
        // Reserve bundled files first, including on case-insensitive volumes.
        var files = Set(base.models.map { $0.fileName.lowercased() })
        let models = fetched.models.compactMap { model -> WhisperModelDescriptor? in
            if let existing = known[model.id] { return model.keepingFile(of: existing) }
            return files.insert(model.fileName.lowercased()).inserted ? model : nil
        }
            + base.models.filter { !fetchedIDs.contains($0.id) }
        return Contents(models: models, benchmarks: base.benchmarks.merging(fetched.benchmarks) { $1 })
    }

    static func isHeavy(_ model: WhisperModelDescriptor) -> Bool { model.sizeBytes >= heavyModelBytes }

    /// RAM a model needs once loaded: its weights plus the encoder, decoder and cache buffers.
    static func estimatedMemoryBytes(forFileSize size: Int64) -> Int64 { size + max(size / 4, 256_000_000) }

    // MARK: Migration

    /// The whisper.cpp models of earlier versions, which transcribe.cpp replaces with its GGUF files.
    static let legacyModelIDs: Set<String> = [
        "tiny", "tiny.en", "base", "base.en", "small", "small.en", "small-q5_1", "medium", "medium.en",
        "medium-q5_0", "large-v3", "large-v3-q5_0", "large-v3-turbo", "large-v3-turbo-q5_0", "large-v3-turbo-q8_0",
    ]

    /// The catalog model that replaces an earlier whisper.cpp model ("large-v3-turbo-q5_0" →
    /// "whisper-large-v3-turbo"); any other id as is.
    static func migratedModelID(_ id: String) -> String {
        guard legacyModelIDs.contains(id) else { return id }
        return "whisper-" + id.replacingOccurrences(of: #"-q\d_\d$"#, with: "", options: .regularExpression)
    }

    // MARK: Languages

    /// The catalog's identity for a language: its base code, with the codes models and benchmarks
    /// spell differently made one ("iw" is Hebrew "he", "no" is Norwegian "nb").
    static func languageIdentity(_ code: String) -> String {
        let base = code.trimmingCharacters(in: .whitespaces).lowercased()
            .replacingOccurrences(of: "_", with: "-").split(separator: "-").first.map(String.init) ?? ""
        return ["tl": "fil", "no": "nb", "iw": "he", "jw": "jv"][base] ?? base
    }

    static func languageIdentity(_ language: DictationLanguage) -> String? {
        language.languageCode.map(languageIdentity)
    }

    /// Every language some model understands, by identity.
    static func languageIdentities(in models: [WhisperModelDescriptor] = all) -> [String] {
        Set(models.flatMap(\.languages)).sorted()
    }

    // MARK: Vendors

    /// Models of a known family that someone else fine-tuned (Hugging Face `base_model` of the GGUF).
    private static let fineTunedVendors: [String: DictationModelVendor] = [
        "breeze-asr-25": .mediaTek,
        "parakeet-ultra": .community, "parakeet-primeline": .community, "orukeet": .community,
    ]

    /// Who made a speech model: the company behind its family, unless it's a known fine-tune.
    static func vendor(of model: WhisperModelDescriptor) -> DictationModelVendor {
        if let vendor = fineTunedVendors[model.id.lowercased()] { return vendor }
        switch model.family {
        case "whisper": return model.id.hasPrefix("whisper") ? .openAI : .community
        case "parakeet", "canary", "canary_qwen": return .nvidia
        case "cohere_asr", "cohere_v2": return .cohere
        case "qwen3_asr", "funasr_nano", "sensevoice": return .alibaba
        case "granite_speech", "granite_speech5_ctc", "granite5_ctc", "granite_speech_nar": return .ibm
        case "voxtral", "voxtral_realtime": return .mistral
        case "moonshine", "moonshine_streaming": return .moonshine
        case "gigaam": return .sber
        case "medasr": return .google
        case "moss": return .openMOSS
        default: return .community
        }
    }

    // MARK: Ordering

    /// Most accurate first among models fast enough to dictate with, for when the catalog has
    /// no measurements to rank by.
    static func recommendationOrder(for languages: [DictationLanguage]) -> [String] {
        languages.isEnglishOnly
            ? ["parakeet-unified-en-0.6b", "parakeet-tdt-0.6b-v2", "whisper-small.en", "whisper-base.en", "whisper-tiny.en"]
            : ["whisper-large-v3-turbo", "whisper-medium", "whisper-small", "whisper-base", "whisper-tiny"]
    }

    /// Moves the Recommended badge to the first model in `ordered` that runs well on this Mac.
    static func recommendingFirst(_ ordered: [WhisperModelDescriptor],
                                  compatibilities: [String: WhisperModelCompatibility]) -> [String: WhisperModelCompatibility] {
        var result = compatibilities.mapValues { $0 == .recommended ? .compatible : $0 }
        if let best = ordered.first(where: { result[$0.id] == .compatible }) { result[best.id] = .recommended }
        return result
    }

    /// Whether `model` understands every selected language (Automatic counts as any).
    static func supports(_ model: WhisperModelDescriptor, _ languages: [DictationLanguage]) -> Bool {
        languages.compactMap(languageIdentity).allSatisfy(model.languages.contains)
    }

    /// Every model, best fit first: those that understand all the selected languages, then those
    /// that understand the primary (first) language, then the second, and so on. Within a group,
    /// models that run well on this Mac lead, best benchmark score first (unmeasured ones after),
    /// then in recommendation order, then smallest first.
    static func ordered(_ models: [WhisperModelDescriptor], languages: [DictationLanguage],
                        compatibilities: [String: WhisperModelCompatibility],
                        benchmark: (WhisperModelDescriptor) -> WhisperBenchmark? = { _ in nil }) -> [WhisperModelDescriptor] {
        func key(_ model: WhisperModelDescriptor) -> [Double] {
            let group = supports(model, languages) ? 0
                : (languages.firstIndex { supports(model, [$0]) }.map { $0 + 1 } ?? languages.count + 1)
            let fit = switch compatibilities[model.id] {
            case .slow: 1; case .incompatible: 2; default: 0
            }
            let judged = group == 0 ? languages : Array(languages.dropFirst(group - 1).prefix(1))
            let preferred = recommendationOrder(for: judged)
            let score = benchmark(model).flatMap { WhisperBenchmarks.score($0, languages: judged) } ?? .infinity
            return [Double(group), Double(fit), score,
                    Double(preferred.firstIndex(of: model.id) ?? preferred.count), Double(model.sizeBytes)]
        }
        return models.enumerated()
            .map { (key($0.element) + [Double($0.offset)], $0.element) }
            .sorted { $0.0.lexicographicallyPrecedes($1.0) }
            .map(\.1)
    }

    // MARK: Parsing

    private static let nonCommercial = try! NSRegularExpression(pattern: #"(?:^|[^a-z0-9])nc(?:$|[^a-z0-9])"#, options: .caseInsensitive)
    private static let communityMoonshine = try! NSRegularExpression(pattern: #"^moonshine-(?:(?:base|tiny)-(?:ar|ja|ko|uk|vi|zh)|base-es)$"#)
    /// ASR model families compiled into the vendored transcribe.cpp 0.6.0.
    static let supportedFamilies: Set<String> = [
        "canary", "canary_qwen", "cohere_asr", "cohere_v2", "funasr_nano", "gigaam",
        "granite_speech", "granite_speech5_ctc", "granite5_ctc", "granite_speech_nar",
        "medasr", "moonshine", "moonshine_streaming", "moss", "parakeet", "qwen3_asr",
        "sensevoice", "voxtral", "voxtral_realtime", "whisper",
    ]

    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    private struct Catalog: Decodable {
        struct File: Decodable { let filename: String; let size: Int64; let sha256: String }
        struct Capabilities: Decodable { let streaming: Bool?; let languageDetection: Bool? }
        struct Model: Decodable {
            let id: String, name: String, repository: String, revision: String, languages: [String]
            let description: String?, license: String?, family: String?, quant: String?, role: String?, minEngine: String?
            let curated: Bool?, capabilities: Capabilities?, files: [String: File]?
        }
        struct Cell: Decodable { let error: Double? }
        struct Performance: Decodable { let accelerated: Double? }
        struct Result: Decodable { let accuracy: [String: Lossy<Cell>]?; let performance: Performance? }
        let schema: Int, transcribeCpp: String?, models: [Lossy<Model>], results: [String: Lossy<Result>]?
    }

    /// The speech models in a catalog (schema 2) that this engine can load and the app may offer,
    /// with their measurements; nil when the data isn't such a catalog.
    static func parse(_ data: Data) -> Contents? {
        guard let catalog = try? JSONDecoder().decode(Catalog.self, from: data), catalog.schema == 2 else { return nil }
        var models: [WhisperModelDescriptor] = [], benchmarks: [String: WhisperBenchmark] = [:], seen = Set<String>()
        for model in catalog.models.compactMap(\.value) where model.role == "asr" && seen.insert(model.id).inserted {
            let languages = model.languages.map(languageIdentity).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            if let result = catalog.results?[model.id]?.value {
                let errors = (result.accuracy ?? [:]).compactMapValues { $0.value?.error }
                benchmarks[model.id] = WhisperBenchmark(
                    errorPercent: Dictionary(errors.map { (languageIdentity($0.key), $0.value) }, uniquingKeysWith: { first, _ in first }),
                    secondsPer30s: result.performance?.accelerated.flatMap { $0 > 0 ? 30 / $0 : nil },
                    languageCount: languages.count)
            }
            if let descriptor = descriptor(for: model, languages: languages, engine: catalog.transcribeCpp) { models.append(descriptor) }
        }
        return Contents(models: models, benchmarks: benchmarks)
    }

    private static func descriptor(for model: Catalog.Model, languages: [String], engine: String?) -> WhisperModelDescriptor? {
        func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
            regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
        }
        guard !matches(nonCommercial, model.license ?? ""), !matches(communityMoonshine, model.id),
              supportedFamilies.contains(model.family ?? ""),
              compareVersions(model.minEngine ?? engine ?? engineVersion, engineVersion) <= 0,
              let quant = model.quant, let file = model.files?[quant],
              file.filename.range(of: #"^[^/\\:.][^/\\:]*\.gguf$"#, options: .regularExpression) != nil,
              model.repository.range(of: #"^\w[\w.-]*/\w[\w.-]*$"#, options: .regularExpression) != nil,
              model.revision.range(of: #"^[0-9a-f]{40}$"#, options: .regularExpression) != nil,
              file.sha256.range(of: #"^[0-9a-fA-F]{64}$"#, options: .regularExpression) != nil,
              !file.filename.contains("\0"), !model.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              file.size > 0, file.size <= Int64.max / 2, !languages.isEmpty,
              let url = URL(string: "https://huggingface.co/\(model.repository)/resolve/\(model.revision)/\(file.filename)")
        else { return nil }
        return WhisperModelDescriptor(
            id: model.id, displayName: model.name, summary: model.description ?? "", family: model.family ?? "",
            fileName: file.filename, downloadURL: url, sizeBytes: file.size, sha256: file.sha256.lowercased(),
            requiredMemoryBytes: estimatedMemoryBytes(forFileSize: file.size), languages: languages,
            supportsLanguageDetection: model.capabilities?.languageDetection ?? false,
            supportsStreaming: model.capabilities?.streaming ?? false, isCurated: model.curated ?? false)
    }

    /// Like the catalog's own comparison: numeric major, minor, patch.
    static func compareVersions(_ left: String, _ right: String) -> Int {
        func parts(_ version: String) -> [Int] {
            let trimmed = version.trimmingCharacters(in: .whitespaces)
            let body = trimmed.hasPrefix("v") ? String(trimmed.dropFirst()) : trimmed
            return body.split(whereSeparator: { ".+-".contains($0) }).prefix(3).map { Int($0) ?? 0 }
        }
        let (a, b) = (parts(left), parts(right))
        for index in 0..<3 where (index < a.count ? a[index] : 0) != (index < b.count ? b[index] : 0) {
            return (index < a.count ? a[index] : 0) - (index < b.count ? b[index] : 0)
        }
        return 0
    }
}

extension WhisperModelDescriptor {
    /// This model's catalog details with `other`'s file.
    func keepingFile(of other: WhisperModelDescriptor) -> WhisperModelDescriptor {
        WhisperModelDescriptor(
            id: id, displayName: displayName, summary: summary, family: family, fileName: other.fileName,
            downloadURL: other.downloadURL, sizeBytes: other.sizeBytes, sha256: other.sha256,
            requiredMemoryBytes: other.requiredMemoryBytes, languages: languages,
            supportsLanguageDetection: supportsLanguageDetection, supportsStreaming: supportsStreaming, isCurated: isCurated)
    }
}

// MARK: - Benchmarks

/// Measured accuracy and speed of a speech model, from the same catalog: FLEURS word error rate
/// per language, and the seconds its benchmark machine takes to process a 30-second dictation.
struct WhisperBenchmark: Equatable, Sendable {
    var errorPercent: [String: Double]
    var secondsPer30s: Double?
    var languageCount: Int
}

enum WhisperBenchmarks {
    /// The catalog's "Best" score, lower is better: error (half the mean over the languages, half the
    /// worst one) traded against the wait, so a model three times as fast may make 20% more errors.
    /// Nil when a language wasn't measured. No languages means English.
    static func score(_ benchmark: WhisperBenchmark, languages: [DictationLanguage]) -> Double? {
        let codes = languages.isEmpty ? ["en"] : languages.compactMap(WhisperModelCatalog.languageIdentity)
        let errors = codes.compactMap { benchmark.errorPercent[$0] }
        guard !errors.isEmpty, errors.count == codes.count, let wait = benchmark.secondsPer30s else { return nil }
        let mean = exp(errors.map { log(max($0, 0.01)) }.reduce(0, +) / Double(errors.count))
        let error = 0.5 * mean + 0.5 * (errors.max() ?? mean)
        return log(error + 3) + log(1 / 0.8) / log(3) * log(max(wait, 1.5))
    }

    /// The catalog's letter grade: A under 5% error, B under 10%, C under 20%, D under 30%, F
    /// beyond; within A to C each + or - step is a factor of ∛2.
    static func grade(errorPercent error: Double) -> String {
        for (letter, limit) in [("A", 5.0), ("B", 10), ("C", 20)] where error < limit {
            return letter + (error < limit / pow(2, 2.0 / 3) ? "+" : error < limit / pow(2, 1.0 / 3) ? "" : "-")
        }
        return error < 30 ? "D" : "F"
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
                                 languages: [DictationLanguage] = []) -> WhisperModelDescriptor? {
        let verdicts = WhisperModelCatalog.recommendationOrder(for: languages)
            .compactMap { id in models.first { $0.id == id && WhisperModelCatalog.supports($0, languages) } }
            .map { ($0, evaluate($0, on: capabilities, isInstalled: installedIDs.contains($0.id))) }
        return verdicts.first { $0.1 == .compatible }?.0 ?? verdicts.first { $0.1.canRun }?.0
    }

    static func compatibilities(of models: [WhisperModelDescriptor],
                                on capabilities: DictationSystemCapabilities,
                                installedIDs: Set<String> = [],
                                languages: [DictationLanguage] = []) -> [String: WhisperModelCompatibility] {
        var result = Dictionary(uniqueKeysWithValues: models.map {
            ($0.id, evaluate($0, on: capabilities, isInstalled: installedIDs.contains($0.id)))
        })
        if let rec = recommendedModel(in: models, on: capabilities, installedIDs: installedIDs, languages: languages),
           result[rec.id] == .compatible {
            result[rec.id] = .recommended
        }
        return result
    }
}
