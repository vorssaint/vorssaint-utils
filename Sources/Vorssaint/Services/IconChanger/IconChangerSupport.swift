// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation

/// Pure models, bundle inspection, and macOS icon normalization for Icon Changer.
enum IconChangerSupport {
    static let customIconFilename = "Icon\r"
    static let hasCustomIconFlagMask: UInt16 = 0x0400
    static let defaultIconPixelSize = 512
    /// Apple macOS Big Sur+ icon body inset (~8.8% each side => 82.4% icon body).
    static let macOSIconInsetRatio: CGFloat = 0.088
    static let macOSIconCornerRatio: CGFloat = 0.2237
    static let minStandardFillRatio: CGFloat = 0.74
    static let maxStandardFillRatio: CGFloat = 0.94

    struct IconRule: Codable, Identifiable, Equatable, Sendable {
        var id = UUID()
        var bundleID: String?
        var appName: String
        var appPath: String
        var companionPaths: [String] = []
        var iconFileName: String
        var roundCorners = false
        var appliedBundleVersion: String?
        var appliedIconInode: UInt64?
        var reapplyCount = 0

        var allPaths: [String] { [appPath] + companionPaths }
    }

    enum RuleStatus: Equatable, Sendable {
        case active, needsReapply, appMissing, systemProtected, permissionDenied, iconFileMissing
    }

    enum AppValidationError: Error, Equatable, Sendable { case notAnApp, systemProtected }

    struct BundleMetadata: Equatable, Sendable {
        let bundleID: String?
        let appName: String
        let appPath: String
        let version: String?
        var isMacCatalyst = false
    }

    // MARK: - Path & bundle checks

