// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import os.log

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
                guard !snapshot.working, !snapshot.waitingForInput, snapshot.question == nil else { return false }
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

/// Snapshots of conversations and their currently displayed response controls.
struct ClaudeDesktopSession: Equatable {
    let id: String
    let surface: String
    let codeLocalID: UUID?
    var codeSessionID: UUID?
    var title: String
    var working = false
    var latestMessage: ClaudeDesktopMessage?
    var waitingForInput = false
    var question: String?
    var questionPage: ClaudeDesktopQuestionPage?
    var choiceForm: ClaudeDesktopChoiceForm?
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
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "vorssaint", category: "ClaudeDesktopAnswers")
    private let targetBundleID: String
    private let report: Report
    private let lifecycleLock = NSLock()
    private var active = true
    private struct Displayed {
        var session: ClaudeDesktopSession
        let window: AXUIElement
        let content: AXUIElement
        let form: ClaudeDesktopFormControls?
        let pid: pid_t
        let lastSeen: TimeInterval
    }

    // Owned by the reader queue. WindowServer may omit an Electron window from
    // AXWindows on a different Space while its web area still answers queries.
    private final class WindowCache {
        var displayed: [String: Displayed] = [:]
        var codeMetadata = ClaudeDesktopCodeMetadata()
        struct Receipt {
            enum Stage { case draft, advance, final }
            let token: UUID
            let baseline: ClaudeDesktopFormControls
            let pid: pid_t
            let started: TimeInterval
            var stage: Stage
        }
        var receipts: [String: Receipt] = [:]
    }
    private let cache = WindowCache()

    convenience init(report: @escaping Report) {
        self.init(targetBundleID: Self.bundleID, report: report)
    }

    #if VORSSAINT_DEVELOPMENT
    private var simulateLostFixtureReplies = false
    static func fixture(simulateLostReplies: Bool = false, report: @escaping Report) -> ClaudeDesktopSessions {
        let client = ClaudeDesktopSessions(targetBundleID: "com.vorssaint.tests.claude-desktop-form", report: report)
        client.simulateLostFixtureReplies = simulateLostReplies
        return client
    }

    // Installed only in the separate Developer probe process, before polling starts.
    // The production URL/surface checks still run after the fixture route is mapped.
    private static var chromiumFixture: (app: NSRunningApplication, url: URL)?
    static func chromiumFixture(pid: pid_t, port: UInt16, report: @escaping Report) -> ClaudeDesktopSessions? {
        guard CommandLine.arguments.dropFirst().first == "--test-claude-chromium-form",
              let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == "com.google.chrome.for.testing", !app.isTerminated, port > 0,
              let url = URL(string: "http://127.0.0.1:\(port)/chat/204c3d51-d035-4d06-9324-5940372abc09") else { return nil }
        chromiumFixture = (app, url)
        return ClaudeDesktopSessions(targetBundleID: "com.google.chrome.for.testing", report: report)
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
        cache.receipts = cache.receipts.filter { id, receipt in
            cache.displayed[id]?.session.choiceForm?.id == receipt.token
        }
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

    static func children(_ element: AXUIElement) -> [AXUIElement] {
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
        let address = value as? URL ?? (value as? String).flatMap(URL.init(string:))
        #if VORSSAINT_DEVELOPMENT
        if let fixture = chromiumFixture, address == fixture.url {
            return URL(string: "https://claude.ai" + fixture.url.path)
        }
        #endif
        return address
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
    /// Print counts and page numbers without conversation titles, URLs or answers.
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
            let questions = sessions.compactMap(\.question)
            let choices = questions.map { $0.components(separatedBy: "\n• ").count - 1 }
            let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
            let forms = sessions.compactMap(\.choiceForm)
            let pages = sessions.compactMap(\.questionPage).map { "\($0.number)/\($0.total)" }
            print("Claude frontmost: \(front), published windows: \(windows), Chat: \(sessions.filter { $0.surface == "Chat" }.count), Cowork: \(sessions.filter { $0.surface == "Cowork" }.count), waiting: \(sessions.filter(\.waitingForInput).count), requests: \(questions.count), answerable: \(forms.count), skippable: \(forms.filter(\.canSkip).count), custom: \(forms.filter(\.allowsCustomAnswer).count), choices: \(choices), unverified: \(sessions.filter(\.statusUnverified).count), complete: \(complete)")
            fflush(stdout)
            if !pages.isEmpty { print("Question pages: \(pages.joined(separator: ", "))") }
            for session in sessions where session.controlsRead && !session.statusUnverified {
                guard let message = session.latestMessage else { continue }
                print("Latest message: \(message.ordinal), \(message.kind)")
            }
        }
        for shown in cache.displayed.values where shown.session.question != nil && shown.form == nil {
            if let message = shown.session.question { diagnose(shown.content, message: message) }
        }
        return 0
    }

    /// A unsupported-form diagnosis contains accessibility structure and state
    /// types only. Never print the conversation, question or option labels.
    private static func diagnose(_ content: AXUIElement, message: String) {
        let title = message.components(separatedBy: "\n• ").first ?? ""
        var stack = [content]
        func describe(_ node: AXUIElement) -> String {
            let role = attribute(node, "AXRole") as? String ?? "-"
            let subrole = attribute(node, "AXSubrole") as? String ?? "-"
            let enabled = attribute(node, "AXEnabled") as? Bool
            let val = attribute(node, "AXValue")
            let valueType: String
            if let n = val as? NSNumber { valueType = "number(\(n == 0 || n == 1 ? "binary" : "other"))" }
            else if let v = val as? String { valueType = ["0","1","true","false"].contains(v) ? "boolean-string" : "text" }
            else { valueType = val == nil ? "absent" : "other" }
            var acts: CFArray?
            _ = AXUIElementCopyActionNames(node, &acts)
            let press = (acts as? [String])?.contains(kAXPressAction as String) == true
            return "\(role)/\(subrole) enabled=\(enabled == true) value=\(valueType) press=\(press)"
        }
        for _ in 0..<1600 {
            guard let node = stack.popLast() else { break }
            let role = attribute(node, "AXRole") as? String ?? ""
            let items = children(node)
            if ["AXGroup", "AXRadioGroup"].contains(role), (2...20).contains(items.count) {
                let roles = items.map { attribute($0, "AXRole") as? String ?? "" }
                let titles = [name(node)] + zip(items, roles).compactMap { item, role in
                    ["AXStaticText", "AXHeading"].contains(role) ? name(item) : nil
                }
                if titles.contains(title) {
                    print("Form group \(describe(node)), context mode \(String(describing: ClaudeDesktopFormControls.selectionMode(context: titles[0], radio: false, checkboxes: false))), child count \(items.count)")
                    var pending = items.reversed().map { ($0, 0) }
                    for _ in 0..<100 {
                        guard let (item, depth) = pending.popLast() else { break }
                        print(String(repeating: "  ", count: depth) + describe(item))
                        if depth < 5 { pending += children(item).reversed().map { ($0, depth + 1) } }
                    }
                    return
                }
            }
            if !["AXLink", "AXTextField", "AXTextArea", "AXStaticText", "AXHeading", "AXToolbar", "AXMenu", "AXButton"].contains(role) {
                stack += items
            }
        }
    }
    #endif

    private static func applications(for target: String) -> [NSRunningApplication] {
        #if VORSSAINT_DEVELOPMENT
        if let fixture = chromiumFixture, target == "com.google.chrome.for.testing" {
            return fixture.app.isTerminated ? [] : [fixture.app]
        }
        #endif
        return NSRunningApplication.runningApplications(withBundleIdentifier: target)
    }

    private static func scan(_ cache: WindowCache, target: String = bundleID, countWindows: ((Int) -> Void)? = nil) -> ([ClaudeDesktopSession], Bool) {
        let apps = applications(for: target)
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
                    var form: ClaudeDesktopFormControls?
                    if let local = snapshot.codeLocalID {
                        snapshot.codeSessionID = cache.codeMetadata.session(for: local)
                    } else {
                        snapshot.controlsRead = inspect(content, session: &snapshot, form: &form, statusOnly: target == bundleID)
                    }
                    let previous = cache.displayed[session.id]
                    bind(&form, to: &snapshot, content: content, previous: previous, receipt: cache.receipts[session.id])
                    let seen = snapshot.controlsRead ? now : (previous?.lastSeen ?? now)
                    if !snapshot.controlsRead, let previous {
                        snapshot.working = snapshot.working || previous.session.working
                        snapshot.waitingForInput = snapshot.waitingForInput || previous.session.waitingForInput
                        if snapshot.question == nil {
                            snapshot.question = previous.session.question
                            snapshot.questionPage = previous.session.questionPage
                            snapshot.choiceForm = previous.session.choiceForm
                            form = previous.form
                        }
                        snapshot.statusUnverified = now - seen > 15
                    }
                    cache.displayed[session.id] = Displayed(session: snapshot, window: window, content: content,
                                                            form: form, pid: app.processIdentifier, lastSeen: seen)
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
                fresh.question = nil
                fresh.questionPage = nil
                fresh.choiceForm = nil
                var form: ClaudeDesktopFormControls?
                if let local = fresh.codeLocalID {
                    fresh.title = address.flatMap { ClaudeDesktopSession(url: $0, title: name(old.content))?.title } ?? fresh.title
                    fresh.codeSessionID = cache.codeMetadata.session(for: local)
                    fresh.controlsRead = true
                } else {
                    fresh.controlsRead = inspect(old.content, session: &fresh, form: &form, statusOnly: target == bundleID)
                }
                bind(&form, to: &fresh, content: old.content, previous: old, receipt: cache.receipts[id])
                if fresh.controlsRead {
                    fresh.statusUnverified = false
                    cache.displayed[id] = Displayed(session: fresh, window: old.window, content: old.content,
                                                    form: form, pid: old.pid, lastSeen: now)
                    result[id] = fresh
                    continue
                }
            }
            // A genuine close destroys the window. A tab switch can leave a
            // running task or an unanswered question in the previous chat.
            var role: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(old.window, "AXRole" as CFString, &role)
            if status == .invalidUIElement || otherCodeDocument || now - old.lastSeen > AgentSessionMonitor.staleInterval ||
                (address != nil && currentID != id && !snapshot.working && !snapshot.waitingForInput && snapshot.question == nil) {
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

    private static func bind(_ form: inout ClaudeDesktopFormControls?, to snapshot: inout ClaudeDesktopSession,
                             content: AXUIElement, previous: Displayed?, receipt: WindowCache.Receipt?) {
        if form == nil, let previous, CFEqual(content, previous.content),
           let old = previous.form, let page = snapshot.questionPage,
           old.page == page, old.question == snapshot.question {
            // The same numbered heading can outlive its list under occlusion.
            // Keep its draft for presentation. Every write rediscovers the
            // current controls before applying an answer.
            form = old
            snapshot.choiceForm = previous.session.choiceForm
            snapshot.controlsRead = false
            return
        }
        if let receipt, let previous, previous.pid == receipt.pid, receipt.baseline.page != nil {
            // Electron can replace the whole native group while the answer is
            // in flight. Keep the sent token on that same numbered question.
            if let form, receipt.baseline.sameContents(as: form) {
                snapshot.choiceForm = form.descriptor(id: receipt.token)
                return
            }
            // A transient disappearance between numbered pages isn't completion.
            if form == nil, snapshot.question == nil, snapshot.questionPage == nil,
               previous.session.choiceForm?.id == receipt.token,
               receipt.baseline.page?.hasNextPage == true,
               ProcessInfo.processInfo.systemUptime - receipt.started < 60 {
                snapshot.question = previous.session.question
                snapshot.questionPage = previous.session.questionPage
                snapshot.choiceForm = previous.session.choiceForm
                form = previous.form
                snapshot.controlsRead = false
                return
            }
        }
        guard let form else { return }
        let previousID = previous.flatMap { prior -> UUID? in
            guard CFEqual(prior.content, content), let old = prior.form,
                  old.samePage(as: form) || (old.page != nil && old.sameContents(as: form)) else { return nil }
            return prior.session.choiceForm?.id
        }
        snapshot.choiceForm = form.descriptor(id: previousID ?? UUID())
    }

    /// Electron exposes native radio groups as well as groups of ordinary
    /// buttons. Require a question and at least two enabled choices in the
    /// same group. A question mark in a past message is insufficient.
    private static func inspect(_ content: AXUIElement, session: inout ClaudeDesktopSession,
                                form: inout ClaudeDesktopFormControls?, stopAtForm: Bool = false, statusOnly: Bool = false) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 1.25
        enum Scope { case document, transcript, latestMessage, messageActions }
        var stack: [(AXUIElement, Scope)] = [(content, .document)]
        let readsTurns = statusOnly && session.surface == "Chat"
        var latestOrdinal: Int?
        var author: ClaudeDesktopMessage.Kind?
        var conflictingAuthors = false
        var hasReplyAction = false
        var announcedFinish = false
        var sawComposer = false
        defer {
            if stack.isEmpty, let ordinal = latestOrdinal, let author, !conflictingAuthors {
                let finished = author == .assistant && (hasReplyAction || announcedFinish)
                session.latestMessage = ClaudeDesktopMessage(ordinal: ordinal, kind: finished ? .finishedReply : author)
            }
        }
        for _ in 0..<1600 {
            guard let (element, inherited) = stack.popLast() else { return sawComposer || session.waitingForInput || session.question != nil || session.working }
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
                          let position = ClaudeDesktopMessage.position(name(element)) {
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
                if statusOnly {
                    // A visible form signals attention; the monitor stores no
                    // question, draft, answer choices or actionable AX controls.
                    let hasChoices = radio || roles.contains("AXList") || roles.contains("AXRadioGroup")
                    if ClaudeDesktopFormControls.isQuestion(titles),
                       hasChoices || ClaudeDesktopFormControls.pageIndicator(in: titles) != nil {
                        session.waitingForInput = true
                    } else if dialog, permission(titles: titles, options: enabledChoices(items)) != nil {
                        session.waitingForInput = true
                    }
                    stack += items.map { ($0, scope) }
                    continue
                }
                if session.question == nil, !dialog,
                   let controls = ClaudeDesktopFormControls.read(element, items: items, roles: roles, titles: titles) {
                    form = controls
                    session.question = ([controls.question] + controls.choices.map { "• " + $0.label }).joined(separator: "\n")
                    session.questionPage = controls.page
                    if stopAtForm { return true }
                } else if session.question == nil, !dialog,
                          let page = ClaudeDesktopFormControls.pageIndicator(in: titles),
                          let question = ClaudeDesktopFormControls.heading(in: items, context: titles[0]),
                          ClaudeDesktopFormControls.isQuestion(titles) {
                    // The numbered heading can appear before the answer list,
                    // or stay visible when Claude collapses that list.
                    session.questionPage = page
                    session.question = question
                } else if session.question == nil && (dialog || radio || titles.contains(where: { $0.contains("?") || $0.contains("？") })) {
                    // In Claude Chat the choices live in their own list. The
                    // surrounding buttons navigate, collapse or skip the form.
                    let lists = zip(items, roles).compactMap { item, type -> AXUIElement? in
                        if type == "AXList" { return item }
                        guard type == "AXGroup" else { return nil }
                        let members = children(item)
                        guard members.count >= 2, members.allSatisfy({
                            ["AXButton", "AXCheckBox", "AXRadioButton"].contains(attribute($0, "AXRole") as? String ?? "")
                        }) else { return nil }
                        return item
                    }
                    let options = enabledChoices(lists.count == 1 ? lists : items)
                    if session.question == nil {
                        session.question = question(titles: titles, options: options, radio: radio)
                            ?? (dialog ? permission(titles: titles, options: options) : nil)
                    }
                }
            }
            // Prefer the composer and the most recent messages at the end.
            stack += items.map { ($0, scope) }
        }
        return stack.isEmpty && (sawComposer || session.waitingForInput || session.question != nil || session.working)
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

    static func permission(titles: [String], options: [String]) -> String? {
        let labels = Set(options.map { $0.lowercased() })
        guard !labels.isDisjoint(with: ["allow", "allow once", "autoriser", "autoriser une fois"]),
              !labels.isDisjoint(with: ["deny", "decline", "refuser"]),
              let title = titles.first(where: { !$0.isEmpty }) else { return nil }
        return ([title] + options.map { "• " + $0 }).joined(separator: "\n")
    }

    static func question(titles: [String], options: [String], radio: Bool) -> String? {
        let controls = ["copy", "copy message", "edit", "retry", "share", "copier", "modifier", "réessayer", "partager"]
        guard !options.contains(where: { controls.contains($0.lowercased()) }), (2...20).contains(options.count), Set(options).count == options.count,
              let title = titles.first(where: { $0.contains("?") || $0.contains("？") || (radio && ClaudeDesktopFormControls.isQuestion([$0])) }) else { return nil }
        return ([title] + options.map { "• " + $0 }).joined(separator: "\n")
    }

    /// The notch explicitly submits one displayed page. Perform AXPress on the
    /// verified native controls on the reader queue, without raising any window.
    func answer(sessionID: String, form: ClaudeDesktopChoiceForm, choices: [String],
                completion: @escaping (ClaudeDesktopAnswerResult) -> Void) {
        answer(sessionID: sessionID, form: form, response: .choices(choices), completion: completion)
    }

    func answer(sessionID: String, form: ClaudeDesktopChoiceForm, response: ClaudeDesktopFormResponse,
                completion: @escaping (ClaudeDesktopAnswerResult) -> Void) {
        queue.async { [self] in
            let result = sendAnswer(in: sessionID, form: form, response: response)
            if lifecycleLock.withLock({ active }) { publish() }
            DispatchQueue.main.async { completion(result) }
            if result == .awaitingNextPage, let receipt = cache.receipts[sessionID], receipt.token == form.id {
                for delay in [0.35, 1.0, 2.0, 4.0] {
                    queue.asyncAfter(deadline: .now() + delay) { [weak self] in
                        guard let self, self.lifecycleLock.withLock({ self.active }),
                              self.cache.receipts[sessionID]?.token == form.id else { return }
                        self.publish()
                    }
                }
                checkStalledPage(sessionID: sessionID, receipt: receipt, completion: completion)
            }
        }
    }

    /// A numbered page can acknowledge the draft and ignore its first Next
    /// press. Only the user may retry, after the same actionable page returns.
    private func checkStalledPage(sessionID: String, receipt: WindowCache.Receipt,
                                  completion: @escaping (ClaudeDesktopAnswerResult) -> Void) {
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.lifecycleLock.withLock({ self.active }),
                  let pending = self.cache.receipts[sessionID], pending.token == receipt.token,
                  pending.started == receipt.started, pending.stage != .final,
                  let shown = self.cache.displayed[sessionID], shown.pid == receipt.pid,
                  shown.session.choiceForm?.id == receipt.token else { return }
            if case .same(let fresh, _) = self.pageState(shown, original: receipt.baseline), fresh.page?.hasNextPage == true {
                Self.log.notice("Intermediate page still displayed after action, stage=\(String(describing: pending.stage), privacy: .public)")
                self.cache.receipts[sessionID]?.stage = .draft
                self.publish()
                DispatchQueue.main.async { completion(.retryable) }
            } else if ProcessInfo.processInfo.systemUptime - receipt.started < AgentSessionMonitor.staleInterval {
                self.checkStalledPage(sessionID: sessionID, receipt: receipt, completion: completion)
            }
        }
    }

    private enum PageState {
        case same(ClaudeDesktopFormControls, content: AXUIElement)
        case advanced
        case finished
        case unavailable(String)

        var reason: String {
            switch self {
            case .unavailable(let reason): return reason
            case .advanced, .finished: return "page changed"
            case .same: return "current"
            }
        }
    }

    /// Check ancestry instead of trusting an element which Electron detached
    /// or moved into a different document between two polling cycles.
    private static func belongs(_ element: AXUIElement, to ancestor: AXUIElement, acrossWebArea: Bool = false) -> Bool {
        var current = element
        for _ in 0..<64 {
            if CFEqual(current, ancestor) { return true }
            if !acrossWebArea, attribute(current, "AXRole") as? String == "AXWebArea" { return false }
            guard let parent = attribute(current, "AXParent"), CFGetTypeID(parent) == AXUIElementGetTypeID() else { return false }
            current = parent as! AXUIElement
        }
        return false
    }

    private static func attached(_ content: AXUIElement, to window: AXUIElement) -> Bool {
        guard attribute(window, "AXRole") as? String == "AXWindow" else { return false }
        if let owner = attribute(content, "AXWindow"), CFGetTypeID(owner) == AXUIElementGetTypeID() {
            return CFEqual(owner, window)
        }
        return belongs(content, to: window, acrossWebArea: true)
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

    private func pageState(_ shown: Displayed, original: ClaudeDesktopFormControls) -> PageState {
        guard let content = currentContent(shown) else { return .unavailable("conversation window unavailable") }
        // Read the current tree. A detached React group can keep answering AX
        // queries about page 1 even after the same document exposes page 2.
        var snapshot = shown.session
        snapshot.question = nil
        snapshot.questionPage = nil
        snapshot.working = false
        var replacement: ClaudeDesktopFormControls?
        let complete = Self.inspect(content, session: &snapshot, form: &replacement, stopAtForm: true)
        guard documentIsCurrent(shown, content: content) else { return .unavailable("document changed") }
        if let replacement {
            if original.samePage(as: replacement) || (original.page != nil && original.sameContents(as: replacement)) {
                return .same(replacement, content: content)
            }
            return original.hasAdvanced(to: replacement) ? .advanced : .unavailable("question changed")
        }
        if let before = original.page, let after = snapshot.questionPage,
           before.total == after.total, after.number == before.number + 1 { return .advanced }
        if complete && snapshot.question == nil && original.page?.hasNextPage != true { return .finished }
        // WindowServer can omit even the root's children while the attached
        // numbered question still answers AX queries. A complete empty chat
        // or a different document/page must never revive the old controls.
        if !complete, snapshot.question == nil, original.page != nil, CFEqual(shown.content, content),
           Self.children(content).isEmpty, Self.belongs(original.group, to: content),
           let live = original.refreshed(), original.samePage(as: live) {
            return .same(live, content: content)
        }
        return .unavailable(complete ? "form absent" : "incomplete question tree")
    }

    /// A background renderer may omit its web area or controls for one
    /// observation. Retry discovery only; never replay a native action.
    private func pageBeforeWrite(_ shown: Displayed, original: ClaudeDesktopFormControls) -> PageState {
        let deadline = ProcessInfo.processInfo.systemUptime + 1
        var state = pageState(shown, original: original)
        while case .unavailable = state, lifecycleLock.withLock({ active }),
              ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.12)
            state = pageState(shown, original: original)
        }
        return state
    }

    private func sendAnswer(in sessionID: String, form: ClaudeDesktopChoiceForm, response: ClaudeDesktopFormResponse,
                            visitIsCurrent: () -> Bool = { true }) -> ClaudeDesktopAnswerResult {
        // Once per refused submission, never per polling pass. Stage names
        // are fixed diagnostics; no session identifier, option or draft is logged.
        func unavailable(_ reason: String) -> ClaudeDesktopAnswerResult {
            Self.log.notice("Answer unavailable: \(reason, privacy: .public)")
            return .unavailable
        }
        if let receipt = cache.receipts[sessionID], receipt.token == form.id {
            if receipt.stage == .final { return .unconfirmed }
            if receipt.stage == .advance { return .awaitingNextPage }
        }
        guard form.accepts(response) else { return unavailable("unsupported response") }
        guard let shown = cache.displayed[sessionID], shown.session.choiceForm?.id == form.id else { return unavailable("expired question") }
        guard let original = shown.form else { return unavailable("no cached form") }
        let state = pageBeforeWrite(shown, original: original)
        guard case .same(let initial, _) = state else { return unavailable(state.reason) }
        let observed = initial.descriptor(id: form.id)
        guard observed.canReconcile(form, with: response) else { return unavailable("independent native draft edit") }
        guard observed.accepts(response) else { return unavailable("native response control unavailable") }
        var current = initial
        var attempted = false
        var refusal = "reconciling draft"
        var lastAXResult: Int32 = 0
        var completionFirstSeen: TimeInterval?
        let requested: Set<String>
        let customText: String?
        switch response {
        case .skip: requested = []; customText = nil
        case .choices(let choices): requested = Set(choices); customText = nil
        case .custom(let choices, let text): requested = Set(choices); customText = text
        }

        // A renderer can briefly remove its form between React commits. An
        // empty document is completion evidence only on a final page and only
        // after the composer has remained visible on consecutive reads.
        func readPage() -> PageState {
            let state = pageState(shown, original: original)
            if case .finished = state {
                let now = ProcessInfo.processInfo.systemUptime
                if let first = completionFirstSeen, now - first >= 0.35 { return .advanced }
                if completionFirstSeen == nil { completionFirstSeen = now }
                return .unavailable("waiting for consecutive reads")
            }
            completionFirstSeen = nil
            return state
        }

        func pause(_ interval: inout TimeInterval, until deadline: TimeInterval) {
            let remaining = deadline - ProcessInfo.processInfo.systemUptime
            if remaining > 0 { Thread.sleep(forTimeInterval: min(interval, remaining)) }
            interval = min(0.45, interval * 1.6)
        }

        func write(in live: ClaudeDesktopFormControls, stage: WindowCache.Receipt.Stage,
                   resolve: (ClaudeDesktopFormControls) -> AXUIElement?, action: (AXUIElement) -> AXError) -> Bool {
            // Resolve by purpose on the current page. Entering Other can replace
            // Skip with Next and replace every native handle before we press it.
            let state = pageBeforeWrite(shown, original: live)
            guard case .same(let fresh, let content) = state else { refusal = state.reason; return false }
            guard live.choices.map(\.selected) == fresh.choices.map(\.selected), fresh.footer.text == live.footer.text else {
                refusal = "native draft changed before action"
                return false
            }
            guard let target = resolve(fresh), documentIsCurrent(shown, content: content) else {
                refusal = "response target changed"
                return false
            }
            // The target came directly from the verified form's AXChildren.
            // Electron may omit ignored containers from the reverse AXParent
            // chain. A second upward walk is not an ownership requirement.
            return lifecycleLock.withLock {
                guard active, visitIsCurrent() else { return false }
                var result = action(target)
                #if VORSSAINT_DEVELOPMENT
                if simulateLostFixtureReplies && result == .success { result = .cannotComplete }
                #endif
                lastAXResult = result.rawValue
                // The renderer may receive a write before the AX IPC reply
                // times out. Inspect the resulting state without replaying it.
                guard result == .success || result == .cannotComplete || result == .failure else {
                    refusal = "AX action rejected (\(result.rawValue))"
                    return false
                }
                attempted = true
                cache.receipts[sessionID] = .init(token: form.id, baseline: original, pid: shown.pid,
                                                  started: ProcessInfo.processInfo.systemUptime, stage: stage)
                return true
            }
        }
        func press(in live: ClaudeDesktopFormControls, stage: WindowCache.Receipt.Stage,
                   resolve: (ClaudeDesktopFormControls) -> AXUIElement?) -> Bool {
            write(in: live, stage: stage, resolve: resolve) { button in
                var actions: CFArray?
                guard AXUIElementCopyActionNames(button, &actions) == .success,
                      (actions as? [String])?.contains(kAXPressAction as String) == true else { return .actionUnsupported }
                return AXUIElementPerformAction(button, kAXPressAction as CFString)
            }
        }
        func failure() -> ClaudeDesktopAnswerResult {
            Self.log.notice("Answer stopped: \(refusal, privacy: .public); AX=\(lastAXResult), footer=\(current.footer.submit != nil), arrow=\(current.footer.nextArrow != nil), skip=\(current.footer.skip != nil)")
            guard attempted else { return unavailable(refusal) }
            return cache.receipts[sessionID]?.stage == .final ? .unconfirmed : .retryable
        }

        func confirmAdvance() -> ClaudeDesktopAnswerResult {
            let deadline = ProcessInfo.processInfo.systemUptime + (form.page?.hasNextPage == true ? 2 : 8)
            var interval = 0.07
            repeat {
                if case .advanced = readPage() { return .accepted }
                if !lifecycleLock.withLock({ active }) || !visitIsCurrent() { return failure() }
                pause(&interval, until: deadline)
            } while ProcessInfo.processInfo.systemUptime < deadline
            return form.page?.hasNextPage == true ? .awaitingNextPage : .unconfirmed
        }

        let navigation: WindowCache.Receipt.Stage = form.page?.hasNextPage == true ? .advance : .final
        if response == .skip {
            guard press(in: current, stage: navigation, resolve: { $0.footer.skip }) else { return failure() }
            return confirmAdvance()
        }

        // Only the explicitly labelled field inside this question is writable.
        // AXValue edits do not use the clipboard, focus or keyboard events.
        let desiredText = customText ?? ""
        let singleCustom = customText != nil && !form.multiSelect
        func reconcileText() -> ClaudeDesktopAnswerResult? {
            let changed = current.footer.text.map { $0 != desiredText } ?? false
            if changed {
                guard write(in: current, stage: .draft, resolve: { $0.footer.customField }, action: { field in
                    AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, desiredText as CFString)
                }) else { return failure() }
            }
            guard changed || (singleCustom && current.choices.contains(where: \.selected)) else { return nil }
            // The text and previous radio selection may update in separate
            // renders. Never advance with both an old option and an Other answer.
            let deadline = ProcessInfo.processInfo.systemUptime + 8
            var interval = 0.07
            refusal = "text field has not acknowledged its value"
            repeat {
                switch readPage() {
                case .same(let live, _):
                    current = live
                    if live.footer.text == desiredText {
                        if !singleCustom || !live.choices.contains(where: \.selected) { return nil }
                        refusal = "text changed but previous selection is still active"
                    } else {
                        refusal = "text field has not acknowledged its value"
                    }
                case .advanced:
                    return .accepted
                case .unavailable(let reason): refusal = reason
                case .finished: break
                }
                if !lifecycleLock.withLock({ active }) || !visitIsCurrent() { return failure() }
                pause(&interval, until: deadline)
            } while ProcessInfo.processInfo.systemUptime < deadline
            return failure()
        }
        // In a single-choice question the preset itself replaces Other. A
        // preliminary empty-text write can discard Claude's active footer
        // just before the preset auto-advances.
        let presetFirst = customText == nil && !form.multiSelect && !observed.customText.isEmpty
            && requested != Set(observed.selected)
        if !presetFirst, let result = reconcileText() { return result }

        // Press each differing toggle at most once. A slow or lost AX reply
        // cannot cause a second press (which would reverse a checkbox).
        var touched: Set<String> = []
        while Set(current.choices.filter(\.selected).map(\.label)) != requested {
            guard let target = current.choices.first(where: {
                let wanted = requested.contains($0.label)
                return $0.selected != wanted && (current.multiSelect || wanted)
            }), touched.insert(target.label).inserted,
                  press(in: current, stage: form.multiSelect || form.page?.hasNextPage == true ? .draft : .final, resolve: { live in
                live.choices.first(where: { $0.label == target.label })?.element
            }) else { return failure() }

            var acknowledged = false
            // Hidden Electron renderers can throttle even the initial checked
            // state. Wait for that first render before deciding about Next.
            let deadline = ProcessInfo.processInfo.systemUptime + 8
            var interval = 0.07
            var stateReadable = false
            repeat {
                switch readPage() {
                case .advanced: return form.multiSelect || customText != nil ? failure() : .accepted
                case .same(let next, _):
                    stateReadable = true
                    if next.choices.first(where: { $0.label == target.label })?.selected == requested.contains(target.label) {
                        current = next
                        if next.footer.submit != nil { cache.receipts[sessionID]?.stage = .draft }
                        acknowledged = true
                    }
                case .unavailable, .finished: stateReadable = false
                }
                if acknowledged { break }
                if !lifecycleLock.withLock({ active }) || !visitIsCurrent() { return failure() }
                pause(&interval, until: deadline)
            } while ProcessInfo.processInfo.systemUptime < deadline
            // A successful native single-choice press can unmount this page
            // immediately while the next page is still being rendered.
            if !acknowledged && !stateReadable && !form.multiSelect && form.page?.hasNextPage == true {
                return .awaitingNextPage
            }
            guard acknowledged else { return failure() }
        }
        if presetFirst {
            guard (current.footer.text ?? "").isEmpty || current.footer.text == observed.customText else { return failure() }
            if let result = reconcileText() { return result }
        }

        // Read back the whole selection before advancing. On a numbered
        // intermediate page only, Claude may expose Next in the header.
        let footerDeadline = ProcessInfo.processInfo.systemUptime + 8
        refusal = "no enabled advance control"
        var interval = 0.07
        // Typing Other turns Skip into the explicit footer Next. The header
        // arrow merely browses pages and may leave an uncommitted draft behind.
        func advanceButton(_ live: ClaudeDesktopFormControls) -> AXUIElement? {
            live.footer.submit ?? (customText == nil ? live.footer.nextArrow : nil)
        }
        repeat {
            switch readPage() {
            case .advanced: return attempted ? .accepted : unavailable("page already advanced")
            case .same(let live, _):
                current = live
                guard Set(live.choices.filter(\.selected).map(\.label)) == requested,
                      (live.footer.text ?? "") == (customText ?? "") else {
                    refusal = "native selection or text changed before advancing"
                    return failure()
                }
                if advanceButton(live) != nil {
                    guard press(in: live, stage: navigation, resolve: advanceButton) else { return failure() }
                    return confirmAdvance()
                }
            case .unavailable, .finished: break
            }
            if !lifecycleLock.withLock({ active }) || !visitIsCurrent() { return failure() }
            pause(&interval, until: footerDeadline)
        } while ProcessInfo.processInfo.systemUptime < footerDeadline
        // A single-choice widget can schedule its own advance immediately
        // on selection and disable Next until the next page is ready.
        if attempted && customText == nil && !form.multiSelect && form.page?.hasNextPage == true { return .awaitingNextPage }
        return failure()
    }

    /// Only the explicit "show briefly" action uses this path. Chromium can
    /// accept a field edit while its occluded AX tree still shows the old draft.
    func withVisibleQuestion(sessionID: String, form: ClaudeDesktopChoiceForm?, response: ClaudeDesktopFormResponse?,
                             completion: @escaping (ClaudeDesktopAnswerResult) -> Void) {
        let origin = NSWorkspace.shared.frontmostApplication
        queue.async { [self] in
            guard lifecycleLock.withLock({ active }), let origin, !origin.isTerminated,
                  origin.processIdentifier == NSWorkspace.shared.frontmostApplication?.processIdentifier,
                  let shown = cache.displayed[sessionID], let target = NSRunningApplication(processIdentifier: shown.pid),
                  target.bundleIdentifier == targetBundleID, currentContent(shown) != nil,
                  (form == nil) == (response == nil),
                  form == nil || (shown.session.choiceForm?.id == form?.id && shown.form != nil) else {
                DispatchQueue.main.async { completion(.unavailable) }
                return
            }
            let result = visitWindow(shown, of: target, returningTo: origin, form: form, response: response)
            DispatchQueue.main.async { completion(result) }
            if result == .awaitingNextPage, let form, let receipt = cache.receipts[sessionID], receipt.token == form.id {
                checkStalledPage(sessionID: sessionID, receipt: receipt, completion: completion)
            }
        }
    }

    private static func focusedWindow(_ app: NSRunningApplication) -> AXUIElement? {
        guard !app.isTerminated else { return nil }
        // Accessibility calls targeting our own process invoke AppKit directly.
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier && !Thread.isMainThread {
            return DispatchQueue.main.sync { focusedWindow(app) }
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard let window = attribute(root, kAXFocusedWindowAttribute as String),
              CFGetTypeID(window) == AXUIElementGetTypeID() else { return nil }
        return (window as! AXUIElement)
    }

    private final class VisitFocus {
        private let lock = NSLock()
        private var reachedTarget: Bool
        private var left = false
        let origin: pid_t
        let target: pid_t

        init(origin: pid_t, target: pid_t) {
            self.origin = origin
            self.target = target
            reachedTarget = origin == target
        }

        func activated(_ pid: pid_t) {
            lock.withLock {
                if pid == target { reachedTarget = true }
                else if reachedTarget || pid != origin { left = true }
            }
        }

        var interrupted: Bool { lock.withLock { left } }
    }

    private func visitWindow(_ shown: Displayed, of target: NSRunningApplication, returningTo origin: NSRunningApplication,
                             form: ClaudeDesktopChoiceForm?, response: ClaudeDesktopFormResponse?) -> ClaudeDesktopAnswerResult {
        let previousWindow = Self.focusedWindow(origin)
        let targetWindow = shown.window
        let alreadyHere = origin == target && previousWindow.map { CFEqual($0, targetWindow) } == true
        let minimized = Self.attribute(targetWindow, kAXMinimizedAttribute as String) as? Bool == true
        let hidden = target.isHidden
        let priorTargetWindow = Self.focusedWindow(target)
        let tracking = VisitFocus(origin: origin.processIdentifier, target: target.processIdentifier)
        let workspace = NSWorkspace.shared.notificationCenter
        let observer = workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: nil) { note in
            if let next = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                tracking.activated(next.processIdentifier)
            }
        }
        defer { workspace.removeObserver(observer) }
        var acquiredWindow = alreadyHere
        var unminimized = false
        var unhidden = false
        let deadline = ProcessInfo.processInfo.systemUptime + 4
        func targetFrontmost() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier }
        func ownsWindow() -> Bool {
            targetFrontmost() && Self.focusedWindow(target).map { CFEqual($0, targetWindow) } == true
        }
        func mayWrite() -> Bool { !tracking.interrupted && ProcessInfo.processInfo.systemUptime < deadline && ownsWindow() }

        // Capture the exact previous window before changing ordering. Restore
        // only while this visit owns focus. A user switch always wins.
        defer {
            let focused = Self.focusedWindow(target)
            let stillAtEntryWindow = !acquiredWindow && (focused == nil || (priorTargetWindow.flatMap { before in
                focused.map { CFEqual(before, $0) }
            } == true))
            if !alreadyHere && !tracking.interrupted && lifecycleLock.withLock({ active }) && !origin.isTerminated,
               NSWorkspace.shared.frontmostApplication == origin || (targetFrontmost() && (ownsWindow() || stillAtEntryWindow)) {
                DispatchQueue.main.sync {
                    guard !tracking.interrupted, targetFrontmost() || NSWorkspace.shared.frontmostApplication == origin else { return }
                    if targetFrontmost(), origin != target {
                        let root = AXUIElementCreateApplication(origin.processIdentifier)
                        if AXUIElementSetAttributeValue(root, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .success {
                            _ = origin.activate()
                        }
                    }
                    if let previousWindow, Self.attribute(previousWindow, "AXRole") as? String == "AXWindow" {
                        AXUIElementPerformAction(previousWindow, kAXRaiseAction as CFString)
                    }
                }
                let restoreDeadline = ProcessInfo.processInfo.systemUptime + 0.6
                while origin != target, targetFrontmost(), ProcessInfo.processInfo.systemUptime < restoreDeadline {
                    Thread.sleep(forTimeInterval: 0.025)
                }
                if NSWorkspace.shared.frontmostApplication == origin {
                    if unminimized { AXUIElementSetAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, kCFBooleanTrue) }
                    if unhidden && origin != target { DispatchQueue.main.sync { _ = target.hide() } }
                }
            }
        }

        if !alreadyHere {
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == origin.processIdentifier,
                  currentContent(shown) != nil, lifecycleLock.withLock({ active }) else { return .unavailable }
            if minimized {
                guard AXUIElementSetAttributeValue(targetWindow, kAXMinimizedAttribute as CFString, kCFBooleanFalse) == .success else { return .unavailable }
                unminimized = true
            }
            let didActivate = DispatchQueue.main.sync {
                guard lifecycleLock.withLock({ active }),
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == origin.processIdentifier || targetFrontmost() else { return false }
                guard !tracking.interrupted else { return false }
                if hidden { unhidden = target.unhide() }
                return target.activate()
            }
            guard didActivate || targetFrontmost() else { return .unavailable }
            let activationDeadline = ProcessInfo.processInfo.systemUptime + 0.9
            while !targetFrontmost(), ProcessInfo.processInfo.systemUptime < activationDeadline {
                guard lifecycleLock.withLock({ active }),
                      NSWorkspace.shared.frontmostApplication?.processIdentifier == origin.processIdentifier else { return .unavailable }
                Thread.sleep(forTimeInterval: 0.03)
            }
            guard !tracking.interrupted, targetFrontmost(), currentContent(shown) != nil,
                  lifecycleLock.withLock({ active }) else { return .unavailable }
            if !ownsWindow() {
                guard AXUIElementPerformAction(targetWindow, kAXRaiseAction as CFString) == .success else { return .unavailable }
            }
        }
        let focusDeadline = ProcessInfo.processInfo.systemUptime + 0.6
        while !ownsWindow(), targetFrontmost(), ProcessInfo.processInfo.systemUptime < focusDeadline {
            Thread.sleep(forTimeInterval: 0.03)
        }
        guard mayWrite(), lifecycleLock.withLock({ active }) else { return .unavailable }
        acquiredWindow = true
        tracking.activated(target.processIdentifier)
        // Let the renderer publish the frame that was suspended under the
        // user's other window, then validate the current conversation again.
        Thread.sleep(forTimeInterval: 0.18)
        guard mayWrite(), currentContent(shown) != nil, lifecycleLock.withLock({ active }) else { return .unavailable }

        let result: ClaudeDesktopAnswerResult
        if let form, let response, let original = shown.form {
            if case .advanced = pageState(shown, original: original) {
                result = .accepted
            } else {
                result = sendAnswer(in: shown.session.id, form: form, response: response, visitIsCurrent: mayWrite)
            }
        } else {
            // A header can be published before the renderer exposes any
            // choices. Require a fresh body from the verified window before
            // reporting that the question was retrieved.
            repeat {
                guard mayWrite(), lifecycleLock.withLock({ active }), let content = currentContent(shown) else { return .unavailable }
                var snapshot = shown.session
                snapshot.question = nil
                snapshot.questionPage = nil
                snapshot.choiceForm = nil
                var controls: ClaudeDesktopFormControls?
                _ = Self.inspect(content, session: &snapshot, form: &controls, stopAtForm: true)
                if controls != nil, documentIsCurrent(shown, content: content) {
                    publish()
                    if cache.displayed[shown.session.id]?.session.choiceForm != nil { return .accepted }
                }
                Thread.sleep(forTimeInterval: 0.1)
            } while ProcessInfo.processInfo.systemUptime < deadline
            return .retryable
        }
        if lifecycleLock.withLock({ active }), ownsWindow() {
            publish()
            // The next heading may arrive one frame before its answer controls.
            // Give the renderer time to publish both during this same visit.
            if result == .accepted, let page = form?.page, page.hasNextPage {
                while let next = cache.displayed[shown.session.id]?.session,
                      next.questionPage?.number == page.number + 1, next.choiceForm == nil,
                      mayWrite(), lifecycleLock.withLock({ active }) {
                    Thread.sleep(forTimeInterval: 0.1)
                    publish()
                }
            }
        }
        return result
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
