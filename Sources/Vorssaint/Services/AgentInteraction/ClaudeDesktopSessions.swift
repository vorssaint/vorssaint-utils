// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// Only structural progress is retained. The heading may include a prefix of
/// the message, which is discarded as soon as its author is recognized.
struct ClaudeDesktopMessage: Equatable {
    enum Kind { case user, assistant, finishedReply }
    let ordinal: Int
    let kind: Kind

    struct Cursor {
        private(set) var ordinal: Int?
        private var streamingOrdinal: Int?

        mutating func finishedNewReply(in snapshot: ClaudeDesktopSession) -> Bool {
            guard snapshot.controlsRead, !snapshot.statusUnverified, let message = snapshot.latestMessage else { return false }
            let previous = ordinal
            if previous == nil { ordinal = message.ordinal }
            guard message.ordinal >= (ordinal ?? 0) else { return false }
            switch message.kind {
            case .assistant:
                if snapshot.working { streamingOrdinal = message.ordinal }
            case .user:
                ordinal = message.ordinal
                streamingOrdinal = nil
            case .finishedReply:
                guard !snapshot.working, !snapshot.waitingForInput else { return false }
                let finished = previous.map { message.ordinal > $0 } ?? false
                let finishedStreaming = streamingOrdinal == message.ordinal
                ordinal = message.ordinal
                streamingOrdinal = nil
                return finished || finishedStreaming
            }
            return false
        }
    }

    static func position(_ label: String) -> (ordinal: Int, total: Int)? {
        let words = label.lowercased().split(separator: " ")
        guard words.count == 4, words[0] == "message", ["of", "sur"].contains(words[2]),
              let ordinal = Int(words[1]), let total = Int(words[3]), ordinal > 0, ordinal <= total else { return nil }
        return (ordinal, total)
    }

    struct GeneratingReply {
        private var ordinal: Int?
        private var generating = false

        mutating func observe(_ label: String) -> (ordinal: Int, total: Int)? {
            let position = ClaudeDesktopMessage.position(label)
            if let position, position.ordinal == position.total - 1 {
                ordinal = position.total
            } else if ["message en cours de génération", "message being generated"].contains(label.lowercased()) {
                generating = true
            }
            return position
        }

        // During regeneration Claude replaces its last numbered group with an
        // unnumbered progress group. The preceding message still names the total.
        var message: ClaudeDesktopMessage? {
            guard generating, let ordinal else { return nil }
            return ClaudeDesktopMessage(ordinal: ordinal, kind: .assistant)
        }
    }

    static func author(_ heading: String) -> Kind? {
        let normalized = heading.lowercased().replacingOccurrences(of: "\u{00a0}", with: " ")
            .replacingOccurrences(of: "\u{202f}", with: " ").replacingOccurrences(of: " :", with: ":")
        if ["claude a répondu:", "claude said:", "claude responded:", "claude replied:"].contains(where: normalized.hasPrefix) { return .assistant }
        if ["vous avez dit:", "you said:"].contains(where: normalized.hasPrefix) { return .user }
        return nil
    }

    static func finishedAnnouncement(_ label: String) -> Bool {
        ["claude a terminé sa réponse", "claude has finished responding", "claude finished responding",
         "claude's response is complete"].contains(label.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")))
    }

    static func isReplyAction(_ label: String) -> Bool {
        ["bonne réponse", "mauvaise réponse", "lire à voix haute", "réessayer", "good response", "bad response",
         "read aloud", "retry"].contains(label.lowercased())
    }
}

/// The routing identity and observed activity of a Claude Desktop conversation.
struct ClaudeDesktopSession: Equatable {
    let id: String
    let surface: String
    let codeLocalID: UUID?
    var codeSessionID: UUID?
    var title: String
    var working = false
    var latestMessage: ClaudeDesktopMessage?
    var waitingForInput = false
    var controlsRead = true
    var statusUnverified = false

    // Anthropic documents this route for existing Chat conversations.
    // Cowork's documented deep link starts a new session.
    var chatLink: URL? {
        guard surface == "Chat", let uuid = id.split(separator: "/").last else { return nil }
        return URL(string: "claude://claude.ai/chat/" + uuid)
    }

