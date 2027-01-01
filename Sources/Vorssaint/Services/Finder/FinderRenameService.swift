// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Turns one chosen key combination into Finder's native Rename command and,
/// when asked to, Return into its Open command.
/// Unrelated keys stay on the tap thread's fast path, and the tap only lives
/// while the feature is on and Accessibility is available.
final class FinderRenameService {
    static let shared = FinderRenameService()

    private static let finderBundleID = "com.apple.finder"

    private let routeLock = NSLock()
    private var routeShortcut = GlobalShortcut.finderRenameDefault
    private var routeReturnOpens = false
    /// Touched only on the tap thread.
    private var openPress = FinderRenameSupport.OpenPress()

    private let lifecycleLock = NSLock()
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?
    private var shouldStopTapThread = false
    private var pendingStartAfterStop = false

    private init() {
        SessionActivity.shared.onChange { [weak self] _ in self?.syncWithPreferences() }
    }

    func syncWithPreferences() {
        let shortcut = GlobalShortcut.saved(for: DefaultsKey.finderRenameShortcut,
                                            fallback: .finderRenameDefault)
        let returnOpens = UserDefaults.standard.bool(forKey: DefaultsKey.finderReturnOpens)
        routeLock.withLock {
            routeShortcut = shortcut
            routeReturnOpens = returnOpens
        }
        let enabled = AppFeature.finderRename.isAvailable
            && UserDefaults.standard.bool(forKey: DefaultsKey.finderRenameEnabled)
        if SessionActivitySupport.tapShouldRun(featureWanted: enabled,
                                               accessibilityGranted: AXIsProcessTrusted(),
                                               sessionIsActive: SessionActivity.shared.isActive) {
            // This tap is tail-append, so the WindowServer answers a symbolic
            // hotkey long before the key reaches it: on a taken-over key the
            // claim is what makes the key arrive at all.
            SystemShortcutTakeover.claim(DefaultsKey.finderRenameShortcut, shortcut: shortcut)
            installTap()
        } else {
            removeTap()
        }
    }

    func suspend() {
        removeTap()
    }

    private func installTap() {
        let thread = lifecycleLock.withLock { () -> Thread? in
            if tapThread != nil {
                if shouldStopTapThread { pendingStartAfterStop = true }
                return nil
            }
            shouldStopTapThread = false
            pendingStartAfterStop = false
            let thread = Thread { [weak self] in self?.runEventTap() }
            thread.name = "Vorssaint Finder Rename"
            thread.qualityOfService = .userInteractive
            tapThread = thread
            return thread
        }
        thread?.start()
    }

    private func removeTap() {
        // The claim goes with the tap, so a key held for a rename that is no
        // longer listening — switched off, or suspended for an uninstall —
        // goes back to macOS.
        SystemShortcutTakeover.release(DefaultsKey.finderRenameShortcut)
        let snapshot = lifecycleLock.withLock {
            () -> (runLoop: CFRunLoop?, tap: CFMachPort?, threadExists: Bool) in
            shouldStopTapThread = true
            pendingStartAfterStop = false
            return (tapRunLoop, tap, tapThread != nil)
        }
        if let tap = snapshot.tap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let runLoop = snapshot.runLoop {
            CFRunLoopPerformBlock(runLoop, CFRunLoopMode.commonModes.rawValue) {
                CFRunLoopStop(runLoop)
            }
            CFRunLoopWakeUp(runLoop)
        } else if !snapshot.threadExists {
            lifecycleLock.withLock {
                shouldStopTapThread = false
                tapThread = nil
            }
        }
    }

