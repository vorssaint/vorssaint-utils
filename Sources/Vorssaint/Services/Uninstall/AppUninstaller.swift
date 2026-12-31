// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import CoreServices
import Darwin
import Security

/// Finds the files an app leaves around — caches, preferences, logs, support
/// folders, containers, preference panes, plugins — and removes only what you
/// pick. Ordinary files go to the Trash; after an extra confirmation, a
/// package-managed app is delegated to its package manager before the remaining
/// choices go to the Trash.
final class AppUninstaller: ObservableObject {
    static let shared = AppUninstaller()

    enum Phase: Equatable {
        case empty
        case scanning
        case results
        case removing
        case done(freed: Int64, failed: [Leftover])
    }

    struct Target: Equatable, Identifiable {
        let name: String
        let bundleID: String?
        let url: URL
        let icon: NSImage

        var id: URL { url }

        static func == (lhs: Target, rhs: Target) -> Bool { lhs.url == rhs.url }
    }

    enum Category: Int, CaseIterable {
        case app, support, caches, preferences, containers, logs, state, other

        var sortRank: Int { rawValue }
    }

    struct Leftover: Identifiable, Equatable {
        let id = UUID()
        let url: URL
        let category: Category
        let size: Int64
        let ownerBundleID: String?
        let ownerGroupID: String?
        let evidenceBundleID: String?
        let confidence: UninstallerSupport.LeftoverMatch
        let fileIdentity: UninstallerSupport.FileIdentity
        /// The selected app this file was found for.
        let appURL: URL
        /// Every selected app that owns this file, when more than one does.
        /// It can only go once all of them are gone.
        let sharedBy: Set<URL>
        var include: Bool = true
        /// What choosing this file's app again goes back to: the scan's
        /// proposal, until the person decides about this row.
        var wanted: Bool = true

        var name: String { url.lastPathComponent }
        /// Whether macOS itself saves this file, as the settings of its app.
        var isSettingsFile: Bool { category == .preferences && confidence == .exact && url.pathExtension == "plist" }

        static func == (lhs: Leftover, rhs: Leftover) -> Bool {
            lhs.id == rhs.id && lhs.include == rhs.include
        }
    }

    @Published private(set) var phase: Phase = .empty
    /// The apps under review, in the order they were chosen. Usually one.
    @Published private(set) var targets: [Target] = []
    @Published private(set) var homebrewPackage: HomebrewPackage?
    @Published private(set) var homebrewCheckFailed = false
    /// The apps the last selection turned down, so the empty state can say
    /// why instead of springing back in silence (#1582), and a review of
    /// several apps can name the ones it leaves out. The next accepted
    /// selection or a reset clears them. The apps the last removal kept
    /// because they were still open come first, until the next removal.
    @Published private(set) var refusals: [UninstallerSupport.RefusedApp] = []
    @Published var items: [Leftover] = []
    private var allowedRemovalPaths = Set<String>()
    /// What each entry of `targets` was verified as, in the same order.
    private var targetSelections: [UninstallerSupport.Selection] = []
    private var targetTrashMove: UninstallerSupport.TrashMove?
    private var homebrewRemovalSize: Int64 = 0
    private var homebrewRemovedApplication = false
    private var homebrewRemovalObservation: AnyCancellable?
    private var scanCancellation: UninstallerSupport.ScanCancellation?
    private var scanHost: UUID?
    let presentations = CleanupPresentations()

    private struct ScanCandidate {
        let url: URL
        let category: Category
        let ownerBundleID: String?
        let ownerGroupID: String?
        let evidenceBundleID: String?
        let confidence: UninstallerSupport.LeftoverMatch
        var include: Bool
        /// The selected apps that own this file, first the one it was found for.
        var owners: [URL] = []
    }

    /// One selected app and the identifiers its leftovers are matched against.
    private struct ScannedApp {
        let selection: UninstallerSupport.Selection
        let bundleIDs: Set<String>
        let teamIDs: Set<String>
        var groupIDs: Set<String>
        var url: URL { selection.url }
    }

    private init() {}

    /// The app under review when it is the only one. The Homebrew, Trash and
    /// Command Bar routes only ever handle one app.
    var target: Target? { targets.count == 1 ? targets.first : nil }
    private var targetSelection: UninstallerSupport.Selection? {
        targetSelections.count == 1 ? targetSelections.first : nil
    }

    /// The apps the current step is about. An app kept in a group is not part
    /// of the group's removal.
    var busyTargets: [Target] {
        guard phase == .removing else { return targets }
        return targets.filter { target in items.contains { $0.include && $0.appURL == target.url } }
    }

    /// Whether the last removal kept an app because it was still open.
    var keptOpenApp: Bool { refusals.contains { $0.refusal == .stillOpen } }

    var selectedSize: Int64 { items.filter(\.include).reduce(0) { $0 + $1.size } }
    var totalSize: Int64 { items.reduce(0) { $0 + $1.size } }
    var selectedHomebrewPackage: HomebrewPackage? {
        guard items.contains(where: { $0.category == .app && $0.include }) else { return nil }
        return homebrewPackage
    }
    var isRemovingWithHomebrew: Bool {
        guard let package = selectedHomebrewPackage,
              let status = HomebrewManager.shared.operationStatus else { return false }
        return status.action == .uninstall
            && status.package?.id == package.id
            && status.isActive
    }

    /// An unsolicited offer must not replace a checklist the person is using.
    func canOfferTrashCleanup(of move: UninstallerSupport.TrashMove) -> Bool {
        switch phase {
        case .empty, .done:
            return !targetSelections.contains { $0.identity == move.selection.identity }
                && Self.trashMoveIsCurrent(move)
        case .scanning, .results, .removing:
            return false
        }
    }

