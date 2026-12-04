// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import CoreGraphics
import Foundation

/// Runs the production button handler without installing a tap or posting
/// events. Only defaults, app exceptions and the outgoing actions are fixtures.
enum MouseSpacesGestureTapTests {
    enum StandardDefaults { static var standard = Foundation.UserDefaults() }

    final class Exceptions {
        static let shared = Exceptions()
        var excluded = false
        func excludesActionTarget(_ scope: MouseExceptionScope, at point: CGPoint) -> Bool { excluded }
    }

    final class Service {
        typealias UserDefaults = StandardDefaults
        typealias MouseAppExceptions = Exceptions
        static let replayedPressMarker: Int64 = 0x564F5253
        static var isCaptureActive = false
        var isCapturing = false
        var isCapturingSpacesGesture = false
        var isDraining = false
        var restartAfterDrain = false
        var isRunning = true
        var tap: CFMachPort?
        var mappings: [Int64: GlobalShortcut] = [:]
        var consumedButtons: Set<Int64> = []
        var sideWheelGesture = MouseButtonShortcutSupport.SideWheelGestureGate()
        var spacesButton: Int64?
        var spacesGesture: SpacesGesturePress?
        var actions: [MouseSpacesGestureSupport.Action] = []
        var replayed: [CGEvent] = []
        var custodyAtSync: Set<Int64> = []
        var onInputSeen: ((Int64) -> Void)?
        var lastInputSeen: Int64? {
            didSet {
                if let lastInputSeen { onInputSeen?(lastInputSeen) }
            }
        }

        func syncWithPreferences() {
            custodyAtSync = consumedButtons
            spacesButton = MouseButtonShortcutSupport.spacesGestureButton(UserDefaults.standard)
        }
        func tearDownTap(replayPendingSpacesPress: Bool = true) {}
        func flushSpacesPress(proxy: CGEventTapProxy?, at point: CGPoint?) {}
        func handleSideWheel(_ event: CGEvent) -> Unmanaged<CGEvent>? { Unmanaged.passUnretained(event) }
        var posted: [GlobalShortcut] = []
        func post(_ shortcut: GlobalShortcut) { posted.append(shortcut) }
        func perform(_ action: MouseSpacesGestureSupport.Action) { actions.append(action) }
        // The live pan's boundary: what the handler asked of the Dock.
        var spacesPanAvailable = false
        var panRefused = false
        var pansBegun: [MouseSpacesGestureSupport.Axis] = []
        var panPushes: [CGVector] = []
        var pansEnded = 0
        var panLive = false
        func beginSpacesPan(_ axis: MouseSpacesGestureSupport.Axis,
                            choices: MouseSpacesGestureSupport.Choices) -> Bool {
            guard !panRefused else { return false }
            pansBegun.append(axis)
            panLive = true
            return true
        }
        func pushSpacesPan(dx: CGFloat, dy: CGFloat) { panPushes.append(CGVector(dx: dx, dy: dy)) }
        func endSpacesPan(animated: Bool) {
            if panLive { pansEnded += 1 }
            panLive = false
        }
        func recordReplay(_ event: CGEvent) { replayed.append(event) }
    }

