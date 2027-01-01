// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

enum HomebrewAutoUpdateMode: String, CaseIterable {
    case formulaeOnly, customSelection, allPackages
}

extension HomebrewPackage {
    var isPinnedForAutoUpdate: Bool { isPinned || update?.isPinned == true }
}

struct HomebrewAutoUpdateFilter {
    let onlyUnflagged: Bool
    let manualIDs: Set<String>

    func excludes(_ package: HomebrewPackage) -> Bool {
        onlyUnflagged && (package.mayRequireAdmin || manualIDs.contains(package.id))
    }

    // Installers always need an interactive upgrade, even without the filter.
    func canSelect(_ package: HomebrewPackage) -> Bool {
        !package.isPinnedForAutoUpdate && !package.hasInstaller && !excludes(package)
    }

    func selectableIDs(in packages: [HomebrewPackage]) -> Set<String> {
        Set(packages.filter(canSelect).map(\.id))
    }
}

struct HomebrewAutoUpdateSettings {
    let mode: HomebrewAutoUpdateMode
    let selectedIDs: Set<String>
    let onlyUnflagged: Bool
    let cleanup: Bool
    let notify: Bool

    init(defaults: UserDefaults) {
        let raw = defaults.string(forKey: DefaultsKey.homebrewAutoMode) ?? ""
        mode = HomebrewAutoUpdateMode(rawValue: raw) ?? .formulaeOnly
        selectedIDs = Set(defaults.stringArray(forKey: DefaultsKey.homebrewAutoSelection) ?? [])
        onlyUnflagged = defaults.bool(forKey: DefaultsKey.homebrewAutoOnlyUnflagged)
        cleanup = defaults.bool(forKey: DefaultsKey.homebrewAutoCleanup)
        notify = defaults.bool(forKey: DefaultsKey.homebrewAutoNotify)
    }

    private func includes(_ package: HomebrewPackage) -> Bool {
        guard package.isInstalled, !package.isPinnedForAutoUpdate,
              HomebrewCommandBuilder.isValidToken(package.name) else { return false }
        switch mode {
        case .formulaeOnly: return package.kind == .formula
        case .customSelection: return selectedIDs.contains(package.id)
        case .allPackages: return true
        }
    }

    func hasEligiblePackage(in packages: [HomebrewPackage], manualIDs: Set<String>) -> Bool {
        let filter = HomebrewAutoUpdateFilter(onlyUnflagged: onlyUnflagged, manualIDs: manualIDs)
        return packages.contains { includes($0) && filter.canSelect($0) }
    }

    func plan(in packages: [HomebrewPackage], manualIDs: Set<String> = []) -> (targets: [HomebrewPackage], skipped: Int) {
        let filter = HomebrewAutoUpdateFilter(onlyUnflagged: onlyUnflagged, manualIDs: manualIDs)
        var targets = [HomebrewPackage]()
        var skipped = 0
        for package in packages where package.hasUpdateAvailable && includes(package) {
            if filter.excludes(package) { skipped += 1 }
            else { targets.append(package) }
        }
        return (targets, skipped)
    }
}

struct HomebrewRunSummary: Equatable {
    var updated = 0
    var skipped = 0
    var failed = 0
    var result: HomebrewOperationResult = .succeeded

    func counts(_ text: HomebrewAutoUpdateStrings) -> String {
        String(format: text.counts, updated, skipped, failed)
    }
}

/// Accessed under the streaming runner's lock. Inventory must be complete.
/// Diagnostics keep only the tail, including any pending delivery to the UI.
struct HomebrewAutomaticOutput {
    static let inventoryLimit = 32 * 1024 * 1024
    let reading: Bool
    private(set) var data = Data()
    private(set) var overflow = false
    private var pendingBytes = 0

    /// Schedule at most one main-thread delivery, even during heavy output.
    mutating func append(_ chunk: Data) -> Bool {
        guard !overflow, !chunk.isEmpty else { return false }
        if reading {
            guard chunk.count <= Self.inventoryLimit - data.count else {
                overflow = true
                data = Data()
                return false
            }
            data.append(chunk)
            return false
        }
        let limit = HomebrewOperationOutput.byteLimit
        let tail = chunk.suffix(limit)
        let excess = data.count + tail.count - limit
        if excess > 0 { data.removeFirst(excess) }
        data.append(tail)
        let schedule = pendingBytes == 0
        pendingBytes = min(limit, pendingBytes + tail.count)
        return schedule
    }

    mutating func takePending() -> String {
        defer { pendingBytes = 0 }
        return String(decoding: data.suffix(pendingBytes), as: UTF8.self)
    }
}

