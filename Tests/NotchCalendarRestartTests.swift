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

        func read(interval: DateInterval, excluded: Set<String>) -> [NotchCalendarEvent] {
            guard hasFullAccess else { return [] }
            let now = Date()
            if !interval.contains(now) {
                return [NotchCalendarEvent(id: String(interval.start.timeIntervalSince1970), title: "Away",
                                           calendar: "Work", start: interval.start, end: interval.end,
                                           allDay: true, location: "")]
            }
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

        let island = UUID(), panel = UUID()
        let now = Date()
        let past = now.addingTimeInterval(-100 * 86_400)
        let future = now.addingTimeInterval(100 * 86_400)
        service.showMonth(past, for: island)
        service.showMonth(future, for: panel)
        finishRefresh()
        let panelID = service.agenda(for: future)?.first?.id
        suite.expect(panelID != nil && service.agenda(for: past)?.first?.id != nil
                     && service.agenda(for: past)?.first?.id != panelID && service.countdown?.event.id == "meeting",
                     "two nonadjacent calendar grids keep separate results alongside the current countdown")
        service.showMonth(now, for: island)
        finishRefresh()
        suite.expect(service.agenda(for: now)?.first?.id == "meeting" && service.agenda(for: future)?.first?.id == panelID,
                     "moving one calendar preserves the other calendar's events")
        service.showMonth(future, for: island)
        service.showMonth(nil, for: island)
        let deadline = Date(timeIntervalSinceNow: 2)
        while service.agenda(for: now) != nil && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.005))
        }
        suite.expect(service.agenda(for: now) == nil && service.agenda(for: future)?.first?.id == panelID,
                     "closing one of two calendars on the same month keeps the other request")
        service.showMonth(nil, for: panel)
    }
}
