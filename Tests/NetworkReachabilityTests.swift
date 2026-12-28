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

        checkRateUnits(suite)
        for colored in [false, true] {
            for differentiate in [false, true] {
                let style = NetworkTint.RateStyle(colored: colored, differentiateWithoutColor: differentiate)
                let down = NetworkTint.rate(118 * 1024, colored: colored, inBits: false)
                let up = NetworkTint.rate(16 * 1024, colored: colored, inBits: false)
                let rates = style.lines(down: down, up: up, uploadFirst: false)
                let reversed = style.lines(down: down, up: up, uploadFirst: true)
                let arrows = !colored || differentiate
                let expected = arrows ? ["↓" + down, "↑" + up] : [down, up]
                suite.expect(style.showsArrows == arrows && rates.map(\.0) == expected
                             && reversed.map(\.0) == Array(expected.reversed()),
                             "only colored speeds without Differentiate Without Color omit arrows in both orders")
                suite.expect(rates[0].1 == (colored ? NetworkTint.download : .labelColor)
                             && rates[1].1 == (colored ? NetworkTint.upload : .labelColor)
                             && rates[0].1 == reversed[1].1 && rates[1].1 == reversed[0].1,
                             "the row color stays with the rate when upload moves to the top")
            }
        }
        let missing = NetworkTint.RateStyle.colored.lines(down: "-", up: "-", uploadFirst: false)
        suite.expect(missing.map(\.0) == ["-", "-"] && missing[0].1 != missing[1].1,
                     "unavailable rates keep direction colors without arrows")
        checkColors(suite)

        var paths: [(NWPath.Status) -> Void] = []
        var probes: [(Bool) -> Void] = []
        var scheduled: [(delay: TimeInterval, work: DispatchWorkItem)] = []
        let workspace = NotificationCenter()
        var cancelled = 0
        var stopped = 0
        var now: TimeInterval = 0
        let service = NetworkReachability(defaults: defaults, workspace: workspace, clock: { now }, scheduleCheck: {
            scheduled.append(($0, $1))
        }, watch: { change in
            paths.append(change)
            return AnyCancellable { stopped += 1 }
        }, probe: { finish in
            probes.append(finish)
            return AnyCancellable { cancelled += 1 }
        })
        defaults.set(true, forKey: available)
        defaults.set(true, forKey: pinned)
        defaults.set(true, forKey: DefaultsKey.networkDirectionColors)
        service.sync()
        suite.expect(paths.isEmpty && service.status == nil, "pinning colored speeds alone never starts a check")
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
        suite.expect(scheduled.count == 1 && scheduled.first?.delay == 60, "confirmed access schedules one follow-up")
        service.setPanel(card, visible: false)
        suite.expect(service.status == .online && stopped == 0, "another view still needs the result")
        service.setPanel(detail, visible: false)
        suite.expect(service.status == nil && stopped == 1 && scheduled.last?.work.isCancelled == true,
                     "hiding the last view stops the watcher and cancels its follow-up")
        defaults.set(true, forKey: pinned)
        now += 2
        service.sync()
        change(.unsatisfied)
        suite.expect(paths.count == 2 && service.status == .checking, "reopening ignores the previous watcher")
        paths.last?(.satisfied)
        suite.expect(probes.count == 1 && scheduled.count == 2 && scheduled.last?.delay == 3,
                     "rapidly reopening coalesces requests")
        defaults.set(false, forKey: available)
        service.sync()
        suite.expect(stopped == 2 && service.status == nil && scheduled.last?.work.isCancelled == true,
                     "uninstalling Network stops a pinned indicator and its pending retry")

        defaults.set(true, forKey: available)
        service.sync()
        paths.last?(.satisfied)
        now += 3
        scheduled.last?.work.perform()
        probes.last?(false)
        suite.expect(service.status == .unverified && scheduled.last?.delay == 60,
                     "a blocked host leaves access unconfirmed and schedules a retry")
        now += 60
        scheduled.last?.work.perform()
        let late = probes.last
        defaults.set(false, forKey: enabled)
        service.sync()
        suite.expect(service.status == nil, "disabling the option clears the current reading")

        defaults.set(true, forKey: enabled)
        service.sync()
        late?(true)
        suite.expect(service.status == .checking, "re-enabling ignores a success from before opt-out")
        paths.last?(.satisfied)
        now += 5
        scheduled.last?.work.perform()
        let before = cancelled
        paths.last?(.unsatisfied)
        probes.last?(true)
        suite.expect(cancelled == before + 1 && service.status == .offline,
                     "losing the route cancels the probe and ignores late success")
        paths.last?(.satisfied)
        now += 5
        scheduled.last?.work.perform()
        probes.last?(true)
        let beforeSleep = (paths: paths.count, probes: probes.count)
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        service.sync()
        paths.last?(.satisfied)
        suite.expect(service.status == .checking && scheduled.last?.work.isCancelled == true
                     && paths.count == beforeSleep.paths && probes.count == beforeSleep.probes,
                     "sleep clears confirmed access and stops checks even when preferences change")
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        suite.expect(paths.count == beforeSleep.paths + 1 && probes.count == beforeSleep.probes,
                     "wake waits for one fresh path before sending anything")
        paths.last?(.satisfied)
        suite.expect(probes.count == beforeSleep.probes + 1 && service.status == .checking,
                     "the first usable route after sleep gets a fresh check")
        workspace.post(name: NSWorkspace.willSleepNotification, object: nil)
        probes.last?(true)
        suite.expect(service.status == .checking, "a probe started before sleep cannot confirm access after it")
        defaults.set(false, forKey: enabled)
        service.sync()
        workspace.post(name: NSWorkspace.didWakeNotification, object: nil)
        suite.expect(service.status == nil && paths.count == beforeSleep.paths + 1,
                     "opting out while asleep prevents a wake restart")

        func accepted(_ code: Int, url: URL = NetworkReachability.endpoint, error: Error? = nil) -> Bool {
            let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: nil, headerFields: nil)
            return NetworkReachability.isReachable(response, error: error)
        }
        suite.expect(accepted(200) && accepted(204), "a successful status from the endpoint is sufficient")
        suite.expect(!accepted(302) && !accepted(404) && !accepted(500), "redirects and HTTP errors are rejected")
        suite.expect(!accepted(200, url: URL(string: "https://example.com")!)
                     && !accepted(200, error: URLError(.timedOut)), "only completed responses from the endpoint count")
    }

    private static func checkRateUnits(_ suite: TestSuite) {
        let original = MetricFormat.locale
        defer { MetricFormat.locale = original }
        MetricFormat.locale = Locale(identifier: "en_US_POSIX")
        func bytes(_ value: Double) -> String {
            NetworkTint.rate(value, colored: true, inBits: false)
        }
        func bits(_ value: Double) -> String {
            NetworkTint.rate(value, colored: true, inBits: true)
        }
        suite.expect(bytes(16.21 * 1024) == "16.21 KB/s" && bytes(117.55 * 1024) == "117.55 KB/s",
                     "the menu bar preserves hundredths above ten and a hundred kilobytes")
        suite.expect(bytes(118 * 1024) == "118.00 KB/s" && bytes(4_300_000) == "4.10 MB/s"
                     && bytes(0) == "0.00 B/s", "colored rates keep trailing zeros")
        suite.expect(bytes(1023.60 * 1024) == "1023.60 KB/s" && bytes(1023.996 * 1024) == "1.00 MB/s",
                     "byte rates promote when hundredths round to 1024")
        suite.expect(bits(999.60 * 125) == "999.60 Kbps" && bits(999.996 * 125) == "1.00 Mbps",
                     "bit rates promote when hundredths round to 1000")
        suite.expect(bytes(.nan) == "0.00 B/s" && bytes(-1) == "0.00 B/s" && bits(.infinity) == "0.00 bps",
                     "invalid samples cannot display non-finite or negative rates")
        suite.expect(bits(1_500_000) == "12.00 Mbps"
                     && NetworkTint.rate(118 * 1024, colored: false, inBits: false) == "118K"
                     && NetworkTint.rate(40_000, colored: false, inBits: true) == "320Kb",
                     "the selected unit and original monochrome format are preserved")
        MetricFormat.locale = Locale(identifier: "pt_BR")
        suite.expect(bytes(4_300_000) == "4,10 MB/s" && bytes(1023.99 * 1024) == "1023,99 KB/s",
                     "colored rates use the regional decimal separator")

        for style in [NetworkTint.RateStyle.plain, .colored, .coloredWithArrows] {
            let reserved = style.widthSamples.map(\.count).max() ?? 0
            for inBits in [false, true] {
                for sample in [0.0, 1023.4, 1023.6, 1023.99 * 1024, 999.99 * 125_000, 124_999_999, 1e12] {
                    let text = NetworkTint.rate(sample, colored: style != .plain, inBits: inBits)
                    let rows = style.lines(down: text, up: text, uploadFirst: false)
                    suite.expect(rows.allSatisfy { $0.0.count <= reserved },
                                 "the menu bar reserves room for \(text) and any direction marks")
                }
            }
        }
    }

    private static func checkColors(_ suite: TestSuite) {
        func linear(_ x: CGFloat) -> CGFloat {
            x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
        }
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            NSAppearance(named: name)!.performAsCurrentDrawingAppearance {
                func contrast(_ color: NSColor) -> CGFloat {
                    let rgb = color.usingColorSpace(.sRGB)!
                    let luminance = 0.2126 * linear(rgb.redComponent) + 0.7152 * linear(rgb.greenComponent)
                        + 0.0722 * linear(rgb.blueComponent)
                    return name == .aqua ? 1.05 / (luminance + 0.05) : (luminance + 0.05) / 0.05
                }
                let green = NetworkTint.dot(.online).usingColorSpace(.sRGB)!
                let red = NetworkTint.dot(.offline).usingColorSpace(.sRGB)!
                let yellow = NetworkTint.dot(.checking).usingColorSpace(.sRGB)!
                suite.expect(green.greenComponent > green.redComponent && red.redComponent > red.greenComponent
                             && yellow.greenComponent > red.greenComponent && yellow.redComponent > yellow.greenComponent
                             && NetworkTint.dot(.unverified) == NetworkTint.dot(.checking),
                             "only confirmed access is green and only a missing route is red in \(name)")
                suite.expect([green, red, yellow].allSatisfy { contrast($0) >= 3 },
                             "the status dots contrast with the background in \(name)")
                suite.expect([NetworkTint.download, NetworkTint.upload].allSatisfy { contrast($0) >= 4.5 },
                             "both rate colors contrast with the background in \(name)")
            }
        }
    }
}
