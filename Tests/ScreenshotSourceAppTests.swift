// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// The app a screenshot names when it is copied: looked up for an area,
/// settled for a picked window, and kept with the latest capture on disk.
enum ScreenshotSourceAppTests {
    static var directory: URL?

    enum ScreenshotCaptureEngine {
        static var lookups: [CGPoint] = []
        static func ownerBundleID(at point: CGPoint) -> String? {
            lookups.append(point)
            return "com.example.underneath"
        }
    }

    static func run(_ suite: TestSuite) {
        guard let image = CGContext(data: nil, width: 4, height: 3, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage()
        else {
            suite.expect(false, "a test image can be drawn")
            return
        }
        typealias Capture = ScreenshotSelectionController.Capture
        let area = CGRect(x: 100, y: 40, width: 200, height: 80)

        ScreenshotCaptureEngine.lookups = []
        let looked = Service.attributingSource(Capture(image: image, scale: 2, anchorRect: area))
        suite.expect(looked.source == .known("com.example.underneath")
                && ScreenshotCaptureEngine.lookups == [CGPoint(x: 200, y: 80)],
               "an area names the app found at its middle")
        ScreenshotCaptureEngine.lookups = []
        let ownerless = Service.attributingSource(
            Capture(image: image, scale: 2, anchorRect: area, source: .known(nil)))
        suite.expect(ownerless.source == .known(nil) && ownerless.sourceBundleID == nil
                && ScreenshotCaptureEngine.lookups.isEmpty,
               "a picked window with no app to name does not credit the app underneath it")
        let owned = Service.attributingSource(
            Capture(image: image, scale: 2, anchorRect: area, source: .known("com.example.window")))
        suite.expect(owned.sourceBundleID == "com.example.window" && ScreenshotCaptureEngine.lookups.isEmpty,
               "a picked window keeps the app that owns it")
        let placeless = Service.attributingSource(Capture(image: image, scale: 2, anchorRect: .zero))
        suite.expect(placeless.source == .known(nil) && ScreenshotCaptureEngine.lookups.isEmpty,
               "a capture with no place on screen names no app")

        let manager = FileManager.default
        let root = manager.temporaryDirectory
            .appendingPathComponent("ScreenshotSourceAppTests-\(UUID().uuidString)", isDirectory: true)
        directory = root
        defer {
            ScreenshotLastCaptureStore.clear()
            directory = nil
            try? manager.removeItem(at: root)
        }
        ScreenshotLastCaptureStore.save(
            Capture(image: image, scale: 2, anchorRect: area, source: .known("com.example.browser")))
        ScreenshotLastCaptureStore.writeQueue.sync {}
        let reopened = ScreenshotLastCaptureStore.load()
        suite.expect(reopened?.source == .known("com.example.browser") && reopened?.anchorRect == .zero
                && reopened?.image.width == 4,
               "the latest capture read back from disk still names its app")
        ScreenshotLastCaptureStore.save(
            Capture(image: image, scale: 2, anchorRect: area, source: .known(nil)))
        ScreenshotLastCaptureStore.writeQueue.sync {}
        suite.expect(ScreenshotLastCaptureStore.load()?.source == .known(nil),
               "a newer capture with no app does not inherit the app of the one before")
        ScreenshotLastCaptureStore.save(
            Capture(image: image, scale: 2, anchorRect: area, source: .known("com.example.editor")))
        ScreenshotLastCaptureStore.writeQueue.sync {}
        ScreenshotLastCaptureStore.clear()
        suite.expect(ScreenshotLastCaptureStore.load() == nil
                && (try? manager.contentsOfDirectory(atPath: root.path))?.isEmpty != false,
               "clearing the latest capture removes the app it named as well")
    }
}
