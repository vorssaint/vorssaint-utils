// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum MenuBarHideSupportTests {
    static func run(_ suite: TestSuite) {
        // MARK: - macOS <= 26 separator length helpers

        suite.expectClose(
            Double(MenuBarHideSupport.collapsedLength(screenWidths: [1440, 2560, 1728])),
            5120,
            "widest display doubled"
        )
        suite.expectClose(
            Double(MenuBarHideSupport.collapsedLength(screenWidths: [])),
            3456,
            "empty screens fallback"
        )
        suite.expectClose(
            Double(MenuBarHideSupport.collapsedLength(screenWidths: [100])),
            500,
            "minimum collapsed length"
        )
        suite.expectClose(
            Double(MenuBarHideSupport.collapsedLength(screenWidths: [6016])),
            10_000,
            "maximum collapsed length"
        )

        suite.expect(!MenuBarHideSupport.isPlaced(nil), "nil origin is not placed")
        suite.expect(!MenuBarHideSupport.isPlaced(.zero), "zero origin is not placed")
        suite.expect(MenuBarHideSupport.isPlaced(CGPoint(x: 1000, y: 1080)), "non-zero origin is placed")

        let leftPoint = CGPoint(x: 900, y: 1080)
        let rightPoint = CGPoint(x: 960, y: 1080)
        suite.expect(
            MenuBarHideSupport.isItem(leftPoint, onHiddenSideOf: rightPoint, leftToRight: true),
            "LTR separator left of toggle is valid"
        )
        suite.expect(
            !MenuBarHideSupport.isItem(rightPoint, onHiddenSideOf: leftPoint, leftToRight: true),
            "LTR separator right of toggle is invalid"
        )
        suite.expect(
            MenuBarHideSupport.isItem(rightPoint, onHiddenSideOf: leftPoint, leftToRight: false),
            "RTL separator right of toggle is valid"
        )
        suite.expect(
            !MenuBarHideSupport.isItem(leftPoint, onHiddenSideOf: rightPoint, leftToRight: false),
            "RTL separator left of toggle is invalid"
        )
        suite.expect(
            !MenuBarHideSupport.isItem(.zero, onHiddenSideOf: .zero, leftToRight: true),
            "unplaced origins rejected"
        )
        suite.expect(
            !MenuBarHideSupport.isItem(nil, onHiddenSideOf: rightPoint, leftToRight: true),
            "nil separator rejected"
        )

        // MARK: - macOS 27+ native visibility layout resolution

        let displays = MenuBarHideDisplay.displays(screenFrames: [
            CGRect(x: 0, y: 0, width: 1512, height: 982),
            CGRect(x: 1512, y: 0, width: 2560, height: 1440),
        ])
        let boundary = CGRect(x: 1300, y: 952, width: 24, height: 30)

        let inventory: [MenuBarHideInventoryItem] = [
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.hidden", frame: CGRect(x: 1200, y: 0, width: 24, height: 30)),
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.visible", frame: CGRect(x: 1380, y: 0, width: 24, height: 30)),
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.multi", frame: CGRect(x: 1100, y: 0, width: 24, height: 30)),
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.multi", frame: CGRect(x: 1400, y: 0, width: 24, height: 30)),
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.unreadable", frame: .zero, isUnreadable: true),
            MenuBarHideInventoryItem(bundleIdentifier: "com.apple.controlcenter", frame: CGRect(x: 1450, y: 0, width: 24, height: 30), systemIdentifier: "com.apple.menuextra.clock"),
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.secondHidden", frame: CGRect(x: 3700, y: -450, width: 24, height: 30)),
            MenuBarHideInventoryItem(bundleIdentifier: "com.example.secondVisible", frame: CGRect(x: 3950, y: -450, width: 24, height: 30)),
        ]

        let resolved = MenuBarHideSupport.resolveAllowedBundles(
            inventory: inventory,
            boundaryFrame: boundary,
            displays: displays,
            isLTR: true,
            ownBundleIdentifier: "com.vorssaint.utils"
        )
        suite.expect(
            resolved.allowed == [
                "com.example.multi",
                "com.example.secondVisible",
                "com.example.unreadable",
                "com.example.visible",
                "com.vorssaint.utils",
            ],
            "allowed bundles should include visible, multi-icon, unreadable, second-display visible, and own bundle; got \(resolved.allowed)"
        )
        suite.expect(
            resolved.hidden == ["com.example.hidden", "com.example.secondHidden"],
            "hidden bundles should include apps left of chevron; got \(resolved.hidden)"
        )

        // Applications folder check
        let appFolders = [URL(fileURLWithPath: "/Applications")]
        suite.expect(
            MenuBarHideSupport.isInApplicationsFolder(URL(fileURLWithPath: "/Applications/Vorssaint.app"), applicationFolders: appFolders),
            "/Applications/Vorssaint.app is in Applications"
        )
        suite.expect(
            !MenuBarHideSupport.isInApplicationsFolder(URL(fileURLWithPath: "/Users/test/build/Vorssaint.app"), applicationFolders: appFolders),
            "build folder app is outside Applications"
        )

        // MARK: - Reveal gestures (menu bar band & shake detector)

        let screenFrames = [CGRect(x: 0, y: 0, width: 1512, height: 982)]
        suite.expect(
            MenuBarHideSupport.isPointInMenuBar(CGPoint(x: 500, y: 970), screenFrames: screenFrames, barHeight: 32),
            "point in top 32pt is in menu bar"
        )
        suite.expect(
            !MenuBarHideSupport.isPointInMenuBar(CGPoint(x: 500, y: 900), screenFrames: screenFrames, barHeight: 32),
            "point below menu bar is not in menu bar"
        )

        var shake = MenuBarHideShakeDetector(minimumDelta: 14, windowSeconds: 0.65)
        suite.expect(!shake.record(x: 500, at: 1.00), "initial sample does not trigger")
        suite.expect(!shake.record(x: 530, at: 1.05), "first move right")
        suite.expect(!shake.record(x: 500, at: 1.10), "reversal 1")
        suite.expect(!shake.record(x: 530, at: 1.15), "reversal 2")
        suite.expect(shake.record(x: 500, at: 1.20), "reversal 3 triggers shake")

        // MARK: - Arrow styles, auto-hide choices & sensitive bundles

        suite.expect(MenuBarHideArrowStyle.allCases == [.chevron, .triangle, .dots], "only chevron, triangle, dots arrow styles")
        suite.expect(MenuBarHideArrowStyle.sanitized("triangle") == .triangle, "valid arrow style parses")
        suite.expect(MenuBarHideArrowStyle.sanitized("slash") == .chevron, "removed slash style falls back to chevron")
        suite.expect(MenuBarHideAutoHideChoice.sanitized(30) == .thirtySeconds, "30s auto-hide choice parses")
        suite.expect(MenuBarHideAutoHideChoice.sanitized(999) == .off, "unknown auto-hide falls back to off")

        let encoded = MenuBarHideSupport.encodeBundleSet(["com.b.app", "com.a.app"])
        suite.expect(encoded == "com.a.app,com.b.app", "sensitive bundles encoded sorted")
        suite.expect(MenuBarHideSupport.parseBundleSet(encoded) == ["com.a.app", "com.b.app"], "sensitive bundles round-trip")

        // Localization completeness across all supported languages
        for lang in AppLanguage.allCases {
            let s = FeatureStrings.menuBarHide(lang)
            suite.expect(!s.title.isEmpty && !s.hubDescription.isEmpty && !s.enableTitle.isEmpty,
                         "MenuBarHideStrings populated for \(lang.rawValue)")
        }
    }
}
