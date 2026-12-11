// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ImageIO
import UniformTypeIdentifiers

enum ScreenshotImageFileTests {
    enum UserDefaults {
        static let domain = "com.vorssaint.tests.screenshot-image-file.\(UUID().uuidString)"
        static let standard = Foundation.UserDefaults(suiteName: domain)!
    }
    final class Service {
        typealias UserDefaults = ScreenshotImageFileTests.UserDefaults
    }

    static func run(_ suite: TestSuite) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults.standard.removePersistentDomain(forName: UserDefaults.domain)
        }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            UserDefaults.standard.set(folder.path, forKey: DefaultsKey.screenshotSaveFolder)
            UserDefaults.standard.set("edited-%#", forKey: DefaultsKey.screenshotFileNamePattern)
            UserDefaults.standard.set(7, forKey: DefaultsKey.screenshotFileNumberNext)
            let context = CGContext(data: nil, width: 128, height: 96, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 128, height: 96))
            let opaque = context.makeImage()!
            let export = ScreenshotRenderer.Export(image: opaque, scale: 2)
            for preferred in [MediaImageFormat.jpeg, .png, .heic, .pdf] {
                guard let file = ScreenshotImageFile.encode(export, preferredFormat: preferred),
                      let source = CGImageSourceCreateWithData(file.data as CFData, nil) else {
                    suite.expect(false, "the editor can encode \(preferred.rawValue) or its PNG fallback")
                    continue
                }
                suite.expect(CGImageSourceGetType(source) as String? == file.format.contentType.identifier,
                             "file data and extension agree after preferred-format encoding or fallback")
                if preferred == .jpeg || preferred == .png {
                    suite.expect(file.format == preferred, "an opaque \(preferred.rawValue) keeps its source format")
                }
                if preferred == .pdf {
                    suite.expect(file.format == .png, "a document is exported as a static PNG rather than claiming its original structure")
                }
                let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
                suite.expect((properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == 128
                    && (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == 96,
                             "file encoding preserves the edited pixel dimensions")
                if file.format == .jpeg || file.format == .png {
                    suite.expect((properties?[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue == 144,
                                 "file encoding preserves the editor DPI scale")
                }
                let destination = Service.saveDestination(strings: .enUS, fileExtension: file.format.fileExtension)
                try file.data.write(to: destination.url)
                suite.expect(destination.url.deletingLastPathComponent().path == folder.path
                    && destination.url.pathExtension == file.format.fileExtension
                    && destination.consumedNumber != nil,
                             "saving retains the configured folder and number sequence with the actual format")
            }
            let defaultDestination = Service.saveDestination(strings: .enUS)
            suite.expect(defaultDestination.url.pathExtension == "png", "ordinary screenshots keep their default PNG naming")
            guard let dragged = Service.temporaryExportFile(image: opaque, scale: 2,
                                                            strings: .enUS, preferredFormat: .jpeg) else {
                suite.expect(false, "an imported JPEG can be exported as a drag file")
                return
            }
            defer { try? FileManager.default.removeItem(at: dragged.deletingLastPathComponent()) }
            let dragSource = CGImageSourceCreateWithURL(dragged as CFURL, nil)
            suite.expect(dragged.pathExtension == "jpg" && dragSource.flatMap(CGImageSourceGetType) as String? == "public.jpeg",
                         "drag files use matching JPEG bytes and extension")
            checkDrag(Service.dragItemProvider(image: opaque, scale: 2, strings: .enUS,
                                               preferredFormat: .jpeg), format: .jpeg, suite: suite)
            checkDrag(Service.dragItemProvider(image: opaque, scale: 2, strings: .enUS),
                      format: .png, suite: suite)
            if let cachedPNG = ScreenshotImageFile.encode(export, preferredFormat: .png)?.data {
                try checkHistoryDrag(cachedPNG, in: folder, suite: suite)
            } else {
                suite.expect(false, "a history capture fixture can be encoded as PNG")
            }
            context.clear(CGRect(x: 3, y: 4, width: 1, height: 1))
            checkDrag(Service.dragItemProvider(image: context.makeImage()!, scale: 2,
                                               strings: .enUS, preferredFormat: .jpeg),
                      format: .png, suite: suite)
        } catch {
            suite.expect(false, "file-output fixtures: \(error)")
        }
        transparency(suite)
    }

    private static func checkHistoryDrag(_ png: Data, in folder: URL, suite: TestSuite) throws {
        let manager = FileManager.default
        let source = folder.appendingPathComponent("cached.png")
        let capturedAt = Date(timeIntervalSince1970: 1)
        let name = ScreenshotSupport.fileName(prefix: ScreenshotFeatureStrings.enUS.fileNamePrefix, date: capturedAt)
        var usedNames: Set<String> = []
        if try folder.resourceValues(forKeys: [.volumeSupportsFileCloningKey]).volumeSupportsFileCloning == true {
            try png.write(to: source)
            let writer = RecentCaptureDrag.screenshot(at: source, capturedAt: capturedAt, strings: .enUS,
                                                      usedNames: &usedNames)
            if let url = writer as? URL {
                defer { try? manager.removeItem(at: url.deletingLastPathComponent()) }
                try manager.removeItem(at: source)
                suite.expect(url.lastPathComponent == name, "a cloned history drag uses the original capture time")
                suite.expect((try? Data(contentsOf: url)) == png,
                             "the native drag URL retains the full PNG after cache eviction")
            } else {
                suite.expect(false, "a same-volume history clone produces a native file URL")
            }
        }

        try png.write(to: source)
        usedNames = []
        let writer = RecentCaptureDrag.screenshot(at: source, capturedAt: capturedAt, strings: .enUS,
                                                  usedNames: &usedNames) { _, _ in
            try manager.removeItem(at: source)
            throw POSIXError(.EXDEV)
        }
        guard let provider = writer as? NSFilePromiseProvider, let delegate = provider.delegate,
              let queue = delegate.operationQueue?(for: provider) else {
            suite.expect(false, "a failed clone falls back to a file promise with its own write queue")
            return
        }
        suite.expect(provider.fileType == UTType.png.identifier
            && delegate.filePromiseProvider(provider, fileNameForType: provider.fileType) == name,
                     "the fallback promises a PNG named with the original capture time")
        suite.expect(!manager.fileExists(atPath: source.path), "the source is evicted before promise fulfillment")

        func fulfillPromise(at destination: URL) -> (isBackground: Bool, error: NSError?)? {
            var result: (isBackground: Bool, error: NSError?)?
            queue.addOperation {
                let isBackground = !Thread.isMainThread
                delegate.filePromiseProvider(provider, writePromiseTo: destination) { error in
                    DispatchQueue.main.async {
                        result = (isBackground, error.map { $0 as NSError })
                    }
                }
            }
            let deadline = Date(timeIntervalSinceNow: 2)
            while result == nil, Date() < deadline {
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
            }
            return result
        }

        let destination = folder.appendingPathComponent(name)
        let delivery = fulfillPromise(at: destination)
        suite.expect(delivery?.isBackground == true && delivery?.error == nil,
                     "the file promise writes on a background queue")
        suite.expect((try? Data(contentsOf: destination)) == png, "the file promise retains the full PNG after cache eviction")

        let collision = folder.appendingPathComponent("occupied-\(name)")
        let existingContents = Data("a file created by another writer".utf8)
        try existingContents.write(to: collision, options: .withoutOverwriting)
        let entriesBeforeDelivery = Set(try manager.contentsOfDirectory(atPath: folder.path))
        let collisionError = fulfillPromise(at: collision)?.error
        suite.expect(collisionError?.domain == NSPOSIXErrorDomain && collisionError?.code == Int(EEXIST),
                     "the file promise reports a destination collision to the receiver")
        suite.expect((try? Data(contentsOf: collision)) == existingContents,
                     "the file promise preserves the file at the receiver's destination")
        let entriesAfterDelivery = Set(try manager.contentsOfDirectory(atPath: folder.path))
        suite.expect(entriesAfterDelivery == entriesBeforeDelivery,
                     "the file promise removes its staged file after a destination collision")

        try png.write(to: source)
        let second = RecentCaptureDrag.screenshot(at: source, capturedAt: capturedAt, strings: .enUS,
                                                   usedNames: &usedNames) { _, _ in throw POSIXError(.EXDEV) }
        let secondProvider = second as? NSFilePromiseProvider
        let secondName = secondProvider.flatMap { $0.delegate?.filePromiseProvider($0, fileNameForType: $0.fileType) }
        suite.expect(secondName == "\((name as NSString).deletingPathExtension) 2.png",
                     "same-second captures in one drag promise distinct filenames")
    }

    private static func checkDrag(_ provider: NSItemProvider?, format: MediaImageFormat, suite: TestSuite) {
        guard let provider, provider.hasItemConformingToTypeIdentifier(format.contentType.identifier) else {
            suite.expect(false, "the drag provider advertises the source format or transparent PNG fallback")
            return
        }
        var finished = false
        var matches = false
        provider.loadInPlaceFileRepresentation(forTypeIdentifier: format.contentType.identifier) { url, inPlace, error in
            let source = url.flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
            let valid = error == nil && url.flatMap { UTType(filenameExtension: $0.pathExtension) } == format.contentType
                && source.flatMap(CGImageSourceGetType) as String? == format.contentType.identifier
            if inPlace, let folder = url?.deletingLastPathComponent(),
               folder.lastPathComponent.hasPrefix("ScreenshotDrag-") {
                try? FileManager.default.removeItem(at: folder)
            }
            DispatchQueue.main.async {
                matches = valid
                finished = true
            }
        }
        let deadline = Date(timeIntervalSinceNow: 2)
        while !finished, Date() < deadline {
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        suite.expect(finished && matches, "the drag provider delivers matching bytes and extension for \(format.rawValue)")
    }

    private static func transparency(_ suite: TestSuite) {
        let layouts: [CGBitmapInfo] = [
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Little),
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue).union(.byteOrder32Big),
            CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue).union(.byteOrder32Little)
        ]
        for layout in layouts {
            guard let context = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8,
                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: layout.rawValue) else {
                suite.expect(false, "the transparency fixture supports its bitmap layout")
                continue
            }
            context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
            let opaque = ScreenshotImageFile.encode(.init(image: context.makeImage()!, scale: 1), preferredFormat: .jpeg)
            suite.expect(opaque?.format == .jpeg, "opaque pixels with zero color channels are not mistaken for transparency")
            context.clear(CGRect(x: 3, y: 4, width: 1, height: 1))
            let file = ScreenshotImageFile.encode(.init(image: context.makeImage()!, scale: 1), preferredFormat: .jpeg)
            suite.expect(file?.format == .png, "even one transparent interior pixel switches JPEG output to lossless PNG")
            if let file, let source = CGImageSourceCreateWithData(file.data as CFData, nil),
               let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                suite.expect(ScreenshotCanvasSupportTests.pixel(image, x: 3, y: 3)[3] == 0,
                             "the PNG fallback preserves the transparent pixel")
            } else {
                suite.expect(false, "the transparent PNG fallback is readable")
            }
        }
    }
}
