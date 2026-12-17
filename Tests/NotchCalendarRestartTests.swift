// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import EventKit
import Foundation

/// The generated service keeps its own subscription, tasks and timer. Only
/// the published permission and the EventKit reader are controlled here.
enum NotchCalendarRestartTests {
    final class Permissions {
        static let shared = Permissions()
        @Published var calendarAccess: EKAuthorizationStatus? = .denied
    }

    actor NotchCalendarReader {
        static let authorization = CurrentValueSubject<EKAuthorizationStatus, Never>(.denied)
        static let checkedOnMain = CurrentValueSubject<Bool?, Never>(nil)

        var hasFullAccess: Bool {
            Self.checkedOnMain.send(Thread.isMainThread)
            return Self.authorization.value == .fullAccess
        }

        func read(interval: DateInterval, excluded: Set<String>, includeNotes: Bool) -> [NotchCalendarEvent] {
            guard hasFullAccess else { return [] }
            let now = Date()
            return [NotchCalendarEvent(id: "meeting", title: "Meeting", calendar: "Work",
                                       start: now.addingTimeInterval(300), end: now.addingTimeInterval(3600),
                                       allDay: false, location: "")]
        }

        func calendars() -> [NotchCalendarChoice] { [] }
    }

    static func run(_ suite: TestSuite) {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        for key in [AppFeature.notch.availabilityKey, AppFeature.notchCalendar.availabilityKey,
                    DefaultsKey.notchEnabled, DefaultsKey.notchCalendarEnabled, DefaultsKey.notchCalendarCountdown] {
            arguments[key] = true
        }
        arguments[DefaultsKey.notchHiddenModules] = ""
        arguments[DefaultsKey.notchCalendarChosenCountdowns] = [String: Date]()
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)

        let service = NotchCalendarService.shared
        defer {
            service.stop()
            NotchCalendarReader.authorization.send(.denied)
            NotchCalendarReader.checkedOnMain.send(nil)
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
        }
        func finishRefresh() {
            let deadline = Date(timeIntervalSinceNow: 2)
            while service.loading && Date() < deadline {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
            }
        }

        service.syncWithPreferences()
        finishRefresh()
        suite.expect(!service.loading && service.events.isEmpty && service.countdown == nil,
                     "the agenda shows nothing while access is denied")
        service.stop()

        NotchCalendarReader.authorization.send(.fullAccess)
        NotchCalendarReader.checkedOnMain.send(nil)
        service.syncWithPreferences()
        finishRefresh()
        suite.expect(Permissions.shared.calendarAccess == .denied && NotchCalendarReader.checkedOnMain.value == false,
                     "restarting checks current authorization off the main thread despite a cached denial")
        suite.expect(service.events.map(\.id) == ["meeting"] && service.countdown?.event.id == "meeting",
                     "a grant made while stopped restores the agenda and countdown without another notification")
    }
}
