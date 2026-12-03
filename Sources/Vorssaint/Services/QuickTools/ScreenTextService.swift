// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Vision

/// Screen OCR: the user picks an area on the app's own capture surface, the
/// text in it is recognized offline with Vision and lands on the clipboard.
/// Needs Screen Recording, requested contextually on first use.
///
/// The picking and the capture both happen here rather than through the
/// system's capture command. A separate command is judged by macOS on its own
/// standing, which on recent versions can be refused even while this app is
/// allowed, and a refused command writes no file and says nothing: the tool
/// looked dead with no crosshair, no message and nothing to fix (issue #364).
final class ScreenTextService: ObservableObject {
    static let shared = ScreenTextService()

    private var recognitionGeneration = 0
    /// The capture the confirmation on screen describes. It lives exactly as
    /// long as that confirmation does.
    private var confirmation: Confirmation?

    /// One copy confirmation and the capture its button acts on.
    private final class Confirmation {
        var state: QuickToolsSupport.OCRConfirmationState

        init(copy: QuickToolsSupport.RecognizedCopy, changeCount: Int) {
            self.state = QuickToolsSupport.OCRConfirmationState(copy: copy,
                                                                clipboardChangeCount: changeCount)
        }
    }

    private init() {}

    func syncWithPreferences() {
        guard AppFeature.screenOCR.isAvailable else {
            cancelSession()
            return
        }
    }

    func suspend() {
        cancelSession()
    }

    private func cancelSession() {
        recognitionGeneration += 1
        // Left up, the confirmation could still rewrite the clipboard and the
        // setting after the person turned the tool off.
        guard confirmation != nil else { return }
        confirmation = nil
        QuickToolHUD.dismissToggle()
    }

    func capture() {
        ScreenCaptureService.shared.capture(initial: .text)
    }

    func receiveUnifiedCapture(_ capture: ScreenshotSelectionController.Capture) {
        recognize(capture.image,
                  detectQRCodes: UserDefaults.standard.bool(
                    forKey: DefaultsKey.screenOCRDetectQRCodes))
    }

    /// Copies text from an image that has already been captured. Screenshot
    /// previews expose QR results separately, so this path deliberately runs
    /// text recognition even when the image also contains a code.
    func copyText(from image: CGImage) {
        recognize(image, detectQRCodes: false)
    }

    /// What a captured region turned out to hold.
    enum Outcome: Equatable {
        case qr(BarcodeDetector.Reading)
        case text(QuickToolsSupport.RecognizedCopy)
        case empty
    }

