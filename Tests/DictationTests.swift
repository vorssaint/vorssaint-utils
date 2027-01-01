// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import CryptoKit
import Foundation
import TranscribeCpp

enum DictationTests {
    static func run(_ suite: TestSuite) {
        contracts(suite)
        vocabulary(suite)
        catalogAndCompatibility(suite)
        MainActor.assumeIsolated { modelStore(suite) }
        whisperEngine(suite)
        DictationAppleTests.run(suite)
        DictationControlTests.run(suite)
        DictationCloudTests.run(suite)
    }

    // MARK: - Custom dictionary

    private static func vocabulary(_ suite: TestSuite) {
        typealias V = DictationVocabulary
        typealias E = DictationVocabularyEntry
        let words = [E(term: "Vorssaint", soundsLike: ["vor saint", "four saint"]), E(term: "C++", soundsLike: ["c plus plus"]),
                     E(term: "東京", soundsLike: ["とうきょう"]), E(term: "Cafe"), E(term: "Kafka", soundsLike: ["cafe", "calf car"])]
        suite.expect(V.apply(words, to: "I love four saint and vor   saint, VORSSAINT and vorssaint's site")
                         == "I love Vorssaint and Vorssaint, Vorssaint and Vorssaint's site"
                     && V.apply(words, to: "fourth saint, vorssainted, four saintly") == "fourth saint, vorssainted, four saintly"
                     && V.apply(words, to: "I write c plus plus and c++") == "I write C++ and C++"
                     && V.apply(words, to: "私はとうきょうに住む") == "私は東京に住む"
                     && V.apply(words, to: "a cafe, a calf car, a café") == "a Cafe, a Kafka, a café"
                     && V.apply([], to: "four saint") == "four saint" && V.apply(words, to: "") == "",
                     "dictionary replaces variants and fixes term case, whole words only, terms winning over variants")

        let nested = [E(term: "Vorssaint", soundsLike: ["saint"]), E(term: "Four Saints", soundsLike: ["four saint"])]
        let once = V.apply(nested, to: "four saint and saint, four saints")
        suite.expect(once == "Four Saints and Vorssaint, Four Saints" && V.apply(nested, to: once) == once,
                     "dictionary prefers the longest phrase and replaces in one stable pass")

        let messy = [E(term: "  Vorssaint\n", soundsLike: ["vorssaint", " vor  saint ", "", "VOR SAINT"]),
                     E(term: "vorssaint", soundsLike: ["dup"]), E(term: "  ", soundsLike: ["orphan"]), E(term: "Kafka")]
        let clean = [E(term: "Vorssaint", soundsLike: ["vor saint"]), E(term: "Kafka")]
        let json = V.encode(messy)
        suite.expect(V.cleaned(messy) == clean && V.decode(json) == clean && V.decode(V.encode(clean)) == clean
                     && V.decode(nil).isEmpty && V.decode("not json").isEmpty && V.encode([]) == "[]"
                     && DictationPreferences.load(boolFor: { _ in false },
                                                  stringFor: { $0 == DefaultsKey.dictationVocabulary ? json : nil }).vocabulary == clean
                     && V.variants(from: "vor saint, four saint;  ,\nfor  saint") == ["vor saint", "four saint", "for saint"]
                     && V.variantsText(["a", "b"]) == "a, b",
                     "dictionary cleans, round-trips through JSON preferences and parses comma lists")

        let many = (0..<300).map { E(term: "Term" + String(1_000 + $0)) }
        suite.expect(V.hintTerms([]).isEmpty
                     && V.hintTerms(words) == ["Vorssaint", "C++", "東京", "Cafe", "Kafka"]
                     && V.hintTerms(many) == many.prefix(V.maximumHintTerms).map(\.term),
                     "recognition hints keep whole terms in order up to the cap")

        let plain = DictationCorrectionPrompt.instructions(languageName: "English", appName: nil)
        let withWords = DictationCorrectionPrompt.instructions(languageName: "English", appName: nil, vocabulary: words)
        let capped = DictationCorrectionPrompt.instructions(languageName: nil, appName: nil, vocabulary: many)
        suite.expect(!plain.contains("dictionary") && withWords.hasPrefix(plain)
                     && withWords.contains("\n- Vorssaint (may be transcribed as: vor saint, four saint)\n- C++")
                     && withWords.hasSuffix("\n- Kafka (may be transcribed as: cafe, calf car)")
                     && V.instructionLines(many).joined(separator: "\n").count < V.maximumInstructionCharacters + 200
                     && capped.count < plain.count + V.maximumInstructionCharacters + 200,
                     "the corrector's instructions list the dictionary and its variants within a cap")
    }

    // MARK: - Contracts & preferences

