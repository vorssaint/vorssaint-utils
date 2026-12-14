// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation

enum IconChangerTests {
    static func run(_ suite: TestSuite) {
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

        // MARK: Rule serialization & lookup

        let fixedDate = Date(timeIntervalSince1970: 1_750_000_000)
        let ruleA = IconChangerSupport.IconRule(
            bundleID: "com.example.alpha",
            appName: "Alpha",
            appPath: "/Applications/Alpha.app",
            iconFileName: "alpha.png",
            roundCorners: true,
            appliedBundleVersion: "1.2.3 (45)",
            appliedIconInode: 123_456,
            appliedInfoModTime: 1_750_000_000,
            lastAppliedAt: fixedDate,
            reapplyCount: 2,
            enabled: true
        )
        let ruleB = IconChangerSupport.IconRule(
            bundleID: nil,
            appName: "Beta",
            appPath: "/Users/test/CustomApps/Beta.app",
            iconFileName: "beta.png",
            roundCorners: false,
            lastAppliedAt: fixedDate,
            reapplyCount: 0,
            enabled: false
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

        // MARK: Watcher event matching

        let matchesExact = IconChangerSupport.matchingRules(
            forEventPath: "/Applications/Alpha.app", rules: [ruleA, ruleB])
        let matchesNested = IconChangerSupport.matchingRules(
            forEventPath: "/Applications/Alpha.app/Contents/Info.plist", rules: [ruleA, ruleB])
        let matchesParent = IconChangerSupport.matchingRules(
            forEventPath: "/Applications", rules: [ruleA, ruleB])
        let matchesDisabled = IconChangerSupport.matchingRules(
            forEventPath: "/Users/test/CustomApps/Beta.app", rules: [ruleA, ruleB])
        let matchesUnrelated = IconChangerSupport.matchingRules(
            forEventPath: "/Applications/Other.app", rules: [ruleA, ruleB])
        suite.expect(matchesExact.map(\.id) == [ruleA.id]
                     && matchesNested.map(\.id) == [ruleA.id]
                     && matchesParent.map(\.id) == [ruleA.id],
                     "filesystem events on the bundle, its Info.plist, or its parent folder schedule verification")
        suite.expect(matchesDisabled.isEmpty && matchesUnrelated.isEmpty,
                     "disabled rules and unrelated app events do not trigger verification")

        // MARK: Backup policy & defaults

        let exportedKeys = SettingsBackupSupport.exportKeys()
        suite.expect(exportedKeys.contains(DefaultsKey.iconChangerAutoReapply)
                     && exportedKeys.contains(DefaultsKey.iconChangerRefreshDock)
                     && !exportedKeys.contains(DefaultsKey.iconChangerRules),
                     "Icon Changer behavior toggles travel in backups while machine-local rules stay excluded")
        suite.expect(Defaults.registeredDefaults[DefaultsKey.iconChangerAutoReapply] as? Bool == true
                     && Defaults.registeredDefaults[DefaultsKey.iconChangerRefreshDock] as? Bool == false,
                     "Icon Changer keeps auto-reapply on by default and Dock auto-restart off by default")

        // MARK: Image preparation & rounding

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
                         "plain normalization aspect-fits centered with transparent letterboxing")
        } else {
            suite.expect(false, "plain icon PNG data is produced")
        }

        if let roundedPNG = IconChangerSupport.prepareIconPNGData(from: sourceImage, roundCorners: true, pixelSize: 128),
           let roundedRep = NSBitmapImageRep(data: roundedPNG) {
            let centerAlpha = roundedRep.colorAt(x: 64, y: 64)?.alphaComponent ?? 0
            let cornerAlpha = roundedRep.colorAt(x: 4, y: 4)?.alphaComponent ?? 1
            suite.expect(roundedRep.pixelsWide == 128 && roundedRep.pixelsHigh == 128
                         && centerAlpha > 0.9 && cornerAlpha < 0.05,
                         "rounded-corner mode masks into a macOS icon silhouette with transparent corners")
        } else {
            suite.expect(false, "rounded icon PNG data is produced")
        }

        // MARK: Real filesystem apply, simulated app update, reapply, and restore

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("vorssaint-icon-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        do {
            try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let appURL = tempRoot.appendingPathComponent("MockApp.app", isDirectory: true)

            func writeMockApp(version: String, build: String) throws {
                if fm.fileExists(atPath: appURL.path) {
                    try fm.removeItem(at: appURL)
                }
                let contents = appURL.appendingPathComponent("Contents", isDirectory: true)
                try fm.createDirectory(at: contents, withIntermediateDirectories: true)
                let plist: [String: Any] = [
                    "CFBundleIdentifier": "com.vorssaint.tests.mockapp",
                    "CFBundleName": "MockApp",
                    "CFBundleShortVersionString": version,
                    "CFBundleVersion": build,
                ]
                let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                try data.write(to: contents.appendingPathComponent("Info.plist"))
            }

            try writeMockApp(version: "1.0", build: "100")

            // Validate mock bundle metadata
            if case .success(let meta) = IconChangerSupport.validateAppBundle(at: appURL) {
                suite.expect(meta.bundleID == "com.vorssaint.tests.mockapp"
                             && meta.appName == "MockApp"
                             && meta.version == "1.0 (100)",
                             "valid .app bundle yields its bundle identifier, display name, and version")
            } else {
                suite.expect(false, "temporary MockApp.app validates as an app bundle")
            }

            // Watched parent directories include custom folders where apps live
            let customRule = IconChangerSupport.IconRule(
                bundleID: "com.vorssaint.tests.mockapp",
                appName: "MockApp",
                appPath: appURL.path,
                iconFileName: "mock.png"
            )
            let watched = IconChangerSupport.watchedParentDirectories(for: [customRule])
            suite.expect(watched.contains(tempRoot.standardizedFileURL.path),
                         "watched parent directories include non-standard folders containing customized apps")

            // Apply custom icon
            if let png = IconChangerSupport.prepareIconPNGData(from: sourceImage, roundCorners: true, pixelSize: 128),
               let iconImage = NSImage(data: png) {
                let applied = NSWorkspace.shared.setIcon(iconImage, forFile: appURL.path, options: [])
                let inodeV1 = IconChangerSupport.iconFileInode(at: appURL)
                suite.expect(applied
                             && IconChangerSupport.hasCustomIconFlag(at: appURL)
                             && IconChangerSupport.hasCustomIconResourceFork(at: appURL)
                             && inodeV1 != nil
                             && IconChangerSupport.hasIntactCustomIcon(
                                at: appURL, expectedInode: inodeV1, expectedVersion: "1.0 (100)"),
                             "applying a custom icon writes Icon\\r, resource fork, and kHasCustomIcon flag")

                // Simulate an app update replacing the .app bundle with v2.0
                try writeMockApp(version: "2.0", build: "200")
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
