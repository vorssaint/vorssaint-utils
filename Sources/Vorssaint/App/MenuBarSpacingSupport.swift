// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// How tightly the menu bar metric blocks pack together. The standard reserve
/// keeps every number rock-steady by sizing blocks for their largest possible
/// value, which reads as wide gaps on short values (user feedback); compact
/// hugs the current number instead, and ultra hugs it even closer: a one-digit
/// reserve floor plus a hair space in readable style and no glue in dense style.
enum MenuBarMetricSpacing: String, CaseIterable {
    case standard, compact, ultra

    static var current: MenuBarMetricSpacing {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.menuBarMetricSpacing) ?? ""
        return MenuBarMetricSpacing(rawValue: Defaults.sanitizedMenuBarMetricSpacing(raw)) ?? .standard
    }
}
/// How percentage based monitor readings appear in the menu bar. Values keep
/// the existing numeric blocks; bars replace CPU, GPU, memory and disk usage
/// with a compact vertical gauge. Readings without a fixed 0...100 scale stay
/// numeric in either mode.
enum MenuBarMetricAppearance: String, CaseIterable {
    case values, bars

    var allowsCombinedTemperatures: Bool { self == .values }

    static var current: MenuBarMetricAppearance {
        let raw = UserDefaults.standard.string(forKey: DefaultsKey.menuBarMetricAppearance) ?? ""
        let appearance = Defaults.sanitizedMenuBarMetricAppearance(raw)
        return MenuBarMetricAppearance(rawValue: appearance) ?? .values
    }
}

enum MenuBarUsageBarSupport {
    static let defaultNormalColor = "#64D2FF"
    static let defaultElevatedColor = "#FFD60A"
    static let defaultCriticalColor = "#FF453A"
    static let defaultMediumThreshold = 70
    static let defaultHighThreshold = 90

    enum Level {
        case normal, elevated, critical
    }

    struct RGB: Equatable {
        let red: Double
        let green: Double
        let blue: Double
    }

    static func memoryFraction(used: UInt64?, total: UInt64?) -> Double? {
        guard let used, let total, total > 0 else { return nil }
        return clampedFraction(Double(used) / Double(total))
    }

    static func clampedFraction(_ fraction: Double) -> Double {
        guard fraction.isFinite else { return 0 }
        return min(1, max(0, fraction))
    }

    /// Quantizing to the number of drawable pixels keeps the image cache
    /// bounded while retaining every visible fill level.
    static func fillLevel(for fraction: Double, steps: Int) -> Int {
        guard steps > 0 else { return 0 }
        return Int((clampedFraction(fraction) * Double(steps)).rounded())
    }

    static func thresholds(medium: Int, high: Int) -> (medium: Int, high: Int) {
        let medium = min(99, max(1, medium))
        let high = min(100, max(medium + 1, high))
        return (medium, high)
    }

    static func level(for fraction: Double,
                      mediumPercent: Int = defaultMediumThreshold,
                      highPercent: Int = defaultHighThreshold) -> Level {
        let thresholds = thresholds(medium: mediumPercent, high: highPercent)
        let percent = clampedFraction(fraction) * 100
        switch percent {
        case Double(thresholds.high)...: return .critical
        case Double(thresholds.medium)...: return .elevated
        default: return .normal
        }
    }

    static func currentLevel(for fraction: Double,
                             defaults: UserDefaults = .standard) -> Level {
        level(for: fraction,
              mediumPercent: defaults.integer(forKey: DefaultsKey.menuBarUsageBarMediumThreshold),
              highPercent: defaults.integer(forKey: DefaultsKey.menuBarUsageBarHighThreshold))
    }

    static func currentColorHex(for level: Level,
                                defaults: UserDefaults = .standard) -> String {
        switch level {
        case .normal:
            return sanitizedColorHex(defaults.string(forKey: DefaultsKey.menuBarUsageBarNormalColor),
                                     fallback: defaultNormalColor)
        case .elevated:
            return sanitizedColorHex(defaults.string(forKey: DefaultsKey.menuBarUsageBarElevatedColor),
                                     fallback: defaultElevatedColor)
        case .critical:
            return sanitizedColorHex(defaults.string(forKey: DefaultsKey.menuBarUsageBarCriticalColor),
                                     fallback: defaultCriticalColor)
        }
    }

    static func sanitizedColorHex(_ raw: String?, fallback: String) -> String {
        let fallback = normalizedColorHex(fallback) ?? defaultNormalColor
        guard let raw, let normalized = normalizedColorHex(raw) else { return fallback }
        return normalized
    }

