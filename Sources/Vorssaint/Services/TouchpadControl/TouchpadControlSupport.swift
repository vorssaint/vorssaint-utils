// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum TouchpadEdge: String, CaseIterable, Codable, Identifiable {
    case right
    case left
    case bottom
    case top

    var id: String { rawValue }

    var isVertical: Bool { self == .left || self == .right }
    var isHorizontal: Bool { !isVertical }

    func title(in strings: TouchpadControlStrings) -> String {
        switch self {
        case .right: return strings.edgeRightTitle
        case .left: return strings.edgeLeftTitle
        case .bottom: return strings.edgeBottomTitle
        case .top: return strings.edgeTopTitle
        }
    }

    func hint(in strings: TouchpadControlStrings) -> String {
        switch self {
        case .right: return strings.edgeRightHint
        case .left: return strings.edgeLeftHint
        case .bottom: return strings.edgeBottomHint
        case .top: return strings.edgeTopHint
        }
    }

    var shortNameSymbol: String {
        switch self {
        case .right: return "sidebar.right"
        case .left: return "sidebar.left"
        case .bottom: return "arrow.down"
        case .top: return "arrow.up"
        }
    }

    var negativeDirectionSymbol: String {
        isVertical ? "arrow.down" : "arrow.left"
    }

    var positiveDirectionSymbol: String {
        isVertical ? "arrow.up" : "arrow.right"
    }

    var axisSymbol: String {
        isVertical ? "arrow.up.arrow.down" : "arrow.left.arrow.right"
    }

    var actionKey: String {
        switch self {
        case .right: return DefaultsKey.touchpadControlRightAction
        case .left: return DefaultsKey.touchpadControlLeftAction
        case .bottom: return DefaultsKey.touchpadControlBottomAction
        case .top: return DefaultsKey.touchpadControlTopAction
        }
    }

    var reversedKey: String {
        switch self {
        case .right: return DefaultsKey.touchpadControlRightReversed
        case .left: return DefaultsKey.touchpadControlLeftReversed
        case .bottom: return DefaultsKey.touchpadControlBottomReversed
        case .top: return DefaultsKey.touchpadControlTopReversed
        }
    }

    var defaultAction: TouchpadEdgeAction {
        switch self {
        case .right: return .volume
        case .left: return .displayBrightness
        case .bottom: return .playbackSeek
        case .top: return .switchSpaces
        }
    }

    func customShortcutStorageKey(positive: Bool) -> String {
        "\(rawValue).\(positive ? "positive" : "negative")"
    }

    func payloadStorageKey(for action: TouchpadEdgeAction, positive: Bool) -> String {
        "\(rawValue).\(action.rawValue).\(positive ? "positive" : "negative")"
    }
}

enum TouchpadActionCategory: String, CaseIterable, Identifiable {
    case off
    case audioDisplay
    case media
    case spacesDesktop
    case windowManagement
    case navigationEditing
    case systemTools
    case automation

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .off: return "nosign"
        case .audioDisplay: return "speaker.wave.2"
        case .media: return "playpause"
        case .spacesDesktop: return "rectangle.3.group"
        case .windowManagement: return "rectangle.lefthalf.inset.filled"
        case .navigationEditing: return "arrow.left.arrow.right"
        case .systemTools: return "wrench.and.screwdriver"
        case .automation: return "sparkles"
        }
    }

    func title(in strings: TouchpadControlStrings) -> String {
        switch self {
        case .off: return strings.actionNone
        case .audioDisplay: return strings.categoryAudioDisplay
        case .media: return strings.categoryMedia
        case .spacesDesktop: return strings.categorySpacesDesktop
        case .windowManagement: return strings.categoryWindowManagement
        case .navigationEditing: return strings.categoryNavigationEditing
        case .systemTools: return strings.categorySystemTools
        case .automation: return strings.categoryAutomation
        }
    }

    var actions: [TouchpadEdgeAction] {
        TouchpadEdgeAction.allCases.filter { $0.category == self }
    }
}

enum TouchpadEdgeAction: String, CaseIterable, Codable, Identifiable {
    case none

    // Audio & Display
    case volume
    case volumeMute
    case micMute
    case displayBrightness
    case keyboardBrightness
    case darkMode

    // Media & Video
    case playbackSeek
    case playbackSkip10s
    case mediaSeek
    case playbackSpeed
    case mediaTrack
    case mediaPlayPause
    case mediaRewindFastForward

    // Spaces & Desktop
    case switchSpaces
    case missionControlExpose
    case showDesktop
    case spotlightSearch
    case appSwitcher

    // Window Management
    case windowSnapHalf
    case windowSnapThirds
    case windowMaximizeRestore
    case windowMoveDisplay
    case windowMinimizeHide

    // Apps & Navigation
    case switchTabs
    case navigateHistory
    case cycleWindows
    case zoom
    case pageScroll
    case scroll
    case undoRedo

    // System & Quick Tools
    case screenshot
    case emojiPicker
    case keepAwake
    case desktopIcons
    case hiddenFiles
    case lockScreen
    case sleepDisplay
    case screenSaver

    // Automation & Custom
    case customShortcut
    case macOSShortcut
    case launchApp
    case openURL

    var id: String { rawValue }

