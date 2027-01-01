// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

enum IconChangerTests {
    static func run(_ suite: TestSuite) {
        // MARK: Feature catalog & onboarding permissions

        suite.expect(!AppFeature.iconChanger.installedByDefault
                     && AppFeature.iconChanger.permissions == [.appManagement]
                     && AppFeature.iconChanger.onboardingPermissions == [.appManagement]
                     && AppFeature.onboardingPermissions(for: [.iconChanger]) == [.appManagement],
                     "icon changer declares and surfaces App Management during onboarding")

        // MARK: System & Trash path guards

        suite.expect(IconChangerSupport.isSystemProtectedPath("/System/Applications/Safari.app")
                     && IconChangerSupport.isSystemProtectedPath("/System/Cryptexes/App/System/Applications/Safari.app")
                     && IconChangerSupport.isSystemProtectedPath("/System/Library/CoreServices/Finder.app"),
                     "apps inside /System are recognized as read-only system apps")
        suite.expect(!IconChangerSupport.isSystemProtectedPath("/Applications/Safari.app")
                     && !IconChangerSupport.isSystemProtectedPath("/Users/test/Applications/Demo.app"),
                     "user and /Applications paths are not marked system-protected")
        suite.expect(IconChangerSupport.isInTrash("/Users/test/.Trash/Demo.app")
                     && IconChangerSupport.isInTrash("/Volumes/Data/.Trashes/501/Demo.app")
                     && !IconChangerSupport.isInTrash("/Applications/Demo.app"),
                     "Trash paths are excluded from icon watching and validation")
        suite.expect(IconChangerSupport.normalizedPath("/Applications/Foo.v1.2.app") == "/Applications/Foo.v1.2.app"
                     && IconChangerSupport.normalizedPath("/Applications//Foo.app/") == "/Applications/Foo.app"
                     && IconChangerSupport.normalizedPath("/Applications/Sub/../Foo.app") == "/Applications/Foo.app"
                     && IconChangerSupport.normalizedPath("/") == "/",
                     "normalizedPath fast path and URL fallback match for clean, dotted, duplicate-slash, and parent-ref paths")

        // MARK: Rule serialization & lookup

        let ruleA = IconChangerSupport.IconRule(
            bundleID: "com.example.alpha",
            appName: "Alpha",
            appPath: "/Applications/Alpha.app",
            iconFileName: "alpha.png",
            roundCorners: true,
            appliedBundleVersion: "1.2.3 (45)",
            appliedIconInode: 123_456,
            reapplyCount: 2
        )
        let ruleB = IconChangerSupport.IconRule(
            bundleID: nil,
            appName: "Beta",
            appPath: "/Users/test/CustomApps/Beta.app",
            iconFileName: "beta.png",
            roundCorners: false,
            reapplyCount: 0
        )
        let encoded = IconChangerSupport.encodeRules([ruleA, ruleB])
        let decoded = IconChangerSupport.decodeRules(encoded)
        suite.expect(decoded == [ruleA, ruleB],
                     "icon rules round-trip cleanly through JSON encoding")
        suite.expect(IconChangerSupport.decodeRules("not valid json").isEmpty
                     && IconChangerSupport.decodeRules(nil).isEmpty,
                     "corrupt or missing rule JSON falls back cleanly to an empty list")
        suite.expect(IconChangerSupport.findExistingRuleIndex(
            in: [ruleA, ruleB], bundleID: "com.example.alpha", appPath: "/Other/Alpha.app") == 0,
                     "existing rules match primarily by bundle identifier even if the app moved")
        suite.expect(IconChangerSupport.findExistingRuleIndex(
            in: [ruleA, ruleB], bundleID: nil, appPath: "/Users/test/CustomApps/Beta.app") == 1,
                     "rules without a bundle identifier match by normalized app path")

        suite.expect(IconChangerSupport.findExistingRuleIndex(
            in: [ruleB], bundleID: "com.example.replacement", appPath: ruleB.appPath) == nil,
                     "an identified replacement does not overwrite a path-only rule")
        var unsafeRule = ruleB
        unsafeRule.iconFileName = "../unrelated.png"
        suite.expect(IconChangerSupport.decodeRules(IconChangerSupport.encodeRules([ruleA, unsafeRule])) == [ruleA],
                     "an out-of-directory icon name is discarded without losing other rules")

        // MARK: Watcher event matching

        let matchesExact = IconChangerSupport.matchingRules(
            forEventPath: "/Applications/Alpha.app", rules: [ruleA, ruleB])
        let matchesNested = IconChangerSupport.matchingRules(
            forEventPath: "/Applications/Alpha.app/Contents/Info.plist", rules: [ruleA, ruleB])
        let matchesParent = IconChangerSupport.matchingRules(
            forEventPath: "/Applications", rules: [ruleA, ruleB])
        let matchesUnrelated = IconChangerSupport.matchingRules(
            forEventPath: "/Applications/Other.app", rules: [ruleA, ruleB])
        suite.expect(matchesExact.map(\.id) == [ruleA.id]
                     && matchesNested.map(\.id) == [ruleA.id]
                     && matchesParent.map(\.id) == [ruleA.id],
                     "filesystem events on the bundle, its Info.plist, or its parent folder schedule verification")
        suite.expect(matchesUnrelated.isEmpty,
                     "unrelated app events do not trigger verification")

        // MARK: Backup policy & defaults

        let exportedKeys = SettingsBackupSupport.exportKeys()
        suite.expect(exportedKeys.contains(DefaultsKey.iconChangerAutoReapply)
                     && exportedKeys.contains(DefaultsKey.iconChangerRefreshDock)
                     && !exportedKeys.contains(DefaultsKey.iconChangerRules),
                     "Icon Changer behavior toggles travel in backups while machine-local rules stay excluded")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.iconChangerAutoReapply] as? Bool == true
                     && Defaults.registeredDefaults[DefaultsKey.iconChangerRefreshDock] as? Bool == false,
                     "Icon Changer keeps auto-reapply on by default and Dock auto-restart off by default")

        // MARK: Image preparation, double-inset prevention & scale healing

        let sourceImage = NSImage(size: NSSize(width: 200, height: 100))
        sourceImage.lockFocus()
        NSColor.systemBlue.setFill()
        NSRect(x: 0, y: 0, width: 200, height: 100).fill()
        sourceImage.unlockFocus()

        if let plainPNG = IconChangerSupport.prepareIconPNGData(from: sourceImage, roundCorners: false, pixelSize: 128),
           let plainRep = NSBitmapImageRep(data: plainPNG) {
            suite.expect(plainRep.pixelsWide == 128 && plainRep.pixelsHigh == 128,
                         "non-square images normalize into a square icon bitmap")
            let centerAlpha = plainRep.colorAt(x: 64, y: 64)?.alphaComponent ?? 0
            let topEdgeAlpha = plainRep.colorAt(x: 64, y: 2)?.alphaComponent ?? 1
            suite.expect(centerAlpha > 0.9 && topEdgeAlpha < 0.05,
                         "plain normalization aspect-fits centered with transparent margins")
        } else {
            suite.expect(false, "plain icon PNG data is produced")
        }

        if let roundedPNG = IconChangerSupport.prepareIconPNGData(from: sourceImage, roundCorners: true, pixelSize: 128),
           let roundedRep = NSBitmapImageRep(data: roundedPNG),
           let roundedImg = NSImage(data: roundedPNG),
           let multiRes = IconChangerSupport.multiResolutionIconImage(from: roundedPNG) {
            let centerAlpha = roundedRep.colorAt(x: 64, y: 64)?.alphaComponent ?? 0
            let cornerAlpha = roundedRep.colorAt(x: 4, y: 4)?.alphaComponent ?? 1
            let fillRatio = IconChangerSupport.visibleFillRatio(of: roundedImg) ?? 0
            suite.expect(roundedRep.pixelsWide == 128 && roundedRep.pixelsHigh == 128
                         && centerAlpha > 0.9 && cornerAlpha < 0.05
                         && fillRatio >= 0.80 && fillRatio <= 0.86,
                         "rounded-corner mode masks into Apple's 82.4% macOS icon grid with transparent corners")
            let multiResWidths = multiRes.representations.map(\.pixelsWide)
            suite.expect(multiResWidths == [512, 256, 128, 64, 32, 16],
                         "multi-resolution icon image provides exact 512..16 px Retina sizes for icns resource fork")

            // Fast path: already-standard macOS icon with roundCorners=false preserves framing directly.
            if let preservedPNG = IconChangerSupport.prepareIconPNGData(from: roundedImg, roundCorners: false, pixelSize: 128),
               let preservedImg = NSImage(data: preservedPNG),
               let preservedRatio = IconChangerSupport.visibleFillRatio(of: preservedImg) {
                suite.expect(preservedRatio >= 0.80 && preservedRatio <= 0.86,
                             "plain normalization preserves already-standard macOS icons without re-scaling")
            } else {
                suite.expect(false, "preserved standard macOS icon PNG is produced")
            }

            // Regression: applying roundCorners to an ALREADY-padded macOS icon must NOT double-shrink it!
            if let repaddedPNG = IconChangerSupport.prepareIconPNGData(from: roundedImg, roundCorners: true, pixelSize: 128),
               let repaddedImg = NSImage(data: repaddedPNG),
               let repaddedRatio = IconChangerSupport.visibleFillRatio(of: repaddedImg) {
                suite.expect(repaddedRatio >= 0.80 && repaddedRatio <= 0.86,
                             "rounding an already-padded macOS icon preserves full 82.4% size instead of double-shrinking")
            } else {
                suite.expect(false, "re-rounded macOS icon PNG is produced")
            }
        } else {
            suite.expect(false, "rounded icon PNG data is produced")
        }

        // Regression: previously double-shrunk (~68%) stored icons are detected and healed back to ~82.4%.
        let shrunkImage = NSImage(size: NSSize(width: 256, height: 256))
        shrunkImage.lockFocus()
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: 256, height: 256).fill()
        NSColor.systemOrange.setFill()
        NSBezierPath(roundedRect: NSRect(x: 41, y: 41, width: 174, height: 174), xRadius: 38, yRadius: 38).fill()
        shrunkImage.unlockFocus()
        suite.expect(IconChangerSupport.needsScaleHealing(image: shrunkImage),
                     "a shrunk 68% icon is flagged for automatic scale healing")
        if let healedPNG = IconChangerSupport.prepareIconPNGData(from: shrunkImage, roundCorners: true, pixelSize: 256),
           let healedImg = NSImage(data: healedPNG),
           let healedRatio = IconChangerSupport.visibleFillRatio(of: healedImg) {
            suite.expect(!IconChangerSupport.needsScaleHealing(image: healedImg)
                         && healedRatio >= 0.80 && healedRatio <= 0.86,
                         "healing a shrunk icon restores full 82.4% macOS Dock scale")
        } else {
            suite.expect(false, "healed icon PNG is produced")
        }

        // Edge cases for trimmedVisibleBounds, direct bitmap multiRes reuse & 128px thumbnails.
        let transparentImage = NSImage(size: NSSize(width: 64, height: 64))
        suite.expect(IconChangerSupport.visibleFillRatio(of: transparentImage, sampleSize: 64) == nil,
                     "fully transparent images have no visible bounds")
        if let rep512 = IconChangerSupport.prepareIconBitmap(from: sourceImage, roundCorners: true, pixelSize: 512) {
            let directMultiRes = IconChangerSupport.multiResolutionIconImage(from: rep512)
            let thumb = IconChangerSupport.thumbnailImage(from: directMultiRes)
            suite.expect(directMultiRes.representations.map(\.pixelsWide) == [512, 256, 128, 64, 32, 16]
                         && directMultiRes.representations.first === rep512
                         && thumb.representations.first?.pixelsWide == 128,
                         "direct multiResolutionIconImage reuses 512px bitmap without redraw and thumbnailImage scales to 128px")
        } else {
            suite.expect(false, "512px icon bitmap is produced")
        }

        // Regression: legacy rule JSON without companionPaths decodes cleanly.
        let legacyJSON = """
        [{"id":"40E1591D-F73A-44B2-BDE9-1AE26FC1AC45","bundleID":"com.example.legacy","appName":"Legacy","appPath":"/Applications/Legacy.app","iconFileName":"legacy.png","roundCorners":true,"lastAppliedAt":"2026-12-14T23:50:02Z","reapplyCount":0,"enabled":true}]
        """
        let decodedLegacy = IconChangerSupport.decodeRules(legacyJSON)
        suite.expect(decodedLegacy.count == 1 && decodedLegacy[0].companionPaths.isEmpty,
                     "saved rules from before companionPaths existed decode cleanly")

        // Dock & IconServices cache URLs & Mac Catalyst detection
        suite.expect(IconChangerSupport.dockIconCacheURL()?.lastPathComponent == "com.apple.dock.iconcache"
                     && IconChangerSupport.iconServicesCacheDirectoryURL()?.lastPathComponent == "com.apple.iconservices",
                     "Dock and IconServices cache paths resolve under the current user's cache directory")
        suite.expect(IconChangerSupport.isMacCatalystInfo(["UIDeviceFamily": [6]])
                     && !IconChangerSupport.isMacCatalystInfo(["UIDeviceFamily": [1, 2]])
                     && !IconChangerSupport.isMacCatalystInfo(nil),
                     "Mac Catalyst bundles are detected from UIDeviceFamily 6")

        // MARK: Real filesystem apply, simulated app update, reapply, and restore

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("vorssaint-icon-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        do {
            try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let appURL = tempRoot.appendingPathComponent("MockApp.app", isDirectory: true)

            func writeMockApp(at targetURL: URL,
                              bundleID: String = "com.vorssaint.tests.mockapp",
                              version: String,
                              build: String,
                              catalyst: Bool = false,
                              dockPlugIn: String? = nil) throws {
                if fm.fileExists(atPath: targetURL.path) {
                    try fm.removeItem(at: targetURL)
                }
                let contents = targetURL.appendingPathComponent("Contents", isDirectory: true)
                try fm.createDirectory(at: contents, withIntermediateDirectories: true)
                var plist: [String: Any] = [
                    "CFBundleIdentifier": bundleID,
                    "CFBundleName": targetURL.deletingPathExtension().lastPathComponent,
                    "CFBundleShortVersionString": version,
                    "CFBundleVersion": build,
                ]
                if catalyst {
                    plist["UIDeviceFamily"] = [6]
                }
                if let dockPlugIn {
                    plist["NSDockTilePlugIn"] = dockPlugIn
                }
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: contents.appendingPathComponent("Info.plist"))
            }

            try writeMockApp(at: appURL, bundleID: "", version: "1.0", build: "100")
            var pathOnly = ruleB
            pathOnly.appPath = appURL.path
            let original = IconChangerSupport.restore(pathOnly, running: [], locate: { _ in nil }) { url, id in
                url == appURL && id == nil
            }
            suite.expect(original == nil, "a path-only rule still resolves its unidentified app")

            try Data("invalid plist".utf8).write(to: appURL.appendingPathComponent("Contents/Info.plist"))
            suite.expect(IconChangerSupport.validateAppBundle(at: appURL) == .failure(.notAnApp),
                         "a corrupt Info.plist is not mistaken for an app lacking an identifier")

            try writeMockApp(at: appURL, version: "1.0", build: "100")
            let replaced = IconChangerSupport.restore(pathOnly, running: [], locate: { _ in nil }) { _, _ in true }
            suite.expect(replaced == .appMissing, "a path-only rule never clears the icon of an identified replacement")

            // Validate mock bundle metadata & Catalyst bundle detection
            if case .success(let meta) = IconChangerSupport.validateAppBundle(at: appURL) {
                suite.expect(meta.bundleID == "com.vorssaint.tests.mockapp"
                             && meta.appName == "MockApp"
                             && meta.version == "1.0 (100)"
                             && !meta.isMacCatalyst,
                             "valid .app bundle yields its bundle identifier, display name, and version")
            } else {
                suite.expect(false, "temporary MockApp.app validates as an app bundle")
            }

            let catalystURL = tempRoot.appendingPathComponent("MockCatalyst.app", isDirectory: true)
            try writeMockApp(at: catalystURL, bundleID: "com.vorssaint.tests.catalyst",
                             version: "1.0", build: "1", catalyst: true, dockPlugIn: "MockDockTile.docktileplugin")
            if case .success(let catalystMeta) = IconChangerSupport.validateAppBundle(at: catalystURL) {
                suite.expect(catalystMeta.isMacCatalyst && catalystMeta.hasDockTilePlugIn,
                             "validateAppBundle identifies Mac Catalyst bundles and NSDockTilePlugIn apps")
            } else {
                suite.expect(false, "temporary MockCatalyst.app validates")
            }

            // Companion stub-launched bundle discovery (e.g. Discord Phoenix)
            let companionDir = tempRoot.appendingPathComponent("phoenix-2.0", isDirectory: true)
            let companionURL = companionDir.appendingPathComponent("MockApp.app", isDirectory: true)
            try writeMockApp(at: companionURL, version: "2.0", build: "200")
            let companions = IconChangerSupport.companionAppURLs(
                bundleID: "com.vorssaint.tests.mockapp",
                primaryPath: appURL.path,
                runningBundleURLs: [appURL, companionURL, catalystURL]
            )
            suite.expect(companions == [companionURL.standardizedFileURL],
                         "companionAppURLs finds running bundles sharing the same bundleID and skips primary/other apps")

            // Watched parent directories include custom folders where primary and companion apps live
            let customRule = IconChangerSupport.IconRule(
                bundleID: "com.vorssaint.tests.mockapp",
                appName: "MockApp",
                appPath: appURL.path,
                companionPaths: [companionURL.path],
                iconFileName: "mock.png"
            )
            var moved = customRule
            moved.appPath = catalystURL.path
            let locate: (String) -> URL? = { _ in appURL }
            if case .found(let url, _) = IconChangerSupport.resolveApp(for: moved, locate: locate) {
                suite.expect(url == appURL, "a replacement at a saved path is skipped in favor of the moved original")
            } else { suite.expect(false, "a moved app with the original identifier resolves") }
            suite.expect(IconChangerSupport.findExistingRuleIndex(in: [moved], bundleID: "replacement", appPath: catalystURL.path) == nil,
                         "an unrelated app at a saved path gets a separate rule")
            var cleared: [URL] = []
            let unavailable = IconChangerSupport.restore(moved, running: [], locate: { _ in nil }) { url, _ in
                cleared.append(url)
                return true
            }
            suite.expect(unavailable == .appMissing && cleared.isEmpty, "restore never clears a replacement or its companions")
            let refused = IconChangerSupport.restore(customRule, running: [], locate: locate) { url, _ in
                cleared.append(url)
                return false
            }
            suite.expect(refused == .writeFailed && cleared == [companionURL.standardizedFileURL],
                         "a failed companion restore preserves the primary and allows retry")
            moved.restorePending = true
            suite.expect(IconChangerSupport.decodeRules(IconChangerSupport.encodeRules([moved])) == [moved],
                         "a pending restore survives relaunch")
            cleared = []
            let retry = IconChangerSupport.restore(moved, running: [], locate: locate) { url, id in
                cleared.append(url)
                return id == customRule.bundleID
            }
            suite.expect(retry == nil && cleared == [companionURL.standardizedFileURL, appURL],
                         "retry restores each matching companion and the original")
            let watched = IconChangerSupport.watchedParentDirectories(for: [customRule])
            suite.expect(watched.contains(tempRoot.standardizedFileURL.path)
                         && watched.contains(companionDir.standardizedFileURL.path),
                         "watched parent directories include both primary and companion app folders")
            suite.expect(IconChangerSupport.matchingRules(
                forEventPath: companionURL.appendingPathComponent("Contents/Info.plist").path,
                rules: [customRule]).map(\.id) == [customRule.id],
                         "filesystem events inside companion bundles match the parent rule")

            // Apply custom icon
            if let png = IconChangerSupport.prepareIconPNGData(from: sourceImage, roundCorners: true, pixelSize: 128),
               let iconImage = IconChangerSupport.multiResolutionIconImage(from: png) {
                let applied = NSWorkspace.shared.setIcon(iconImage, forFile: appURL.path, options: [])
                let inodeV1 = IconChangerSupport.iconFileInode(at: appURL)
                suite.expect(applied
                             && IconChangerSupport.hasCustomIconFlag(at: appURL)
                             && IconChangerSupport.hasCustomIconResourceFork(at: appURL)
                             && inodeV1 != nil
                             && IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV1, expectedVersion: "1.0 (100)")
                             && IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV1, expectedVersion: "1.0 (100)", currentVersion: "1.0 (100)")
                             && !IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV1, expectedVersion: "1.0 (100)", currentVersion: "2.0 (200)"),
                             "applying a custom icon writes Icon\\r, resource fork, and kHasCustomIcon flag and honors pre-parsed version")

                // Simulate an app update replacing the .app bundle with v2.0
                try writeMockApp(at: appURL, version: "2.0", build: "200")
                suite.expect(!IconChangerSupport.hasCustomIconFlag(at: appURL)
                             && !IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV1, expectedVersion: "1.0 (100)"),
                             "replacing the app bundle during an update wipes the custom icon and is detected")

                // Reapply stored custom icon after the simulated update
                let reapplied = NSWorkspace.shared.setIcon(iconImage, forFile: appURL.path, options: [])
                let inodeV2 = IconChangerSupport.iconFileInode(at: appURL)
                suite.expect(reapplied
                             && inodeV2 != nil
                             && IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV2, expectedVersion: "2.0 (200)"),
                             "reapplying the stored icon restores the custom icon on the updated v2.0 bundle")

                // Restore original icon
                let cleared = NSWorkspace.shared.setIcon(nil, forFile: appURL.path, options: [])
                suite.expect(cleared
                             && !IconChangerSupport.hasCustomIconFlag(at: appURL)
                             && !IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV2, expectedVersion: "2.0 (200)"),
                             "restoring the original icon clears kHasCustomIcon and removes the custom icon")

                // Uninstall restoration continues past missing apps and restores every reachable bundle
                let validRule = IconChangerSupport.IconRule(
                    bundleID: "com.vorssaint.tests.mockapp", appName: "MockApp", appPath: appURL.path, iconFileName: "mock.png")
                let missingRule = IconChangerSupport.IconRule(
                    bundleID: "com.vorssaint.tests.missing", appName: "Missing",
                    appPath: tempRoot.appendingPathComponent("Missing.app").path, iconFileName: "missing.png")
                var clearedPaths: [String] = []
                let batch = IconChangerSupport.restoreAll(
                    [missingRule, validRule],
                    runningFor: { _ in [] },
                    locate: { _ in nil },
                    clear: { url, _ in clearedPaths.append(url.path); return true })
                suite.expect(batch.attempted == 2 && batch.restored == 1 && clearedPaths == [appURL.path],
                             "uninstall batch restore clears every reachable app icon even when another rule is missing")
            } else {
                suite.expect(false, "could build test icon image for filesystem check")
            }
        } catch {
            suite.expect(false, "temporary app fixture failed: \(error)")
        }

        // MARK: Localization coverage

        for language in AppLanguage.allCases {
            let strings = FeatureStrings.iconChanger(language)
            suite.expect(!strings.pageTitle.isEmpty && !strings.hubDescription.isEmpty,
                         "Icon Changer has title and hub description in \(language.rawValue)")
            if language != .enUS {
                suite.expect(strings.pageTitle != IconChangerStrings.enUS.pageTitle,
                             "Icon Changer title is translated in \(language.rawValue)")
            }
        }
    }
}
