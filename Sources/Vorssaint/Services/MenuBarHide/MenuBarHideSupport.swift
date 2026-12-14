// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint
//
// Portions adapted from Hidden Bar (https://github.com/consolelabs/hidden), MIT License:
// Copyright (c) 2019 Dwarves Foundation
// Copyright (c) 2026 Console Labs
// See Resources/LICENSE-HiddenBar.txt for license details.

import CoreGraphics
import Foundation

/// Visual style for the menu bar hide toggle button.
enum MenuBarHideArrowStyle: String, CaseIterable, Identifiable {
    case chevron
    case triangle
    case dots

    var id: String { rawValue }

    func title(_ strings: MenuBarHideStrings) -> String {
        switch self {
        case .chevron: return strings.styleChevron
        case .triangle: return strings.styleTriangle
        case .dots: return strings.styleDots
        }
    }

    func symbolName(isCollapsed: Bool, isLTR: Bool) -> String {
        switch self {
        case .chevron:
            if isLTR { return isCollapsed ? "chevron.left" : "chevron.right" }
            return isCollapsed ? "chevron.right" : "chevron.left"
        case .triangle:
            if isLTR { return isCollapsed ? "arrowtriangle.left.fill" : "arrowtriangle.right.fill" }
            return isCollapsed ? "arrowtriangle.right.fill" : "arrowtriangle.left.fill"
        case .dots:
            return isCollapsed ? "ellipsis" : "circle.fill"
        }
    }

    static func sanitized(_ raw: String?) -> MenuBarHideArrowStyle {
        guard let raw, let style = MenuBarHideArrowStyle(rawValue: raw) else { return .chevron }
        return style
    }
}

/// Auto-hide delay choices for collapsing menu bar icons automatically.
enum MenuBarHideAutoHideChoice: Int, CaseIterable, Identifiable {
    case off = 0
    case fiveSeconds = 5
    case tenSeconds = 10
    case fifteenSeconds = 15
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300

    var id: Int { rawValue }

    func title(_ strings: MenuBarHideStrings) -> String {
        switch self {
        case .off: return strings.autoHideNever
        case .fiveSeconds, .tenSeconds, .fifteenSeconds, .thirtySeconds:
            return String(format: strings.autoHideSecondsFormat, rawValue)
        case .oneMinute: return strings.autoHideOneMinute
        case .twoMinutes, .fiveMinutes:
            return String(format: strings.autoHideMinutesFormat, rawValue / 60)
        }
    }

    static func sanitized(_ seconds: Int) -> MenuBarHideAutoHideChoice {
        MenuBarHideAutoHideChoice(rawValue: seconds) ?? .off
    }
}

/// Which section an app's menu bar icon belongs to.
enum MenuBarHideSection: Int, Comparable {
    case visible = 0
    case hidden = 1

    static func < (lhs: MenuBarHideSection, rhs: MenuBarHideSection) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// One connected display with both its AppKit (bottom-left origin) and
/// Accessibility (top-left origin) frames.
struct MenuBarHideDisplay: Equatable {
    let appKitFrame: CGRect
    let accessibilityFrame: CGRect

    init(appKitFrame: CGRect, primaryDisplayHeight: CGFloat) {
        self.appKitFrame = appKitFrame
        accessibilityFrame = CGRect(
            x: appKitFrame.minX,
            y: primaryDisplayHeight - appKitFrame.maxY,
            width: appKitFrame.width,
            height: appKitFrame.height
        )
    }

    static func displays(screenFrames: [CGRect]) -> [MenuBarHideDisplay] {
        guard let primary = screenFrames.first else { return [] }
        return screenFrames.map { MenuBarHideDisplay(appKitFrame: $0, primaryDisplayHeight: primary.height) }
    }

    static func containing(appKitFrame frame: CGRect, in displays: [MenuBarHideDisplay]) -> MenuBarHideDisplay? {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.appKitFrame.contains(point) }
    }

    static func containing(accessibilityFrame frame: CGRect, in displays: [MenuBarHideDisplay]) -> MenuBarHideDisplay? {
        let point = CGPoint(x: frame.midX, y: frame.midY)
        return displays.first { $0.accessibilityFrame.contains(point) }
    }
}