    var category: TouchpadActionCategory {
        switch self {
        case .none:
            return .off
        case .volume, .volumeMute, .micMute, .displayBrightness, .keyboardBrightness, .darkMode:
            return .audioDisplay
        case .playbackSeek, .playbackSkip10s, .mediaSeek, .playbackSpeed, .mediaTrack, .mediaPlayPause,
             .mediaRewindFastForward:
            return .media
        case .switchSpaces, .missionControlExpose, .showDesktop, .spotlightSearch, .appSwitcher:
            return .spacesDesktop
        case .windowSnapHalf, .windowSnapThirds, .windowMaximizeRestore, .windowMoveDisplay, .windowMinimizeHide:
            return .windowManagement
        case .switchTabs, .navigateHistory, .cycleWindows, .zoom, .pageScroll, .scroll, .undoRedo:
            return .navigationEditing
        case .screenshot, .emojiPicker, .keepAwake, .desktopIcons, .hiddenFiles,
             .lockScreen, .sleepDisplay, .screenSaver:
            return .systemTools
        case .customShortcut, .macOSShortcut, .launchApp, .openURL:
            return .automation
        }
    }

    var supportsCustomPayload: Bool {
        self == .macOSShortcut || self == .launchApp || self == .openURL
    }

    enum Cadence {
        case continuousFine
        case continuousStepped
        case discreteCooldown(TimeInterval)
        case oneShot
    }

    var cadence: Cadence {
        switch self {
        case .volume, .displayBrightness, .keyboardBrightness, .scroll:
            return .continuousFine
        case .playbackSeek, .playbackSkip10s, .mediaSeek, .playbackSpeed, .mediaRewindFastForward,
             .switchTabs, .navigateHistory, .cycleWindows, .zoom, .pageScroll, .customShortcut:
            return .continuousStepped
        case .switchSpaces, .mediaTrack, .volumeMute, .darkMode, .appSwitcher,
             .windowSnapHalf, .windowSnapThirds, .windowMaximizeRestore, .windowMoveDisplay, .undoRedo:
            return .discreteCooldown(0.35)
        case .none, .micMute, .mediaPlayPause, .missionControlExpose, .showDesktop, .spotlightSearch,
             .windowMinimizeHide, .screenshot, .emojiPicker, .keepAwake, .desktopIcons, .hiddenFiles,
             .lockScreen, .sleepDisplay, .screenSaver, .macOSShortcut, .launchApp, .openURL:
            return .oneShot
        }
    }

    var symbolName: String {
        switch self {
        case .none: return "nosign"
        case .volume: return "speaker.wave.2"
        case .volumeMute: return "speaker.slash"
        case .micMute: return "mic.slash"
        case .displayBrightness: return "sun.max"
        case .keyboardBrightness: return "keyboard"
        case .darkMode: return "moon.stars"
        case .playbackSeek: return "gobackward.5"
        case .playbackSkip10s: return "goforward.10"
        case .mediaSeek: return "timeline.selection"
        case .playbackSpeed: return "gauge.with.needle"
        case .mediaTrack: return "forward.end"
        case .mediaPlayPause: return "playpause"
        case .mediaRewindFastForward: return "backward.frame"
        case .switchSpaces: return "rectangle.split.3x1"
        case .missionControlExpose: return "rectangle.3.group"
        case .showDesktop: return "desktopcomputer"
        case .spotlightSearch: return "magnifyingglass"
        case .appSwitcher: return "rectangle.on.rectangle.angled"
        case .windowSnapHalf: return "rectangle.lefthalf.inset.filled"
        case .windowSnapThirds: return "square.split.2x1"
        case .windowMaximizeRestore: return "arrow.up.left.and.arrow.down.right"
        case .windowMoveDisplay: return "display.2"
        case .windowMinimizeHide: return "arrow.down.right.and.arrow.up.left"
        case .switchTabs: return "square.on.square"
        case .navigateHistory: return "arrow.left.arrow.right"
        case .cycleWindows: return "macwindow.on.rectangle"
        case .zoom: return "plus.magnifyingglass"
        case .pageScroll: return "arrow.up.and.down.text.horizontal"
        case .scroll: return "arrow.up.and.down"
        case .undoRedo: return "arrow.uturn.backward"
        case .screenshot: return "camera.viewfinder"
        case .emojiPicker: return "face.smiling"
        case .keepAwake: return "cup.and.saucer"
        case .desktopIcons: return "eye.slash"
        case .hiddenFiles: return "eye"
        case .lockScreen: return "lock"
        case .sleepDisplay: return "moon.zzz"
        case .screenSaver: return "sparkles.tv"
        case .customShortcut: return "command"
        case .macOSShortcut: return "sparkles"
        case .launchApp: return "app.badge"
        case .openURL: return "link"
        }
    }

