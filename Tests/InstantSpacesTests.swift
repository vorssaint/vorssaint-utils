// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

enum InstantSpacesTests {
    enum SymbolicHotKeys {
        static var table: [LiveSystemShortcut]?
        static var reads: [Set<Int32>] = []
        static func entries(for ids: Set<Int32>) -> [LiveSystemShortcut]? {
            reads.append(ids)
            return table?.filter { ids.contains($0.id) }
        }
    }

    enum NSEvent { static var pressedMouseButtons = 0 }
    enum ShortcutCapture { static var isCapturing = false }
    enum GesturePreferences {
        static var reads = 0
        @discardableResult
        static func CFPreferencesSynchronize(_ application: CFString, _ user: CFString, _ host: CFString) -> Bool {
            true
        }
        static func CFPreferencesCopyAppValue(_ key: CFString, _ application: CFString) -> CFPropertyList? {
            reads += 1
            return reads.isMultiple(of: 2) ? kCFBooleanFalse : kCFBooleanTrue
        }
    }
    enum CGEventSource {
        static var dragging = false
        static func buttonState(_ state: CGEventSourceStateID, button: CGMouseButton) -> Bool { dragging }
    }

    class KeyboardFixture {
        struct Tap { let port: CFMachPort }
        var keyboardTap: Tap?
        var swipeTap: Tap?
        var envelopeTap: Tap?
        var swipe: InstantSpacesSupport.Swipe?
        var cycleEnabled = false
        var cycleCustom = false
        var cycleShortcut = GlobalShortcut.instantSpacesCycleDefault
        var fnPress = InstantSpacesSupport.FnPress()
        var fnClaimed = false
        var fnDown: CGEvent?
        var forwardedFlags: [CGEventFlags] = []
        var shortcutGeneration = 1
        var keyboardEnabled = true
        var canRun = true
        var claimedKeys: Set<Int64> = []
        var travel: DispatchWorkItem?
        // The callback uses only this snapshot; refreshes are driven separately.
        var shortcuts = [LiveSystemShortcut(id: 81, keyCode: 124, flags: .maskControl, enabled: true)]
        var overview = false
        var actions: [InstantSpacesSupport.Action] = []
        var suspensions = 0
        var synchronizations = 0
        func suspend() { suspensions += 1 }
        func syncWithPreferences() { synchronizations += 1 }
        func overviewIsActive() -> Bool? { overview }
        func perform(_ action: InstantSpacesSupport.Action) -> Bool { actions.append(action); return true }
        func handleSwipe(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
            Unmanaged.passUnretained(event)
        }
    }

    enum SessionActivity {
        static let shared = State()
        final class State { var isActive = true }
    }
    class TeardownFixture {
        var swipeBuffer = InstantSpacesSupport.SwipeBuffer()
        var sessionGeneration = 1
        var swipe: InstantSpacesSupport.Swipe? = .init()
        var swipeCommitted = false
        var posted: [CGEvent] = []
        var envelope = true
        func setEnvelopeEnabled(_ enabled: Bool) { envelope = enabled }
    }

