// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Normalized touch coordinate on the trackpad (x: 0 left…1 right, y: 0 bottom…1 top).
struct TrackpadTouchPoint: Equatable {
    let x: Float
    let y: Float
}

/// Number of fingers supported by Trackpad Gestures.
enum TrackpadFingerCount: Int, CaseIterable, Identifiable, Codable, Hashable {
    case two = 2
    case three = 3
    case four = 4

    var id: Int { rawValue }
}

/// Every gesture slot shown per finger count.
enum TrackpadGestureKind: String, CaseIterable, Identifiable, Codable, Hashable {
    case swipeLeft
    case swipeRight
    case swipeUp
    case swipeDown
    case pinchIn
    case pinchOut
    case singleTap
    case doubleTap
    case longTap

    var id: String { rawValue }

    /// Two-finger swipes and pinches are owned by macOS scrolling, browser
    /// back/forward and zoom, so they remain disabled (greyed out) for 2
    /// fingers while tap, double tap and long tap stay available.
    func isSupported(for fingers: TrackpadFingerCount) -> Bool {
        guard fingers == .two else { return true }
        switch self {
        case .singleTap, .doubleTap, .longTap:
            return true
        case .swipeLeft, .swipeRight, .swipeUp, .swipeDown, .pinchIn, .pinchOut:
            return false
        }
    }

    var isTapLike: Bool {
        switch self {
        case .singleTap, .doubleTap, .longTap: return true
        default: return false
        }
    }
}

/// Logical grouping for the action picker menu.
enum TrackpadGestureActionCategory: CaseIterable {
    case appsAndWindows
    case spaces
    case navigation
    case toolsAndMedia
}

/// Built-in or custom-shortcut action bound to a trackpad gesture.
enum TrackpadGestureAction: Equatable, Hashable {
    case none
    // Apps & windows
    case nextApp
    case previousApp
    case nextWindowOfApp
    case missionControl
    case appExpose
    case showDesktop
    case minimizeWindow
    case toggleFullscreen
    case closeWindow
    // Spaces
    case spaceLeft
    case spaceRight
    // Navigation & tabs
    case navigateBack
    case navigateForward
    case previousTab
    case nextTab
    case newTab
    case reopenClosedTab
    // Vorssaint tools & media
    case commandBar
    case radialMenu
    case screenshot
    case clipboardHistory
    case playPause
    case volumeUp
    case volumeDown
    case muteAudio
    case micMute
    // Custom keyboard shortcut
    case shortcut(GlobalShortcut)

    static let builtInByCategory: [(category: TrackpadGestureActionCategory, actions: [TrackpadGestureAction])] = [
        (.appsAndWindows, [
            .nextApp, .previousApp, .nextWindowOfApp,
            .missionControl, .appExpose, .showDesktop,
            .minimizeWindow, .toggleFullscreen, .closeWindow,
        ]),
        (.spaces, [
            .spaceLeft, .spaceRight,
        ]),
        (.navigation, [
            .navigateBack, .navigateForward,
            .previousTab, .nextTab, .newTab, .reopenClosedTab,
        ]),
        (.toolsAndMedia, [
            .commandBar, .radialMenu, .screenshot, .clipboardHistory,
            .playPause, .volumeUp, .volumeDown, .muteAudio, .micMute,
        ]),
    ]

    var isNone: Bool { self == .none }

    var storageValue: String {
        switch self {
        case .none: return "none"
        case .nextApp: return "nextApp"
        case .previousApp: return "previousApp"
        case .nextWindowOfApp: return "nextWindowOfApp"
        case .missionControl: return "missionControl"
        case .appExpose: return "appExpose"
        case .showDesktop: return "showDesktop"
        case .minimizeWindow: return "minimizeWindow"
        case .toggleFullscreen: return "toggleFullscreen"
        case .closeWindow: return "closeWindow"
        case .spaceLeft: return "spaceLeft"
        case .spaceRight: return "spaceRight"
        case .navigateBack: return "navigateBack"
        case .navigateForward: return "navigateForward"
        case .previousTab: return "previousTab"
        case .nextTab: return "nextTab"
        case .newTab: return "newTab"
        case .reopenClosedTab: return "reopenClosedTab"
        case .commandBar: return "commandBar"
        case .radialMenu: return "radialMenu"
        case .screenshot: return "screenshot"
        case .clipboardHistory: return "clipboardHistory"
        case .playPause: return "playPause"
        case .volumeUp: return "volumeUp"
        case .volumeDown: return "volumeDown"
        case .muteAudio: return "muteAudio"
        case .micMute: return "micMute"
        case .shortcut(let shortcut): return "shortcut:" + shortcut.storageValue
        }
    }

    init(storageValue: String?) {
        guard let storageValue else {
            self = .none
            return
        }
        if storageValue.hasPrefix("shortcut:") {
            let raw = String(storageValue.dropFirst("shortcut:".count))
            if let shortcut = GlobalShortcut(storageValue: raw), shortcut.hasUsableKeyCode {
                self = .shortcut(shortcut)
                return
            }
            self = .none
            return
        }
        switch storageValue {
        case "nextApp": self = .nextApp
        case "previousApp": self = .previousApp
        case "nextWindowOfApp": self = .nextWindowOfApp
        case "missionControl": self = .missionControl
        case "appExpose": self = .appExpose
        case "showDesktop": self = .showDesktop
        case "minimizeWindow": self = .minimizeWindow
        case "toggleFullscreen": self = .toggleFullscreen
        case "closeWindow": self = .closeWindow
        case "spaceLeft": self = .spaceLeft
        case "spaceRight": self = .spaceRight
        case "navigateBack": self = .navigateBack
        case "navigateForward": self = .navigateForward
        case "previousTab": self = .previousTab
        case "nextTab": self = .nextTab
        case "newTab": self = .newTab
        case "reopenClosedTab": self = .reopenClosedTab
        case "commandBar": self = .commandBar
        case "radialMenu": self = .radialMenu
        case "screenshot": self = .screenshot
        case "clipboardHistory": self = .clipboardHistory
        case "playPause": self = .playPause
        case "volumeUp": self = .volumeUp
        case "volumeDown": self = .volumeDown
        case "muteAudio": self = .muteAudio
        case "micMute": self = .micMute
        default: self = .none
        }
    }
}

