// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// How private browser windows are shown in the App Switcher and Dock Preview.
enum PrivateBrowserWindowVisibility: String, CaseIterable, Equatable {
    case showNormally
    case showIconOnly
    case hideCompletely

    static let fallback = PrivateBrowserWindowVisibility.showNormally

    /// Preferences are stored as plain strings, so an unknown or missing value
    /// falls back to the behavior the app shipped with instead of hiding content.
    static func mode(storedValue: String?) -> PrivateBrowserWindowVisibility {
        guard let storedValue, let mode = PrivateBrowserWindowVisibility(rawValue: storedValue) else {
            return fallback
        }
        return mode
    }
}

struct BrowserPrivateWindowBrowser: Equatable {
    let bundleIdentifier: String
    let applicationName: String
}

enum BrowserPrivateWindowKind: String, Equatable {
    case normal
    case privateWindow
    case unknown
}

enum BrowserPrivateWindowDisposition: Equatable {
    case normal
    case iconOnly
    case hidden
}

/// The pure rules behind private browser window handling: which browsers can
/// report window mode, how that report is read and matched to WindowServer
/// windows, and how a setting turns a verdict into a visible outcome.
enum BrowserPrivacySupport {
    /// Browsers whose scripting dictionary exposes `mode` on every window.
    /// Safari and Firefox have no per-window privacy property, so their
    /// windows are left as they were.
    static let browsers: [BrowserPrivateWindowBrowser] = [
        .init(bundleIdentifier: "com.google.Chrome", applicationName: "Google Chrome"),
        .init(bundleIdentifier: "com.brave.Browser", applicationName: "Brave Browser"),
        .init(bundleIdentifier: "com.microsoft.edgemac", applicationName: "Microsoft Edge"),
        .init(bundleIdentifier: "com.operasoftware.Opera", applicationName: "Opera"),
        .init(bundleIdentifier: "com.operasoftware.OperaGX", applicationName: "Opera GX"),
    ]

    /// Smallest surface the switcher treats as a user-facing window. Browser
    /// helper strips and popups stay out of the report and the mapping.
    static let minimumWindowSize = CGSize(width: 80, height: 60)

    static func browser(forBundleIdentifier bundleIdentifier: String?) -> BrowserPrivateWindowBrowser? {
        guard let bundleIdentifier else { return nil }
        return browsers.first { $0.bundleIdentifier == bundleIdentifier }
    }

    static func disposition(visibility: PrivateBrowserWindowVisibility,
                            kind: BrowserPrivateWindowKind) -> BrowserPrivateWindowDisposition {
        guard visibility != .showNormally else { return .normal }
        switch kind {
        case .normal: return .normal
        case .privateWindow, .unknown:
            return visibility == .hideCompletely ? .hidden : .iconOnly
        }
    }

    struct ReportedWindow: Equatable {
        let identifier: String
        let mode: BrowserPrivateWindowKind
        let frame: CGRect
    }

    struct WindowCandidate: Equatable {
        let windowID: CGWindowID
        let frame: CGRect
    }

    /// Reads the browser's window list with one bounded Apple Event script.
    /// The application is addressed by bundle id and never launched when it
    /// is not running. Only id, mode and bounds are read: no title, URL or tab
    /// content crosses the Automation boundary.
    static func queryScript(bundleIdentifier: String) -> String {
        let literal = AppleScriptRunner.literal(bundleIdentifier)
        return """
        with timeout of 1 second
            if application id \(literal) is not running then return ""
            tell application id \(literal)
                set out to ""
                repeat with w in windows
                    set b to bounds of w
                    set out to out & (id of w as text) & (ASCII character 9) & (mode of w as text) & (ASCII character 9) & ((item 1 of b) as text) & (ASCII character 9) & ((item 2 of b) as text) & (ASCII character 9) & ((item 3 of b) as text) & (ASCII character 9) & ((item 4 of b) as text) & linefeed
                end repeat
                return out
            end tell
        end timeout
        """
    }

