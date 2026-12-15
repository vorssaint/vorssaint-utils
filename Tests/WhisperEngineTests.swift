// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AVFoundation
import Foundation
import WhisperCpp

/// The Whisper engine's pure decisions, the native library's link and error
/// paths, and, when a model is supplied, a real transcription:
///
///     VORSSAINT_WHISPER_TEST_MODEL=/path/ggml-tiny.en.bin \
///     VORSSAINT_WHISPER_TEST_AUDIO=/path/speech.wav \
///     VORSSAINT_WHISPER_TEST_EXPECT="dictation test" \
///     ./build.sh --test-suite=dictation
///
/// No model ships with the repository, so the transcription check is skipped
/// (and says so) without them.
enum WhisperEngineTests {
    static func run(_ suite: TestSuite) {
        suite.run("whisper engine support") { supportChecks(suite) }
        suite.run("whisper engine native") { nativeChecks(suite) }
        let environment = ProcessInfo.processInfo.environment
        if let model = environment["VORSSAINT_WHISPER_TEST_MODEL"],
           let audio = environment["VORSSAINT_WHISPER_TEST_AUDIO"] {
            suite.run("whisper engine transcription") {
                transcriptionChecks(suite, model: URL(fileURLWithPath: model),
                                    audio: URL(fileURLWithPath: audio),
                                    expected: environment["VORSSAINT_WHISPER_TEST_EXPECT"])
            }
        } else {
            print("whisper engine transcription: SKIPPED (set VORSSAINT_WHISPER_TEST_MODEL and VORSSAINT_WHISPER_TEST_AUDIO)")
        }
    }

    // MARK: Pure decisions

    private static func supportChecks(_ suite: TestSuite) {
        let url = URL(fileURLWithPath: "/tmp/ggml-base.en.bin")
        suite.expect(WhisperModelLookup.resolve(modelID: nil, installedFileURL: { _ in url }) == .noModelSelected
                     && WhisperModelLookup.resolve(modelID: "  ", installedFileURL: { _ in url }) == .noModelSelected,
                     "no selected model resolves to noModelSelected")
        suite.expect(WhisperModelLookup.resolve(modelID: " base.en ", installedFileURL: { _ in nil })
                        == .missing(modelID: "base.en"),
                     "a selected model without a verified file is missing")
        var asked: String?
        let installed = WhisperModelLookup.resolve(modelID: "base.en") { asked = $0; return url }
        suite.expect(installed == .installed(modelID: "base.en", fileURL: url) && asked == "base.en",
                     "an installed model resolves to its file, asked for by trimmed id")

        suite.expect(WhisperEngineSupport.availability(for: .noModelSelected) == .unsupported(.noModelSelected)
                     && WhisperEngineSupport.availability(for: .missing(modelID: "tiny")) == .unsupported(.modelMissing),
                     "the engine reports a missing selection and a missing file")
        suite.expect(WhisperEngineSupport.availability(for: .installed(modelID: "tiny", fileURL: url),
                                                       fileExists: { _ in false }) == .unsupported(.modelMissing)
                     && WhisperEngineSupport.availability(for: .installed(modelID: "tiny", fileURL: url),
                                                          fileExists: { _ in true }) == .available,
                     "an installed model is available only while its file exists")

        func code(_ identifier: String?) -> String? {
            WhisperEngineSupport.whisperLanguageCode(for: DictationLanguage(identifier: identifier))
        }
        suite.expect(code(nil) == nil && code("auto") == nil, "automatic language lets whisper detect it")
        suite.expect(code("en-US") == "en" && code("pt_BR") == "pt" && code("zh-Hans") == "zh"
                     && code("IT") == "it",
                     "BCP-47 identifiers become whisper's lower-case primary language")
        suite.expect(code("nb-NO") == "no" && code("fil") == "tl" && code("jv") == "jw"
                     && code("iw") == "he" && code("yue-HK") == "yue",
                     "languages whisper names differently are mapped")

        suite.expect(WhisperEngineSupport.threadCount(performanceCores: 4, activeProcessors: 10) == 4
                     && WhisperEngineSupport.threadCount(performanceCores: 16, activeProcessors: 32) == 8
                     && WhisperEngineSupport.threadCount(performanceCores: nil, activeProcessors: 10) == 5
                     && WhisperEngineSupport.threadCount(performanceCores: 0, activeProcessors: 1) == 1,
                     "decoding uses the performance cores, between one and eight")

        let ramp = (0..<48).map { Float($0) }
        let down = WhisperEngineSupport.resampled(ramp, from: 48_000)
        suite.expect(down.count == 16 && down.first == 0 && down[1] == 3 && down.last == 45,
                     "48 kHz audio is resampled to 16 kHz")
        let up = WhisperEngineSupport.resampled([0, 1, 2, 3], from: 8_000)
        suite.expect(up.count == 8 && up[1] == 0.5 && up[2] == 1,
                     "8 kHz audio is interpolated up to 16 kHz")
        suite.expect(WhisperEngineSupport.resampled(ramp, from: 16_000) == ramp
                     && WhisperEngineSupport.resampled(ramp, from: 0) == ramp,
                     "16 kHz audio and an unknown rate pass through")

        let cleaned = WhisperEngineSupport.cleanedTranscript
        suite.expect(cleaned(" Hello, this is a test.") == "Hello, this is a test.",
                     "whisper's leading space is trimmed")
        suite.expect(cleaned(" [BLANK_AUDIO]") == "" && cleaned("[Music] [Applause]") == ""
                     && cleaned(" (wind blowing)") == "" && cleaned("*laughs*") == "" && cleaned(" ♪ ♪") == "",
                     "a transcript of sound annotations only means nothing was said")
        suite.expect(cleaned(" Hello [Music]. Again") == "Hello. Again"
                     && cleaned("[BLANK_AUDIO] Ciao a tutti") == "Ciao a tutti",
                     "annotations are removed with the space before them")
        suite.expect(cleaned(" Ça va ? Oui !") == "Ça va ? Oui !"
                     && cleaned(" Call me (maybe) later") == "Call me (maybe) later"
                     && cleaned(" one\n two   three") == "one two three",
                     "spoken punctuation spacing and parentheses inside text are kept")
    }