    init?(url: URL, title: String) {
        guard url.scheme == "https", url.host?.lowercased() == "claude.ai" else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count == 2 else { return nil }
        var rawID = String(parts[1])
        switch parts[0] {
        case "chat": surface = "Chat"
        case "cowork", "local-agent-mode", "task":
            surface = "Cowork"
            if rawID.hasPrefix("local_") { rawID.removeFirst(6) }
        case "epitaxy":
            guard rawID.hasPrefix("local_") else { return nil }
            rawID.removeFirst(6)
            surface = "Code"
        default: return nil
        }
        guard let uuid = UUID(uuidString: rawID) else { return nil }
        id = "desktop/" + surface + "/" + uuid.uuidString.lowercased()
        codeLocalID = surface == "Code" ? uuid : nil
        let suffix = " - Claude Code"
        let label = codeLocalID != nil && title.hasSuffix(suffix) ? String(title.dropLast(suffix.count)) : title
        self.title = String(label.prefix(256))
    }
}

/// Each scan runs off the main thread. A busy or inaccessible renderer is an
/// unknown observation. Only a complete window list may remove previous rows.
final class ClaudeDesktopSessions {
    typealias Report = ([ClaudeDesktopSession], Bool) -> Void
    private let queue = DispatchQueue(label: "com.vorssaint.claude-desktop", qos: .utility)
    private let timer: DispatchSourceTimer
    private static let bundleID = "com.anthropic.claudefordesktop"
    private let targetBundleID: String
    private let report: Report
    private let lifecycleLock = NSLock()
    private var active = true
    private struct Displayed {
        let session: ClaudeDesktopSession
        let window: AXUIElement
        let content: AXUIElement
        let pid: pid_t
        let lastSeen: TimeInterval
    }

    // Owned by the reader queue. WindowServer may omit an Electron window from
    // AXWindows on a different Space while its web area still answers queries.
    private final class WindowCache {
        var displayed: [String: Displayed] = [:]
        var codeMetadata = ClaudeDesktopCodeMetadata()
    }
    private let cache = WindowCache()

    convenience init(report: @escaping Report) {
        self.init(targetBundleID: Self.bundleID, report: report)
    }

    #if VORSSAINT_DEVELOPMENT
    static func fixture(report: @escaping Report) -> ClaudeDesktopSessions {
        ClaudeDesktopSessions(targetBundleID: "com.vorssaint.tests.claude-desktop-jump", report: report)
    }
    #endif

    private init(targetBundleID: String, report: @escaping Report) {
        self.targetBundleID = targetBundleID
        self.report = report
        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 3, leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in self?.publish() }
        timer.resume()
    }

    private func publish() {
        let (sessions, complete) = Self.scan(cache, target: targetBundleID)
        DispatchQueue.main.async { [weak self] in
            guard let self, self.lifecycleLock.withLock({ self.active }) else { return }
            self.report(sessions, complete)
        }
    }

    func stop() {
        lifecycleLock.withLock { active = false }
        timer.cancel()
    }
    deinit { timer.cancel() }