/// Continuous (hold-and-drag) action driven smoothly while fingers remain on
/// the trackpad and committed when fingers lift.
enum TrackpadContinuousAction: String, CaseIterable, Identifiable, Codable, Hashable {
    case none
    case switcher
    case volume
    case brightness

    var id: String { rawValue }
    var isNone: Bool { self == .none }
}

/// Per-finger-count continuous drag configuration (3 and 4 fingers).
struct TrackpadFingerContinuousConfig: Equatable, Codable {
    var horizontal: TrackpadContinuousAction = .none
    var verticalSplit: Bool = false
    var vertical: TrackpadContinuousAction = .none
    var verticalLeft: TrackpadContinuousAction = .none
    var verticalRight: TrackpadContinuousAction = .none

    static let empty = TrackpadFingerContinuousConfig()

    var hasHorizontal: Bool { !horizontal.isNone }

    var hasVertical: Bool {
        verticalSplit ? (!verticalLeft.isNone || !verticalRight.isNone) : !vertical.isNone
    }

    var hasAny: Bool { hasHorizontal || hasVertical }

    func verticalAction(atNormalizedX x: Float) -> TrackpadContinuousAction {
        if verticalSplit {
            return x < 0.5 ? verticalLeft : verticalRight
        }
        return vertical
    }
}

/// Swipe / pinch sensitivity preset.
enum TrackpadGestureSensitivity: String, CaseIterable, Identifiable, Codable {
    case low
    case medium
    case high

    var id: String { rawValue }

    /// Normalized trackpad distance (0...1) required to trigger a swipe.
    var swipeThreshold: Float {
        switch self {
        case .low: return 0.14
        case .medium: return 0.10
        case .high: return 0.065
        }
    }

    /// Normalized spread delta required to trigger a pinch in/out.
    var pinchThreshold: Float {
        switch self {
        case .low: return 0.085
        case .medium: return 0.06
        case .high: return 0.042
        }
    }

    /// Distance before a continuous drag commits to an axis.
    var continuousStartThreshold: Float {
        switch self {
        case .low: return 0.060
        case .medium: return 0.045
        case .high: return 0.030
        }
    }

    /// Extra distance required after `.begin` before the *second* Switcher step
    /// fires, so a quick flick cleanly switches by 1 app instead of overshooting
    /// to 2 apps, while sustained dragging scrubs rapidly at `continuousStep`.
    func continuousFirstStepMultiplier(for action: TrackpadContinuousAction) -> Float {
        switch action {
        case .switcher: return 1.85
        case .volume, .brightness, .none: return 1.0
        }
    }

    /// Distance per discrete step while scrubbing in continuous mode.
    func continuousStep(for action: TrackpadContinuousAction) -> Float {
        switch action {
        case .switcher:
            switch self {
            case .low: return 0.065
            case .medium: return 0.042
            case .high: return 0.028
            }
        case .volume, .brightness:
            switch self {
            case .low: return 0.05
            case .medium: return 0.035
            case .high: return 0.024
            }
        case .none:
            return 0.10
        }
    }

    static func sanitized(_ raw: String?) -> TrackpadGestureSensitivity {
        raw.flatMap(Self.init(rawValue:)) ?? .medium
    }
}

/// Persisted configuration for Trackpad Gestures.
struct TrackpadGestureConfig: Equatable {
    var enabledFingerCounts: Set<TrackpadFingerCount>
    var bindings: [String: String]
    var sensitivity: TrackpadGestureSensitivity
    var continuous: [TrackpadFingerCount: TrackpadFingerContinuousConfig]

    init(enabledFingerCounts: Set<TrackpadFingerCount>,
         bindings: [String: String],
         sensitivity: TrackpadGestureSensitivity,
         continuous: [TrackpadFingerCount: TrackpadFingerContinuousConfig] = [:]) {
        self.enabledFingerCounts = enabledFingerCounts
        self.bindings = bindings
        self.sensitivity = sensitivity
        self.continuous = continuous
    }

    static let defaultConfig = TrackpadGestureConfig(
        enabledFingerCounts: [.three],
        bindings: [
            key(for: .three, kind: .swipeLeft): TrackpadGestureAction.nextApp.storageValue,
            key(for: .three, kind: .swipeRight): TrackpadGestureAction.previousApp.storageValue,
        ],
        sensitivity: .medium,
        continuous: [:]
    )

    static func key(for fingers: TrackpadFingerCount, kind: TrackpadGestureKind) -> String {
        "\(fingers.rawValue).\(kind.rawValue)"
    }

    func isEnabled(_ fingers: TrackpadFingerCount) -> Bool {
        enabledFingerCounts.contains(fingers)
    }

    func continuousConfig(for fingers: TrackpadFingerCount) -> TrackpadFingerContinuousConfig {
        guard fingers != .two else { return .empty }
        return continuous[fingers] ?? .empty
    }

    mutating func setContinuousConfig(_ value: TrackpadFingerContinuousConfig,
                                      for fingers: TrackpadFingerCount) {
        guard fingers != .two else { return }
        if value == .empty {
            continuous.removeValue(forKey: fingers)
        } else {
            continuous[fingers] = value
        }
    }

