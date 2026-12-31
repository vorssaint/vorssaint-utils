// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ImageIO

/// The editor's production copy methods, with an isolated pasteboard and
/// defaults domain. Image bytes still go through the real renderer and AppKit.
enum ScreenshotClipboardTests {
    static let defaultsDomain = "com.vorssaint.tests.screenshot-clipboard.\(UUID().uuidString)"
    static var copyDirectory: URL?
    static var saveDirectory: URL?

    enum UserDefaults {
        static let standard = Foundation.UserDefaults(suiteName: defaultsDomain)!
    }

    enum NSPasteboard {
        static let general = Pasteboard()
    }

    final class Pasteboard {
        let contents = AppKit.NSPasteboard(name: .init("Vorssaint.ScreenshotClipboardTests.\(UUID().uuidString)"))
        var acceptsWrites = true
        var beforeCount: (() -> Void)?
        var changeCount: Int {
            precondition(!Thread.isMainThread)
            beforeCount?()
            return contents.changeCount
        }
        var wroteOnMain = false
        func clearContents() { contents.clearContents() }
        func writeObjects(_ objects: [NSPasteboardWriting]) -> Bool {
            wroteOnMain = Thread.isMainThread
            return acceptsWrites && contents.writeObjects(objects)
        }
        func declareVorssaintSource() { contents.declareVorssaintSource() }
    }

    enum NSSound {
        static var beeps = 0
        static func beep() { beeps += 1 }
    }

    enum QuickToolHUD {
        static var messages: [String] = []
        static func show(icon: String, message: String) { messages.append(message) }
    }

    final class Model {
        var output: ScreenshotRenderer.Export?
        var exports = 0
        func exportImage() -> ScreenshotRenderer.Export? { output }
        func markExported() { exports += 1 }
    }

    final class Window {
        var closes = 0
        func close() { closes += 1 }
    }

    class State {
        let model = Model()
        let strings = ScreenshotFeatureStrings.enUS
        var sourceFormat = MediaImageFormat.png
        var window: Window? = Window()
    }