    /// Parses one script reply. A malformed reply fails the whole query so the
    /// browser's windows stay unknown and are handled conservatively. An
    /// unrecognized mode on an otherwise valid row stays unknown on its own.
    static func parseReportedWindows(_ output: String) -> [ReportedWindow]? {
        var windows: [ReportedWindow] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 6,
                  !fields[0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  let x1 = Double(fields[2]), let y1 = Double(fields[3]),
                  let x2 = Double(fields[4]), let y2 = Double(fields[5]),
                  [x1, y1, x2, y2].allSatisfy(\.isFinite),
                  x2 > x1, y2 > y1 else { return nil }
            let rawMode = fields[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let mode: BrowserPrivateWindowKind
            switch rawMode {
            case "normal": mode = .normal
            case "incognito", "private": mode = .privateWindow
            default: mode = .unknown
            }
            windows.append(ReportedWindow(
                identifier: fields[0],
                mode: mode,
                frame: CGRect(x: x1, y: y1, width: x2 - x1, height: y2 - y1)))
        }
        return windows
    }

    private struct FrameKey: Hashable {
        let x: Int
        let y: Int
        let width: Int
        let height: Int

        init(_ rect: CGRect) {
            x = Int(rect.minX.rounded())
            y = Int(rect.minY.rounded())
            width = Int(rect.width.rounded())
            height = Int(rect.height.rounded())
        }
    }

    /// Matches script windows to WindowServer windows by bounds and their
    /// shared front-to-back order. When one geometry has a different number of
    /// rows on either side, none of them can be trusted and all stay unknown.
    /// A WindowServer candidate with no matched row is unknown too.
    static func map(reported: [ReportedWindow],
                    to candidates: [WindowCandidate]) -> [CGWindowID: BrowserPrivateWindowKind] {
        var reportedByFrame: [FrameKey: [Int]] = [:]
        for (index, window) in reported.enumerated() {
            reportedByFrame[FrameKey(window.frame), default: []].append(index)
        }
        var candidatesByFrame: [FrameKey: [Int]] = [:]
        for (index, window) in candidates.enumerated() {
            candidatesByFrame[FrameKey(window.frame), default: []].append(index)
        }
        var mapped: [CGWindowID: BrowserPrivateWindowKind] = [:]
        for (frame, reportedIndices) in reportedByFrame {
            guard let candidateIndices = candidatesByFrame[frame],
                  candidateIndices.count == reportedIndices.count else { continue }
            for (reportedIndex, candidateIndex) in zip(reportedIndices, candidateIndices) {
                mapped[candidates[candidateIndex].windowID] = reported[reportedIndex].mode
            }
        }
        return mapped
    }
}

/// The thread-safe verdict cache read by window enumeration, preview capture
/// and title refresh. The service updates it asynchronously; enumeration never
/// waits for Apple Events and treats a missing verdict as unknown.
final class BrowserPrivacyCache: @unchecked Sendable {
    struct WindowState {
        let pid: pid_t
        let bundleIdentifier: String
        let kind: BrowserPrivateWindowKind
    }

    static let shared = BrowserPrivacyCache()

    private let lock = NSLock()
    private var states: [CGWindowID: WindowState] = [:]
    private var visibility: PrivateBrowserWindowVisibility = .showNormally
    private var unknownHandler: ((pid_t, String) -> Void)?

    var onUnknownWindow: ((pid_t, String) -> Void)? {
        get { lock.withLock { unknownHandler } }
        set { lock.withLock { unknownHandler = newValue } }
    }

    var currentVisibility: PrivateBrowserWindowVisibility {
        lock.withLock { visibility }
    }

    func reset() {
        lock.withLock {
            states.removeAll()
            visibility = .showNormally
        }
    }

    func setVisibility(_ mode: PrivateBrowserWindowVisibility) {
        lock.withLock { visibility = mode }
    }

    @discardableResult
    func replaceWindows(for pid: pid_t,
                        bundleIdentifier: String,
                        kinds: [CGWindowID: BrowserPrivateWindowKind]) -> Bool {
        lock.withLock {
            let previous = states.filter { $0.value.pid == pid }
            var changed = previous.count != kinds.count
            states = states.filter { $0.value.pid != pid }
            for (windowID, kind) in kinds {
                let state = WindowState(pid: pid, bundleIdentifier: bundleIdentifier, kind: kind)
                states[windowID] = state
                if previous[windowID]?.kind != kind
                    || previous[windowID]?.bundleIdentifier != bundleIdentifier {
                    changed = true
                }
            }
            return changed
        }
    }

    func removeBrowser(pid: pid_t) {
        lock.withLock {
            states = states.filter { $0.value.pid != pid }
        }
    }

    func disposition(windowID: CGWindowID,
                     ownerPID: pid_t,
                     appPID: pid_t,
                     bundleIdentifier: String?,
                     visibility: PrivateBrowserWindowVisibility) -> BrowserPrivateWindowDisposition {
        guard visibility != .showNormally,
              let browser = BrowserPrivacySupport.browser(forBundleIdentifier: bundleIdentifier) else {
            return .normal
        }
        var requestRefresh = false
        let kind: BrowserPrivateWindowKind = lock.withLock {
            guard let state = states[windowID],
                  state.bundleIdentifier == browser.bundleIdentifier,
                  state.pid == ownerPID || state.pid == appPID else {
                let owner = ownerPID > 0 ? ownerPID : appPID
                states[windowID] = WindowState(pid: owner,
                                               bundleIdentifier: browser.bundleIdentifier,
                                               kind: .unknown)
                requestRefresh = true
                return .unknown
            }
            return state.kind
        }
        if requestRefresh {
            let handler = onUnknownWindow
            handler?(appPID, browser.bundleIdentifier)
        }
        return BrowserPrivacySupport.disposition(visibility: visibility, kind: kind)
    }