    private static func trashMoveIsCurrent(_ move: UninstallerSupport.TrashMove) -> Bool {
        let id = move.selection.bundleID
        return move.isLastCopy(registered: NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id),
                               running: !NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty,
                               home: FileManager.default.homeDirectoryForCurrentUser)
    }

    var isRemoving: Bool {
        phase == .removing || isRemovingWithHomebrew
    }

    var canRemoveSelected: Bool {
        phase == .results && !isRemoving && !homebrewCheckFailed
            && items.contains(where: \.include)
    }

    /// What the Homebrew confirmation showed, since the panel, Settings and the
    /// command bar share this uninstaller and can change it while it is open.
    struct HomebrewRemovalConfirmation {
        let package: HomebrewPackage
        let targetURL: URL
        let selectedIDs: Set<UUID>
    }

    var homebrewRemovalConfirmation: HomebrewRemovalConfirmation? {
        guard canRemoveSelected,
              let package = selectedHomebrewPackage, let target else { return nil }
        return HomebrewRemovalConfirmation(package: package, targetURL: target.url,
                                           selectedIDs: Set(items.filter(\.include).map(\.id)))
    }

    // MARK: - Selection & scan

    /// Reads an app bundle and starts scanning for its leftovers.
    @discardableResult
    func select(appURL: URL, trashMove: UninstallerSupport.TrashMove? = nil, host: UUID? = nil) -> Bool {
        select(appURLs: [appURL], trashMove: trashMove, host: host)
    }

    /// Reviews several apps as one uninstall: one scan, one checklist and one
    /// removal. Every app goes through the checks it would meet on its own, and
    /// the ones turned down are named beside the review.
    @discardableResult
    func select(appURLs: [URL], trashMove: UninstallerSupport.TrashMove? = nil, host: UUID? = nil) -> Bool {
        guard !isRemoving else { return false }
        var accepted: [Target] = []
        var selections: [UninstallerSupport.Selection] = []
        var refused: [UninstallerSupport.RefusedApp] = []
        for appURL in appURLs {
            let name = UninstallerSupport.appName(at: appURL)
            let selection: UninstallerSupport.Selection
            switch UninstallerSupport.evaluate(appURL) {
            case let .success(verified):
                selection = verified
            case let .failure(reason):
                refused.append(UninstallerSupport.RefusedApp(name: name, refusal: reason))
                continue
            }
            guard !selections.contains(where: { $0.identity == selection.identity }) else { continue }
            let isTrashed = UninstallerSupport.isInTrash(selection.url, home: FileManager.default.homeDirectoryForCurrentUser)
            if isTrashed || trashMove != nil {
                guard let trashMove, trashMove.selection == selection,
                      HomebrewManager.shared.operation == nil, Self.trashMoveIsCurrent(trashMove) else {
                    refused.append(UninstallerSupport.RefusedApp(name: name, refusal: .unverifiedTrashMove))
                    continue
                }
            }
            selections.append(selection)
            accepted.append(Target(name: name, bundleID: selection.bundleID, url: selection.url,
                                   icon: NSWorkspace.shared.icon(forFile: appURL.path)))
        }
        // The start page explains a refused drop. A review that is already
        // open keeps naming the apps it leaves out.
        if !accepted.isEmpty || phase == .empty { refusals = refused }
        guard !accepted.isEmpty else { return false }
        review(accepted, selections: selections, trashMove: trashMove, host: host)
        return true
    }

    /// Scans apps that passed every check and opens their review. `known` is
    /// Homebrew's answer about them when it was already asked.
    private func review(_ accepted: [Target], selections: [UninstallerSupport.Selection],
                        trashMove: UninstallerSupport.TrashMove?, host: UUID?,
                        ownership known: Result<HomebrewPackage?, HomebrewOwnershipError>? = nil) {
        targets = accepted
        targetSelections = selections
        targetTrashMove = trashMove
        homebrewPackage = nil
        homebrewCheckFailed = false
        homebrewRemovalSize = 0
        homebrewRemovedApplication = false
        homebrewRemovalObservation?.cancel()
        homebrewRemovalObservation = nil
        items = []
        allowedRemovalPaths = []
        // A new selection supersedes any scan still running, even for the
        // same app, so only this scan can deliver results.
        scanCancellation?.cancel()
        let cancellation = UninstallerSupport.ScanCancellation()
        scanCancellation = cancellation
        scanHost = host
        phase = .scanning

        // Homebrew takes about as long to answer as the scan, so both start
        // now and the results show once each has finished, in either order.
        // Both callbacks run on the main queue, so these need no lock.
        var scanned: [Leftover]?
        var ownership = known
        let deliverWhenReady = { [weak self] in
            // Drop the result if the user picked a different app (or reset)
            // while this scan was running — never show A's files under B.
            guard let self, let found = scanned, let result = ownership,
                  !cancellation.isCancelled,
                  self.phase == .scanning, self.targetSelections == selections else { return }
            guard selections.allSatisfy(\.isCurrent) else {
                // One app updating itself must not cost the others their review.
                accepted.count == 1 ? self.reset() : self.startOver(host: host)
                return
            }
            if let trashMove {
                let refused = accepted.map {
                    UninstallerSupport.RefusedApp(name: $0.name, refusal: .unverifiedTrashMove)
                }
                guard Self.trashMoveIsCurrent(trashMove),
                      HomebrewManager.shared.operation == nil else {
                    self.reset()
                    self.refusals = refused
                    return
                }
                // A cask still owning the original installation path may be
                // updating or waiting to reinstall its app. Keep its data.
                if case .success(.some) = result {
                    self.reset()
                    self.refusals = refused
                    return
                }
            }
            self.items = found
            switch result {
            case let .success(package):
                self.homebrewPackage = package
                self.homebrewCheckFailed = false
            case .failure:
                self.homebrewPackage = nil
                self.homebrewCheckFailed = true
            }
            self.allowedRemovalPaths = Set(found.map { $0.url.standardizedFileURL.path })
            self.scanCancellation = nil
            self.phase = .results
        }
        if known == nil, accepted.count == 1 {
            HomebrewManager.shared.packageManagingApplication(
                at: trashMove?.originalURL ?? accepted[0].url) { result in
                ownership = result
                deliverWhenReady()
            }
        } else if known == nil {
            HomebrewManager.shared.packagesManagingApplications(at: accepted.map(\.url)) { [weak self] results in
                guard let self, !cancellation.isCancelled else { return }
                let managed = zip(accepted, results).compactMap { target, result -> (Target, UninstallerSupport.Refusal)? in
                    switch result {
                    case .success(nil): return nil
                    case .success: return (target, .homebrewApp)
                    case .failure: return (target, .homebrewUnverified)
                    }
                }
                let answered = results.contains {
                    if case .success = $0 { return true }
                    return false
                }
                // No answer about any app is a failed check, as for one app.
                guard !answered || managed.isEmpty else {
                    self.continueWithout(managed, host: host)
                    return
                }
                ownership = answered ? .success(nil) : .failure(.unavailable)
                deliverWhenReady()
            }
        }

        DispatchQueue.global(qos: .userInitiated).async {
            guard !cancellation.isCancelled else { return }
            let found = Self.scan(selections, witnessedInTrash: trashMove != nil, cancellation: cancellation)
            guard !cancellation.isCancelled else { return }
            DispatchQueue.main.async {
                scanned = found
                deliverWhenReady()
            }
        }
    }

    /// Homebrew removes its apps one command at a time, each with its own
    /// confirmation, so a review of several apps names them and goes on
    /// without them. That takes a new scan: what they share with the others
    /// now has to stay.
    private func continueWithout(_ managed: [(target: Target, reason: UninstallerSupport.Refusal)], host: UUID?) {
        refusals += managed.map { UninstallerSupport.RefusedApp(name: $0.target.name, refusal: $0.reason) }
        let others = zip(targets, targetSelections).filter { target, _ in
            !managed.contains { $0.target.url == target.url }
        }
        guard !others.isEmpty else {
            let leftOut = refusals
            reset()
            refusals = leftOut
            return
        }
        review(others.map(\.0), selections: others.map(\.1), trashMove: nil, host: host, ownership: .success(nil))
    }

    /// Checks and scans the same apps again, still naming the ones left out.
    private func startOver(host: UUID?) {
        let urls = targets.map(\.url)
        let leftOut = refusals
        reset()
        _ = select(appURLs: urls, host: host)
        refusals = leftOut + refusals
    }

    func setInclude(_ include: Bool, for id: UUID) {
        guard !isRemoving else { return }
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items
        updated[index].include = include
        updated[index].wanted = include
        // In a group, an app's own row decides for the whole app: keeping the
        // app keeps its files, and choosing it again brings back its choices.
        if targets.count > 1, updated[index].category == .app {
            let app = updated[index].appURL
            for file in updated.indices where updated[file].category != .app
                && (updated[file].appURL == app || updated[file].sharedBy.contains(app)) {
                updated[file].include = include && updated[file].wanted
            }
        }
        let leaving = Self.leavingApps(in: updated)
        for file in updated.indices where !updated[file].sharedBy.isSubset(of: leaving) {
            updated[file].include = false
        }
        items = updated
    }

    /// A file several selected apps own stays for as long as one of them does,
    /// so it cannot be checked while one of those apps is unchecked.
    func isHeld(_ item: Leftover) -> Bool {
        !item.sharedBy.isEmpty && !item.sharedBy.isSubset(of: Self.leavingApps(in: items))
    }

    private static func leavingApps(in items: [Leftover]) -> Set<URL> {
        Set(items.filter { $0.category == .app && $0.include }.map(\.appURL))
    }

    /// What the select-all checkbox above the results shows for the rows.
    var bulkSelection: UninstallerSupport.BulkSelection {
        UninstallerSupport.BulkSelection(included: items.filter(\.include).count, total: items.count)
    }

    /// Checks or clears every detected file at once. Like a single row, it
    /// decides for each file, and refuses to change a removal that already
    /// started.
    func setAllIncluded(_ include: Bool) {
        guard !isRemoving else { return }
        var updated = items
        for index in updated.indices {
            updated[index].include = include
            updated[index].wanted = include
        }
        items = updated
    }

    func retryHomebrewCheck() {
        retryHomebrewCheck(host: nil)
    }

    func retryHomebrewCheck(host: UUID?) {
        guard phase == .results, homebrewCheckFailed else { return }
        let leftOut = refusals
        // Turned down now, the apps keep the review they have.
        guard select(appURLs: targets.map(\.url), trashMove: targetTrashMove, host: host) else { return }
        refusals = leftOut + refusals
    }

    /// Drops the refusal notes, for an uninstaller view that opens or closes.
    /// A review keeps the ones that name the apps it leaves out.
    func clearRefusal() {
        guard phase == .empty else { return }
        refusals = []
    }

    func reset() {
        guard !isRemoving else { return }
        refusals = []
        scanCancellation?.cancel()
        scanCancellation = nil
        scanHost = nil
        targets = []
        targetSelections = []
        targetTrashMove = nil
        homebrewPackage = nil
        homebrewCheckFailed = false
        homebrewRemovalSize = 0
        homebrewRemovedApplication = false
        homebrewRemovalObservation?.cancel()
        homebrewRemovalObservation = nil
        items = []
        allowedRemovalPaths = []
        phase = .empty
    }

    func cancelHostedScan(from host: UUID) {
        if phase == .scanning && scanHost == host { reset() }
    }

    /// The command bar still needs the target to finish its own review.
    func endHostedSession() {
        guard case let .done(_, failed) = phase, failed.isEmpty, !keptOpenApp,
              !CommandBarService.shared.mode.isUninstallFlow else { return }
        reset()
    }

    // MARK: - Removal

    func removeSelected() {
        guard canRemoveSelected, selectedHomebrewPackage == nil else { return }
        let chosen = items.filter(\.include)
        let selections = targetSelections
        guard !chosen.isEmpty, !selections.isEmpty else { return }
        if let move = targetTrashMove {
            guard HomebrewManager.shared.operation == nil, Self.trashMoveIsCurrent(move) else {
                phase = .done(freed: 0, failed: chosen)
                return
            }
            // The rename has no author. During a non-atomic update the install
            // path can still be empty, just as it is after an uninstall.
            let alert = NSAlert()
            alert.messageText = target?.name ?? move.selection.url.lastPathComponent
            alert.informativeText = L10n.shared.s.uninstallerConfirmTrashCleanup
            alert.addButton(withTitle: L10n.shared.s.uninstallerCancel)
            alert.addButton(withTitle: L10n.shared.s.uninstallerRemove)
            guard alert.runModal() == .alertSecondButtonReturn,
                  canRemoveSelected, targetTrashMove == move, items.filter(\.include) == chosen else { return }
            phase = .removing
            HomebrewManager.shared.packageManagingApplication(at: move.originalURL) { [weak self] result in
                guard let self else { return }
                guard case .success(nil) = result, HomebrewManager.shared.operation == nil,
                      Self.trashMoveIsCurrent(move) else {
                    self.phase = .done(freed: 0, failed: chosen)
                    return
                }
                self.remove(chosen, selections: selections, trashMove: move)
            }
            return
        }
        phase = .removing
        remove(chosen, selections: selections, trashMove: nil)
    }

    private func remove(_ chosen: [Leftover], selections: [UninstallerSupport.Selection],
                        trashMove: UninstallerSupport.TrashMove?) {
        // Quit each app and any background app embedded inside it before the
        // bundle moves. Embedded helpers do not always share the main bundle ID.
        var leaving: [URL] = []
        var quitting: [QuittingApp] = []
        if trashMove == nil {
            leaving = selections.filter { selection in
                selection.isCurrent && chosen.contains { $0.appURL == selection.url }
            }.map(\.url)
            for app in NSWorkspace.shared.runningApplications {
                let bundle = app.bundleURL?.resolvingSymlinksInPath().standardizedFileURL
                if let url = leaving.first(where: { $0 == bundle || UninstallerSupport.isNestedBundle(app.bundleURL, in: $0) }) {
                    let policy = app.activationPolicy
                    quitting.append(QuittingApp(app: app, url: url, holdsRemoval: policy == .regular
                                                || policy == .accessory && url == bundle))
                }
            }
        }
        quitting.forEach { $0.app.terminate() }

        let allowedPaths = allowedRemovalPaths
        let alreadyFreed = homebrewRemovalSize
        let packageRemovedApplication = homebrewRemovedApplication

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.3) { [weak self] in
            let fm = FileManager.default
            var freed = alreadyFreed
            var failed: [Leftover] = []
            let open = Self.waitToQuit(quitting, of: leaving)
            let chosen = chosen.filter { !open.contains($0.appURL) && $0.sharedBy.isDisjoint(with: open) }
            // Read before anything moves: a bundle in the Trash no longer
            // proves what belonged to it.
            let ownerships = Self.concurrently(selections) { selection in
                Self.ownership(of: chosen.filter { $0.appURL == selection.url }, selection: selection,
                               packageRemovedApplication: packageRemovedApplication)
            }
            // The apps this uninstall took away itself.
            var removedApps = Set(ownerships.filter(\.wasRemovedByPackageManager).map(\.selection.url))
            // The apps meant to go, and those Finder still has to ask about.
            let leavingApps = Self.leavingApps(in: chosen)
            var askedApps = Set<URL>()

            func targetAllowsRemoval(of item: Leftover) -> Bool {
                if let trashMove {
                    return item.category != .app && Self.trashMoveIsCurrent(trashMove)
                }
                // A replacement can arrive during the inventory or between
                // rows. Only this uninstall's own move can explain an absence.
                if !item.sharedBy.isEmpty {
                    return item.sharedBy.allSatisfy {
                        removedApps.contains($0) && UninstallerSupport.isConfirmedAbsent(at: $0)
                    }
                }
                if removedApps.contains(item.appURL) && item.category != .app {
                    return UninstallerSupport.isConfirmedAbsent(at: item.appURL)
                }
                // An app that was meant to go and is still there keeps its files.
                if item.category != .app, leavingApps.contains(item.appURL), !askedApps.contains(item.appURL) {
                    return false
                }
                return selections.first { $0.url == item.appURL }?.isCurrent == true
            }
            func isStillSafe(_ item: Leftover) -> Bool {
                // macOS replaces a settings file each time it saves it.
                let saved = item.isSettingsFile && UninstallerSupport.isRegularFile(item.url)
                    ? UninstallerSupport.fileIdentity(at: item.url) : nil
                return Self.removalIsStillSafe(item.url, expectedIdentity: saved ?? item.fileIdentity,
                                               allowedPaths: allowedPaths, targetURL: item.appURL)
            }
            // Reads the installed apps again, since any of them may have
            // stayed and another may have arrived since the last time.
            func currentOwners() -> [URL: Ownership] {
                Self.exclusive(ownerships, removed: selections.filter { removedApps.contains($0.url) })
            }
            func isCovered(_ item: Leftover, by owners: [URL: Ownership]) -> Bool {
                item.category == .app || owners[item.appURL]?.covers(item) == true
                    && item.sharedBy.allSatisfy { owners[$0] != nil }
            }
            var movedSettings: [(item: Leftover, identity: UninstallerSupport.FileIdentity?)] = []
            func recordMove(of item: Leftover) {
                if item.category == .app { removedApps.insert(item.appURL) }
                freed += item.size
            }
            func move(_ rows: [Leftover], owners: [URL: Ownership]) {
                var stubborn: [Leftover] = []
                var waiting: [Leftover] = []
                for item in rows {
                    // Files anyone can move wait for Finder's answer about their
                    // app. Protected ones join its request, to ask only once.
                    if item.category != .app, askedApps.contains(item.appURL), fm.isDeletableFile(atPath: item.url.path),
                       UninstallerSupport.isRegularFile(item.url) || fm.isWritableFile(atPath: item.url.path) {
                        waiting.append(item)
                        continue
                    }
                    guard targetAllowsRemoval(of: item), isCovered(item, by: owners) else {
                        failed.append(item)
                        continue
                    }
                    guard isStillSafe(item) else {
                        // The package manager or another pass may have taken the path.
                        // Only a confirmed absence counts as success; a still-present
                        // path, or one we can no longer read, stays a failure.
                        if UninstallerSupport.isConfirmedAbsent(at: item.url) {
                            freed += item.size
                        } else {
                            failed.append(item)
                        }
                        continue
                    }
                    do {
                        let identity = UninstallerSupport.fileIdentity(at: item.url)
                        try fm.trashItem(at: item.url, resultingItemURL: nil)
                        if item.isSettingsFile { movedSettings.append((item, identity)) }
                        recordMove(of: item)
                    } catch {
                        if UninstallerSupport.isConfirmedAbsent(at: item.url) {
                            freed += item.size
                        } else if trashMove == nil, fm.fileExists(atPath: item.url.path) {
                            // Finder can wait indefinitely at an admin prompt. Only
                            // delegate a regular uninstall; a replacement may appear
                            // while Finder is waiting on a Trash cleanup.
                            stubborn.append(item)
                            if item.category == .app { askedApps.insert(item.appURL) }
                        } else {
                            failed.append(item)
                        }
                    }
                }

                // Items we lack rights for (root-owned apps, /Library files) go
                // through Finder, which shows the administrator prompt and moves
                // them to the Trash exactly like a drag would. One batch and one
                // prompt per pass; afterwards whatever still exists counts as failed.
                guard !stubborn.isEmpty else { return }
                let stillSafe = stubborn.filter { targetAllowsRemoval(of: $0) && isStillSafe($0) }
                failed.append(contentsOf: stubborn.filter { item in
                    !stillSafe.contains(where: { $0.id == item.id })
                })
                Self.trashViaFinder(stillSafe.map(\.url))
                for item in stillSafe {
                    if UninstallerSupport.isConfirmedAbsent(at: item.url) {
                        recordMove(of: item)
                    } else {
                        failed.append(item)
                    }
                }
                askedApps = []
                if !waiting.isEmpty { move(waiting, owners: currentOwners()) }
            }

            move(chosen.filter(\.sharedBy.isEmpty), owners: Self.exclusive(ownerships, removed: []))
            // A file several of these apps own waits until they are all gone.
            let shared = chosen.filter { !$0.sharedBy.isEmpty }
            if !shared.isEmpty { move(shared, owners: currentOwners()) }

            // macOS can write an app's settings some seconds after it quits,
            // and bring back a file that is gone by then. Look once more, with
            // the same checks, for the apps that are still gone. A file taken
            // back out of the Trash is the one that was moved, so it stays.
            movedSettings.removeAll { trashMove == nil && !removedApps.contains($0.item.appURL) }
            if !movedSettings.isEmpty {
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 12) {
                    func isBack(_ item: Leftover, after identity: UninstallerSupport.FileIdentity?) -> Bool {
                        UninstallerSupport.isRegularFile(item.url) && UninstallerSupport.fileIdentity(at: item.url) != identity
                    }
                    guard movedSettings.contains(where: { isBack($0.item, after: $0.identity) }) else { return }
                    let owners = currentOwners()
                    let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
                    for (item, identity) in movedSettings where isBack(item, after: identity) {
                        let ids = selections.filter { $0.url == item.appURL || item.sharedBy.contains($0.url) }.map(\.bundleID)
                        guard running.isDisjoint(with: ids + [item.ownerBundleID].compactMap { $0 }),
                              targetAllowsRemoval(of: item), isCovered(item, by: owners), isStillSafe(item) else { continue }
                        try? fm.trashItem(at: item.url, resultingItemURL: nil)
                    }
                }
            }

            let result = Phase.done(freed: freed, failed: failed)
            DispatchQueue.main.async {
                // The user may have dismissed the flow while files moved.
                guard let self, self.phase == .removing else { return }
                let stillOpen = self.targets.filter { open.contains($0.url) }.map {
                    UninstallerSupport.RefusedApp(name: $0.name, refusal: .stillOpen)
                }
                self.refusals = stillOpen + self.refusals.filter { $0.refusal != .stillOpen }
                // Nothing moved, so the same review is ready for another try.
                guard open.isEmpty || !chosen.isEmpty else {
                    self.phase = .results
                    // Answering the app can close the view that asked.
                    if !self.presentations.hasViewers, !CommandBarService.shared.mode.isUninstallFlow {
                        self.reset()
                        QuickToolHUD.show(icon: "exclamationmark.circle", message: stillOpen.map {
                            $0.message(L10n.shared.s)
                        }.joined(separator: "\n"), showsFullMessage: true)
                    }
                    return
                }
                self.items = []
                self.phase = result
                guard trashMove == nil else { return }
                for selection in selections {
                    Self.removeCommandBarState(ofRemovedAppAt: selection.url, bundleID: selection.bundleID)
                }
            }
        }
    }

    /// A process asked to quit before its app is removed.
    private struct QuittingApp {
        let app: NSRunningApplication
        let url: URL
        /// Whether the app stays for as long as this one runs. A helper, or
        /// something with no interface, has nothing to ask the person.
        let holdsRemoval: Bool
    }

    /// An app that is still open can write its files again after they are gone.
    /// Waits for each one to quit and returns those that stay open, like one
    /// that asks about unsaved work, or that are open again by the end.
    private static func waitToQuit(_ apps: [QuittingApp], of leaving: [URL]) -> Set<URL> {
        let start = Date()
        while apps.contains(where: {
            !$0.app.isTerminated && Date().timeIntervalSince(start) < ($0.holdsRemoval ? 10 : 2)
        }) { Thread.sleep(forTimeInterval: 0.05) }
        // A launch agent can start a menu bar app again each time it quits, so
        // only a regular app counts as opened again.
        let opened = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }.compactMap { $0.bundleURL?.resolvingSymlinksInPath().standardizedFileURL }
        return Set(apps.filter { $0.holdsRemoval && !$0.app.isTerminated }.map(\.url) + leaving.filter(opened.contains))
    }

    /// The identifiers that let one app's chosen files go with it.
    private struct Ownership {
        let selection: UninstallerSupport.Selection
        let wasRemovedByPackageManager: Bool
        var bundleIDs: Set<String>
        var evidenceBundleIDs: Set<String>
        var groupIDs: Set<String>

        func covers(_ item: Leftover) -> Bool {
            if let groupID = item.ownerGroupID { return groupIDs.contains(groupID) }
            guard let bundleID = item.ownerBundleID else { return false }
            return bundleIDs.contains(bundleID)
                && item.evidenceBundleID.map(evidenceBundleIDs.contains) ?? true
        }
    }

    private static func ownership(of chosen: [Leftover], selection: UninstallerSupport.Selection,
                                  packageRemovedApplication: Bool) -> Ownership {
        let isOriginal = selection.isCurrent
        let wasRemoved = packageRemovedApplication && UninstallerSupport.isConfirmedAbsent(at: selection.url)
        var bundleIDs = Set(chosen.compactMap(\.ownerBundleID))
        var groupIDs = Set(chosen.compactMap(\.ownerGroupID))
        if isOriginal {
            if !bundleIDs.isEmpty {
                let current = allBundleIDs(in: selection.url)
                bundleIDs = bundleIDs.filter { candidate in
                    current.contains { $0.caseInsensitiveCompare(candidate) == .orderedSame }
                }
            }
            if !groupIDs.isEmpty {
                groupIDs.formIntersection(signingIdentity(in: selection.url, requireValidSignature: true).groupIDs)
            }
        } else if !wasRemoved {
            bundleIDs = []
            groupIDs = []
        }
        return Ownership(selection: selection, wasRemovedByPackageManager: wasRemoved, bundleIDs: bundleIDs,
                         evidenceBundleIDs: Set(chosen.compactMap(\.evidenceBundleID)), groupIDs: groupIDs)
    }

    /// What no other installed app claims at the time of the removal, by app.
    /// `removed` are the apps this uninstall already moved to the Trash. macOS
    /// can still list those copies, which claim nothing while they are there.
    private static func exclusive(_ ownerships: [Ownership], removed: [UninstallerSupport.Selection])
        -> [URL: Ownership] {
        // Only the shared-data claims below read this roster, and building
        // it opens every installed app.
        guard ownerships.contains(where: { !$0.bundleIDs.isEmpty || !$0.groupIDs.isEmpty }) else { return [:] }
        let lookupBundleIDs = ownerships.reduce(into: Set<String>()) {
            $0.formUnion($1.bundleIDs.union($1.evidenceBundleIDs).union([$1.selection.bundleID]))
        }
        let removedBundles = Set(removed.map(\.identity))
        let knownApplications = knownApplicationURLs(
            candidateBundleIDs: lookupBundleIDs, selected: ownerships.map(\.selection.url)).filter {
            !UninstallerSupport.isTrashed($0, anyOf: removedBundles)
        }
        let knownApplicationIDs = applicationBundleIdentifiers(in: knownApplications)
        let removable = ownerships.filter {
            UninstallerSupport.sharedDataIsExclusive(selectedURL: $0.selection.url, bundleID: $0.selection.bundleID,
                                                     knownApplications: knownApplicationIDs)
        }
        let groupClaims = groupClaims(on: removable.reduce(into: Set<String>()) { $0.formUnion($1.groupIDs) },
                                      by: knownApplications)
        return Dictionary(uniqueKeysWithValues: removable.map { ownership in
            var ownership = ownership
            let url = ownership.selection.url
            ownership.bundleIDs = UninstallerSupport.exclusiveBundleIDs(
                ownership.bundleIDs, selectedURL: url, knownApplications: knownApplicationIDs)
            ownership.evidenceBundleIDs = UninstallerSupport.exclusiveBundleIDs(
                ownership.evidenceBundleIDs, selectedURL: url, knownApplications: knownApplicationIDs)
            ownership.groupIDs = UninstallerSupport.exclusiveGroupIDs(
                ownership.groupIDs, selectedURL: url, claims: groupClaims)
            return (url, ownership)
        })
    }

    /// After Homebrew has removed its package receipt and app artifact, clean
    /// only the other items the person selected. The app itself is excluded so
    /// this flow never tries to remove the same bundle twice.
    func removeSelectedWithHomebrew(confirmation: HomebrewRemovalConfirmation) {
        guard canRemoveSelected,
              target?.url == confirmation.targetURL,
              targetSelection?.isCurrent == true,
              selectedHomebrewPackage?.id == confirmation.package.id,
              Set(items.filter(\.include).map(\.id)) == confirmation.selectedIDs else {
            QuickToolHUD.show(icon: "exclamationmark.circle",
                              message: L10n.shared.s.uninstallerConfirmationExpired)
            return
        }
        let package = confirmation.package
        let manager = HomebrewManager.shared
        guard manager.operation == nil else { return }
        homebrewRemovalObservation?.cancel()
        homebrewRemovalObservation = manager.$operationStatus
            .dropFirst()
            .compactMap { $0 }
            .filter { $0.action == .uninstall && $0.package?.id == package.id }
            .sink { [weak self] status in
                guard status.result != .running else { return }
                self?.homebrewRemovalObservation?.cancel()
                self?.homebrewRemovalObservation = nil
                if status.result == .succeeded {
                    self?.finishRemovalAfterHomebrew(package: package)
                }
            }
        manager.uninstall(package, fromUninstaller: true)
        if manager.operation == nil { homebrewRemovalObservation = nil }
    }

    private func finishRemovalAfterHomebrew(package: HomebrewPackage) {
        guard phase == .results,
              homebrewPackage?.id == package.id,
              let app = items.first(where: { $0.category == .app && $0.include }),
              let targetURL = target?.url else { return }
        // Completion is published before the stored status stops reading as
        // active. Clear the package before changing the guarded selection,
        // and credit the app only after its absence is confirmed.
        homebrewRemovedApplication = true
        homebrewPackage = nil
        refusals.removeAll { $0.refusal == .stillOpen }
        setInclude(false, for: app.id)
        if UninstallerSupport.isConfirmedAbsent(at: targetURL) {
            homebrewRemovalSize = app.size
        } else if FileManager.default.fileExists(atPath: targetURL.path) {
            // Package removal succeeded but left the bundle. Re-select only the
            // app so removeSelected can finish it under the package flag,
            // counting size once when it is actually gone.
            homebrewRemovalSize = 0
            setInclude(true, for: app.id)
        } else {
            // A failed lookup is not proof of removal. Keep the failure visible.
            homebrewRemovalSize = 0
            homebrewRemovedApplication = false
            setInclude(true, for: app.id)
            phase = .done(freed: 0, failed: [app])
            return
        }
        if items.contains(where: \.include) {
            removeSelected()
        } else {
            phase = .done(freed: homebrewRemovalSize, failed: [])
            Self.removeCommandBarState(ofRemovedAppAt: targetURL, bundleID: target?.bundleID)
        }
    }

    /// A remaining copy keeps the preferences shared under its bundle ID.
    /// Only apps with shared preferences need the folder and Spotlight scan;
    /// path-specific state can go without it, even while the bar is disabled.
    private static func removeCommandBarState(ofRemovedAppAt url: URL, bundleID: String?) {
        let bundleIDs: Set<String> = bundleID.map {
            CommandBarService.shared.hasStoredApplicationState(bundleID: $0) ? [$0] : []
        } ?? []
        DispatchQueue.global(qos: .utility).async {
            guard UninstallerSupport.isConfirmedAbsent(at: url) else { return }
            let remaining: Set<String> = bundleIDs.isEmpty ? [] : Set(InstalledApps.installedApplications(
                includeSystemApplications: true,
                spotlightPaths: CommandBarService.spotlightApplicationPaths())
                .compactMap(\.bundleID))
            DispatchQueue.main.async {
                // A reinstall while the scan was pending must keep its state.
                guard UninstallerSupport.isConfirmedAbsent(at: url) else { return }
                CommandBarService.shared.removeApplicationState(
                    bundleIDs: bundleIDs, urls: [url], remainingBundleIDs: remaining)
            }
        }
    }

    /// Asks Finder to trash `urls` in one batch. Finder owns the privilege
    /// elevation (the standard administrator prompt) and moves the items to
    /// the Trash, except one whose access control list denies deletion, which
    /// it erases. Waits until the user answers the prompt, for longer than
    /// AppleScript's default two minutes; a cancel leaves the items in place.
    private static func trashViaFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        guard AppleScriptRunner.consentToAutomate(bundleID: "com.apple.finder") else { return }
        // In-process Apple Events (see AppleScriptRunner): the Finder Automation
        // consent is attributed to this app and re-requested if it was lost,
        // instead of a fragile osascript subprocess. Paths are embedded as
        // escaped string literals (no argv).
        let targets = urls
            .map { "set end of targets to POSIX file \(AppleScriptRunner.literal($0.path))" }
            .joined(separator: "\n")
        let source = """
        set targets to {}
        \(targets)
        with timeout of 600 seconds
            tell application "Finder" to delete targets
        end timeout
        """
        _ = AppleScriptRunner.run(source)
    }

    // MARK: - Scanning

    /// Looks for the leftovers of every selected app. Opening the installed
    /// apps is most of a scan, so one reading of them answers for all.
    private static func scan(_ selections: [UninstallerSupport.Selection], witnessedInTrash: Bool,
                             cancellation: UninstallerSupport.ScanCancellation) -> [Leftover] {
        let urls = selections.map(\.url)
        let owned = urls.map { url in
            witnessedInTrash || UninstallerSupport.applicationIsInTrustedInstallRoot(
                url, home: FileManager.default.homeDirectoryForCurrentUser) ? allBundleIDs(in: url) : []
        }
        let candidateBundleIDs = Set(owned.joined())
        let knownApplications = candidateBundleIDs.isEmpty
            ? [] : knownApplicationURLs(candidateBundleIDs: candidateBundleIDs, selected: urls)
        let knownApplicationIDs = applicationBundleIdentifiers(in: knownApplications)
        // The selected apps leave together, so only an app that stays can
        // keep a file from them.
        func stays(_ url: URL) -> Bool {
            !urls.contains { UninstallerSupport.isBundle(url, partOf: $0) }
        }
        let stayingIDs = knownApplicationIDs.filter { stays($0.url) }
        guard !cancellation.isCancelled else { return [] }
        var apps = concurrently(Array(zip(selections, owned))) { selection, owned -> ScannedApp in
            let exclusive = UninstallerSupport.exclusiveBundleIDs(
                owned, selectedURL: selection.url, knownApplications: stayingIDs)
            // If the primary app survives, even an old exclusive helper must
            // not claim its live parent's profile through a display-name match.
            let mayClaimSharedData = exclusive.contains(selection.bundleID)
            let signing: (teamIDs: Set<String>, groupIDs: Set<String>) = cancellation.isCancelled
                ? ([], []) : signingIdentity(in: selection.url, requireValidSignature: true)
            return ScannedApp(selection: selection, bundleIDs: mayClaimSharedData ? exclusive : [],
                              teamIDs: signing.teamIDs, groupIDs: mayClaimSharedData ? signing.groupIDs : [])
        }
        guard !cancellation.isCancelled else { return [] }
        let groupClaims = groupClaims(on: Set(apps.flatMap(\.groupIDs)), by: knownApplications)
        let stayingClaims = groupClaims.filter { stays($0.url) }
        for index in apps.indices {
            apps[index].groupIDs = UninstallerSupport.exclusiveGroupIDs(
                apps[index].groupIDs, selectedURL: apps[index].url, claims: stayingClaims)
        }
        let found = concurrently(apps) { app in
            collect(appURL: app.url, primaryBundleID: app.selection.bundleID, exclusiveBundleIDs: app.bundleIDs,
                    teamIDs: app.teamIDs, exclusiveGroupIDs: app.groupIDs, cancellation: cancellation).map { file in
                var file = file
                file.owners = [app.url]
                guard file.category != .app else { return file }
                let names = [file.url.lastPathComponent, file.evidenceBundleID].compactMap { $0 }
                let matching = UninstallerSupport.identifiers(app.bundleIDs, teamIDs: app.teamIDs, naming: names)
                file.owners += UninstallerSupport.owners(
                    of: matching + [app.selection.bundleID, file.ownerBundleID, file.evidenceBundleID].compactMap { $0 },
                    groupID: file.ownerGroupID, among: urls.filter { $0 != app.url },
                    knownApplications: knownApplicationIDs, groupClaims: groupClaims)
                return file
            }
        }
        return concurrently(dedupe(Array(found.joined()))) { candidate -> Leftover? in
            // Sizing walks every folder found; stop there too.
            guard !cancellation.isCancelled,
                  let fileIdentity = UninstallerSupport.fileIdentity(at: candidate.url) else {
                return nil
            }
            let offered = !witnessedInTrash && candidate.include
            return Leftover(url: candidate.url, category: candidate.category,
                            size: directorySize(of: candidate.url, fm: FileManager()),
                            ownerBundleID: candidate.ownerBundleID,
                            ownerGroupID: candidate.ownerGroupID,
                            evidenceBundleID: candidate.evidenceBundleID,
                            confidence: candidate.confidence,
                            fileIdentity: fileIdentity,
                            appURL: candidate.owners[0],
                            sharedBy: candidate.owners.count > 1 ? Set(candidate.owners) : [],
                            include: offered, wanted: offered)
        }
        .compactMap { $0 }
        .sorted { ($0.category.sortRank, -$0.size) < ($1.category.sortRank, -$1.size) }
    }

    private static func collect(appURL: URL,
                                primaryBundleID: String,
                                exclusiveBundleIDs: Set<String>,
                                teamIDs: Set<String>,
                                exclusiveGroupIDs: Set<String>,
                                cancellation: UninstallerSupport.ScanCancellation) -> [ScanCandidate] {
        let fm = FileManager.default
        let home = NSHomeDirectory()
        // The target header already identifies the trashed app. Keep the
        // bundle out of the checklist, including Select All and space totals.
        let appAlreadyTrashed = UninstallerSupport.isInTrash(
            appURL, home: fm.homeDirectoryForCurrentUser)
        var paths = appAlreadyTrashed ? [] : [ScanCandidate(url: appURL, category: .app,
                                   ownerBundleID: nil, ownerGroupID: nil,
                                   evidenceBundleID: nil,
                                   confidence: .exact, include: true)]
        let info = UninstallerSupport.infoDictionary(of: appURL)
        var displayNames = UninstallerSupport.displayNames(
            localizedName: fm.displayName(atPath: appURL.path),
            fileName: appURL.lastPathComponent,
            bundleName: info?["CFBundleName"] as? String,
            bundleDisplayName: info?["CFBundleDisplayName"] as? String
        )
        if let executable = info?["CFBundleExecutable"] as? String {
            displayNames.append(executable)
        }
        let identity = UninstallerSupport.identity(
            primaryBundleID: primaryBundleID,
            bundleIDs: exclusiveBundleIDs,
            displayNames: displayNames,
            teamIDs: teamIDs,
            groupIDs: exclusiveGroupIDs
        )
        let allowedRoots = scanRoots(home: home)

        let folders = UninstallerSupport.searchFolders(
            home: URL(fileURLWithPath: home, isDirectory: true),
            darwinCache: darwinUserDirectory(_CS_DARWIN_USER_CACHE_DIR),
            darwinTemp: darwinUserDirectory(_CS_DARWIN_USER_TEMP_DIR)
        )
        // Each folder is listed and matched on its own, and Spotlight is one
        // more lookup, so they all run side by side. Matches keep the order
        // they had one after another: the folders in turn, then Spotlight.
        var matches = [[ScanCandidate]](repeating: [], count: folders.count + 1)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: folders.count + 1) { index in
            guard !cancellation.isCancelled else { return }
            var found: [ScanCandidate] = []
            if index < folders.count {
                appendMatches(in: folders[index], identity: identity, fm: FileManager(), into: &found)
            } else {
                appendSpotlightMatches(identity: identity, roots: spotlightRoots(home: home),
                                       fm: FileManager(), into: &found)
            }
            lock.lock()
            matches[index] = found
            lock.unlock()
        }
        guard !cancellation.isCancelled else { return [] }
        paths += matches.joined()

        // Last line of defense: nothing outside the scanned roots (or the app
        // bundle itself) may ever reach the removal list.
        let appPath = appURL.standardizedFileURL.path
        return paths.filter { candidate in
            let path = candidate.url.standardizedFileURL.path
            if path == appPath {
                return !UninstallerSupport.isSymbolicLink(candidate.url)
            }
            guard let root = allowedRoots.first(where: { path.hasPrefix($0.path + "/") }) else {
                return false
            }
            return UninstallerSupport.removalPathIsSafe(candidate.url, within: root)
        }
    }

    private static func appendMatches(in folder: UninstallerSupport.SearchFolder,
                                      identity: UninstallerSupport.Identity,
                                      fm: FileManager,
                                      into paths: inout [ScanCandidate]) {
        let listings = dirListings(at: folder.url, remainingDepth: folder.extraChildDepth, fm: fm)
        guard !listings.isEmpty else { return }
        let category = category(for: folder.kind)
        let matchingIdentity: UninstallerSupport.Identity
        if folder.requiresSignedGroup {
            matchingIdentity = UninstallerSupport.Identity(
                bundleIDs: [], nameTokens: [], teamIDs: [], groupIDs: identity.groupIDs)
        } else {
            matchingIdentity = folder.allowsNameMatches
                ? identity : UninstallerSupport.technicalIdentity(identity)
        }
        var claimed = Set<String>()
        for hit in UninstallerSupport.leftoverHitRecords(
            listings: listings,
            identity: matchingIdentity,
            extraChildDepth: folder.extraChildDepth,
            crashReporter: folder.crashReporter
        ) {
            claimed.insert(hit.path)
            appendHit(hit, folder: folder.url, category: category, identity: matchingIdentity,
                      crashReporter: folder.crashReporter, into: &paths)
        }
        guard folder.readsContainerMetadata else { return }
        for listing in listings where !claimed.contains(listing.name) {
            let url = folder.url.appendingPathComponent(listing.name)
            guard let identifier = containerMetadataIdentifier(at: url) else { continue }
            let match = UninstallerSupport.containerMetadataMatches(identifier, identity: matchingIdentity)
            guard match != .none else { continue }
            claimed.insert(listing.name)
            let groupID = UninstallerSupport.matchingGroupID(identifier, identity: matchingIdentity)
                ?? UninstallerSupport.matchingGroupID(listing.name, identity: matchingIdentity)
            let owner = groupID == nil
                ? (UninstallerSupport.ownerBundleID(for: identifier, identity: matchingIdentity)
                    ?? UninstallerSupport.ownerBundleID(for: listing.name, identity: matchingIdentity)
                    ?? matchingIdentity.bundleIDs.min(by: { $0.count < $1.count }))
                : nil
            guard owner != nil || groupID != nil else { continue }
            let evidence = groupID == nil
                ? UninstallerSupport.verifiedBundleID(identifier) : nil
            paths.append(ScanCandidate(url: url, category: category,
                                       ownerBundleID: owner, ownerGroupID: groupID,
                                       evidenceBundleID: evidence,
                                       confidence: match, include: match == .exact))
        }
    }

    private static func appendHit(_ hit: UninstallerSupport.Hit,
                                  folder: URL,
                                  category: Category,
                                  identity: UninstallerSupport.Identity,
                                  crashReporter: Bool,
                                  into paths: inout [ScanCandidate]) {
        let relative = hit.path
        let name = (relative as NSString).lastPathComponent
        let identifier = hit.bundleIdentifier
            ?? CleanerSupport.bundleIDCandidate(fromEntryName: name)
        let groupID = identifier.flatMap {
            UninstallerSupport.matchingGroupID($0, identity: identity)
        } ?? UninstallerSupport.matchingGroupID(name, identity: identity)
        let owner = groupID == nil
            ? (identifier.flatMap { UninstallerSupport.ownerBundleID(for: $0, identity: identity) }
                ?? UninstallerSupport.ownerBundleID(for: name, identity: identity,
                                                crashReporter: crashReporter)
                ?? identity.bundleIDs.min(by: { $0.count < $1.count }))
            : nil
        guard owner != nil || groupID != nil else { return }
        let url = relative.split(separator: "/").reduce(folder) {
            $0.appendingPathComponent(String($1))
        }
        paths.append(ScanCandidate(url: url, category: category,
                                   ownerBundleID: owner, ownerGroupID: groupID,
                                   evidenceBundleID: groupID == nil ? identifier : nil,
                                   confidence: hit.confidence,
                                   include: hit.confidence == .exact))
    }

    private static func dirListings(at url: URL,
                                    remainingDepth: Int,
                                    fm: FileManager) -> [UninstallerSupport.DirListing] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        guard let entries = try? fm.contentsOfDirectory(at: url,
                                                        includingPropertiesForKeys: Array(keys),
                                                        options: []) else { return [] }
        return entries.compactMap { entry -> UninstallerSupport.DirListing? in
            let name = entry.lastPathComponent
            guard !name.hasPrefix(".") else { return nil }
            let values = try? entry.resourceValues(forKeys: keys)
            guard values?.isSymbolicLink != true else { return nil }
            var children: [UninstallerSupport.DirListing] = []
            if remainingDepth > 0, values?.isDirectory == true {
                children = dirListings(at: entry, remainingDepth: remainingDepth - 1, fm: fm)
            }
            let bundleIdentifier = packageExtensions.contains(entry.pathExtension.lowercased())
                ? UninstallerSupport.verifiedBundleID(UninstallerSupport.bundleIdentifier(of: entry))
                : nil
            return UninstallerSupport.DirListing(name: name, children: children,
                                                  bundleIdentifier: bundleIdentifier)
        }
    }

    private static func containerMetadataIdentifier(at url: URL) -> String? {
        let metadata = url.appendingPathComponent(".com.apple.containermanagerd.metadata.plist")
        guard let dict = NSDictionary(contentsOf: metadata) as? [String: Any] else { return nil }
        return dict["MCMMetadataIdentifier"] as? String
    }

    private static func appendSpotlightMatches(identity: UninstallerSupport.Identity,
                                               roots: [URL],
                                               fm: FileManager,
                                               into paths: inout [ScanCandidate]) {
        guard let expression = UninstallerSupport.leftoverSpotlightExpression(identity: identity)
        else { return }
        let scopes = roots.map(\.path).filter { fm.fileExists(atPath: $0) }
        guard !scopes.isEmpty,
              let query = MDQueryCreate(kCFAllocatorDefault, expression as CFString, nil, nil)
        else { return }
        MDQuerySetMaxCount(query, 200)
        MDQuerySetSearchScope(query, scopes as CFArray, 0)
        guard MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue)) else { return }
        let count = min(MDQueryGetResultCount(query), 200)
        var added = 0
        for index in 0..<count {
            guard added < 80,
                  let raw = MDQueryGetResultAtIndex(query, index) else { continue }
            let item = unsafeBitCast(raw, to: MDItem.self)
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  UninstallerSupport.leftoverSpotlightPathIsAllowed(path, roots: roots)
            else { continue }
            let url = URL(fileURLWithPath: path)
            let matchingIdentity = UninstallerSupport.spotlightIdentity(for: path, identity: identity)
            let match = UninstallerSupport.leftoverMatch(
                url.lastPathComponent, identity: matchingIdentity)
            guard match != .none else { continue }
            let groupID = UninstallerSupport.matchingGroupID(
                url.lastPathComponent, identity: matchingIdentity)
            let evidence = groupID == nil
                ? CleanerSupport.bundleIDCandidate(fromEntryName: url.lastPathComponent) : nil
            let owner = groupID == nil
                ? (UninstallerSupport.ownerBundleID(
                    for: evidence ?? url.lastPathComponent, identity: matchingIdentity)
                    ?? matchingIdentity.bundleIDs.min(by: { $0.count < $1.count }))
                : nil
            guard owner != nil || groupID != nil else { continue }
            paths.append(ScanCandidate(url: url, category: category(forPath: path),
                                       ownerBundleID: owner, ownerGroupID: groupID,
                                       evidenceBundleID: evidence,
                                       confidence: match, include: false))
            added += 1
        }
    }

    private static func category(forPath path: String) -> Category {
        if path.contains("/Caches") { return .caches }
        if path.contains("/Preferences") { return .preferences }
        if path.contains("/Group Containers") || path.contains("/Containers") { return .containers }
        if path.contains("/Logs") { return .logs }
        if path.contains("/Saved Application State") { return .state }
        if path.contains("/Application Support") { return .support }
        return .other
    }

    private static func codeSigningIdentity(at appURL: URL,
                                            requireValidSignature: Bool)
        -> (teamIDs: Set<String>, groupIDs: Set<String>) {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else { return ([], []) }
        if requireValidSignature,
           SecStaticCodeCheckValidity(staticCode, [], nil) != errSecSuccess {
            return ([], [])
        }
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(staticCode, flags, &info) == errSecSuccess,
              let info else { return ([], []) }
        let dict = info as NSDictionary
        var teamIDs: Set<String> = []
        if let team = dict[kSecCodeInfoTeamIdentifier] as? String {
            teamIDs.insert(team)
        }
        var groupIDs: Set<String> = []
        if let entitlements = dict[kSecCodeInfoEntitlementsDict] as? [String: Any],
           let groups = entitlements["com.apple.security.application-groups"] as? [String] {
            groupIDs.formUnion(groups.filter { !$0.isEmpty })
        }
        return (teamIDs, groupIDs)
    }

    /// Main app plus owned executable extensions. Resource bundles and
    /// arbitrary nested apps are excluded because their identifiers may be
    /// shared by unrelated products.
    private static func signingIdentity(in appURL: URL,
                                        requireValidSignature: Bool)
        -> (teamIDs: Set<String>, groupIDs: Set<String>) {
        if requireValidSignature, !codeSignatureIsValid(at: appURL) {
            return ([], [])
        }
        var result = codeSigningIdentity(at: appURL,
                                         requireValidSignature: requireValidSignature)
        for url in ownedEmbeddedCode(in: appURL) {
            let nested = codeSigningIdentity(at: url,
                                             requireValidSignature: requireValidSignature)
            result.teamIDs.formUnion(nested.teamIDs)
            result.groupIDs.formUnion(nested.groupIDs)
        }
        return result
    }

    private static func codeSignatureIsValid(at url: URL) -> Bool {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode else { return false }
        return SecStaticCodeCheckValidity(staticCode, [], nil) == errSecSuccess
    }

    private static func category(for kind: UninstallerSupport.Kind) -> Category {
        switch kind {
        case .support: return .support
        case .caches: return .caches
        case .preferences: return .preferences
        case .containers: return .containers
        case .logs: return .logs
        case .state: return .state
        case .other: return .other
        }
    }

    /// The selected apps count wherever they are kept, even in a folder no
    /// other lookup covers: what they share with each other depends on it.
    private static func knownApplicationURLs(candidateBundleIDs: Set<String>, selected: [URL]) -> [URL] {
        var urls = selected + InstalledApps.installedApplications(
            includeSystemApplications: true, spotlightPaths: CommandBarService.spotlightApplicationPaths()).map(\.url)
        urls += NSWorkspace.shared.runningApplications.compactMap(\.bundleURL)
        for id in candidateBundleIDs {
            urls += NSWorkspace.shared.urlsForApplications(withBundleIdentifier: id)
        }
        var seen = Set<String>()
        return urls.compactMap { url in
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL
            guard resolved.pathExtension.caseInsensitiveCompare("app") == .orderedSame,
                  FileManager.default.fileExists(atPath: resolved.path),
                  seen.insert(resolved.path).inserted else { return nil }
            return resolved
        }
    }

    private static func applicationBundleIdentifiers(in applications: [URL])
        -> [(url: URL, bundleID: String)] {
        // An extension or login item can change without modifying its
        // parent's Info.plist. Ownership must include the current children.
        let bundleIDs = concurrently(applications) { allBundleIDs(in: $0) }
        return zip(applications, bundleIDs).flatMap { url, ids in ids.map { (url, $0) } }
    }

    /// Opening every installed app is most of a scan's time. Each one is read
    /// on its own, so they run side by side and keep their order.
    private static func concurrently<App, Reading>(_ apps: [App], _ read: (App) -> Reading) -> [Reading] {
        var readings = [Reading?](repeating: nil, count: apps.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: apps.count) { index in
            let reading = read(apps[index])
            lock.lock()
            readings[index] = reading
            lock.unlock()
        }
        return readings.compactMap { $0 }
    }

    /// The groups among `candidates` that each installed app is signed for.
    private static func groupClaims(on candidates: Set<String>, by applications: [URL])
        -> [(url: URL, groupIDs: Set<String>)] {
        guard !candidates.isEmpty else { return [] }
        let groups = concurrently(applications) { signingIdentity(in: $0, requireValidSignature: false).groupIDs }
        return zip(applications, groups).map { ($0, $1.intersection(candidates)) }
    }

    private static func removalIsStillSafe(_ url: URL,
                                           expectedIdentity: UninstallerSupport.FileIdentity,
                                           allowedPaths: Set<String>,
                                           targetURL: URL?) -> Bool {
        let path = url.standardizedFileURL.path
        guard allowedPaths.contains(path), let targetURL,
              UninstallerSupport.fileIdentity(at: url) == expectedIdentity else { return false }
        if path == targetURL.standardizedFileURL.path {
            return !UninstallerSupport.isSymbolicLink(url)
        }
        guard let root = scanRoots(home: NSHomeDirectory()).first(where: {
            path.hasPrefix($0.path + "/")
        }) else { return false }
        return UninstallerSupport.removalPathIsSafe(url, within: root)
    }

    private static func allBundleIDs(in appURL: URL) -> Set<String> {
        var result = Set<String>()
        if let primary = UninstallerSupport.verifiedBundleID(UninstallerSupport.bundleIdentifier(of: appURL)) {
            result.insert(primary)
        }
        for url in ownedEmbeddedCode(in: appURL) {
            if let id = UninstallerSupport.verifiedBundleID(UninstallerSupport.bundleIdentifier(of: url)) {
                result.insert(id)
            }
        }
        return result
    }

    /// Every extension, XPC service and login item in an app, however deep:
    /// one that goes unseen here reads as an identifier nobody else owns.
    /// This walks all the installed apps, so it takes each entry's type from
    /// the folder listing instead of asking Foundation about every file.
    private static func ownedEmbeddedCode(in appURL: URL) -> [URL] {
        var found: [URL] = []
        var folders = [appURL.path]
        while let folder = folders.popLast() {
            guard let listing = opendir(folder) else { continue }
            defer { closedir(listing) }
            while let entry = readdir(listing) {
                // Some file systems leave the type out of the listing.
                let type = Int32(entry.pointee.d_type)
                guard type == DT_DIR || type == DT_UNKNOWN else { continue }
                let name = withUnsafeBytes(of: &entry.pointee.d_name) {
                    String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self)
                }
                let path = folder + "/" + name
                var info = stat()
                guard !name.hasPrefix("."), lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
                      info.st_flags & UInt32(UF_HIDDEN) == 0 else { continue }
                folders.append(path)
                let url = URL(fileURLWithPath: path, isDirectory: true)
                if ownedEmbeddedCode(url, in: appURL) { found.append(url) }
            }
        }
        return found
    }

    private static func ownedEmbeddedCode(_ url: URL, in appURL: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "appex", "xpc":
            return true
        case "app":
            let loginItems = appURL.appendingPathComponent(
                "Contents/Library/LoginItems", isDirectory: true).standardizedFileURL.path
            return url.standardizedFileURL.path.hasPrefix(loginItems + "/")
        default:
            return false
        }
    }

    private static let packageExtensions: Set<String> = [
        "app", "appex", "bundle", "framework", "plugin", "webplugin",
        "prefpane", "qlgenerator", "mdimporter", "service", "saver",
        "colorpicker", "wdgt", "component", "vst", "vst3", "clap", "dpm",
        "aaxplugin", "dictionary", "action", "workflow", "mailbundle",
    ]

    private static func scanRoots(home: String) -> [URL] {
        var roots = [
            URL(fileURLWithPath: home + "/Library", isDirectory: true),
            URL(fileURLWithPath: "/Library", isDirectory: true),
            URL(fileURLWithPath: home + "/.config", isDirectory: true),
            URL(fileURLWithPath: home + "/.cache", isDirectory: true),
            URL(fileURLWithPath: home + "/.local/share", isDirectory: true),
            URL(fileURLWithPath: "/private/var/db/receipts", isDirectory: true),
            URL(fileURLWithPath: "/Users/Shared/Library", isDirectory: true),
        ]
        if let cache = darwinUserDirectory(_CS_DARWIN_USER_CACHE_DIR) { roots.append(cache) }
        if let temp = darwinUserDirectory(_CS_DARWIN_USER_TEMP_DIR) { roots.append(temp) }
        return roots.map(\.standardizedFileURL)
    }

    private static func spotlightRoots(home: String) -> [URL] {
        [
            URL(fileURLWithPath: home + "/Library", isDirectory: true),
            URL(fileURLWithPath: "/Library", isDirectory: true),
            URL(fileURLWithPath: "/Users/Shared/Library", isDirectory: true),
        ].map(\.standardizedFileURL)
    }

    private static func darwinUserDirectory(_ name: Int32) -> URL? {
        let length = confstr(name, nil, 0)
        guard length > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: length)
        guard confstr(name, &buffer, length) > 0 else { return nil }
        return URL(fileURLWithPath: String(cString: buffer), isDirectory: true).standardizedFileURL
    }

    /// Drops exact duplicates and any path nested inside another already found.
    /// An exact match upgrades a related one already recorded at the same path.
    private static func dedupe(_ paths: [ScanCandidate]) -> [ScanCandidate] {
        var seen = Set<String>()
        var out: [ScanCandidate] = []
        let exactPaths = paths.filter { $0.confidence == .exact }
            .map { $0.url.standardizedFileURL.path }
        for candidate in paths.sorted(by: { $0.url.path.count < $1.url.path.count }) {
            let path = candidate.url.standardizedFileURL.path
            if candidate.confidence == .related,
               exactPaths.contains(where: { $0.hasPrefix(path + "/") }) {
                continue
            }
            if let index = out.firstIndex(where: { $0.url.standardizedFileURL.path == path }) {
                let include = out[index].include || candidate.include
                if out[index].confidence != .exact, candidate.confidence == .exact {
                    out[index] = candidate
                } else if out[index].confidence == candidate.confidence {
                    let known = out[index].owners
                    out[index].owners += candidate.owners.filter { !known.contains($0) }
                }
                out[index].include = include
                continue
            }
            if seen.contains(path) { continue }
            if let folder = out.firstIndex(where: { path.hasPrefix($0.url.standardizedFileURL.path + "/") }) {
                // The folder takes this file along, so it waits for its owners.
                if candidate.confidence == .exact || out[folder].confidence == .related {
                    let known = out[folder].owners
                    out[folder].owners += candidate.owners.filter { !known.contains($0) }
                }
                continue
            }
            seen.insert(path)
            out.append(candidate)
        }
        return out
    }

    static func directorySize(of url: URL, fm: FileManager) -> Int64 {
        if UninstallerSupport.isSymbolicLink(url) { return fileSize(url) }
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { return 0 }
        if !isDir.boolValue { return fileSize(url) }

        var total: Int64 = 0
        if let enumerator = fm.enumerator(at: url,
                                          includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey],
                                          options: [], errorHandler: nil) {
            for case let item as URL in enumerator {
                if UninstallerSupport.isSymbolicLink(item) {
                    continue
                }
                total += fileSize(item)
            }
        }
        return total
    }

    private static func fileSize(_ url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
        return Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
    }
}
