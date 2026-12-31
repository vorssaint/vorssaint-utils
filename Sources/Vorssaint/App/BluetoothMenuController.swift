// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// One menu bar item that lists the Bluetooth devices paired with this Mac.
/// A click connects or disconnects a device; pairing still belongs to the
/// system Bluetooth menu.
final class BluetoothMenuController: NSObject {
    static let shared = BluetoothMenuController()

    private var statusItem: NSStatusItem?
    private var devices: [BluetoothMenuDevice] = []
    private var refreshTimer: Timer?
    private var isRefreshing = false

    private override init() { super.init() }

    func syncWithPreferences() {
        let enabled = AppFeature.bluetoothMenu.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.bluetoothMenuEnabled)
        guard enabled else {
            stop()
            return
        }
        installStatusItemIfNeeded()
        startRefreshTimerIfNeeded()
        refresh()
    }

    func stop() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
            self.statusItem = nil
        }
        devices = []
    }

    private func installStatusItemIfNeeded() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "VorssaintBluetoothMenu"
        item.behavior = []
        let title = FeatureStrings.bluetoothMenu(L10n.shared.language).pageTitle
        item.button?.image = NSImage(systemSymbolName: "wave.3.right", accessibilityDescription: title)
        item.button?.image?.isTemplate = true
        statusItem = item
        updateMenu()
        item.isVisible = true
    }

    private func startRefreshTimerIfNeeded() {
        guard refreshTimer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    /// Reads the paired list off the main thread; the menu keeps the previous
    /// list when the profiler fails, so one slow call does not empty it.
    private func refresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let result = BoundedProcessRunner.run("/usr/sbin/system_profiler",
                                                 ["SPBluetoothDataType", "-json"],
                                                 timeout: 2,
                                                 maxOutputBytes: 4 * 1024 * 1024)
            let devices = result.status == 0 && !result.timedOut
                ? BluetoothMenuSupport.devices(fromSystemProfilerJSON: result.output)
                : nil
            DispatchQueue.main.async {
                guard let self else { return }
                self.isRefreshing = false
                if let devices { self.devices = devices }
                self.updateMenu()
            }
        }
    }

    private func updateMenu() {
        guard let statusItem else { return }
        let strings = FeatureStrings.bluetoothMenu(L10n.shared.language)
        let menu = NSMenu()
        let rows = BluetoothMenuSupport.rows(devices, disconnectedLabel: strings.disconnected)
        if rows.isEmpty {
            menu.addItem(NSMenuItem(title: strings.noDevices, action: nil, keyEquivalent: ""))
        } else {
            for row in rows {
                let address = BluetoothDeviceActions.isAvailable ? row.address : nil
                let title = BluetoothMenuSupport.menuTitle(row,
                                                           connect: strings.connect,
                                                           disconnect: strings.disconnect,
                                                           canAct: address != nil)
                let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                if let address {
                    item.target = self
                    item.action = #selector(toggleDevice(_:))
                    item.representedObject = address
                }
                menu.addItem(item)
            }
        }
        statusItem.menu = menu
    }

    /// A click is the only step: the row already says whether it connects or
    /// disconnects, and the list refreshes once the framework reports back.
    @objc private func toggleDevice(_ sender: NSMenuItem) {
        guard let address = sender.representedObject as? String,
              let device = devices.first(where: { $0.address == address }) else { return }
        let action = BluetoothDeviceActions.action(isConnected: device.isConnected)
        sender.isEnabled = false
        BluetoothDeviceActions.perform(action, address: address) { [weak self] _ in
            self?.refresh()
        }
    }
}
