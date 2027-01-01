// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The production poll, metadata/text reader and history mutations run against
/// a private pasteboard. App attribution, delivery timing and disk writes are
/// inert; these checks do not read or replace the user's clipboard.
enum ClipboardCaptureRestoreTests {
    class Fixture: ClipboardPreviewContract.Fixture {
        enum NSPasteboard {
            typealias PasteboardType = AppKit.NSPasteboard.PasteboardType
            static let general = AppKit.NSPasteboard.withUniqueName()
        }
        final class Sources {
            static let shared = Sources()
            var excluded = false
            var bundleID = "com.example.editor"
            func setHistoryRunning(_ running: Bool) {}
            func sourceSinceLastCheck(declared: String?, remote: Bool,
                                      historyPanelIsKey: Bool, historyPanelClosing: Bool)
                -> (excluded: Bool, bundleID: String?, fromHistoryPanel: Bool) {
                (excluded, bundleID, false)
            }
        }
        typealias ClipboardIgnoredApps = Sources
        final class Lane {
            static let shared = Lane()
            var defersDelivery = false
            var pending: (() -> Void)?
            func async<T>(timeout: TimeInterval,
                          _ work: @escaping (_ isExpired: () -> Bool) -> T?,
                          then completion: @escaping (T?) -> Void,
                          didFinish: @escaping (T?) -> Void) {
                let value = work { false }
                let deliver = { didFinish(value); completion(value) }
                if defersDelivery { pending = deliver } else { deliver() }
            }
        }
        typealias GeneralPasteboardAccess = Lane
        var isRunning = true
        var plainPasteTargetPID: pid_t?
        var pendingPlainPaste: ClipboardHistoryPasteRequest?
        var lastChangeCount = 0
        var captureState = ClipboardHistoryCaptureState()
        var panel: NSPanel?
        var timer: Timer?
        var retentionTimer: Timer?
        static let pasteboardTimeout: TimeInterval = 5
        var capturedImageSizes: [CGSize] = []
        var capturedFilePaths: [String] = []
        static func sha256Hex(_ data: Data) -> String { data.base64EncodedString() }
        func promoteFiles(_ paths: [String], source: String?, keepsSource: Bool) {
            capturedFilePaths = paths
        }
        func promoteImage(_ image: (data: Data, width: Int, height: Int), source: String?, keepsSource: Bool) {
            capturedImageSizes.append(CGSize(width: image.width, height: image.height))
        }
    }

