// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

enum NotchFullscreenCursorGuardTests {
    static func run(_ expect: (Bool, String) -> Void) {
        let screen = CGRect(x: -1200, y: 250, width: 1200, height: 800)
        let compact = CGRect(x: -720, y: 1017, width: 240, height: 33)
        let open = CGRect(x: -860, y: 760, width: 520, height: 290)
        func target(_ x: CGFloat, _ y: CGFloat, _ frame: CGRect?, open: Bool = false) -> CGPoint? {
            NotchFullscreenCursorGuard.destination(at: CGPoint(x: x, y: y), screen: screen,
                visibleIsland: frame, expanded: open, compactInset: 41)
        }
        expect(target(-490, 1050, compact) == CGPoint(x: -490, y: 1009), "compact wings map into the lower hover target")
        expect(target(-480, 1050, compact) == nil && target(-721, 1050, compact) == nil, "the sides keep their top edge")
        expect(target(-600, 1009, compact) == nil && target(-600, 780, compact) == nil, "lower hover and Dock movement stay untouched")
        expect(target(-600, 1051, compact) == nil && target(-600, 1050, nil) == nil, "other displays and missing windows pass through")
        expect(target(-800, 1050, open, open: true) == CGPoint(x: -800, y: 1042), "expanded wings follow the actual island")
        expect(target(-800, 1041, open, open: true) == nil, "expanded island interior stays usable")
        expect(target(-800, 1050, compact, open: true) == nil, "the animation only guards its current drawn width")
        let shallow = CGRect(x: -720, y: 1046, width: 240, height: 4)
        expect(target(-600, 1050, shallow, open: true) == CGPoint(x: -600, y: 1047), "the guard stays inside even during a shallow transition")
        expect(target(-600, 1050, CGRect(x: -720, y: 501, width: 240, height: 33)) == nil, "an off-edge surface has no guard")
        let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                            mouseCursorPosition: CGPoint(x: -600, y: -68), mouseButton: .left)!
        event.setIntegerValueField(.mouseEventDeltaX, value: 5)
        event.setIntegerValueField(.mouseEventDeltaY, value: -22)
        var warps: [CGPoint] = []
        func move(_ type: CGEventType, allowed: Bool, succeeds: Bool = true) {
            NotchFullscreenCursorGuard.adjustMovement(type, event, primaryTop: 982, resolve: {
                target($0.x, $0.y, compact)
            }, canMove: { allowed }, warp: { warps.append($0); return succeeds })
        }
        move(.leftMouseDragged, allowed: true)
        move(.mouseMoved, allowed: false)
        expect(warps.isEmpty && event.location.y == -68, "drags and foreground ownership veto leave input untouched")
        move(.mouseMoved, allowed: true, succeeds: false)
        expect(warps.count == 1 && event.location.y == -68 && event.getIntegerValueField(.mouseEventDeltaY) == -22,
               "a failed warp passes the original event unmodified")
        move(.mouseMoved, allowed: true)
        expect(warps.last == CGPoint(x: -600, y: -27) && event.location == warps.last
            && event.getIntegerValueField(.mouseEventDeltaY) == 0 && event.getIntegerValueField(.mouseEventDeltaX) == 5,
               "a top-edge move rewrites only the original vertical position and pressure")
        move(.mouseMoved, allowed: true)
        expect(warps.count == 2, "moving on the boundary never warps a second time")
        expect(NotchFullscreenCursorGuard.appHandlesHover(true as CFBoolean), "an advertised Boolean true opts the foreground app out")
        expect(!NotchFullscreenCursorGuard.appHandlesHover(false as CFBoolean)
            && !NotchFullscreenCursorGuard.appHandlesHover(nil)
            && !NotchFullscreenCursorGuard.appHandlesHover("true" as CFString)
            && !NotchFullscreenCursorGuard.appHandlesHover(NSNumber(value: 2)), "unset and non-Boolean preferences do not claim ownership")
    }
}
