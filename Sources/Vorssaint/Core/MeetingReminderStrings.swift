// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

struct MeetingReminderStrings {
    let title: String
    let hubDescription: String
    let caption: String
    let enableToggle: String
    let permissionNeeded: String
    let openSettings: String
    let timingTitle: String
    let leadLabel: String
    let leadMinutesFormat: String
    let joinLinkOnlyToggle: String
    let includePendingToggle: String
    let includePendingCaption: String
    let keyboardToggle: String
    let keyboardCaption: String
    let soundToggle: String
    let syncTitle: String
    let syncIntervalLabel: String
    let syncHint: String
    let openCalendar: String
    let guideStepSettings: String
    let guideStepAccount: String
    let guideStepInterval: String
    let reloadToggle: String
    let reloadCaption: String
    let permissionsTitle: String
    let calendarPermission: String
    let automationPermission: String
    let automationExplanation: String
    let permissionAllowed: String
    let permissionMissing: String
    let permissionUnknown: String
    let allow: String
    let appearanceTitle: String
    let presetLabel: String
    let presetCalm: String
    let presetBold: String
    let presetMinimal: String
    let backgroundLabel: String
    let backgroundBlur: String
    let backgroundSolid: String
    let backgroundGradient: String
    let backgroundCalendar: String
    let colorLabel: String
    let secondColorLabel: String
    let opacityLabel: String
    let fontLabel: String
    let fontDefault: String
    let fontRounded: String
    let fontSerif: String
    let fontMonospaced: String
    let fieldsTitle: String
    let fieldLocation: String
    let fieldOrganizer: String
    let fieldAttendees: String
    let fieldNotes: String
    let preview: String
    let previewCaption: String
    let startsIn: String
    let startedAgoFormat: String
    let startingNow: String
    let join: String
    let joinWithFormat: String
    let snooze: String
    let snoozeMinutesFormat: String
    let snoozeUntilStart: String
    let dismiss: String
    let openInCalendar: String
    let organizerFormat: String
    let attendeesFormat: String
    let alsoNow: String
    let sampleTitle: String
    let sampleLocation: String
    let sampleOrganizer: String
    let sampleNotes: String
    let sampleCalendar: String
}

extension FeatureStrings {
    static func meetingReminder(_ language: AppLanguage) -> MeetingReminderStrings {
        switch language {
        // Translations land before the feature leaves draft; English stands in until then.
        case .enUS, .ptBR, .tr, .ru, .es, .sk, .de, .fr, .it, .ja, .ko, .uk, .zhHans, .zhTW, .zhHK:
            return .enUS
        }
    }
}

extension MeetingReminderStrings {
    static let enUS = MeetingReminderStrings(
        title: "Meeting Reminder",
        hubDescription: "Cover the screen just before a meeting starts, with its details and a Join button",
        caption: "Covers every display just before a meeting, with its details and a **Join** button.",
        enableToggle: "Show a full-screen reminder before meetings",
        permissionNeeded: "Reads your meetings. Nothing leaves this Mac.",
        openSettings: "Open Privacy Settings",
        timingTitle: "When it shows",
        leadLabel: "Show before the start",
        leadMinutesFormat: "%d min",
        joinLinkOnlyToggle: "Only meetings with a join link",
        includePendingToggle: "Include unanswered invitations",
        includePendingCaption: "Declined and canceled events never show.",
        keyboardToggle: "Keyboard shortcuts",
        keyboardCaption: "**J** joins, **S** snoozes, **Esc** dismisses. When off, only the buttons work.",
        soundToggle: "Play a sound",
        syncTitle: "Calendar sync",
        syncIntervalLabel: "Refresh interval in Calendar",
        syncHint: "Meetings show up once Calendar syncs them.",
        openCalendar: "Open Calendar",
        guideStepSettings: "Open **Calendar › Settings… › Accounts**.",
        guideStepAccount: "Select your **Google** or **Exchange** account.",
        guideStepInterval: "Set **Refresh Calendars** to **Push** or **Every minute**.",
        reloadToggle: "Keep Calendar up to date",
        reloadCaption: "Asks Calendar to sync every 2 minutes. If Calendar isn’t running, it opens hidden.",
        permissionsTitle: "Permissions",
        calendarPermission: "Calendar",
        automationPermission: "Automation: Calendar",
        automationExplanation: "Lets the reminder ask Calendar to sync.",
        permissionAllowed: "Allowed",
        permissionMissing: "Not allowed",
        permissionUnknown: "Unknown until Calendar runs",
        allow: "Allow",
        appearanceTitle: "Appearance",
        presetLabel: "Preset",
        presetCalm: "Calm",
        presetBold: "Bold",
        presetMinimal: "Minimal",
        backgroundLabel: "Background",
        backgroundBlur: "Blur",
        backgroundSolid: "Solid",
        backgroundGradient: "Gradient",
        backgroundCalendar: "Calendar color",
        colorLabel: "Color",
        secondColorLabel: "Second color",
        opacityLabel: "Opacity",
        fontLabel: "Font",
        fontDefault: "Default",
        fontRounded: "Rounded",
        fontSerif: "Serif",
        fontMonospaced: "Monospaced",
        fieldsTitle: "Details to show",
        fieldLocation: "Location",
        fieldOrganizer: "Organizer",
        fieldAttendees: "Attendees",
        fieldNotes: "Notes",
        preview: "Preview",
        previewCaption: "Shows a sample meeting. **Dismiss** it to return.",
        startsIn: "Starts in",
        startedAgoFormat: "Started %@ ago",
        startingNow: "Starting now",
        join: "Join",
        joinWithFormat: "Join %@",
        snooze: "Snooze",
        snoozeMinutesFormat: "%d minutes",
        snoozeUntilStart: "Until it starts",
        dismiss: "Dismiss",
        openInCalendar: "Open in Calendar",
        organizerFormat: "Organized by %@",
        attendeesFormat: "%d people",
        alsoNow: "Also now",
        sampleTitle: "Design review",
        sampleLocation: "Room 4B",
        sampleOrganizer: "Alex Kim",
        sampleNotes: "Walk through the new onboarding flow and agree on the empty states.",
        sampleCalendar: "Work")
}