    func action(for fingers: TrackpadFingerCount, kind: TrackpadGestureKind) -> TrackpadGestureAction {
        guard kind.isSupported(for: fingers) else { return .none }
        return TrackpadGestureAction(storageValue: bindings[Self.key(for: fingers, kind: kind)])
    }

    mutating func setAction(_ action: TrackpadGestureAction,
                            for fingers: TrackpadFingerCount,
                            kind: TrackpadGestureKind) {
        guard kind.isSupported(for: fingers) else { return }
        let storageKey = Self.key(for: fingers, kind: kind)
        if action.isNone {
            bindings.removeValue(forKey: storageKey)
        } else {
            bindings[storageKey] = action.storageValue
        }
    }

    mutating func setEnabled(_ enabled: Bool, for fingers: TrackpadFingerCount) {
        if enabled {
            enabledFingerCounts.insert(fingers)
        } else {
            enabledFingerCounts.remove(fingers)
        }
    }

    /// Active bindings for a given finger count (only if that count is enabled).
    func hasAnyActiveBinding(for fingers: TrackpadFingerCount) -> Bool {
        guard isEnabled(fingers) else { return false }
        if continuousConfig(for: fingers).hasAny { return true }
        return TrackpadGestureKind.allCases.contains { kind in
            kind.isSupported(for: fingers) && !action(for: fingers, kind: kind).isNone
        }
    }

    var hasAnyActiveBinding: Bool {
        TrackpadFingerCount.allCases.contains { hasAnyActiveBinding(for: $0) }
    }

    private struct Wire: Codable {
        let enabledFingerCounts: [Int]
        let bindings: [String: String]
        let sensitivity: String
        let continuous: [String: TrackpadFingerContinuousConfig]?
    }

    func encode() -> Data? {
        let rawContinuous = Dictionary(uniqueKeysWithValues: continuous.map { (String($0.key.rawValue), $0.value) })
        let wire = Wire(
            enabledFingerCounts: enabledFingerCounts.map(\.rawValue).sorted(),
            bindings: bindings,
            sensitivity: sensitivity.rawValue,
            continuous: rawContinuous.isEmpty ? nil : rawContinuous
        )
        return try? JSONEncoder().encode(wire)
    }

    static func decode(_ data: Data?) -> TrackpadGestureConfig {
        guard let data, let wire = try? JSONDecoder().decode(Wire.self, from: data) else {
            return .defaultConfig
        }
        let counts = Set(wire.enabledFingerCounts.compactMap(TrackpadFingerCount.init(rawValue:)))
        var continuousMap: [TrackpadFingerCount: TrackpadFingerContinuousConfig] = [:]
        if let rawContinuous = wire.continuous {
            for (key, value) in rawContinuous {
                if let rawInt = Int(key), let count = TrackpadFingerCount(rawValue: rawInt), count != .two {
                    continuousMap[count] = value
                }
            }
        }
        return TrackpadGestureConfig(
            enabledFingerCounts: counts,
            bindings: wire.bindings,
            sensitivity: TrackpadGestureSensitivity.sanitized(wire.sensitivity),
            continuous: continuousMap
        )
    }
}

/// Detected macOS or Vorssaint gesture conflicts for a finger count.
enum TrackpadGestureConflict: Equatable, Hashable {
    case systemThreeFingerDrag
    case systemThreeFingerSwipe
    case systemFourFingerSwipe
    case middleClickTap(Int)
    case radialMenuTap
}

/// Pure recognizer state machine and app-cycling helpers.
enum TrackpadGesturesSupport {
    static let tapMaxDuration: TimeInterval = 0.28
    static let longTapMinDuration: TimeInterval = 0.45
    static let doubleTapWindow: TimeInterval = 0.28
    static let tapMovementLimit: Float = 0.04
    static let tapSpreadLimit: Float = 0.035
    static let swipeAxisDominance: Float = 1.25
    static let palmRejectionSwipeWindow: TimeInterval = 0.14
    static let palmRejectionTapWindow: TimeInterval = 0.25
    static let appCycleSessionTimeout: TimeInterval = 2.5
    /// Maximum distance of any finger from the group centroid for a 3- or
    /// 4-finger gesture; a palm resting in a corner with two fingers scrolling
    /// in the middle exceeds this easily.
    static let maxClusterRadius: Float = 0.40
    /// Minimum fraction of the gesture threshold that *every* individual finger
    /// must travel in the same direction for a 3/4-finger swipe or drag to
    /// commit. Rejects 2 scrolling fingers + 1 stationary palm/thumb touch.
    static let coherentMotionMinRatio: Float = 0.40
    /// How long after 3/4-finger contact ends we keep suppressing trackpad
    /// momentum scroll events so inertia from a swipe never scrolls the app
    /// beneath the cursor.
    static let scrollSuppressionTail: TimeInterval = 0.50

    /// Returns true when a touch sits in the palm-rest accidental edge zone
    /// (very bottom rim, bottom-left/bottom-right palm corners, or extreme side rims).
    static func isAccidentalEdgeTouch(_ point: TrackpadTouchPoint) -> Bool {
        if point.y < 0.06 { return true }
        if point.y < 0.17 && (point.x < 0.20 || point.x > 0.80) { return true }
        if point.x < 0.05 || point.x > 0.95 { return true }
        return false
    }

