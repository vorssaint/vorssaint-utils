// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import IOKit

/// Contact frames and haptics from every trackpad, through MultitouchSupport.
/// The framework is private and loaded at runtime: a macOS without one of the
/// calls leaves the feature off instead of crashing.
///
/// Middle click reads touches as well and keeps its own reader. Each device
/// list is its own set of device objects, so neither stops the other's.
final class TrackpadContactReader {
    struct Pad {
        /// Identifies the pad in a frame callback.
        let key: UInt
        /// The hardware's own id, which haptics are addressed by.
        let deviceID: UInt64
        let surface: TrackpadSurface
    }

    /// Runs on the framework's thread for every frame.
    static var onFrame: ((UInt, [TrackpadContact]) -> Void)?

    private(set) var pads: [Pad] = []
    /// Owns the device objects the callbacks are registered on.
    private var list: CFArray?
    private var observers: [NSObjectProtocol] = []
    private var hotplugPort: IONotificationPortRef?
    private var hotplugIterators: [io_iterator_t] = []
    private var restart: DispatchWorkItem?
    /// Called on the main thread once the set of pads was rebuilt.
    var onPadsChanged: (() -> Void)?

    static var isSupported: Bool { Bridge.isComplete }

    func start() {
        guard list == nil, Bridge.isComplete else { return }
        open()
        observe()
    }

    func stop() {
        restart?.cancel()
        restart = nil
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
        for iterator in hotplugIterators { IOObjectRelease(iterator) }
        hotplugIterators = []
        if let hotplugPort { IONotificationPortDestroy(hotplugPort) }
        hotplugPort = nil
        close()
    }

    private func open() {
        guard let devices = Bridge.createList?()?.takeRetainedValue() else { return }
        list = devices
        for index in 0..<CFArrayGetCount(devices) {
            guard let raw = CFArrayGetValueAtIndex(devices, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            var width: Int32 = 0
            var height: Int32 = 0
            _ = Bridge.surface?(device, &width, &height)
            // Reported in hundredths of a millimetre.
            var surface = TrackpadSurface.typical
            if width > 0, height > 0 {
                surface = TrackpadSurface(width: Double(width) / 100, height: Double(height) / 100)
            }
            guard surface.width >= TrackpadSurface.narrowestTrackpad else { continue }
            var identifier: UInt64 = 0
            _ = Bridge.deviceID?(device, &identifier)
            pads.append(Pad(key: UInt(bitPattern: device), deviceID: identifier, surface: surface))
        }
        // The service has to know the pads before their first frame arrives.
        onPadsChanged?()
        for pad in pads {
            guard let device = UnsafeMutableRawPointer(bitPattern: pad.key) else { continue }
            Bridge.register?(device, trackpadEdgeFrame)
            Bridge.start?(device, 0)
        }
    }

    private func close() {
        for pad in pads {
            guard let device = UnsafeMutableRawPointer(bitPattern: pad.key) else { continue }
            Bridge.unregister?(device, trackpadEdgeFrame)
            Bridge.stop?(device)
        }
        pads = []
        list = nil
    }

    /// Pads come and go with sleep, Bluetooth and cables, in bursts.
    private func scheduleRestart() {
        restart?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.list != nil || self.hotplugPort != nil else { return }
            self.close()
            self.open()
            if self.pads.isEmpty { self.onPadsChanged?() }
        }
        restart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func observe() {
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                self?.scheduleRestart()
            })
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        hotplugPort = port
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port, notification, IOServiceMatching("AppleMultitouchDevice"),
                { context, iterator in
                    TrackpadContactReader.drain(iterator)
                    guard let context else { return }
                    Unmanaged<TrackpadContactReader>.fromOpaque(context).takeUnretainedValue().scheduleRestart()
                },
                Unmanaged.passUnretained(self).toOpaque(), &iterator)
            guard result == KERN_SUCCESS else { continue }
            // Reading what is already there is what arms the notification.
            Self.drain(iterator)
            hotplugIterators.append(iterator)
        }
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let entry = IOIteratorNext(iterator), entry != 0 { IOObjectRelease(entry) }
    }

    /// One touch record is 96 bytes. Only these fields are read, and a value
    /// outside its range means the layout moved, so the whole frame is dropped.
    fileprivate static func contacts(in touches: UnsafeMutableRawPointer?, count: Int) -> [TrackpadContact]? {
        guard count > 0 else { return [] }
        guard let touches, count <= 32 else { return nil }
        var result: [TrackpadContact] = []
        result.reserveCapacity(count)
        for index in 0..<count {
            let record = touches.advanced(by: index * 96)
            let state = record.loadUnaligned(fromByteOffset: 20, as: Int32.self)
            let x = record.loadUnaligned(fromByteOffset: 32, as: Float.self)
            let y = record.loadUnaligned(fromByteOffset: 36, as: Float.self)
            let weight = record.loadUnaligned(fromByteOffset: 48, as: Float.self)
            let length = record.loadUnaligned(fromByteOffset: 60, as: Float.self)
            guard (0...7).contains(state), x.isFinite, y.isFinite, weight.isFinite, length.isFinite,
                  (-0.2...1.2).contains(x), (-0.2...1.2).contains(y) else { return nil }
            // 0 and 7 are off the surface; 3 and 4 are landing and pressed.
            guard state != 0, state != 7 else { continue }
            result.append(TrackpadContact(id: record.loadUnaligned(fromByteOffset: 16, as: Int32.self),
                                          x: Double(x), y: Double(y),
                                          pressed: state == 3 || state == 4,
                                          length: Double(length), weight: Double(weight)))
        }
        return result
    }

    fileprivate enum Bridge {
        typealias Frame = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32,
                                          Double, Int32) -> Int32
        typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
        typealias Callback = @convention(c) (UnsafeMutableRawPointer, Frame) -> Void
        typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
        typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Void
        typealias Surface = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>,
                                            UnsafeMutablePointer<Int32>) -> Int32
        typealias DeviceID = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
        typealias CreateActuator = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
        typealias Actuator = @convention(c) (CFTypeRef) -> Int32
        typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

        private static let library = dlopen(
            "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)

        static let createList: CreateList? = symbol("MTDeviceCreateList")
        static let register: Callback? = symbol("MTRegisterContactFrameCallback")
        static let unregister: Callback? = symbol("MTUnregisterContactFrameCallback")
        static let start: Start? = symbol("MTDeviceStart")
        static let stop: Stop? = symbol("MTDeviceStop")
        static let surface: Surface? = symbol("MTDeviceGetSensorSurfaceDimensions")
        static let deviceID: DeviceID? = symbol("MTDeviceGetDeviceID")
        static let createActuator: CreateActuator? = symbol("MTActuatorCreateFromDeviceID")
        static let openActuator: Actuator? = symbol("MTActuatorOpen")
        static let closeActuator: Actuator? = symbol("MTActuatorClose")
        static let actuate: Actuate? = symbol("MTActuatorActuate")

        static var isComplete: Bool {
            createList != nil && register != nil && unregister != nil && start != nil && stop != nil
        }

        private static func symbol<T>(_ name: String) -> T? {
            guard let library, let pointer = dlsym(library, name) else { return nil }
            return unsafeBitCast(pointer, to: T.self)
        }
    }
}

