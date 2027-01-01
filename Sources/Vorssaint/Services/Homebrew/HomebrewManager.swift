// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Darwin
import Foundation

final class HomebrewManager: ObservableObject {
    static let shared = HomebrewManager()

    @Published private(set) var brewPath: String?
    @Published private(set) var installed: [HomebrewPackage] = []
    @Published private(set) var searchResults: [HomebrewPackage] = []
    @Published private(set) var selectedPackage: HomebrewPackage?
    @Published private(set) var isLoadingInstalled = false
    @Published private(set) var isLoadingOutdated = false
    @Published private(set) var isSearching = false
    @Published private(set) var isLoadingPopularity = false
    @Published private(set) var isLoadingDetails = false
    @Published private(set) var operation: HomebrewOperation?
    @Published private(set) var automaticLog = ""
    @Published private(set) var operationStatus: HomebrewOperationStatus?
    @Published private(set) var log = ""
    @Published private(set) var errorMessage: String?
    @Published private(set) var terminalFallbackCommand: String?
    /// A third-party tap Homebrew refused to load until the user trusts it,
    /// with the interrupted work retried right after the one-click trust.
    @Published private(set) var untrustedTap: String?
    @Published private(set) var isTrustingTap = false
    private var untrustedTapRetry: (() -> Void)?
    @Published private(set) var didOpenInstaller = false
    @Published private(set) var isShellConfigured = true
    @Published private(set) var shellConfigProfilePath: String?
    @Published private(set) var didOpenShellConfig = false
    @Published private(set) var outdatedPackagesByID: [String: HomebrewPackageUpdate] = [:]