    func title(in strings: TouchpadControlStrings) -> String {
        switch self {
        case .none: return strings.actionNone
        case .volume: return strings.actionVolume
        case .volumeMute: return strings.actionVolumeMute
        case .micMute: return strings.actionMicMute
        case .displayBrightness: return strings.actionDisplayBrightness
        case .keyboardBrightness: return strings.actionKeyboardBrightness
        case .darkMode: return strings.actionDarkMode
        case .playbackSeek: return strings.actionPlaybackSeek
        case .playbackSkip10s: return strings.actionPlaybackSkip10s
        case .mediaSeek: return strings.actionMediaSeek
        case .playbackSpeed: return strings.actionPlaybackSpeed
        case .mediaTrack: return strings.actionMediaTrack
        case .mediaPlayPause: return strings.actionMediaPlayPause
        case .mediaRewindFastForward: return strings.actionMediaRewindFastForward
        case .switchSpaces: return strings.actionSwitchSpaces
        case .missionControlExpose: return strings.actionMissionControlExpose
        case .showDesktop: return strings.actionShowDesktop
        case .spotlightSearch: return strings.actionSpotlightSearch
        case .appSwitcher: return strings.actionAppSwitcher
        case .windowSnapHalf: return strings.actionWindowSnapHalf
        case .windowSnapThirds: return strings.actionWindowSnapThirds
        case .windowMaximizeRestore: return strings.actionWindowMaximizeRestore
        case .windowMoveDisplay: return strings.actionWindowMoveDisplay
        case .windowMinimizeHide: return strings.actionWindowMinimizeHide
        case .switchTabs: return strings.actionSwitchTabs
        case .navigateHistory: return strings.actionNavigateHistory
        case .cycleWindows: return strings.actionCycleWindows
        case .zoom: return strings.actionZoom
        case .pageScroll: return strings.actionPageScroll
        case .scroll: return strings.actionScroll
        case .undoRedo: return strings.actionUndoRedo
        case .screenshot: return strings.actionScreenshot
        case .emojiPicker: return strings.actionEmojiPicker
        case .keepAwake: return strings.actionKeepAwake
        case .desktopIcons: return strings.actionDesktopIcons
        case .hiddenFiles: return strings.actionHiddenFiles
        case .lockScreen: return strings.actionLockScreen
        case .sleepDisplay: return strings.actionSleepDisplay
        case .screenSaver: return strings.actionScreenSaver
        case .customShortcut: return strings.actionCustomShortcut
        case .macOSShortcut: return strings.actionMacOSShortcut
        case .launchApp: return strings.actionLaunchApp
        case .openURL: return strings.actionOpenURL
        }
    }

    func directionLabels(in strings: TouchpadControlStrings,
                         edge: TouchpadEdge? = nil) -> (negative: String, positive: String) {
        switch self {
        case .none: return ("—", "—")
        case .volume: return ("−", "+")
        case .volumeMute: return (strings.hudMuted, strings.hudUnmuted)
        case .micMute: return (strings.actionMicMute, strings.actionMicMute)
        case .displayBrightness: return ("−", "+")
        case .keyboardBrightness: return ("−", "+")
        case .darkMode: return (strings.hudLightMode, strings.hudDarkMode)
        case .playbackSeek: return (strings.hudSeekBackward, strings.hudSeekForward)
        case .playbackSkip10s: return (strings.hudSkipBackward10s, strings.hudSkipForward10s)
        case .mediaSeek: return (strings.hudSeekBackward, strings.hudSeekForward)
        case .playbackSpeed: return (strings.hudSpeedDown, strings.hudSpeedUp)
        case .mediaTrack: return (strings.hudPreviousTrack, strings.hudNextTrack)
        case .mediaPlayPause: return (strings.hudPlayPause, strings.hudPlayPause)
        case .mediaRewindFastForward: return (strings.hudSeekBackward, strings.hudSeekForward)
        case .switchSpaces: return (strings.hudSpaceLeft, strings.hudSpaceRight)
        case .missionControlExpose: return (strings.hudAppExpose, strings.hudMissionControl)
        case .showDesktop: return (strings.hudShowDesktop, strings.hudShowDesktop)
        case .spotlightSearch: return (strings.hudSpotlight, strings.hudSpotlight)
        case .appSwitcher: return (strings.hudPreviousApp, strings.hudNextApp)
        case .windowSnapHalf:
            if edge?.isVertical == true {
                return (strings.hudSnapBottomHalf, strings.hudSnapTopHalf)
            }
            return (strings.hudSnapLeftHalf, strings.hudSnapRightHalf)
        case .windowSnapThirds:
            if edge?.isVertical == true {
                return (strings.hudSnapBottomThird, strings.hudSnapTopThird)
            }
            return (strings.hudSnapLeftThird, strings.hudSnapRightThird)
        case .windowMaximizeRestore: return (strings.hudRestoreWindow, strings.hudMaximizeWindow)
        case .windowMoveDisplay: return (strings.hudPrevDisplay, strings.hudNextDisplay)
        case .windowMinimizeHide: return (strings.hudMinimizeWindow, strings.hudHideApp)
        case .switchTabs: return (strings.hudPreviousTab, strings.hudNextTab)
        case .navigateHistory: return (strings.hudBack, strings.hudForward)
        case .cycleWindows: return (strings.hudCycleWindows, strings.hudCycleWindows)
        case .zoom: return (strings.hudZoomOut, strings.hudZoomIn)
        case .pageScroll: return (strings.hudPageDown, strings.hudPageUp)
        case .scroll: return ("−", "+")
        case .undoRedo: return (strings.hudUndo, strings.hudRedo)
        case .screenshot: return (strings.hudScreenshotArea, strings.hudScreenshotMenu)
        case .emojiPicker: return (strings.actionEmojiPicker, strings.actionEmojiPicker)
        case .keepAwake: return (strings.actionKeepAwake, strings.actionKeepAwake)
        case .desktopIcons: return (strings.actionDesktopIcons, strings.actionDesktopIcons)
        case .hiddenFiles: return (strings.actionHiddenFiles, strings.actionHiddenFiles)
        case .lockScreen: return (strings.hudLockScreen, strings.hudLockScreen)
        case .sleepDisplay: return (strings.hudSleepDisplay, strings.hudSleepDisplay)
        case .screenSaver: return (strings.hudScreenSaver, strings.hudScreenSaver)
        case .customShortcut, .macOSShortcut, .launchApp, .openURL:
            return (strings.decreaseShortcutLabel, strings.increaseShortcutLabel)
        }
    }
}

