// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Vorssaint

import AppKit

/// Routes one mirrored F-row press through the production tap callbacks in
/// both delivery orders. The graft in build/generated-tests/FnLockRouting.swift
/// carries the real routing bodies; nothing here posts a real event, reads a
/// real preference or touches AppKit state.
enum FnLockRoutingTests {
    final class CGEvent {
        var flags: CGEventFlags = []
        var marker: Int64 = 0
        var keyCode: Int
        let nxID: Int32
        let rawState: Int
        let repeated: Bool
        var data1: Int { (Int(nxID) << 16) | (rawState << 8) | (repeated ? 1 : 0) }
        /// A plain key press: the media keycode the hardware posts for the row.
        init(plain keycode: Int, down: Bool, repeated: Bool = false) {
            keyCode = keycode
            nxID = 0
            rawState = 0
            self.repeated = repeated
        }
        /// An NX system-defined media event; subtype 8, the packed data1 form.
        init(nx: Int32, down: Bool, repeated: Bool = false) {
            keyCode = 0
            nxID = nx
            rawState = down ? 0x0a : 0x0b
            self.repeated = repeated
        }
        func getIntegerValueField(_ field: CGEventField) -> Int64 {
            switch field {
            case .keyboardEventKeycode: return Int64(keyCode)
            case .keyboardEventAutorepeat: return repeated ? 1 : 0
            default: return marker
            }
        }
        func setIntegerValueField(_ field: CGEventField, value: Int64) {
            if field == .keyboardEventKeycode { keyCode = Int(value) }
        }
        /// Records the synthetic post instead of reaching the system.
        /// `pendingDown` travels on the event the fake factory built, since
        /// the routing bodies cannot pass a parameter through to `post`.
        var pendingDown = true
        func post(tap: CGEventTapLocation) {
            Fixture.posted.append(.init(tap: tap, keyCode: keyCode, down: pendingDown))
        }
    }
    struct NSEvent {
        struct Subtype { let rawValue = 8 }
        let subtype = Subtype()
        let data1: Int
        init?(cgEvent: CGEvent) { data1 = cgEvent.data1 }
    }

    class Fixture {
        struct PostedKey { let tap: CGEventTapLocation; let keyCode: Int; let down: Bool }
        static var posted: [PostedKey] = []

        /// The synthetic posts the real bodies make, against the fake events.
        enum FnLockKeyEvents {
            static let postedMarker: Int64 = 0x464E4C4B
            static func isPosted(_ event: CGEvent) -> Bool { event.marker == postedMarker }
            static func functionKeyEvent(keyCode: Int, isKeyDown: Bool, isRepeat: Bool,
                                         flags: CGEventFlags) -> CGEvent? {
                let event = CGEvent(plain: keyCode, down: isKeyDown, repeated: isRepeat)
                event.flags = flags
                event.marker = postedMarker
                event.pendingDown = isKeyDown
                return event
            }
            static func mediaEvent(nxKey: Int32, isKeyDown: Bool,
                                   flags: CGEventFlags = [], isRepeat: Bool = false) -> CGEvent? {
                let event = CGEvent(nx: nxKey, down: isKeyDown, repeated: isRepeat)
                event.flags = flags
                event.marker = postedMarker
                event.pendingDown = isKeyDown
                return event
            }
        }

        static let systemMediaTap = CGEventTapLocation.cghidEventTap

        let stateLock = NSLock()
        var engagedSnapshot = true
        var systemFunctionKeysDefault = false
        var pendingFunctionKeyUps = Set<Int>()
        var pendingMediaUps = Set<Int32>()
        var translatedPresses = [Int: Int]()
        var translatedMediaDowns = Set<Int32>()
        var echoedDowns = Set<Int32>()
        var echoedPlainKeys = Set<Int>()
        var dedup = FnLockSupport.TranslationDedup()
        var notedTranslations = 0

        /// Stands in for the published key-test log; records nothing beyond
        /// the count, which the routing assertions never need.
        func noteTranslation(source: FnLockSupport.KeyRef,
                             target: FnLockSupport.KeyRef, isKeyDown: Bool) {
            notedTranslations += 1
        }
    }