    /// Removes accidental edge/palm touches and recomputes effective finger
    /// count, centroid, spread, and whether the cluster is geometrically tight
    /// enough to be a real multi-finger hand gesture.
    static func sanitizedContacts(from points: [TrackpadTouchPoint])
        -> (points: [TrackpadTouchPoint], center: (x: Float, y: Float)?, spread: Float?, isPlausibleCluster: Bool) {
        let filtered = points.count >= 2 ? points.filter { !isAccidentalEdgeTouch($0) } : points
        guard !filtered.isEmpty else {
            return ([], nil, nil, false)
        }
        var sumX: Float = 0
        var sumY: Float = 0
        for p in filtered {
            sumX += p.x
            sumY += p.y
        }
        let cx = sumX / Float(filtered.count)
        let cy = sumY / Float(filtered.count)
        var spread: Float = 0
        var maxDist: Float = 0
        for p in filtered {
            let dx = p.x - cx
            let dy = p.y - cy
            let d = (dx * dx + dy * dy).squareRoot()
            spread += d
            if d > maxDist { maxDist = d }
        }
        spread /= Float(filtered.count)
        let plausible = filtered.count < 3 || maxDist <= maxClusterRadius
        return (filtered, (cx, cy), spread, plausible)
    }

    /// Greedy nearest-neighbor matching of `newPoints` onto `previous` so each
    /// finger keeps its correspondence with its starting position without
    /// relying on private touch-ID struct offsets.
    static func matchPoints(_ newPoints: [TrackpadTouchPoint],
                            to previous: [TrackpadTouchPoint]) -> [TrackpadTouchPoint] {
        guard newPoints.count == previous.count, !newPoints.isEmpty else { return newPoints }
        var remaining = Array(newPoints.indices)
        var matched: [TrackpadTouchPoint] = []
        matched.reserveCapacity(previous.count)
        for prev in previous {
            var bestRemainingIdx = 0
            var bestDistSq = Float.greatestFiniteMagnitude
            for (rIdx, candidateIdx) in remaining.enumerated() {
                let c = newPoints[candidateIdx]
                let dx = c.x - prev.x
                let dy = c.y - prev.y
                let distSq = dx * dx + dy * dy
                if distSq < bestDistSq {
                    bestDistSq = distSq
                    bestRemainingIdx = rIdx
                }
            }
            let chosen = remaining.remove(at: bestRemainingIdx)
            matched.append(newPoints[chosen])
        }
        return matched
    }

    /// True when every finger individually moved at least `minPerFinger` along
    /// `axis` in `direction` (+1 or -1). Prevents 2 moving fingers + 1
    /// stationary palm touch from firing a 3-finger swipe or continuous drag.
    static func allFingersMovedTogether(start: [TrackpadTouchPoint],
                                        current: [TrackpadTouchPoint],
                                        axis: ContinuousAxis,
                                        direction: Int,
                                        minPerFinger: Float) -> Bool {
        guard start.count == current.count, !start.isEmpty else { return true }
        let sign = Float(direction >= 0 ? 1 : -1)
        for i in 0..<start.count {
            let delta: Float = axis == .horizontal
                ? (current[i].x - start[i].x) * sign
                : (current[i].y - start[i].y) * sign
            if delta < minPerFinger {
                return false
            }
        }
        return true
    }

    /// Decides whether a trackpad `scrollWheel` event belongs to an active
    /// 3- or 4-finger gesture (or its post-lift momentum tail) and should be
    /// swallowed so the app under the pointer does not scroll.
    struct ScrollSuppressionGate {
        private var currentFingerCount = 0
        private var activeMultiFingerEnabled = false
        private var suppressUntil: TimeInterval = 0

        mutating func noteContactFrame(fingerCount: Int,
                                       isEnabledMultiFinger: Bool,
                                       now: TimeInterval) {
            currentFingerCount = fingerCount
            activeMultiFingerEnabled = isEnabledMultiFinger
            if isEnabledMultiFinger {
                suppressUntil = max(suppressUntil, now + TrackpadGesturesSupport.scrollSuppressionTail)
            }
        }

        mutating func noteGestureFired(fingers: TrackpadFingerCount, now: TimeInterval) {
            guard fingers != .two else { return }
            suppressUntil = max(suppressUntil, now + TrackpadGesturesSupport.scrollSuppressionTail + 0.15)
        }

        mutating func reset() {
            currentFingerCount = 0
            activeMultiFingerEnabled = false
            suppressUntil = 0
        }

        /// Returns `true` when the trackpad scroll event should be swallowed.
        /// Plain mouse wheels (`!isTrackpadScroll`) are never touched.
        mutating func shouldSwallowScroll(isTrackpadScroll: Bool,
                                          scrollPhase: Int64,
                                          momentumPhase: Int64,
                                          now: TimeInterval) -> Bool {
            guard isTrackpadScroll else { return false }
            if activeMultiFingerEnabled {
                return true
            }
            if now < suppressUntil {
                // A brand-new 2-finger scroll (began phase with 2 fingers down)
                // ends the momentum tail immediately so normal scrolling never lags.
                if currentFingerCount == 2 && scrollPhase == 1 && momentumPhase == 0 {
                    suppressUntil = 0
                    return false
                }
                return true
            }
            return false
        }
    }

    struct RecognizedGesture: Equatable {
        let fingers: TrackpadFingerCount
        let kind: TrackpadGestureKind
        let action: TrackpadGestureAction
    }

    enum ContinuousAxis: Equatable {
        case horizontal
        case vertical
    }

    enum ContinuousEvent: Equatable {
        case begin(fingers: TrackpadFingerCount, action: TrackpadContinuousAction, initialDirection: Int)
        case step(fingers: TrackpadFingerCount, action: TrackpadContinuousAction, delta: Int)
        case end(fingers: TrackpadFingerCount, action: TrackpadContinuousAction, commit: Bool)
    }

    struct StepResult: Equatable {
        var fired: RecognizedGesture?
        var continuousEvents: [ContinuousEvent] = []
        /// When non-nil, the caller should schedule a timer for this uptime
        /// and call `checkTimers(at:)` so long-tap or delayed single-tap fires.
        var nextDeadline: TimeInterval?
    }