/// Discovered shortcut from the user's macOS Shortcuts app (`/usr/bin/shortcuts`).
struct MacOSShortcutInfo: Equatable, Hashable, Identifiable {
    let id: String
    let name: String

    /// Rejects CLI flag lookalikes (`-...`) and control characters so external or
    /// backed-up payloads can never inject flags into `/usr/bin/shortcuts`.
    static func isSafeArgument(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed.count <= 256,
              !trimmed.hasPrefix("-"),
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return false }
        return true
    }

    var storageValue: String {
        guard !id.isEmpty, id != name else { return name }
        return "v1|\(id)|\(name)"
    }

    static func decode(storageValue: String?) -> MacOSShortcutInfo? {
        guard let raw = storageValue?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        if raw.hasPrefix("v1|") {
            let remainder = raw.dropFirst(3)
            guard let sep = remainder.firstIndex(of: "|") else { return nil }
            let id = String(remainder[..<sep]).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = String(remainder[remainder.index(after: sep)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedID = id
            let resolvedName = name.isEmpty ? id : name
            guard (resolvedID.isEmpty || UUID(uuidString: resolvedID) != nil),
                  isSafeArgument(resolvedName) else { return nil }
            return MacOSShortcutInfo(id: resolvedID, name: resolvedName)
        }
        guard isSafeArgument(raw) else { return nil }
        return MacOSShortcutInfo(id: "", name: raw)
    }

    /// Parses output from `/usr/bin/shortcuts list --show-identifiers` (and plain `list`).
    static func parseListOutput(_ output: String) -> [MacOSShortcutInfo] {
        var result: [MacOSShortcutInfo] = []
        var seen = Set<String>()
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let item: MacOSShortcutInfo
            if line.hasSuffix(")"),
               let openParen = line.range(of: " (", options: .backwards) {
                let candidateID = String(line[openParen.upperBound..<line.index(before: line.endIndex)])
                let candidateName = String(line[..<openParen.lowerBound])
                    .trimmingCharacters(in: .whitespaces)
                if UUID(uuidString: candidateID) != nil, isSafeArgument(candidateName) {
                    item = MacOSShortcutInfo(id: candidateID, name: candidateName)
                } else if isSafeArgument(line) {
                    item = MacOSShortcutInfo(id: line, name: line)
                } else {
                    continue
                }
            } else if isSafeArgument(line) {
                item = MacOSShortcutInfo(id: line, name: line)
            } else {
                continue
            }

            let dedupKey = item.id.isEmpty ? item.name.lowercased() : item.id.lowercased()
            if seen.insert(dedupKey).inserted {
                result.append(item)
            }
        }
        return result.sorted {
            $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }
}

/// Curated one-click starter layouts in Touchpad Control Settings.
enum TouchpadControlPreset: String, CaseIterable, Identifiable {
    case defaultMediaSpaces
    case videoEditor
    case windowMaster
    case powerAutomation

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .defaultMediaSpaces: return "hand.point.up.left"
        case .videoEditor: return "playpause"
        case .windowMaster: return "rectangle.lefthalf.inset.filled"
        case .powerAutomation: return "sparkles"
        }
    }

    func title(in strings: TouchpadControlStrings) -> String {
        switch self {
        case .defaultMediaSpaces: return strings.presetDefault
        case .videoEditor: return strings.presetVideoEditor
        case .windowMaster: return strings.presetWindowMaster
        case .powerAutomation: return strings.presetPowerAutomation
        }
    }

    func edgeActions() -> [TouchpadEdge: TouchpadEdgeAction] {
        switch self {
        case .defaultMediaSpaces:
            return [.right: .volume, .left: .displayBrightness, .bottom: .playbackSeek, .top: .switchSpaces]
        case .videoEditor:
            return [.right: .volume, .left: .playbackSpeed, .bottom: .playbackSeek, .top: .playbackSkip10s]
        case .windowMaster:
            return [.right: .volume, .left: .displayBrightness, .bottom: .windowSnapHalf, .top: .windowMaximizeRestore]
        case .powerAutomation:
            return [.right: .volume, .left: .darkMode, .bottom: .switchTabs, .top: .missionControlExpose]
        }
    }
}

/// Maps Touchpad Control window actions to `WindowLayoutAction` respecting edge axis.
enum TouchpadWindowPlacement {
    static func layoutAction(for action: TouchpadEdgeAction,
                             edge: TouchpadEdge,
                             direction: Int) -> WindowLayoutAction? {
        switch action {
        case .windowSnapHalf:
            if edge.isHorizontal {
                return direction < 0 ? .leftHalf : .rightHalf
            }
            return direction < 0 ? .bottomHalf : .topHalf
        case .windowSnapThirds:
            if edge.isHorizontal {
                return direction < 0 ? .leftThird : .rightThird
            }
            return direction < 0 ? .bottomThird : .topThird
        case .windowMaximizeRestore:
            return direction > 0 ? .maximize : .restore
        case .windowMoveDisplay:
            return direction > 0 ? .nextDisplay : .previousDisplay
        default:
            return nil
        }
    }
}

struct TouchpadEdgeZone: Equatable {
    static let depthRange = 6...38
    static let spanMinLength = 25

    var depthPercent: Int
    var startPercent: Int
    var endPercent: Int

    init(depthPercent: Int = TouchpadControlConfig.defaultEdgeWidth,
         startPercent: Int = 0,
         endPercent: Int = 100) {
        let clampedDepth = min(max(depthPercent, Self.depthRange.lowerBound), Self.depthRange.upperBound)
        let clampedStart = min(max(startPercent, 0), 100 - Self.spanMinLength)
        let clampedEnd = min(max(endPercent, clampedStart + Self.spanMinLength), 100)
        self.depthPercent = clampedDepth
        self.startPercent = clampedStart
        self.endPercent = clampedEnd
    }