    private static func contracts(_ suite: TestSuite) {
        let expectedOnboarding: [AppPermission]
        if AppleSpeechEngine.supportsAnalyzerAPI {
            expectedOnboarding = [.accessibility, .microphone]
        } else {
            expectedOnboarding = [.accessibility, .microphone, .speechRecognition]
        }
        suite.expect(AppFeature.dictation.group == .tools
                     && AppFeature.dictation.enabledKeys == [DefaultsKey.dictationEnabled]
                     && Set(AppFeature.dictation.permissions) == [.microphone, .accessibility, .speechRecognition]
                     && Set(AppFeature.dictation.onboardingPermissions) == Set(expectedOnboarding)
                     && AppFeature.onboardingPermissions(for: [.dictation]) == expectedOnboarding
                     && !AppFeature.dictation.installedByDefault
                     && AppFeature.dictation.energyProfile == .idle,
                     "dictation is an idle opt-in tool surfacing its required permissions during onboarding")

        let reg = Defaults.registeredDefaults
        suite.expect(reg[DefaultsKey.dictationEnabled] as? Bool == false
                     && reg[DefaultsKey.dictationEngine] as? String == "apple"
                     && reg[DefaultsKey.dictationWhisperModel] as? String == ""
                     && reg[DefaultsKey.dictationLanguage] as? String == "auto"
                     && reg[DefaultsKey.dictationCorrectionEnabled] as? Bool == true
                     && reg[DefaultsKey.dictationActivationMode] as? String == "holdOnly"
                     && reg[DefaultsKey.dictationSoundTheme] as? String == "classic"
                     && reg[DefaultsKey.dictationPlaySounds] == nil
                     && reg[DefaultsKey.dictationShortcut] as? String == GlobalShortcut.dictationDefault.storageValue,
                     "dictation defaults register Apple, no model, auto language and hold-to-talk")

        suite.expect(DictationActivationMode.allCases == [.holdOnly, .tapOnly]
                     && DictationActivationMode.sanitized("holdOrTap") == .holdOnly
                     && DictationActivationMode.sanitized("tapOnly") == .tapOnly,
                     "old combined mode defaults to Hold and an explicit Tap preference survives")

        let exportKeys = SettingsBackupSupport.exportKeys()
        let backupKeys: Set<String> = [
            DefaultsKey.dictationEnabled, DefaultsKey.dictationShortcut, DefaultsKey.dictationEngine,
            DefaultsKey.dictationLanguage, DefaultsKey.dictationCorrectionEnabled, DefaultsKey.dictationActivationMode,
            DefaultsKey.dictationSoundTheme, AppFeature.dictation.availabilityKey,
        ]
        suite.expect(backupKeys.isSubset(of: exportKeys)
                     && !exportKeys.contains(DefaultsKey.dictationWhisperModel)
                     && !exportKeys.contains(DefaultsKey.dictationCorrectorModel)
                     && !exportKeys.contains(DefaultsKey.dictationMicrophone)
                     && exportKeys.contains(DefaultsKey.dictationCorrectionPrompt)
                     && SettingsBackupSupport.machineStateKeys.contains(DefaultsKey.dictationWhisperModel)
                     && !SettingsBackupSupport.keysToClear(whenImporting: [:]).contains(DefaultsKey.dictationWhisperModel),
                     "dictation preferences back up while whisper model selection stays local")

        let loaded = DictationPreferences.load(boolFor: { reg[$0] as? Bool ?? false },
                                               stringFor: { reg[$0] as? String })
        suite.expect(loaded == DictationPreferences(isEnabled: false, engine: .apple, whisperModelID: nil, languages: [],
                                                    correctionEnabled: true, activationMode: .holdOnly),
                     "registered defaults round-trip through DictationPreferences.load")

        let edited: [String: Any] = [
            DefaultsKey.dictationEngine: "invalid", DefaultsKey.dictationWhisperModel: "  base.en ",
            DefaultsKey.dictationLanguage: "pt_BR", DefaultsKey.dictationActivationMode: "bad",
            DefaultsKey.dictationSoundTheme: "loud",
        ]
        let sanitized = DictationPreferences.load(boolFor: { _ in true }, stringFor: { edited[$0] as? String })
        suite.expect(sanitized.engine == .apple && sanitized.activationMode == .holdOnly
                     && sanitized.whisperModelID == "whisper-base.en" && sanitized.languages == [DictationLanguage(identifier: "pt-BR")]
                     && sanitized.language.identifier == "pt-BR"
                     && sanitized.soundTheme == .classic,
                     "invalid preference values sanitize safely")

        soundThemes(suite)

        let role = GlobalShortcutRole.dictation
        suite.expect(role.feature == .dictation && role.storageKey == DefaultsKey.dictationShortcut
                     && role.requiredEnableKeys == [DefaultsKey.dictationEnabled] && GlobalShortcut.dictationDefault.isValid
                     && GlobalShortcutRole.allCases.filter { $0 != role && $0.defaultShortcut == GlobalShortcut.dictationDefault }.isEmpty
                     && GlobalShortcutRole.featuresToSilenceWhileRecording.contains(.dictation),
                     "dictation shortcut is valid, unique and silenced during capture")

        suite.expect(DictationLanguage(identifier: " ").isAutomatic && DictationLanguage(storageValue: "AUTO").isAutomatic
                     && DictationLanguage(storageValue: nil) == .automatic
                     && DictationLanguage(identifier: "en_US").storageValue == "en-US"
                     && DictationLanguage(identifier: "en-US").languageCode == "en"
                     && DictationLanguage.automatic.resolvedLocale(current: Locale(identifier: "fr_FR")).identifier == "fr_FR",
                     "DictationLanguage normalizes BCP-47 and automatic")

        let en = DictationLanguage(identifier: "en"), es = DictationLanguage(identifier: "es")
        let multi = [DictationLanguage](storageValue: " en, es_ES ,auto,,en ")
        suite.expect([DictationLanguage](storageValue: "auto").isEmpty && [DictationLanguage](storageValue: nil).isEmpty
                     && [DictationLanguage](storageValue: "it") == [DictationLanguage(identifier: "it")]
                     && multi == [en, DictationLanguage(identifier: "es-ES")] && multi.storageValue == "en,es-ES"
                     && [DictationLanguage]().storageValue == "auto"
                     && [en, DictationLanguage(identifier: "en-GB")].isEnglishOnly && ![en, es].isEnglishOnly
                     && ![DictationLanguage]().isEnglishOnly
                     && DictationPreferences.load(boolFor: { _ in false }, stringFor: { $0 == DefaultsKey.dictationLanguage ? "es,en" : nil })
                         .language == es
                     && DictationPreferences.load(boolFor: { _ in false }, stringFor: { _ in nil }).language == .automatic,
                     "a saved single language migrates to a one-element list, deduplicated, with the first as primary")

        let second = DictationAudio(samples: [Float](repeating: 0.5, count: 16_000))
        suite.expect(abs(second.duration - 1) < 0.0001 && second.hasAudio && abs(second.rootMeanSquare - 0.5) < 0.0001
                     && !DictationAudio(samples: []).hasAudio && DictationAudio(samples: [], sampleRate: 0).duration == 0
                     && DictationAudio(samples: []).rootMeanSquare == 0
                     && abs(DictationAudio.rootMeanSquare([0.5, .nan, -0.5, 0.5]) - (0.75 / 4).squareRoot()) < 0.0001,
                     "DictationAudio duration and SIMD/NaN-safe RMS are accurate")

        suite.expect(!DictationPhase.idle.isBusy && !DictationPhase.failed(.cancelled).isBusy
                     && DictationPhase.recording(.hold).isBusy && DictationPhase.correcting.isBusy
                     && DictationEngineAvailability.available.isAvailable
                     && !DictationEngineAvailability.needsInstall(estimatedBytes: nil).isAvailable
                     && !WhisperModelCompatibility.incompatible(.unsupportedArchitecture).canRun
                     && WhisperModelCompatibility.slow(.limitedProcessor).canRun,
                     "phase, availability and compatibility helpers report accurately")
    }

    // MARK: - Sound themes