    static func run(_ suite: TestSuite) {
        delayedSwipeAndTeardown(suite)
        keyboardRefresh(suite)
        let bindings = [
            LiveSystemShortcut(id: 79, keyCode: 123, flags: .maskControl, enabled: true),
            LiveSystemShortcut(id: 81, keyCode: 124, flags: .maskAlternate, enabled: false),
            LiveSystemShortcut(id: 118, keyCode: 18, flags: .maskControl, enabled: true),
            LiveSystemShortcut(id: 119, keyCode: 19, flags: [], enabled: true),
        ]
        suite.expect(InstantSpacesSupport.action(keyCode: 123, flags: .maskControl,
                                                 shortcuts: bindings) == .step(-1),
                     "enabled system shortcuts keep their configured modifiers")
        suite.expect(InstantSpacesSupport.action(keyCode: 123, flags: [.maskControl, .maskCommand],
                                                 shortcuts: bindings) == nil,
                     "an extra modifier leaves other applications' shortcuts alone")
        suite.expect(InstantSpacesSupport.action(keyCode: 124, flags: .maskAlternate,
                                                 shortcuts: bindings) == nil,
                     "disabled system shortcuts are never intercepted")
        suite.expect(InstantSpacesSupport.action(keyCode: 18, flags: .maskControl,
                                                 shortcuts: bindings) == .desktop(0),
                     "direct desktop shortcuts keep system numbering")
        suite.expect(InstantSpacesSupport.action(keyCode: 19, flags: [], shortcuts: bindings) == nil,
                     "unmodified number keys remain usable for typing")
        suite.expect(InstantSpacesSupport.action(keyCode: 123, flags: .maskControl, shortcuts: []) == nil,
                     "an unavailable system shortcut table fails open")
        let fn = [LiveSystemShortcut(id: 79, keyCode: 123,
                                    flags: [.maskControl, .maskSecondaryFn], enabled: true)]
        suite.expect(InstantSpacesSupport.action(keyCode: 123, flags: .maskControl, shortcuts: fn) == nil
            && InstantSpacesSupport.action(keyCode: 123, flags: [.maskControl, .maskSecondaryFn],
                                            shortcuts: fn) == .step(-1),
                     "an explicitly configured Fn modifier is required")

        var fnPress = InstantSpacesSupport.FnPress()
        fnPress.begin(flags: .maskSecondaryFn)
        suite.expect(fnPress.finish() && !fnPress.finish(), "bare Fn fires exactly once on release")
        fnPress.begin(flags: .maskSecondaryFn)
        fnPress.markChorded()
        fnPress.begin(flags: .maskSecondaryFn)
        suite.expect(!fnPress.finish(), "repeat flags do not revive an Fn chord")
        fnPress.begin(flags: .maskSecondaryFn, hasPressedMouseButtons: true)
        suite.expect(!fnPress.finish(), "a pre-held mouse button disqualifies a bare Fn press")
        fnPress.begin(flags: [.maskSecondaryFn, .maskShift])
        suite.expect(!fnPress.finish(), "modifiers held before Fn prevent a cycle")
        let spaces: [UInt64] = [101, 12, 700]
        suite.expect(InstantSpacesSupport.cycleDestination(in: spaces, current: 101) == 12
            && InstantSpacesSupport.cycleDestination(in: spaces, current: 700) == 101,
                     "cycling follows display order and wraps from last to first")
        suite.expect(InstantSpacesSupport.cycleDestination(in: [101], current: 101) == nil
            && InstantSpacesSupport.cycleDestination(in: spaces, current: 99) == nil,
                     "cycling stands down for a single Space or unknown current Space")
        suite.expect(SpaceHopSupport.desktopSpaceIDs([
            ["id64": 101, "type": 0], ["id64": 12, "type": 4],
            ["id64": 90, "type": 2], ["id64": 700, "type": 0],
        ]) == [101, 700], "desktop numbering excludes fullscreen and special Spaces")
        suite.expect(SpaceHopSupport.desktopSpaceIDs([["id64": 88]]) == nil
            && SpaceHopSupport.desktopSpaceIDs([["type": 0]]) == nil,
                     "malformed Spaces cannot shift the numbering of later desktops")
        suite.expect(InstantSpacesSupport.destination(in: spaces, current: 12, direction: 1) == 700
            && InstantSpacesSupport.destination(in: spaces, current: 12, direction: -1) == 101,
                     "navigation follows display order rather than numeric Space IDs")
        suite.expect(InstantSpacesSupport.destination(in: spaces, current: 101, direction: -1) == nil
            && InstantSpacesSupport.destination(in: spaces, current: 700, direction: 1) == nil
            && InstantSpacesSupport.destination(in: spaces, current: 999, direction: 1) == nil
            && InstantSpacesSupport.destination(in: spaces, current: 101, direction: Int.min) == nil
            && InstantSpacesSupport.destination(in: [], current: 101, direction: 1) == nil,
                     "edges and stale or missing topology never select an arbitrary Space")

        var swipe = InstantSpacesSupport.Swipe()
        suite.expect(swipe.update(progress: 0.01) == nil && swipe.update(progress: -0.02) == nil,
                     "touchdown wobble does not commit a direction")
        suite.expect(swipe.update(progress: 0.08) == 1 && swipe.update(progress: 0.8) == nil
            && swipe.update(progress: 0.7) == nil,
                     "continued motion and settling produce only one switch")
        suite.expect(swipe.update(progress: 0.5) == -1 && swipe.update(progress: 0.2) == nil
            && swipe.update(progress: 0.5) == 1,
                     "a deliberate reversal switches back without lifting fingers")
        suite.expect(swipe.finish(velocity: -400) == nil,
                     "lifting fingers does not duplicate an already committed switch")
        let flick = InstantSpacesSupport.Swipe()
        suite.expect(flick.finish(velocity: 2) == 1 && flick.finish(velocity: -2) == -1
            && flick.finish(velocity: 0) == nil && flick.finish(velocity: .nan) == nil,
                     "a quick flick uses terminal velocity, but stationary or invalid samples do nothing")
        var invalid = InstantSpacesSupport.Swipe()
        suite.expect(invalid.update(progress: .infinity) == nil && invalid.update(progress: .nan) == nil
            && invalid.update(progress: -0.1) == -1,
                     "invalid gesture samples do not poison the next real movement")

        suite.expect(InstantSpacesGesture.events(direction: 0) == nil
            && InstantSpacesGesture.events(direction: 2) == nil,
                     "invalid directions cannot create a synthetic gesture")
        if InstantSpacesGesture.isSupported {
            for direction in [-1, 1] {
                guard let events = InstantSpacesGesture.events(direction: direction) else {
                    suite.expect(false, "supported systems can serialize a complete DockSwipe")
                    continue
                }
                let phases = events.filter { $0.type.rawValue == 30 }.map {
                    $0.getIntegerValueField(CGEventField(rawValue: 132)!)
                }
                suite.expect(phases == (InstantSpacesGesture.augmented ? [1, 2, 4] : [1, 4]),
                             "a serialized gesture starts and terminates in the required order")
                suite.expect(events.allSatisfy {
                    $0.getIntegerValueField(.eventSourceUserData) == InstantSpacesGesture.marker
                }, "rebuilt synthetic events bypass physical-swipe interception")
                if InstantSpacesGesture.augmented {
                    let dockEvents = events.filter { $0.type.rawValue == 30 }
                    let progress = dockEvents.map { $0.getDoubleValueField(CGEventField(rawValue: 124)!) }
                    suite.expect(progress.allSatisfy { abs($0) >= 1.0 / 65536 && abs($0) < 0.001 },
                                 "instant phases carry representable near-zero travel instead of a sliding frame")
                    let velocity = dockEvents.map { $0.getDoubleValueField(CGEventField(rawValue: 129)!) }
                    suite.expect(velocity.dropLast().allSatisfy { $0 == 0 }
                        && abs(velocity.last ?? 0) >= 9999
                        && velocity.last?.sign == progress.last?.sign,
                                 "only terminal velocity commits the switch, in the gesture's direction")
                }
                if let terminal = events.dropLast().last,
                   let cleanup = InstantSpacesGesture.cleanup(terminal) {
                    suite.expect(cleanup.getDoubleValueField(CGEventField(rawValue: 124)!) == 0
                        && cleanup.getDoubleValueField(CGEventField(rawValue: 129)!) == 0
                        && cleanup.getIntegerValueField(CGEventField(rawValue: 132)!) == 4,
                                 "cleanup closes the gesture without carrying another movement")
                } else {
                    suite.expect(false, "a terminal gesture can be rebuilt for cleanup")
                }
            }
            if InstantSpacesGesture.augmented {
                GesturePreferences.reads = 0
                defer { GesturePreferences.reads = 0 }
                let events = GesturePreferences.InstantSpacesGesture.events(direction: 1)
                suite.expect(events != nil && GesturePreferences.reads == 1,
                             "one gesture samples Natural scrolling once even when the preference changes between reads")
                let progress = events?.filter { $0.type.rawValue == 30 }.map {
                    $0.getDoubleValueField(CGEventField(rawValue: 124)!)
                } ?? []
                suite.expect(progress.count == 3 && progress.allSatisfy { $0 < 0 },
                             "all three phases keep the initially sampled direction")
            }
        }

        suite.expect(Defaults.registeredDefaults[DefaultsKey.instantSpacesCycleEnabled] as? Bool == false,
                     "Space cycling cannot claim Fn on upgrade")
        suite.expect(GlobalShortcutRole.instantSpacesCycle.feature == .instantSpaces
            && GlobalShortcutRole.instantSpacesCycle.requiredEnableKeys.allSatisfy {
                $0 == DefaultsKey.instantSpacesCycleEnabled || $0 == DefaultsKey.instantSpacesCycleCustom
            } && GlobalShortcutRole.instantSpacesCycle.requiredEnableKeys.count == 2,
                     "the custom shortcut role is active only for enabled custom cycling")
        suite.expect(AppFeature.availabilityDefaults[AppFeature.instantSpaces.availabilityKey] as? Bool == false
            && Defaults.registeredDefaults[DefaultsKey.instantSpacesKeyboard] as? Bool == false
            && Defaults.registeredDefaults[DefaultsKey.instantSpacesTrackpad] as? Bool == false,
                     "existing installations gain no new input interception on upgrade")
        suite.expect(SettingsBackupSupport.exportKeys().isSuperset(of: [
            DefaultsKey.instantSpacesKeyboard, DefaultsKey.instantSpacesTrackpad,
            DefaultsKey.instantSpacesCycleEnabled, DefaultsKey.instantSpacesCycleCustom,
            DefaultsKey.instantSpacesCycleShortcut,
            AppFeature.instantSpaces.availabilityKey,
        ]), "both input preferences and feature availability travel in settings backups")
        suite.expect(AppFeature.instantSpaces.permissions == [.accessibility]
            && AppFeature.instantSpaces.settingsDestination == FeatureSettingsDestination(.instantSpaces),
                     "feature discovery and permission requirements route to the dedicated settings page")
        let domain = "com.vorssaint.tests.instant-spaces.\(UUID().uuidString)"
        if let defaults = UserDefaults(suiteName: domain) {
            defer { defaults.removePersistentDomain(forName: domain) }
            AppFeature.instantSpaces.enableOnFirstInstall(in: defaults, savedValues: [:])
            suite.expect(defaults.bool(forKey: DefaultsKey.instantSpacesKeyboard)
                && !defaults.bool(forKey: DefaultsKey.instantSpacesTrackpad),
                         "a first install enables keyboard switching and leaves swipes opt-in")
            defaults.set(false, forKey: DefaultsKey.instantSpacesKeyboard)
            defaults.set(true, forKey: DefaultsKey.instantSpacesTrackpad)
            AppFeature.instantSpaces.enableOnFirstInstall(
                in: defaults, savedValues: defaults.persistentDomain(forName: domain) ?? [:])
            suite.expect(!defaults.bool(forKey: DefaultsKey.instantSpacesKeyboard)
                && defaults.bool(forKey: DefaultsKey.instantSpacesTrackpad),
                         "reinstalling preserves a saved swipe-only configuration")
        }
        for language in AppLanguage.allCases {
            let strings = FeatureStrings.instantSpaces(language)
            suite.expect([strings.title, strings.description, strings.keyboard, strings.keyboardCaption,
                          strings.trackpad, strings.trackpadCaption, strings.cycle,
                          strings.cycleCaption, strings.compatibility, strings.unavailable]
                .allSatisfy { !$0.isEmpty }, "Instant Spaces covers every field in \(language)")
        }
    }

