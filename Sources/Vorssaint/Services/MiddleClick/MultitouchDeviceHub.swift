// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Foundation
import IOKit

/// Shared owner of MultitouchSupport contact callbacks and AppleMultitouchDevice
/// hotplug/wake observers. MultitouchSupport only keeps a single callback per
/// device, so features that read trackpad touches (Middle Click, Radial Menu
/// tap, Touchpad Control) register listeners here instead of overwriting one
/// another. Starts on first active listener and tears down completely on last
/// unregister.
final class MultitouchDeviceHub: ObservableObject {
    static let shared = MultitouchDeviceHub()

    enum ListenerID: Hashable {
        case middleClick
        case touchpadControl
    }

    typealias ContactHandler = (_ fingerCount: Int, _ touches: UnsafeMutableRawPointer?) -> Void

    /// True while at least one listener is active and MultitouchSupport
    /// reported no readable trackpad device.
    @Published private(set) var touchDeviceMissing = false

    var isSupported: Bool { Multitouch.available }

    private let listenersLock = NSLock()
    private var listeners: [ListenerID: ContactHandler] = [:]
    private var isActive = false
    private var deviceList: CFArray?
    private var observers: [Any] = []
    private var hotplugPort: IONotificationPortRef?
    private var hotplugIterators: [io_iterator_t] = []

    private init() {}

    func register(id: ListenerID, handler: @escaping ContactHandler) {
        listenersLock.withLock {
            listeners[id] = handler
        }
        let syncLifecycle = { [self] in
            let hasListeners = listenersLock.withLock { !listeners.isEmpty }
            guard hasListeners, !isActive else { return }
            guard Multitouch.available else {
                setTouchDeviceMissing(true)
                return
            }
            isActive = true
            startMultitouch()
            installObservers()
        }
        if Thread.isMainThread {
            syncLifecycle()
        } else {
            DispatchQueue.main.async(execute: syncLifecycle)
        }
    }

    func unregister(id: ListenerID) {
        _ = listenersLock.withLock {
            listeners.removeValue(forKey: id)
        }
        let syncLifecycle = { [self] in
            let empty = listenersLock.withLock { listeners.isEmpty }
            guard empty else { return }
            stop()
        }
        if Thread.isMainThread {
            syncLifecycle()
        } else {
            DispatchQueue.main.async(execute: syncLifecycle)
        }
    }

    func stop() {
        isActive = false
        stopMultitouch()
        removeObservers()
        setTouchDeviceMissing(false)
    }

    private func setTouchDeviceMissing(_ missing: Bool) {
        if Thread.isMainThread {
            if touchDeviceMissing != missing { touchDeviceMissing = missing }
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.touchDeviceMissing != missing else { return }
                self.touchDeviceMissing = missing
            }
        }
    }

    /// Trackpads come and go across sleep and Bluetooth: drop every contact
    /// registration and rebuild from the current device list.
    private func restartMultitouch() {
        guard isActive else { return }
        stopMultitouch()
        startMultitouch()
    }

    private func startMultitouch() {
        guard deviceList == nil else { return }
        guard let list = Multitouch.deviceList() else {
            setTouchDeviceMissing(true)
            return
        }
        setTouchDeviceMissing(false)
        deviceList = list
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            Multitouch.register(UnsafeMutableRawPointer(mutating: device), multitouchHubContactCallback)
            Multitouch.start(UnsafeMutableRawPointer(mutating: device))
        }
    }

    private func stopMultitouch() {
        guard let list = deviceList else { return }
        for index in 0..<CFArrayGetCount(list) {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            Multitouch.stop(UnsafeMutableRawPointer(mutating: device))
            Multitouch.register(UnsafeMutableRawPointer(mutating: device), nil)
        }
        deviceList = nil
    }

    private func installObservers() {
        guard observers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification,
                                            object: nil,
                                            queue: .main) { [weak self] _ in
            self?.restartMultitouch()
        })
        installHotplugObserver()
    }

    /// Rebuild on both arrivals and removals, so unplugging the last trackpad
    /// releases its contacts and shows the same warning as starting without one.
    /// If notification registration fails, the current trackpad still works.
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
                    let hub = Unmanaged<MultitouchDeviceHub>.fromOpaque(context).takeUnretainedValue()
                    hub.restartMultitouch()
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
            // Drain the existing devices or the notification never arms.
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

    fileprivate func contactFrame(fingerCount count: Int,
                                  touches: UnsafeMutableRawPointer?) {
        let activeHandlers = listenersLock.withLock { Array(listeners.values) }
        for handler in activeHandlers {
            handler(count, touches)
        }
    }
}

