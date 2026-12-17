// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit
import ApplicationServices
import Combine

/// Main-thread input handlers. A background timer refreshes system bindings;
/// only matching shortcuts and horizontal DockSwipes query Space topology.
final class InstantSpacesService: ObservableObject {
    static let shared = InstantSpacesService()

    @Published private(set) var isRunning = false

    private struct Tap {
        let port: CFMachPort
        let source: CFRunLoopSource
    }

    private var keyboardTap: Tap?
    private var keyboardTracksFn = false
    private var swipeTap: Tap?
    private var envelopeTap: Tap?
    private var wakeObserver: NSObjectProtocol?
    private var sleepObserver: NSObjectProtocol?
    private var claimedKeys: Set<Int64> = []
    private var fnPress = InstantSpacesSupport.FnPress()
    private var fnClaimed = false
    private var fnDown: CGEvent?
    private var shortcuts: [LiveSystemShortcut] = []
    private var shortcutRefresh: DispatchSourceTimer?
    private var shortcutGeneration = 0
    private let shortcutQueue = DispatchQueue(label: "com.vorssaint.instant-spaces.shortcuts")
    private var sessionGeneration = 0
    private var swipeNavigation = InstantSpacesSupport.SwipeNavigation()
    private var swipeTravel: DispatchWorkItem?
    private var swipeDeadline: DispatchTime = .now()
    private var swipeSpaces: [UInt64] = []
    private var swipe: InstantSpacesSupport.Swipe?
    private var swipeBuffer = InstantSpacesSupport.SwipeBuffer()
    private var swipeCommitted = false
    private var replacementEvent: CGEvent?
    private var travel: DispatchWorkItem?
    private var travelGeneration = 0