    private static func delayedSwipeAndTeardown(_ suite: TestSuite) {
        let spaces: [UInt64] = [101, 12, 700]
        var navigation = InstantSpacesSupport.SwipeNavigation()
        suite.expect(navigation.request(direction: 1, spaces: spaces, current: 101)
            && navigation.nextStep(spaces: spaces, current: 101) == 1,
                     "a right swipe posts one step and retains its outstanding destination")
        suite.expect(navigation.request(direction: -1, spaces: spaces, current: 101)
            && navigation.destination == 101 && navigation.inFlight == 12
            && navigation.nextStep(spaces: spaces, current: 101) == nil,
                     "a reversal before topology updates waits for the already posted right step")
        suite.expect(navigation.nextStep(spaces: spaces, current: 12) == -1,
                     "arrival at the delayed destination posts the queued reversal")
        suite.expect(navigation.nextStep(spaces: spaces, current: 101) == nil
            && navigation.inFlight == nil && navigation.destination == 101,
                     "the reversed swipe settles on its original desktop without extra steps")
        let host = TeardownHost()
        guard let encoded = InstantSpacesGesture.events(direction: 1), encoded.count >= 2 else {
            suite.expect(false, "swipe prefix fixtures can be encoded")
            return
        }
        let began = encoded[0]
        let changed = encoded[1]
        began.setIntegerValueField(.eventSourceUserData, value: 1)
        changed.setIntegerValueField(.eventSourceUserData, value: 2)
        suite.expect(host.swipeBuffer.hold(began, session: 1)
            && host.swipeBuffer.hold(changed, session: 1), "the uncommitted swipe prefix is buffered")
        SessionActivity.shared.isActive = true
        host.discardSwipe(replayPending: true)
        suite.expect(host.posted.count == 2 && host.swipe == nil && !host.envelope,
                     "same-session control teardown forwards the complete prefix before resetting")
        suite.expect(host.posted.allSatisfy {
            $0.getIntegerValueField(.eventSourceUserData) == InstantSpacesGesture.marker
        }, "replayed prefixes bypass the feature's taps")
        host.posted = []
        _ = host.swipeBuffer.hold(began, session: 1)
        host.discardSwipe(replayPending: true)
        suite.expect(host.posted.count == 1, "same-session tap recovery preserves an uncommitted prefix")
        host.posted = []
        _ = host.swipeBuffer.hold(began, session: 1)
        SessionActivity.shared.isActive = false
        host.discardSwipe(replayPending: false)
        SessionActivity.shared.isActive = true
        host.sessionGeneration = 2
        host.discardSwipe(replayPending: true)
        suite.expect(host.posted.isEmpty, "session teardown never replays old input into a new login session")
        _ = host.swipeBuffer.hold(began, session: 1)
        host.discardSwipe(replayPending: true)
        suite.expect(host.posted.isEmpty, "a mismatched session token discards even an accidentally retained prefix")
    }

