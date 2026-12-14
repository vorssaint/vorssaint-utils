// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production OCR entry points and completion with controlled queues.
/// Vision, feature preferences and the clipboard are local fakes; no user data
/// or system pasteboard is touched.
enum ScreenTextCompletionTests {
    typealias CGImage = Int
    enum BarcodeDetector {
        struct Reading: Equatable {
            let payload: String
            let url: URL?
        }
        static var readings: [Int: Reading] = [:]
        static var reads: [Int] = []
        static func read(_ image: Int) -> Reading? {
            reads.append(image)
            return readings[image]
        }
    }
    enum ScreenshotSelectionController {
        struct Capture { let image: CGImage }
    }

    final class Queue {
        var pending: [() -> Void] = []
        func async(execute work: @escaping () -> Void) { pending.append(work) }
        func drain() {
            let work = pending
            pending = []
            work.forEach { $0() }
        }
    }
    enum DispatchQueue {
        enum QoS { case userInitiated }
        static var main = Queue()
        static var background = Queue()
        static func global(qos: QoS) -> Queue { background }
    }
    enum AppFeature {
        case screenOCR
        static var available = true
        var isAvailable: Bool { Self.available }
    }
    struct UserDefaults {
        static let standard = Self()
        static var values: [String: Bool] = [:]
        func bool(forKey key: String) -> Bool { Self.values[key] ?? false }
        func set(_ value: Bool, forKey key: String) { Self.values[key] = value }
    }
    struct L10n {
        static let shared = Self()
        struct Strings {
            let ocrCopied = "copied"
            let ocrNoText = "empty"
            let copiedToClipboard = "copied"
            let qrScanNone = "none"
        }
        let language = AppLanguage.enUS
        let s = Strings()
    }
    enum MediaSupport {
        static func recognitionLanguages(for language: String) -> [String] { [language] }
    }
    final class NSPasteboard {
        static let general = NSPasteboard()
        var changeCount = 0
        var value = "original"
        enum PasteboardType { case string }
        var acceptsWrite = true
        func write(_ value: String) { self.value = value; changeCount += 1 }
        func clearContents() { write("") }
        func declareVorssaintSource() {}
        func setString(_ value: String, forType: PasteboardType) -> Bool {
            guard acceptsWrite else { return false }
            write(value)
            return true
        }
    }
    enum QuickToolHUD {
        static var messages: [String] = []
        static var details: [String] = []
        static var openURLs: [URL?] = []
        static func show(icon: String, message: String) { messages.append(message) }
        struct CopiedAction {
            let title: String
            let perform: () -> Void
        }
        /// The button each card offered beside Open, if any.
        static var actions: [CopiedAction?] = []
        static func showCopied(title: String, detail: String, openURL: URL? = nil, action: CopiedAction? = nil) {
            messages.append(title)
            details.append(detail)
            openURLs.append(openURL)
            actions.append(action)
        }
    }
    class ResultPanelState {
        var reading: BarcodeDetector.Reading?
        func show(reading: BarcodeDetector.Reading) { self.reading = reading }
        func close() { reading = nil }
    }
    class EditorState {
        struct Model { var selectedText = "" }
        var model = Model()
    }
    class ClipboardPreviewState {
        var recognizingEntryID: UUID?
        let l10n = L10n.shared
    }
    class State {
        var recognitionGeneration = 0
        static var outcomes: [Int: ScreenTextService.Outcome] = [:]
        static var requests: [(image: Int, qr: Bool, joinLines: Bool, languages: [String])] = []
        /// Stands in for the area bound: maps an oversized capture to the
        /// smaller image Vision should read, and records every image bounded.
        static var scaledImages: [Int: Int] = [:]
        static var boundedImages: [Int] = []
        static func recognitionImage(_ image: Int) -> Int {
            boundedImages.append(image)
            return scaledImages[image] ?? image
        }
        static func outcome(for image: Int, detectQRCodes: Bool, removeLineBreaks: Bool,
                            fallbackLanguages: [String]) -> ScreenTextService.Outcome {
            requests.append((image, detectQRCodes, removeLineBreaks, fallbackLanguages))
            if detectQRCodes, let reading = BarcodeDetector.read(image) {
                return .qr(reading)
            }
            return outcomes[image] ?? .text("capture \(image)")
        }
    }