/// One status item owned by another running application, read via Accessibility.
struct MenuBarHideInventoryItem: Equatable {
    let bundleIdentifier: String?
    let frame: CGRect
    var systemIdentifier: String? = nil
    var isUnreadable: Bool = false
}

/// Detects three quick horizontal direction reversals of the pointer inside the
/// menu bar band to trigger the shake-to-reveal gesture.
struct MenuBarHideShakeDetector {
    private var lastX: CGFloat?
    private var lastDirection: Int = 0
    private var reversalTimes: [TimeInterval] = []

    let minimumDelta: CGFloat
    let windowSeconds: TimeInterval

    init(minimumDelta: CGFloat = 14, windowSeconds: TimeInterval = 0.65) {
        self.minimumDelta = minimumDelta
        self.windowSeconds = windowSeconds
    }

    mutating func reset() {
        lastX = nil
        lastDirection = 0
        reversalTimes.removeAll()
    }

    mutating func record(x: CGFloat, at timestamp: TimeInterval) -> Bool {
        defer { lastX = x }
        guard let previous = lastX else { return false }
        let dx = x - previous
        guard abs(dx) >= minimumDelta else { return false }
        let direction = dx > 0 ? 1 : -1
        if lastDirection != 0 && direction != lastDirection {
            reversalTimes.append(timestamp)
            reversalTimes.removeAll { timestamp - $0 > windowSeconds }
            if reversalTimes.count >= 3 {
                reset()
                return true
            }
        }
        lastDirection = direction
        return false
    }
}

/// Pure geometry, layout, and configuration helpers for hiding menu bar icons in Vorssaint.
enum MenuBarHideSupport {
    static let expandedSeparatorLength: CGFloat = 20

    /// System item identifiers kept visible on macOS 27 (0..<64 covers clock,
    /// Wi-Fi, battery, Bluetooth, Control Center, sound, displays, etc.).
    static let nativeSystemItemsToKeep: [Int] = Array(0..<64)

    static let systemItemOwners: Set<String> = [
        "com.apple.MenuBarAgent",
        "com.apple.controlcenter",
    ]

    static let extrasKeptBySystemItem: Set<String> = [
        "com.apple.menuextra.battery",
        "com.apple.menuextra.bluetooth",
        "com.apple.menuextra.clock",
        "com.apple.menuextra.display",
        "com.apple.menuextra.textinput",
        "com.apple.menuextra.sound",
        "com.apple.menuextra.wifi",
        "com.apple.menuextra.controlcenter",
        "com.apple.menuextra.screenmirroring",
    ]

    static let systemExtrasBundle = "com.apple.controlcenter"

    // MARK: - macOS <= 26 Separator Length Helpers

    static func collapsedLength(screenWidths: [CGFloat], fallbackWidth: CGFloat = 1728) -> CGFloat {
        let widest = screenWidths.max() ?? fallbackWidth
        return max(500, min(widest * 2, 10_000))
    }

    static func isPlaced(_ origin: CGPoint?) -> Bool {
        guard let origin else { return false }
        return origin != .zero
    }

    static func isItem(_ item: CGPoint?, onHiddenSideOf boundary: CGPoint?, leftToRight: Bool) -> Bool {
        guard let item, let boundary, isPlaced(item), isPlaced(boundary) else { return false }
        return leftToRight ? boundary.x >= item.x : boundary.x <= item.x
    }

    // MARK: - Menu Bar Band Hit Test

    static func isPointInMenuBar(_ point: CGPoint,
                                 screenFrames: [CGRect],
                                 barHeight: CGFloat = 32) -> Bool {
        let height = max(24, barHeight)
        return screenFrames.contains { frame in
            point.x >= frame.minX && point.x <= frame.maxX
                && point.y <= frame.maxY && point.y >= frame.maxY - height
        }
    }

    // MARK: - macOS 27+ Native Visibility Helpers