    static func run(_ suite: TestSuite) {
        let name = "com.vorssaint.tests.mouse-spaces-tap.\(UUID().uuidString)"
        let defaults = Foundation.UserDefaults(suiteName: name)!
        StandardDefaults.standard = defaults
        defer {
            defaults.removePersistentDomain(forName: name)
            Exceptions.shared.excluded = false
            Service.isCaptureActive = false
        }
        defaults.set(true, forKey: AppFeature.mouseButtonShortcuts.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.mouseSpacesGestureEnabled)
        defaults.set(2, forKey: DefaultsKey.mouseSpacesGestureButton)

        func service() -> Service {
            let service = Service()
            service.syncWithPreferences()
            return service
        }
        func event(_ type: CGEventType, button: Int64 = 2, point: CGPoint = .zero) -> CGEvent {
            let event = CGEvent(mouseEventSource: nil, mouseType: type,
                                mouseCursorPosition: point, mouseButton: .center)!
            event.setIntegerValueField(.mouseEventButtonNumber, value: button)
            return event
        }
        func passes(_ type: CGEventType, through service: Service,
                    button: Int64 = 2, point: CGPoint = .zero) -> Bool {
            service.handle(proxy: nil, type: type, event: event(type, button: button, point: point)) != nil
        }

        suite.expect(MouseButtonShortcutSupport.claimsButton(2, defaults: defaults),
                     "an enabled middle-button Spaces binding claims the button")
        let tap = service()
        suite.expect(!passes(.otherMouseDown, through: tap) && !passes(.otherMouseUp, through: tap)
                && tap.actions == [.missionControl] && tap.replayed.isEmpty,
                     "a short press is the gesture's click: Mission Control by default, and the app sees neither half")
        let replayedPress = event(.otherMouseDown)
        replayedPress.setIntegerValueField(.eventSourceUserData, value: Service.replayedPressMarker)
        suite.expect(tap.handle(proxy: nil, type: .otherMouseDown, event: replayedPress) != nil
                && tap.spacesGesture == nil,
                     "a press this service handed back is not captured again")

        let nudge = service()
        let releasePoint = CGPoint(x: MouseSpacesGestureSupport.spaceStep - 1, y: 0)
        suite.expect(!passes(.otherMouseDown, through: nudge)
                && !passes(.otherMouseDragged, through: nudge, point: releasePoint)
                && !passes(.otherMouseUp, through: nudge, point: releasePoint)
                && nudge.actions == [.missionControl] && nudge.replayed.isEmpty,
                     "a drag below the threshold is still the gesture's click")

        defaults.set("shortcut", forKey: DefaultsKey.mouseSpacesGestureClick)
        let keyClick = service()
        _ = passes(.otherMouseDown, through: keyClick)
        _ = passes(.otherMouseUp, through: keyClick)
        let combo = GlobalShortcut(keyCode: 11, modifiers: [.command])
        defaults.set(combo.storageValue, forKey: DefaultsKey.mouseSpacesGestureClickShortcut)
        _ = passes(.otherMouseDown, through: keyClick)
        _ = passes(.otherMouseUp, through: keyClick)
        suite.expect(keyClick.posted == [combo] && keyClick.actions.isEmpty,
                     "a click set to a shortcut presses the recorded keys, and nothing while none is recorded")
        defaults.set("appExpose", forKey: DefaultsKey.mouseSpacesGestureClick)
        let exposeClick = service()
        _ = passes(.otherMouseDown, through: exposeClick)
        _ = passes(.otherMouseUp, through: exposeClick)
        suite.expect(exposeClick.actions == [.appExpose], "a click can open App Exposé")
        defaults.set("none", forKey: DefaultsKey.mouseSpacesGestureClick)
        let silentClick = service()
        suite.expect(!passes(.otherMouseDown, through: silentClick) && !passes(.otherMouseUp, through: silentClick)
                && silentClick.actions.isEmpty && silentClick.posted.isEmpty && silentClick.replayed.isEmpty,
                     "a click set to nothing is swallowed and does nothing")
        defaults.removeObject(forKey: DefaultsKey.mouseSpacesGestureClick)
        defaults.removeObject(forKey: DefaultsKey.mouseSpacesGestureClickShortcut)

        defaults.set("appExpose", forKey: DefaultsKey.mouseSpacesGestureUp)
        defaults.set("none", forKey: DefaultsKey.mouseSpacesGestureDown)
        let remapped = service()
        _ = passes(.otherMouseDown, through: remapped)
        _ = passes(.otherMouseDragged, through: remapped,
                   point: CGPoint(x: 0, y: -MouseSpacesGestureSupport.overviewStep))
        _ = passes(.otherMouseUp, through: remapped)
        let quiet = service()
        _ = passes(.otherMouseDown, through: quiet)
        _ = passes(.otherMouseDragged, through: quiet,
                   point: CGPoint(x: 0, y: MouseSpacesGestureSupport.overviewStep))
        _ = passes(.otherMouseUp, through: quiet)
        suite.expect(remapped.actions == [.appExpose] && quiet.actions.isEmpty,
                     "each vertical direction opens what it was set to, or nothing")
        defaults.removeObject(forKey: DefaultsKey.mouseSpacesGestureUp)
        defaults.removeObject(forKey: DefaultsKey.mouseSpacesGestureDown)

        let gestures: [(CGPoint, MouseSpacesGestureSupport.Action)] = [
            (CGPoint(x: -MouseSpacesGestureSupport.spaceStep, y: 0), .spaceLeft),
            (CGPoint(x: MouseSpacesGestureSupport.spaceStep, y: 0), .spaceRight),
            (CGPoint(x: 0, y: -MouseSpacesGestureSupport.overviewStep), .missionControl),
            (CGPoint(x: 0, y: MouseSpacesGestureSupport.overviewStep), .appExpose),
        ]
        for (point, action) in gestures {
            let drag = service()
            suite.expect(!passes(.otherMouseDown, through: drag)
                    && !passes(.otherMouseDragged, through: drag, point: point)
                    && !passes(.otherMouseUp, through: drag, point: point)
                    && drag.actions == [action] && drag.replayed.isEmpty
                    && drag.consumedButtons.isEmpty,
                         "middle-button \(action) consumes the complete drag without a stray click")
        }

        // MARK: Live pan (macOS 27 and later)

        func pan() -> Service {
            let service = service()
            service.spacesPanAvailable = true
            return service
        }
        func drag(_ service: Service, dx: Int64, dy: Int64, point: CGPoint = .zero) -> Bool {
            let moved = event(.otherMouseDragged, point: point)
            moved.setIntegerValueField(.mouseEventDeltaX, value: dx)
            moved.setIntegerValueField(.mouseEventDeltaY, value: dy)
            return service.handle(proxy: nil, type: .otherMouseDragged, event: moved) != nil
        }
        let threshold = Int64(MouseSpacesPanSupport.swipeThreshold)

        let swipe = pan()
        suite.expect(!passes(.otherMouseDown, through: swipe)
                && !drag(swipe, dx: threshold - 1, dy: 0) && swipe.pansBegun.isEmpty
                && !drag(swipe, dx: 1, dy: 0) && swipe.pansBegun == [.horizontal]
                && swipe.consumedButtons.contains(2),
                     "a live pan begins the moment the drag crosses the swipe distance, with no hold to wait out")
        suite.expect(!drag(swipe, dx: 30, dy: 4) && swipe.panPushes == [CGVector(dx: -30, dy: 4)],
                     "the plain direction pushes the desk against the hand, as the shortcut gesture does")
        suite.expect(!passes(.otherMouseUp, through: swipe) && swipe.pansEnded == 1
                && swipe.replayed.isEmpty && swipe.actions.isEmpty && swipe.consumedButtons.isEmpty,
                     "releasing a live pan ends it and swallows the whole press, with no keyboard shortcut")

        let follow = pan()
        defaults.set(true, forKey: DefaultsKey.mouseSpacesGestureFollowsDrag)
        _ = passes(.otherMouseDown, through: follow)
        defaults.set(false, forKey: DefaultsKey.mouseSpacesGestureFollowsDrag)
        _ = drag(follow, dx: 0, dy: -threshold)
        _ = drag(follow, dx: 12, dy: -20)
        suite.expect(follow.pansBegun == [.vertical] && follow.panPushes == [CGVector(dx: 12, dy: -20)],
                     "an upward swipe pans Mission Control, and Spaces that follow the drag keep the hand's direction")

        let click = pan()
        suite.expect(!passes(.otherMouseDown, through: click)
                && !drag(click, dx: 30, dy: 30) && !drag(click, dx: 30, dy: 30)
                && !passes(.otherMouseUp, through: click)
                && click.pansBegun.isEmpty && click.replayed.isEmpty && click.actions == [.missionControl],
                     "a short or diagonal drag never pans, so the press is the gesture's click")

        defaults.set("none", forKey: DefaultsKey.mouseSpacesGestureUp)
        let noUp = pan()
        _ = passes(.otherMouseDown, through: noUp)
        _ = drag(noUp, dx: 0, dy: -threshold * 2)
        suite.expect(noUp.pansBegun.isEmpty, "a direction set to nothing never starts a pan")
        defaults.removeObject(forKey: DefaultsKey.mouseSpacesGestureUp)

        let refused = pan()
        refused.panRefused = true
        suite.expect(!passes(.otherMouseDown, through: refused)
                && !drag(refused, dx: threshold, dy: 0,
                          point: CGPoint(x: MouseSpacesGestureSupport.spaceStep, y: 0))
                && refused.actions == [.spaceRight],
                     "a display the pan cannot read falls back to the shortcut gesture within the same press")

        let stale = pan()
        _ = passes(.otherMouseDown, through: stale)
        _ = drag(stale, dx: threshold, dy: 0)
        _ = passes(.otherMouseDown, through: stale)
        suite.expect(stale.pansEnded == 1,
                     "a new press ends the pan of a press whose release never came")

        let capture = service()
        capture.setCapturing(true, forSpacesGesture: true)
        capture.onInputSeen = { _ in capture.setCapturing(false) }
        suite.expect(!passes(.otherMouseDown, through: capture)
                && capture.custodyAtSync.contains(2) && !capture.isCapturing
                && !capture.isCapturingSpacesGesture
                && !passes(.otherMouseUp, through: capture)
                && capture.actions.isEmpty && capture.replayed.isEmpty,
                     "ending Spaces capture during notification still consumes the whole middle click")
        capture.onInputSeen = nil

        let shortcutCapture = service()
        shortcutCapture.setCapturing(true)
        suite.expect(passes(.otherMouseDown, through: shortcutCapture)
                && shortcutCapture.lastInputSeen == 2
                && passes(.otherMouseUp, through: shortcutCapture),
                     "shortcut capture reports an unsupported middle click but leaves it whole")
        shortcutCapture.setCapturing(true, forSpacesGesture: true)
        suite.expect(!passes(.otherMouseDown, through: shortcutCapture)
                && !passes(.otherMouseUp, through: shortcutCapture),
                     "changing the active capture to Spaces accepts the middle button")
        shortcutCapture.setCapturing(false)

        Exceptions.shared.excluded = true
        let excluded = service()
        suite.expect(passes(.otherMouseDown, through: excluded)
                && passes(.otherMouseDragged, through: excluded, point: gestures[1].0)
                && passes(.otherMouseUp, through: excluded)
                && excluded.actions.isEmpty && excluded.replayed.isEmpty,
                     "an excluded app keeps its complete middle-button drag")
        Exceptions.shared.excluded = false

        defaults.set(true, forKey: DefaultsKey.mouseButtonShortcutsEnabled)
        defaults.set(["2": "command:11"], forKey: DefaultsKey.mouseButtonShortcuts)
        suite.expect(MouseButtonShortcutSupport.spacesGestureButton(defaults) == 2,
                     "an unsupported middle-button shortcut in imported defaults cannot block the drag")
        defaults.set(true, forKey: AppFeature.radialMenu.availabilityKey)
        defaults.set(true, forKey: DefaultsKey.radialMenuEnabled)
        defaults.set(RadialMenuMouseTrigger.back.rawValue, forKey: DefaultsKey.radialMenuMouseButton)
        defaults.set(3, forKey: DefaultsKey.mouseSpacesGestureButton)
        suite.expect(MouseButtonShortcutSupport.spacesGestureButton(defaults) == nil
                && !MouseButtonShortcutSupport.claimsButton(3, defaults: defaults),
                     "the radial menu keeps its side button ahead of a saved Spaces binding")
        let wheel = service()
        suite.expect(passes(.otherMouseDown, through: wheel, button: 3)
                && passes(.otherMouseUp, through: wheel, button: 3),
                     "the Spaces tap leaves both halves of the radial menu's click alone")
        defaults.set(false, forKey: DefaultsKey.radialMenuEnabled)
        defaults.set(2, forKey: DefaultsKey.mouseSpacesGestureButton)
        defaults.set(false, forKey: DefaultsKey.mouseSpacesGestureEnabled)
        suite.expect(!MouseButtonShortcutSupport.claimsButton(2, defaults: defaults),
                     "a disabled Spaces gesture cannot claim the middle button")
        defaults.set(true, forKey: DefaultsKey.mouseSpacesGestureEnabled)
        defaults.set(false, forKey: AppFeature.mouseButtonShortcuts.availabilityKey)
        suite.expect(!MouseButtonShortcutSupport.claimsButton(2, defaults: defaults),
                     "uninstalling mouse button shortcuts releases the middle button")

        let payload = SettingsBackupSupport.payload(appVersion: "test", valueFor: defaults.object(forKey:))
        let restored = SettingsBackupSupport.sanitizedSettings(from: payload)
        suite.expect(restored?[DefaultsKey.mouseSpacesGestureButton] as? Int == 2
                && restored?[DefaultsKey.mouseSpacesGestureEnabled] as? Bool == true,
                     "the middle-button binding survives settings backup export and import")
    }
}
