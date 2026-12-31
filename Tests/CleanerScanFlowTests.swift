// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

extension Publisher where Failure == Never {
    /// Delivers on the manual queue, as the scheduler does on the main one.
    func sinkOnQueue(_ body: @escaping (Output) -> Void) -> AnyCancellable {
        sink { value in CleanerScanFlowTests.Queue.async { body(value) } }
    }
}

/// Production scan and cleanup run on a manual queue with temporary
/// libraries and recorded cleanup actions.
enum CleanerScanFlowTests {
    typealias Item = CleanerEligibilityTests.Item
    enum CleanupAction: Equatable {
        case bootout(URL), trash(URL), finderConsent(String), finder([URL]), emptyTrash
    }
    struct FixtureTrash {
        static let `default` = FixtureTrash()
        func trashItem(at url: URL, resultingItemURL _: AutoreleasingUnsafeMutablePointer<NSURL?>?) throws {
            guard Scanner.perform(.trash(url)) else { throw CocoaError(.fileWriteNoPermission) }
        }
    }
    enum AppleScriptRunner {
        static func consentToAutomate(bundleID: String) -> Bool {
            Scanner.perform(.finderConsent(bundleID))
        }
    }
    final class CleanerScheduler {
        static let shared = CleanerScheduler()
        var isRunning = false
    }
    enum Queue {
        enum QoS { case userInitiated }
        static var pending: [() -> Void] = []
        static var main: Queue.Type { Self.self }
        static func global(qos: QoS) -> Queue.Type { Self.self }
        static func async(execute: @escaping () -> Void) { pending.append(execute) }
        static func drain() {
            while !pending.isEmpty { pending.removeFirst()() }
        }
    }
    class ScheduleState {
        var isEnabled = true
        var runObserver: (token: UUID, subscription: AnyCancellable)? {
            didSet { CleanerScheduler.shared.isRunning = runObserver != nil }
        }
        var finished: [(freed: Int64, failed: Int)] = []
        var retries = 0
        func schedule(at date: Date) { retries += 1 }
        func scheduleNext() {}
        func stop() { runObserver = nil }
        func finishRun(freed: Int64, failed: Int) {
            runObserver = nil
            Scanner.shared.reset()
            finished.append((freed, failed))
        }
    }
    class ScannerState {
        typealias DispatchQueue = Queue
        @Published var phase: Phase = .idle
        var items: [Item] = []
        var failedItems: [Item] = []
        var selectedCount: Int { items.filter(\.include).count }
        var scanningCategory: CleanerSupport.Category?
        var scanToken = UUID()
        var scanHost: UUID?
        var scanWasViewed = false
        let presentations = CleanupPresentations()
        var scanCancellation: CleanerSupport.ScanCancellation?
        static var scanned: [CleanerSupport.Category] = []
        static var onScan: ((CleanerSupport.Category) -> Void)?
        static var recommendsTrash = false
        static var fixtureApps: Set<String>?
        static var fixturePlugins: Set<String>?
        static var appReads = 0
        static var pluginReads = 0
        static var actions: [CleanupAction] = []
        static var onAction: ((CleanupAction) -> Bool)?
        @discardableResult
        static func perform(_ action: CleanupAction) -> Bool {
            actions.append(action)
            return onAction?(action) ?? true
        }
        static func mayRemove(_ item: Item, installedApps: () -> Set<String>, audioPluginIDs: Set<String>) -> Bool {
            CleanerEligibilityTests.canRemove(item, installed: installedApps(), audioPluginIDs: audioPluginIDs)
        }
        static func bootoutUserAgent(_ url: URL) { perform(.bootout(url)) }
        static func trashViaFinder(_ urls: [URL]) { perform(.finder(urls)) }
        static func emptyTrash() -> Bool { perform(.emptyTrash) }
        static func record(_ category: CleanerSupport.Category) -> [Item] {
            guard fixtureApps == nil else { return [] }
            scanned.append(category)
            onScan?(category)
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            return [Item(url: url, category: category, detail: "", recommended: recommendsTrash && category == .trash)]
        }
        static func installedBundleIDs() -> Set<String> {
            appReads += 1
            return fixtureApps ?? []
        }
        static func installedAudioPluginBundleIDs() -> Set<String> {
            pluginReads += 1
            if let fixturePlugins { return fixturePlugins }
            return fixtureApps == nil ? [] : CleanerEligibilityTests.installedAudioPluginBundleIDs()
        }
        static func scanLeftovers(installedApps: Set<String>, audioPluginIDs: Set<String>) -> [Item] {
            if fixtureApps != nil {
                return CleanerEligibilityTests.scanLeftovers(installedApps: installedApps, audioPluginIDs: audioPluginIDs)
            }
            return record(.leftovers)
        }
        static func scanOrphanedLaunchPlists(installed: Set<String>) -> [Item] {
            if fixtureApps != nil { return CleanerEligibilityTests.scanOrphanedLaunchPlists(installed: installed) }
            return record(.loginItems)
        }
        static func scanCaches(excluding: Set<String>, audioPluginIDs: Set<String>) -> [Item] {
            if fixtureApps != nil {
                return CleanerEligibilityTests.scanCaches(excluding: excluding, audioPluginIDs: audioPluginIDs)
            }
            return record(.caches)
        }
        static func scanLogs(excluding: Set<String>) -> [Item] {
            if fixtureApps != nil {
                return CleanerEligibilityTests.scanLogs(excluding: excluding)
            }
            return record(.logs)
        }
        static func scanDeveloperJunk() -> [Item] {
            if fixtureApps != nil { return CleanerEligibilityTests.scanDeveloperJunk() }
            return record(.developer)
        }
        static func scanTrash() -> [Item] { record(.trash) }
        static func scanDeviceBackups() -> [Item] { record(.deviceBackups) }
        static func screenshotSearch() -> (folders: [URL], days: Int)? { ([], 30) }
        static func scanScreenshots(in folders: [URL], days: Int) -> [Item] { record(.screenshots) }
    }