    init?(storageValue: String) {
        let parts = storageValue
            .split(separator: ",", omittingEmptySubsequences: false)
            .compactMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
        guard parts.count == 3 else { return nil }
        self.init(depthPercent: parts[0], startPercent: parts[1], endPercent: parts[2])
    }

    static func `default`(depthPercent: Int = TouchpadControlConfig.defaultEdgeWidth) -> TouchpadEdgeZone {
        TouchpadEdgeZone(depthPercent: depthPercent, startPercent: 0, endPercent: 100)
    }

    var isDefault: Bool {
        depthPercent == TouchpadControlConfig.defaultEdgeWidth && startPercent == 0 && endPercent == 100
    }

    var storageValue: String {
        "\(depthPercent),\(startPercent),\(endPercent)"
    }

    /// Checks whether a normalized `(x, y)` trackpad coordinate (`0...1`,
    /// `(0, 0)` bottom-left, `(1, 1)` top-right) falls inside this zone.
    func contains(point: (x: Float, y: Float), on edge: TouchpadEdge) -> Bool {
        let depth = Float(depthPercent) / 100.0
        let lo = Float(startPercent) / 100.0
        let hi = Float(endPercent) / 100.0
        switch edge {
        case .right:
            return point.x >= 1.0 - depth && point.y >= lo && point.y <= hi
        case .left:
            return point.x <= depth && point.y >= lo && point.y <= hi
        case .bottom:
            return point.y <= depth && point.x >= lo && point.x <= hi
        case .top:
            return point.y >= 1.0 - depth && point.x >= lo && point.x <= hi
        }
    }
}

struct TouchpadEdgeConfig: Equatable {
    var action: TouchpadEdgeAction
    var reversed: Bool
    var negativeShortcut: GlobalShortcut?
    var positiveShortcut: GlobalShortcut?
    var negativePayload: String?
    var positivePayload: String?
    var zone: TouchpadEdgeZone = .default()

    /// Returns the stored payload for the swipe direction. Automation actions
    /// (`macOSShortcut`, `launchApp`, `openURL`) fall back to the primary
    /// payload so picking a single target immediately works on either swipe.
    func resolvedPayload(directionPositive: Bool) -> String? {
        if directionPositive {
            return positivePayload ?? (action.supportsCustomPayload ? negativePayload : nil)
        }
        return negativePayload ?? (action.supportsCustomPayload ? positivePayload : nil)
    }
}

struct TouchpadControlConfig: Equatable {
    static let fingerCountOptions = [1, 2]
    static let edgeWidthRange = 8...24
    static let defaultEdgeWidth = 14
    static let sensitivityRange = 10...100
    static let defaultSensitivity = 50

    var fingerCount: Int
    var edgeWidthFraction: Float
    var sensitivity: Int
    var showHUD: Bool
    var edges: [TouchpadEdge: TouchpadEdgeConfig]

    static func sanitizedFingerCount(_ raw: Int) -> Int {
        raw == 2 ? 2 : 1
    }

    static func sanitizedEdgeWidthPercent(_ raw: Int) -> Int {
        let value = raw == 0 ? defaultEdgeWidth : raw
        return min(max(value, edgeWidthRange.lowerBound), edgeWidthRange.upperBound)
    }

    static func sanitizedSensitivity(_ raw: Int) -> Int {
        let value = raw == 0 ? defaultSensitivity : raw
        return min(max(value, sensitivityRange.lowerBound), sensitivityRange.upperBound)
    }

    static let validCustomShortcutKeys: Set<String> = Set(
        TouchpadEdge.allCases.flatMap {
            [$0.customShortcutStorageKey(positive: false), $0.customShortcutStorageKey(positive: true)]
        }
    )

    static let allowedURLSchemes: Set<String> = ["https", "http", "shortcuts"]

    static func decodeCustomShortcuts(_ raw: [String: String]?) -> [String: GlobalShortcut] {
        guard let raw else { return [:] }
        var result: [String: GlobalShortcut] = [:]
        for (key, value) in raw where validCustomShortcutKeys.contains(key) {
            if let shortcut = GlobalShortcut(storageValue: value, requiringModifier: false),
               shortcut.hasUsableKeyCode {
                result[key] = shortcut
            }
        }
        return result
    }

    static func encodeCustomShortcuts(_ shortcuts: [String: GlobalShortcut]) -> [String: String] {
        var result: [String: String] = [:]
        for (key, shortcut) in shortcuts
        where validCustomShortcutKeys.contains(key) && shortcut.hasPrintableKey && shortcut.hasUsableKeyCode {
            result[key] = shortcut.storageValue
        }
        return result
    }

    static func decodeEdgeZones(_ raw: [String: String]?) -> [TouchpadEdge: TouchpadEdgeZone] {
        guard let raw else { return [:] }
        var result: [TouchpadEdge: TouchpadEdgeZone] = [:]
        for (key, value) in raw {
            if let edge = TouchpadEdge(rawValue: key),
               let zone = TouchpadEdgeZone(storageValue: value) {
                result[edge] = zone
            }
        }
        return result
    }

    static func encodeEdgeZones(_ zones: [TouchpadEdge: TouchpadEdgeZone]) -> [String: String] {
        var result: [String: String] = [:]
        for (edge, zone) in zones {
            result[edge.rawValue] = zone.storageValue
        }
        return result
    }