private func trackpadEdgeFrame(_ device: UnsafeMutableRawPointer?, _ touches: UnsafeMutableRawPointer?,
                               _ count: Int32, _ timestamp: Double, _ frame: Int32) -> Int32 {
    if let device, let contacts = TrackpadContactReader.contacts(in: touches, count: Int(count)) {
        TrackpadContactReader.onFrame?(UInt(bitPattern: device), contacts)
    }
    return 0
}

/// Ticks felt under the finger. AppKit's performer only answers the active
/// app, so the pad's own actuator is asked first. Main thread only.
final class TrackpadTicker {
    private typealias Bridge = TrackpadContactReader.Bridge
    private var actuators: [UInt64: CFTypeRef] = [:]
    private var lastTick = 0.0

    func tick(_ strength: TrackpadHaptics, on deviceID: UInt64) {
        let now = ProcessInfo.processInfo.systemUptime
        // Faster than this the ticks blur into a buzz.
        guard strength != .off, now - lastTick >= 0.02 else { return }
        lastTick = now
        play(Self.waveform(strength), on: deviceID)
    }

    /// A firm one for something that happened once.
    func thump(_ strength: TrackpadHaptics, on deviceID: UInt64) {
        guard strength != .off else { return }
        play(Self.waveform(.strong), on: deviceID)
    }

    func stop() {
        for actuator in actuators.values { _ = Bridge.closeActuator?(actuator) }
        actuators = [:]
    }

    private static func waveform(_ strength: TrackpadHaptics) -> Int32 {
        switch strength {
        case .off, .light: return 3
        case .medium: return 4
        case .strong: return 6
        }
    }

    private func play(_ waveform: Int32, on deviceID: UInt64) {
        for _ in 0..<2 {
            guard let actuator = actuator(for: deviceID) else { break }
            if Bridge.actuate?(actuator, waveform, 0, 0, 0) == KERN_SUCCESS { return }
            // A pad that slept invalidates its actuator; one fresh try.
            _ = Bridge.closeActuator?(actuator)
            actuators[deviceID] = nil
        }
        NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
    }

    private func actuator(for deviceID: UInt64) -> CFTypeRef? {
        if let open = actuators[deviceID] { return open }
        guard deviceID != 0, Bridge.actuate != nil,
              let created = Bridge.createActuator?(deviceID)?.takeRetainedValue(),
              Bridge.openActuator?(created) == KERN_SUCCESS else { return nil }
        actuators[deviceID] = created
        return created
    }
}
