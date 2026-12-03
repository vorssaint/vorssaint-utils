// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices

/// An opt-in fallback for apps that leave the native fullscreen menu reveal active.
final class NotchFullscreenCursorGuard {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var resolve: ((CGPoint) -> CGPoint?)?
    private var primaryTop: CGFloat = 0
    private var cachedPID: pid_t?
    private var preference: (key: String, domain: String)?

    func start(primaryTop: CGFloat, resolve: @escaping (CGPoint) -> CGPoint?) {
        self.primaryTop = primaryTop
        self.resolve = resolve
        guard tap == nil, AXIsProcessTrusted() else { return }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(1 << CGEventType.mouseMoved.rawValue), callback: { _, type, event, context in
                if let context {
                    Unmanaged<NotchFullscreenCursorGuard>.fromOpaque(context).takeUnretainedValue().handle(type, event)
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        guard let loopSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return
        }
        tap = port
        source = loopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), loopSource, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil
        tap = nil
        resolve = nil
        cachedPID = nil
        preference = nil
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap, AXIsProcessTrusted() { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        guard let resolve else { return }
        Self.adjustMovement(type, event, primaryTop: primaryTop, resolve: resolve, canMove: {
            guard NSEvent.pressedMouseButtons == 0, let app = NSWorkspace.shared.frontmostApplication else { return false }
            return !handlesHover(app)
        }, warp: { CGWarpMouseCursorPosition($0) == .success })
    }

    static func adjustMovement(_ type: CGEventType, _ event: CGEvent, primaryTop: CGFloat,
                               resolve: (CGPoint) -> CGPoint?, canMove: () -> Bool, warp: (CGPoint) -> Bool) {
        guard type == .mouseMoved else { return }
        let point = CGPoint(x: event.location.x, y: primaryTop - event.location.y)
        guard let target = resolve(point), canMove() else { return }
        let location = CGPoint(x: target.x, y: primaryTop - target.y)
        // A warp alone leaves the original edge move in the event stream.
        guard warp(location) else { return }
        event.location = location
        event.setIntegerValueField(.mouseEventDeltaY, value: 0)
    }

    private func handlesHover(_ app: NSRunningApplication) -> Bool {
        if cachedPID != app.processIdentifier {
            cachedPID = app.processIdentifier
            preference = nil
            if let url = app.bundleURL, let domain = app.bundleIdentifier,
               let key = Bundle(url: url)?.object(forInfoDictionaryKey: "VorssaintFullscreenHoverPreferenceKey") as? String,
               !key.isEmpty {
                preference = (key, domain)
            }
        }
        guard let preference else { return false }
        return Self.appHandlesHover(CFPreferencesCopyAppValue(preference.key as CFString, preference.domain as CFString))
    }

    static func appHandlesHover(_ value: CFPropertyList?) -> Bool {
        guard let value, CFGetTypeID(value) == CFBooleanGetTypeID() else { return false }
        return (value as? Bool) == true
    }

    static func destination(at point: CGPoint, screen: CGRect, visibleIsland: CGRect?, expanded: Bool,
                            compactInset: CGFloat) -> CGPoint? {
        guard let frame = visibleIsland, !frame.isEmpty, abs(frame.maxY - screen.maxY) < 1,
              point.x >= max(frame.minX, screen.minX), point.x < min(frame.maxX, screen.maxX),
              point.y <= screen.maxY else { return nil }
        let inset = expanded ? min(8, frame.height - 1) : compactInset
        let y = screen.maxY - inset
        guard inset > 0, y >= screen.minY, point.y > y else { return nil }
        return CGPoint(x: point.x, y: y)
    }
}