    private static func soundThemes(_ suite: TestSuite) {
        let cues: [DictationSoundCue] = [.start, .stop, .failure]
        let audible = DictationSoundTheme.allCases.filter { $0 != .none }
        suite.expect(cues.allSatisfy { DictationSoundTheme.none.soundName(for: $0) == nil }
                     && audible.allSatisfy { theme in Set(cues.compactMap { theme.soundName(for: $0) }).count == cues.count }
                     && Set(audible.map { $0.soundName(for: .start) }).count == audible.count,
                     "None is silent, and every other theme has its own start plus distinct start, stop and failure sounds")
        suite.expect(audible.allSatisfy { theme in cues.allSatisfy { cue in
                        theme.soundName(for: cue).map { FileManager.default.fileExists(atPath: "/System/Library/Sounds/\($0).aiff") } == true
                     } },
                     "every theme sound is an alert sound macOS ships")
        suite.expect(DictationSoundTheme.defaultValue == .classic
                     && DictationSoundTheme.classic.soundName(for: .start) == "Tink"
                     && DictationSoundTheme.classic.soundName(for: .stop) == "Pop",
                     "the default theme keeps the original Tink and Pop")
        suite.expect(AppLanguage.allCases.allSatisfy { language in
                        let s = FeatureStrings.dictation(language)
                        let names = DictationSoundTheme.allCases.map(s.soundThemeName(for:))
                        return !s.soundsLabel.isEmpty && Set(names).count == names.count && !names.contains("")
                     },
                     "every language names each sound theme distinctly")

        let domain = "vorss.tests.DictationSoundMigration-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        Defaults.migrateDictationPlaySounds(in: defaults)
        let untouched = defaults.string(forKey: DefaultsKey.dictationSoundTheme) == nil
        defaults.set(true, forKey: DefaultsKey.dictationPlaySounds)
        Defaults.migrateDictationPlaySounds(in: defaults)
        suite.expect(untouched && defaults.string(forKey: DefaultsKey.dictationSoundTheme) == nil
                     && defaults.object(forKey: DefaultsKey.dictationPlaySounds) == nil,
                     "sounds left on keep the default theme, and the old switch is cleared")
        defaults.set(false, forKey: DefaultsKey.dictationPlaySounds)
        Defaults.migrateDictationPlaySounds(in: defaults)
        suite.expect(DictationPreferences.load(from: defaults).soundTheme == .none
                     && defaults.object(forKey: DefaultsKey.dictationPlaySounds) == nil,
                     "sounds turned off become the No sound theme")
        defaults.set(DictationSoundTheme.glass.rawValue, forKey: DefaultsKey.dictationSoundTheme)
        Defaults.migrateDictationPlaySounds(in: defaults)
        suite.expect(defaults.string(forKey: DefaultsKey.dictationSoundTheme) == "glass",
                     "the migration runs once and never overrides a later theme choice")
    }

    // MARK: - Speech catalog & compatibility