    private init() {
        SessionActivity.shared.onChange { [weak self] active in
            guard let self else { return }
            self.sessionGeneration += 1
            if active { self.syncWithPreferences() } else { self.suspend(replayPending: false) }
        }
        sleepObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.suspend(replayPending: false) }
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            // Sleep can invalidate a Mach port without delivering a timeout.
            self?.suspend(replayPending: false)
            self?.syncWithPreferences()
        }
    }

    private var keyboardEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.instantSpacesKeyboard)
    }

    private var cycleEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.instantSpacesCycleEnabled)
    }

    private var cycleCustom: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.instantSpacesCycleCustom)
    }

    private var cycleShortcut: GlobalShortcut { GlobalShortcutRole.instantSpacesCycle.savedShortcut }

    private var keyboardActive: Bool { keyboardEnabled || cycleEnabled }

    private var swipeEnabled: Bool {
        UserDefaults.standard.bool(forKey: DefaultsKey.instantSpacesTrackpad)
    }

    private var canRun: Bool {
        SessionActivitySupport.tapShouldRun(
            featureWanted: AppFeature.instantSpaces.isAvailable
                && (keyboardActive || swipeEnabled) && InstantSpacesGesture.isSupported,
            accessibilityGranted: AXIsProcessTrusted(),
            sessionIsActive: SessionActivity.shared.isActive)
    }

    func syncWithPreferences() {
        restoreFnPress()
        fnPress = InstantSpacesSupport.FnPress()
        fnClaimed = false
        fnDown = nil
        guard canRun else { suspend(); return }
        if keyboardEnabled { startShortcutRefresh() } else { stopShortcutRefresh() }
        if keyboardTap != nil, keyboardTracksFn != cycleEnabled { removeTap(&keyboardTap) }
        if !keyboardActive {
            removeTap(&keyboardTap)
            claimedKeys.removeAll()
            cancelTravel()
        } else if keyboardTap == nil {
            let types: [UInt32] = cycleEnabled
                ? [10, 11, 12, 14, 1, 2, 3, 4, 6, 7, 22, 25, 26, 27] : [10, 11]
            keyboardTap = makeTap(types: types)
            keyboardTracksFn = cycleEnabled
        }
        if !swipeEnabled {
            discardSwipe(replayPending: true)
            cancelSwipeNavigation()
            removeTap(&swipeTap)
            removeTap(&envelopeTap)
        } else if swipeTap == nil {
            swipeTap = makeTap(types: [30])
            envelopeTap = makeTap(types: [29])
            if envelopeTap == nil { removeTap(&swipeTap) }
            if swipeTap == nil { removeTap(&envelopeTap) }
            setEnvelopeEnabled(false)
        }
        isRunning = (!keyboardActive || keyboardTap != nil) && (!swipeEnabled || swipeTap != nil)
    }

    func suspend(replayPending: Bool = true) {
        if replayPending { restoreFnPress() }
        discardSwipe(replayPending: replayPending)
        stopShortcutRefresh()
        cancelSwipeNavigation()
        fnDown = nil
        fnPress = InstantSpacesSupport.FnPress()
        fnClaimed = false
        cancelTravel()
        resetSwipe()
        removeTap(&keyboardTap)
        removeTap(&swipeTap)
        removeTap(&envelopeTap)
        claimedKeys.removeAll()
        isRunning = false
    }

    private func startShortcutRefresh() {
        guard shortcutRefresh == nil else { return }
        shortcutGeneration += 1
        let generation = shortcutGeneration
        let timer = DispatchSource.makeTimerSource(queue: shortcutQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(25))
        timer.setEventHandler { [weak self] in
            let entries = SymbolicHotKeys.entries(for: InstantSpacesSupport.shortcutIDs)
            DispatchQueue.main.async { self?.acceptShortcuts(entries, generation: generation) }
        }
        shortcutRefresh = timer
        timer.resume()
    }

    private func acceptShortcuts(_ entries: [LiveSystemShortcut]?, generation: Int) {
        guard shortcutGeneration == generation else { return }
        shortcuts = entries ?? []
    }

    private func stopShortcutRefresh() {
        shortcutGeneration += 1
        shortcutRefresh?.cancel()
        shortcutRefresh = nil
        shortcuts = []
    }

    private func makeTap(types: [UInt32]) -> Tap? {
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1) }
        guard let port = MainHandledTap.create(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { proxy, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                return Unmanaged<InstantSpacesService>.fromOpaque(context).takeUnretainedValue()
                    .handle(proxy: proxy, type: type, event: event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        else { return nil }
        MainHandledTap.serve(source)
        CGEvent.tapEnable(tap: port, enable: true)
        return Tap(port: port, source: source)
    }

    private func removeTap(_ tap: inout Tap?) {
        guard let value = tap else { return }
        CGEvent.tapEnable(tap: value.port, enable: false)
        MainHandledTap.retire(value.port, source: value.source)
        tap = nil
    }

    private func setEnvelopeEnabled(_ enabled: Bool) {
        guard let envelopeTap, CGEvent.tapIsEnabled(tap: envelopeTap.port) != enabled else { return }
        CGEvent.tapEnable(tap: envelopeTap.port, enable: enabled)
    }

    private func handle(proxy: CGEventTapProxy?, type: CGEventType,
                        event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // A bounded handler can miss input while its port stays healthy.
            // Reset after a timeout, but ignore intentional envelope disables
            // when the required taps are still healthy.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                guard self.canRun else { self.suspend(); return }
                let required = [self.keyboardTap, self.swipeTap,
                                self.swipe == nil ? nil : self.envelopeTap].compactMap { $0 }
                guard type == .tapDisabledByTimeout || required.contains(where: {
                    !CFMachPortIsValid($0.port) || !CGEvent.tapIsEnabled(tap: $0.port)
                }) else { return }
                self.suspend()
                self.syncWithPreferences()
            }
            return pass
        }
        guard let proxy else { return pass }
        guard event.getIntegerValueField(.eventSourceUserData) != InstantSpacesGesture.marker else {
            return pass
        }
        if !cycleEnabled || !canRun || ShortcutCapture.isCapturing {
            fnPress = InstantSpacesSupport.FnPress()
            fnClaimed = false
            fnDown = nil
        }
        if type == .flagsChanged, cycleEnabled, canRun, !ShortcutCapture.isCapturing {
            if event.getIntegerValueField(.keyboardEventKeycode) == 63 {
                if event.flags.contains(.maskSecondaryFn) {
                    if !fnPress.isDown {
                        fnClaimed = !cycleCustom && GlobalShortcutModifiers(cgFlags: event.flags).isEmpty
                            && NSEvent.pressedMouseButtons == 0
                            && !CGEventSource.buttonState(.combinedSessionState, button: .left)
                            && overviewIsActive() == false
                    }
                    fnPress.begin(flags: event.flags, hasPressedMouseButtons: NSEvent.pressedMouseButtons != 0)
                    if fnClaimed, fnDown == nil {
                        fnDown = event.copy()
                        fnClaimed = fnDown != nil
                    }
                    return fnClaimed ? nil : pass
                } else {
                    if fnClaimed, (cycleCustom || CGEventSource.buttonState(.combinedSessionState, button: .left)
                        || overviewIsActive() != false) { forwardFnDown(proxy: proxy) }
                    let claimed = fnClaimed
                    fnClaimed = false
                    let bare = fnPress.finish()
                    fnDown = nil
                    if claimed, !cycleCustom, bare,
                       !CGEventSource.buttonState(.combinedSessionState, button: .left),
                       overviewIsActive() == false { _ = perform(.cycle) }
                    return claimed ? nil : pass
                }
            }
            fnPress.markChorded()
            forwardFnDown(proxy: proxy)
        } else if type == .keyDown || type == .keyUp || type.rawValue == 14
            || [1, 2, 3, 4, 6, 7, 22, 25, 26, 27].contains(type.rawValue) {
            fnPress.markChorded()
            forwardFnDown(proxy: proxy)
        }
        if type == .keyUp {
            return claimedKeys.remove(event.getIntegerValueField(.keyboardEventKeycode)) != nil ? nil : pass
        }
        if type == .keyDown {
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            if claimedKeys.contains(key), travel != nil
                || event.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }
            if cycleEnabled, cycleCustom, canRun, !ShortcutCapture.isCapturing,
               (!fnPress.isDown || cycleShortcut.syntheticEventFlags.contains(.maskSecondaryFn)),
               cycleShortcut.matches(
                   keyCode: key, modifiers: GlobalShortcutModifiers(cgFlags: event.flags)),
               !CGEventSource.buttonState(.combinedSessionState, button: .left),
               overviewIsActive() == false, perform(.cycle) {
                claimedKeys.insert(key)
                return nil
            }
            // Only read the main-thread snapshot here; WindowServer round trips
            // are refreshed off the event callback, even with System Settings open.
            guard keyboardEnabled, canRun, !ShortcutCapture.isCapturing,
                  let action = InstantSpacesSupport.action(keyCode: key, flags: event.flags,
                                                           shortcuts: shortcuts),
                  !CGEventSource.buttonState(.combinedSessionState, button: .left),
                  overviewIsActive() == false,
                  perform(action) else { return claimedKeys.contains(key) ? nil : pass }
            claimedKeys.insert(key)
            return nil
        }
        return handleSwipe(proxy: proxy, type: type, event: event)
    }

    private func restoreFnPress() {
        if SessionActivity.shared.isActive, let fnDown {
            fnDown.setIntegerValueField(.eventSourceUserData, value: InstantSpacesGesture.marker)
            fnDown.post(tap: .cgSessionEventTap)
        }
        fnDown = nil
        fnClaimed = false
    }

    private func forwardFnDown(proxy: CGEventTapProxy) {
        guard let fnDown else { return }
        fnDown.setIntegerValueField(.eventSourceUserData, value: InstantSpacesGesture.marker)
        _ = MainHandledTap.post(fnDown, through: proxy)
        self.fnDown = nil
        fnClaimed = false
    }

    private func pointerDisplay(_ topology: SpaceWindowBridge.Topology)
        -> SpaceWindowBridge.Topology.DisplayInfo? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        if let display = topology.displays.first(where: {
            $0.displayID.map { CGDisplayBounds($0).contains(point) } ?? false
        }) { return display }
        // With shared Spaces, WindowServer may expose one logical display
        // without a physical UUID. Never guess between several displays.
        return topology.displays.count == 1 ? topology.displays.first : nil
    }

    private func perform(_ action: InstantSpacesSupport.Action) -> Bool {
        cancelSwipeNavigation()
        guard let topology = SpaceWindowBridge.topology(),
              let display = pointerDisplay(topology), let current = display.currentSpace,
              let currentIndex = display.spaces.firstIndex(of: current) else { return false }
        let target: UInt64
        switch action {
        case .cycle:
            guard let destination = InstantSpacesSupport.cycleDestination(
                in: display.spaces, current: current) else { return false }
            target = destination
        case .step(let direction):
            guard let destination = InstantSpacesSupport.destination(
                in: display.spaces, current: current, direction: direction) else {
                cancelTravel()
                return true
            }
            target = destination
        case .desktop(let index):
            let rows = topology.displays.compactMap(\.desktopSpaces)
            guard rows.count == topology.displays.count else { return false }
            let desktops = rows.flatMap { $0 }
            // Keep native handling for a target on another display. Moving
            // the pointer to steer the Dock would interfere with user input.
            guard desktops.indices.contains(index), display.spaces.contains(desktops[index]) else { return false }
            target = desktops[index]
        }
        cancelTravel()
        guard target != current else { return true }
        guard let targetIndex = display.spaces.firstIndex(of: target),
              post(direction: targetIndex > currentIndex ? 1 : -1) else { return false }
        waitForArrival(target: target, previous: current, generation: travelGeneration,
                       deadline: .now() + 1.2, remaining: display.spaces.count, cycling: action == .cycle)
        return true
    }

    private func waitForArrival(target: UInt64, previous: UInt64, generation: Int,
                                deadline: DispatchTime, remaining: Int, cycling: Bool) {
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.travelGeneration == generation else { return }
            self.travel = nil
            guard self.canRun, (cycling ? self.cycleEnabled : self.keyboardEnabled),
                  !ShortcutCapture.isCapturing, remaining > 0,
                  !CGEventSource.buttonState(.combinedSessionState, button: .left),
                  self.overviewIsActive() == false,
                  let topology = SpaceWindowBridge.topology(),
                  let display = self.pointerDisplay(topology), let current = display.currentSpace,
                  let from = display.spaces.firstIndex(of: current),
                  let to = display.spaces.firstIndex(of: target), current != target else { return }
            if current == previous {
                guard DispatchTime.now() < deadline else { return }
                self.waitForArrival(target: target, previous: previous, generation: generation,
                                    deadline: deadline, remaining: remaining, cycling: cycling)
            } else if self.post(direction: to > from ? 1 : -1) {
                self.waitForArrival(target: target, previous: current, generation: generation,
                                    deadline: .now() + 1.2, remaining: remaining - 1, cycling: cycling)
            }
        }
        travel = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.025, execute: work)
    }

    private func cancelTravel() {
        travelGeneration += 1
        travel?.cancel()
        travel = nil
    }

    private func post(direction: Int) -> Bool {
        guard let events = InstantSpacesGesture.events(direction: direction) else { return false }
        for event in events { event.post(tap: .cgSessionEventTap) }
        return true
    }

    private func handleSwipe(proxy: CGEventTapProxy, type: CGEventType,
                             event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        if type.rawValue == 29, swipe != nil {
            if !swipeCommitted { return hold(event, proxy: proxy) ? nil : pass }
            return nil
        }
        guard type.rawValue == 30,
              event.getIntegerValueField(CGEventField(rawValue: 110)!) == 23,
              event.getIntegerValueField(CGEventField(rawValue: 123)!) == 1 else { return pass }
        let phase = event.getIntegerValueField(CGEventField(rawValue: 132)!)
        if phase == 1 {
            guard swipeEnabled, canRun, overviewIsActive() == false,
                  let topology = SpaceWindowBridge.topology(),
                  let display = pointerDisplay(topology), let current = display.currentSpace,
                  display.spaces.contains(current),
                  InstantSpacesGesture.events(direction: -1) != nil,
                  InstantSpacesGesture.events(direction: 1) != nil else { return pass }
            cancelTravel()
            if swipeNavigation.inFlight == nil { cancelSwipeNavigation() }
            resetSwipe()
            swipe = InstantSpacesSupport.Swipe()
            setEnvelopeEnabled(true)
            return hold(event, proxy: proxy) ? nil : pass
        }
        guard swipe != nil else { return pass }
        var direction: Int?
        if phase == 2 {
            direction = swipe?.update(progress: event.getDoubleValueField(CGEventField(rawValue: 124)!))
        } else if phase == 4 {
            direction = swipe?.finish(velocity: event.getDoubleValueField(CGEventField(rawValue: 129)!))
        }
        if let direction {
            if advanceSwipe(direction: direction) {
                swipeCommitted = true
                swipeBuffer.reset()
            } else if !swipeCommitted {
                replay(proxy: proxy)
                resetSwipe()
                return pass
            }
        }
        if phase == 4 || phase == 8 {
            let committed = swipeCommitted
            if !committed { replay(proxy: proxy) }
            resetSwipe()
            guard committed else { return pass }
            if InstantSpacesGesture.augmented {
                // Close the physical stream without another movement; both
                // the CG fields and the mirrored HID payload must agree.
                replacementEvent = InstantSpacesGesture.cleanup(event)
                if let replacementEvent { return Unmanaged.passUnretained(replacementEvent) }
                event.setDoubleValueField(CGEventField(rawValue: 124)!, value: 0)
                event.setDoubleValueField(CGEventField(rawValue: 129)!, value: 0)
                event.setDoubleValueField(CGEventField(rawValue: 130)!, value: 0)
                return pass
            }
            return nil
        }
        return swipeCommitted || hold(event, proxy: proxy) ? nil : pass
    }

    private func hold(_ event: CGEvent, proxy: CGEventTapProxy) -> Bool {
        guard swipeBuffer.hold(event, session: sessionGeneration) else {
            replay(proxy: proxy)
            resetSwipe()
            return false
        }
        return true
    }

    private func replay(proxy: CGEventTapProxy) {
        for event in swipeBuffer.take(session: sessionGeneration) {
            event.setIntegerValueField(.eventSourceUserData, value: InstantSpacesGesture.marker)
            _ = MainHandledTap.post(event, through: proxy)
        }
    }

    private func discardSwipe(replayPending: Bool) {
        if replayPending { restoreSwipePrefix() }
        resetSwipe()
    }

    private func restoreSwipePrefix() {
        let session = SessionActivity.shared.isActive ? sessionGeneration : nil
        for event in swipeBuffer.take(session: session) {
            event.setIntegerValueField(.eventSourceUserData, value: InstantSpacesGesture.marker)
            event.post(tap: .cgSessionEventTap)
        }
    }

    private func cancelSwipeNavigation() {
        swipeTravel?.cancel()
        swipeTravel = nil
        swipeNavigation = InstantSpacesSupport.SwipeNavigation()
        swipeSpaces = []
    }

    private func advanceSwipe(direction: Int? = nil) -> Bool {
        guard swipeEnabled, canRun, !ShortcutCapture.isCapturing,
              !CGEventSource.buttonState(.combinedSessionState, button: .left),
              overviewIsActive() == false,
              let topology = SpaceWindowBridge.topology(), let display = pointerDisplay(topology),
              let current = display.currentSpace else { cancelSwipeNavigation(); return false }
        guard swipeSpaces.isEmpty || swipeSpaces == display.spaces else {
            cancelSwipeNavigation()
            return false
        }
        swipeSpaces = display.spaces
        if let direction {
            guard swipeNavigation.request(direction: direction, spaces: display.spaces, current: current)
            else { return false }
        }
        if let step = swipeNavigation.nextStep(spaces: display.spaces, current: current) {
            guard post(direction: step) else { cancelSwipeNavigation(); return false }
            swipeDeadline = .now() + 1.2
        }
        swipeTravel?.cancel()
        swipeTravel = nil
        if swipeNavigation.inFlight != nil {
            guard DispatchTime.now() < swipeDeadline else { cancelSwipeNavigation(); return false }
            let work = DispatchWorkItem { [weak self] in _ = self?.advanceSwipe() }
            swipeTravel = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.025, execute: work)
        }
        return true
    }

    private func resetSwipe() {
        swipe = nil
        swipeCommitted = false
        swipeBuffer.reset()
        setEnvelopeEnabled(false)
    }

    /// Window names require Screen Recording; owner, layer and bounds do not.
    /// An unreadable overview state leaves the native input path intact.
    private func overviewIsActive() -> Bool? {
        guard let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID)
            as? [[String: Any]] else { return nil }
        let modern = InstantSpacesGesture.augmented
        return windows.contains { window in
            guard let owner = window[kCGWindowOwnerName as String] as? String,
                  let layer = window[kCGWindowLayer as String] as? Int else { return false }
            if !modern { return owner == "Dock" && layer == 18 }
            guard owner == "WindowManager", layer == 18 || layer == 19,
                  let rawBounds = window[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: rawBounds as CFDictionary) else { return false }
            return NSScreen.screens.contains {
                abs($0.frame.width - bounds.width) <= 1 && abs($0.frame.height - bounds.height) <= 1
            }
        }
    }
}