    private final class PromisedFileName: NSObject, NSPasteboardItemDataProvider {
        var reads = 0
        func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem,
                        provideDataForType type: NSPasteboard.PasteboardType) {
            reads += 1
            item.setString("report.xlsx", forType: type)
        }
    }

    static func run(_ suite: TestSuite) {
        let board = Fixture.NSPasteboard.general
        let transient = "org.nspasteboard.TransientType"
        defer {
            board.releaseGlobally()
            Fixture.UserDefaults.standard.skipSensitive = false
            Fixture.Lane.shared.pending = nil
            Fixture.Lane.shared.defersDelivery = false
        }
        func start() -> Service {
            board.clearContents()
            Fixture.Sources.shared.excluded = false
            Fixture.Sources.shared.bundleID = "com.example.editor"
            Fixture.UserDefaults.standard.skipSensitive = false
            let service = Service()
            service.captureIfChanged()
            return service
        }
        func copy(_ text: String, to service: Service, mark: String? = nil) {
            board.clearContents()
            board.setString(text, forType: .string)
            if let mark { board.setString("1", forType: AppKit.NSPasteboard.PasteboardType(mark)) }
            service.captureIfChanged()
        }
        let restarted = start()
        let center = NotificationCenter()
        let pending = ClipboardHistoryPasteRequest(workspace: center, local: center, distributed: center)
        restarted.pendingPlainPaste = pending
        restarted.plainPasteTargetPID = 501
        restarted.stop()
        restarted.isRunning = true
        suite.expect(!pending.isValid && restarted.plainPasteTargetPID == nil,
                     "restarting history cannot resume a pick from before stop")
        let ordinary = start()
        var ordinaryNotices: [String] = []
        let ordinarySubscription = ordinary.capturedEntry.sink { ordinaryNotices.append($0.text) }
        defer { ordinarySubscription.cancel() }
        copy("A", to: ordinary)
        copy("B", to: ordinary)
        let b = ordinary.entries.first { $0.text == "B" }!
        copy("A", to: ordinary)
        suite.expect(ordinary.entries.map(\.text) == ["A", "B"]
                     && ordinary.entries.contains { $0.id == b.id },
                     "ordinary A-B-A copies keep the intermediate history entry")
        suite.expect(ordinaryNotices == ["A", "B", "A"],
                     "ordinary repeated copies keep their copy notices")

        for mark in [transient, "org.nspasteboard.AutoGeneratedType"] {
            let service = start()
            var notices = 0
            let subscription = service.capturedEntry.sink { _ in notices += 1 }
            defer { subscription.cancel() }
            copy("A", to: service)
            let original = service.latestPasteboardEntry!
            Fixture.Sources.shared.bundleID = "com.example.dictation"
            copy("Temporary text", to: service, mark: mark)
            let deadline = service.pendingRestore?.at
            suite.expect(service.entries.map(\.text) == ["A"] && service.latestPasteboardEntry == nil,
                         "marked temporary text is neither stored nor previewed")
            service.captureIfChanged()
            copy("More temporary text", to: service, mark: mark)
            suite.expect(deadline != nil && service.pendingRestore?.at == deadline,
                         "successive marked writes keep the original restore deadline")
            copy("A", to: service)
            suite.expect(service.latestPasteboardEntry?.id == original.id
                         && service.latestPasteboardEntry?.sourceBundleID == original.sourceBundleID
                         && notices == 1 && service.pendingRestore == nil,
                         "a marked temporary write restores the saved entry without another notice")
        }

        for excluded in [false, true] {
            let service = start()
            var notices = 0
            let subscription = service.capturedEntry.sink { _ in notices += 1 }
            defer { subscription.cancel() }
            copy("A", to: service)
            Fixture.Sources.shared.excluded = excluded
            copy("Hidden text", to: service,
                 mark: excluded ? nil : "org.nspasteboard.ConcealedType")
            Fixture.Sources.shared.excluded = false
            copy("A", to: service)
            suite.expect(service.entries.map(\.text) == ["A"] && notices == 2,
                         "an ignored or concealed write does not prove a temporary restore")
        }

        let credential = "export GITHUB_TOKEN=exampleCredential"
        for precedingWrite in ["repeated", "ordinary", "transient"] {
            let service = start()
            copy(credential, to: service)
            switch precedingWrite {
            case "repeated":
                // Two writes between polls are still ordinary copies.
                board.clearContents()
                board.setString(credential, forType: .string)
            case "ordinary":
                copy("Ordinary text", to: service)
            default:
                copy("Temporary text", to: service, mark: transient)
            }
            Fixture.UserDefaults.standard.skipSensitive = true
            copy(credential, to: service)
            suite.expect(service.latestPasteboardEntry == nil
                         && service.entries.count == (precedingWrite == "ordinary" ? 2 : 1),
                         "the sensitive filter blocks a re-copy after a \(precedingWrite) write without removing history")
        }

        for boundary in ["expired", "stopped", "server restarted"] {
            let service = start()
            var notices = 0
            let subscription = service.capturedEntry.sink { _ in notices += 1 }
            defer { subscription.cancel() }
            copy("A", to: service)
            copy("Temporary text", to: service, mark: transient)
            switch boundary {
            case "expired":
                service.pendingRestore?.at = Date().addingTimeInterval(-ClipboardHistoryPasteRestore.window - 1)
            case "stopped":
                service.stop()
                suite.expect(service.pendingRestore == nil, "stopping history clears its pending restore")
                service.isRunning = true
                service.captureState.restart()
                service.captureIfChanged()
            default:
                service.lastChangeCount = Int.max
            }
            copy("A", to: service)
            suite.expect(notices == 2 && service.latestPasteboardEntry?.text == "A",
                         "a restore after history \(boundary) is handled as a fresh copy")
        }

        let stopped = start()
        copy("A", to: stopped)
        Fixture.Lane.shared.defersDelivery = true
        copy("Late copy", to: stopped)
        stopped.stop()
        Fixture.Lane.shared.pending?()
        suite.expect(stopped.entries.map(\.text) == ["A"] && stopped.latestPasteboardEntry == nil,
                     "a delayed capture cannot restore or record content after history stops")

        Fixture.Lane.shared.defersDelivery = false
        defer { Fixture.UserDefaults.standard.includeImages = false }
        let pixels = ScreenshotCanvasSupportTests.image(width: 2, height: 2)
        guard let tiff = NSBitmapImageRep(cgImage: pixels).tiffRepresentation else {
            suite.expect(false, "the private clipboard image fixture encodes as TIFF")
            return
        }
        func writeCells(_ text: String, html: String? = nil) {
            board.clearContents()
            board.setString(text, forType: .string)
            if let html {
                board.setData(Data(html.utf8), forType: .html)
            } else {
                board.setData(Data(text.utf8), forType: .tabularText)
            }
            board.setData(tiff, forType: .tiff)
        }

        for includeImages in [false, true] {
            Fixture.UserDefaults.standard.includeImages = includeImages
            let singleCell = start()
            writeCells(" B1 ", html: "<table><tr><td> B1 </td></tr></table>")
            singleCell.captureIfChanged()
            suite.expect(singleCell.latestPasteboardEntry?.text == " B1 " && singleCell.capturedImageSizes.isEmpty,
                         "a single HTML table cell preserves its contents when image capture is \(includeImages)")
        }

        let largeText = String(repeating: "data\t", count: ClipboardHistoryEditing.maxCharacters / 5 + 1)
        let large = start()
        writeCells(largeText)
        large.captureIfChanged()
        suite.expect(large.entries.isEmpty && large.capturedImageSizes == [CGSize(width: 2, height: 2)],
                     "a grid above the text limit still captures its available picture")
        let filtered = start()
        Fixture.UserDefaults.standard.skipSensitive = true
        writeCells("\texampleTestPass12345!!\t")
        filtered.captureIfChanged()
        suite.expect(filtered.entries.isEmpty && filtered.capturedImageSizes.isEmpty,
                     "filtering sensitive grid text does not save it as a picture")
        writeCells(credential + "\t" + largeText)
        filtered.captureIfChanged()
        suite.expect(filtered.entries.isEmpty && filtered.capturedImageSizes.isEmpty,
                     "an oversized grid containing a credential cannot fall back to a picture with filtering on")

        let file = start()
        let fileURL = URL(fileURLWithPath: "/tmp/report.xlsx")
        let provider = PromisedFileName()
        let fileItem = NSPasteboardItem()
        fileItem.setString(fileURL.absoluteString, forType: .fileURL)
        fileItem.setDataProvider(provider, forTypes: [.string])
        board.clearContents()
        suite.expect(board.writeObjects([fileItem]), "the private clipboard accepts a file with a promised name")
        file.captureIfChanged()
        suite.expect(file.capturedFilePaths == [fileURL.standardizedFileURL.path] && provider.reads == 0,
                     "copying a file captures its URL without requesting its promised plain-text name")

        let wrapper = FileWrapper(regularFileWithContents: tiff)
        wrapper.preferredFilename = "picture.tiff"
        let attachment = NSAttributedString(attachment: NSTextAttachment(fileWrapper: wrapper))
        let rtfd = attachment.rtfd(from: NSRange(location: 0, length: attachment.length), documentAttributes: [:])
        suite.expect(rtfd != nil, "the image fixture encodes as an RTFD attachment")
        for webImage in [false, true] {
            let picture = start()
            board.clearContents()
            board.setData(tiff, forType: .tiff)
            if webImage {
                let url = "https://example.com/picture.png"
                board.setString(url, forType: .URL)
                board.setString(url, forType: .string)
                board.setData(rtfd, forType: .rtfd)
                board.setString("<img src='\(url)'>", forType: .html)
            }
            picture.captureIfChanged()
            suite.expect(picture.entries.isEmpty && picture.capturedImageSizes == [CGSize(width: 2, height: 2)],
                         "a copied picture stays an image with or without browser URL and attachment formats")
        }

        let spreadsheet = start()
        let cells = "\tB1\r\nA2\t"
        writeCells(cells)
        board.setString("B1\r\nA2", forType: .string)
        spreadsheet.captureIfChanged()
        guard let table = spreadsheet.latestPasteboardEntry else {
            suite.expect(false, "the spreadsheet with a TIFF preview enters history as text")
            return
        }
        suite.expect(table.kind == .text && table.text == cells && spreadsheet.capturedImageSizes.isEmpty,
                     "a spreadsheet copy preserves blank edge cells and row separators")
        copy("B1\r\nA2", to: spreadsheet)
        writeCells(cells)
        spreadsheet.captureIfChanged()
        suite.expect(spreadsheet.entries.count == 2 && spreadsheet.latestPasteboardEntry?.id == table.id,
                     "the tabular representation reuses the exact grid without merging a differently shaped copy")
        var restoreNotices = 0
        let restoreSubscription = spreadsheet.capturedEntry.sink { _ in restoreNotices += 1 }
        defer { restoreSubscription.cancel() }
        copy("Temporary text", to: spreadsheet, mark: transient)
        let write = ClipboardHistoryWrite.text(table.text).write(to: board, isExpired: { false })
        suite.expect(write?.succeeded == true && board.string(forType: .string) == cells,
                     "pasting the saved entry writes the original cells and separators to the private clipboard")
        spreadsheet.captureIfChanged()
        suite.expect(spreadsheet.latestPasteboardEntry?.id == table.id && restoreNotices == 0,
                     "restoring only the plain text matches the saved grid without another capture notice")
        spreadsheet.stop()
        spreadsheet.isRunning = true
        spreadsheet.captureState.restart()
        spreadsheet.captureIfChanged()
        suite.expect(spreadsheet.latestPasteboardEntry?.id == table.id,
                     "a fresh baseline recognizes the exact grid previously written as plain text")

        let link = "https://example.org/café"
        writeCells(link)
        spreadsheet.captureIfChanged()
        let linkID = spreadsheet.latestPasteboardEntry?.id
        copy(link, to: spreadsheet)
        suite.expect(linkID != nil && spreadsheet.latestPasteboardEntry?.id == linkID
                     && spreadsheet.latestPasteboardEntry?.text == link,
                     "republishing a URL cell as plain text keeps its literal spelling and identity")

        // 1. HEIC image written solely as public.heic is decoded and normalized to 8-bit PNG.
        let heicRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 160,
            pixelsHigh: 90,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        heicRep.setColor(NSColor(srgbRed: 0.2, green: 0.6, blue: 0.9, alpha: 1), atX: 10, y: 10)
        let heicData = NSMutableData()
        let heicDestination = CGImageDestinationCreateWithData(
            heicData, UTType.heic.identifier as CFString, 1, nil
        )!
        CGImageDestinationAddImage(heicDestination, heicRep.cgImage!, nil)
        let finalizedHeic = CGImageDestinationFinalize(heicDestination)
        suite.expect(finalizedHeic && heicData.length > 0, "the HEIC test fixture encodes")
        let heicCapture = start()
        board.clearContents()
        board.setData(heicData as Data, forType: ClipboardHistoryImageSupport.heicPasteboardType)
        heicCapture.captureIfChanged()
        suite.expect(heicCapture.capturedImageSizes == [CGSize(width: 160, height: 90)],
                     "an image written as public.heic enters clipboard history")

        // 2. Full-screen 16-bit RGBA TIFF (3600x2338, > 64 MiB raw) enters history and downconverts to 8-bit PNG.
        let deepScreenRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 3600,
            pixelsHigh: 2338,
            bitsPerSample: 16,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        let deepScreenTIFF = deepScreenRep.tiffRepresentation!
        suite.expect(deepScreenTIFF.count > 64 * 1024 * 1024,
                     "full-screen 16-bit TIFF exceeds legacy 64 MiB limit")
        let deepScreenCapture = start()
        board.clearContents()
        board.setData(deepScreenTIFF, forType: .tiff)
        deepScreenCapture.captureIfChanged()
        let normalizedTIFF = ClipboardHistoryImageSupport.pngImage(
            from: board,
            maxImageBytes: 16 * 1024 * 1024,
            maxRawImageBytes: 160 * 1024 * 1024
        )
        let normalizedTIFFBits = normalizedTIFF.flatMap {
            CGImageSourceCreateWithData($0.data as CFData, nil).flatMap {
                CGImageSourceCreateImageAtIndex($0, 0, nil)
            }
        }?.bitsPerComponent
        suite.expect(deepScreenCapture.capturedImageSizes == [CGSize(width: 3600, height: 2338)]
                     && normalizedTIFF?.width == 3600
                     && normalizedTIFF?.height == 2338
                     && normalizedTIFFBits == 8
                     && (normalizedTIFF?.data.count ?? Int.max) < 16 * 1024 * 1024,
                     "full-screen 16-bit TIFF (> 64 MiB) is captured and normalized to an 8-bit PNG under 16 MiB")

        // 3. Oversized 16-bit Display P3 PNG automatically downconverts to an 8-bit PNG within maxImageBytes.
        let displayP3 = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        var p3Pixels = [UInt16](repeating: 0, count: 640 * 360 * 4)
        var seed: UInt64 = 0x123456789abcdef0
        for index in 0..<(640 * 360) {
            seed &+= 0x9e3779b97f4a7c15
            var z = seed
            z = (z ^ (z >> 30)) &* 0xbf58476d1ce4e5b9
            z = (z ^ (z >> 27)) &* 0x94d049bb133111eb
            z = z ^ (z >> 31)
            let offset = index * 4
            p3Pixels[offset] = UInt16(truncatingIfNeeded: z)
            p3Pixels[offset + 1] = UInt16(truncatingIfNeeded: z >> 16)
            p3Pixels[offset + 2] = UInt16(truncatingIfNeeded: z >> 32)
            p3Pixels[offset + 3] = 0xffff
        }
        let p3Data = p3Pixels.withUnsafeBytes { Data($0) }
        let p3Provider = CGDataProvider(data: p3Data as CFData)!
        let p316BitImage = CGImage(
            width: 640,
            height: 360,
            bitsPerComponent: 16,
            bitsPerPixel: 64,
            bytesPerRow: 640 * 8,
            space: displayP3,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
            provider: p3Provider,
            decode: nil,
            shouldInterpolate: true,
            intent: .defaultIntent
        )!
        let p316BitPNG = NSMutableData()
        let p3Dest = CGImageDestinationCreateWithData(p316BitPNG, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(p3Dest, p316BitImage, nil)
        suite.expect(CGImageDestinationFinalize(p3Dest), "the 16-bit Display P3 PNG fixture encodes")
        board.clearContents()
        board.setData(p316BitPNG as Data, forType: .png)
        // Measure the 8-bit size threshold first, then enforce a strict maxImageBytes smaller than the 16-bit PNG.
        let threshold = p316BitPNG.length - 1
        let downconvertedPNG = ClipboardHistoryImageSupport.pngImage(
            from: board,
            maxImageBytes: threshold,
            maxRawImageBytes: 160 * 1024 * 1024
        )
        let downconvertedBits = downconvertedPNG.flatMap {
            CGImageSourceCreateWithData($0.data as CFData, nil).flatMap {
                CGImageSourceCreateImageAtIndex($0, 0, nil)
            }
        }?.bitsPerComponent
        suite.expect(downconvertedPNG?.width == 640
                     && downconvertedPNG?.height == 360
                     && downconvertedBits == 8
                     && (downconvertedPNG?.data.count ?? Int.max) <= threshold,
                     "oversized 16-bit Display P3 PNG downconverts to an 8-bit PNG below maxImageBytes")

    }
}
