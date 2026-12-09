// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// The words of the accounts that signed out and of the extra Claude folders.
/// English only for now: the rest of the AI page's strings are translated
/// through `FeatureStrings`, and these join them when the feature settles.
enum AgentAccountText {
    static let signedOutHint = "Signed out. Its last reading shows once it has one."
    static let forget = "Forget this account"
    static func signedOut(_ seen: String) -> String { "Signed out · last seen \(seen)" }

    static let settingsTitle = "Accounts on the island"
    static let remember = "Remember accounts that sign out"
    static let rememberHelp = "Keeps each account's last limits beside the one you sign in to next. Only its address, plan and limits are kept, on this Mac."
    static let addClaudeFolder = "Add a Claude account folder…"
    static let addClaudeHelp = "Each folder is another Claude login, shown together with the others. Use one folder per account, as Claude Code's multiple-account setup describes."
    static let findClaude = "Find local accounts"
    static let findAccounts = "Show every signed-in Claude login"
    static let findAccountsHelp = "Claude folders such as ~/.claude-name or ~/.claude-accounts/name that are signed in get a page in the Limits card. Swipe the card to move between them."
    static let foundTag = "found"
    static let nothingFound = "No other Claude account folders found. Sign in with CLAUDE_CONFIG_DIR=~/.claude-name claude, then look again."
    static func found(_ count: Int) -> String { count == 1 ? "Added 1 account folder." : "Added \(count) account folders." }
    static let remove = "Remove"
    static let forgetAll = "Forget all signed-out accounts"
    static let noneRemembered = "No signed-out accounts yet."
    static let invalidFolder = "That folder is not a Claude account folder this app can read."
    static let alreadyShown = "That account is already shown."
}
