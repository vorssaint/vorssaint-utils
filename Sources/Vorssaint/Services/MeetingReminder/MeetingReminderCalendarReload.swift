// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import EventKit

/// Asks the Calendar app to fetch from its accounts, as its own Refresh
/// Calendars command does. EventKit's `refreshSourcesIfNecessary` left a
/// moved Google meeting minutes behind in testing; this reload brought it in
/// within the minute. Calendar is opened hidden when it is not running, so
/// the reload never takes focus or shows a window.
///
/// Main thread only: `NSAppleScript` is main-thread-only, and running every
/// reload there also keeps two of them from overlapping.
enum MeetingReminderCalendarReload {
    static let bundleID = Permissions.AutomationTarget.calendar.rawValue
    static let interval: TimeInterval = 2 * 60
    /// Time for a Calendar launched just now to load its accounts and accept events.
    private static let launchSettle: TimeInterval = 3
    /// Set when the person declines Automation, so Calendar is not opened
    /// again and again for an event it refuses. Asking from Settings clears it.
    private static var declined = false
    private static var launching = false

    static var isWanted: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.meetingReminderReloadCalendar)
            && MeetingReminderSupport.isEnabled()
            && EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    /// `askAgain` comes from Settings, where the person asks for consent.
    static func run(askAgain: Bool = false, completion: @escaping () -> Void = {}) {
        if askAgain { declined = false }
        guard isWanted, !declined, !launching else { completion(); return }
        if !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty {
            send()
            completion()
            return
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else {
            completion()
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        configuration.addsToRecentItems = false
        launching = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            DispatchQueue.main.asyncAfter(deadline: .now() + (error == nil ? launchSettle : 0)) {
                launching = false
                // The switch may have gone off while Calendar was starting.
                if error == nil, isWanted { send() }
                completion()
            }
        }
    }

    /// The first send asks for Automation consent, attributed to this app.
    private static func send() {
        let result = AppleScriptRunner.runDetailed("tell application id \"\(bundleID)\" to reload calendars")
        if result.errorNumber == -1743 || result.errorNumber == -1744 { declined = true }
    }
}
