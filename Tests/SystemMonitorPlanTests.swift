// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation

/// Runs the production sampling plan against scripted surfaces and features.
enum SystemMonitorPlanTests {
    enum PowerSampler { static let hasInternalBattery = false }

    class Fixture {
        var menuPanelNeeds = SystemMonitorPanelNeeds.none
        var notchDetailNeeds = SystemMonitorPanelNeeds.none
        var fullMonitorVisible = false
        var notchVisible = false
        var notchAccessoryMonitoring = false
        static var fanTelemetryAvailable: Bool { true }
    }

    /// The panel's own state for its shipped `monitorNeeds`; the Power card
    /// is what matters here, so the other sections stay out.
    enum PanelSectionID { case keepAwake, system, network, disk, power }

    class PanelFixture {
        var selectedMetric: MetricDetailKind?
        var activeSection = PanelSectionID.keepAwake
    }

    static func run(_ suite: TestSuite) {
        let domain = "com.vorssaint.tests.system-monitor-plan"
        let defaults = UserDefaults(suiteName: domain)!
        defaults.removePersistentDomain(forName: domain)
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set(true, forKey: AppFeature.connectedDevices.availabilityKey)
        defaults.set(true, forKey: AppFeature.fanControl.availabilityKey)
        let monitor = Monitor()

        suite.expect(!monitor.currentPlan(defaults: defaults).needConnectedDevices,
                     "connected devices are not read while no surface shows them")
        monitor.menuPanelNeeds = SystemMonitorPanelNeeds(system: true)
        defaults.set(true, forKey: DefaultsKey.monitorSysConnectedDevices)
        suite.expect(monitor.currentPlan(defaults: defaults).needConnectedDevices,
                     "the panel's System card reads connected devices for its device row")
        defaults.set(false, forKey: DefaultsKey.monitorSysConnectedDevices)
        suite.expect(!monitor.currentPlan(defaults: defaults).needConnectedDevices,
                     "a hidden device row stops the System card's USB reads")
        monitor.menuPanelNeeds = SystemMonitorPanelNeeds(connectedDevices: true)
        suite.expect(monitor.currentPlan(defaults: defaults).needConnectedDevices,
                     "the device list still reads connected devices with the System row hidden")
        monitor.menuPanelNeeds = .none
        monitor.notchDetailNeeds = SystemMonitorPanelNeeds(connectedDevices: true)
        suite.expect(monitor.currentPlan(defaults: defaults).needConnectedDevices,
                     "the island System page's device card ignores the panel row's toggle")
        monitor.notchDetailNeeds = .none
        monitor.fullMonitorVisible = true
        let preview = monitor.currentPlan(defaults: defaults)
        suite.expect(preview.needConnectedDevices && preview.needFanSpeed,
                     "the Settings island preview reads connected devices for its card, like the fan card")
        defaults.set(false, forKey: AppFeature.connectedDevices.availabilityKey)
        suite.expect(!monitor.currentPlan(defaults: defaults).needConnectedDevices,
                     "an uninstalled connected devices feature is not read, even for the preview")

        monitor.fullMonitorVisible = false
        monitor.menuPanelNeeds = SystemMonitorPanelNeeds(system: true)
        defaults.set(true, forKey: AppFeature.monitorCPU.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.menuBarCPU)
        defaults.set(true, forKey: DefaultsKey.monitorSysCPU)
        defaults.set(true, forKey: DefaultsKey.monitorSysCPUCores)
        suite.expect(monitor.currentPlan(defaults: defaults).needCPUCores,
                     "the panel's CPU row reads every core for its per-core bars")
        defaults.set(false, forKey: DefaultsKey.monitorSysCPU)
        let menuBarCPU = monitor.currentPlan(defaults: defaults)
        suite.expect(menuBarCPU.needCPU && !menuBarCPU.needCPUCores,
                     "a CPU shown only in the menu bar does not read every core while the panel hides its CPU row")
        defaults.set(true, forKey: DefaultsKey.monitorSysCPU)
        defaults.set(false, forKey: DefaultsKey.monitorSysCPUCores)
        suite.expect(!monitor.currentPlan(defaults: defaults).needCPUCores,
                     "the Per core switch stops reading every core")
        defaults.set(true, forKey: DefaultsKey.monitorSysCPUCores)
        monitor.menuPanelNeeds = .none
        suite.expect(!monitor.currentPlan(defaults: defaults).needCPUCores,
                     "a closed panel does not read every core")
        monitor.menuPanelNeeds = SystemMonitorPanelNeeds(system: true)
        defaults.set(false, forKey: AppFeature.monitorCPU.availabilityKey)
        suite.expect(!monitor.currentPlan(defaults: defaults).needCPUCores,
                     "an uninstalled CPU monitor does not read every core")

        let panel = Panel()
        panel.activeSection = .power
        monitor.menuPanelNeeds = panel.monitorNeeds
        defaults.set(true, forKey: AppFeature.monitorPower.availabilityKey)
        defaults.set(false, forKey: DefaultsKey.menuBarPeripheralBattery)
        defaults.set(true, forKey: DefaultsKey.monitorPwrPeripherals)
        suite.expect(monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the Power card reads peripheral batteries with the menu bar option off")
        defaults.set(false, forKey: DefaultsKey.monitorPwrPeripherals)
        suite.expect(!monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "hiding the Power card's peripheral row stops the reads")
        defaults.set(true, forKey: DefaultsKey.menuBarPeripheralBattery)
        suite.expect(monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the menu bar option still reads peripheral batteries on its own")
        defaults.set(false, forKey: DefaultsKey.menuBarPeripheralBattery)
        defaults.set(true, forKey: DefaultsKey.monitorPwrPeripherals)
        defaults.set(false, forKey: AppFeature.monitorPower.availabilityKey)
        suite.expect(!monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "an uninstalled Power monitor reads no peripheral battery for its card")
        defaults.set(true, forKey: AppFeature.monitorPower.availabilityKey)
        monitor.menuPanelNeeds = .none
        suite.expect(!monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "a closed panel does not read peripheral batteries")
        panel.selectedMetric = .power
        monitor.menuPanelNeeds = panel.monitorNeeds
        suite.expect(!monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the Power and Battery time detail does not read peripheral batteries")
        monitor.menuPanelNeeds = .none
        monitor.notchDetailNeeds = MetricDetailKind.power.monitorNeeds
        suite.expect(!monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the island's Power detail does not read peripheral batteries")
        monitor.notchDetailNeeds = .none
        monitor.fullMonitorVisible = true
        suite.expect(!monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the Settings island preview shows no peripheral battery and does not read one")
        monitor.fullMonitorVisible = false
        defaults.set(false, forKey: DefaultsKey.monitorPwrPeripherals)
        panel.selectedMetric = .battery
        monitor.menuPanelNeeds = panel.monitorNeeds
        suite.expect(monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the Battery detail still lists peripherals with the Power row hidden")
        monitor.menuPanelNeeds = .none
        monitor.notchDetailNeeds = MetricDetailKind.battery.monitorNeeds
        suite.expect(monitor.currentPlan(defaults: defaults).needPeripheralBattery,
                     "the island's Battery detail still lists peripherals with the Power row hidden")
        monitor.notchDetailNeeds = .none

        monitor.menuPanelNeeds = .none
        monitor.notchDetailNeeds = .none
        monitor.fullMonitorVisible = false
        for key in [DefaultsKey.menuBarCPUTemperature, DefaultsKey.menuBarGPUTemperature,
                    DefaultsKey.monitorAlertCPUTemperature] {
            defaults.set(false, forKey: key)
        }
        defaults.set(true, forKey: AppFeature.monitorCPU.availabilityKey)
        defaults.set(true, forKey: AppFeature.monitorGPU.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.monitorSysTemps)
        monitor.notchVisible = true
        var temps = monitor.currentPlan(defaults: defaults)
        suite.expect(temps.needCPUTemperature && temps.needGPUTemperature,
                     "the open System page reads chip temperatures for its Temperatures card")
        suite.expect(temps.needTemperatureGraph,
                     "the open System page records the Temperatures graph from both chips' reads")
        defaults.set(false, forKey: DefaultsKey.monitorSysTemps)
        temps = monitor.currentPlan(defaults: defaults)
        suite.expect(!temps.needCPUTemperature && !temps.needGPUTemperature && !temps.needTemperatureGraph,
                     "with Temperatures hidden the System page reads none")
        defaults.set(true, forKey: DefaultsKey.monitorSysTemps)
        monitor.notchVisible = false
        temps = monitor.currentPlan(defaults: defaults)
        suite.expect(!temps.needCPUTemperature && !temps.needGPUTemperature,
                     "a closed System page reads no temperatures")
        // A CPU-only read for the alert or a pinned value must stay out of the
        // graph, where it would pair with a GPU reading from another time.
        defaults.set(true, forKey: DefaultsKey.monitorAlertCPUTemperature)
        temps = monitor.currentPlan(defaults: defaults)
        suite.expect(temps.needCPUTemperature && !temps.needTemperatureGraph,
                     "the CPU-temperature alert reads the CPU without recording the Temperatures graph")
        defaults.set(false, forKey: DefaultsKey.monitorAlertCPUTemperature)
        defaults.set(true, forKey: DefaultsKey.menuBarCPUTemperature)
        temps = monitor.currentPlan(defaults: defaults)
        suite.expect(temps.needCPUTemperature && !temps.needTemperatureGraph,
                     "a CPU temperature pinned to the menu bar records no Temperatures graph")
        defaults.set(false, forKey: DefaultsKey.menuBarCPUTemperature)
        monitor.notchVisible = true
        defaults.set(false, forKey: AppFeature.monitorCPU.availabilityKey)
        temps = monitor.currentPlan(defaults: defaults)
        suite.expect(!temps.needCPUTemperature && temps.needGPUTemperature,
                     "an uninstalled CPU monitor reads no CPU temperature on the System page")
        suite.expect(temps.needTemperatureGraph, "the GPU alone still records the Temperatures graph")
        defaults.set(false, forKey: AppFeature.monitorGPU.availabilityKey)
        suite.expect(!monitor.currentPlan(defaults: defaults).needTemperatureGraph,
                     "without a chip monitor there is no Temperatures graph to record")
        defaults.set(true, forKey: AppFeature.monitorCPU.availabilityKey)
        defaults.set(true, forKey: AppFeature.monitorGPU.availabilityKey)
        monitor.notchVisible = false
    }
}