    static func attribute(_ element: AXUIElement, _ key: String) -> AnyObject? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, "AXChildren") as? [AXUIElement] ?? []
    }

    static func name(_ element: AXUIElement) -> String {
        for key in ["AXTitle", "AXDescription", "AXValue"] {
            if let s = attribute(element, key) as? String, !s.isEmpty { return String(s.prefix(1024)) }
        }
        return ""
    }

    private static func url(_ e: AXUIElement, _ key: String) -> URL? {
        let value = attribute(e, key)
        return value as? URL ?? (value as? String).flatMap(URL.init(string:))
    }

    /// Electron can expose its navigation shell and the conversation as
    /// sibling web areas in the same window.
    private static func conversations(in window: AXUIElement) -> ([(ClaudeDesktopSession, AXUIElement)], Bool, hasRemoteDocument: Bool) {
        var stack = children(window)
        var result: [(ClaudeDesktopSession, AXUIElement)] = []
        var sawDocument = false
        var hasRemoteDocument = false
        for _ in 0..<256 {
            guard let e = stack.popLast() else { break }
            if attribute(e, "AXRole") as? String == "AXWebArea" {
                guard let address = url(e, "AXURL") ?? url(window, "AXDocument") else { continue }
                sawDocument = true
                if address.scheme == "https" || address.scheme == "http" { hasRemoteDocument = true }
                if let session = ClaudeDesktopSession(url: address, title: name(e)) {
                    if session.codeLocalID != nil, let windowURL = url(window, "AXDocument"),
                       ["https", "http"].contains(windowURL.scheme),
                       ClaudeDesktopSession(url: windowURL, title: "")?.id != session.id { continue }
                    result.append((session, e))
                }
                continue
            }
            stack.append(contentsOf: children(e).reversed())
        }
        return (result, sawDocument && stack.isEmpty, hasRemoteDocument)
    }

    #if VORSSAINT_DEVELOPMENT
    /// Run from the signed Developer app so macOS evaluates its own access.
    /// Report status counts and message progress without conversation titles or URLs.
    static func probe(watch: Bool) -> Int32 {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty else {
            print("Claude Desktop is not running")
            return 2
        }
        guard AXIsProcessTrusted() else {
            print("Claude Desktop monitoring requires Accessibility permission")
            return 3
        }
        let cache = WindowCache()
        for sample in 0..<(watch ? 15 : 1) {
            if sample > 0 { RunLoop.current.run(until: Date().addingTimeInterval(2)) }
            var windows = 0
            let (sessions, complete) = scan(cache, countWindows: { windows += $0 })
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
            let surfaces = ["Chat", "Cowork", "Code"].map { surface in
                "\(surface): \(sessions.filter { $0.surface == surface }.count)"
            }.joined(separator: ", ")
            print("Claude frontmost: \(front), published windows: \(windows), \(surfaces), "
                + "working: \(sessions.filter(\.working).count), waiting: \(sessions.filter(\.waitingForInput).count), "
                + "unverified: \(sessions.filter(\.statusUnverified).count), complete: \(complete)")
            for session in sessions where session.controlsRead && !session.statusUnverified {
                guard let message = session.latestMessage else { continue }
                print("Latest message: \(message.ordinal), \(message.kind)")
            }
            fflush(stdout)
        }
        return 0
    }
    #endif

    private static func scan(_ cache: WindowCache, target: String = bundleID, countWindows: ((Int) -> Void)? = nil) -> ([ClaudeDesktopSession], Bool) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: target)
        guard !apps.isEmpty, AXIsProcessTrusted() else {
            cache.displayed.removeAll()
            return ([], true)
        }
        let now = ProcessInfo.processInfo.systemUptime
        var result: [String: ClaudeDesktopSession] = [:]
        let previousCode = cache.displayed.values.map(\.session).filter { $0.codeLocalID != nil }
        let pids = Set(apps.map(\.processIdentifier))
        cache.displayed = cache.displayed.filter { pids.contains($0.value.pid) }
        var complete = true
        for app in apps {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.15)
            // Ask Electron to expose web content even when VoiceOver is off.
            if (attribute(ax, "AXManualAccessibility") as? Bool) != true {
                AXUIElementSetAttributeValue(ax, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            }
            var windows = attribute(ax, "AXWindows") as? [AXUIElement] ?? []
            countWindows?(windows.count)
            for key in ["AXMainWindow", "AXFocusedWindow"] {
                if let value = attribute(ax, key), CFGetTypeID(value) == AXUIElementGetTypeID() {
                    let window = value as! AXUIElement
                    if !windows.contains(window) { windows.append(window) }
                }
            }
            for window in windows {
                let (observations, known, hasRemoteDocument) = conversations(in: window)
                complete = complete && known
                // Electron can keep a detached tab's web area and URL alive.
                // A window displaying a different remote document revokes its Code binding.
                if known && hasRemoteDocument {
                    let visible = Set(observations.map { $0.0.id })
                    cache.displayed = cache.displayed.filter { id, prior in
                        prior.session.codeLocalID == nil || !CFEqual(prior.window, window) || visible.contains(id) || result[id] != nil
                    }
                }
                for (session, content) in observations where result[session.id] == nil {
                    var snapshot = session
                    if let local = snapshot.codeLocalID {
                        snapshot.codeSessionID = cache.codeMetadata.session(for: local)
                    } else {
                        snapshot.controlsRead = inspect(content, session: &snapshot)
                    }
                    let previous = cache.displayed[session.id]
                    let seen = snapshot.controlsRead ? now : (previous?.lastSeen ?? now)
                    if !snapshot.controlsRead, let previous {
                        snapshot.working = snapshot.working || previous.session.working
                        snapshot.waitingForInput = snapshot.waitingForInput || previous.session.waitingForInput
                        snapshot.statusUnverified = now - seen > 15
                    }
                    cache.displayed[session.id] = Displayed(session: snapshot, window: window, content: content,
                                                            pid: app.processIdentifier, lastSeen: seen)
                    result[session.id] = snapshot
                }
            }
        }
        for (id, old) in cache.displayed where result[id] == nil {
            var snapshot = old.session
            let address = url(old.content, "AXURL")
            let currentID = address.flatMap { ClaudeDesktopSession(url: $0, title: "")?.id }
            let windowAddress = url(old.window, "AXDocument")
            let windowID = windowAddress.flatMap { ClaudeDesktopSession(url: $0, title: "")?.id }
            let otherCodeDocument = snapshot.codeLocalID != nil && ["https", "http"].contains(windowAddress?.scheme)
                && windowID != id
            if !otherCodeDocument, currentID == id, windowID == nil || windowID == id, attached(old.content, to: old.window) {
                var fresh = snapshot
                fresh.working = false
                fresh.latestMessage = nil
                fresh.waitingForInput = false
                if let local = fresh.codeLocalID {
                    fresh.title = address.flatMap { ClaudeDesktopSession(url: $0, title: name(old.content))?.title } ?? fresh.title
                    fresh.codeSessionID = cache.codeMetadata.session(for: local)
                    fresh.controlsRead = true
                } else {
                    fresh.controlsRead = inspect(old.content, session: &fresh)
                }
                if fresh.controlsRead {
                    fresh.statusUnverified = false
                    cache.displayed[id] = Displayed(session: fresh, window: old.window, content: old.content,
                                                    pid: old.pid, lastSeen: now)
                    result[id] = fresh
                    continue
                }
            }
            // A genuine close destroys the window. A tab switch can leave a
            // running task or an unanswered question in the previous chat.
            var role: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(old.window, "AXRole" as CFString, &role)
            if status == .invalidUIElement || otherCodeDocument || now - old.lastSeen > AgentSessionMonitor.staleInterval ||
                (address != nil && currentID != id && !snapshot.working && !snapshot.waitingForInput) {
                cache.displayed.removeValue(forKey: id)
                continue
            }
            snapshot.controlsRead = false
            snapshot.statusUnverified = now - old.lastSeen > 15
            result[id] = snapshot
        }
        if cache.displayed.count > AgentSessionMonitor.maximumSessions {
            for key in cache.displayed.sorted(by: { $0.value.lastSeen < $1.value.lastSeen })
                .prefix(cache.displayed.count - AgentSessionMonitor.maximumSessions).map(\.key) {
                cache.displayed.removeValue(forKey: key)
                result.removeValue(forKey: key)
            }
        }
        // A different window may be unreadable in the same scan that positively
        // identifies a close or tab switch. Withdraw that individual binding.
        if !complete {
            for var prior in previousCode where cache.displayed[prior.id] == nil {
                prior.codeSessionID = nil
                result[prior.id] = prior
            }
        }
        return (Array(result.values), complete)
    }

    /// Identify activity from the composer, the current message and visible controls.
    private static func inspect(_ content: AXUIElement, session: inout ClaudeDesktopSession) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.25
        enum Scope { case document, transcript, latestMessage, messageActions }
        var stack: [(AXUIElement, Scope)] = [(content, .document)]
        let readsTurns = session.surface == "Chat"
        var latestOrdinal: Int?
        var generatingReply = ClaudeDesktopMessage.GeneratingReply()
        var author: ClaudeDesktopMessage.Kind?
        var conflictingAuthors = false
        var hasReplyAction = false
        var announcedFinish = false
        var sawComposer = false
        defer {
            if stack.isEmpty, let ordinal = latestOrdinal, let author, !conflictingAuthors {
                let finished = author == .assistant && (hasReplyAction || announcedFinish)
                session.latestMessage = ClaudeDesktopMessage(ordinal: ordinal, kind: finished ? .finishedReply : author)
            } else if stack.isEmpty, latestOrdinal == nil, session.working {
                session.latestMessage = generatingReply.message
            }
        }
        for _ in 0..<1600 {
            guard let (element, inherited) = stack.popLast() else { return sawComposer || session.waitingForInput || session.working }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            let role = attribute(element, "AXRole") as? String ?? ""
            if role == "AXWebArea" && !CFEqual(element, content) { continue }
            if role == "AXTextArea" { sawComposer = true }
            var scope = inherited
            if readsTurns {
                if scope == .document, ["AXGroup", "AXList"].contains(role),
                   ["messages de la conversation", "conversation messages", "chat messages"].contains(name(element).lowercased()) {
                    scope = .transcript
                } else if scope == .transcript, ["AXGroup", "AXListItem"].contains(role),
                          let position = generatingReply.observe(name(element)) {
                    // Older messages can contain questions, action bars and even
                    // quoted status announcements. Only inspect the latest group.
                    guard position.ordinal == position.total else { continue }
                    latestOrdinal = position.ordinal
                    scope = .latestMessage
                } else if scope == .latestMessage, role == "AXHeading",
                          let found = ClaudeDesktopMessage.author(name(element)) {
                    if let author, author != found { conflictingAuthors = true }
                    author = found
                } else if scope == .latestMessage, ["AXToolbar", "AXGroup"].contains(role),
                          ["actions du message", "message actions"].contains(name(element).lowercased()) {
                    scope = .messageActions
                } else if scope == .messageActions, ["AXButton", "AXCheckBox"].contains(role) {
                    hasReplyAction = hasReplyAction || ClaudeDesktopMessage.isReplyAction(name(element))
                } else if scope == .document, role == "AXStaticText" {
                    announcedFinish = announcedFinish || ClaudeDesktopMessage.finishedAnnouncement(name(element))
                }
            }
            if role == "AXToolbar", scope == .messageActions {
                stack += children(element).map { ($0, scope) }
                continue
            }
            if ["AXLink", "AXTextField", "AXTextArea", "AXStaticText", "AXHeading", "AXToolbar", "AXMenu"].contains(role) { continue }
            if role == "AXButton" {
                let label = name(element).lowercased()
                if ["stop", "arrêter", "stop response", "stop generating", "stop generating response", "arrêter la réponse", "arrêter la génération"].contains(label) {
                    session.working = true
                }
                continue
            }
            let subrole = attribute(element, "AXSubrole") as? String
            if subrole == "AXLandmarkNavigation" || subrole == "AXLandmarkComplementary" { continue }
            let items = children(element)
            if role == "AXRadioGroup" || role == "AXGroup", (2...20).contains(items.count) {
                let roles = items.map { attribute($0, "AXRole") as? String ?? "" }
                var titles = [name(element)]
                titles += zip(items, roles).compactMap { item, type in
                    ["AXHeading", "AXStaticText"].contains(type) ? name(item) : nil
                }
                let radio = role == "AXRadioGroup"
                let dialog = ["AXDialog", "AXApplicationDialog", "AXApplicationAlertDialog"].contains(subrole ?? "")
                let hasChoices = radio || roles.contains("AXList") || roles.contains("AXRadioGroup")
                if isQuestion(titles) && (hasChoices || hasPageIndicator(in: titles)) {
                    session.waitingForInput = true
                } else if dialog && isPermissionRequest(titles: titles, options: enabledChoices(items)) {
                    session.waitingForInput = true
                }
            }
            // Prefer the composer and the most recent messages at the end.
            stack += items.map { ($0, scope) }
        }
        return stack.isEmpty && (sawComposer || session.waitingForInput || session.working)
    }

    /// A fieldset may wrap its controls in a layout group or a list.
    private static func enabledChoices(_ items: [AXUIElement]) -> [String] {
        var stack = items.reversed().map { ($0, 0) }
        var choices: [String] = []
        var selectable: [String] = []
        for _ in 0..<64 {
            guard let (item, depth) = stack.popLast() else { return selectable.count >= 2 ? selectable : choices }
            let role = attribute(item, "AXRole") as? String ?? ""
            if ["AXButton", "AXRadioButton", "AXCheckBox"].contains(role) {
                guard attribute(item, "AXEnabled") as? Bool == true else { continue }
                let label = name(item)
                guard !label.isEmpty else { continue }
                choices.append(label)
                if role != "AXButton" || attribute(item, "AXSubrole") as? String == "AXToggle" ||
                    attribute(item, "AXValue") is NSNumber { selectable.append(label) }
            } else if depth < 3 && ["AXGroup", "AXList", "AXListItem"].contains(role) {
                stack.append(contentsOf: children(item).reversed().map { ($0, depth + 1) })
            }
        }
        return []
    }

    private static func isPermissionRequest(titles: [String], options: [String]) -> Bool {
        let labels = Set(options.map { $0.lowercased() })
        return titles.contains(where: { !$0.isEmpty })
            && !labels.isDisjoint(with: ["allow", "allow once", "autoriser", "autoriser une fois"])
            && !labels.isDisjoint(with: ["deny", "decline", "refuser"])
    }

    private static func isQuestion(_ titles: [String]) -> Bool {
        titles.contains { title in
            if title.contains("?") || title.contains("？") { return true }
            let text = title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .replacingOccurrences(of: "’", with: "'").trimmingCharacters(in: .whitespacesAndNewlines)
            if ["rank ", "ranking", "classez", "classement", "par ordre"].contains(where: text.contains) { return false }
            return ["one or more", "all that apply", "multiple options", "multiple answers", "plusieurs", "toutes les options",
                    "choose one", "select one", "choose a single", "select a single", "choose 1", "choisissez l'une",
                    "selectionnez l'une", "choisissez une", "selectionnez une", "une seule"].contains(where: text.contains)
        }
    }

    private static func hasPageIndicator(in titles: [String]) -> Bool {
        func isValid(_ text: Substring) -> Bool {
            let numbers = text.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
            return numbers.count == 2 && numbers[0] >= 1 && numbers[0] <= numbers[1]
        }
        for text in titles.dropFirst() {
            if text.range(of: #"^\s*[0-9]{1,3}\s*(?:of|sur|/)\s*[0-9]{1,3}\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                return isValid(text[...])
            }
        }
        guard let context = titles.first,
              let range = context.range(of: #"\bquestion\s+[0-9]{1,3}\s*(?:of|sur|/)\s*[0-9]{1,3}\b"#, options: [.regularExpression, .caseInsensitive]) else { return false }
        return isValid(context[range])
    }

    private static func attached(_ content: AXUIElement, to window: AXUIElement) -> Bool {
        guard attribute(window, "AXRole") as? String == "AXWindow" else { return false }
        if let owner = attribute(content, "AXWindow"), CFGetTypeID(owner) == AXUIElementGetTypeID() {
            return CFEqual(owner, window)
        }
        var current = content
        for _ in 0..<64 {
            if CFEqual(current, window) { return true }
            guard let parent = attribute(current, "AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            current = parent as! AXUIElement
        }
        return false
    }

    private func documentIsCurrent(_ shown: Displayed, content: AXUIElement) -> Bool {
        guard lifecycleLock.withLock({ active }), AXIsProcessTrusted(),
              let owner = NSRunningApplication(processIdentifier: shown.pid), !owner.isTerminated,
              owner.bundleIdentifier == targetBundleID else { return false }
        let windowAddress = Self.url(shown.window, "AXDocument")
        if let windowAddress, ["https", "http"].contains(windowAddress.scheme?.lowercased() ?? ""),
           ClaudeDesktopSession(url: windowAddress, title: "")?.id != shown.session.id {
            // A tab switch can update the window route before the retained
            // web area stops reporting the previous URL and window owner.
            return false
        }
        if let address = Self.url(content, "AXURL") {
            return ClaudeDesktopSession(url: address, title: "")?.id == shown.session.id
        }
        // Match the same fallback used for discovery, exclusively for the
        // original attached web area when its own URL attribute is missing.
        guard CFEqual(shown.content, content), Self.attached(content, to: shown.window),
              let address = windowAddress else { return false }
        return ClaudeDesktopSession(url: address, title: "")?.id == shown.session.id
    }

    private func currentContent(_ shown: Displayed) -> AXUIElement? {
        let (documents, _, hasRemoteDocument) = Self.conversations(in: shown.window)
        if let (_, content) = documents.first(where: { $0.0.id == shown.session.id }) {
            return documentIsCurrent(shown, content: content) ? content : nil
        }
        // A local Electron shell can remain enumerable on another Space while
        // its remote web area disappears from AXChildren. A different live
        // remote document, a closed window or detached content revokes it.
        guard !hasRemoteDocument, documentIsCurrent(shown, content: shown.content),
              Self.attached(shown.content, to: shown.window) else { return nil }
        return shown.content
    }

    private static func focusedWindow(_ app: NSRunningApplication) -> AXUIElement? {
        guard !app.isTerminated else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard let window = attribute(root, kAXFocusedWindowAttribute as String),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement)
    }

    /// A retained background window can outlive the conversation it originally displayed.
    func focus(_ id: String, codeSessionID: String? = nil, completion: @escaping (Bool) -> Void) {
        queue.async { [self] in
            guard let shown = cache.displayed[id], let app = NSRunningApplication(processIdentifier: shown.pid),
                  app.bundleIdentifier == targetBundleID, lifecycleLock.withLock({ active }) else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            if currentContent(shown) == nil {
                openChat(shown.session, in: app, completion: completion)
                return
            }
            if let local = shown.session.codeLocalID {
                guard let expected = codeSessionID.flatMap(UUID.init(uuidString:)),
                      shown.session.codeSessionID == expected,
                      cache.codeMetadata.session(for: local, refresh: true) == expected else {
                    DispatchQueue.main.async { completion(false) }
                    return
                }
            }
            let window = shown.window
            if Self.attribute(window, kAXMinimizedAttribute as String) as? Bool == true {
                AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            let activated = DispatchQueue.main.sync {
                guard lifecycleLock.withLock({ active }), !app.isTerminated else { return false }
                if app.isHidden { _ = app.unhide() }
                return app.activate() || app.isActive
            }
            guard activated, currentContent(shown) != nil,
                  AXUIElementPerformAction(window, kAXRaiseAction as CFString) == .success else {
                DispatchQueue.main.async { completion(false) }
                return
            }
            let root = AXUIElementCreateApplication(shown.pid)
            AXUIElementSetMessagingTimeout(root, 0.15)
            let deadline = ProcessInfo.processInfo.systemUptime + 1
            var opened = false
            repeat {
                if NSWorkspace.shared.frontmostApplication?.processIdentifier == shown.pid,
                   let focused = Self.attribute(root, kAXFocusedWindowAttribute as String),
                   CFEqual(focused, window) {
                    opened = currentContent(shown) != nil
                    break
                }
                Thread.sleep(forTimeInterval: 0.04)
            } while lifecycleLock.withLock({ active }) && ProcessInfo.processInfo.systemUptime < deadline
            DispatchQueue.main.async { [opened] in completion(opened) }
        }
    }

    /// A different tab can occupy the original window. Dispatch only the
    /// recorded Chat UUID to the running Claude bundle and confirm where it landed.
    private func openChat(_ session: ClaudeDesktopSession, in app: NSRunningApplication, completion: @escaping (Bool) -> Void) {
        guard targetBundleID == Self.bundleID, let url = session.chatLink, let bundle = app.bundleURL else {
            DispatchQueue.main.async { completion(false) }
            return
        }
        DispatchQueue.main.async { [self] in
            guard !app.isTerminated, lifecycleLock.withLock({ active }) else { completion(false); return }
            NSWorkspace.shared.open([url], withApplicationAt: bundle, configuration: NSWorkspace.OpenConfiguration()) { opened, error in
                guard error == nil, opened?.processIdentifier == app.processIdentifier else {
                    DispatchQueue.main.async { completion(false) }
                    return
                }
                self.queue.async { [self] in
                    let deadline = ProcessInfo.processInfo.systemUptime + 3
                    repeat {
                        guard lifecycleLock.withLock({ active }), !app.isTerminated else { break }
                        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier,
                           let window = Self.focusedWindow(app),
                           Self.conversations(in: window).0.contains(where: { $0.0.id == session.id }) {
                            DispatchQueue.main.async { completion(true) }
                            return
                        }
                        Thread.sleep(forTimeInterval: 0.1)
                    } while ProcessInfo.processInfo.systemUptime < deadline
                    DispatchQueue.main.async { completion(false) }
                }
            }
        }
    }
}