    static func rgb(for raw: String?, fallback: String) -> RGB {
        let hex = sanitizedColorHex(raw, fallback: fallback)
        let digits = String(hex.dropFirst())
        let value = UInt64(digits, radix: 16) ?? 0
        return RGB(red: Double((value >> 16) & 0xFF) / 255,
                   green: Double((value >> 8) & 0xFF) / 255,
                   blue: Double(value & 0xFF) / 255)
    }

    static func hex(red: Double, green: Double, blue: Double) -> String {
        let components = [red, green, blue].map {
            Int((clampedFraction($0) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X", components[0], components[1], components[2])
    }

    private static func normalizedColorHex(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        let allowed = CharacterSet(charactersIn: "0123456789ABCDEF")
        guard digits.count == 6,
              digits.unicodeScalars.allSatisfy({ allowed.contains($0) })
        else { return nil }
        return "#" + digits
    }

}

enum MenuBarSpacingSupport {
    /// Idle CPU/GPU readings live right at the one-to-two digit boundary
    /// (4% one tick, 10% the next); reserving the bare current digit count
    /// made the whole bar wobble on every crossing. Two digits cover 0-99
    /// without ever moving.
    static let compactMinimumDigits = 2

    /// Ultra hugs the current digit count with no two-digit floor, so a one
    /// digit reading keeps its narrow block. The session high-water mark below
    /// still stops the width from oscillating once a value has grown.
    static let ultraMinimumDigits = 1

    /// Highest digit count each block has shown this session, so a spike to
    /// three digits widens that block once and keeps it there instead of
    /// letting the width oscillate while the value hovers at the boundary.
    /// Touched only on the main thread (status item refresh and the settings
    /// preview both render there). Compact and ultra keep separate marks so
    /// switching modes never inherits the other's wider floor.
    private static var digitHighWater: [String: Int] = [:]
    private static var ultraDigitHighWater: [String: Int] = [:]

    /// A finite Keep Awake countdown is the only menu-bar content whose text
    /// changes just because time passed. Everything else refreshes from its
    /// publisher or preference change, so no timer should live at rest.
    static func needsTitleRefreshTimer(keepAwakeActive: Bool,
                                       showsCountdown: Bool,
                                       hasEndDate: Bool) -> Bool {
        keepAwakeActive && showsCountdown && hasEndDate
    }

    /// The reserve compact mode uses for a metric block: the current value's
    /// shape, widened to at least `compactMinimumDigits` digits and to the
    /// block's session high-water mark. Stable by construction; still far
    /// narrower than reserving each metric's absolute maximum.
    static func compactReserve(label: String, value: String) -> String {
        let digits = value.filter(\.isNumber).count
        let floor = compactFloor(currentDigits: digits, highWater: digitHighWater[label])
        digitHighWater[label] = floor
        return digitMatchedReserve(for: value, minimumDigits: floor)
    }

    static func compactFloor(currentDigits: Int, highWater: Int?) -> Int {
        max(currentDigits, compactMinimumDigits, highWater ?? 0)
    }

    /// The tighter ultra reserve: the current value's shape, widened only to
    /// one digit and to this block's own session high-water mark.
    static func ultraReserve(label: String, value: String) -> String {
        let digits = value.filter(\.isNumber).count
        let floor = max(digits, ultraMinimumDigits, ultraDigitHighWater[label] ?? 0)
        ultraDigitHighWater[label] = floor
        return digitMatchedReserve(for: value, minimumDigits: floor)
    }

    static func ultraFloor(currentDigits: Int, highWater: Int?) -> Int {
        max(currentDigits, ultraMinimumDigits, highWater ?? 0)
    }

    /// The reserve a metric block actually uses in the selected spacing mode.
    /// Both the status item image and the settings preview call this, so a
    /// short reading is sized the same in both places and both share the same
    /// session high-water mark when a reading grows.
    static func reserve(label: String, value: String, standard: String) -> String {
        switch MenuBarMetricSpacing.current {
        case .standard: return standard
        case .compact: return compactReserve(label: label, value: value)
        case .ultra: return ultraReserve(label: label, value: value)
        }
    }

    /// A same-width stand-in for the value ("14%" gives "88%"), padded with
    /// extra digits in front of the first number until `minimumDigits` is
    /// met ("4%" with a minimum of 2 gives "88%"). Values without digits are
    /// returned shape-for-shape.
    static func digitMatchedReserve(for value: String, minimumDigits: Int = 0) -> String {
        var out = ""
        var digitCount = value.filter(\.isNumber).count
        var padded = false
        for character in value {
            if character.isNumber, !padded {
                while digitCount < minimumDigits {
                    out.append("8")
                    digitCount += 1
                }
                padded = true
            }
            out.append(character.isNumber ? "8" : character)
        }
        return out
    }

    /// The glue string drawn between two metric blocks.
    static func blockGlue(readableStyle: Bool, spacing: MenuBarMetricSpacing) -> String {
        switch spacing {
        case .standard: return readableStyle ? "  " : " "
        case .compact: return readableStyle ? " " : "\u{200A}"
        case .ultra: return readableStyle ? "\u{200A}" : ""
        }
    }

    /// MenuBarRenderer wraps each cached image in a fresh attachment every tick.
    /// Normalize only those wrappers for comparison so the text, spacing and
    /// every other attribute still have to match the button's current title.
    static func metricTitleMatches(_ title: NSAttributedString, current: NSAttributedString) -> Bool {
        guard title.length == current.length else { return false }
        var comparison: NSMutableAttributedString?
        var index = 0
        while index < title.length {
            var range = NSRange()
            let value = title.attribute(.attachment, at: index, effectiveRange: &range)
            if let next = value as? NSTextAttachment {
                var oldRange = NSRange()
                guard range.length == 1, type(of: next) == NSTextAttachment.self, let image = next.image,
                      let previous = current.attribute(.attachment, at: index, effectiveRange: &oldRange) as? NSTextAttachment,
                      oldRange == range, type(of: previous) == NSTextAttachment.self,
                      previous.image === image, previous.bounds == next.bounds,
                      previous.lineLayoutPadding == next.lineLayoutPadding else { return false }
                if comparison == nil { comparison = NSMutableAttributedString(attributedString: title) }
                comparison?.addAttribute(.attachment, value: previous, range: range)
            }
            index = NSMaxRange(range)
        }
        return (comparison ?? title).isEqual(to: current)
    }

    /// Whether the app glyph may hide so the menu bar shows metrics only
    /// (user request). Every gate protects the same invariant: the status
    /// item must never end up with no image and no text, and hiding must
    /// never swallow a signal the user opted into.
    /// - `metricsEnabled` keeps a countdown-only title from hiding the glyph.
    /// - `renderedTitleLength` covers the launch gap where metrics are on
    ///   but the first sample has not landed yet (empty title).
    /// - `separateMetrics` keeps the glyph when metrics live in their own
    ///   status items and the main one would otherwise be empty.
    /// - `mustShowForSignal` brings the glyph back while it carries a signal
    ///   (update available, a running Keep Awake, mic muted indicator).
    static func shouldHideStatusIcon(optionEnabled: Bool,
                                     separateMetrics: Bool,
                                     metricsEnabled: Bool,
                                     renderedTitleLength: Int,
                                     mustShowForSignal: Bool) -> Bool {
        optionEnabled
            && !separateMetrics
            && metricsEnabled
            && renderedTitleLength > 0
            && !mustShowForSignal
    }

    /// Whether a running Keep Awake session needs the glyph that metrics
    /// hide: the tinted or swapped glyph is the session's only mark there.
    /// Untinted, the app's own mark looks the same idle and active.
    static func keepAwakeSignals(active: Bool, tint: KeepAwakeIconTint, style: KeepAwakeActiveIcon) -> Bool {
        active && (tint != .none || style != .vorssaint)
    }

    /// Whether the whole main status item may hide in the separate-items
    /// mode, where each metric is its own clickable item and the main one
    /// carries only the glyph. It may only vanish while at least one metric
    /// item is actually installed (the panel stays reachable through them),
    /// its own title is empty (an active countdown renders there and must
    /// not disappear), and no signal needs the glyph back.
    static func shouldHideMainStatusItem(optionEnabled: Bool,
                                         separateMetrics: Bool,
                                         metricItemsShown: Int,
                                         renderedTitleLength: Int,
                                         mustShowForSignal: Bool) -> Bool {
        optionEnabled
            && separateMetrics
            && metricItemsShown > 0
            && renderedTitleLength == 0
            && !mustShowForSignal
    }

    /// Whether Dynamic Island takes the glyph's place (user request). The
    /// island itself opens Settings and the panel, so the glyph may go for as
    /// long as the island runs. If the island hides in fullscreen, the icon
    /// returns for access to the app even when both options were saved before
    /// this behavior existed. Signals also bring it back, and text the main
    /// item carries (metrics, a countdown) keeps the item.
    static func islandHidesStatusIcon(in defaults: UserDefaults, hiddenInFullscreen: Bool = false) -> Bool {
        defaults.bool(forKey: DefaultsKey.notchHidesMenuBarIcon)
            && NotchSupport.isEnabled(in: defaults)
            && !hiddenInFullscreen
    }

    /// How many refreshes in a row a metric may render nothing before its item
    /// goes. Long enough to ride out a sensor that skips a tick, short enough
    /// that a reading which stops for good does not leave an empty slot behind.
    /// Refreshes come from the monitor tick and from anything else that redraws
    /// the bar, so this is a small number of seconds, not an exact delay.
    static let emptyMetricRendersBeforeRemoval = 5

    /// Whether a pinned metric keeps its own item in the menu bar right now.
    /// A reading that is momentarily unavailable renders nothing for a tick,
    /// and taking the item away and putting it back for that is both a
    /// visible flicker and the churn the menu bar copes with worst. An item
    /// that already exists stays and goes blank, until the reading has been
    /// missing long enough to call it gone.
    static func keepsMetricStatusItem(hasRenderedTitle: Bool,
                                      itemExists: Bool,
                                      consecutiveEmptyRenders: Int = 0) -> Bool {
        if hasRenderedTitle { return true }
        guard itemExists else { return false }
        return consecutiveEmptyRenders < emptyMetricRendersBeforeRemoval
    }
}

enum StatusItemPlacementSupport {
    static let mainAutosaveName = "VorssaintMenuBarItem"
    static let maxPlacementGeneration = 10_000

    static func placementGeneration(in defaults: UserDefaults) -> Int {
        min(max(defaults.integer(forKey: DefaultsKey.statusItemPlacementGeneration), 0),
            maxPlacementGeneration)
    }

    static func mainAutosaveName(in defaults: UserDefaults) -> String {
        autosaveName(forGeneration: placementGeneration(in: defaults))
    }

    static func autosaveName(forGeneration generation: Int) -> String {
        let generation = min(max(generation, 0), maxPlacementGeneration)
        guard generation > 0 else { return mainAutosaveName }
        return "\(mainAutosaveName).\(generation)"
    }

    static func preferredPositionKey(for autosaveName: String) -> String {
        "NSStatusItem Preferred Position \(autosaveName)"
    }

    /// The visibility macOS remembers for one item identity, in both the
    /// spellings it has used. Left behind, either keeps the item marked as
    /// hidden, which is the state the recovery exists to undo.
    private static func clearRememberedVisibility(of name: String, in defaults: UserDefaults) {
        defaults.removeObject(forKey: "NSStatusItem Visible \(name)")
        defaults.removeObject(forKey: "NSStatusItem VisibleCC \(name)")
    }

    private static func clearPreferredPosition(of name: String, in defaults: UserDefaults) {
        defaults.removeObject(forKey: preferredPositionKey(for: name))
    }

    private static func clearAllRememberedState(of name: String, in defaults: UserDefaults) {
        clearRememberedVisibility(of: name, in: defaults)
        clearPreferredPosition(of: name, in: defaults)
    }

    /// Undoes a remembered hidden state while leaving the arranged position
    /// alone. An item that starts over with no saved position is born at the
    /// left end of the status area, against the notch, which is the first
    /// zone macOS drops from a crowded bar (issue #167) — so the spot the
    /// person already arranged is worth far more than a fresh identity, and
    /// is only given up when keeping it demonstrably fails.
    static func clearRememberedVisibility(in defaults: UserDefaults) {
        clearRememberedVisibility(of: mainAutosaveName(in: defaults), in: defaults)
    }

    static func bumpPlacementGeneration(in defaults: UserDefaults) {
        let previousGeneration = placementGeneration(in: defaults)
        // Sweep every identity this install may have minted. Leaving Visible /
        // Preferred keys behind for older generations is how recovery quietly
        // accumulates junk without helping the next attempt (#1394).
        for generation in 0...previousGeneration {
            clearAllRememberedState(of: autosaveName(forGeneration: generation), in: defaults)
        }
        let nextGen = (previousGeneration % maxPlacementGeneration) + 1
        defaults.set(nextGen, forKey: DefaultsKey.statusItemPlacementGeneration)
        let nextName = mainAutosaveName(in: defaults)
        clearAllRememberedState(of: nextName, in: defaults)
    }

    /// Whether a status item's window frame says the icon is actually in a
    /// menu bar. Intersecting a screen is not enough: an item macOS declines
    /// to place at all (macOS 26 with the app switched off under System
    /// Settings > Menu Bar > "Allow in the Menu Bar") keeps its window at the
    /// bottom-left origin of the main display, sized like a real item, which
    /// intersects that screen and used to pass for "appeared" (#1394). Only a
    /// frame sitting in the menu bar band of an attached screen counts.
    static func isPlacedStatusFrame(_ frame: CGRect, screenFrames: [CGRect]) -> Bool {
        StatusItemAnchorSupport.isTrustworthyStatusFrame(frame, screenFrames: screenFrames)
    }

    /// While macOS is still settling a newborn status window, recovery must
    /// keep waiting instead of escalating to an identity reset or the
    /// "still hidden" alert (#1394).
    static func shouldKeepWaitingForSettlement(isOnScreen: Bool,
                                               isSettling: Bool,
                                               settlingGraceLeft: Int) -> Bool {
        !isOnScreen && isSettling && settlingGraceLeft > 0
    }
}
