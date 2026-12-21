// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import Combine

/// Production selection and command-bar transitions run with controlled scan
/// callbacks. Files are disposable bundles; no installed apps or Trash are used.
enum UninstallerFlowTests {
    struct Leftover: Equatable {
        let id = UUID()
        let url: URL
        var category: Category = .app
        var size: Int64 = 0
        var confidence: UninstallerSupport.LeftoverMatch = .exact
        var include = true
    }
    struct Target {
        let name: String
        let bundleID: String?
        let url: URL
        let icon: NSImage
    }
    final class Observation {
        var canceled = false
        func cancel() { canceled = true }
    }
    enum Queue {
        enum QoS { case userInitiated, utility }
        static var pending: [() -> Void] = []
        static var main: Queue.Type { Self.self }
        static func global(qos: QoS) -> Queue.Type { Self.self }
        static func async(execute: @escaping () -> Void) { pending.append(execute) }
        static func asyncAfter(deadline: DispatchTime, execute: @escaping () -> Void) { pending.append(execute) }
        static func concurrentPerform(iterations: Int, execute: (Int) -> Void) {
            for index in 0..<iterations { execute(index) }
        }
        static func drain() {
            while !pending.isEmpty { pending.removeFirst()() }
        }
    }
    struct Package: Equatable {
        let id: String
        var displayName: String { id }
    }
    final class Brew {
        struct Status {
            enum Action { case uninstall }
            enum Result { case running, succeeded, failed, cancelled, needsTerminal }
            let action: Action
            let package: Package?
            let result: Result
            var isActive: Bool { result == .running }
        }
        static let shared = Brew()
        var checkedURL: URL?
        var callback: ((Result<Package?, HomebrewOwnershipError>) -> Void)?
        @Published var operationStatus: Status?
        var operation: Status?
        var uninstalled: [String] = []
        var canStart = true
        func packageManagingApplication(at url: URL, completion: @escaping (Result<Package?, HomebrewOwnershipError>) -> Void) {
            checkedURL = url
            callback = completion
        }
        func uninstall(_ package: Package, fromUninstaller: Bool) {
            guard canStart, fromUninstaller else { return }
            uninstalled.append(package.id)
            operation = Status(action: .uninstall, package: package, result: .running)
            operationStatus = operation
        }
    }
    enum HUD {
        static var messages: [String] = []
        static func show(icon: String, message: String) { messages.append(message) }
    }
    class UninstallerState {
        typealias CommandBarService = Service
        var scanHost: UUID?
        let presentations = CleanupPresentations()
        typealias DispatchQueue = Queue
        typealias HomebrewManager = Brew
        typealias HomebrewPackage = Package
        typealias QuickToolHUD = HUD
        typealias L10n = Localization
        var phase: Phase = .empty
        var target: Target?
        var refusal: UninstallerSupport.RefusedApp?
        var homebrewPackage: Package?
        var homebrewCheckFailed = false
        var homebrewRemovalSize: Int64 = 0
        var homebrewRemovedApplication = false
        var homebrewRemovalObservation: AnyCancellable?
        var targetSelection: UninstallerSupport.Selection?
        var targetTrashMove: UninstallerSupport.TrashMove?
        var allowedRemovalPaths = Set<String>()
        var items: [Leftover] = []
        var scanCancellation: UninstallerSupport.ScanCancellation?
        static func allBundleIDs(in url: URL, fm: FileManager) -> Set<String> { [] }
        static func knownApplicationURLs(candidateBundleIDs: Set<String>) -> [URL] { [] }
        static func applicationBundleIdentifiers(in urls: [URL]) -> [(url: URL, bundleID: String)] { [] }
        static func exclusiveOwnedBundleIDs(in url: URL, candidates: Set<String>, knownApplicationIDs: [(url: URL, bundleID: String)]) -> Set<String> { [] }
        static func trashMoveIsCurrent(_ move: UninstallerSupport.TrashMove) -> Bool { false }
        static func signingIdentity(in url: URL, requireValidSignature: Bool) -> (teamIDs: Set<String>, groupIDs: Set<String>) { ([], []) }
        static func exclusiveGroupIDs(_ ids: Set<String>, selectedURL: URL, knownApplications: [URL]) -> Set<String> { [] }
        static var collects = 0
        static func collect(appURL: URL, primaryBundleID: String, exclusiveBundleIDs: Set<String>, teamIDs: Set<String>, exclusiveGroupIDs: Set<String>, cancellation: UninstallerSupport.ScanCancellation) -> [Leftover] {
            collects += 1
            return [Leftover(url: appURL)]
        }
        func removeSelected() { if !items.isEmpty { phase = .removing } }
        var completedRemovals: [String] = []
        func finishRemovalAfterHomebrew(package: Package) { completedRemovals.append(package.id) }
    }
    enum Feature {
        case uninstaller
        static var available = true
        var isAvailable: Bool { Self.available }
    }
    final class Preferences {
        static let standard = Preferences()
        var enabled = true
        func bool(forKey: String) -> Bool { enabled }
    }
    final class Localization {
        static let shared = Localization()
        let s = Text()
        struct Text {
            let uninstallerRemoving = "Removing"
            let uninstallerSelectionUnavailable = "Unavailable"
            let uninstallerConfirmationExpired = "Expired"
        }
    }
    enum Permission {
        enum Target { case finder }
        enum Status { case granted, undetermined, denied }
        static var status: Status = .undetermined
        static func automationStatus(for target: Target) -> Status { status }
    }
    enum Script {
        static var requests = 0
        static var reads = 0
        static func consentToAutomate(bundleID: String) -> Bool {
            requests += 1
            return Permission.status == .granted
        }
        static func run(_ source: String) -> (ok: Bool, output: String) {
            reads += 1
            return (true, "/Applications/Fixture.app\n")
        }
    }
    enum Finder {
        typealias Permissions = Permission
        typealias AppleScriptRunner = Script
        static let finderBundleID = "com.apple.finder"
    }
    class ServiceState {
        weak var searchedClipboardHistory: ClipboardPreviewContract.Service?
        var clipboardHistoryChanges: AnyCancellable?
        typealias AppUninstaller = Uninstaller
        typealias AppFeature = Feature
        typealias UserDefaults = Preferences
        typealias L10n = Localization
        var mode: Mode = .search
        var uninstallWarning: String?
        var uninstallFinderRequestID: UUID?
        var pendingHomebrewRemoval: Uninstaller.HomebrewRemovalConfirmation?
        var queryBeforeCompletion: String?
        var completedQuery: String?
        var savedQuery = ""
        var aliasWarning: String?
        var activeCategory: String?
        var isPeekingHome = false
        var cachedApps: [InstalledApps.InstalledApp] = []
        struct Entry { let uninstallAppURL: URL? }
        var uninstallSelectionEntries: [Entry] = []
        func rebuildRunningEntries() {}
        var submissions = 0
        func refreshResults() {}
        func refreshPanelLayout() {}
        func entry(withID: String) -> (id: String, other: Bool)? { nil }
        func leaveActions() { mode = .search }
        func endCapturingShortcut() {}
        func setCategory(_ value: String?) { activeCategory = value }
        func hide() { mode = .search }
        func runSelected() { submissions += 1 }
    }