    /// Pure state machine driven by MultitouchTrackpadMonitor frames.
    struct Recognizer {
        private struct ActiveContinuous {
            let fingers: TrackpadFingerCount
            let axis: ContinuousAxis
            let action: TrackpadContinuousAction
            var anchor: Float
            let startedAt: TimeInterval
            var hasStepped: Bool = false
        }

        private var config: TrackpadGestureConfig

        // Current touch sequence state
        private var activeFingers: TrackpadFingerCount?
        private var startUptime: TimeInterval?
        private var startCenter: (x: Float, y: Float)?
        private var startSpread: Float?
        private var startPoints: [TrackpadTouchPoint]?
        private var trackedPoints: [TrackpadTouchPoint]?
        private var maxMovement: Float = 0
        private var maxSpreadChange: Float = 0
        private var exceededCount = false
        private var hasFiredInTouch = false
        private var sawButtonPress = false
        private var positionUnavailable = false
        private var activeContinuous: ActiveContinuous?

        // Pending first tap when doubleTap is also bound for the same finger count
        private var pendingTapFingers: TrackpadFingerCount?
        private var pendingTapDeadline: TimeInterval?

        init(config: TrackpadGestureConfig = .defaultConfig) {
            self.config = config
        }

        mutating func updateConfig(_ newConfig: TrackpadGestureConfig) {
            config = newConfig
            resetTouch()
            clearPendingTap()
        }

        mutating func reset() {
            resetTouch()
            clearPendingTap()
        }

        mutating func notePhysicalButtonPress() {
            if activeFingers != nil {
                sawButtonPress = true
            }
            clearPendingTap()
        }

        mutating func processFrame(
            fingerCount count: Int,
            center: (x: Float, y: Float)?,
            spread: Float?,
            points: [TrackpadTouchPoint]? = nil,
            now: TimeInterval,
            secondsSinceLastKeyDown: TimeInterval
        ) -> StepResult {
            var result = StepResult()

            // First check if a pending single tap expired before this frame.
            if let pending = checkPendingTapExpired(at: now) {
                result.fired = pending
            }

            // Apply accidental palm edge-zone & cluster filtering when raw
            // per-finger points are provided.
            let effectiveCount: Int
            let effectiveCenter: (x: Float, y: Float)?
            let effectiveSpread: Float?
            let effectivePoints: [TrackpadTouchPoint]?
            let plausibleCluster: Bool
            if let points, !points.isEmpty {
                let sanitized = TrackpadGesturesSupport.sanitizedContacts(from: points)
                effectiveCount = sanitized.points.count
                effectiveCenter = sanitized.center
                effectiveSpread = sanitized.spread
                effectivePoints = sanitized.points
                plausibleCluster = sanitized.isPlausibleCluster
            } else {
                effectiveCount = count
                effectiveCenter = center
                effectiveSpread = spread
                effectivePoints = nil
                plausibleCluster = true
            }

            if effectiveCount <= 0 {
                if let cont = activeContinuous {
                    activeContinuous = nil
                    result.continuousEvents.append(.end(fingers: cont.fingers, action: cont.action, commit: true))
                    resetTouch()
                    result.nextDeadline = pendingTapDeadline
                    return result
                }
                if let liftFired = finishTouch(at: now, secondsSinceLastKeyDown: secondsSinceLastKeyDown) {
                    result.fired = liftFired
                }
                result.nextDeadline = pendingTapDeadline
                return result
            }

            // If we are actively scrubbing a continuous gesture, only step while
            // the full finger count remains on the pad. As soon as any finger
            // lifts (e.g. 3 -> 2), commit immediately instead of letting the
            // remaining fingers' shifted centroid fire phantom extra steps.
            if var cont = activeContinuous {
                if effectiveCount != cont.fingers.rawValue {
                    activeContinuous = nil
                    hasFiredInTouch = true
                    result.continuousEvents.append(.end(fingers: cont.fingers, action: cont.action, commit: true))
                    result.nextDeadline = nil
                    return result
                }
                if let effectiveCenter {
                    let current = cont.axis == .horizontal ? effectiveCenter.x : effectiveCenter.y
                    let baseStep = config.sensitivity.continuousStep(for: cont.action)
                    let minFirstStepDelay: TimeInterval = cont.action == .switcher ? 0.09 : 0
                    var diff = current - cont.anchor
                    while true {
                        let requiredStep = cont.hasStepped
                            ? baseStep
                            : baseStep * config.sensitivity.continuousFirstStepMultiplier(for: cont.action)
                        if !cont.hasStepped && (now - cont.startedAt) < minFirstStepDelay {
                            break
                        }
                        guard abs(diff) >= requiredStep else { break }
                        let dir = diff > 0 ? 1 : -1
                        result.continuousEvents.append(.step(fingers: cont.fingers, action: cont.action, delta: dir))
                        cont.anchor += Float(dir) * requiredStep
                        cont.hasStepped = true
                        diff = current - cont.anchor
                    }
                    activeContinuous = cont
                }
                result.nextDeadline = nil
                return result
            }

            // More than 4 fingers cancels the whole touch sequence.
            if effectiveCount > 4 {
                exceededCount = true
                result.nextDeadline = pendingTapDeadline
                return result
            }

            // If we already fired or exceeded count in this touch, ignore until pad empties.
            if hasFiredInTouch || exceededCount {
                result.nextDeadline = pendingTapDeadline
                return result
            }

            if !plausibleCluster {
                result.nextDeadline = pendingTapDeadline
                return result
            }

            if let candidate = TrackpadFingerCount(rawValue: effectiveCount),
               config.hasAnyActiveBinding(for: candidate) {
                if let current = activeFingers {
                    if candidate.rawValue > current.rawValue {
                        // Promote to higher finger count while fingers are still landing,
                        // provided the lower count hasn't already moved far.
                        if maxMovement < config.sensitivity.swipeThreshold * 0.5 {
                            beginCandidate(candidate,
                                           center: effectiveCenter,
                                           spread: effectiveSpread,
                                           points: effectivePoints,
                                           now: now)
                        } else {
                            exceededCount = true
                        }
                    } else if candidate == current {
                        let (fired, contBegin) = advanceActiveCandidate(
                            candidate,
                            center: effectiveCenter,
                            spread: effectiveSpread,
                            points: effectivePoints,
                            now: now,
                            secondsSinceLastKeyDown: secondsSinceLastKeyDown
                        )
                        if let fired {
                            result.fired = fired
                        }
                        if let contBegin {
                            result.continuousEvents.append(contBegin)
                        }
                    }
                    // Lower count while lifting from a higher count: wait for pad to empty.
                } else {
                    beginCandidate(candidate,
                                   center: effectiveCenter,
                                   spread: effectiveSpread,
                                   points: effectivePoints,
                                   now: now)
                }
            } else if let current = activeFingers, effectiveCount > current.rawValue {
                // Extra finger landed beyond our tracked count (e.g. 4th finger when only 3 is enabled).
                exceededCount = true
            }

            result.nextDeadline = earliestDeadline()
            return result
        }