private func multitouchHubContactCallback(_ device: UnsafeMutableRawPointer?,
                                          _ touches: UnsafeMutableRawPointer?,
                                          _ count: Int32,
                                          _ timestamp: Double,
                                          _ frame: Int32) -> Int32 {
    MultitouchDeviceHub.shared.contactFrame(fingerCount: Int(count), touches: touches)
    return 0
}

/// dlopen/dlsym bridge to MultitouchSupport. Everything is optional: a macOS
/// build without the framework or its symbols makes `available` false and the
/// features stay off instead of crashing.
enum Multitouch {
    typealias ContactCallback = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
    ) -> Int32
    private typealias CreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias RegisterFn = @convention(c) (UnsafeMutableRawPointer, ContactCallback?) -> Void
    private typealias StartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
    private typealias StopFn = @convention(c) (UnsafeMutableRawPointer) -> Void

    private static let handle: UnsafeMutableRawPointer? = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
        RTLD_NOW
    )

    private static let createListFn: CreateListFn? = symbol("MTDeviceCreateList")
    private static let registerFn: RegisterFn? = symbol("MTRegisterContactFrameCallback")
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

    static func start(_ device: UnsafeMutableRawPointer) {
        startFn?(device, 0)
    }

    static func stop(_ device: UnsafeMutableRawPointer) {
        stopFn?(device)
    }

    /// The canonical touch record layout every multitouch utility relies on
    /// (96-byte stride; normalized position floats at offsets 32/36),
    /// unchanged for over a decade. Only those two floats are read, and any
    /// value outside the pad's normalized range means the layout moved: the
    /// frame reports no position and gesture detection stands down for the
    /// touch instead of misfiring.
    private static let touchStride = 96
    private static let touchPositionXOffset = 32
    private static let touchPositionYOffset = 36

    /// Centroid plus spread (mean distance of the touches from the centroid):
    /// the spread is what separates a still tap from a pinch, whose centroid
    /// barely moves.
    static func touchGeometry(touches: UnsafeMutableRawPointer?,
                              count: Int) -> (center: (x: Float, y: Float), spread: Float)? {
        guard let touches, count > 0, count <= 32 else { return nil }
        var sumX: Float = 0
        var sumY: Float = 0
        for index in 0..<count {
            let base = touches.advanced(by: index * touchStride)
            let x = base.loadUnaligned(fromByteOffset: touchPositionXOffset, as: Float.self)
            let y = base.loadUnaligned(fromByteOffset: touchPositionYOffset, as: Float.self)
            guard x.isFinite, y.isFinite,
                  x >= -0.2, x <= 1.2, y >= -0.2, y <= 1.2 else { return nil }
            sumX += x
            sumY += y
        }
        let centerX = sumX / Float(count)
        let centerY = sumY / Float(count)
        var spread: Float = 0
        for index in 0..<count {
            let base = touches.advanced(by: index * touchStride)
            let x = base.loadUnaligned(fromByteOffset: touchPositionXOffset, as: Float.self)
            let y = base.loadUnaligned(fromByteOffset: touchPositionYOffset, as: Float.self)
            let dx = x - centerX
            let dy = y - centerY
            spread += (dx * dx + dy * dy).squareRoot()
        }
        spread /= Float(count)
        return ((centerX, centerY), spread)
    }

    private static func symbol<T>(_ name: String) -> T? {
        guard let handle, let raw = dlsym(handle, name) else { return nil }
        return unsafeBitCast(raw, to: T.self)
    }
}
