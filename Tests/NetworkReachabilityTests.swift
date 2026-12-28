// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import Network

enum NetworkReachabilityTests {
    static func run(_ suite: TestSuite) {
        let domain = "vorss.tests.networkReachability.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let enabled = DefaultsKey.networkConnectionIndicator
        let available = AppFeature.monitorNetwork.availabilityKey
        let pinned = DefaultsKey.menuBarNetwork
        for key in [enabled, DefaultsKey.networkDirectionColors] {
            suite.expect(Defaults.registeredDefaults[key] as? Bool == false,
                         "network presentation options are opt-in")
            suite.expect(SettingsBackupSupport.exportKeys().contains(key),
                         "network presentation choices are portable")
        }
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.networkIndicator(language)
            suite.expect(!strings.colors.isEmpty && !strings.indicator.isEmpty
                         && strings.caption.contains("Cloudflare") && strings.caption.contains("60"),
                         "the provider and check interval are disclosed in \(language)")
            let labels = Set([strings.label(for: .checking), strings.label(for: .offline),
                              strings.label(for: .unverified), strings.label(for: .online)])
            suite.expect(labels.count == 4 && !labels.contains(""), "each state has a label in \(language)")
        }

        let rates = NetworkTint.lines(down: "10K", up: "7K", uploadFirst: false, colored: true)
        let reversed = NetworkTint.lines(down: "10K", up: "7K", uploadFirst: true, colored: true)
        suite.expect(rates.map(\.0) == ["↓10K", "↑7K"] && reversed.map(\.0) == ["↑7K", "↓10K"],
                     "switching direction order keeps arrows and rates together")
        suite.expect(rates[0].1 != rates[1].1 && rates[0].1 == reversed[1].1 && rates[1].1 == reversed[0].1,
                     "tints follow the direction in either order")
        let plain = NetworkTint.lines(down: "10K", up: "7K", uploadFirst: false, colored: false)
        suite.expect(plain.allSatisfy { $0.1 == .labelColor }, "the standard appearance keeps the system text color")
        suite.expect(NetworkTint.dot(.online) == .systemGreen && NetworkTint.dot(.offline) == .systemRed
                     && NetworkTint.dot(.unverified) == .systemYellow && NetworkTint.dot(.checking) == .systemYellow,
                     "only a confirmed response is green and only a missing route is red")

        var paths: [(NWPath.Status) -> Void] = []
        var probes: [(Bool) -> Void] = []
        var cancelled = 0
        var stopped = 0
        let service = NetworkReachability(defaults: defaults, watch: { change in
            paths.append(change)
            return AnyCancellable { stopped += 1 }
        }, probe: { finish in
            probes.append(finish)
            return AnyCancellable { cancelled += 1 }
        })
        defaults.set(true, forKey: available)
        defaults.set(true, forKey: pinned)
        service.sync()
        suite.expect(paths.isEmpty && service.status == nil, "pinning speeds alone never starts a check")
        defaults.set(false, forKey: pinned)
        defaults.set(true, forKey: enabled)
        service.sync()
        suite.expect(paths.isEmpty, "there is no watcher while all readings are hidden")
        let card = UUID(), detail = UUID()
        service.setPanel(card, visible: true)
        service.setPanel(detail, visible: true)
        suite.expect(paths.count == 1 && service.status == .checking, "two views share one path watcher")
        guard let change = paths.first else { return }
        change(.unsatisfied)
        suite.expect(service.status == .offline && probes.isEmpty, "no route is offline without sending a check")
        change(.requiresConnection)
        suite.expect(service.status == .unverified && probes.isEmpty, "a pending route does not imply an outage")
        change(.satisfied)
        suite.expect(service.status == .checking && probes.count == 1, "a route still needs a successful probe")
        guard let finish = probes.first else { return }
        finish(true)
        suite.expect(service.status == .online, "a successful check confirms access")
        service.setPanel(card, visible: false)
        suite.expect(service.status == .online && stopped == 0, "another view still needs the result")
        service.setPanel(detail, visible: false)
        suite.expect(service.status == nil && stopped == 1, "hiding the last view stops the watcher")
        defaults.set(true, forKey: pinned)
        service.sync()
        change(.unsatisfied)
        suite.expect(paths.count == 2 && service.status == .checking, "reopening ignores the previous watcher")
        paths.last?(.satisfied)
        suite.expect(probes.count == 1, "rapidly reopening coalesces requests")
        defaults.set(false, forKey: available)
        service.sync()
        suite.expect(stopped == 2 && service.status == nil, "uninstalling Network stops a pinned indicator")

        defaults.set(true, forKey: available)
        let pinnedService = NetworkReachability(defaults: defaults, watch: { change in
            paths.append(change)
            return AnyCancellable {}
        }, probe: { finish in
            probes.append(finish)
            return AnyCancellable { cancelled += 1 }
        })
        pinnedService.sync()
        paths.last?(.satisfied)
        probes.last?(false)
        suite.expect(pinnedService.status == .unverified, "a blocked host does not prove the network is down")
        defaults.set(false, forKey: enabled)
        pinnedService.sync()
        suite.expect(pinnedService.status == nil, "disabling the option clears the current reading")

        defaults.set(true, forKey: enabled)
        let racingService = NetworkReachability(defaults: defaults, watch: { change in
            paths.append(change)
            return AnyCancellable {}
        }, probe: { finish in
            probes.append(finish)
            return AnyCancellable { cancelled += 1 }
        })
        racingService.sync()
        paths.last?(.satisfied)
        let before = cancelled
        paths.last?(.unsatisfied)
        probes.last?(true)
        suite.expect(cancelled == before + 1 && racingService.status == .offline,
                     "losing the route cancels the probe and ignores late success")
        defaults.set(false, forKey: enabled)
        racingService.sync()

        func accepted(_ code: Int, url: URL = NetworkReachability.endpoint, error: Error? = nil) -> Bool {
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)
            return NetworkReachability.isReachable(response, error: error)
        }
        suite.expect(accepted(200) && accepted(204), "a successful status from the endpoint is sufficient")
        suite.expect(!accepted(302) && !accepted(404) && !accepted(500), "redirects and HTTP errors are rejected")
        suite.expect(!accepted(200, url: URL(string: "https://example.com")!)
                     && !accepted(200, error: URLError(.timedOut)), "only completed responses from the endpoint count")
    }
}