    static func reset() {
        DispatchQueue.main = Queue()
        DispatchQueue.background = Queue()
        AppFeature.available = true
        UserDefaults.values = [DefaultsKey.screenOCRDetectQRCodes: true,
                               DefaultsKey.screenOCRShowCopyConfirmation: true,
                               DefaultsKey.screenOCRRemoveLineBreaks: true]
        NSPasteboard.general.value = "original"
        NSPasteboard.general.changeCount = 0
        QuickToolHUD.messages = []
        QuickToolHUD.details = []
        QuickToolHUD.openURLs = []
        QuickToolHUD.actions = []
        QRResultController.shared.close()
        BarcodeDetector.readings = [:]
        BarcodeDetector.reads = []
        NSPasteboard.general.acceptsWrite = true
        State.outcomes = [:]
        State.requests = []
        State.scaledImages = [:]
        State.boundedImages = []
    }

    static func finish() {
        DispatchQueue.background.drain()
        DispatchQueue.main.drain()
    }

    static func run(_ suite: TestSuite) {
        defer { reset() }
        lineBreakChoice(suite)
        reset()
        let normal = ScreenTextService()
        normal.copyText(from: 42)
        suite.expect(NSPasteboard.general.value == "original" && State.requests.isEmpty,
                     "preview OCR does not block or copy before background recognition")
        finish()
        suite.expect(NSPasteboard.general.value == "capture 42"
                     && QuickToolHUD.messages == ["copied"]
                     && QuickToolHUD.details == ["capture 42"],
                     "an unchanged clipboard receives the recognized text and the card shows that text")
        suite.expect(State.requests.count == 1 && State.requests[0].image == 42
                     && !State.requests[0].qr && State.requests[0].joinLines
                     && State.requests[0].languages == ["en-US"],
                     "preview OCR uses the captured image and language/line preferences, bypassing QR")

        reset()
        State.scaledImages[60] = 24
        let oversized = ScreenTextService()
        oversized.copyText(from: 60)
        suite.expect(State.boundedImages.isEmpty,
                     "an oversized capture is not scaled on the main thread")
        finish()
        suite.expect(State.boundedImages == [60] && State.requests.map { $0.image } == [24]
                     && NSPasteboard.general.value == "capture 24",
                     "an oversized capture is scaled to the recognition bound before Vision reads it")

        for duringRecognition in [true, false] {
            reset()
            let service = ScreenTextService()
            service.copyText(from: 1)
            if !duringRecognition { DispatchQueue.background.drain() }
            NSPasteboard.general.write("newer user copy")
            finish()
            suite.expect(NSPasteboard.general.value == "newer user copy" && QuickToolHUD.messages.isEmpty,
                         "OCR preserves a newer copy made before or after recognition finishes")
        }

        reset()
        AppFeature.available = false
        let disabled = ScreenTextService()
        disabled.copyText(from: 1)
        disabled.receiveUnifiedCapture(.init(image: 2))
        suite.expect(DispatchQueue.background.pending.isEmpty,
                     "disabled OCR cannot start from the preview or unified capture")

        for resync in [false, true] {
            reset()
            let service = ScreenTextService()
            service.copyText(from: 1)
            DispatchQueue.background.drain()
            AppFeature.available = false
            if resync {
                service.syncWithPreferences()
                AppFeature.available = true
            }
            finish()
            suite.expect(NSPasteboard.general.value == "original" && QuickToolHUD.messages.isEmpty,
                         "turning OCR off suppresses pending results, including after reinstall")
        }

        reset()
        let suspended = ScreenTextService()
        suspended.copyText(from: 1)
        suspended.suspend()
        finish()
        suite.expect(NSPasteboard.general.value == "original" && QuickToolHUD.messages.isEmpty,
                     "suspending OCR suppresses a pending preview result")

        for newestFirst in [false, true] {
            reset()
            let latest = ScreenTextService()
            latest.copyText(from: 1)
            latest.copyText(from: 2)
            if newestFirst { DispatchQueue.background.pending.reverse() }
            finish()
            suite.expect(NSPasteboard.general.value == "capture 2" && QuickToolHUD.messages == ["copied"],
                         "only the latest OCR request copies, with newestFirst=\(newestFirst)")
        }

        for detectQR in [false, true] {
            for joinLines in [false, true] {
                for preview in [false, true] {
                    reset()
                    UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = detectQR
                    UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] = joinLines
                    let service = ScreenTextService()
                    if preview { service.copyText(from: 7) }
                    else { service.receiveUnifiedCapture(.init(image: 7)) }
                    finish()
                    suite.expect(State.requests.count == 1
                                 && State.requests[0].qr == (preview ? false : detectQR)
                                 && State.requests[0].joinLines == joinLines,
                                 "OCR respects QR=\(detectQR), joinLines=\(joinLines), preview=\(preview)")
                    suite.expect(NSPasteboard.general.value == "capture 7" && QuickToolHUD.details == ["capture 7"],
                                 "both entry points copy and confirm text with each recognition preference")
                }
            }
        }

