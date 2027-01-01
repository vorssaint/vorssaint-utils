// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Combine
import Foundation
import Network

enum NetworkReachabilityTests {
    private typealias RateStyle = NetworkTint.RateStyle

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
            suite.expect(NetworkIndicatorStrings.supportedCodes.contains(language.rawValue),
                         "the network catalog covers \(language.rawValue)")
            let strings = FeatureStrings.networkIndicator(language)
            suite.expect(!strings.colors.isEmpty && !strings.indicator.isEmpty
                         && TestFormat.parse(strings.captionFormat)?.conversions == ["d"]
                         && strings.caption.contains("Cloudflare") && strings.caption.contains("60"),
                         "the provider and check interval are disclosed in \(language)")
            suite.expect(!strings.decimalPlaces.isEmpty && !strings.resetColors.isEmpty,
                         "network appearance controls are labeled in \(language)")
            let labels = Set([strings.label(for: .checking), strings.label(for: .offline),
                              strings.label(for: .unverified), strings.label(for: .online)])
            suite.expect(labels.count == 4 && !labels.contains(""), "each state has a label in \(language)")
        }

        checkRatePreferences(suite, defaults: defaults)
        checkRateUnits(suite)
        for colored in [false, true] {
            for differentiate in [false, true] {
                let style = RateStyle(colored: colored, differentiateWithoutColor: differentiate)
                let down = style.rate(118 * 1024, inBits: false, compactWhenPlain: true)
                let up = style.rate(16 * 1024, inBits: false, compactWhenPlain: true)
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
        let missing = RateStyle(colored: true).lines(down: "-", up: "-", uploadFirst: false)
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

    private static func checkRatePreferences(_ suite: TestSuite, defaults: UserDefaults) {
        let down = DefaultsKey.networkDownloadColor
        let up = DefaultsKey.networkUploadColor
        let places = DefaultsKey.networkDecimalPlaces
        suite.expect(Defaults.registeredDefaults[down] as? String == ""
                     && Defaults.registeredDefaults[up] as? String == ""
                     && Defaults.registeredDefaults[places] as? Int == 2,
                     "an upgrade keeps adaptive direction colors and two decimal places")
        defaults.set(true, forKey: DefaultsKey.networkDirectionColors)
        let original = RateStyle.current(in: defaults)
        defaults.set("#FF0000", forKey: down)
        let first = RateStyle.current(in: defaults)
        defaults.set("#00FF00", forKey: up)
        let both = RateStyle.current(in: defaults)
        defaults.set(0, forKey: places)
        let custom = RateStyle.current(in: defaults)
        suite.expect(first.download == NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
                     && first.upload == original.upload && both.download == first.download
                     && both.upload == NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1),
                     "each color can be customized independently")
        suite.expect(Set([original.cacheKey, first.cacheKey, both.cacheKey, custom.cacheKey]).count == 4,
                     "changes in either color or precision invalidate stationary menu bar readings")
        let lines = custom.lines(down: "-", up: "-", uploadFirst: true)
        suite.expect(custom.colored && !custom.showsArrows && custom.decimalPlaces == 0
                     && lines[0].1 == custom.upload && lines[1].1 == custom.download,
                     "upload-first placeholders follow custom colors even at zero decimal places")
        let payload = SettingsBackupSupport.payload(appVersion: "test") { defaults.object(forKey: $0) }
        let restored = SettingsBackupSupport.sanitizedSettings(from: payload)
        suite.expect(restored?[down] as? String == "#FF0000" && restored?[up] as? String == "#00FF00"
                     && restored?[places] as? Int == 0, "a settings backup preserves colors and zero precision")

        defaults.set("#ff0000", forKey: up)
        suite.expect(RateStyle.current(in: defaults).showsArrows, "equal colors retain direction arrows")
        defaults.set("", forKey: down)
        defaults.set("", forKey: up)
        let reset = RateStyle.current(in: defaults)
        suite.expect(reset.download == NetworkTint.download && reset.upload == NetworkTint.upload
                     && reset.decimalPlaces == 0, "resetting colors leaves precision alone")
        defaults.set("broken", forKey: down)
        defaults.set(4, forKey: places)
        let invalid = RateStyle.current(in: defaults)
        suite.expect(invalid.download == NetworkTint.download && invalid.decimalPlaces == 2
                     && RateStyle(colored: true, decimalPlaces: -1).decimalPlaces == 2,
                     "invalid color and precision values fall back to defaults")
        for key in [down, up, places, DefaultsKey.networkDirectionColors] {
            defaults.removeObject(forKey: key)
        }
    }

    private static func checkRateUnits(_ suite: TestSuite) {
        let original = MetricFormat.locale
        defer { MetricFormat.locale = original }
        MetricFormat.locale = Locale(identifier: "en_US_POSIX")
        let plain = RateStyle(colored: false, decimalPlaces: 3)
        let colored = RateStyle(colored: true)
        func bytes(_ value: Double) -> String { colored.rate(value, inBits: false) }
        func bits(_ value: Double) -> String { colored.rate(value, inBits: true) }
        suite.expect(bytes(16.21 * 1024) == "16.21 KB/s" && bytes(117.55 * 1024) == "117.55 KB/s",
                     "the menu bar preserves hundredths by default")
        suite.expect(bytes(118 * 1024) == "118.00 KB/s" && bytes(4_300_000) == "4.10 MB/s"
                     && bytes(0) == "0.00 B/s", "colored rates keep trailing zeros")
        suite.expect(bytes(.nan) == "0.00 B/s" && bytes(-1) == "0.00 B/s" && bits(.infinity) == "0.00 bps",
                     "invalid samples cannot display non-finite or negative rates")
        suite.expect(bits(1_500_000) == "12.00 Mbps" && plain.rate(118 * 1024, inBits: false) == "118 KB/s"
                     && plain.rate(118 * 1024, inBits: false, compactWhenPlain: true) == "118K"
                     && plain.rate(40_000, inBits: true, compactWhenPlain: true) == "320Kb",
                     "monochrome readings keep the original panel and menu bar formats")

        for (digits, one) in ["1", "1.0", "1.00", "1.000"].enumerated() {
            let style = RateStyle(colored: true, decimalPlaces: digits)
            let step = pow(10.0, -Double(digits))
            suite.expect(style.rate((1024 - step * 0.4) * 1024, inBits: false) == one + " MB/s"
                         && style.rate((1024 - step * 0.6) * 1024, inBits: false).hasSuffix(" KB/s"),
                         "byte rates promote at the chosen precision of \(digits)")
            suite.expect(style.rate((1000 - step * 0.4) * 125, inBits: true) == one + " Mbps"
                         && style.rate((1000 - step * 0.6) * 125, inBits: true).hasSuffix(" Kbps"),
                         "bit rates promote at the chosen precision of \(digits)")
            checkRateWidth(suite, style)
            checkRateWidth(suite, RateStyle(colored: true, differentiateWithoutColor: true, decimalPlaces: digits))
        }
        checkRateWidth(suite, plain)
        MetricFormat.locale = Locale(identifier: "pt_BR")
        suite.expect(bytes(4_300_000) == "4,10 MB/s" && bytes(1023.99 * 1024) == "1023,99 KB/s"
                     && RateStyle(colored: true, decimalPlaces: 3).rate(1024, inBits: false) == "1,000 KB/s",
                     "the selected precision uses the regional decimal separator")
    }

    private static func checkRateWidth(_ suite: TestSuite, _ style: RateStyle) {
        let reserved = style.widthSamples.map(\.count).max() ?? 0
        for inBits in [false, true] {
            for sample in [0.0, 1023.4, 1023.6, 1023.4 * 1024, 1023.999 * 1024, 999.999 * 125_000, 1e12] {
                let text = style.rate(sample, inBits: inBits, compactWhenPlain: true)
                let rows = style.lines(down: text, up: text, uploadFirst: false)
                suite.expect(rows.allSatisfy { $0.0.count <= reserved },
                             "the menu bar reserves room for \(text) and any direction marks")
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
                func pickerHex(_ color: NSColor) -> String {
                    let rgb = color.usingColorSpace(.sRGB)!
                    return MenuBarUsageBarSupport.hex(red: Double(rgb.redComponent), green: Double(rgb.greenComponent),
                                                      blue: Double(rgb.blueComponent))
                }
                let sameAsUp = RateStyle(colored: true, downloadHex: pickerHex(NetworkTint.upload))
                let sameAsDown = RateStyle(colored: true, uploadHex: pickerHex(NetworkTint.download))
                suite.expect(sameAsUp.showsArrows && sameAsDown.showsArrows,
                             "directions stay distinct when a custom color matches the other adaptive shade in \(name)")
                suite.expect(!RateStyle(colored: true, uploadHex: "#FF00FF").showsArrows,
                             "a distinct custom color keeps the compact colored layout")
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