    static func actionFromPayloadStorageKey(_ key: String) -> TouchpadEdgeAction? {
        let parts = key.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              TouchpadEdge(rawValue: String(parts[0])) != nil,
              let action = TouchpadEdgeAction(rawValue: String(parts[1])),
              action.supportsCustomPayload,
              parts[2] == "positive" || parts[2] == "negative"
        else { return nil }
        return action
    }

    static func decodeActionPayloads(_ raw: [String: String]?) -> [String: String] {
        sanitizedActionPayloads(raw, allowLaunchApps: true)
    }

    /// Validates stored payloads by key type; backups and portable exports set
    /// `allowLaunchApps: false` so machine-local paths never cross Macs.
    static func sanitizedActionPayloads(_ raw: [String: String]?,
                                        allowLaunchApps: Bool) -> [String: String] {
        guard let raw else { return [:] }
        var result: [String: String] = [:]
        for (key, value) in raw {
            guard let action = actionFromPayloadStorageKey(key) else { continue }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
            else { continue }
            switch action {
            case .macOSShortcut:
                guard let info = MacOSShortcutInfo.decode(storageValue: trimmed) else { continue }
                result[key] = info.storageValue
            case .openURL:
                guard let normalized = normalizedURLString(trimmed) else { continue }
                result[key] = normalized
            case .launchApp:
                guard allowLaunchApps, trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") else { continue }
                result[key] = trimmed
            default:
                continue
            }
        }
        return result
    }

    /// Resolves and verifies a stored `.launchApp` path refers to an actual
    /// macOS application bundle rather than an arbitrary executable binary.
    static func validatedAppBundleURL(from rawPath: String?) -> URL? {
        guard let trimmed = rawPath?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.hasPrefix("/") || trimmed.hasPrefix("~/") else { return nil }
        let expanded = (trimmed as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") else { return nil }
        let resolved = URL(fileURLWithPath: expanded).resolvingSymlinksInPath().standardizedFileURL
        guard resolved.pathExtension.lowercased() == "app" else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory),
              isDirectory.boolValue,
              let values = try? resolved.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
              values.isDirectory == true || values.isPackage == true,
              let bundleID = Bundle(url: resolved)?.bundleIdentifier,
              !bundleID.isEmpty
        else { return nil }
        return resolved
    }

    /// Normalizes a user-entered URL or bare domain while allowing strictly
    /// `https`, `http`, and `shortcuts` schemes with a non-empty host.
    static func normalizedURLString(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed.count <= 2048,
              !trimmed.contains(where: { $0.isWhitespace }),
              !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        if trimmed.contains("://"),
           let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           allowedURLSchemes.contains(scheme),
           let host = url.host, !host.isEmpty {
            return trimmed
        }
        guard !trimmed.contains(":"), trimmed.contains(".") else { return nil }
        let prefixed = "https://" + trimmed
        guard let url = URL(string: prefixed),
              let host = url.host, !host.isEmpty else { return nil }
        return prefixed
    }

    static func fromDefaults(_ defaults: UserDefaults = .standard) -> TouchpadControlConfig {
        let fingerCount = sanitizedFingerCount(defaults.integer(forKey: DefaultsKey.touchpadControlFingerCount))
        let widthPercent = sanitizedEdgeWidthPercent(defaults.integer(forKey: DefaultsKey.touchpadControlEdgeWidth))
        let sensitivity = sanitizedSensitivity(defaults.integer(forKey: DefaultsKey.touchpadControlSensitivity))
        let showHUD = defaults.object(forKey: DefaultsKey.touchpadControlShowHUD) as? Bool ?? true
        let shortcuts = decodeCustomShortcuts(
            defaults.dictionary(forKey: DefaultsKey.touchpadControlCustomShortcuts) as? [String: String]
        )
        let payloads = decodeActionPayloads(
            defaults.dictionary(forKey: DefaultsKey.touchpadControlActionPayloads) as? [String: String]
        )
        let edgeZones = decodeEdgeZones(
            defaults.dictionary(forKey: DefaultsKey.touchpadControlEdgeZones) as? [String: String]
        )

        var edgeMap: [TouchpadEdge: TouchpadEdgeConfig] = [:]
        for edge in TouchpadEdge.allCases {
            let rawAction = defaults.string(forKey: edge.actionKey) ?? edge.defaultAction.rawValue
            let action = TouchpadEdgeAction(rawValue: rawAction) ?? edge.defaultAction
            let reversed = defaults.bool(forKey: edge.reversedKey)
            let zone = edgeZones[edge] ?? .default(depthPercent: widthPercent)
            edgeMap[edge] = TouchpadEdgeConfig(
                action: action,
                reversed: reversed,
                negativeShortcut: shortcuts[edge.customShortcutStorageKey(positive: false)],
                positiveShortcut: shortcuts[edge.customShortcutStorageKey(positive: true)],
                negativePayload: payloads[edge.payloadStorageKey(for: action, positive: false)],
                positivePayload: payloads[edge.payloadStorageKey(for: action, positive: true)],
                zone: zone
            )
        }
        return TouchpadControlConfig(
            fingerCount: fingerCount,
            edgeWidthFraction: Float(widthPercent) / 100.0,
            sensitivity: sensitivity,
            showHUD: showHUD,
            edges: edgeMap
        )
    }