    /// True while a cached browser window is hidden or shown as an icon only.
    /// Preview capture checks this before storing a capture, so one already in
    /// flight cannot land after a verdict becomes private.
    func isRestricted(windowID: CGWindowID) -> Bool {
        lock.withLock {
            guard visibility != .showNormally,
                  let state = states[windowID],
                  BrowserPrivacySupport.browser(forBundleIdentifier: state.bundleIdentifier) != nil else {
                return false
            }
            return state.kind != .normal
        }
    }

    /// True for a supported browser window the user asked to hide completely.
    func isHidden(windowID: CGWindowID) -> Bool {
        lock.withLock {
            guard visibility == .hideCompletely,
                  let state = states[windowID],
                  BrowserPrivacySupport.browser(forBundleIdentifier: state.bundleIdentifier) != nil else {
                return false
            }
            return state.kind != .normal
        }
    }

    /// Applies the privacy setting to enumerated or remembered items. Private
    /// windows lose their real title and preview, and hidden ones are removed
    /// and reported so the app is not handed a windowless entry in their place.
    func sanitize(_ items: [SwitcherItem],
                  bundleIdentifiers: [pid_t: String],
                  visibility: PrivateBrowserWindowVisibility,
                  privateTitle: String) -> (items: [SwitcherItem], withheldPIDs: Set<pid_t>) {
        guard visibility != .showNormally else { return (items, []) }
        let snapshot = lock.withLock { (states: states, handler: unknownHandler) }
        var result: [SwitcherItem] = []
        var withheldPIDs = Set<pid_t>()
        var unknownRequests: [pid_t: String] = [:]
        var unknownWindows: [(CGWindowID, pid_t, String)] = []
        for item in items {
            guard let windowID = item.windowID else {
                result.append(item)
                continue
            }
            let bundleIdentifier = bundleIdentifiers[item.pid] ?? bundleIdentifiers[item.windowOwnerPID]
            guard let browser = BrowserPrivacySupport.browser(forBundleIdentifier: bundleIdentifier) else {
                result.append(item)
                continue
            }
            let kind: BrowserPrivateWindowKind
            if let state = snapshot.states[windowID],
               state.bundleIdentifier == browser.bundleIdentifier,
               state.pid == item.windowOwnerPID || state.pid == item.pid {
                kind = state.kind
            } else {
                kind = .unknown
                unknownRequests[item.pid] = browser.bundleIdentifier
                let owner = item.windowOwnerPID > 0 ? item.windowOwnerPID : item.pid
                unknownWindows.append((windowID, owner, browser.bundleIdentifier))
            }
            switch BrowserPrivacySupport.disposition(visibility: visibility, kind: kind) {
            case .normal:
                result.append(item)
            case .iconOnly:
                var copy = item
                copy.title = privateTitle
                copy.isPrivateBrowserWindow = true
                result.append(copy)
            case .hidden:
                withheldPIDs.insert(item.pid)
            }
        }
        // A remembered app-only entry must not stand in for windows that were
        // hidden while the list was cached.
        for state in snapshot.states.values {
            guard BrowserPrivacySupport.browser(forBundleIdentifier: state.bundleIdentifier) != nil,
                  BrowserPrivacySupport.disposition(visibility: visibility, kind: state.kind) == .hidden else {
                continue
            }
            withheldPIDs.insert(state.pid)
        }
        if !withheldPIDs.isEmpty {
            result.removeAll { $0.isAppEntry && withheldPIDs.contains($0.pid) }
        }
        if !unknownWindows.isEmpty {
            lock.withLock {
                for (windowID, pid, bundleIdentifier) in unknownWindows {
                    if let state = states[windowID],
                       state.pid == pid, state.bundleIdentifier == bundleIdentifier {
                        continue
                    }
                    states[windowID] = WindowState(pid: pid,
                                                   bundleIdentifier: bundleIdentifier,
                                                   kind: .unknown)
                }
            }
        }
        for (pid, bundleIdentifier) in unknownRequests {
            snapshot.handler?(pid, bundleIdentifier)
        }
        return (result, withheldPIDs)
    }
}