    static func normalizedPath(_ path: String) -> String {
        if path.hasPrefix("/"), path.count > 1, !path.hasSuffix("/"),
           !path.contains("//"), !path.contains("/.") {
            return path
        }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private static func parentDirectory(of normalizedPath: String) -> String {
        guard let slash = normalizedPath.lastIndex(of: "/") else { return "" }
        return slash == normalizedPath.startIndex ? "/" : String(normalizedPath[..<slash])
    }

    static func isSystemProtectedPath(_ path: String) -> Bool {
        let clean = normalizedPath(path)
        return clean == "/System" || clean.hasPrefix("/System/")
    }

    static func isInTrash(_ path: String) -> Bool {
        let clean = normalizedPath(path)
        return clean.contains("/.Trash/") || clean.hasSuffix("/.Trash")
            || clean.contains("/.Trashes/") || clean.hasSuffix("/.Trashes")
    }

    static func isMacCatalystInfo(_ info: [String: Any]?) -> Bool {
        (info?["UIDeviceFamily"] as? [Any])?.contains { ($0 as? NSNumber)?.intValue == 6 || ($0 as? String) == "6" } ?? false
    }

    static func validateAppBundle(at url: URL, fileManager: FileManager = .default) -> Result<BundleMetadata, AppValidationError> {
        let standardized = url.standardizedFileURL
        let path = standardized.path
        if isSystemProtectedPath(path) || isSystemProtectedPath(standardized.resolvingSymlinksInPath().path) {
            return .failure(.systemProtected)
        }
        var isDir: ObjCBool = false
        let infoURL = standardized.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        guard !isInTrash(path), standardized.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
              fileManager.fileExists(atPath: infoURL.path) else { return .failure(.notAnApp) }

        let info = NSDictionary(contentsOf: infoURL) as? [String: Any]
        let rawID = (info?["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = fileManager.displayName(atPath: path).trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = standardized.deletingPathExtension().lastPathComponent }
        if name.lowercased().hasSuffix(".app") { name.removeLast(4) }
        return .success(BundleMetadata(
            bundleID: rawID?.isEmpty == false ? rawID : nil,
            appName: name,
            appPath: path,
            version: bundleVersionString(from: info),
            isMacCatalyst: isMacCatalystInfo(info)
        ))
    }

    /// Companion `.app` bundles sharing the same bundle ID (e.g. Discord Phoenix).
    static func companionAppURLs(bundleID: String?, primaryPath: String, runningBundleURLs: [URL],
                                 recordedCompanionPaths: [String] = [], fileManager: FileManager = .default) -> [URL] {
        guard let bundleID, !bundleID.isEmpty else { return [] }
        var seen: Set<String> = [normalizedPath(primaryPath)]
        let candidates = runningBundleURLs + recordedCompanionPaths.map { URL(fileURLWithPath: $0, isDirectory: true) }
        return candidates.compactMap { candidate -> URL? in
            guard seen.insert(candidate.standardizedFileURL.path).inserted,
                  case .success(let meta) = validateAppBundle(at: candidate, fileManager: fileManager),
                  meta.bundleID == bundleID else { return nil }
            return URL(fileURLWithPath: meta.appPath, isDirectory: true)
        }.sorted { $0.path < $1.path }
    }

    static func bundleVersionString(from info: [String: Any]?) -> String? {
        let short = (info?["CFBundleShortVersionString"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let build = (info?["CFBundleVersion"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        switch (short?.isEmpty == false ? short : nil, build?.isEmpty == false ? build : nil) {
        case let (s?, b?) where s != b: return "\(s) (\(b))"
        case let (s?, _): return s
        case let (nil, b?): return b
        case (nil, nil): return nil
        }
    }

    // MARK: - Custom icon inspection

    static func customIconFileURL(for appURL: URL) -> URL {
        appURL.appendingPathComponent(customIconFilename, isDirectory: false)
    }

    static func hasCustomIconFlag(at appURL: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        guard getxattr(appURL.path, "com.apple.FinderInfo", &info, info.count, 0, 0) >= 10 else { return false }
        return (((UInt16(info[8]) << 8) | UInt16(info[9])) & hasCustomIconFlagMask) != 0
    }

    static func hasCustomIconResourceFork(at appURL: URL) -> Bool {
        getxattr(customIconFileURL(for: appURL).path, "com.apple.ResourceFork", nil, 0, 0, 0) > 0
    }

    static func iconFileInode(at appURL: URL) -> UInt64? {
        var st = stat()
        return lstat(customIconFileURL(for: appURL).path, &st) == 0 ? st.st_ino : nil
    }

    /// Checks Finder flag, `Icon\r` resource fork, optional inode, and optional bundle version.
    /// Pass `currentVersion` when `Info.plist` was already parsed to avoid a duplicate disk read.
    static func hasIntactCustomIcon(at appURL: URL, expectedInode: UInt64?, expectedVersion: String?,
                                    currentVersion: String? = nil) -> Bool {
        guard hasCustomIconFlag(at: appURL), hasCustomIconResourceFork(at: appURL) else { return false }
        if let expectedInode, iconFileInode(at: appURL) != expectedInode { return false }
        if let expectedVersion {
            let actual = currentVersion ?? bundleVersionString(
                from: NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
            )
            if let actual, actual != expectedVersion { return false }
        }
        return true
    }

    static func dockIconCacheURL() -> URL? {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        let len = confstr(_CS_DARWIN_USER_CACHE_DIR, &buf, buf.count)
        guard len > 0, len < buf.count else { return nil }
        let dir = String(cString: buf)
        return dir.isEmpty ? nil : URL(fileURLWithPath: dir, isDirectory: true).appendingPathComponent("com.apple.dock.iconcache")
    }

    // MARK: - Watcher path matching & persistence

    static func watchedParentDirectories(for rules: [IconRule],
                                         home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                         fileManager: FileManager = .default) -> [String] {
        var dirs: Set<String> = ["/Applications", home.appendingPathComponent("Applications", isDirectory: true).standardizedFileURL.path]
        for path in rules.flatMap(\.allPaths) {
            let parent = parentDirectory(of: normalizedPath(path))
            if !parent.isEmpty && !isSystemProtectedPath(parent) && !isInTrash(parent) { dirs.insert(parent) }
        }
        return dirs.filter {
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: $0, isDirectory: &isDir) && isDir.boolValue
        }.sorted()
    }

    static func matchingRules(forEventPath eventPath: String, rules: [IconRule]) -> [IconRule] {
        let cleanEvent = normalizedPath(eventPath)
        return rules.filter { rule in
            rule.allPaths.contains { rawPath in
                let appPath = normalizedPath(rawPath)
                return cleanEvent == appPath || cleanEvent.hasPrefix(appPath + "/")
                    || cleanEvent == parentDirectory(of: appPath)
            }
        }
    }

    static func encodeRules(_ rules: [IconRule]) -> String {
        (try? JSONEncoder().encode(rules)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    static func decodeRules(_ json: String?) -> [IconRule] {
        guard let data = json?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([IconRule].self, from: data)) ?? []
    }

    static func findExistingRuleIndex(in rules: [IconRule], bundleID: String?, appPath: String) -> Int? {
        if let bundleID, !bundleID.isEmpty, let idx = rules.firstIndex(where: { $0.bundleID == bundleID }) { return idx }
        let cleanPath = normalizedPath(appPath)
        return rules.firstIndex { normalizedPath($0.appPath) == cleanPath }
    }

    // MARK: - Icon image loading & normalization

    static func loadSourceImage(from url: URL) -> NSImage? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let clean = url.standardizedFileURL
        let image: NSImage? = clean.pathExtension.lowercased() == "app"
            ? (FileManager.default.fileExists(atPath: clean.path) ? NSWorkspace.shared.icon(forFile: clean.path) : nil)
            : NSImage(contentsOf: clean)
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
        return image
    }

    /// Tight pixel bounding box (top-left origin) of visible pixels whose alpha > `alphaThreshold`.
    static func trimmedVisibleBounds(of rep: NSBitmapImageRep, alphaThreshold: UInt8 = 16) -> CGRect? {
        let w = rep.pixelsWide, h = rep.pixelsHigh
        guard w > 0, h > 0, let data = rep.bitmapData,
              rep.bitsPerSample == 8, rep.samplesPerPixel == 4, !rep.isPlanar else { return nil }
        let bpr = rep.bytesPerRow, alphaOffset = rep.bitmapFormat.contains(.alphaFirst) ? 0 : 3
        func rowVisible(_ y: Int) -> Bool {
            let row = y * bpr + alphaOffset
            return (0..<w).contains { data[row + $0 * 4] > alphaThreshold }
        }
        guard let minY = (0..<h).first(where: rowVisible),
              let maxY = (minY..<h).reversed().first(where: rowVisible) else { return nil }
        var minX = w - 1, maxX = 0
        for y in minY...maxY {
            let row = y * bpr + alphaOffset
            for x in 0..<minX where data[row + x * 4] > alphaThreshold { minX = x; break }
            for x in stride(from: w - 1, through: maxX + 1, by: -1) where data[row + x * 4] > alphaThreshold {
                maxX = x; break
            }
            if minX == 0 && maxX == w - 1 { break }
        }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    static func visibleFillRatio(of image: NSImage, sampleSize: Int = 256) -> CGFloat? {
        guard let rep = renderSquareBitmap(from: image, pixelSize: sampleSize),
              let bounds = trimmedVisibleBounds(of: rep) else { return nil }
        return max(bounds.width, bounds.height) / CGFloat(sampleSize)
    }

    static func needsScaleHealing(image: NSImage) -> Bool {
        visibleFillRatio(of: image).map { $0 < minStandardFillRatio } ?? false
    }

    /// Renders `image` into a square RGBA bitmap normalized to Apple's macOS icon grid (~82.4% body).
    static func prepareIconBitmap(from image: NSImage, roundCorners: Bool = false,
                                  pixelSize: Int = defaultIconPixelSize) -> NSBitmapImageRep? {
        let side = max(64, pixelSize)
        guard let sourceRep = renderSquareBitmap(from: image, pixelSize: side) else { return nil }
        let bounds = trimmedVisibleBounds(of: sourceRep)
        let fillRatio = bounds.map { max($0.width, $0.height) / CGFloat(side) } ?? 1.0

        if !roundCorners && fillRatio >= minStandardFillRatio && fillRatio <= maxStandardFillRatio {
            return sourceRep
        }

        let trimmed = bounds.flatMap { sourceRep.cgImage?.cropping(to: $0) }.map {
            NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height))
        } ?? image
        return makeBitmap(side: side) { canvas in
            let inset = round(CGFloat(side) * macOSIconInsetRatio)
            let body = canvas.insetBy(dx: inset, dy: inset)
            if roundCorners {
                let radius = body.width * macOSIconCornerRatio
                NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius).addClip()
            }
            trimmed.draw(in: aspectRect(sourceSize: trimmed.size, in: body, fill: roundCorners),
                         from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    static func prepareIconPNGData(from image: NSImage, roundCorners: Bool = false,
                                   pixelSize: Int = defaultIconPixelSize) -> Data? {
        prepareIconBitmap(from: image, roundCorners: roundCorners, pixelSize: pixelSize)?
            .representation(using: .png, properties: [:])
    }

    /// Multi-resolution `NSImage` (512..16 px) for crisp Retina `icns` resource forks.
    /// Reuses `rep512` directly when already 512×512 to avoid a redundant full-size redraw.
    static func multiResolutionIconImage(from rep512: NSBitmapImageRep) -> NSImage {
        let base = NSImage(size: NSSize(width: rep512.pixelsWide, height: rep512.pixelsHigh))
        rep512.size = base.size
        base.addRepresentation(rep512)
        let composite = NSImage(size: NSSize(width: 512, height: 512))
        for side in [512, 256, 128, 64, 32, 16] {
            if side == rep512.pixelsWide && side == rep512.pixelsHigh {
                composite.addRepresentation(rep512)
            } else if let rep = renderSquareBitmap(from: base, pixelSize: side) {
                composite.addRepresentation(rep)
            }
        }
        return composite.representations.isEmpty ? base : composite
    }

    static func multiResolutionIconImage(from pngData: Data) -> NSImage? {
        if let rep = NSBitmapImageRep(data: pngData) {
            return multiResolutionIconImage(from: rep)
        }
        guard let base = NSImage(data: pngData) else { return nil }
        let composite = NSImage(size: NSSize(width: 512, height: 512))
        for side in [512, 256, 128, 64, 32, 16] {
            if let rep = renderSquareBitmap(from: base, pixelSize: side) { composite.addRepresentation(rep) }
        }
        return composite.representations.isEmpty ? base : composite
    }

    /// Lightweight Retina thumbnail (`128×128`) for in-memory row previews (16× less RAM than 512×512).
    static func thumbnailImage(from image: NSImage, pixelSize: Int = 128) -> NSImage {
        guard let rep = renderSquareBitmap(from: image, pixelSize: pixelSize) else { return image }
        let thumb = NSImage(size: NSSize(width: pixelSize, height: pixelSize))
        thumb.addRepresentation(rep)
        return thumb
    }

    private static func renderSquareBitmap(from image: NSImage, pixelSize: Int) -> NSBitmapImageRep? {
        makeBitmap(side: pixelSize) { canvas in
            image.draw(in: aspectRect(sourceSize: image.size, in: canvas, fill: false),
                       from: .zero, operation: .sourceOver, fraction: 1.0)
        }
    }

    private static func makeBitmap(side: Int, draw: (NSRect) -> Void) -> NSBitmapImageRep? {
        let s = max(1, side)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: s, height: s)
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        ctx.shouldAntialias = true
        let canvas = NSRect(x: 0, y: 0, width: s, height: s)
        NSColor.clear.setFill()
        canvas.fill(using: .copy)
        draw(canvas)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func aspectRect(sourceSize: NSSize, in bounds: NSRect, fill: Bool) -> NSRect {
        guard sourceSize.width > 0, sourceSize.height > 0 else { return bounds }
        let scale = fill ? max(bounds.width / sourceSize.width, bounds.height / sourceSize.height)
                         : min(bounds.width / sourceSize.width, bounds.height / sourceSize.height)
        let w = sourceSize.width * scale, h = sourceSize.height * scale
        return NSRect(x: bounds.midX - w / 2, y: bounds.midY - h / 2, width: w, height: h)
    }
}

extension IconChangerSupport.IconRule {
    /// Decodes rules saved by earlier builds lacking `companionPaths` or carrying extra legacy keys.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        bundleID = try c.decodeIfPresent(String.self, forKey: .bundleID)
        appName = try c.decode(String.self, forKey: .appName)
        appPath = try c.decode(String.self, forKey: .appPath)
        companionPaths = try c.decodeIfPresent([String].self, forKey: .companionPaths) ?? []
        iconFileName = try c.decode(String.self, forKey: .iconFileName)
        roundCorners = try c.decodeIfPresent(Bool.self, forKey: .roundCorners) ?? false
        appliedBundleVersion = try c.decodeIfPresent(String.self, forKey: .appliedBundleVersion)
        appliedIconInode = try c.decodeIfPresent(UInt64.self, forKey: .appliedIconInode)
        reapplyCount = try c.decodeIfPresent(Int.self, forKey: .reapplyCount) ?? 0
    }
}
