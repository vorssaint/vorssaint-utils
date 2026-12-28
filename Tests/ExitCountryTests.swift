// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Combine
import Foundation

enum ExitCountryTests {
    static func run(_ suite: TestSuite) {
        func parse(_ text: String) -> ExitCountry? { ExitCountry(trace: Data(text.utf8)) }
        let country = parse("ip=192.0.2.1\r\ncolo=FRA\r\nloc=BY\r\n")
        suite.expect(country?.code == "BY" && country?.flag == "🇧🇾", "the flag uses loc, never colo or the IP")
        suite.expect(country?.name(in: .enUS) == "Belarus", "country names use the selected language")
        for input in ["", "loc=XX", "loc=ZZ", "loc=T1", "loc=DE\nloc=FR", "loc=de", "loc=USA",
                      "otherloc=DE", "loc=DE ", "loc=ÜS", "loc=DE\n" + String(repeating: "X", count: 4096)] {
            suite.expect(parse(input) == nil, "invalid, ambiguous and oversized country fields fail closed")
        }
        for key in [DefaultsKey.networkExitCountry, DefaultsKey.menuBarExitCountry] {
            suite.expect(Defaults.registeredDefaults[key] as? Bool == false && SettingsBackupSupport.exportKeys().contains(key),
                         "\(key) is opt-in and portable")
        }

        var allowed = false
        var notify: ((Bool) -> Void)?
        var starts = 0
        var stops = 0
        var calls = 0
        let service = ExitCountryService(allowed: { allowed }, watchPath: { callback in
            starts += 1
            notify = callback
            return AnyCancellable { stops += 1 }
        }, lookup: {
            calls += 1
            return calls == 1 ? country : nil
        })
        let panel = UUID()
        service.setPinned(true)
        service.refresh()
        suite.expect(starts == 0 && calls == 0, "pinning alone never opts the user in")
        allowed = true
        service.setPinned(true)
        service.setPanel(panel, visible: true)
        notify?(true)
        notify?(false)
        suite.expect(service.state == .unavailable && starts == 1, "both surfaces share one path observer")
        suite.expect(!service.canRefresh, "there is no usable route for another request")
        notify?(true)
        waitForResult(service)
        suite.expect(service.state == country.map(ExitCountryService.State.known) && calls == 1,
                     "route churn is debounced and the new country is shown")
        service.setPanel(panel, visible: false)
        service.refresh()
        waitForResult(service)
        suite.expect(service.state == .unavailable && calls == 2, "failed manual refresh drops the old flag")
        suite.expect(service.canRefresh, "a failed lookup with a usable route can be retried")
        let oldRoute = notify
        notify?(true)
        service.setPinned(false)
        oldRoute?(true)
        suite.expect(stops == 1 && service.state == .idle, "closing the last consumer stops work and ignores late events")
        service.setPanel(panel, visible: true)
        oldRoute?(true)
        suite.expect(starts == 2 && service.state == .idle, "callbacks from the old route cannot start a lookup")
        allowed = false
        service.setPinned(false)
        suite.expect(stops == 2, "disabling lookup stops even an open panel")
    }

    private static func waitForResult(_ service: ExitCountryService) {
        let deadline = Date().addingTimeInterval(3)
        while service.state == .checking && Date() < deadline {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }
}