    static func run(_ suite: TestSuite) {
        // F1 on this row: brightness down, media keycode 145, NX id 3.
        func fresh() -> Service {
            Fixture.posted = []
            let service = Service()
            service.systemFunctionKeysDefault = false
            service.engagedSnapshot = true
            return service
        }
        func appKeys(_ result: CGEvent?) -> [Int] {
            result.map { [$0.keyCode] } ?? []
        }
        @discardableResult
        func nx(_ host: Service, id: Int32, down: Bool = true, repeated: Bool = false) -> CGEvent? {
            let event = CGEvent(nx: id, down: down, repeated: repeated)
            return host.routeSystemDefined(event: event)?.takeUnretainedValue()
        }
        @discardableResult
        func plain(_ host: Service, key: Int, down: Bool = true, repeated: Bool = false) -> CGEvent? {
            let event = CGEvent(plain: key, down: down, repeated: repeated)
            return host.routeKey(type: down ? .keyDown : .keyUp, event: event)?.takeUnretainedValue()
        }

        // The plain form arrives first: it owns the press, the NX form is
        // its echo, and the echo's own repeat and release are answered on
        // the winning side instead of reaching the app.
        suite.run("FnLockRouting.plainFormOwnsThePress") {
            let plainFirst = fresh()
            let rewritten = plain(plainFirst, key: 145)
            suite.expect(appKeys(rewritten) == [122],
                         "plain first: the media keycode is rewritten to the function key")
            suite.expect(nx(plainFirst, id: 3) == nil
                         && nx(plainFirst, id: 3, repeated: true) == nil
                         && nx(plainFirst, id: 3, down: false) == nil,
                         "plain first: the echo's down, repeat and release are all consumed")
            let plainUp = plain(plainFirst, key: 145, down: false)
            suite.expect(appKeys(plainUp) == [122],
                         "plain first: the app receives exactly one function-key press and release")
            suite.expect(Fixture.posted.isEmpty && plainFirst.notedTranslations == 2,
                         "plain first: nothing is posted synthetically for an in-place rewrite")
        }

        // The NX form arrives first: it owns the press, the plain form is
        // its echo, and neither the swallowed down nor its repeat or release
        // shows up as an app-facing function key (issue pass 3).
        suite.run("FnLockRouting.nxFormOwnsThePress") {
            let nxFirst = fresh()
            suite.expect(nx(nxFirst, id: 3) == nil,
                         "nx first: the NX press is consumed and posted as the function key")
            suite.expect(Fixture.posted.map(\.keyCode) == [122]
                         && Fixture.posted.count == 1 && Fixture.posted.first?.down == true,
                         "nx first: exactly one synthetic function-key down went out")
            suite.expect(plain(nxFirst, key: 145) == nil,
                         "nx first: the plain echo's down is dropped")
            suite.expect(plain(nxFirst, key: 145, repeated: true) == nil,
                         "nx first: the plain echo's repeat stays with the nx owner")
            suite.expect(plain(nxFirst, key: 145, down: false) == nil,
                         "nx first: the plain echo's release stays with the nx owner")
            suite.expect(nx(nxFirst, id: 3, down: false) == nil,
                         "nx first: the owned press ends through its own side")
            suite.expect(Fixture.posted.map(\.keyCode) == [122, 122]
                         && Fixture.posted[0].down && !Fixture.posted[1].down,
                         "nx first: exactly one function-key down and one up were posted")
        }

        // A second press in the same form is a press of its own, not an echo:
        // a quick double press of the media keycode lands twice for the app.
        suite.run("FnLockRouting.sameFormDoublePress") {
            let doublePress = fresh()
            suite.expect(plain(doublePress, key: 145) != nil,
                         "the first of a quick same-form double press is translated")
            suite.expect(plain(doublePress, key: 145) != nil,
                         "the second press in the same form keeps its own translation")
        }
    }
}