    private let workQueue = DispatchQueue(label: "com.vorssaint.homebrew", qos: .userInitiated)
    private var searchGeneration = 0
    private var detailsGeneration = 0
    private var outdatedGeneration = 0
    private var currentSearchKind: HomebrewPackageKind?
    private var popularityCache: [HomebrewPackageKind: PopularityCacheEntry] = [:]
    private var popularityLoads: Set<HomebrewPackageKind> = []
    private var activeProcess: Process?
    private var cancelRequested = false
    private var automaticCancellation: BoundedProcessCancellation?
    private let automaticWork = DispatchGroup()
    private let defaults: UserDefaults
    @Published private(set) var adminUpdateIDs: Set<String> {
        didSet {
            if oldValue != adminUpdateIDs {
                defaults.set(adminUpdateIDs.sorted(), forKey: DefaultsKey.homebrewAutoAdminIDs)
            }
        }
    }
    private var ownershipLoads: [String: [(Result<HomebrewPackage?, HomebrewOwnershipError>) -> Void]] = [:]
    private var completedOperationCleanup: DispatchWorkItem?
    private var dismissedStatus: HomebrewOperationStatus?
    private let detectBrewPath: () -> String?
    private let processForCommand: (HomebrewCommand) -> Process
    private let scheduleCleanup: (TimeInterval, DispatchWorkItem) -> Void
    private lazy var analyticsSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 6
        configuration.timeoutIntervalForResource = 8
        return URLSession(configuration: configuration)
    }()

    var isBusy: Bool {
        isLoadingInstalled || isSearching || isLoadingDetails || operation != nil
    }

    var outdatedCount: Int {
        outdatedPackagesByID.count
    }

    var operationOutput: HomebrewOperationOutput? {
        if let operationStatus { return .status(operationStatus) }
        guard let dismissedStatus, !log.isEmpty else { return nil }
        return .lastLog(dismissedStatus)
    }

    // The checklist already shows a matching status card. Its last run must
    // also be reachable from the completion screen or after changing targets.
    func uninstallerLastLog(showingPackageID: String?) -> HomebrewOperationStatus? {
        guard let status = operationStatus ?? dismissedStatus,
              status.fromUninstaller, !status.isActive,
              operationStatus == nil || status.package?.id != showingPackageID,
              !log.isEmpty || status.result == .failed || status.result == .needsTerminal else { return nil }
        return status
    }

    private convenience init() {
        self.init(detectBrewPath: {
            HomebrewCommandBuilder.candidatePaths.first { FileManager.default.isExecutableFile(atPath: $0) }
        }, processForCommand: HomebrewManager.makeProcess, scheduleCleanup: { delay, item in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
        })
    }

    init(detectBrewPath: @escaping () -> String?,
         processForCommand: @escaping (HomebrewCommand) -> Process,
         scheduleCleanup: @escaping (TimeInterval, DispatchWorkItem) -> Void,
         defaults: UserDefaults = .standard) {
        self.defaults = defaults
        adminUpdateIDs = Set(defaults.stringArray(forKey: DefaultsKey.homebrewAutoAdminIDs) ?? [])
        self.detectBrewPath = detectBrewPath
        self.processForCommand = processForCommand
        self.scheduleCleanup = scheduleCleanup
        brewPath = detectBrewPath()
    }

    /// - Parameter clearingError: pass `false` when refreshing straight after a
    ///   failed operation, so the reason that operation gave is still on screen
    ///   while the fresh state loads.
    func refreshInstalled(clearingError: Bool = true) {
        guard let brewPath = detectBrewPath() else {
            self.brewPath = nil
            installed = []
            searchResults = []
            selectedPackage = nil
            outdatedGeneration += 1
            outdatedPackagesByID = [:]
            isLoadingOutdated = false
            if clearingError { errorMessage = nil }
            isShellConfigured = true
            shellConfigProfilePath = nil
            didOpenShellConfig = false
            return
        }
        self.brewPath = brewPath
        updateShellConfigStatus(brewPath: brewPath)
        isLoadingInstalled = true
        if clearingError { errorMessage = nil }
        clearUntrustedTap()
        let command = HomebrewCommandBuilder.installed(brewPath: brewPath)
        run(command) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingInstalled = false
                guard status == 0 else {
                    if let tap = HomebrewCommandBuilder.untrustedTapName(fromOutput: output) {
                        self.presentUntrustedTap(tap) { [weak self] in self?.refreshInstalled() }
                    } else {
                        self.errorMessage = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    self.outdatedGeneration += 1
                    self.outdatedPackagesByID = [:]
                    self.isLoadingOutdated = false
                    return
                }
                do {
                    self.applyInstalled(try HomebrewParser.parseInstalledPackages(output))
                    self.didOpenInstaller = false
                    self.refreshOutdated(brewPath: brewPath)
                } catch {
                    self.errorMessage = error.localizedDescription
                    self.outdatedGeneration += 1
                    self.outdatedPackagesByID = [:]
                    self.isLoadingOutdated = false
                }
            }
        }
    }

    func search(query: String, kind: HomebrewPackageKind) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            return
        }
        guard let brewPath = brewPath ?? detectBrewPath() else {
            self.brewPath = nil
            searchResults = []
            return
        }
        self.brewPath = brewPath
        searchGeneration += 1
        let generation = searchGeneration
        currentSearchKind = kind
        isSearching = true
        errorMessage = nil
        let command = HomebrewCommandBuilder.search(brewPath: brewPath, kind: kind, query: trimmed)
        run(command) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self, generation == self.searchGeneration else { return }
                self.isSearching = false
                if status == 0 {
                    let packages = HomebrewParser.parseSearchOutput(output,
                                                                    kind: kind,
                                                                    installed: self.installed)
                    self.searchResults = self.packagesEnriched(packages, kind: kind)
                    if !packages.isEmpty {
                        self.loadPopularityIfNeeded(kind: kind)
                    }
                } else if output.localizedCaseInsensitiveContains("No formulae or casks found") {
                    self.searchResults = []
                } else {
                    self.searchResults = []
                    self.errorMessage = output.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
    }

    func select(_ package: HomebrewPackage) {
        selectedPackage = package
        guard let brewPath = brewPath ?? detectBrewPath() else { return }
        detailsGeneration += 1
        let generation = detailsGeneration
        isLoadingDetails = true
        errorMessage = nil
        let command = HomebrewCommandBuilder.details(brewPath: brewPath, package: package)
        run(command) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self, generation == self.detailsGeneration else { return }
                self.isLoadingDetails = false
                guard status == 0 else {
                    if let tap = HomebrewCommandBuilder.untrustedTapName(fromOutput: output) {
                        self.presentUntrustedTap(tap) { [weak self] in self?.select(package) }
                    } else {
                        self.errorMessage = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    return
                }
                do {
                    if let detail = try HomebrewParser.parseInfoCommandOutput(output).first {
                        self.selectedPackage = self.packageEnriched(detail)
                    }
                } catch {
                    self.errorMessage = error.localizedDescription
                }
            }
        }
    }

    func clearSelection() {
        detailsGeneration += 1
        selectedPackage = nil
        isLoadingDetails = false
    }

    func install(_ package: HomebrewPackage) {
        perform(.install, package: package)
    }

    func uninstall(_ package: HomebrewPackage, fromUninstaller: Bool = false) {
        perform(.uninstall, package: package, fromUninstaller: fromUninstaller)
    }

    /// Removal needs a fresh inventory: an app may have just been installed
    /// outside Vorssaint. Concurrent requests for the same path share one read.
    /// A failed read must never be mistaken for an unmanaged app.
    func packageManagingApplication(at url: URL,
                                    completion: @escaping (Result<HomebrewPackage?, HomebrewOwnershipError>) -> Void) {
        let path = url.standardizedFileURL.path
        if ownershipLoads[path] != nil {
            ownershipLoads[path]?.append(completion)
            return
        }
        ownershipLoads[path] = [completion]
        guard let brewPath = brewPath ?? detectBrewPath() else {
            finishOwnershipLoad(path: path, result: .success(nil))
            return
        }
        self.brewPath = brewPath
        run(HomebrewCommandBuilder.installed(brewPath: brewPath)) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self else { return }
                guard status == 0,
                      let records = try? HomebrewParser.parseInstalledCaskRecords(output) else {
                    self.finishOwnershipLoad(path: path, result: .failure(.unavailable))
                    return
                }
                let result = HomebrewOwnershipSupport.packageManagingApplication(
                    atPath: path,
                    installed: records
                )
                self.finishOwnershipLoad(path: path, result: result)
            }
        }
    }

    func upgrade(_ package: HomebrewPackage) {
        perform(.upgrade, package: package)
    }

    func upgradeAll() {
        perform(.upgradeAll, package: nil)
    }

    /// Upgrades exactly the casks asked for, through the same single
    /// operation lane as every other Homebrew action, so the app never runs
    /// two package commands at once. Used by the app update list, where the
    /// person picks which apps to update.
    func upgradeCasks(_ tokens: [String]) {
        guard operation == nil,
              let brewPath = brewPath ?? detectBrewPath(),
              let command = HomebrewCommandBuilder.upgradeCasks(brewPath: brewPath, tokens: tokens) else {
            return
        }
        perform(.upgradeAll, package: nil, command: command)
    }

    func updateHomebrew() {
        perform(.updateHomebrew, package: nil)
    }

    func cancelOperation() {
        guard operation != nil else { return }
        cancelRequested = true
        if let automaticCancellation {
            automaticCancellation.cancel()
        } else if let activeProcess {
            Self.stop(activeProcess)
        }
        appendLog("\nCancelled.\n")
    }

    func clearLog() {
        automaticLog = ""
        completedOperationCleanup?.cancel()
        completedOperationCleanup = nil
        dismissedStatus = nil
        log = ""
        terminalFallbackCommand = nil
        if operation == nil {
            if operationStatus?.result == .failed, errorMessage == operationStatus?.lastActivity {
                errorMessage = nil
            }
            operationStatus = nil
        }
    }

    func openTerminalFallback() {
        guard let command = terminalFallbackCommand else { return }
        openTerminal(command: command)
    }

    func openHomebrewInstaller() {
        errorMessage = nil
        openTerminal(command: HomebrewCommandBuilder.installerCommand) { [weak self] in
            self?.didOpenInstaller = true
        }
    }

    func openShellConfiguration() {
        guard let brewPath = brewPath ?? detectBrewPath() else { return }
        self.brewPath = brewPath
        errorMessage = nil
        let command = HomebrewCommandBuilder.shellConfigCommand(brewPath: brewPath)
        openTerminal(command: command) { [weak self] in
            self?.didOpenShellConfig = true
        }
    }

    func refreshShellConfigurationStatus() {
        guard let brewPath = brewPath ?? detectBrewPath() else {
            isShellConfigured = true
            shellConfigProfilePath = nil
            didOpenShellConfig = false
            return
        }
        updateShellConfigStatus(brewPath: brewPath)
    }

    /// Opens the command in the person's own terminal (see
    /// `HomebrewTerminalScript`), with no Automation consent involved;
    /// `opened` runs on the main thread once macOS has handed it over.
    private func openTerminal(command: String, opened: (() -> Void)? = nil) {
        let script: URL
        do {
            script = try HomebrewTerminalScript.write(command: command)
        } catch {
            errorMessage = error.localizedDescription
            return
        }
        NSWorkspace.shared.open(script, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            DispatchQueue.main.async {
                guard let error else {
                    opened?()
                    return
                }
                // Nothing ran the script, so nothing deleted it; a file that is
                // already gone needs no report.
                try? FileManager.default.removeItem(at: script)
                self?.errorMessage = error.localizedDescription
            }
        }
    }

    private func beginOperation(_ action: HomebrewOperation.Action, package: HomebrewPackage?,
                                fromUninstaller: Bool = false, automatic: Bool = false) {
        dismissedStatus = nil
        operation = HomebrewOperation(action: action, package: package)
        operationStatus = HomebrewOperationStatus(action: action,
                                                  package: package,
                                                  phase: initialPhase(for: action),
                                                  result: .running,
                                                  progressFraction: nil,
                                                  startedAt: Date(),
                                                  finishedAt: nil,
                                                  lastActivity: nil,
                                                  fromUninstaller: fromUninstaller,
                                                  isAutomatic: automatic)
        terminalFallbackCommand = nil
        errorMessage = nil
        clearUntrustedTap()
        cancelRequested = false
        completedOperationCleanup?.cancel()
        completedOperationCleanup = nil
        log = ""
    }

    var canStartAutomaticUpdate: Bool {
        !isBusy && !isLoadingOutdated && !isTrustingTap && untrustedTap == nil
    }

    /// Synchronously reserve the same slot as perform() before dispatching
    /// the first child. A busy scheduler retries without replacing the log.
    func startAutomaticUpdate(_ settings: HomebrewAutoUpdateSettings,
                              completion: @escaping (HomebrewRunSummary) -> Void) -> Bool {
        guard canStartAutomaticUpdate else { return false }
        if settings.mode == .customSelection && settings.selectedIDs.isEmpty { return true }
        beginOperation(.upgradeAll, package: nil, automatic: true)
        automaticCancellation = BoundedProcessCancellation(terminateGroup: true)
        brewPath = detectBrewPath()
        Task { @MainActor in
            var summary = HomebrewRunSummary(result: .failed)
            if let path = self.brewPath {
                summary = await self.runAutomaticBatch(path: path, settings: settings)
            } else {
                self.appendLog("Homebrew executable not found.\n")
            }
            if self.cancelRequested { summary.result = .cancelled }
            self.automaticLog = self.log
            self.automaticCancellation = nil
            self.cancelRequested = false
            self.operation = nil
            self.markOperationComplete(result: summary.result, phase: .finalizing,
                                       activity: summary.counts(FeatureStrings.homebrewAutoUpdate(L10n.shared.language)))
            completion(summary)
        }
        return true
    }

    func cancelAutomaticUpdate() {
        if automaticCancellation != nil && !cancelRequested { cancelOperation() }
    }

    var automaticUpdateCancelled: Bool { cancelRequested }
    var hasAutomaticUpdate: Bool { automaticCancellation != nil }

    /// The main queue can be suspended by AppKit's modal quit loop. Wait only
    /// for the worker and its process group, never for a main-actor continuation.
    func finishAutomaticWorkBeforeTermination(_ completion: @escaping () -> Void) {
        guard hasAutomaticUpdate else { completion(); return }
        automaticWork.notify(queue: .global(qos: .userInitiated)) {
            RunLoop.main.perform(inModes: [.default, .modalPanel]) { completion() }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
    }

    func recordAdminSkip(_ package: HomebrewPackage) {
        adminUpdateIDs.insert(package.id)
        appendLog("\nSkipped \(package.name): Requires Manual Update (Admin).\n")
    }

    func applyInstalled(_ packages: [HomebrewPackage]) {
        installed = packages.map(packageEnriched)
        searchResults = HomebrewSearchResults.reconciled(searchResults, installed: installed)
        if let selected = selectedPackage {
            selectedPackage = installed.first { $0.id == selected.id } ?? packageEnriched(selected)
        }
    }

    func applyUpdates(_ updates: [String: HomebrewPackageUpdate]) {
        adminUpdateIDs.formIntersection(updates.keys)
        outdatedPackagesByID = updates
    }

    @MainActor
    func automaticCommand(_ command: HomebrewCommand, reading: Bool = false) async -> (status: Int32, output: String) {
        guard !cancelRequested, let cancellation = automaticCancellation else { return (-1, "") }
        appendLog("\n$ brew " + command.arguments.joined(separator: " ") + "\n")
        operationStatus?.progressFraction = nil
        operationStatus?.phase = reading ? .refreshing : .preparing
        let result: (Int32, String) = await withCheckedContinuation { continuation in
            runStreaming(command, cancellation: cancellation, reading: reading) { status, output in
                continuation.resume(returning: (status, output))
            }
        }
        if result.0 != 0 && !cancelRequested {
            let reason = HomebrewProgressParser.visibleError(from: result.1)
            appendLog("\nCommand failed (\(result.0)). \(reason)\n")
        }
        return result
    }

    private func perform(_ action: HomebrewOperation.Action,
                         package: HomebrewPackage?,
                         command commandOverride: HomebrewCommand? = nil,
                         fromUninstaller: Bool = false) {
        guard operation == nil else { return }
        guard let brewPath = brewPath ?? detectBrewPath() else { return }
        guard let command = commandOverride
                ?? standardCommand(for: action, package: package, brewPath: brewPath) else { return }
        beginOperation(action, package: package, fromUninstaller: fromUninstaller)
        runStreaming(command) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self else { return }
                self.activeProcess = nil
                self.operation = nil
                // A pipe read may end midway through a UTF-8 scalar. The
                // complete stream and errors that prevented launch arrive here.
                self.log = HomebrewOperationOutput.retainedText(output)
                if self.cancelRequested { self.appendLog("\nCancelled.\n") }
                if status == 0 {
                    if let package, action == .upgrade || action == .uninstall {
                        self.adminUpdateIDs.remove(package.id)
                    }
                    self.markOperationComplete(result: .succeeded,
                                               phase: .refreshing,
                                               activity: nil)
                    if action.clearsSelectionOnSuccess {
                        if self.selectedPackage?.id == package?.id {
                            self.clearSelection()
                        }
                    }
                    self.refreshInstalled()
                    if !action.clearsSelectionOnSuccess, let package {
                        self.select(package)
                    }
                } else if self.cancelRequested {
                    self.markOperationComplete(result: .cancelled,
                                               phase: self.operationStatus?.phase ?? .finalizing,
                                               activity: nil)
                    self.refreshInstalled(clearingError: false)
                } else if HomebrewCommandBuilder.needsTerminalFallback(output: output)
                            || (package?.kind == .cask && action == .upgrade && Self.isAdminFailure(output)) {
                    self.terminalFallbackCommand = HomebrewCommandBuilder.shellCommand(command)
                    self.markOperationComplete(result: .needsTerminal,
                                               phase: self.operationStatus?.phase ?? .finalizing,
                                               activity: HomebrewProgressParser.visibleError(from: output))
                    // Same partly-done case: `upgrade` moves the formulae, then a
                    // cask asks for a password and brew stops there.
                    self.refreshInstalled(clearingError: false)
                } else if let tap = HomebrewCommandBuilder.untrustedTapName(fromOutput: output) {
                    self.presentUntrustedTap(tap) { [weak self] in
                        self?.perform(action, package: package, command: commandOverride, fromUninstaller: fromUninstaller)
                    }
                    self.markOperationComplete(result: .failed,
                                               phase: self.operationStatus?.phase ?? .finalizing,
                                               activity: nil)
                    // No refresh here: `refreshInstalled` calls `clearUntrustedTap()`,
                    // which would drop the prompt and retry closure just installed.
                } else {
                    let message = HomebrewProgressParser.visibleError(from: output)
                    let reason = message.isEmpty ? output.trimmingCharacters(in: .whitespacesAndNewlines) : message
                    self.errorMessage = HomebrewOperationOutput.retainedText(reason)
                    self.markOperationComplete(result: .failed,
                                               phase: self.operationStatus?.phase ?? .finalizing,
                                               activity: self.errorMessage)
                    // brew reports a run as failed when it could not do all of it,
                    // not only when it did none of it: one disabled package makes
                    // `upgrade` skip that one, upgrade the rest and still exit
                    // non-zero. Re-read regardless, or the panel keeps showing the
                    // versions from before a run that moved most of them.
                    self.refreshInstalled(clearingError: false)
                }
                self.cancelRequested = false
            }
        }
    }

    private func finishOwnershipLoad(path: String, result: Result<HomebrewPackage?, HomebrewOwnershipError>) {
        let completions = ownershipLoads.removeValue(forKey: path) ?? []
        completions.forEach { $0(result) }
    }

    private func standardCommand(for action: HomebrewOperation.Action,
                                 package: HomebrewPackage?,
                                 brewPath: String) -> HomebrewCommand? {
        switch action {
        case .install, .uninstall, .upgrade:
            guard let package,
                  HomebrewCommandBuilder.isValidToken(package.name) else { return nil }
            switch action {
            case .install: return HomebrewCommandBuilder.install(brewPath: brewPath, package: package)
            case .uninstall: return HomebrewCommandBuilder.uninstall(brewPath: brewPath, package: package)
            default: return HomebrewCommandBuilder.upgrade(brewPath: brewPath, package: package)
            }
        case .upgradeAll:
            return HomebrewCommandBuilder.upgradeAll(brewPath: brewPath)
        case .updateHomebrew:
            return HomebrewCommandBuilder.update(brewPath: brewPath)
        }
    }

    private func receiveOutput(_ chunk: String, startedAt: Date?) {
        guard var status = operationStatus, status.isActive, status.startedAt == startedAt else { return }
        appendLog(chunk)
        if let phase = HomebrewProgressParser.phase(in: chunk, action: status.action) {
            status.phase = phase
        }
        if let progress = HomebrewProgressParser.progressFraction(in: chunk) {
            status.progressFraction = progress
        }
        if let activity = HomebrewProgressParser.activity(in: chunk) {
            status.lastActivity = HomebrewOperationOutput.retainedText(activity)
        }
        operationStatus = status
    }

    private func initialPhase(for action: HomebrewOperation.Action) -> HomebrewOperationPhase {
        switch action {
        case .install, .upgrade, .upgradeAll, .updateHomebrew:
            return .preparing
        case .uninstall:
            return .uninstalling
        }
    }

    private func updateShellConfigStatus(brewPath: String) {
        let expectedLine = HomebrewCommandBuilder.shellEnvLine(brewPath: brewPath)
        let primaryPath = HomebrewCommandBuilder.shellProfilePath()
        let paths = HomebrewCommandBuilder.shellProfilePathsToCheck()
        shellConfigProfilePath = primaryPath
        isShellConfigured = paths.contains { path in
            guard let contents = try? String(contentsOfFile: path) else { return false }
            return contents.contains(expectedLine)
        }
        if isShellConfigured {
            didOpenShellConfig = false
        }
    }

    private func markOperationComplete(result: HomebrewOperationResult,
                                       phase: HomebrewOperationPhase,
                                       activity: String?) {
        guard var status = operationStatus else { return }
        status.result = result
        status.phase = phase
        status.finishedAt = Date()
        if result == .succeeded {
            status.progressFraction = 1
        }
        if let activity, !activity.isEmpty {
            status.lastActivity = HomebrewOperationOutput.retainedText(activity)
        }
        operationStatus = status
        scheduleCompletedOperationCleanup(result: result,
                                          targetID: status.targetID,
                                          finishedAt: status.finishedAt)
    }

    private func loadPopularityIfNeeded(kind: HomebrewPackageKind) {
        if popularityCache[kind]?.isFresh == true {
            applyPopularityToCurrentSearch(kind: kind)
            return
        }
        guard !popularityLoads.contains(kind) else { return }
        popularityLoads.insert(kind)
        isLoadingPopularity = true
        let url = HomebrewAnalytics.url(kind: kind)
        analyticsSession.dataTask(with: url) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.popularityLoads.remove(kind)
                self.isLoadingPopularity = !self.popularityLoads.isEmpty
                guard let data,
                      let values = try? HomebrewAnalytics.parse(data, kind: kind) else { return }
                self.popularityCache[kind] = PopularityCacheEntry(values: values, fetchedAt: Date())
                self.applyPopularityToCurrentSearch(kind: kind)
            }
        }.resume()
    }

    private func applyPopularityToCurrentSearch(kind: HomebrewPackageKind) {
        guard currentSearchKind == kind else { return }
        searchResults = packagesEnriched(searchResults, kind: kind)
        if let selectedPackage, selectedPackage.kind == kind {
            self.selectedPackage = packageEnriched(selectedPackage)
        }
    }

    private func packagesApplyingPopularity(_ packages: [HomebrewPackage],
                                            kind: HomebrewPackageKind) -> [HomebrewPackage] {
        guard let cache = popularityCache[kind], cache.isFresh else {
            return packages
        }
        return HomebrewAnalytics.enrichAndSort(packages, popularity: cache.values)
    }

    private func packageApplyingPopularity(_ package: HomebrewPackage) -> HomebrewPackage {
        guard let popularity = popularityCache[package.kind]?.values[package.name] else {
            return package
        }
        var copy = package
        copy.popularity = popularity
        return copy
    }

    private func refreshOutdated(brewPath: String) {
        outdatedGeneration += 1
        let generation = outdatedGeneration
        isLoadingOutdated = true
        let command = HomebrewCommandBuilder.outdated(brewPath: brewPath)
        run(command) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self, generation == self.outdatedGeneration else { return }
                self.isLoadingOutdated = false
                guard status == 0,
                      let updates = try? HomebrewParser.parseOutdatedCommandOutput(output) else {
                    self.outdatedPackagesByID = [:]
                    self.applyOutdatedToCurrentPackages()
                    return
                }
                self.applyUpdates(updates)
                self.applyOutdatedToCurrentPackages()
            }
        }
    }

    private func applyOutdatedToCurrentPackages() {
        installed = installed.map(packageApplyingOutdated)
        searchResults = searchResults.map(packageApplyingOutdated)
        if let selectedPackage {
            self.selectedPackage = packageApplyingOutdated(selectedPackage)
        }
    }

    private func packagesEnriched(_ packages: [HomebrewPackage],
                                  kind: HomebrewPackageKind) -> [HomebrewPackage] {
        packagesApplyingPopularity(packages, kind: kind).map(packageApplyingOutdated)
    }

    private func packageEnriched(_ package: HomebrewPackage) -> HomebrewPackage {
        packageApplyingOutdated(packageApplyingPopularity(package))
    }

    private func packageApplyingOutdated(_ package: HomebrewPackage) -> HomebrewPackage {
        var copy = package
        copy.update = outdatedPackagesByID[package.id]
        return copy
    }

    private func scheduleCompletedOperationCleanup(result: HomebrewOperationResult,
                                                   targetID: String,
                                                   finishedAt: Date?) {
        completedOperationCleanup?.cancel()
        completedOperationCleanup = nil
        // Keep the output and its identity when the live card expires.
        guard let finishedAt,
              let delay = HomebrewCompletedOperationCleanup.cardDismissalDelay(result: result) else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self,
                  self.operation == nil,
                  self.operationStatus?.targetID == targetID,
                  self.operationStatus?.finishedAt == finishedAt else { return }
            self.dismissedStatus = self.log.isEmpty ? nil : self.operationStatus
            self.terminalFallbackCommand = nil
            self.operationStatus = nil
            self.completedOperationCleanup = nil
        }
        completedOperationCleanup = item
        scheduleCleanup(delay, item)
    }

    /// One click on the trust card: marks the tap as trusted for Homebrew
    /// and picks the interrupted work back up.
    func trustTapAndContinue() {
        guard let tap = untrustedTap, !isTrustingTap,
              HomebrewCommandBuilder.isValidToken(tap),
              let brewPath = brewPath ?? detectBrewPath() else { return }
        isTrustingTap = true
        let retry = untrustedTapRetry
        run(HomebrewCommandBuilder.trustTap(brewPath: brewPath, tap: tap)) { [weak self] status, output in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isTrustingTap = false
                guard status == 0 else {
                    self.errorMessage = output.trimmingCharacters(in: .whitespacesAndNewlines)
                    return
                }
                self.clearUntrustedTap()
                retry?()
            }
        }
    }

    private func presentUntrustedTap(_ tap: String, retry: @escaping () -> Void) {
        untrustedTap = tap
        untrustedTapRetry = retry
        errorMessage = nil
    }

    private func clearUntrustedTap() {
        untrustedTap = nil
        untrustedTapRetry = nil
    }

    /// Timeout for read-only Homebrew commands (info, search, outdated).
    /// These are normally fast, but a hung NFS share or locked database can
    /// make them stall indefinitely.
    private static let brewReadTimeout: TimeInterval = 30
    /// Install/upgrade/uninstall run on the same serial queue as every read, so a
    /// hung one must end eventually. A big download, a source build and a copy into
    /// Applications are all slow but never silent, so the bound is on silence: a cap
    /// on total time would end work that was still going.
    private static let brewSilenceTimeout: TimeInterval = 15 * 60
    private static let processTerminationGrace: TimeInterval = 2

    /// SIGTERM is cooperative. Escalate only when a command ignores it so a
    /// cancelled or timed-out operation cannot keep the serial queue forever.
    private static func stop(_ process: Process, finished: DispatchSemaphore? = nil) {
        guard process.isRunning else { return }
        process.terminate()
        if let finished {
            if finished.wait(timeout: .now() + processTerminationGrace) == .timedOut,
               process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = finished.wait(timeout: .now() + processTerminationGrace)
            }
            return
        }
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + processTerminationGrace) {
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
    }

    /// Called on `workQueue` only: the first `HomebrewEnvironment.forBrew` read
    /// waits on the login shell.
    private static func makeProcess(_ command: HomebrewCommand) -> Process {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        // An unattended run must not source interactive shell startup
        // files, which can request access or open their own UI.
        process.environment = command.unattended ? ProcessInfo.processInfo.environment : HomebrewEnvironment.forBrew
        return process
    }

    private func run(_ command: HomebrewCommand,
                     completion: @escaping (_ status: Int32, _ output: String) -> Void) {
        runStreaming(command, reading: true, completion: completion)
    }

    private func runStreaming(_ command: HomebrewCommand,
                              cancellation: BoundedProcessCancellation? = nil,
                              reading: Bool = false,
                              completion: @escaping (_ status: Int32, _ output: String) -> Void) {
        let processForCommand = self.processForCommand
        let startedAt = reading ? nil : operationStatus?.startedAt
        let onOutput: (String) -> Void = { [weak self] chunk in
            self?.receiveOutput(chunk, startedAt: startedAt)
        }
        let pending = cancellation == nil ? nil : automaticWork
        pending?.enter()
        workQueue.async { [weak self] in
            defer { pending?.leave() }
            var command = command
            command.unattended = cancellation != nil
            let process = processForCommand(command)
            if command.unattended {
                process.standardInput = FileHandle.nullDevice
                process.environment = HomebrewEnvironment.unattended(process.environment ?? [:])
            }
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            var output = Data()
            var automatic = HomebrewAutomaticOutput(reading: reading)
            var lastOutput = Date()
            let lock = NSLock()
            let drained = DispatchSemaphore(value: 0)
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else {
                    drained.signal()
                    return
                }
                lock.lock()
                lastOutput = Date()
                if let cancellation {
                    let deliver = automatic.append(data)
                    if automatic.overflow { cancellation.stopCurrent() }
                    lock.unlock()
                    if deliver {
                        DispatchQueue.main.async {
                            let chunk = lock.withLock { automatic.takePending() }
                            onOutput(chunk)
                        }
                    }
                    return
                }
                output.append(data)
                lock.unlock()
                if !reading, let chunk = String(data: data, encoding: .utf8) {
                    DispatchQueue.main.async { onOutput(chunk) }
                }
            }
            let finished = DispatchSemaphore(value: 0)
            process.terminationHandler = { _ in finished.signal() }
            do {
                if let cancellation { try cancellation.launch(process) }
                else { try process.run() }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                completion(-1, error.localizedDescription)
                return
            }
            if cancellation == nil && !reading {
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.activeProcess = process
                    if self.cancelRequested { Self.stop(process) }
                }
            }
            let timeout = reading ? Self.brewReadTimeout : Self.brewSilenceTimeout
            var timedOut = false
            while finished.wait(timeout: .now() + timeout) == .timedOut {
                let silence = lock.withLock { Date().timeIntervalSince(lastOutput) }
                if reading || silence >= timeout {
                    timedOut = true
                    if let cancellation {
                        cancellation.stopCurrent()
                        _ = finished.wait(timeout: .now() + Self.processTerminationGrace)
                    } else {
                        Self.stop(process, finished: finished)
                    }
                    break
                }
            }
            _ = drained.wait(timeout: .now() + 1)
            pipe.fileHandleForReading.readabilityHandler = nil
            try? pipe.fileHandleForReading.close()
            let (overflow, data) = lock.withLock {
                (automatic.overflow, cancellation == nil ? output : automatic.data)
            }
            cancellation?.release(process)
            let status = process.isRunning ? -1 : process.terminationStatus
            // Manual reads return the unmodified command output and exit status.
            if reading && cancellation == nil {
                completion(status, String(data: data, encoding: .utf8) ?? "")
                return
            }
            let finalOutput = String(decoding: data, as: UTF8.self)
            if overflow {
                completion(-1, "Error: Homebrew inventory exceeds the 32 MiB limit.")
            } else if timedOut {
                completion(-1, finalOutput + "\nError: Homebrew command timed out.")
            } else {
                completion(status, finalOutput)
            }
        }
    }

    func appendLog(_ text: String) {
        if log.utf8.count + text.utf8.count <= HomebrewOperationOutput.byteLimit {
            log.append(text)
        } else {
            log = HomebrewOperationOutput.retainedText(log + text)
        }
    }
}

private struct PopularityCacheEntry {
    let values: [String: HomebrewPopularity]
    let fetchedAt: Date

    var isFresh: Bool {
        Date().timeIntervalSince(fetchedAt) < 24 * 60 * 60
    }
}
