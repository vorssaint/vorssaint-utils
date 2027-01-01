// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Issue #3844: the accurate model can fail to load in a process and then
/// fails on every request until the app restarts. These cover how that
/// failure is recognized, when a fresh process is tried, what the helper
/// exchanges and what each caller does when recovery fails too.
enum TextRecognitionRecoveryTests {
    private struct Plain: Error {}

    static func run(_ suite: TestSuite) {
        let readerDomain = "TextRecognition.CRImageReaderError"
        let accurate = TextRecognitionSettings(accurate: true, languageCorrection: true,
                                               automaticallyDetectsLanguage: true,
                                               languages: ["tr-TR", "en-US"])
        var fast = accurate
        fast.accurate = false

        // MARK: Classification
        let reader = NSError(domain: readerDomain, code: 1,
                             userInfo: [NSLocalizedDescriptionKey: "İşlem tamamlanamadı."])
        suite.expect(TextRecognitionRecovery.isReaderFailure(reader),
                     "the reader failure is recognized by domain and code, not by its text")
        suite.expect(TextRecognitionRecovery.isReaderFailure(
            NSError(domain: "CRImageReaderError", code: 1)),
                     "the domain without the module prefix still matches")
        suite.expect(TextRecognitionRecovery.isReaderFailure(
            NSError(domain: "VNErrorDomain", code: 9,
                    userInfo: [NSUnderlyingErrorKey: reader])),
                     "a reader failure wrapped by Vision still matches")
        suite.expect(TextRecognitionRecovery.isReaderFailure(
            NSError(domain: readerDomain, code: 1,
                    userInfo: [NSLocalizedDescriptionKey: "The operation couldn't be completed."])),
                     "another language's message changes nothing")
        for other: NSError in [NSError(domain: readerDomain, code: 2),
                               NSError(domain: "TextRecognition.OtherError", code: 1),
                               NSError(domain: "NotCRImageReaderError", code: 1),
                               NSError(domain: "VNErrorDomain", code: 1),
                               NSError(domain: NSCocoaErrorDomain, code: 1,
                                       userInfo: [NSLocalizedDescriptionKey:
                                                  "TextRecognition.CRImageReaderError error 1"])] {
            suite.expect(!TextRecognitionRecovery.isReaderFailure(other),
                         "an unrelated error is not taken for the reader failure: \(other.domain) \(other.code)")
        }
        suite.expect(!TextRecognitionRecovery.isReaderFailure(Plain()),
                     "a plain Swift error is not the reader failure")
        suite.expect(TextRecognitionRecovery.shouldRecoverOutOfProcess(reader, settings: accurate)
                     && !TextRecognitionRecovery.shouldRecoverOutOfProcess(reader, settings: fast)
                     && !TextRecognitionRecovery.shouldRecoverOutOfProcess(Plain(), settings: accurate),
                     "only the accurate model's reader failure is retried out of process")

        // MARK: Decisions
        let sample = [TextRecognitionLine(text: "Çalışma", x: 0.1, y: 0.9)]
        var helperRuns = 0
        func resolve(_ settings: TextRecognitionSettings, inProcess: Result<[TextRecognitionLine], Error>,
                     helper: [TextRecognitionLine]?) -> Result<[TextRecognitionLine], Error> {
            helperRuns = 0
            return Result {
                try TextRecognitionRecovery.resolve(settings: settings,
                                                    inProcess: { try inProcess.get() },
                                                    outOfProcess: { helperRuns += 1; return helper })
            }
        }
        var outcome = resolve(accurate, inProcess: .success(sample), helper: nil)
        suite.expect((try? outcome.get()) == sample && helperRuns == 0,
                     "a read that works never starts a helper")
        outcome = resolve(accurate, inProcess: .success([]), helper: sample)
        suite.expect((try? outcome.get()) == [] && helperRuns == 0,
                     "an image without text is not a failure and starts no helper")
        outcome = resolve(accurate, inProcess: .failure(reader), helper: sample)
        suite.expect((try? outcome.get()) == sample && helperRuns == 1,
                     "the reader failure is retried once and the helper's text is used")
        outcome = resolve(accurate, inProcess: .failure(reader), helper: [])
        suite.expect((try? outcome.get()) == [] && helperRuns == 1,
                     "a helper that reads no text is an answer, not a failure")
        outcome = resolve(accurate, inProcess: .failure(reader), helper: nil)
        suite.expect({ if case .failure(let error) = outcome { return error as? TextRecognitionFailure == .restartNeeded }
                       return false }() && helperRuns == 1,
                     "a failed helper ends in the restart request, after one attempt")
        outcome = resolve(accurate, inProcess: .failure(Plain()), helper: sample)
        suite.expect({ if case .failure(let error) = outcome { return error is Plain }
                       return false }() && helperRuns == 0,
                     "another error is passed on unchanged and starts no helper")
        outcome = resolve(fast, inProcess: .failure(reader), helper: sample)
        suite.expect({ if case .failure(let error) = outcome { return TextRecognitionRecovery.isReaderFailure(error) }
                       return false }() && helperRuns == 0,
                     "the fast model does not use the helper")

        typealias Recovery = TextRecognitionRecovery
        suite.expect(Recovery.screenTextResolution(.lines(nonEmpty: true), fastHasText: true) == .accurateText
                     && Recovery.screenTextResolution(.lines(nonEmpty: true), fastHasText: false) == .accurateText,
                     "Screen Text keeps the accurate text")
        suite.expect(Recovery.screenTextResolution(.lines(nonEmpty: false), fastHasText: true) == .fastText(noted: false)
                     && Recovery.screenTextResolution(.lines(nonEmpty: false), fastHasText: false) == .empty,
                     "an accurate read without text keeps its quiet second chance")
        suite.expect(Recovery.screenTextResolution(.restartNeeded, fastHasText: true) == .fastText(noted: true),
                     "fast text after a failed recovery is flagged for a visible note")
        suite.expect(Recovery.screenTextResolution(.restartNeeded, fastHasText: false) == .restartFailure,
                     "a failed recovery with no fast text asks for a restart, not 'no text'")

        // MARK: Request and response encoding
        suite.expect((try? JSONDecoder().decode(TextRecognitionSettings.self,
                                                from: JSONEncoder().encode(accurate))) == accurate,
                     "the settings reach the helper unchanged, languages and levels included")
        let answer = TextRecognitionResponse(lines: sample)
        let encoded = (try? JSONEncoder().encode(answer)) ?? Data()
        suite.expect((try? JSONDecoder().decode(TextRecognitionResponse.self, from: encoded)) == answer,
                     "recognized lines survive the helper's JSON, Turkish letters included")
        let noisy = Data("E5RT Error: code 13\n".utf8) + encoded + Data("\ntrailing log\n".utf8)
        suite.expect(Recovery.parseResponse(noisy) == answer,
                     "log lines around the answer do not hide it")
        suite.expect(Recovery.parseResponse(Data("not json\n".utf8)) == nil
                     && Recovery.parseResponse(Data()) == nil,
                     "output without an answer is no answer")
        suite.expect(Recovery.isReaderFailure(domain: readerDomain, code: 1)
                     && !Recovery.isReaderFailure(domain: readerDomain, code: 3),
                     "the helper's reported error can be classified the same way")

        // MARK: Helper plumbing, with a stand-in executable
        guard let image = sampleImage() else {
            suite.expect(false, "a test image could be drawn")
            return
        }
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("vorssaint-ocr-tests-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let report = root.appendingPathComponent("report.txt")
        func script(_ name: String, _ body: String) -> String {
            let url = root.appendingPathComponent(name)
            try? ("#!/bin/sh\n" + body).write(to: url, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url.path
        }
        let json = String(data: encoded, encoding: .utf8) ?? ""
        let working = script("ok.sh", """
            echo "$1" > '\(report.path)'
            stat -f %Lp "$2" >> '\(report.path)'
            ls "$2" >> '\(report.path)'
            cat "$2/request.json" >> '\(report.path)'
            echo "log noise" >&2
            echo '\(json)'
            """)
        let lines = Recovery.runHelper(image: image, settings: accurate, executable: working, timeout: 10)
        suite.expect(lines == sample, "the helper's lines come back from a successful run")
        let seen = (try? String(contentsOf: report, encoding: .utf8)) ?? ""
        suite.expect(seen.hasPrefix("--recognize-text\n700\nimage.png\nrequest.json\n"),
                     "the helper gets the hidden argument and a private directory with the image and request")
        suite.expect(seen.contains("\"tr-TR\"") && seen.contains("\"accurate\":true"),
                     "the request file carries the recognition settings")
        let directoryName = seen.split(separator: "\n").first.map(String.init) ?? ""
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path))?
            .filter { $0.hasPrefix("vorssaint-ocr-") && !$0.hasPrefix("vorssaint-ocr-tests-") } ?? []
        suite.expect(!directoryName.isEmpty && leftovers.isEmpty,
                     "the temporary directory is deleted after a run")

        let failing = script("fail.sh", "echo '{\"errorDomain\":\"\(readerDomain)\",\"errorCode\":1}'\nexit 1\n")
        suite.expect(Recovery.runHelper(image: image, settings: accurate, executable: failing, timeout: 10) == nil,
                     "a helper that reports an error gives no lines")
        let silent = script("silent.sh", "exit 0\n")
        suite.expect(Recovery.runHelper(image: image, settings: accurate, executable: silent, timeout: 10) == nil,
                     "a helper that exits without an answer gives no lines")
        let slow = script("slow.sh", "sleep 30\n")
        let started = Date()
        let timedOut = Recovery.runHelper(image: image, settings: accurate, executable: slow, timeout: 0.5)
        suite.expect(timedOut == nil && Date().timeIntervalSince(started) < 10,
                     "a helper that hangs is stopped at the timeout")
        suite.expect(Recovery.runHelper(image: image, settings: accurate,
                                        executable: root.appendingPathComponent("missing").path,
                                        timeout: 1) == nil
                     && Recovery.runHelper(image: image, settings: accurate, executable: nil) == nil,
                     "a missing executable gives no lines")
        let afterAll = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path))?
            .filter { $0.hasPrefix("vorssaint-ocr-") && !$0.hasPrefix("vorssaint-ocr-tests-") } ?? []
        suite.expect(afterAll.isEmpty, "no run leaves its directory behind, failed or not")

        let cancellation = BoundedProcessCancellation()
        cancellation.cancel()
        suite.expect(Recovery.runHelper(image: image, settings: accurate, executable: working, timeout: 10,
                                        cancellation: cancellation) == nil,
                     "a cancelled operation does not start a helper")
    }

    private static func sampleImage() -> CGImage? {
        guard let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return context.makeImage()
    }
}