    private static func keyboardRefresh(_ suite: TestSuite) {
        let recovery = KeyboardHost()
        let notice = CGEvent(source: nil)!
        _ = recovery.handle(proxy: nil, type: .tapDisabledByTimeout, event: notice)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        suite.expect(recovery.suspensions == 1 && recovery.synchronizations == 1,
                     "bounded-handler timeouts recover even when required ports remain healthy")
        _ = recovery.handle(proxy: nil, type: .tapDisabledByUserInput, event: notice)
        RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        suite.expect(recovery.suspensions == 1 && recovery.synchronizations == 1,
                     "intentional envelope disables do not restart healthy taps")
        suite.expect(recovery.handle(proxy: nil, type: .keyDown, event: notice) != nil,
                     "events without a live proxy retain native handling")
        defer {
            SymbolicHotKeys.table = nil
            SymbolicHotKeys.reads = []
            ShortcutCapture.isCapturing = false
            CGEventSource.dragging = false
        }
        let host = KeyboardHost()
        let originalShortcuts = host.shortcuts
        func refresh() {
            host.acceptShortcuts(SymbolicHotKeys.entries(for: InstantSpacesSupport.shortcutIDs),
                                 generation: host.shortcutGeneration)
        }
        func send(_ key: CGKeyCode, flags: CGEventFlags = .maskControl,
                  type: CGEventType = .keyDown, repeatKey: Bool = false) -> Bool {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: type == .keyDown) else {
                suite.expect(false, "keyboard regression events can be created")
                return false
            }
            event.flags = flags
            event.setIntegerValueField(.keyboardEventAutorepeat, value: repeatKey ? 1 : 0)
            return host.handle(proxy: OpaquePointer(bitPattern: 1)!, type: type, event: event) == nil
        }
        SymbolicHotKeys.table = originalShortcuts
        refresh()
        suite.expect(send(124) && host.actions == [.step(1)], "an enabled live shortcut is intercepted")
        suite.expect(send(124, type: .keyUp), "an intercepted shortcut consumes its release")

