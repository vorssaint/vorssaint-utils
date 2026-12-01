// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation

/// A Claude Code session waiting for its person: it asked a question or needs
/// a permission. Claude Code's session logs cannot tell this apart from work
/// going on, so a hook Claude Code runs on those moments drops one small file
/// per waiting call in `AgentInputSupport.folder` and removes it when the call
/// finishes, the person answers or the turn ends. A session waits while any of
/// its files is there.
struct AgentInputRequest: Equatable, Identifiable {
    enum Reason: String, Equatable {
        case question, permission
    }

    /// Claude's session id, which is also its log's file name.
    let session: String
    let reason: Reason
    let tool: String?
    /// The folder the session works in, for its name.
    let cwd: String
    let since: Date
    /// The app the session runs in, brought forward from the notice.
    let app: String?

    var id: String { session }
    var project: String { (cwd as NSString).lastPathComponent }
}

enum AgentInputSupport {
    /// Next to Claude Code's own files, where its hook can write without
    /// knowing which Vorssaint build reads it.
    /// In the Claude profile AI agents follows, so each profile's hook and
    /// waits stay its own.
    static func folder(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                       profile: ClaudeAccountProfile = .selected()) -> URL {
        ClaudeHookSetup.vorssaintFolder(home: home, profile: profile)
            .appending(path: "needs-input", directoryHint: .isDirectory)
    }

    /// A request left behind, as by a session that was killed mid-question,
    /// stops counting after this long.
    static let staleAfter: TimeInterval = 6 * 3600
    static let claudeAppBundleID = "com.anthropic.claudefordesktop"

