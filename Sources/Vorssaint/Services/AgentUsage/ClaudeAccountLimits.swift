// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Every Claude Code profile at once. People who use several Claude accounts
/// on one Mac give each its own `CLAUDE_CONFIG_DIR`, such as `~/.claude-work`.
///
/// With "every profile" on in Settings and more than one profile, each gets a
/// Limits card of its own and its logs count toward spend; otherwise only the
/// chosen one does. The cards reuse the Codex account cards: each
/// profile becomes a `CodexAccountProfile` with `provider == .claude`, checked
/// by `CodexProfileLimitsService`. Profiles are found on disk, never saved;
/// only the ones turned off in Settings are remembered.
extension ClaudeAccountProfile {
    /// Claude's usual login, the common locations `discover` finds, and the
    /// folder chosen in Settings wherever it is. Only `selected` while there is
    /// no other profile, so a single-account setup keeps its one card.
    static func found(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                      selected: Self = .selected()) -> [Self] {
        // The usual login already reads these folders' logs.
        let usual = [home.appending(path: ".claude").path, home.appending(path: ".config/claude").path]
        var profiles = FileManager.default.fileExists(atPath: home.appending(path: ".claude.json").path) ? [Self()] : []
        profiles += discover(home: home).filter { !usual.contains($0.directory) }
        let chosen = URL(fileURLWithPath: selected.directory).resolvingSymlinksInPath()
        if !selected.isDefault, selected.isAvailable(home: home), !profiles.contains(where: {
            !$0.isDefault && URL(fileURLWithPath: $0.directory).resolvingSymlinksInPath() == chosen
        }) {
            profiles.append(selected)
        }
        return profiles.count > 1 ? profiles : [selected]
    }

    /// The profiles whose cards show and whose logs count: with every profile
    /// on, `found` without those turned off; otherwise the chosen one alone.
    static func counted(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                        selected: Self = .selected(), defaults: UserDefaults = .standard) -> [Self] {
        guard defaults.bool(forKey: DefaultsKey.notchAgentsAllClaudeProfiles) else { return [selected] }
        let found = found(home: home, selected: selected)
        guard found.count > 1 else { return found }
        let hidden = hiddenIDs(in: defaults)
        return found.filter { !hidden.contains($0.id) }
    }

    /// The `id`s, folder paths, of the profiles turned off in Settings.
    static func hiddenIDs(in defaults: UserDefaults = .standard) -> Set<String> {
        Set(defaults.stringArray(forKey: DefaultsKey.notchAgentsHiddenClaudeProfiles) ?? [])
    }

    static func setHidden(_ hidden: Bool, id: String, in defaults: UserDefaults = .standard) {
        var ids = hiddenIDs(in: defaults)
        if hidden { ids.insert(id) } else { ids.remove(id) }
        defaults.set(ids.sorted(), forKey: DefaultsKey.notchAgentsHiddenClaudeProfiles)
    }

    /// The profile as a limits card. Its id keeps it apart from Codex homes.
    func limitsProfile(defaultName: String) -> CodexAccountProfile {
        CodexAccountProfile(id: "claude:" + directory, name: name(defaultName: defaultName),
                            directory: directory, provider: .claude)
    }

    /// Asks Claude Code for the profile's limits with the same request as the
    /// provider's Limits card. Claude Code refreshes its own sign-in.
    ///
    /// A check that is cancelled still runs until `AgentClaudeServer.timeout`;
    /// the service ignores its answer.
    static func readLimits(_ card: CodexAccountProfile, searchPath: String?,
                           home: URL = FileManager.default.homeDirectoryForCurrentUser)
        -> Result<CodexAccountReading, CodexAccountUsageError> {
        let profile = Self(directory: card.directory)
        guard let executable = AgentClaudeServer.executable(
            home: home, searchPath: searchPath ?? ProcessInfo.processInfo.environment["PATH"]) else { return .failure(.missingCLI) }
        guard profile.isAvailable(home: home) else { return .failure(.invalidProfile) }
        var environment = AgentCodexServer.environment(for: executable, searchPath: nil)
        environment["PATH"] = AgentClaudeServer.searchPath(after: environment["PATH"] ?? "", home: home)
        switch AgentClaudeServer.Request().run(executable, home: home, environment: environment, profile: profile) {
        case .success(let summary): return .success(CodexAccountReading(limits: summary.limits, plan: profile.read(home: home).plan?.name))
        case .failure(.missing): return .failure(.missingCLI)
        case .failure(.needsSignIn): return .failure(.needsSignIn)
        case .failure(.outdated): return .failure(.outdated)
        case .failure(.unreachable): return .failure(.unavailable)
        }
    }

    /// The plans of several profiles as one, for value against what they cost
    /// together: "Max 5× + Pro" at the sum of their known monthly prices. Nil
    /// when no plan has a known price.
    static func combined(_ plans: [AgentPlan]) -> AgentPlan? {
        let priced = plans.compactMap(\.monthlyPrice)
        guard !priced.isEmpty else { return nil }
        return AgentPlan(name: plans.map(\.name).joined(separator: " + "), monthlyPrice: priced.reduce(0, +))
    }
}
