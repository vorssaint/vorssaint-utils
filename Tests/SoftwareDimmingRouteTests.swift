// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Moving one display between the DDC and the gamma route is extracted from
/// production. Turning the choice off is the half that has a screen to put
/// back: the scaled curve is this app's and the level behind it belongs to the
/// gamma route, so both have to go before the monitor takes the slider back
/// (issue #1589).
enum SoftwareDimmingRouteContract {
    struct Route {
        var fingerprint = "display-7"
        var method: Method = .ddc
        var ddcPathKey: String?
        var maximum: UInt16 = 100
        var extendedDimming = true
        var lastDDCValue: UInt16?
        var chipAddress = BrightnessSupport.chipAddress
    }

    final class Queue {
        var jobs: [() -> Void] = []
        func async(execute action: @escaping () -> Void) { jobs.append(action) }
        func drain() { while !jobs.isEmpty { jobs.removeFirst()() } }
    }
    enum DispatchQueue {
        static let main = Queue()
    }

    enum UserDefaults {
        static var standard = Store()
        final class Store {
            var values: [String: Any] = [:]
            func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
            func set(_ value: Any, forKey key: String) { values[key] = value }
        }
    }

    /// The display as a row sees it. A monitor behind a converter is active,
    /// external, routed over DDC and answers no reads.
    enum Method { case system, ddc, software }
    struct Display {
        var id: CGDirectDisplayID = 7
        var isActive = true
        var isBuiltIn = false
        var method: Method? = .ddc
        var readable = false
        var canChooseDimming = true
    }

    final class Log {
        var lines: [String] = []
        func log(_ message: String) { lines.append(message) }
    }

    static func reset() {
        UserDefaults.standard = UserDefaults.Store()
        DispatchQueue.main.jobs = []
    }
}

enum SoftwareDimmingRouteTests {
    private typealias Context = SoftwareDimmingRouteContract

    private static let path = "port-1:monitor-a"
    private static let display: CGDirectDisplayID = 7

    private static func dimmedDisplay() -> Context.Service {
        Context.reset()
        let service = Context.Service()
        service.routes[display] = Context.Route(ddcPathKey: path)
        // The display is on the gamma route with a dim applied and its level
        // remembered, which is the state the choice is turned off from.
        service.lastApplied[display] = 0.35
        service.levelKnownAt[display] = Date()
        Context.UserDefaults.standard.set([path], forKey: DefaultsKey.brightnessForcedSoftwarePaths)
        Context.UserDefaults.standard.set([path], forKey: DefaultsKey.brightnessDDCWriteOnlyPaths)
        return service
    }