        /// Called by the service when a scheduled deadline arrives.
        mutating func checkTimers(at now: TimeInterval,
                                  secondsSinceLastKeyDown: TimeInterval) -> StepResult {
            var result = StepResult()

            // 1. Check long tap while fingers are still resting cleanly.
            if let fingers = activeFingers,
               let started = startUptime,
               !hasFiredInTouch,
               !exceededCount,
               !sawButtonPress,
               !positionUnavailable,
               maxMovement <= TrackpadGesturesSupport.tapMovementLimit,
               maxSpreadChange <= TrackpadGesturesSupport.tapSpreadLimit,
               now - started >= TrackpadGesturesSupport.longTapMinDuration {
                let action = config.action(for: fingers, kind: .longTap)
                if !action.isNone, secondsSinceLastKeyDown >= TrackpadGesturesSupport.palmRejectionTapWindow {
                    hasFiredInTouch = true
                    clearPendingTap()
                    result.fired = RecognizedGesture(fingers: fingers, kind: .longTap, action: action)
                    result.nextDeadline = nil
                    return result
                }
            }

            // 2. Check delayed single tap (when double tap was also bound).
            if let pending = checkPendingTapExpired(at: now) {
                result.fired = pending
            }

            result.nextDeadline = earliestDeadline()
            return result
        }

        // MARK: - Private

        private mutating func beginCandidate(_ fingers: TrackpadFingerCount,
                                             center: (x: Float, y: Float)?,
                                             spread: Float?,
                                             points: [TrackpadTouchPoint]?,
                                             now: TimeInterval) {
            activeFingers = fingers
            startUptime = now
            startCenter = center
            startSpread = spread
            startPoints = points
            trackedPoints = points
            maxMovement = 0
            maxSpreadChange = 0
            sawButtonPress = false
            positionUnavailable = (center == nil || spread == nil)
        }