    static func run(_ suite: TestSuite) {
        let pasteboard = NSPasteboard.general
        defer {
            pasteboard.contents.releaseGlobally()
            UserDefaults.standard.removePersistentDomain(forName: defaultsDomain)
        }
        suite.expect(Defaults.registeredDefaults[DefaultsKey.screenshotCopyImageOnly] as? Bool == false,
                     "screenshot copying preserves file paths by default")
        suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.screenshotCopyImageOnly),
                     "the image-only copy choice travels in a settings backup")
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.screenshot(language)
            suite.expect(!strings.copyImageOnlyToggle.isEmpty && !strings.copyImageOnlyCaption.isEmpty,
                         "image-only copy controls are localized in \(language.rawValue)")
            let keywords = SettingsSearchSupport.screenCaptureKeywords(
                Strings.localized(language), language: language)
            suite.expect(keywords.contains(strings.copyImageOnlyToggle),
                         "image-only copying is searchable in \(language.rawValue)")
        }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScreenshotClipboardTests-\(UUID().uuidString)", isDirectory: true)
        defer {
            copyDirectory = nil
            try? FileManager.default.removeItem(at: folder)
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            copyDirectory = folder
            for scale: CGFloat in [1, 2] {
                guard let export = editedImage(scale: scale) else {
                    suite.expect(false, "the edited screenshot renders at \(scale)x")
                    continue
                }
                let payload = Editor.clipboardPayload(from: export)
                guard let png = payload.png else {
                    suite.expect(false, "the edited screenshot encodes as PNG")
                    continue
                }
                let url = folder.appendingPathComponent("Edited-\(Int(scale)).png")
                try png.write(to: url)

                UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)
                suite.expect(Editor.copyFile(url, payload: payload), "file copy publishes the edited capture")
                suite.expect(pasteboard.contents.string(forType: .fileURL) == url.absoluteString
                    && (try? Data(contentsOf: url)) == png,
                             "file copy keeps a readable path containing the edited PNG")
                checkImage(suite, type: .png, scale: scale)
                checkImage(suite, type: .tiff, scale: scale)

                copyDirectory = nil
                suite.expect(Editor.copyImage(export, fileNamePrefix: "Copy", savedFile: url)
                    && pasteboard.contents.string(forType: .fileURL) == url.absoluteString,
                             "copying again reuses the saved PNG even without a clipboard cache")
                copyDirectory = folder
                let replaced = folder.appendingPathComponent("replaced.png")
                try Data([1, 2, 3]).write(to: replaced)
                let missing = folder.appendingPathComponent("missing.png")
                for original in [missing, replaced] {
                    let copied = Editor.copyImage(export, fileNamePrefix: "Copy", savedFile: original)
                    let published = pasteboard.contents.string(forType: .fileURL).flatMap { URL(string: $0) }
                    suite.expect(copied && published != original
                        && published.flatMap { try? Data(contentsOf: $0) } == png,
                                 "a missing or replaced saved file falls back to the captured image")
                }

                // Caches can be a link to a folder on another drive.
                let linked = folder.appendingPathComponent("Linked-\(Int(scale))")
                try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: folder)
                let before = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
                for unusable in [nil, linked] {
                    copyDirectory = unusable
                    suite.expect(Editor.copyImage(export, fileNamePrefix: "Copy"),
                                 "a screenshot is still copied when its cache folder cannot be used")
                    checkImageOnly(suite)
                    checkImage(suite, type: .png, scale: scale)
                }
                suite.expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == before,
                             "nothing is written through a linked cache folder")
                copyDirectory = folder

                let fileEditor = Editor()
                fileEditor.model.output = export
                fileEditor.copyToClipboard()
                let copiedURL = pasteboard.contents.string(forType: .fileURL).flatMap { URL(string: $0) }
                suite.expect(fileEditor.model.exports == 1 && fileEditor.window?.closes == 1
                    && copiedURL?.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
                    && copiedURL.flatMap { try? Data(contentsOf: $0) } == pasteboard.contents.data(forType: .png),
                             "the editor's default copy creates the file it publishes and closes on success")
                checkImage(suite, type: .png, scale: scale)
                checkImage(suite, type: .tiff, scale: scale)

                UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotCopyImageOnly)
                suite.expect(Editor.copyFile(url, payload: payload),
                             "copying a saved capture honors the image-only preference")
                checkImageOnly(suite)
                suite.expect(Editor.copyImage(export, fileNamePrefix: "Copy", savedFile: url),
                             "repeating a saved copy honors image-only mode")
                checkImageOnly(suite)
                checkImage(suite, type: .png, scale: scale)
                checkImage(suite, type: .tiff, scale: scale)

                let editor = Editor()
                editor.model.output = export
                let oldCount = pasteboard.contents.changeCount
                let filesBefore = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
                editor.copyToClipboard()
                suite.expect(editor.model.exports == 1 && editor.window?.closes == 1
                    && pasteboard.contents.changeCount != oldCount,
                             "copying an edited image publishes it before marking it exported and closing")
                suite.expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == filesBefore,
                             "copying an edited image in image-only mode creates no cached file")
                checkImageOnly(suite)
                checkImage(suite, type: .png, scale: scale)
                checkImage(suite, type: .tiff, scale: scale)

                pasteboard.acceptsWrites = false
                let failed = Editor()
                failed.model.output = export
                let messagesBefore = QuickToolHUD.messages.count
                let beepsBefore = NSSound.beeps
                failed.copyToClipboard()
                suite.expect(failed.model.exports == 0 && failed.window?.closes == 0
                    && QuickToolHUD.messages.count == messagesBefore && NSSound.beeps == beepsBefore + 1,
                             "a rejected edited-image copy stays open without claiming success")
                pasteboard.acceptsWrites = true
            }
            saveAndCopy(suite, folder: folder)
        } catch {
            suite.expect(false, "screenshot clipboard fixture can be written: \(error)")
        }

        pasteboard.contents.clearContents()
        pasteboard.contents.setString("keep this copy", forType: .string)
        suite.expect(!Editor.copyClipboardPayload(.init(png: nil, tiff: nil))
            && pasteboard.contents.string(forType: .string) == "keep this copy",
                     "an empty image payload fails without destroying the current clipboard")
        recentCaptures(suite)
    }

    /// Save & Copy in the editor writes the same file as Save and publishes
    /// it, and only closes once both have happened.
    private static func saveAndCopy(_ suite: TestSuite, folder: URL) {
        guard let export = editedImage(scale: 2) else {
            suite.expect(false, "the edited screenshot renders for Save & Copy")
            return
        }
        let pasteboard = NSPasteboard.general
        let saved = folder.appendingPathComponent("Saved", isDirectory: true)
        try? FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        saveDirectory = saved
        defer { saveDirectory = nil }
        UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)
        func published() -> URL? {
            pasteboard.contents.string(forType: .fileURL).flatMap { URL(string: $0) }
        }

        let plain = Editor()
        plain.model.output = export
        let countBefore = pasteboard.contents.changeCount
        plain.save()
        suite.expect(plain.model.exports == 1 && plain.window?.closes == 1
            && pasteboard.contents.changeCount == countBefore
            && QuickToolHUD.messages.last == "Saved to Saved",
                     "Save alone still writes the file without touching the clipboard")

        let editor = Editor()
        editor.model.output = export
        editor.saveAndCopy()
        let file = published()
        suite.expect(editor.model.exports == 1 && editor.window?.closes == 1
            && file?.deletingLastPathComponent().standardizedFileURL == saved.standardizedFileURL
            && file?.pathExtension == "png"
            && file.flatMap { try? Data(contentsOf: $0) } == pasteboard.contents.data(forType: .png)
            && QuickToolHUD.messages.last == "Saved to Saved and copied",
                     "Save & Copy publishes the saved PNG and closes the editor")
        checkImage(suite, type: .png, scale: 2)

        let jpeg = Editor()
        jpeg.model.output = export
        jpeg.sourceFormat = .jpeg
        jpeg.saveAndCopy()
        let savedJPEG = (try? FileManager.default.contentsOfDirectory(at: saved, includingPropertiesForKeys: nil))?
            .first { $0.pathExtension == "jpg" || $0.pathExtension == "jpeg" }
        suite.expect(jpeg.window?.closes == 1 && savedJPEG != nil
            && published()?.pathExtension == "png" && published() != savedJPEG,
                     "a JPEG save is kept as JPEG while the clipboard gets the PNG it describes")
        checkImage(suite, type: .png, scale: 2)

        UserDefaults.standard.set(true, forKey: DefaultsKey.screenshotCopyImageOnly)
        let imageOnly = Editor()
        imageOnly.model.output = export
        imageOnly.saveAndCopy()
        suite.expect(imageOnly.window?.closes == 1, "Save & Copy honors image-only copying")
        checkImageOnly(suite)
        UserDefaults.standard.set(false, forKey: DefaultsKey.screenshotCopyImageOnly)

        pasteboard.acceptsWrites = false
        let rejected = Editor()
        rejected.model.output = export
        let filesBefore = (try? FileManager.default.contentsOfDirectory(atPath: saved.path))?.count ?? 0
        let beepsBefore = NSSound.beeps
        rejected.saveAndCopy()
        suite.expect(rejected.model.exports == 1 && rejected.window?.closes == 0
            && NSSound.beeps == beepsBefore + 1
            && QuickToolHUD.messages.last == "Saved to Saved"
            && (try? FileManager.default.contentsOfDirectory(atPath: saved.path))?.count == filesBefore + 1,
                     "a rejected copy keeps the saved file and the editor open without claiming a copy")
        pasteboard.acceptsWrites = true

        saveDirectory = folder.appendingPathComponent("Missing", isDirectory: true)
        let unwritable = Editor()
        unwritable.model.output = export
        let rewoundBefore = ScreenshotService.rewound.count
        let failedBeeps = NSSound.beeps
        let failedCount = pasteboard.contents.changeCount
        unwritable.saveAndCopy()
        suite.expect(unwritable.model.exports == 0 && unwritable.window?.closes == 0
            && NSSound.beeps == failedBeeps + 1 && ScreenshotService.rewound.count == rewoundBefore + 1
            && pasteboard.contents.changeCount == failedCount,
                     "a failed save copies nothing, gives its number back and keeps the editor open")
    }

    private static func editedImage(scale: CGFloat) -> ScreenshotRenderer.Export? {
        guard let context = CGContext(data: nil, width: 64, height: 64,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
        guard let base = context.makeImage() else { return nil }
        let rectangle = ScreenshotSupport.Annotation(tool: .rect,
            rect: CGRect(x: 16, y: 16, width: 32, height: 32), color: .red, stroke: .medium)
        return ScreenshotRenderer.renderExport(baseImage: base, annotations: [rectangle],
            blurSources: .none, scale: scale, annotationShadowsEnabled: false,
            watermark: ScreenshotSupport.WatermarkStyle(), watermarkImage: nil,
            style: ScreenshotSupport.BackdropStyle(kind: .none, cornerRadius: 0),
            fill: .none, downscaleTo1x: false)
    }

    private static func checkImageOnly(_ suite: TestSuite) {
        let pasteboard = NSPasteboard.general.contents
        suite.expect(pasteboard.pasteboardItems?.count == 1
            && pasteboard.data(forType: .png) != nil && pasteboard.data(forType: .tiff) != nil
            && pasteboard.string(forType: .fileURL) == nil
            && pasteboard.string(forType: .URL) == nil,
                     "image-only copy publishes one PNG/TIFF item with no URL representation")
    }

    private static func checkImage(_ suite: TestSuite, type: AppKit.NSPasteboard.PasteboardType,
                                   scale: CGFloat) {
        guard let data = NSPasteboard.general.contents.data(forType: type),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let bitmap = NSBitmapImageRep(data: data) else {
            suite.expect(false, "the clipboard \(type.rawValue) decodes as an image")
            return
        }
        let border = ScreenshotCanvasSupportTests.pixel(image, x: 16, y: 32)
        let center = ScreenshotCanvasSupportTests.pixel(image, x: 32, y: 32)
        suite.expect(image.width == 64 && image.height == 64
            && border[0] > 180 && border[1] < 130 && border[2] < 130
            && center[0] > 240 && center[1] > 240 && center[2] > 240,
                     "the clipboard \(type.rawValue) contains the rectangle and the original pixels")
        suite.expect(bitmap.pixelsWide == 64 && bitmap.pixelsHigh == 64
            && bitmap.size.width == 64 / scale && bitmap.size.height == 64 / scale,
                     "the clipboard \(type.rawValue) decodes at the \(scale)x point size in both axes")
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as NSDictionary?
        let dpiWidth = (properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue
        let dpiHeight = (properties?[kCGImagePropertyDPIHeight] as? NSNumber)?.doubleValue
        let expectedDPI = Double(72 * scale)
        // AppKit omits TIFF's default 72 DPI. The decoded point size above
        // must still be exact; other scales and PNG require explicit density.
        let permitsImplicitDPI = type == .tiff && scale == 1
        suite.expect((dpiWidth == expectedDPI || (dpiWidth == nil && permitsImplicitDPI))
            && (dpiHeight == expectedDPI || (dpiHeight == nil && permitsImplicitDPI)),
                     "the clipboard \(type.rawValue) preserves the \(scale)x image density in both axes")
    }
}

extension ScreenshotClipboardTests.ScreenshotService {
    static var saved = 0
    static var rewound: [Int] = []

    static func saveDestination(strings: ScreenshotFeatureStrings,
                                fileExtension: String = "png") -> (url: URL, consumedNumber: Int?) {
        saved += 1
        let folder = ScreenshotClipboardTests.saveDirectory
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("Missing-\(UUID().uuidString)")
        return (folder.appendingPathComponent("Screenshot \(saved).\(fileExtension)"), saved)
    }

    static func rewindNumberSequence(toReuse consumed: Int) { rewound.append(consumed) }
}