        reset()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        State.outcomes[1] = .empty
        let empty = ScreenTextService()
        empty.copyText(from: 1)
        finish()
        suite.expect(NSPasteboard.general.value == "original" && QuickToolHUD.messages == ["empty"],
                     "no text leaves the clipboard intact and reports the empty result")

        reset()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        let silent = ScreenTextService()
        silent.receiveDedicatedTextCapture(.init(image: 3))
        finish()
        suite.expect(NSPasteboard.general.value == "capture 3" && QuickToolHUD.messages.isEmpty,
                     "disabling confirmation still copies screen text without showing a card")
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = true
        silent.receiveDedicatedTextCapture(.init(image: 4))
        finish()
        suite.expect(QuickToolHUD.details == ["capture 4"],
                     "turning confirmation back on takes effect on the next copy")

        for preview in [false, true] {
            reset()
            if preview { silent.copyText(from: 6) }
            else { silent.receiveUnifiedCapture(.init(image: 6)) }
            DispatchQueue.background.drain()
            UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
            DispatchQueue.main.drain()
            suite.expect(NSPasteboard.general.value == "capture 6" && QuickToolHUD.messages.isEmpty,
                         "the confirmation follows the setting at copy time, preview=\(preview)")
        }

        reset()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        let plainCode = BarcodeDetector.Reading(payload: "plain QR", url: nil)
        BarcodeDetector.readings[5] = plainCode
        silent.receiveQRCapture(.init(image: 5))
        finish()
        suite.expect(NSPasteboard.general.value == plainCode.payload && QuickToolHUD.details == [plainCode.payload]
                     && QuickToolHUD.openURLs == [nil],
                     "QR codes without a link still show a card when text confirmations are off")
        silent.receiveDedicatedTextCapture(.init(image: 6))
        finish()
        suite.expect(NSPasteboard.general.value == "capture 6" && QuickToolHUD.details == [plainCode.payload],
                     "a silent text copy does not replace an earlier QR confirmation")

        reset()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        BarcodeDetector.readings[5] = plainCode
        silent.receiveUnifiedCapture(.init(image: 5))
        finish()
        suite.expect(QRResultController.shared.reading == plainCode && NSPasteboard.general.changeCount == 0,
                     "a plain QR result in combined mode waits for an explicit copy")
        QRResultController.shared.copy(plainCode)
        suite.expect(QRResultController.shared.reading == nil && NSPasteboard.general.value == plainCode.payload
                     && QuickToolHUD.details == [plainCode.payload] && QuickToolHUD.openURLs == [nil],
                     "the result panel confirms a plain QR copy independently of the text setting")