        SymbolicHotKeys.table = [LiveSystemShortcut(id: 81, keyCode: 124, flags: .maskControl, enabled: false)]
        refresh()
        suite.expect(!send(124) && host.actions.count == 1,
                     "disabling a shortcut takes effect without app activation or preference synchronization")
        suite.expect(!send(124, type: .keyUp), "a disabled shortcut's release retains native handling")

        SymbolicHotKeys.table = [LiveSystemShortcut(id: 81, keyCode: 47, flags: .maskAlternate, enabled: true)]
        refresh()
        suite.expect(!send(124), "remapping a shortcut immediately releases the previous binding")
        suite.expect(send(47, flags: .maskAlternate) && host.actions.count == 2,
                     "a new key and modifier binding works without app activation")
        _ = send(47, flags: .maskAlternate, type: .keyUp)
        SymbolicHotKeys.table = nil
        refresh()
        suite.expect(!send(124) && !send(47, flags: .maskAlternate) && host.actions.count == 2,
                     "a failed live lookup never falls back to a stale enabled shortcut")
        suite.expect(!SymbolicHotKeys.reads.isEmpty
            && SymbolicHotKeys.reads.allSatisfy { $0 == InstantSpacesSupport.shortcutIDs },
                     "background refresh reads only the known Space shortcut entries")