        private mutating func advanceActiveCandidate(
            _ fingers: TrackpadFingerCount,
            center: (x: Float, y: Float)?,
            spread: Float?,
            points: [TrackpadTouchPoint]?,
            now: TimeInterval,
            secondsSinceLastKeyDown: TimeInterval
        ) -> (RecognizedGesture?, ContinuousEvent?) {
            guard let startCenter, let startSpread, let center, let spread else {
                positionUnavailable = true
                return (nil, nil)
            }
            if let points, let prev = trackedPoints, points.count == prev.count {
                trackedPoints = TrackpadGesturesSupport.matchPoints(points, to: prev)
            }
            let dx = center.x - startCenter.x
            let dy = center.y - startCenter.y
            let dist = (dx * dx + dy * dy).squareRoot()
            let dSpread = spread - startSpread
            maxMovement = max(maxMovement, dist)
            maxSpreadChange = max(maxSpreadChange, abs(dSpread))

            // 1. Long tap reached during continuous frame stream
            if let started = startUptime,
               !sawButtonPress,
               maxMovement <= TrackpadGesturesSupport.tapMovementLimit,
               maxSpreadChange <= TrackpadGesturesSupport.tapSpreadLimit,
               now - started >= TrackpadGesturesSupport.longTapMinDuration {
                let action = config.action(for: fingers, kind: .longTap)
                if !action.isNone, secondsSinceLastKeyDown >= TrackpadGesturesSupport.palmRejectionTapWindow {
                    hasFiredInTouch = true
                    clearPendingTap()
                    return (RecognizedGesture(fingers: fingers, kind: .longTap, action: action), nil)
                }
            }

            // 2. Swipes, continuous drags & pinches (only for 3 & 4 fingers)
            guard fingers != .two, !sawButtonPress else { return (nil, nil) }
            guard secondsSinceLastKeyDown >= TrackpadGesturesSupport.palmRejectionSwipeWindow else {
                return (nil, nil)
            }

            let swipeThreshold = config.sensitivity.swipeThreshold
            let pinchThreshold = config.sensitivity.pinchThreshold
            let continuousThreshold = config.sensitivity.continuousStartThreshold
            let continuousCfg = config.continuousConfig(for: fingers)

            // Pinch: strong spread change with relatively stationary centroid.
            if abs(dSpread) >= pinchThreshold && dist < swipeThreshold * 0.8 {
                let kind: TrackpadGestureKind = dSpread < 0 ? .pinchIn : .pinchOut
                let action = config.action(for: fingers, kind: kind)
                if !action.isNone {
                    hasFiredInTouch = true
                    clearPendingTap()
                    return (RecognizedGesture(fingers: fingers, kind: kind, action: action), nil)
                }
            }

            let absX = abs(dx)
            let absY = abs(dy)

            func fingersCoherent(axis: ContinuousAxis, direction: Int, threshold: Float) -> Bool {
                guard let s = startPoints, let t = trackedPoints, s.count == t.count else {
                    return true
                }
                return TrackpadGesturesSupport.allFingersMovedTogether(
                    start: s,
                    current: t,
                    axis: axis,
                    direction: direction,
                    minPerFinger: threshold * TrackpadGesturesSupport.coherentMotionMinRatio
                )
            }

            // Continuous horizontal drag takes precedence over discrete horizontal swipes
            if continuousCfg.hasHorizontal,
               absX >= continuousThreshold,
               absX >= absY * TrackpadGesturesSupport.swipeAxisDominance {
                let dir = dx > 0 ? 1 : -1
                if fingersCoherent(axis: .horizontal, direction: dir, threshold: continuousThreshold) {
                    activeContinuous = ActiveContinuous(
                        fingers: fingers,
                        axis: .horizontal,
                        action: continuousCfg.horizontal,
                        anchor: center.x,
                        startedAt: now
                    )
                    hasFiredInTouch = true
                    clearPendingTap()
                    return (nil, .begin(fingers: fingers, action: continuousCfg.horizontal, initialDirection: dir))
                }
            }

            // Continuous vertical drag (whole pad or split left/right half)
            let verticalContinuousAction = continuousCfg.verticalAction(atNormalizedX: startCenter.x)
            if !verticalContinuousAction.isNone,
               absY >= continuousThreshold,
               absY >= absX * TrackpadGesturesSupport.swipeAxisDominance {
                let dir = dy > 0 ? 1 : -1
                if fingersCoherent(axis: .vertical, direction: dir, threshold: continuousThreshold) {
                    activeContinuous = ActiveContinuous(
                        fingers: fingers,
                        axis: .vertical,
                        action: verticalContinuousAction,
                        anchor: center.y,
                        startedAt: now
                    )
                    hasFiredInTouch = true
                    clearPendingTap()
                    return (nil, .begin(fingers: fingers, action: verticalContinuousAction, initialDirection: dir))
                }
            }

            // Discrete swipe: centroid moved past threshold along a dominant axis.
            if !continuousCfg.hasHorizontal,
               absX >= swipeThreshold && absX >= absY * TrackpadGesturesSupport.swipeAxisDominance {
                let dir = dx > 0 ? 1 : -1
                if fingersCoherent(axis: .horizontal, direction: dir, threshold: swipeThreshold) {
                    let kind: TrackpadGestureKind = dx < 0 ? .swipeLeft : .swipeRight
                    let action = config.action(for: fingers, kind: kind)
                    if !action.isNone {
                        hasFiredInTouch = true
                        clearPendingTap()
                        return (RecognizedGesture(fingers: fingers, kind: kind, action: action), nil)
                    }
                }
            } else if verticalContinuousAction.isNone,
                      absY >= swipeThreshold && absY >= absX * TrackpadGesturesSupport.swipeAxisDominance {
                let dir = dy > 0 ? 1 : -1
                if fingersCoherent(axis: .vertical, direction: dir, threshold: swipeThreshold) {
                    // MultitouchSupport y=0 is bottom, y=1 is top.
                    let kind: TrackpadGestureKind = dy > 0 ? .swipeUp : .swipeDown
                    let action = config.action(for: fingers, kind: kind)
                    if !action.isNone {
                        hasFiredInTouch = true
                        clearPendingTap()
                        return (RecognizedGesture(fingers: fingers, kind: kind, action: action), nil)
                    }
                }
            }

            return (nil, nil)
        }

        private mutating func finishTouch(at now: TimeInterval,
                                          secondsSinceLastKeyDown: TimeInterval) -> RecognizedGesture? {
            defer { resetTouch() }
            guard let fingers = activeFingers,
                  let started = startUptime,
                  !hasFiredInTouch,
                  !exceededCount,
                  !sawButtonPress,
                  !positionUnavailable else {
                return nil
            }
            let duration = now - started
            guard maxMovement <= TrackpadGesturesSupport.tapMovementLimit,
                  maxSpreadChange <= TrackpadGesturesSupport.tapSpreadLimit,
                  secondsSinceLastKeyDown >= TrackpadGesturesSupport.palmRejectionTapWindow else {
                return nil
            }

            // Long tap on release if timer hadn't fired yet
            if duration >= TrackpadGesturesSupport.longTapMinDuration {
                let longAction = config.action(for: fingers, kind: .longTap)
                if !longAction.isNone {
                    clearPendingTap()
                    return RecognizedGesture(fingers: fingers, kind: .longTap, action: longAction)
                }
                return nil
            }

            guard duration <= TrackpadGesturesSupport.tapMaxDuration else { return nil }

            let singleAction = config.action(for: fingers, kind: .singleTap)
            let doubleAction = config.action(for: fingers, kind: .doubleTap)

            if !doubleAction.isNone {
                if pendingTapFingers == fingers,
                   let deadline = pendingTapDeadline,
                   now <= deadline {
                    clearPendingTap()
                    return RecognizedGesture(fingers: fingers, kind: .doubleTap, action: doubleAction)
                }
                pendingTapFingers = fingers
                pendingTapDeadline = now + TrackpadGesturesSupport.doubleTapWindow
                return nil
            }

            if !singleAction.isNone {
                clearPendingTap()
                return RecognizedGesture(fingers: fingers, kind: .singleTap, action: singleAction)
            }

            return nil
        }