    static func projected(_ frame: CGRect,
                          from source: MenuBarHideDisplay,
                          to target: MenuBarHideDisplay,
                          isLTR: Bool) -> CGRect {
        guard source != target else { return frame }
        let dx = isLTR ? target.appKitFrame.maxX - source.appKitFrame.maxX
                       : target.appKitFrame.minX - source.appKitFrame.minX
        return frame.offsetBy(dx: dx, dy: 0)
    }

    /// Classifies every app in `inventory` into `.visible` or `.hidden`
    /// relative to `boundaryFrame`. Unreadable items fail open as `.visible`.
    /// When an app owns multiple icons, `.visible` wins.
    static func resolveSections(inventory: [MenuBarHideInventoryItem],
                                boundaryFrame: CGRect,
                                displays: [MenuBarHideDisplay] = [],
                                isLTR: Bool,
                                ownBundleIdentifier: String?) -> [String: MenuBarHideSection] {
        var sections: [String: MenuBarHideSection] = [:]
        let arrowDisplay = MenuBarHideDisplay.containing(appKitFrame: boundaryFrame, in: displays)

        for item in inventory {
            if let ownBundleIdentifier, item.bundleIdentifier == ownBundleIdentifier {
                continue
            }

            let section: MenuBarHideSection
            if item.isUnreadable {
                section = .visible
            } else if let arrowDisplay {
                if let itemDisplay = MenuBarHideDisplay.containing(accessibilityFrame: item.frame, in: displays) {
                    let projectedBoundary = projected(boundaryFrame, from: arrowDisplay, to: itemDisplay, isLTR: isLTR)
                    section = isFrameOnVisibleSide(item.frame, boundary: projectedBoundary, isLTR: isLTR) ? .visible : .hidden
                } else {
                    section = .visible
                }
            } else {
                section = isFrameOnVisibleSide(item.frame, boundary: boundaryFrame, isLTR: isLTR) ? .visible : .hidden
            }

            guard var bundle = item.bundleIdentifier else { continue }
            if systemItemOwners.contains(bundle) {
                guard let sysID = item.systemIdentifier,
                      !extrasKeptBySystemItem.contains(sysID) else {
                    continue
                }
                bundle = systemExtrasBundle
            }

            sections[bundle] = min(sections[bundle] ?? section, section)
        }
        return sections
    }

    static func resolveAllowedBundles(inventory: [MenuBarHideInventoryItem],
                                      boundaryFrame: CGRect,
                                      displays: [MenuBarHideDisplay] = [],
                                      isLTR: Bool,
                                      ownBundleIdentifier: String?) -> (allowed: [String], hidden: [String]) {
        let sections = resolveSections(
            inventory: inventory,
            boundaryFrame: boundaryFrame,
            displays: displays,
            isLTR: isLTR,
            ownBundleIdentifier: ownBundleIdentifier
        )
        var allowedSet = Set(sections.filter { $0.value == .visible }.map(\.key))
        if let ownBundleIdentifier {
            allowedSet.insert(ownBundleIdentifier)
        }
        let hidden = sections.filter { $0.value == .hidden }.map(\.key).sorted()
        return (allowed: allowedSet.sorted(), hidden: hidden)
    }

    static func isFrameOnVisibleSide(_ frame: CGRect, boundary: CGRect, isLTR: Bool) -> Bool {
        let delta = isLTR ? frame.midX - boundary.midX : boundary.midX - frame.midX
        return delta > 0
    }

    static func isInApplicationsFolder(
        _ bundleURL: URL,
        applicationFolders: [URL] = FileManager.default.urls(for: .applicationDirectory, in: .localDomainMask)
            + FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask)
    ) -> Bool {
        let path = bundleURL.resolvingSymlinksInPath().standardizedFileURL.path
        return applicationFolders.contains { folder in
            path.hasPrefix(folder.resolvingSymlinksInPath().standardizedFileURL.path + "/")
        }
    }

    // MARK: - Sensitive Apps Storage

    static func parseBundleSet(_ raw: String?) -> Set<String> {
        guard let raw, !raw.isEmpty else { return [] }
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
    }

    static func encodeBundleSet(_ bundles: Set<String>) -> String {
        bundles.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.sorted().joined(separator: ",")
    }
}