    static func scanFixture(installedApps: Set<String>, attended: Bool = false) -> [Item] {
        Scanner.fixtureApps = installedApps
        defer { Scanner.fixtureApps = nil }
        let cleaner = Scanner()
        cleaner.scan(attended: attended)
        Queue.drain()
        return cleaner.items
    }

    static func cleanFixture(_ item: Item, installedApps: Set<String>) -> (Phase, [CleanupAction]) {
        let result = cleanFixture([item], installedApps: installedApps)
        return (result.phase, result.actions)
    }

    private static func cleanFixture(_ items: [Item], installedApps: Set<String> = [], escalate: Bool = true,
                                     onAction: ((CleanupAction) -> Bool)? = nil)
        -> (phase: Phase, actions: [CleanupAction], appReads: Int, pluginReads: Int, failedItems: [Item]) {
        Scanner.fixtureApps = installedApps
        Scanner.appReads = 0
        Scanner.pluginReads = 0
        Scanner.onAction = onAction
        defer {
            Scanner.fixtureApps = nil
            Scanner.fixturePlugins = nil
            Scanner.actions = []
            Scanner.onAction = nil
        }
        let cleaner = Scanner()
        cleaner.items = items
        cleaner.cleanSelected(escalate: escalate)
        Queue.drain()
        return (cleaner.phase, Scanner.actions, Scanner.appReads, Scanner.pluginReads, cleaner.failedItems)
    }