        let paragraph = "selected paragraph"
        let code = BarcodeDetector.Reading(payload: "https://qr.example/payload",
                                           url: URL(string: "https://qr.example/payload"))
        func mixedImage() {
            State.outcomes[9] = .text(paragraph)
            BarcodeDetector.readings[9] = code
        }

        reset()
        mixedImage()
        NSPasteboard.general.acceptsWrite = true
        UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = true
        let copiedText = ScreenTextService()
        copiedText.receiveDedicatedTextCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.count == 1 && State.requests[0].qr == false
                     && BarcodeDetector.reads.isEmpty
                     && NSPasteboard.general.value == paragraph
                     && QuickToolHUD.messages == ["copied"]
                     && QuickToolHUD.details == [paragraph]
                     && QuickToolHUD.openURLs == [nil],
                     "a successful OCR clipboard write displays the copied paragraph")

        reset()
        mixedImage()
        NSPasteboard.general.acceptsWrite = false
        UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = true
        let rejectedText = ScreenTextService()
        rejectedText.receiveDedicatedTextCapture(.init(image: 9))
        finish()
        suite.expect(QuickToolHUD.messages.isEmpty && QuickToolHUD.details.isEmpty,
                     "a failed OCR clipboard write does not display success")

        reset()
        mixedImage()
        NSPasteboard.general.acceptsWrite = true
        let copiedCode = ScreenTextService()
        copiedCode.receiveQRCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.isEmpty && BarcodeDetector.reads == [9]
                     && NSPasteboard.general.value == code.payload
                     && QuickToolHUD.messages == ["copied"]
                     && QuickToolHUD.details == [code.payload]
                     && QuickToolHUD.openURLs == [code.url],
                     "a successful QR clipboard write displays the code and keeps its link")

        reset()
        mixedImage()
        NSPasteboard.general.acceptsWrite = false
        let rejectedCode = ScreenTextService()
        rejectedCode.receiveQRCapture(.init(image: 9))
        finish()
        suite.expect(QuickToolHUD.messages.isEmpty
                     && QuickToolHUD.details.isEmpty && QuickToolHUD.openURLs.isEmpty,
                     "a failed QR clipboard write does not display success")

        reset()
        mixedImage()
        UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = true
        let dedicatedText = ScreenTextService()
        dedicatedText.receiveDedicatedTextCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.count == 1 && !State.requests[0].qr
                     && NSPasteboard.general.value == paragraph
                     && QuickToolHUD.details == [paragraph],
                     "the dedicated OCR shortcut ignores the combined QR-detection preference")

        reset()
        mixedImage()
        UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = true
        let textOnly = ScreenTextService()
        textOnly.receiveQRCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.isEmpty && NSPasteboard.general.value == code.payload
                     && QuickToolHUD.details == [code.payload]
                     && !QuickToolHUD.details.contains(paragraph),
                     "the dedicated QR shortcut returns the code and not the paragraph")

        reset()
        State.outcomes[9] = .text(paragraph)
        let textWithoutCode = ScreenTextService()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        textWithoutCode.receiveQRCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.isEmpty && BarcodeDetector.reads == [9]
                     && NSPasteboard.general.value == "original"
                     && QuickToolHUD.messages == ["none"],
                     "the dedicated QR shortcut does not fall through to OCR text")

        reset()
        mixedImage()
        UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = true
        let combined = ScreenTextService()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        combined.receiveUnifiedCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.count == 1 && State.requests[0].qr
                     && NSPasteboard.general.value == "original" && NSPasteboard.general.changeCount == 0
                     && QRResultController.shared.reading == code && QuickToolHUD.messages.isEmpty,
                     "combined capture offers to copy or open the code without changing the clipboard")

        NSPasteboard.general.acceptsWrite = false
        QRResultController.shared.copy(code)
        suite.expect(QRResultController.shared.reading == code && QuickToolHUD.messages.isEmpty,
                     "a failed copy leaves the QR result open to retry")
        NSPasteboard.general.acceptsWrite = true
        QRResultController.shared.copy(code)
        suite.expect(QRResultController.shared.reading == nil && NSPasteboard.general.value == code.payload
                     && QuickToolHUD.details == [code.payload] && QuickToolHUD.openURLs == [code.url],
                     "copying the QR result closes it and confirms the copied code and link")

        reset()
        mixedImage()
        UserDefaults.values[DefaultsKey.screenOCRDetectQRCodes] = false
        let combinedOff = ScreenTextService()
        combinedOff.receiveUnifiedCapture(.init(image: 9))
        finish()
        suite.expect(State.requests.count == 1 && !State.requests[0].qr
                     && NSPasteboard.general.value == paragraph
                     && QuickToolHUD.details == [paragraph],
                     "combined capture still returns the paragraph when Read QR codes is off")

        for (acceptsWrite, showsConfirmation) in [(false, true), (true, true), (true, false), (false, false)] {
            reset()
            UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = showsConfirmation
            NSPasteboard.general.acceptsWrite = acceptsWrite
            let editor = Editor()
            editor.model.selectedText = paragraph
            editor.copySelectedText()
            suite.expect(QuickToolHUD.details == (acceptsWrite && showsConfirmation ? [paragraph] : [])
                         && (NSPasteboard.general.value == paragraph) == acceptsWrite,
                         "the editor confirms selected text only after copying it")

            reset()
            UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = showsConfirmation
            NSPasteboard.general.acceptsWrite = acceptsWrite
            let preview = ClipboardPreview()
            let entryID = UUID()
            preview.recognizingEntryID = entryID
            preview.finishCopyText(.text(paragraph), entryID: entryID, pasteboardChangeCount: 0)
            suite.expect(QuickToolHUD.details == (acceptsWrite && showsConfirmation ? [paragraph] : [])
                         && (NSPasteboard.general.value == paragraph) == acceptsWrite
                         && preview.recognizingEntryID == nil,
                         "clipboard history confirms recognized text only after copying it")
        }

        reset()
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        let history = ClipboardPreview()
        let entry = UUID()
        history.recognizingEntryID = entry
        history.finishCopyText(.text(paragraph), entryID: UUID(), pasteboardChangeCount: 0)
        suite.expect(history.recognizingEntryID == entry && NSPasteboard.general.changeCount == 0
                     && QuickToolHUD.messages.isEmpty, "an obsolete result cannot finish another history request")
        history.finishCopyText(.empty, entryID: entry, pasteboardChangeCount: 0)
        suite.expect(history.recognizingEntryID == nil && NSPasteboard.general.changeCount == 0
                     && QuickToolHUD.messages == ["empty"], "empty history OCR still reports no text")

        history.recognizingEntryID = entry
        silent.receiveDedicatedTextCapture(.init(image: 8))
        NSPasteboard.general.write("newer copy")
        history.finishCopyText(.text(paragraph), entryID: entry, pasteboardChangeCount: 0)
        finish()
        suite.expect(history.recognizingEntryID == nil && NSPasteboard.general.value == "newer copy"
                     && QuickToolHUD.messages == ["empty"],
                     "late history and screen results preserve a newer copy and existing feedback")
    }

    /// The copy card offers the other line-break choice when the recognized
    /// text has more than one line, and the choice keeps to what the first
    /// copy checks.
    static func lineBreakChoice(_ suite: TestSuite) {
        let lines = [QuickToolsSupport.RecognizedLine(text: "First line", x: 0, y: 0.9),
                     QuickToolsSupport.RecognizedLine(text: "second line", x: 0, y: 0.5)]
        let kept = QuickToolsSupport.recognizedTextVariants(lines, removingLineBreaks: false)
        let removed = QuickToolsSupport.recognizedTextVariants(lines, removingLineBreaks: true)
        suite.expect(kept.text == "First line\nsecond line" && kept.toggled == "First line second line"
                     && removed.text == "First line second line" && removed.toggled == "First line\nsecond line",
                     "the copied text and its other line-break choice swap places")
        let single = QuickToolsSupport.recognizedTextVariants([lines[0]], removingLineBreaks: false)
        suite.expect(single.text == "First line" && single.toggled == nil,
                     "one line has no line breaks to offer")

        let english = FeatureStrings.screenText(.enUS)
        for removeBreaks in [false, true] {
            reset()
            UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] = removeBreaks
            State.outcomes[3] = .text("copied text", toggled: "other text")
            let service = ScreenTextService()
            service.copyText(from: 3)
            finish()
            suite.expect(NSPasteboard.general.value == "copied text"
                         && QuickToolHUD.messages == [removeBreaks ? english.ocrCopiedWithoutBreaks : "copied"]
                         && QuickToolHUD.details == ["copied text"]
                         && QuickToolHUD.actions.first??.title
                             == (removeBreaks ? english.ocrKeepBreaks : english.ocrRemoveBreaks),
                         "text with another line-break choice is copied and the card offers that choice, "
                         + "removeBreaks=\(removeBreaks)")
            QuickToolHUD.actions.first??.perform()
            suite.expect(NSPasteboard.general.value == "other text"
                         && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == !removeBreaks
                         && QuickToolHUD.details == ["copied text", "other text"]
                         && QuickToolHUD.actions.count == 2,
                         "the other choice copies its text, keeps the choice and offers the first back, "
                         + "removeBreaks=\(removeBreaks)")
            QuickToolHUD.actions[1]?.perform()
            suite.expect(NSPasteboard.general.value == "copied text"
                         && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == removeBreaks,
                         "choosing again goes back to the first text, removeBreaks=\(removeBreaks)")
        }

        reset()
        State.outcomes[3] = .text("copied text", toggled: "other text")
        UserDefaults.values[DefaultsKey.screenOCRShowCopyConfirmation] = false
        let unconfirmed = ScreenTextService()
        unconfirmed.copyText(from: 3)
        finish()
        suite.expect(NSPasteboard.general.value == "copied text" && QuickToolHUD.messages.isEmpty,
                     "with the confirmation off the text is copied and nothing is offered")

        reset()
        State.outcomes[3] = .text("copied text")
        let oneChoice = ScreenTextService()
        oneChoice.copyText(from: 3)
        finish()
        suite.expect(QuickToolHUD.details == ["copied text"]
                     && QuickToolHUD.actions.count == 1 && QuickToolHUD.actions[0] == nil,
                     "text with one line choice shows the card with no extra button")

        // The card outlives the capture it belongs to by a few seconds. Its
        // button checks what the first copy checked, so a newer capture, OCR
        // being turned off and a copy made since each leave the clipboard and
        // the saved choice alone.
        for interruption in ["newer capture", "turned off", "turned off and on", "suspended", "user copy"] {
            reset()
            State.outcomes[3] = .text("copied text", toggled: "other text")
            State.outcomes[4] = .empty
            let service = ScreenTextService()
            service.copyText(from: 3)
            finish()
            switch interruption {
            case "newer capture":
                service.copyText(from: 4)
            case "turned off":
                AppFeature.available = false
            case "turned off and on":
                AppFeature.available = false
                service.syncWithPreferences()
                AppFeature.available = true
            case "suspended":
                service.suspend()
            default:
                NSPasteboard.general.write("newer user copy")
            }
            let clipboard = NSPasteboard.general.value
            QuickToolHUD.actions.first??.perform()
            suite.expect(QuickToolHUD.actions.count == 1 && NSPasteboard.general.value == clipboard
                         && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == true,
                         "an old line-break button does nothing after \(interruption)")
        }

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.screenText(language)
            let values = Mirror(reflecting: strings).children.compactMap { $0.value as? String }
            suite.expect(values.count == 3 && values.allSatisfy { !$0.isEmpty }
                         && values.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("\u{2013}") && !$0.contains("'") },
                         "the line-break choice is translated without long dashes or straight apostrophes "
                         + "(\(language.rawValue))")
        }
    }
}
