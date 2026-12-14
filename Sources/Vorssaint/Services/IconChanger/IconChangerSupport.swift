// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Darwin
import Foundation

/// Pure models, inspection rules, and image normalization for Icon Changer.
/// Kept separate from the live service so every persistence and validation
/// decision can be exercised directly in unit tests.
enum IconChangerSupport {
    static let customIconFilename = "Icon\r"
    static let hasCustomIconFlagMask: UInt16 = 0x0400
    static let defaultIconPixelSize = 512

    struct IconRule: Codable, Identifiable, Equatable, Sendable {
        let id: UUID
        var bundleID: String?
        var appName: String
        var appPath: String
        var iconFileName: String
        var roundCorners: Bool
        var appliedBundleVersion: String?
        var appliedIconInode: UInt64?
        var appliedInfoModTime: Double?
        var lastAppliedAt: Date
        var reapplyCount: Int
        var enabled: Bool

        init(id: UUID = UUID(),
             bundleID: String?,
             appName: String,
             appPath: String,
             iconFileName: String,
             roundCorners: Bool = false,
             appliedBundleVersion: String? = nil,
             appliedIconInode: UInt64? = nil,
             appliedInfoModTime: Double? = nil,
             lastAppliedAt: Date = Date(),
             reapplyCount: Int = 0,
             enabled: Bool = true) {
            self.id = id
            self.bundleID = bundleID
            self.appName = appName
            self.appPath = appPath
            self.iconFileName = iconFileName
            self.roundCorners = roundCorners
            self.appliedBundleVersion = appliedBundleVersion
            self.appliedIconInode = appliedIconInode
            self.appliedInfoModTime = appliedInfoModTime
            self.lastAppliedAt = lastAppliedAt
            self.reapplyCount = reapplyCount
            self.enabled = enabled
        }
    }

    enum RuleStatus: Equatable, Sendable {
        case active
        case needsReapply
        case appMissing
        case systemProtected
        case permissionDenied
        case iconFileMissing
    }

    enum AppValidationError: Error, Equatable, Sendable {
        case notAnApp
        case systemProtected
    }

    struct BundleMetadata: Equatable, Sendable {
        let bundleID: String?
        let appName: String
        let appPath: String
        let version: String?
        let infoModTime: Double?
    }

    // MARK: - Path & bundle checks

    static func normalizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    /// Apps on the read-only Signed System Volume cannot hold a custom Icon\r file.
    static func isSystemProtectedPath(_ path: String) -> Bool {
        let clean = normalizedPath(path)
        return clean == "/System" || clean.hasPrefix("/System/")
    }

    static func isInTrash(_ path: String) -> Bool {
        let clean = normalizedPath(path)
        return clean.contains("/.Trash/") || clean.hasSuffix("/.Trash")
            || clean.contains("/.Trashes/") || clean.hasSuffix("/.Trashes")
    }