        SymbolicHotKeys.table = originalShortcuts
        refresh()
        host.claimedKeys.removeAll()
        let reads = SymbolicHotKeys.reads.count
        host.keyboardEnabled = false
        suite.expect(!send(124), "disabling keyboard switching preserves native handling")
        host.keyboardEnabled = true
        host.canRun = false
        suite.expect(!send(124), "an inactive or unavailable service preserves native handling")
        host.canRun = true
        ShortcutCapture.isCapturing = true
        suite.expect(!send(124), "shortcut capture preserves native handling")
        suite.expect(SymbolicHotKeys.reads.count == reads,
                     "inactive keyboard interception does not read the shortcut table")
        ShortcutCapture.isCapturing = false
        CGEventSource.dragging = true
        suite.expect(!send(124), "window dragging retains native handling with live shortcut matching")
        CGEventSource.dragging = false
        host.overview = true
        suite.expect(!send(124), "an overview retains native handling with live shortcut matching")
        host.overview = false
        suite.expect(!send(0, flags: []) && host.actions.count == 2,
                     "ordinary typing never starts Space navigation")
        let typingReads = SymbolicHotKeys.reads.count
        for _ in 0..<20 { _ = send(0, flags: []) }
        suite.expect(SymbolicHotKeys.reads.count == typingReads,
                     "ordinary typing never queries the system shortcut table")
        let snapshot = host.shortcuts
        host.acceptShortcuts([], generation: host.shortcutGeneration - 1)
        suite.expect(host.shortcuts == snapshot, "a stopped timer cannot overwrite a newer shortcut generation")
        host.keyboardEnabled = false
        host.cycleEnabled = true
        let beforeCycle = host.actions.count
        suite.expect(send(63, flags: .maskSecondaryFn, type: .flagsChanged)
            && host.actions.count == beforeCycle, "Fn down is owned without switching")
        suite.expect(send(63, flags: [], type: .flagsChanged)
            && host.actions.last == .cycle && host.actions.count == beforeCycle + 1,
                     "bare Fn release cycles with system keyboard switching disabled")
        _ = send(63, flags: .maskSecondaryFn, type: .flagsChanged)
        suite.expect(!send(0, flags: .maskSecondaryFn), "Fn chords retain the typed key")
        _ = send(63, flags: [], type: .flagsChanged)
        suite.expect(host.actions.count == beforeCycle + 1, "Fn chords never cycle on release")
        ShortcutCapture.isCapturing = true
        suite.expect(!send(63, flags: .maskSecondaryFn, type: .flagsChanged)
            && !send(63, flags: [], type: .flagsChanged), "Fn stays native while recording")
        ShortcutCapture.isCapturing = false
        host.overview = true
        suite.expect(!send(63, flags: .maskSecondaryFn, type: .flagsChanged)
            && !send(63, flags: [], type: .flagsChanged), "Fn stays native in overviews")
        host.overview = false
        let afterFn = host.actions.count
        NSEvent.pressedMouseButtons = 2
        suite.expect(!send(63, flags: .maskSecondaryFn, type: .flagsChanged)
            && !send(63, flags: [], type: .flagsChanged) && host.actions.count == afterFn,
                     "a mouse button already held before Fn preserves both native flags and never cycles")
        NSEvent.pressedMouseButtons = 0
        let forwardedBefore = host.forwardedFlags.count
        suite.expect(!send(63, flags: [.maskSecondaryFn, .maskControl], type: .flagsChanged)
            && !send(63, flags: .maskControl, type: .flagsChanged),
                     "pre-held modifiers forward both Fn flag changes natively")
        suite.expect(host.actions.count == afterFn && host.forwardedFlags.count == forwardedBefore,
                     "an already chorded Fn press is never claimed or cycled")
        _ = send(63, flags: .maskSecondaryFn, type: .flagsChanged)
        suite.expect(!send(0, flags: .maskSecondaryFn, type: .leftMouseDown)
            && !send(0, flags: .maskSecondaryFn, type: .leftMouseUp)
            && !send(63, flags: [], type: .flagsChanged),
                     "Fn mouse chords forward the button stream and Fn release")
        suite.expect(host.actions.count == afterFn && host.forwardedFlags.last == .maskSecondaryFn,
                     "a mouse chord replays the withheld Fn down and never cycles on release")
        _ = send(63, flags: .maskSecondaryFn, type: .flagsChanged)
        _ = send(56, flags: [.maskSecondaryFn, .maskShift], type: .flagsChanged)
        _ = send(63, flags: .maskShift, type: .flagsChanged)
        suite.expect(host.actions.count == afterFn && host.forwardedFlags.count == forwardedBefore + 2,
                     "adding a modifier forwards the withheld Fn flags without a final cycle")
        host.cycleCustom = true
        let shortcut = host.cycleShortcut
        suite.expect(send(CGKeyCode(shortcut.keyCode), flags: shortcut.modifiers.cgFlags)
            && host.actions.count == beforeCycle + 2 && host.actions.last == .cycle,
                     "configured chord cycles independently of system Space bindings")
        suite.expect(send(CGKeyCode(shortcut.keyCode), flags: shortcut.modifiers.cgFlags, repeatKey: true)
            && host.actions.count == beforeCycle + 2, "holding a cycle shortcut switches only once")
        suite.expect(!send(0, flags: [], repeatKey: true), "unclaimed repeated typing remains native")
        suite.expect(send(CGKeyCode(shortcut.keyCode), flags: [], type: .keyUp),
                     "cycle shortcut release stays paired even after modifiers are released")
        suite.expect(!send(63, flags: .maskSecondaryFn, type: .flagsChanged)
            && !send(63, flags: [], type: .flagsChanged)
            && host.actions.count == beforeCycle + 2, "custom shortcut mode releases bare Fn")
        CGEventSource.dragging = true
        host.cycleCustom = false
        suite.expect(!send(63, flags: .maskSecondaryFn, type: .flagsChanged)
            && !send(63, flags: [], type: .flagsChanged), "window dragging keeps bare Fn native")
        CGEventSource.dragging = false
        _ = send(63, flags: .maskSecondaryFn, type: .flagsChanged)
        _ = send(0, flags: .maskSecondaryFn, type: CGEventType(rawValue: 14)!)
        _ = send(63, flags: [], type: .flagsChanged)
        suite.expect(host.actions.count == beforeCycle + 2, "Fn media events prevent release cycling")
        host.cycleCustom = true
        host.cycleShortcut = GlobalShortcut(keyCode: 105, modifiers: [])
        _ = send(63, flags: .maskSecondaryFn, type: .flagsChanged)
        suite.expect(send(105, flags: .maskSecondaryFn) && host.actions.count == beforeCycle + 3,
                     "Fn can reach a configured function-row shortcut")
        _ = send(105, flags: .maskSecondaryFn, type: .keyUp)
        _ = send(63, flags: [], type: .flagsChanged)
        suite.expect(host.actions.count == beforeCycle + 3, "function-row release never adds a bare Fn cycle")
        host.cycleEnabled = false
        suite.expect(!send(CGKeyCode(shortcut.keyCode), flags: shortcut.modifiers.cgFlags)
            && !send(63, flags: .maskSecondaryFn, type: .flagsChanged),
                     "disabled cycling releases both configured modes")
        host.keyboardEnabled = true
        let intercepted = send(124)
        SymbolicHotKeys.table = []
        suite.expect(intercepted && send(124, type: .keyUp),
                     "a claimed key's release stays paired when its binding changes while held")
    }
}