    // MARK: Native library

    private static func nativeChecks(_ suite: TestSuite) {
        suite.expect(WhisperEngine.libraryVersion == "1.9.6", "the vendored whisper.cpp release links")
        suite.expect(WhisperEngine.hasGPUBackend, "the Metal backend is compiled in")
        let unsafe = ["GGML_BACKTRACE_LLDB", "GGML_BACKEND_PATH", "ANEFORGE_ENCODER"]
        for name in unsafe { setenv(name, "/tmp/vorssaint-test-elsewhere", 1) }
        WhisperCppClearUnsafeEnvironment()
        suite.expect(unsafe.allSatisfy { getenv($0) == nil },
                     "variables that would make ggml run or load outside code are cleared")

        let speech = DictationAudio(samples: tone(seconds: 1))
        let none = WhisperEngine { .noModelSelected }
        suite.expect(wait { await none.availability() } == .unsupported(.noModelSelected),
                     "the engine without a selection is unavailable")
        suite.expect(error(of: { try await none.prepare() }) == .noModelSelected
                     && error(of: { try await none.transcribe(speech, language: .automatic) }) == .noModelSelected,
                     "preparing or transcribing without a selection fails with noModelSelected")

        let selection = Box<String>()
        let selected = WhisperEngine(selectedModelID: { selection.value }, installedFileURL: { _ in nil })
        let before = wait { await selected.availability() }
        selection.value = "base.en"
        suite.expect(before == .unsupported(.noModelSelected)
                     && wait { await selected.availability() } == .unsupported(.modelMissing),
                     "the preferences engine reads the selection again on every check")

        let missingURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-whisper-missing-\(UUID().uuidString).bin")
        let missing = WhisperEngine { .installed(modelID: "tiny", fileURL: missingURL) }
        suite.expect(wait { await missing.availability() } == .unsupported(.modelMissing)
                     && error(of: { try await missing.prepare() }) == .modelMissing,
                     "a model file that vanished reports modelMissing")

        let garbageURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-whisper-garbage-\(UUID().uuidString).bin")
        defer { try? FileManager.default.removeItem(at: garbageURL) }
        do {
            try Data("not a ggml model".utf8).write(to: garbageURL)
            let garbage = WhisperEngine { .installed(modelID: "tiny", fileURL: garbageURL) }
            suite.expect(wait { await garbage.availability() } == .available,
                         "a present file is reported available before it is read")
            suite.expect(error(of: { try await garbage.prepare() }) == .modelMissing && !garbage.isModelLoaded,
                         "a file whisper.cpp cannot load fails cleanly as modelMissing")
        } catch {
            suite.expect(false, "could not write the garbage model fixture: \(error)")
        }

        suite.expect(error(of: { try await none.transcribe(DictationAudio(samples: tone(seconds: 0.1)),
                                                           language: .automatic) }) == .audioTooShort,
                     "a recording shorter than the minimum never reaches the model")
        suite.expect(error(of: { try await none.transcribe(DictationAudio(samples: [Float](repeating: 0, count: 16_000)),
                                                           language: .automatic) }) == .nothingRecognized,
                     "silence never reaches the model, which would invent a sentence")
    }

