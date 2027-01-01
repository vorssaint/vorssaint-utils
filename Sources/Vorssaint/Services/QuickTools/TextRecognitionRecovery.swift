// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Darwin
import Foundation
import ImageIO
import Vision

/// What a recognition run needs to behave the same in this process and in a
/// helper: the helper receives it as JSON, so nothing about the request lives
/// only in memory.
struct TextRecognitionSettings: Codable, Equatable {
    var accurate: Bool
    var languageCorrection: Bool
    var automaticallyDetectsLanguage: Bool
    var languages: [String]
}

/// One recognized line, in Vision's normalized bottom-left coordinates.
struct TextRecognitionLine: Codable, Equatable {
    let text: String
    let x: Double
    let y: Double
}

/// The helper's answer. Either `lines`, or the error Vision reported.
struct TextRecognitionResponse: Codable, Equatable {
    var lines: [TextRecognitionLine]?
    var errorDomain: String?
    var errorCode: Int?
}

enum TextRecognitionFailure: Error, Equatable {
    /// The accurate model failed in this process and in a fresh one, so only
    /// a restart of the app is left to suggest.
    case restartNeeded
}

/// On some Macs the accurate model fails to load its compiled bundle
/// (`E5RT ... Code: 13`) and Vision reports `TextRecognition.CRImageReaderError`
/// code 1. Once a process has hit it, every later accurate request in that
/// process fails the same way, even with the bundle cache deleted or the CPU
/// selected (issue #3844); a new process reads fine. The fix is to read again
/// in a short-lived copy of this executable.
enum TextRecognitionRecovery {
    static let helperArgument = "--recognize-text"
    static let helperTimeout: TimeInterval = 90
    private static let readerErrorName = "CRImageReaderError"
    private static let maxHelperOutputBytes = 8 * 1024 * 1024

    // MARK: Decisions

    /// True for the reader failure above, matched on the error's domain and
    /// code, never its localized text. The domain carries the module name
    /// ("TextRecognition.CRImageReaderError"), and Vision may hand the error
    /// back wrapped, so the underlying chain counts too.
    static func isReaderFailure(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        var depth = 0
        while let candidate = current, depth < 8 {
            if isReaderFailure(domain: candidate.domain, code: candidate.code) { return true }
            current = candidate.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        return false
    }

    static func isReaderFailure(domain: String, code: Int) -> Bool {
        guard code == 1 else { return false }
        return domain == readerErrorName || domain.hasSuffix("." + readerErrorName)
    }

    /// Only the accurate model needs the retry; the fast model does not use
    /// the failing runtime.
    static func shouldRecoverOutOfProcess(_ error: Error, settings: TextRecognitionSettings) -> Bool {
        settings.accurate && isReaderFailure(error)
    }

    /// Reads once here. When that fails with the reader failure, reads again
    /// out of process. Any other error is returned as it came, and a failed
    /// recovery becomes `restartNeeded`.
    static func resolve(settings: TextRecognitionSettings,
                        inProcess: () throws -> [TextRecognitionLine],
                        outOfProcess: () -> [TextRecognitionLine]?) throws -> [TextRecognitionLine] {
        do {
            return try inProcess()
        } catch {
            guard shouldRecoverOutOfProcess(error, settings: settings) else { throw error }
            guard let lines = outOfProcess() else { throw TextRecognitionFailure.restartNeeded }
            return lines
        }
    }

    // MARK: Screen Text fallback

    enum AccurateAttempt: Equatable {
        case lines(nonEmpty: Bool)
        case restartNeeded
    }

    enum ScreenTextResolution: Equatable {
        case accurateText
        case fastText(noted: Bool)
        case empty
        case restartFailure
    }

    /// What Screen Text does after its accurate read. A read with no text, or
    /// one that failed for another reason, still gets the quiet second chance
    /// with the fast model. After a failed recovery the fast text is kept but
    /// flagged: it cannot read accented letters, so the user is told instead
    /// of receiving a quietly worse copy. With no fast text either, the user
    /// gets the restart message, not "No text found".
    static func screenTextResolution(_ attempt: AccurateAttempt, fastHasText: Bool) -> ScreenTextResolution {
        switch attempt {
        case .lines(nonEmpty: true):
            return .accurateText
        case .lines(nonEmpty: false):
            return fastHasText ? .fastText(noted: false) : .empty
        case .restartNeeded:
            return fastHasText ? .fastText(noted: true) : .restartFailure
        }
    }

    // MARK: In-process read

    /// The one place that builds the Vision request, for both processes.
    /// `attach` lets a caller keep the request to cancel it.
    static func read(_ image: CGImage,
                     settings: TextRecognitionSettings,
                     attach: ((VNRequest) throws -> Void)? = nil) throws -> [TextRecognitionLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = settings.accurate ? .accurate : .fast
        request.usesLanguageCorrection = settings.languageCorrection
        request.automaticallyDetectsLanguage = settings.automaticallyDetectsLanguage
        if !settings.languages.isEmpty,
           let supported = try? request.supportedRecognitionLanguages(), !supported.isEmpty {
            let available = settings.languages.filter { supported.contains($0) }
            if !available.isEmpty { request.recognitionLanguages = available }
        }
        try attach?(request)
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return TextRecognitionLine(text: candidate.string,
                                       x: Double(observation.boundingBox.minX),
                                       y: Double(observation.boundingBox.midY))
        }
    }

