// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// What the two mixers show under Safari's app row: one entry per tab, or a
/// single line saying why there are none. Kept apart from the views so both
/// lists agree.
enum SafariTabMixerSupport {
    enum Hint: Equatable {
        case accessibility, automation

        /// The System Settings pane that fixes it.
        var settingsPane: SettingsPane {
            switch self {
            case .accessibility: return .accessibility
            case .automation: return .automation
            }
        }
    }

    enum SettingsPane: Equatable {
        case accessibility, automation
    }

    struct Plan: Equatable {
        var tabs: [SafariAudioTab] = []
        var hint: Hint?

        var isEmpty: Bool { tabs.isEmpty && hint == nil }
        /// Rows, or columns, the plan adds under Safari.
        var itemCount: Int { tabs.count + (hint == nil ? 0 : 1) }
    }

    /// Nothing at all while the setting is off. Without Accessibility there
    /// is no tab list to show, so only the hint remains; a denied Automation
    /// leaves the tabs that Accessibility found and adds the hint.
    static func plan(enabled: Bool, tabs: [SafariAudioTab], issue: SafariTabAudioIssue?) -> Plan {
        guard enabled else { return Plan() }
        switch issue {
        case .accessibilityDenied:
            return Plan(tabs: [], hint: .accessibility)
        case .automationDenied:
            return Plan(tabs: tabs, hint: .automation)
        case .automationUndetermined, .javaScriptDisabled, nil:
            return Plan(tabs: tabs, hint: nil)
        }
    }

    /// Whether a mixer row is Safari's own.
    static func isSafariRow(bundleIdentifier: String?, ownerPid: pid_t, safariPID: pid_t?) -> Bool {
        if bundleIdentifier == SafariTabAudioSupport.bundleIdentifier { return true }
        guard let safariPID else { return false }
        return ownerPid == safariPID
    }

    /// A tab whose page cannot be scripted keeps a full slider that cannot move.
    static func sliderValue(for tab: SafariAudioTab) -> Double {
        SafariTabAudioSupport.clampedVolume(tab.volume ?? 1)
    }

    static func canSetVolume(_ tab: SafariAudioTab) -> Bool { tab.volume != nil }

    /// Pause or resume is offered only where page scripts run.
    static func canTogglePlayPause(javaScriptAvailable: Bool) -> Bool { javaScriptAvailable }

    /// The row index where the tabs start: right below Safari's own row.
    static func insertionIndex<Row>(in rows: [Row], isSafari: (Row) -> Bool) -> Int? {
        rows.firstIndex(where: isSafari).map { $0 + 1 }
    }
}
