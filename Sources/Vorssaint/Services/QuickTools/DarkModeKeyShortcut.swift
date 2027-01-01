// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import Carbon.HIToolbox
import HIDEventSystem

/// Owns the hardware-key binding for the existing Quick Toggles appearance action.
final class DarkModeKeyShortcut: ObservableObject {
    static let shared = DarkModeKeyShortcut()

    @Published private(set) var unavailable = false

    // HID services need the client that enumerated them to stay alive through readback.
    private lazy var keyboardClient = IOHIDEventSystemClientCreateSimpleClient(kCFAllocatorDefault)
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var keyboardMonitor: IOHIDManager?
    private var refreshWork: DispatchWorkItem?
    private var wakeObserver: NSObjectProtocol?
    private var ready = false

    private init() {}

    private var wantsShortcut: Bool {
        AppFeature.quickToggles.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.darkModeMoonKeyEnabled)
    }

    func syncWithPreferences() {
        guard wantsShortcut, Permissions.shared.accessibility else {
            stop()
            unavailable = wantsShortcut
            return
        }
        guard installTapIfNeeded() else {
            stop()
            unavailable = true
            return
        }

        watchKeyboards()
        updateMappings()
    }

    func stop() {
        ready = false
        stopWatchingKeyboards()
        restoreMappings()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes)
        }
        tap = nil
        tapSource = nil
        unavailable = false
    }

    private func installTapIfNeeded() -> Bool {
        if let tap, CGEvent.tapIsEnabled(tap: tap) { return true }
        if tap != nil { stop() }
        let mask = (CGEventMask(1) << CGEventType.keyDown.rawValue)
            | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: Self.keyEvent, userInfo: context
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        tap = port
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return CGEvent.tapIsEnabled(tap: port)
    }

    private static let keyEvent: CGEventTapCallBack = { _, type, event, context in
        let forward = Unmanaged.passUnretained(event)
        guard let context else { return forward }
        let shortcut = Unmanaged<DarkModeKeyShortcut>.fromOpaque(context).takeUnretainedValue()
        if type == .tapDisabledByTimeout {
            if let tap = shortcut.tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return forward
        }
        if type == .tapDisabledByUserInput {
            DispatchQueue.main.async { [weak shortcut] in
                guard let shortcut, let tap = shortcut.tap, !CGEvent.tapIsEnabled(tap: tap) else { return }
                shortcut.stop()
                shortcut.unavailable = shortcut.wantsShortcut
            }
            return forward
        }
        guard shortcut.ready, type == .keyDown || type == .keyUp,
              event.getIntegerValueField(.keyboardEventKeycode) == Int64(kVK_F20)
        else { return forward }

        if type == .keyDown, event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            DispatchQueue.main.async { [weak shortcut] in
                guard shortcut?.ready == true else { return }
                QuickTogglesService.shared.toggleDarkMode()
            }
        }
        return nil
    }

    private var ownedKeyboards: Set<UInt64> {
        get {
            let values = UserDefaults.standard.array(forKey: DefaultsKey.darkModeMoonKeyMappedKeyboards)
            return Set((values as? [NSNumber] ?? []).map(\.uint64Value))
        }
        set {
            let defaults = UserDefaults.standard
            if newValue.isEmpty {
                defaults.removeObject(forKey: DefaultsKey.darkModeMoonKeyMappedKeyboards)
            } else {
                defaults.set(newValue.sorted().map { NSNumber(value: $0) },
                             forKey: DefaultsKey.darkModeMoonKeyMappedKeyboards)
            }
        }
    }

    private func keyboards() -> [UInt64: IOHIDServiceClient]? {
        guard let services = IOHIDEventSystemClientCopyServices(keyboardClient) as? [IOHIDServiceClient] else {
            return nil
        }
        var keyboards: [UInt64: IOHIDServiceClient] = [:]
        for service in services where IOHIDServiceClientConformsTo(
            service, UInt32(kHIDPage_GenericDesktop), UInt32(kHIDUsage_GD_Keyboard)
        ) != 0 {
            if let registryID = IOHIDServiceClientGetRegistryID(service) as? NSNumber {
                keyboards[registryID.uint64Value] = service
            }
        }
        return keyboards
    }

    private func mappings(on service: IOHIDServiceClient) -> [DarkModeKeyMapping.Entry]? {
        guard let value = IOHIDServiceClientCopyProperty(service, DarkModeKeyMapping.property as CFString)
        else { return [] }
        return value as? [DarkModeKeyMapping.Entry]
    }

    private func write(_ mappings: [DarkModeKeyMapping.Entry], on service: IOHIDServiceClient) -> Bool {
        guard IOHIDServiceClientSetProperty(service, DarkModeKeyMapping.property as CFString, mappings as CFArray),
              let readback = self.mappings(on: service) else { return false }
        return DarkModeKeyMapping.matches(readback, mappings)
    }

    private func updateMappings() {
        guard let devices = keyboards(), !devices.isEmpty else {
            ready = false
            unavailable = true
            return
        }
        var owned = ownedKeyboards.intersection(devices.keys)
        for (id, service) in devices {
            guard let current = mappings(on: service),
                  let wanted = DarkModeKeyMapping.enabling(in: current, ownsMapping: owned.contains(id))
            else {
                mappingFailed()
                return
            }
            if DarkModeKeyMapping.matches(current, wanted) { continue }
            owned.insert(id)
            // Record ownership before the write so a partially applied change can be cleared.
            ownedKeyboards = owned
            guard write(wanted, on: service) else {
                mappingFailed()
                return
            }
        }
        ownedKeyboards = owned
        ready = true
        unavailable = false
    }

    private func mappingFailed() {
        ready = false
        restoreMappings()
        unavailable = true
    }

    private func restoreMappings() {
        var owned = ownedKeyboards
        guard !owned.isEmpty, let devices = keyboards() else { return }
        owned = owned.intersection(devices.keys)
        for (id, service) in devices where owned.contains(id) {
            guard let current = mappings(on: service) else { continue }
            let wanted = DarkModeKeyMapping.removingOwnedEntry(from: current)
            if wanted == current || write(wanted, on: service) { owned.remove(id) }
        }
        ownedKeyboards = owned
    }

    private func watchKeyboards() {
        if wakeObserver == nil {
            wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.scheduleRefresh() }
        }
        guard keyboardMonitor == nil else { return }
        let monitor = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        IOHIDManagerSetDeviceMatching(monitor, [
            kIOHIDDeviceUsagePageKey as String: kHIDPage_GenericDesktop,
            kIOHIDDeviceUsageKey as String: kHIDUsage_GD_Keyboard,
        ] as CFDictionary)
        let context = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(monitor, Self.deviceChanged, context)
        IOHIDManagerRegisterDeviceRemovalCallback(monitor, Self.deviceChanged, context)
        IOHIDManagerScheduleWithRunLoop(monitor, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        guard IOHIDManagerOpen(monitor, IOOptionBits(kIOHIDOptionsTypeNone)) == kIOReturnSuccess else {
            IOHIDManagerUnscheduleFromRunLoop(monitor, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            return
        }
        keyboardMonitor = monitor
    }

    private static let deviceChanged: IOHIDDeviceCallback = { context, _, _, _ in
        guard let context else { return }
        Unmanaged<DarkModeKeyShortcut>.fromOpaque(context).takeUnretainedValue().scheduleRefresh()
    }

    private func scheduleRefresh() {
        refreshWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.syncWithPreferences() }
        refreshWork = work
        // The device notification can precede registration of the event-system service.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func stopWatchingKeyboards() {
        refreshWork?.cancel()
        refreshWork = nil
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let keyboardMonitor {
            IOHIDManagerUnscheduleFromRunLoop(keyboardMonitor, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(keyboardMonitor, IOOptionBits(kIOHIDOptionsTypeNone))
            self.keyboardMonitor = nil
        }
    }
}
