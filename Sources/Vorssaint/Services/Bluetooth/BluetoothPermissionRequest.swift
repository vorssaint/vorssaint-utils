// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreBluetooth
import Foundation
import IOBluetooth

/// Keep the central manager alive while macOS asks for Bluetooth access.
/// Authorization is independent of whether the Bluetooth radio is on.
final class BluetoothPermissionRequest: NSObject, CBCentralManagerDelegate {
    enum Status: Equatable {
        case notDetermined
        case granted
        case denied
    }

    static let shared = BluetoothPermissionRequest()

    static var status: Status {
        switch CBCentralManager.authorization {
        case .notDetermined: return .notDetermined
        case .allowedAlways: return .granted
        case .denied, .restricted: return .denied
        @unknown default: return .denied
        }
    }

    private var central: CBCentralManager?
    private var callbacks: [(Bool) -> Void] = []
    private var timer: Timer?
    private let permissionQueue = DispatchQueue(label: "com.vorssaint.bluetooth.permission", qos: .userInitiated)

    func request(_ completion: @escaping (Bool) -> Void) {
        let current = Self.status
        guard current == .notDetermined else {
            completion(current == .granted)
            return
        }

        callbacks.append(completion)
        guard central == nil else { return }
        central = CBCentralManager(delegate: self, queue: .main,
                                   options: [CBCentralManagerOptionShowPowerAlertKey: false])
        permissionQueue.async {
            guard Self.status == .notDetermined else { return }
            // This read triggers the macOS prompt and may block until the
            // user answers. Keep it off the device observer's run loop so
            // Dynamic Island and reconnect can process their device events.
            _ = IOBluetoothDevice.pairedDevices()
        }
        // A decision can leave the manager's power state unchanged when
        // the radio is off. Check authorization until macOS answers.
        let deadline = ProcessInfo.processInfo.systemUptime + 120
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            let status = Self.status
            if status != .notDetermined || ProcessInfo.processInfo.systemUptime >= deadline {
                self?.finish(granted: status == .granted)
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard self.central === central else { return }
        let status = Self.status
        if status != .notDetermined || central.state == .unsupported {
            finish(granted: status == .granted)
        }
    }

    private func finish(granted: Bool) {
        timer?.invalidate()
        timer = nil
        central?.delegate = nil
        central = nil
        let completed = callbacks
        callbacks.removeAll()
        for completion in completed { completion(granted) }
    }
}
