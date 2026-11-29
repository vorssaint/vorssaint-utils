// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import SwiftUI

/// Runs the production OCR entry points and completion with controlled queues.
/// Vision, feature preferences and the clipboard are local fakes; no user data
/// or system pasteboard is touched.
enum ScreenTextCompletionTests {
    typealias CGImage = Int
    enum BarcodeDetector { typealias Reading = String }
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
        struct Language { let rawValue = "en-US" }
        struct Strings {
            let ocrCopied = "copied"
            let ocrNoText = "empty"
            let ocrCopiedWithoutBreaks = "copied without breaks"
            let ocrSettingUpdated = "setting updated"
            let ocrCutBreaks = "Cut Breaks"
            let ocrAddBreaks = "Add Breaks"
        }
        let language = Language()
        let s = Strings()
    }
    enum MediaSupport {
        static func recognitionLanguages(for language: String) -> [String] { [language] }
    }
    final class NSPasteboard {
        static let general = NSPasteboard()
        var changeCount = 0
        var value = "original"
        func write(_ value: String) { self.value = value; changeCount += 1 }
    }
    enum QuickToolHUD {
        struct ToggleFace: Equatable {
            let message: String
            let actionTitle: String
        }
        final class TogglePresentation {
            let icon: String
            let faces: [ToggleFace]
            var isOn: Bool
            var face: ToggleFace
            let onChange: (Bool) -> ToggleFace?
            let onEnd: () -> Void
            var ended = false

            init(icon: String,
                 initial: ToggleFace,
                 isOn: Bool,
                 faces: [ToggleFace],
                 onChange: @escaping (Bool) -> ToggleFace?,
                 onEnd: @escaping () -> Void) {
                self.icon = icon
                self.face = initial
                self.isOn = isOn
                self.faces = faces
                self.onChange = onChange
                self.onEnd = onEnd
            }

            @discardableResult
            func click() -> ToggleFace? {
                let nextIsOn = !isOn
                guard let nextFace = onChange(nextIsOn) else { return nil }
                isOn = nextIsOn
                face = nextFace
                return nextFace
            }

            func end() {
                guard !ended else { return }
                ended = true
                onEnd()
            }
        }

        static var messages: [String] = []
        static var activeToggle: TogglePresentation?
        static var toggleHistory: [TogglePresentation] = []
        static var dismissToggleCalls = 0

        static func show(icon: String, message: String) {
            endActiveToggle()
            messages.append(message)
        }

        static func showToggle(icon: String,
                               initial: ToggleFace,
                               isOn: Bool,
                               faces: [ToggleFace],
                               onChange: @escaping (Bool) -> ToggleFace?,
                               onEnd: @escaping () -> Void) {
            endActiveToggle()
            let presentation = TogglePresentation(icon: icon,
                                                  initial: initial,
                                                  isOn: isOn,
                                                  faces: faces,
                                                  onChange: onChange,
                                                  onEnd: onEnd)
            activeToggle = presentation
            toggleHistory.append(presentation)
            messages.append(initial.message)
        }

        static func dismissToggle() {
            dismissToggleCalls += 1
            endActiveToggle()
        }

        static func endActiveToggle() {
            let current = activeToggle
            activeToggle = nil
            current?.end()
        }
    }
    final class QRResultController {
        static let shared = QRResultController()
        var readings: [String] = []
        func show(reading: String) { readings.append(reading) }
    }
    class State {
        var recognitionGeneration = 0
        var confirmation: ScreenTextService.Confirmation?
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
            if let preset = outcomes[image] { return preset }
            return .text(QuickToolsSupport.RecognizedCopy(
                lines: [.init(text: "capture \(image)", x: 0.1, y: 0.8)],
                removesLineBreaks: removeLineBreaks))
        }
        @discardableResult
        static func copyToPasteboard(_ value: String) -> Int {
            NSPasteboard.general.write(value)
            return NSPasteboard.general.changeCount
        }
    }

    static func reset() {
        DispatchQueue.main = Queue()
        DispatchQueue.background = Queue()
        AppFeature.available = true
        UserDefaults.values = [DefaultsKey.screenOCRDetectQRCodes: true,
                               DefaultsKey.screenOCRRemoveLineBreaks: true]
        NSPasteboard.general.value = "original"
        NSPasteboard.general.changeCount = 0
        QuickToolHUD.messages = []
        QuickToolHUD.activeToggle = nil
        QuickToolHUD.toggleHistory = []
        QuickToolHUD.dismissToggleCalls = 0
        QRResultController.shared.readings = []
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
        reset()
        let normal = ScreenTextService()
        normal.copyText(from: 42)
        suite.expect(NSPasteboard.general.value == "original" && State.requests.isEmpty,
                     "preview OCR does not block or copy before background recognition")
        finish()
        suite.expect(NSPasteboard.general.value == "capture 42"
                     && QuickToolHUD.messages == ["copied without breaks"],
                     "an unchanged clipboard receives the recognized text and success feedback")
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
            suite.expect(NSPasteboard.general.value == "capture 2"
                         && QuickToolHUD.messages == ["copied without breaks"],
                         "only the latest OCR request copies, with newestFirst=\(newestFirst)")
        }

        for detectQR in [false, true] {
            for joinLines in [false, true] {
                for preview in [false, true] {
                    reset()
                    UserDefaults.values = [DefaultsKey.screenOCRDetectQRCodes: detectQR,
                                           DefaultsKey.screenOCRRemoveLineBreaks: joinLines]
                    let service = ScreenTextService()
                    if preview { service.copyText(from: 7) }
                    else { service.receiveUnifiedCapture(.init(image: 7)) }
                    finish()
                    suite.expect(State.requests.count == 1
                                 && State.requests[0].qr == (preview ? false : detectQR)
                                 && State.requests[0].joinLines == joinLines,
                                 "OCR respects QR=\(detectQR), joinLines=\(joinLines), preview=\(preview)")
                    suite.expect(NSPasteboard.general.value == "capture 7",
                                 "both entry points still copy text with each preference combination")
                }
            }
        }

        reset()
        State.outcomes[1] = .empty
        let empty = ScreenTextService()
        empty.copyText(from: 1)
        finish()
        suite.expect(NSPasteboard.general.value == "original" && QuickToolHUD.messages == ["empty"],
                     "no text leaves the clipboard intact and reports the empty result")

        reset()
        State.outcomes[1] = .qr("https://example.com")
        let unified = ScreenTextService()
        unified.receiveUnifiedCapture(.init(image: 1))
        finish()
        suite.expect(State.requests.first?.qr == true
                     && QRResultController.shared.readings == ["https://example.com"]
                     && NSPasteboard.general.value == "original",
                     "unified OCR still honors QR detection and presents its result without copying")

        // MARK: Toggle confirmation: unchanged clipboard

        let twoLines = [
            QuickToolsSupport.RecognizedLine(text: "first line", x: 0.1, y: 0.8),
            QuickToolsSupport.RecognizedLine(text: "second line", x: 0.1, y: 0.4),
        ]
        reset()
        UserDefaults.values = [DefaultsKey.screenOCRRemoveLineBreaks: false]
        State.outcomes[10] = .text(QuickToolsSupport.RecognizedCopy(lines: twoLines, removesLineBreaks: false))
        let normalToggle = ScreenTextService()
        normalToggle.copyText(from: 10)
        finish()
        let firstHUD = QuickToolHUD.activeToggle
        suite.expect(firstHUD != nil
                     && NSPasteboard.general.value == "first line\nsecond line"
                     && firstHUD?.isOn == false
                     && firstHUD?.face == .init(message: "copied", actionTitle: "Cut Breaks"),
                     "an initial OCR capture with line breaks shows the copied face and Cut Breaks action")
        let afterCut = firstHUD?.click()
        suite.expect(afterCut == .init(message: "copied without breaks", actionTitle: "Add Breaks")
                     && firstHUD?.isOn == true
                     && NSPasteboard.general.value == "first line second line"
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == true,
                     "Cut Breaks on an unchanged clipboard recopies one paragraph, updates the preference and confirms copy")
        let afterAdd = firstHUD?.click()
        suite.expect(afterAdd == .init(message: "copied", actionTitle: "Cut Breaks")
                     && firstHUD?.isOn == false
                     && NSPasteboard.general.value == "first line\nsecond line"
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == false,
                     "Add Breaks on an unchanged clipboard restores line breaks, updates the preference and confirms copy")

        // MARK: Toggle confirmation: external clipboard change

        reset()
        UserDefaults.values = [DefaultsKey.screenOCRRemoveLineBreaks: false]
        State.outcomes[11] = .text(QuickToolsSupport.RecognizedCopy(lines: twoLines, removesLineBreaks: false))
        let externalCopy = ScreenTextService()
        externalCopy.copyText(from: 11)
        finish()
        let externalHUD = QuickToolHUD.activeToggle
        NSPasteboard.general.write("copied elsewhere")
        let countAfterExternal = NSPasteboard.general.changeCount
        let afterExternalCut = externalHUD?.click()
        suite.expect(afterExternalCut == .init(message: "setting updated", actionTitle: "Add Breaks")
                     && externalHUD?.isOn == true
                     && NSPasteboard.general.value == "copied elsewhere"
                     && NSPasteboard.general.changeCount == countAfterExternal
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == true,
                     "Cut Breaks after another copy keeps the newer clipboard, updates the preference and reports setting-only change")
        let afterExternalAdd = externalHUD?.click()
        suite.expect(afterExternalAdd == .init(message: "setting updated", actionTitle: "Cut Breaks")
                     && externalHUD?.isOn == false
                     && NSPasteboard.general.value == "copied elsewhere"
                     && NSPasteboard.general.changeCount == countAfterExternal
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == false,
                     "clicking again after an external copy keeps preserving the clipboard and continues reporting setting-only change")

        // Starting with line breaks already removed behaves symmetrically on external copy.
        reset()
        UserDefaults.values = [DefaultsKey.screenOCRRemoveLineBreaks: true]
        State.outcomes[12] = .text(QuickToolsSupport.RecognizedCopy(lines: twoLines, removesLineBreaks: true))
        let removeDefault = ScreenTextService()
        removeDefault.copyText(from: 12)
        finish()
        let removeDefaultHUD = QuickToolHUD.activeToggle
        suite.expect(removeDefaultHUD?.isOn == true
                     && removeDefaultHUD?.face == .init(message: "copied without breaks", actionTitle: "Add Breaks"),
                     "a capture starting with line-break removal on shows the no-breaks face and Add Breaks action")
        NSPasteboard.general.write("user clipboard")
        let afterDefaultExternalAdd = removeDefaultHUD?.click()
        suite.expect(afterDefaultExternalAdd == .init(message: "setting updated", actionTitle: "Cut Breaks")
                     && removeDefaultHUD?.isOn == false
                     && NSPasteboard.general.value == "user clipboard"
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == false,
                     "Add Breaks after another copy updates the preference without touching the clipboard")

        // MARK: Session expiry, OCR cancellation and replacement

        reset()
        UserDefaults.values = [DefaultsKey.screenOCRRemoveLineBreaks: false]
        State.outcomes[13] = .text(QuickToolsSupport.RecognizedCopy(lines: twoLines, removesLineBreaks: false))
        let expiring = ScreenTextService()
        expiring.copyText(from: 13)
        finish()
        let expiringHUD = QuickToolHUD.activeToggle
        let countBeforeEnd = NSPasteboard.general.changeCount
        QuickToolHUD.endActiveToggle()
        let staleAfterEnd = expiringHUD?.click()
        suite.expect(staleAfterEnd == nil
                     && expiring.confirmation == nil
                     && NSPasteboard.general.value == "first line\nsecond line"
                     && NSPasteboard.general.changeCount == countBeforeEnd
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == false,
                     "ending the confirmation drops the capture and ignores stale button clicks")

        reset()
        UserDefaults.values = [DefaultsKey.screenOCRRemoveLineBreaks: false]
        State.outcomes[14] = .text(QuickToolsSupport.RecognizedCopy(lines: twoLines, removesLineBreaks: false))
        let disabling = ScreenTextService()
        disabling.copyText(from: 14)
        finish()
        let disablingHUD = QuickToolHUD.activeToggle
        let countBeforeDisable = NSPasteboard.general.changeCount
        AppFeature.available = false
        disabling.syncWithPreferences()
        let staleAfterDisable = disablingHUD?.click()
        suite.expect(QuickToolHUD.dismissToggleCalls == 1
                     && staleAfterDisable == nil
                     && disabling.confirmation == nil
                     && NSPasteboard.general.value == "first line\nsecond line"
                     && NSPasteboard.general.changeCount == countBeforeDisable
                     && UserDefaults.values[DefaultsKey.screenOCRRemoveLineBreaks] == false,
                     "turning OCR off dismisses the toggle confirmation and blocks preference or clipboard writes")

        reset()
        UserDefaults.values = [DefaultsKey.screenOCRRemoveLineBreaks: false]
        State.outcomes[15] = .text(QuickToolsSupport.RecognizedCopy(lines: twoLines, removesLineBreaks: false))
        State.outcomes[16] = .text(QuickToolsSupport.RecognizedCopy(
            lines: [.init(text: "newer", x: 0.1, y: 0.8), .init(text: "capture", x: 0.1, y: 0.4)],
            removesLineBreaks: false))
        let replacing = ScreenTextService()
        replacing.copyText(from: 15)
        finish()
        let oldHUD = QuickToolHUD.activeToggle
        replacing.copyText(from: 16)
        finish()
        let newHUD = QuickToolHUD.activeToggle
        suite.expect(oldHUD?.ended == true && oldHUD !== newHUD && oldHUD?.click() == nil,
                     "a newer capture ends the previous confirmation and ignores clicks on the old HUD")
        suite.expect(newHUD?.click() == .init(message: "copied without breaks", actionTitle: "Add Breaks")
                     && NSPasteboard.general.value == "newer capture",
                     "the replacement confirmation stays active and reformats the newer capture")

        // MARK: Toggle HUD layout stability across all faces

        _ = NSApplication.shared
        for language in [AppLanguage.enUS, .de, .ja] {
            let strings = LocalizationTests.languages.first { $0.0 == language }!.1
            let faces: [HUDLayout.ToggleFace] = [
                .init(message: strings.ocrCopied, actionTitle: strings.ocrCutBreaks),
                .init(message: strings.ocrCopiedWithoutBreaks, actionTitle: strings.ocrAddBreaks),
                .init(message: strings.ocrSettingUpdated, actionTitle: strings.ocrCutBreaks),
                .init(message: strings.ocrSettingUpdated, actionTitle: strings.ocrAddBreaks),
            ]
            let model = QuickToolToggleModel(isOn: false, face: faces[0])
            let view = QuickToolToggleView(
                model: model,
                icon: "text.viewfinder",
                messages: HUDLayout.uniqueStrings(faces.map(\.message)),
                actionTitles: HUDLayout.uniqueStrings(faces.map(\.actionTitle)),
                onToggle: {},
                onHover: { _ in })
            let host = NSHostingView(rootView: view)
            host.layoutSubtreeIfNeeded()
            let initialSize = host.fittingSize
            var stable = initialSize.width > 0 && initialSize.height > 0
            for (index, face) in faces.enumerated() {
                model.isOn = index % 2 == 1
                model.face = face
                host.layoutSubtreeIfNeeded()
                let nextSize = host.fittingSize
                if abs(nextSize.width - initialSize.width) > 0.5
                    || abs(nextSize.height - initialSize.height) > 0.5 {
                    stable = false
                }
            }
            suite.expect(stable,
                         "QuickToolToggleView keeps a steady size across all copied and setting-only faces in \(language.rawValue)")
        }
    }
}