    /// Reads in this process and, if the accurate model fails to load, in a
    /// fresh one. Blocks, so call it off the main thread.
    static func recognize(_ image: CGImage,
                          settings: TextRecognitionSettings,
                          attach: ((VNRequest) throws -> Void)? = nil,
                          cancellation: BoundedProcessCancellation? = nil) throws -> [TextRecognitionLine] {
        try resolve(settings: settings,
                    inProcess: { try read(image, settings: settings, attach: attach) },
                    outOfProcess: {
                        runHelper(image: image, settings: settings, cancellation: cancellation)
                    })
    }

    // MARK: Helper process

    /// Runs this executable again with the hidden argument. The image and the
    /// settings travel through a private temporary directory, the lines come
    /// back as JSON on stdout, and the directory is deleted either way.
    static func runHelper(image: CGImage,
                          settings: TextRecognitionSettings,
                          executable: String? = Bundle.main.executableURL?.path,
                          timeout: TimeInterval = helperTimeout,
                          cancellation: BoundedProcessCancellation? = nil) -> [TextRecognitionLine]? {
        guard let executable else { return nil }
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-ocr-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory,
                                                    withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { return nil }
        defer { try? FileManager.default.removeItem(at: directory) }

        guard writeImage(image, to: directory.appendingPathComponent("image.png")),
              let request = try? JSONEncoder().encode(settings),
              (try? request.write(to: directory.appendingPathComponent("request.json"),
                                  options: .atomic)) != nil
        else { return nil }

        let result = BoundedProcessRunner.run(executable,
                                              [helperArgument, directory.path],
                                              timeout: timeout,
                                              maxOutputBytes: maxHelperOutputBytes,
                                              cancellation: cancellation)
        guard !result.timedOut, result.status == EXIT_SUCCESS,
              let response = parseResponse(result.output) else { return nil }
        return response.lines
    }

    /// The helper's stdout and stderr share one pipe, and Vision logs on
    /// stderr, so the answer is the last line that decodes.
    static func parseResponse(_ output: Data) -> TextRecognitionResponse? {
        let lines = output.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true)
        for line in lines.reversed() {
            if let response = try? JSONDecoder().decode(TextRecognitionResponse.self, from: Data(line)) {
                return response
            }
        }
        return nil
    }

    private static func writeImage(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
        else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }

    // MARK: Helper entry point

    /// The hidden mode: `--recognize-text <directory>` reads `request.json`
    /// and `image.png` from the directory, reads the text in this fresh
    /// process, prints one JSON line and exits. It never retries, so a
    /// failing model cannot start helpers of its own.
    static func runIfRequestedAndExit() {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: helperArgument) else { return }
        // A parent that was force quit cannot end a stuck helper.
        alarm(UInt32(helperTimeout) + 10)
        guard flag + 1 < arguments.count else { exit(2) }
        let directory = URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        guard let data = try? Data(contentsOf: directory.appendingPathComponent("request.json")),
              let settings = try? JSONDecoder().decode(TextRecognitionSettings.self, from: data),
              let source = CGImageSourceCreateWithURL(directory.appendingPathComponent("image.png") as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { exit(2) }

        var response = TextRecognitionResponse()
        do {
            response.lines = try read(image, settings: settings)
        } catch {
            let nsError = error as NSError
            response.errorDomain = nsError.domain
            response.errorCode = nsError.code
        }
        if let encoded = try? JSONEncoder().encode(response) {
            FileHandle.standardOutput.write(encoded + Data([UInt8(ascii: "\n")]))
        }
        exit(response.lines == nil ? 1 : EXIT_SUCCESS)
    }
}