    static func run(_ suite: TestSuite) {
        for status in [Permission.Status.undetermined, .denied] {
            Permission.status = status
            suite.expect(Finder.selectionURLs(requestPermission: false).isEmpty
                         && Script.requests == 0 && Script.reads == 0,
                         "passive Finder lookup never asks for missing consent")
        }
        Permission.status = .granted
        suite.expect(Finder.selectionURLs(requestPermission: false).count == 1
                     && Script.requests == 0 && Script.reads == 1,
                     "existing Finder permission allows the contextual selection")
        _ = Finder.selectionURLs(requestPermission: true)
        suite.expect(Script.requests == 1, "explicit Finder action is the consent boundary")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("uninstaller-flow-\(UUID())")
        defer {
            Queue.pending = []
            Brew.shared.callback = nil
            Brew.shared.operationStatus = nil
            Uninstaller.shared.phase = .empty
            Uninstaller.shared.reset()
            try? fm.removeItem(at: root)
        }
        do {
            func makeApp(_ name: String) throws -> URL {
                let url = root.appendingPathComponent(name + ".app", isDirectory: true)
                let contents = url.appendingPathComponent("Contents", isDirectory: true)
                try fm.createDirectory(at: contents, withIntermediateDirectories: true)
                let data = try PropertyListSerialization.data(fromPropertyList: [
                    "CFBundleIdentifier": "org.vorssaint.fixture.\(name)",
                    "CFBundlePackageType": "APPL", "CFBundleName": name,
                ], format: .xml, options: 0)
                try data.write(to: contents.appendingPathComponent("Info.plist"))
                return url
            }
            let a = try makeApp("First")
            let b = try makeApp("Second")
            let uninstaller = Uninstaller.shared
            let service = Service.shared
            let panel = UUID()
            func showPanel(_ visible: Bool) {
                uninstaller.presentations.update(panel, visible: visible, dismissSuccess: uninstaller.endHostedSession)
            }
            let history = ClipboardPreviewContract.Service()
            history.setEntries([ClipboardHistoryEntry(text: String(repeating: "x", count: 5000) + " previous")])
            _ = history.filteredEntries(matching: "previous", surface: .commandBar)
            service.searchedClipboardHistory = history
            var disconnected = false
            service.clipboardHistoryChanges = AnyCancellable { disconnected = true }
            service.query = "First"
            suite.expect(disconnected && service.searchedClipboardHistory == nil
                         && history.deferredSearchWork[.commandBar] == nil && history.filterCache[.commandBar] == nil,
                         "typing a new uninstall query cancels the previous command-bar clipboard search and disconnects its observer")
            service.beginUninstallReview(appURL: a, entryID: "a")
            suite.expect(service.mode == .uninstallReview(entryID: "a") && uninstaller.phase == .scanning,
                         "accepted selection opens its review")
            Queue.drain()
            let lateScan = Brew.shared.callback
            service.stepBack()
            lateScan?(.success(nil))
            suite.expect(uninstaller.phase == .empty && uninstaller.target == nil,
                         "canceling while scanning prevents its late result from returning")
            UninstallerState.collects = 0
            _ = uninstaller.select(appURL: a)
            uninstaller.reset()
            Queue.drain()
            suite.expect(UninstallerState.collects == 0 && uninstaller.phase == .empty,
                         "canceling a scan stops its background work instead of letting it run to the end")
            _ = uninstaller.select(appURL: a)
            Queue.drain()
            let canceledScan = Brew.shared.callback
            uninstaller.reset()
            _ = uninstaller.select(appURL: a)
            canceledScan?(.success(nil))
            suite.expect(uninstaller.phase == .scanning && uninstaller.items.isEmpty,
                         "a canceled scan cannot deliver into a new scan of the same app")
            uninstaller.reset()
            Queue.pending = []
            service.beginUninstallReview(appURL: a, entryID: "a")
            Queue.drain()
            Brew.shared.callback?(.success(nil))
            suite.expect(uninstaller.phase == .results && uninstaller.items.count == 1,
                         "current scan delivers the accepted app")
            suite.expect(uninstaller.canRemoveSelected, "a verified unmanaged app can be removed")
            // Homebrew is asked when the scan starts, so it may answer first.
            _ = uninstaller.select(appURL: a)
            Brew.shared.callback?(.success(nil))
            suite.expect(uninstaller.phase == .scanning && uninstaller.items.isEmpty,
                         "a Homebrew answer alone does not end the scan")
            Queue.drain()
            suite.expect(uninstaller.phase == .results && uninstaller.items.count == 1,
                         "the scan finishing after Homebrew answered delivers the results")
            _ = uninstaller.select(appURL: a)
            Queue.drain()
            Brew.shared.callback?(.failure(.unavailable))
            showPanel(true)
            showPanel(false)
            suite.expect(uninstaller.phase == .results && uninstaller.homebrewCheckFailed
                         && !uninstaller.canRemoveSelected && uninstaller.homebrewRemovalConfirmation == nil,
                         "failed Homebrew detection preserves review but authorizes neither removal route")
            service.confirmUninstallReview(entryID: "a")
            suite.expect(uninstaller.phase == .results && Brew.shared.uninstalled.isEmpty,
                         "Command Bar confirmation cannot bypass a failed Homebrew check")
            let failedScan = Brew.shared.callback
            uninstaller.retryHomebrewCheck()
            suite.expect(uninstaller.phase == .scanning && !uninstaller.canRemoveSelected,
                         "retry checks the same app again before enabling removal")
            Queue.drain()
            Brew.shared.callback?(.success(Package(id: "recovered")))
            failedScan?(.failure(.unavailable))
            suite.expect(uninstaller.canRemoveSelected && !uninstaller.homebrewCheckFailed
                         && uninstaller.homebrewRemovalConfirmation?.package.id == "recovered",
                         "a successful retry restores package confirmation and ignores late replies from the old scan")
            uninstaller.phase = .removing
            let originalItems = uninstaller.items
            service.stepBack()
            service.beginUninstallReview(appURL: b, entryID: "b")
            suite.expect(service.mode == .search && service.uninstallWarning == "Removing"
                         && uninstaller.target?.url == a && uninstaller.items == originalItems,
                         "choosing another app after leaving a removal preserves the active operation")
            uninstaller.reset()
            suite.expect(uninstaller.phase == .removing && uninstaller.target?.url == a,
                         "other surfaces cannot reset an active plain removal")
            uninstaller.setInclude(false, for: originalItems[0].id)
            suite.expect(uninstaller.items == originalItems, "an active removal keeps its captured selection")
            uninstaller.phase = .results
            uninstaller.homebrewPackage = Package(id: "first")
            Brew.shared.operationStatus = .init(action: .uninstall, package: Package(id: "first"), result: .running)
            let observation = Observation()
            uninstaller.homebrewRemovalObservation = AnyCancellable(observation.cancel)
            service.beginUninstallReview(appURL: b, entryID: "b")
            uninstaller.reset()
            suite.expect(!observation.canceled && uninstaller.target?.url == a && uninstaller.homebrewPackage?.id == "first",
                         "a new selection or reset cannot discard package cleanup in progress")
            Brew.shared.operationStatus = nil
            uninstaller.phase = .done(freed: 1, failed: [])
            uninstaller.reset()
            suite.expect(uninstaller.phase == .empty && observation.canceled,
                         "a finished operation can be dismissed normally")
            showPanel(true)
            _ = uninstaller.select(appURL: a, host: panel)
            Queue.drain()
            let oldReply = Brew.shared.callback
            uninstaller.cancelHostedScan(from: UUID())
            suite.expect(uninstaller.phase == .scanning, "a different panel cannot cancel this scan")
            uninstaller.cancelHostedScan(from: panel)
            showPanel(false)
            suite.expect(uninstaller.phase == .empty && uninstaller.target == nil,
                         "the panel close button cancels its own scan")
            service.beginUninstallReview(appURL: a, entryID: "a")
            showPanel(true)
            uninstaller.cancelHostedScan(from: panel)
            showPanel(false)
            Queue.drain()
            oldReply?(.success(nil))
            suite.expect(uninstaller.phase == .scanning && uninstaller.target?.url == a,
                         "a panel leaving cannot cancel a command bar scan")
            Brew.shared.callback?(.success(nil))
            uninstaller.setAllIncluded(false)
            showPanel(true)
            showPanel(false)
            suite.expect(uninstaller.phase == .results && uninstaller.target?.url == a
                         && uninstaller.items.count == 1 && uninstaller.bulkSelection == .none,
                         "closing the hosted uninstaller keeps the reviewed selection")
            uninstaller.phase = .done(freed: 1, failed: [])
            showPanel(true)
            showPanel(false)
            suite.expect(uninstaller.phase == .done(freed: 1, failed: []) && uninstaller.target?.url == a,
                         "the command bar keeps its target until it finishes its review")
            service.stepBack()
            showPanel(true)
            _ = uninstaller.select(appURL: a)
            Queue.drain()
            Brew.shared.callback?(.success(nil))
            uninstaller.phase = .removing
            showPanel(false)
            showPanel(true)
            suite.expect(uninstaller.phase == .removing && uninstaller.target?.url == a,
                         "closing the hosted uninstaller leaves a removal in progress alone")
            uninstaller.phase = .done(freed: 1, failed: [])
            showPanel(false)
            showPanel(true)
            suite.expect(uninstaller.phase == .empty && uninstaller.target == nil,
                         "the hosted uninstaller reopens on its start page after a finished removal")
            _ = uninstaller.select(appURL: b)
            Queue.drain()
            Brew.shared.callback?(.success(nil))
            let failures = uninstaller.items
            uninstaller.phase = .done(freed: 5, failed: failures)
            showPanel(false)
            showPanel(true)
            suite.expect(!failures.isEmpty && uninstaller.phase == .done(freed: 5, failed: failures)
                         && uninstaller.target?.url == b, "a partial uninstall keeps every failure and its target")
            showPanel(false)
            uninstaller.reset()
            service.beginUninstallReview(appURL: root.appendingPathComponent("Missing.app"), entryID: "missing")
            suite.expect(service.mode == .search && service.uninstallWarning == "Unavailable",
                         "a vanished application reports rejection without opening an empty review")
            let link = root.appendingPathComponent("Link.app")
            try fm.createSymbolicLink(at: link, withDestinationURL: b)
            suite.expect(!uninstaller.select(appURL: link), "a symlink cannot be accepted as a removable bundle")
            suite.expect(uninstaller.refusal == UninstallerSupport.RefusedApp(name: "Link", refusal: .link)
                         && uninstaller.phase == .empty && uninstaller.target == nil,
                         "a refused selection keeps the empty state and records why")
            uninstaller.reset()
            suite.expect(uninstaller.refusal == nil, "a reset drops the last refusal")
            suite.expect(!uninstaller.select(appURL: link) && uninstaller.refusal != nil,
                         "the symlink is refused again before another app is chosen")
            service.beginUninstallReview(appURL: b, entryID: "b")
            suite.expect(uninstaller.refusal == nil, "an accepted selection clears the last refusal")
            service.mode = .uninstallHomebrewConfirm(entryID: "b")
            service.uninstallFinderRequestID = UUID()
            service.query = "A new search"
            suite.expect(service.mode == .search && uninstaller.phase == .empty && service.query == "A new search",
                         "typing or pasting a new query leaves both uninstall steps and preserves that query")
            suite.expect(service.uninstallFinderRequestID == nil,
                         "new search cancels a pending explicit Finder action")
            for key in [kVK_Tab, kVK_Space, kVK_UpArrow, kVK_DownArrow] {
                suite.expect(!service.handleUninstallKey(key, searchFieldFocused: false),
                             "checklist key \(key) reaches the native control")
            }
            suite.expect(!service.handleUninstallKey(kVK_Return, searchFieldFocused: false)
                         && service.submissions == 0,
                         "Return on a focused control cannot submit removal instead")
            suite.expect(service.handleUninstallKey(kVK_Return, searchFieldFocused: true)
                         && service.submissions == 1,
                         "Return in the search field retains the review action")
            service.mode = .uninstallHomebrewConfirm(entryID: "b")
            suite.expect(service.handleUninstallKey(kVK_Escape, searchFieldFocused: false)
                         && service.mode == .uninstallReview(entryID: "b"),
                         "Escape cancels just the package confirmation")
            service.mode = .search
            Preferences.standard.enabled = false
            service.beginUninstallReview(appURL: b, entryID: "b")
            suite.expect(service.mode == .search, "disabling the toggle rejects a previously offered row")
            Preferences.standard.enabled = true
            Feature.available = false
            service.beginUninstallReview(appURL: b, entryID: "b")
            suite.expect(service.mode == .search, "uninstalling the feature rejects a previously offered row")
            Feature.available = true
            uninstaller.reset()
            _ = uninstaller.select(appURL: a)
            Queue.drain()
            Brew.shared.callback?(.success(Package(id: "first")))
            if let confirmation = uninstaller.homebrewRemovalConfirmation, let app = uninstaller.items.first {
                uninstaller.setInclude(false, for: app.id)
                uninstaller.removeSelectedWithHomebrew(confirmation: confirmation)
                uninstaller.setInclude(true, for: app.id)
                uninstaller.homebrewPackage = Package(id: "second")
                uninstaller.removeSelectedWithHomebrew(confirmation: confirmation)
                uninstaller.homebrewPackage = Package(id: "first")
                let shownTarget = uninstaller.target
                uninstaller.target = Target(name: "Second", bundleID: nil, url: b, icon: NSImage())
                uninstaller.removeSelectedWithHomebrew(confirmation: confirmation)
                uninstaller.target = shownTarget
                suite.expect(Brew.shared.uninstalled.isEmpty && HUD.messages.count == 3,
                             "a Homebrew confirmation for other rows, another package or another app runs nothing, found \(Brew.shared.uninstalled)")
                let previous = Brew.Status(action: .uninstall, package: confirmation.package, result: .succeeded)
                Brew.shared.operationStatus = previous
                Brew.shared.canStart = false
                uninstaller.removeSelectedWithHomebrew(confirmation: confirmation)
                suite.expect(uninstaller.homebrewRemovalObservation == nil && uninstaller.completedRemovals.isEmpty
                             && Brew.shared.operationStatus?.result == .succeeded,
                             "an unavailable command preserves the previous run without acting on its completion")
                Brew.shared.canStart = true
                let reviewed = uninstaller.items
                for result in [Brew.Status.Result.failed, .needsTerminal, .cancelled] {
                    uninstaller.removeSelectedWithHomebrew(confirmation: confirmation)
                    showPanel(true)
                    showPanel(false)
                    suite.expect(uninstaller.isRemovingWithHomebrew && uninstaller.items == reviewed,
                                 "a hosted close leaves the active package removal alone")
                    Brew.shared.operation = nil
                    Brew.shared.operationStatus = .init(action: .uninstall, package: confirmation.package, result: result)
                    showPanel(true)
                    showPanel(false)
                    suite.expect(uninstaller.phase == .results && uninstaller.items == reviewed
                                 && uninstaller.target?.url == a && uninstaller.completedRemovals.isEmpty
                                 && Brew.shared.operationStatus?.result == result,
                                 "a failed or cancelled Homebrew command keeps the status and selected rows")
                }
                Brew.shared.uninstalled = []
                uninstaller.removeSelectedWithHomebrew(confirmation: confirmation)
                suite.expect(Brew.shared.uninstalled == ["first"] && uninstaller.completedRemovals.isEmpty,
                             "confirming the same package again starts a fresh removal")
                Brew.shared.operation = nil
                Brew.shared.operationStatus = previous
                suite.expect(uninstaller.completedRemovals == ["first"] && uninstaller.homebrewRemovalObservation == nil,
                             "only the new completion finishes the removal")
            } else {
                suite.expect(false, "a Homebrew-managed app offers a package confirmation")
            }
            service.cachedApps = [a, b].map {
                InstalledApps.InstalledApp(id: $0.path, name: $0.lastPathComponent,
                                          bundleID: nil, url: $0, isSystem: false)
            }
            service.uninstallSelectionEntries = [ServiceState.Entry(uninstallAppURL: b)]
            _ = uninstaller.select(appURL: b)
            uninstaller.phase = .done(freed: 0, failed: [Leftover(url: b)])
            service.finishUninstallReview()
            suite.expect(service.cachedApps.count == 2 && service.uninstallSelectionEntries.count == 1,
                         "failed removals keep the still-installed app in both lists")
            _ = uninstaller.select(appURL: b)
            try fm.removeItem(at: b)
            uninstaller.phase = .done(freed: 1, failed: [])
            service.finishUninstallReview()
            suite.expect(service.cachedApps.map(\.url) == [a] && service.uninstallSelectionEntries.isEmpty,
                         "a confirmed removal disappears from the browse list and Finder shortcut")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.uninstallerCommandBarEnabled] as? Bool == false,
                         "the integration starts off")
            suite.expect(SettingsBackupSupport.exportKeys().contains(DefaultsKey.uninstallerCommandBarEnabled),
                         "backup includes the command-bar preference")
            suite.expect(Defaults.registeredDefaults[DefaultsKey.uninstallerWatchesTrash] as? Bool == false
                            && SettingsBackupSupport.exportKeys().contains(DefaultsKey.uninstallerWatchesTrash),
                         "the Trash cleanup offer starts off and travels with settings backup")