    // MARK: Real model

    private static func transcriptionChecks(_ suite: TestSuite, model: URL, audio: URL, expected: String?) {
        guard let samples = readSamples(audio) else {
            suite.expect(false, "could not read \(audio.path)")
            return
        }
        let engine = WhisperEngine { .installed(modelID: model.lastPathComponent, fileURL: model) }
        suite.expect(wait { await engine.availability() } == .available, "the supplied model is available")
        let started = Date()
        let result = waitResult { try await engine.transcribe(samples, language: .automatic) }
        let elapsed = Date().timeIntervalSince(started)
        switch result {
        case let .success(text):
            print("whisper transcript (\(String(format: "%.2f", elapsed)) s): \(text)")
            suite.expect(!text.isEmpty && text == text.trimmingCharacters(in: .whitespacesAndNewlines),
                         "the transcript is non-empty and trimmed")
            if let expected {
                suite.expect(text.lowercased().contains(expected.lowercased()),
                             "the transcript \"\(text)\" contains \"\(expected)\"")
            }
        case let .failure(error):
            suite.expect(false, "transcription failed: \(error)")
        }
        suite.expect(engine.isModelLoaded, "the model stays loaded between dictations")

        let cancelled = waitResult { () async throws -> String in
            let task = Task { try await engine.transcribe(samples, language: .automatic) }
            task.cancel()
            return try await task.value
        }
        if case let .failure(error) = cancelled {
            suite.expect(error as? DictationError == .cancelled, "a cancelled transcription ends with cancelled")
        } else {
            suite.expect(false, "a cancelled transcription still produced text")
        }

        engine.unload()
        suite.expect(!engine.isModelLoaded, "unload releases the model")
    }

    // MARK: Helpers

    private static func tone(seconds: Double) -> [Float] {
        (0..<Int(seconds * DictationAudio.targetSampleRate)).map {
            0.2 * sin(Float($0) * 2 * .pi * 440 / Float(DictationAudio.targetSampleRate))
        }
    }

    private static func readSamples(_ url: URL) -> DictationAudio? {
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil,
              let channel = buffer.floatChannelData?[0] else { return nil }
        return DictationAudio(samples: Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength))),
                              sampleRate: file.processingFormat.sampleRate)
    }

    private final class Box<Value>: @unchecked Sendable {
        var value: Value?
    }

    private static func waitResult<T>(_ operation: @escaping @Sendable () async throws -> T) -> Result<T, Error> {
        let box = Box<Result<T, Error>>()
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            do { box.value = .success(try await operation()) } catch { box.value = .failure(error) }
            done.signal()
        }
        guard done.wait(timeout: .now() + 120) == .success, let value = box.value else {
            return .failure(DictationError.underlying("timed out"))
        }
        return value
    }

    private static func wait<T>(_ operation: @escaping @Sendable () async -> T) -> T? {
        try? waitResult { await operation() }.get()
    }

    private static func error<T>(of operation: @escaping @Sendable () async throws -> T) -> DictationError? {
        if case let .failure(error) = waitResult(operation) { return error as? DictationError }
        return nil
    }
}
