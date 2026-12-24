// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Which windows stay sharp while Focus Blur covers the rest of the screen.
enum FocusBlurMode: String, CaseIterable {
    /// Only the front app's topmost window stays sharp.
    case activeWindow
    /// Every visible window of the front app stays sharp.
    case wholeApp
    /// The few most recently used windows stay sharp, whichever apps own them.
    case recentWindows

    static func sanitized(_ raw: String?) -> FocusBlurMode {
        raw.flatMap(FocusBlurMode.init(rawValue:)) ?? .activeWindow
    }
}

/// The part of a window-server entry the overlay needs to place itself.
struct FocusBlurWindowInfo: Equatable {
    let number: Int
    let ownerPID: Int32
    let layer: Int
    let bounds: CGRect
    /// 0 for the invisible helper windows some apps keep on screen.
    let alpha: Double

    /// Menus, the Dock, status items and tiny helper windows are not what
    /// someone is working in.
    static let minimumSide: CGFloat = 100

    var isNormalWindow: Bool {
        layer == 0 && alpha > 0 && bounds.width > Self.minimumSide && bounds.height > Self.minimumSide
    }

    init(number: Int, ownerPID: Int32, layer: Int, bounds: CGRect, alpha: Double = 1) {
        self.number = number
        self.ownerPID = ownerPID
        self.layer = layer
        self.bounds = bounds
        self.alpha = alpha
    }