    static func validateAppBundle(at url: URL, fileManager: FileManager = .default) -> Result<BundleMetadata, AppValidationError> {
        let standardized = url.standardizedFileURL
        let resolved = standardized.resolvingSymlinksInPath()
        let path = standardized.path
        if isSystemProtectedPath(path) || isSystemProtectedPath(resolved.path) {
            return .failure(.systemProtected)
        }
        guard !isInTrash(path) else {
            return .failure(.notAnApp)
        }
        guard standardized.pathExtension.lowercased() == "app" else {
            return .failure(.notAnApp)
        }
        var isDir: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else {
            return .failure(.notAnApp)
        }
        let infoURL = standardized.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        guard fileManager.fileExists(atPath: infoURL.path) else {
            return .failure(.notAnApp)
        }
        let info = NSDictionary(contentsOf: infoURL) as? [String: Any]
        let bundleID = (info?["CFBundleIdentifier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let nonEmptyBundleID = bundleID?.isEmpty == false ? bundleID : nil
        let rawName = fileManager.displayName(atPath: path)
        let appName = displayName(from: rawName, fallbackURL: standardized)
        let version = bundleVersionString(from: info)
        let infoModTime = modificationTimestamp(of: infoURL)
        return .success(BundleMetadata(
            bundleID: nonEmptyBundleID,
            appName: appName,
            appPath: path,
            version: version,
            infoModTime: infoModTime
        ))
    }

    static func displayName(from rawName: String, fallbackURL: URL) -> String {
        var name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            name = fallbackURL.deletingPathExtension().lastPathComponent
        }
        if name.lowercased().hasSuffix(".app") {
            name.removeLast(4)
        }
        return name
    }

    static func bundleVersionString(at appURL: URL) -> String? {
        let infoURL = appURL.appendingPathComponent("Contents/Info.plist", isDirectory: false)
        guard let info = NSDictionary(contentsOf: infoURL) as? [String: Any] else { return nil }
        return bundleVersionString(from: info)
    }

    static func bundleVersionString(from info: [String: Any]?) -> String? {
        guard let info else { return nil }
        let short = (info["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let build = (info["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        switch (short?.isEmpty == false ? short : nil, build?.isEmpty == false ? build : nil) {
        case let (s?, b?) where s != b:
            return "\(s) (\(b))"
        case let (s?, _):
            return s
        case let (nil, b?):
            return b
        case (nil, nil):
            return nil
        }
    }

    static func modificationTimestamp(of url: URL) -> Double? {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return nil }
        return Double(st.st_mtimespec.tv_sec) + Double(st.st_mtimespec.tv_nsec) / 1_000_000_000.0
    }

    // MARK: - Custom icon inspection

    static func customIconFileURL(for appURL: URL) -> URL {
        appURL.appendingPathComponent(customIconFilename, isDirectory: false)
    }

    static func hasCustomIconFlag(at appURL: URL) -> Bool {
        var info = [UInt8](repeating: 0, count: 32)
        let size = getxattr(appURL.path, "com.apple.FinderInfo", &info, info.count, 0, 0)
        guard size >= 10 else { return false }
        let flags = (UInt16(info[8]) << 8) | UInt16(info[9])
        return (flags & hasCustomIconFlagMask) != 0
    }

    static func hasCustomIconResourceFork(at appURL: URL) -> Bool {
        let iconURL = customIconFileURL(for: appURL)
        return getxattr(iconURL.path, "com.apple.ResourceFork", nil, 0, 0, 0) > 0
    }

    static func iconFileInode(at appURL: URL) -> UInt64? {
        let iconURL = customIconFileURL(for: appURL)
        var st = stat()
        guard lstat(iconURL.path, &st) == 0 else { return nil }
        return st.st_ino
    }

    /// True only while the bundle still carries the custom Icon\r resource fork,
    /// its kHasCustomIcon Finder flag, and the same Icon\r inode and bundle version
    /// recorded when Vorssaint last applied it.
    static func hasIntactCustomIcon(at appURL: URL,
                                    expectedInode: UInt64?,
                                    expectedVersion: String?,
                                    fileManager: FileManager = .default) -> Bool {
        let iconURL = customIconFileURL(for: appURL)
        guard fileManager.fileExists(atPath: iconURL.path),
              hasCustomIconFlag(at: appURL),
              hasCustomIconResourceFork(at: appURL)
        else { return false }
        if let expectedInode, iconFileInode(at: appURL) != expectedInode {
            return false
        }
        if let expectedVersion, let currentVersion = bundleVersionString(at: appURL),
           currentVersion != expectedVersion {
            return false
        }
        return true
    }

    // MARK: - Watcher path matching

    static func watchedParentDirectories(for rules: [IconRule],
                                         home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                         fileManager: FileManager = .default) -> [String] {
        var dirs: Set<String> = [
            "/Applications",
            home.appendingPathComponent("Applications", isDirectory: true).standardizedFileURL.path,
        ]
        for rule in rules where rule.enabled {
            let parent = URL(fileURLWithPath: rule.appPath)
                .standardizedFileURL
                .deletingLastPathComponent()
                .path
            if !parent.isEmpty && !isSystemProtectedPath(parent) && !isInTrash(parent) {
                dirs.insert(parent)
            }
        }
        return dirs.filter { dir in
            var isDir: ObjCBool = false
            return fileManager.fileExists(atPath: dir, isDirectory: &isDir) && isDir.boolValue
        }.sorted()
    }

    static func matchingRules(forEventPath eventPath: String, rules: [IconRule]) -> [IconRule] {
        let cleanEvent = normalizedPath(eventPath)
        return rules.filter { rule in
            guard rule.enabled else { return false }
            let appPath = normalizedPath(rule.appPath)
            let parent = URL(fileURLWithPath: appPath).deletingLastPathComponent().path
            return cleanEvent == appPath
                || cleanEvent.hasPrefix(appPath + "/")
                || cleanEvent == parent
        }
    }

    // MARK: - Rule persistence

    static func encodeRules(_ rules: [IconRule]) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(rules),
              let string = String(data: data, encoding: .utf8)
        else { return "[]" }
        return string
    }

    static func decodeRules(_ json: String?) -> [IconRule] {
        guard let json, let data = json.data(using: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([IconRule].self, from: data)) ?? []
    }

    static func findExistingRuleIndex(in rules: [IconRule],
                                      bundleID: String?,
                                      appPath: String) -> Int? {
        let cleanPath = normalizedPath(appPath)
        if let bundleID, !bundleID.isEmpty,
           let byBundle = rules.firstIndex(where: { $0.bundleID == bundleID }) {
            return byBundle
        }
        return rules.firstIndex { normalizedPath($0.appPath) == cleanPath }
    }

    // MARK: - Icon image loading & normalization

    /// Loads an icon image from an image file (.png, .icns, .jpg, .heic, .pdf, .svg, etc.)
    /// or extracts the icon from another .app bundle.
    static func loadSourceImage(from url: URL) -> NSImage? {
        let clean = url.standardizedFileURL
        if clean.pathExtension.lowercased() == "app" {
            guard FileManager.default.fileExists(atPath: clean.path) else { return nil }
            let icon = NSWorkspace.shared.icon(forFile: clean.path)
            return icon.size.width > 0 && icon.size.height > 0 ? icon : nil
        }
        guard let image = NSImage(contentsOf: clean),
              image.size.width > 0 && image.size.height > 0
        else { return nil }
        return image
    }

    /// Renders `image` into a square RGBA PNG suitable for `NSWorkspace.setIcon`
    /// and private long-term storage. When `roundCorners` is true, fits the image
    /// inside Apple's standard macOS app icon rounded-square silhouette.
    static func prepareIconPNGData(from image: NSImage,
                                   roundCorners: Bool = false,
                                   pixelSize: Int = defaultIconPixelSize) -> Data? {
        let side = max(64, pixelSize)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else { return nil }
        rep.size = NSSize(width: side, height: side)

        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        context.shouldAntialias = true

        let canvas = NSRect(x: 0, y: 0, width: side, height: side)
        NSColor.clear.setFill()
        canvas.fill()

        let drawRect: NSRect
        if roundCorners {
            // Standard macOS Big Sur+ icon silhouette (~82.4% body, ~22.37% corner radius).
            let inset = round(CGFloat(side) * 0.088)
            let body = canvas.insetBy(dx: inset, dy: inset)
            let radius = body.width * 0.2237
            let clipPath = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)
            clipPath.addClip()
            drawRect = aspectFillRect(sourceSize: image.size, in: body)
        } else {
            drawRect = aspectFitRect(sourceSize: image.size, in: canvas)
        }

        image.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()

        return rep.representation(using: .png, properties: [:])
    }

    static func aspectFitRect(sourceSize: NSSize, in bounds: NSRect) -> NSRect {
        guard sourceSize.width > 0, sourceSize.height > 0 else { return bounds }
        let scale = min(bounds.width / sourceSize.width, bounds.height / sourceSize.height)
        let width = sourceSize.width * scale
        let height = sourceSize.height * scale
        return NSRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }

    static func aspectFillRect(sourceSize: NSSize, in bounds: NSRect) -> NSRect {
        guard sourceSize.width > 0, sourceSize.height > 0 else { return bounds }
        let scale = max(bounds.width / sourceSize.width, bounds.height / sourceSize.height)
        let width = sourceSize.width * scale
        let height = sourceSize.height * scale
        return NSRect(
            x: bounds.midX - width / 2,
            y: bounds.midY - height / 2,
            width: width,
            height: height
        )
    }
}