    static func run(expect: (Bool, String) -> Void) {
        let off = dimmedDisplay()
        off.pendingLevels[display] = 0.2
        off.setSoftwareDimmingPreferred(false, for: display)
        expect(off.pendingLevels[display] == nil,
               "turning software dimming off drops writes measured in the picture's old scale")
        expect(Context.UserDefaults.standard.stringArray(
            forKey: DefaultsKey.brightnessForcedSoftwarePaths) == []
                && off.forgottenWriteOnlyPaths == [path],
               "turning the choice off releases the display and lets the channel be probed again")
        expect(off.lastApplied[display] == nil && off.levelKnownAt[display] == nil,
               "the slider starts from the monitor rather than the level the gamma route left behind")
        expect(off.softwareDims.isEmpty && off.refreshes == 0,
               "nothing touches the screen before the work queue runs")
        off.workQueue.drain()
        expect(off.softwareDims.map(\.value) == [1],
               "the picture goes back to its own curve when the choice goes off")
        expect(off.refreshes == 0,
               "the rebuild waits for the restored curve, so the probe reads an undimmed display")
        Context.DispatchQueue.main.drain()
        expect(off.refreshes == 1, "the display is rebuilt onto the DDC route once the picture is back")

        let on = dimmedDisplay()
        on.pendingLevels[display] = 0.2
        on.setSoftwareDimmingPreferred(true, for: display)
        expect(on.pendingLevels[display] == nil,
               "turning software dimming on drops writes measured in the monitor's old scale")
        expect(Context.UserDefaults.standard.stringArray(
            forKey: DefaultsKey.brightnessForcedSoftwarePaths) == [path]
                && on.refreshes == 1,
               "choosing software dimming pins the display and rebuilds it straight away")
        expect(on.softwareDims.isEmpty && on.workQueue.jobs.isEmpty,
               "choosing it never restores a curve, which would undo the dim being asked for")
        expect(on.lastApplied[display] == 0.35 && on.levelKnownAt[display] != nil,
               "the level the gamma route is about to use is kept")

        Context.reset()
        let extended = Context.Service()
        extended.routes[display] = Context.Route(ddcPathKey: path)
        extended.lastApplied[display] = 0.1
        extended.levelKnownAt[display] = Date()
        extended.pendingLevels[display] = 0.05
        extended.setExtendedDimmingPreferred(true, for: display)
        expect(Context.UserDefaults.standard.stringArray(
            forKey: DefaultsKey.brightnessExtendedDimmingPaths) == [path]
                && extended.refreshes == 1
                && extended.pendingLevels[display] == nil,
               "extended dimming is saved for this monitor and drops a write in the old slider scale")
        extended.setExtendedDimmingPreferred(false, for: display)
        expect(Context.UserDefaults.standard.stringArray(
            forKey: DefaultsKey.brightnessExtendedDimmingPaths) == []
                && extended.lastApplied[display] == nil
                && extended.levelKnownAt[display] == nil,
               "turning extended dimming off clears its remembered slider level")
        extended.workQueue.drain()
        Context.DispatchQueue.main.drain()
        expect(extended.softwareDims.isEmpty && extended.refreshes == 2,
               "turning extended dimming off leaves an unchanged gamma curve alone")

        Context.reset()
        let dimmedExtended = Context.Service()
        dimmedExtended.routes[display] = Context.Route(ddcPathKey: path)
        dimmedExtended.dimmedDisplays.insert(display)
        dimmedExtended.setExtendedDimmingPreferred(false, for: display)
        dimmedExtended.workQueue.drain()
        Context.DispatchQueue.main.drain()
        expect(dimmedExtended.softwareDims.map(\.value) == [1]
                && dimmedExtended.refreshes == 1,
               "turning extended dimming off restores a curve the app actually dimmed")

        // The built-in panel has no connection path, so its choice is a
        // preference of its own; turning it off restores its curve the same way.
        Context.reset()
        let builtIn = Context.Service()
        builtIn.builtInIDs = [display]
        builtIn.routes[display] = Context.Route(method: .system, extendedDimming: false)
        builtIn.pendingLevels[display] = 0.5
        builtIn.setExtendedDimmingPreferred(true, for: display)
        expect(Context.UserDefaults.standard.values[DefaultsKey.brightnessBuiltInExtendedDimming] as? Bool == true
                && Context.UserDefaults.standard.stringArray(
                    forKey: DefaultsKey.brightnessExtendedDimmingPaths) == nil
                && builtIn.refreshes == 1 && builtIn.pendingLevels[display] == nil,
               "the built-in panel's extra dimming is saved without a connection path")
        builtIn.dimmedDisplays.insert(display)
        builtIn.lastApplied[display] = 0.1
        builtIn.setExtendedDimmingPreferred(false, for: display)
        builtIn.workQueue.drain()
        Context.DispatchQueue.main.drain()
        expect(Context.UserDefaults.standard.values[DefaultsKey.brightnessBuiltInExtendedDimming] as? Bool == false
                && builtIn.lastApplied[display] == nil
                && builtIn.softwareDims.map(\.value) == [1] && builtIn.refreshes == 2,
               "turning the built-in panel's extra dimming off restores its own curve")
        Context.reset()
        let external = Context.Service()
        external.routes[display] = Context.Route(method: .system, extendedDimming: false)
        external.setExtendedDimmingPreferred(true, for: display)
        expect(Context.UserDefaults.standard.values.isEmpty && external.refreshes == 0,
               "a system-routed external display has no extra dimming choice to save")

        let restoration = Context.Service()
        restoration.gammaBaselines = [
            display: Context.Service.GammaTable(fingerprint: "display-7"),
            8: Context.Service.GammaTable(fingerprint: "display-8"),
            9: Context.Service.GammaTable(fingerprint: "another-monitor"),
        ]
        restoration.dimmedDisplays = [display, 9]
        restoration.restoreAllGamma()
        expect(restoration.events == ["restore:7"]
                && restoration.gammaBaselines.isEmpty && restoration.dimmedDisplays.isEmpty,
               "stopping restores only curves this app dimmed on the same monitor")

        Context.reset()
        let combined = Context.Service()
        combined.routes[display] = Context.Route(ddcPathKey: path, lastDDCValue: 50)
        let monitor = "monitor" as CFString
        expect(combined.writeExtendedBrightness(0.125, to: display,
                                                route: combined.routes[display]!, service: monitor),
               "the lower slider range can dim a readable DDC monitor")
        expect(combined.events == ["ddc:0", "picture:0.5"]
                && combined.routes[display]?.lastDDCValue == 0,
               "the monitor reaches its hardware minimum before the picture dims")
        combined.events = []
        expect(combined.writeExtendedBrightness(0.0625, to: display,
                                                route: combined.routes[display]!, service: monitor)
                && combined.events == ["picture:0.25"],
               "dragging within the software range does not repeat a slow DDC write")
        combined.events = []
        expect(combined.writeExtendedBrightness(0.625, to: display,
                                                route: combined.routes[display]!, service: monitor)
                && combined.events == ["picture:1.0", "ddc:50"],
               "the unmodified picture returns before hardware brightness rises")
        combined.dimmedDisplays.insert(display)
        combined.softwareSucceeds = false
        combined.events = []
        expect(!combined.writeExtendedBrightness(1, to: display,
                                                 route: combined.routes[display]!, service: monitor)
                && combined.events == ["picture:1.0"],
               "a failed picture restore never raises the hardware brightness")

        // The built-in panel: the same split, with the backlight on the
        // system pipeline and a floor under the picture.
        Context.reset()
        let panel = Context.Service()
        Context.Service.active = panel
        let floor = BrightnessSupport.builtInPictureFloor
        let lowest = BrightnessSupport.extendedDimmingComponents(for: 0.01, pictureFloor: floor).picture
        expect(panel.writeExtendedSystemBrightness(0.01, to: display, smooth: false)
                && panel.events == ["system:\(BrightnessSupport.builtInBacklightFloor)", "picture:\(lowest)"],
               "the built-in backlight stays lit at its minimum while the picture dims toward its floor")
        panel.events = []
        expect(panel.writeExtendedSystemBrightness(0, to: display, smooth: false)
                && panel.events == ["system:0.0", "picture:\(floor)"],
               "the bottom stop turns the built-in backlight off, as the system's own keys do")
        panel.events = []
        expect(panel.writeExtendedSystemBrightness(0.625, to: display, smooth: true)
                && panel.events == ["picture:1.0", "system:\(BrightnessSupport.builtInBacklight(forHardware: 0.5))"],
               "the panel's own curve returns before its backlight rises")
        panel.dimmedDisplays.insert(display)
        panel.softwareSucceeds = false
        panel.events = []
        expect(!panel.writeExtendedSystemBrightness(1, to: display, smooth: false)
                && panel.events == ["picture:1.0"],
               "a failed picture restore never raises the built-in backlight")
        Context.Service.active = nil

        // Which rows offer the choice at all. The rule is the same on both
        // surfaces, since they share the control.
        let row = Context.Row()
        expect(row.offered, "a monitor whose channel takes writes and answers no reads is offered the choice")
        row.display.readable = true
        expect(row.offered, "a readable DDC monitor offers optional dimming below its hardware minimum")
        row.compact = true
        expect(!row.offered, "the compact panel leaves the extra dimming choice to Settings")
        row.chosen = true
        expect(row.offered, "extra dimming stays in the compact panel once it is on, so it can be turned off")
        row.chosen = false
        row.display.readable = false
        expect(row.offered, "the compact panel keeps the write-only way out")
        row.display.readable = true
        row.compact = false
        row.display.canChooseDimming = false
        expect(!row.offered, "a display with no stable connection path cannot save a dimming choice")
        row.display.canChooseDimming = true
        row.display.isBuiltIn = true
        row.display.method = .system
        expect(row.offered, "the built-in panel offers extra dimming in Settings")
        row.compact = true
        expect(!row.offered, "the compact panel leaves the built-in panel's extra dimming to Settings")
        row.chosen = true
        expect(row.offered, "the built-in panel's extra dimming stays in the compact panel once it is on")
        row.chosen = false
        row.compact = false
        row.display.canChooseDimming = false
        expect(!row.offered, "a system-routed display without a choice to save is never asked about")
        row.display.canChooseDimming = true
        row.display.readable = false
        row.display.isBuiltIn = false
        row.display.method = .ddc
        row.display.isActive = false
        expect(!row.offered, "a display that is switched off has nothing to dim")
        row.display.isActive = true
        row.display.method = .software
        expect(!row.offered, "a display already on the gamma route for its own reasons is not a choice")
        row.chosen = true
        expect(row.offered,
               "a display moved here by hand keeps the control, or there would be no way back to DDC")
        row.display.isActive = false
        expect(!row.offered, "not even a chosen display offers the control while it is switched off")

        // Leaving DDC by hand on a monitor that answers reads (issue #3621).
        let readable = Context.Row()
        readable.display.readable = true
        expect(readable.pictureDimmingOffered,
               "a readable DDC monitor can be moved to the picture route in Settings")
        expect(readable.offered,
               "extra dimming stays available beside it, so neither choice replaces the other")
        readable.compact = true
        expect(!readable.pictureDimmingOffered,
               "the compact panel does not gain a choice most monitors never need")
        readable.compact = false
        readable.chosen = true
        expect(!readable.pictureDimmingOffered && readable.offered,
               "once a choice is on, the one button that can turn it off is all the row shows")
        readable.chosen = false
        readable.display.readable = false
        expect(!readable.pictureDimmingOffered,
               "a write-only path already offers the same choice through the main button")
        readable.display.readable = true
        readable.display.method = .software
        expect(!readable.pictureDimmingOffered,
               "a display already on the picture route is not offered it again")
        readable.display.method = .ddc
        readable.display.canChooseDimming = false
        expect(!readable.pictureDimmingOffered,
               "a display with no stable connection path cannot save the choice")
        readable.display.canChooseDimming = true
        readable.display.isActive = false
        expect(!readable.pictureDimmingOffered, "a switched-off display has nothing to dim")
        readable.display.isActive = true
        readable.display.isBuiltIn = true
        expect(!readable.pictureDimmingOffered, "the built-in display never routes over DDC")

        // A display the rebuild has not routed yet has no path to record the
        // choice against, so nothing is written and no screen is touched.
        Context.reset()
        let unrouted = Context.Service()
        unrouted.setSoftwareDimmingPreferred(false, for: display)
        expect(Context.UserDefaults.standard.values.isEmpty
                && unrouted.refreshes == 0
                && unrouted.softwareDims.isEmpty
                && unrouted.workQueue.jobs.isEmpty,
               "a display with no known DDC path is left alone entirely")
    }
}
