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
        var restorePending = false
        var reapplyCount = 0
        var allPaths: [String] { [appPath] + companionPaths }
    }

    enum RuleStatus: Equatable, Sendable { case active, needsReapply, appMissing, systemProtected, writeFailed, iconFileMissing }
    enum AppValidationError: Error, Equatable, Sendable { case notAnApp, systemProtected }

    struct BundleMetadata: Equatable, Sendable {
        let bundleID: String?
        let appName: String
        let appPath: String
        let version: String?
        var isMacCatalyst = false
        var hasDockTilePlugIn = false
    }

    // MARK: - Path & bundle checks

    static func normalizedPath(_ path: String) -> String {
        if path.hasPrefix("/"), path.count > 1, !path.hasSuffix("/"), !path.contains("//"), !path.contains("/.") { return path }
        return URL(fileURLWithPath: path).standardizedFileURL.path
    }

    private static func parentDir(_ normalized: String) -> String {
        guard let slash = normalized.lastIndex(of: "/") else { return "" }
        return slash == normalized.startIndex ? "/" : String(normalized[..<slash])
    }

    static func isSystemProtectedPath(_ path: String) -> Bool {
        let p = normalizedPath(path); return p == "/System" || p.hasPrefix("/System/")
    }

    static func isInTrash(_ path: String) -> Bool {
        let p = normalizedPath(path)
        return p.contains("/.Trash/") || p.hasSuffix("/.Trash") || p.contains("/.Trashes/") || p.hasSuffix("/.Trashes")
    }

    static func isMacCatalystInfo(_ info: [String: Any]?) -> Bool {
        (info?["UIDeviceFamily"] as? [Any])?.contains { ($0 as? NSNumber)?.intValue == 6 || ($0 as? String) == "6" } ?? false
    }

    static func validateAppBundle(at url: URL, fileManager: FileManager = .default) -> Result<BundleMetadata, AppValidationError> {
        let std = url.standardizedFileURL, path = std.path
        let resolvedPath = std.resolvingSymlinksInPath().path
        if isSystemProtectedPath(path) || isSystemProtectedPath(resolvedPath) { return .failure(.systemProtected) }
        var isDir: ObjCBool = false
        let infoURL = std.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        guard !isInTrash(path), !isInTrash(resolvedPath), std.pathExtension.lowercased() == "app",
              fileManager.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue,
              let info = NSDictionary(contentsOf: infoURL) as? [String: Any] else { return .failure(.notAnApp) }

        let rawID = (info["CFBundleIdentifier"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = fileManager.displayName(atPath: path).trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { name = std.deletingPathExtension().lastPathComponent }
        if name.lowercased().hasSuffix(".app") { name.removeLast(4) }
        let hasDockPlugIn = (info["NSDockTilePlugIn"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
        return .success(BundleMetadata(
            bundleID: rawID?.isEmpty == false ? rawID : nil, appName: name, appPath: path,
            version: bundleVersionString(from: info), isMacCatalyst: isMacCatalystInfo(info),
            hasDockTilePlugIn: hasDockPlugIn
        ))
    }

    enum ResolvedApp {
        case found(URL, BundleMetadata)
        case unavailable(RuleStatus)
    }

    /// Paths are hints. Updates can move an app or leave a different app in its place.
    static func resolveApp(for rule: IconRule, locate: (String) -> URL?) -> ResolvedApp {
        var blocked = false
        func match(_ url: URL) -> ResolvedApp? {
            switch validateAppBundle(at: url) {
            case .success(let meta):
                guard meta.bundleID == rule.bundleID else { return nil }
                return .found(url, meta)
            case .failure(.systemProtected): blocked = true
            case .failure(.notAnApp): break
            }
            return nil
        }
        if let result = match(URL(fileURLWithPath: rule.appPath, isDirectory: true)) { return result }
        if let id = rule.bundleID, let moved = locate(id), let result = match(moved) { return result }
        return .unavailable(blocked ? .systemProtected : .appMissing)
    }

    /// Keep the rule and its PNG until every write succeeds. An absent primary
    /// may just be on a disconnected disk.
    static func restore(_ rule: IconRule, running: [URL], locate: (String) -> URL?,
                        clear: (URL, String?) -> Bool) -> RuleStatus? {
        switch resolveApp(for: rule, locate: locate) {
        case .unavailable(let reason): return reason
        case .found(let url, let meta):
            let companions = companionAppURLs(bundleID: meta.bundleID, primaryPath: meta.appPath,
                                               runningBundleURLs: running, recordedCompanionPaths: rule.companionPaths)
            for target in companions + [url] {
                guard clear(target, meta.bundleID) else { return .writeFailed }
            }
            return nil
        }
    }

    /// Best-effort restoration of every custom icon rule during a full uninstall,
    /// continuing past missing or protected bundles so every reachable app is restored.
    static func restoreAll(_ rules: [IconRule],
                           runningFor: (IconRule) -> [URL],
                           locate: (String) -> URL?,
                           clear: (URL, String?) -> Bool) -> (attempted: Int, restored: Int) {
        var restored = 0
        for rule in rules {
            if restore(rule, running: runningFor(rule), locate: locate, clear: clear) == nil {
                restored += 1
            }
        }
        return (rules.count, restored)
    }

    /// Companion `.app` bundles sharing the same bundle ID (e.g. Discord Phoenix).
    static func companionAppURLs(bundleID: String?, primaryPath: String, runningBundleURLs: [URL],
                                 recordedCompanionPaths: [String] = [], fileManager: FileManager = .default) -> [URL] {
        guard let bundleID, !bundleID.isEmpty else { return [] }
        var seen: Set<String> = [normalizedPath(primaryPath)]
        return (runningBundleURLs + recordedCompanionPaths.map { URL(fileURLWithPath: $0, isDirectory: true) })
            .compactMap { url -> URL? in
                guard seen.insert(url.standardizedFileURL.path).inserted,
                      case .success(let meta) = validateAppBundle(at: url, fileManager: fileManager),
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

    static func hasCustomIconFlag(at appURL: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        guard getxattr(appURL.path, "com.apple.FinderInfo", &info, info.count, 0, 0) >= 10 else { return false }
        return (((UInt16(info[8]) << 8) | UInt16(info[9])) & hasCustomIconFlagMask) != 0
    }

    static func hasCustomIconResourceFork(at appURL: URL) -> Bool {
        getxattr(appURL.appendingPathComponent(customIconFilename).path, "com.apple.ResourceFork", nil, 0, 0, 0) > 0
    }

    static func iconFileInode(at appURL: URL) -> UInt64? {
        var st = stat()
        return lstat(appURL.appendingPathComponent(customIconFilename).path, &st) == 0 ? st.st_ino : nil
    }

    static func hasIntactCustomIcon(at appURL: URL, expectedInode: UInt64?, expectedVersion: String?,
                                    currentVersion: String? = nil) -> Bool {
        guard hasCustomIconFlag(at: appURL), hasCustomIconResourceFork(at: appURL) else { return false }
        if let expectedInode, iconFileInode(at: appURL) != expectedInode { return false }
        if let expectedVersion,
           let actual = currentVersion ?? bundleVersionString(from: NSDictionary(contentsOf: appURL.appendingPathComponent("Contents/Info.plist")) as? [String: Any]),
           actual != expectedVersion { return false }
        return true
    }

    private static func darwinUserCacheDirectoryURL() -> URL? {
        var buf = [CChar](repeating: 0, count: Int(PATH_MAX))
        let len = confstr(_CS_DARWIN_USER_CACHE_DIR, &buf, buf.count)
        guard len > 0, len < buf.count else { return nil }
        let dir = String(cString: buf)
        return dir.isEmpty ? nil : URL(fileURLWithPath: dir, isDirectory: true)
    }

    static func dockIconCacheURL() -> URL? {
        darwinUserCacheDirectoryURL()?.appendingPathComponent("com.apple.dock.iconcache", isDirectory: false)
    }

    static func iconServicesCacheDirectoryURL() -> URL? {
        darwinUserCacheDirectoryURL()?.appendingPathComponent("com.apple.iconservices", isDirectory: true)
    }

    // MARK: - Watcher path matching & persistence

    static func watchedParentDirectories(for rules: [IconRule],
                                         home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                         fileManager: FileManager = .default) -> [String] {
        var dirs: Set<String> = ["/Applications", home.appendingPathComponent("Applications", isDirectory: true).standardizedFileURL.path]
        for path in rules.flatMap(\.allPaths) {
            let parent = parentDir(normalizedPath(path))
            if !parent.isEmpty && !isSystemProtectedPath(parent) && !isInTrash(parent) { dirs.insert(parent) }
        }
        return dirs.filter { var d: ObjCBool = false; return fileManager.fileExists(atPath: $0, isDirectory: &d) && d.boolValue }.sorted()
    }

    static func matchingRules(forEventPath eventPath: String, rules: [IconRule]) -> [IconRule] {
        let clean = normalizedPath(eventPath)
        return rules.filter { rule in
            rule.allPaths.contains { raw in
                let p = normalizedPath(raw)
                return clean == p || clean.hasPrefix(p + "/") || clean == parentDir(p)
            }
        }
    }

    static func encodeRules(_ rules: [IconRule]) -> String {
        (try? JSONEncoder().encode(rules)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
    }

    static func decodeRules(_ json: String?) -> [IconRule] {
        guard let data = json?.data(using: .utf8),
              let rules = try? JSONDecoder().decode([IconRule].self, from: data) else { return [] }
        // Only a local PNG name may be appended to the storage directory for writes and removal.
        return rules.filter { rule in
            let name = rule.iconFileName
            return name.hasSuffix(".png") && !name.contains("/") && !name.contains("\0")
        }
    }

    static func findExistingRuleIndex(in rules: [IconRule], bundleID: String?, appPath: String) -> Int? {
        if let bundleID, !bundleID.isEmpty { return rules.firstIndex { $0.bundleID == bundleID } }
        let clean = normalizedPath(appPath)
        return rules.firstIndex { $0.bundleID == nil && normalizedPath($0.appPath) == clean }
    }

    // MARK: - Icon image loading & normalization

    static func loadSourceImage(from url: URL) -> NSImage? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let clean = url.standardizedFileURL
        let img = clean.pathExtension.lowercased() == "app"
            ? (FileManager.default.fileExists(atPath: clean.path) ? NSWorkspace.shared.icon(forFile: clean.path) : nil)
            : NSImage(contentsOf: clean)
        return img.flatMap { $0.size.width > 0 && $0.size.height > 0 ? $0 : nil }
    }

    static func image(from rep: NSBitmapImageRep) -> NSImage {
        let size = NSSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        rep.size = size
        let img = NSImage(size: size)
        img.addRepresentation(rep)
        return img
    }

    static func trimmedVisibleBounds(of rep: NSBitmapImageRep, alphaThreshold: UInt8 = 16) -> CGRect? {
        let w = rep.pixelsWide, h = rep.pixelsHigh
        guard w > 0, h > 0, let data = rep.bitmapData,
              rep.bitsPerSample == 8, rep.samplesPerPixel == 4, !rep.isPlanar else { return nil }
        let bpr = rep.bytesPerRow, alphaOff = rep.bitmapFormat.contains(.alphaFirst) ? 0 : 3
        func rowVisible(_ y: Int) -> Bool {
            let row = y * bpr + alphaOff
            return (0..<w).contains { data[row + $0 * 4] > alphaThreshold }
        }
        guard let minY = (0..<h).first(where: rowVisible),
              let maxY = (minY..<h).reversed().first(where: rowVisible) else { return nil }
        var minX = w - 1, maxX = 0
        for y in minY...maxY {
            let row = y * bpr + alphaOff
            for x in 0..<minX where data[row + x * 4] > alphaThreshold { minX = x; break }
            for x in stride(from: w - 1, through: maxX + 1, by: -1) where data[row + x * 4] > alphaThreshold { maxX = x; break }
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
        let fill = bounds.map { max($0.width, $0.height) / CGFloat(side) } ?? 1.0
        if !roundCorners && fill >= minStandardFillRatio && fill <= maxStandardFillRatio { return sourceRep }

        let trimmed = bounds.flatMap { sourceRep.cgImage?.cropping(to: $0) }.map {
            NSImage(cgImage: $0, size: NSSize(width: $0.width, height: $0.height))
        } ?? image
        return makeBitmap(side: side) { canvas in
            let inset = round(CGFloat(side) * macOSIconInsetRatio)
            let body = canvas.insetBy(dx: inset, dy: inset)
            if roundCorners {
                NSBezierPath(roundedRect: body, xRadius: body.width * macOSIconCornerRatio,
                             yRadius: body.width * macOSIconCornerRatio).addClip()
            }
            trimmed.draw(in: aspectRect(trimmed.size, in: body, fill: roundCorners), from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    static func prepareIconPNGData(from image: NSImage, roundCorners: Bool = false,
                                   pixelSize: Int = defaultIconPixelSize) -> Data? {
        prepareIconBitmap(from: image, roundCorners: roundCorners, pixelSize: pixelSize)?.representation(using: .png, properties: [:])
    }

    /// Progressive mipmap pyramid (512..16 px) for crisp Retina `icns` resource forks.
    static func multiResolutionIconImage(from rep512: NSBitmapImageRep) -> NSImage {
        buildPyramid(base: image(from: rep512), existing512: rep512)
    }

    static func multiResolutionIconImage(from pngData: Data) -> NSImage? {
        if let rep = NSBitmapImageRep(data: pngData) { return multiResolutionIconImage(from: rep) }
        return NSImage(data: pngData).map { buildPyramid(base: $0, existing512: nil) }
    }

    private static func buildPyramid(base: NSImage, existing512: NSBitmapImageRep?) -> NSImage {
        let composite = NSImage(size: NSSize(width: 512, height: 512))
        var current = base
        for side in [512, 256, 128, 64, 32, 16] {
            let rep: NSBitmapImageRep? = (side == 512 && existing512?.pixelsWide == 512 && existing512?.pixelsHigh == 512)
                ? existing512 : renderSquareBitmap(from: current, pixelSize: side)
            if let rep { composite.addRepresentation(rep); current = image(from: rep) }
        }
        return composite.representations.isEmpty ? base : composite
    }

    static func thumbnailImage(from image: NSImage, pixelSize: Int = 128) -> NSImage {
        renderSquareBitmap(from: image, pixelSize: pixelSize).map(Self.image(from:)) ?? image
    }

    private static func renderSquareBitmap(from image: NSImage, pixelSize: Int) -> NSBitmapImageRep? {
        makeBitmap(side: pixelSize) { image.draw(in: aspectRect(image.size, in: $0, fill: false), from: .zero, operation: .sourceOver, fraction: 1) }
    }

    private static func makeBitmap(side: Int, draw: (NSRect) -> Void) -> NSBitmapImageRep? {
        let s = max(1, side)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: s, pixelsHigh: s, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        rep.size = NSSize(width: s, height: s)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high; ctx.shouldAntialias = true
        let canvas = NSRect(x: 0, y: 0, width: s, height: s)
        NSColor.clear.setFill(); canvas.fill(using: .copy)
        draw(canvas)
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func aspectRect(_ src: NSSize, in bounds: NSRect, fill: Bool) -> NSRect {
        guard src.width > 0, src.height > 0 else { return bounds }
        let scale = fill ? max(bounds.width / src.width, bounds.height / src.height) : min(bounds.width / src.width, bounds.height / src.height)
        let w = src.width * scale, h = src.height * scale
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
        restorePending = try c.decodeIfPresent(Bool.self, forKey: .restorePending) ?? false
        reapplyCount = try c.decodeIfPresent(Int.self, forKey: .reapplyCount) ?? 0
    }
}