    func config(for edge: TouchpadEdge) -> TouchpadEdgeConfig {
        let fallbackDepth = TouchpadControlConfig.sanitizedEdgeWidthPercent(
            Int((edgeWidthFraction * 100.0).rounded())
        )
        return edges[edge] ?? TouchpadEdgeConfig(
            action: edge.defaultAction,
            reversed: false,
            negativeShortcut: nil,
            positiveShortcut: nil,
            negativePayload: nil,
            positivePayload: nil,
            zone: .default(depthPercent: fallbackDepth)
        )
    }

    func zone(for edge: TouchpadEdge) -> TouchpadEdgeZone {
        config(for: edge).zone
    }
}

enum TouchpadControlSupport {
    /// Briefly ignore edge arming right after typing so palm brushes against
    /// the trackpad border while typing never misfire.
    static let keyboardIdleMargin: TimeInterval = 0.35
    /// Finger travel along an edge required to commit the gesture.
    static let lockDistance: Float = 0.024
    /// Maximum spread allowed for a 2-finger gesture so resting palm + cursor
    /// finger cannot pretend to be a 2-finger edge swipe.
    static let maxTwoFingerSpread: Float = 0.28
    /// Stale frame expiration (matches `MiddleClickSupport.fingerFreshness`).
    static let frameStaleInterval: TimeInterval = 0.50
    /// Minimum interval between stepped key bursts so rapid swipes feel crisp
    /// rather than dumping dozens of keystrokes in one millisecond.
    static let steppedKeyMinInterval: TimeInterval = 0.045
    /// Distance required to fire a one-shot action.
    static let oneShotThreshold: Float = 0.085

    enum SuppressionMode: Equatable {
        case none
        case cursor
        case scroll
    }

    struct Sample {
        let count: Int
        let center: (x: Float, y: Float)?
        let spread: Float
        let timestamp: TimeInterval
        let buttonPressed: Bool
        let secondsSinceLastKeyDown: TimeInterval

        init(count: Int,
             center: (x: Float, y: Float)?,
             spread: Float = 0,
             timestamp: TimeInterval,
             buttonPressed: Bool = false,
             secondsSinceLastKeyDown: TimeInterval = .infinity) {
            self.count = count
            self.center = center
            self.spread = spread
            self.timestamp = timestamp
            self.buttonPressed = buttonPressed
            self.secondsSinceLastKeyDown = secondsSinceLastKeyDown
        }
    }

    enum EventOutcome: Equatable {
        case none
        case step(edge: TouchpadEdge, action: TouchpadEdgeAction, direction: Int, steps: Int)
        case scroll(edge: TouchpadEdge, delta: Float)
    }

    /// Returns active edges containing the normalized trackpad coordinate `(x, y)`
    /// where `(0, 0)` is bottom-left and `(1, 1)` is top-right.
    static func matchingEdges(at point: (x: Float, y: Float),
                              config: TouchpadControlConfig) -> [TouchpadEdge] {
        var result: [TouchpadEdge] = []
        for edge in [TouchpadEdge.right, .left, .bottom, .top] {
            let edgeConfig = config.config(for: edge)
            if edgeConfig.action != .none, edgeConfig.zone.contains(point: point, on: edge) {
                result.append(edge)
            }
        }
        return result
    }

    static func stepDistance(for action: TouchpadEdgeAction, sensitivity: Int) -> Float {
        let clampedSensitivity = Float(TouchpadControlConfig.sanitizedSensitivity(sensitivity))
        let scale = 50.0 / clampedSensitivity
        switch action.cadence {
        case .continuousFine:
            return 0.028 * scale
        case .continuousStepped:
            return 0.085 * scale
        case .discreteCooldown:
            return 0.135 * scale
        case .oneShot:
            return oneShotThreshold * scale
        }
    }

    /// Pure state machine driving edge & corner gestures.
    struct Tracker {
        private enum Phase {
            case idle
            case pending(origin: (x: Float, y: Float), candidates: [TouchpadEdge])
            case active(edge: TouchpadEdge, lastPoint: (x: Float, y: Float))
            case ignored
        }

        private var phase: Phase = .idle
        private var accumulated: Float = 0
        private var lastTimestamp: TimeInterval?
        private var lastFiredAt: TimeInterval?
        private var oneShotFired = false

        var activeEdge: TouchpadEdge? {
            if case let .active(edge, _) = phase { return edge }
            return nil
        }

        func suppressionMode(fingerCount: Int) -> SuppressionMode {
            guard case .active = phase else { return .none }
            return fingerCount == 1 ? .cursor : .scroll
        }

        mutating func reset() {
            phase = .idle
            accumulated = 0
            lastTimestamp = nil
            lastFiredAt = nil
            oneShotFired = false
        }