    /// One file as the hook writes it: JSON with `session_id`, `reason`,
    /// `tool`, `cwd`, `app` and `since` (seconds since 1970). The file is
    /// named `<session>.<call>.json`, and the session in the name wins when
    /// the two disagree.
    static func parse(_ data: Data, fileName: String) -> AgentInputRequest? {
        guard let session = session(ofFile: fileName),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let reason = (json["reason"] as? String).flatMap(AgentInputRequest.Reason.init(rawValue:)),
              let seconds = (json["since"] as? NSNumber)?.doubleValue, seconds.isFinite, seconds > 0 else { return nil }
        let tool = (json["tool"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let app = (json["app"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        return AgentInputRequest(session: session, reason: reason, tool: tool,
                                 cwd: json["cwd"] as? String ?? "",
                                 since: Date(timeIntervalSince1970: seconds), app: app)
    }

    /// Claude's ids are UUIDs; anything else in the folder is not a request
    /// and never becomes a path.
    static func isSessionID(_ text: String) -> Bool {
        UUID(uuidString: text) != nil
    }

    /// The session a wait file belongs to, when its name is one the hook
    /// writes: a session id, then the call (a 32-digit hash, with `-2` to
    /// `-99` for another copy of an identical permission request, or `notice`
    /// for a permission notification that names no call), then `.json`.
    static func session(ofFile name: String) -> String? {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2] == "json", isSessionID(String(parts[0])) else { return nil }
        let call = parts[1].split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let hash = call[0]
        let isHash = hash.count == 32 && hash.allSatisfy { $0.isHexDigit }
        let copy = call.count == 2 ? Int(call[1]).flatMap { (2...99).contains($0) && String($0) == call[1] ? $0 : nil } : 1
        guard (isHash && copy != nil) || parts[1] == "notice" else { return nil }
        return String(parts[0])
    }

    static func isStale(_ request: AgentInputRequest, now: Date) -> Bool {
        now.timeIntervalSince(request.since) > staleAfter
    }

    /// The session a live turn belongs to: its log's file name.
    static func sessionID(forLog path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    /// The waiting sessions, oldest first, and the files of stale waits to
    /// remove. A session with several calls waiting shows its oldest, so a
    /// later call neither replaces it nor announces it again.
    static func read(folder: URL, now: Date,
                     fileManager: FileManager = .default) -> (requests: [AgentInputRequest], stale: [URL]) {
        guard let names = try? fileManager.contentsOfDirectory(atPath: folder.path) else { return ([], []) }
        var oldest: [String: AgentInputRequest] = [:]
        var stale: [URL] = []
        for name in names.sorted() where session(ofFile: name) != nil {
            let url = folder.appending(path: name)
            guard let data = boundedContents(of: url), let request = parse(data, fileName: name) else { continue }
            if isStale(request, now: now) {
                stale.append(url)
            } else if let known = oldest[request.session], known.since <= request.since {
                continue
            } else {
                oldest[request.session] = request
            }
        }
        return (oldest.values.sorted { ($0.since, $0.session) < ($1.since, $1.session) }, stale)
    }

    /// The hook writes a few hundred bytes; anything bigger is not its file.
    static let maxFileSize = 8192

    /// A regular file's contents when it is small enough, checked on the
    /// file actually opened and bounded while reading, so a leftover never
    /// loads whole. Links are not followed, and a pipe or device swapped in
    /// is never read, so nothing can block the reads.
    static func boundedContents(of url: URL) -> Data? {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG,
              info.st_size <= maxFileSize,
              let data = try? handle.read(upToCount: maxFileSize + 1), data.count <= maxFileSize else { return nil }
        return data
    }

    /// Removes a stale wait, checked again just before, so a fresh wait that
    /// took the same name since the folder was read stays.
    static func removeIfStale(_ url: URL, now: Date) {
        guard let data = boundedContents(of: url),
              let request = parse(data, fileName: url.lastPathComponent),
              isStale(request, now: now) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// Requests that were not there before, for the notice.
    static func arrivals(_ requests: [AgentInputRequest], after previous: [AgentInputRequest]) -> [AgentInputRequest] {
        let known = Dictionary(previous.map { ($0.session, $0.since) }, uniquingKeysWith: { $1 })
        return requests.filter { known[$0.session] != $0.since }
    }
}

/// Watches the hook's folder while the AI section shows live activity and
/// publishes the sessions waiting for an answer.
final class AgentInputMonitor: ObservableObject {
    static let shared = AgentInputMonitor()

    @Published private(set) var requests: [AgentInputRequest] = []
    /// A session that has just started waiting.
    let arrived = PassthroughSubject<AgentInputRequest, Never>()

    private(set) var folder: URL
    /// The folder to watch now: the selected Claude profile's.
    private let currentFolder: () -> URL
    /// Brings the profile's hook script up to date, off the main thread.
    private let refreshHook: () -> Void
    private var profileObserver: NSObjectProtocol?
    private var source: DispatchSourceFileSystemObject?
    private var sweep: Timer?
    private var pendingReload: DispatchWorkItem?
    /// Folder reads happen here, never on the main thread.
    private let queue = DispatchQueue(label: "com.vorssaint.agent-input", qos: .utility)
    /// Bumped whenever watching stops or moves, so a read that finishes
    /// late never publishes the old folder's waits.
    private var generation = 0

    init(folder: @escaping () -> URL = { AgentInputSupport.folder() },
         refreshHook: @escaping () -> Void = { ClaudeHookSetup.refreshScript() }) {
        currentFolder = folder
        self.refreshHook = refreshHook
        self.folder = folder()
    }

    var isRunning: Bool { source != nil }

    /// Starts watching; harmless when already watching.
    func start() {
        guard source == nil else { return }
        folder = currentFolder()
        // Switching Claude profiles moves the hook's folder with it.
        if profileObserver == nil {
            profileObserver = NotificationCenter.default.addObserver(
                forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self else { return }
                self.use(folder: self.currentFolder())
            }
        }
        watch()
    }

    private func watch() {
        // A hook set up by an older Vorssaint writes what this one reads.
        queue.async { [refreshHook] in refreshHook() }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Only a folder is watched; anything else in its place never blocks.
        let descriptor = open(folder.path, O_EVTONLY | O_NONBLOCK | O_DIRECTORY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write, .delete, .rename],
                                                               queue: .main)
        source.setEventHandler { [weak self] in self?.scheduleReload() }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        self.source = source
        // Stale requests age out with no file event to say so.
        let sweep = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.reload(announce: false) }
        sweep.tolerance = 10
        RunLoop.main.add(sweep, forMode: .common)
        self.sweep = sweep
        // What was already waiting at launch is the current state, not news.
        reload(announce: false)
    }

    func stop() {
        stopWatching()
        if let profileObserver { NotificationCenter.default.removeObserver(profileObserver) }
        profileObserver = nil
    }

    private func stopWatching() {
        generation += 1
        source?.cancel()
        source = nil
        sweep?.invalidate()
        sweep = nil
        pendingReload?.cancel()
        if !requests.isEmpty { requests = [] }
    }

    /// Watches another folder, as after switching Claude profiles: the old
    /// folder's waits go at once, and watching resumes only if it was on.
    func use(folder: URL) {
        guard folder.standardizedFileURL != self.folder.standardizedFileURL else { return }
        let wasRunning = isRunning
        stopWatching()
        self.folder = folder
        if wasRunning { watch() }
    }

    /// The hook writes a file in a few steps; one read after they settle.
    private func scheduleReload() {
        pendingReload?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.reload(announce: true) }
        pendingReload = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    private func reload(announce: Bool) {
        let folder = folder
        let generation = generation
        queue.async { [weak self] in
            let (current, stale) = AgentInputSupport.read(folder: folder, now: Date())
            for url in stale { AgentInputSupport.removeIfStale(url, now: Date()) }
            DispatchQueue.main.async {
                guard let self, self.generation == generation, self.isRunning else { return }
                let arrivals = announce ? AgentInputSupport.arrivals(current, after: self.requests) : []
                if current != self.requests { self.requests = current }
                for request in arrivals { self.arrived.send(request) }
            }
        }
    }

    /// Brings forward the app the session runs in, the Claude app when the
    /// hook could not tell.
    static func bringForward(_ request: AgentInputRequest?) {
        let bundleID = request?.app ?? AgentInputSupport.claudeAppBundleID
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
