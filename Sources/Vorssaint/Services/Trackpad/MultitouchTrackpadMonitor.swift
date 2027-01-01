// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import IOKit

/// Shared bridge to macOS's private MultitouchSupport framework.
///
/// Both Middle Click and Trackpad Gestures need raw trackpad contact frames
/// (finger count, normalized centroid and finger spread). Hosting the device
/// lifecycle, wake observer and IOKit hotplug notifications in one place keeps
/// consumers from registering conflicting callbacks or tearing down each
/// other's devices.
final class MultitouchTrackpadMonitor: ObservableObject {
    static let shared = MultitouchTrackpadMonitor()

    struct Geometry: Equatable {
        let centerX: Float
        let centerY: Float
        let spread: Float
        let points: [TrackpadTouchPoint]
    }

    struct ContactFrame {
        let fingerCount: Int
        let geometry: Geometry?
        let uptime: TimeInterval
    }

    private struct Consumer {
        let id: UUID
        let needsGeometry: Bool
        let handler: (ContactFrame) -> Void
    }

    /// True while at least one consumer is attached but MultitouchSupport
    /// reported no touch devices.
    @Published private(set) var touchDeviceMissing = false

    static var isFrameworkAvailable: Bool { MultitouchBridge.available }

    private let consumersLock = NSLock()
    private var consumers: [Consumer] = []
    private var anyNeedsGeometry = false

    private let deviceLock = NSLock()
    private var deviceList: CFArray?
    private var observers: [Any] = []
    private var hotplugPort: IONotificationPortRef?
    private var hotplugIterators: [io_iterator_t] = []

    private init() {}

    /// Registers a callback invoked on the MultitouchSupport callback thread.
    /// Starts the underlying devices when the first consumer attaches.
    @discardableResult
    func addConsumer(needsGeometry: Bool,
                     handler: @escaping (ContactFrame) -> Void) -> UUID {
        let id = UUID()
        let shouldStart: Bool
        consumersLock.lock()
        let wasEmpty = consumers.isEmpty
        consumers.append(Consumer(id: id, needsGeometry: needsGeometry, handler: handler))
        anyNeedsGeometry = consumers.contains(where: \.needsGeometry)
        shouldStart = wasEmpty
        consumersLock.unlock()
        if shouldStart {
            startDevices()
        }
        return id
    }

    /// Updates whether an existing consumer needs touch geometry computed.
    func setNeedsGeometry(_ needsGeometry: Bool, for id: UUID) {
        consumersLock.lock()
        if let index = consumers.firstIndex(where: { $0.id == id }) {
            let existing = consumers[index]
            consumers[index] = Consumer(id: existing.id,
                                        needsGeometry: needsGeometry,
                                        handler: existing.handler)
            anyNeedsGeometry = consumers.contains(where: \.needsGeometry)
        }
        consumersLock.unlock()
    }

    /// Detaches a consumer and tears down MultitouchSupport when none remain.
    func removeConsumer(_ id: UUID) {
        let shouldStop: Bool
        consumersLock.lock()
        consumers.removeAll { $0.id == id }
        anyNeedsGeometry = consumers.contains(where: \.needsGeometry)
        shouldStop = consumers.isEmpty
        consumersLock.unlock()
        if shouldStop {
            stopDevices()
        }
    }

    fileprivate func handleContactFrame(fingerCount count: Int,
                                        touches: UnsafeMutableRawPointer?) {
        let now = ProcessInfo.processInfo.systemUptime
        consumersLock.lock()
        let snapshot = consumers
        let computeGeometry = anyNeedsGeometry
        consumersLock.unlock()
        guard !snapshot.isEmpty else { return }

        let geometry = computeGeometry
            ? MultitouchBridge.touchGeometry(touches: touches, count: count)
            : nil
        let frame = ContactFrame(fingerCount: count, geometry: geometry, uptime: now)
        for consumer in snapshot {
            consumer.handler(frame)
        }
    }

    // MARK: - Device lifecycle