    static func checkDeveloperCleanup(_ suite: TestSuite) {
        let workspace = CleanerEligibilityTests.NSWorkspace.shared
        let xcode = CleanerEligibilityTests.NSWorkspace.App(bundleIdentifier: "com.apple.dt.Xcode")
        workspace.runningApplications = []
        defer { workspace.runningApplications = [] }
        let scanned = scanFixture(installedApps: []).filter { $0.category == .developer }
        guard let derived = scanned.first(where: { $0.name == "DerivedData" && $0.include }) else {
            suite.expect(false, "a scan with Xcode closed must select DerivedData")
            return
        }
        let ordinary = scanned.filter { $0.name == "DocumentationCache" || $0.name == "Caches" }
        workspace.runningApplications = [xcode]
        let scheduled = cleanFixture(scanned, escalate: false)
        suite.expect(scheduled.actions == ordinary.map { .trash($0.url) }
                     && scheduled.phase == .done(freed: ordinary.reduce(0) { $0 + $1.size }, failed: 1)
                     && scheduled.failedItems.map(\.url) == [derived.url],
                     "opening Xcode after a scheduled scan protects DerivedData alone and names it")

        let manual = Scanner()
        manual.items = scanFixture(installedApps: [], attended: true).filter { $0.url == derived.url }
        guard let optional = manual.items.first, !optional.recommended, !optional.include else {
            suite.expect(false, "a fresh scan offers active DerivedData for manual selection")
            return
        }
        manual.setInclude(true, for: optional.id)
        suite.expect(cleanFixture(manual.items).actions == [.trash(derived.url)],
                     "an explicit choice of optional DerivedData is honored while Xcode is open")

        workspace.runningApplications = []
        let consent = CleanupAction.finderConsent("com.apple.finder")
        let delayed = cleanFixture([derived]) { action in
            if action == consent { workspace.runningApplications = [xcode] }
            return action == consent
        }
        suite.expect(delayed.actions == [.trash(derived.url), consent],
                     "opening Xcode during consent keeps previously recommended DerivedData out of Finder")
    }

    private static func checkCleanupInventories(_ suite: TestSuite) throws {
        let fm = FileManager.default
        let sandbox = fm.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("vorssaint-inventory-\(UUID().uuidString)", isDirectory: true)
        let home = sandbox.appendingPathComponent("user", isDirectory: true)
        CleanerEligibilityTests.fixtureRoot = home
        defer {
            CleanerEligibilityTests.fixtureRoot = nil
            try? fm.removeItem(at: sandbox)
        }
        let agents = home.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let preferences = home.appendingPathComponent("Library/Preferences", isDirectory: true)
        try fm.createDirectory(at: agents, withIntermediateDirectories: true)
        try fm.createDirectory(at: preferences, withIntermediateDirectories: true)
        let missing = home.appendingPathComponent("missing").path
        let orphanLabel = "org.orphan.helper"
        let labels = ["app.editor.helper", "audio.synth.helper", orphanLabel]
        for label in labels {
            try PropertyListSerialization.data(fromPropertyList: ["Label": label, "Program": missing],
                                               format: .xml, options: 0)
                .write(to: agents.appendingPathComponent(label + ".plist"))
            try Data([1]).write(to: preferences.appendingPathComponent(label + ".plist"))
        }
        let found = scanFixture(installedApps: [])
        let items = found.filter { $0.category == .loginItems }
        guard Set(items.map(\.detail)) == Set(labels),
              let orphan = items.first(where: { $0.detail == orphanLabel }) else {
            suite.expect(false, "all three unowned agents must be selectable before cleanup")
            return
        }
        let ordinary = cleanFixture(items)
        let directMoves = items.map { CleanupAction.trash($0.url) }
        let total = items.reduce(Int64(0)) { $0 + $1.size }
        suite.expect(ordinary.actions == directMoves && ordinary.phase == .done(freed: total, failed: 0)
                     && ordinary.appReads == 1 && ordinary.pluginReads == 1,
                     "the direct Trash pass shares each inventory across all selected login items")

        func installOwners() {
            Scanner.fixtureApps = ["app.editor"]
            Scanner.fixturePlugins = ["audio.synth"]
        }
        let trash = Item(url: home.appendingPathComponent(".Trash"), category: .trash, size: 64,
                         detail: "", recommended: true)
        let afterEmpty = cleanFixture([trash] + items) { action in
            if action == .emptyTrash { installOwners() }
            return true
        }
        suite.expect(afterEmpty.actions == [.emptyTrash, .trash(orphan.url)]
                     && afterEmpty.phase == .done(freed: trash.size + orphan.size, failed: 2)
                     && Set(afterEmpty.failedItems.map(\.url)) == Set(items.filter { $0.url != orphan.url }.map(\.url)),
                     "owners installed while the Trash is being emptied protect their agents from the first move")

        let refusedAgents = cleanFixture(items) { _ in false }
        suite.expect(refusedAgents.actions == directMoves && refusedAgents.phase == .done(freed: 0, failed: items.count)
                     && refusedAgents.failedItems.map(\.url) == items.map(\.url),
                     "failed login item moves count as failures without asking Finder for consent")

        var leftovers = found.filter { $0.category == .leftovers }
        guard Set(leftovers.map(\.detail)) == Set(labels),
              let unownedPreference = leftovers.first(where: { $0.detail == orphanLabel }) else {
            suite.expect(false, "all three unowned preferences must be available for review")
            return
        }
        for index in leftovers.indices { leftovers[index].include = true }
        let mixed = [orphan] + leftovers
        let consent = CleanupAction.finderConsent("com.apple.finder")
        let afterConsent = cleanFixture(mixed) { action in
            if case .trash = action { return false }
            if action == consent { installOwners() }
            return true
        }
        let mixedMoves = mixed.map { CleanupAction.trash($0.url) }
        suite.expect(afterConsent.actions == mixedMoves + [consent, .finder([unownedPreference.url])]
                     && afterConsent.phase == .done(freed: 0, failed: mixed.count)
                     && afterConsent.failedItems.map(\.url) == mixed.map(\.url)
                     && afterConsent.appReads == 2 && afterConsent.pluginReads == 2,
                     "Finder receives only the still-unowned preference after consent, leaving the login item in place")
    }

