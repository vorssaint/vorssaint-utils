// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreAudio
import Foundation

/// Where the Mac's sound goes now, read straight from Core Audio so the
/// island knows about headphones whether or not the mixer is running.
final class NotchOutputRoute: ObservableObject {
    static let shared = NotchOutputRoute()

    /// The headphones' glyph while sound goes to some, nil otherwise.
    @Published private(set) var headphoneSymbol: String?
    private var listening = false

    private init() {}

    /// Follows the default output from now on. Calling it again does nothing.
    func start() {
        guard !listening else { return }
        listening = true
        for selector in [kAudioHardwarePropertyDefaultOutputDevice, kAudioHardwarePropertyDevices] {
            var address = AudioObjectPropertyAddress(mSelector: selector,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in
                self?.refresh()
            }
        }
        refresh()
    }

    private func refresh() {
        let symbol = Self.currentHeadphoneSymbol()
        if symbol != headphoneSymbol { headphoneSymbol = symbol }
    }

    private static func currentHeadphoneSymbol() -> String? {
        var device = AudioObjectID(0)
        guard read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &device),
              device != 0 else { return nil }
        let name = string(device, kAudioObjectPropertyName) ?? ""
        let uid = string(device, kAudioDevicePropertyDeviceUID) ?? ""
        var transport: UInt32 = 0
        _ = read(device, kAudioDevicePropertyTransportType, &transport)
        // The built-in output switched to the headphone jack ('hdpn').
        var source: UInt32 = 0
        let jack = read(device, kAudioDevicePropertyDataSource, &source, scope: kAudioObjectPropertyScopeOutput)
            && source == 0x6864_706E
        let usbAdapter = transport == kAudioDeviceTransportTypeUSB && NotchAccessorySupport.isGenericUSBAudio(name: name)
        let headphones = jack || usbAdapter || MixerRoutingSupport.outputLooksLikeHeadphones(
            name: name, uid: uid, dataSourceName: nil, terminalTypes: terminalTypes(device))
        guard headphones else { return nil }
        let wireless = transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE
        return NotchAccessorySupport.headphoneSymbol(name: name, wireless: wireless)
    }

    private static func terminalTypes(_ device: AudioObjectID) -> [UInt32] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                                                 mScope: kAudioObjectPropertyScopeOutput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var streams = [AudioStreamID](repeating: 0, count: Int(size) / MemoryLayout<AudioStreamID>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &streams) == noErr else { return [] }
        return streams.compactMap { stream in
            var terminal: UInt32 = 0
            return read(stream, kAudioStreamPropertyTerminalType, &terminal) ? terminal : nil
        }
    }

    private static func string(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
        var value: Unmanaged<CFString>?
        guard read(object, selector, &value), let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func read<T>(_ object: AudioObjectID,
                                _ selector: AudioObjectPropertySelector,
                                _ value: inout T,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutablePointer(to: &value) { pointer in
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, UnsafeMutableRawPointer(pointer)) == noErr
        }
    }
}