    private func startDevices() {
        guard MultitouchBridge.available else {
            publishDeviceMissing(true)
            return
        }
        let work = { [weak self] in
            self?.startMultitouchLocked()
            self?.installObservers()
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func stopDevices() {
        let work = { [weak self] in
            self?.removeObservers()
            self?.stopMultitouchLocked()
            self?.publishDeviceMissing(false)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func restartDevices() {
        let hasConsumers = consumersLock.withLock { !consumers.isEmpty }
        guard hasConsumers else { return }
        stopMultitouchLocked()
        startMultitouchLocked()
    }

    private func startMultitouchLocked() {
        deviceLock.lock()
        defer { deviceLock.unlock() }
        guard deviceList == nil else { return }
        guard let list = MultitouchBridge.deviceList() else {
            publishDeviceMissing(true)
            return
        }
        publishDeviceMissing(false)
        deviceList = list
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            MultitouchBridge.register(UnsafeMutableRawPointer(mutating: device),
                                      sharedMultitouchContactCallback)
            MultitouchBridge.start(UnsafeMutableRawPointer(mutating: device))
        }
    }

    private func stopMultitouchLocked() {
        deviceLock.lock()
        let list = deviceList
        deviceList = nil
        deviceLock.unlock()
        guard let list else { return }
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            MultitouchBridge.stop(UnsafeMutableRawPointer(mutating: device))
            MultitouchBridge.unregister(UnsafeMutableRawPointer(mutating: device),
                                        sharedMultitouchContactCallback)
        }
    }

    private func publishDeviceMissing(_ missing: Bool) {
        if Thread.isMainThread {
            if touchDeviceMissing != missing { touchDeviceMissing = missing }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.touchDeviceMissing != missing else { return }
                self.touchDeviceMissing = missing
            }
        }
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification,
                                            object: nil,
                                            queue: .main) { [weak self] _ in
            self?.restartDevices()
        })
        installHotplugObserver()
    }

    private func installHotplugObserver() {
        guard hotplugPort == nil else { return }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        IONotificationPortSetDispatchQueue(port, DispatchQueue.main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        var iterators: [io_iterator_t] = []
        for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let result = IOServiceAddMatchingNotification(
                port,
                notification,
                IOServiceMatching("AppleMultitouchDevice"),
                { context, iterator in
                    guard let context else { return }
                    while case let entry = IOIteratorNext(iterator), entry != 0 {
                        IOObjectRelease(entry)
                    }
                    let monitor = Unmanaged<MultitouchTrackpadMonitor>.fromOpaque(context)
                        .takeUnretainedValue()
                    monitor.restartDevices()
                },
                context,
                &iterator
            )
            guard result == KERN_SUCCESS else {
                if iterator != 0 { IOObjectRelease(iterator) }
                for registered in iterators { IOObjectRelease(registered) }
                IONotificationPortDestroy(port)
                return
            }
            while case let entry = IOIteratorNext(iterator), entry != 0 {
                IOObjectRelease(entry)
            }
            iterators.append(iterator)
        }
        hotplugPort = port
        hotplugIterators = iterators
    }

    private func removeObservers() {
        let center = NSWorkspace.shared.notificationCenter
        for observer in observers {
            center.removeObserver(observer)
        }
        observers = []
        for iterator in hotplugIterators { IOObjectRelease(iterator) }
        hotplugIterators.removeAll()
        if let hotplugPort {
            IONotificationPortDestroy(hotplugPort)
            self.hotplugPort = nil
        }
    }
}

// MARK: - MultitouchSupport dlopen/dlsym bridge

private func sharedMultitouchContactCallback(_ device: UnsafeMutableRawPointer?,
                                             _ touches: UnsafeMutableRawPointer?,
                                             _ count: Int32,
                                             _ timestamp: Double,
                                             _ frame: Int32) -> Int32 {
    MultitouchTrackpadMonitor.shared.handleContactFrame(fingerCount: Int(count), touches: touches)
    return 0
}

private enum MultitouchBridge {
    typealias ContactCallback = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
    ) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback?) -> Void
    private typealias UnregisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback?) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
        RTLD_NOW
    )

    private static let createListFn: CreateListFn? = symbol("MTDeviceCreateList")
    private static let registerFn: RegisterFn? = symbol("MTRegisterContactFrameCallback")
    private static let unregisterFn: UnregisterFn? = symbol("MTUnregisterContactFrameCallback")
    private static let startFn: StartFn? = symbol("MTDeviceStart")
    private static let stopFn: StopFn? = symbol("MTDeviceStop")

    static var available: Bool {
        createListFn != nil && registerFn != nil && startFn != nil && stopFn != nil
    }

    static func deviceList() -> CFArray? {
        guard let createListFn else { return nil }
        let list = createListFn()?.takeRetainedValue()
        guard let list, CFArrayGetCount(list) > 0 else { return nil }
        return list
    }

    static func register(_ device: UnsafeMutableRawPointer, _ callback: ContactCallback?) {
        registerFn?(device, callback)
    }

    static func unregister(_ device: UnsafeMutableRawPointer, _ callback: ContactCallback?) {
        if let unregisterFn {
            unregisterFn(device, callback)
        } else {
            registerFn?(device, nil)
        }
    }

    static func start(_ device: UnsafeMutableRawPointer) {
        startFn?(device, 0)
    }

    static func stop(_ device: UnsafeMutableRawPointer) {
        stopFn?(device)
    }

    private static let touchStride = 96
    private static let touchPositionXOffset = 32
    private static let touchPositionYOffset = 36

    static func touchGeometry(touches: UnsafeMutableRawPointer?,
                              count: Int) -> MultitouchTrackpadMonitor.Geometry? {
        guard let touches, count > 0 else { return nil }
        var points: [TrackpadTouchPoint] = []
        points.reserveCapacity(count)
        var sumX: Float = 0
        var sumY: Float = 0
        for index in 0..<count {
            let base = touches.advanced(by: index * touchStride)
            let x = base.loadUnaligned(fromByteOffset: touchPositionXOffset, as: Float.self)
            let y = base.loadUnaligned(fromByteOffset: touchPositionYOffset, as: Float.self)
            guard x.isFinite, y.isFinite,
                  x >= -0.2, x <= 1.2, y >= -0.2, y <= 1.2 else { return nil }
            points.append(TrackpadTouchPoint(x: x, y: y))
            sumX += x
            sumY += y
        }
        let centerX = sumX / Float(count)
        let centerY = sumY / Float(count)
        var spread: Float = 0
        for point in points {
            let dx = point.x - centerX
            let dy = point.y - centerY
            spread += (dx * dx + dy * dy).squareRoot()
        }
        spread /= Float(count)
        return MultitouchTrackpadMonitor.Geometry(centerX: centerX,
                                                  centerY: centerY,
                                                  spread: spread,
                                                  points: points)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let raw = dlsym(handle, name) else { return nil }
        return unsafeBitCast(raw, to: T.self)
    }
}