            // Hidden home folders (#3885): an app keeps data in `~/.acme-app`
            // and `~/.local/state/acme`, while credentials, shell files, the
            // shared Unix roots and unrelated dot folders stay out of the scan.
            let hiddenHome = root.appendingPathComponent("hidden-home", isDirectory: true)
            for folder in [".acme-app", ".ssh", ".gnupg", ".Trash", ".local/state/acme",
                           ".dotfiles-backup"] {
                try fm.createDirectory(at: hiddenHome.appendingPathComponent(folder, isDirectory: true),
                                       withIntermediateDirectories: true)
            }
            try "export PATH=/usr/bin\n".write(to: hiddenHome.appendingPathComponent(".zshrc"),
                                               atomically: true, encoding: .utf8)
            try "saved\n".write(to: hiddenHome.appendingPathComponent(".dotfiles-backup/com.acme.app.plist"),
                                atomically: true, encoding: .utf8)
            let acme = UninstallerSupport.identity(primaryBundleID: "com.acme.app",
                                                  bundleIDs: ["com.acme.app"],
                                                  displayNames: ["Acme App"])
            let hiddenFolders = UninstallerSupport.hiddenHomeFolders(home: hiddenHome).map(\.lastPathComponent)
            suite.expect(hiddenFolders == [".acme-app", ".dotfiles-backup"],
                         "hidden home enumeration keeps only third-party folders, found \(hiddenFolders)")
            suite.expect(UninstallerSupport.hiddenHomeFolderMatch(".acme-app", identity: acme) != nil,
                         "an app's own hidden folder follows from its exact name")
            for denied in [".ssh", ".gnupg", ".Trash", ".local", ".zshrc"] {
                suite.expect(UninstallerSupport.hiddenHomeFolderMatch(denied, identity: acme) == nil,
                             "\(denied) is never offered as app data")
            }
            let folders = UninstallerSupport.searchFolders(home: hiddenHome,
                                                           darwinCache: nil, darwinTemp: nil,
                                                           identity: acme)
            let hiddenHomePath = hiddenHome.standardizedFileURL.path
            suite.expect(folders.contains { $0.url.standardizedFileURL.path == hiddenHomePath + "/.acme-app" },
                         "an app's hidden folder is scanned as a root of its own")
            suite.expect(!folders.contains { $0.url.standardizedFileURL.path == hiddenHomePath + "/.dotfiles-backup" },
                         "an unrelated hidden folder and its children stay outside the scan")
            let stateRoot = hiddenHomePath + "/.local/state"
            if let state = folders.first(where: { $0.url.standardizedFileURL.path == stateRoot }) {
                let stateApp = UninstallerSupport.identity(primaryBundleID: "com.acme.state",
                                                           bundleIDs: ["com.acme.state"],
                                                           displayNames: ["Acme"])
                let hits = UninstallerSupport.leftoverHitRecords(
                    listings: [UninstallerSupport.DirListing(name: "acme", children: [])],
                    identity: state.allowsNameMatches
                        ? stateApp : UninstallerSupport.technicalIdentity(stateApp),
                    extraChildDepth: 0)
                suite.expect(hits.first?.path == "acme",
                             "XDG state leftovers are found, hits \(hits.map(\.path))")
            } else {
                suite.expect(false, "XDG state is scanned")
            }
            // A folder named for another version keeps the actual identity:
            // the version-stripped name and the identifier's last component
            // would otherwise claim it, and a display name alone is unchecked.
            let versioned = UninstallerSupport.identity(primaryBundleID: "com.acme.acmeapp",
                                                        bundleIDs: ["com.acme.acmeapp"],
                                                        displayNames: ["Acme App 2"])
            suite.expect(versioned.nameTokens.contains("acmeapp")
                         && !versioned.fullNameTokens.contains("acmeapp"),
                         "broader name tokens are not whole-folder identity")
            suite.expect(UninstallerSupport.hiddenHomeFolderMatch(".acmeapp", identity: versioned) == nil,
                         "another version's folder is not matched by the version-stripped name")
            let nameOnly = UninstallerSupport.hiddenHomeFolderMatch(".acmeapp2", identity: versioned)
            suite.expect(nameOnly == UninstallerSupport.HiddenHomeMatch(bundleID: nil, groupID: nil)
                         && nameOnly?.confidence == .related,
                         "a display-name-only folder isn't preselected without ownership")
            let exactFolder = UninstallerSupport.hiddenHomeFolderMatch(".com.acme.acmeapp", identity: versioned)
            suite.expect(exactFolder == UninstallerSupport.HiddenHomeMatch(bundleID: "com.acme.acmeapp", groupID: nil)
                         && exactFolder?.confidence == .exact,
                         "the full bundle identifier is exact and keeps its owner")
            let grouped = UninstallerSupport.identity(
                bundleIDs: [], displayNames: [], groupIDs: ["group.com.acme.acmeapp"])
            let groupFolder = UninstallerSupport.hiddenHomeFolderMatch(".group.com.acme.acmeapp",
                                                                       identity: grouped)
            suite.expect(groupFolder == UninstallerSupport.HiddenHomeMatch(
                             bundleID: nil, groupID: "group.com.acme.acmeapp")
                         && groupFolder?.confidence == .exact,
                         "a signed group identifier is exact ownership for its own folder")

        } catch {
            suite.expect(false, "uninstaller fixture failed: \(error)")
        }
    }
}
