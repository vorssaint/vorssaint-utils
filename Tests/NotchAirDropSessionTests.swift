// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

/// Two drops in a row: the first picker's late callback must not clear the second send.
enum NotchAirDropSessionTests {
    final class Service {}

    static func run(_ suite: TestSuite) {
        suite.run("NotchAirDropSessions") {
            let sessions = NotchAirDropSessions<Service>()
            let first = Service(), second = Service()

            sessions.retain(first)
            sessions.retain(second)
            suite.expect(sessions.count == 2, "a second drop keeps the first send retained (got \(sessions.count))")

            sessions.release(first)
            suite.expect(!sessions.contains(first) && sessions.contains(second),
                         "the first send finishing leaves the second retained")

            sessions.release(first)
            suite.expect(sessions.contains(second), "a repeated callback from the first send does not clear the second")

            sessions.release(second)
            suite.expect(sessions.count == 0, "the second send is released by its own callback")

            sessions.retain(second)
            sessions.release(first)
            suite.expect(sessions.contains(second), "a callback for an unknown service is ignored")
        }
    }
}