    private func recognize(_ image: CGImage, detectQRCodes: Bool) {
        guard AppFeature.screenOCR.isAvailable else { return }
        recognitionGeneration += 1
        let generation = recognitionGeneration
        let pasteboardChangeCount = NSPasteboard.general.changeCount
        let removeLineBreaks = UserDefaults.standard.bool(forKey: DefaultsKey.screenOCRRemoveLineBreaks)
        let fallbackLanguages = MediaSupport.recognitionLanguages(for: L10n.shared.language.rawValue)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let outcome = ScreenTextService.outcome(for: ScreenTextService.recognitionImage(image),
                                                    detectQRCodes: detectQRCodes,
                                                    removeLineBreaks: removeLineBreaks,
                                                    fallbackLanguages: fallbackLanguages)
            DispatchQueue.main.async { [weak self] in
                // A later copy belongs to the user, even if this recognition
                // is still the latest OCR request. Never replace it with a
                // result from an earlier capture.
                guard self?.recognitionGeneration == generation,
                      AppFeature.screenOCR.isAvailable,
                      NSPasteboard.general.changeCount == pasteboardChangeCount else { return }
                let strings = L10n.shared.s
                switch outcome {
                case .qr(let reading):
                    // Show what the code holds instead of copying it blindly;
                    // the panel offers copy and, for a link, open.
                    QRResultController.shared.show(reading: reading)
                case .text(let copy):
                    self?.confirm(copy)
                case .empty:
                    QuickToolHUD.show(icon: "text.viewfinder", message: strings.ocrNoText)
                }
            }
        }
    }

    /// A capture can run to tens of megapixels, like a long scrolling
    /// capture in a screenshot preview or a large area on an 8K display.
    /// Past the bound the clipboard history's Copy text uses, either is
    /// scaled down here, off the main thread, before Vision reads it.
    private static func recognitionImage(_ image: CGImage) -> CGImage {
        guard let size = ClipboardImageRecognition.scaledSize(width: image.width, height: image.height),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil,
                                      width: size.width,
                                      height: size.height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return image }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context.makeImage() ?? image
    }

    /// Decides what a captured region holds. A QR code wins over the text:
    /// it is the thing the user pointed at, and the scan is a fast pass that
    /// falls through to text recognition when no code is found. Pure enough
    /// to exercise directly on a known image.
    static func outcome(for image: CGImage,
                        detectQRCodes: Bool,
                        removeLineBreaks: Bool,
                        fallbackLanguages: [String] = ["en-US"]) -> Outcome {
        if detectQRCodes, let reading = BarcodeDetector.read(image) {
            return .qr(reading)
        }

        var lines = recognizedLines(in: image,
                                    level: .accurate,
                                    automaticallyDetectLanguage: true,
                                    preferredLanguages: fallbackLanguages)
        if lines.isEmpty {
            // The fast path uses a different recognition model. It is a
            // separate second chance when the accurate model returns no text.
            lines = recognizedLines(in: image,
                                    level: .fast,
                                    automaticallyDetectLanguage: false,
                                    preferredLanguages: fallbackLanguages)
        }
        let copy = QuickToolsSupport.RecognizedCopy(lines: lines, removesLineBreaks: removeLineBreaks)
        return copy.text.isEmpty ? .empty : .text(copy)
    }

    private func confirm(_ copy: QuickToolsSupport.RecognizedCopy) {
        let confirmation = Confirmation(copy: copy, changeCount: Self.copyToPasteboard(copy.text))
        self.confirmation = confirmation
        let strings = L10n.shared.s
        let offCopied = QuickToolHUD.ToggleFace(message: strings.ocrCopied,
                                                actionTitle: strings.ocrCutBreaks)
        let onCopied = QuickToolHUD.ToggleFace(message: strings.ocrCopiedWithoutBreaks,
                                               actionTitle: strings.ocrAddBreaks)
        let offSettingOnly = QuickToolHUD.ToggleFace(message: strings.ocrSettingUpdated,
                                                     actionTitle: strings.ocrCutBreaks)
        let onSettingOnly = QuickToolHUD.ToggleFace(message: strings.ocrSettingUpdated,
                                                    actionTitle: strings.ocrAddBreaks)
        // Both callbacks first check that this capture is still the current
        // one. After its confirmation ends or a newer capture replaces it, the
        // button does nothing and the service drops the recognized text.
        QuickToolHUD.showToggle(icon: "text.viewfinder",
                                initial: copy.removesLineBreaks ? onCopied : offCopied,
                                isOn: copy.removesLineBreaks,
                                faces: [offCopied, onCopied, offSettingOnly, onSettingOnly],
                                onChange: { [weak self, weak confirmation] removesLineBreaks in
                                    guard let self, let confirmation,
                                          self.confirmation === confirmation else { return nil }
                                    let outcome = self.setRemovesLineBreaks(removesLineBreaks,
                                                                            in: confirmation)
                                    switch (outcome, removesLineBreaks) {
                                    case (.recopy, false): return offCopied
                                    case (.recopy, true): return onCopied
                                    case (.settingOnly, false): return offSettingOnly
                                    case (.settingOnly, true): return onSettingOnly
                                    }
                                },
                                onEnd: { [weak self, weak confirmation] in
                                    guard let self, let confirmation,
                                          self.confirmation === confirmation else { return }
                                    self.confirmation = nil
                                })
    }

    /// The confirmation's button. It changes the setting for later captures,
    /// and rewrites the clipboard only while it still holds this capture.
    private func setRemovesLineBreaks(
        _ removesLineBreaks: Bool,
        in confirmation: Confirmation
    ) -> QuickToolsSupport.OCRConfirmationState.ToggleOutcome {
        UserDefaults.standard.set(removesLineBreaks, forKey: DefaultsKey.screenOCRRemoveLineBreaks)
        let outcome = confirmation.state.applyToggle(
            removesLineBreaks: removesLineBreaks,
            currentChangeCount: NSPasteboard.general.changeCount)
        if case .recopy(let text) = outcome {
            confirmation.state.recordClipboardWrite(changeCount: Self.copyToPasteboard(text))
        }
        return outcome
    }

    private static func recognizedLines(
        in image: CGImage,
        level: VNRequestTextRecognitionLevel,
        automaticallyDetectLanguage: Bool,
        preferredLanguages: [String] = []
    ) -> [QuickToolsSupport.RecognizedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = automaticallyDetectLanguage
        if !preferredLanguages.isEmpty,
           let supported = try? request.supportedRecognitionLanguages() {
            let available = preferredLanguages.filter { supported.contains($0) }
            if !available.isEmpty { request.recognitionLanguages = available }
        }

        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil else { return [] }

        return (request.results ?? []).compactMap { observation -> QuickToolsSupport.RecognizedLine? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            return QuickToolsSupport.RecognizedLine(text: candidate.string,
                                                    x: observation.boundingBox.minX,
                                                    y: observation.boundingBox.midY)
        }
    }

    @discardableResult
    static func copyToPasteboard(_ value: String) -> Int {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.declareVorssaintSource()
        pasteboard.setString(value, forType: .string)
        return pasteboard.changeCount
    }
}
