// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine

/// Keeps only notifications received during this unlocked, opted-in session.
/// Native banners are preserved. Only when the person turns on "also read the
/// notification database" are mail and chat notices read from it; no message
/// store is ever read.
final class NotchNotificationService: ObservableObject {
    static let shared = NotchNotificationService()
    @Published private var inbox = NotchNotificationInbox()
    var items: [NotchSystemNotification] { inbox.items }
    @Published private(set) var monitoring = false
    @Published private(set) var openingID: UUID?
    let received = PassthroughSubject<NotchSystemNotification, Never>()
    private let queue = DispatchQueue(label: "com.vorssaint.notch-notifications", qos: .utility)
    private var appIcons: [String: NSImage] = [:]
    private var sourceApplications: [UUID: String] = [:]
    @Published private(set) var unavailableID: UUID?
    private var observer: AXObserver?
    private var application: AXUIElement?
    private var pid: pid_t?
    private var workspaceObservers: [NSObjectProtocol] = []
    private var reader: NotchNotificationReader?
    private var cancellation = DispatchWorkItem {}
    private var pendingScan: DispatchWorkItem?
    private var pendingNativeRestore: DispatchWorkItem?
    private var generation = UUID()
    private var databaseTimer: DispatchSourceTimer?
    /// Last database record seen. Touched on `queue` only.
    private var lastRecordID: Int64?
    private var reading = false
    private var rescan = false
    private var running = false
    /// Banners the island shows, whose originals stay out of sight.
    private var shownIDs = Set<UUID>()
    private var closingIDs = Set<UUID>()
    private var placing = false
    private var hidesNative = false
    private var heldCheck: NotchNotificationInbox.ArrivalCheck?
    private var heldWork: DispatchWorkItem?
    private let notifications = [kAXWindowCreatedNotification, kAXLayoutChangedNotification,
                                 kAXUIElementDestroyedNotification, kAXFocusedWindowChangedNotification]

    private init() {}

