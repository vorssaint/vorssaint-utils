// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import Foundation
import IOBluetooth

/// The paired Bluetooth devices connected right now, for the Connected
/// Devices list beside the USB ones. Only names and kinds are kept; addresses
/// stay in the identifier and are never shown.
final class BluetoothDeviceSampler {
    func sample() -> [ConnectedUSBDevice] {
        let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
        return paired.prefix(64).compactMap { device -> ConnectedUSBDevice? in
            guard device.isConnected() else { return nil }
            let name = (device.name ?? device.nameOrAddress ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let address = device.addressString ?? name
            return ConnectedUSBDevice(
                id: "bt-" + address, name: name, vendorName: nil, vendorId: 0, productId: 0, locationId: 0,
                transport: .bluetooth,
                kind: Self.kind(major: device.deviceClassMajor, minor: device.deviceClassMinor, name: name))
        }
    }

    /// The class of device says what it is; Bluetooth LE devices often report
    /// none, so the name is the fallback.
    static func kind(major: BluetoothDeviceClassMajor, minor: BluetoothDeviceClassMinor, name: String) -> ConnectedDeviceKind {
        switch major {
        case 0x04: // audio and video
            return minor == 0x05 ? .speaker : .headphones
        case 0x05: // peripheral
            if minor & 0x0F == 0x02 || minor & 0x0F == 0x01 { return .gamepad }
            if minor & 0x30 == 0x10 { return .keyboard }
            if minor & 0x30 == 0x20 { return name.localizedCaseInsensitiveContains("trackpad") ? .trackpad : .mouse }
        case 0x02:
            return .phone
        case 0x01: // computer
            return minor == 0x07 ? .tablet : minor == 0x06 ? .watch : .computer
        case 0x07:
            return .watch
        default:
            break
        }
        let lower = name.lowercased()
        let guesses: [(ConnectedDeviceKind, [String])] = [
            (.trackpad, ["trackpad"]), (.mouse, ["mouse", "mx master", "mx anywhere"]),
            (.keyboard, ["keyboard", "keys"]), (.gamepad, ["controller", "gamepad", "dualsense", "xbox"]),
            (.headphones, ["airpods", "buds", "headphone", "headset", "wh-", "wf-", "beats", "airdopes"]),
            (.speaker, ["speaker", "stone", "soundlink", "homepod", "echo"]),
            (.watch, ["watch"]), (.tablet, ["ipad"]), (.phone, ["iphone", "pixel", "galaxy", "phone"]),
        ]
        return guesses.first { $0.1.contains(where: lower.contains) }?.0 ?? .other
    }
}