extension HomebrewEnvironment {
    static func unattended(_ base: [String: String]) -> [String: String] {
        var env = base
        env.removeValue(forKey: "HOMEBREW_ASK")
        env.removeValue(forKey: "HOMEBREW_SUDO_ASKPASS")
        return env.merging([
            "NONINTERACTIVE": "1", "SUDO_ASKPASS": "/usr/bin/false",
            "GIT_TERMINAL_PROMPT": "0", "HOMEBREW_NO_ASK": "1",
            "HOMEBREW_NO_UPGRADE_QUIT_CASKS": "1", "HOMEBREW_NO_SUDO": "1",
            "HOMEBREW_NO_AUTO_UPDATE": "1", "HOMEBREW_NO_INSTALL_CLEANUP": "1"
        ]) { _, enforced in enforced }
    }
}

extension HomebrewManager {
    /// The manager owns the operation until the final inventory read. Never
    /// turn an empty list of names into a bare (unrestricted) brew upgrade.
    @MainActor
    func runAutomaticBatch(path: String, settings: HomebrewAutoUpdateSettings) async -> HomebrewRunSummary {
        // A saved choice may be absent, pinned, filtered or manual-only.
        // Query current local receipts even when the panel has never been opened.
        guard let installed = await automaticInventory(path: path, includeUpdates: false) else {
            return HomebrewRunSummary(result: .failed)
        }
        guard settings.hasEligiblePackage(in: installed, manualIDs: adminUpdateIDs) else {
            appendLog("\nNo eligible packages. Skipping Homebrew update.\n")
            return HomebrewRunSummary()
        }
        guard await automaticCommand(HomebrewCommandBuilder.update(brewPath: path)).status == 0,
              let packages = await automaticInventory(path: path) else {
            return HomebrewRunSummary(result: .failed)
        }
        let plan = settings.plan(in: packages, manualIDs: adminUpdateIDs)
        var summary = HomebrewRunSummary(skipped: plan.skipped)
        var needsAttention = false
        var attempted = false
        for package in plan.targets {
            guard !automaticUpdateCancelled else { return summary }
            // Installer scripts can open their own UI even with closed stdin.
            if package.hasInstaller {
                recordAdminSkip(package)
                summary.skipped += 1
                needsAttention = true
                continue
            }
            attempted = true
            let command = HomebrewCommandBuilder.upgrade(brewPath: path, package: package, explicitKind: true)
            let result = await automaticCommand(command)
            guard !automaticUpdateCancelled else { return summary }
            if result.status == 0 {
                summary.updated += 1
            } else if package.kind == .cask && Self.isAdminFailure(result.output) {
                recordAdminSkip(package)
                summary.skipped += 1
                needsAttention = true
            } else {
                summary.failed += 1
                appendLog("\nFailed to upgrade \(package.id).\n")
            }
        }
        if summary.updated > 0 && settings.cleanup {
            let cleanup = HomebrewCommand(executable: path, arguments: ["cleanup"])
            if await automaticCommand(cleanup).status != 0 { needsAttention = true }
        }
        if attempted, await automaticInventory(path: path) == nil { needsAttention = true }
        if summary.failed > 0 || needsAttention {
            summary.result = summary.updated == 0 && summary.failed > 0 ? .failed : .partial
        }
        appendLog("\nUpdated: \(summary.updated), skipped: \(summary.skipped), failed: \(summary.failed).\n")
        return summary
    }

    static func isAdminFailure(_ output: String) -> Bool {
        HomebrewCommandBuilder.needsTerminalFallback(output: output)
            || ["permission denied", "operation not permitted", "sudo ", "not writable",
                "permission required", "askpass"].contains { output.localizedCaseInsensitiveContains($0) }
    }

    @MainActor
    private func automaticInventory(path: String, includeUpdates: Bool = true) async -> [HomebrewPackage]? {
        let info = await automaticCommand(HomebrewCommandBuilder.installed(brewPath: path), reading: true)
        guard info.status == 0, !automaticUpdateCancelled else { return nil }
        do {
            let packages = try await Task.detached(priority: .utility) {
                try HomebrewParser.parseInstalledPackages(info.output)
            }.value
            guard includeUpdates else { return packages }
            let outdated = await automaticCommand(HomebrewCommandBuilder.outdated(brewPath: path), reading: true)
            guard outdated.status == 0 else { return nil }
            let updates = try await Task.detached(priority: .utility) {
                try HomebrewParser.parseOutdatedCommandOutput(outdated.output)
            }.value
            guard !automaticUpdateCancelled else { return nil }
            applyUpdates(updates)
            applyInstalled(packages)
            return installed
        } catch {
            appendLog("\nInvalid Homebrew inventory: \(error.localizedDescription)\n")
            return nil
        }
    }
}