    private static func catalogAndCompatibility(_ suite: TestSuite) {
        let all = WhisperModelCatalog.all
        let hex = CharacterSet(charactersIn: "0123456789abcdef")
        let required = ["parakeet-unified-en-0.6b", "parakeet-tdt_ctc-110m", "cohere-transcribe-2.0",
                        "cohere-transcribe-2.0-nano", "Qwen3-ASR-0.6B", "canary-180m-flash",
                        "whisper-tiny", "whisper-tiny.en", "whisper-base", "whisper-base.en",
                        "whisper-small", "whisper-small.en", "whisper-medium", "whisper-medium.en",
                        "whisper-large-v3", "whisper-large-v3-turbo", "moonshine-tiny", "gigaam-v3-e2e-rnnt"]
        suite.expect(all.count >= 40
                     && Set(all.map(\.id)).count == all.count
                     && Set(all.map(\.sha256)).count == all.count
                     && Set(all.map { $0.fileName.lowercased() }).count == all.count
                     && required.allSatisfy { WhisperModelCatalog.model(id: $0) != nil },
                     "bundled speech catalog has unique ids/digests and covers curated ASR model families")
        for m in all {
            suite.expect(m.fileName.hasSuffix(".gguf")
                         && m.downloadURL.scheme == "https" && m.downloadURL.host == "huggingface.co"
                         && m.sizeBytes > 0 && m.requiredMemoryBytes > m.sizeBytes
                         && m.sha256.count == 64 && m.sha256.unicodeScalars.allSatisfy(hex.contains)
                         && !m.languages.isEmpty
                         && WhisperModelCatalog.supportedFamilies.contains(m.family),
                         "catalog entry \(m.id) metadata is valid")
        }
        suite.expect(WhisperModelCatalog.model(id: nil) == nil && WhisperModelCatalog.model(id: "unknown") == nil
                     && !WhisperModelCatalog.isHeavy(WhisperModelCatalog.model(id: "whisper-small")!)
                     && WhisperModelCatalog.isHeavy(WhisperModelCatalog.model(id: "whisper-large-v3")!)
                     && WhisperModelCatalog.migratedModelID("tiny") == "whisper-tiny"
                     && WhisperModelCatalog.migratedModelID("small-q5_1") == "whisper-small"
                     && WhisperModelCatalog.migratedModelID("medium-q5_0") == "whisper-medium"
                     && WhisperModelCatalog.migratedModelID("large-v3-turbo-q5_0") == "whisper-large-v3-turbo"
                     && WhisperModelCatalog.migratedModelID("large-v3-turbo-q8_0") == "whisper-large-v3-turbo"
                     && WhisperModelCatalog.migratedModelID("base.en") == "whisper-base.en"
                     && WhisperModelCatalog.migratedModelID("parakeet-unified-en-0.6b") == "parakeet-unified-en-0.6b",
                     "heavy classification and legacy whisper.cpp id migration hold")

        typealias Eval = WhisperModelCompatibilityEvaluator
        let gib: Int64 = 1_073_741_824
        func mac(mem: Int64 = 16 * gib, disk: Int64? = 500_000_000_000, arch: DictationCPUArchitecture = .appleSilicon,
                 os: Int = 15, cores: Int = 8) -> DictationSystemCapabilities {
            DictationSystemCapabilities(physicalMemoryBytes: mem, availableDiskBytes: disk,
                                        architecture: arch, operatingSystemMajorVersion: os, activeProcessorCount: cores)
        }
        let large = WhisperModelCatalog.model(id: "whisper-large-v3")!, req = large.requiredMemoryBytes
        let neededDisk = Eval.requiredDiskBytes(for: large)
        suite.expect(Eval.evaluate(large, on: mac()) == .compatible
                     && Eval.evaluate(large, on: mac(mem: req * 2)) == .slow(.limitedMemory(requiredBytes: req, physicalBytes: req * 2))
                     && Eval.evaluate(large, on: mac(mem: req * 2 - 2)) == .incompatible(.insufficientMemory(requiredBytes: req, physicalBytes: req * 2 - 2))
                     && Eval.evaluate(large, on: mac(mem: req * 4)) == .compatible
                     && Eval.evaluate(large, on: mac(mem: req * 4 - 4)) == .slow(.limitedMemory(requiredBytes: req, physicalBytes: req * 4 - 4))
                     && Eval.evaluate(large, on: mac(mem: 0)) == .incompatible(.insufficientMemory(requiredBytes: req, physicalBytes: 0)),
                     "memory thresholds classify compatible, slow and incompatible")
        suite.expect(Eval.evaluate(large, on: mac(disk: neededDisk)) == .compatible
                     && Eval.evaluate(large, on: mac(disk: neededDisk - 1)) == .incompatible(.insufficientDiskSpace(requiredBytes: neededDisk, availableBytes: neededDisk - 1))
                     && Eval.evaluate(large, on: mac(disk: 0), isInstalled: true) == .compatible
                     && Eval.evaluate(large, on: mac(disk: nil)) == .compatible,
                     "disk checks require headroom unless installed or unknown")
        suite.expect(Eval.evaluate(large, on: mac(arch: .intel)) == .slow(.limitedProcessor)
                     && Eval.evaluate(WhisperModelCatalog.model(id: "whisper-small")!, on: mac(arch: .intel)) == .compatible
                     && Eval.evaluate(large, on: mac(cores: 3)) == .slow(.limitedProcessor)
                     && Eval.evaluate(large, on: mac(arch: .unknown)) == .incompatible(.unsupportedArchitecture)
                     && Eval.evaluate(large, on: mac(os: 13)) == .incompatible(.operatingSystemTooOld(minimumMajorVersion: 14))
                     && Eval.evaluate(large, on: mac(mem: 1, disk: 0, arch: .unknown, os: 1)) == .incompatible(.unsupportedArchitecture)
                     && Eval.evaluate(large, on: mac(mem: 1, disk: 0)) == .incompatible(.insufficientMemory(requiredBytes: req, physicalBytes: 1)),
                     "processor, OS and precedence rules hold")

        let turbo = WhisperModelCatalog.model(id: "whisper-large-v3-turbo")!
        let lowDisk = mac(disk: Eval.requiredDiskBytes(for: turbo) - 1)
        let verdicts = Eval.compatibilities(of: all, on: mac())
        let slowOnly = Eval.compatibilities(of: all, on: mac(mem: 150_000_000))
        let english = [DictationLanguage(identifier: "en-US")]
        let mixed = [DictationLanguage(identifier: "en"), DictationLanguage(identifier: "es"), DictationLanguage(identifier: "it")]
        suite.expect(Eval.recommendedModel(in: all, on: mac(mem: 8 * gib))?.id == "whisper-large-v3-turbo"
                     && Eval.recommendedModel(in: all, on: mac(), languages: english)?.id == "parakeet-unified-en-0.6b"
                     && Eval.recommendedModel(in: all, on: lowDisk)?.id == "whisper-medium"
                     && Eval.recommendedModel(in: all, on: lowDisk, installedIDs: [turbo.id])?.id == turbo.id
                     && Eval.recommendedModel(in: all, on: mac(arch: .unknown)) == nil
                     && verdicts.values.filter { $0 == .recommended }.count == 1
                     && !slowOnly.values.contains(.recommended)
                     && Eval.recommendedModel(in: all, on: mac(), languages: mixed)?.id == "whisper-large-v3-turbo",
                     "recommendations choose the best compatible model for the Mac and language")

        // Order: models that understand every language first, then primary language, then rest.
        let esEn = [DictationLanguage(identifier: "es"), DictationLanguage(identifier: "en")]
        let orderedEsEn = WhisperModelCatalog.ordered(
            all, languages: esEn, compatibilities: Eval.compatibilities(of: all, on: mac(), languages: esEn),
            benchmark: { WhisperModelCatalog.benchmarks[$0.id] })
        let firstNonBoth = orderedEsEn.firstIndex { !WhisperModelCatalog.supports($0, esEn) }!
        suite.expect(orderedEsEn.count == all.count && Set(orderedEsEn.map(\.id)) == Set(all.map(\.id))
                     && orderedEsEn[..<firstNonBoth].allSatisfy { WhisperModelCatalog.supports($0, esEn) }
                     && orderedEsEn[firstNonBoth...].allSatisfy { !WhisperModelCatalog.supports($0, esEn) },
                     "ordering puts models supporting all selected languages first")

        // Catalog parsing, filtering (role/license/minEngine/family), grades, and merge.
        let sha = String(repeating: "a", count: 64)
        let rev = String(repeating: "1", count: 40)
        let catalogJSON = Data("""
        {"schema":2,"transcribeCpp":"0.6.0","models":[
          {"id":"ok-model","name":"OK Model","repository":"handy/ok","revision":"\(rev)","license":"mit","family":"parakeet","languages":["en","es"],"quant":"Q8_0","role":"asr","minEngine":"0.6.0","files":{"Q8_0":{"filename":"ok-Q8_0.gguf","size":1024,"sha256":"\(sha)"}}},
          {"id":"too-new","name":"Future","repository":"handy/new","revision":"\(rev)","license":"mit","family":"parakeet","languages":["en"],"quant":"Q8_0","role":"asr","minEngine":"0.7.0","files":{"Q8_0":{"filename":"new.gguf","size":1024,"sha256":"\(sha)"}}},
          {"id":"nc-model","name":"NC","repository":"handy/nc","revision":"\(rev)","license":"cc-by-nc-4.0","family":"parakeet","languages":["en"],"quant":"Q8_0","role":"asr","minEngine":"0.2.4","files":{"Q8_0":{"filename":"nc.gguf","size":1024,"sha256":"\(sha)"}}},
          {"id":"vad-model","name":"Silero","repository":"handy/vad","revision":"\(rev)","license":"mit","family":"silero_vad","languages":["en"],"quant":"F32","role":"vad","minEngine":"0.2.4","files":{"F32":{"filename":"vad.gguf","size":1024,"sha256":"\(sha)"}}}
        ],"results":{"ok-model":{"accuracy":{"en":{"error":4.64},"es":{"error":3.8},"de":{"error":null}},"performance":{"accelerated":4.085}}}}
        """.utf8)
        let parsed = WhisperModelCatalog.parse(catalogJSON)
        let grades = [(2.25, "A+"), (3.12, "A+"), (3.17, "A"), (3.89, "A"), (3.97, "A-"), (4.99, "A-"), (5.04, "B+"), (6.29, "B+"),
                      (6.3, "B"), (7.91, "B"), (7.97, "B-"), (9.92, "B-"), (10.12, "C+"), (12.59, "C+"), (12.61, "C"), (15.81, "C"),
                      (15.93, "C-"), (19.89, "C-"), (20.04, "D"), (29.94, "D"), (30.11, "F"), (184.2, "F")]
        suite.expect(grades.allSatisfy { WhisperBenchmarks.grade(errorPercent: $0.0) == $0.1 }
                     && parsed?.models.map(\.id) == ["ok-model"]
                     && parsed?.benchmarks["ok-model"] == WhisperBenchmark(errorPercent: ["en": 4.64, "es": 3.8], secondsPer30s: 30 / 4.085, languageCount: 2)
                     && WhisperModelCatalog.parse(Data("{}".utf8)) == nil
                     && WhisperModelCatalog.parse(Data(#"{"schema":3,"models":[],"results":{}}"#.utf8)) == nil
                     && WhisperBenchmarks.score(parsed!.benchmarks["ok-model"]!, languages: [DictationLanguage(identifier: "de")]) == nil
                     && WhisperBenchmarks.score(parsed!.benchmarks["ok-model"]!, languages: esEn) != nil,
                     "catalog parser filters non-ASR/NC/future-engine models and computes grades & scores")

        let catalogText = String(decoding: catalogJSON, as: UTF8.self)
        let oversized = catalogText.replacingOccurrences(of: "1024", with: String(Int64.max))
        suite.expect(WhisperModelCatalog.parse(Data(oversized.utf8))?.models.isEmpty == true,
                     "invalid catalog sizes are rejected before memory and disk estimates can overflow")
        let conflicting = catalogText.replacingOccurrences(of: "ok-model", with: "other-id")
            .replacingOccurrences(of: "ok-Q8_0.gguf", with: "OK-Q8_0.gguf")
        if let parsed, let fetched = WhisperModelCatalog.parse(Data(conflicting.utf8)) {
            suite.expect(fetched.models.count == 1 && WhisperModelCatalog.merged(parsed, fetched).models == parsed.models,
                         "a new catalog id cannot claim the installed file of a bundled model")
        } else {
            suite.expect(false, "expected two valid catalogs for the filename collision test")
        }

        let probe = DictationSystemCapabilities.current(
            modelsDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("WhisperCap-\(UUID().uuidString)/Models"))
        suite.expect(probe.physicalMemoryBytes > 1_000_000_000 && probe.activeProcessorCount > 0
                     && probe.operatingSystemMajorVersion >= 14 && (probe.availableDiskBytes ?? -1) >= 0
                     && DictationSystemCapabilities.current(modelsDirectory: nil).availableDiskBytes == nil,
                     "live system capabilities probe reads memory, cores, OS and disk")
    }

    // MARK: - Whisper model store

    private final class StubDownloader: WhisperModelDownloading, @unchecked Sendable {
        enum Behavior { case deliver(Data), fail(WhisperModelDownloadFailure), hang }
        private let lock = NSLock()
        private var behavior: Behavior
        private var _calls = 0
        private var _resumes: [Data?] = []

        init(_ behavior: Behavior) { self.behavior = behavior }
        var calls: Int { lock.withLock { _calls } }
        var resumes: [Data?] { lock.withLock { _resumes } }
        func set(_ b: Behavior) { lock.withLock { behavior = b } }

        func download(from url: URL, to destination: URL, expectedBytes: Int64, resumeData: Data?,
                      progress: @escaping @Sendable (Int64, Int64) -> Void) async throws {
            let b = lock.withLock { () -> Behavior in _calls += 1; _resumes.append(resumeData); return behavior }
            switch b {
            case .deliver(let data):
                progress(Int64(data.count / 2), expectedBytes)
                try data.write(to: destination)
                progress(Int64(data.count), expectedBytes)
            case .fail(let failure):
                try Data([1, 2, 3]).write(to: destination)
                throw failure
            case .hang:
                try Data([1, 2, 3]).write(to: destination)
                while !Task.isCancelled { try? await Task.sleep(nanoseconds: 5_000_000) }
                throw WhisperModelDownloadFailure(reason: .cancelled, resumeData: nil)
            }
        }
    }

    @MainActor
    private static func modelStore(_ suite: TestSuite) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("WhisperStoreTests-\(UUID().uuidString)")
        let dir = root.appendingPathComponent("Dictation/Models", isDirectory: true)
        let suiteName = "vorss.tests.whisper-model-store"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        defer { try? FileManager.default.removeItem(at: root); defaults.removePersistentDomain(forName: suiteName) }

        let payload = Data((0..<4_096).map { UInt8($0 % 251) })
        let otherPayload = Data(repeating: 7, count: 128)
        func desc(_ id: String, _ data: Data) -> WhisperModelDescriptor {
            WhisperModelDescriptor(
                id: id, displayName: id, summary: "", family: "whisper", fileName: "\(id)-Q8_0.gguf",
                downloadURL: URL(string: "https://huggingface.co/handy-computer/\(id)-gguf/resolve/main/\(id)-Q8_0.gguf")!,
                sizeBytes: Int64(data.count),
                sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
                requiredMemoryBytes: 1_000, languages: ["en", "es"],
                supportsLanguageDetection: true, supportsStreaming: false, isCurated: true)
        }
        let m1 = desc("fixture", payload), m2 = desc("fixture.en", otherPayload)
        func staged() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: WhisperModelFiles.stagingDirectory(in: dir).path)) ?? [] }
        func spin(_ cond: () -> Bool) {
            let end = Date().addingTimeInterval(5)
            while !cond() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        func makeStore(_ dl: StubDownloader, disk: Int64? = 10_000_000_000, onChange: (() -> Void)? = nil) -> WhisperModelStore {
            WhisperModelStore(directory: dir, container: root, catalog: [m1, m2], downloader: dl, defaults: defaults,
                              capabilitiesProvider: { _ in DictationSystemCapabilities(physicalMemoryBytes: 16_000_000_000,
                                  availableDiskBytes: disk, architecture: .appleSilicon, operatingSystemMajorVersion: 15, activeProcessorCount: 8) },
                              onSelectionChange: onChange)
        }

        // File preparation, Time Machine exclusion, stale cleanup, scan & verification
        suite.expect(WhisperModelFiles.prepareDirectory(dir, container: root)
                     && (try? dir.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup == true
                     && ((try? FileManager.default.attributesOfItem(atPath: dir.path))?[.posixPermissions] as? NSNumber)?.intValue == 0o700,
                     "models folder is created 0700 and excluded from Time Machine")
        let leftover = WhisperModelFiles.stagingURL(for: m1, in: dir)
        try? Data([1]).write(to: leftover)
        WhisperModelFiles.prepareDirectory(dir, container: root)
        suite.expect(!FileManager.default.fileExists(atPath: leftover.path), "prepareDirectory sweeps unfinished downloads")

        let truncPath = WhisperModelFiles.fileURL(for: m2, in: dir)
        try? Data([1, 2]).write(to: truncPath)
        suite.expect(WhisperModelFiles.scanInstalledModels(in: dir, catalog: [m1, m2]).isEmpty
                     && !FileManager.default.fileExists(atPath: truncPath.path),
                     "truncated model files are removed on scan")

        let verifyFile = WhisperModelFiles.stagingURL(for: m1, in: dir)
        try? payload.write(to: verifyFile)
        suite.expect((try? WhisperModelFiles.sha256Hex(ofFileAt: verifyFile)) == m1.sha256
                     && (try? WhisperModelFiles.verify(fileAt: verifyFile, against: m1)) != nil,
                     "streamed SHA-256 verifies valid file")
        var tampered = payload; tampered[0] ^= 0xFF
        try? tampered.write(to: verifyFile)
        var verifyErr: WhisperModelStoreError?
        do { try WhisperModelFiles.verify(fileAt: verifyFile, against: m1) } catch let e as WhisperModelStoreError { verifyErr = e } catch {}
        suite.expect(verifyErr == .checksumMismatch, "tampered file fails checksum verification")
        try? payload.dropLast().write(to: verifyFile)
        do { try WhisperModelFiles.verify(fileAt: verifyFile, against: m1) } catch let e as WhisperModelStoreError { verifyErr = e } catch {}
        suite.expect(verifyErr == .sizeMismatch(expectedBytes: m1.sizeBytes, actualBytes: m1.sizeBytes - 1),
                     "short file fails size verification before hashing")
        // Download, install, auto-select, second download, relaunch
        var changes = 0
        let dl = StubDownloader(.deliver(payload))
        let store = makeStore(dl, onChange: { changes += 1 })
        // The new engine cannot use .bin files. A settings refresh must preserve them for rollback.
        let legacyBin = dir.appendingPathComponent("ggml-medium-q5_0.bin")
        try? Data([1, 2, 3]).write(to: legacyBin)
        defaults.set("medium-q5_0", forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        suite.expect((try? Data(contentsOf: legacyBin)) == Data([1, 2, 3]), "refresh preserves prior downloads")
        suite.expect(store.selectedModelID == "whisper-medium"
                     && defaults.string(forKey: DefaultsKey.dictationWhisperModel) == "whisper-medium",
                     "refresh migrates legacy dictationWhisperModel ids in defaults")
        defaults.set("", forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        suite.expect(store.installedModelIDs.isEmpty && store.selectedModelID == nil, "fresh store has no installed or selected model")
        _ = store.download(m1.id)
        _ = store.download(m1.id) // duplicate ignored
        spin { store.state(for: m1.id) == .installed }
        let url = store.modelURL(for: m1.id)
        suite.expect(store.installedModelIDs == [m1.id] && dl.calls == 1 && staged().isEmpty
                     && url.flatMap { try? Data(contentsOf: $0) } == payload
                     && ((try? FileManager.default.attributesOfItem(atPath: url?.path ?? ""))?[.posixPermissions] as? NSNumber)?.intValue == 0o600
                     && store.selectedModelID == m1.id && changes == 1,
                     "verified download installs 0600, clears staging and auto-selects when none selected")

        dl.set(.deliver(otherPayload))
        store.download(m2.id)
        spin { store.state(for: m2.id) == .installed }
        suite.expect(store.installedModelIDs == [m1.id, m2.id] && store.selectedModelID == m1.id && changes == 1,
                     "subsequent downloads keep current selection")

        // Selection & deletion
        store.select("unknown")
        suite.expect(store.selectedModelID == m1.id, "unknown model cannot be selected")
        store.delete(m1.id)
        suite.expect(store.installedModelIDs == [m2.id] && store.selectedModelID == nil && changes == 2,
                     "deleting the selected model removes it and clears selection")
        store.delete(m2.id)

        // Failures: tampered, wrong size, transport + resume, HTTP, disk space, unknown, nil dir
        dl.set(.deliver(tampered))
        store.download(m1.id); spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .failed(.checksumMismatch) && staged().isEmpty, "checksum mismatch cleans staging")

        let resumeToken = Data("resume".utf8)
        dl.set(.fail(WhisperModelDownloadFailure(reason: .transport("offline"), resumeData: resumeToken)))
        store.download(m1.id); spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .failed(.downloadFailed("offline")), "transport failure recorded")
        dl.set(.deliver(payload))
        store.download(m1.id); spin { store.state(for: m1.id) == .installed }
        suite.expect(dl.resumes.last == resumeToken, "retry passes resumeData")
        store.delete(m1.id)

        dl.set(.fail(WhisperModelDownloadFailure(reason: .httpStatus(404), resumeData: nil)))
        store.download(m1.id); spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .failed(.httpStatus(404)), "HTTP failure recorded")
        store.cancelDownload(m1.id)
        suite.expect(store.state(for: m1.id) == .notInstalled, "cancelDownload dismisses failure")

        // Disk reservation for in-flight download + cancelAllDownloads
        let tightDisk = WhisperModelCompatibilityEvaluator.requiredDiskBytes(for: m1) + m2.sizeBytes / 2
        let tightStore = makeStore(StubDownloader(.hang), disk: tightDisk)
        tightStore.refresh()
        tightStore.download(m1.id); spin { !staged().isEmpty }
        suite.expect(tightStore.pendingDownloadBytes == m1.sizeBytes
                     && tightStore.download(m2.id) == nil
                     && tightStore.compatibilities(languages: [])[m2.id]?.canRun == false,
                     "in-flight download reserves disk space against concurrent downloads")
        tightStore.cancelAllDownloads()
        spin { staged().isEmpty }
        suite.expect(tightStore.pendingDownloadBytes == 0 && staged().isEmpty, "cancelAllDownloads frees space and sweeps staging")

        dl.set(.deliver(payload))
        store.download(m1.id)?.cancel()
        spin { !store.state(for: m1.id).isBusy }
        suite.expect(store.state(for: m1.id) == .notInstalled && store.modelURL(for: m1.id) == nil && staged().isEmpty,
                     "cancelling the returned download task leaves the speech model ready for retry")

        // Stale selection replaced on install
        defaults.set("stale-model", forKey: DefaultsKey.dictationWhisperModel)
        store.refresh()
        store.download(m1.id); spin { store.state(for: m1.id) == .installed }
        suite.expect(store.selectedModelID == m1.id, "newly installed model replaces uninstalled/stale selection")

        let homeless = WhisperModelStore(directory: nil, container: nil, catalog: [m1], downloader: dl, defaults: defaults)
        suite.expect(homeless.download(m1.id) == nil && homeless.state(for: m1.id) == .failed(.storageUnavailable),
                     "missing directory reports storageUnavailable")
    }

    // MARK: - Transcribe engine

    private static func whisperEngine(_ suite: TestSuite) {
        let url = URL(fileURLWithPath: "/tmp/whisper-base.en-Q8_0.gguf")
        suite.expect(WhisperModelLookup.resolve(modelID: nil, installedFileURL: { _ in url }) == .noModelSelected
                     && WhisperModelLookup.resolve(modelID: " whisper-base.en ", installedFileURL: { _ in nil }) == .missing(modelID: "whisper-base.en")
                     && WhisperModelLookup.resolve(modelID: "whisper-base.en", installedFileURL: { _ in url }) == .installed(modelID: "whisper-base.en", fileURL: url)
                     && WhisperEngineSupport.availability(for: .noModelSelected) == .unsupported(.noModelSelected)
                     && WhisperEngineSupport.availability(for: .installed(modelID: "t", fileURL: url), fileExists: { _ in true }) == .available,
                     "model lookup and availability rules hold")

        let nemotronLangs = ["en-US", "es-ES", "de-DE", "nb-NO"]
        let whisperLangs = ["en", "es", "no", "tl", "yue"]
        suite.expect(WhisperEngineSupport.nativeLanguage(for: .automatic, advertised: whisperLangs) == nil
                     && WhisperEngineSupport.nativeLanguage(for: DictationLanguage(identifier: "de"), advertised: nemotronLangs) == "de-DE"
                     && WhisperEngineSupport.nativeLanguage(for: DictationLanguage(identifier: "en-US"), advertised: whisperLangs) == "en"
                     && WhisperEngineSupport.nativeLanguage(for: DictationLanguage(identifier: "nb-NO"), advertised: whisperLangs) == "no"
                     && WhisperEngineSupport.nativeLanguage(for: DictationLanguage(identifier: "fil"), advertised: whisperLangs) == "tl"
                     && WhisperEngineSupport.nativeLanguage(for: DictationLanguage(identifier: "yue-HK"), advertised: whisperLangs) == "yue"
                     && WhisperEngineSupport.nativeLanguage(for: DictationLanguage(identifier: "ja"), advertised: nemotronLangs) == nil
                     && WhisperEngineSupport.threadCount(performanceCores: 4, activeProcessors: 10) == 4
                     && WhisperEngineSupport.threadCount(performanceCores: 16, activeProcessors: 32) == 8
                     && WhisperEngineSupport.threadCount(performanceCores: nil, activeProcessors: 10) == 5,
                     "native language matching and thread counts map cleanly")

        let picked = [DictationLanguage(identifier: "en-GB"), DictationLanguage(identifier: "nb-NO")]
        suite.expect(WhisperEngineSupport.languageRequest(for: [], supportsLanguageDetection: true, advertised: whisperLangs) == nil
                     && WhisperEngineSupport.languageRequest(for: [picked[1]], supportsLanguageDetection: true, advertised: whisperLangs) == "no"
                     && WhisperEngineSupport.languageRequest(for: picked, supportsLanguageDetection: true, advertised: whisperLangs) == nil
                     && WhisperEngineSupport.languageRequest(for: picked, supportsLanguageDetection: false, advertised: whisperLangs) == "en"
                     && WhisperEngineSupport.resolvedLanguage(detected: "no", requested: nil, in: picked) == DictationLanguage(identifier: "nb-NO")
                     && WhisperEngineSupport.resolvedLanguage(detected: nil, requested: "en", in: picked) == DictationLanguage(identifier: "en-GB")
                     && WhisperEngineSupport.resolvedLanguage(detected: "fr", requested: nil, in: picked) == .automatic
                     && WhisperEngineSupport.resolvedLanguage(detected: "es", requested: nil, in: []) == DictationLanguage(identifier: "es"),
                     "multi-language selection uses language ID when supported and primary language otherwise")

        // Chunking for long-form vs bounded models
        let longBounds = WhisperEngineSupport.chunkBounds(sampleCount: 16_000 * 120, supportsLongForm: true, maxAudioMilliseconds: 30_000)
        var audioWithPause = [Float](repeating: 0.25, count: 16_000 * 35)
        for i in (16_000 * 11)..<(16_000 * 13) { audioWithPause[i] = 0 } // quiet gap around 12 s
        let bounded = WhisperEngineSupport.chunkBounds(
            sampleCount: audioWithPause.count, supportsLongForm: false, maxAudioMilliseconds: 30_000, samples: audioWithPause)
        suite.expect(longBounds == [0..<(16_000 * 120)]
                     && bounded.count >= 2
                     && bounded.first?.lowerBound == 0 && bounded.last?.upperBound == audioWithPause.count
                     && bounded.allSatisfy { $0.count <= 16_000 * 15 }
                     && (16_000 * 11...16_000 * 13).contains(bounded[0].upperBound)
                     && WhisperEngineSupport.joinTranscripts(["Hello", "world."]) == "Hello world."
                     && WhisperEngineSupport.joinTranscripts(["你好", "世界。"]) == "你好世界。",
                     "chunking passes long-form through, splits bounded audio on pauses, and joins cleanly")

        let ramp = (0..<48).map(Float.init)
        let brief = DictationAudio(samples: [0.1, -0.2, 0.3])
        let padded = WhisperEngineSupport.decoderSamples(for: brief)
        let threeSeconds = DictationAudio(samples: [Float](repeating: 0.2, count: 48_000))
        suite.expect(padded.count == 8_000 && padded.starts(with: brief.samples)
                     && padded.dropFirst(brief.samples.count).allSatisfy { $0 == 0 }
                     && WhisperEngineSupport.decoderSamples(for: threeSeconds) == threeSeconds.samples
                     && WhisperEngineSupport.decoderSamples(for: DictationAudio(samples: [])).isEmpty,
                     "local decoders get trailing silence for tiny clips and unchanged three-second audio")
        let down = WhisperEngineSupport.resampled(ramp, from: 48_000)
        let up = WhisperEngineSupport.resampled([0, 1, 2, 3], from: 8_000)
        suite.expect(down.count == 16 && down[1] == 3 && up.count == 8 && up[1] == 0.5
                     && WhisperEngineSupport.resampled(ramp, from: 16_000) == ramp,
                     "resampler scales down, up and passes 16 kHz through")

        suite.expect(WhisperEngineSupport.cleanedTranscript(" Hello, world.") == "Hello, world."
                     && WhisperEngineSupport.cleanedTranscript(" [BLANK_AUDIO]") == ""
                     && WhisperEngineSupport.cleanedTranscript(" (wind blowing)") == ""
                     && WhisperEngineSupport.cleanedTranscript(" ♪ ♪") == ""
                     && WhisperEngineSupport.cleanedTranscript(" Hello [Music]. Again") == "Hello. Again"
                     && WhisperEngineSupport.cleanedTranscript(" Ça va ? Oui !") == "Ça va ? Oui !",
                     "transcript cleanup strips annotations and keeps speech")

        // Native library checks
        suite.expect(WhisperEngine.libraryVersion == WhisperModelCatalog.engineVersion && WhisperEngine.hasGPUBackend,
                     "vendored transcribe.cpp \(WhisperModelCatalog.engineVersion) links with Metal backend")
        let unsafe = ["GGML_BACKTRACE_LLDB", "GGML_BACKEND_PATH", "TRANSCRIBE_DUMP_DIR"]
        unsafe.forEach { setenv($0, "/tmp/bad", 1) }
        TranscribeCppClearUnsafeEnvironment()
        suite.expect(unsafe.allSatisfy { getenv($0) == nil }, "unsafe ggml/transcribe environment variables are cleared")

        let tone = (0..<16_000).map { 0.2 * sin(Float($0) * 2 * .pi * 440 / 16_000) }
        let none = WhisperEngine { .noModelSelected }
        suite.expect(runAsync { await none.availability() } == .unsupported(.noModelSelected)
                     && runAsyncError { try await none.prepare() } == .noModelSelected
                     && runAsyncError { try await none.transcribe(DictationAudio(samples: Array(tone.prefix(1_600))), language: .automatic) } == .noModelSelected
                     && runAsyncError { try await none.transcribe(DictationAudio(samples: [Float](repeating: 0, count: 16_000)), language: .automatic) } == .nothingRecognized,
                     "WhisperEngine checks the model even for short audio and skips silence")

        let garbageURL = FileManager.default.temporaryDirectory.appendingPathComponent("vorssaint-garbage-\(UUID().uuidString).gguf")
        defer { try? FileManager.default.removeItem(at: garbageURL) }
        try? Data("not a model".utf8).write(to: garbageURL)
        let garbage = WhisperEngine { .installed(modelID: "whisper-tiny", fileURL: garbageURL) }
        suite.expect(runAsyncError { try await garbage.prepare() } == .modelMissing && !garbage.isModelLoaded,
                     "corrupt model file fails cleanly as modelMissing")

        // Optional real-model smoke test
        let env = ProcessInfo.processInfo.environment
        if let modelPath = env["VORSSAINT_WHISPER_TEST_MODEL"], let audioPath = env["VORSSAINT_WHISPER_TEST_AUDIO"] {
            let modelURL = URL(fileURLWithPath: modelPath), audioURL = URL(fileURLWithPath: audioPath)
            guard let file = try? AVAudioFile(forReading: audioURL),
                  let buf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buf)) != nil, let ch = buf.floatChannelData?[0] else {
                suite.expect(false, "could not read \(audioPath)")
                return
            }
            let audio = DictationAudio(samples: Array(UnsafeBufferPointer(start: ch, count: Int(buf.frameLength))),
                                       sampleRate: file.processingFormat.sampleRate)
            let lang = env["VORSSAINT_WHISPER_TEST_LANG"].map { DictationLanguage(identifier: $0) } ?? .automatic
            let engine = WhisperEngine { .installed(modelID: modelURL.lastPathComponent, fileURL: modelURL) }
            let result = runAsyncResult { try await engine.transcribe(audio, language: lang) }
            if case .success(let text) = result {
                print("transcribe.cpp transcript: \(text)")
                suite.expect(!text.isEmpty && text == text.trimmingCharacters(in: .whitespacesAndNewlines),
                             "real transcribe.cpp transcription is non-empty and trimmed")
                if let expected = env["VORSSAINT_WHISPER_TEST_EXPECT"] {
                    suite.expect(text.lowercased().contains(expected.lowercased()), "transcript contains \"\(expected)\"")
                }
            } else {
                suite.expect(false, "real transcribe.cpp transcription failed: \(result)")
            }
            suite.expect(engine.isModelLoaded, "model stays loaded after transcription")
            if env["VORSSAINT_WHISPER_TEST_LIVE"] != nil {
                final class Latest: @unchecked Sendable {
                    private let lock = NSLock()
                    private var text = "", at = Date.distantPast
                    func set(_ value: String) { lock.withLock { text = value; at = Date() } }
                    func get() -> String { lock.withLock { text } }
                    func changed(within seconds: TimeInterval) -> Bool { lock.withLock { Date().timeIntervalSince(at) < seconds } }
                }
                let latest = Latest()
                let start = Date()
                if let live = engine.startLiveTranscription(language: lang, onText: { latest.set($0) }) {
                    let step = Int(DictationAudio.targetSampleRate / 10)
                    let samples = WhisperEngineSupport.resampled(audio.samples, from: audio.sampleRate)
                    for offset in stride(from: 0, to: samples.count, by: step) {
                        live.append(Array(samples[offset..<min(offset + step, samples.count)]))
                        Thread.sleep(forTimeInterval: 0.02)
                    }
                    let end = Date().addingTimeInterval(10)
                    while Date() < end, latest.get().isEmpty || latest.changed(within: 0.5) { Thread.sleep(forTimeInterval: 0.05) }
                    live.stop()
                    print("transcribe.cpp live preview (\(String(format: "%.2f", Date().timeIntervalSince(start))) s): \(latest.get())")
                    suite.expect(!latest.get().isEmpty, "a streaming model shows a live preview")
                } else {
                    suite.expect(false, "live transcription did not start")
                }
            }
            let cancelled = runAsyncError { () async throws -> String in
                let task = Task { try await engine.transcribe(audio, language: lang) }
                task.cancel()
                return try await task.value
            }
            suite.expect(cancelled == .cancelled, "cancelled transcription throws cancelled")
            engine.unload()
            suite.expect(!engine.isModelLoaded, "unload releases the model")
        } else {
            print("transcribe.cpp engine transcription: SKIPPED (set VORSSAINT_WHISPER_TEST_MODEL and VORSSAINT_WHISPER_TEST_AUDIO)")
        }
    }

    // MARK: - Shared async test helpers

    private final class Box<T>: @unchecked Sendable { var value: T? }

    static func runAsyncResult<T>(_ body: @escaping @Sendable () async throws -> T) -> Result<T, Error> {
        let box = Box<Result<T, Error>>(), done = DispatchSemaphore(value: 0)
        Task.detached {
            do { box.value = .success(try await body()) } catch { box.value = .failure(error) }
            done.signal()
        }
        guard done.wait(timeout: .now() + 120) == .success, let value = box.value else {
            return .failure(DictationError.underlying("timed out"))
        }
        return value
    }

    static func runAsync<T>(_ body: @escaping @Sendable () async -> T) -> T? {
        try? runAsyncResult { await body() }.get()
    }

    static func runAsyncError<T>(_ body: @escaping @Sendable () async throws -> T) -> DictationError? {
        if case .failure(let e) = runAsyncResult(body) { return e as? DictationError }
        return nil
    }
}