    private static func checkLateCleanup(_ suite: TestSuite) {
        let cleaner = Scanner()
        defer {
            Scanner.actions = []
            Scanner.onAction = nil
        }
        func startCleanup(attended: Bool) {
            cleaner.scan(attended: attended)
            Queue.drain()
            for item in cleaner.items { cleaner.setInclude(item.category == .trash, for: item.id) }
            cleaner.cleanSelected(escalate: false)
        }

        startCleanup(attended: false)
        // Hold the first completion while a reset and a new scan reuse the model.
        if !Queue.pending.isEmpty { Queue.pending.removeFirst()() }
        let delayed = Queue.pending
        Queue.pending = []
        cleaner.reset()
        startCleanup(attended: true)
        let reviewed = cleaner.items
        delayed.forEach { $0() }
        suite.expect(delayed.count == 1 && cleaner.phase == .cleaning && cleaner.items == reviewed,
                     "an old cleanup cannot finish a new scan's cleanup or clear its items")
        Scanner.onAction = { _ in false }
        Queue.drain()
        suite.expect(cleaner.phase == .done(freed: 0, failed: 1) && Scanner.actions == [.emptyTrash, .emptyTrash],
                     "the current cleanup reports its own failure after an earlier success arrives late")
    }

    private static func checkScheduledPass(_ suite: TestSuite) {
        let cleaner = Scanner.shared
        let page = UUID()
        func show(_ visible: Bool) {
            cleaner.presentations.update(page, visible: visible, dismissSuccess: cleaner.endHostedSession)
        }
        defer {
            Queue.pending = []
            Scanner.onScan = nil
            Scanner.actions = []
            Scanner.recommendsTrash = false
            Scanner.scanned = []
            show(false)
            cleaner.reset()
        }
        Scanner.recommendsTrash = true
        func pass(_ prepare: () -> Void = {}) -> Schedule {
            Queue.pending = []
            Scanner.onScan = nil
            Scanner.actions = []
            show(false)
            cleaner.reset()
            prepare()
            let schedule = Schedule()
            schedule.runAutomaticCleanup()
            Queue.drain()
            return schedule
        }

        var schedule = pass()
        suite.expect(schedule.finished.count == 1 && schedule.retries == 0
                        && Scanner.actions == [.emptyTrash] && cleaner.phase == .idle,
                     "a scheduled pass nobody watches scans, cleans and leaves the cleaner idle")
        schedule = pass { show(true) }
        suite.expect(schedule.finished.count == 1 && schedule.retries == 0
                        && Scanner.actions == [.emptyTrash] && cleaner.phase == .idle,
                     "a page left open on its start screen does not hold back the schedule")
        schedule = pass { Scanner.onScan = { if $0 == .caches { show(true) } } }
        suite.expect(schedule.finished.isEmpty && schedule.retries == 1
                        && Scanner.actions.isEmpty && cleaner.phase == .results,
                     "a view that opens during the pass gets its results to review")
        schedule = pass {
            show(true)
            Scanner.onScan = { if $0 == .caches { show(false); show(true) } }
        }
        suite.expect(schedule.finished.isEmpty && schedule.retries == 1
                        && Scanner.actions.isEmpty && cleaner.phase == .results,
                     "reopening the same page during a scheduled scan takes over the review")
        let panel = UUID()
        schedule = pass {
            show(true)
            Scanner.onScan = { if $0 == .caches {
                cleaner.presentations.update(panel, visible: true, dismissSuccess: cleaner.endHostedSession)
            } }
        }
        suite.expect(schedule.finished.isEmpty && schedule.retries == 1
                        && Scanner.actions.isEmpty && cleaner.phase == .results,
                     "a second viewer gets the review even if the first page was already open")
        cleaner.presentations.update(panel, visible: false, dismissSuccess: cleaner.endHostedSession)
        schedule = pass {
            show(true)
            Scanner.onScan = { if $0 == .caches { show(true) } }
        }
        suite.expect(schedule.finished.count == 1 && Scanner.actions == [.emptyTrash],
                     "repeated visibility notifications for a stationary page do not interrupt the schedule")
        schedule = pass {
            show(true)
            // The Trash row arrives before the last category is scanned.
            Scanner.onScan = { if $0 == .deviceBackups { Queue.async {
                if let item = cleaner.items.first(where: { $0.recommended }) { cleaner.setInclude(false, for: item.id) }
            } } }
        }
        suite.expect(schedule.finished.isEmpty && schedule.retries == 1 && Scanner.actions.isEmpty,
                     "a choice made in the open page still takes the pass over")
        schedule = pass {
            cleaner.scan(attended: true)
            Queue.drain()
        }
        suite.expect(schedule.finished.isEmpty && schedule.retries == 1
                        && Scanner.actions.isEmpty && cleaner.phase == .results,
                     "results under review, seen or not, still come before the schedule")
    }