        mutating func process(_ sample: Sample, config: TouchpadControlConfig) -> EventOutcome {
            guard sample.timestamp.isFinite else { reset(); return .none }
            if sample.count == 0 {
                reset()
                return .none
            }
            if let lastTimestamp,
               sample.timestamp < lastTimestamp || sample.timestamp - lastTimestamp > frameStaleInterval {
                reset()
            }
            lastTimestamp = sample.timestamp

            if sample.buttonPressed {
                phase = .ignored
                return .none
            }

            switch phase {
            case .ignored:
                return .none

            case .idle:
                if sample.count > config.fingerCount {
                    phase = .ignored
                    return .none
                }
                guard sample.count == config.fingerCount, let center = sample.center else {
                    return .none
                }
                guard sample.secondsSinceLastKeyDown >= keyboardIdleMargin else {
                    phase = .ignored
                    return .none
                }
                if config.fingerCount == 2, sample.spread > maxTwoFingerSpread {
                    phase = .ignored
                    return .none
                }
                let candidates = TouchpadControlSupport.matchingEdges(at: center, config: config)
                guard !candidates.isEmpty else {
                    phase = .ignored
                    return .none
                }
                phase = .pending(origin: center, candidates: candidates)
                return .none

            case let .pending(origin, candidates):
                guard sample.count == config.fingerCount, let center = sample.center else {
                    phase = .ignored
                    return .none
                }
                if config.fingerCount == 2, sample.spread > maxTwoFingerSpread {
                    phase = .ignored
                    return .none
                }
                let dx = center.x - origin.x
                let dy = center.y - origin.y
                let vertical = candidates.first(where: \.isVertical)
                let horizontal = candidates.first(where: \.isHorizontal)

                if let vertical, let horizontal {
                    guard max(abs(dx), abs(dy)) >= lockDistance else { return .none }
                    let chosen = abs(dy) >= abs(dx) ? vertical : horizontal
                    return lock(edge: chosen, origin: origin, current: center,
                                timestamp: sample.timestamp, config: config)
                } else if let vertical {
                    let inward = (vertical == .left && dx > 0) || (vertical == .right && dx < 0)
                    if inward, abs(dx) >= lockDistance, abs(dx) > abs(dy) * 1.15 {
                        phase = .ignored
                        return .none
                    }
                    guard abs(dy) >= lockDistance, abs(dy) >= abs(dx) * 1.05 else { return .none }
                    return lock(edge: vertical, origin: origin, current: center,
                                timestamp: sample.timestamp, config: config)
                } else if let horizontal {
                    let inward = (horizontal == .bottom && dy > 0) || (horizontal == .top && dy < 0)
                    if inward, abs(dy) >= lockDistance, abs(dy) > abs(dx) * 1.15 {
                        phase = .ignored
                        return .none
                    }
                    guard abs(dx) >= lockDistance, abs(dx) >= abs(dy) * 1.05 else { return .none }
                    return lock(edge: horizontal, origin: origin, current: center,
                                timestamp: sample.timestamp, config: config)
                } else {
                    phase = .ignored
                    return .none
                }

            case let .active(edge, lastPoint):
                guard sample.count == config.fingerCount, let center = sample.center else {
                    phase = .ignored
                    return .none
                }
                let rawDelta = edge.isVertical ? (center.y - lastPoint.y) : (center.x - lastPoint.x)
                phase = .active(edge: edge, lastPoint: center)
                return advanceActive(edge: edge, rawDelta: rawDelta,
                                     timestamp: sample.timestamp, config: config)
            }
        }

        private mutating func lock(edge: TouchpadEdge,
                                   origin: (x: Float, y: Float),
                                   current: (x: Float, y: Float),
                                   timestamp: TimeInterval,
                                   config: TouchpadControlConfig) -> EventOutcome {
            phase = .active(edge: edge, lastPoint: current)
            accumulated = 0
            oneShotFired = false
            lastFiredAt = nil
            let initialDelta = edge.isVertical ? (current.y - origin.y) : (current.x - origin.x)
            return advanceActive(edge: edge, rawDelta: initialDelta,
                                 timestamp: timestamp, config: config)
        }

        private mutating func advanceActive(edge: TouchpadEdge,
                                            rawDelta: Float,
                                            timestamp: TimeInterval,
                                            config: TouchpadControlConfig) -> EventOutcome {
            let edgeConfig = config.config(for: edge)
            let action = edgeConfig.action
            guard action != .none else { return .none }
            let signedDelta = edgeConfig.reversed ? -rawDelta : rawDelta
            guard signedDelta.isFinite else { return .none }

            if action == .scroll {
                guard abs(signedDelta) > 0.0001 else { return .none }
                return .scroll(edge: edge, delta: signedDelta)
            }

            accumulated += signedDelta
            let threshold = TouchpadControlSupport.stepDistance(for: action, sensitivity: config.sensitivity)

            switch action.cadence {
            case .oneShot:
                guard !oneShotFired, abs(accumulated) >= threshold else { return .none }
                oneShotFired = true
                return .step(edge: edge, action: action,
                             direction: accumulated >= 0 ? 1 : -1, steps: 1)

            case .discreteCooldown(let cooldown):
                if let lastFiredAt, timestamp - lastFiredAt < cooldown {
                    accumulated = min(max(accumulated, -threshold), threshold)
                    return .none
                }
                guard abs(accumulated) >= threshold else { return .none }
                let direction = accumulated >= 0 ? 1 : -1
                accumulated -= Float(direction) * threshold
                lastFiredAt = timestamp
                return .step(edge: edge, action: action, direction: direction, steps: 1)

            case .continuousFine:
                let rawSteps = Int(abs(accumulated) / threshold)
                guard rawSteps > 0 else { return .none }
                let direction = accumulated >= 0 ? 1 : -1
                let steps = min(rawSteps, 4)
                accumulated -= Float(direction * rawSteps) * threshold
                lastFiredAt = timestamp
                return .step(edge: edge, action: action, direction: direction, steps: steps)

            case .continuousStepped:
                if let lastFiredAt, timestamp - lastFiredAt < steppedKeyMinInterval {
                    accumulated = min(max(accumulated, -threshold * 2), threshold * 2)
                    return .none
                }
                let rawSteps = Int(abs(accumulated) / threshold)
                guard rawSteps > 0 else { return .none }
                let direction = accumulated >= 0 ? 1 : -1
                let steps = min(rawSteps, 3)
                accumulated -= Float(direction * rawSteps) * threshold
                lastFiredAt = timestamp
                return .step(edge: edge, action: action, direction: direction, steps: steps)
            }
        }
    }
}