        private mutating func checkPendingTapExpired(at now: TimeInterval) -> RecognizedGesture? {
            guard let fingers = pendingTapFingers,
                  let deadline = pendingTapDeadline,
                  now >= deadline else { return nil }
            clearPendingTap()
            let singleAction = config.action(for: fingers, kind: .singleTap)
            guard !singleAction.isNone else { return nil }
            return RecognizedGesture(fingers: fingers, kind: .singleTap, action: singleAction)
        }

        private func earliestDeadline() -> TimeInterval? {
            var earliest: TimeInterval? = pendingTapDeadline
            if let fingers = activeFingers,
               let started = startUptime,
               !hasFiredInTouch,
               !exceededCount,
               !sawButtonPress,
               !config.action(for: fingers, kind: .longTap).isNone {
                let longDeadline = started + TrackpadGesturesSupport.longTapMinDuration
                earliest = earliest.map { min($0, longDeadline) } ?? longDeadline
            }
            return earliest
        }

        private mutating func resetTouch() {
            activeFingers = nil
            startUptime = nil
            startCenter = nil
            startSpread = nil
            startPoints = nil
            trackedPoints = nil
            maxMovement = 0
            maxSpreadChange = 0
            exceededCount = false
            hasFiredInTouch = false
            sawButtonPress = false
            positionUnavailable = false
            activeContinuous = nil
        }

        private mutating func clearPendingTap() {
            pendingTapFingers = nil
            pendingTapDeadline = nil
        }
    }

    /// Maintains a stable snapshot during rapid consecutive app-switch swipes
    /// so swiping left three times walks A -> B -> C -> D instead of bouncing
    /// between A and B.
    struct AppCycleSession {
        private(set) var snapshot: [pid_t] = []
        private(set) var index: Int = 0
        private var lastStepAt: TimeInterval?

        mutating func step(direction: Int,
                           currentMRU: [pid_t],
                           frontmostPID: pid_t?,
                           now: TimeInterval) -> pid_t? {
            guard currentMRU.count >= 2 else { return nil }

            let expired = lastStepAt.map { now - $0 > TrackpadGesturesSupport.appCycleSessionTimeout } ?? true
            let externalChange: Bool = {
                guard !expired, index < snapshot.count, let frontmostPID else { return false }
                return snapshot[index] != frontmostPID
            }()

            if expired || externalChange || snapshot.count < 2 {
                snapshot = currentMRU
                if let frontmostPID, let found = snapshot.firstIndex(of: frontmostPID) {
                    index = found
                } else {
                    index = 0
                }
            } else {
                // Prune terminated PIDs while keeping order
                let liveSet = Set(currentMRU)
                let currentPID = index < snapshot.count ? snapshot[index] : nil
                snapshot = snapshot.filter { liveSet.contains($0) }
                if let currentPID, let found = snapshot.firstIndex(of: currentPID) {
                    index = found
                } else {
                    index = 0
                }
                guard snapshot.count >= 2 else { return nil }
            }

            let count = snapshot.count
            index = ((index + direction) % count + count) % count
            lastStepAt = now
            return snapshot[index]
        }

        mutating func reset() {
            snapshot = []
            index = 0
            lastStepAt = nil
        }
    }

    /// Computes active conflicts for a finger count from plain booleans/ints so
    /// the rules stay unit-testable without touching CFPreferences.
    static func conflicts(for fingers: TrackpadFingerCount,
                          config: TrackpadGestureConfig,
                          systemThreeFingerDrag: Bool,
                          systemThreeFingerHorizSwipe: Bool,
                          systemThreeFingerVertSwipe: Bool,
                          systemFourFingerHorizSwipe: Bool,
                          systemFourFingerVertSwipe: Bool,
                          middleClickTapFingers: Int,
                          radialMenuTapFingers: Int) -> [TrackpadGestureConflict] {
        guard config.isEnabled(fingers) else { return [] }
        var result: [TrackpadGestureConflict] = []
        let continuousCfg = config.continuousConfig(for: fingers)
        let hasHorizSwipe = continuousCfg.hasHorizontal
            || !config.action(for: fingers, kind: .swipeLeft).isNone
            || !config.action(for: fingers, kind: .swipeRight).isNone
        let hasVertSwipe = continuousCfg.hasVertical
            || !config.action(for: fingers, kind: .swipeUp).isNone
            || !config.action(for: fingers, kind: .swipeDown).isNone
        let hasAnyTap = !config.action(for: fingers, kind: .singleTap).isNone
            || !config.action(for: fingers, kind: .doubleTap).isNone
            || !config.action(for: fingers, kind: .longTap).isNone

        switch fingers {
        case .two:
            break
        case .three:
            if systemThreeFingerDrag {
                result.append(.systemThreeFingerDrag)
            }
            if (hasHorizSwipe && systemThreeFingerHorizSwipe) || (hasVertSwipe && systemThreeFingerVertSwipe) {
                result.append(.systemThreeFingerSwipe)
            }
            if hasAnyTap && middleClickTapFingers == 3 {
                result.append(.middleClickTap(3))
            }
        case .four:
            if (hasHorizSwipe && systemFourFingerHorizSwipe) || (hasVertSwipe && systemFourFingerVertSwipe) {
                result.append(.systemFourFingerSwipe)
            }
            if hasAnyTap && middleClickTapFingers == 4 {
                result.append(.middleClickTap(4))
            }
            if hasAnyTap && radialMenuTapFingers == 4 {
                result.append(.radialMenuTap)
            }
        }
        return result
    }
}