    static func run(_ suite: TestSuite) {
        checkScheduledPass(suite)
        let cleaner = Scanner.shared
        let all = CleanerSupport.Category.allCases
        defer {
            Queue.pending = []
            Scanner.onScan = nil
            Scanner.scanned = []
            cleaner.reset()
        }

        cleaner.scan(attended: true)
        Queue.drain()
        suite.expect(Scanner.scanned == all && cleaner.phase == .results && cleaner.items.count == all.count,
                     "an uninterrupted scan visits every category and delivers its results")

        cleaner.reset()
        Scanner.scanned = []
        cleaner.scan(attended: true)
        cleaner.reset()
        Queue.drain()
        suite.expect(Scanner.scanned.isEmpty && cleaner.phase == .idle,
                     "canceling before the scan starts skips every category")

        Scanner.scanned = []
        Scanner.onScan = { if $0 == .caches { cleaner.reset() } }
        cleaner.scan(attended: true)
        Queue.drain()
        Scanner.onScan = nil
        suite.expect(Scanner.scanned == [.leftovers, .loginItems, .caches]
                     && cleaner.phase == .idle && cleaner.items.isEmpty,
                     "canceling mid-scan stops at the next category and delivers nothing")

        Scanner.scanned = []
        cleaner.scan(attended: true)
        cleaner.reset()
        cleaner.scan(attended: true)
        Queue.drain()
        suite.expect(Scanner.scanned == all && cleaner.phase == .results && cleaner.items.count == all.count,
                     "a scan started right after a cancel runs alone, without the canceled one")

        cleaner.reset()
        Scanner.scanned = []
        cleaner.scan(attended: false)
        Queue.drain()
        suite.expect(Scanner.scanned == all.filter { $0 != .screenshots } && cleaner.phase == .results,
                     "an unattended scan never reads the screenshot folders")

        cleaner.reset()
        let panel = UUID()
        let settings = UUID()
        func show(_ id: UUID, _ visible: Bool) {
            cleaner.presentations.update(id, visible: visible, dismissSuccess: cleaner.endHostedSession)
        }
        func dismissUnseenSuccess() {
            cleaner.presentations.dismissUnseenSuccess(cleaner.endHostedSession)
        }
        let scheduled = UUID()
        cleaner.scan(attended: false, token: scheduled)
        dismissUnseenSuccess()
        suite.expect(cleaner.scanToken == scheduled && !cleaner.scanWasViewed,
                     "a second timer check leaves the scheduled scan unattended")
        show(panel, true)
        show(panel, false)
        Queue.drain()
        suite.expect(cleaner.phase == .results && cleaner.scanWasViewed && !cleaner.presentations.hasViewers,
                     "stopping the schedule must account for a viewer who closed without edits")
        cleaner.reset()
        cleaner.scan(attended: false)
        Queue.drain()
        suite.expect(cleaner.scanToken != scheduled && !cleaner.scanWasViewed && cleaner.phase == .results,
                     "the next scheduled scan has its own token and starts unattended again")
        cleaner.reset()
        show(panel, true)
        cleaner.scan(attended: true, host: panel)
        cleaner.cancelHostedScan(from: UUID())
        suite.expect(cleaner.phase == .scanning, "another launcher cannot cancel this panel's scan")
        cleaner.cancelHostedScan(from: panel)
        Queue.drain()
        suite.expect(cleaner.phase == .idle && cleaner.items.isEmpty,
                     "the panel close button cancels its own scan and discards late work")
        cleaner.scan(attended: true)
        cleaner.cancelHostedScan(from: panel)
        show(panel, false)
        show(panel, true)
        suite.expect(cleaner.phase == .scanning, "leaving a panel keeps a scan started in Settings running")
        Queue.drain()
        cleaner.reset()
        cleaner.scan(attended: true)
        Queue.drain()
        show(panel, false)
        show(panel, true)
        suite.expect(cleaner.phase == .results && cleaner.items.count == all.count,
                     "closing the hosted cleaner keeps results under review")

        if let trash = cleaner.items.first(where: { $0.category == .trash }) {
            for item in cleaner.items { cleaner.setInclude(item.id == trash.id, for: item.id) }
            let reviewed = cleaner.items
            show(panel, false)
            dismissUnseenSuccess()
            suite.expect(cleaner.phase == .results && cleaner.items == reviewed,
                         "a scheduled pass leaves a hidden review and its selection intact")
            show(panel, true)
            suite.expect(cleaner.items == reviewed, "returning to review keeps every checkbox")
            cleaner.cleanSelected(escalate: false)
            show(panel, false)
            show(panel, true)
            suite.expect(cleaner.phase == .cleaning, "reopening during cleanup restores progress")
            show(panel, false)
            Queue.drain()
            suite.expect(cleaner.phase == .done(freed: trash.size, failed: 0) && Scanner.actions == [.emptyTrash],
                         "the clean finishes after the hosted cleaner closes")
            Scanner.actions = []
            show(panel, true)
            suite.expect(cleaner.phase == .idle && cleaner.items.isEmpty,
                         "the hosted cleaner reopens on its start page after a finished clean")
            cleaner.scan(attended: true, host: panel)
            Queue.drain()
            for item in cleaner.items { cleaner.setInclude(item.category == .trash, for: item.id) }
            cleaner.cleanSelected(escalate: true)
            show(panel, false)
            dismissUnseenSuccess()
            suite.expect(cleaner.phase == .cleaning, "a scheduled pass leaves a running manual clean alone")
            Queue.drain()
            suite.expect(cleaner.phase == .done(freed: trash.size, failed: 0) && Scanner.actions == [.emptyTrash],
                         "a background success waits for a viewer or the next scheduled pass")
            dismissUnseenSuccess()
            suite.expect(cleaner.phase == .idle && !cleaner.presentations.hasViewers && Queue.pending.isEmpty,
                         "the next scheduled pass can start without reopening the cleaner")
            Scanner.actions = []
            show(panel, true)
            cleaner.scan(attended: true)
            Queue.drain()
            let secondTrash = cleaner.items.first { $0.category == .trash }
            for item in cleaner.items { cleaner.setInclude(item.category == .trash, for: item.id) }
            Scanner.onAction = { _ in false }
            cleaner.cleanSelected(escalate: false)
            Queue.drain()
            Scanner.onAction = nil
            show(panel, false)
            dismissUnseenSuccess()
            show(settings, true)
            suite.expect(cleaner.phase == .done(freed: 0, failed: 1) && Scanner.actions == [.emptyTrash]
                         && cleaner.failedItems.map(\.url) == secondTrash.map { [$0.url] },
                         "a failed second cleanup keeps its warning until explicitly dismissed")
            Scanner.actions = []
            cleaner.reset()
            suite.expect(cleaner.failedItems.isEmpty,
                         "resetting the cleaner clears previously failed items")
            cleaner.scan(attended: true)
            Queue.drain()
            for item in cleaner.items { cleaner.setInclude(item.category == .trash, for: item.id) }
            cleaner.cleanSelected(escalate: false)
            Queue.drain()
            show(panel, true)
            show(panel, false)
            show(panel, false)
            show(settings, true)
            dismissUnseenSuccess()
            suite.expect(cleaner.presentations.hasViewers && cleaner.phase == .done(freed: trash.size, failed: 0),
                         "closing a second surface leaves a successful summary visible in Settings")
            show(settings, false)
            suite.expect(cleaner.phase == .idle, "leaving the last visible summary allows another manual or scheduled scan")
            Scanner.actions = []
            CleanerScheduler.shared.isRunning = true
            cleaner.scan(attended: false)
            show(panel, true)
            cleaner.cancelHostedScan(from: panel)
            show(panel, false)
            Queue.drain()
            suite.expect(cleaner.phase == .results && cleaner.items.count == all.count - 1,
                         "closing a panel cannot cancel the scheduler's scan")
            for item in cleaner.items { cleaner.setInclude(item.category == .trash, for: item.id) }
            cleaner.cleanSelected(escalate: false)
            Queue.drain()
            show(panel, true)
            show(panel, false)
            dismissUnseenSuccess()
            suite.expect(cleaner.phase == .done(freed: trash.size, failed: 0),
                         "the scheduled summary survives until the scheduler receives its completion")
            CleanerScheduler.shared.isRunning = false
            show(panel, true)
            suite.expect(cleaner.phase == .idle, "stopping the scheduler cannot strand its completed summary")
            show(panel, false)
            Scanner.actions = []
        } else {
            suite.expect(false, "the scan fixture must offer the Trash")
        }

        checkLateCleanup(suite)
        do {
            try checkCleanupInventories(suite)
        } catch {
            suite.expect(false, "cleanup inventory fixture failed: \(error)")
        }
    }
}