    func syncWithPreferences() {
        syncDatabase()
        guard NotchNotificationSupport.isEnabled(), Permissions.shared.accessibility else { stopMonitoring(); return }
        running = true
        placeNative()
        if workspaceObservers.isEmpty {
            for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
                workspaceObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) {
                    [weak self] _ in self?.attach()
                })
            }
        }
        attach()
    }

    /// Follows the system's notification database while the option is on and
    /// Full Disk Access is allowed. Starts at the newest record, so nothing
    /// that arrived earlier appears.
    private func syncDatabase() {
        guard NotchNotificationSupport.readsDatabase(), Permissions.shared.fullDiskAccess else {
            stopDatabase()
            return
        }
        guard databaseTimer == nil else { return }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(500))
        timer.setEventHandler { [weak self] in self?.pollDatabase() }
        databaseTimer = timer
        timer.resume()
    }

    private func stopDatabase() {
        databaseTimer?.cancel()
        databaseTimer = nil
        queue.async { [weak self] in self?.lastRecordID = nil }
    }

    private func pollDatabase() {
        guard let last = lastRecordID else {
            lastRecordID = NotchNotificationDatabase.latestID()
            return
        }
        guard let result = NotchNotificationDatabase.read(after: last) else { return }
        lastRecordID = result.lastID
        guard !result.records.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in self?.receive(result.records) }
    }

    private func receive(_ records: [NotchNotificationDatabase.Record]) {
        guard databaseTimer != nil else { return }
        for record in records {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: record.bundleIdentifier) else { continue }
            let name = FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
            let content = NotchNotificationContent(app: name, title: record.title, subtitle: record.subtitle,
                                                   body: record.body)
            let item = NotchSystemNotification(id: UUID(), content: content, received: record.date, canOpen: false)
            guard inbox.receiveFromDatabase(item) else { continue }
            sourceApplications[item.id] = record.bundleIdentifier
            if appIcons[name] == nil { appIcons[name] = NSWorkspace.shared.icon(forFile: url.path) }
            received.send(item)
        }
        trimIcons()
    }

    private func attach() {
        guard running else { return }
        guard NotchNotificationSupport.isEnabled(), Permissions.shared.accessibility else { stopMonitoring(); return }
        let nextPID = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
            .first?.processIdentifier
        guard nextPID != pid || observer == nil else { return }
        detach()
        guard let nextPID else { return }
        var created: AXObserver?
        let callback: AXObserverCallback = { _, element, name, context in
            guard let context else { return }
            let service = Unmanaged<NotchNotificationService>.fromOpaque(context).takeUnretainedValue()
            // A new window usually brings a banner, laid out a few hundredths
            // of a second later. Reading it then lets a hidden original leave
            // before it slides in. The regular pass still follows.
            if name as String == kAXWindowCreatedNotification {
                service.inbox.windowCreated(at: ProcessInfo.processInfo.systemUptime)
                service.scheduleArrivalCheck()
                service.prehide(element)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak service] in service?.scan() }
            }
            service.scheduleScan()
        }
        guard AXObserverCreate(nextPID, callback, &created) == .success, let created else { return }
        let app = AXUIElementCreateApplication(nextPID)
        AXUIElementSetMessagingTimeout(app, 0.1)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var attached = false
        for name in notifications {
            if AXObserverAddNotification(created, app, name as CFString, context) == .success { attached = true }
        }
        guard attached else { return }
        pid = nextPID; application = app; observer = created
        cancellation = DispatchWorkItem {}
        reader = NotchNotificationReader(pid: nextPID, cancellation: cancellation)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
        monitoring = true
        scan()
    }

    /// Moves a window the center just made out of sight before its banner
    /// draws. The pass that follows reads it there and decides whether it
    /// stays away or comes back.
    private func prehide(_ window: AXUIElement) {
        guard monitoring, NotchNotificationSupport.dismissesNative(), NotchNotificationSupport.movesNativeWindow,
              let reader else { return }
        hidesNative = true
        let requested = generation
        queue.async { [weak self] in
            reader.prehide(window)
            let hidden = reader.hidesWindows
            let retryDelay = reader.prehideRetryDelay
            DispatchQueue.main.async {
                guard let self, self.generation == requested else { return }
                self.hidesNative = self.hidesNative || hidden
                self.scheduleNativeRestore(after: retryDelay)
            }
        }
    }

    /// The reader supplies the remaining grace after moving the window. A
    /// failed restoration schedules another pass even if AX stays silent.
    private func scheduleNativeRestore(after delay: TimeInterval?) {
        pendingNativeRestore?.cancel(); pendingNativeRestore = nil
        guard let delay, monitoring else { return }
        let requested = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == requested else { return }
            self.pendingNativeRestore = nil
            self.scheduleScan()
        }
        pendingNativeRestore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func scheduleScan() {
        guard monitoring else { return }
        if reading { rescan = true; return }
        guard pendingScan == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingScan = nil
            // An early read may still be running. This pass must follow it.
            if self.reading { self.rescan = true } else { self.scan() }
        }
        pendingScan = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    private func scan() {
        guard monitoring, !reading, let reader else { return }
        reading = true
        let requested = generation
        queue.async { [weak self] in
            NotchNotificationSources.refreshIfStale()
            let snapshot = reader.read()
            DispatchQueue.main.async {
                guard let self, self.generation == requested else { return }
                self.reading = false
                if let snapshot { self.accept(snapshot.items) }
                self.placeNative()
                if self.rescan { self.rescan = false; self.scheduleScan() }
            }
        }
    }

    func icon(for app: String) -> NSImage? { appIcons[app] }

    private func accept(_ live: [NotchSystemNotification]) {
        let sources = Dictionary(uniqueKeysWithValues: Set(live.map { $0.content.app }).map {
            ($0, NotchNotificationSources.source(for: [$0])?.bundleIdentifier)
        })
        for (name, identifier) in sources {
            guard let identifier else { appIcons[name] = nil; continue }
            if appIcons[name] == nil {
                appIcons[name] = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).first?.icon
                    ?? InstalledApps.url(for: identifier).map { NSWorkspace.shared.icon(forFile: $0.path) }
            }
        }
        for item in live {
            if let identifier = sources[item.content.app] ?? nil { sourceApplications[item.id] = identifier }
        }
        let liveIDs = Set(live.map(\.id))
        shownIDs.formIntersection(liveIDs)
        closingIDs.formIntersection(liveIDs)
        let arrivals = inbox.update(live)
        trimIcons()
        for item in arrivals { received.send(item) }
        scheduleArrivalCheck()
    }

    /// A new window replaces both the deadline and the identity of a pending
    /// decision, including a focus query already running on the reader queue.
    private func scheduleArrivalCheck(retryAfter: TimeInterval = 0) {
        guard let check = inbox.arrivalCheck, heldCheck != check else { return }
        heldWork?.cancel()
        heldCheck = check
        let requested = generation
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.generation == requested, self.heldCheck == check,
                  let reader = self.reader else { return }
            self.queue.async { [weak self] in
                let checkedAt = ProcessInfo.processInfo.systemUptime
                let focused = reader.centerWasFocused(since: check.openedAt)
                DispatchQueue.main.async {
                    guard let self, self.generation == requested, self.heldCheck == check else { return }
                    self.heldWork = nil; self.heldCheck = nil
                    if let arrivals = self.inbox.settleArrivals(check, centerFocused: focused, checkedAt: checkedAt) {
                        self.trimIcons()
                        for item in arrivals { self.received.send(item) }
                        self.placeNative()
                    }
                    // Unknown focus keeps the batch pending, without a busy loop.
                    self.scheduleArrivalCheck(retryAfter: 0.12)
                }
            }
        }
        heldWork = work
        let delay = max(retryAfter, check.delay(at: ProcessInfo.processInfo.systemUptime))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func trimIcons() {
        let retained = items + inbox.pendingItems
        let sources = Set(retained.map { $0.content.app })
        appIcons = appIcons.filter { sources.contains($0.key) }
        let ids = Set(retained.map(\.id))
        sourceApplications = sourceApplications.filter { ids.contains($0.key) }
    }

    func dismiss(_ id: UUID) {
        inbox.dismiss(id)
        trimIcons()
    }

    /// Empties the island's inbox only; Notification Center keeps its own.
    /// An opening in flight still needs its message, so it waits for it.
    func clearAll() {
        guard openingID == nil else { return }
        inbox.clear()
        unavailableID = nil
        trimIcons()
    }

    /// The island shows this banner, so its original can leave the screen.
    func hideNative(_ id: UUID) {
        guard monitoring, NotchNotificationSupport.dismissesNative(),
              items.contains(where: { $0.id == id }) else { return }
        guard NotchNotificationSupport.movesNativeWindow else {
            if closingIDs.insert(id).inserted { closeNative(id) }
            return
        }
        shownIDs.insert(id)
        placeNative()
    }

    /// Runs once the current pass is over, when the island has already taken
    /// or passed over every banner that just arrived.
    private func placeNative() {
        guard monitoring, !placing, hidesNative || !shownIDs.isEmpty else { return }
        placing = true
        let requested = generation
        DispatchQueue.main.async { [weak self] in
            guard let self, self.generation == requested else { return }
            self.placing = false
            guard let reader = self.reader else { return }
            let replacesNative = NotchNotificationSupport.dismissesNative()
            let shown = replacesNative ? self.shownIDs : []
            let held = replacesNative ? Set(self.inbox.pendingItems.map(\.id)) : []
            // Counted as hidden while the move is on its way, so stopping waits for it.
            self.hidesNative = self.hidesNative || !shown.isEmpty
            self.queue.async { [weak self] in
                let failed = reader.hideNative(shown, holding: held)
                let hidden = reader.hidesWindows
                let retryDelay = reader.prehideRetryDelay
                DispatchQueue.main.async {
                    guard let self, self.generation == requested else { return }
                    self.hidesNative = hidden
                    self.scheduleNativeRestore(after: retryDelay)
                    // Closed instead, so later passes do not move its window again.
                    self.shownIDs.subtract(failed)
                    for id in failed where self.closingIDs.insert(id).inserted { self.closeNative(id) }
                }
            }
        }
    }

    /// Where a window cannot be moved, the original is closed instead after
    /// a short grace for its sound.
    private func closeNative(_ id: UUID) {
        guard monitoring, NotchNotificationSupport.dismissesNative(),
              items.contains(where: { $0.id == id }) else { return }
        let requested = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + NotchNotificationSupport.nativeCloseGrace) { [weak self] in
            guard let self, self.generation == requested, self.monitoring, let reader = self.reader,
                  NotchNotificationSupport.dismissesNative() else { return }
            self.queue.async { _ = reader.closeNative(id) }
        }
    }

    /// The message whose reply box is open on the island, if any.
    @Published private(set) var replyingID: UUID?

    /// Opens the message's own reply box, which keeps it from expiring while the reply is written.
    func beginReply(_ id: UUID, completion: @escaping (Bool) -> Void) {
        guard monitoring, items.contains(where: { $0.id == id && $0.canReply }), let reader else { completion(false); return }
        if let current = replyingID, current != id { cancelReply(current) }
        let requested = generation
        queue.async { [weak self] in
            let opened = reader.beginReply(id)
            DispatchQueue.main.async {
                guard let self, self.generation == requested else { completion(false); return }
                if opened { self.replyingID = id }
                completion(opened)
            }
        }
    }

    /// Sends the text through the app's own reply. True when it went.
    func sendReply(_ id: UUID, text: String, completion: @escaping (Bool) -> Void) {
        guard let reader, replyingID == id else { completion(false); return }
        queue.async { [weak self] in
            let sent = reader.sendReply(id, text: text)
            DispatchQueue.main.async {
                if sent { self?.replyingID = nil }
                completion(sent)
                self?.scheduleScan()
            }
        }
    }

    /// Opens the message's app in Notifications settings, where its alerts can be made Persistent:
    /// a persistent alert stays in reach, so it can be answered from the island later.
    func openAlertSettings(_ id: UUID) {
        let app = sourceApplications[id].map { "?id=\($0)" } ?? ""
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension\(app)") {
            NSWorkspace.shared.open(url)
        }
    }

    func cancelReply(_ id: UUID) {
        guard replyingID == id else { return }
        replyingID = nil
        guard let reader else { return }
        queue.async { reader.cancelReply(id) }
    }

    func canOpen(_ item: NotchSystemNotification) -> Bool {
        item.canOpen || sourceApplications[item.id] != nil
    }

    func open(_ id: UUID, completion: @escaping (NotchNotificationReader.ActionResult) -> Void) {
        if !monitoring || reader == nil, openingID == nil, items.contains(where: { $0.id == id }),
           let identifier = sourceApplications[id],
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { app, _ in
                DispatchQueue.main.async { completion(app == nil ? .unavailable : .openedApplication) }
            }
            return
        }
        guard openingID == nil, monitoring, NotchNotificationSupport.isEnabled(),
              items.contains(where: { $0.id == id }), let reader else { completion(.unavailable); return }
        openingID = id
        unavailableID = nil
        let requested = generation
        queue.async { [weak self] in
            let result = reader.open(id)
            DispatchQueue.main.async {
                guard let self, self.generation == requested else { completion(.unavailable); return }
                if result == .unavailable, let identifier = self.sourceApplications[id],
                   let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier),
                   Bundle(url: url)?.bundleIdentifier == identifier {
                    NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { [weak self] app, _ in
                        DispatchQueue.main.async {
                            guard let self, self.generation == requested else { completion(.unavailable); return }
                            self.openingID = nil
                            if app == nil { self.unavailableID = id }
                            completion(app == nil ? .unavailable : .openedApplication)
                        }
                    }
                } else {
                    self.openingID = nil
                    if result == .unavailable || result == .uncertain { self.unavailableID = id }
                    completion(result)
                }
                self.scheduleScan()
            }
        }
    }

    private func detach() {
        // Nothing may stay out of sight once mirroring stops, quitting included.
        // Cancelling first ends a read in flight at its next step, and the wait
        // still covers a move on its way, even one a later pass just queued.
        cancellation.cancel()
        heldWork?.cancel(); heldWork = nil; heldCheck = nil
        reader?.restoreNativeSynchronously(on: queue)
        generation = UUID()
        pendingScan?.cancel(); pendingScan = nil
        pendingNativeRestore?.cancel(); pendingNativeRestore = nil
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
            if let application {
                for name in notifications { AXObserverRemoveNotification(observer, application, name as CFString) }
            }
        }
        observer = nil; application = nil; pid = nil; reader = nil
        monitoring = false; reading = false; rescan = false; openingID = nil
        shownIDs.removeAll(); closingIDs.removeAll(); placing = false; hidesNative = false
        appIcons.removeAll()
        sourceApplications.removeAll()
        unavailableID = nil
        if databaseTimer == nil { inbox = NotchNotificationInbox() }
    }

    func stop() {
        stopDatabase()
        stopMonitoring()
    }

    /// Ends the banner reader. The database watcher has its own switches.
    private func stopMonitoring() {
        running = false
        detach()
        workspaceObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
        workspaceObservers.removeAll()
    }
}
