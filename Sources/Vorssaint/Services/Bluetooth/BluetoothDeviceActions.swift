// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOBluetooth
import IOKit

/// What a click on a device does. A connected device offers to disconnect, a
/// paired one to connect, so the menu never has to ask.
enum BluetoothDeviceAction: Equatable {
    case connect
    case disconnect
}

enum BluetoothDeviceActionResult: Equatable {
    case done
    case notFound
    case unsupported
    case failed
}

enum BluetoothDeviceActions {
    /// Resolved once: without the framework the menu still lists devices, but
    /// offers no action rather than a click that cannot work.
    static let isAvailable = NSClassFromString("IOBluetoothDevice") != nil

    static func action(isConnected: Bool) -> BluetoothDeviceAction {
        isConnected ? .disconnect : .connect
    }

    /// Runs the change off the main thread; connecting blocks inside the
    /// framework until the device answers or the attempt gives up.
    static func perform(_ action: BluetoothDeviceAction,
                        address: String,
                        completion: @escaping (BluetoothDeviceActionResult) -> Void) {
        guard isAvailable else {
            DispatchQueue.main.async { completion(.unsupported) }
            return
        }
        BluetoothRunLoop.shared.perform {
            guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
                DispatchQueue.main.async { completion(.unsupported) }
                return
            }
            guard let device = devices.first(where: { $0.addressString == address }) else {
                DispatchQueue.main.async { completion(.notFound) }
                return
            }
            let status: IOReturn
            switch action {
            case .connect: status = device.openConnection()
            case .disconnect: status = device.closeConnection()
            }
            let result: BluetoothDeviceActionResult = status == kIOReturnSuccess ? .done : .failed
            DispatchQueue.main.async { completion(result) }
        }
    }
}