    private func runEventTap() {
        autoreleasepool {
            let runLoop = CFRunLoopGetCurrent()
            lifecycleLock.withLock { tapRunLoop = runLoop }

            let shouldStop = lifecycleLock.withLock { shouldStopTapThread }
            guard !shouldStop else {
                if clearEventTapThread() { installTap() }
                return
            }

            let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
                | CGEventMask(1 << CGEventType.keyUp.rawValue)
            guard let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap,
                // The Super Key decorates shortcuts before this tap sees them.
                place: .tailAppendEventTap,
                options: .defaultTap,
                eventsOfInterest: mask,
                callback: { _, type, event, userInfo in
                    guard let userInfo else { return Unmanaged.passUnretained(event) }
                    let service = Unmanaged<FinderRenameService>
                        .fromOpaque(userInfo).takeUnretainedValue()
                    return service.route(type: type, event: event)
                },
                userInfo: Unmanaged.passUnretained(self).toOpaque()
            ) else {
                _ = clearEventTapThread()
                // Without a tap nobody answers a taken-over key, so give it
                // back rather than leaving the shortcut dead.
                DispatchQueue.main.async { SystemShortcutTakeover.release(DefaultsKey.finderRenameShortcut) }
                return
            }

            let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            lifecycleLock.withLock {
                self.tap = tap
                runLoopSource = source
            }
            CFRunLoopAddSource(runLoop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)

            if lifecycleLock.withLock({ shouldStopTapThread }) {
                CGEvent.tapEnable(tap: tap, enable: false)
            } else {
                CFRunLoopRun()
            }

            CGEvent.tapEnable(tap: tap, enable: false)
            CFRunLoopRemoveSource(runLoop, source, .commonModes)
            CFMachPortInvalidate(tap)
            if clearEventTapThread() { installTap() }
        }
    }

    private func clearEventTapThread() -> Bool {
        lifecycleLock.withLock {
            let shouldRestart = pendingStartAfterStop
            tap = nil
            runLoopSource = nil
            tapRunLoop = nil
            tapThread = nil
            shouldStopTapThread = false
            pendingStartAfterStop = false
            return shouldRestart
        }
    }

    /// Runs on the tap thread. Every unrelated key returns after an in-memory
    /// comparison; Finder and Accessibility are consulted only for the chosen
    /// combination.
    private func route(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // removeTap() switches the tap off itself, and that is reported
            // here like a disable by the system. A stop under way has nothing
            // to recover: syncing would start the tap again under a suspend().
            let currentTap = lifecycleLock.withLock { shouldStopTapThread ? nil : tap }
            if SessionActivity.shared.isActive, AXIsProcessTrusted(), let currentTap {
                CGEvent.tapEnable(tap: currentTap, enable: true)
            } else if currentTap != nil {
                DispatchQueue.main.async { [weak self] in self?.syncWithPreferences() }
            }
            return Unmanaged.passUnretained(event)
        }
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .keyUp {
            return openPress.up(keyCode) == .open
                ? openEvent(from: event, keyDown: false) : Unmanaged.passUnretained(event)
        }
        guard type == .keyDown else { return Unmanaged.passUnretained(event) }

        let (shortcut, returnOpens) = routeLock.withLock { (routeShortcut, routeReturnOpens) }
        let modifiers = GlobalShortcutModifiers(cgFlags: event.flags)
        if returnOpens, FinderRenameSupport.isOpenKey(keyCode: keyCode, modifiers: modifiers) {
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            switch openPress.down(keyCode, isRepeat: isRepeat, opens: fileViewIsActive()) {
            case .open: return openEvent(from: event, keyDown: true)
            case .swallow: return nil
            case .pass: return Unmanaged.passUnretained(event)
            }
        }
        guard shortcut.matches(keyCode: keyCode, modifiers: modifiers),
              AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == Self.finderBundleID,
              FinderRenameSupport.acceptsFocusedRole(focusedRole(for: front.processIdentifier)),
              let replacement = event.copy()
        else { return Unmanaged.passUnretained(event) }

        replacement.setIntegerValueField(.keyboardEventKeycode, value: Int64(kVK_Return))
        replacement.flags = []
        return Unmanaged.passRetained(replacement)
    }

    /// ⌘↓ is Finder's own key for Open and, unlike ⌘O, sits on the same key in
    /// every keyboard layout. Made from scratch, since a copy of the event
    /// keeps Return as its character and Finder ignores it.
    private func openEvent(from event: CGEvent, keyDown: Bool) -> Unmanaged<CGEvent>? {
        guard let replacement = CGEvent(keyboardEventSource: CGEventSource(event: event),
                                        virtualKey: CGKeyCode(kVK_DownArrow), keyDown: keyDown)
        else { return Unmanaged.passUnretained(event) }
        replacement.flags = [.maskCommand, .maskNumericPad, .maskSecondaryFn]
        return Unmanaged.passRetained(replacement)
    }

    private func fileViewIsActive() -> Bool {
        guard AXIsProcessTrusted(),
              let front = NSWorkspace.shared.frontmostApplication,
              front.bundleIdentifier == Self.finderBundleID
        else { return false }
        return fileViewHasFocus(in: front.processIdentifier)
    }

    /// Asked system-wide: a panel such as Spotlight takes the keyboard while
    /// Finder stays in front and still names its file list as focused.
    private func fileViewHasFocus(in pid: pid_t) -> Bool {
        // No timeout here: on the system-wide element it is the default for
        // every question this process asks.
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(),
                                            kAXFocusedUIElementAttribute as CFString,
                                            &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return false }
        let element = focused as! AXUIElement
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid else { return false }
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role) == .success
        else { return false }
        var window: CFTypeRef?
        let inWindow = AXUIElementCopyAttributeValue(element, kAXWindowAttribute as CFString,
                                                     &window) == .success
        return FinderRenameSupport.isFileView(role: role as? String, inWindow: inWindow)
    }

    private func focusedRole(for pid: pid_t) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString,
                                            &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID()
        else { return nil }
        let element = focused as! AXUIElement
        var role: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString,
                                            &role) == .success,
              let role, CFGetTypeID(role) == CFStringGetTypeID()
        else { return nil }
        return role as? String
    }
}
