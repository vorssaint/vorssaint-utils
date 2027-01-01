// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import EventKit
import SwiftUI

/// Intel sensors and updates, and the macOS 13 stand-ins.
enum IntelCompatibilityTests {
    static func run(_ suite: TestSuite) {
        sensors(suite)
        updates(suite)
        for (written, host) in [("https://example.com/caf\u{e9}?q=a b", "example.com"), ("https://example.com/a%20b", "example.com")] {
            suite.expect(URL(written: written)?.host == host, "\(written) is read as an address")
        }
        suite.expect(URL(written: "https://example.com/a%20b")?.absoluteString == "https://example.com/a%20b"
                        && URL(written: "") == nil, "an encoded address is left as it is")
        MainActor.assumeIsolated {
            standIns(suite)
            valueChanges(suite)
            displayLinks(suite)
        }
    }

    private static func sensors(_ suite: TestSuite) {
        let intel = TemperatureSensorSelector.platform(brandString: "Intel(R) Core(TM) i7-7920HQ CPU @ 3.10GHz")
        suite.expect(intel == .intel, "an Intel processor is recognised")
        // Read on a MacBookPro14,3, macOS 13.7.8.
        let readings: [(key: String, value: Double)] = [("TC0P", 67.38), ("TC1C", 76), ("TC2C", 75), ("TCXC", 77.09)]
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(readings: readings, platform: intel) == 76,
                     "Intel shows its hottest core, not a package sensor")
        suite.expect(TemperatureSensorSelector.displayedCPUTemperature(readings: [("TC0P", 67.38)], platform: intel) == 67.38,
                     "an Intel Mac without core sensors falls back to the package")
        for key in ["TCGC", "TCFC", "TCTD", "TCMc", "TB0T", "Tp01"] {
            suite.expect(!TemperatureSensorSelector.isCPUTemperatureKey(key, platform: intel), "\(key) is not an Intel CPU sensor")
        }
        suite.expect(TemperatureSensorSelector.isGPUTemperatureKey("TG0D", platform: intel)
                        && !TemperatureSensorSelector.isGPUTemperatureKey("TGVP", platform: intel)
                        && TemperatureSensorSelector.isGPUTemperatureKey("Tg05", platform: .appleM1Family)
                        && !TemperatureSensorSelector.isGPUTemperatureKey("TG0D", platform: .appleM1Family),
                     "graphics sensors follow the processor's naming")
        suite.expect(SMCValueCodec.decode([0x17, 0x28], type: "sp87") == 46.3125, "Intel system power is decoded")
    }

    private static func updates(_ suite: TestSuite) {
        suite.expect(!UpdateServiceSupport.isInstallable(assetNamed: "Vorssaint-3.4.8.dmg", onIntel: true)
                        && UpdateServiceSupport.isInstallable(assetNamed: "Vorssaint-3.4.8-x86_64.dmg", onIntel: true)
                        && UpdateServiceSupport.isInstallable(assetNamed: "Vorssaint-3.4.8-Universal.dmg", onIntel: true)
                        && !UpdateServiceSupport.isInstallable(assetNamed: "Vorssaint-x86_64.zip", onIntel: true),
                     "an Intel Mac is only offered releases that name it")
        suite.expect(UpdateServiceSupport.isInstallable(assetNamed: "Vorssaint-3.4.8.dmg", onIntel: false),
                     "Apple Silicon keeps the releases it had")
    }

    private static func standIns(_ suite: TestSuite) {
        for (_, older) in String.olderSymbols {
            suite.expect(NSImage(systemSymbolName: older, accessibilityDescription: nil) != nil, "\(older) can be drawn")
        }
        suite.expect(Defaults.menuBarIconGallery.allSatisfy {
            NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil
        }, "every menu bar icon on offer can be drawn")
        suite.expect(EKAuthorizationStatus.fullAccess.rawValue == 3 && EKAuthorizationStatus.writeOnly.rawValue == 4,
                     "calendar access keeps the system's values")
    }

    private final class Model: ObservableObject {
        @Published var value = 0
        var log: [String] = []
    }

    private struct Host: View {
        @ObservedObject var model: Model
        var body: some View { Child(value: model.value, model: model) }
    }

    private struct Child: View {
        let value: Int
        let model: Model
        var body: some View {
            Text("\(value)")
                .onChange(of: value, initial: true) { old, new in model.log.append("\(old)>\(new)@\(value)") }
        }
    }

    @MainActor private static func valueChanges(_ suite: TestSuite) {
        _ = NSApplication.shared
        let model = Model()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 80, height: 40), styleMask: [],
                              backing: .buffered, defer: true)
        window.contentView = NSHostingView(rootView: Host(model: model))
        for value in [0, 1, 2] {
            model.value = value
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        suite.expect(model.log == ["0>0@0", "0>1@1", "1>2@2"],
                     "a change reports old, new and current values, got \(model.log)")
    }

    private final class Ticks: NSObject {
        var times: [CFTimeInterval] = []
        @objc func fire(_ link: CADisplayLink) { times.append(link.targetTimestamp) }
    }

    @MainActor private static func displayLinks(_ suite: TestSuite) {
        guard let screen = NSScreen.main else { return }
        let ticks = Ticks()
        let link = screen.displayLink(target: ticks, selector: #selector(Ticks.fire(_:)))
        link.add(to: .main, forMode: .common)
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        link.invalidate()
        let count = ticks.times.count
        suite.expect(count > 3 && zip(ticks.times, ticks.times.dropFirst()).allSatisfy { $0 < $1 },
                     "a display link ticks forward, got \(count)")
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        suite.expect(ticks.times.count == count, "an invalidated display link stops")
    }
}
