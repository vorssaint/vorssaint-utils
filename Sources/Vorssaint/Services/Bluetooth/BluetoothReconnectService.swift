// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import CoreBluetooth
import IOBluetooth

/// Observes power for both app-controlled and manual Bluetooth changes.
/// The main queue owns the snapshot. Device queries run on the Bluetooth
/// run loop, where a slow device cannot block Settings or a sleep callback.
final class BluetoothReconnectService: NSObject, CBCentralManagerDelegate {
    private let defaults = UserDefaults.standard
    private var central: CBCentralManager?
    private var devices: BluetoothDeviceObserver?
    private var connectedAddresses = Set<String>()
    private var refresh: DispatchWorkItem?
    private var retry: DispatchWorkItem?

    func start() {
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        central?.delegate = nil
        central = nil
        stopObservingDevices()
        connectedAddresses.removeAll()
    }

    /// Record the snapshot before power goes away, including before an
    /// immediate sleep where another delegate callback may have to wait.
    func rememberBeforePowerOff() {
        guard central != nil, !connectedAddresses.isEmpty else { return }
        savePending(pending.union(connectedAddresses))
    }

    func powerRestored() {
        guard let devices, retry == nil, !pending.isEmpty else { return }
        reconnect(devices, attempt: 0)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === self.central else { return }
        switch central.state {
        case .poweredOn:
            guard devices == nil else { return }
            let observer = BluetoothDeviceObserver { [weak self] in self?.refreshDevices() }
            devices = observer
            observer.start()
            refreshDevices(after: 0)
            powerRestored()
        case .poweredOff:
            rememberBeforePowerOff()
            connectedAddresses.removeAll()
            stopObservingDevices()
        default:
            // A temporary controller reset can precede poweredOff.
            stopObservingDevices()
        }
    }

    private var pending: Set<String> {
        Set(defaults.stringArray(forKey: DefaultsKey.bluetoothReconnectPendingAddresses) ?? [])
    }

    private func savePending(_ addresses: Set<String>) {
        if addresses.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.bluetoothReconnectPendingAddresses)
        } else {
            defaults.set(addresses.sorted(), forKey: DefaultsKey.bluetoothReconnectPendingAddresses)
        }
    }

    private func stopObservingDevices() {
        refresh?.cancel()
        refresh = nil
        retry?.cancel()
        retry = nil
        devices?.stop()
        devices = nil
    }

    private func refreshDevices(after delay: TimeInterval = 0.5) {
        guard let devices else { return }
        refresh?.cancel()
        let task = DispatchWorkItem { [weak self, weak devices] in
            guard let self, let devices, self.devices === devices,
                  BluetoothSleepService.isPoweredOn else { return }
            devices.readConnections { [weak self, weak devices] addresses in
                guard let self, let devices, self.devices === devices,
                      BluetoothSleepService.isPoweredOn else { return }
                self.connectedAddresses = addresses
            }
        }
        refresh = task
        // A manual power-off can deliver disconnect events before its power
        // notification. Give the controller time to publish the new state.
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
    }

    private func reconnect(_ observer: BluetoothDeviceObserver, attempt: Int) {
        // Let macOS do its own reconnection first, then retry devices that
        // are still missing. The last pass only checks the outcome.
        let delays: [TimeInterval] = [1, 6, 12, 6]
        let last = attempt == delays.count - 1
        let task = DispatchWorkItem { [weak self, weak observer] in
            guard let self, let observer, self.devices === observer else { return }
            guard BluetoothSleepService.isPoweredOn else {
                self.retry = nil
                return
            }
            observer.reconnect(self.pending, tryConnecting: !last) { [weak self, weak observer] checked, missing in
                guard let self, let observer, self.devices === observer else { return }
                self.retry = nil
                guard BluetoothSleepService.isPoweredOn else { return }
                // Preserve additional addresses recorded during this pass.
                let finished = last ? checked : checked.subtracting(missing)
                self.savePending(self.pending.subtracting(finished))
                if !last, !self.pending.isEmpty {
                    self.reconnect(observer, attempt: attempt + 1)
                }
            }
        }
        retry = task
        DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt], execute: task)
    }
}

private final class BluetoothDeviceObserver: NSObject {
    private let worker = BluetoothConnectionRunLoop.shared
    private let onChange: () -> Void
    private let lock = NSLock()
    private var stopped = false
    // Notification handles and native device objects stay on the worker.
    private var connection: IOBluetoothUserNotification?
    private var disconnections: [String: IOBluetoothUserNotification] = [:]

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    private var active: Bool {
        lock.withLock { !stopped } && !BluetoothSleepService.isPausedForKeepAwake
    }

    func start() {
        worker.perform { [self] in
            guard active else { return }
            connection = IOBluetoothDevice.register(forConnectNotifications: self,
                                                     selector: #selector(connectionChanged(_:device:)))
        }
    }

    func stop() {
        lock.withLock { stopped = true }
        worker.perform { [self] in
            connection?.unregister()
            connection = nil
            disconnections.values.forEach { $0.unregister() }
            disconnections.removeAll()
        }
    }

    private func observeDisconnection(of device: IOBluetoothDevice, address: String) {
        if disconnections[address] == nil {
            disconnections[address] = device.register(forDisconnectNotification: self,
                                                       selector: #selector(connectionChanged(_:device:)))
        }
    }

    func readConnections(_ completion: @escaping (Set<String>) -> Void) {
        worker.perform { [self] in
            guard active, BluetoothSleepService.isPoweredOn,
                  let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return }
            var connected = Set<String>()
            for device in paired where device.isConnected() {
                guard active, let address = device.addressString else { continue }
                connected.insert(address)
                observeDisconnection(of: device, address: address)
            }
            for address in Set(disconnections.keys).subtracting(connected) {
                disconnections.removeValue(forKey: address)?.unregister()
            }
            DispatchQueue.main.async { [connected] in completion(connected) }
        }
    }

    func reconnect(_ addresses: Set<String>, tryConnecting: Bool,
                   completion: @escaping (_ checked: Set<String>, _ missing: Set<String>) -> Void) {
        worker.perform { [self] in
            guard active, BluetoothSleepService.isPoweredOn,
                  let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
                DispatchQueue.main.async { completion(addresses, addresses) }
                return
            }
            var missing = Set<String>()
            for device in paired {
                guard active, BluetoothSleepService.isPoweredOn else { return }
                guard let address = device.addressString, addresses.contains(address),
                      !device.isConnected() else { continue }
                missing.insert(address)
                if tryConnecting {
                    // HCI page timeout units are 0.625 ms. A callback target
                    // keeps the request asynchronous on this run loop.
                    _ = device.openConnection(BluetoothConnectionCallback.shared, withPageTimeout: 6_400,
                                              authenticationRequired: true)
                }
            }
            DispatchQueue.main.async { [missing] in completion(addresses, missing) }
        }
    }

    @objc private func connectionChanged(_ notification: IOBluetoothUserNotification,
                                         device: IOBluetoothDevice) {
        publishChange()
    }

    private func publishChange() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.active else { return }
            self.onChange()
        }
    }
}

/// Outlives pending HCI requests even if the option is switched off mid-page.
/// The connection observer and the next retry pass read the actual outcome.
private final class BluetoothConnectionCallback: NSObject, IOBluetoothDeviceAsyncCallbacks {
    static let shared = BluetoothConnectionCallback()

    func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
    func remoteNameRequestComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
    func sdpQueryComplete(_ device: IOBluetoothDevice!, status: IOReturn) {}
}