    /// Reads one `CGWindowListCopyWindowInfo` entry. Number, owner and layer
    /// need no Screen Recording permission, unlike window titles.
    init?(dictionary: [String: Any]) {
        guard let number = (dictionary[kCGWindowNumber as String] as? NSNumber)?.intValue,
              let ownerPID = (dictionary[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
              let layer = (dictionary[kCGWindowLayer as String] as? NSNumber)?.intValue
        else { return nil }
        var bounds = CGRect.zero
        if let box = dictionary[kCGWindowBounds as String] as? [String: CGFloat],
           let x = box["X"], let y = box["Y"], let width = box["Width"], let height = box["Height"] {
            bounds = CGRect(x: x, y: y, width: width, height: height)
        }
        let alpha = (dictionary[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1
        self.init(number: number, ownerPID: ownerPID, layer: layer, bounds: bounds, alpha: alpha)
    }
}

/// What Focus Blur does while an ignored app is in front.
enum FocusBlurAppRule: String, CaseIterable {
    /// Leave the overlay where it was; the app neither moves nor hides it.
    case keepInPlace
    /// Take the overlay away until the app is no longer in front.
    case hide
}

enum FocusBlurFrontDecision: Equatable {
    case reanchor, keepInPlace, hide
}

/// What one look at the window list does to the overlay.
enum FocusBlurPlacement: Equatable {
    case hide
    /// Leave it as it is, whether it is showing or hidden.
    case stay
    /// Order it directly below this window.
    case place(Int)
}

struct FocusBlurRGB: Equatable {
    let red: Double
    let green: Double
    let blue: Double
}

/// Everything the overlay reads from preferences, already clamped so a hand
/// edited or imported value can never produce an invisible or broken layer.
struct FocusBlurSettings: Equatable {
    var mode: FocusBlurMode
    var blurEnabled: Bool
    var tint: FocusBlurRGB
    var tintOpacity: Double
    var grainLevel: Double
    var fadeEnabled: Bool
    var blurStrength: Double = FocusBlurSupport.defaultStrength
    var fadeHeight: Double = FocusBlurSupport.defaultFadeHeight
    var grainSize: Double = FocusBlurSupport.defaultGrainSize
    var autoColor: Bool = false
    var recentCount: Int = FocusBlurSupport.defaultRecentCount
    var ignoredApps: [String: FocusBlurAppRule] = [:]

    /// `now` only matters while the automatic day/night colour is on.
    static func load(from defaults: UserDefaults = .standard, now: Date = Date()) -> FocusBlurSettings {
        let auto = defaults.bool(forKey: DefaultsKey.focusBlurAutoColor)
        var tint = FocusBlurSupport.rgb(fromHex: defaults.string(forKey: DefaultsKey.focusBlurTintColor))
        if auto {
            tint = FocusBlurSupport.dayNightTint(hourOfDay: FocusBlurSupport.hourOfDay(now)).rgb
        }
        return FocusBlurSettings(
            mode: .sanitized(defaults.string(forKey: DefaultsKey.focusBlurMode)),
            blurEnabled: defaults.object(forKey: DefaultsKey.focusBlurBlurEnabled) as? Bool ?? true,
            tint: tint,
            tintOpacity: FocusBlurSupport.sanitizedTintOpacity(
                defaults.object(forKey: DefaultsKey.focusBlurTintOpacity) as? Double
                    ?? FocusBlurSupport.defaultTintOpacity),
            grainLevel: FocusBlurSupport.sanitizedGrainLevel(
                defaults.double(forKey: DefaultsKey.focusBlurGrainLevel)),
            fadeEnabled: defaults.bool(forKey: DefaultsKey.focusBlurFadeEnabled),
            blurStrength: FocusBlurSupport.sanitizedStrength(
                defaults.object(forKey: DefaultsKey.focusBlurStrength) as? Double
                    ?? FocusBlurSupport.defaultStrength),
            fadeHeight: FocusBlurSupport.sanitizedFadeHeight(
                defaults.object(forKey: DefaultsKey.focusBlurFadeHeight) as? Double
                    ?? FocusBlurSupport.defaultFadeHeight),
            grainSize: FocusBlurSupport.sanitizedGrainSize(
                defaults.object(forKey: DefaultsKey.focusBlurGrainSize) as? Double
                    ?? FocusBlurSupport.defaultGrainSize),
            autoColor: auto,
            recentCount: FocusBlurSupport.sanitizedRecentCount(
                defaults.object(forKey: DefaultsKey.focusBlurRecentCount) as? Int
                    ?? FocusBlurSupport.defaultRecentCount),
            ignoredApps: FocusBlurSupport.ignoredApps(
                from: defaults.dictionary(forKey: DefaultsKey.focusBlurIgnoredApps)))
    }
}

/// Hue, saturation and brightness, each 0...1.
struct FocusBlurHSB: Equatable {
    let hue: Double
    let saturation: Double
    let brightness: Double

    var rgb: FocusBlurRGB {
        let h = (hue - hue.rounded(.down)) * 6
        let sector = Int(h)
        let fraction = h - Double(sector)
        let p = brightness * (1 - saturation)
        let q = brightness * (1 - saturation * fraction)
        let t = brightness * (1 - saturation * (1 - fraction))
        switch sector {
        case 0: return FocusBlurRGB(red: brightness, green: t, blue: p)
        case 1: return FocusBlurRGB(red: q, green: brightness, blue: p)
        case 2: return FocusBlurRGB(red: p, green: brightness, blue: t)
        case 3: return FocusBlurRGB(red: p, green: q, blue: brightness)
        case 4: return FocusBlurRGB(red: t, green: p, blue: brightness)
        default: return FocusBlurRGB(red: brightness, green: p, blue: q)
        }
    }
}

enum FocusBlurSupport {
    static let defaultTintHex = "000000"
    static let defaultTintOpacity = 0.5
    static let tintOpacityRange: ClosedRange<Double> = 0.1...1.0
    static let strengthRange: ClosedRange<Double> = 0.1...1.0
    static let defaultStrength = 1.0
    static let fadeHeightRange: ClosedRange<Double> = 0.1...2.0
    static let defaultFadeHeight = 1.0
    static let grainSizeRange: ClosedRange<Double> = 0.25...2.0
    static let defaultGrainSize = 1.0
    static let recentCountRange = 2...4
    static let defaultRecentCount = 2
    /// Recent-windows mode ignores windows smaller than this on either side.
    static let minimumRecentSide: CGFloat = 80

    static func sanitizedRecentCount(_ value: Int) -> Int {
        min(recentCountRange.upperBound, max(recentCountRange.lowerBound, value))
    }
    static let grainLevelRange: ClosedRange<Double> = 0...0.5

    // MARK: - Choosing the window the overlay sits under

    /// The window number the overlay is ordered directly below, or nil when the
    /// front app has no normal window on screen (the overlay then hides).
    ///
    /// `windows` is the window server's on-screen list, front to back.
    /// `excluding` holds the overlay's own windows, which are large and sit at
    /// the normal layer: without it the overlay could anchor to itself while
    /// this app is in front.
    static func anchorWindowNumber(in windows: [FocusBlurWindowInfo],
                                   frontmostPID: Int32?,
                                   mode: FocusBlurMode,
                                   excluding ownNumbers: Set<Int> = [],
                                   recentCount: Int = defaultRecentCount,
                                   ownPID: Int32? = nil) -> Int? {
        if mode == .recentWindows {
            // Across every app, front to back: the Nth most recent normal
            // window. Fewer windows than that, and the last one is the anchor.
            let recent = windows.filter {
                $0.layer == 0 && $0.alpha > 0 && $0.bounds.width >= minimumRecentSide && $0.bounds.height >= minimumRecentSide
                    && !ownNumbers.contains($0.number) && $0.ownerPID != ownPID
            }
            guard !recent.isEmpty else { return nil }
            return recent[min(sanitizedRecentCount(recentCount), recent.count) - 1].number
        }
        guard let frontmostPID else { return nil }
        let candidates = windows.filter {
            $0.ownerPID == frontmostPID && $0.isNormalWindow && !ownNumbers.contains($0.number)
        }
        switch mode {
        case .activeWindow: return candidates.first?.number
        case .wholeApp: return candidates.last?.number
        case .recentWindows: return nil
        }
    }

    /// The app the blur anchors to. While this app is in front (its island
    /// or Settings took the click), that is the app whose window is frontmost
    /// on screen, so turning the blur on from the island shows it at once.
    static func anchorPID(frontmostPID: Int32?, ownPID: Int32?, in windows: [FocusBlurWindowInfo]) -> Int32? {
        guard let frontmostPID, frontmostPID == ownPID else { return frontmostPID }
        return windows.first { $0.ownerPID != ownPID && $0.isNormalWindow }?.ownerPID
    }

    /// How often the front window is looked at when Accessibility is not granted.
    static let pollInterval: TimeInterval = 0.5

    /// Whether the overlay needs placing again: it has not been placed yet, or
    /// the window it should sit under is a different one.
    static func anchorChanged(from previous: Int?, to current: Int?) -> Bool {
        previous != current
    }

    /// Settles the front app's rule against where the overlay stands now.
    ///
    /// - `lastAnchor`: the window it was last placed under, nil once that is
    ///   no longer on screen.
    /// - `settledHidden`: an earlier look took it away, for an app set to hide
    ///   the blur or one with no window, so an app that keeps it in place must
    ///   not bring it back.
    /// - `settingsChanged`: which windows stay sharp was just changed, so the
    ///   overlay moves at once even with Settings in front.
    /// - `onlyIfChanged`: a periodic look, which leaves a correct overlay alone.
    static func placement(decision: FocusBlurFrontDecision,
                          anchor: Int?,
                          lastAnchor: Int?,
                          isVisible: Bool,
                          settledHidden: Bool,
                          settingsChanged: Bool = false,
                          onlyIfChanged: Bool = false) -> FocusBlurPlacement {
        var target = anchor
        switch decision {
        case .hide:
            return .hide
        case .keepInPlace where !settingsChanged:
            if isVisible || settledHidden { return .stay }
            // Rebuilt after a display change, it goes back where it was.
            target = lastAnchor ?? anchor
        case .keepInPlace, .reanchor:
            break
        }
        guard let target else { return .hide }
        if onlyIfChanged, isVisible, !anchorChanged(from: lastAnchor, to: target) { return .stay }
        return .place(target)
    }

    /// The poll stands in for the observer. It goes on while the front app has
    /// no window yet, so a slow launch still gets its blur, and rests while an
    /// app set to hide the blur is in front.
    static func shouldPoll(isObserving: Bool, hiddenByRule: Bool) -> Bool {
        !isObserving && !hiddenByRule
    }

    /// Whether a settings change can move the overlay, not just redraw it.
    static func movesOverlay(from old: FocusBlurSettings, to new: FocusBlurSettings) -> Bool {
        old.mode != new.mode || old.recentCount != new.recentCount || old.ignoredApps != new.ignoredApps
    }

    /// How far down the screen the tint is complete, from 0 at the top edge to
    /// 1 at the bottom edge.
    static func fadeLength(height: Double) -> Double {
        sanitizedFadeHeight(height) / 2
    }

    // MARK: - Ignored apps

    /// System and launcher apps where moving the overlay when they come to the
    /// front is unwanted: a launcher or a capture tool should not make the
    /// blur jump. The person can remove any of them.
    static let starterIgnoredApps: [String: String] = [
        "com.apple.Spotlight": FocusBlurAppRule.keepInPlace.rawValue,
        "com.raycast.macos": FocusBlurAppRule.keepInPlace.rawValue,
        "com.runningwithcrayons.Alfred": FocusBlurAppRule.keepInPlace.rawValue,
        "com.1password.1password": FocusBlurAppRule.keepInPlace.rawValue,
        "com.apple.DigitalColorMeter": FocusBlurAppRule.keepInPlace.rawValue,
        "com.apple.screenshot.launcher": FocusBlurAppRule.keepInPlace.rawValue,
        "com.apple.screencaptureui": FocusBlurAppRule.keepInPlace.rawValue,
        "com.apple.notificationcenterui": FocusBlurAppRule.keepInPlace.rawValue,
    ]

    /// The stored list, dropping entries with no bundle identifier or an
    /// unknown behaviour.
    static func ignoredApps(from stored: [String: Any]?) -> [String: FocusBlurAppRule] {
        var rules: [String: FocusBlurAppRule] = [:]
        for (bundleID, value) in stored ?? [:] {
            let id = bundleID.trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty, let raw = value as? String, let rule = FocusBlurAppRule(rawValue: raw)
            else { continue }
            rules[id] = rule
        }
        return rules
    }

    static func storedValue(_ rules: [String: FocusBlurAppRule]) -> [String: String] {
        rules.mapValues(\.rawValue)
    }

    /// What to do when `frontBundleID` comes to the front. This app is always
    /// ignored and leaves the overlay where it is, unless the app right behind
    /// it (`behindBundleID`) is set to hide the blur; a listed app follows its
    /// rule; anything else gets the overlay re-anchored.
    static func frontDecision(frontBundleID: String?, ownBundleID: String?,
                              behindBundleID: String? = nil,
                              rules: [String: FocusBlurAppRule]) -> FocusBlurFrontDecision {
        guard let frontBundleID else { return .reanchor }
        if frontBundleID == ownBundleID {
            return behindBundleID.flatMap { rules[$0] } == .hide ? .hide : .keepInPlace
        }
        switch rules[frontBundleID] {
        case .keepInPlace: return .keepInPlace
        case .hide: return .hide
        case nil: return .reanchor
        }
    }

    // MARK: - Clamping

    static func sanitizedTintOpacity(_ value: Double) -> Double {
        guard value.isFinite else { return defaultTintOpacity }
        return min(max(value, tintOpacityRange.lowerBound), tintOpacityRange.upperBound)
    }

    static func sanitizedGrainLevel(_ value: Double) -> Double {
        guard value.isFinite else { return grainLevelRange.lowerBound }
        return min(max(value, grainLevelRange.lowerBound), grainLevelRange.upperBound)
    }

    static func sanitizedStrength(_ value: Double) -> Double {
        guard value.isFinite else { return defaultStrength }
        return min(max(value, strengthRange.lowerBound), strengthRange.upperBound)
    }

    static func sanitizedFadeHeight(_ value: Double) -> Double {
        guard value.isFinite else { return defaultFadeHeight }
        return min(max(value, fadeHeightRange.lowerBound), fadeHeightRange.upperBound)
    }

    static func sanitizedGrainSize(_ value: Double) -> Double {
        guard value.isFinite else { return defaultGrainSize }
        return min(max(value, grainSizeRange.lowerBound), grainSizeRange.upperBound)
    }

    // MARK: - Day and night tint

    /// Hours past midnight, with minutes as a fraction.
    static func hourOfDay(_ date: Date, calendar: Calendar = .current) -> Double {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    }

    /// The automatic tint for a time of day (0..<24): deep red through the
    /// night, deep blue to cyan in the morning, cyan to yellow-green at
    /// midday, then orange and back to deep red in the evening.
    static func dayNightTint(hourOfDay time: Double) -> FocusBlurHSB {
        let t = time.isFinite ? min(max(time, 0), 24) : 12
        if t < 6 {
            return FocusBlurHSB(hue: 0.02, saturation: 0.9, brightness: 0.4)
        } else if t < 10 {
            let p = (t - 6) / 4
            return FocusBlurHSB(hue: 0.65 - p * 0.15, saturation: 0.7, brightness: 0.7 + p * 0.2)
        } else if t < 14 {
            let p = (t - 10) / 4
            return FocusBlurHSB(hue: 0.50 - p * 0.25, saturation: 0.6, brightness: 0.95)
        } else if t < 18 {
            let p = (t - 14) / 4
            return FocusBlurHSB(hue: 0.25 - p * 0.20, saturation: 0.75 + p * 0.1,
                                brightness: 0.95 - p * 0.15)
        } else if t < 20 {
            let p = (t - 18) / 2
            return FocusBlurHSB(hue: 0.05 - p * 0.03, saturation: 0.85 + p * 0.1,
                                brightness: 0.8 - p * 0.4)
        }
        return FocusBlurHSB(hue: 0.02, saturation: 0.95, brightness: 0.4)
    }

    // MARK: - Tint colour storage

    /// Six hex digits, with or without a leading "#". Anything else is nil.
    static func parseHex(_ text: String?) -> FocusBlurRGB? {
        guard var text = text?.trimmingCharacters(in: .whitespaces) else { return nil }
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        return FocusBlurRGB(red: Double((value >> 16) & 0xFF) / 255,
                            green: Double((value >> 8) & 0xFF) / 255,
                            blue: Double(value & 0xFF) / 255)
    }

    /// The stored colour, or the default black when it is missing or broken.
    static func rgb(fromHex text: String?) -> FocusBlurRGB {
        parseHex(text) ?? parseHex(defaultTintHex) ?? FocusBlurRGB(red: 0, green: 0, blue: 0)
    }

    static func hex(red: Double, green: Double, blue: Double) -> String {
        func byte(_ component: Double) -> Int {
            guard component.isFinite else { return 0 }
            return Int((min(max(component, 0), 1) * 255).rounded())
        }
        return String(format: "%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    // MARK: - Film grain

    static let grainTileSide = 256

    /// One monochrome noise tile, generated on first use and kept for the life
    /// of the process; every overlay repeats it.
    static let grainTile: CGImage? = makeGrainTile()

    private static func makeGrainTile() -> CGImage? {
        let side = grainTileSide
        var pixels = [UInt8](repeating: 0, count: side * side)
        for index in pixels.indices {
            pixels[index] = UInt8.random(in: 0...255)
        }
        return pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            CGContext(data: buffer.baseAddress,
                      width: side, height: side,
                      bitsPerComponent: 8, bytesPerRow: side,
                      space: CGColorSpaceCreateDeviceGray(),
                      bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
        }
    }
}
